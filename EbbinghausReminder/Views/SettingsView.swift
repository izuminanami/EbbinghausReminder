import SwiftUI
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject private var taskManager: TaskManager
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var notificationTime = Date()
    @State private var notificationStatus: UNAuthorizationStatus?
    @State private var isShowingProfile = false
    @ObservedObject private var profileStore = UserProfileStore.shared

    var body: some View {
        NavigationStack {
            Form {
                notificationSection

                Section {
                    NavigationLink {
                        InfoView()
                    } label: {
                        Label("使い方", systemImage: "questionmark.circle")
                    }
                }

                Section {
                    Button {
                        AnalyticsService.shared.log("user_profile_opened", parameters: ["source": "settings"])
                        isShowingProfile = true
                    } label: {
                        LabeledContent {
                            Text(profileStore.answeredCount == 0 ? "未回答" : "\(profileStore.answeredCount)/4")
                        } label: {
                            Label {
                                Text("あなたについて（任意）")
                                    .foregroundColor(Color("TextColor"))
                            } icon: {
                                Image(systemName: "person.crop.circle")
                            }
                        }
                    }
                } footer: {
                    Text("回答はアプリ改善の参考にします。")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color("BackgroundColor").ignoresSafeArea())
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
        .tint(Color("PrimaryColor"))
        .sheet(isPresented: $isShowingProfile) {
            UserProfileSheet(store: profileStore)
        }
        .onAppear {
            notificationTime = taskManager.preferredNotificationTime
            refreshNotificationStatus()
            AnalyticsService.shared.screen("settings")
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                refreshNotificationStatus()
            }
        }
    }

    private var notificationSection: some View {
        Section {
            LabeledContent {
                if notificationStatus == .denied {
                    Button("設定を開く") {
                        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                        AnalyticsService.shared.log("system_notification_settings_opened")
                        UIApplication.shared.open(url)
                    }
                }
            } label: {
                Label {
                    Text(notificationStatusText)
                } icon: {
                    Image(systemName: notificationStatusIcon)
                        .foregroundColor(notificationStatusColor)
                }
            }

            DatePicker(
                "通知時刻",
                selection: $notificationTime,
                displayedComponents: .hourAndMinute
            )

            Button(isTimeChanged ? "時刻を保存" : "保存済み") {
                taskManager.updateNotificationTime(to: notificationTime, source: "settings")
            }
            .disabled(!isTimeChanged)
        } header: {
            Text("復習の通知")
        } footer: {
            Text("保存すると、復習中のタスクの通知がすべてこの時刻に変わります。")
        }
    }

    private var isTimeChanged: Bool {
        let components = Calendar.current.dateComponents([.hour, .minute], from: notificationTime)
        return components.hour != taskManager.notificationHour
            || components.minute != taskManager.notificationMinute
    }

    private var notificationStatusText: String {
        switch notificationStatus {
        case .authorized, .provisional, .ephemeral:
            return "通知は有効です"
        case .denied:
            return "通知がオフです"
        case .notDetermined:
            return "最初のタスク追加時に確認します"
        case nil:
            return "通知の状態を確認中"
        @unknown default:
            return "通知状態を確認できません"
        }
    }

    private var notificationStatusIcon: String {
        switch notificationStatus {
        case .authorized, .provisional, .ephemeral:
            return "checkmark.circle.fill"
        case .denied:
            return "exclamationmark.circle.fill"
        case .notDetermined:
            return "questionmark.circle.fill"
        case nil:
            return "ellipsis.circle"
        @unknown default:
            return "questionmark.circle.fill"
        }
    }

    private var notificationStatusColor: Color {
        switch notificationStatus {
        case .authorized, .provisional, .ephemeral:
            return .green
        case .denied:
            return Color("DeleteColor")
        case .notDetermined:
            return Color("PrimaryColor")
        case nil:
            return Color("GrayTextColor")
        @unknown default:
            return Color("GrayTextColor")
        }
    }

    private func refreshNotificationStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async {
                notificationStatus = settings.authorizationStatus
                let status = Self.analyticsStatus(settings.authorizationStatus)
                AnalyticsService.shared.log("notification_status_viewed", parameters: ["status": status])
                AnalyticsService.shared.setUserProperty(status, forName: "notification_status")
            }
        }
    }

    private static func analyticsStatus(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .authorized: return "authorized"
        case .provisional: return "provisional"
        case .ephemeral: return "ephemeral"
        case .denied: return "denied"
        case .notDetermined: return "not_determined"
        @unknown default: return "unknown"
        }
    }
}
