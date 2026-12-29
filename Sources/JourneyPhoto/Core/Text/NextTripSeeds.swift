import Foundation

/// **次の旅の種**（2026-12-14・デザインの頁23の案5・owner「3つとも作る」）。
///
/// 自分の旅の一冊の終わりに、次の旅につながる場所を3つまで並べ、そこから旅行プランを作り始められるようにする。
/// 種は2種類だけ。**どちらも手元の記録と写真の数から言えることだけ**（作り話をしない・AI は使わない・費用 0 円）。
///
/// 1. **行けなかった場所**: この旅と日付の重なる旅行プランにあって、一冊のどの写真も近くで撮っていない場所
///    （撮影スポットに結ばれた写真か、座標が `PhotoTrip.nearbySpotMaxKm` 以内の写真が無い）。座標の分からない場所は
///    行ったかどうか言えないので入れない
/// 2. **季節を変えてまた行く場所**: 一冊で行った観光スポットのうち、みんなの写真がいちばん多い月が、この旅と別の季節で、
///    旅の月の写真が少なめ（`VisitMonths.Summary.isQuiet`）な所
///
/// 画面は `Features/Trips/NextTripSeedsSection.swift`。通信は画面が既存の口で読んだもの（旅行プラン・索引・公開の写真・結びの表）
enum NextTripSeeds {

    /// 並べる種の数（模型と同じ3つ）
    static let maximum = 3

    struct Seed: Equatable, Identifiable {
        enum Kind: Equatable {
            /// 旅行プランにあって行けなかった
            case missed
            /// みんなの写真がいちばん多い月（1〜12）
            case season(month: Int)
        }

        let kind: Kind
        let place: TripDraft.Place
        /// 札の絵（観光スポットの写真、撮影地ならその撮影地のいちばん押された1枚）。無ければ nil（印を出す）
        let image: URL?

        var id: String { place.id }
        var name: String { place.name }

        /// 札の2行目（なぜ次の旅に向くか）
        var why: String {
            switch kind {
            case .missed:
                return L("旅行プランにあって、行けなかった場所", "On your trip plan, but you didn't make it")
            case .season(let month):
                return L("みんなの写真は\(month)月がいちばん多い場所です",
                         "Most people's photos here are from \(TakenDay.monthName(month))")
            }
        }

        /// 右上の季節の札（行けなかった場所は、この旅と同じ季節）
        func seasonLabel(tripMonth: Int) -> String? {
            switch kind {
            case .missed: return label(ofMonth: tripMonth)
            case .season(let month): return label(ofMonth: month)
            }
        }

        private func label(ofMonth month: Int) -> String? {
            SpotBodyText.seasonLabel(SpotBodyText.season(ofMonth: month, latitude: place.coords?.lat))
        }
    }

    // MARK: - 旅行プランと一冊

    /// この一冊と日付の重なる旅行プラン（重なる日がいちばん多いもの、同じなら出発の遅い方）。
    /// `TripPlanText.book(for:in:)` の逆向き。日付の無いプランは数えない
    static func plan(for book: TripBook.Trip, in plans: [TripPlan]) -> TripPlan? {
        let lo = TripPlanText.ymd(pickedIn: book.timeZone, book.start)
        let hi = TripPlanText.ymd(pickedIn: book.timeZone, book.end)
        func overlap(_ plan: TripPlan) -> Int {
            guard let s = plan.startDate ?? plan.endDate, let e = plan.endDate ?? plan.startDate, s <= e,
                  let from = TripPlanText.date(fromYMD: max(s, lo)), let to = TripPlanText.date(fromYMD: min(e, hi)),
                  to >= from else { return 0 }
            return Int((to.timeIntervalSince(from) / 86_400).rounded()) + 1
        }
        return plans.filter { overlap($0) > 0 }
            .max { (overlap($0), $0.startDate ?? "") < (overlap($1), $1.startDate ?? "") }
    }

    /// 旅の月（1〜12）。一冊の始まりの日の、旅の時刻帯での月
    static func tripMonth(_ book: TripBook.Trip) -> Int {
        TakenDay.ymd(TripPlanText.ymd(pickedIn: book.timeZone, book.start))?.1 ?? 1
    }

    // MARK: - 種を選ぶ

