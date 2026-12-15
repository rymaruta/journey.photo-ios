import Foundation

/// 端末の AI の回数の上限（端末の中だけで数える）。
///
/// 使うのは2つ（2026-12-16 に1つの型にまとめた。写しを作らない）:
/// - 投稿の題・説明・タグの候補（札 #622・上限は札 #658・2026-11-20 owner 承認）: 無料も Pro も **1日20回かつ月300回**
/// - 旅の一冊の「その日のことば」の下書き（デザインの頁24 案4・2026-12-16 owner「全部！」）:
///   無料 **1日5回かつ月30回**、Pro **1日20回かつ月300回**（案の頁に書いた数）
///
/// 決まりはどれも同じ:
/// - 日と月の境目は日本時間
/// - **数えるのは端末の中だけ。** 端末の AI だけで作り（0円・外へ何も送らない）、サーバーの AI は使わないので、
///   サーバーでは数えない（CLAUDE.md「費用がかかる道はサーバーで数える」の外）
/// - 数えるのは**画面に出した回だけ**（AI が答えなかった回は数えない）
/// - 上限に達したら出さないだけ。ダイアログは出さない（その場所に小さく1行）
/// - 端末ごとの数。ログアウト・退会では消さない（消すと入り直しで回り込める）
struct OnDeviceAIQuota {

    /// 機能ごとの数え方（保存の鍵、上限、上限の1行）
    struct Spec {
        let dayKey: String
        let monthKey: String
        let dayLimit: Int
        let monthLimit: Int
        let dayLine: String
        let monthLine: String
    }

    /// 投稿の候補（札 #658）
    static let postSuggest = Spec(
        dayKey: "journey-photo-post-suggest-day", monthKey: "journey-photo-post-suggest-month",
        dayLimit: 20, monthLimit: 300,
        dayLine: L("今日の候補は使い切りました", "You've used today's suggestions"),
        monthLine: L("今月の候補は使い切りました", "You've used this month's suggestions"))

    /// 旅の一冊の「その日のことば」の下書き。Pro かどうかで上限だけが変わる（数は同じ鍵で持つ）
    static func dayWords(isPro: Bool) -> Spec {
        Spec(dayKey: "journey-photo-day-words-day", monthKey: "journey-photo-day-words-month",
             dayLimit: isPro ? 20 : 5, monthLimit: isPro ? 300 : 30,
             dayLine: L("今日の下書きは使い切りました", "You've used today's drafts"),
             monthLine: L("今月の下書きは使い切りました", "You've used this month's drafts"))
    }

    enum Block: Equatable { case day, month }

    let spec: Spec
    private let defaults: UserDefaults
    private let now: () -> Date

    init(_ spec: Spec, defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.spec = spec
        self.defaults = defaults
        self.now = now
    }

    /// 今日と今月に使った数（日付が替わっていれば 0）
    var usedToday: Int { used(key: spec.dayKey, period: Self.day(now())) }
    var usedThisMonth: Int { used(key: spec.monthKey, period: Self.month(now())) }

    /// 上限に達しているか（月を先に見る）
    var blocked: Block? {
        if usedThisMonth >= spec.monthLimit { return .month }
        if usedToday >= spec.dayLimit { return .day }
        return nil
    }

    /// 画面に出した回を1つ数える
    func count() {
        let date = now()
        save(key: spec.dayKey, period: Self.day(date), value: usedToday + 1)
        save(key: spec.monthKey, period: Self.month(date), value: usedThisMonth + 1)
    }

    /// 上限に達したときに、その場所に出す1行
    func line(_ block: Block) -> String {
        switch block {
        case .day: return spec.dayLine
        case .month: return spec.monthLine
        }
    }

    private func used(key: String, period: String) -> Int {
        guard let stored = defaults.dictionary(forKey: key), stored["period"] as? String == period else { return 0 }
        return stored["count"] as? Int ?? 0
    }

    private func save(key: String, period: String, value: Int) {
        defaults.set(["period": period, "count": value], forKey: key)
    }

    private static var tokyo: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        return c
    }

    static func day(_ date: Date) -> String {
        let c = tokyo.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func month(_ date: Date) -> String {
        let c = tokyo.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }
}
