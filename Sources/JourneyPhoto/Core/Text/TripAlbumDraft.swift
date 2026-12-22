import Foundation

/// **旅の下書き**（案3「旅の自動下書き」・2026-12-11・板 15d と 15e）。
///
/// ホームの「まだ載せていない旅」（`DevelopTrips.candidate`・端末の写真から見つけた旅）を、場所ごとに分けて見せる。
/// 札は「京都の旅」「12月6日〜8日　42枚　5か所」と、写真4枚、多い場所の小さな札。押すと場所ごとの見直しの画面。
///
/// - **端末の中だけで済む。** 写真の日時と位置から分け、場所の名前は観光スポットの一覧（もう読んである索引）から引く。
///   サーバーへ送るのは、利用者が「載せる」を押して投稿の画面で送ったものだけ
/// - 場所は、観光スポットから `placeRadiusKm` 以内の写真を、いちばん近い観光スポットにまとめる。
///   どこにも当たらない写真は「そのほかの写真」に入れ、最後に置く（「か所」には数えない）
/// - 選ぶのは一度に `maxSelection` 枚まで（今の投稿の画面が一度に扱える数）。はじめは端末が選んだコマ（`DevelopTrips.frames`。
///   似た写真が読めたら、束から1枚ずつ・`TripReviewBoard.picks`・2026-12-22）。
///   板の「39枚を載せる」は、投稿が一度に10枚までなので、この数に合わせた（2026-12-11 判断）
/// - 「あとで」は一度だけ畳み、`laterDays` 日後にもう一度出す。2回目の「あとで」と × は、もう出さない
enum TripAlbumDraft {

    /// 観光スポットに写真をまとめる距離（km）
    static let placeRadiusKm = 0.8
    /// 「あとで」で畳む日数
    static let laterDays = 3
    /// 一度に載せられる枚数（投稿の画面と同じ）
    static var maxSelection: Int { UploadViewModel.maxSelection }

    struct Place: Identifiable, Equatable {
        /// 観光スポットの slug。「そのほかの写真」は nil
        let slug: String?
        let name: String
        /// 旅の並び（日時順）
        let shotIds: [String]

        var id: String { slug ?? "other" }
        var isNamed: Bool { slug != nil }
    }

    // MARK: - 場所ごとに分ける

    static func places(_ trip: LibraryTrip, spots: [OfficialSpot]) -> [Place] {
        // 旅の範囲の近くの観光スポットだけを見る（全件と比べない）
        let located = trip.shots.compactMap(\.coords)
        let near: [(spot: OfficialSpot, coords: Photo.Coords)]
        if let minLat = located.map(\.lat).min(), let maxLat = located.map(\.lat).max(),
           let minLng = located.map(\.lng).min(), let maxLng = located.map(\.lng).max() {
            let pad = 0.02   // 約2km
            near = spots.compactMap { spot in
                guard !spot.isDraft, let c = spot.coords,
                      c.lat >= minLat - pad, c.lat <= maxLat + pad, c.lng >= minLng - pad, c.lng <= maxLng + pad
                else { return nil }
                return (spot, c)
            }
        } else {
            near = []
        }

        var bySlug: [String: (spot: OfficialSpot, ids: [String])] = [:]
        var order: [String] = []
        var others: [String] = []
        for shot in trip.shots {
            guard let c = shot.coords, let best = nearest(to: c, in: near) else {
                others.append(shot.id)
                continue
            }
            let slug = best.slug
            if bySlug[slug] == nil {
                bySlug[slug] = (best, [])
                order.append(slug)
            }
            bySlug[slug]?.ids.append(shot.id)
        }
        var result = order.compactMap { slug in
            bySlug[slug].map { Place(slug: slug, name: $0.spot.name, shotIds: $0.ids) }
        }
        if !others.isEmpty {
            result.append(Place(slug: nil, name: L("そのほかの写真", "Other photos"), shotIds: others))
        }
        return result
    }

