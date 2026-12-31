import XCTest
@testable import JourneyPhoto

/// シートの「閉じる」は左上のシートの「閉じる」（`SheetCloseButton`）にそろえる（2026-11-13 owner 承認・#187）。
///
/// 前は画面ごとにばらばらだった: 右上のガラスの「閉じる」（行きたい場所を探す・元の写真を選ぶ・ストーリーに ほか）・
/// 左上の ×（名前の横）・右上の ×（意見を送る・通報・投稿する・構図）・真鍮や白の字だけの「閉じる」
/// （行った県の札・硬貨のお礼・トランクの札）。右上は「保存」「投稿する」など**決める操作だけ**にする。
/// 画面は Linux で描けないので、書いてあるもので固定する（`NoDiscardWordingTests` と同じ作り）
final class SheetClosePlacementTests: XCTestCase {

    /// アプリのソースのうち、`words` のどれかを書いてあるもの（道と中身）。
    /// 下の見張りは、置き場や行の中身（ファイルの一部）に `words` があるかを見るので、ファイルに1つも無ければ当たらない。
    /// 括弧をたどる前に外す（札 #811・2026-12-02 判断。前は3つの見張りが全部のファイルを読み直して、全部の置き場をたどっていた）。
    /// ソースは `AppSources` が1回だけ読んだもの
    /// `atLeast`: 語を書いてあるファイルの数の下限（探し方が壊れて 0 件のまま通らないように・2026-12-02 札 #811 の見直し）
    private func sources(mentioning words: [String], atLeast: Int = 0,
                         file: StaticString = #filePath, line: UInt = #line) throws -> [(name: String, text: String)] {
        let all = try AppSources.swiftFiles()
        XCTAssertGreaterThan(all.count, 500, "アプリのソースを読めていない", file: file, line: line)
        let found = all.filter { source in words.contains { source.text.contains($0) } }
        XCTAssertGreaterThanOrEqual(found.count, atLeast, "見るファイルが少なすぎる（探し方が古い）: \(words)", file: file, line: line)
        return found.map { ($0.path, $0.text) }
    }

    /// `text` の中で `parts` がこの順に出ること
    private func assertInOrder(_ parts: [String], in text: String, _ what: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        var from = text.startIndex
        for part in parts {
            guard let found = text.range(of: part, range: from..<text.endIndex) else {
                return XCTFail("\(what): 「\(part)」が順に出てこない（\(parts)）", file: file, line: line)
            }
            from = found.upperBound
        }
    }

    /// `index` の後の最初の `{` から、対応する `}` までの中身（置き場の中身）
    private static func braceBody(_ text: String, after index: String.Index) -> String {
        guard let open = text[index...].firstIndex(of: "{") else { return "" }
        var depth = 0
        var i = open
        while i < text.endIndex {
            if text[i] == "{" { depth += 1 }
            if text[i] == "}" {
                depth -= 1
                if depth == 0 { return String(text[text.index(after: open)..<i]) }
            }
            i = text.index(after: i)
        }
        return String(text[open...])
    }

    // MARK: - 右上（決める操作の場所）に閉じるを置かない

    /// 右上の置き場（`topBarTrailing`・`confirmationAction`・`primaryAction`・`navigationBarTrailing`）の
    /// 中身に、閉じる系（`SheetCloseButton`・「閉じる」の字・× の印の閉じる）が無いこと
    func testNoCloseInTrailingToolbarSlots() throws {
        let slot = #"ToolbarItem(Group)?\(placement: \.(topBarTrailing|confirmationAction|primaryAction|navigationBarTrailing)\)"#
        let closeLike = ["SheetCloseButton", "Labels.Common.close", "L(\"閉じる\"", "VisitedMapText.close",
                         "TrunkTagText.close", "systemName: \"xmark\""]
        var bad: [String] = []
        for (name, text) in try sources(mentioning: closeLike, atLeast: 30) {
            var search = text.startIndex..<text.endIndex
            while let found = text.range(of: slot, options: .regularExpression, range: search) {
                let body = Self.braceBody(text, after: found.upperBound)
                if closeLike.contains(where: { body.contains($0) }) {
                    let line = text[..<found.lowerBound].components(separatedBy: "\n").count
                    bad.append("\(name):\(line)")
                }
                search = found.upperBound..<text.endIndex
            }
        }
        XCTAssertEqual(bad, [], "右上（決める操作の場所）に「閉じる」がある。閉じるは左上の `SheetCloseButton`（cancellationAction）へ")
    }

