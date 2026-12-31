import Foundation

/// 撮影地の候補を探すための手がかり（写真1枚ぶん）。**端末の中だけで使う**——サーバーへは送らず、下書きにも残さない。
///
/// 2026-12-14（owner「exif情報から撮影地の候補出して欲しい。アップするのが忙しいと忘れたりして、これどこだっけなってなってしまう」）
struct PhotoPlaceHint: Equatable, Sendable {
    /// 丸める前の写真の位置。近くの場所を近い順に並べるためだけに使う（Apple の地図に渡すのは約1kmに丸めた位置）
    var exactCoords: Photo.Coords?
    /// 撮った時刻。EXIF の撮影日時を、時差（`OffsetTimeOriginal`）が書いてあればそれで、無ければ端末の時間帯で読む
    var takenAt: Date?
    /// `takenAt` が撮った瞬間として確かか（2026-12-21・この写真の光の札 `LightSticker`）。
    /// 確かなのは、EXIF に時差が書いてあったときと、端末のカメラで撮った時刻（端末の時計）だけ。
    /// 時差の無い EXIF は端末の時間帯で読むので、旅先の写真は何時間もずれる（日本の端末でパリ 13:00 の写真が朝になる）。
    /// 写真ライブラリの作成日（`fillingTakenDate`）は保存した時刻のことがあるので確かとしない。
    /// 撮影地の候補（同じ頃の写真を探す）は数十分の幅で見るので、この印を見ない
    var takenAtIsExact = false
}

/// 写真の近くの場所（Apple の地図の地点）
struct NearbyPlace: Equatable, Sendable, Identifiable {
    /// 並べる重みを決める種類
    enum Kind: Sendable {
        /// 名所（寺社、公園、博物館、浜など。種類の無い地点もここ）
        case sight
        /// 食べる所（カフェ、店、酒蔵など）
        case food
        /// それ以外（駅、宿など）
        case other
    }

    let name: String
    /// 地点の位置（公開の値）
    let coords: Photo.Coords
    let kind: Kind
    /// 市区町村。撮影地の字に添える。無ければ nil
    var city: String? = nil
    /// 県（日本の外は国）。Apple の地図の答えのまま（画面に出す字）。無ければ nil
    var area: String? = nil

    var id: String { "\(name)|\(coords.lat)|\(coords.lng)" }

    /// 選んだときに撮影地の欄に入れる字（「茶屋（京都市 京都府）」）。欄の候補（`PlaceChoice.label`）と同じ形
    var label: String {
        LocationMatch.fieldText(name, area: [city, area].compactMap { $0 }.filter { !$0.isEmpty })
    }

    /// 選んだときに撮影地と一緒に送る座標。**約1kmに丸める**（地名の候補を選んだときと同じ細かさ）
    var coordsToSend: Photo.Coords { PhotoPlaceHints.rounded(coords) }
}

/// 撮影地の候補を、写真の位置（EXIF）と撮った時刻から探す決まり（2026-12-14）。
///
/// 今までは、位置のある写真には市区町村の名前（「京都市, 京都府」）だけが自動で入り、位置の無い写真
/// （位置を記録しないカメラの写真など）は字を打つしかなかった。あとで投稿すると「これどこだっけ」になる。
///
/// - **位置のある写真:** 写真の位置の近くの場所（寺、公園、店など。Apple の地図）を候補に出す。押せば撮影地になる
/// - **位置の無い写真:** 同じ投稿の写真か、端末の写真ライブラリで**同じ頃に撮った写真**の位置から探す
///   （ライブラリを読むのは、写真ライブラリの許可があるときだけ）
/// - **自動では入れない。** 候補を出すだけで、決めるのは本人（違う場所が黙って公開されない）
/// - **外へ出る位置は約1kmに丸める。** Apple の地図に渡すのは丸めた位置（`requestCenter`）。丸める前の位置は
///   端末の中で近い順に並べるのに使うだけ。同じ頃の写真の位置はサーバーへ送らない
/// - **費用は増えない。** Apple の地図（MapKit）は端末から引き、当サイトのサーバーを通らない
enum PhotoPlaceHints {

