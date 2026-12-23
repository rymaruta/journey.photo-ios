import Foundation

/// 「経路の画面」（2026-12-23 owner「経路を押すと現在地からそこの観光スポットまでの経路や時間わかるといいよね」）の、
/// 画面を持たない決まり。今いる場所から行き先までの時間、着く時刻、道すじを出し、案内だけを Apple のマップに渡す。
///
/// - 数は Apple の地図が返したものだけ。こちらで速さを仮定した数は作らない（`TripTravel` と同じ考え）
/// - 着く時刻と光の一言は、観光スポットの頁と同じ `SpotArrival.line` と `SpotDayBand`
/// - 出発点は MapKit が端末から取る（`TravelEstimator.Origin.here`）。ここで使う位置（km 級）は、
///   近いか遠いかを決めるのと、直線の距離だけ
///
/// 画面は `Features/Common/SpotRouteView.swift`、問い合わせの順は `SpotRouteModel.swift`
enum SpotRoute {

    typealias Mode = TripTravel.Mode
    typealias Answer = TravelEstimator.Answer

    /// 行き先
    struct Target: Equatable {
        let name: String
        let coords: Photo.Coords
        /// 国と IANA の時刻帯の名前。分からなければ nil（時刻帯は `SpotRoute.zone` が決める。国が無くても日本と決めない）
        var country: String? = nil
        var timeZone: String? = nil
        /// 観光スポットの鍵（頁の「車 1時間12分」と時間をそろえる・`SpotDirections.noteDrive`）
        var slug: String? = nil

        /// 控えの鍵
        var key: String { slug ?? "\(name)|\(coords.lat)|\(coords.lng)" }

        /// 国が分かっているか（撮影地、地図で押した地点、端末に保存した日程の行き先は分からない）
        var hasCountry: Bool { !(country ?? "").trimmingCharacters(in: .whitespaces).isEmpty }

        /// 行き先そのものから分かる時刻帯。国の表は、国が分かるときだけ引く（`SunTimes.timeZone(forCountry: nil)` は日本を返す）
        var ownZone: TimeZone? {
            SunTimes.timeZone(named: timeZone) ?? (hasCountry ? SunTimes.timeZone(forCountry: country) : nil)
        }
    }

    // MARK: - 時刻帯

    /// 着く時刻と光の一言の時刻帯。**決めるのはここだけ**: 行き先の時刻帯の名前 → 国の表 →
    /// （国が無ければ）名前で見つかった Apple の地点の時刻帯 → 端末の時計。
    ///
    /// 2026-12-23 判断: 国の分からない行き先を日本と決めない。今いる場所から行ける距離の行き先なので、たいてい端末の時計と同じ
    static func zone(_ target: Target, found: TimeZone?, device: TimeZone = .current) -> TimeZone {
        target.ownZone ?? (target.hasCountry ? nil : found) ?? device
    }

    /// 光の一言の元の帯。着く時刻と同じ時刻帯（`zone`）で作る。
    /// 国は分かるのに時刻帯が決まらない行き先（時刻帯が複数ある国など）は、観光スポットの頁と同じく帯を作らない
    static func band(_ target: Target, zone: TimeZone, now: Date) -> SpotDayBand? {
        guard !target.hasCountry || target.ownZone != nil else { return nil }
        return SpotDayBand.make(in: zone, lat: target.coords.lat, lng: target.coords.lng, now: now)
    }

    // MARK: - 手段

    /// 札の並び
    static let modes: [Mode] = [.automobile, .transit, .walking]

    /// 初めに選ぶ手段。近い所は徒歩、それ以外は車（線は旅行プランと同じ `TripTravel.walkFirstKm`）。
    ///
    /// 2026-12-23 判断: **前に選んだ手段は覚えない。** 合う手段は距離で決まり、前の「徒歩」で 50km 先を開いても役に立たない。
    /// 3つの時間は選ばなくても並んで見えるので、替えるのも1回押すだけで済む
    static func firstMode(kilometers: Double) -> Mode {
        kilometers <= TripTravel.walkFirstKm ? .walking : .automobile
    }

    /// 道すじの線を引ける手段か。公共交通は、Apple の地図が時間だけを返す
    static func drawsLine(_ mode: Mode) -> Bool { mode != .transit }

    /// 札の名前。旅行プランと同じ呼び名（Apple の公共交通はバスや船も含むので「電車など」）
    static func label(_ mode: Mode) -> String { mode.label }

    /// 札の時間「1時間12分」（頁の「車 1時間12分」と同じ書き方）
    static func duration(_ seconds: Int) -> String { SpotDayBand.duration(SpotArrival.minutes(seconds)) }

