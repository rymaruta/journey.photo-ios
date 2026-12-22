import Foundation

/// 「見どころを聞く」で読む文の、画面と声を持たない決まり（2026-12-22・最高の案「見どころを、耳で聞く」）。
///
/// 観光スポットの本文（`SpotBody`）の見どころと説明を、1つずつ読む行に分け、記号や単位を声で読める形に直す。
/// 先に見どころ（画面に並んでいる文）、続けて説明。読む声は `SpotTalkVoice`、進みは `SpotTalkReader`
enum SpotTalk {

    /// 読む1行。`text` は画面に出す文（元の書き方のまま）、`spoken` は声に渡す文
    struct Line: Equatable, Sendable {
        let text: String
        let spoken: String
    }

    /// これより短い見どころは、文が2つでも1行のまま（「雪吊りの唐崎松。冬の間だけ見られる」）
    static let shortCount = 40
    /// 1行の長さの上限。長い文は「、」で分ける（帯に4行で収まる長さ）
    static let lineCount = 60
    /// 説明を読む長さの上限。全部で1分ほどにする。文の途中では切らない
    static let descriptionCount = 240

    /// 読める文があるか（描くたびに呼ぶので、字を見るだけ。分けるのは押したときの `lines`）
    static func hasLines(_ body: SpotBody?, language: String = Locale.preferredAppLanguage) -> Bool {
        guard let body else { return false }
        return body.highlights.contains { isReadable($0, language: language) }
            || body.description.map { isReadable($0, language: language) } == true
    }

    static func lines(_ body: SpotBody, language: String = Locale.preferredAppLanguage) -> [Line] {
        lines(highlights: body.highlights, description: body.description, language: language)
    }

    static func lines(highlights: [String], description: String?, language: String) -> [Line] {
        var texts: [String] = []
        for highlight in highlights where isReadable(highlight, language: language) {
            if highlight.count <= shortCount, !highlight.contains(noteMark) {
                texts.append(highlight)
            } else {
                texts += sentences(highlight).flatMap { split($0) }
            }
        }
        if let description, isReadable(description, language: language) {
            var used = 0
            for sentence in sentences(description) {
                guard used == 0 || used + sentence.count <= descriptionCount else { break }
                used += sentence.count
                texts += split(sentence)
            }
        }
        return texts.map { Line(text: $0, spoken: spoken($0, language: language)) }
    }

    /// 帯に出す進み（「見どころ 2 / 4」）
    static func progress(_ number: Int, of total: Int) -> String {
        L("見どころ \(number) / \(total)", "Highlight \(number) of \(total)")
    }

    // MARK: - 読めるか

    /// 声に渡して意味の通る文か。**英語の声では日本語の文を読まない**（本文はいま日本語だけ。英語の画面ではボタンを出さない）
    private static func isReadable(_ text: String, language: String) -> Bool {
        guard !text.hasPrefix(noteMark), text.unicodeScalars.contains(where: CharacterSet.alphanumerics.contains) else { return false }
        return language != "en" || AskSpeech.isEnglish(text)
    }

    /// 断り書きの印（「※最新の情報は公式サイトでご確認ください。」は声では読まない）
    private static let noteMark = "※"

    // MARK: - 文に分ける

    private static let openers: Set<Character> = ["「", "『", "（", "(", "【", "《", "〈", "“"]
    private static let closers: Set<Character> = ["」", "』", "）", ")", "】", "》", "〉", "”"]
    private static let enders: Set<Character> = ["。", "！", "？", "!", "?"]

    /// 句点と改行で分ける。かぎかっことかっこの中では分けない。断り書きの文は落とす
    static func sentences(_ text: String) -> [String] {
        var out: [String] = []
        var current = ""
        var depth = 0
        func flush() {
            let sentence = current.trimmingCharacters(in: .whitespacesAndNewlines)
            current = ""
            guard !sentence.hasPrefix(noteMark), sentence.unicodeScalars.contains(where: CharacterSet.alphanumerics.contains) else { return }
            out.append(sentence)
        }
        let chars = Array(text)
        for (i, c) in chars.enumerated() {
            if c.isNewline {
                depth = 0
                flush()
                continue
            }
            if String(c) == noteMark, depth == 0 { flush() }
            if openers.contains(c) { depth += 1 }
            if closers.contains(c) { depth = max(0, depth - 1) }
            current.append(c)
            let next = i + 1 < chars.count ? chars[i + 1] : nil
            guard depth == 0 else { continue }
            if enders.contains(c), next.map(enders.contains) != true { flush() }
            // 英語の終わりの点（小数と「St.」「Mt.」では分けない）
            if c == ".", next?.isWhitespace == true, current.dropLast().reversed().prefix(while: \.isLetter).count > 2 { flush() }
        }
        flush()
        return out
    }

