import Foundation

/// 旅行プランの日程を**並べ替える・別の日へ移す・ひとことを添える**ときの決まり（2026-09-30）。
///
/// 以前の画面は項目を「外す（×）」ことしかできず、順番も日も変えられなかった
/// ——「いつ・どの順で回るか」に並べる道具（`TripPlan` の注記）なのに、並びが動かせない。
/// 画面（`TripPlanDetailView`）はここを呼ぶだけにして、規則を Linux の `swift test` で見張る。
///
/// **断る形は `nil`。** 範囲外の添字・移す先の日がいっぱい（`TripPlanService.itemsPerDayMax`）の
/// ときは何も変えない。サーバーは上限を超えた日程を 403 で断るので、画面の側で先に止める。
enum TripPlanEdit {

    // MARK: - 並べ替えの持ち手（2026-12-11 札 #875・12-02 の決定）

    /// 「並べ替え」を出すか。**動かせる項目が2つ以上あるときだけ**（1つでは並べ替える先が無い）
    static func canReorder(_ days: [TripDay]) -> Bool {
        days.reduce(0) { $0 + $1.items.count } >= 2
    }

    /// 行の右に持ち手 ≡ を出すか。**「並べ替え」を押している間だけ**（前はどの行にも出ていて、行の右が混んでいた）。
    /// 並べ替えの途中で項目が1つ以下になったら出さない。並べ替えないときの上へ・下へ・別の日へは「…」と読み上げの操作から
    static func showsHandles(reordering: Bool, days: [TripDay]) -> Bool {
        reordering && canReorder(days)
    }

    /// 日程が変わったあとも「並べ替え」を続けるか。動かせる項目が1つ以下になったら終える（「完了」だけが残らない・2026-12-11）
    static func keepsReordering(_ reordering: Bool, days: [TripDay]) -> Bool {
        reordering && canReorder(days)
    }

    /// 右上のボタンの字（押す前は「並べ替え」、押している間は「完了」）
    static func reorderTitle(reordering: Bool) -> String {
        reordering ? L("完了", "Done") : L("並べ替え", "Reorder")
    }

    // MARK: - 日付と日の数（2026-12-21 判断）
    //
    // 前は日付を変えても日の数が変わらず、2日の旅を4日に延ばしても2日目までしか出なかった（「日を追加」を2回押していた）。
    // 帰着日を越える日に日付を出さない決まり（`TripPlanText.dayHeading`）は変えない

    /// 日付を変えたあとの日程。出発と帰着から決まる日数に合わせる。
    /// - 足りなければ、空の日を後ろに足す
    /// - 多ければ、**後ろの空の日だけ**落とす（場所のある日は残す）
    /// - 出発か帰着が無ければ何も変えない
    static func fitting(_ days: [TripDay], start: String?, end: String?) -> [TripDay] {
        guard let count = TripPicker.dayCount(start: start, end: end) else { return days }
        var out = days
        while out.count < count { out.append(TripDay()) }
        return droppingEmptyTail(out, downTo: count)
    }

    /// 後ろの空の日を、`count` 日になるまで落とす（場所のある日で止まる）
    static func droppingEmptyTail(_ days: [TripDay], downTo count: Int) -> [TripDay] {
        var out = days
        while out.count > max(count, 0), out.last?.items.isEmpty == true { out.removeLast() }
        return out
    }

    /// 「日を追加」。後ろに空の日を1日足す。出発と帰着のあるプランで、足した日が帰着を越えるなら帰着も1日延ばす
    /// （前は、足した日に日付が付かなかった）。上限（`TripPlanService.daysMax`）なら nil
    static func addingDay(_ days: [TripDay], start: String?, end: String?) -> (days: [TripDay], end: String?)? {
        guard days.count < TripPlanService.daysMax else { return nil }
        let out = days + [TripDay()]
        return (out, endAfterAddingDay(count: out.count, start: start, end: end))
    }

