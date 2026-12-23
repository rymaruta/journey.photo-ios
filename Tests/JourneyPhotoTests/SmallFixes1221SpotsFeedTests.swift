import XCTest
@testable import JourneyPhoto

/// 2026-12-21「細かい直し」: 観光スポットの頁、発見フィード、探すの候補、写真の読み直し、ホームの読み上げ
final class SmallFixes1221SpotsFeedTests: XCTestCase {

    // MARK: - 観光スポットの頁

    /// 構図のヒントの行頭は、見どころと同じ「—」（中黒で区切らない）
    func testCompositionTipMarkIsDash() {
        XCTAssertEqual(OfficialSpotView.bulletMark, "—")
        XCTAssertFalse(OfficialSpotView.bulletMark.contains("・"))
    }

    /// 本文を読む間の骨組みは、本文の節1つ分の高さを取る（後から入って下が大きく跳ねない）
    func testBodySkeletonReservesASectionHeight() {
        XCTAssertGreaterThanOrEqual(OfficialSpotView.bodySkeletonHeight, 160)
    }

    // MARK: - 発見フィードの行き先（写真と台帳が届いたときに1回だけ作る）

    private func photo(_ id: String, location: String? = nil, spotId: String? = nil) throws -> Photo {
        var fields: [String: Any] = ["id": id]
        if let location { fields["location"] = location }
        if let spotId { fields["spotId"] = spotId }
        return try SpotAutoLinkTests.photo(fields)
    }

    func testPlacesFindSpotsAndOpenablePlacesOnce() throws {
        let spots = [try AskSamples.spot("yashima", name: "屋島", prefecture: "香川県", city: "高松市", lat: 34.36, lng: 134.10)]
        let withSpot = try photo("p1", location: "屋島", spotId: "sp_yashima")
        let byLink = try photo("p2", location: "高松")
        let twiceA = try photo("p3", location: "小豆島")
        let twiceB = try photo("p4", location: "小豆島")
        let once = try photo("p5", location: "直島")
        let noPlace = try photo("p6")
        let all = [withSpot, byLink, twiceA, twiceB, once, noPlace]
        let links = SpotPhotoLinks(links: ["p2": "sp_yashima"])
        let places = DiscoverFeedPlaces.make(feed: all, photos: all, spots: spots, links: links)

        XCTAssertEqual(places.spots["p1"]?.slug, "yashima", "写真の spotId で引けない")
        XCTAssertEqual(places.spots["p2"]?.slug, "yashima", "自動の結びで引けない")
        XCTAssertNil(places.spots["p3"])
        // 撮影地の頁が建つのは2枚以上
        XCTAssertEqual(places.openableLabels["p3"], "小豆島")
        XCTAssertEqual(places.openableLabels["p4"], "小豆島")
        XCTAssertNil(places.openableLabels["p5"], "1枚の撮影地に頁は建たない")
        XCTAssertTrue(places.hasPlace("p1"))
        XCTAssertTrue(places.hasPlace("p3"))
        XCTAssertFalse(places.hasPlace("p5"))
        XCTAssertFalse(places.hasPlace("p6"))
    }

    /// 台帳がまだ届いていない間は、観光スポットは無い（撮影地だけで決める）
    func testPlacesWithoutTheLedger() throws {
        let a = try photo("p1", location: "小豆島", spotId: "sp_yashima")
        let b = try photo("p2", location: "小豆島")
        let places = DiscoverFeedPlaces.make(feed: [a, b], photos: [a, b], spots: nil, links: nil)
        XCTAssertTrue(places.spots.isEmpty)
        XCTAssertEqual(places.openableLabels["p1"], "小豆島")
    }

    /// 名前の前後の空白は落として数える（前の `hasPlace` と同じ）
    func testPlacesTrimLabels() throws {
        let a = try photo("p1", location: " 小豆島 ")
        let b = try photo("p2", location: "小豆島")
        let c = try photo("p3", location: "小豆島")
        let places = DiscoverFeedPlaces.make(feed: [a], photos: [a, b, c], spots: [], links: nil)
        XCTAssertEqual(places.openableLabels["p1"], "小豆島")
    }

    /// 撮った人の名前のボタンは、並びの上の高さ 32 のまま、押せる高さを 44 に広げる
    func testBylineTapSlackReachesTheMinimumTarget() {
        XCTAssertEqual(32 + DiscoverFeedView.bylineTapSlack * 2, WebTheme.minTapTarget)
    }

    // MARK: - 探すの候補

    func testSuggestionIndexStates() {
        typealias V = SearchSuggestionsView
        XCTAssertEqual(V.spotIndexState(hasIndex: true, hasSpots: true, load: .failed), .ready,
                       "前に読めた材料があれば候補を作る")
        XCTAssertEqual(V.spotIndexState(hasIndex: false, hasSpots: true, load: .ready), .building)
        XCTAssertEqual(V.spotIndexState(hasIndex: false, hasSpots: false, load: .loading), .building)
        XCTAssertEqual(V.spotIndexState(hasIndex: false, hasSpots: false, load: .failed), .failed,
                       "読めなかった回に骨組みを出し続けない")
        XCTAssertEqual(V.spotIndexState(hasIndex: false, hasSpots: false, load: .ready), .empty)
    }

    // MARK: - 写真の読み直し（ホームと発見フィード）

    func testManualRetryIsOfferedOnlyWhereAllowed() {
        typealias D = DownsampledRemoteImage
        XCTAssertTrue(D.offersManualRetry(allowed: true, manualDone: 0, settlesAtOnce: false))
        XCTAssertFalse(D.offersManualRetry(allowed: false, manualDone: 0, settlesAtOnce: false), "既定は出さない")
        XCTAssertFalse(D.offersManualRetry(allowed: true, manualDone: 0, settlesAtOnce: true),
                       "URL が無い・無いと分かっている写真に読み直しを出さない")
        XCTAssertFalse(D.offersManualRetry(allowed: true, manualDone: RemoteImageRetry.manualLimit, settlesAtOnce: false),
                       "押せる回数を使い切ったら記号だけ")
    }

    // MARK: - ホームの読み上げの「保存」「送る」

    func testLiftActionsAskToSignInWhenSignedOut() {
        let save = HomeFeedTile.liftSignInRequest(.save, photoId: "p1", userId: nil, isResolving: false)
        XCTAssertEqual(save?.reason, SignInPrompt.save)
        XCTAssertEqual(save?.signUpReason, SignInPrompt.saveSignUp)
        XCTAssertEqual(save?.followUp, .save(photoId: "p1"), "ログインのあと、押した保存が消える")
        let send = HomeFeedTile.liftSignInRequest(nil, photoId: "p1", userId: nil, isResolving: false)
        XCTAssertNotNil(send)
        XCTAssertFalse(send?.reason.isEmpty ?? true)
        XCTAssertNil(HomeFeedTile.liftSignInRequest(.save, photoId: "p1", userId: "u1", isResolving: false), "ログイン済みに案内を出さない")
        XCTAssertNil(HomeFeedTile.liftSignInRequest(nil, photoId: "p1", userId: nil, isResolving: true), "確かめている最中は出さない")
    }
}
