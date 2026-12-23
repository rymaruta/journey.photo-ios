import Foundation

/// 観光スポットの頁の「**着く頃の光**」（頁40 案2・2026-12-19「最高の案」）。
///
/// 「経路」の札の下に車での所要時間（「車 1時間12分」）を、今日の光の帯の下に
/// 「いま出ると 16:42 に着きます」「日の入りの26分前。夕焼けの光に間に合います」を出す。
///
/// - 所要時間は Apple の到着見込み（`MKDirections.calculateETA`・今いる場所 → スポット・車）。
///   こちらで速さを仮定した数は作らない（`TripTravel` と同じ考え）
/// - 光の区切りは今日の光の帯（`SpotDayBand`。`SunTimes` の計算をそのまま使う）。時刻はスポットの時刻帯
/// - **作り話の時刻を出さない。** 次のときは行ごと出さない（nil）:
///   所要時間が無い（位置の許可が無い・取れない・見込みが返らない・時間切れ）、帯が作れない日（白夜、極夜）、
///   今が今日の外、**今日の光がもう終わった夜**、着くのが明日になる
/// - 位置の許可は新しく求めない（`CurrentLocation.locateIfAllowed`）。遠すぎる所（`TripTravel.longKm` 以上）は聞かない
enum SpotArrival {

    /// 帯の下の2行
    struct Line: Equatable {
        /// 着く時刻 "16:42"（帯の時刻と同じ書き方）
        let time: String
        /// 1行目「いま出ると 16:42 に着きます」
        let headline: String
        /// 2行目「日の入りの26分前。夕焼けの光に間に合います」
        let detail: String
        /// 着く時刻の、その土地の今日の0時からの分（帯の上の印の位置）
        let minute: Int

        /// 読み上げ（2行をつなげる）
        var spoken: String { L("\(headline)。\(detail)", "\(headline). \(detail)") }
    }

    /// 秒を分へ（四捨五入・1分より短ければ1分）
    static func minutes(_ seconds: Int) -> Int { max(1, Int((Double(seconds) / 60).rounded())) }

    /// 「経路」の札の下の字「車 1時間12分」。所要時間が無ければ nil
    static func driveText(_ seconds: Int?) -> String? {
        guard let seconds, seconds > 0 else { return nil }
        return L("車 \(SpotDayBand.duration(minutes(seconds)))", "Drive \(SpotDayBand.duration(minutes(seconds)))")
    }

    /// 「経路」の読み上げに足す値「車で1時間12分」
    static func driveSpoken(_ seconds: Int?) -> String? {
        guard let seconds, seconds > 0 else { return nil }
        return L("車で\(SpotDayBand.duration(minutes(seconds)))", "\(SpotDayBand.duration(minutes(seconds))) by car")
    }

    /// Apple の地図に聞いてよい距離か（国をまたぐような遠い所は返らないので聞かない）
    static func asksDrive(from origin: Photo.Coords, to spot: Photo.Coords) -> Bool {
        TravelDistance.kilometers(from: origin, to: spot) < TripTravel.longKm
    }

    /// 帯の下の2行。出さない日は nil（型の注記）
    static func line(band: SpotDayBand, now: Date, travelSeconds: Int?) -> Line? {
        guard let travelSeconds, travelSeconds > 0,
              let nowMinute = band.minute(of: now),
              let lastLight = band.phases.last, band.phases.count == 4,
              nowMinute < lastLight.end else { return nil }
        // 着く時刻は分へ四捨五入した瞬間から（時刻の字と帯の位置を同じ瞬間から出す）
        let arrival = SunTimes.roundedToMinute(now.addingTimeInterval(TimeInterval(travelSeconds)))
        let minute = Int((arrival.timeIntervalSince(band.dayStart) / 60).rounded())
        // 着くのが明日になるときは言わない（「1:10 に着きます」が今日のことに読める）
        guard (0..<1440).contains(minute) else { return nil }
        let time = band.clock(minute)
        return Line(time: time,
                    headline: headline(time),
                    detail: detail(band: band, minute: minute),
                    minute: minute)
    }

    /// 1行目。経路の画面が、帯の無い夜や明日に着くときの時刻にも使う（`SpotRoute.arrival`）
    static func headline(_ time: String) -> String {
        L("いま出ると \(time) に着きます", "Leave now and arrive at \(time)")
    }

