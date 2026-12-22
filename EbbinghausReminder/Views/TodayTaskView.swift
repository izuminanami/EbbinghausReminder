import SwiftUI

struct TodayTaskView: View {
    @EnvironmentObject private var taskManager: TaskManager
    @EnvironmentObject private var subscriptionStore: SupportSubscriptionStore
    @AppStorage("taskSortOption") private var sortOptionRawValue = TaskSortOption.scheduledDate.rawValue

    @State private var formRoute: TaskFormRoute?
    @State private var isShowingSettings = false
    @State private var isShowingSupport = false

    var body: some View {
        VStack(spacing: 0) {
            header

            if overdueTasks.isEmpty && todayTasks.isEmpty {
                emptyState
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                sortPicker
                taskList
            }
        }
        .background(Color("BackgroundColor").ignoresSafeArea())
        .taskUndoToast()
        .sheet(item: $formRoute) { route in
            TaskFormSheet(mode: route.mode, source: "today")
        }
        .sheet(isPresented: $isShowingSettings) {
            SettingsView()
        }
        .sheet(isPresented: $isShowingSupport) {
            SupportDeveloperView(source: "today")
                .environmentObject(subscriptionStore)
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
            SupportSubscriptionButton(isPresented: $isShowingSupport, source: "today")
            Button {
                AnalyticsService.shared.log("settings_opened", parameters: ["source": "today"])
                isShowingSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .headerIcon()
            }
            .accessibilityLabel("設定と使い方")
            Button(action: addTask) {
                Image(systemName: "plus.circle.fill")
                    .headerIcon()
            }
            .accessibilityLabel("タスクを追加")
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
                    .foregroundColor(Color("DeleteColor"))
            }
            Spacer()
            TaskSortMenu(selection: $sortOptionRawValue)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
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
            onDelete: { taskManager.deleteTask(task, source: "today") }
        )
    }

    private var overdueTasks: [Task] {
        let startOfToday = Calendar.current.startOfDay(for: Date())
        return sortOption.sorted(taskManager.tasks.filter {
            $0.scheduledDate < startOfToday
        })
    }

    private var todayTasks: [Task] {
        sortOption.sorted(taskManager.tasks.filter {
            Calendar.current.isDateInToday($0.scheduledDate)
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

extension Image {
    /// ヘッダー用アイコン。タップ領域を44pt以上にする。
    func headerIcon() -> some View {
        font(.title2)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

#Preview {
    TodayTaskView()
        .environmentObject(TaskManager())
        .environmentObject(SupportSubscriptionStore())
}
