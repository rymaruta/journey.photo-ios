import XCTest
@testable import JourneyPhoto

/// 光の時刻（`SunTimes`）。**Web の `lib/utils/__tests__/sunTimes.test.ts` と同じ値**
/// ——同じ場所・同じ日に、Web のスポットの画面とアプリの札が違う時刻を言わない
final class SunTimesTests: XCTestCase {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    private let paris = TimeZone(identifier: "Europe/Paris")!

    /// 国立天文台の暦（東京 2024-09-27）は 05:33・17:31。以前の式は 17:32 と言っていた
    func testTokyoMatchesTheAlmanac() throws {
        let s = try XCTUnwrap(SunTimes.compute("2024-09-27", lat: 35.6581, lng: 139.7414))
        XCTAssertEqual(SunTimes.clock(s.sunrise, in: tokyo), "05:33")
        XCTAssertEqual(SunTimes.clock(s.sunset, in: tokyo), "17:31")
    }

    /// 夕方: ゴールデンアワー（+6°→−4°）→ ブルーアワー（−4°→−6°）の順につながる（銀山温泉）
    func testEveningGoldenThenBlue() throws {
        let s = try XCTUnwrap(SunTimes.compute("2026-10-10", lat: 38.58, lng: 140.53))
        XCTAssertEqual(SunTimes.clock(s.eveningGolden.start, in: tokyo), "16:32")
        XCTAssertEqual(SunTimes.clock(s.sunset, in: tokyo), "17:08")
        XCTAssertEqual(SunTimes.clock(s.eveningGolden.end, in: tokyo), "17:24")
        XCTAssertEqual(s.eveningBlue.start, s.eveningGolden.end)
        XCTAssertEqual(SunTimes.clock(s.eveningBlue.end, in: tokyo), "17:34")
        XCTAssertEqual(SunTimes.clock(s.morningBlue.start, in: tokyo), "05:15")
        XCTAssertEqual(SunTimes.clock(s.sunrise, in: tokyo), "05:42")
        XCTAssertEqual(SunTimes.span(s.eveningGolden, in: tokyo), "16:32–17:24")
    }

    /// 西の経度でも、その暦日の時刻になる（パリの夏至・夏時間）
    func testParisSummerSolstice() throws {
        let s = try XCTUnwrap(SunTimes.compute("2024-06-21", lat: 48.8566, lng: 2.3522))
        XCTAssertEqual(SunTimes.clock(s.sunrise, in: paris), "05:47")
        XCTAssertEqual(SunTimes.clock(s.sunset, in: paris), "21:58")
    }

    /// 白夜で太陽がその高度を通らない日は nil（作り話の時刻を出さない）
    func testMidnightSunHasNoSunset() throws {
        let s = try XCTUnwrap(SunTimes.compute("2024-06-21", lat: 69.65, lng: 18.96))
        XCTAssertNil(s.sunrise)
        XCTAssertNil(s.sunset)
        XCTAssertGreaterThan(try XCTUnwrap(SunTimes.altitudeRange("2024-06-21", lat: 69.65, lng: 18.96)).min, -0.833,
                             "いちばん低くても沈まない＝白夜")
    }

    func testRejectsBadInput() {
        XCTAssertNil(SunTimes.compute("2024/09/27", lat: 35.68, lng: 139.77))
        XCTAssertNil(SunTimes.compute("2024-09-27", lat: 95, lng: 0))
    }

    /// Web の `COUNTRY_TIME_ZONES` と同じ表。国が無い行は日本・知らない国は nil
    func testCountryTimeZones() {
        XCTAssertEqual(SunTimes.timeZone(forCountry: nil)?.identifier, "Asia/Tokyo")
        XCTAssertEqual(SunTimes.timeZone(forCountry: "フランス")?.identifier, "Europe/Paris")
        XCTAssertNil(SunTimes.timeZone(forCountry: "アメリカ"))
        XCTAssertEqual(SunTimes.countryTimeZones.count, 89)
        // 2026-10-07: 時刻帯が1つの国を足した。複数ある国は表に入れない（行の timeZone で決める）
        XCTAssertEqual(SunTimes.timeZone(forCountry: "韓国")?.identifier, "Asia/Seoul")
        XCTAssertEqual(SunTimes.timeZone(forCountry: "ペルー")?.identifier, "America/Lima")
        for c in ["アメリカ", "カナダ", "オーストラリア", "ブラジル", "メキシコ", "ロシア", "インドネシア"] {
            XCTAssertNil(SunTimes.countryTimeZones[c], c)
        }
        for (c, z) in SunTimes.countryTimeZones {
            XCTAssertEqual(SunTimes.timeZone(named: z)?.identifier, z, "\(c) の時刻帯が読めない")
        }
    }

