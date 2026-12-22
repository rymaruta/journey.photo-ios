import Foundation

/// **その場所・その日の光の時刻**（日の出・日の入り・ゴールデンアワー・ブルーアワー）。
/// 通信しない（座標と日付から計算する）。**Web の `lib/utils/sunTimes.ts` と同じ式・同じ試験の値**。
///
/// 使い道（owner・2026-09-30）: 旅行プランの前日から最終日まで、その日と翌日に予定した撮影スポットの
/// 光の時刻をホームの札に出す（毎日全員にではなく、行く人にだけ）。
///
/// **式（2026-12-20 に精密な式へ替えた）**: 太陽の位置は Meeus『Astronomical Algorithms』25章
/// （NOAA の太陽計算表と同じ）。視赤緯・均時差・地球との距離をその瞬間ごとに出し、時刻はくり返しで詰める。
/// 以前は日の出の方程式（簡略式）の写しで、**すべての時刻が約69秒遅れていた**（0.0008 日の補正を
/// 丸めの外で足していた）うえ、表示で秒を切り捨てていた。国立天文台の暦（2026年・5都市・3,650件）と
/// 分まで合うのは 36.8% → いまは 98.0%（残りは ±1分）。座標は約1km に丸めてある（台帳）。
///
///  - 日の出・日の入り   太陽の上端が地平線。暦と同じ大気差 35′08″・その日の視半径・視差 8.8″
///  - ゴールデンアワー   太陽の中心の高度 +6°〜−4°（Web は「マジックアワー」と呼んでいた。2026-10-03 owner 判断で揃えた）
///  - ブルーアワー       高度 −4°〜−6°
///
/// 表示（`clock`）は分へ**四捨五入**（暦と同じ）。標高は入れない（暦と同じ海抜 0m）。
/// 白夜・極夜で太陽がその高度を通らない日は nil（作り話の時刻を出さない）。
///
/// **方角（2026-10-03・撮影スポットの「光の時刻」）**: 日の出・日の入りの方位角を、北から時計回りの度で持つ
/// （東 90°・南 180°・西 270°）。日の出・日の入り**それぞれの瞬間の**赤緯から球面三角の式で出す。
/// 国立天文台の暦と 0.1° 以内で合う（`SunTimesTests`）。
struct SunTimes: Equatable {
    struct Span: Equatable {
        let start: Date?
        let end: Date?
    }

    let sunrise: Date?
    let sunset: Date?
    let morningBlue: Span
    let morningGolden: Span
    let eveningGolden: Span
    let eveningBlue: Span
    /// 日の出の方位角（度・北から時計回り）。日が昇らない／沈まない日は nil
    var sunriseAzimuth: Double? = nil
    /// 日の入りの方位角（度・北から時計回り）。日が昇らない／沈まない日は nil
    var sunsetAzimuth: Double? = nil

    private static let rad = Double.pi / 180
    private static let j2000 = 2451545.0
    private static let jdUnixEpoch = 2440587.5
    private static let dayMs = 86_400_000.0
    /// TT − UT（秒）。2020年代はおよそ 69 秒。太陽の位置への効きは 0.001° に満たない
    private static let deltaT = 69.0
    /// 日の出・日の入りの大気差（国立天文台の暦と同じ 35′08″）
    private static let refraction = 35.0 / 60 + 8.0 / 3600
    /// 太陽の赤道地平視差（8.794″）。見る場所の高度は地心の高度よりこのぶん低い
    private static let parallax = 8.794 / 3600
    /// 1天文単位での太陽の視半径（度）
    private static let semidiameter1AU = 959.63 / 3600
    /// **日の出・日の入りがあるかどうか**を決める地平線の高さ（太陽の中心・度）＝ −(35′08″＋15′59.6″) ≈ −0.852°。
    /// 白夜・極夜の言い分け（`altitudeRange` と比べる側: `TripLight`・`SpotLight`）は**必ずこの値で比べる**。
    /// `compute` も「その日に日の出・日の入りがあるか」をこの値と南中の赤緯で決めるので、両者は食い違わない
    /// （時刻そのものは、その日の視半径で詰める）。Web の `SUNRISE_ALTITUDE` と同じ値。2026-12-20 までは −0.833° だった
    static let sunriseAltitude = -(refraction + semidiameter1AU)

    private struct Position {
        let decl: Double
        let eqTimeMin: Double
        let semidiameter: Double
    }

