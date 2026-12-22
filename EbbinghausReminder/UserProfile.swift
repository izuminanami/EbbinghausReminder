import Foundation
import SwiftUI

/// 任意回答のユーザー属性。回答値は選択肢のIDだけをFirebaseユーザープロパティとして送る。
protocol UserProfileOption: CaseIterable, Hashable, Identifiable, RawRepresentable where RawValue == String {
    var label: String { get }
}

extension UserProfileOption {
    var id: String { rawValue }
}

enum UsagePurpose: String, UserProfileOption {
    case entranceExam = "entrance_exam"
    case certification
    case language
    case schoolClass = "school_class"
    case work
    case other

    var label: String {
        switch self {
        case .entranceExam: return "受験勉強"
        case .certification: return "資格・検定"
        case .language: return "語学"
        case .schoolClass: return "学校の授業・テスト"
        case .work: return "仕事"
        case .other: return "その他"
        }
    }
}

enum UserOccupation: String, UserProfileOption {
    case juniorHigh = "junior_high"
    case highSchool = "high_school"
    case university
    case workingAdult = "working_adult"
    case other

    var label: String {
        switch self {
        case .juniorHigh: return "中学生"
        case .highSchool: return "高校生"
        case .university: return "大学・専門学校生"
        case .workingAdult: return "社会人"
        case .other: return "その他"
        }
    }
}

enum UserAgeRange: String, UserProfileOption {
    case under16 = "under_16"
    case age16to18 = "16_18"
    case age19to22 = "19_22"
    case age23to29 = "23_29"
    case age30s = "30s"
    case age40plus = "40_plus"

    var label: String {
        switch self {
        case .under16: return "15歳以下"
        case .age16to18: return "16〜18歳"
        case .age19to22: return "19〜22歳"
        case .age23to29: return "23〜29歳"
        case .age30s: return "30代"
        case .age40plus: return "40代以上"
        }
    }
}

enum AcquisitionSource: String, UserProfileOption {
    case appStoreSearch = "app_store_search"
    case sns
    case friendOrTeacher = "friend_teacher"
    case webArticle = "web_article"
    case other

    var label: String {
        switch self {
        case .appStoreSearch: return "App Storeで検索"
        case .sns: return "SNS"
        case .friendOrTeacher: return "友人・先生"
        case .webArticle: return "Web記事"
        case .other: return "その他"
        }
    }
}

final class UserProfileStore: ObservableObject {
    static let shared = UserProfileStore()

    private enum Key {
        static let purpose = "userProfile.purpose"
        static let occupation = "userProfile.occupation"
        static let ageRange = "userProfile.ageRange"
        static let acquisition = "userProfile.acquisition"
    }

    private let defaults: UserDefaults

    @Published var purpose: UsagePurpose? { didSet { persist(purpose, key: Key.purpose) } }
    @Published var occupation: UserOccupation? { didSet { persist(occupation, key: Key.occupation) } }
    @Published var ageRange: UserAgeRange? { didSet { persist(ageRange, key: Key.ageRange) } }
    @Published var acquisition: AcquisitionSource? { didSet { persist(acquisition, key: Key.acquisition) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        purpose = defaults.string(forKey: Key.purpose).flatMap(UsagePurpose.init(rawValue:))
        occupation = defaults.string(forKey: Key.occupation).flatMap(UserOccupation.init(rawValue:))
        ageRange = defaults.string(forKey: Key.ageRange).flatMap(UserAgeRange.init(rawValue:))
        acquisition = defaults.string(forKey: Key.acquisition).flatMap(AcquisitionSource.init(rawValue:))
    }

    var answeredCount: Int {
        [purpose?.rawValue, occupation?.rawValue, ageRange?.rawValue, acquisition?.rawValue]
            .compactMap { $0 }
            .count
    }

    /// 保存済みの回答をFirebaseへ反映する。起動時と回答保存時に呼ぶ。
    func applyToAnalytics() {
        let analytics = AnalyticsService.shared
        analytics.setUserProperty(purpose?.rawValue ?? "unanswered", forName: "usage_purpose")
        analytics.setUserProperty(occupation?.rawValue ?? "unanswered", forName: "occupation")
        analytics.setUserProperty(ageRange?.rawValue ?? "unanswered", forName: "age_range")
        analytics.setUserProperty(acquisition?.rawValue ?? "unanswered", forName: "acquisition_source")
    }

    func logSubmitted(source: String) {
        applyToAnalytics()
        AnalyticsService.shared.log("user_profile_submitted", parameters: [
            "source": source,
            "answered_count": answeredCount,
            "usage_purpose": purpose?.rawValue ?? "unanswered",
            "occupation": occupation?.rawValue ?? "unanswered",
            "age_range": ageRange?.rawValue ?? "unanswered",
            "acquisition_source": acquisition?.rawValue ?? "unanswered"
        ])
    }

    private func persist<T: RawRepresentable>(_ value: T?, key: String) where T.RawValue == String {
        if let value {
            defaults.set(value.rawValue, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}

/// 回答フォーム。
struct UserProfileFields: View {
    @ObservedObject var store: UserProfileStore

    var body: some View {
        VStack(spacing: 12) {
            row("利用目的", selection: $store.purpose)
            row("立場", selection: $store.occupation)
            row("年代", selection: $store.ageRange)
            row("知ったきっかけ", selection: $store.acquisition)
        }
    }

    private func row<Option: UserProfileOption>(_ title: String, selection: Binding<Option?>) -> some View {
        HStack {
            Text(title)
                .font(.body)
                .foregroundColor(Color("TextColor"))
            Spacer()
            Picker(title, selection: selection) {
                Text("未回答").tag(Option?.none)
                ForEach(Array(Option.allCases)) { option in
                    Text(option.label).tag(Option?.some(option))
                }
            }
            .pickerStyle(.menu)
            .tint(Color("PrimaryColor"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color("CardBackground"))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// 設定と「今日のタスク」の案内から開く回答・変更用シート。
struct UserProfileSheet: View {
    @ObservedObject var store: UserProfileStore
    var source = "settings"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("アプリ改善の参考にします。回答は任意で、いつでも変更できます。個人を特定する情報は送信しません。")
                        .font(.footnote)
                        .foregroundColor(Color("GrayTextColor"))
                    UserProfileFields(store: store)
                }
                .padding(20)
            }
            .background(Color("BackgroundColor").ignoresSafeArea())
            .navigationTitle("あなたについて")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") { dismiss() }
                }
            }
        }
        .onAppear { AnalyticsService.shared.screen("user_profile") }
        .onDisappear { store.logSubmitted(source: source) }
    }
}
