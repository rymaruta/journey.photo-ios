import Foundation

/// **グループの仲間と同じ日に撮った自分の写真を、グループの「写真」に持ち寄る**（2026-12-22）。
///
/// 仲間が写真を足しても、自分の写真を足すには「写真を足す」から写真の一覧を開き、その日まで送って1枚ずつ探していた。
/// 仲間が足した写真の撮影日を見て、同じ日に自分がこの iPhone で撮った写真があれば、格子の上に札を1枚出す
/// （`GroupPhotoShareCard`）。「選んで足す」で旅の下書きと同じ見直しの画面（`TripDraftReviewView`）を開き、
/// 選んだ写真を、そのグループのアルバムを入れ先にした投稿の画面に並べる。
///
/// 決まり:
/// - **端末の中だけで決める。** 送るのは、利用者が投稿の画面で投稿した写真だけ。サーバーとデータの形は変えない
/// - 見るのは**仲間が足した写真の撮影日**だけ。撮影日の無い写真、自分の写真、持ち主の分からない写真、先の日付の写真は使わない
/// - **続いた日を1つのまとまり**とし、一番新しいまとまりだけを見る（離れた日は別の旅）。長くても `maxDays` 日まで
/// - 載せた写真は外す。残りが2枚に届かなければ出さない（`LibraryTrips.ofDays`）
/// - × で閉じたまとまりは、もう出さない（`GroupPhotoShareStore`・日が1日でも重なれば同じまとまり）
enum GroupPhotoShare {

    /// 一冊の id の頭（`group:<groupId>:<始まりの日>`）。旅の下書き（写真の id）、今日の一冊（`today:`）、旅行プラン（`plan:`）と混ざらない
    static let idPrefix = "group:"
    /// まとまりの長さの上限（日）。毎日のように写真を足すグループでは日がいつまでも続くので、新しい方から2週間で切る
    static let maxDays = 14
    /// 札に並べる写真の数
    static let thumbLimit = 4

    static func isGroup(_ trip: LibraryTrip) -> Bool { trip.id.hasPrefix(idPrefix) }

    /// 仲間の写真の日のまとまり（撮った土地の日付・`YYYY-MM-DD`）
    struct Days: Codable, Equatable, Sendable {
        let first: String
        let last: String

        func overlaps(_ other: Days) -> Bool { first <= other.last && other.first <= last }
    }

    /// 札に出す一冊
    struct Offer: Equatable, Sendable {
        let trip: LibraryTrip
        let days: Days
    }

    /// この iPhone の写真（`DeviceTripShelfStore` がもう読んである要約）。`trips` と `zones` は撮った土地の時間帯を知るのに使う
    struct Library: Sendable {
        let shots: [LibraryShot]
        var trips: [LibraryTrip] = []
        var zones: [String: String] = [:]
        /// 推した家。近くの写真は、はじめに選ばず、載せても位置を付けない（今日の札と旅行プランと同じ・2026-12-30）
        var home: LibraryTrips.Home? = nil
        /// 投稿の途中の写真（`TripDraftShelf.allHeldShotIds`）。もう一度差し出さない
        var held: Set<String> = []
    }

    // MARK: - 決める

    /// 札に出す一冊。出すものが無ければ nil
    ///
    /// - `photos`: グループの写真（読めた分）
    /// - `posted`: 自分の写真（下書きも含む）
    /// - `closed`: このグループで × を押したまとまり
    static func offer(groupId: String, photos: [Photo], me: String?, library: Library, posted: [Photo], closed: [Days],
                      now: Date, device: TimeZone = .current) -> Offer? {
        guard let days = days(photos, me: me, now: now, device: device),
              !closed.contains(where: days.overlaps) else { return nil }
        let place = placeTime(of: days, library: library, device: device)
        let trip = LibraryTrips.ofDays(id: "\(idPrefix)\(groupId):\(days.first)", first: days.first, last: days.last,
                                       shots: library.held.isEmpty ? library.shots : library.shots.filter { !library.held.contains($0.id) },
                                       posted: LibraryTrips.postedShots(of: posted), home: library.home,
                                       timeZone: place.zone, alsoStampedIn: [device] + place.near)
        return trip.map { Offer(trip: $0, days: days) }
    }

