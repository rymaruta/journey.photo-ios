import XCTest
@testable import JourneyPhoto

/// 行きたい場所の観光スポットの索引の読み具合（札 #1108）。
/// 読めなかった回と読んでいる途中に、ローマ字の仮の名前を出さない。載っていないと言えるのは、いまの索引を読み終えてから
@MainActor
final class WishSpotIndexTests: XCTestCase {

    private typealias Read = OfficialSpotService.IndexRead
    private let keys: Set<String> = ["SPOT-takaya-jinja", "SPOT-fushimi-inari", "arashiyama"]

    private func spot(_ slug: String, _ name: String) throws -> OfficialSpot {
        try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            "{\"spotId\":\"sp_\(slug)\",\"slug\":\"\(slug)\",\"name\":\"\(name)\",\"stage\":\"published\"}".utf8))
    }

    /// 決めた順に答える索引。答えが尽きたら失敗
    private actor Source {
        private var answers: [Read?]
        private(set) var asked: [Bool] = []
        init(_ answers: [Read?]) { self.answers = answers }

        func read(_ waits: Bool) throws -> Read {
            asked.append(waits)
            guard !answers.isEmpty, let answer = answers.removeFirst() else { throw APIError.unreachable }
            return answer
        }
    }

    /// 読んで、進むたびの並び（行の名前と読み具合）を残す
    private func load(_ index: inout WishSpotIndex, _ source: Source,
                      keys: Set<String>? = nil) async -> [WishSpotIndex.Listing] {
        let keys = keys ?? self.keys
        var now = index
        var seen: [WishSpotIndex.Listing] = []
        await WishSpotIndex.load(keys: keys, from: index, read: { try await source.read($0) }, apply: {
            now.apply($0)
            seen.append(now.listing(keys: keys))
        })
        index = now
        return seen
    }

    func testFailureNeverShowsTheRomajiName() async {
        var index = WishSpotIndex()
        XCTAssertEqual(index.listing(keys: keys).phase, .firstRead)
        let seen = await load(&index, Source([]))
        XCTAssertEqual(seen.last?.phase, .failed)
        XCTAssertEqual(seen.last?.withheld, 2)
        XCTAssertTrue(seen.allSatisfy(\.rows.isEmpty), "読めていないのに仮の名前の行を出している")
    }

    /// 「もう一度」: 読み直している間は失敗の帯のまま、読めたら並ぶ
    func testRetryRecovers() async throws {
        var index = WishSpotIndex()
        _ = await load(&index, Source([]))
        let rows = [try spot("takaya-jinja", "高屋神社"), try spot("fushimi-inari", "伏見稲荷大社")]
        let seen = await load(&index, Source([Read(rows: rows, isPrevious: false)]))
        XCTAssertEqual(seen.map(\.phase), [.retrying, .current])
        XCTAssertEqual(Set(seen.last?.rows.map(\.name) ?? []), ["高屋神社", "伏見稲荷大社"])
    }

    /// いまの索引に本当に無い場所だけ、仮の名前で行を出す（外せるように）
    func testMissingFromTheCurrentIndexKeepsARow() async throws {
        var index = WishSpotIndex()
        let seen = await load(&index, Source([Read(rows: [try spot("fushimi-inari", "伏見稲荷大社")], isPrevious: false)]))
        XCTAssertEqual(seen.last?.rows.map(\.name), ["伏見稲荷大社", "takaya jinja"])
        XCTAssertEqual(seen.last?.phase, .current)
    }

    /// 前回の索引に全部載っていれば、すぐ並べて通信の終わりを待たない
    func testPreviousIndexIsEnough() async throws {
        var index = WishSpotIndex()
        let source = Source([Read(rows: [try spot("takaya-jinja", "高屋神社"), try spot("fushimi-inari", "伏見稲荷大社")],
                                  isPrevious: true)])
        let seen = await load(&index, source)
        XCTAssertEqual(seen.last?.rows.count, 2)
        XCTAssertEqual(seen.last?.phase, .current, "全部並んでいるのに読み具合を言っている")
        let asked = await source.asked
        XCTAssertEqual(asked, [false])
    }

    /// 前回の索引に載っていない場所があれば、載っている分をすぐ並べ、続けて最新を待つ
    func testPreviousIndexThenLatest() async throws {
        let fushimi = try spot("fushimi-inari", "伏見稲荷大社")
        let previous = Read(rows: [fushimi], isPrevious: true)
        var index = WishSpotIndex()
        let seen = await load(&index, Source([previous, Read(rows: [fushimi, try spot("takaya-jinja", "高屋神社")], isPrevious: false)]))
        XCTAssertEqual(seen.map(\.phase), [.firstRead, .catchingUp, .current])
        XCTAssertEqual(seen[1].rows.map(\.name), ["伏見稲荷大社"])
        XCTAssertEqual(seen[2].rows.count, 2)

        var offline = WishSpotIndex()
        let kept = await load(&offline, Source([previous, previous]))
        XCTAssertEqual(kept.last?.phase, .failed, "前回の索引に無いだけの場所を「無い」と決めている")
        XCTAssertEqual(kept.last?.rows.map(\.name), ["伏見稲荷大社"], "読めている場所まで消している")
    }

    /// 地図が読んである索引で足りれば読まない
    func testSeededIndexIsNotReadAgain() async throws {
        let rows = [try spot("takaya-jinja", "高屋神社"), try spot("fushimi-inari", "伏見稲荷大社")]
        for isCurrent in [true, false] {
            var index = WishSpotIndex(spots: rows, isCurrent: isCurrent)
            let source = Source([])
            let seen = await load(&index, source)
            let asked = await source.asked
            XCTAssertTrue(seen.isEmpty && asked.isEmpty)
            XCTAssertEqual(index.listing(keys: keys).phase, .current)
        }
    }

    /// 空の索引は読めていない扱い。壊れた鍵は待たずに並べる（外せるように）
    func testEmptyIndexAndBrokenKey() async {
        var index = WishSpotIndex()
        let seen = await load(&index, Source([Read(rows: [], isPrevious: false)]))
        XCTAssertEqual(seen.last?.phase, .failed)
        XCTAssertEqual(index.listing(keys: ["SPOT-"]).rows.count, 1)
        XCTAssertEqual(index.listing(keys: ["SPOT-"]).phase, .current)
    }

    // MARK: - 画面の出し分け

    func testMyPageState() {
        func state(_ count: Int, _ spots: WishSpotIndex.Phase) -> ProfileSections.WishlistState {
            ProfileSections.wishlist(wantedCount: count, savedIdCount: 2, loaded: true, sourceFailed: false, spots: spots)
        }
        XCTAssertEqual(state(1, .firstRead), .loading, "あとから行が増える並びを先に出している")
        XCTAssertEqual(state(0, .catchingUp), .loading)
        XCTAssertEqual(state(0, .failed), .couldNotLoad, "読めなかったのに「まだありません」と言う")
        XCTAssertEqual(state(0, .retrying), .couldNotLoad)
        XCTAssertEqual(state(1, .failed), .list)
    }

    /// 撮影地だけを入れている人が公開の写真を読めなかった回に、メニューの地図で「まだありません」と言わない
    func testWishlistMapNeverSaysEmptyWhenPhotosFailed() {
        func shown(photosKnown: Bool, keyCount: Int, _ phase: WishSpotIndex.Phase = .current) -> ProfileSections.WishlistState {
            WishlistMapScreen.Shown(split: SavedSpotsMap.split(places: [], officialRows: []), phase: phase,
                                    photosKnown: photosKnown, keyCount: keyCount).state
        }
        XCTAssertEqual(shown(photosKnown: false, keyCount: 2), .couldNotLoad)
        XCTAssertEqual(shown(photosKnown: true, keyCount: 2), .empty)
        XCTAssertEqual(shown(photosKnown: false, keyCount: 0), .empty, "1つも入れていない人に失敗と言う")
        XCTAssertEqual(shown(photosKnown: false, keyCount: 2, .catchingUp), .loading, "まだ読んでいるのに失敗と言い切っている")
        XCTAssertEqual(WishSpotIndexText.errorTitle(.current), "行きたい場所を読み込めませんでした")
        XCTAssertEqual(WishSpotIndexText.errorTitle(.retrying), "観光スポットを読み込めませんでした")
    }

    func testBandWords() {
        XCTAssertNil(WishSpotIndexText.band(.current, hasSpots: true))
        XCTAssertNil(WishSpotIndexText.band(.firstRead, hasSpots: false))
        XCTAssertEqual(WishSpotIndexText.band(.failed, hasSpots: false), "観光スポットを読み込めませんでした")
        XCTAssertEqual(WishSpotIndexText.band(.failed, hasSpots: true), "一部の観光スポットを読み込めませんでした")
        XCTAssertEqual(WishSpotIndexText.band(.catchingUp, hasSpots: true), "観光スポットを読み込んでいます")
    }

    /// Pro の1行: Pro でないと分かった人に、観光スポットの行があるときだけ
    func testProLine() throws {
        let row = OfficialWishlist.rows(keys: ["SPOT-takaya-jinja"], index: [try spot("takaya-jinja", "高屋神社")])
        let items = row.map(SavedSpotsMap.item)
        XCTAssertTrue(MapWishlistSheetText.showsProLine(needsPro: true, items: items, spots: .current))
        XCTAssertFalse(MapWishlistSheetText.showsProLine(needsPro: false, items: items, spots: .current))
        XCTAssertFalse(MapWishlistSheetText.showsProLine(needsPro: true, items: [], spots: .current))
        XCTAssertFalse(MapWishlistSheetText.showsProLine(needsPro: true, items: items, spots: .failed))
        let gone = OfficialWishlist.rows(keys: ["SPOT-gone"], index: []).map(SavedSpotsMap.item)
        XCTAssertFalse(MapWishlistSheetText.showsProLine(needsPro: true, items: gone, spots: .current))
    }

    /// Pro かどうかを読んでいる途中、読めなかった回、Pro の人は「Pro でない」にしない
    func testWeatherForProfile() throws {
        func profile(_ pro: String) throws -> UserProfile {
            try JSONDecoder.api.decode(UserProfile.self, from: Data("{\"userId\":\"u\",\"pro\":\(pro)}".utf8))
        }
        XCTAssertEqual(MapWishlistSheet.Weather.withoutForecast(nil), .none)
        XCTAssertEqual(MapWishlistSheet.Weather.withoutForecast(try profile("false")), .needsPro)
        XCTAssertEqual(MapWishlistSheet.Weather.withoutForecast(try profile("true")), .none)
    }
}
