import XCTest
@testable import JourneyPhoto

/// 「AI に聞く」の質問の読み方（2026-12-23・確かめ役の指摘の重い7件）。
/// どの試験も、読みを直した聞き方と、**似ているが読みを変えてはいけない聞き方**の両方を見る
final class AskReadingTests: XCTestCase {

    private func conditions(_ q: String, past: [AskConditions.Past] = []) throws -> AskConditions {
        let rows = AskSearchTests.indexRows(try AskSearchTests.fullRows())
        return AskConditions.resolve(q, past: past, index: AskSpotIndexCache.index(for: rows), spots: rows)
    }

    private func brief(_ q: String, past: [AskConditions.Past] = [], here: Photo.Coords? = nil) throws -> AskBrief {
        AskBrief.now(q, past: past, spots: try AskSearchTests.fullRows(), here: here)
    }

    private let kyoto = AskConditions.Past(question: "京都で紅葉がきれいな所は？", spotIds: ["a", "b"])
    private let tokyo = Photo.Coords(lat: 35.681, lng: 139.767)

    // MARK: - 「近くの観光スポットは？」（A0）

    /// 答えの下に毎回出す札。前の地名と見たいものを引き継がず、現在地の近くを出す
    func testNearbyChipIsANewQuestion() throws {
        for q in ["近くの観光スポットは？", "近所でおすすめの所は？", "この付近の観光スポットは？"] {
            let c = try conditions(q, past: [kyoto])
            XCTAssertTrue(c.near, q)
            XCTAssertNil(c.place, "前の地名を引き継いだ: \(q)")
            XCTAssertEqual(c.subjects.map(\.id), [], "前の見たいものを引き継いだ: \(q)")
        }
        XCTAssertEqual(try conditions("近くの温泉は？", past: [kyoto]).subjects.map(\.id), ["onsen"])
        XCTAssertNil(try conditions("近くの温泉は？", past: [kyoto]).place)
        let picks = try brief("近くの観光スポットは？", past: [kyoto], here: tokyo).picks
        XCTAssertGreaterThanOrEqual(picks.count, 4)
        XCTAssertTrue(picks.allSatisfy { ($0.distanceKm ?? 999) <= Double(AskLibrary.nearKm) })
    }

    /// 短くて「では」「なら」「だと」で終わる形は続き。「その近くは？」は前に出した所の近く
    func testShortNearbyFollowUpsKeepTheSubject() throws {
        let falls = AskConditions.Past(question: "滝が見たい", spotIds: ["a"])
        for q in ["近くでは？", "近くなら？", "この近くだと？"] {
            let c = try conditions(q, past: [falls])
            XCTAssertTrue(c.near, q)
            XCTAssertEqual(c.subjects.map(\.id), ["waterfall"], q)
        }
        let swapped = try conditions("近くでは？", past: [kyoto])
        XCTAssertNil(swapped.place, "現在地の近くを聞いたのに、京都の中だけにした")
        XCTAssertEqual(swapped.subjects.map(\.id), ["koyo"])
        for q in ["その近くは？", "そこの近くでおすすめは？", "そこの近くの温泉は？", "その周辺は？"] {
            let c = try conditions(q, past: [kyoto])
            XCTAssertEqual(c.named, .around, q)
            XCTAssertEqual(c.spotIds, ["a", "b"], q)
            XCTAssertFalse(c.near, q)
        }
        // 前も「近く」なら、「近くでほかには？」は同じ条件の続き
        let sunset = AskConditions.Past(question: "近くで夕日がきれいな所は？", spotIds: ["a"])
        let more = try conditions("近くでほかには？", past: [sunset])
        XCTAssertEqual(more.subjects.map(\.id), ["sunset"])
        XCTAssertEqual(more.excluded, ["a"])
    }

    // MARK: - 現在地が要るか（A1）

