import XCTest
@testable import JourneyPhoto

/// スクショから見つける（2026-12-22）。固定したいのは:
///  1. 名前の拾い方: 行や空白で分かれた字、旧字や「ヶ」「ケ」の揺れ、長い名前の中の短い名前、別名
///  2. 県での絞り: 画像の県や市で同じ名前の所を決める。合わない県の短い名前は出さない
///  3. 短い名前: 手がかりが無ければ出すが、はじめは選ばない
///  4. 見つからなかった字は、場所らしいものだけ数行
///  5. はじめに選んでおく場所と、旅行プランにする場所
final class ScreenshotPlacesTests: XCTestCase {

    // MARK: - 見本

    private func spot(_ slug: String, _ name: String, prefecture: String?, city: String? = nil, country: String? = nil,
                      en: String? = nil, stage: String = "published") throws -> OfficialSpot {
        var region: [String: String] = [:]
        region["prefecture"] = prefecture
        region["city"] = city
        region["country"] = country
        var row: [String: Any] = ["spotId": "sp_\(slug)", "slug": slug, "name": name, "stage": stage, "region": region]
        if let en { row["nameEn"] = en }
        return try JSONDecoder.api.decode(OfficialSpot.self, from: JSONSerialization.data(withJSONObject: row))
    }

    private func catalog() throws -> ScreenshotPlaceCatalog {
        let index = [
            try spot("motonosumi", "元乃隅神社", prefecture: "山口県", city: "長門市"),
            try spot("tsunoshima", "角島大橋", prefecture: "山口県", city: "下関市"),
            try spot("beppu-benten", "別府弁天池", prefecture: "山口県", city: "美祢市"),
            try spot("akiyoshido", "秋芳洞", prefecture: "山口県", city: "美祢市"),
            try spot("chikurinji", "竹林寺", prefecture: "高知県", city: "高知市"),
            try spot("hasedera-nara", "長谷寺", prefecture: "奈良県", city: "桜井市"),
            try spot("hasedera-kamakura", "鎌倉 長谷寺", prefecture: "神奈川県", city: "鎌倉市"),
            try spot("kinkakuji", "鹿苑寺（金閣寺）", prefecture: "京都府", city: "京都市北区"),
            try spot("kiyomizudera", "清水寺", prefecture: "京都府", city: "京都市東山区"),
            try spot("fushimi-inari", "伏見稲荷大社", prefecture: "京都府", city: "京都市伏見区"),
            try spot("chichibugahama", "父母ヶ浜", prefecture: "香川県", city: "三豊市"),
            try spot("osorezan", "恐山", prefecture: "青森県", city: "むつ市"),
            try spot("fujisan-akita", "富士山（秋田県）", prefecture: "秋田県", city: "横手市"),
            try spot("sumiyoshi-shimonoseki", "下関 住吉神社", prefecture: "山口県", city: "下関市"),
            try spot("sumiyoshi-hakata", "博多 住吉神社", prefecture: "福岡県", city: "福岡市博多区"),
            try spot("meijijingu", "明治神宮", prefecture: "東京都", city: "渋谷区"),
            try spot("miyajidake", "宮地嶽神社（光の道）", prefecture: "福岡県", city: "福津市"),
            try spot("toyama-chiba", "富山", prefecture: "千葉県", city: "南房総市"),
            try spot("saint-malo", "サン・マロ", prefecture: "ブルターニュ", country: "フランス", en: "Saint-Malo"),
            try spot("malo", "マロ", prefecture: "ヴェネト", country: "イタリア"),
            try spot("draft", "下書きの大滝", prefecture: "山口県", stage: "review"),
        ]
        let aliases = ["akiyoshido": ["百枚皿", "特別天然記念物", "美祢 秋芳洞"], "kinkakuji": ["北山殿", "五重塔"]]
        return ScreenshotPlaceCatalog(index: index, aliases: aliases, offices: [])
    }

