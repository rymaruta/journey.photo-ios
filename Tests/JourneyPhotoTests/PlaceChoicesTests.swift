import XCTest
@testable import JourneyPhoto

/// 撮影地の欄の候補（`PlaceChoices`）と、欄に入れる字（`LocationMatch.fieldText`）。2026-12-30
final class PlaceChoicesTests: XCTestCase {

    private func spot(_ slug: String, _ name: String, reading: String = "", en: String = "", prefecture: String = "山梨県",
                      city: String = "富士吉田市", lat: Double = 35.5, lng: Double = 138.8) throws -> OfficialSpot {
        let json = """
        {"spotId":"sp_\(slug)","slug":"\(slug)","name":"\(name)","reading":"\(reading)","nameEn":"\(en)","stage":"published",
         "coords":{"lat":\(lat),"lng":\(lng)},"region":{"prefecture":"\(prefecture)","city":"\(city)"}}
        """
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(json.utf8))
    }

    private func place(_ json: String) throws -> PlaceChoice {
        PlaceChoice(place: try JSONDecoder.api.decode(DiscoveryService.Place.self, from: Data(json.utf8)))
    }

    private func apple(_ name: String, _ city: String? = "富士吉田市", _ prefecture: String = "山梨県",
                       lat: Double = 35.49, lng: Double = 138.81) -> PlaceChoice {
        PlaceChoice(apple: name, area: [city, prefecture], coords: .init(lat: lat, lng: lng))
    }

    // MARK: - 字

    func testOldAnswersAreShortened() throws {
        let old = try place(#"{"label":"富士吉田市, 山梨県, 403-8601, 日本","lat":35.49,"lng":138.81}"#)
        XCTAssertEqual([old.name, old.region, old.label], ["富士吉田市", "山梨県", "富士吉田市（山梨県）"])
        let facility = try place(#"{"label":"新倉山浅間公園, 浅間二丁目, 富士吉田市, 山梨県, 403-0011, 日本","lat":35.5,"lng":138.8}"#)
        XCTAssertEqual([facility.name, facility.region, facility.label], ["新倉山浅間公園", "山梨県富士吉田市", "新倉山浅間公園（富士吉田市 山梨県）"])
        let new = try place(#"{"label":"富士吉田市（山梨県）","name":"富士吉田市","region":"山梨県","lat":35.49,"lng":138.81}"#)
        XCTAssertEqual([new.name, new.region, new.label], [old.name, old.region, old.label])
        for (raw, short) in [("パリ, イル＝ド＝フランス, フランス・メトロポリテーヌ, フランス", "パリ（フランス）"),
                             ("白石区, 札幌市, 北海道, 日本", "白石区（札幌市 北海道）"),
                             ("東京都, 日本", "東京都"), ("金沢, 石川", "金沢, 石川"), ("高屋神社", "高屋神社"),
                             ("Fujiyoshida, Yamanashi Prefecture, 403-8601, Japan", "Fujiyoshida, Yamanashi")] {
            XCTAssertEqual(LocationMatch.fieldText(answer: raw), short)
        }
        // もう短い字は、そのまま（区を落とさない）
        for short in ["Louvre Museum, Paris, France", "Honmoku Park, Naka, Yokohama, Kanagawa", "Union Park, Portland, Oregon, United States",
                      "八坂神社（東山区 京都市 京都府）", "ルーヴル美術館（パリ フランス）"] {
            XCTAssertEqual(LocationMatch.fieldText(answer: short), short)
        }
        XCTAssertEqual(apple("富士吉田市").label, "富士吉田市（山梨県）")
        XCTAssertEqual(apple("新倉山浅間公園").label, "新倉山浅間公園（富士吉田市 山梨県）")
        XCTAssertEqual(apple("Kinkaku-ji", "Kyoto", "Kyoto").label, "Kinkaku-ji, Kyoto")
        // 写真の近くの場所のチップも同じ字
        let shop = NearbyPlace(name: "茶屋", coords: .init(lat: 35, lng: 135.78), kind: .food, city: "京都市", area: "京都府")
        XCTAssertEqual(shop.label, "茶屋（京都市 京都府）")
        XCTAssertEqual(UploadPlaceStatus.Chip.recent(shop.label).name, "茶屋")
        XCTAssertEqual(PlaceChoice(apple: "エッフェル塔", area: ["パリ", "フランス"], coords: .init(lat: 48.86, lng: 2.29)).region, "パリ、フランス")
    }

    /// 今までの字で保存した写真と、同じ撮影地のページにまとまる
    func testNewTextGathersOldPhotos() throws {
        func photo(_ id: String, _ location: String) throws -> Photo {
            try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"\#(id)","src":"https://x/\#(id).jpg","location":"\#(location)"}"#.utf8))
        }
        let photos = try [photo("a", "富士吉田市, 山梨県, 日本"), photo("b", "富士吉田市, 山梨県, 403-8601, 日本"),
                          photo("c", LocationMatch.fieldText("富士吉田市", area: ["山梨県"])), photo("d", "山梨県富士吉田市")]
        let page = try XCTUnwrap(DerivedSpot.place("富士吉田市（山梨県）", in: photos))
        // 「山梨県富士吉田市」と続けた字はまとまらない（だからこの形にした）
        XCTAssertEqual(Set(page.photos.map(\.id)), ["a", "b", "c"])
        XCTAssertEqual(DerivedSpot.place("山梨県", in: photos)?.count, 4)
        XCTAssertEqual(LocationMatch.display("富士吉田市, 山梨県, 403-8601, 日本"), "富士吉田市（山梨県）")
    }

    /// 画面には、前の長い住所と同じ書き方で出す（同じ所の字が割れない）
    func testShortTextIsShownLikeTheOldAddress() {
        for (short, old, shown) in [
            ("新倉山浅間公園（富士吉田市 山梨県）", "新倉山浅間公園, 浅間二丁目, 富士吉田市, 山梨県, 403-0011, 日本", "新倉山浅間公園（山梨県富士吉田市）"),
            ("Arakurayama Sengen Park, Fujiyoshida, Yamanashi",
             "Arakurayama Sengen Park, Asama 2-chome, Fujiyoshida, Yamanashi Prefecture, 403-0011, Japan",
             "Arakurayama Sengen Park (Fujiyoshida, Yamanashi)"),
        ] {
            XCTAssertEqual(LocationMatch.display(short), shown)
            XCTAssertEqual(LocationMatch.display(old), shown)
        }
        XCTAssertEqual(LocationMatch.display("八坂神社（東山区 京都市 京都府）"), "八坂神社（京都府京都市東山区）")
        XCTAssertEqual(LocationMatch.display("ルーヴル美術館（パリ フランス）"), "ルーヴル美術館（パリ、フランス）")
        XCTAssertEqual(HomeTileText.place("新倉山浅間公園（富士吉田市 山梨県）"), "新倉山浅間公園")
    }

    /// 共有カードは、施設の名前ではなく県と市。名前に括弧や読点があっても読む
    func testShareCardReadsFacilityText() {
        for (text, prefecture, city) in [
            ("新倉山浅間公園（富士吉田市 山梨県）", "山梨県", "富士吉田市"), ("八坂神社（東山区 京都市 京都府）", "京都府", "京都市"),
            ("稲荷神社（船津 富士河口湖町 山梨県）", "山梨県", "富士河口湖町"), ("蔵王キツネ村（白石市 宮城県）", "宮城県", "白石市"),
            ("カフェ（本店）（高松市 香川県）", "香川県", "高松市"), ("海、山、カフェ（高松市 香川県）", "香川県", "高松市"),
            ("Arakurayama Sengen Park, Fujiyoshida, Yamanashi", "Yamanashi", "Fujiyoshida"),
        ] {
            let card = LocationMatch.shareCardPlace(text)
            XCTAssertEqual([card?.primary, card?.secondary], [prefecture, city], text)
            // 「市まで」を選んだ共有の絵に、施設の名前は出ない
            XCTAssertEqual(TravelStory.placeText(text, level: .city), city, text)
            XCTAssertEqual(TravelStory.placeText(text, level: .prefecture), prefecture, text)
        }
        XCTAssertEqual(LocationMatch.shareCardDisplay("カフェ（本店）（高松市 香川県）"), "香川県（高松市）")
        XCTAssertEqual(LocationMatch.shareCardPlace("上高地（長野県）"), .init(primary: "長野県", secondary: nil))
        XCTAssertEqual(TravelStory.placeText("Kinkaku-ji, Kyoto", level: .city), "Kyoto")
        // 「City」「Ward」で終わる施設の名前も出さない
        XCTAssertEqual(TravelStory.placeText("Tokyo Dome City, Tokyo", level: .city), "Tokyo")
        XCTAssertEqual(TravelStory.placeText("Yasaka Shrine, Higashiyama Ward, Kyoto", level: .city), "Higashiyama")
    }

    /// 県の書けない所は「日本」を残して保存し、画面には前と同じく出さない。空白の入った海外の街の名前は割らない
    func testShortTextWithJapanAndForeignCity() {
        for (old, saved, shown) in [("九州, 日本", "九州（日本）", "九州"),
                                    ("Yamanashi Prefecture, Japan", "Yamanashi Prefecture, Japan", "Yamanashi Prefecture")] {
            XCTAssertEqual(LocationMatch.fieldText(answer: old), saved)
            // 編集の欄で、保存ずみの字が変わらない
            XCTAssertEqual(LocationMatch.fieldText(answer: saved), saved)
            XCTAssertEqual([LocationMatch.display(old), LocationMatch.display(saved)], [shown, shown])
            XCTAssertEqual(VisitedCountries.country(in: saved), "日本")
        }
        XCTAssertEqual(LocationMatch.display("スタンフォード大学（Palo Alto アメリカ合衆国）"), "スタンフォード大学（Palo Alto、アメリカ合衆国）")
    }

    /// 短い字でも、カードと人気の撮影地が市と県を読める
    func testShortTextKeepsItsPrefectureElsewhere() {
        let card = LocationMatch.shareCardPlace("富士吉田市（山梨県）")
        XCTAssertEqual([card?.primary, card?.secondary], ["山梨県", "富士吉田市"])
        XCTAssertEqual(LocationMatch.shareCardDisplay("白石区（札幌市 北海道）"), "北海道（札幌市）")
        XCTAssertEqual(LocationMatch.shareCardPlace("パリ（フランス）")?.primary, "フランス")
        XCTAssertEqual(LocationMatch.pieces("オペラ・ガルニエ（パリ）"), ["オペラ・ガルニエ（パリ）"])
        XCTAssertEqual(DiscoverySections.spotName("富士吉田市（山梨県）"), "富士吉田市")
    }

    // MARK: - 当て方と並び

    func testSplitWordsReadingAndEnglishHit() throws {
        let index = OfficialSpotIndex.Prepared([try spot("arakura", "新倉山浅間公園", reading: "あらくらやませんげんこうえん", en: "Arakurayama Sengen Park"),
                                                try spot("other", "北口本宮冨士浅間神社")], aliases: ["arakura": ["忠霊塔"]])
        for text in ["富士吉田 新倉", "新倉　公園", "アラクラヤマ", "あらくら", "arakura", "忠霊塔"] {
            var choices = PlaceChoices()
            choices.start(text, near: nil, index: index, awaitsMore: false)
            XCTAssertEqual(choices.rows.map(\.name), ["新倉山浅間公園"], text)
        }
    }

    func testOrderIsExactThenPrefixThenInsideAndSamePlaceIsOne() throws {
        var choices = PlaceChoices()
        choices.start("富士吉田", near: nil, index: .init([try spot("a", "道の駅 富士吉田")]), awaitsMore: false)
        XCTAssertEqual(choices.rows.map(\.name), ["道の駅 富士吉田"])
        choices.add([apple("Fuji Cafe"), apple("富士吉田駅"), apple("富士吉田市", lat: 35.44),
                     try place(#"{"label":"富士吉田市, 山梨県, 日本","lat":35.49,"lng":138.81}"#)])
        XCTAssertEqual(choices.rows.map(\.name), ["道の駅 富士吉田", "富士吉田市", "富士吉田駅", "Fuji Cafe"])
        XCTAssertEqual(choices.rows[1].source, .place)
    }

    func testRowsOnScreenDoNotMoveWhenAnswersArrive() throws {
        let spots = try (0..<20).map { try spot("s\($0)", "滝の公園\($0)", lat: 35 + Double($0) * 0.1) }
        var choices = PlaceChoices()
        choices.start("公園", near: .init(lat: 35, lng: 138.8), index: .init(spots), awaitsMore: true)
        let before = choices.rows
        XCTAssertEqual(before.map(\.name), ["滝の公園0", "滝の公園1", "滝の公園2", "滝の公園3"])
        choices.add([apple("公園")])
        XCTAssertEqual(Array(choices.rows.prefix(4)), before)
        XCTAssertEqual(choices.rows[4].name, "公園")
        XCTAssertEqual(choices.rows.count, PlaceChoices.spotLimit + 1)
        // 字を足したら、前の語の答えのうち合わない行は消える
        choices.start("公園1", near: nil, index: .init(spots), awaitsMore: true)
        XCTAssertFalse(choices.rows.contains { $0.name == "公園" })
    }

    func testSameNameElsewhereSaysWhere() throws {
        var choices = PlaceChoices()
        choices.start("八幡神社", near: nil, index: nil, awaitsMore: true)
        choices.add([apple("八幡神社"), apple("八幡神社", "高松市", "香川県", lat: 34.3, lng: 134.0), apple("八幡宮")])
        XCTAssertEqual(choices.rows.map(\.label), ["八幡神社（富士吉田市 山梨県）", "八幡神社（高松市 香川県）", "八幡宮（富士吉田市 山梨県）"])

        // サーバーの答えと Apple の地図の答えが同じ字。同じ所は1つ
        choices = PlaceChoices()
        choices.start("八幡神社", near: nil, index: nil, awaitsMore: true)
        choices.add([try place(#"{"label":"八幡神社（高松市 香川県）","name":"八幡神社","region":"香川県高松市","lat":34.3,"lng":134.0}"#),
                     apple("八幡神社"), apple("八幡神社", "高松市", "香川県", lat: 34.35, lng: 134.1)])
        XCTAssertEqual(choices.rows.map(\.label), ["八幡神社（高松市 香川県）", "八幡神社（富士吉田市 山梨県）"])
        XCTAssertEqual(choices.rows.map(\.region), ["香川県高松市", "山梨県富士吉田市"])
    }

    /// サーバーが区で分けた2つは、近くても両方出す
    func testWardsStaySeparate() throws {
        var choices = PlaceChoices()
        choices.start("八坂神社", near: nil, index: nil, awaitsMore: true)
        choices.add([try place(#"{"label":"八坂神社（東山区 京都市 京都府）","name":"八坂神社","region":"京都府京都市東山区","lat":35.0,"lng":135.78}"#),
                     try place(#"{"label":"八坂神社（伏見区 京都市 京都府）","name":"八坂神社","region":"京都府京都市伏見区","lat":34.98,"lng":135.77}"#)])
        XCTAssertEqual(choices.rows.map(\.label), ["八坂神社（東山区 京都市 京都府）", "八坂神社（伏見区 京都市 京都府）"])
        // 保存した字のままでも当たる
        choices.start("八坂神社（東山区 京都市 京都府）", near: nil, index: nil, awaitsMore: true)
        XCTAssertEqual(choices.rows.map(\.label), ["八坂神社（東山区 京都市 京都府）"])
    }

    // MARK: - 2つの検索

    @MainActor
    func testOneFailureStillShowsTheOther() async {
        var shown: [String] = []
        let row = apple("新倉山浅間公園")
        let failures = await PlaceChoices.gather([{ nil }, { [row] }]) { shown += $0.map(\.name) }
        XCTAssertEqual(shown, ["新倉山浅間公園"])
        XCTAssertEqual(failures, 1)
    }

    /// 遅い方を待たずに見せ、遅い方は届いてから足す
    @MainActor
    func testSlowSourceIsAddedLater() async {
        var shown: [[String]] = []
        let fast = apple("早い"), slow = apple("遅い")
        _ = await PlaceChoices.gather([{ [fast] }, {
            try? await Task.sleep(for: .milliseconds(400))
            return [slow]
        }], patience: .milliseconds(50)) { shown.append($0.map(\.name)) }
        XCTAssertEqual(shown, [["早い"], ["遅い"]])
    }

    /// 字が変わって止められた回の答えは見せない
    @MainActor
    func testCancelledAnswersAreDropped() async {
        var shown = 0
        let row = apple("古い")
        let search = Task { @MainActor in
            _ = await PlaceChoices.gather([{
                await Task.detached { try? await Task.sleep(for: .milliseconds(100)) }.value
                return [row]
            }]) { _ in shown += 1 }
        }
        await Task.yield()
        search.cancel()
        await search.value
        XCTAssertEqual(shown, 0)
    }
}
