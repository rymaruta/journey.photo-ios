import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 「文字を書く」と「ひとことを書く」を1つにまとめた（2026-12-22 owner「同じ機能だとおもうまとめて」）。
/// ひとことにだけ在った働きを、まとめた側に残す: 投稿として残したときの題と読み上げ（`photoText`）、全部の写真に入れる
final class StoryPhotoTextTests: XCTestCase {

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

    // MARK: - 文に繋ぐ

    /// 自由な文字だけを、置いた順に1本へ。撮影地・曲・時刻・タグ・スタンプは文ではない
    func testPhotoTextJoinsOnlyFreeText() {
        XCTAssertEqual(StoryTextEditing.photoText([
            TextOverlay(text: "雲海の朝"), TextOverlay(text: "🌸", kind: .stamp), TextOverlay(text: "高屋神社", kind: .place),
            TextOverlay(text: "曲名", kind: .song), TextOverlay(text: "旅", kind: .hashtag), TextOverlay(text: " また\n来る "),
        ]), "雲海の朝 また 来る")
        XCTAssertNil(StoryTextEditing.photoText([]))
        XCTAssertNil(StoryTextEditing.photoText([TextOverlay(text: " \n "), TextOverlay(text: "高屋神社", kind: .place)]))
    }

    func testPhotoTextStopsAtServerLimit() throws {
        let many = (0..<TextOverlay.maxCount).map { _ in TextOverlay(text: String(repeating: "あ", count: 200)) }
        let text = try XCTUnwrap(StoryTextEditing.photoText(many))
        XCTAssertLessThanOrEqual(PostLimits.length(text), PostLimits.storyCaption)
    }

    // MARK: - すべてに入れる

    func testAllShotsIsOfferedOnlyForNewTextOnSeveralPhotos() {
        XCTAssertTrue(StoryTextEditing.offersAllShots(shotCount: 3, isNew: true, kind: .text))
        XCTAssertFalse(StoryTextEditing.offersAllShots(shotCount: 1, isNew: true, kind: .text))
        XCTAssertFalse(StoryTextEditing.offersAllShots(shotCount: 3, isNew: false, kind: .text), "直すたびに増える")
        XCTAssertFalse(StoryTextEditing.offersAllShots(shotCount: 3, isNew: true, kind: .place))
        XCTAssertFalse(StoryTextEditing.offersAllShots(shotCount: 3, isNew: true, kind: nil))
    }

    /// 写しは別の札で、見た目は同じ。横長の写真でも画面で同じ大きさに見える
    func testCopyKeepsTheLookAndTheSizeOnScreen() {
        var original = TextOverlay(text: "雲海の朝", x: 0.4, y: 0.35, size: 0.1, style: .banner, face: .mincho, rotation: 0.2)
        original.align = .leading
        let same = StoryTextEditing.copy(original, fromShortSide: 500, toShortSide: 500)
        XCTAssertNotEqual(same.id, original.id, "同じ札を2枚に置くと、片方を動かすと両方の印がぶつかる")
        XCTAssertEqual(same.text, original.text)
        XCTAssertEqual(same.x, original.x)
        XCTAssertEqual(same.y, original.y)
        XCTAssertEqual(same.style, original.style)
        XCTAssertEqual(same.face, original.face)
        XCTAssertEqual(same.ink, original.ink)
        XCTAssertEqual(same.align, original.align)
        XCTAssertEqual(same.rotation, original.rotation)
        XCTAssertEqual(same.size, 0.1, accuracy: 1e-9)
        let wide = StoryTextEditing.copy(original, fromShortSide: 500, toShortSide: 800)
        XCTAssertEqual(wide.size * 800, original.size * 500, accuracy: 1e-9)
        XCTAssertEqual(StoryTextEditing.copy(original, fromShortSide: 0, toShortSide: 800).size, 0.1, accuracy: 1e-9)
    }

    // MARK: - 送る・読む

    private func service() -> StoryService {
        StoryService(api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                    tokenProvider: StubTokenProvider(token: "t"), session: session))
    }

    private let media = StoryService.UploadedMedia(
        key: "uploads/me/abc.jpg", publicUrl: "https://bucket.example/uploads/me/abc.jpg", uploadedAt: Date())

    private func sentBody() throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(StubProtocol.lastBody)) as? [String: Any])
    }

    /// 🔴 焼き込んだ文は `photoText` で送り、`caption` に入れない（見る画面が下の欄にも描いて2度出る）
    func testPhotoTextIsSentApartFromTheCaption() async throws {
        StubProtocol.respond(status: 201, body: #"{"success":true}"#)
        _ = try await service().createRecord(media, audience: .followers, caption: "", location: nil, coords: nil, photoText: "雲海の朝")
        var body = try sentBody()
        XCTAssertEqual(body["photoText"] as? String, "雲海の朝")
        XCTAssertNil(body["caption"])

        StubProtocol.respond(status: 201, body: #"{"success":true}"#)
        _ = try await service().createRecord(media, audience: .followers, caption: "夕凪の港で", location: nil, coords: nil)
        body = try sentBody()
        XCTAssertNil(body["photoText"])
        XCTAssertEqual(body["caption"] as? String, "夕凪の港で", "前の版の下書きのひとことを送っていない")
    }

    func testStoryReadsPhotoTextAndSurvivesABrokenOne() throws {
        func story(_ extra: String) throws -> Story {
            try JSONDecoder.api.decode(Story.self, from: Data(("{\"id\":\"s1\",\"src\":\"https://cdn.example/a.jpg\"" + extra + "}").utf8))
        }
        XCTAssertEqual(try story(#","photoText":"雲海の朝""#).photoText, "雲海の朝")
        XCTAssertNil(try story("").photoText)
        XCTAssertNil(try story(#","photoText":{"a":1}"#).photoText, "形の崩れた値で一覧ごと落ちる")
        XCTAssertNil(try story(#","photoText":"雲海の朝""#).caption)
    }
}
