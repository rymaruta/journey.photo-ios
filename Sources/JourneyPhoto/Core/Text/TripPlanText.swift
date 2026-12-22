import Foundation

/// 旅行プランの画面の決まり（キャンバスの 17・17b・17c）。画面から切り離して試験する。
///
/// **Web の `/trips`（`app/trips/TripsClient.tsx`）と同じ約束:**
///
/// - 日付は `2026年12月24日` の形で出す。`YYYY-MM-DD` を画面に出さない
///   （`TakenDay` と同じ。読めない値は出さない）
/// - 足せるのは**保存済みの行きたい場所だけ**。自由入力にしない
///   （綴りの違う地名が増えて `/location/*` と噛み合わなくなる）
/// - 費用・距離は**出さない**（計算していない数字）。移動時間は Apple の地図が返した見込みだけを
///   日程の画面に出す（2026-11-10 owner の要望で緩めた・`TripTravel`）
enum TripPlanText {

    // MARK: - 日付

    /// 「2026年12月24日 〜 2026年12月25日」。片方しか無ければその1つ。
    /// **無ければ nil**（作り話をしない）
    static func period(start: String?, end: String?) -> String? {
        let s = TakenDay.label(start)
        let e = TakenDay.label(end)
        switch (s, e) {
        case let (s?, e?): return "\(s) 〜 \(e)"
        case let (s?, nil): return s
        case let (nil, e?): return e
        default: return nil
        }
    }

    /// 日の見出し「1 日目・2026年12月24日」。
    ///
    /// 日付は**その日が持っているもの**を先に使う（Web で付けた日付）。
    /// 無ければ**出発日から数える**——本人が入れた出発日に日数を足すだけで、
    /// 推測はしない。帰着日を越える日は数えない（旅程が日付より長いときに
    /// 帰ったあとの日付を出さない）。どちらも無ければ日付は出さない
    static func dayHeading(index: Int, day: TripDay, start: String?, end: String?) -> String {
        let number = L("\(index + 1)日目", "Day \(index + 1)")
        guard let date = dayDate(index: index, day: day, start: start, end: end),
              let label = TakenDay.label(date) else { return number }
        return "\(number)\u{2002}\(label)"
    }

    /// 出発と帰着の前後を揃える。**動かした方に、もう片方を合わせる**
    /// （帰着を出発より前にすると、日程の日付が全部黙って消えていた）
    static func ordered(start: String?, end: String?, movedStart: Bool) -> (start: String?, end: String?) {
        guard let s = start, let e = end, e < s else { return (start, end) }
        return movedStart ? (s, s) : (e, e)
    }

    /// その日の日付（`YYYY-MM-DD`）。上の規則で決められなければ nil
    static func dayDate(index: Int, day: TripDay, start: String?, end: String?) -> String? {
        // **実在する日だけ**（`date(fromYMD:)` と同じ基準。2月31日を出さない）
        if let own = day.date, date(fromYMD: own) != nil { return own }
        guard let first = date(fromYMD: start),
              let shifted = calendar.date(byAdding: .day, value: index, to: first) else { return nil }
        if let last = date(fromYMD: end), shifted > last { return nil }
        return ymd(shifted)
    }

    /// 日程の中の「今日」の日（0 から・2026-11-16 判断・使い勝手の見直し A2）。旅の日にホームの札から開くと、
    /// この日まで送り、見出しを「今日」にして札の縁を真鍮にする。
    ///
    /// 今日は**端末の時刻帯の暦の日**（`ymd(pickedIn:)`）、各日の日付は `dayDate`（UTC の暦の `YYYY-MM-DD`）で比べる
    /// （`HomeTopCard.today` と同じ決まり）。日本の朝 0〜9 時は UTC ではまだ前の日なので、UTC で今日を数えると
    /// 1日前の日を「今日」と言ってしまう。日付の無いプラン・旅の前と後は nil
    static func todayIndex(days: [TripDay], start: String?, end: String?, now: Date, in zone: TimeZone) -> Int? {
        let today = ymd(pickedIn: zone, now)
        return days.indices.first { dayDate(index: $0, day: days[$0], start: start, end: end) == today }
    }

