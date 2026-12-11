import Foundation

/// 端末の検索（Spotlight）に載せる中身と、押されたときの行き先（案8・2026-12-11・板 P120Spotlight）。
///
/// 🔴 **載せるのは自分の旅と自分の写真（公開しているもの）だけ。** ほかの人の写真は載せない
/// （「他人の写真は、その人のもの」。端末の検索から他人の写真を開く道を作らない）。
/// 呼ぶ側はマイページの自分の写真だけを渡し、ここでも持ち主の id で絞り直す。
///
/// ログアウトしたら全部消す（同じ端末の次の人に前の人の旅を見せない・`OwnSpotlightIndexer`）。
/// 画面を持たない層に置いて、Linux の `swift test` で見張る（索引の係は `#if canImport(CoreSpotlight)`）。
enum OwnSpotlight {

    /// 1件の載せ物
    struct Entry: Equatable, Sendable {
        let id: String
        let title: String
        let detail: String
        let keywords: [String]
    }

    /// 押されたときの行き先
    enum Route: Equatable, Sendable {
        case trips
        case posts
    }

    /// 載せる写真の数の上限（端末の検索の索引を膨らませない・新しい順）
    static let photoLimit = 300
    /// 索引の区分（消すときにまとめて消す）
    static let domain = "com.journeyphoto.own"

    static let tripPrefix = "trip:"
    static let photoPrefix = "photo:"

    /// 自分の写真と旅から、載せる物を作る。`ownerId` と違う持ち主の写真は落とす
    static func entries(photos: [Photo], trips: [TripBook.Trip], ownerId: String) -> [Entry] {
        // 自分の写真のうち、公開しているものだけ（非公開・下書きは端末の検索にも出さない）
        let mine = photos.filter { PhotoOwnership.isMine(photo: $0, me: ownerId) && $0.published != false }
        let mineIds = Set(mine.map(\.id))
        // 旅は、中の写真が全部自分の公開の写真のときだけ（自分だけの一冊は載せない）
        let tripEntries = trips.filter { trip in
            !trip.isPrivate && !trip.photos.isEmpty && trip.photos.allSatisfy { mineIds.contains($0.id) }
        }.map(tripEntry)
        let photoEntries = mine.prefix(photoLimit).map(photoEntry)
        return tripEntries + photoEntries
    }

    static func tripEntry(_ trip: TripBook.Trip) -> Entry {
        let place = LocationMatch.display(trip.place)
        let count = trip.photos.count
        let range = TripBook.dateRange(from: trip.start, to: trip.end)
        let detail = L("\(range)　\(count)枚", count == 1 ? "\(range), 1 photo" : "\(range), \(count) photos")
        return Entry(id: tripPrefix + trip.id, title: TripBook.tripTitle(of: trip), detail: detail,
                     keywords: keywords([place, L("旅", "trip"), "journey.photo"]))
    }

    static func photoEntry(_ photo: Photo) -> Entry {
        let place = LocationMatch.display(photo.location)
        let day = PhotoSpoken.day(photo) ?? ""
        let detail = [place, day].filter { !$0.isEmpty }.joined(separator: L("、", ", "))
        return Entry(id: photoPrefix + photo.id, title: photo.accessibilityText, detail: detail,
                     keywords: keywords([place] + (photo.tags ?? []) + ["journey.photo"]))
    }

    /// 押された載せ物の行き先。知らない形なら nil（何もしない）
    static func route(forIdentifier id: String) -> Route? {
        if id.hasPrefix(tripPrefix), id.count > tripPrefix.count { return .trips }
        if id.hasPrefix(photoPrefix), id.count > photoPrefix.count { return .posts }
        return nil
    }

    private static func keywords(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        return raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
