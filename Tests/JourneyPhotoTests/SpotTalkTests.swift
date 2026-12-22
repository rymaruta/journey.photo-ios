import XCTest
@testable import JourneyPhoto

/// 「見どころを聞く」（2026-12-22・最高の案「見どころを、耳で聞く」）: 読む文の分け方、声で読める形、読み手の進みと止まり方
final class SpotTalkTests: XCTestCase {

    private func texts(_ highlights: [String], _ description: String? = nil, language: String = "ja") -> [String] {
        SpotTalk.lines(highlights: highlights, description: description, language: language).map(\.text)
    }

    private func spoken(_ text: String) -> String { SpotTalk.spoken(text, language: "ja") }

    // MARK: - 文に分ける

    /// 先に見どころ、続けて説明を1文ずつ。短い見どころは文が2つでも1行のまま
    func testHighlightsComeFirstThenTheDescription() {
        XCTAssertEqual(texts(["霞ヶ池と徽軫灯籠を、虹橋の手前から", "雪吊りの唐崎松。冬の間だけ見られる"],
                             "江戸時代の庭園です。冬は雪吊りが並びます。"),
                       ["霞ヶ池と徽軫灯籠を、虹橋の手前から", "雪吊りの唐崎松。冬の間だけ見られる",
                        "江戸時代の庭園です。", "冬は雪吊りが並びます。"])
    }

    /// 断り書き（※）は読まない。かぎかっこの中の句点、小数では分けない
    func testNotesAreDroppedAndQuotesStayWhole() {
        XCTAssertEqual(texts([], "「春。夏。」という句碑があります。高さは2.5mです。※最新の情報は公式サイトでご確認ください。"),
                       ["「春。夏。」という句碑があります。", "高さは2.5mです。"])
        XCTAssertEqual(texts(["※工事中の所があります。"], "※最新の情報は公式サイトでご確認ください。"), [])
        XCTAssertEqual(SpotTalk.sentences("見えますか！？はい\n次の行"), ["見えますか！？", "はい", "次の行"])
    }

    /// 長い文は「、」で分け、短すぎる終わりは前につける。かっこの中の「、」では分けない
    func testLongSentencesAreSplitAtCommas() {
        let clause = String(repeating: "あ", count: 39) + "、"
        XCTAssertEqual(SpotTalk.split(clause + clause + "終わり。"), [clause, clause + "終わり。"])
        let quoted = String(repeating: "い", count: 30) + "（" + String(repeating: "う", count: 30) + "、え）です。"
        XCTAssertEqual(SpotTalk.split(quoted), [quoted])
        XCTAssertEqual(SpotTalk.split("短い、文です。"), ["短い、文です。"])
    }

    /// 説明は決めた長さまで。文の途中では切らず、1文目は長くても読む
    func testDescriptionStopsAtASentence() {
        let sentence = String(repeating: "か", count: 49) + "。"
        XCTAssertEqual(texts([], String(repeating: sentence, count: 9)).count, SpotTalk.descriptionCount / 50)
        let long = String(repeating: "き", count: SpotTalk.descriptionCount + 10) + "。"
        XCTAssertEqual(texts([], long + sentence), [long])
    }

    // MARK: - 読める文があるか

    /// 英語の声では日本語の文を読まない（ボタンを出さない）。英語の文なら読む
    func testEnglishVoiceNeedsEnglishText() throws {
        let japanese = try body(highlights: ["霞ヶ池"], description: "江戸時代の庭園です。")
        XCTAssertTrue(SpotTalk.hasLines(japanese, language: "ja"))
        XCTAssertFalse(SpotTalk.hasLines(japanese, language: "en"))
        XCTAssertEqual(SpotTalk.lines(japanese, language: "en"), [])
        XCTAssertEqual(texts([], "Built in 1676 near St. Mary. Open all year.", language: "en"),
                       ["Built in 1676 near St. Mary.", "Open all year."])
    }

    /// 読める文が無い場所では、ボタンも行も無い
    func testNothingToRead() throws {
        XCTAssertFalse(SpotTalk.hasLines(nil, language: "ja"))
        for empty in [try body(highlights: [], description: nil), try body(highlights: ["——"], description: "※確認中")] {
            XCTAssertFalse(SpotTalk.hasLines(empty, language: "ja"))
            XCTAssertEqual(SpotTalk.lines(empty, language: "ja"), [])
        }
        XCTAssertTrue(SpotTalk.hasLines(try body(highlights: [], description: "庭園です。"), language: "ja"))
    }

    /// 着いた所の案内: 本文が読めた観光スポットだけ。撮影地は本文を持たない
    func testTripCardReadsTheBodyOfASpotOnly() throws {
        let read = try body(highlights: ["霞ヶ池"], description: nil)
        var guide = TripNowGuide()
        XCTAssertNil(guide.talk(.spot))
        guide.body = .loaded(read)
        XCTAssertEqual(guide.talk(.spot), read)
        XCTAssertNil(guide.talk(.photos))
        guide.body = .failed
        XCTAssertNil(guide.talk(.spot))
    }

    private func body(highlights: [String], description: String?) throws -> SpotBody {
        var json: [String: Any] = ["slug": "kenrokuen", "highlights": highlights,
                                   "check": ["kind": "human", "verifiedAt": "2026-09-25"]]
        json["description"] = description
        return try JSONDecoder().decode(SpotBody.self, from: JSONSerialization.data(withJSONObject: json))
    }

    // MARK: - 声で読める形

