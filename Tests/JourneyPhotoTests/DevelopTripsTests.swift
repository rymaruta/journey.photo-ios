import XCTest
@testable import JourneyPhoto

/// ホームに出す旅の札（2026-11-12・札 #543。2026-12-11 案3 で旅の下書きに替えた）の決まり（`DevelopTrips`・`DevelopProgressStore`）。
final class DevelopTripsTests: XCTestCase {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    /// 2026-09-12 00:00 JST
    private let base = Date(timeIntervalSince1970: 1_789_138_800)
    private let home = (lat: 35.68, lng: 139.76)
    private let kanazawa = (lat: 36.56, lng: 136.65)

    /// 金沢の3日の旅（1日4枚・9時から2時間おき）。`startDay` は 9/12 からの日数
    private func trip(startDay: Int = 0, prefix: String = "k") -> LibraryTrip {
        var shots: [LibraryShot] = []
        for d in 0..<3 {
            for k in 0..<4 {
                let hours = Double((startDay + d) * 24 + 9 + k * 2)
                shots.append(LibraryShot(id: "\(prefix)\(d)-\(k)", date: base.addingTimeInterval(hours * 3600),
                                         lat: kanazawa.lat, lng: kanazawa.lng))
            }
        }
        return LibraryTrips.find(shots, home: home, timeZone: tokyo)[0]
    }

    /// 旅の最後の日（9/14）から `days` 日後の昼
    private func after(_ trip: LibraryTrip, days: Int) -> Date {
        trip.end.addingTimeInterval(Double(days) * 86_400)
    }

    // MARK: - 札に出す旅

    /// 終わった翌日から7日目まで出す。当日（旅の最中かもしれない）と8日目は出さない
    func testCardShowsFromNextDayForSevenDays() {
        let t = trip()
        XCTAssertNil(DevelopTrips.candidate(books: [t], now: after(t, days: 0), closed: [], timeZone: tokyo),
                     "旅の最後の日のうちに札を出した（まだ旅の最中かもしれない）")
        XCTAssertEqual(DevelopTrips.candidate(books: [t], now: after(t, days: 1), closed: [], timeZone: tokyo)?.id, t.id)
        XCTAssertEqual(DevelopTrips.candidate(books: [t], now: after(t, days: 7), closed: [], timeZone: tokyo)?.id, t.id)
        XCTAssertNil(DevelopTrips.candidate(books: [t], now: after(t, days: 8), closed: [], timeZone: tokyo),
                     "終わって8日目も札を出した（7日まで）")
    }

    /// 閉じた旅（「この旅は出さない」・投稿した）は出さない
    func testClosedTripIsNotShown() {
        let t = trip()
        XCTAssertNil(DevelopTrips.candidate(books: [t], now: after(t, days: 2), closed: [t.id], timeZone: tokyo))
    }

    /// いちばん新しく終わった旅だけを見る（古い旅の札を後から出さない）
    func testOnlyTheLatestTrip() {
        let old = trip(startDay: 0, prefix: "a")
        let new = trip(startDay: 5, prefix: "b")
        XCTAssertEqual(DevelopTrips.candidate(books: [old, new], now: after(new, days: 1), closed: [],
                                              timeZone: tokyo)?.id, new.id)
        // 新しい旅を閉じても、古い旅を代わりに出さない
        XCTAssertNil(DevelopTrips.candidate(books: [old, new], now: after(new, days: 1), closed: [new.id],
                                            timeZone: tokyo))
    }

    /// 投稿の入口の「旅の下書き」は、同じ週の旅を全部、新しい順に並べる（ホームの札と違い、いちばん新しい旅に絞らない）
    func testDraftListHasEveryFreshTripNewestFirst() {
        let old = trip(startDay: 0, prefix: "a")
        let new = trip(startDay: 4, prefix: "b")
        let now = after(new, days: 1)
        XCTAssertEqual(DevelopTrips.drafts(books: [old, new], now: now, closed: [], timeZone: tokyo).map(\.id), [new.id, old.id])
        XCTAssertEqual(DevelopTrips.drafts(books: [old, new], now: now, closed: [new.id], timeZone: tokyo).map(\.id), [old.id],
                       "閉じた旅が並んだ")
        XCTAssertEqual(DevelopTrips.drafts(books: [old, new], now: after(old, days: 8), closed: [], timeZone: tokyo).map(\.id),
                       [new.id], "終わって8日目の旅が並んだ")
        XCTAssertTrue(DevelopTrips.drafts(books: [new], now: after(new, days: 0), closed: [], timeZone: tokyo).isEmpty,
                      "旅の最中の旅が並んだ")
    }

