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
         "next":"p2","announcedCount":2}
        """)
        XCTAssertEqual(page.album, .init(id: "a1"))
        // 1枚の型違いで全部を落とさない
        XCTAssertEqual(page.photos.map(\.id), ["p1", "p2"])
        XCTAssertEqual(page.next, "p2")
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
        // 写真を見ている間は会話を読まない（読むと、届いた通が帯も印も無いまま既読になる・2026-12-25）
        XCTAssertTrue(GroupScreenTab.chat.readsChat)
        XCTAssertFalse(GroupScreenTab.photos.readsChat, "写真を見ている間に会話を既読にする")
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
        // 前は 2 頁読んでいた（a b | c d・まだ続きあり）。読み直すと新しい1枚が増え、最初の頁から b が押し出された。
        // 🔴 b が抜けない（つなぎ目は最初の頁の最後の写真の id で探す）。続きの位置は前のまま
        let merged = AlbumPaging.merged(first: .init(photos: [photo("new"), photo("a")], next: "a"),
                                        previous: .init(photos: [photo("a"), photo("b"), photo("c"), photo("d")], next: "d"))
        XCTAssertEqual(merged.photos.map(\.id), ["new", "a", "b", "c", "d"])
        XCTAssertEqual(merged.next, "d")
        // 最初の頁で全部なら、それだけ
        let single = AlbumPaging.merged(first: .init(photos: [photo("a")], next: nil), previous: .init(photos: [photo("a"), photo("b")], next: nil))
        XCTAssertEqual(single.photos.map(\.id), ["a"])
        XCTAssertNil(single.next)
        // 前の並びと重ならなければ、新しい最初の頁だけ（続きはその位置から読み直す）
        let apart = AlbumPaging.merged(first: .init(photos: [photo("x"), photo("y")], next: "y"), previous: .init(photos: [photo("a")], next: "a"))
        XCTAssertEqual(apart.photos.map(\.id), ["x", "y"])
        XCTAssertEqual(apart.next, "y")
    }

    func testMergeDropsDuplicates() {
        // 写真が外れて並びが詰まり、前の続きに最初の頁と同じ写真が入っていても、1枚にする
        let merged = AlbumPaging.merged(first: .init(photos: [photo("a"), photo("c"), photo("b")], next: "b"),
                                        previous: .init(photos: [photo("a"), photo("b"), photo("c"), photo("d")], next: nil))
        XCTAssertEqual(merged.photos.map(\.id), ["a", "c", "b", "c", "d"].reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } })
        XCTAssertEqual(merged.photos.map(\.id).count, Set(merged.photos.map(\.id)).count)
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

    // MARK: - 空の頁で止まらない（見本の通信でモデルを動かす・2026-12-11 確かめ役）

    private static let albumHost = "group-album-model.example.test"

    private func groups(tokens: TokenProviding = StubTokenProvider(token: "t")) -> GroupService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedProtocol.self]
        return GroupService(api: APIClient(baseURL: URL(string: "https://\(Self.albumHost)")!,
                                           tokenProvider: tokens, session: URLSession(configuration: config)))
    }

    private func page(_ ids: [String], next: String?) -> String {
        let photos = ids.map { #"{"id":"\#($0)","src":"https://example.com/\#($0).jpg"}"# }.joined(separator: ",")
        return #"{"album":{"id":"a1"},"photos":[\#(photos)],"next":\#(next.map { "\"\($0)\"" } ?? "null")}"#
    }

    private var albumQueries: [String?] {
        ScriptedProtocol.calls.filter { $0.host == Self.albumHost && $0.path.hasSuffix("/album") }.map(\.query)
    }

    @MainActor
    func testFirstEmptyPageIsFollowedBeforeShowing() async {
        ScriptedProtocol.reset()
        ScriptedProtocol.script = [
            .init(match: "/album", status: 200, body: page([], next: "x60"), once: true),
            .init(match: "/album", status: 200, body: page(["old"], next: nil), once: true),
        ]
        let model = GroupAlbumModel()
        await model.load("g1", groups: groups())
        XCTAssertEqual(model.phase, .loaded)
        XCTAssertEqual(model.photos.map(\.id), ["old"])
        XCTAssertNil(model.next)
        XCTAssertEqual(albumQueries, [nil, "before=x60"])
    }

    @MainActor
    func testEmptyPageThatCannotBeFollowedIsAFailureNotEmpty() async {
        ScriptedProtocol.reset()
        ScriptedProtocol.script = [
            .init(match: "/album", status: 200, body: page([], next: "x60"), once: true),
            .init(match: "/album", status: 500, body: #"{"error":"x"}"#, once: true),
        ]
        let model = GroupAlbumModel()
        await model.load("g1", groups: groups())
        // 「まだ写真がありません」ではなく失敗（「もう一度」を出す）
        XCTAssertEqual(model.phase, .failed)
        XCTAssertTrue(model.photos.isEmpty)
    }

    @MainActor
    func testLoadMoreStartsFromTheLastShownPhotoAndFollowsPagesThatAddNothing() async {
        ScriptedProtocol.reset()
        ScriptedProtocol.script = [
            .init(match: "/album", status: 200, body: page(["a", "b"], next: "hidden9"), once: true),
            // 続き1: 重なりを除くと0枚 → 続けて読む
            .init(match: "/album", status: 200, body: page(["b"], next: "z1"), once: true),
            .init(match: "/album", status: 200, body: page(["c"], next: nil), once: true),
        ]
        let model = GroupAlbumModel()
        let service = groups()
        await model.load("g1", groups: service)
        await model.loadMore("g1", groups: service)
        XCTAssertEqual(model.photos.map(\.id), ["a", "b", "c"])
        XCTAssertNil(model.next)
        // 続きは手元の並びの最後の写真（b）から。0枚だった頁のあとはサーバーが読み終えた位置（z1）から
        XCTAssertEqual(albumQueries, [nil, "before=b", "before=z1"])
    }

    // MARK: - 読み直しと重なったとき（2026-12-27 確かめ役）

    /// 続きを待つ間に読み直しが終わっても、足したばかりの写真が消えない。捨てた続きは新しい並びから読み直す
    @MainActor
    func testReloadFinishingWhileLoadingMoreKeepsTheNewPhoto() async {
        ScriptedProtocol.reset()
        ScriptedProtocol.script = [
            .init(match: "/album", status: 200, body: page(["c", "b"], next: "b"), once: true),
            // 読み直し（先に終わる）→ 古い並びの続き（捨てる）→ 新しい並びの続き
            .init(match: "/album", status: 200, body: page(["new", "c"], next: "c"), once: true),
            .init(match: "/album", status: 200, body: page(["a"], next: nil), once: true),
            .init(match: "/album", status: 200, body: page(["a"], next: nil), once: true),
        ]
        let gate = Gate(holds: 1, skip: 1)
        let service = groups(tokens: GatedTokenProvider(token: "t", gate: gate))
        let model = GroupAlbumModel()
        await model.load("g1", groups: service)
        let more = Task { await model.loadMore("g1", groups: service) }
        await gate.untilWaiting(2)
        XCTAssertTrue(model.loadingMore)
        await model.load("g1", groups: service)
        XCTAssertEqual(model.photos.map(\.id), ["new", "c", "b"])
        await gate.open()
        await more.value
        XCTAssertEqual(model.photos.map(\.id), ["new", "c", "b", "a"])
        XCTAssertFalse(model.loadingMore, "読み込み中の印が残った")
        XCTAssertFalse(model.moreFailed)
        XCTAssertNil(model.next)
    }

    /// 先に始めた読み込みがあとから返っても、新しい並びを古い並びに戻さない
    @MainActor
    func testLateAnswerOfAnOlderLoadIsDropped() async {
        ScriptedProtocol.reset()
        ScriptedProtocol.script = [.init(match: "/album", status: 200, body: page(["new", "a"], next: nil), once: true), .init(match: "/album", status: 200, body: page(["a"], next: nil), once: true)]
        let gate = Gate(holds: 1)
        let service = groups(tokens: GatedTokenProvider(token: "t", gate: gate))
        let model = GroupAlbumModel()
        let old = Task { await model.load("g1", groups: service) }
        await gate.untilWaiting(1)
        await model.load("g1", groups: service)
        await gate.open()
        await old.value
        XCTAssertEqual(model.phase, .loaded)
        XCTAssertEqual(model.photos.map(\.id), ["new", "a"])
    }

    /// 続きを待つ間に読み直しが失敗したら、読めた続きをそのまま出す（捨てて止まらない）
    @MainActor
    func testFailedReloadDoesNotDropTheLaterPage() async {
        ScriptedProtocol.reset()
        ScriptedProtocol.script = [
            .init(match: "/album", status: 200, body: page(["c", "b"], next: "b"), once: true),
            .init(match: "/album", status: 500, body: #"{"error":"x"}"#, once: true),
            .init(match: "/album", status: 200, body: page(["a"], next: nil), once: true),
        ]
        let gate = Gate(holds: 1, skip: 1)
        let service = groups(tokens: GatedTokenProvider(token: "t", gate: gate))
        let model = GroupAlbumModel()
        await model.load("g1", groups: service)
        let more = Task { await model.loadMore("g1", groups: service) }
        await gate.untilWaiting(2)
        await model.load("g1", groups: service)
        await gate.open()
        await more.value
        XCTAssertEqual(model.photos.map(\.id), ["c", "b", "a"])
        XCTAssertFalse(model.loadingMore)
    }

    /// 続きを読めなかったあとに読み直しても、続きが残っていれば「もう一度」を消さない
    /// （格子の最後の写真はもう見えていて、続きを読む合図が来ないことがある）
    @MainActor
    func testRetryForTheLaterPageStaysWhileSomethingIsLeft() async {
        ScriptedProtocol.reset()
        ScriptedProtocol.script = [
            .init(match: "/album", status: 200, body: page(["c", "b"], next: "b"), once: true),
            .init(match: "/album", status: 500, body: #"{"error":"x"}"#, once: true),
            .init(match: "/album", status: 200, body: page(["new", "c", "b"], next: "b"), once: true),
            .init(match: "/album", status: 200, body: page(["a"], next: nil), once: true),
        ]
        let service = groups(tokens: GatedTokenProvider(token: "t", gate: Gate(holds: 0)))
        let model = GroupAlbumModel()
        await model.load("g1", groups: service)
        await model.loadMore("g1", groups: service)
        XCTAssertTrue(model.moreFailed)
        await model.load("g1", groups: service)
        XCTAssertTrue(model.moreFailed, "続きを読む手がかりが消えた")
        await model.loadMore("g1", groups: service)
        XCTAssertFalse(model.moreFailed)
        XCTAssertEqual(model.photos.map(\.id), ["new", "c", "b", "a"])
    }

    /// 読み直しの間に続きを読めず、読み直したら全部だった: 押しても何も起きない「もう一度」を残さない
    @MainActor
    func testRetryForTheLaterPageGoesAwayWhenNothingIsLeft() async {
        ScriptedProtocol.reset()
        ScriptedProtocol.script = [
            .init(match: "/album", status: 200, body: page(["c", "b"], next: "b"), once: true),
            .init(match: "/album", status: 500, body: #"{"error":"x"}"#, once: true),
            .init(match: "/album", status: 200, body: page(["c"], next: nil), once: true),
        ]
        let gate = Gate(holds: 1, skip: 1)
        let service = groups(tokens: GatedTokenProvider(token: "t", gate: gate))
        let model = GroupAlbumModel()
        await model.load("g1", groups: service)
        let reload = Task { await model.load("g1", groups: service) }
        await gate.untilWaiting(2)
        await model.loadMore("g1", groups: service)
        XCTAssertTrue(model.moreFailed)
        await gate.open()
        await reload.value
        XCTAssertFalse(model.moreFailed)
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
