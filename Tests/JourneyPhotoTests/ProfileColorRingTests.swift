import XCTest
@testable import JourneyPhoto

/// 顔の周りのプロフィールの色の輪（`ProfileColorRing`・2026-11-29 判断）。
/// 「なし」の人には出さない・保存の形（小文字の `#rrggbb`）にそろえる・黒い地で見えにくい色には白い線を添える
@MainActor
final class ProfileColorRingTests: XCTestCase {

    /// 「なし」（空・無い）と読めない値には輪を出さない（既定の色に化かさない）
    func testNoRingWithoutAColor() {
        XCTAssertNil(ProfileColorRing.look(nil))
        XCTAssertNil(ProfileColorRing.look(""))
        XCTAssertNil(ProfileColorRing.look("   "))
        XCTAssertNil(ProfileColorRing.look("red"))
        XCTAssertNil(ProfileColorRing.look("#12345"))
        XCTAssertNil(ProfileColorRing.look("#gggggg"))
    }

    /// 選んだ色はそのまま（大文字・前後の空白は保存の形にそろえる）。明るい色は白い線を添えない
    func testChosenColorIsShownAsIs() {
        XCTAssertEqual(ProfileColorRing.look("#34D399"), .init(hex: "#34d399", outlined: false))
        XCTAssertEqual(ProfileColorRing.look(" #38bdf8\n"), .init(hex: "#38bdf8", outlined: false))
        // 真鍮に近い色を選んだ人も、色はそのまま（形でストーリーの輪と見分ける）
        XCTAssertEqual(ProfileColorRing.look("#c9a66b"), .init(hex: "#c9a66b", outlined: false))
    }

    /// 黒い地で見えにくい色は、色を変えずに外へ白い線を添える（`ThemeColor.isHardToSeeOnBlack` と同じ線引き）
    func testHardToSeeColorGetsAnOutline() {
        for hex in ["#000000", "#1a1a2e", "#202020", "#3b0a0a"] {
            XCTAssertTrue(ThemeColor.isHardToSeeOnBlack(hex), "前提: \(hex) は見えにくい色")
            XCTAssertEqual(ProfileColorRing.look(hex), .init(hex: hex, outlined: true), hex)
        }
        for hex in ["#ffffff", "#34d399", "#f0565a"] {
            XCTAssertEqual(ProfileColorRing.look(hex)?.outlined, false, hex)
        }
    }

    /// 細い輪（2pt）。添える線は 1pt で、輪の太さは変えない。白い線は「見た」のストーリーの輪（白 22%）より濃い
    func testRingIsThin() {
        XCTAssertEqual(ProfileColorRing.width, 2)
        XCTAssertEqual(ProfileColorRing.outlineWidth, 1)
        XCTAssertGreaterThan(ProfileColorRing.outlineOpacity, StoryRingMetrics.seenOpacity)
    }

    /// 見本の利用者でなければ、保存してある色をそのまま出す
    func testShownColorUsesTheProfileForOtherPeople() {
        XCTAssertEqual(ProfileColorRing.shownColor("#34d399", userId: "someone-else-\(UUID().uuidString)"), "#34d399")
        XCTAssertNil(ProfileColorRing.shownColor(nil, userId: nil))
    }
}