    /// 日を1日足して `count` 日になったあとの帰着の日
    static func endAfterAddingDay(count: Int, start: String?, end: String?) -> String? {
        guard let dated = TripPicker.dayCount(start: start, end: end), count > dated,
              let last = TripPlanText.date(fromYMD: end),
              let next = TripPlanText.calendar.date(byAdding: .day, value: 1, to: last) else { return end }
        return TripPlanText.ymd(next)
    }

    // MARK: - 日を消す

    /// 日を消す前に確かめるか。**予定の入った日だけ**（空の日はすぐ消す）。
    /// 日の見出しの削除は確認が無く、隣の地図のボタンを狙った指のずれで1日分が消えた
    /// （0755872 のレビュー・2026-09-30 owner の判断「推奨で」）
    static func confirmsRemoving(_ day: TripDay) -> Bool {
        !day.items.isEmpty
    }

    /// 日を消す。**確かめている間に日程が少しでも変わっていたら何もしない**（`nil`）——
    /// 添字だけで消すと、ほかの日を消したあとの確認で別の日が消える。消す日の中身だけを比べると、
    /// 同じ中身の日が並んでいて片方が差し替わったときに残りの日まで消えた（37b96ec のレビュー）
    static func removeDay(_ days: [TripDay], at index: Int, snapshot: [TripDay]) -> [TripDay]? {
        guard days == snapshot, days.indices.contains(index) else { return nil }
        var out = days
        out.remove(at: index)
        return out
    }

    /// 同じ日の中で1つ上へ（先頭なら `nil`）
    static func moveUp(_ days: [TripDay], day: Int, item: Int) -> [TripDay]? {
        guard item > 0 else { return nil }
        return move(days, from: (day, item), toDay: day, at: item - 1)
    }

    /// 同じ日の中で1つ下へ（末尾なら `nil`）
    static func moveDown(_ days: [TripDay], day: Int, item: Int) -> [TripDay]? {
        guard days.indices.contains(day), item + 1 < days[day].items.count else { return nil }
        return move(days, from: (day, item), toDay: day, at: item + 1)
    }

    /// 別の日の**末尾**へ移す（同じ日なら `nil`・移す先がいっぱいなら `nil`）
    static func moveToDay(_ days: [TripDay], day: Int, item: Int, toDay: Int) -> [TripDay]? {
        guard toDay != day, days.indices.contains(toDay) else { return nil }
        return move(days, from: (day, item), toDay: toDay, at: days[toDay].items.count)
    }

    /// 移す本体。`at` は**取り除いたあと**の移す先の日での位置（末尾まで可）
    static func move(_ days: [TripDay], from: (day: Int, item: Int), toDay: Int, at: Int) -> [TripDay]? {
        guard days.indices.contains(from.day),
              days[from.day].items.indices.contains(from.item),
              days.indices.contains(toDay) else { return nil }
        // 別の日へ移すときだけ、移す先の数を見る（同じ日の中は数が変わらない）
        if toDay != from.day, days[toDay].items.count >= TripPlanService.itemsPerDayMax { return nil }
        var out = days
        let moving = out[from.day].items.remove(at: from.item)
        guard at >= 0, at <= out[toDay].items.count else { return nil }
        out[toDay].items.insert(moving, at: at)
        return out
    }

    // MARK: - 運ぶ印で運ぶ（2026-11-10・札 #521・板 TripPlanDays）

    /// 運ぶ印が持つ中身（「trip|日|位置|項目の鍵」）。**落とした時点の日程で項目を探し直す**ので、
    /// 運んでいる間に日程が差し替わっても別の項目を動かさない（`locate` と同じ考え）
    static func dragPayload(day: Int, item: Int, of value: TripItem) -> String {
        "trip|\(day)|\(item)|\(SavedSpotsTrip.itemKey(value))"
    }

