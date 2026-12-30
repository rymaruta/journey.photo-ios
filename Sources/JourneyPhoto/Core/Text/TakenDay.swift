import Foundation

/// 撮影日の出し方。
///
/// 🔴 **生の値を画面に出さない。** 写真詳細は `date` をそのまま描いて
/// いたので、実機の絵に **`2026-09-19T17:46:27`** と出ていた（run 51）。
/// サーバーは `YYYY-MM-DD` で持つ約束だが、**古い行や別の経路から来た行は
/// 時刻まで入っている**——出す側で受け止める。
///
/// **時刻は出さない。** 撮影日として持っているのは日付までで、
/// 時刻は「アップロードした時刻」が混ざっている可能性がある
/// （`date` が空のときにサーバーが埋める経路は無いが、過去の行は分からない）。
/// 分からない精度を出さない。
///
/// 日付の書き方はアプリで1つ（2026-11-30 判断）: 「2026年9月19日」（英語は「September 19, 2026」）。
/// 写真の撮影日・コメント・お知らせと DM の受信箱・DM の会話の区切りは、**今年なら年を省く**
/// （「9月19日」「September 19」・`label(year:month:day:now:calendar:locale:)`）。
/// 旅行プランの日の見出しのように年をまたいで見比べる所は、いつも年を付ける（`label(_:locale:)`）。
/// 写真の撮影日の時刻は `PhotoMetaLine.stamp` が EXIF の撮影時刻からだけ足す。
enum TakenDay {

    /// 「2026年9月19日」。**読めない値は nil**（生のまま出すくらいなら出さない）
    static func label(_ raw: String?, locale: String = L("ja", "en")) -> String? {
        guard let head = ymd(raw) else { return nil }
        let (y, m, d) = head
        return label(year: y, month: m, day: d, showsYear: true, locale: locale)
    }

    /// 「9月19日」（今年）か「2025年9月19日」（それより前・先の年）。英語は「September 19」「September 19, 2025」。
    /// 年は `now` の暦の年と比べる
    static func label(year: Int, month: Int, day: Int, now: Date, calendar: Calendar = .current,
                      locale: String = L("ja", "en")) -> String {
        label(year: year, month: month, day: day,
              showsYear: calendar.gregorianKeepingZone.component(.year, from: now) != year, locale: locale)
    }

    /// 時刻のある日付（コメント・お知らせ・DM）を、端末の暦で同じ書き方にする。今年なら年を省く
    static func label(_ date: Date, now: Date, calendar: Calendar = .current,
                      locale: String = L("ja", "en")) -> String {
        // 端末の暦が和暦や仏暦でも、年は西暦で書く（「7年12月20日」と出ていた・2026-12-30）
        let p = calendar.gregorianKeepingZone.dateComponents([.year, .month, .day], from: date)
        return label(year: p.year ?? 0, month: p.month ?? 1, day: p.day ?? 1,
                     now: now, calendar: calendar, locale: locale)
    }

    private static func label(year y: Int, month m: Int, day d: Int, showsYear: Bool, locale: String) -> String {
        if locale == "ja" { return showsYear ? "\(y)年\(m)月\(d)日" : "\(m)月\(d)日" }
        return showsYear ? "\(monthName(m)) \(d), \(y)" : "\(monthName(m)) \(d)"
    }

    /// `YYYY-MM-DD` の頭だけを取り出して数にする。
    /// **月日の妥当さまで見る**——`2026-13-40` のような行を「13月40日」と
    /// 書かない（読めないものは出さない、に倒す）
    static func ymd(_ raw: String?) -> (Int, Int, Int)? {
        guard let raw else { return nil }
        let head = String(raw.prefix(10))
        let parts = head.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              y >= 1826, y <= 2200, m >= 1, m <= 12, d >= 1, d <= 31 else { return nil }
        return (y, m, d)
    }

    static func monthName(_ month: Int) -> String {
        let names = ["January", "February", "March", "April", "May", "June",
                     "July", "August", "September", "October", "November", "December"]
        return names[max(0, min(11, month - 1))]
    }
}
