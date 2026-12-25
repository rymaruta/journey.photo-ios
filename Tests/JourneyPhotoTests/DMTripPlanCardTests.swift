import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 会話の旅行プランの札（2026-12-25・札 #877・`DMTripPlanQuote`・`DMTripPlanCardState`）。
///
/// サーバーとの約束（`POST /dm/{id}/messages` の `tripPlanId`・`GET /dm/{id}` の `items[].tripPlan`）を値で守る:
/// 欠けた欄・知らない値でも1通は落とさず、`gone` か札なしに倒す。札なしのときは今までの文字の1通のまま出す。
/// 画面を持たない層だけを見る（画面写真は ScreenshotTests の `-JPPreviewDMTripCards`）
final class DMTripPlanCardTests: XCTestCase {

    private static let conv = "11111111-1111-4111-8111-111111111111_22222222-2222-4222-8222-222222222222"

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

    private func service() -> DMService {
        DMService(api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                 tokenProvider: StubTokenProvider(token: "t"), session: session,
                                 retryPause: { _ in }))
    }

    /// 会話の1通を、サーバーの形の JSON から読む（`tripPlan` の欄だけ差し替える）
    private func message(plan: String?, text: String = "旅行プラン「冬の金沢」を共有しました") throws -> DMMessage {
        var fields = ["\"id\":\"m1\"", "\"from\":\"u1\"", "\"mine\":false", "\"text\":\"\(text)\"",
                      "\"t\":\"2026-12-25T00:00:00.000Z\"", "\"tripPlanId\":\"plan-1\""]
        if let plan { fields.append("\"tripPlan\":\(plan)") }
        return try JSONDecoder.api.decode(DMMessage.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    // MARK: - 読む

    /// 見られる札: 題・期間・か所の数を読む
    func testLiveQuoteIsRead() throws {
        let m = try message(plan: #"{"id":"plan-1","state":"live","title":"冬の金沢","start":"2026-12-24","end":"2026-12-26","places":5}"#)
        let expected = DMTripPlanQuote(id: "plan-1", state: "live", title: "冬の金沢", start: "2026-12-24", end: "2026-12-26", places: 5)
        XCTAssertEqual(m.tripPlan, expected)
        XCTAssertEqual(DMTripPlanCardState.of(m), .live(expected))
        XCTAssertNil(m.bubbleText, "札を出す通に、古いアプリ向けの文も吹き出しで出している")
        XCTAssertTrue(m.showsTripPlanCard)
    }

    /// 見られなくなった札
    func testGoneQuoteIsRead() throws {
        let m = try message(plan: #"{"id":"plan-1","state":"gone"}"#)
        XCTAssertEqual(DMTripPlanCardState.of(m), .gone)
        XCTAssertNil(m.bubbleText)
    }

    /// 期間なし・か所 0 でも札になる（日付と数は欄ごとに欠けてよい）
    func testLiveWithoutDatesAndWithZeroPlaces() throws {
        let m = try message(plan: #"{"id":"plan-1","state":"live","title":"まだ空のプラン","places":0}"#)
        guard case .live(let quote) = DMTripPlanCardState.of(m) else { return XCTFail("日付の無い札が出ない") }
        XCTAssertNil(quote.start)
        XCTAssertNil(quote.end)
        XCTAssertEqual(quote.places, 0)
        XCTAssertEqual(DMTripPlanText.periodLine(quote), L("日付はまだありません", "No dates yet"), "日付が無いのに期間を作っている")
        XCTAssertEqual(DMTripPlanText.placesLine(quote), L("場所はまだありません", "No places yet"), "0か所と言っている")
    }

    /// 🔴 欠けた欄・知らない値で、1通は落とさず、札なしか `gone` に倒す
    func testBrokenQuotesNeverDropTheMessage() throws {
        let none: [String?] = [
            nil,                                                           // 古いサーバー（欄が無い）
            #"null"#,                                                      // 欄はあるが空
            #""plan""#,                                                    // 形が違う（文字）
            #"{"state":"live","title":"id が無い"}"#,                       // id が無い
            #"{"id":"plan-1","state":"live"}"#,                            // 題が無い live
            #"{"id":"plan-1","state":"live","title":"   "}"#,              // 題が空白だけ
            #"{"id":"plan-1","state":"later","title":"新しい状態"}"#,        // 知らない state
            #"{"id":"plan-1"}"#,                                           // state が無い
        ]
        for json in none {
            let m = try message(plan: json)
            XCTAssertEqual(DMTripPlanCardState.of(m), .none, "札なしに倒れていない: \(json ?? "欄なし")")
            XCTAssertEqual(m.bubbleText, "旅行プラン「冬の金沢」を共有しました", "札が無いのに文字の1通が消えた: \(json ?? "欄なし")")
        }
        // 欄ごとに読む: places が文字でも、題と日付は読める。負の数は 0
        let m = try message(plan: #"{"id":"plan-1","state":"live","title":"題","start":"2026-12-24","end":7,"places":"5"}"#)
        guard case .live(let quote) = DMTripPlanCardState.of(m) else { return XCTFail("1つの欄が壊れただけで札が消えた") }
        XCTAssertEqual(quote.start, "2026-12-24")
        XCTAssertNil(quote.end)
        XCTAssertNil(quote.places, "読めない数を 0 か所と言い切っている")
        XCTAssertNil(DMTripPlanText.placesLine(quote), "数が来ないのに「0か所」の行を出している")
        let negative = try message(plan: #"{"id":"p","state":"live","title":"題","places":-3}"#)
        XCTAssertEqual(negative.tripPlan?.places, 0)
    }

    /// 札を出す通は、送信の取り消しで文を入力欄に戻さない（文字の通ではない）
    func testUnsendDoesNotReturnTheCardText() throws {
        let card = try message(plan: #"{"id":"plan-1","state":"live","title":"題"}"#)
        let mine = DMMessage(id: card.id, from: "me", mine: true, text: card.text, t: card.t, tripPlan: card.tripPlan)
        XCTAssertNil(DMUnsend.returnedText(mine), "プランの札の文を入力欄に戻している")
        let plain = DMMessage(id: "m2", from: "me", mine: true, text: "こんにちは", t: card.t)
        XCTAssertEqual(DMUnsend.returnedText(plain), "こんにちは")
    }

    // MARK: - 言葉

    /// 札の言葉は端末で組む（題・日付・か所の数だけ。プランの中身は出さない）
    func testSpokenCarriesOnlyTitleDatesAndCount() {
        let quote = DMTripPlanQuote(id: "plan-1", state: "live", title: "冬の金沢", start: "2026-12-24", end: "2026-12-26", places: 5)
        let spoken = DMTripPlanText.spoken(quote, mine: false)
        XCTAssertTrue(spoken.contains("冬の金沢"))
        XCTAssertTrue(spoken.contains(TripPlanText.placeCount(5)))
        XCTAssertNotEqual(spoken, DMTripPlanText.spoken(quote, mine: true), "自分の札と相手の札が同じ読み上げ")
        XCTAssertEqual(DMTripPlanText.placesLine(quote), TripPlanText.placeCount(5))
    }

    /// 開けなかった1行: 読めなかったら「もう一度」、読めたのに無ければ見られなくなった
    func testOpenFailureSeparatesNetworkFromGone() {
        XCTAssertEqual(DMTripPlanText.openFailure(listFailed: false), DMTripPlanText.goneText)
        XCTAssertNotEqual(DMTripPlanText.openFailure(listFailed: true), DMTripPlanText.goneText,
                          "通信の失敗を「見られなくなりました」と言い切っている")
    }

    // MARK: - 送る

    /// 送った直後の札は、プランの題・期間・か所の数だけ
    func testPlanQuoteKeepsOnlyTitleDatesAndCount() {
        let plan = TripPlan(planId: "plan-1", title: "", startDate: "2026-12-24", endDate: "2026-12-26",
                            days: [TripDay(items: [])])
        let quote = DMAttach.planQuote(plan)
        XCTAssertEqual(quote.id, "plan-1")
        XCTAssertEqual(quote.state, "live")
        XCTAssertEqual(quote.title, DMAttach.planTitle(plan), "無題のプランの札に題が無い")
        XCTAssertEqual(quote.start, "2026-12-24")
        XCTAssertEqual(quote.end, "2026-12-26")
        XCTAssertEqual(quote.places, 0)
        XCTAssertTrue(quote.isLive)
    }

    /// 札つきの1通: 送り直しも同じ鍵・同じプラン（端末の箱に書いて読み戻す試験は `DMOutboxStoreTests`）
    func testPlanSurvivesRetry() throws {
        var log = DMThreadLog()
        let quote = DMTripPlanQuote(id: "plan-1", state: "live", title: "冬の金沢", places: 3)
        XCTAssertTrue(log.begin(text: "旅行プラン「冬の金沢」を共有しました", clientId: "k-1", attached: true, plan: quote))
        XCTAssertEqual(log.outgoing.first?.plan, quote, "送った直後にプランの札が無い")
        log.fail("k-1", reason: "圏外です")
        let again = log.retryItem("k-1")
        XCTAssertEqual(again?.plan?.id, "plan-1", "送り直しでプランを落としている")
        XCTAssertEqual(again?.clientId, "k-1", "送り直しで鍵が変わった")

        log.succeed("k-1", with: DMMessage(id: "k-1", from: "me", mine: true, text: "x", t: "2026-12-25T00:00:00Z", tripPlan: quote))
        XCTAssertTrue(log.outgoing.isEmpty)
        XCTAssertEqual(log.messages.first?.tripPlan, quote)
    }

    /// 🔴 サーバーとの約束: `tripPlanId` と、古いアプリ向けの `text` を一緒に送る。プランでない1通には `tripPlanId` を載せない
    func testSendPostsTripPlanIdWithTheLegacyText() async throws {
        let reply = #"{"conversationId":"\#(Self.conv)","state":"inbox","message":{"id":"k-1","from":"me","mine":true,"text":"文","t":"2026-12-25T00:00:00.000Z","tripPlanId":"plan-1","tripPlan":{"id":"plan-1","state":"live","title":"冬の金沢","places":3}}}"#
        StubProtocol.respond(status: 200, body: reply)
        let sent = try await service().send(Self.conv, text: "旅行プラン「冬の金沢」を共有しました", clientId: "k-1", tripPlanId: "plan-1")
        XCTAssertEqual(StubProtocol.requests.last, "POST /dm/\(Self.conv)/messages")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(StubProtocol.lastBody)) as? [String: String])
        XCTAssertEqual(json["tripPlanId"], "plan-1")
        XCTAssertEqual(json["text"], "旅行プラン「冬の金沢」を共有しました", "古いアプリ向けの文を送っていない")
        XCTAssertEqual(json["id"], "k-1")
        XCTAssertNil(json["photoId"])
        XCTAssertEqual(DMTripPlanCardState.of(sent.message), .live(DMTripPlanQuote(id: "plan-1", state: "live", title: "冬の金沢", places: 3)))

        StubProtocol.respond(status: 200, body: reply)
        _ = try await service().send(Self.conv, text: "こんにちは", clientId: "k-2")
        json = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(StubProtocol.lastBody)) as? [String: String])
        XCTAssertNil(json["tripPlanId"], "プランでない1通に tripPlanId を載せている")
    }

    /// 送った応答に札が付いたらそれを使い、付かなければ送った直後の札を残す（読み直しまで札のまま）
    func testSentResponseKeepsTheLocalCardOnlyWhenServerHasNone() throws {
        let local = DMTripPlanQuote(id: "plan-1", state: "live", title: "冬の金沢", places: 3)
        let bare = try message(plan: nil)
        XCTAssertEqual(DMTripPlanCardState.of(bare.keepingSentPlan(local)), .live(local))
        XCTAssertEqual(DMTripPlanCardState.of(bare.keepingSentPlan(nil)), .none, "プランでない1通に札を付けている")
        let server = try message(plan: #"{"id":"plan-1","state":"live","title":"サーバーの題","places":9}"#)
        XCTAssertEqual(server.keepingSentPlan(local).tripPlan?.title, "サーバーの題", "サーバーの札を端末の札で上書きしている")
    }

    /// 🔴 サーバーの断り（`requestTripPlan`・404 `tripPlanNotFound`）は、会話が消えた扱いにせず、欄の上の一言で言う（押し直しても通らない）
    func testTripPlanRefusalsAreAttachedRefusals() {
        XCTAssertEqual(DMSendRules.refusal(status: 400, code: "requestTripPlan", draftPhoto: false, attached: true), .attached)
        XCTAssertEqual(DMSendRules.refusal(status: 404, code: "tripPlanNotFound", draftPhoto: false, attached: true), .attached,
                       "送れないプランを「会話が見られない」と扱っている")
        XCTAssertEqual(DMSendRules.refusal(status: 404, code: "notFound", draftPhoto: false, attached: true), .unavailable)
        XCTAssertNotEqual(DMText.refusal(status: 400, code: "requestTripPlan", fallback: "x"), "x")
        XCTAssertNotEqual(DMText.refusal(status: 404, code: "tripPlanNotFound", fallback: "x"), "x")
    }
}
