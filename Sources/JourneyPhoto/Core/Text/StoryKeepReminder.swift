import Foundation

/// **ストーリーが消える前の知らせ**（「〇〇のストーリーはあと3時間で消えます」）。端末の中だけの知らせ（`StoryKeepReminderScheduler`）。
///
/// - 知らせるのは、**「投稿として残す」のボタンが出る1本だけ**（`StoryPhotoLink.offersPost`）
/// - 鳴らすのは消える **3時間前**（`lead`）。もう3時間を切っている1本は知らせない（開いた瞬間に鳴らさない）
/// - **夜（端末の 23 時から 7 時）には鳴らさない。** 前の晩の 22 時へ早め、題の時間も本当の残りにする。その 22 時を過ぎていれば知らせない
/// - 予約は**いつも1件だけ**。前の知らせから `quietGap` の間に鳴る1本は知らせない（何本も上げた人に、何度も鳴らさない）
/// - 残した、消した、投稿の画面を開いて閉じた1本は予約が消える。ログアウトでも消す（`PushCenter`）
/// - 許可を新しく求めない。ロック画面に出るので、中身は撮影地だけ（ひとことは書かない）
enum StoryKeepReminder {

    struct Plan: Equatable {
        let storyId: String
        let fireAt: Date
        let title: String
        let body: String
    }

    /// 通知の識別子。**1つだけ**（入れ替えるたびに前の予約を消す）
    static let identifier = "journey-photo.story-keep-reminder"
    /// 通知の中身の印（押したときにお知らせ画面へ飛ばさない・ホームを開く）
    static let kind = "storyKeepReminder"
    /// 消える何秒前に鳴らすか（3時間）
    static let lead: TimeInterval = 3 * 60 * 60
    /// 夜の始まりと終わり（端末の時刻）。サーバーの `nightQueue.ts` と同じ
    static let nightStart = 23
    static let nightEnd = 7
    /// 夜に当たる回を鳴らす時刻（前の晩の 22 時）
    static let eveningHour = 22
    /// 前の知らせから、次を鳴らさない間（12時間）
    static let quietGap: TimeInterval = 12 * 60 * 60
    /// 今からこれより先に鳴る1本だけ予約する（開いている最中に鳴らさない）
    static let minimumDelay: TimeInterval = 60

    /// 予約する1本。無ければ nil（前の予約を消す）。
    ///
    /// - Parameters:
    ///   - stories: 読めた一覧（人の分も混ざってよい。自分の分だけを見る）
    ///   - viewerId: 自分。nil（ログインしていない）なら何も知らせない
    ///   - lastFireAt: 前に予約した知らせの時刻（`nextRecord` が覚えたもの）。**過ぎていれば鳴ったもの**として扱う
    ///   - timeZone: 端末の時刻帯（夜かどうかを決める）
    static func plan(stories: [Story], viewerId: String?, now: Date, lastFireAt: Date?,
                     timeZone: TimeZone = .current) -> Plan? {
        guard let viewerId, !viewerId.isEmpty else { return nil }
        let quietUntil = lastFireAt.flatMap { $0 <= now ? $0.addingTimeInterval(quietGap) : nil }
        var best: (story: Story, fireAt: Date, expires: Date)?
        for story in stories where story.userId == viewerId {
            guard StoryPhotoLink.offersPost(story, isMine: true, inHighlight: false, keptPhotoId: story.keptAs, now: now),
                  let iso = story.expiresAt, let expires = ServerDate.parse(iso) else { continue }
            let fireAt = daytime(expires.addingTimeInterval(-lead), timeZone: timeZone)
            guard fireAt.timeIntervalSince(now) >= minimumDelay else { continue }
            if let quietUntil, fireAt < quietUntil { continue }
            // 夜を避けた何本かは同じ 22 時になる。そのときは先に消える方
            if let current = best, (current.fireAt, current.expires) <= (fireAt, expires) { continue }
            best = (story, fireAt, expires)
        }
        guard let best else { return nil }
        return Plan(storyId: best.story.id, fireAt: best.fireAt,
                    title: title(place: best.story.location, hours: hoursLeft(from: best.fireAt, to: best.expires)),
                    body: body)
    }

    /// 夜（23 時から 7 時）に当たる時刻を、前の晩の 22 時へ早める。昼に当たる時刻はそのまま
    static func daytime(_ date: Date, timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let hour = calendar.component(.hour, from: date)
        guard hour >= nightStart || hour < nightEnd else { return date }
        // 0 時から 7 時は前の日の晩、23 時台はその日の晩
        let evening = hour < nightEnd ? calendar.date(byAdding: .day, value: -1, to: date) : date
        return evening.flatMap { calendar.date(bySettingHour: eveningHour, minute: 0, second: 0, of: $0) } ?? date
    }

    /// 鳴る時の残り時間。**切り捨て**（「あと8時間」と言って7時間半で消さない）
    static func hoursLeft(from fireAt: Date, to expires: Date) -> Int {
        max(1, Int(expires.timeIntervalSince(fireAt) / 3600))
    }

    /// 「京都のストーリーはあと3時間で消えます」。撮影地が無ければ「ストーリーはあと3時間で消えます」
    static func title(place rawPlace: String?, hours: Int) -> String {
        let place = LocationMatch.display(rawPlace ?? "")
        let left = hours == 1 ? "1 hour" : "\(hours) hours"
        return place.isEmpty ? L("ストーリーはあと\(hours)時間で消えます", "Your story disappears in \(left)")
                             : L("\(place)のストーリーはあと\(hours)時間で消えます", "Your story from \(place) disappears in \(left)")
    }

    static var body: String { L("投稿として残せます", "You can keep it as a post") }

    /// 覚えておく「前の知らせの時刻」。
    ///  - 新しく予約した → その時刻
    ///  - 予約しなかった回: 前の時刻がまだ来ていない（鳴る前に取り消した）なら忘れる。過ぎていれば鳴ったので覚えたまま
    static func nextRecord(previous: Date?, scheduled: Date?, now: Date) -> Date? {
        if let scheduled { return scheduled }
        guard let previous, previous <= now else { return nil }
        return previous
    }

    /// 押したとき: この知らせか（ホームを開く・`NotificationTap`）
    static func isReminder(_ userInfo: [AnyHashable: Any]) -> Bool {
        userInfo["kind"] as? String == kind
    }
}
