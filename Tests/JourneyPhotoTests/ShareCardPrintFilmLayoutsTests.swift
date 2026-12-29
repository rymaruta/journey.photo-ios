import XCTest
@testable import JourneyPhoto

/// 共有カードのプリントとフィルムの寸法が、どの比でも安全域に収まること。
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
            // 字は下から: 撮影地 → 市区町村 → 撮影者 → 撮影情報（撮影情報の行 20pt ≒ 24 が下端に収まる）
            XCTAssertLessThan(layout.placeTop, layout.subPlaceTop, "\(ratio)")
            XCTAssertLessThan(layout.subPlaceTop, layout.authorTop, "\(ratio)")
            XCTAssertLessThan(layout.authorTop, layout.infoTop, "\(ratio)")
            XCTAssertLessThanOrEqual(layout.infoTop + 24, layout.base + 0.001, "\(ratio)")
            XCTAssertGreaterThanOrEqual(layout.placeTop, safe.minY, "\(ratio) 字が上の帯に入る")
            // 写真は上と左右のフチが同じ 72。高さは十分
            XCTAssertEqual(layout.photoRect.minX, 72)
            XCTAssertEqual(layout.photoRect.minY, 72)
            XCTAssertEqual(layout.photoRect.maxX, 1008)
            XCTAssertEqual(layout.photoRect.maxY + 40, layout.placeTop)
            XCTAssertGreaterThan(layout.photoRect.height, 600, "\(ratio)")
        }
    }

    func testFilmLayout() {
        typealias F = ShareCardMap.FilmLayout
        for ratio in Self.ratios {
            let layout = F(ratio: ratio)
            let safe = ShareCardSafeArea.rect(ratio: ratio)
            // フィルム → 撮影地 → 撮影値 → 機材 → 撮影者。撮影者の行（24pt ≒ 29）が下端に収まる
            XCTAssertLessThan(layout.stripRect.maxY, layout.placeTop, "\(ratio)")
            XCTAssertLessThan(layout.placeTop, layout.heroTop, "\(ratio)")
            XCTAssertLessThan(layout.heroTop, layout.gearTop, "\(ratio)")
            XCTAssertLessThan(layout.gearTop, layout.authorTop, "\(ratio)")
            XCTAssertLessThanOrEqual(layout.authorTop + 29, safe.maxY, "\(ratio)")
            XCTAssertGreaterThanOrEqual(layout.placeTop, safe.minY, "\(ratio)")
            // 写真は穴の列の内側。穴はフィルムの中
            XCTAssertGreaterThan(layout.photoRect.height, 500, "\(ratio)")
            for hole in layout.holeRects {
                XCTAssertTrue(layout.stripRect.contains(hole), "\(ratio) \(hole)")
                XCTAssertFalse(hole.intersects(layout.photoRect), "\(ratio) \(hole)")
            }
            XCTAssertEqual(layout.holeRects.count, 36)
        }
        // 9:16 はフィードの 4:5 の切り取りの上端（285）からフィルムを始める
        XCTAssertEqual(F(ratio: .story).stripTop, 285)
        XCTAssertEqual(F(ratio: .portrait).stripTop, 56)
    }
}