    /// 上のバーの無いシートの**見出しの行（中身の `HStack`）の右端**にも「閉じる」を置かない
    /// （2026-11-13 確かめ役の指摘・#187。上のバーだけ見ていて、とおまわり号の図鑑・家具の寄りの右端の真鍮の字が漏れた）。
    /// `HStack` の直下の最後の `Spacer(` より後ろ（＝右端へ押した所）に、字の「閉じる」があれば落とす。
    /// × の印は見ない——案内を消す ×・返信をやめる ×・画面いっぱいの写真の × など、シートを閉じる以外にも使う
    func testNoCloseAtTrailingEndOfContentHeaderRows() throws {
        let closeWords = ["SheetCloseButton", "Text(L(\"閉じる\"", "Text(Labels.Common.close)", "Button(L(\"閉じる\"",
                          "Button(Labels.Common.close", "Text(VisitedMapText.close)", "Text(TrunkTagText.close)"]
        var bad: [String] = []
        for (name, text) in try sources(mentioning: closeWords, atLeast: 30) {
            var search = text.startIndex..<text.endIndex
            while let found = text.range(of: #"\bHStack\b"#, options: .regularExpression, range: search) {
                search = found.upperBound..<text.endIndex
                let body = Self.braceBody(text, after: found.upperBound)
                // 直下（入れ子の `{}` の外）の最後の Spacer(
                var depth = 0
                var lastSpacer: String.Index?
                var i = body.startIndex
                while i < body.endIndex {
                    switch body[i] {
                    case "{": depth += 1
                    case "}": depth -= 1
                    default:
                        if depth == 0, body[i...].hasPrefix("Spacer(") { lastSpacer = i }
                    }
                    i = body.index(after: i)
                }
                guard let lastSpacer else { continue }
                let trailing = body[lastSpacer...]
                if closeWords.contains(where: { trailing.contains($0) }) {
                    bad.append("\(name):\(text[..<found.lowerBound].components(separatedBy: "\n").count)")
                }
            }
        }
        XCTAssertEqual(bad, [], "見出しの行の右端に「閉じる」がある。閉じるは行の左端の `SheetCloseButton(onContent: true)` へ")
    }

    /// 見出しの行（`HStack`）の「閉じる」を字だけで手描きしない（2026-11-13 確かめ役の指摘・#187。接写の一覧は左端だったが
    /// 真鍮の字だけで、ほかのシートの「閉じる」（ガラス・当たり 44pt）と形が違った）。見出しの行の閉じるは部品だけ。
    /// 札の下の縁取りのボタン（行った県の祝いの「閉じる」など）は見出しの行ではないので見ない
    func testNoHandDrawnCloseInHeaderRows() throws {
        let handDrawn = ["Text(L(\"閉じる\"", "Text(Labels.Common.close)", "Text(VisitedMapText.close)", "Text(TrunkTagText.close)"]
        var bad: [String] = []
        for (name, text) in try sources(mentioning: handDrawn) where name != "Features/Common/SheetCloseButton.swift" {
            var search = text.startIndex..<text.endIndex
            while let found = text.range(of: #"\bHStack\b"#, options: .regularExpression, range: search) {
                search = found.upperBound..<text.endIndex
                let body = Self.braceBody(text, after: found.upperBound)
                if let word = handDrawn.first(where: { body.contains($0) }) {
                    bad.append("\(name):\(text[..<found.lowerBound].components(separatedBy: "\n").count) \(word)")
                }
            }
        }
        XCTAssertEqual(bad, [], "見出しの行に字だけの「閉じる」がある。`SheetCloseButton(onContent: true)` を使う")
    }

    // MARK: - 洗い出した所が左上の SheetCloseButton になっていること

