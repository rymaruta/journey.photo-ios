import SwiftUI

/// ストーリーに入れる物の4つの種類（文字・スタンプ・曲・撮影地）の名前・絵と、入れてあるかの判定。
///
/// 2026-12-21 から写真の下の名前つきの札（4つ）は無い（案6）。文字は右の「文字」の丸、
/// スタンプ・曲・撮影地は右の「追加」の一覧（`StoryComposeRail`）が、ここの名前・絵・判定を使う。
/// 点の大きさ（`dotSize`）は写真を整える画面の印（`PhotoEditPanels`）も使う。
enum StoryTool: CaseIterable, Identifiable {
    case text, sticker, song, place

    var id: Self { self }

    /// 入れる所に出す絵（2026-12-22 に見直した）。
    ///  - スタンプ: 角のめくれたシール。前の笑った顔は絵文字の入力に見えた（開くと投票・時刻・日付・タグもある）
    ///  - 曲: 音符の並び。投稿画面の「曲」の行も同じ（`songEntrySymbol`）
    ///  - 撮影地: 地図に刺したピン。投稿画面の撮影地と同じ（`placeEntrySymbol`）
    /// 付けたあとの名前の頭（「♪ 曲名」「ピン 京都」）は、見る画面と同じ `music.note`・`mappin` のまま
    var icon: StoryComposeRail.Icon {
        switch self {
        case .text: return .system("textformat")
        case .sticker: return .asset("StorySticker")
        case .song: return .system(Self.songEntrySymbol)
        case .place: return .system(Self.placeEntrySymbol)
        }
    }

    /// 曲を選ぶ所の絵。ストーリー（「追加」の一覧・トレイ）と投稿画面で同じにする
    static let songEntrySymbol = "music.quarternote.3"
    /// 撮影地を入れる所の絵。投稿画面の撮影地と同じ
    static let placeEntrySymbol = "mappin.and.ellipse"

    var label: String {
        switch self {
        case .text: return L("文字", "Text")
        case .sticker: return L("スタンプ", "Stickers")
        case .song: return L("曲", "Song")
        // 開くシート（`StoryPlaceSheet`）の題と同じ「撮影地」（2026-11-30 判断・写真が撮られた所の呼び名）
        case .place: return L("撮影地", "Place")
        }
    }

    /// 入れてある印の点の大きさ
    static let dotSize: CGFloat = 8

    /// この道具を使ったか。**表示中の1枚の札**と、全体で1つの曲・撮影地で決める。
    ///  - 文字: 表示中の1枚に文字の札が1つ以上
    ///  - スタンプ: スタンプ・タグ・時刻・日付の札か投票が1つ以上。**曲の札と撮影地の札は数えない**
    ///    （曲の札は曲を付けると自動で置かれる——スタンプが光ると、置いていないのに光って見える）
    ///  - 曲: 曲が付いている（曲の札もここ）
    ///  - 場所: 撮影地が入っているか、撮影地の札がある（空白だけは入っていない扱い。送るときも削る）
    ///  - 2026-10-02 判断: 曲の札・撮影地の札を手で置いたときも「曲」「場所」が光る（札も曲・場所の表現なので意図どおり）
    static func isUsed(_ tool: StoryTool, overlays: [TextOverlay], hasVote: Bool,
                       hasSong: Bool, location: String) -> Bool {
        switch tool {
        case .text: return overlays.contains { $0.kind == .text }
        case .sticker: return hasVote || overlays.contains { ![.text, .song, .place].contains($0.kind) }
        case .song: return hasSong || overlays.contains { $0.kind == .song }
        case .place: return !location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || overlays.contains { $0.kind == .place }
        }
    }
}
