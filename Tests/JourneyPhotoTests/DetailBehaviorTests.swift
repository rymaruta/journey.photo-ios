import XCTest
#if canImport(UIKit)
import Combine
#endif
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 動きの細かい直し（2026-11-30・owner「細かいとこのデザインなどよろしく、こだわりたい」）。
///
/// 1. 打ちかけの文を、戻っても消さない（`TypingDrafts`・メッセージ・グループ・写真のコメント・ストーリーの返信）
/// 2. 受信箱の行から会話を消す（`DMInboxStore.remove`・既読は送らない）
/// 3. 圏外の帯と失敗の帯を重ねない（`DMOfflineStrip.showsFailure`）
/// 4. 写真の通知を押したら、読んでいる印と二度押しの止め、失敗の言い分け（`NotificationsViewModel.findPhoto`）
/// 5. 退会した・見つからない人の頁（`UserProfileViewModel.isMissing`）
///
/// 画面は Linux で描けないので、決まりを持つ型の値と動きで確かめる
@MainActor
final class DetailBehaviorTests: XCTestCase {

    private var session: URLSession!

    override func setUp() async throws {
        try await super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        StubProtocol.reset()
        TypingDrafts.session.value = TypingDrafts()
        AppConfig.testOverrides = [
            "JPEnvironmentName": "staging",
            "JPSiteBaseURL": "https://site.example.test",
            "JPUserApiBaseURL": "https://api.example.test",
            "JPCognitoUserPoolId": "pool",
            "JPCognitoClientId": "client",
            "JPCognitoRegion": "ap-northeast-1",
        ]
    }

    override func tearDown() async throws {
        StubProtocol.reset()
        TypingDrafts.session.value = TypingDrafts()
        AppConfig.testOverrides = nil
        try await super.tearDown()
    }

    private func api() -> APIClient {
        APIClient(baseURL: URL(string: "https://api.example.test")!,
                  tokenProvider: StubTokenProvider(token: "t"), session: session, retryPause: { _ in })
    }

    private func environment(beforeStaticRequest: (@Sendable () async -> Void)? = nil) -> AppEnvironment {
        AppEnvironment(tokenProvider: StubTokenProvider(token: "t"),
                       gallery: PublicGalleryService(
                        url: URL(string: "https://site.example.test/app/data/photos.json")!,
                        session: session,
                        snapshot: PhotoSnapshotStore(fileName: UUID().uuidString),
                        beforeStaticRequest: beforeStaticRequest),
                       api: api())
    }

    // MARK: - 1. 打ちかけの文

    /// 場所（会話・グループ・写真・ストーリー）ごとに覚え、取り違えない。空白だけは覚えない
    func testTypingDraftsRememberPerPlace() {
        let store = Locked(TypingDrafts())
        TypingDrafts.remember("明日行きます", on: .dm("c1"), in: store)
        TypingDrafts.remember("集合は9時", on: .group("g1"), in: store)
        TypingDrafts.remember("きれいな色", on: .comment("p1"), in: store)
        XCTAssertEqual(TypingDrafts.recalled(.dm("c1"), from: store), "明日行きます")
        XCTAssertEqual(TypingDrafts.recalled(.group("g1"), from: store), "集合は9時")
        XCTAssertEqual(TypingDrafts.recalled(.comment("p1"), from: store), "きれいな色")
        // 同じ id でも種類が違えば別の書きかけ
        XCTAssertEqual(TypingDrafts.recalled(.comment("c1"), from: store), "")
        XCTAssertEqual(TypingDrafts.recalled(.dm("c2"), from: store), "")
        TypingDrafts.remember(" \n", on: .dm("c1"), in: store)
        XCTAssertEqual(TypingDrafts.recalled(.dm("c1"), from: store), "", "空白だけの書きかけを戻した")
    }

    /// 送れた文だけ忘れる。送っている間に打ち直していたら、その文は残す
    func testSentDraftIsForgottenOnlyWhenItMatches() {
        let store = Locked(TypingDrafts())
        TypingDrafts.remember("きれい ", on: .comment("p1"), in: store)
        TypingDrafts.sent("きれい", on: .comment("p1"), in: store)
        XCTAssertEqual(TypingDrafts.recalled(.comment("p1"), from: store), "", "送れた文が欄に戻る")
        TypingDrafts.remember("続きを書いている", on: .comment("p1"), in: store)
        TypingDrafts.sent("きれい", on: .comment("p1"), in: store)
        XCTAssertEqual(TypingDrafts.recalled(.comment("p1"), from: store), "続きを書いている", "送っていない文を消した")
    }

