import XCTest
@testable import JourneyPhoto

/// 観光スポットの「行く前に」（`SpotBody.visit`）。
/// 🔴 **出典のそろわない事実は出さない**。壊れた1行で、ほかの行や本文を消さない
final class SpotVisitTests: XCTestCase {

    private func body(visit: String) throws -> SpotBody {
        let json = """
        {"slug":"kenrokuen","description":"庭園","officialWebsiteUrl":"https://www.garden.example/",
         "check":{"kind":"human","verifiedAt":"2026-09-25"},"visit":\(visit)}
        """
        return try JSONDecoder.api.decode(SpotBody.self, from: Data(json.utf8))
    }

    private func row(_ text: String, url: String = "https://garden.example/info", title: String = "利用案内",
                     day: String = "2026-11-11", extra: String = "") -> String {
        #"{"text":"\#(text)","url":"\#(url)","title":"\#(title)","readAt":"\#(day)"\#(extra)}"#
    }

    /// 時間、料金、行き方、駐車場、撮影、見頃の順に並ぶ（配られる鍵の順には寄らない）
    func testGroupsComeInReadingOrder() throws {
        let visit = try XCTUnwrap(body(visit: """
        {"bestSeasons":[\(row("観桜期は例年3月下旬", extra: #","subject":"桜""#))],
         "photoRules":{"drone":\(row("ドローンは禁止", extra: #","status":"prohibited""#)),"notes":[\(row("本殿の中は撮れない"))]},
         "parking":\(row("近くにある", extra: #","available":true"#)),
         "access":[\(row("駅から歩いて5分", extra: #","mode":"train""#)),\(row("ICから20分", extra: #","mode":"car""#))],
         "fees":[\(row("大人320円"))],"hours":[\(row("7:00〜18:00", extra: #","opens":"07:00","closes":"18:00""#))]}
        """).visit)
        XCTAssertEqual(visit.groups.map(\.kind), [.hours, .fees, .access, .parking, .photo, .season])
        XCTAssertEqual(visit.groups[2].facts.map(\.text), ["駅から歩いて5分", "ICから20分"])
        XCTAssertEqual(visit.groups[4].facts.map(\.text), ["ドローンは禁止", "本殿の中は撮れない"])
    }

    /// 文だけで何の話か分からない行には、道具や見頃の名前を頭に付ける。分かる行には付けない
    func testNamesTheSubjectOnlyWhenTheTextDoesNot() throws {
        let visit = try XCTUnwrap(body(visit: """
        {"photoRules":{"selfieStick":\(row("伸ばす長さは1mまで")),"tripod":\(row("三脚は使ってよい"))},
         "bestSeasons":[\(row("3月上旬〜4月中旬", extra: #","subject":"桜""#)),\(row("桜は4月", extra: #","subject":"チューリップ・桜""#))]}
        """).visit)
        XCTAssertEqual(visit.groups.map { $0.facts.map(\.text) },
                       [["三脚は使ってよい", "自撮り棒: 伸ばす長さは1mまで"], ["桜: 3月上旬〜4月中旬", "桜は4月"]])
    }

    /// 出典の欠けた行、http の行、日付の読めない行、壊れた行だけを落とす
    func testDropsRowsWithoutASource() throws {
        let visit = try XCTUnwrap(body(visit: """
        {"hours":[{"text":"出典なし"},7,\(row("平文", url: "http://garden.example/")),\(row("題なし", title: " ")),
                  \(row("日付なし", day: "先月")),\(row(" ")),\(row("9:00〜17:00"))],"fees":"こわれた"}
        """).visit)
        XCTAssertEqual(visit.groups.map { $0.facts.map(\.text) }, [["9:00〜17:00"]])
    }

    /// 1行も残らなければ節ごと出さない。形が違っても本文は読める
    func testNothingUsableMeansNoSection() throws {
        for visit in ["{}", "null", "[]", #""x""#, #"{"hours":[{"text":"出典なし"}]}"#] {
            let decoded = try body(visit: visit)
            XCTAssertNil(decoded.visit, visit)
            XCTAssertEqual(decoded.description, "庭園", visit)
        }
    }

    /// 出典の頁は1回ずつ。確かめた日は、いちばん古い日を言う
    func testSourcesAreUniqueAndTheOldestDayIsShown() throws {
        let visit = try XCTUnwrap(body(visit: """
        {"hours":[\(row("a", day: "2026-12-01")),\(row("b"))],"access":[\(row("c", url: "https://garden.example/access", title: "アクセス"))]}
        """).visit)
        XCTAssertEqual(visit.sources.map(\.title), ["利用案内", "アクセス"])
        let note = try XCTUnwrap(SpotVisitText.checkedNote(visit))
        XCTAssertTrue(note.contains(L("2026年11月11日", "November 11, 2026")), note)
        XCTAssertFalse(note.contains("・"))
    }

    /// 「公式サイト」のリンクは、同じサイトの頁が並ぶときだけ省く（www の有無は同じとみなす）
    func testOfficialSiteLinkStaysWhenTheSourceIsAnotherSite() throws {
        let own = try body(visit: #"{"hours":[\#(row("a"))]}"#)
        let site = try XCTUnwrap(own.officialWebsite)
        XCTAssertEqual(own.visit?.links(to: site), true)
        let tourism = try body(visit: #"{"hours":[\#(row("a", url: "https://tourism.example/spot"))]}"#)
        XCTAssertEqual(tourism.visit?.links(to: site), false)
    }

    /// 手元で配られる本文をまとめて読ませるとき用: `SPOT_VISIT_FILE` に Web の `content/spot-visit-facts.json` を渡すと、
    /// 1行も落とさず読めることを数で確かめる（ふだんは飛ばす）
    func testReadsEveryRowOfTheLedgerWhenGiven() throws {
        guard let path = ProcessInfo.processInfo.environment["SPOT_VISIT_FILE"] else {
            throw XCTSkip("SPOT_VISIT_FILE が無い")
        }
        struct Ledger: Decodable { let spots: [String: SpotVisit] }
        let ledger = try JSONDecoder().decode(Ledger.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        print("SPOT_VISIT spots=\(ledger.spots.count) rows=\(ledger.spots.values.flatMap(\.groups).flatMap(\.facts).count) empty=\(ledger.spots.filter { $0.value.groups.isEmpty }.map(\.key))")
        XCTAssertTrue(ledger.spots.values.allSatisfy { !$0.groups.isEmpty })
    }
}
