import XCTest
@testable import JourneyPhoto

/// すれちがいの束の「‹ 1 / 7 枚 ›」（2026-11-14 判断・人間工学の点検・WCAG 2.5.1・`PassViewerPager`）。
/// 払わなくても押して前・次の乗車券へ行ける。払う・回す操作は残す
final class PassViewerPagerTests: XCTestCase {

    /// 最初では前へ、最後では次へ行けない。1枚だけなら両方とも行けない
    func testEdges() {
        XCTAssertFalse(PassViewerPager.canGoBack(index: 0, count: 7), "最初の1枚で ‹ を押せる")
        XCTAssertTrue(PassViewerPager.canGoForward(index: 0, count: 7))
        XCTAssertTrue(PassViewerPager.canGoBack(index: 3, count: 7))
        XCTAssertTrue(PassViewerPager.canGoForward(index: 3, count: 7))
        XCTAssertTrue(PassViewerPager.canGoBack(index: 6, count: 7))
        XCTAssertFalse(PassViewerPager.canGoForward(index: 6, count: 7), "最後の1枚で › を押せる")
        XCTAssertFalse(PassViewerPager.canGoBack(index: 0, count: 1))
        XCTAssertFalse(PassViewerPager.canGoForward(index: 0, count: 1))
        XCTAssertFalse(PassViewerPager.canGoBack(index: 0, count: 0))
        XCTAssertFalse(PassViewerPager.canGoForward(index: 0, count: 0))
    }

    /// 券が抜けたあとの位置: 見ていた券、無ければ次に残っている券、後ろに無ければいちばん後ろ
    func testPositionAfterRemoval() {
        func after(_ index: Int, _ old: [String], _ new: [String]) -> String? {
            PassViewerPager.position(after: index, from: old, to: new).map { new[$0] }
        }
        // 同じ人の券が前にもある人をブロック（数で詰めると D へ飛ぶ）
        XCTAssertEqual(after(2, ["A1", "B", "A2", "C", "D"], ["B", "C", "D"]), "C")
        XCTAssertEqual(after(1, ["A", "B", "C"], ["A", "C"]), "C", "1枚だけ抜けたら同じ位置")
        XCTAssertEqual(after(2, ["A", "B", "C"], ["A", "B"]), "B", "最後の1枚が抜けたら1つ前")
        XCTAssertEqual(after(2, ["A", "B", "C"], ["B", "C"]), "C", "見ている券が残っているのに動いた")
        XCTAssertNil(after(0, ["A"], []), "1枚も無いのに閉じない")
    }

    /// 「ありがとう」の送りかけと失敗は、押した券の写真だけに出る
    func testThanksAreKeptPerPhoto() {
        var thanks = PassThanks()
        XCTAssertTrue(thanks.begin("a"))
        XCTAssertFalse(thanks.begin("a"), "二重に送る")
        XCTAssertTrue(thanks.begin("b"), "ほかの券のボタンまで止まる")
        thanks.fail("a")
        thanks.end("a")
        XCTAssertTrue(thanks.hasFailed("a"))
        XCTAssertFalse(thanks.hasFailed("b"), "失敗の文が別の券に出る")
        XCTAssertTrue(thanks.isSending("b"))
        thanks.dismissFailure("b")
        XCTAssertTrue(thanks.hasFailed("a"), "別の券から移ったら、まだ見ていない失敗の文が消えた")
        XCTAssertTrue(thanks.begin("a"))
        XCTAssertFalse(thanks.hasFailed("a"), "送り直している間も前の失敗が残る")
    }

    /// 枚数の字・読み上げの名前は「乗車券」・押せない側は板の 32%
    func testWordsAndDim() {
        let parts = PassViewerPager.countParts(index: 1, count: 7)
        XCTAssertEqual(parts.number, "2 / 7")
        XCTAssertEqual(parts.unit, "枚", "単位を分けて返さない（数と同じ大きさになる）")
        XCTAssertEqual(PassViewerPager.previousLabel, "前の乗車券")
        XCTAssertEqual(PassViewerPager.nextLabel, "次の乗車券")
        XCTAssertEqual(PassViewerPager.disabledOpacity, 0.32)
    }

    /// 束の画面のつなぎ: 下のボタンの行の上に「‹ 枚数 ›」・押せない側は押せなくする・払う操作と読み上げの操作は残す・
    /// 上の眉の下に枚数を重ねて出さない・案内は「次のカード」を言わない（ボタンで分かる）
    func testViewerWiring() throws {
        let viewer = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassViewerView.swift")
        for part in ["pager.viewTypeBoundary()\n                    actions(current)",
                     "PassViewerPager.canGoBack(index: index, count: count)",
                     "PassViewerPager.canGoForward(index: index, count: count)",
                     ".disabled(!enabled)", ".opacity(enabled ? 1 : PassViewerPager.disabledOpacity)",
                     ".accessibilityLabel(label)", ".webTappable()",
                     // 払う・回す操作（速さの境目は変えない）と読み上げの操作は残す
                     // 読み上げの操作の名前は「次の乗車券」（呼び名の統一・`PassWordingTests`・2026-11-14 統合 1.1.90）
                     "PassSpinGesture.classify(", "accessibilityAction(named: L(\"次の乗車券\""] {
            XCTAssertTrue(viewer.contains(part), "束の画面に \(part) が無い")
        }
        XCTAssertEqual(viewer.components(separatedBy: "PassViewerPager.countParts(").count - 1, 1,
                       "枚数を2か所に出している（上の眉の下に残っている）")
        XCTAssertFalse(viewer.contains("払って次のカード"), "案内がまだ払って次へ行く説明をしている")
        XCTAssertFalse(viewer.contains("素早く払うと次のカード"), "案内がまだ払って次へ行く説明をしている")
        // 速さの境目は変えていない（2026-11-14: 変える根拠の数字が無い）
        XCTAssertEqual(PassSpinGesture.flickDuration, 0.25)
        XCTAssertEqual(PassSpinGesture.flickDistance, 200)
        XCTAssertEqual(PassSpinGesture.flickTravel, 120)
    }
}
