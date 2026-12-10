import Foundation

/// お知らせの時間ごとのまとまり（モック10）。
///
/// **並べ替えない。** サーバーが新しい順で返すので、その順のまま
/// 「今日」「昨日」「今週」「それ以前」に切る。並べ替えると、届いた順と
/// 画面の順が食い違う。
enum NotificationGroups {

    enum Bucket: String, Identifiable {
        case today, yesterday, thisWeek, earlier

        var id: String { rawValue }

        var label: String {
            switch self {
            case .today: return L("今日", "Today")
            case .yesterday: return L("昨日", "Yesterday")
            case .thisWeek: return L("今週", "This week")
            case .earlier: return L("それ以前", "Earlier")
            }
        }
    }

    struct Group: Identifiable, Equatable {
        let bucket: Bucket
        let rows: [AppNotification]
        var id: String { bucket.rawValue }

        static func == (lhs: Group, rhs: Group) -> Bool {
            lhs.bucket == rhs.bucket && lhs.rows.map(\.id) == rhs.rows.map(\.id)
        }
    }

    /// 時刻の読めないお知らせは **`earlier` に置く**。
    /// 捨てると届いたことが伝わらないし、「今日」に置くと嘘になる。
    static func bucket(of row: AppNotification, now: Date = Date(),
                       calendar: Calendar = .current) -> Bucket {
        guard let text = row.t, let date = parse(text) else { return .earlier }
        // **`now` から数える。** `isDateInToday` / `isDateInYesterday` は
        // 渡した `now` を見ずに**システムの時計**を見るので、混ぜると
        // 引数が嘘になる（テストは日付が変わるまで通り、翌日に落ちた）。
        // 端末の時計より少し先の時刻（サーバーの時計が進んでいる）も「今日」。暦の日数で
        // 数えると、日をまたいだ回に −1 日で「以前」の一番下へ行った
        if calendar.isDate(date, inSameDayAs: now) || date > now { return .today }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) { return .yesterday }
        // **7日で切る**（週の始まりに依らない。月曜に開いた人だけ
        // 「今週」が空、という揺れを作らない）。
        // 🔴 **暦の日数で数える**（`RelativeTime.ago` と同じ）。経過時間で数えると、
        // 6日23時間前のお知らせが「今週」の下に「7日前」で出ていた
        if let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                              to: calendar.startOfDay(for: now)).day, days < 7, days >= 0 {
            return .thisWeek
        }
        return .earlier
    }

    /// **空のまとまりは作らない**（見出しだけの段を出さない）
    static func grouped(_ rows: [AppNotification], now: Date = Date(),
                        calendar: Calendar = .current) -> [Group] {
        var byBucket: [Bucket: [AppNotification]] = [:]
        for row in rows {
            byBucket[bucket(of: row, now: now, calendar: calendar), default: []].append(row)
        }
        return [Bucket.today, .yesterday, .thisWeek, .earlier].compactMap { bucket in
            guard let rows = byBucket[bucket], !rows.isEmpty else { return nil }
            return Group(bucket: bucket, rows: rows)
        }
    }
}

extension NotificationGroups {
    /// 時刻を読む。中身は `ServerDate.parse`（アプリで1つ・2026-12-10 判断）。
    /// 2026-12-10 判断: `LightForecastText` だけがまだこの名前で呼ぶ（別の担当の枝 `claude/longtext-move` が触っている
    /// ファイルなので、ぶつからないよう残した）。その枝が入ったら呼び手を `ServerDate.parse` に替えて、ここを消す
    static func parse(_ text: String) -> Date? {
        ServerDate.parse(text)
    }
}
