import Foundation

/// 「旅のいま」（2026-12-14・デザインの頁23の案3・owner「3つとも作る」）の、画面を持たない決まり。
///
/// 旅の日にホームの「旅の途中」の札を押すと開く1枚。**次に行く場所を大きく1つ**、その下に今日の予定を並べる。
/// 「着いた」を押すと、いま居る所の案内（「いま」の札）になり、次の場所はその下の1行に下がる
/// （2026-12-22・最高の案。前は「着いた」ですぐ次の場所の札に替わり、いま居る所の見どころも写真も出なかった）。
/// 行かないことにした場所は「飛ばす」で分ける（2026-12-22。前は次へ進む操作が「着いた」しか無く、行っていない場所も「済」になった）。
/// 着いた場所、飛ばした場所、着いた時刻は端末にだけ残す（`TripNowProgress`）。**行った所の数え方（写真、旅の記録、
/// 行った県、バッジ）はここを読まない**——どれも写真から数える。「いま」の札の中身は `TripNowGuide`。
///
/// 時刻と移動は**端末で計算する目安**。日程の画面と同じ計算（`TripTimes.planDay`）に通し、同じ場所は同じ時刻になる
/// （2026-12-21 判断: 前は待ちと Apple の見込みを抜いた別の積み方で、日程の画面と違う時刻を出していた）。
/// 「着いた」を押したら、**着いた実際の時刻から残りの目安を積み直す**（2026-12-22。前は遅れて着いても元の時刻のままだった）。
/// 近くで撮った写真があれば、押さなくても「着いた」を付ける（2026-12-30・`TripNowPhotos`）。
/// 保存している日程も、サーバーもプランの形も変えない。
/// 画面は `Features/Trips/TripNowView.swift`（開く前の読み込みは `TripNowOpenView.swift`）
enum TripNow {

    /// 今日の1か所
    struct Stop: Equatable, Identifiable {
        /// `SavedSpotsTrip.itemKey`（同じ日に同じ場所が2回あっても行を分けるため、画面では番号と組にする）
        let key: String
        let name: String
        let coords: Photo.Coords?
        /// 滞在の目安（分・`TripTimes.stayMinutes`）
        let stay: Int
        /// 時間帯の案内（`TripTimes.Stop.times` と同じ綴り）
        let times: [String]
        /// 国（`TripTravel.country(of:)`・国をまたぐ区間を見分ける）。撮影地・端末に保存した中身は nil
        let country: String?
        /// 日程のその場所に書いたメモ（空なら nil）
        let note: String?

        var id: String { key }

        init(key: String, name: String, coords: Photo.Coords?, stay: Int = TripTimes.defaultStay, times: [String] = [],
             country: String? = nil, note: String? = nil) {
            self.key = key
            self.name = name
            self.coords = coords
            self.stay = stay
            self.times = times
            self.country = country
            self.note = note.flatMap(TripPlanEdit.noteToSend)
        }

        func staying(_ minutes: Int) -> Stop {
            Stop(key: key, name: name, coords: coords, stay: minutes, times: times, country: country, note: note)
        }
    }

    /// 今日の進み具合（端末にだけ残す）。鍵は `arrivedKeys`
    struct Progress: Equatable {
        /// 着いた場所
        var arrived: Set<String> = []
        /// 行かないことにした場所。**着いた場所とは重ならない**
        var skipped: Set<String> = []
        /// 着いた時刻（「着いた」を押した時刻。前の版で押した場所には無い）
        var times: [String: Date] = [:]

        /// 次の場所に数えない（着いた・飛ばした）
        func passed(_ key: String) -> Bool { arrived.contains(key) || skipped.contains(key) }
    }

    /// 今日の予定の行の印（模型の「済」「次」「これから」と、飛ばした場所）
    enum Mark: Equatable {
        case done, next, later, skipped

        var label: String {
            switch self {
            case .done: return L("済", "Done")
            case .next: return L("次", "Next")
            case .later: return L("これから", "Later")
            case .skipped: return L("飛ばした", "Skipped")
            }
        }
    }

