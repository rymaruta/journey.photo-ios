import Foundation

/// 旅の一冊と背表紙に出す文字と数（板 03「旅の一冊」・16「旅の記録」）。
///
/// 画面を持たない層に置いて、Linux の `swift test` で見張る。
///
/// **日は「その日の UTC 0 時」で持ち、UTC の暦で数える。** `TripBook.day(of:in:)` が
/// 撮影日をそう読み、投稿日時も**旅の時刻帯（`Trip.timeZone`＝既定は端末の時刻帯）の
/// 暦日に直してから**同じ形に揃える。だからここで端末の時刻帯を使って書くと、西の国では
/// 「09.12」が「09.11」にずれる（時刻帯を効かせるのは `day(of:in:)` の1か所だけ）。
extension TripBook {

    // MARK: - 題

    /// 旅の記録の中の題（棚の札・行・一冊の表紙）。**場所の名前だけ**（「金沢」）。
    /// 撮影地が無ければ**期間**（「2026.09.12 — 09.14」）。
    ///
    /// 2026-11-15 判断（owner「毎回『の旅』が入るけど、分かるからいらない」）: 旅の記録のタブ・旅の一冊の中は
    /// 旅だと分かっているので「の旅」を付けない。撮影地の無い旅を「旅の記録」と呼ぶと、タブの名前と同じ言葉が
    /// 重なって中身が分からない——端末の旅（`DeviceTrips.title`）と同じく期間を題にし、下の1行から期間を落とす
    /// （`titleIsPeriod`）。旅の記録の外（共有・ホームの札）は文脈が無いので `tripTitle` で「の旅」を付ける
    static func title(of trip: Trip) -> String {
        if let name = trip.name, !name.isEmpty { return name }
        // 題は画面に出す形（郵便番号・国を落とす・`LocationMatch.display`・2026-10-11）
        let place = LocationMatch.display(trip.place)
        guard !place.isEmpty else { return dateRange(from: trip.start, to: trip.end) }
        return place
    }

    /// 題が期間か（撮影地が無い）。そのときは題の下の1行に期間を重ねて出さない
    static func titleIsPeriod(_ trip: Trip) -> Bool {
        (trip.name ?? "").isEmpty && LocationMatch.display(trip.place).isEmpty
    }

    /// 旅の記録の外で使う題（共有の題・共有の文・ホームの札・共有の絵）。文脈が無いと何のことか
    /// 分からないので「金沢の旅」。撮影地が無ければ「旅の記録」（期間は隣に別に出る）
    static func tripTitle(of trip: Trip) -> String {
        if let name = trip.name, !name.isEmpty { return name }
        let place = LocationMatch.display(trip.place)
        guard !place.isEmpty else { return L("旅の記録", "A trip") }
        return L("\(place)の旅", "Trip to \(place)")
    }

    /// 読み上げの題（「旅、金沢」）。画面の題から「の旅」を落としたので、読み上げで旅だと分かるようにする
    static func spokenTitle(of trip: Trip) -> String {
        L("旅、\(title(of: trip))", "Trip, \(title(of: trip))")
    }

    // MARK: - 期間

    /// 期間の範囲（板「2026.09.12 — 09.14」）。
    ///
    /// - 同じ日なら1つだけ（「2026.09.12 — 09.12」は範囲に見えない）
    /// - **年をまたいだら終わりにも年を書く**（「2025.12.30 — 01.02」だと
    ///   1月2日がどの年か読めない）
    static func dateRange(from start: Date, to end: Date) -> String {
        let first = format(start, "yyyy.MM.dd")
        if utcCalendar.isDate(start, inSameDayAs: end) { return first }
        let sameYear = utcCalendar.component(.year, from: start) == utcCalendar.component(.year, from: end)
        return "\(first) — \(format(end, sameYear ? "MM.dd" : "yyyy.MM.dd"))"
    }

