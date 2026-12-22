import SwiftUI

struct TodayTaskView: View {
    @EnvironmentObject private var taskManager: TaskManager
    @ObservedObject private var profileStore = UserProfileStore.shared
    @AppStorage("hasDismissedProfileCard") private var hasDismissedProfileCard = false
    @AppStorage("taskSortOption") private var sortOptionRawValue = TaskSortOption.scheduledDate.rawValue

    @State private var formRoute: TaskFormRoute?
    @State private var isShowingProfile = false

    var body: some View {
        VStack(spacing: 0) {
            header

            if overdueTasks.isEmpty && todayTasks.isEmpty {
                if shouldShowProfileCard {
                    profileCard
                        .padding(.horizontal, 20)
                }
                emptyState
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                sortPicker
                taskList
            }
        }
        .readableWidth()
        .background(Color("BackgroundColor").ignoresSafeArea())
        .taskUndoToast()
        .sheet(item: $formRoute) { route in
            TaskFormSheet(mode: route.mode, source: "today")
        }
        .sheet(isPresented: $isShowingProfile) {
            UserProfileSheet(store: profileStore, source: "today_card")
        }
        .onChange(of: sortOptionRawValue) { _, newValue in
            AnalyticsService.shared.log("task_sort_changed", parameters: [
                "source": "today",
                "sort": newValue
            ])
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Text("今日のタスク")
                .font(.title2.bold())
                .foregroundColor(Color("PrimaryColor"))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            HeaderActions(source: "today", onAdd: addTask)
        }
        .foregroundColor(Color("PrimaryColor"))
        .padding(.leading, 20)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var emptyState: some View {
        if let nextTask = taskManager.tasks.min(by: { $0.scheduledDate < $1.scheduledDate }) {
            ContentUnavailableView {
                Label("今日の復習はありません", systemImage: "checkmark.circle")
            } description: {
                Text("次は\(nextTask.scheduledDate.formatted(.dateTime.month().day().weekday()))の「\(nextTask.title)」です。")
                    .foregroundColor(Color("GrayTextColor"))
            }
        } else {
            ContentUnavailableView {
                Label("覚えたいことを追加しましょう", systemImage: "square.and.pencil")
            } description: {
                Text("登録すると、忘れやすいタイミングで復習日をお知らせします。")
                    .foregroundColor(Color("GrayTextColor"))
            } actions: {
                Button("タスクを追加", action: addTask)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(Color("PrimaryColor"))
            }
        }
    }

    private var sortPicker: some View {
        HStack {
            if !overdueTasks.isEmpty {
                Label("期限切れ \(overdueTasks.count)件", systemImage: "exclamationmark.circle.fill")
                    .font(.subheadline.bold())
                    .foregroundColor(Color("OverdueTextColor"))
            }
            Spacer()
            TaskSortMenu(selection: $sortOptionRawValue)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    /// 復習を1回終えた人にだけ、任意のアンケートを邪魔にならない形で案内する
    private var shouldShowProfileCard: Bool {
        #if DEBUG
        if StoreScreenshotConfiguration.isEnabled { return false }
        #endif
        return !hasDismissedProfileCard
            && profileStore.answeredCount == 0
            && (!taskManager.completedTasks.isEmpty || taskManager.tasks.contains { $0.completionCount > 0 })
    }

    private var profileCard: some View {
        HStack(spacing: 4) {
            Button {
                AnalyticsService.shared.log("user_profile_opened", parameters: ["source": "today_card"])
                isShowingProfile = true
            } label: {
                Label("アプリ改善のため、4つの質問に答える（任意）", systemImage: "person.crop.circle")
                    .font(.subheadline)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            Button {
                withAnimation { hasDismissedProfileCard = true }
            } label: {
                Image(systemName: "xmark")
                    .font(.footnote.bold())
                    .foregroundColor(Color("GrayTextColor"))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("質問の案内を閉じる")
        }
        .foregroundColor(Color("PrimaryColor"))
    }

    private var taskList: some View {
        List {
            if !overdueTasks.isEmpty {
                Section("期限切れ") {
                    ForEach(overdueTasks) { task in
                        taskRow(task, isOverdue: true)
                    }
                }
            }

            if !todayTasks.isEmpty {
                Section("今日") {
                    ForEach(todayTasks) { task in
                        taskRow(task, isOverdue: false)
                    }
                }
            }

            if shouldShowProfileCard {
                Section {
                    profileCard
                        .listRowBackground(Color("CardBackground"))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color("BackgroundColor"))
        .listStyle(.insetGrouped)
    }

    private func taskRow(_ task: Task, isOverdue: Bool) -> some View {
        TaskRow(
            task: task,
            dateText: isOverdue ? task.scheduledDate.formatted(.dateTime.month().day()) : nil,
            isOverdue: isOverdue,
            onEdit: { formRoute = .edit(task) },
            onComplete: { taskManager.completeTask(task, source: "today") },
            onForget: { taskManager.markForgotten(task, source: "today") },
            onDelete: { taskManager.deleteTask(task, source: "today") }
        )
    }

    private var overdueTasks: [Task] {
        sortOption.sorted(taskManager.tasks.filter {
            $0.scheduledDate < taskManager.currentDay
        })
    }

    private var todayTasks: [Task] {
        sortOption.sorted(taskManager.tasks.filter {
            Calendar.current.isDate($0.scheduledDate, inSameDayAs: taskManager.currentDay)
        })
    }

    private var sortOption: TaskSortOption {
        TaskSortOption(rawValue: sortOptionRawValue) ?? .scheduledDate
    }

    private func addTask() {
        AnalyticsService.shared.log("task_add_button_tapped", parameters: ["source": "today"])
        formRoute = .add(Date())
    }
}

/// 並び順の選択メニュー。
struct TaskSortMenu: View {
    @Binding var selection: String

    var body: some View {
        Menu {
            Picker("並び順", selection: $selection) {
                ForEach(TaskSortOption.allCases) { option in
                    Text(option.displayName).tag(option.rawValue)
                }
            }
        } label: {
            Label(
                (TaskSortOption(rawValue: selection) ?? .scheduledDate).displayName,
                systemImage: "arrow.up.arrow.down"
            )
            .font(.subheadline)
        }
        .accessibilityLabel("並び順")
        .accessibilityValue((TaskSortOption(rawValue: selection) ?? .scheduledDate).displayName)
    }
}

#Preview {
    TodayTaskView()
        .environmentObject(TaskManager())
        .environmentObject(SupportSubscriptionStore())
}
