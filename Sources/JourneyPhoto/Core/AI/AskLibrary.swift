import Foundation

/// 「AI に頼む」で**引いてよいもの**の棚（札 #652）。端末の AI の道具（`AskDeviceTools`）も、AI を使わない答え
/// （言葉の表）も、ここから選ぶ。**選ぶのはアプリ**で、AI は場所を作れない。
///
/// 置くものは4つだけ（CLAUDE.md「AI はアプリの作りやセキュリティのことを答えない」の「そもそも知らない」）:
/// - 観光スポットの台帳（公開の行だけ・下書きは外す）
/// - みんなの写真（**全体に公開の写真だけ**。フォロワーのみ、親しい友達の写真は外す）
/// - その人自身の行きたい場所と旅行プラン（**端末の AI の回だけ**。サーバーの AI には送らない）
/// - 使い方の頁（Web の /help と同じ中身・`AskHelpPages`）
///
/// 作りの資料、コード、設定、DM、ほかの人の非公開の物は置かない（道具も作らない）。
/// 画面を持たない層なので Linux の `swift test` で確かめる（`AskLibraryTests`）。
struct AskLibrary {

    /// 公開の観光スポット
    let spots: [OfficialSpot]
    /// 全体に公開の写真
    let photos: [Photo]
    /// その人の行きたい場所（台帳の観光スポットだけ）
    let wishlist: [OfficialSpot]
    /// その人の旅行プラン
    let trips: [TripPlan]
    /// 旅行プランを読めなかった（圏外、通信の失敗）。**「まだ無い」と AI に渡さない**
    let tripsUnread: Bool
    /// 現在地（近さで探すときだけ。**端末の外へ出さない**）
    let here: Photo.Coords?
    /// この質問について、アプリが探して決めたこと（端末の AI の道具はここから返す）
    var brief = AskBrief.empty

    init(spots: [OfficialSpot], photos: [Photo], wishlist: [OfficialSpot] = [], trips: [TripPlan] = [],
         tripsUnread: Bool = false, here: Photo.Coords? = nil) {
        self.spots = spots.filter { !$0.isDraft }
        // 公開範囲が付いていない＝全体に公開（`Photo.audience`）。ほかの人の限定公開の写真は AI に渡さない
        self.photos = photos.filter { $0.audience == nil || $0.audience?.isEmpty == true }
        self.wishlist = wishlist.filter { !$0.isDraft }
        self.trips = trips
        self.tripsUnread = tripsUnread
        self.here = here
    }

    /// 「近く」の半径（km・Artifact の見本「現在地から 30km」）
    static let nearKm = 30
    /// 札に出す数の上限
    static let maxSpots = 8
    static let maxPhotos = 6

    // MARK: - 観光スポットを選ぶ

    /// 選んだ1か所（距離と、台帳の案内の文）
    struct Pick: Equatable, Sendable {
        let spot: OfficialSpot
        var distanceKm: Double?
    }

    /// 頼みの文から数と月を読む（端末の AI の道具にも同じ数と月を渡す・2026-11-23 判断）
    static func requested(_ sentence: String) -> (count: Int?, month: Int?) {
        let r = SearchSentence.readByTable(sentence)
        return (r.count.map { min(max($0, 1), maxSpots) }, r.month)
    }

    /// 頼みの言い回しのかけら（「観光スポット教えて」→「観光スポット教」）を語から落とす。残りが言い回しの語なら nil
    /// （run 1608 の絵で、読み取りの札に「観光スポット教」が出ていた）
    static func keywordWord(_ raw: String) -> String? {
        var w = raw
        for tail in ["教えて", "教え", "教", "作って", "作", "探して", "探", "調べて", "調", "組んで", "組"] where w.hasSuffix(tail) {
            w = String(w.dropLast(tail.count))
            break
        }
        // 2026-12-01 判断: 語が当たらないと札を出さないので、探す物でない言い回し（「撮影地」「見どころ」）も語にしない
        let fillers: Set<String> = ["観光スポット", "スポット", "観光", "観光地", "所", "場所", "おすすめ", "オススメ", "旅行プラン", "プラン",
                                    "撮影地", "見どころ", "観光名所", "名所"]
        guard !w.isEmpty, !fillers.contains(w), !SearchSentence.fillerWords.contains(w) else { return nil }
        return w
    }

