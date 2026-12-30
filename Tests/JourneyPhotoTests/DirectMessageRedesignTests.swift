import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// DM の作り直し（2026-11-11・札 #541・owner 承認の案C「黒塗りに真鍮の縁」）と、承認後の URL のリンク・写真を送る口の試験。
///
/// 画面を持たない層（`DMLinks`・`DMMessage`・`DMPhotoQuote`・`DMText`・`DMService`・`DMPhotoSend`）は値で、
/// 画面の色・寸法は UI テストと画面写真が見る（Linux では SwiftUI を描けない）
final class DirectMessageRedesignTests: XCTestCase {

    private static let me = "11111111-1111-4111-8111-111111111111"
    private static let peer = "22222222-2222-4222-8222-222222222222"
    private static let conv = "\(me)_\(peer)"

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

    private func decode<T: Decodable>(_ json: String, as type: T.Type) throws -> T {
        try JSONDecoder.api.decode(T.self, from: Data(json.utf8))
    }

    private func links(_ text: String) -> [String] {
        DMLinks.find(in: text).map { String(text[$0.range]) }
    }

    // MARK: - URL のリンク

    func testFindsLinksAndTrimsTrailingPunctuation() {
        XCTAssertEqual(links("見て https://example.com/a?b=1。"), ["https://example.com/a?b=1"])
        XCTAssertEqual(links("www.example.org/x、ここ"), ["www.example.org/x"])
        XCTAssertEqual(links("地図は journey-photo.com/spots にあります"), ["journey-photo.com/spots"])
        XCTAssertEqual(links("(https://a.jp)"), ["https://a.jp"])
        // 日本語が続いてもリンクに含めない
        XCTAssertEqual(links("https://a.jp/xです"), ["https://a.jp/x"])
        XCTAssertEqual(links("1つ目 a.com と 2つ目 https://b.net"), ["a.com", "https://b.net"])
        // スキームの無いものは https で開く
        XCTAssertEqual(DMLinks.find(in: "example.com").first?.url.absoluteString, "https://example.com")
        XCTAssertEqual(DMLinks.find(in: "http://example.com").first?.url.absoluteString, "http://example.com")
    }

    func testDoesNotLinkNonWebThings() {
        XCTAssertEqual(links("写真きれいですね。3.5mm の話・v1.2 です"), [])
        XCTAssertEqual(links("javascript:alert(1)"), [])
        XCTAssertEqual(links("mail me@example.com"), [], "メールアドレスのドメインをリンクにしている")
        XCTAssertEqual(links("tel:0312345678"), [])
        XCTAssertFalse(DMLinks.isOpenable(URL(string: "file:///etc/passwd")!))
        XCTAssertFalse(DMLinks.isOpenable(URL(string: "javascript:alert(1)")!))
        XCTAssertTrue(DMLinks.isOpenable(URL(string: "https://a.jp")!))
    }

    /// 名前・合言葉の付いた URL（見えている字と行き先が違う）はリンクにしない。中の字だけ別のリンクにもしない
    func testDoesNotLinkURLsWithUserInfo() throws {
        XCTAssertEqual(links("ログインはここ https://apple.com@evil.com/login です"), [])
        XCTAssertEqual(links("www.apple.com@evil.com"), [])
        XCTAssertEqual(links("http://user:pass@example.com/x"), [])
        XCTAssertFalse(DMLinks.isOpenable(try XCTUnwrap(URL(string: "https://apple.com@evil.com/login"))))
        // 前後のふつうのリンクは残る
        XCTAssertEqual(links("a.jp と https://apple.com@evil.com と https://b.jp"), ["a.jp", "https://b.jp"])
    }

