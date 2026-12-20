import Foundation

/// 構図を重ねて撮るカメラの上の「**光の残り時間**」の札（頁40 案3・2026-12-19「最高の案」）。
///
/// 「夕方のいい光 あと18分」と細い進み具合の棒、その下に「このあと 17:08 に日の入り、17:36 までブルーアワー」。
///
/// - 光の区切りは観光スポットの座標と時刻帯の `SunTimes`（光の帯 `SpotDayBand`、光の時刻の節と同じ計算）。
///   ゴールデンアワー（太陽の高さ +6°〜−4°）を「いい光」と呼ぶ（板の言葉）。ブルーアワーは −4°〜−6°
/// - 時刻はスポットの時刻帯で、帯と同じ書き方（"6:58"・`SpotShotHours.clockText`）
/// - 札を出すのは、光の時間帯の最中か、次の時間帯が `soonMinutes` 分以内に始まるときだけ。
///   **どちらでもない昼と夜は出さない**（「あと4時間」を撮る画面に出しても役に立たない）
/// - 白夜、極夜で時間帯の端が欠ける日は、その時間帯を数えない（作り話の時刻を出さない）。全部欠ければ出さない
/// - 真鍮の縁が光るのは「いい光」（ゴールデンアワー）の最中だけ（ブルーアワーは光らせない）
/// - 座標や時刻帯の無いカメラ（投稿のシートの入口、時刻帯の決まらない国）は出さない
enum ComposeLight {

    /// 札に要るスポットの場所（座標と、台帳の時刻帯か国）
    struct Place: Equatable {
        let lat: Double
        let lng: Double
        let timeZone: TimeZone
    }

    /// 札の中身
    struct Badge: Equatable {
        /// 「夕方のいい光」「夕方のいい光まで」
        let title: String
        /// 「あと18分」
        let remaining: String
        /// 最中の進み具合（0〜1・経った割合）。始まる前は nil（棒を出さない）
        let progress: Double?
        /// いい光の最中（縁を光らせる）
        let glowing: Bool
        /// 下の一文「このあと 17:08 に日の入り、17:36 までブルーアワー」。言うことが無ければ nil
        let note: String?

        /// 読み上げ（札と一文をつなげる）
        var spoken: String {
            let head = L("\(title) \(remaining)", "\(title), \(remaining)")
            guard let note else { return head }
            return L("\(head)。\(note)", "\(head). \(note)")
        }
    }

    /// 次の時間帯の前に札を出し始める分
    static let soonMinutes = 60

    /// 台帳の行から（時刻帯が決まらなければ nil）
    static func place(lat: Double, lng: Double, timeZone: String?, country: String?) -> Place? {
        guard lat.isFinite, lng.isFinite, abs(lat) <= 90,
              let zone = SunTimes.timeZone(named: timeZone, country: country) else { return nil }
        return Place(lat: lat, lng: lng, timeZone: zone)
    }

    /// その土地の今日の光で、今の札（出さないときは nil）
    static func badge(at place: Place, now: Date) -> Badge? {
        guard let today = SpotLight.ymd(offset: 0, from: now, in: place.timeZone),
              let times = SunTimes.compute(today, lat: place.lat, lng: place.lng) else { return nil }
        return badge(times, now: now, in: place.timeZone)
    }

    private enum Kind { case morningBlue, morningGolden, eveningGolden, eveningBlue }

    private struct Phase {
        let kind: Kind
        let start: Date
        let end: Date
        var isGolden: Bool { kind == .morningGolden || kind == .eveningGolden }
        var name: String {
            switch kind {
            case .morningBlue: return L("朝のブルーアワー", "Morning blue hour")
            case .morningGolden: return L("朝のいい光", "Morning golden light")
            case .eveningGolden: return L("夕方のいい光", "Evening golden light")
            case .eveningBlue: return L("ブルーアワー", "Blue hour")
            }
        }
    }

    /// `SunTimes` から（試験はここを直に呼ぶ）
    static func badge(_ times: SunTimes, now: Date, in zone: TimeZone) -> Badge? {
        let spans: [(Kind, SunTimes.Span)] = [(.morningBlue, times.morningBlue), (.morningGolden, times.morningGolden),
                                              (.eveningGolden, times.eveningGolden), (.eveningBlue, times.eveningBlue)]
        // 端が両方ある時間帯だけ（白夜、極夜で欠けた帯は数えない）
        let phases = spans.compactMap { kind, span -> Phase? in
            guard let s = span.start, let e = span.end, s < e else { return nil }
            return Phase(kind: kind, start: s, end: e)
        }
        if let current = phases.first(where: { $0.start <= now && now < $0.end }) {
            let total = current.end.timeIntervalSince(current.start)
            let progress = min(1, max(0, now.timeIntervalSince(current.start) / total))
            return Badge(title: current.name, remaining: remaining(from: now, to: current.end),
                         progress: progress, glowing: current.isGolden,
                         note: note(after: now, said: current.kind, times: times, in: zone))
        }
        if let next = phases.first(where: { $0.start > now }),
           next.start.timeIntervalSince(now) <= Double(soonMinutes) * 60 {
            return Badge(title: L("\(next.name)まで", "\(next.name) in"), remaining: remaining(from: now, to: next.start),
                         progress: nil, glowing: false,
                         note: note(after: now, said: next.kind, times: times, in: zone))
        }
        return nil
    }

    /// 「あと18分」「あと1時間5分」。分へ切り上げ（「あと0分」を言わない）
    static func remaining(from now: Date, to end: Date) -> String {
        let minutes = max(1, Int((end.timeIntervalSince(now) / 60).rounded(.up)))
        return L("あと\(SpotDayBand.duration(minutes))", "\(SpotDayBand.duration(minutes)) left")
    }

    private static func clock(_ date: Date?, _ zone: TimeZone) -> String? {
        SunTimes.clock(date, in: zone).map(SpotShotHours.clockText)
    }

    /// 下の一文。今より後の出来事を時刻の順に（朝: いい光の始まり、日の出。夕: 日の入り、ブルーアワーの終わり）。
    /// 札が名前で言っている時間帯（`said`）のことは繰り返さない（ブルーアワーの札に「〜までブルーアワー」を足さない）
    private static func note(after now: Date, said: Kind, times: SunTimes, in zone: TimeZone) -> String? {
        var parts: [String] = []
        switch said {
        case .morningBlue, .morningGolden:
            if said != .morningGolden, let start = times.morningGolden.start, start > now, let t = clock(start, zone) {
                parts.append(L("\(t) から朝のいい光", "morning golden light from \(t)"))
            }
            if let rise = times.sunrise, rise > now, let t = clock(rise, zone) {
                parts.append(L("\(t) に日の出", "sunrise at \(t)"))
            }
        case .eveningGolden, .eveningBlue:
            if let set = times.sunset, set > now, let t = clock(set, zone) {
                parts.append(L("\(t) に日の入り", "sunset at \(t)"))
            }
            if said != .eveningBlue, times.eveningBlue.start != nil, let end = times.eveningBlue.end, end > now,
               let t = clock(end, zone) {
                parts.append(L("\(t) までブルーアワー", "blue hour until \(t)"))
            }
        }
        guard !parts.isEmpty else { return nil }
        return L("このあと \(parts.joined(separator: "、"))", "Next: \(parts.joined(separator: ", "))")
    }
}