    /// Apple の地図に頼む半径（m）。中心を約1kmに丸めるので、丸めたずれ（最大 約0.7km）を見込んで広めにとる
    static let requestRadiusMeters: Double = 1_500
    /// 候補にする距離の上限（km）。丸める前の写真の位置から測れるとき
    static let maxKmFromExact: Double = 0.8
    /// 丸めた位置しか分からない（下書きから戻した写真など）ときの上限（km）
    static let maxKmFromRounded: Double = 1.6
    /// 出す数
    static let limit = 3
    /// 「同じ頃」と呼ぶ時間（前後90分）。これより離れた写真の位置は使わない
    static let timeWindow: TimeInterval = 90 * 60

    /// 種類ごとの重み（距離に掛ける）。**名所を先に**——同じくらいの近さなら、店より寺や公園を出す
    static func weight(_ kind: NearbyPlace.Kind) -> Double {
        switch kind {
        case .sight: return 1
        case .food: return 1.6
        case .other: return 2.2
        }
    }

    /// 約1km（小数第2位）に丸める（`ImagePreparer.readCoords` と同じ細かさ）
    static func rounded(_ coords: Photo.Coords) -> Photo.Coords {
        Photo.Coords(lat: (coords.lat * 100).rounded() / 100, lng: (coords.lng * 100).rounded() / 100)
    }

    /// Apple の地図に渡す中心。**丸めた位置だけ**
    static func requestCenter(_ coords: Photo.Coords) -> Photo.Coords { rounded(coords) }

    /// 近くの場所を引いた結果の控えの鍵（丸めた中心。同じ所で撮った写真は1回で済む）
    static func cacheKey(_ coords: Photo.Coords) -> String {
        let center = requestCenter(coords)
        return String(format: "%.2f,%.2f", center.lat, center.lng)
    }

    /// 候補の並び。種類の重みを掛けた距離の近い順・同じ名前は1つ・上限より遠いものは出さない
    /// - Parameters:
    ///   - from: 測る位置（丸める前の写真の位置があればそれ）
    ///   - exact: `from` が丸める前の位置か（遠さの上限が変わる）
    static func rank(_ places: [NearbyPlace], from: Photo.Coords, exact: Bool, limit: Int = limit) -> [NearbyPlace] {
        let maxKm = exact ? maxKmFromExact : maxKmFromRounded
        var measured: [RankedPlace] = []
        measured.reserveCapacity(places.count)
        for place in places {
            let name = place.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let km: Double = TravelDistance.kilometers(from: from, to: place.coords)
            guard km <= maxKm else { continue }
            // すぐそば（30m 以内）は同じ近さとみなし、種類の重みで並べる
            let score: Double = max(km, 0.03) * weight(place.kind)
            measured.append(RankedPlace(place: place, score: score))
        }
        measured.sort(by: RankedPlace.isBefore)
        var names = Set<String>()
        var out: [NearbyPlace] = []
        for entry in measured where names.insert(MapSearch.fold(entry.place.name)).inserted {
            out.append(entry.place)
            if out.count >= limit { break }
        }
        return out
    }

    private struct RankedPlace {
        let place: NearbyPlace
        let score: Double

        /// 点の小さい方が先。同じなら名前順（毎回同じ並び）
        static func isBefore(_ a: RankedPlace, _ b: RankedPlace) -> Bool {
            if a.score != b.score { return a.score < b.score }
            return a.place.name < b.place.name
        }
    }

    /// 撮った時刻がいちばん近い写真の位置。`timeWindow` より離れていれば nil
    static func nearestInTime(to target: Date, among shots: [(date: Date, coords: Photo.Coords)],
                              window: TimeInterval = timeWindow) -> Photo.Coords? {
        var best: (gap: TimeInterval, coords: Photo.Coords)?
        for shot in shots {
            let gap = abs(shot.date.timeIntervalSince(target))
            guard gap <= window else { continue }
            if best == nil || gap < best!.gap { best = (gap, shot.coords) }
        }
        return best?.coords
    }

    /// 前後90分の外でも「同じ所に居た」と言える間（前と後ろのどちらも、この時間の中に写真があるとき）
    static let stayWindow: TimeInterval = 3 * 60 * 60
    /// 前と後ろの写真がこれより近ければ、間もそこに居たと見る（km）
    static let stayKm: Double = 1

