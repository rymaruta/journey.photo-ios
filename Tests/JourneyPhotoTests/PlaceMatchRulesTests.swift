import XCTest
@testable import JourneyPhoto

/// 見比べた点で AI の札を確かめ、似た所を足す決まり（`PlaceMatchRules`）と、国と県の読み取り（`PlaceAreas`）。
/// 決まりの線は測った値なので、測ったときの札（`Fixtures/place-match-cards.json`、番号と点だけ）と1枚ずつ比べる
final class PlaceMatchRulesTests: XCTestCase {

    private typealias Point = PlaceMatchRules.Point

    /// 1枚: AI の札、AI の答えた国と県（0 は読めない）、点 `[番号, 国, 県, 点]`、測ったときの札、正解
    private func photos() throws -> [[Row]] {
        try JSONDecoder().decode([[Row]].self, from: Data(contentsOf: AskSearchTests.fixtures.appendingPathComponent("place-match-cards.json")))
    }

    func testCardsMatchTheMeasuredOnes() throws {
        let sets = try photos()
        XCTAssertEqual(sets.map(\.count), [80, 126])
        for (set, rows) in sets.enumerated() {
            for (i, row) in rows.enumerated() {
                let cards = PlaceMatchRules.cards(row.cards.map(String.init), answered: row.area, points: row.all)
                XCTAssertEqual(cards, row.expected.map(String.init), "組 \(set) の \(i) 枚目")
            }
        }
        // 表が壊れていないか: 札の中に正解がある写真（今、新しい決まり）
        func hits(_ rows: [Row], _ cards: (Row) -> [Int]) -> Int { rows.filter { row in row.truth.map(cards(row).contains) == true }.count }
        XCTAssertEqual(sets.map { hits($0, \.cards) }, [19, 22])
        XCTAssertEqual(sets.map { hits($0, \.expected) }, [27, 27])
    }

    /// `scores` の点の所を、a から順に
    private func points(_ scores: [Double], country: String = "日本", prefecture: String? = "山口県", from first: String = "a") -> [Point] {
        let start = first.unicodeScalars.first!.value
        return scores.enumerated().map { i, score in
            Point(id: String(UnicodeScalar(start + UInt32(i))!), area: .init(country: country, prefecture: prefecture), score: score)
        }
    }

    private let home = PlaceMatchRules.Area(country: "日本", prefecture: nil)

    func testAnswersFarBelowTheBestAreDropped() {
        let close = points([0.60, 0.59, 0.58, 0.57, 0.41, 0.39])
        XCTAssertEqual(PlaceMatchRules.cards(["f", "e"], answered: home, points: close), ["e"])
        XCTAssertEqual(PlaceMatchRules.cards(["x", "f"], answered: home, points: close), ["x"], "代表写真の無い所は残す")
        XCTAssertEqual(PlaceMatchRules.cards(["f", "e"], answered: home, trusted: ["f"], points: close), ["f", "e"], "ほかの手がかりのある札を落とした")
        // 比べるのは、その札の国の中
        let abroad = points([0.90], country: "フランス", from: "p") + points([0.65], country: "スイス", from: "s")
        XCTAssertEqual(PlaceMatchRules.cards(["s", "f"], answered: nil, points: close + abroad), ["s"], "ほかの国の1位と比べた")
    }

    func testNothingIsAddedWithoutACountry() {
        let clear = points([0.80, 0.50, 0.45, 0.40])
        XCTAssertEqual(PlaceMatchRules.cards([], answered: nil, points: clear), [])
        XCTAssertEqual(PlaceMatchRules.cards([], answered: .init(country: "フランス"), points: clear), [], "ほかの国の所を足した")
        XCTAssertEqual(PlaceMatchRules.cards([], answered: home, points: clear), ["a"])
    }

    func testLineDependsOnThePrefecture() {
        let some = points([0.60, 0.50, 0.49, 0.48]), little = points([0.60, 0.50, 0.57, 0.56])
        XCTAssertEqual(PlaceMatchRules.cards([], answered: home, points: some), [])
        XCTAssertEqual(PlaceMatchRules.cards([], answered: .init(country: "日本", prefecture: "沖縄県"), points: some), [])
        XCTAssertEqual(PlaceMatchRules.cards([], answered: .init(country: "日本", prefecture: "山口県"), points: some), ["a"])
        XCTAssertEqual(PlaceMatchRules.cards([], answered: .init(country: "日本", prefecture: "山口県"),
                                             points: points([0.60, 0.58, 0.57, 0.56])), [])
        XCTAssertEqual(PlaceMatchRules.cards([], answered: .init(country: "日本", prefecture: "山口県"), points: little), ["a", "c", "d"])
        // どちらも県が分からないのは「同じ県」ではない
        XCTAssertEqual(PlaceMatchRules.cards([], answered: home, points: points([0.60, 0.50, 0.49, 0.48], prefecture: nil)), [])
    }

