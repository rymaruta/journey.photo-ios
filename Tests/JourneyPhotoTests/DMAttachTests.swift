import XCTest
@testable import JourneyPhoto

/// 会話の「＋」（2026-12-11・札 #875 の 1・`DMAttach`）。送れる物を選り分ける決まりと、送っている1通の控えを動きで確かめる
final class DMAttachTests: XCTestCase {

    private let site = URL(string: "https://journey-photo.com")!

    private func photo(_ id: String, title: String = "", location: String? = nil, published: Bool? = nil,
                       audience: String? = nil) throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://example.test/\(id).jpg\"",
                      "\"thumbSrc\":\"https://example.test/\(id)-thumb.jpg\""]
        if !title.isEmpty { fields.append("\"title\":\"\(title)\"") }
        if let location { fields.append("\"location\":\"\(location)\"") }
        if let published { fields.append("\"published\":\(published)") }
        if let audience { fields.append("\"audience\":\"\(audience)\"") }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    // MARK: ＋ を押せるか

    /// 承認前（自分が始めた・まだ会話が無い）と送れない会話では押せない。受け取ったリクエストと承認済みは押せる
    func testPlusIsLockedBeforeAcceptance() {
        XCTAssertTrue(DMAttach.canAttach(canSend: true, isNew: false, remaining: nil), "承認済みの会話で押せない")
        XCTAssertFalse(DMAttach.canAttach(canSend: true, isNew: false, remaining: 2), "承認前（残り2通）で押せる")
        XCTAssertFalse(DMAttach.canAttach(canSend: true, isNew: true, remaining: nil), "まだ会話が無いのに押せる")
        XCTAssertFalse(DMAttach.canAttach(canSend: false, isNew: false, remaining: nil), "送れない会話で押せる")
    }

    // MARK: 自分の写真

    /// 並べるのは全体に公開した写真だけ（下書きと、公開を絞った写真は相手が開けない）。並びはそのまま
    func testOnlyPublicPhotosAreOffered() throws {
        let photos = [try photo("p1"), try photo("draft", published: false), try photo("p2"),
                      try photo("friends", audience: "followers")]
        XCTAssertEqual(DMAttach.photos(photos).map(\.id), ["p1", "p2"])
    }

    /// 送った直後の札は、その写真の縮小版と題と撮影地。サーバーが入れていた「無題」は題にしない
    func testPhotoQuoteShowsThePickedPhoto() throws {
        let quote = DMAttach.photoQuote(try photo("p1", title: "千本鳥居の朝", location: "京都府京都市"), me: "me")
        XCTAssertEqual(quote.id, "p1")
        XCTAssertTrue(quote.isLive)
        XCTAssertEqual(quote.src, "https://example.test/p1-thumb.jpg")
        XCTAssertEqual(quote.title, "千本鳥居の朝")
        XCTAssertEqual(quote.location, "京都府京都市")
        XCTAssertEqual(quote.ownerId, "me")
        let untitled = DMAttach.photoQuote(try photo("p2", title: "無題"), me: "me")
        XCTAssertNil(untitled.title, "「無題」を題として出している")
        XCTAssertNil(untitled.location)
    }

    // MARK: 行きたい場所

    /// 送れるのは公開の観光スポットだけ。撮影地の鍵・下書き・索引に無い鍵は出さない。送る文は頁のリンク
    func testOnlyPublishedSpotsAreOffered() throws {
        let index = try AskSamples.ledger()
        let keys: Set<String> = [SavedSpotKey.official("kenrokuen"), SavedSpotKey.official("draft"),
                                 SavedSpotKey.official("not-in-index"), "kyoto"]
        let spots = DMAttach.spots(keys: keys, index: index, siteBase: site)
        XCTAssertEqual(spots.map(\.slug), ["kenrokuen"])
        XCTAssertEqual(spots.first?.name, "兼六園")
        XCTAssertEqual(spots.first?.pageURL.absoluteString, "https://journey-photo.com/spots/kenrokuen")
        // 送った文は会話で観光スポットの札になる（`DMSpotShare.slug`）
        let text = DMSpotShare.message(pageURL: try XCTUnwrap(spots.first?.pageURL))
        XCTAssertEqual(DMSpotShare.slug(in: text, siteBase: site), "kenrokuen")
    }

    // MARK: 旅行プラン

    /// 送れるのは自分が作ったプランだけ（人のプランの共有はサーバーが断る）
    func testOnlyOwnPlansAreOffered() {
        let mine = TripPlan(planId: "a", title: "秋の京都")
        let sharedByMe = TripPlan(planId: "b", title: "金沢", share: TripShare(ownerId: "me", memberIds: ["me", "x"], rev: 1))
        let joined = TripPlan(planId: "c", title: "人のプラン", share: TripShare(ownerId: "x", memberIds: ["x", "me"], rev: 1))
        XCTAssertEqual(DMAttach.plans([mine, sharedByMe, joined], me: "me").map(\.planId), ["a", "b"])
        XCTAssertEqual(DMAttach.plans([mine], me: nil), [], "ログインしていないのに出している")
    }

    /// プランを送った知らせの1通は題を言う（無題は「無題のプラン」）
    func testPlanMessageNamesThePlan() {
        XCTAssertTrue(DMAttach.planMessage(TripPlan(planId: "a", title: "秋の京都")).contains("秋の京都"))
        XCTAssertTrue(DMAttach.planMessage(TripPlan(planId: "a", title: "")).contains(DMAttach.planTitle(TripPlan(planId: "a", title: ""))))
        XCTAssertFalse(DMAttach.planTitle(TripPlan(planId: "a", title: "")).isEmpty)
    }

    // MARK: 送っている1通の控え

    /// 「＋」の写真は、送った直後から札で出し、送れなかったら同じ鍵・同じ写真で送り直せる。答えが来たら控えから外れる
    func testAttachedPhotoKeepsItsQuoteUntilSent() throws {
        var log = DMThreadLog()
        let quote = DMAttach.photoQuote(try photo("p1", title: "千本鳥居の朝"), me: "me")
        XCTAssertTrue(log.begin(text: "", clientId: "k-1", attached: true, photo: quote))
        XCTAssertEqual(log.outgoing.first?.photo, quote, "送った直後に写真の札が無い")
        XCTAssertTrue(log.outgoing.first?.attached == true)
        XCTAssertTrue(log.isSending)

        log.fail("k-1", reason: "送れませんでした")
        let again = log.retryItem("k-1")
        XCTAssertEqual(again?.photo?.id, "p1", "送り直しで写真を落としている")
        XCTAssertEqual(again?.clientId, "k-1", "送り直しで鍵が変わった")
        XCTAssertNil(log.retryItem("k-1"), "送っている最中にもう一度送れる")

        log.succeed("k-1", with: DMMessage(id: "k-1", from: "me", mine: true, text: "", t: "2026-12-11T00:00:00Z",
                                           photoId: "p1", photoOnly: true, photo: quote))
        XCTAssertTrue(log.outgoing.isEmpty)
        XCTAssertEqual(log.messages.map(\.photoId), ["p1"])
    }

    /// 打った文は「＋」の1通ではない（断られたら欄に戻す今までの動きのまま）
    func testTypedTextIsNotAttached() {
        var log = DMThreadLog()
        XCTAssertTrue(log.begin(text: "こんにちは", clientId: "k-2"))
        XCTAssertFalse(log.outgoing.first?.attached ?? true)
        XCTAssertNil(log.outgoing.first?.photo)
        log.fail("k-2", reason: "x")
        XCTAssertEqual(log.retry("k-2"), "こんにちは")
    }
}
