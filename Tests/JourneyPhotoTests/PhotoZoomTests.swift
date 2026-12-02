import XCTest
import SwiftUI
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
        XCTAssertTrue(PhotoZoom.isOn(canZoom: true, hasSource: true, reduceMotion: false, postPreview: false))
        XCTAssertFalse(PhotoZoom.isOn(canZoom: true, hasSource: true, reduceMotion: true, postPreview: false),
                       "「視差効果を減らす」の設定でも広げた（すぐ切り替える決まり）")
        XCTAssertFalse(PhotoZoom.isOn(canZoom: true, hasSource: false, reduceMotion: false, postPreview: false),
                       "格子の外（知らせ・DM・近くの写真）から開いた詳細を、無いマスから広げた")
        XCTAssertFalse(PhotoZoom.isOn(canZoom: true, hasSource: true, reduceMotion: false, postPreview: true),
                       "投稿の前のプレビューを広げた")
    }

    /// **iOS 17（拡大の移りが無い）では広げない。** 見張り（`DetailPullCatcher.holdsOtherPulls`）も付かず、
    /// 祖先のパンを止めない（2026-12-02 確かめ役: OS の版を見ずに iOS 17 でも止めていた）
    @MainActor
    func testIsOffWithoutZoomTransition() {
        XCTAssertFalse(PhotoZoom.isOn(canZoom: false, hasSource: true, reduceMotion: false, postPreview: false),
                       "拡大の移りの無い OS で、広げる詳細として扱った（見張りが祖先のパンを止める）")
        let catcher = DetailPullCatcher(isEnabled: true, shouldBegin: { _, _, _ in true }, onChange: { _, _ in },
                                        onEnd: { _, _ in }, onCancel: {}, zoomSource: nil)
        XCTAssertFalse(catcher.holdsOtherPulls, "広がらない詳細で、ほかの下へ引くパンを止めた")
        let zoomed = DetailPullCatcher(isEnabled: true, shouldBegin: { _, _, _ in true }, onChange: { _, _ in },
                                       onEnd: { _, _ in }, onCancel: {}, zoomSource: "a")
        XCTAssertTrue(zoomed.holdsOtherPulls)
    }

    /// 見張りが待たせるパン: 詳細の祖先のパンだけ。**シートの中では、詳細を積んだナビゲーションの中のパンだけ**
    /// （シートを下へ引いて閉じる指は止めない・2026-12-02 確かめ役）
    func testHoldsOtherPanOutsideSheetOnlyInsideStack() {
        XCTAssertTrue(PhotoZoom.holdsOtherPan(aboveDetail: true, presented: false, insideStack: false),
                      "シートの外で、拡大の移りの閉じる指を止めなかった")
        XCTAssertTrue(PhotoZoom.holdsOtherPan(aboveDetail: true, presented: true, insideStack: true),
                      "シートの中のナビゲーションに付いた、拡大の移りの閉じる指を止めなかった")
        XCTAssertFalse(PhotoZoom.holdsOtherPan(aboveDetail: true, presented: true, insideStack: false),
                       "シートの「下へ引いて閉じる」を止めた")
        XCTAssertFalse(PhotoZoom.holdsOtherPan(aboveDetail: false, presented: false, insideStack: false),
                       "詳細の祖先でないパンを止めた")
    }

    /// 見張りが待たせる指の種類: 移りのパンとつまみ。端からの戻る・送り・SwiftUI の指（つまむと地図）は止めない
    /// （2026-12-02 Mac の回 2085: つまむと、つまむと地図でなく移りが詳細を閉じた）
    func testHoldsPanAndPinchButNotSwiftUIOrScroll() {
        XCTAssertTrue(PhotoZoom.holdsKind(pan: true, pinch: false, edgePan: false, onScrollView: false, swiftUI: false))
        XCTAssertTrue(PhotoZoom.holdsKind(pan: false, pinch: true, edgePan: false, onScrollView: false, swiftUI: false),
                      "移りの「つまんで閉じる」を止めなかった（つまむと地図が開かずに詳細が閉じる）")
        XCTAssertFalse(PhotoZoom.holdsKind(pan: false, pinch: true, edgePan: false, onScrollView: false, swiftUI: true),
                       "つまむと地図（SwiftUI の指）を止めた")
        XCTAssertFalse(PhotoZoom.holdsKind(pan: true, pinch: false, edgePan: true, onScrollView: false, swiftUI: false),
                       "端からの戻るを止めた")
        XCTAssertFalse(PhotoZoom.holdsKind(pan: true, pinch: false, edgePan: false, onScrollView: true, swiftUI: false),
                       "送りのパンを止めた")
        XCTAssertFalse(PhotoZoom.holdsKind(pan: false, pinch: false, edgePan: false, onScrollView: false, swiftUI: false),
                       "押す指（パンでもつまみでもない）を止めた")
    }

    /// 元は写真の id だけで比べる（`PhotoZoomSpace` は `Equatable`）
    func testSpaceComparesSourceIds() {
        // 本物の SwiftUI の `Namespace.ID` は作り口が公開されていない。画面の外で読むと新しい1つを返す（試験だけ）
        let namespace = Namespace().wrappedValue
        XCTAssertEqual(PhotoZoomSpace(namespace: namespace, sourceIds: ["a", "b"]),
                       PhotoZoomSpace(namespace: namespace, sourceIds: ["a", "b"]))
        XCTAssertNotEqual(PhotoZoomSpace(namespace: namespace, sourceIds: ["a", "b"]),
                          PhotoZoomSpace(namespace: namespace, sourceIds: ["a"]))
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
