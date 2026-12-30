import Foundation

/// 端末の写真ライブラリの1枚（`PHAsset` を写したもの）。
///
/// **画像は持たない。** 旅を探すのに要るのは日時と位置だけで、本体は
/// 選んだ写真だけを最後に読む（`PhotoLibrary.imageData`）
struct LibraryShot: Equatable, Hashable, Sendable {
    /// `PHAsset.localIdentifier`
    let id: String
    let date: Date
    let lat: Double?
    let lng: Double?

    var coords: Photo.Coords? {
        guard let lat, let lng else { return nil }
        return Photo.Coords(lat: lat, lng: lng)
    }
}

/// 写真ライブラリから見つけた旅の1つ。
struct LibraryTrip: Identifiable, Equatable {

    /// 旅の1日。**写真のある日だけ**を持つ（撮らなかった中日は飛ぶ）
    struct Day: Identifiable, Equatable {
        /// 撮影日（`YYYY-MM-DD`・**撮った土地の時間帯**＝`LibraryTrip.timeZone`）。投稿済みの写真の撮影日と突き合わせる
        let key: String
        /// 旅の何日目か（1始まり・**暦の日で数える**）。撮らなかった日も数に入る
        /// ——3日目に撮らず4日目に撮ったら「DAY 4」
        let number: Int
        let month: Int
        let day: Int
        /// 日時順
        let shots: [LibraryShot]
        /// その日の代表点（位置のある写真でいちばん多い約10kmの升の平均）。無ければ nil
        let center: Photo.Coords?

        var id: String { key }
    }

    /// いちばん古い写真の id（旅の印）
    let id: String
    /// 日時順（古い順）
    let shots: [LibraryShot]
    /// 最初と最後の「旅先」（家から50km以上）の写真の日時
    let start: Date
    let end: Date
    let days: [Day]
    /// 旅の代表点（位置のある写真でいちばん多い約10kmの升の平均）。旅の名前を引くのに使う
    let center: Photo.Coords?
    /// 日を切る時間帯。**撮った土地の時間帯**（`LibraryTrips.find` の注記）
    let timeZone: TimeZone
    /// `timeZone` が本当の時間帯か（地名を引いて分かった・試験で渡した）。false なら目安
    /// （経度の目安か端末の時間帯）。投稿済みの日の突き合わせで前後1日を許すかを決める
    var zoneIsKnown: Bool = false
    /// もう投稿したコマの数（札 #710 の案2・`DeviceTrips.remaining`）。0 なら、まだ1枚も載せていない旅。
    /// 1 以上の旅は `shots` に**まだ載せていないコマだけ**を持つ
    var postedCount: Int = 0
    /// 最後の旅先の写真のあとに、家の近く（50km 以内）で撮った写真がある＝もう帰っている。
    /// 旅の下書きを帰った日のうちに出してよいかを決める（`DevelopTrips.isBackHome`）
    var hasPhotoBackHome: Bool = false
    /// 家の近く（`LibraryTrips.nearHomeKm` 以内）で撮った写真。日付だけで集めた一冊（`ofDays`）にだけ入る
    /// ——`find` の旅は、家から 50km 以上の写真だけでできている
    var nearHomeIds: Set<String> = []
    /// 近くかを見た家が確かか（`LibraryTrips.Home.isSure`）。確かでなければ、はじめの選びは減らさず、位置だけを付けない
    /// ——旅先の宿と取り違えていても、旅の写真が選びから消えない。家だったときは、家の位置を公開しない
    var isHomeSure: Bool = true

    /// はじめの選びから外す、家の近くの写真
    var skippedIds: Set<String> { isHomeSure ? nearHomeIds : [] }

    /// 旅先と見てよい写真（位置のある写真から、家の近くを除いたもの）。はじめの選びに使う
    var awayShots: [LibraryShot] { skippedIds.isEmpty ? locatedShots : locatedShots.filter { !skippedIds.contains($0.id) } }

    /// 位置のある写真（日時順）。位置の無い写真は**旅の写真かどうか確かでない**
    /// （同じ時間に家で撮った・ほかのアプリで保存した）ので、表紙・最初の選びに使わない
    var locatedShots: [LibraryShot] { shots.filter { $0.coords != nil } }

    /// 表紙。**位置のある写真の真ん中あたりの1枚**（初日の朝の1枚は駅や車内になりやすい）
    var cover: LibraryShot? {
        let located = locatedShots
        return located.isEmpty ? nil : located[located.count / 2]
    }
}

