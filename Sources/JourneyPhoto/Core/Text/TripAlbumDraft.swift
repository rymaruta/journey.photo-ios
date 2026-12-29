import Foundation

/// **旅の下書き**（案3「旅の自動下書き」・2026-12-11・板 15d と 15e）。
///
/// ホームの「まだ載せていない旅」（`DevelopTrips.candidate`・端末の写真から見つけた旅）を、場所ごとに分けて見せる。
/// 札は「京都の旅」「12月6日〜8日　10枚」と、選んだ写真（2026-12-28 の絵）。押すと場所ごとの見直しの画面。
///
/// - **端末の中だけで済む。** 写真の日時と位置から分け、場所の名前は観光スポットの一覧（もう読んである索引）から引く。
///   サーバーへ送るのは、利用者が「載せる」を押して投稿の画面で送ったものだけ
/// - 場所は、観光スポットから `placeRadiusKm` 以内の写真を、いちばん近い観光スポットにまとめる。
///   どこにも当たらない写真は「そのほかの写真」に入れ、最後に置く（「か所」には数えない）
/// - 選ぶのは一度に `maxSelection` 枚まで（今の投稿の画面が一度に扱える数）。はじめは端末が選んだコマ（`DevelopTrips.frames`。
///   似た写真が読めたら、束から1枚ずつ・`TripReviewBoard.picks`・2026-12-22）。
///   板の「39枚を載せる」は、投稿が一度に10枚までなので、この数に合わせた（2026-12-11 判断）
/// - ホームの札の × は、ホームから下ろすだけ（投稿の入口の「旅の下書き」には残る・2026-12-29）
enum TripAlbumDraft {

    /// 観光スポットに写真をまとめる距離（km）
    static let placeRadiusKm = 0.8
    /// 一度に載せられる枚数（投稿の画面と同じ）
    static var maxSelection: Int { UploadViewModel.maxSelection }

    struct Place: Identifiable, Equatable {
        /// 観光スポットの slug。「そのほかの写真」は nil
        let slug: String?
        let name: String
        /// 旅の並び（日時順）
        let shotIds: [String]
        /// 投稿に付ける観光スポット（見直しの画面からそのまま投稿に渡し、地名を引き直さない・2026-12-28）
        var spot: UploadSpotTarget? = nil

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
            bySlug[slug].map { Place(slug: slug, name: $0.spot.name, shotIds: $0.ids, spot: UploadSpotTarget($0.spot)) }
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

    // MARK: - 旅の名前（2026-12-28 owner「いちばん面倒なのは場所や題名や文」）

    /// はじめに入れておく旅の名前（「宮城の2泊3日」「宮城の日帰り」）。県が分からなければ引いた地名（「パリの3泊4日」）、
    /// どちらも無ければ期間。今日の写真とグループは、旅ではないので今までの題のまま
    static func defaultName(_ trip: LibraryTrip, prefecture: String?, place: String?) -> String {
        let old = DeviceTrips.tripTitle(of: trip, name: place)
        guard !TodayDraft.isToday(trip), !GroupPhotoShare.isGroup(trip) else { return old }
        let known = prefecture.map(PrefectureResolver.shortName) ?? place?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !known.isEmpty else { return old }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = trip.timeZone
        let nights = calendar.dateComponents([.day], from: calendar.startOfDay(for: trip.start),
                                             to: calendar.startOfDay(for: trip.end)).day ?? 0
        let english = prefecture.flatMap { RegionList.prefectures.firstIndex(of: $0) }
            .map { ShareCardMap.englishPrefectures[$0] } ?? known
        guard nights > 0 else { return L("\(known)の日帰り", "Day trip to \(english)") }
        return L("\(known)の\(nights)泊\(nights + 1)日", "\(nights + 1) days in \(english)")
    }

    /// 旅でいちばん写真の多い県。観光スポットに当たった写真の県を数え、1枚も当たらなければ旅の真ん中にいちばん近い
    /// 観光スポットの県（行った県マップと同じ決まり）。海外なら nil
    static func prefecture(_ trip: LibraryTrip, places: [Place], spots: [OfficialSpot]) -> String? {
        let bySlug = Dictionary(spots.compactMap { spot in spot.japanPrefecture.map { (spot.slug, $0) } },
                                uniquingKeysWith: { a, _ in a })
        var counts: [String: Int] = [:]
        for place in places {
            guard let slug = place.slug, let prefecture = bySlug[slug] else { continue }
            counts[prefecture, default: 0] += place.shotIds.count
        }
        if let best = counts.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) { return best.key }
        return trip.center.flatMap { PrefectureResolver(spots: spots).nearestPrefecture(to: $0) }
    }

    // MARK: - 場所の分からない写真（2026-12-28）

    /// 位置の無い写真の組。前後に撮った写真の場所（`guess`）が同じものを1つにまとめ、答えるのを1回で済ませる
    struct LostGroup: Identifiable, Equatable {
        /// 「たぶん 〇〇の近く」。前後90分に、場所の分かる写真が無ければ nil
        let guess: UploadSpotTarget?
        /// 日時順
        let shotIds: [String]
        var id: String { guess?.spotId ?? "unknown" }
    }

