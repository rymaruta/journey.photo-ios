import XCTest
@testable import JourneyPhoto

/// 「AI に聞く」の並びに、どれくらい知られた所か（索引の `fame`）を使う。
/// 見本の台帳（`Fixtures/ask-fame-spots.json`）は、本物の索引と詳細から取った京都、金沢、パリ、ローマ、バルセロナの行
final class AskFameTests: XCTestCase {

    private let kanazawa = Photo.Coords(lat: 36.578, lng: 136.648)

    private func rows() throws -> [OfficialSpot] {
        try JSONDecoder.api.decode([OfficialSpot].self, from: Data(contentsOf: AskSearchTests.fixtures.appendingPathComponent("ask-fame-spots.json")))
    }

    private func names(_ q: String, past: [AskConditions.Past] = [], here: Photo.Coords? = nil) throws -> [String] {
        AskBrief.now(q, past: past, spots: try rows(), here: here).picks.map(\.spot.name)
    }

    // MARK: - よく知られた所を先に

    func testWellKnownSpotsComeFirst() throws {
        let museums = try names("パリの美術館")
        XCTAssertEqual(Set(museums.prefix(2)), ["ルーヴル美術館", "オルセー美術館"], "\(museums)")
        let rome = try names("ローマの観光スポット")
        XCTAssertEqual(rome.first, "コロッセオ", "\(rome)")
        XCTAssertTrue(rome.contains("フォロ・ロマーノ"), "\(rome)")
        let barcelona = try names("バルセロナの観光スポット")
        XCTAssertEqual(barcelona.first, "サグラダ・ファミリア", "\(barcelona)")
        let temples = try names("京都の寺")
        XCTAssertTrue(temples.prefix(3).contains("清水寺"), "\(temples)")
        XCTAssertTrue(temples.contains("鹿苑寺（金閣寺）"), "\(temples)")
    }

    /// 知られ具合で、よく合う所を追い越させない
    func testFameNeverBeatsTheMatch() throws {
        func spot(_ id: String, _ category: String, _ summary: String, _ fame: Int) -> String {
            #"{"spotId":"\#(id)","slug":"\#(id)","name":"\#(id)","stage":"published","region":{"prefecture":"京都府"},"category":"\#(category)","summary":"\#(summary)","fame":\#(fame)}"#
        }
        // 庭園そのものと、文に庭園が出てくるだけの寺
        let made = try JSONDecoder.api.decode([OfficialSpot].self, from: Data(
            "[\(spot("sp_a", "寺", "庭園がある寺です。", 9)),\(spot("sp_b", "庭園", "池のある庭です。", 1))]".utf8))
        let picks = AskBrief.now("京都の庭園", spots: made, here: nil).picks.map(\.spot.spotId)
        XCTAssertEqual(picks.first, "sp_b")
    }

    // MARK: - 穴場

    func testLesserKnownQuestionsLeaveOutTheFamous() throws {
        let famous: Set = ["清水寺", "平等院鳳凰堂", "鹿苑寺（金閣寺）", "慈照寺（銀閣寺）"]
        for q in ["京都の穴場のお寺", "京都であまり知られていないお寺", "京都で人が少ないお寺", "京都で有名じゃないお寺", "京都で有名な所以外のお寺", "京都で定番以外のお寺"] {
            let found = try names(q)
            XCTAssertGreaterThanOrEqual(found.count, 5, q)
            XCTAssertTrue(famous.isDisjoint(with: found), "\(q): \(found)")
        }
        // 続きの質問でも、前の地名と見たいものを引き継ぐ
        let next = try names("穴場は？", past: [.init(question: "京都のお寺", spotIds: [])])
        XCTAssertGreaterThanOrEqual(next.count, 5)
        XCTAssertTrue(famous.isDisjoint(with: next), "\(next)")
        XCTAssertFalse(try names("穴場を教えて").isEmpty)
        // AI への材料: 知られ具合で選んだことと、混み具合は分からないこと
        let about = AskBrief.now("京都の穴場のお寺", spots: try rows(), here: nil).about ?? ""
        XCTAssertTrue(about.contains("よく知られた所を避けて選んだ"), about)
        XCTAssertTrue(about.contains("混み具合は、このアプリの情報に無く分からない"), about)
    }

    /// 時間や混み具合の質問を、穴場を探す質問と読まない。後から「有名な所は？」と聞けば、そちら
    func testWhatIsNotAboutLesserKnownSpots() throws {
        let all = try rows()
        func reads(_ q: String, past: [AskConditions.Past] = []) -> Bool { AskBrief.now(q, past: past, spots: all, here: nil).conditions.lesserKnown }
        for q in ["清水寺は空いてる？", "清水寺が混まない時間は？", "京都の紅葉で人が少ない時間は？", "京都の穴場以外", "京都で有名なお寺", "京都の静かなお寺"] {
            XCTAssertFalse(reads(q), q)
        }
        for q in ["空いているお寺", "混んでないところ", "人の少ないお寺", "知る人ぞ知るお寺", "マイナーなお寺"] { XCTAssertTrue(reads(q), q) }
        XCTAssertFalse(reads("有名な所は？", past: [.init(question: "京都の穴場のお寺", spotIds: [])]))
        XCTAssertTrue(reads("バルセロナなら？", past: [.init(question: "京都の穴場のお寺", spotIds: [])]))
    }

    /// 現在地の近くは、知られ具合より近さを先に
    func testNearbyStaysInOrderOfDistance() throws {
        let brief = AskBrief.now("近くの観光スポット", spots: try rows(), here: kanazawa)
        let km = brief.picks.compactMap(\.distanceKm)
        XCTAssertGreaterThanOrEqual(km.count, 5)
        XCTAssertEqual(km, km.sorted())
        let hidden = try names("近くの穴場", here: kanazawa)
        XCTAssertNotEqual(hidden.first, "金沢城公園")
        XCTAssertLessThan(hidden.firstIndex(of: "主計町茶屋街") ?? 99, hidden.firstIndex(of: "金沢城公園") ?? 98, "\(hidden)")
    }

    // MARK: - 索引の欄

    /// 欄の無い古い索引、壊れた値でも行は読める。詳細を重ねても索引の値を残す
    func testFameIsReadLeniently() throws {
        func read(_ extra: String) throws -> OfficialSpot {
            try JSONDecoder.api.decode(OfficialSpot.self, from: Data(#"{"spotId":"sp_a","slug":"a","name":"A","stage":"published"\#(extra)}"#.utf8))
        }
        XCTAssertNil(try read("").fame)
        XCTAssertNil(try read(#","fame":null"#).fame)
        XCTAssertEqual(try read(#","fame":7"#).fame?.value, 7)
        XCTAssertEqual(try read(#","fame":99"#).fame?.value, 9)
        XCTAssertEqual(try read(#","fame":-3"#).fame?.value, 0)
        XCTAssertEqual(try read(#","fame":"9""#).fame?.value, 0)
        XCTAssertEqual(try read(#","fame":7"#).merged(with: read("")).fame?.value, 7)
    }
}
