import XCTest
@testable import JourneyPhoto

/// 「AI に聞く」の打ち間違い（`AskTypo`・`WordTypo`・2026-12-24 判断）。見本の台帳は `Fixtures/ask-search-spots.json`。
/// いちばん大事なのは、間違っていない言葉を直さないこと
final class AskTypoTests: XCTestCase {

    private static let rows: [OfficialSpot] = AskSearchTests.indexRows((try? AskSearchTests.fullRows()) ?? [])
    private static let index = AskSpotIndex(rows)

    private func fix(_ q: String) -> AskTypo.Fix? { AskTypo.fix(q, index: Self.index) }

    // MARK: - 直す

    /// 打ち間違い → 探した言葉
    private static let typos: [(q: String, meant: String)] = [
        // 変換の間違い
        ("兼六円に行きたい", "兼六園"), ("兼六縁の見どころは？", "兼六園"), ("金閣時に行きたい", "金閣寺"), ("清水時の見どころは？", "清水寺"),
        ("伏見稲荷対社に行きたい", "伏見稲荷大社"), ("姫路場の写真を撮りたい", "姫路城"), ("竹田城後に行きたい", "竹田城跡"), ("五稜角に行きたい", "五稜郭"),
        // 旧字
        ("淺草寺の見どころは？", "浅草寺"), ("函舘山の夜景が見たい", "函館山"),
        // 片仮名
        ("エッフェル搭に行きたい", "エッフェル塔"), ("東京スカイツリに行きたい", "東京スカイツリー"), ("ナイヤガラの滝に行きたい", "ナイアガラの滝"),
        // 見たいもの
        ("鍾乳胴はどこにある？", "鍾乳洞"), ("東京の美述館を教えて", "美術館"), ("子どもと行ける水俗館は？", "水族館"), ("紫陽化がきれいな所は？", "紫陽花"),
        // 地名
        ("神名川県のおすすめの観光スポット", "神奈川県"), ("北海堂で花畑が見られる所", "北海道"), ("長咲県の教会を教えて", "長崎県"),
    ]

    func testFixesTypos() {
        XCTAssertFalse(Self.rows.isEmpty)
        for (q, meant) in Self.typos {
            XCTAssertEqual(fix(q)?.words.map(\.meant), [meant], q)
        }
    }

    private func spot(_ id: String, _ name: String, reading: String = "", fame: Int = 7) throws -> OfficialSpot {
        try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            #"{"spotId":"\#(id)","slug":"\#(id)","name":"\#(name)","reading":"\#(reading)","stage":"published","fame":\#(fame)}"#.utf8))
    }

    /// 平仮名で打った名前（見本の台帳には読みが無いので、ここで作る）
    func testFixesKana() throws {
        let index = AskSpotIndex([try spot("a", "清水寺", reading: "きよみずでら"), try spot("b", "兼六園", reading: "けんろくえん"),
                                  try spot("c", "ナイアガラの滝"), try spot("d", "マチュ・ピチュ"), try spot("e", "アンコールワット"), try spot("f", "アイスランド"), try spot("g", "ハイキング"),
                                  try spot("h", "シアトル"), try spot("i", "正興寺", reading: "しょうこうじ"), try spot("j", "マナスル"), try spot("k", "ビッグ・ベン")])
        func meant(_ q: String) -> [String]? { AskTypo.fix(q, index: index)?.words.map(\.meant) }
        XCTAssertEqual(meant("きよみずてらに行きたい"), ["きよみずでら"])
        XCTAssertEqual(meant("キヨミズデラに行きたい"), ["きよみずでら"])
        XCTAssertEqual(meant("けんろくえに行きたい"), ["けんろくえん"])
        XCTAssertEqual(meant("マチピチュに行きたい"), ["マチュ・ピチュ"])
        XCTAssertEqual(meant("アンコールワッドに行きたい"), ["アンコールワット"])
        XCTAssertEqual(meant("ビックベンの見どころは？"), ["ビッグ・ベン"])
        // 1字違いの、別の国と別の言葉
        for q in ["シャトルバスで行ける所", "シャトルに乗りたい", "しょうこうの作法", "マナヅルを見たい", "アイルランドに行きたい", "バイキングを食べたい", "ハッキングしたい", "きよみずの舞台"] { XCTAssertNil(meant(q), q) }
    }