    func testNeedsLocationFollowsTheMergedConditions() async throws {
        let rows = AskSearchTests.indexRows(try AskSearchTests.fullRows())
        _ = AskSpotIndexCache.index(for: rows)
        let near = [AskConditions.Past(question: "近くで夕日がきれいな所は？", spotIds: ["a"])]
        for q in ["ほかには？", "子ども連れなら？"] {
            let needs = await AskBrief.needsLocation(q, past: near)
            XCTAssertTrue(needs, "引き継いだ「近く」で現在地を取らない: \(q)")
        }
        for q in ["この付近でおすすめの所は？", "駅のそばで夜景がきれいな所", "この近辺の公園"] {
            let needs = await AskBrief.needsLocation(q, past: [])
            XCTAssertTrue(needs, q)
        }
        // 「まわりたい」「おそば」「ひまわり」は近くではない。使い方の質問と、地名を替えた質問は現在地を使わない
        for (q, past) in [("金沢をゆっくりまわりたい", []), ("おいしいそばが食べられる所は？", []), ("ひまわり畑が見たい", []), ("兼六園の近くでほかに行く所", []),
                          ("京都のおすすめの所", []), ("ほかには？", [kyoto]), ("花の写真にタグを付けるには？", near), ("京都で紅葉がきれいな所は？", near)] as [(String, [AskConditions.Past])] {
            let needs = await AskBrief.needsLocation(q, past: past)
            XCTAssertFalse(needs, "要らない現在地を取る: \(q)")
        }
        XCTAssertFalse(try conditions("金沢をゆっくりまわりたい").near)
        XCTAssertFalse(try conditions("おいしいそばが食べられる所は？").near)
    }

    // MARK: - 使い方の質問（A2）

    func testHowToWithSubjectWordsDoesNotShowSpots() throws {
        for q in ["共同アルバムに家族を招待するには？", "人気の投稿を見るには？", "子供の写真を非公開にしたい", "花の写真にタグを付けるには？",
                  "花火の写真を投稿するには？", "夕日の写真を保存するには？", "京都の写真を非公開にするには？", "行きたい場所に京都の紅葉を保存するには？",
                  "家族と旅行プランを共有するには？", "近くの人とすれちがうには？"] {
            let b = try brief(q)
            XCTAssertFalse(b.wantsSpots, q)
            XCTAssertFalse(b.searches, "使い方の質問で探した（詳細を読みに行く）: \(q)")
            XCTAssertEqual(b.picks, [], q)
        }
    }

    func testPlaceQuestionsAreNotHowTo() throws {
        for q in ["家族で行ける所を教えて", "花がきれいなスポットは？", "子どもと行きたい場所を教えて", "金沢には何がある？", "温泉に入るには？", "滝を見に行くには？",
                  "紅葉狩りができる所は？", "投稿したくなる絶景の所", "京都の紅葉の地図を見せて"] {
            let b = try brief(q)
            XCTAssertTrue(b.wantsSpots, q)
            XCTAssertFalse(b.picks.isEmpty, q)
        }
    }

    // MARK: - 名前の書かれた所（A3・A4）

    func testQuestionsAboutANamedSpotShowThatSpot() throws {
        for (q, name) in [("清水寺で紅葉は見られる？", "清水寺"), ("兼六園の雪吊りはいつ見られる？", "兼六園"), ("竹田城跡は雲海が見える？", "竹田城跡"),
                          ("函館山から夜景は見える？", "函館山 山頂展望台"), ("兼六園の見所は？", "兼六園"), ("兼六園の見どころは？", "兼六園"),
                          ("東京スカイツリーの場所はどこ？", "東京スカイツリー"), ("清水寺に観光に行きたい", "清水寺"), ("姫路城に桜は咲く？", "姫路城"),
                          ("清水寺から夕日は見える？", "清水寺"), ("兼六園でおすすめの時間は？", "兼六園")] {
            let b = try brief(q)
            XCTAssertEqual(b.conditions.named, .itself, q)
            XCTAssertNil(b.conditions.viewOf, q)
            XCTAssertTrue(b.wantsSpots, q)
            XCTAssertEqual(b.picks.first?.spot.name, name, q)
        }
        // 所要時間、案内所は、すすめる札を出さず、その所の行を材料に渡す
        for (q, name) in [("伏見稲荷大社の所要時間は？", "伏見稲荷大社"), ("兼六園の案内所は何時まで？", "兼六園")] {
            let b = try brief(q)
            XCTAssertEqual(b.conditions.named, .itself, q)
            XCTAssertEqual(b.picks.map(\.spot.name), [name], q)
        }
    }