    /// 端末の写真から決めた、その時刻に居た所
    struct Stay: Equatable, Sendable {
        let coords: Photo.Coords
        /// 前後90分の写真で決まったか（前と後ろの写真から推した所は false）
        let isSameTime: Bool
    }

    /// その時刻に居た所（2026-12-26）。
    /// 1. 前後90分のいちばん近い写真（`nearestInTime`）
    /// 2. 無ければ、**同じ日の前と後ろの写真がどちらも同じ所**（`stayWindow` の中、`stayKm` 以内）のとき、近い方の位置。
    ///    🔴 片側だけの遠い時刻の写真は使わない。朝に京都、夕方に大阪の日の昼は、どちらでも当て推量になる
    static func placeAt(_ target: Date, among shots: [(date: Date, coords: Photo.Coords)],
                        calendar: Calendar = .current) -> Stay? {
        if let near = nearestInTime(to: target, among: shots) { return Stay(coords: near, isSameTime: true) }
        let sameDay = shots.filter {
            abs($0.date.timeIntervalSince(target)) <= stayWindow && calendar.isDate($0.date, inSameDayAs: target)
        }
        guard let before = sameDay.filter({ $0.date <= target }).max(by: { $0.date < $1.date }),
              let after = sameDay.filter({ $0.date > target }).min(by: { $0.date < $1.date }),
              TravelDistance.kilometers(from: before.coords, to: after.coords) <= stayKm else { return nil }
        let nearer = target.timeIntervalSince(before.date) <= after.date.timeIntervalSince(target) ? before : after
        return Stay(coords: nearer.coords, isSameTime: false)
    }

    /// 「同じ日」と呼ぶ時間（前後24時間）。時差の無い撮影日時は最大で半日あまりずれるので、日付では切らない
    static let dayWindow: TimeInterval = 24 * 60 * 60

    /// 同じ日に居た所
    struct Sighting: Equatable, Sendable {
        let coords: Photo.Coords
        /// そこに居た時刻。確かなときだけ
        var at: Date?
    }

    /// 同じ投稿のほかの写真のうち、同じ日に撮った写真の位置。どちらかの時刻が分からない写真は、一緒に選んだので入れる
    static func whereabouts(of shot: Shot, in post: [Shot]) -> [Sighting] {
        post.compactMap { other in
            guard other.id != shot.id, let coords = other.bestCoords else { return nil }
            if let a = shot.hint?.takenAt, let b = other.hint?.takenAt, abs(a.timeIntervalSince(b)) > dayWindow { return nil }
            return Sighting(coords: coords, at: other.hint?.takenAtIsExact == true ? other.hint?.takenAt : nil)
        }
    }

    // MARK: - その日に居た所

    /// これより近い写真は、同じ1か所とまとめる（km）
    static let dayPlaceKm: Double = 1
    /// その日の場所を出す数
    static let dayPlaceLimit = 5

    /// その日に居た所の1つ
    struct DayPlace: Equatable, Sendable {
        let coords: Photo.Coords
        /// `coords` が丸める前の位置か
        let exact: Bool
        /// そこで撮った、時刻のいちばん近い写真（写真ライブラリの印。札の絵）。読めなければ nil
        var photoId: String?
        /// 一緒に選んだ写真だけから分かった所か
        var isTogether: Bool
    }

