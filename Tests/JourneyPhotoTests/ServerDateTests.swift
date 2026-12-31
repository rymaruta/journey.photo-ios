import XCTest
@testable import JourneyPhoto

/// サーバーの時刻の読み書きをアプリで1つにした直し（2026-12-10・`ServerDate`）と、
/// 「何分前」を1か所に集めた直し（`RelativeTime`）の試験。どれも値で確かめる
final class ServerDateTests: XCTestCase {

    /// 2026-11-26T09:30:15Z
    private let base: TimeInterval = 1_795_685_415

    // MARK: - 読む

    func testReadsWithAndWithoutFractionalSeconds() throws {
        XCTAssertEqual(try XCTUnwrap(ServerDate.parse("2026-11-26T09:30:15.250Z")).timeIntervalSince1970,
                       base + 0.25, accuracy: 0.0005)
        XCTAssertEqual(try XCTUnwrap(ServerDate.parse("2026-11-26T09:30:15Z")).timeIntervalSince1970,
                       base, accuracy: 0.0005)
        XCTAssertEqual(try XCTUnwrap(ServerDate.parse("2026-11-26T09:30:15.000Z")).timeIntervalSince1970,
                       base, accuracy: 0.0005)
    }

    /// 時差つき（`+09:00`）も同じ時刻に読む
    func testReadsTimeZoneOffsets() throws {
        XCTAssertEqual(try XCTUnwrap(ServerDate.parse("2026-11-26T18:30:15+09:00")).timeIntervalSince1970,
                       base, accuracy: 0.0005)
        XCTAssertEqual(try XCTUnwrap(ServerDate.parse("2026-11-26T18:30:15.500+09:00")).timeIntervalSince1970,
                       base + 0.5, accuracy: 0.0005)
        XCTAssertEqual(try XCTUnwrap(ServerDate.parse("2026-11-26T04:30:15-05:00")).timeIntervalSince1970,
                       base, accuracy: 0.0005)
    }

    /// 壊れた文字は nil（落ちない・ほかの値にしない）
    func testBrokenTextIsNil() {
        for text in ["", "きのう", "not a date", "2026-11-26", "2026-13-40T99:99:99Z", "2026/11/26 09:30:15",
                     "T09:30:15Z"] {
            XCTAssertNil(ServerDate.parse(text), text)
        }
    }

    /// 書く: 既定は秒まで、`fractionalSeconds` でミリ秒まで（UTC の `Z`）。書いたものは読める
    func testWritesAndReadsBack() {
        let date = Date(timeIntervalSince1970: base + 0.25)
        XCTAssertEqual(ServerDate.string(date), "2026-11-26T09:30:15Z")
        XCTAssertEqual(ServerDate.string(date, fractionalSeconds: true), "2026-11-26T09:30:15.250Z")
        XCTAssertEqual(ServerDate.parse(ServerDate.string(date, fractionalSeconds: true))?.timeIntervalSince1970 ?? 0,
                       base + 0.25, accuracy: 0.0005)
    }

    /// 同時に多くの所から読んでも答えは同じ（書式器は1組をロックの中で使う）
    func testConcurrentReadsAgree() {
        ParsedDates.shared.removeAll()
        let texts = (0..<200).map { "2026-11-26T09:\(String(format: "%02d", $0 % 60)):15.\(String(format: "%03d", $0))Z" }
        let results = Locked<[Int: Date?]>([:])
        let base = self.base  // 閉包に試験のクラスを持ち込まない（Swift 6.3・2026-12-31）
        DispatchQueue.concurrentPerform(iterations: texts.count) { i in
            let date = ServerDate.parse(texts[i])
            _ = ServerDate.string(Date(timeIntervalSince1970: base), fractionalSeconds: i.isMultiple(of: 2))
            results.withLock { $0[i] = date }
        }
        let all = results.value
        XCTAssertEqual(all.count, texts.count)
        for i in 0..<texts.count {
            let expected = base - 30 * 60 + Double(i % 60) * 60 + Double(i) / 1000
            XCTAssertEqual((all[i] ?? nil)?.timeIntervalSince1970 ?? 0, expected, accuracy: 0.0005, texts[i])
        }
    }

    // MARK: - 寄せた呼び手も同じ答え（小数秒あり・なし・時差つき・壊れた文字）

    func testCallersShareTheReader() {
        let samples = ["2026-11-26T09:30:15.250Z", "2026-11-26T09:30:15Z", "2026-11-26T18:30:15+09:00", "壊れた値"]
        for text in samples {
            let expected = ServerDate.parse(text)
            XCTAssertEqual(PhotoEditOverlay.timestamp(text), expected, text)
            XCTAssertEqual(FriendWish.date(text), expected, text)
            XCTAssertEqual(DraftLibrary.storyDate(text), expected, text)
        }
        XCTAssertNil(PhotoEditOverlay.timestamp(nil))
        XCTAssertNil(PhotoEditOverlay.timestamp(""))
        XCTAssertNil(FriendWish.date(nil))
    }

