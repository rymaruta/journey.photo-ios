import Foundation

/// 開いた一冊を「読む」ときの決まり（札 #859・2026-12-09 owner 承認・案の頁「今の一冊を、細部まで磨く」）。
///
/// 投稿した一冊（`TripBookView`）と端末の一冊（`DeviceTripBookView`）で同じ決まりを使う。画面を持たない層に置き、
/// Linux の `swift test` で値を見張る（`TripBookReadingTests`）。
///
/// - 表紙の題は2行まで。**括弧の前で折り、括弧の中では折らない**（`coverTitle`）
/// - 数字の段は**いつも3つ**。距離が出せない旅は3つ目を日数にする（`figures`）
/// - 題も文も曲も無い縦長の写真が続くときだけ2枚を横に並べる。**2枚並びは続けて1段まで**（`slots`）
/// - 上のバーの地と題は、表紙の字の塊が上に届く少し前から透明度だけで出す（`barOpacity`）
/// - 送っている間は、上にいまの日の表示を出す。日の見出しが近い間と、終わりの所では出さない（`pillDay`）
/// - 終わりの所の前と次の一冊は、棚の並び（撮った順）の前後。人の一冊では公開しているものだけ（`neighbors`）
enum TripBookReading {

    // MARK: - 表紙の題

    /// 表紙の題の行の上限
    static let coverTitleLines = 2
    /// 折ってよい所の印（括弧の前に置く）
    static let breakHere: Character = "\u{200B}"
    /// 折らない印（括弧の中の字の間に置く・UAX #14 の WJ）
    static let noBreak: Character = "\u{2060}"
    static let openBrackets: Set<Character> = ["（", "(", "「", "『", "［", "[", "【", "〈", "《", "〔"]
    static let closeBrackets: Set<Character> = ["）", ")", "」", "』", "］", "]", "】", "〉", "》", "〕"]

    /// 表紙の題（「新倉山浅間公園（忠霊塔）」→ 括弧の前で折れ、「（忠霊塔）」は1つの塊）。
    /// 括弧の外は今までどおりどこで折れてもよい。閉じない括弧は、そこから終わりまでを1つの塊にする
    static func coverTitle(_ title: String) -> String {
        var result = ""
        var depth = 0
        for character in title {
            if openBrackets.contains(character) {
                if depth == 0, !result.isEmpty {
                    result.append(breakHere)
                } else if depth > 0 {
                    result.append(noBreak)
                }
                depth += 1
                result.append(character)
                continue
            }
            if depth > 0 {
                result.append(noBreak)
                if closeBrackets.contains(character) { depth -= 1 }
            }
            result.append(character)
        }
        return result
    }

    // MARK: - 数字の段

    /// 数字の段の1つ（大きな数字・小さな単位・下の名前）
    struct Figure: Equatable, Sendable {
        let value: String
        let unit: String?
        let label: String
    }

    /// 投稿した一冊の3つ（枚・撮影地・移動（直線））。**距離が出せない旅は3つ目を日数**にする
    /// （日帰りは数字「1」・単位「日」・名前「日帰り」）。空いた欄を作らない
    static func figures(photos: Int, places: Int, distance: Double?, days: Int) -> [Figure] {
        [Figure(value: "\(photos)", unit: nil, label: L("枚", "Photos")),
         Figure(value: "\(places)", unit: nil, label: L("撮影地", "Places")),
         distanceOrDays(distance: distance, days: days)]
    }

    /// 端末の一冊の3つ（枚・日数・移動（直線））。撮影地の名前は1冊に1つしか引かない（`DeviceTripShelfStore.names`）ので、
    /// 撮影地の数の代わりに日数を2つ目に置く。距離が出せない旅は3つ目を撮った日の数にする。
    /// **撮った日の数が日数と同じなら**（日帰り・毎日撮った旅）、同じ数を2つ並べず、3つ目を撮影地の数（約10km の升の数・`places`）にする
    static func deviceFigures(photos: Int, distance: Double?, days: Int, shotDays: Int, places: Int) -> [Figure] {
        let third: Figure
        if TripBook.showsDistance(distance) {
            third = distanceOrDays(distance: distance, days: days)
        } else if shotDays != days {
            third = Figure(value: "\(shotDays)", unit: L("日", shotDays == 1 ? "day" : "days"), label: L("撮った日", "Days shot"))
        } else {
            third = Figure(value: "\(places)", unit: nil, label: L("撮影地", "Places"))
        }
        return [Figure(value: "\(photos)", unit: nil, label: L("枚", "Photos")), daysFigure(days), third]
    }