    /// 種を選ぶ。行けなかった場所を先に（プランの並びのまま）、次に季節を変えてまた行く場所（一冊で行った順）。
    /// 同じ場所は1回だけ。合わせて `maximum` まで
    /// - Parameters:
    ///   - feed: 公開の写真（季節の数と撮影地の絵に使う。ブロック・消した写真は呼ぶ側で落とす）
    ///   - today: 今日（月が並んだときに先に来る月を選ぶ・`VisitMonths.summary`）
    static func seeds(book: TripBook.Trip, plan: TripPlan?, index: [OfficialSpot], places: [DerivedSpot.Place],
                      feed: [Photo], links: SpotPhotoLinks, today: (year: Int, month: Int, day: Int)) -> [Seed] {
        var out: [Seed] = []
        var seen = Set<String>()
        func add(_ seed: Seed) {
            guard out.count < maximum, seen.insert(seed.id).inserted else { return }
            out.append(seed)
        }
        let visitedSpots = Set(book.photos.compactMap { links.spotId(for: $0) })
        let shotAt = book.photos.compactMap(\.coords)

        // 1. 行けなかった場所
        for item in plan?.days.flatMap(\.items) ?? [] {
            let place = TripDraft.place(for: item, index: index, places: places)
            guard missed(place, visitedSpots: visitedSpots, shotAt: shotAt) else { continue }
            add(Seed(kind: .missed, place: place, image: image(for: item, index: index, places: places)))
        }

        // 2. 季節を変えてまた行く場所
        let month = tripMonth(book)
        var spotOrder: [String] = []
        for photo in book.photos {
            if let id = links.spotId(for: photo), !spotOrder.contains(id) { spotOrder.append(id) }
        }
        for spotId in spotOrder where out.count < maximum {
            guard let spot = index.first(where: { $0.spotId == spotId }), !spot.isDraft,
                  let summary = VisitMonths.summary(of: SpotPhotoLinks.photos(feed, linkedTo: spotId, links: links),
                                                    today: today),
                  SpotBodyText.season(ofMonth: summary.best) != SpotBodyText.season(ofMonth: month),
                  summary.isQuiet(month) else { continue }
            add(Seed(kind: .season(month: summary.best), place: TripDraft.place(spot: spot), image: spot.image?.value?.smallURL))
        }
        return out
    }

    /// 行けなかったか。観光スポットは結ばれた写真が1枚でもあれば行った。座標があれば、近くで撮った写真が無いこと。
    /// 座標の分からない場所は、行ったかどうか言えないので false（種にしない）
    static func missed(_ place: TripDraft.Place, visitedSpots: Set<String>, shotAt: [Photo.Coords]) -> Bool {
        if case .spot(let spotId, _) = place.item, visitedSpots.contains(spotId) { return false }
        guard let coords = place.coords else { return false }
        return !shotAt.contains { TripAICandidates.km($0, coords) <= PhotoTrip.nearbySpotMaxKm }
    }

    private static func image(for item: TripItem, index: [OfficialSpot], places: [DerivedSpot.Place]) -> URL? {
        switch item {
        case .spot(let spotId, _):
            return index.first { $0.spotId == spotId }?.image?.value?.smallURL
        case .location(let slug, _):
            return places.first { $0.slug == slug }?.cover?.gridImageURL
        }
    }

    // MARK: - 下書き

    /// シートで選ぶ下書き（2つまで）
    struct Draft: Equatable, Identifiable {
        enum Kind: Equatable { case missed, season }
        let kind: Kind
        let name: String
        /// 出発日（`YYYY-MM-DD`・土曜）
        let start: String?
        let places: [TripDraft.Place]

        var id: String { name }

        /// 添え書き（「2027年1月16日（土）から。兼六園」）
        func note(now: Date) -> String {
            let names = places.map(\.name).joined(separator: L("、", ", "))
            guard let label = NextTripSeeds.startLabel(start, now: now) else { return names }
            return L("\(label)から。\(names)", "From \(label). \(names)")
        }
    }

    /// 種から下書きを作る。行けなかった場所はまとめて1つ（この旅と同じ月の週末から）、
    /// 季節の場所はいちばん上の1か所で1つ（その月の週末から）
    static func drafts(_ seeds: [Seed], tripMonth: Int, today: (year: Int, month: Int, day: Int)) -> [Draft] {
        var out: [Draft] = []
        let missed = seeds.filter { $0.kind == .missed }.map(\.place)
        if !missed.isEmpty {
            out.append(Draft(kind: .missed, name: L("行けなかった場所をまわる", "Places you missed"),
                             start: VisitMonths.suggestedStart(month: tripMonth, today: today), places: missed))
        }
        if let first = seeds.first(where: { if case .season = $0.kind { return true } else { return false } }),
           case .season(let month) = first.kind {
            out.append(Draft(kind: .season, name: L("\(month)月の\(first.name)", "\(first.name) in \(TakenDay.monthName(month))"),
                             start: VisitMonths.suggestedStart(month: month, today: today), places: [first.place]))
        }
        return out
    }

    /// 「1月16日（土）」（今年でなければ年も）。出発日は土曜だけ（`VisitMonths.suggestedStart`）
    static func startLabel(_ start: String?, now: Date) -> String? {
        guard let (y, m, d) = TakenDay.ymd(start) else { return nil }
        let day = TakenDay.label(year: y, month: m, day: d, now: now)
        return L("\(day)（土）", "Sat, \(day)")
    }

    // MARK: - 言葉

    static var eyebrow: String { L("次の旅の種", "Ideas for your next trip") }
    static var makeTitle: String { L("次の旅行プランの下書きを作る", "Start a draft for your next trip") }
    static var sheetTitle: String { L("どの下書きを作りますか？", "Which draft should we start?") }
    static var sheetNote: String {
        L("日にちと場所は、あとで旅行プランの中で変えられます", "You can change the dates and places later in the trip plan.")
    }
    static var sheetButton: String { L("下書きを作る", "Start the draft") }

    /// 作ったあとの1行（「旅行プラン「冬の金沢」を作りました」）
    static func madeLine(_ title: String) -> String {
        L("旅行プラン「\(title)」を作りました", "Created “\(title)”")
    }
}
