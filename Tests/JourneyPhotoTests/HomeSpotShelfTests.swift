import XCTest
@testable import JourneyPhoto

/// ホームの「いまの季節のスポット」の段（`HomeSpotShelf`・2026-10-03）。
/// 候補は季節の札と同じ・日替わり（2026-10-18・以前は週替わり）・都道府県で散らす・上の札と今日の一問の選択肢は除く。
/// 写真は作例 → 索引の代表写真 → 無し。作例は小さい縮小版で出す
final class HomeSpotShelfTests: XCTestCase {

    private let utc = TimeZone(identifier: "UTC")!
    /// 2026-09-27 12:00 UTC（秋）
    private let now = Date(timeIntervalSince1970: 1_790_510_400)

    private var today: Date { HomeTopCard.today(now, in: utc)! }

    /// 索引の1行。`prefecture` を変えて散らし方を見る
    private func spot(_ id: String, stage: String = "published", image: Bool = false,
                      prefecture: String? = nil,
                      seasons: [(String, String)] = [("autumn", "秋は紅葉")]) throws -> OfficialSpot {
        var fields = ["\"spotId\":\"\(id)\"", "\"slug\":\"\(id)\"", "\"name\":\"[\(id)]\"", "\"stage\":\"\(stage)\""]
        if image {
            fields.append("\"image\":{\"url\":\"https://journey-photo.com/images/spots/\(id).jpg\",\"author\":\"A\",\"license\":\"CC BY 4.0\"}")
        }
        if let prefecture {
            fields.append("\"region\":{\"prefecture\":\"\(prefecture)\"}")
        }
        if !seasons.isEmpty {
            let list = seasons.map { "{\"season\":\"\($0.0)\",\"text\":\"\($0.1)\"}" }.joined(separator: ",")
            fields.append("\"seasonalGuide\":[\(list)]")
        }
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    /// 違う県の `n` 件（`sp_00`〜）
    private func spots(_ n: Int) throws -> [OfficialSpot] {
        try (0..<n).map { try spot(String(format: "sp_%02d", $0), prefecture: "県\($0)") }
    }

    private func ids(_ shelf: HomeSpotShelf.Shelf?) -> [String] {
        shelf?.entries.map(\.spot.spotId) ?? []
    }

    // MARK: - 季節の判定と答えの使い回し（2026-11-07・札 #435 / #429）

    /// 索引だけの行（`seasons` の鍵に種類だけ）
    private func indexOnlySpot(_ id: String, kinds: [String]) throws -> OfficialSpot {
        let list = kinds.map { "\"\($0)\"" }.joined(separator: ",")
        var spot = try JSONDecoder.api.decode(
            OfficialSpot.self,
            from: Data("{\"spotId\":\"\(id)\",\"slug\":\"\(id)\",\"name\":\"[\(id)]\",\"stage\":\"published\",\"seasons\":[\(list)]}".utf8))
        spot.isIndexOnly = true
        return spot
    }

    /// `hasSeason` は `seasonKeys.contains` と全部の季節・知らない綴り・空で同じ答え（詳細つきの行も索引だけの行も）
    func testHasSeasonMatchesSeasonKeysContains() throws {
        let rows = [
            try spot("sp_a", seasons: [("autumn", "秋"), ("spring", "春")]),
            try spot("sp_b", seasons: []),
            try indexOnlySpot("sp_c", kinds: ["winter", "autumn", "bogus"]),
            try indexOnlySpot("sp_d", kinds: []),
        ]
        for row in rows {
            for season in ["spring", "summer", "autumn", "winter", "bogus", ""] {
                XCTAssertEqual(row.hasSeason(season), row.seasonKeys.contains(season),
                               "\(row.spotId) / \(season)")
            }
        }
        XCTAssertTrue(rows[2].hasSeason("autumn"))
        XCTAssertFalse(rows[2].hasSeason("bogus"), "知らない季節は索引だけの行でも数えない")
    }

    /// 同じ配列を続けて渡すと同じ答え（使い回し）。並びは前と同じ（`spotId` の順）
    func testSeasonGuidesRepeatedCallsGiveSameRows() throws {
        let list = try [spot("sp_03"), spot("sp_01"), spot("sp_02", stage: "review"), spot("sp_00")]
        let first = HomeTopCard.seasonGuides(today: today, spots: list)
        let second = HomeTopCard.seasonGuides(today: today, spots: list)
        XCTAssertEqual(first.season, "autumn")
        XCTAssertEqual(first.rows.map(\.spot.spotId), ["sp_00", "sp_01", "sp_03"], "下書きは除き、spotId の順")
        XCTAssertEqual(second.rows.map(\.spot.spotId), first.rows.map(\.spot.spotId))
        XCTAssertEqual(second.rows.map(\.guide), first.rows.map(\.guide))
    }

    /// 配列を書き換えたら作り直す（古い答えを返さない）。詳細が重なって文が変わった回も、季節が替わった回も
    func testSeasonGuidesRecomputesWhenSpotsOrSeasonChange() throws {
        var list = try [spot("sp_00"), spot("sp_01"), spot("sp_02")]
        XCTAssertEqual(HomeTopCard.seasonGuides(today: today, spots: list).rows.count, 3)
        // 1件を下書きに替える（件数は同じ・中身だけ違う）
        list[1] = try spot("sp_01", stage: "review")
        XCTAssertEqual(HomeTopCard.seasonGuides(today: today, spots: list).rows.map(\.spot.spotId), ["sp_00", "sp_02"])
        // 文を替える
        list[0] = try spot("sp_00", seasons: [("autumn", "新しい文")])
        XCTAssertEqual(HomeTopCard.seasonGuides(today: today, spots: list).rows.first?.guide, "新しい文")
        // 季節が替わる（同じ配列・3月 = 春）
        let spring = HomeTopCard.today(Date(timeIntervalSince1970: 1_773_835_200), in: utc)!   // 2026-03-18
        let springRows = HomeTopCard.seasonGuides(today: spring, spots: list)
        XCTAssertEqual(springRows.season, "spring")
        XCTAssertTrue(springRows.rows.isEmpty, "春の案内を持つ行は無い")
        // 戻すと秋の答え
        XCTAssertEqual(HomeTopCard.seasonGuides(today: today, spots: list).season, "autumn")
    }

    // MARK: - 何を出すか

    /// 公開済み・いまの季節の案内を持つ行だけ。**写真の無い行も出す**（作例は本文にしか無い）
    func testPicksPublishedSpotsWithThisSeasonRegardlessOfPhoto() throws {
        let ok = try spot("sp_ok", prefecture: "京都府")
        let noImage = try spot("sp_noimage", image: false, prefecture: "奈良県")
        let draft = try spot("sp_draft", stage: "review", prefecture: "大阪府")
        let spring = try spot("sp_spring", prefecture: "兵庫県", seasons: [("spring", "春は桜")])
        let shelf = HomeSpotShelf.shelf(today: today, spots: [draft, spring, ok, noImage])
        XCTAssertEqual(Set(ids(shelf)), ["sp_ok", "sp_noimage"])
        XCTAssertEqual(shelf?.season, "autumn")
        XCTAssertEqual(shelf?.entries.first { $0.id == "sp_ok" }?.guide, "秋は紅葉")
    }

    /// 候補が無ければ段ごと出さない（空き地を作らない）
    func testNoCandidatesMeansNoShelf() throws {
        XCTAssertNil(HomeSpotShelf.shelf(today: today, spots: []))
        XCTAssertNil(HomeSpotShelf.shelf(today: today, spots: [try spot("sp_s", seasons: [("spring", "春")])]))
        let only = try spot("sp_only")
        XCTAssertNil(HomeSpotShelf.shelf(today: today, spots: [only], excluding: ["sp_only"]))
    }

    /// 出すのは `count`（5）件まで＝本文を取りに行くのも5件まで
    func testShowsAtMostCountSpots() throws {
        XCTAssertEqual(HomeSpotShelf.count, 5)
        XCTAssertEqual(ids(HomeSpotShelf.shelf(today: today, spots: try spots(40))).count, 5)
        XCTAssertEqual(ids(HomeSpotShelf.shelf(today: today, spots: try spots(3))).count, 3)
    }

    /// 🔴 **日替わり**（owner・2026-10-18「日替わりだね」・以前は週替わり）: 同じ日は何度開いても同じ並び、
    /// 次の日・次の次の日は別の組（`HomeDailySpots`・行の番号を3で割った余り）、その組には3日ごとに
    /// 1日ぶんの窓（上の札1＋段5＝6件）先から戻る
    func testRotatesDaily() throws {
        let list = try spots(40)
        let todays = ids(HomeSpotShelf.shelf(today: today, spots: list))
        // 同じ日の別の時刻（同じ `today`）は同じ並び
        let again = ids(HomeSpotShelf.shelf(today: HomeTopCard.today(now.addingTimeInterval(11 * 3_600), in: utc)!,
                                            spots: list))
        XCTAssertEqual(todays, again, "同じ日で並びが変わった")
        // 期待を自前で組む: 今日の組の行を、組の回数 × 6 件先から5件
        func expected(_ day: Int) -> [String] {
            let group = (0..<40).filter { $0 % 3 == day % 3 }
            let start = (day / 3 * 6) % group.count
            return (0..<5).map { String(format: "sp_%02d", group[(start + $0) % group.count]) }
        }
        let day = HomeTopCard.dayNumber(today)
        XCTAssertEqual(todays, expected(day))
        for offset in 1...3 {
            let later = ids(HomeSpotShelf.shelf(today: today.addingTimeInterval(Double(offset) * 86_400), spots: list))
            XCTAssertEqual(later, expected(day + offset), "\(offset)日後")
            if offset < 3 {
                XCTAssertTrue(Set(todays).isDisjoint(with: later), "\(offset)日後も同じスポットが出た: \(todays) / \(later)")
            }
        }
    }

    /// 🔴 **3日続けて同じスポットを出さない**（昨日・一昨日と重ならない）——上の季節の札と段を通して見る。
    /// 都道府県で散らすと窓の外を拾う（同じ県が組の中で続く台帳）。単位を日に替えただけだと拾った行が
    /// 翌日の窓の先頭になり（本番の秋の台帳で 365日中 105日）、偶奇の2組では2日後に出た（同 126日）
    func testNoSpotRepeatsWithinThreeDays() throws {
        // 90件・県は9件ずつ（組の中では同じ県が3件ずつ続く）＝窓の中だけでは5県そろわず、窓の外を拾う
        let list = try (0..<90).map {
            try spot(String(format: "sp_%02d", $0), image: true, prefecture: "県\($0 / 9)")
        }
        let utcCal = TripPlanText.calendar
        var history: [Set<String>] = []
        for offset in 0..<60 {
            let day = utcCal.date(byAdding: .day, value: offset, to: today)!
            let instant = day.addingTimeInterval(12 * 3_600)
            let cards = HomeTopCard.cards(now: instant, plans: [], myPhotos: [], openedBookDays: [],
                                          spots: list, timeZone: utc)
            let shelf = HomeSpotShelf.shelf(today: day, spots: list,
                                            excluding: HomeSpotShelf.excluded(by: cards, quizSpots: []))
            var shown = Set(ids(shelf))
            for case .inSeason(let spot, _, _) in cards { shown.insert(spot.spotId) }
            XCTAssertEqual(shown.count, 6, "札1＋段5（\(offset)日目）")
            for (back, past) in history.suffix(2).reversed().enumerated() {
                XCTAssertTrue(past.isDisjoint(with: shown),
                              "\(offset)日目に\(back + 1)日前と同じスポット: \(past.intersection(shown).sorted())")
            }
            // 都道府県で散らす決まりは保つ（段の中で県が重ならない）
            let regions = shelf?.entries.compactMap(\.regionLabel) ?? []
            XCTAssertEqual(Set(regions).count, regions.count, "段で県が重なった（\(offset)日目）: \(regions)")
            history.append(shown)
        }
    }

    /// 散らすときに窓の外を拾う順は**次の窓を最後に**——次の窓は3日後の札と段（同じ組の次の回）。
    /// 回さないと3日後に同じスポットが出た（本番の秋の台帳で 365日中 95日）。窓ごとに同じ県が1組ある台帳で、
    /// 翌日から5日後まで重ならないことを見る
    func testSpreadingSkipsTheNextWindow() throws {
        // 90件。組の中の番号 k が 6m+1 と 6m+2 の行は同じ県（窓の中で1組だけ重なる）＝段は窓の外を1件拾う
        let list = try (0..<90).map { i -> OfficialSpot in
            let group = i % 3, k = i / 3
            let key = k % 6 == 2 ? k - 1 : k
            return try spot(String(format: "sp_%02d", i), image: true, prefecture: "県\(group)-\(key)")
        }
        let utcCal = TripPlanText.calendar
        var history: [Set<String>] = []
        for offset in 0..<45 {
            let day = utcCal.date(byAdding: .day, value: offset, to: today)!
            let cards = HomeTopCard.cards(now: day.addingTimeInterval(12 * 3_600), plans: [], myPhotos: [],
                                          openedBookDays: [], spots: list, timeZone: utc)
            let shelf = HomeSpotShelf.shelf(today: day, spots: list,
                                            excluding: HomeSpotShelf.excluded(by: cards, quizSpots: []))
            var shown = Set(ids(shelf))
            for case .inSeason(let spot, _, _) in cards { shown.insert(spot.spotId) }
            XCTAssertEqual(shown.count, 6)
            let regions = shelf?.entries.compactMap(\.regionLabel) ?? []
            XCTAssertEqual(Set(regions).count, regions.count, "段で県が重なった（\(offset)日目）")
            for (back, past) in history.suffix(5).reversed().enumerated() {
                XCTAssertTrue(past.isDisjoint(with: shown),
                              "\(offset)日目に\(back + 1)日前と同じスポット: \(past.intersection(shown).sorted())")
            }
            history.append(shown)
        }
    }

    /// 今日の組で足りなければ、ほかの組で埋める（数を減らさない）
    func testFillsFromOtherGroupsWhenShort() throws {
        let list = try spots(6)
        // 2件ずつの組。今日の組の2件を全部除くと、ほかの組の4件が出る（段ごと消えない）
        let day = HomeTopCard.dayNumber(today)
        let own = (0..<6).filter { $0 % 3 == day % 3 }.map { String(format: "sp_%02d", $0) }
        let shelf = ids(HomeSpotShelf.shelf(today: today, spots: list, excluding: Set(own)))
        XCTAssertEqual(Set(shelf), Set(list.map(\.spotId)).subtracting(own))
        XCTAssertEqual(ids(HomeSpotShelf.shelf(today: today, spots: list)).count, 5, "6件あれば5件出る")
    }

    /// **都道府県で散らす**: 同じ県は1周目で飛ばし、足りなければ飛ばした行で埋める
    func testSpreadsAcrossPrefectures() throws {
        // 回しの起点に関係なく見るため、候補を5件だけにする（全部が段に入る数）
        let kyoto = try (0..<4).map { try spot("sp_k\($0)", prefecture: "京都府") }
        let nara = try spot("sp_n", prefecture: "奈良県")
        let shelf = HomeSpotShelf.shelf(today: today, spots: kyoto + [nara], limit: 2)
        let picked = ids(shelf)
        XCTAssertEqual(picked.count, 2)
        XCTAssertTrue(picked.contains("sp_n"), "京都府が2件並んだ: \(picked)")
        // 県が1つしか無ければ、飛ばした行で埋める（数を減らさない）
        XCTAssertEqual(ids(HomeSpotShelf.shelf(today: today, spots: kyoto, limit: 3)).count, 3)
        // 地域の分からない行は散らす対象にしない
        let unknown = try (0..<3).map { try spot("sp_u\($0)") }
        XCTAssertEqual(ids(HomeSpotShelf.shelf(today: today, spots: unknown, limit: 3)).count, 3)
    }

    /// **除く前に回す**: 1件を除いても、残りの並びはずれない
    func testExcludingDoesNotShiftTheRest() throws {
        let list = try spots(40)
        let all = ids(HomeSpotShelf.shelf(today: today, spots: list))
        let without = ids(HomeSpotShelf.shelf(today: today, spots: list, excluding: [all[0]]))
        XCTAssertFalse(without.contains(all[0]))
        XCTAssertEqual(Array(without.prefix(4)), Array(all.dropFirst()))
    }

    // MARK: - 除くもの

    /// 上の札（季節・行きたい場所）の場所と、今日の一問の選択肢を集める
    func testExcludedCollectsTopCardSpotsAndQuizChoices() throws {
        let a = try spot("sp_a", image: true)
        let b = try spot("sp_b")
        let choices: [HomeTopCard.Choice] = [
            .inSeason(spot: a, season: "autumn", guide: "x"),
            .wishlistSeason(spot: b, season: "autumn", guide: "y"),
            .theme,
        ]
        XCTAssertEqual(HomeSpotShelf.excluded(by: choices, quizSpots: ["sp_q1", "", "sp_q2"]),
                       ["sp_a", "sp_b", "sp_q1", "sp_q2"])
        XCTAssertEqual(HomeSpotShelf.excluded(by: [.theme], quizSpots: []), [])
    }

    /// 上の季節の札に出た場所は、段に二度出ない（並びと段を通して）
    func testTopSeasonCardSpotIsNotRepeatedInTheShelf() throws {
        let list = try (0..<6).map { try spot(String(format: "sp_%02d", $0), image: true, prefecture: "県\($0)") }
        let cards = HomeTopCard.cards(now: now, plans: [], myPhotos: [], openedBookDays: [],
                                      spots: list, timeZone: utc)
        guard case .inSeason(let top, _, _)? = cards.first(where: { $0.slot == "inSeason" }) else {
            return XCTFail("季節の札が出ていない")
        }
        let shelf = HomeSpotShelf.shelf(today: today, spots: list,
                                        excluding: HomeSpotShelf.excluded(by: cards, quizSpots: []))
        XCTAssertFalse(ids(shelf).contains(top.spotId))
        XCTAssertEqual(ids(shelf).count, 5)
    }

    /// 今日の一問の選択肢（答えを含む）は段に出さない
    func testQuizChoicesAreNotShown() throws {
        let q = try XCTUnwrap(DailyQuiz.parse(Data(DailyQuizTests.json(date: "2026-09-27").utf8), date: "2026-09-27"))
        let quizSpots = q.choices.map(\.spotId)
        let list = try quizSpots.map { try spot($0) } + [try spot("sp_other")]
        let shelf = HomeSpotShelf.shelf(today: today, spots: list,
                                        excluding: HomeSpotShelf.excluded(by: [], quizSpots: quizSpots))
        XCTAssertEqual(ids(shelf), ["sp_other"])
    }

    // MARK: - 札の写真

    private func body(samples: [String]) throws -> SpotBody {
        let json = #"{"slug":"a","check":{"kind":"human","verifiedAt":"2026-09-25"},"samples":["#
            + samples.joined(separator: ",") + "]}"
        return try JSONDecoder.api.decode(SpotBody.self, from: Data(json.utf8))
    }

    /// 作例の1枚。撮影日は既定で秋（段の季節と合う）
    private func sample(_ name: String, width: Int = 1280, takenAt: String? = "2019-10-12") -> String {
        let taken = takenAt.map { "\"takenAt\":\"\($0)\"," } ?? ""
        return """
        {"src":"https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/\(name).jpg/\(width)px-\(name).jpg",\
        \(taken)"width":\(width),"height":853,"title":"\(name)","author":"Taro","license":"CC BY-SA 4.0",\
        "licenseUrl":"https://creativecommons.org/licenses/by-sa/4.0",\
        "sourceUrl":"https://commons.wikimedia.org/wiki/File:\(name).jpg"}
        """
    }

    /// 作例が先・読めなかった作例は次の作例・作例が無ければ索引の代表写真・どちらも無ければ nil
    func testPicturePrefersSampleThenCover() throws {
        let withCover = try spot("sp_c", image: true)
        let bare = try spot("sp_b")
        let b = try body(samples: [sample("One"), sample("Two")])
        guard case .sample(let first)? = HomeSpotShelf.picture(for: withCover, body: b, season: "autumn") else {
            return XCTFail("作例が先に出ない")
        }
        XCTAssertEqual(first.title, "One")
        let firstURL = HomeSpotShelf.Picture.sample(first).url
        guard case .sample(let second)? = HomeSpotShelf.picture(for: withCover, body: b, season: "autumn", broken: [firstURL]) else {
            return XCTFail("読めなかった1枚の次の作例に進まない")
        }
        XCTAssertEqual(second.title, "Two")
        let allBroken: Set<URL> = Set(b.samples.map { HomeSpotShelf.Picture.sample($0).url })
        XCTAssertEqual(HomeSpotShelf.picture(for: withCover, body: b, season: "autumn", broken: allBroken), .cover(try XCTUnwrap(withCover.photo)))
        XCTAssertEqual(HomeSpotShelf.picture(for: withCover, body: nil, season: "autumn"), .cover(try XCTUnwrap(withCover.photo)))
        XCTAssertNil(HomeSpotShelf.picture(for: bare, body: nil, season: "autumn"))
        XCTAssertNil(HomeSpotShelf.picture(for: bare, body: try body(samples: []), season: "autumn"))
    }

    /// 2026-10-07: 秋の札に夏・春の作例を出さない。季節の合う作例が先（本文の並びが後でも）、
    /// 撮影日の読めない作例も出さない。季節の合う作例が無ければ代表写真、それも無ければ nil
    func testPicturePrefersSamplesTakenInThisSeason() throws {
        let withCover = try spot("sp_c", image: true)
        let bare = try spot("sp_b")
        let b = try body(samples: [sample("Summer", takenAt: "2013-08-03"),
                                   sample("Unknown", takenAt: nil),
                                   sample("Spring", takenAt: "2009年4月16日"),
                                   sample("Autumn", takenAt: "Taken on 12 November 2011")])
        guard case .sample(let picked)? = HomeSpotShelf.picture(for: withCover, body: b, season: "autumn") else {
            return XCTFail("季節の合う作例が出ない")
        }
        XCTAssertEqual(picked.title, "Autumn")
        let offSeason = try body(samples: [sample("Summer", takenAt: "2013-08-03 10:00:00"),
                                           sample("Unknown", takenAt: nil)])
        XCTAssertEqual(HomeSpotShelf.picture(for: withCover, body: offSeason, season: "autumn"),
                       .cover(try XCTUnwrap(withCover.photo)), "季節外れの作例より代表写真")
        XCTAssertNil(HomeSpotShelf.picture(for: bare, body: offSeason, season: "autumn"), "季節外れの作例よりピン")
        guard case .sample(let summer)? = HomeSpotShelf.picture(for: bare, body: offSeason, season: "summer") else {
            return XCTFail("夏の段なら夏の作例が出る")
        }
        XCTAssertEqual(summer.title, "Summer")
    }

    /// 南半球のスポットは撮影月の季節を半年ずらして見る（4月＝その土地の秋）
    func testPictureReadsSouthernSeasonsHalfAYearApart() throws {
        let json = #"{"spotId":"sp_s","slug":"sp_s","name":"S","stage":"published","coords":{"lat":-33.9,"lng":151.2}}"#
        let southern = try JSONDecoder.api.decode(OfficialSpot.self, from: Data(json.utf8))
        let b = try body(samples: [sample("October", takenAt: "2019-10-12"), sample("April", takenAt: "2019-04-12")])
        guard case .sample(let picked)? = HomeSpotShelf.picture(for: southern, body: b, season: "autumn") else {
            return XCTFail("南半球の秋の作例が出ない")
        }
        XCTAssertEqual(picked.title, "April")
    }

    /// 🔴 作例の出典は「題 / 写真: 作者 / ライセンス / Wikimedia Commons」のまま（表示の条件）
    func testSampleCreditKeepsAllFourParts() throws {
        let b = try body(samples: [sample("One")])
        let picture = try XCTUnwrap(HomeSpotShelf.picture(for: try spot("sp_x"), body: b, season: "autumn"))
        XCTAssertEqual(picture.credit, "One / 写真: Taro / CC BY-SA 4.0 / Wikimedia Commons")
        XCTAssertEqual(picture.creditLinks.count, 2)
    }

    // MARK: - 小さい縮小版

    private func decodedSample(src: String, width: Int) throws -> SpotSample {
        let raw = """
        {"src":"\(src)","width":\(width),"height":800,"title":"T","author":"Taro","license":"CC BY-SA 4.0",\
        "licenseUrl":"https://creativecommons.org/licenses/by-sa/4.0",\
        "sourceUrl":"https://commons.wikimedia.org/wiki/File:T.jpg"}
        """
        return try XCTUnwrap(try body(samples: [raw]).samples.first)
    }

    /// 1280px・960px の縮小版は 500px に替える（同じ Commons の縮小版。標準の幅だけ）
    func testThumbnailShrinksToStandardWidth() throws {
        let base = "https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/Kinkaku.jpg/"
        let big = try decodedSample(src: base + "1280px-Kinkaku.jpg", width: 1280)
        XCTAssertEqual(big.thumbnail(maxWidth: 500).absoluteString, base + "500px-Kinkaku.jpg")
        let mid = try decodedSample(src: base + "960px-Kinkaku.jpg", width: 960)
        XCTAssertEqual(mid.thumbnail(maxWidth: 500).absoluteString, base + "500px-Kinkaku.jpg")
        XCTAssertEqual(HomeSpotShelf.Picture.sample(big).url.absoluteString, base + "500px-Kinkaku.jpg",
                       "札は小さい縮小版を使う")
    }

    /// もう小さい・形が違うときはそのまま。**%xx の綴りは変えない**
    func testThumbnailKeepsSmallOrUnknownShapes() throws {
        let base = "https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/"
        let small = try decodedSample(src: base + "K.jpg/500px-K.jpg", width: 500)
        XCTAssertEqual(small.thumbnail(maxWidth: 500), small.src)
        let narrow = try decodedSample(src: base + "K.jpg/330px-K.jpg", width: 330)
        XCTAssertEqual(narrow.thumbnail(maxWidth: 500), narrow.src)
        let odd = try decodedSample(src: base + "K.jpg/K-large.jpg", width: 1280)
        XCTAssertEqual(odd.thumbnail(maxWidth: 500), odd.src)
        let encoded = "%E9%87%91%E9%96%A3%E5%AF%BA_(1).jpg"
        let jp = try decodedSample(src: base + "\(encoded)/1280px-\(encoded)", width: 1280)
        XCTAssertEqual(jp.thumbnail(maxWidth: 500).absoluteString, base + "\(encoded)/500px-\(encoded)")
    }

    // MARK: - 言葉

    func testEyebrowNamesTheSeason() {
        // 2026-12-02: 日本語の表示は日本語の眉（Web の「いまの季節は〜」と同じ）。英語の表示だけ英字
        XCTAssertEqual(HomeSpotShelf.eyebrow("autumn"), L("いまの季節は秋", "THIS SEASON\u{2002}\(SpotBodyText.seasonLabel("autumn") ?? "")"))
        XCTAssertEqual(HomeSpotShelf.eyebrow("???"), L("いまの季節", "THIS SEASON"))
        XCTAssertEqual(HomeSpotShelf.eyebrow("autumn"), HomeSpotShelf.eyebrowSpoken("autumn"), "日本語の表示は眉と読み上げが同じ字")
        // 作例の撮影者は利用者ではないと添える。2026-10-21 から角の立たない言い方（「アプリの外の撮影者」）
        XCTAssertTrue(HomeSpotShelf.note.contains("アプリの外の撮影者"), "作例の撮影者は利用者ではないと添える")
        XCTAssertTrue(HomeSpotShelf.note.contains("出典は写真の下"), "出典の在りかを消した")
        XCTAssertFalse(HomeSpotShelf.note.contains("利用者ではありません"), "突き放す言い方に戻った")
        XCTAssertFalse(HomeSpotShelf.note.contains("Wikimedia Commons"), "出どころは Commons だけではない（2026-10-04）")
    }

    /// 札の「行きたい」は、どの場所か・保存済みかを読み上げでも伝える（塗りの色だけにしない・2026-10-18）
    func testWishButtonSpeaksThePlaceAndWhetherSaved() {
        XCTAssertEqual(HomeSpotShelf.wishSpokenValue(saved: true), "保存済み")
        XCTAssertEqual(HomeSpotShelf.wishSpokenValue(saved: false), "未保存")
        XCTAssertTrue(HomeSpotShelf.wishSpokenLabel("備中松山城").contains("備中松山城"), "どの札の「行きたい」か分からない")
    }

    /// 🔴 **「行きたい」は札の下端にそろえ、縁から離す**（2026-10-18）。出典の無い札は背が低く、
    /// ボタンを出典のすぐ下に置くと札ごとに上下にずれる。下を空けないと角が札の縁に貼りつく
    func testWishButtonSitsAtTheCardBottomWithMargin() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let view = try String(contentsOf: root.appendingPathComponent(
            "Sources/JourneyPhoto/Features/Gallery/HomeSpotShelfView.swift"), encoding: .utf8)
        let credit = try XCTUnwrap(view.range(of: "credit(picture)"))
        let spacer = try XCTUnwrap(view.range(of: "Spacer(minLength: 0)", range: credit.upperBound..<view.endIndex),
                                   "出典とボタンの間で余りを空けていない（ボタンの高さが札ごとにずれる）")
        let wish = try XCTUnwrap(view.range(of: "WishlistSync.toggle", range: spacer.upperBound..<view.endIndex))
        let id = try XCTUnwrap(view.range(of: "\"home.spotShelf.wish\"", range: wish.upperBound..<view.endIndex))
        let modifiers = String(view[wish.upperBound..<id.lowerBound])
        // #417 ⑥: 小ボタンの当たり（上下 4）を含めて札の下端まで 12
        XCTAssertTrue(modifiers.contains(".padding(.bottom, 12 - JPOutlineSize.inline.tapSlack)"), "ボタンの下が札の縁に貼りつく")
        XCTAssertTrue(modifiers.contains(".accessibilityValue(HomeSpotShelf.wishSpokenValue(saved: wanted))"))
        XCTAssertTrue(modifiers.contains(".accessibilityLabel(HomeSpotShelf.wishSpokenLabel(entry.spot.name))"))
        // 背をそろえる仕組み（これが無いと Spacer で札が伸びきる・そろわない）
        XCTAssertTrue(view.contains(".fixedSize(horizontal: false, vertical: true)"))
        XCTAssertTrue(view.contains(".frame(maxHeight: .infinity, alignment: .top)"))
    }

