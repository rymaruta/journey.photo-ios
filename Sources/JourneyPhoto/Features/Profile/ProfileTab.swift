import Foundation

/// プロフィールの札（2026-12-31 owner）。自分のページは 投稿 / 日常 / 人気 / 本棚、人のページは 投稿 / 日常 / 人気。
/// 日常と人気は、中身がある人だけ。本棚（旅の一冊と旅した場所の地図）は自分にだけ見える。
/// 保存した写真と行きたい場所は札に置かず、右上のしおりの画面（`SavedScreen`）
enum ProfileTab: String, CaseIterable, Identifiable {
    case posts
    /// 旅に混ぜない、ふだんの写真
    case daily
    /// いいねの多い写真（`ProfilePopular`）
    case popular
    /// 本棚（`TripBook`）。**本人のページだけ**
    case trips

    var id: String { rawValue }

    var label: String {
        switch self {
        case .posts: return L("投稿", "Posts")
        case .daily: return L("日常", "Daily")
        case .popular: return GallerySort.popular.chipLabel
        case .trips: return L("本棚", "Shelf")
        }
    }

    /// 並べる札。`showsDaily`、`showsPopular` は、見せる中身があるか
    static func tabs(isMe: Bool, showsDaily: Bool = false, showsPopular: Bool = false) -> [ProfileTab] {
        [.posts] + (showsDaily ? [.daily] : []) + (showsPopular ? [.popular] : []) + (isMe ? [.trips] : [])
    }
}

/// 「投稿」と「日常」の札に並べる写真（2026-12-31 owner・マイページと人のページで同じ）。
/// 「日常」の札は旅と日常の両方がある人だけ。日常だけの人は、「投稿」にそのまま並べる（中身の無い札を出さない）
struct ProfileShelves: Equatable {
    let trips: [Photo]
    let daily: [Photo]

    var showsDaily: Bool { !trips.isEmpty && !daily.isEmpty }
    var posts: [Photo] { trips.isEmpty ? daily : trips }
    /// 「日常」の札の中身（札を出さない人は空）
    var dailyTab: [Photo] { showsDaily ? daily : [] }
}

/// 下線の札で切り替える区分（`ProfileTabBar`・`ProfileTabPager`・`ProfileTabSwipe`）。
///
/// **2026-10-31 判断（#426・owner「ホームのタブの切り替えもマイページと同じようにスムーズに。同じような機能の
/// ある画面に水平展開」）。** 札の部品はマイページ（#418・#423）で作ったので名前に Profile が残るが、いまは
/// アプリ全体の下線の札の部品。区分（ホームのフィード・フォロー一覧・地図の見せ方など）がこれに従えば、
/// 同じ見た目・同じ当たり・同じばね・同じ払いの決まりで動く。写しは作らない
protocol PagedTab: Hashable {
    /// 札の名前
    var tabTitle: String { get }
    /// 札の目印（UI テスト・`ScreenshotTests`）。**位置で探させない**
    var tabIdentifier: String { get }
    /// 札の印（SF Symbols の線の形の名前か、`ScatteredPhotosIcon.name`）。札の行「絵と字」（`ProfileTabBar.iconColumns`）だけが使う。無ければ nil
    var tabSymbol: String? { get }
}

extension PagedTab {
    var tabSymbol: String? { nil }
}

extension ProfileTab: PagedTab {
    var tabTitle: String { label }
    var tabIdentifier: String { "profile.tab.\(rawValue)" }
    var tabSymbol: String? {
        switch self {
        case .posts: return "square.grid.2x2"
        case .daily: return ScatteredPhotosIcon.name
        case .popular: return "heart"
        case .trips: return "book.closed"
        }
    }
}

extension PagedTab {
    // MARK: - 横に払って切り替える（指に付いてくるページ送り）
    //
    // **2026-10-28 判断（owner の実機「投稿からマップにスライドしようとすると、うまくタブの切り替えが
    // できない」・Instagram のように指に付いてくるページ送りにしたい）。** 以前は指を離したときに
    // 「横 50pt 以上・縦の 1.5 倍より横」なら切り替える1回きりの判定で、動いている間は何も動かなかった。
    // 実機で効かなかった本当の原因は判定の厳しさより、払いを SwiftUI の `DragGesture`（`simultaneousGesture`）で
    // 受けていたこと——縦の `ScrollView` の指の操作が先に始まると、払いが途中で取り消されて終わりの判定まで
    // 届かなかった（`ProfileTabSwipe` の注記）。いまは UIKit の指の操作で受け、ここは数の決まりだけを持つ:
    // - 始める: 動き始めの横が**縦の `swipeStartRatio` 倍より大きい**（約 40° より寝ている）で、その向きに隣の札があるとき。
    //   始まったらその指の間は縦に送らない（向きの固定）ので、斜めの縦送りで一覧が突然消えることはない
    // - 動いている間: 中身が指に付いてくる（`followOffset`）。隣が無い向きへは動かさない
    // - 離したとき: 幅の `swipeCommitFraction` 以上動かしたか、同じ向きに `swipeFlingVelocity` 以上の
    //   速さで払ったら隣へ（`settled`）。足りなければ元の札へ戻る

