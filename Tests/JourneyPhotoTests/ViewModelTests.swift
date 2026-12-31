import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 画面の頭（ViewModel）を**実際に動かして**確かめる。
///
/// 見た目は Mac でしか確かめられないが、**押したときに何が起きるか**は
/// ここで押さえられる。通信は `URLProtocol` で差し替える。
@MainActor
final class ViewModelTests: XCTestCase {

    /// 打ちかけのコメントはアプリ全体で1つの控え（`TypingDrafts.session`）。前の試験の書きかけを持ち越さない
    override func setUp() async throws {
        try await super.setUp()
        TypingDrafts.session.value = TypingDrafts()
    }


    private var session: URLSession!

    /// **`setUp` はメインアクタではない。** このクラスは `@MainActor` なので、
    /// 用意は各テストの頭で行う（`setUp` から書くと分離の誤りになる）
    private func prepare() {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        StubProtocol.reset()
        AppConfig.testOverrides = [
            "JPEnvironmentName": "staging",
            "JPSiteBaseURL": "https://site.example.test",
            "JPUserApiBaseURL": "https://api.example.test",
            "JPCognitoUserPoolId": "pool",
            "JPCognitoClientId": "client",
            "JPCognitoRegion": "ap-northeast-1",
        ]
    }

    /// `gates` を渡すと、その道の要求だけ手前で止める（「この口だけ遅い」）
    private func api(token: String? = "t", gates: PathGates? = nil) -> APIClient {
        APIClient(baseURL: URL(string: "https://api.example.test")!,
                  tokenProvider: StubTokenProvider(token: token),
                  session: session,
                  beforeRequest: gates.map { gates in { @Sendable (request: URLRequest) async in await gates.wait(for: request) } })
    }

    // MARK: - 投稿したばかりの写真を先に並べる（`PostedPhotos`・2026-10-03）

