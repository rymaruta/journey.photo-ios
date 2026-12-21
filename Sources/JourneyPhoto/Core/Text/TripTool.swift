import Foundation

/// 旅の記録のタブの頭の、荷札の道具の列（札 #714）。**並びは決まった順、新しい道具は最後に足す**。
/// 2026-11-29 判断（札 #763）: 「スタンプ帳」の荷札はなくした（5 → 4）。スタンプ帳への入口は「行った県」の中
/// 2026-12-11 判断（札 #875 の3・owner 承認・案の頁「使いづらい画面の案」の 3）: **荷札は旅行プランと共同アルバムの2つだけ**（4 → 2）。
/// すれちがい帳と旅のトランク（集める楽しみ）が、計画する旅行プランと同じ形で並び、トランクは件数の点で旅行プランより目立つ日があった。
/// 2つは ≡ のメニューの「旅の楽しみ」（`SiteMenuView`）へ移した。トランクの件数は、メニューの行の件数バッジと ≡ の点（`SiteMenuDot`）に出す
///
/// 2026-12-21 判断（板「journey.photo 最高の案」18e・ひゃんさんの許可「最高の案作業していいよ！」）: 旅のスタンプ帳を3つ目に足した。
/// 3つは幅に収まらないので横に送る列にし、右の端を薄くして送れると分かるようにする（`MyPageView.tripToolsCard`）。
/// スタンプ帳はメニューの行も残す（同じ行き先 `StampBookEntry.destination`）
enum TripTool: String, CaseIterable, Identifiable {
    case plans, albums, stamps

    var id: String { rawValue }

    /// 画面の目印（UI テスト）。今までの行と同じ名前
    var identifier: String {
        switch self {
        case .plans: return "trips.plans"
        case .albums: return "trips.albums"
        case .stamps: return "trips.stampBook"
        }
    }

    var title: String {
        switch self {
        case .plans: return L("旅行プラン", "Trip plans")
        case .albums: return Labels.Navigation.albums
        case .stamps: return StampBookEntry.title
        }
    }

    /// 名前の左の印（メニューの行と同じ絵）
    var systemImage: String {
        switch self {
        case .plans: return "calendar"
        case .albums: return "rectangle.stack"
        case .stamps: return StampBookEntry.systemImage
        }
    }

    /// 荷札を縦に積むか（横に2つ並べない）。**アクセシビリティの大きさの字のときだけ**。
    /// 2026-11-23 判断（Mac run 1765 の `testCapturesTrunkLargeText`）: 大きな字では荷札が伸び、横の列では
    /// 画面の右の外に出て、送らないと見えず押せなかった。入口を隠さないよう、全部を画面の中に並べる
    static func wrapsTags(isAccessibilitySize: Bool) -> Bool {
        isAccessibilitySize
    }

    /// 横に送る列の右の端の薄くする幅（板 18e）。最後の札がここに掛からないよう、列の終わりにも同じだけ余白を足す
    nonisolated static let fadeWidth: CGFloat = 28
}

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
