import Foundation

/// **ほかの人の旅を、同じ順で旅行プランにする**（2026-12-22・案の頁「旅の一冊」）。
///
/// 写すのは**場所と順番だけ**。写真、題、説明の文は写さない（人の写真と文は、その人のもの）。
///
/// - 使うのは**みんなに公開された写真**だけ（`PhotoTrip.isPublic`）。フォロワーなどの写真、非公開の写真から場所を拾わない。
///   ブロックや通報の分は、渡す前に `ModerationSnapshot.visible` で落とす
/// - 場所は、写真の観光スポット（本人が選んだ `spotId`、無ければ自動の結び）→ 撮影地の文字の順で決める
/// - 日の分け方と日の中の順は一冊のまま（`TripBook.days`）。ふだんの作る流れ（`TripDraft.plan`）は近い順に並べ直すので通さない
/// - 同じ日に続けて同じ場所は1つにする。間に別の場所をはさんだとき（朝と夕方に同じ港、など）は残す
///
/// 画面を持たない層なので値で試験する（`TripRouteCopyTests`）
enum TripRouteCopy {

    /// 写し取った旅の道順
    struct Route: Equatable, Sendable {
        /// 題に使う場所の名前（「しまなみ海道」）。無ければ空
        let place: String
        /// 日ごとの場所。**写真の無い日は空の日**（日の数は一冊と同じ）
        let days: [[TripDraft.Place]]
        /// 場所が分からず入れられなかった写真の枚数
        let unplacedPhotos: Int
        /// 上限（`TripPicker.pickMax`）で切ったか
        let isCut: Bool

        var stops: [TripDraft.Place] { days.flatMap { $0 } }
        var isEmpty: Bool { days.allSatisfy(\.isEmpty) }
    }

    // MARK: - 作る

    /// 一冊から道順を作る。`photos` は見せてよい写真（`ModerationSnapshot.visible` のあと）
    static func route(of trip: TripBook.Trip, photos: [Photo], index: [OfficialSpot], aliases: [String: [String]],
                      links: SpotPhotoLinks) -> Route {
        let usable = photos.filter(PhotoTrip.isPublic)
        let book = TripBook.Trip(id: trip.id, place: trip.place, start: trip.start, end: trip.end,
                                 photos: usable, timeZone: trip.timeZone)
        let names = DMTripPlaces.NameTable(index, aliases: aliases)
        let spots = Dictionary(index.filter { !$0.isDraft }.map { ($0.spotId, $0) }, uniquingKeysWith: { first, _ in first })

        var days = [[TripDraft.Place]](repeating: [], count: max(1, trip.days))
        var unplaced = 0
        var count = 0
        var isCut = false
        for day in TripBook.days(of: book) {
            let at = max(0, day.number - 1)
            while days.count <= at { days.append([]) }
            for photo in day.photos {
                guard let place = place(of: photo, spots: spots, names: names, links: links) else {
                    unplaced += 1
                    continue
                }
                guard days[at].last?.id != place.id else { continue }
                guard count < TripPicker.pickMax else {
                    isCut = true
                    continue
                }
                days[at].append(place)
                count += 1
            }
        }
        return Route(place: LocationMatch.display(TripBook.mainPlace(of: usable)),
                     days: fitted(days, to: min(days.count, TripPlanService.daysMax)),
                     unplacedPhotos: unplaced, isCut: isCut)
    }

    /// 写真1枚の場所。観光スポット → 撮影地の文字。どちらも無ければ nil
    private static func place(of photo: Photo, spots: [String: OfficialSpot], names: DMTripPlaces.NameTable,
                              links: SpotPhotoLinks) -> TripDraft.Place? {
        if let id = links.spotId(for: photo), let spot = spots[id] { return TripDraft.place(spot: spot) }
        guard let raw = locationText(photo) else { return nil }
        return DMTripPlaces.place(forLocation: raw, coords: photo.coords, names: names)
    }