    @MainActor
    func testUploadDraftTimesRoundTrip() {
        let date = Date(timeIntervalSince1970: base + 0.25)
        let text = UploadDraftStore.savedAtString(date)
        XCTAssertEqual(text, "2026-11-26T09:30:15.250Z", "ミリ秒まで書く（同じ秒の2つの順が決まらない）")
        XCTAssertEqual(UploadDraftStore.savedDate(text)?.timeIntervalSince1970 ?? 0, base + 0.25, accuracy: 0.0005)
        // 前の版の下書き（ミリ秒なし）も読む
        XCTAssertEqual(UploadDraftStore.savedDate("2026-11-26T09:30:15Z")?.timeIntervalSince1970 ?? 0, base, accuracy: 0.0005)
        XCTAssertNil(UploadDraftStore.savedDate("壊れた値"))
        XCTAssertEqual(DraftLibrary.storyStamp(date), "2026-11-26T09:30:15.250Z")
    }

    /// ハイライトの日付・バッジの日（日付だけの「2026-10-09」も読む）も、小数秒の有無どちらでも同じ
    func testDayLabelsReadBothForms() {
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        // 日本時間では 11/27 0:30
        XCTAssertEqual(HighlightService.dayLabel("2026-11-26T15:30:00.000Z", calendar: tokyo), "11/27")
        XCTAssertEqual(HighlightService.dayLabel("2026-11-26T15:30:00Z", calendar: tokyo), "11/27")
        XCTAssertNil(HighlightService.dayLabel("壊れた値", calendar: tokyo))
        let utc = TimeZone(identifier: "UTC")!
        let fraction = BadgeCatalog.awardDate("2026-10-09T03:00:00.000Z", timeZone: utc)
        XCTAssertNotNil(fraction)
        XCTAssertEqual(BadgeCatalog.awardDate("2026-10-09T03:00:00Z", timeZone: utc), fraction)
        XCTAssertEqual(BadgeCatalog.awardDate("2026-10-09", timeZone: utc), fraction, "日付だけも読む")
        XCTAssertNil(BadgeCatalog.awardDate("壊れた値", timeZone: utc))
    }

    // MARK: - 何分前（境目）

    /// 経った時間の書き方: 59秒・1分・59分・1時間・23時間・24時間
    func testElapsedBoundaries() {
        XCTAssertEqual(RelativeTime.elapsed(0), L("たった今", "just now"))
        XCTAssertEqual(RelativeTime.elapsed(59), L("たった今", "just now"))
        XCTAssertEqual(RelativeTime.elapsed(60), L("1分前", "1m ago"))
        XCTAssertEqual(RelativeTime.elapsed(59 * 60 + 59), L("59分前", "59m ago"))
        XCTAssertEqual(RelativeTime.elapsed(60 * 60), L("1時間前", "1h ago"))
        XCTAssertEqual(RelativeTime.elapsed(24 * 3600 - 1), L("23時間前", "23h ago"))
        XCTAssertEqual(RelativeTime.elapsed(24 * 3600), L("1日前", "1d ago"))
        XCTAssertEqual(RelativeTime.elapsed(-30), L("たった今", "just now"))
    }

    /// 暦で数える `ago` と、経った時間で数える `elapsedAgo` の違い（画面の文は前と同じ）
    func testAgoAndElapsedAgoDifferAcrossMidnight() throws {
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        // 日本時間 11/27 0:30 に見る。投稿は 11/26 23:00（1時間30分前・暦では昨日）
        let now = try XCTUnwrap(ServerDate.parse("2026-11-26T15:30:00Z"))
        let posted = "2026-11-26T14:00:00.000Z"
        XCTAssertEqual(RelativeTime.ago(posted, now: now, calendar: tokyo), L("昨日", "yesterday"))
        XCTAssertEqual(RelativeTime.elapsedAgo(posted, now: now), L("1時間前", "1h ago"))
        // 59秒前・1分前・59分前・1時間前（同じ日・日本時間 11/26 12:30 に見る）
        let noon = try XCTUnwrap(ServerDate.parse("2026-11-26T03:30:00Z"))
        func ago(_ seconds: TimeInterval) -> String? {
            RelativeTime.ago(ServerDate.string(noon.addingTimeInterval(-seconds)), now: noon, calendar: tokyo)
        }
        XCTAssertEqual(ago(59), L("たった今", "just now"))
        XCTAssertEqual(ago(60), L("1分前", "1m ago"))
        XCTAssertEqual(ago(59 * 60), L("59分前", "59m ago"))
        XCTAssertEqual(ago(60 * 60), L("1時間前", "1h ago"))
        // 未来: `ago` は「たった今」、`elapsedAgo` は出さない
        let future = ServerDate.string(now.addingTimeInterval(120))
        XCTAssertEqual(RelativeTime.ago(future, now: now, calendar: tokyo), L("たった今", "just now"))
        XCTAssertNil(RelativeTime.elapsedAgo(future, now: now))
        // 小数秒の無い時刻も、時差つきも同じ答え
        XCTAssertEqual(RelativeTime.elapsedAgo("2026-11-26T23:00:00+09:00", now: now), L("1時間前", "1h ago"))
        XCTAssertNil(RelativeTime.ago("壊れた値", now: now, calendar: tokyo))
    }
}
