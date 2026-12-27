import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import JourneyPhoto

/// ストーリーと会話の仕上げ（2026-12-27）。画面に何を出すかの決まりを、値と動きで確かめる
@MainActor
final class StoryTalkFinishTests: XCTestCase {

    // MARK: - 受信箱: 3種類がそろうまで骨組み・一部の失敗を言う

    func testInboxWaitsForAllThreeKinds() async {
        func stage(_ trips: DMInboxStore.SideLoad, _ groups: DMInboxStore.SideLoad, waited: Bool = false,
                   isEmpty: Bool = false) -> DMInboxStore.InboxStage {
            DMInboxStore.inboxStage(phase: .loaded, trips: trips, groups: groups, waited: waited, isEmpty: isEmpty)
        }
        XCTAssertEqual(stage(.pending, .ready), .loading, "旅行プランの行があとから割り込む")
        XCTAssertEqual(stage(.ready, .pending), .loading, "グループの行があとから割り込む")
        XCTAssertEqual(stage(.ready, .ready), .list(partial: false))
        XCTAssertEqual(stage(.failed, .ready), .list(partial: true), "読めなかったことを言わない")
        XCTAssertEqual(stage(.ready, .failed), .list(partial: true))
        XCTAssertEqual(stage(.pending, .ready, waited: true), .list(partial: false), "遅い1つのために、読めた会話を隠し続ける")
        XCTAssertEqual(DMInboxStore.inboxStage(phase: .loading, trips: .ready, groups: .ready, waited: true, isEmpty: false), .loading)
        XCTAssertEqual(DMInboxStore.inboxStage(phase: .failed("x"), trips: .pending, groups: .pending, waited: false, isEmpty: true), .failed)
        // 0件で待ち切った: 出せる会話が無いので、読み終えるまで骨組みのまま
        XCTAssertEqual(stage(.ready, .pending, waited: true, isEmpty: true), .loading, "グループを読む前に、会話が無いと言う")
        XCTAssertEqual(stage(.pending, .failed, waited: true, isEmpty: true), .loading)
        XCTAssertEqual(stage(.ready, .ready, waited: true, isEmpty: true), .list(partial: false), "読み終えても骨組みのまま")
        XCTAssertEqual(stage(.ready, .failed, waited: true, isEmpty: true), .list(partial: true))
    }

    /// 「まだメッセージはありません」は、3種類とも読めて0件のときだけ
    func testInboxSaysEmptyOnlyWhenEverythingWasRead() async {
        func note(partial: Bool, isEmpty: Bool, offline: Bool) -> DMInboxStore.ListNote {
            DMInboxStore.listNote(partial: partial, isEmpty: isEmpty, showsFailure: DMOfflineStrip.showsFailure(offline: offline))
        }
        XCTAssertEqual(note(partial: true, isEmpty: true, offline: true), .none, "0件で失敗して圏外になると、会話が無いと言う")
        XCTAssertEqual(note(partial: true, isEmpty: true, offline: false), .partialBand)
        XCTAssertEqual(note(partial: true, isEmpty: false, offline: true), .none, "圏外の帯と失敗の帯を重ねる")
        XCTAssertEqual(note(partial: false, isEmpty: true, offline: false), .empty)
        XCTAssertEqual(note(partial: false, isEmpty: true, offline: true), .empty)
        XCTAssertEqual(note(partial: false, isEmpty: false, offline: false), .none)
    }

    /// 出せる行の数え方。ブロックした人の会話は行にならない。リクエストは行になる
    func testInboxHasNoRows() async {
        let store = DMInboxStore()
        XCTAssertTrue(store.hasNoRows(hiding: []))
        store.setForTesting(DMInbox(rebuilding: [DMThread(id: "a", peerId: "p1", name: "a", t: "2026-12-01T00:00:00.000Z",
                                                          excerpt: "", unread: 0, state: .inbox)]), owner: "u1")
        XCTAssertFalse(store.hasNoRows(hiding: []))
        XCTAssertTrue(store.hasNoRows(hiding: ["p1"]))
    }

    private func api(_ status: Int) -> APIClient {
        StubProtocol.respond(status: status, body: status == 200 ? #"{"trips":[],"groups":[],"invites":[]}"# : #"{"error":"x"}"#)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"),
                         session: URLSession(configuration: config), retryPause: { _ in })
    }

