import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 撮影地マップの頭。**地図とリストが同じ結果を描くこと**と、
/// 打っている間に通信しないことを縛る。
@MainActor
final class PhotoMapViewModelTests: XCTestCase {

    private let photosJSON = """
    [{"id":"a","src":"https://x/a.jpg","location":"パリ","category":"風景","coords":{"lat":48.85,"lng":2.35}},
     {"id":"b","src":"https://x/b.jpg","location":"パリ, フランス","category":"建築","coords":{"lat":48.85,"lng":2.35}},
     {"id":"c","src":"https://x/c.jpg","location":"東京","category":"街","coords":{"lat":35.68,"lng":139.76}},
     {"id":"d","src":"https://x/d.jpg","location":"東京","category":"動物"},
     {"id":"e","src":"https://x/e.jpg","spotId":"sp_a1","category":"landscape","coords":{"lat":34.14,"lng":133.68}}]
    """

    /// 撮影スポットの索引（`app/data/spots.json`）。2件は写真 e の座標のすぐそば
    private let spotsJSON = """
    [{"spotId":"sp_a1","slug":"takaya-jinja","name":"高屋神社","reading":"たかやじんじゃ",
      "region":{"prefecture":"香川県","city":"観音寺市"},"coords":{"lat":34.14,"lng":133.68},"stage":"review","draftedAt":"2026-09-24"},
     {"spotId":"sp_b2","slug":"kotohira","name":"金刀比羅宮","coords":{"lat":34.18,"lng":133.81},"stage":"review"},
     {"spotId":"sp_c3","slug":"abashiri-ryuhyo","name":"網走の流氷","coords":{"lat":44.02,"lng":144.28},"stage":"review"}]
    """

    /// 通信は `URLProtocol` で差し替える。**写真と索引は別の口**なので道で
    /// 叩き分ける。`spots` が nil なら索引の口は 404（本番の今の姿）。
    /// `indexGate` を渡すと、索引の要求をその手前で止める（索引が遅い回）
    ///
    /// - Parameters:
    ///   - indexPath: 索引の口の道（既定は本番と同じ `spots.json`）。**2つの回に別の答えを返す試験は、道を分けて先に全部決める**
    ///   - resets: 決め打ちを消してから足すか。2つ目の環境を作るときは false（1つ目の分を残す）。
    ///     🔴 試験の途中で `StubProtocol.reset` を呼ばない——裏の通信と取り合う（2026-12-11・Mac run 2370 の停止）
    private func environment(spots: String? = nil, aliases: String? = nil, indexGate: Gate? = nil,
                             indexPath: String = "/app/data/spots.json", resets: Bool = true) -> AppEnvironment {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        let session = URLSession(configuration: config)
        if resets { StubProtocol.reset() }
        AppConfig.testOverrides = [
            "JPEnvironmentName": "staging",
            "JPSiteBaseURL": "https://site.example.test",
            "JPUserApiBaseURL": "https://api.example.test",
            "JPCognitoUserPoolId": "pool",
            "JPCognitoClientId": "client",
            "JPCognitoRegion": "ap-northeast-1",
        ]
        StubProtocol.respond(path: "/app/data/photos.json", status: 200, body: photosJSON)
        if let spots {
            StubProtocol.respond(path: indexPath, status: 200, body: spots)
        }
        if let aliases {
            StubProtocol.respond(path: "/app/data/spot-search.json", status: 200, body: aliases)
        }
        let gallery = PublicGalleryService(
            url: URL(string: "https://site.example.test/app/data/photos.json")!,
            session: session,
            snapshot: PhotoSnapshotStore(fileName: UUID().uuidString)
        )
        let index = OfficialSpotService(
            url: URL(string: "https://site.example.test" + indexPath)!,
            session: session,
            snapshot: SpotSnapshotStore(fileName: UUID().uuidString),
            beforeRequest: indexGate.map { gate in { @Sendable () async in await gate.wait() } }
        )
        return AppEnvironment(tokenProvider: StubTokenProvider(token: "t"), gallery: gallery, spots: index)
    }

    /// 写真も索引も届いた状態（索引は写真と並行に来るので、両方待つ）
    private func loaded(spots: String? = nil) async -> PhotoMapViewModel {
        let model = PhotoMapViewModel()
        await model.load(environment: environment(spots: spots))
        await model.awaitIndex()
        return model
    }

    /// 前の人の語、種類、範囲を、次の人の地図に残さない。ログインしただけの回は残す
    func testFiltersAreForgottenWhenThePersonChanges() async {
        let model = PhotoMapViewModel()
        model.use(owner: nil)
        model.query = "パリ"
        model.use(owner: "a")
        XCTAssertEqual(model.query, "パリ", "ログインしただけで語を消した")
        model.select(category: "風景")
        model.update(visible: MapFraming.Frame(latitude: 48.85, longitude: 2.35, latitudeSpan: 1, longitudeSpan: 1))
        model.applyArea()
        model.use(owner: "a")
        XCTAssertEqual(model.query, "パリ", "同じ人なのに消した")
        model.typedQuery = "パリの"
        model.use(owner: nil)
        XCTAssertEqual(model.query, "")
        XCTAssertEqual(model.typedQuery, "", "打ちかけの字が残った")
        XCTAssertNil(model.activeCategory)
        XCTAssertNil(model.areaFrame)
        XCTAssertFalse(model.isFiltering)
        // 次の人が絞ったあと、また同じ人として知らせても消えない
        model.use(owner: "b")
        model.query = "東京"
        model.use(owner: "b")
        XCTAssertEqual(model.query, "東京")
    }

    /// 地図を動かしただけでは絞らない。**ボタンを押したときだけ**
    func testAreaFilterAppliesOnlyWhenAsked() async {
        let model = await loaded()
        XCTAssertEqual(model.shown.map(\.id), ["a", "b", "c", "e"])

        model.update(visible: MapFraming.Frame(latitude: 48.85, longitude: 2.35,
                                               latitudeSpan: 0.2, longitudeSpan: 0.2))
        XCTAssertEqual(model.shown.count, 4)
        XCTAssertNil(model.areaFrame)

        model.applyArea()
        XCTAssertEqual(model.shown.map(\.id), ["a", "b"])
        XCTAssertTrue(model.isFiltering)

        model.clearArea()
        XCTAssertEqual(model.shown.count, 4)
        XCTAssertFalse(model.isFiltering)
    }

    /// 範囲が届いていないうちに押しても何も変わらない（嘘の絞りを作らない）
    func testApplyAreaWithoutVisibleFrameIsNoop() async {
        let model = await loaded()
        model.applyArea()
        XCTAssertNil(model.areaFrame)
        XCTAssertEqual(model.shown.count, 4)
    }