    // MARK: - 台帳の行の timeZone（2026-10-07）。Web の `spotTimeZone.test.ts` と同じ値

    /// 行の timeZone があれば国より先。無ければ国の表。複数の時刻帯の国は決まらない
    func testRowTimeZoneWinsOverCountry() {
        XCTAssertEqual(SunTimes.timeZone(named: "America/New_York", country: "アメリカ")?.identifier, "America/New_York")
        XCTAssertEqual(SunTimes.timeZone(named: "Atlantic/Canary", country: "スペイン")?.identifier, "Atlantic/Canary",
                       "国の表に在る国でも行の時刻帯が勝つ")
        XCTAssertEqual(SunTimes.timeZone(named: " Australia/Sydney ", country: "オーストラリア")?.identifier, "Australia/Sydney")
        XCTAssertEqual(SunTimes.timeZone(named: nil, country: "スペイン")?.identifier, "Europe/Madrid")
        XCTAssertEqual(SunTimes.timeZone(named: nil, country: nil)?.identifier, "Asia/Tokyo")
        XCTAssertNil(SunTimes.timeZone(named: nil, country: "アメリカ"))
    }

    /// 読めない名前（略号・ずれ・綴り違い）は受けず、国の表に落とす
    func testUnreadableRowTimeZoneFallsBackToCountry() {
        for bad in ["EST", "+09:00", "Asia/Tokio", "", "  ", "UTC"] {
            XCTAssertNil(SunTimes.timeZone(named: bad), bad)
            XCTAssertEqual(SunTimes.timeZone(named: bad, country: "フランス")?.identifier, "Europe/Paris", bad)
            XCTAssertNil(SunTimes.timeZone(named: bad, country: "アメリカ"), bad)
        }
    }

    private func riseSet(_ ymd: String, _ lat: Double, _ lng: Double, _ zone: String) throws -> [String?] {
        let s = try XCTUnwrap(SunTimes.compute(ymd, lat: lat, lng: lng))
        let z = try XCTUnwrap(TimeZone(identifier: zone))
        return [SunTimes.clock(s.sunrise, in: z), SunTimes.clock(s.sunset, in: z)]
    }

    /// ニューヨーク: 冬（EST）・夏（EDT）、夏時間の始まり（2026-03-08）の前後で1時間ずれる
    func testNewYorkFollowsDaylightSaving() throws {
        XCTAssertEqual(try riseSet("2026-01-15", 40.7128, -74.006, "America/New_York"), ["07:18", "16:54"])
        XCTAssertEqual(try riseSet("2026-07-15", 40.7128, -74.006, "America/New_York"), ["05:38", "20:26"])
        XCTAssertEqual(try riseSet("2026-03-07", 40.7128, -74.006, "America/New_York"), ["06:20", "17:54"])
        XCTAssertEqual(try riseSet("2026-03-09", 40.7128, -74.006, "America/New_York"), ["07:17", "18:56"])
    }

    /// シドニー: 南半球の夏（AEDT）・冬（AEST）、夏時間の終わり（2026-04-05）の前後で1時間ずれる
    func testSydneyFollowsDaylightSaving() throws {
        XCTAssertEqual(try riseSet("2026-01-15", -33.8688, 151.2093, "Australia/Sydney"), ["05:59", "20:09"])
        XCTAssertEqual(try riseSet("2026-07-15", -33.8688, 151.2093, "Australia/Sydney"), ["06:58", "17:04"])
        XCTAssertEqual(try riseSet("2026-04-04", -33.8688, 151.2093, "Australia/Sydney"), ["07:09", "18:47"])
        XCTAssertEqual(try riseSet("2026-04-06", -33.8688, 151.2093, "Australia/Sydney"), ["06:11", "17:44"])
    }

    private typealias Span = SunTimes.Span

    // MARK: - 精密な式の試験（2026-12-20・Web の sunTimes.test.ts と同じ値）

