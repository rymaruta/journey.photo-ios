import XCTest
@testable import JourneyPhoto

/// 人のページの「旅の記録」（2026-10-16 owner「他人のプロフィールでも旅の記録を」）。
///
/// 🔴 人のページは**その人の公開写真だけ**から作る（`ProfileTravelRecord.othersPhotos`）。
/// 人のページの写真は公開一覧から選り分けたもので、フォロワーには限定の写真も混ざる
/// （`RestrictedFeed.merge`）。それを数に入れない・ブロックなら出さない・空なら節ごと出さない・
/// マイページは今までどおり自分の写真すべてから作る、を見張る
final class ProfileTravelRecordTests: XCTestCase {

    private func photo(_ id: String, date: String?, lat: Double? = nil, lng: Double? = nil,
                       location: String? = nil, published: Bool? = nil,
                       audience: String? = nil) throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x/\(id).jpg\"", "\"userId\":\"u1\""]
        if let date { fields.append("\"date\":\"\(date)\"") }
        if let lat, let lng { fields.append("\"coords\":{\"lat\":\(lat),\"lng\":\(lng)}") }
        if let location { fields.append("\"location\":\"\(location)\"") }
        if let published { fields.append("\"published\":\(published)") }
        if let audience { fields.append("\"audience\":\"\(audience)\"") }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    /// 公開の2枚（東京→大阪・日本）と、限定・下書きの写真（パリ・台北）
    private func mixed() throws -> [Photo] {
        [
            try photo("tokyo", date: "2026-05-01", lat: 35.68, lng: 139.76, location: "日本 東京"),
            try photo("osaka", date: "2026-05-02", lat: 34.69, lng: 135.50, location: "日本 大阪",
                      audience: "everyone"),
            try photo("paris", date: "2026-05-03", lat: 48.86, lng: 2.35, location: "フランス パリ",
                      audience: "followers"),
            try photo("close", date: "2026-05-03", lat: 25.03, lng: 121.56, location: "台湾 台北",
                      audience: "closeFriends"),
            try photo("draft", date: "2026-05-02", lat: 21.31, lng: -157.86, location: "アメリカ ホノルル",
                      published: false),
        ]
    }

    // MARK: - 公開写真だけ

    /// 🔴 限定公開（フォロワー・親しい友達・知らない値）と下書きは、人のページの記録に入らない
    func testOthersUsesOnlyPublicPhotos() throws {
        var photos = try mixed()
        photos.append(try photo("future", date: "2026-05-04", lat: 1, lng: 1, audience: "someNewAudience"))
        XCTAssertEqual(ProfileTravelRecord.othersPhotos(photos, blocked: false).map(\.id), ["tokyo", "osaka"])
    }

    /// 🔴 距離・国・線・年は公開の2枚だけで数える（限定の写真のパリ・台北が数に入らない）
    func testOthersSummaryIgnoresRestrictedPhotos() throws {
        let photos = try mixed()
        let summary = ProfileTravelRecord.othersSummary(photos, blocked: false)
        let publicOnly = try [mixed()[0], mixed()[1]]
        XCTAssertEqual(summary, ProfileTravelRecord.Summary(photos: publicOnly))
        XCTAssertEqual(summary.countries, ["日本"])
        XCTAssertFalse(summary.countries.contains("フランス"), "フォロワー限定の写真の国が入った")
        XCTAssertFalse(summary.countries.contains("台湾"), "親しい友達の写真の国が入った")
        XCTAssertEqual(summary.kilometers,
                       TravelDistance.kilometers(from: Photo.Coords(lat: 35.68, lng: 139.76),
                                                 to: Photo.Coords(lat: 34.69, lng: 135.50)),
                       accuracy: 1e-9)
        XCTAssertEqual(summary.coordinates.count, 2)
        XCTAssertFalse(summary.isEmpty)
    }

    /// 🔴 旅の一冊も公開写真だけで束ねる（限定・下書きの写真が一冊のページ・枚数に入らない）
    func testOthersTripsUseOnlyPublicPhotos() throws {
        let trips = ProfileTravelRecord.othersShelf(try mixed(), blocked: false, timeZone: TimeZone(identifier: "Asia/Tokyo")!).trips
        XCTAssertEqual(trips.count, 1)
        XCTAssertEqual(Set(trips[0].photos.map(\.id)), ["tokyo", "osaka"])
        XCTAssertFalse(trips[0].isPrivate)
    }

    // MARK: - ブロック

    /// 🔴 ブロックの関係なら、写真が手元に残っていても何も作らない
    func testBlockedShowsNothing() throws {
        let photos = try mixed()
        XCTAssertTrue(ProfileTravelRecord.othersPhotos(photos, blocked: true).isEmpty)
        XCTAssertTrue(ProfileTravelRecord.othersSummary(photos, blocked: true).isEmpty)
        XCTAssertTrue(ProfileTravelRecord.othersShelf(photos, blocked: true).trips.isEmpty)
    }

    // MARK: - 空の形

    /// 記録が無い人（写真0・撮影地も国名も無い・1枚だけ）は節ごと出さない
    func testEmptyPersonHasNoRecord() throws {
        XCTAssertTrue(ProfileTravelRecord.othersSummary([], blocked: false).isEmpty)
        XCTAssertTrue(ProfileTravelRecord.othersShelf([], blocked: false).trips.isEmpty)
        let plain = [try photo("a", date: "2026-05-01"), try photo("b", date: nil)]
        XCTAssertTrue(ProfileTravelRecord.othersSummary(plain, blocked: false).isEmpty)
        let one = [try photo("a", date: "2026-05-01", lat: 35.68, lng: 139.76)]
        XCTAssertTrue(ProfileTravelRecord.othersSummary(one, blocked: false).isEmpty, "1点では距離も線も出ない")
        XCTAssertTrue(ProfileTravelRecord.othersShelf(one, blocked: false).trips.isEmpty, "1枚は旅ではない")
        // 限定の写真しか無い人も「記録が無い人」の形
        let restrictedOnly = try mixed().filter { $0.audience == "followers" || $0.audience == "closeFriends" }
        XCTAssertTrue(ProfileTravelRecord.othersSummary(restrictedOnly, blocked: false).isEmpty)
    }

    /// 国名だけある人は国だけ出す（0 の距離は出さない・空ではない）
    func testCountriesWithoutDistanceIsNotEmpty() throws {
        let summary = ProfileTravelRecord.othersSummary([try photo("a", date: "2026-05-01", location: "台湾 台北")],
                                                        blocked: false)
        XCTAssertEqual(summary.countries, ["台湾"])
        XCTAssertEqual(summary.kilometers, 0)
        XCTAssertFalse(summary.isEmpty)
    }

    // MARK: - マイページは変わらない

    /// 🔴 マイページは**自分の写真すべて**（下書き・限定を含む）から、今までと同じ計算で作る
    func testMyPageSummaryIsUnchanged() throws {
        let photos = try mixed()
        let summary = ProfileTravelRecord.Summary(photos: photos)
        XCTAssertEqual(summary.kilometers, TravelDistance.total(of: photos))
        XCTAssertEqual(summary.countries, TravelRoute.countriesInOrder(photos))
        XCTAssertEqual(summary.coordinates, TravelRoute.coordinates(of: photos))
        XCTAssertEqual(summary.firstYear, TravelRoute.firstYear(of: photos))
        XCTAssertEqual(summary.countries.count, 4, "自分のページでは限定・下書きの写真の国も数える（今までどおり）")
    }

    /// 説明の文（2026-12-10 に縮めた）。距離は**実際の道のりではない**ことを必ず言う。人のページの文とは分ける
    func testMyPageNotesAreUnchanged() {
        XCTAssertEqual(ProfileTravelRecord.countriesNote(isMine: true),
                       L("撮影地に国や地域の名前がある写真だけを数えています。",
                         "Counts only photos whose location names a country or region."))
        XCTAssertEqual(ProfileTravelRecord.distanceNote(isMine: true),
                       L("撮影地の分かる写真を、古い順に直線で結んだ合計です。実際の道のりではありません。",
                         "The straight-line total between photos that have coordinates, oldest first. Not the route you actually travelled."))
        for isMine in [true, false] {
            XCTAssertTrue(ProfileTravelRecord.distanceNote(isMine: isMine).contains(L("実際の道のりではありません", "Not the route")),
                          "旅した距離が実際の道のりではないことを言っていない")
            XCTAssertFalse(ProfileTravelRecord.distanceNote(isMine: isMine).contains("（"), "かっこの細かい点が残っている")
        }
        XCTAssertNotEqual(ProfileTravelRecord.countriesNote(isMine: false), ProfileTravelRecord.countriesNote(isMine: true))
        XCTAssertTrue(ProfileTravelRecord.countriesNote(isMine: false).contains(L("公開", "public")))
        XCTAssertTrue(ProfileTravelRecord.distanceNote(isMine: false).contains(L("公開", "public")))
    }

    // MARK: - 確かめ役の指摘（2026-10-16）

    private func publicTrip() throws -> TripBook.Trip {
        let trips = ProfileTravelRecord.othersShelf(try mixed(), blocked: false, timeZone: TimeZone(identifier: "Asia/Tokyo")!).trips
        return try XCTUnwrap(trips.first)
    }

    /// 🔴 人の一冊では「この一冊を送る」を出さない（自分の公開の一冊は今までどおり出す）
    func testOthersTripIsNotShareable() throws {
        let trip = try publicTrip()
        XCTAssertTrue(TripBook.canShare(trip), "前提: 公開写真だけの一冊")
        XCTAssertTrue(TripBook.canShare(trip, isMine: true))
        XCTAssertFalse(TripBook.canShare(trip, isMine: false), "他人の写真を名前なしで配れる")
    }

    /// 🔴 旅が無いときの1行（2026-11-23 owner 決定・札 #714）。人の棚は本人の操作（「載せる」）を言わない。
    /// この1行は空の棚だけ。本のある棚は短い注記（`footnote`・2026-12-10）を下に出す
    func testShelfExplanationIsOnlyForTheEmptyShelf() throws {
        XCTAssertEqual(TripShelfList.explanation(isMine: true), L("同じ旅で撮った写真を2枚以上載せると、旅の記録が一冊できます",
                                                                  "Post two or more photos from the same trip to make a travel book"))
        XCTAssertEqual(TripShelfList.explanation(isMine: true), TripShelfList.explanation)
        XCTAssertFalse(TripShelfList.explanation(isMine: false).contains(L("載せると", "Post")))
        for text in [TripShelfList.explanation(isMine: true), TripShelfList.explanation(isMine: false)] {
            XCTAssertFalse(text.contains("・") || text.contains("·"), text)
        }
    }

    /// 🔴 本のある自分の棚の下の注記（2026-12-10 owner「2枚以上写真ないとできない旨を、わかりやすく」）。
    /// 枚数は一冊を作る決まり（`TripBook.minPhotos`）と同じ数を言う。中黒で区切らない
    func testShelfFootnoteSaysTheMinimumPhotoCount() {
        XCTAssertEqual(TripBook.minPhotos, 2)
        XCTAssertTrue(TripShelfList.footnote.contains(L("\(TripBook.minPhotos)枚以上", "\(TripBook.minPhotos) or more")),
                      TripShelfList.footnote)
        XCTAssertTrue(TripShelfList.explanation(isMine: true).contains(L("\(TripBook.minPhotos)枚以上", "two or more")))
        XCTAssertTrue(TripShelfList.explanation(isMine: false).contains(L("\(TripBook.minPhotos)枚以上", "Two or more")))
        XCTAssertFalse(TripShelfList.footnote.contains("・") || TripShelfList.footnote.contains("·"))
    }

    /// 🔴 一冊の写真の個別ページは公開写真にだけ在る（入口が「全部ある」と決めない）
    func testOthersShelfHasPagesOnlyForPublicPhotos() throws {
        let photos = try mixed()
        let shelf = ProfileTravelRecord.othersShelf(photos, blocked: false, timeZone: TimeZone(identifier: "Asia/Tokyo")!)
        XCTAssertEqual(shelf.trips.count, 1)
        for photo in photos {
            XCTAssertEqual(shelf.hasPage(photo), ["tokyo", "osaka"].contains(photo.id), photo.id)
        }
        XCTAssertFalse(shelf.hasPage(try photo("other", date: "2026-05-01")), "棚に無い写真")
        XCTAssertTrue(ProfileTravelRecord.othersShelf(photos, blocked: true).trips.isEmpty)
    }

    /// 🔴 板 UserProfile の「旅」の形: 小見出し「旅」・札1枚・左に 44pt の表紙・明朝の題・等幅の数字（12pt）。
    /// 題が長ければ題を省き、日数・枚数は切らない。真鍮の本の印と「旅 ·」は無い
    func testTripCardMatchesBoard() throws {
        XCTAssertEqual(ProfileTripsLine.cardHeight, 44)
        XCTAssertEqual(ProfileTripsLine.cardFillOpacity, 0.05)
        XCTAssertEqual(ProfileTripsLine.cardStrokeOpacity, 0.10)
    }
}