    @MainActor
    func testBubbleTextKeepsCharactersAndLinksOnlyTheURL() async {
        let text = "地図はここ https://example.com/x です"
        let linked = DMBubble.linked(text)
        XCTAssertEqual(String(linked.characters), text, "字の並びが変わっている")
        let linkedRuns = linked.runs.filter { $0.link != nil }
        XCTAssertEqual(linkedRuns.count, 1)
        XCTAssertEqual(linkedRuns.first?.link?.absoluteString, "https://example.com/x")
        XCTAssertEqual(DMBubble.linked("リンクなし").runs.filter { $0.link != nil }.count, 0)
    }

    // MARK: - 写真の通の読み取り（`dm.ts` の `shapeMessage`）

    func testDecodesPhotoMessage() throws {
        let conv = try decode("""
        {"id":"\(Self.conv)","state":"inbox","canSend":true,"t":"2026-11-11T00:00:00.000Z","items":[
          {"id":"a","from":"\(Self.me)","mine":true,"text":"写真を送りました","t":"2026-11-11T00:00:00.000Z",
           "photoId":"p1","photoOnly":true,
           "photo":{"id":"p1","state":"live","src":"https://cdn/p_t.webp","title":"弘前城の桜","location":"青森県弘前市","ownerId":"o"}},
          {"id":"b","from":"\(Self.peer)","mine":false,"text":"この場所です","t":"2026-11-11T00:00:01.000Z",
           "photoId":"p2","photo":{"id":"p2","state":"gone"}},
          {"id":"c","from":"\(Self.peer)","mine":false,"text":"ふつうの文","t":"2026-11-11T00:00:02.000Z","photoOnly":true}
        ]}
        """, as: DMConversation.self)
        let photoOnly = conv.items[0]
        XCTAssertTrue(photoOnly.hasPhoto)
        XCTAssertNil(photoOnly.bubbleText, "写真だけの通に「写真を送りました」の吹き出しを出している")
        XCTAssertEqual(photoOnly.photo, DMPhotoQuote(id: "p1", state: "live", src: "https://cdn/p_t.webp",
                                                     title: "弘前城の桜", location: "青森県弘前市", ownerId: "o"))
        XCTAssertTrue(photoOnly.photo?.isLive == true)
        let withText = conv.items[1]
        XCTAssertEqual(withText.bubbleText, "この場所です")
        XCTAssertEqual(withText.photo?.isLive, false)
        // 写真の無い通で photoOnly だけ来ても文を消さない
        XCTAssertEqual(conv.items[2].bubbleText, "ふつうの文")
        XCTAssertFalse(conv.items[2].hasPhoto)
    }

    func testBrokenPhotoQuoteKeepsTheMessage() throws {
        let m = try decode("""
        {"id":"a","from":"x","mine":false,"text":"写真を送りました","t":"2026-11-11T00:00:00.000Z","photoId":"p1","photoOnly":true,"photo":{"state":3}}
        """, as: DMMessage.self)
        XCTAssertNil(m.photo)
        XCTAssertTrue(m.hasPhoto)
        XCTAssertEqual(DMPhotoQuote(id: "p", state: "live", src: "").isLive, false, "絵の無い live を見られる扱いにしている")
    }

    // MARK: - 写真を送る口

