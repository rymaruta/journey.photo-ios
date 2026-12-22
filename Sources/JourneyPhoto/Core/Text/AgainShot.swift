import Foundation

/// **「あの日と同じ場所で、もう一度撮る」**（2026-12-22・模型 Trv5New）の、画面を持たない決まり。
///
/// 構図を重ねて撮るカメラを開いたとき、いま居る所の近くで前に撮った**自分の端末の写真**を選ぶ。
/// 使うのは端末に覚えてある要約（`DeviceTripShelfStore.preloadedShots`・撮影日時と位置と識別子だけ。
/// スクリーンショットは要約を作るときに外してある）で、写真ライブラリを読み直さない。何も送らない。
///
/// ## 近さと「ここ」（2026-12-22 判断）
///
/// - 写真の位置は小数第4位（約11m）に丸めて覚えてある（`DeviceTrips.coordinateScale`）
/// - 現在地は km 級の精度で頼んでいる（`CurrentLocation`）。返ってくる値には「どれだけ外れうるか」
///   （`horizontalAccuracy`）が付くので、それを使う。細かい位置は新しく求めない
/// - 探す広さは 150m か、外れうる幅の広い方。外れうる幅が `maxAccuracy` を超える回
///   （「おおよその位置」だけ許した人など）は、近いと言えないので何も出さない
/// - **「ここ」と言うのは、外れを足しても 150m 以内のときだけ。** それ以外は「この近くで」
///
/// ## 家の近くでは出さない
///
/// 同じ所に写真のある日が `habitDays` 日以上あれば、家や職場のようにいつも居る所とみなす。
/// 数える広さは 500m（家の向かいの道で出たり消えたりしない）
enum AgainShot {

    /// これより新しい写真は「前に撮った」に数えない（日）
    static let minAgeDays = 30
    /// 横に払って選べる枚数（1日につき1枚）
    static let limit = 5
    /// 「ここ」と言える広さ（m）
    static let hereMeters = 150.0
    /// 現在地の外れうる幅の上限（m）。これより粗ければ出さない
    static let maxAccuracy = 1_500.0
    /// 外れうる幅が分からないときに見込む値（頼んでいる精度の km 級）
    static let assumedAccuracy = 1_000.0
    /// 写真のある日がこれだけあれば、いつも居る所
    static let habitDays = 20
    /// いつも居る所かを数える広さ（m）
    static let habitMeters = 500.0
    /// 近さを比べる段の幅の下限（m）。これより細かい差は同じ近さとみなし、古い方を先にする
    static let nearStep = 50.0
    /// 札を払ったとみなす横の長さ（pt・札は小さいので映像の払いより短い）
    static let swipeThreshold = 24.0

    /// 日と年を数える暦。端末の暦が和暦などでも西暦で数える（時間帯は端末のもの）
    static var gregorian: Calendar { Calendar(identifier: .gregorian) }

    /// 重ねられる前の写真の1枚。文は選んだ時点で作る（札を描くたびに暦を計算しない）
    struct Candidate: Identifiable, Equatable, Sendable {
        /// `PHAsset.localIdentifier`
        let id: String
        let date: Date
        /// 「2年前のここ」「去年の冬、この近くで」
        let title: String
        /// 「2024年11月3日」
        let day: String
        /// 「2024年11月」（見くらべる画面の札）
        let month: String
    }

    // MARK: - 選ぶ

    /// 札に出す写真（最大 `limit` 枚・1日1枚）。近い段から、同じ段なら古い順。出さないときは空
    static func candidates(_ shots: [LibraryShot], at here: Photo.Coords, accuracy: Double?, now: Date,
                           calendar: Calendar = AgainShot.gregorian) -> [Candidate] {
        let accuracy = accuracy ?? assumedAccuracy
        guard valid(here), accuracy.isFinite, accuracy >= 0, accuracy <= maxAccuracy,
              let newest = calendar.date(byAdding: .day, value: -minAgeDays, to: now) else { return [] }
        let reach = max(hereMeters, accuracy)
        let habit = max(habitMeters, reach)
        var days = Set<Date>()
        var nearestOfDay: [Date: (shot: LibraryShot, meters: Double)] = [:]
        for shot in shots {
            // 緯度だけで大半を落とす（1度は約111km）。数万枚の三角関数を回さない
            guard let coords = shot.coords, abs(coords.lat - here.lat) * 110_000 <= habit, valid(coords) else { continue }
            let meters = TravelDistance.kilometers(from: here, to: coords) * 1000
            guard meters <= habit else { continue }
            let day = calendar.startOfDay(for: shot.date)
            days.insert(day)
            guard meters <= reach, shot.date <= newest else { continue }
            if let best = nearestOfDay[day], (best.meters, best.shot.date) <= (meters, shot.date) { continue }
            nearestOfDay[day] = (shot, meters)
        }
        guard days.count < habitDays else { return [] }
        let step = max(nearStep, accuracy)
        return nearestOfDay.values
            .sorted { a, b in
                let (stepA, stepB) = (Int(a.meters / step), Int(b.meters / step))
                return stepA != stepB ? stepA < stepB : (a.shot.date, a.shot.id) < (b.shot.date, b.shot.id)
            }
            .prefix(limit)
            .map { found in
                let isHere = found.meters + accuracy <= hereMeters
                let ago = when(found.shot.date, now: now, latitude: found.shot.lat ?? here.lat, calendar: calendar)
                return Candidate(id: found.shot.id, date: found.shot.date, title: title(ago: ago, isHere: isHere),
                                 day: dayText(found.shot.date, calendar: calendar),
                                 month: monthText(found.shot.date, calendar: calendar))
            }
    }

