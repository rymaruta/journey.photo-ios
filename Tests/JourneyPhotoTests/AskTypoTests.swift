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
        ("伏見稲荷対社に行きたい", "伏見稲荷大社"), ("姫路場の写真を撮りたい", "姫路城"), ("五稜角に行きたい", "五稜郭"),
        // 旧字
        ("淺草寺の見どころは？", "浅草寺"), ("函舘山の夜景が見たい", "函館山"),
        // 片仮名
        ("エッフェル搭に行きたい", "エッフェル塔"), ("ナイヤガラの滝に行きたい", "ナイアガラの滝"),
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
        XCTAssertEqual(brief("兼六円に行きたい").about?.hasSuffix("質問の「兼六円」は「兼六園」の打ち間違いとみた。"), true)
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
            "あさがきれいなところは？", "どこかたのしいところない？", "しらびそ高原ってどんなところ？", "公演を見たい", "講演会はどこ？", "ヒグチイチヨウの記念館は？", "イチヨウの家に行きたい", "バイキングを食べたい", "高雄山に行きたい", "五条大橋に行きたい", "弘前城史料館に行きたい", "本土といえる島", "テラスから海が見える所", "奈良朝の歴史",
        ]
        for q in plain { XCTAssertNil(fix(q), q) }
        // 2026-12-25 の読み直しで、別の所や別の物に替わっていた質問。替わる先のある台帳で見る
        let names = ["名古屋港", "名古屋城", "岡山城", "高崎城", "宇都宮城", "富良野市", "高千穂峰", "清水港", "高野山", "天空の城", "観覧車", "一ノ倉", "大聖堂", "美術館"]
        var rows = try names.enumerated().map { try spot("n\($0.offset)", $0.element, fame: 9) }
        rows.append(try spot("d", "大青島", reading: "だいせいとう", fame: 5))
        rows.append(try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            #"{"spotId":"v","slug":"v","name":"グレート・オーシャン・ロード","stage":"published","region":{"country":"オーストラリア","prefecture":"ビクトリア州","city":"ビクトリア"}}"#.utf8)))
        rows.append(try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            #"{"spotId":"k","slug":"k","name":"仏歯寺","stage":"published","region":{"country":"スリランカ","city":"キャンディ"}}"#.utf8)))
        rows.append(try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            #"{"spotId":"m","slug":"m","name":"縄手通り","stage":"published","region":{"prefecture":"長野県","city":"松本市"}}"#.utf8)))
        let index = AskSpotIndex(rows)
        for q in ["名古屋行きのバスで行ける所は？", "名古屋乗り換えで行ける所は？", "岡山乗り換えの待ち時間に行ける所は？", "高崎乗り換えで行ける温泉は？", "宇都宮乗り換えで寄れる所は？",
                  "富良野止まりの列車で行ける所は？", "高千穂訪れるならいつ？", "清水行きの電車で行ける所は？", "高野参りのおすすめは？", "天空の白い鳥居はどこ？", "名古屋発のツアー", "岡山着の電車",
                  "観覧者が多い所は？", "観覧者の多い美術館は？", "一ノ蔵を飲める所は？", "大正堂はどこ？", "大成堂に行きたい", "美術感のある街は？",
                  "ヴィクトリア様式の建物はどこ？", "ヴィクトリア朝の建物を見たい", "ヴィクトリア風の洋館は？", "ヴィクトリア時代の建物は？", "キャンディーのお店はどこ？", "だいせいどうを見たい", "マツモト電器のお店はどこ？"] {
            XCTAssertNil(AskTypo.fix(q, index: index), q)
        }
        // ほかの試験の質問の一覧
        for name in ["ask-search-cases.json", "ask-search-tuned.json"] {
            let cases = try JSONDecoder().decode([AskSearchEval.Case].self, from: Data(contentsOf: AskSearchTests.fixtures.appendingPathComponent(name)))
            for q in cases.flatMap(\.q) { XCTAssertNil(fix(q), q) }
        }
        for q in AskGuardTests.declined { XCTAssertNil(fix(q), q) }
    }

    /// 2つの所に同じくらい近ければ、決めつけない
    func testDoesNotGuessBetweenTwo() throws {
        let two = AskSpotIndex([try spot("a", "南光台寺"), try spot("b", "南向台寺")])
        XCTAssertNil(AskTypo.fix("南広台寺に行きたい", index: two))
        XCTAssertEqual(AskTypo.fix("南広台寺に行きたい", index: AskSpotIndex([try spot("a", "南光台寺")]))?.words.map(\.meant), ["南光台寺"])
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

    /// 「サクッとした天ぷら」は歯ざわりのこと
    func testCrispFoodIsNotAQuickVisit() {
        for q in ["サクッとした天ぷらを食べたい", "さくっとしたパンのお店は？"] {
            XCTAssertFalse(AskBrief.now(q, spots: Self.rows, here: nil).conditions.gaps.contains(.duration), q)
        }
    }

    // MARK: - サーバーの AI に送る行

    /// 直したことの文で、観光スポットの札を減らさない
    func testFixDoesNotTakeASpotFromTheServer() throws {
        let typed = "東京の観光スポットと美述館を教えて", right = "東京の観光スポットと美術館を教えて"
        let a = AskBrief.now(typed, spots: Self.rows, here: nil), b = AskBrief.now(right, spots: Self.rows, here: nil)
        XCTAssertNotNil(a.conditions.fix)
        XCTAssertEqual(a.resultNote, b.resultNote)
        XCTAssertEqual(AskService.trimmed(a, text: typed).picks, AskService.trimmed(b, text: right).picks)
        func spots(_ x: AskBrief, _ q: String) -> Int {
            AskService.sources(text: q, brief: AskService.trimmed(x, text: q)).filter { if case .spot = $0 { return true }; return false }.count
        }
        XCTAssertEqual(spots(a, typed), spots(b, right))
        // 札で埋まっているとき
        var full = AskBrief()
        full.conditions.fix = a.conditions.fix
        full.picks = Self.rows.prefix(AskService.maxSources).map { .init(spot: $0, distanceKm: nil) }
        XCTAssertEqual(AskService.trimmed(full, text: typed).picks.count, AskService.maxSources)
        XCTAssertEqual(spots(full, typed), AskService.maxSources)
        // ほかに伝えることがあれば、その最後に足す
        XCTAssertEqual(AskBrief.now("兼六円の料金は？", spots: Self.rows, here: nil).about?.hasSuffix("質問の「兼六円」は「兼六園」の打ち間違いとみた。"), true)
    }

    // MARK: - 索引の控え

    /// 同時に頼まれても、同じ索引は1回だけ作る。待っている間に取り消されたら待たない
    func testIndexIsBuiltOnceForManyAtOnce() async throws {
        AskSpotIndexCache.reset()
        let rows = Self.rows, before = AskSpotIndexCache.builds
        await withTaskGroup(of: Int.self) { group in
            for _ in 0..<8 { group.addTask { AskSpotIndexCache.index(for: rows).names.count } }
            var counts = Set<Int>()
            for await n in group { counts.insert(n) }
            XCTAssertEqual(counts.count, 1)
        }
        XCTAssertEqual(AskSpotIndexCache.builds, before + 1)
        AskSpotIndexCache.reset()
        XCTAssertNil(AskSpotIndexCache.index(for: rows, isCancelled: { true }))
        XCTAssertEqual(AskSpotIndexCache.builds, before + 1, "取り消された回が索引を作った")
        let work = Task { () -> [OfficialSpot] in
            withUnsafeCurrentTask { $0?.cancel() }
            return SpotSuggest.closest(query: "兼六縁", spots: rows)
        }
        let stopped = await work.value
        XCTAssertTrue(stopped.isEmpty)
    }

    /// 「サクッと教えて」は短く答えてほしいだけで、かかる時間は聞いていない
    func testBriefAnswerIsNotAQuickVisit() {
        for q in ["京都の歴史をサクッと教えて", "桜の名所をサクッと3つ挙げて", "金閣寺ってどんな所かサクッと知りたい"] {
            let c = AskBrief.now(q, spots: Self.rows, here: nil).conditions
            XCTAssertFalse(c.gaps.contains(.duration), q)
            XCTAssertEqual(c.keywords, [], q)
        }
    }

    /// 台帳の名前の一部として本当にある言葉と、有名な所に似た本当にある寺は、替えない
    func testKeepsRealNamesThatLookLikeAnother() throws {
        let index = AskSpotIndex([
            try spot("a", "萬福寺", fame: 8), try spot("b", "万福寺庭園", fame: 3), try spot("c", "郷照寺（仏光山）", fame: 5), try spot("d", "佛光山佛陀記念館", fame: 5),
            try spot("e", "高徳院", fame: 9), try spot("f", "法隆寺", fame: 9), try spot("g", "清水寺", fame: 9),
        ])
        for q in ["万福寺に行きたい", "佛光山に行きたい", "光徳院に行きたい", "光徳院の五重塔", "宝隆寺に行きたい", "聖水寺に行きたい"] {
            XCTAssertNil(AskTypo.fix(q, index: index), q)
        }
        XCTAssertEqual(AskTypo.fix("清水時に行きたい", index: index)?.words.map(\.meant), ["清水寺"])
    }

    /// 台帳の並びを替えても、直り先が変わらない。別名より、打った字に近い物と正式な名前を先に
    func testTargetDoesNotDependOnOrder() throws {
        func row(_ json: String) throws -> OfficialSpot { try JSONDecoder.api.decode(OfficialSpot.self, from: Data(json.utf8)) }
        let rows = [
            try row(#"{"spotId":"a","slug":"a","name":"エディンバラ城","aliases":["エジンバラ城"],"stage":"published","fame":7}"#),
            try row(#"{"spotId":"b","slug":"b","name":"高台寺","aliases":["高臺寺","高台寺庭園"],"stage":"published","fame":7}"#),
            try row(#"{"spotId":"c","slug":"c","name":"バルパライソの歴史地区","aliases":["バルパライーソ","バルパライソ"],"stage":"published","fame":6,"region":{"country":"チリ","city":"バルパライソ"}}"#),
            try row(#"{"spotId":"d","slug":"d","name":"バルパライソの港","stage":"published","region":{"country":"チリ","city":"バルパライソ"}}"#),
        ]
        for order in [[0, 1, 2, 3], [3, 2, 1, 0], [2, 0, 3, 1]] {
            for _ in 0..<5 {
                // 辞書の並びは、作り直すたびに変わる
                let index = AskSpotIndex(order.map { rows[$0] })
                func meant(_ q: String) -> [String]? { AskTypo.fix(q, index: index)?.words.map(\.meant) }
                XCTAssertEqual(meant("エディンバラ場に行きたい"), ["エディンバラ城"])
                XCTAssertEqual(meant("高台時に行きたい"), ["高台寺"])
                XCTAssertEqual(meant("ヴァルパライソに行きたい"), ["バルパライソ"])
            }
        }
    }

    /// 同じ打ち間違いを2回書いても、1つと数える
    func testSameTypoTwiceIsOne() throws {
        let twice = try XCTUnwrap(fix("兼六円って何時から？兼六円の駐車場と美述館は？"))
        XCTAssertEqual(twice.words.map(\.meant), ["兼六園", "美術館"])
        XCTAssertEqual(twice.question, "兼六園って何時から？兼六園の駐車場と美術館は？")
    }

    /// 「清水時以外で」も、除く所を直して読む
    func testExcludedNameIsFixed() throws {
        let c = AskBrief.now("清水時以外で京都のお寺", spots: Self.rows, here: nil)
        XCTAssertEqual(c.conditions.fix?.words.map(\.meant), ["清水寺"])
        XCTAssertFalse(c.picks.contains { $0.spot.name == "清水寺" })
        XCTAssertFalse(c.picks.isEmpty)
    }

    /// 台帳が届く前の空の一覧で「もしかして」を引いても、作ってある索引を捨てない
    func testEmptyLedgerKeepsTheIndex() {
        _ = AskSpotIndexCache.index(for: Self.rows)
        let before = AskSpotIndexCache.builds
        XCTAssertTrue(SpotSuggest.closest(query: "兼六縁", spots: []).isEmpty)
        _ = AskSpotIndexCache.index(for: [])
        _ = AskSpotIndexCache.index(for: Self.rows)
        XCTAssertEqual(AskSpotIndexCache.builds, before)
    }

    // MARK: - 画面の1行

    /// 外してほしいと書かれた言葉で「探しました」と言わない
    func testHeadLineForTurnedDownWords() throws {
        func line(_ q: String) throws -> String? {
            let c = AskBrief.now(q, spots: Self.rows, here: nil).conditions
            return try XCTUnwrap(c.fix, q).headLine(for: AskAnswer(engine: .device), searched: true, conditions: c)
        }
        XCTAssertEqual(try line("水俗館じゃなくて動物園に行きたい"), L("「水族館」を除いて探しました", "Searched without \"水族館\""))
        XCTAssertEqual(try line("清水時はもう行ったから別の所"), L("「清水寺」を除いて探しました", "Searched without \"清水寺\""))
        XCTAssertEqual(try line("鍾乳胴じゃなくて美述館がいい"), L("「美術館」で探しました", "Searched for \"美術館\""))
        XCTAssertEqual(try line("水俗館に行きたい"), L("「水族館」で探しました", "Searched for \"水族館\""))
    }

    /// 正しい書き方の違いを、AI に「打ち間違い」と伝えない
    func testSpellingIsNotCalledATypo() throws {
        let index = AskSpotIndex([try spot("a", "関ケ原古戦場"), try spot("b", "関ケ原")])
        XCTAssertEqual(AskTypo.fix("関ヶ原に行きたい", index: index)?.about, "質問の「関ヶ原」は、観光スポットの情報では「関ケ原」と書く。")
        XCTAssertEqual(fix("兼六円に行きたい")?.about, "質問の「兼六円」は「兼六園」の打ち間違いとみた。")
    }

    /// 探していない回に「探しました」と言わない。AI も使えなかった回は、何も付けない
    func testHeadLineTellsTheTruth() throws {
        let one = try XCTUnwrap(fix("紫陽化の撮り方を教えて"))
        XCTAssertEqual(one.headLine(for: AskAnswer(engine: .device), searched: true, conditions: .init()), L("「紫陽花」で探しました", "Searched for \"紫陽花\""))
        XCTAssertEqual(one.headLine(for: AskAnswer(engine: .device), searched: false, conditions: .init()), L("「紫陽花」のこととして答えます", "Answering about \"紫陽花\""))
        XCTAssertNil(one.headLine(for: AskAnswer(engine: .table), searched: false, conditions: .init()))
        XCTAssertNil(one.headLine(for: AskAnswer(engine: .refused), searched: true, conditions: .init()))
        XCTAssertNil(one.headLine(for: AskAnswer(engine: .device, state: .failed), searched: true, conditions: .init()))
    }

    func testLine() throws {
        let one = try XCTUnwrap(fix("兼六円に行きたい"))
        func line(_ f: AskTypo.Fix) throws -> String { try XCTUnwrap(f.headLine(for: AskAnswer(engine: .device), searched: true, conditions: .init())) }
        XCTAssertEqual(try line(one), L("「兼六園」で探しました", "Searched for \"兼六園\""))
        let two = try XCTUnwrap(fix("兼六円の近くの美述館は？"))
        XCTAssertEqual(try line(two), L("「兼六園」「美術館」で探しました", "Searched for \"兼六園\", \"美術館\""))
        var a = AskAnswer(engine: .device, text: "朝の時間帯が静かです。")
        XCTAssertEqual(AskAnswerShape.withSearched(a, a.text), a.text)
        a.searchedFor = try line(one)
        XCTAssertEqual(AskAnswerShape.withSearched(a, a.text), try line(one) + "\n朝の時間帯が静かです。")
        XCTAssertEqual(AskAnswerShape.withSearched(a, nil), try line(one))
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
    func testSearchSuggestsTheKind() throws {
        XCTAssertEqual(Set(SpotSuggest.closest(query: "鍾乳胴", spots: Self.rows).map(\.name)), ["飛騨大鍾乳洞", "あぶくま洞"])
        // 「信楽 美術館」のような別名を持つ所があっても、その所だけにしない
        var alias = try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            #"{"spotId":"miho","slug":"miho","name":"ミホミュージアム","aliases":["信楽 美術館"],"category":"美術館","stage":"published","fame":5}"#.utf8))
        alias.isIndexOnly = true
        let museums = SpotSuggest.closest(query: "美述館", spots: [alias] + Self.rows)
        XCTAssertEqual(museums.count, SpotSuggest.limit)
        XCTAssertTrue(museums.allSatisfy { $0.category == "美術館" || $0.name.contains("美術館") }, "\(museums.map(\.name))")
        XCTAssertEqual(SpotSuggest.closest(query: "兼六縁", spots: Self.rows).first?.name, "兼六園")
        XCTAssertTrue(SpotSuggest.closest(query: "円通寺", spots: Self.rows).isEmpty)
    }
}
