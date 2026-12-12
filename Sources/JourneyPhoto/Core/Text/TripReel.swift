import Foundation

/// 旅を縦の動画にする（2026-12-13 判断・次のおすすめ6案の案2・デザインの頁20 ReelMake）。
///
/// 旅の一冊から、15秒・縦（1080×1920）の動画を作る。並びは**地図の線 → 写真 → 終わり**:
///
/// - 地図の線（3秒）: 暗い地に、たどった場所を真鍮の線でつないでいく。上に「3日間 412 km」と題
/// - 写真（残りを等分）: 1日に1枚（その日でいちばんいいねの多い写真）を時間の順に。足りなければ間を埋める。最大6枚
/// - 終わり（2.5秒）: 黒地に写真を3枚、題、「journey.photo で旅をまとめました」
///
/// **載せるのは全体に公開した写真だけ**（`CollectionScreen.isShareable`・旅をストーリーにと同じ）。
/// 開けるのは自分の一冊だけ（`TripBook.canShare(_:isMine:)`・入口の `TripBookView`）。
/// ここは数と文だけを決める（Linux で試験する）。絵を描いて書き出すのは `TripReelRenderer`
enum TripReel {

    // MARK: - 寸法と長さ

    static let width = 1080
    static let height = 1920
    static let fps = 30
    /// 動画の長さ（秒）
    static let total = 15.0
    static let mapSeconds = 3.0
    static let endSeconds = 2.5
    /// 場面が替わるときに重ねる長さ（秒）
    static let fade = 0.4
    /// 写真の最大の枚数（1枚あたり 1.5 秒より短くしない）
    static let photoLimit = 6
    /// 作れる最小の枚数（1枚だけの旅は動画にしない）
    static let minimumPhotos = 2
    /// 地図に置く点の上限（旅の一冊のたどった場所と同じ）
    static let stopLimit = 6

    /// 全部のコマの数
    static var frameCount: Int { Int((total * Double(fps)).rounded()) }

    // MARK: - 写真を選ぶ

    /// 選んだ写真の位置（並べた全部の写真の中の番号）と、その写真の日
    struct Pick: Equatable {
        let index: Int
        let day: Int
    }

    /// 写真を選ぶ。`days` は日ごとの写真のいいねの数（時間の順）。
    ///
    /// 1. 日が多すぎれば、始めから終わりまで均等に日を選ぶ
    /// 2. 選んだ日から1枚ずつ、いちばんいいねの多い写真（同じ数なら先に撮った写真）
    /// 3. 上限に足りなければ、残りの写真から均等に足す（同じ写真は繰り返さない）
    ///
    /// 返すのは時間の順
    static func picks(days: [(number: Int, likes: [Int])], limit: Int = photoLimit) -> [Pick] {
        var flat: [(day: Int, likes: Int)] = []
        var dayStarts: [Int] = []
        for day in days {
            dayStarts.append(flat.count)
            flat += day.likes.map { (day.number, $0) }
        }
        guard !flat.isEmpty, limit > 0 else { return [] }
        let useful = days.indices.filter { !days[$0].likes.isEmpty }
        let chosenDays = evenly(useful, count: limit)
        var chosen = Set<Int>()
        for dayIndex in chosenDays {
            let likes = days[dayIndex].likes
            guard let best = likes.indices.max(by: { likes[$0] < likes[$1] || (likes[$0] == likes[$1] && $0 > $1) })
            else { continue }
            chosen.insert(dayStarts[dayIndex] + best)
        }
        let rest = flat.indices.filter { !chosen.contains($0) }
        chosen.formUnion(evenly(rest, count: limit - chosen.count))
        return chosen.sorted().map { Pick(index: $0, day: flat[$0].day) }
    }

    /// 並びから `count` 個を均等に選ぶ（両端を含む）。足りなければ全部
    static func evenly<T>(_ items: [T], count: Int) -> [T] {
        guard count > 0 else { return [] }
        guard items.count > count else { return items }
        guard count > 1 else { return [items[items.count / 2]] }
        let last = items.count - 1
        return (0..<count).map { items[Int((Double($0) * Double(last) / Double(count - 1)).rounded())] }
    }

    // MARK: - 場面の並び

    enum Scene: Equatable {
        case map
        case photo(Int)
        case end
    }

    struct Segment: Equatable {
        let scene: Scene
        let start: Double
        let duration: Double
        var end: Double { start + duration }
    }

    /// 場面の並び。地図の線が無い旅（たどった場所が1か所）は、その分を写真に回す。合わせて `total` 秒
    static func timeline(photoCount: Int, hasMap: Bool) -> [Segment] {
        guard photoCount > 0 else { return [] }
        var segments: [Segment] = []
        var time = 0.0
        if hasMap {
            segments.append(Segment(scene: .map, start: 0, duration: mapSeconds))
            time = mapSeconds
        }
        let each = (total - time - endSeconds) / Double(photoCount)
        for index in 0..<photoCount {
            segments.append(Segment(scene: .photo(index), start: time, duration: each))
            time += each
        }
        segments.append(Segment(scene: .end, start: time, duration: total - time))
        return segments
    }

