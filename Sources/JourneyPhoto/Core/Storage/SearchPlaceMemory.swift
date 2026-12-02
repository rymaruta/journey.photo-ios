import Foundation

/// 探すの「場所から探す」が端末に覚えるもの（札 #797・2026-12-02）。**どれも端末の中だけ**（サーバーへ送らない）。
/// 鍵は人ごとに分ける（最近の検索 `RecentSearchesStore` と同じ。ログインしていない間は共通の鍵）。退会で消す（`AccountLocalData`）
///
/// - 県の一覧を開いた回数（直近60日・`PrefectureViewLog`）: 「場所から探す」の札6つに「よく見る県」を先に出す（`PlaceTilePicker`）
/// - 最近見た観光スポット（20件まで・`RecentSpotsStore`）: 最初の画面の「最近見た観光スポット」と、欄を押した後の候補
/// - 県の一覧の並びの選択（`SpotListSortStore`）: 次に開いたときも同じ並び
enum SearchPlaceMemory {
    static func key(_ base: String, userId: String?) -> String {
        RecentSearchesStore.key(base: base, userId: userId)
    }
}

/// 県の一覧を開いた時刻（県ごと）。数えるのは直近60日（`PlaceTilePicker.windowDays`）
struct PrefectureViewLog {

    static let baseKey = "journey-photo-prefecture-views"
    /// 県ごとに持つ時刻の上限（古いものから捨てる）
    static let perPrefectureLimit = 20

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func load(_ userId: String?) -> [String: [Double]] {
        (defaults.dictionary(forKey: SearchPlaceMemory.key(Self.baseKey, userId: userId)) as? [String: [Double]]) ?? [:]
    }

    /// 開いた（今の時刻を足す）
    func record(_ prefecture: String, userId: String?, now: Date = Date()) {
        guard RegionList.prefectures.contains(prefecture) else { return }
        var all = Self.pruned(load(userId), now: now)
        all[prefecture] = Array(((all[prefecture] ?? []) + [now.timeIntervalSince1970]).suffix(Self.perPrefectureLimit))
        defaults.set(all, forKey: SearchPlaceMemory.key(Self.baseKey, userId: userId))
    }

    /// 直近60日に開いた回数（県 → 回数）
    func counts(userId: String?, now: Date = Date()) -> [String: Int] {
        Self.pruned(load(userId), now: now).mapValues(\.count)
    }

    func removeData(for userId: String) {
        defaults.removeObject(forKey: SearchPlaceMemory.key(Self.baseKey, userId: userId))
    }

    /// 60日より前の時刻を落とす（空になった県も落とす）
    static func pruned(_ all: [String: [Double]], now: Date) -> [String: [Double]] {
        let since = now.timeIntervalSince1970 - Double(PlaceTilePicker.windowDays) * 86_400
        return all.compactMapValues { times in
            let kept = times.filter { $0 >= since }
            return kept.isEmpty ? nil : kept
        }
    }
}

/// 最近見た観光スポット（slug・新しい順に20件まで）。同じ観光スポットは1つにまとめて先頭へ
struct RecentSpotsStore {

    static let baseKey = "journey-photo-recent-spots"
    static let limit = 20

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func slugs(userId: String?) -> [String] {
        Array((defaults.stringArray(forKey: SearchPlaceMemory.key(Self.baseKey, userId: userId)) ?? []).prefix(Self.limit))
    }

    @discardableResult
    func remember(_ slug: String, userId: String?) -> [String] {
        let next = Self.remembering(slug, in: slugs(userId: userId))
        defaults.set(next, forKey: SearchPlaceMemory.key(Self.baseKey, userId: userId))
        return next
    }

    /// 1つ消す（最近見た観光スポットの「×」）。残りを返す
    @discardableResult
    func remove(_ slug: String, userId: String?) -> [String] {
        let next = slugs(userId: userId).filter { $0 != slug }
        defaults.set(next, forKey: SearchPlaceMemory.key(Self.baseKey, userId: userId))
        return next
    }

    /// すべて消す（「すべて消す」）
    func removeAll(userId: String?) {
        defaults.removeObject(forKey: SearchPlaceMemory.key(Self.baseKey, userId: userId))
    }

    func removeData(for userId: String) {
        removeAll(userId: userId)
    }

    static func remembering(_ slug: String, in slugs: [String]) -> [String] {
        let trimmed = slug.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return slugs }
        return Array(([trimmed] + slugs.filter { $0 != trimmed }).prefix(limit))
    }

    /// 出す観光スポット（覚えた順）。**索引に無い（消された・非公開になった）ものと下書きは出さない**
    static func shown(_ slugs: [String], in spots: [OfficialSpot]) -> [OfficialSpot] {
        let bySlug = Dictionary(spots.map { ($0.slug, $0) }, uniquingKeysWith: { first, _ in first })
        return slugs.compactMap { bySlug[$0] }.filter { !$0.isDraft }
    }
}

/// 県の一覧の並びの選択（次に開いたときも同じ並び）。**近い順は覚えない**——開くたびに位置を聞き直さない
struct SpotListSortStore {

    static let baseKey = "journey-photo-spot-list-sort"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load(userId: String?) -> SpotListSort {
        defaults.string(forKey: SearchPlaceMemory.key(Self.baseKey, userId: userId))
            .flatMap(SpotListSort.init(rawValue:)) ?? .recommended
    }

    func save(_ sort: SpotListSort, userId: String?) {
        guard sort != .nearest else { return }
        defaults.set(sort.rawValue, forKey: SearchPlaceMemory.key(Self.baseKey, userId: userId))
    }

    func removeData(for userId: String) {
        defaults.removeObject(forKey: SearchPlaceMemory.key(Self.baseKey, userId: userId))
    }
}
