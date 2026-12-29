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

    private typealias RowStack = TopCardSideRow<EmptyView, EmptyView>

    /// 旅行プランと今週のお題の札のボタンは、ふだんの字の大きさでは右、大きい字では下
    func testPlanEntryButtonMovesBelowAtLargeText() {
        for size in [DynamicTypeSize.small, .large, .xLarge] { XCTAssertFalse(RowStack.stacks(size)) }
        for size in [DynamicTypeSize.xxLarge, .accessibility1, .accessibility5] { XCTAssertTrue(RowStack.stacks(size)) }
    }

    /// 骨組みの写真の段は、ホームと同じ組み（大きく1枚、次に2枚）
    func testBonesUseTheHomeRows() {
        XCTAssertEqual(HomeListBones.photos.count, 4, "骨組みの写真を作れていない")
        XCTAssertEqual(EditorialLayout.homeRows(HomeListBones.photos).map(\.photos.count), [1, 2, 1])
        XCTAssertEqual(HomeListBones.photos.first?.aspectRatio, 1.5)
    }

    /// 参加の行の写真は、入らなければ 3枚 → 1枚 → なし。参加の数より多い候補や、同じ候補を2度並べない
    func testThemeThumbnailsShrinkBeforeTheTextIsCut() {
        XCTAssertEqual(WeeklyThemeCard.thumbSteps(12), [3, 1, 0])
        XCTAssertEqual(WeeklyThemeCard.thumbSteps(2), [2, 1, 0])
        XCTAssertEqual(WeeklyThemeCard.thumbSteps(1), [1, 0])
    }

    /// 投稿0枚の人の読み直し（戻ったとき、引き下げ）では、空の知らせを骨組みに替えない。骨組みははじめの読み込みだけ
    func testEmptyPostsStayDuringReload() {
        typealias S = ProfileSections
        XCTAssertEqual(S.posts(isEmpty: true, isLoading: true, hasLoaded: true, reloadFailed: false), .empty)
        XCTAssertEqual(S.posts(isEmpty: true, isLoading: false, hasLoaded: true, reloadFailed: false), .empty)
        XCTAssertEqual(S.posts(isEmpty: true, isLoading: true, hasLoaded: false, reloadFailed: false), .bones)
        // 読めていない回と、読み直しに失敗した回には「まだ写真がありません」と言わない
        XCTAssertEqual(S.posts(isEmpty: true, isLoading: false, hasLoaded: false, reloadFailed: false), .grid)
        XCTAssertEqual(S.posts(isEmpty: true, isLoading: false, hasLoaded: true, reloadFailed: true), .grid)
        XCTAssertEqual(S.posts(isEmpty: false, isLoading: true, hasLoaded: true, reloadFailed: false), .grid)
    }

    /// 行った県: 記録が0件のはじめの読み込みだけ骨組み（「0 / 47」と言わない）。端末の記録の数は消さない
    func testVisitedCountHidesOnlyAnUnknownZero() {
        let counting = { VisitedMapScreen.isCounting($0, signedIn: $1, recorded: $2) }
        XCTAssertTrue(counting(.idle, true, 0))
        XCTAssertTrue(counting(.loading, true, 0))
        XCTAssertFalse(counting(.idle, true, 5))
        XCTAssertFalse(counting(.loading, true, 5), "端末の記録の数まで消える")
        XCTAssertFalse(counting(.idle, false, 0), "ログインしていない人は読まないので、待たせない")
        XCTAssertFalse(counting(.loaded, true, 0))
        XCTAssertFalse(counting(.failed, true, 0))
    }
}
