import XCTest
@testable import JourneyPhoto

/// 写真の格子から写真の詳細を開く動き（2026-12-02 owner・`PhotoZoom`）
final class PhotoZoomTests: XCTestCase {

    /// マスと詳細をつなぐ id は写真ごとに別（別の写真のマスへ縮まない）
    func testSourceIDIsPerPhoto() {
        XCTAssertEqual(PhotoZoom.sourceID("a"), PhotoZoom.sourceID("a"))
        XCTAssertNotEqual(PhotoZoom.sourceID("a"), PhotoZoom.sourceID("b"))
    }

    /// 格子から開いたときだけ広げる。動きを減らす設定・プレビューでは広げない
    func testIsOnOnlyFromGridWithoutReduceMotion() {
        XCTAssertTrue(PhotoZoom.isOn(hasSource: true, reduceMotion: false, postPreview: false))
        XCTAssertFalse(PhotoZoom.isOn(hasSource: true, reduceMotion: true, postPreview: false),
                       "「視差効果を減らす」の設定でも広げた（すぐ切り替える決まり）")
        XCTAssertFalse(PhotoZoom.isOn(hasSource: false, reduceMotion: false, postPreview: false),
                       "格子の外（知らせ・DM・近くの写真）から開いた詳細を、無いマスから広げた")
        XCTAssertFalse(PhotoZoom.isOn(hasSource: true, reduceMotion: false, postPreview: true),
                       "投稿の前のプレビューを広げた")
    }

    /// 開いた写真のまま閉じれば、開いたマスへ戻る
    func testReturnsToOpenedCell() {
        XCTAssertEqual(PhotoZoom.returnPhotoId(opened: "a", current: "a", sourceIds: ["a", "b"]), "a")
        XCTAssertEqual(PhotoZoom.returnPhotoId(opened: "a", current: "a", sourceIds: []), "a")
    }

    /// 束を送った先の写真が格子に在れば、そのマスへ戻る
    func testReturnsToCurrentCellAfterPaging() {
        XCTAssertEqual(PhotoZoom.returnPhotoId(opened: "a", current: "b", sourceIds: ["a", "b", "c"]), "b",
                       "送った先の写真のマスがあるのに、開いたマスへ戻った")
    }

    /// 送った先が格子に無ければ（ホームの札は1つの投稿に1つ）、同じ投稿の開いたマスへ戻る
    func testFallsBackToOpenedCellWhenCurrentIsNotInGrid() {
        XCTAssertEqual(PhotoZoom.returnPhotoId(opened: "a", current: "b", sourceIds: ["a", "c"]), "a",
                       "格子に無い写真のマスへ縮もうとした")
        XCTAssertEqual(PhotoZoom.returnPhotoId(opened: "a", current: "b", sourceIds: []), "a")
    }

    /// 移りの「下へ引いて閉じる」を止めるのは下向きの指だけ。端からの戻る（横）・上へ払う指は止めない
    func testHoldsOnlyDownwardPulls() {
        XCTAssertTrue(PhotoZoom.holdsPull(dx: 0, dy: 20))
        XCTAssertTrue(PhotoZoom.holdsPull(dx: 8, dy: 20))
        XCTAssertFalse(PhotoZoom.holdsPull(dx: 40, dy: 10), "端から戻る横の指を止めた")
        XCTAssertFalse(PhotoZoom.holdsPull(dx: -40, dy: 10), "束の写真を送る横の指を止めた")
        XCTAssertFalse(PhotoZoom.holdsPull(dx: 0, dy: -20), "説明へ送る上向きの指を止めた")
    }
}