/// 画面の押し込み（`navigationDestination(item:)`）に使う。**同じ旅は id で決まる**
/// （等しい旅は同じ id なので、id だけで混ぜても `==` と食い違わない）
extension LibraryTrip: Hashable {
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// 写真ライブラリの写真から旅を見つける。**端末の中だけで決める**（どこにも送らない）。
///
/// `TripBook` は投稿済みの写真を日付だけで束ねる（場所では切らない）。こちらは
/// **まだ投稿していない山から旅を拾う**ので、家の近くの日常の写真を落とす必要がある。
/// そのために場所を見る:
///
/// 1. **家**を決める（渡されなければ、位置のある写真が**いちばん多くの日にある**約10kmの升・`home(of:)`）
/// 2. 家から **50km 以上**離れた位置のある写真を「旅先」とする
/// 3. 旅先の写真を日時順に並べ、前の旅先の写真から `TripBook.maxGapDays` を
///    **超えて**空いたら別の旅（区切りの幅は TripBook と同じ）
/// 4. 旅の期間に入る**位置の無い写真**も含める（機内モード・位置を切ったカメラ）。
///    ただし並べるだけで、枚数の数え・表紙・最初の選びには使わない
/// 5. **位置のある写真が5枚未満なら旅にしない**（たまたま遠くで撮った数枚を「旅」と呼ばない）
/// 6. **`maxDays` 日を超えるまとまりは、そのままでは旅にしない**（引っ越した人は前の家が
///    「家」になり、新しい家の日常が何か月もつながる）。捨てずに、まとまりの中で
///    いちばん写真の多い約10kmの升を仮の家にして、**その期間の写真だけで1段だけ**探し直す
///    （新しい家から出かけた本当の旅が残る）。本当の家も家のまま扱うかは、そこへ行く
///    頻度で決める（`homesKeptInRetry`・2026-10-02 判断）。探し直しても長すぎるまとまりは捨てる
///
/// スクリーンショットはここへ来る前に外す（`PhotoLibrary.shots`）。
/// MainActor に置かない——試験から呼び、画面は MainActor の外で回す。
enum LibraryTrips {

    /// 旅先と見なす家からの距離（km）
    static let awayKm = 50.0
    /// 一つの旅に要る最小の枚数（位置のある写真で数える）
    static let minShots = 5
    /// 旅の長さの上限（日）。最初と最後の旅先の写真の間がこれを超えたら旅にしない
    static let maxDays = 30
    /// 家を推す升の細かさ（度）。0.1度 ≒ 約10km
    static let cellDegrees = 0.1
    /// 家の近くと見なす距離（km）。ここで撮った写真は、日付だけで集めた一冊のはじめの選びから外し、町の名前と位置も付けない
    static let nearHomeKm = 3.0
    /// 離れた所でも撮っている人の家を、確かと見る日数。新しい端末では、家の2日より4日の旅先の方が日が多い
    static let sureHomeDays = 14

    /// 日の切り方（**2026-10-07 判断: 撮った土地の時間帯で切る**）。
    ///
    /// 投稿した写真の撮影日は EXIF の撮った土地の壁時計（`ImagePreparer.takenOn`）で、
    /// 一冊はそれで日を数える（`TripBook.day(of:)`）。ここを端末の時間帯で切ると、
    /// 海外の旅で選ぶ画面の「DAY n」と一冊の日がずれ、投稿済みの日の突き合わせも外れた
    /// （パリの 9/12 20:00 は日本の端末では 9/13 03:00）。
    ///
    /// - `timeZone` を渡せばすべての旅をそれで切る（試験）
    /// - 渡さなければ目安で切る（`guessedTimeZone`: 国内・近くの旅は端末の時間帯、
    ///   はっきり外国の旅だけ経度の目安）。地名を引いたときに分かる本当の時間帯
    ///   （`CLPlacemark.timeZone`）は、後から `recut` / `applyingZones` で切り直す
    static func find(_ shots: [LibraryShot],
                     home: (lat: Double, lng: Double)? = nil,
                     timeZone: TimeZone? = nil,
                     deviceTimeZone: TimeZone = .current) -> [LibraryTrip] {
        let homePoint: Photo.Coords
        let isSure: Bool
        if let home {
            homePoint = Photo.Coords(lat: home.lat, lng: home.lng)
            isSure = true
        } else if let guessed = Self.home(of: shots) {
            homePoint = guessed.center
            isSure = guessed.isSure
        } else {
            // 位置のある写真が1枚も無い——どこが旅先か決められない
            return []
        }
        return search(shots, homes: [homePoint], knowsHome: isSure, timeZone: timeZone, device: deviceTimeZone, retries: 1)
            .sorted { $0.start > $1.start }
    }

    /// 写真から推した家
    struct Home: Equatable, Sendable {
        /// 約10kmの升の、写真の平均の位置（旅先かどうかを分ける）
        let center: Photo.Coords
        /// その升の中でいちばん多くの日にある、約1kmの升の平均の位置（家の近くの写真を見分ける）
        let spot: Photo.Coords
        /// その升に写真のある日の数
        let days: Int
        /// 確かか。50km 以上離れた所で撮っていないか、`sureHomeDays` 日以上あって、離れたどの升よりも2倍以上の日に写真がある。
        /// 確かでなければ「もう帰った」を急がず（`hasPhotoBackHome`）、家の近くの写真をはじめの選びから外さない（`skippedIds`）
        /// ——旅先を家と取り違えると、旅の最中に、家で撮った写真を旅として出してしまう。
        /// 位置を付けない判定（`nearHomeIds`）には、確かでなくても使う
        let isSure: Bool
    }

