import Foundation

/// 写真を観光スポットの代表写真と見比べた点（似ている度合い）で、AI の札を確かめ、似た所を足す決まり（2026-12-27）。
///
/// 画面も通信も、点を作る係（`PlaceMatcher`）も知らない。
/// 🔴 **線は、答えの分かる写真80枚と126枚で確かめた値。** 動かすときは測り直す（`PlaceMatchRulesTests` が、測ったときの札と比べる）
enum PlaceMatchRules {

    /// 国と、県（州）。国は台帳の書き方で、日本は「日本」（`PlaceAreas`）
    struct Area: Hashable, Sendable {
        var country: String
        var prefecture: String?
    }

    /// 1か所の点。代表写真の無い所は、点が無い
    struct Point: Equatable, Sendable {
        let id: String
        let area: Area
        let score: Double
    }

    /// AI の札の点が、その国の1位よりこれ以上低ければ落とす
    static let checkGap = 0.20
    /// 1位と4位の点の差がこれ以上なら、似た所を足す
    static let addGap = 0.20
    /// 1位の県が、AI の答えた県と同じときの線
    static let samePrefectureGap = 0.05
    /// 足す2枚目と3枚目は、1位からこの幅の中だけ
    static let spread = 0.05
    /// 札の数
    static let limit = 3

    /// 札の並び（観光スポットの印）
    /// - Parameters:
    ///   - ai: AI の札（自信の順）
    ///   - answered: AI の1つ目の答えの国と県。国が読めなければ nil（確かめるだけで、足さない）
    ///   - trusted: AI の札のうち、ほかの手がかりがあるので点で落とさない所
    ///   - points: 点。`answered` の国と、AI の札の国の分は全部入れる
    static func cards(_ ai: [String], answered: Area?, trusted: Set<String> = [], points: [Point]) -> [String] {
        var cards = ai.filter { id in
            // 代表写真の無い所は確かめようがないので残す
            guard !trusted.contains(id), let own = points.first(where: { $0.id == id }) else { return true }
            let best = points.lazy.filter { $0.area.country == own.area.country }.map(\.score).max() ?? own.score
            return best - own.score < checkGap
        }
        let ranked = points.filter { $0.area.country == answered?.country }
            .sorted { ($1.score, $0.id) < ($0.score, $1.id) }.prefix(limit + 1)
        guard let answered, let best = ranked.first, let last = ranked.last else { return Array(cards.prefix(limit)) }
        // AI の札と見比べの1位が同じ所なら、似た所を足さない写真でも先頭に
        if let place = cards.firstIndex(of: best.id) { cards.insert(cards.remove(at: place), at: 0) }
        // 4か所に足りない国は、比べる4位がいないので足す
        let gap = ranked.count > limit ? best.score - last.score : addGap
        let line = best.area.prefecture != nil && best.area.prefecture == answered.prefecture ? samePrefectureGap : addGap
        if gap >= line {
            cards += ranked.prefix(limit).filter { best.score - $0.score <= spread && !cards.contains($0.id) }.map(\.id)
        }
        return Array(cards.prefix(limit))
    }
}