    /// 日付の計算は**グレゴリオ暦・UTC で固定**する。端末の暦（和暦など）や
    /// 時差で1日ずれない（Web の `photoDate.ts` が同じ理由で閲覧者のゾーンに寄せない）
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// `YYYY-MM-DD` → その日の 0 時（UTC）。**実在しない日は nil**（2月30日を繰り上げない）
    static func date(fromYMD raw: String?) -> Date? {
        guard let (y, m, d) = TakenDay.ymd(raw) else { return nil }
        let parts = DateComponents(calendar: calendar, year: y, month: m, day: d)
        guard let date = calendar.date(from: parts) else { return nil }
        let back = calendar.dateComponents([.year, .month, .day], from: date)
        guard back.year == y, back.month == m, back.day == d else { return nil }
        return date
    }

    /// 日付（**この型の UTC の暦で作った値**）→ `YYYY-MM-DD`。
    /// ⚠️ **ピッカーの値を渡さない**——端末のゾーンのその日なので `ymd(pickedIn:)` を使う
    static func ymd(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 日付ピッカーが返した値（**端末のゾーンの**その日）を、その日の
    /// `YYYY-MM-DD` にする。UTC で読むと、日本の朝に選んだ日が前日になる
    static func ymd(pickedIn zone: TimeZone, _ date: Date) -> String {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = zone
        let c = local.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// `YYYY-MM-DD` を、端末のゾーンのその日の正午にする（ピッカーに渡す値）。
    /// 正午にするのは、夏時間の切り替わりで日がずれないため
    static func pickerDate(fromYMD raw: String?, in zone: TimeZone) -> Date? {
        // 実在しない日は渡さない（2月30日を3月2日に繰り上げてピッカーに出さない）
        guard date(fromYMD: raw) != nil, let (y, m, d) = TakenDay.ymd(raw) else { return nil }
        var local = Calendar(identifier: .gregorian)
        local.timeZone = zone
        return local.date(from: DateComponents(year: y, month: m, day: d, hour: 12))
    }

    // MARK: - 数

    /// 「00 か所」。**数えた値**
    static func placeCount(_ n: Int) -> String {
        L("\(n)か所", n == 1 ? "1 place" : "\(n) places")
    }

    /// 一覧の副文。**聞けたときだけ数を出す**（失敗した回に「0件」と言い切らない）
    static func listSubtitle(count: Int?) -> String {
        guard let count else {
            return L("行きたい場所を、いつ、どの順で回るかに並べる。", "Plan where to go, and when.")
        }
        return L("旅行プラン\(count)件", count == 1 ? "1 trip" : "\(count) trips")
    }

    // MARK: - 行きたい場所から選ぶ

    /// 選べる1か所。
    struct Choice: Identifiable, Equatable {
        let item: TripItem
        let name: String
        /// 撮影スポットの「県 · 市」。撮影地には無い
        let regionLabel: String?
        /// 台帳の運営の下書き（`OfficialSpot.isDraft`）。撮影地には無い。
        /// 画面では「公式」と呼ばず、下書きのときだけ「下書き」の札を付ける
        var isDraft = false
        var isOfficial: Bool { if case .spot = item { return true } else { return false } }
        var id: String {
            switch item {
            case .spot(let spotId, _): return "spot:\(spotId)"
            case .location(let slug, _): return "location:\(slug)"
            }
        }
    }

    /// 「行きたい」の鍵から、日程に置ける候補を作る。撮影スポットが先、撮影地が後。
    ///
    /// - 撮影スポット（`SPOT-<slug>`）は**索引で `spotId` が引けるものだけ**。
    ///   プランに入るのは台帳の鍵で、slug からは作れない（Web も引けないものは出さない）
    /// - 撮影地は**いまの写真から導いた地点に在るものだけ**（マイページの
    ///   「行きたい場所」と同じ行＝押した覚えのある行がそのまま並ぶ）
    static func choices(wishlistKeys: Set<String>,
                        places: [DerivedSpot.Place],
                        index: [OfficialSpot]) -> [Choice] {
        let bySlug = Dictionary(index.map { ($0.slug, $0) }, uniquingKeysWith: { first, _ in first })
        // **同じ鍵は1件に。** 撮影地は綴りの揺れ（空白の数・「/」）で同じスラッグに
        // なることがあり、そのまま並べると同じ行が2つ出る（Web はスラッグで1件）
        var seen = Set<String>()
        let spots = wishlistKeys
            .compactMap { key -> Choice? in
                guard let slug = SavedSpotKey.slug(fromOfficial: key), let spot = bySlug[slug] else { return nil }
                return Choice(item: .spot(spotId: spot.spotId, note: nil), name: spot.name,
                              regionLabel: spot.regionLabel, isDraft: spot.isDraft)
            }
            .sorted { ($0.name, $0.id) < ($1.name, $1.id) }
            .filter { seen.insert($0.id).inserted }
        // 同じスラッグの地点が2つあるときは**`places` の先に来る方**の名前を採る。
        // 日程に入ったあとの行の名前（`label(for:)`）と同じ規則——並べ替えてから
        // 1件に寄せると、選んだ名前と入った行の名前が食い違う
        let locations = places
            .filter { !$0.slug.isEmpty && wishlistKeys.contains($0.slug) && !SavedSpotKey.isOfficial($0.slug) }
            .map { Choice(item: .location(slug: $0.slug, note: nil), name: LocationMatch.display($0.label), regionLabel: nil) }
            .filter { seen.insert($0.id).inserted }
            .sorted { ($0.name, $0.id) < ($1.name, $1.id) }
        return spots + locations
    }

    /// 観光スポットの名前を引けなかったときの言葉（2026-11-23 判断）
    static var unresolvedSpot: String { L("観光スポット（読み込めませんでした）", "Spot (couldn't load)") }

    /// 項目に出す名前。撮影地は引けないときに鍵（スラッグ）をそのまま出す（Web の `itemLabel`）。
    ///
    /// 2026-11-23 判断（owner の画面写真で、AI で作り終えた直後の日程に `sp_…` が並んでいた）: 観光スポットの鍵
    /// （`sp_…`）は人の読む字ではないので出さない。読み込み中は行の骨組み（`isPending`）、読めなかったら `unresolvedSpot`
    static func label(for item: TripItem, index: [OfficialSpot], places: [DerivedSpot.Place]) -> String {
        label(for: item, spot: { id in index.first { $0.spotId == id } }, places: places)
    }

    /// 鍵の表で引く版（2026-12-14 軽量化・札 #899）。答えは索引を渡したときと同じ
    static func label(for item: TripItem, lookup: SpotLookup, places: [DerivedSpot.Place]) -> String {
        label(for: item, spot: { lookup.spot($0) }, places: places)
    }

    /// 名前の決まりは1か所（観光スポットの引き方だけを受け取る）
    private static func label(for item: TripItem, spot: (String) -> OfficialSpot?, places: [DerivedSpot.Place]) -> String {
        switch item {
        case .spot(let spotId, _):
            let name = spot(spotId)?.name ?? ""
            return name.isEmpty ? unresolvedSpot : name
        case .location(let slug, _):
            if let place = places.first(where: { $0.slug == slug }) { return LocationMatch.display(place.label) }
            return slug.removingPercentEncoding ?? slug
        }
    }

    /// 名前をまだ引けていない観光スポットの行か（索引を読み込み中なら行の骨組みを出す）
    static func isPending(_ item: TripItem, index: [OfficialSpot], loading: Bool) -> Bool {
        guard loading, case .spot(let spotId, _) = item else { return false }
        return !index.contains { $0.spotId == spotId && !$0.name.isEmpty }
    }

    /// 鍵の表で引く版（2026-12-14 軽量化・札 #899）。同じ鍵のどれか1行に名前があれば引けている（上と同じ）
    static func isPending(_ item: TripItem, lookup: SpotLookup, loading: Bool) -> Bool {
        guard loading, case .spot(let spotId, _) = item else { return false }
        return !lookup.hasName(spotId)
    }

    /// 名前をまだ引けていない間の言葉（2026-11-23 判断・確かめ役の指摘: 骨組みの間も「読み込めませんでした」が
    /// 「…」の読み上げと ≡ に出ていた）
    static var loadingSpot: String { L("読み込み中", "Loading") }

    /// 画面に出す名前。索引を読み込み中でまだ引けていない観光スポットは「読み込み中」、読み終えて引けなければ `unresolvedSpot`。
    /// 行・会話の欄・組み直しの案はこれで引く（読み込み中に「読み込めませんでした」と言わない）
    static func displayName(for item: TripItem, index: [OfficialSpot], places: [DerivedSpot.Place], loading: Bool) -> String {
        isPending(item, index: index, loading: loading) ? loadingSpot : label(for: item, index: index, places: places)
    }

    /// 鍵の表で引く版（2026-12-14 軽量化・札 #899）
    static func displayName(for item: TripItem, lookup: SpotLookup, places: [DerivedSpot.Place], loading: Bool) -> String {
        isPending(item, lookup: lookup, loading: loading) ? loadingSpot : label(for: item, lookup: lookup, places: places)
    }

    /// 名前を引く索引。読み込んだ索引が空のうち（開いた直後）は、AI で作ったときの候補で引く（2026-11-23 判断）
    static func nameIndex(loaded: [OfficialSpot], candidates: [OfficialSpot]) -> [OfficialSpot] {
        loaded.isEmpty ? candidates : loaded
    }

    /// 観光スポットを鍵（`spotId`）で引く表（2026-12-14 軽量化・札 #899）。
    ///
    /// 日程の画面は描き直すたびに、項目ごとに索引（約3,900行）を頭からなめていた。移動の見込みは区間ごとに
    /// 何度も届き、そのたびに画面ごと描き直すので重かった。索引が変わったときに1回だけ作り、あとは表で引く。
    /// 答えは索引をなめたときと同じ: 同じ鍵の行が2つあれば先の行（`first`）、名前があるかは同じ鍵のどれか1行（`contains`）
    struct SpotLookup {
        private let byId: [String: OfficialSpot]
        private let namedIds: Set<String>

        init(_ index: [OfficialSpot]) {
            var byId: [String: OfficialSpot] = [:]
            byId.reserveCapacity(index.count)
            var namedIds = Set<String>()
            for spot in index {
                if byId[spot.spotId] == nil { byId[spot.spotId] = spot }
                if !spot.name.isEmpty { namedIds.insert(spot.spotId) }
            }
            self.byId = byId
            self.namedIds = namedIds
        }

        /// その鍵の行。同じ鍵が2つあれば先の行
        func spot(_ spotId: String) -> OfficialSpot? { byId[spotId] }

        /// 項目の観光スポット。撮影地は nil
        func spot(for item: TripItem) -> OfficialSpot? {
            guard case .spot(let spotId, _) = item else { return nil }
            return byId[spotId]
        }

        /// 名前のある行が1つでもある鍵か
        func hasName(_ spotId: String) -> Bool { namedIds.contains(spotId) }
    }

    // MARK: - 旅の一冊（板 TripPlans F30・2026-11-10 札 #521）

    /// 帰着済みのプランに添える旅の一冊。**プランの期間と一冊の期間が重なるときだけ**（新しいデータは要らない）。
    /// いくつも重なるときは重なる日がいちばん多い一冊、同じなら新しい方。日付の無いプランは nil
    static func book(for plan: TripPlan, in trips: [TripBook.Trip]) -> TripBook.Trip? {
        guard let s = date(fromYMD: plan.startDate ?? plan.endDate),
              let e = date(fromYMD: plan.endDate ?? plan.startDate), e >= s else { return nil }
        func overlap(_ t: TripBook.Trip) -> Int {
            let lo = max(s, t.start), hi = min(e, t.end)
            guard hi >= lo else { return 0 }
            return (calendar.dateComponents([.day], from: lo, to: hi).day ?? 0) + 1
        }
        return trips.filter { overlap($0) > 0 }
            .max { (overlap($0), $0.end) < (overlap($1), $1.end) }
    }

    // MARK: - 保存

    /// 題を直したあとの題（2026-12-21）。サーバーと同じ決まり（`updateTrip`・`updateSharedTrip` は空の題を 400 で断り、
    /// 100 字で切る）で整え、**空にしたら前の題のまま**
    static func renamed(_ raw: String, from current: String) -> String {
        let next = TripPlanService.titleToSend(raw)
        return next.isEmpty ? current : next
    }

    /// **変えていなければ保存を押させない**（無駄な往復と、他の端末の編集の打ち消しを避ける）。`title`: nil は触っていない
    static func isDirty(plan: TripPlan, days: [TripDay], start: String?, end: String?, title: String? = nil) -> Bool {
        plan.title != (title ?? plan.title) || plan.days != days || (plan.startDate ?? "") != (start ?? "") || (plan.endDate ?? "") != (end ?? "")
    }

    /// 戻ろうとしたときの扱い（`UnsavedLeave`・親しい友達と同じ判断）。
    ///
    /// 🔴 **変えた日程を黙って捨てさせない。** 保存は右上のボタンだけなので、
    /// 以前は日を足す・項目を外す・日付を変えたあと戻ると、下書きが確かめもなく
    /// 消えていた。`busy` はプランの書き込み中（保存・削除）——返事の前に離れると
    /// 失敗が見えない。**プランが無い（消された）ときはそのまま戻す**
    static func leave(plan: TripPlan?, days: [TripDay], start: String?, end: String?,
                      saving: Bool) -> UnsavedLeave {
        let dirty = plan.map { isDirty(plan: $0, days: days, start: start, end: end) } ?? false
        // 待たせるのは**このプランの日程を送っている間**（変えた後に元へ戻しても、送った
        // 姿がサーバーに入るまで待つ——待たずに戻ると、戻したつもりの姿が黙って消えた）。
        // 削除の最中などは待たせない（何も変えていない画面まで戻れなかった）
        return UnsavedLeave.decide(hasChanges: dirty, isSaving: saving)
    }

    /// 送る差分。**変えた項目だけ**（Web の `/user/edit` と同じ——他の端末の編集を消さない）。
    /// 日付を消したときは空文字を送る（サーバーが消す）
    static func patch(plan: TripPlan, days: [TripDay], start: String?, end: String?,
                      title: String? = nil) -> TripPlanService.Patch {
        var p = TripPlanService.Patch()
        if let title, plan.title != title { p.title = title }
        if plan.days != days { p.days = days }
        if (plan.startDate ?? "") != (start ?? "") { p.startDate = start ?? "" }
        if (plan.endDate ?? "") != (end ?? "") { p.endDate = end ?? "" }
        return p
    }
}

extension TripDraft {
    /// `place(for:index:places:loading:)` を鍵の表で引く版（2026-12-14 軽量化・札 #899）。答えは索引を渡したときと同じ。
    /// 表に無い観光スポットと撮影地は今の決まりへそのまま渡す（索引に無い鍵は、空の索引で引いたときと同じ答えになる）
    static func place(for item: TripItem, lookup: TripPlanText.SpotLookup, places: [DerivedSpot.Place],
                      loading: Bool = false) -> Place {
        if let spot = lookup.spot(for: item) { return place(spot: spot) }
        return place(for: item, index: [], places: places, loading: loading)
    }
}