    /// 「地図 / リスト」は同じ結果。行の枚数は数えた値
    func testPinsAndRowsComeFromTheSameFilteredSet() async {
        let model = await loaded()
        model.query = "パリ"
        XCTAssertEqual(model.pins.count, MapPin.group(model.shown).count)
        XCTAssertEqual(model.pins.count, 1)
        XCTAssertEqual(model.pins.first?.photos.count, 2)
        XCTAssertEqual(model.pins.flatMap(\.photos).count, model.shown.count)

        model.query = ""
        model.select(category: "風景")
        // `landscape` で保存された e も同じ分類
        XCTAssertEqual(model.shown.map(\.id), ["a", "e"])
        XCTAssertEqual(model.pins.count, 2)
        XCTAssertEqual(model.pins.flatMap(\.photos).count, model.shown.count)
    }


    /// 座標の無い写真だけが持つ種類（動物）はチップに出ない。並びは `all` の順
    func testCategoriesOnlyThoseWithCoordinates() async {
        let model = await loaded()
        XCTAssertEqual(model.categories, ["風景", "建築", "街"])
    }

    /// 押し直すと外れる
    func testCategoryChipTogglesOff() async {
        let model = await loaded()
        model.select(category: "建築")
        XCTAssertEqual(model.category, "建築")
        XCTAssertEqual(model.shown.map(\.id), ["b"])
        model.select(category: "建築")
        XCTAssertNil(model.category)
        XCTAssertEqual(model.shown.count, 4)
        model.select(category: "街")
        model.select(category: nil)
        XCTAssertNil(model.category)
    }

    /// 打ちながら絞るのは手元の配列だけ。**通信しない**
    func testSearchDoesNotHitTheNetwork() async {
        let model = await loaded()
        let before = StubProtocol.requestCount
        XCTAssertGreaterThan(before, 0)
        model.query = "パ"
        model.query = "パリ"
        model.query = "東京"
        model.select(category: "街")
        model.applyArea()
        _ = model.shown
        _ = model.pins
        XCTAssertEqual(StubProtocol.requestCount, before)
    }

    /// 欄に打っている間は**1字ごとに絞り直さない**。止まってから1回だけ絞る
    /// （docs/QUALITY_2026-10-03.md の P2・`typedQuery`）
    func testTypingIsDebouncedBeforeFiltering() async {
        let model = await loaded()
        model.queryDebounce = .seconds(60)
        let before = model.refreshCount
        model.typedQuery = "パ"
        model.typedQuery = "パリ"
        model.typedQuery = "パリ,"
        model.typedQuery = "パリ"
        // 打っている途中は、絞りもピンも前のまま
        XCTAssertEqual(model.refreshCount, before)
        XCTAssertEqual(model.query, "")
        XCTAssertEqual(model.shown.count, 4)

        // 止まったら1回だけ絞る（待ちを短くして、最後の字で写す）
        model.queryDebounce = .milliseconds(20)
        model.typedQuery = "パリ,"
        model.typedQuery = "パリ"
        await model.awaitTypedQuery()
        XCTAssertEqual(model.query, "パリ")
        XCTAssertEqual(model.shown.map(\.id), ["a", "b"])
        XCTAssertEqual(model.refreshCount, before + 1)
    }

    /// 確定（return）と × は**待たずに**効く。打ち止めの待ちが後から古い字で上書きしない
    func testSubmitAndClearApplyImmediately() async {
        let model = await loaded()
        model.queryDebounce = .seconds(60)
        model.typedQuery = "東京"
        model.commitTypedQuery()
        XCTAssertEqual(model.query, "東京")
        XCTAssertEqual(model.shown.map(\.id), ["c"])

        // 打ちかけ（待ち中）に × を押す → その場で空に戻り、欄も空
        model.typedQuery = "パリ"
        model.query = ""
        XCTAssertEqual(model.typedQuery, "")
        XCTAssertEqual(model.shown.count, 4)
        model.queryDebounce = .zero
        await model.awaitTypedQuery()
        XCTAssertEqual(model.query, "")

        // 探すから語を入れた回も、欄の字がそろう
        model.query = "パリ"
        XCTAssertEqual(model.typedQuery, "パリ")
        XCTAssertEqual(model.shown.count, 2)
    }

    /// 台帳が取れなくても写真は出る（導線が無いだけ）
    func testLoadsPhotos() async {
        let model = PhotoMapViewModel()
        let env = environment()
        await model.load(environment: env)
        XCTAssertEqual(model.shown.count, 4)
        XCTAssertTrue(model.loaded)
    }
}

// MARK: - 撮影スポットのピン

extension PhotoMapViewModelTests {

    /// 寄せた枠（幅 0.3° ≈ 33km・線の 0.5° より狭い）。既定の中心は高屋神社で、
    /// 金刀比羅宮（経度 +0.13°）が枠に入り、網走は入らない
    private func narrow(lat: Double = 34.14, lng: Double = 133.68) -> MapFraming.Frame {
        MapFraming.Frame(latitude: lat, longitude: lng, latitudeSpan: 0.3, longitudeSpan: 0.3)
    }

    /// 引いているうちは出ない。**寄せたら枠の中だけ**出る
    func testOfficialPinsAppearOnlyWhenZoomedIn() async {
        let model = await loaded(spots: spotsJSON)
        XCTAssertTrue(model.officialPins.isEmpty, "枠が届く前に置いている")

        model.update(visible: MapFraming.Frame(latitude: 36, longitude: 138, latitudeSpan: 12, longitudeSpan: 12))
        XCTAssertTrue(model.officialPins.isEmpty, "日本全体の倍率で置いている")

        model.update(visible: narrow())
        XCTAssertEqual(model.officialPins.map(\.slug), ["takaya-jinja", "kotohira"])
        // 写真のピンは今までどおり
        XCTAssertEqual(model.shown.count, 4)
    }

    /// **同じ枠で2回届いても入れ替えない。** 入れ替えるたびに描き直し →
    /// カメラの知らせ → … と回るのが run 37 の固まり方
    func testSameFrameDoesNotRepublishOfficialPins() async {
        let model = await loaded(spots: spotsJSON)
        model.update(visible: narrow())
        let after = model.officialPinsUpdates
        XCTAssertGreaterThan(after, 0)
        model.update(visible: narrow())
        model.update(visible: narrow(lat: 34.141, lng: 133.681))
        XCTAssertEqual(model.officialPinsUpdates, after, "同じ集まりなのに入れ替えている")
    }

    /// **索引が 404 でも写真のピンは出る**（本番は Web が main に入るまでこの姿）
    func testPhotoPinsSurviveAMissingIndex() async {
        let model = await loaded(spots: nil)
        model.update(visible: narrow())
        XCTAssertTrue(model.loaded)
        XCTAssertEqual(model.shown.count, 4)
        XCTAssertFalse(model.pins.isEmpty)
        XCTAssertTrue(model.officialPins.isEmpty)
    }

