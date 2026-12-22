import XCTest
@testable import JourneyPhoto

/// 今日撮った写真から、そのままストーリーを作る（`TodayStory`・板 43f）
final class TodayStoryTests: XCTestCase {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tokyo
        return c.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    /// 今日の写真 `count` 枚（`t0`, `t1`…・日時順）
    private func today(_ count: Int) throws -> LibraryTrip {
        let shots = (0..<count).map { LibraryShot(id: "t\($0)", date: date(21, 8, $0 * 2), lat: nil, lng: nil) }
        return try XCTUnwrap(TodayDraft.trip(shots: shots, posted: [], now: date(21, 20), timeZone: tokyo))
    }

    private func place(_ slug: String?, _ name: String, _ ids: [String]) -> TripAlbumDraft.Place {
        TripAlbumDraft.Place(slug: slug, name: name, shotIds: ids)
    }

    /// 観光スポットの束は写真の多い順、そのあと「そのほかの写真」、最後に「今日の写真ぜんぶ」
    func testChoicesListPlacesByCountThenOthersThenAll() throws {
        let trip = try today(8)
        // 名前の順（明月院 → 長谷寺）と写真の多い順（長谷寺 → 明月院）が逆になるように置く
        let places = [
            place("meigetsu", "明月院", ["t0", "t1", "t2"]),
            place("hase", "長谷寺", ["t4", "t5", "t6", "t7"]),
            place(nil, "そのほかの写真", ["t3"]),
        ]
        let choices = TodayStory.choices(trip, places: places)
        XCTAssertEqual(choices.map(\.title), ["長谷寺", "明月院", "そのほかの写真", "今日の写真ぜんぶ"])
        XCTAssertEqual(choices.map(\.kind), [.place, .place, .other, .all])
        XCTAssertEqual(choices.map(\.count), [4, 3, 1, 8])
        XCTAssertEqual(choices[0].picked, ["t4", "t5", "t6", "t7"])
        XCTAssertEqual(choices[3].picked, (0..<8).map { "t\($0)" }, "ぜんぶは今日の写真を日時順に")
        XCTAssertEqual(Set(choices.map(\.id)).count, choices.count, "id が重なる（メニューの行が化ける）")
    }

    /// 撮影地の札は、観光スポットに当たった束だけ。位置の無い写真の束（そのほか）と「ぜんぶ」には付けない
    func testStickerOnlyForNamedPlaces() throws {
        let trip = try today(4)
        let choices = TodayStory.choices(trip, places: [
            place("meigetsu", "明月院", ["t0", "t1"]),
            place(nil, "そのほかの写真", ["t2", "t3"]),
        ])
        XCTAssertEqual(choices.map(\.sticker), ["明月院", nil, nil])
    }

    /// 束が1つの日は選ばせない（「ぜんぶ」と同じ中身を並べない・押すとすぐ開く）
    func testSingleBundleHasNoAllRow() throws {
        let trip = try today(3)
        let named = TodayStory.choices(trip, places: [place("meigetsu", "明月院", ["t0", "t1", "t2"])])
        XCTAssertEqual(named.map(\.kind), [.place])
        XCTAssertEqual(named.first?.sticker, "明月院")
        let unnamed = TodayStory.choices(trip, places: [place(nil, "そのほかの写真", ["t0", "t1", "t2"])])
        XCTAssertEqual(unnamed.map(\.kind), [.other])
        XCTAssertNil(unnamed.first?.sticker, "位置の無い写真に札を付けた")
    }

    /// 場所を分ける前（索引を読む前）でも押せる。札は付けない
    func testBeforePlacesAreKnownOffersAllWithoutSticker() throws {
        let choices = TodayStory.choices(try today(5), places: [])
        XCTAssertEqual(choices.map(\.kind), [.all])
        XCTAssertNil(choices.first?.sticker)
        XCTAssertEqual(choices.first?.count, 5)
    }

    /// ストーリーの上限（`StoryQueue.maxShots`）を超える束は、1日の中で均等に間引いて渡す。枚数の字も渡す数を言う
    func testLargeBundleIsSpreadToStoryLimit() throws {
        let trip = try today(25)
        let ids = (0..<25).map { "t\($0)" }
        let choice = try XCTUnwrap(TodayStory.choices(trip, places: [place("meigetsu", "明月院", ids)]).first)
        XCTAssertEqual(choice.count, 25)
        XCTAssertEqual(choice.picked.count, StoryQueue.maxShots)
        XCTAssertEqual(Set(choice.picked).count, choice.picked.count, "同じ写真を2度渡す")
        XCTAssertEqual(choice.picked.first, "t1")
        XCTAssertEqual(choice.picked.last, "t23")
        XCTAssertEqual(choice.picked, choice.picked.sorted { Int($0.dropFirst())! < Int($1.dropFirst())! }, "日時順が崩れた")
        XCTAssertEqual(choice.cover, "t1", "小さな絵は渡す1枚目")
        XCTAssertEqual(TodayStory.countLabel(choice), "25枚から10枚")
        let small = try XCTUnwrap(TodayStory.choices(trip, places: [place("meigetsu", "明月院", ["t0", "t1"])]).first)
        XCTAssertEqual(TodayStory.countLabel(small), "2枚")
        XCTAssertEqual(small.picked, ["t0", "t1"])
    }

    /// 「ストーリーにする」は今日の札だけ。旅の下書きの札は「あとで」のまま
    func testOffersOnlyForTodayCard() throws {
        XCTAssertTrue(TodayStory.offers(try today(2)))
        let trip = LibraryTrip(id: "trip-1", shots: [], start: date(6, 9), end: date(8, 18), days: [],
                               center: nil, timeZone: tokyo)
        XCTAssertFalse(TodayStory.offers(trip))
    }

    /// 前の「あとで」の働き（今日はもう出さない）は × に残る。× で閉じた今日の札は今日だけ出ず、次の日の札は出る
    func testCloseHidesTodayOnly() throws {
        let suite = "TodayStoryTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DevelopProgressStore(defaults: defaults)
        let todayTrip = try today(2)
        store.close(todayTrip.id, for: "u1", now: date(21, 20))
        XCTAssertTrue(store.hidden(for: "u1", now: date(21, 23)).contains(todayTrip.id), "× のあとも今日の札が出る")
        let tomorrow = (0..<2).map { LibraryShot(id: "n\($0)", date: date(22, 9, $0), lat: nil, lng: nil) }
        let next = try XCTUnwrap(TodayDraft.trip(shots: tomorrow, posted: [], now: date(22, 12), timeZone: tokyo))
        XCTAssertNotEqual(next.id, todayTrip.id)
        XCTAssertFalse(store.hidden(for: "u1", now: date(22, 12)).contains(next.id), "× で次の日の札まで消えた")
    }

    /// 画面の字の決まり（中黒を使わない）
    func testWordsHaveNoMiddleDot() throws {
        let choices = TodayStory.choices(try today(3), places: [
            place("meigetsu", "明月院", ["t0"]), place(nil, "そのほかの写真", ["t1", "t2"]),
        ])
        var words = [TodayStory.buttonTitle, TodayStory.menuTitle, TodayStory.buttonHint(choices: 1),
                     TodayStory.buttonHint(choices: 2), TodayDraft.closeHint]
        words += choices.map(\.title) + choices.map(TodayStory.countLabel)
        for text in words {
            XCTAssertFalse(text.contains("・") || text.contains("·"), text)
        }
    }
}