    private func servePhotos(_ body: String, status: Int = 200) {
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"userId":"a"}"#)
        StubProtocol.respond(path: "/user/photos", status: status, body: body)
    }

    private let serverP1 = #"[{"id":"p1","src":"/uploads/p1.jpg","createdAt":"2026-10-01T00:00:00Z","userId":"a"}]"#

    private func postedPhoto(_ id: String, extra: String = "") throws -> Photo {
        try JSONDecoder.api.decode(Photo.self, from: Data(
            #"{"id":"\#(id)","src":"/uploads/\#(id).jpg","createdAt":"2026-10-03T00:00:00Z","userId":"a"\#(extra)}"#.utf8))
    }

    /// マイページ: 閉じた直後に足し、索引が遅れた読み直しでも残す。次の読み直しはサーバーの答えだけ。
    /// 公開範囲を絞った写真（署名の無い `/private/` の URL）は先に足さない
    func testMyPageShowsPostedPhotoThroughALaggingReload() async throws {
        prepare()
        servePhotos(serverP1)
        let model = MyPageViewModel(api: api())
        await model.load(for: "a")
        XCTAssertEqual(model.photos.map(\.id), ["p1"])

        let restricted = try JSONDecoder.api.decode(Photo.self, from: Data(
            #"{"id":"r1","src":"/private/r1.jpg","audience":"followers","createdAt":"2026-10-03T01:00:00Z","userId":"a"}"#.utf8))
        model.showPosted([try postedPhoto("new"), restricted], for: "a")
        XCTAssertEqual(model.photos.map(\.id), ["new", "p1"], "読み直しの前に足していない・絞った写真を足した")

        await model.load(for: "a")
        XCTAssertEqual(model.photos.map(\.id), ["new", "p1"], "索引が遅れた読み直しで消えた")
        await model.load(for: "a")
        XCTAssertEqual(model.photos.map(\.id), ["p1"], "控えを手放していない（消した写真が戻る）")
    }

    /// マイページ: 控えは読み直しが失敗しても手放す。60秒を過ぎた控えは使わない
    func testMyPagePostedHoldIsReleasedOnFailureAndExpires() async throws {
        prepare()
        servePhotos(serverP1)
        let model = MyPageViewModel(api: api())
        await model.load(for: "a")

        model.showPosted([try postedPhoto("new")], for: "a")
        servePhotos(#"{"error":"x"}"#, status: 500)
        await model.load(for: "a")
        servePhotos(serverP1)
        await model.load(for: "a")
        XCTAssertEqual(model.photos.map(\.id), ["p1"], "失敗した読み直しのあとも控えが残っている")

        model.showPosted([try postedPhoto("old")], for: "a", at: Date().addingTimeInterval(-61))
        await model.load(for: "a")
        XCTAssertEqual(model.photos.map(\.id), ["p1"], "60秒を過ぎた控えを使った")
    }

    /// 投稿画面を閉じたら、その画面で上がった写真を渡す（次に閉じたら入れ替わる）
    func testPostSheetCloseHandsOverPostedPhotos() async throws {
        let router = TabRouter()
        // 公開の一覧に重ねる控え（共有）も書くので、ほかの試験に残さない
        defer { PostedPhotos.Ledger.shared.clear() }
        let p = try postedPhoto("new")
        router.notePosted(p)
        XCTAssertTrue(router.lastPosted.isEmpty, "閉じる前に渡した")
        router.postSheetClosed()
        XCTAssertEqual(router.lastPosted.map(\.id), ["new"])
        XCTAssertEqual(router.postSheetsClosed, 1)
        router.postSheetClosed()
        XCTAssertTrue(router.lastPosted.isEmpty, "前の投稿画面の写真をもう一度渡した")
    }

    private func gallery(_ body: String) -> PublicGalleryService {
        prepare()
        StubProtocol.respond(status: 200, body: body)
        return PublicGalleryService(
            url: URL(string: "https://site.example.test/app/data/photos.json")!,
            session: session,
            snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)
        )
    }

    private let feed = """
    [{"id":"a","src":"https://x/a.jpg","createdAt":"2026-01-02T00:00:00Z","category":"風景"},
     {"id":"b","src":"https://x/b.jpg","createdAt":"2026-03-04T00:00:00Z","category":"食"},
     {"id":"c","src":"https://x/c.jpg","category":"風景"}]
    """

    // MARK: - ギャラリー

    /// 選ばれた写真の横並び（PICKS）は全件から作る。**カテゴリで絞っている間は出さない**
    /// （札 #595: ホームは1本の並びなので、前の「おすすめの札のときだけ」の条件は無くなった）
    func testFeaturedRowsComeFromAllPhotosUnlessFiltered() async {
        let model = GalleryViewModel(gallery: gallery("""
        [{"id":"f1","src":"https://x/f1.jpg","createdAt":"2026-01-02T00:00:00Z","category":"風景","featured":true,"userId":"u1"},
         {"id":"f2","src":"https://x/f2.jpg","createdAt":"2026-01-03T00:00:00Z","category":"風景","featured":true,"userId":"u1"}]
        """))
        await model.load()
        XCTAssertFalse(model.featured.isEmpty, "前提: 横並びが作れていない")
        model.use(viewerId: "me", following: ["u1"])
        XCTAssertFalse(model.featured.isEmpty, "ログインしたら横並びが消えた")
        model.select(category: "風景")
        XCTAssertTrue(model.featured.isEmpty, "絞った結果の上に横並びを出している")
    }

    /// 🔴 **はじめての投稿の控えは時が替わったら数え直す**（札 #537 の確かめ役・2026-11-11）。72 時間を過ぎた印が、
    /// 開いたままのアプリに残り続けないように（控えが全件の書き換えだけを見ていると、時刻が進んでも同じ答えを返す）
    func testFirstPostIdsExpireWithTime() async {
        let model = GalleryViewModel(gallery: gallery("""
        [{"id":"old","src":"https://x/o.jpg","createdAt":"2026-01-02T00:00:00.000Z","userId":"u1"},
         {"id":"first","src":"https://x/f.jpg","createdAt":"2026-11-11T06:00:00.000Z","userId":"u2"}]
        """))
        await model.load()
        let now = ServerDate.parse("2026-11-11T12:00:00.000Z")!
        XCTAssertEqual(model.firstPostIds(now: now), ["first"], "前提: はじめての投稿が数えられていない")
        XCTAssertEqual(model.firstPostIds(now: now.addingTimeInterval(73 * 3_600)), [],
                       "72 時間を過ぎても控えの古い答えを返した")
    }

    /// 新しい投稿を数える「今」は**全件を読んだときだけ進む**（札 #537 案1）。描くたびに時刻が進むと、
    /// 見ている間に 72 時間を越えた投稿の分だけ並びが動く
    func testFreshClockMovesOnlyOnLoad() async throws {
        let model = GalleryViewModel(gallery: gallery(feed))
        await model.load()
        let first = model.freshClock
        XCTAssertEqual(model.freshClock, first, "読み直していないのに「今」が進んだ")
        try await Task.sleep(nanoseconds: 5_000_000)
        await model.load(force: true)
        XCTAssertGreaterThan(model.freshClock, first, "読み直しても「今」が進まない")
    }

    /// 新しい順。**`createdAt` が無い写真は末尾**（落とさない）。
    func testGalleryOrdersNewestFirstAndKeepsUndated() async {
        let model = GalleryViewModel(gallery: gallery(feed))
        await model.load()
        guard case .loaded(let photos) = model.state else {
            return XCTFail("読み込めていない: \(model.state)")
        }
        XCTAssertEqual(photos.map(\.id), ["b", "a", "c"])
    }

    /// 🔴 **1本の並びの 2.（`recommendedPhotos`）は owner が選んだ写真（featured）を先頭に**——読み込み直後も、
    /// ログアウトの後も（以前は札を押したときしか並べ替えず、起動直後は新しい順のまま出ていた）
    func testRecommendedPutsFeaturedFirst() async {
        let body = """
        [{"id":"pop","src":"https://x/p.jpg","createdAt":"2026-03-04T00:00:00Z","likes":50},
         {"id":"picked","src":"https://x/k.jpg","createdAt":"2026-01-02T00:00:00Z","likes":1,"featured":true}]
        """
        let model = GalleryViewModel(gallery: gallery(body))
        await model.load()
        XCTAssertEqual(model.recommendedPhotos.map(\.id), ["picked", "pop"], "読み込み直後に featured が先頭に来ない")
        guard case .loaded(let latest) = model.state else { return XCTFail("読み込めていない") }
        XCTAssertEqual(latest.map(\.id), ["pop", "picked"], "新着の材料が新しい順になっていない")

        model.use(viewerId: "me", following: ["x"])
        model.use(viewerId: nil, following: [])   // ログアウト
        XCTAssertEqual(model.recommendedPhotos.map(\.id), ["picked", "pop"], "ログアウトの後に featured が先頭に来ない")
    }

    /// カテゴリの絞り込みは**押し直すと外れる**（Web の FilterBar と同じ）。
    func testGalleryCategoryFilterToggles() async {
        let model = GalleryViewModel(gallery: gallery(feed))
        await model.load()

        model.select(category: "風景")
        guard case .loaded(let filtered) = model.state else { return XCTFail("状態が違う") }
        XCTAssertEqual(filtered.map(\.id), ["a", "c"])

        model.select(category: nil)
        guard case .loaded(let all) = model.state else { return XCTFail("状態が違う") }
        XCTAssertEqual(all.count, 3)
    }

    /// 絞り込みに出すのは**実際にある種類だけ**（押しても空になるボタンを置かない）。
    /// 並びは符号位置の順で**固定**——件数順にすると日によって場所が変わり、
    /// 押す場所を覚えられない。
    func testGalleryCategoriesComeFromTheData() async {
        let model = GalleryViewModel(gallery: gallery(feed))
        await model.load()
        XCTAssertEqual(model.categories, ["風景", "食"])
    }

    /// 🔴 **取り消された読み直しを失敗の帯にしない（L-13）。** 戻ると `.task` が
    /// 走り直し、読み終わる前に次の写真を開くと取り消される。帯はフィードごと
    /// 差し替えるので、開いたばかりの詳細が閉じていた。控えの無い端末で起きる
    func testGalleryReloadCancelledKeepsTheFeed() async {
        prepare()
        let name = UUID().uuidString
        StubProtocol.respond(status: 200, body: feed)
        let model = GalleryViewModel(gallery: PublicGalleryService(
            url: URL(string: "https://site.example.test/app/data/photos.json")!,
            session: session,
            snapshot: PhotoSnapshotStore(fileName: name)
        ))
        await model.load()
        guard case .loaded(let first) = model.state else { return XCTFail("最初の読み込みが通っていない") }
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: caches.appendingPathComponent(name))

        StubProtocol.fail(with: URLError(.cancelled))
        let task = Task { await model.load(force: true) }
        task.cancel()
        await task.value
        guard case .loaded(let after) = model.state else { return XCTFail("取り消しを失敗の帯にしている") }
        XCTAssertEqual(after.map(\.id), first.map(\.id))
    }

    /// 🔴 **人のページ: 取り消された読み直しを失敗の帯にしない（H-5）。** 戻って走り直した
    /// `.task` が、次の写真・ハイライトを開いて取り消されると、`publicProfile` が
    /// 「通信できません」を投げ、格子が帯に差し替わって開いたばかりの詳細が閉じていた
    func testProfileReloadCancelledKeepsWhatWasShown() async {
        prepare()
        StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200,
                             body: #"[{"id":"p1","src":"https://x/p1.jpg","userId":"u1"}]"#)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 gallery: PublicGalleryService(
                                    url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                    session: session,
                                    snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)),
                                 api: api())
        let model = UserProfileViewModel()
        await model.load(userId: "u1", environment: env, viewerId: nil)
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.photos.map(\.id), ["p1"])

        StubProtocol.reset()
        StubProtocol.fail(with: URLError(.cancelled))
        let task = Task { await model.load(userId: "u1", environment: env, viewerId: nil) }
        task.cancel()
        await task.value
        XCTAssertNil(model.errorMessage, "取り消しを失敗の帯にしている")
        XCTAssertEqual(model.photos.map(\.id), ["p1"])
        XCTAssertEqual(model.photoCount, .loaded(1))
    }

    /// 🔴 **人のページ: ブロックしたら写真の数も「読み込み中」に戻す。** 空にした一覧の
    /// 数（0）が残り、設定から解いたあと読み直すまで「0 写真」と出ていた
    func testProfileBlockResetsPhotoCountUntilReload() async {
        prepare()
        StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200,
                             body: #"[{"id":"p1","src":"https://x/p1.jpg","userId":"u1"}]"#)
        StubProtocol.respond(path: "/users/u1/block", status: 200, body: #"{"blocked":true}"#)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 gallery: PublicGalleryService(
                                    url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                    session: session,
                                    snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)),
                                 api: api())
        let model = UserProfileViewModel()
        await model.load(userId: "u1", environment: env, viewerId: nil)
        XCTAssertEqual(model.photoCount, .loaded(1))

        let store = ModerationStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await model.block(userId: "u1", environment: env, store: store, toasts: ToastCenter())
        XCTAssertNil(model.actionFailure)
        XCTAssertEqual(model.photos, [])
        XCTAssertEqual(model.photoCount, .pending, "空にした一覧の数を残している（解いたあと「0 写真」）")

        // 解いたあとの読み直しで戻る（設定のブロック中の人から解いた形）
        store.unblock("u1", for: store.owner)
        await env.gallery.setHidden(store.snapshot)
        await model.load(userId: "u1", environment: env, viewerId: nil)
        XCTAssertEqual(model.photos.map(\.id), ["p1"])
        XCTAssertEqual(model.photoCount, .loaded(1))
    }

    /// 🔴 **前の人が押したブロックの答えで、次の人の格子を空にしない**（2026-10-17）。
    /// 失敗も次の人の画面に出さない。`blockWrites` を進めると、次の読み込みが写真を書き戻せない
    func testProfileBlockAnswerForThePreviousViewerIsDropped() async {
        prepare()
        StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200,
                             body: #"[{"id":"p1","src":"https://x/p1.jpg","userId":"u1"}]"#)
        StubProtocol.respond(path: "/users/u1/follow", status: 200, body: #"{"followers":1,"following":1}"#)
        StubProtocol.respond(path: "/user/following", status: 200, body: #"{"userIds":[]}"#)
        StubProtocol.respond(path: "/users/u1/block", status: 200, body: #"{"blocked":true}"#)
        let gate = Gate(holds: 1)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 gallery: PublicGalleryService(
                                    url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                    session: session,
                                    snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)),
                                 api: api(gates: PathGates(["POST /users/u1/block": gate])))
        let model = UserProfileViewModel()
        await model.load(userId: "u1", environment: env, viewerId: "a")
        XCTAssertEqual(model.photos.map(\.id), ["p1"])

        let store = ModerationStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let blocking = Task {
            await model.block(userId: "u1", environment: env, store: store, toasts: ToastCenter())
        }
        await gate.untilWaiting()
        await model.load(userId: "u1", environment: env, viewerId: "b")
        await gate.open()
        await blocking.value
        XCTAssertEqual(model.photos.map(\.id), ["p1"], "前の人のブロックで次の人の格子を空にした")
        XCTAssertEqual(model.photoCount, .loaded(1))
        XCTAssertNil(model.actionFailure)

        let failGate = Gate(holds: 1)
        let failEnv = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                     gallery: env.gallery,
                                     api: api(gates: PathGates(["POST /users/u1/block": failGate])))
        StubProtocol.reset()
        StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200,
                             body: #"[{"id":"p1","src":"https://x/p1.jpg","userId":"u1"}]"#)
        StubProtocol.respond(path: "/users/u1/follow", status: 200, body: #"{"followers":1,"following":1}"#)
        StubProtocol.respond(path: "/user/following", status: 200, body: #"{"userIds":[]}"#)
        StubProtocol.respond(path: "/users/u1/block", status: 500, body: #"{"error":"x"}"#)
        let failing = Task {
            await model.block(userId: "u1", environment: failEnv, store: store, toasts: ToastCenter())
        }
        await failGate.untilWaiting()
        await model.load(userId: "u1", environment: failEnv, viewerId: "c")
        await failGate.open()
        await failing.value
        XCTAssertNil(model.actionFailure, "前の人のブロックの失敗を次の人の画面に出した")
        XCTAssertEqual(model.photos.map(\.id), ["p1"])
    }

    /// 人のページ: フォローの失敗は押した向きを覚え、「もう一度」で同じ向きに送り直す。成功したら帯を消す（2026-12-23・札 #1055）
    func testProfileFollowFailureKeepsTheDirectionAndClearsOnSuccess() async {
        prepare()
        func respond(follow: (status: Int, body: String)) {
            StubProtocol.reset()
            StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
            StubProtocol.respond(path: "/user/following", status: 200, body: #"{"userIds":["u1"]}"#)
            StubProtocol.respond(path: "/users/u1/follow", status: follow.status, body: follow.body)
            StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: "[]")
        }
        respond(follow: (500, #"{"error":"混み合っています"}"#))
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 gallery: PublicGalleryService(
                                    url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                    session: session,
                                    snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)),
                                 api: api())
        let model = UserProfileViewModel()
        await model.load(userId: "u1", environment: env, viewerId: "a")
        XCTAssertTrue(model.isFollowing)
        await model.toggleFollow(userId: "u1", environment: env, follow: false)
        XCTAssertEqual(model.actionFailure?.action, .follow(false))
        XCTAssertEqual(model.actionFailure?.title, L("フォローを外せませんでした", "Couldn't unfollow"))
        XCTAssertNotNil(model.actionFailure?.reason, "サーバーの断りの文を捨てた")
        XCTAssertNil(model.errorMessage, "押した操作の失敗で格子を差し替えた")
        XCTAssertTrue(model.isFollowing)

        respond(follow: (200, #"{"following":false,"followers":2}"#))
        if case .follow(let wanted)? = model.actionFailure?.action {
            await model.toggleFollow(userId: "u1", environment: env, follow: wanted)
        }
        XCTAssertNil(model.actionFailure, "成功したのに失敗の帯が残った")
        XCTAssertFalse(model.isFollowing)
    }

    /// ブロックの失敗も同じ帯（やり直しはブロック）
    func testProfileBlockFailureCanBeRetried() async {
        prepare()
        StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: "[]")
        StubProtocol.respond(path: "/users/u1/block", status: 500, body: #"{"error":"x"}"#)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 gallery: PublicGalleryService(
                                    url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                    session: session,
                                    snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)),
                                 api: api())
        let model = UserProfileViewModel()
        await model.load(userId: "u1", environment: env, viewerId: nil)
        let store = ModerationStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await model.block(userId: "u1", environment: env, store: store, toasts: ToastCenter())
        XCTAssertEqual(model.actionFailure?.action, .block)
        XCTAssertEqual(model.actionFailure?.title, BlockConfirmationText.failed)
        XCTAssertFalse(store.blockedUserIds.contains("u1"))
    }

    /// わけが見出しと同じ文なら2度出さない。読み上げは見出しとわけをつなぐ
    func testProfileActionFailureTexts() {
        XCTAssertNil(ProfileActionFailure(.block, reason: BlockConfirmationText.failed).reason)
        XCTAssertEqual(ProfileActionFailure(.follow(true)).spoken, L("フォローできませんでした", "Couldn't follow"))
        XCTAssertEqual(ProfileActionFailure(.follow(true), reason: "わけ").spoken,
                       L("フォローできませんでした。わけ", "Couldn't follow. わけ"))
    }

    /// 人のページの中身: ブロック中は「写真はまだありません」と言わない。写真を読めなかった回、読んでいる間でも先にブロック中と言う
    func testUserProfileContent() {
        func content(error: String? = nil, blocked: Bool = false, count: ProfileLine.PhotoCount = .loaded(3),
                     fetched: Int = 3, shown: Int = 3) -> UserProfileContent {
            .resolve(errorMessage: error, isBlocked: blocked, photoCount: count, fetched: fetched, shown: shown)
        }
        XCTAssertEqual(content(), .photos)
        XCTAssertEqual(content(blocked: true), .blocked)
        XCTAssertEqual(content(blocked: true, count: .pending, fetched: 0, shown: 0), .blocked)
        XCTAssertEqual(content(blocked: true, count: .failed, fetched: 0, shown: 0), .blocked)
        XCTAssertEqual(content(error: "x", blocked: true), .error("x"))
        XCTAssertEqual(content(count: .failed, fetched: 0, shown: 0), .photosFailed)
        XCTAssertEqual(content(count: .pending, fetched: 0, shown: 0), .loading)
        XCTAssertEqual(content(count: .loaded(0), fetched: 0, shown: 0), .empty)
        XCTAssertEqual(content(shown: 0), .empty, "全部通報した頁が白紙になる")
    }

    /// 🔴 **前の人のピン留めを、次の人の画面に書かない**（2026-10-17）。
    /// 重なった2枚は、先の答えが後から着いてあとの留めを消さない（1本ずつ送る）
    func testPinAnswerForThePreviousViewerIsDropped() async {
        prepare()
        let gate = Gate(holds: 1)
        StubProtocol.respondInOrder([
            (status: 200, body: #"{"pinnedPhotoIds":["a1"]}"#),
            (status: 200, body: #"{"pinnedPhotoIds":["a1","b1"]}"#),
        ])
        let model = MyPageViewModel(api: api(gates: PathGates(["PUT /user/profile": gate])))
        model.forgetPhotos(for: "a")
        let first = Task { await model.setPinned("a1", pinned: true) }
        await gate.untilWaiting()
        let second = Task { await model.setPinned("b1", pinned: true) }
        for _ in 0..<20 { await Task.yield() }
        let arrived = await gate.arrived
        XCTAssertEqual(arrived, 1, "1本目の途中に2本目も送り始めた")
        model.forgetPhotos(for: "b")
        await gate.open()
        await first.value
        await second.value
        XCTAssertEqual(model.pinnedIds, [], "前の人のピン留めを次の人の画面に書いた")
        XCTAssertNil(model.actionMessage)

        StubProtocol.reset()
        StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"pinnedPhotoIds":["b1"]}"#)
        await model.setPinned("b1", pinned: true)
        XCTAssertEqual(model.pinnedIds, ["b1"], "いまの人のピン留めまで捨てた")
    }

    /// 🔴 **マイページを読み直している間に留めても、元の並びへ戻さない。** 読んだプロフィールは留める前のもの
    func testPinDuringReloadIsKept() async {
        prepare()
        let photos = #"[{"id":"p1","src":"/uploads/p1.jpg","userId":"a"},{"id":"p2","src":"/uploads/p2.jpg","userId":"a"}]"#
        StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"userId":"a","pinnedPhotoIds":[]}"#)
        StubProtocol.respond(path: "/user/photos", status: 200, body: photos)
        let gate = Gate(holds: 1)
        let model = MyPageViewModel(api: api(gates: PathGates(["GET /user/photos": gate])))
        model.forgetPhotos(for: "a")
        let loading = Task { await model.load() }
        await gate.untilWaiting()
        // 留める前のプロフィールが届いた
        for _ in 0..<400 where model.profile == nil { try? await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertNotNil(model.profile, "下ごしらえ: プロフィールが届かない")
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"userId":"a","pinnedPhotoIds":["p2"]}"#)
        StubProtocol.respond(path: "/user/photos", status: 200, body: photos)
        await model.setPinned("p2", pinned: true)
        XCTAssertEqual(model.pinnedIds, ["p2"])
        await gate.open()
        await loading.value
        XCTAssertEqual(model.pinnedIds, ["p2"], "読み直しがピン留めを元に戻した")
        XCTAssertEqual(model.photos.map(\.id), ["p2", "p1"])
        // 次の読み直しはサーバーの答えに従う
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"userId":"a","pinnedPhotoIds":[]}"#)
        StubProtocol.respond(path: "/user/photos", status: 200, body: photos)
        await model.load()
        XCTAssertEqual(model.pinnedIds, [])
    }

    /// 読み直しの途中で並べ替えたら、並べる前の答えで元の順に戻さない（`PhotoArrange`）
    func testOrderDuringReloadIsKept() async {
        prepare()
        let photos = #"[{"id":"p1","src":"/1","createdAt":"2026-01-02T00:00:00.000Z","userId":"a"},{"id":"p2","src":"/2","createdAt":"2026-01-01T00:00:00.000Z","userId":"a"}]"#
        servePhotos(photos)
        let model = MyPageViewModel(api: api())
        await model.load(for: "a")
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"userId":"a"}"#)
        StubProtocol.respond(path: "/user/photos", status: 200, body: photos, delay: 0.5)
        let loading = Task { await model.load() }
        for _ in 0..<400 where !StubProtocol.requests.contains("GET /user/photos") { try? await Task.sleep(nanoseconds: 2_000_000) }
        var arrange = PhotoArrange(profile: model.photos, pinned: [])
        arrange.move("p2", to: 0)
        model.applyOrder(arrange.changes)
        await loading.value
        XCTAssertEqual(model.photos.map(\.id), ["p2", "p1"], "読み直しが並べる前の順に戻した")
        // 次の読み直しはサーバーの答えに従う
        servePhotos(photos)
        await model.load()
        XCTAssertEqual(model.photos.map(\.id), ["p1", "p2"])
    }

    /// 🔴 **ストーリーの輪: 先に始めた読み込みが後から着いても、後の読み込みの結果を戻さない。**
    /// 人が替わった直後は読み直しが2本同時に走り、前の人のブロックの集合で絞った先の回が
    /// 後から着くと、次の人がブロックした人の輪が並んだままになっていた
    func testStoriesOlderLoadDoesNotOverwriteANewerOne() async {
        prepare()
        let gate = Gate(holds: 1)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 api: api(gates: PathGates(["/stories": gate])))
        let model = StoriesViewModel()
        let story = #"{"id":"s1","src":"https://x/s1.jpg","userId":"blocked"}"#
        StubProtocol.respond(path: "/stories", status: 200, body: "[\(story)]")

        // 先の回（前の人の集合＝何もブロックしていない）は応答の前で止まる
        let older = Task { await model.load(environment: env, viewerId: "b") }
        await gate.untilWaiting()
        // 後の回（次の人の集合）は通って、ブロックした人の輪を落とす
        await model.load(environment: env, viewerId: "b", blockedUserIds: ["blocked"])
        XCTAssertEqual(model.stories.map(\.id), [])

        await gate.open()
        await older.value
        XCTAssertEqual(model.stories.map(\.id), [], "先に始めた回の結果で、ブロックした人の輪が戻った")
    }

    // MARK: - ホームの一覧の読み込みが重なったとき（バグ探し 2026-10-03）

    private let homePublic = #"[{"id":"pub","src":"https://x/p.jpg","createdAt":"2026-01-02T00:00:00Z","userId":"u1"}]"#

    private func homeRestricted(_ id: String) -> String {
        #"[{"id":"\#(id)","src":"https://x/\#(id).jpg","createdAt":"2026-02-02T00:00:00Z","userId":"u2","visibility":"followers"}]"#
    }

    /// 限定公開の口（`/restricted`）を `gate` で止められるホーム。静的 JSON は即座に答える
    private func homeModel(gate: Gate, restricted: String) async -> GalleryViewModel {
        prepare()
        let api = api(gates: PathGates(["/restricted": gate]))
        let service = PublicGalleryService(
            url: URL(string: "https://site.example.test/app/data/photos.json")!,
            session: session,
            snapshot: PhotoSnapshotStore(fileName: UUID().uuidString))
        await service.setRestrictedLoader { try await api.authorized(.get, "/restricted", as: [Photo].self) }
        answerHome(restricted: restricted)
        return GalleryViewModel(gallery: service)
    }

    /// 限定公開の口の答えを差し替える（止めている要求は、開けたときにこの答えを受け取る）
    private func answerHome(restricted id: String) {
        StubProtocol.reset()
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: homePublic)
        StubProtocol.respond(path: "/restricted", status: 200, body: homeRestricted(id))
    }

    private func homeIds(_ model: GalleryViewModel) -> [String]? {
        guard case .loaded(let photos) = model.state else { return nil }
        return photos.map(\.id).sorted()
    }

    /// 🔴 **先に始めた読み込みが後から着いても、後の読み込みの結果を戻さない。**
    /// ホームの `load` は `.task`・引き下げ・限定公開の口の入れ替え・ブロックから重なって走り、
    /// 先に始めた回の古い一覧が後の回の一覧を上書きしていた
    func testGalleryOlderLoadDoesNotOverwriteANewerOne() async {
        let gate = Gate(holds: 1)
        let model = await homeModel(gate: gate, restricted: "newer")
        // 先の回は限定公開の要求の手前で止まる
        let older = Task { await model.load() }
        await gate.untilWaiting()
        // 後の回は通って、新しい一覧を書く
        await model.load(force: true)
        XCTAssertEqual(homeIds(model), ["newer", "pub"])

        // 先の回は、後から古い一覧を受け取る
        answerHome(restricted: "older")
        await gate.open()
        await older.value
        XCTAssertEqual(homeIds(model), ["newer", "pub"], "先に始めた回の古い一覧で、後の回の一覧を戻した")
    }

    /// 🔴 **後の回が取り消されて何も書かなかったら、先の回の答えを書く。** 「最後に始めた回だけ」
    /// だと、後の回（詳細を開いて取り消された `.task` など）が書かないまま先の回まで捨て、
    /// 古い一覧が残っていた
    func testGalleryEarlierLoadWritesWhenTheLaterOneWasCancelled() async {
        let gate = Gate(holds: 1, skip: 1)
        let model = await homeModel(gate: gate, restricted: "old")
        await model.load()
        XCTAssertEqual(homeIds(model), ["old", "pub"], "前提: 一覧を出している")

        answerHome(restricted: "new")
        // 先の回（引き下げ）は限定公開の要求の手前で止まる
        let earlier = Task { await model.load(force: true) }
        await gate.untilWaiting(2)
        // 後の回は取り消され、出している一覧を残して何も書かない（`keepsShownFeed`）
        let later = Task { await model.load(force: true) }
        later.cancel()
        await later.value
        XCTAssertEqual(homeIds(model), ["old", "pub"])

        await gate.open()
        await earlier.value
        XCTAssertEqual(homeIds(model), ["new", "pub"], "後の回が何も書かなかったのに、先の回の答えを捨てた")
    }

    /// 🔴 **引き下げの答えを待つ間に、force なしの回が控えから即座に返っても、引き下げの新しい
    /// 答えが負けない。** force なしの回は番号が新しくても中身は控え（引き下げより古い）
    func testGalleryRefreshIsNotBeatenByACachedLoad() async {
        let gate = Gate(holds: 1, skip: 1)
        let model = await homeModel(gate: gate, restricted: "old")
        await model.load()
        XCTAssertEqual(homeIds(model), ["old", "pub"], "前提: 一覧を出している（控えにも入った）")

        answerHome(restricted: "new")
        let refresh = Task { await model.load(force: true) }
        await gate.untilWaiting(2)
        // 引き下げを待つ間に、force なしの回が控えから即座に返る
        await model.load()
        XCTAssertEqual(homeIds(model), ["old", "pub"])

        await gate.open()
        await refresh.value
        XCTAssertEqual(homeIds(model), ["new", "pub"], "引き下げの新しい答えが、控えから返った回に負けた")
    }

    /// 読めた回だけ、列にだれかいたかを覚える（次に開いたときの読み込み中の形・`StoriesRow.lead`）
    func testStoriesRememberWhetherAnyoneWasThere() async throws {
        prepare()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "story-row-\(UUID().uuidString)"))
        let model = StoriesViewModel(rowMemory: StoryRowMemory(defaults: defaults))
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), api: api(gates: PathGates([:])))
        StubProtocol.respond(path: "/stories", status: 200, body: #"[{"id":"s1","src":"https://x/s1.jpg","userId":"f"}]"#)
        await model.load(environment: env, viewerId: "b")
        XCTAssertTrue(model.hadRings(for: "b"))
        XCTAssertFalse(model.hadRings(for: "c"), "別の人の覚えになっている")
        // 読めなかった回は覚えを変えない
        StubProtocol.reset()
        StubProtocol.respond(path: "/stories", status: 500, body: #"{"error":"x"}"#)
        await model.load(environment: env, viewerId: "b")
        XCTAssertTrue(model.hadRings(for: "b"))
        StubProtocol.reset()
        StubProtocol.respond(path: "/stories", status: 200, body: "[]")
        await model.load(environment: env, viewerId: "b")
        XCTAssertFalse(model.hadRings(for: "b"), "だれもいなくなったのに、次も輪の高さを取る")
    }

    /// **後の回が取れなかったときは、先の回で取れた一覧を捨てない**（3dbf727 のレビュー）。
    /// 番号だけで捨てていたので、後の回が圏外で落ちると輪が空のまま残った。
    /// 先の回の答えは、最後に頼まれたブロックの集合で絞る
    func testStoriesKeepAnEarlierLoadWhenTheLaterOneFails() async {
        prepare()
        let gate = Gate(holds: 1)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 api: api(gates: PathGates(["/stories": gate])))
        let model = StoriesViewModel()
        StubProtocol.respond(path: "/stories", status: 500, body: #"{"error":"x"}"#)

        let older = Task { await model.load(environment: env, viewerId: "b") }
        await gate.untilWaiting()
        await model.load(environment: env, viewerId: "b", blockedUserIds: ["blocked"])

        StubProtocol.reset()
        StubProtocol.respond(path: "/stories", status: 200, body: #"""
            [{"id":"s1","src":"https://x/s1.jpg","userId":"u"},
             {"id":"s2","src":"https://x/s2.jpg","userId":"blocked"}]
            """#)
        await gate.open()
        await older.value
        XCTAssertEqual(model.stories.map(\.id), ["s1"], "取れた一覧を捨てた・前の集合で絞った")
    }

    /// 🔴 **人のページ: 自分のフォロー一覧が取れなかった回に、押したら送る前に取り直す。**
    /// 取れなかった回は「フォローする」のまま出ていて、フォロー中の人に follow を送り直していた
    /// （写真の詳細は `followLookupFailed` で直してあった）
    func testProfileFollowWhenLookupFailedChecksBeforeSending() async {
        prepare()
        StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
        StubProtocol.respond(path: "/users/u1/follow", status: 200, body: #"{"followers":3,"following":1}"#)
        StubProtocol.respond(path: "/user/following", status: 500, body: #"{"error":"x"}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: "[]")
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 gallery: PublicGalleryService(
                                    url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                    session: session,
                                    snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)),
                                 api: api())
        let model = UserProfileViewModel()
        await model.load(userId: "u1", environment: env, viewerId: "me")
        XCTAssertFalse(model.isFollowing)

        // 取り直すとフォロー中だった
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/following", status: 200, body: #"{"userIds":["u1"]}"#)
        await model.toggleFollow(userId: "u1", environment: env)
        XCTAssertFalse(StubProtocol.requests.contains { $0.hasPrefix("POST ") },
                       "フォロー中の人に follow を送り直している: \(StubProtocol.requests)")
        XCTAssertTrue(model.isFollowing)

        // 取り直しも取れなければ、送らずに知らせる
        let other = UserProfileViewModel()
        StubProtocol.reset()
        StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
        StubProtocol.respond(path: "/users/u1/follow", status: 200, body: #"{"followers":3,"following":1}"#)
        StubProtocol.respond(path: "/user/following", status: 500, body: #"{"error":"x"}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: "[]")
        await other.load(userId: "u1", environment: env, viewerId: "me")
        await other.toggleFollow(userId: "u1", environment: env)
        XCTAssertFalse(StubProtocol.requests.contains { $0.hasPrefix("POST ") }, "分からないまま送っている")
        XCTAssertEqual(other.actionFailure?.action, .follow(true), "もう一度の向きが違う")
    }

    /// **「フォロー中」を外すときは、分からない回でも外す。** 読み直しで一覧だけ取れなかった回に、
    /// 取り直した結果で向きを決め直していたので、外そうとして何も送られない（まだフォロー中）・
    /// 逆向きに follow を送る（別の端末で外していた）が起きた（4e49005 のレビュー）
    func testProfileUnfollowWhenLookupFailedStillUnfollows() async {
        prepare()
        func routes(following: (Int, String)) {
            StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
            StubProtocol.respond(path: "/users/u1/follow", status: 200, body: #"{"followers":3,"following":1}"#)
            StubProtocol.respond(path: "/user/following", status: following.0, body: following.1)
            StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: "[]")
        }
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 gallery: PublicGalleryService(
                                    url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                    session: session,
                                    snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)),
                                 api: api())
        for serverSays in [#"{"userIds":["u1"]}"#, #"{"userIds":[]}"#] {
            let model = UserProfileViewModel()
            StubProtocol.reset()
            routes(following: (200, #"{"userIds":["u1"]}"#))
            await model.load(userId: "u1", environment: env, viewerId: "me")
            XCTAssertTrue(model.isFollowing)
            // 読み直しで一覧だけ取れない（「フォロー中」のまま分からなくなる）
            StubProtocol.reset()
            routes(following: (500, #"{"error":"x"}"#))
            await model.load(userId: "u1", environment: env, viewerId: "me")
            XCTAssertTrue(model.isFollowing)

            // 「外す」を選ぶ。取り直しがどう答えても外す
            StubProtocol.reset()
            StubProtocol.respond(path: "/users/u1/follow", status: 200, body: #"{"following":false,"followers":2}"#)
            StubProtocol.respond(path: "/user/following", status: 200, body: serverSays)
            await model.toggleFollow(userId: "u1", environment: env)
            XCTAssertTrue(StubProtocol.requests.contains("DELETE /users/u1/follow"),
                          "外すのに DELETE を送っていない: \(StubProtocol.requests)")
            XCTAssertFalse(StubProtocol.requests.contains { $0.hasPrefix("POST ") }, "外すのに follow を送った")
            XCTAssertFalse(model.isFollowing)

            // 外したあとは状態が分かっている。一覧がまだ取れなくても、フォローし直せる（d556af1 のレビュー）
            StubProtocol.reset()
            StubProtocol.respond(path: "/users/u1/follow", status: 200, body: #"{"following":true,"followers":3}"#)
            StubProtocol.respond(path: "/user/following", status: 500, body: #"{"error":"x"}"#)
            await model.toggleFollow(userId: "u1", environment: env)
            XCTAssertEqual(StubProtocol.requests, ["POST /users/u1/follow"])
            XCTAssertTrue(model.isFollowing)
        }
    }

    /// **向きは押した時点で決める。** 外すの確認が出ている間に読み込みが「もう外れていた」を
    /// 書いても、「外す」を選んだら follow を送らない（d556af1 のレビュー）
    func testProfileFollowSendsThePressedDirection() async {
        prepare()
        StubProtocol.respond(path: "/users/u1/follow", status: 200, body: #"{"following":false,"followers":2}"#)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), api: api())
        let model = UserProfileViewModel()
        XCTAssertFalse(model.isFollowing)   // 読み込みが「外れていた」と書いた後の姿
        await model.toggleFollow(userId: "u1", environment: env, follow: false)
        XCTAssertEqual(StubProtocol.requests, ["DELETE /users/u1/follow"])
    }

    /// 🔴 **送っている間にもう一度押しても、2本目を送らない**（2026-10-16）。
    /// `disabled` は描き直しの後にしか効かず、素早い2回で2本走っていた
    func testProfileFollowSecondPressWhileSendingIsIgnored() async {
        prepare()
        let gate = Gate(holds: 1)
        StubProtocol.respond(path: "/users/u1/follow", status: 200, body: #"{"following":false,"followers":2}"#)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 api: api(gates: PathGates(["DELETE /users/u1/follow": gate])))
        let model = UserProfileViewModel()
        let first = Task { await model.toggleFollow(userId: "u1", environment: env, follow: false) }
        await gate.untilWaiting()
        XCTAssertTrue(model.isWorking, "前提: 1本目を送っている")
        await model.toggleFollow(userId: "u1", environment: env, follow: false)
        await gate.open()
        await first.value
        XCTAssertEqual(StubProtocol.requests, ["DELETE /users/u1/follow"], "送っている間の2回目も送った")
        XCTAssertFalse(model.isWorking)
    }

    /// 🔴 **お知らせのフォローバックも、送っている間の2回目は送らない**（2026-10-17）。
    /// ボタンの `disabled` は描き直しの後にしか効かず、先に終わった方（送らなかった方）が
    /// 印を下ろすと、1回目の送信中にまた押せた。別の相手は止めない。終わったあとはもう一度送れる
    func testFollowBackSecondPressWhileSendingIsIgnored() async {
        prepare()
        let gate = Gate(holds: 1)
        StubProtocol.respond(path: "/users/u1/follow", status: 200, body: #"{"following":true,"followers":2}"#)
        StubProtocol.respond(path: "/users/u2/follow", status: 200, body: #"{"following":true,"followers":1}"#)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 api: api(gates: PathGates(["POST /users/u1/follow": gate])))
        let model = NotificationsViewModel()
        let first = Task { await model.followBack("u1", environment: env) }
        await gate.untilWaiting()
        XCTAssertTrue(model.followBackSending.contains("u1"), "前提: 1本目を送っている")
        // 1本目はまだ門の手前（要求の記録の前）にいる。2回目で増えていないことだけ見る
        let u1WhileSending = StubProtocol.requests.filter { $0.contains("/users/u1/") }.count
        await model.followBack("u1", environment: env)
        XCTAssertEqual(StubProtocol.requests.filter { $0.contains("/users/u1/") }.count, u1WhileSending,
                       "同じ相手の2回目も送った")
        await model.followBack("u2", environment: env)
        XCTAssertTrue(StubProtocol.requests.contains("POST /users/u2/follow"), "別の相手まで止めた")
        await gate.open()
        await first.value
        XCTAssertEqual(StubProtocol.requests.filter { $0.contains("/users/u1/") }, ["POST /users/u1/follow"])
        XCTAssertTrue(model.followBackSending.isEmpty, "終わったあとも送り中のまま")

        StubProtocol.reset()
        StubProtocol.respond(path: "/users/u1/follow", status: 200, body: #"{"following":true,"followers":2}"#)
        await model.followBack("u1", environment: env)
        XCTAssertEqual(StubProtocol.requests, ["POST /users/u1/follow"], "終わったあとに送り直せない")
        XCTAssertTrue(model.followBackSending.isEmpty)
    }

    /// フォローバックできなかった訳は、押した相手にだけ付く（その行の下に出す）。押し直して通れば消え、
    /// 人が替わっても残らない
    func testFollowBackFailureBelongsToThePressedPerson() async {
        prepare()
        StubProtocol.respond(path: "/users/u1/follow", status: 500, body: #"{"error":"フォローの上限です"}"#)
        StubProtocol.respond(path: "/users/u2/follow", status: 200, body: #"{"following":true,"followers":1}"#)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), api: api())
        let model = NotificationsViewModel()
        await model.followBack("u1", environment: env)
        await model.followBack("u2", environment: env)
        XCTAssertEqual(Array(model.followBackErrors.keys), ["u1"])
        StubProtocol.reset()
        StubProtocol.respond(path: "/users/u1/follow", status: 200, body: #"{"following":true,"followers":2}"#)
        await model.followBack("u1", environment: env)
        XCTAssertTrue(model.followBackErrors.isEmpty, "通ったのに失敗の文が残っている")
        StubProtocol.reset()
        StubProtocol.respond(path: "/users/u1/follow", status: 500, body: "{}")
        await model.followBack("u1", environment: env)
        XCTAssertNotNil(model.followBackErrors["u1"])
        model.forget()
        XCTAssertTrue(model.followBackErrors.isEmpty, "前の人の失敗が残っている")
    }

    /// お知らせを読み直せたら、前のフォローの失敗は消える。読み直せなかった回は残す
    func testFollowBackFailureClearsWhenTheListReloads() async {
        prepare()
        StubProtocol.respond(path: "/users/u1/follow", status: 500, body: "{}")
        StubProtocol.respond(path: "/user/notifications", status: 500, body: "{}")
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), api: api())
        let model = NotificationsViewModel()
        await model.followBack("u1", environment: env)
        _ = await model.load(environment: env, viewerId: "me", refreshing: true)
        XCTAssertNotNil(model.followBackErrors["u1"], "読み直せなかったのに失敗の文が消えた")
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/notifications", status: 200, body: #"{"items":[],"unread":0}"#)
        _ = await model.load(environment: env, viewerId: "me", refreshing: true)
        XCTAssertTrue(model.followBackErrors.isEmpty, "読み直せたのに失敗の文が残っている")
    }

    /// 読み直したあとに残す失敗（お知らせとフォロー一覧で同じ）: 送っている人と、待っている間に出た失敗だけ
    func testFollowFailureAfterReload() {
        let before = ["old": "x", "sending": "x", "again": "x"]
        let now = before.merging(["again": "y", "new": "x"]) { $1 }
        XCTAssertEqual(FollowFailure.afterReload(now, before: before, sending: ["sending"]),
                       ["sending": "x", "again": "y", "new": "x"])
        XCTAssertEqual(FollowFailure.afterReload(before, before: before, sending: []), [:])
    }

    /// 取り消された回は失敗と言わない。訳の分かる失敗はその文、分からない失敗は向きに合わせた文
    func testFollowFailureMessage() async {
        XCTAssertNil(FollowFailure.message(CancellationError(), wanted: true))
        XCTAssertEqual(FollowFailure.message(APIError.unreachable, wanted: true), Labels.Common.unreachable)
        struct Plain: Error {}
        XCTAssertEqual(FollowFailure.message(Plain(), wanted: false), Labels.Common.followFailed(wanted: false))
    }

    /// **送っている間に見ている人が替わったら、前の人の答えを書かない。**
    /// 書くと前の人の「フォロー中」が次の人の画面に出て、次の人の読み込みも直さなかった
    func testProfileFollowAnswerForThePreviousViewerIsDropped() async {
        prepare()
        let gate = Gate(holds: 1)
        // フォローの答えは FollowStats としては読めない（数は取れなかった扱い）——同じ道を分けないため
        StubProtocol.respond(path: "/users/u1/follow", status: 200, body: #"{"following":true,"followers":3}"#)
        StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
        StubProtocol.respond(path: "/user/following", status: 200, body: #"{"userIds":[]}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: "[]")
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 gallery: PublicGalleryService(
                                    url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                    session: session,
                                    snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)),
                                 api: api(gates: PathGates(["POST /users/u1/follow": gate])))
        let model = UserProfileViewModel()
        await model.load(userId: "u1", environment: env, viewerId: "a")

        let sending = Task { await model.toggleFollow(userId: "u1", environment: env, follow: true) }
        await gate.untilWaiting()
        // 次の人の読み込みでは一覧が取れない（「フォロー中か」を書かない回）
        StubProtocol.reset()
        StubProtocol.respond(path: "/users/u1/follow", status: 200, body: #"{"following":true,"followers":3}"#)
        StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
        StubProtocol.respond(path: "/user/following", status: 500, body: #"{"error":"x"}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: "[]")
        await model.load(userId: "u1", environment: env, viewerId: "b")
        await gate.open()
        await sending.value
        XCTAssertFalse(model.isFollowing, "前の人のフォローの答えを次の人の画面に書いた")

        // 前の人が押したフォローの**失敗**も、次の人の画面に出さない（41d4ad1 のレビュー）
        let failGate = Gate(holds: 1)
        let failEnv = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                     gallery: env.gallery,
                                     api: api(gates: PathGates(["POST /users/u1/follow": failGate])))
        // 押したときの取り直しは通る（まだフォローしていない）
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/following", status: 200, body: #"{"userIds":[]}"#)
        StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: "[]")
        StubProtocol.respond(path: "/users/u1/follow", status: 500, body: #"{"error":"x"}"#)
        let failing = Task { await model.toggleFollow(userId: "u1", environment: failEnv, follow: true) }
        await failGate.untilWaiting()
        await model.load(userId: "u1", environment: failEnv, viewerId: "c")
        await failGate.open()
        await failing.value
        XCTAssertNil(model.actionFailure, "前の人の失敗を次の人の画面に出した")
    }

    /// **押したときの取り直しの失敗も、次の人の画面に出さない**（16ba877 のレビュー）
    func testProfileRecheckFailureForThePreviousViewerIsDropped() async {
        prepare()
        // 1回目（最初の読み込み）は通し、2回目（押したときの取り直し）を止める
        let gate = Gate(holds: 1, skip: 1)
        StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
        StubProtocol.respond(path: "/user/following", status: 500, body: #"{"error":"x"}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: "[]")
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 gallery: PublicGalleryService(
                                    url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                    session: session,
                                    snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)),
                                 api: api(gates: PathGates(["GET /user/following": gate])))
        let model = UserProfileViewModel()
        await model.load(userId: "u1", environment: env, viewerId: "a")   // 分からない

        let pressing = Task { await model.toggleFollow(userId: "u1", environment: env, follow: true) }
        await gate.untilWaiting(2)
        await model.load(userId: "u1", environment: env, viewerId: "b")
        await gate.open()
        await pressing.value
        XCTAssertNil(model.actionFailure, "前の人の取り直しの失敗を次の人の画面に出した")
        XCTAssertFalse(StubProtocol.requests.contains { $0.hasPrefix("POST ") })
    }

    /// **空の名前で作る・名前を変えるを押したら、黙らずに理由を出す。** アラートが閉じて
    /// 何も起きず、名前も変わらないままだった（送りはしない）
    func testAlbumBlankNameSaysWhy() async {
        prepare()
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 gallery: PublicGalleryService(
                                    url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                    session: session,
                                    snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)),
                                 api: api())
        let model = AlbumsViewModel()
        await model.create(title: "   ", environment: env)
        XCTAssertEqual(model.notice, AlbumsViewModel.nameRequired)
        // 名前を変える側は別の画面で見る（作る側の知らせが4秒残るので、同じ画面だと
        // 名前を変える側の直しを外しても通ってしまう——02dad7b のレビュー）
        let renaming = AlbumsViewModel()
        await renaming.rename("a1", title: "", environment: env)
        XCTAssertEqual(renaming.notice, AlbumsViewModel.nameRequired)
        XCTAssertEqual(StubProtocol.requestCount, 0, "空の名前を送っている")
    }

    /// 🔴 **アルバムを作るのを二度押ししても、1つしか作らない**（2026-10-21・`createInvite` と同じ守り）。
    /// 送っている間は `isCreating` が立ち、画面は「アルバムを作る」を止めて輪を出す
    func testAlbumCreateTwiceSendsOnce() async {
        prepare()
        // 1回目だけ止める（守りが外れて2回目が通信しに来ても、止めずに通して落とす・固まらせない）
        let gate = Gate(holds: 1)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 gallery: PublicGalleryService(
                                    url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                    session: session,
                                    snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)),
                                 api: api(gates: PathGates(["POST /albums": gate])))
        StubProtocol.respond(path: "/albums", status: 200, body: #"{"album":{"id":"a1","title":"冬"}}"#)
        let model = AlbumsViewModel()
        let first = Task { await model.create(title: "冬", environment: env) }
        await gate.untilWaiting()
        XCTAssertTrue(model.isCreating, "送っている間の印が立っていない")
        await model.create(title: "冬", environment: env)
        await gate.open()
        await first.value
        XCTAssertEqual(StubProtocol.requests.filter { $0.hasPrefix("POST ") }.count, 1, "二度押しで2つ作っている")
        XCTAssertFalse(model.isCreating)
        XCTAssertEqual(model.albums.map(\.id), ["a1"])
    }

    /// 🔴 **押した人が替わったら、フォローの答えを書かない。** 圏外寸前でフォローを押し、
    /// 答えが返る前にログアウトして別の人で入り直すと、前の人の「フォロー中」と
    /// 数が次の人の画面に残っていた（押すと、フォローしていない相手を外す確認が出た）
    func testFollowAnswerForPreviousViewerIsDropped() async {
        prepare()
        StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: "[]")
        StubProtocol.respond(path: "/users/u1/follow", status: 200,
                             body: #"{"following":true,"followers":5}"#)
        // 自分のフォロー一覧は取れる（取れないと「分からない」になり、押したときに取り直す——
        // その筋は testProfileFollowWhenLookupFailedChecksBeforeSending が見る）
        StubProtocol.respond(path: "/user/following", status: 200, body: #"{"userIds":[]}"#)
        // フォローの送信（POST）だけ止める。数え札（GET 同じ道）は止めない
        let gate = Gate()
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 gallery: PublicGalleryService(
                                    url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                    session: session,
                                    snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)),
                                 api: api(gates: PathGates(["POST /users/u1/follow": gate])))
        let model = UserProfileViewModel()
        await model.load(userId: "u1", environment: env, viewerId: "a")
        let follow = Task { await model.toggleFollow(userId: "u1", environment: env) }
        await gate.untilWaiting()
        // 答えが返る前に、別の人で入り直した
        await model.load(userId: "u1", environment: env, viewerId: "b")
        await gate.open()
        await follow.value
        XCTAssertFalse(model.isFollowing, "前の人のフォローの答えを次の人の画面に書いている")
        XCTAssertNotEqual(model.followers, 5)
    }

    /// **まだ何も出していない初回が取り消された回は、今までどおり失敗を書く**（c408c05 のレビュー）。
    /// 書かずに戻ると、読み込み中の丸のまま引き下げも再試行も効かない画面が残る
    func testGalleryFirstLoadCancelledDoesNotStayLoading() async {
        prepare()
        StubProtocol.fail(with: URLError(.cancelled))
        let model = GalleryViewModel(gallery: PublicGalleryService(
            url: URL(string: "https://site.example.test/app/data/photos.json")!,
            session: session,
            snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)
        ))
        let task = Task { await model.load() }
        task.cancel()
        await task.value
        guard case .failed = model.state else { return XCTFail("読み込み中のまま残している") }
    }

    /// 人のページも同じ。見出しの無い画面に「まだありません」を出さない（c408c05 のレビュー）
    func testProfileFirstLoadCancelledShowsFailure() async {
        prepare()
        StubProtocol.fail(with: URLError(.cancelled))
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 gallery: PublicGalleryService(
                                    url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                    session: session,
                                    snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)),
                                 api: api())
        let model = UserProfileViewModel()
        let task = Task { await model.load(userId: "u1", environment: env, viewerId: nil) }
        task.cancel()
        await task.value
        XCTAssertNotNil(model.errorMessage, "取れていないのに失敗を出していない")
    }

    /// 圏外は「読み込めませんでした」を出す（例外を投げっぱなしにしない）。
    func testGalleryShowsMessageWhenOffline() async {
        prepare()
        StubProtocol.fail(with: URLError(.notConnectedToInternet))
        let model = GalleryViewModel(gallery: PublicGalleryService(
            url: URL(string: "https://site.example.test/app/data/photos.json")!,
            session: session,
            snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)
        ))
        await model.load()
        guard case .failed(let message) = model.state else { return XCTFail("状態が違う") }
        XCTAssertFalse(message.isEmpty)
    }

    /// **ブロックしたら、探す画面からもすぐ消える。**
    ///
    /// `loadPhotos` は `guard allPhotos.isEmpty` で一度しか読まない作りなので、
    /// 読み直す口（`reloadPhotos`）が無いと、ブロックした相手の写真が
    /// 検索結果に残り続けた（アプリを閉じるまで消えない）。
    ///
    /// **要求の回数では見ない。** `PublicGalleryService` は短い間 控えを
    /// 使い回すので、読み直しても往復は起きないことがある。見るべきは
    /// 「消えたかどうか」。
    func testSearchDropsBlockedPhotosAfterReload() async {
        let blocked = """
        [{"id":"a","src":"https://x/a.jpg","userId":"u1","location":"パリ"},
         {"id":"b","src":"https://x/b.jpg","userId":"u2","location":"パリ"}]
        """
        let service = gallery(blocked)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: service)
        let model = SearchViewModel()

        await model.loadPhotos(environment: env, epoch: 0)
        await model.search("パリ", environment: env)
        XCTAssertEqual(model.shown.count, 2, "下ごしらえが効いていない")

        await service.setHidden(ModerationSnapshot(blocked: ["u2"], reported: []))
        await model.reloadPhotos(environment: env)
        await model.search("パリ", environment: env)

        XCTAssertEqual(model.shown.map(\.id), ["a"],
                       "ブロックした相手の写真が検索結果に残っている")
    }

    /// 人の検索: 別の語に打ち替えたら、返事を待つ間も前の語の人を出さない（札 #695）。同じ語の読み直しでは残す
    func testPeopleSearchClearsPreviousQueryPeopleWhileWaiting() async throws {
        let kyoto = try JSONDecoder.api.decode(UserProfile.self, from: Data(#"{"userId":"u-kyoto","displayName":"kyoto"}"#.utf8))
        let model = SearchViewModel()
        await model.search("kyoto", debounce: .zero) { _ in [kyoto] }
        for _ in 0..<50 where model.users.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(model.users.map(\.userId), ["u-kyoto"], "前提")
        // 同じ語の読み直し（通報・ブロックの後）: 返事を待つ間も今の一覧を残す
        await model.search("kyoto", debounce: .seconds(30)) { _ in [] }
        XCTAssertEqual(model.users.map(\.userId), ["u-kyoto"], "同じ語の読み直しで一覧が消えた")
        // 別の語: 返事を待つ間（30秒の待ち）に前の語の人を出さない
        await model.search("hakone", debounce: .seconds(30)) { _ in [] }
        XCTAssertTrue(model.users.isEmpty, "別の語に打ち替えたのに、前の語の人が出たまま")
        XCTAssertTrue(model.isSearching)
    }

    /// 🔴 **戻った瞬間に手元を写しで絞る**（通信なし）。読み直し待ちのフラッシュを止める
    func testSearchApplyHiddenDropsBlockedWithoutReload() async {
        let service = gallery("""
        [{"id":"a","src":"https://x/a.jpg","userId":"u1","location":"パリ"},
         {"id":"b","src":"https://x/b.jpg","userId":"u2","location":"パリ"}]
        """)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: service)
        let model = SearchViewModel()
        await model.loadPhotos(environment: env, epoch: 0)
        await model.search("パリ", environment: env)
        XCTAssertEqual(model.shown.count, 2, "前提")

        model.applyHidden(ModerationSnapshot(blocked: ["u2"], reported: []))
        await model.search("パリ", environment: env)
        XCTAssertEqual(model.shown.map(\.id), ["a"], "applyHidden してもブロックした人の写真が残る")
    }

    /// 「時間帯で探す」の札の写真（2026-12-04）。写真の一覧が届いたら、主スレッドの外で時間帯ごとに1枚選ぶ。
    /// 🔴 一覧から消えた写真（ブロックした人）は、選び直しを待たずにすぐ外す
    func testSearchDayPartCoversFollowThePhotoList() async throws {
        let service = gallery("""
        [{"id":"a","src":"https://x/a.jpg","userId":"u1","likes":1,"exif":{"dateTimeOriginal":"2026:10:01 06:00:00"}},
         {"id":"b","src":"https://x/b.jpg","userId":"u2","likes":5,"exif":{"dateTimeOriginal":"2026:10:01 07:00:00"}},
         {"id":"c","src":"https://x/c.jpg","userId":"u1","exif":{"dateTimeOriginal":"2026:10:01 20:00:00"}}]
        """)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: service)
        let model = SearchViewModel()
        XCTAssertNil(model.dayPartCovers, "読む前に札の写真を決めている")
        await model.loadPhotos(environment: env, epoch: 0)
        for _ in 0..<100 where model.dayPartCovers == nil { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(model.dayPartCovers?[.morning]?.id, "b", "朝の札がいちばん人気の写真でない")
        XCTAssertEqual(model.dayPartCovers?[.night]?.id, "c")
        XCTAssertNil(model.dayPartCovers?[.day])

        model.applyHidden(ModerationSnapshot(blocked: ["u2"], reported: []))
        XCTAssertNotEqual(model.dayPartCovers?[.morning]?.id, "b", "ブロックした人の写真が札に残っている")
        XCTAssertEqual(model.dayPartCovers?[.night]?.id, "c", "消えていない写真の札まで外した")
        for _ in 0..<100 where model.dayPartCovers?[.morning] == nil { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(model.dayPartCovers?[.morning]?.id, "a", "残った写真から選び直していない")
    }

    /// 2026-10-28: **`shown` は材料が同じ間は1回だけ作る**（画面は1回の描き直しで5〜6回読む）。
    /// 語・並び・種類・カテゴリ・季節・一覧のどれかが替われば作り直し、結果は毎回作ったときと同じ
    func testSearchShownBuiltOncePerInputChange() async {
        let service = gallery("""
        [{"id":"a","src":"https://x/a.jpg","userId":"u1","location":"パリ","category":"風景","createdAt":"2026-01-02T00:00:00Z","likes":1},
         {"id":"b","src":"https://x/b.jpg","userId":"u2","location":"パリ","category":"食","createdAt":"2026-03-04T00:00:00Z","likes":5},
         {"id":"c","src":"https://x/c.jpg","userId":"u1","location":"京都","category":"風景"}]
        """)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: service)
        let model = SearchViewModel()
        await model.loadPhotos(environment: env, epoch: 0)
        await model.search("パリ", environment: env)

        let start = model.shownBuilds
        for _ in 0..<6 { XCTAssertEqual(model.shown.map(\.id), ["b", "a"]) }
        XCTAssertEqual(model.shownBuilds - start, 1, "同じ材料で shown を作り直している")

        model.select(sort: .old)
        XCTAssertEqual(model.shown.map(\.id), ["a", "b"], "並びを替えても古い結果を出す")
        model.select(sort: .popular)
        XCTAssertEqual(model.shown.map(\.id), ["b", "a"])
        model.select(category: "風景")
        XCTAssertEqual(model.shown.map(\.id), ["a"], "カテゴリを替えても古い結果を出す")
        model.select(category: "風景")   // 押し直し＝外す
        await model.search("京都", environment: env)
        XCTAssertEqual(model.shown.map(\.id), ["c"], "語を替えても古い結果を出す")
        await model.search("", environment: env)
        XCTAssertEqual(Set(model.shown.map(\.id)), ["a", "b", "c"])
        model.select(scope: .people)
        XCTAssertEqual(model.shown.map(\.id), [], "種類を替えても古い結果を出す")
        model.select(scope: .all)
        XCTAssertEqual(Set(model.shown.map(\.id)), ["a", "b", "c"])
        model.applyHidden(ModerationSnapshot(blocked: ["u2"], reported: []))
        XCTAssertEqual(Set(model.shown.map(\.id)), ["a", "c"], "一覧が替わっても古い結果を出す")
        XCTAssertEqual(model.shownBuilds - start, 9)
    }

    /// **チップの数は、押したときに出る枚数。** 「すべて」はタグの語を撮影地にも
    /// 当てるので、タグの数（1）を出すと押して2枚出ていた
    func testTagChipCountMatchesWhatTappingShows() async {
        let service = gallery("""
        [{"id":"a","src":"https://x/a.jpg","userId":"u1","tags":["山"]},
         {"id":"b","src":"https://x/b.jpg","userId":"u1","location":"富士山"}]
        """)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: service)
        let model = SearchViewModel()
        await model.loadPhotos(environment: env, epoch: 0)
        let chip = model.tagChips.first { $0.tag == "山" }
        await model.search("山", environment: env)
        XCTAssertEqual(chip?.count, model.shown.count, "チップの数と押した後の枚数が違う")
    }

    /// **季節・時間帯で絞る**（2026-10-03・戦略の計画6）。語と重ねられ（「秋の京都」）、
    /// タグのチップの数も絞った後の枚数。押し直すと外れる
    func testSearchFiltersBySeasonAndTimeOfDay() async {
        let service = gallery("""
        [{"id":"kyotoAutumnEvening","src":"https://x/a.jpg","userId":"u1","location":"京都","tags":["山"],
          "date":"2026-09-26","exif":{"dateTimeOriginal":"2026-09-26T16:37:31"}},
         {"id":"kyotoSpring","src":"https://x/b.jpg","userId":"u1","location":"京都","tags":["山"],"date":"2026-04-29"},
         {"id":"parisAutumnNoon","src":"https://x/c.jpg","userId":"u1","location":"パリ",
          "date":"2026-09-23","exif":{"dateTimeOriginal":"2026-09-23T14:29:02"}},
         {"id":"undated","src":"https://x/d.jpg","userId":"u1","location":"京都","tags":["山"]}]
        """)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: service)
        let model = SearchViewModel()
        await model.loadPhotos(environment: env, epoch: 0)
        XCTAssertEqual(model.dayPartsWithPhotos, [.evening, .day], "撮影時刻のある時間帯だけを数える")

        model.select(season: .autumn)
        XCTAssertEqual(Set(model.shown.map(\.id)), ["kyotoAutumnEvening", "parisAutumnNoon"])
        XCTAssertEqual(model.tagChips.first { $0.tag == "山" }?.count, 1, "チップの数が絞った後の枚数になっていない")

        await model.search("京都", environment: env)
        XCTAssertEqual(model.shown.map(\.id), ["kyotoAutumnEvening"], "秋の京都になっていない")

        model.select(dayPart: .night)
        XCTAssertEqual(model.shown.map(\.id), [], "秋の夜の京都は無い")
        model.select(dayPart: .night)   // 押し直し＝外す
        XCTAssertNil(model.timeFilter.dayPart)

        model.clearTimeFilter()
        XCTAssertEqual(Set(model.shown.map(\.id)), ["kyotoAutumnEvening", "kyotoSpring", "undated"])
    }

    /// 🔴 **限定公開の読み出し口が替わったら（ログアウト・別の人のログイン）読み直す。**
    /// 探すは一度読んだら読み直さない作りで、前の人の「フォロワーのみ」の
    /// 写真が次の人の探すに残っていた。同じ回なら読み直さない
    func testSearchReloadsWhenTheViewerChanges() async {
        let service = gallery("""
        [{"id":"a","src":"https://x/a.jpg","userId":"u1","location":"パリ"},
         {"id":"b","src":"https://x/b.jpg","userId":"u2","location":"パリ"}]
        """)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: service)
        let model = SearchViewModel()
        await model.loadPhotos(environment: env, epoch: 0)
        await service.setHidden(ModerationSnapshot(blocked: ["u2"], reported: []))

        await model.loadPhotos(environment: env, epoch: 0)
        await model.search("パリ", environment: env)
        XCTAssertEqual(model.shown.count, 2, "同じ回なのに読み直している")

        await service.setRestrictedLoader(nil)   // 人が替わった（回が 1 に進む）
        await model.loadPhotos(environment: env, epoch: 1)
        await model.search("パリ", environment: env)
        XCTAssertEqual(model.shown.map(\.id), ["a"], "人が替わったのに前の一覧のまま")
    }

    /// 🔴 **探すの機材・色の段は12枚で切らない。** 行の「N枚」と押した先の一覧は段の写真
    /// そのものなので、12で切ると13枚目から先が数えられず、押しても出てこなかった
    func testSearchGearAndColorSectionsAreNotCappedAtTwelve() async {
        let photos = (1...15).map { i in
            ##"{"id":"g\##(i)","src":"https://x/g\##(i).jpg","exif":{"focalLength":"24mm"},"dominantColor":"#d32f2f","category":"landscape"}"##
        }
        let service = gallery("[" + photos.joined(separator: ",") + "]")
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: service)
        let model = SearchViewModel()
        await model.loadPhotos(environment: env, epoch: 0)
        let all = Set((1...15).map { "g\($0)" })
        XCTAssertEqual(model.gear.count, 1)
        XCTAssertEqual(Set(model.gear.first?.photos.map(\.id) ?? []), all, "機材の段を切っている（押した先に出ない写真がある）")
        XCTAssertEqual(model.colors.count, 1)
        XCTAssertEqual(Set(model.colors.first?.photos.map(\.id) ?? []), all, "色の段を切っている（押した先に出ない写真がある）")
    }

    /// **人が替わったら、読み直しが返る前から前の人の段を出さない。**
    /// 一覧だけ空にして、チップ・季節の写真などは読み直しが返るまで前の人のまま残っていた
    func testSwitchingViewerClearsDerivedSectionsImmediately() async {
        let service = gallery("""
        [{"id":"a","src":"https://x/a.jpg","userId":"u1","tags":["山"]}]
        """)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: service)
        let model = SearchViewModel()
        await model.loadPhotos(environment: env, epoch: 0)
        XCTAssertFalse(model.tagChips.isEmpty, "前提: チップが出ていない")

        // 人が替わった（限定公開の読み出し口を入れ替えた）。読み出しを遅くして、
        // 読み直しが返る前の画面を見る
        await service.setRestrictedLoader {
            try await Task.sleep(nanoseconds: 300_000_000)
            return []
        }
        let loading = Task { await model.loadPhotos(environment: env, epoch: 1) }
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(model.tagChips.isEmpty, "読み直しの間、前の人のチップが残っている")
        XCTAssertFalse(model.hasLoaded, "読み直しの間に「読み込み済み」のまま")
        await loading.value
    }

    /// **最初の読み込みより先に読み直しが終わっても、その後の人の切り替えを見分ける。**
    /// 回を控えないまま抜けていたので、以後ずっと前の人の一覧のままだった
    func testViewerSwitchIsDetectedAfterAnEarlyReload() async {
        let service = gallery("""
        [{"id":"a","src":"https://x/a.jpg","userId":"u1","location":"パリ"},
         {"id":"b","src":"https://x/b.jpg","userId":"u2","location":"パリ"}]
        """)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: service)
        let model = SearchViewModel()
        await model.reloadPhotos(environment: env)       // 引き下げが先に終わった
        await model.loadPhotos(environment: env, epoch: 0)
        await service.setHidden(ModerationSnapshot(blocked: ["u2"], reported: []))

        await service.setRestrictedLoader(nil)   // 人が替わった（回が 1 に進む）
        await model.loadPhotos(environment: env, epoch: 1)
        await model.search("パリ", environment: env)
        XCTAssertEqual(model.shown.map(\.id), ["a"], "人が替わったのに前の一覧のまま")
    }

    /// **最初の読み込みの前に始めた読み直しは、最初の読み込みが届いても捨てない**
    /// （ブロック直後の読み直しが捨てられ、ブロックした相手の写真が残っていた）
    func testReloadStartedBeforeFirstLoadIsKept() async {
        let service = gallery("""
        [{"id":"a","src":"https://x/a.jpg","userId":"u1","location":"パリ"},
         {"id":"b","src":"https://x/b.jpg","userId":"u2","location":"パリ"}]
        """)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: service)
        let model = SearchViewModel()
        await model.reloadPhotos(environment: env)       // 1本目が先に終わる
        await service.setHidden(ModerationSnapshot(blocked: ["u2"], reported: []))
        await service.setRestrictedLoader {
            try await Task.sleep(nanoseconds: 200_000_000)
            return []
        }
        let blockReload = Task { await model.reloadPhotos(environment: env, force: true) }
        try? await Task.sleep(nanoseconds: 50_000_000)
        await model.loadPhotos(environment: env, epoch: 0)   // 最初の回が届く
        await blockReload.value
        await model.search("パリ", environment: env)
        XCTAssertEqual(model.shown.map(\.id), ["a"], "ブロック後の読み直しが捨てられた")
    }

    /// 🔴 **知らせより先に終わった読み直しが前の人の一覧を持っていたら、読み直す。**
    /// 画面の回が nil の間に人が替わると、前の人の限定公開を含む一覧が残っていた
    func testListReadBeforeTheFirstNoticeIsReplacedAfterASwitch() async {
        let service = gallery("""
        [{"id":"a","src":"https://x/a.jpg","userId":"u1","location":"パリ"}]
        """)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: service)
        await service.setRestrictedLoader {
            [try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"secret","src":"https://x/s.jpg","userId":"u9","location":"パリ","audience":"closeFriends"}"#.utf8))]
        }
        let model = SearchViewModel()
        await model.reloadPhotos(environment: env)       // 前の人の口で読んだ（回 1）
        await service.setRestrictedLoader(nil)           // 知らせが届く前に人が替わった（回 2）
        await model.loadPhotos(environment: env, epoch: 2)
        await model.search("パリ", environment: env)
        XCTAssertEqual(model.shown.map(\.id), ["a"], "前の人の限定公開が残っている")
    }

    /// **新しい人の一覧が知らせより先に届いても、選んでいたカテゴリは外す**
    /// （一覧の古さだけで人の切り替えを見ていたので、この順だとカテゴリが残った）
    func testCategoryClearsEvenWhenTheNewListArrivesFirst() async {
        let service = gallery(feed)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: service)
        let model = SearchViewModel()
        await model.loadPhotos(environment: env, epoch: 0)
        model.select(category: "風景")
        await service.setRestrictedLoader(nil)            // 人が替わった（回 1）
        await model.reloadPhotos(environment: env)       // ブロックの差し替えで先に読み直した
        await model.loadPhotos(environment: env, epoch: 1)
        XCTAssertNil(model.category, "知らせより先に一覧が届くと、カテゴリが残る")
    }

    /// **最初の知らせより先に一覧が入り、そこで選んだカテゴリも、人が替わったら外す**
    func testCategoryClearsOnTheFirstNoticeAfterAnEarlyList() async {
        let service = gallery(feed)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: service)
        let model = SearchViewModel()
        await model.reloadPhotos(environment: env)       // 知らせより先に一覧が入った（回 0）
        model.select(category: "風景")
        await service.setRestrictedLoader(nil)            // 人が替わった（回 1）
        await model.loadPhotos(environment: env, epoch: 1) // 最初の知らせ
        XCTAssertNil(model.category, "最初の知らせでカテゴリが外れない")
    }

    /// **人が替わったら、選んでいたカテゴリも外す**（次の人の一覧に無いと0件のまま）
    func testSwitchingViewerClearsTheCategory() async {
        let service = gallery(feed)
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: service)
        let model = SearchViewModel()
        await model.loadPhotos(environment: env, epoch: 0)
        model.select(category: "風景")
        XCTAssertNotNil(model.category)
        await service.setRestrictedLoader(nil)   // 人が替わった（回が 1 に進む）
        await model.loadPhotos(environment: env, epoch: 1)
        XCTAssertNil(model.category, "前の人の画面で選んだカテゴリが残っている")
    }

    /// **「フォロー中」を選んだあとにフォロー一覧を入れ替えても、範囲は戻らない。**
    ///
    /// `use(viewerId:following:)` を使い回すと、あちらは範囲を既定
    /// （ログイン中は「自分」）へ倒すので、選んだ瞬間に自分の写真へ
    /// 戻ってしまう。入れ替え専用の口を分けてある。
    func testRefreshingFollowingKeepsTheChosenScope() async {
        let model = GalleryViewModel(gallery: gallery(feed))
        await model.load()
        model.use(viewerId: "me", following: [])
        model.select(scope: .following)

        model.refreshFollowing(["u2"], viewerId: "me")

        XCTAssertEqual(model.scope, .following, "範囲が勝手に戻っている")
    }

    /// **上限で断られたら、サーバーの一覧に揃える。**
    ///
    /// 揃えないと、別の端末で留めたぶんが画面に出ないまま
    /// 「3枚までです」と言われ続ける——見えていないものは外せないので、
    /// 画面の中に直す手立てが無くなる。
    func testRefusedPinSyncsWithTheServer() async {
        prepare()
        let model = MyPageViewModel(api: api())
        StubProtocol.respondInOrder([
            (status: 409, body: #"{"error":"ピン留めは3枚までです","pinnedPhotoIds":["a","b","c"]}"#),
            (status: 200, body: #"{"userId":"me","pinnedPhotoIds":["a","b","c"]}"#),
        ])

        await model.setPinned("d", pinned: true)

        // **一覧を消さない側に入っていること。** `errorMessage` に入れると
        // 画面が写真グリッドごと知らせに差し替わり、解除する長押しメニューも
        // 消えて、断られた人が直す手立てを失う
        XCTAssertNotNil(model.actionMessage, "断られたことを伝えていない")
        XCTAssertNil(model.errorMessage, "一覧を消す側に入れている")
        XCTAssertEqual(model.pinnedIds, ["a", "b", "c"],
                       "断られたのにサーバーの一覧へ揃えていない")
    }

    /// **一度読めていれば、読み直しの失敗で格子ごと知らせに置き換えない**（バグ探し 2026-09-27 #18）。
    /// 戻ってくるたびに読み直すので、圏外で写真を開いて戻っただけで格子が消えていた。
    /// 次に読めたら知らせを消す。
    ///
    /// ⚠️ 失敗させるのは**写真の口だけ**。プロフィールを落とすと、同時に走っている写真の要求が
    /// 取り消され、Linux の FoundationNetworking ではスタブの取り消しが返らずに止まることがある
    func testReloadFailureIsAddedToTheGridNotReplacingIt() async {
        prepare()
        func serve(photos status: Int) {
            StubProtocol.reset()
            StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"userId":"a"}"#)
            StubProtocol.respond(path: "/user/photos", status: status,
                                 body: status == 200 ? #"[{"id":"p1","src":"/uploads/p1.jpg"}]"# : #"{"error":"取得に失敗しました"}"#)
        }
        serve(photos: 200)
        let model = MyPageViewModel(api: api())
        await model.load()
        XCTAssertEqual(model.photos.map(\.id), ["p1"])

        serve(photos: 500)
        await model.load()
        XCTAssertNil(model.errorMessage, "読み直しの失敗で格子ごと知らせに置き換えている")
        XCTAssertEqual(model.reloadError, "取得に失敗しました")
        XCTAssertNil(model.actionMessage, "読み直しの失敗をピン留めの断りの欄に混ぜている")
        XCTAssertEqual(model.photos.map(\.id), ["p1"], "読めていた写真を捨てている")

        serve(photos: 200)
        await model.load()
        XCTAssertNil(model.reloadError, "読めたのに失敗の知らせが残っている")
    }

    /// **取り消された読み込みで、前の失敗の知らせを消さない。** 始めに消したまま
    /// 抜けていたので、写真0枚の欄に「まだ写真がありません」と嘘が出た
    func testMyPageCancelledLoadKeepsThePreviousFailure() async {
        prepare()
        StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"userId":"a"}"#)
        StubProtocol.respond(path: "/user/photos", status: 500, body: #"{"error":"取得に失敗しました"}"#)
        let model = MyPageViewModel(api: api())
        await model.load()
        XCTAssertNotNil(model.errorMessage)

        StubProtocol.reset()
        StubProtocol.fail(with: URLError(.cancelled))
        let task = Task { await model.load() }
        task.cancel()
        await task.value
        XCTAssertEqual(model.errorMessage, "取得に失敗しました", "取り消しで失敗の知らせを消している")
        XCTAssertTrue(model.photos.isEmpty)
    }

    /// **「公開中」の答えは、サーバーから読めた回にだけ出す**（読み直しに失敗した古い一覧や
    /// ピン留めの並べ替えで、非公開にした写真の印を外していた）
    func testServerReadIsPublishedOnlyForASuccessfulLoad() async {
        prepare()
        StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"userId":"a"}"#)
        StubProtocol.respond(path: "/user/photos", status: 200,
                             body: #"[{"id":"p1","src":"/uploads/p1.jpg"},{"id":"p2","src":"/uploads/p2.jpg","published":false}]"#)
        let model = MyPageViewModel(api: api())
        await model.load()
        XCTAssertEqual(model.serverRead?.publishedIds, ["p1"], "非公開の写真を公開中と言っている")
        let first = model.serverRead

        StubProtocol.reset()
        StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"userId":"a"}"#)
        StubProtocol.respond(path: "/user/photos", status: 500, body: #"{"error":"x"}"#)
        await model.load()
        XCTAssertEqual(model.serverRead, first, "読めなかった回に古い一覧で答えを出し直した")
    }

    /// **初回にプロフィールだけ取れて写真で落ちた回も「読めていない」。** プロフィールは
    /// 写真より先に入るので、`profile` で決めると格子に「まだ写真がありません」と嘘が出た（a1734cc のレビュー）
    func testFirstLoadWithOnlyTheProfileIsStillAFailure() async {
        prepare()
        StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"userId":"a"}"#)
        StubProtocol.respond(path: "/user/photos", status: 500, body: #"{"error":"取得に失敗しました"}"#)
        let model = MyPageViewModel(api: api())
        await model.load()
        XCTAssertNotNil(model.errorMessage, "写真を読めていないのに一覧に添える側に入れている")
        XCTAssertNil(model.reloadError)
    }

    /// **人が替わったら前の人の写真を手放す。** 残すと、次の人の読み込みが
    /// 落ちたとき前の人の写真（非公開を含む）が保存の引き当て先に残る
    func testForgetPhotosDropsThePreviousUsersPhotos() async {
        prepare()
        StubProtocol.respond(path: "/user/profile", status: 200,
                             body: #"{"userId":"a","pinnedPhotoIds":["p1"]}"#)
        StubProtocol.respond(path: "/user/photos", status: 200,
                             body: #"[{"id":"p1","src":"/uploads/p1.jpg","published":false}]"#)
        let model = MyPageViewModel(api: api())
        await model.load()
        XCTAssertEqual(model.photos.map(\.id), ["p1"], "前提: 前の人の写真を読めていない")

        model.forgetPhotos()

        XCTAssertTrue(model.photos.isEmpty, "前の人の写真が残っている")
        XCTAssertTrue(model.pinnedIds.isEmpty, "前の人の留めた写真が残っている")
    }

    /// 🔴 **人が替わった後に返った前の人の読み込みは、何も入れない。**
    /// `onAppear` の Task は人が替わっても止まらず、`forgetPhotos` で空にした
    /// 後に前の人の写真（非公開を含む）が入っていた（c8a8781 のレビュー）。
    /// 次の人の最初の読み込みも「走っている」と見て帰らないこと
    func testLateLoadForThePreviousUserIsDropped() async {
        prepare()
        StubProtocol.respond(path: "/user/profile", status: 200,
                             body: #"{"userId":"a","displayName":"前の人"}"#)
        StubProtocol.respond(path: "/user/photos", status: 200,
                             body: #"[{"id":"secret","src":"/uploads/s.jpg","published":false}]"#)
        // 前の人のプロフィールの返事を止めておく（遅い口）
        let gate = Gate()
        let model = MyPageViewModel(api: api(gates: PathGates(["/user/profile": gate])))
        let late = Task { await model.load(for: "a") }
        await gate.untilWaiting()
        XCTAssertTrue(model.isLoading, "前提: 前の人の読み込みが走っていない")

        model.forgetPhotos(for: "b")
        XCTAssertFalse(model.isLoading, "次の人の最初の読み込みが止められる")
        await gate.open()
        await late.value

        XCTAssertTrue(model.photos.isEmpty, "前の人の写真が次の人の画面に入った")
        XCTAssertNil(model.profile, "前の人のプロフィールが次の人の画面に入った")
    }

    /// **`.task(id:)` が `.onChange` より先に走っても、次の人の読み込みは捨てない。**
    /// 前の人の読み込みが走っている最中でも、次の人の分は走り、答えが入る
    /// （6f29a3e は「走っている」と見て帰り、そのあと前の人の分が捨てられて空のままだった）
    func testNextUsersLoadSurvivesEitherOrder() async {
        prepare()
        StubProtocol.respond(path: "/user/profile", status: 200,
                             body: #"{"userId":"b","displayName":"次の人"}"#)
        StubProtocol.respond(path: "/user/photos", status: 200,
                             body: #"[{"id":"p1","src":"/uploads/p1.jpg"}]"#)
        // プロフィールの返事を止めておき、2人ぶんの読み込みを重ねる
        let gate = Gate()
        let model = MyPageViewModel(api: api(gates: PathGates(["/user/profile": gate])))
        let previous = Task { await model.load(for: "a") }
        await gate.untilWaiting(1)
        let next = Task { await model.load(for: "b") }   // task が先
        await gate.untilWaiting(2)
        model.forgetPhotos(for: "b")                     // onChange が後
        await gate.open()
        await previous.value
        await next.value

        XCTAssertEqual(model.profile?.displayName, "次の人", "次の人の読み込みが捨てられた")
        XCTAssertEqual(model.photos.map(\.id), ["p1"])
        XCTAssertFalse(model.isLoading)
    }

    /// **写真だけ落ちても、見出し（名前）は出す。** 写真の欄だけが知らせになる
    func testProfileShowsEvenWhenPhotosFail() async {
        prepare()
        StubProtocol.respond(path: "/user/profile", status: 200,
                             body: #"{"userId":"a","displayName":"わたし"}"#)
        StubProtocol.respond(path: "/user/photos", status: 500, body: #"{"error":"x"}"#)
        StubProtocol.respond(path: "/users/a/follow", status: 200,
                             body: #"{"followers":7,"following":3}"#)
        let model = MyPageViewModel(api: api())
        await model.load(for: "a")
        XCTAssertEqual(model.profile?.displayName, "わたし", "写真の失敗で見出しまで消えた")
        XCTAssertEqual(model.followers, 7, "写真の失敗でフォロー数を取りに行かず 0 と出る")
        XCTAssertNotNil(model.errorMessage)
    }

    /// 🔴 **人のページのフォロー数も、読み込み中・取れなかったときに「0」と言わない**
    /// （マイページと同じ決まり。以前は人のページだけ 0 と出ていた）
    func testUserProfileFollowCountsAreNotZeroUntilRead() async {
        prepare()
        let model = UserProfileViewModel()
        XCTAssertEqual(model.followerCount, .pending)
        XCTAssertEqual(model.followingCount, .pending)
        XCTAssertNil(ProfileLine.statValue(model.followerCount), "読み込み中に 0 と出している")
        XCTAssertTrue(ProfileLine.counts(followers: model.followerCount, following: model.followingCount,
                                         photos: .pending).allSatisfy { $0.value == nil })

        StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: "[]")
        // followStats はスタブ無し → 失敗
        let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                 gallery: PublicGalleryService(
                                    url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                    session: session,
                                    snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)),
                                 api: api())
        await model.load(userId: "u1", environment: env, viewerId: nil)
        XCTAssertEqual(model.followerCount, .failed, "フォロー数を読めていないのに数を言っている")
        XCTAssertEqual(model.followingCount, .failed)
        XCTAssertEqual(ProfileLine.statValue(model.followerCount), "—")

        StubProtocol.reset()
        StubProtocol.respond(path: "/profile/u1", status: 200, body: #"{"userId":"u1","displayName":"U"}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: "[]")
        StubProtocol.respond(path: "/users/u1/follow", status: 200,
                             body: #"{"followers":0,"following":4}"#)
        await model.load(userId: "u1", environment: env, viewerId: nil)
        XCTAssertEqual(model.followerCount, .loaded(0), "読めた 0 は 0 と言う")
        XCTAssertEqual(model.followingCount, .loaded(4))
    }

    /// 🔴 **マイページの数は、読み込み中・取れなかったときに「0」と言わない**
    /// （人のページの `ProfileLine.PhotoCount` と同じ決まり）。配列の長さ・数の既定値 0 を
    /// そのまま出していたので、圏外で開くと「投稿 0・フォロワー 0」と嘘が出た
    func testMyPageCountsAreNotZeroUntilRead() async {
        prepare()
        let model = MyPageViewModel(api: api())
        XCTAssertEqual(model.photoCount, .pending)
        XCTAssertEqual(model.followerCount, .pending)
        XCTAssertNil(ProfileLine.statValue(model.photoCount), "読み込み中に 0 と出している")

        StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"userId":"a"}"#)
        StubProtocol.respond(path: "/user/photos", status: 500, body: #"{"error":"x"}"#)
        StubProtocol.respond(path: "/users/a/follow", status: 500, body: #"{"error":"x"}"#)
        await model.load(for: "a")
        XCTAssertEqual(model.photoCount, .failed, "写真を読めていないのに数を言っている")
        XCTAssertEqual(model.followerCount, .failed, "フォロー数を読めていないのに数を言っている")
        XCTAssertEqual(model.followingCount, .failed)
        XCTAssertEqual(ProfileLine.statValue(model.followerCount), "—")

        StubProtocol.reset()
        StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"userId":"a"}"#)
        StubProtocol.respond(path: "/user/photos", status: 200, body: "[]")
        StubProtocol.respond(path: "/users/a/follow", status: 200, body: #"{"followers":0,"following":4}"#)
        await model.load(for: "a")
        XCTAssertEqual(model.photoCount, .loaded(0), "読めた 0 は 0 と言う")
        XCTAssertEqual(model.followerCount, .loaded(0))
        XCTAssertEqual(model.followingCount, .loaded(4))
    }

    /// **フォロー数が遅くても、写真は待たずに入る**（3ecb6a5 は数を待ってから
    /// 写真を入れていたので、格子が往復1回ぶん遅れていた）
    func testSlowFollowStatsDoNotHoldBackPhotos() async {
        prepare()
        StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"userId":"a"}"#)
        StubProtocol.respond(path: "/user/photos", status: 200,
                             body: #"[{"id":"p1","src":"/uploads/p1.jpg"}]"#)
        StubProtocol.respond(path: "/users/a/follow", status: 200,
                             body: #"{"followers":2,"following":1}"#)
        // フォロー数の返事を止めておく（遅い口）。写真はそれを待たずに入るはず
        let gate = Gate()
        let model = MyPageViewModel(api: api(gates: PathGates(["/users/a/follow": gate])))
        let loading = Task { await model.load(for: "a") }
        let deadline = Date().addingTimeInterval(2)
        while model.photos.isEmpty && Date() < deadline {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertEqual(model.photos.map(\.id), ["p1"], "フォロー数を待って写真が遅れている")
        await gate.open()
        await loading.value
        XCTAssertEqual(model.followers, 2)
    }

    /// **ログインしていない呼び出しは何もしない**（読み込み中の印も立てない）
    func testLoadWithoutAUserDoesNothing() async {
        prepare()
        StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"userId":"a"}"#)
        let model = MyPageViewModel(api: api())
        await model.load(for: nil)
        XCTAssertNil(model.profile)
        XCTAssertEqual(StubProtocol.requestCount, 0, "ログインしていないのに鍵の要る口を叩いた")
    }

    /// 🔴 **前の人の読み込みの途中で人が替わったら、その答えを書かない。**
    /// 次の人の読み込みも押さえで弾かない（書き込まれた前の人の下書きが残っていた）
    func testSlowLoadOfThePreviousUserIsDiscarded() async {
        prepare()
        StubProtocol.respond(path: "/user/profile", status: 200,
                             body: #"{"userId":"a"}"#)
        StubProtocol.respond(path: "/user/photos", status: 200,
                             body: #"[{"id":"p1","src":"/uploads/p1.jpg","published":false}]"#)
        // 前の人のプロフィールの返事を止めておく（遅い口）。
        // ⚠️ **写真は止めない。** 両方止めて同時に放すと、プロフィールの答えで
        // 読み込みが帰るときに、まだ飛んでいる写真の要求が取り消される。Linux の
        // URLSession は飛んでいる最中の取り消しで、まれに落ちる・返事が来ずに固まる
        // （150回くり返しの1回で2時間固まった）。写真の答えは先に届き終えさせ、
        // 捨てられるのはプロフィールの後の人替わりの確かめ（写真も入らない）で見る
        let gate = Gate()
        let model = MyPageViewModel(api: api(gates: PathGates(["/user/profile": gate])))
        let previous = Task { await model.load() }
        await gate.untilWaiting()
        // 写真の要求が出て、返事を受け取り終えるまで待つ。プロフィールの要求は Gate の
        // 手前で止まっていて StubProtocol に届かないので、数えるのは写真の1本だけ
        let deadline = Date().addingTimeInterval(2)
        while StubProtocol.requestCount < 1 {
            guard Date() < deadline else { return XCTFail("前提: 写真の要求が出ない") }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        model.forgetPhotos()
        XCTAssertFalse(model.isLoading, "人が替わったのに前の人の読み込み中のまま")
        await gate.open()
        await previous.value
        XCTAssertTrue(model.photos.isEmpty, "前の人の写真（下書き）が次の人に書き込まれた")
        XCTAssertNil(model.profile, "前の人の見出しが次の人に書き込まれた")
    }

    #if DEBUG
    /// 🔴 **鍵を持たずに入っている回、マイページが丸ごと「ログインが必要です」
    /// になっていた。**
    ///
    /// `PreviewSession`（Debug のみ・絵を撮るための ID だけのログイン）は
    /// 「作品の格子は本物のデータで描かれる」と書いてあったのに、
    /// `load()` は鍵の要る `/user/profile` と `/user/photos` しか見ておらず、
    /// トークンが無いので**何も出ないまま知らせだけ**が出ていた
    /// （run 63・64 のマイページの絵）。
    ///
    /// 逃がす先は人のページと同じ経路＝公開プロフィール＋公開一覧の絞り込み。
    func testPreviewSessionDrawsMyPageWithoutAToken() async {
        prepare()
        UserDefaults.standard.set("u1", forKey: PreviewSession.defaultsKey)
        defer { UserDefaults.standard.removeObject(forKey: PreviewSession.defaultsKey) }

        // **道ごとに返す。** 鍵の要る口（`/user/...`）には何も置かないので、
        // そこを叩いたら 404 になり、写真は1枚も入らない
        StubProtocol.respond(path: "/profile/u1",
                             status: 200,
                             body: #"{"userId":"u1","displayName":"ルズ","pinnedPhotoIds":["b"]}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: """
        [{"id":"a","src":"https://x/a.jpg","userId":"u1","createdAt":"2026-01-02T00:00:00Z"},
         {"id":"b","src":"https://x/b.jpg","userId":"u1","createdAt":"2026-01-01T00:00:00Z"},
         {"id":"z","src":"https://x/z.jpg","userId":"other","createdAt":"2026-03-04T00:00:00Z"}]
        """)

        // **トークンは渡さない**（鍵を持たないログインの再現）
        let model = MyPageViewModel(
            api: api(token: nil),
            gallery: PublicGalleryService(
                url: URL(string: "https://site.example.test/app/data/photos.json")!,
                session: session,
                snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)
            )
        )
        await model.load()

        XCTAssertNil(model.errorMessage, "鍵が無いだけで画面ごと知らせに差し替わっている")
        XCTAssertEqual(model.photos.map(\.id), ["b", "a"],
                       "自分の公開写真が出ていない（留めたぶんが先頭）")
        XCTAssertEqual(model.profile?.displayName, "ルズ", "公開プロフィールを見ていない")
    }
    #endif

    // MARK: - 写真の詳細

    /// 🔴 **読み込み前・取れなかった回に 0 と出さない。** 一覧から来た数で始める
    func testLikesStartFromTheListCount() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()), initialLikes: 7)
        XCTAssertEqual(model.likes, 7)
        StubProtocol.respond(status: 500, body: "{}")
        await model.load()
        XCTAssertEqual(model.likes, 7, "取れなかった回に一覧の数を捨てている")
    }

    /// 🔴 **一覧に数が無く、読み込みも取れなかった回は「分からない」（nil）。** 0 と出さない
    func testUnknownLikesStayUnknown() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()), initialLikes: nil)
        XCTAssertNil(model.likes, "読み込み前に 0 と出している")
        StubProtocol.respond(status: 500, body: "{}")
        await model.load()
        XCTAssertNil(model.likes, "取れなかった回に 0 と出している")
        model.show(photoId: "p2", initialLikes: nil, liked: false)
        XCTAssertNil(model.likes, "送った先の1枚に 0 と出している")
    }

    /// 🔴 **開いた1枚でも、サーバーの数を得るまでは画面が渡す数に合わせる。**
    /// init は一覧の数（5）で始まる。ホームで♥を押して 6 になった写真を開くと、
    /// 画面は `.task` で `LiveLikes.base`（6）を渡す——それを捨てると 5 と出ていた。
    /// サーバーの数を読んだあとは、渡された数で戻さない
    func testShowSamePhotoTakesTheFresherCountUntilTheServerAnswers() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()), initialLikes: 5)
        model.show(photoId: "p1", initialLikes: 6, liked: true)
        XCTAssertEqual(model.likes, 6, "ホームで押したあとの数ではなく、一覧の古い数が出ている")
        model.show(photoId: "p1", initialLikes: nil, liked: true)
        XCTAssertEqual(model.likes, 6, "分からない（nil）で数を消している")

        StubProtocol.respond(status: 200, body: #"{"likes":9}"#)
        await model.load()
        XCTAssertEqual(model.likes, 9, "前提: サーバーの数を読めている")
        model.show(photoId: "p1", initialLikes: 6, liked: true)
        XCTAssertEqual(model.likes, 9, "サーバーの数を、手元の古い数で戻している")
    }

    /// 🔴 **ホームで押した直後に開くと、読み取りの古い答えで数と印を戻さない。**
    /// 押した答え（6・いいね済み）は `LikeCountStore` に入り、画面は `show` で渡す。
    /// 読み取りは結果整合で、押す前の 5・「押していない」を返すことがある——
    /// それで 6→5 に戻っていた。答えから `serverStaleness` の間の読みは書かない
    func testFreshReadAfterAPressDoesNotRollTheCountBack() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()), initialLikes: 5)
        model.setSignedIn(true)
        model.show(photoId: "p1", initialLikes: 6, liked: true, answeredAt: Date())
        StubProtocol.respond(path: "/photos/p1/like", status: 200, body: #"{"likes":5}"#)
        StubProtocol.respond(path: "/user/likes/p1", status: 200, body: #"{"liked":false}"#)
        await model.load()
        XCTAssertEqual(model.likes, 6, "押した直後の読みの古い数で戻している")
        XCTAssertTrue(model.liked, "押した直後の読みの古い印で戻している")
    }

    /// 外した場合も同じ（6→5 に外した直後、読みが押す前の 6・いいね済みを返す）
    func testFreshReadAfterAnUnlikeDoesNotRollTheCountBack() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()), initialLikes: 6)
        model.setSignedIn(true)
        model.show(photoId: "p1", initialLikes: 5, liked: false, answeredAt: Date())
        StubProtocol.respond(path: "/photos/p1/like", status: 200, body: #"{"likes":6}"#)
        StubProtocol.respond(path: "/user/likes/p1", status: 200, body: #"{"liked":true}"#)
        await model.load()
        XCTAssertEqual(model.likes, 5, "外した直後の読みの古い数で戻している")
        XCTAssertFalse(model.liked, "外した直後の読みの古い印で戻している")
    }

    /// 答えから十分たってからの読みは書く（他の人が押したぶんも入る）
    func testReadLongAfterThePressWins() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()), initialLikes: 5)
        model.setSignedIn(true)
        model.show(photoId: "p1", initialLikes: 6, liked: true,
                   answeredAt: Date().addingTimeInterval(-LiveLikes.serverStaleness - 1))
        StubProtocol.respond(path: "/photos/p1/like", status: 200, body: #"{"likes":8}"#)
        StubProtocol.respond(path: "/user/likes/p1", status: 200, body: #"{"liked":false}"#)
        await model.load()
        XCTAssertEqual(model.likes, 8)
        XCTAssertFalse(model.liked)
    }

    /// 🔴 **束の隣へ送ったら、数・ハート・コメントをその1枚のものに替える。**
    /// 開いた1枚のままだと、2枚目を見ながら押したいいねが1枚目に付いていた
    func testShowAnotherPhotoInTheBundleSwitchesTheTarget() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()), initialLikes: 7)
        model.setSignedIn(true)
        StubProtocol.respond(status: 200, body: #"{"liked":true,"likes":8}"#)
        await model.toggleLike()
        model.draftComment = "1枚目へのコメント"

        model.show(photoId: "p2", initialLikes: 3, liked: false)
        XCTAssertEqual(model.likes, 3, "前の1枚の数が残っている")
        XCTAssertFalse(model.liked, "前の1枚のハートが残っている")
        XCTAssertNil(model.lastLikeAnswer)
        XCTAssertNil(model.commentCount)
        XCTAssertEqual(model.draftComment, "", "前の1枚への書きかけが残っている")

        StubProtocol.respond(status: 200, body: #"{"liked":true,"likes":4}"#)
        await model.toggleLike()
        XCTAssertTrue(StubProtocol.lastRequest?.url?.path.contains("p2") == true,
                      "送った先ではなく開いた1枚にいいねを送っている")
    }

    /// 🔴 **送っている間に束の隣へ送っても、答えは押した1枚のもの。**
    /// 今の1枚の画面には書かず、押した1枚の id で返す（呼び出し側が控えに書く）
    func testLikeAnswerKeepsThePressedPhotoAfterSwiping() async {
        prepare()
        // いいねの返事を止めておき、その間に束の隣へ送る
        let gate = Gate()
        let model = PhotoDetailViewModel(photoId: "p1",
                                         social: SocialService(api: api(gates: PathGates(["/photos/p1/like": gate]))))
        model.setSignedIn(true)
        StubProtocol.respond(path: "/photos/p1/like", status: 200,
                             body: #"{"liked":true,"likes":9}"#)
        let pressed = Task { await model.toggleLike() }
        await gate.untilWaiting()
        model.show(photoId: "p2", initialLikes: 2, liked: false)
        await gate.open()
        let answer = await pressed.value
        XCTAssertEqual(answer, PhotoDetailViewModel.LikeAnswer(photoId: "p1", liked: true, likes: 9),
                       "押した1枚の答えを返していない（控えに入らない）")
        XCTAssertFalse(model.liked, "前の1枚の答えを今の1枚に書いている")
        XCTAssertEqual(model.likes, 2)
    }

    /// 🔴 **圏外で開いたいいね済みの写真を白いハートにしない。** 端末の控えで始め、
    /// 押して届かなかった回は「答えなし」を返す（呼び出し側が控えを消さない）
    func testOfflineKeepsTheStoredHeart() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        model.show(photoId: "p1", initialLikes: 3, liked: true)
        StubProtocol.respond(status: 500, body: "{}")
        await model.load()
        XCTAssertTrue(model.liked, "引けなかった回に控えのハートを消している")
        let answered = await model.toggleLike()
        XCTAssertNil(answered, "届かなかったのに答えがあった扱い")
        XCTAssertTrue(model.liked)
    }

    /// **コメントの読み直しと、投稿・削除を同時に走らせない。** 後から着いた古いページが
    /// 入れた・消したコメントを上書きする（画面は互いのボタンを押せなくしている）
    func testCommentReloadExcludesPostAndDelete() async throws {
        prepare()
        let page = #"{"items":[{"id":"c1","uid":"u1","name":"a","text":"hi"}],"count":1}"#
        // ログイン中の読みは認証つきの口（`/user/comments/{id}`）。投稿は `/photos/{id}/comments`
        StubProtocol.respond(path: "/user/comments/p1", status: 200, body: page)
        StubProtocol.respond(path: "/photos/p1/comments", status: 200, body: page)
        // 1回目の読み直しは通し、2回目の読み直しの返事を止めておく（遅い口）
        let gate = Gate(skip: 1)
        let model = PhotoDetailViewModel(photoId: "p1",
                                         social: SocialService(api: api(gates: PathGates(["GET /user/comments/p1": gate]))))
        model.setSignedIn(true)
        await model.reloadComments()
        let comment = try XCTUnwrap(model.comments.first)
        let before = StubProtocol.requestCount

        let reload = Task { await model.reloadComments() }
        await gate.untilWaiting(2)
        XCTAssertTrue(model.isReloadingComments)
        model.draftComment = "new"
        await model.postComment()
        await model.deleteComment(comment)
        await gate.open()
        await reload.value

        XCTAssertEqual(StubProtocol.requestCount, before + 1, "読み直しの最中に投稿・削除を投げている")
        XCTAssertEqual(model.draftComment, "new", "投げていないのに下書きを消している")
    }

    /// 投稿している間は読み直さない
    func testCommentPostExcludesReload() async {
        prepare()
        StubProtocol.respond(path: "/photos/p1/comments", status: 200,
                             body: #"{"comment":{"id":"c2","uid":"me","name":"me","text":"x"}}"#)
        // 投稿の返事を止めておく（遅い口）
        let gate = Gate()
        let model = PhotoDetailViewModel(photoId: "p1",
                                         social: SocialService(api: api(gates: PathGates(["POST /photos/p1/comments": gate]))))
        model.setSignedIn(true)
        model.draftComment = "x"
        let post = Task { await model.postComment() }
        await gate.untilWaiting()
        XCTAssertTrue(model.isPosting)
        await model.reloadComments()
        await gate.open()
        await post.value
        XCTAssertEqual(StubProtocol.requestCount, 1, "投稿の最中に読み直しを投げている")
    }

    /// 🔴 **投稿中の `load()` はコメント欄を触らない**（`reloadComments` と同じ門）。
    /// 開いた直後の読みと投稿が重なると、`commentsPhotoId` を消したり
    /// `commentsUnavailable` を立てて欄が一瞬壊れていた
    func testLoadWhilePostingLeavesCommentsAlone() async {
        prepare()
        let postGate = Gate()
        let model = PhotoDetailViewModel(photoId: "p1",
                                         social: SocialService(api: api(gates: PathGates([
                                            "POST /photos/p1/comments": postGate
                                         ]))))
        model.setSignedIn(true)
        StubProtocol.respond(path: "/user/likes/p1", status: 200, body: #"{"liked":false,"count":1}"#)
        StubProtocol.respond(path: "/user/comments/p1", status: 200,
                             body: #"{"items":[{"id":"c1","uid":"u","name":"n","text":"hi"}],"count":1}"#)
        await model.load(gate: LikeCountStore())
        XCTAssertEqual(model.commentsPhotoId, "p1")
        XCTAssertFalse(model.commentsUnavailable)
        XCTAssertEqual(model.comments.first?.id, "c1")

        // 投稿中に load が失敗のコメント頁を取っても、欄を壊さない
        StubProtocol.respond(path: "/user/likes/p1", status: 200, body: #"{"liked":false,"count":1}"#)
        StubProtocol.respond(path: "/user/comments/p1", status: 500, body: #"{"error":"x"}"#)
        StubProtocol.respond(path: "/photos/p1/comments", status: 200,
                             body: #"{"comment":{"id":"c2","uid":"me","name":"me","text":"x"}}"#)
        model.draftComment = "x"
        let post = Task { await model.postComment() }
        await postGate.untilWaiting()
        XCTAssertTrue(model.isPosting)
        await model.load(gate: LikeCountStore())
        XCTAssertEqual(model.commentsPhotoId, "p1", "投稿中の load が commentsPhotoId を消した")
        XCTAssertFalse(model.commentsUnavailable, "投稿中の load が unavailable を立てた")
        XCTAssertEqual(model.comments.first?.id, "c1", "投稿中の load がコメント一覧を消した")
        await postGate.open()
        await post.value
    }

    /// 🔴 **送っている間に隣へ送っても、隣のコメントは読む。** 「送っている最中」が画面で1つの印だったので、
    /// p1 へ送った直後に p2 へ送ると、p2 の読みが捨てられて骨組みのまま終わらなかった。戻った p1 も同じ
    func testLoadOfAnotherPhotoWhilePostingShowsItsComments() async {
        prepare()
        for id in ["p1", "p2"] {
            StubProtocol.respond(path: "/user/likes/\(id)", status: 200, body: #"{"liked":false,"count":1}"#)
            StubProtocol.respond(path: "/user/comments/\(id)", status: 200,
                                 body: "{\"items\":[{\"id\":\"of-\(id)\",\"uid\":\"u\",\"name\":\"n\",\"text\":\"hi\"}],\"count\":1}")
        }
        StubProtocol.respond(path: "/photos/p1/comments", status: 200,
                             body: #"{"comment":{"id":"mine","uid":"me","name":"me","text":"x"}}"#)
        let postGate = Gate()
        let model = PhotoDetailViewModel(photoId: "p1",
                                         social: SocialService(api: api(gates: PathGates([
                                            "POST /photos/p1/comments": postGate
                                         ]))))
        model.setSignedIn(true)
        model.draftComment = "x"
        let post = Task { await model.postComment() }
        await postGate.untilWaiting()

        model.show(photoId: "p2", initialLikes: nil, liked: false)
        XCTAssertFalse(model.isPosting, "前の1枚の送信で、今の1枚の送信ボタンまで止めている")
        await model.load(gate: LikeCountStore())
        XCTAssertEqual(model.commentsPhotoId, "p2", "隣の写真のコメントが読めたことになっていない（骨組みのまま）")
        XCTAssertEqual(model.comments.map(\.id), ["of-p2"])

        model.show(photoId: "p1", initialLikes: nil, liked: false)
        XCTAssertTrue(model.isPosting)
        await model.load(gate: LikeCountStore())
        XCTAssertEqual(model.commentsPhotoId, "p1", "送っている途中の1枚へ戻ると骨組みのまま終わらない")

        await postGate.open()
        await post.value
        XCTAssertEqual(model.comments.map(\.id), ["mine", "of-p1"], "書いたコメントが一覧に入らない・二重になった")
        XCTAssertEqual(model.commentCount, 2)
    }

    /// **送っている最中の二度押しで、同じ文を2件送らない**
    func testCommentDoublePostSendsOnce() async {
        prepare()
        StubProtocol.respond(path: "/photos/p1/comments", status: 200,
                             body: #"{"comment":{"id":"c2","uid":"me","name":"me","text":"x"}}"#, delay: 0.3)
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        model.draftComment = "x"
        let first = Task { await model.postComment() }
        for _ in 0..<2000 where !model.isPosting { try? await Task.sleep(for: .milliseconds(1)) }
        await model.postComment()
        await first.value
        XCTAssertEqual(StubProtocol.requestCount, 1, "同じ文を2回送った")
    }

    /// **前の1枚の読み直しで、隣の1枚の送信を止めない。** 読み直しの印が画面で
    /// 1つだったので、p1 の読み直し（圏外で長く待つ）の間、p2 で送れなかった
    func testCommentReloadOfPreviousPhotoDoesNotBlockNextPhoto() async throws {
        prepare()
        // ログイン中の読みは認証つきの口（`/user/comments/{id}`）
        StubProtocol.respond(path: "/user/comments/p1", status: 200,
                             body: #"{"items":[],"count":0}"#)
        StubProtocol.respond(path: "/photos/p2/comments", status: 200,
                             body: #"{"items":[],"count":0,"comment":{"id":"c9","uid":"me","name":"me","text":"new"}}"#)
        // 前の1枚（p1）の読み直しの返事を止めておく（圏外で長く待つ回）
        let gate = Gate()
        let model = PhotoDetailViewModel(photoId: "p1",
                                         social: SocialService(api: api(gates: PathGates(["GET /user/comments/p1": gate]))))
        model.setSignedIn(true)

        let reload = Task { await model.reloadComments() }
        await gate.untilWaiting()
        XCTAssertTrue(model.isReloadingComments)
        model.show(photoId: "p2", initialLikes: nil, liked: false)
        XCTAssertFalse(model.isReloadingComments, "前の1枚の読み直しで、今の1枚のボタンまで止めている")
        model.draftComment = "new"
        await model.postComment()
        XCTAssertEqual(model.comments.map(\.id), ["c9"], "前の1枚の読み直しの間、今の1枚に送れない")
        await gate.open()
        await reload.value
        XCTAssertEqual(model.comments.map(\.id), ["c9"], "前の1枚の読み直しの答えを今の1枚に出している")
    }

    /// **読み直しの印は1枚ごと。** 1つの枠だと、p1→p2 で p2 の読み直しが印を
    /// 上書きし、p1 に戻ると p1 の読み直しが走ったまま再試行を押せた
    func testCommentReloadMarkSurvivesAnotherPhotosReload() async throws {
        prepare()
        // ログイン中の読みは認証つきの口（`/user/comments/{id}`）
        StubProtocol.respond(path: "/user/comments/p1", status: 200,
                             body: #"{"items":[],"count":0}"#)
        StubProtocol.respond(path: "/user/comments/p2", status: 200,
                             body: #"{"items":[],"count":0}"#)
        // 2枚の読み直しの返事を両方止めておく
        let g1 = Gate()
        let g2 = Gate()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api(gates: PathGates([
            "GET /user/comments/p1": g1, "GET /user/comments/p2": g2,
        ]))))
        model.setSignedIn(true)
        let first = Task { await model.reloadComments() }
        await g1.untilWaiting()
        model.show(photoId: "p2", initialLikes: nil, liked: false)
        let second = Task { await model.reloadComments() }
        await g2.untilWaiting()
        model.show(photoId: "p1", initialLikes: nil, liked: false)
        XCTAssertTrue(model.isReloadingComments, "別の1枚の読み直しで、この1枚の読み直し中の印が消えた")
        // 別の1枚（p2）の読み直しが**終わった**ときにも、この1枚の印を消さない
        await g2.open()
        await second.value
        XCTAssertTrue(model.isReloadingComments, "別の1枚の読み直しが終わったら、この1枚の読み直し中の印まで消えた")
        await g1.open()
        await first.value
        XCTAssertFalse(model.isReloadingComments)
    }

    /// コメントの削除の 404: **読み込んだコメントは「もう無い」として外す**が、
    /// **この画面で投稿したばかりのものは外さない**（サーバーの最初の読みが結果整合で、
    /// 「まだ見えない」だけの 404 がある。外すと他の人には見えたまま自分からだけ消える）
    func testCommentDeleteNotFoundDependsOnWhetherItWasJustPosted() async throws {
        prepare()
        StubProtocol.respond(path: "/photos/p1/comments/c1", status: 404, body: #"{"error":"コメントが見つかりません"}"#)
        StubProtocol.respond(path: "/photos/p1/comments/c2", status: 404, body: #"{"error":"コメントが見つかりません"}"#)
        StubProtocol.respond(path: "/photos/p1/comments", status: 200,
                             body: #"{"items":[{"id":"c1","uid":"u1","name":"a","text":"hi"}],"count":1,"comment":{"id":"c2","uid":"me","name":"me","text":"new"}}"#)
        // ログイン中の読みは認証つきの口
        StubProtocol.respond(path: "/user/comments/p1", status: 200,
                             body: #"{"items":[{"id":"c1","uid":"u1","name":"a","text":"hi"}],"count":1}"#)
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        await model.reloadComments()
        model.draftComment = "new"
        await model.postComment()
        XCTAssertEqual(model.comments.map(\.id), ["c2", "c1"])
        let loaded = try XCTUnwrap(model.comments.first { $0.id == "c1" })
        let posted = try XCTUnwrap(model.comments.first { $0.id == "c2" })

        XCTAssertEqual(model.commentCount, 2)

        await model.deleteComment(loaded)
        XCTAssertFalse(model.comments.contains { $0.id == "c1" }, "もう無いコメントが残っている")
        XCTAssertEqual(model.commentCount, 1, "もう無いコメントを外したのに数を減らしていない")
        XCTAssertEqual(model.commentErrors, [:])

        await model.deleteComment(posted)
        XCTAssertTrue(model.comments.contains { $0.id == "c2" }, "投稿直後の 404 で外している（サーバーには残る）")
        XCTAssertEqual(model.commentCount, 1)
        XCTAssertNil(model.errorMessage, "写真の下の、離れた所に出している")
        XCTAssertEqual(model.commentErrors["c2"],
                       L("まだ反映されていないため削除できませんでした。少し待ってからもう一度お試しください",
                         "Couldn't delete it yet. Please wait a moment and try again."),
                       "「見つかりません」と言っている")

        // 時間が経ってからの 404 は「もう無い」（持ち主が先に消した など）。失敗の文も残さない
        let later = Date().addingTimeInterval(PhotoDetailViewModel.justPostedWindow + 1)
        model.now = { later }
        await model.deleteComment(posted)
        XCTAssertFalse(model.comments.contains { $0.id == "c2" }, "時間が経っても外せず詰まる")
        XCTAssertEqual(model.commentErrors, [:], "消えたコメントの失敗の文が残っている")
    }

    /// **いいねの数は自分で足さない。** サーバーが返した数を使う。
    func testLikeUsesServerCount() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)

        StubProtocol.respond(status: 200, body: #"{"liked":true,"likes":42}"#)
        await model.toggleLike()

        XCTAssertTrue(model.liked)
        XCTAssertEqual(model.likes, 42, "手元で足し算している")
        // ホームへ渡すのは押した答え
        XCTAssertEqual(model.lastLikeAnswer, 42)
    }

    /// **開いて読んだ数は、ホームへ渡す答えにしない。** 読み取りは
    /// 「あとで揃う」ので、押した直後に開くと押す前の数が返りうる
    func testLoadedCountIsNotAnAnswer() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        StubProtocol.respond(status: 200, body: #"{"likes":4}"#)
        await model.load()
        XCTAssertEqual(model.likes, 4)
        XCTAssertNil(model.lastLikeAnswer)
    }

    /// 未ログインで押した回も、前の答えを残さない（呼び出し側が「いま」の
    /// 答えとしてホームへ渡し直すため）
    func testSignedOutPressClearsAnswer() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        StubProtocol.respond(status: 200, body: #"{"liked":true,"likes":5}"#)
        await model.toggleLike()
        XCTAssertEqual(model.lastLikeAnswer, 5)
        model.setSignedIn(false)
        await model.toggleLike()
        XCTAssertNil(model.lastLikeAnswer)
    }

    /// 押して失敗したら、前の答えも残さない（古い答えをホームへ渡さない）
    func testFailedLikeClearsAnswer() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        StubProtocol.respond(status: 200, body: #"{"liked":true,"likes":5}"#)
        await model.toggleLike()
        XCTAssertEqual(model.lastLikeAnswer, 5)
        StubProtocol.respond(status: 500, body: "{}")
        await model.toggleLike()
        XCTAssertNil(model.lastLikeAnswer)
    }

    /// **素早く2回叩いても1回しか投げない。**
    ///
    /// 押さえが無いと、1回目の応答が返る前に2回目が古い `liked` を見て走り、
    /// 「いいね」と「取り消し」が同時に飛ぶ。どちらが後に返るかでハートの
    /// 色が決まるので、押した結果と食い違う。
    ///
    /// 1回目は `Gate` で止めて「応答が返る前」を作る。止めずに2本を並べると、1回目が
    /// 返りきってから2回目が走る回があり、それは正しい「取り消し」なので試験が揺れていた。
    /// `holds: 1` なので、押さえが外れて2回目が投げられたら止まらずに数に出る
    func testDoubleTapLikesOnlyOnce() async {
        prepare()
        let gate = Gate(holds: 1)
        let model = PhotoDetailViewModel(photoId: "p1",
                                         social: SocialService(api: api(gates: PathGates(["/photos/p1/like": gate]))))
        model.setSignedIn(true)
        StubProtocol.respond(status: 200, body: #"{"liked":true,"likes":1}"#)

        let first = Task { await model.toggleLike() }
        await gate.untilWaiting()
        _ = await model.toggleLike()
        await gate.open()
        _ = await first.value

        XCTAssertEqual(StubProtocol.requestCount, 1, "二度押しで2回投げている")
        XCTAssertTrue(model.liked)
    }

    /// 未ログインでいいねを押したら、**通信せずに**案内を出す。
    func testLikeWithoutSignInAsksToSignIn() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api(token: nil)))
        model.setSignedIn(false)
        await model.toggleLike()
        XCTAssertNotNil(model.errorMessage)
        XCTAssertNil(StubProtocol.lastRequest, "未ログインなのに要求を投げている")
    }

    /// コメントは送ったら**その場で先頭に出す**（再読み込みを待たせない）。
    ///
    /// **総数が分からない回は分からないまま。** 取れていない数に +1 すると
    /// 「1」という嘘の総数になる。一覧には載るので、数だけ無いのが正直
    func testPostedCommentAppearsImmediately() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        model.draftComment = "きれい"

        StubProtocol.respond(status: 200, body: #"{"comment":{"id":"c1","uid":"u1","name":"たろう","text":"きれい"}}"#)
        await model.postComment()

        XCTAssertEqual(model.comments.first?.text, "きれい")
        XCTAssertNil(model.commentCount, "総数を引いていないのに数を作っている")
        XCTAssertEqual(model.draftComment, "", "送ったのに入力欄が残っている")

        // 総数が取れているなら、そこに足す（読んだ一覧には書いた1件も載っている）
        StubProtocol.respond(status: 200,
                             body: #"{"items":[{"id":"c1","uid":"u1","name":"たろう","text":"きれい"}],"count":3}"#)
        await model.load()
        XCTAssertEqual(model.commentCount, 3)

        model.draftComment = "すてき"
        StubProtocol.respond(status: 200, body: #"{"comment":{"id":"c2","uid":"u1","name":"たろう","text":"すてき"}}"#)
        await model.postComment()
        XCTAssertEqual(model.commentCount, 4)
    }

    /// **引けなかった回に「0」を出さない。** 0 は「まだ無い」と読まれる
    func testCommentCountIsUnknownWhenFetchFails() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(false)
        StubProtocol.fail(with: URLError(.notConnectedToInternet))
        await model.load()
        XCTAssertNil(model.commentCount, "圏外なのに数を出している")
        XCTAssertTrue(model.commentsUnavailable, "取れなかったことを画面に伝えていない")
    }

    /// **数はサーバーの総数。** 手元の1ページ分を数え直さない
    /// （items が1件でも count が 24 なら 24）
    func testCommentCountFollowsServerPage() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(false)
        StubProtocol.respond(status: 200,
                             body: #"{"items":[{"id":"c1","uid":"u1","name":"たろう","text":"きれい"}],"count":24}"#)
        await model.load()
        XCTAssertEqual(model.commentCount, 24, "1ページ分を数え直している")
        XCTAssertEqual(model.comments.count, 1)
        XCTAssertFalse(model.commentsUnavailable)

        // 消したら総数からも引く（0 未満にはしない）
        StubProtocol.respond(status: 200, body: "{}")
        await model.deleteComment(model.comments[0])
        XCTAssertEqual(model.commentCount, 23)
        XCTAssertTrue(model.comments.isEmpty)
    }

    /// 🔴 **一覧に一度載った自分のコメントは、以後サーバーを信じる。**
    /// 持ち主が消したコメントを手元の控えから復活させ、数も1つずらしていた
    func testPostedCommentRemovedOnServerDoesNotComeBack() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        model.draftComment = "きれい"
        StubProtocol.respond(status: 200, body: #"{"comment":{"id":"c1","uid":"u1","name":"たろう","text":"きれい"}}"#)
        await model.postComment()

        StubProtocol.respond(status: 200,
                             body: #"{"items":[{"id":"c1","uid":"u1","name":"たろう","text":"きれい"}],"count":3}"#)
        await model.load()
        XCTAssertEqual(model.commentCount, 3)

        // 持ち主が消した
        StubProtocol.respond(status: 200, body: #"{"items":[],"count":2}"#)
        await model.load()
        XCTAssertTrue(model.comments.isEmpty, "消されたコメントを戻している")
        XCTAssertEqual(model.commentCount, 2)
    }

    /// 🔴 **束の隣へ送っても、前の1枚で書いたコメントを持ち込まない。**
    /// 控えが1本だったので、p1 で書いたコメントが p2 の先頭に差し込まれ、数も +1 された
    func testPostedCommentStaysWithItsPhoto() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        model.draftComment = "きれい"
        StubProtocol.respond(status: 200, body: #"{"comment":{"id":"c1","uid":"u1","name":"たろう","text":"きれい"}}"#)
        await model.postComment()

        model.show(photoId: "p2", initialLikes: nil, liked: false)
        StubProtocol.respond(status: 200, body: #"{"items":[],"count":0}"#)
        await model.load()
        XCTAssertTrue(model.comments.isEmpty, "p1 のコメントが p2 に出ている")
        XCTAssertEqual(model.commentCount, 0)
    }

    /// **送っている間に隣へ送っても、戻れば書いたコメントが出る**
    /// （控えは送った先の1枚に付く。一覧への反映が遅れていても消えない）
    func testCommentPostedWhileAwayShowsOnReturn() async {
        prepare()
        // コメントの返事を止めておき、その間に隣へ送る
        let gate = Gate()
        let model = PhotoDetailViewModel(photoId: "p1",
                                         social: SocialService(api: api(gates: PathGates(["POST /photos/p1/comments": gate]))))
        model.setSignedIn(true)
        model.draftComment = "きれい"
        StubProtocol.respond(path: "/comments", status: 200,
                             body: #"{"comment":{"id":"c1","uid":"u1","name":"たろう","text":"きれい"}}"#)
        let posting = Task { await model.postComment() }
        await gate.untilWaiting()
        model.show(photoId: "p2", initialLikes: nil, liked: false)
        await gate.open()
        await posting.value

        model.show(photoId: "p1", initialLikes: nil, liked: false)
        StubProtocol.reset()
        StubProtocol.respond(status: 200, body: #"{"items":[],"count":0}"#)
        await model.load()
        XCTAssertEqual(model.comments.map(\.id), ["c1"], "書いたコメントが戻っても出ない")
        XCTAssertEqual(model.commentCount, 1)
    }

    /// **送っている間の読み直しに既に載っていたら、二重に足さない**
    func testPostedCommentIsNotDuplicatedWhenAlreadyListed() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        StubProtocol.respond(status: 200,
                             body: #"{"items":[{"id":"c1","uid":"u1","name":"たろう","text":"きれい"}],"count":1}"#)
        await model.load()
        model.draftComment = "きれい"
        StubProtocol.respond(status: 200, body: #"{"comment":{"id":"c1","uid":"u1","name":"たろう","text":"きれい"}}"#)
        await model.postComment()
        XCTAssertEqual(model.comments.map(\.id), ["c1"], "同じコメントが2つ出ている")
        XCTAssertEqual(model.commentCount, 1)
    }

    /// 🔴 **送れなかったコメントは、入力欄の知らせに出し、書いた文は残す**（2026-10-21）。
    /// 操作の段の `errorMessage` に出していたので、欄から遠く、黙って失敗したように見えた
    func testFailedCommentShowsNearComposerAndKeepsDraft() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        model.draftComment = "きれい"
        StubProtocol.fail(with: URLError(.notConnectedToInternet))
        await model.postComment()

        XCTAssertNotNil(model.commentPostError, "送れなかったことを欄の近くに出していない")
        XCTAssertNil(model.errorMessage, "操作の段（欄から遠い所）に出している")
        XCTAssertEqual(model.draftComment, "きれい", "送れなかったのに書いた文を消している")

        // 送り直して通ったら、古い失敗は消える
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/comments/p1", status: 200, body: #"{"items":[],"count":0}"#)
        StubProtocol.respond(path: "/photos/p1/comments", status: 200,
                             body: #"{"comment":{"id":"c1","uid":"u1","name":"たろう","text":"きれい"}}"#)
        await model.postComment()
        XCTAssertNil(model.commentPostError)
        XCTAssertEqual(model.draftComment, "")
    }

    /// 返事だけが届かなかったコメントを送り直しても、2件付けない（2026-12-28）。前に書いた同じ文とは取り違えない
    func testResendingAnArrivedCommentDoesNotPostTwice() async {
        prepare()
        func page(_ items: String...) -> String { "{\"items\":[\(items.joined(separator: ","))],\"count\":\(items.count)}" }
        func mine(_ id: String, at time: String) -> String {
            "{\"id\":\"\(id)\",\"uid\":\"u1\",\"name\":\"たろう\",\"text\":\"きれい\",\"t\":\"\(time)\"}"
        }
        let old = mine("old", at: "2026-12-01T00:00:00.000Z")
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setUser("u1")
        model.now = { ServerDate.parse("2026-12-28T00:00:00.000Z")! }
        model.draftComment = "きれい"
        StubProtocol.fail(with: URLError(.timedOut))
        await model.postComment()
        XCTAssertNotNil(model.commentPostError)

        // まだ電波が悪くて確かめられない: 送らない
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/comments/p1", status: 500, body: "{}")
        StubProtocol.respond(path: "/photos/p1/comments", status: 200, body: "{\"comment\":\(mine("c2", at: "2026-12-28T00:00:09.000Z"))}")
        await model.postComment()
        XCTAssertFalse(StubProtocol.requests.contains { $0.hasPrefix("POST") }, "届いたか分からないのに、もう1件送った")
        XCTAssertNotNil(model.commentPostError)
        XCTAssertEqual(model.draftComment, "きれい")

        // 届いていた: 送らずに、送れた扱いにする
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/comments/p1", status: 200, body: page(mine("c1", at: "2026-12-28T00:00:01.000Z"), old))
        await model.postComment()
        XCTAssertFalse(StubProtocol.requests.contains { $0.hasPrefix("POST") }, "同じコメントを2件付けた")
        XCTAssertNil(model.commentPostError)
        XCTAssertEqual(model.draftComment, "")
        XCTAssertEqual(model.comments.map(\.id), ["c1"])

        // 届いていなかった: 前に書いた同じ文があっても送る
        model.draftComment = "きれい"
        StubProtocol.fail(with: URLError(.timedOut))
        await model.postComment()
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/comments/p1", status: 200, body: page(mine("c1", at: "2026-12-28T00:00:01.000Z"), old))
        StubProtocol.respond(path: "/photos/p1/comments", status: 200, body: "{\"comment\":\(mine("c2", at: "2026-12-28T00:00:09.000Z"))}")
        await model.postComment()
        XCTAssertEqual(StubProtocol.requests.filter { $0.hasPrefix("POST") }.count, 1, "前に書いた同じ文を、届いた1件と取り違えた")
        XCTAssertEqual(model.comments.map(\.id), ["c2", "c1"])
    }

    /// 届いたか分からないコメントの覚えは、隣の写真や別の文を送っても、画面を開き直しても残る（2026-12-29）
    func testUnconfirmedCommentSurvivesOtherComments() async {
        prepare()
        func mine(_ id: String, _ text: String) -> String { "{\"id\":\"\(id)\",\"uid\":\"u1\",\"name\":\"たろう\",\"text\":\"\(text)\"}" }
        func serve() {
            StubProtocol.reset()
            StubProtocol.respond(path: "/user/comments/p1", status: 200, body: "{\"items\":[\(mine("c1", "きれい"))],\"count\":1}")
            StubProtocol.respond(path: "/photos/p1/comments", status: 200, body: "{\"comment\":\(mine("c2", "いいね"))}")
            StubProtocol.respond(path: "/photos/p2/comments", status: 200, body: "{\"comment\":\(mine("d1", "すてき"))}")
        }
        func timeOut() async -> PhotoDetailViewModel {
            StubProtocol.reset()
            TypingDrafts.session.value = TypingDrafts()
            let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
            model.setUser("u1")
            model.draftComment = "きれい"
            StubProtocol.fail(with: URLError(.timedOut))
            await model.postComment()
            serve()
            return model
        }
        func resend(_ model: PhotoDetailViewModel, _ message: String) async {
            StubProtocol.reset()
            serve()
            XCTAssertEqual(model.draftComment, "きれい", message)
            await model.postComment()
            XCTAssertFalse(StubProtocol.requests.contains { $0.hasPrefix("POST") }, message)
            XCTAssertEqual(model.draftComment, "", message)
        }

        let next = await timeOut()
        next.show(photoId: "p2", initialLikes: nil, liked: false)
        next.draftComment = "すてき"
        await next.postComment()
        XCTAssertEqual(next.draftComment, "")
        next.show(photoId: "p1", initialLikes: nil, liked: false)
        await resend(next, "隣の写真へ送ったら、確かめずに2件目を送った")

        let other = await timeOut()
        other.draftComment = "いいね"
        await other.postComment()
        XCTAssertEqual(other.draftComment, "")
        other.draftComment = "きれい"
        await resend(other, "別の文を送ったら、確かめずに2件目を送った")

        _ = await timeOut()
        let reopened = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        reopened.setUser("u1")
        await resend(reopened, "開き直したら、確かめずに2件目を送った")
    }

    /// 確かめの読みが断られても、次に押したときはまた先に確かめる（2026-12-29）
    func testRefusedCheckKeepsCheckingBeforeResending() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setUser("u1")
        model.draftComment = "きれい"
        StubProtocol.fail(with: URLError(.timedOut))
        await model.postComment()
        for _ in 0..<2 {
            StubProtocol.reset()
            StubProtocol.respond(path: "/user/comments/p1", status: 429, body: #"{"error":"x"}"#)
            StubProtocol.respond(path: "/photos/p1/comments", status: 200,
                                 body: #"{"comment":{"id":"c1","uid":"u1","name":"たろう","text":"きれい"}}"#)
            await model.postComment()
            XCTAssertFalse(StubProtocol.requests.contains { $0.hasPrefix("POST") }, "確かめられていないのに送った")
            XCTAssertNotNil(model.commentPostError)
        }
    }

    /// 知らせの上から返したコメントが届いたか分からない回: 押して欄に戻した文を送っても、2件付けない（2026-12-29）
    func testReplyFromNotificationIsCheckedBeforeResending() async {
        prepare()
        let step = NotificationActions.Step.replyComment(photoId: "p1", commentId: "c0", text: "ありがとう")
        StubProtocol.fail(with: URLError(.timedOut))
        var failure: Error?
        do { try await NotificationActionPerformer.perform(step, api: api()) } catch { failure = error }
        guard let failure else { return XCTFail("送れなかったのに、送れたことになった") }
        let tapped = NotificationActions.failureUserInfo(["type": "comment", "photoId": "p1", "commentId": "c0"], step: step)
        let sentAt = ServerDate.parse("2026-12-29T00:00:00Z")!
        NotificationActions.restoreReply(NotificationActions.markingUnsure(tapped, error: failure, sentAt: sentAt))

        StubProtocol.reset()
        StubProtocol.respond(path: "/user/comments/p1", status: 200, body: """
        {"items":[{"id":"c1","uid":"u1","name":"たろう","text":"ありがとう","t":"2026-12-29T00:00:01.000Z",
                   "replyTo":{"id":"c0","uid":"u2","name":"霧の人"}}],"count":1}
        """)
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setUser("u1")
        XCTAssertEqual(model.draftComment, "ありがとう")
        await model.postComment()
        XCTAssertFalse(StubProtocol.requests.contains { $0.hasPrefix("POST") }, "同じ返信を2件付けた")
        XCTAssertEqual(model.draftComment, "")

        // はっきり断られた回は届いていないので、時刻を載せない
        let refused = NotificationActions.markingUnsure(tapped, error: APIError.server(status: 429, message: "x"), sentAt: sentAt)
        XCTAssertEqual(refused, tapped)
    }

    /// サーバーが断った回は届いていないので、確かめずに送り直す
    func testRefusedCommentIsResentWithoutChecking() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setUser("u1")
        model.draftComment = "きれい"
        StubProtocol.respond(status: 429, body: #"{"error":"x"}"#)
        await model.postComment()
        StubProtocol.reset()
        StubProtocol.respond(path: "/photos/p1/comments", status: 200,
                             body: #"{"comment":{"id":"c1","uid":"u1","name":"たろう","text":"きれい"}}"#)
        await model.postComment()
        XCTAssertEqual(StubProtocol.requests.count, 1)
        XCTAssertEqual(model.comments.map(\.id), ["c1"])
    }

    /// **打ち直したら・人が替わったら、送れなかった知らせを消す**（古い失敗を新しい文や次の人の欄に残さない）
    func testCommentPostErrorClearsOnEditAndUserChange() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        model.draftComment = "きれい"
        StubProtocol.fail(with: URLError(.notConnectedToInternet))
        await model.postComment()
        XCTAssertNotNil(model.commentPostError)

        model.draftComment = "きれい！"
        XCTAssertNil(model.commentPostError, "打ち直したのに古い失敗が残っている")

        await model.postComment()
        XCTAssertNotNil(model.commentPostError)
        model.setUser("someone-else")
        XCTAssertNil(model.commentPostError, "前の人の失敗を次の人の欄に出している")
    }

    /// **隣へ送った後に失敗したら、その1枚の欄ではなく操作の段に出す**（いま見ている1枚に書いた文が
    /// 送れなかったと読まれない）
    func testCommentFailureAfterMovingAwayGoesToActionRow() async {
        prepare()
        let gate = Gate()
        let model = PhotoDetailViewModel(photoId: "p1",
                                         social: SocialService(api: api(gates: PathGates(["POST /photos/p1/comments": gate]))))
        model.setSignedIn(true)
        model.draftComment = "きれい"
        StubProtocol.fail(with: URLError(.notConnectedToInternet))
        let posting = Task { await model.postComment() }
        await gate.untilWaiting()
        model.show(photoId: "p2", initialLikes: nil, liked: false)
        await gate.open()
        await posting.value

        XCTAssertNil(model.commentPostError, "隣の1枚の欄に前の1枚の失敗を出している")
        XCTAssertNotNil(model.errorMessage, "送れなかったことを黙っている")
    }

    /// 🔴 **自分の写真の削除を二度押ししても、1回しか送らない**（2026-10-21）。
    /// 2回目は「見つかりません」になり、消せた1枚の画面に失敗の文が残っていた
    func testPhotoDeleteTwiceSendsOnce() async {
        prepare()
        // 1回目だけ止める（守りが外れて2回目が通信しに来ても、止めずに通して落とす・固まらせない）
        let gate = Gate(holds: 1)
        let photos = PhotoService(api: api(gates: PathGates(["DELETE /photos/p1": gate])))
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        StubProtocol.respond(status: 200, body: "{}")
        let first = Task { await model.deletePhoto("p1", photos: photos) }
        await gate.untilWaiting()
        XCTAssertTrue(model.deletingPhotoIds.contains("p1"))
        let second = await model.deletePhoto("p1", photos: photos)
        await gate.open()
        let firstOutcome = await first.value

        guard case .refused = second else { return XCTFail("二度押しを断っていない") }
        guard case .deleted = firstOutcome else { return XCTFail("1回目が消せていない") }
        XCTAssertEqual(StubProtocol.requests.filter { $0.hasPrefix("DELETE ") }.count, 1, "二度押しで2回送っている")
        XCTAssertTrue(model.deletingPhotoIds.isEmpty)
    }

    /// 空のコメントは送らない。
    func testEmptyCommentIsNotSent() async {
        prepare()
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        model.draftComment = "   "
        await model.postComment()
        XCTAssertNil(StubProtocol.lastRequest)
    }
    /// 投稿を待っている1枚（テスト用。本物は `ImagePreparer` が作る）。
    private func pending(location: String = "") -> PendingPhoto {
        var photo = PendingPhoto(prepared: ImagePreparer.Prepared(
            data: Data([0xff]), fileName: "photo.jpg", contentType: "image/jpeg",
            exif: nil, coords: Photo.Coords(lat: 34.28, lng: 133.8), takenOn: nil))
        photo.location = location
        return photo
    }

    private func uploadModel() -> UploadViewModel {
        UploadViewModel(uploads: UploadService(api: api(), session: session),
                        albums: AlbumService(api: api()),
                        photos: PhotoService(api: api()),
                        discovery: DiscoveryService(api: api()))
    }

    /// **引けなかった回に「押していない」と言わない。**
    /// 電波が悪いだけでハートが白に戻ると、押した人は「取り消された」と読む。
    func testLikeStateSurvivesAFailedReload() async throws {
        prepare()
        // いいね数・コメント・自分のいいね、の3本のうち最後だけ落とす
        StubProtocol.respond(status: 200, body: #"{"likes":3}"#)
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        await model.load()
        XCTAssertFalse(model.liked, "まだ押していない")

        StubProtocol.respond(status: 200, body: #"{"liked":true}"#)
        await model.load()
        XCTAssertTrue(model.liked)

        StubProtocol.fail(with: URLError(.notConnectedToInternet))
        await model.load()
        XCTAssertTrue(model.liked, "圏外でハートが白に戻らない")
    }

    /// **撮影地は、写真の座標から先に埋める**（Web の `reverseGeocode` と同じ）。
    ///
    /// 実データでは公開30枚のうち13枚が空だった。撮影地 → 地図 →
    /// `/location/*` → 検索流入 がこのサイトの価値なので、空のまま出さない。
    func testPlaceNameIsFilledFromTheCoordinates() async throws {
        prepare()
        StubProtocol.respond(status: 200, body: #"{"place":"高松市"}"#)
        let model = uploadModel()
        model.items = [pending()]

        await model.fillPlaceName(for: model.items[0].id, lat: 34.28, lng: 133.8)

        XCTAssertEqual(model.items[0].location, "高松市")
    }

    /// **打ってあるものは奪わない。** 本人が入れた固有名詞の方が、
    /// 市区町村レベルの地名より強い（`/location/*` に効く語はそちら）。
    func testTypedPlaceIsNotOverwritten() async throws {
        prepare()
        StubProtocol.respond(status: 200, body: #"{"place":"高松市"}"#)
        let model = uploadModel()
        model.items = [pending(location: "高屋神社")]

        await model.fillPlaceName(for: model.items[0].id, lat: 34.28, lng: 133.8)

        XCTAssertEqual(model.items[0].location, "高屋神社")
    }

    /// 引けなくても投稿は止めない（空のまま進む）。
    func testFailureLeavesThePlaceEmpty() async throws {
        prepare()
        StubProtocol.respond(status: 500, body: #"{"error":"だめでした"}"#)
        let model = uploadModel()
        model.items = [pending()]

        await model.fillPlaceName(for: model.items[0].id, lat: 34.28, lng: 133.8)

        XCTAssertEqual(model.items[0].location, "")
        XCTAssertNil(model.errorMessage, "引けなかったことを画面のエラーにしない")
    }

    /// **地名は「その写真」に入る。** 並びが変わっても番号ではなく id で
    /// 引き直すので、待っている間に1枚外しても別の写真に入らない。
    func testPlaceGoesToItsOwnPhotoEvenIfTheListChanges() async throws {
        prepare()
        StubProtocol.respond(status: 200, body: #"{"place":"高松市"}"#)
        let model = uploadModel()
        model.items = [pending(), pending(location: "先に打った")]
        let second = model.items[1].id
        model.items.removeFirst()

        await model.fillPlaceName(for: second, lat: 34.28, lng: 133.8)

        XCTAssertEqual(model.items[0].location, "先に打った", "打ってあるものは奪わない")
    }

    /// **参加しているアルバムも投稿の行き先に出る。**
    ///
    /// `GET /albums` は自分が作ったものしか返さない（`albums.ts` が
    /// `ownerId !== userId` を落とす）ので、端末が覚えている分を足さないと
    /// 招待された人は**そのアルバムに1枚も投稿できない**。
    func testJoinedAlbumsAppearInTheUploadPicker() async throws {
        prepare()
        StubProtocol.respond(status: 200, body: #"{"albums":[{"id":"mine","title":"自分の"}]}"#)
        let model = uploadModel()

        await model.loadAlbums(joined: [
            JoinedAlbumsStore.Entry(id: "joined", title: "呼ばれた方", token: "t1"),
            // **自分が作ったものと重ならない。** 同じアルバムが2行出ると、
            // どちらを選んでも同じなのに選び直しを迫ることになる
            JoinedAlbumsStore.Entry(id: "mine", title: "自分の（控え）", token: "t2"),
        ])

        XCTAssertEqual(model.albums.map { $0.id }, ["mine", "joined"])
    }

    /// 🔴 **お知らせ: 既読にできなかった回は、アイコンの数を消させない。**
    /// 既読化（`PUT /user/notifications`）が失敗しても `load` が true を返し、
    /// 呼び側の `clearBadge` でアイコンだけ 0 になっていた（サーバーとベルは未読のまま）
    func testNotificationsLoadReportsFailedMarkRead() async {
        let page = #"{"items":[{"type":"like","byId":"a","photoId":"p","t":"2026-09-21T10:00:00.000Z"}],"unread":1}"#
        for (putStatus, expected) in [(500, false), (200, true)] {
            prepare()
            // お知らせは読める。既読化だけ `putStatus`（同じ道なので順番返し。写真の一覧は待たないので、止めて順番に混ぜない）
            let photos = Gate()
            let watchdog = photos.opensByItself()
            defer { watchdog.cancel() }
            StubProtocol.respondInOrder([(200, page), (putStatus, "{}")])
            let env = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                                     gallery: PublicGalleryService(
                                        url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                        session: session,
                                        snapshot: PhotoSnapshotStore(fileName: UUID().uuidString),
                                        beforeStaticRequest: { await photos.wait() }),
                                     api: api(gates: PathGates(["/user/photos": photos])))
            let model = NotificationsViewModel()
            let ok = await model.load(environment: env, viewerId: nil)
            XCTAssertEqual(StubProtocol.requests.last, "PUT /user/notifications")
            XCTAssertEqual(model.rows.count, 1)
            XCTAssertEqual(ok, expected, "既読化 \(putStatus) の回の返り値が違う（false でないとアイコンだけ 0 になる）")
            // 止めたまま終えない（次の回の答えを取らないよう、両方が通り終わるまで待つ）
            await photos.open()
            for _ in 0..<400 where model.feedState == .loading || model.mineState == .loading {
                try? await Task.sleep(nanoseconds: 5_000_000)
            }
        }
    }
}

/// お知らせを押したときの行き先。**空振りを作らない。**
@MainActor
final class NotificationDestinationTests: XCTestCase {

    private func notification(_ json: String) throws -> AppNotification {
        try JSONDecoder.api.decode(AppNotification.self, from: Data(json.utf8))
    }

    private func model(feed: [Photo]) -> NotificationsViewModel {
        let model = NotificationsViewModel()
        model.setFeedForTesting(feed)
        return model
    }

    private func photo(id: String) throws -> Photo {
        try JSONDecoder.api.decode(
            Photo.self, from: Data(#"{"id":"\#(id)","src":"https://x/\#(id).jpg"}"#.utf8)
        )
    }

    /// **投稿直後の写真でも押せる。**
    ///
    /// いいね・コメントの相手は必ず自分の写真。ところが公開一覧は
    /// ビルド時に固まる静的 JSON で、投稿直後はまだ載っていない
    /// （下書きに至っては一生載らない）。公開一覧しか見ていなかった頃は、
    /// **押しても何も起きない行**になっていた。
    func testLikeOnAPhotoNotYetInTheFeedStillOpens() async throws {
        let n = try notification(#"{"type":"like","photoId":"p1"}"#)
        let model = NotificationsViewModel()
        model.setFeedForTesting([])                       // 公開一覧にはまだ無い
        model.setMineForTesting([try photo(id: "p1")])    // 自分の一覧にはある

        guard case .photo(let photo, let fromPublicFeed) = model.destination(for: n) else {
            return XCTFail("押しても何も起きない")
        }
        XCTAssertEqual(photo.id, "p1")
        XCTAssertFalse(fromPublicFeed, "個別ページがまだ無いのに公開扱いしている")
    }

    func testFollowGoesToTheProfile() async throws {
        let n = try notification(#"{"type":"follow","targetUserId":"u1","byId":"u1"}"#)
        guard case .user(let id) = model(feed: []).destination(for: n) else {
            return XCTFail("プロフィールへ行かない")
        }
        XCTAssertEqual(id, "u1")
    }

    /// **退会した人のプロフィールへは行かせない。**
    func testFollowFromDeletedUserGoesNowhere() async throws {
        let n = try notification(#"{"type":"follow","targetUserId":"u1","deleted":true}"#)
        guard case .none = model(feed: []).destination(for: n) else {
            return XCTFail("退会した人へ飛ばしている")
        }
    }

    func testLikeGoesToThePhoto() async throws {
        let n = try notification(#"{"type":"like","photoId":"p1"}"#)
        guard case .photo(let photo, _) = model(feed: [try photo(id: "p1")]).destination(for: n) else {
            return XCTFail("写真へ行かない")
        }
        XCTAssertEqual(photo.id, "p1")
    }

    /// **手元の一覧に無い写真は、どの種類の知らせでも引き当てに行く。** 消された・非公開にされた写真は、
    /// そこで「削除されたか、見られなくなった」と言う（2026-12-28。前は押しても何も起きなかった）。
    /// 崩れた id は通信に載せない
    func testMissingPhotoIsLookedUpForEveryKind() async throws {
        for type in ["like", "comment", "inspired", "storyshare", "commentreply", "commentmention"] {
            let n = try notification(#"{"type":"\#(type)","photoId":"gone"}"#)
            XCTAssertEqual(model(feed: []).route(for: n), .findPhoto(photoId: "gone", commentId: nil), type)
        }
        let broken = try notification(#"{"type":"like","photoId":"../x"}"#)
        XCTAssertNil(model(feed: []).route(for: broken))
    }

    /// ストーリーへの返信は、そのストーリーがまだ出ていると分かるまで行き先が無い（24時間で消えるため）。
    /// 出ている間は返信の一覧へ行く（2026-10-16・`UXDeadEndsTests`）
    func testStoryReplyGoesNowhere() async throws {
        let n = try notification(#"{"type":"storyreply","photoId":"s1"}"#)
        guard case .none = model(feed: []).destination(for: n) else {
            return XCTFail("消えるものへ飛ばしている")
        }
    }

}

/// 人の検索。**サーバーが探さない語で「見つかりませんでした」と言わない**
/// （`userSearch.ts` は先頭の `@` を落とし、英数字だけなら2字から探す）
@MainActor
final class PeopleSearchQueryTests: XCTestCase {

    func testServerRuleIsMirrored() async {
        XCTAssertFalse(SearchViewModel.isSearchablePeopleQuery("a"))
        XCTAssertFalse(SearchViewModel.isSearchablePeopleQuery("@"))
        XCTAssertFalse(SearchViewModel.isSearchablePeopleQuery("@a"))
        XCTAssertFalse(SearchViewModel.isSearchablePeopleQuery("  "))
        XCTAssertTrue(SearchViewModel.isSearchablePeopleQuery("ab"))
        XCTAssertTrue(SearchViewModel.isSearchablePeopleQuery("@ab"))
        XCTAssertTrue(SearchViewModel.isSearchablePeopleQuery("あ"), "日本語は1字から")
    }

    func testShortQueryIsNotSentAndNotCalledNoResults() async throws {
        let model = SearchViewModel()
        var sent: [String] = []
        await model.search("a", debounce: .zero) { query in sent.append(query); return [] }
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(sent.isEmpty, "サーバーが探さない語を送った")
        XCTAssertTrue(model.peopleQueryTooShort)
        XCTAssertFalse(model.isSearching)

        await model.search("ab", debounce: .zero) { query in sent.append(query); return [] }
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(sent, ["ab"])
        XCTAssertFalse(model.peopleQueryTooShort, "探せる語になったのに短いと言い続けた")
    }

}

// MARK: - ホームの「おすすめの人」（1.1.83・資料「SNS をもっと SNS に」④）

extension ViewModelTests {

    /// 🔴 ブロックした人・通報した写真の持ち主を、おすすめの人に並べない（`hidden.visible` で先に落とす）。
    /// フォロー中の人・自分も並べない
    func testSuggestedPeopleDropsBlockedAndFollowed() async {
        let model = GalleryViewModel(gallery: gallery("""
        [{"id":"b1","src":"https://x/b.jpg","createdAt":"2026-10-01T00:00:00Z","userId":"blocked"},
         {"id":"r1","src":"https://x/r.jpg","createdAt":"2026-09-01T00:00:00Z","userId":"reportedOnly"},
         {"id":"f1","src":"https://x/f.jpg","createdAt":"2026-08-01T00:00:00Z","userId":"f"},
         {"id":"m1","src":"https://x/m.jpg","createdAt":"2026-08-01T00:00:00Z","userId":"me"},
         {"id":"o1","src":"https://x/o.jpg","createdAt":"2026-07-01T00:00:00Z","userId":"o"}]
        """))
        await model.load()
        model.use(viewerId: "me", following: ["f"])
        XCTAssertEqual(model.suggestedPeople(viewerId: "me", hiding: ModerationSnapshot()).map(\.userId),
                       ["blocked", "reportedOnly", "o"], "前提: 絞らなければ並ぶ")
        let hidden = ModerationSnapshot(blocked: ["blocked"], reported: ["r1"])
        XCTAssertEqual(model.suggestedPeople(viewerId: "me", hiding: hidden).map(\.userId), ["o"],
                       "ブロックした人・通報した写真の持ち主を並べた")
    }
}