    /// 今日の予定の、行の丸と丸をつなぐ線。通り過ぎた場所（済、飛ばした）から出る線だけ色を替える
    enum Link: Equatable {
        case none, passed, ahead
    }

    /// 1つの行に描く線（丸の上と下）
    struct Links: Equatable {
        let above: Link
        let below: Link
    }

    /// `index` 番目の行の線。**先頭の上と最後の下には出さない**。前の行の下と次の行の上は同じ色になる
    static func links(_ marks: [Mark], at index: Int) -> Links {
        func leaving(_ i: Int) -> Link {
            guard marks.indices.contains(i), marks.indices.contains(i + 1) else { return .none }
            return marks[i] == .done || marks[i] == .skipped ? .passed : .ahead
        }
        return Links(above: leaving(index - 1), below: leaving(index))
    }

    struct Row: Equatable, Identifiable {
        let index: Int
        let stop: Stop
        /// 着く時刻の目安（分）。移動の分からない区間より後は nil
        let arrive: Int?
        let mark: Mark
        /// 日の入りに間に合わなくなりそうな夕方の場所の一言
        var caution: String? = nil

        var id: Int { index }
    }

    // MARK: - 着いた場所
    //
    // 2026-12-21 判断: 着いた場所は**個数ではなく場所の鍵**で覚える。前は「着いた」を押した数だけを覚え、日程で場所を足す、
    // 外す、並べ替えると、着いていない場所が「済」になった。次の場所は、まだ着いていない最初の場所

    /// 着いた場所の鍵。同じ日に同じ場所が2回あるときのために、何回目かを添える（`TripShareText.keyed` と同じ考え）
    static func arrivedKeys(_ stops: [Stop]) -> [String] {
        var seen: [String: Int] = [:]
        return stops.map { stop in
            let n = seen[stop.key, default: 0]
            seen[stop.key] = n + 1
            return "\(stop.key)#\(n)"
        }
    }

    /// `arrivedKeys` の鍵から、何回目かを外した場所の鍵（`Stop.key`）
    static func placeKey(_ arrivedKey: String) -> String {
        arrivedKey.lastIndex(of: "#").map { String(arrivedKey[..<$0]) } ?? arrivedKey
    }

    /// 前の版で覚えた数を、先頭からその数ぶんの場所に読み替える（日程が減ったあとの大きすぎる数は全部）
    static func arrived(count: Int, of stops: [Stop]) -> Set<String> {
        Set(arrivedKeys(stops).prefix(max(0, count)))
    }

    /// 次の場所（0 から）＝着いても飛ばしてもいない最初の場所。残っていなければ nil
    static func nextIndex(_ stops: [Stop], _ progress: Progress) -> Int? {
        arrivedKeys(stops).firstIndex { !progress.passed($0) }
    }

    /// 「着いた」を押した
    static func arriving(at index: Int, _ stops: [Stop], _ progress: Progress, now: Date) -> Progress {
        let keys = arrivedKeys(stops)
        guard keys.indices.contains(index) else { return progress }
        var next = progress
        next.arrived.insert(keys[index])
        next.skipped.remove(keys[index])
        next.times[keys[index]] = now
        return next
    }

    /// 「飛ばす」を押した。着いた場所は変えない（着いたのに飛ばしたことにしない）
    static func skipping(_ index: Int, _ stops: [Stop], _ progress: Progress) -> Progress {
        let keys = arrivedKeys(stops)
        guard keys.indices.contains(index), !progress.arrived.contains(keys[index]) else { return progress }
        var next = progress
        next.skipped.insert(keys[index])
        return next
    }

    /// 行を押して、その場所を次にする。
    /// - まだの場所: 間の、まだの場所は**飛ばした**ことにする（行ったことにしない）。後ろの着いた場所はそのまま
    /// - 飛ばした場所: 飛ばしたのをやめて、次にする
    /// - 着いた場所（押しすぎて戻す・「最後の場所に戻す」）: その場所から後ろを、まだに戻す
    static func makingNext(_ index: Int, _ stops: [Stop], _ progress: Progress) -> Progress {
        let keys = arrivedKeys(stops)
        guard keys.indices.contains(index), index != nextIndex(stops, progress) else { return progress }
        var next = progress
        if progress.arrived.contains(keys[index]) {
            next.arrived.subtract(keys[index...])
            next.skipped.subtract(keys[index...])
        }
        next.skipped.remove(keys[index])
        for key in keys[..<index] where !next.passed(key) { next.skipped.insert(key) }
        next.times = next.times.filter { next.arrived.contains($0.key) }
        return next
    }