    /// 落とした。`toItem` はその行の上（nil はその日の末尾）。
    ///
    /// - どの向きでも**落とした行の上**に入る（落とす先の印は行の上の線）。日の末尾へはその日の追加の行に落とす
    /// - いっぱいの日へは運べない（`move` が断る）
    /// - 中身が読めない・項目が見つからない・動かない（同じ位置）ときは nil（何も変えない）
    static func dropped(_ days: [TripDay], payload: String, toDay: Int, toItem: Int?) -> [TripDay]? {
        let parts = payload.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 4, parts[0] == "trip", let day = Int(parts[1]), let item = Int(parts[2]),
              days.indices.contains(day), days.indices.contains(toDay) else { return nil }
        let key = parts[3]
        let items = days[day].items
        let found: Int?
        if items.indices.contains(item), SavedSpotsTrip.itemKey(items[item]) == key {
            found = item
        } else {
            found = items.indices.filter { SavedSpotsTrip.itemKey(items[$0]) == key }
                .min { abs($0 - item) < abs($1 - item) }
        }
        guard let from = found else { return nil }
        let sameDay = toDay == day
        let count = days[toDay].items.count
        let at: Int
        if let toItem {
            guard toItem >= 0, toItem < count else { return nil }
            // 落とした行の**上**に入れる（落とす先の印＝行の上の真鍮の線と同じ位置・確かめ役の指摘 2026-11-10）。
            // 同じ日で下へ運ぶときは、取り除いたぶん位置が1つ前に詰まる
            at = sameDay && toItem > from ? toItem - 1 : toItem
        } else {
            at = sameDay ? count - 1 : count
        }
        if sameDay && at == from { return nil }
        return move(days, from: (day, from), toDay: toDay, at: at)
    }

    // MARK: - どの頁からも「旅行プランに入れる」（2026-11-10・札 #521）

    /// 入れる。`day` が nil なら新しい日を足してそこへ。**いっぱいの日・60日を越える日は断る**（nil）
    /// - `at`: その日の何番目に入れるか（nil は末尾。日が短くなっていて無い位置も末尾）
    static func adding(_ item: TripItem, to days: [TripDay], day: Int?, at: Int? = nil) -> [TripDay]? {
        var out = days
        if let day {
            guard out.indices.contains(day), out[day].items.count < TripPlanService.itemsPerDayMax else { return nil }
            let end = out[day].items.count
            out[day].items.insert(item, at: min(max(at ?? end, 0), end))
        } else {
            guard out.count < TripPlanService.daysMax else { return nil }
            out.append(TripDay(items: [item]))
        }
        return out
    }

    /// 何か所かをまとめて入れる（行きたい場所の一覧から・2026-12-30）。その日にもう入っている場所は飛ばす。
    /// 入れる場所が1つも残らない・その日に入りきらない・無い日・60日を越える日は nil（一部だけは入れない）
    static func adding(_ items: [TripItem], to days: [TripDay], day: Int?) -> [TripDay]? {
        let fresh = day.map { d in items.filter { !contains($0, in: days, day: d) } } ?? items
        guard let first = fresh.first, var out = adding(first, to: days, day: day) else { return nil }
        let target = day ?? out.count - 1
        for item in fresh.dropFirst() {
            guard let next = adding(item, to: out, day: target) else { return nil }
            out = next
        }
        return out
    }

    /// まだ終わっていないプラン（日付の無いプランも）。消したばかりで元に戻すを待っているプランは除く
    static func openPlans(_ plans: [TripPlan], removed: Set<String> = [], today: String) -> [TripPlan] {
        plans.filter { !removed.contains($0.planId) && !TripStyle.isFinished(end: $0.endDate ?? $0.startDate, today: today) }
    }

    /// 日程に入っている観光スポットの鍵
    static func spotIds(in days: [TripDay]) -> Set<String> {
        Set(days.flatMap(\.items).compactMap { item -> String? in
            if case .spot(let id, _) = item { return id } else { return nil }
        })
    }

    /// もう入っている日（いちばん前の日）。無ければ nil
    static func dayContaining(_ item: TripItem, in days: [TripDay]) -> Int? {
        let key = SavedSpotsTrip.itemKey(item)
        return days.firstIndex { $0.items.contains { SavedSpotsTrip.itemKey($0) == key } }
    }