    func testViewsAndNeighborhoodsKeepTheirReading() throws {
        for q in ["富士山がきれいに見える所", "富士山を望む温泉", "富士山の見える温泉", "富士山と桜が一緒に撮れる所", "富士山が見えるホテル"] {
            XCTAssertEqual(try conditions(q).viewOf, "富士山", q)
        }
        XCTAssertEqual(try conditions("姫路城がきれいに撮れる所").viewOf, "姫路城")
        XCTAssertEqual(try conditions("東京スカイツリーを背景に撮れる所").viewOf, "東京スカイツリー")
        for q in ["兼六園の近くでほかに行く所", "兼六園の周辺", "兼六園のあたりで夜に行ける所", "兼六園の辺りは？", "兼六園のそばの美術館", "兼六園の周りの観光スポット",
                  "スカイツリーの近くでおすすめ", "兼六園でおすすめの所", "清水寺のあとに寄れる所", "清水寺に近い所"] {
            let c = try conditions(q)
            XCTAssertEqual(c.named, .around, q)
            XCTAssertNil(c.viewOf, q)
        }
    }

    // MARK: - 1字の漢字の言葉（A5）

    func testOneKanjiWordsDoNotMatchInsideOtherWords() throws {
        for (q, id) in [("梅雨の時期におすすめの観光スポットは？", "plum"), ("梅雨でも楽しめる所は？", "plum"), ("梅田でおすすめの所", "plum"),
                        ("金沢で海鮮丼が食べたい", "sea"), ("海外のおすすめの所", "sea"), ("花粉が少ない所", "flower"), ("花火がきれいな所", "flower"),
                        ("池袋でおすすめの所", "lake"), ("山形のおすすめの所", "mountain"), ("山口のおすすめの所", "mountain"), ("山梨のおすすめの所", "mountain"),
                        ("滝川でおすすめの所", "waterfall"), ("桜島が見たい", "sakura"), ("桜井でおすすめの所", "sakura"), ("橋本でおすすめの所", "bridge"),
                        ("島根のおすすめの所", "island"), ("城崎温泉のおすすめの所", "castle")] {
            XCTAssertFalse(try conditions(q).topics.contains { $0.id == id }, "\(q) を \(id) と読んだ")
        }
        XCTAssertNil(try conditions("桜島が見たい").season, "桜島を春と読んだ")
        XCTAssertEqual(try conditions("花火がきれいな所").subjects.map(\.id), ["fireworks"])
        XCTAssertEqual(try conditions("森林を歩ける所").subjects.map(\.id), ["forest"])
        XCTAssertEqual(try conditions("梅雨でも楽しめる所は？").topics.map(\.id), ["indoor"])
        XCTAssertEqual(try conditions("梅雨の時期におすすめの観光スポットは？").month, 6)
        XCTAssertFalse(try brief("金沢で海鮮丼が食べたい").wantsSpots, "食事の店を聞いた質問に、観光スポットの札を出す")
        // 探していた言葉は消さない（情報に無ければ「無い」と言う）
        XCTAssertEqual(try conditions("池袋でおすすめの所").keywords, ["池袋"])
    }

    func testOneKanjiWordsStillMatchOnTheirOwn() throws {
        for (q, id) in [("梅林がきれいな所", "plum"), ("梅の花が見られる所", "plum"), ("梅が見たい", "plum"), ("海沿いを歩ける所", "sea"), ("海が見える所", "sea"),
                        ("海辺の町", "sea"), ("海水浴ができる所", "sea"), ("花畑が見たい", "flowerfield"), ("花がきれいな所", "flower"), ("お花見したい", "sakura"),
                        ("山の上に行ける所", "mountain"), ("山に登りたい", "mountain"), ("滝巡りがしたい", "waterfall"), ("雪山が見たい", "snow"), ("寺社を巡りたい", "temple"),
                        ("島旅がしたい", "island"), ("京都の桜", "sakura")] {
            XCTAssertTrue(try conditions(q).topics.contains { $0.id == id }, "\(q) を \(id) と読まない")
        }
    }