    /// `dx` の向きの隣の札。**指を左へ払う（dx < 0）と右隣、右へ払うと左隣**
    /// （写真アプリ・Instagram と同じ向き）。端では回り込まない
    static func neighbor(of current: Self, in tabs: [Self], towards dx: Double) -> Self? {
        guard dx != 0, let index = tabs.firstIndex(of: current) else { return nil }
        let next = dx < 0 ? index + 1 : index - 1
        return tabs.indices.contains(next) ? tabs[next] : nil
    }

    /// 横の払いを始めるか（動き始めの量で見る）。横が縦の `swipeStartRatio` 倍より大きく、その向きに隣の札があるときだけ。
    /// 隣が無い向き（いちばん左の札で右へ）は始めない——人のページの「戻る」の払いに渡す
    static func startsSwipe(from current: Self, in tabs: [Self], dx: Double, dy: Double) -> Bool {
        abs(dx) > abs(dy) * swipeStartRatio && neighbor(of: current, in: tabs, towards: dx) != nil
    }

    /// 払いの受け口にまだ指を渡さないか。UIKit のパンはおよそ 10pt で始まり、始まると写真の押しを取り消す。
    /// 少しずれて押しても開くように、`swipeStartDistance` までは払いと見ない。縦の動きは待たせない（縦の送りが遅れる）
    static func holdsForTap(from current: Self, in tabs: [Self], dx: Double, dy: Double) -> Bool {
        abs(dx) < swipeStartDistance && startsSwipe(from: current, in: tabs, dx: dx, dy: dy)
    }

    /// 動いている間、中身をどれだけ横へずらすか。指の量そのまま（画面の幅まで）。隣が無い向きへは 0
    static func followOffset(from current: Self, in tabs: [Self], dx: Double, width: Double) -> Double {
        guard neighbor(of: current, in: tabs, towards: dx) != nil else { return 0 }
        return max(-width, min(width, dx))
    }

    /// 指を離したときの行き先（替えないなら nil）。
    /// - Parameters:
    ///   - dx: 指を置いてからの横の量（左が負）
    ///   - velocity: 離したときの横の速さ（pt/秒・左が負）
    ///   - width: 中身の幅
    static func settled(from current: Self, in tabs: [Self],
                        dx: Double, velocity: Double, width: Double) -> Self? {
        // 勢いのある払い: 動かした向きと同じ向きに速ければ、短くても替える（逆向きに払ったら戻す）
        if abs(velocity) >= swipeFlingVelocity {
            guard dx == 0 || (dx < 0) == (velocity < 0) else { return nil }
            return neighbor(of: current, in: tabs, towards: velocity)
        }
        guard width > 0, abs(dx) >= width * swipeCommitFraction else { return nil }
        return neighbor(of: current, in: tabs, towards: dx)
    }

    /// 離したときにこれだけ動かしていれば替える（中身の幅に対する割合）
    static var swipeCommitFraction: Double { 0.3 }
    /// 横にこれだけ動くまでは、押しかもしれないので払いを始めない
    static var swipeStartDistance: Double { 18 }
    /// 払いを始める横と縦の比（2026-10-28 判断・確かめ役の見直し）。45°（1.0）だと、親指で斜めに流す縦送りの
    /// 出だしが横に寄ったときに札の払いが始まり、縦に送れなくなる（始まったらその指の間は縦に送らない）。
    /// 以前の 1.5 は厳しすぎて普通の払いが効かなかった。その間の 1.2（約 40°）
    static var swipeStartRatio: Double { 1.2 }
    /// 離したときにこの速さ（pt/秒）以上なら、短くても替える（2026-10-28 判断: 300 → 500）。
    /// 300 では、少し横へ動かして戻しかけた指の揺れでも替わることがあった。ゆっくりでも幅の 3 割動かせば
    /// 替わる（`swipeCommitFraction`）ので、勢いの決まりは「はっきり払った」ときだけでよい
    static var swipeFlingVelocity: Double { 500 }
}
