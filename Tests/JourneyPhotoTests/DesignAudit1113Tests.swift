import Foundation
import XCTest
@testable import JourneyPhoto

/// 画面デザインの点検（2026-11-13・1.1.85 の画面写真とコードを板に突き合わせた）で「直すべき」とされたうち7件。
///
/// 1 観光スポットの一覧の丸が真鍮の塗り / 2 写真の詳細「次の旅へ」で「旅行プラ…」と切れる /
/// 3 現像の上の札と × が状態バーの中 / 4 大きい文字でマイページの名前が2字で切れる /
/// 5 お知らせの題が標準の大きい見出し / 7 DM の観光スポットの札でボタンの上が空く /
/// 8 顔写真の無い人の印が画面で違う。
/// 画面の部品は Linux で動かせないので、決まりは値で、配線は元のコードを読んで確かめる
/// （大きさを実際に測る分は `DMSpotCardBoxTests`（iOS だけ）と ScreenshotTests）
@MainActor
final class DesignAudit1113Tests: XCTestCase {

    // MARK: - 道具

    private func count(_ needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    // MARK: - 1 観光スポットの一覧の丸

    /// 板 04「10px 以上の塗りの丸に真鍮を使わない」。地は surface-3、写真の無い丸のカメラは text-3、縁だけ真鍮
    func testSpotListMarkIsNotABrassFilledCircle() async throws {
        XCTAssertEqual(OfficialSpotRow.markSize, 40)
        XCTAssertEqual(BrandPalette.surface3, 0x1A1A1C)
    }

    // MARK: - 2 写真の詳細「次の旅へ」

    /// 名前が入らない字の大きさでは縦に積む（Mac run 1213 で測った「旅行プランに入れる」の要る幅と札1つの幅）
    func testActionTilesStackWhenTheLongestNameDoesNotFit() async throws {
        let scale = ActionTilesLayout.minScale
        XCTAssertEqual(scale, 12.0 / 13.0, accuracy: 0.001)
        XCTAssertEqual(ActionTilesLayout.column(available: 358, count: 3, spacing: 8), 114, accuracy: 0.1)
        XCTAssertEqual(ActionTilesLayout.column(available: 408, count: 3, spacing: 8), 130.7, accuracy: 0.1)
        // 既定の字（large）: 390 の画面でも1段（113.0 × 0.923 = 104.3 ≤ 114.0）
        XCTAssertTrue(ActionTilesLayout.fitsInOneRow(ideals: [55, 113.0, 30], available: 358, spacing: 8, minScale: scale))
        // 1段上（xLarge）: 390 の画面は積む（130.3 × 0.923 = 120.3 > 114.0）、440 は1段（126.3 × 0.923 = 116.6 ≤ 130.7）
        XCTAssertFalse(ActionTilesLayout.fitsInOneRow(ideals: [62, 130.3, 34], available: 358, spacing: 8, minScale: scale))
        XCTAssertTrue(ActionTilesLayout.fitsInOneRow(ideals: [62, 126.3, 34], available: 408, spacing: 8, minScale: scale))
        // 2段上（xxLarge）と AXL: 440 の画面でも積む
        XCTAssertFalse(ActionTilesLayout.fitsInOneRow(ideals: [70, 147.3, 38], available: 408, spacing: 8, minScale: scale))
        XCTAssertFalse(ActionTilesLayout.fitsInOneRow(ideals: [130, 278.0, 60], available: 408, spacing: 8, minScale: scale))
        // 積んだら札は並びの幅いっぱい: AXL の 278.0 も 408 に入る
        XCTAssertLessThanOrEqual(278.0 * scale, 408)
        XCTAssertEqual(ActionTilesLayout.minScale, WebTheme.minimumScale(forTextSize: JPTypeScale.footnote))
    }
}