    /// 国立天文台の暦（暦計算室「各地のこよみ」2026年）。根室・東京・鹿児島の各月1日と15日。
    /// (名前, 緯度, 経度, 日付, 日の出, 日の出の方角, 日の入り, 日の入りの方角)。日本時間・方角は北から時計回り
    private let naoj2026: [(String, Double, Double, String, String, Double, String, Double)] = [
        ("根室", 43.3333, 145.5833, "2026-01-01", "06:50", 121.6, "15:52", 238.5),
        ("根室", 43.3333, 145.5833, "2026-01-15", "06:47", 118.9, "16:07", 241.2),
        ("根室", 43.3333, 145.5833, "2026-02-01", "06:34", 113.1, "16:29", 247.1),
        ("根室", 43.3333, 145.5833, "2026-02-15", "06:16", 106.9, "16:48", 253.3),
        ("根室", 43.3333, 145.5833, "2026-03-01", "05:55", 99.8, "17:06", 260.4),
        ("根室", 43.3333, 145.5833, "2026-03-15", "05:31", 92.3, "17:23", 267.9),
        ("根室", 43.3333, 145.5833, "2026-04-01", "05:00", 83.1, "17:44", 277.1),
        ("根室", 43.3333, 145.5833, "2026-04-15", "04:36", 75.9, "18:00", 284.4),
        ("根室", 43.3333, 145.5833, "2026-05-01", "04:11", 68.4, "18:19", 291.9),
        ("根室", 43.3333, 145.5833, "2026-05-15", "03:54", 62.8, "18:35", 297.4),
        ("根室", 43.3333, 145.5833, "2026-06-01", "03:40", 58.1, "18:51", 302.1),
        ("根室", 43.3333, 145.5833, "2026-06-15", "03:37", 56.1, "19:00", 303.9),
        ("根室", 43.3333, 145.5833, "2026-07-01", "03:41", 56.4, "19:02", 303.6),
        ("根室", 43.3333, 145.5833, "2026-07-15", "03:51", 58.7, "18:56", 301.2),
        ("根室", 43.3333, 145.5833, "2026-08-01", "04:07", 63.8, "18:40", 296),
        ("根室", 43.3333, 145.5833, "2026-08-15", "04:22", 69.5, "18:22", 290.3),
        ("根室", 43.3333, 145.5833, "2026-09-01", "04:41", 77.6, "17:54", 282.1),
        ("根室", 43.3333, 145.5833, "2026-09-15", "04:56", 84.8, "17:29", 274.9),
        ("根室", 43.3333, 145.5833, "2026-10-01", "05:14", 93.4, "17:00", 266.3),
        ("根室", 43.3333, 145.5833, "2026-10-15", "05:31", 100.8, "16:36", 259),
        ("根室", 43.3333, 145.5833, "2026-11-01", "05:52", 109, "16:10", 250.8),
        ("根室", 43.3333, 145.5833, "2026-11-15", "06:10", 114.8, "15:54", 245),
        ("根室", 43.3333, 145.5833, "2026-12-01", "06:29", 119.7, "15:43", 240.2),
        ("根室", 43.3333, 145.5833, "2026-12-15", "06:43", 121.9, "15:43", 238.1),
        ("東京", 35.6581, 139.7414, "2026-01-01", "06:51", 118.1, "16:38", 242),
        ("東京", 35.6581, 139.7414, "2026-01-15", "06:50", 115.7, "16:51", 244.4),
        ("東京", 35.6581, 139.7414, "2026-02-01", "06:41", 110.7, "17:08", 249.5),
        ("東京", 35.6581, 139.7414, "2026-02-15", "06:28", 105.2, "17:22", 255),
        ("東京", 35.6581, 139.7414, "2026-03-01", "06:11", 98.9, "17:36", 261.3),
        ("東京", 35.6581, 139.7414, "2026-03-15", "05:52", 92.2, "17:48", 268.1),
        ("東京", 35.6581, 139.7414, "2026-04-01", "05:28", 84, "18:02", 276.3),
        ("東京", 35.6581, 139.7414, "2026-04-15", "05:09", 77.5, "18:14", 282.8),
        ("東京", 35.6581, 139.7414, "2026-05-01", "04:50", 70.8, "18:27", 289.4),
        ("東京", 35.6581, 139.7414, "2026-05-15", "04:36", 66, "18:39", 294.2),
        ("東京", 35.6581, 139.7414, "2026-06-01", "04:27", 61.9, "18:51", 298.3),
        ("東京", 35.6581, 139.7414, "2026-06-15", "04:25", 60.2, "18:58", 299.9),
        ("東京", 35.6581, 139.7414, "2026-07-01", "04:29", 60.4, "19:01", 299.6),
        ("東京", 35.6581, 139.7414, "2026-07-15", "04:36", 62.4, "18:57", 297.5),
        ("東京", 35.6581, 139.7414, "2026-08-01", "04:49", 66.9, "18:46", 293),
        ("東京", 35.6581, 139.7414, "2026-08-15", "05:00", 71.8, "18:31", 287.9),
        ("東京", 35.6581, 139.7414, "2026-09-01", "05:13", 79, "18:09", 280.7),
        ("東京", 35.6581, 139.7414, "2026-09-15", "05:23", 85.5, "17:49", 274.3),
        ("東京", 35.6581, 139.7414, "2026-10-01", "05:35", 93.1, "17:26", 266.6),
        ("東京", 35.6581, 139.7414, "2026-10-15", "05:47", 99.7, "17:06", 260.1),
        ("東京", 35.6581, 139.7414, "2026-11-01", "06:02", 107.1, "16:46", 252.7),
        ("東京", 35.6581, 139.7414, "2026-11-15", "06:16", 112.2, "16:35", 247.7),
        ("東京", 35.6581, 139.7414, "2026-12-01", "06:32", 116.4, "16:28", 243.5),
        ("東京", 35.6581, 139.7414, "2026-12-15", "06:43", 118.4, "16:29", 241.6),
        ("鹿児島", 31.6, 130.55, "2026-01-01", "07:17", 116.7, "17:25", 243.3),
        ("鹿児島", 31.6, 130.55, "2026-01-15", "07:18", 114.5, "17:37", 245.6),
        ("鹿児島", 31.6, 130.55, "2026-02-01", "07:11", 109.7, "17:52", 250.4),
        ("鹿児島", 31.6, 130.55, "2026-02-15", "07:00", 104.5, "18:04", 255.7),
        ("鹿児島", 31.6, 130.55, "2026-03-01", "06:45", 98.5, "18:16", 261.7),
        ("鹿児島", 31.6, 130.55, "2026-03-15", "06:28", 92.1, "18:26", 268.1),
        ("鹿児島", 31.6, 130.55, "2026-04-01", "06:07", 84.3, "18:37", 275.9),
        ("鹿児島", 31.6, 130.55, "2026-04-15", "05:50", 78.1, "18:46", 282.1),
        ("鹿児島", 31.6, 130.55, "2026-05-01", "05:33", 71.8, "18:57", 288.4),
        ("鹿児島", 31.6, 130.55, "2026-05-15", "05:22", 67.2, "19:07", 292.9),
        ("鹿児島", 31.6, 130.55, "2026-06-01", "05:14", 63.3, "19:18", 296.8),
        ("鹿児島", 31.6, 130.55, "2026-06-15", "05:12", 61.7, "19:24", 298.3),
        ("鹿児島", 31.6, 130.55, "2026-07-01", "05:16", 61.9, "19:27", 298),
        ("鹿児島", 31.6, 130.55, "2026-07-15", "05:23", 63.8, "19:24", 296),
        ("鹿児島", 31.6, 130.55, "2026-08-01", "05:34", 68, "19:14", 291.8),
        ("鹿児島", 31.6, 130.55, "2026-08-15", "05:43", 72.8, "19:02", 287),
        ("鹿児島", 31.6, 130.55, "2026-09-01", "05:53", 79.6, "18:42", 280.2),
        ("鹿児島", 31.6, 130.55, "2026-09-15", "06:01", 85.8, "18:24", 274),
        ("鹿児島", 31.6, 130.55, "2026-10-01", "06:11", 93.1, "18:03", 266.7),
        ("鹿児島", 31.6, 130.55, "2026-10-15", "06:21", 99.3, "17:46", 260.4),
        ("鹿児島", 31.6, 130.55, "2026-11-01", "06:33", 106.3, "17:29", 253.5),
        ("鹿児島", 31.6, 130.55, "2026-11-15", "06:45", 111.2, "17:19", 248.7),
        ("鹿児島", 31.6, 130.55, "2026-12-01", "06:59", 115.2, "17:14", 244.7),
        ("鹿児島", 31.6, 130.55, "2026-12-15", "07:09", 117, "17:16", 243),
    ]

