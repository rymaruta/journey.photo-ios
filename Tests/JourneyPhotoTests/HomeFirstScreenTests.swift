import SwiftUI
import XCTest
@testable import JourneyPhoto

/// ホームを開いた瞬間の画面（2026-12-28 の板 Home と HomeLoading）: **1枚目の写真が丸ごと見える**、骨組みと中身の形が同じ
@MainActor
final class HomeFirstScreenTests: XCTestCase {

    /// 390×844 の画面で、写真に残る高さ。ストーリーの列、上のカード、「新しい写真」の見出しが全部ある日
    private func roomForFirstPhoto(card: CGFloat) -> CGFloat {
        let bars: CGFloat = 47 + 44 + WebTheme.minTapTarget      // 時計、見出しのバー、「一覧 | フィード」
        let tabBar: CGFloat = 83
        let rings = 2 + StoryRingMetrics.size + StoryRingMetrics.nameSpacing + 16 + 8
        let heading: CGFloat = 51 + JPSpace.s                    // 小さい字と題、写真までの間
        let above = bars + JPSpace.xs + rings + GalleryView.feedSpacing + card + GalleryView.feedSpacing + heading
        return 844 - tabBar - above
    }

    /// 横長の写真（3:2、4:3、5:4）は丸ごと入る。前の背（116）では 5:4 が下のタブに隠れた
    func testFirstPhotoFitsBelowTheTopCard() {
        let width: CGFloat = 390 - HomeMosaic.edge * 2
        for ratio in [1.5, 4.0 / 3, 1.25] {
            XCTAssertLessThanOrEqual(width / ratio, roomForFirstPhoto(card: HomeTopCardView.cardHeight), "\(ratio)")
        }
        XCTAssertGreaterThan(width / 1.25, roomForFirstPhoto(card: 116))
    }

    /// 札の右上の「⋯」と右下のボタン（どちらも当たり 44）は、低くした背の中で重ならない
    func testCardKeepsRoomForBothButtons() {
        XCTAssertGreaterThanOrEqual(HomeTopCardView.cardHeight, WebTheme.minTapTarget * 2 + JPSpace.xs)
    }

    /// 旅行プランの札のボタンは、ふだんの字の大きさでは右、大きい字では下
    func testPlanEntryButtonMovesBelowAtLargeText() {
        for size in [DynamicTypeSize.small, .large, .xLarge] { XCTAssertFalse(HomePlanEntryCard.stacks(size)) }
        for size in [DynamicTypeSize.xxLarge, .accessibility1, .accessibility5] { XCTAssertTrue(HomePlanEntryCard.stacks(size)) }
    }

    /// 骨組みの写真の段は、ホームと同じ組み（大きく1枚、次に2枚）
    func testBonesUseTheHomeRows() {
        XCTAssertEqual(HomeListBones.photos.count, 4, "骨組みの写真を作れていない")
        XCTAssertEqual(EditorialLayout.homeRows(HomeListBones.photos).map(\.photos.count), [1, 2, 1])
        XCTAssertEqual(HomeListBones.photos.first?.aspectRatio, 1.5)
    }

    /// 行った県: 写真の県を読み終えるまで数を出さない（「0 / 47」から跳ねさせない）。読めなかったときは、前に読めた数を出す
    func testVisitedCountWaitsForPhotos() {
        XCTAssertTrue(VisitedMapScreen.isCounting(.idle, signedIn: true))
        XCTAssertTrue(VisitedMapScreen.isCounting(.loading, signedIn: true))
        XCTAssertFalse(VisitedMapScreen.isCounting(.idle, signedIn: false), "ログインしていない人は読まないので、待たせない")
        XCTAssertFalse(VisitedMapScreen.isCounting(.loaded, signedIn: true))
        XCTAssertFalse(VisitedMapScreen.isCounting(.failed, signedIn: true))
    }
}
