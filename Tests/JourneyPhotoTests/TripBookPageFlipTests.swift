import XCTest
@testable import JourneyPhoto

/// 開いた一冊で日のページを左右でめくる（札 #714・`TripBookPageFlip`）。2026-12-08 に `TripBookshelfTests` から分けた
final class TripBookPageFlipTests: XCTestCase, TripShelfFixture {

    /// 横に払い、その向きにめくる日があるときだけ指を受ける。縦の指・左の端からの指・1日目と表紙で右へ払う指は「戻る」へ
    func testPageFlipBegins() {
        let ids = ["day-1", "day-2", "day-3"]
        XCTAssertEqual(TripBookPageFlip.beginDirection(dx: -20, dy: 5, startX: 200, dayIDs: ids, passed: []), 1, "表紙で左へ払うと1日目")
        XCTAssertNil(TripBookPageFlip.beginDirection(dx: 20, dy: 5, startX: 200, dayIDs: ids, passed: []), "表紙で右へ払う指を取った")
        XCTAssertNil(TripBookPageFlip.beginDirection(dx: 20, dy: 5, startX: 200, dayIDs: ids, passed: ["day-1"]),
                     "1日目で右へ払う指を取った（「戻る」に譲る）")
        XCTAssertEqual(TripBookPageFlip.beginDirection(dx: 20, dy: 5, startX: 200, dayIDs: ids, passed: ["day-1", "day-2"]), -1)
        XCTAssertNil(TripBookPageFlip.beginDirection(dx: -20, dy: 5, startX: 200, dayIDs: ids, passed: Set(ids)), "最後の日の先")
        XCTAssertNil(TripBookPageFlip.beginDirection(dx: -10, dy: 30, startX: 200, dayIDs: ids, passed: []), "縦の指を取った")
        XCTAssertNil(TripBookPageFlip.beginDirection(dx: 20, dy: 0, startX: 10, dayIDs: ids, passed: ["day-1", "day-2"]),
                     "左の端からの「戻る」を取った")
    }

    /// 離したとき: 距離か速さが足りればめくる。足りなければ戻す
    func testPageFlipCommits() {
        XCTAssertEqual(TripBookPageFlip.commitDirection(dx: -80, velocityX: 0), 1)
        XCTAssertEqual(TripBookPageFlip.commitDirection(dx: 80, velocityX: 0), -1)
        XCTAssertNil(TripBookPageFlip.commitDirection(dx: -30, velocityX: -100))
        XCTAssertEqual(TripBookPageFlip.commitDirection(dx: -30, velocityX: -900), 1, "速く払ってもめくらない")
        XCTAssertNil(TripBookPageFlip.commitDirection(dx: -30, velocityX: 900), "逆の向きに速いのにめくった")
        XCTAssertEqual(TripBookPageFlip.followAngle(dx: -1000, width: 390), -TripBookPageFlip.followMax)
        XCTAssertEqual(TripBookPageFlip.followAngle(dx: 0, width: 390), 0)
    }

    /// めくる先は、いま読んでいる日の次と前。表紙を読んでいる間に左へ払うと 1 日目。端では何もしない
    func testPageFlipTarget() {
        let ids = ["day-1", "day-2", "day-4"]
        XCTAssertEqual(TripBookPageFlip.current(dayIDs: ids, passed: []), 0)
        XCTAssertEqual(TripBookPageFlip.targetID(dayIDs: ids, passed: [], direction: 1), "day-1")
        XCTAssertNil(TripBookPageFlip.targetID(dayIDs: ids, passed: [], direction: -1))
        XCTAssertEqual(TripBookPageFlip.targetID(dayIDs: ids, passed: ["day-1", "day-2"], direction: 1), "day-4",
                       "撮らなかった日を飛ばして次の見出しへ")
        XCTAssertEqual(TripBookPageFlip.targetID(dayIDs: ids, passed: ["day-1", "day-2"], direction: -1), "day-1")
        XCTAssertNil(TripBookPageFlip.targetID(dayIDs: ids, passed: Set(ids), direction: 1), "最後の日の先へめくった")
        XCTAssertNil(TripBookPageFlip.targetID(dayIDs: [], passed: [], direction: 1))
        XCTAssertEqual(TripBookPageFlip.headerID(day: 3), "day-3")
    }