    /// 直した質問で探し、その所や種類が出る
    func testFixedQuestionFindsSpots() throws {
        func brief(_ q: String, past: [AskConditions.Past] = []) -> AskBrief { AskBrief.now(q, past: past, spots: Self.rows, here: nil) }
        XCTAssertEqual(brief("兼六円に行きたい").picks.map(\.spot.name), ["兼六園"])
        XCTAssertEqual(Set(brief("鍾乳胴はどこにある？").picks.map(\.spot.name)), ["飛騨大鍾乳洞", "あぶくま洞"])
        XCTAssertEqual(brief("北海堂の滝を教えて").conditions.place?.label, "北海道")
        // 直さずに聞いたときと、同じ所が出る
        XCTAssertEqual(brief("兼六円の近くの美述館は？").picks, brief("兼六園の近くの美術館は？").picks)
        XCTAssertFalse(brief("兼六円の近くの美述館は？").picks.isEmpty)
        // AI に渡す材料に、何で探したかがある
        XCTAssertEqual(brief("兼六円に行きたい").about?.contains("「兼六円」は打ち間違いとみて、「兼六園」で探した。"), true)
        XCTAssertNil(brief("兼六園に行きたい").conditions.fix)
    }

    /// 続きの質問でも、前の質問を直した形で読む。直したことを言うのは、その質問の回だけ
    func testFollowUpReadsTheFixedQuestion() throws {
        let id = try XCTUnwrap(Self.rows.first { $0.name == "兼六園" }).spotId
        let typed = AskBrief.now("近くでは？", past: [.init(question: "兼六円の見どころは？", spotIds: [id])], spots: Self.rows, here: nil)
        let right = AskBrief.now("近くでは？", past: [.init(question: "兼六園の見どころは？", spotIds: [id])], spots: Self.rows, here: nil)
        XCTAssertEqual(typed.conditions, right.conditions)
        XCTAssertEqual(typed.conditions.named, .around)
        XCTAssertNil(typed.conditions.fix)
    }

    // MARK: - 直さない

    /// 打ち間違いではない質問は、1つも直さない
    func testLeavesRightQuestionsAlone() throws {
        let plain = [
            "京都でおすすめの観光スポットを教えて", "兼六園の近くで夕日がきれいな所は？", "清水寺の見どころは？", "富士山が見える所は？", "駅から近い庭園は？",
            "一人旅におすすめの所は？", "明日の天気は？", "京都のおいしいラーメン屋は？", "ストーリーに曲を付けるには？", "星の撮り方を教えて", "旅行の持ち物を教えて",
            // 台帳に無い、本当にある所と言葉。似た名前の所に替えない
            "円通寺に行きたい", "東向寺はどこ？", "白山神社に行きたい", "名古屋場所を見たい", "大阪場所はいつ？", "京都駅前で時間をつぶせる所は？", "高地で涼しい所は？",
            "オーストリアの観光スポットは？", "アイルランドの城を教えて", "グランピングできる所は？", "聖地巡礼できる所は？", "千と千尋の神隠しの舞台はどこ？",
            "あさがきれいなところは？", "どこかたのしいところない？", "しらびそ高原ってどんなところ？", "公演を見たい", "講演会はどこ？", "バイキングを食べたい", "高雄山に行きたい", "五条大橋に行きたい", "弘前城史料館に行きたい", "本土といえる島", "テラスから海が見える所", "奈良朝の歴史",
        ]
        for q in plain { XCTAssertNil(fix(q), q) }
        // ほかの試験の質問の一覧
        for name in ["ask-search-cases.json", "ask-search-tuned.json"] {
            let cases = try JSONDecoder().decode([AskSearchEval.Case].self, from: Data(contentsOf: AskSearchTests.fixtures.appendingPathComponent(name)))
            for q in cases.flatMap(\.q) { XCTAssertNil(fix(q), q) }
        }
        for q in AskGuardTests.declined { XCTAssertNil(fix(q), q) }
    }

