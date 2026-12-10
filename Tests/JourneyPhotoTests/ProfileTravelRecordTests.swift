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

    // MARK: - 画面の配線（Linux では描けないので、書いてあることを見る）

    /// 人のページは公開写真だけの口（`othersSummary`・`othersShelf`）を、ブロックの印つきで通す。
    /// 写真の一覧（`model.photos`）から直に作らない
    func testUserProfileWiresPublicOnlyRecord() throws {
        let user = try AppSources.text("Sources/JourneyPhoto/Features/Profile/UserProfileView.swift")
        // 2026-10-28: 計算は控え（`OthersTravelMemo`）を通す。控えの中は同じ公開写真だけの口
        XCTAssertTrue(user.contains("travelMemo.othersSummary(shownPhotos, blocked: isBlocked)"))
        XCTAssertTrue(user.contains("travelMemo.othersShelf(shownPhotos, blocked: isBlocked)"))
        let memo = try AppSources.text("Sources/JourneyPhoto/Features/Profile/ProfileTabPager.swift")
        XCTAssertTrue(memo.contains("ProfileTravelRecord.othersSummary(photos, blocked: blocked)"))
        XCTAssertTrue(memo.contains("ProfileTravelRecord.othersShelf(photos, blocked: blocked)"))
        // 2026-12-02（札 #794）: 人のページもマイページと同じ旅の記録の札（押すと節の画面）
        XCTAssertTrue(user.contains("TravelSummaryCard(summary: summary, isMine: false)"))
        XCTAssertTrue(user.contains("ProfileTripsLine(shelf: shelf)"))
        XCTAssertFalse(user.contains("TravelDistance.total(of: model.photos)"), "限定の写真まで数える")
        XCTAssertFalse(user.contains("TripBook.shelfTrips(from: model.photos)"), "限定の写真まで束ねる")
        // 板 F33 の並び: 数 → 旅の記録 → 旅 → ハイライト
        let counts = try XCTUnwrap(user.range(of: "                        counts\n"))
        let record = try XCTUnwrap(user.range(of: "                        travelRecord\n"))
        let trips = try XCTUnwrap(user.range(of: "                        tripsLine\n"))
        let highlights = try XCTUnwrap(user.range(of: "HighlightsRow(userId: userId, isMine: false)"))
        XCTAssertTrue(counts.upperBound <= record.lowerBound && record.upperBound <= trips.lowerBound
                      && trips.upperBound <= highlights.lowerBound)
    }

    /// マイページは同じ部品を、自分の写真すべてで使う（見た目と動きは変えない）
    func testMyPageUsesSameSectionWithAllOwnPhotos() throws {
        let mine = try AppSources.text("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        // 自分の写真すべて（`model.photos`）から。2026-10-28: 控え（`MyPageTabMemo.travelSummary`）を通す
        XCTAssertTrue(mine.contains("tabMemo.travelSummary(model.photos)"))
        let memo = try AppSources.text("Sources/JourneyPhoto/Features/Profile/ProfileTabPager.swift")
        XCTAssertTrue(memo.contains("travel.value(for: photos) { ProfileTravelRecord.Summary(photos: photos) }"))
        // 2026-12-02（札 #794）: マイページは旅の記録の札。節は札を押した先の画面（同じ部品）
        XCTAssertTrue(mine.contains("TravelSummaryCard(summary: summary,"))
        let card = try AppSources.text("Sources/JourneyPhoto/Features/Profile/TravelSummaryCard.swift")
        XCTAssertTrue(card.contains("TravelRecordSection(summary: shown, isMine: isMine)"))
        XCTAssertFalse(mine.contains("othersSummary"), "マイページが公開写真だけに絞られた")
        XCTAssertFalse(mine.contains("TravelRecordView("), "旅の記録の部品の写しを残している")
        // 余白は今までの値（端 16・上 8）を部品が持つ
        let section = try AppSources.text("Sources/JourneyPhoto/Features/Profile/TravelRecordSection.swift")
        XCTAssertTrue(section.contains(".padding(.horizontal, ProfileV2.gutter)\n        .padding(.top, JPSpace.xs)"))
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
        let book = try AppSources.text("Sources/JourneyPhoto/Features/Trips/TripBookView.swift")
        XCTAssertTrue(book.contains("if TripBook.canShare(book, isMine: isMine) {"), "共有の出し分けが自分の一冊かを見ていない")
        let parts = try AppSources.text("Sources/JourneyPhoto/Features/Profile/TravelRecordSection.swift")
        XCTAssertTrue(parts.contains("TripBookView(trip: latest, isPublic: shelf.hasPage, isMine: false)"))
        XCTAssertTrue(parts.contains("TripShelfList(trips: shelf.trips, isPublic: shelf.hasPage, isMine: false)"))
        let shelf = try AppSources.text("Sources/JourneyPhoto/Features/Trips/TripShelf.swift")
        XCTAssertTrue(shelf.contains("TripBookView(trip: trip, isPublic: isPublic, isMine: isMine)"), "棚から開いた一冊に印が渡らない")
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
        let shelf = try AppSources.text("Sources/JourneyPhoto/Features/Trips/TripShelf.swift")
        XCTAssertEqual(shelf.components(separatedBy: "Self.explanation(isMine: isMine)").count - 1, 1,
                       "説明の1行は空の状態だけで出す")
        let empty = try XCTUnwrap(shelf.range(of: "if input.isEmpty {"))
        let explanation = try XCTUnwrap(shelf.range(of: "Self.explanation(isMine: isMine)"))
        let shelfView = try XCTUnwrap(shelf.range(of: "TripBookshelfView(books: books, isMine: isMine)"))
        XCTAssertTrue(empty.upperBound < explanation.lowerBound && explanation.upperBound < shelfView.lowerBound,
                      "説明の1行が旅のある棚にも出ている")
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
        // 開く入口は棚の答えをそのまま渡す（自前の「全部ある」を書かない）
        let parts = try AppSources.text("Sources/JourneyPhoto/Features/Profile/TravelRecordSection.swift")
        XCTAssertFalse(parts.contains("{ _ in true }"))
        XCTAssertFalse(parts.contains("let isPublic: (Photo) -> Bool"), "入口が個別ページの有無を外から受け取っている")
        XCTAssertEqual(parts.components(separatedBy: "isPublic: shelf.hasPage").count - 1, 2)
    }

    /// 🔴 板 UserProfile の「旅」の形: 小見出し「旅」・札1枚・左に 44pt の表紙・明朝の題・等幅の数字（12pt）。
    /// 題が長ければ題を省き、日数・枚数は切らない。真鍮の本の印と「旅 ·」は無い
    func testTripCardMatchesBoard() throws {
        let parts = try AppSources.text("Sources/JourneyPhoto/Features/Profile/TravelRecordSection.swift")
        let line = String(parts[try XCTUnwrap(parts.range(of: "struct ProfileTripsLine"))!.lowerBound...])
        let card = String(line[try XCTUnwrap(line.range(of: "private func card("))!.lowerBound...])
        XCTAssertFalse(line.contains("book.closed"), "板に無い真鍮の本の印")
        XCTAssertFalse(line.contains("L(\"旅 ·\""), "板に無い「旅 ·」の文")
        XCTAssertTrue(line.contains("Text(L(\"旅\", \"Trips\"))"), "小見出し「旅」")
        XCTAssertEqual(ProfileTripsLine.cardHeight, 44)
        XCTAssertTrue(card.contains(".frame(width: Self.cardHeight, height: Self.cardHeight)"), "左の 44pt の表紙")
        XCTAssertTrue(card.contains("RemoteImage(url: cover.gridImageURL"))
        XCTAssertTrue(card.contains(".font(JPFont.rowTitle)"), "題は明朝")
        XCTAssertTrue(card.contains(".font(JPFont.mono(12))"), "数字は等幅で 12pt（板の 11 を上げた）")
        let title = try XCTUnwrap(card.range(of: ".font(JPFont.rowTitle)"))
        let facts = try XCTUnwrap(card.range(of: "Text(Self.facts(trip))"))
        let titleMods = String(card[title.upperBound..<facts.lowerBound])
        XCTAssertTrue(titleMods.contains(".truncationMode(.tail)") && titleMods.contains(".lineLimit(1)"), "長い題を省かない")
        let factsMods = String(card[facts.upperBound...].prefix(260))
        XCTAssertTrue(factsMods.contains(".fixedSize()"), "日数・枚数が切られる")
        XCTAssertTrue(factsMods.contains(".layoutPriority(1)"))
        XCTAssertEqual(ProfileTripsLine.cardFillOpacity, 0.05)
        XCTAssertEqual(ProfileTripsLine.cardStrokeOpacity, 0.10)
        XCTAssertEqual(ProfileTripsLine.facts(try publicTrip()), L("2日間\u{2002}2枚", "2 days · 2 photos"))
    }
}
