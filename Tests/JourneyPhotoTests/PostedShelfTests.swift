import XCTest
@testable import JourneyPhoto

/// 投稿がその県の列に並ぶ（頁32 下の案8・`PostedShelf`）。
///
/// 守るのは次の4つ:
/// 1. 県は行った県マップと同じ当て方で決め、当てられなければ出さない
/// 2. 数は前（今の投稿を除く）と後（含む）。公開していない写真は数えない
/// 3. 列は古い順に3枚まで、いちばん右が今の投稿
/// 4. 自分の写真が読めなければ出さない（今の投稿だけで少ない数を出さない）。知らせは列を待たずに出し、あとから足す
final class PostedShelfTests: XCTestCase {

    private func spot(_ slug: String, prefecture: String, lat: Double, lng: Double) throws -> OfficialSpot {
        try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            "{\"spotId\":\"sp_\(slug)\",\"slug\":\"\(slug)\",\"name\":\"\(slug)\",\"stage\":\"published\",\"region\":{\"prefecture\":\"\(prefecture)\"},\"coords\":{\"lat\":\(lat),\"lng\":\(lng)}}".utf8))
    }

    private func photo(_ id: String, lat: Double, lng: Double, created: String, published: Bool? = nil) throws -> Photo {
        var extra = ",\"coords\":{\"lat\":\(lat),\"lng\":\(lng)},\"createdAt\":\"\(created)\""
        if let published { extra += ",\"published\":\(published)" }
        return try JSONDecoder.api.decode(Photo.self, from: Data(
            "{\"id\":\"\(id)\",\"src\":\"/uploads/\(id).jpg\"\(extra)}".utf8))
    }

    private func resolver() throws -> PrefectureResolver {
        PrefectureResolver(spots: [
            try spot("ginzan", prefecture: "山形県", lat: 38.570, lng: 140.530),
            try spot("zojoji", prefecture: "東京都", lat: 35.657, lng: 139.748),
        ])
    }

    func testCountsBeforeAndAfterAndPutsTheNewPhotoLast() throws {
        let new = try photo("new", lat: 38.571, lng: 140.531, created: "2026-12-19T10:00:00Z")
        let mine = [
            new,
            try photo("old1", lat: 38.569, lng: 140.529, created: "2026-10-01T00:00:00Z"),
            try photo("old2", lat: 38.572, lng: 140.532, created: "2026-11-01T00:00:00Z"),
            try photo("old3", lat: 38.570, lng: 140.530, created: "2026-12-01T00:00:00Z"),
            try photo("hidden", lat: 38.570, lng: 140.530, created: "2026-12-02T00:00:00Z", published: false),
            try photo("tokyo", lat: 35.657, lng: 139.748, created: "2026-12-03T00:00:00Z"),
        ]
        let shelf = try XCTUnwrap(PostedShelf.make(posted: [new], mine: mine, resolver: try resolver()))
        XCTAssertEqual(shelf.prefecture, "山形県")
        XCTAssertEqual(shelf.before, 3, "公開していない写真とほかの県は数えない。今の投稿は前に入れない")
        XCTAssertEqual(shelf.after, 4)
        XCTAssertEqual(shelf.thumbs.map(\.lastPathComponent), ["old2.jpg", "old3.jpg", "new.jpg"],
                       "前の写真は新しい2枚を古い順に、いちばん右が今の投稿")
    }

    func testFirstPhotoInPrefectureAndUnknownPlace() throws {
        let new = try photo("new", lat: 38.571, lng: 140.531, created: "2026-12-19T10:00:00Z")
        let shelf = try XCTUnwrap(PostedShelf.make(posted: [new], mine: [], resolver: try resolver()))
        XCTAssertEqual([shelf.before, shelf.after], [0, 1])
        XCTAssertEqual(shelf.thumbs.count, 1)
        let nowhere = try photo("sea", lat: 10, lng: 10, created: "2026-12-19T10:00:00Z")
        XCTAssertNil(PostedShelf.make(posted: [nowhere], mine: [], resolver: try resolver()), "県が分からなければ出さない")
    }

    @MainActor
    func testResolveGivesUpWhenOwnPhotosCannotBeRead() async throws {
        let new = try photo("new", lat: 38.571, lng: 140.531, created: "2026-12-19T10:00:00Z")
        let spots = [try spot("ginzan", prefecture: "山形県", lat: 38.570, lng: 140.530)]
        let none = await PostedShelf.resolve(posted: [new], known: spots, wait: 0.5,
                                             mine: { nil }, index: { nil })
        XCTAssertNil(none, "自分の写真が読めないときは、今の投稿だけの少ない数を出さない")
        let made = await PostedShelf.resolve(posted: [new], known: [], wait: 0.5,
                                             mine: { [new] }, index: { spots })
        XCTAssertEqual(made?.after, 1, "索引は投稿の画面が読んでいなければ読みに行く")
    }

    @MainActor
    func testToastAttachesShelfOnlyToThePostedNotice() throws {
        let toasts = ToastCenter()
        let shelf = PostedShelf(prefecture: "山形県", before: 2, after: 3, thumbs: [])
        toasts.attach(shelf, toTagged: .posted)
        XCTAssertNil(toasts.current, "知らせが無ければ何もしない")
        toasts.show("保存しました")
        toasts.attach(shelf, toTagged: .posted)
        XCTAssertNil(toasts.current?.shelf, "ほかの知らせに列を足さない")
        toasts.show("投稿しました", detail: nil, kind: .success, tag: .posted)
        toasts.attach(shelf, toTagged: .posted)
        XCTAssertEqual(toasts.current?.shelf, shelf)
        XCTAssertEqual(toasts.current?.text, "投稿しました", "知らせの言葉は変えない")
        toasts.dismiss()
    }

    func testWordingHasNoMiddleDot() {
        let shelf = PostedShelf(prefecture: "山形県", before: 2, after: 3, thumbs: [])
        XCTAssertFalse(PostedShelfText.spoken(shelf).contains("・"))
        XCTAssertEqual(PostedShelfText.title("山形県"), L("山形県のあなたの写真", "Your photos in 山形県"))
    }
}
