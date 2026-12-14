import Foundation

/// **いつ行くといいか**（2026-12-14・デザインの板 頁23「1000点の姿」案1 写真から旅へ。owner「作り始める」）。
///
/// 観光スポットに結ばれたみんなの写真を、撮った月ごとに数える。写真の詳細の「次の旅へ」の段に
/// 12か月の棒を出し、いちばん多い月と、その月によく撮られている時間帯を1行で言う。
/// 「旅行プランに入れる」では、いちばん多い月の週末を選んだ形で新しい旅行プランを作り始められる。
///
/// **写真の数だけで言う。** 「雪で登れない」のような、写真から分からないことは書かない（作り話をしない）。
/// 通信もしない。写真は画面が既存の口で読んだ公開の写真を渡す（`PhotoTrip.Loaded.photos`）。
/// AI は使わない（費用 0 円）。
enum VisitMonths {

    /// 棒を出す最小の枚数（撮った日の分かる写真）。少ないと月の多い少ないに意味が無い。
    /// 2026-12-14 判断: 3 枚。棒の上に「みんなの写真 N枚から」と出すので、少ない数も隠さず伝わる
    static let minimumPhotos = 3

    /// 時間帯を言う最小の枚数（その月の、撮った時刻の分かる写真のうち、いちばん多い時間帯の枚数）
    static let minimumHourPhotos = 2

    struct Summary: Equatable, Sendable {
        /// 1月〜12月の枚数（添字 0 が 1月）
        let counts: [Int]
        /// 月ごとの、撮った時刻（0〜23 時）の枚数。時刻の分からない写真は入らない
        let hours: [[Int]]
        /// いちばん多い月（1〜12）
        let best: Int

        /// 撮った日の分かる写真の数
        var total: Int { counts.reduce(0, +) }

        func count(_ month: Int) -> Int { counts[Self.index(month)] }

        /// その月によく撮られている時間帯（0〜23 時）。枚数が足りない・決めきれない（同じ数で並ぶ）なら nil
        func peakHour(_ month: Int) -> Int? {
            let row = hours[Self.index(month)]
            guard let top = row.max(), top >= VisitMonths.minimumHourPhotos,
                  row.filter({ $0 == top }).count == 1 else { return nil }
            return row.firstIndex(of: top)
        }

        /// いちばん多い月の半分に届かない月（旅行プランの時期が外れていると伝える）
        func isQuiet(_ month: Int) -> Bool {
            count(month) * 2 < count(best)
        }

        /// 棒の高さの割合（0〜1）。いちばん多い月が 1
        func ratio(_ month: Int) -> Double {
            let top = counts.max() ?? 0
            return top > 0 ? Double(count(month)) / Double(top) : 0
        }

        private static func index(_ month: Int) -> Int { max(0, min(11, month - 1)) }
    }

    /// 写真から月ごとの数を作る。同じ写真は1回だけ数える。撮った日の分かる写真が `minimumPhotos` に
    /// 届かなければ nil（段に棒を出さない）。
    ///
    /// いちばん多い月が並んだら、`today` の月から数えて先に来る月にする（次に行ける方を勧める）
    static func summary(of photos: [Photo], today: (year: Int, month: Int, day: Int)) -> Summary? {
        var counts = Array(repeating: 0, count: 12)
        var hours = Array(repeating: Array(repeating: 0, count: 24), count: 12)
        var seen = Set<String>()
        for photo in photos where seen.insert(photo.id).inserted {
            guard let month = month(of: photo) else { continue }
            counts[month - 1] += 1
            if let hour = hour(of: photo) { hours[month - 1][hour] += 1 }
        }
        let total = counts.reduce(0, +)
        guard total >= minimumPhotos, let top = counts.max() else { return nil }
        let best = (0..<12)
            .map { (today.month - 1 + $0) % 12 }
            .first { counts[$0] == top }
            .map { $0 + 1 } ?? 1
        return Summary(counts: counts, hours: hours, best: best)
    }

    /// 撮った月（1〜12）。撮影日（`date`）か EXIF の撮影日時から。分からなければ nil
    static func month(of photo: Photo) -> Int? {
        guard let day = GallerySort.takenDay(photo) else { return nil }
        return day / 100 % 100
    }

    /// 撮った時刻（0〜23 時）。EXIF の撮影日時（「2025:08:03 05:12:00」）から。カメラの時計なので、
    /// 撮った土地の時刻。分からなければ nil
    static func hour(of photo: Photo) -> Int? {
        guard let raw = photo.exif?.dateTimeOriginal, raw.count >= 13 else { return nil }
        let chars = Array(raw)
        guard chars[10] == " " || chars[10] == "T", let h = Int(String(chars[11...12])), (0...23).contains(h) else {
            return nil
        }
        return h
    }

    // MARK: - 画面の言葉

