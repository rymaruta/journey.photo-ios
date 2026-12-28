import XCTest
@testable import JourneyPhoto

/// 撮影スポット詳細（モック5）の決まりごと。
///
/// 🔴 **この画面は実機の絵で確かめられない**（台帳が0件で、出す地点が
/// 1つも無い）。せめて中身の決まりはここで動かして確かめる。
final class SpotScreenTests: XCTestCase {

    // MARK: - 頁の頭（写真・待つ・地図）

    private func heroSpot(_ extra: String) throws -> OfficialSpot {
        let row = #"{"spotId":"s1","slug":"s1","name":"阿寒湖","stage":"published","coords":{"lat":43.45,"lng":144.1}"# + extra + "}"
        return try JSONDecoder().decode(OfficialSpot.self, from: Data(row.utf8))
    }

    /// 写真のある場所を索引だけの行で開いた間、地図を作らずに待つ（札 #776。前は地図を作ってから写真に替えていた）
    func testHeroWaitsForThePhotoInsteadOfBuildingAMap() throws {
        var spot = try heroSpot(#","hasImage":true"#)
        spot.isIndexOnly = true
        XCTAssertEqual(SpotScreen.hero(spot, detailGaveUp: false), .waiting)
        // 取れなければ待ち続けない
        XCTAssertEqual(SpotScreen.hero(spot, detailGaveUp: true), .map)
    }

    /// 写真の無い場所は、待たずに地図
    func testHeroIsAMapWhenThereIsNoPhoto() throws {
        var spot = try heroSpot("")
        spot.isIndexOnly = true
        XCTAssertEqual(SpotScreen.hero(spot, detailGaveUp: false), .map)
        // 詳細は届いたが、写真が使えなかった行
        var broken = try heroSpot(#","hasImage":true"#)
        broken.isIndexOnly = false
        XCTAssertEqual(SpotScreen.hero(broken, detailGaveUp: false), .map)
    }

    // MARK: - 代表画像のページャ（モック5-2）

    /// 「1/10」は**数えた数**
    func testPagerCountsWhatIsThere() {
        XCTAssertEqual(SpotScreen.pagerLabel(page: 0, count: 10), "1 / 10")
        XCTAssertEqual(SpotScreen.pagerLabel(page: 2, count: 10), "3 / 10")
    }

    /// **並びの外を指さない。** 絞り込みで写真が減った回に「5/3」と出さない
    func testPagerNeverPointsOutsideTheList() {
        XCTAssertEqual(SpotScreen.pagerLabel(page: 4, count: 3), "3 / 3")
        XCTAssertEqual(SpotScreen.pagerLabel(page: -2, count: 3), "1 / 3")
    }

    /// 1枚も無ければ札を出さない（「0/0」と書かない）
    func testPagerIsHiddenWhenThereIsNothing() {
        XCTAssertNil(SpotScreen.pagerLabel(page: 0, count: 0))
    }

    // MARK: - シェア（モック5-6）

    /// ページを渡さない回（下書き・公開の写真が無い撮影地）は journey-photo.com を
    /// 入れない——開けないリンクを配らない
    func testShareTextHasNoSiteLink() {
        let url = SpotScreen.mapURL(name: "イアの夕景", coords: Photo.Coords(lat: 36.46, lng: 25.37))
        let text = SpotScreen.shareText(name: "イアの夕景", region: "ギリシャ サントリーニ島", mapURL: url)
        XCTAssertFalse(text.contains("journey-photo.com"), "開けないリンクを配っている")
        XCTAssertTrue(text.contains("イアの夕景"))
        XCTAssertTrue(text.contains("ギリシャ サントリーニ島"))
        XCTAssertTrue(text.contains("maps.apple.com"))
    }

    /// **無い行に空行を作らない**（地域も地図も無い地点）
    func testShareTextSkipsWhatIsMissing() {
        XCTAssertEqual(SpotScreen.shareText(name: "名前だけ", region: nil, mapURL: nil), "名前だけ")
        XCTAssertEqual(SpotScreen.shareText(name: "名前だけ", region: "  ", mapURL: nil), "名前だけ")
        XCTAssertFalse(SpotScreen.shareText(name: "名前だけ", region: nil, mapURL: nil).contains("\n"))
    }

    // MARK: - 地図で見る（モック5-6）

    /// **座標があるときだけ。** 無い地点に「地図で見る」を出さない
    func testMapLinkNeedsCoordinates() {
        XCTAssertNil(SpotScreen.mapURL(name: "座標なし", coords: nil))
        XCTAssertNotNil(SpotScreen.mapURL(name: "あり", coords: Photo.Coords(lat: 35.0, lng: 135.0)))
    }

    /// 名前は**そのまま渡さない**（空白や記号が入るので URL の形にする）
    func testMapLinkEscapesTheName() throws {
        let url = try XCTUnwrap(SpotScreen.mapURL(name: "高屋神社 天空の鳥居",
                                                  coords: Photo.Coords(lat: 34.1, lng: 133.6)))
        XCTAssertFalse(url.absoluteString.contains(" "), "URL に生の空白が入っている")
        XCTAssertTrue(url.absoluteString.contains("ll=34.1,133.6"))
    }

    // MARK: - 撮影スポット（台帳の索引・モック13）の頭

    /// 🔴 **下書きを「公式」「PHOTO SPOT」と名乗らない。** 索引の全件が
    /// 運営未確認の下書き（2026-09-25）なので、小見出しからそう言う
    func testEyebrowSaysDraftForUnreviewedSpots() {
        XCTAssertEqual(SpotScreen.eyebrow(review: true), L("下書き\u{2002}未確認", "DRAFT · UNREVIEWED"))
        XCTAssertNotEqual(SpotScreen.eyebrow(review: true), SpotScreen.eyebrow(review: false))
        XCTAssertFalse(SpotScreen.eyebrow(review: true).lowercased().contains("photo spot"))
        XCTAssertFalse(SpotScreen.eyebrow(review: true).contains("公式"))
    }

    /// 注意文は下書きのときだけ。**日付は文に組み込んで返す**（生の値を `Text` に渡さない）
    func testReviewNoticeCarriesTheDraftedDay() throws {
        XCTAssertNil(SpotScreen.reviewNotice(review: false, draftedAt: "2026-09-24"))
        let notice = try XCTUnwrap(SpotScreen.reviewNotice(review: true, draftedAt: "2026-09-24"))
        XCTAssertEqual(notice, L("運営の下書きです。まだ確認していません（下書き作成 2026-09-24）",
                                 "Unreviewed draft by our team (drafted 2026-09-24)"))
    }

    /// 時刻まで入った値が来ても、出すのは日付まで。読めない値・無い値なら日付の括弧ごと出さない
    func testReviewNoticeNeverLeaksRawTimestamps() throws {
        let withTime = try XCTUnwrap(SpotScreen.reviewNotice(review: true, draftedAt: "2026-09-24T00:00:00.000Z"))
        XCTAssertTrue(withTime.contains("2026-09-24"))
        XCTAssertFalse(withTime.contains("T00:00"), "生の日時が漏れている")
        let none = try XCTUnwrap(SpotScreen.reviewNotice(review: true, draftedAt: nil))
        XCTAssertEqual(none, L("運営の下書きです。まだ確認していません", "Unreviewed draft by our team"))
        XCTAssertEqual(SpotScreen.reviewNotice(review: true, draftedAt: "not-a-date"), none)
    }

    /// 「[都道府県] · [市区町村] · N枚の写真」。地域が無ければ枚数だけ
    func testSubtitleJoinsRegionAndCount() {
        XCTAssertEqual(SpotScreen.subtitle(region: "香川県 · 観音寺市", photoCount: 3),
                       L("香川県 · 観音寺市\u{2002}3枚の写真", "香川県 · 観音寺市 · 3 photos"))
        // 0 枚は数を出さず、最初の1枚への誘い（2026-10-21）
        XCTAssertEqual(SpotScreen.subtitle(region: nil, photoCount: 0), SpotScreen.firstPhotoInvite)
        XCTAssertEqual(SpotScreen.subtitle(region: "香川県", photoCount: 0), "香川県\u{2002}\(SpotScreen.firstPhotoInvite)")
        XCTAssertEqual(SpotScreen.subtitle(region: "  ", photoCount: 1), L("1枚の写真", "1 photo"))
        // 写真の一覧を持たない画面から開いたときは枚数を言わない（0 と言うと事実と違う）
        XCTAssertEqual(SpotScreen.subtitle(region: "香川県 · 観音寺市", photoCount: nil), "香川県 · 観音寺市")
        XCTAssertEqual(SpotScreen.subtitle(region: nil, photoCount: nil), "")
    }

    /// 台帳のスポットのシェア文にも journey-photo.com は入れない（本番 main に /spots は無い）
    func testOfficialShareTextHasNoSiteLink() {
        let url = SpotScreen.mapURL(name: "高屋神社", coords: Photo.Coords(lat: 34.14, lng: 133.68))
        let text = SpotScreen.shareText(name: "高屋神社", region: "香川県 · 観音寺市", mapURL: url)
        XCTAssertFalse(text.contains("journey-photo.com"))
        XCTAssertFalse(text.contains("/spots/"))
        XCTAssertTrue(text.contains("maps.apple.com"))
    }

    // MARK: - 公開スポットのページ（B15）

    /// 公開スポットは Web と同じ `/spots/<スラッグ>` を配る
    func testPublishedSpotShareCarriesSitePage() throws {
        let base = try XCTUnwrap(URL(string: "https://journey-photo.com"))
        let page = SpotScreen.pageURL(slug: "takaya-shrine", isDraft: false, siteBase: base)
        XCTAssertEqual(page?.absoluteString, "https://journey-photo.com/spots/takaya-shrine")
        let text = SpotScreen.shareText(name: "高屋神社", region: "香川県", mapURL: nil, pageURL: page)
        XCTAssertTrue(text.contains("https://journey-photo.com/spots/takaya-shrine"))
    }

    /// 下書き・スラッグ無しはページが建たないので配らない
    func testDraftOrBlankSlugHasNoSitePage() throws {
        let base = try XCTUnwrap(URL(string: "https://journey-photo.com"))
        XCTAssertNil(SpotScreen.pageURL(slug: "takaya-shrine", isDraft: true, siteBase: base))
        XCTAssertNil(SpotScreen.pageURL(slug: "  ", isDraft: false, siteBase: base))
    }

    // MARK: - 写真から作った撮影地のサイトのページ（2026-10-07）

    private func photo(_ fields: [String: Any]) throws -> Photo {
        var row = fields
        row["src"] = "https://x/\(fields["id"] ?? "").jpg"
        return try JSONDecoder.api.decode(Photo.self, from: JSONSerialization.data(withJSONObject: row))
    }

    /// 公開の写真が1枚でもあれば `/location/<スラッグ>` を配る（日本語は URL の中で符号化される）
    func testDerivedPlaceWithAPublicPhotoCarriesItsLocationPage() throws {
        let base = try XCTUnwrap(URL(string: "https://journey-photo.com"))
        let photos = [try photo(["id": "p1", "location": "山中湖"])]
        let page = try XCTUnwrap(SpotScreen.locationPageURL(slug: LocationSlug.make("山中湖"), photos: photos, siteBase: base))
        XCTAssertEqual(page.absoluteString, "https://journey-photo.com/location/%E5%B1%B1%E4%B8%AD%E6%B9%96")
        let text = SpotScreen.shareText(name: "山中湖", region: nil, mapURL: nil, pageURL: page)
        XCTAssertTrue(text.contains("https://journey-photo.com/location/"), "共有にサイトのページが入っていない")
    }

    /// 🔴 **下書き・公開範囲を絞った写真だけの撮影地には付けない**——Web にページが建たず、
    /// 開けないリンクを配ることになる
    func testDerivedPlaceWithoutPublicPhotosHasNoLocationPage() throws {
        let base = try XCTUnwrap(URL(string: "https://journey-photo.com"))
        let draft = try photo(["id": "d1", "location": "秘密の滝", "published": false])
        let followers = try photo(["id": "f1", "location": "秘密の滝", "audience": "followers"])
        let close = try photo(["id": "c1", "location": "秘密の滝", "audience": "closeFriends"])
        XCTAssertNil(SpotScreen.locationPageURL(slug: "秘密の滝", photos: [draft, followers, close], siteBase: base),
                     "公開の写真が無い撮影地にリンクを付けた（Web は 404）")
        XCTAssertNil(SpotScreen.locationPageURL(slug: "秘密の滝", photos: [], siteBase: base))
        XCTAssertNil(SpotScreen.locationPageURL(slug: "  ", photos: [try photo(["id": "p1"])], siteBase: base))
        // 1枚でも公開があれば付ける（下書きが混ざっていても）
        let open = try photo(["id": "o1", "location": "秘密の滝", "published": true])
        XCTAssertNotNil(SpotScreen.locationPageURL(slug: "秘密の滝", photos: [draft, open], siteBase: base))
    }

    /// 写真から作った撮影地の画面が、共有にサイトのページを渡していること（画面は模型で描けないので書いてあることを見る）
    func testSpotDetailShareUsesTheLocationPage() throws {
        let path = AppSources.repoRoot.appendingPathComponent("Sources/JourneyPhoto/Features/Spots/SpotDetailView.swift").path
        let source = try String(contentsOfFile: path, encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "private var shareText: String"))
        let body = String(source[start.lowerBound...].prefix(400))
        XCTAssertTrue(body.contains("SpotScreen.locationPageURL("), "撮影地の共有にサイトのページを渡していない")
    }

    // MARK: - 写真の一覧が取れなかった回（「この場所の写真（0）」を言わない）

    /// 取れなかったうえに手元も空なら、0件とは言えない
    func testPhotosUnknownWhenLoadFailedAndEmpty() {
        XCTAssertFalse(SpotScreen.photosKnown(loadFailed: true, photos: []))
    }

    /// 取れて空なら本当に0件。取り直しに失敗しても前の一覧があればそれで数える
    func testPhotosKnownWhenLoadedOrStillHeld() throws {
        XCTAssertTrue(SpotScreen.photosKnown(loadFailed: false, photos: []))
        let held = try JSONDecoder.api.decode(Photo.self, from: Data(
            "{\"id\":\"a\",\"src\":\"/uploads/a.jpg\"}".utf8))
        XCTAssertTrue(SpotScreen.photosKnown(loadFailed: true, photos: [held]))
    }
}
