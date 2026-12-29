import XCTest
@testable import JourneyPhoto

/// マイページ・人のページで、自分（その人）の写真の格子を最初の画面に上げる。
///
/// 2026-10-21（全画面の点検）に旅の記録の線を畳み、BGM を見出しの中の1行にした。それでも格子は最初の画面の
/// いちばん下だった（カバー 240・BGM の札・旅の記録の節・行った県の札・空のハイライトの列）。
/// 2026-12-02（札 #794・owner「マイページは確かにこのかんじいいね！」の案 A）で、カバーを 150 に細くし、
/// BGM を1行に、旅の記録と行った県を高さ 64 の札1枚に、0件のハイライトの列を出さないようにした。
/// 2026-12-10（owner「曲の枠は少し小さすぎる」）: BGM の行だけ 44 に上げた（格子はその分 16pt 下がる）
final class ProfileGridFirstTests: XCTestCase {

    /// 🔴 表紙は 200（2026-12-23 owner。前は 150）・額縁と同じ。下の 2 割で黒へ溶かす
    func testCoverHeight() {
        XCTAssertEqual(ProfileCover.height, 200)
        XCTAssertEqual(ProfileCover.height, CoverFrameBand.height, "カバーと額縁で帯の高さが割れている")
        XCTAssertEqual(ProfileCoverFade.fadeStart, 0.8, accuracy: 0.0001)
    }

    /// 🔴 0件のハイライトは、自分のページでも列を出さない（読み終わる前も出さない）
    func testEmptyHighlightsAreHidden() {
        XCTAssertFalse(ProfileSections.showsHighlights(loaded: true, count: 0))
        XCTAssertFalse(ProfileSections.showsHighlights(loaded: false, count: 3))
        XCTAssertTrue(ProfileSections.showsHighlights(loaded: true, count: 1))
    }

    /// 🔴 BGM の行は高さ 44（押せる高さと同じ。2026-12-10 owner「曲の枠は少し小さすぎる」）。
    /// ジャケットは行の高さと同じ 44（行をそれ以上高くしない・枠や下のリンクは足さない）
    func testBgmRowIsTapHeight() {
        XCTAssertEqual(ProfileBgmLine.rowHeight, WebTheme.minTapTarget)
        XCTAssertEqual(ProfileBgmLine.artworkSide, ProfileBgmLine.rowHeight, "ジャケットが行の高さとずれる")
    }

    /// 🔴 旅の記録と行った県は高さ 44 の一行（2026-12-28。前は 64 の札）
    func testTravelIsOneLine() {
        XCTAssertEqual(TravelSummaryCardModel.height, 44)
    }
}
