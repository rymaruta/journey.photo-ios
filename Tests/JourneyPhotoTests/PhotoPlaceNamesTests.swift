import XCTest
@testable import JourneyPhoto

/// AI の答えた名前を台帳に突き合わせる（`PhotoPlaceNames`・2026-12-26）。違う場所を出すくらいなら出さない
final class PhotoPlaceNamesTests: XCTestCase {

    /// 市区町村の表は、Linux の `swift test` ではアプリの束に無い
    private static let offices: [MunicipalOffices.Entry] = {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/JourneyPhoto/Resources/japan-municipal-offices.json")
        return (try? Data(contentsOf: file)).map(MunicipalOffices.parse) ?? []
    }()

    private func spot(_ slug: String, _ name: String, en: String? = nil, prefecture: String? = nil, city: String? = nil,
                      country: String? = nil, aliases: [String]? = nil, stage: String = "published") throws -> OfficialSpot {
        var region: [String: Any] = [:]
        region["prefecture"] = prefecture
        region["country"] = country
        region["city"] = city
        var row: [String: Any] = ["spotId": "sp_\(slug)", "slug": slug, "name": name, "stage": stage, "region": region,
                                  "coords": ["lat": 34.35, "lng": 130.89]]
        row["nameEn"] = en
        row["aliases"] = aliases
        return try JSONDecoder.api.decode(OfficialSpot.self, from: JSONSerialization.data(withJSONObject: row))
    }

    private func names() throws -> PhotoPlaceNames {
        PhotoPlaceNames(index: [
            try spot("tsunoshima", "角島大橋", en: "Tsunoshima Bridge", prefecture: "山口県"),
            try spot("kinkaku", "鹿苑寺（金閣寺）", en: "Kinkaku-ji", prefecture: "京都府"),
            try spot("zocalo", "ソカロ", en: "Zócalo", country: "メキシコ"),
            try spot("hase-nara", "長谷寺", prefecture: "奈良県"), try spot("hase-kana", "長谷寺", prefecture: "神奈川県"),
            try spot("karasu", "カラス", prefecture: "東京都"),
            try spot("draft", "下書きの岬", prefecture: "東京都", stage: "review"),
        ], aliases: ["kinkaku": ["金閣"]], offices: Self.offices)
    }

    func testOnlyExactLedgerNamesAreShown() throws {
        let names = try names()
        func match(_ name: String, en: String = "", area: String = "", country: String = "") -> [String] {
            names.match([.init(name: name, nameEn: en, area: area, country: country)]).map(\.slug)
        }
        XCTAssertEqual(match("角島大橋"), ["tsunoshima"])
        XCTAssertEqual(match("架空の岬"), [], "台帳に無い名前を出した")
        XCTAssertEqual(match("角島"), [], "含むだけの名前を出した")
        XCTAssertEqual(match("角島大橋の夕日"), [])
        XCTAssertEqual(match("鹿苑寺", area: "京都市", country: "日本"), ["kinkaku"], "かっこ書きを外した名前")
        XCTAssertEqual(match("金閣"), ["kinkaku"], "別名")
        XCTAssertEqual(match("", en: "KINKAKUJI", area: "京都府"), ["kinkaku"])
        XCTAssertEqual(match("", en: "zocalo", country: "メキシコ"), [], "英語名だけで、地域が合うと確かめていない")
        XCTAssertEqual(match("ｶﾗｽ"), ["karasu"])
        XCTAssertEqual(match("ガラス"), [], "濁点を落とした")
        XCTAssertEqual(match("下書きの岬"), [], "公開していない所を出した")
        XCTAssertEqual(match(""), [])
        XCTAssertEqual(names.match([.init(name: "金閣"), .init(name: "角島大橋"), .init(name: "鹿苑寺", area: "京都市")]).map(\.slug),
                       ["kinkaku", "tsunoshima"])
    }

