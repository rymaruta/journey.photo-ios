import Foundation

/// 行きたい場所の一覧と旅行プランをつなぐ決まり（選ぶ、プランへ渡す、どのプランに入っているか）。
///
/// - 項目は既存の `TripItem`（撮影スポット＝`.spot(spotId:)`・撮影地＝`.location(slug:)`）。写しを作らない
/// - 選んだ場所は「旅行プランに入れる」へ渡す（`WishlistTripEntry`。新しく作るときの割り振りは `TripDraft.plan`）
/// - どのプランに入っているかは、プランの一覧と突き合わせるだけ
///
/// サーバー・DB には触らない（既存の作成の口だけ）。
enum SavedSpotsTrip {

    /// 1回に選べる数。写真から選ぶ板と同じ上限（`TripPicker.pickMax`）
    static let selectMax = TripPicker.pickMax

    // MARK: - 選ぶ

    /// 選んだ場所（鍵）。**押した順を覚える**——近い順の案は最初に選んだ場所から始める
    struct Selection: Equatable {
        private(set) var keys: [String] = []

        var count: Int { keys.count }
        var isEmpty: Bool { keys.isEmpty }
        func contains(_ key: String) -> Bool { keys.contains(key) }

        /// 押し直すと外れる。上限に達していたら足さない（`false` を返す）。外したとき・足したときは `true`
        @discardableResult
        mutating func toggle(_ key: String) -> Bool {
            if let at = keys.firstIndex(of: key) {
                keys.remove(at: at)
                return true
            }
            guard keys.count < SavedSpotsTrip.selectMax else { return false }
            keys.append(key)
            return true
        }

        /// 一覧に残っている鍵だけにする（開いている間に行きたいを外した場所を落とす）。選んだ順はそのまま
        mutating func keep(only listed: Set<String>) {
            keys.removeAll { !listed.contains($0) }
        }

        /// 選んだ順の番号（1 から）。選んでいなければ nil（一覧の行の丸に出す）
        func number(of key: String) -> Int? {
            keys.firstIndex(of: key).map { $0 + 1 }
        }

        /// 選んだ順の場所。**地図に無い鍵は落とす**（開いている間に外れたものを数えない）
        func items(in pinned: [SavedSpotsMap.Item]) -> [SavedSpotsMap.Item] {
            let byKey = Dictionary(pinned.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
            return keys.compactMap { byKey[$0] }
        }
    }

    /// 選べる場所か（プランに入れられる鍵がある）。撮影地でスラッグの無いもの・索引に無いスポットは選べない
    static func canSelect(_ item: SavedSpotsMap.Item) -> Bool {
        tripItem(item) != nil
    }

    /// 日程に置く項目。**既存の `TripItem` のまま**（`TripPlanText.choices` と同じ鍵の取り方）
    static func tripItem(_ item: SavedSpotsMap.Item) -> TripItem? {
        switch item.target {
        case .place(let place):
            guard !place.slug.isEmpty, !SavedSpotKey.isOfficial(place.slug) else { return nil }
            return .location(slug: place.slug, note: nil)
        case .official(let row):
            guard let spot = row.spot, !spot.spotId.isEmpty else { return nil }
            return .spot(spotId: spot.spotId, note: nil)
        }
    }

    // MARK: - プランへ渡す

    /// 下書きに置く場所（座標は地図のピンと同じ `item.coords`）。入れられない場所は nil
    static func draftPlace(_ item: SavedSpotsMap.Item) -> TripDraft.Place? {
        guard let tripItem = tripItem(item) else { return nil }
        switch item.target {
        case .official(let row):
            guard let spot = row.spot else { return nil }
            return TripDraft.place(spot: spot)
        case .place(let place):
            let p = TripDraft.place(location: place)
            return TripDraft.Place(item: tripItem, name: item.name, regionLabel: nil, coords: item.coords,
                                   region: p.region, times: [], tie: p.tie)
        }
    }

    /// 選んだ順の、下書きに置ける場所（同じ鍵は1度・入れられない場所は落とす）
    static func draftPlaces(_ selected: [SavedSpotsMap.Item]) -> [TripDraft.Place] {
        var seen = Set<String>()
        return selected.filter { seen.insert($0.key).inserted }.compactMap(draftPlace)
    }

    /// 上限で選べなかったときの知らせ（写真から選ぶ板と同じ）
    static var limitText: String {
        L("一度に選べるのは\(selectMax)か所までです", "You can select up to \(SavedSpotsTrip.selectMax) places at a time")
    }

    /// 行きたい場所の一覧（マイページと、マップの下のシート）のボタンの字。場所のページの「旅行プランに入れる」と同じ言葉
    /// （2026-12-30 owner 承認）。選んだ場所があれば、その数を添える
    static func addLabel(count: Int = 0) -> String {
        guard count > 0 else { return L("旅行プランに入れる", "Add to a trip") }
        return L("この\(count)か所を旅行プランに入れる",
                 count == 1 ? "Add this place to a trip" : "Add these \(count) places to a trip")
    }

    // MARK: - どのプランに入っているか

    /// 項目の鍵（`TripPlanText.Choice.id` と同じ形）
    static func itemKey(_ item: TripItem) -> String {
        switch item {
        case .spot(let spotId, _): return "spot:\(spotId)"
        case .location(let slug, _): return "location:\(slug)"
        }
    }

    /// 項目の鍵 → 入っているプランの題（一覧の並びのまま・同じプランは1度）。題が空なら「無題のプラン」
    static func membership(_ plans: [TripPlan]) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for plan in plans {
            let title = plan.displayTitle
            var inThisPlan = Set<String>()
            for day in plan.days {
                for item in day.items where inThisPlan.insert(itemKey(item)).inserted {
                    out[itemKey(item), default: []].append(title)
                }
            }
        }
        return out
    }

    /// その場所が入っているプランの題（無ければ空）
    static func plans(containing item: SavedSpotsMap.Item, in membership: [String: [String]]) -> [String] {
        guard let tripItem = tripItem(item) else { return [] }
        return membership[itemKey(tripItem)] ?? []
    }

    /// ピンの読み上げ名に足す一言。「旅行プラン「京都の旅」に入っています」。2つ以上は数で言う
    static func membershipPhrase(_ titles: [String]) -> String? {
        switch titles.count {
        case 0: return nil
        case 1: return L("旅行プラン「\(titles[0])」に入っています", "In trip “\(titles[0])”")
        default: return L("旅行プラン\(titles.count)件に入っています", "In \(titles.count) trips")
        }
    }
}
