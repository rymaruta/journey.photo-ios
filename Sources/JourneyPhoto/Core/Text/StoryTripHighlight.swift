import Foundation

/// **旅が終わったら、残したストーリーをハイライトにまとめる提案**（2026-12-22・板 43h「ストーリーをもっと」案4）。
///
/// ハイライトは、残したストーリーを1本ずつ選んで名前を付けないと作れなかった。旅の間に載せた分を日付と場所で束ね、
/// 地名の付いた1つとしてマイページで提案する（`HighlightSuggestionCard`）。押すと作り、直すのは今までの編集画面。
///
/// - **材料は残したストーリー（`GET /stories/archive`）だけ。** サーバーは24時間を過ぎて残したものしか
///   ハイライトに入れない（`api-user/src/highlights.ts`）。だから出るのは、早くて最後の1本から丸1日たった後。
///   まだ公開中の自分のストーリーがある間は出さない（旅の途中で出すと、残りの日が入らない）——それは呼ぶ側が見る
/// - **「旅」とは呼ばない。** 家の近くかどうかは確かめられないので、画面には「京都のストーリー 6本」とだけ書く
/// - **ふだんいる所は外す**（`usualRegions`）。毎週のように載せている県や国は、旅先ではなく近所
/// - 出すのは**いちばん新しい1つだけ**。古い旅を次々に出さない。断ったら、その束はもう出さない（`StoryTripHighlightStore`）
///
/// 場所の文字は端末の中で読むだけで、どこにも送らない。画面を持たないので Linux の `swift test` で確かめられる
enum StoryTripHighlight {

    /// まとめる最小の本数。2本以下は、束ねても1つずつ見るのと変わらない
    static let minStories = 3
    /// 場所の分かるストーリーの最小の本数（動画は場所を送らないので、全部には求めない）
    static let minLocated = 2
    /// 束の長さの上限（日）。引っ越し・長い滞在を1つの旅にしない（`LibraryTrips.maxDays` と同じ）
    static let maxDays = LibraryTrips.maxDays
    /// 最後の1本からこの日数を過ぎたら出さない（更新した日に、昔の旅を持ち出さない）
    static let freshDays = 14
    /// この数の別々の週に出てくる所は、ふだんいる所とみなす
    static let usualWeeks = 4

    struct Suggestion: Equatable, Identifiable {
        /// ハイライトの名前になる地名（「京都」「京都と大阪」「京都ほか」）
        let title: String
        /// 日時順。サーバーの上限（`HighlightService.storiesMax`）まで
        let stories: [Story]
        let firstDay: Date
        let lastDay: Date

        var id: String { stories.first?.id ?? "" }
        var storyIds: [String] { stories.map(\.id) }
        /// 表紙。動画は輪の絵として読めないので、写真の1枚目（写真が無ければ先頭）
        var cover: Story? { stories.first { !$0.isVideo } ?? stories.first }
    }

    /// 提案する束。無ければ nil。
    /// - Parameters:
    ///   - archive: 残したストーリー（並びは問わない）
    ///   - highlights: もうあるハイライト（自分で作った分と重ねない・上限）
    ///   - closed: 断った・まとめた束のストーリーの id
    ///   - region: ストーリーの場所（県か国、無ければ撮影地の名前）。分からなければ nil
    static func suggestion(archive: [Story], highlights: [Highlight], closed: Set<String>,
                           region: (Story) -> String?, now: Date,
                           calendar: Calendar = .current) -> Suggestion? {
        guard highlights.count < HighlightService.perUser else { return nil }
        // 親しい友達だけに見せた1本は材料にしない（2026-12-22）。中身はサーバーが隠すが、ハイライトの名前はフォロワー全員に
        // 出るので、親しい友達にだけ見せた場所が「京都と大阪」のように伝わる。入れたければ編集の画面で足せる
        let items: [Item] = archive.filter { !$0.isCloseFriendsOnly }.compactMap { story in
            guard let date = ServerDate.parse(story.createdAt ?? "") else { return nil }
            return Item(story: story, date: date, region: region(story))
        }.sorted { $0.date < $1.date }

        let usual = usualRegions(items, calendar: calendar)
        guard let run = lastRun(items, usual: usual, calendar: calendar) else { return nil }
        guard let first = run.first, let last = run.last else { return nil }

        let located = run.filter { $0.region != nil }
        guard run.count >= minStories, located.count >= minLocated else { return nil }
        guard days(from: first.date, to: last.date, calendar) < maxDays,
              days(from: last.date, to: now, calendar) <= freshDays else { return nil }
        guard !run.contains(where: { closed.contains($0.story.id) }) else { return nil }
        // 自分で作ったハイライトの表紙がこの束の中にあれば、もうまとめてある
        let covers = Set(highlights.compactMap { $0.cover?.src })
        guard !run.contains(where: { covers.contains($0.story.src) }) else { return nil }

        return Suggestion(title: title(of: located.compactMap(\.region)),
                          stories: run.prefix(HighlightService.storiesMax).map(\.story),
                          firstDay: first.date, lastDay: last.date)
    }

