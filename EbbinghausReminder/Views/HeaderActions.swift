import SwiftUI

/// 3つのタブで共用する、ヘッダー右側の操作（支援・設定・追加）。
struct HeaderActions: View {
    @EnvironmentObject private var subscriptionStore: SupportSubscriptionStore
    @State private var isShowingSettings = false
    @State private var isShowingSupport = false
    let source: String
    let onAdd: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            SupportSubscriptionButton(isPresented: $isShowingSupport, source: source)
            Button {
                AnalyticsService.shared.log("settings_opened", parameters: ["source": source])
                isShowingSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .headerIcon()
            }
            .accessibilityLabel("設定と使い方")
            Button(action: onAdd) {
                Image(systemName: "plus.circle.fill")
                    .headerIcon()
            }
            .accessibilityLabel("タスクを追加")
        }
        .foregroundColor(Color("PrimaryColor"))
        .sheet(isPresented: $isShowingSettings) {
            SettingsView()
                // ヘッダーの青い文字色をシートに引き継がない
                .foregroundColor(nil)
        }
        .sheet(isPresented: $isShowingSupport) {
            SupportDeveloperView(source: source)
                .environmentObject(subscriptionStore)
                .foregroundColor(nil)
        }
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

extension View {
    /// iPadで一覧が横に伸びすぎないよう、読みやすい幅に収めて中央に置く。
    func readableWidth(_ maxWidth: CGFloat = 720) -> some View {
        frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
    }
}
