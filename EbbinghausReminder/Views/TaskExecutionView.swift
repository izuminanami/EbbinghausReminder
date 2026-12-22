import SwiftUI

struct TaskExecutionView: View {
    @EnvironmentObject private var taskManager: TaskManager
    @EnvironmentObject private var subscriptionStore: SupportSubscriptionStore
    @AppStorage("taskSortOption") private var sortOptionRawValue = TaskSortOption.scheduledDate.rawValue

    @State private var isShowingCompleted = false
    @State private var isShowingSupport = false
    @State private var formRoute: TaskFormRoute?

    var body: some View {
        VStack(spacing: 0) {
            header

            if displayedTasks.isEmpty {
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
            TaskFormSheet(mode: route.mode, source: "task_list")
        }
        .sheet(isPresented: $isShowingSupport) {
            SupportDeveloperView(source: "task_list")
                .environmentObject(subscriptionStore)
        }
        .onChange(of: sortOptionRawValue) { _, newValue in
            AnalyticsService.shared.log("task_sort_changed", parameters: [
                "source": "task_list",
                "sort": newValue
            ])
        }
        .onChange(of: isShowingCompleted) { _, isCompleted in
            AnalyticsService.shared.log("task_list_filter_changed", parameters: [
                "filter": isCompleted ? "completed" : "active"
            ])
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Menu {
                Picker("表示するタスク", selection: $isShowingCompleted.animation()) {
                    Label("復習中", systemImage: "arrow.triangle.2.circlepath").tag(false)
                    Label("完了", systemImage: "checkmark.circle").tag(true)
                }
            } label: {
                HStack(spacing: 6) {
                    Text(isShowingCompleted ? "完了したタスク" : "復習中のタスク")
                        .font(.title2.bold())
                    Image(systemName: "chevron.down")
                        .font(.subheadline.bold())
                        .accessibilityHidden(true)
                }
                .foregroundColor(Color("PrimaryColor"))
            }

            Spacer()

            SupportSubscriptionButton(isPresented: $isShowingSupport, source: "task_list")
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
        if isShowingCompleted {
            ContentUnavailableView {
                Label("完了したタスクはまだありません", systemImage: "trophy")
            } description: {
                Text("4回の復習を終えたタスクがここに並びます。")
                    .foregroundColor(Color("GrayTextColor"))
            }
        } else {
            ContentUnavailableView {
                Label("復習中のタスクはありません", systemImage: "arrow.triangle.2.circlepath")
            } description: {
                Text("覚えたいことを登録すると、復習日を自動で組み立てます。")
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
            Text("\(displayedTasks.count)件")
                .font(.subheadline)
                .foregroundColor(Color("GrayTextColor"))
            Spacer()
            TaskSortMenu(selection: $sortOptionRawValue)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    private var taskList: some View {
        List {
            ForEach(displayedTasks) { task in
                TaskRow(
                    task: task,
                    dateText: task.scheduledDate.formatted(.dateTime.year().month().day()),
                    isOverdue: !isShowingCompleted
                        && task.scheduledDate < Calendar.current.startOfDay(for: Date()),
                    isCompleted: isShowingCompleted,
                    onEdit: { formRoute = .edit(task) },
                    onComplete: { taskManager.completeTask(task, source: "task_list") },
                    onDelete: { taskManager.deleteTask(task, source: "task_list") }
                )
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color("BackgroundColor"))
        .listStyle(.insetGrouped)
    }

    private var displayedTasks: [Task] {
        let sortOption = TaskSortOption(rawValue: sortOptionRawValue) ?? .scheduledDate
        return sortOption.sorted(isShowingCompleted ? taskManager.completedTasks : taskManager.tasks)
    }

    private func addTask() {
        AnalyticsService.shared.log("task_add_button_tapped", parameters: ["source": "task_list"])
        formRoute = .add(Date())
    }
}

#Preview {
    TaskExecutionView()
        .environmentObject(TaskManager())
        .environmentObject(SupportSubscriptionStore())
}