    func testSendCarriesPhotoIdOnlyWhenGiven() async throws {
        StubProtocol.respond(status: 200, body: """
        {"success":true,"conversationId":"\(Self.conv)","state":"inbox",
         "message":{"id":"k-12345678","from":"\(Self.me)","mine":true,"text":"写真を送りました","t":"2026-11-11T00:00:00.000Z","photoId":"p1","photoOnly":true}}
        """)
        let result = try await service().send(Self.conv, text: "", clientId: "k-12345678", photoId: "p1")
        XCTAssertEqual(result.message.photoId, "p1")
        let body = try XCTUnwrap(StubProtocol.lastBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])
        XCTAssertEqual(json, ["text": "", "id": "k-12345678", "photoId": "p1"])
    }

    func testPhotoSendBuildsTheConversationId() async throws {
        StubProtocol.respond(status: 200, body: """
        {"success":true,"conversationId":"\(Self.conv)","state":"inbox",
         "message":{"id":"k-12345678","from":"\(Self.me)","mine":true,"text":"写真を送りました","t":"2026-11-11T00:00:00.000Z"}}
        """)
        try await DMPhotoSend.send(service: service(), me: Self.peer, peerId: Self.me, photoId: "p1", text: "  見て  ",
                                   clientId: "k-12345678")
        XCTAssertEqual(StubProtocol.lastRequest?.url?.path, "/dm/\(Self.conv)/messages")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(StubProtocol.lastBody)) as? [String: String])
        XCTAssertEqual(json["text"], "見て")
        // 自分あて・ログインなしは要求を出さない
        StubProtocol.reset()
        do {
            try await DMPhotoSend.send(service: service(), me: nil, peerId: Self.me, photoId: "p1")
            XCTFail("ログインなしで送った")
        } catch {
            XCTAssertEqual(error as? DMPhotoSend.Failure, .invalid)
        }
        XCTAssertEqual(StubProtocol.requestCount, 0)
    }

    /// 🔴 送れなかった1通の押し直しは同じ鍵（答えだけ落ちた回に二重に届けない）。送れたら忘れ、
    /// 相手・写真・文が違えば別の鍵
    func testPhotoSendKeysAreReusedUntilSent() {
        var made = 0
        let make: () -> String = { made += 1; return "k\(made)" }
        var keys = SendKeys()
        let first = keys.key(for: .direct(itemId: "p1", peerId: "a"), make: make)
        XCTAssertEqual(keys.key(for: .direct(itemId: "p1", peerId: "a"), make: make), first, "押し直しで鍵が替わった")
        XCTAssertNotEqual(keys.key(for: .direct(itemId: "p1", peerId: "b"), make: make), first)
        XCTAssertNotEqual(keys.key(for: .direct(itemId: "p2", peerId: "a"), make: make), first)
        let written = keys.key(for: .direct(itemId: "p1", peerId: "a"), text: "見て", make: make)
        XCTAssertNotEqual(written, first, "文を直したのに同じ1通として送る（サーバーが入れない）")
        XCTAssertEqual(keys.key(for: .direct(itemId: "p1", peerId: "a"), text: " 見て ", make: make), written, "送る文は前後の空白を落とす")
        keys.sent(.direct(itemId: "p1", peerId: "a"))
        XCTAssertNotEqual(keys.key(for: .direct(itemId: "p1", peerId: "a"), make: make), first, "送れたのに鍵を使い回す（次の1通が届かない）")
        XCTAssertEqual(keys.key(for: .direct(itemId: "p1", peerId: "a"), text: "見て", make: make), written)
    }

    /// 写真の札の見せ方: 分からない（札が無い）は言い切らない・見る人がブロックした持ち主の写真は出さない
    func testPhotoCardStates() {
        func m(_ photo: DMPhotoQuote?, has: Bool = true) -> DMMessage {
            DMMessage(id: "a", from: "x", mine: false, text: "写真を送りました", t: "2026-11-11T00:00:00.000Z",
                      photoId: has ? "p1" : nil, photoOnly: has, photo: photo)
        }
        let live = DMPhotoQuote(id: "p1", state: "live", src: "https://cdn/p.jpg", ownerId: "owner")
        XCTAssertEqual(DMPhotoCardState.of(m(nil, has: false), blocked: []), .none)
        XCTAssertEqual(DMPhotoCardState.of(m(nil), blocked: []), .unknown, "札の無い写真を「表示できません」と言い切っている")
        XCTAssertEqual(DMPhotoCardState.of(m(live), blocked: []), .live(live))
        XCTAssertEqual(DMPhotoCardState.of(m(live), blocked: ["owner"]), .gone, "ブロックした人の写真を出している")
        XCTAssertEqual(DMPhotoCardState.of(m(DMPhotoQuote(id: "p1", state: "gone")), blocked: []), .gone)
        XCTAssertEqual(DMPhotoCardState.of(m(DMPhotoQuote(id: "p1", state: "live", src: "")), blocked: []), .gone)
        XCTAssertEqual(DMPhotoCardState.of(m(DMPhotoQuote(id: "p1", state: "later")), blocked: []), .unknown)
    }

    /// 写真だけの通の抜粋（サーバーは日本語だけ）を端末の言葉で出す
    func testPhotoOnlyExcerptFollowsTheLanguage() {
        func row(_ excerpt: String, mine: Bool?) -> DMThread {
            DMThread(id: "c", peerId: "p", name: "A", t: "2026-11-11T00:00:00.000Z", excerpt: excerpt, unread: 0,
                     state: .inbox, lastMine: mine)
        }
        XCTAssertEqual(DMText.excerpt(row(DMText.serverPhotoText, mine: false), language: "en"), "Sent you a photo")
        XCTAssertEqual(DMText.excerpt(row(DMText.serverPhotoText, mine: true), language: "en"), "You: Sent a photo")
        XCTAssertEqual(DMText.excerpt(row(DMText.serverPhotoText, mine: true), language: "ja"), "あなた: 写真を送りました")
        XCTAssertEqual(DMText.excerpt(row("こんにちは", mine: false), language: "en"), "こんにちは")
        XCTAssertEqual(DMText.photoOnlyText(mine: false, language: "ja"), "写真が届きました")
    }

    func testPhotoRefusalWords() {
        XCTAssertEqual(DMText.refusal(status: 400, code: "requestPhoto", fallback: "x", language: "ja"),
                       "承認されるまでは、相手の写真のほかは送れません",
                       "サーバーの `dm.ts` の `PHOTO_REFUSED` と同じ文にそろえる（札 #883）")
        XCTAssertEqual(DMText.refusal(status: 404, code: "photoNotFound", fallback: "x", language: "ja"), "この写真は送れません")
        XCTAssertTrue(DMText.returnsToField(code: "requestPhoto"))
        XCTAssertTrue(DMText.returnsToField(code: "photoNotFound"))
    }

    // MARK: - 吹き出しのかたまり

    func testBubblesJoinWithinFiveMinutesFromTheSamePerson() throws {
        let site = try XCTUnwrap(URL(string: "https://journey-photo.com"))
        func m(_ id: String, mine: Bool, _ t: String, story: Bool = false, photo: Bool = false, photoOnly: Bool = false) -> DMMessage {
            DMMessage(id: id, from: mine ? "me" : "you", mine: mine, text: "x", t: t,
                      storyId: story ? "s" : nil, photoId: photo ? "p" : nil, photoOnly: photoOnly)
        }
        let a = m("a", mine: true, "2026-11-11T10:00:00.000Z")
        let b = m("b", mine: true, "2026-11-11T10:02:00.000Z")
        let c = m("c", mine: false, "2026-11-11T10:03:00.000Z")
        let d = m("d", mine: true, "2026-11-11T10:20:00.000Z")
        XCTAssertFalse(DMText.joinsPrevious(current: a, previous: nil, siteBase: site))
        XCTAssertTrue(DMText.joinsPrevious(current: b, previous: a, siteBase: site))
        XCTAssertFalse(DMText.joinsPrevious(current: c, previous: b, siteBase: site), "相手の吹き出しとつないでいる")
        XCTAssertFalse(DMText.joinsPrevious(current: d, previous: b, siteBase: site), "5分を越えた吹き出しをつないでいる")
        // 札（ストーリー・写真）のある通は、つながず前と離す。写真だけの通（吹き出しが無い）にもつながない
        XCTAssertFalse(DMText.joinsPrevious(current: m("e", mine: true, "2026-11-11T10:02:30.000Z", story: true), previous: b, siteBase: site))
        XCTAssertFalse(DMText.joinsPrevious(current: m("f", mine: true, "2026-11-11T10:02:30.000Z", photo: true), previous: b, siteBase: site))
        XCTAssertFalse(DMText.joinsPrevious(current: b, previous: m("g", mine: true, "2026-11-11T10:01:00.000Z", photo: true, photoOnly: true), siteBase: site))
    }

    func testSpokenLabels() {
        XCTAssertEqual(DMText.photoSpoken(title: "桜", location: "弘前", mine: true), "あなたが送った写真、桜、撮影地 弘前")
        XCTAssertEqual(DMText.photoSpoken(title: nil, location: nil, mine: false), "届いた写真")
        XCTAssertEqual(DMText.storyCardSpoken(owner: "A", mine: true, state: .ended), "Aさんのストーリーへの返信、ストーリーは終了しました")
        // ほかの読み上げと同じ「押すと」（2026-11-30・「タップで」から）
        XCTAssertEqual(DMText.storyCardSpoken(owner: "A", mine: false, state: .live(storyId: "s", image: nil, isVideo: false)),
                       L("あなたのストーリーへの返信、押すとストーリーを見られます", "Reply to your story, tap to view the story"))
        XCTAssertEqual(DMText.storyEnded, L("ストーリーは終了しました", "This story has ended"))
    }

    /// 会話の写真は、写真の所だけを押せる（空いた所は押せない）。送った側と下の端に寄せる
    func testPhotoHitAreaIsThePhoto() {
        let slot = CGRect(x: 0, y: 0, width: 220, height: 275)
        XCTAssertEqual(DMPhotoHitShape.hitRect(photo: CGSize(width: 220, height: 147), trailing: false, in: slot),
                       CGRect(x: 0, y: 128, width: 220, height: 147), "横長の写真の上の空きが押せる")
        XCTAssertEqual(DMPhotoHitShape.hitRect(photo: CGSize(width: 155, height: 275), trailing: true, in: slot),
                       CGRect(x: 65, y: 0, width: 155, height: 275), "自分が送った縦長は右に寄る")
        XCTAssertEqual(DMPhotoHitShape.hitRect(photo: CGSize(width: 220, height: 30), trailing: false, in: slot).height, 44)
        XCTAssertEqual(DMPhotoHitShape.hitRect(photo: nil, trailing: true, in: slot), slot, "読めるまでは枠ぜんぶ")
    }

    // MARK: - 寸法（案C）

    func testLookValues() {
        XCTAssertEqual(DMLook.rowAvatar, 52)
        XCTAssertEqual(DMLook.headerAvatar, 32)
        XCTAssertEqual(DMLook.storyThumbWidth, 104)
        XCTAssertEqual(DMLook.storyThumbHeight, 138)
        XCTAssertEqual(DMLook.photoWidth, 220)
        XCTAssertEqual(DMLook.photoHeight / DMLook.photoWidth, 1.25, accuracy: 0.001, "写真の枠が 4:5 でない")
        // 観光スポットの札の写真の場所は、いちばん多い 3 対 2 の写真が切れずにちょうど収まる（前は 130 で上下を切った）
        XCTAssertEqual(DMSpotCard.photoHeight, DMSpotCard.width * 2 / 3, accuracy: 0.001)
        XCTAssertEqual(DMLook.bubbleBorder, 1)
        // 最大幅は会話の幅の 78%（固定の 304 をやめた）
        XCTAssertEqual(DMLook.bubbleMaxWidth(container: 375), 375 * 0.78, accuracy: 0.001)
        XCTAssertEqual(DMLook.bubbleMaxWidth(container: 320), 320 * 0.78, accuracy: 0.001)
        XCTAssertEqual(DMLook.bubbleMaxWidth(container: 0), 390 * 0.78, accuracy: 0.001)
        for size in [DMLook.sendSize, DMLook.fieldHeight] { XCTAssertGreaterThanOrEqual(size, WebTheme.minTapTarget) }
    }
}
