import Foundation
import UserNotifications

/// 直前の完了・やり直し・削除を取り消すための情報。
struct TaskUndoAction: Identifiable {
    enum Kind {
        case completed
        /// 忘れていたため1日後からやり直す
        case forgotten
        /// 完了したタスクをもう一度始める
        case restarted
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
        switch kind {
        case .deleted: return "「\(task.title)」を削除しました"
        case .restarted: return "今日の復習に戻しました"
        case .completed, .forgotten: break
        }
        guard let nextDate else { return "4回の復習を達成しました！" }

        let dateText = nextDate.formatted(.dateTime.month().day())
        if kind == .forgotten { return "明日もう一度（\(dateText)）" }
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
    /// 取り消せる操作。続けて操作したときは新しいものから順に戻せる
    @Published private(set) var undoHistory: [TaskUndoAction] = []
    /// 今日の0時。日付が変わったら更新し、「今日」に依存する画面を描き直す
    @Published private(set) var currentDay = Calendar.current.startOfDay(for: Date())

    private let tasksKey = "tasks"
    private let completedTasksKey = "completedTasks"
    private let notificationHourKey = "notificationHour"
    private let notificationMinuteKey = "notificationMinute"
    private let reviewCompletionCountKey = "reviewPromptCompletionCount"
    private let reviewPromptVersionKey = "reviewPromptLastVersion"
    private let reviewPromptThreshold = 5
    private let declinedNotificationsKey = "declinedNotificationsInOnboarding"
    /// iOSが保持できる予約通知は64件まで
    private let maxScheduledNotificationDays = 60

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
        // 以前のバージョンが予約したタスクごとの通知も、1日1通に置き換える
        rescheduleNotifications()
    }

    var undoAction: TaskUndoAction? { undoHistory.last }

    func refreshCurrentDay() {
        let today = Calendar.current.startOfDay(for: Date())
        if today != currentDay { currentDay = today }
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
        if hasDeclinedNotifications {
            // オンボーディングで「通知なし」を選んだ人には、設定から有効にするまで尋ねない
            rescheduleNotifications()
        } else {
            requestNotificationPermission()
        }
    }

    func updateTask(_ task: Task, title: String, date: Date, source: String = "unknown") {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }

        // 編集後に古い内容へ戻さない
        undoHistory.removeAll { $0.task.id == task.id }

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

        rescheduleNotifications()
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