    /// その日にもう入っているか
    static func contains(_ item: TripItem, in days: [TripDay], day: Int) -> Bool {
        let key = SavedSpotsTrip.itemKey(item)
        return days.indices.contains(day) && days[day].items.contains { SavedSpotsTrip.itemKey($0) == key }
    }

    /// 選んだときに見えていた日程（`shown`）の `day` が、いまの日程（`now`）でも同じ番号の日か。
    /// 重なる場所がいちばん多い日どうしが同じ番号ならよい（場所が増えた、減っただけでは変わらない）。
    /// 重なる場所の無い日は、日の数が減っていたら、ずれたとみなす
    static func isSameDay(_ day: Int, shown: [TripDay], now: [TripDay]) -> Bool {
        guard shown.indices.contains(day), now.indices.contains(day) else { return false }
        func keys(_ days: [TripDay]) -> [Set<String>] { days.map { Set($0.items.map(SavedSpotsTrip.itemKey)) } }
        let was = keys(shown), after = keys(now)
        let kept = was[day].intersection(after[day]).count
        if kept == 0, now.count < shown.count { return false }
        return after.allSatisfy { $0.intersection(was[day]).count <= kept }
            && was.allSatisfy { $0.intersection(after[day]).count <= kept }
    }

    /// 今日が旅の日か（出発の日から帰着の日まで。帰着の無いプランは出発の日だけ）
    static func isOnTrip(_ plan: TripPlan, today: String) -> Bool {
        guard let start = plan.startDate, !start.isEmpty else { return false }
        return start <= today && (plan.endDate ?? start) >= today
    }

    /// 先に選んで開くプラン。**旅の最中のプラン** → 出発が近いプラン（最も早い）→ それ以外（日付の無いプラン・一覧の先頭）。
    /// 帰着済みのプランは先に選ばない（それしか無ければ nil・何も選ばずに開く）。
    /// 2026-12-21 判断: 前は出発が近いプランが旅の最中より先で、旅先で見つけた場所が次の旅に入りかけていた
    static func defaultPlan(_ plans: [TripPlan], today: String) -> TripPlan? {
        func rank(_ p: TripPlan) -> (Int, String) {
            if isOnTrip(p, today: today) { return (0, p.startDate ?? "") }
            if let s = p.startDate, !s.isEmpty { return (1, s) }
            return (2, "")
        }
        return openPlans(plans, today: today)
            .enumerated().min { a, b in
                let (ra, rb) = (rank(a.element), rank(b.element))
                return ra != rb ? ra < rb : a.offset < b.offset
            }?.element
    }

    /// 旅の最中に、今日より後の日を先に選んでよい近さ（km・まっすぐの距離）。
    /// 10km は街の中なら車で 20〜30 分（`TripTimes.roughMoveMinutes` の見積もりで 25 分）で、
    /// その日の予定を大きく変えずに寄れる目安
    static let nearbyKm = 10.0

    /// 「旅行プランに入れる」で先に選ぶ日（nil は新しい日）。いっぱいの日と、もう入っている日は選ばない。
    ///
    /// - 旅の最中: **過ぎた日は選ばない。** 今日（いっぱいなら次の日）。ただし、今日より後にすぐ近く（`nearbyKm`）の
    ///   場所がある日があり、今日にはすぐ近くの場所が無ければその日（近くへ行く日に寄せる）
    /// - 旅の前・日付の無いプラン: 今までどおり、入れる場所にいちばん近い場所がある日
    /// - 選べる日が全部「もう入っている日」なら、その日（主ボタンが「◯日目に入っています」になる）
    /// - 何か所かをまとめて入れるときは、全部が入っている日だけを「もう入っている日」とみなす
    static func suggestedDay(in plan: TripPlan, adding items: [TripItem], coords: Photo.Coords?, today: String,
                             coordsOf: (TripItem) -> Photo.Coords?) -> Int? {
        let days = plan.days
        let taken = items.isEmpty ? [] : days.indices.filter { di in items.allSatisfy { contains($0, in: days, day: di) } }
        let picked: Int?
        if isOnTrip(plan, today: today) {
            let ahead = days.indices.filter { di in
                guard !taken.contains(di), days[di].items.count < TripPlanService.itemsPerDayMax else { return false }
                guard let date = TripPlanText.dayDate(index: di, day: days[di], start: plan.startDate, end: plan.endDate)
                else { return true }
                return date >= today
            }
            let near = ahead.first { di in
                days[di].items.contains { other in
                    guard let coords, let c = coordsOf(other) else { return false }
                    return TravelDistance.kilometers(from: coords, to: c) <= nearbyKm
                }
            }
            picked = near ?? ahead.first
        } else {
            picked = suggestedDay(days, coords: coords, skipping: taken, coordsOf: coordsOf)
        }
        return picked ?? taken.first
    }

