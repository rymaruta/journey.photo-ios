import Foundation

/// 観光スポットの一覧（全国・地方・`OfficialSpotIndexView`）の**見出しの開け閉め**と、**見ていた位置**。
///
/// 2026-11-30 owner「観光スポットの海外とかアイスランドの他に違うのみたいのに閉じれないからスクロールするしかないのめんどくさすぎる」。
/// 前は全国の一覧が県・国の段を全部開いたまま並べていて、「海外」のチップで跳んでも、国の名前の順でいちばん前の
/// アイスランドの行を全部越えないと次の国に行けなかった。
///
/// 2026-11-30 判断（案A を選んだ・案B の地方のチップは前からあるので残す）:
/// - **見出しを押すと閉じる・開く。** 地図の「リスト」（`PhotoMapView.regionSection`）と同じ見出し・同じ矢印・同じ読み上げ
///   （`RegionFoldHeader`）。同じ形の一覧が画面ごとに違う動きをしない
/// - **全国の一覧だけ、開いたときは閉じておく**（段が2つ以上のとき）。県と国の見出しが並ぶ目次になり、
///   見たい県・国を1回押せば中が出る。段が1つしかない一覧は閉じる意味が無いので開いておく
/// - **地方の一覧（「関東」の「すべて見る」から）は開いておく**（確かめ役の指摘・2026-11-30）。「すべて見る」を押した人は
///   行を見に来ていて、閉じておくと行までの押す回数が1回から2回に増える。見出しを押せば閉じられるのは同じ
/// - **いくつでも開ける**（「開いているのは1つだけ」にしない）。下の段を開くと上の段が勝手に閉じて、
///   押した見出しが画面の上へ飛んでいく動きになるため
/// - **探す欄で絞っている間は開いておく。** 絞った結果を閉じた見出しの下に隠さない。絞っている間に押した開け閉めは
///   その間だけ（覚えない）——絞る前に閉じた国が、名前で探したときに中身を隠さないように
/// - 案C（長い段は数件だけ見せて「すべて見る」）にしなかったのは、数件ぶんの行はやはり越えないと次の国へ行けず、
///   「すべて見る」で別の画面に積むと手数が増えるため
///
/// 開け閉めと見ていた位置は、一覧の範囲（全国・地方）ごとに端末に覚える（`SpotIndexFoldStore`）。
/// 戻ったとき・開き直したときに、閉じた段とスクロールの位置が残る。
///
/// 画面を持たない層に置いてあるので、Linux の `swift test` で確かめられる。
struct SpotIndexFolds: Equatable, Codable {

    /// 押して決めた開け閉め（段の id → 開いているか）。押していない段は既定（`defaultOpen`）
    var open: [String: Bool] = [:]
    /// 見ていた位置（いちばん上に見えていた見出しか行の id）。無ければ頭から
    var anchor: String?

    /// 押していない段の既定。**閉じておくのは、全国の一覧で段が2つ以上あり、絞っていないときだけ**
    static func defaultOpen(scope: SpotIndexScope, sectionCount: Int, filtering: Bool) -> Bool {
        filtering || scope != .all || sectionCount <= 1
    }

    /// 見ていた位置を覚える一覧か。**県の一覧は覚えない**（見出しが無く、開き直しても1県の短い並び）。
    /// 覚えない一覧の行は、位置を書く仕組み（`TracksTop`）も付けない
    static func remembersPosition(_ scope: SpotIndexScope) -> Bool {
        switch scope {
        case .prefecture, .country: return false
        case .all, .region: return true
        }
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
