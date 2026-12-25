import XCTest
@testable import JourneyPhoto

/// 「AI に聞く」のふだんの聞き方（2026-12-23・取り分けの問い36問で落ちた8問の仲間）。
/// どの試験も、直した言い方の仲間と、**似ているが読みを変えてはいけない言い方**の両方を見る
final class AskEverydayTests: XCTestCase {

    /// 見本の台帳に、読みのある所を足したもの
    static func rows() throws -> [OfficialSpot] {
        func row(_ id: String, _ name: String, _ reading: String, _ prefecture: String, _ city: String, _ category: String,
                 _ lat: Double, _ lng: Double, _ text: String) -> String {
            """
            {"spotId":"\(id)","slug":"\(id)","name":"\(name)","reading":"\(reading)","region":{"prefecture":"\(prefecture)","city":"\(city)"},"coords":{"lat":\(lat),"lng":\(lng)},"category":"\(category)","stage":"published","summary":"\(text)"}
            """
        }
        let extra = [
            row("tojinbo", "東尋坊", "とうじんぼう", "福井県", "坂井市", "海岸", 36.24, 136.13, "日本海に面した崖です。"),
            row("ninoshima", "似島", "にのしま", "広島県", "広島市", "島", 34.31, 132.43, "広島湾に浮かぶ島です。"),
            row("etajima", "江田島", "えたじま", "広島県", "江田島市", "島", 34.22, 132.46, "広島湾の島です。"),
            row("moiwa", "藻岩山 山頂展望台", "もいわやま さんちょうてんぼうだい", "北海道", "札幌市南区", "展望台", 43.02, 141.32, "札幌の夜景を見渡せます。"),
            row("tsunoshima", "角島大橋", "つのしまおおはし", "山口県", "下関市", "橋", 34.35, 130.89, "角島に渡る橋です。"),
            row("tsunoshimatodai", "角島灯台", "つのしまとうだい", "山口県", "下関市", "灯台", 34.35, 130.84, "角島の灯台です。"),
            row("motonosumi", "元乃隅神社", "もとのすみじんじゃ", "山口県", "長門市", "神社", 34.42, 131.06, "海へ鳥居が並びます。"),
            row("toji", "東寺", "とうじ", "京都府", "京都市南区", "寺社", 34.98, 135.75, "五重塔のある寺です。"),
            row("itsukushima", "厳島神社 大鳥居（宮島）", "いつくしまじんじゃ おおとりい", "広島県", "廿日市市", "神社", 34.30, 132.32, "海に立つ鳥居です。"),
            row("yokkaichi", "御在所岳", "ございしょだけ", "三重県", "四日市市", "山岳", 35.02, 136.42, "鈴鹿の山です。"),
            row("biwako", "海津大崎の桜", "かいづおおさきのさくら", "滋賀県", "高島市", "公園", 35.45, 136.08, "琵琶湖の湖岸に桜が並びます。"),
            row("yogoko", "余呉湖", "よごこ", "滋賀県", "長浜市", "湖沼", 35.52, 136.19, "周囲6.4kmの湖です。"),
        ]
        let data = Data("[\(extra.joined(separator: ","))]".utf8)
        return try AskSearchTests.fullRows() + JSONDecoder.api.decode([OfficialSpot].self, from: data)
    }

    private func conditions(_ q: String, past: [AskConditions.Past] = []) throws -> AskConditions {
        let rows = try Self.rows()
        return AskConditions.resolve(q, past: past, index: AskSpotIndexCache.index(for: rows), spots: rows)
    }

    private func brief(_ q: String, past: [AskConditions.Past] = [], here: Photo.Coords? = nil) throws -> AskBrief {
        AskBrief.now(q, past: past, spots: try Self.rows(), here: here)
    }

    private func names(_ b: AskBrief) -> [String] { b.wantsSpots ? b.picks.map(\.spot.name) : [] }

    // MARK: - 断る言い方（B1）

