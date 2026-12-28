import XCTest
@testable import JourneyPhoto

/// 写真の「一緒に行った人」（2026-12-21・最高の案 21h）。選べる人、5人まで、サーバーの答えの読み方
final class PhotoCompanionsTests: XCTestCase {
    private func user(_ id: String, deleted: Bool? = nil) -> FollowUser { FollowUser(id: id, name: id, deleted: deleted) }

    /// おたがいにフォローしている人だけ。自分、退会した人、ブロックした人は出さない
    func testCandidatesAreMutualFollowsOnly() {
        let followers = [user("mika"), user("ken"), user("sato", deleted: true), user("me"), user("blocked"), user("oneway")]
        let following: Set<String> = ["mika", "ken", "sato", "blocked", "me"]
        let picked = PhotoCompanions.candidates(followers: followers, following: following, me: "me", blocked: ["blocked"])
        XCTAssertEqual(picked.map(\.id), ["mika", "ken"])
    }

    /// 投稿の欄の字。誰も選んでいなければ見本の字、選んだら名前を並べる
    func testFieldTextListsNames() {
        XCTAssertNil(PhotoCompanions.fieldText([]))
        XCTAssertEqual(PhotoCompanions.fieldText([user("mika"), user("ken")]), L("mika、ken", "mika, ken"))
    }

    /// 5人まで。押し直すと外れる
    func testToggleStopsAtFive() {
        var selected: [FollowUser] = []
        for i in 0..<6 { selected = PhotoCompanions.toggled(selected, user("u\(i)")) }
        XCTAssertEqual(selected.count, PhotoCompanions.max)
        XCTAssertFalse(selected.contains { $0.id == "u5" }, "6人目が入った")
        selected = PhotoCompanions.toggled(selected, user("u0"))
        XCTAssertEqual(selected.map(\.id), ["u1", "u2", "u3", "u4"])
    }

    /// サーバーの答え（`companions.ts`）を読む。確認待ちと、自分の状態
    func testDecodesListingAndRequests() throws {
        let listing = try JSONDecoder().decode(CompanionService.Listing.self, from: Data("""
        {"companions":[{"uid":"u1","name":"mika_trip","status":"pending"},{"uid":"u2","name":"ken","username":"ken.photo","status":"accepted"}],
         "canEdit":false,"mine":"pending"}
        """.utf8))
        XCTAssertEqual(listing.companions.map(\.isPending), [true, false])
        XCTAssertEqual(listing.mine, "pending")
        XCTAssertNil(listing.notAdded)
        let requests = try JSONDecoder().decode([CompanionService.Request].self, from: Data("""
        [{"photoId":"p1","at":"2026-12-21T00:00:00Z","owner":{"uid":"o1","name":"ゆう"},"title":"朝の竹林","thumbSrc":"https://journey-photo.com/uploads/a.jpg"}]
        """.utf8))
        XCTAssertEqual(requests.first?.thumbURL?.host, "journey-photo.com")
    }

    // MARK: - 確認待ちの読み込み（お知らせの画面・`CompanionRequestsModel`）

    /// 読めなかった回は、黙って0件にせず失敗と言う。もう一度読めたら行が出る
    @MainActor
    func testUnreadableRequestsAreReportedAndCanBeRetried() async {
        let model = CompanionRequestsModel()
        await model.load(viewerId: "me") { throw Unreadable() }
        XCTAssertEqual(model.state, .failed)
        XCTAssertFalse(model.isLoading, "「もう一度」が押せないまま残る")
        await model.load(viewerId: "me") { [request("p1")] }
        XCTAssertEqual(model.state, .loaded)
        XCTAssertEqual(model.requests.map(\.photoId), ["p1"])
    }

    /// 引っぱって失敗した回は、前に読めた行を残す
    @MainActor
    func testFailedReloadKeepsTheRows() async {
        let model = CompanionRequestsModel()
        await model.load(viewerId: "me") { [request("p1"), request("p2", owner: "o2")] }
        await model.load(viewerId: "me") { throw Unreadable() }
        XCTAssertEqual(model.requests.map(\.photoId), ["p1", "p2"])
        XCTAssertEqual(model.state, .failed)
        XCTAssertEqual(model.visible(blocked: ["o1"]).map(\.photoId), ["p2"], "ブロックした人の確認が出た")
    }

    /// 人が替わったら、前の人の行を残さない（次の人の読み込みが失敗しても、ログアウトしても）
    @MainActor
    func testRequestsDoNotLeakToTheNextUser() async {
        let model = CompanionRequestsModel()
        await model.load(viewerId: "a") { [request("p1")] }
        await model.load(viewerId: "b") { throw Unreadable() }
        XCTAssertTrue(model.requests.isEmpty, "前の人の確認が次の人に出た")
        await model.load(viewerId: "b") { [request("p2")] }
        await model.load(viewerId: nil) { [request("p3")] }
        XCTAssertTrue(model.requests.isEmpty)
        XCTAssertEqual(model.state, .unread)
    }

