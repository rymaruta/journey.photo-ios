import XCTest
@testable import JourneyPhoto

/// 画面全体を走る決まりの見張り（2026-12-17 判断・札 #961・#816）。
///
/// 以前は画面ごとの試験（旅・ホーム・探す・AI の画面）が、決まったファイルだけを読んで
/// 「12pt 未満の字を作らない」「系統の赤・緑を出さない」を見ていた。新しい画面が増えるたびに抜けるので、
/// 全ファイルを走る1か所にまとめた。`Tools/source-reading-baseline.json` の `keep`（規約の見張り）に置く。
final class TextAndColorSweepTests: XCTestCase {

    /// 12pt 未満の字を直に書いている既存の所（見え方は変えない・新しく足さない）。ファイル単位で、理由つき。
    /// **直すかどうかは owner の判断**（CLAUDE.md: 本文系の最小は 12pt・眉ラベルだけ 11・硬貨の COIN の刻印だけ 7pt）
    private static let knownSmallText: [String: String] = [
        "Features/Pass/PassBacks.swift": "11pt semibold（眉ラベルか数字の札かは未確認）",
        "Features/Pass/PassCardPickView.swift": "「PRO」の札の 11pt（眉ラベルに当たるか未確認）",
        "Features/Pass/PassFaces.swift": "11pt semibold（眉ラベルか数字の札かは未確認）",
        "Features/Profile/StampBookView.swift": "スタンプの数字 8pt×倍率（飾りの数字か未確認）",
        "Features/Trunk/TrunkBoxView.swift": "7pt は硬貨の COIN の刻印（CLAUDE.md の例外）。9pt・6pt は紙のラベルの刷りの字（飾りか未確認）",
        "Features/Trunk/TrunkFaceView.swift": "9pt bold（紙のラベルの刷りの字か未確認）",
        "Features/Trunk/TrunkGachaView.swift": "7pt は硬貨の COIN の刻印（CLAUDE.md の例外）",
        "Features/Trunk/TrunkInsideView.swift": "11pt の数字（眉ラベルに当たるか未確認）",
    ]

    /// 本文は 12pt 以上（眉ラベルだけ 11・CLAUDE.md・板 02）。等幅の数字（`JPFont.mono(`）と
    /// `.font(.system(size: N…))`（太さを付けたものも）を全画面から探す。**絵（`Image(` の `.font`）は字ではないので除く**
    /// （近い方の `Image(` か `Text(` を、同じ行の手前か直前の6行から探して決める）。1〜3pt は目に見えない測り用の部品
    func testNoFixedTextBelowTwelveInAnyScreen() throws {
        let size = try NSRegularExpression(pattern: #"\.font\(\.system\(size: (\d+(?:\.\d+)?)|JPFont\.mono\((\d+(?:\.\d+)?)"#)
        func lastIndex(of needles: [String], in line: Substring, before limit: String.Index) -> Int? {
            needles.compactMap { needle in
                line[..<limit].range(of: needle, options: .backwards).map { line.distance(from: line.startIndex, to: $0.lowerBound) }
            }.max()
        }
        var offenders: [String] = []
        let all = try AppSources.swiftFiles()
        // 例外の一覧が古くならない: 載せたファイルが無い、または直書きの字がもう無いなら外す
        for (path, reason) in Self.knownSmallText {
            XCTAssertFalse(reason.isEmpty, path)
            let file = try XCTUnwrap(all.first { $0.path == path }, "\(path) が無い。例外から外す")
            XCTAssertTrue(file.text.contains(".font(.system(size:"), "\(path) に直書きの字が無い。例外から外す")
        }
        for file in all where Self.knownSmallText[file.path] == nil {
            let lines = AppSources.droppingCommentLines(file.text).components(separatedBy: "\n")
            for (i, line) in lines.enumerated() {
                let range = NSRange(line.startIndex..., in: line)
                for match in size.matches(in: line, range: range) {
                    let group = Range(match.range(at: 1), in: line) ?? Range(match.range(at: 2), in: line)
                    guard let r = group, let value = Double(line[r]), value >= 4, value < 12 else { continue }
                    // この `.font` が付く部品: 同じ行の手前、なければ直前の6行の近い方
                    var isIcon = false
                    for j in stride(from: i, through: max(0, i - 6), by: -1) {
                        let text = Substring(lines[j])
                        let limit = j == i ? line.index(line.startIndex, offsetBy: match.range.location) : text.endIndex
                        let image = lastIndex(of: ["Image("], in: text, before: limit)
                        let label = lastIndex(of: ["Text(", "Label(", "TextField("], in: text, before: limit)
                        if image != nil || label != nil { isIcon = (image ?? -1) > (label ?? -1); break }
                    }
                    if !isIcon { offenders.append("\(file.path):\(i + 1): \(value)pt") }
                }
            }
        }
        XCTAssertEqual(offenders, [], "12pt 未満の字を直に書いている（眉ラベルは `jpEyebrow` を使う。直せない既存は `knownSmallText` に理由つきで）")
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
