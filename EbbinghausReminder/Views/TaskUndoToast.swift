import SwiftUI

/// 完了・やり直し・削除の直後に、次の復習日と「取り消す」を示す。
private struct TaskUndoToast: View {
    @EnvironmentObject private var taskManager: TaskManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filledCount: Int
    @State private var didAppear = false
    let action: TaskUndoAction

    init(action: TaskUndoAction) {
        self.action = action
        _filledCount = State(initialValue: action.task.completionCount)
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(Color("CardBackground"))
                .symbolEffect(.bounce, value: action.isFullyCompleted && didAppear && !reduceMotion)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                Text(action.message)
                    .font(.subheadline.bold())
                    .foregroundColor(Color("CardBackground"))
                    .fixedSize(horizontal: false, vertical: true)
                if action.kind != .deleted {
                    ReviewProgressTrack(
                        completedCount: filledCount,
                        dotSize: 9,
                        filledColor: Color("CardBackground"),
                        emptyColor: Color("CardBackground").opacity(0.35)
                    )
                }
            }
            Spacer(minLength: 8)
            Button {
                withAnimation { taskManager.undoLastAction() }
            } label: {
                Text("取り消す")
                    .font(.subheadline.bold())
                    .underline()
                    .foregroundColor(Color("CardBackground"))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color("TextColor").opacity(0.9), in: RoundedRectangle(cornerRadius: 16))
        .frame(maxWidth: 480)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .onAppear {
            didAppear = true
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.45).delay(0.25)) {
                filledCount = action.completionCount
            }
        }
    }

    private var icon: String {
        switch action.kind {
        case .deleted: return "trash"
        case .forgotten: return "arrow.uturn.backward.circle.fill"
        case .restarted: return "arrow.counterclockwise.circle.fill"
        case .completed: return action.isFullyCompleted ? "trophy.fill" : "checkmark.circle.fill"
        }
    }
}

private struct TaskUndoToastModifier: ViewModifier {
    @EnvironmentObject private var taskManager: TaskManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let action = taskManager.undoAction {
                    TaskUndoToast(action: action)
                        .id(action.id)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.25), value: taskManager.undoAction?.id)
    }
}

extension View {
    func taskUndoToast() -> some View {
        modifier(TaskUndoToastModifier())
    }
}