    /// 日ごとの段の日付（板「09.12」）
    static func monthDay(_ date: Date) -> String { format(date, "MM.dd") }

    /// 「3日間」。英語は1日だけ単数
    static func daysLabel(_ days: Int) -> String {
        L("\(days)日間", days == 1 ? "1 day" : "\(days) days")
    }

    /// 暦の上で何日離れているか（同じ日なら0）。
    ///
    /// **経過秒を 86,400 で割らない。** 投稿日で代用した写真は時刻を持つので、
    /// 5/1 20:00 と 5/3 08:00 は36時間＝「1日半」だが、旅としては3日目
    static func calendarDays(from start: Date, to date: Date) -> Int {
        let from = utcCalendar.startOfDay(for: start)
        let to = utcCalendar.startOfDay(for: date)
        return utcCalendar.dateComponents([.day], from: from, to: to).day ?? 0
    }

    // MARK: - 数

    /// 撮影地の数（板の「撮影地」の枠）。**同じ名前は1つ**（前後の空白は無視）
    static func placeCount(of photos: [Photo]) -> Int {
        Set(photos.compactMap { $0.location?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }).count
    }

    /// 移動（直線）の枠の数字。数えられない（座標のある写真が2枚未満）なら「—」。
    /// **0 km と「数えられない」を混ぜない**——同じ場所で2枚撮った旅は本当に 0 km
    static func distanceText(_ kilometers: Double?) -> String {
        guard let kilometers else { return "—" }
        return TravelDistance.formatted(kilometers)
    }

    /// 旅の一冊の数の段に「移動（直線）」を出すか（2026-10-21 判断・run 609 の 30）。
    /// **数えられない（「—」）と、丸めて 0 km の旅は出さない**——「0 km」「—」だけの欄は作りかけに見えた。
    /// 同じ場所で撮った旅は本当に 0 km だが、0 は実績にならない（マイページの旅の記録と同じ決まり）
    static func showsDistance(_ kilometers: Double?) -> Bool {
        guard let kilometers else { return false }
        return TravelDistance.formatted(kilometers) != "0"
    }

    // MARK: - 日ごとの段

    struct Day: Equatable {
        /// 旅の何日目か（1から）
        let number: Int
        let date: Date
        /// その日でいちばん多い撮影地。無ければ空
        let place: String
        /// 時間順
        let photos: [Photo]
    }

    /// 日ごとに分ける（板の DAY 1 / 09.12 の段）。**撮っていない日は段を作らない**
    static func days(of trip: Trip) -> [Day] {
        var result: [Day] = []
        var current: [Photo] = []
        var currentNumber = 0
        var currentDate = trip.start
        func flush() {
            guard !current.isEmpty else { return }
            result.append(Day(number: currentNumber, date: currentDate,
                              place: mainPlace(of: current), photos: current))
            current = []
        }
        for photo in trip.photos {
            let date = day(of: photo, in: trip.timeZone) ?? trip.start
            let number = calendarDays(from: trip.start, to: date) + 1
            if number != currentNumber { flush(); currentNumber = number; currentDate = date }
            current.append(photo)
        }
        flush()
        return result
    }

    // MARK: - ページの行（画面外を読まないため）

    /// 写真どうしの間（札 #859・2026-12-09 owner 承認: 前の 20 から広げた。案の頁の 28）
    static let pageSpacing: Double = 28
    /// 2枚並びの上下の間（案の頁の 18。並びが1枚より詰まって見えるので狭める）
    static let pairSpacing: Double = 18
    /// 段と段の間（札 #859: 前の 36 から広げた。案の頁の 56。日の区切りを読みやすく）
    static let daySpacing: Double = 56

