import XCTest
@testable import JourneyPhoto

/// 海外の国と地域（2026-12-23）: 国旗の表、代表の写真の選び方、国の一覧と国の画面の中身
final class CountryTableTests: XCTestCase {

    private func spot(_ slug: String, _ country: String?, category: String? = nil, prefecture: String? = nil, city: String? = nil,
                      photo: Bool = true, stage: String = "published", reading: String? = nil) throws -> OfficialSpot {
        func field(_ key: String, _ value: String?) -> String { value.map { ",\"\(key)\":\"\($0)\"" } ?? "" }
        let region = [("country", country), ("prefecture", prefecture), ("city", city)]
            .compactMap { key, value in value.map { "\"\(key)\":\"\($0)\"" } }.joined(separator: ",")
        let image = photo ? ",\"image\":{\"url\":\"https://journey-photo.com/i/\(slug).jpg\",\"author\":\"A\",\"license\":\"CC BY 4.0\"}" : ""
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            ("{\"spotId\":\"sp_\(slug)\",\"slug\":\"\(slug)\",\"name\":\"\(slug)\",\"stage\":\"\(stage)\",\"region\":{\(region)}"
             + field("category", category) + field("reading", reading) + image + "}").utf8))
    }

    // MARK: - 国旗の表

    /// 地域の表にある国は、どれも国旗と代表を持つ（国を足したら、国旗も足す）。逆に、表にだけある国も無い
    func testEveryCountryHasAFlag() {
        let regions = Set(WorldRegions.all.flatMap(\.countries))
        XCTAssertEqual(regions.subtracting(CountryTable.entries.keys), [], "国旗の無い国（CountryTable に足し、Tools/make-country-flags.cjs を流す）")
        XCTAssertEqual(Set(CountryTable.entries.keys).subtracting(regions), [], "地域の表に無い国")
        XCTAssertEqual(Set(CountryTable.entries.values.map(\.code)).count, CountryTable.entries.count, "同じ符号が2つの国にある")
        XCTAssertEqual(CountryTable.flagAsset("イギリス"), "flag-gb")
        XCTAssertNil(CountryTable.flagAsset("知らない国"), "表に無い国は地球の印になる")
        XCTAssertNil(CountryTable.flagAsset(nil))
    }

    /// 国旗の絵が全部入っていて、使わない絵は無い
    func testFlagImagesMatchTheTable() throws {
        let folder = AppSources.repoRoot.appendingPathComponent("Sources/JourneyPhoto/Assets.xcassets/Flags")
        let sets = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".imageset") }
        XCTAssertEqual(Set(sets), Set(CountryTable.entries.keys.compactMap(CountryTable.flagAsset).map { "\($0).imageset" }))
        for set in sets {
            let file = folder.appendingPathComponent(set).appendingPathComponent(set.replacingOccurrences(of: ".imageset", with: ".png"))
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), set)
        }
    }

    // MARK: - 代表の写真

    /// 表の観光スポットに写真があればそれ。無ければ、種類の順、同じなら slug の順（索引の並びに左右されない）
    func testCoverPick() throws {
        let tower = try spot("tower-bridge", "イギリス", category: "橋")
        let castle = try spot("windsor", "イギリス", category: "城"), island = try spot("a-island", "イギリス", category: "島")
        XCTAssertEqual(CountryCover.pick([island, castle, tower], country: "イギリス")?.slug, "tower-bridge")
        let noPhoto = try spot("tower-bridge", "イギリス", category: "橋", photo: false)
        for list in [[island, castle, noPhoto], [noPhoto, castle, island]] {
            XCTAssertEqual(CountryCover.pick(list, country: "イギリス")?.slug, "windsor")
        }
        let castle2 = try spot("alnwick", "知らない国", category: "城")
        XCTAssertEqual(CountryCover.pick([castle, castle2, island], country: "知らない国")?.slug, "alnwick")
        XCTAssertNil(CountryCover.pick([noPhoto], country: "イギリス"), "写真の無い所を代表にした")
        XCTAssertNil(CountryCover.pick([], country: "イギリス"))
    }

    // MARK: - 国の一覧

    /// 地域も国も `WorldRegions` の並び。日本の行と下書きは数えない。表に無い国は最後の「そのほか」
    func testTallyGroupsByRegion() throws {
        let tally = CountryTally([
            try spot("tw", "台湾"), try spot("us", "アメリカ"), try spot("it", "イタリア"), try spot("fr1", "フランス"),
            try spot("fr2", "フランス", photo: false), try spot("draft", "フランス", stage: "review"),
            try spot("kyoto", nil, prefecture: "京都府"), try spot("tokyo", "日本"), try spot("x", "知らない国", photo: false),
        ])
        XCTAssertEqual(tally.areas.map(\.id), ["ヨーロッパ", "北米", "アジア", CountryTally.other])
        XCTAssertEqual(tally.rows.map(\.country), ["フランス", "イタリア", "アメリカ", "台湾", "知らない国"])
        XCTAssertEqual(tally.rows.map(\.count), [2, 1, 1, 1, 1])
        XCTAssertEqual(tally.total, 6)
        XCTAssertEqual(tally.countryCount, 5)
        XCTAssertNil(tally.rows.last?.cover, "写真の無い国は国旗だけの札")
        XCTAssertEqual(PrefectureTally([try spot("kyoto", nil, prefecture: "京都府"), try spot("it", "イタリア")]).world.total, 1)
        XCTAssertTrue(CountryTally([]).areas.isEmpty)
    }

    /// 「47都道府県」の海外の段は、地域ごとに1つずつ。地域が足りなければ2周目で6つまで埋める
    func testFeaturedSpreadsOverRegions() throws {
        let one = try ["フランス", "イタリア", "アメリカ", "カナダ", "オーストラリア", "ブラジル", "トルコ", "台湾", "韓国"]
            .map { try spot("s\($0.hashValue.magnitude)", $0) }
        XCTAssertEqual(CountryTally(one).featured.map(\.country), ["フランス", "アメリカ", "オーストラリア", "ブラジル", "トルコ", "台湾"])
        let few = try ["フランス", "イタリア", "スペイン", "台湾", "韓国"].map { try spot("s\($0.hashValue.magnitude)", $0) }
        XCTAssertEqual(CountryTally(few).featured.map(\.country), ["フランス", "台湾", "イタリア", "韓国", "スペイン"])
    }

    /// 言葉: 数は「か所」、読み上げに国旗や写真を入れない
    func testWords() {
        XCTAssertEqual(CountryText.count(3975), "3,975か所")
        XCTAssertEqual(CountryText.summary(countries: 85, spots: 3975), "85の国と地域\u{3000}3,975か所")
        XCTAssertEqual(CountryText.spoken(.init(country: "イギリス", count: 230, cover: nil)), "イギリス、観光スポット230か所")
    }

    // MARK: - 国の画面

    private func build(_ spots: [OfficialSpot], country: String, category: String? = nil) -> SpotListBuild {
        var state = SpotListState()
        state.category = category
        return SpotListBuild.make(spots, input: .init(kind: .country(country), state: state, month: 12, generation: 0,
                                                      spotsGeneration: 0, hasSource: true, aliasesCount: 0), aliases: [:])
    }

    /// その国の公開中だけ。種類のチップは「すべて」が先で多い順。絞っていないときは代表が先頭、あとは写真のある所、読みの順
    func testCountryListBuild() throws {
        let spots = [
            try spot("bridge-a", "イギリス", category: "橋", photo: false, reading: "あ"),
            try spot("castle-b", "イギリス", category: "城", reading: "い"),
            try spot("castle-a", "イギリス", category: "城", reading: "あ"),
            try spot("tower-bridge", "イギリス", category: "橋", reading: "た"),
            try spot("castle-c", "イギリス", category: "城", photo: false, reading: "う"),
            try spot("museum", "イギリス", category: " ", reading: "ん"),
            try spot("hidden", "イギリス", category: "城", stage: "review"), try spot("louvre", "フランス", category: "美術館"),
        ]
        let all = build(spots, country: "イギリス")
        XCTAssertEqual(all.total, 6)
        XCTAssertEqual(all.categoryChips.map(\.label), ["すべて", "城", "橋"])
        XCTAssertEqual(all.categoryChips.map(\.count), [6, 3, 2])
        XCTAssertEqual(all.rows.map(\.spot.slug), ["tower-bridge", "castle-a", "castle-b", "museum", "bridge-a", "castle-c"])
        XCTAssertEqual(build(spots, country: "イギリス", category: "城").rows.map(\.spot.slug), ["castle-a", "castle-b", "castle-c"])
        XCTAssertEqual(build(spots, country: "イギリス", category: "城").categoryChips.count, 3, "絞ってもチップは減らない")
        XCTAssertEqual(build(spots, country: "モナコ"), SpotListBuild())
    }

    /// 絞り込みを外すと種類も外れる
    func testClearFiltersDropsCategory() {
        var state = SpotListState()
        state.category = "城"
        state.clearFilters()
        XCTAssertNil(state.category)
    }

    /// 行の2行目は「種類　州や地方」。無ければ市町村。国と同じ字と、空の欄は出さない
    func testCountrySubline() throws {
        XCTAssertEqual(SpotListRules.countrySubline(try spot("a", "イギリス", category: "遺跡", prefecture: "イングランド", city: "ソールズベリー")),
                       "遺跡\u{3000}イングランド")
        XCTAssertEqual(SpotListRules.countrySubline(try spot("b", "イギリス", category: "橋", city: "ロンドン")), "橋\u{3000}ロンドン")
        XCTAssertEqual(SpotListRules.countrySubline(try spot("c", "香港", category: "山岳", prefecture: "香港", city: "山頂")), "山岳\u{3000}山頂")
        XCTAssertEqual(SpotListRules.countrySubline(try spot("d", "モナコ", category: "宮殿")), "宮殿")
    }
}
