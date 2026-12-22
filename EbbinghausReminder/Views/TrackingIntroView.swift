import SwiftUI

/// トラッキング許可のシステムダイアログの直前に出す説明。
/// Appleの指針に沿い、許可を促さず、ダイアログへ進むボタンだけを置く。
struct TrackingIntroView: View {
    let onContinue: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 44))
                    .foregroundColor(Color("PrimaryColor"))
                    .accessibilityHidden(true)
                Text("広告についての確認")
                    .font(.title2.bold())
                    .foregroundColor(Color("TextColor"))
                Text("このアプリは広告を表示しています。次の画面で、広告の表示と効果測定のためのトラッキングを許可するか選べます。どちらを選んでも、復習の機能は変わりません。")
                    .foregroundColor(Color("GrayTextColor"))
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
            .padding(.top, 36)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            Button(action: onContinue) {
                Text("次へ").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Color("PrimaryColor"))
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
        }
        .background(Color("BackgroundColor").ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled()
    }
}

#Preview {
    TrackingIntroView(onContinue: {})
}