    /// 家を推す。**枚数ではなく、写真のある日の数で選ぶ**（2026-12-29）。枚数で選ぶと、端末を替えたばかりの人が
    /// 旅先の町で300枚撮った回に、旅先が家になり、本当の家の写真が「旅」になった。
    /// 同じ日数なら、最初の写真から最後の写真までが長い升、それも同じなら枚数の多い升
    static func home(of shots: [LibraryShot], timeZone: TimeZone = .current) -> Home? {
        let located = shots.filter { $0.coords != nil }
        guard let first = located.first else { return nil }
        // 日の切れ目は端末の時間帯で1つに決める（数えるのは何日あるかだけなので、夏時間の1時間は気にしない）
        let offset = Double(timeZone.secondsFromGMT(for: first.date))
        let cells = dayCells(located, degrees: cellDegrees, offset: offset)
        guard let best = cells.max(by: isLessHomelike) else { return nil }
        let spots = dayCells(best.shots, degrees: cellDegrees / 10, offset: offset)
        let farDays = cells.filter { TravelDistance.kilometers(from: best.center, to: $0.center) >= awayKm }.map(\.days).max() ?? 0
        return Home(center: best.center, spot: spots.max(by: isLessHomelike)?.center ?? best.center, days: best.days,
                    isSure: farDays == 0 || best.days >= max(sureHomeDays, farDays * 2))
    }

    /// 家を推すための升1つ
    private struct DayCell {
        let cell: Cell
        let shots: [LibraryShot]
        let days: Int
        let span: TimeInterval
        let center: Photo.Coords
    }

    private static func dayCells(_ shots: [LibraryShot], degrees: Double, offset: Double) -> [DayCell] {
        Dictionary(grouping: shots.filter { $0.coords != nil }) { cell(of: $0.coords!, degrees: degrees) }.compactMap { cell, shots in
            guard let center = average(shots.compactMap(\.coords)) else { return nil }
            let times = shots.map(\.date.timeIntervalSince1970)
            let days = Set(times.map { Int((($0 + offset) / 86_400).rounded(.down)) }).count
            return DayCell(cell: cell, shots: shots, days: days, span: (times.max() ?? 0) - (times.min() ?? 0), center: center)
        }
    }

    /// 家らしさの順（同じなら升の小さい方・毎回同じ答え）
    private static func isLessHomelike(_ a: DayCell, _ b: DayCell) -> Bool {
        if a.days != b.days { return a.days < b.days }
        if a.span != b.span { return a.span < b.span }
        if a.shots.count != b.shots.count { return a.shots.count < b.shots.count }
        return (a.cell.lat, a.cell.lng) > (b.cell.lat, b.cell.lng)
    }

    /// 本当の時間帯が分かるまでの目安。
    ///
    /// **経度の目安は夏時間も国の境も知らない**（シカゴの夏は CDT -5 だが目安は -6・
    /// スペインやフランス・中国の西・インドの +5:30 も外れる）。国内や近くの旅では
    /// 端末の時間帯のほうが当たる。そこで、経度の目安と端末の**標準時**（夏時間を除いた差）
    /// が1時間以内なら端末の時間帯を使い、はっきり外国の旅だけ経度の目安を使う（2026-10-07 判断）
    static func guessedTimeZone(longitude: Double, at date: Date, device: TimeZone) -> TimeZone {
        let estimate = estimatedTimeZone(longitude: longitude)
        let deviceStandard = device.secondsFromGMT(for: date) - Int(device.daylightSavingTimeOffset(for: date))
        return abs(estimate.secondsFromGMT(for: date) - deviceStandard) <= 3600 ? device : estimate
    }

    /// 経度から目安の時間帯（経度 15 度で1時間）。**本当の時間帯が分からないときだけ**使う
    /// （夏時間や国の境は分からない）。地名を引いたら `CLPlacemark.timeZone` で切り直す
    static func estimatedTimeZone(longitude: Double) -> TimeZone {
        let hours = max(-12, min(14, Int((longitude / 15).rounded())))
        return TimeZone(secondsFromGMT: hours * 3600) ?? TimeZone(identifier: "UTC")!
    }

    /// 別の時間帯で日を切り直す（地名を引いて本当の時間帯が分かったとき）。
    /// 写真・期間・代表点・id は変えない。切り直した旅の時間帯は本当の時間帯（`zoneIsKnown`）
    static func recut(_ trip: LibraryTrip, timeZone: TimeZone) -> LibraryTrip {
        LibraryTrip(id: trip.id, shots: trip.shots, start: trip.start, end: trip.end,
                    days: days(of: trip.shots, from: trip.start, calendar: makeCalendar(timeZone)),
                    center: trip.center, timeZone: timeZone, zoneIsKnown: true,
                    hasPhotoBackHome: trip.hasPhotoBackHome, nearHomeIds: trip.nearHomeIds, isHomeSure: trip.isHomeSure)
    }

    /// 分かった時間帯（鍵は `lookupKey`）で旅を切り直す。**旅の代表点の鍵を先に見て、
    /// 無ければ日の代表点の鍵**（選ぶ画面は日の地名を引く。代表点の地名が引けていなくても
    /// 日の地名で時間帯が分かる・2026-10-07）。分からない旅・既に本当の時間帯で同じ旅はそのまま
    static func applyingZones(_ trips: [LibraryTrip], zones: [String: TimeZone]) -> [LibraryTrip] {
        guard !zones.isEmpty else { return trips }
        return trips.map { trip in
            let points = [trip.center] + trip.days.map(\.center)
            guard let zone = points.lazy.compactMap({ $0.flatMap { zones[lookupKey($0)] } }).first,
                  !(trip.zoneIsKnown && zone.identifier == trip.timeZone.identifier) else { return trip }
            return recut(trip, timeZone: zone)
        }
    }