    func testUnitsAndNumbersAreReadAsWords() {
        XCTAssertEqual(spoken("深さ80〜100mの断崖が4km続く"), "深さ80から100メートルの断崖が4キロメートル続く")
        XCTAssertEqual(spoken("標高5,276m、面積2.5km²、気温−5℃、90%以上"),
                       "標高5276メートル、面積2.5平方キロメートル、気温マイナス5度、90パーセント以上")
        XCTAssertEqual(spoken("40メートル×50メートル"), "40メートルかける50メートル")
        XCTAssertEqual(spoken("1/500秒以上"), "500分の1秒以上")
        XCTAssertEqual(spoken("9:00から17:30まで"), "9時から17時30分まで")
        // 名前の中の英字と、伸ばす音は変えない
        XCTAssertEqual(spoken("B-29とkm表示"), "B-29とkm表示")
        XCTAssertEqual(spoken("湯〜らんどパル"), "湯ーらんどパル")
    }

    /// かっこと線は間を置き、かぎかっこは読まない
    func testBracketsAndDashesBecomePauses() {
        XCTAssertEqual(spoken("明治13年（1880年）の『絵図』『日記』"), "明治13年、1880年の絵図、日記")
        XCTAssertEqual(spoken("谷を囲む——盆地が一枚に収まる（冬）。"), "谷を囲む、盆地が一枚に収まる、冬。")
        XCTAssertEqual(spoken("ラインガウ＝タウヌス郡"), "ラインガウ タウヌス郡")
    }

    /// よみがながあれば、よみだけを読む。どの漢字のものか決められなければ漢字のまま（2度は読まない）
    func testReadingsReplaceTheKanji() {
        XCTAssertEqual(spoken("回顧の滝（みかえりのたき）や百尋滝"), "みかえりのたきや百尋滝")
        XCTAssertEqual(spoken("庭からは冨士山（とみすやま）が見えます。"), "庭からはとみすやまが見えます。")
        XCTAssertEqual(spoken("針江の「川端（かばた）」です。"), "針江のかばたです。")
        XCTAssertEqual(spoken("山門を入り小さい橋（ごくらくばし）を渡る"), "山門を入り小さい橋を渡る")
    }

    // MARK: - 読み手

    /// 鳴らない声
    @MainActor
    private final class SilentVoice: SpotTalkVoicing {
        var onEvent: ((SpotTalkEvent) -> Void)?
        var found = true
        var overMusic = false
        private(set) var spoken: [[String]] = []
        private(set) var stops = 0

        func find(language: String) async -> Bool { found }
        func speak(_ lines: [String]) -> Bool {
            spoken.append(lines)
            return overMusic
        }
        func stop() { stops += 1 }
    }

    private let garden = SpotTalkReader.Owner(screen: "tripNow", place: "spot:sp_1")
    private let page = SpotTalkReader.Owner(screen: "spot.kenrokuen", place: "kenrokuen")
    private let lines = [SpotTalk.Line(text: "池", spoken: "いけ"), SpotTalk.Line(text: "松", spoken: "まつ")]

    /// 押すまで話さない。押すと1行目から進み、読み終えたら消える
    @MainActor
    func testReadsOnlyWhenAskedAndFollowsTheVoice() {
        let voice = SilentVoice()
        voice.overMusic = true
        let reader = SpotTalkReader(voice: voice)
        XCTAssertNil(reader.now)
        XCTAssertEqual(voice.spoken, [])
        reader.toggle(garden, lines: lines)
        XCTAssertEqual(voice.spoken, [["いけ", "まつ"]])
        XCTAssertEqual(reader.now, SpotTalkReader.Now(owner: garden, text: "池", number: 1, total: 2, overMusic: true))
        voice.onEvent?(.line(1))
        XCTAssertEqual(reader.now, SpotTalkReader.Now(owner: garden, text: "松", number: 2, total: 2, overMusic: true))
        voice.onEvent?(.line(7))
        XCTAssertEqual(reader.now?.number, 2, "無い行の知らせでは動かない")
        voice.onEvent?(.ended)
        XCTAssertNil(reader.now)
        XCTAssertEqual(voice.stops, 1, "読み終えたら音の場を返す")
        voice.onEvent?(.line(0))
        XCTAssertNil(reader.now, "遅れて届いた知らせで戻らない")
    }

    /// 同じボタンで止まる。別の画面の後始末では止まらない
    @MainActor
    func testTheSameButtonStops() {
        let voice = SilentVoice()
        let reader = SpotTalkReader(voice: voice)
        reader.stop()
        reader.toggle(garden, lines: [])
        XCTAssertNil(reader.now, "読む行が無ければ始めない")
        XCTAssertEqual(voice.stops, 0)
        reader.toggle(garden, lines: lines)
        reader.toggle(garden, lines: lines)
        XCTAssertNil(reader.now)
        XCTAssertEqual(voice.stops, 1)
        reader.toggle(garden, lines: lines)
        reader.toggle(page, lines: lines)
        reader.stop(garden)
        XCTAssertEqual(reader.now?.owner, page, "前の画面が閉じても、いまの声は止めない")
        reader.stop(page)
        XCTAssertNil(reader.now)
    }

    /// 声が端末に無ければ出さない。あとで入れたら、次に開いたときに出る
    @MainActor
    func testVoiceIsLookedUpAgainUntilFound() async {
        let voice = SilentVoice()
        voice.found = false
        let reader = SpotTalkReader(voice: voice)
        await reader.prepare()
        XCTAssertFalse(reader.hasVoice)
        voice.found = true
        await reader.prepare()
        XCTAssertTrue(reader.hasVoice)
    }
}
