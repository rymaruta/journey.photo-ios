import Foundation

/// 「何分前」の書き方はアプリで1つ（2026-11-30 判断）。2026-12-10 判断: お知らせ（`NotificationText`）と
/// ストーリー（`StoryPlayback`・`StoryInsightsView`）に分かれていた関数を、ここ1か所に集めた。
/// 数え方は2つあり、違いは残す（画面の文は変えない）:
///
/// - `ago`: **暦の日**で数える。お知らせ、DM の受信箱とリクエスト（`DMText.listTime`）、写真のコメント、
///   ホームの大きい札。見出し（`NotificationGroups` の今日／昨日／今週＝7日未満）と食い違わないように
/// - `elapsedAgo`: **経った時間**で数える。ストーリーは24時間で消えるので、暦の日をまたいでも「20時間前」
enum RelativeTime {

    /// 今日は「12分前」「3時間前」、昨日は「昨日」、6日前までは「3日前」、それより前は「9月12日」（今年）か
    /// 「2025年9月12日」（`TakenDay.label`）。
    ///
    /// Web のコメント（`lib/utils/relativeTime.ts`）も同じ決まり。
    /// 前はコメントだけ「24時間で昨日」「2026.09.12」、お知らせと DM は「10/9」と、画面ごとに割れていた。
    /// 端末の時計より先の時刻（サーバーの時計が少し進んでいる）は「たった今」——見出しはその行を
    /// 「今日」に入れるので、何も出さないと時刻の無い行になっていた（2026-11-12 判断）。
    /// 読めない時刻は何も出さない。
    static func ago(_ iso: String?, now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let iso, let date = ServerDate.parse(iso) else { return nil }
        return ago(date, now: now, calendar: calendar)
    }

    /// 読み終えた時刻から書く（`ago(_ iso:)` と同じ決まり。文字に書き戻して読み直さない）
    static func ago(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if date > now { return L("たった今", "just now") }
        if calendar.isDate(date, inSameDayAs: now) {
            return elapsed(now.timeIntervalSince(date))
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        if days <= 1 { return L("昨日", "yesterday") }
        if days <= 6 { return L("\(days)日前", "\(days)d ago") }
        return TakenDay.label(date, now: now, calendar: calendar)
    }

    /// ストーリーの「2時間前」。**サーバーの時刻が読めなければ何も出さない**
    /// （「0分前」と書くより、書かない方が正しい）。未来も出さない
    static func elapsedAgo(_ iso: String?, now: Date = Date()) -> String? {
        guard let iso, let date = ServerDate.parse(iso) else { return nil }
        let seconds = now.timeIntervalSince(date)
        guard seconds >= 0 else { return nil }
        return elapsed(seconds)
    }

    /// 経った時間の書き方（「たった今」「12分前」「3時間前」「2日前」）。`ago` の今日の分と `elapsedAgo` が使う
    static func elapsed(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(0, seconds) / 60)
        if minutes < 1 { return L("たった今", "just now") }
        if minutes < 60 { return L("\(minutes)分前", "\(minutes)m ago") }
        let hours = minutes / 60
        if hours < 24 { return L("\(hours)時間前", "\(hours)h ago") }
        return L("\(hours / 24)日前", "\(hours / 24)d ago")
    }
}