    /// 端末の写真の撮影地の数（位置のある写真の約10km の升の数・`LibraryTrips.cellDegrees`）。名前を引かずに数える
    static func devicePlaces(_ points: [Photo.Coords]) -> Int {
        Set(points.map { LibraryTrips.lookupKey($0) }).count
    }

    private static func distanceOrDays(distance: Double?, days: Int) -> Figure {
        guard TripBook.showsDistance(distance) else { return daysFigure(days) }
        return Figure(value: TripBook.distanceText(distance), unit: "km", label: L("移動（直線）", "Distance (straight)"))
    }

    /// 日数の欄（「3 日間 / 日数」・1日なら「1 日 / 日帰り」）
    static func daysFigure(_ days: Int) -> Figure {
        guard days > 1 else { return Figure(value: "1", unit: L("日", "day"), label: L("日帰り", "Day trip")) }
        return Figure(value: "\(days)", unit: L("日間", "days"), label: L("日数", "Days"))
    }

    /// たどった場所の図の上の行（「移動（直線） 128 km」）。**距離が出せない旅は行ごと出さない**（nil）
    static func routeLine(_ distance: Double?) -> String? {
        guard TripBook.showsDistance(distance) else { return nil }
        return L("移動（直線）", "ROUTE") + "\u{2002}\(TripBook.distanceText(distance)) km"
    }

    /// たどった場所の点の上限。図に地名を書かなくなったので、前の4つ（地名の札が重ならない数）より多く置ける。
    /// 下の行は1か所1行（44pt）なので、長い旅でも行が増えすぎない数にする（2026-12-09 判断）
    static let routeStopLimit = 6

    // MARK: - 一冊の中身（開いたときに1回だけ数える）

    /// 開いた一冊の中身。**描くたびに数えない**——写真の座標をつなぐ距離・日の段・行の組み方は、一冊（写真の並び）が
    /// 替わったときだけ数える（`TripBookView` の `.task(id:)`・CLAUDE.md「描くたびに重い計算をしない」）
    struct Summary: Equatable, Sendable {
        /// 移動（直線）。数えられなければ nil
        let distance: Double?
        let figures: [Figure]
        /// たどった場所（2か所以上のときだけ。上限 `routeStopLimit`）
        let stops: [TripBook.RouteStop]
        let routeLine: String?
        /// 線をなぞって写真をめくる並び（`TripRouteTrace`）。写真や場所が足りない旅は nil（今までの図だけ）
        let trace: TripRouteTrace?
        let rows: [TripBook.PageRow]
        /// 日めくりの見出しの id（並びの順）
        let dayIDs: [String]
        /// いまの日の表示の中身（日の番号が鍵）
        let pills: [Int: Pill]
    }

    static func summary(of trip: TripBook.Trip) -> Summary {
        let distance = TravelDistance.countableTotal(of: trip.photos, timeZone: trip.timeZone)
        let days = TripBook.days(of: trip)
        var pills: [Int: Pill] = [:]
        for day in days {
            pills[day.number] = pill(day: day.number, place: day.place, monthDay: TripBook.monthDay(day.date))
        }
        let walk = TripBook.routeWalk(of: trip)
        // 1か所の旅は図を出さない（`TripBook.routeStops` と同じ約束）
        let shown = walk.stops.count >= 2 ? TripBook.sampledStopIndices(walk.stops, limit: routeStopLimit) : []
        return Summary(distance: distance,
                       figures: figures(photos: trip.photos.count, places: TripBook.placeCount(of: trip.photos),
                                        distance: distance, days: trip.days),
                       stops: shown.map { walk.stops[$0] },
                       routeLine: routeLine(distance),
                       trace: TripRouteTrace.make(of: trip, walk: walk, shownStops: shown),
                       rows: TripBook.pageRows(of: days),
                       dayIDs: days.map { TripBookPageFlip.headerID(day: $0.number) },
                       pills: pills)
    }

    /// 画面の処理（MainActor）の外で数える（一冊の中身・`TripBookView` と `DeviceTripBookView` の `.task(id:)`）。
    /// 呼んだ側が取り消されたら（id が替わった・画面を閉じた）、外の計算も取り消し、結果は nil（前の計算を捨てる）
    static func offMain<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T? {
        let job = Task.detached(priority: .userInitiated) { work() }
        let value = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
        return Task.isCancelled ? nil : value
    }

