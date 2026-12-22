//
//  EbbinghausReminderApp.swift
//  EbbinghausReminder
//
//  Created by 泉七海 on 2025/02/05.
//

import StoreKit
import SwiftUI
import UserNotifications

class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
      didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        TrackingAuthorizationManager.shared.recordLaunchSource(
            launchOptions == nil ? "standard" : "system"
        )
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        AnalyticsService.shared.log("notification_received", parameters: ["app_state": "foreground"])
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        AnalyticsService.shared.log("notification_opened", parameters: [
            "action": response.actionIdentifier == UNNotificationDefaultActionIdentifier ? "default" : "other"
        ])
        NotificationCenter.default.post(name: .openTodayTab, object: nil)
        completionHandler()
    }
}

extension Notification.Name {
    /// 復習の通知を開いたときに「今日のタスク」タブへ移動する
    static let openTodayTab = Notification.Name("openTodayTab")
}

@main
struct EbbinghausReminderApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var taskManager = TaskManager()
    @StateObject private var subscriptionStore = SupportSubscriptionStore()

    init() {
        // タブバーのデザインを変更
        UITabBar.appearance().backgroundColor = UIColor(named: "BackgroundColor")
        UITabBar.appearance().unselectedItemTintColor = UIColor(named: "GrayTextColor")
        UITabBar.appearance().tintColor = UIColor(named: "PrimaryColor")
        UIPageControl.appearance().currentPageIndicatorTintColor = UIColor(named: "PrimaryColor")
        UIPageControl.appearance().pageIndicatorTintColor = UIColor(named: "GrayTextColor")?
            .withAlphaComponent(0.4)
    }

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .environmentObject(taskManager)
                .environmentObject(subscriptionStore)
        }
    }
}

private struct AppRootView: View {
    @EnvironmentObject private var taskManager: TaskManager
    @EnvironmentObject private var subscriptionStore: SupportSubscriptionStore
    @StateObject private var trackingAuthorization = TrackingAuthorizationManager.shared
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var isShowingOnboarding = false
    @State private var didEvaluateOnboarding = false
    @State private var isShowingTrackingIntro = false
    @State private var canPrepareTrackingSDKs = false
    /// 初回は使い始めるまで広告の確認を待つ
    @State private var isTrackingFlowPending = false
    @State private var wasInBackground = false
    @State private var selectedTab = Self.initialTab
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                TabView(selection: $selectedTab) {
                    TodayTaskView()
                        .tag(0)
                        .tabItem {
                            Label("今日のタスク", systemImage: "checklist")
                        }
                    TaskExecutionView()
                        .tag(1)
                        .tabItem {
                            Label("復習中", systemImage: "arrow.triangle.2.circlepath")
                        }
                    TaskCalendarView()
                        .tag(2)
                        .tabItem {
                            Label("カレンダー", systemImage: "calendar")
                        }
                }