    /// その日（前後24時間）に居た所。1km でまとめ、時刻の近い順に `dayPlaceLimit` か所まで。**同じ頃の写真とは言えないので、押すまで何も決めない。**
    /// - 一緒に選んだ写真の所は、時刻に関係なく入れる（カメラの日付が初期値のこともある）。その日のほかの所で5つ埋まっていても、1つは残す
    /// - 前後90分の写真で決めた所（`center`）と、推した家（`home`）の近くは出さない
    static func dayPlaces(for shot: Shot, in post: [Shot], library: [LibraryShot], besides center: Photo.Coords?,
                          home: Photo.Coords?) -> [DayPlace] {
        let target = shot.hint?.takenAt
        func isUsable(_ coords: Photo.Coords) -> Bool {
            if let center, TravelDistance.kilometers(from: center, to: coords) <= dayPlaceKm { return false }
            if let home, TravelDistance.kilometers(from: home, to: coords) <= LibraryTrips.nearHomeKm { return false }
            return true
        }
        func gap(_ date: Date?) -> TimeInterval? {
            guard let target, let date else { return nil }
            let gap = abs(date.timeIntervalSince(target))
            return gap <= dayWindow ? gap : nil
        }
        var timed: [(gap: TimeInterval, place: DayPlace)] = []
        for one in library {
            guard let gap = gap(one.date), let coords = one.coords, isUsable(coords) else { continue }
            timed.append((gap, DayPlace(coords: coords, exact: true, photoId: one.id, isTogether: false)))
        }
        var untimed: [DayPlace] = []
        // 1枚選んで教えた所は、時刻が離れていても残す（下の「1つは残す」に入る）。同じ頃に撮った写真が先
        let taught = post.filter { $0.id != shot.id && $0.bestCoords == nil }
            .compactMap { other in other.chosen.map { (gap: gap(other.hint?.takenAt) ?? .infinity, photo: $0) } }
        for one in taught.sorted(by: { $0.gap < $1.gap }) where isUsable(one.photo.coords) {
            untimed.append(DayPlace(coords: one.photo.coords, exact: true, photoId: one.photo.photoId, isTogether: false))
        }
        for other in post where other.id != shot.id {
            guard let coords = other.bestCoords, isUsable(coords) else { continue }
            let place = DayPlace(coords: coords, exact: other.hasExact, photoId: other.photoId, isTogether: true)
            if let gap = gap(other.hint?.takenAt) { timed.append((gap, place)) } else { untimed.append(place) }
        }
        timed.sort { $0.gap < $1.gap }
        let near = grouped(timed.map(\.place))
        let others = grouped(near + untimed).dropFirst(near.count)
        return Array((near.prefix(others.isEmpty ? dayPlaceLimit : dayPlaceLimit - 1) + others).prefix(dayPlaceLimit))
    }

    /// 近い所を1つにまとめる（先に出た方を残す）。ライブラリにも写真のある所は、その写真を札の絵に使う
    private static func grouped(_ places: [DayPlace]) -> [DayPlace] {
        var out: [DayPlace] = []
        for place in places {
            guard let known = out.firstIndex(where: { TravelDistance.kilometers(from: $0.coords, to: place.coords) <= dayPlaceKm }) else {
                out.append(place)
                continue
            }
            if out[known].photoId == nil { out[known].photoId = place.photoId }
            if !place.isTogether { out[known].isTogether = false }
        }
        return out
    }

    // MARK: - 1枚で教える

    /// 同じ場所で撮ったと、本人が選んだ1枚（端末の中だけ。サーバーへも下書きへも残さない）
    struct ChosenPhoto: Equatable, Sendable {
        /// 丸める前の位置
        let coords: Photo.Coords
        let takenAt: Date?
        /// 写真ライブラリの印（読む許可があるときだけ）
        var photoId: String?
    }

    /// これより小さい差は、時計のずれと見ない（iPhone で撮った少しあとにカメラで撮るのはふつう）
    static let clockTolerance: TimeInterval = 30 * 60
    /// 選んだ1枚がこれより昔なら、前に同じ場所で撮った写真と見て、時計のずれを読まない。
    /// カメラの日付の間違いは、初期値に戻って昔になることがほとんどで、何日も先に進んでいることは少ない
    static let oldChoice: TimeInterval = 7 * dayWindow

