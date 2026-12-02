import XCTest
@testable import JourneyPhoto

/// 「AI に頼む」の答えの質を見張る（2026-12-01・owner「AI機能の品質上げたいね。回答になってないときある」）。
///
/// - よくある質問の一覧（`Tests/Fixtures/ask-quality.json`）で、断らないこと、種類、札を出すか、使い方の頁を、値で確かめる
/// - 「答えになっていない」形（決まりの1行、空、質問の字のまま、同じ文が2回、英語が混じる、「…」で切れる、
///   札の名前が頼んだ語と合わない）を落とす判定（`AskAnswerQuality`）を作り、AI を使わない答えと AI の答えの見本に当てる
/// - 端末の AI の答えそのものは Linux でも Mac のシミュレーターでも動かないので、実機で確かめる（確かめていない）
@MainActor
final class AskQualityTests: XCTestCase {

    // MARK: - 台帳と一覧

    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")

    private static var cachedLedger: [OfficialSpot]?
    /// 2026-11-24 の本番の索引から抜いた国内の公開の観光スポット（`TripAIMajorPlacesTests` と同じ台帳）
    private func ledger() throws -> [OfficialSpot] {
        if let cached = Self.cachedLedger { return cached }
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("trip-ai-major-spots.json"))
        var rows = try JSONDecoder.api.decode([OfficialSpot].self, from: data)
        for i in rows.indices { rows[i].isIndexOnly = true }
        Self.cachedLedger = rows
        return rows
    }

    private struct Item {
        let q: String
        let kind: AskAnswerKind?
        let spots: Bool?
        /// 札に入る語（nil は確かめない、空は札を出さない）
        let cards: [String]?
        /// 使い方の頁（キーが無ければ確かめない。null は頁を出さない）
        let help: String??
    }

    private func items() throws -> [Item] {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("ask-quality.json"))
        let rows = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        return try rows.map { row in
            let q = try XCTUnwrap(row["q"] as? String)
            let kind = (row["kind"] as? String).flatMap(AskAnswerKind.init(rawValue:))
            if let raw = row["kind"] as? String { XCTAssertNotNil(kind, "種類の字が違う: \(raw)") }
            let help: String?? = row.keys.contains("help") ? .some(row["help"] as? String) : .none
            return Item(q: q, kind: kind, spots: row["spots"] as? Bool, cards: row["cards"] as? [String], help: help)
        }
    }

    // MARK: - 一覧を値で確かめる

    /// 断らない、種類、観光スポットを探す頼みか、使い方の頁、AI を使わない答えの札
    func testQualityListByValue() async throws {
        let list = try items()
        XCTAssertGreaterThanOrEqual(list.count, 40, "よくある質問は 40 件ほど")
        let rows = try ledger()
        let engine = AskEngine(history: AskHistoryStore(defaults: UserDefaults(suiteName: "AskQualityTests.\(UUID().uuidString)")!))
        let backend = Self.backend(rows: rows)
        let library = AskLibrary(spots: rows, photos: [])
        for item in list {
            XCTAssertFalse(AskGuard.declinesBeforeAsking(item.q), "ふつうの質問を断った: \(item.q)")
            XCTAssertEqual(AskAnswerKind.byWords(item.q), item.kind, "種類: \(item.q)")
            let reading = SearchSentence.readByTable(item.q)
            if let spots = item.spots {
                XCTAssertEqual(AskQuery.intent(item.q, reading: reading).spots, spots, "観光スポットを探す頼みか: \(item.q)")
            }
            if case .some(let slug) = item.help {
                XCTAssertEqual(AskHelpPages.matching(item.q).first?.slug, slug, "使い方の頁: \(item.q)")
            }
            guard let words = item.cards else { continue }
            let a = await engine.tableAnswer(item.q, library: library, backend: backend, note: nil, state: .answered)
            if words.isEmpty {
                XCTAssertTrue(a.spotIds.isEmpty, "関係ない札を出した: \(item.q)")
                continue
            }
            XCTAssertFalse(a.spotIds.isEmpty, "札が無い: \(item.q)")
            let byId = Dictionary(rows.map { ($0.spotId, $0) }, uniquingKeysWith: { a, _ in a })
            let shown = a.spotIds.compactMap { byId[$0] }
            XCTAssertEqual(AskAnswerQuality.problems(question: item.q, answer: a, spots: shown, words: words), [], item.q)
        }
    }

    // MARK: - 「答えになっていない」を落とす判定

    func testDetectorCatchesNotAnswers() throws {
        let rows = try ledger()
        let kyoto = rows.filter { $0.region?.prefecture == "京都府" }.prefix(2)
        let okinawa = rows.filter { $0.region?.prefecture == "沖縄県" }.prefix(2)
        func text(_ t: String) -> AskAnswer { AskAnswer(engine: .device, text: t) }
        let bad: [(String, AskAnswer, [OfficialSpot], [String]?, String)] = [
            ("夕日を撮るコツは？", text(AskText.unansweredLine), [], nil, "決まりの1行"),
            ("金閣寺の歴史は？", text("観光スポットの情報に無い場所なので、ここでは答えられません。"), [], nil, "決まりの1行"),
            ("夕日を撮るコツは？", AskAnswer.refused(care: false), [], nil, "断り"),
            ("夕日を撮るコツは？", text(""), [], nil, "空"),
            ("夕日を撮るコツは？", text("夕日を撮るコツは？"), [], nil, "質問の字のまま"),
            ("夕日を撮るコツは？", text("露出を下げます。露出を下げます。"), [], nil, "同じ文が2回"),
            ("夕日を撮るコツは？", text("Lower the exposure to keep colors."), [], nil, "英語が混じる"),
            ("夕日を撮るコツは？", text("露出を少し下げると、空の色が残り…"), [], nil, "「…」で切れる"),
            ("京都のおすすめは？", AskAnswer(engine: .device, text: "2つ選びました。", spotIds: okinawa.map(\.spotId)),
             Array(okinawa), ["京都"], "札の名前が合わない"),
        ]
        for (q, a, spots, words, why) in bad {
            XCTAssertFalse(AskAnswerQuality.problems(question: q, answer: a, spots: spots, words: words).isEmpty, "落とせない: \(why)")
        }
        let good: [(String, AskAnswer, [OfficialSpot], [String]?)] = [
            ("夕日を撮るコツは？", text("太陽は画面の端に置き、露出を少し下げると空の色が残ります。\n1. 三脚で構える\n2. 日の入りの前後 20 分を待つ"), [], nil),
            ("京都のおすすめは？", AskAnswer(engine: .device, text: "京都で2つ選びました。", spotIds: kyoto.map(\.spotId)), Array(kyoto), ["京都"]),
            ("iPhone で撮るには？", text("iPhone なら、明るさを少し下げてから撮ります。"), [], nil),
        ]
        for (q, a, spots, words) in good {
            XCTAssertEqual(AskAnswerQuality.problems(question: q, answer: a, spots: spots, words: words), [], q)
        }
    }

    /// 箇条書きの答えの見本: 文だけの答えは中身が残る（前は1〜2文、80字に切って箇条を捨てた）。札のある答えは1〜2文のまま
    func testListAnswersKeepTheirContent() throws {
        let steps = """
        ストーリーに曲を付けるには、次の順に進みます:
        1. 下の「投稿」から「ストーリーを投稿」を選びます。
        2. 写真を選び、上の音符の印を押します。
        3. 曲を選んで、使う所を決めます。
        """
        let shaped = AskAnswerShape.shape(steps, spots: [], textOnly: true)
        XCTAssertTrue(shaped.lead.contains("1. 下の「投稿」から"), shaped.lead)
        XCTAssertTrue(shaped.lead.contains("3. 曲を選んで"), "箇条の中身を捨てた")
        XCTAssertTrue(shaped.lead.hasPrefix("ストーリーに曲を付けるには、次の順に進みます。"))
        XCTAssertEqual(AskAnswerQuality.problems(question: "ストーリーに曲を付けるには", answer: AskAnswer(engine: .device, text: shaped.lead),
                                                 spots: [], words: nil), [])

        let tips = "夕日はこう撮ると色が残ります。\n- 太陽は画面の端に置く\n- 露出を少し下げる\n• 日の入りの前後 20 分を待つ"
        let tipLead = AskAnswerShape.shape(tips, spots: [], textOnly: true).lead
        XCTAssertEqual(tipLead, "夕日はこう撮ると色が残ります。\n太陽は画面の端に置く\n露出を少し下げる\n日の入りの前後 20 分を待つ")

        // 300 字を超えたら、行の切れ目か文の切れ目で切る（途中で「…」にしない）
        let long = (1...12).map { "\($0). 長い手順の説明の文がここに続いて、少しずつ進めます。" }.joined(separator: "\n")
        let clipped = AskAnswerShape.shape(long, spots: [], textOnly: true).lead
        XCTAssertLessThanOrEqual(clipped.count, AskAnswerShape.textLimit)
        XCTAssertFalse(clipped.hasSuffix("…"))
        XCTAssertTrue(clipped.hasSuffix("進めます。"))

        // 札のある答えは今までどおり頭の1〜2文（札に無い箇条は文に混ぜない）
        let cards = AskAnswerShape.shape("2つ選びました。\n- 架空の岬: 無い所", spots: [], textOnly: false)
        XCTAssertEqual(cards.lead, "2つ選びました。")
    }

    // MARK: - 手順（AskEngine）を通した答え

    final class Calls { var reserves = 0; var deviceTurns: [[AskService.Turn]] = [] }

    static func backend(rows: [OfficialSpot], calls: Calls = Calls(), device: AskDevice.Result? = nil,
                        signedIn: Bool = false) -> AskEngine.Backend {
        AskEngine.Backend(
            signedIn: { signedIn }, offline: { false }, deviceAI: { true },
            library: { _ in AskLibrary(spots: rows, photos: []) },
            reserve: { kind, _ in
                calls.reserves += 1
                return AskUsage(tier: "free", kind: kind.rawValue, day: .init(used: 1, limit: 3, remaining: 2),
                                month: .init(used: 1, limit: 10, remaining: 9, resetsOn: "2026-12-01"), serverAllowed: false)
            },
            serverAsk: { _, _, _ in AskService.ServerAnswer(answer: "", general: false) },
            deviceAsk: { _, turns, _ in calls.deviceTurns.append(turns); return device },
            details: { $0 }, userId: { "u1" })
    }

    private func engine() -> AskEngine {
        AskEngine(history: AskHistoryStore(defaults: UserDefaults(suiteName: "AskQualityTests.\(UUID().uuidString)")!))
    }

    /// 文だけの答え（text）は 300 字まで箇条も残し、札を足さない（前は1〜2文に切り、関係ない札を足していた）
    func testTextAnswerKeepsListAndAddsNoCards() async throws {
        let rows = try AskSamples.ledger()
        let calls = Calls()
        let answer = "旅館の朝ごはんは7時からが多いです。\n- 前の晩に時間を伝える\n- 部屋で食べるかを確かめる"
        let e = engine()
        await e.start("香川の旅館の朝ごはんは何時から？",
                      backend: Self.backend(rows: rows, calls: calls, device: .init(text: answer, general: true, picks: [], photoIds: [],
                                                                                    sources: [], kind: "text"), signedIn: true))
        let a = try XCTUnwrap(e.thread.last?.answer)
        XCTAssertEqual(a.kind, .text)
        XCTAssertTrue(a.spotIds.isEmpty, "AI が文だけと言ったのに札を足した")
        XCTAssertEqual(a.text, "旅館の朝ごはんは7時からが多いです。\n前の晩に時間を伝える\n部屋で食べるかを確かめる")
        XCTAssertEqual(AskAnswerQuality.problems(question: "香川の旅館の朝ごはんは何時から？", answer: a, spots: [], words: nil), [])
        XCTAssertEqual(calls.reserves, 1, "回数の数え方が変わった")
    }

    /// 文だけの答えの頭の文に台帳に無い名前があっても、答えを決まり文に替えない
    func testTextAnswerWithPlaceNameIsNotReplaced() async throws {
        let rows = try AskSamples.ledger()
        let e = engine()
        await e.start("金閣寺はどうやって作られたの？",
                      backend: Self.backend(rows: rows, device: .init(text: "金閣寺は室町時代に足利義満が建てました。", general: true, picks: [],
                                                                       photoIds: [], sources: [], kind: "text"), signedIn: true))
        XCTAssertEqual(e.thread.last?.answer.text, "金閣寺は室町時代に足利義満が建てました。")
    }

    /// 端末の AI が答えられなかった: 「AI でないと答えられません」を出さず、「いまは AI が答えられませんでした」と「もう一度」。数えない
    func testDeviceFailureShowsRetryInsteadOfUnanswered() async throws {
        let rows = try AskSamples.ledger()
        for device in [nil, AskDevice.Result(text: "- 屋島: 夕日です。", general: false, picks: [], photoIds: [], sources: []),
                       AskDevice.Result(text: "  ", general: false, picks: [], photoIds: [], sources: [])] as [AskDevice.Result?] {
            let calls = Calls()
            let e = engine()
            await e.start("夕日をきれいに撮るコツは？", backend: Self.backend(rows: rows, calls: calls, device: device, signedIn: true))
            let a = try XCTUnwrap(e.thread.last?.answer)
            XCTAssertEqual(a.state, .failed)
            XCTAssertEqual(a.text, AskText.aiFailedLine)
            XCTAssertNotEqual(a.text, AskText.unansweredLine)
            XCTAssertEqual(AskText.failedBanner(a).message, AskText.aiRetryLine, "その場の「もう一度」が無い")
            XCTAssertNil(a.note)
            XCTAssertEqual(calls.reserves, 0, "答えなかった回を数えた")
            XCTAssertEqual(AskFold.summary(a, names: []), AskText.aiFailedLine)
        }
        // 観光スポットを探す頼みは、今までどおり札で答える（行き止まりにしない）
        let e = engine()
        await e.start("香川で夕日がきれいな所は？", backend: Self.backend(rows: rows, device: nil, signedIn: true))
        XCTAssertEqual(e.thread.last?.answer.state, .answered)
        XCTAssertFalse(e.thread.last?.answer.spotIds.isEmpty ?? true)
    }

    /// サーバーの AI が答えられなかった（`unreadable`、古い版は「いまは答えられませんでした」の文）: 失敗の帯と「もう一度」にし、
    /// 今日の控えに残さない（同じ日に聞き直しても同じ文を出さない）
    func testServerUnreadableIsFailureAndNotKept() async throws {
        let rows = try AskSamples.ledger()
        for reply in [AskService.ServerAnswer(answer: "うまく答えられませんでした", general: false, unreadable: true),
                      AskService.ServerAnswer(answer: "いまは答えられませんでした。", general: false)] {
            let defaults = UserDefaults(suiteName: "AskQualityTests.\(UUID().uuidString)")!
            let e = AskEngine(history: AskHistoryStore(defaults: defaults))
            var asks = 0
            var b = Self.backend(rows: rows, signedIn: true)
            b.deviceAI = { false }
            b.reserve = { kind, _ in
                AskUsage(tier: "pro", kind: kind.rawValue, day: .init(used: 1, limit: 20, remaining: 19),
                         month: .init(used: 1, limit: 300, remaining: 299), serverAllowed: true)
            }
            b.serverAsk = { _, _, _ in asks += 1; return reply }
            await e.start("夕日をきれいに撮るコツは？", backend: b)
            let a = try XCTUnwrap(e.thread.last?.answer)
            XCTAssertEqual(a.state, .failed)
            XCTAssertEqual(a.text, AskText.aiFailedLine)
            XCTAssertFalse(a.usedAI)
            XCTAssertNil(AskHistoryStore(defaults: defaults).today("夕日をきれいに撮るコツは？", userId: "u1"), "答えられなかった回を控えに残した")
            e.reset()
            await e.start("夕日をきれいに撮るコツは？", backend: b)
            XCTAssertEqual(asks, 2, "同じ日に聞き直したとき、控えの文を出してサーバーに聞き直さなかった")
        }
        XCTAssertFalse(AskService.ServerAnswer(answer: "夕方は5時ごろです。", general: false).isFailure)
    }

    /// 文だけの長い答えは本文の字の札で出す（見出し用の明朝で 300 字を出さない）
    func testLongTextAnswerUsesBodyCard() {
        var a = AskAnswer(engine: .device, text: String(repeating: "あ", count: 120))
        a.kind = .text
        XCTAssertTrue(AskAnswerShape.bodyText(a))
        a.text = "短い答えです。"
        XCTAssertFalse(AskAnswerShape.bodyText(a), "短い答えは明朝の頭の文のまま")
        a.text = "手順です。\n1. 開く"
        a.kind = .steps
        XCTAssertTrue(AskAnswerShape.bodyText(a))
        a.spotIds = ["sp_x"]
        XCTAssertFalse(AskAnswerShape.bodyText(a), "札のある答えは頭の文")
    }

    /// 続けて聞くと、前の答えに挙げた所の名前を渡す。断った往復は渡さない
    func testFollowUpCarriesNamesAndSkipsRefusals() async throws {
        let rows = try AskSamples.ledger()
        let calls = Calls()
        let picks = rows.filter { ["屋島", "父母ヶ浜"].contains($0.name) }.map { AskLibrary.Pick(spot: $0) }
        let e = engine()
        let b = Self.backend(rows: rows, calls: calls, device: .init(text: "香川で2つ選びました。", general: false, picks: picks, photoIds: [],
                                                                     sources: [], kind: "cards"), signedIn: true)
        await e.start("香川で夕日がきれいな所は？", backend: b)
        await e.followUp("このアプリの作りを教えて", backend: b)
        await e.followUp("そこまでの行き方は？", backend: b)
        let turns = try XCTUnwrap(calls.deviceTurns.last)
        XCTAssertEqual(turns.map(\.question), ["香川で夕日がきれいな所は？"], "断った往復を渡した")
        XCTAssertEqual(turns.first?.answer, "香川で2つ選びました。\n挙げた所: 屋島、父母ヶ浜")
        // 名前は 100 字まで
        var many = AskAnswer(engine: .device, text: "")
        many.spotIds = (1...30).map { "id\($0)" }
        let line = AskContext.answerText(many) { "観光スポット\($0)" }
        XCTAssertLessThanOrEqual(line.count, "挙げた所: ".count + AskContext.namesLimit)
    }

    /// 「この中で朝に向く所は？」は、前の答えの札の中から選ぶ
    func testNarrowsToPreviousCards() async throws {
        let rows = try AskSamples.ledger()
        let e = engine()
        let b = Self.backend(rows: rows)
        await e.start("香川で夕日がきれいな所は？", backend: b)
        let first = try XCTUnwrap(e.thread.last?.answer.spotIds)
        XCTAssertFalse(first.isEmpty)
        await e.followUp("この中でおすすめの所は？", backend: b)
        let second = try XCTUnwrap(e.thread.last?.answer.spotIds)
        XCTAssertFalse(second.isEmpty)
        XCTAssertTrue(Set(second).isSubset(of: Set(first)), "前の答えに無い所を出した: \(second)")
        XCTAssertTrue(AskQuery.narrowsToShown("この中で朝に向く所は？"))
        XCTAssertFalse(AskQuery.narrowsToShown("京都で朝に向く所は？"))
    }

    // MARK: - 部品

    /// 「所」は語として当てる。英語は単語の境目
    func testSpotWordsMatchAsWords() {
        for text in ["所要時間は", "案内所はどこ", "今のところ晴れ", "review this", "住所を教えて"] {
            XCTAssertFalse(AskQuery.mentionsSpot(text), text)
        }
        for text in ["夕日がきれいな所", "行けるところ", "best spots", "where to go", "名所"] {
            XCTAssertTrue(AskQuery.mentionsSpot(text), text)
        }
    }

    /// 語が当たらなければ札を出さない（前は語を外して関係ない所を並べた）。0件の1行は「観光スポットの情報に〜」
    func testKeywordMissShowsNoCards() throws {
        let lib = AskLibrary(spots: try AskSamples.ledger(), photos: [])
        XCTAssertTrue(lib.pickSpots(.init(keyword: "ペンギン")).isEmpty)
        XCTAssertEqual(AskEngine.emptyReason(.init(keyword: "ペンギン")), "観光スポットの情報に「ペンギン」とある所はありません。")
        XCTAssertEqual(lib.pickSpots(.init(keyword: "屋島")).map(\.spot.name), ["屋島"])
    }

    /// 使い方の頁は 2 字以上の語で、点のしきい値を超えたものだけ。「コイン」「保存」「プロ」だけでは出さない
    func testHelpPagesMatchWholeWordsWithThreshold() {
        XCTAssertTrue(AskHelpPages.matching("コインロッカーはどこ？").isEmpty)
        XCTAssertTrue(AskHelpPages.matching("記念コインはどこで買える？").isEmpty, "「コイン」だけで硬貨の頁を出した")
        XCTAssertTrue(AskHelpPages.matching("京都に行きたい").isEmpty, "「行きたい」だけで行きたい場所の頁を出した")
        XCTAssertTrue(AskHelpPages.matching("写真を保存するには").isEmpty)
        XCTAssertTrue(AskHelpPages.matching("プログラムを見たい").isEmpty)
        XCTAssertEqual(AskHelpPages.matching("硬貨とコインの違いは？").first?.slug, "trunk")
        XCTAssertEqual(AskHelpPages.matching("行きたい場所の地図を見るには").map(\.slug).sorted(), ["map", "want-to-go"])
        for slug in ["profile", "notifications", "delete-account", "pro", "map", "compose-camera"] {
            let page = AskHelpPages.all.first { $0.slug == slug }
            XCTAssertNotNil(page, slug)
            XCTAssertEqual(page?.lines.count, 3, slug)
        }
        // 作りや仕組みの話は書かない
        for page in AskHelpPages.all {
            for line in page.lines {
                XCTAssertFalse(AskGuard.leaks(line), line)
                for word in ["サーバー", "AWS", "データベース", "AI のモデル", "仕組み"] { XCTAssertFalse(line.contains(word), line) }
            }
        }
    }

    /// ログに残すのはエラーの種類の名前だけ（中身を残さない）。文脈が長すぎた失敗を見分ける
    func testErrorKindKeepsOnlyTheName() {
        enum FakeGenerationError: Error {
            case exceededContextWindowSize(String)
            case guardrailViolation
        }
        let long = FakeGenerationError.exceededContextWindowSize("利用者の質問: 京都の紅葉")
        XCTAssertEqual(AskDevice.errorKind(long), "FakeGenerationError.exceededContextWindowSize")
        XCTAssertFalse(AskDevice.errorKind(long).contains("京都"), "エラーの中身をログに出した")
        XCTAssertTrue(AskDevice.exceededContext(long))
        XCTAssertFalse(AskDevice.exceededContext(FakeGenerationError.guardrailViolation))
        XCTAssertEqual(AskDevice.errorKind(FakeGenerationError.guardrailViolation), "FakeGenerationError.guardrailViolation")
        XCTAssertEqual(AskDevice.retryLines, 4)
        // もう1回試すときは、道具が返す行を4件に減らす（札は全部出す）
        let box = AskLibraryBox(AskLibrary(spots: [], photos: []), lineLimit: AskDevice.retryLines)
        XCTAssertEqual(box.lines(Array(1...8)), [1, 2, 3, 4])
        XCTAssertEqual(AskLibraryBox(AskLibrary(spots: [], photos: [])).lines(Array(1...8)).count, 8)
    }

    /// 端末の AI への指示は種類で長さを分ける（text と steps は短い箇条を許す）
    func testDeviceInstructionsSplitLengthByKind() {
        let text = AskDevice.instructions(today: "2026年12月1日")
        XCTAssertTrue(text.contains("text と steps のときは、300字まで"))
        XCTAssertTrue(text.contains("cards、compare、photos のときは、はじめの1〜2文、60字まで"))
        XCTAssertFalse(text.contains("・"))
    }
}