    private func minutes(_ hhmm: String) -> Int {
        (Int(hhmm.prefix(2)) ?? 0) * 60 + (Int(hhmm.suffix(2)) ?? 0)
    }

    /// 144件すべてが1分以内・95% 以上が分まで同じ（以前の式は 36.8%）。方角は 0.1° 以内
    func testMatchesTheNationalAstronomicalObservatoryAlmanac() throws {
        var total = 0, off = 0
        for (name, lat, lng, ymd, rise, riseAz, set, setAz) in naoj2026 {
            let s = try XCTUnwrap(SunTimes.compute(ymd, lat: lat, lng: lng))
            for (ours, want, az, wantAz, label) in [
                (SunTimes.clock(s.sunrise, in: tokyo), rise, s.sunriseAzimuth, riseAz, "日の出"),
                (SunTimes.clock(s.sunset, in: tokyo), set, s.sunsetAzimuth, setAz, "日の入り"),
            ] {
                total += 1
                let got = try XCTUnwrap(ours, "\(name) \(ymd) \(label)")
                if got != want {
                    off += 1
                    XCTAssertEqual(abs(minutes(got) - minutes(want)), 1, "\(name) \(ymd) \(label) \(got)≠\(want)")
                }
                XCTAssertEqual(try XCTUnwrap(az), wantAz, accuracy: 0.1, "\(name) \(ymd) \(label) の方角")
            }
        }
        XCTAssertEqual(total, 144)
        XCTAssertLessThanOrEqual(Double(off) / Double(total), 0.05)
    }

