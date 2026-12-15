import XCTest
@testable import JourneyPhoto

/// 答えのもと（`AskFacts`・2026-12-15・デザインの板 頁24 案3「根拠つきで答える AI」）
final class AskFactsTests: XCTestCase {

    /// 2026-12-15 12:00（日本）
    private let now = ISO8601DateFormatter().date(from: "2026-12-15T03:00:00Z")!
    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    private func spot(_ slug: String, name: String, lat: Double = 36.56, lng: Double = 136.66,
                      country: String? = nil, timeZone: String? = nil,
                      seasons: [String] = []) throws -> OfficialSpot {
        var fields = ["\"spotId\":\"sp_\(slug)\"", "\"slug\":\"\(slug)\"", "\"name\":\"\(name)\"", "\"stage\":\"published\"",
                      "\"coords\":{\"lat\":\(lat),\"lng\":\(lng)}"]
        fields.append(country.map { "\"region\":{\"prefecture\":null,\"city\":null,\"country\":\"\($0)\"}" }
                      ?? "\"region\":{\"prefecture\":\"石川県\",\"city\":\"金沢市\"}")
        if let timeZone { fields.append("\"timeZone\":\"\(timeZone)\"") }
        if !seasons.isEmpty {
            fields.append("\"seasonalGuide\":[" + seasons.map { "{\"season\":\"\($0)\",\"text\":\"\($0)の案内\"}" }
                .joined(separator: ",") + "]")
        }
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    private func photo(_ id: String, spotId: String?, date: String? = nil, exif: String? = nil) throws -> Photo {
        var row: [String: Any] = ["id": id, "src": "https://x/\(id).jpg", "tags": [String]()]
        if let spotId { row["spotId"] = spotId }
        if let date { row["date"] = date }
        if let exif { row["exif"] = ["dateTimeOriginal": exif] }
        let data = try JSONSerialization.data(withJSONObject: row)
        return try JSONDecoder.api.decode(Photo.self, from: data)
    }

    private func snowPhotos() throws -> [Photo] {
        [
            try photo("a", spotId: "sp_kenroku", exif: "2025:01:28 07:10:00"),
            try photo("b", spotId: "sp_kenroku", exif: "2024:01:30 07:40:00"),
            try photo("c", spotId: "sp_kenroku", date: "2023-01-20"),
            try photo("d", spotId: "sp_kenroku", date: "2025-02-03"),
            // ほかの所の写真は数えない
            try photo("e", spotId: "sp_other", date: "2025-08-01"),
            try photo("f", spotId: nil, date: "2025-08-02"),
        ]
    }

    // MARK: - 聞いていること

    func testReadsWhetherTheQuestionAsksWhenOrWhatTime() {
        let when = AskFacts.asks("雪の兼六園を撮りたい。いつ行くのがいい？")
        XCTAssertTrue(when.season)
        XCTAssertTrue(when.light)
        let time = AskFacts.asks("兼六園は何時に行くといい？")
        XCTAssertFalse(time.season)
        XCTAssertTrue(time.light)
        XCTAssertTrue(AskFacts.asks("兼六園の見頃は？").season)
        // 「観光」の「光」では当てない
        XCTAssertFalse(AskFacts.asks("石川の観光スポットを教えて").any)
        XCTAssertFalse(AskFacts.asks("兼六園ってどんな所？").any)
    }

    func testPicksTheLongestSpotNameInTheQuestion() throws {
        let short = try spot("en", name: "兼六")
        let long = try spot("kenroku", name: "兼六園")
        let one = try spot("x", name: "園")
        XCTAssertEqual(AskFacts.named(in: "兼六園はいつがいい？", spots: [short, one, long])?.spotId, "sp_kenroku")
        XCTAssertNil(AskFacts.named(in: "園はいつ？", spots: [one]), "1文字の名前では当てない")
        // 名前が無ければ、答えに出す所が1つのときだけ
        XCTAssertEqual(AskFacts.spot(for: "いつがいい？", picks: [long], spots: [])?.spotId, "sp_kenroku")
        XCTAssertNil(AskFacts.spot(for: "いつがいい？", picks: [long, short], spots: []))
    }

    // MARK: - 行

    func testWhenUsesPhotoMonthsAndTheBestMonthsLight() throws {
        let kenroku = try spot("kenroku", name: "兼六園")
        let facts = AskFacts.make(question: "兼六園はいつ行くのがいい？", spot: kenroku, photos: try snowPhotos(),
                                  month: nil, now: now, deviceZone: tokyo)
        XCTAssertEqual(facts.map(\.kind), [.season, .light])
        XCTAssertEqual(facts[0].label, "時期")
        // 撮った時刻（EXIF はその場の時刻）が多い時間帯も添える
        XCTAssertEqual(facts[0].text, "1月 3枚。いちばん多い月です。朝7時台によく撮られています")
        XCTAssertEqual(facts[0].source, "みんなの写真 4枚から")
        // いちばん多い1月の、来年の15日（今日は12月）
        XCTAssertEqual(facts[1].label, "光")
        XCTAssertNotNil(facts[1].text.range(of: #"^1月15日の日の出 [67]:\d\d、日の入り 1[67]:\d\d$"#, options: .regularExpression),
                        facts[1].text)
        XCTAssertEqual(facts[1].source, "この iPhone で計算")
    }

    func testAskedMonthIsUsedAndTheBusiestMonthIsNamed() throws {
        let kenroku = try spot("kenroku", name: "兼六園")
        let facts = AskFacts.make(question: "2月の兼六園はいつ行くといい？", spot: kenroku, photos: try snowPhotos(),
                                  month: 2, now: now, deviceZone: tokyo)
        XCTAssertEqual(facts[0].text, "2月 1枚。いちばん多いのは1月です")
        XCTAssertTrue(facts[1].text.hasPrefix("2月15日の日の出 "), facts[1].text)
    }

    func testWhatTimeGivesTodaysLightOnly() throws {
        let kenroku = try spot("kenroku", name: "兼六園")
        let facts = AskFacts.make(question: "兼六園は何時がいい？", spot: kenroku, photos: try snowPhotos(),
                                  month: nil, now: now, deviceZone: tokyo)
        XCTAssertEqual(facts.map(\.kind), [.light])
        XCTAssertTrue(facts[0].text.hasPrefix("今日（12月15日）の日の出 "), facts[0].text)
        XCTAssertFalse(facts[0].text.contains("現地の時刻"))
    }

    func testFallsBackToTheSpotSeasonsWhenPhotosAreFew() throws {
        let spot = try spot("kenroku", name: "兼六園", seasons: ["winter", "autumn"])
        let facts = AskFacts.make(question: "兼六園の見頃はいつ？", spot: spot, photos: [], month: nil, now: now, deviceZone: tokyo)
        XCTAssertEqual(facts.first?.kind, .seasonGuide)
        XCTAssertEqual(facts.first?.text, "おすすめの季節 秋、冬")
        XCTAssertEqual(facts.first?.source, "観光スポットの情報")
        // 月が分からないので、光は今日
        XCTAssertTrue(facts.last?.text.hasPrefix("今日（12月15日）") ?? false)
    }

    func testForeignSpotSaysLocalTime() throws {
        let paris = try spot("paris", name: "エッフェル塔", lat: 48.86, lng: 2.29, country: "フランス")
        let facts = AskFacts.make(question: "エッフェル塔は何時がいい？", spot: paris, photos: [], month: nil, now: now, deviceZone: tokyo)
        XCTAssertTrue(facts.first?.text.hasSuffix("（現地の時刻）") ?? false, facts.first?.text ?? "")
    }

    func testNothingWithoutTimingWordsOrCoords() throws {
        let kenroku = try spot("kenroku", name: "兼六園")
        XCTAssertTrue(AskFacts.make(question: "兼六園ってどんな所？", spot: kenroku, photos: try snowPhotos(),
                                    month: nil, now: now, deviceZone: tokyo).isEmpty)
        let library = AskLibrary(spots: [kenroku], photos: [])
        XCTAssertNil(AskFacts.sheet(question: "兼六園ってどんな所？", picks: [], library: library, now: now))
        let sheet = try XCTUnwrap(AskFacts.sheet(question: "兼六園は何時がいい？", picks: [], library: library, now: now))
        XCTAssertEqual(sheet.spotId, "sp_kenroku")
        XCTAssertEqual(sheet.spotName, "兼六園")
    }

    func testFactTextUsesNoMiddleDot() throws {
        let kenroku = try spot("kenroku", name: "兼六園", seasons: ["winter"])
        for q in ["兼六園はいつがいい？", "兼六園は何時？", "1月の兼六園の見頃は？"] {
            for fact in AskFacts.make(question: q, spot: kenroku, photos: try snowPhotos(), month: 1, now: now, deviceZone: tokyo) {
                for text in [fact.label, fact.text, fact.source, AskFactsBox.sourceLine(fact)] {
                    XCTAssertFalse(text.contains("・") || text.contains("·"), text)
                }
            }
        }
    }

    // MARK: - 控えと端末の AI

    func testOldSavedAnswersStillDecodeAndNewOnesKeepFacts() throws {
        // 前の版の控え（facts の欄が無い）
        var raw = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(AskAnswer(engine: .table))) as? [String: Any])
        raw["facts"] = nil
        let old = try JSONDecoder().decode(AskAnswer.self, from: JSONSerialization.data(withJSONObject: raw))
        XCTAssertNil(old.facts)
        var answer = AskAnswer(engine: .device)
        answer.facts = AskFactSheet(spotId: "sp_kenroku", spotName: "兼六園",
                                    rows: [AskFact(kind: .light, label: "光", text: "今日（12月15日）の日の出 6:52、日の入り 16:40",
                                                   source: "この iPhone で計算")])
        let back = try JSONDecoder().decode(AskAnswer.self, from: JSONEncoder().encode(answer))
        XCTAssertEqual(back.facts, answer.facts)
    }

    func testDevicePromptCarriesFactsAsData() {
        let sheet = AskFactSheet(spotId: "sp_kenroku", spotName: "兼六園",
                                 rows: [AskFact(kind: .season, label: "時期", text: "1月 3枚。いちばん多い月です",
                                                source: "みんなの写真 4枚から")])
        let prompt = AskDevice.prompt("兼六園はいつがいい？", history: [], facts: sheet)
        XCTAssertTrue(prompt.contains("答えのもと: " + AskGuard.dataOpen))
        XCTAssertTrue(prompt.contains("時期: 1月 3枚。いちばん多い月です（みんなの写真 4枚から）"))
        XCTAssertFalse(AskDevice.prompt("兼六園はいつがいい？", history: []).contains("答えのもと"))
        XCTAssertTrue(AskDevice.instructions(today: "2026年12月15日").contains("「答えのもと」があるときは"))
    }
}
