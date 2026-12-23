import XCTest
@testable import JourneyPhoto

/// 「AI に聞く」の、1.6.4 より悪くなっていた読み（2026-12-23・配る前の読み直しで出た指摘）。
/// どの試験も、直した聞き方と、**似ているが読みを変えてはいけない聞き方**の両方を見る
final class AskFinalTests: XCTestCase {

    private typealias Past = AskConditions.Past
    private let tokyo = Photo.Coords(lat: 35.681, lng: 139.767)

    private static func rows() throws -> [OfficialSpot] {
        func row(_ id: String, _ name: String, _ country: String, _ prefecture: String?, _ city: String?, _ category: String, _ text: String = "名所です。") -> String {
            let region = ["\"country\":\"\(country)\"", prefecture.map { "\"prefecture\":\"\($0)\"" }, city.map { "\"city\":\"\($0)\"" }].compactMap { $0 }.joined(separator: ",")
            return """
            {"spotId":"\(id)","slug":"\(id)","name":"\(name)","region":{\(region)},"coords":{"lat":10.0,"lng":20.0},"category":"\(category)","stage":"published","summary":"\(text)"}
            """
        }
        func temple(_ i: Int) -> String {
            """
            {"spotId":"tera\(i)","slug":"tera\(i)","name":"見本寺第\(i)堂","region":{"prefecture":"京都府","city":"京都市北区"},"coords":{"lat":35.0\(i),"lng":135.7},"category":"寺社","stage":"published","summary":"寺です。"}
            """
        }
        let extra = [
            """
            {"spotId":"daibutsu","slug":"daibutsu","name":"鎌倉大仏（高徳院）","region":{"prefecture":"神奈川県","city":"鎌倉市"},"coords":{"lat":35.317,"lng":139.536},"category":"寺社","stage":"published","summary":"銅の大仏です。"}
            """,
            row("cmzoo", "チェンマイ動物園", "タイ", "チエンマイ県", "ムアンチエンマイ郡", "動物園"),
            row("bcparliament", "ブリティッシュコロンビア州議事堂", "カナダ", "ブリティッシュコロンビア州", "ビクトリア", "建築"),
            row("canterbury", "カンタベリー大聖堂", "イギリス", "ケント州", "カンタベリー", "教会"),
            row("leoncathedral", "レオン大聖堂", "スペイン", "カスティーリャ・イ・レオン州", "レオン", "教会"),
            row("leonmonastery", "サン・ミゲル修道院", "スペイン", "レオン県", "グラデフェス", "教会"),
            row("botines", "カサ・ボティネス", "スペイン", "レオン県", "レオン", "建築"),
            row("suwon", "水原華城", "韓国", "京畿道", "水原市", "城"),
            row("bongeunsa", "奉恩寺", "韓国", "ソウル特別市", "江南区", "寺院"),
            row("jiuzhaigou", "九寨溝", "中国", "四川省", nil, "湖沼"),
            row("monolake", "モノ湖", "アメリカ", "カリフォルニア州", "モノ郡", "湖沼"),
            row("miri", "ニア国立公園", "マレーシア", "サラワク州", "ミリ省", "洞窟"),
            row("chillon", "シヨン城", "スイス", "ヴォー州", nil, "城"),
        ] + (1...6).map { row("vic\($0)", "ビクトリア州の見本\($0)", "オーストラリア", "ビクトリア州", nil, "海岸") }
            + (1...6).map { row("nz\($0)", "クック見本\($0)", "ニュージーランド", "カンタベリー地方", nil, "山岳") }
            + (1...3).map { row("leon\($0)", "レオン見本\($0)", "スペイン", "レオン県", nil, "山岳") }
            + (1...7).map { row("valais\($0)", "アレッチ見本\($0)", "スイス", "ヴァレー州", nil, "山岳") }
            + (1...8).map { row("wien\($0)", "見本美術館\($0)", "オーストリア", nil, "ウィーン", "美術館") }
            + (9...10).map { row("wien\($0)", "見本美術館\($0)", "オーストリア", "ウィーン", nil, "美術館") }
            + (1...9).map(temple)
        return try AskCityTests.rows().map { s in
            // 台帳と同じ文（動物園があることは、文にだけ書いてある）
            guard s.name == "ソウル大公園" else { return s }
            let data = Data(row("seoulpark", "ソウル大公園", "韓国", "京畿道", "果川市", "公園", "動物園や植物園があります。").utf8)
            return try JSONDecoder.api.decode(OfficialSpot.self, from: data)
        } + JSONDecoder.api.decode([OfficialSpot].self, from: Data("[\(extra.joined(separator: ","))]".utf8))
    }