    /// ホームで「あとで」と畳んだ旅は、投稿の入口からは開ける。「この旅は出さない」の旅は出さない
    func testLaterTripStaysInTheDraftList() throws {
        let store = DevelopProgressStore(defaults: try XCTUnwrap(UserDefaults(suiteName: "DevelopTripsTests-\(UUID().uuidString)")))
        store.later("folded", for: "me")
        store.close("gone", for: "me")
        XCTAssertEqual(store.hidden(for: "me"), ["folded", "gone"])
        XCTAssertEqual(store.closed(for: "me"), ["gone"])
    }

    /// 投稿した日がある旅は棚（`DeviceTrips.books`）で落ちているので札にも出ない
    func testPostedTripDropsOutViaShelf() {
        let t = trip()
        let posted = [LibraryTrips.PostedShot(key: "2026-09-13", coords: nil)]
        let books = DeviceTrips.books([t], posted: posted, zones: [:], isMine: true)
        XCTAssertNil(DevelopTrips.candidate(books: books, now: after(t, days: 1), closed: [], timeZone: tokyo))
    }

    /// コマは今の自動の選び方の10枚（日ごとにばらける）
    func testFramesAreSpreadPickOfTen() {
        let t = trip()
        XCTAssertEqual(DevelopTrips.frames(of: t), LibraryTrips.spreadPick(t, limit: 10))
        XCTAssertEqual(DevelopTrips.frames(of: t).count, 10)
    }

    // MARK: - 端末の控え

    func testProgressStoreKeepsAndCloses() {
        let suite = "develop.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DevelopProgressStore(defaults: defaults)
        let now = Date()
        store.save(DevelopProgress(updatedAt: now), trip: "t1", for: "u1", now: now)
        XCTAssertNotNil(store.progress("t1", for: "u1"))
        XCTAssertNil(store.progress("t1", for: "u2"), "別の人の控えが見えた")
        XCTAssertTrue(store.hidden(for: "u1", now: now).isEmpty)
        store.close("t1", for: "u1", now: now)
        XCTAssertEqual(store.hidden(for: "u1", now: now), ["t1"])
        XCTAssertTrue(store.hidden(for: "u2", now: now).isEmpty, "別の人の札まで閉じた")
    }

    /// 30日より古い控えは消す（端末に溜めない）
    func testProgressStorePrunesOldEntries() {
        let suite = "develop.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DevelopProgressStore(defaults: defaults)
        let now = Date()
        store.save(DevelopProgress(updatedAt: now), trip: "old", for: "u1", now: now.addingTimeInterval(-31 * 86_400))
        store.save(DevelopProgress(updatedAt: now), trip: "new", for: "u1", now: now)
        XCTAssertNil(store.progress("old", for: "u1"))
        XCTAssertNotNil(store.progress("new", for: "u1"))
    }

    // MARK: - ホームの札の並び

    /// 現像前の旅は旅の札の並び（今日のテーマより前）。種類を足すだけ
    func testHomeCardsIncludeDevelop() {
        let t = trip()
        let cards = HomeTopCard.cards(now: after(t, days: 1), plans: [], myPhotos: [], openedBookDays: [],
                                      develop: .develop(trip: t, name: "金沢市"), timeZone: tokyo)
        XCTAssertEqual(cards.first?.slot, "develop")
        XCTAssertTrue(cards.contains { $0.slot == "theme" })
        let without = HomeTopCard.cards(now: after(t, days: 1), plans: [], myPhotos: [], openedBookDays: [],
                                        timeZone: tokyo)
        XCTAssertFalse(without.contains { $0.slot == "develop" })
    }
}