    /// メッセージとグループ: 送るを押して欄を空にしただけでは忘れない。送れたら忘れ、断られて欄に戻したら覚え直す
    /// （2026-11-30 確かめ役: 前は押した時点で忘れ、送っている間に会話から戻ると送れなかった文が消えた）
    func testMessageDraftIsForgottenOnlyAfterSending() {
        for place in [TypingDrafts.Place.dm("c1"), .group("g1")] {
            let store = Locked(TypingDrafts())
            TypingDrafts.fieldChanged("明日行きます", on: place, clearedToSend: false, in: store)
            // 送るを押す → 欄は空になる
            TypingDrafts.fieldChanged("", on: place, clearedToSend: true, in: store)
            XCTAssertEqual(TypingDrafts.recalled(place, from: store), "明日行きます", "\(place): 送れる前に打ちかけの文を忘れた")
            // 送れた
            TypingDrafts.sent("明日行きます", on: place, in: store)
            XCTAssertEqual(TypingDrafts.recalled(place, from: store), "", "\(place): 送れた文が欄に戻る")
            // 断られて欄に戻した（会話から戻っていても覚え直す）
            TypingDrafts.remember("明日行きます https://x", on: place, in: store)
            XCTAssertEqual(TypingDrafts.recalled(place, from: store), "明日行きます https://x")
            // 自分で全部消したときは忘れる
            TypingDrafts.fieldChanged("", on: place, clearedToSend: false, in: store)
            XCTAssertEqual(TypingDrafts.recalled(place, from: store), "", "\(place): 消した文を覚えている")
        }
    }

    /// 別の人が入ったら前の人の書きかけを捨てる。ログアウト（nil）・同じ人の入り直しでは残す
    func testDraftsAreDroppedWhenAnotherPersonSignsIn() {
        let store = Locked(TypingDrafts())
        TypingDrafts.userChanged(to: "a", in: store)
        TypingDrafts.remember("Aさんの書きかけ", on: .dm("c1"), in: store)
        TypingDrafts.userChanged(to: nil, in: store)
        TypingDrafts.userChanged(to: "a", in: store)
        XCTAssertEqual(TypingDrafts.recalled(.dm("c1"), from: store), "Aさんの書きかけ", "入り直しただけで書きかけが消えた")
        TypingDrafts.userChanged(to: nil, in: store)
        TypingDrafts.userChanged(to: "b", in: store)
        XCTAssertEqual(TypingDrafts.recalled(.dm("c1"), from: store), "", "前の人の書きかけを次の人に見せた")
    }

    /// 写真から戻ってまた開くと、打ちかけのコメントが欄に戻る。隣へ送って戻っても戻る
    func testCommentDraftSurvivesLeavingThePhoto() {
        let first = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        first.draftComment = "この空の色が好き"
        // 戻って、また開く（画面と模型は作り直される）
        let again = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        XCTAssertEqual(again.draftComment, "この空の色が好き", "写真から戻ったら打ちかけのコメントが消えた")
        XCTAssertEqual(PhotoDetailViewModel(photoId: "p2", social: SocialService(api: api())).draftComment, "",
                       "別の写真に書きかけを出した")
        // 束の隣へ送る → 空 → 戻る → 書きかけ
        again.show(photoId: "p2", initialLikes: nil, liked: false)
        XCTAssertEqual(again.draftComment, "")
        again.draftComment = "2枚目へ"
        again.show(photoId: "p1", initialLikes: nil, liked: false)
        XCTAssertEqual(again.draftComment, "この空の色が好き", "隣へ送って戻ったら書きかけが消えた")
        again.show(photoId: "p2", initialLikes: nil, liked: false)
        XCTAssertEqual(again.draftComment, "2枚目へ")
    }