    private func conditions(_ q: String, past: [Past] = []) throws -> AskConditions {
        let rows = try Self.rows()
        return AskConditions.resolve(q, past: past, index: AskSpotIndexCache.index(for: rows), spots: rows)
    }

    private func brief(_ q: String, past: [Past] = [], here: Photo.Coords? = nil) throws -> AskBrief {
        AskBrief.now(q, past: past, spots: try Self.rows(), here: here)
    }

    private func names(_ b: AskBrief) -> [String] { b.wantsSpots ? b.picks.map(\.spot.name) : [] }

    private func past(_ q: String) throws -> Past { Past(question: q, spotIds: try brief(q).picks.map(\.spot.spotId)) }

    // MARK: - 近く

    func testNearCountriesAndNearbyInANamedPlace() throws {
        for q in ["近い国がいい", "近い国でおすすめ", "近い海外"] { XCTAssertFalse(try conditions(q).near, q) }
        for (q, place) in [("大阪の近場でおすすめの観光スポット", "大阪府"), ("奈良の近場", "奈良県"), ("京都の最寄りの温泉", "京都府")] {
            let c = try conditions(q)
            XCTAssertFalse(c.near, q)
            XCTAssertEqual(c.place?.label, place, q)
            XCTAssertEqual(c.keywords, [], q)
        }
        XCTAssertFalse(names(try brief("奈良の近場", here: tokyo)).isEmpty)
        for q in ["近場でおすすめ", "最寄りの温泉", "近い滝"] { XCTAssertTrue(try conditions(q).near, q) }
    }

    // MARK: - 海外の地名

    func testCityWhoseSpotsAreFiledNextDoor() throws {
        for q in ["チェンマイの動物園", "タイのチェンマイで動物園"] { XCTAssertEqual(names(try brief(q)), ["チェンマイ動物園"], q) }
        for q in ["ソウルの動物園", "ソウルで動物園に行きたい"] { XCTAssertEqual(names(try brief(q)), ["ソウル大公園"], q) }
        // 都市の中に合う所があれば、混ぜない
        XCTAssertEqual(names(try brief("チェンマイのお寺")), ["ワット・プラシン"])
        XCTAssertFalse(names(try brief("ソウル 観光")).contains("ソウル大公園"))
        XCTAssertEqual(names(try brief("ソウルの滝")), [])
    }

    func testSameWordInTwoCountries() throws {
        XCTAssertEqual(names(try brief("カナダのビクトリア")), ["ブリティッシュコロンビア州議事堂"])
        XCTAssertEqual(names(try brief("カンタベリーの大聖堂")), ["カンタベリー大聖堂"])
        XCTAssertEqual(names(try brief("イギリスのカンタベリー")), ["カンタベリー大聖堂"])
        XCTAssertFalse(names(try brief("ニュージーランドのカンタベリー")).contains("カンタベリー大聖堂"))
        XCTAssertFalse(names(try brief("オーストラリアのビクトリア")).contains("ブリティッシュコロンビア州議事堂"))
        XCTAssertTrue(names(try brief("レオンの大聖堂に行きたい")).contains("レオン大聖堂"))
        XCTAssertFalse(names(try brief("ビクトリア州でおすすめ")).contains("ブリティッシュコロンビア州議事堂"))
    }

    /// 市の欄の書き方が違うだけの所を、よく知られた所より先にしない（「パリの美術館」からロダン美術館が落ちた）
    func testCityFieldDoesNotChangeTheOrderInsideACity() throws {
        XCTAssertEqual(Set(names(try brief("ウィーンの美術館"))), Set((1...8).map { "見本美術館\($0)" }))
    }