    func testTurnedDownNamesAreLeftOut() throws {
        let hakodate = "函館山 山頂展望台"
        for q in ["北海道の夜景、函館山ではなくて別のとこがいい", "北海道の夜景、函館山じゃなくて別の所", "北海道の夜景、函館山ではなく別の所", "北海道で函館山じゃない所の夜景",
                  "函館山は行ったことがあるから北海道の別の夜景を教えて", "函館山はもう行ったので、北海道でほかの夜景", "函館山を除いて北海道の夜景", "函館山抜きで北海道の夜景",
                  "函館山以外で北海道の夜景", "北海道の夜景が見たい。函館山はもう行った"] {
            let b = try brief(q)
            XCTAssertNil(b.conditions.named, q)
            XCTAssertFalse(names(b).contains(hakodate), "断った所を出した: \(q)")
            XCTAssertTrue(names(b).contains("藻岩山 山頂展望台"), "\(q): \(names(b))")
            XCTAssertTrue(b.chipLabels.contains("函館山以外"), "\(q): \(b.chipLabels)")
        }
        // 名前の一部で引く所（「スカイツリー」）も
        XCTAssertFalse(names(try brief("東京でスカイツリーじゃなくて別の展望台")).contains("東京スカイツリー"))
        // ほかに条件が無くても、断った所だけを外して探す
        let only = try brief("函館山ではなくて別のとこがいい")
        XCTAssertFalse(names(only).isEmpty)
        XCTAssertFalse(names(only).contains(hakodate))
        // 「清水寺の紅葉じゃなくて」で断ったのは清水寺で、紅葉ではない
        let koyo = try brief("清水寺の紅葉じゃなくて別の紅葉")
        XCTAssertEqual(koyo.conditions.subjects.map(\.id), ["koyo"])
        XCTAssertFalse(names(koyo).contains("清水寺"))
    }

    func testTurnedDownPlacesAndSubjectsAreLeftOut() throws {
        for q in ["京都じゃない所で紅葉が見たい", "京都ではなくて紅葉がきれいな所", "紅葉が見たいけど京都はもう行ったから別の所", "京都を除いて紅葉の名所", "京都はもう何度も行ったから違う所で紅葉", "京都抜きで紅葉がきれいな所"] {
            let b = try brief(q)
            XCTAssertNil(b.conditions.place, q)
            XCTAssertEqual(b.conditions.notPlaces.map(\.label), ["京都府"], q)
            XCTAssertFalse(names(b).isEmpty, q)
            XCTAssertFalse(b.picks.contains { $0.spot.region?.prefecture == "京都府" }, q)
        }
        let nara = try conditions("京都ではなく奈良のお寺")
        XCTAssertEqual(nara.place?.area, .prefectures(["奈良県"]))
        XCTAssertEqual(nara.subjects.map(\.id), ["temple"])
        let shrine = try conditions("京都のお寺じゃなくて神社がいい")
        XCTAssertEqual(shrine.place?.area, .prefectures(["京都府"]))
        XCTAssertEqual(shrine.notTopics.map(\.id), ["temple"])
        XCTAssertEqual(shrine.subjects.map(\.id), ["shrine"])
        XCTAssertEqual(try conditions("沖縄で海を除いておすすめは？").notTopics.map(\.id), ["sea"])
    }

    /// 断っていない「なくて」「ない」「行った」
    func testNotTurnedDown() throws {
        let both = try conditions("函館山だけじゃなくて、近くの夜景も")
        XCTAssertEqual(both.spotName, "函館山")
        XCTAssertEqual(both.excluded, [])
        for q in ["京都だけじゃなくて奈良も見たい", "京都だけではなく奈良も"] {
            XCTAssertEqual(try conditions(q).place?.area, .prefectures(["京都府", "奈良県"]), q)
        }
        for q in ["混んでなくて静かな所", "人が多くない所", "有名じゃない所"] {
            let c = try conditions(q)
            XCTAssertEqual(c.notPlaces, [], q)
            XCTAssertEqual(c.notTopics, [], q)
            XCTAssertEqual(c.excluded, [], q)
        }
        for q in ["京都ではなくなった？", "これは京都じゃない？", "京都は行ったほうがいい？"] {
            let c = try conditions(q)
            XCTAssertEqual(c.place?.area, .prefectures(["京都府"]), q)
            XCTAssertEqual(c.notPlaces, [], q)
        }
        XCTAssertEqual(try conditions("清水寺に行ったあとに別の所に寄りたい").excluded, [])
        XCTAssertEqual(try conditions("清水寺はもう行ったほうがいい？").spotName, "清水寺")
    }