    // MARK: - 「もっと詳しく」「それなら大阪は？」（A6）

    func testMoreDetailDoesNotAskForOtherSpots() throws {
        let shown = try brief("京都のおすすめの観光スポット").picks.map(\.spot.spotId)
        let past = [AskConditions.Past(question: "京都のおすすめの観光スポット", spotIds: shown)]
        for q in ["もっと詳しく教えて", "もっと知りたい", "詳しく教えて", "もう少し詳しく"] {
            let b = try brief(q, past: past)
            XCTAssertFalse(b.wantsSpots, "新しい札を出す: \(q)")
            XCTAssertTrue(Set(b.picks.map(\.spot.spotId)).isSubset(of: shown), "別の所を材料にした: \(q)")
        }
        for q in ["もっと教えて", "ほかには？", "ほかにある？", "もっとある？"] {
            let b = try brief(q, past: past)
            XCTAssertTrue(b.wantsSpots, q)
            XCTAssertFalse(b.picks.isEmpty, q)
            XCTAssertTrue(Set(b.picks.map(\.spot.spotId)).isDisjoint(with: shown), q)
            XCTAssertEqual(b.conditions.place?.area, .prefectures(["京都府"]), q)
        }
    }

    func testConjunctionsAreNotPointers() throws {
        let past = [AskConditions.Past(question: "東京の美術館を教えて", spotIds: ["a", "b"])]
        for q in ["それなら大阪は？", "それでは大阪は？", "それじゃ大阪は？", "それと大阪は？", "それから大阪は？"] {
            let c = try conditions(q, past: past)
            XCTAssertNil(c.only, q)
            XCTAssertEqual(c.place?.area, .prefectures(["大阪府"]), q)
            XCTAssertEqual(c.subjects.map(\.id), ["artmuseum"], q)
        }
        let north = try conditions("それより北海道の温泉を教えて", past: past)
        XCTAssertNil(north.only)
        XCTAssertEqual(north.place?.area, .prefectures(["北海道"]))
        XCTAssertEqual(north.subjects.map(\.id), ["onsen"])
        XCTAssertFalse(try brief("それをストーリーに載せるには？", past: past).wantsSpots)
        // 前に出した所を指す形は、そのまま
        for q in ["そこは無料？", "それはどこにある？", "そこは紅葉が見られる？", "そちらの駐車場は？"] {
            XCTAssertEqual(try conditions(q, past: past).only, ["a", "b"], q)
        }
        XCTAssertEqual(try conditions("2つ目をもっと詳しく教えて", past: past).only, ["b"])
    }

    // MARK: - 直しすぎを戻した所（2026-12-23・1回目の直しを読んだ確かめ役の指摘）

    /// 「そこ」があれば、地名や見たいものが書かれていても、前に出した所のこと
    func testPointersWinOverPlaceNames() throws {
        for q in ["そこは大阪から近い？", "そこは東京から遠い？", "そこ、紅葉は見られる？", "そこ夜景見える？", "それは京都にある？", "そこまで東京からどのくらい？"] {
            let c = try conditions(q, past: [kyoto])
            XCTAssertEqual(c.only, ["a", "b"], q)
        }
        for q in ["それなら大阪は？", "それで大阪は？", "そこじゃなくて大阪は？", "そこはもう行ったから大阪の紅葉を教えて", "そこもいいけど大阪なら？"] {
            let c = try conditions(q, past: [kyoto])
            XCTAssertNil(c.only, q)
            XCTAssertEqual(c.place?.area, .prefectures(["大阪府"]), q)
            XCTAssertEqual(c.subjects.map(\.id), ["koyo"], q)
        }
    }