    /// 求める高度。`edge` は日の出・日の入り（上端・大気差込み）、`center` は太陽の中心の高度（度）
    private enum Target: Equatable {
        case edge
        case center(Double)
        func altitude(_ p: Position) -> Double {
            switch self {
            case .edge: return -(SunTimes.refraction + p.semidiameter)
            case .center(let a): return a
            }
        }
    }

    /// 剰余を 0 以上に（Web の `((x % 360) + 360) % 360` と同じ）
    private static func mod(_ x: Double, _ m: Double) -> Double {
        let r = x.truncatingRemainder(dividingBy: m)
        return r < 0 ? r + m : r
    }

    /// その瞬間（UT の ms）の太陽の視赤緯（ラジアン）・均時差（分）・視半径（度）。Meeus 25章
    private static func position(_ ms: Double) -> Position {
        let T = (ms / dayMs + jdUnixEpoch + deltaT / 86_400 - j2000) / 36525
        let L0 = mod(280.46646 + T * (36000.76983 + 0.0003032 * T), 360)
        let M = 357.52911 + T * (35999.05029 - 0.0001537 * T)
        let e = 0.016708634 - T * (0.000042037 + 0.0000001267 * T)
        let Mr = M * rad
        let C = sin(Mr) * (1.914602 - T * (0.004817 + 0.000014 * T))
            + sin(2 * Mr) * (0.019993 - 0.000101 * T)
            + sin(3 * Mr) * 0.000289
        let omega = (125.04 - 1934.136 * T) * rad
        let lambda = (L0 + C - 0.00569 - 0.00478 * sin(omega)) * rad
        let eps0 = 23 + (26 + (21.448 - T * (46.815 + T * (0.00059 - T * 0.001813))) / 60) / 60
        let eps = (eps0 + 0.00256 * cos(omega)) * rad
        let decl = asin(sin(eps) * sin(lambda))
        let y = pow(tan(eps / 2), 2)
        let L0r = L0 * rad
        let E = y * sin(2 * L0r) - 2 * e * sin(Mr) + 4 * e * y * sin(Mr) * cos(2 * L0r)
            - 0.5 * y * y * sin(4 * L0r) - 1.25 * e * e * sin(2 * Mr)
        let distance = 1.000001018 * (1 - e * e) / (1 + e * cos(Mr + C * rad))
        return Position(decl: decl, eqTimeMin: 4 * E / rad, semidiameter: semidiameter1AU / distance)
    }

    /// その暦日（"YYYY-MM-DD"）の 00:00 UT（ms）
    private static func dayStart(_ ymd: String) -> Double? {
        guard let (y, m, d) = TakenDay.ymd(ymd) else { return nil }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        guard let day = utc.date(from: DateComponents(year: y, month: m, day: d)) else { return nil }
        return day.timeIntervalSince1970 * 1000
    }

    /// 均時差 `eqTimeMin` のときの、その暦日の南中（UT の ms）
    private static func noon(_ day0: Double, lng: Double, eqTimeMin: Double) -> Double {
        day0 + (720 - 4 * lng - eqTimeMin) * 60_000
    }

    /// その暦日の南中（UT の ms）。均時差をその時刻で取り直して詰める
    private static func transit(_ day0: Double, lng: Double) -> Double {
        var t = noon(day0, lng: lng, eqTimeMin: 0)
        for _ in 0..<3 { t = noon(day0, lng: lng, eqTimeMin: position(t).eqTimeMin) }
        return t
    }

    /// 見る場所での高度（度）を、地心の高度に直す（視差のぶん高い）
    private static func geocentric(_ altitude: Double) -> Double { altitude + parallax * cos(altitude * rad) }

    /// 太陽の中心が地心の高度（度）を通る時角（ラジアン）。通らなければ nil
    private static func hourAngle(_ altitude: Double, lat: Double, decl: Double) -> Double? {
        let phi = lat * rad
        let c = (sin(altitude * rad) - sin(phi) * sin(decl)) / (cos(phi) * cos(decl))
        guard c.isFinite, c >= -1, c <= 1 else { return nil }
        return acos(c)
    }

