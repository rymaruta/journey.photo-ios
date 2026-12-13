import Foundation

/// 見頃の前線（地図の「見頃」・2026-12-14 判断、デザインの板の頁22 案2）。
///
/// みんなの写真のうち、**撮影日がこの7週間**で、題、説明、タグに紅葉、雪、桜の言葉がある写真を数え、
/// どこで撮られているかを週ごとに地図へ出す。「今週」がいま見頃の所、前の週ほど薄く出し、
/// 7週を順に流すと前線の動きが見える。
///
/// - 通信しない。地図がもう持っている写真（`PhotoMapViewModel.photos`、ブロックした人の分は落としてある）だけを使う。
///   データの形は変えない
/// - **撮影日の分からない写真は入れない**（投稿した日は撮影日ではない・`ShootingTime` と同じ約束）
/// - 画面を持たない層（`MapKit` を読まない）なので、Linux の `swift test` で確かめられる
enum SeasonFront {

    /// 前線を出す見どころ
    enum Kind: String, CaseIterable, Identifiable, Hashable {
        case autumnLeaves, snow, cherry

        var id: String { rawValue }

        /// 画面に出す名前
        var label: String {
            switch self {
            case .autumnLeaves: return L("紅葉", "Autumn leaves")
            case .snow: return L("雪", "Snow")
            case .cherry: return L("桜", "Cherry blossoms")
            }
        }

        /// 印の色（頁22の案の模型の色）。地図の上に光としてだけ置き、字には使わない
        var rgb: UInt32 {
            switch self {
            case .autumnLeaves: return 0xE0703A
            case .snow: return 0xE8F0FF
            case .cherry: return 0xF2A7C3
            }
        }

        /// 見つける言葉。**長い言葉と短い言葉の両方を持つ**（「雪景色」は「雪」でも当たる）。
        /// 英語は小文字で比べる
        var words: [String] {
            switch self {
            case .autumnLeaves:
                return ["紅葉", "もみじ", "モミジ", "黄葉", "イチョウ", "いちょう", "銀杏並木",
                        "autumn leaves", "fall foliage", "autumn colors", "koyo"]
            case .snow:
                return ["雪", "樹氷", "霧氷", "snow"]
            case .cherry:
                return ["桜", "さくら", "サクラ", "花見", "cherry blossom", "sakura"]
            }
        }

        /// その月にいちばん見頃らしい種類（写真の数が同じときに先に出す順）。北半球の暦
        static func inSeason(month: Int) -> [Kind] {
            switch month {
            case 3, 4, 5: return [.cherry, .autumnLeaves, .snow]
            case 9, 10, 11: return [.autumnLeaves, .snow, .cherry]
            case 12: return [.autumnLeaves, .snow, .cherry]
            case 1, 2: return [.snow, .cherry, .autumnLeaves]
            default: return [.autumnLeaves, .snow, .cherry]
            }
        }
    }

    /// 遡る週の数（6週前から今週まで）
    static let weekCount = 7
    /// 今週の番号（0 が6週前）
    static let thisWeek = weekCount - 1
    /// 場所をまとめる升目（度）。**約 50km**——県の中の地方くらいの大きさで、前線の動きが読める
    static let cellDegrees = 0.5

    // MARK: - 写真を読む

    /// その写真に写っている見どころ。題、説明、タグから読む（撮影地の名前は読まない——「雪谷」を雪にしない）
    static func kinds(of photo: Photo) -> Set<Kind> {
        var text = (photo.tags ?? []).joined(separator: " ")
        text += " " + photo.displayTitle
        text += " " + photo.paragraphs.joined(separator: " ")
        let lowered = text.lowercased()
        return Set(Kind.allCases.filter { kind in kind.words.contains { lowered.contains($0.lowercased()) } })
    }

    /// 撮影日が今日から何日前か（今日は 0）。撮影日が読めない写真は nil
    static func daysAgo(_ photo: Photo, now: Date, calendar: Calendar = .current) -> Int? {
        guard let ymd = GallerySort.takenDay(photo) else { return nil }
        var parts = DateComponents()
        parts.year = ymd / 10_000
        parts.month = ymd / 100 % 100
        parts.day = ymd % 100
        guard let taken = calendar.date(from: parts) else { return nil }
        let today = calendar.startOfDay(for: now)
        return calendar.dateComponents([.day], from: taken, to: today).day
    }

    /// 何週目に入るか（0 が6週前、6 が今週＝この7日間）。7週より前と、2日以上先の日付は nil。
    /// 時差で「明日」になった写真（1日先）は今週に入れる
    static func week(daysAgo: Int) -> Int? {
        guard daysAgo >= -1 else { return nil }
        let back = max(0, daysAgo) / 7
        guard back < weekCount else { return nil }
        return thisWeek - back
    }

    // MARK: - まとめる

