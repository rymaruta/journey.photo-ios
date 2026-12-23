import Foundation

/// 場所のバッジ（山・海辺・滝と湖・島・城・寺と神社・本土の四つの端）が数える観光スポット。
///
/// 分類の語はサーバーの `scripts/gen-badge-ledger.ts` の `PLACE_GROUP_CATEGORIES`、四つの端は
/// `api-user/src/badges.ts` の `MAINLAND_ENDS` と同じ。「近くの城を地図で見る」で地図に出す所と、
/// バッジが数える所をずらさない
enum BadgePlace: String, CaseIterable, Equatable, Sendable {
    case mountain, coast, water, island, castle, shrine, ends

    init?(badge key: String) { self.init(rawValue: key) }

    /// 観光スポットの `category` のうち、数えるもの
    var categories: Set<String> {
        switch self {
        case .mountain: return ["山岳", "火山"]
        case .coast: return ["海岸", "岬", "灯台"]
        case .water: return ["滝", "湖沼", "渓谷", "峡谷", "湖", "火口湖", "池", "渓流"]
        case .island: return ["島", "諸島"]
        case .castle: return ["城", "城跡"]
        case .shrine: return ["寺社", "寺院", "神社"]
        case .ends: return []
        }
    }

    static let endSlugs: Set<String> = ["soya-misaki", "nosappu-misaki", "sata-misaki", "kozakibana"]

    func includes(_ spot: OfficialSpot) -> Bool {
        self == .ends ? Self.endSlugs.contains(spot.slug) : categories.contains(spot.category ?? "")
    }

    /// 地図で最初に見せる枠。いる所と、そこから近い順に `nearby` か所が入る大きさ。四つの端は4か所ぜんぶ。
    ///
    /// 位置が分からなければ nil（四つの端だけは位置に依らない）——見ている場所から動かさず、印だけを絞る
    func frame(_ spots: [OfficialSpot], from here: Photo.Coords?) -> MapFraming.Frame? {
        let places = spots.filter(includes).compactMap(\.coords)
        guard !places.isEmpty else { return nil }
        if self == .ends { return Self.box(places) }
        guard let here else { return nil }
        let near = places.map { ($0, TravelDistance.kilometers(from: here, to: $0)) }
            .sorted { $0.1 < $1.1 }.prefix(Self.nearby).map(\.0)
        return Self.box([here] + near)
    }

    static let nearby = 3

    private static func box(_ points: [Photo.Coords]) -> MapFraming.Frame {
        let lats = points.map(\.lat), lngs = points.map(\.lng)
        let south = lats.min() ?? 0, north = lats.max() ?? 0, west = lngs.min() ?? 0, east = lngs.max() ?? 0
        func span(_ width: Double) -> Double { max(MapFraming.minimumSpan, width * MapFraming.padding) }
        return MapFraming.Frame(latitude: (south + north) / 2, longitude: (west + east) / 2,
                                latitudeSpan: span(north - south), longitudeSpan: span(east - west))
    }

    /// 地図の絞り込みの名前（バッジの名前と同じ）
    var name: String { BadgeCatalog.name(rawValue) }

    /// 「近くの城を地図で見る」。四つの端は国に4か所だけなので「近くの」と言わない
    var mapButton: String {
        self == .ends ? L("四つの端を地図で見る", "See the four ends on the map")
            : L("近くの\(name)を地図で見る", "See nearby \(name.lowercased()) on the map")
    }
}
