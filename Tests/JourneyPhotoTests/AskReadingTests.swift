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

    // MARK: - 細かいもの（2026-12-23・指摘の [7]〜[14]）

    /// 条件の無い質問を挟んでも、5問より前でも、前の地名と見たいものを忘れない
    func testConditionsSurviveOtherQuestions() throws {
        let parking = AskConditions.Past(question: "駐車場はある？", spotIds: [])
        for between in [[parking], [.init(question: "そこは無料？", spotIds: ["a", "b"])], [.init(question: "そこは雪が見られる？", spotIds: ["a", "b"])],
                        [.init(question: "清水寺の料金は？", spotIds: [])], [.init(question: "冬の服装は？", spotIds: [])],
                        [parking, .init(question: "トイレはある？", spotIds: []), .init(question: "もっと詳しく教えて", spotIds: []), parking, .init(question: "何時まで？", spotIds: [])]] {
            let label = between.map(\.question).joined(separator: " → ")
            let more = try conditions("ほかには？", past: [kyoto] + between)
            XCTAssertEqual(more.place?.area, .prefectures(["京都府"]), label)
            XCTAssertEqual(more.subjects.map(\.id), ["koyo"], label)
            XCTAssertNil(more.season == .winter ? "冬" : nil, label)
            XCTAssertEqual(more.excluded, ["a", "b"], label)
        }
        let many = (0..<6).map { AskConditions.Past(question: "ほかには？", spotIds: ["m\($0)"]) }
        let late = try conditions("ほかには？", past: [kyoto] + many)
        XCTAssertEqual(late.subjects.map(\.id), ["koyo"])
        XCTAssertEqual(late.excluded.count, 8, "前に出した所をまた出す")
        // 新しく探した質問のあとは、そちらの条件。地名だけ替えた天気の質問は、その地名
        for (q, area) in [("沖縄で海がきれいな所", "沖縄県"), ("大阪なら？", "大阪府"), ("明日の大阪は晴れる？", "大阪府")] {
            XCTAssertEqual(try conditions("ほかには？", past: [kyoto, .init(question: q, spotIds: ["c"])]).place?.area, .prefectures([area]), q)
        }
        XCTAssertNil(try conditions("ほかには？", past: [kyoto, .init(question: "おすすめの観光スポット教えて", spotIds: ["c"])]).place)
    }

    func testRainAndTimeOfDay() throws {
        for q in ["雨が降っても楽しめる所は？", "雨の時に行ける所", "雨のときのおすすめは？", "雨ならどこがいい？", "雨の日でも楽しめる所", "雨が降ったらどこがいい？", "雨降りでも行ける所"] {
            let c = try conditions(q)
            XCTAssertEqual(c.topics.map(\.id), ["indoor"], q)
            XCTAssertFalse(c.gaps.contains(.weather), q)
            XCTAssertEqual(c.keywords, [], q)
            XCTAssertTrue(try brief(q).wantsSpots, q)
        }
        for q in ["明日は雨が降りますか？", "明日の金沢は晴れる？", "今週末は雨が降る？"] {
            let c = try conditions(q)
            XCTAssertTrue(c.gaps.contains(.weather), q)
            XCTAssertFalse(c.topics.contains { $0.id == "indoor" }, q)
        }
        for q in ["兼六園は何時に行くのがおすすめ？", "兼六園は何時に行くのがいい？", "兼六園は何時ごろがおすすめ？"] {
            let b = try brief(q)
            XCTAssertFalse(b.conditions.gaps.contains(.hours), q)
            XCTAssertEqual(b.conditions.keywords, [], q)
            XCTAssertEqual(b.picks.map(\.spot.name), ["兼六園"], q)
            XCTAssertNil(b.userNote, q)
        }
        for q in ["兼六園は何時に開く？", "兼六園は何時に開園しますか？", "兼六園は何時まで？", "兼六園は何時に閉まる？", "兼六園は何時から開いてる？", "兼六園は何時に終わる？"] {
            XCTAssertTrue(try conditions(q).gaps.contains(.hours), q)
        }
    }

    /// 「〜以外」は、その地名や見たいものを外す
    func testExceptLeavesThemOut() throws {
        let tokyoOut = try brief("東京以外で夜景がきれいな所")
        XCTAssertNil(tokyoOut.conditions.place)
        XCTAssertFalse(tokyoOut.picks.isEmpty)
        XCTAssertFalse(tokyoOut.picks.contains { $0.spot.region?.prefecture == "東京都" })
        XCTAssertFalse(tokyoOut.chipLabels.contains("東京都"))
        XCTAssertTrue(tokyoOut.chipLabels.contains("東京都以外"), "\(tokyoOut.chipLabels)")
        let kyotoOut = try brief("京都でお寺以外のおすすめは？")
        XCTAssertEqual(kyotoOut.conditions.place?.area, .prefectures(["京都府"]))
        XCTAssertEqual(kyotoOut.conditions.subjects, [])
        XCTAssertFalse(kyotoOut.picks.isEmpty)
        XCTAssertFalse(kyotoOut.picks.contains { ["清水寺", "明月院"].contains($0.spot.name) || $0.spot.name.hasSuffix("寺") }, "\(kyotoOut.picks.map(\.spot.name))")
        let two = try brief("東京と神奈川以外で夜景がきれいな所")
        XCTAssertFalse(two.picks.isEmpty)
        XCTAssertFalse(two.picks.contains { ["東京都", "神奈川県"].contains($0.spot.region?.prefecture) })
        let kanto = try brief("関東で東京以外のおすすめの所")
        XCTAssertFalse(kanto.picks.isEmpty)
        XCTAssertFalse(kanto.picks.contains { $0.spot.region?.prefecture == "東京都" })
        XCTAssertEqual(kanto.conditions.place?.label, "関東")
        XCTAssertFalse(try brief("兼六園以外で金沢のおすすめは？").picks.contains { $0.spot.name == "兼六園" })
        // 続きの質問: 地名を外し、見たいものは引き継ぐ。「それ以外は？」は、今までどおり別の所
        let follow = try brief("京都以外では？", past: [kyoto])
        XCTAssertNil(follow.conditions.place)
        XCTAssertEqual(follow.conditions.subjects.map(\.id), ["koyo"])
        XCTAssertFalse(follow.picks.contains { $0.spot.region?.prefecture == "京都府" })
        let again = try brief("ほかには？", past: [kyoto, .init(question: "京都以外では？", spotIds: ["c"])])
        XCTAssertFalse(again.picks.isEmpty)
        XCTAssertFalse(again.picks.contains { $0.spot.region?.prefecture == "京都府" })
        let rest = try conditions("それ以外は？", past: [kyoto])
        XCTAssertEqual(rest.excluded, ["a", "b"])
        XCTAssertEqual(rest.place?.area, .prefectures(["京都府"]))
        let temple = try conditions("お寺以外は？", past: [.init(question: "京都のお寺", spotIds: ["a"])])
        XCTAssertEqual(temple.place?.area, .prefectures(["京都府"]))
        XCTAssertEqual(temple.subjects, [])
    }

    /// 県と、別の県の市を並べたら両方。「岐阜の高山」は今までどおり狭い方
    func testPrefectureAndCityElsewhere() throws {
        for q in ["東京と横浜でデートにおすすめの所", "横浜と東京でデートにおすすめの所"] {
            let b = try brief(q)
            let label = try XCTUnwrap(b.conditions.place?.label)
            XCTAssertTrue(label.contains("東京都") && label.contains("横浜"), label)
            XCTAssertTrue(b.picks.contains { $0.spot.region?.prefecture == "東京都" }, q)
            XCTAssertTrue(b.picks.contains { $0.spot.region?.city?.contains("横浜") ?? false }, q)
            XCTAssertTrue(b.picks.allSatisfy { $0.spot.region?.prefecture == "東京都" || $0.spot.region?.city?.contains("横浜") ?? false }, q)
        }
        let three = try brief("京都と金沢と大阪のおすすめ")
        XCTAssertEqual(Set(three.picks.compactMap { $0.spot.region?.prefecture }), ["京都府", "石川県", "大阪府"])
        let kobe = [try AskSamples.spot("port", name: "ポートタワー", prefecture: "兵庫県", city: "神戸市中央区", lat: 34.68, lng: 135.18),
                    try AskSamples.spot("himeji", name: "姫路の丘", prefecture: "兵庫県", city: "姫路市", lat: 34.83, lng: 134.69),
                    try AskSamples.spot("umeda", name: "梅田の空", prefecture: "大阪府", city: "大阪市北区", lat: 34.70, lng: 135.49)]
        XCTAssertEqual(Set(AskBrief.now("大阪と神戸のおすすめ", spots: kobe, here: nil).picks.map(\.spot.name)), ["ポートタワー", "梅田の空"])
        XCTAssertEqual(Set(try brief("岐阜の高山でおすすめ").picks.compactMap { $0.spot.region?.prefecture }), ["岐阜県"])
    }

    /// 英字の言葉は、大文字と小文字、全角と半角を分けずに当て、打った字のまま出す
    func testLatinWordsMatchAndKeepTheirCase() throws {
        let rows = [try AskSamples.spot("sl", name: "山の駅", prefecture: "静岡県", city: "島田市", lat: 34.8, lng: 138.1, summary: "川沿いをSLが走ります。"),
                    try AskSamples.spot("usj", name: "ＵＳＪ", prefecture: "大阪府", city: "大阪市此花区", lat: 34.66, lng: 135.43, summary: "映画の公園です。"),
                    try AskSamples.spot("bay", name: "湾の公園", prefecture: "大阪府", city: "大阪市港区", lat: 34.65, lng: 135.44, summary: "Island Parkの隣で、USJが見えます。")]
        for q in ["SLが撮れる所は？", "ＳＬが撮れる所は？", "slが撮れる所は？"] {
            XCTAssertEqual(AskBrief.now(q, spots: rows, here: nil).picks.map(\.spot.name), ["山の駅"], q)
        }
        let near = AskBrief.now("USJの近くでおすすめの所", spots: rows, here: nil)
        XCTAssertEqual(near.conditions.spotName, "USJ")
        XCTAssertEqual(near.picks.map(\.spot.name), ["湾の公園"])
        let view = AskBrief.now("USJが見える所", spots: rows, here: nil)
        XCTAssertEqual(view.conditions.viewOf, "USJ")
        XCTAssertEqual(view.picks.map(\.spot.name), ["湾の公園"])
        let none = AskBrief.now("JRが撮れる所は？", spots: rows, here: nil)
        XCTAssertEqual(none.missing, ["JR"])
        XCTAssertTrue(none.emptyReason.contains("JR"), none.emptyReason)
        XCTAssertEqual(AskBrief.now("SLが撮れる所は？", spots: rows, here: nil).chipLabels, ["SLが見える"])
    }

    func testRelaxedPhraseIsPlainJapanese() throws {
        XCTAssertEqual(try conditions("沖縄で棚田が見たい").relaxedPhrase, "沖縄県のおすすめの所")
        XCTAssertEqual(try conditions("近くで京都の棚田が見たい").relaxedPhrase, "京都府で棚田に向く所", "「近くで」と地名を並べた")
        XCTAssertEqual(try conditions("近くで棚田が見たい").relaxedPhrase, "近くのおすすめの所")
        XCTAssertEqual(try conditions("沖縄で冬に雪景色が見られる所").relaxedPhrase, "沖縄県で冬に向く所")
        // 押した文も、同じ条件に読める
        XCTAssertEqual(try conditions("沖縄県のおすすめの所").place?.area, .prefectures(["沖縄県"]))
        XCTAssertTrue(try conditions("近くのおすすめの所").near)
        XCTAssertNil(try conditions("東京以外で棚田が見たい").relaxedPhrase.flatMap { try? conditions($0) }?.place, "外した東京を探す言い替えにした")
    }

    // MARK: - 2回目の直しを読んだ確かめ役の指摘（2026-12-23）

    /// 「◯◯から近い見どころは？」は、近くの別の所
    func testHighlightsCloseToASpotAreNearby() throws {
        for q in ["清水寺から近い見どころは？", "兼六園に近い見所は？", "兼六園から近い紅葉の見所は？", "兼六園に一番近い見処は？"] {
            let c = try conditions(q)
            XCTAssertEqual(c.named, .around, q)
        }
        XCTAssertFalse(try brief("兼六園から近い見どころは？").picks.contains { $0.spot.name == "兼六園" })
        for q in ["兼六園の見所は？", "兼六園でおすすめの見どころは？", "兼六園は駅から近い？", "兼六園に近い駅は？"] {
            XCTAssertEqual(try conditions(q).named, .itself, q)
        }
    }

    /// 2つの所を並べて時期を聞く質問は、どちらもその所のこと
    func testTwoSpotsAndASeasonAreNotAView() throws {
        for q in ["清水寺と兼六園の紅葉が見られる時期は？", "兼六園と清水寺の桜が見られるのはいつ？", "清水寺と兼六園の紅葉が見える時期は？"] {
            let c = try conditions(q)
            XCTAssertNil(c.viewOf, q)
            XCTAssertEqual(c.named, .itself, q)
            XCTAssertEqual(c.spotIds.count, 2, q)
        }
        // 台帳に無い名前（金沢城）と並べても
        XCTAssertNil(try conditions("兼六園と金沢城の桜が見られるのはいつ？").viewOf)
        XCTAssertTrue(try brief("兼六園と金沢城の桜が見られるのはいつ？").picks.contains { $0.spot.name == "兼六園" })
        for q in ["東京スカイツリーと海が見られる公園は？", "東京スカイツリーと夜景が見えるのはどこ？", "東京スカイツリーと桜が撮れる所"] {
            XCTAssertEqual(try conditions(q).viewOf, "東京スカイツリー", q)
        }
    }

    /// 「2つ目の駐車場は？」を挟んでも、最初に出した所を出し直さない
    func testOthersLeaveOutEverythingShown() throws {
        let first = AskConditions.Past(question: "京都で紅葉がきれいな所は？", spotIds: ["a", "b", "c"])
        for q in ["2つ目の駐車場は？", "最後のは無料？", "1つ目に行きたい"] {
            let id = q.hasPrefix("2") ? "b" : q.hasPrefix("最") ? "c" : "a"
            let c = try conditions("ほかには？", past: [first, .init(question: q, spotIds: [id])])
            XCTAssertEqual(c.excluded, ["a", "b", "c"], q)
            // 番号は、最後に出した札の順
            XCTAssertEqual(try conditions("1つ目は？", past: [first, .init(question: q, spotIds: [id])]).only, [id], q)
        }
        // 新しく探した質問のあとは、その答えの所だけ
        let osaka = AskConditions.Past(question: "大阪の美術館を教えて", spotIds: ["d", "e"])
        XCTAssertEqual(try conditions("ほかには？", past: [first, osaka]).excluded, ["d", "e"])
    }

    /// 名前の書かれた所のことを聞いても、前の地名を忘れない
    func testAskingAboutANamedSpotKeepsTheConditions() throws {
        for q in ["清水寺で紅葉は見られる？", "清水寺に行きたい", "清水寺から夕日は見える？"] {
            let c = try conditions("ほかには？", past: [kyoto, .init(question: q, spotIds: ["k"])])
            XCTAssertEqual(c.place?.area, .prefectures(["京都府"]), q)
            XCTAssertEqual(c.subjects.map(\.id), ["koyo"], q)
            XCTAssertEqual(c.excluded, ["a", "b", "k"], q)
        }
        // 地名も書いてあれば、次からその地名。近くを探した質問は、その近く
        XCTAssertEqual(try conditions("ほかには？", past: [kyoto, .init(question: "金沢の兼六園に行きたい", spotIds: ["k"])]).place?.label, "金沢市")
        XCTAssertEqual(try conditions("ほかには？", past: [kyoto, .init(question: "兼六園の近くでほかに行く所", spotIds: ["k"])]).named, .around)
    }

    /// 「そこ」があっても、新しい地名で別の所を探していれば、前に出した所だけに絞らない
    func testPointersGiveWayToANewSearch() throws {
        for q in ["そこはやめて大阪の夜景がきれいな所を教えて", "そこに行ったあと大阪で夜景が見たい", "そこより大阪の夜景がきれいな所がいい", "そこから大阪に行くのでおすすめの温泉を教えて",
                  "そこのあとに行ける大阪のおすすめの所は？"] {
            let c = try conditions(q, past: [kyoto])
            XCTAssertNil(c.only, q)
            XCTAssertEqual(c.place?.area, .prefectures(["大阪府"]), q)
            XCTAssertFalse(c.subjects.contains { $0.id == "koyo" } && c.subjects.count > 1, q)
        }
        for q in ["そこは大阪から近い？", "そこへの大阪からの行き方を教えて", "そこは大阪の夜景も見える？", "そこは京都で有名な所？", "そこに大阪から行きたい", "そこは京都のどこ？",
                  "そこの紅葉の見頃を教えて"] {
            XCTAssertEqual(try conditions(q, past: [kyoto]).only, ["a", "b"], q)
        }
    }

    /// 県と別の県の市を両方にするのは、並べて書いたときだけ
    func testPlacesJoinOnlyWhenListed() throws {
        let rows = [try AskSamples.spot("gion", name: "祇園の道", prefecture: "京都府", city: "京都市東山区", lat: 35.0, lng: 135.77),
                    try AskSamples.spot("shirakawa", name: "帰雲の山", prefecture: "岐阜県", city: "大野郡白川村", lat: 36.2, lng: 136.9),
                    try AskSamples.spot("nikko", name: "日光の橋", prefecture: "栃木県", city: "日光市", lat: 36.75, lng: 139.6),
                    try AskSamples.spot("hamamatsu", name: "浜の丘", prefecture: "静岡県", city: "浜松市中央区", lat: 34.7, lng: 137.7),
                    try AskSamples.spot("tokyo", name: "都の公園", prefecture: "東京都", city: "港区", lat: 35.65, lng: 139.75)]
        func area(_ q: String) -> AskPlace? { AskBrief.now(q, spots: rows, here: nil).conditions.place }
        for (q, name) in [("京都の祇園白川で冬におすすめの所", "京都府"), ("京都で日光が差し込む竹林は？", "京都府"), ("東京で浜松町あたりの夜景がきれいな所", "東京都")] {
            XCTAssertEqual(area(q)?.area, .prefectures([name]), q)
            XCTAssertEqual(area(q)?.label, name, q)
        }
        for q in ["京都と日光のおすすめの所", "京都や日光でおすすめの所", "京都、日光のおすすめの所", "京都か日光でおすすめの所", "京都とか日光でおすすめの所", "日光または京都のおすすめの所"] {
            let label = area(q)?.label ?? ""
            XCTAssertTrue(label.contains("京都府") && label.contains("日光"), "\(q) \(label)")
        }
        XCTAssertNil(area("浜松町でおすすめの所"), "浜松町を浜松市と読んだ")
        XCTAssertNotNil(area("浜松でおすすめの所"))
        XCTAssertEqual(try conditions("高山町並みがきれいな所").place?.label, "高山市")
    }

    /// 「夜景以外」は、夜の案内があるだけの所を外さない
    func testExceptTopicsLookAtTheSpotItself() throws {
        let hakodate = try brief("函館で夜景以外のおすすめは？").picks.map(\.spot.name)
        XCTAssertTrue(hakodate.contains("五稜郭"), "\(hakodate)")
        XCTAssertFalse(hakodate.contains("函館山 山頂展望台"), "夜景の名所と書いてある所が残った")
        let tokyoPicks = AskSearch.candidates(try AskSearchTests.fullRows(), try conditions("東京で夜景以外のおすすめは？"), here: nil).map(\.spot.name)
        for name in ["浅草寺", "六義園", "千鳥ヶ淵"] { XCTAssertTrue(tokyoPicks.contains(name), name) }
        XCTAssertFalse(try brief("京都で朝日以外の朝の景色").picks.isEmpty)
        XCTAssertFalse(try brief("東京で美術館以外のおすすめは？").picks.contains { $0.spot.category == "美術館" })
    }

    func testRainInOrdinaryWords() throws {
        for q in ["雨が降っていても楽しめる所は？", "雨が降っている時に行ける所は？", "京都で雨が降りそうな日に行ける所は？", "雨が降ってても楽しめる所", "雨が降っているときのおすすめは？",
                  "雨が降る時に行ける所", "雨が降りそうなときに行ける所は？", "雨が降ってきたらどこがいい？", "雨が降れば どこがいい？"] {
            let c = try conditions(q)
            XCTAssertEqual(c.topics.map(\.id), ["indoor"], q)
            XCTAssertFalse(c.gaps.contains(.weather), q)
            XCTAssertEqual(c.keywords, [], q)
            XCTAssertNil(c.season, q)
        }
        for q in ["明日は雨が降りそう？", "今週は雨が降る時間はある？", "京都はいま雨が降っている？", "雨が降るのはいつ？"] {
            let c = try conditions(q)
            XCTAssertTrue(c.gaps.contains(.weather), q)
            XCTAssertFalse(c.topics.contains { $0.id == "indoor" }, q)
        }
    }

    /// 0件のときの言い替えは、「〜以外」も言う。押した文は同じ条件に読める
    func testRelaxedPhraseKeepsTheExcept() throws {
        XCTAssertEqual(try conditions("東京のお寺以外で棚田が見たい").relaxedPhrase, "東京都でお寺以外のおすすめの所")
        XCTAssertEqual(try conditions("関東で東京以外の棚田が見たい").relaxedPhrase, "関東で東京都以外のおすすめの所")
        XCTAssertEqual(try conditions("東京以外で棚田が見たい").relaxedPhrase, "東京都以外でおすすめの所")
        for q in ["東京のお寺以外で棚田が見たい", "関東で東京以外の棚田が見たい", "東京以外で棚田が見たい", "関東で東京以外の冬の棚田が見たい", "近くでお寺以外の棚田が見たい", "お寺以外で冬の棚田が見たい"] {
            let c = try conditions(q)
            let again = try conditions(try XCTUnwrap(c.relaxedPhrase, q))
            XCTAssertEqual(again.place, c.place, q)
            XCTAssertEqual(again.notPlaces, c.notPlaces, q)
            XCTAssertEqual(again.notTopics, c.notTopics, q)
            XCTAssertEqual(again.near, c.near, q)
        }
    }

    /// 寺の名前のすぐ後ろの「そば」が食べ物のとき
    func testNoodlesAfterATempleName() throws {
        for q in ["永源寺そばはどこで食べられる？", "永源寺そばがおいしい店は？", "永源寺そばのうまい所は？"] {
            XCTAssertNotEqual(try conditions(q).named, .around, q)
        }
        for q in ["兼六園そばの美術館は？", "兼六園そばでおすすめの所"] {
            XCTAssertEqual(try conditions(q).named, .around, q)
        }
        XCTAssertEqual(try conditions("兼六園のそばでお昼を食べたい").named, .around)
    }
}

