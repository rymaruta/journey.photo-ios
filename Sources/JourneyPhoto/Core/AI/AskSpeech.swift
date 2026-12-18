import Foundation

/// 「AI に頼む」の答えの文を、人が話すような普通の文にそろえる（2026-12-17 判断）。
///
/// owner「AIの一般的な答えきらい、なんか書式的なのがきらい」「アプリの方も直して」。AI には書式を使わないよう頼んでいる
/// （`AskDevice.instructions`、サーバーの指示）が、守られないときのために、アプリの側でも文にそろえる。
/// 端末の AI の答えにもサーバーの答えにも、控えから戻した前の答えにも使う。何度かけても同じ結果になる。
///
/// - 見出し（「#」の行、太字だけの短い行、箇条の前の短い行、記号だけの区切りの行）と、太字の印（`**`）は外す
/// - 句点の無い行は句点を足して文にする
/// - 「- 」「・」の箇条は、印を外して句点で終わる文にし、前の段落の後ろにつなぐ
/// - 「1.」「①」の手順は、印を外して「まず、」「次に、」「最後に、」で始まる文にし、1つずつ段落にする
/// - 箇条へつなぐ「:」は句点にする
/// - いかにも AI らしい前置き（「いい質問ですね」）と締め（「参考になれば幸いです」）の短い文は、頭と終わりから外す
/// - 段落の切れ目は改行1つ（画面は段落ごとに間を空けて出す・`AskReply`）
enum AskSpeech {

    /// 文の終わりとみる字
    static let enders: Set<Character> = ["。", "！", "？", "!", "?", ".", "…", "」", "』", "）", ")"]
    /// 箇条の印（記号）
    static let bulletMarks: Set<Character> = ["-", "・", "•", "*", "●", "○", "◆", "■", "▪", "–", "—", "‐"]
    /// 丸の数字の印
    static let circledNumbers: Set<Character> = ["①", "②", "③", "④", "⑤", "⑥", "⑦", "⑧", "⑨", "⑩"]
    /// 手順の頭に付いていれば、つなぎの言葉を足さない
    static let stepStarters = ["まず", "次に", "最後に", "それから", "続いて", "そのあと", "その後", "最初に", "はじめに", "初めに",
                               "First", "Next", "Then", "Finally", "After that"]
    /// 見出しとみる短い行（句点の無い、この字数まで）
    static let headingMaxChars = 14
    /// 決まり文句として外す文の長さの上限（長い文は中身があるとみて残す）
    static let stockMaxChars = 34

    enum Mark { case bullet, step }

    static func plain(_ text: String) -> String {
        // 英語で聞かれた答え（サーバーは英語で答える）は、句点を「.」、箇条のつなぎを空白にする
        let english = isEnglish(text)
        let period = english ? "." : "。"
        let space = english ? " " : ""
        var paragraphs: [String] = []
        var steps: [String] = []
        // 太字だけの行（「**ポイント**」）は見出しとみる
        let lines: [(text: String, bold: Bool)] = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !isRule($0) }
            .map { raw in
                let bold = raw.count > 4 && raw.hasPrefix("**") && raw.hasSuffix("**")
                let text = raw.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
                return (text.trimmingCharacters(in: .whitespaces), bold)
            }
            .filter { !$0.text.isEmpty }

        func flushSteps() {
            guard !steps.isEmpty else { return }
            for (i, step) in steps.enumerated() {
                paragraphs.append(steps.count > 1 ? joined(step, index: i, count: steps.count, english: english) : step)
            }
            steps = []
        }