    /// 6秒の「元に戻す」の帯で戻す先（押す前の進み具合と、いま居た所）と、帯の文。読み上げにも同じ文を送る
    struct Undo: Equatable {
        let id = UUID()
        let text: String
        let before: Progress
        let here: Here?
    }

    /// 進み具合を変える操作の結果
    struct Step: Equatable {
        let progress: Progress
        let here: Here?
        let undo: Undo
    }

    /// 行を押した・「最後の場所に戻す」。何も変わらない（もう次の）行は nil（帯も出さない）。
    /// 着いた時刻と飛ばした印も消えるので、うっかり押しても戻せるようにする（2026-12-27）
    static func pickingNext(_ index: Int, _ stops: [Stop], _ progress: Progress, here: Here?) -> Step? {
        let next = makingNext(index, stops, progress)
        guard next != progress else { return nil }
        return Step(progress: next, here: nil, undo: Undo(text: madeNextText(stops[index].name), before: progress, here: here))
    }

    /// 「飛ばす」。いま居る所の案内はそのまま
    static func leavingOut(_ index: Int, _ stops: [Stop], _ progress: Progress, here: Here?) -> Step? {
        let next = skipping(index, stops, progress)
        guard next != progress else { return nil }
        return Step(progress: next, here: here, undo: Undo(text: skippedText(stops[index].name), before: progress, here: here))
    }

    // MARK: - どの札を出すか（2026-12-22）

    /// いま居る所＝最後に「着いた」を付けた場所（押した・写真から付いた）と、その時刻。**現在地は見ない**
    struct Here: Equatable {
        /// 着いた場所の鍵（`arrivedKeys` の1つ）
        let key: String
        let at: Date
    }

    /// 上に大きく出す札
    enum Card: Equatable {
        /// 今日の場所が無い
        case empty
        /// 次の場所（番号は 0 から）
        case next(Int)
        /// いま居る所の案内。次の場所は下の1行に下げる
        case here(Int)
        /// 残りの場所が無い（着いたか、飛ばした）
        case done
    }

    /// 「いま」の札を出しておく長さ。**着いてから3時間**たったら、次の場所の札（最後の場所なら「今日はここまで」）に戻す。
    /// 1か所の滞在の目安は長くても2時間ほどで、それを過ぎて開いたときは、もう出ていることの方が多い
    static let hereLasts: TimeInterval = 3 * 60 * 60

    /// いま居る所の番号。着いた印を外した・日程から外した・3時間たったら nil
    static func hereIndex(_ stops: [Stop], _ progress: Progress, here: Here?, now: Date) -> Int? {
        guard let here, progress.arrived.contains(here.key), now.timeIntervalSince(here.at) < hereLasts else { return nil }
        return arrivedKeys(stops).firstIndex(of: here.key)
    }

    /// 出す札を決める。`hasGuide`: その場所に「いま」の札で見せるものがあるか（台帳に無くて写真も無い撮影地は false。
    /// 今までどおり次の場所の札にする）
    static func card(_ stops: [Stop], _ progress: Progress, here: Here?, now: Date, hasGuide: (Stop) -> Bool) -> Card {
        guard !stops.isEmpty else { return .empty }
        if let i = hereIndex(stops, progress, here: here, now: now), hasGuide(stops[i]) { return .here(i) }
        return nextIndex(stops, progress).map(Card.next) ?? .done
    }

    // MARK: - 着く時刻