    /// 読んでいる途中に認めた行は、遅れて届いた一覧で戻らない。追い越された古い読み込みの答えも使わない
    @MainActor
    func testLateAnswersDoNotBringRowsBack() async {
        let model = CompanionRequestsModel()
        await model.load(viewerId: "me") { [request("p1"), request("p2")] }
        await model.load(viewerId: "me") {
            model.noteAnswered("p1")
            return [request("p1"), request("p2")]
        }
        XCTAssertEqual(model.requests.map(\.photoId), ["p2"], "認めた行が戻った")
        await model.load(viewerId: "me") {
            await model.load(viewerId: "me") { [request("new")] }
            return [request("old")]
        }
        XCTAssertEqual(model.requests.map(\.photoId), ["new"])
        XCTAssertFalse(model.isLoading)
    }

    /// 呼んだ側（引っぱる手、画面の `task`）が取り消されても、読み終える。取り消しを「読めなかった」と言わない
    @MainActor
    func testCancelledCallerDoesNotFailTheLoad() async {
        let model = CompanionRequestsModel()
        let caller = Task {
            await model.load(viewerId: "me") {
                try Task.checkCancellation()
                return [request("p1")]
            }
        }
        caller.cancel()
        await caller.value
        XCTAssertEqual(model.state, .loaded)
        XCTAssertEqual(model.requests.count, 1)
    }

    /// 「まだお知らせはありません」は、確認待ちも無いと読めてから
    func testNothingYetWaitsForTheRequests() {
        typealias V = NotificationsView
        XCTAssertEqual(V.emptyArea(isTotal: true, hasRequests: false, requests: .loaded), .message)
        XCTAssertEqual(V.emptyArea(isTotal: true, hasRequests: false, requests: .failed), .nothing)
        XCTAssertEqual(V.emptyArea(isTotal: true, hasRequests: false, requests: .unread), .skeleton)
        for state in [CompanionRequestsModel.State.unread, .loaded, .failed] {
            XCTAssertEqual(V.emptyArea(isTotal: true, hasRequests: true, requests: state), .nothing)
            XCTAssertEqual(V.emptyArea(isTotal: false, hasRequests: false, requests: state), .message, "種類で絞った0件")
        }
    }

    /// 「読み込めませんでした」の1行は、読み直している間も出したまま。一覧が読めていない間と、一覧も失敗した回は出さない
    func testRequestsFailureStaysWhileReloading() {
        func shows(_ state: CompanionRequestsModel.State, listFailed: Bool = false, listLoading: Bool = false, hasRows: Bool = true) -> Bool {
            NotificationsView.showsRequestsFailure(requests: state, listFailed: listFailed, listLoading: listLoading, hasRows: hasRows)
        }
        XCTAssertTrue(shows(.failed, listLoading: true), "読み直すたびに消えて、下の行が動く")
        XCTAssertTrue(shows(.failed, hasRows: false))
        XCTAssertFalse(shows(.failed, listLoading: true, hasRows: false))
        XCTAssertFalse(shows(.failed, listFailed: true), "失敗が2つ並ぶ")
        XCTAssertFalse(shows(.unread))
        XCTAssertFalse(shows(.loaded))
    }

    /// もう無い確認は、押したら行を外す。圏外、道の無い 404、ほかの断りでは残す
    @MainActor
    func testAnsweringAGoneRequestRemovesTheRow() async {
        let model = CompanionRequestsModel()
        await model.load(viewerId: "me") { [request("p1"), request("p2")] }
        for error in [APIError.unreachable, .server(status: 404, message: ""), .server(status: 409, message: "ぶつかりました")] {
            XCTAssertFalse(model.noteAnswerFailed("p1", error: error))
        }
        XCTAssertEqual(model.requests.map(\.photoId), ["p1", "p2"], "答えられていない確認まで外した")
        XCTAssertTrue(model.noteAnswerFailed("p1", error: APIError.server(status: 404, message: "見つかりません")))
        XCTAssertEqual(model.requests.map(\.photoId), ["p2"], "もう無い確認が残り、押しても消えない")
    }

    func testWordsAreNaturalAndHaveNoMiddleDot() {
        let words = [PhotoCompanions.title, PhotoCompanions.addHint, PhotoCompanions.pickNote, PhotoCompanions.acceptNote,
                     PhotoCompanions.pending, PhotoCompanions.decide, PhotoCompanions.none, PhotoCompanions.limitText,
                     PhotoCompanions.accept, PhotoCompanions.decline, PhotoCompanions.leave, PhotoCompanions.edit,
                     PhotoCompanions.requestsTitle, PhotoCompanions.requestsFailed, PhotoCompanions.requestGone, PhotoCompanions.pendingNote("mika_trip"), PhotoCompanions.askNote(owner: "ゆう")]
        for word in words { XCTAssertFalse(word.contains("・") || word.contains("·"), word) }
        XCTAssertNil(PhotoCompanions.notAddedNote(0))
        XCTAssertEqual(PhotoCompanions.notAddedNote(2), "2人は付けられませんでした")
    }
}

private struct Unreadable: Error {}

private func request(_ photoId: String, owner: String = "o1") -> CompanionService.Request {
    CompanionService.Request(photoId: photoId, owner: .init(uid: owner, name: "ゆう", username: nil), title: nil, thumbSrc: nil)
}