    /// 地図の1か所（升目1つ）
    struct Place: Identifiable, Equatable {
        /// 升目の鍵（"35.5,139.5"）
        let id: String
        /// 写真の座標の平均（印を置く所）
        let latitude: Double
        let longitude: Double
        /// 撮影地の名前（いちばん多く書かれていたもの）。無ければ nil
        let name: String?
        /// 週ごとの枚数（`weekCount` 個、0 が6週前）
        let counts: [Int]
        /// その週の写真（新しい撮影日から）
        let photosByWeek: [[Photo]]

        /// 写真は id で比べる（ブロックで同じ数の別の写真に替わった回も見落とさない）
        static func == (lhs: Place, rhs: Place) -> Bool {
            lhs.id == rhs.id && lhs.name == rhs.name
                && lhs.photosByWeek.map { $0.map(\.id) } == rhs.photosByWeek.map { $0.map(\.id) }
        }

        /// その週までに写真があったか（前線が通った所）
        func reached(by week: Int) -> Bool { counts.prefix(week + 1).contains { $0 > 0 } }

        /// その週に写真がある最後の週から何週たったか（その週に写真があれば 0）。無ければ nil
        func weeksSinceLast(at week: Int) -> Int? {
            guard week >= 0, week < counts.count else { return nil }
            for back in 0...week where counts[week - back] > 0 { return back }
            return nil
        }
    }

    /// 1つの種類の前線
    struct Front: Equatable {
        let kind: Kind
        let places: [Place]
        /// 週ごとの枚数の合計
        let totals: [Int]

        var total: Int { totals.reduce(0, +) }

        /// その週でいちばん写真の多い所（同じ数なら北から・毎回同じ結果にする）。その週に1枚も無ければ nil
        func head(at week: Int) -> Place? {
            places
                .filter { week < $0.counts.count && $0.counts[week] > 0 }
                .max { a, b in
                    if a.counts[week] != b.counts[week] { return a.counts[week] < b.counts[week] }
                    if a.latitude != b.latitude { return a.latitude < b.latitude }
                    return a.id > b.id
                }
        }

        /// 写真のある一番新しい週（今週に無ければ先週…）。無ければ nil
        var latestWeek: Int? { totals.lastIndex { $0 > 0 } }
    }

    /// 地図がもう持っている写真から、種類ごとの前線を作る（写真が変わったときだけ呼ぶ）
    struct Snapshot: Equatable {
        /// 写真のある種類だけ。並びはその月の見頃の順（`Kind.inSeason`）のうち、写真の多い順
        let fronts: [Front]

        static var empty: Snapshot { Snapshot(fronts: []) }

        func front(_ kind: Kind) -> Front? { fronts.first { $0.kind == kind } }
    }

    static func snapshot(_ photos: [Photo], now: Date, calendar: Calendar = .current) -> Snapshot {
        // 種類ごと、升目ごと、週ごとに分ける
        var buckets: [Kind: [String: [Int: [Photo]]]] = [:]
        var sums: [Kind: [String: (lat: Double, lng: Double, n: Int)]] = [:]
        for photo in photos {
            guard let coords = photo.coords else { continue }
            let kinds = kinds(of: photo)
            guard !kinds.isEmpty, let days = daysAgo(photo, now: now, calendar: calendar),
                  let week = week(daysAgo: days) else { continue }
            let key = cellKey(lat: coords.lat, lng: coords.lng)
            for kind in kinds {
                buckets[kind, default: [:]][key, default: [:]][week, default: []].append(photo)
                let s = sums[kind, default: [:]][key] ?? (0, 0, 0)
                sums[kind, default: [:]][key] = (s.lat + coords.lat, s.lng + coords.lng, s.n + 1)
            }
        }
        let month = calendar.component(.month, from: now)
        let order = Kind.inSeason(month: month)
        var fronts: [Front] = []
        for kind in Kind.allCases {
            guard let cells = buckets[kind] else { continue }
            let places = cells.map { key, weeks -> Place in
                let s = sums[kind]?[key] ?? (0, 0, 1)
                let photosByWeek = (0..<weekCount).map { w in
                    (weeks[w] ?? []).sorted { (GallerySort.takenDay($0) ?? 0) > (GallerySort.takenDay($1) ?? 0) }
                }
                return Place(id: key,
                             latitude: s.lat / Double(max(1, s.n)),
                             longitude: s.lng / Double(max(1, s.n)),
                             name: commonName(photosByWeek.flatMap { $0 }),
                             counts: photosByWeek.map(\.count),
                             photosByWeek: photosByWeek)
            }
            .sorted { $0.id < $1.id }
            let totals = (0..<weekCount).map { w in places.reduce(0) { $0 + $1.counts[w] } }
            fronts.append(Front(kind: kind, places: places, totals: totals))
        }
        // 今週の多い順、同じなら7週の合計、同じならその月の見頃の順
        fronts.sort { a, b in
            if a.totals[thisWeek] != b.totals[thisWeek] { return a.totals[thisWeek] > b.totals[thisWeek] }
            if a.total != b.total { return a.total > b.total }
            return (order.firstIndex(of: a.kind) ?? 0) < (order.firstIndex(of: b.kind) ?? 0)
        }
        return Snapshot(fronts: fronts)
    }