    /// 同じ名前の、ほかの国や県の所を出さない（見直しで見つかった実例）
    func testNamesInAnotherCountryOrPrefectureAreDropped() throws {
        let names = PhotoPlaceNames(index: [
            try spot("merdeka", "ムルデカ・スクエア", en: "Merdeka Square", prefecture: "クアラルンプール", country: "マレーシア",
                     aliases: ["独立広場", "Independence Square"]),
            try spot("central", "セントラル・マーケット", en: "Central Market", prefecture: "クアラルンプール", country: "マレーシア"),
            try spot("kiyomizu", "清水寺", en: "Kiyomizu-dera", prefecture: "京都府", city: "京都市東山区"),
            try spot("hase", "長谷寺", en: "Hasedera Temple", prefecture: "奈良県", city: "桜井市"),
            try spot("jindai-tokyo", "深大寺", en: "Jindaiji Temple", prefecture: "東京都", city: "調布市"),
            try spot("jindai-chiba", "甚大寺", en: "Jindaiji Temple", prefecture: "千葉県", city: "佐倉市"),
            try spot("oiran", "花魁淵の吊橋", prefecture: "長野県", city: "木曽郡大桑村"),
            try spot("hyde-london", "ハイド・パーク", en: "Hyde Park", prefecture: "イングランド", city: "ロンドン", country: "イギリス"),
            try spot("hyde-sydney", "シドニーのハイド・パーク", en: "Hyde Park", prefecture: "ニューサウスウェールズ州", city: "シドニー", country: "オーストラリア"),
            try spot("portland-or", "ポートランド", prefecture: "オレゴン州", city: "ポートランド", country: "アメリカ"),
            try spot("portland-me", "ポートランド", prefecture: "メイン州", city: "ポートランド", country: "アメリカ"),
            try spot("eiffel", "エッフェル塔", en: "Eiffel Tower", prefecture: "イル＝ド＝フランス", city: "パリ", country: "フランス"),
        ], aliases: [:], offices: Self.offices)
        func match(_ name: String, _ en: String, _ area: String, _ country: String) -> [String] {
            names.match([.init(name: name, nameEn: en, area: area, country: country)]).map(\.slug)
        }
        XCTAssertEqual(match("独立広場", "Independence Square", "キーウ", "ウクライナ"), [], "ウクライナの写真にマレーシアの札")
        XCTAssertEqual(match("独立広場", "Independence Square", "クアラルンプール", "マレーシア"), ["merdeka"])
        XCTAssertEqual(match("中央市場", "Central Market", "アデレード", "オーストラリア"), [])
        XCTAssertEqual(match("セントラル・マーケット", "Central Market", "", "マレーシア"), [], "どの町にもある名前を、地域を確かめずに出した")
        XCTAssertEqual(match("清水寺", "Kiyomizu-dera", "安来市", "日本"), [], "島根の写真に京都の札")
        XCTAssertEqual(match("清水寺", "Kiyomizu-dera", "島根県", "日本"), [])
        XCTAssertEqual(match("清水寺", "Kiyomizu-dera", "", "日本"), [])
        XCTAssertEqual(match("清水寺", "Kiyomizu-dera", "京都市左京区", "日本"), ["kiyomizu"], "政令市の区は、市で見る")
        XCTAssertEqual(match("長谷寺", "Hase-dera", "鎌倉市", "日本"), [], "鎌倉の写真に奈良の札")
        XCTAssertEqual(match("長谷寺", "Hase-dera", "鎌倉", ""), [])
        XCTAssertEqual(match("長谷寺", "Hase-dera", "奈良県 桜井市", "日本"), ["hase"])
        XCTAssertEqual(match("深大寺", "Jindaiji Temple", "調布市", "日本"), ["jindai-tokyo"], "英語名の当たりを足した")
        XCTAssertEqual(match("深大寺", "Jindaiji Temple", "調布", "日本"), ["jindai-tokyo"])
        XCTAssertEqual(match("", "Jindaiji Temple", "佐倉市", "日本"), ["jindai-chiba"])
        XCTAssertEqual(match("", "Jindaiji Temple", "", "日本"), [])
        XCTAssertEqual(match("花魁淵の吊橋", "", "大桑村", "日本"), ["oiran"])
        XCTAssertEqual(match("花魁淵の吊橋", "", "", ""), ["oiran"], "ほかに無い名前は、地域が無くても出す")
        XCTAssertEqual(match("花魁淵の吊橋", "", "", "フランス"), [])
        XCTAssertEqual(match("ハイド・パーク", "Hyde Park", "シドニー", "オーストラリア"), ["hyde-sydney"], "シドニーの写真にロンドンの札")
        XCTAssertEqual(match("ポートランド", "", "オレゴン州", "アメリカ合衆国"), ["portland-or"])
        XCTAssertEqual(match("ポートランド", "", "", "アメリカ"), [], "決まらない同名を2枚並べた")
        XCTAssertEqual(match("ポートランド", "", "ポートランド", "アメリカ"), [])
        XCTAssertEqual(match("エッフェル塔", "Eiffel Tower", "パリ", "フランス"), ["eiffel"])
        XCTAssertEqual(match("エッフェル塔", "Eiffel Tower", "", "フランス"), ["eiffel"])
        XCTAssertEqual(match("エッフェル塔", "Eiffel Tower", "ラスベガス", "アメリカ"), [])
    }

    func testReadsJapaneseAreas() throws {
        let areas = JapanAreas(offices: Self.offices, spots: [])
        XCTAssertEqual(areas.read("神奈川県鎌倉市").cities, ["神奈川県/鎌倉市"])
        XCTAssertEqual(areas.read("東村山市").prefectures, ["東京都"], "山形の村山市と読んだ")
        XCTAssertEqual(areas.read("京都").prefectures, ["京都府"])
        XCTAssertEqual(areas.read("東京都 台東区").cities, ["東京都/台東区"])
        XCTAssertEqual(areas.read("名古屋市中区").cities, ["愛知県/名古屋市"])
        XCTAssertEqual(areas.read("郡山市").cities, ["福島県/郡山市"])
        XCTAssertEqual(areas.read("府中市").prefectures, ["東京都", "広島県"])
        XCTAssertTrue(areas.read("嵐山のあたり").isEmpty)
        XCTAssertTrue(areas.read("").isEmpty)
    }
}