    /// ページを**平らな1列**にしたときの1行。
    ///
    /// **一冊の全ページを一度に作らない（2026-10-02）。** 日の段を入れ子の `VStack` で並べると、
    /// 開いた瞬間に全ページの `RemoteImage` が作られ、画面外の元画像まで一度に読んでいた。
    /// 平らな行にして `LazyVStack(spacing: 0)` に並べ、間は行ごとの `topSpacing` で取る。
    ///
    /// 札 #859: 題も文も曲も無い縦長の写真が2枚続く所は、2枚を横に並べた1行（`pair`）にする（`TripBookReading.slots`）
    struct PageRow: Identifiable, Equatable {
        enum Kind: Equatable {
            case header(Day)
            case page(Photo, dayPlace: String)
            case pair(Photo, Photo)
        }
        let id: String
        let kind: Kind
        /// この行の上に空ける高さ（見出しは `headerLead`。見出しのすぐ下の写真は 0 で、間は見出しの下の余白で取る）
        let topSpacing: Double
        /// この行の下に空ける高さ（日の終わりの行だけ。次の日の見出しまでの間 `daySpacing − headerLead`）
        var bottomSpacing: Double = 0
    }

    /// 見出しの行の中の上の余白（札 #859・Mac run 2247 の 34e）。日めくりと「たどった場所」の行は、見出しの行の上端を
    /// 上のバーの下端へ送る（`scrollTo(anchor: .top)`）。前は日の間（56）が見出しの行の上の余白に入っていて、1日目は
    /// 余白 0 でバーの真下に詰まり、2日目からは 56 空いた。日の間は前の日の終わりの行の下へ移し、見出しの行には
    /// どの日も同じ 12 だけ持たせる（眉がバーの下に余白をもって止まる）
    static let headerLead: Double = 12

    static func pageRows(of days: [Day]) -> [PageRow] {
        var rows: [PageRow] = []
        for day in days {
            if !rows.isEmpty { rows[rows.count - 1].bottomSpacing = daySpacing - headerLead }
            rows.append(PageRow(id: "day-\(day.number)", kind: .header(day), topSpacing: headerLead))
            for (slot, spacing) in TripBookReading.spacedSlots(day.photos.map { TripBookReading.item($0, dayPlace: day.place) }) {
                switch slot {
                case .single(let index):
                    let photo = day.photos[index]
                    rows.append(PageRow(id: "photo-\(photo.id)", kind: .page(photo, dayPlace: day.place),
                                        topSpacing: spacing))
                case .pair(let left, let right):
                    let a = day.photos[left], b = day.photos[right]
                    rows.append(PageRow(id: "pair-\(a.id)-\(b.id)", kind: .pair(a, b), topSpacing: spacing))
                }
            }
        }
        return rows
    }

    // MARK: - ルート図

    struct RouteStop: Equatable {
        /// その撮影地に着いた日（旅の何日目か）
        let day: Int
        let place: String
    }

    /// ルート図の点（板「DAY 1 · 金沢」）。通った順に、**同じ場所が続いたらまとめる**。
    ///
    /// **2か所以上のときだけ返す。** 点が1つの「足取り」はかえって壊れて見える
    /// （実機の絵で確認）。呼ぶ側は `isEmpty` で出し分ける。
    static func routeStops(of trip: Trip) -> [RouteStop] {
        let stops = routeWalk(of: trip).stops
        return stops.count >= 2 ? stops : []
    }

    /// 通った場所の並び（`routeStops` の元。1か所でも返す）と、写真ごとにそのうちのどこに居たか（`stops` の番号）。
    /// 撮影地の無い写真は、直前に居た場所のもの（最初の撮影地より前なら、最初の場所）
    static func routeWalk(of trip: Trip) -> (stops: [RouteStop], stopOfPhoto: [Int]) {
        var stops: [RouteStop] = []
        var stopOfPhoto: [Int] = []
        for photo in trip.photos {
            if let place = photo.location?.trimmingCharacters(in: .whitespacesAndNewlines),
               !place.isEmpty, stops.last?.place != place {
                stops.append(RouteStop(day: dayNumber(of: photo, in: trip), place: place))
            }
            stopOfPhoto.append(max(0, stops.count - 1))
        }
        return (stops, stopOfPhoto)
    }

