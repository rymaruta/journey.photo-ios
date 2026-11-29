import XCTest
@testable import JourneyPhoto

/// 顔の周りのプロフィールの色の輪（`ProfileColorRing`・2026-11-29 判断）。
/// 「なし」の人と黒い地で見えにくい色の人には出さない・保存の形（小文字の `#rrggbb`）にそろえる
@MainActor
final class ProfileColorRingTests: XCTestCase {

    /// 「なし」（空・無い）と読めない値には輪を出さない（既定の色に化かさない）
    func testNoRingWithoutAColor() {
        XCTAssertNil(ProfileColorRing.color(nil))
        XCTAssertNil(ProfileColorRing.color(""))
        XCTAssertNil(ProfileColorRing.color("   "))
        XCTAssertNil(ProfileColorRing.color("red"))
        XCTAssertNil(ProfileColorRing.color("#12345"))
        XCTAssertNil(ProfileColorRing.color("#gggggg"))
    }

    /// 選んだ色はそのまま（大文字・前後の空白は保存の形にそろえる）
    func testChosenColorIsShownAsIs() {
        XCTAssertEqual(ProfileColorRing.color("#34D399"), "#34d399")
        XCTAssertEqual(ProfileColorRing.color(" #38bdf8\n"), "#38bdf8")
        XCTAssertEqual(ProfileColorRing.color("#ffffff"), "#ffffff")
        XCTAssertEqual(ProfileColorRing.color("#f0565a"), "#f0565a")
    }

    /// 黒い地で見えにくい色は出さない（暗い線が「見た」のストーリーの輪の黒いすき間に見える）。
    /// 線引きは編集画面の注意書きと同じ `ThemeColor.isHardToSeeOnBlack`
    func testHardToSeeColorIsNotShown() {
        for hex in ["#000000", "#1a1a2e", "#202020", "#3b0a0a", "#1A1A2E"] {
            XCTAssertTrue(ThemeColor.isHardToSeeOnBlack(hex), "前提: \(hex) は見えにくい色")
            XCTAssertNil(ProfileColorRing.color(hex), hex)
        }
    }

    /// 真鍮に近い色は出さない（未見のストーリーの輪と見分けがつかない・Mac run 1946 の画面写真）。
    /// 金・山吹・オレンジのように系統は近くても離れた色は出す
    func testNearBrassColorIsNotShown() {
        for hex in ["#c9a66b", "#C9A66B", "#e0c38c", "#bfa77a", "#e5c07b", "#f2a66b", "#a0826d"] {
            XCTAssertTrue(ThemeColor.isNearBrass(hex), "\(hex) は真鍮に近い")
            XCTAssertNil(ProfileColorRing.color(hex), hex)
        }
        for hex in ["#d4af37", "#b8860b", "#fbbf24", "#ffd700", "#c0c0c0", "#ffffff", "#34d399"] {
            XCTAssertFalse(ThemeColor.isNearBrass(hex), "\(hex) は真鍮から離れている")
            XCTAssertNotNil(ProfileColorRing.color(hex), hex)
        }
    }

    /// 色の差の式（CIE76）。同じ色は 0、黒と白は 100
    func testColorDistance() {
        XCTAssertEqual(BrandPalette.colorDistance(0xC9A66B, 0xC9A66B), 0, accuracy: 0.0001)
        XCTAssertEqual(BrandPalette.colorDistance(0x000000, 0xFFFFFF), 100, accuracy: 0.1)
        XCTAssertEqual(BrandPalette.colorDistance(0xC9A66B, 0xD4AF37), 28.1, accuracy: 0.2)
    }

    /// 細い輪（2pt・ストーリーの輪の線と同じ太さ）
    func testRingIsThin() {
        XCTAssertEqual(ProfileColorRing.width, 2)
        XCTAssertEqual(ProfileColorRing.width, StoryRingMetrics.stroke)
    }

    /// 見本の利用者でなければ、保存してある色をそのまま出す
    func testShownColorUsesTheProfileForOtherPeople() {
        XCTAssertEqual(ProfileColorRing.shownColor("#34d399", userId: "someone-else-\(UUID().uuidString)"), "#34d399")
        XCTAssertNil(ProfileColorRing.shownColor(nil, userId: nil))
    }
}
