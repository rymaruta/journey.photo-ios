import Foundation

/// プロフィールの表示切り替え。本人は 投稿 / 人気 / 旅の記録 / 行きたい場所 / 保存
/// （整理案 05c）、他人のページは 投稿 / 人気 / マップ。「人気」は写真が足りる人だけ（`ProfilePopular`）
///
/// **年表は外した。** 同じ写真を日付で並べ直すだけの見せ方で、
/// **「旅」の一冊**（`TripBook`——表紙・時間順のページ・足取り）が
/// その役目をより強く果たす。マイページではタブの「旅の記録」から入る。
enum ProfileTab: String, CaseIterable, Identifiable {
    case posts
    /// いいねの多い写真（`ProfilePopular`）
    case popular
    /// 旅の一冊の棚（`TripBook`）。**本人のページだけ**——以前は写真の上に
    /// 「旅の記録」の札を別に置いていた（整理案 05c でタブへ移した）
    case trips
    /// 行きたいスポット（`WishlistStore`）。**本人の一覧だけ**（`/user/spots` は本人しか読めない）
    case wishlist
    case map
    case favorites

    var id: String { rawValue }

    var label: String {
        switch self {
        case .posts: return L("投稿", "Posts")
        case .popular: return GallerySort.popular.chipLabel
        case .trips: return L("旅の記録", "Trips")
        case .wishlist: return L("行きたい場所", "Want to go")
        case .map: return L("マップ", "Map")
        // 2026-10-16: 「お気に入り」→「保存」。メニューの「保存した写真」・写真の詳細のしおり（保存）と呼び名をそろえた
        case .favorites: return L("保存", "Saved")
        }
    }

    var systemImage: String {
        switch self {
        case .posts: return "square.grid.2x2"  // 板 05c: 2×2 の格子
        // 2026-12-31: ハートと見比べて星に。ハートは「保存」の札とメニューの「いいねした写真」の印なので、自分がいいねした写真に見える
        case .popular: return "star"
        case .trips: return "book.closed"
        // 2026-11-13（#187・案 B）: ハートから旗へ。ハートはいいねの印で意味が重なる。写真の詳細の「行きたい」も旗
        case .wishlist: return "flag"
        case .map: return "map"
        case .favorites: return "bookmark"
        }
    }

    /// **行きたい場所とお気に入りは、その端末の持ち主にしか無い。**
    ///
    /// どちらも本人の控えで（`WishlistStore` / `FavoritesStore`）、サーバーも
    /// 本人の一覧しか返さない（`/user/spots` は JWT の本人の行だけ）ので、
    /// 他人のぶんは**取りようがない**。以前は他人の
    /// ページにも「お気に入り」の札を出して、押すと「本人だけが見られます」と
    /// 返していた——押しても何も出ない札は、壊れているのと見分けが付かない。
    /// 出さない方が正直。
    ///
    /// **本人のページに「マップ」は出さない**（整理案 05c・2026-09-26）。
    /// 下の札の「マップ」と入口が重なっていた。代わりに「旅の記録」を置く
    /// ——旅の一冊にも足取りの地図がある。他人のページは今まで通り
    ///
    /// - Parameter showsPopular: 「人気」を並べるか（`ProfilePopular.showsTab`）。「投稿」のすぐ右
    static func tabs(isMe: Bool, showsPopular: Bool = false) -> [ProfileTab] {
        [.posts] + (showsPopular ? [.popular] : []) + (isMe ? [.trips, .wishlist, .favorites] : [.map])
    }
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
    /// 札の印（SF Symbols の線の形の名前）。札の行「絵と字」（`ProfileTabBar.iconColumns`）だけが使う。無ければ nil
    var tabSymbol: String? { get }
    /// 1行に入らないときの2行の名前（折る所に改行）。無ければ nil（1行のまま）
    var tabTitleWrapped: String? { get }
}

extension PagedTab {
    var tabSymbol: String? { nil }
    var tabTitleWrapped: String? { nil }
}

extension ProfileTab: PagedTab {
    var tabTitle: String { label }
    var tabIdentifier: String { "profile.tab.\(rawValue)" }
    var tabSymbol: String? { systemImage }
    /// 2026-11-13（#187・案 B）: 狭い幅・大きい字で「行きたい／場所」「旅の／記録」と言葉の切れ目で折る
    var tabTitleWrapped: String? {
        switch self {
        case .trips: return L("旅の\n記録", "Trips")
        case .wishlist: return L("行きたい\n場所", "Want to\ngo")
        case .posts, .popular, .map, .favorites: return nil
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