    /// 「このエリアを検索」のあとは**押したときの枠**で数える（写真と同じ）
    func testAppliedAreaDrivesOfficialPins() async {
        let model = await loaded(spots: spotsJSON)
        model.update(visible: narrow())
        model.applyArea()
        // 地図を網走へ動かしても、固定した範囲のぶんが出たまま
        model.update(visible: narrow(lat: 44.02, lng: 144.28))
        XCTAssertEqual(model.officialPins.map(\.slug), ["takaya-jinja", "kotohira"])
        model.clearArea()
        XCTAssertEqual(model.officialPins.map(\.slug), ["abashiri-ryuhyo"])
    }

    /// 🔴 **広い範囲で「このエリアを検索」したあとも、寄せればピンが出る。** 範囲の広さで「寄せたか」を見ていたので、
    /// いくら寄せても出ず「寄せると出ます」の帯が残っていた。出すのは範囲の中の行だけ
    func testZoomingInsideAWideAreaShowsPins() async {
        let model = await loaded(spots: spotsJSON)
        let wide = MapFraming.Frame(latitude: 34.2, longitude: 133.3, latitudeSpan: 2, longitudeSpan: 0.9)
        model.update(visible: wide)
        model.applyArea()
        XCTAssertTrue(model.officialPins.isEmpty, "引いたままで置いている")
        XCTAssertTrue(model.officialPinsNeedZoom)
        model.update(visible: narrow())
        XCTAssertEqual(model.officialPins.map(\.slug), ["takaya-jinja"], "寄せても出ないか、範囲の外（経度 133.81）まで出した")
        XCTAssertFalse(model.officialPinsNeedZoom, "寄せたのに「寄せると出ます」と言う")
        model.update(visible: narrow(lat: 44.02, lng: 144.28))
        XCTAssertTrue(model.officialPins.isEmpty, "範囲の外の行を出した")
    }

    /// 語で当てる索引は、台帳が同じなら作り直さない（語を入れたまま地図を動かしても、読み直しても同じ物）
    func testSpotIndexIsBuiltOncePerLedger() async throws {
        let model = PhotoMapViewModel()
        let env = environment(spots: spotsJSON)
        await model.load(environment: env)
        await model.awaitIndex()
        let index = try XCTUnwrap(model.spotIndex, "索引をそろえていない")
        model.query = "神社"
        model.update(visible: narrow())
        model.update(visible: narrow(lat: 44.02, lng: 144.28))
        XCTAssertEqual(model.officialPins.map(\.slug), ["takaya-jinja"])
        XCTAssertEqual(model.matchedListSpots().map(\.slug), ["takaya-jinja"])
        await model.load(environment: env)
        await model.awaitIndex()
        XCTAssertTrue(model.spotIndex === index, "同じ台帳なのに字をそろえ直した")
        model.query = ""
        XCTAssertEqual(model.matchedListSpots().count, 3)
    }

    /// 🔴 **札が消えたら、下の段（行きたい場所、範囲、近くの写真）が戻る。** 段は選びの有無だけを見ていて、
    /// 札が消えたあとも隠れたままだった。描く札と同じ計算（`shownCard`）を使う
    func testShownCardIsNilWhenThePinIsGone() async throws {
        let model = await loaded(spots: spotsJSON)
        model.update(visible: narrow())
        let takaya = try XCTUnwrap(model.officialPins.first)
        let photoPin = try XCTUnwrap(model.pins.first { $0.photos.contains { $0.id == "c" } })
        func card(_ pin: MapPin?, _ official: OfficialPins.Pin?, place: Bool = false, onScreen: Bool = true) -> PhotoMapViewModel.ShownCard? {
            model.shownCard(pin: pin, official: official, hasPlace: place, onScreen: onScreen)
        }
        XCTAssertEqual(card(nil, takaya), .official(takaya))
        XCTAssertEqual(card(photoPin, nil), .pin(photoPin))
        XCTAssertNil(card(nil, nil))
        // 選んだまま地図が離れた・絞りで写真のピンが消えた
        model.update(visible: narrow(lat: 44.02, lng: 144.28))
        XCTAssertNil(card(nil, takaya), "札が消えたのに、選びが残っているだけで段を隠す")
        XCTAssertEqual(card(nil, takaya, onScreen: false), .official(takaya), "札から開いた画面を積んでいる間は下げない")
        model.query = "パリ"
        XCTAssertNil(card(photoPin, nil))
        XCTAssertEqual(card(photoPin, nil, place: true), .place)
    }

    /// 🔴 **札から開いた画面を積んでいる間は、地図が動いても札を下げない（M-10）。**
    /// 裏で遅れて届いた現在地などで地図が動いてピンが外れても、戻る途中で札を見失わせない
    func testOfficialCardStaysWhileSpotIsOpen() async {
        let model = await loaded(spots: spotsJSON)
        model.update(visible: narrow())
        guard let takaya = model.officialPins.first(where: { $0.slug == "takaya-jinja" }) else {
            return XCTFail("高屋神社のピンが出ていない")
        }
        XCTAssertTrue(model.showsCard(official: takaya, onScreen: true))
        // 裏で地図が網走へ動いた（高屋神社のピンは外れる）
        model.update(visible: narrow(lat: 44.02, lng: 144.28))
        XCTAssertFalse(model.stillShown(official: takaya))
        XCTAssertTrue(model.showsCard(official: takaya, onScreen: false), "積んでいる間に札を下げている")
        // 戻ってきたら、いま出ているピンのぶんだけ
        XCTAssertFalse(model.showsCard(official: takaya, onScreen: true))
        XCTAssertFalse(model.showsCard(official: nil, onScreen: false))
    }

    /// 🔴 **2026-12-11（札 #875 の案4・owner 決定）: 種類で絞っても観光スポットのピンは残す。**
    /// 種類は写真の分類なので、絞るのは写真のピンだけ。前は種類を選ぶとスポットのピンが全部消え、それを言う帯が1段増えていた
    func testCategoryKeepsOfficialPins() async {
        let model = await loaded(spots: spotsJSON)
        model.update(visible: narrow())
        XCTAssertEqual(model.officialPins.map(\.slug), ["takaya-jinja", "kotohira"], "下ごしらえ: 寄せると出る")

        model.select(category: "landscape")
        XCTAssertEqual(model.shown.map(\.id), ["a", "e"], "写真のピンはカテゴリで絞る（風景と landscape は同じ鍵）")
        XCTAssertEqual(model.officialPins.map(\.slug), ["takaya-jinja", "kotohira"], "種類で絞ったら観光スポットのピンが消えた")
        // 名前で当てれば、種類を選んだままでも当たったスポットが出る
        model.query = "たかや"
        XCTAssertEqual(model.officialPins.map(\.slug), ["takaya-jinja"])
        XCTAssertFalse(model.hasNothingToShow, "スポットが出ているのに「見つかりませんでした」")
    }

