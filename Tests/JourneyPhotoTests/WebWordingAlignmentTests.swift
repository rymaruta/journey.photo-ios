import XCTest
@testable import JourneyPhoto

/// 画面の言葉を Web にそろえる（2026-12-02 owner「言葉を揃えるをしよう」。Web は journey.photo-web の 7b07327）。
///
/// - **「払う」を使わない。** ふだん使わない言い方なので「スワイプ」か「選ぶ」にする（Web の `/swipe` と同じ字）
/// - **日本語の表示に、英字だけの眉ラベルを出さない。** 中の言葉だけを日本語にし、英語の表示は英字のまま（`L("旅の一冊", "TRIP BOOK")`）。
///   字の大きさ・色・字間は板のまま（和文の字間は `Text(eyebrow:)` が詰める・2026-11-23 判断）
///
/// 画面は Linux で描けないので、言葉を返す所は値で、画面に直に書いた眉は書いてあるもので見る（`NoDiscardWordingTests` と同じ形）
final class WebWordingAlignmentTests: XCTestCase {

    private var sources: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/JourneyPhoto")
    }

    private func swiftFiles() -> [URL] {
        FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)!
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    }

    // MARK: - 払う → スワイプ

    /// 「払う」の字（「支払い」「払い戻し」は別の語なので数えない）
    static func saysHarau(_ text: String) -> Bool {
        text.replacingOccurrences(of: "支払", with: "").replacingOccurrences(of: "払い戻", with: "").contains("払")
    }

    func testScreenTextDoesNotSayHarau() throws {
        let literal = try NSRegularExpression(pattern: #"L\("((?:[^"\\]|\\.)*)""#)
        var bad: [String] = []
        for file in swiftFiles() {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (i, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                let ns = line as NSString
                for match in literal.matches(in: line, range: NSRange(location: 0, length: ns.length))
                where Self.saysHarau(ns.substring(with: match.range(at: 1))) {
                    bad.append("\(file.lastPathComponent):\(i + 1)")
                }
            }
        }
        XCTAssertEqual(bad, [], "画面の文に「払う」がある（「スワイプ」か「選ぶ」にする）")
    }

    /// 「新しくなったこと」の日本語も同じ（画面に出る）
    func testWhatsNewDoesNotSayHarau() throws {
        let data = try Data(contentsOf: sources.appendingPathComponent("Resources/WhatsNew.json"))
        var japanese: [String] = []
        func walk(_ value: Any) {
            if let dict = value as? [String: Any] {
                for (key, v) in dict {
                    if key == "ja", let s = v as? String { japanese.append(s) } else { walk(v) }
                }
            } else if let list = value as? [Any] {
                list.forEach(walk)
            }
        }
        walk(try JSONSerialization.jsonObject(with: data))
        XCTAssertGreaterThan(japanese.count, 50)
        XCTAssertEqual(japanese.filter(Self.saysHarau), [], "お知らせの文に「払う」がある")
        XCTAssertEqual(japanese.filter { $0.contains("・") || $0.contains("·") }, [], "お知らせの文が中黒で区切っている")
    }

    /// スワイプの入口と画面の字は Web と同じ
    func testSwipeWordsMatchTheWeb() {
        XCTAssertEqual(SpotSwipe.eyebrowLabel, "スワイプで探す")
        XCTAssertEqual(SpotSwipe.cardLine(started: false, wishCount: 0, signedIn: true), "右へスワイプで行きたい場所に", "「保存」は写真の保存とまぎれる（Web と同じ）")
        XCTAssertEqual(SpotSwipe.cardLine(started: false, wishCount: 0, signedIn: false), "ログインなしではじめる")
        XCTAssertEqual(SpotSwipe.cardLine(started: true, wishCount: 2, signedIn: true), "続きから選ぶ")
        XCTAssertEqual(SpotSwipe.cardLine(started: true, wishCount: 2, signedIn: false), "行きたい場所 2か所、続きから")
        for signedIn in [true, false] {
            for started in [true, false] {
                XCTAssertFalse(SpotSwipe.cardLine(started: started, wishCount: 1, signedIn: signedIn).contains("保存"),
                               "「保存」は写真の保存とまぎれる")
            }
        }
    }

    /// 設定の規約の行と頁の題は Web と同じ「利用規約とプライバシーポリシー」（2つで1つの物は「と」）
    func testLegalRowMatchesTheWeb() throws {
        for path in ["Features/Settings/SettingsView.swift", "Features/Settings/LegalLinksView.swift"] {
            let text = try String(contentsOf: sources.appendingPathComponent(path), encoding: .utf8)
            XCTAssertTrue(text.contains("L(\"利用規約とプライバシーポリシー\", \"Terms & Privacy\")"), path)
            XCTAssertFalse(text.contains("利用規約、プライバシーポリシー"), path)
        }
        XCTAssertTrue(SpotSwipe.pauseTitle(wants: 3).hasPrefix("選んだ3か所を"))
    }

    // MARK: - 眉ラベル

    /// 英字だけの字（大文字の語。差し込みと `\u{…}` は除いて見る）
    static func isLatinCapsOnly(_ text: String) -> Bool {
        var t = text.replacingOccurrences(of: #"\\\([^)]*\)"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\\u\{[0-9A-Fa-f]+\}"#, with: " ", options: .regularExpression)
        guard t.range(of: "[A-Z]{2,}", options: .regularExpression) != nil else { return false }
        return t.range(of: #"^[A-Z0-9 '’&×.:/\-–]+$"#, options: .regularExpression) != nil
    }

    /// 言葉を返す所は値で見る（日本語の表示のとき英字だけでない）
    @MainActor
    func testEyebrowHelpersAreJapanese() {
        // 表紙の眉「9.12 – 9.14の旅」と日の眉「1日目」は DevelopTripsTests・LibraryTripsTests が値で見る
        let eyebrows: [(String, String)] = [
            ("DevelopTrips.cardEyebrow", DevelopTrips.cardEyebrow),
            ("FirstPhotoInvite.eyebrow", FirstPhotoInvite.eyebrow),
            ("HomeSpotShelf.eyebrow", HomeSpotShelf.eyebrow("autumn")),
            ("HomeSpotShelf.eyebrow(?)", HomeSpotShelf.eyebrow("???")),
            ("SearchPlacesSection.eyebrow", SearchPlacesSection.eyebrow),
            ("SearchRecentSpotsSection.eyebrow", SearchRecentSpotsSection.eyebrow),
            ("SearchSightsSection.eyebrow", SearchSightsSection.eyebrow),
            ("SpotSwipe.eyebrowLabel", SpotSwipe.eyebrowLabel),
            ("TrunkText.customEyebrow", TrunkText.customEyebrow),
            ("TrunkWelcomeText.eyebrow", TrunkWelcomeText.eyebrow),
            ("CollectionScreen.tag", CollectionScreen.eyebrow(for: .tag("秋"))?.text ?? ""),
            ("CollectionScreen.location", CollectionScreen.eyebrow(for: .location("金沢"))?.text ?? ""),
            ("CollectionScreen.category", CollectionScreen.eyebrow(for: .category("landscape"))?.text ?? ""),
            ("CollectionScreen.camera", CollectionScreen.eyebrow(for: .camera("X100V"))?.text ?? ""),
        ]
        for (name, text) in eyebrows {
            XCTAssertTrue(LocationMatch.hasJapaneseScript(text), "\(name) が日本語の表示で英字だけ: \(text)")
        }
        for model in TrunkModel.allCases {
            XCTAssertFalse(TrunkText.eyebrow(model).contains("TRUNK"), "トランクの眉が英字のまま")
            XCTAssertFalse(TrunkText.eyebrow(model, theirs: true).contains("TRUNK"), "人のトランクの眉が英字のまま")
        }
        XCTAssertEqual(DevelopTrips.cardEyebrow, "おかえりなさい")
        // 探すの場所の段の眉は和文（2026-12-02 札 #797 で観光スポットの段を「場所から探す」に替えた）
        XCTAssertEqual(SearchPlacesSection.eyebrow, "場所")
        XCTAssertEqual(SearchRecentSpotsSection.eyebrow, "最近見た")
        XCTAssertEqual(SearchSightsSection.eyebrow, "季節")
        XCTAssertEqual(L("場所", "PLACES", language: "en"), "PLACES")
        XCTAssertEqual(HomeSpotShelf.eyebrow("autumn"), "いまの季節は秋", "Web の「いまの季節は〜」と同じ")
        // 英語の表示は英字のまま
        XCTAssertEqual(L("いまの季節", "THIS SEASON", language: "en"), "THIS SEASON")
    }

    /// 英字の刷りとして描く絵（共有の画像・券面・トランクの部品）。画面の眉ではないので数えない
    static let artworkFiles: Set<String> = [
        "SignatureShareCardStyles.swift", "SignatureShareCardNewStyles.swift", "MagazineCard.swift",
        "MagazineCardRenderer.swift", "KoyomiCard.swift", "KoyomiCardRenderer.swift", "TravelStory.swift",
        "TravelStoryRenderer.swift", "TrunkLabelDesign.swift", "TrunkPartCatalog.swift",
    ]

    /// 英字のまま出してよい眉（名前そのもの）
    static let allowedLatin: Set<String> = [
        "JOURNEY PHOTO",        // アプリの名前（規約の画面・雑誌の札）
        "JOURNEY PHOTO PRO",    // Pro の名前
        "AI",
        "PRO",
    ]

    /// `L(日本語, 英語)` の英語（2つ目の引数）を除いた本文。英語の表示の字は英字でよいので見ない
    static func withoutEnglishArguments(_ text: String) -> String {
        let s = Array(text)
        var out = ""
        var i = 0
        func isIdentChar(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" || c == "." }
        while i < s.count {
            // `L(` で始まる呼び出し（前が識別子の字なら別の名前の一部）
            if s[i] == "L", i + 1 < s.count, s[i + 1] == "(", i == 0 || !isIdentChar(s[i - 1]) {
                var j = i + 2
                var depth = 1
                var inString = false
                var comma: Int?
                while j < s.count, depth > 0 {
                    let c = s[j]
                    if inString {
                        if c == "\\", j + 1 < s.count {
                            if s[j + 1] == "(" {
                                // 差し込みの中は括弧を数える
                                var k = j + 2, d = 1
                                while k < s.count, d > 0 {
                                    if s[k] == "(" { d += 1 } else if s[k] == ")" { d -= 1 }
                                    k += 1
                                }
                                j = k
                                continue
                            }
                            j += 2
                            continue
                        }
                        if c == "\"" { inString = false }
                    } else {
                        if c == "\"" { inString = true }
                        else if c == "(" { depth += 1 }
                        else if c == ")" { depth -= 1 }
                        else if c == ",", depth == 1, comma == nil { comma = j }
                    }
                    j += 1
                }
                // j は閉じ括弧の次。英語の引数を落として残す
                let end = comma ?? (j - 1)
                out += String(s[i..<end]) + ")"
                i = j
                continue
            }
            out.append(s[i])
            i += 1
        }
        return out
    }

    func testEnglishArgumentsAreDropped() {
        let q = "\""
        let code = "Text(eyebrow: L(" + q + "旅の一冊" + q + ", " + q + "TRIP BOOK" + q + "))\n"
            + "card(eyebrow: L(SpotSwipe.eyebrowLabel, " + q + "WHERE TO NEXT" + q + "), x: " + q + "FOLLOWING" + q + ")"
        let stripped = Self.withoutEnglishArguments(code)
        XCTAssertFalse(stripped.contains("TRIP BOOK"))
        XCTAssertFalse(stripped.contains("WHERE TO NEXT"))
        XCTAssertTrue(stripped.contains("FOLLOWING"), "L の外の英字は残す（見張りが見る）")
        XCTAssertTrue(Self.isLatinCapsOnly("TRIP BOOK"))
        XCTAssertTrue(Self.isLatinCapsOnly("DAY \\(n)\\u{2002}9.12"))
        XCTAssertFalse(Self.isLatinCapsOnly("旅の一冊"))
        XCTAssertFalse(Self.isLatinCapsOnly("TRIP BOOK\\u{2002}自動でまとまった旅"))
        XCTAssertFalse(Self.isLatinCapsOnly("chevron.right"))
    }

    /// 画面に直に書いた眉（`Text(eyebrow:)`・`JPEyebrowLine`・眉の字の段・`eyebrow:` の引数）に、
    /// 英字だけの字が残っていない（日本語の表示で英字の眉が出ない）
    func testNoLatinOnlyEyebrowsInJapanese() throws {
        var bad: [String] = []
        for file in swiftFiles() where !Self.artworkFiles.contains(file.lastPathComponent) {
            let text = Self.withoutEnglishArguments(try String(contentsOf: file, encoding: .utf8))
            let lines = text.components(separatedBy: "\n")
            for (i, line) in lines.enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") || trimmed.hasPrefix("///") { continue }
                // 眉の段: 行に eyebrow の名がある、か、すぐ下の行で眉の字（`jpEyebrow`・`JPFont.eyebrow`）を当てている
                let next = lines[min(i + 1, lines.count - 1)...min(i + 2, lines.count - 1)].joined(separator: "\n")
                let isEyebrow = line.range(of: "eyebrow", options: .caseInsensitive) != nil
                    || next.contains(".jpEyebrow()") || next.contains("JPFont.eyebrow")
                guard isEyebrow else { continue }
                for literal in NoMiddleDotSweepTests.literals(line)
                where Self.isLatinCapsOnly(literal) && !Self.allowedLatin.contains(literal) {
                    bad.append("\(file.lastPathComponent):\(i + 1) \(literal)")
                }
            }
        }
        XCTAssertEqual(bad, [], "日本語の表示に英字だけの眉がある（L(\"日本語\", \"ENGLISH\") にする）")
    }

    // MARK: - そのほかの細かい所

    /// 国の並びの残りの数は「ほかN」のまま（2026-12-02 判断: 台湾や香港などの地域も数えるので「か国」は付けない）。
    /// 区切りは owner が 2026-10-24 に選んだ「/」のまま。Web も「/」にそろえる（2026-12-02）
    func testCountriesLineHasNoCountryUnit() {
        XCTAssertEqual(TravelRoute.countriesLine(["日本", "台湾", "フランス", "スペイン"]), "日本/台湾/フランス ほか1")
    }

    /// 観光スポットの頁の「ABOUT」の眉は「概要」（読み上げと同じ言い方。Web も「概要」）
    func testSpotAboutEyebrowIsGaiyou() {
        let about = SpotScreen.sectionEyebrow(.about)
        XCTAssertEqual(about.text, "概要")
        XCTAssertEqual(about.text, about.spoken, "見える眉と読み上げが同じ言い方")
        for section in SpotScreen.Section.allCases {
            XCTAssertTrue(LocationMatch.hasJapaneseScript(SpotScreen.sectionEyebrow(section).text), "\(section) の眉が英字のまま")
        }
    }

    /// 通報の本文は「理由や補足」（中黒で並べない）
    func testReportBodyHasNoMiddleDot() {
        let reply = ModerationService.ReportedComment(id: "r1", authorId: "u1", authorName: "aki", text: "こんにちは")
        for body in [ModerationService.storyReplyReportBody(reply, storyId: "s1"),
                     ModerationService.profileReportBody(userId: "u1", displayName: "aki")] {
            XCTAssertTrue(body.contains("理由や補足（任意）:"), body)
            XCTAssertFalse(body.contains("理由・補足"), body)
        }
    }

    /// 今日の一問の共有の文は、英語も日本語も中黒で区切らない（英語は「Journey Photo: Where is this?」）
    func testQuizShareTextHasNoMiddleDot() {
        let url = URL(string: "https://journey-photo.com/q")!
        for correct in [true, false] {
            let en = DailyQuiz.shareText(date: "2026-10-01", correct: correct, url: url, language: "en")
            XCTAssertTrue(en.hasPrefix("Journey Photo: Where is this? 10/1 "), en)
            let ja = DailyQuiz.shareText(date: "2026-10-01", correct: correct, url: url, language: "ja")
            XCTAssertTrue(ja.hasPrefix("Journey Photo 今日の一問 10/1 "), ja)
            for text in [en, ja] {
                XCTAssertFalse(text.contains("·") || text.contains("・"), text)
            }
        }
    }

    /// ホームの上の札の眉は、375pt で文字 xxxLarge でも1行に収まる字の数（見積もりは `HomeTopCard.seasonCardEyebrow` の注記）
    func testHomeCardEyebrowsFitAtLargestText() {
        for season in ["spring", "summer", "autumn", "winter", "???"] {
            for text in [HomeTopCard.seasonCardEyebrow(season), HomeTopCard.wishlistEyebrow(season)] {
                XCTAssertLessThanOrEqual(text.count, HomeTopCard.cardEyebrowMaxCharacters, "\(text) が札の幅を越える")
            }
        }
        for text in ["旅行プラン", "旅の途中", "旅の一冊", "1年前の今日", "今日の一問", FriendWish.eyebrowLabel,
                     SpotSwipe.eyebrowLabel, DevelopTrips.cardEyebrow, FirstPhotoInvite.eyebrow] {
            XCTAssertLessThanOrEqual(text.count, HomeTopCard.cardEyebrowMaxCharacters, "\(text) が札の幅を越える")
        }
    }
}
