import Foundation

/// **読めなかった写真の、並びの中の場所**（2026-12-06 判断・札 #793 の確かめ役の指摘）。
///
/// 読めなかった写真を読み直すと、前は一番後ろに並んだ（選んだ順が崩れる）。読めなかったときに
/// 「どの写真のすぐ後ろだったか」（`Anchor`）を覚えておき、読み直せたらそこへ差し込む。
/// 下書きには写真の id ではなく「読めた写真と合わせた並びの何番目か」（`positions`）を残し、
/// 開き直したときに `anchors` で「どの写真のすぐ後ろか」へ戻す。画面を持たない（試験で確かめる）
enum UnreadableOrder {

    /// 読めなかった1枚の場所。`after` はすぐ前に並ぶ写真（nil は先頭）
    struct Anchor: Equatable, Sendable {
        let after: UUID?
    }

    /// 読めた写真（`items` の順）と読めなかった写真（`missing` の順・それぞれの `Anchor`）を合わせた並びで、
    /// 読めなかった写真が何番目か（`missing` と同じ順）。すぐ前の写真がもう無ければ、一番後ろに置く。
    /// 同じ写真の後ろの読めなかった写真どうしは、`missing` の順に並ぶ
    static func positions(items: [UUID], missing: [Anchor]) -> [Int] {
        enum Entry { case item(UUID), missing(Int, after: UUID?) }
        var combined = items.map(Entry.item)
        for (k, anchor) in missing.enumerated() {
            var at: Int
            if let after = anchor.after {
                at = combined.firstIndex { if case .item(after) = $0 { return true } else { return false } }
                    .map { $0 + 1 } ?? combined.count
            } else {
                at = 0
            }
            // 同じ写真の後ろに先に入れた分の、さらに後ろ
            while at < combined.count, case .missing(_, let other) = combined[at], other == anchor.after { at += 1 }
            combined.insert(.missing(k, after: anchor.after), at: at)
        }
        var result = Array(repeating: 0, count: missing.count)
        for (index, entry) in combined.enumerated() {
            if case .missing(let k, _) = entry { result[k] = index }
        }
        return result
    }

    /// `positions` の逆: 合わせた並びの何番目か（`positions`）から、読めなかった写真ごとの `Anchor`（同じ順）。
    /// 番号が並びの外・重なっているときは一番後ろ（最後の写真の後ろ）にする
    static func anchors(items: [UUID], positions: [Int]) -> [Anchor] {
        let total = items.count + positions.count
        var slot: [Int: Int] = [:]
        for (k, position) in positions.enumerated() where (0..<total).contains(position) && slot[position] == nil {
            slot[position] = k
        }
        var result = Array(repeating: Anchor(after: items.last), count: positions.count)
        var next = 0
        var last: UUID?
        for index in 0..<total {
            if let k = slot[index] {
                result[k] = Anchor(after: last)
            } else if next < items.count {
                last = items[next]
                next += 1
            }
        }
        return result
    }

    /// 読み直した写真を差し込む場所（`items` の中の番号）。すぐ前の写真がもう無ければ一番後ろ
    static func insertIndex(items: [UUID], anchor: Anchor) -> Int {
        guard let after = anchor.after else { return 0 }
        return items.firstIndex(of: after).map { $0 + 1 } ?? items.count
    }
}