    /// 案内の文（その季節の文。季節が無ければ全部の季節の文）に「11月」「１１月」「十一月」があるか。
    /// 「1月」が「11月」「12月」に当たらないよう、前の字が数字でない所だけを見る
    static func mentions(_ spot: OfficialSpot, month: Int, season: ShootingTime.Season?) -> Bool {
        let texts = spot.seasons.filter { season == nil || $0.season == season?.rawValue }.map(\.text)
        let kanji = SearchSentence.kanjiNumbers.first { $0.1 == month }?.0
        return texts.contains { raw in
            let t = Array(SearchSentence.fold(raw))
            for word in ["\(month)月"] + (kanji.map { ["\($0)月"] } ?? []) {
                let w = Array(word)
                var i = 0
                while i + w.count <= t.count {
                    if Array(t[i..<(i + w.count)]) == w {
                        let before = i > 0 ? t[i - 1] : " "
                        let isDigit = before.isNumber || SearchSentence.kanjiNumbers.contains { $0.0 == String(before) }
                        if !isDigit { return true }
                    }
                    i += 1
                }
            }
            return false
        }
    }

    /// その回の季節で札と AI に渡す1行（2026-11-23 判断・owner の画面写真で、11月の頼みに本土寺の概要
    /// 「…アジサイ…」が出ていた）。季節が分かればその季節の案内、無ければ概要
    static func guide(for spot: OfficialSpot, season: ShootingTime.Season?) -> String? {
        if let g = ShootingTime.guide(for: spot, filter: .init(season: season)) { return g }
        if let s = spot.summary, !s.isEmpty { return s }
        return nil
    }

    /// 答えの読み取りの札（`AskAnswer.chips`）から、その回の季節を読む。季節の札が無ければ nil
    static func season(fromChips chips: [String]) -> ShootingTime.Season? {
        ShootingTime.Season.allCases.first { chips.contains($0.label) }
    }

    // MARK: - みんなの写真

    /// 選んだ観光スポットで撮られた公開の写真（無ければ語で当てる）。押すと持ち主の写真の詳細へ連れて行くだけ
    func pickPhotos(near picks: [Pick], keyword: String?, limit: Int = AskLibrary.maxPhotos) -> [Photo] {
        let ids = Set(picks.map(\.spot.spotId))
        var hit = photos.filter { p in p.spotId.map(ids.contains) ?? false }
        if hit.count < limit, let keyword, !keyword.isEmpty {
            let k = SearchSentence.fold(keyword)
            for p in photos where hit.count < limit && !hit.contains(where: { $0.id == p.id }) {
                let texts = [p.title?.resolved() ?? "", p.location ?? ""] + (p.tags ?? [])
                if texts.contains(where: { SearchSentence.fold($0).contains(k) }) { hit.append(p) }
            }
        }
        return Array(hit.prefix(limit))
    }

    // MARK: - AI に渡す行（データとして囲む）