        rescheduleNotifications()
    }

    /// 通知の許可を求め、許可されたら予約する
    func requestNotificationPermission(source: String = "task_action") {
        UserDefaults.standard.removeObject(forKey: declinedNotificationsKey)
        requestNotificationPermissionIfNeeded(source: source) { [weak self] isAuthorized in
            guard isAuthorized else { return }
            self?.rescheduleNotifications()
        }
    }

    var hasDeclinedNotifications: Bool {
        UserDefaults.standard.bool(forKey: declinedNotificationsKey)
    }

    func declineNotifications() {
        UserDefaults.standard.set(true, forKey: declinedNotificationsKey)
    }

    func completeTask(_ task: Task, source: String = "unknown") {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }

        let originalTask = tasks[index]
        let wasOverdue = tasks[index].scheduledDate < Calendar.current.startOfDay(for: Date())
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
        }

        recordUndo(TaskUndoAction(
            kind: .completed,
            task: originalTask,
            index: index,
            wasInCompletedList: false,
            completionCount: nextCompletionCount,
            nextDate: nextReviewDate
        ))
        saveTasks()
        rescheduleNotifications()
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

    /// 覚えていなかったタスクを、1日後の復習からやり直す
    func markForgotten(_ task: Task, source: String = "unknown") {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        let originalTask = tasks[index]
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        tasks[index].stage = .oneDayLater
        tasks[index].completionCount = 1
        tasks[index].scheduledDate = applyingPreferredTime(to: tomorrow)

        recordUndo(TaskUndoAction(
            kind: .forgotten,
            task: originalTask,
            index: index,
            wasInCompletedList: false,
            completionCount: 1,
            nextDate: tasks[index].scheduledDate
        ))
        saveTasks()
        rescheduleNotifications()
        AnalyticsService.shared.log("task_forgotten", parameters: [
            "source": source,
            "review_number": originalTask.completionCount + 1
        ])
    }

    /// 完了したタスクを、今日の1回目の復習として始め直す
    func restartTask(_ task: Task, source: String = "unknown") {
        guard let index = completedTasks.firstIndex(where: { $0.id == task.id }) else { return }
        let originalTask = completedTasks.remove(at: index)
        var restartedTask = originalTask
        restartedTask.stage = .oneHourLater
        restartedTask.completionCount = 0
        restartedTask.scheduledDate = applyingPreferredTime(to: Date())
        tasks.append(restartedTask)

        recordUndo(TaskUndoAction(
            kind: .restarted,
            task: originalTask,
            index: index,
            wasInCompletedList: true,
            completionCount: 0
        ))
        saveTasks()
        rescheduleNotifications()
        AnalyticsService.shared.log("task_restarted", parameters: ["source": source])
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
        recordUndo(TaskUndoAction(
            kind: .deleted,
            task: activeIndex != nil ? tasks[index] : completedTasks[index],
            index: index,
            wasInCompletedList: activeIndex == nil,
            completionCount: task.completionCount
        ))
        tasks.removeAll { $0.id == task.id }
        completedTasks.removeAll { $0.id == task.id }
        saveTasks()
        rescheduleNotifications()
        AnalyticsService.shared.log("task_deleted", parameters: [
            "source": source,
            "list": list,
            "review_number": task.completionCount + 1
        ])
    }

    /// 直前の操作を取り消し、通知も元の予定へ戻す
    func undoLastAction() {
        guard let action = undoHistory.popLast() else { return }

        tasks.removeAll { $0.id == action.task.id }
        completedTasks.removeAll { $0.id == action.task.id }
        if action.wasInCompletedList {
            completedTasks.insert(action.task, at: min(action.index, completedTasks.count))
        } else {
            var task = action.task
            task.scheduledDate = applyingPreferredTime(to: task.scheduledDate)
            tasks.insert(task, at: min(action.index, tasks.count))
        }

        if action.kind == .completed {
            let defaults = UserDefaults.standard
            let count = defaults.integer(forKey: reviewCompletionCountKey)
            defaults.set(max(count - 1, 0), forKey: reviewCompletionCountKey)
        }
        saveTasks()
        rescheduleNotifications()
        AnalyticsService.shared.log("task_action_undone", parameters: [
            "action": String(describing: action.kind),
            "review_number": action.task.completionCount + 1
        ])
    }

    func dismissUndo() {
        undoHistory.removeAll()
    }

    private func recordUndo(_ action: TaskUndoAction) {
        undoHistory.append(action)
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

    /// 復習がある日ごとに1通だけ、その日の件数をまとめて予約し直す
    private func rescheduleNotifications() {
        #if DEBUG
        if StoreScreenshotConfiguration.isEnabled { return }
        #endif

        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { [weak self] settings in
            // 続けて呼ばれても必ず最新のタスクで予約するよう、メインスレッドで読み直す
            DispatchQueue.main.async {
                guard let self else { return }
                center.removeAllPendingNotificationRequests()

                let endOfToday = Calendar.current.date(byAdding: .day, value: 1, to: self.currentDay) ?? Date()
                if !self.tasks.contains(where: { $0.scheduledDate < endOfToday }) {
                    center.removeAllDeliveredNotifications()
                }

                guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else {
                    return
                }
                let requests = self.dailyNotificationRequests()
                for request in requests {
                    center.add(request) { error in
                        guard let error else { return }
                        AnalyticsService.shared.record(error, context: "notification_schedule")
                        AnalyticsService.shared.log("notification_schedule_failed")
                    }
                }
                AnalyticsService.shared.log("notification_scheduled", parameters: [
                    "scheduled_day_count": requests.count
                ])
            }
        }
    }

    private func dailyNotificationRequests(now: Date = Date()) -> [UNNotificationRequest] {
        let calendar = Calendar.current
        let tasksByDay = Dictionary(grouping: tasks.filter { $0.scheduledDate > now }) {
            calendar.startOfDay(for: $0.scheduledDate)
        }

        return tasksByDay.keys.sorted().prefix(maxScheduledNotificationDays).compactMap { day in
            guard let dayTasks = tasksByDay[day]?.sorted(by: { $0.createdAt < $1.createdAt }),
                  let first = dayTasks.first else { return nil }

            let content = UNMutableNotificationContent()
            content.sound = .default
            if dayTasks.count == 1 {
                content.title = "復習の時間です"
                content.body = first.title
            } else {
                content.title = "今日の復習は\(dayTasks.count)件です"
                let names = dayTasks.prefix(2).map { "「\($0.title)」" }.joined()
                let rest = dayTasks.count - 2
                content.body = rest > 0 ? "\(names)ほか\(rest)件" : names
            }

            let components = calendar.dateComponents(
                [.year, .month, .day, .hour, .minute],
                from: first.scheduledDate
            )
            return UNNotificationRequest(
                identifier: "daily-review-\(components.year ?? 0)-\(components.month ?? 0)-\(components.day ?? 0)",
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            )
        }
    }

    private func saveTasks() {
        #if DEBUG
        // 撮影用のサンプルで本来のデータを上書きしない
        if StoreScreenshotConfiguration.isEnabled { return }
        #endif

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