    /// 🔴 **欄に種類の名前を打てば種類で絞る（押す回数 0・案4）。** 語は撮影地・スポットの名前には当てない
    /// （当てると「風景」でスポットのピンが全部消える）。名前の一部・名前を含む語は種類にしない
    func testTypingACategoryNameFiltersByCategory() async {
        let model = await loaded(spots: spotsJSON)
        model.update(visible: narrow())
        model.query = "風景"
        XCTAssertEqual(model.typedCategory, "風景")
        XCTAssertEqual(model.activeCategory, "風景")
        XCTAssertEqual(model.shown.map(\.id), ["a", "e"], "種類の名前を打っても種類で絞らない")
        XCTAssertEqual(model.officialPins.map(\.slug), ["takaya-jinja", "kotohira"], "種類の名前で観光スポットのピンが消えた")
        XCTAssertTrue(model.isFiltering)
        // 英語の綴り・別の綴りも同じ種類
        model.query = " Landscape "
        XCTAssertEqual(model.typedCategory, "風景")
        model.query = "建物"
        XCTAssertEqual(model.typedCategory, "建築")
        XCTAssertEqual(model.shown.map(\.id), ["b"])
        // 一部・含む語は種類にしない（撮影地の名前として当てる）
        model.query = "建"
        XCTAssertNil(model.typedCategory)
        model.query = "パリ"
        XCTAssertNil(model.typedCategory)
        XCTAssertEqual(model.shown.map(\.id), ["a", "b"])
        model.query = ""
        XCTAssertNil(model.activeCategory)
    }

    /// 欄で確定（return）したら、種類の名前はチップの選択へ移り、欄は空く（欄の中に「風景 ×」が出る）。
    /// 打っている途中（間引きの回）には移さない。種類を打っている間にチップを押したら、欄の語は下ろす
    func testSubmittingACategoryNameMovesItToTheChip() async {
        let model = await loaded(spots: spotsJSON)
        model.typedQuery = "風景"
        await model.awaitTypedQuery()
        XCTAssertEqual(model.query, "風景", "下ごしらえ: 間引きのあと語が効く")
        XCTAssertNil(model.category, "打っている途中でチップへ移した（続けて打つ語を消す）")
        model.submitQuery()
        XCTAssertEqual(model.category, "風景")
        XCTAssertEqual(model.query, "")
        XCTAssertEqual(model.typedQuery, "", "欄が空かない")
        XCTAssertEqual(model.shown.map(\.id), ["a", "e"])
        // 種類の名前でない語は確定しても欄に残る
        model.typedQuery = "パリ"
        model.submitQuery()
        XCTAssertEqual(model.query, "パリ")
        XCTAssertEqual(model.category, "風景")
        // 欄に種類を打っている間にチップを押すと、欄の語は下ろしてチップが効く
        model.query = "建築"
        XCTAssertEqual(model.activeCategory, "建築", "いま打っている種類が先")
        model.select(category: "街")
        XCTAssertEqual(model.query, "")
        XCTAssertEqual(model.activeCategory, "街")
        XCTAssertEqual(model.shown.map(\.id), ["c"])
    }

    /// チップの種類は写真が入れ替わったときだけ数える（描くたびに全件を見ない）
    func testCategoriesAreCountedFromLoadedPhotos() async {
        let model = await loaded(spots: spotsJSON)
        // 座標の無い「動物」（d）はチップに出さない
        XCTAssertEqual(model.categories, ["風景", "建築", "街"])
    }

    /// ブロック・通報で写真を落としたら、チップの種類も数え直す（押しても空になるチップを残さない）
    func testDroppingPhotosRecountsCategories() async {
        let model = await loaded(spots: spotsJSON)
        let store = ModerationStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        store.use(userId: "me")
        store.markReported("b")
        model.drop(hiddenBy: store)
        XCTAssertEqual(model.categories, ["風景", "街"], "通報で「建築」の写真が無くなったのに、チップが残っている")
    }

    /// 🔴 欄に種類の名前を打っている間は、そのチップが選んだ形で見える。押したら外す（欄の語も下ろす）。
    /// 前はチップの選択だけと比べていて、押しても外れなかった（確かめ役の指摘）
    func testTappingTheTypedCategoryChipClearsIt() async {
        let model = await loaded(spots: spotsJSON)
        model.query = "風景"
        XCTAssertEqual(model.activeCategory, "風景")
        model.select(category: "風景")
        XCTAssertNil(model.activeCategory, "打った種類と同じチップを押しても外れない")
        XCTAssertEqual(model.query, "")
        XCTAssertNil(model.category)
        XCTAssertEqual(Set(model.shown.map(\.id)), ["a", "b", "c", "e"])
        // 英語の綴りで打っても同じ
        model.query = "landscape"
        model.select(category: "風景")
        XCTAssertNil(model.activeCategory)
        // チップの押し直しも今までどおり外れる
        model.select(category: "建築")
        model.select(category: "建築")
        XCTAssertNil(model.category)
    }

    /// 欄の中の「風景 ×」は、チップで選んだときだけ。欄に種類を打っている間は出さない（効いている値は1つ）
    func testChosenChipShowsOnlyForTheChipSelection() async {
        let model = await loaded(spots: spotsJSON)
        XCTAssertFalse(model.showsChosenCategoryChip)
        model.select(category: "風景")
        XCTAssertTrue(model.showsChosenCategoryChip)
        model.query = "建築"
        XCTAssertFalse(model.showsChosenCategoryChip, "欄の種類とチップの「×」が二重に出る")
        model.query = "パリ"
        XCTAssertTrue(model.showsChosenCategoryChip, "ふつうの語ではチップの選択が見える")
    }

    /// 種類の名前を打っただけでは地図を寄せない（「街」と打って止まっただけで動いた）。確定でチップへ移ったら寄せる
    func testTypedCategoryDoesNotReframeUntilSubmitted() async {
        let model = await loaded(spots: spotsJSON)
        XCTAssertTrue(model.reframesOnFilterChange)
        model.query = "街"
        XCTAssertFalse(model.reframesOnFilterChange, "打っただけで地図を寄せる")
        model.submitQuery()
        XCTAssertTrue(model.reframesOnFilterChange, "確定しても寄せない")
        model.update(visible: narrow())
        model.applyArea()
        XCTAssertFalse(model.reframesOnFilterChange, "範囲で絞っている間に寄せる")
    }

