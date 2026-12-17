import XCTest
@testable import JourneyPhoto

/// 画面全体を走る決まりの見張り（2026-12-17 判断・札 #961・#816）。
///
/// 以前は画面ごとの試験（旅・ホーム・探す・AI の画面）が、決まったファイルだけを読んで
/// 「12pt 未満の字を作らない」「系統の赤・緑を出さない」を見ていた。新しい画面が増えるたびに抜けるので、
/// 全ファイルを走る1か所にまとめた。`Tools/source-reading-baseline.json` の `keep`（規約の見張り）に置く。
final class TextAndColorSweepTests: XCTestCase {

    /// 12pt 未満の字を直に書いている既存の所（見え方は変えない）。新しく足さない。
    /// ProfileHandleLine は @名前の1行（11pt）。直すときは見え方が変わるので owner の判断
    private static let knownSmallText: Set<String> = ["Features/Profile/ProfileHandleLine.swift"]

    /// 本文は 12pt 以上（眉ラベルだけ 11・CLAUDE.md・板 02）。等幅の数字（`JPFont.mono(`）と
    /// `.font(.system(size: N))`（太さを付けない直書き）を全画面から探す
    func testNoFixedTextBelowTwelveInAnyScreen() throws {
        let mono = try NSRegularExpression(pattern: #"JPFont\.mono\((\d+(?:\.\d+)?)"#)
        let system = try NSRegularExpression(pattern: #"\.font\(\.system\(size: (\d+(?:\.\d+)?)\)\)"#)
        var offenders: [String] = []
        for file in try AppSources.swiftFiles() where !Self.knownSmallText.contains(file.path) {
            for line in AppSources.droppingCommentLines(file.text).components(separatedBy: "\n") {
                // 絵（SF Symbols）の大きさは字ではない。1〜3pt は目に見えない測り用の部品
                if line.contains("Image(systemName") { continue }
                let range = NSRange(line.startIndex..., in: line)
                for regex in [mono, system] {
                    for match in regex.matches(in: line, range: range) {
                        guard let r = Range(match.range(at: 1), in: line), let size = Double(line[r]), size >= 4, size < 12 else { continue }
                        offenders.append("\(file.path): \(size)pt")
                    }
                }
            }
        }
        XCTAssertEqual(offenders, [], "12pt 未満の字を直に書いている（眉ラベルは `jpEyebrow` を使う）")
    }

    /// 画面に系統の赤・緑を出さない（危険は `WebTheme.danger`、色は白・黒・真鍮・危険だけ）。
    /// メニュー・スワイプ・確認ダイアログの `role: .destructive` は系統の部品なので対象外
    func testNoSystemRedOrGreenInAnyScreen() throws {
        let banned = ["Color.red", "Color.green", "(.red)", "(.green)", "foregroundStyle(.red", "foregroundStyle(.green",
                      "tint(.red", "tint(.green"]
        var offenders: [String] = []
        for file in try AppSources.swiftFiles() {
            let code = AppSources.droppingCommentLines(file.text)
            for word in banned where code.contains(word) { offenders.append("\(file.path): \(word)") }
        }
        XCTAssertEqual(offenders, [], "系統の赤・緑を画面に出している")
    }

    /// 答えごとの「どこで答えたか」の1行は出さない（2026-11-22 owner「この文章出す意味ある？」）。
    /// 戻すときは owner の判断
    func testAnswerNeverNamesWhereItWasAnswered() throws {
        let old = ["サーバーの AI で答えました", "この iPhone の中で答えました", "この iPhone の中で言葉を読み", "engineLine",
                   "search.ask.engine\""]
        var offenders: [String] = []
        for file in try AppSources.swiftFiles() {
            let code = AppSources.droppingCommentLines(file.text)
            for word in old where code.contains(word) { offenders.append("\(file.path): \(word)") }
        }
        XCTAssertEqual(offenders, [], "答えの下の「どこで答えたか」の1行が戻っている")
    }
}