    /// 「〜から近い？」「〜に近い駅は？」は、聞かれた所のこと
    func testCloseToIsAboutTheSpotUnlessPlacesAreWanted() throws {
        for q in ["兼六園は金沢駅から近い？", "兼六園に近い駐車場は？", "清水寺から近い駅は？", "兼六園は駅から近いですか？"] {
            XCTAssertEqual(try conditions(q).named, .itself, q)
        }
        XCTAssertTrue(try brief("兼六園は金沢駅から近い？").picks.contains { $0.spot.name == "兼六園" })
        for q in ["清水寺に近い所", "兼六園から近い観光スポットは？", "兼六園に一番近い温泉は？", "清水寺から近いおすすめの場所"] {
            XCTAssertEqual(try conditions(q).named, .around, q)
        }
    }

    func testViewsWithSomethingElse() throws {
        for q in ["東京スカイツリーと夜景が見える公園は？", "東京スカイツリーも見える公園は？", "東京スカイツリーまで見える展望台", "東京スカイツリーと海が見える温泉は？",
                  "東京スカイツリーも望める公園"] {
            let c = try conditions(q)
            XCTAssertEqual(c.viewOf, "東京スカイツリー", q)
            XCTAssertNil(c.named, q)
        }
        for q in ["兼六園と清水寺は紅葉が見られる？", "兼六園と清水寺で紅葉が見られる？", "兼六園でも紅葉は見られる？", "清水寺から夜景も見える？"] {
            let c = try conditions(q)
            XCTAssertNil(c.viewOf, q)
            XCTAssertEqual(c.named, .itself, q)
        }
    }

    /// 投稿やストーリーの言葉があっても、場所を探していれば探す
    func testLookingForPlacesToPostIsNotHowTo() throws {
        for q in ["京都で写真を投稿するならどこがいい？", "プロフィールの写真に使える海はどこ？", "ストーリー映えする京都の紅葉は？", "富士山と桜を一緒に写真に入れるにはどこがいい？",
                  "ストーリーに使える京都の夜景は？"] {
            XCTAssertFalse(AskQuery.asksHowToUse(q), q)
            XCTAssertTrue(try brief(q).wantsSpots, q)
        }
        for q in ["下書きはどこ？", "通知はどこで設定する？", "投稿した写真はどこ？", "どこからストーリーを投稿する？", "公開範囲はどこで変える？", "フォロワーはどこで見られる？",
                  "ストーリーに使える曲は？", "ストーリーの保存はどこ？", "京都の写真のタグはどこで編集する？", "プロフィールの使い方", "人気の投稿"] {
            XCTAssertTrue(AskQuery.asksHowToUse(q), q)
            XCTAssertFalse(try brief(q).wantsSpots, q)
        }
    }

    /// 「もっと詳しく教えて」は、直前の答えの説明。もっと前に出した札の所ではない
    func testMoreDetailFollowsTheLastAnswer() throws {
        let garden = AskConditions.Past(question: "兼六園の歴史は？", spotIds: [])
        let id = try XCTUnwrap(try AskSearchTests.fullRows().first { $0.name == "兼六園" }).spotId
        for q in ["もっと詳しく教えて", "もっと知りたい", "それをもっと詳しく教えて", "そこは無料？"] {
            XCTAssertEqual(try conditions(q, past: [kyoto, garden]).only, [id], q)
        }
        let twice = AskConditions.Past(question: "もっと詳しく教えて", spotIds: [])
        XCTAssertEqual(try conditions("もっと詳しく教えて", past: [kyoto, garden, twice]).only, [id])
        XCTAssertEqual(try conditions("もっと詳しく教えて", past: [garden, kyoto]).only, ["a", "b"])
        for text in ["共同アルバムに招待するには？", "夕日をきれいに撮るコツは？"] {
            let c = try conditions("もっと詳しく教えて", past: [kyoto, .init(question: text, spotIds: [])])
            XCTAssertFalse(c.explains, text)
            XCTAssertNil(c.only, text)
        }
        // 番号と「そこ」は、間に使い方の質問を挟んでも、前に出した札
        let album = AskConditions.Past(question: "共同アルバムに招待するには？", spotIds: [])
        XCTAssertEqual(try conditions("2つ目の駐車場は？", past: [kyoto, album]).only, ["b"])
        XCTAssertEqual(try conditions("そこは無料？", past: [kyoto, album]).only, ["a", "b"])
    }

