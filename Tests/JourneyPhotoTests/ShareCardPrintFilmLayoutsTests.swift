import XCTest
@testable import JourneyPhoto

/// 共有カードのプリントとフィルムの寸法の土台（字の置き場は `ShareCardPlanTests`）。
/// 描いた画像の画素での点検は `ShareCardAuditTests`（Mac）
final class ShareCardPrintFilmLayoutsTests: XCTestCase {
    typealias R = SignatureShareCardRenderer
    static let ratios: [R.Ratio] = [.portrait, .story, .square]

    func testTextBaseIsInsideTheSafeAreaInEveryRatio() {
        XCTAssertEqual(ShareCardMap.textBase(ratio: .portrait), 1350 - 72)
        XCTAssertEqual(ShareCardMap.textBase(ratio: .square), 1080 - 72)
        // 9:16 は下 20%（384）の上
        XCTAssertEqual(ShareCardMap.textBase(ratio: .story), 1536)
        for ratio in Self.ratios {
            XCTAssertLessThanOrEqual(ShareCardMap.textBase(ratio: ratio), ShareCardSafeArea.rect(ratio: ratio).maxY, "\(ratio)")
        }
        XCTAssertGreaterThanOrEqual(ShareCardMap.newStyleMargin, ShareCardSafeArea.rect(ratio: .portrait).minX)
    }

    func testPrintLayout() {
        typealias P = ShareCardMap.PrintLayout
        for ratio in Self.ratios {
            let layout = P(ratio: ratio)
            let safe = ShareCardSafeArea.rect(ratio: ratio)
            XCTAssertGreaterThanOrEqual(P.contentLeft, safe.minX, "\(ratio)")
            XCTAssertLessThanOrEqual(P.contentRight, safe.maxX, "\(ratio)")
            // 写真は上と左右のフチが同じ 72。高さは十分
            XCTAssertEqual(layout.photoRect.minX, 72)
            XCTAssertEqual(layout.photoRect.minY, 72)
            XCTAssertEqual(layout.photoRect.maxX, 1008)
            XCTAssertGreaterThan(layout.photoRect.height, 600, "\(ratio)")
        }
    }

    func testFilmLayout() {
        typealias F = ShareCardMap.FilmLayout
        for ratio in Self.ratios {
            let layout = F(ratio: ratio)
            // 写真は穴の列の内側。穴はフィルムの中
            XCTAssertGreaterThan(layout.photoRect(aspect: 1.5).height, 500, "\(ratio)")
            for hole in layout.holeRects {
                XCTAssertTrue(layout.stripRect.contains(hole), "\(ratio) \(hole)")
                XCTAssertFalse(hole.intersects(layout.photoRect(aspect: 1.5)), "\(ratio) \(hole)")
            }
            XCTAssertEqual(layout.holeRects.count, 36)
        }
        // 9:16 はフィードの 4:5 の切り取りの上端（285）からフィルムを始める
        XCTAssertEqual(F(ratio: .story).stripTop, 285)
        XCTAssertEqual(F(ratio: .portrait).stripTop, 56)
    }
}
