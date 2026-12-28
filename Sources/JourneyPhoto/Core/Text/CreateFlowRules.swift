import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// **「投稿」を押したらすぐ写真の一覧**（2026-11-18 owner 採用・案 B1「投稿の入口」）の決まり。
///
/// 前（2026-11-12 の #187）は、下の「投稿」で「写真を投稿／ストーリー／旅の写真から／構図」の選ぶシートが出て、
/// 「写真を投稿」を押すと投稿の画面が 0.9 秒待ってから OS の写真選びを開いていた。いまは押した瞬間に
/// 写真の一覧（`LibraryGrid`・1.1.96 でストーリーに作ったもの）が出て、下の「投稿 | ストーリー」で替わる
/// （一覧を左右に払っても替わる）。
///
/// | 写真1枚の投稿 | 押す回数 |
/// |---|---|
/// | 前 | 投稿 → 写真を投稿 →（0.9 秒）写真 → 追加 → 投稿する → 共有カードを閉じる の 6 回 |
/// | B1 だけ | 投稿 → 写真 → 投稿する → 共有カードを閉じる の 4 回 |
/// | B1＋B2（裏で送る） | 投稿 → 写真 → 投稿する の 3 回 |
///
/// 選ぶシートにあった入口は、増やさずに一覧の上と中へ移した: 「旅の写真からまとめて」「下書き n」は一覧の上の
/// チップ、「構図を重ねて撮る」はカメラの隣のマス
enum CreateFlowRules {

    /// 一覧の下の切り替え（投稿 | ストーリー）
    enum Mode: String, CaseIterable, Equatable, Identifiable {
        case post
        case story

        var id: String { rawValue }
    }

    /// 写真1枚を投稿するまでの押す回数（上の表・`CreateFlowTapCountTests` が数える）
    static let tapsBefore = 6
    static let tapsWithLibrary = 4
    static let tapsWithBackgroundSend = 3

    /// 上の見出し（案 B1: 「新規投稿」「新しいストーリー」）
    static func title(_ mode: Mode) -> String {
        switch mode {
        case .post: return L("新規投稿", "New post")
        case .story: return L("新しいストーリー", "New story")
        }
    }

    /// 下の切り替えの字
    static func segmentTitle(_ mode: Mode) -> String {
        switch mode {
        case .post: return L("投稿", "Post")
        case .story: return L("ストーリー", "Story")
        }
    }

    /// 切り替えの道しるべ（UI テスト）。**前の選ぶシートの識別子を引き継ぐ**（投稿＝`post.choice.photo`、
    /// ストーリー＝`post.choice.story`）——ストーリーへ移る試験の手はそのまま通る
    static func segmentIdentifier(_ mode: Mode) -> String {
        switch mode {
        case .post: return "post.choice.photo"
        case .story: return "post.choice.story"
        }
    }

    // MARK: - 払う

    /// 横に払ったと見なす距離（案 B1 の模型と同じ 40pt）
    static let swipeDistance: CGFloat = 40

    /// 一覧を払ったときの行き先。**横に 40pt 以上、かつ縦より横に大きく動いたときだけ**（縦の送りを奪わない）。
    /// 左へ払う（dx < 0）とストーリー、右へ払うと投稿。同じなら nil（替えない）
    ///
    /// 🔴 **一覧の上のチップの行で始まった指は数えない**（`startsInChips`・2026-11-18 確かめ役の指摘）。チップの行は横に送れるので、
    /// 送っただけで投稿とストーリーが替わってしまう
    static func swiped(from mode: Mode, dx: CGFloat, dy: CGFloat, startsInChips: Bool = false) -> Mode? {
        guard !startsInChips else { return nil }
        guard abs(dx) >= swipeDistance, abs(dx) > abs(dy) else { return nil }
        let next: Mode = dx < 0 ? .story : .post
        return next == mode ? nil : next
    }

    // MARK: - 寸法（案 B1 の模型）

