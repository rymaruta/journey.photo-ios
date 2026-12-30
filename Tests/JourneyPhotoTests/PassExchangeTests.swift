import XCTest
@testable import JourneyPhoto

/// すれちがい（板「10 すれちがい」・2026-10-16）の、画面と電波を持たない決まり
final class PassExchangeTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }

    private func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: d, hour: h, minute: m))!
    }

    // MARK: - 電波に載せる中身

    func testPayloadRoundTrips() throws {
        let payload = PassExchange.Payload(photoId: "abc-123_XYZ", showsFrom: true, note: "霧の朝が好きです")
        let data = try XCTUnwrap(PassExchange.encode(payload))
        XCTAssertEqual(PassExchange.decode(data), payload)
        let hidden = PassExchange.Payload(photoId: "p1", showsFrom: false, note: "")
        XCTAssertEqual(PassExchange.decode(try XCTUnwrap(PassExchange.encode(hidden))), hidden)
    }

    /// 載せるのは版・印・id・ひとことだけ（id の長さを持つので、ひとことに区切りの字が要らない）
    func testPayloadLayoutIsVersionFlagsIdNote() throws {
        // 版 1（前のアプリが読む特性）
        let data = try XCTUnwrap(PassExchange.encodeV1(.init(photoId: "ab", showsFrom: true, note: "x")))
        XCTAssertEqual([UInt8](data), [1, 1, 2, 0x61, 0x62, 0x78])
    }

    /// 🔴 **相手の端末から来た値は信じない**: 知らない版・長さが合わない・id に使えない字・長すぎるひとこと
    func testDecodeRejectsBrokenOrForeignData() {
        XCTAssertNil(PassExchange.decode(Data([2, 0, 2, 0x61, 0x62])), "知らない版を読んだ")
        XCTAssertNil(PassExchange.decode(Data([1, 0, 9, 0x61, 0x62])), "長さの合わない id を読んだ")
        XCTAssertNil(PassExchange.decode(Data([1, 0, 0, 0x61])), "空の id を読んだ")
        XCTAssertNil(PassExchange.decode(Data([1, 0, 3, 0x2E, 0x2E, 0x2F])), "../ を id として読んだ")
        let long = [UInt8]([1, 0, 1, 0x61]) + Array(String(repeating: "あ", count: 21).utf8)
        XCTAssertNil(PassExchange.decode(Data(long)), "21 字のひとことを読んだ")
        XCTAssertNil(PassExchange.decode(Data()), "空を読んだ")
    }

    func testEncodeRefusesUnsafeIdAndCleansNote() throws {
        XCTAssertNil(PassExchange.encode(.init(photoId: "a/b", showsFrom: true, note: "")))
        XCTAssertNil(PassExchange.encode(.init(photoId: String(repeating: "a", count: 65), showsFrom: true, note: "")))
        let data = try XCTUnwrap(PassExchange.encode(.init(photoId: "p", showsFrom: true,
                                                         note: " 一行目\n二行目" + String(repeating: "あ", count: 30))))
        let note = try XCTUnwrap(PassExchange.decode(data)).note
        XCTAssertFalse(note.contains("\n"), "改行が残った")
        XCTAssertEqual(note.count, PassExchange.noteLimit)
        XCTAssertTrue(note.hasPrefix("一行目 二行目"))
    }

    // MARK: - 届く時刻

    /// 18 時より前ならその日の 18 時、18 時を過ぎたら次の日の 18 時（すぐ届けると「いま近くにいる」が分かる）
    func testDeliveryIsTheEveningOfTheDayOrTheNext() {
        XCTAssertEqual(PassExchange.deliveryDate(for: at(16, 9, 5), calendar: calendar), at(16, 18))
        XCTAssertEqual(PassExchange.deliveryDate(for: at(16, 17, 59), calendar: calendar), at(16, 18))
        XCTAssertEqual(PassExchange.deliveryDate(for: at(16, 18), calendar: calendar), at(17, 18))
        XCTAssertEqual(PassExchange.deliveryDate(for: at(16, 23, 30), calendar: calendar), at(17, 18))
        XCTAssertEqual(PassExchange.deliveryDate(for: at(16, 0, 10), calendar: calendar), at(16, 18))
    }

    /// 時刻は時の単位（分を持たない・出さない）
    func testTimeIsKeptAndShownOnlyByTheHour() {
        XCTAssertEqual(PassExchange.hourStart(at(16, 15, 42), calendar: calendar), at(16, 15))
        let label = PassExchange.timeLabel(at(16, 15, 42), calendar: calendar)
        XCTAssertTrue(label.hasPrefix("2026.10.16\u{2002}"), label)
        XCTAssertFalse(label.contains("42"), "分が出た: \(label)")
        XCTAssertFalse(label.contains(":"), "時刻の書き方で分が出た: \(label)")
    }

    func testDayKey() {
        XCTAssertEqual(PassExchange.dayKey(at(16, 23, 59), calendar: calendar), "2026-10-16")
        XCTAssertEqual(PassExchange.dayKey(at(17, 0), calendar: calendar), "2026-10-17")
    }

    // MARK: - 場所・出身・距離

    /// 場所は 0.1 度（およそ 11km）に丸める——番地の粒度を持たない
    func testPlaceIsCoarsened() {
        let c = PassExchange.coarse(Photo.Coords(lat: 34.99487, lng: 135.78503))
        XCTAssertEqual(c.lat, 35.0, accuracy: 1e-9)
        XCTAssertEqual(c.lng, 135.8, accuracy: 1e-9)
    }

    func testPlaceNamePrefersTheTown() {
        XCTAssertEqual(PassExchange.placeName(locality: "京都市", administrativeArea: "京都府"), "京都市")
        XCTAssertEqual(PassExchange.placeName(locality: " ", administrativeArea: "北海道"), "北海道")
        XCTAssertNil(PassExchange.placeName(locality: nil, administrativeArea: nil))
        XCTAssertNil(PassExchange.placeLabel(nil))
        XCTAssertNil(PassExchange.placeLabel("  "))
    }

    /// 出身は居住地の自由入力から都道府県だけ
    func testHomePrefectureFromFreeText() {
        XCTAssertEqual(PassExchange.homePrefecture("京都府京都市左京区"), "京都府")
        XCTAssertEqual(PassExchange.homePrefecture("福岡"), "福岡県")
        XCTAssertEqual(PassExchange.homePrefecture("北海道"), "北海道")
        XCTAssertNil(PassExchange.homePrefecture("Tokyo, Japan"))
        XCTAssertNil(PassExchange.homePrefecture(nil))
    }

    func testPrefectureOfficesCoverAll47() {
        XCTAssertEqual(PassExchange.prefectureOffices.count, 47)
        XCTAssertEqual(Set(PassExchange.prefectureOffices.keys), Set(RegionList.prefectures))
        for (name, c) in PassExchange.prefectureOffices {
            XCTAssertTrue(RegionList.isInJapan(c), "\(name) の庁の位置が日本の外")
        }
    }

    /// 板「札幌 → 京都 1,047km」のあたり
    func testTravelDistanceAndRoute() throws {
        let kyoto = Photo.Coords(lat: 35.0, lng: 135.8)
        let km = try XCTUnwrap(PassExchange.travelKm(fromPrefecture: "北海道", to: kyoto))
        XCTAssertTrue((1000...1100).contains(km), "\(km)")
        XCTAssertNil(PassExchange.travelKm(fromPrefecture: nil, to: kyoto))
        XCTAssertNil(PassExchange.travelKm(fromPrefecture: "北海道", to: nil))
    }

    func testGroupedNumbers() {
        XCTAssertEqual(PassExchange.grouped(7), "7")
        XCTAssertEqual(PassExchange.grouped(128), "128")
        XCTAssertEqual(PassExchange.grouped(1284), "1,284")
        XCTAssertEqual(PassExchange.grouped(1_000_000), "1,000,000")
        XCTAssertEqual(PassExchange.numberLabel(87), "No.0087")
        XCTAssertEqual(PassExchange.shortNumber(87), "0087")
    }

    // MARK: - いつ交換するか

    func testAwayFromHome() {
        let kyotoHome = "京都府"
        XCTAssertEqual(PassExchange.isAway(current: Photo.Coords(lat: 35.01, lng: 135.76), homePrefecture: kyotoHome), false)
        XCTAssertEqual(PassExchange.isAway(current: Photo.Coords(lat: 43.06, lng: 141.35), homePrefecture: kyotoHome), true)
        XCTAssertNil(PassExchange.isAway(current: nil, homePrefecture: kyotoHome))
        XCTAssertNil(PassExchange.isAway(current: Photo.Coords(lat: 43, lng: 141), homePrefecture: nil))
    }

    /// 🔴 **分からないときは交換しない**（「旅のあいだ」で家からの距離が分からない日）
    func testExchangeRules() {
        XCTAssertTrue(PassExchange.allowsExchange(mode: .always, isForeground: false, awayFromHome: nil))
        XCTAssertTrue(PassExchange.allowsExchange(mode: .foreground, isForeground: true, awayFromHome: nil))
        XCTAssertFalse(PassExchange.allowsExchange(mode: .foreground, isForeground: false, awayFromHome: true))
        XCTAssertTrue(PassExchange.allowsExchange(mode: .traveling, isForeground: false, awayFromHome: true))
        XCTAssertFalse(PassExchange.allowsExchange(mode: .traveling, isForeground: true, awayFromHome: false))
        XCTAssertFalse(PassExchange.allowsExchange(mode: .traveling, isForeground: true, awayFromHome: nil))
    }

    /// 乗車券にできるのは全体に公開している写真だけ（絞った写真は相手の端末で引けない）
    func testOnlyPublicPhotosCanBeCards() throws {
        func photo(_ extra: String) throws -> Photo {
            try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"p","src":"/u/p.jpg"\#(extra)}"#.utf8))
        }
        XCTAssertTrue(PassExchange.isPublicCard(try photo("")))
        XCTAssertTrue(PassExchange.isPublicCard(try photo(#","audience":"""#)))
        XCTAssertFalse(PassExchange.isPublicCard(try photo(#","audience":"followers""#)))
        XCTAssertFalse(PassExchange.isPublicCard(try photo(#","audience":"closeFriends""#)))
        XCTAssertFalse(PassExchange.isPublicCard(try photo(#","published":false"#)))
    }

    // MARK: - めくり・電波

    func testSwipeStep() {
        // きっぷの外で払う（前と同じ: 90pt で次／前）
        func page(_ w: Double) -> PassSpinGesture.Outcome {
            PassSpinGesture.classify(translation: w, predicted: w, duration: 1, onCard: false, reduceMotion: false,
                                     swipeDistance: 90)
        }
        XCTAssertEqual(page(-120), .next)
        XCTAssertEqual(page(120), .previous)
        XCTAssertEqual(page(40), PassSpinGesture.Outcome.none)
    }

    /// 読めた端末には `retryInterval` の間は繋ぎ直さない・同時に繋ぐ数に上限
    func testRadioDoesNotHammerTheSamePeer() {
        let now = Date()
        typealias R = PassPeerLedger.Record
        XCTAssertTrue(PassPeerLedger.isWorthReading(nil, now: now))
        XCTAssertFalse(PassPeerLedger.isWorthReading(R(lastSuccess: now.addingTimeInterval(-60)), now: now))
        XCTAssertTrue(PassPeerLedger.isWorthReading(R(lastSuccess: now.addingTimeInterval(-PassPeerLedger.retryInterval)),
                                                    now: now))
        var ledger = PassPeerLedger()
        for _ in 0..<PassPeerLedger.maxConnections { XCTAssertTrue(ledger.begin(UUID(), now: now)) }
        XCTAssertFalse(ledger.begin(UUID(), now: now))
    }

    /// 🔴 **読めなかった相手を見捨てない**（重ねて受けない探し方では二度と知らされなかった）。
    /// 失敗は上限の回数までは試し直す
    func testRadioRetriesFailedPeersUpToALimit() {
        let now = Date()
        let once = PassPeerLedger.Record(failures: [now.addingTimeInterval(-5)])
        XCTAssertTrue(PassPeerLedger.isWorthReading(once, now: now), "一度読めなかった相手に二度と繋がない")
        let many = PassPeerLedger.Record(failures: Array(repeating: now.addingTimeInterval(-5),
                                                         count: PassPeerLedger.maxFailures))
        XCTAssertFalse(PassPeerLedger.isWorthReading(many, now: now), "読めない相手に繋ぎ続ける")
        let old = PassPeerLedger.Record(failures: Array(repeating: now.addingTimeInterval(-PassPeerLedger.retryInterval - 1),
                                                        count: PassPeerLedger.maxFailures))
        XCTAssertTrue(PassPeerLedger.isWorthReading(old, now: now))
        XCTAssertTrue(PassPeerLedger.pruned([UUID(): old], now: now).isEmpty, "古い記録が残る")
    }

    /// 🔴 **背景では遅らせた処理が走らない**ので、10 秒を過ぎた接続待ちは次の知らせのときに自分で切る。
    /// まだ繋がっていなかった相手には切れた知らせが来ないので、すぐ探し直す
    func testStaleConnectionsAreCut() {
        let now = Date()
        let fresh = UUID(), stale = UUID()
        var ledger = PassPeerLedger()
        XCTAssertTrue(ledger.begin(stale, now: now))
        XCTAssertTrue(ledger.begin(fresh, now: now.addingTimeInterval(9)))
        let step = ledger.sweep(now: now.addingTimeInterval(PassPeerLedger.connectTimeout))
        XCTAssertEqual(step, .init(cut: [stale], rescan: true))
        XCTAssertTrue(ledger.tracks(fresh))
        XCTAssertFalse(ledger.tracks(stale))
        XCTAssertFalse(ledger.connected(stale), "取り消した後に繋がった相手を読み始めた")
    }

    /// 🔴 **枠が一杯で見送った4台目を拾い直す。** 裏では一度知らされた端末は、探し直すまで知らされない。
    /// 探し直すのは見送った後の1回だけ（最近読めた相手では探し直さない）
    func testPeerPassedOverForRoomIsFoundAgain() {
        let now = Date()
        let ids = (0..<4).map { _ in UUID() }
        var ledger = PassPeerLedger()
        for id in ids.prefix(3) {
            XCTAssertTrue(ledger.begin(id, now: now))
            XCTAssertTrue(ledger.connected(id))
        }
        XCTAssertTrue(ledger.wants(ids[3], now: now))
        XCTAssertFalse(ledger.begin(ids[3], now: now))
        XCTAssertEqual(ledger.finished(ids[0], succeeded: true, now: now), .init(cut: [ids[0]], rescan: true),
                       "枠が空いたのに、見送った相手を探し直さない")
        XCTAssertFalse(ledger.wants(ids[0], now: now), "読めた相手にすぐ繋ぎ直す")
        XCTAssertTrue(ledger.begin(ids[3], now: now))
        XCTAssertFalse(ledger.finished(ids[1], succeeded: true, now: now).rescan, "見送っていないのに探し直した")
        // 読めた相手を切った後の知らせでは、何もしない
        XCTAssertEqual(ledger.disconnected(ids[0], now: now), .init())
    }

    /// 🔴 **こちらから切った知らせを、次の接続の失敗と数えない。** 繋がっていた相手は、切れた知らせが来てから探し直す
    func testLateDisconnectDoesNotFailTheNextConnection() {
        let now = Date()
        let id = UUID()
        var ledger = PassPeerLedger()
        for attempt in 1...PassPeerLedger.maxFailures {
            XCTAssertTrue(ledger.wants(id, now: now), "\(attempt)回目を試さない（失敗を多く数えた）")
            XCTAssertTrue(ledger.begin(id, now: now))
            XCTAssertTrue(ledger.connected(id))
            XCTAssertEqual(ledger.finished(id, succeeded: false, now: now), .init(cut: [id], rescan: false),
                           "切れる前に探し直した")
            XCTAssertFalse(ledger.wants(id, now: now), "切れる前に繋ぎ直した")
            XCTAssertEqual(ledger.disconnected(id, now: now), .init(cut: [], rescan: true))
        }
        XCTAssertFalse(ledger.wants(id, now: now), "上限の回数を超えて試した")
    }

    /// 読んでいる途中で相手から切れたら、1回の失敗と数えてすぐ探し直す。切れた知らせが来ない相手は、待つ長さで諦める
    func testDisconnectWhileReadingAndMissingNotice() {
        let now = Date()
        let id = UUID()
        var ledger = PassPeerLedger()
        XCTAssertTrue(ledger.begin(id, now: now))
        XCTAssertTrue(ledger.connected(id))
        XCTAssertEqual(ledger.disconnected(id, now: now), .init(cut: [], rescan: true))
        XCTAssertTrue(ledger.wants(id, now: now))

        XCTAssertTrue(ledger.begin(id, now: now))
        XCTAssertTrue(ledger.connected(id))
        _ = ledger.finished(id, succeeded: false, now: now)
        XCTAssertEqual(ledger.sweep(now: now.addingTimeInterval(1)), .init())
        XCTAssertEqual(ledger.sweep(now: now.addingTimeInterval(PassPeerLedger.connectTimeout)), .init(cut: [], rescan: true),
                       "知らせが来ない相手を待ち続けた")
        XCTAssertFalse(ledger.tracks(id))
    }

    // MARK: - ひとことの形

    /// バイトの上限（送る側・受ける側とも）。字の途中で切らない
    func testNoteByteLimit() throws {
        let emoji = String(repeating: "👨‍👩‍👧", count: 20)
        let clean = PassExchange.cleanNote(emoji)
        XCTAssertLessThanOrEqual(clean.utf8.count, PassExchange.noteByteLimit)
        XCTAssertTrue(clean.allSatisfy { $0 == "👨‍👩‍👧" }, "絵文字の途中で切った")
        let tooBig = [UInt8]([1, 0, 1, 0x61]) + Array(String(repeating: "👍", count: 21).utf8)
        XCTAssertNil(PassExchange.decode(Data(tooBig)))
        let big = [UInt8]([1, 0, 1, 0x61]) + Array(String(repeating: "あ", count: 27).utf8) // 81 バイト
        XCTAssertNil(PassExchange.decode(Data(big)), "80 バイトを超えたひとことを読んだ")
        let ok = PassExchange.Payload(photoId: String(repeating: "a", count: 64), showsFrom: true, note: emoji)
        XCTAssertLessThanOrEqual(try XCTUnwrap(PassExchange.encode(ok)).count, PassExchange.payloadByteLimit)
    }

    /// ZWJ・異体字セレクタは残し、向きの制御・ゼロ幅の空白は落とす。重ね書きの結合文字は上限まで
    func testNoteKeepsEmojiAndDropsTricks() {
        XCTAssertEqual(PassExchange.cleanNote("❤️👨‍👩‍👧"), "❤️👨‍👩‍👧", "ZWJ・異体字セレクタを落とした")
        XCTAssertEqual(PassExchange.cleanNote("a\u{202E}bc\u{200B}d"), "abcd", "向きの制御・ゼロ幅の空白が残った")
        let zalgo = "e" + String(repeating: "\u{0301}", count: 30)
        let clean = PassExchange.cleanNote(zalgo)
        let marks = clean.unicodeScalars.filter { $0.properties.generalCategory == .nonspacingMark }.count
        XCTAssertEqual(marks, PassExchange.marksPerCharacterLimit, "重ね書きの結合文字が残った")
        XCTAssertEqual(PassExchange.cleanNote("é"), "é")
    }

    // MARK: - 説明の文

    /// 🔴 **仕組みが守っていない約束を書かない**（暗号化なし・誰でも読める・ブロックした人にも届きうる）
    func testPrivacyTextMatchesTheMechanism() {
        let all = (PassPrivacyText.summaryPoints + PassPrivacyText.introPoints.map(\.text))
            .joined(separator: "\n")
        for banned in ["いま近くに誰がいるか", "誰にも分かりません", "ブロックした人のカードは届きません。",
                       "who is nearby right now", "No one can tell"] {
            XCTAssertFalse(all.contains(banned), "守れない約束が残っている: \(banned)")
        }
        // 設定の要点とオンにする前の説明に、守っている事実を書く（2026-12-10 に設定の札の長い文はポリシーの5節へ移した）
        XCTAssertTrue(all.contains(L("暗号化していません", "Nothing is encrypted")))
        XCTAssertTrue(all.contains(L("ブロックした人にも", "people you blocked")))
        XCTAssertTrue(all.contains(L("乗車券の写真、ひとこと、区間は、近くの Bluetooth 機器なら誰でも読めます",
                                     "Any Bluetooth device nearby can read your ticket photo, note and route")))
    }
}