    // MARK: - 束ねる

    struct Item {
        let story: Story
        let date: Date
        let region: String?
    }

    /// ふだんいる所。**別々の週に `usualWeeks` 回以上**出てくる県や国（1回の長い旅では届かない）
    static func usualRegions(_ items: [Item], calendar: Calendar) -> Set<String> {
        var weeks: [String: Set<Date>] = [:]
        for item in items {
            guard let region = item.region,
                  let week = calendar.dateInterval(of: .weekOfYear, for: item.date)?.start else { continue }
            weeks[region, default: []].insert(week)
        }
        return Set(weeks.filter { $0.value.count >= usualWeeks }.keys)
    }

    /// いちばん新しい束。旅先のストーリーを新しい方からたどり、ふだんいる所の1本か、
    /// `TripBook.maxGapDays` 日を超える空きで切る（写真の旅の分け方と同じ幅）。
    /// 場所の無い1本（動画など）は、束の最初の日から最後の日までに載せたものだけ入れる
    private static func lastRun(_ items: [Item], usual: Set<String>, calendar: Calendar) -> [Item]? {
        var start: Item?
        var end: Item?
        for item in items.reversed() {
            guard let region = item.region else { continue }
            if usual.contains(region) {
                if start == nil { continue }   // 帰ってからの近所の1本。旅はその手前にある
                break
            }
            if let current = start, days(from: item.date, to: current.date, calendar) > TripBook.maxGapDays { break }
            if end == nil { end = item }
            start = item
        }
        guard let start, let end else { return nil }
        let from = calendar.startOfDay(for: start.date)
        let to = calendar.startOfDay(for: end.date)
        return items.filter { item in
            if let region = item.region, usual.contains(region) { return false }
            let day = calendar.startOfDay(for: item.date)
            return day >= from && day <= to
        }
    }

