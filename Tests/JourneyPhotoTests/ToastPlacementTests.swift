import XCTest
@testable import JourneyPhoto

/// 知らせ（トースト）が地図の札の「行きたい」を覆わない（2026-11-20・run 1604 と 1608 の `testMapSpotCardWishAndTapMapToClose`）。
///
/// run 1608 の数（iPhone 18 Pro Max の模擬機）: 画面の下端 956、札の上端 467.3、「行きたい」の枠 y 779〜823。
/// 知らせはいつも下から 116（2行で約 780〜840）に出て「行きたい」に重なり、もう一度押すと知らせを閉じるだけだった
final class ToastPlacementTests: XCTestCase {

    func testToastGoesAboveTheMapCard() {
        XCTAssertEqual(ToastPlacement.bottomPadding(containerMaxY: 956, keepClearAbove: nil), 116)
        let padding = ToastPlacement.bottomPadding(containerMaxY: 956, keepClearAbove: 467.3)
        let toastBottom = 956 - padding
        XCTAssertLessThan(toastBottom, 467.3, "知らせが札に重なる")
        XCTAssertLessThan(toastBottom, 779, "知らせが「行きたい」に重なる")
        // 札が低い（下端近く）でも、いつもの所より下には出さない
        XCTAssertEqual(ToastPlacement.bottomPadding(containerMaxY: 956, keepClearAbove: 900), 116)
        // 壊れた値ではいつもの所
        XCTAssertEqual(ToastPlacement.bottomPadding(containerMaxY: 956, keepClearAbove: .infinity), 116)
        XCTAssertEqual(ToastPlacement.bottomPadding(containerMaxY: 956, keepClearAbove: 1200), 116)
    }

    /// ストーリーの上のシートでは、下の札を替える「見る」を出さない（札はストーリーの裏で替わる）。受信箱やお知らせでは出す。
    /// 札を替えない一手（もう一度、など）と「元に戻す」は、どちらでも出す
    @MainActor
    func testTabMovingActionIsHiddenOverStories() throws {
        let toasts = ToastCenter()
        toasts.showWished("行きたい場所に入れました", kind: .success)
        let wished = try XCTUnwrap(toasts.current)
        XCTAssertEqual(wished.text, "行きたい場所に入れました")
        XCTAssertTrue(wished.offersAction(tabMoves: true), "受信箱の「見る」まで消えた")
        XCTAssertFalse(wished.offersAction(tabMoves: false), "ストーリーの上で「見る」が出る")

        toasts.show("失敗しました", kind: .failure, actionTitle: "もう一度") {}
        XCTAssertEqual(toasts.current?.offersAction(tabMoves: false), true, "札を替えない一手まで消えた")
        toasts.show("外しました")
        XCTAssertEqual(toasts.current?.offersAction(tabMoves: true), false)
        toasts.show("外しました", undo: ToastCenter.Undo(title: "元に戻す") { true })
        XCTAssertNotNil(toasts.undo)
        toasts.dismiss()
    }

    /// 地図の札が出ている間だけ上端を置き、消えたら外す。知らせはその値で高さを決める
    func testMapCardAndRootAreWired() throws {
        let map = try AppSources.text("Sources/JourneyPhoto/Features/Map/PhotoMapView.swift")
        let card = try XCTUnwrap(map.range(of: "private func officialCard("))
        let end = try XCTUnwrap(map.range(of: ".accessibilityIdentifier(\"map.officialCard\")", range: card.upperBound..<map.endIndex))
        let body = map[card.upperBound..<end.lowerBound]
        XCTAssertTrue(body.contains("toasts.keepClearAbove = top"), "地図の札が知らせに上端を渡していない")
        XCTAssertTrue(body.contains(".onDisappear { toasts.keepClearAbove = nil }"), "札が消えても知らせが上に残る")
        let rootView = try AppSources.text("Sources/JourneyPhoto/App/RootView.swift")
        // 2026-12-13: 高さを決めるのは知らせの入れ物（`ToastOverlayHost`）。RootView は知らせを見張らない
        XCTAssertTrue(rootView.contains("ToastOverlayHost()"), "知らせの置き場が全体に無い")
        let overlay = try AppSources.text("Sources/JourneyPhoto/Features/Common/ToastOverlay.swift")
        XCTAssertTrue(overlay.contains("ToastPlacement.bottomPadding(containerMaxY:"), "知らせが覆ってはいけない所を見ていない")
        XCTAssertFalse(rootView.contains("ToastOverlay().padding(.bottom, 116)"))
    }

    /// 2026-12-16（頁28 案4）: スタンプ帳の「スタンプを撮る」の帯も、知らせを帯の上に出す（探すの欄と同じ口）
    func testStampBarKeepsToastsAbove() throws {
        let book = try AppSources.code("Sources/JourneyPhoto/Features/Profile/MichiStampBook.swift")
        let bar = try XCTUnwrap(book.range(of: "private var bottomBar: some View {"))
        let end = try XCTUnwrap(book.range(of: "struct MichiNotice", range: bar.upperBound..<book.endIndex))
        XCTAssertTrue(book[bar.upperBound..<end.lowerBound].contains(".keepsToastsAbove()"), "知らせが「スタンプを撮る」に重なる")
        let center = try AppSources.code("Sources/JourneyPhoto/Core/Storage/ToastCenter.swift")
        // 消えるときは自分が置いた値だけ外す（地図の札の値を消さない）
        XCTAssertTrue(center.contains("if let keptTop, toasts.keepClearAbove == keptTop { toasts.keepClearAbove = nil }"))
    }
}