    /// 2つの所に同じくらい近ければ、決めつけない
    func testDoesNotGuessBetweenTwo() throws {
        let two = AskSpotIndex([try spot("a", "東光寺"), try spot("b", "東向寺")])
        XCTAssertNil(AskTypo.fix("東広寺に行きたい", index: two))
        XCTAssertEqual(AskTypo.fix("東広寺に行きたい", index: AskSpotIndex([try spot("a", "東光寺")]))?.words.map(\.meant), ["東光寺"])
        // 読みの違う漢字は、1字違いでも別の所
        XCTAssertNil(AskTypo.fix("円通寺に行きたい", index: AskSpotIndex([try spot("a", "円教寺")])))
        // 名の通っていない所の、名前の芯の字は替えない（「法泉寺」と「宝泉寺」は別の寺）
        XCTAssertNil(AskTypo.fix("法泉寺に行きたい", index: AskSpotIndex([try spot("a", "宝泉寺", fame: 3)])))
        XCTAssertNil(AskTypo.fix("高島城に行きたい", index: AskSpotIndex([try spot("a", "広島城", fame: 8)])))
        XCTAssertNil(AskTypo.fix("向島大橋に行きたい", index: AskSpotIndex([try spot("a", "江島大橋", fame: 8)])))
        XCTAssertNil(fix("秋田犬に会いたい"))
        XCTAssertNil(fix("京都風のお寺"))
        // 打ったとおりの別の物がある終わりの字
        XCTAssertNil(AskTypo.fix("独立記念日はいつ？", index: AskSpotIndex([try spot("a", "独立記念碑")])))
        XCTAssertNil(AskTypo.fix("上田代に行きたい", index: AskSpotIndex([try spot("a", "上田城")])))
    }

    /// 「サクッと」は短い時間のこと。探す言葉にすると、その字のある所が無くて0件になっていた
    func testQuickVisitIsNotAKeyword() {
        let quick = AskBrief.now("京都で待ち時間にサクッと行ける所は？", spots: Self.rows, here: nil)
        XCTAssertEqual(quick.conditions.keywords, [])
        XCTAssertEqual(quick.conditions.gaps, [.duration])
        XCTAssertFalse(quick.picks.isEmpty)
        XCTAssertEqual(quick.userNote, L("かかる時間は観光スポットの情報に無いので、選ぶのに使っていません",
                                         "Our spot info doesn't cover how long a visit takes, so it wasn't used."))
    }

    // MARK: - 画面の1行

    func testLine() throws {
        let one = try XCTUnwrap(fix("兼六円に行きたい"))
        XCTAssertEqual(one.line, L("「兼六園」で探しました", "Searched for \"兼六園\""))
        let two = try XCTUnwrap(fix("兼六円の近くの美述館は？"))
        XCTAssertEqual(two.line, L("「兼六園」「美術館」で探しました", "Searched for \"兼六園\", \"美術館\""))
        var a = AskAnswer(engine: .device, text: "朝の時間帯が静かです。")
        XCTAssertEqual(AskAnswerShape.withSearched(a, a.text), a.text)
        a.searchedFor = one.line
        XCTAssertEqual(AskAnswerShape.withSearched(a, a.text), one.line + "\n朝の時間帯が静かです。")
        XCTAssertEqual(AskAnswerShape.withSearched(a, nil), one.line)
    }

    /// 1行の無い、前の版の控えも読める
    func testOldAnswersStillDecode() throws {
        var a = AskAnswer(engine: .device, text: "文")
        a.searchedFor = "「兼六園」で探しました"
        XCTAssertEqual(try JSONDecoder().decode(AskAnswer.self, from: JSONEncoder().encode(a)), a)
        a.searchedFor = nil
        let old = try JSONEncoder().encode(a)
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("searchedFor"))
        XCTAssertEqual(try JSONDecoder().decode(AskAnswer.self, from: old), a)
    }

    // MARK: - 「探す」

    /// 0件のときの「もしかして」にも、種類の言葉の打ち間違いで、その種類の所が出る
    func testSearchSuggestsTheKind() {
        XCTAssertEqual(Set(SpotSuggest.closest(query: "鍾乳胴", spots: Self.rows).map(\.name)), ["飛騨大鍾乳洞", "あぶくま洞"])
        let museums = SpotSuggest.closest(query: "美述館", spots: Self.rows)
        XCTAssertEqual(museums.count, SpotSuggest.limit)
        XCTAssertTrue(museums.allSatisfy { $0.category == "美術館" || $0.name.contains("美術館") }, "\(museums.map(\.name))")
        XCTAssertEqual(SpotSuggest.closest(query: "兼六縁", spots: Self.rows).first?.name, "兼六園")
        XCTAssertTrue(SpotSuggest.closest(query: "円通寺", spots: Self.rows).isEmpty)
    }
}