    /// 太陽がその高度を通る瞬間（UT の ms）と、その瞬間の位置。`side` −1 は朝・+1 は夕。
    ///
    /// **通るかどうかは、その日の南中の赤緯で決める**（`altitudeRange` と同じ赤緯・同じ高さ）。朝と夕で同じ判定なので、
    /// 日の出だけ・日の入りだけが無い日は作らない（白夜・極夜の言い分けが「両方あるか、両方無いか」を前提にしている）。
    /// 通る日は、その時刻の赤緯・均時差で取り直して詰める（1秒より小さく動かなくなるまで・最大 12 回）。
    /// 白夜・極夜の境目で詰める途中に通らなくなったら、南中の赤緯で出した時刻を使う（Web の `crossing` と同じ）
    private static func crossing(_ day0: Double, lat: Double, lng: Double, _ target: Target, _ side: Double) -> (ms: Double, pos: Position)? {
        let noonMs = transit(day0, lng: lng)
        let p0 = position(noonMs)
        let classify: Double
        switch target {
        case .edge: classify = sunriseAltitude
        case .center(let a): classify = a
        }
        guard let w0 = hourAngle(geocentric(classify), lat: lat, decl: p0.decl) else { return nil }
        let first = noon(day0, lng: lng, eqTimeMin: p0.eqTimeMin) + side * (w0 / rad) * 4 * 60_000
        var t = noonMs
        for _ in 0..<12 {
            let p = position(t)
            guard let w = hourAngle(geocentric(target.altitude(p)), lat: lat, decl: p.decl) else {
                return (first, position(first))
            }
            let next = noon(day0, lng: lng, eqTimeMin: p.eqTimeMin) + side * (w / rad) * 4 * 60_000
            let done = abs(next - t) < 1000
            t = next
            if done { break }
        }
        return (t, position(t))
    }

    /// その瞬間の方位角（度・北から時計回り）。朝は東側、夕は西側
    private static func azimuth(_ target: Target, lat: Double, _ p: Position, _ side: Double) -> Double? {
        let phi = lat * rad, h = target.altitude(p) * rad
        let c = (sin(p.decl) - sin(phi) * sin(h)) / (cos(phi) * cos(h))
        guard c.isFinite else { return nil }
        // 時刻がある日は方角も出す。白夜・極夜の境目では c が ±1 をほんの少し越える（真北・真南の近く）。
        // 越えたぶんは端に寄せる（Web の `azimuthAt` と同じ・2026-12-20 のレビュー）
        let a = acos(max(-1, min(1, c))) / rad
        return side < 0 ? a : 360 - a
    }

    /// Web は Date をミリ秒に丸める。秒の端数で分の表示がずれないように同じく丸める
    private static func date(_ ms: Double) -> Date { Date(timeIntervalSince1970: ms.rounded() / 1000) }

    /// その暦日の太陽の高さの幅（度）: 南中の高さと、その反対側（Web の `sunAltitudeRange` と同じ）。
    /// 時刻が出ない理由を言い分けるのに使う（白夜＝いちばん低くても沈まない・終日＝いちばん高くても 6° に届かない）
    static func altitudeRange(_ ymd: String, lat: Double, lng: Double) -> (max: Double, min: Double)? {
        guard lat.isFinite, abs(lat) <= 90, lng.isFinite, let day0 = dayStart(ymd) else { return nil }
        let decl = position(transit(day0, lng: lng)).decl / rad
        // 見る場所からの高さ（視差のぶん低い）。`compute` の「通るか」の判定と同じ物差しにする
        func topo(_ geo: Double) -> Double { geo - parallax * cos(geo * rad) }
        return (topo(90 - abs(lat - decl)), topo(abs(lat + decl) - 90))
    }

    /// 日付が読めない・緯度が範囲外なら nil
    static func compute(_ ymd: String, lat: Double, lng: Double) -> SunTimes? {
        guard lat.isFinite, abs(lat) <= 90, lng.isFinite, let day0 = dayStart(ymd) else { return nil }
        func at(_ altitude: Double, _ side: Double) -> Date? {
            crossing(day0, lat: lat, lng: lng, .center(altitude), side).map { date($0.ms) }
        }
        // 日の出・日の入りの時刻が出る日だけ方角を出す（時刻の無い日に方角だけ言わない）
        let rise = crossing(day0, lat: lat, lng: lng, .edge, -1)
        let set = crossing(day0, lat: lat, lng: lng, .edge, 1)
        return SunTimes(
            sunrise: rise.map { date($0.ms) },
            sunset: set.map { date($0.ms) },
            morningBlue: Span(start: at(-6, -1), end: at(-4, -1)),
            morningGolden: Span(start: at(-4, -1), end: at(6, -1)),
            eveningGolden: Span(start: at(6, 1), end: at(-4, 1)),
            eveningBlue: Span(start: at(-4, 1), end: at(-6, 1)),
            sunriseAzimuth: rise.flatMap { azimuth(.edge, lat: lat, $0.pos, -1) },
            sunsetAzimuth: set.flatMap { azimuth(.edge, lat: lat, $0.pos, 1) }
        )
    }

