import Foundation

/// **今日撮った写真を、その日のうちにホームの札で差し出す**（2026-12-21 ひゃんさん「撮ったはいいけど、投稿するのがめんどくさい」
/// 「お願い」・板 41b）。
///
/// 旅の下書き（`DevelopTrips`）は、家から50km以上離れた旅が終わった次の日にしか出ない。今日撮った写真や家の近くの写真は
/// どこにも出ず、＋から選び直すしかなかった。ここでは端末の写真（`DeviceTripShelfStore.shots`）から**今日の分だけ**を
/// 1冊の `LibraryTrip` にまとめ、旅の下書きと同じ札（`HomeTripDraftCard`）と見直しの画面（`TripDraftReviewView`）に渡す。
///
/// - **端末の中だけで決める。** 送るのは最後に投稿した写真だけ（旅の下書きと同じ）
/// - 旅の下書きが出る日は、旅の札を先に出す（`HomeTopCardView.developChoice`）
/// - はじめに選んでおくのは、位置の付いた写真だけ（2026-12-22）。ほかのアプリから保存した画像も端末の日付は今日になり、
///   位置は付いていない。もらった写真や書類の画像を、選んだ形で公開の投稿へ送らない。位置の付いた写真が1枚も無い日
///   （カメラの位置情報がオフの人）は、今までどおり全部から選ぶ。どちらも画面には全部並び、押せば足せる
/// - 載せた写真は外す（撮影日時の壁時計で突き合わせる。合わない投稿は数えないだけで、札は消さない）
/// - 札の id は `today:YYYY-MM-DD`。× は旅の下書きと同じ控え（`DevelopProgressStore`）に残り、日が替われば別の札になる
///   （＝今日はもう出さない）。「あとで」は置かず、その場所は「ストーリーにする」（`TodayStory`・板 43f）
enum TodayDraft {

    static let idPrefix = "today:"
    /// 札に出す最小の枚数（一冊と同じ2枚から・`TripBook.minPhotos`）
    static let minPhotos = TripBook.minPhotos

    static func isToday(_ trip: LibraryTrip) -> Bool { trip.id.hasPrefix(idPrefix) }

    /// 今日撮った写真の一冊。今日の写真が `minPhotos` 枚に届かなければ nil。
    ///
    /// - `shots`: 端末の写真（新しい順でも古い順でもよい・スクリーンショットは入っていない）
    /// - `posted`: 自分の投稿の撮影日と撮影日時（`LibraryTrips.postedShots`）
    static func trip(shots: [LibraryShot], posted: [LibraryTrips.PostedShot], now: Date,
                     timeZone: TimeZone = .current) -> LibraryTrip? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        let today = shots.filter { $0.date >= start && $0.date < end }.sorted { $0.date < $1.date }
        guard today.count >= minPhotos else { return nil }

        let key = dayKey(start, calendar: calendar)
        let stamps = Set(posted.filter { $0.key == key }.compactMap(\.stamp))
        let kept = today.filter { !isPosted($0, stamps: stamps, calendar: calendar) }
        guard kept.count >= minPhotos else { return nil }

        let base = LibraryTrip(id: idPrefix + key, shots: [], start: kept[0].date, end: kept[kept.count - 1].date,
                               days: [], center: LibraryTrips.busiestCellCenter(of: kept), timeZone: timeZone,
                               zoneIsKnown: true)
        return LibraryTrips.keeping(base, shots: kept, postedCount: today.count - kept.count)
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

    /// はじめに選んでよい写真。位置の付いた写真があればそれだけ、1枚も無ければ全部
    static func preferred(of trip: LibraryTrip) -> [LibraryShot] {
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
    /// × の読み上げの補足（今日の札には「あとで」が無い・`TodayStory`）
    static var closeHint: String { L("今日はもう出しません", "Hides it for today") }
    /// 日付の代わりの字（「今日　8枚　2か所」）
    static var dayLabel: String { L("今日", "Today") }

    private static func dayKey(_ day: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