    /// 升目の鍵（左下の角）
    static func cellKey(lat: Double, lng: Double) -> String {
        let la = (lat / cellDegrees).rounded(.down) * cellDegrees
        let ln = (lng / cellDegrees).rounded(.down) * cellDegrees
        return "\(la),\(ln)"
    }

    /// いちばん多く書かれた撮影地の名前（画面の書き方 `LocationMatch.display`）。同じ数なら新しい写真の方
    static func commonName(_ photos: [Photo]) -> String? {
        var counts: [String: Int] = [:]
        var first: [String: Int] = [:]
        for (i, photo) in photos.enumerated() {
            guard let raw = photo.location, !raw.isEmpty else { continue }
            let name = LocationMatch.display(raw)
            guard !name.isEmpty else { continue }
            counts[name, default: 0] += 1
            if first[name] == nil { first[name] = i }
        }
        return counts.max { a, b in
            if a.value != b.value { return a.value < b.value }
            return (first[a.key] ?? 0) > (first[b.key] ?? 0)
        }?.key
    }

    // MARK: - 画面の言葉

    /// 週の名前（「今週」「先週」「2週前」…）
    static func weekLabel(_ week: Int) -> String {
        switch thisWeek - week {
        case 0: return L("今週", "This week")
        case 1: return L("先週", "Last week")
        case let back: return L("\(back)週前", "\(back) weeks ago")
        }
    }

    /// 札の写真の数の行（「この7日間の写真 12枚」「先週の写真 3枚」）
    static func countLine(week: Int, count: Int) -> String {
        if week == thisWeek { return L("この7日間の写真 \(count)枚", "\(englishPhotos(count)) in the last 7 days") }
        return L("\(weekLabel(week))の写真 \(count)枚", "\(englishPhotos(count)) \(weekLabel(week).lowercased())")
    }

    /// 英語の枚数（1枚のときは「1 photo」）
    private static func englishPhotos(_ count: Int) -> String {
        count == 1 ? "1 photo" : "\(count) photos"
    }

    /// 写真の無い週の行（「今週の紅葉の写真はまだありません」）
    static func emptyWeekLine(kind: Kind, week: Int) -> String {
        if week == thisWeek {
            return L("この7日間の\(kind.label)の写真はまだありません", "No photos of \(kind.label.lowercased()) in the last 7 days")
        }
        return L("\(weekLabel(week))の\(kind.label)の写真はありません", "No photos of \(kind.label.lowercased()) \(weekLabel(week).lowercased())")
    }

    /// 1枚も無いときの行
    static var nothingLine: String {
        L("この7週間に撮られた紅葉、雪、桜の写真はまだありません", "No photos of autumn leaves, snow or cherry blossoms in the last 7 weeks")
    }

    /// 印の濃さ（0〜1）。その週に写真があれば 1、前の週ほど薄く、3週より前は出さない
    static func strength(_ place: Place, at week: Int) -> Double {
        guard let back = place.weeksSinceLast(at: week) else { return 0 }
        switch back {
        case 0: return 1
        case 1: return 0.55
        case 2: return 0.35
        case 3: return 0.2
        default: return 0
        }
    }

    /// 印の大きさ（pt）。枚数が多いほど大きく、上限あり
    static func glowSize(count: Int) -> Double {
        min(64, 28 + Double(max(0, count - 1)) * 6)
    }

    // MARK: - 寄せる範囲

    /// 前線へ寄せる枠。その週までに写真のあった所のうち、**見頃の先頭から 12° の中**だけを収める
    /// （海外の1枚で地球儀まで引かない）。どの週にも写真が無ければ nil
    static func frame(_ front: Front, week: Int) -> MapFraming.Frame? {
        let anchorWeek = front.head(at: week) != nil ? week : (front.latestWeek ?? week)
        guard let head = front.head(at: anchorWeek) else { return nil }
        let near = front.places.filter {
            strength($0, at: week) > 0 || $0.id == head.id
        }.filter { abs($0.latitude - head.latitude) <= 12 && abs($0.longitude - head.longitude) <= 12 }
        let lats = near.map(\.latitude), lngs = near.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLng = lngs.min(), let maxLng = lngs.max() else { return nil }
        return MapFraming.Frame(latitude: (minLat + maxLat) / 2,
                                longitude: (minLng + maxLng) / 2,
                                latitudeSpan: max(frameMinimumSpan, (maxLat - minLat) * MapFraming.padding),
                                longitudeSpan: max(frameMinimumSpan, (maxLng - minLng) * MapFraming.padding))
    }

    /// 前線へ寄せるときのいちばん狭い幅（度）。1か所だけでも周りの県が見えるくらい
    static let frameMinimumSpan = 3.0
}