    func testKoreanCitiesAndFood() throws {
        for q in ["水原でおすすめ", "水原"] { XCTAssertEqual(names(try brief(q)), ["水原華城"], q) }
        XCTAssertEqual(names(try brief("江南でおすすめ")), ["奉恩寺"])
        for q in ["四川料理のお店", "四川料理", "四川ラーメン"] { XCTAssertNil(try conditions(q).place, q) }
        XCTAssertEqual(names(try brief("四川でおすすめ")), ["九寨溝"])
        XCTAssertEqual(try conditions("韓国料理のお店").place?.label, "韓国")
    }

    func testEverydayKatakanaIsNotAPlace() throws {
        for q in ["35ミリで撮れる京都の夜景", "思い出に残るモノを撮れる京都の所"] { XCTAssertEqual(try conditions(q).place?.label, "京都府", q) }
        for q in ["おすすめのモノはある？", "バレーの合宿ができる所", "ボーっとできる所"] { XCTAssertNil(try conditions(q).place, q) }
        for (q, name) in [("モノ湖に行きたい", "モノ湖"), ("ミリ省でおすすめ", "ニア国立公園"), ("ヴォー州の城", "シヨン城")] { XCTAssertTrue(names(try brief(q)).contains(name), q) }
    }

    // MARK: - 使い方の質問

    func testCalledAndChosenAreNotPrivacy() throws {
        for q in ["モネの池と呼ばれている池の名前は？", "天空の鳥居と呼ばれる場所の名前は？", "名前が天空の城と呼ばれている所はどこ？", "インスタの投稿で見た場所、天使の道と呼ばれている所はどこ？", "学校が選ばれた町並み", "名前がえらばれた名所", "がんばれと名前の付いた石",
                  "家族だけで子どもに見せたい夜景", "友達だけに見せたい秘密の絶景はどこ？", "家族だけに見せたい絶景スポット", "顔が隠せる撮影スポット", "場所をぼかして背景に使える花畑"] {
            XCTAssertFalse(AskQuery.asksHowToUse(q), q)
        }
        for q in ["名前ばれたくない", "投稿したら学校ばれちゃう？", "本名がばれるのがいや", "もしばれたら住所はどうなる？", "住所はバレる？", "友達だけに見せたい", "夜景の写真を友達だけに見せたい", "撮った場所を隠したい", "写真の場所をぼかしたい", "桜の写真の場所を隠したい", "滝の場所を隠したい", "友達だけに見せたい滝の写真"] {
            XCTAssertTrue(AskQuery.asksHowToUse(q), q)
        }
    }

    func testTripPreambleIsNotHowTo() throws {
        for q in ["旅行の計画中です。みんなで見られる紅葉スポットは？", "旅行の予定です。家族で一緒に見られる夜景は？", "旅の計画を立てています。みんなで見られる花火はどこ？", "旅行の計画で迷ってる。子どもに見せられる滝", "今度の旅行の予定に、イルミネーションが見られる所を追加したい"] {
            XCTAssertFalse(AskQuery.asksHowToUse(q), q)
        }
        for q in ["旅行の計画って友だちと一緒に編集できますか？", "旅行プランを友達に見せるには？", "旅行の予定をあとから追加できる？", "旅行プランはみんなで見られる？", "旅行プランに観光スポットを追加するには？", "旅行の予定に紅葉の所を追加する方法", "旅行の予定に滝を追加できる？"] {
            XCTAssertTrue(AskQuery.asksHowToUse(q), q)
        }
    }

    // MARK: - 夜市

    func testNightMarketIsNotTonightInTheCity() throws {
        for q in ["今夜市内で見られる夜景", "深夜市街地の夜景"] { XCTAssertEqual(try conditions(q).subjects.map(\.id), ["nightview"], q) }
        for q in ["台湾の夜市", "台北で夜市に行きたい"] { XCTAssertEqual(try conditions(q).subjects.map(\.id), ["nightmarket"], q) }
    }
}