    /// シートの頭の「「人物」で絞り込み中 ×」。種類と語を1行ずつ、その場で外せる
    func testActiveFiltersForTheListSheet() async throws {
        let model = await loaded(spots: spotsJSON)
        XCTAssertTrue(model.activeFilters.isEmpty)
        model.select(category: "風景")
        model.query = "パリ"
        XCTAssertEqual(model.activeFilters.map(\.kind), [.category, .query])
        XCTAssertEqual(model.activeFilters.map(\.name), [Labels.Category.name("風景"), "パリ"])
        XCTAssertEqual(PhotoMapViewModel.filterLine("人物"), "「人物」で絞り込み中")
        // 行が足りないときは落とさず失敗にする（添字で止めると、ほかの試験まで流れなくなる）
        guard model.activeFilters.count == 2 else { return XCTFail("絞り込みの行が2つない: \(model.activeFilters)") }
        model.clear(model.activeFilters[1])
        XCTAssertEqual(model.query, "")
        model.clear(model.activeFilters[0])
        XCTAssertNil(model.activeCategory)
        // 欄に打った種類は種類の1行だけ（語の行を二重に出さない）。外すと欄も空く
        model.query = "建築"
        XCTAssertEqual(model.activeFilters.map(\.kind), [.category])
        let typed = try XCTUnwrap(model.activeFilters.first)
        model.clear(typed)
        XCTAssertEqual(model.query, "")
        XCTAssertNil(model.activeCategory)
    }

    /// 「観光スポット」の一覧では種類の行を出さない（種類で絞れるのは写真だけ）。語の行は出す。「県ごと」は両方
    func testListFiltersHideTheCategoryOnTheSpotList() async {
        let model = await loaded(spots: spotsJSON)
        model.select(category: "風景")
        model.query = "パリ"
        model.listMode = .spots
        XCTAssertEqual(model.listFilters.map(\.kind), [.query], "観光スポットの一覧に種類の行を出している")
        model.listMode = .regions
        XCTAssertEqual(model.listFilters.map(\.kind), [.category, .query])
        // 欄に種類を打っている間も、観光スポットの一覧には出さない
        model.query = "建築"
        model.listMode = .spots
        XCTAssertTrue(model.listFilters.isEmpty)
    }

    /// 種類で絞って、見えている範囲にその種類の写真が無ければ帯で言う（観光スポットのピンは残るので黙らない）
    func testCategoryEmptyHere() async {
        let model = await loaded(spots: spotsJSON)
        model.update(visible: narrow())   // e（風景）のあたり
        XCTAssertFalse(model.categoryEmptyHere, "絞っていないのに言う")
        model.select(category: "建築")    // b はパリ
        XCTAssertTrue(model.categoryEmptyHere, "この辺りに建築の写真が無いのに言わない")
        model.select(category: "風景")
        XCTAssertFalse(model.categoryEmptyHere, "この辺りに風景の写真があるのに言う")
        // 欄に打った種類でも同じ
        model.select(category: nil)
        model.query = "街"
        XCTAssertTrue(model.categoryEmptyHere)
        // 地図を動かして写真のある所へ行けば下ろす
        model.update(visible: narrow(lat: 35.68, lng: 139.76))
        XCTAssertFalse(model.categoryEmptyHere)
        XCTAssertEqual(PhotoMapView.categoryEmptyLine("人物"), "この辺りに「人物」の写真はありません")
        XCTAssertEqual(PhotoMapView.stateBand(offline: false, loaded: true, empty: nil, areaOnly: false,
                                              hasLocationNote: false, photosFailed: false, categoryEmpty: true),
                       .categoryEmpty)
        XCTAssertEqual(PhotoMapView.stateBand(offline: false, loaded: true, empty: .noResults, areaOnly: false,
                                              hasLocationNote: false, photosFailed: false, categoryEmpty: true),
                       .categoryEmpty, "写真もスポットも無いときも種類の言い方で")
        XCTAssertEqual(PhotoMapView.stateBand(offline: false, loaded: true, empty: nil, areaOnly: false,
                                              hasLocationNote: true, photosFailed: false, categoryEmpty: true),
                       .location, "押した現在地の答えを隠す")
    }

    /// 「写真がまだ無い所」（頁29 案5・2026-12-16）: 写真のピンを隠し、写真の結びが無い観光スポットだけを残す。
    /// 種類とは同時に効かせない。引いていて何も出ない回は「寄せると出る」と言う
    func testWithoutPhotosKeepsOnlySpotsWithNoPhotos() async {
        let model = await loaded(spots: spotsJSON)
        model.update(visible: narrow())
        XCTAssertTrue(model.canFilterWithoutPhotos)
        XCTAssertEqual(model.officialPins.map(\.slug), ["takaya-jinja", "kotohira"])

        model.toggleWithoutPhotos()
        XCTAssertTrue(model.withoutPhotos)
        XCTAssertTrue(model.shown.isEmpty, "写真のピンを隠していない")
        XCTAssertEqual(model.officialPins.map(\.slug), ["kotohira"], "写真のある高屋神社を残した")
        XCTAssertEqual(model.listSpots.map(\.slug), ["kotohira", "abashiri-ryuhyo"])
        XCTAssertEqual(model.activeFilters.map(\.kind), [.withoutPhotos])
        XCTAssertTrue(model.isFiltering)
        XCTAssertFalse(model.categoryEmptyHere, "観光スポットが出ているのに帯を出す")

        // 引くと観光スポットを置かない。帯は「寄せると出る」
        model.update(visible: MapFraming.Frame(latitude: 36, longitude: 138, latitudeSpan: 12, longitudeSpan: 12))
        XCTAssertTrue(model.categoryEmptyHere)
        XCTAssertTrue(model.officialPinsNeedZoom)
        XCTAssertEqual(PhotoMapView.withoutPhotosEmptyLine(zoomedOut: true),
                       "地図を寄せると、写真がまだ無い観光スポットが出ます")

        // 寄せても無い所は「どこも写真がある」
        model.update(visible: narrow(lat: 48.85, lng: 2.35))
        XCTAssertTrue(model.categoryEmptyHere)
        XCTAssertFalse(model.officialPinsNeedZoom)

        // 種類を選ぶと外れる（同時には効かせない）
        model.select(category: "建築")
        XCTAssertFalse(model.withoutPhotos)
        XCTAssertEqual(model.activeCategory, "建築")
        // 入れると種類は下りる
        model.toggleWithoutPhotos()
        XCTAssertNil(model.activeCategory)
        XCTAssertTrue(model.withoutPhotos)
        // 欄やリストの × で外れて、写真のピンが戻る
        model.clear(PhotoMapViewModel.ActiveFilter(kind: .withoutPhotos, name: PhotoMapViewModel.withoutPhotosLabel))
        XCTAssertFalse(model.withoutPhotos)
        XCTAssertEqual(model.shown.count, 4)
        XCTAssertEqual(model.listSpots.count, 3)
    }

