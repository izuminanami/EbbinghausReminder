import SwiftUI

/// 4回の復習のうち、何回終わったかを示す。間隔は1日・1週間・1か月と広がる復習の間隔を表す。
struct ReviewProgressTrack: View {
    let completedCount: Int
    var dotSize: CGFloat = 6
    var filledColor = Color("PrimaryColor")
    var emptyColor = Color("GrayTextColor").opacity(0.35)

    private let gaps: [CGFloat] = [0.5, 1, 1.8]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<4, id: \.self) { index in
                Circle()
                    .fill(index < completedCount ? filledColor : emptyColor)
                    .frame(width: dotSize, height: dotSize)
                if index < gaps.count {
                    Rectangle()
                        .fill(index + 1 < completedCount ? filledColor : emptyColor)
                        .frame(width: dotSize * gaps[index], height: 1.5)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// 3つのタブで共用するタスク行。行をタップで編集、丸をタップで完了。
/// 覚えていなかったときは、右スワイプか長押しで1日後からやり直せる。
struct TaskRow: View {
    let task: Task
    var dateText: String?
    var isOverdue = false
    var isCompleted = false
    var onEdit: () -> Void = {}
    var onComplete: () -> Void = {}
    var onForget: () -> Void = {}
    var onRestart: () -> Void = {}
    let onDelete: () -> Void

    @State private var isCompleting = false
    @State private var isConfirmingEarlyCompletion = false

    var body: some View {
        HStack(spacing: 12) {
            if isCompleted {
                summary
                Button {
                    withAnimation { onRestart() }
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.body.bold())
                        .foregroundColor(Color("PrimaryColor"))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("\(task.title)をもう一度復習する")
            } else {
                Button(action: onEdit) { summary }
                    .buttonStyle(.plain)
                    .accessibilityHint("タスクを編集します")

                Button(action: requestCompletion) {
                    Image(systemName: isCompleting ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundColor(isCompleting ? .green : Color("PrimaryColor"))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .disabled(isCompleting)
                .accessibilityLabel("\(task.title)の復習を完了")
            }
        }
        .padding(.vertical, 2)
        .listRowBackground(Color("CardBackground"))
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if canForget {
                Button {
                    withAnimation { onForget() }
                } label: {
                    Label("忘れていた", systemImage: "arrow.uturn.backward")
                }
                .tint(.orange)
            }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive, action: onDelete) {
                Label("削除", systemImage: "trash")
            }
            .tint(Color("DeleteColor"))
        }
        .contextMenu {
            if isCompleted {
                Button(action: onRestart) {
                    Label("もう一度復習する", systemImage: "arrow.counterclockwise")
                }
            } else {
                Button(action: onEdit) {
                    Label("編集", systemImage: "pencil")
                }
                if canForget {
                    Button(action: onForget) {
                        Label("忘れていた（1日後からやり直す）", systemImage: "arrow.uturn.backward")
                    }
                }
            }
            Button(role: .destructive, action: onDelete) {
                Label("削除", systemImage: "trash")
            }
        }
        .alert("予定日より早く完了しますか？", isPresented: $isConfirmingEarlyCompletion) {
            Button("今日完了する", action: complete)
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text(earlyCompletionMessage)
        }
    }

    private var summary: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(task.title)
                    .foregroundColor(Color("TextColor"))
                    .multilineTextAlignment(.leading)
                if let dateText {
                    Text(dateText)
                        .font(.caption)
                        .foregroundColor(Color(isOverdue ? "OverdueTextColor" : "GrayTextColor"))
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 6) {
                Text(isCompleted ? "完了" : "\(task.completionCount + 1)回目")
                    .font(.subheadline)
                    .foregroundColor(Color("GrayTextColor"))
                ReviewProgressTrack(completedCount: task.completionCount)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var earlyCompletionMessage: String {
        let dateText = task.scheduledDate.formatted(.dateTime.month().day())
        // 4回目は最後の復習なので、次の復習日はない
        let result = task.completionCount >= 3
            ? "これで4回の復習がすべて完了します。"
            : "次の復習日は今日を基準に決まります。"
        return "予定日は\(dateText)です。\(result)"
    }

    /// 1回目は戻す段階がないため、2回目以降だけ「忘れていた」を出す
    private var canForget: Bool {
        !isCompleted && task.completionCount > 0
    }

    private func requestCompletion() {
        let today = Calendar.current.startOfDay(for: Date())
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
        if task.scheduledDate >= tomorrow {
            isConfirmingEarlyCompletion = true
        } else {
            complete()
        }
    }

    private func complete() {
        guard !isCompleting else { return }
        withAnimation { isCompleting = true }
        // チェックが付いたことを見せてから次の復習へ送る
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            withAnimation(.easeInOut(duration: 0.25)) { onComplete() }
            isCompleting = false
        }
    }
}
