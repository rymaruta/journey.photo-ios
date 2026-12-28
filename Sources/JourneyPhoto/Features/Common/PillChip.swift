import SwiftUI

/// 丸い端の小さな切り替え（板 11 の「すべて／写真／人…」・板 12 の「人気／新着／撮影日」）。
///
/// 見た目は 34・左右 14・字 13。地は白 7%（`WebTheme.surface`）に白 8% の縁（`hairline`）。
/// **選ぶと真鍮の字と縁＋チェックの印**（`jpChosenFace`・2026-12-29 板 CommonButtonsChips。それまでは白の塗りに墨の字で、
/// 画面の主ボタンと紛れていた）。色だけでなく形でも見せ、読み上げにも渡す（`.isSelected`）。
/// 件数（`count`）を添えるときは灰（text-3）の等幅の数字で沈める（数は合図ではない・板 Search の `.chip .c`）。
///
/// 見た目の札は 34、上下 5 の余白まで押せる＝**押せる範囲は 44**（地図の切り替えと同じ形）。
/// 幅も 44 を下回らせない（「秋」「夜」のような1文字の札は字と左右の余白で約 41 にしかならない）。
/// 並べる側は `.padding(.vertical, -PillChip.tapSlack)` を外側（横の ScrollView の外）に付け、
/// 並びの見た目の間隔を前のまま保つ。
struct PillChip: View {

    let title: String
    /// 添える件数（タグの枚数など）。nil なら出さない
    var count: Int?
    /// 件数を字で添える（旅のトランクの部品箱の「4/12」・2026-10-17）。`count` より先に見る
    var countText: String?
    let selected: Bool
    /// 押すと外れる札（探すの「こう読みました」・札 #623・2026-11-15 判断）。選んだ見た目のまま、
    /// チェックの代わりに右に × を置く（押す前に「外れる」と分かる形）
    var removable = false
    /// **今いる所の印**（段へ飛ぶチップ・2026-12-04）。押して選び取る札ではないのでチェックは付けず、
    /// 字の下の線で見せる（色だけで伝えない。幅が変わらないので、流しても列が動かない）
    var marksPlace: Bool
    let action: () -> Void

    /// チェックの印を付けるか（外せる札は ×、「今いる所」の札は付けない）
    nonisolated static func showsCheckmark(selected: Bool, removable: Bool, marksPlace: Bool) -> Bool {
        selected && !removable && !marksPlace
    }

    /// 字の下に線を引くか（「今いる所」の札だけ）
    nonisolated static func showsUnderline(selected: Bool, marksPlace: Bool) -> Bool { selected && marksPlace }

    /// 見た目の札の高さ（板の chip 34。土台の `JPHeight` に無いのでここに持つ）
    nonisolated static let height: CGFloat = 34
    /// 札の上下に足す押せるだけの余白（34＋5＋5＝44）
    nonisolated static let tapSlack: CGFloat = (WebTheme.minTapTarget - height) / 2

    init(title: String, count: Int? = nil, countText: String? = nil, selected: Bool,
         removable: Bool = false, marksPlace: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.count = count
        self.countText = countText
        self.selected = selected
        self.removable = removable
        self.marksPlace = marksPlace
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: JPSpace.xxs) {
                // 選んだ印。色だけに頼らない。外せる札はチェックの代わりに右の × で見せる
                if Self.showsCheckmark(selected: selected, removable: removable, marksPlace: marksPlace) {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.bold))
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(JPFont.footnote.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                    .overlay(alignment: .bottom) {
                        if Self.showsUnderline(selected: selected, marksPlace: marksPlace) {
                            Capsule().fill(WebTheme.accent).frame(height: 2).offset(y: 4)
                        }
                    }
                if let label = countText ?? count.map({ "\($0)" }) {
                    Text(label)
                        .font(JPFont.number(JPTypeScale.footnote, weight: .regular, relativeTo: .footnote))
                        .foregroundStyle(selected ? WebTheme.accent : WebTheme.text3)
                }
                if removable {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 14)
            .frame(minWidth: WebTheme.minTapTarget, minHeight: Self.height)
            .foregroundStyle(selected ? WebTheme.accent : WebTheme.text)
            .jpChosenFace(selected, rest: WebTheme.surface, restBorder: WebTheme.hairline)
            // 余白で広げる——字を大きくしても札の上下に押せる余白が残る
            .padding(.vertical, Self.tapSlack)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 選んだ札の面の値（板 CommonButtonsChips の `.chip.on`・2026-12-29）。字は真鍮（`WebTheme.accent`）
enum JPChosenLook {
    /// 地（#1C170E・透けない）。**真鍮は黒い地の上だけ**なので、地図の上の札でもこの地を敷けば読める
    nonisolated static let fill = WebTheme.accentSoft
    /// 縁（真鍮 55%）
    nonisolated static let border = WebTheme.accent.opacity(0.55)
}

extension View {
    /// 選べる札の面（カプセル）。選んだら真鍮の縁と暗い地、選んでいなければ `rest` と `restBorder`
    func jpChosenFace(_ chosen: Bool, rest: Color = .clear, restBorder: Color = .clear) -> some View {
        self
            .background(chosen ? JPChosenLook.fill : rest, in: Capsule())
            .overlay(Capsule().strokeBorder(chosen ? JPChosenLook.border : restBorder, lineWidth: JPStroke.hairline))
    }
}