    /// 「近くの城を地図で見る」（2026-12-22）: 写真のピンを隠し、そのバッジが数える観光スポットだけにする。
    /// 前の語と種類は外す。× で外すと写真のピンが戻る。種類を選んでも外れる
    func testPlaceFilterShowsOnlyThatBadgesSpots() async {
        let castles = spotsJSON.replacingOccurrences(of: "\"slug\":\"kotohira\"", with: "\"category\":\"城\",\"slug\":\"kotohira\"")
        XCTAssertNotEqual(castles, spotsJSON, "見本に分類を足せていない")
        let model = await loaded(spots: castles)
        model.query = "たかや"
        model.select(category: "建築")
        model.show(place: .castle)
        // 引いていても（枠が無くても）置く
        XCTAssertEqual(model.officialPins.map(\.slug), ["kotohira"])
        XCTAssertEqual(model.listSpots.map(\.slug), ["kotohira"])
        XCTAssertTrue(model.shown.isEmpty)
        XCTAssertNil(model.activeCategory)
        XCTAssertEqual(model.query, "")
        XCTAssertEqual(model.activeFilters.map(\.name), ["城"])
        XCTAssertTrue(model.isFiltering)
        model.clear(model.activeFilters[0])
        XCTAssertNil(model.place)
        XCTAssertEqual(model.shown.count, 4)
        model.show(place: .castle)
        model.select(category: "建築")
        XCTAssertNil(model.place)
    }

    /// 写真を読めなかった回は「写真がまだ無い所」を出さない（写真のある所を「まだ無い」と言わない）
    func testWithoutPhotosNeedsKnownPhotos() async {
        let model = PhotoMapViewModel()
        XCTAssertFalse(model.canFilterWithoutPhotos)
        model.toggleWithoutPhotos()
        XCTAssertFalse(model.withoutPhotos, "写真を読む前に入った")
    }

    /// 名前で絞っているときは倍率に関係なく当たったものが出る（owner が名前で探す入口）
    func testQueryShowsMatchingSpotsRegardlessOfZoom() async {
        let model = await loaded(spots: spotsJSON)
        model.query = "たかや"
        XCTAssertEqual(model.officialPins.map(\.slug), ["takaya-jinja"])
        model.query = ""
        XCTAssertTrue(model.officialPins.isEmpty)
        XCTAssertTrue(model.stillShown(official: nil) == false)
    }

    /// 「もしかして」を探すのは、語が何にも当たらないと決まったときだけ。押すと、欄の語がその名前になり、
    /// ピンが返り、枠は**選んだ所だけ**（名前の似た所や同じ名前の撮影地に引っぱられない）
    func testChoosingACloseSpot() async throws {
        // 「高屋神社」の名前を持つ所が、離れた所にもう1つある
        let twin = spotsJSON.replacingOccurrences(of: "金刀比羅宮", with: "高屋神社 奥宮")
        let model = PhotoMapViewModel()
        model.query = "高屋神杜"
        XCTAssertFalse(model.searchesCloseSpots, "読む前に探し始めた")
        await model.load(environment: environment(spots: twin))
        await model.awaitIndex()
        XCTAssertTrue(model.searchesCloseSpots)
        model.query = "たかや"
        XCTAssertFalse(model.searchesCloseSpots, "当たっているのに探した")
        model.query = "高屋神杜"
        // 範囲で絞っていても、押した所へ出られる
        model.update(visible: MapFraming.Frame(latitude: 48.85, longitude: 2.35, latitudeSpan: 0.2, longitudeSpan: 0.2))
        model.applyArea()

        let spot = try XCTUnwrap(model.officialSpots.first { $0.slug == "takaya-jinja" })
        let pin = model.choose(suggested: spot)
        XCTAssertEqual(pin?.spotId, "sp_a1", "札を開くピンが無い")
        XCTAssertEqual(model.query, "高屋神社")
        XCTAssertNil(model.areaFrame)
        XCTAssertTrue(model.reframesOnFilterChange)
        XCTAssertEqual(model.officialPins.count, 2)
        XCTAssertEqual(try XCTUnwrap(model.frame).latitude, 34.14, accuracy: 0.0001)
        XCTAssertFalse(model.searchesCloseSpots)
        // 語を変えたら、いつもの枠に戻る
        model.query = "網走"
        XCTAssertEqual(try XCTUnwrap(model.frame).latitude, 44.02, accuracy: 0.0001)
    }

    /// 🔴 「もしかして」で選んだ所の枠は、ほかの絞り込みを変えたら捨てる。語が同じままなので残っていて、
    /// 種類のチップを押すと（画面はそこで寄せ直す）当たった写真ではなく選んだ所へ戻っていた
    func testSuggestedFrameIsDroppedWhenFiltersChange() async throws {
        // 観光スポット「東京」（北の離れた所）と、撮影地が「東京」の写真
        let model = await loaded(spots: spotsJSON.replacingOccurrences(of: "網走の流氷", with: "東京"))
        let spot = try XCTUnwrap(model.officialSpots.first { $0.spotId == "sp_c3" })
        let changes: [(String, (PhotoMapViewModel) -> Void)] = [
            ("種類", { $0.select(category: "街") }),
            ("範囲", { $0.applyArea() }),
            ("写真がまだ無い所を入れて外す", { $0.toggleWithoutPhotos(); $0.toggleWithoutPhotos() }),
        ]
        model.update(visible: MapFraming.Frame(latitude: 35.68, longitude: 139.76, latitudeSpan: 1, longitudeSpan: 1))
        for (name, change) in changes {
            _ = model.choose(suggested: spot)
            XCTAssertEqual(try XCTUnwrap(model.frame).latitude, 44.02, accuracy: 0.0001, name)
            change(model)
            XCTAssertEqual(model.query, "東京")
            XCTAssertEqual(try XCTUnwrap(model.frame).latitude, 35.68, accuracy: 0.0001, "\(name): 選んだ所の枠が残った")
            model.select(category: nil)
        }
        _ = model.choose(suggested: spot)
        model.show(place: .castle)
        XCTAssertNil(model.frame, "場所のバッジで絞ったのに、選んだ所の枠が残った")
    }

    /// 索引が届くまでは「もしかして」を探さない（写真だけ先に読めた間に、空の索引で「似た名前は無い」と決めない）
    func testWaitsForIndexBeforeLookingForCloseSpots() async {
        let gate = Gate()
        let model = PhotoMapViewModel()
        model.query = "高屋神杜"
        await model.load(environment: environment(spots: spotsJSON, indexGate: gate))
        XCTAssertTrue(model.hasNothingToShow)
        XCTAssertFalse(model.searchesCloseSpots)
        await gate.open()
        await model.awaitIndex()
        XCTAssertTrue(model.searchesCloseSpots)
    }

