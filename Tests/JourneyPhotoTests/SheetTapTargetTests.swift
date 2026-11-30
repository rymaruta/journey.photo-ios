import XCTest
@testable import JourneyPhoto

/// 下の高さに開くシートの中の当たり（札 #768・2026-11-30 判断）。
///
/// 下の高さ（`.medium`・`.fraction`・`.height`）のシートは浮いた形で 0.9636 倍に縮んで描かれ、44pt で組んだ当たりが
/// 42.4pt になっていた（Mac run 1911）。下の高さのシートは `jpSheetDetents` で開き、中の当たりを 46pt にする。
/// 描いたあとの大きさは Mac の UI テストが確かめる（`assertSheetTap`・43.5 以上）。ここは値と、開き方の取りこぼしを見る
final class SheetTapTargetTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/JourneyPhoto")
    }

    /// 縮んでも 44pt を割らない大きさ: 46 は保てて、44 ちょうどは割る（だから 44 のままでは足りなかった）
    func testShrunkTargetsKeep44() {
        XCTAssertTrue(JPSheetTap.holdsMinimum(JPSheetTap.target), "46 × 0.9636 が 44 を割る")
        XCTAssertFalse(JPSheetTap.holdsMinimum(WebTheme.minTapTarget), "44 ちょうどで足りるなら広げる訳が無い")
        XCTAssertEqual(JPSheetTap.target * JPSheetTap.floatingScale, 44.33, accuracy: 0.01)
        // 主なボタン（50・確かめの大きさ）は縮んでも 48 ある
        XCTAssertTrue(JPSheetTap.holdsMinimum(JPOutlineSize.confirm.height))
        XCTAssertTrue(JPSheetTap.holdsMinimum(JPHeight.primaryButton))
        // 副ボタン（44）は見た目のまま。当たりだけ広げる（`webTappable`）
        XCTAssertFalse(JPSheetTap.holdsMinimum(JPOutlineSize.regular.height))
    }

    /// 環境の既定は 44（シートの外は今までどおり）
    func testDefaultTargetIs44() {
        XCTAssertEqual(JPTapTargetKey.defaultValue, WebTheme.minTapTarget)
    }

    /// 行った県の札（#763 で先に直した所）も同じ値を使う（写しを作らない）
    func testVisitedCardUsesSharedTarget() {
        XCTAssertEqual(VisitedPrefectureCard.tapTarget, JPSheetTap.target)
    }

    /// 🔴 下の高さに開くシートは、どれも `jpSheetDetents` で開く。`presentationDetents` をそのまま書いてよいのは
    /// `.large` だけのシート（縮まない）。新しいシートを下の高さで足して当たりを広げ忘れたら落ちる
    func testPartialSheetsUseSheetDetents() throws {
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)!
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        var partial = 0
        for file in files where file.lastPathComponent != "SheetTapTarget.swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            for line in text.components(separatedBy: "\n") where line.contains(".presentationDetents(") {
                XCTAssertTrue(line.contains(".presentationDetents([.large])"),
                              "\(file.lastPathComponent): 下の高さのシートを jpSheetDetents で開いていない: \(line)")
            }
            partial += text.components(separatedBy: ".jpSheetDetents(").count - 1
        }
        // 札 #768 の時点で 18 か所（行った県の札を含む）。減ったなら、シートを消したのか開き方を戻したのかを見る
        XCTAssertGreaterThanOrEqual(partial, 18, "下の高さのシートの数が減った: \(partial)")
    }
}