    /// `placeRadiusKm` 以内でいちばん近い観光スポット（同じ距離なら slug の順）
    private static func nearest(to c: Photo.Coords, in near: [(spot: OfficialSpot, coords: Photo.Coords)]) -> OfficialSpot? {
        var best: (spot: OfficialSpot, km: Double)?
        for candidate in near {
            let km = TravelDistance.kilometers(from: c, to: candidate.coords)
            guard km <= placeRadiusKm else { continue }
            if let current = best, current.km < km || (current.km == km && current.spot.slug <= candidate.spot.slug) {
                continue
            }
            best = (candidate.spot, km)
        }
        return best?.spot
    }

    // MARK: - 札の言葉

    /// 「12月6日〜8日」（同じ日なら「12月6日」、月をまたげば「12月30日〜1月2日」）。旅の土地の暦で数える
    static func dateRange(_ trip: LibraryTrip) -> String {
        if TodayDraft.isToday(trip) { return TodayDraft.dayLabel }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = trip.timeZone
        let a = calendar.dateComponents([.year, .month, .day], from: trip.start)
        let b = calendar.dateComponents([.year, .month, .day], from: trip.end)
        let (am, ad, bm, bd) = (a.month ?? 0, a.day ?? 0, b.month ?? 0, b.day ?? 0)
        if a == b { return L("\(am)月\(ad)日", "\(monthName(am)) \(ad)") }
        if am == bm && a.year == b.year { return L("\(am)月\(ad)日〜\(bd)日", "\(monthName(am)) \(ad) to \(bd)") }
        return L("\(am)月\(ad)日〜\(bm)月\(bd)日", "\(monthName(am)) \(ad) to \(monthName(bm)) \(bd)")
    }

    /// 「12月6日〜8日　42枚　5か所」（観光スポットに当たらなければ「か所」は言わない）
    static func summary(_ trip: LibraryTrip, places: [Place]) -> String {
        var line = dateRange(trip) + L("　\(trip.shots.count)枚", trip.shots.count == 1 ? ", 1 photo" : ", \(trip.shots.count) photos")
        let named = places.filter(\.isNamed).count
        if named > 0 { line += L("　\(named)か所", named == 1 ? ", 1 place" : ", \(named) places") }
        return line
    }

    /// 多い場所の小さな札（多い順に2つと「ほか3か所」）
    static func chips(_ places: [Place], limit: Int = 2) -> [String] {
        let named = places.filter(\.isNamed).sorted { a, b in
            a.shotIds.count != b.shotIds.count ? a.shotIds.count > b.shotIds.count : a.name < b.name
        }
        var chips = named.prefix(limit).map { "\($0.name) \($0.shotIds.count)" }
        let rest = named.count - limit
        if rest > 0 { chips.append(L("ほか\(rest)か所", rest == 1 ? "1 more place" : "\(rest) more places")) }
        return chips
    }

    /// 見直しの画面の題の下「12月6日〜8日、場所ごと」
    static func reviewSubtitle(_ trip: LibraryTrip) -> String {
        dateRange(trip) + L("、場所ごと", ", by place")
    }

    // MARK: - 選ぶ

    /// はじめに選んでおく写真（端末が選んだコマ・日ごとにばらける）
    static func initialSelection(_ trip: LibraryTrip) -> Set<String> {
        Set(DevelopTrips.frames(of: trip).prefix(maxSelection))
    }

    /// 写真を押した。選んでいれば外す。選んでいなければ足す（上限を越えるときは足さず `refused`）
    static func toggle(_ id: String, in selected: Set<String>) -> (selected: Set<String>, refused: Bool) {
        var next = selected
        if next.remove(id) != nil { return (next, false) }
        guard next.count < maxSelection else { return (selected, true) }
        next.insert(id)
        return (next, false)
    }

    /// 載せる順（旅の並び＝日時順）
    static func uploadOrder(_ trip: LibraryTrip, selected: Set<String>) -> [String] {
        trip.shots.map(\.id).filter(selected.contains)
    }

    /// 見直しの画面の下の一言
    static func footer(selected: Int, refused: Bool, hasStacks: Bool = false) -> String {
        if refused || selected >= maxSelection {
            return L("一度に載せられるのは\(maxSelection)枚までです", "You can post up to \(maxSelection) at a time")
        }
        if hasStacks {
            return L("重なった写真を押すと、大きく見くらべて替えられます", "Tap stacked photos to compare them and switch")
        }
        return L("写真を押すと、載せるか外すかを切り替えます", "Tap a photo to add or remove it")
    }