    /// 🔴 **別名でも当てる（「さがす」と同じ当て方）。** 「さがす」で別名に当たったスポットを
    /// 地図へ持ってくると、地図は名前・読み・地域だけで当てていて「見つかりませんでした」になった
    func testQueryMatchesSpotAliasesLikeSearch() async {
        let model = PhotoMapViewModel()
        // 語は先に入っている（「さがす」から持ってきた回）。別名が届いた時点で数え直す
        model.query = "天空の鳥居"
        await model.load(environment: environment(
            spots: spotsJSON, aliases: #"[{"s":"takaya-jinja","n":"高屋神社","a":["天空の鳥居"]}]"#))
        await model.awaitIndex()
        XCTAssertEqual(model.officialPins.map(\.slug), ["takaya-jinja"])
        XCTAssertFalse(model.hasNothingToShow, "別名で当たるのに「見つかりませんでした」")
    }

    /// 🔴 **別名を取り終えた印が立った時点で、別名のピンがもう出ている。** 印より先に
    /// 「当たらなかった」と決めると、探すから別名だけで当たる語が来た回に語への寄せが下りていた
    func testAliasesSettledOnlyAfterAliasPinsAreIn() async {
        let model = PhotoMapViewModel()
        model.query = "天空の鳥居"
        let loading = Task { await model.load(environment: environment(
            spots: spotsJSON, aliases: #"[{"s":"takaya-jinja","n":"高屋神社","a":["天空の鳥居"]}]"#)) }
        var spins = 0
        while !model.aliasesSettled && spins < 100_000 { spins += 1; await Task.yield() }
        XCTAssertTrue(model.aliasesSettled, "別名を取り終えた印が立たない")
        XCTAssertEqual(model.officialPins.map(\.slug), ["takaya-jinja"],
                       "取り終えたと知らせたのに、別名のピンがまだ無い（寄せが下りる）")
        await loading.value
    }

    /// 🔴 **名前で絞ってスポットだけ当たった回に「見つかりませんでした」と言わない。**
    /// 帯は写真もスポットも無いときだけ
    func testNoResultsOnlyWhenNeitherPhotosNorSpotsMatch() async {
        let model = await loaded(spots: spotsJSON)
        XCTAssertFalse(model.hasNothingToShow)
        model.query = "たかや"
        XCTAssertTrue(model.shown.isEmpty, "下ごしらえ: 写真は当たらない")
        XCTAssertFalse(model.hasNothingToShow, "スポットが出ているのに「見つかりませんでした」")
        model.query = "どこにもない場所"
        XCTAssertTrue(model.hasNothingToShow)
    }

    /// 🔴 **名前で当たったスポットへ寄せる。** 写真が当たらずスポットだけ
    /// 当たった回は、その座標群から枠を作る（写真が当たれば今までどおり写真の枠）
    func testFrameFallsBackToMatchingSpots() async throws {
        let model = await loaded(spots: spotsJSON)
        model.query = "たかや"
        let frame = try XCTUnwrap(model.frame, "スポットだけ当たった回に枠が無い")
        XCTAssertEqual(frame.latitude, 34.14, accuracy: 0.01)
        XCTAssertEqual(frame.longitude, 133.68, accuracy: 0.01)

        model.query = "パリ"
        let paris = try XCTUnwrap(model.frame)
        XCTAssertEqual(paris.latitude, 48.85, accuracy: 0.01, "写真が当たる回は写真の枠")

        model.query = "どこにもない場所"
        XCTAssertNil(model.frame)
    }

    /// **枠は描き直しのたびに計算しない**（run 206 の調べ）。画面は描くたびに `frame` を読み、
    /// 塊の計算は地点が世界に数百あると Debug で1回 60ms ほどかかる。材料が変わったときだけ計算し直す
    func testFrameIsComputedOnlyWhenPinsChange() async throws {
        let model = await loaded(spots: spotsJSON)
        let first = model.frame
        let computed = model.frameComputations
        for _ in 0..<5 { XCTAssertEqual(model.frame, first) }
        XCTAssertEqual(model.frameComputations, computed, "同じピンのまま読み直すたびに計算した")

        model.query = "パリ"
        let paris = try XCTUnwrap(model.frame)
        XCTAssertEqual(paris.latitude, 48.85, accuracy: 0.01, "絞ったら新しいピンで計算し直す")
        XCTAssertEqual(model.frameComputations, computed + 1)
        model.query = "たかや"
        XCTAssertEqual(model.frame?.latitude ?? 0, 34.14, accuracy: 0.01, "スポットだけ当たった回も古い枠を返さない")
    }

    /// **地図を動かしてスポットが入れ替わっても、写真の枠は計算し直さない**（67f4f26 のレビュー）。
    /// 検索語が空の間、枠はスポットを使わない
    func testMovingTheMapDoesNotRecomputeThePhotoFrame() async {
        let model = await loaded(spots: spotsJSON)
        let first = model.frame
        let computed = model.frameComputations
        model.update(visible: narrow())
        XCTAssertFalse(model.officialPins.isEmpty, "下ごしらえ: 寄せるとスポットのピンが入れ替わる")
        XCTAssertEqual(model.frame, first)
        XCTAssertEqual(model.frameComputations, computed, "スポットが入れ替わるたびに写真の枠を計算し直した")
    }

    /// **索引が届く前に打った検索語でも、届いたらスポットの枠に寄る**（67f4f26 のレビュー）。
    /// 覚えた「枠なし」を、スポットが届いたときに捨てる
    func testSpotFrameFollowsAnIndexThatArrivesLate() async {
        let model = PhotoMapViewModel()
        let gate = Gate()
        await model.load(environment: environment(spots: spotsJSON, indexGate: gate))
        model.query = "たかや"
        XCTAssertNil(model.frame, "下ごしらえ: 索引が届く前は当たるものが無い")
        await gate.open()
        await model.awaitIndex()
        XCTAssertEqual(model.frame?.latitude ?? 0, 34.14, accuracy: 0.01, "届いたスポットに寄らない")
    }

    /// 🔴 **写真は索引を待たない。** 索引が届かない間も写真が届いた時点で
    /// `loaded` になり、索引はあとから届いてピンだけ入れ替わる。
    /// 直列に待つと、写真のピンと最初の寄せが最大20秒（通信の上限）遅れる
    func testPhotosDoNotWaitForTheIndex() async throws {
        let model = PhotoMapViewModel()
        let gate = Gate()
        let env = environment(spots: spotsJSON, indexGate: gate)
        let loading = Task { await model.load(environment: env) }
        var waited = 0.0
        while !model.loaded && waited < 0.5 {
            try await Task.sleep(nanoseconds: 50_000_000)
            waited += 0.05
        }
        XCTAssertTrue(model.loaded, "索引を待ってから写真を出している（\(waited)秒待った）")
        XCTAssertEqual(model.shown.count, 4)
        XCTAssertTrue(model.officialSpots.isEmpty, "索引はまだ届いていないはず")

        // 索引を放す（写真が索引を待つ作りだと、ここまで load が返らない）
        await gate.open()
        await loading.value
        await model.awaitIndex()
        model.update(visible: narrow())
        XCTAssertEqual(model.officialPins.map(\.slug), ["takaya-jinja", "kotohira"])
    }

    /// 🔴 **「もう一度試す」を続けて押しても、古い回の答えで新しい回を上書きしない**
    /// （2026-10-02 のレビュー: 前の回の索引を取り消さずに作り直していた）
    func testOlderLoadDoesNotOverwriteNewerOne() async throws {
        let model = PhotoMapViewModel()
        let gate = Gate()
        // 🔴 **決め打ちは先に全部決める**（2026-12-11・Mac run 2370 で止まった）。前は2回目のあとに `StubProtocol.reset` で
        // 答えを差し替えていたが、1回目の裏の通信（結びの表は索引と並行に取る）が飛んでいる最中に中身を書き換えていた。
        // 1回目は別の道（`spots-old.json`）で1件を返す
        let first = environment(spots: """
        [{"spotId":"sp_c3","slug":"abashiri-ryuhyo","name":"網走の流氷","coords":{"lat":44.02,"lng":144.28},"stage":"review"}]
        """, indexGate: gate, indexPath: "/app/data/spots-old.json")
        let second = environment(spots: spotsJSON, resets: false)
        // 1回目: 索引の手前で止める
        await model.load(environment: first)
        await gate.untilWaiting(1)
        // 2回目: すぐ届く（3件）
        await model.load(environment: second)
        await model.awaitIndex()
        XCTAssertEqual(model.officialSpots.count, 3)
        XCTAssertFalse(model.isLoading)
        // 1回目が遅れて別の答え（1件）を受け取っても書かない
        await gate.open()
        // 1回目は2回目が始まった時点で取り消してあるので、門を開けても要求は出ない（出ても書かない）。少し待って確かめる
        for _ in 0..<40 {
            await Task.yield()
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertEqual(model.officialSpots.count, 3, "古い回の索引が新しい回を上書きした")
    }

    /// 札は**いま出ているピンのぶんだけ**（写真の札と同じ約束）
    func testOfficialCardFollowsThePins() async throws {
        let model = await loaded(spots: spotsJSON)
        model.update(visible: narrow())
        let pin = try XCTUnwrap(model.officialPins.first)
        XCTAssertTrue(model.stillShown(official: pin))
        XCTAssertEqual(model.officialSpot(for: pin)?.name, "高屋神社")
        model.update(visible: narrow(lat: 44.02, lng: 144.28))
        XCTAssertFalse(model.stillShown(official: pin))
    }
}

// MARK: - 押した札の始末

extension PhotoMapViewModelTests {

    /// **絞り込みで消えたピンの札は出さない。**
    /// 札は値の写しなので、消えても無関係な地図の上に浮いたまま残っていた
    func testDropsTheCardWhenItsPinIsFilteredOut() async throws {
        let model = await loaded()
        let tokyo = try XCTUnwrap(model.pins.first { $0.photos.contains { $0.id == "c" } })
        XCTAssertNotNil(PhotoMapViewModel.refreshed(tokyo, in: model.pins))

        model.query = "パリ"
        XCTAssertNil(PhotoMapViewModel.refreshed(tokyo, in: model.pins))
        // 残っている方の札は出したまま
        XCTAssertNotNil(PhotoMapViewModel.refreshed(model.pins.first, in: model.pins))
    }

    func testNilIsNeverShown() async {
        let model = await loaded()
        XCTAssertNil(PhotoMapViewModel.refreshed(nil, in: model.pins))
    }
}

// MARK: - 地図を動かしたときの静けさ

extension PhotoMapViewModelTests {

    /// **地図を動かしても結果は入れ替わらない。**
    ///
    /// 見えている範囲で絞るのは「このエリアを検索」を押したときだけ。
    /// ここが動くと、地図を動かすたびに絞り直し → 描き直し →
    /// またカメラの知らせ、と回り続ける（実機で固まった形）。
    func testMovingTheMapDoesNotChangeTheResult() async {
        let model = await loaded()
        let before = model.shown.map(\.id)
        for i in 0..<5 {
            model.update(visible: MapFraming.Frame(latitude: 35.0 + Double(i), longitude: 139.0,
                                                   latitudeSpan: 0.2, longitudeSpan: 0.2))
        }
        XCTAssertEqual(model.shown.map(\.id), before)
        XCTAssertNil(model.areaFrame)
    }

    /// 「このエリアを検索」は**押せるようになったら、それきり**
    /// （動かすたびに知らせを出さないための形）
    func testCanSearchAreaFlipsOnce() async {
        let model = await loaded()
        XCTAssertFalse(model.canSearchArea)
        model.update(visible: MapFraming.Frame(latitude: 35.0, longitude: 139.0,
                                               latitudeSpan: 0.2, longitudeSpan: 0.2))
        XCTAssertTrue(model.canSearchArea)
        model.update(visible: MapFraming.Frame(latitude: 36.0, longitude: 140.0,
                                               latitudeSpan: 0.2, longitudeSpan: 0.2))
        XCTAssertTrue(model.canSearchArea)
    }
}

/// 地図の文字（B8・B12）。アプリは日本語固定（`AppLanguageTests`）なので
/// 英語の単数形はここでは動かせない——日本語の出方と読み上げ名だけ確かめる
final class PhotoMapTextTests: XCTestCase {
    func testCounts() {
        XCTAssertEqual(PhotoMapViewModel.photoCountLabel(1), "1枚")
        XCTAssertEqual(PhotoMapViewModel.nearbyCountLabel(3), "この周辺の写真3枚")
    }

    /// 札の一覧のボタンは枚数を言う。1枚だけのピンには置かない（札を押すとその写真が開く）
    func testOpenAllLabelOnlyForSeveralPhotos() {
        XCTAssertNil(PhotoMapViewModel.openAllLabel(1))
        XCTAssertEqual(PhotoMapViewModel.openAllLabel(12), "12枚の写真を見る")
    }

    /// B12: 範囲の帯は枚数・地点数の関数を通す（英語の単数形「1 place」はその関数が持つ）
    func testAreaCountLabel() {
        XCTAssertEqual(PhotoMapViewModel.placeCountLabel(1), "1か所")
        XCTAssertEqual(PhotoMapViewModel.areaCountLabel(photos: 3, places: 1), "この範囲の写真3枚\u{2002}1か所")
    }

    /// 写真のピンは撮影地と枚数を読み上げる。撮影地が無ければ札と同じ語
    func testPinSpokenLabel() {
        XCTAssertEqual(PhotoMapViewModel.pinSpokenLabel(place: "パリ", count: 3), "パリ、写真3枚")
        XCTAssertEqual(PhotoMapViewModel.pinSpokenLabel(place: nil, count: 1), "場所の名前なし、写真1枚")
        XCTAssertEqual(PhotoMapViewModel.pinSpokenLabel(place: " ", count: 1), "場所の名前なし、写真1枚")
    }
}
