import Foundation

/// ホームの撮影スポットの**日替わりの選び方**。上の季節の札（`HomeTopCard.inSeason`）と「いまの季節の撮影スポット」の段
/// （`HomeSpotShelf.shelf`）が同じ並びから選ぶ。
/// 🔴 **同じ日なら何度開いても同じ、端末の暦の 0 時で替わる、3日続けて同じスポットを出さない。** 履歴は持たず、日の番号だけで決める:
///
/// 1. 季節の候補（`spotId` の順）を、行の番号を3で割った余りで3つの組に分ける。日の番号を3で割った余りの組が今日の組なので、
///    隣り合う3日は必ず別の組になる
/// 2. 組の中は1日ぶんの窓（上の札1件＋段 `HomeSpotShelf.count` 件＝`window`）に区切り、組が回ってくるたびに1窓ずつ先へ進む。
///    上の札は窓の中で写真のある最初の1件、段は残り
/// 3. 都道府県で散らすときに窓の外の行を拾うなら、**次の窓を最後に回す**（3日後の分を先に出さない）
/// 4. 段が今日の組で足りないときだけ、ほかの組で埋める（数を減らさない）
/// 5. 写真のある候補が無い組が1つでもあれば、上の札は組を使わず、写真のある候補を1日1件ずつ回す（組から借りると、前後の日の札と同じになる）
///
/// ⚠️ 候補の少ない季節では、続けて同じスポットが出ることがある（3日ぶん＝18件に満たない段、2件以下の上の札）
enum HomeDailySpots {

    typealias Row = (spot: OfficialSpot, guide: String)

    /// 組の数。隣り合う何日を重ねないか
    static let groupCount = 3
    /// 1日ぶんの窓（上の札1件＋段）
    static var window: Int { HomeSpotShelf.count + 1 }

    /// 組の中で何回目か（日の番号を3で割って切り下げ）
    static func groupStep(_ day: Int) -> Int {
        let n = groupCount
        return day >= 0 ? day / n : (day - n + 1) / n
    }

    /// 今日の並び: 今日の組を `groupStep × window` 件先から一周（**次の窓は最後**）、続けてほかの組を同じく。
    /// `window` は段だけを見るときに変えられる（試験・`limit` を変えた段）
    static func order<T>(_ rows: [T], day: Int, window: Int = window) -> (own: [T], others: [T]) {
        let n = groupCount
        let group = ((day % n) + n) % n
        var own: [T] = [], others: [T] = []
        for (index, row) in rows.enumerated() {
            if index % n == group { own.append(row) } else { others.append(row) }
        }
        let step = groupStep(day)
        return (rotate(own, step: step, window: window), rotate(others, step: step, window: window))
    }

    /// `step × window` 件先から一周させ、すぐ次の窓（`window` 件）を最後に回す
    private static func rotate<T>(_ rows: [T], step: Int, window: Int) -> [T] {
        guard !rows.isEmpty, window > 0 else { return rows }
        // 組が窓より小さいときは1件ずつ回す（窓の幅で回すと、同じ所から始まり続けることがある）
        let stride = rows.count > window ? window : 1
        let start = (((step * stride) % rows.count) + rows.count) % rows.count
        let turned = Array(rows[start...] + rows[..<start])
        guard turned.count > 2 * window else { return turned }
        return Array(turned[..<window] + turned[(2 * window)...] + turned[window..<(2 * window)])
    }

    // MARK: - 上の札

    /// 上の札（写真のある1件）。組がそろっていれば今日の並びで写真のある最初の1件、
    /// 写真のある候補の無い組があれば、写真のある候補を `spotId` の順に1日1件ずつ（上の 5.）
    static func top(_ rows: [Row], day: Int, excluding: Set<String>) -> Row? {
        let usable: (Row) -> Bool = { $0.spot.hasPhoto && !excluding.contains($0.spot.spotId) }
        let n = groupCount
        let groupsFilled = (0..<n).allSatisfy { group in
            rows.enumerated().contains { $0.offset % n == group && usable($0.element) }
        }
        guard groupsFilled else {
            let candidates = rows.filter(usable)
            guard !candidates.isEmpty else { return nil }
            return candidates[((day % candidates.count) + candidates.count) % candidates.count]
        }
        let ordered = order(rows, day: day)
        return ordered.own.first(where: usable)
    }

    // MARK: - 段

    /// 段（`limit` 件まで・都道府県で散らす）。今日の組を先に、足りなければほかの組
    static func shelf(_ rows: [Row], day: Int, excluding: Set<String>, limit: Int) -> [Row] {
        let ordered = order(rows, day: day, window: limit + 1)
        return scattered((ordered.own + ordered.others).filter { !excluding.contains($0.spot.spotId) }, limit: limit)
    }

    /// 都道府県で散らして `limit` 件まで選ぶ。1周目は同じ県（国外は国）を飛ばし、足りなければ飛ばした行で埋める
    static func scattered(_ rows: [Row], limit: Int) -> [Row] {
        var picked: [Row] = []
        var skipped: [Row] = []
        var regions = Set<String>()
        for row in rows where picked.count < limit {
            let key = HomeSpotShelf.Entry(spot: row.spot, guide: row.guide).regionLabel
            // 地域の分からない行は散らす対象にしない（どれとも重ならない）
            if let key, !regions.insert(key).inserted {
                skipped.append(row)
            } else {
                picked.append(row)
            }
        }
        return picked + skipped.prefix(max(limit - picked.count, 0))
    }

    // MARK: - 画面の「今日」を進める

    /// 画面が持っている「今日」（`shown`）を今（`now`）へ進めるか。**端末の時刻帯の暦日**が違えば進める
    /// （今日の一問は日本時間で替わるが、札と段は端末の暦——日本の外では一問と別の時刻に替わる）
    static func shouldAdvance(shown: Date, now: Date, in zone: TimeZone) -> Bool {
        TripPlanText.ymd(pickedIn: zone, shown) != TripPlanText.ymd(pickedIn: zone, now)
    }

    /// ホームのまま待つときに、次に壁時計を確かめ直すまでの秒数。次の 0 時（端末の時刻帯）の1秒後まで、
    /// ただし `maxWait` を超えない——端末が眠っている間は待ちが進まない見込みで、時計や時刻帯が
    /// 変わることもあるので、起きるたびに今の時刻で日を確かめ直す
    static func secondsUntilRecheck(now: Date, in zone: TimeZone, maxWait: TimeInterval = 15 * 60) -> TimeInterval {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        guard let next = calendar.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0, second: 0),
                                           matchingPolicy: .nextTime) else { return maxWait }
        return min(max(next.timeIntervalSince(now), 0) + 1, maxWait)
    }
}
