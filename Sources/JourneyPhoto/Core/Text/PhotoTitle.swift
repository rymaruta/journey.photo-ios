import Foundation

/// 題が無い写真の扱い。
///
/// owner:「中には、タイトルとか入れずに気軽に投稿する人もいるみたい。
/// タイトルに無題と入ってしまう。一覧を見たときに無題ではなくて、
/// タイトルなくてもいいよ」
///
/// **「無題」は表示の落とし先ではなく、サーバーが実際に保存していた文字列**
/// だった（`api-user/src/upload.ts` が `sanitizeTitle(title) ?? { ja: "無題" }`）。
/// 保存はやめたが、**既に上がっている写真には残る**ので出す側でも落とす。
/// Web 側の `lib/utils/photoTitle.ts` と同じ判断・同じ語。
///
/// **丸ごとその言葉のときだけ落とす。** 「無題の風景」は人が書いた題なので残す。
enum PhotoTitle {

    private static let serverPlaceholders: Set<String> = ["無題", "Untitled"]

    /// 題として出してよい文字列。無ければ空（呼ぶ側が「出さない」を決める）。
    static func display(_ title: String?) -> String {
        let trimmed = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return serverPlaceholders.contains(trimmed) ? "" : trimmed
    }

    /// 題の無い写真の、題の代わり（2026-12-28 owner「いちばん面倒なのは場所や題名や文」）。撮影地と、撮った日と時間帯
    /// （「御釜」「12月27日の朝」）。**見せ方だけ。** サーバーの題は空のまま（本人が書いていない題を書き込まない）。
    /// 題がある写真と、撮影地の無い写真は nil（日付だけを題のように大きく出さない）
    struct StandIn: Equatable {
        let place: String
        /// 撮った日が分からなければ nil。時刻が分からなければ日だけ
        let when: String?
    }

    static func standIn(_ photo: Photo, now: Date = Date(), calendar: Calendar = .current) -> StandIn? {
        let place = LocationMatch.display(photo.location)
        guard photo.displayTitle.isEmpty, !place.isEmpty else { return nil }
        let day = TakenDay.ymd(photo.date).map { TakenDay.label(year: $0.0, month: $0.1, day: $0.2, now: now, calendar: calendar) }
        let part = ShootingTime.dayPart(of: photo).map { part -> String in
            // 「12月28日の日中」とは言わない
            part == .day ? L("昼", "daytime") : part.phrase
        }
        guard let day else { return StandIn(place: place, when: nil) }
        return StandIn(place: place, when: part.map { L("\(day)の\($0)", "\(day), \($0)") } ?? day)
    }
}
