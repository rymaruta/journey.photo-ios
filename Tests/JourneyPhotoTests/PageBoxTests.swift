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
}