    /// 今の一覧の同じ旅（同じ id）。無ければ渡された旅（選ぶ画面が開いたときの値）。
    /// 選ぶ画面はこれで、地名を引いて切り直した旅を読む
    static func current(_ trip: LibraryTrip, in trips: [LibraryTrip]) -> LibraryTrip {
        trips.first { $0.id == trip.id } ?? trip
    }

    private static func makeCalendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// `homes` の**どれからも** `awayKm` 以上離れた写真を旅先として旅を探す。
    /// `retries` は長すぎるまとまりを探し直してよい段の数。
    ///
    /// 探し直しで本当の家も家として扱うかは `homesKeptInRetry` が決める（2026-10-02 判断）。
    /// `knowsHome` は家が確かか（`Home.isSure`）
    private static func search(_ shots: [LibraryShot], homes: [Photo.Coords], knowsHome: Bool,
                               timeZone: TimeZone?, device: TimeZone, retries: Int) -> [LibraryTrip] {
        let located = shots.filter { $0.coords != nil }
        let away = located
            .filter { shot in
                guard let coords = shot.coords else { return false }
                return homes.allSatisfy { TravelDistance.kilometers(from: $0, to: coords) >= awayKm }
            }
            .sorted(by: inOrder)

        // 旅先の写真だけで区切る（位置の無い写真で旅をつなげない——
        // 家で撮った位置の無い写真が2つの旅を1つにしてしまう）
        var spans: [(start: Date, end: Date)] = []
        let maxGap = Double(TripBook.maxGapDays) * 86_400
        for shot in away {
            if let last = spans.last, shot.date.timeIntervalSince(last.end) <= maxGap {
                spans[spans.count - 1].end = shot.date
            } else {
                spans.append((shot.date, shot.date))
            }
        }

        let awayIds = Set(away.map(\.id))
        let unlocated = shots.filter { $0.coords == nil }
        // 見るのはいちばん新しい旅だけ（帰った日の札を出すのはその旅だけ）。旅先の写真は全部この旅の終わりより前なので、
        // あとに位置のある写真があれば、それは家の近くで撮ったもの
        let isBackHome = knowsHome && (spans.last.map { last in located.contains { $0.date > last.end } } ?? false)

        return spans.flatMap { span -> [LibraryTrip] in
            let located = away.filter { $0.date >= span.start && $0.date <= span.end }
            guard span.end.timeIntervalSince(span.start) <= Double(maxDays) * 86_400 else {
                // 長すぎる: そのまとまりでいちばん多い升を仮の家にして、その期間だけで探し直す
                guard retries > 0, let tempHome = busiestCellCenter(of: located) else { return [] }
                let inSpan = shots.filter { $0.date >= span.start && $0.date <= span.end }
                let kept = homesKeptInRetry(homes, shots: inSpan, start: span.start, end: span.end)
                return search(inSpan, homes: [tempHome] + kept, knowsHome: knowsHome, timeZone: timeZone, device: device, retries: retries - 1)
            }
            // 数えるのは位置のある写真だけ（位置の無い写真で5枚に届かせない）
            guard located.count >= minShots else { return [] }
            let ordered = (located + unlocated.filter { $0.date >= span.start && $0.date <= span.end })
                .sorted(by: inOrder)
            guard let first = ordered.first else { return [] }
            let center = busiestCellCenter(of: ordered.filter { awayIds.contains($0.id) })
            // 撮った土地の時間帯（渡されなければ目安・`guessedTimeZone`）
            let zone = timeZone
                ?? center.map { guessedTimeZone(longitude: $0.lng, at: span.start, device: device) }
                ?? device
            return [LibraryTrip(
                id: first.id,
                shots: ordered,
                start: span.start,
                end: span.end,
                days: days(of: ordered, from: span.start, calendar: makeCalendar(zone)),
                center: center,
                timeZone: zone,
                zoneIsKnown: timeZone != nil,
                hasPhotoBackHome: isBackHome && span.end == spans.last?.end
            )]
        }
    }

    /// 投稿済みの写真1枚の撮影日（`YYYY-MM-DD`）と撮影地（約1km に丸めたもの・無ければ nil）
    struct PostedShot: Equatable {
        let key: String
        let coords: Photo.Coords?
        /// 撮影日時（EXIF の `dateTimeOriginal` を `yyyy-MM-ddTHH:mm:ss` の壁時計にしたもの）。無ければ nil。
        /// 端末の一冊のどのコマを載せたかを突き合わせる（札 #710 の案2・`DeviceTrips.remaining`）
        var stamp: String? = nil
    }