    /// 国（台帳の `region.country`・日本語表記）→ 時刻帯。**Web の `COUNTRY_TIME_ZONES` と同じ表**。
    /// 無い国は nil——その土地の時計で言えないので時刻を出さない（端末の時計で言うと旅先で読み違える）。
    ///
    /// 2026-10-07 判断: 海外のスポットを大きく増やすので、**時刻帯が1つの国**を足した（15 → 87 か国）。
    /// アメリカ・カナダ・オーストラリア・ブラジル・メキシコ・ロシア・インドネシア・モンゴル・チリ・
    /// エクアドル・ニュージーランドのように**時刻帯が複数ある国は表に入れない**——台帳の行に
    /// `timeZone`（IANA 名）が載る（`timeZone(named:country:)` が先に見る）
    static let countryTimeZones: [String: String] = [
        "日本": "Asia/Tokyo",
        // 欧州
        "フランス": "Europe/Paris",
        "スペイン": "Europe/Madrid",
        "フィンランド": "Europe/Helsinki",
        "イタリア": "Europe/Rome",
        "ドイツ": "Europe/Berlin",
        "チェコ": "Europe/Prague",
        "スイス": "Europe/Zurich",
        "ギリシャ": "Europe/Athens",
        "イギリス": "Europe/London",
        "オランダ": "Europe/Amsterdam",
        "ポルトガル": "Europe/Lisbon",
        "クロアチア": "Europe/Zagreb",
        "バチカン市国": "Europe/Vatican",
        "オーストリア": "Europe/Vienna",
        "アイルランド": "Europe/Dublin",
        "ベルギー": "Europe/Brussels",
        "ルクセンブルク": "Europe/Luxembourg",
        "モナコ": "Europe/Monaco",
        "デンマーク": "Europe/Copenhagen",
        "ノルウェー": "Europe/Oslo",
        "スウェーデン": "Europe/Stockholm",
        "アイスランド": "Atlantic/Reykjavik",
        "エストニア": "Europe/Tallinn",
        "ラトビア": "Europe/Riga",
        "リトアニア": "Europe/Vilnius",
        "ポーランド": "Europe/Warsaw",
        "スロバキア": "Europe/Bratislava",
        "ハンガリー": "Europe/Budapest",
        "スロベニア": "Europe/Ljubljana",
        "ボスニア・ヘルツェゴビナ": "Europe/Sarajevo",
        "セルビア": "Europe/Belgrade",
        "モンテネグロ": "Europe/Podgorica",
        "アルバニア": "Europe/Tirane",
        "北マケドニア": "Europe/Skopje",
        "ルーマニア": "Europe/Bucharest",
        "ブルガリア": "Europe/Sofia",
        "マルタ": "Europe/Malta",
        "ジョージア": "Asia/Tbilisi",
        "アルメニア": "Asia/Yerevan",
        // アジア
        "韓国": "Asia/Seoul",
        "台湾": "Asia/Taipei",
        "中国": "Asia/Shanghai",
        "香港": "Asia/Hong_Kong",
        "マカオ": "Asia/Macau",
        "タイ": "Asia/Bangkok",
        "ベトナム": "Asia/Ho_Chi_Minh",
        "カンボジア": "Asia/Phnom_Penh",
        "ラオス": "Asia/Vientiane",
        "ミャンマー": "Asia/Yangon",
        "マレーシア": "Asia/Kuala_Lumpur",
        "シンガポール": "Asia/Singapore",
        "フィリピン": "Asia/Manila",
        "インド": "Asia/Kolkata",
        "ネパール": "Asia/Kathmandu",
        "ブータン": "Asia/Thimphu",
        "スリランカ": "Asia/Colombo",
        "モルディブ": "Indian/Maldives",
        "ブルネイ": "Asia/Brunei",
        "モーリシャス": "Indian/Mauritius",
        "ウズベキスタン": "Asia/Tashkent",
        // 中東
        "トルコ": "Europe/Istanbul",
        "イスラエル": "Asia/Jerusalem",
        "ヨルダン": "Asia/Amman",
        "アラブ首長国連邦": "Asia/Dubai",
        "カタール": "Asia/Qatar",
        "オマーン": "Asia/Muscat",
        "サウジアラビア": "Asia/Riyadh",
        "イラン": "Asia/Tehran",
        // アフリカ
        "エジプト": "Africa/Cairo",
        "モロッコ": "Africa/Casablanca",
        "チュニジア": "Africa/Tunis",
        "ケニア": "Africa/Nairobi",
        "タンザニア": "Africa/Dar_es_Salaam",
        "エチオピア": "Africa/Addis_Ababa",
        "ナミビア": "Africa/Windhoek",
        "南アフリカ": "Africa/Johannesburg",
        // 米州
        "キューバ": "America/Havana",
        "ジャマイカ": "America/Jamaica",
        "グアテマラ": "America/Guatemala",
        "コスタリカ": "America/Costa_Rica",
        "パナマ": "America/Panama",
        "コロンビア": "America/Bogota",
        "ペルー": "America/Lima",
        "ボリビア": "America/La_Paz",
        "アルゼンチン": "America/Argentina/Buenos_Aires",
        "ウルグアイ": "America/Montevideo",
        // オセアニア
        "フィジー": "Pacific/Fiji",
        "パラオ": "Pacific/Palau",
    ]

