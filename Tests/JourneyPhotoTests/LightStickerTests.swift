import XCTest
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

    /// 分は時刻の表示と同じく四捨五入してから引く（17:18:40 は 17:19 の写真。暦の「17:31」と食い違わない）
    func testMinutesAreRoundedLikeTheClock() throws {
        XCTAssertEqual(try texts("2024-09-27 17:18:40").first, L("日の入りの12分前", "12 min before sunset"))
        XCTAssertEqual(try texts("2024-09-27 17:18:29").first, L("日の入りの13分前", "13 min before sunset"))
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

    /// 白夜と極夜（日の出か日の入りが無い日）は出さない。作り話の光を言わない（トロムソ）
    func testPolarDaysHaveNoLabels() throws {
        for wall in ["2024-06-21 12:00:00", "2024-06-21 23:59:00", "2024-12-21 12:00:00", "2024-12-21 09:00:00"] {
            XCTAssertEqual(try texts(wall, "Europe/Oslo", lat: 69.65, lng: 18.96), [], wall)
        }
    }

    /// 手がかりの無い写真（下書きから戻した写真、位置の無い写真、時刻の無い写真）は出さない
    func testNeedsBothTimeAndPlace() throws {
        let taken = try at("2024-09-27 17:19:00")
        let coords = Photo.Coords(lat: tokyoSpot.lat, lng: tokyoSpot.lng)
        XCTAssertEqual(LightSticker.labels(for: nil), [])
        XCTAssertEqual(LightSticker.labels(for: PhotoPlaceHint(exactCoords: nil, takenAt: taken)), [])
        XCTAssertEqual(LightSticker.labels(for: PhotoPlaceHint(exactCoords: coords, takenAt: nil)), [])
        XCTAssertEqual(LightSticker.labels(for: PhotoPlaceHint(exactCoords: coords, takenAt: taken)).map(\.text),
                       [L("日の入りの12分前", "12 min before sunset"), golden])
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
        XCTAssertEqual(kind.toolLabel, L("この写真の光", "Light in this photo"))
    }

    /// 下書きを行き来しても光の札のまま（下書きには種類が残る）
    func testLightOverlayRoundTripsThroughDraft() throws {
        let overlay = TextOverlay(text: "ゴールデンアワー", kind: .light)
        let back = try JSONDecoder().decode(TextOverlay.self, from: JSONEncoder().encode(overlay))
        XCTAssertEqual(back, overlay)
        XCTAssertEqual(back.kind, .light)
    }

    /// トレイの格子（投票、撮影地、曲、時刻、日付、タグ）には並べない。光の札は先頭の「この写真の光」からだけ置く
    func testTrayGridLeavesLightOut() {
        XCTAssertFalse(StickerTray.kinds.contains(.light))
        XCTAssertEqual(StickerTray.kinds, [.place, .song, .time, .date, .hashtag])
    }
}
