import Foundation

/// AI の1つ目の答えの、国と地域の字（書いてあったまま）。写真は1回しか見せないので、読み方を直しても読み直せるように字で残す
struct PhotoPlaceAnswer: Codable, Equatable, Sendable {
    let country: String
    let area: String
    /// 観光スポットの代表写真と、もう見比べた（下書きの控えにだけ残す。1枚につき1回）
    var isCompared: Bool?
}

/// AI の答えた国と地域の字を、台帳の国と県（州）に読み替える表（2026-12-27）。見比べる相手の国を決める（`PlaceMatchRules`）。
///
/// 名前の突き合わせ（`PhotoPlaceNames`）は「食い違うか」を見る。こちらは「どこか」を1つに決める
struct PlaceAreas: Sendable {

    private static let home = "日本"

    /// 国の名前（そろえた形）から、台帳の書き方
    private var countries: [String: String] = [:]
    /// 国ごとの、市や県の名前から、その名前の所がいちばん多い県
    private var prefectures: [String: [String: String]] = [:]
    private var homePrefectures: [String] = []

    init(spots: [OfficialSpot]) {
        var counts: [String: [String: [(prefecture: String, count: Int)]]] = [:]
        for spot in spots {
            let area = Self.area(of: spot), city = spot.region?.city ?? ""
            countries[PhotoPlaceNames.country(area.country)] = area.country
            guard let prefecture = area.prefecture else { continue }
            for name in Set([prefecture, Self.cut(prefecture), city, Self.cut(city), Self.withoutCounty(city)]) where !name.isEmpty {
                var rows = counts[area.country, default: [:]][name] ?? []
                if let i = rows.firstIndex(where: { $0.prefecture == prefecture }) { rows[i].count += 1 } else { rows.append((prefecture, 1)) }
                counts[area.country, default: [:]][name] = rows
            }
        }
        // 同じ数なら、台帳で先に出てくる県
        prefectures = counts.mapValues { $0.mapValues { rows in rows.dropFirst().reduce(rows[0]) { $1.count > $0.count ? $1 : $0 }.prefecture } }
        homePrefectures = Set((prefectures[Self.home] ?? [:]).values).sorted()
    }

    /// 観光スポットの国と県
    static func area(of spot: OfficialSpot) -> PlaceMatchRules.Area {
        let prefecture = spot.region?.prefecture ?? ""
        return .init(country: spot.countryAbroad ?? home, prefecture: prefecture.isEmpty ? nil : prefecture)
    }

    /// 台帳に無い国は nil。県が読めなければ国だけ
    func read(_ answer: PhotoPlaceAnswer) -> PlaceMatchRules.Area? {
        let said = PhotoPlaceNames.country(answer.country)
        let within = PhotoPlaceNames.writtenAsChina(said, area: PhotoPlaceNames.key(answer.area)).lazy.compactMap { countries[$0] }.first
        guard let country = within ?? countries[said] else { return nil }
        let area = answer.area
        // いちばん前に書いてある県（「東京都府中市」の中の「京都府」は読まない）
        if country == Self.home, let written = homePrefectures.compactMap({ name in area.range(of: name).map { (name, $0.lowerBound) } })
            .min(by: { $0.1 < $1.1 })?.0 { return .init(country: country, prefecture: written) }
        // 「京都市左京区」は「京都市」
        let city = area.dropFirst().firstIndex(of: "市").map { String(area[...$0]) } ?? ""
        let names = country == Self.home ? [city, Self.withoutCounty(area), area, Self.cut(area)] : [area, Self.cut(area), city]
        return .init(country: country, prefecture: names.lazy.compactMap { prefectures[country]?[$0] }.first)
    }

    /// 語尾を1つ外した名前（「鎌倉市」は「鎌倉」）
    private static func cut(_ name: String) -> String {
        name.last.map("市区町村郡島県州府都".contains) == true ? String(name.dropLast()) : name
    }

    /// 郡を外した名前（「木曽郡大桑村」は「大桑村」）
    private static func withoutCounty(_ name: String) -> String {
        name.dropFirst().lastIndex(of: "郡").map { String(name[name.index(after: $0)...]) } ?? name
    }
}