    /// 今日の予定の行（着く時刻の目安 `arrive` と印）
    /// - `light`: 今日の光の時刻。まだの場所のうち、夕方の案内があって日の入りに間に合わなくなりそうな所に一言添える
    static func rows(_ stops: [Stop], _ progress: Progress, arrive: [Int?], light: TripTimes.Light? = nil) -> [Row] {
        let next = nextIndex(stops, progress)
        let keys = arrivedKeys(stops)
        return stops.enumerated().map { i, stop in
            let mark: Mark = progress.arrived.contains(keys[i]) ? .done
                : (progress.skipped.contains(keys[i]) ? .skipped : (i == next ? .next : .later))
            let at = arrive.indices.contains(i) ? arrive[i] : nil
            let late = mark == .next || mark == .later ? missesSunset(stop.times, arrive: at, light: light) : false
            return Row(index: i, stop: stop, arrive: at, mark: mark, caution: late ? TripTravel.missesSunset(stop.name) : nil)
        }
    }

    /// 夕方の案内がある場所に、日の入りより後に着くか。日中や日没後の案内もある場所は言わない（遅く着いても向いている）
    static func missesSunset(_ times: [String], arrive: Int?, light: TripTimes.Light?) -> Bool {
        guard let arrive, let sunset = light?.sunset, arrive > sunset, times.contains("goldenHour") else { return false }
        return !times.contains { TripTimes.earlyTimes.contains($0) || $0 == "dusk" || $0 == "night" }
    }

    /// 今日の区間（場所と場所の間）。移動の見込みの控えは座標で引くので、日程の画面で聞いた答えがそのまま使える
    static func legs(_ stops: [Stop]) -> [TripTravel.Leg] {
        TripTravel.legs(stops.enumerated().map { i, stop in
            TripTravel.Stop(stop.name, stop.coords, i + 1, country: stop.country)
        })
    }

    /// 着く時刻の目安（分）。日程の画面と同じ計算（`TripTimes.planDay`）。1か所目は出発の時刻。
    /// **座標の分からない区間・遠い区間より後は nil**
    /// - `light`: その日の光の時刻（夜・夕方の場所で待つ先）。端末に保存した中身では分からないので nil（待たせない）
    /// - `estimates`・`settled`: 移動の見込みの控え（`TravelEstimator`）
    static func arrivals(_ stops: [Stop], start: Int, light: TripTimes.Light? = nil,
                         estimates: (TripTravel.Leg) -> [TripTravel.Estimate] = { _ in [] },
                         settled: (TripTravel.Leg) -> Bool = { _ in false }) -> [Int?] {
        let legs = Self.legs(stops)
        let day = TripTimes.planDay(start: start,
                                    stops: stops.map { TripTimes.Stop(name: $0.name, stay: $0.stay, times: $0.times) },
                                    numbers: stops.indices.map { $0 + 1 }, coords: stops.map(\.coords), legs: legs,
                                    estimates: legs.map(estimates), settled: legs.map(settled), light: light)
        return day.rows.map(\.arrive)
    }

    /// 残りの目安を積む順（`stops` の番号）。**最後に着いた場所から、まだの場所へ**（飛ばした場所は通らない）。
    /// 着いた時刻が1つも無ければ、飛ばした場所を抜いた今日の予定の順
    static func route(_ stops: [Stop], _ progress: Progress) -> [Int] {
        let keys = arrivedKeys(stops)
        let reached = stops.indices.filter { progress.arrived.contains(keys[$0]) }
            .compactMap { i in progress.times[keys[i]].map { (index: i, at: $0) } }
        guard let last = reached.max(by: { $0.at < $1.at }) else {
            return stops.indices.filter { !progress.skipped.contains(keys[$0]) }
        }
        return [last.index] + stops.indices.filter { !progress.passed(keys[$0]) }
    }