    /// カメラの時計のずれ（足すと正しい時刻になる秒数）。`place` で撮ったと分かった写真の時刻 `takenAt` を、
    /// 端末の写真（`library`。その日の、位置のある写真）がその場所（`km` 以内）で撮られた時刻と比べる。
    /// - その場所に居た間（前と後ろの写真がどちらもその場所）なら 0
    /// - 外なら、その場所でいちばん近い時刻の写真との差。その場所の写真が無ければ nil。
    ///   ただし、ほかの写真（`others`・同じカメラで撮った時刻）が裏づけるときだけ（`isBackedUp`）で、裏づけなければ 0
    /// - `chosen` は本人が選んだ1枚。前後24時間より離れていれば、カメラの日付が違うと見て、その差をずれとする（`oldChoice` より昔なら nil）
    static func clockShift(takenAt: Date, at place: Photo.Coords, km: Double, library: [LibraryShot],
                           others: [Date] = [], chosen: ChosenPhoto? = nil) -> TimeInterval? {
        var shots = library
        if let chosen, let date = chosen.takenAt {
            let gap = date.timeIntervalSince(takenAt)
            if abs(gap) > dayWindow { return gap < -oldChoice ? nil : gap }
            shots.append(LibraryShot(id: chosen.photoId ?? "", date: date, lat: chosen.coords.lat, lng: chosen.coords.lng))
        }
        func isHere(_ shot: LibraryShot) -> Bool {
            shot.coords.map { TravelDistance.kilometers(from: $0, to: place) <= km } ?? false
        }
        let before = shots.filter { $0.date <= takenAt }.max { $0.date < $1.date }
        let after = shots.filter { $0.date >= takenAt }.min { $0.date < $1.date }
        let isHereBefore = before.map(isHere) ?? false, isHereAfter = after.map(isHere) ?? false
        if isHereBefore, isHereAfter { return 0 }
        let gaps = shots.filter(isHere).map { $0.date.timeIntervalSince(takenAt) }
        guard let gap = gaps.min(by: { abs($0) < abs($1) }) else { return nil }
        guard abs(gap) >= clockTolerance else { return 0 }
        // 片側だけその場所で、反対側のよその場所の写真がすぐ隣（`clockTolerance` 以内）でなければ、長く居ただけかもしれない
        func isElsewhereNow(_ shot: LibraryShot?) -> Bool {
            shot.map { !isHere($0) && abs($0.date.timeIntervalSince(takenAt)) < clockTolerance } ?? false
        }
        let stay: Stayed
        if (isHereBefore && !isElsewhereNow(after)) || (isHereAfter && !isElsewhereNow(before)) {
            stay = .maybe
        } else {
            stay = !isHereBefore && !isHereAfter && (isElsewhereNow(before) || isElsewhereNow(after)) ? .no : .unlikely
        }
        return isBackedUp(gap, others: others.filter { abs($0.timeIntervalSince(takenAt)) <= dayWindow - abs(gap) }, library: shots,
                          stay: stay) ? gap : 0
    }

    /// カメラの時刻に、その場所に居たか
    private enum Stayed {
        /// 長く居ただけかもしれない
        case maybe
        /// 居られないはず
        case unlikely
        /// 前も後ろもよその場所で、すぐ隣の時刻（`clockTolerance` 以内）によその場所の写真がある
        case no
    }

    /// 時計が `gap` ずれていると言ってよいか。ほかの写真の時刻に iPhone の写真があれば時計は合っていて、直した時刻にあればずれている。
    /// - その場所に長く居ただけかもしれないときは（`.maybe`）、半分より多くがずれを裏づけ、それが合っている印の2倍より多いときだけ
    /// - 居られないはずのときは、合っている印が無いか、ずれを裏づける方が多いとき
    /// - よその場所に居た時刻なら（`.no`）、同じ数でも。iPhone でこまめに撮る人は、どちらの時刻にも写真があって差が付かない
    ///
    /// 🔴 どちらとも読めるときは、時計は合っていると見る（正しい並びを崩さない）。ずれた人は、もう1枚決めれば直る
    private static func isBackedUp(_ gap: TimeInterval, others: [Date], library: [LibraryShot], stay: Stayed) -> Bool {
        func matches(_ shift: TimeInterval) -> Int {
            others.filter { date in
                library.contains { abs($0.date.timeIntervalSince(date) - shift) < clockTolerance }
            }.count
        }
        let asIs = matches(0), shifted = matches(gap)
        switch stay {
        case .maybe: return shifted * 2 > others.count && shifted > asIs * 2
        case .unlikely: return shifted > asIs || asIs == 0
        case .no: return shifted >= asIs
        }
    }

