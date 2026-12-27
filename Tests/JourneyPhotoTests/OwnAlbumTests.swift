import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import JourneyPhoto

/// 自分のアルバムの中を、招待リンクが無くても見られる（2026-12-27・札 #1099）
final class OwnAlbumTests: XCTestCase {

    private static let host = "own-album.example.test"

    private func albums() -> AlbumService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedProtocol.self]
        return AlbumService(api: APIClient(baseURL: URL(string: "https://\(Self.host)")!,
                                           tokenProvider: StubTokenProvider(token: "t"), session: URLSession(configuration: config)))
    }

    private func page(_ ids: [String], next: String? = nil, title: String = "夏の能登") -> String {
        let photos = ids.map { #"{"id":"\#($0)","src":"https://example.com/\#($0).jpg","userId":"u"}"# }.joined(separator: ",")
        return #"{"album":{"id":"a1","title":"\#(title)","memberCount":2},"photos":[\#(photos)],"next":\#(next.map { "\"\($0)\"" } ?? "null")}"#
    }

    private var calls: [(path: String, query: String?)] {
        ScriptedProtocol.calls.filter { $0.host == Self.host }.map { ($0.path, $0.query) }
    }

    @MainActor
    func testReadsTheAlbumByItsIdNotByAnInvite() async {
        ScriptedProtocol.reset()
        ScriptedProtocol.script = [.init(match: "/albums/a1", status: 200, body: page(["p2", "p1"]), once: true)]
        let model = OwnAlbumModel()
        XCTAssertEqual(model.phase, .loading, "読み終えるまでは骨組み（空と言わない）")
        await model.load("a1", albums: albums())
        XCTAssertEqual(model.phase, .loaded)
        XCTAssertEqual(model.album?.title, "夏の能登")
        XCTAssertEqual(model.page.photos.map(\.id), ["p2", "p1"])
        XCTAssertEqual(calls.map(\.path), ["/albums/a1"])
    }

    /// 口がまだ本番に無い間（404）も、壊れて見えず「もう一度」で開ける。空のアルバムとは言わない
    @MainActor
    func testNotFoundIsAFailureThatCanBeRetried() async {
        ScriptedProtocol.reset()
        ScriptedProtocol.script = [
            .init(match: "/albums/a1", status: 404, body: #"{"message":"Not Found"}"#, once: true),
            .init(match: "/albums/a1", status: 200, body: page(["p1"]), once: true),
        ]
        let model = OwnAlbumModel()
        let service = albums()
        await model.load("a1", albums: service)
        XCTAssertEqual(model.phase, .failed(gone: true))
        let text = OwnAlbumModel.failure(gone: true, language: "ja")
        XCTAssertEqual(text.title, "アルバムを開けませんでした")
        XCTAssertFalse(text.message.contains("Not Found"))
        await model.load("a1", albums: service)
        XCTAssertEqual(model.phase, .loaded)
        XCTAssertEqual(model.page.photos.map(\.id), ["p1"])
    }

    /// 読めたあとの読み直しに失敗しても、見ていた写真を残す
    @MainActor
    func testReloadFailureKeepsWhatWasShown() async {
        ScriptedProtocol.reset()
        ScriptedProtocol.script = [
            .init(match: "/albums/a1", status: 200, body: page(["p1"]), once: true),
            .init(match: "/albums/a1", status: 500, body: #"{"error":"x"}"#),
        ]
        let model = OwnAlbumModel()
        let service = albums()
        await model.load("a1", albums: service)
        await model.load("a1", albums: service)
        XCTAssertEqual(model.phase, .loaded)
        XCTAssertEqual(model.page.photos.map(\.id), ["p1"])
        // 初めから読めなければ失敗（404 ではないので、消えたとは言わない）
        let fresh = OwnAlbumModel()
        await fresh.load("a1", albums: service)
        XCTAssertEqual(fresh.phase, .failed(gone: false))
    }

    /// 続きの頁は重ならずにつながり、失敗したら「もう一度」を出せる
    @MainActor
    func testLoadsLaterPages() async {
        ScriptedProtocol.reset()
        ScriptedProtocol.script = [
            .init(match: "/albums/a1", status: 200, body: page(["c", "b"], next: "b"), once: true),
            .init(match: "/albums/a1", status: 500, body: #"{"error":"x"}"#, once: true),
            .init(match: "/albums/a1", status: 200, body: page(["b", "a"]), once: true),
        ]
        let model = OwnAlbumModel()
        let service = albums()
        await model.load("a1", albums: service)
        await model.loadMore("a1", albums: service)
        XCTAssertTrue(model.moreFailed)
        await model.loadMore("a1", albums: service)
        XCTAssertFalse(model.moreFailed)
        XCTAssertEqual(model.page.photos.map(\.id), ["c", "b", "a"])
        XCTAssertNil(model.page.next)
        XCTAssertEqual(calls.map(\.query), [nil, "before=b", "before=b"])
    }

    /// 「招待されています」と言うのは、まだ参加していない人にだけ
    func testOnlyInvitedPeopleAreToldTheyAreInvited() {
        typealias Standing = AlbumPhotosContent.Standing
        XCTAssertEqual(Standing.invited.eyebrow(language: "ja"), "共同アルバムに招待されています")
        for standing in [Standing.joined, .own] {
            XCTAssertFalse(standing.eyebrow(language: "ja").contains("招待"))
            XCTAssertFalse(standing.eyebrow(language: "en").contains("INVITED"))
        }
    }

    /// 枚数は全部を読めたときだけ。英語は1つなら単数
    func testCountsNeverShowAPartialNumber() {
        XCTAssertEqual(AlbumText.counts(members: 4, photos: 86, language: "ja"), "4人\u{2002}86枚")
        XCTAssertEqual(AlbumText.counts(members: 4, photos: nil, language: "ja"), "4人")
        XCTAssertEqual(AlbumText.counts(members: 1, photos: 1, language: "en"), "1 member\u{2002}1 photo")
    }

    /// 一覧の行から中を開き、写真の並びは招待の画面と同じ部品を使う（写しを作らない）。参加済みの招待は招待と言わない
    func testWiring() throws {
        let list = try AppSources.code("Sources/JourneyPhoto/Features/Albums/AlbumsView.swift")
        XCTAssertTrue(list.contains("Button { openedOwn = album }"), "作ったアルバムの行を押しても開かない")
        XCTAssertTrue(list.contains(".navigationDestination(item: $openedOwn) { OwnAlbumView(album: $0) }"))
        let invite = try AppSources.code("Sources/JourneyPhoto/Features/Albums/InviteView.swift")
        XCTAssertTrue(invite.contains("standing: alreadyJoined ? .joined : .invited"))
        let own = try AppSources.code("Sources/JourneyPhoto/Features/Albums/OwnAlbumView.swift")
        XCTAssertTrue(own.contains("standing: .own"))
        for text in [invite, own] {
            XCTAssertTrue(text.contains(".albumModeration($dropped)"), "ブロックした人の写真を落とす控えが無い")
            XCTAssertFalse(text.contains("LazyVGrid"), "写真の並びの写しがある")
        }
    }

    /// 見本の通信（UI テスト）の形が本物と合う
    func testPreviewBackendMatchesTheShapes() throws {
        let list = try XCTUnwrap(PreviewBackend.ownAlbumReply(method: "GET", parts: ["albums"], photos: []))
        XCTAssertTrue(String(decoding: list.body, as: UTF8.self).contains("preview-album-1"))
        let photo: [String: Any] = ["id": "s1", "src": "https://example.com/s1.jpg"]
        let inside = try XCTUnwrap(PreviewBackend.ownAlbumReply(method: "GET", parts: ["albums", "preview-album-1"], photos: [photo]))
        let page = try JSONDecoder().decode(AlbumService.OwnPage.self, from: inside.body)
        XCTAssertEqual(page.photos.map(\.id), ["s1"])
        XCTAssertNil(page.album.inviteToken, "招待リンクの無いアルバムの見本")
        let empty = try XCTUnwrap(PreviewBackend.ownAlbumReply(method: "GET", parts: ["albums", "preview-album-2"], photos: [photo]))
        XCTAssertTrue(try JSONDecoder().decode(AlbumService.OwnPage.self, from: empty.body).photos.isEmpty)
        XCTAssertNil(PreviewBackend.ownAlbumReply(method: "DELETE", parts: ["albums", "preview-album-1"], photos: []))
    }
}