    /// 🔴 めくる id は一冊の行の id と同じ（違うと送れない）。投稿した一冊と端末の一冊の両方に付ける。
    /// 指は UIKit のパンで受ける（`simultaneousGesture` の `DragGesture` は実機で離しても呼ばれなかった・2026-10-28）
    func testPageFlipIsWiredToBothBooks() throws {
        let rows = TripBook.pageRows(of: TripBook.days(of: try trip("t", year: 2026, month: 9, photos: 2)))
        XCTAssertEqual(rows.first?.id, TripBookPageFlip.headerID(day: 1))
        // 札 #859: めくる id は一冊の中身（`TripBookReading.summary`）の日の id。行の id と同じ
        let summary = TripBookReading.summary(of: try trip("t", year: 2026, month: 9, photos: 2))
        XCTAssertEqual(summary.dayIDs, [TripBookPageFlip.headerID(day: 1)])
        XCTAssertEqual(summary.rows.first?.id, summary.dayIDs.first)
        let book = try source("Features/Trips/TripBookView.swift")
        XCTAssertTrue(book.contains(".modifier(TripDayFlip(dayIDs: summary?.dayIDs ?? []))"))
        XCTAssertTrue(book.contains("flipID: TripBookPageFlip.headerID(day: day.number)"))
        XCTAssertTrue(book.contains(".tripDayFlipCatcher()"))
        // 日の見出しは2つの一冊で同じ部品（`TripBookDayHeading`）。めくる印と UI テストの名前はそこで付ける
        let parts = try source("Features/Trips/TripBookParts.swift")
        XCTAssertTrue(parts.contains(".tripDayHeader(id: flipID)"))
        XCTAssertTrue(parts.contains(".accessibilityIdentifier(\"trips.day.\\(number)\")"), "UI テストで日の見出しを探せない")
        let device = try source("Features/Trips/DeviceTripShelf.swift")
        XCTAssertTrue(device.contains(".modifier(TripDayFlip(dayIDs: shown.days.map(\\.id)))"))
        XCTAssertTrue(device.contains("flipID: day.id"))
        XCTAssertTrue(device.contains(".tripDayFlipCatcher()"))
        let flip = try source("Features/Trips/TripDayFlip.swift")
        XCTAssertFalse(flip.contains(".simultaneousGesture("), "指を SwiftUI の払いで受けている（実機で離しても呼ばれない）")
        XCTAssertFalse(flip.contains("DragGesture("))
        XCTAssertTrue(flip.contains("UIPanGestureRecognizer"))
        XCTAssertTrue(flip.contains("otherGestureRecognizer === host?.panGestureRecognizer"), "縦の送りが先に動く")
        XCTAssertTrue(flip.contains("return isNavigationPop(otherGestureRecognizer)"), "「戻る」の払いが先に動く")
        // 本を開く拡大（`navigationTransition(.zoom)`）の閉じる払いも待たせる: 積む画面の view だけでなく、縦の送りの祖先の view に
        // 付いた払いはどれも（Mac run 1765 の `testCapturesTripBookOpened`「左へ払っても日がめくれない」）
        let pop = try XCTUnwrap(flip.range(of: "private func isNavigationPop(_ other: UIGestureRecognizer) -> Bool {"))
        let popBody = String(flip[pop.upperBound...].prefix(300))
        XCTAssertTrue(popBody.contains("host.isDescendant(of: view)"), "拡大の閉じる払いが日めくりより先に指を取る")
        XCTAssertFalse(popBody.contains("navigationController?.view"), "積む画面の view の払いしか待たせていない")
        XCTAssertTrue(flip.contains("guard !reduceMotion else {"), "動きを減らす設定でも動かしている")
        // 読み上げの「次の日」「前の日」は見出し（読み上げで止まる要素）に付ける
        let header = try XCTUnwrap(flip.range(of: "private struct TripDayHeader: ViewModifier {"))
        XCTAssertTrue(flip[header.lowerBound...].prefix(1500).contains(".accessibilityAction(named: L(\"次の日\""))
        // めくる見た目は向きと透明度だけ（一冊の body は作り直さない）
        let follow = try XCTUnwrap(flip.range(of: "struct DayTurnFollow<Content: View>: View {"))
        let followBody = String(flip[follow.lowerBound...].prefix(600))
        XCTAssertTrue(followBody.contains(".rotation3DEffect(") && followBody.contains(".opacity(model.fade)"))
    }
}