    /// 位置の無い写真を、いちばん近い時刻に撮った「場所の分かる写真」の観光スポットで分ける。
    /// **ここでは付けない。** 付けるのは「ここにする」を押した人だけ
    static func lostGroups(_ trip: LibraryTrip, places: [Place]) -> [LostGroup] {
        let lost = trip.shots.filter { $0.coords == nil }
        guard !lost.isEmpty else { return [] }
        var spotOf: [String: UploadSpotTarget] = [:]
        for place in places {
            guard let spot = place.spot else { continue }
            for id in place.shotIds { spotOf[id] = spot }
        }
        // 位置のある写真を日時順に。近い時刻の1枚は、間に入る所の前と後ろだけを見れば決まる
        let known = trip.locatedShots.sorted { $0.date < $1.date }
        var order: [String] = []
        var groups: [String: (guess: UploadSpotTarget?, ids: [String])] = [:]
        for shot in lost {
            var low = 0
            var high = known.count
            while low < high {
                let middle = (low + high) / 2
                if known[middle].date < shot.date { low = middle + 1 } else { high = middle }
            }
            let near = [low - 1, low].filter(known.indices.contains).map { known[$0] }
                .filter { abs($0.date.timeIntervalSince(shot.date)) <= PhotoPlaceHints.timeWindow }
                .min { abs($0.date.timeIntervalSince(shot.date)) < abs($1.date.timeIntervalSince(shot.date)) }
            let guess = near.flatMap { spotOf[$0.id] }
            let key = guess?.spotId ?? ""
            if groups[key] == nil {
                groups[key] = (guess, [])
                order.append(key)
            }
            groups[key]?.ids.append(shot.id)
        }
        // 見当の付いた組を先に
        return (order.filter { !$0.isEmpty } + order.filter(\.isEmpty)).compactMap { key in
            groups[key].map { LostGroup(guess: $0.guess, shotIds: $0.ids) }
        }
    }

    // MARK: - 見直しからそのまま投稿するときの言葉（2026-12-28）

    /// 「6枚を投稿」
    static func postNowTitle(_ count: Int) -> String {
        L("\(count)枚を投稿", count == 1 ? "Post 1 photo" : "Post \(count) photos")
    }

    static var lostTitle: String { L("場所が分からない写真", "Photos without a place") }
    static func guessLine(_ name: String) -> String { L("たぶん \(name)の近く", "Probably near \(name)") }
    static var guessReason: String { L("前後に撮った写真から", "From the photos taken around it") }
    static var noGuessLine: String { L("位置の記録がありません", "No location was saved") }
    static var noGuessReason: String { L("撮影地なしでも投稿できます", "You can post without a place") }
    /// 絵は「この場所にする」だが、「この場所」は画面で使わないと決めた呼び名（`PlaceTermWordingTests`）
    static var useThisPlace: String { L("ここにする", "Use this place") }
    static var choosePlace: String { L("場所を選ぶ", "Choose a place") }
    static var otherPlace: String { L("ほかの場所", "Another place") }
    static var otherPlaceNote: String {
        L("選んだ場所を、この写真の撮影地にします", "The place you pick is added to these photos")
    }
    static var undoPlace: String { L("外す", "Remove") }
    static func wordPrompt(_ trip: LibraryTrip) -> String {
        TodayDraft.isToday(trip) ? L("ひとこと（なくてもよい）", "A few words (optional)")
                                 : L("旅のひとこと（なくてもよい）", "A few words about the trip (optional)")
    }
    /// 「地図に位置を載せる」がオフの人への一言（束の場所は写真の位置から出したものなので、付けずに送る）
    static var placesOffNote: String {
        L("「地図に位置を載せる」がオフなので、撮影地は付けずに投稿します",
          "Places won't be added because \u{201C}Put the location on the map\u{201D} is off")
    }
    /// 観光スポットに当たらない写真（「そのほかの写真」）に付くものの断り。何が付くかは、この画面のほかの所に出ない
    static var townsNote: String {
        L("そのほかの写真には、撮った町の名前とおおよその位置が付きます",
          "Other photos get the name of the town and a rough location")
    }
    static var nearHomeNote: String {
        L("家の近くで撮ったそのほかの写真には、撮影地を付けません", "Other photos taken near home are posted without a place")
    }
    static var onePhotoAtATime: String { L("1枚ずつ直す", "Edit one by one") }
    /// 何枚か読めなかった。読めなかった写真は外してあるので、もう一度押せば残りを投稿できる
    static func droppedLine(_ count: Int) -> String {
        L("\(count)枚は読み込めなかったので外しました。残りの写真は投稿できます",
          "\(Plural.count(count, "photo")) couldn't be loaded and was taken out. You can post the rest")
    }

    /// 選んだ写真が、もう送っている途中か、投稿の下書きに入っている
    static func heldLine(_ count: Int) -> String {
        L("\(count)枚は投稿中か下書きにあるので外しました",
          "\(Plural.count(count, "photo")) already in a post or draft, so taken out")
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

    /// ホームの旅の札の2行目「12月26日〜28日　6枚」。**旅の全部の枚数ではなく、選んである枚数**（決まるまでは日付だけ）
    static func cardLine(_ trip: LibraryTrip, picked: Int?) -> String {
        guard let picked else { return dateRange(trip) }
        return dateRange(trip) + L("　\(picked)枚", ", " + Plural.count(picked, "photo"))
    }

    /// 今日の札の「今日　8枚　2か所」（観光スポットに当たらなければ「か所」は言わない）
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

    /// ホームの札の ×。うっかり押しても、投稿の入口から載せられる
    static var closeLabel: String { L("ホームには出さない", "Hide from Home") }
    static var closeHint: String {
        L("投稿の画面の「旅の下書き」には残ります", "It stays under trip drafts on the Post screen")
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

    static var footnote: String { L("写真の日付と場所から、この iPhone の中でまとめました", "Put together on this iPhone from your photos' dates and places") }

    private static func monthName(_ month: Int) -> String {
        let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return (1...12).contains(month) ? names[month - 1] : "\(month)"
    }
}