    // MARK: - ひらがなの地名と見たいもの（B2）

    func testHiraganaPlacesAndSubjects() throws {
        for (q, place, topics) in [("ひろしまの しまに いきたい", "広島県", ["island"]), ("ひろしまのしまにいきたい", "広島県", ["island"]), ("ひろしま しま", "広島県", ["island"]),
                                   ("きょうとの おてら", "京都府", ["temple"]), ("きょうとで もみじが みたい", "京都府", ["koyo"]), ("おきなわの うみ", "沖縄県", ["sea"]),
                                   ("ほっかいどうで おんせん", "北海道", ["onsen"]), ("ながののやまにのぼりたい", "長野県", ["mountain"]), ("かなざわの けしき", "金沢市", ["scenic"]),
                                   ("みえの やまに いきたい", "三重県", ["mountain"]), ("みえけんの やま", "三重県", ["mountain"]), ("しがの みずうみ", "滋賀県", ["lake"]),
                                   ("ならの おてら", "奈良県", ["temple"]), ("ならでじんじゃがみたい", "奈良県", ["shrine"]), ("とうほくの さくら", "東北", ["sakura"]),
                                   ("ひょうごの おしろ", "兵庫県", ["castle"]), ("はこだての やけい", "函館市", ["nightview"]), ("しずおかの たき", "静岡県", ["waterfall"])] {
            let c = try conditions(q)
            XCTAssertEqual(c.place?.label, place, q)
            XCTAssertEqual(c.topics.map(\.id), topics, q)
            XCTAssertTrue(AskBrief.wantsSpots(q, c), q)
        }
        XCTAssertEqual(Set(names(try brief("ひろしまの しまに いきたい"))), ["似島", "江田島"])
        for (q, topic) in [("きれいなうみがみたい", "sea"), ("しずかな やまは？", "mountain"), ("たきがみたい", "waterfall"), ("こうようがきれいなところ", "koyo"), ("ゆきがみたい", "snow"), ("あめのひでもいけるところ", "indoor")] {
            XCTAssertEqual(try conditions(q).subjects.map(\.id), [topic], q)
        }
        XCTAssertEqual(try conditions("やまもうみもみたい").subjects.map(\.id), ["mountain", "sea"])
        XCTAssertEqual(try conditions("しずかなところにいきたい").topics.map(\.id), ["calm"])
        XCTAssertEqual(try conditions("やまがたかいところ").subjects.map(\.id), ["mountain"])
        XCTAssertNil(try conditions("やまがたかいところ").place, "「山が高い」を山形と読んだ")
    }

    func testOrdinaryHiraganaIsNotAPlaceOrASubject() throws {
        for q in ["すてきなしまいで行きたい", "うみだした", "やまほどある", "たきたてのご飯", "たきたてのごはん", "みえる", "よくみえるところ", "みえにくいところ", "いわてる", "そういわてる",
                  "お店がしまってた", "きれいなはなしを聞きたい", "かわいい所", "かわりにどこがいい？", "ゆきたい所がある", "はなやかな所", "しろい所", "ほしいものがある", "ことしまでに行きたい",
                  "おはなしまでは長い", "ひろしましたか", "すこしがいい", "もしがある", "どうせならいい所", "それならどこがいい？", "高さがある所", "ならどこがいい？", "いきなりしまった", "やまとなでしこ",
                  "あきたから別の", "もうあきたので", "いわてもらった", "さがしている所", "さがす", "とやかくいわれた", "もりあがる所", "うめあわせに", "みせたいところ"] {
            let c = try conditions(q)
            XCTAssertNil(c.place, "\(q): \(c.place?.label ?? "")")
            XCTAssertEqual(c.subjects, [], "\(q): \(c.subjects.map(\.id))")
            XCTAssertEqual(c.spotIds, [], q)
        }
        XCTAssertEqual(try conditions("海がみえる所").subjects.map(\.id), ["sea"])
        XCTAssertNil(try conditions("海がみえる所").place)
        XCTAssertNil(try conditions("雪ならどこがいい？").place)
        XCTAssertEqual(try conditions("京都ならどこがいい？").place?.label, "京都府")
    }