    /// 見出しの右の添え書き（「みんなの写真 86枚から」）
    static func basis(_ summary: Summary) -> String {
        L("みんなの写真 \(summary.total)枚から", "From \(englishPhotos(summary.total))")
    }

    /// 選んだ月の1行（「8月 21枚。いちばん多い月です。朝5時台によく撮られています」）
    static func line(_ summary: Summary, month: Int) -> String {
        let count = summary.count(month)
        guard count > 0 else {
            return L("\(month)月の写真はまだありません", "No photos from \(monthName(month)) yet")
        }
        var ja = "\(month)月 \(count)枚"
        var en = "\(monthName(month)): \(englishPhotos(count))"
        if month == summary.best {
            ja += "。いちばん多い月です"
            en += ". The busiest month"
        }
        if let hour = summary.peakHour(month) {
            ja += "。\(hourLabel(hour, ja: true))によく撮られています"
            en += ". Often taken \(hourLabel(hour, ja: false))"
        }
        return L(ja, en)
    }

    /// 読み上げの月ごとの名前（「8月 みんなの写真 21枚」）
    static func spokenMonth(_ summary: Summary, month: Int) -> String {
        let count = summary.count(month)
        return L("\(month)月 みんなの写真 \(count)枚", "\(monthName(month)): \(englishPhotos(count))")
    }

    /// 時間帯の呼び名（「朝5時台」「夕方5時台」）。英語は「around 5 a.m.」
    static func hourLabel(_ hour: Int, ja: Bool) -> String {
        if !ja {
            let h12 = hour % 12 == 0 ? 12 : hour % 12
            return "around \(h12) \(hour < 12 ? "a.m." : "p.m.")"
        }
        switch hour {
        case 0..<4: return "夜中の\(hour)時台"
        case 4..<10: return "朝\(hour)時台"
        case 10..<12: return "午前\(hour)時台"
        case 12: return "昼12時台"
        case 13..<16: return "午後\(hour - 12)時台"
        case 16..<19: return "夕方\(hour - 12)時台"
        default: return "夜\(hour - 12)時台"
        }
    }

    private static func monthName(_ month: Int) -> String { TakenDay.monthName(month) }

    private static func englishPhotos(_ count: Int) -> String { count == 1 ? "1 photo" : "\(count) photos" }

    // MARK: - 旅行プランに入れる

    /// 旅行プランのシートに渡す、いちばん良いころ
    struct Pick: Equatable, Sendable {
        /// いちばん多い月（1〜12）
        let month: Int
        /// 月ごとの数（旅行プランの時期が外れているかを見る）
        let summary: Summary
    }

    /// 新しい旅行プランの出発日（「2027-08-07」）。`month` の土曜のうち、明日以降で最初の日。
    /// 今月が `month` で土曜が残っていなければ、次の年のその月
    static func suggestedStart(month: Int, today: (year: Int, month: Int, day: Int)) -> String? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let todayDate = calendar.date(from: DateComponents(year: today.year, month: today.month, day: today.day))
        else { return nil }
        let firstYear = month >= today.month ? today.year : today.year + 1
        for year in [firstYear, firstYear + 1] {
            for day in 1...31 {
                guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
                      calendar.component(.month, from: date) == month else { break }
                guard date > todayDate, calendar.component(.weekday, from: date) == 7 else { continue }
                return String(format: "%04d-%02d-%02d", year, month, day)
            }
        }
        return nil
    }

    /// 新しい旅行プランの行の添え書き（「8月の週末から作る。写真がいちばん多いころです」）
    static func newPlanNote(month: Int) -> String {
        L("\(month)月の週末から作る。写真がいちばん多いころです",
          "Start on a weekend in \(monthName(month)), when the most photos were taken")
    }

    /// シートの頭の1行（「白山は8月の写真がいちばん多いです」）
    static func sheetLine(place: String, month: Int) -> String {
        L("\(place)は\(month)月の写真がいちばん多いです", "Most photos of \(place) were taken in \(monthName(month))")
    }

    /// 旅行プランの時期が外れているときの添え書き
    static func quietNote(best: Int) -> String {
        L("このころの写真は少なめです。いちばん多いのは\(best)月", "Fewer photos around then. Most are from \(monthName(best))")
    }

    /// 作る流れの日付の段の頭の1行
    static func createNotice(month: Int) -> String {
        L("写真がいちばん多い\(month)月の週末を選んであります。日付は変えられます",
          "We picked a weekend in \(monthName(month)), when the most photos were taken. You can change the dates.")
    }

    /// 旅行プランの出発日（「2026-09-12」）が外れているか。日付の無いプランは外れていない
    static func isQuiet(planStart: String?, pick: Pick) -> Bool {
        guard let (_, month, _) = TakenDay.ymd(planStart) else { return false }
        return pick.summary.isQuiet(month)
    }
}