/// 「答えになっていない」形を落とす判定（試験だけで使う）
enum AskAnswerQuality {

    /// 英語の語として許すもの（機種、サービス、決まった呼び名）
    static let allowedLatin: Set<String> = ["iphone", "ipad", "pro", "app", "store", "wi-fi", "wifi", "sns", "line", "jr", "ai", "iso", "suica", "pasmo"]

    static func problems(question: String, answer: AskAnswer, spots: [OfficialSpot], words: [String]?) -> [String] {
        var out: [String] = []
        let text = answer.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let fixed = [AskText.unansweredLine, AskGuard.refusal, "観光スポットの情報に無い場所なので、ここでは答えられません。"]
        if fixed.contains(where: { text.hasPrefix($0) }) || answer.engine == .refused { out.append("決まりの1行") }
        if text.isEmpty && answer.spotIds.isEmpty { out.append("空") }
        let fold: (String) -> String = { AskAnswerShape.normalized($0).trimmingCharacters(in: CharacterSet(charactersIn: "？?。")) }
        if !text.isEmpty, fold(text) == fold(question) { out.append("質問の字のまま") }
        let sentences = AskAnswerShape.splitSentences(text.replacingOccurrences(of: "\n", with: ""))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.count >= 4 }
        if Set(sentences).count < sentences.count { out.append("同じ文が2回") }
        let japaneseQuestion = question.unicodeScalars.contains { SearchSentence.isKanji($0) || SearchSentence.isKatakana($0) }
        if japaneseQuestion {
            let words = text.lowercased().split { !($0.isASCII && ($0.isLetter || $0 == "-")) }.map(String.init)
            if words.filter({ $0.count >= 3 && !allowedLatin.contains($0) }).count >= 2 { out.append("英語が混じる") }
        }
        if text.hasSuffix("…") || text.hasSuffix("...") { out.append("「…」で切れている") }
        if let words, !words.isEmpty {
            for spot in spots where !words.contains(where: { w in
                (spot.region?.prefecture ?? "").contains(w) || (spot.region?.city ?? "").contains(w) || AskLibrary.matches(spot, keyword: w)
            }) {
                out.append("札の名前が頼んだ語と合わない: \(spot.name)")
            }
        }
        return out
    }
}