    func testOrderAndNumberOfCards() {
        let close = points([0.60, 0.58, 0.57, 0.30])
        XCTAssertEqual(PlaceMatchRules.cards([], answered: home, points: close), ["a", "b", "c"])
        XCTAssertEqual(PlaceMatchRules.cards(["x", "b"], answered: home, points: close), ["x", "b", "a"])
        XCTAssertEqual(PlaceMatchRules.cards(["x", "a"], answered: home, points: close), ["a", "x", "b"], "両方が指した所が先頭でない")
        XCTAssertEqual(PlaceMatchRules.cards(["x", "y", "z", "w"], answered: nil, points: []), ["x", "y", "z"])
        // 似た所を足さない写真でも、両方が指した所は先頭
        XCTAssertEqual(PlaceMatchRules.cards(["x", "a"], answered: home, points: points([0.60, 0.58, 0.57, 0.56])), ["a", "x"])
        // 4か所に足りない国
        XCTAssertEqual(PlaceMatchRules.cards([], answered: home, points: points([0.60, 0.58])), ["a", "b"])
    }

    // MARK: - 国と県

    func testCountryAndPrefectureAreRead() throws {
        let spots = try [
            ("神奈川県", "鎌倉市", nil), ("神奈川県", "横浜市", nil), ("長野県", "木曽郡大桑村", nil), ("京都府", "京都市東山区", nil), ("京都府", "京都市", nil),
            ("東京都", "府中市", nil), ("広島県", "府中市", nil), ("広島県", "府中市", nil), ("山口県", "", nil),
            ("カリフォルニア州", "サンフランシスコ", "アメリカ"), ("ニューヨーク州", "ニューヨーク", "アメリカ"), ("イングランド", "ロンドン", "イギリス"),
            ("", "シンガポール", "シンガポール"), ("広東省", "広州市", "中国"), ("イル＝ド＝フランス", "パリ", "フランス"), ("ソウル特別市", "", "韓国"),
            ("香港", "中西区", "香港"), ("台北市", "", "台湾"),
        ].enumerated().map { try Self.spot("\($0)", prefecture: $1.0, city: $1.1, country: $1.2) }
        let areas = PlaceAreas(spots: spots)
        // 測ったときの道具の答え
        let cases: [(String, String, String?, String?)] = [
            ("日本", "神奈川県 鎌倉市", "日本", "神奈川県"), ("日本", "鎌倉市", "日本", "神奈川県"), ("日本", "鎌倉", "日本", "神奈川県"),
            ("日本", "京都市左京区", "日本", "京都府"), ("日本", "木曽郡大桑村", "日本", "長野県"), ("日本", "大桑村", "日本", "長野県"),
            ("日本", "府中市", "日本", "広島県"), ("日本", "山口", "日本", "山口県"), ("日本", "青森県", "日本", nil), ("日本", "", "日本", nil),
            ("アメリカ合衆国", "ニューヨーク", "アメリカ", "ニューヨーク州"), ("アメリカ", "カリフォルニア", "アメリカ", "カリフォルニア州"),
            ("アメリカ", "テキサス州", "アメリカ", nil), ("英国", "ロンドン", "イギリス", "イングランド"), ("大韓民国", "ソウル特別市", "韓国", "ソウル特別市"),
            ("中華人民共和国", "広州市天河区", "中国", "広東省"), ("中国", "広東", "中国", nil), ("シンガポール", "シンガポール", "シンガポール", nil),
            // 県の名前の途中から、別の県を読まない
            ("日本", "東京都府中市", "日本", "東京都"), ("日本", "日本の東京都府中市", "日本", "東京都"),
            // 国を「中国」と答えた、香港と台湾
            ("中国", "香港", "香港", "香港"), ("中華人民共和国", "台湾 台北市", "台湾", nil), ("中国", "マカオ", "中国", nil),
            ("フランス", "パリ", "フランス", "イル＝ド＝フランス"), ("ウクライナ", "キーウ", nil, nil), ("", "鎌倉市", nil, nil),
        ]
        for (country, area, wantCountry, wantPrefecture) in cases {
            let read = areas.read(.init(country: country, area: area))
            XCTAssertEqual(read?.country, wantCountry, "\(country) \(area)")
            XCTAssertEqual(read?.prefecture, wantPrefecture, "\(country) \(area)")
        }
    }

    static func spot(_ id: String, prefecture: String? = nil, city: String? = nil, country: String? = nil,
                     lat: Double = 34.35, lng: Double = 130.89) throws -> OfficialSpot {
        var region: [String: Any] = [:]
        region["prefecture"] = prefecture
        region["city"] = city
        region["country"] = country
        return try JSONDecoder.api.decode(OfficialSpot.self, from: JSONSerialization.data(withJSONObject: [
            "spotId": id, "slug": id, "name": "名前\(id)", "stage": "published", "region": region, "coords": ["lat": lat, "lng": lng],
        ]))
    }
}

/// 測ったときの1枚
private struct Row: Decodable {
    let cards: [Int]
    let answered: [Int]?
    let points: [[Double]]
    let expected: [Int]
    let truth: Int?

    var area: PlaceMatchRules.Area? { answered.map { Self.area($0[0], $0[1]) } }
    var all: [PlaceMatchRules.Point] {
        points.map { .init(id: String(Int($0[0])), area: Self.area(Int($0[1]), Int($0[2])), score: $0[3]) }
    }
    private static func area(_ country: Int, _ prefecture: Int) -> PlaceMatchRules.Area {
        .init(country: String(country), prefecture: prefecture == 0 ? nil : String(prefecture))
    }
}
