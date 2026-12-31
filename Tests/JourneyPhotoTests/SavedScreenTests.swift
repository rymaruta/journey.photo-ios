import XCTest
@testable import JourneyPhoto

/// 「保存」の画面への道（2026-12-31 owner。保存と行きたい場所をマイページの札から右上のしおりへ移した）
@MainActor
final class SavedScreenTests: XCTestCase {

    /// 「行きたい」に入れた知らせの「見る」は、保存の画面の「行きたい場所」へ
    func testWishedNoticeOpensPlaces() {
        let router = TabRouter.shared
        defer { _ = router.takePendingMyPage() }
        let requests = router.myPageRequests
        let toasts = ToastCenter()
        toasts.showWished("入れました", kind: .success)
        toasts.current?.action?()
        XCTAssertEqual(router.myPageRequests, requests + 1)
        XCTAssertEqual(router.pendingMyPage, .saved(.places))
    }

    /// マイページの上に画面を積んでいるときだけ、根に戻してから開く。札を指されたときと、ほかの札から来たときは戻さない
    func testReturnsToTheRootOnlyWhenCovered() {
        let router = TabRouter()
        router.openMyPage(.saved(.places))
        XCTAssertTrue(router.needsMyPageRoot(myPageSelected: true), "積んだ画面の下で開いて見えない")
        XCTAssertFalse(router.needsMyPageRoot(myPageSelected: false))
        router.myPageRootOnScreen = true
        XCTAssertFalse(router.needsMyPageRoot(myPageSelected: true), "見えているマイページを作り直す")
        router.myPageRootOnScreen = false
        router.openMyPage(.tab(.daily))
        XCTAssertTrue(router.needsMyPageRoot(myPageSelected: true), "写真の詳細の上で「日常に投稿しました」の「見る」を押しても何も起きない")
        router.openMyPage(.tab(.trips))
        XCTAssertFalse(router.needsMyPageRoot(myPageSelected: true))
    }

    /// 続けて2回押しても積むのは1つ。もう一方の札を指されたら開き直す
    func testOpensOnce() {
        let model = MyPageViewModel(api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                                   tokenProvider: StubTokenProvider(token: nil)),
                                    gallery: PublicGalleryService(url: URL(string: "https://api.example.test/photos.json")!))
        let first = PageBox.opening(SavedPage(tab: .photos, model: model), over: nil, with: NoPageInput())
        XCTAssertTrue(first === PageBox.opening(SavedPage(tab: .photos, model: model), over: first, with: NoPageInput()))
        XCTAssertFalse(first === PageBox.opening(SavedPage(tab: .places, model: model), over: first, with: NoPageInput()))
    }

    func testNames() {
        XCTAssertEqual(SavedTab.allCases.map(\.tabTitle), ["写真", "行きたい場所"])
        XCTAssertEqual(OnlyMe.text, "自分だけに見えます")
    }
}

/// 本棚の下の「旅した場所」の地図（`TripPlacesMap`）
final class TripPlacesMapTests: XCTestCase {

    private func book(_ id: String, month: Int = 5, prefecture: String?, country: String? = nil) -> TripBookshelf.Book {
        let start = Date(timeIntervalSince1970: TimeInterval(month) * 2_600_000)
        let trip = TripBook.Trip(id: id, place: id, start: start, end: start, photos: [])
        return TripBookshelf.Book(source: .posted(trip), title: id, start: start, photoCount: 0, days: 1, isPrivate: false,
                                  year: 2026, month: month, monthColor: 0, prefecture: prefecture, country: country)
    }

    /// 県を押すと、その県の本が新しい順に出る（本の県は短い名、地図の県は「県」の付いた名）
    func testBooksOfAPrefecture() {
        let books = [book("old", month: 1, prefecture: "石川"), book("new", month: 9, prefecture: "石川"),
                     book("other", prefecture: "京都"), book("north", prefecture: "北海道")]
        XCTAssertEqual(TripPlacesMap.books(books, in: "石川県").map(\.title), ["new", "old"])
        XCTAssertEqual(TripPlacesMap.books(books, in: "北海道").map(\.title), ["north"])
        XCTAssertEqual(TripPlacesMap.books(books, in: "沖縄県"), [])
    }

    /// 海外の旅は国ごとに新しい1冊。国内の旅は並べない
    func testAbroadShowsOnePerCountry() {
        let books = [book("spain1", month: 1, prefecture: nil, country: "スペイン"),
                     book("spain2", month: 8, prefecture: nil, country: "スペイン"),
                     book("france", month: 4, prefecture: nil, country: "フランス"),
                     book("home", prefecture: "石川"), book("unknown", prefecture: nil)]
        XCTAssertEqual(TripPlacesMap.abroad(books).map(\.title), ["spain2", "france"])
    }

    /// 点は県の形の上だけ（四角に見立てた3つの県）。海外の点と、別の枠に描く沖縄の点は置かない。近い所は1つにまとめる
    func testPinsStayOnTheMap() throws {
        let shapes = try JSONDecoder().decode([ShareCardMap.Shape].self, from: Data("""
        [{"n":"石川県","r":[[[136,36],[137,36],[137,37],[136,37]]]},{"n":"北海道","r":[[[140,42],[145,42],[145,45],[140,45]]]},
         {"n":"沖縄県","r":[[[127,26],[128,26],[128,27],[127,27]]]}]
        """.utf8))
        let map = try XCTUnwrap(PrefectureMapGeometry.build(shapes: shapes))
        let places = [(36.561, 136.656), (36.562, 136.657), (43.06, 141.35), (48.85, 2.35), (26.21, 127.68), (37.56, 126.97)]
        let photos = try places.enumerated().map { index, at in
            try JSONDecoder.api.decode(Photo.self, from: Data(
                "{\"id\":\"\(index)\",\"src\":\"https://x/a.jpg\",\"coords\":{\"lat\":\(at.0),\"lng\":\(at.1)}}".utf8))
        }
        let trip = TripBook.Trip(id: "t", place: "旅", start: .distantPast, end: .distantPast, photos: photos)
        let book = TripBookshelf.Book(source: .posted(trip), title: "旅", start: .distantPast, photoCount: photos.count, days: 1,
                                      isPrivate: false, year: 2026, month: 1, monthColor: 0)
        XCTAssertEqual(TripPlacesMap.pins([book], geometry: map).map { map.prefecture(at: $0, tolerance: 10) }, ["石川県", "北海道"])
    }
}
