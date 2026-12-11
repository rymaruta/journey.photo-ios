import Foundation

/// 写真のマスの読み上げ（案8・2026-12-11）。
///
/// 板「P120LargeText」: 「伏見稲荷大社の写真。mika_trip さん。12月7日。」の順に、
/// **何の写真か（題、無ければ撮影地）→ 撮った人 → 撮った日**を読む。
/// 前は題か撮影地だけで、人のページの格子は名前が空だった（札 #800）。
///
/// - 撮った人は、自分の写真だけが並ぶ所（マイページ）では読まない（`showsAuthor: false`）。
/// - 日付は `TakenDay` の書き方（今年なら年を省く）。読めない日付は読まない。
enum PhotoSpoken {

    static func label(_ photo: Photo, showsAuthor: Bool = true,
                      now: Date = Date(), calendar: Calendar = .current) -> String {
        var parts = [photo.accessibilityText]
        if showsAuthor, let author = author(photo) { parts.append(author) }
        if let day = day(photo, now: now, calendar: calendar) { parts.append(day) }
        return join(parts)
    }

    /// 「mika_trip さん」。名前が無ければ読まない（「ユーザー さん」と読まない）
    static func author(_ photo: Photo) -> String? {
        let name = (photo.displayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return L("\(name) さん", "By \(name)")
    }

    /// 撮った日。`date`（撮影日）が読めなければ読まない（投稿日で代えない）
    static func day(_ photo: Photo, now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let (y, m, d) = TakenDay.ymd(photo.date) else { return nil }
        return TakenDay.label(year: y, month: m, day: d, now: now, calendar: calendar)
    }

    /// 日本語は「。」で区切って「。」で終える。英語は「. 」
    static func join(_ parts: [String]) -> String {
        let cleaned = parts.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "。. ")) }
            .filter { !$0.isEmpty }
        return L(cleaned.map { $0 + "。" }.joined(), cleaned.joined(separator: ". ") + ".")
    }
}
