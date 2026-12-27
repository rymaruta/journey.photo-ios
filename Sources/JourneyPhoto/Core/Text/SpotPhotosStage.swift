import Foundation

/// 観光スポットの頁の「この観光スポットの写真」の段の、状態と置き場所（2026-12-27 判断・札 #1099）。
///
/// 前は、写真との結びの表（`SpotPhotoLinks`）が届く前に「最初の1枚はあなたから」と言い、届くと写真の段が本文の上に
/// 割り込んで、読んでいる文がずれた。表を待つ間は枚数を言わず、並びそうな写真（`SpotPhotoLinks.expected`）が
/// あれば本文の上に、無ければ本文の下に、同じ高さの場所を先に取る。
struct SpotPhotosStage: Equatable {

    /// 結びの表
    enum Links: Equatable {
        case waiting
        case read
        /// 読めなかった、または待つ上限（`waitSeconds`）を過ぎた。あとから届けば `read` に替わる
        case unread
    }

    enum Phase: Equatable {
        /// 表を待っている。枚数も「まだ写真がありません」も言わない
        case waiting
        /// 枚数を言ってよい（0枚なら最初の1枚に誘う）
        case ready
        /// 表が読めなかった。今ある写真だけを出し、枚数は言わず「もう一度」を出す
        case unread
        /// 写真の一覧を持たない（持たない画面から開いた・一覧を読めなかった）。投稿のボタンだけ
        case noList
    }

    /// 段の置き場所。写真が主役なので写真があれば本文の上、0枚なら1画面目を空にしないよう本文の下（2026-09-27 owner）
    enum Place: Equatable { case aboveBody, belowBody }

    /// 表を待つ上限（秒）。頭の写真を待つ上限と同じ
    static let waitSeconds = SpotScreen.heroWaitSeconds
    /// 置き場所を決めるまでの長さ（秒）。骨組みが見え始める時と同じ（それより早く表が届けば、答えで置き場所を決める）
    static let settleSeconds = 0.3

    let phase: Phase
    let place: Place

    /// - Parameters:
    ///   - photosKnown: 写真の一覧を持っているか（`OfficialSpotView.photosKnown`）
    ///   - shown: いま結びの分かっている写真の数
    ///   - expected: 待つ間に見込んだ数
    ///   - pinned: もう決めた置き場所。**決めたあとは動かさない**（読んでいる文をずらさない）
    init(photosKnown: Bool, links: Links, shown: Int, expected: Int, pinned: Place?) {
        if !photosKnown && shown == 0 {
            phase = .noList
        } else {
            switch links {
            case .waiting: phase = .waiting
            case .read: phase = .ready
            case .unread: phase = .unread
            }
        }
        let hasPhotos = shown > 0 || (phase == .waiting && expected > 0)
        place = pinned ?? (hasPhotos ? .aboveBody : .belowBody)
    }

    /// 言ってよい枚数。待っている間と読めなかった回は nil
    func count(_ shown: Int) -> Int? { phase == .ready ? shown : nil }

    /// 「まだ写真がありません」の札を出すか。この画面から投稿した回は出さない
    func showsEmptyCard(shown: Int, postedHere: Bool) -> Bool {
        phase == .ready && shown == 0 && !postedHere
    }

    /// 「まだ写真がありません」の札と同じ高さの場所を取るか（写真の見込みが無いまま待つ間）
    func holdsEmptyCard(postedHere: Bool) -> Bool {
        phase == .waiting && place == .belowBody && !postedHere
    }

    /// 写真の格子の骨組みを出すか。分かっている写真で見込みを満たしていれば、写真をそのまま出す
    func showsBones(shown: Int, expected: Int) -> Bool {
        phase == .waiting && expected > shown
    }

    /// 投稿のボタンで「最初の1枚」に誘うか。**0枚と読めたときだけ**
    /// （場所だけ取っている見えない札も同じ字で組む——高さを本物とそろえるため）
    func invitesFirst(shown: Int) -> Bool {
        shown == 0 && (phase == .ready || (phase == .waiting && place == .belowBody))
    }
}
