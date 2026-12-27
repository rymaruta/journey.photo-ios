import XCTest
@testable import JourneyPhoto

/// 場所の画面（撮影地、観光スポット、近くの写真、地図の一覧）と、人のページ、受信箱の軽量化
/// （2026-12-14 軽量化・札 #899）。**見た目と中身は前と同じ**で、重い計算を描き直しのたびに繰り返さない。
///
/// 作り直す中身は値で確かめ（前の式と同じ答えになること）、画面の中の配線は書いてあることで確かめる
@MainActor
final class PlaceScreensLightweightTests: XCTestCase {

    // MARK: - 部品

    private func photo(_ id: String, location: String?, likes: Int = 0, category: String? = nil,
                       lat: Double? = nil, lng: Double? = nil, spotId: String? = nil,
                       createdAt: String = "2026-01-01T00:00:00Z") throws -> Photo {
        let l = location.map { ",\"location\":\"\($0)\"" } ?? ""
        let c = category.map { ",\"category\":\"\($0)\"" } ?? ""
        let g = (lat != nil && lng != nil) ? ",\"coords\":{\"lat\":\(lat!),\"lng\":\(lng!)}" : ""
        let s = spotId.map { ",\"spotId\":\"\($0)\"" } ?? ""
        return try JSONDecoder.api.decode(Photo.self, from: Data(
            "{\"id\":\"\(id)\",\"src\":\"/uploads/\(id).jpg\",\"likes\":\(likes),\"createdAt\":\"\(createdAt)\"\(l)\(c)\(g)\(s)}".utf8))
    }

