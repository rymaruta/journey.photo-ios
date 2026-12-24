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
        let quiet = try rows().filter { ($0.fame?.value ?? 0) < AskSearch.wellKnown }
        let about = AskBrief.now("京都の穴場のお寺", spots: quiet, here: nil).about ?? ""
        XCTAssertTrue(about.contains("選んだ所に、よく知られた所は入っていない"), about)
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

    /// 穴場の言い方。1字の「日」「月」「時」で始まる見たいものを、時の質問と読まない
    func testWaysToAskForLesserKnownSpots() throws {
        let all = try rows()
        func read(_ q: String) -> AskConditions { AskBrief.now(q, spots: all, here: nil).conditions }
        let asks = ["穴場の日本庭園", "穴場の日帰り温泉", "人が少ない日本庭園", "あまり知られていない日本庭園", "穴場の日の出スポット", "有名じゃない月見スポット", "マイナーな月の名所",
                    "京都で有名どころ以外", "京都の有名どころ以外のお寺", "京都の有名な観光スポット以外", "京都で有名どころじゃない所", "京都の有名なお寺以外", "有名な所を避けて京都",
                    "混雑していない京都の寺", "混雑を避けて京都の桜", "人混みを避けたい 京都", "人混みが苦手 京都の寺", "京都のマイナースポット", "京都の無名のお寺", "京都の隠れた紅葉の名所",
                    "京都の隠れスポット", "観光客があまり行かない寺", "人が多くない寺", "地元の人しか知らない京都", "ガイドブックに載っていない京都", "観光地化されていない京都の寺", "混みにくいお寺",
                    "人が集まらない寺", "京都のお寺 人が少ない"]
        for q in asks {
            let c = read(q)
            XCTAssertTrue(c.lesserKnown, q)
            XCTAssertFalse(c.topics.contains { $0.id == "famous" }, q)
            XCTAssertEqual(c.keywords.filter { $0 != "日帰" }, [], q)
        }
        XCTAssertEqual(read("京都の隠れた紅葉の名所").subjects.map(\.id), ["koyo"])
        XCTAssertEqual(read("京都の有名なお寺以外").subjects.map(\.id), ["temple"])
        XCTAssertEqual(read("京都の有名なお寺以外").notTopics, [])
        for q in ["穴場の時期は？", "京都の紅葉で人が少ない日は？", "人が少ない月は？", "混雑を避けるなら何時？", "混雑を避けて行ける時間は？", "京都のお寺は人が少ない？", "清水寺は混雑していない？", "マイナーな時期",
                  "人が少ない早朝に清水寺に行きたい", "お寺以外の有名な所 京都"] {
            XCTAssertFalse(read(q).lesserKnown, q)
        }
        XCTAssertFalse(read("京都の有名な金閣寺以外").topics.contains { $0.id == "famous" })
    }

    /// 台帳の順の早い所は、`fame` が無くても低くても、よく知られた所と見込む（あべのハルカス、道頓堀）
    func testLesserKnownDoesNotTrustAMissingFame() throws {
        let made = (0..<60).map { i in
            let extra = i == 0 ? #","aliases":["ハルカス"],"summary":"大阪を代表する観光名所です。""# : i == 1 ? #","fame":1,"aliases":["グリコ"]"# : i == 55 ? "" : i >= 50 ? #","fame":2"# : #","fame":6"#
            return #"{"spotId":"sp_\#(i)","slug":"\#(i)","name":"\#(i)番","stage":"published","region":{"prefecture":"大阪府"},"category":"建築"\#(extra)}"#
        }
        let all = try JSONDecoder.api.decode([OfficialSpot].self, from: Data("[\(made.joined(separator: ","))]".utf8))
        let ids = AskBrief.now("大阪の穴場", spots: all, here: nil).picks.map(\.spot.spotId)
        XCTAssertGreaterThanOrEqual(ids.count, 5)
        XCTAssertTrue(ids.allSatisfy { Int($0.dropFirst(3)) ?? 0 >= 50 }, "\(ids)")
    }

    /// AI への材料に、事実でない「避けて選んだ」を書かない
    func testWhatIsSaidAboutLesserKnownPicks() throws {
        func about(_ q: String, _ spots: [OfficialSpot], past: [AskConditions.Past] = []) -> String { AskBrief.now(q, past: past, spots: spots, here: nil).about ?? "" }
        let all = try rows()
        var old = all
        for i in old.indices { old[i].fame = nil }
        XCTAssertTrue(about("京都の穴場", old).contains("選んだ所がどれくらい知られているかは分からない"))
        let famous = all.filter { ["清水寺", "平等院鳳凰堂"].contains($0.name) }
        XCTAssertTrue(about("京都の穴場のお寺", famous).contains("選んだのはどれもよく知られた所"))
        let mixed = all.filter { ["清水寺", "大仙院"].contains($0.name) }
        XCTAssertTrue(about("京都の穴場のお寺", mixed).contains("清水寺は、よく知られた所"))
        XCTAssertFalse(about("人が少ない早朝に清水寺に行きたい", all).contains("よく知られた所"))
    }

    /// 穴場の希望は、短い替え方にだけ残す。残した回は画面の1行に出す
    func testLesserKnownDoesNotStickToNewQuestions() throws {
        let all = try rows()
        func brief(_ q: String, after past: String) -> AskBrief { AskBrief.now(q, past: [.init(question: past, spotIds: [])], spots: all, here: nil) }
        for q in ["パリの観光スポット", "パリのおすすめは？", "パリのおすすめの観光スポットを教えて"] {
            let b = brief(q, after: "京都の穴場")
            XCTAssertFalse(b.conditions.lesserKnown, q)
            XCTAssertTrue(b.picks.contains { $0.spot.name == "エッフェル塔" }, q)
        }
        XCTAssertFalse(brief("パリは？", after: "人が少ない早朝に清水寺に行きたい").conditions.lesserKnown)
        for q in ["金沢は？", "金沢なら？", "お寺は？"] {
            let b = brief(q, after: "京都の穴場")
            XCTAssertTrue(b.conditions.lesserKnown, q)
            XCTAssertTrue(b.userNote?.contains("あまり知られていない所を先に選びました") ?? false, q)
        }
        let more = brief("ほかには？", after: "京都の穴場")
        XCTAssertTrue(more.conditions.lesserKnown)
        XCTAssertNil(more.userNote)
    }

    /// 名前の字だけで当たる、よく知られた所（「海峡」の「峡」、「空中庭園」）と、新しい街を、話題の所の先に出さない
    func testFamousSpotsThatOnlyShareAWord() throws {
        let made = [("明石海峡大橋", "橋", 9), ("猊鼻渓", "渓谷", 3), ("梅田スカイビル 空中庭園展望台", "展望台", 6), ("縮景園", "庭園", 5),
                    ("渋谷スクランブル交差点", "街", 6), ("横浜みなとみらい", "町並み", 5), ("馬籠宿", "町並み", 3)].enumerated().map { i, s in
            #"{"spotId":"sp_\#(i)","slug":"\#(i)","name":"\#(s.0)","stage":"published","region":{"prefecture":"東京都"},"category":"\#(s.1)","fame":\#(s.2)}"#
        }
        let all = try JSONDecoder.api.decode([OfficialSpot].self, from: Data("[\(made.joined(separator: ","))]".utf8))
        func names(_ q: String) -> [String] { AskBrief.now(q, spots: all, here: nil).picks.map(\.spot.name) }
        XCTAssertEqual(names("渓谷"), ["猊鼻渓"])
        XCTAssertEqual(names("庭園"), ["縮景園"])
        for q in ["古い町並み", "城下町", "宿場町", "レトロな街並み"] { XCTAssertEqual(names(q), ["馬籠宿"], q) }
        XCTAssertEqual(names("街並み").count, 3)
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
