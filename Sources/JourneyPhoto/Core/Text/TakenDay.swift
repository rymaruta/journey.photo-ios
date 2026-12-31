import Foundation

/// 撮影日の出し方。🔴 **生の値を画面に出さない。** サーバーは `YYYY-MM-DD` で持つ約束だが、古い行には時刻まで入っている。
/// **時刻は出さない**（アップロードした時刻が混ざっている可能性がある）。撮影時刻は `PhotoMetaLine.stamp` が EXIF からだけ足す。
///
/// 書き方はアプリで1つ: 「2026年9月19日」（英語は「September 19, 2026」）。写真の撮影日、コメント、お知らせ、DM は**今年なら年を省く**
/// （`label(year:month:day:now:calendar:locale:)`）。旅行プランのように年をまたいで見比べる所は、いつも年を付ける（`label(_:locale:)`）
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
        // 端末の暦が和暦や仏暦でも、年は西暦で書く（「7年12月20日」と出ていた）
        let p = calendar.gregorianKeepingZone.dateComponents([.year, .month, .day], from: date)
        return label(year: p.year ?? 0, month: p.month ?? 1, day: p.day ?? 1,
                     now: now, calendar: calendar, locale: locale)
    }

    private static func label(year y: Int, month m: Int, day d: Int, showsYear: Bool, locale: String) -> String {
        if locale == "ja" { return showsYear ? "\(y)年\(m)月\(d)日" : "\(m)月\(d)日" }
        return showsYear ? "\(monthName(m)) \(d), \(y)" : "\(monthName(m)) \(d)"
    }

    /// `YYYY-MM-DD` の頭だけを取り出して数にする。**月日の妥当さまで見る**——`2026-13-40` のような行を「13月40日」と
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
