import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import JourneyPhoto

/// グループの写真（共同アルバム・2026-12-11・札 #875 の 6）の決まり。
/// サーバーの形は journey.photo-web 枝 `claude/group-album` の `api-user/src/groups.ts`（`readAlbum`・`openAlbum`）から写した
final class GroupAlbumTests: XCTestCase {

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    // MARK: - 答えの形

    func testAlbumPageDecodesAndDropsOnlyBrokenPhotos() throws {
        let page = try decode(GroupAlbumPage.self, """
        {"album":{"id":"a1","photosMax":500},
         "photos":[{"id":"p1","src":"https://example.com/p1.jpg","userId":"u1"},{"id":7},
                   {"id":"p2","src":"https://example.com/p2.jpg","userId":"u2","title":"朝の港"}],
         "next":60,"announcedCount":2}
        """)
        XCTAssertEqual(page.album, .init(id: "a1"))
        // 1枚の型違いで全部を落とさない
        XCTAssertEqual(page.photos.map(\.id), ["p1", "p2"])
        XCTAssertEqual(page.next, 60)
        XCTAssertEqual(page.announcedCount, 2)
        // まだ作っていない（読む口は作らない）・最後の頁
        let none = try decode(GroupAlbumPage.self, #"{"album":null,"photos":[],"next":null}"#)
        XCTAssertNil(none.album)
        XCTAssertNil(none.next)
        XCTAssertEqual(none.announcedCount, 0)
    }

    func testPhotosEventDecodesItsCount() throws {
        let message = try decode(GroupMessage.self, """
        {"id":"m1","n":4,"from":"ken","mine":false,"t":"2026-12-11T00:00:00Z","event":{"type":"photos","count":3}}
        """)
        XCTAssertEqual(message.event, GroupEvent(type: "photos", count: 3))
    }

    // MARK: - 言葉

    func testPhotosEventLineSaysWhoAndHowMany() {
        let names = ["ken": "けん"]
        XCTAssertEqual(GroupText.event(GroupEvent(type: "photos", count: 3), actor: "ken", names: names, me: "me", language: "ja"),
                       "けんが写真を3枚足しました")
        XCTAssertEqual(GroupText.event(GroupEvent(type: "photos", count: 1), actor: "ken", names: names, me: "me", language: "en"),
                       "けん added 1 photo")
        XCTAssertEqual(GroupText.event(GroupEvent(type: "photos", count: 4), actor: "ken", names: names, me: "me", language: "en"),
                       "けん added 4 photos")
        // 数が読めなければ数を言わない（「0枚」と言わない）
        XCTAssertEqual(GroupText.event(GroupEvent(type: "photos"), actor: "ken", names: names, me: "me", language: "ja"),
                       "けんが写真を足しました")
        // 中黒で区切らない（画面の言葉の決まり）
        XCTAssertFalse(GroupText.photosAdded(who: "けん", count: 2, language: "ja").contains("・"))
    }

    func testAddedNoticeUsesTheCountTheServerAnnounced() {
        XCTAssertEqual(GroupAlbumRules.addedNotice(announcedCount: 3, language: "ja"), "3枚を足しました。会話にも知らせました")
        XCTAssertEqual(GroupAlbumRules.addedNotice(announcedCount: 1, language: "en"), "Added 1 photo and let the group know in the chat")
        XCTAssertEqual(GroupAlbumRules.addedNotice(announcedCount: 2, language: "en"), "Added 2 photos and let the group know in the chat")
        // サーバーが知らせなかった（二度目・自分の写真が無い・1日の上限）なら何も出さない
        XCTAssertNil(GroupAlbumRules.addedNotice(announcedCount: 0, language: "ja"))
    }

    // MARK: - 札

    func testTabsAreChatThenPhotos() {
        XCTAssertEqual(GroupScreenTab.allCases, [.chat, .photos])
        XCTAssertEqual(GroupScreenTab.photos.tabIdentifier, "group.tab.photos")
    }

    func testPhotoCountShowsOnlyOnceLoaded() {
        // 読めるまでは数を出さない（「0」から跳ねない）・0枚も出さない・会話の札には出さない
        XCTAssertNil(GroupAlbumRules.tabDetail(.photos, shownCount: nil))
        XCTAssertNil(GroupAlbumRules.tabDetail(.photos, shownCount: 0))
        XCTAssertEqual(GroupAlbumRules.tabDetail(.photos, shownCount: 42), "42")
        XCTAssertNil(GroupAlbumRules.tabDetail(.chat, shownCount: 42))
    }

    // MARK: - 足した写真を1回にまとめて知らせる・頁をつなぐ

    private func photo(_ id: String) -> Photo {
        // swiftlint:disable:next force_try
        try! decode(Photo.self, #"{"id":"\#(id)","src":"https://example.com/\#(id).jpg"}"#)
    }

    func testAnnouncedPhotosAreNotRepeatedAndAreCapped() {
        XCTAssertEqual(GroupAlbumRules.announced([photo("p1"), photo("p2"), photo("p1")]), ["p1", "p2"])
        let many = (0..<40).map { photo("q\($0)") }
        XCTAssertEqual(GroupAlbumRules.announced(many).count, GroupAlbumRules.announceMax)
        XCTAssertEqual(GroupAlbumRules.announced([]), [])
    }

    func testReloadKeepsTheLaterPagesAndTheirCursor() {
        // 前は 2 頁読んでいた（最初の頁 2 枚 + 続き 2 枚・まだ続きあり）。読み直した最初の頁に新しい1枚が増えた
        let merged = GroupAlbumRules.merged(first: [photo("new"), photo("a")], firstNext: 2,
                                            previous: [photo("a"), photo("b"), photo("c"), photo("d")],
                                            previousFirstCount: 2, previousNext: 4)
        XCTAssertEqual(merged.photos.map(\.id), ["new", "a", "c", "d"])
        XCTAssertEqual(merged.next, 4)
        // 最初の頁しか読んでいなければ、読み直した頁だけ
        let single = GroupAlbumRules.merged(first: [photo("a")], firstNext: nil, previous: [photo("a")],
                                            previousFirstCount: 1, previousNext: nil)
        XCTAssertEqual(single.photos.map(\.id), ["a"])
        XCTAssertNil(single.next)
    }

    // MARK: - 投稿の画面に行き先のアルバムを決めて開く

    @MainActor
    func testPresetAlbumIsChosenIsNotADraftAndSurvivesLoadingAlbums() async {
        ScriptedProtocol.reset()
        ScriptedProtocol.script = [.init(match: "/albums", status: 200, body: #"{"albums":[{"id":"mine","title":"夏"}]}"#)]
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedProtocol.self]
        let session = URLSession(configuration: config)
        let api = APIClient(baseURL: URL(string: "https://group-album.example.test")!,
                            tokenProvider: StubTokenProvider(token: "t"), session: session)
        let model = UploadViewModel(uploads: UploadService(api: api, session: session), albums: AlbumService(api: api),
                                    photos: PhotoService(api: api), discovery: DiscoveryService(api: api))
        let group = Album(id: "g-album", title: "金沢の3人", createdAt: nil, memberCount: nil, inviteToken: nil, inviteExpiresAt: nil)
        model.preset(album: group)
        XCTAssertEqual(model.selectedAlbumId, "g-album")
        // 本人が選んだものではないので、開いただけで「保存せずに閉じますか」を出さない
        XCTAssertFalse(model.hasDraft)
        // 自分のアルバムを読み込んでも、グループのアルバムは行き先に残る（`GET /albums` には無い）
        await model.loadAlbums()
        XCTAssertEqual(model.albums.map(\.id), ["g-album", "mine"])
        XCTAssertEqual(model.selectedAlbumId, "g-album")
        // 選び直したら書きかけ
        model.selectedAlbumId = nil
        XCTAssertTrue(model.hasDraft)
    }

    func testGroupAlbumIsNotKeptInSavedDrafts() {
        // グループの「写真を足す」から決まった行き先は下書きに残さない。自分で選んだアルバムは残す
        XCTAssertNil(UploadAlbumDraft.kept("g-album", preset: "g-album"))
        XCTAssertEqual(UploadAlbumDraft.kept("mine", preset: "g-album"), "mine")
        XCTAssertEqual(UploadAlbumDraft.kept("mine", preset: nil), "mine")
        XCTAssertNil(UploadAlbumDraft.kept(nil, preset: "g-album"))
    }

    // MARK: - 見本の通信（UI テスト）が本物の形と合う

    func testPreviewBackendAlbumMatchesTheShapes() throws {
        let store = PreviewBackend.GroupStore()
        let me = "preview-me"
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let sample: [[String: Any]] = [["id": "s1", "src": "https://example.com/s1.jpg"], ["id": "s2", "src": "https://example.com/s2.jpg"]]
        func call(_ method: String, _ parts: [String], _ json: [String: Any] = [:]) throws -> (Int, Data) {
            let reply = try XCTUnwrap(PreviewBackend.groupReply(method: method, parts: parts, json: json, me: me, now: now,
                                                                names: [:], albumSample: sample, store: store))
            return (reply.status, reply.body)
        }
        _ = try call("GET", ["groups"])
        let gid = PreviewBackend.groupSeedId
        // 開く前は作っていない
        let before = try JSONDecoder().decode(GroupAlbumPage.self, from: try call("GET", ["groups", gid, "album"]).1)
        XCTAssertNil(before.album)
        // 開くと作って、見本の写真が入る
        let opened = try JSONDecoder().decode(GroupAlbumPage.self, from: try call("POST", ["groups", gid, "album"]).1)
        XCTAssertNotNil(opened.album)
        XCTAssertEqual(opened.photos.map(\.id), ["s1", "s2"])
        XCTAssertTrue(PathID.isSafe(opened.album!.id))
        // 足した写真を知らせると、会話に1行
        let told = try JSONDecoder().decode(GroupAlbumPage.self, from: try call("POST", ["groups", gid, "album"], ["photoIds": ["s1"]]).1)
        XCTAssertEqual(told.announcedCount, 1)
        let page = try JSONDecoder().decode(GroupMessagesPage.self, from: try call("GET", ["groups", gid, "messages"]).1)
        XCTAssertEqual(page.messages.last?.event, GroupEvent(type: "photos", count: 1))
    }
}
