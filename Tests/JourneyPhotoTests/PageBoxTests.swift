import XCTest
@testable import JourneyPhoto

/// 積む画面の箱（`PageBox`）と、参照1つだけの薄い画面
@MainActor
final class PageBoxTests: XCTestCase {

    private func spot(_ slug: String) throws -> OfficialSpot {
        try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            "{\"spotId\":\"sp_\(slug)\",\"slug\":\"\(slug)\",\"name\":\"\(slug)\",\"stage\":\"published\",\"coords\":{\"lat\":43,\"lng\":141}}".utf8))
    }

    /// 薄い画面が持つのは参照1つだけ。状態や Bool を足すと、バイトの比べで「違う」になりうる
    func testHostsHoldOneReferenceOnly() async {
        XCTAssertEqual(MemoryLayout<SearchPageHost>.size, MemoryLayout<UnsafeRawPointer>.size)
        XCTAssertEqual(MemoryLayout<SpotPageHost>.size, MemoryLayout<UnsafeRawPointer>.size)
    }

    /// 遅れて届いた索引と写真は、同じ箱のまま中身だけ替わる
    func testLateDataReachesTheSameBox() async throws {
        let box = PageBox(target: SearchDestination.near, input: SpotPageInput(spots: [], photos: [], photosKnown: false))
        let id = box.id
        let late = SpotPageInput(spots: [try spot("otaru")], photos: [], photosKnown: true)
        box.update(late)
        XCTAssertEqual(box.input, late)
        XCTAssertEqual(box.id, id)
        // 知らせを数えるのは本物の Combine だけ（Linux の模型は `sink` を持たない）
        #if os(iOS)
        var told = 0
        let watching = box.objectWillChange.sink { told += 1 }
        defer { watching.cancel() }
        box.update(late)
        XCTAssertEqual(told, 0, "同じ中身なのに描き直させる")
        box.update(SpotPageInput(spots: [], photos: [], photosKnown: true))
        XCTAssertEqual(told, 1)
        #endif
    }

    /// 同じ所をもう一度押しても別の箱（前に開いた時の状態を残さない）
    func testEachTapMakesANewBox() async {
        let input = SpotPageInput(spots: [], photos: [], photosKnown: true)
        let first = PageBox(target: SearchDestination.near, input: input)
        let again = PageBox(target: SearchDestination.near, input: input)
        XCTAssertNotEqual(first, again)
        XCTAssertNotEqual(first.id, again.id)
        XCTAssertEqual(Set([first, first, again]).count, 2)
    }
}
