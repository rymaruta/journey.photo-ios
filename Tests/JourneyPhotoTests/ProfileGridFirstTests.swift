import XCTest
@testable import JourneyPhoto

/// マイページ・人のページで、自分（その人）の写真の格子を最初の画面に上げる。
///
/// 2026-10-21（全画面の点検）に旅の記録の線を畳み、BGM を見出しの中の1行にした。それでも格子は最初の画面の
/// いちばん下だった（カバー 240・BGM の札・旅の記録の節・行った県の札・空のハイライトの列）。
/// 2026-12-02（札 #794・owner「マイページは確かにこのかんじいいね！」の案 A）で、カバーを 150 に細くし、
/// BGM を1行に、旅の記録と行った県を高さ 64 の札1枚に、0件のハイライトの列を出さないようにした
final class ProfileGridFirstTests: XCTestCase {

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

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

    /// 🔴 マイページの見出しの下は、旅の記録の札1枚だけ（旅の記録の節と行った県の札を直に置かない）。
    /// 人のページも同じ札（画面ごとに見た目を割らない）
    func testHeaderHasOneTravelCard() throws {
        let page = try source("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        XCTAssertTrue(page.contains("TravelSummaryCard(summary: summary"), "マイページが旅の記録の札を使っていない")
        XCTAssertFalse(page.contains("TravelRecordSection("), "マイページに旅の記録の節が直に残っている")
        XCTAssertFalse(page.contains("VisitedMapEntryCard()"), "マイページに行った県の札が直に残っている")
        let other = try source("Sources/JourneyPhoto/Features/Profile/UserProfileView.swift")
        XCTAssertTrue(other.contains("TravelSummaryCard(summary: summary, isMine: false)"), "人のページが同じ札を使っていない")
        XCTAssertFalse(other.contains("TravelRecordSection("), "人のページに旅の記録の節が直に残っている")
        // 節と行った県の札は、札を押した先の画面に置く
        let card = try source("Sources/JourneyPhoto/Features/Profile/TravelSummaryCard.swift")
        XCTAssertTrue(card.contains("TravelRecordSection(summary: summary, isMine: isMine)"))
        XCTAssertTrue(card.contains("if isMine { VisitedMapEntryCard() }"))
    }

    /// 🔴 BGM は見出しの中の1行（数の下の札にしない）。格子の札より上に札の BGM を置かない
    func testBgmIsALineInTheHeader() throws {
        let page = try source("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        let header = try XCTUnwrap(page.range(of: "private func header(_ profile: UserProfile)"))
        let headerEnd = try XCTUnwrap(page.range(of: "private func avatar(", range: header.upperBound..<page.endIndex))
        XCTAssertTrue(page[header.upperBound..<headerEnd.lowerBound].contains("bgmLine(profile)"),
                      "BGM が見出しの中に無い")
        let scroll = try XCTUnwrap(page.range(of: "private func scroll(topInset: CGFloat"))
        let scrollEnd = try XCTUnwrap(page.range(of: "private func reloadAll()", range: scroll.upperBound..<page.endIndex))
        let body = String(page[scroll.upperBound..<scrollEnd.lowerBound])
        XCTAssertFalse(body.contains("bgmLine("), "BGM が見出しの外（格子の上）に出ている")
        XCTAssertEqual(ProfileBgmLine.rowHeight, 28, "曲の行が1行の高さでない")
    }

    /// 🔴 旅の記録の画面では、写真をつないだ線を初めから開いて出す（プロフィールで畳んでいた「線を見る」は外した）
    func testRouteIsOpenOnTheRecordScreen() throws {
        let view = try source("Sources/JourneyPhoto/Features/Profile/TravelRecordView.swift")
        XCTAssertTrue(view.contains("if let shape {"), "線を出す条件に畳んだ状態が残っている")
        XCTAssertFalse(view.contains("routeToggle"), "使わなくなった開け閉めが残っている")
        let section = try source("Sources/JourneyPhoto/Features/Profile/TravelRecordSection.swift")
        XCTAssertFalse(section.contains("routeOpen"), "使わなくなった畳んだ状態が残っている")
    }
}