    /// 投稿済みの写真の撮影日と重なる旅の日数。一覧で「投稿済みの日があります」を出すのに使う。
    /// `posted` は `postedShots(of:)` で作る。
    ///
    /// **同じ日だけを数える。前後1日のずれを許すのは、旅の時間帯がまだ目安で（`zoneIsKnown` が
    /// false）、しかもその写真の撮影地が旅の代表点から `awayKm` 以内のときだけ**（2026-10-07 判断）。
    /// 投稿済みの写真には家で撮った写真も入るので、誰にでも1日のずれを許すと、旅の翌日に家で
    /// 撮って投稿した1枚で、まだ何も上げていない旅が「投稿済みの日がある旅」に回った。
    /// 撮影地の無い写真には許さない
    static func postedDays(trip: LibraryTrip, posted: [PostedShot]) -> Int {
        guard !posted.isEmpty else { return 0 }
        let exact = Set(posted.map(\.key))
        var nearby: Set<String> = []
        if !trip.zoneIsKnown, let center = trip.center {
            for shot in posted {
                guard let coords = shot.coords,
                      TravelDistance.kilometers(from: center, to: coords) <= awayKm else { continue }
                nearby.insert(shot.key)
            }
        }
        return trip.days.filter { day in
            exact.contains(day.key) || neighborKeys(of: day.key).contains { nearby.contains($0) }
        }.count
    }

    /// この旅の日に当たる投稿だけ。`postedDays(trip:posted: [shot]) > 0` の投稿を選るのと同じ結果。
    ///
    /// 2026-11-23 判断（札 #710 の確かめ役の指摘）: 前は投稿1枚ずつ `postedDays` を呼び、日ごとに
    /// `neighborKeys`（そのたびに Calendar を作る）を回していた——旅の数×投稿の数×日数。棚は投稿のたびに
    /// 計算し直すので、**旅の日と前後の日の鍵は旅ごとに1回だけ作り**、投稿はその鍵で選り分ける
    static func postedOnTrip(_ trip: LibraryTrip, posted: [PostedShot]) -> [PostedShot] {
        guard !posted.isEmpty, !trip.days.isEmpty else { return [] }
        let dayKeys = Set(trip.days.map(\.key))
        // 前後1日のずれを許すのは、時間帯が目安で代表点がある旅だけ（`postedDays` と同じ）
        let nearKeys: Set<String> = (!trip.zoneIsKnown && trip.center != nil)
            ? Set(dayKeys.flatMap { neighborKeys(of: $0) }) : []
        return posted.filter { shot in
            if dayKeys.contains(shot.key) { return true }
            guard nearKeys.contains(shot.key), let center = trip.center, let coords = shot.coords else { return false }
            return TravelDistance.kilometers(from: center, to: coords) <= awayKm
        }
    }

    /// 撮影日の鍵だけで数える（撮影地を知らない・前後のずれは許さない）
    static func postedDays(trip: LibraryTrip, postedDayKeys: Set<String>) -> Int {
        postedDays(trip: trip, posted: postedDayKeys.map { PostedShot(key: $0, coords: nil) })
    }

    /// 自分の投稿の撮影日と撮影地。撮影日の無い写真は入れない。**撮影日だけ**を見る——投稿日で代用すると、旅から帰って投稿した日が「投稿済みの日」になる
    static func postedShots(of photos: [Photo]) -> [PostedShot] {
        photos.compactMap { photo -> PostedShot? in
            guard let head = TakenDay.ymd(photo.date) else { return nil }
            let (y, m, d) = head
            return PostedShot(key: String(format: "%04d-%02d-%02d", y, m, d), coords: photo.coords,
                              stamp: wallStamp(photo.exif?.dateTimeOriginal))
        }
    }

    /// 撮影日時を `yyyy-MM-ddTHH:mm:ss` にそろえる（`ImagePreparer.storedDateTime` の書く形。EXIF の
    /// `yyyy:MM:dd HH:mm:ss` も読む）。読めなければ nil
    static func wallStamp(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let nums = raw.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard nums.count >= 6, nums[0] > 1900 else { return nil }
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d", nums[0], nums[1], nums[2], nums[3], nums[4], nums[5])
    }

    /// `wallStamp` の字を、時間帯の無い秒（UTC の壁時計と見た時刻）にする。時刻との差が、その土地の時差になる
    static func wallSeconds(_ stamp: String) -> TimeInterval? {
        let nums = stamp.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard nums.count >= 6 else { return nil }
        return utcCalendar.date(from: DateComponents(year: nums[0], month: nums[1], day: nums[2], hour: nums[3], minute: nums[4],
                                                     second: nums[5]))?.timeIntervalSince1970
    }

    /// 端末のコマの撮った時刻を、`timeZone` の壁時計で `wallStamp` と同じ形にする
    static func wallStamp(_ date: Date, timeZone: TimeZone) -> String {
        wallStamp(date, calendar: makeCalendar(timeZone))
    }

    /// 時間帯の Calendar を作って使い回す形（コマごとに Calendar を作らない・2026-11-23 判断）
    static func stampCalendar(_ timeZone: TimeZone) -> Calendar { makeCalendar(timeZone) }

    /// `calendar` の時間帯の壁時計で `wallStamp` と同じ形にする
    static func wallStamp(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0,
                      c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }

