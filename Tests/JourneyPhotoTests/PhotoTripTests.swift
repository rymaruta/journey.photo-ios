import XCTest
@testable import JourneyPhoto

/// 写真から、次の旅へ（2026-10-14）: 写真の詳細 → 撮影スポット・行きたい・いつ／どう行く・同じ場所で撮って投稿
final class PhotoTripTests: XCTestCase {

    private func photo(_ id: String, location: String? = nil, spotId: String? = nil, published: Bool? = nil) throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"/uploads/\(id).jpg\""]
        if let location { fields.append("\"location\":\"\(location)\"") }
        if let spotId { fields.append("\"spotId\":\"\(spotId)\"") }
        if let published { fields.append("\"published\":\(published)") }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    private func spot(_ json: String) throws -> OfficialSpot {
        try JSONDecoder().decode(OfficialSpot.self, from: Data(json.utf8))
    }

    private var takaya: OfficialSpot {
        get throws {
            try spot(#"{"spotId":"sp_0123456789ab","slug":"takaya-shrine","name":"高屋神社","stage":"published","coords":{"lat":34.14,"lng":133.64},"region":{"prefecture":"香川県"},"seasons":["autumn","spring"]}"#)
        }
    }

    // MARK: - 1. 写真 → 撮影スポット（`spotId` だけで引く）

    /// 撮影地と観光スポットが同じ名前なら1行にまとめる（2026-11-23 判断・ストアの画面写真で「📍金閣寺」と
    /// 「📖 観光スポット 金閣寺 ›」が2行重なって見えた）
    func testPlaceAndSpotWithTheSameNameShareOneRow() throws {
        XCTAssertTrue(PhotoTrip.placeSharesSpotName(location: "金閣寺", spotName: "金閣寺"))
        XCTAssertTrue(PhotoTrip.placeSharesSpotName(location: "金閣寺, 京都", spotName: "金閣寺"))
        XCTAssertTrue(PhotoTrip.placeSharesSpotName(location: " 高屋神社、香川県 ", spotName: "高屋神社"))
        XCTAssertTrue(PhotoTrip.placeSharesSpotName(location: "Kinkaku-ji (Kyoto)", spotName: "kinkaku-ji"))
        XCTAssertFalse(PhotoTrip.placeSharesSpotName(location: "嵐山", spotName: "渡月橋"))
        XCTAssertFalse(PhotoTrip.placeSharesSpotName(location: "京都", spotName: "京都御所"))
        XCTAssertFalse(PhotoTrip.placeSharesSpotName(location: nil, spotName: "金閣寺"))
        XCTAssertFalse(PhotoTrip.placeSharesSpotName(location: "", spotName: ""))

        // 画面: 同じ名前なら観光スポットのリンクを撮影地の行の右に寄せ（名前を添えない）、下の行は出さない。
        // 行き先は2つとも残す（撮影地の頁・観光スポットの頁）
        let view = try AppSources.text("Sources/JourneyPhoto/Features/PhotoDetail/PhotoDetailView.swift")
        XCTAssertTrue(view.contains("if let joined {\n                    spotGuideLink(joined.loaded, joined.spot, nameShown: true)"))
        XCTAssertTrue(view.contains("if let loaded = tripStage.loaded, let spot = loaded.spot, joinedGuide == nil {"),
                      "同じ名前でも観光スポットの行が2行目に残る")
        XCTAssertTrue(view.contains("PhotoTrip.joinsPlaceAndSpot(location: shown.location, spotName: spot.name,"))
        XCTAssertTrue(view.contains("placeLabel(location, spotSuffix: joined == nil, spokenAsPlace: joined != nil)"))
    }

    /// 「行きたい」は、旗が指す場所の名前の行に1つだけ置く（2026-12-30）。読み終えるまでは場所だけ空け、押させない
    func testWishSitsNextToThePlaceItPointsAt() throws {
        let plain = try photo("p", location: "嵐山")
        let tied = try photo("p", location: "嵐山", spotId: "s1")
        let spot = try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            #"{"spotId":"s1","slug":"togetsukyo","name":"渡月橋","stage":"published"}"#.utf8))
        let ready = PhotoTrip.Stage.ready(.init(spotId: "s1", spot: spot, index: [spot], photos: nil))
        let gone = PhotoTrip.Stage.ready(.init(spotId: "s1", spot: nil, index: [], photos: nil))
        let arashiyama = PhotoTrip.WishSlot.shown(try XCTUnwrap(PhotoTrip.destination(photo: plain, spot: nil)))

        func check(_ photo: Photo, _ stage: PhotoTrip.Stage, joined: Bool = false,
                   place: PhotoTrip.WishSlot, spot: PhotoTrip.WishSlot, _ why: String, line: UInt = #line) {
            let slots = PhotoTrip.wishSlots(photo: photo, stage: stage, joined: joined)
            XCTAssertEqual(slots.place, place, why, line: line)
            XCTAssertEqual(slots.spot, spot, why, line: line)
        }
        check(plain, .none, place: arashiyama, spot: .none, "観光スポットの無い写真は撮影地の行")
        check(tied, .loading, place: .reserved, spot: .none, "読む前に押せると、別の鍵に入る")
        check(tied, ready, place: .none, spot: .shown(.spot(spot)), "結ばれた写真は観光スポットの行")
        check(tied, ready, joined: true, place: .shown(.spot(spot)), spot: .none, "1行にまとまる写真はその行に観光スポットの旗")
        check(tied, gone, place: arashiyama, spot: .none, "台帳に無ければ撮影地の行")
        // 公開でない写真の撮影地は行きたいに入れさせない。空きも作らない
        let draft = try photo("p", location: "嵐山", published: false)
        check(draft, .loading, place: .none, spot: .none, "下書き")
        check(draft, .none, place: .none, spot: .none, "下書き")
    }

    /// 名前が切れるなら「行きたい」は下の行へ。「行きたい」の無い写真はいつも1行
    func testWishMovesBelowWhenTheNameDoesNotFit() {
        XCTAssertTrue(PlaceWishLayout.fitsInOneRow(place: 200, wish: 94, spacing: 12, available: 358))
        XCTAssertFalse(PlaceWishLayout.fitsInOneRow(place: 260, wish: 94, spacing: 12, available: 358))
        XCTAssertTrue(PlaceWishLayout.fitsInOneRow(place: 500, wish: 0, spacing: 12, available: 358))
    }

    /// 全角と半角を同じに扱い、「・」「/」でも区切る。別の場所とは合わない（外れても2行になるだけ・2026-11-23 判断）
    func testPlaceAndSpotNameMatchIgnoresWidthAndMoreSeparators() {
        XCTAssertTrue(PhotoTrip.placeSharesSpotName(location: "ＵＳＪ", spotName: "USJ"))
        XCTAssertTrue(PhotoTrip.placeSharesSpotName(location: "ﾕﾆﾊﾞｰｻﾙ", spotName: "ユニバーサル"))
        XCTAssertTrue(PhotoTrip.placeSharesSpotName(location: "金閣寺・京都", spotName: "金閣寺"))
        XCTAssertTrue(PhotoTrip.placeSharesSpotName(location: "金閣寺/京都", spotName: "金閣寺"))
        XCTAssertTrue(PhotoTrip.placeSharesSpotName(location: "金閣寺／京都", spotName: "金閣寺"))
        // 別の場所とは合わない
        XCTAssertFalse(PhotoTrip.placeSharesSpotName(location: "京都・金閣寺", spotName: "金閣寺"))
        XCTAssertFalse(PhotoTrip.placeSharesSpotName(location: "ＵＳＪ前", spotName: "USJ"))
        XCTAssertFalse(PhotoTrip.placeSharesSpotName(location: "・", spotName: ""))
    }

    /// 大きな字（AX）では1行にまとめない（右の「観光スポット ›」が幅を取り、撮影地の名前が「…」だけになる）
    func testPlaceAndSpotStayOnTwoRowsAtAccessibilitySizes() throws {
        XCTAssertTrue(PhotoTrip.joinsPlaceAndSpot(location: "金閣寺", spotName: "金閣寺", accessibilitySize: false))
        XCTAssertFalse(PhotoTrip.joinsPlaceAndSpot(location: "金閣寺", spotName: "金閣寺", accessibilitySize: true))
        XCTAssertFalse(PhotoTrip.joinsPlaceAndSpot(location: "嵐山", spotName: "渡月橋", accessibilitySize: false))
        let view = try AppSources.text("Sources/JourneyPhoto/Features/PhotoDetail/PhotoDetailView.swift")
        XCTAssertTrue(view.contains("accessibilitySize: placeTypeSize.isAccessibilitySize) else { return nil }"),
                      "まとめるかの判断に字の大きさが入っていない")
        XCTAssertTrue(view.contains("@Environment(\\.dynamicTypeSize) private var placeTypeSize"))
    }

    /// まとめたときは「撮影地の詳細」の添え書きが無いので、撮影地のリンクは「撮影地: 金閣寺」と読む
    /// （隣の「観光スポット: 金閣寺」と聞き分けられるように）
    func testJoinedPlaceLinkIsSpokenAsPlace() throws {
        XCTAssertEqual(PhotoTrip.placeSpokenName("金閣寺", joined: true), L("撮影地: 金閣寺", "Place: 金閣寺"))
        XCTAssertEqual(PhotoTrip.placeSpokenName("金閣寺", joined: false), "金閣寺")
        XCTAssertNotEqual(PhotoTrip.placeSpokenName("金閣寺", joined: true), L("観光スポット: 金閣寺", "Photo spot: 金閣寺"))
        let view = try AppSources.text("Sources/JourneyPhoto/Features/PhotoDetail/PhotoDetailView.swift")
        XCTAssertTrue(view.contains(".accessibilityLabel(PhotoTrip.placeSpokenName(LocationMatch.display(location), joined: spokenAsPlace))"),
                      "撮影地のリンクに読み上げの名前が無い")
        XCTAssertTrue(view.contains("placeLabel(location, spotSuffix: false, spokenAsPlace: joined != nil)"))
    }

    func testSpotIsFoundOnlyBySpotId() throws {
        let index = [try takaya]
        XCTAssertEqual(PhotoTrip.spot(for: try photo("a", spotId: "sp_0123456789ab"), in: index)?.slug, "takaya-shrine")
        XCTAssertNil(PhotoTrip.spot(for: try photo("b", location: "高屋神社"), in: index),
                     "撮影地の文字列では台帳の行に当てない（紐付けは spotId だけ）")
        XCTAssertNil(PhotoTrip.spot(for: try photo("c", spotId: "sp_ffffffffffff"), in: index), "索引に無い行")
        XCTAssertNil(PhotoTrip.spot(for: try photo("d", spotId: "sp_0123456789ab"), in: nil), "索引が読めない")
        XCTAssertNil(PhotoTrip.spot(for: try photo("e", spotId: "  "), in: index), "空の spotId")
    }

    // MARK: - 3. 行きたい（鍵はスポットの頁・撮影地の頁と同じ）

    func testWishKeyMatchesTheSpotPageAndThePlacePage() throws {
        let spot = try takaya
        let onSpot = try XCTUnwrap(PhotoTrip.destination(photo: try photo("a", location: "高屋神社, 香川", spotId: spot.spotId),
                                                         spot: spot))
        // `OfficialSpotView.wishKey` と同じ（`SavedSpotKey.official(spot.slug)`）
        XCTAssertEqual(onSpot.wishKey, SavedSpotKey.official(spot.slug))
        XCTAssertEqual(onSpot.wishKey, "SPOT-takaya-shrine")
        XCTAssertEqual(onSpot.name, "高屋神社")

        // 台帳の行が無い写真は撮影地のスラッグ（`SpotDetailView` の「行きたい」の鍵 = `DerivedSpot.Place.slug`）
        let onPlace = try XCTUnwrap(PhotoTrip.destination(photo: try photo("b", location: "Paris"), spot: nil))
        XCTAssertEqual(onPlace.wishKey, LocationSlug.make("Paris"))
        XCTAssertFalse(SavedSpotKey.isOfficial(onPlace.wishKey), "撮影地の鍵に SPOT- を付けない（別物を1件に見せない）")
    }

    /// 行き先の分からない写真には何も出さない（壊れない）
    func testNoDestinationWithoutSpotOrPlace() throws {
        XCTAssertNil(PhotoTrip.destination(photo: try photo("a"), spot: nil), "spotId も撮影地も無い")
        XCTAssertNil(PhotoTrip.destination(photo: try photo("b", location: "   "), spot: nil), "空白だけの撮影地")
        XCTAssertNil(PhotoTrip.destination(photo: try photo("c", location: "---"), spot: nil),
                     "スラッグが空になる撮影地（押しても何も残らない）")
        // spotId があっても索引で引けなければ、撮影地にもどる
        let fallback = PhotoTrip.destination(photo: try photo("d", location: "金沢", spotId: "sp_ffffffffffff"), spot: nil)
        XCTAssertEqual(fallback?.wishKey, LocationSlug.make("金沢"))
        XCTAssertNil(fallback?.spot)
        XCTAssertFalse(PhotoTrip.offersDirections(fallback), "撮影地の文字列には経路を出さない")
    }

    // MARK: - 4. いつ・どう行く

    func testWhenLineIsTheNextGoldenHourInTheSpotsClock() throws {
        let spot = try takaya
        let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        // 2026-10-14 12:00 JST（朝のゴールデンアワーは過ぎている → 今日の夕方）
        let noon = Date(timeIntervalSince1970: 1_791_946_800)
        let line = try XCTUnwrap(PhotoTrip.whenLine(spot: spot, now: noon, deviceZone: tokyo))
        XCTAssertTrue(line.hasPrefix(L("次のゴールデンアワー \(L("今日", "today"))", "Next golden hour \(L("今日", "today"))")), line)
        XCTAssertTrue(line.contains("17:"), "夕方の時刻: \(line)")
        XCTAssertFalse(line.contains(L("（現地）", " (local)")), "同じ時計なら「現地」と添えない")

        // 23:00 JST → 明日の朝
        let night = noon.addingTimeInterval(11 * 3600)
        let tomorrow = try XCTUnwrap(PhotoTrip.whenLine(spot: spot, now: night, deviceZone: tokyo))
        XCTAssertTrue(tomorrow.contains(L("明日", "tomorrow")), tomorrow)
        XCTAssertTrue(tomorrow.contains("05:") || tomorrow.contains("06:"), tomorrow)

        // 端末が別の時計なら「現地」と添える
        let paris = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        XCTAssertTrue(try XCTUnwrap(PhotoTrip.whenLine(spot: spot, now: noon, deviceZone: paris)).contains(L("（現地）", " (local)")))
    }

    func testWhenLineFallsBackToSeasonsAndOtherwiseShowsNothing() throws {
        let noCoords = try spot(#"{"spotId":"sp_000000000001","slug":"x","name":"X","stage":"published","seasons":["winter","autumn","bogus"]}"#)
        XCTAssertEqual(PhotoTrip.whenLine(spot: noCoords, now: Date()),
                       L("おすすめの季節 秋、冬", "Best in Autumn, Winter"), "季節は巡りの順・知らない季節は落とす")
        let bare = try spot(#"{"spotId":"sp_000000000002","slug":"y","name":"Y","stage":"review"}"#)
        XCTAssertNil(PhotoTrip.whenLine(spot: bare, now: Date()), "分からないときは行ごと出さない（作り話をしない）")
        XCTAssertTrue(PhotoTrip.offersDirections(.spot(try takaya)))
        XCTAssertFalse(PhotoTrip.offersDirections(.spot(bare)), "座標の無いスポットには経路を出さない")
        XCTAssertFalse(PhotoTrip.offersDirections(nil))
    }

    // MARK: - 2. 投稿で撮影地の欄から撮影スポットを選ぶ → spotId

    func testPickedSpotInThePlaceFieldSendsSpotId() {
        let target = UploadSpotTarget(spotId: "sp_0123456789ab", name: "高屋神社", coords: nil)
        var item = PendingPhoto(prepared: ImagePreparer.Prepared(data: Data(), fileName: "p.jpg", contentType: "image/jpeg",
                                                                  exif: nil, coords: nil, takenOn: nil))
        item.location = "高屋神社"
        XCTAssertNil(UploadSpotTarget.spotIdToSend(screen: nil, for: item), "選んでいない写真には付けない")
        item.pickedSpot = target
        XCTAssertEqual(UploadSpotTarget.spotIdToSend(screen: nil, for: item), "sp_0123456789ab")
        // **写真ごとに選んだほうが先**: 「高屋」の画面から開いて「高屋神社」を選んだら高屋神社
        let screen = UploadSpotTarget(spotId: "sp_aaaaaaaaaaaa", name: "高屋", coords: nil)
        XCTAssertEqual(UploadSpotTarget.spotIdToSend(screen: screen, for: item), "sp_0123456789ab",
                       "選んだ候補と違うスポットの spotId が付く")
        // 選んでいなければ画面の行き先
        item.pickedSpot = nil
        XCTAssertEqual(UploadSpotTarget.spotIdToSend(screen: screen, for: item), "sp_aaaaaaaaaaaa")
        item.pickedSpot = target
        // 撮影地を空にしたら付けない
        item.location = ""
        XCTAssertNil(UploadSpotTarget.spotIdToSend(screen: nil, for: item), "撮影地を空にした")
    }

    /// スポットの頁の「投稿しました」は、その頁のスポットで送ったときだけ
    func testPostedToSpotCountsOnlyTheScreensSpot() {
        let screen = UploadSpotTarget(spotId: "sp_aaaaaaaaaaaa", name: "高屋", coords: nil)
        XCTAssertTrue(UploadSpotTarget.countsForScreen(sentSpotId: "sp_aaaaaaaaaaaa", screen: screen,
                                                       published: true, everyone: true))
        XCTAssertFalse(UploadSpotTarget.countsForScreen(sentSpotId: "sp_0123456789ab", screen: screen,
                                                        published: true, everyone: true), "別のスポットを選んだ投稿")
        XCTAssertFalse(UploadSpotTarget.countsForScreen(sentSpotId: "sp_0123456789ab", screen: nil,
                                                        published: true, everyone: true), "スポットの画面から開いていない")
        XCTAssertFalse(UploadSpotTarget.countsForScreen(sentSpotId: nil, screen: screen, published: true, everyone: true))
        XCTAssertFalse(UploadSpotTarget.countsForScreen(sentSpotId: "sp_aaaaaaaaaaaa", screen: screen,
                                                        published: false, everyone: true), "下書き")
        XCTAssertFalse(UploadSpotTarget.countsForScreen(sentSpotId: "sp_aaaaaaaaaaaa", screen: screen,
                                                        published: true, everyone: false), "範囲を絞った")
    }

    /// 手で書き換えたら外す（選んだ名前のままのときだけ持つ）
    func testRewritingThePlaceDropsThePickedSpot() {
        let target = UploadSpotTarget(spotId: "sp_0123456789ab", name: "高屋神社", coords: nil)
        XCTAssertTrue(UploadSpotTarget.keepsPicked(target, typed: "高屋神社"))
        XCTAssertFalse(UploadSpotTarget.keepsPicked(target, typed: "高屋神社の雲海"))
        XCTAssertFalse(UploadSpotTarget.keepsPicked(target, typed: "東京タワー"))
        XCTAssertFalse(UploadSpotTarget.keepsPicked(nil, typed: "高屋神社"))
    }

    // MARK: - 5. 作例を重ねて撮った1枚 → 投稿

    func testComposeShotOpensTheSpotUploadOnlyWhenPosted() {
        XCTAssertFalse(SpotComposePost.opensUpload(nil), "閉じるで閉じた回は投稿画面を開かない")
        let capture = ComposeShot(data: Data([1]), metadata: [:], capturedAt: Date()).cameraCapture
        XCTAssertTrue(SpotComposePost.opensUpload(capture))
    }

    // MARK: - 2. 写真を送った直後に前の写真のものを出さない・4. 読み込み中は行きたいを出さない

    func testStageUsesOnlyTheCurrentPhotosSpotId() throws {
        let spot = try takaya
        let a = PhotoTrip.Loaded(spotId: "sp_0123456789ab", spot: spot, index: [spot], photos: nil)
        // 前の写真（a）の読み込みだけが残っている状態で、別の spotId の写真へ送った
        let next = try photo("n", location: "金沢", spotId: "sp_ffffffffffff")
        let stage = PhotoTrip.stage(photoSpotId: next.spotId, loaded: a)
        XCTAssertNil(stage.loaded, "前の写真のスポットを出している")
        XCTAssertNil(PhotoTrip.sectionDestination(photo: next, stage: stage),
                     "読み込み中に行きたいを出すと、読み終わりで鍵が変わる")
        // spotId の無い写真へ送った → 前の写真のスポットは使わず、撮影地の行き先
        let plain = try photo("p", location: "金沢")
        let none = PhotoTrip.stage(photoSpotId: plain.spotId, loaded: a)
        XCTAssertNil(none.loaded)
        XCTAssertEqual(PhotoTrip.sectionDestination(photo: plain, stage: none)?.wishKey, LocationSlug.make("金沢"))
        // 同じ spotId（前後の空白は同じに見る）なら使う
        let same = PhotoTrip.stage(photoSpotId: " sp_0123456789ab ", loaded: a)
        XCTAssertEqual(same.loaded?.spot?.slug, "takaya-shrine")
        let here = try photo("s", location: "高屋神社", spotId: "sp_0123456789ab")
        XCTAssertEqual(PhotoTrip.sectionDestination(photo: here, stage: same)?.wishKey, "SPOT-takaya-shrine")
        // 写真は後から足す（段は索引を読んだ時点で出る）
        XCTAssertNil(a.photos)
        let withPhotos = a.withPhotos([here])
        XCTAssertEqual(withPhotos.photos?.map(\.id), ["s"])
        XCTAssertEqual(withPhotos.spotId, a.spotId)
        XCTAssertEqual(withPhotos.spot?.slug, "takaya-shrine")
        // 読み終えたが索引に無い → 撮影地に戻る（スポットの行・経路・時刻は出ない）
        let missing = PhotoTrip.Loaded(spotId: "sp_ffffffffffff", spot: nil, index: [], photos: nil)
        let fallback = PhotoTrip.sectionDestination(photo: next, stage: PhotoTrip.stage(photoSpotId: next.spotId, loaded: missing))
        XCTAssertNil(fallback?.spot)
        XCTAssertEqual(fallback?.wishKey, LocationSlug.make("金沢"))
    }

    // MARK: - 7. 撮影地の「行きたい」は公開の写真だけ

    func testPlaceWishOnlyForPublicPhotos() throws {
        func decoded(_ extra: String) throws -> Photo {
            try JSONDecoder.api.decode(Photo.self, from: Data(
                "{\"id\":\"x\",\"src\":\"/uploads/x.jpg\",\"location\":\"金沢\"\(extra)}".utf8))
        }
        XCTAssertNotNil(PhotoTrip.destination(photo: try decoded(""), spot: nil), "公開の一覧の写真（published 無し）")
        XCTAssertNotNil(PhotoTrip.destination(photo: try decoded(",\"published\":true,\"audience\":\"everyone\""), spot: nil))
        XCTAssertNil(PhotoTrip.destination(photo: try decoded(",\"published\":false"), spot: nil), "下書き")
        XCTAssertNil(PhotoTrip.destination(photo: try decoded(",\"audience\":\"followers\""), spot: nil), "フォロワーのみ")
        XCTAssertNil(PhotoTrip.destination(photo: try decoded(",\"audience\":\"closeFriends\""), spot: nil), "親しい友達")
        XCTAssertNil(PhotoTrip.destination(photo: try decoded(",\"audience\":\"somethingNew\""), spot: nil), "知らない範囲は絞った側")
        // 台帳のスポットは公開の台帳なので、絞った写真でも出す
        XCTAssertNotNil(PhotoTrip.destination(photo: try decoded(",\"published\":false"), spot: try takaya))
    }

    // MARK: - 4. 白夜・極夜・日付変更線

    func testPolarDaysFallBackToSeasons() throws {
        // スヴァールバル（北緯78°）の夏至の頃は白夜、冬至の頃は極夜——ゴールデンアワーが無い日は季節へ
        let svalbard = try spot(#"{"spotId":"sp_000000000003","slug":"longyearbyen","name":"ロングイェールビーン","stage":"published","coords":{"lat":78.22,"lng":15.65},"timeZone":"Arctic/Longyearbyen","region":{"country":"ノルウェー"},"seasons":["summer"]}"#)
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let midsummer = Date(timeIntervalSince1970: 1_781_870_400)   // 2026-06-19 12:00 UTC
        let midwinter = Date(timeIntervalSince1970: 1_797_854_400)   // 2026-12-21 12:00 UTC
        for now in [midsummer, midwinter] {
            XCTAssertNil(PhotoTrip.nextGolden(spot: svalbard, now: now, deviceZone: utc))
            XCTAssertEqual(PhotoTrip.whenLine(spot: svalbard, now: now, deviceZone: utc), L("おすすめの季節 夏", "Best in Summer"))
        }
    }

    func testDatelineSpotUsesItsOwnCalendar() throws {
        // トンガ（UTC+13）。UTC では 10/13 の 23:00 でも、その土地では 10/14 の正午
        let tonga = try spot(#"{"spotId":"sp_000000000004","slug":"nukualofa","name":"ヌクアロファ","stage":"published","coords":{"lat":-21.14,"lng":-175.2},"timeZone":"Pacific/Tongatapu","region":{"country":"トンガ"}}"#)
        let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let now = Date(timeIntervalSince1970: 1_791_932_400)   // 2026-10-13 23:00 UTC = 10/14 12:00 トンガ
        let line = try XCTUnwrap(PhotoTrip.whenLine(spot: tonga, now: now, deviceZone: tokyo))
        XCTAssertTrue(line.contains(L("今日", "today")), "その土地の今日の夕方: \(line)")
        XCTAssertTrue(line.contains("18:") || line.contains("17:"), line)
        XCTAssertTrue(line.contains(L("（現地）", " (local)")))
    }

    // MARK: - 6. 写真の編集で撮影地をスポットの名前から離したら spotId を外す

    func testEditDropsSpotIdWhenThePlaceLeavesTheSpot() throws {
        let index = [try takaya]
        func clears(_ now: String, spots: [OfficialSpot]? = index, id: String? = "sp_0123456789ab") -> Bool {
            EditPlaceRules.clearsSpotId(spotId: id, openedLocation: "高屋神社", currentLocation: now, spots: spots)
        }
        XCTAssertTrue(clears("東京タワー"))
        XCTAssertTrue(clears(""), "撮影地を空にした")
        XCTAssertTrue(clears("", spots: nil), "空にしたら索引が無くても外す")
        XCTAssertFalse(clears("高屋神社, 香川"), "県を足しただけ")
        XCTAssertFalse(clears("高屋神社"), "変えていない")
        XCTAssertFalse(clears("東京タワー", spots: nil), "索引が読めない（分からないまま外さない）")
        XCTAssertFalse(clears("東京タワー", spots: []), "索引にその spotId が無い")
        XCTAssertFalse(clears("東京タワー", id: nil), "紐付けの無い写真")
        // 開いたときの撮影地にもスポットの名前が無かった（Web で書き換えた・台帳の名前が変わった）なら外さない
        XCTAssertFalse(EditPlaceRules.clearsSpotId(spotId: "sp_0123456789ab", openedLocation: "香川の神社",
                                                   currentLocation: "東京タワー", spots: index),
                       "触っていない紐付けが外れる")
        XCTAssertFalse(EditPlaceRules.clearsSpotId(spotId: "sp_0123456789ab", openedLocation: nil,
                                                   currentLocation: "東京タワー", spots: index))
        XCTAssertTrue(EditPlaceRules.clearsSpotId(spotId: "sp_0123456789ab", openedLocation: "香川の神社",
                                                  currentLocation: "", spots: nil), "空にしたら外す（場所を伏せた）")

        XCTAssertTrue(EditPlaceRules.needsSpotIndexForSpotId(spotId: "sp_0123456789ab", openedLocation: "高屋神社",
                                                             currentLocation: "東京タワー"))
        XCTAssertFalse(EditPlaceRules.needsSpotIndexForSpotId(spotId: nil, openedLocation: "高屋神社", currentLocation: "東京"))
        XCTAssertFalse(EditPlaceRules.needsSpotIndexForSpotId(spotId: "sp_0123456789ab", openedLocation: "高屋神社",
                                                              currentLocation: "  "), "空にしただけで索引を待たせる")

        // 保存の前に索引を待つか（`EditPhotoView` はこれだけを見る）: 座標の無い写真でも、紐付けのある
        // 写真の撮影地を書き換えたら待つ（待たないと spots が空で、外すべき紐付けが残る）
        XCTAssertTrue(EditPlaceRules.needsIndexBeforeSave(openedLocation: "高屋神社", currentLocation: "東京タワー",
                                                          pickedCoords: false, photoCoords: nil, spotId: "sp_0123456789ab"))
        XCTAssertFalse(EditPlaceRules.needsIndexBeforeSave(openedLocation: "高屋神社", currentLocation: "東京タワー",
                                                           pickedCoords: false, photoCoords: nil, spotId: nil))
        XCTAssertTrue(EditPlaceRules.needsIndexBeforeSave(openedLocation: "高屋神社", currentLocation: "東京タワー",
                                                          pickedCoords: false, photoCoords: Photo.Coords(lat: 34.1, lng: 133.6),
                                                          spotId: nil), "座標の決まりの分も残っている")
        XCTAssertFalse(EditPlaceRules.needsIndexBeforeSave(openedLocation: "高屋神社", currentLocation: "",
                                                           pickedCoords: false, photoCoords: nil, spotId: "sp_0123456789ab"))
        // 編集の画面の保存は `EditPhotoChanges.needsIndexBeforeSave` を見る（同じ投稿のほかの写真も数える・`EditPostTests`）
        let linked = try JSONDecoder.api.decode(Photo.self, from: Data(
            #"{"id":"p","src":"/p.jpg","location":"高屋神社","spotId":"sp_0123456789ab"}"#.utf8))
        var linkedFields = EditPhotoChanges.Fields(opening: linked)
        XCTAssertFalse(EditPhotoChanges.needsIndexBeforeSave(photo: linked, fields: linkedFields, others: []))
        linkedFields.location = "東京タワー"
        XCTAssertTrue(EditPhotoChanges.needsIndexBeforeSave(photo: linked, fields: linkedFields, others: []),
                      "写真の編集の保存が、紐付けを外すのに要る索引を待っていない")

        // 送る本文は "spotId": null（サーバーは null で外す）。外さない回はキーごと載せない
        var patch = PhotoPatch()
        patch.location = "東京タワー"
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(patch), as: UTF8.self).contains("spotId"))
        patch.clearSpotId = true
        XCTAssertTrue(String(decoding: try JSONEncoder().encode(patch), as: UTF8.self).contains("\"spotId\":null"))
        var only = PhotoPatch()
        only.clearSpotId = true
        XCTAssertFalse(only.isEmpty, "外すだけの保存が空と見なされる")

        let photo = try JSONDecoder.api.decode(Photo.self, from: Data(
            #"{"id":"e","src":"/uploads/e.jpg","location":"高屋神社","spotId":"sp_0123456789ab"}"#.utf8))
        var fields = EditPhotoChanges.Fields(opening: photo)
        fields.location = "東京タワー"
        XCTAssertTrue(EditPhotoChanges.patch(photo: photo, openedAudience: .everyone, fields: fields, spots: index).clearSpotId)
    }

    // MARK: - 画面のつなぎ（画面の部品は Linux で動かせないので、ソースで縛る）

    func testPhotoDetailIsWiredToTheSpotAndTheTripSection() throws {
        let view = try AppSources.text("Sources/JourneyPhoto/Features/PhotoDetail/PhotoDetailView.swift")
        // 1. 既存の索引の口で引き、撮影スポットの無い写真は読みに行かない（`spotId`、無ければ自動の結び・#425）
        XCTAssertTrue(view.contains(".task(id: linkedSpotId ?? \"\") { await loadTripSpot() }"))
        XCTAssertTrue(view.contains("await environment.spots.fetchIndexRows()"))
        // 読んだ spotId を覚え、今の写真の spotId と同じときだけ使う（値の決まりは下の `testStage…`）
        XCTAssertTrue(view.contains("PhotoTrip.stage(photoSpotId: linkedSpotId, loaded: tripLoaded)"))
        // 読めなかった・分からない回を覚えないことは、動きで確かめる（`SpotWeakSignalTests.testPhotoSpotIsNotRememberedWhenUnknown`）
        XCTAssertTrue(view.contains("await PhotoTrip.load(spotId: id, from: environment.spots), stillHere() else { return }"))
        XCTAssertTrue(view.contains("tripLoaded = loaded.withPhotos(photos)"))
        XCTAssertTrue(view.contains("nameShown: Bool) -> some View {\n        NavigationLink {\n            // 写真は"),
                      "観光スポットの行が OfficialSpotView へ行かない")
        XCTAssertTrue(view.contains("OfficialSpotView(spot: spot, spots: loaded.index, photos: hidden.visible(loaded.photos ?? []),"),
                      "撮影地に1枚しか無い写真でスポットの頁に写真を渡していない")
        XCTAssertTrue(view.contains(".accessibilityIdentifier(\"photo.spotGuide\")"))
        // 2026-12-23（札 #1055）: 写真の上には重ねず、題のすぐ下に撮影地 → 観光スポットの順
        let hero = try XCTUnwrap(view.components(separatedBy: "private func imageButton(_ hero: HeroLineup) -> some View {").dropFirst().first?
            .components(separatedBy: "\n    }\n").first)
        for name in ["placeRow", "spotGuideRow", "pageDots", "LinearGradient"] {
            XCTAssertFalse(hero.contains(name), "写真の上に \(name) が重なっている")
        }
        let heading = try XCTUnwrap(view.components(separatedBy: "private func heading(_ hero: HeroLineup) -> some View {").dropFirst().first?
            .components(separatedBy: "\n    }\n").first)
        XCTAssertTrue(heading.contains("placeRows"), "題の下に撮影地の行が無い")
        XCTAssertTrue(view.contains("placeRow.viewTypeBoundary()\n            spotGuideRow.viewTypeBoundary()"))
        // 3・4. 作者の行などの後に「行き先」の段。いいね・コメント・保存・共有の段は写真のすぐ下
        // （2026-12-11 owner 決定・札 #875。11-18 の取りやめを改めた・`PhotoDetailOwnerAndCommentsTests`）
        XCTAssertTrue(view.contains("storySourceRow\n            }\n            tripSection"))
        let details = try XCTUnwrap(view.components(separatedBy: "private func details(_ proxy: ScrollViewProxy, hero: HeroLineup) -> some View {").dropFirst().first)
        let bar = try XCTUnwrap(details.range(of: "socialBar(proxy, hero: hero)"))
        let title = try XCTUnwrap(details.range(of: "heading(hero)"))
        let preview = try XCTUnwrap(details.range(of: "paragraphs\n                commentPreview(proxy)\n                authorRow"),
                                    "新しいコメント2件が説明のすぐ下に無い")
        XCTAssertTrue(bar.lowerBound < title.lowerBound && title.lowerBound < preview.lowerBound,
                      "いいねの段が写真のすぐ下（題の上）に無い")
        XCTAssertTrue(view.contains("PhotoTrip.sectionDestination(photo: shown, stage: tripStage)"))
        XCTAssertTrue(view.contains(".id(shown.id)"), "写真を送っても前の写真で選んだ月が残る")
        // 2026-12-16: 「いつ」はスポットが替わったときだけ求めて控える（描くたびに日の出と日の入りを計算しない）
        XCTAssertTrue(view.contains("guard let spot = tripSpot else { whenLine = nil; return }"),
                      "「いつ」は台帳のスポットのときだけ")
        XCTAssertTrue(view.contains(".task(id: tripSpot?.spotId)"))

        let section = try AppSources.text("Sources/JourneyPhoto/Features/PhotoDetail/PhotoTripSection.swift")
        XCTAssertTrue(section.contains("if PhotoTrip.offersDirections(destination) {"))
        XCTAssertTrue(section.contains("route = destination.spot.flatMap { SpotRouteRequest(spot: $0) }"), "「経路」が観光スポットの頁と同じ画面を開かない")
        XCTAssertTrue(section.contains("Parts.actionLabel("), "押せる札が観光スポットの頁の部品でない")
        // 札の高さ（押せるものは 44pt 以上）は `DesignAudit1113Tests` が見る
    }

    func testUploadPlaceFieldWiresThePickedSpot() throws {
        let field = try AppSources.text("Sources/JourneyPhoto/Features/Upload/PlaceSearchField.swift")
        let pick = try XCTUnwrap(field.range(of: "pickedSpot?.wrappedValue = UploadSpotTarget(spot)"))
        let set = try XCTUnwrap(field.range(of: "location = spot.name"))
        XCTAssertLessThan(pick.lowerBound, set.lowerBound, "紐付けを location より後に入れると、書き換えと読まれて外れる")
        XCTAssertTrue(field.contains("!UploadSpotTarget.keepsPicked(pickedSpot.wrappedValue, typed: value)"))
        let upload = try AppSources.text("Sources/JourneyPhoto/Features/Upload/UploadView.swift")
        XCTAssertTrue(upload.contains("pickedSpot: photo.pickedSpot, pickedNearby: photo.pickedNearby, boxed: true,"))
        let model = try AppSources.text("Sources/JourneyPhoto/Features/Upload/UploadViewModel.swift")
        XCTAssertTrue(model.contains("draft.spotId = UploadSpotTarget.spotIdToSend(screen: spot, for: item)"))
        // 写真の編集は撮影スポットの候補を出さない（座標の食い違い・`PlaceSearchField.offersSpots` の注記）
        let edit = try AppSources.text("Sources/JourneyPhoto/Features/Profile/EditPhotoView.swift")
        XCTAssertTrue(edit.contains("PlaceSearchField(location: $location, coords: $pickedCoords, boxed: true)"))
        XCTAssertFalse(edit.contains("offersSpots: true"))
    }

    func testComposeGuideFromASpotCanPost() throws {
        let spot = try AppSources.text("Sources/JourneyPhoto/Features/Spots/OfficialSpotView.swift")
        XCTAssertTrue(spot.contains("onPost: { capture in pendingCapture = capture },"))
        XCTAssertTrue(spot.contains("onDismiss: { if SpotComposePost.opensUpload(pendingCapture) { showUpload = true } })"))
        // 2026-11-23（札 #710 の案7）: 開いたときに0枚と読めていたかを添える
        XCTAssertTrue(spot.contains("UploadView(spot: UploadSpotTarget(spot).announcing(firstAtOpen),"))
        XCTAssertTrue(spot.contains("onPosted: { count in"))
        XCTAssertTrue(spot.contains("}, initialCapture: pendingCapture,"), "撮った1枚がスポットの投稿に入らない")
        let guide = try AppSources.text("Sources/JourneyPhoto/Features/Spots/ComposeGuideView.swift")
        // 2026-10-14: v2 で下の並びを3つ割りにした（`StoryV2DesignTests.testComposeGuideControls`）。
        // 作例ありの回は、左の枠にサムネと「投稿」がこの順に並ぶ
        let branch = try XCTUnwrap(guide.range(of: "} else if onPost != nil {\n                        // 撮影スポットの作例から開いたとき"),
                                   "作例ありの撮る画面に「投稿」が無い")
        let rest = guide[branch.upperBound...]
        let thumb = try XCTUnwrap(rest.range(of: "thumbButton.viewTypeBoundary()\n"))
        let post = try XCTUnwrap(rest.range(of: "postButton.viewTypeBoundary()\n"))
        let elseBranch = try XCTUnwrap(rest.range(of: "} else {"))
        XCTAssertTrue(thumb.lowerBound < post.lowerBound && post.lowerBound < elseBranch.lowerBound,
                      "作例ありの回にサムネと「投稿」が並んでいない")
    }
}