    // MARK: - 行けない所

    /// その時間で動ける広さ（km）。飛行機の速さに、遠くから写した山などの分（100km）を足す。
    /// 🔴 車や新幹線の速さまで狭めない。飛行機で移動した日の正しい候補を消す
    static func reachKm(_ gap: TimeInterval) -> Double { 100 + 900 * abs(gap) / 3600 }

    /// 前後90分の写真の位置（`seen`）から、`place` に行けないと言えるか。いちばん近い時刻の写真で決める。
    /// その写真とほかの写真が互いに行けない距離なら、どれかは人からもらった写真なので、何も言えない
    static func isOutOfReach(_ place: Photo.Coords, at time: Date, seen: [Sighting]) -> Bool {
        let shots = seen.compactMap { one in one.at.map { (gap: $0.timeIntervalSince(time), coords: one.coords) } }
            .filter { abs($0.gap) <= timeWindow }
        guard let nearest = shots.min(by: { abs($0.gap) < abs($1.gap) }) else { return false }
        func far(_ a: Photo.Coords, _ b: Photo.Coords, _ gap: TimeInterval) -> Bool {
            TravelDistance.kilometers(from: a, to: b) > reachKm(gap)
        }
        return far(place, nearest.coords, nearest.gap)
            && !shots.contains { far($0.coords, nearest.coords, $0.gap - nearest.gap) }
    }

    /// 位置を記録しないのがふつうのカメラ（`ExifFields.camera`）か。
    /// 🔴 スマホの写真に位置が無いのは、人からもらった写真のことが多い。持ち主の居た所とは比べない。知らない機種も同じ
    static func isStandaloneCamera(_ camera: String?) -> Bool {
        guard let name = camera?.lowercased() else { return false }
        // ソニーとパナソニックは、同じ名前のスマホがある
        if name.hasPrefix("sony") { return ["ilce-", "ilme-", "ilca-", "dsc-", "zv-", "slt-", "nex-"].contains(where: name.contains) }
        if name.hasPrefix("panasonic") { return ["dc-", "dmc-"].contains(where: name.contains) }
        return ["canon", "nikon", "fujifilm", "olympus", "om digital", "ricoh", "pentax", "sigma", "hasselblad", "leica camera"]
            .contains(where: name.hasPrefix)
    }