    /// 旅のコマを絞った姿（札 #710 の案2: まだ載せていないコマだけ）。日は切り直し、id・期間・時間帯は元のまま
    static func keeping(_ trip: LibraryTrip, shots: [LibraryShot], postedCount: Int) -> LibraryTrip {
        var kept = LibraryTrip(id: trip.id, shots: shots, start: trip.start, end: trip.end,
                               days: days(of: shots, from: trip.start, calendar: makeCalendar(trip.timeZone)),
                               center: trip.center, timeZone: trip.timeZone, zoneIsKnown: trip.zoneIsKnown)
        kept.postedCount = postedCount
        kept.hasPhotoBackHome = trip.hasPhotoBackHome
        kept.nearHomeIds = trip.nearHomeIds
        kept.isHomeSure = trip.isHomeSure
        return kept
    }

    /// 日の範囲（`first`〜`last`・`YYYY-MM-DD`）に撮った端末の写真の一冊。**載せた写真は外す**（撮影日時の壁時計で突き合わせる）。
    /// 写真が `TripBook.minPhotos` 枚に届かない、日付が読めなければ nil。
    ///
    /// 旅先かどうかは見ない（`find` と違い、日だけで決める）。今日撮った写真（`TodayDraft`）、帰着済みの旅行プラン
    /// （`TripHomecoming`）、グループの仲間と同じ日の写真（`GroupPhotoShare`）が使う
    ///
    /// - `shots`: 端末の写真（並びは問わない・スクリーンショットは入っていない）
    /// - `posted`: 自分の投稿の撮影日時（`postedShots`）
    /// - `home`: 推した家。確かでなくても渡す。近くの写真に印を付ける（`nearHomeIds`・`isHomeSure`）
    /// - `timeZone`: 日を切る時間帯。`alsoStampedIn` は、投稿の撮影日時がほかの時間帯で書かれていることもあるとき
    static func ofDays(id: String, first: String, last: String, shots: [LibraryShot], posted: [PostedShot],
                       home: Home? = nil, timeZone: TimeZone, alsoStampedIn others: [TimeZone] = []) -> LibraryTrip? {
        let calendar = makeCalendar(timeZone)
        guard let firstDay = TripPlanText.pickerDate(fromYMD: first, in: timeZone),
              let lastDay = TripPlanText.pickerDate(fromYMD: last, in: timeZone) else { return nil }
        let from = calendar.startOfDay(for: firstDay)
        guard let until = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: lastDay)), from < until else {
            return nil
        }
        let inDays = shots.filter { $0.date >= from && $0.date < until }.sorted(by: inOrder)
        guard inDays.count >= TripBook.minPhotos else { return nil }

