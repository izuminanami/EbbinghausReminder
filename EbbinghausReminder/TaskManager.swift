import Foundation
import UserNotifications

/// 直前の完了・削除を取り消すための情報。
struct TaskUndoAction: Identifiable {
    enum Kind {
        case completed
        case deleted
    }

    let id = UUID()
    let kind: Kind
    /// 操作前のタスク
    let task: Task
    let index: Int
    let wasInCompletedList: Bool
    /// 操作後の復習回数
    let completionCount: Int
    var nextDate: Date?

    var isFullyCompleted: Bool { kind == .completed && nextDate == nil }

    var message: String {
        guard kind == .completed else { return "「\(task.title)」を削除しました" }
        guard let nextDate else { return "4回の復習を達成しました！" }

        let dateText = nextDate.formatted(.dateTime.month().day())
        switch completionCount {
        case 1: return "次の復習は明日（\(dateText)）"
        case 2: return "次の復習は1週間後（\(dateText)）"
        default: return "次の復習は1か月後（\(dateText)）"
        }
    }
}

final class TaskManager: ObservableObject {
    @Published var tasks: [Task] = []
    @Published var completedTasks: [Task] = []
    @Published private(set) var notificationHour: Int
    @Published private(set) var notificationMinute: Int
    /// 値が変わったら、画面側でApp Storeのレビュー依頼を表示する
    @Published private(set) var reviewRequestCount = 0
    @Published private(set) var undoAction: TaskUndoAction?

    private let tasksKey = "tasks"
    private let completedTasksKey = "completedTasks"
    private let notificationHourKey = "notificationHour"
    private let notificationMinuteKey = "notificationMinute"
    private let reviewCompletionCountKey = "reviewPromptCompletionCount"
    private let reviewPromptVersionKey = "reviewPromptLastVersion"
    private let reviewPromptThreshold = 5

    init() {
        let defaults = UserDefaults.standard
        notificationHour = defaults.object(forKey: notificationHourKey) as? Int ?? 20
        notificationMinute = defaults.object(forKey: notificationMinuteKey) as? Int ?? 0

        #if DEBUG
        if StoreScreenshotConfiguration.isEnabled {
            tasks = StoreScreenshotConfiguration.tasks()
            return
        }
        #endif

        loadTasks()
        updateAnalyticsProperties()
    }

    var preferredNotificationTime: Date {
        Calendar.current.date(
            bySettingHour: notificationHour,
            minute: notificationMinute,
            second: 0,
            of: Date()
        ) ?? Date()
    }

    func addTask(title: String, date: Date, source: String = "unknown") {
        let task = Task(
            id: UUID(),
            title: title,
            stage: .oneHourLater,
            createdAt: Date(),
            scheduledDate: applyingPreferredTime(to: date),
            completionCount: 0
        )
        tasks.append(task)
        saveTasks()
        AnalyticsService.shared.log("task_created", parameters: [
            "source": source,
            "scheduled_day_bucket": AnalyticsService.dayOffsetBucket(
                AnalyticsService.dayOffset(from: task.scheduledDate)
            ),
            "active_task_count": tasks.count
        ])
        requestNotificationPermissionIfNeeded { [weak self] isAuthorized in
            guard isAuthorized else { return }
            self?.scheduleNotification(for: task)
        }
    }

    func updateTask(_ task: Task, title: String, date: Date, source: String = "unknown") {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }

        // 編集後に古い内容へ戻さない
        if undoAction?.task.id == task.id { undoAction = nil }

        let titleChanged = tasks[index].title != title
        let oldDay = Calendar.current.startOfDay(for: tasks[index].scheduledDate)
        let newDay = Calendar.current.startOfDay(for: date)

        tasks[index].title = title
        tasks[index].scheduledDate = applyingPreferredTime(to: date)
        let updatedTask = tasks[index]
        saveTasks()

        AnalyticsService.shared.log("task_updated", parameters: [
            "source": source,
            "title_changed": titleChanged,
            "date_changed": oldDay != newDay,
            "review_number": task.completionCount + 1,
            "scheduled_day_bucket": AnalyticsService.dayOffsetBucket(
                AnalyticsService.dayOffset(from: updatedTask.scheduledDate)
            )
        ])