    /// 位置として使える値か（0, 0 は「位置なし」を 0 で埋めた写真）
    private static func valid(_ c: Photo.Coords) -> Bool {
        c.lat.isFinite && c.lng.isFinite && abs(c.lat) <= 90 && abs(c.lng) <= 180 && !(c.lat == 0 && c.lng == 0)
    }

    // MARK: - 文

    static func title(ago: String, isHere: Bool) -> String {
        isHere ? L("\(ago)のここ", "Here \(ago)") : L("\(ago)、この近くで", "Near here \(ago)")
    }

    /// どれくらい前か。「3か月前」「去年の冬」「2年前」
    ///
    /// - 半年たっていないか、今年のうちなら「nか月前」（12月に撮った写真を1月に「去年の冬」と言わない）
    /// - 去年なら季節で言う。日本の季節が合わない緯度（南半球と熱帯）では月で言う（「去年の7月」）
    /// - それより前は「n年前」。あと1か月以内で満ちる年は数える（1年11か月前は「2年前」）
    static func when(_ date: Date, now: Date, latitude: Double, calendar: Calendar = AgainShot.gregorian) -> String {
        let months = max(1, calendar.dateComponents([.month], from: date, to: now).month ?? 1)
        let then = calendar.dateComponents([.year, .month], from: date)
        let year = then.year ?? 0
        let yearsApart = calendar.component(.year, from: now) - year
        if months < 6 || yearsApart <= 0 {
            return L("\(months)か月前", "\(Plural.count(months, "month")) ago")
        }
        if yearsApart == 1 {
            let month = then.month ?? 1
            guard latitude > 23.5 else {
                return L("去年の\(month)月", "in \(TakenDay.monthName(month)) \(year)")
            }
            let name = season(month)
            return L("去年の\(name.ja)", "in \(name.en) \(year)")
        }
        let days = calendar.dateComponents([.day], from: date, to: now).day ?? 0
        return YearAgoTrips.ringName(max(1, (days + 30) / 365))
    }

    private static func season(_ month: Int) -> (ja: String, en: String) {
        switch month {
        case 3...5: return ("春", "spring")
        case 6...8: return ("夏", "summer")
        case 9...11: return ("秋", "autumn")
        default: return ("冬", "winter")
        }
    }

    /// 「2024年11月3日」（いつも年を付ける）
    static func dayText(_ date: Date, calendar: Calendar = AgainShot.gregorian) -> String {
        TakenDay.label(TripPlanText.ymd(pickedIn: calendar.timeZone, date)) ?? ""
    }

    /// 「2024年11月」
    static func monthText(_ date: Date, calendar: Calendar = AgainShot.gregorian) -> String {
        let c = calendar.dateComponents([.year, .month], from: date)
        let (year, month) = (c.year ?? 0, c.month ?? 1)
        return L("\(year)年\(month)月", "\(TakenDay.monthName(month)) \(year)")
    }

    // MARK: - 読み上げ

    /// 札の読み上げの名前（「2年前のここ、2024年11月3日の写真」）
    static func spoken(_ candidate: Candidate) -> String {
        L("\(candidate.title)、\(candidate.day)の写真", "\(candidate.title), photo from \(candidate.day)")
    }

    /// 札の読み上げの値（「重ねています、1枚目、全3枚」）
    static func spokenValue(shown: Bool, index: Int, count: Int) -> String {
        let state = shown ? L("重ねています", "Shown") : L("重ねていません", "Not shown")
        guard count > 1 else { return state }
        return L("\(state)、\(index + 1)枚目、全\(count)枚", "\(state), \(index + 1) of \(count)")
    }
}