        let stamps = Set(posted.compactMap(\.stamp))
        let calendars = [calendar] + others.filter { $0 != timeZone }.map(makeCalendar)
        let kept = inDays.filter { shot in
            !calendars.contains { TodayDraft.isPosted(shot, stamps: stamps, calendar: $0) }
        }
        guard kept.count >= TripBook.minPhotos, let start = kept.first?.date, let end = kept.last?.date else { return nil }
        let near = home.map { home in
            kept.filter { $0.coords.map { TravelDistance.kilometers(from: home.spot, to: $0) <= nearHomeKm } ?? false }.map(\.id)
        }
        let base = LibraryTrip(id: id, shots: [], start: start, end: end, days: [], center: busiestCellCenter(of: kept),
                               timeZone: timeZone, zoneIsKnown: true, nearHomeIds: Set(near ?? []),
                               isHomeSure: home?.isSure ?? true)
        return keeping(base, shots: kept, postedCount: inDays.count - kept.count)
    }

    /// 鍵の日をずらす Calendar（呼ぶたびに作らない・2026-11-23 判断）
    private static let utcCalendar = makeCalendar(TimeZone(identifier: "UTC")!)

    /// その日と前後1日の鍵（`YYYY-MM-DD`）。読めない鍵はそれだけ
    static func neighborKeys(of key: String) -> [String] {
        let utc = utcCalendar
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
            return [key]
        }
        return [-1, 0, 1].compactMap { offset -> String? in
            guard let shifted = utc.date(byAdding: .day, value: offset, to: date) else { return nil }
            let c = utc.dateComponents([.year, .month, .day], from: shifted)
            return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        }
    }

    /// 最初に選んでおく写真。**日ごとにばらける**ように最大 `limit` 枚を均等に間引く。
    /// **位置のある、家の近くでない写真からだけ選ぶ**（位置の無い写真は旅の写真か確かでない・`awayShots`）。
    /// 当たる写真の無い日は飛ばす
    ///
    /// - 日が `limit` より多ければ、日を均等に飛ばして1日1枚
    /// - 少なければ、どの日にも同じ数ずつ配る（撮った枚数の少ない日はその日の全部まで）
    /// - 日の中では、写真を均等に区切ったそれぞれの真ん中を取る
    ///
    /// 返すのは旅の並び（日時順）の id
    static func spreadPick(_ trip: LibraryTrip, limit: Int) -> [String] {
        let days = trip.days
            .map { $0.shots.filter { $0.coords != nil && !trip.skippedIds.contains($0.id) } }
            .filter { !$0.isEmpty }
        guard limit > 0, !days.isEmpty else { return [] }

        var quotas = Array(repeating: 0, count: days.count)
        if days.count >= limit {
            // 区切った幅の真ん中の日（3日から2日なら1日目と3日目）
            for i in 0..<limit {
                quotas[(2 * i + 1) * days.count / (2 * limit)] = 1
            }
        } else {
            // 順に1枚ずつ配る: **まだ少なくしか選んでいない日**へ。同じなら写真の残りが多い日、
            // それも同じなら早い日。撮った枚数の少ない日は、その日の全部で打ち止め
            var left = min(limit, days.reduce(0) { $0 + $1.count })
            while left > 0 {
                var best: Int?
                for i in days.indices where quotas[i] < days[i].count {
                    guard let b = best else { best = i; continue }
                    let room = days[i].count - quotas[i]
                    let bestRoom = days[b].count - quotas[b]
                    if quotas[i] < quotas[b] || (quotas[i] == quotas[b] && room > bestRoom) { best = i }
                }
                guard let chosen = best else { break }
                quotas[chosen] += 1
                left -= 1
            }
        }

        var picked: [String] = []
        for (shots, quota) in zip(days, quotas) where quota > 0 {
            let n = shots.count
            for j in 0..<quota {
                picked.append(shots[(2 * j + 1) * n / (2 * quota)].id)
            }
        }
        return picked
    }

    /// 旅の記録に入れられる枚数か。**2枚から**（`TripBook.minPhotos`）——1枚では束にならず、
    /// 非公開で始まった写真がどこの棚にも出ない
    static func canAddToTrips(count: Int) -> Bool {
        count >= TripBook.minPhotos
    }

    /// 選ぶ・外すの切り替え。**上限を超える選びは受けない**（`overLimit` を立てて返す）
    static func toggle(_ id: String, in selected: [String], limit: Int) -> (selected: [String], overLimit: Bool) {
        if selected.contains(id) {
            return (selected.filter { $0 != id }, false)
        }
        guard selected.count < limit else { return (selected, true) }
        return (selected + [id], false)
    }

    /// 期間（等幅で出す）。「2026.09.12 — 09.14」、年をまたげば「2025.12.30 — 2026.01.02」、
    /// 1日なら「2026.09.12」。**旅の時間帯（撮った土地）で出す**——日の段と同じ切り方
    static func periodText(_ trip: LibraryTrip, timeZone: TimeZone? = nil) -> String {
        let calendar = makeCalendar(timeZone ?? trip.timeZone)
        let a = calendar.dateComponents([.year, .month, .day], from: trip.start)
        let b = calendar.dateComponents([.year, .month, .day], from: trip.end)
        let head = String(format: "%04d.%02d.%02d", a.year ?? 0, a.month ?? 0, a.day ?? 0)
        if a == b { return head }
        let tail = a.year == b.year
            ? String(format: "%02d.%02d", b.month ?? 0, b.day ?? 0)
            : String(format: "%04d.%02d.%02d", b.year ?? 0, b.month ?? 0, b.day ?? 0)
        return "\(head) — \(tail)"
    }

    /// 何日間の旅か。**暦の日で数える**（撮らなかった中日も入る・旅の時間帯で切る）。
    /// 一冊の「N日間」（`TripBook.Trip.days`）と同じ数え方
    static func calendarDays(_ trip: LibraryTrip) -> Int {
        let calendar = makeCalendar(trip.timeZone)
        let span = calendar.dateComponents([.day], from: calendar.startOfDay(for: trip.start),
                                           to: calendar.startOfDay(for: trip.end)).day ?? 0
        return max(1, span + 1)
    }

    /// 一覧の行の「3日間・12枚」。**日数は暦の日**（`calendarDays`・2026-10-07 判断）——撮った日の数
    /// （`days.count`）だと、中日に撮らなかった旅が一冊の「3日間」と違う「2日」になった
    static func countText(_ trip: LibraryTrip) -> String {
        let days = TripBook.daysLabel(calendarDays(trip))
        return "\(days)" + L("\u{2002}", "\u{2002}") + PhotoMapViewModel.photoCountLabel(trip.shots.count)
    }

    /// 旅の写真を選ぶ画面の主ボタン（2026-11-12 判断・案「投稿まわりのデザイン」04）。押すと次は新規投稿の画面
    static func makePostTitle(_ count: Int) -> String {
        L("\(count)枚で投稿をつくる", count == 1 ? "Make a post with 1 photo" : "Make a post with \(count) photos")
    }

    /// 日の眉ラベル「1日目　9.12　京都市」。地名が引けなければ「1日目　9.12」（英語の表示は「DAY 1」。2026-12-02 判断）
    static func dayLabel(_ day: LibraryTrip.Day, place: String?) -> String {
        let head = L("\(day.number)日目", "DAY \(day.number)") + "\u{2002}\(day.month).\(day.day)"
        guard let place, !place.isEmpty else { return head }
        return "\(head)\u{2002}\(place)"
    }

    /// 探し直しで、仮の家のほかに**家のまま扱う**本当の家（最初に推した家）。
    ///
    /// **2026-10-02 判断。** 単身赴任（平日は大阪・毎週末は東京の家）と、引っ越したあとの
    /// 里帰り（京都へ移り、たまに前の家の東京へ2日）は、**距離だけでは区別できない**——
    /// どちらも「仮の家から遠く、本当の家の近く」の写真になる。仮の家だけから見ると単身赴任の
    /// 週末が「旅」になり、両方の家から見ると里帰りや前の家の近くへの旅が消えた。
    /// そこで**行く頻度で分ける**: まとまりの週の数の半分以上の週に、その家から
    /// `awayKm` 以内の写真があれば家のまま（毎週帰る）。それより少なければ旅先として残す
    static func homesKeptInRetry(_ homes: [Photo.Coords], shots: [LibraryShot],
                                 start: Date, end: Date) -> [Photo.Coords] {
        let week = 7.0 * 86_400
        let totalWeeks = Int(end.timeIntervalSince(start) / week) + 1
        return homes.filter { home in
            var weeks: Set<Int> = []
            for shot in shots where shot.date >= start && shot.date <= end {
                guard let coords = shot.coords,
                      TravelDistance.kilometers(from: home, to: coords) < awayKm else { continue }
                weeks.insert(Int(shot.date.timeIntervalSince(start) / week))
            }
            return weeks.count * 2 >= totalWeeks
        }
    }

    /// 引けなかった地名を引き直すまでの間（秒）。**10分**——圏外から戻れば引ける、
    /// しかし開き直すたびに Apple の地図へ問い合わせて断られ続けない
    static let nameRetryAfter: TimeInterval = 10 * 60

    /// その座標の地名を引いてよいか（前に引けなかった時刻から `nameRetryAfter` 経ったか）
    static func shouldLookUpName(failedAt: Date?, now: Date) -> Bool {
        guard let failedAt else { return true }
        return now.timeIntervalSince(failedAt) >= nameRetryAfter
    }

    /// 地名を引くときに Apple の地図へ渡す座標。**小数第2位（約1km）に丸める**——
    /// 説明の画面で「おおよその位置（約1km）だけ」と約束している
    static func roundedForLookup(_ coords: Photo.Coords) -> Photo.Coords {
        Photo.Coords(lat: (coords.lat * 100).rounded() / 100, lng: (coords.lng * 100).rounded() / 100)
    }

    /// 地名の控えの鍵（丸めた座標が同じなら同じ地名）
    static func lookupKey(_ coords: Photo.Coords) -> String {
        let rounded = roundedForLookup(coords)
        return String(format: "%.2f,%.2f", rounded.lat, rounded.lng)
    }

    // MARK: - 内側

    /// 日時順。同じ日時は id で決める（並びが毎回変わらないように）
    private static func inOrder(_ a: LibraryShot, _ b: LibraryShot) -> Bool {
        a.date != b.date ? a.date < b.date : a.id < b.id
    }

    private struct Cell: Hashable {
        let lat: Int
        let lng: Int
    }

    private static func cell(of coords: Photo.Coords, degrees: Double = cellDegrees) -> Cell {
        Cell(lat: Int((coords.lat / degrees).rounded()), lng: Int((coords.lng / degrees).rounded()))
    }

    private static func average(_ points: [Photo.Coords]) -> Photo.Coords? {
        guard !points.isEmpty else { return nil }
        let n = Double(points.count)
        return Photo.Coords(lat: points.reduce(0) { $0 + $1.lat } / n, lng: points.reduce(0) { $0 + $1.lng } / n)
    }

    /// 位置のある写真でいちばん多い升の、写真の平均の位置。同じ数なら升の小さい方（毎回同じ答え）
    static func busiestCellCenter(of shots: [LibraryShot]) -> Photo.Coords? {
        var groups: [Cell: [Photo.Coords]] = [:]
        for shot in shots {
            guard let coords = shot.coords else { continue }
            groups[cell(of: coords), default: []].append(coords)
        }
        let best = groups.max { a, b in
            if a.value.count != b.value.count { return a.value.count < b.value.count }
            // 同じ数なら升の小さい方を「大きい」とみなして選ぶ
            return (a.key.lat, a.key.lng) > (b.key.lat, b.key.lng)
        }
        return average(best?.value ?? [])
    }

    private static func days(of shots: [LibraryShot], from start: Date, calendar: Calendar) -> [LibraryTrip.Day] {
        let startDay = calendar.startOfDay(for: start)
        var order: [String] = []
        var byKey: [String: (parts: DateComponents, shots: [LibraryShot])] = [:]
        for shot in shots {
            let parts = calendar.dateComponents([.year, .month, .day], from: shot.date)
            let key = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
            if byKey[key] == nil {
                order.append(key)
                byKey[key] = (parts, [])
            }
            byKey[key]?.shots.append(shot)
        }
        return order.compactMap { key -> LibraryTrip.Day? in
            guard let entry = byKey[key], let first = entry.shots.first else { return nil }
            let offset = calendar.dateComponents([.day], from: startDay,
                                                 to: calendar.startOfDay(for: first.date)).day ?? 0
            return LibraryTrip.Day(key: key, number: offset + 1,
                                   month: entry.parts.month ?? 0, day: entry.parts.day ?? 0,
                                   shots: entry.shots, center: busiestCellCenter(of: entry.shots))
        }
    }
}
