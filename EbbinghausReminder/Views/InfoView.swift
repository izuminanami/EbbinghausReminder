import SwiftUI

/// 設定から開く使い方の説明。
struct InfoView: View {
    var body: some View {
        List {
            Section("アプリの概要") {
                Text("エビングハウスの忘却曲線に基づき、効率的に記憶を定着させるための復習リマインダーです。")
                    .foregroundColor(Color("TextColor"))
            }

            Section("復習の流れ") {
                InfoRow(icon: "plus.circle", text: "覚えたいことを追加")
                InfoRow(icon: "1.circle", text: "1回目の完了 → 1日後に再表示")
                InfoRow(icon: "2.circle", text: "2回目の完了 → 1週間後に再表示")
                InfoRow(icon: "3.circle", text: "3回目の完了 → 1か月後に再表示")
                InfoRow(icon: "trophy", text: "4回目の完了 → 「完了したタスク」へ")
            }

            Section("便利な操作") {
                InfoRow(icon: "hand.tap", text: "タスクをタップで編集、左スワイプで削除")
                InfoRow(icon: "arrow.uturn.backward", text: "覚えていなかったら、右スワイプの「忘れていた」で1日後からやり直し")
                InfoRow(icon: "arrow.counterclockwise", text: "完了したタスクは「復習中のタスク ⌄」から開いて、もう一度復習できます")
                InfoRow(icon: "clock.arrow.circlepath", text: "完了・やり直し・削除の直後は「取り消す」で元に戻せます")
                InfoRow(icon: "arrow.up.arrow.down", text: "復習日・登録日・名前で並べ替え")
                InfoRow(icon: "calendar", text: "予定マーク付きカレンダーで日程を確認")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color("BackgroundColor").ignoresSafeArea())
        .navigationTitle("使い方")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            AnalyticsService.shared.log("info_opened", parameters: ["source": "settings"])
            AnalyticsService.shared.screen("info")
        }
    }
}

private struct InfoRow: View {
    let icon: String
    let text: String

    var body: some View {
        Label {
            Text(text)
                .foregroundColor(Color("TextColor"))
        } icon: {
            Image(systemName: icon)
                .foregroundColor(Color("PrimaryColor"))
        }
    }
}

#Preview {
    NavigationStack { InfoView() }
}