    // MARK: - 写真の並び

    /// 縦長とみなす縦横比（幅 ÷ 高さ）。正方形に近い写真は並べない
    static let portraitRatio = 0.9
    /// 2枚並びの枠の縦横比（3:4）と、2枚の間
    static let pairRatio = 0.75
    static let pairGap: Double = 6

    /// 並べ方を決めるための写真の性質
    struct PageItem: Equatable {
        /// 縦長か（寸法の分からない写真は偽）
        let portrait: Bool
        /// 題・本文・曲のどれも無い
        let plain: Bool
    }

    /// 1段（1枚を大きく・2枚を横に）。数は日の中の写真の番号
    enum Slot: Equatable {
        case single(Int)
        case pair(Int, Int)
    }

    /// 投稿した写真の性質。**その日の地名と違う撮影地を持つ写真は並べない**（2枚並びでは撮影地の行を出さないので、
    /// 並べると撮影地が消える・確かめ役の指摘）
    static func item(_ photo: Photo, dayPlace: String) -> PageItem {
        PageItem(portrait: (photo.aspectRatio ?? 1) < portraitRatio,
                 plain: photo.displayTitle.isEmpty && photo.paragraphs.isEmpty && photo.song == nil
                     && extraPlace(photo, dayPlace: dayPlace) == nil)
    }

    /// 段の頭（その日の地名）と違う撮影地（同じ地名の比べは元の文字のまま）。同じか無ければ nil
    static func extraPlace(_ photo: Photo, dayPlace: String) -> String? {
        guard let place = photo.location?.trimmingCharacters(in: .whitespacesAndNewlines),
              !place.isEmpty, place != dayPlace else { return nil }
        return place
    }

    /// 写真の寸法（画素）。端末の写真は一冊を開いたときに引く（`PhotoLibrary.sizes`）
    struct PixelSize: Equatable, Sendable {
        let width: Int
        let height: Int
    }

    /// 端末の写真（題も文も無い）。寸法が分からなければ1枚で出す
    static func item(_ size: PixelSize?) -> PageItem {
        guard let size, size.width > 0, size.height > 0 else { return PageItem(portrait: false, plain: true) }
        return PageItem(portrait: Double(size.width) / Double(size.height) < portraitRatio, plain: true)
    }

    /// 日の中の並び。**題も文も無い縦長の写真が2枚続くときだけ横に並べる。** 2枚並びは続けて1段までで、
    /// 次は大きい1枚に戻す（格子に見せない）
    static func slots(_ items: [PageItem]) -> [Slot] {
        var result: [Slot] = []
        var index = 0
        var previousWasPair = false
        while index < items.count {
            if !previousWasPair, index + 1 < items.count, pairable(items[index]), pairable(items[index + 1]) {
                result.append(.pair(index, index + 1))
                index += 2
                previousWasPair = true
            } else {
                result.append(.single(index))
                index += 1
                previousWasPair = false
            }
        }
        return result
    }

    private static func pairable(_ item: PageItem) -> Bool { item.portrait && item.plain }

    /// 日の中の段と、その上の間。見出しのすぐ下は 0（間は見出しの下の余白で取る）、写真どうしは `TripBook.pageSpacing`、
    /// 2枚並びの上下は `TripBook.pairSpacing`
    static func spacedSlots(_ items: [PageItem]) -> [(slot: Slot, topSpacing: Double)] {
        var result: [(slot: Slot, topSpacing: Double)] = []
        var previousWasPair = false
        for slot in slots(items) {
            let isPair: Bool
            if case .pair = slot { isPair = true } else { isPair = false }
            let spacing = result.isEmpty ? 0 : (isPair || previousWasPair ? TripBook.pairSpacing : TripBook.pageSpacing)
            result.append((slot, spacing))
            previousWasPair = isPair
        }
        return result
    }

    // MARK: - 端末の一冊

