import Foundation

/// 観光スポットの一覧の「地図で見る」（2026-12-22）。**いま見ている一覧（絞り込みのあと）の観光スポットだけ**を並べた地図の中身。
/// 前はマップのタブへ移り、絞り込みが外れて別の観光スポットまで混ざっていた。
///
/// 押したときの写しを持つ（開いている間に一覧の行が作り直されても、開いた頁が閉じない）
struct SpotListMap: Sendable {

    /// この数までは間引かず全部置く（「3件」と書いて2つしか見えない地図にしない）。地図のタブが一度に置く上限と同じ
    static let limit = OfficialPins.limit
    /// 間引くときの升の数（ピンは 40pt なので、点の地図より粗くする）
    static let cellsPerSide = 7.0

    /// 上の題（「冬に楽しめる」）と、その横の範囲と件数（「石川県　3件」）
    let title: String
    let detail: String
    let dots: [TripMapLasso.Dot]
    /// 点の鍵 → 観光スポット
    let spots: [String: OfficialSpot]
    /// 座標が無くて置けない数
    let unplaced: Int
    /// 全部が入る枠（置ける所が無ければ nil）
    let frame: MapFraming.Frame?

    init(rows: [OfficialSpot], kind: SpotListKind, state: SpotListState, prefectureChip: String?) {
        var dots: [TripMapLasso.Dot] = [], spots: [String: OfficialSpot] = [:]
        for spot in rows {
            guard let dot = TripMapLasso.dot(spot), spots[dot.id] == nil else { continue }
            spots[dot.id] = spot
            dots.append(dot)
        }
        self.dots = dots
        self.spots = spots
        unplaced = rows.count - dots.count
        frame = SavedSpotsMap.frame(for: dots.map(\.coords))
        let heading = Self.heading(kind: kind, state: state, prefectureChip: prefectureChip, count: rows.count)
        title = heading.title
        detail = heading.detail
    }

    /// 題と、範囲と件数。**効いている絞り込みを全部言う**（一覧と違う物が出ていると思わせない）。
    /// 題は絞り込み（季節、名前の順）を先に、無ければ範囲の名前
    static func heading(kind: SpotListKind, state: SpotListState, prefectureChip: String?, count: Int) -> (title: String, detail: String) {
        var parts: [String] = []
        let name = state.name.trimmingCharacters(in: .whitespacesAndNewlines)
        func quoted(_ text: String) -> String { L("「\(text)」", "\"\(text)\"") }
        switch kind {
        case .prefecture(let p, let city):
            if let filter = state.filter { parts.append(filter.tileTitle) }
            if !name.isEmpty { parts.append(quoted(name)) }
            parts.append(city ?? PrefectureAreas.displayName(p))
        case .country(let country):
            if let category = state.category { parts.append(category) }
            parts.append(country)
        case .filtered(let filter):
            parts.append(filter.tileTitle)
            if !name.isEmpty { parts.append(quoted(name)) }
            parts.append(prefectureChip.map(PrefectureAreas.displayName) ?? L("全国", "All Japan"))
        case .near:
            parts.append(L("近くの観光スポット", "Spots near you"))
        case .matched(let query, _):
            parts.append(quoted(query))
            if !name.isEmpty { parts.append(quoted(name)) }
        }
        let total: String
        if case .country = kind { total = CountryText.count(count) } else {
            total = L("\(count.formatted())件", count == 1 ? "1 spot" : "\(count.formatted()) spots")
        }
        return (parts[0], (parts.dropFirst() + [total]).joined(separator: "\u{3000}"))
    }

    /// いまの枠に置くピン。`limit` までは全部、越えたら升ごとに1つ（写真のある所が先・`TripMapLasso.thinned`）。
    /// `keep` は押している所（寄せても引いても消さない）
    static func shown(_ dots: [TripMapLasso.Dot], in frame: MapFraming.Frame, keep: Set<String>) -> [TripMapLasso.Dot] {
        guard dots.count > limit else { return dots }
        return TripMapLasso.thinned(dots, in: frame, keep: keep, wished: [], perSide: cellsPerSide)
    }

    /// 見えている枠の中に、間引いて出していない所があるか（「地図を寄せると、ほかの観光スポットも出ます」）
    static func hidesSome(_ dots: [TripMapLasso.Dot], shown: [TripMapLasso.Dot], in frame: MapFraming.Frame) -> Bool {
        guard shown.count < dots.count else { return false }
        return TripMapLasso.visible(shown, in: frame).count < TripMapLasso.visible(dots, in: frame).count
    }
}