    private static func days(from: Date, to: Date, _ calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to)).day ?? 0
    }

    // MARK: - 場所

    /// ストーリーの場所。県（文字 → 座標の順・行った県マップと同じ当て方）→ 国 → 撮影地の名前
    static func region(of story: Story, resolver: PrefectureResolver) -> String? {
        if let prefecture = PrefectureResolver.prefecture(inText: story.location) { return prefecture }
        if let coords = story.coords, let near = resolver.nearestPrefecture(to: coords) { return near }
        guard let text = story.location else { return nil }
        // 国の名前は、日本の外の1本だけで見る（「タイル」の「タイ」を国に読まない）。「日本」では広すぎるので名前を使う
        let inJapan = story.coords.map(RegionList.isInJapan) ?? false
        if !inJapan, let country = VisitedCountries.country(in: text), country != "日本" { return country }
        let name = LocationMatch.display(text)
        return name.isEmpty ? nil : name
    }

    /// 座標から県を引く必要のあるストーリーがあるか（無ければ観光スポットの索引を読みに行かない）
    static func needsSpotIndex(_ archive: [Story]) -> Bool {
        archive.contains { $0.coords != nil && PrefectureResolver.prefecture(inText: $0.location) == nil }
    }

    // MARK: - 字

    /// 名前。多く載せた所から2つまで、3つ以上は「ほか」。サーバーの上限（30字）に収める
    static func title(of regions: [String]) -> String {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for region in regions {
            if counts[region] == nil { order.append(region) }
            counts[region, default: 0] += 1
        }
        let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        let sorted = order.sorted { a, b in
            (counts[a] ?? 0, rank[b] ?? 0) > (counts[b] ?? 0, rank[a] ?? 0)
        }.map(label)
        guard let main = sorted.first else { return "" }
        let full: String
        switch sorted.count {
        case 1: full = main
        case 2: full = L("\(sorted[0])と\(sorted[1])", "\(sorted[0]) and \(sorted[1])")
        default: full = L("\(main)ほか", "\(main) and more")
        }
        if full.utf16.count <= HighlightService.titleMax { return full }
        var cut = main
        while cut.utf16.count > HighlightService.titleMax { cut.removeLast() }
        return cut
    }

    /// 県と国の、画面の言葉での短い名前（「京都府」→「京都」/「Kyoto」）
    static func label(_ region: String) -> String {
        if let index = RegionList.prefectures.firstIndex(of: region) {
            return L(PrefectureResolver.shortName(region), ShareCardMap.englishPrefectures[index])
        }
        if let entry = VisitedCountries.table.first(where: { $0.ja == region }) {
            return L(entry.ja, entry.en.capitalized)
        }
        return region
    }

    static func heading(_ s: Suggestion) -> String {
        L("\(s.title)のストーリー \(s.stories.count)本を、ハイライトにまとめる",
          "Turn \(s.stories.count) stories from \(s.title) into a highlight")
    }

    /// 「12月14日〜16日」「12月30日〜1月2日」「12月14日」
    static func dateRange(_ s: Suggestion, calendar: Calendar = .current) -> String {
        let a = calendar.dateComponents([.month, .day], from: s.firstDay)
        let b = calendar.dateComponents([.month, .day], from: s.lastDay)
        guard let am = a.month, let ad = a.day, let bm = b.month, let bd = b.day else { return "" }
        let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let start = L("\(am)月\(ad)日", "\(names[am - 1]) \(ad)")
        if am == bm, ad == bd { return start }
        if am == bm { return L("\(start)〜\(bd)日", "\(start)–\(bd)") }
        return L("\(start)〜\(bm)月\(bd)日", "\(start) – \(names[bm - 1]) \(bd)")
    }

    static var makeTitle: String { L("まとめる", "Create") }
    static var laterTitle: String { L("今はしない", "Not now") }
    static var footnote: String {
        L("残したストーリーから、日付と場所で選びました。あとで直せます。",
          "Picked from your saved stories by date and place. You can edit it later.")
    }
    static var failure: String {
        L("まとめられませんでした。もう一度お試しください。", "Couldn't create it. Please try again.")
    }
}

/// 断った・まとめた束のストーリーの id（人ごと・端末の中だけ）。1本でも重なる束はもう出さない
struct StoryTripHighlightStore {

    private static let baseKey = "journey-photo-story-trip-highlight-closed"
    /// 残す id の数。提案は最後の1本から14日で出なくなるので、直近の数束ぶんで足りる
    static let limit = 300

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func key(_ userId: String) -> String { "\(Self.baseKey):\(userId)" }

    func closed(userId: String) -> Set<String> {
        Set(defaults.stringArray(forKey: key(userId)) ?? [])
    }

    func close(_ storyIds: [String], userId: String) {
        guard !userId.isEmpty else { return }
        let kept = (defaults.stringArray(forKey: key(userId)) ?? []).filter { !storyIds.contains($0) }
        defaults.set(Array((kept + storyIds).suffix(Self.limit)), forKey: key(userId))
    }

    /// 退会した人の控えを消す（`AccountLocalData`）
    func removeData(for userId: String) { defaults.removeObject(forKey: key(userId)) }
}
