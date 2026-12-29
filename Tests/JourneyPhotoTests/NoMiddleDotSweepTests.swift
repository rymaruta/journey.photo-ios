import XCTest
@testable import JourneyPhoto

/// 画面の文で「・」「·」を区切りに使わない（2026-11-12 owner・1.1.84 で既存の約 560 か所を一度に直した）。
///
/// 直し方:
/// - 文の中で並べるとき（「人・建物・木など」）は「、」。英語は「, 」
/// - 名前と時刻・件数・場所などの欠片の間（「わたしの車 · キャンピングカー」）は余白（en space・字の大きさの半分＝12〜16pt の字で 6〜8pt）
/// - 二つの名詞の名前（「国・地域」「空・海」）は「と」
///
/// コードの中の文字列（注記を除く）を全部読み、許した所のほかに中黒が残っていないことを見る。
/// 新しい文に中黒を書くとここで落ちる
final class NoMiddleDotSweepTests: XCTestCase {

    /// 区切りではない・画面に出ない中黒（ファイル名と、文字列の中身）
    static let allowed: Set<String> = [
        "ContactText.swift|・",                         // 電話番号を読むときに読み飛ばす字
        "PrefectureMapGeometry.swift|九州・沖縄",          // 地方の名前（索引・地図の鍵と同じ）
        "PrefectureMapGeometry.swift|・",                // 出すときに「、」へ替える字（`displayName`）
        "StorySpotLink.swift|旧・",                      // 撮影スポットの旧名を読むための目印
        "SunTimes.swift|ボスニア・ヘルツェゴビナ",          // 国の名前
        "WorldRegions.swift|ボスニア・ヘルツェゴビナ",      // 国の名前（台帳の表記と同じ綴りで地域を引く）
        "CountryTable.swift|ボスニア・ヘルツェゴビナ",      // 国の名前（台帳の表記と同じ綴りで国旗を引く）
        "ModerationService.swift|\\(passNoteMarker) 署名なし（写真の持ち主が書いたとは限らない・写真の通報ではない）",
        "OfficialSpotService.swift|[spots] 読めなかった・重複した索引の行を\\(list.dropped)件落としました",  // ログ
        "OfficialSpotService.swift|[spots] 読めなかった・重複した索引の行・区分を\\(parsed.dropped)件落としました",
        "OfficialSpotService.swift|[spots] 読めなかった・重複した区分の行を\\(list.dropped)件落としました",
        "ShareCardMap.swift|（）()、，,・ 　/",            // 利用者の書いた地名を切る字
        "PlaceCandidates.swift|、,，/／・",              // 利用者の打った撮影地を切る字（写真の候補をしぼる・2026-12-26）
        "PhotoPlaceNames.swift| 　、,・/()",             // AI の答えた地域を切る字（台帳と比べるだけ・2026-12-26）
        "PhotoPlaceNames.swift|・＝",                    // 台帳の地域の名前を語に切る字（「シティ・オブ・ロンドン」）
        "ShareCardText.swift|・",                       // 利用者の書いた題を折り返す字
        "MagazineCard.swift|・",                        // 利用者の書いた題を2行に分ける字
        "PhotoTrip.swift|,，、（(・･/／",                 // 利用者の書いた撮影地を切る字（観光スポットの名前と比べる）
        "TripPlanFixture.swift|金沢・福井の旅",            // 見本の利用者の題（利用者の書いた文の見本）
        "PostSuggest.swift|・",                         // 端末の AI の答えから中黒を「、」に直す字（#622）
        "PostSuggest.swift|·",                         // 同上
        "TripShareService.swift|金沢・福井の旅",
        "AskAnswer.swift|-・•*●○◆■▪︎–—",              // AI の答えの箇条の頭の印を読む字（札 #663・区切りではない）
        "AskSpeech.swift|・",                           // AI の答えの箇条の頭の印を外して文にする字（札 #970・区切りではない）
        "SpotVisit.swift|・、,",                         // 台帳の見頃の対象（「チューリップ・桜」）を切り分ける字（区切りではない）
    ]

    func testNoMiddleDotSeparatorsInScreenText() throws {
        var found: [String] = []
        // ソースは1回だけ読んで、ほかの見張りと使い回す（`AppSources`・札 #811）
        let files = try AppSources.swiftFiles()
        XCTAssertGreaterThan(files.count, 100)
        for file in files {
            let text = file.text
            // 中黒の無いファイルは、どの文字列にも中黒が無い（文字列を拾う前に飛ばす・札 #610）
            guard text.contains("・") || text.contains("·") else { continue }
            for literal in Self.literals(text) where literal.contains("・") || literal.contains("·") {
                let key = "\(file.name)|\(literal)"
                if !Self.allowed.contains(key) { found.append(key) }
            }
        }
        XCTAssertEqual(found, [], "画面の文に中黒の区切りがある（「、」か余白か「と」で分ける）")
    }