    /// 札の幅を取っておくための、字数のいちばん多い時間（「20時間48分」）
    static let widestSeconds = (20 * 60 + 48) * 60

    // MARK: - 何を出すか

    /// 今いる場所の様子
    enum Place: Equatable {
        /// 許可の様子がまだ分からない（開いた直後の一瞬）
        case checking
        case notAsked, denied
        case locating
        case failed
        case at(Photo.Coords)
    }

    /// **許可を先に見る。** 許可が無くなっても（「1度だけ許可」が切れた、設定で切った、設定で「次回確認」にした）
    /// `state` には前に取れた位置や断られた印が残るので、位置の様子だけで決めない
    static func place(access: CurrentLocation.Access?, state: CurrentLocation.State) -> Place {
        switch access {
        case .notAsked?: return .notAsked
        case .denied?: return .denied
        case .allowed?, nil: break
        }
        switch state {
        case .located(let lat, let lng): return .at(Photo.Coords(lat: lat, lng: lng))
        case .locating: return .locating
        case .failed: return .failed
        case .denied: return .denied
        // 許可の窓が出ている間は、後ろの画面を替えない
        case .asking: return .notAsked
        case .idle: return access == nil ? .checking : .locating
        }
    }

    enum Stage: Equatable {
        /// まだ何も言わない（許していない人に、時間の札を一瞬見せない）
        case checking
        /// 位置を待っている（札は骨組み）
        case locating
        case needsLocation(denied: Bool)
        case locationFailed
        /// 直線の距離（km）。nil は、選んだ手段だけ時間が無いときの説明（`words(_:mode:)`）
        case offline(Double?)
        /// 遠すぎるので聞かない
        case far(Double)
        case times
    }

    /// 位置が分からない間は、圏外かどうかを見ない（電波が戻っても、位置が無ければ時間は出ない。先に要るのは位置）
    /// - Parameter hasTimes: もう時間が1つでも取れている（途中で圏外になっても、出した時間は消さない）
    static func stage(place: Place, offline: Bool, hasTimes: Bool, target: Photo.Coords) -> Stage {
        switch place {
        case .checking: return .checking
        case .locating: return .locating
        case .notAsked: return .needsLocation(denied: false)
        case .denied: return .needsLocation(denied: true)
        case .failed: return .locationFailed
        case .at(let origin):
            let km = TravelDistance.kilometers(from: origin, to: target)
            if km >= TripTravel.longKm { return .far(km) }
            return offline && !hasTimes ? .offline(km) : .times
        }
    }

    /// 札の時間の所
    enum Tile: Equatable {
        case pending
        case time(Int)
        /// 「—」
        case none
    }

    // MARK: - 聞く順

    /// 聞いた答え（10分は使い回す・`SpotArrival.OriginMemo`）
    struct Results: Equatable {
        struct Line: Equatable {
            let points: [Photo.Coords]
            let meters: Double
        }

        var answers: [Mode: Answer] = [:]
        var lines: [Mode: Line] = [:]
        /// 道すじを聞き終えた手段（返らなかったものも。同じことを聞き直さない）
        var askedLines: Set<Mode> = []
        /// どの座標あてに聞いた答えか（名前で探し直した地点か、丸めた座標か）。まだ聞いていなければ nil
        var askedTo: Photo.Coords?

        func seconds(_ mode: Mode) -> Int? {
            if case .seconds(let s)? = answers[mode] { return s }
            return nil
        }

        var hasTimes: Bool { Mode.allCases.contains { seconds($0) != nil } }
    }

    enum Ask: Equatable {
        /// 道すじと時間（1回の問い合わせで両方返る）
        case line(Mode)
        case time(Mode)
    }

    /// 次に1つだけ聞くこと。選んでいる手段の道すじを先に、残りの手段は時間だけを並びの順に。もう無ければ nil。
    /// 道すじは選んだ手段だけ（3つとも引くと、見ない線のために問い合わせが増える）
    static func nextAsk(selected: Mode, results: Results, failed: Set<Mode>) -> Ask? {
        if drawsLine(selected), !results.askedLines.contains(selected), !failed.contains(selected),
           results.answers[selected] != .unavailable {
            return .line(selected)
        }
        return modes.first { results.answers[$0] == nil && !failed.contains($0) }.map(Ask.time)
    }

    // MARK: - 着く時刻

    struct Arrival: Equatable {
        /// 「いま出ると 15:53 に着きます」
        let headline: String
        /// 「日の入りの45分前。夕焼けの光に間に合います」
        let detail: String?
    }