        removeNotification(for: task)
        scheduleNotificationIfAuthorized(for: updatedTask)
    }

    func updateNotificationTime(to date: Date, source: String = "unknown") {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        notificationHour = components.hour ?? 20
        notificationMinute = components.minute ?? 0

        let defaults = UserDefaults.standard
        defaults.set(notificationHour, forKey: notificationHourKey)
        defaults.set(notificationMinute, forKey: notificationMinuteKey)

        for index in tasks.indices {
            tasks[index].scheduledDate = applyingPreferredTime(to: tasks[index].scheduledDate)
        }
        saveTasks()

        AnalyticsService.shared.log("notification_time_changed", parameters: [
            "source": source,
            "hour": notificationHour,
            "minute_bucket": notificationMinute < 30 ? "00_to_29" : "30_to_59",
            "rescheduled_task_count": tasks.count
        ])

        let identifiers = tasks.map { $0.id.uuidString }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
        requestNotificationPermissionIfNeeded { [weak self] isAuthorized in
            guard isAuthorized else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                self.tasks.forEach { self.scheduleNotification(for: $0) }
            }
        }
    }

    func requestNotificationPermission(source: String = "unknown") {
        requestNotificationPermissionIfNeeded(source: source) { _ in }
    }

    func completeTask(_ task: Task, source: String = "unknown") {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }

        let originalTask = tasks[index]
        let wasOverdue = tasks[index].scheduledDate < Calendar.current.startOfDay(for: Date())
        removeNotification(for: task)
        let nextCompletionCount = tasks[index].completionCount + 1
        let fullyCompleted = nextCompletionCount >= 4
        var nextReviewDate: Date?

        if nextCompletionCount >= 4 {
            var completedTask = tasks[index]
            completedTask.stage = .completed
            completedTask.completionCount = nextCompletionCount
            completedTasks.append(completedTask)
            tasks.remove(at: index)
        } else {
            tasks[index].completionCount = nextCompletionCount
            let nextIntervalInDays: Int

            switch nextCompletionCount {
            case 1:
                tasks[index].stage = .oneDayLater
                nextIntervalInDays = 1
            case 2:
                tasks[index].stage = .oneWeekLater
                nextIntervalInDays = 7
            default:
                tasks[index].stage = .oneMonthLater
                nextIntervalInDays = 30
            }

            let nextDate = Calendar.current.date(
                byAdding: .day,
                value: nextIntervalInDays,
                to: Date()
            ) ?? Date()
            tasks[index].scheduledDate = applyingPreferredTime(to: nextDate)
            nextReviewDate = tasks[index].scheduledDate
            scheduleNotificationIfAuthorized(for: tasks[index])
        }

        undoAction = TaskUndoAction(
            kind: .completed,
            task: originalTask,
            index: index,
            wasInCompletedList: false,
            completionCount: nextCompletionCount,
            nextDate: nextReviewDate
        )
        saveTasks()
        AnalyticsService.shared.log("task_completed", parameters: [
            "source": source,
            "review_number": nextCompletionCount,
            "fully_completed": fullyCompleted,
            "was_overdue": wasOverdue,
            "days_late_bucket": AnalyticsService.dayOffsetBucket(
                AnalyticsService.dayOffset(from: task.scheduledDate)
            ),
            "active_task_count": tasks.count,
            "completed_task_count": completedTasks.count
        ])
        requestReviewIfAppropriate()
    }

    /// 復習を一定回数完了したユーザーに、バージョンごとに1回だけレビューを依頼する
    private func requestReviewIfAppropriate() {
        let defaults = UserDefaults.standard
        let count = defaults.integer(forKey: reviewCompletionCountKey) + 1
        defaults.set(count, forKey: reviewCompletionCountKey)

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        guard count >= reviewPromptThreshold,
              defaults.string(forKey: reviewPromptVersionKey) != version else { return }

        defaults.set(version, forKey: reviewPromptVersionKey)
        reviewRequestCount += 1
        AnalyticsService.shared.log("review_prompt_requested", parameters: [
            "completion_count": count
        ])
    }

    func deleteTask(_ task: Task, source: String = "unknown") {
        let activeIndex = tasks.firstIndex { $0.id == task.id }
        guard let index = activeIndex ?? completedTasks.firstIndex(where: { $0.id == task.id }) else { return }
        let list = activeIndex != nil ? "active" : "completed"
        undoAction = TaskUndoAction(
            kind: .deleted,
            task: activeIndex != nil ? tasks[index] : completedTasks[index],
            index: index,
            wasInCompletedList: activeIndex == nil,
            completionCount: task.completionCount
        )
        removeNotification(for: task)
        tasks.removeAll { $0.id == task.id }
        completedTasks.removeAll { $0.id == task.id }
        saveTasks()
        AnalyticsService.shared.log("task_deleted", parameters: [
            "source": source,
            "list": list,
            "review_number": task.completionCount + 1
        ])
    }

    /// 直前の完了・削除を取り消し、通知も元の予定へ戻す
    func undoLastAction() {
        guard let action = undoAction else { return }
        undoAction = nil

        tasks.removeAll { $0.id == action.task.id }
        completedTasks.removeAll { $0.id == action.task.id }
        if action.wasInCompletedList {
            completedTasks.insert(action.task, at: min(action.index, completedTasks.count))
        } else {
            var task = action.task
            task.scheduledDate = applyingPreferredTime(to: task.scheduledDate)
            tasks.insert(task, at: min(action.index, tasks.count))
            removeNotification(for: task)
            scheduleNotificationIfAuthorized(for: task)
        }

        if action.kind == .completed {
            let defaults = UserDefaults.standard
            let count = defaults.integer(forKey: reviewCompletionCountKey)
            defaults.set(max(count - 1, 0), forKey: reviewCompletionCountKey)
        }
        saveTasks()
        AnalyticsService.shared.log("task_action_undone", parameters: [
            "action": action.kind == .completed ? "completed" : "deleted",
            "review_number": action.task.completionCount + 1
        ])
    }

    func dismissUndo() {
        undoAction = nil
    }

    private func applyingPreferredTime(to date: Date) -> Date {
        Calendar.current.date(
            bySettingHour: notificationHour,
            minute: notificationMinute,
            second: 0,
            of: date
        ) ?? date
    }

    private func requestNotificationPermissionIfNeeded(
        source: String = "task_action",
        completion: @escaping (Bool) -> Void
    ) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                AnalyticsService.shared.setUserProperty("authorized", forName: "notification_status")
                completion(true)
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
                    if let error {
                        AnalyticsService.shared.record(error, context: "notification_permission")
                    }
                    AnalyticsService.shared.log("notification_permission_result", parameters: [
                        "source": source,
                        "granted": granted
                    ])
                    AnalyticsService.shared.setUserProperty(
                        granted ? "authorized" : "denied",
                        forName: "notification_status"
                    )
                    completion(granted)
                }
            case .denied:
                AnalyticsService.shared.setUserProperty("denied", forName: "notification_status")
                completion(false)
            @unknown default:
                AnalyticsService.shared.setUserProperty("unknown", forName: "notification_status")
                completion(false)
            }
        }
    }

    private func scheduleNotificationIfAuthorized(for task: Task) {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else {
                return
            }
            self?.scheduleNotification(for: task)
        }
    }

    private func scheduleNotification(for task: Task) {
        guard task.scheduledDate > Date() else {
            AnalyticsService.shared.log("notification_schedule_skipped", parameters: [
                "reason": "past_date",
                "review_number": task.completionCount + 1
            ])
            return
        }

        let content = UNMutableNotificationContent()
        content.title = "復習の時間です"
        content.body = task.title
        content.sound = .default

        let dateComponents = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: task.scheduledDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: false)
        let request = UNNotificationRequest(
            identifier: task.id.uuidString,
            content: content,
            trigger: trigger
        )

        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                AnalyticsService.shared.record(error, context: "notification_schedule", extra: [
                    "review_number": task.completionCount + 1
                ])
                AnalyticsService.shared.log("notification_schedule_failed", parameters: [
                    "review_number": task.completionCount + 1
                ])
            } else {
                AnalyticsService.shared.log("notification_scheduled", parameters: [
                    "review_number": task.completionCount + 1,
                    "scheduled_day_bucket": AnalyticsService.dayOffsetBucket(
                        AnalyticsService.dayOffset(from: task.scheduledDate)
                    )
                ])
            }
        }
    }

    private func removeNotification(for task: Task) {
        let identifiers = [task.id.uuidString]
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    private func saveTasks() {
        let encoder = JSONEncoder()
        do {
            let tasksData = try encoder.encode(tasks)
            UserDefaults.standard.set(tasksData, forKey: tasksKey)
        } catch {
            AnalyticsService.shared.record(error, context: "encode_active_tasks")
        }
        do {
            let completedTasksData = try encoder.encode(completedTasks)
            UserDefaults.standard.set(completedTasksData, forKey: completedTasksKey)
        } catch {
            AnalyticsService.shared.record(error, context: "encode_completed_tasks")
        }
        WidgetSnapshotStore.saveTasks(tasks)
        updateAnalyticsProperties()
    }

    private func loadTasks() {
        let decoder = JSONDecoder()
        if let tasksData = UserDefaults.standard.data(forKey: tasksKey) {
            do {
                tasks = try decoder.decode([Task].self, from: tasksData)
            } catch {
                AnalyticsService.shared.record(error, context: "decode_active_tasks")
            }
        }
        if let completedTasksData = UserDefaults.standard.data(forKey: completedTasksKey) {
            do {
                completedTasks = try decoder.decode([Task].self, from: completedTasksData)
            } catch {
                AnalyticsService.shared.record(error, context: "decode_completed_tasks")
            }
        }
        WidgetSnapshotStore.saveTasks(tasks)
        AnalyticsService.shared.log("tasks_loaded", parameters: [
            "active_count": tasks.count,
            "completed_count": completedTasks.count,
            "overdue_count": tasks.filter { $0.scheduledDate < Calendar.current.startOfDay(for: Date()) }.count
        ])
    }

    private func updateAnalyticsProperties() {
        AnalyticsService.shared.setTaskCounts(active: tasks.count, completed: completedTasks.count)
    }
}