    /// EXIF の撮影日時（`2026:09:13 08:21:05`）を時刻にする。時差（`+09:00`）が読めればそれで、
    /// 読めなければ `fallback`（端末の時間帯）で読む。読めない値は nil
    static func takenAt(dateTimeOriginal raw: String?, offset: String?, fallback: TimeZone = .current) -> Date? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = offset.flatMap(timeZone(offset:)) ?? fallback
        parser.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return parser.date(from: raw)
    }

    /// `+09:00`・`-05:30` を時間帯にする。読めなければ nil
    static func timeZone(offset raw: String) -> TimeZone? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count == 6, let sign = text.first, sign == "+" || sign == "-" else { return nil }
        let parts = text.dropFirst().split(separator: ":")
        guard parts.count == 2, let hours = Int(parts[0]), let minutes = Int(parts[1]),
              (0...14).contains(hours), (0..<60).contains(minutes) else { return nil }
        let seconds = (hours * 3600 + minutes * 60) * (sign == "-" ? -1 : 1)
        return TimeZone(secondsFromGMT: seconds)
    }

    // MARK: - 探す位置（写真ごと）

    /// 候補を探す位置と、その出どころ
    struct Center: Equatable {
        enum Source: Equatable {
            /// この写真の位置
            case photo
            /// 同じ場所で撮ったと、本人が選んだ写真の位置
            case chosen
            /// 同じ投稿のほかの写真の位置
            case otherPhoto
            /// 端末の写真ライブラリで同じ頃に撮った写真の位置
            case library
        }
        let coords: Photo.Coords
        /// `coords` が丸める前の位置か
        let exact: Bool
        let source: Source
        /// その写真をここで撮ったと言えるか（2026-12-26）。写真そのものの位置か、**どちらの時刻も確かで**前後90分の写真の位置だけ。
        /// 時差の無い撮影日時、保存した時刻、時刻の無い写真、前と後ろから推した所は false。
        /// 🔴 false の位置で、写真の字から分かった場所を消さない（`PlaceCandidates.agreeing`）
        let isSure: Bool
    }

    /// 写真1枚ぶんの材料
    struct Shot: Equatable {
        let id: UUID
        /// 約1kmに丸めた位置（`Prepared.coords`）
        let coords: Photo.Coords?
        let hint: PhotoPlaceHint?
        /// 写真ライブラリの印（アプリの写真の一覧から選んだ写真だけ）
        var photoId: String?
        /// 同じ場所で撮ったと、本人が選んだ1枚
        var chosen: ChosenPhoto?

        var bestCoords: Photo.Coords? { hint?.exactCoords ?? coords }
        var hasExact: Bool { hint?.exactCoords != nil }
    }

    /// 候補を探す位置。
    /// 1. この写真の位置。無ければ、同じ場所で撮ったと本人が選んだ写真の位置
    /// 2. 同じ投稿で、撮った時刻が前後90分の写真の位置（いちばん近い時刻）
    /// 3. 端末の写真ライブラリで同じ頃に撮った写真の位置（`library`・呼び手が引いておく）
    /// 4. 同じ投稿のほかの写真の位置（**どちらかの時刻が分からないときだけ**。2026-12-26 判断: 時刻がどちらも分かっていて
    ///    90分より離れているなら、別の日や別の所の写真かもしれないので使わない）
    ///
    /// 🔴 **「地図に位置を載せる」がオフなら探さない**（オフは「写真の位置を使わない」・今までの決まりと同じ線）
    static func center(for shot: Shot, in post: [Shot], library: Stay?, attaches: Bool) -> Center? {
        guard attaches else { return nil }
        if let own = shot.bestCoords { return Center(coords: own, exact: shot.hasExact, source: .photo, isSure: true) }
        if let chosen = shot.chosen { return Center(coords: chosen.coords, exact: true, source: .chosen, isSure: true) }
        let others = post.filter { $0.id != shot.id && $0.bestCoords != nil }
        if let target = shot.hint?.takenAt {
            var best: (gap: TimeInterval, shot: Shot)?
            for other in others {
                guard let date = other.hint?.takenAt else { continue }
                let gap = abs(date.timeIntervalSince(target))
                guard gap <= timeWindow else { continue }
                if best == nil || gap < best!.gap { best = (gap, other) }
            }
            if let found = best?.shot, let coords = found.bestCoords {
                return Center(coords: coords, exact: found.hasExact, source: .otherPhoto,
                              isSure: shot.hint?.takenAtIsExact == true && found.hint?.takenAtIsExact == true)
            }
        }
        if let library {
            return Center(coords: library.coords, exact: true, source: .library,
                          isSure: library.isSameTime && shot.hint?.takenAtIsExact == true)
        }
        let untimed = others.first { shot.hint?.takenAt == nil || $0.hint?.takenAt == nil }
        if let other = untimed, let coords = other.bestCoords {
            return Center(coords: coords, exact: other.hasExact, source: .otherPhoto, isSure: false)
        }
        return nil
    }

    /// 端末の写真ライブラリで同じ頃の写真を探す必要があるか（この写真に位置が無く、同じ投稿に同じ頃の写真も無い）
    static func needsLibraryLookup(for shot: Shot, in post: [Shot], attaches: Bool) -> Bool {
        guard attaches, shot.bestCoords == nil, shot.hint?.takenAt != nil else { return false }
        let center = center(for: shot, in: post, library: nil, attaches: attaches)
        // 時刻の分からないほかの写真の位置（4）は、ライブラリの同じ頃の写真より弱い
        return center == nil || center?.source == .otherPhoto && !hasSameTimeOther(shot, in: post)
    }

    private static func hasSameTimeOther(_ shot: Shot, in post: [Shot]) -> Bool {
        guard let target = shot.hint?.takenAt else { return false }
        return post.contains { other in
            guard other.id != shot.id, other.bestCoords != nil, let date = other.hint?.takenAt else { return false }
            return abs(date.timeIntervalSince(target)) <= timeWindow
        }
    }
}