    /// 着く時刻と光の一言。光のある間は観光スポットの頁と同じ文（`SpotArrival.line`）。
    /// 頁が何も言わないとき（今日の光が終わった夜、着くのが明日、帯の無い日）も、**着く時刻は出す**
    static func arrival(band: SpotDayBand?, zone: TimeZone, now: Date, seconds: Int) -> Arrival {
        if let band, let line = SpotArrival.line(band: band, now: now, travelSeconds: seconds) {
            return Arrival(headline: line.headline, detail: line.detail)
        }
        let at = SunTimes.roundedToMinute(now.addingTimeInterval(TimeInterval(seconds)))
        let clock = SunTimes.clock(at, in: zone).map(SpotShotHours.clockText) ?? ""
        return Arrival(headline: SpotArrival.headline(dayWord(at, now: now, zone: zone, clock: clock)),
                       detail: nightLine(band, now: now))
    }

    /// 今日なら「23:10」、明日なら「明日 1:10」、その先は「12月25日 1:10」
    private static func dayWord(_ at: Date, now: Date, zone: TimeZone, clock: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: at)).day ?? 0
        if days <= 0 { return clock }
        if days == 1 { return L("明日 \(clock)", "\(clock) tomorrow") }
        let parts = calendar.dateComponents([.month, .day], from: at)
        guard let m = parts.month, let d = parts.day else { return clock }
        return L("\(m)月\(d)日 \(clock)", "\(clock) on \(TakenDay.monthName(m)) \(d)")
    }

    /// 今日の光が終わった夜は、明日の朝の光がいつからかを言う（「1日の光の帯」と同じ文）
    private static func nightLine(_ band: SpotDayBand?, now: Date) -> String? {
        guard let band, let minute = band.minute(of: now), let last = band.phases.last, minute >= last.end else { return nil }
        return band.status(at: minute)
    }

    /// 「15:26 までに出ると、日の入りに間に合います」。今から出てまだ間に合うときだけ。
    ///
    /// 2026-12-23 判断: 電車には出さない。返るのは「いま出たとき」の時間で、あとの電車でも同じ時間とは言えない
    static func leaveBy(band: SpotDayBand?, now: Date, seconds: Int, mode: Mode) -> String? {
        guard mode != .transit, let band, let nowMinute = band.minute(of: now) else { return nil }
        // 移動は分に切り上げる（言った時刻ちょうどに出て、間に合わないことが無いように）
        let latest = band.sunset - (seconds + 59) / 60
        guard latest > nowMinute else { return nil }
        let time = band.clock(latest)
        return L("\(time) までに出ると、日の入りに間に合います", "Leave by \(time) to be there for sunset")
    }

    // MARK: - 距離

    /// 「道のりは 58km」。1km より短ければ 10m の単位、10km より短ければ小数1桁
    static func roadLine(meters: Double) -> String {
        let number: String, unit: String
        if meters < 995 {
            (number, unit) = ("\(max(10, Int((meters / 10).rounded()) * 10))", "m")
        } else if meters < 9950 {
            (number, unit) = (String(format: "%.1f", meters / 1000), "km")
        } else {
            (number, unit) = (TravelDistance.formatted((meters / 1000).rounded()), "km")
        }
        return L("道のりは \(number)\(unit)", "Distance: \(number) \(unit)")
    }

    /// 「直線で 58km です」。位置も行き先も約1kmの粗さなので、1km より細かくは言わない
    static func straightLine(_ km: Double) -> String {
        guard km >= 1 else { return L("直線で 1km 以内です", "Within 1 km in a straight line") }
        let text = TravelDistance.formatted(km.rounded())
        return L("直線で \(text)km です", "\(text) km in a straight line")
    }

    // MARK: - 言葉

    struct Words: Equatable {
        let headline: String
        let detail: String?
    }

    /// 札の無い状態の見出しと説明。時間を出す状態・待っている状態は nil
    static func words(_ stage: Stage) -> Words? {
        switch stage {
        case .checking, .locating, .times:
            return nil
        case .needsLocation(let denied):
            let kept = L("現在地は journey.photo に送りません", "Your location is never sent to journey.photo.")
            if denied {
                return Words(headline: L("ここまでの時間を見る", "See how long it takes"),
                             detail: L("位置情報がオフになっています。設定でオンにすると、車や電車、歩きでの時間と道すじが出ます。\(kept)",
                                       "Location is turned off. Turn it on in Settings to see times and routes by car, transit and on foot. \(kept)"))
            }
            return Words(headline: L("ここまでの時間を見る", "See how long it takes"),
                         detail: L("現在地を使うと、車や電車、歩きでの時間と道すじが出ます。\(kept)",
                                   "Use your location to see times and routes by car, transit and on foot. \(kept)"))
        case .locationFailed:
            return Words(headline: L("現在地を取れませんでした", "Couldn't get your location"),
                         detail: L("少し待ってから、もう一度試してください", "Wait a moment and try again."))
        case .offline(let km):
            return offlineWords(km)
        case .far(let km):
            return Words(headline: L("遠いため、ここでは時間を出せません", "Too far to show travel times here"),
                         detail: L("\(straightLine(km))。行き方は、Apple のマップで調べてください", "\(straightLine(km)). Look up how to get there in Apple Maps."))
        }
    }

    private static func offlineWords(_ km: Double?) -> Words {
        let back = L("電波が戻ると、時間と道すじが出ます", "Times and routes appear when you're back online.")
        return Words(headline: L("圏外のため、時間が分かりません", "No times while you're offline"),
                     detail: km.map { L("\(straightLine($0))。\(back)", "\(straightLine($0)). \(back)") } ?? back)
    }

    /// 選んでいる手段の時間が出せない訳
    enum Trouble: Equatable {
        case offline, busy, failed
        /// 道や路線が返らない
        case noWay
    }

    static func words(_ trouble: Trouble, mode: Mode) -> Words {
        switch trouble {
        case .offline:
            return offlineWords(nil)
        case .busy:
            return Words(headline: L("時間を調べるのに、少しかかっています", "This is taking a little longer"),
                         detail: L("1分ほどで、自動で調べ直します", "We'll try again automatically in about a minute."))
        case .failed:
            return Words(headline: L("時間を読み込めませんでした", "Couldn't load travel times"),
                         detail: L("電波の状態を確かめて、もう一度試してください", "Check your connection and try again."))
        case .noWay:
            let other = L("ほかの行き方を選ぶか、Apple のマップで調べてください", "Choose another way, or look it up in Apple Maps.")
            switch mode {
            case .automobile:
                return Words(headline: L("車で行ける道が見つかりません", "No driving route found"), detail: other)
            case .transit:
                return Words(headline: L("電車やバスでの時間が分かりません", "No transit times found"), detail: other)
            case .walking:
                return Words(headline: L("歩いて行ける道が見つかりません", "No walking route found"), detail: other)
            }
        }
    }

    static var transitNote: String {
        L("道すじと乗り換えは、Apple のマップで見られます", "See the route and transfers in Apple Maps")
    }
    static var lineFailedNote: String { L("道すじを読み込めませんでした", "Couldn't load the route") }
    /// 名前で探し直せず、約1kmに丸めた座標のまま使うとき
    static var roughTargetNote: String {
        L("行き先はおおよその場所です。入口と違うことがあります", "The destination is approximate and may not be the entrance")
    }
    /// 「正確な位置情報」をオフにしている人
    static var roughOriginNote: String {
        L("現在地はおおよその場所です。時間は実際と違うことがあります", "Your location is approximate, so times may differ")
    }

    static var useLocation: String { L("現在地を使う", "Use my location") }
    static var openSettings: String { L("設定を開く", "Open Settings") }
    /// 渡す先は「Apple のマップ」と言う（「マップ」だけだと、アプリの下のタブの名前と取り違える。旅行プランの区間のシートと同じ）
    static var openMaps: String { L("Apple のマップで開く", "Open in Apple Maps") }
    static var openingMaps: String { L("開いています…", "Opening…") }
    /// 下のボタン（時間を出しているとき）
    static func startTitle(_ mode: Mode) -> String {
        mode == .transit ? L("Apple のマップで乗り換えを見る", "See transfers in Apple Maps")
            : L("Apple のマップで案内を始める", "Start directions in Apple Maps")
    }

    /// 主ボタンの文。案内を約束するのは、選んだ手段の時間を出しているときだけ
    /// （位置を待っている間に押すと、手段を渡さずに開く・`SpotRouteModel.openMaps`）
    static func mapsTitle(_ stage: Stage, mode: Mode?, trouble: Trouble?) -> String {
        switch stage {
        case .times where trouble == nil: return startTitle(mode ?? .automobile)
        case .checking, .locating, .needsLocation, .locationFailed, .offline, .far, .times: return openMaps
        }
    }

    /// 入口の「経路」の読み上げのヒント
    static var entryHint: String {
        L("今いる場所からの時間と道すじを開きます", "Shows travel times and the route from your location")
    }

    /// 札の読み上げ「車、1時間12分」
    static func spoken(_ mode: Mode, tile: Tile) -> String {
        switch tile {
        case .time(let s): return L("\(label(mode))、\(duration(s))", "\(label(mode)), \(duration(s))")
        case .pending: return L("\(label(mode))、時間を調べています", "\(label(mode)), loading time")
        case .none: return L("\(label(mode))、時間は分かりません", "\(label(mode)), time unavailable")
        }
    }
}
