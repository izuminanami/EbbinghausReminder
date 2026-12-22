import SwiftUI

/// タスクの追加・編集で共用する入力シート。
struct TaskFormSheet: View {
    enum Mode {
        case add(initialDate: Date)
        case edit(Task)
    }

    @EnvironmentObject private var taskManager: TaskManager
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTitleFocused: Bool
    @State private var title: String
    @State private var date: Date

    private let mode: Mode
    private let source: String
    private let originalTitle: String
    private let originalDate: Date
    private let earliestDate: Date

    init(mode: Mode, source: String) {
        self.mode = mode
        self.source = source

        let today = Calendar.current.startOfDay(for: Date())
        switch mode {
        case .add(let initialDate):
            originalTitle = ""
            originalDate = max(initialDate, today)
            earliestDate = today
            _title = State(initialValue: "")
            _date = State(initialValue: max(initialDate, today))
        case .edit(let task):
            originalTitle = task.title
            originalDate = task.scheduledDate
            // 期限切れタスクは元の日付のまま名前だけ直せるようにする
            earliestDate = min(Calendar.current.startOfDay(for: task.scheduledDate), today)
            _title = State(initialValue: task.title)
            _date = State(initialValue: task.scheduledDate)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("例：英単語 1〜50", text: $title)
                        .focused($isTitleFocused)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .accessibilityLabel("タスク名")
                } header: {
                    Text("覚えたいこと")
                }

                Section {
                    DatePicker(
                        dateLabel,
                        selection: $date,
                        in: earliestDate...,
                        displayedComponents: .date
                    )
                } footer: {
                    Text(notificationText)
                }

                if case .edit(let task) = mode, task.completionCount > 0 {
                    Section {
                        Button("忘れていたので、1日後からやり直す") {
                            taskManager.markForgotten(task, source: source)
                            dismiss()
                        }
                    } footer: {
                        Text("復習の進み具合を1回目の完了直後に戻します。")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color("BackgroundColor").ignoresSafeArea())
            .navigationTitle(isEditing ? "タスクを編集" : "タスクを追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? "保存" : "追加", action: save)
                        .disabled(trimmedTitle.isEmpty)
                }
            }
        }
        .tint(Color("PrimaryColor"))
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(title != originalTitle || !Calendar.current.isDate(date, inSameDayAs: originalDate))
        .onAppear(perform: handleAppear)
    }

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private var dateLabel: String {
        isEditing ? "次の復習日" : "最初に復習する日"
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var notificationText: String {
        let time = taskManager.preferredNotificationTime
        let timeText = time.formatted(date: .omitted, time: .shortened)
        let isPast = date < Calendar.current.startOfDay(for: Date())
            || (Calendar.current.isDateInToday(date) && time <= Date())
        return isPast
            ? "通知時刻（\(timeText)）を過ぎているため、この日の通知は届きません。"
            : "通知時刻は\(timeText)です。設定から変更できます。"
    }

    private func handleAppear() {
        switch mode {
        case .add:
            isTitleFocused = true
            AnalyticsService.shared.screen("task_add")
            AnalyticsService.shared.log("task_add_opened", parameters: ["source": source])
        case .edit(let task):
            AnalyticsService.shared.screen("task_edit")
            AnalyticsService.shared.log("task_edit_opened", parameters: [
                "source": source,
                "review_number": task.completionCount + 1
            ])
        }
    }

    private func save() {
        guard !trimmedTitle.isEmpty else { return }
        switch mode {
        case .add:
            taskManager.addTask(title: trimmedTitle, date: date, source: source)
        case .edit(let task):
            taskManager.updateTask(task, title: trimmedTitle, date: date, source: source)
        }
        dismiss()
    }
}

/// 各タブから開くタスク入力シートの種類。
enum TaskFormRoute: Identifiable {
    case add(Date)
    case edit(Task)

    var id: String {
        switch self {
        case .add: return "add"
        case .edit(let task): return task.id.uuidString
        }
    }

    var mode: TaskFormSheet.Mode {
        switch self {
        case .add(let date): return .add(initialDate: date)
        case .edit(let task): return .edit(task)
        }
    }
}

#Preview {
    TaskFormSheet(mode: .add(initialDate: Date()), source: "preview")
        .environmentObject(TaskManager())
}