    /// 国が無い行は日本
    static func timeZone(forCountry country: String?) -> TimeZone? {
        let key = (country ?? "").trimmingCharacters(in: .whitespaces)
        return countryTimeZones[key.isEmpty ? "日本" : key].flatMap { TimeZone(identifier: $0) }
    }

    /// IANA の時刻帯の名前として読めるときだけ（"America/New_York" など）。
    /// "EST"・"JST"・"+09:00" のような略号・ずれは受けない——`TimeZone(identifier:)` は略号も通すので、
    /// 「地域/都市」の形を先に見る（Web の `isTimeZoneName` と同じ）
    static func timeZone(named name: String?) -> TimeZone? {
        let n = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard n.range(of: #"^[A-Za-z][A-Za-z0-9_+\-]*(/[A-Za-z0-9_+\-]+)+$"#, options: .regularExpression) != nil
        else { return nil }
        return TimeZone(identifier: n)
    }

    /// スポットの時刻帯。**台帳の行の `timeZone`（IANA 名）が読めればそれ**、無ければ国の表
    /// （2026-10-07 判断: アメリカ・カナダ・オーストラリアのように時刻帯が複数ある国は、国から決められない）。
    /// 読めない `timeZone` は国の表に落とす。**Web の `spotTimeZone` と同じ順**
    static func timeZone(named name: String?, country: String?) -> TimeZone? {
        timeZone(named: name) ?? timeZone(forCountry: country)
    }

    /// その時刻帯での "HH:MM"（24時間・分へ**四捨五入**）。nil は nil のまま（画面は行ごと出さない）。
    /// 2026-12-20 から四捨五入（Web の `clockIn` と同じ）。秒を切り捨てると、国立天文台の暦
    /// （分未満を四捨五入）より平均 30 秒早い時刻を言うことになる
    static func clock(_ date: Date?, in zone: TimeZone) -> String? {
        guard let date else { return nil }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        let parts = c.dateComponents([.hour, .minute], from: roundedToMinute(date))
        guard let h = parts.hour, let m = parts.minute else { return nil }
        return String(format: "%02d:%02d", h, m)
    }

    /// 分へ四捨五入した瞬間。**時刻（`clock`）と日付を同じ瞬間から出す**ときに使う
    /// （23:59:30 以降を時刻だけ繰り上げると、日付は今日のまま「00:00」になる・Web の `roundToMinute`）
    static func roundedToMinute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: ((date.timeIntervalSince1970 + 30) / 60).rounded(.down) * 60)
    }

    /// "HH:MM–HH:MM"。どちらかの端が無ければ nil
    static func span(_ s: Span, in zone: TimeZone) -> String? {
        guard let a = clock(s.start, in: zone), let b = clock(s.end, in: zone) else { return nil }
        return "\(a)–\(b)"
    }
}
