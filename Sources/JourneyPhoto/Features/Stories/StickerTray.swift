import SwiftUI

/// **札とスタンプのトレイ**（下から出るシート・owner・2026-09-30「使いづらい」）。
///
/// 以前は「文字と札」（今の「文字とスタンプ」）の編集に入り、写真の上の横に流れる列から選んでいた（文字もここにあった）。
/// いまは文字は右の列の「Aa」から直接打ち、**それ以外の札はここから選ぶ**。押したら閉じて置く。
///
///  - 撮影地・タグ・曲は置いたらすぐ打つ画面へ（呼ぶ側）。時刻・日付は端末から採って置く
///  - 先頭に「撮った時間帯」（板 43d・2026-12-21）。撮った時刻と場所から出す札（`LightSticker`）を1〜2個。
///    出せない写真（下書きから戻した写真、位置の無い写真、昼と夜、白夜と極夜）では見出しごと出さない
///  - 投票は写真1枚に1つ（置いてあれば選び直すだけ）
///  - 1枚の上限（`TextOverlay.maxCount`）に達していれば、札とスタンプは押せない（投票は数に入らない）
///
/// 地は黒（デザインシステム「黒塗りの真鍮」の下地）。押せる所は 44pt。
struct StickerTray: View {

    /// 選んだもの
    enum Pick: Equatable {
        case kind(TextOverlay.Kind)
        case vote
        case stamp(String)
        /// この写真の光（`LightSticker`）。置く文字はチップの文字のまま
        case light(LightSticker.Label)
    }

    /// いまの写真に置いてある札の数（上限の判定）
    let count: Int
    /// 投票を置いてあるか（「投票」の言い方を変える）
    let hasVote: Bool
    /// この写真の光の札（いま見ている写真の `placeHint` から・空なら見出しごと出さない）
    var lights: [LightSticker.Label] = []
    var onPick: (Pick) -> Void

    /// トレイに並べる札（文字は「Aa」から、スタンプは下の格子、光の札は先頭の「この写真の光」から）
    static let kinds: [TextOverlay.Kind] = TextOverlay.Kind.allCases.filter { $0 != .text && $0 != .stamp && $0 != .light }

    private var full: Bool { count >= TextOverlay.maxCount }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !lights.isEmpty { lightSection }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], alignment: .leading, spacing: 8) {
                    OverlayChip(title: hasVote ? L("投票を編集", "Edit poll") : L("投票", "Poll"),
                                systemImage: "chart.bar.xaxis") { onPick(.vote) }
                        .accessibilityIdentifier("story.add.vote")
                    ForEach(Self.kinds, id: \.rawValue) { kind in
                        OverlayChip(title: kind.toolLabel, systemImage: kind.toolSymbol) { onPick(.kind(kind)) }
                            .disabled(full)
                            .opacity(full ? 0.4 : 1)
                            .accessibilityIdentifier("story.add.\(kind.rawValue)")
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 4)], spacing: 4) {
                    ForEach(TextOverlay.stamps, id: \.self) { emoji in
                        Button { onPick(.stamp(emoji)) } label: {
                            Text(emoji)
                                .font(.system(size: 30))
                                .frame(width: 52, height: 52)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(full)
                        .opacity(full ? 0.4 : 1)
                        .accessibilityLabel(L("スタンプ \(emoji)", "Sticker \(emoji)"))
                    }
                }
                if full {
                    Text(StoryTextEditing.fullMessage)
                        .font(.caption)
                        .foregroundStyle(WebTheme.muted2)
                }
            }
            .padding(16)
        }
        .background(WebTheme.background)
        // 選ぶだけのシートも、左上のガラスの「閉じる」と題（板 Components の「シート」・2026-12-27）
        .jpSheetHeader(L("スタンプ", "Stickers"), closeIdentifier: "story.stickers.close")
    }

    /// 板 43d: 眉ラベル「撮った時間帯」（板は「この写真の光」。初めて見る人に分かる言葉へ・2026-12-22）（真鍮・黒地の上）と右の「撮った時刻と場所から」、光のチップ、区切りの線
    private var lightSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // 眉ラベル（板 02 の SF 600・11pt）。和文なので和文の字間（`eyebrowTracking(for:)`）
                Text(TextOverlay.Kind.light.toolLabel)
                    .font(JPFont.eyebrow)
                    .tracking(JPTypeScale.eyebrowTracking(for: TextOverlay.Kind.light.toolLabel))
                    .textCase(.uppercase)
                    .foregroundStyle(WebTheme.accent)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text(L("撮った時刻と場所から", "From when and where you took it"))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    // 大きな文字の設定では折り返す（切らない）
                    .multilineTextAlignment(.trailing)
            }
            FlowLayout(spacing: 8, lineSpacing: 0) {
                ForEach(Array(lights.enumerated()), id: \.element) { index, light in
                    OverlayChip(title: light.text, systemImage: light.systemImage, lit: true) { onPick(.light(light)) }
                        .disabled(full)
                        .opacity(full ? 0.4 : 1)
                        .accessibilityLabel(light.spoken)
                        // 2つ並ぶので順で分ける（UI テストで押し分ける）
                        .accessibilityIdentifier("story.add.light.\(index)")
                }
            }
            Rectangle()
                .fill(WebTheme.hairline)
                .frame(height: 1)
                .padding(.top, 6)
                .accessibilityHidden(true)
        }
    }
}