    /// 今日の着く時刻。**最後に着いた場所の、着いた実際の時刻から残りを積み直す**（2026-12-22）。日程は変えない。
    /// - 着いた場所は、着いた時刻。飛ばした場所は nil
    /// - 残りは `route` の順に、同じ計算（`arrivals`）で積む。**もう過ぎた時刻は言わない**
    ///   （長く居るときは、次の場所に着くのを今からに押し下げて、残りもずらす）
    /// - 着いた時刻が1つも無ければ、出発の時刻から（今までどおり）
    /// - `minute`: 時刻を今日の 0:00 からの分にする（今日でない時刻は nil）
    static func arrivals(_ stops: [Stop], _ progress: Progress, start: Int, now: Int?, minute: (Date) -> Int?,
                         light: TripTimes.Light? = nil,
                         estimates: (TripTravel.Leg) -> [TripTravel.Estimate] = { _ in [] },
                         settled: (TripTravel.Leg) -> Bool = { _ in false }) -> [Int?] {
        let keys = arrivedKeys(stops)
        func stack(_ route: [Int], start: Int, extraStay: Int = 0) -> [Int?] {
            var list = route.map { stops[$0] }
            if extraStay > 0, let first = list.first { list[0] = first.staying(first.stay + extraStay) }
            return arrivals(list, start: start, light: light, estimates: estimates, settled: settled)
        }
        var out = [Int?](repeating: nil, count: stops.count)
        // 出発からの目安（前の版で「着いた」にした、時刻の無い場所にも使う）
        let planned = stops.indices.filter { !progress.skipped.contains(keys[$0]) }
        for (i, at) in zip(planned, stack(planned, start: start)) { out[i] = at }
        for i in stops.indices where progress.arrived.contains(keys[i]) {
            if let at = progress.times[keys[i]].flatMap(minute) { out[i] = at }
        }
        let route = Self.route(stops, progress)
        guard let last = route.first, let reached = progress.times[keys[last]].flatMap(minute) else { return out }
        let from = TripTimes.ceil5(reached)
        var times = stack(route, start: from)
        if let now, times.count > 1, let first = times[1], first < now {
            times = stack(route, start: from, extraStay: TripTimes.ceil5(now - first))
        }
        for (i, at) in zip(route, times).dropFirst() { out[i] = at }
        return out
    }

    // MARK: - 言葉

    /// 「11:00ごろの予定」。時刻の分からない場所は nil（作り話をしない）
    static func plannedLine(_ arrive: Int?) -> String? {
        guard let arrive else { return nil }
        return L("\(TripTimes.clock(arrive))ごろの予定", "Planned around \(TripTimes.clock(arrive))")
    }

    /// 歩く速さ（時速 km）。道のりはまっすぐの 1.3 倍（`TripTimes.roughMoveMinutes` と同じ）
    static let walkKmPerHour = 4.5
    /// 歩いて行ける目安（分）。これより長ければ乗り物の目安を出す
    static let walkLimit = 25

    /// 歩いて行く分の目安（1分から）
    static func walkMinutes(_ a: Photo.Coords, _ b: Photo.Coords) -> Int {
        max(1, Int((TripAICandidates.km(a, b) * 1.3 / walkKmPerHour * 60).rounded()))
    }

    /// 前の場所からの移動の目安。「ひがし茶屋街から歩いて約15分」「金沢城公園から車で約25分」。
    /// 座標が分からない・遠すぎる（`TripTimes.roughKm` より先）・同じ場所なら nil。
    /// - `estimate`: Apple のマップの見込みがあればそれで言う（着く時刻と日程の区間の行に使う数と同じ）
    /// - `showsFrom`: 前の場所の名前を頭に付ける。場所と場所の間に置く行（「いまから回る」）は付けない
    static func moveLine(from previous: Stop?, to stop: Stop, estimate: TripTravel.Estimate? = nil,
                         showsFrom: Bool = true) -> String? {
        guard let previous, let a = previous.coords, let b = stop.coords, a != b else { return nil }
        let ja = showsFrom ? "\(previous.name)から" : ""
        let en = showsFrom ? " from \(previous.name)" : ""
        if let estimate {
            let time = TripTravel.duration(estimate.seconds)
            switch estimate.mode {
            case .walking: return L("\(ja)歩いて\(time)", "On foot\(en), \(time)")
            case .automobile: return L("\(ja)車で\(time)", "By car\(en), \(time)")
            case .transit: return L("\(ja)電車などで\(time)", "By transit\(en), \(time)")
            }
        }
        let walk = walkMinutes(a, b)
        if walk <= walkLimit {
            return L("\(ja)歩いて約\(walk)分", "About \(walk) min on foot\(en)")
        }
        guard TripAICandidates.km(a, b) <= TripTimes.roughKm else { return nil }
        let ride = TripTimes.roughMoveMinutes(a, b)
        return L("\(ja)車で約\(TripTimes.duration(ride))", "About \(TripTimes.duration(ride)) by car\(en)")
    }

