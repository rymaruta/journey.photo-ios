import XCTest
@testable import JourneyPhoto

/// 旅行プランの一覧の仕上げ（2026-12-27・札 #1099 の5と7）
final class TripPlansLayoutTests: XCTestCase {

    private typealias Frame = SpotPhotoFrame

    /// 行。`photo` が "index" なら索引だけ（写真があると分かっている）、"full" なら写真つき、"none" なら写真なし
    private func spot(_ id: String, _ photo: String = "index") throws -> OfficialSpot {
        let image = photo == "full"
            ? #","image":{"url":"https://journey-photo.com/images/spots/\#(id).jpg","author":"撮った人","license":"CC BY-SA 4.0"}"# : ""
        let flag = photo == "index" ? #","hasImage":true"# : ""
        var row = try JSONDecoder().decode(OfficialSpot.self, from: Data(
            #"{"spotId":"\#(id)","slug":"\#(id)","name":"\#(id)","region":{"prefecture":"石川県"},"coords":{"lat":36.5,"lng":136.6},"stage":"published"\#(image)\#(flag)}"#.utf8))
        row.isIndexOnly = photo == "index"
        return row
    }

    private func item(_ id: String) -> TripItem { .spot(spotId: id, note: nil) }

    private func usage(_ remaining: Int, tier: String = "free", device: Bool = true, resetsOn: String = "2027-01-01") -> TripAIService.Usage {
        .init(tier: tier, used: 30 - remaining, limit: 30, remaining: remaining, resetsOn: resetsOn, countsDevice: device)
    }

    // MARK: - 5. 「AI で作る」の段は、後から高さを足さない

    func testCardsHoldTheirPlaceUntilMade() {
        typealias Cards = TripAIEntryCards
        XCTAssertEqual(Cards.make(made: nil, failed: false, remembered: nil), .loading(count: 1), "初めての人にも場所を取る")
        XCTAssertEqual(Cards.make(made: nil, failed: false, remembered: 2), .loading(count: 2))
        XCTAssertEqual(Cards.make(made: nil, failed: true, remembered: 2), .failed(count: 2), "読めなくても縮まない")
        XCTAssertEqual(Cards.make(made: nil, failed: false, remembered: 0), .ready([]), "出さない人には初めから場所を取らない")
        XCTAssertEqual(Cards.make(made: nil, failed: true, remembered: 0), .ready([]))
        XCTAssertEqual(Cards.make(made: [], failed: false, remembered: 2), .ready([]))
        XCTAssertEqual(Cards.make(made: nil, failed: false, remembered: 9), .loading(count: Cards.maxCount))
        XCTAssertTrue(Cards.loading(count: 1).hasCards)
        XCTAssertFalse(Cards.failed(count: 1).hasCards)
        XCTAssertFalse(Cards.ready([]).hasCards, "カードが無いのに「上のカードを押すと」と言う")
    }

    func testRemainingLineNeverGrowsUnderTheList() throws {
        typealias Band = TripAIRemainingBand
        let december = Date(timeIntervalSince1970: 1_798_300_000)   // 2026-12-26
        // 前に聞いた値で、開いた瞬間から出す。月が替わったら（回数が戻った）出さない
        XCTAssertEqual(Band.remembered(usage(3), now: december), usage(3))
        XCTAssertNil(Band.remembered(usage(3, resetsOn: "2026-12-01"), now: december))
        XCTAssertNil(Band.remembered(usage(6), now: december))
        XCTAssertNil(Band.remembered(nil, now: december))
        // Pro は、端末の回を数えないので出さない（前と同じ）
        XCTAssertFalse(Band.shows(usage(3, tier: "pro", device: false)))
        XCTAssertTrue(Band.shows(usage(3, tier: "pro", device: true)))
        // 一覧が出たあとに届いた少ない回数は、行を足さない
        XCTAssertNil(Band.next(shown: nil, fetched: usage(2), canGrow: false))
        XCTAssertEqual(Band.next(shown: nil, fetched: usage(2), canGrow: true), usage(2))
        // もう出ている行は、その場で数だけ替わる。戻っていたら消す
        XCTAssertEqual(Band.next(shown: usage(3), fetched: usage(2), canGrow: false), usage(2))
        XCTAssertNil(Band.next(shown: usage(3), fetched: usage(30), canGrow: true))
    }

    /// 一覧が見えている間は、画面の外でプランができても行を足さない
    func testBandGrowsOnlyWhenNothingMoves() {
        typealias V = TripPlansView
        XCTAssertFalse(V.bandCanGrow(.planChanged, cardsMade: true, status: .loaded, isOnScreen: true), "見ている一覧が下へ動く")
        XCTAssertTrue(V.bandCanGrow(.planChanged, cardsMade: true, status: .loaded, isOnScreen: false))
        XCTAssertTrue(V.bandCanGrow(.pulled, cardsMade: true, status: .loaded, isOnScreen: true))
        XCTAssertTrue(V.bandCanGrow(.opened, cardsMade: false, status: .loading, isOnScreen: true))
        XCTAssertFalse(V.bandCanGrow(.opened, cardsMade: true, status: .loading, isOnScreen: true))
        XCTAssertFalse(V.bandCanGrow(.opened, cardsMade: false, status: .loaded, isOnScreen: true))
    }

    /// 一覧の「もう一度」は、台帳も読めていなければカードも読み直す
    func testListRetryAlsoReadsCards() {
        var calls: [String] = []
        TripPlansView.retry(indexEmpty: true, cards: { calls.append("cards") }, list: { calls.append("list") })
        XCTAssertEqual(calls, ["cards", "list"])
        calls = []
        TripPlansView.retry(indexEmpty: false, cards: { calls.append("cards") }, list: { calls.append("list") })
        XCTAssertEqual(calls, ["list"], "読めているカードを骨組みに戻さない")
    }

    /// 画面の状態からカードの場所へ: まだ作っていない（nil）と、作って0枚を混ぜない
    func testEntryCardsFromScreenState() {
        typealias V = TripPlansView
        let seen = TripAIEntryMemory.Entry(cards: 2, usage: nil)
        XCTAssertEqual(V.entryCards(suggestions: nil, indexFailed: false, remembered: .init()), .loading(count: 1))
        XCTAssertEqual(V.entryCards(suggestions: nil, indexFailed: false, remembered: seen), .loading(count: 2))
        XCTAssertEqual(V.entryCards(suggestions: nil, indexFailed: true, remembered: seen), .failed(count: 2))
        XCTAssertEqual(V.entryCards(suggestions: [], indexFailed: false, remembered: seen), .ready([]))
    }

    /// 行きたい場所のカードの文: 長い順で、どれにも数が残る（入らないときに字を切らずに替える）
    func testWishlistCardHasShorterLines() {
        let lines = TripAISuggestion.wishlistSubtitles(count: 12, season: "冬")
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines.map(\.count), lines.map(\.count).sorted(by: >))
        XCTAssertTrue(lines.allSatisfy { $0.contains("12") })
        XCTAssertEqual(TripAISuggestion.wishlistSubtitles(count: 12, season: nil), Array(lines.dropFirst()))
    }

    func testEntryMemoryIsPerPerson() throws {
        let name = "trip-ai-entry-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let memory = TripAIEntryMemory(defaults: defaults)
        memory.update(for: "a") { $0.cards = 2 }
        memory.update(for: "a") { $0.usage = usage(3) }
        XCTAssertEqual(memory.entry(for: "a"), .init(cards: 2, usage: usage(3)))
        XCTAssertEqual(memory.entry(for: "b"), .init())
        XCTAssertEqual(memory.entry(for: nil), .init())
        memory.removeData(for: "a")
        XCTAssertEqual(memory.entry(for: "a"), .init())
    }

    // MARK: - 7. 写真の枠

    /// プランの組: 並んだ順、同じ所は1度、写真の無い所を抜いて4つまで
    func testPlanPhotosPickSpotsWithPhotos() throws {
        let rows = try [spot("a"), spot("b", "none"), spot("c", "full"), spot("d"), spot("e"), spot("f")]
        let lookup = TripPlanText.SpotLookup(rows)
        let items = [item("a"), item("b"), .location(slug: "金沢", note: nil), item("a"), item("c"), item("x"), item("d"), item("e"), item("f")]
        XCTAssertEqual(TripPlanText.photoSpots(for: items, lookup: lookup)?.map(\.spotId), ["a", "c", "d", "e"])
        XCTAssertEqual(TripPlanText.photoSpots(for: [item("b")], lookup: lookup), [], "写真の無い所は印")
        // 索引を読んでいる間は「まだ分からない」。撮影地だけ・空・読めなかったときは待たずに印
        XCTAssertNil(TripPlanText.photoSpots(for: items, lookup: nil))
        XCTAssertEqual(TripPlanText.photoSpots(for: items, lookup: nil, failed: true), [])
        XCTAssertEqual(TripPlanText.photoSpots(for: [.location(slug: "金沢", note: nil)], lookup: nil), [])
        XCTAssertEqual(TripPlanText.photoSpots(for: [], lookup: nil), [])
    }

    /// 画面の状態から写真の枠へ: プランのカードと、場所を選ぶ行2つ
    func testScreensPassTheirStateToTheFrame() throws {
        let lookup = try TripPlanText.SpotLookup([spot("a"), spot("b")])
        let plan = TripPlan(planId: "p", title: "", days: [TripDay(items: [item("b")]), TripDay(items: [item("a")])])
        XCTAssertEqual(TripPlansView.photos(for: plan, lookup: lookup, indexFailed: false)?.map(\.spotId), ["b", "a"], "2日目からも出す")
        XCTAssertNil(TripPlansView.photos(for: plan, lookup: nil, indexFailed: false), "読んでいる間に印を出している")
        XCTAssertEqual(TripPlansView.photos(for: plan, lookup: nil, indexFailed: true), [], "読めなかったのに待ち続ける")

        let place = try TripDraft.place(spot: spot("a"))
        XCTAssertEqual(TripCreatePickStep.photos(for: place, lookup: lookup, loaded: true)?.map(\.spotId), ["a"])
        XCTAssertNil(TripCreatePickStep.photos(for: place, lookup: nil, loaded: false))
        XCTAssertEqual(TripCreatePickStep.photos(for: place, lookup: nil, loaded: true), [])

        let choice = TripPlanText.Choice(item: item("b"), name: "b", regionLabel: nil)
        XCTAssertEqual(TripPlanPickSheet.photos(for: choice, lookup: lookup)?.map(\.spotId), ["b"])
    }

    /// 写真があると分かっている間は印を出さず、読み終えても無かった所だけ外す
    func testFrameWaitsPlainInsteadOfShowingTheSymbol() throws {
        let a = try spot("a"), b = try spot("b"), full = try spot("c", "full")
        let image = try XCTUnwrap(full.photo)
        XCTAssertEqual(Frame.face(spots: nil, loaded: .init()), .waiting)
        XCTAssertEqual(Frame.face(spots: [], loaded: .init()), .symbol)
        XCTAssertEqual(Frame.face(spots: [a, full], loaded: .init()),
                       .photos([.init(id: "a", image: nil), .init(id: "c", image: image)]), "届くまでは無地")
        XCTAssertEqual(Frame.face(spots: [a, b], loaded: .init(ids: ["a", "b"], photos: ["b": image])),
                       .photos([.init(id: "b", image: image)]))
        XCTAssertEqual(Frame.face(spots: [a], loaded: .init(ids: ["a"])), .symbol, "読めなかった所は印に戻す")
        // 別の組の読み終わりを、この組の答えにしない
        XCTAssertEqual(Frame.face(spots: [a], loaded: .init(ids: ["b"], photos: ["b": image])), .photos([.init(id: "a", image: nil)]))
    }

    /// 読むのは要る行だけ。そろっていれば読まない
    @MainActor
    func testFrameReadsOnlyWhatItNeeds() async throws {
        let a = try spot("a"), full = try spot("c", "full")
        let detail = try spot("a", "full")
        var asked: [[String]] = []
        let read = { (rows: [OfficialSpot]) async -> [OfficialSpot] in
            asked.append(rows.map(\.spotId))
            return [detail]
        }
        let loaded = await Frame.read([a, full], loaded: .init(), details: read)
        XCTAssertEqual(asked, [["a"]])
        XCTAssertEqual(loaded?.photos["a"], detail.photo)
        let again = await Frame.read([a, full], loaded: try XCTUnwrap(loaded), details: read)
        let ready = await Frame.read([full], loaded: .init(), details: read)
        XCTAssertNil(again)
        XCTAssertNil(ready)
        XCTAssertEqual(asked.count, 1, "そろっているのに読み直している")
        // 読めなかった回は、次のきっかけ（電波が戻ったなど）で読み直す
        _ = await Frame.read([a], loaded: .init(ids: ["a"]), details: read)
        XCTAssertEqual(asked.count, 2)
    }

    /// 1〜4枚の組は、枠をはみ出さず、すき間 1 で重ならない
    func testMosaicFillsTheFrame() {
        for count in 1...4 {
            let rects = Frame.rects(count: count, side: 64)
            XCTAssertEqual(rects.count, count)
            XCTAssertEqual(rects.map(\.minX).min(), 0)
            XCTAssertEqual(rects.map(\.minY).min(), 0)
            XCTAssertEqual(rects.map(\.maxX).max(), 64)
            XCTAssertEqual(rects.map(\.maxY).max(), 64)
            for (i, a) in rects.enumerated() {
                for b in rects[(i + 1)...] {
                    XCTAssertTrue(a.maxX + Frame.gap <= b.minX || b.maxX + Frame.gap <= a.minX
                                  || a.maxY + Frame.gap <= b.minY || b.maxY + Frame.gap <= a.minY, "\(count)枚で重なる")
                }
            }
        }
        XCTAssertEqual(Frame.rects(count: 3, side: 64)[0].height, 64, "3枚は左が縦長")
    }
}