    private func read(_ pages: String...) throws -> ScreenshotPlaces.Result {
        ScreenshotPlaces.find(pages: pages.map { ScreenshotPlaces.lines(from: $0) }, in: try catalog())
    }

    private func slugs(_ result: ScreenshotPlaces.Result) -> [String] { result.found.map(\.spot.slug) }
    private func sure(_ result: ScreenshotPlaces.Result) -> [String] { result.found.filter(\.isSure).map(\.spot.slug) }

    // MARK: - 1. 名前の拾い方

    /// 模型の3枚（紹介の投稿と地図のスクショ）
    func testReadsTheThreeShotsOfTheMockup() throws {
        let result = try read("山口の絶景\n元乃隅神社", "角島大橋 青すぎ", "別府弁天池 秋芳洞\n海辺のカフェ波音")
        XCTAssertEqual(sure(result), ["motonosumi", "tsunoshima", "beppu-benten", "akiyoshido"])
        XCTAssertEqual(result.missed, ["海辺のカフェ波音"])
        XCTAssertFalse(result.noText)
    }

    /// 行、空白、全角の空白で分かれた名前。区切りの「、」はまたがない
    func testNamesSplitByLinesAndSpaces() throws {
        XCTAssertEqual(sure(try read("元乃隅\n神社")), ["motonosumi"])
        XCTAssertEqual(sure(try read("元 乃 隅　神 社")), ["motonosumi"])
        XCTAssertEqual(slugs(try read("元乃隅、神社")), [])
        XCTAssertEqual(slugs(try read("京都\n金閣\n寺")), [], "3字の名前は行をまたいで拾わない")
    }

    /// 「ヶ」「ケ」、旧字、全角と半角、丸の数字の見出し
    func testVariantLetters() throws {
        XCTAssertEqual(sure(try read("香川\n①父母ケ浜")), ["chichibugahama"])
        XCTAssertEqual(sure(try read("宮地岳神社")), ["miyajidake"])
        XCTAssertEqual(sure(try read("ｻﾝ･ﾏﾛ フランス")), ["saint-malo"])
    }

    /// 長い名前だけ。カタカナの名前は、別の言葉の途中に当てない
    func testLongerNameWinsAndWordsAreNotCut() throws {
        XCTAssertEqual(slugs(try read("イタリアとフランス サン・マロ")), ["saint-malo"], "「マロ」を別に拾っている")
        XCTAssertEqual(slugs(try read("フランスのサンマロン")), [])
        XCTAssertEqual(slugs(try read("恐山温泉郷へ 青森")), [], "続いた漢字の途中の短い名前を拾っている")
    }

    /// かっこの中の呼び名と、大社を略した呼び名は、その所。違う字で当たったら画像の字を添える
    func testOtherNamesOfTheSameSpot() throws {
        let result = try read("京都 金閣寺\n伏見稲荷")
        XCTAssertEqual(sure(result), ["kinkakuji", "fushimi-inari"])
        XCTAssertEqual(result.found.map(\.matched), [nil, nil])
        XCTAssertEqual(try read("東京 明治神社").found.map(\.matched), ["明治神社"], "神社と神宮の取り違え")
    }

    /// 場所の名前ではない別名、場所の種類だけの別名、下書きの行は拾わない
    func testGenericAliasesAndDraftsAreIgnored() throws {
        XCTAssertEqual(slugs(try read("山口の特別天然記念物")), [])
        XCTAssertEqual(slugs(try read("京都の五重塔")), [])
        XCTAssertEqual(slugs(try read("下書きの大滝")), [])
    }

    /// 1番目の読みが外れた行は、2番目の読みで拾う（確かな名前だけ）
    func testUsesLaterReadings() throws {
        let line = ImageTextLine(texts: ["元乃偶神杜", "元乃隅神社"], box: .zero)
        XCTAssertEqual(sure(ScreenshotPlaces.find(pages: [[line]], in: try catalog())), ["motonosumi"])
        let short = ImageTextLine(texts: ["竹休寺", "竹林寺"], box: .zero)
        XCTAssertEqual(slugs(ScreenshotPlaces.find(pages: [[short]], in: try catalog())), [])
    }