    /// 薄明（太陽の中心が ±6°・−4°）を高精度の天体暦（astropy 8.0・視差込み・大気差なし）と。
    /// (名前, 日付, 緯度, 経度, [朝 −6°, 朝 −4°, 朝 +6°, 夕 +6°, 夕 −4°, 夕 −6°]（UTC）)
    private let astropy: [(String, String, Double, Double, [String])] = [
        ("tokyo", "2024-09-27", 35.6895, 139.6917, ["2024-09-26T20:07:32Z", "2024-09-26T20:17:23Z", "2024-09-26T21:06:45Z", "2024-09-27T07:57:03Z", "2024-09-27T08:46:21Z", "2024-09-27T08:56:12Z"]),
        ("paris", "2024-06-21", 48.8566, 2.3522, ["2024-06-21T03:04:23Z", "2024-06-21T03:21:35Z", "2024-06-21T04:37:05Z", "2024-06-21T19:07:56Z", "2024-06-21T20:23:25Z", "2024-06-21T20:40:37Z"]),
        ("singapore", "2026-03-21", 1.29, 103.85, ["2026-03-20T22:47:54Z", "2026-03-20T22:55:54Z", "2026-03-20T23:35:54Z", "2026-03-21T10:47:46Z", "2026-03-21T11:27:46Z", "2026-03-21T11:35:46Z"]),
        ("capetown", "2026-12-21", -33.92, 18.42, ["2026-12-21T03:02:39Z", "2026-12-21T03:14:07Z", "2026-12-21T04:08:45Z", "2026-12-21T17:19:58Z", "2026-12-21T18:14:37Z", "2026-12-21T18:26:05Z"]),
        ("reykjavik", "2026-09-21", 64.15, -21.94, ["2026-09-21T06:19:41Z", "2026-09-21T06:38:29Z", "2026-09-21T08:10:55Z", "2026-09-21T18:29:18Z", "2026-09-21T20:01:20Z", "2026-09-21T20:20:01Z"]),
        ("honolulu", "2026-06-05", 21.31, -157.86, ["2026-06-05T15:24:01Z", "2026-06-05T15:33:38Z", "2026-06-05T16:20:38Z", "2026-06-06T04:39:30Z", "2026-06-06T05:26:32Z", "2026-06-06T05:36:09Z"]),
        ("ushuaia", "2026-12-21", -54.8, -68.3, ["2026-12-21T06:53:58Z", "2026-12-21T07:18:05Z", "2026-12-21T08:52:40Z", "2026-12-22T00:10:03Z", "2026-12-22T01:44:39Z", "2026-12-22T02:08:46Z"]),
    ]