    /// 2行目。着く時刻と、日の出・日の入り・光の時間帯との前後
    static func detail(band: SpotDayBand, minute m: Int) -> String {
        let morningBlue = band.phases[0], morningGolden = band.phases[1]
        let eveningGolden = band.phases[2], eveningBlue = band.phases[3]
        // 朝のゴールデンアワーが終わるまでは日の出から、そのあとは日の入りから数える
        if m < morningGolden.end {
            let ref = sunrise(band, m)
            if m < morningBlue.start {
                return L("\(ref)。朝のブルーアワーから撮れます", "\(ref). You can shoot from the morning blue hour")
            }
            if m < morningGolden.start {
                return L("\(ref)。朝のブルーアワーに間に合います", "\(ref). In time for the morning blue hour")
            }
            return L("\(ref)。朝焼けの光に間に合います", "\(ref). In time for the morning glow")
        }
        let ref = sunset(band, m)
        if m < eveningGolden.start {
            let from = band.clock(eveningGolden.start)
            return L("\(ref)。夕焼けの光は \(from) から", "\(ref). The evening glow starts at \(from)")
        }
        if m < eveningGolden.end {
            if m <= band.sunset {
                return L("\(ref)。夕焼けの光に間に合います", "\(ref). In time for the evening glow")
            }
            return L("\(ref)。夕焼けの光の終わりに間に合います", "\(ref). In time for the end of the evening glow")
        }
        if m < eveningBlue.end {
            return L("\(ref)。ブルーアワーに間に合います", "\(ref). In time for the blue hour")
        }
        return L("\(ref)。今日の光には間に合いません", "\(ref). Too late for today's light")
    }

    /// 「日の出の1時間20分前」「日の出の頃」「日の出の12分後」
    private static func sunrise(_ band: SpotDayBand, _ m: Int) -> String {
        let d = m - band.sunrise
        if d == 0 { return L("日の出の頃", "Around sunrise") }
        let span = SpotDayBand.duration(abs(d))
        return d < 0 ? L("日の出の\(span)前", "\(span) before sunrise") : L("日の出の\(span)後", "\(span) after sunrise")
    }

    /// 「日の入りの26分前」「日の入りの頃」「日の入りの8分後」
    private static func sunset(_ band: SpotDayBand, _ m: Int) -> String {
        let d = m - band.sunset
        if d == 0 { return L("日の入りの頃", "Around sunset") }
        let span = SpotDayBand.duration(abs(d))
        return d < 0 ? L("日の入りの\(span)前", "\(span) before sunset") : L("日の入りの\(span)後", "\(span) after sunset")
    }

    // MARK: - 聞いた所要時間の控え

    /// 同じスポット・ほぼ同じ所（約1km の升目）から10分以内に聞いた答えは使い回す
    /// （頁を行き来するたびに Apple の地図に聞き直さない。アプリを開いている間だけ・端末にも残さない）。
    /// 頁の「車 1時間12分」（`DriveMemo`）と、経路の画面の時間と道すじ（`SpotRouteModel`）で同じ決まり
    struct OriginMemo<Value> {
        static var lifetime: TimeInterval { 10 * 60 }

        private struct Entry {
            let value: Value
            let at: Date
        }

        private var entries: [String: Entry] = [:]

        /// 鍵: スポット＋出発の升目（小数2桁≒1km。位置そのものも km 級でしか取っていない）
        static func key(slug: String, origin: Photo.Coords) -> String {
            "\(slug)|\(Int((origin.lat * 100).rounded()))|\(Int((origin.lng * 100).rounded()))"
        }

        /// 控えと、聞いた時刻
        func entry(slug: String, origin: Photo.Coords, now: Date) -> (value: Value, at: Date)? {
            guard let e = entries[Self.key(slug: slug, origin: origin)],
                  now.timeIntervalSince(e.at) >= 0, now.timeIntervalSince(e.at) < Self.lifetime else { return nil }
            return (e.value, e.at)
        }

        func value(slug: String, origin: Photo.Coords, now: Date) -> Value? {
            entry(slug: slug, origin: origin, now: now)?.value
        }

        /// - Parameter at: 聞いた時刻。同じ画面で後から足した答えは、初めに聞いた時刻のまま入れる（10分を延ばさない）
        mutating func store(_ value: Value, slug: String, origin: Photo.Coords, at: Date) {
            // 古いものは捨てる（溜めない）
            entries = entries.filter { at.timeIntervalSince($0.value.at) < Self.lifetime }
            entries[Self.key(slug: slug, origin: origin)] = Entry(value: value, at: at)
        }
    }

    typealias DriveMemo = OriginMemo<Int>
}
