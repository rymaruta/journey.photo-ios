import XCTest
@testable import JourneyPhoto

/// マイページの留まった区分の札に、系統の上の端の効果（iOS 26）の入れ物が重ならない（札 #878・Mac run 2387、2399、2400 の数）
final class MyPagePinnedTabsEdgeTests: XCTestCase {
    func testMyPageHidesTheSystemTopScrollEdge() throws {
        let page = try AppSources.code("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        XCTAssertTrue(page.contains(".hidesSystemTopScrollEdge()"),
                      "マイページの縦の送りが系統の上の端の効果を出している（留まった札の上半分が押せない）")
        let scrim = try AppSources.code("Sources/JourneyPhoto/Features/Profile/TopBarScrim.swift")
        XCTAssertTrue(scrim.contains("self.scrollEdgeEffectHidden(true, for: .top)"))
    }

    /// 切り分けの旗（UI テストだけ）は、印が無ければ効かない（ふだんは引き下げの更新があり、上のバーを隠す）
    func testProbeFlagsAreOffByDefault() {
        UserDefaults.standard.removeObject(forKey: "JPPreviewPinNoRefresh")
        UserDefaults.standard.removeObject(forKey: "JPPreviewPinShowBar")
        XCTAssertFalse(PreviewSession.pinProbeNoRefresh)
        XCTAssertFalse(PreviewSession.pinProbeShowBar)
    }
}