    /// 旅の前に先に選ぶ日。**入れる場所にいちばん近い場所がある日**（直線の距離）。座標が分からなければ最後の日。
    /// いっぱいの日と `skipping`（もう入っている日）は選ばない。日が無ければ nil（新しい日に入れる）
    static func suggestedDay(_ days: [TripDay], coords: Photo.Coords?, skipping: [Int] = [],
                             coordsOf: (TripItem) -> Photo.Coords?) -> Int? {
        let open = days.indices.filter {
            days[$0].items.count < TripPlanService.itemsPerDayMax && !skipping.contains($0)
        }
        guard !open.isEmpty else { return nil }
        guard let coords else { return open.last }
        var best: (day: Int, km: Double)?
        for d in open {
            for item in days[d].items {
                guard let c = coordsOf(item) else { continue }
                let km = TravelDistance.kilometers(from: coords, to: c)
                if best == nil || km < best!.km { best = (d, km) }
            }
        }
        return best?.day ?? open.last
    }

    /// 「この日程から外す」（「…」の中・2026-11-11）。**押した時点の日程で同じ項目を探し直す**（`locate`）。
    /// 見つからなければ nil（何もしない・呼ぶ側が知らせる）
    static func removing(_ days: [TripDay], day: Int, item: Int, original: TripItem) -> [TripDay]? {
        guard let at = locate(days, day: day, item: item, original: original) else { return nil }
        var out = days
        out[day].items.remove(at: at)
        return out
    }

    /// 移せる先の日（自分の日を除き、いっぱいでない日）。メニューに並べる
    static func movableDays(_ days: [TripDay], from day: Int) -> [Int] {
        days.indices.filter { $0 != day && days[$0].items.count < TripPlanService.itemsPerDayMax }
    }

    // MARK: - 持ち手の読み上げの操作（2026-11-12・1.1.85・札 #570）

    /// 読み上げで行に付ける操作（持ち手 ≡ の「操作」）。押すだけのメニュー（「…」）と同じ中身
    enum A11yMove: Equatable {
        case up, down
        case toDay(Int)
        case remove
    }

    /// 読み上げの操作の並び: 上へ（先頭でなければ）→ 下へ（末尾でなければ）→ 移せる日へ → 外す
    static func accessibilityMoves(_ days: [TripDay], day: Int, item: Int) -> [A11yMove] {
        guard days.indices.contains(day), days[day].items.indices.contains(item) else { return [] }
        var out: [A11yMove] = []
        if moveUp(days, day: day, item: item) != nil { out.append(.up) }
        if moveDown(days, day: day, item: item) != nil { out.append(.down) }
        out += movableDays(days, from: day).map { .toDay($0) }
        out.append(.remove)
        return out
    }

    /// 「…」に**日を選ぶ段を挟まずに**出す移す先（移せる日が1つだけのとき・資料の「2日目へ移す」）。
    /// 2つ以上なら nil（今どおり「別の日へ移す」の下に日を並べる）
    static func directMoveTarget(_ days: [TripDay], from day: Int) -> Int? {
        let targets = movableDays(days, from: day)
        return targets.count == 1 ? targets[0] : nil
    }

    // MARK: - 外した場所を戻す（2026-11-12・1.1.85・モックの場面6）

