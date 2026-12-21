import Foundation

/// **ストーリーが消える前の知らせ**（2026-12-21 owner 承認・最高の案 43b の「消える数時間前に1回だけ」）。
///
/// 「〇〇のストーリーはあと3時間で消えます」「投稿として残せます」。端末の中だけの知らせ
/// （`StoryKeepReminderScheduler`）で、サーバーには何も送らない。
///
/// ## 決まりごと
///
///  - 知らせるのは、**「投稿として残す」のボタンが出る1本だけ**（自分の写真のストーリーで、まだ残していない・
///    親しい友達だけ・写真の紹介ではない。`StoryPhotoLink.offersPost`）
///  - 鳴らすのは消える **3時間前**（`lead`）。もう3時間を切っている1本は知らせない（開いた瞬間に鳴らさない）
///  - 予約は**いつも1件だけ**。いちばん早く鳴る1本を選ぶ
///  - **続けて鳴らさない。** 前の知らせを鳴らした時刻（`lastFireAt`）から `quietGap`（12時間）の間に鳴る1本は
///    知らせない。1日に何本も上げた人に、何度も鳴らさない
///  - **取り消し:** 残した（`keptAs` が立つ）・消した（一覧から消える）・投稿の画面を開いて閉じた（そこで写真が
///    作られて `keptAs` が立つ）1本は候補から外れ、入れ替えで予約が消える。ログアウトでも消す（`PushCenter`）
///  - 許可を新しく求めない（`LocalReminderScheduler`）。ロック画面に出るので、中身は撮影地だけ（ひとことは書かない）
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
    static func plan(stories: [Story], viewerId: String?, now: Date, lastFireAt: Date?) -> Plan? {
        guard let viewerId, !viewerId.isEmpty else { return nil }
        let quietUntil = lastFireAt.flatMap { $0 <= now ? $0.addingTimeInterval(quietGap) : nil }
        var best: (story: Story, fireAt: Date)?
        for story in stories where story.userId == viewerId {
            guard StoryPhotoLink.offersPost(story, isMine: true, inHighlight: false, keptPhotoId: story.keptAs, now: now),
                  let iso = story.expiresAt, let expires = ServerDate.parse(iso) else { continue }
            let fireAt = expires.addingTimeInterval(-lead)
            guard fireAt.timeIntervalSince(now) >= minimumDelay else { continue }
            if let quietUntil, fireAt < quietUntil { continue }
            if best == nil || fireAt < best!.fireAt { best = (story, fireAt) }
        }
        guard let best else { return nil }
        return Plan(storyId: best.story.id, fireAt: best.fireAt,
                    title: title(place: best.story.location), body: body)
    }

    /// 「京都のストーリーはあと3時間で消えます」。撮影地が無ければ「ストーリーはあと3時間で消えます」
    static func title(place rawPlace: String?) -> String {
        let place = LocationMatch.display(rawPlace ?? "")
        return place.isEmpty ? L("ストーリーはあと3時間で消えます", "Your story disappears in 3 hours")
                             : L("\(place)のストーリーはあと3時間で消えます", "Your story from \(place) disappears in 3 hours")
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