    // MARK: - 2. 県での絞り

    /// 同じ名前の所は、画像の県か市にある方
    func testPrefectureOrCityPicksTheRightOne() throws {
        XCTAssertEqual(sure(try read("長谷寺\n奈良県桜井市")), ["hasedera-nara"])
        XCTAssertEqual(sure(try read("長谷寺\n鎌倉")), ["hasedera-kamakura"])
        XCTAssertEqual(sure(try read("福岡旅行\n住吉神社")), ["sumiyoshi-hakata"])
        XCTAssertEqual(sure(try read("京都清水寺")), ["kiyomizudera"], "県の名前が続いているだけの名前")
    }

    /// 決められない同じ名前は、どちらも選ばずに出す
    func testUndecidedNamesAreShownUnselected() throws {
        let result = try read("住吉神社")
        XCTAssertEqual(Set(slugs(result)), ["sumiyoshi-shimonoseki", "sumiyoshi-hakata"])
        XCTAssertEqual(sure(result), [])
    }

    /// 県の手がかりは画像ごと。隣の画像の県で短い名前を決めない
    func testCluesStayInsideOneImage() throws {
        XCTAssertEqual(sure(try read("高知の旅", "竹林寺")), [])
        XCTAssertEqual(slugs(try read("高知の旅", "竹林寺")), ["chikurinji"])
    }

    /// 「東京都」の中の「京都」を京都と読まない
    func testPrefectureNamesAreReadWhole() throws {
        let page = ScreenshotPlaces.Page(["東京都渋谷区"])
        XCTAssertEqual(ScreenshotPlaces.areas(mentionedIn: page, hits: [], catalog: try catalog()), ["東京都"])
        XCTAssertEqual(ScreenshotPlaceCatalog.Regions.municipality("京都市東山区"), "京都市")
        XCTAssertEqual(ScreenshotPlaceCatalog.Regions.municipality("木曽郡大桑村"), "大桑村")
        XCTAssertEqual(ScreenshotPlaceCatalog.Regions.municipality("大和郡山市"), "大和郡山市")
        XCTAssertNil(ScreenshotPlaceCatalog.Regions.municipality("渋谷区"))
    }

    // MARK: - 3. 短い名前

    func testShortNamesNeedAClue() throws {
        let alone = try read("竹林寺の紅葉")
        XCTAssertEqual(slugs(alone), ["chikurinji"])
        XCTAssertEqual(sure(alone), [], "手がかりの無い3字の名前を選んでいる")
        XCTAssertEqual(ScreenshotPlacesText.note(for: alone.found[0]), "同じ名前の別の所かもしれません")
        XCTAssertEqual(sure(try read("竹林寺\n高知市五台山")), ["chikurinji"])
        XCTAssertEqual(slugs(try read("奈良県生駒市\n竹林寺")), [], "違う県の同じ名前の寺を出している")
    }

    /// 2字の名前は、県が合っても選ばない。県の名前と同じ2字（千葉の「富山」）は出さない
    func testTwoLetterNames() throws {
        let result = try read("青森 恐山")
        XCTAssertEqual(slugs(result), ["osorezan"])
        XCTAssertEqual(sure(result), [])
        XCTAssertEqual(slugs(try read("恐山")), [])
        XCTAssertEqual(slugs(try read("千葉と富山")), [])
    }

    /// かっこで場所を断っている名前（秋田の富士山）を、ただの「富士山」で出さない
    func testSharedNameWithRegionInParentheses() throws {
        XCTAssertEqual(slugs(try read("富士山")), [])
        XCTAssertEqual(slugs(try read("山梨 富士山")), [])
        XCTAssertEqual(sure(try read("秋田 富士山")), [])
    }

    // MARK: - 4. 見つからなかった字

