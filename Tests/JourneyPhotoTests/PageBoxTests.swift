import SwiftUI
import XCTest
@testable import JourneyPhoto

/// 積む画面の箱（`PageBox`）と、参照1つの薄い画面（`PageHost`）。
/// 県の一覧から観光スポットの頁を開いた直後の固まり（2026-12-28）の直し
@MainActor
final class PageBoxTests: XCTestCase {

    /// 見本の画面。`serial` は `==` に入れない（同じ中身を渡し直したときに、置き換えたかを見分ける）
    private struct Input: Equatable {
        var photos: [String]
        var serial = 0
        static func == (lhs: Self, rhs: Self) -> Bool { lhs.photos == rhs.photos }
    }

    private struct Shown: View {
        let name: String
        let input: Input
        var body: some View { EmptyView() }
    }

    private enum Place: BoxedPage {
        case kyoto, nara
        func page(_ input: Input) -> some View { Shown(name: "\(self)", input: input) }
    }

    private func spot(_ slug: String) throws -> OfficialSpot {
        let json = "{\"spotId\":\"sp_\(slug)\",\"slug\":\"\(slug)\",\"name\":\"\(slug)\",\"stage\":\"published\"}"
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(json.utf8))
    }

    private func photo(_ id: String) throws -> Photo {
        try JSONDecoder.api.decode(Photo.self, from: Data("{\"id\":\"\(id)\",\"src\":\"https://example.com/\(id).jpg\"}".utf8))
    }

    /// 薄い画面の中身が、いま描く画面
    private func shown(_ box: PageBox<Place>) throws -> Shown {
        try XCTUnwrap(PageContent(box: box).body as Any as? Shown)
    }

    // MARK: - 薄い画面

    /// **参照1つのほかに何も持たない。** 欄を足すと、SwiftUI の比べ方の表ができるまで「違う」と見られ、描き直しの輪が戻る
    func testHostHoldsOnlyOneReference() {
        let one = MemoryLayout<AnyObject>.size
        XCTAssertEqual(MemoryLayout<PageHost<SearchDestination>>.size, one)
        XCTAssertEqual(MemoryLayout<PageHost<SpotDestination>>.size, one)
        XCTAssertEqual(MemoryLayout<PageHost<StampBookPage>>.size, one)
        XCTAssertEqual(MemoryLayout<PageHost<TravelPage>>.size, one)
        XCTAssertEqual(MemoryLayout<PageHost<YearRecapPage>>.size, one)
        XCTAssertEqual(MemoryLayout<PageHost<AppPage>>.size, one)
        XCTAssertEqual(MemoryLayout<PageHost<ZoomedPhotoPage>>.size, one)
        XCTAssertEqual(MemoryLayout<PageHost<DiscoverFeedView.Opened>>.size, one)
        XCTAssertEqual(MemoryLayout<PageHost<DMRoutePage>>.size, one)
        XCTAssertEqual(MemoryLayout<PageHost<GroupDetailPage>>.size, one)
        XCTAssertEqual(MemoryLayout<PageHost<NotificationsViewModel.Route>>.size, one)
    }

    // MARK: - 箱の知らせ

    /// 同じ中身なら置き換えない（知らせない）。替われば届く
    func testUpdateTellsOnlyWhenTheContentsChange() throws {
        let box = PageBox(target: Place.kyoto, input: Input(photos: ["a"], serial: 1))
        #if os(iOS)
        var told = 0
        let watching = box.objectWillChange.sink { told += 1 }
        defer { watching.cancel() }
        #endif
        box.update(Input(photos: ["a"], serial: 2))
        XCTAssertEqual(box.input.serial, 1, "同じ中身で置き換えた（開いた画面を描き直す）")
        #if os(iOS)
        XCTAssertEqual(told, 0)
        #endif
        box.update(Input(photos: ["a", "b"], serial: 3))
        XCTAssertEqual(box.input.photos, ["a", "b"])
        #if os(iOS)
        XCTAssertEqual(told, 1)
        #endif
    }

    /// 開いたあとに届いた写真と、消した写真が、開いている画面に出る
    func testLatePhotosReachTheOpenPage() throws {
        let box = PageBox(target: Place.nara, input: Input(photos: []))
        XCTAssertEqual(try shown(box).input.photos, [])
        box.update(Input(photos: ["a", "b"]))
        XCTAssertEqual(try shown(box).input.photos, ["a", "b"])
        box.update(Input(photos: ["b"]))
        XCTAssertEqual(try shown(box).input.photos, ["b"])
        XCTAssertEqual(try shown(box).name, "nara")
    }

    /// 索引、写真、「写真を読めたか」のどれが替わっても、違う中身として届く
    func testEveryPartOfTheSpotInputIsCompared() throws {
        let box = PageBox(target: SpotDestination.prefectures, input: .none)
        let steps = [SpotPageInput(spots: [try spot("takaya")], photos: [], photosKnown: false),
                     SpotPageInput(spots: [try spot("takaya")], photos: [try photo("p1")], photosKnown: false),
                     SpotPageInput(spots: [try spot("takaya")], photos: [try photo("p1")], photosKnown: true),
                     SpotPageInput(spots: [try spot("takaya")], photos: [], photosKnown: true)]
        for step in steps {
            box.update(step)
            XCTAssertEqual(box.input.spots.map(\.slug), step.spots.map(\.slug))
            XCTAssertEqual(box.input.photos.map(\.id), step.photos.map(\.id))
            XCTAssertEqual(box.input.photosKnown, step.photosKnown)
        }
    }

    /// スタンプ帳: ログアウトや人の切り替えで帳面が空になったら、開いている県のページも空になる
    func testStampPageFollowsTheBook() throws {
        let stamp = StampBook.Stamp(spotId: "sp_takaya", name: "高屋神社", prefecture: "香川県", country: nil,
                                    frame: StampFrame.allCases[0], firstDay: nil, photos: [])
        let box = PageBox(target: StampBookPage.prefecture("香川県"),
                          input: StampPageInput(book: StampBook(stamps: [stamp], totals: ["香川県": 3]), spots: [try spot("takaya")]))
        XCTAssertEqual(box.input.browsing, SpotPageInput(spots: [try spot("takaya")], photos: [], photosKnown: false))
        box.update(StampPageInput(book: .empty, spots: []))
        XCTAssertTrue(box.input.book.isEmpty)
        XCTAssertEqual(box.input.browsing, .none)
    }

    /// 旅の記録: 開いたあとに届いた写真、失敗、読み直し中が、開いている画面に出る。「もう一度」も押せる
    func testTravelRecordFollowsTheProfile() throws {
        var retried = 0
        let retry = Uncompared<(() -> Void)?>({ retried += 1 })
        let photos = [try photo("p1")]
        let summary = ProfileTravelRecord.Summary(photos: photos)
        let box = PageBox(target: TravelPage.record(isMine: true), input: TravelPageInput(retry: retry))
        let steps = [TravelPageInput(failed: true, retry: retry),
                     TravelPageInput(failed: true, retrying: true, retry: retry),
                     TravelPageInput(summary: summary, retry: retry),
                     TravelPageInput(summary: summary, myPhotos: photos, retry: retry),
                     TravelPageInput(summary: summary, myPhotos: photos, publicPhotos: photos, retry: retry)]
        for step in steps {
            box.update(step)
            let screen = TravelPage.recordScreen(box.input, isMine: true)
            XCTAssertEqual(screen.summary, step.summary)
            XCTAssertEqual(screen.failed, step.failed)
            XCTAssertEqual(screen.retrying, step.retrying)
            XCTAssertEqual(screen.myPhotos, step.myPhotos)
            XCTAssertEqual(screen.publicPhotos, step.publicPhotos)
            screen.retry?()
        }
        XCTAssertEqual(retried, steps.count)
    }

    /// 行った県だけを開く所（旅の記録の中の札・バッジの棚）: 続けて押しても1つ
    func testVisitedMapOpensOnce() {
        let first = PageBox.visitedMap(over: nil)
        XCTAssertEqual(first.target, .visitedMap)
        XCTAssertTrue(PageBox.visitedMap(over: first) === first)
    }

    /// 旅の記録: 描き直しのたびに別になるクロージャだけでは、開いている画面を描き直さない。続けて押しても1つ
    func testTravelRecordIgnoresANewRetryClosure() {
        var used = ""
        let first = TravelPageInput(retry: Uncompared { used = "first" })
        let box = PageBox<TravelPage>.opening(.record(isMine: true), over: nil, with: first)
        box.update(TravelPageInput(retry: Uncompared { used = "second" }))
        box.input.retry.value?()
        XCTAssertEqual(used, "first", "クロージャだけの違いで置き換えた")
        XCTAssertTrue(PageBox<TravelPage>.opening(.record(isMine: true), over: box, with: first) === box)
        XCTAssertFalse(PageBox<TravelPage>.opening(.visitedMap, over: box, with: first) === box)
    }

    /// ホームから開いた観光スポットの頁に、開いたあとに届いた写真が渡る
    func testSpotFromALinkFollowsThePhotos() throws {
        let tokyo = try spot("tokyo")
        let box = PageBox(target: AppPage(.spot(RequestedSpot(spot: tokyo, spots: [tokyo]))), input: .none)
        box.update(SpotPageInput(spots: [], photos: [try photo("p1")], photosKnown: true))
        XCTAssertEqual(box.input.photos.map(\.id), ["p1"])
        XCTAssertTrue(box.input.photosKnown)
    }

    /// 同じ人や同じ写真のリンクを続けて押しても1つ。違えば別の箱（前の頁の状態を引き継がない）
    func testAppPageIdentity() throws {
        let person = PageBox<AppPage>.opening(.person("u1"), over: nil)
        XCTAssertTrue(PageBox<AppPage>.opening(.person("u1"), over: person) === person)
        XCTAssertFalse(PageBox<AppPage>.opening(.person("u2"), over: person) === person)
        let first = LinkedPhoto(photo: try photo("p1"), fromPublicFeed: true)
        let opened = PageBox<AppPage>.opening(.photo(first), over: person)
        XCTAssertFalse(opened === person)
        XCTAssertTrue(PageBox<AppPage>.opening(.photo(first), over: opened) === opened)
        // 地図の札から: 同じピンの写真を並びとして渡す（大きく見るときに左右へ送る）
        let pin = PageBox<AppPage>.opening(.photo(first, context: [first.photo, try photo("p2")]), over: opened)
        XCTAssertFalse(pin === opened)
        guard case .photo(_, _, let context) = pin.target else { return XCTFail("写真の頁でない") }
        XCTAssertEqual(context.map(\.id), ["p1", "p2"])
    }

    /// サイトのリンクの先: 会話から開いた回だけ、相手の印が付く（「メッセージ」で元の会話へ戻る）
    func testSiteLinkKeepsThePeer() throws {
        let linked = LinkedPhoto(photo: try photo("p1"), fromPublicFeed: true)
        XCTAssertEqual(AppPage(.person("u1")), .person("u1"))
        XCTAssertEqual(AppPage(.person("u1"), peerId: "u1"), .person("u1", peerId: "u1"))
        XCTAssertNotEqual(AppPage(.person("u1"), peerId: "u1"), .person("u1"))
        XCTAssertEqual(AppPage(.photo(linked), peerId: "u1"), .photo(linked, peerId: "u1"))
    }

    /// 受信箱: 自分の uid があとから分かった回も、開いている会話に届く
    func testInboxPageFollowsTheSignedInUser() {
        let leave = Uncompared {}
        let box = PageBox(target: DMRoutePage(route: .start(DMPeerSeed(id: "b", name: "B"))), input: .init(me: nil, onLeft: leave))
        box.update(.init(me: "a", onLeft: leave))
        XCTAssertEqual(box.input.me, "a")
    }

    // MARK: - 箱の同一性

    /// 同じ所を続けて押しても箱は1つ（二重に積まない）。別の所なら別の箱で、前の画面の状態を引き継がない
    func testOpeningKeepsOneBoxPerPlace() {
        let first = PageBox.opening(Place.kyoto, over: nil, with: Input(photos: []))
        XCTAssertTrue(PageBox<Place>.opening(.kyoto, over: first, with: Input(photos: ["a"])) === first)
        let other = PageBox<Place>.opening(.nara, over: first, with: Input(photos: ["a"]))
        XCTAssertFalse(other === first)
        XCTAssertNotEqual(other.id, first.id)
        XCTAssertEqual(other.input.photos, ["a"])
        // 閉じてから同じ所を開き直したら、新しい箱
        XCTAssertNotEqual(PageBox<Place>.opening(.kyoto, over: nil, with: Input(photos: [])).id, first.id)
    }

    /// 積む値としての比べ方は参照だけ。中身が届いても、積んである画面は替わらない
    func testBoxIsComparedByReference() {
        let a = PageBox(target: Place.kyoto, input: Input(photos: []))
        let b = PageBox(target: Place.kyoto, input: Input(photos: []))
        XCTAssertNotEqual(a, b)
        let before = a.hashValue, id = a.id
        a.update(Input(photos: ["a"]))
        XCTAssertEqual(a.hashValue, before)
        XCTAssertEqual(a.id, id)
        XCTAssertEqual(Set([a, a, b]).count, 2)
    }

    /// 観光スポットの行き先: 同じ所は中身が違っても同じ。県、国、数え方が違えば別
    func testSpotDestinationIdentity() throws {
        XCTAssertEqual(SpotDestination.spot(SpotPageTarget(spot: try spot("takaya"))), .spot(SpotPageTarget(spot: try spot("takaya"))))
        XCTAssertNotEqual(SpotDestination.spot(SpotPageTarget(spot: try spot("takaya"))), .spot(SpotPageTarget(spot: try spot("kotohira"))))
        XCTAssertNotEqual(SpotDestination.list(.prefecture("香川県")), .list(.prefecture("京都府")))
        XCTAssertNotEqual(SpotDestination.list(.prefecture("香川県")), .list(.prefecture("香川県"), countsView: false))
        XCTAssertNotEqual(SpotDestination.prefectures, .countries)
    }

    /// 「地図で見る」: 押したあとに行の写真が届いても同じ地図（続けて2回押しても作り直さない）。行が違えば別の地図
    func testListMapIsTheSameWhenOnlyPhotosArrive() throws {
        func row(_ slug: String, photo: Bool = false) throws -> OfficialSpot {
            let image = photo ? ",\"image\":{\"url\":\"https://journey-photo.com/images/spots/\(slug).jpg\",\"author\":\"A\",\"license\":\"CC0\"}" : ""
            let json = "{\"spotId\":\"sp_\(slug)\",\"slug\":\"\(slug)\",\"name\":\"\(slug)\",\"stage\":\"published\","
                + "\"coords\":{\"lat\":34.1,\"lng\":133.6}\(image)}"
            return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(json.utf8))
        }
        func map(_ rows: [OfficialSpot]) -> SpotDestination {
            .map(SpotListMap(rows: rows, kind: .prefecture("香川県"), state: SpotListState(), prefectureChip: nil, source: []))
        }
        let bare = try row("takaya"), withPhoto = try row("takaya", photo: true)
        XCTAssertNotEqual(bare.hasPhoto, withPhoto.hasPhoto)
        let first = PageBox<SpotDestination>.opening(map([bare]), over: nil, with: .none)
        XCTAssertTrue(PageBox<SpotDestination>.opening(map([withPhoto]), over: first, with: .none) === first)
        // 件数が同じでも、行が違えば別
        XCTAssertNotEqual(map([bare]), map([try row("kotohira")]))
        XCTAssertNotEqual(map([bare]), map([bare, try row("kotohira")]))
    }

    // MARK: - 値を届ける配線

    /// 段ごとの箱の置き場（見本）。`shown` は、その段の画面が出たか
    private final class Shelf: ObservableObject, Equatable {
        @Published var opened: PageBox<Step>?
        var shown = false
        nonisolated static func == (lhs: Shelf, rhs: Shelf) -> Bool { lhs === rhs }
    }

    private final class Source: ObservableObject {
        @Published var input = Input(photos: ["a"])
    }

    /// もう一段積む先
    private struct Step: BoxedPage {
        let shelf: Shelf
        func page(_ input: Input) -> some View { Stage(shelf: shelf, input: input) }
    }

    /// 1段の画面。製品の画面と同じく、受け取った値を先の箱へ渡す
    private struct Stage: View {
        @ObservedObject var shelf: Shelf
        let input: Input
        var body: some View {
            Text(verbatim: input.photos.joined())
                .onAppear { shelf.shown = true }
                .boxedDestination(item: $shelf.opened, input: input)
        }
    }

    private struct Root: View {
        @ObservedObject var source: Source
        let shelf: Shelf
        var body: some View { NavigationStack { Stage(shelf: shelf, input: source.input) } }
    }

    // 本物の SwiftUI で画面を積むので iOS だけ（Linux の模型は `onChange` を呼ばない）
    #if os(iOS)
    /// 最長 `seconds` 秒、条件が立つのを待つ
    private func wait(_ seconds: Double = 5, until ready: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.05) {
            if ready() { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return ready()
    }

    /// **開いたあとに届いた写真が、1段目の箱にも、その先に積んだ2段目の箱にも届く**（`feeds`）
    func testLatePhotosReachEveryOpenBox() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let source = Source(), root = Shelf(), second = Shelf(), third = Shelf()
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Root(source: source, shelf: root))
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        let rootShown = await wait { root.shown }
        XCTAssertTrue(rootShown, "根が出ない")
        let one = PageBox(target: Step(shelf: second), input: source.input)
        root.opened = one
        let secondShown = await wait { second.shown }
        XCTAssertTrue(secondShown, "1段目が積まれない")
        let two = PageBox(target: Step(shelf: third), input: one.input)
        second.opened = two
        let thirdShown = await wait { third.shown }
        XCTAssertTrue(thirdShown, "2段目が積まれない")

        source.input = Input(photos: ["a", "b"])
        let reached = await wait { two.input.photos == ["a", "b"] }
        XCTAssertEqual(one.input.photos, ["a", "b"], "1段目の箱に届かない")
        XCTAssertTrue(reached, "2段目の箱に届かない: \(two.input.photos)")
        XCTAssertTrue(root.opened === one && second.opened === two, "届いただけで積み直した")
    }
    #endif
}