    /// 「時間　9:00〜17:00」。**今開いているかは言わない**（休みの日や季節で変わる。公式サイトに書いてあるとおりに出す）
    static func hoursLine(_ hours: String) -> String { "\(SpotVisitText.label(.hours))\u{3000}\(hours)" }
    static var hoursSource: String { L("公式サイトより", "From the official site") }

    /// 日の入りの言い方。3時間より前は時刻、3時間を切ったら残り、沈んだあとは言わない
    static let sunsetCountdown = 3 * 60

    /// 次の場所の光の一行を、座標と日付から。今日でない日（日付をまたいで開いたままの画面）は言わない。
    /// 今の時刻は切り捨て、日の入りは四捨五入（日程の見出しと同じ時刻を言う・`TripTimes.lightMinute`）
    static func lightLine(ymd: String, coords: Photo.Coords, now: Date, zone: TimeZone) -> String? {
        guard TripPlanText.ymd(pickedIn: zone, now) == ymd,
              let times = SunTimes.compute(ymd, lat: coords.lat, lng: coords.lng),
              let minute = TripTimes.minuteOfDay(now, zone: zone) else { return nil }
        return lightLine(now: minute, sunset: TripTimes.eveningMinute(times.sunset, sunrise: times.sunrise, zone: zone))
    }

    /// 次の場所の光の一行。`now` と `sunset` はその日の 0:00 からの分（端末の時計）
    static func lightLine(now: Int, sunset: Int?) -> String? {
        guard let sunset, now < sunset else { return nil }
        let left = sunset - now
        if left <= sunsetCountdown {
            return L("日の入りまであと\(TripTimes.duration(left))", "\(TripTimes.duration(left)) until sunset")
        }
        return L("今日の日の入りは\(TripTimes.clock(sunset))", "Sunset today at \(TripTimes.clock(sunset))")
    }

    /// 全部着いたあとの、明日の一行。「明日は9:00ごろに白山へ向かう予定です」。明日の予定が無ければ nil
    static func tomorrowLine(firstName: String?, start: Int) -> String? {
        guard let firstName, !firstName.isEmpty else { return nil }
        return L("明日は\(TripTimes.clock(start))ごろに\(firstName)へ向かう予定です",
                 "Tomorrow you head to \(firstName) around \(TripTimes.clock(start)).")
    }

    /// 見出しの眉（「旅の途中　2日目」）
    static func eyebrow(dayNumber: Int) -> String {
        L("旅の途中\u{2002}\(dayNumber)日目", "On a trip\u{2002}Day \(dayNumber)")
    }

    /// 次の場所の読み上げ（「次の場所、兼六園、11時ごろの予定」）
    static func spokenNext(_ row: Row, move: String?, light: String?) -> String {
        var parts = [nextLabel, row.stop.name]
        if let arrive = row.arrive { parts.append(L("\(TripTimes.spokenClock(arrive))ごろの予定", "planned around \(TripTimes.clock(arrive))")) }
        if let move { parts.append(move) }
        if let light { parts.append(light) }
        return parts.joined(separator: L("、", ", "))
    }

    static var skipTitle: String { L("飛ばす", "Skip") }
    static var skipHint: String { L("行かないことにして、その次の場所に進みます", "Leaves this stop out and moves on to the one after it") }
    static func skippedText(_ name: String) -> String { L("\(name)を飛ばしました", "Skipped \(name)") }
    /// 行を押して次の場所を替えたときの帯
    static func madeNextText(_ name: String) -> String { L("\(name)を次の場所にしました", "\(name) is now your next stop") }
    static var directionsTitle: String { L("経路", "Directions") }

