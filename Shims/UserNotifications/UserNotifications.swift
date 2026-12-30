// UserNotifications の模型（Linux で型検査を通すためだけのもの）。
import Foundation

public struct UNAuthorizationOptions: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let alert = UNAuthorizationOptions(rawValue: 1 << 0)
    public static let badge = UNAuthorizationOptions(rawValue: 1 << 1)
    public static let sound = UNAuthorizationOptions(rawValue: 1 << 2)
}

public enum UNAuthorizationStatus: Int, Sendable {
    case notDetermined = 0
    case denied = 1
    case authorized = 2
    case provisional = 3
    case ephemeral = 4
}

public final class UNNotificationSettings: @unchecked Sendable {
    public var authorizationStatus: UNAuthorizationStatus { .notDetermined }
}

public final class UNUserNotificationCenter: @unchecked Sendable {
    public static func current() -> UNUserNotificationCenter { UNUserNotificationCenter() }
    public func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool { false }
    public func notificationSettings() async -> UNNotificationSettings { UNNotificationSettings() }
    public var delegate: UNUserNotificationCenterDelegate?
    /// iOS 16 以降の口（`applicationIconBadgeNumber` は iOS 17 で非推奨）
    public func setBadgeCount(_ count: Int) async throws {}
    public func removeAllDeliveredNotifications() {}
    /// 通知センターに残っている通知（本物は iOS 15 以降の async 版）。メッセージを読んだ会話の通知を消すのに使う
    public func deliveredNotifications() async -> [UNNotification] { [] }
    public func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {}
    public func add(_ request: UNNotificationRequest) async throws {}
    public func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {}
    public func getPendingNotificationRequests(completionHandler: @escaping @Sendable ([UNNotificationRequest]) -> Void) {
        completionHandler([])
    }
    /// 知らせを押さえたときのボタンの種類（iOS 10 以降）
    public func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {}
}

public struct UNNotificationActionOptions: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let authenticationRequired = UNNotificationActionOptions(rawValue: 1 << 0)
    public static let destructive = UNNotificationActionOptions(rawValue: 1 << 1)
    public static let foreground = UNNotificationActionOptions(rawValue: 1 << 2)
}
public struct UNNotificationCategoryOptions: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let customDismissAction = UNNotificationCategoryOptions(rawValue: 1 << 0)
}
/// ボタンの絵（iOS 15 以降）
public final class UNNotificationActionIcon: @unchecked Sendable {
    public init(systemImageName: String) {}
}
public class UNNotificationAction: @unchecked Sendable {
    public let identifier: String
    public let title: String
    public let options: UNNotificationActionOptions
    public init(identifier: String, title: String, options: UNNotificationActionOptions, icon: UNNotificationActionIcon?) {
        self.identifier = identifier
        self.title = title
        self.options = options
    }
}
public final class UNTextInputNotificationAction: UNNotificationAction, @unchecked Sendable {
    public let textInputButtonTitle: String
    public let textInputPlaceholder: String
    public init(identifier: String, title: String, options: UNNotificationActionOptions, icon: UNNotificationActionIcon?,
                textInputButtonTitle: String, textInputPlaceholder: String) {
        self.textInputButtonTitle = textInputButtonTitle
        self.textInputPlaceholder = textInputPlaceholder
        super.init(identifier: identifier, title: title, options: options, icon: icon)
    }
}
public final class UNNotificationCategory: Hashable, @unchecked Sendable {
    public let identifier: String
    public let actions: [UNNotificationAction]
    public init(identifier: String, actions: [UNNotificationAction], intentIdentifiers: [String],
                options: UNNotificationCategoryOptions) {
        self.identifier = identifier
        self.actions = actions
    }
    public static func == (a: UNNotificationCategory, b: UNNotificationCategory) -> Bool { a.identifier == b.identifier }
    public func hash(into hasher: inout Hasher) { hasher.combine(identifier) }
}
public let UNNotificationDefaultActionIdentifier = "com.apple.UNNotificationDefaultActionIdentifier"
public let UNNotificationDismissActionIdentifier = "com.apple.UNNotificationDismissActionIdentifier"

public protocol UNUserNotificationCenterDelegate: AnyObject {}

public class UNNotificationContent {
    public init() {}
    public var title: String { "" }
    public var body: String { "" }
    public var userInfo: [AnyHashable: Any] { [:] }
}
/// 端末の中で予約する通知の中身（見頃のお知らせ）
public final class UNMutableNotificationContent: UNNotificationContent {
    public override init() {}
    private var words = (title: "", body: "")
    public override var title: String { get { words.title } set { words.title = newValue } }
    public override var body: String { get { words.body } set { words.body = newValue } }
    public var sound: UNNotificationSound?
    private var info: [AnyHashable: Any] = [:]
    public override var userInfo: [AnyHashable: Any] { get { info } set { info = newValue } }
}
public final class UNNotificationSound: @unchecked Sendable {
    public static let `default` = UNNotificationSound()
}
public class UNNotificationTrigger {}
public final class UNCalendarNotificationTrigger: UNNotificationTrigger {
    public let dateComponents: DateComponents
    public let repeats: Bool
    public init(dateMatching dateComponents: DateComponents, repeats: Bool) {
        self.dateComponents = dateComponents
        self.repeats = repeats
    }
}
public final class UNTimeIntervalNotificationTrigger: UNNotificationTrigger {
    public let timeInterval: TimeInterval
    public let repeats: Bool
    public init(timeInterval: TimeInterval, repeats: Bool) {
        self.timeInterval = timeInterval
        self.repeats = repeats
    }
}
public final class UNNotification {
    public var request: UNNotificationRequest { UNNotificationRequest() }
}
public final class UNNotificationRequest {
    public let identifier: String
    public let content: UNNotificationContent
    public let trigger: UNNotificationTrigger?
    init() { identifier = ""; content = UNNotificationContent(); trigger = nil }
    public init(identifier: String, content: UNNotificationContent, trigger: UNNotificationTrigger?) {
        self.identifier = identifier
        self.content = content
        self.trigger = trigger
    }
}
public class UNNotificationResponse {
    public var notification: UNNotification { UNNotification() }
    public var actionIdentifier: String { UNNotificationDefaultActionIdentifier }
}
/// 文を打って返すボタンの答え
public final class UNTextInputNotificationResponse: UNNotificationResponse {
    public var userText: String { "" }
}
public struct UNNotificationPresentationOptions: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let banner = UNNotificationPresentationOptions(rawValue: 1 << 0)
    public static let list = UNNotificationPresentationOptions(rawValue: 1 << 1)
    public static let sound = UNNotificationPresentationOptions(rawValue: 1 << 2)
    public static let badge = UNNotificationPresentationOptions(rawValue: 1 << 3)
}