    // MARK: - 名前の読み（B3）

    func testReadingsFindTheSpot() throws {
        for (q, name) in [("とうじんぼうってどんなところ？", "東尋坊"), ("とうじんぼうは どこ？", "東尋坊"), ("ふくいの とうじんぼうに いきたい", "東尋坊"), ("つのしまおおはしの見どころは？", "角島大橋"),
                          ("つのしまおおはしの みどころは？", "角島大橋"), ("とうじってどんなところ？", "東寺"), ("とうじに行きたい", "東寺"), ("いつくしまじんじゃって どんなところ？", "厳島神社 大鳥居（宮島）"), ("もいわやまは夜景が見える？", "藻岩山 山頂展望台")] {
            let b = try brief(q)
            XCTAssertEqual(b.conditions.named, .itself, q)
            XCTAssertEqual(b.picks.map(\.spot.name), [name], q)
        }
        XCTAssertEqual(try conditions("とうじんぼうの近くでほかに行く所").named, .around)
        XCTAssertEqual(names(try brief("とうじんぼうに いきたい")), ["東尋坊"])
        XCTAssertEqual(names(try brief("とうじんぼうの みどころは？")), ["東尋坊"])
        // 打ち間違いの読みでも、同じ所が出る（2026-12-25。前は「無い」と言っていた・`AskTypo`）
        XCTAssertEqual(names(try brief("とうじんぽうってどんなところ？")), ["東尋坊"])
        // 短い読みは、文の途中やふつうの言葉に当てない
        for q in ["そのとうじはまだ静かだった？", "とうじの写真はある？", "冬はとうじがいい？", "とうじちゅうの所", "にのしまい"] {
            XCTAssertEqual(try conditions(q).spotIds, [], q)
        }
    }

    // MARK: - 名指しなのに読めなかった質問（B4）

    func testUnknownNamesDoNotShowUnrelatedSpots() throws {
        for (q, name) in [("とうりんもうってどんなところ？", "とうりんもう"), ("ほげほげだにはどんな所？", "ほげほげだに"), ("あわあわのもりさんってどこ？", "あわあわのもりさん"), ("ふわふわだにはどこにありますか？", "ふわふわだに"), ("ふわふわたにってどこ？", "ふわふわたに"),
                          ("しらぬま高原ってどんなところ？", "しらぬま高原"), ("あいうえお山ってどんなところ？", "あいうえお山")] {
            let b = try brief(q)
            XCTAssertEqual(b.picks, [], "\(q): \(names(b))")
            XCTAssertTrue(b.wantsSpots, q)
            XCTAssertTrue(b.emptyReason.contains("「\(name)」"), "\(q): \(b.emptyReason)")
        }
    }

    func testQuestionsWithoutAnyConditionStillShowSpots() throws {
        for (q, topic) in [("大きい滝ってどんなところ？", "waterfall"), ("京都の庭園ってどんなところ？", "garden"), ("ひまわり畑ってどんなところ？", "sunflower")] {
            XCTAssertEqual(try conditions(q).subjects.map(\.id), [topic], q)
        }
        for q in ["おすすめの所は？", "おすすめの観光スポットは？", "おすすめの所はどこ？", "いちばんいいところはどこ？", "きれいな所はどこ？", "ほかにいいところはどこ？", "みんなが行くところってどんなところ？", "次に行くところはどこ？"] {
            let b = try brief(q)
            XCTAssertGreaterThanOrEqual(names(b).count, 6, q)
        }
        for q in ["どこがいい？", "今日はどこがいい？", "ここはどこ？", "それってどんなところ？", "駐車場はどこ？", "トイレはどこ？"] {
            XCTAssertFalse(try conditions(q).keywords.contains { ["今日", "ここ", "それ", "駐車場"].contains($0) }, q)
        }
    }
}