    /// 端末の一冊の1行（日の見出し・1枚・2枚並び）。投稿した一冊の行（`TripBook.PageRow`）と同じ並べ方と間
    struct DeviceRow: Identifiable, Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case header(LibraryTrip.Day)
            case single(LibraryShot)
            case pair(LibraryShot, LibraryShot)
        }
        let id: String
        let kind: Kind
        let topSpacing: Double
        /// 日の終わりの行の下の間（`TripBook.PageRow.bottomSpacing` と同じ決まり）
        var bottomSpacing: Double = 0
    }

    static func deviceRows(_ days: [LibraryTrip.Day], sizes: [String: PixelSize]) -> [DeviceRow] {
        var rows: [DeviceRow] = []
        for day in days {
            // 見出しの行の id は日の id（日めくりが `scrollTo` で探す id と同じ・`DeviceTripBookView` の `TripDayFlip(dayIDs:)`）
            if !rows.isEmpty { rows[rows.count - 1].bottomSpacing = TripBook.daySpacing - TripBook.headerLead }
            rows.append(DeviceRow(id: day.id, kind: .header(day), topSpacing: TripBook.headerLead))
            for (slot, spacing) in spacedSlots(day.shots.map { item(sizes[$0.id]) }) {
                switch slot {
                case .single(let index):
                    let shot = day.shots[index]
                    rows.append(DeviceRow(id: "shot-\(shot.id)", kind: .single(shot), topSpacing: spacing))
                case .pair(let left, let right):
                    let a = day.shots[left], b = day.shots[right]
                    rows.append(DeviceRow(id: "pair-\(a.id)-\(b.id)", kind: .pair(a, b), topSpacing: spacing))
                }
            }
        }
        return rows
    }

    /// 端末の一冊の日付（「09.12」・撮った土地の暦）
    static func monthDay(_ day: LibraryTrip.Day) -> String {
        String(format: "%02d.%02d", day.month, day.day)
    }

    /// 開いた端末の一冊の中身（寸法を引いてから1回だけ数える）
    struct DeviceSummary: Equatable, Sendable {
        let figures: [Figure]
        let rows: [DeviceRow]
        let pills: [Int: Pill]
        let sizes: [String: PixelSize]
    }

    static func deviceSummary(_ trip: LibraryTrip, sizes: [String: PixelSize]) -> DeviceSummary {
        var pills: [Int: Pill] = [:]
        for day in trip.days {
            // 地名は1冊に1つしか引かないので、いまの日の表示は日付
            pills[day.number] = pill(day: day.number, place: "", monthDay: monthDay(day))
        }
        return DeviceSummary(
            figures: deviceFigures(photos: trip.shots.count,
                                   distance: deviceDistance(trip.locatedShots.compactMap(\.coords)),
                                   days: LibraryTrips.calendarDays(trip), shotDays: trip.days.count,
                                   places: devicePlaces(trip.locatedShots.compactMap(\.coords))),
            rows: deviceRows(trip.days, sizes: sizes),
            pills: pills,
            sizes: sizes)
    }

    /// 端末の一冊の表紙の題の下の1行（「2026.09.12 — 09.14　3日間」）。題が期間（地名が引けていない）なら日数だけ
    static func deviceDateLine(_ trip: LibraryTrip, name: String?) -> String {
        let days = TripBook.daysLabel(LibraryTrips.calendarDays(trip))
        let named = !(name ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        return named ? LibraryTrips.periodText(trip) + "\u{2002}" + days : days
    }

    /// 端末の写真1枚の枠の縦横比（寸法が分からなければ 4:3。壊れた寸法は 0.2〜5 に収める）
    static func ratio(_ size: PixelSize?) -> Double {
        guard let size, size.width > 0, size.height > 0 else { return 4.0 / 3.0 }
        return min(5, max(0.2, Double(size.width) / Double(size.height)))
    }

    /// 移動とみなす最小の幅（km）。端末の写真は同じ所で何枚も撮るので、位置の揺れを足さない
    static let deviceStepKm = 1.0

    /// 端末の一冊の移動（直線・km）。位置のある写真を撮った順につなぎ、**前に数えた所から `deviceStepKm` 以上離れたときだけ**足す。
    /// つなげる所が2つ未満なら nil
    static func deviceDistance(_ points: [Photo.Coords]) -> Double? {
        guard var anchor = points.first else { return nil }
        var total = 0.0
        var steps = 0
        for point in points.dropFirst() {
            let step = TravelDistance.kilometers(from: anchor, to: point)
            guard step >= deviceStepKm else { continue }
            total += step
            steps += 1
            anchor = point
        }
        return steps > 0 ? total : nil
    }

    // MARK: - 上のバー

    /// 表紙の字の塊の上端が、バーの下端からこの距離に来たら地と題を出し始める（この距離で出し切る）
    static let barFade: Double = 24

    /// 上のバーの地と題の濃さ。`titleTop` は表紙の字の塊の上端（送りの見えている枠＝バーの下端から測る）。
    /// 送るたびに描き直さないよう 0.1 刻みにする。**動きを減らす設定では、移り変わりなしで 0 か 1**
    static func barOpacity(titleTop: Double, reduceMotion: Bool) -> Double {
        let raw = min(1, max(0, (barFade - titleTop) / barFade))
        if reduceMotion { return raw >= 0.5 ? 1 : 0 }
        return (raw * 10).rounded() / 10
    }

    // MARK: - いまの日の表示

    /// 日の見出しの居場所（送りの見えている枠＝バーの下端から測った上端）
    enum HeaderZone: Equatable {
        /// まだ下（見えていないか、読む所より下）
        case below
        /// 上の近く（見出しが見えている・表示と重なる）
        case near
        /// 上へ過ぎた（見出しがバーの下に隠れた）
        case passed
    }

    /// 見出しがこれより上へ行ったら「過ぎた」（見出しの高さ約 50pt がバーの下に隠れる）
    static let passedLine: Double = -60
    /// 見出しがこれより上にあれば「近い」（表示を出すと同じ日が2つ並ぶ）
    static let nearLine: Double = 140
    /// 終わりの所の上端が、見えている高さのこの割合より上に来たら、表示を出さない（前と次の一冊を読む所）。
    /// 2026-12-09 判断（Mac run 2251）: 前は上から 420pt の決まった線だった。終わりの所は送りきっても上から約 516pt
    /// （大きい iPhone）で止まり、線を越えず表示が残った。画面の高さに合わせる
    static let endShare: Double = 0.7

    static func zone(headerTop: Double) -> HeaderZone {
        if headerTop <= passedLine { return .passed }
        if headerTop < nearLine { return .near }
        return .below
    }

    static func endIsNear(endTop: Double, viewHeight: Double) -> Bool { endTop < viewHeight * endShare }

    /// いまの日（表示を出す日）。過ぎた見出しのうちいちばん後の日。**見出しが近い間と終わりの所では出さない**（nil）
    /// 見出しから居場所を受けた（`day` の見出しが `zone` へ）。**並びの順で整える**: 見出しは上から日の順に並ぶので、
    /// 前の日の見出しは少なくともその居場所より上、後ろの日は少なくともその居場所より下。
    /// `LazyVStack` が組まない見出し・飛んだときに知らせの来ない見出しが、古い居場所のまま残らない（確かめ役の指摘）
    static func settle(_ zones: [Int: HeaderZone], day: Int, zone: HeaderZone) -> [Int: HeaderZone] {
        var result = zones
        result[day] = zone
        for (other, current) in zones where other != day {
            result[other] = other < day ? higher(current, zone) : lower(current, zone)
        }
        return result
    }

    /// 上から順: 過ぎた → 近い → まだ下
    private static func rank(_ zone: HeaderZone) -> Int {
        switch zone {
        case .passed: return 2
        case .near: return 1
        case .below: return 0
        }
    }

    private static func higher(_ a: HeaderZone, _ b: HeaderZone) -> HeaderZone { rank(a) >= rank(b) ? a : b }
    private static func lower(_ a: HeaderZone, _ b: HeaderZone) -> HeaderZone { rank(a) <= rank(b) ? a : b }

    static func pillDay(zones: [Int: HeaderZone], endNear: Bool) -> Int? {
        guard !endNear, !zones.values.contains(.near) else { return nil }
        return zones.filter { $0.value == .passed }.keys.max()
    }

    /// いまの日の表示の中身（「1日目」と地名。撮影地の無い日は日付を等幅数字で）
    struct Pill: Equatable, Sendable {
        let day: String
        let label: String
        /// 地名の代わりに日付を出す（SF の等幅数字・地名は明朝）
        let isDate: Bool
    }

    static func pill(day: Int, place: String, monthDay: String) -> Pill {
        let shown = LocationMatch.display(place)
        return Pill(day: L("\(day)日目", "DAY \(day)"), label: shown.isEmpty ? monthDay : shown, isDate: shown.isEmpty)
    }

    /// 日の見出しの右の枚数（「3枚」）
    static func dayCount(_ count: Int) -> String { PhotoMapViewModel.photoCountLabel(count) }

    // MARK: - 終わりの所

    /// 一冊の終わりの一言。投稿日でまとめた一冊は、そう言う
    static func colophonNote(byUploadDate: Bool) -> String {
        byUploadDate
            ? L("投稿した日でまとめた一冊です", "Put together by the day you posted")
            : L("同じ旅で撮った写真から、自動でまとまった一冊です", "Put together from photos of the same trip")
    }

    /// 前と次の一冊。棚の本を**撮った順**（期間の始まりの古い順）に並べた前後。
    /// **人の一冊では、公開している一冊だけ**（自分だけの一冊・端末の一冊は飛ばす）。今の一冊が無ければどちらも nil
    static func neighbors(of id: String, in books: [TripBookshelf.Book],
                          isMine: Bool) -> (previous: TripBookshelf.Book?, next: TripBookshelf.Book?) {
        let shown = books
            // 旅行プランの白い本には開く一冊の頁が無い
            .filter { !$0.isPlan }
            .filter { isMine || ($0.id == id) || (!$0.isPrivate && !$0.isDevice) }
            .sorted { a, b in a.start != b.start ? a.start < b.start : a.id < b.id }
        guard let index = shown.firstIndex(where: { $0.id == id }) else { return (nil, nil) }
        return (index > 0 ? shown[index - 1] : nil, index + 1 < shown.count ? shown[index + 1] : nil)
    }

    /// 前と次の一冊へ移る段取り（`TripBookshelfView`）。選んだ一冊は、**今の一冊が背の所へ閉じ切り**（`BookStageModel.close` の
    /// `arrived`）、**しかも一冊の頁が画面から外れた**（戻る動きが終わった・頁の `onDisappear`）ときに開く。順はどちらが先でもよい。
    ///
    /// 2026-12-10 判断（TestFlight 1.4.7 の実機「前の一冊を押しても反応しない」）: 前は閉じ切った所（戻り始めから約 0.36 秒）で
    /// 次の一冊を開き始め、約 0.4 秒後に頁を積んでいた。戻る動き（拡大の移り変わりの縮み）がまだ終わっていない間に次の頁を積むと、
    /// NavigationStack はその積みを捨てることがある。動きを減らす設定では、閉じる段取りが無いので、戻し始めた次の瞬間に積んでいた。
    /// 頁が外れるのを待ってから開けば、積みが捨てられない
    struct NeighborHandoff {
        /// 選んだ一冊（開くまで）
        private(set) var target: TripBookshelf.Book?
        private var closed = false
        private var pageLeft = false

        /// 終わりの所で前と次の一冊を選んだ（この直後に今の一冊を閉じる）。
        /// **もう選んでいたら、待ちの印は残して一冊だけ差し替える**（閉じ始めたあとの二度押しで、閉じ切った印を消さない。
        /// 消すと、もう来ない閉じ切りを待ち続けて、その一冊がずっと開かない）
        mutating func choose(_ book: TripBookshelf.Book) {
            if target == nil { self = NeighborHandoff() }
            target = book
        }

        /// 今の一冊が背の所へ閉じ切った。開いてよくなったら、開く一冊を返す
        mutating func stageClosed() -> TripBookshelf.Book? {
            guard target != nil else { return nil }
            closed = true
            return take()
        }

        /// 一冊の頁が画面から外れた。開いてよくなったら、開く一冊を返す
        mutating func pageDisappeared() -> TripBookshelf.Book? {
            guard target != nil else { return nil }
            pageLeft = true
            return take()
        }

        /// やめる（別の一冊が開いた・棚を離れた）
        mutating func cancel() { self = NeighborHandoff() }

        /// 事実取りの値（`SpineSlideProbe.handoff`）: 待っていない「-」、頁が外れるのを待つ「page」（閉じ切った）、
        /// 閉じ切るのを待つ「stage」（頁は外れた）、両方を待つ「both」
        var waiting: String {
            guard target != nil else { return "-" }
            switch (closed, pageLeft) {
            case (true, true): return "-"
            case (true, false): return "page"
            case (false, true): return "stage"
            case (false, false): return "both"
            }
        }

        private mutating func take() -> TripBookshelf.Book? {
            guard closed, pageLeft, let target else { return nil }
            self = NeighborHandoff()
            return target
        }
    }
}
