import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 旅行プランの会話の1通の通報とブロック（2026-11-14・札 #597・審査ガイドライン 1.2）。
///
/// 見張ること:
///  - 文の通の長押しは「コピー」が先頭（自分の通にも・DM の吹き出しと同じ）
///  - 「通報」「ブロック」は**ほかの仲間の文の通にだけ**、コピーの後ろに出る（自分の通・「日程に足しました」の札には出ない）
///  - 退会した人の通はコピーと通報だけ（ブロックの相手にならない・DM の「…」と同じ）
///  - 通報は `POST /trip-share/{planId}/report` に `{messageId, reason, note}` で送る（DM の口 `/dm/{id}/report` ではない）
///  - 理由は DM の会話の通報と同じ選び方（なりすましは「その他」＋補足の頭の印）
final class TripChatReportTests: XCTestCase {

    private static let planId = "11111111-2222-4333-8444-555555555555"
    private static let messageId = "aaaaaaaa-0000-4000-8000-000000000001"

    private var session: URLSession!

    override func setUp() {
        super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        StubProtocol.reset()
    }

    override func tearDown() {
        StubProtocol.reset()
        super.tearDown()
    }

    private func service() -> TripShareService {
        TripShareService(api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                        tokenProvider: StubTokenProvider(token: "t"), session: session,
                                        retryPause: { _ in }))
    }

    private func message(mine: Bool = false, text: String? = "朝のひがし茶屋街", event: Bool = false) -> TripChatMessage {
        TripChatMessage(id: Self.messageId, from: mine ? "me" : "friend", mine: mine, t: "2026-11-10T09:00:00Z",
                        text: event ? nil : text,
                        event: event ? .init(type: "added", item: .spot(spotId: "sp_1", note: nil), day: 0) : nil)
    }

    // MARK: - 会話の並び

    /// 旅行プランの会話の並び（2026-12-29・グループの会話と同じ `GroupRows`）: 日の区切り、名前と顔、時刻。
    /// 続けて送った通は名前と時刻を省き、場所を足した札と日付の替わり目で続きを切る。時刻の読めない通には何も出さない
    func testChatRowsFollowTheGroupChat() throws {
        func text(_ id: String, _ from: String, _ t: String) -> TripChatMessage {
            TripChatMessage(id: id, from: from, mine: from == "me", t: t, text: "こんにちは", event: nil)
        }
        let messages = [
            text("a", "ao", "2026-11-10T03:00:00Z"), text("b", "ao", "2026-11-10T03:01:00Z"),
            TripChatMessage(id: "c", from: "ao", mine: false, t: "2026-11-10T03:02:00Z", text: nil,
                            event: .init(type: "added", item: .spot(spotId: "sp_1", note: nil), day: 0)),
            text("d", "ao", "2026-11-10T03:03:00Z"), text("e", "me", "2026-11-11T03:00:00Z"), text("f", "yuki", ""),
        ]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let rows = GroupRows.build(messages.map(\.asDM), siteBase: URL(string: "https://example.test")!, calendar: calendar)
        XCTAssertEqual(rows.map(\.id), messages.map(\.id))
        XCTAssertEqual(rows.map(\.startsDay), [true, false, false, false, true, false])
        XCTAssertEqual(rows.map(\.showsSender), [true, false, false, true, false, true])
        XCTAssertEqual(rows.map(\.joinsPrevious), [false, true, false, false, false, false])
        XCTAssertNil(rows[0].time, "続きの途中に時刻が出ている")
        XCTAssertNotNil(rows[1].time)
        XCTAssertNil(rows[2].time, "場所を足した札に時刻が出ている")
        XCTAssertNil(rows[5].time, "時刻の読めない通に時刻が出ている")
    }

    // MARK: - メニューに出る条件

    func testOthersTextMessageOffersCopyThenReportAndBlock() {
        XCTAssertEqual(TripShareText.messageActions(message(), authorDeleted: false), [.copy, .report, .block])
    }

    /// 自分の通はコピーだけ（通報・ブロックは出さない）
    func testOwnMessageOffersCopyOnly() {
        XCTAssertEqual(TripShareText.messageActions(message(mine: true), authorDeleted: false), [.copy])
    }

    func testAddedEventOffersNothing() {
        XCTAssertEqual(TripShareText.messageActions(message(event: true), authorDeleted: false), [])
    }

    func testDeletedAuthorOffersCopyAndReportOnly() {
        XCTAssertEqual(TripShareText.messageActions(message(), authorDeleted: true), [.copy, .report])
    }

    func testBlankTextOffersNothing() {
        XCTAssertEqual(TripShareText.messageActions(message(text: "  \n"), authorDeleted: false), [])
    }

    // MARK: - 送り先の形

    func testReportPostsToTripShareRoute() async throws {
        StubProtocol.respond(status: 200, body: #"{"success":true}"#)
        try await service().report(planId: Self.planId, messageId: Self.messageId,
                                   reason: DMReportReason.impersonation.serverReason,
                                   note: DMReportReason.impersonation.note(adding: " 名前を変えている "))
        XCTAssertEqual(StubProtocol.requests.last, "POST /trip-share/\(Self.planId)/report")
        let body = try XCTUnwrap(StubProtocol.lastBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["messageId"] as? String, Self.messageId)
        XCTAssertEqual(json["reason"] as? String, "other")
        XCTAssertEqual(json["note"] as? String, "なりすまし：名前を変えている")
    }

    /// 補足が空なら送らない（サーバーは欠けた補足を「無し」と読む）
    func testReportOmitsEmptyNote() async throws {
        StubProtocol.respond(status: 200, body: #"{"success":true}"#)
        try await service().report(planId: Self.planId, messageId: Self.messageId, reason: .harassment, note: "  ")
        let body = try XCTUnwrap(StubProtocol.lastBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["reason"] as? String, "harassment")
        XCTAssertNil(json["note"] as? String)
    }

    /// パスに入れられない id は要求を出さない
    func testRejectsUnsafeIds() async {
        for (plan, msg) in [("../user/account", Self.messageId), (Self.planId, "a/b")] {
            do {
                try await service().report(planId: plan, messageId: msg, reason: .spam, note: nil)
                XCTFail("危ない id で要求を出した: \(plan) \(msg)")
            } catch {
                XCTAssertEqual(error as? APIError, .invalidIdentifier)
            }
        }
        XCTAssertEqual(StubProtocol.requestCount, 0)
    }
}