        for (i, raw) in lines.enumerated() {
            var line = raw.text
            var heading = false
            while line.hasPrefix("#") { line.removeFirst(); heading = true }
            if line.hasPrefix(">") { line = String(line.dropFirst()) }
            line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if heading, !endsSentence(line) { continue }
            let (mark, rest) = listMark(line)
            var s = rest
            if s.hasSuffix(":") || s.hasSuffix("：") { s = String(s.dropLast()) + period }
            switch mark {
            case .step?:
                if !endsSentence(s) { s += period }
                steps.append(s)
            case .bullet?:
                flushSteps()
                if !endsSentence(s) { s += period }
                if let last = paragraphs.popLast() { paragraphs.append(last + space + s) } else { paragraphs.append(s) }
            case nil:
                flushSteps()
                if !endsSentence(s) {
                    // 句点の無い短い行で、太字だけの行か、すぐ後に箇条が続く行は見出し（「ポイント」）。外す。
                    // それ以外の句点の無い行は中身なので、句点を足して残す
                    let nextIsList = i + 1 < lines.count && listMark(lines[i + 1].text).0 != nil
                    if s.count <= headingMaxChars, lines.count > 1, raw.bold || nextIsList { continue }
                    s += period
                }
                paragraphs.append(s)
            }
        }
        flushSteps()
        return dropStock(paragraphs, english: english).joined(separator: "\n")
    }

    /// 「1.」「2)」「①」の手順の印と、「- 」「・」の箇条の印
    static func listMark(_ line: String) -> (Mark?, String) {
        guard let first = line.first else { return (nil, line) }
        if circledNumbers.contains(first) {
            return (.step, String(line.dropFirst()).trimmingCharacters(in: .whitespaces))
        }
        if bulletMarks.contains(first) {
            let rest = line.dropFirst()
            // 「**名前**」や「--」の頭は印ではない。印のすぐ後に字が続く「-5度」も印ではない
            if first == "*" || first == "-", rest.first == first { return (nil, line) }
            if first == "*" || first == "-", let next = rest.first, !next.isWhitespace { return (nil, line) }
            return (.bullet, String(rest).trimmingCharacters(in: .whitespaces))
        }
        let digits = line.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, digits.count <= 2 else { return (nil, line) }
        let after = line.dropFirst(digits.count)
        // 「1、2月」「2つ」は手順ではない。印は「.」「)」と全角の「．」「）」だけ
        guard let mark = after.first, ".)．）".contains(mark) else { return (nil, line) }
        let rest = after.dropFirst()
        // 「1.5km」のような数は手順ではない
        if let next = rest.first, next.isNumber { return (nil, line) }
        return (.step, String(rest).trimmingCharacters(in: .whitespaces))
    }

    static func endsSentence(_ s: String) -> Bool {
        s.last.map { enders.contains($0) } ?? false
    }

    /// 罫線（「---」「***」「===」）
    static func isRule(_ line: String) -> Bool {
        line.count >= 3 && line.allSatisfy { "-*=_─━".contains($0) }
    }

    /// 手順の文の頭に、つなぎの言葉を足す（もう付いていれば足さない）
    static func joined(_ step: String, index: Int, count: Int, english: Bool = false) -> String {
        if stepStarters.contains(where: { step.hasPrefix($0) }) { return step }
        let position = index == 0 ? 0 : (index == count - 1 ? 2 : 1)
        guard english else { return ["まず", "次に", "最後に"][position] + "、" + step }
        // 「Open the app.」→「First, open the app.」（2字目も大文字の略語は変えない）
        let chars = Array(step)
        let rest = chars.count > 1 && chars[1].isLowercase ? chars[0].lowercased() + String(chars.dropFirst()) : step
        return ["First", "Next", "Finally"][position] + ", " + rest
    }

    /// 日本語の字（かな、漢字）が1つも無い文
    static func isEnglish(_ text: String) -> Bool {
        !text.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) }
    }

    // MARK: - 決まり文句

    static let openers: [NSRegularExpression] = [
        #"^(はい[、。]?)?(とても|すごく)?(いい|良い|よい|素敵な|すてきな|素晴らしい|すばらしい)(ご)?質問"#,
        #"^(ご)?質問(を)?(いただき)?ありがとう"#,
        #"^(以下|下記)(に|の|で)"#,
        #"^お答えします"#,
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    static let closers: [NSRegularExpression] = [
        #"参考にな(れ|り)"#,
        #"お役に立て"#,
        #"いかがでしょうか"#,
        #"お気軽に"#,
        #"何か(あれば|ありましたら|あったら)"#,
        #"(ほか|他)に(も)?.{0,12}(あれば|ありましたら|聞いて|どうぞ)"#,
        #"^(どうぞ)?(楽しい|素敵な|すてきな|よい|良い)(旅|ご旅行|旅行|撮影)(を|に|になりますように|になりますよう|を楽しんで)"#,
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    static func matches(_ sentence: String, _ patterns: [NSRegularExpression]) -> Bool {
        guard sentence.count <= stockMaxChars else { return false }
        let range = NSRange(sentence.startIndex..., in: sentence)
        return patterns.contains { $0.firstMatch(in: sentence, range: range) != nil }
    }

    /// 頭の前置きと終わりの締めの文を外す（中身の文が残るときだけ）
    static func dropStock(_ paragraphs: [String], english: Bool = false) -> [String] {
        var sentences = paragraphs.map { AskAnswerShape.splitSentences($0) }
        func count() -> Int { sentences.reduce(0) { $0 + $1.count } }
        while count() > 1, let first = sentences.first?.first, matches(first, openers) {
            sentences[0].removeFirst()
            if sentences[0].isEmpty { sentences.removeFirst() }
        }
        while count() > 1, let last = sentences.last?.last, matches(last, closers) {
            sentences[sentences.count - 1].removeLast()
            if sentences[sentences.count - 1].isEmpty { sentences.removeLast() }
        }
        return sentences.map { $0.joined(separator: english ? " " : "") }.filter { !$0.isEmpty }
    }
}
