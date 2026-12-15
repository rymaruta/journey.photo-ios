import Foundation

/// 「AI に頼む」の答えの下に出す**答えのもと**（2026-12-15・デザインの板 頁24 案3「根拠つきで答える AI」。
/// ひゃん「シンプルにAIに頼むの機能ブラッシュアップして欲しい」）。
///
/// 「いつ行けばいい？」「何時がいい？」と1つの観光スポットについて聞かれたとき、アプリが持っている数字を
/// 出どころと一緒に見せる。AI の文だけだと、どこまで本当か利用者に分からないため。
///
/// - **時期**: その観光スポットに結ばれたみんなの写真を、撮った月ごとに数えたもの（`VisitMonths`・写真の詳細と同じ数）。
///   写真が足りなければ、観光スポットの情報にある季節（「おすすめの季節 秋、冬」）
/// - **光**: その日の日の出と日の入り。この iPhone の中で計算する（`SunTimes`・その土地の時刻）
///
/// **通信も AI も使わない**（費用 0 円）。写真は画面が既存の口で読んだ公開の写真だけ（`AskLibrary.photos`）。
/// 写真から分からないこと（雪が積もるか、混むか）は書かない。
struct AskFact: Codable, Equatable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        /// みんなの写真の撮った月の数
        case season
        /// 観光スポットの情報の季節（写真が足りないとき）
        case seasonGuide
        /// 日の出と日の入り
        case light
    }

    let kind: Kind
    /// 「時期」「光」
    let label: String
    /// 「1月 12枚。いちばん多い月です。朝7時台によく撮られています」
    let text: String
    /// 「みんなの写真 30枚から」「この iPhone で計算」
    let source: String
}

/// 1つの観光スポットの答えのもと（`AskAnswer.facts`）
struct AskFactSheet: Codable, Equatable, Sendable {
    let spotId: String
    /// 札に出ていない所のときに、箱の上に名前を出す
    let spotName: String
    let rows: [AskFact]
}

enum AskFacts {

    /// 聞いていること（時期か、時刻か）。「いつ」は両方
    struct Asks: Equatable {
        var season = false
        var light = false
        var any: Bool { season || light }
    }

    private static let seasonWords = ["いつ", "何月", "なんがつ", "時期", "見頃", "季節", "シーズン", "when", "season", "best time"]
    private static let lightWords = ["いつ", "何時", "なんじ", "時間帯", "朝日", "夕日", "日の出", "日の入", "朝焼け", "夕焼け",
                                     "夕暮れ", "sunrise", "sunset", "what time", "golden hour", "when"]

    static func asks(_ question: String) -> Asks {
        let q = question.lowercased()
        return Asks(season: seasonWords.contains { q.contains($0) }, light: lightWords.contains { q.contains($0) })
    }

    /// 答えのもとを出す観光スポット。**質問に名前が書かれた所**を先に（いちばん長く当たる名前）、
    /// 無ければ答えに出す所が1つだけのときのその所。2つ以上なら出さない（どの所の数字か紛れる）
    static func spot(for question: String, picks: [OfficialSpot], spots: [OfficialSpot]) -> OfficialSpot? {
        if let named = named(in: question, spots: spots) { return named }
        return picks.count == 1 ? picks[0] : nil
    }

    /// 質問に書かれた観光スポット。2文字に満たない名前は当てない（「滝」のような名前で誤って当たる）
    static func named(in question: String, spots: [OfficialSpot]) -> OfficialSpot? {
        var best: (spot: OfficialSpot, length: Int)?
        for spot in spots where spot.name.count >= 2 && question.contains(spot.name) {
            if spot.name.count > (best?.length ?? 0) { best = (spot, spot.name.count) }
        }
        return best?.spot
    }

    /// 答えのもとの行。時期か時刻を聞いていないとき、出せる数字が無いときは空
    static func make(question: String, spot: OfficialSpot, photos: [Photo], month asked: Int?,
                     now: Date = Date(), deviceZone: TimeZone = .current) -> [AskFact] {
        let wanted = asks(question)
        guard wanted.any else { return [] }
        let zone = SunTimes.timeZone(named: spot.timeZone, country: spot.region?.country) ?? deviceZone
        guard let todayText = SpotLight.ymd(offset: 0, from: now, in: zone),
              let today = TakenDay.ymd(todayText) else { return [] }
        let linked = photos.filter { $0.spotId == spot.spotId }
        let summary = VisitMonths.summary(of: linked, today: (today.0, today.1, today.2))
        let month = asked.flatMap { (1...12).contains($0) ? $0 : nil }

        var out: [AskFact] = []
        if wanted.season, let fact = seasonFact(spot: spot, summary: summary, month: month) {
            out.append(fact)
        }
        // 光の日: 聞いた月 → 時期を聞いていれば写真のいちばん多い月 → 今日
        let lightMonth = month ?? (wanted.season ? summary?.best : nil)
        if let fact = lightFact(spot: spot, month: lightMonth, today: today, zone: zone, deviceZone: deviceZone) {
            out.append(fact)
        }
        return out
    }