    static var doneTitle: String { L("今日はここまで", "That's everything for today") }
    static var nextLabel: String { L("次の場所", "Next stop") }
    /// 「いま」の札の眉
    static var hereLabel: String { L("いま", "You're here") }
    /// 「いま」の札の読み上げと、「着いた」を押したあとの知らせ（「いま、兼六園」）
    static func spokenHere(_ name: String) -> String { L("いま、\(name)", "You're here: \(name)") }

    static var emptyTitle: String { L("今日の予定はまだありません", "Nothing planned for today yet") }
    static var offlineNote: String {
        L("圏外でも、この画面と今日の予定は見られます", "You can see this screen and today's plan without a signal.")
    }
    static var estimateNote: String {
        L("時刻と移動の時間は目安です", "Times and travel times are estimates.")
    }
}

/// 着いた場所、飛ばした場所、着いた時刻（端末にだけ残す。プランと日付ごと・場所の鍵 `TripNow.arrivedKeys`）。サーバーには送らない
@MainActor
final class TripNowProgress {
    /// 見本のプラン（`-JPTripPlanFixture`）の間は、開くたびに初めから（UI テストを何度流しても同じ画面になるように）
    static let shared: TripNowProgress = {
        guard TripPlanFixture.isOn, let fixture = UserDefaults(suiteName: fixtureSuite) else { return TripNowProgress() }
        fixture.removePersistentDomain(forName: fixtureSuite)
        return TripNowProgress(defaults: fixture)
    }()
    nonisolated static let fixtureSuite = "JPTripNowFixture"

    nonisolated static let defaultsKey = "tripNowArrived.v2"
    /// 「着いた」を押した数だけを覚えていた前の版。読んだときに場所の鍵へ読み替えて消す
    nonisolated static let oldDefaultsKey = "tripNowArrived.v1"
    /// 飛ばした場所と、着いた時刻（1970 年からの秒・2026-12-22）
    nonisolated static let skippedKey = "tripNowSkipped.v1"
    nonisolated static let timesKey = "tripNowTimes.v1"
    /// 本人が「着いた」を戻した場所（`TripNow.Stop.key`・2026-12-30）。写真からは二度と付けない
    nonisolated static let refusedKey = "tripNowRefused.v1"
    /// 古い日の分を残さない数（旅は長くても数十日）
    nonisolated static let keep = 60
    /// いま居る所（`TripNow.Here`）。人が居るのは1か所だけなので、覚えるのも最後の1つだけ
    nonisolated static let hereKey = "tripNowHere.v1"