    /// 仲間が足した写真の、一番新しい続いた日のまとまり
    static func days(_ photos: [Photo], me: String?, now: Date, device: TimeZone = .current) -> Days? {
        guard let me, !me.isEmpty else { return nil }
        // 時計の狂ったカメラの先の日付を「一番新しい」と取り違えない。端末より先に日付の替わる土地の分だけ、明日までを許す
        let tomorrow = LibraryTrips.neighborKeys(of: TripPlanText.ymd(pickedIn: device, now)).last ?? ""
        var keys = Set<String>()
        for photo in photos {
            guard let owner = PhotoOwnership.ownerId(of: photo), owner != me, let day = TakenDay.ymd(photo.date) else { continue }
            let key = String(format: "%04d-%02d-%02d", day.0, day.1, day.2)
            if key <= tomorrow { keys.insert(key) }
        }
        guard let last = keys.max() else { return nil }
        var first = last
        for _ in 1..<maxDays {
            guard let before = LibraryTrips.neighborKeys(of: first).first, before < first, keys.contains(before) else { break }
            first = before
        }
        return Days(first: first, last: last)
    }

    /// 端末の写真の日を切る時間帯。**撮った土地の時間帯**で切る（写真の撮影日は撮った土地の日付なので、海外の旅を端末の
    /// 時間帯で切ると1日ずれる）。その日の旅を端末で見つけていればその旅の時間帯、無ければ写真の位置からの目安、位置も無ければ端末。
    ///
    /// `near` は、時間帯がまだ目安のときに、載せた写真の撮影日時を突き合わせる前後2時間の時間帯。目安は国の境も夏時間も知らず
    /// （パリの冬は +1 だが目安は 0）、そのままだと載せた写真を「まだ載せていない」と数えてしまう
    static func placeTime(of days: Days, library: Library, device: TimeZone) -> (zone: TimeZone, near: [TimeZone]) {
        guard let first = TripPlanText.pickerDate(fromYMD: days.first, in: device),
              let last = TripPlanText.pickerDate(fromYMD: days.last, in: device) else { return (device, []) }
        let halfDay = 43_200.0
        let from = first.addingTimeInterval(-halfDay), to = last.addingTimeInterval(halfDay)
        let guess: TimeZone
        if let trip = library.trips.first(where: { $0.start < to && $0.end >= from }) {
            if let known = library.zones[trip.id].flatMap({ TimeZone(identifier: $0) }) { return (known, []) }
            if trip.zoneIsKnown { return (trip.timeZone, []) }
            guess = trip.timeZone
        } else {
            let near = library.shots.filter { $0.date >= from && $0.date < to }
            guard let center = LibraryTrips.busiestCellCenter(of: near) else { return (device, []) }
            guess = LibraryTrips.guessedTimeZone(longitude: center.lng, at: first, device: device)
        }
        guard guess != device else { return (device, []) }
        let offset = guess.secondsFromGMT(for: first)
        return (guess, [-2, -1, 1, 2].compactMap { TimeZone(secondsFromGMT: offset + $0 * 3_600) })
    }

    // MARK: - 札の字

    /// 札の眉「12月21日〜22日」。見直しの画面の題の下と同じ日付（`TripAlbumDraft.dateRange`）
    static func eyebrow(_ trip: LibraryTrip) -> String { TripAlbumDraft.dateRange(trip) }

    /// 「同じ日に撮ったあなたの写真が 24枚あります」。もう何枚か載せていれば「、あと 18枚」
    static func line(_ trip: LibraryTrip) -> String {
        let count = trip.shots.count
        let days = trip.days.count > 1 ? "days" : "day"
        guard trip.postedCount > 0 else {
            return L("同じ日に撮ったあなたの写真が \(count)枚あります", "You took \(Plural.count(count, "photo")) on the same \(days)")
        }
        return L("同じ日に撮ったあなたの写真が、あと \(count)枚あります", "You have \(Plural.count(count, "more photo")) from the same \(days)")
    }

    /// 札に並べる写真（日時の順に、全体から均等に）
    static func thumbs(_ trip: LibraryTrip) -> [String] { TodayDraft.spread(trip.shots.map(\.id), limit: thumbLimit) }

    /// 並べきれない枚数「＋20」。無ければ nil
    static func more(_ trip: LibraryTrip) -> String? {
        let rest = trip.shots.count - thumbLimit
        return rest > 0 ? L("＋\(rest)", "+\(rest)") : nil
    }

    static var choose: String { L("選んで足す", "Choose and add") }
    static var preparing: String { L("写真を読み込んでいます", "Loading your photos") }
    static var closeLabel: String { L("この日の写真は出さない", "Don't suggest photos from these days") }

    /// 見直しの画面の題「金沢の4人へ」
    static func title(name: String?) -> String {
        guard let name, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return L("グループへ", "For the group") }
        return L("\(name)へ", "For \(name)")
    }
}
