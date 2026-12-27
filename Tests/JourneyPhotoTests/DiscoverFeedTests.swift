import XCTest
@testable import JourneyPhoto

/// 発見フィードの並べ方と、端末で覚えること（頁31・2026-12-16・`DiscoverFeed`、`DiscoverFeedMemory`）。
///
/// 並べ方: 選ばれた写真が先 → 14日以内の新しい写真を3枚に1枚混ぜる → 残りは いいね、季節、近さの点の順。
/// 同じ人は2枚まで続けてよく、同じ場所は10枚に1回まで。見た写真は「ここまで」の後ろへ。
final class DiscoverFeedTests: XCTestCase {

    private let now = ISO8601DateFormatter().date(from: "2026-12-16T03:00:00Z")!

    private func photo(_ id: String, likes: Int? = nil, featured: Bool? = nil,
                       at date: String = "2026-01-01T00:00:00Z", taken: String? = nil,
                       title: String? = nil, user: String? = "u", group: String? = nil, location: String? = nil,
                       spot: String? = nil, coords: (Double, Double)? = nil,
                       audience: String? = nil, published: Bool? = nil) throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x/\(id).jpg\"", "\"createdAt\":\"\(date)\""]
        if let likes { fields.append("\"likes\":\(likes)") }
        if let featured { fields.append("\"featured\":\(featured)") }
        if let taken { fields.append("\"date\":\"\(taken)\"") }
        if let title { fields.append("\"title\":\"\(title)\"") }
        if let user { fields.append("\"userId\":\"\(user)\"") }
        if let group { fields.append("\"groupId\":\"\(group)\"") }
        if let location { fields.append("\"location\":\"\(location)\"") }
        if let spot { fields.append("\"spotId\":\"\(spot)\"") }
        if let coords { fields.append("\"coords\":{\"lat\":\(coords.0),\"lng\":\(coords.1)}") }
        if let audience { fields.append("\"audience\":\"\(audience)\"") }
        if let published { fields.append("\"published\":\(published)") }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    private func context(viewer: String? = nil, seen: Set<String> = [], hidden: Set<String> = [],
                         near: Photo.Coords? = nil) -> DiscoverFeed.Context {
        DiscoverFeed.Context(now: now, viewerId: viewer, seen: seen, hidden: hidden, near: near)
    }

    private func ids(_ photos: [Photo]) -> [String] { photos.map(\.id) }

    // MARK: - 出す写真

    /// 自分の写真、表示しないにした写真、公開でない写真は出さない。1つの投稿からは1枚
    func testEligibleDropsOwnHiddenPrivateAndGroupDuplicates() throws {
        let photos = [
            try photo("mine", user: "me"),
            try photo("hidden", user: "a"),
            try photo("friends", user: "b", audience: "followers"),
            try photo("draft", user: "c", published: false),
            try photo("g1", user: "d", group: "trip"),
            try photo("g2", user: "d", group: "trip"),
            try photo("ok", user: "e"),
        ]
        let shown = DiscoverFeed.eligible(photos, viewerId: "me", hidden: ["hidden"])
        XCTAssertEqual(ids(shown), ["g1", "ok"])
    }

    // MARK: - 並び

    /// 選ばれた写真がいちばん先（いいねが多い写真より前）
    func testFeaturedComesFirst() throws {
        let photos = [
            try photo("popular", likes: 500, user: "a"),
            try photo("picked", likes: 0, featured: true, user: "b"),
        ]
        XCTAssertEqual(ids(DiscoverFeed.arrange(photos, context: context()).fresh), ["picked", "popular"])
    }

    /// 14日以内の写真は3枚に1枚の所に新しい順で入る
    func testRecentPhotosFillEveryThirdSlot() throws {
        let old = try (1...4).map { try photo("old\($0)", likes: 10 - $0, user: "o\($0)") }
        let recent = [
            try photo("new1", at: "2026-12-15T00:00:00Z", user: "n1"),
            try photo("new2", at: "2026-12-10T00:00:00Z", user: "n2"),
        ]
        let order = ids(DiscoverFeed.arrange(old + recent, context: context()).fresh)
        XCTAssertEqual(order, ["old1", "old2", "new1", "old3", "old4", "new2"])
    }

    /// 同じ人は2枚までしか続かない（ほかの人の写真を挟む）
    func testSamePersonRunsAtMostTwo() throws {
        let photos = [
            try photo("a1", likes: 9, user: "a"),
            try photo("a2", likes: 8, user: "a"),
            try photo("a3", likes: 7, user: "a"),
            try photo("b1", likes: 1, user: "b"),
        ]
        XCTAssertEqual(ids(DiscoverFeed.arrange(photos, context: context()).fresh), ["a1", "a2", "b1", "a3"])
    }

    /// 同じ場所は近くに出さない。合う写真が無いときは落とさずに後ろへ出す
    func testSamePlaceIsSpacedButNeverDropped() throws {
        let photos = [
            try photo("p1", likes: 9, user: "a", spot: "fuji"),
            try photo("p2", likes: 8, user: "b", spot: "fuji"),
            try photo("q1", likes: 1, user: "c", location: "京都"),
        ]
        let order = ids(DiscoverFeed.arrange(photos, context: context()).fresh)
        XCTAssertEqual(order, ["p1", "q1", "p2"])
    }

    /// 季節（撮った月が今の月の前後1か月）と近さ（50km 以内）で点が上がる
    func testSeasonAndNearnessRaiseScore() throws {
        let tokyo = Photo.Coords(lat: 35.68, lng: 139.76)
        let winter = try photo("winter", taken: "2025-01-05", user: "a")
        let summer = try photo("summer", taken: "2025-07-05", user: "b")
        let near = try photo("near", taken: "2025-07-05", user: "c", coords: (35.70, 139.70))
        XCTAssertGreaterThan(DiscoverFeed.score(winter, month: 12, near: nil),
                             DiscoverFeed.score(summer, month: 12, near: nil))
        XCTAssertGreaterThan(DiscoverFeed.score(near, month: 12, near: tokyo),
                             DiscoverFeed.score(summer, month: 12, near: tokyo))
    }

    /// 12月と1月の差は1（年をまたいでも季節が合う）
    func testMonthGapWrapsAroundTheYear() {
        XCTAssertEqual(DiscoverFeed.monthGap(12, 1), 1)
        XCTAssertEqual(DiscoverFeed.monthGap(1, 7), 6)
        XCTAssertEqual(DiscoverFeed.monthGap(3, 3), 0)
    }

    /// 見た写真は後ろの段（「ここまで」の後）へ
    func testSeenPhotosMoveBehindTheEnd() throws {
        let photos = [
            try photo("a", likes: 9, user: "a"),
            try photo("b", likes: 1, user: "b"),
        ]
        let arranged = DiscoverFeed.arrange(photos, context: context(seen: ["a"]))
        XCTAssertEqual(ids(arranged.fresh), ["b"])
        XCTAssertEqual(ids(arranged.seen), ["a"])
    }

    /// 🔴 一覧が入れ替わっても、見ていた1枚の次に新しい写真が続く（見ている1枚は「見た写真」なので、
    /// そのままだと「ここまで」の後ろへ移り、次に新しい写真が来なかった）
    func testRearrangingContinuesFromTheViewedPhoto() throws {
        let photos = try ["a", "b", "c"].map { try photo($0, user: $0) }
        let before = DiscoverFeed.Arranged(fresh: [photos[0], photos[1]], seen: [])
        let next = DiscoverFeed.Arranged(fresh: [photos[1], photos[2]], seen: [photos[0]])
        let out = DiscoverFeed.settled(next, before: before, viewing: "a", sameViewer: true, restarted: false)
        XCTAssertEqual(ids(out.arranged.fresh), ["a", "b", "c"])
        XCTAssertTrue(out.arranged.seen.isEmpty)
        XCTAssertEqual(out.current, "a")
    }

    /// 「ここまで」の後ろ（前に見た写真）を見ていた回は、並びを崩さない。長く離れて戻った回は続ける
    func testRearrangingKeepsTheSeenSideUnlessRestarted() throws {
        let photos = try ["a", "b", "c"].map { try photo($0, user: $0) }
        let before = DiscoverFeed.Arranged(fresh: [photos[1]], seen: [photos[0]])
        let next = DiscoverFeed.Arranged(fresh: [photos[2], photos[1]], seen: [photos[0]])
        let kept = DiscoverFeed.settled(next, before: before, viewing: "a", sameViewer: true, restarted: false)
        XCTAssertEqual(kept.arranged, next)
        XCTAssertEqual(kept.current, "a")
        let back = DiscoverFeed.settled(next, before: before, viewing: "a", sameViewer: true, restarted: true)
        XCTAssertEqual(ids(back.arranged.fresh), ["a", "c", "b"])
    }

    /// 人が替わった・見ていた1枚が消えた・初めて並べた回は先頭から
    func testRearrangingStartsOverForAnotherViewer() throws {
        let photos = try ["a", "b"].map { try photo($0, user: $0) }
        let before = DiscoverFeed.Arranged(fresh: photos, seen: [])
        let next = DiscoverFeed.Arranged(fresh: [photos[1]], seen: [photos[0]])
        let other = DiscoverFeed.settled(next, before: before, viewing: "a", sameViewer: false, restarted: true)
        XCTAssertEqual(other.arranged, next, "前の人が見ていた1枚を引き継いだ")
        XCTAssertEqual(other.current, "b")
        XCTAssertEqual(DiscoverFeed.settled(next, before: before, viewing: "gone", sameViewer: true, restarted: false).current, "b")
        let onlySeen = DiscoverFeed.Arranged(fresh: [], seen: [photos[0]])
        XCTAssertEqual(DiscoverFeed.settled(onlySeen, before: onlySeen, viewing: nil, sameViewer: true, restarted: false).current, "a")
    }

    /// 起動直後にログインの確かめが終わっただけなら同じ人。別の人・ログアウトは違う人
    func testViewerIsTheSameWhileSignInSettles() {
        XCTAssertTrue(DiscoverFeed.sameViewer(before: nil, now: "me"), "確かめが終わると見ていた写真から飛ぶ")
        XCTAssertTrue(DiscoverFeed.sameViewer(before: "me", now: "me"))
        XCTAssertFalse(DiscoverFeed.sameViewer(before: "me", now: "other"))
        XCTAssertFalse(DiscoverFeed.sameViewer(before: "me", now: nil))
    }

    /// 同じ日なら何度並べても同じ。点の同じ写真の順は日で変わる
    func testOrderIsStableWithinADay() throws {
        let photos = try (1...12).map { try photo("s\($0)", user: "u\($0)") }
        let first = ids(DiscoverFeed.arrange(photos, context: context()).fresh)
        let again = ids(DiscoverFeed.arrange(photos.reversed(), context: context()).fresh)
        XCTAssertEqual(first, again)
        var tomorrow = context()
        tomorrow.now = now.addingTimeInterval(86_400)
        XCTAssertNotEqual(first, ids(DiscoverFeed.arrange(photos, context: tomorrow).fresh))
    }

    func testDayKeyUsesJapanTime() {
        // 日本の 12/16 の 0時半は、世界時ではまだ 12/15
        let date = ISO8601DateFormatter().date(from: "2026-12-15T15:30:00Z")!
        XCTAssertEqual(DiscoverFeed.dayKey(date, calendar: DiscoverFeed.japanCalendar), "2026-12-16")
    }

    func testDominantColorParsing() {
        let rgb = DiscoverFeed.rgb("#FF8000")
        XCTAssertEqual(rgb?.red, 1)
        XCTAssertEqual(rgb?.blue, 0)
        XCTAssertNil(DiscoverFeed.rgb("nope"))
        XCTAssertNil(DiscoverFeed.rgb(nil))
    }

    // MARK: - 題の行と読み上げ

    /// 題の行の字。題があればそのまま（長い題も切らずに渡す。切るのは画面）。無い・空白だけ・サーバーが入れた「無題」は「写真とコメント」
    func testTitleLineShowsTheTitleOrAFallback() throws {
        let fallback = L("写真とコメント", "Photo and comments")
        XCTAssertEqual(DiscoverFeed.titleLine(try photo("a", title: " 白鳥と湖 ", location: "屈斜路湖"), place: "屈斜路湖"), "白鳥と湖")
        let long = String(repeating: "朝の光が差しこむ", count: 20)
        XCTAssertEqual(DiscoverFeed.titleLine(try photo("b", title: long), place: "清水寺"), long)
        for title in [nil, "", "  ", "　", "無題", "Untitled"] {
            XCTAssertEqual(DiscoverFeed.titleLine(try photo("c", title: title), place: "清水寺"), fallback, "\(title ?? "nil")")
            XCTAssertEqual(DiscoverFeed.titleLine(try photo("c", title: title), place: ""), fallback, "場所も無い写真")
        }
    }

    /// 場所の名前と同じ題は、すぐ上の行の繰り返しになるので出さない。場所の名前を含むだけの題は出す
    func testTitleLineDoesNotRepeatThePlace() throws {
        let fallback = L("写真とコメント", "Photo and comments")
        XCTAssertEqual(DiscoverFeed.titleLine(try photo("a", title: "清水寺", location: "京都"), place: "清水寺"), fallback)
        XCTAssertEqual(DiscoverFeed.titleLine(try photo("b", title: "パリ, フランス", location: "パリ, フランス"), place: "パリ"), fallback)
        XCTAssertEqual(DiscoverFeed.titleLine(try photo("c", title: "paris"), place: "Paris"), fallback)
        XCTAssertEqual(DiscoverFeed.titleLine(try photo("d", title: "清水寺の朝"), place: "清水寺"), "清水寺の朝")
    }

    /// 場所の名前の下の地域: 結んだ観光スポットは台帳の県と市、ほかは撮影地に書かれた残り。場所の名前は繰り返さない
    func testRegionUnderThePlace() throws {
        let spot = try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            #"{"spotId":"s","slug":"kiyomizu","name":"清水寺","stage":"published","region":{"prefecture":"京都府","city":"京都市"}}"#.utf8))
        XCTAssertEqual(DiscoverFeed.region(try photo("a", location: "京都"), spot: spot, place: "清水寺"), spot.regionLabel)
        XCTAssertNotNil(spot.regionLabel)
        func region(_ location: String?) throws -> String? {
            let shown = try photo("b", location: location)
            return DiscoverFeed.region(shown, spot: nil, place: HomeTileText.place(shown.location))
        }
        XCTAssertEqual(try region("パリ, フランス"), "フランス")
        XCTAssertEqual(try region("蔵王キツネ村, 福岡八宮, 白石市, 宮城県, 989-0733, 日本"), "宮城県白石市")
        XCTAssertNil(try region("金沢"))
        XCTAssertNil(try region("金沢, 金沢"))
        XCTAssertNil(try region(nil))
    }

    /// 1枚の読み上げは、題が場所の名前を含むとき場所を2度読まない
    func testSpokenDoesNotRepeatThePlace() throws {
        let separator = L("、", ", ")
        XCTAssertEqual(DiscoverFeed.spoken(photo: try photo("a", title: "清水寺"), place: "清水寺", byline: "あおい"),
                       "清水寺\(separator)あおい")
        XCTAssertEqual(DiscoverFeed.spoken(photo: try photo("b", title: "朝の舞台"), place: "清水寺", byline: "あおい"),
                       ["清水寺", "朝の舞台", "あおい"].joined(separator: separator))
        XCTAssertEqual(DiscoverFeed.spoken(photo: try photo("b", title: "朝の舞台"), place: "清水寺", region: "京都府", byline: "あおい"),
                       ["清水寺", "京都府", "朝の舞台", "あおい"].joined(separator: separator))
        let untitled = DiscoverFeed.spoken(photo: try photo("c", location: "金沢"), place: "金沢", byline: "")
        XCTAssertEqual(untitled.components(separatedBy: "金沢").count, 2, untitled)
        // 題が無く、撮影地が「パリ, フランス」の写真は、地域も2度読まない
        let paris = try photo("d", location: "パリ, フランス")
        let region = DiscoverFeed.region(paris, spot: nil, place: "パリ")
        XCTAssertEqual(region, "フランス", "前提")
        let spoken = DiscoverFeed.spoken(photo: paris, place: "パリ", region: region, byline: "あおい")
        XCTAssertEqual(spoken, [paris.accessibilityText, "あおい"].joined(separator: separator))
        XCTAssertEqual(spoken.components(separatedBy: "フランス").count, 2, spoken)
    }

    /// 横の写真は、右の列に重ならず、1枚の上の端からも出ず、縦横比も変わらない（切らない）。
    /// 見えている高さは、画面から上の安全域、切り替え 44、タブバー（下の安全域を含む）を引いた分
    func testLandscapePhotoStaysAboveTheColumn() {
        let pages = [("375×667", CGSize(width: 375, height: 667 - 20 - 44 - 49)),
                     ("390×844", CGSize(width: 390, height: 844 - 47 - 44 - 83))]
        for (name, page) in pages {
            for ratio: CGFloat in [1.06, 4.0 / 3, 1.5, 16.0 / 9, 3] {
                for buttons in 1...4 {
                    let placed = DiscoverColumnMetrics.landscapePhoto(in: page, ratio: ratio, buttons: buttons)
                    let top = (page.height - placed.size.height) / 2 + placed.offsetY
                    let columnTop = page.height - 24 - CGFloat(buttons * 44 + (buttons - 1) * 12)
                    let what = "\(name) 比 \(ratio) ボタン \(buttons)"
                    XCTAssertLessThanOrEqual(top + placed.size.height, columnTop - 8 + 0.01, "\(what): 列に重なる")
                    XCTAssertGreaterThanOrEqual(top, -0.01, "\(what): 上の端から出る")
                    XCTAssertEqual(placed.size.width / placed.size.height, ratio, accuracy: 0.001, "\(what): 形が変わる")
                    XCTAssertLessThanOrEqual(placed.size.width, page.width, what)
                }
            }
        }
    }

    /// よくある 3:2 の写真は、どちらの画面でも横幅いっぱいのまま。列に届かない大きい画面では、今までの位置（高さの 8%）のまま
    func testLandscapePhotoKeepsItsWidthAndPlace() {
        let small = DiscoverColumnMetrics.landscapePhoto(in: CGSize(width: 375, height: 554), ratio: 1.5, buttons: 4)
        XCTAssertEqual(small.size, CGSize(width: 375, height: 250))
        XCTAssertLessThan(small.offsetY, -554 * 0.08, "列の分だけ上がっていない")
        let large = DiscoverColumnMetrics.landscapePhoto(in: CGSize(width: 390, height: 670), ratio: 1.5, buttons: 4)
        XCTAssertEqual(large.size, CGSize(width: 390, height: 260))
        XCTAssertEqual(large.offsetY, -670 * 0.08, accuracy: 0.01)
    }

    /// 大きさがまだ決まらない回（0×0）でも、負の大きさを返さない
    func testLandscapePhotoBeforeLayout() {
        let placed = DiscoverColumnMetrics.landscapePhoto(in: .zero, ratio: 1.5, buttons: 4)
        XCTAssertEqual(placed.size, .zero)
        XCTAssertEqual(placed.offsetY, 0)
    }

    /// 題の行は、撮った人の名前の広げた当たりが終わる所から始まり、字の段の下の余白の中で 44 に届く
    func testTitleRowTapAreaStartsBelowTheByline() {
        XCTAssertEqual(JPSpace.xxs + DiscoverFeedView.titleTapGap, DiscoverFeedView.bylineTapSlack)
        XCTAssertLessThanOrEqual(DiscoverFeedView.titleTapSlack, JPSpace.xl, "当たりが1枚の下の端から出る")
    }

    // MARK: - 端末で覚えること

    private func freshDefaults() -> UserDefaults {
        let name = "DiscoverFeedTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        // 片づけでは名前だけを持つ（UserDefaults を閉じ込めると、並行処理の確かめで落ちる）
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return defaults
    }

    /// 初めてはフィードで開く。選んだ方を人ごとに覚える
    func testSideDefaultsToFeedAndIsPerPerson() {
        let memory = DiscoverFeedMemory(defaults: freshDefaults())
        XCTAssertEqual(memory.side(for: "a"), .feed)
        memory.setSide(.list, for: "a")
        XCTAssertEqual(memory.side(for: "a"), .list)
        XCTAssertEqual(memory.side(for: "b"), .feed)
        XCTAssertEqual(memory.side(for: nil), .feed)
    }

    /// ログインを確かめている間に開く見方（この端末で最後に見ていた方・2026-12-22）。人ごとの覚えは変えない
    func testLastSideIsForTheDeviceOnly() {
        let memory = DiscoverFeedMemory(defaults: freshDefaults())
        XCTAssertEqual(memory.lastSide, .feed)
        memory.noteLastSide(.list)
        XCTAssertEqual(memory.lastSide, .list)
        XCTAssertEqual(memory.side(for: "a"), .feed)
        XCTAssertEqual(memory.side(for: nil), .feed)
    }

    /// 見た印は新しい順に上限まで。同じ写真は後ろへ移る
    func testSeenIsCappedAndDeduplicated() {
        let memory = DiscoverFeedMemory(defaults: freshDefaults())
        memory.markSeen(["x", "y"], for: "a")
        memory.markSeen(["x"], for: "a")
        XCTAssertEqual(memory.seen(for: "a"), ["y", "x"])
        memory.markSeen((0..<(DiscoverFeedMemory.seenLimit + 10)).map { "p\($0)" }, for: "a")
        let seen = memory.seen(for: "a")
        XCTAssertEqual(seen.count, DiscoverFeedMemory.seenLimit)
        XCTAssertEqual(seen.last, "p\(DiscoverFeedMemory.seenLimit + 9)")
    }

    /// 表示しないにした写真は並びから外れ、退会で全部消える
    func testHiddenIsRememberedAndRemovedWithAccount() throws {
        let defaults = freshDefaults()
        let memory = DiscoverFeedMemory(defaults: defaults)
        memory.hide("h", for: "a")
        memory.setSide(.list, for: "a")
        memory.markSeen(["s"], for: "a")
        XCTAssertEqual(memory.hidden(for: "a"), ["h"])
        let arranged = DiscoverFeed.arrange([try photo("h", user: "z")],
                                            context: context(hidden: Set(memory.hidden(for: "a"))))
        XCTAssertTrue(arranged.isEmpty)
        memory.removeAll(for: "a")
        XCTAssertEqual(memory.hidden(for: "a"), [])
        XCTAssertEqual(memory.seen(for: "a"), [])
        XCTAssertEqual(memory.side(for: "a"), .feed)
    }
}