    func testShortNearbyFollowUpsKeepTheView() throws {
        let fuji = try conditions("近くなら？", past: [.init(question: "富士山が見える所は？", spotIds: ["a"])])
        XCTAssertTrue(fuji.near)
        XCTAssertEqual(fuji.viewOf, "富士山")
        let tower = try conditions("近くでは？", past: [.init(question: "東京スカイツリーが見える公園", spotIds: ["a"])])
        XCTAssertEqual(tower.viewOf, "東京スカイツリー")
        XCTAssertEqual(tower.spotIds.count, 1)
        XCTAssertNil(tower.named)
        XCTAssertEqual(tower.subjects.map(\.id), ["park"])
        XCTAssertNil(try conditions("近くの観光スポットは？", past: [.init(question: "富士山が見える所は？", spotIds: ["a"])]).viewOf)
    }

    /// ひらがなの「まわり」「そば」: 「を」が続く形と、所の名前や駅のすぐ後ろも近く
    func testHiraganaNeighborhoods() throws {
        for q in ["兼六園のまわりを散歩したい", "兼六園まわりの観光スポットは？", "金沢駅まわりの観光スポットは？", "兼六園そばの美術館は？", "兼六園のそばを歩きたい"] {
            XCTAssertEqual(try conditions(q).named, .around, q)
            XCTAssertTrue(try brief(q).wantsSpots, q)
        }
        XCTAssertTrue(try conditions("このまわりを歩きたい").near)
        XCTAssertTrue(try conditions("駅まわりでおすすめの所").near)
        for q in ["おすすめのそばを食べたい", "金沢のそばを食べたい", "京都のお寺のまわり方", "金沢をまわりたい", "見てまわりたい", "お寺まわりがしたい", "ひまわり畑"] {
            XCTAssertFalse(try conditions(q).near, q)
        }
        XCTAssertEqual(try conditions("兼六園そばを食べたい").named, .itself)
    }

    func testHighlightsAreAboutTheSpot() throws {
        for q in ["兼六園の一番の見所は？", "兼六園の紅葉の見所は？", "兼六園でおすすめの見所は？", "兼六園でおすすめの見どころは？", "兼六園のトイレの場所は？", "兼六園の入口の場所を教えて"] {
            XCTAssertEqual(try conditions(q).named, .itself, q)
        }
        for q in ["兼六園でおすすめの場所は？", "兼六園のあたりの見所は？", "兼六園の近くの見所は？", "兼六園で夜に行ける所"] {
            XCTAssertEqual(try conditions(q).named, .around, q)
        }
    }
}

/// 続きの質問が、手順（`AskEngine`）を通って現在地と札に届く所
@MainActor
final class AskReadingEngineTests: XCTestCase {

    private final class Seen: @unchecked Sendable {
        var needsLocation: [Bool] = []
        var needed = 0
    }