    func testTwilightMatchesAHighPrecisionEphemeris() throws {
        let iso = ISO8601DateFormatter()
        for (name, ymd, lat, lng, want) in astropy {
            let s = try XCTUnwrap(SunTimes.compute(ymd, lat: lat, lng: lng))
            let ours = [s.morningBlue.start, s.morningBlue.end, s.morningGolden.end,
                        s.eveningGolden.start, s.eveningGolden.end, s.eveningBlue.end]
            for (i, d) in ours.enumerated() {
                let got = try XCTUnwrap(d, "\(name) \(ymd) #\(i)")
                let ref = try XCTUnwrap(iso.date(from: want[i]))
                XCTAssertLessThanOrEqual(abs(got.timeIntervalSince(ref)), 15, "\(name) \(ymd) #\(i)")
            }
        }
    }

    /// 表示は分へ四捨五入（29 秒は切り捨て・30 秒は繰り上げ）
    func testClockRoundsToTheNearestMinute() throws {
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let iso = ISO8601DateFormatter()
        XCTAssertEqual(SunTimes.clock(iso.date(from: "2026-01-01T05:33:29Z"), in: utc), "05:33")
        XCTAssertEqual(SunTimes.clock(iso.date(from: "2026-01-01T05:33:30Z"), in: utc), "05:34")
        XCTAssertEqual(SunTimes.clock(iso.date(from: "2026-01-01T23:59:45Z"), in: utc), "00:00")
    }

    // MARK: - 白夜・極夜の境目（2026-12-20 のレビュー・Web の sunTimes.test.ts と同じ）

    private let polarLats: [Double] = [60, 62, 64, 65, 66, 66.54, 67, 68, 69, 70, 72, 75, 78, 80].flatMap { [$0, -$0] }
    private let polarLngs: [Double] = [25.85, -150]
    private var days2026: [String] {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let f = DateFormatter()
        f.calendar = utc; f.timeZone = utc.timeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        let start = utc.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        return (0..<365).map { f.string(from: utc.date(byAdding: .day, value: $0, to: start)!) }
    }
    private func pairs(_ s: SunTimes) -> [(Double, Date?, Date?)] {
        [(SunTimes.sunriseAltitude, s.sunrise, s.sunset),
         (6, s.morningGolden.end, s.eveningGolden.start),
         (-4, s.morningBlue.end, s.eveningGolden.end),
         (-6, s.morningBlue.start, s.eveningBlue.end)]
    }

    /// 朝と夕は「両方ある」か「両方無い」。時刻があるかどうかは `altitudeRange` とその高さで言い分けた答えと同じ
    func testPolarBoundaryDaysAgreeWithTheAltitudeRange() throws {
        var oneSided: [String] = [], disagree: [String] = []
        for lat in polarLats {
            for lng in polarLngs {
                for ymd in days2026 {
                    let s = try XCTUnwrap(SunTimes.compute(ymd, lat: lat, lng: lng))
                    let r = try XCTUnwrap(SunTimes.altitudeRange(ymd, lat: lat, lng: lng))
                    // 時刻がある日は方角もある（境目で方角だけ抜けない）
                    if (s.sunrise == nil) != (s.sunriseAzimuth == nil) { oneSided.append("\(lat),\(lng) \(ymd) 日の出の方角") }
                    if (s.sunset == nil) != (s.sunsetAzimuth == nil) { oneSided.append("\(lat),\(lng) \(ymd) 日の入りの方角") }
                    for (h, a, b) in pairs(s) {
                        if (a == nil) != (b == nil) { oneSided.append("\(lat),\(lng) \(ymd) \(h)") }
                        let crosses = r.min <= h && r.max > h
                        if crosses != (a != nil) { disagree.append("\(lat),\(lng) \(ymd) \(h)") }
                    }
                }
            }
        }
        XCTAssertEqual(Array(oneSided.prefix(10)), [])
        XCTAssertEqual(Array(disagree.prefix(10)), [])
    }

    /// 日付も同じ丸めた瞬間から出す（23:59:45 は翌日の 00:00）
    func testRoundedInstantGivesTheSameDayAsTheClock() throws {
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let t = SunTimes.roundedToMinute(try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-01-01T23:59:45Z")))
        XCTAssertEqual(SunTimes.clock(t, in: utc), "00:00")
        XCTAssertEqual(SpotLight.ymd(offset: 0, from: t, in: utc), "2026-01-02")
    }
}
