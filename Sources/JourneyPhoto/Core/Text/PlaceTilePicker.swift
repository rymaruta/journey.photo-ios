import Foundation

/// 探すの最初の画面の「場所から探す」の札6つの選び方（札 #797・2026-12-02 owner「案Aいいかも」）。**端末の中だけで決める**。
///
/// 1. 季節の表（アプリに持つ）から6つ。冬 12〜2月、春 3〜5月、夏 6〜8月、秋 9〜11月（`SpotBodyText.season(ofMonth:)`）
/// 2. 端末で数えた「よく見る県」（直近60日に3回以上、県の一覧を開いた県・`PrefectureViewLog`）を、多い順に最大2つ先頭に置く
/// 3. 重なった県は季節の表から外し、次の県で6つまで埋める
///
/// 季節の表だけだと、北海道に住む人や北海道をよく見る人にも毎回同じ6つが出る。見た回数だけだと、初めての人には何も出ない。
/// 両方を合わせれば、初めての人にも、よく使う人にも合う。表は毎年変わらない季節の決まりなので、年ごとの出し直しは要らない。
/// **サーバーでは数えない**（見た県は人に見せるものではない・費用も増やさない）
enum PlaceTilePicker {

    /// 出す札の数（3列で2段）
    static let count = 6
    /// 先頭に置く「よく見る県」の数の上限
    static let favoriteLimit = 2
    /// 「よく見る県」と呼ぶ回数（これ未満は先頭に置かない）
    static let favoriteMinimum = 3
    /// 数える日数
    static let windowDays = 60

    /// 季節の表（県ごとの観光スポットの数と、旅の季節から選んだ案・2026-12-02 の案の頁）
    static func table(for season: ShootingTime.Season) -> [String] {
        switch season {
        case .winter: return ["北海道", "長野県", "京都府", "沖縄県", "石川県", "東京都"]
        case .spring: return ["京都府", "東京都", "奈良県", "青森県", "長野県", "広島県"]
        case .summer: return ["北海道", "沖縄県", "長野県", "京都府", "鹿児島県", "東京都"]
        case .autumn: return ["京都府", "栃木県", "北海道", "長野県", "奈良県", "東京都"]
        }
    }

    static func season(month: Int) -> ShootingTime.Season {
        ShootingTime.Season(rawValue: SpotBodyText.season(ofMonth: month)) ?? .winter
    }

    /// よく見る県（3回以上・多い順・同じなら北から・最大2つ）
    static func favorites(_ counts: [String: Int]) -> [String] {
        counts
            .filter { $0.value >= favoriteMinimum && RegionList.prefectures.contains($0.key) }
            .sorted { a, b in
                a.value != b.value ? a.value > b.value
                    : (RegionList.prefectures.firstIndex(of: a.key) ?? 0) < (RegionList.prefectures.firstIndex(of: b.key) ?? 0)
            }
            .prefix(favoriteLimit)
            .map(\.key)
    }

    /// 札に出す6つの県。`counts` は直近60日に県の一覧を開いた回数（`PrefectureViewLog.counts`）
    static func pick(month: Int, counts: [String: Int]) -> [String] {
        var out = favorites(counts)
        for prefecture in table(for: season(month: month)) where out.count < count && !out.contains(prefecture) {
            out.append(prefecture)
        }
        // 表は6つなので足りるが、表を短くしても6つを割らないように北から埋める
        for prefecture in RegionList.prefectures where out.count < count && !out.contains(prefecture) {
            out.append(prefecture)
        }
        return out
    }
}

/// 場所の札と季節の札の件数（公開中の観光スポット・札 #797）。**索引が替わったときだけ、主スレッドの外で数える**（`SearchView`）。
/// 読み込む前は nil（札の件数は骨格・「0件」と言わない）
struct SearchPlaceCounts: Equatable, Sendable {
    /// 県 → 観光スポットの数
    var prefectures: [String: Int]?
    /// 見どころ → 観光スポットの数（索引の `sights` の印で数える）
    var sights: [SpotSight: Int]?
    /// 季節 → 季節の案内がある観光スポットの数（索引の季節の印で数える・`SpotListFilter.matches`）
    var seasons: [ShootingTime.Season: Int]?

    /// 「季節で探す」に並べる札の数（3列で1段）
    static let tileCount = 3

    static func count(_ spots: [OfficialSpot]) -> SearchPlaceCounts {
        var byPrefecture: [String: Int] = [:]
        var bySight: [SpotSight: Int] = [:]
        var bySeason: [ShootingTime.Season: Int] = [:]
        for spot in spots where !spot.isDraft {
            if let p = spot.region?.prefecture, RegionList.prefectures.contains(p) { byPrefecture[p, default: 0] += 1 }
            for sight in SpotSight.sights(of: spot) { bySight[sight, default: 0] += 1 }
            for season in ShootingTime.Season.allCases where SpotListFilter.season(season).matches(spot) {
                bySeason[season, default: 0] += 1
            }
        }
        return SearchPlaceCounts(prefectures: byPrefecture, sights: bySight, seasons: bySeason)
    }

    /// 「季節で探す」に並べる札（**0件は出さない**・数える前は空）。
    /// - 索引に見どころの印（`sights`）があれば、桜、紅葉、雪景色（月で回した順）
    /// - 印がまだ無い間は、季節の札（「冬に楽しめる」など）を**今の季節から3つ**（12月なら 冬、春、夏）。
    ///   2026-12-02 判断（確かめ役の指摘）: 印が届くまで見どころの札は出さない。季節の印は索引にあるので、
    ///   詳細を読んだ数で件数が変わらない
    func seasonTiles(month: Int) -> [(filter: SpotListFilter, count: Int)] {
        if let sights, sights.values.contains(where: { $0 > 0 }) {
            return SpotSight.ordered(month: month).compactMap { s in
                let n = sights[s] ?? 0
                return n > 0 ? (filter: .sight(s), count: n) : nil
            }
        }
        guard let seasons else { return [] }
        let all = ShootingTime.Season.allCases
        let now = PlaceTilePicker.season(month: month)
        let start = all.firstIndex(of: now) ?? 0
        return (0..<all.count)
            .map { all[(start + $0) % all.count] }
            .compactMap { s in
                let n = seasons[s] ?? 0
                return n > 0 ? (filter: .season(s), count: n) : nil
            }
            .prefix(Self.tileCount)
            .map { $0 }
    }
}

/// 「47都道府県」の画面の数（県ごとの観光スポットの数と海外の数・公開中だけ）。索引が替わったときだけ数える
struct PrefectureTally: Equatable, Sendable {
    var prefectures: [String: Int] = [:]
    var abroad = 0

    init(_ spots: [OfficialSpot]) {
        for spot in spots where !spot.isDraft {
            if let p = spot.region?.prefecture, RegionList.prefectures.contains(p) {
                prefectures[p, default: 0] += 1
            } else if spot.isAbroad {
                abroad += 1
            }
        }
    }
}