    /// 上のバーに置く所（`cancellationAction` の `SheetCloseButton`）
    func testToolbarSheetsUseLeadingSheetClose() throws {
        let files = [
            "Features/Messages/DMTripViews.swift",          // 旅行プランの下書き・旅行プランに入れる
            "Features/Trips/TripDayMapView.swift",          // n 日目の地図
            "Features/Trips/TripCreateView.swift",          // 旅行プランを作る
            "Features/Trips/SpotSwipeView.swift",           // 行きたい場所を探す
            "Features/Upload/InspiredPickerView.swift",     // 元の写真を選ぶ
            "Features/Common/TravelStorySheet.swift",       // ストーリーに
            "Features/Stories/SongStartSheet.swift",        // 曲の流し始め（前は字の「キャンセル」・2026-12-27）
            "Features/Common/SignatureShareCardSheet.swift",// SNSに共有
            "Features/Profile/NameSideBadgeView.swift",     // 名前の横（前は左上の ×）
            "Features/Trips/LibraryTripFlowView.swift",     // 写真の旅（前は左上の ×）
        ]
        for path in files {
            let text = try AppSources.text("Sources/JourneyPhoto/" + path)
            XCTAssertNotNil(text.range(of: #"ToolbarItem\(placement: \.cancellationAction\) \{\s*SheetCloseButton\(\)"#,
                                       options: .regularExpression),
                            "\(path): 左上（cancellationAction）の `SheetCloseButton` が無い")
            XCTAssertFalse(text.contains(".accessibilityLabel(Labels.Common.close)"),
                           "\(path): × の印の閉じるが残っている")
        }
    }

    // MARK: - 下の高さのシートは、バーではなく中身の見出しの行（札 #779・2026-12-06）

