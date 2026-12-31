import Foundation

/// 観光スポットの一覧（`OfficialSpotIndexView`）の**見出しの開け閉め**と、**見ていた位置**。端末に覚える（`SpotIndexFoldStore`）。
///
/// - **見出しを押すと閉じる、開く。** 地図の「リスト」と同じ見出し（`RegionFoldHeader`）
/// - **開いたときは閉じておく**（段が2つ以上のとき）。県と国の見出しが並ぶ目次になる
/// - **いくつでも開ける。** 1つだけにすると、下の段を開いたとき上が勝手に閉じて、押した見出しが飛んでいく
/// - **探す欄で絞っている間は開いておく**（結果を閉じた見出しの下に隠さない）。その間に押した開け閉めは覚えない
struct SpotIndexFolds: Equatable, Codable {

    /// 押して決めた開け閉め（段の id → 開いているか）。押していない段は既定（`defaultOpen`）
    var open: [String: Bool] = [:]
    /// 見ていた位置（いちばん上に見えていた見出しか行の id）。無ければ頭から
    var anchor: String?

    /// 押していない段の既定。**閉じておくのは、段が2つ以上あり、絞っていないときだけ**
    static func defaultOpen(sectionCount: Int, filtering: Bool) -> Bool {
        filtering || sectionCount <= 1
    }

    func isOpen(_ id: String, default fallback: Bool) -> Bool {
        open[id] ?? fallback
    }

    /// 見出しを押した。今の見え方の逆を覚える
    mutating func toggle(_ id: String, default fallback: Bool) {
        open[id] = !isOpen(id, default: fallback)
    }

    /// いちばん上に見えているもの（覚える位置）。`frames` は見出しと行の、一覧の窓の中での上下（窓の上端が 0）。
    /// **半分以上見えている**もの（真ん中が窓の上端より下）のうち、いちばん上。同じ高さなら id の順
    static func topmost(_ frames: [String: ClosedRange<Double>]) -> String? {
        frames
            .filter { ($0.value.lowerBound + $0.value.upperBound) / 2 >= 0 }
            .min { a, b in
                a.value.lowerBound != b.value.lowerBound ? a.value.lowerBound < b.value.lowerBound : a.key < b.key
            }?
            .key
    }

    /// 開き直したときに戻す先。覚えた位置が今の一覧に無ければ nil（頭から）。
    /// 行が閉じた段の中にあれば、その段の見出しへ（行は描かれていないので跳べない）。
    /// **いちばん上の段の見出しなら跳ばない**（頭のままと同じ所。跳ぶと一覧の上の余白の分だけずれる）
    static func restoreTarget(_ anchor: String?, in sections: [RegionList.Section],
                              isOpen: (RegionList.Section) -> Bool) -> String? {
        guard let anchor, anchor != sections.first?.id else { return nil }
        for section in sections {
            if section.id == anchor { return anchor }
            if section.spots.contains(where: { $0.id == anchor }) {
                return isOpen(section) ? anchor : section.id
            }
        }
        return nil
    }

    /// 見出しの読み上げの名前（「アイスランド、120件」「石川県、いまいる県、6件」）。開いているかは値で言う（`spokenState`）。
    /// 見出しの部品（`RegionFoldHeader`）がここだけを使う
    static func spokenTitle(_ title: String, tag: String? = nil, count: String) -> String {
        [title, tag, count].compactMap { $0 }.joined(separator: L("、", ", "))
    }

    /// 見出しの読み上げの値（開いている・閉じている）。色や矢印の向きだけで伝えない
    static func spokenState(open: Bool) -> String {
        open ? L("開いている", "Expanded") : L("閉じている", "Collapsed")
    }
}
