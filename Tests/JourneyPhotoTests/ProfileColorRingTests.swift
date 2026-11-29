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