    private let defaults: UserDefaults
    private var values: [String: [String]]
    private var skipped: [String: [String]]
    private var times: [String: [String: Double]]
    private var refused: [String: [String]]
    private var oldCounts: [String: Int]
    /// 全部忘れるたびに変わる（写真を読み始めたあとにログアウトしたかを見る）
    private(set) var session = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.values = (defaults.dictionary(forKey: Self.defaultsKey) as? [String: [String]]) ?? [:]
        self.skipped = (defaults.dictionary(forKey: Self.skippedKey) as? [String: [String]]) ?? [:]
        self.times = (defaults.dictionary(forKey: Self.timesKey) as? [String: [String: Double]]) ?? [:]
        self.refused = (defaults.dictionary(forKey: Self.refusedKey) as? [String: [String]]) ?? [:]
        self.oldCounts = (defaults.dictionary(forKey: Self.oldDefaultsKey) as? [String: Int]) ?? [:]
    }

    nonisolated static func key(planId: String, ymd: String) -> String { "\(planId)|\(ymd)" }

    /// その日の進み具合。前の版の数が残っていれば、`stops` の先頭からその数ぶんの着いた場所に読み替えて覚え直す
    func progress(planId: String, ymd: String, stops: [TripNow.Stop]) -> TripNow.Progress {
        let k = Self.key(planId: planId, ymd: ymd)
        var out = TripNow.Progress(arrived: Set(values[k] ?? []), skipped: Set(skipped[k] ?? []),
                                   times: (times[k] ?? [:]).mapValues { Date(timeIntervalSince1970: $0) })
        guard values[k] == nil, let count = oldCounts[k], !stops.isEmpty else { return out }
        out.arrived = TripNow.arrived(count: count, of: stops)
        set(out, planId: planId, ymd: ymd)
        return out
    }

    func set(_ progress: TripNow.Progress, planId: String, ymd: String) {
        let k = Self.key(planId: planId, ymd: ymd)
        noteTakenBack(progress, day: k)
        values[k] = progress.arrived.isEmpty ? nil : progress.arrived.sorted()
        skipped[k] = progress.skipped.isEmpty ? nil : progress.skipped.sorted()
        times[k] = progress.times.isEmpty ? nil : progress.times.mapValues(\.timeIntervalSince1970)
        Self.trim(&values)
        Self.trim(&skipped)
        Self.trim(&times)
        defaults.set(values, forKey: Self.defaultsKey)
        defaults.set(skipped, forKey: Self.skippedKey)
        defaults.set(times, forKey: Self.timesKey)
        guard oldCounts.removeValue(forKey: k) != nil else { return }
        if oldCounts.isEmpty {
            defaults.removeObject(forKey: Self.oldDefaultsKey)
        } else {
            defaults.set(oldCounts, forKey: Self.oldDefaultsKey)
        }
    }

    // MARK: - 本人が戻した場所

    /// そのプランで、本人が「着いた」を戻した場所。日程を別の日へ移しても覚えている
    func refused(planId: String) -> Set<String> {
        let prefix = Self.key(planId: planId, ymd: "")
        return Set(refused.filter { $0.key.hasPrefix(prefix) }.flatMap(\.value))
    }

    /// 着いていたのに `next` で着いていない場所を、本人が戻した場所として覚える
    private func noteTakenBack(_ next: TripNow.Progress, day k: String) {
        let back = Set(values[k] ?? []).subtracting(next.arrived)
        guard !back.isEmpty else { return }
        refused[k] = Set(refused[k] ?? []).union(back.map(TripNow.placeKey)).sorted()
        Self.trim(&refused)
        defaults.set(refused, forKey: Self.refusedKey)
    }

    /// 日付の古い順に落とす（鍵の後ろが YYYY-MM-DD）
    private static func trim<Value>(_ days: inout [String: Value]) {
        guard days.count > keep else { return }
        let sorted = days.keys.sorted { ($0.split(separator: "|").last ?? "") < ($1.split(separator: "|").last ?? "") }
        for old in sorted.prefix(days.count - keep) { days[old] = nil }
    }

    /// 全部忘れる（ログアウトと退会。着いた場所と時刻を次の人の端末に残さない・2026-12-22）
    func forgetAll() {
        values = [:]
        skipped = [:]
        times = [:]
        refused = [:]
        oldCounts = [:]
        session += 1
        for key in [Self.defaultsKey, Self.skippedKey, Self.timesKey, Self.refusedKey, Self.oldDefaultsKey, Self.hereKey] { defaults.removeObject(forKey: key) }
    }

    // MARK: - いま居る所

    /// その日の、最後に「着いた」を押した場所。別の日・別のプランで押したものは nil
    func here(planId: String, ymd: String) -> TripNow.Here? {
        guard let saved = defaults.dictionary(forKey: Self.hereKey) as? [String: String],
              saved["day"] == Self.key(planId: planId, ymd: ymd),
              let key = saved["key"], let at = saved["at"].flatMap({ Double($0) }) else { return nil }
        return TripNow.Here(key: key, at: Date(timeIntervalSince1970: at))
    }

    /// 「着いた」を押した（nil は、行を押して次の場所を選び直した・着いた印を外した）
    func setHere(_ here: TripNow.Here?, planId: String, ymd: String) {
        guard let here else {
            defaults.removeObject(forKey: Self.hereKey)
            return
        }
        defaults.set(["day": Self.key(planId: planId, ymd: ymd), "key": here.key,
                      "at": String(here.at.timeIntervalSince1970)], forKey: Self.hereKey)
    }
}
