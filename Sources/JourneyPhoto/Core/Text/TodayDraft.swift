import Foundation

/// **今日撮った写真を、その日のうちにホームの札で差し出す。** 端末の写真から**今日の分だけ**を1冊の `LibraryTrip` にまとめ、
/// 旅の下書きと同じ札（`HomeTripDraftCard`）と見直しの画面に渡す。
///
/// - **端末の中だけで決める。** 送るのは最後に投稿した写真だけ
/// - 旅の下書きが出る日は、旅の札を先に出す（`HomeTopCardView.developChoice`）
/// - 🔴 はじめに選んでおくのは、位置の付いた写真だけ。ほかのアプリから保存した画像も日付は今日になるので、もらった写真や書類の画像を、
///   選んだ形で公開の投稿へ送らない。家の近くの写真は、ほかが2枚に足りない日だけ。位置の付いた写真が1枚も無い日は全部から選ぶ
/// - 載せた写真は外す（撮影日時の壁時計で突き合わせる）
/// - 札の id は `today:YYYY-MM-DD`。× は旅の下書きと同じ控え（`DevelopProgressStore`）に残り、日が替われば別の札になる
enum TodayDraft {

    static let idPrefix = "today:"

    static func isToday(_ trip: LibraryTrip) -> Bool { trip.id.hasPrefix(idPrefix) }

    /// 今日撮った写真の一冊。今日の写真が2枚に届かなければ nil（`LibraryTrips.ofDays`）。
    ///
    /// - `shots`: 端末の写真（新しい順でも古い順でもよい・スクリーンショットは入っていない）
    /// - `posted`: 自分の投稿の撮影日と撮影日時（`LibraryTrips.postedShots`）
    /// - `home`: 推した家（確かでなくても渡す・`LibraryTrips.ofDays`）
    static func trip(shots: [LibraryShot], posted: [LibraryTrips.PostedShot], home: LibraryTrips.Home? = nil, now: Date,
                     timeZone: TimeZone = .current) -> LibraryTrip? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let start = calendar.startOfDay(for: now)
        let key = dayKey(start, calendar: calendar)
        return LibraryTrips.ofDays(id: idPrefix + key, first: key, last: key, shots: shots,
                                   posted: posted.filter { $0.key == key }, home: home, timeZone: timeZone)
    }

    /// 投稿の撮影日時（壁時計・秒まで）と同じか。端末の時刻と EXIF は1秒ずれることがあるので前後1秒も見る
    /// （`DeviceTrips.remaining` と同じ幅）
    static func isPosted(_ shot: LibraryShot, stamps: Set<String>, calendar: Calendar) -> Bool {
        guard !stamps.isEmpty else { return false }
        return [-1.0, 0, 1].contains { offset in
            stamps.contains(LibraryTrips.wallStamp(shot.date.addingTimeInterval(offset), calendar: calendar))
        }
    }

    /// 初めから選んでおく写真（`preferred`）。多ければ1日の中で均等に間引く（日時順の id）
    static func frames(of trip: LibraryTrip, limit: Int = DevelopTrips.frameLimit) -> [String] {
        spread(preferred(of: trip).map(\.id), limit: limit)
    }

    /// はじめに選んでよい写真。家の近くでない写真、それが一冊に足りなければ位置の付いた写真、1枚も無ければ全部
    /// （地元の祭りで30枚撮った日に、帰りの1枚だけが選ばれていた）
    static func preferred(of trip: LibraryTrip) -> [LibraryShot] {
        let away = trip.awayShots
        guard away.count < TripBook.minPhotos else { return away }
        let located = trip.locatedShots
        return located.isEmpty ? trip.shots : located
    }

    /// 並び（日時順）を `limit` 枚まで均等に間引く。少なければそのまま（ストーリーの束も使う・`TodayStory`）
    static func spread(_ ids: [String], limit: Int) -> [String] {
        guard limit > 0, ids.count > limit else { return ids }
        let step = Double(ids.count) / Double(limit)
        return (0..<limit).map { ids[min(ids.count - 1, Int((Double($0) + 0.5) * step))] }
    }

    /// 札と見直しの画面の題。観光スポットに当たれば、いちばん写真の多い所の名前（「明月院の写真」）、無ければ「今日の写真」
    static func title(name: String?) -> String {
        if let name, !name.trimmingCharacters(in: .whitespaces).isEmpty {
            return L("\(name)の写真", "Photos at \(name)")
        }
        return L("今日の写真", "Today's photos")
    }

    /// 題に使う場所の名前（写真の多い観光スポット）
    static func placeName(_ places: [TripAlbumDraft.Place]) -> String? {
        places.filter(\.isNamed).max { a, b in
            a.shotIds.count != b.shotIds.count ? a.shotIds.count < b.shotIds.count : a.name > b.name
        }?.name
    }

    // MARK: - 札の字

    static var eyebrow: String { L("今日撮った写真", "TODAY'S PHOTOS") }
    static var eyebrowSpoken: String { L("今日撮った写真", "Today's photos") }
    static var closeLabel: String { L("今日の写真は出さない", "Don't show today's photos") }
    /// × の読み上げの補足
    static var closeHint: String { L("今日はもう出しません", "Hides it for today") }
    /// 日付の代わりの字（「今日　8枚　2か所」）
    static var dayLabel: String { L("今日", "Today") }

    private static func dayKey(_ day: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
