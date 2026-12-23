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
    /// 初めの枠（置ける所が無ければ nil）。全部が入る枠。国の一覧だけは、遠い海外領土などを外して本土に寄せる（`mainland`）
    let frame: MapFraming.Frame?
    /// 国の一覧か（下の行を一覧と同じ形で出す・`PlaceSpotRow.abroad`）
    let abroad: Bool

    /// - Parameter source: 絞る前の索引（国の一覧で、本土がどこかを決めるのに使う）
    init(rows: [OfficialSpot], kind: SpotListKind, state: SpotListState, prefectureChip: String?, source: [OfficialSpot]) {
        var dots: [TripMapLasso.Dot] = [], spots: [String: OfficialSpot] = [:]
        for spot in rows {
            guard let dot = TripMapLasso.dot(spot), spots[dot.id] == nil else { continue }
            spots[dot.id] = spot
            dots.append(dot)
        }
        self.dots = dots
        self.spots = spots
        unplaced = rows.count - dots.count
        abroad = kind.isCountry
        frame = SavedSpotsMap.frame(for: Self.framed(dots, kind: kind, source: source).map(\.coords))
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
        let total = L("\(count.formatted())件", count == 1 ? "1 spot" : "\(count.formatted()) spots")
        return (parts[0], (parts.dropFirst() + [total]).joined(separator: "\u{3000}"))
    }

    // MARK: - 国の一覧の枠

    /// 続いた土地とみなす、隣の観光スポットまでの距離（度・約 900km）。アメリカの本土がつながり、アラスカとハワイは離れる
    private static let linkDegrees = 8.0
    /// 本土とみなすのに要る割合。これより散らばった国は、どこにも寄せない
    private static let mainlandShare = 0.75
    /// 全部の枠が本土の何倍以上に広がるときに寄せるか。スペインとカナリア諸島くらい（約2倍）なら、今までどおり全部を出す
    private static let spreadLimit = 3.0

    /// 枠に入れる点。国の一覧では本土の点だけ。
    /// 本土は**絞り込みの前の、国の全部**で決める（種類で絞ると数が減り、集まっている所が分からなくなる）。
    /// 絞った行の半分以上が本土の外なら、全部を枠に入れる
    private static func framed(_ dots: [TripMapLasso.Dot], kind: SpotListKind, source: [OfficialSpot]) -> [TripMapLasso.Dot] {
        guard case .country(let country) = kind else { return dots }
        let all = source.filter { $0.countryAbroad == country && !$0.isDraft }.compactMap { SavedSpotsMap.usable($0.coords) }
        let main = mainland(all)
        guard main.count < all.count else { return dots }
        let inside = dots.filter { main.contains($0.coords) }
        return inside.count * 2 > dots.count ? inside : dots
    }

    /// 国の本土の座標: `linkDegrees` より近い点をたどってつながる、いちばん大きいまとまり。
    ///
    /// 海外領土の数か所や、座標を間違えた1件で、枠が海や世界全体にならないように（2026-12-23・イギリス、フランス、アメリカ、
    /// オランダ、チリ）。`MapFraming.largestCluster` は旅1回ぶん（約 5°）の窓なので、国の広さには使えない。
    /// 寄せるまでもない国では、渡した点をそのまま返す
    static func mainland(_ coords: [Photo.Coords]) -> [Photo.Coords] {
        var rest = coords
        var best: [Photo.Coords] = []
        // 残りがいちばん大きいまとまりより少なくなったら、もう入れ替わらない
        while rest.count > best.count, let first = rest.popLast() {
            var group = [first]
            var next = 0
            while next < group.count {
                let here = group[next]
                next += 1
                let split = rest.partition { near(here, $0) }
                group += rest[split...]
                rest.removeSubrange(split...)
            }
            if group.count > best.count { best = group }
        }
        guard Double(best.count) >= Double(coords.count) * mainlandShare,
              let whole = SavedSpotsMap.frame(for: coords), let main = SavedSpotsMap.frame(for: best) else { return coords }
        // 1° より狭いまとまりは 1° として比べる（小さい国の近くの島を外さない）
        let floor = MapFraming.padding
        let spread = max(whole.latitudeSpan / max(floor, main.latitudeSpan), whole.longitudeSpan / max(floor, main.longitudeSpan))
        return spread >= spreadLimit ? best : coords
    }

    /// 経度は緯度の分だけ縮め、日付変更線をまたいで比べる
    private static func near(_ a: Photo.Coords, _ b: Photo.Coords) -> Bool {
        let dy = a.lat - b.lat
        guard abs(dy) <= linkDegrees else { return false }
        let dx = (TripMapLasso.unwrapped(a.lng, around: b.lng) - b.lng) * cos((a.lat + b.lat) / 2 * .pi / 180)
        return dx * dx + dy * dy <= linkDegrees * linkDegrees
    }

    // MARK: - 置くピン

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