    private func setUpEngine(signedIn: Bool = false, answer: String = "合う所です。") throws -> (AskEngine, AskEngine.Backend, Seen) {
        let full = try AskSearchTests.fullRows()
        let rows = AskSearchTests.indexRows(full), details = AskSearchTests.details(full)
        AskSpotIndexCache.reset()
        _ = AskSpotIndexCache.index(for: rows)
        let seen = Seen()
        let usage = AskUsage(tier: "pro", kind: "ask", day: .init(used: 1, limit: 20, remaining: 19),
                             month: .init(used: 1, limit: 300, remaining: 299), serverAllowed: true)
        var b = AskEngine.Backend(
            signedIn: { signedIn }, offline: { false }, deviceAI: { false },
            library: { near in
                seen.needsLocation.append(near)
                return AskLibrary(spots: rows, photos: [], here: near ? .init(lat: 35.681, lng: 139.767) : nil)
            },
            reserve: { _, _ in usage },
            serverAsk: { _, _, _ in .init(answer: answer, general: false) },
            deviceAsk: { _, _, _ in nil }, details: { $0 }, userId: { "u1" })
        b.enrich = { all, needed in
            seen.needed += 1
            let shards = Set(needed.compactMap(\.shard))
            return all.map { r in r.shard.map(shards.contains) == true ? details[r.spotId].map(r.merged) ?? r : r }
        }
        return (AskEngine(history: AskHistoryStore(defaults: UserDefaults(suiteName: "AskReadingEngineTests.\(UUID().uuidString)")!)), b, seen)
    }

    /// 「近くで夕日」→「ほかには？」でも現在地を取り、距離を出す
    func testFollowUpsUseTheLocation() async throws {
        let (e, b, seen) = try setUpEngine()
        await e.start("近くの公園は？", backend: b)
        let first = Set(e.thread.last?.answer.spotIds ?? [])
        XCTAssertFalse(first.isEmpty)
        await e.followUp("子ども連れなら？", backend: b)
        XCTAssertEqual(seen.needsLocation, [true, true])
        let a = try XCTUnwrap(e.thread.last?.answer)
        XCTAssertFalse(a.spotIds.isEmpty)
        XCTAssertEqual(a.distances.count, a.spotIds.count, "現在地からの距離が無い")
        XCTAssertFalse(a.note?.contains(AskText.noLocationLine) ?? false, a.note ?? "")
        await e.followUp("ほかには？", backend: b)
        XCTAssertEqual(seen.needsLocation, [true, true, true])
    }

    /// 話題の言葉入りの使い方の質問は、使い方の頁で答える。詳細も現在地も読まない
    func testHowToWithSubjectWordsAnswersFromHelp() async throws {
        let (e, b, seen) = try setUpEngine()
        await e.start("共同アルバムに家族を招待するには？", backend: b)
        let a = try XCTUnwrap(e.thread.last?.answer)
        XCTAssertTrue(a.spotIds.isEmpty)
        XCTAssertTrue(a.text.contains("招待リンクを作る"), a.text)
        XCTAssertEqual(seen.needed, 0)
        XCTAssertEqual(seen.needsLocation, [false])
    }

    /// 「もっと詳しく教えて」: 札は出さず、AI を使わない回は前に出した所の案内の文を出す
    func testMoreDetailExplainsTheShownSpots() async throws {
        let (e, b, _) = try setUpEngine()
        await e.start("兼六園に行きたい", backend: b)
        XCTAssertEqual(e.thread.last?.answer.spotIds.count, 1)
        await e.followUp("もっと詳しく教えて", backend: b)
        let table = try XCTUnwrap(e.thread.last?.answer)
        XCTAssertTrue(table.spotIds.isEmpty, "同じ札をまた出した")
        XCTAssertTrue(table.text.contains("兼六園"), table.text)
        XCTAssertNotEqual(table.text, AskText.unansweredLine)
        // サーバーの AI の回も札を足さず、文をそのまま出す
        let (ai, b2, _) = try setUpEngine(signedIn: true, answer: "園内には池と築山があります。")
        await ai.start("京都のおすすめの観光スポット", backend: b2)
        await ai.followUp("もっと詳しく教えて", backend: b2)
        let a = try XCTUnwrap(ai.thread.last?.answer)
        XCTAssertTrue(a.spotIds.isEmpty, "新しい札を出した")
        XCTAssertEqual(a.text, "園内には池と築山があります。")
        // 前に出した所が無ければ、今までの1行
        let (none, b3, _) = try setUpEngine()
        await none.start("夕日をきれいに撮るコツは？", backend: b3)
        await none.followUp("もっと詳しく教えて", backend: b3)
        XCTAssertEqual(none.thread.last?.answer.text, AskText.unansweredLine)
    }
}
