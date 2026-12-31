import XCTest
@testable import JourneyPhoto

/// すれちがいの置き場（`PassStore`）と帳の並べ方（`PassBook`）
@MainActor
final class PassStoreTests: XCTestCase {

    private var root: URL!
    private var defaults: UserDefaults!
    private var scheduled: [(day: String, at: Date, count: Int, instant: Bool)] = []

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }

    private func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: d, hour: h, minute: m))!
    }

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("pass-\(UUID().uuidString)")
        defaults = UserDefaults(suiteName: "pass-\(UUID().uuidString)")!
        scheduled = []
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func recorder() -> (String, Date, Int, Bool) async -> Void {
        { [weak self] day, at, count, instant in
            await MainActor.run { self?.scheduled.append((day, at, count, instant)) }
        }
    }

    private func makeStore(user: String? = "me", delivery: PassExchange.Delivery? = nil) -> PassStore {
        let store = PassStore(root: root, defaults: defaults, calendar: calendar, schedule: recorder())
        store.use(userId: user)
        store.update {
            $0.enabled = true
            $0.cardPhotoId = "mine"
            $0.delivery = delivery
        }
        return store
    }

    private func payload(_ id: String, note: String = "", showsFrom: Bool = true) -> PassExchange.Payload {
        PassExchange.Payload(photoId: id, showsFrom: showsFrom, note: note)
    }

    private func photo(_ id: String, owner: String, audience: String? = nil) throws -> Photo {
        let a = audience.map { ",\"audience\":\"\($0)\"" } ?? ""
        return try JSONDecoder.api.decode(Photo.self, from: Data(
            "{\"id\":\"\(id)\",\"src\":\"/uploads/\(id).jpg\",\"userId\":\"\(owner)\"\(a)}".utf8))
    }

    private func waitForSchedule(_ count: Int) async {
        for _ in 0..<500 where scheduled.count < count { try? await Task.sleep(nanoseconds: 1_000_000) }
    }

    // MARK: - 受け取る

    /// 🔴 **同じ相手（同じ写真）は1日1回まで**。次の日（次の束）ならまた受け取る
    func testSamePeerOncePerDay() async {
        let store = makeStore(delivery: .evening)
        XCTAssertNotNil(store.record(payload("p1"), at: at(16, 10)))
        XCTAssertNil(store.record(payload("p1"), at: at(16, 15)), "同じ日に同じ人を2回綴じた")
        XCTAssertNotNil(store.record(payload("p2"), at: at(16, 15)))
        // 18 時を過ぎた分は次の日の束（別の日）
        XCTAssertNotNil(store.record(payload("p1"), at: at(16, 19)))
        XCTAssertEqual(store.encounters.map(\.number), [1, 2, 3])
    }

    /// 🔴 保存すると電話番号になる字（改行で桁を切ったもの）は、設定に残さない
    func testUpdateDropsContactShapedNote() async {
        let store = makeStore()
        store.update { $0.note = "090\n12345" }
        XCTAssertEqual(store.settings.note, "", "保存後に電話番号へ戻る字を残した")
        store.update {
            $0.setOrigin(.custom, text: "a\u{200B}.jp")
            $0.note = "霧の朝"
        }
        XCTAssertEqual(store.settings.note, "霧の朝")
        XCTAssertNil(store.settings.originLabel, "URL になる発を残した")
        XCTAssertEqual(store.payload?.note, "霧の朝")
        XCTAssertEqual(store.payload?.origin, "")
    }

    func testOwnCardAndOffAreNotRecorded() async {
        let store = makeStore()
        XCTAssertNil(store.record(payload("mine"), at: at(16, 10)), "自分の乗車券を綴じた")
        store.update { $0.enabled = false }
        XCTAssertNil(store.record(payload("p1"), at: at(16, 10)), "オフなのに綴じた")
        XCTAssertNil(store.payload, "オフなのに電波に載せる中身がある")
    }

    func testDailyLimit() async {
        let store = makeStore()
        for i in 0..<PassExchange.dailyLimit { XCTAssertNotNil(store.record(payload("p\(i)"), at: at(16, 10))) }
        XCTAssertNil(store.record(payload("over"), at: at(16, 11)), "上限を超えて綴じた")
    }

    /// 持つのは時の単位の時刻と、0.1 度に丸めた場所だけ。「夕方にまとめて受け取る」なら届くのは夕方
    func testRecordKeepsOnlyCoarseTimeAndPlace() async throws {
        let store = makeStore(delivery: .evening)
        let card = try XCTUnwrap(store.record(payload("p1", note: "こんにちは"), at: at(16, 15, 42),
                                              placeName: "京都市", place: Photo.Coords(lat: 34.99487, lng: 135.78503)))
        XCTAssertEqual(card.metHour, at(16, 15))
        XCTAssertEqual(card.deliverAt, at(16, 18))
        XCTAssertEqual(try XCTUnwrap(card.placeLat), 35.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(card.placeLng), 135.8, accuracy: 1e-9)
        XCTAssertEqual(card.note, "こんにちは")
        await waitForSchedule(1)
        XCTAssertEqual(scheduled.last?.day, "2026-10-16")
        XCTAssertEqual(scheduled.last?.at, at(16, 18))
        XCTAssertEqual(scheduled.last?.count, 1)
        XCTAssertEqual(scheduled.last?.instant, false, "夕方の束をすぐ届く形で知らせた")
        store.record(payload("p2"), at: at(16, 16))
        await waitForSchedule(2)
        XCTAssertEqual(scheduled.last?.count, 2, "知らせの枚数が書き換わらない")
    }

    /// 🔴 壊れた帳(JSON として読めない)は、空の状態で次の保存に上書きされない。`.corrupt` に退避して残し、
    /// 新しい帳を始める。`load` の退避を外すと、壊れた中身が消えて落ちる(2026-11-07)
    func testCorruptBookIsSetAsideNotOverwritten() async throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent(OfflineTripStore.hex("me") + ".json")
        let broken = Data("{ not json".utf8)
        try broken.write(to: file)

        let store = makeStore()          // 読み込み → 設定を変えて保存
        XCTAssertTrue(store.encounters.isEmpty)
        let aside = file.appendingPathExtension("corrupt")
        XCTAssertEqual(try? Data(contentsOf: aside), broken, "壊れた帳が退避されていない(上書きで失われた)")
        let rewritten = try Data(contentsOf: file)
        XCTAssertNotEqual(rewritten, broken)
        XCTAssertNoThrow(try JSONSerialization.jsonObject(with: rewritten), "新しい帳が書かれていない")

        // 退会では退避した帳も消す
        PassStore.removeData(for: "me", root: root, defaults: defaults)
        XCTAssertFalse(FileManager.default.fileExists(atPath: aside.path))
    }

    /// 端末の中に残り、読み直しても同じ。**人ごとに分かれる**
    func testPersistsPerPerson() async {
        let store = makeStore()
        store.record(payload("p1"), at: at(16, 10))
        store.update { $0.note = "霧の朝" }

        let again = PassStore(root: root, defaults: defaults, calendar: calendar) { _, _, _, _ in }
        again.use(userId: "me")
        XCTAssertEqual(again.encounters.map(\.photoId), ["p1"])
        XCTAssertEqual(again.settings.note, "霧の朝")
        XCTAssertTrue(again.settings.enabled)

        again.use(userId: "other")
        XCTAssertTrue(again.encounters.isEmpty, "別の人に前の人の帳が見えた")
        XCTAssertFalse(again.settings.enabled, "別の人の既定がオンになった")
        again.use(userId: nil)
        XCTAssertNil(again.payload)
    }

    // MARK: - 前の版で保存した帳

    /// 端末に残っている帳のファイル（人は「me」）
    private var bookURL: URL { root.appendingPathComponent(OfflineTripStore.hex("me") + ".json") }

    /// 文字で書いた帳を端末に置いて読む
    private func openBook(_ json: String) throws -> PassStore {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: bookURL)
        let store = PassStore(root: root, defaults: defaults, calendar: calendar, schedule: recorder())
        store.use(userId: "me")
        return store
    }

    /// 必ずある欄だけの1枚。日付は 1970 年からの秒（2026-10-16 15:00 と 18:00・日本）
    private static let oldestCard = #"""
    {"id":"c1","photoId":"p1","note":"霧の朝","showsFrom":true,"metHour":1792130400,"deliverAt":1792141200,"number":1,"opened":false}
    """#

    /// 🔴 **いちばん古い形の帳（必ずある欄だけ）を読める。** 後から足した欄は、どれも無くてよい
    func testOldestBookStillOpens() async throws {
        let store = try openBook(#"""
        {"settings":{"enabled":true,"mode":"traveling","note":"こんにちは","showsFrom":false},"encounters":[\#(Self.oldestCard)]}
        """#)
        XCTAssertTrue(store.settings.enabled)
        XCTAssertEqual(store.settings.mode, .traveling)
        XCTAssertEqual(store.settings.note, "こんにちは")
        XCTAssertFalse(store.settings.showsFrom)
        XCTAssertNil(store.settings.cardPhotoId)
        let card = try XCTUnwrap(store.encounters.first)
        XCTAssertEqual(card.photoId, "p1")
        XCTAssertEqual(card.metHour, at(16, 15), "日付の読み方が変わった")
        XCTAssertEqual(card.deliverAt, at(16, 18))
        XCTAssertEqual(card.shownNote, "霧の朝")
        XCTAssertNil(card.face)
        XCTAssertFalse(FileManager.default.fileExists(atPath: bookURL.appendingPathExtension("corrupt").path))
    }

    /// 発・着と券面はあるが、届き方・知らせた時・持ち主の控えが無い帳
    func testBookWithoutDeliveryAndOwnersStillOpens() async throws {
        let store = try openBook(#"""
        {"settings":{"enabled":true,"mode":"always","cardPhotoId":"mine","note":"","showsFrom":false,
          "originLabel":"雪国","destinationLabel":"金沢","faceStyle":3,"ticketInTrunk":true},
         "encounters":[\#(Self.oldestCard),
          {"id":"c2","photoId":"p2","note":"","showsFrom":false,"metHour":1792130400,"deliverAt":1792130400,"number":2,
           "opened":true,"ownerId":"a","placeName":"京都市","placeLat":35,"placeLng":135.8,"noteHidden":true,
           "originLabel":"東京","destinationLabel":"北陸","labelsHidden":false,"face":5}],
         "awayDay":"2026-10-16","awayValue":true,"homeLocation":"東京都"}
        """#)
        XCTAssertEqual(store.encounters.map(\.id), ["c1", "c2"])
        XCTAssertEqual(store.settings.origin, .custom)
        XCTAssertEqual(store.settings.destinationLabel, "金沢")
        XCTAssertEqual(store.settings.faceStyle, 3)
        XCTAssertEqual(store.settings.ticketInTrunk, true)
        XCTAssertEqual(store.payload?.photoId, "mine")
        XCTAssertEqual(store.encounters[1].shownOrigin, "東京")
        XCTAssertEqual(store.encounters[1].face, 5)
        XCTAssertEqual(store.encounters[1].place, Photo.Coords(lat: 35, lng: 135.8))
        XCTAssertEqual(store.homePrefecture, "東京都")
        XCTAssertEqual(store.awayToday(now: at(16, 20)), true)
        XCTAssertNil(store.noticeAt)
    }

    /// 1.7.11 が書く欄が全部ある帳
    func testFullBookStillOpens() async throws {
        let store = try openBook(#"""
        {"settings":{"enabled":true,"mode":"foreground","cardPhotoId":"mine","note":"霧","showsFrom":true,
          "originLabel":"雪国","destinationLabel":"金沢","faceStyle":2,"ticketInTrunk":false,"delivery":"evening"},
         "encounters":[{"id":"c1","photoId":"p1","note":"kiri","showsFrom":true,"metHour":1792130400,"deliverAt":1792141200,
           "number":7,"opened":true,"ownerId":"a","placeName":"京都市","placeLat":35,"placeLng":135.8,"noteHidden":false,
           "noteReported":true,"originLabel":"東京","destinationLabel":"北陸","labelsHidden":true,"face":1,
           "noteContact":false,"originContact":false,"destinationContact":false}],
         "awayDay":"2026-10-16","awayValue":false,"homeLocation":"京都府京都市","noticeAt":1792131300,
         "owners":{"a":{"displayName":"みお","username":"mio","homeLocation":"北海道","passFace":true,"at":1792131000}}}
        """#)
        XCTAssertEqual(store.settings.mode, .foreground)
        XCTAssertEqual(store.settings.deliveryMode, .evening)
        XCTAssertEqual(store.settings.ticketInTrunk, false)
        XCTAssertEqual(store.encounters.first?.number, 7)
        XCTAssertEqual(store.encounters.first?.noteReported, true)
        XCTAssertNil(store.encounters.first?.shownOrigin)
        XCTAssertEqual(store.noticeAt, at(16, 15, 15))
        XCTAssertEqual(store.ownerNames, ["a": "みお"])
        XCTAssertEqual(store.ownerPrefectures, ["a": "北海道"])
        XCTAssertEqual(store.awayToday(now: at(16, 20)), false)
    }

    // MARK: - 一部だけ壊れた帳・読めない帳

    /// 🔴 **1枚だけ壊れた帳で、ほかの券と設定を失わない。** 元のファイルは写して残す
    func testOneBrokenTicketDoesNotLoseTheBook() async throws {
        let json = #"""
        {"settings":{"enabled":true,"mode":"always","cardPhotoId":"mine","note":"","showsFrom":true},
         "encounters":[\#(Self.oldestCard),{"id":"broken","photoId":7},
          {"id":"c3","photoId":"p3","note":"","showsFrom":true,"metHour":1792130400,"deliverAt":1792130400,"number":3,"opened":true}],
         "homeLocation":"東京都"}
        """#
        let store = try openBook(json)
        XCTAssertEqual(store.encounters.map(\.id), ["c1", "c3"], "1枚壊れただけで、集めた券が全部見えなくなった")
        XCTAssertEqual(store.payload?.photoId, "mine")
        XCTAssertEqual(store.homePrefecture, "東京都")
        XCTAssertEqual(try Data(contentsOf: bookURL.appendingPathExtension("corrupt")), Data(json.utf8), "元のファイルを残していない")
        // 続けて書ける・次は普通に読める
        store.update { $0.note = "霧の朝" }
        let again = PassStore(root: root, defaults: defaults, calendar: calendar) { _, _, _, _ in }
        again.use(userId: "me")
        XCTAssertEqual(again.encounters.map(\.id), ["c1", "c3"])
        XCTAssertEqual(again.settings.note, "霧の朝")
    }

    /// 🔴 知らない値の設定（新しい版から戻した）で、券を失わない。設定は既定（オフ）に戻る
    func testUnreadableSettingsKeepTheTickets() async throws {
        let store = try openBook(#"""
        {"settings":{"enabled":true,"mode":"weekends","cardPhotoId":"mine","note":"","showsFrom":true},"encounters":[\#(Self.oldestCard)]}
        """#)
        XCTAssertEqual(store.encounters.map(\.id), ["c1"], "設定が読めないだけで券を失った")
        XCTAssertFalse(store.settings.enabled, "読めない設定でオンになった")
        XCTAssertNil(store.payload)
    }

    /// 🔴 **在るのに読めない帳は、読めるようになったら戻る。** それまで空の帳を書かない
    func testUnreadableBookComesBackWhenItCanBeRead() async throws {
        // 読めない形を作る（同じ名前のフォルダーは「在る」が、中身は読めない）
        try FileManager.default.createDirectory(at: bookURL, withIntermediateDirectories: true)
        let store = PassStore(root: root, defaults: defaults, calendar: calendar, schedule: recorder())
        store.use(userId: "me")
        XCTAssertTrue(store.encounters.isEmpty)
        store.noteHome("東京都")
        store.rereadIfBlocked()
        XCTAssertTrue(store.encounters.isEmpty)

        try FileManager.default.removeItem(at: bookURL)
        let json = #"""
        {"settings":{"enabled":true,"mode":"always","cardPhotoId":"mine","note":"","showsFrom":true},"encounters":[\#(Self.oldestCard)]}
        """#
        try Data(json.utf8).write(to: bookURL)
        store.update { $0.note = "上書き" }
        XCTAssertEqual(try Data(contentsOf: bookURL), Data(json.utf8), "読めていない帳を空の帳で上書きした")
        store.rereadIfBlocked()
        XCTAssertEqual(store.encounters.map(\.id), ["c1"], "読めるようになっても帳が戻らない")
        XCTAssertEqual(store.payload?.photoId, "mine")
        // 戻った後は書ける。もう読み直さない
        store.update { $0.note = "霧の朝" }
        store.rereadIfBlocked()
        XCTAssertEqual(store.settings.note, "霧の朝")
        let again = PassStore(root: root, defaults: defaults, calendar: calendar) { _, _, _, _ in }
        again.use(userId: "me")
        XCTAssertEqual(again.settings.note, "霧の朝")
    }

    func testRemoveDataDeletesTheBook() async {
        let store = makeStore()
        store.record(payload("p1"), at: at(16, 10))
        // 退会の片づけ（`AccountLocalData`）から消える
        AccountLocalData.remove(userId: "me", username: nil, defaults: defaults,
                                draftDirectory: root.appendingPathComponent("drafts"),
                                offlineTripsRoot: root.appendingPathComponent("trips"), passRoot: root)
        XCTAssertNil(defaults.string(forKey: PassStore.lastUserKey))
        let again = PassStore(root: root, defaults: defaults, calendar: calendar) { _, _, _, _ in }
        again.use(userId: "me")
        XCTAssertTrue(again.encounters.isEmpty)
        XCTAssertFalse(again.settings.enabled)
    }

    /// 既定はオフ（オンにする時に説明を出す）
    func testDefaultIsOff() async {
        XCTAssertFalse(PassSettings().enabled)
        XCTAssertEqual(PassSettings().mode, .traveling)
    }

    // MARK: - 見せる

    /// 🔴 **届く前は見せない・公開一覧に無い写真（非公開・削除）は見せない・ブロックした人は見せない**
    func testVisibility() async throws {
        let store = makeStore(delivery: .evening)
        store.record(payload("p1"), at: at(16, 10))
        store.record(payload("p2"), at: at(16, 11))
        store.record(payload("p3"), at: at(16, 12))
        store.record(payload("p4"), at: at(16, 13))
        store.record(payload("late"), at: at(16, 19))
        let evening = at(16, 18, 30)
        let all = [try photo("p1", owner: "a"), try photo("p2", owner: "b"),
                   try photo("p4", owner: "c", audience: "followers"), try photo("late", owner: "d")]
        store.applyResolved(all: all, now: evening)

        XCTAssertEqual(store.book(blocked: [], now: at(16, 17)).count, 0, "夕方より前に見えた")
        XCTAssertEqual(store.book(blocked: [], now: evening).map(\.photoId), ["p1", "p2"],
                       "一覧に無い写真・絞った写真・まだ届かない分が見えた")
        XCTAssertEqual(store.book(blocked: ["b"], now: evening).map(\.photoId), ["p1"], "ブロックした人が見えた")
        XCTAssertEqual(store.encounters.first?.ownerId, "a")

        // 公開に戻った写真は、次に引いたときにまた見える
        store.applyResolved(all: all + [try photo("p3", owner: "e")], now: evening)
        XCTAssertEqual(store.book(blocked: [], now: evening).map(\.photoId), ["p1", "p2", "p3"])

        XCTAssertEqual(store.unopened(blocked: [], now: evening).count, 3)
        store.markOpened(store.unopened(blocked: [], now: evening).map(\.id))
        XCTAssertTrue(store.unopened(blocked: [], now: evening).isEmpty)
        XCTAssertEqual(store.book(blocked: [], now: evening).count, 3, "開いたら帳から消えた")
    }

    /// 🔴 **知らせを押したら、新しい券の写真を引けるまで待って開く**（前の券の写真があると、引く前に諦めていた）。
    /// 引き終えて見せる物が無ければ、待ち続けない
    func testPressedNoticeWaitsForTheNewTicket() async throws {
        let store = makeStore()
        func decide(finished: Bool = false, now: Date) -> PassOpenDecision {
            .decide(showable: store.unopened(blocked: [], now: now).count, hasUnopened: store.hasUnopened(now: now),
                    hasUnchecked: store.hasUnchecked(now: now), finished: finished)
        }
        XCTAssertEqual(decide(now: at(16, 9)), .giveUp, "届いた券が無いのに待った")
        store.record(payload("old"), at: at(16, 10))
        store.applyResolved(all: [try photo("old", owner: "a")], now: at(16, 10, 1))
        store.markOpened(store.encounters.map(\.id))
        XCTAssertEqual(decide(now: at(16, 10, 2)), .giveUp, "全部開いた後に待った")

        let now = at(16, 11, 1)
        store.record(payload("new"), at: at(16, 11))
        XCTAssertEqual(decide(now: now), .wait, "新しい券の写真を引く前に諦めた")
        XCTAssertEqual(decide(finished: true, now: now), .giveUp, "読めなかったのに待ち続けた")
        store.applyResolved(all: [try photo("old", owner: "a"), try photo("new", owner: "b")], now: now)
        XCTAssertEqual(decide(now: now), .open)

        // 一覧に無い写真は、引き直しが終わったら待たない
        store.markOpened(store.encounters.map(\.id))
        store.record(payload("gone"), at: at(16, 12))
        XCTAssertEqual(decide(now: at(16, 12, 1)), .wait)
        store.applyResolved(all: [try photo("new", owner: "b")], now: at(16, 12, 1))
        XCTAssertEqual(decide(finished: true, now: at(16, 12, 1)), .giveUp)

        // 🔴 前に確かめて無かった券の知らせを押した回は、引き直しを待つ（電波が戻って写真が引けることがある）
        XCTAssertEqual(decide(now: at(16, 12, 1)), .wait, "引き直す前に諦めた")
        store.applyResolved(all: [try photo("gone", owner: "b")], now: at(16, 12, 2))
        XCTAssertEqual(decide(finished: true, now: at(16, 12, 2)), .open)
    }

    /// 🔴 **端末に残した古い一覧（圏外）では「写真が無い」と決めない。** 引けた写真は出し、前の印は外す
    func testUnconfirmedListDecidesNothingAboutMissingPhotos() async throws {
        let store = makeStore()
        store.record(payload("old"), at: at(16, 10))
        store.applyResolved(all: [], now: at(16, 10, 1))
        XCTAssertEqual(store.instantNoticeCount(now: at(16, 10, 1)), 0)
        store.record(payload("new"), at: at(16, 11))
        store.applyResolved(all: [try photo("old", owner: "a")], confirmed: false, now: at(16, 11, 1))
        XCTAssertEqual(store.encounters.map(\.photoMissing), [nil, nil])
        XCTAssertEqual(store.instantNoticeCount(now: at(16, 11, 1)), 2, "新しい写真の券を枚数から落とした")
        XCTAssertTrue(store.hasUnchecked(now: at(16, 11, 1)), "古い一覧で確かめ終えたことにした")
        XCTAssertEqual(store.unopened(blocked: [], now: at(16, 11, 1)).map(\.photoId), ["old"])
        // 網で確かめて無かった印は、次に古い一覧しか読めなくても残す
        store.applyResolved(all: [try photo("old", owner: "a")], now: at(16, 11, 2))
        store.applyResolved(all: [try photo("old", owner: "a")], confirmed: false, now: at(16, 11, 3))
        XCTAssertEqual(store.instantNoticeCount(now: at(16, 11, 3)), 1)
    }

    /// 前に確かめた券が見せられる間に新しい券が届いた回も、そろうのを待つ。読めなければ、見せられる分だけ開く
    func testPressedNoticeOpensWhatItCanAfterAFailure() async {
        XCTAssertEqual(PassOpenDecision.decide(showable: 2, hasUnopened: true, hasUnchecked: true, finished: false), .wait)
        XCTAssertEqual(PassOpenDecision.decide(showable: 2, hasUnopened: true, hasUnchecked: true, finished: true), .open)
        XCTAssertEqual(PassOpenDecision.decide(showable: 2, hasUnopened: true, hasUnchecked: false, finished: false), .open)
        XCTAssertEqual(PassOpenDecision.decide(showable: 0, hasUnopened: true, hasUnchecked: true, finished: true), .giveUp)
    }

    /// 通報した写真のカードは見せない・帳から外したカードは記録ごと消える（カードの「…」・審査 1.2）
    func testReportedAndRemovedCardsAreGone() async throws {
        let store = makeStore()
        store.record(payload("p1"), at: at(16, 10))
        store.record(payload("p2"), at: at(16, 11))
        let evening = at(16, 19)
        store.applyResolved(all: [try photo("p1", owner: "a"), try photo("p2", owner: "b")], now: evening)
        var hiding = ModerationSnapshot()
        hiding.reported = ["p1"]
        XCTAssertEqual(store.book(hiding: hiding, now: evening).map(\.photoId), ["p2"], "通報した写真のカードが見えた")
        XCTAssertEqual(store.unopened(hiding: hiding, now: evening).map(\.photoId), ["p2"])
        let id = try XCTUnwrap(store.encounters.first { $0.photoId == "p2" }?.id)
        store.remove(id)
        XCTAssertTrue(store.book(hiding: hiding, now: evening).isEmpty)
        let again = PassStore(root: root, defaults: defaults, calendar: calendar) { _, _, _, _ in }
        again.use(userId: "me")
        XCTAssertEqual(again.encounters.map(\.photoId), ["p1"], "外したカードが読み直すと戻った")
    }

    /// ひとことを伏せる（この端末だけ・読み直しても伏せたまま・出し直せる）
    func testNoteCanBeHidden() async throws {
        let store = makeStore()
        let card = try XCTUnwrap(store.record(payload("p1", note: "こんにちは"), at: at(16, 10)))
        XCTAssertEqual(card.shownNote, "こんにちは")
        store.setNoteHidden(card.id, true)
        XCTAssertEqual(store.encounters.first?.shownNote, "")
        let again = PassStore(root: root, defaults: defaults, calendar: calendar) { _, _, _, _ in }
        again.use(userId: "me")
        XCTAssertEqual(again.encounters.first?.noteHidden, true, "伏せた印が残らない")
        again.setNoteHidden(card.id, false)
        XCTAssertEqual(again.encounters.first?.shownNote, "こんにちは")
    }

    /// ひとことを通報できたら印を付けて伏せる（読み直しても残る）
    func testNoteReportedHidesTheNote() async throws {
        let store = makeStore()
        let card = try XCTUnwrap(store.record(payload("p1", note: "なりすまし"), at: at(16, 10)))
        store.markNoteReported(card.id)
        XCTAssertEqual(store.encounters.first?.shownNote, "")
        let again = PassStore(root: root, defaults: defaults, calendar: calendar) { _, _, _, _ in }
        again.use(userId: "me")
        XCTAssertEqual(again.encounters.first?.noteReported, true)
        XCTAssertEqual(again.encounters.first?.noteHidden, true)
    }

    /// 相手が書いた発・着を綴じる・伏せたら自動に戻る・通報したら一緒に伏せる。自分の発・着は電波の中身に載る
    func testLabelsAreRecordedHiddenAndSent() async throws {
        let store = makeStore()
        var p = payload("p1", note: "霧")
        p.origin = "雪国"
        p.destination = "北陸"
        let card = try XCTUnwrap(store.record(p, at: at(16, 10)))
        XCTAssertEqual(card.shownOrigin, "雪国")
        XCTAssertEqual(card.shownDestination, "北陸")
        store.setLabelsHidden(card.id, true)
        XCTAssertNil(store.encounters.first?.shownOrigin, "伏せても自動に戻らない")
        store.setLabelsHidden(card.id, false)
        store.markNoteReported(card.id)
        XCTAssertNil(store.encounters.first?.shownDestination, "通報したのに区間の字が残る")
        store.update { s in
            s.setOrigin(.custom, text: "雪国\u{202E}です")
            s.destinationLabel = "金沢"
        }
        XCTAssertEqual(store.payload?.origin, "雪国です", "書いた字を整えずに載せた")
        XCTAssertEqual(store.payload?.destination, "金沢")
    }

    /// 連絡先の形の字は電波に載せない（前の版で残った字も）。届いた字に含まれていれば伏せた扱い
    func testContactsAreNeitherSentNorShown() async throws {
        let store = makeStore()
        store.update { s in
            s.note = "電話 090-1234-5678"
            s.destinationLabel = "abc.jp"
        }
        XCTAssertEqual(store.payload?.note, "", "連絡先の形のひとことを電波に載せた")
        XCTAssertEqual(store.payload?.destination, "")
        var p = payload("p1", note: "kiri@example")
        p.origin = "雪国"
        let card = try XCTUnwrap(store.record(p, at: at(16, 10)))
        XCTAssertEqual(card.shownNote, "")
        XCTAssertEqual(card.shownOrigin, "雪国")
    }

    /// 期限切れで止めた後に入り直したら、まだ届いていない束の知らせを予約し直す
    func testNoticesAreRescheduledOnSignIn() async throws {
        let store = makeStore(delivery: .evening)
        store.record(payload("p1"), at: Date().addingTimeInterval(-60))
        await waitForSchedule(1)
        scheduled = []
        store.use(userId: nil)
        store.use(userId: "me")
        await waitForSchedule(1)
        XCTAssertEqual(scheduled.count, 1, "入り直しても夕方の知らせを予約し直さない")
        XCTAssertEqual(scheduled.first?.count, 1)
    }

    // MARK: - すぐ届く（2026-11-10 owner「すれちがったら即時交換されて欲しい」）

    /// 🔴 **既定は「すぐ」**。綴じたその場で帳とホームの束に出る。届く時も時の単位（分は持たない）。
    /// 18 時を待たない（`PassExchange.deliveryDate(for:delivery:)` を夕方に戻すと落ちる）
    func testInstantIsDefaultAndVisibleRightAway() async throws {
        let store = makeStore()
        XCTAssertNil(store.settings.delivery)
        XCTAssertEqual(store.settings.deliveryMode, .instant, "既定が「すぐ」ではない")
        let before = store.arrivals
        let card = try XCTUnwrap(store.record(payload("p1"), at: at(16, 15, 42),
                                              placeName: "京都市", place: Photo.Coords(lat: 34.99487, lng: 135.78503)))
        XCTAssertEqual(card.deliverAt, at(16, 15), "届く時が時の単位になっていない（または夕方のまま）")
        XCTAssertEqual(card.metHour, at(16, 15))
        XCTAssertEqual(try XCTUnwrap(card.placeLat), 35.0, accuracy: 1e-9, "場所の粗さが変わった")
        XCTAssertEqual(store.arrivals, before + 1, "ホームに届いた合図を出していない")
        let now = at(16, 15, 43)
        store.applyResolved(all: [try photo("p1", owner: "a")], now: now)
        XCTAssertEqual(store.book(blocked: [], now: now).map(\.photoId), ["p1"], "綴じた直後に帳に出ない")
        XCTAssertEqual(store.unopened(blocked: [], now: now).map(\.photoId), ["p1"], "綴じた直後にホームの束に出ない")
        XCTAssertTrue(store.hasDelivered(now: now))
        // 18 時を過ぎても同じ日の束（次の日に回さない）・同じ相手は同じ日に1回のまま
        XCTAssertNil(store.record(payload("p1"), at: at(16, 19)), "同じ日に同じ人を2回綴じた")
        XCTAssertEqual(store.record(payload("p2"), at: at(16, 19, 5))?.deliverAt, at(16, 19))
    }

    /// 🔴 **知らせはすれちがうたびに鳴らさない**: 最初の1枚はすぐ、その後 15 分の間の分は間の終わりに1回
    /// （枚数を書き換え）。数はまだ開いていない枚数
    func testInstantNoticesAreGrouped() async {
        let store = makeStore()
        store.record(payload("p1"), at: at(16, 10, 0))
        await waitForSchedule(1)
        XCTAssertEqual(scheduled.last?.at, at(16, 10, 0), "最初の1枚をすぐ知らせない")
        XCTAssertEqual(scheduled.last?.instant, true)
        XCTAssertEqual(scheduled.last?.count, 1)
        store.record(payload("p2"), at: at(16, 10, 5))
        await waitForSchedule(2)
        XCTAssertEqual(scheduled.last?.at, at(16, 10, 15), "15 分の間にもう一度すぐ鳴らした")
        XCTAssertEqual(scheduled.last?.count, 2)
        store.record(payload("p3"), at: at(16, 10, 12))
        await waitForSchedule(3)
        XCTAssertEqual(scheduled.last?.at, at(16, 10, 15), "まだ鳴っていない予約に足さなかった")
        XCTAssertEqual(scheduled.last?.count, 3, "枚数が書き換わらない")
        // 開いた分は数えない
        store.markOpened(store.encounters.map(\.id))
        store.record(payload("p4"), at: at(16, 10, 20))
        await waitForSchedule(4)
        XCTAssertEqual(scheduled.last?.at, at(16, 10, 30))
        XCTAssertEqual(scheduled.last?.count, 1, "開いた分まで数えた")
        // 鳴らした時を覚えている（OS に起こされた起動が終わっても、次の1枚ですぐ鳴らさない）
        let again = PassStore(root: root, defaults: defaults, calendar: calendar, schedule: recorder())
        again.use(userId: "me")
        XCTAssertEqual(again.noticeAt, at(16, 10, 30), "知らせた時を帳に残していない")
        again.record(payload("p5"), at: at(16, 10, 25))
        await waitForSchedule(5)
        XCTAssertEqual(scheduled.last?.at, at(16, 10, 30))
        // 間が空けば、またすぐ
        again.record(payload("p6"), at: at(16, 11, 0))
        await waitForSchedule(6)
        XCTAssertEqual(scheduled.last?.at, at(16, 11, 0))
    }

    /// 🔴 **日をまたいでも、同じ時に鳴る知らせは1本**（確かめ役の指摘・2026-11-10）。23:55 の1枚で 00:05 に予約し、
    /// 00:02 の1枚が同じ 00:05 の予約に足すとき、識別子の日が「いま」の日だと前の日の予約と別の1本になって2回鳴る。
    /// 識別子の日は予約の時から取る（`PassStore.announceInstant`）
    func testInstantNoticeAcrossMidnightIsOneRequest() async {
        let store = makeStore()
        store.record(payload("p1"), at: at(16, 23, 50))
        store.record(payload("p2"), at: at(16, 23, 55))
        store.record(payload("p3"), at: at(17, 0, 2))
        await waitForSchedule(3)
        let late = scheduled.filter { $0.at == at(17, 0, 5) }
        XCTAssertEqual(late.count, 2, "00:05 の予約を入れ直していない")
        XCTAssertEqual(Set(late.map(\.day)).count, 1, "同じ 00:05 に識別子の違う知らせが2本（2回鳴る）")
        XCTAssertEqual(late.last?.count, 3, "最後に残った予約の枚数が古い")
    }

    /// 知らせの枚数は、ホームに出ないカード（通報した写真・ブロックした人・自分で消した写真）を数えない。
    /// 全部が出ないカードなら鳴らさない（確かめ役の指摘・2026-11-10）。持ち主は前に引いた同じ写真のカードから分かる分だけ
    func testInstantNoticeSkipsHiddenCards() async throws {
        let moderation = ModerationStore(defaults: defaults)
        moderation.use(userId: "me")
        moderation.markReported("reported", for: "me")
        moderation.block("b", for: "me")
        let store = makeStore()
        // 前の日に引いた「blocked」の写真の持ち主は b
        store.record(payload("blocked"), at: at(15, 10))
        store.applyResolved(all: [try photo("blocked", owner: "b")], now: at(15, 11))
        store.markOpened(store.encounters.map(\.id))
        await waitForSchedule(1)
        scheduled = []

        store.record(payload("reported"), at: at(16, 10, 0))
        store.record(payload("blocked"), at: at(16, 10, 1))
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(scheduled.isEmpty, "ホームに出ないカードだけで知らせた")
        XCTAssertNil(store.noticeAt.flatMap { $0 >= at(16, 10) ? $0 : nil }, "鳴らしていないのに鳴らした時を進めた")
        store.record(payload("p1"), at: at(16, 10, 2))
        await waitForSchedule(1)
        XCTAssertEqual(scheduled.last?.count, 1, "見せないカードまで数えた")
        XCTAssertEqual(scheduled.last?.at, at(16, 10, 2), "見せないカードの分で間を空けた")
    }

    /// 🔴 **もう見られない写真の券を、知らせの枚数に入れない。** 引いて無かった券だけ（まだ引いていない券は数える）。
    /// 一覧に戻れば、また数える
    func testInstantNoticeSkipsTicketsWhosePhotoIsGone() async throws {
        let store = makeStore()
        store.record(payload("gone"), at: at(16, 10, 0))
        XCTAssertEqual(store.instantNoticeCount(now: at(16, 10, 1)), 1, "まだ引いていない券を数えない")
        store.applyResolved(all: [], now: at(16, 10, 1))
        XCTAssertEqual(store.instantNoticeCount(now: at(16, 10, 1)), 0, "もう見られない券まで数えた")
        store.record(payload("p1"), at: at(16, 11))
        XCTAssertEqual(store.instantNoticeCount(now: at(16, 11)), 1)

        // 読み直しても覚えている。一覧に戻れば数える
        let again = PassStore(root: root, defaults: defaults, calendar: calendar) { _, _, _, _ in }
        again.use(userId: "me")
        XCTAssertEqual(again.instantNoticeCount(now: at(16, 11)), 1)
        again.applyResolved(all: [try photo("gone", owner: "a")], now: at(16, 11))
        XCTAssertNil(again.encounters.first?.photoMissing)
        XCTAssertEqual(again.encounters.count, 2, "見られない券を消した")
        // 戻った「gone」と入れ替わりに、一覧に無い「p1」を数えなくなる
        XCTAssertEqual(again.encounters.map(\.photoMissing), [nil, true])
        XCTAssertEqual(again.instantNoticeCount(now: at(16, 11)), 1)
    }

    // MARK: - 自分の乗車券の写真を消した

    /// 🔴 **消した・非公開にした自分の写真を配り続けない。** 選んだ写真は覚えていて、公開に戻せばまた配る。
    /// トランクに入れた1枚も外す
    func testDeletedOwnTicketIsHeldUntilPublishedAgain() async throws {
        let store = makeStore()
        store.update { $0.ticketInTrunk = true }
        store.holdTicket(gone: ["else"], for: "me")
        XCTAssertNotNil(store.payload, "ほかの写真を消しただけで止めた")
        store.holdTicket(gone: ["else", "mine"], for: "me")
        XCTAssertNil(store.payload, "消した写真を配り続けた")
        XCTAssertNil(TrunkTicket.wanted(store.settings), "消した写真をトランクに残した")
        XCTAssertEqual(store.settings.cardPhotoId, "mine")

        // 起動し直しても止めたまま（端末の「消した」印は7日で消えるので、設定の側で覚える）
        let again = PassStore(root: root, defaults: defaults, calendar: calendar) { _, _, _, _ in }
        again.use(userId: "me")
        XCTAssertNil(again.payload)
        again.releaseTicket(published: ["else"], for: "me")
        XCTAssertNil(again.payload)
        again.releaseTicket(published: ["mine"], for: "me")
        XCTAssertEqual(again.payload?.photoId, "mine", "公開に戻しても配らない")

        // 別の写真を選べば配る
        again.holdTicket(gone: ["mine"], for: "me")
        again.update { $0.cardPhotoId = "other" }
        XCTAssertEqual(again.payload?.photoId, "other")
    }

    /// 待っている間に人が替わったら、次の人の乗車券を止めない・戻さない
    func testHoldingTheTicketStaysWithThePerson() async {
        let store = makeStore()
        store.holdTicket(gone: ["mine"], for: "someone")
        store.holdTicket(gone: ["mine"], for: nil)
        XCTAssertNotNil(store.payload)
        store.holdTicket(gone: ["mine"], for: "me")
        store.releaseTicket(published: ["mine"], for: "someone")
        XCTAssertNil(store.payload)
    }

    /// 🔴 **最後に残る予約は、最後に受けた枚数**（2026-11-10）。予約（OS への add）は待つ処理なので、前の予約の
    /// 入れ終わりが遅れると、古い枚数が後から入って残りうる。ここでは2枚目の予約だけ入れ終わりを遅らせて再現する。
    /// 予約は受けた順に1つずつ入れる（`PassStore.announceInstant` の順番待ち）
    func testInstantNoticeKeepsTheLatestCount() async {
        let store = PassStore(root: root, defaults: defaults, calendar: calendar) { [weak self] day, at, count, instant in
            if count == 2 { try? await Task.sleep(nanoseconds: 100_000_000) }
            await MainActor.run { self?.scheduled.append((day, at, count, instant)) }
        }
        store.use(userId: "me")
        store.update {
            $0.enabled = true
            $0.cardPhotoId = "mine"
        }
        store.record(payload("p1"), at: at(16, 10, 0))
        store.record(payload("p2"), at: at(16, 10, 5))
        store.record(payload("p3"), at: at(16, 10, 10))
        await waitForSchedule(3)
        XCTAssertEqual(scheduled.map(\.count), [1, 2, 3], "予約が受けた順に入らない")
        XCTAssertEqual(scheduled.last?.at, at(16, 10, 15))
        XCTAssertEqual(scheduled.last?.count, 3, "古い枚数の予約が後から入って残った")
    }

    /// 🔴 **消した後に、並んでいた古い予約が入らない**（2026-11-10・確かめ役の見直し）。綴じた直後に人を替える・
    /// オフにする・束を開くと、知らせは消される。予約は主スレッドの後の番で入るので、消した後に並んでいた分が
    /// 入って、前の人の枚数・オフの直後・開く前の枚数で1回鳴っていた
    func testQueuedInstantNoticeIsDroppedAfterCancel() async {
        // 人を替える
        let a = makeStore()
        a.record(payload("p1"), at: at(16, 10))
        a.use(userId: "other")
        // オフにする
        let b = makeStore(user: "me2")
        b.record(payload("p2"), at: at(16, 10))
        b.update { $0.enabled = false }
        // 束を開く
        let c = makeStore(user: "me3")
        c.record(payload("p3"), at: at(16, 10))
        c.markOpened(c.encounters.map(\.id))
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertTrue(scheduled.filter(\.instant).isEmpty,
                      "消した後に古い予約が入った: \(scheduled.filter(\.instant).map(\.count))")
        // 消した後に受けた分は、また知らせる
        c.record(payload("p4"), at: at(16, 10, 20))
        await waitForSchedule(1)
        XCTAssertEqual(scheduled.last?.count, 1)
    }

    /// 🔴 夕方の束も、最後に残る予約は最後に受けた枚数（すぐ届く形と同じ順番待ち・2026-12-30）
    func testEveningNoticeKeepsTheLatestCount() async {
        let store = PassStore(root: root, defaults: defaults, calendar: calendar) { [weak self] day, at, count, instant in
            if count == 2 { try? await Task.sleep(nanoseconds: 100_000_000) }
            await MainActor.run { self?.scheduled.append((day, at, count, instant)) }
        }
        store.use(userId: "me")
        store.update {
            $0.enabled = true
            $0.cardPhotoId = "mine"
            $0.delivery = .evening
        }
        store.record(payload("p1"), at: at(16, 10, 0))
        store.record(payload("p2"), at: at(16, 10, 5))
        store.record(payload("p3"), at: at(16, 10, 10))
        await waitForSchedule(3)
        XCTAssertEqual(scheduled.map(\.count), [1, 2, 3], "夕方の予約が受けた順に入らない")
        XCTAssertTrue(scheduled.allSatisfy { !$0.instant })
    }

    /// 🔴 消した後に、並んでいた夕方の予約が入らない（人を替える・オフにする・「すぐ」に替える）。
    /// **束を開いても、夕方の予約は残る**
    func testQueuedEveningNoticeIsDroppedAfterCancel() async throws {
        let a = makeStore(delivery: .evening)
        a.record(payload("p1"), at: at(16, 10))
        a.use(userId: "other")
        let b = makeStore(user: "me2", delivery: .evening)
        b.record(payload("p2"), at: at(16, 10))
        b.update { $0.enabled = false }
        // 「すぐ」に替えるのは、いまより先に届く分だけが対象
        let c = makeStore(user: "me3", delivery: .evening)
        c.record(payload("p3"), at: Date())
        c.update { $0.delivery = .instant }
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertTrue(scheduled.filter { !$0.instant }.isEmpty,
                      "消した後に夕方の予約が入った: \(scheduled.filter { !$0.instant }.map(\.day))")

        scheduled = []
        let d = makeStore(user: "me4", delivery: .evening)
        d.record(payload("p4"), at: at(16, 10))
        d.markOpened(d.encounters.map(\.id))
        await waitForSchedule(1)
        XCTAssertEqual(scheduled.map(\.instant), [false], "束を開いたら夕方の予約まで消えた")
    }

    func testNoticeDate() async {
        let base = at(16, 10)
        XCTAssertEqual(PassExchange.noticeInterval, 15 * 60)
        XCTAssertEqual(PassExchange.noticeDate(now: base, last: nil), base)
        XCTAssertEqual(PassExchange.noticeDate(now: base, last: base.addingTimeInterval(-60)),
                       base.addingTimeInterval(14 * 60))
        XCTAssertEqual(PassExchange.noticeDate(now: base, last: base.addingTimeInterval(-15 * 60)), base)
        XCTAssertEqual(PassExchange.noticeDate(now: base, last: base.addingTimeInterval(300)), base.addingTimeInterval(300))
        XCTAssertEqual(PassExchange.noticeDate(now: base, last: base.addingTimeInterval(15 * 60)),
                       base.addingTimeInterval(15 * 60))
        XCTAssertEqual(PassExchange.noticeDate(now: base, last: base.addingTimeInterval(86_400)), base,
                       "時計を進めて戻した跡で、次の日まで知らせが来ない")
    }

    /// 🔴 **オフにして戻しても、夕方の知らせが来る。** オフの間に「すぐ」へ替えたら、オンにした時に届く
    func testTurningBackOnSchedulesTheEveningAgain() async throws {
        let store = makeStore(delivery: .evening)
        store.record(payload("p1"), at: Date())
        await waitForSchedule(1)
        store.update { $0.enabled = false }
        scheduled = []
        store.update { $0.enabled = true }
        await waitForSchedule(1)
        XCTAssertEqual(scheduled.map(\.count), [1], "オフにして戻すと、夕方の知らせが来ない")
        XCTAssertEqual(scheduled.first?.instant, false)

        store.update { $0.enabled = false }
        store.update { $0.delivery = .instant }
        scheduled = []
        XCTAssertFalse(store.hasDelivered())
        store.update { $0.enabled = true }
        XCTAssertTrue(store.hasDelivered(), "「すぐ」に替えてオンにしても、夕方まで届かない")
        await waitForSchedule(1)
        XCTAssertEqual(scheduled.map(\.instant), [true])
    }

    /// 予約の部品から、券が届く時と同じ瞬間に戻る（別の時間帯の国へ動いた端末でも）
    func testTriggerPartsKeepTheMoment() async throws {
        var paris = Calendar(identifier: .gregorian)
        paris.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        let evening = PassExchange.deliveryDate(for: at(16, 20), delivery: .evening, calendar: paris)
        let parts = PassBundleNotifier.triggerParts(for: evening, calendar: paris)
        XCTAssertEqual(parts.hour, 18)
        XCTAssertEqual(calendar.date(from: parts), evening, "日本に戻った端末で、違う時に鳴る")
    }

    /// 「夕方にまとめて受け取る」を選べば今までどおり 18 時（それまでは帳にもホームにも出ない）
    func testEveningSettingKeepsTheBundle() async throws {
        let store = makeStore(delivery: .evening)
        let before = store.arrivals
        let card = try XCTUnwrap(store.record(payload("p1"), at: at(16, 15, 42)))
        XCTAssertEqual(card.deliverAt, at(16, 18))
        XCTAssertEqual(store.arrivals, before, "夕方の分でホームに届いた合図を出した")
        store.applyResolved(all: [try photo("p1", owner: "a")], now: at(16, 19))
        XCTAssertTrue(store.unopened(blocked: [], now: at(16, 17)).isEmpty, "夕方より前に出た")
        XCTAssertEqual(store.unopened(blocked: [], now: at(16, 19)).count, 1)
    }

    /// 前の版の設定（届き方の欄が無い）は「すぐ」。上げた時に夕方を待っていたカードは、読んだ時点で届いた扱い
    func testUpgradeDefaultsToInstantAndCatchesUp() async throws {
        let old = try JSONDecoder().decode(PassSettings.self, from: Data(
            #"{"enabled":true,"mode":"always","note":"","showsFrom":true}"#.utf8))
        XCTAssertEqual(old.deliveryMode, .instant, "前の版の設定が「すぐ」にならない")

        let store = makeStore(delivery: .evening)
        let now = Date()
        let card = try XCTUnwrap(store.record(payload("p1"), at: now))
        XCTAssertGreaterThan(card.deliverAt, now)
        // 前の版の帳を作る（設定から届き方の欄を消す）
        let url = root.appendingPathComponent(OfflineTripStore.hex("me") + ".json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var settings = try XCTUnwrap(json["settings"] as? [String: Any])
        settings.removeValue(forKey: "delivery")
        json["settings"] = settings
        json.removeValue(forKey: "noticeAt")
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        await waitForSchedule(1)
        scheduled = []

        let upgraded = PassStore(root: root, defaults: defaults, calendar: calendar, schedule: recorder())
        upgraded.use(userId: "me")
        XCTAssertEqual(upgraded.settings.deliveryMode, .instant)
        let moved = try XCTUnwrap(upgraded.encounters.first)
        XCTAssertLessThanOrEqual(moved.deliverAt, Date(), "夕方を待っていたカードが届かない")
        XCTAssertEqual(moved.deliverAt, moved.metHour, "届いた時が時の単位でない")
        await waitForSchedule(1)
        XCTAssertEqual(scheduled.filter(\.instant).count, 1, "届いた扱いにしたのに知らせない")
        XCTAssertTrue(scheduled.filter { !$0.instant }.isEmpty, "夕方の束をまだ予約している")
    }

    /// 夕方から「すぐ」に替えたら、待っていた分をその場で届ける
    func testSwitchingToInstantDeliversWaitingCards() async throws {
        let store = makeStore(delivery: .evening)
        let now = Date()
        store.record(payload("p1"), at: now)
        XCTAssertFalse(store.hasDelivered(now: now))
        store.update { $0.delivery = .instant }
        XCTAssertTrue(store.hasDelivered(now: Date()), "「すぐ」に替えても待たせた")
    }

    /// 説明の文: 「夕方にまとめて届く」とだけ書かない・すぐ届くこと、相手に近くにいたと分かることを書く。
    /// 知らせ（ロック画面）に名前・場所を書かない。
    /// オンにする前の説明からは、知らせの間の点を 2026-12-10 に使い方（`/help/pass`）へ移した
    func testTextsSayInstantAndKeepLockScreenPlain() async {
        let point = PassPrivacyText.introPoints.map(\.text).joined()
        XCTAssertFalse(point.contains("その日の夕方18時に束でまとめて届きます"), "前の「夕方に届く」が残っている")
        // すぐ届くと近くにいたことが相手に分かる点は、設定の要点に残す（細かい点はポリシーの5節）
        XCTAssertTrue(PassPrivacyText.summaryPoints.joined().contains("近くにいたことが分かる"),
                      "すぐ届くと相手に分かることを書いていない")
        // 2026-12-10: 入切の説明はオンにしたときの動きだけ。「15分に1回」は使い方（/help/pass）へ移した
        XCTAssertFalse(point.contains("分に1回まで"), "知らせの間をオンにする前の説明に戻した")
        XCTAssertEqual(PassPrivacyText.eveningDetail, "その日の分を、18時にまとめて受け取ります")
        let body = PassBundleNotifier.instantBody(count: 3)
        XCTAssertTrue(body.contains("3枚"))
        for word in ["のあたり", "時ごろ", "さん"] { XCTAssertFalse(body.contains(word), "知らせに \(word) が出る") }
        XCTAssertNotEqual(PassBundleNotifier.instantIdentifier(day: "2026-10-16"),
                          PassBundleNotifier.identifier(day: "2026-10-16"), "夕方の束と同じ識別子")
    }

    /// 自分の写真（別の端末の自分）は見せない
    func testOwnPhotoFromAnotherDeviceIsHidden() async throws {
        let store = makeStore()
        store.record(payload("p1"), at: at(16, 10))
        store.applyResolved(all: [try photo("p1", owner: "me")], now: at(16, 19))
        XCTAssertTrue(store.book(blocked: [], now: at(16, 19)).isEmpty)
    }

    /// 「旅のあいだ」: 今日の分を覚えていなければ交換しない。覚えた日だけ
    func testTravelingNeedsTodaysAwayMark() async {
        let store = makeStore()
        XCTAssertEqual(store.settings.mode, .traveling)
        XCTAssertFalse(store.exchangeAllowed(isForeground: true, now: at(16, 10)))
        store.noteAway(true, now: at(16, 9))
        XCTAssertTrue(store.exchangeAllowed(isForeground: false, now: at(16, 10)))
        XCTAssertFalse(store.exchangeAllowed(isForeground: false, now: at(17, 10)), "前の日の印で交換した")
        store.update { $0.mode = .always }
        XCTAssertTrue(store.exchangeAllowed(isForeground: false, now: at(17, 10)))
        store.update { $0.cardPhotoId = nil }
        XCTAssertFalse(store.exchangeAllowed(isForeground: true, now: at(17, 10)), "乗車券が無いのに電波を出す")
    }

    func testHomeLocation() async {
        let store = makeStore()
        store.noteHome("京都府京都市")
        XCTAssertEqual(store.homePrefecture, "京都府")
        let again = PassStore(root: root, defaults: defaults, calendar: calendar) { _, _, _, _ in }
        again.use(userId: "me")
        XCTAssertEqual(again.homePrefecture, "京都府", "背景の起動で家が分からない")
    }

    // MARK: - 帳

    private func card(_ n: Int, day: Int, owner: String?, place: String?, showsFrom: Bool = true,
                      lat: Double? = nil, lng: Double? = nil) -> PassEncounter {
        PassEncounter(id: "c\(n)", photoId: "p\(n)", note: "", showsFrom: showsFrom, metHour: at(day, 10 + n % 5),
                      deliverAt: at(day, 18), placeName: place, placeLat: lat, placeLng: lng,
                      number: n, opened: false, ownerId: owner)
    }

    /// 届いた数（帳とホームの引き直しの合図）: 夕方を待つ券は届くまで数えず、届いたら増える。開いても減らない
    func testDeliveredCountGrowsWhenTicketsArrive() async {
        let store = makeStore(delivery: .evening)
        store.record(payload("p1"), at: at(16, 10))
        store.record(payload("p2"), at: at(16, 11))
        XCTAssertEqual(store.deliveredCount(now: at(16, 17)), 0, "届く前の券を数えた")
        XCTAssertEqual(store.deliveredCount(now: at(16, 18)), 2)
        store.markOpened(store.encounters.map(\.id))
        XCTAssertEqual(store.deliveredCount(now: at(16, 18)), 2)
        store.record(payload("p3"), at: at(16, 19))
        XCTAssertEqual(store.deliveredCount(now: at(16, 20)), 2)
        XCTAssertEqual(store.deliveredCount(now: at(17, 18)), 3)
    }

    func testEmptySlotsFillThePage() async {
        XCTAssertEqual(PassBook.emptySlots(for: 0), 9)
        XCTAssertEqual(PassBook.emptySlots(for: 6), 3)
        XCTAssertEqual(PassBook.emptySlots(for: 9), 0)
        XCTAssertEqual(PassBook.emptySlots(for: 10), 8)
    }

    func testSectionsByDayPlaceAndPerson() async {
        let cards = [card(1, day: 15, owner: "a", place: "金沢市"),
                     card(2, day: 16, owner: "b", place: "京都市"),
                     card(3, day: 16, owner: "a", place: "京都市"),
                     card(4, day: 16, owner: "a", place: nil)]
        let bound = PassBook.sections(cards, order: .bound, names: [:], calendar: calendar)
        XCTAssertEqual(bound.map(\.title), ["2026.10.16\u{2002}京都市", "2026.10.15\u{2002}金沢市"])
        XCTAssertEqual(bound[0].cards.map(\.number), [2, 3, 4])

        let place = PassBook.sections(cards, order: .place, names: [:], calendar: calendar)
        XCTAssertEqual(place.map(\.id), ["place-京都市", "place-金沢市", "place-unknown"])

        let person = PassBook.sections(cards, order: .person, names: ["a": "mio.k"], calendar: calendar)
        XCTAssertEqual(person.first?.id, "person-a", "よく会う人が先頭に来ない")
        XCTAssertEqual(person.first?.cards.count, 3)
        XCTAssertTrue(person.first?.title.contains("mio.k") ?? false)
    }

    /// 何度目か: 1枚ずつ数えた答えと同じ（並びがばらばら、番号が飛んだ帳、同じ番号、持ち主の無い券）
    func testMeetingCountsMatchCountingOneByOne() async {
        let cards = [card(9, day: 16, owner: "a", place: nil), card(1, day: 15, owner: "a", place: nil),
                     card(4, day: 16, owner: "b", place: nil), card(6, day: 16, owner: "a", place: nil),
                     card(6, day: 16, owner: "a", place: nil), card(6, day: 16, owner: "b", place: nil),
                     card(7, day: 16, owner: nil, place: nil), card(2, day: 15, owner: nil, place: nil)]
            .enumerated().map { index, card in
                var card = card
                card.id = "c\(index)"
                return card
            }
        let counts = PassBook.meetingCounts(cards)
        for card in cards {
            let expected = card.ownerId.map { owner in
                cards.filter { $0.ownerId == owner && $0.number <= card.number }.count
            } ?? 1
            XCTAssertEqual(counts[card.id], expected, "番号 \(card.number)")
        }
        XCTAssertEqual(counts["c0"], 4)
        XCTAssertEqual(counts["c3"], 3)
        XCTAssertEqual(counts["c6"], 1)
    }

    /// 🔴 **日付と時刻は、受け取った所のもの。** パリで夕方に受けた券が、日本に帰ると次の日の0時と出ていた。
    /// 時差の記録が無い前の券は、今までどおり端末の時間帯で出す
    func testDateStaysWhereTheTicketWasReceived() async throws {
        var paris = Calendar(identifier: .gregorian)
        paris.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        let store = PassStore(root: root, defaults: defaults, calendar: paris) { _, _, _, _ in }
        store.use(userId: "me")
        store.update {
            $0.enabled = true
            $0.cardPhotoId = "mine"
        }
        let evening = try XCTUnwrap(paris.date(from: DateComponents(year: 2026, month: 10, day: 17, hour: 17, minute: 20)))
        let morning = try XCTUnwrap(paris.date(from: DateComponents(year: 2026, month: 10, day: 17, hour: 9)))
        store.record(payload("p1"), at: morning)
        var received = try XCTUnwrap(store.record(payload("p2"), at: evening))
        XCTAssertEqual(PassTicket.dateLabel(received.metHour, calendar: received.metCalendar(calendar)),
                       PassTicket.dateLabel(evening, calendar: paris))
        let sections = PassBook.sections(store.encounters, order: .bound, names: [:], calendar: calendar)
        XCTAssertEqual(sections.map(\.title), ["2026.10.17"], "同じ日に受けた券が、日本の暦で2日に分かれた")

        received.metOffset = nil
        XCTAssertEqual(received.metCalendar(calendar).timeZone, calendar.timeZone)
        XCTAssertEqual(PassBook.sections([received], order: .bound, names: [:], calendar: calendar).map(\.title), ["2026.10.18"])
    }

    /// 都道府県は**相手が出すと決めたものだけ**数える
    func testStatsCountOnlySharedPrefectures() async {
        let cards = [card(1, day: 16, owner: "a", place: "京都市", lat: 35.0, lng: 135.8),
                     card(2, day: 16, owner: "b", place: "京都市", showsFrom: false, lat: 35.0, lng: 135.8),
                     card(3, day: 16, owner: "c", place: "京都市", lat: 35.0, lng: 135.8)]
        let stats = PassBook.stats(cards, prefectures: ["a": "北海道", "b": "沖縄県", "c": "京都府"])
        XCTAssertEqual(stats.cards, 3)
        XCTAssertEqual(stats.prefectures, 2, "出さないと決めた人の都道府県を数えた")
        XCTAssertTrue((1000...1100).contains(stats.farthestKm ?? 0), "\(String(describing: stats.farthestKm))")
    }

    /// 🔴 **「都道府県から」が 0 のときは「—」**（「いちばん遠く」と同じ・2026-11-10）。カードがあるのに 0 と出すと
    /// 「都道府県の人から来ていない」と読める。読み上げは「まだ分かりません」。分かれば数のまま
    func testUnknownPrefecturesShowDash() async {
        let none = PassBook.statItems(PassBook.Stats(cards: 1, prefectures: 0, farthestKm: nil))
        XCTAssertEqual(none.map(\.value), ["1", "—", "—"], "分からない都道府県を 0 と出した")
        XCTAssertEqual(none[1].label, L("都道府県から", "prefectures"))
        XCTAssertEqual(none[1].spoken, L("都道府県はまだ分かりません", "Prefectures not known yet"))
        XCTAssertEqual(none[2].spoken, L("いちばん遠くはまだ分かりません", "Farthest not known yet"))
        let known = PassBook.statItems(PassBook.Stats(cards: 1284, prefectures: 18, farthestKm: 1047))
        XCTAssertEqual(known.map(\.value), ["1,284", "18", "1,047"])
        XCTAssertEqual(known[2].unit, "km")
        XCTAssertNil(known[1].unit)
        // 「発」を自分で書いたカードは居住地を出していない（数えない・`showsFrom` が偽）
        var settings = PassSettings()
        settings.setOrigin(.custom, text: "東京")
        XCTAssertFalse(settings.showsFrom, "自分で書いた発で居住地を出す形になった")
    }

    func testBundleLine() async {
        let two = [card(1, day: 16, owner: "a", place: "京都市"), card(2, day: 16, owner: "b", place: "宇治市"),
                   card(3, day: 16, owner: "c", place: "大津市")]
        let line = PassBook.bundleLine(two)
        XCTAssertTrue(line.contains("京都市") && line.contains("宇治市"), line)
        XCTAssertFalse(line.contains("大津市"), "場所を3つ以上並べた: \(line)")
        XCTAssertTrue(PassBook.bundleLine([card(1, day: 16, owner: "a", place: nil)]).contains("1"))
    }
    // MARK: - 見本の帳を次の起動に残さない（2026-11-13・PR #589 の testCapturesPassBookStatus）

    /// 見本を入れた帳は起動し直しても残る（落ちた形）。見本なしの次の起動が消すと、空の帳（オフ・0 枚）から始まる。
    /// 見本を入れ直す起動では消さない。消すのは見本を入れた人の帳だけ
    func testPreviewSeedIsDiscardedByNextLaunchWithoutSample() async throws {
        // 前の起動（`testCapturesPass`）: 見本を入れる
        let seeded = PassStore(root: root, defaults: defaults, calendar: calendar, schedule: recorder())
        seeded.use(userId: "me")
        seeded.seedPreview(photos: [try photo("c1", owner: "a"), try photo("c2", owner: "b")], now: at(16, 12))
        XCTAssertTrue(seeded.settings.enabled)
        XCTAssertNil(seeded.settings.cardPhotoId, "見本は乗車券を選ばない（帳の頭の行が「乗車券を選ぶまで」になる元）")

        // 別の人の帳は残る
        let other = PassStore(root: root, defaults: defaults, calendar: calendar, schedule: recorder())
        other.use(userId: "you")
        other.update { $0.enabled = true; $0.cardPhotoId = "mine" }

        // 見本を入れ直す起動では消さない
        let again = PassStore(root: root, defaults: defaults, calendar: calendar, schedule: recorder())
        XCTAssertFalse(again.discardPreviewSeed(seeding: true))
        again.use(userId: "me")
        XCTAssertTrue(again.settings.enabled, "見本を入れる起動で前の帳を消した")
        XCTAssertFalse(again.encounters.isEmpty)

        // 次の起動（`testCapturesPassBookStatus`）: 起動の最初に前の人を読み終えていても、見本なしなら消して空から
        let next = PassStore(root: root, defaults: defaults, calendar: calendar, schedule: recorder())
        next.use(userId: "me")
        XCTAssertTrue(next.settings.enabled, "見本の帳が端末に残っていない（落ちた形を再現できていない）")
        XCTAssertTrue(next.discardPreviewSeed(seeding: false), "見本なしの起動が、前の起動の見本の帳を消さない")
        next.use(userId: "me")
        XCTAssertFalse(next.settings.enabled, "見本の帳のオンが残った（帳の頭の行が「オフです」にならない）")
        XCTAssertTrue(next.encounters.isEmpty, "見本のカードが残った（ホームに「届きました」の帯が出る）")
        XCTAssertEqual(PassBookStatus.resolve(.init(enabled: next.settings.enabled,
                                                     ticketChosen: next.settings.cardPhotoId != nil,
                                                     bluetoothPoweredOff: false, bluetoothDenied: false,
                                                     mode: .always, distanceReasonExists: false, awayToday: nil,
                                                     delivery: .instant)), .off)
        // 1回消したら印も消える（同じ人がその後に入れた帳は消さない）
        XCTAssertFalse(next.discardPreviewSeed(seeding: false))

        // ファイルからも消えている。別の人の帳は残る
        let reread = PassStore(root: root, defaults: defaults, calendar: calendar, schedule: recorder())
        reread.use(userId: "me")
        XCTAssertFalse(reread.settings.enabled)
        reread.use(userId: "you")
        XCTAssertTrue(reread.settings.enabled, "見本を入れていない人の帳まで消した")
    }
}