/// 続きの質問が、手順（`AskEngine`）を通って現在地と札に届く所
@MainActor
final class AskReadingEngineTests: XCTestCase {

    private final class Seen: @unchecked Sendable {
        var needsLocation: [Bool] = []
        var needed = 0
        var briefs: [(String, AskBrief)] = []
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
            serverAsk: { q, _, brief in
                seen.briefs.append((q, brief))
                return .init(answer: answer, general: false)
            },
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

    /// サーバーの AI に渡した所と、出す札は同じ（「探した結果」と使い方の頁のぶん、札が1枚多く出ていた・[13]）
    func testCardsAreTheSpotsTheServerSaw() async throws {
        for q in ["デートにおすすめの神奈川のスポット", "おすすめの観光スポット教えて"] {
            let (e, b, seen) = try setUpEngine(signedIn: true)
            await e.start(q, backend: b)
            let (text, brief) = try XCTUnwrap(seen.briefs.last)
            let sent = AskService.sources(text: text, brief: brief).compactMap { source -> String? in
                if case .spot(let name, _, _, _, _, _) = source { return name }
                return nil
            }
            let names = Dictionary(uniqueKeysWithValues: try AskSearchTests.fullRows().map { ($0.spotId, $0.name) })
            let a = try XCTUnwrap(e.thread.last?.answer)
            XCTAssertEqual(a.spotIds.compactMap { names[$0] }, sent, q)
            XCTAssertGreaterThanOrEqual(sent.count, 6, q)
            XCTAssertLessThanOrEqual(AskService.sources(text: text, brief: brief).count, AskService.maxSources)
        }
    }
}
