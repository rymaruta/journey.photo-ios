import XCTest
@testable import JourneyPhoto

/// マイページ・人のページで、自分（その人）の写真の格子を最初の画面に上げる。
///
/// 2026-10-21（全画面の点検）に旅の記録の線を畳み、BGM を見出しの中の1行にした。それでも格子は最初の画面の
/// いちばん下だった（カバー 240・BGM の札・旅の記録の節・行った県の札・空のハイライトの列）。
/// 2026-12-02（札 #794・owner「マイページは確かにこのかんじいいね！」の案 A）で、カバーを 150 に細くし、
/// BGM を1行に、旅の記録と行った県を高さ 64 の札1枚に、0件のハイライトの列を出さないようにした
final class ProfileGridFirstTests: XCTestCase {

    /// 🔴 表紙は細く（150・額縁と同じ）。下の 2 割で黒へ溶かす
    func testCoverIsThin() {
        XCTAssertEqual(ProfileCover.height, 150)
        XCTAssertEqual(ProfileCover.height, CoverFrameBand.height, "カバーと額縁で帯の高さが割れている")
        XCTAssertEqual(ProfileCoverFade.fadeStart, 0.8, accuracy: 0.0001)
    }

    /// 🔴 0件のハイライトは、自分のページでも列を出さない（読み終わる前も出さない）
    func testEmptyHighlightsAreHidden() {
        XCTAssertFalse(ProfileSections.showsHighlights(loaded: true, count: 0))
        XCTAssertFalse(ProfileSections.showsHighlights(loaded: false, count: 3))
        XCTAssertTrue(ProfileSections.showsHighlights(loaded: true, count: 1))
    }

    /// 🔴 BGM は1行（見た目 28）。押せる範囲は形だけ 44 へ広げる（並びの高さは 28 のまま）。
    /// 2026-12-05: 左はジャケット 28（行の高さと同じ。行を高くしない）
    func testBgmIsOneLine() {
        XCTAssertEqual(ProfileBgmLine.rowHeight, 28)
        XCTAssertEqual(ProfileBgmLine.rowHeight + ProfileBgmLine.tapSlack * 2, WebTheme.minTapTarget, accuracy: 0.001)
        XCTAssertEqual(ProfileBgmLine.artworkSide, ProfileBgmLine.rowHeight, "ジャケットが行の高さ 28 とずれる（格子を押し下げる）")
    }

    /// 🔴 旅の記録と行った県は高さ 64 の札1枚（前は節と札で約 170pt）
    func testTravelIsOneCard() {
        XCTAssertEqual(TravelSummaryCardModel.height, 64)
    }
}
