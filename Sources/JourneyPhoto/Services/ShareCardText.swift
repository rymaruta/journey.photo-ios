import Foundation

/// SNS 共有カードの字の折り返し。語の途中では折らない。
///
/// 2026-11-04 owner「文章の変な改行はいやです」: 撮影地の字を 140 幅に詰めると、
/// UIKit の文字単位の折り返し（`.byCharWrapping`）では「（山中湖\n村）」のように語の途中で折れた。
/// UIKit の語の折り返しも和文では字の間で折るので使わず、折る所をここで決める:
/// - 折ってよいのは区切りの所だけ: 括弧の前（「山梨県」と「（山中湖村）」の間）、
///   読点・中黒・「,」・空白の後。括弧の中では折らない
/// - 区切りで折っても幅に収まらないときは、全体の字を 1 ずつ小さくする（撮影者名と同じ縮め方・同じ下限）
/// - 下限でも収まらなければ、収まらない行の末尾を「…」で切る（語の途中で次の行へ送らない）
/// 測る関数を外から渡すので、Linux でも折れる位置を数で試せる。
enum ShareCardText {
    struct Fitted: Equatable {
        let size: CGFloat
        let lines: [String]
        let truncated: Bool
    }

    private static let openers: Set<Character> = ["（", "(", "「", "［", "["]
    private static let closers: Set<Character> = ["）", ")", "」", "］", "]"]
    private static let breakAfter: Set<Character> = ["、", "・", "，"]
    // 「/」では折らない（「f/2.8」を「f/｜2.8」にしない）。「A / B」の「/」の後ろの空白は、空白の規則（下の isSpace）で
    // 「/ 」の1塊にまとまる