    /// その時刻の場面（番号）と、場面の中の進み（0〜1）
    static func position(at time: Double, in segments: [Segment]) -> (index: Int, progress: Double)? {
        guard let last = segments.indices.last else { return nil }
        let index = segments.firstIndex { time < $0.end } ?? last
        let segment = segments[index]
        let progress = segment.duration > 0 ? (time - segment.start) / segment.duration : 1
        return (index, min(1, max(0, progress)))
    }

    /// 場面が出てくるときの濃さ（最初の `fade` 秒で 0→1）。最初の場面は初めから濃い
    static func fadeIn(index: Int, segment: Segment, at time: Double) -> Double {
        guard index > 0, fade > 0 else { return 1 }
        return min(1, max(0, (time - segment.start) / fade))
    }

    /// 写真をゆっくり寄せる倍率（1.0 → 1.08）。場面の進みに沿って滑らかに
    static func zoom(progress: Double) -> Double {
        let eased = progress * progress * (3 - 2 * progress)
        return 1 + 0.08 * eased
    }

    // MARK: - 地図の線

    /// 縦の地図の点（0〜1 の位置）。上から下へ、左右に振って置く。地名は点の外側（左の点は右へ、右の点は左へ書く）
    static func mapPoints(count: Int) -> [(x: Double, y: Double)] {
        guard count > 0 else { return [] }
        guard count > 1 else { return [(0.5, 0.52)] }
        let top = 0.36, bottom = 0.74
        return (0..<count).map { index in
            let y = top + (bottom - top) * Double(index) / Double(count - 1)
            return (index.isMultiple(of: 2) ? 0.38 : 0.62, y)
        }
    }

    /// 線を引き終えた所（区間の数で数える。2.5 なら3つ目の区間の半ば）。
    /// 地図の場面の最初の 0.2 で待ち、0.85 で引き終える
    static func drawnSegments(progress: Double, stops: Int) -> Double {
        guard stops > 1 else { return 0 }
        let t = min(1, max(0, (progress - 0.2) / 0.65))
        return t * Double(stops - 1)
    }

    // MARK: - 文

    /// 地図の上の眉（「3日間 412 km」）。距離が出せない旅は日数だけ
    static func eyebrow(days: Int, distance: Double?) -> String {
        let daysText = TripBook.daysLabel(days)
        guard TripBook.showsDistance(distance) else { return daysText }
        return "\(daysText)\u{2002}\(TripBook.distanceText(distance)) km"
    }

    /// 写真の上の眉（「2日目」）
    static func dayLabel(_ day: Int) -> String { L("\(day)日目", "DAY \(day)") }

    static var endNote: String { L("journey.photo で旅をまとめました", "Made with journey.photo") }

    // MARK: - 旅の一冊から

    /// 動画にする中身。写真は URL で持つ（読むのは画面・`TripReelView`）
    struct Plan: Equatable, Sendable {
        struct Shot: Equatable, Sendable {
            let url: URL
            let day: Int
            /// 写真の場所（画面に出す形）。分からなければ空
            let place: String
        }
        let title: String
        let eyebrow: String
        /// 地図の点の地名（2か所以上のときだけ。無ければ地図の場面を出さない）
        let stops: [String]
        let shots: [Shot]
        /// 終わりに並べる写真（最大3枚・`shots` の番号）
        var endShots: [Int] { TravelStory.filmPicks(Array(shots.indices)) }
    }

    /// 旅の一冊から中身を作る。**全体に公開した写真が2枚未満なら作らない**（nil）
    static func plan(of trip: TripBook.Trip, distance: Double?) -> Plan? {
        let days = TripBook.days(of: trip).map { day in
            (day: day, photos: day.photos.filter { CollectionScreen.isShareable($0) && $0.detailImageURL != nil })
        }
        let flat = days.flatMap { entry in entry.photos.map { (photo: $0, day: entry.day) } }
        guard flat.count >= minimumPhotos else { return nil }
        let picked = picks(days: days.map { ($0.day.number, $0.photos.map { $0.likes ?? 0 }) })
        let shots: [Plan.Shot] = picked.compactMap { pick in
            let item = flat[pick.index]
            guard let url = item.photo.detailImageURL else { return nil }
            let own = LocationMatch.display(item.photo.location ?? "")
            return Plan.Shot(url: url, day: pick.day, place: own.isEmpty ? LocationMatch.display(item.day.place) : own)
        }
        guard shots.count >= minimumPhotos else { return nil }
        return Plan(title: TripBook.tripTitle(of: trip),
                    eyebrow: eyebrow(days: trip.days, distance: distance),
                    stops: stops(of: flat.map(\.photo), days: flat.map(\.day.number)),
                    shots: shots)
    }

    /// 地図の地名。公開した写真の撮影地を通った順に、続く同じ名前はまとめる。2か所未満なら空（地図を出さない）
    static func stops(of photos: [Photo], days: [Int]) -> [String] {
        var route: [TripBook.RouteStop] = []
        for (photo, day) in zip(photos, days) {
            let place = photo.location?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !place.isEmpty, route.last?.place != place else { continue }
            route.append(TripBook.RouteStop(day: day, place: place))
        }
        let names = TripBook.sampledStops(route, limit: stopLimit)
            .map { LocationMatch.display($0.place) }
            .filter { !$0.isEmpty }
        return names.count >= 2 ? names : []
    }
}