    /// プランに置ける撮影地の文字（スラッグの空な「---」などは置けない）
    private static func locationText(_ photo: Photo) -> String? {
        let raw = (photo.location ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty || LocationSlug.make(raw).isEmpty ? nil : raw
    }

    /// 台帳を読まなくても、置ける場所が1つはあると分かるか（撮影地の文字のある公開の写真がある）。
    /// 一冊を開いた瞬間からボタンを出せるように、先にこれで決める（後から出て下の帯が跳ねない）
    static func hasNamedPlace(_ photos: [Photo]) -> Bool {
        photos.contains { PhotoTrip.isPublic($0) && locationText($0) != nil }
    }

    // MARK: - 日の数に合わせる

    /// **順番を保ったまま**日の数を合わせる。
    ///
    /// - 日が余れば、後ろに空の日を足す
    /// - 日が足りなければ、隣り合う日のうち合わせて一番少ない2日を1日にまとめていく（一冊の日の分け方をできるだけ残す）
    /// - 1日の上限（`TripPlanService.itemsPerDayMax`）を越えるまとめ方しか無ければ、続きの場所を上限までの数で均して切る。
    ///   それでも `target` 日に収まらなければ日を増やす（サーバーは越えた分を黙って切り捨てるので、場所を落とさない）
    static func fitted(_ days: [[TripDraft.Place]], to target: Int) -> [[TripDraft.Place]] {
        let wanted = max(1, target)
        let cap = TripPlanService.itemsPerDayMax
        // 1日で上限を越える日（同じ所を何度も行き来した日）は、先に分けておく
        var out = days.flatMap { $0.count <= cap ? [$0] : evenly($0, days: 1, cap: cap) }
        while out.count < wanted { out.append([]) }
        func load(_ at: Int) -> Int { out[at].count + out[at + 1].count }
        while out.count > wanted {
            let pairs = out.indices.dropLast().filter { load($0) <= cap }
            guard let at = pairs.min(by: { load($0) < load($1) }) else {
                return evenly(out.flatMap { $0 }, days: wanted, cap: cap)
            }
            // つなぎ目で同じ場所が続いたら1つにする
            let next = out.remove(at: at + 1)
            let repeats = next.first.map { $0.id == out[at].last?.id } ?? false
            out[at].append(contentsOf: next.dropFirst(repeats ? 1 : 0))
        }
        return out
    }

    /// 並びを保って均して切る（1日 `cap` まで）
    private static func evenly(_ stops: [TripDraft.Place], days wanted: Int, cap: Int) -> [[TripDraft.Place]] {
        let count = max(wanted, (stops.count + cap - 1) / cap)
        var out: [[TripDraft.Place]] = []
        var start = 0
        for i in 0..<count {
            let size = stops.count / count + (i < stops.count % count ? 1 : 0)
            out.append(Array(stops[start..<(start + size)]))
            start += size
        }
        return out
    }

    /// 下書きに出す日ごとの並び。行き先の段で外した場所は抜き、足した場所は最後の日の後ろへ
    static func plan(_ days: [[TripDraft.Place]], picked: [TripDraft.Place], dayCount: Int?) -> [[TripDraft.Place]] {
        let kept = Set(picked.map(\.id))
        let known = Set(days.flatMap { $0.map(\.id) })
        // 間の場所を外して同じ場所が続いたら1つにする
        let left = days.map { day in
            day.filter { kept.contains($0.id) }.reduce(into: [TripDraft.Place]()) { row, place in
                if row.last?.id != place.id { row.append(place) }
            }
        }
        var out = fitted(left, to: dayCount ?? days.count)
        for extra in picked where !known.contains(extra.id) {
            // 最後の日がいっぱいなら、空きのある後ろの日へ
            let at = out.lastIndex { $0.count < TripPlanService.itemsPerDayMax } ?? out.count - 1
            out[at].append(extra)
        }
        return out
    }

    /// 下書きで出している `item` 番目を外した、元の日の分け方。出している並び（日の数に合わせてまとめたもの）で
    /// 元を置き換えない——日の数を戻したときに、日の分け方が消えてしまう。
    /// つなぎ目で1つにまとまった同じ場所は、まとめた分を全部外す
    static func removing(day: Int, item: Int, shown: [[TripDraft.Place]], from days: [[TripDraft.Place]]) -> [[TripDraft.Place]] {
        let known = Set(days.flatMap { $0.map(\.id) })
        // 足した場所は元に無いので、並びを突き合わせる前に抜く
        var ids: [String] = []
        var target: Int?
        for (d, row) in shown.enumerated() {
            for (i, place) in row.enumerated() where known.contains(place.id) {
                if d == day, i == item { target = ids.count }
                ids.append(place.id)
            }
        }
        guard let target else { return days }
        var at = 0
        return days.map { row in
            row.filter { place in
                if at < ids.count, ids[at] == place.id {
                    at += 1
                    return at - 1 != target
                }
                // 前と同じ場所（まとめた分）か、行き先の段で外してある場所
                return !(at > 0 && ids[at - 1] == place.id && at - 1 == target)
            }
        }
    }

    // MARK: - 日付

    /// 暦を押したとき。**出発を押すと、帰着は一冊と同じ日の数で入る**（`suggested` が真の間は、入れたのはこちら）。
    /// 続けて後ろの日を押すと、そこが帰着になる（ふだんの暦と同じ押し方）。両方を自分で決めた後に押すと、出発から選び直す
    static func tap(start: String?, end: String?, suggested: Bool, day: String,
                    dayCount: Int) -> (start: String?, end: String?, suggested: Bool) {
        if suggested, let start, day > start { return (start, day, false) }
        return (day, lastDay(from: day, dayCount: dayCount) ?? day, true)
    }

    /// 出発から数えて `dayCount` 日目の日
    static func lastDay(from start: String, dayCount: Int) -> String? {
        guard let date = TripPlanText.date(fromYMD: start),
              let last = TripPlanText.calendar.date(byAdding: .day, value: max(1, dayCount) - 1, to: date) else { return nil }
        return TripPlanText.ymd(last)
    }

    // MARK: - 言葉

    /// 一冊の下のボタン
    static var buttonTitle: String { L("同じ順で旅行プランにする", "Plan a trip in this order") }

    /// 題の案（「しまなみ海道の3日」「日帰りの旅」）。相手の付けた題は使わない
    static func title(place: String, dayCount: Int) -> String {
        guard !place.isEmpty else {
            return dayCount <= 1 ? L("日帰りの旅", "Day trip") : L("\(dayCount)日の旅", "\(dayCount)-day trip")
        }
        return dayCount <= 1 ? L("\(place)の日帰り旅", "A day in \(place)")
            : L("\(place)の\(dayCount)日", "\(dayCount) days in \(place)")
    }

    /// 日付の段で、まだ選んでいないときの1行
    static func pickHint(dayCount: Int) -> String {
        dayCount <= 1 ? L("出発の日を押してください", "Tap the day you leave.")
            : L("出発の日を押すと、同じ\(dayCount)日間で入ります", "Tap the day you leave to fill in \(dayCount) days.")
    }

    /// 日付の段の割り振りの1行（`TripDraft.allocationNote` の、順番を変えない版）
    static func allocationNote(places: Int, days: Int) -> String {
        L("\(places)か所を同じ順のまま\(days)日に分けます。日付は後から変えられます。",
          "\(Plural.count(places, "place")) in the same order over \(Plural.count(days, "day")). You can change dates later.")
    }

    /// 下書きの並べた理由（`TripDraft.explanation` の、順番を変えない版）
    static var explanation: String {
        L("もとの旅と同じ順に並べました。移動時間は入っていません。",
          "In the same order as the original trip. Travel time isn't included.")
    }

    /// 入れられなかった分の断り。全部入ったら nil。
    /// 数えるのは写真の枚数（場所の分からない写真が何か所分かは、数えようがない）
    static func notice(_ route: Route) -> String? {
        var lines: [String] = []
        if route.unplacedPhotos > 0 {
            lines.append(L("写真\(route.unplacedPhotos)枚は場所が分からないので入っていません",
                           "\(Plural.count(route.unplacedPhotos, "photo")) left out because the place isn't known"))
        }
        if route.isCut {
            lines.append(L("入れられるのは\(TripPicker.pickMax)か所までなので、続きは入っていません",
                           "Only the first \(TripPicker.pickMax) places are included"))
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}