    /// 見張りそのもの: 注記は読まず、文字列だけを拾う
    func testLiteralReaderSkipsComments() {
        let q = Self.quote
        let code = "// 区切り · 注記\n"
            + "let a = L(" + q + "名前 · 時刻" + q + ", " + q + "x" + q + ") " + "/" + "* 中黒・注記 *" + "/" + "\n"
        let bs = String(Unicode.Scalar(0x5C))
        let inner = bs + "(f(" + q + "・" + q + ")) と"
        let code2 = code + "let b = " + q + inner + q + "\n"
        XCTAssertEqual(Self.literals(code2), ["名前 · 時刻", "x", inner])
        // 生の文字列（`#"…"#`）と複数行の文字列（3つの引用符）も拾う（2026-12-02・札 #811 の見直し。
        // 頭の字で先に飛ばす速い道が `#` と引用符を飛ばさないこと）
        // 生の文字列の中の引用符は、終わりの印（引用符と #）まで続く
        let rawInner = "生 " + q + "引用" + q + " · 字"
        let raw = "let c = #" + q + rawInner + q + "#\n"
        let triple = "let d = " + q + q + q + "\n複数 · 行\n" + q + q + q + "\n"
        XCTAssertEqual(Self.literals(raw + triple), [rawInner, "\n複数 · 行\n"])
        XCTAssertEqual(Self.literals(code2 + raw + triple), ["名前 · 時刻", "x", inner, rawInner, "\n複数 · 行\n"])
    }

    /// Swift の文字列リテラルの中身（注記を飛ばす・補間の中の文字列は外側の中身に含める）
    /// 引用符（構文の検査 `check-swift-syntax.js` が引用符の字の書き方で迷うので、字の番号で持つ）
    static let quote = String(Unicode.Scalar(0x22))
    private static let quoteScalar = Unicode.Scalar(0x22)
    private static let backslash = Unicode.Scalar(0x5C)
    private static let open = Unicode.Scalar(0x28)
    private static let close = Unicode.Scalar(0x29)
    private static let newline = Unicode.Scalar(0x0A)
    private static let slash = Unicode.Scalar(0x2F)
    private static let hash = Unicode.Scalar(0x23)

    static func literals(_ text: String) -> [String] {
        let s = Array(text.unicodeScalars)
        let q = quote
        // **探す並びは先に字の配列にしておく**（札 #610・2026-11-28 判断）。前は1字進むたびに `starts` が、並びと本文の
        // 両方を配列に作り直していた。全部のソースを読む2件（この組の見張りと `PlaceTermWordingTests`）が、
        // Mac の単体テストで 10〜15秒ずつかかっていた（run 1866・1873・1875・1878）。拾う文字列は前と同じ
        let lineComment = Array("//".unicodeScalars), blockOpen = Array(("/" + "*").unicodeScalars)
        let blockClose = Array(("*" + "/").unicodeScalars), triple = Array((q + q + q).unicodeScalars)
        let rawOpen = Array(("#" + q).unicodeScalars), rawClose = Array((q + "#").unicodeScalars)
        var out: [String] = []
        var i = 0
        func starts(_ p: [Unicode.Scalar], _ at: Int) -> Bool {
            guard at + p.count <= s.count else { return false }
            for k in 0..<p.count where s[at + k] != p[k] { return false }
            return true
        }
        func str(_ a: Int, _ b: Int) -> String {
            var v = String.UnicodeScalarView()
            v.append(contentsOf: s[a..<max(a, b)])
            return String(v)
        }
        let slash = Self.slash, hash = Self.hash
        while i < s.count {
            // **注記・文字列の始まりになりうる字（`/` `"` `#`）でなければ、すぐ次へ**（札 #811・2026-12-02 判断）。
            // 下の4つの `starts` は、どれもこの3字のどれかで始まる並びなので、拾う文字列は前と同じ。
            // 本文の大半の字で、4回の比べを1回にする（Mac の単体テストで、この組の見張りが 6.5 秒・run 2120）
            let c = s[i]
            if c != slash, c != quoteScalar, c != hash {
                i += 1
                continue
            }
            if starts(lineComment, i) {
                while i < s.count, s[i] != newline { i += 1 }
                continue
            }
            if starts(blockOpen, i) {
                i += 2
                while i < s.count, !starts(blockClose, i) { i += 1 }
                i += 2
                continue
            }
            if starts(triple, i) {
                var j = i + 3
                while j < s.count, !starts(triple, j) { j += 1 }
                out.append(str(i + 3, j))
                i = j + 3
                continue
            }
            if starts(rawOpen, i) {
                var j = i + 2
                while j < s.count, !starts(rawClose, j) { j += 1 }
                out.append(str(i + 2, j))
                i = j + 2
                continue
            }
            if s[i] == quoteScalar {
                var j = i + 1
                while j < s.count, s[j] != quoteScalar, s[j] != newline {
                    if s[j] == backslash {
                        if j + 1 < s.count, s[j + 1] == open {
                            var k = j + 2
                            var depth = 1
                            while k < s.count, depth > 0 {
                                if s[k] == open { depth += 1 } else if s[k] == close { depth -= 1 } else if s[k] == quoteScalar {
                                    k += 1
                                    while k < s.count, s[k] != quoteScalar {
                                        if s[k] == backslash { k += 1 }
                                        k += 1
                                    }
                                }
                                k += 1
                            }
                            j = k
                            continue
                        }
                        j += 2
                        continue
                    }
                    j += 1
                }
                out.append(str(i + 1, j))
                i = j + 1
                continue
            }
            i += 1
        }
        return out
    }
}