    /// 長い文を「、」で分ける。短すぎる終わりは前につける。「、」の無い文はそのまま
    static func split(_ sentence: String) -> [String] {
        guard sentence.count > lineCount else { return [sentence] }
        var clauses: [String] = []
        var clause = ""
        var depth = 0
        for c in sentence {
            if openers.contains(c) { depth += 1 }
            if closers.contains(c) { depth = max(0, depth - 1) }
            clause.append(c)
            if c == "、" || c == ",", depth == 0 {
                clauses.append(clause)
                clause = ""
            }
        }
        if !clause.isEmpty { clauses.append(clause) }
        var out: [String] = []
        for clause in clauses {
            if let last = out.last, last.count + clause.count <= lineCount || clause.count < shortestTail {
                out[out.count - 1] = last + clause
            } else {
                out.append(clause)
            }
        }
        return out.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static let shortestTail = 10

    // MARK: - 声で読める形

    /// 記号と単位を言葉に直す（画面の字は変えない）
    static func spoken(_ text: String, language: String) -> String {
        let japanese = language != "en"
        var out = japanese ? readings(text) : text
        let rules = japanese ? japaneseRules : englishRules
        for (pattern, words) in rules {
            out = out.replacingOccurrences(of: pattern, with: words, options: .regularExpression)
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    private static let englishRules: [(String, String)] = [
        ("(?<=[0-9])\\s*[〜～~–]\\s*(?=[0-9])", " to "),
    ]

    /// 上から順にかける
    private static let japaneseRules: [(String, String)] = numberRules + unitRules + signRules

    private static let numberRules: [(String, String)] = [
        ("(?<=[0-9]),(?=[0-9]{3})", ""),
        ("(?<=[0-9])\\s*[–−]\\s*(?=[0-9])", "から"),
        ("(?<![0-9A-Za-z])[-−－](?=[0-9])", "マイナス"),
        ("(?<![0-9/])1/([0-9]+)(?![0-9/])", "$1分の1"),
        ("(?<![0-9:])([0-9]{1,2}):00(?![0-9:])", "$1時"),
        ("(?<![0-9:])([0-9]{1,2}):([0-9]{2})(?![0-9:])", "$1時$2分"),
    ]

    /// 数のあとの単位だけを直す（「km」という名前の一部は直さない）
    private static let unitRules: [(String, String)] = units.map { unit, word in
        ("(?<=[0-9])\\s*(?:\(unit))(?![A-Za-z0-9])", word)
    }

    private static let signRules: [(String, String)] = [
        // 「湯〜らんど」は伸ばす音、「40〜50メートル」は「から」
        ("[〜～~](?=[ぁ-ん])|(?<=[ぁ-ん])[〜～~]", "ー"),
        ("[〜～~]", "から"),
        ("\\s*[×✕]\\s*(?=[0-9])", "かける"),
        ("[＝=]", " "),
        ("[&＆]", "アンド"),
        // かっこと線は、間を置く
        ("[」』》〉】][「『《〈【]", "、"),
        ("[）)](?=[ぁ-ん])", ""),
        ("[（()）—―…→×✕]+", "、"),
        ("[「」『』《》〈〉【】“”\"*＊♡♥♪★☆※]", ""),
        ("、[、\\s]*", "、"),
        ("^、|、(?=[。！？]|$)", ""),
    ]

    /// 長いものを先に
    private static let units: [(String, String)] = [
        ("km²|km2|㎢", "平方キロメートル"), ("m²|m2|㎡", "平方メートル"), ("m³|m3|㎥", "立方メートル"),
        ("m/s", "メートル毎秒"), ("km/h", "キロメートル毎時"),
        ("km|㎞", "キロメートル"), ("cm|㎝", "センチメートル"), ("mm|㎜", "ミリメートル"), ("m|ｍ", "メートル"),
        ("ha", "ヘクタール"), ("kg", "キログラム"), ("℃|°C|°", "度"), ("%|％", "パーセント"),
    ]

    /// 「回顧の滝（みかえりのたき）」は、漢字とよみを2度読まずに、よみだけを読む。
    /// よみがどこからどこまでの漢字のものか決められないときは、かっこのよみを読まずに漢字のまま
    static func readings(_ text: String) -> String {
        var out = ""
        var rest = Substring(text)
        while let hit = rest.range(of: "[（(][ぁ-んー]+[）)]", options: .regularExpression) {
            out += rest[..<hit.lowerBound]
            out = replacingTail(of: out, with: String(rest[hit].dropFirst().dropLast()))
            rest = rest[hit.upperBound...]
        }
        return out + rest
    }

    private static func replacingTail(of text: String, with reading: String) -> String {
        func tail(after isBoundary: (Character) -> Bool) -> Substring {
            text[(text.lastIndex(where: isBoundary).map(text.index(after:)) ?? text.startIndex)...]
        }
        // 区切りからの全部（「回顧の滝」）、だめなら終わりの漢字の続き（「庭からは冨士山」の「冨士山」）
        let phrase = tail(after: { !($0.isLetter || $0.isNumber) })
        let word = tail(after: { !isKanji($0) })
        for candidate in [phrase, word] where candidate.contains(where: { isKanji($0) }) {
            // 漢字1字のよみは、長くても3字ほど
            guard reading.count >= candidate.count, reading.count <= candidate.count * 3 else { continue }
            return String(text.dropLast(candidate.count)) + reading
        }
        return text
    }

    private static func isKanji(_ c: Character) -> Bool {
        c == "々" || c.unicodeScalars.allSatisfy { SearchSentence.isKanji($0) }
    }
}
