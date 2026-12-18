import Foundation

/// 管理トップの「投稿の推移」。直近14日の、日ごとの公開の投稿数。
///
/// 2026-12-18 判断（案 `iOS 管理画面案` の「投稿の推移」）: 新しい口は足さず、読み込み済みの `GET /admin/photos` の一覧から
/// **端末の中で数える**（通信は増えない）。数えるのは**公開の写真だけ**——下書きと、公開範囲を絞った写真
/// （フォロワーだけ・親しい友達だけ）は数えない（`AdminPhotoRow.isPublic`）。日の区切りは端末の暦
/// （管理トップの「今日の投稿」と同じ）。人の名前は使わない（投稿の日時だけ）
struct AdminPostTrend: Equatable {

    /// 1日。`start` はその日の初め
    struct Day: Equatable, Identifiable {
        let start: Date
        let count: Int
        var id: Date { start }
    }

    /// 日数（今日を含む）
    static let dayCount = 14

    /// 古い日から新しい日の順（最後が今日）
    let days: [Day]
    /// 形が読めず数に入っていない写真の数（実際より少ないことを画面で言う）
    let dropped: Int

    init(book: AdminPhotoBook, context: AdminFilterContext) {
        let calendar = context.calendar
        let today = calendar.startOfDay(for: context.now)
        var starts: [Date] = []
        for offset in stride(from: Self.dayCount - 1, through: 0, by: -1) {
            if let start = calendar.date(byAdding: .day, value: -offset, to: today) { starts.append(start) }
        }
        var counts: [Date: Int] = [:]
        for row in book.rows where row.isPublic && !context.deleting.contains(row.id) {
            guard let date = row.createdDate else { continue }
            counts[calendar.startOfDay(for: date), default: 0] += 1
        }
        self.days = starts.map { Day(start: $0, count: counts[$0] ?? 0) }
        self.dropped = book.dropped
    }

    /// 14日の合計
    var total: Int { days.reduce(0) { $0 + $1.count } }

    /// いちばん多い日の数（棒の高さの基準。0 のときは 1 として割る）
    var peak: Int { max(days.map(\.count).max() ?? 0, 1) }

    /// 今日
    var today: Day? { days.last }
}

/// 「投稿の推移」の文（試験で名前を確かめるため、ここに置く）
enum AdminTrendText {
    static var title: String { L("投稿の推移", "Posts over time") }
    static var subtitle: String { L("直近14日の公開の写真", "Public photos, last 14 days") }
    static func total(_ count: Int) -> String { L("\(count.formatted())枚", Plural.count(count, "photo")) }
    static var open: String { L("この日の写真を見る", "See this day's photos") }
    static var noPosts: String { L("この日の公開の投稿はありません", "No public posts this day") }
    static var unreadable: String { L("読み込めなかったので、数を出せません", "Couldn't load, so there are no numbers") }
    static func dropped(_ count: Int) -> String {
        L("形が読めなかった写真が\(count)枚あるため、実際より少ないことがあります",
          "\(Plural.count(count, "photo")) couldn't be read, so these may be lower than the real numbers")
    }

    /// 月と日（「12月17日」）。端末の暦と時間帯で書く
    static func dayText(_ day: Date, calendar: Calendar) -> String {
        var style = Date.FormatStyle().month().day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return day.formatted(style)
    }

    /// 日の呼び名。今日は「今日」を添える
    static func dayTitle(_ day: Date, today: Date, calendar: Calendar) -> String {
        let text = dayText(day, calendar: calendar)
        return calendar.isDate(day, inSameDayAs: today) ? L("今日（\(text)）", "Today (\(text))") : text
    }

    /// 棒の下の日付（日だけ）
    static func dayNumber(_ day: Date, calendar: Calendar) -> String {
        String(calendar.component(.day, from: day))
    }

    /// 棒の読み上げ
    static func barLabel(_ day: AdminPostTrend.Day, today: Date, calendar: Calendar) -> String {
        "\(dayTitle(day.start, today: today, calendar: calendar))、\(total(day.count))"
    }

    /// 押した日の一覧の札（「12月17日の投稿」）
    static func chip(_ day: Date, calendar: Calendar) -> String {
        let text = dayText(day, calendar: calendar)
        return L("\(text)の投稿", "Posted \(text)")
    }
}
