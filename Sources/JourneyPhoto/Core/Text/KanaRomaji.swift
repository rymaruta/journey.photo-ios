import Foundation

/// 読み（ひらがな）とローマ字（札 #797・探すの案A「場所から探す」・2026-12-02）。
///
/// 探すの打っている途中の候補（`SearchSuggestions`）が、観光スポットと都道府県を**名前・読み・ローマ字**で当てるのに使う。
/// - 片仮名は平仮名にそろえる（「テレビ」と「てれび」を同じに見る）
/// - ローマ字はヘボン式（「し」shi・「ち」chi・「つ」tsu・「ふ」fu・「じ」ji）。小さい「っ」は次の子音を重ね、「ー」は読まない
/// - **長い音は短くそろえて比べる**（`fold`: ou → o、uu → u、oo → o）。「hokkaido」と「hokkaidou」、
///   「kyoto」と「kyouto」を同じに当てる。空白は落とす
///
/// 画面を持たない層に置いてあるので、Linux の `swift test` で確かめられる（`KanaRomajiTests`）
enum KanaRomaji {

    /// 片仮名を平仮名に（ほかの字はそのまま）。「ヴ」は平仮名の「ゔ」
    static func hiragana(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            // ァ(30A1)〜ヶ(30F6) を ぁ(3041)〜 へ。長音「ー」(30FC) はそのまま
            if (0x30A1...0x30F6).contains(scalar.value), let shifted = Unicode.Scalar(scalar.value - 0x60) {
                return shifted
            }
            return scalar
        }))
    }

    /// 比べる形: 全角半角・大小をそろえ（NFKC）、片仮名を平仮名にし、空白を落とす
    static func normalized(_ text: String) -> String {
        hiragana(text.precomposedStringWithCompatibilityMapping.lowercased())
            .filter { !$0.isWhitespace }
    }

    /// 平仮名の読みをローマ字に（片仮名も受ける）。読めない字は落とす
    static func romaji(_ kana: String) -> String {
        let chars = Array(hiragana(kana).filter { !$0.isWhitespace })
        var out = ""
        var i = 0
        while i < chars.count {
            if i + 1 < chars.count, let pair = digraphs[String(chars[i...i + 1])] {
                out += pair
                i += 2
                continue
            }
            let c = chars[i]
            if c == "っ" {
                // 次の音の頭の子音を重ねる（「ほっかいどう」→ hokkaidou）
                let next: String? = (i + 2 < chars.count ? digraphs[String(chars[i + 1...i + 2])] : nil)
                    ?? (i + 1 < chars.count ? singles[chars[i + 1]] : nil)
                if let head = next?.first, !"aiueo".contains(head) { out.append(head) }
                i += 1
                continue
            }
            if let one = singles[c] { out += one }
            i += 1
        }
        return out
    }

    /// 長い音を短くそろえ、空白を落とした比べる形（打った字と読みのローマ字の両方にかける）
    static func fold(_ romaji: String) -> String {
        var s = romaji.lowercased().filter { !$0.isWhitespace && $0 != "-" }
        for (long, short) in [("ou", "o"), ("uu", "u"), ("oo", "o")] {
            s = s.replacingOccurrences(of: long, with: short)
        }
        return s
    }

    /// ローマ字だけで打った語か（英字と空白だけ）
    static func isRomaji(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !t.isEmpty && t.unicodeScalars.allSatisfy { (97...122).contains($0.value) || $0 == " " || $0 == "-" }
    }

    private static let digraphs: [String: String] = [
        "きゃ": "kya", "きゅ": "kyu", "きょ": "kyo", "しゃ": "sha", "しゅ": "shu", "しょ": "sho",
        "ちゃ": "cha", "ちゅ": "chu", "ちょ": "cho", "にゃ": "nya", "にゅ": "nyu", "にょ": "nyo",
        "ひゃ": "hya", "ひゅ": "hyu", "ひょ": "hyo", "みゃ": "mya", "みゅ": "myu", "みょ": "myo",
        "りゃ": "rya", "りゅ": "ryu", "りょ": "ryo", "ぎゃ": "gya", "ぎゅ": "gyu", "ぎょ": "gyo",
        "じゃ": "ja", "じゅ": "ju", "じょ": "jo", "びゃ": "bya", "びゅ": "byu", "びょ": "byo",
        "ぴゃ": "pya", "ぴゅ": "pyu", "ぴょ": "pyo", "ぢゃ": "ja", "ぢゅ": "ju", "ぢょ": "jo",
    ]

    private static let singles: [Character: String] = [
        "あ": "a", "い": "i", "う": "u", "え": "e", "お": "o",
        "か": "ka", "き": "ki", "く": "ku", "け": "ke", "こ": "ko",
        "さ": "sa", "し": "shi", "す": "su", "せ": "se", "そ": "so",
        "た": "ta", "ち": "chi", "つ": "tsu", "て": "te", "と": "to",
        "な": "na", "に": "ni", "ぬ": "nu", "ね": "ne", "の": "no",
        "は": "ha", "ひ": "hi", "ふ": "fu", "へ": "he", "ほ": "ho",
        "ま": "ma", "み": "mi", "む": "mu", "め": "me", "も": "mo",
        "や": "ya", "ゆ": "yu", "よ": "yo",
        "ら": "ra", "り": "ri", "る": "ru", "れ": "re", "ろ": "ro",
        "わ": "wa", "を": "o", "ん": "n",
        "が": "ga", "ぎ": "gi", "ぐ": "gu", "げ": "ge", "ご": "go",
        "ざ": "za", "じ": "ji", "ず": "zu", "ぜ": "ze", "ぞ": "zo",
        "だ": "da", "ぢ": "ji", "づ": "zu", "で": "de", "ど": "do",
        "ば": "ba", "び": "bi", "ぶ": "bu", "べ": "be", "ぼ": "bo",
        "ぱ": "pa", "ぴ": "pi", "ぷ": "pu", "ぺ": "pe", "ぽ": "po",
        "ぁ": "a", "ぃ": "i", "ぅ": "u", "ぇ": "e", "ぉ": "o", "ゔ": "vu",
    ]
}