    /// 札の地域は県（国外は国）。空なら出さない
    func testEntryRegionLabel() throws {
        XCTAssertEqual(HomeSpotShelf.Entry(spot: try spot("a", prefecture: "岡山県"), guide: "").regionLabel, "岡山県")
        XCTAssertNil(HomeSpotShelf.Entry(spot: try spot("b"), guide: "").regionLabel)
        XCTAssertNil(HomeSpotShelf.Entry(spot: try spot("c", prefecture: " "), guide: "").regionLabel)
    }
}

/// レビュー（2026-10-03）の直し: 一問が決着するまで段を出さない・取れなかった本文を取り直す
final class HomeSpotShelfGateTests: XCTestCase {

    private let utc = TimeZone(identifier: "UTC")!
    private let now = Date(timeIntervalSince1970: 1_790_510_400)

    private func spot(_ id: String) throws -> OfficialSpot {
        try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            #"{"spotId":"\#(id)","slug":"\#(id)","name":"[\#(id)]","stage":"published","seasonalGuide":[{"season":"autumn","text":"秋"}]}"#.utf8))
    }

    /// 🔴 一問が決着するまで段を出さない（選択肢が先に並んで、届いた瞬間に消えるのを防ぐ）
    func testShelfWaitsForTheQuizToSettle() throws {
        let q = try XCTUnwrap(DailyQuiz.parse(Data(DailyQuizTests.json(date: "2026-09-27").utf8), date: "2026-09-27"))
        let list = try q.choices.map { try spot($0.spotId) } + [try spot("sp_other")]
        let today = HomeTopCard.today(now, in: utc)
        XCTAssertNil(HomeSpotShelf.visibleShelf(today: today, spots: list, choices: [], quiz: nil, quizSettled: false),
                     "一問が届く前に段を出した")
        let settled = HomeSpotShelf.visibleShelf(today: today, spots: list, choices: [], quiz: q, quizSettled: true)
        XCTAssertEqual(settled?.entries.map(\.id), ["sp_other"], "選択肢を除いていない")
        // 一問が取れなかった日（決着・quiz なし）は全部出す
        let failed = HomeSpotShelf.visibleShelf(today: today, spots: list, choices: [], quiz: nil, quizSettled: true)
        XCTAssertEqual(failed?.entries.count, 5)
        XCTAssertNil(HomeSpotShelf.visibleShelf(today: nil, spots: list, choices: [], quiz: nil, quizSettled: true))
    }

    /// まだ取っていない・取れなかった（nil）場所だけ取りに行く。取れた本文は取り直さない
    func testRefetchesOnlyMissingOrFailedBodies() throws {
        let entries = try ["a", "b", "c"].map { HomeSpotShelf.Entry(spot: try spot($0), guide: "") }
        let body = try JSONDecoder.api.decode(SpotBody.self, from: Data(
            #"{"slug":"a","check":{"kind":"human","verifiedAt":"2026-09-25"}}"#.utf8))
        let bodies: [String: SpotBody?] = ["a": body, "b": nil]  // リテラルの nil は「鍵あり・中身なし」
        XCTAssertEqual(bodies.count, 2)
        XCTAssertEqual(HomeSpotShelf.slugsToFetch(entries, bodies: bodies), ["b", "c"])
        XCTAssertEqual(HomeSpotShelf.slugsToFetch(entries, bodies: [:]), ["a", "b", "c"])
    }
}
