import Foundation

/// ≡ のメニューの印に、旅のトランクの点を出すか（2026-12-11 札 #875 の3）。
/// マイページの荷札にあった件数の点を、移した先（メニューの「旅の楽しみ」）へ付けた。メニューの中は行の件数バッジ
/// （`SiteMenuView.trunkRow`）、閉じている間は見出しの ≡ の点で、点からトランクへたどり着けるようにする。
/// **点は、前にメニューを開いたあとに届いたラベルがあるときだけ**（2026-12-11 確かめ役の指摘: 貼らずに置いておく人に
/// 出しっぱなしになり、未読の点と紛れる）。見たラベルは `SiteMenuDotMemory` が覚える
enum SiteMenuDot {
    /// 手持ちの（貼っていない）ラベルのうち、前にメニューを開いたときに無かったものがあり、トランクの行が出る人だけ
    static func shows(signedIn: Bool, trunkAvailable: Bool, pocket: [String], seen: Set<String>) -> Bool {
        TrunkEntryRule.shows(signedIn: signedIn, available: trunkAvailable) && pocket.contains { !seen.contains($0) }
    }

    /// 読み上げ（点は色の合図なので、言葉でも言う）
    static func label(dot: Bool) -> String {
        dot ? L("メニュー、新しいラベルが届いています", "Menu, new labels arrived") : L("メニュー", "Menu")
    }
}

/// メニューを開いたときに見た手持ちのラベル（人ごと・端末の中だけ）。≡ の点（`SiteMenuDot`）に使う
struct SiteMenuDotMemory {
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private static func key(_ userId: String) -> String { "journey-photo-menu-seen-labels:\(userId)" }

    func seen(for userId: String?) -> Set<String> {
        guard let userId else { return [] }
        return Set(defaults.stringArray(forKey: Self.key(userId)) ?? [])
    }

    /// メニューを開いた: いまの手持ちを見たことにする（貼った・消したラベルは忘れる）
    func markSeen(_ pocket: [String], for userId: String?) {
        guard let userId else { return }
        defaults.set(pocket.sorted(), forKey: Self.key(userId))
    }

    /// 退会のとき（`AccountLocalData.remove`）
    func removeData(for userId: String) {
        defaults.removeObject(forKey: Self.key(userId))
    }
}