    /// 「10枚を載せる」
    static func postTitle(_ count: Int) -> String {
        L("\(count)枚を載せる", count == 1 ? "Post 1 photo" : "Post \(count) photos")
    }

    /// 写真を選び終えるまでのボタンの字（枚数を出すと、出したあとで数が替わる）
    static var postTitleWhileChoosing: String { L("写真を選んでいます", "Choosing photos") }

    /// 見直しの写真の上の一言（「42枚から10枚を選びました」。似た写真の束があれば、まとめたことも言う）
    static func pickedLine(total: Int, picked: Int, hasStacks: Bool) -> String {
        let line = picked == total
            ? L("\(total)枚すべてを選びました", "Picked all \(Plural.count(total, "photo"))")
            : L("\(total)枚から\(picked)枚を選びました", "Picked \(picked) of \(Plural.count(total, "photo"))")
        return hasStacks ? line + L("。似た写真は重ねてあります", ". Similar photos are stacked") : line
    }

    // MARK: - 似た写真の束（`SimilarShots`・2026-12-22）

    /// 束の左下の札「4枚」。何枚も選んでいれば「4枚から2枚」
    static func stackBadge(count: Int, selected: Int) -> String {
        guard selected > 1 else { return L("\(count)枚", "\(count)") }
        return L("\(count)枚から\(selected)枚", "\(selected) of \(count)")
    }

    /// 見くらべる画面の題
    static func compareTitle(_ count: Int) -> String {
        L("似た写真 \(count)枚", Plural.count(count, "similar photo"))
    }

    /// 見くらべる画面の「4枚中2枚目」
    static func comparePosition(_ index: Int, of count: Int) -> String {
        L("\(count)枚中\(index + 1)枚目", "\(index + 1) of \(count)")
    }

    static var compareLabel: String { L("似た写真を見くらべる", "Compare similar photos") }
    static var useThisPhoto: String { L("この写真にする", "Use this photo") }
    static var pickSeveral: String { L("この束から何枚も選ぶ", "Pick several from this stack") }
    /// 何枚も選ぶときに「4枚中2枚目」に続ける一言
    static var severalHint: String { L("、写真を押すと印が付きます", ". Tap a photo to mark it") }
    static var postLabel: String { L("載せる", "Post") }
    static var skipLabel: String { L("載せない", "Don't post") }

    /// 何枚も選ぶときの、終えるボタン
    static func pickedSeveralTitle(_ count: Int) -> String {
        count == 0 ? L("この束からは載せない", "Post none of these")
                   : L("この\(count)枚にする", "Use \(Plural.count(count, "photo"))")
    }

    /// 見くらべる画面で、上限のためにもう足せないときの一言
    static var fullInCompare: String {
        L("一度に載せられるのは\(maxSelection)枚までです。ほかの写真を外すと選べます",
          "You can post up to \(maxSelection) at a time. Remove another photo to add this one")
    }

    static var eyebrow: String { L("旅の下書きができました", "YOUR TRIP DRAFT IS READY") }
    static var eyebrowSpoken: String { L("旅の下書きができました", "Your trip draft is ready") }
    /// 札の眉。今日撮った写真の一冊なら「今日撮った写真」（`TodayDraft`・2026-12-21）
    static func eyebrow(for trip: LibraryTrip) -> String { TodayDraft.isToday(trip) ? TodayDraft.eyebrow : eyebrow }
    static func eyebrowSpoken(for trip: LibraryTrip) -> String {
        TodayDraft.isToday(trip) ? TodayDraft.eyebrowSpoken : eyebrowSpoken
    }
    static var footnote: String { L("写真の日付と場所から、この iPhone の中でまとめました", "Put together on this iPhone from your photos' dates and places") }

    private static func monthName(_ month: Int) -> String {
        let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return (1...12).contains(month) ? names[month - 1] : "\(month)"
    }
}