/// 待ってから実行する1件（取り消しの札の中身・`CountdownUndo`）
@MainActor
final class CountdownUndoTests: XCTestCase {

    /// 取り消したら実行しない
    func testUndoCancels() async {
        let undo = CountdownUndo()
        var fired = 0
        undo.schedule("x", seconds: 0.05) { fired += 1 }
        XCTAssertEqual(undo.message, "x")
        undo.undo()
        try? await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(fired, 0, "取り消したのに実行した")
        XCTAssertNil(undo.message)
    }

    /// 時間が来たら1回だけ実行する（取り消せる間は実行しない）
    func testFiresOnceAfterDelay() async {
        let undo = CountdownUndo()
        var fired = 0
        undo.schedule("x", seconds: 0.05) { fired += 1 }
        XCTAssertEqual(fired, 0, "取り消せる間に実行した")
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(fired, 1)
        undo.finishNow()
        XCTAssertEqual(fired, 1, "二度実行した")
    }

    /// 次を始めたら前はいま済ませる（積まない）
    func testNextScheduleFinishesPrevious() async {
        let undo = CountdownUndo()
        var log: [String] = []
        undo.schedule("a", seconds: 10) { log.append("a") }
        undo.schedule("b", seconds: 10) { log.append("b") }
        XCTAssertEqual(log, ["a"])
        XCTAssertEqual(undo.message, "b")
        undo.undo()
        XCTAssertEqual(log, ["a"])
    }
}

/// ①②の状態（章「状態」・2026-11-12 札 #543）: 一部の写真だけ許可・圏外・読めない写真・iCloud の読み込み
final class DevelopStateTests: XCTestCase {

    /// 一部の写真だけ許可のときだけ、札に「選んで許可した写真の中から見つけました」
    func testLimitedCardDetail() {
        XCTAssertEqual(DevelopTrips.cardDetail(limited: true), "選んで許可した写真の中から見つけました")
        XCTAssertEqual(DevelopTrips.cardDetail(limited: false), "写真アプリから見つけました",
                       "全部許可した人に、どこから見つけた旅かを言っていない（説明なしで分かる 項目6）")
    }

    /// ②圏外: 一言を出す（見るのは止めない）
    func testYearAgoOffline() {
        XCTAssertEqual(YearAgoTrips.offlineNotice(offline: true), "通信できないので、送るのはあとで")
        XCTAssertNil(YearAgoTrips.offlineNotice(offline: false))
    }

    /// ② iCloud の写真: 読めるまで進まない。押さえている間・本体を読んでいる間も進まない
    func testYearAgoWaitsForLoad() {
        XCTAssertEqual(YearAgoTrips.loadingText, "写真を読み込んでいます")
        XCTAssertFalse(YearAgoTrips.canAdvance(held: false, sharing: false, loaded: false), "読み込み中に次へ進んだ")
        XCTAssertTrue(YearAgoTrips.canAdvance(held: false, sharing: false, loaded: true))
        XCTAssertFalse(YearAgoTrips.canAdvance(held: true, sharing: false, loaded: true))
        XCTAssertFalse(YearAgoTrips.canAdvance(held: false, sharing: true, loaded: true))
    }

    /// つまむと地図: 地図が半分まで引いたら撮影地の名前と「広げると写真へ」。撮影地が無ければ出さない
    func testPinchPlaceLabel() {
        XCTAssertNil(PinchToMap.placeLabel(location: "沖縄県 竹富町", scale: 0.95, hasPlace: true), "浅いうちに札を出した")
        let label = PinchToMap.placeLabel(location: " 沖縄県 竹富町 ", scale: 0.7, hasPlace: true)
        XCTAssertEqual(label?.place, "沖縄県 竹富町")
        XCTAssertEqual(label?.back, "広げると写真へ")
        XCTAssertEqual(PinchToMap.placeLabel(location: nil, scale: 0.6, hasPlace: true)?.place, "")
        XCTAssertNil(PinchToMap.placeLabel(location: "沖縄県 竹富町", scale: 0.6, hasPlace: false), "撮影地の無い写真で地図の札を出した")
    }
}