    /// 観光スポットの行（番号、名前、県と市、種類、距離、質問に効く案内の文）。名前と案内の文は台帳の文なので囲む
    static func spotLines(_ brief: AskBrief, limit: Int = AskLibrary.maxSpots) -> String {
        var lines = brief.picks.prefix(limit).enumerated().map { i, p in
            let s = p.spot
            var line = "\(i + 1). " + AskGuard.dataBlock(s.name, limit: 60)
            let area = [s.region?.country, s.region?.prefecture, s.region?.city, s.category].compactMap { $0 }.joined(separator: " ")
            if !area.isEmpty { line += " " + area }
            if let km = p.distanceKm { line += " " + AskText.distance(km) }
            if brief.tellsSeasons(s) {
                let seasons = s.seasonKeys.compactMap(SpotBodyText.seasonLabel)
                if !seasons.isEmpty { line += " 季節:" + seasons.joined(separator: "/") }
            }
            if brief.tellsTimes(s) {
                let times = s.timeKeys.compactMap(SpotBodyText.timeLabel)
                if !times.isEmpty { line += " 時間帯:" + times.joined(separator: "/") }
            }
            if let note = brief.notes[s.spotId] { line += " 案内:" + AskGuard.dataBlock(note, limit: 200) }
            return line
        }
        // 読み切れていない回は、無いとは言わない（`about` と食い違う材料を渡さない）
        if lines.isEmpty, brief.incomplete {
            lines = [L("案内の文をまだ読み込めていないので、合う観光スポットがあるかは分からない。", "Spot notes haven't all loaded, so it is unknown whether any spot matches.")]
        }
        if lines.isEmpty, brief.allShown { lines = [brief.allShownLine] }
        if lines.isEmpty { lines = [L("合う観光スポットはありませんでした。", "No matching spots.")] }
        return lines.joined(separator: "\n")
    }

    /// 写真の行（題と撮影地だけ。写真そのもの、作者のメールなどは渡さない）
    static func photoLines(_ photos: [Photo]) -> String {
        // 写真の題と撮影地は、ほかの人が書いた文。先に断る所に当たる行は AI に渡さない
        let photos = guarded(photos)
        guard !photos.isEmpty else { return L("合う写真はありませんでした。", "No matching photos.") }
        return photos.enumerated().map { i, p in
            let title = p.title?.resolved() ?? ""
            return "\(i + 1). " + AskGuard.dataBlock(title.isEmpty ? L("題なし", "Untitled") : title, limit: 60)
                + (p.location.map { " 撮影地:" + AskGuard.dataBlock($0, limit: 60) } ?? "")
        }.joined(separator: "\n")
    }

    /// AI に渡してよい写真だけ（題と撮影地が先に断る所に当たらない）
    static func guarded(_ photos: [Photo]) -> [Photo] {
        photos.filter { passesGuard([$0.title?.resolved() ?? "", $0.location ?? ""]) }
    }

    /// AI に渡してよい文か（どれも先に断る所に当たらない）。話題の組は当てない（台帳の「公園の管理者」で行を落とさない・サーバーと同じ分け方・札 #810）
    static func passesGuard(_ texts: [String]) -> Bool {
        !texts.contains { !$0.isEmpty && AskGuard.declinesBeforeAsking($0, asData: true) }
    }

    /// 行きたい場所の行（その人自身の物）
    func wishlistLines() -> String {
        guard !wishlist.isEmpty else { return L("行きたい場所はまだありません。", "No saved places yet.") }
        return wishlist.prefix(20).map { s in
            "- " + AskGuard.dataBlock(s.name, limit: 60) + " " + [s.region?.prefecture, s.region?.city].compactMap { $0 }.joined(separator: " ")
        }.joined(separator: "\n")
    }

    /// 旅行プランの行（その人自身の物。題と日数と場所の名前だけ）
    func tripLines() -> String {
        if tripsUnread { return L("旅行プランを読み込めませんでした。", "Couldn't load your trip plans.") }
        guard !trips.isEmpty else { return L("旅行プランはまだありません。", "No trip plans yet.") }
        let names = Dictionary(spots.map { ($0.spotId, $0.name) }, uniquingKeysWith: { a, _ in a })
        return trips.prefix(5).map { t in
            var line = "- " + AskGuard.dataBlock(t.title, limit: 40) + L(" \(t.days.count)日", " \(t.days.count) days")
            if let start = t.startDate { line += " " + start }
            let places = t.days.flatMap(\.items).compactMap { item -> String? in
                if case .spot(let id, _) = item { return names[id] }
                return nil
            }
            if !places.isEmpty { line += " 場所:" + AskGuard.dataBlock(places.prefix(8).joined(separator: "、"), limit: 160) }
            return line
        }.joined(separator: "\n")
    }
}
