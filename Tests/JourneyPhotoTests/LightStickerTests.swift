import XCTest
import ImageIO
@testable import JourneyPhoto

/// この写真の光の札（`LightSticker`・板 43d・2026-12-21）。
/// 光の時刻は `SunTimes`（国立天文台の暦と分まで合わせた式）。ここで使う日の時刻は `SunTimesTests` と同じ:
/// 東京 2024-09-27 は日の出 05:33・日の入り 17:31（暦と同じ）、パリ 2024-06-21 は日の入り 21:58、
/// 銀山温泉 2026-10-10 は日の入り 17:08・ブルーアワー 17:24–17:34
final class LightStickerTests: XCTestCase {

    private let tokyoSpot = (lat: 35.6581, lng: 139.7414)

    /// その時刻帯の壁時計の瞬間（"2024-09-27 17:19:00"）
    private func at(_ wall: String, _ zone: String = "Asia/Tokyo") throws -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: zone)
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return try XCTUnwrap(f.date(from: wall))
    }

    private func texts(_ wall: String, _ zone: String = "Asia/Tokyo", lat: Double? = nil, lng: Double? = nil) throws -> [String] {
        LightSticker.labels(takenAt: try at(wall, zone), lat: lat ?? tokyoSpot.lat, lng: lng ?? tokyoSpot.lng).map(\.text)
    }

    private var golden: String { L("ゴールデンアワー", "Golden hour") }
    private var blue: String { L("ブルーアワー", "Blue hour") }

    // MARK: - 夕方

    /// 板 43d の例: 日の入り（17:31）の12分前に撮った写真。先に日の入りからの分、次に時間帯の名前
    func testTwelveMinutesBeforeSunsetInTokyo() throws {
        XCTAssertEqual(try texts("2024-09-27 17:19:00"), [L("日の入りの12分前", "12 min before sunset"), golden])
    }

    /// 撮った時刻は分へ切り捨て（写真の撮影時刻の表示 `PhotoMetaLine.stamp` は秒を落とす）、日の入りは四捨五入
    /// （光の時刻の表示と同じ）。17:19:40 の写真は「17:19 に撮影」と出るので、「日の入り 17:31」まで12分
    func testMinutesMatchWhatTheViewerReads() throws {
        XCTAssertEqual(try texts("2024-09-27 17:19:40").first, L("日の入りの12分前", "12 min before sunset"))
        XCTAssertEqual(try texts("2024-09-27 17:18:59").first, L("日の入りの13分前", "13 min before sunset"))
        XCTAssertEqual(PhotoMetaLine.stamp(date: "2024-09-27", exifDateTime: "2024-09-27T17:19:40")?.hasSuffix("17:19"), true,
                       "撮影時刻の表示は秒を切り捨てる（ここが変わったら札の数え方も合わせる）")
    }

    /// 日の入りと同じ分なら「日の入り」。日の入りのあとも、ゴールデンアワーの終わり（−4°）までは名前が付く
    func testAtAndJustAfterSunset() throws {
        XCTAssertEqual(try texts("2024-09-27 17:31:20"), [L("日の入り", "Sunset"), golden])
        XCTAssertEqual(try texts("2024-09-27 17:36:00"), [L("日の入りの5分後", "5 min after sunset"), golden])
    }

    /// ブルーアワー（−4°〜−6°）。東京は 17:46–17:56、銀山温泉 2026-10-10 は 17:24–17:34
    func testBlueHourAfterSunset() throws {
        XCTAssertEqual(try texts("2024-09-27 17:55:00"), [L("日の入りの24分後", "24 min after sunset"), blue])
        XCTAssertEqual(try texts("2026-10-10 17:30:00", lat: 38.58, lng: 140.53),
                       [L("日の入りの22分後", "22 min after sunset"), blue])
    }

    /// 海外は撮った瞬間（UTC）と位置だけで決まる（パリの夏至・夏時間。日の入り 21:58）
    func testParisSummerSolstice() throws {
        XCTAssertEqual(try texts("2024-06-21 21:40:00", "Europe/Paris", lat: 48.8566, lng: 2.3522),
                       [L("日の入りの18分前", "18 min before sunset"), golden])
    }

    // MARK: - 朝

    /// 朝は日の出（05:33）から数える。日の出の前でもゴールデンアワー（−4° から）
    func testMorningCountsFromSunrise() throws {
        XCTAssertEqual(try texts("2024-09-27 05:20:00"), [L("日の出の13分前", "13 min before sunrise"), golden])
        XCTAssertEqual(try texts("2024-09-27 05:33:10"), [L("日の出", "Sunrise"), golden])
        XCTAssertEqual(try texts("2024-09-27 05:41:00"), [L("日の出の8分後", "8 min after sunrise"), golden])
        // 朝のブルーアワー（05:07–05:17）
        XCTAssertEqual(try texts("2024-09-27 05:10:00"), [L("日の出の23分前", "23 min before sunrise"), blue])
    }

    // MARK: - 出さないとき

    /// どの時間帯でもない昼と夜は出さない（トレイは今のまま）
    func testNoLabelsAtMiddayOrNight() throws {
        XCTAssertEqual(try texts("2024-09-27 12:00:00"), [])
        XCTAssertEqual(try texts("2024-09-27 16:30:00"), [], "ゴールデンアワー（16:57 から）の前")
        XCTAssertEqual(try texts("2024-09-27 21:00:00"), [])
        XCTAssertEqual(try texts("2024-09-27 03:00:00"), [])
    }

    /// 日の出、日の入りから60分より離れれば分は言わず、名前だけ（高緯度の夏はゴールデンアワーが長い。
    /// ヘルシンキの夏至は日の入り 22:50、ゴールデンアワーは 21:29 から）
    func testLongGoldenHourDropsTheMinutes() throws {
        let helsinki = (lat: 60.1699, lng: 24.9384)
        XCTAssertEqual(try texts("2024-06-21 21:35:00", "Europe/Helsinki", lat: helsinki.lat, lng: helsinki.lng), [golden])
        XCTAssertEqual(try texts("2024-06-21 21:50:00", "Europe/Helsinki", lat: helsinki.lat, lng: helsinki.lng),
                       [L("日の入りの60分前", "60 min before sunset"), golden])
    }

    /// 白夜と極夜の日も、観光スポットの頁の「おすすめの時間」が名前を出す時間なら名前の札を出す。
    /// 分の札は日の出か日の入りがあるときだけ（作り話の時刻を言わない）。トロムソの白夜の昼と、極夜の昼の暗い間は出さない
    func testPolarDaysFollowTheSpotPage() throws {
        // レイキャビクの夏至: 太陽が −4° まで下がらず、夕のゴールデンアワーが「22:07–（翌朝まで）」。日の入り（翌00:04）まで64分
        XCTAssertEqual(try texts("2024-06-21 23:00:00", "Atlantic/Reykjavik", lat: 64.1466, lng: -21.9426), [golden])
        // ロヴァニエミの12月: 太陽が 6° まで上がらず、ゴールデンアワーが一日中（09:45–14:40）。分は近い方から
        let rovaniemi = (lat: 66.5039, lng: 25.7294)
        XCTAssertEqual(try texts("2024-12-15 11:30:00", "Europe/Helsinki", lat: rovaniemi.lat, lng: rovaniemi.lng),
                       [L("日の出の31分後", "31 min after sunrise"), golden], "日の出 10:59")
        XCTAssertEqual(try texts("2024-12-15 12:40:00", "Europe/Helsinki", lat: rovaniemi.lat, lng: rovaniemi.lng),
                       [L("日の入りの45分前", "45 min before sunset"), golden], "日の入り 13:25")
        // ウトキアグヴィクの極夜: ブルーアワーが昼をまたいで1本（11:56–14:55）。ゴールデンアワーは出さない
        XCTAssertEqual(try texts("2024-12-21 13:30:00", "America/Anchorage", lat: 71.2906, lng: -156.7887), [blue])
        // トロムソ: 白夜の夜はゴールデンアワー（22:35–翌朝）、白夜の昼は無し。極夜の朝はブルーアワー（09:32–10:30）、
        // 極夜の昼（太陽が −4° より上）は頁もゴールデンアワーを出さないので無し
        let tromso = (lat: 69.65, lng: 18.96)
        XCTAssertEqual(try texts("2024-06-21 23:59:00", "Europe/Oslo", lat: tromso.lat, lng: tromso.lng), [golden])
        XCTAssertEqual(try texts("2024-06-21 12:00:00", "Europe/Oslo", lat: tromso.lat, lng: tromso.lng), [])
        XCTAssertEqual(try texts("2024-12-21 10:00:00", "Europe/Oslo", lat: tromso.lat, lng: tromso.lng), [blue])
        XCTAssertEqual(try texts("2024-12-21 12:00:00", "Europe/Oslo", lat: tromso.lat, lng: tromso.lng), [])
    }

    /// 🔴 同じ写真で、頁の「おすすめの時間」と札が食い違わない。頁の時間帯（帯の真ん中）では札も同じ名前を出し、
    /// その名前の行がその日の頁にある
    func testStickerAgreesWithTheSpotPage() throws {
        let places: [(lat: Double, lng: Double, zone: String, days: [String])] = [
            (35.6581, 139.7414, "Asia/Tokyo", ["2024-03-20", "2024-06-21", "2024-12-21"]),
            (64.1466, -21.9426, "Atlantic/Reykjavik", ["2024-06-21", "2024-12-21"]),
            (66.5039, 25.7294, "Europe/Helsinki", ["2024-06-21", "2024-12-15"]),
            (69.65, 18.96, "Europe/Oslo", ["2024-06-21", "2024-12-21"]),
            (71.2906, -156.7887, "America/Anchorage", ["2024-12-21"]),
        ]
        var checked = 0
        for place in places {
            let zone = try XCTUnwrap(TimeZone(identifier: place.zone))
            for ymd in place.days {
                let times = try XCTUnwrap(SunTimes.compute(ymd, lat: place.lat, lng: place.lng))
                let altitude = SunTimes.altitudeRange(ymd, lat: place.lat, lng: place.lng)
                let pageLabels = Set(SpotLight.blocks(times, altitude: altitude, in: zone).flatMap(\.rows).map(\.label))
                for light in SpotLight.lightSpans(times, altitude: altitude) {
                    guard let s = light.span.start, let e = light.span.end else { continue }
                    let middle = s.addingTimeInterval(e.timeIntervalSince(s) / 2)
                    let name = LightSticker.labels(takenAt: middle, lat: place.lat, lng: place.lng).last?.text
                    let expected = light.kind == .golden ? golden : blue
                    XCTAssertEqual(name, expected, "\(place.zone) \(ymd)")
                    XCTAssertTrue(pageLabels.contains(expected), "\(place.zone) \(ymd) の頁に \(expected) が無い")
                    checked += 1
                }
            }
        }
        XCTAssertGreaterThan(checked, 20, "見た帯の数")
    }

    // MARK: - 境目

    /// 帯の始まりは含み、終わりは含まない（次の帯の始まり）。ブルーアワーの終わりで札は消える（東京 2024-09-27）
    func testSpanEdges() throws {
        let t = try XCTUnwrap(SunTimes.compute("2024-09-27", lat: tokyoSpot.lat, lng: tokyoSpot.lng))
        func name(_ d: Date) -> String? { LightSticker.labels(takenAt: d, lat: tokyoSpot.lat, lng: tokyoSpot.lng).last?.text }
        let goldenStart = try XCTUnwrap(t.eveningGolden.start)
        let goldenEnd = try XCTUnwrap(t.eveningGolden.end)
        let blueEnd = try XCTUnwrap(t.eveningBlue.end)
        XCTAssertNil(name(goldenStart.addingTimeInterval(-1)))
        XCTAssertEqual(name(goldenStart), golden)
        XCTAssertEqual(name(goldenEnd.addingTimeInterval(-1)), golden)
        XCTAssertEqual(name(goldenEnd), blue, "ゴールデンアワーの終わりはブルーアワーの始まり")
        XCTAssertEqual(name(blueEnd.addingTimeInterval(-1)), blue)
        XCTAssertNil(name(blueEnd))
    }

    /// 開いた端（「翌朝まで」「前夜から」）は暦日の端まで続く。どちらの端も無い帯は何も含まない
    func testLightSpanContains() {
        let a = Date(timeIntervalSince1970: 1_000_000), b = a.addingTimeInterval(600)
        func span(_ s: Date?, _ e: Date?) -> SpotLight.LightSpan {
            SpotLight.LightSpan(kind: .golden, isMorning: false, span: SunTimes.Span(start: s, end: e), allDay: false)
        }
        XCTAssertFalse(span(nil, nil).contains(a))
        XCTAssertTrue(span(a, nil).contains(b))
        XCTAssertFalse(span(a, nil).contains(a.addingTimeInterval(-1)))
        XCTAssertTrue(span(nil, b).contains(a))
        XCTAssertFalse(span(nil, b).contains(b))
        XCTAssertTrue(span(a, b).contains(a))
        XCTAssertFalse(span(a, b).contains(b))
    }

    /// 手がかりの無い写真（下書きから戻した写真、位置の無い写真、時刻の無い写真）は出さない
    func testNeedsBothTimeAndPlace() throws {
        let taken = try at("2024-09-27 17:19:00")
        let coords = Photo.Coords(lat: tokyoSpot.lat, lng: tokyoSpot.lng)
        XCTAssertEqual(LightSticker.labels(for: nil), [])
        XCTAssertEqual(LightSticker.labels(for: PhotoPlaceHint(exactCoords: nil, takenAt: taken, takenAtIsExact: true)), [])
        XCTAssertEqual(LightSticker.labels(for: PhotoPlaceHint(exactCoords: coords, takenAt: nil, takenAtIsExact: true)), [])
        XCTAssertEqual(LightSticker.labels(for: PhotoPlaceHint(exactCoords: coords, takenAt: taken, takenAtIsExact: true))
                        .map(\.text), [L("日の入りの12分前", "12 min before sunset"), golden])
    }

    /// 🔴 EXIF に時差の無い写真は出さない。端末の時間帯（日本）で読むと、パリで 13:00 に撮った写真が
    /// パリの 06:00 の写真になり、「日の出の13分後」のような嘘を言う
    func testNoLabelsWhenTheTimeZoneOfTheShotIsUnknown() throws {
        let paris = Photo.Coords(lat: 48.8566, lng: 2.3522)
        let readInTokyo = try XCTUnwrap(PhotoPlaceHints.takenAt(dateTimeOriginal: "2024:06:21 13:00:00", offset: nil,
                                                                 fallback: try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))))
        XCTAssertFalse(LightSticker.labels(takenAt: readInTokyo, lat: paris.lat, lng: paris.lng).isEmpty,
                       "読み違えた時刻だと光の札が出てしまう（この試験が何かを見ている確かめ）")
        XCTAssertEqual(LightSticker.labels(for: PhotoPlaceHint(exactCoords: paris, takenAt: readInTokyo)), [])
    }

    /// 時差の印は EXIF の時差が読めたときだけ立つ。写真ライブラリの作成日で埋めた時刻は確かとしない
    func testExactnessComesFromTheOffset() throws {
        func hint(offset: String?) -> PhotoPlaceHint? {
            var exif: [CFString: Any] = [kCGImagePropertyExifDateTimeOriginal: "2024:06:21 13:00:00"]
            if let offset { exif[kCGImagePropertyExifOffsetTimeOriginal] = offset }
            return ImagePreparer.readPlaceHint(from: [kCGImagePropertyExifDictionary: exif])
        }
        XCTAssertEqual(hint(offset: "+02:00")?.takenAtIsExact, true)
        XCTAssertEqual(hint(offset: nil)?.takenAtIsExact, false)
        XCTAssertEqual(hint(offset: "JST")?.takenAtIsExact, false, "読めない時差")
        let bare = ImagePreparer.Prepared(data: Data([1]), fileName: "p.jpg", contentType: "image/jpeg", exif: nil,
                                          coords: nil, takenOn: nil)
        let filled = ImagePreparer.fillingTakenDate(bare, takenAt: Date(timeIntervalSince1970: 1_718_960_000),
                                                    timeZone: try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo")))
        XCTAssertNotNil(filled.placeHint?.takenAt)
        XCTAssertEqual(filled.placeHint?.takenAtIsExact, false, "作成日は保存した時刻のことがある")
    }

    func testRejectsBadCoordinates() throws {
        let taken = try at("2024-09-27 17:19:00")
        XCTAssertEqual(LightSticker.labels(takenAt: taken, lat: 95, lng: 0), [])
        XCTAssertEqual(LightSticker.labels(takenAt: taken, lat: .nan, lng: 139.7), [])
    }

    // MARK: - 言葉と絵

    /// 読み上げは英語を略さない。絵は朝と夕で分ける。言い方の決まり（中黒を使わない、「マジックアワー」と言わない）
    func testSpokenAndSymbols() throws {
        let evening = LightSticker.labels(takenAt: try at("2024-09-27 17:19:00"), lat: tokyoSpot.lat, lng: tokyoSpot.lng)
        XCTAssertEqual(evening.map(\.spoken), [L("日の入りの12分前", "12 minutes before sunset"), golden])
        XCTAssertEqual(evening.map(\.systemImage), ["sunset", "sun.max"])
        let morning = LightSticker.labels(takenAt: try at("2024-09-27 05:10:00"), lat: tokyoSpot.lat, lng: tokyoSpot.lng)
        XCTAssertEqual(morning.map(\.systemImage), ["sunrise", "sun.horizon"])
        for label in evening + morning {
            XCTAssertFalse(label.text.contains("・"), label.text)
            XCTAssertFalse(label.text.contains("マジック"), label.text)
        }
    }

    // MARK: - 札の種類

    /// 光の札は帯の札。文字は直させない（写真から採った値）が、書体と色は打つ画面で直せる。印は 🌅
    func testLightKind() {
        let kind = TextOverlay.Kind.light
        XCTAssertFalse(kind.isEditable)
        XCTAssertTrue(kind.hasTypography)
        XCTAssertFalse(kind.allowsNewlines)
        XCTAssertEqual(kind.forcedStyle, .banner)
        let overlay = TextOverlay(text: "日の入りの12分前", kind: .light)
        XCTAssertEqual(overlay.style, .banner)
        XCTAssertEqual(overlay.ink, .white, "写真の上の字は白")
        XCTAssertEqual(overlay.displayText, "🌅 日の入りの12分前")
        XCTAssertEqual(kind.toolLabel, L("撮った時間帯", "Time of day"))
    }

    /// 下書きを行き来しても光の札のまま（下書きには種類が残る）
    func testLightOverlayRoundTripsThroughDraft() throws {
        let overlay = TextOverlay(text: "ゴールデンアワー", kind: .light)
        let back = try JSONDecoder().decode(TextOverlay.self, from: JSONEncoder().encode(overlay))
        XCTAssertEqual(back, overlay)
        XCTAssertEqual(back.kind, .light)
    }

    /// トレイの格子（投票、撮影地、曲、時刻、日付、タグ）には並べない。光の札は先頭の「この写真の光」からだけ置く
    @MainActor
    func testTrayGridLeavesLightOut() {
        XCTAssertFalse(StickerTray.kinds.contains(.light))
        XCTAssertEqual(StickerTray.kinds, [.place, .song, .time, .date, .hashtag])
    }
}