    /// 折ってよい所で区切った塊。塊をつなげると元の文になる
    static func segments(_ text: String) -> [String] {
        let characters = Array(text)
        var result: [String] = []
        var current = ""
        var depth = 0
        for (index, character) in characters.enumerated() {
            if openers.contains(character) {
                if depth == 0, !current.trimmingCharacters(in: .whitespaces).isEmpty {
                    result.append(current)
                    current = ""
                }
                depth += 1
            }
            current.append(character)
            if closers.contains(character) { depth = max(0, depth - 1) }
            guard depth == 0 else { continue }
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            let isSpace = character == " " || character == "　"
            let breaks = breakAfter.contains(character)
                || (character == "," && next != " ")
                || (isSpace && next != " " && next != "　")
            if breaks, next != nil {
                result.append(current)
                current = ""
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    /// 塊を前から詰めて行にする（行の頭と末尾の空白は落とす）
    static func pack(_ segments: [String], maxWidth: CGFloat, size: CGFloat,
                     measure: (String, CGFloat) -> CGFloat) -> [String] {
        packGroups(segments, maxWidth: maxWidth, size: size, measure: measure)
            .map { trimmed($0.joined()) }
    }

    /// 行ごとの塊の組
    private static func packGroups(_ segments: [String], maxWidth: CGFloat, size: CGFloat,
                                   measure: (String, CGFloat) -> CGFloat) -> [[String]] {
        var groups: [[String]] = []
        var current: [String] = []
        for segment in segments {
            let candidate = (current + [segment]).joined()
            if current.isEmpty || measure(trimmed(candidate), size) <= maxWidth {
                current.append(segment)
            } else {
                groups.append(current)
                current = [segment]
            }
        }
        if !trimmed(current.joined()).isEmpty { groups.append(current) }
        return groups
    }

    /// 幅と行数に収まる最大の大きさと、折った行。
    /// - Parameters:
    ///   - step: 縮める刻み（撮影者名・撮影地は 1）
    ///   - maxLines: その大きさで置ける行数
    static func fit(_ text: String, maxWidth: CGFloat, preferredSize: CGFloat,
                    minimumSize: CGFloat, step: CGFloat = 1,
                    maxLines: (CGFloat) -> Int,
                    measure: (String, CGFloat) -> CGFloat) -> Fitted {
        let parts = segments(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !parts.isEmpty else { return Fitted(size: preferredSize, lines: [], truncated: false) }
        var size = preferredSize
        while true {
            let lines = pack(parts, maxWidth: maxWidth, size: size, measure: measure)
            if lines.count <= max(1, maxLines(size)),
               lines.allSatisfy({ measure($0, size) <= maxWidth }) {
                return Fitted(size: size, lines: lines, truncated: false)
            }
            if size <= minimumSize { break }
            size = max(minimumSize, size - step)
        }
        // 下限でも収まらない: 置ける行数を超えた分は最後の行へ寄せ、はみ出す行は末尾を「…」で切る
        let limit = max(1, maxLines(size))
        var groups = packGroups(parts, maxWidth: maxWidth, size: size, measure: measure)
        if groups.count > limit {
            let rest = groups[(limit - 1)...].flatMap { $0 }
            groups = Array(groups[..<(limit - 1)]) + [rest]
        }
        let lines = groups.map {
            truncate(trimmed($0.joined()), maxWidth: maxWidth, size: size, measure: measure)
        }
        return Fitted(size: size, lines: lines, truncated: true)
    }

    /// 決まった行（撮影地の「県」「（市）」の2行）を、行の中では折らずに収める。
    /// 2026-11-04 owner: 全部の行が入る最大の大きさにそろえる（小さい方に合わせる）。
    /// 下限でも入らない行は末尾を「…」で切る。括弧で包んだ行は閉じ括弧を残す（「（サン＝ジェルマン＝アン…）」）
    static func fitLines(_ lines: [String], maxWidth: CGFloat, preferredSize: CGFloat,
                         minimumSize: CGFloat, step: CGFloat = 1,
                         measure: (String, CGFloat) -> CGFloat) -> Fitted {
        guard !lines.isEmpty else { return Fitted(size: preferredSize, lines: [], truncated: false) }
        var size = preferredSize
        while true {
            if lines.allSatisfy({ measure($0, size) <= maxWidth }) {
                return Fitted(size: size, lines: lines, truncated: false)
            }
            if size <= minimumSize { break }
            size = max(minimumSize, size - step)
        }
        let cut = lines.map { line -> String in
            guard measure(line, size) > maxWidth else { return line }
            for (open, close) in [("（", "）"), ("(", ")")]
            where line.hasPrefix(open) && line.hasSuffix(close) && line.count > 2 {
                var inner = Array(line.dropFirst().dropLast())
                while !inner.isEmpty {
                    inner.removeLast()
                    let candidate = open + trimmed(String(inner)) + "…" + close
                    if measure(candidate, size) <= maxWidth { return candidate }
                }
                return open + "…" + close
            }
            return truncate(line, maxWidth: maxWidth, size: size, measure: measure)
        }
        return Fitted(size: size, lines: cut, truncated: true)
    }

    /// 1行に入らない名前を `count` 行に折る（行の幅がいちばんそろう所。同じなら後ろの方）。入らなければ nil。
    /// 折るのは空白と字の種類の変わり目（ひらがなの前を除く）。`naturalOnly` でなければ語の途中でも折るが、
    /// 空白のある名前の英字の語は割らない
    static func fold(_ text: String, into count: Int, maxWidth: CGFloat, size: CGFloat, naturalOnly: Bool,
                     measure: (String, CGFloat) -> CGFloat) -> [String]? {
        guard count > 1, measure(text, size) <= maxWidth * CGFloat(count) else { return nil }
        let characters = Array(text)
        let hasSpace = characters.contains(where: \.isWhitespace)
        // 折ってよい所と、そこで折る損（語の途中は大きく損）
        let breaks: [(index: Int, cost: CGFloat)] = characters.indices.dropFirst().compactMap { index in
            let before = characters[index - 1], after = characters[index]
            if before.isWhitespace || after.isWhitespace { return (index, 0) }
            if script(before) != script(after), script(after) != .hiragana { return (index, 0) }
            if naturalOnly || (hasSpace && script(before) == .other && script(after) == .other) { return nil }
            return (index, 300)
        }
        var best: (lines: [String], cost: CGFloat)?
        func visit(_ start: Int, _ lines: [String], _ widths: [CGFloat], _ cost: CGFloat) {
            let isLast = lines.count == count - 1
            for (end, extra) in isLast ? [(characters.count, 0)] : breaks where end > start {
                let line = trimmed(String(characters[start..<end]))
                let width = measure(line, size)
                if width > maxWidth { break }
                if line.isEmpty { continue }
                let all = widths + [width]
                guard isLast else { visit(end, lines + [line], all, cost + extra); continue }
                let total = (all.max() ?? 0) - (all.min() ?? 0) + cost
                if total <= best?.cost ?? .infinity { best = (lines + [line], total) }
            }
        }
        visit(0, [], [], 0)
        return best?.lines
    }

    private enum Script { case katakana, kanji, hiragana, other }
    private static func script(_ character: Character) -> Script {
        switch character.unicodeScalars.first?.value ?? 0 {
        case 0x30A0...0x30FF: return .katakana
        case 0x4E00...0x9FFF, 0x3005: return .kanji
        case 0x3040...0x309F: return .hiragana
        default: return .other
        }
    }

    static func truncate(_ line: String, maxWidth: CGFloat, size: CGFloat,
                         measure: (String, CGFloat) -> CGFloat) -> String {
        guard measure(line, size) > maxWidth else { return line }
        var characters = Array(line)
        while !characters.isEmpty {
            characters.removeLast()
            let candidate = trimmed(String(characters)) + "…"
            if measure(candidate, size) <= maxWidth { return candidate }
        }
        return "…"
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces)
    }
}