    /// 1回も読めていない失敗だけを言う。口が無いサーバー（404）は失敗ではない。人が替わったら初めから
    func testStoreRemembersWhichListsFailed() async {
        StubProtocol.reset()
        defer { StubProtocol.reset() }
        let store = DMInboxStore()
        await store.refreshTrips(service: TripShareService(api: api(500)), owner: "u1")
        await store.refreshGroups(service: GroupService(api: api(500)), owner: "u1")
        XCTAssertEqual(store.tripsLoad, .failed)
        XCTAssertEqual(store.groupsLoad, .failed)
        await store.refreshTrips(service: TripShareService(api: api(200)), owner: "u1")
        await store.refreshGroups(service: GroupService(api: api(200)), owner: "u1")
        XCTAssertEqual(store.tripsLoad, .ready, "「もう一度」で読めたのに帯が残る")
        XCTAssertEqual(store.groupsLoad, .ready)
        await store.refreshTrips(service: TripShareService(api: api(500)), owner: "u1")
        XCTAssertEqual(store.tripsLoad, .ready, "前に読めた一覧を出しているのに、抜けていると言う")
        store.use(owner: "u2")
        XCTAssertEqual(store.tripsLoad, .pending)
        XCTAssertEqual(store.groupsLoad, .pending)
        await store.refreshGroups(service: GroupService(api: api(404)), owner: "u2")
        XCTAssertEqual(store.groupsLoad, .ready, "グループの口が無いサーバーで、いつも失敗の帯が出る")
    }

    /// 画面を離れて取り消しただけの回は、失敗と言わない
    func testCancelledLoadIsNotAFailure() async {
        XCTAssertEqual(DMInboxStore.sideLoad(after: CancellationError(), now: .pending), .pending)
        XCTAssertEqual(DMInboxStore.sideLoad(after: APIError.unreachable, now: .pending), .failed)
    }

    // MARK: - 乗車券: 押せない訳

    func testPassSaveSaysWhyItIsBlocked() async {
        XCTAssertNil(PassCardLoad.blockedReason(selected: "p", hasPhotos: true, problems: []))
        XCTAssertEqual(PassCardLoad.blockedReason(selected: nil, hasPhotos: true, problems: ["長い"]),
                       L("写真を1枚選んでください", "Choose a photo first"))
        XCTAssertNil(PassCardLoad.blockedReason(selected: nil, hasPhotos: false, problems: []), "読み込み中に、選べない写真を選べと言う")
        XCTAssertEqual(PassCardLoad.blockedReason(selected: "p", hasPhotos: true, problems: ["長い", "発"]), "長い")
    }

    /// 選べる写真も前に選んだ写真も無い間は、押せないボタンの帯を出さない
    func testPassSaveBarWaitsForSomethingToSave() async {
        XCTAssertFalse(PassCardLoad.showsSaveBar(selected: nil, hasPhotos: false), "読み込み中に出て、0枚と分かると消える")
        XCTAssertTrue(PassCardLoad.showsSaveBar(selected: "p", hasPhotos: false), "前に選んだ写真の人で、読み終わるまで出ない")
        XCTAssertTrue(PassCardLoad.showsSaveBar(selected: nil, hasPhotos: true))
    }

    // MARK: - ハイライトの「すべて見る」・曲選び

    func testHighlightsListNote() async {
        XCTAssertEqual(HighlightsListView.note(isEmpty: true, loaded: false, failed: false), .skeleton, "読み終わるまで真っ黒")
        XCTAssertEqual(HighlightsListView.note(isEmpty: true, loaded: true, failed: true), .failed)
        XCTAssertEqual(HighlightsListView.note(isEmpty: true, loaded: true, failed: false), .empty)
        XCTAssertEqual(HighlightsListView.note(isEmpty: false, loaded: true, failed: true), .none)
        XCTAssertNotEqual(HighlightsListView.emptyMessage(isMine: false), HighlightsListView.emptyMessage(isMine: true),
                          "ほかの人の一覧で、自分が残す話をする")
    }

    func testSongPickerStage() async {
        XCTAssertEqual(SongPickerText.stage(isSearching: true, hasRows: false, foundNone: false), .skeleton)
        XCTAssertEqual(SongPickerText.stage(isSearching: true, hasRows: true, foundNone: false), .rows)
        XCTAssertEqual(SongPickerText.stage(isSearching: false, hasRows: false, foundNone: true), .notFound)
        XCTAssertEqual(SongPickerText.stage(isSearching: false, hasRows: false, foundNone: false), .rows)
    }

    // MARK: - 「長押しでほかの反応」

    func testReactionHintShowsOnlyOnce() async throws {
        let name = "StoryTalkFinishTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        func shows(reacted: Bool = false, held: Bool = false, voiceOver: Bool = false) -> Bool {
            StoryReactionHint.shouldShow(reacted: reacted, held: held, voiceOver: voiceOver, defaults: defaults)
        }
        XCTAssertTrue(shows())
        XCTAssertFalse(shows(reacted: true))
        XCTAssertFalse(shows(held: true), "読み込み中や返信を書いている間に出る")
        XCTAssertFalse(shows(voiceOver: true))
        StoryReactionHint.markShown(defaults: defaults)
        XCTAssertFalse(shows(), "2回目も出る")
    }

    // MARK: - 共同アルバム

    func testAlbumAddButtonTitle() async {
        XCTAssertEqual(AlbumAddButton.title(empty: true), L("最初の写真を足す", "Add the first photo"))
        XCTAssertEqual(AlbumAddButton.title(empty: false), L("写真を足す", "Add photos"))
    }
}