    /// 外した場所の控え（**この画面を開いている間だけ・端末の中**）。日の下に「外しました　戻す」を出す。
    /// 二人で見る「外した場所」の欄（サーバーの `trip#`）は 1.1.86（承認済みの DB の変更）なので、ここでは持たない
    struct Removed: Equatable, Identifiable {
        let id: Int
        let day: Int
        /// 外したときの位置（戻すときはここへ。日が短くなっていれば末尾）
        let index: Int
        let item: TripItem
    }

    /// 戻す。**外したときの日・位置へ**（位置が無くなっていれば日の末尾）。日が無い・いっぱい・もう入っているときは nil
    static func restoring(_ days: [TripDay], _ removed: Removed) -> [TripDay]? {
        guard dayContaining(removed.item, in: days) == nil else { return nil }
        return adding(removed.item, to: days, day: removed.day, at: removed.index)
    }

    /// その日の下に出す控え。**もう日程に戻っている場所は出さない**（検索から足し直したときなど）
    static func shelf(_ shelf: [Removed], day: Int, days: [TripDay]) -> [Removed] {
        shelf.filter { $0.day == day && dayContaining($0.item, in: days) == nil }
    }

    /// 日を消したあとの控え。消した日の控えは捨て、後ろの日は1つ前へ詰める
    static func shelfAfterRemovingDay(_ shelf: [Removed], removedDay: Int) -> [Removed] {
        shelf.compactMap { r in
            if r.day == removedDay { return nil }
            return r.day > removedDay ? Removed(id: r.id, day: r.day - 1, index: r.index, item: r.item) : r
        }
    }

    /// ひとことを付け替える。**前後の空白を落とし、空なら外す**。長さはサーバーと同じく
    /// UTF-16 の単位で `TripPlanService.noteMax` まで（字の途中では切らない・`PostLimits.clamp`）
    static func setNote(_ days: [TripDay], day: Int, item: Int, note raw: String) -> [TripDay]? {
        guard days.indices.contains(day), days[day].items.indices.contains(item) else { return nil }
        var out = days
        out[day].items[item] = out[day].items[item].withNote(noteToSend(raw))
        return out
    }

    /// ひとことを書き始めたときの項目が、**いま**どこにあるか（2026-09-30）。
    ///
    /// 書く欄を開いている間に日程が差し替わる（前に送った保存の応答が届き、サーバーの
    /// 姿に合わせ直す）ことがある。位置だけで書くと、同じ位置にある**別の項目**に書いて
    /// しまう。まず同じ位置が同じ項目かを見て、違えば同じ日の中で同じ項目を探す。
    /// 見つからなければ `nil`（書かない・呼ぶ側が知らせる）
    static func locate(_ days: [TripDay], day: Int, item: Int, original: TripItem) -> Int? {
        guard days.indices.contains(day) else { return nil }
        let items = days[day].items
        if items.indices.contains(item), items[item] == original { return item }
        // 同じ項目が同じ日に2つあるときは、**開いた位置にいちばん近い方**（先頭の方ではない）
        return items.indices
            .filter { items[$0] == original }
            .min { abs($0 - item) < abs($1 - item) }
    }

    /// 開いたときの項目（`original`）を別の場所に替える。同じ日にもう無ければ `nil`（何も替えない・呼ぶ側が知らせる）
    static func replacing(_ days: [TripDay], day: Int, item: Int, original: TripItem, with new: TripItem) -> [TripDay]? {
        guard let at = locate(days, day: day, item: item, original: original) else { return nil }
        var out = days
        out[day].items[at] = new
        return out
    }

    /// 送るひとこと（空なら `nil`）
    static func noteToSend(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return PostLimits.clamp(trimmed, limit: TripPlanService.noteMax)
    }
}

extension TripItem {
    /// 添えたひとこと（無ければ `nil`）
    var note: String? {
        switch self {
        case .spot(_, let note), .location(_, let note):
            return note
        }
    }

    /// ひとことだけ差し替えた同じ項目
    func withNote(_ note: String?) -> TripItem {
        switch self {
        case .spot(let spotId, _): return .spot(spotId: spotId, note: note)
        case .location(let slug, _): return .location(slug: slug, note: note)
        }
    }
}