    /// 下のガラスのカプセル（幅 260・高さ 56・角 28）と、選んでいる側の札（高さ 48・真鍮の塗り・`CreateModeSwitcher`）。
    /// 2026-12-04 判断（owner「ユーザが触りやすいようにボタン大きくしてもいい」）: 模型 B1 の 220×48 から広げ、字も 13 から 15 にした
    static let capsuleWidth: CGFloat = 260
    static let capsuleHeight: CGFloat = 56
    static let capsuleInset: CGFloat = 4
    /// 一覧の上の入口のチップ（旅の写真からまとめて、下書き）の見た目の高さ。
    /// 2026-12-04 判断（同じ owner の言葉）: 板のチップの 34（当たり 44）から、見た目も 44 にした。字は 13 から 15
    static let chipHeight: CGFloat = 44
    /// カプセルの下の余白（画面の下の端から。模型の 34 は家の印の帯を含むので、安全域の上は 8）
    static let capsuleBottomGap: CGFloat = 8
    /// 上の見出しの行の高さ（閉じる・選択の 44 に合わせる）。
    /// 2026-11-18 判断（owner 採用の模型 B1 どおり）: 一覧の段の題は **SF 600 17**（`.headline`）。板の決まり（見出しは明朝）とは
    /// ずれるが、owner が採った模型の寸法を正とした（シートのナビの題と同じ段）
    static let headerHeight: CGFloat = 44

    /// 一覧の段で、切り替え（カプセル）を出すか。**一覧を見ている間だけ**——欄を書く・作る段では替えさせない
    /// （書きかけの投稿を、払っただけで失わない）。ログインの画面でも出す（どちらでもログインが要る）。
    /// 写真を選んでいる間（`picking`）も替えさせない。替えると画面が入れ替わり、付けた印が全部消える
    static func showsSwitcher(libraryShown: Bool, picking: Bool) -> Bool { libraryShown && !picking }

    /// 写真を選んでいる最中か（投稿とストーリーで同じ）。印を付けている間（`marking`）と、アルバム、旅の下書き、カメラから
    /// 選んだ写真を読んでいる間（`loading`）。1枚だけ押した読み込み（`singleTap`）は数えない（一瞬の読み込みで切り替えを出し入れしない）
    static func picking(marking: Bool, loading: Bool, singleTap: Bool) -> Bool { marking || (loading && !singleTap) }

    // MARK: - 一覧の上のチップ

    /// 一覧の上に出す入口（前の選ぶシートの行を、チップにして持ってきた）
    enum Entry: Equatable {
        /// 旅の下書き n（端末が見つけた旅。1件以上あるとき・2026-12-27、札 #874 の 6）
        case tripDrafts(Int)
        /// 旅の写真からまとめて（投稿の入口から開いたときだけ）
        case trip
        /// 下書き n（1件以上あるとき）
        case drafts(Int)
    }

    /// 一覧に出す旅の下書き。**一覧を開いたときに無かったら、開いている間は足さない**（次に開いたときに出す・2026-12-27 判断）。
    /// 端末の写真や自分の写真を読み終えてから先頭にチップが入ると、押そうとしたチップが右へずれて別の物を押す。
    /// もう出ているチップの中身は、いまの物に合わせる
    static func tripDrafts<Draft>(shown: [Draft], latest: [Draft], opening: Bool) -> [Draft] {
        opening || !shown.isEmpty ? latest : []
    }

    /// 出すチップ。旅の写真からは入口から開いたときだけ（テーマ・観光スポットから開いた投稿の画面では出さない）
    /// 旅の下書きも同じく入口の中だけで、いちばん前（板 EntryPostA）
    static func entries(inCreateFlow: Bool, tripDrafts: Int = 0, drafts: Int) -> [Entry] {
        var list: [Entry] = []
        if inCreateFlow, tripDrafts > 0 { list.append(.tripDrafts(tripDrafts)) }
        if inCreateFlow { list.append(.trip) }
        if drafts > 0 { list.append(.drafts(drafts)) }
        return list
    }
}