    /// 下の高さ（`.medium`・`.fraction`）に開くシートは、縮んで描かれる（0.9636 倍・札 #768）。バーの「閉じる」は高さを
    /// iOS が決めるので 34.7pt に縮んだ（Mac run 1967）。共通の見出しの行（`jpSheetHeader`）のガラスの「閉じる」にする。
    /// 洗い出した7つと、近くの写真（高いシートでもバーの「閉じる」が 36pt だった・PR #845 の Mac）。スタンプの詳しい札（道の駅の枝と合わせたあとに移した）
    func testMediumSheetsUseContentHeaderClose() throws {
        let cases: [(path: String, uses: Int)] = [
            ("Features/Gallery/FriendWishViews.swift", 1),        // 友達の話しかけ
            ("Features/Profile/HighlightEditorView.swift", 1),    // ハイライトの表紙
            ("Features/Search/AskScreen.swift", 1),               // AI に頼むの前の会話
            ("Features/Trips/AI/TripAICard.swift", 1),            // AI の入れ替え
            ("Features/Trips/TripLegViews.swift", 2),             // 旅の移動（狭い・広いの2つの姿）
            ("Features/Trips/TripAddSheet.swift", 1),             // 旅行プランに入れる
            ("Features/Stories/StoryRepliesSheet.swift", 1),      // ストーリーの返信
            ("Features/Stories/StickerTray.swift", 1),            // ストーリーのスタンプ（前は題も閉じるも無かった・2026-12-27）
            ("Features/Map/NearbyPhotosSheet.swift", 1),          // 近くの写真（高いシートでもバーの「閉じる」は 36pt だった・PR #845）
            ("Features/Map/PinPhotosSheet.swift", 1),             // 写真のピンの一覧（近くの写真と同じ見出しの行・札 #1099）
            ("Features/Profile/StampBookScreen.swift", 1),        // スタンプの詳しい札（道の駅の枝と合わせたあと）
        ]
        for (path, uses) in cases {
            let text = try AppSources.text("Sources/JourneyPhoto/" + path)
            XCTAssertEqual(text.components(separatedBy: ".jpSheetHeader(").count - 1, uses,
                           "\(path): 下の高さのシートが共通の見出しの行（`jpSheetHeader`）を使っていない")
            // 旅行プランに入れるの、ログインしていないときのログインの画面だけはバーの「閉じる」のまま（下の試験）
            let allowed = path == "Features/Trips/TripAddSheet.swift" ? 1 : 0
            let pattern = try NSRegularExpression(pattern: #"ToolbarItem\(placement: \.(cancellationAction|topBarLeading)\) \{\s*SheetCloseButton\(\)"#)
            XCTAssertEqual(pattern.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)), allowed,
                           "\(path): 下の高さのシートの「閉じる」が上のバーに残っている（縮んで 44pt を割る）")
        }
    }

    /// 旅行プランに入れる: ログインしていないときのログインの画面には見出しの行を付けない（2026-12-06 確かめ役の指摘）。
    /// ログインの画面は確認コードの段でバーを隠して「戻る」の丸だけにするので、見出しの行の「閉じる」と丸が2つ並ぶ
    func testTripAddSignInKeepsTheBarClose() throws {
        let text = try AppSources.text("Sources/JourneyPhoto/Features/Trips/TripAddSheet.swift")
        assertInOrder(["if auth.userId == nil {", "SignInView(", "ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }",
                       "} else {", "content", ".jpSheetHeader(closeIdentifier: \"tripAdd.close\""], in: text, "旅行プランに入れる")
    }

    /// 題の文字と右端の操作は部品に渡す（見出しの字の形を画面の側で書き写さない・2026-12-06 確かめ役の指摘）。
    /// 部品の頭の注記にも、下の高さのシートは `jpSheetHeader` と書いておく
    func testSheetHeaderTitleIsNotCopied() throws {
        let ask = try AppSources.text("Sources/JourneyPhoto/Features/Search/AskScreen.swift")
        XCTAssertTrue(ask.contains(".jpSheetHeader(AskEntry.conversationsTitle, closeIdentifier: \"ask.conversations.close\") {"))
        let part = try AppSources.text("Sources/JourneyPhoto/Features/Common/SheetCloseButton.swift")
        XCTAssertEqual(part.components(separatedBy: ".font(JPFont.cardTitle)").count - 1, 1, "見出しの字の形が部品の中で写されている")
        guard let head = part.range(of: "struct SheetCloseButton: View") else { return XCTFail("部品が無い") }
        XCTAssertTrue(part[..<head.lowerBound].contains("`jpSheetHeader`"), "部品の頭の注記に、下の高さのシートの置き方が無い")
    }

    /// 共通の見出しの行: 左端がガラスの「閉じる」（`onContent: true`・当たりが角へ 60pt）、題、Spacer、右端の操作の順。
    /// 上のバーは隠す（バーの「閉じる」と二重にしない）
    func testSheetHeaderBarShape() throws {
        let text = try AppSources.text("Sources/JourneyPhoto/Features/Common/SheetCloseButton.swift")
        guard let start = text.range(of: "struct SheetHeaderBar") else { return XCTFail("共通の見出しの行が無い") }
        let bar = String(text[start.upperBound...])
        assertInOrder(["SheetCloseButton(onContent: true, action: closeAction)", "title", "Spacer(minLength: 0)", "trailing"],
                      in: bar, "見出しの行")
        assertInOrder([".toolbar(.hidden, for: .navigationBar)", ".safeAreaInset(edge: .top, spacing: 0)"], in: bar, "見出しの行の置き方")
        // ガラスの「閉じる」は縮んでも 44pt を保つ（当たり 60pt 四方 × 0.9636 = 57.8）
        XCTAssertTrue(JPSheetTap.holdsMinimum(CornerTapArea.side))
        XCTAssertFalse(JPSheetTap.holdsMinimum(36), "前提: バーの項目の高さ（36pt）は縮むと 44pt を割る")
    }

    /// 上のバーが無いシート: 見出しの行の**左端**に `SheetCloseButton(onContent: true)`（題や Spacer より前）
    func testContentHeaderSheetsPutCloseFirst() throws {
        let cases: [(path: String, order: [String])] = [
            ("Features/Settings/FeedbackSheet.swift",        // 意見を送る（前は右上の ×）
             // 書いた文があれば閉じる前に確かめる（2026-12-21 細かい直し 5・`action` に確かめを渡す）
             ["SheetCloseButton(onContent: true, action:", ".disabled(isSending)", "L(\"意見を送る\"", "Spacer(minLength: 0)"]),
            ("Features/Social/ReportSheet.swift",            // 通報（前は右上の ×）
             // 見出しの言葉は何を通報するかで分ける（`title`・2026-12-07 札 #782 で人と返信を足した）
             ["SheetCloseButton(onContent: true, action:", ".disabled(isWorking)", "Text(title)", "Spacer(minLength: 0)"]),
            ("Features/Spots/CompositionPicker.swift",       // 構図（前は右の × の丸）
             ["SheetCloseButton(onContent: true)", "\"composition.close\"", "L(\"構図\"", "Spacer(minLength: 0)"]),
            ("Features/Profile/VisitedPrefectureCard.swift", // 行った県の札（前は右の真鍮の字）
             // 回数のボタンは見出しのすぐ下・スタンプより上、「＋1回」は真鍮の主ボタン（札 #1055 の行13）
             ["header\n                        counter\n", "stampsBlock\n",
              "SheetCloseButton(onContent: true, action: onClose)", "\"visitedMap.card.close\"",
              "Text(prefecture)", "Spacer(minLength: 0)", ".jpOutlineButton(.confirm, tone: .accent, fullWidth: true)"]),
            ("Features/Trunk/TrunkWelcomeView.swift",        // はじめての硬貨・硬貨のお礼（前は右上の白の字）
             ["SheetCloseButton(onContent: true)", "\"\\(copy.id).close\"", "Spacer()"]),
            ("Features/Trunk/LabelArrivedView.swift",        // ラベルが届いた（投稿のお礼）
             ["SheetCloseButton(onContent: true)", "\"trunk.arrived.close\"", "Spacer()"]),
            ("Features/Trunk/TrunkGachaOpenView.swift",      // カプセルを開けた
             ["SheetCloseButton(onContent: true, action: close)", "\"trunk.gachaOpen.close\"", "Spacer()"]),
            ("Features/Trunk/TrunkCustomView.swift",         // 好きなデザインで作る（#706・作り直しの画面はやめた）
             ["SheetCloseButton(onContent: true)", "\"trunk.custom.close\"", "Spacer()"]),
            // 部品を押したシート（trunk.partSheet）は #711 でやめ、部品箱でその場で付ける。眉は和文の字間（Text(eyebrow:)）
            ("Features/Trunk/TrunkPartsBoxView.swift",       // 持っていない部品のシート（2026-11-23・札 #711）
             ["SheetCloseButton(onContent: true)", "\"trunk.missingSheet.close\"", "Text(eyebrow: part.kind.tabName)", "Spacer()"]),
            ("Features/Drafts/DraftsView.swift",             // 下書きについて
             ["SheetCloseButton(onContent: true)", "DraftsText.aboutTitle", "Spacer(minLength: 0)"]),
            ("Features/Stories/StoryInsightsView.swift",     // ストーリーの反応（前は見出しの行の右端→見出しの上の別の行）
             ["private var header: some View", "HStack(alignment: .top", "SheetCloseButton(onContent: true)",
              "StoryPoster(story: story)", "Spacer(minLength: 0)"]),
        ]
        for (path, order) in cases {
            let text = try AppSources.text("Sources/JourneyPhoto/" + path)
            assertInOrder(order, in: text, path)
            // 前の閉じる（右の字・× の印）を残さない
            XCTAssertFalse(text.contains("Text(Labels.Common.close)"), "\(path): 字だけの「閉じる」が残っている")
            XCTAssertFalse(text.contains("Text(VisitedMapText.close)"), "\(path): 字だけの「閉じる」が残っている")
            XCTAssertFalse(text.contains(".accessibilityLabel(Labels.Common.close)"), "\(path): × の印の閉じるが残っている")
        }
    }

    /// 系統の字のボタンで置いていた左上の「閉じる」も部品にそろえる（2026-11-13 確かめ役の指摘・#187）。
    /// 閉じ方は前のまま（`action` に前の閉じ方をそのまま渡す）。識別子も残す
    func testToolbarCloseUsesSheetCloseButton() throws {
        let cases: [(path: String, closes: [String], ids: [String])] = [
            ("App/RootView.swift", ["SheetCloseButton(action: { showMessages = false })",
                                    "SheetCloseButton(action: { showNotifications = false })"],
             ["messages.close", "notifications.close"]),
            ("Features/Albums/InviteView.swift", ["SheetCloseButton(action: { dismiss() })"], []),
            ("Features/Auth/SignInPrompt.swift", ["SheetCloseButton(action: { dismiss() })"], []),
            ("Features/Stories/StoryComposerView.swift", ["SheetCloseButton(action: { dismiss() })"], []),
        ]
        for (path, closes, ids) in cases {
            let text = try AppSources.text("Sources/JourneyPhoto/" + path)
            XCTAssertFalse(text.contains("Button(Labels.Common.close)"), "\(path): 系統の字のボタンの「閉じる」が残っている")
            for close in closes {
                XCTAssertNotNil(text.range(of: #"ToolbarItem\(placement: \.cancellationAction\) \{\s*"#
                                           + NSRegularExpression.escapedPattern(for: close), options: .regularExpression),
                                "\(path): 左上に「\(close)」が無い")
            }
            for id in ids {
                XCTAssertNotNil(text.range(of: #"SheetCloseButton\([^\n]*\)\s*\.accessibilityIdentifier\(""#
                                           + NSRegularExpression.escapedPattern(for: id) + #""\)"#, options: .regularExpression),
                                "\(path): 「\(id)」が `SheetCloseButton` に付いていない")
            }
        }
        // ストーリーを作る画面はログインの確かめの段とログインの段の2か所
        let composer = try AppSources.text("Sources/JourneyPhoto/Features/Stories/StoryComposerView.swift")
        XCTAssertEqual(composer.components(separatedBy: "SheetCloseButton(action: { dismiss() })").count - 1, 2)
    }

    /// ハイライトの表紙を選ぶシート: 表紙は押した時点で決まる（`coverId = id`）ので、右上の「完了」はただ閉じるだけだった。
    /// 左上の `SheetCloseButton` にする（2026-11-13・#187）
    func testHighlightCoverPickerClosesFromLeading() throws {
        let text = try AppSources.text("Sources/JourneyPhoto/Features/Profile/HighlightEditorView.swift")
        guard let start = text.range(of: "private var coverPicker: some View") else { return XCTFail("表紙を選ぶシートが無い") }
        let picker = String(text[start.upperBound...].prefix(4000))
        // 下の高さのシートなので、バーではなく中身の見出しの行（札 #779）
        assertInOrder(["coverId = id", ".jpSheetHeader(L(\"表紙\", \"Cover\"), closeIdentifier: \"highlightEditor.coverDone\""],
                      in: picker, "表紙を選ぶシート")
        XCTAssertFalse(picker.contains("L(\"完了\", \"Done\")"), "右上の「完了」（閉じるだけ）が残っている")
        // 下へ払って閉じても選んだ表紙が戻らない（閉じるだけで決まる作りの前提）
        XCTAssertTrue(text.contains(".sheet(isPresented: $showCoverPicker) { coverPicker }"))
    }

    // MARK: - UI テストが押す識別子を変えない

    /// UI テスト（`ScreenshotTests`）が押す・大きさを測る識別子が、`SheetCloseButton` に付いたまま残っていること
    func testCloseIdentifiersKept() throws {
        let kept: [(path: String, id: String)] = [
            ("Features/Upload/InspiredPickerView.swift", "inspiredPicker.close"),
            ("Features/Common/TravelStorySheet.swift", "travelStory.close"),
            ("Features/Profile/VisitedPrefectureCard.swift", "visitedMap.card.close"),
            ("Features/Spots/CompositionPicker.swift", "composition.close"),
            ("Features/Trunk/TrunkWelcomeView.swift", "\\(copy.id).close"),
            ("Features/Trunk/LabelArrivedView.swift", "trunk.arrived.close"),
            ("Features/Trunk/TrunkGachaOpenView.swift", "trunk.gachaOpen.close"),
            ("Features/Trunk/TrunkCustomView.swift", "trunk.custom.close"),
            ("Features/Trunk/TrunkPartsBoxView.swift", "trunk.missingSheet.close"),
        ]
        // 見出しの行に移した近くの写真は、`jpSheetHeader` の識別子で残す（UI テストが 44pt を測る）
        XCTAssertTrue(try AppSources.text("Sources/JourneyPhoto/Features/Map/NearbyPhotosSheet.swift").contains(#"closeIdentifier: "nearby.close""#),
                      "近くの写真の「閉じる」の識別子が無い")
        for (path, id) in kept {
            let text = try AppSources.text("Sources/JourneyPhoto/" + path)
            let pattern = #"SheetCloseButton\([^)]*\)\s*\.accessibilityIdentifier\(""#
                + NSRegularExpression.escapedPattern(for: id) + #""\)"#
            XCTAssertNotNil(text.range(of: pattern, options: .regularExpression),
                            "\(path): 「\(id)」が `SheetCloseButton` に付いていない（UI テストが押せなくなる）")
        }
    }

    /// 部品: 字は「閉じる」、当たりは 44pt 以上。バーの外はガラス（板の「ガラス」= `jpGlass`）
    func testSheetCloseButtonShape() throws {
        let text = try AppSources.text("Sources/JourneyPhoto/Features/Common/SheetCloseButton.swift")
        XCTAssertEqual(text.components(separatedBy: "Text(Labels.Common.close)").count - 1, 2, "バーの中と外で字が違う")
        // バーの外（ガラス）は見た目 44 で、当たりは角へ 60pt。バーの中の高さは系統が決める（Mac run 1967・札 #768）
        XCTAssertEqual(text.components(separatedBy: ".frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)").count - 1, 2,
                       "当たりが 44pt でない形がある")
        XCTAssertTrue(text.contains(".cornerTapArea(.topLeading)"), "ガラスの「閉じる」の当たりが角へ広がらない")
        XCTAssertTrue(text.contains(".jpGlass(in: Capsule())"), "バーの外の「閉じる」がガラスでない")
    }
}