    /// 質問から、答えのもとを出す所と行をまとめて作る（端末の AI に渡す前と、答えを組むときの両方で使う）。
    /// 出せる行が無ければ nil
    static func sheet(question: String, picks: [OfficialSpot], library: AskLibrary, now: Date = Date()) -> AskFactSheet? {
        guard asks(question).any,
              let chosen = spot(for: question, picks: picks, spots: library.spots) else { return nil }
        let rows = make(question: question, spot: chosen, photos: library.photos,
                        month: AskLibrary.requested(question).month, now: now)
        return rows.isEmpty ? nil : AskFactSheet(spotId: chosen.spotId, spotName: chosen.name, rows: rows)
    }

    // MARK: - 行

    static func seasonFact(spot: OfficialSpot, summary: VisitMonths.Summary?, month: Int?) -> AskFact? {
        let label = L("時期", "When")
        if let summary {
            var text = VisitMonths.line(summary, month: month ?? summary.best)
            if let month, month != summary.best {
                text += L("。いちばん多いのは\(summary.best)月です", ". The busiest is \(TakenDay.monthName(summary.best))")
            }
            return AskFact(kind: .season, label: label, text: text, source: VisitMonths.basis(summary))
        }
        guard let line = PhotoTrip.seasonLine(spot) else { return nil }
        return AskFact(kind: .seasonGuide, label: label, text: line, source: L("観光スポットの情報", "Spot guide"))
    }

    /// 光の行（「1月15日の日の出 6:59、日の入り 17:08」）。月が無ければ今日。
    /// 聞いた月が今月より前なら来年のその月。今月なら今日
    static func lightFact(spot: OfficialSpot, month: Int?, today: (Int, Int, Int), zone: TimeZone,
                          deviceZone: TimeZone) -> AskFact? {
        guard let coords = spot.coords else { return nil }
        var (y, m, d) = today
        if let month, month != today.1 {
            (y, m, d) = (month > today.1 ? today.0 : today.0 + 1, month, 15)
        }
        let ymd = String(format: "%04d-%02d-%02d", y, m, d)
        guard let times = SunTimes.compute(ymd, lat: coords.lat, lng: coords.lng),
              let rise = clock(times.sunrise, in: zone), let set = clock(times.sunset, in: zone) else { return nil }
        let isToday = y == today.0 && m == today.1 && d == today.2
        var ja = isToday ? "今日（\(m)月\(d)日）の日の出 \(rise)、日の入り \(set)" : "\(m)月\(d)日の日の出 \(rise)、日の入り \(set)"
        var en = isToday ? "Today: sunrise \(rise), sunset \(set)" : "\(TakenDay.monthName(m)) \(d): sunrise \(rise), sunset \(set)"
        if let date = times.sunrise ?? times.sunset,
           zone.secondsFromGMT(for: date) != deviceZone.secondsFromGMT(for: date) {
            ja += "（現地の時刻）"
            en += " (local time)"
        }
        return AskFact(kind: .light, label: L("光", "Light"), text: L(ja, en), source: L("この iPhone で計算", "Worked out on this iPhone"))
    }

    /// "6:59"（時の頭の 0 を落とす。板の書き方）
    static func clock(_ date: Date?, in zone: TimeZone) -> String? {
        guard let text = SunTimes.clock(date, in: zone) else { return nil }
        return text.hasPrefix("0") ? String(text.dropFirst()) : text
    }

    // MARK: - 端末の AI に渡す行

    /// 端末の AI に渡すデータの行（「時期: …（みんなの写真 30枚から）」）。AI はこの数字だけを使う
    static func promptLines(_ sheet: AskFactSheet) -> String {
        ([sheet.spotName] + sheet.rows.map { "\($0.label): \($0.text)（\($0.source)）" }).joined(separator: "\n")
    }
}