    /// 送れたコメントは、また開いても欄に戻さない
    func testPostedCommentIsNotRecalled() async {
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        model.draftComment = "きれい"
        StubProtocol.respond(status: 200, body: #"{"comment":{"id":"c1","uid":"u1","name":"たろう","text":"きれい"}}"#)
        await model.postComment()
        XCTAssertEqual(model.draftComment, "")
        XCTAssertEqual(PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api())).draftComment, "",
                       "送れたコメントが欄に戻った")
    }

    /// 送れなかったコメントは、また開いても欄に残る
    func testFailedCommentStaysForNextTime() async {
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        model.draftComment = "きれい"
        StubProtocol.fail(with: URLError(.notConnectedToInternet))
        await model.postComment()
        XCTAssertEqual(PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api())).draftComment, "きれい",
                       "送れなかったコメントが消えた")
    }

    /// 1文字打つたびに写真詳細の画面全体を描き直さない（2026-12-13・見た目はそのまま軽くする）。
    /// 欄の文は `CommentDraft` に持ち、模型の変化の知らせは出さない。送れなかった知らせを消すときだけ出す
    func testTypingACommentDoesNotRedrawTheWholeScreen() async {
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        // 変化の知らせを数えるのは本物の Combine だけ（Linux の模型は `sink` を持たない）
        #if canImport(UIKit)
        var modelChanges = 0
        var draftChanges = 0
        let a = model.objectWillChange.sink { modelChanges += 1 }
        let b = model.comment.objectWillChange.sink { draftChanges += 1 }
        defer { a.cancel(); b.cancel() }
        #endif
        model.draftComment = "き"
        model.draftComment = "きれ"
        model.comment.text = "きれい"
        #if canImport(UIKit)
        XCTAssertEqual(modelChanges, 0, "打つたびに画面全体を描き直している")
        XCTAssertEqual(draftChanges, 3)
        #endif
        XCTAssertEqual(model.draftComment, "きれい")
        XCTAssertEqual(PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api())).draftComment, "きれい",
                       "欄から打った文を覚えていない")

        // 送れなかったあとに打ち直すと、古い失敗を消す（そのときだけ画面に知らせる）
        model.setSignedIn(true)
        StubProtocol.fail(with: URLError(.notConnectedToInternet))
        await model.postComment()
        XCTAssertNotNil(model.commentPostError)
        #if canImport(UIKit)
        modelChanges = 0
        #endif
        model.comment.text = "きれい！"
        XCTAssertNil(model.commentPostError, "打ち直したのに古い失敗が残っている")
        #if canImport(UIKit)
        XCTAssertEqual(modelChanges, 1)
        #endif
        model.comment.text = "きれい！！"
        #if canImport(UIKit)
        XCTAssertEqual(modelChanges, 1)
        #endif
    }

    // MARK: - 2. 受信箱の行から会話を消す

    private static let conv = "11111111-1111-4111-8111-111111111111_22222222-2222-4222-8222-222222222222"

    private func inbox(unread: Int) throws -> DMInbox {
        try JSONDecoder.api.decode(DMInbox.self, from: Data("""
        {"items":[
          {"id":"\(Self.conv)","peerId":"22222222-2222-4222-8222-222222222222","name":"旅人B",
           "t":"2026-11-30T11:50:00.000Z","excerpt":"また行きたい","unread":\(unread),"state":"inbox"},
          {"id":"a_b","peerId":"b","name":"C","t":"2026-11-29T11:50:00.000Z","excerpt":"x","unread":0,"state":"inbox"}
        ],"unread":\(unread > 0 ? 1 : 0),"requestCount":0}
        """.utf8))
    }

    /// 消せたら行が消える。**既読は送らない**（`DELETE /dm/{id}` の1本だけ）
    func testRemovingFromInboxDeletesWithoutMarkingRead() async throws {
        let store = DMInboxStore()
        store.setForTesting(try inbox(unread: 2), owner: "me")
        StubProtocol.respond(status: 200, body: #"{"ok":true}"#)
        try await store.remove(Self.conv, service: DMService(api: api()))
        XCTAssertEqual(StubProtocol.requests, ["DELETE /dm/\(Self.conv)"], "消すとき既読も送っている")
        XCTAssertEqual(store.inbox.items.map(\.id), ["a_b"])
    }

    /// 消せなかったら行を残す（もう一度払える）。投げ直して呼ぶ側に一言を出させる
    func testFailedRemovalKeepsTheRow() async throws {
        let store = DMInboxStore()
        store.setForTesting(try inbox(unread: 0), owner: "me")
        StubProtocol.respond(status: 500, body: #"{"error":"x"}"#)
        do {
            try await store.remove(Self.conv, service: DMService(api: api()))
            XCTFail("消せなかったのに投げていない")
        } catch {}
        XCTAssertEqual(store.inbox.items.map(\.id), [Self.conv, "a_b"], "消せなかった行を外した")
    }

    /// 確かめの文は会話の「…」と同じ（1か所で持つ）
    func testDeleteConfirmWordsAreShared() {
        XCTAssertEqual(DMText.deleteConfirmTitle, "この会話を削除しますか？")
        XCTAssertEqual(DMText.deleteConversation, "会話を削除")
        XCTAssertEqual(DMText.deleteConfirmMessage, "あなたの画面から会話が消えます。相手の画面には残ります。")
    }

    // MARK: - 3. 圏外の帯と失敗の帯

    /// 圏外なら「読み込めませんでした」の帯を出さない（上の圏外の帯だけ・探すの観光スポットの段と同じ決まり）
    func testFailureBannerHidesWhileOffline() {
        XCTAssertFalse(DMOfflineStrip.showsFailure(offline: true), "圏外の帯と失敗の帯を重ねている")
        XCTAssertTrue(DMOfflineStrip.showsFailure(offline: false))
    }

    /// 探すの人・写真の「読み込めませんでした」の帯も、圏外なら出さない（上の圏外の帯と重ねない・2026-11-30 確かめ役）。
    /// 画面は Linux で描けないので、帯ごとに同じ決まり（`DMOfflineStrip.showsFailure`）の中に置いているかを見る
    func testSearchFailureBannersHideWhileOffline() throws {
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Search/SearchView.swift")
        let lines = view.components(separatedBy: "\n")
        let banners = lines.indices.filter { lines[$0].contains("ErrorBanner(") }
        XCTAssertEqual(banners.count, 2, "探すの失敗の帯の数が変わった（人と写真の2本）")
        for index in banners {
            XCTAssertTrue(lines[index - 1].contains("if DMOfflineStrip.showsFailure(offline: connectivity.isOffline) {"),
                          "探すの \(index + 1) 行の失敗の帯が、圏外でも出る")
        }
    }

    // MARK: - 4. 写真の通知を押したとき

    private static let photos = #"[{"id":"p1","src":"https://x/p1.jpg","userId":"u1"}]"#

    /// 一覧にあれば開く（コメントの通知はそのコメントへ）
    func testFindPhotoOpensWhenFound() async {
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: Self.photos)
        let model = NotificationsViewModel()
        let found = await model.findPhoto("p1", commentId: "c9", environment: environment())
        guard case .found(.comment(let photo, true, "c9"))? = found else {
            return XCTFail("見つかった写真を開いていない: \(String(describing: found))")
        }
        XCTAssertEqual(photo.id, "p1")
        XCTAssertNil(model.findingPhotoId, "読み終えても印が残っている")
    }

    /// 一覧に無い＝消された・見られなくなった（通信の失敗とは言い分ける）
    func testFindPhotoSaysGoneWhenMissing() async {
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: Self.photos)
        let found = await NotificationsViewModel().findPhoto("p9", commentId: nil, environment: environment())
        XCTAssertEqual(found, .gone)
        XCTAssertEqual(NotificationText.photoGoneMessage, "この写真は削除されたか、見られなくなりました")
    }

    /// 読めなかった＝失敗（「もう一度」を添える）。圏外で一覧に無いのも「消えた」と言わない（端末の控えかもしれない）
    func testFindPhotoSaysFailedWhenUnreadable() async {
        StubProtocol.fail(with: URLError(.notConnectedToInternet))
        let failed = await NotificationsViewModel().findPhoto("p1", commentId: nil, environment: environment())
        XCTAssertEqual(failed, .failed)

        StubProtocol.reset()
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: Self.photos)
        let offline = await NotificationsViewModel().findPhoto("p9", commentId: nil, environment: environment(),
                                                               offline: true)
        XCTAssertEqual(offline, .failed, "圏外なのに「削除された」と言っている")
    }

    /// 読んでいる間は印を立て（押した行に回る印）、もう一度押しても2本目を読まない
    func testFindPhotoIgnoresSecondTapWhileLoading() async {
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: Self.photos)
        let gate = Gate(holds: 1)
        let env = environment(beforeStaticRequest: { await gate.wait() })
        let model = NotificationsViewModel()
        let first = Task { await model.findPhoto("p1", commentId: nil, environment: env) }
        await gate.untilWaiting()
        XCTAssertEqual(model.findingPhotoId, "p1")
        XCTAssertTrue(model.isFinding(.findPhoto(photoId: "p1", commentId: nil)), "押した行に印が出ない")
        XCTAssertFalse(model.isFinding(.findPhoto(photoId: "p2", commentId: nil)))
        let second = await model.findPhoto("p1", commentId: nil, environment: env)
        XCTAssertNil(second, "読んでいる間の二度押しで、もう1本読んだ")
        await gate.open()
        guard case .found? = await first.value else { return XCTFail("1回目が開いていない") }
        XCTAssertNil(model.findingPhotoId)
        XCTAssertEqual(StubProtocol.requests.filter { $0.contains("photos.json") }.count, 1)
    }

    // MARK: - 5. 退会した・見つからない人の頁

    /// 404 は「見られません」の頁（もう一度試すを出さない＝失敗の帯に入れない）
    func testMissingProfileIsNotAFailure() async {
        StubProtocol.respond(path: "/profile/gone", status: 404, body: #"{"error":"not found"}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: "[]")
        let model = UserProfileViewModel()
        await model.load(userId: "gone", environment: environment(), viewerId: nil)
        XCTAssertTrue(model.isMissing, "退会した人の頁を見られないと言っていない")
        XCTAssertNil(model.errorMessage, "退会した人の頁に「もう一度試す」を出している")
    }

    /// 通信の失敗は今までどおり失敗の帯（もう一度試す）。見られないとは言わない
    func testServerErrorStillOffersRetry() async {
        StubProtocol.respond(path: "/profile/u1", status: 500, body: #"{"error":"x"}"#)
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: "[]")
        let model = UserProfileViewModel()
        await model.load(userId: "u1", environment: environment(), viewerId: nil)
        XCTAssertFalse(model.isMissing)
        XCTAssertNotNil(model.errorMessage)
    }
}