    func testMissedWordsAreOnlyPlaceLike() throws {
        let result = try read("12:30\n保存した投稿\nおすすめのカフェ10選\n海辺のカフェ波音\n大阪城\n山口県\n美術館\nいいね！1,234件\n青い橋\n白い灯台\n赤い鳥居の寺")
        XCTAssertEqual(result.found, [])
        XCTAssertEqual(result.missed, ["海辺のカフェ波音", "大阪城", "青い橋"], "数行まで、場所らしい字だけ")
    }

    func testNoText() throws {
        XCTAssertTrue(ScreenshotPlaces.find(pages: [[], []], in: try catalog()).noText)
        XCTAssertTrue(try read("!? 、、").noText)
        XCTAssertFalse(try read("おはよう").noText)
    }

    /// 同じ場所が何枚にも出たら1つ。どれかで決められていれば選ぶ
    func testSameSpotInSeveralImages() throws {
        let result = try read("竹林寺", "高知 竹林寺")
        XCTAssertEqual(slugs(result), ["chikurinji"])
        XCTAssertEqual(sure(result), ["chikurinji"])
    }

    // MARK: - 5. 選ぶ

    func testInitialSelection() throws {
        let found = try read("山口\n元乃隅神社\n角島大橋\n別府弁天池", "竹林寺").found
        XCTAssertEqual(found.count, 4)
        XCTAssertEqual(ScreenshotPlaces.initialSelection(found, taken: [], room: .max),
                       ["sp_motonosumi", "sp_tsunoshima", "sp_beppu-benten"], "決められない所を選んでいる")
        XCTAssertEqual(ScreenshotPlaces.initialSelection(found, taken: ["sp_motonosumi"], room: .max),
                       ["sp_tsunoshima", "sp_beppu-benten"], "もう入っている所を選んでいる")
        XCTAssertEqual(ScreenshotPlaces.initialSelection(found, taken: ["sp_motonosumi"], room: 1), ["sp_tsunoshima"])
        XCTAssertEqual(ScreenshotPlaces.initialSelection(found, taken: [], room: 0), [])
    }

    func testTripPlaces() throws {
        let found = try read("山口\n元乃隅神社\n角島大橋\n別府弁天池").found
        XCTAssertEqual(ScreenshotPlaces.tripPlaces(found, selected: ["sp_tsunoshima"], added: ["sp_motonosumi"],
                                                   taken: ["sp_motonosumi", "sp_beppu-benten"]).map(\.slug),
                       ["motonosumi", "tsunoshima", "beppu-benten"], "前から入っている所が黙って抜けている")
        XCTAssertEqual(ScreenshotPlaces.tripPlaces(found, selected: [], added: [], taken: ["sp_beppu-benten"]).map(\.slug),
                       ["beppu-benten"], "全部もう入っているなら、それで作る")
        XCTAssertEqual(ScreenshotPlaces.tripPlaces(found, selected: [], added: [], taken: []), [])
    }

    /// 旅行プランの行き先に足す: 上限まで。外しても一覧に残る
    @MainActor
    func testAddFoundToTrip() throws {
        let model = TripCreateModel()
        let places = try read("山口\n元乃隅神社\n角島大橋").found.map { TripDraft.place(spot: $0.spot) }
        model.addFound(places)
        model.addFound(places)
        XCTAssertEqual(model.picked, places)
        XCTAssertEqual(model.found, places, "同じ場所を2度並べている")
        model.toggle(places[0])
        XCTAssertEqual(model.count, 1)
        XCTAssertEqual(model.found, places, "外したら戻せなくなっている")
    }

    func testWords() {
        XCTAssertEqual(ScreenshotPlacesText.reading(current: 1, total: 3), "3枚のうち1枚目を読んでいます")
        XCTAssertEqual(ScreenshotPlacesText.add(count: 4), "4か所を行きたい場所に入れる")
        XCTAssertEqual(ScreenshotPlacesText.failed(count: 2), "2か所は入れられませんでした。もう一度お試しください")
        XCTAssertNil(ScreenshotPlacesText.unreadable(0))
    }
}