    private func spot(_ slug: String, lat: Double, lng: Double) throws -> OfficialSpot {
        let json = "{\"spotId\":\"sp_\(slug)\",\"slug\":\"\(slug)\",\"name\":\"\(slug)\",\"stage\":\"published\","
            + "\"coords\":{\"lat\":\(lat),\"lng\":\(lng)}}"
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(json.utf8))
    }

    /// パリの撮影地（3枚）と、近くの撮影地（ヴェルサイユ）と、より広い撮影地（フランス）
    private func parisPhotos() throws -> [Photo] {
        [
            try photo("a", location: "パリ, フランス", likes: 3, category: "architecture", lat: 48.86, lng: 2.35,
                      createdAt: "2026-01-03T00:00:00Z"),
            try photo("b", location: "パリ, フランス", likes: 30, category: "street", lat: 48.86, lng: 2.35,
                      createdAt: "2026-01-02T00:00:00Z"),
            try photo("c", location: "パリ, フランス", likes: 10, createdAt: "2026-01-01T00:00:00Z"),
            try photo("d", location: "フランス"),
            try photo("e", location: "ヴェルサイユ", lat: 48.80, lng: 2.13),
        ]
    }

    // MARK: - 1. 撮影地の頁（SpotDetailView）

    /// まとめて作った中身が、前の式（描き直しのたびに作っていたもの）と同じ答えになる
    func testSpotDetailDerivedMatchesTheOldFormulas() throws {
        let photos = try parisPhotos()
        let spot = try XCTUnwrap(DerivedSpot.place("パリ, フランス", in: photos))
        let dropped = ModerationSnapshot()
        let derived = SpotDetailView.Derived.make(.init(spot: spot, photos: photos, dropped: dropped))

        let linked = dropped.visible(spot.photos)
        XCTAssertEqual(derived.linked, linked)
        let place = DerivedSpot.Place(label: spot.label, slug: spot.slug, photos: linked,
                                      broader: DerivedSpot.broader(of: spot.label, in: dropped.visible(photos)),
                                      categories: DerivedSpot.categories(of: linked),
                                      coords: linked.compactMap(\.coords).first)
        XCTAssertEqual(derived.place, place)
        // 見出しの写真: いちばん押された1枚（b）を先頭に、残りを新しい順
        XCTAssertEqual(derived.hero.map(\.id), ["b", "a", "c"])
        let nearby = DerivedSpot.nearby(place, in: dropped.visible(photos))
        XCTAssertEqual(derived.nearby.map(\.place), nearby.map(\.place))
        XCTAssertEqual(derived.nearby.map(\.km), nearby.map(\.km))
        XCTAssertFalse(derived.nearby.isEmpty, "近くの撮影地（ヴェルサイユ）が出ていない")
    }

    /// 通報した写真は、地点、見出しの写真、近くの撮影地から落ちる。表紙が落ちたら残りから選び直す
    func testSpotDetailDerivedDropsReportedPhotos() throws {
        let photos = try parisPhotos()
        let spot = try XCTUnwrap(DerivedSpot.place("パリ, フランス", in: photos))
        var dropped = ModerationSnapshot()
        dropped.reported = ["b", "e"]
        let derived = SpotDetailView.Derived.make(.init(spot: spot, photos: photos, dropped: dropped))
        XCTAssertEqual(derived.linked.map(\.id), ["a", "c"])
        XCTAssertEqual(derived.hero.map(\.id), ["c", "a"], "表紙が落ちたあと、いちばん押された1枚を選び直していない")
        XCTAssertFalse(derived.place.categories.contains("street"), "落とした写真の分類が残っている")
        XCTAssertTrue(derived.nearby.isEmpty, "落とした写真だけの撮影地が近くに残っている")
    }

    /// 写真が1枚も見えない地点は、見出しの写真も座標も空（前と同じ）
    func testSpotDetailDerivedWithEverythingDropped() throws {
        let photos = try parisPhotos()
        let spot = try XCTUnwrap(DerivedSpot.place("パリ, フランス", in: photos))
        var dropped = ModerationSnapshot()
        dropped.reported = ["a", "b", "c"]
        let derived = SpotDetailView.Derived.make(.init(spot: spot, photos: photos, dropped: dropped))
        XCTAssertTrue(derived.hero.isEmpty)
        XCTAssertNil(derived.place.coords)
        XCTAssertTrue(derived.nearby.isEmpty)
    }

    /// 入力が同じなら作り直さない。落とした人が変わったら作り直す
    func testSpotDetailMemoRecomputesOnlyWhenInputsChange() throws {
        let photos = try parisPhotos()
        let spot = try XCTUnwrap(DerivedSpot.place("パリ, フランス", in: photos))
        let memo = DerivedMemo<SpotDetailView.Derived.Key, SpotDetailView.Derived>()
        var dropped = ModerationSnapshot()
        for _ in 0..<5 {
            let key = SpotDetailView.Derived.Key(spot: spot, photos: photos, dropped: dropped)
            _ = memo.value(for: key) { SpotDetailView.Derived.make(key) }
        }
        XCTAssertEqual(memo.computeCount, 1, "描き直しのたびに作り直している")
        dropped.reported = ["a"]
        let key = SpotDetailView.Derived.Key(spot: spot, photos: photos, dropped: dropped)
        let changed = memo.value(for: key) { SpotDetailView.Derived.make(key) }
        XCTAssertEqual(memo.computeCount, 2)
        XCTAssertEqual(changed.linked.map(\.id), ["b", "c"])
    }

    /// 画面は控えを通して読み、名前（`linked`・`place`・`hero`・`nearby`）はそのまま使う
    func testSpotDetailReadsThroughTheMemo() throws {
        let code = try AppSources.code("Sources/JourneyPhoto/Features/Spots/SpotDetailView.swift")
        XCTAssertTrue(code.contains("@State private var derivedMemo = DerivedMemo<Derived.Key, Derived>()"))
        XCTAssertTrue(code.contains("derivedMemo.value(for: key) { Derived.make(key) }"))
        XCTAssertTrue(code.contains("private var place: DerivedSpot.Place { derived.place }"))
        XCTAssertTrue(code.contains("private var hero: [Photo] { derived.hero }"))
        XCTAssertTrue(code.contains("private var nearby: [(place: DerivedSpot.Place, km: Double)] { derived.nearby }"))
        // 地点と近くの撮影地を、描き直しのたびに数え直さない
        XCTAssertEqual(code.components(separatedBy: "DerivedSpot.broader(").count - 1, 1)
        XCTAssertEqual(code.components(separatedBy: "DerivedSpot.nearby(").count - 1, 1)
    }

    // MARK: - 2. 近くの写真（NearbyPhotosSheet）

    /// 距離の計算は描き直し1回につき1回。マスごとの前後の写真も1回だけ作って渡す
    func testNearbySheetBindsTheFoundPhotosOnce() throws {
        let code = try AppSources.code("Sources/JourneyPhoto/Features/Map/NearbyPhotosSheet.swift")
        XCTAssertTrue(code.contains("let found = self.found\n        if photos.isEmpty && couldNotLoad {"))
    }

    // MARK: - 3. 観光スポットの頁（OfficialSpotView）

    /// 自動で結んだ写真を含むかは、前と同じ決まり（本人が選んだ `spotId` が無い写真がある）
    func testOfficialLinkedPhotosKnowsAutoLinks() throws {
        let chosen = try photo("a", location: "高屋神社", spotId: "sp_takaya")
        let auto = try photo("b", location: "高屋神社")
        XCTAssertFalse(OfficialSpotView.LinkedPhotos([chosen]).hasAuto)
        XCTAssertTrue(OfficialSpotView.LinkedPhotos([chosen, auto]).hasAuto)
        XCTAssertFalse(OfficialSpotView.LinkedPhotos([]).hasAuto)
        XCTAssertEqual(OfficialSpotView.LinkedPhotos([chosen, auto]).photos.map(\.id), ["a", "b"])
    }

    /// 結びの表、写真、落とした人のどれかが変わったら作り直す（同じなら作り直さない）
    func testOfficialLinkedKeyFollowsEveryInput() throws {
        let photos = [try photo("a", location: "高屋神社", spotId: "sp_takaya"), try photo("b", location: "高屋神社")]
        let base = OfficialSpotView.LinkedKey(photos: photos, spotId: "sp_takaya", links: .empty,
                                              dropped: ModerationSnapshot())
        XCTAssertEqual(base, OfficialSpotView.LinkedKey(photos: photos, spotId: "sp_takaya", links: .empty,
                                                        dropped: ModerationSnapshot()))
        XCTAssertNotEqual(base, OfficialSpotView.LinkedKey(photos: photos, spotId: "sp_takaya",
                                                           links: SpotPhotoLinks(links: ["b": "sp_takaya"]),
                                                           dropped: ModerationSnapshot()))
        var dropped = ModerationSnapshot()
        dropped.reported = ["a"]
        XCTAssertNotEqual(base, OfficialSpotView.LinkedKey(photos: photos, spotId: "sp_takaya", links: .empty,
                                                           dropped: dropped))
        XCTAssertNotEqual(base, OfficialSpotView.LinkedKey(photos: Array(photos.prefix(1)), spotId: "sp_takaya",
                                                           links: .empty, dropped: ModerationSnapshot()))
    }

    /// 近くの観光スポットは、同じ索引なら作り直さない。答えは前の式と同じ
    func testOfficialNearbyMemoMatchesTheIndex() throws {
        let here = try spot("takaya", lat: 34.14, lng: 133.68)
        let spots = [here, try spot("kotohira", lat: 34.18, lng: 133.81), try spot("abashiri", lat: 44.02, lng: 144.28)]
        let memo = DerivedMemo<OfficialSpotView.NearbyKey, [(spot: OfficialSpot, km: Double)]>()
        var last: [(spot: OfficialSpot, km: Double)] = []
        for _ in 0..<4 {
            last = memo.value(for: OfficialSpotView.NearbyKey(spot: here, spots: spots)) {
                OfficialSpotIndex.nearby(here, in: spots)
            }
        }
        XCTAssertEqual(memo.computeCount, 1)
        XCTAssertEqual(last.map(\.spot.slug), OfficialSpotIndex.nearby(here, in: spots).map(\.spot.slug))
        XCTAssertNotEqual(OfficialSpotView.NearbyKey(spot: here, spots: spots),
                          OfficialSpotView.NearbyKey(spot: here, spots: Array(spots.prefix(2))))
    }

    func testOfficialSpotReadsThroughTheMemos() throws {
        let code = try AppSources.code("Sources/JourneyPhoto/Features/Spots/OfficialSpotView.swift")
        XCTAssertTrue(code.contains("private var linked: [Photo] { linkedPhotos.photos }"))
        XCTAssertTrue(code.contains("private var linkedHasAuto: Bool { linkedPhotos.hasAuto }"))
        XCTAssertTrue(code.contains("@StateObject private var objectMemos = Memos()"), "頁の値を作るたびに控えが新しくなる")
        XCTAssertTrue(code.contains("objectMemos.linked).value(for: key) {"))
        XCTAssertTrue(code.contains("objectMemos.nearby).value(for: key) { OfficialSpotIndex.nearby(spot, in: spots) }"))
        XCTAssertEqual(code.components(separatedBy: "OfficialSpotIndex.nearby(").count - 1, 1)
        XCTAssertEqual(code.components(separatedBy: "SpotPhotoLinks.photos(").count - 1, 1)
    }

    /// 控えに書いても頁を描き直させない（入れ物が「変わった」と知らせると、描く → 控える → 描く の輪になる）
    func testOfficialSpotMemosDoNotAskForARedraw() throws {
        let here = try spot("takaya", lat: 34.14, lng: 133.68)
        let memos = OfficialSpotView.Memos()
        // 知らせを数えるのは本物の Combine だけ（Linux の模型は `sink` を持たない）
        #if os(iOS)
        var asked = 0
        let watching = memos.objectWillChange.sink { asked += 1 }
        defer { watching.cancel() }
        #endif
        for spots in [[here], [here, try spot("kotohira", lat: 34.18, lng: 133.81)]] {
            _ = memos.nearby.value(for: OfficialSpotView.NearbyKey(spot: here, spots: spots)) { OfficialSpotIndex.nearby(here, in: spots) }
        }
        XCTAssertEqual(memos.nearby.computeCount, 2)
        #if os(iOS)
        XCTAssertEqual(asked, 0)
        #endif
    }

    // MARK: - 4. 人のページ（UserProfileView）

    func testUserProfileFiltersShownPhotosOnce() throws {
        let code = try AppSources.code("Sources/JourneyPhoto/Features/Profile/UserProfileView.swift")
        XCTAssertTrue(code.contains("@State private var shownPhotosMemo = DerivedMemo<ShownPhotosKey, [Photo]>()"))
        XCTAssertTrue(code.contains("shownPhotosMemo.value(for: key) { dropped.visible(model.photos) }"))
        XCTAssertEqual(code.components(separatedBy: "dropped.visible(model.photos)").count - 1, 1)
    }

    /// 落とした人が変わったら絞り直す。同じなら同じ入れ物を返す
    func testUserProfileShownPhotosKey() throws {
        let photos = try parisPhotos()
        let memo = DerivedMemo<UserProfileView.ShownPhotosKey, [Photo]>()
        let key = UserProfileView.ShownPhotosKey(photos: photos, dropped: ModerationSnapshot())
        let first = memo.value(for: key) { ModerationSnapshot().visible(photos) }
        let second = memo.value(for: key) { XCTFail("同じ入力で絞り直した"); return [] }
        XCTAssertEqual(first, second)
        var dropped = ModerationSnapshot()
        dropped.reported = ["a"]
        let changed = memo.value(for: .init(photos: photos, dropped: dropped)) { dropped.visible(photos) }
        XCTAssertFalse(changed.contains { $0.id == "a" })
        XCTAssertEqual(memo.computeCount, 2)
    }

    // MARK: - 5. 受信箱（DMInboxView）

    func testInboxBuildsTheListOncePerBody() throws {
        let code = try AppSources.code("Sources/JourneyPhoto/Features/Messages/DMInboxView.swift")
        XCTAssertEqual(code.components(separatedBy: "MessagesInboxItem.merged(").count - 1, 1)
        XCTAssertFalse(code.contains("private var items: [MessagesInboxItem]"), "使わない一覧の口が残っている")
        let start = try XCTUnwrap(code.range(of: "private func list(partial: Bool) -> some View {"))
        let end = try XCTUnwrap(code.range(of: "return rows(items, requestCount: requestCount, partial: partial)", range: start.upperBound..<code.endIndex))
        let head = String(code[start.upperBound..<end.lowerBound])
        XCTAssertTrue(head.contains("let threads = self.threads"))
        XCTAssertTrue(head.contains("let items = MessagesInboxItem.merged(dms: threads, trips: trips, groups: groups)"))
        XCTAssertTrue(head.contains("let requestCount = self.requestCount"))
    }

    // MARK: - 6. 地図の一覧（MapListSheet）

    /// 鍵は一覧を変える入力を全部持つ（どれか1つが違えば作り直す）
    func testMapListKeyFollowsEveryInput() throws {
        let photos = try parisPhotos()
        let spots = [try spot("takaya", lat: 34.14, lng: 133.68)]
        let all = photos
        func key(spots: [OfficialSpot], photos: [Photo]? = nil, query: String = "", category: String? = nil,
                 aliases: [String: [String]] = [:], links: SpotPhotoLinks = .empty,
                 center: Photo.Coords? = Photo.Coords(lat: 34.0, lng: 133.0)) -> MapListSheet.ListKey {
            MapListSheet.ListKey(spots: spots, photos: photos ?? all, query: query, category: category,
                                 aliases: aliases, links: links, center: center)
        }
        let base = key(spots: spots)
        XCTAssertEqual(base, key(spots: spots))
        XCTAssertNotEqual(base, key(spots: []))
        XCTAssertNotEqual(base, key(spots: spots, photos: Array(photos.prefix(1))))
        XCTAssertNotEqual(base, key(spots: spots, query: "高屋"))
        XCTAssertNotEqual(base, key(spots: spots, category: "nature"))
        XCTAssertNotEqual(base, key(spots: spots, aliases: ["takaya": ["天空の鳥居"]]))
        XCTAssertNotEqual(base, key(spots: spots, links: SpotPhotoLinks(links: ["a": "sp_takaya"])))
        XCTAssertNotEqual(base, key(spots: spots, center: nil))
        XCTAssertNotEqual(base, key(spots: spots, center: Photo.Coords(lat: 35.0, lng: 135.0)))
    }

    /// 一覧は控えを通して作る。作り方の式（`OfficialSpotList.rows`・`RegionList.sections`）はそのまま
    func testMapListBuildsThroughTheMemos() throws {
        let code = try AppSources.code("Sources/JourneyPhoto/Features/Map/MapListSheet.swift")
        XCTAssertTrue(code.contains("let rows = spotRowsMemo.value(for: rowsKey) {"))
        XCTAssertTrue(code.contains("let sections = sectionsMemo.value(for: sectionsKey) {"))
        XCTAssertEqual(code.components(separatedBy: "OfficialSpotList.rows(").count - 1, 1)
        XCTAssertEqual(code.components(separatedBy: "RegionList.sections(").count - 1, 1)
        XCTAssertTrue(code.contains("OfficialSpotList.rows(spots, photos: model.photos, from: center, links: model.photoLinks)"))
        XCTAssertTrue(code.contains("aliases: model.spotAliases, links: model.photoLinks, from: center)"))
    }
}
