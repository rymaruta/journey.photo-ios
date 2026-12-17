import XCTest
@testable import JourneyPhoto

/// `print` は `#if DEBUG` の中か `DevLog.print` だけ（2026-12-10）。配る版で失敗の中身（通信の答え・ファイル名）を
/// 書き出さない。アプリのソースを全部読み、`#if DEBUG` の外に書いた `print(` が無いことを見る
final class NoReleasePrintTests: XCTestCase {

    /// まだ残している所（ファイル名）。2026-12-10 判断: `PushCenter.swift` は別の担当の枝（`claude/longtext-move`）が
    /// 触っているので、ぶつからないよう残した。その枝が入ったら `DevLog.print` に替えて、ここから消す
    static let allowed: Set<String> = ["PushCenter.swift"]

    func testNoPrintOutsideDebug() throws {
        var found: [String] = []
        for file in try AppSources.swiftFiles() where !Self.allowed.contains(file.name) {
            found += Self.releasePrints(in: file.text).map { "\(file.path):\($0)" }
        }
        XCTAssertEqual(found, [], "配る版でも出る print（DevLog.print にするか #if DEBUG に入れる）")
    }

    func testAllowedFilesStillHaveTheirPrint() throws {
        let files = try AppSources.swiftFiles().filter { Self.allowed.contains($0.name) }
        XCTAssertEqual(files.count, Self.allowed.count, "許した所が無くなった。ここから消す")
        for file in files {
            XCTAssertFalse(Self.releasePrints(in: file.text).isEmpty, "\(file.name) はもう直っている。ここから消す")
        }
    }

    /// `print(` の字が無い文は、何も見つけない（速い道の確かめ。`#if` の段が閉じていない文でも同じ）
    func testTextWithoutPrintFindsNothing() {
        XCTAssertEqual(Self.releasePrints(in: "let a = 1\n#if os(iOS)\nlet b = 2\n"), [])
        XCTAssertEqual(Self.releasePrints(in: ""), [])
    }

    /// 見張り自身の確かめ（DEBUG の中・`#else` の側・注記・`DevLog.print`・`Swift.print`・`DevLog` の宣言）
    func testDetector() {
        let text = """
        print("a")
        #if DEBUG
        print("b")
        #else
        print("c")
        #endif
        // print("d")
        DevLog.print("e")
        Swift.print("f")
        static func print(_ message: String) {}
        #if os(iOS)
        print("g")
        #endif
        """
        XCTAssertEqual(Self.releasePrints(in: text), [1, 5, 12])
    }

    /// `#if DEBUG` の外にある `print(` の行（1 から数える）
    static func releasePrints(in text: String) -> [Int] {
        // `print(` の字が1つも無いファイルは、1行ずつ見ない（2026-12-17 判断・札 #610）。アプリのソースは約 26 万行で、
        // 全部を Debug の組み立てで 1 行ずつ切って正規表現に掛けると 10 秒かかっていた（run 979 の job のログで 10.68 秒。
        // 行数は `Sources` の `wc -l`、`print(` を含むファイルの数は `grep -rl` で、どちらも 2026-12-17 の数）
        guard text.contains("print(") else { return [] }
        var stack: [Bool] = []   // その段が DEBUG の中か
        var lines: [Int] = []
        for (index, raw) in text.components(separatedBy: "\n").enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#if") {
                stack.append(line.contains("DEBUG") && !line.contains("!DEBUG"))
            } else if line.hasPrefix("#elseif") || line.hasPrefix("#else") {
                if let last = stack.popLast() { stack.append(!last && line.contains("DEBUG")) }
            } else if line.hasPrefix("#endif") {
                _ = stack.popLast()
            } else if !line.hasPrefix("//"), !line.contains("func print("), !stack.contains(true),
                      line.range(of: #"(?<![\w.])print\("#, options: .regularExpression) != nil {
                lines.append(index + 1)
            }
        }
        return lines
    }
}