    /// その写真が旅の何日目か（1から）
    static func dayNumber(of photo: Photo, in trip: Trip) -> Int {
        calendarDays(from: trip.start, to: TripBook.day(of: photo, in: trip.timeZone) ?? trip.start) + 1
    }

    /// 図に載せる点を `limit` 個まで間引く。**最初と最後は必ず残す**
    /// （どこから始まってどこで終わったか、が図のいちばんの情報）。
    /// 幅 350pt に地名の札を並べると、5つ目から重なる。
    ///
    /// **まとめたあとに2か所未満なら空を返す**（呼ぶ側は `isEmpty` で図を出さない。
    /// `routeStops` と同じ約束）。行き来した旅（A,B,A,B,A,B,A）は間引くと
    /// A,A,A,A になり、点1つの図になる
    static func sampledStops(_ stops: [RouteStop], limit: Int = 4) -> [RouteStop] {
        sampledStopIndices(stops, limit: limit).map { stops[$0] }
    }

    /// `sampledStops` が残す点の、元の並びの中の番号（線をなぞるとき、抜いた場所の写真が線のどこに居るかを引く・`TripRouteTrace`）
    static func sampledStopIndices(_ stops: [RouteStop], limit: Int = 4) -> [Int] {
        guard stops.count > limit, limit >= 2 else { return Array(stops.indices) }
        let last = stops.count - 1
        let picked = (0..<limit).map { index in
            Int((Double(index) * Double(last) / Double(limit - 1)).rounded())
        }
        // **間引いたあとにも隣の同名をまとめる。** 行って戻った旅（A,B,A,B,C）は
        // 間の点を抜くと B,B が隣り合い、同じ地名の点が2つ並ぶ。
        // 終点の並びは**最後の1つ**を残す（終点の DAY は旅の終わりの日）
        var result: [Int] = []
        for (index, stop) in picked.enumerated() {
            if let previous = result.last, stops[previous].place == stops[stop].place {
                if index == picked.count - 1, result.count >= 2 {
                    result[result.count - 1] = stop
                }
                continue
            }
            result.append(stop)
        }
        return result.count >= 2 ? result : []
    }

    // MARK: - 共有

    /// 共有で配る文。
    ///
    /// 🔴 **URL は入れない。** 旅の一冊はアプリの中でその場で組み立てる
    /// ものでサイトに対応するページが無い（サイトの `/trips` は旅行プランの
    /// 画面で別物）。推測で URL を作ると**開けないリンクを配る**
    static func shareText(of trip: Trip) -> String {
        let count = PhotoMapViewModel.photoCountLabel(trip.photos.count)
        return "\(tripTitle(of: trip))\n\(dateRange(from: trip.start, to: trip.end))\u{2002}\(daysLabel(trip.days))\u{2002}\(count)"
    }

    // MARK: - 下回り

    static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}

extension TravelDistance {

    /// 旅の一冊の「移動（直線）」（km）。**座標と日時を持つ写真が2枚未満なら nil**
    /// ——`total` はそのとき 0 を返すので、「0 km」と「数えられない」を
    /// 見分けられない。
    ///
    /// つなぐ順は**旅の一冊と同じ**（`TripBook.inOrder`・`trip.timeZone` の暦日）。
    /// ルート図・日の段と同じ順でつなぐので、図と数字が食い違わない。
    /// プロフィールの合計（`total`）は Web に合わせた別の並び
    static func countableTotal(of photos: [Photo], timeZone: TimeZone) -> Double? {
        let countable = TripBook.inOrder(photos, timeZone: timeZone)
            .filter { $0.coords != nil && TripBook.day(of: $0, in: timeZone) != nil }
        return countable.count >= 2 ? connect(countable) : nil
    }
}
