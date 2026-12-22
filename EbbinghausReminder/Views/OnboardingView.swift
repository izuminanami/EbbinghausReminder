import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var taskManager: TaskManager
    @State private var page = 0
    @State private var notificationTime = Date()
    @ObservedObject private var profileStore = UserProfileStore.shared

    private let profilePage = 2
    private let lastPage = 3

    let onFinish: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            HStack {
                Spacer()
                if page < lastPage {
                    Button("あとで") {
                        AnalyticsService.shared.log("onboarding_skipped", parameters: ["page": page])
                        if page == profilePage {
                            profileStore.logSubmitted(source: "onboarding")
                        }
                        onFinish()
                    }
                    .foregroundColor(Color("GrayTextColor"))
                }
            }
            .frame(minHeight: 24)

            TabView(selection: $page) {
                OnboardingPage(
                    icon: "brain.head.profile",
                    title: "復習日は、おまかせ",
                    message: "覚えたい内容を登録するだけ。忘れやすいタイミングに合わせて、次の復習日を自動で組み立てます。"
                )
                .tag(0)

                OnboardingPage(
                    icon: "arrow.triangle.2.circlepath",
                    title: "4回の復習で定着",
                    message: "今日、1日後、1週間後、1か月後。終わったタスクはチェックするだけで次の復習へ進みます。"
                )
                .tag(1)

                profilePageView
                    .tag(profilePage)

                notificationPage
                    .tag(lastPage)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            if page < lastPage {
                Button {
                    AnalyticsService.shared.log("onboarding_next_tapped", parameters: ["from_page": page])
                    if page == profilePage {
                        profileStore.logSubmitted(source: "onboarding")
                    }
                    withAnimation { page += 1 }
                } label: {
                    Text("次へ").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color("PrimaryColor"))
                .controlSize(.large)
            } else {
                VStack(spacing: 12) {
                    Button {
                        taskManager.updateNotificationTime(to: notificationTime, source: "onboarding")
                        AnalyticsService.shared.log("onboarding_completed", parameters: [
                            "notification_choice": "enabled"
                        ])
                        AnalyticsService.shared.setUserProperty("completed", forName: "onboarding_status")
                        onFinish()
                    } label: {
                        Text("通知を設定して始める").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color("PrimaryColor"))
                    .controlSize(.large)

                    Button("通知なしで始める") {
                        AnalyticsService.shared.log("onboarding_completed", parameters: [
                            "notification_choice": "disabled"
                        ])
                        AnalyticsService.shared.setUserProperty("completed", forName: "onboarding_status")
                        onFinish()
                    }
                    .foregroundColor(Color("GrayTextColor"))
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .background(Color("BackgroundColor").ignoresSafeArea())
        .onAppear {
            notificationTime = taskManager.preferredNotificationTime
            AnalyticsService.shared.screen("onboarding_1")
        }
        .onChange(of: page) { _, newPage in
            AnalyticsService.shared.log("onboarding_page_viewed", parameters: ["page": newPage + 1])
            AnalyticsService.shared.screen("onboarding_\(newPage + 1)")
        }
    }

    private var profilePageView: some View {
        OnboardingScrollPage(spacing: 20) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.system(size: 60))
                .foregroundStyle(Color("PrimaryColor"))

            Text("あなたについて")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
                .foregroundColor(Color("TextColor"))

            Text("アプリ改善の参考にします。回答は任意で、あとから歯車ボタンで変更できます。")
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundColor(Color("GrayTextColor"))

            UserProfileFields(store: profileStore)
        }
    }

    private var notificationPage: some View {
        OnboardingScrollPage(spacing: 22) {
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 68))
                .foregroundStyle(Color("PrimaryColor"))

            Text("忘れない時刻を選ぶ")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
                .foregroundColor(Color("TextColor"))

            Text("復習しやすい時刻に、まとめてお知らせします。時刻はあとから歯車ボタンで変更できます。")
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundColor(Color("GrayTextColor"))

            DatePicker(
                "通知時刻",
                selection: $notificationTime,
                displayedComponents: .hourAndMinute
            )
            .datePickerStyle(.wheel)
            .labelsHidden()
        }
    }
}

private struct OnboardingPage: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        OnboardingScrollPage(spacing: 24) {
            Image(systemName: icon)
                .font(.system(size: 72))
                .foregroundStyle(Color("PrimaryColor"))

            Text(title)
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
                .foregroundColor(Color("TextColor"))

            Text(message)
                .font(.title3)
                .multilineTextAlignment(.center)
                .foregroundColor(Color("GrayTextColor"))
        }
        .padding(.horizontal, 8)
    }
}

/// 通常は中央に置き、小さい画面や大きい文字で収まらないときだけスクロールする。
private struct OnboardingScrollPage<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: spacing) { content }
                    .padding(.bottom, 56)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
    }
}

#Preview {
    OnboardingView(onFinish: {})
        .environmentObject(TaskManager())
}