                if didEvaluateOnboarding
                    && !isShowingOnboarding
                    && !Self.isStoreScreenshotMode
                    && trackingAuthorization.areSDKsReady
                    && subscriptionStore.hasCheckedEntitlement
                    && !subscriptionStore.isSubscribed {
                    AdMobBannerView(width: geometry.size.width)
                        // タブの操作と広告の誤タップを防ぐ
                        .padding(.top, 12)
                }
            }
        }
        .ignoresSafeArea(.keyboard)
        .background(Color("BackgroundColor").ignoresSafeArea())
        .fullScreenCover(isPresented: $isShowingOnboarding) {
            OnboardingView {
                hasCompletedOnboarding = true
                isTrackingFlowPending = true
                isShowingOnboarding = false
            }
            .environmentObject(taskManager)
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: $isShowingTrackingIntro, onDismiss: { canPrepareTrackingSDKs = true }) {
            TrackingIntroView { isShowingTrackingIntro = false }
        }
        .onAppear(perform: evaluateOnboarding)
        .sensoryFeedback(trigger: taskManager.undoHistory.count) { oldCount, newCount in
            newCount > oldCount && taskManager.undoAction?.kind == .completed ? .success : nil
        }
        .onReceive(NotificationCenter.default.publisher(for: .openTodayTab)) { _ in
            selectedTab = 0
        }
        .onReceive(
            NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)
        ) { _ in
            taskManager.refreshCurrentDay()
        }
        .onChange(of: taskManager.tasks.count) { oldCount, newCount in
            guard isTrackingFlowPending, newCount > oldCount else { return }
            _Concurrency.Task { await beginTrackingFlowAfterFirstTask() }
        }
        .onChange(of: trackingAuthorization.areSDKsReady) { _, isReady in
            // SDKの準備前に設定した属性は送られないため、ここで送り直す
            guard isReady else { return }
            UserProfileStore.shared.applyToAnalytics()
            AnalyticsService.shared.setUserProperty(
                hasCompletedOnboarding ? "completed" : "not_completed",
                forName: "onboarding_status"
            )
        }
        .task(id: taskManager.undoAction?.id) {
            guard let action = taskManager.undoAction else { return }
            AccessibilityNotification.Announcement(action.message).post()
            let seconds = UIAccessibility.isVoiceOverRunning ? 15 : 5
            try? await _Concurrency.Task.sleep(for: .seconds(seconds))
            guard !_Concurrency.Task.isCancelled else { return }
            taskManager.dismissUndo()
        }
        .onChange(of: selectedTab) { _, newValue in
            let screen = Self.screenName(for: newValue)
            AnalyticsService.shared.log("tab_selected", parameters: ["tab": screen])
            AnalyticsService.shared.screen(screen)
        }
        .onChange(of: taskManager.reviewRequestCount) { _, _ in
            guard !Self.isStoreScreenshotMode else { return }
            _Concurrency.Task { @MainActor in
                // 「取り消す」を操作できるよう、完了の通知が消えてから表示する
                while taskManager.undoAction != nil {
                    try? await _Concurrency.Task.sleep(for: .seconds(0.5))
                }
                requestReview()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            AnalyticsService.shared.log("app_lifecycle_changed", parameters: [
                "phase": Self.scenePhaseName(newPhase)
            ])
            if newPhase == .background {
                wasInBackground = true
            } else if newPhase == .active {
                taskManager.refreshCurrentDay()
                if wasInBackground && isTrackingFlowPending { beginTrackingFlow() }
                wasInBackground = false
            }
        }
        .onOpenURL { url in
            guard url.scheme == "ebbinghausreminder" else { return }
            AnalyticsService.shared.log("deep_link_opened", parameters: [
                "destination": url.host ?? "unknown"
            ])
            selectedTab = 0
        }
        .task {
            await subscriptionStore.prepare()
        }
        .task(id: shouldPrepareTrackingSDKs) {
            guard shouldPrepareTrackingSDKs else { return }
            await trackingAuthorization.prepareSDKs()
        }
    }

    private func evaluateOnboarding() {
        guard !didEvaluateOnboarding else { return }
        didEvaluateOnboarding = true
        AnalyticsService.shared.screen(Self.screenName(for: selectedTab))

        if Self.isStoreScreenshotMode {
            isShowingOnboarding = false
            return
        }

        let defaults = UserDefaults.standard
        let onboardingWasEvaluated = defaults.object(forKey: "hasCompletedOnboarding") != nil
        let hasExistingData = defaults.data(forKey: "tasks") != nil
            || defaults.data(forKey: "completedTasks") != nil

        if !onboardingWasEvaluated && hasExistingData {
            hasCompletedOnboarding = true
            AnalyticsService.shared.log("onboarding_migrated_existing_user")
        } else {
            isShowingOnboarding = !hasCompletedOnboarding
        }
        UserProfileStore.shared.applyToAnalytics()
        AnalyticsService.shared.setUserProperty(
            hasCompletedOnboarding ? "completed" : "not_completed",
            forName: "onboarding_status"
        )
        if isShowingOnboarding {
            AnalyticsService.shared.log("onboarding_started")
        } else {
            beginTrackingFlow()
        }
    }

    /// 最初のタスクを追加したあと、通知の許可と重ならないときだけ始める。
    /// 重なるときは、次にアプリへ戻ったときか次回の起動に回す。
    @MainActor
    private func beginTrackingFlowAfterFirstTask() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let willAskNotifications = settings.authorizationStatus == .notDetermined
            && !taskManager.hasDeclinedNotifications
        guard !willAskNotifications else { return }
        // 追加シートが閉じ、一覧に載ったことを見せてから表示する
        try? await _Concurrency.Task.sleep(for: .seconds(1.5))
        guard isTrackingFlowPending else { return }
        beginTrackingFlow()
    }

    /// 許可ダイアログの前に、何のための確認かを説明する
    private func beginTrackingFlow() {
        isTrackingFlowPending = false
        if trackingAuthorization.needsAuthorizationRequest {
            isShowingTrackingIntro = true
        } else {
            canPrepareTrackingSDKs = true
        }
    }

    private static func screenName(for tab: Int) -> String {
        switch tab {
        case 1: return "task_list"
        case 2: return "calendar"
        default: return "today"
        }
    }

    private static func scenePhaseName(_ phase: ScenePhase) -> String {
        switch phase {
        case .active: return "active"
        case .inactive: return "inactive"
        case .background: return "background"
        @unknown default: return "unknown"
        }
    }

    private var shouldPrepareTrackingSDKs: Bool {
        canPrepareTrackingSDKs && !isShowingOnboarding && !Self.isStoreScreenshotMode
    }

    private static var isStoreScreenshotMode: Bool {
        #if DEBUG
        StoreScreenshotConfiguration.isEnabled
        #else
        false
        #endif
    }

    private static var initialTab: Int {
        #if DEBUG
        StoreScreenshotConfiguration.selectedTab
        #else
        0
        #endif
    }
}
