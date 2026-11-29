import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 写真の無い観光スポットへの「この観光スポットの最初の1枚に」の誘い（2026-11-29・集客の計画の案3・`FirstPhotoInvite`）
final class FirstPhotoInviteTests: XCTestCase {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    /// 2026-11-03 09:00 JST
    private let base = Date(timeIntervalSince1970: 1_793_664_000)

    /// 索引の行。`pagePhotos` は Web の印（代表写真か作例がある）。nil は印を持たない古い索引の行
    private func spot(_ id: String, lat: Double, lng: Double, stage: String = "published",
                      pagePhotos: Bool? = false) throws -> OfficialSpot {
        var json = "{\"spotId\":\"\(id)\",\"slug\":\"\(id)\",\"name\":\"名所\(id)\",\"stage\":\"\(stage)\","
            + "\"coords\":{\"lat\":\(lat),\"lng\":\(lng)}"
        if let pagePhotos { json += ",\"pagePhotos\":\(pagePhotos)" }
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data((json + "}").utf8))
    }

    private func photo(_ id: String, spotId: String? = nil) throws -> Photo {
        var obj: [String: Any] = ["id": id, "src": "https://example.com/\(id).jpg"]
        if let spotId { obj["spotId"] = spotId }
        return try JSONDecoder.api.decode(Photo.self, from: JSONSerialization.data(withJSONObject: obj))
    }

    private func shot(_ id: String, hours: Double, lat: Double?, lng: Double?) -> LibraryShot {
        LibraryShot(id: id, date: base.addingTimeInterval(hours * 3600), lat: lat, lng: lng)
    }

    private func trip(_ id: String, _ shots: [LibraryShot]) -> LibraryTrip {
        let dates = shots.map(\.date)
        return LibraryTrip(id: id, shots: shots, start: dates.min() ?? base, end: dates.max() ?? base, days: [],
                           center: nil, timeZone: tokyo)
    }

    /// 結びの表（中身のある表＝読めた）
    private func links(_ map: [String: String] = ["other-photo": "elsewhere"]) -> SpotPhotoLinks {
        SpotPhotoLinks(links: map)
    }

    private func input(trips: [LibraryTrip], spots: [OfficialSpot], photos: [Photo] = [], known: Bool = true,
                       links: SpotPhotoLinks? = nil, offline: Bool = false, declined: Set<String> = []) -> FirstPhotoInvite.Input {
        FirstPhotoInvite.Input(trips: trips, spots: spots, photos: photos, photosKnown: known,
                               links: links ?? self.links(), offline: offline, declined: declined)
    }

    // MARK: - 候補が1件

    /// 写真の無い観光スポットの近くで撮った本人の写真なら誘う（写真と観光スポットと距離）
    func testInvitesWhenOwnPhotoIsNearSpotWithoutPhotos() throws {
        let kenroku = try spot("kenrokuen", lat: 36.5621, lng: 136.6627)
        let t = trip("t1", [shot("a", hours: 0, lat: 36.5625, lng: 136.6620)])
        let hit = try XCTUnwrap(FirstPhotoInvite.pick(input(trips: [t], spots: [kenroku])))
        XCTAssertEqual(hit.spot.spotId, "kenrokuen")
        XCTAssertEqual(hit.shot.id, "a")
        XCTAssertEqual(hit.trip.id, "t1")
        XCTAssertLessThan(hit.km, 0.2)
    }

    /// 🔴 写真のある観光スポットには誘わない（本人が選んだ `spotId` も、自動の結びも数える・観光スポットの頁と同じ数え方）
    func testSkipsSpotsThatAlreadyHavePhotos() throws {
        let kenroku = try spot("kenrokuen", lat: 36.5621, lng: 136.6627)
        let t = trip("t1", [shot("a", hours: 0, lat: 36.5625, lng: 136.6620)])
        XCTAssertNil(FirstPhotoInvite.pick(input(trips: [t], spots: [kenroku], photos: [try photo("p1", spotId: "kenrokuen")])),
                     "本人が観光スポットを選んだ写真があるのに「まだ写真がありません」と言った")
        XCTAssertNil(FirstPhotoInvite.pick(input(trips: [t], spots: [kenroku], photos: [try photo("p2")],
                                                 links: links(["p2": "kenrokuen"]))),
                     "自動で結んだ写真があるのに「まだ写真がありません」と言った")
        // 外した写真（`spotAuto` が off）は数えない
        let off = try JSONDecoder.api.decode(Photo.self, from: JSONSerialization.data(withJSONObject:
            ["id": "p3", "src": "https://example.com/p3.jpg", "spotAuto": "off"]))
        XCTAssertNotNil(FirstPhotoInvite.pick(input(trips: [t], spots: [kenroku], photos: [off],
                                                    links: links(["p3": "kenrokuen"]))))
    }

    /// 🔴 いちばん近い観光スポットだけを見る。写真のある観光スポットの方が近ければ、その写真はそちらで撮ったものとして誘わない
    func testOnlyTheNearestSpotCounts() throws {
        let nearWithPhoto = try spot("castle", lat: 36.5650, lng: 136.6590)
        let fartherEmpty = try spot("museum", lat: 36.5800, lng: 136.6590)
        let t = trip("t1", [shot("a", hours: 0, lat: 36.5652, lng: 136.6592)])
        XCTAssertNil(FirstPhotoInvite.pick(input(trips: [t], spots: [nearWithPhoto, fartherEmpty],
                                                 photos: [try photo("p1", spotId: "castle")])),
                     "写真のある観光スポットのすぐ近くの写真を、隣の観光スポットの最初の1枚に誘った")
    }

    /// 自動の結びと同じ 5km の線。超えたら誘わない
    func testFartherThanAutoLinkDistanceIsNotInvited() throws {
        let fuji = try spot("fuji", lat: 35.3606, lng: 138.7274)
        let near = trip("t1", [shot("a", hours: 0, lat: 35.3606 + 4.0 / 111, lng: 138.7274)])
        let far = trip("t2", [shot("b", hours: 0, lat: 35.3606 + 6.0 / 111, lng: 138.7274)])
        XCTAssertNotNil(FirstPhotoInvite.pick(input(trips: [near], spots: [fuji])))
        XCTAssertNil(FirstPhotoInvite.pick(input(trips: [far], spots: [fuji])))
    }

    /// 経度の升をまたいでも、緯度の高い所でも、線の中なら見つける（升の幅の数え方）
    func testFindsAcrossGridCellsAndAtHighLatitude() throws {
        let edge = try spot("edge", lat: 36.0001, lng: 136.9999)
        let t = trip("t1", [shot("a", hours: 0, lat: 35.9990, lng: 137.0010)])
        XCTAssertEqual(FirstPhotoInvite.pick(input(trips: [t], spots: [edge]))?.spot.spotId, "edge")
        // 北緯 64 度（レイキャビクの近く）: 経度 0.1 度は約 4.9km。2 升先の 4.5km でも見つける
        let north = try spot("north", lat: 64.15, lng: -21.94)
        let n = trip("t2", [shot("b", hours: 0, lat: 64.15, lng: -21.94 + 0.092)])
        XCTAssertEqual(FirstPhotoInvite.pick(input(trips: [n], spots: [north]))?.spot.spotId, "north")
    }

    /// 写真は観光スポットにいちばん近い1枚（同じ距離なら新しい方）
    func testPicksTheClosestShotForTheSpot() throws {
        let kenroku = try spot("kenrokuen", lat: 36.5621, lng: 136.6627)
        let t = trip("t1", [shot("far", hours: 0, lat: 36.5700, lng: 136.6627),
                            shot("close", hours: 1, lat: 36.5622, lng: 136.6627),
                            shot("later-far", hours: 2, lat: 36.5690, lng: 136.6627)])
        XCTAssertEqual(FirstPhotoInvite.pick(input(trips: [t], spots: [kenroku]))?.shot.id, "close")
    }

    // MARK: - 候補がたくさん

    /// 新しく終わった旅から見る。その旅の中では、いちばん新しく撮った観光スポット。「出さない」・押した観光スポットは次へ
    func testManyCandidatesComeOneAtATimeNewestFirst() throws {
        let a = try spot("a", lat: 35.00, lng: 135.70)
        let b = try spot("b", lat: 35.20, lng: 135.70)
        let c = try spot("c", lat: 34.00, lng: 135.00)
        let older = trip("old", [shot("c1", hours: -200, lat: 34.0001, lng: 135.0001)])
        let newer = trip("new", [shot("a1", hours: 0, lat: 35.0001, lng: 135.7001),
                                 shot("b1", hours: 5, lat: 35.2001, lng: 135.7001)])
        let spots = [a, b, c]
        XCTAssertEqual(FirstPhotoInvite.pick(input(trips: [older, newer], spots: spots))?.spot.spotId, "b")
        XCTAssertEqual(FirstPhotoInvite.pick(input(trips: [older, newer], spots: spots, declined: ["b"]))?.spot.spotId, "a")
        let last = FirstPhotoInvite.pick(input(trips: [older, newer], spots: spots, declined: ["a", "b"]))
        XCTAssertEqual(last?.spot.spotId, "c")
        XCTAssertEqual(last?.trip.id, "old")
        XCTAssertNil(FirstPhotoInvite.pick(input(trips: [older, newer], spots: spots, declined: ["a", "b", "c"])))
    }

    // MARK: - 候補が0件・読めない・圏外・場所の無い写真

    /// 🔴 数を確かめられないときは誘わない（言いすぎるより言わない）
    func testDoesNotInviteWhenCountIsUnknown() throws {
        let kenroku = try spot("kenrokuen", lat: 36.5621, lng: 136.6627)
        let t = trip("t1", [shot("a", hours: 0, lat: 36.5625, lng: 136.6620)])
        XCTAssertNotNil(FirstPhotoInvite.pick(input(trips: [t], spots: [kenroku])))
        XCTAssertNil(FirstPhotoInvite.pick(input(trips: [t], spots: [kenroku], known: false)), "一覧を読めていないのに誘った")
        XCTAssertNil(FirstPhotoInvite.pick(input(trips: [t], spots: [kenroku], offline: true)), "圏外で誘った")
        var noLinks = input(trips: [t], spots: [kenroku])
        noLinks.links = nil
        XCTAssertNil(FirstPhotoInvite.pick(noLinks), "結びの表を読めていないのに誘った")
        // 空の表は読めていない扱い（`fetchPhotoLinks` は読めないと空を返す）
        XCTAssertNil(FirstPhotoInvite.knownLinks(.empty))
        XCTAssertNotNil(FirstPhotoInvite.knownLinks(links()))
        XCTAssertNil(FirstPhotoInvite.pick(input(trips: [t], spots: [])), "索引が読めないのに誘った")
        XCTAssertNil(FirstPhotoInvite.pick(input(trips: [], spots: [kenroku])), "旅が無いのに誘った")
    }

    /// 場所の無い写真・下書きの観光スポット・座標の無い観光スポットでは誘わない
    func testIgnoresShotsWithoutPlaceAndUnpublishedSpots() throws {
        let kenroku = try spot("kenrokuen", lat: 36.5621, lng: 136.6627)
        let noPlace = trip("t1", [shot("a", hours: 0, lat: nil, lng: nil)])
        XCTAssertNil(FirstPhotoInvite.pick(input(trips: [noPlace], spots: [kenroku])), "場所の無い写真で誘った")
        let draft = try spot("draft", lat: 36.5621, lng: 136.6627, stage: "draft")
        let t = trip("t2", [shot("b", hours: 0, lat: 36.5625, lng: 136.6620)])
        XCTAssertNil(FirstPhotoInvite.pick(input(trips: [t], spots: [draft])), "下書きの観光スポットに誘った")
        let noCoords = try JSONDecoder.api.decode(OfficialSpot.self,
                                                  from: Data("{\"spotId\":\"x\",\"slug\":\"x\",\"name\":\"x\",\"stage\":\"published\"}".utf8))
        XCTAssertNil(FirstPhotoInvite.pick(input(trips: [t], spots: [noCoords])))
    }

    // MARK: - 一度断った候補を何度も出さない

    /// 押した・「出さない」の印は人ごとに残り、上限を超えたら古いものから忘れる
    func testMemoryIsPerPersonAndBounded() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "FirstPhotoInviteTests.\(UUID().uuidString)"))
        let memory = FirstPhotoInviteMemory(defaults: defaults)
        memory.decline("a", for: "me")
        memory.decline("a", for: "me")
        memory.decline("b", for: "me")
        XCTAssertEqual(memory.declined(for: "me"), ["a", "b"])
        XCTAssertTrue(memory.declined(for: "someone").isEmpty, "別の人の印が混ざった")
        XCTAssertTrue(memory.declined(for: nil).isEmpty)
        memory.decline("x", for: nil)
        for i in 0..<(FirstPhotoInviteMemory.limit + 5) { memory.decline("s\(i)", for: "many") }
        let kept = memory.declined(for: "many")
        XCTAssertEqual(kept.count, FirstPhotoInviteMemory.limit)
        XCTAssertFalse(kept.contains("s0"), "いちばん古い印を忘れていない")
        XCTAssertTrue(kept.contains("s\(FirstPhotoInviteMemory.limit + 4)"))
    }

    // MARK: - 札の字

    /// 言葉は案の模型どおり。「この場所」・中黒・急かす言葉は使わない
    func testWords() {
        XCTAssertEqual(FirstPhotoInvite.shotLine(base, timeZone: tokyo), L("11月3日に撮った写真", "Your photo from 11/3"))
        let words = [FirstPhotoInvite.line, FirstPhotoInvite.shotLine(base, timeZone: tokyo),
                     FirstPhotoInvite.postLabel, FirstPhotoInvite.hint, FirstPhotoInvite.muteTitle, FirstPhotoInvite.unreadable]
        for text in words {
            XCTAssertFalse(text.contains("この場所"), text)
            XCTAssertFalse(text.contains("・") || text.contains("·"), text)
            for word in ["急いで", "今だけ", "誰より先に", "一番乗り", "捨てる"] { XCTAssertFalse(text.contains(word), text) }
        }
    }

    // MARK: - ホームの札の並び

    /// 札の種類が並びに入る。新しい人は今週のお題の次、常連は友達の札の次。未ログインの表には置かない
    func testHomeCardsCarryTheInvite() throws {
        let kenroku = try spot("kenrokuen", lat: 36.5621, lng: 136.6627)
        let t = trip("t1", [shot("a", hours: 0, lat: 36.5625, lng: 136.6620)])
        let hit = try XCTUnwrap(FirstPhotoInvite.pick(input(trips: [t], spots: [kenroku])))
        let cards = HomeTopCard.cards(now: base, plans: [], myPhotos: [], openedBookDays: [], firstPhoto: hit, timeZone: tokyo)
        XCTAssertTrue(cards.contains(.firstPhoto(hit)))
        XCTAssertEqual(HomeTopCard.Choice.firstPhoto(hit).slot, "firstPhoto")
        XCTAssertFalse(HomeTopCard.cards(now: base, plans: [], myPhotos: [], openedBookDays: [], timeZone: tokyo)
            .contains { $0.slot == "firstPhoto" })

        let newcomer = HomeTopCard.arrange(HomeTopCard.withSwipe(cards, cover: nil), audience: .newcomer)
        XCTAssertEqual(newcomer.map(\.slot), ["theme", "spotSwipe", "firstPhoto"])
        let regular = HomeTopCard.arrange(HomeTopCard.withSwipe(cards, cover: nil), audience: .regular)
        XCTAssertTrue(regular.contains { $0.slot == "firstPhoto" })
        XCTAssertEqual(regular.first?.slot, "firstPhoto", "常連の並びで旅の札の後ろに来ない")
        // 未ログインの人の表には置かない（誘いはログイン中だけ探す・`HomeTopCardView.firstPhotoHit`）
        XCTAssertFalse(HomeTopCard.priority(for: .guest).contains("firstPhoto"))
    }

    // MARK: - 代表写真・作例（Web の `pagePhotos`）

    /// 🔴 代表写真か作例のある頁（索引の `pagePhotos`）は「写真あり」。誘わない。いちばん近い観光スポットの判定にも入る
    func testSpotsWithCoverOrSamplesAreNotInvited() throws {
        let t = trip("t1", [shot("a", hours: 0, lat: 36.5625, lng: 136.6620)])
        let withCover = try spot("kenrokuen", lat: 36.5621, lng: 136.6627, pagePhotos: true)
        XCTAssertNil(FirstPhotoInvite.pick(input(trips: [t], spots: [withCover])),
                     "代表写真か作例が並ぶ頁に「まだ写真がありません」と誘った")
        // 代表写真のある観光スポットのすぐ近くの写真を、少し先の写真の無い観光スポットに誘わない
        let empty = try spot("empty", lat: 36.5800, lng: 136.6620)
        XCTAssertNil(FirstPhotoInvite.pick(input(trips: [t], spots: [withCover, empty])))
        // 印の無い（false の）行は今までどおり
        XCTAssertEqual(FirstPhotoInvite.pick(input(trips: [t], spots: [try spot("kenrokuen", lat: 36.5621, lng: 136.6627)]))?
            .spot.spotId, "kenrokuen")
    }

    /// 🔴 `pagePhotos` を1行も持たない索引（古い索引・古い置き場）は、代表写真・作例の有無が分からないので誘わない
    func testOldIndexWithoutPagePhotosIsNotInvited() throws {
        let t = trip("t1", [shot("a", hours: 0, lat: 36.5625, lng: 136.6620)])
        let old = try spot("kenrokuen", lat: 36.5621, lng: 136.6627, pagePhotos: nil)
        XCTAssertFalse(FirstPhotoInvite.knowsPagePhotos([old]))
        XCTAssertNil(FirstPhotoInvite.pick(input(trips: [t], spots: [old])), "古い索引で誘った")
    }

    // MARK: - 誘いの状態（`FirstPhotoInviteModel`）

    @MainActor
    private func model() throws -> (FirstPhotoInviteModel, UserDefaults) {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "FirstPhotoInviteModel.\(UUID().uuidString)"))
        return (FirstPhotoInviteModel(memory: FirstPhotoInviteMemory(defaults: defaults)), defaults)
    }

    @MainActor
    private func hit(_ m: FirstPhotoInviteModel, trips: [LibraryTrip], spots: [OfficialSpot], photos: [Photo] = [],
                     revision: Int = 1) -> FirstPhotoInvite.Hit? {
        m.hit(me: "me", trips: trips, spots: spots, spotsRevision: revision, photos: photos, photosKnown: true, offline: false)
    }

    /// 🔴 結びの表は「読めた」ときだけ使う（空の表は読めていない扱い・`knownLinks`）。配線を外すと空の表で誘ってしまう
    @MainActor
    func testModelTreatsEmptyLinksAsUnknown() throws {
        let (m, _) = try model()
        let kenroku = try spot("kenrokuen", lat: 36.5621, lng: 136.6627)
        let t = trip("t1", [shot("a", hours: 0, lat: 36.5625, lng: 136.6620)])
        XCTAssertNil(hit(m, trips: [t], spots: [kenroku]), "結びの表を読む前に誘った")
        m.useLinks(.empty)
        XCTAssertNil(hit(m, trips: [t], spots: [kenroku]), "空の結びの表（読めなかった）で誘った")
        m.useLinks(links())
        XCTAssertEqual(hit(m, trips: [t], spots: [kenroku])?.spot.spotId, "kenrokuen")
        XCTAssertNil(m.hit(me: nil, trips: [t], spots: [kenroku], spotsRevision: 1, photos: [], photosKnown: true, offline: false),
                     "ログインしていないのに誘った")
    }

    /// 結びの表が同じ中身なら番号を上げない（ホームの読み直しのたびに探し直さない）
    @MainActor
    func testSameLinksDoNotBumpRevision() throws {
        let (m, _) = try model()
        m.useLinks(links())
        let first = m.revision
        m.useLinks(links())
        XCTAssertEqual(m.revision, first, "同じ結びの表で探し直す")
        m.useLinks(links(["p": "x"]))
        XCTAssertEqual(m.revision, first + 1)
    }

    /// 🔴 押しただけでは印を付けない。投稿できた（その観光スポットの `spotId` で上がった）・「出さない」のときだけ
    @MainActor
    func testMarksOnlyWhenPostedOrMuted() async throws {
        let (m, _) = try model()
        m.useLinks(links())
        let kenroku = try spot("kenrokuen", lat: 36.5621, lng: 136.6627)
        let t = trip("t1", [shot("a", hours: 0, lat: 36.5625, lng: 136.6620)])
        let found = try XCTUnwrap(hit(m, trips: [t], spots: [kenroku]))
        let router = TabRouter()
        let prepared = ImagePreparer.Prepared(data: Data([1]), fileName: "photo.jpg", contentType: "image/jpeg", exif: nil,
                                              coords: nil, takenOn: nil)
        await m.open(found, prepare: { _ in [prepared] }, router: router)
        // 投稿の画面へ: 写真・公開で始める・観光スポット（「最初の1枚になりました」と言う）が渡る
        let request = try XCTUnwrap(router.takePendingDevelopUpload())
        XCTAssertEqual(request.photos.map(\.data), [Data([1])])
        XCTAssertTrue(request.published, "誘いから開いた投稿が非公開で始まる")
        XCTAssertEqual(request.spot?.spotId, "kenrokuen", "投稿の画面に観光スポットが渡らない")
        XCTAssertEqual(request.spot?.announcesFirst, true)
        XCTAssertEqual(hit(m, trips: [t], spots: [kenroku])?.spot.spotId, "kenrokuen", "押しただけで誘わなくなった（投稿をやめたら、また誘ってよい）")
        // 別の観光スポットの写真が上がっても印を付けない
        m.notePosted(try photo("p1", spotId: "other"), spot: request.spot, userId: "me")
        XCTAssertNotNil(hit(m, trips: [t], spots: [kenroku]))
        m.notePosted(try photo("p2", spotId: "kenrokuen"), spot: request.spot, userId: "me")
        XCTAssertNil(hit(m, trips: [t], spots: [kenroku]), "誘いから投稿できたのに、また誘った")
    }

    /// 写真を読めなかったら投稿の画面を開かず、札で知らせる（印は付けない）
    @MainActor
    func testUnreadablePhotoKeepsTheCard() async throws {
        let (m, _) = try model()
        m.useLinks(links())
        let kenroku = try spot("kenrokuen", lat: 36.5621, lng: 136.6627)
        let t = trip("t1", [shot("a", hours: 0, lat: 36.5625, lng: 136.6620)])
        let found = try XCTUnwrap(hit(m, trips: [t], spots: [kenroku]))
        let router = TabRouter()
        await m.open(found, prepare: { _ in [] }, router: router)
        XCTAssertNil(router.takePendingDevelopUpload(), "読めない写真で投稿の画面を開いた")
        XCTAssertEqual(m.unreadable, "a")
        XCTAssertFalse(m.preparing)
        m.decline("kenrokuen", userId: "me")
        XCTAssertNil(hit(m, trips: [t], spots: [kenroku]), "「出さない」を選んだのに、また誘った")
    }

    // MARK: - 投稿の画面

    /// 🔴 札から開いた投稿の画面は、写真の撮影地を観光スポットの名前にして `spotId` を付ける。
    /// 行き先を写真より先に入れる（`applyOpening`）——後から入れると撮影地が地名のままで、観光スポットの頁に並ばない
    @MainActor
    func testUploadOpensWithSpotSoThePhotoLinksToIt() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedProtocol.self]
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!,
                            tokenProvider: StubTokenProvider(token: "t"), session: URLSession(configuration: config))
        let model = UploadViewModel(uploads: UploadService(api: api), albums: AlbumService(api: api),
                                    photos: PhotoService(api: api), discovery: DiscoveryService(api: api))
        let target = UploadSpotTarget(spotId: "kenrokuen", name: "兼六園", coords: Photo.Coords(lat: 36.562, lng: 136.663))
            .announcing(true)
        let prepared = ImagePreparer.Prepared(data: Data([1]), fileName: "photo.jpg", contentType: "image/jpeg", exif: nil,
                                              coords: Photo.Coords(lat: 36.5625, lng: 136.6620), takenOn: "2026-11-03")
        model.applyOpening(spot: target, photos: [prepared], startPrivate: !FirstPhotoInvite.startsPublic)
        XCTAssertEqual(model.items.first?.location, "兼六園", "撮影地が観光スポットの名前にならない")
        XCTAssertEqual(model.items.first.flatMap { UploadSpotTarget.spotIdToSend(screen: model.spot, for: $0) }, "kenrokuen",
                       "観光スポットの写真として送らない")
        XCTAssertEqual(model.spot?.announcesFirst, true, "投稿のあと「最初の1枚になりました」と言わない")
        XCTAssertTrue(model.published, "誘いから開いた投稿が非公開で始まった")
    }
}
