import SwiftUI

/// 作る流れの状態。**段の画面ではなくここに持つ**（戻って開き直しても、選んだ場所・日付・題を消さない）
@MainActor
final class TripCreateModel: ObservableObject {

    enum Tab: Hashable { case wishlist, photos, map }

    /// 選んだ場所の鍵（選んだ順。最初に選んだ場所の地域から日を始める）
    @Published private(set) var selected: [String] = []
    /// 鍵 → 場所（行きたい場所・写真から選んだ場所・はじめから渡された場所）
    @Published private(set) var known: [String: TripDraft.Place] = [:]
    /// 行きたい場所に無い、足した場所（スクショ・探す欄。足した順。外しても一覧に残す）
    @Published private(set) var found: [TripDraft.Place] = []
    @Published var tab: Tab = .wishlist
    @Published var start: String?
    @Published var end: String?
    /// 日付を決めずに日数だけ
    @Published var undated = false
    @Published var dayCount = 1
    @Published var title = ""
    @Published var error: String?
    /// 日付の段の頭に出す1行（`TripCreateView.init` の `notice`）。無ければ出さない
    var startNotice: String?
    /// 保存の最中（閉じさせない・二度押しさせない）
    @Published var saving = false

    /// 写真から選ぶ（札の山と決めごと）。タブを替えても残す
    let picker = TripPickerModel()
    /// 地図で囲む（見ていた所とここで選んだ所）。タブを替えても残す
    let map = TripMapPickModel()

    init(initial: [TripDraft.Place] = []) {
        for place in initial { add(place) }
        dayCount = TripDraft.suggestedDayCount(places: initial.count)
        // 写真から「行きたい」にした札は下書きに入り、「ひとつ戻す」で外れる
        picker.onPickedChange = { [weak self] in
            Task { @MainActor in self?.syncPicker() }
        }
    }

    var picked: [TripDraft.Place] { selected.compactMap { known[$0] } }
    var count: Int { selected.count }
    var isFull: Bool { selected.count >= TripPicker.pickMax }

    func isSelected(_ id: String) -> Bool { selected.contains(id) }

    /// 選ぶ・外す。上限（`TripPicker.pickMax`）を越えては選ばない。選べたか外せたら true
    @discardableResult
    func toggle(_ place: TripDraft.Place) -> Bool {
        if selected.contains(place.id) {
            remove(place.id)
            return true
        }
        guard !isFull else { return false }
        add(place)
        return true
    }

    func add(_ place: TripDraft.Place) {
        known[place.id] = place
        guard !selected.contains(place.id), !isFull else { return }
        selected.append(place.id)
    }

    /// スクショから見つけた場所を足す。行きたい場所に無い所も、行き先の段の一覧で外したり戻したりできるように覚えておく
    func addFound(_ places: [TripDraft.Place]) {
        for place in places {
            remember(place)
            add(place)
        }
    }

    /// 選ばずに覚えるだけ（探す欄で押した場所も、外したあと行を残す）
    func remember(_ place: TripDraft.Place) {
        if !found.contains(where: { $0.id == place.id }) { found.append(place) }
    }

    // MARK: - 書きかけ（端末に残す・`TripCreateDraft`）

    /// 前回の続きから始めた（行き先の段に「前回選んだ場所が残っています」を出す）
    @Published private(set) var resumed = false

    /// いまの書きかけ
    var draft: TripCreateDraft {
        TripCreateDraft(spots: picked.map(TripCreateDraft.Spot.init), start: start, end: end,
                        undated: undated, dayCount: dayCount, title: title)
    }

    /// 前回の続きから始める
    func resume(_ draft: TripCreateDraft) {
        for spot in draft.spots { add(spot.place) }
        start = draft.start
        end = draft.end
        undated = draft.undated
        dayCount = draft.dayCount
        title = draft.title
        resumed = true
    }

    /// 「最初から選ぶ」。選んだ場所、日付、題を全部外す
    func startOver() {
        selected.forEach(remove)
        found = []
        start = nil
        end = nil
        undated = false
        dayCount = suggestedDayCount
        title = ""
        resumed = false
    }

    /// 外す（「行きたい」からは外さない）。写真から選んだ場所は札の決めごとからも外す
    func remove(_ id: String) {
        selected.removeAll { $0 == id }
        if case .spot(let spotId, _)? = known[id]?.item,
           picker.picked.contains(where: { $0.spotId == spotId }) {
            picker.remove(spotId)
        }
    }

    /// 札の「行きたい」を下書きに映す（足した札は足し、戻した札は外す）
    private var pickerIds: [String] = []
    private func syncPicker() {
        let now = picker.picked.map { TripDraft.place(spot: $0) }
        let ids = now.map(\.id)
        for place in now where !pickerIds.contains(place.id) { add(place) }
        for gone in pickerIds where !ids.contains(gone) { selected.removeAll { $0 == gone } }
        pickerIds = ids
    }

    /// 割り振る日数。日付を決めたら出発〜帰着（帰着がまだなら出発の1日）、決めないなら選んだ日数
    var plannedDayCount: Int? {
        undated ? dayCount : TripPicker.dayCount(start: start, end: end ?? start)
    }

    var days: [[TripDraft.Place]] {
        TripDraft.plan(picked, dayCount: plannedDayCount)
    }

    var suggestedTitle: String {
        TripPicker.defaultTitle(TripPicker.grouped(picked))
    }

    /// 日付を決めないときの日数の初め
    var suggestedDayCount: Int { TripDraft.suggestedDayCount(places: count) }

    /// 割り振りの1行（日付の段）
    func allocationNote(days: Int) -> String {
        TripDraft.allocationNote(places: count, days: days)
    }

    /// 暦の日を押した
    func tap(day: String) {
        let next = TripDraft.tap(start: start, end: end, day: day)
        start = next.start
        end = next.end
    }

    /// 日付の段の「下書きを見る」を押せるか
    var datesReady: Bool { !selected.isEmpty && (undated || start != nil) }

    /// 送る日付。日付を決めないときは送らない。帰着がまだなら出発と同じ日（日帰り）
    var sendDates: (start: String?, end: String?) {
        undated ? (nil, nil) : (start, end ?? start)
    }

    /// 保存する（題・日程・日付を1回で）。作れたらプランの ID、作れなければ nil（`error` に理由）。
    /// 下書きの段と、DM から作る流れの日付の段（2026-11-12）が同じここを通る
    func save(plans: TripPlansModel, environment: AppEnvironment) async -> String? {
        guard !picked.isEmpty, !saving else { return nil }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let sendTitle = TripPlanService.titleToSend(trimmed.isEmpty ? suggestedTitle : trimmed)
        // **押した時点の日程を送る**
        let sendDays = TripDraft.tripDays(days)
        let dates = sendDates
        saving = true
        error = nil
        defer { saving = false }
        // **題・日程・日付を1回で作る**（作ってから日程を別に送ると、2回目で落ちた回に空のプランが残る）
        guard let made = await plans.create(title: sendTitle, days: sendDays,
                                            startDate: dates.start, endDate: dates.end,
                                            environment: environment) else {
            error = plans.errorMessage
                ?? L("旅行プランを作れませんでした。もう一度お試しください。", "Couldn't create the trip. Please try again.")
            // 文はこの画面で出す（一覧の model に残すと、板を閉じたあと一覧の上に赤い行が残る）
            plans.clearError()
            return nil
        }
        return made.planId
    }

    /// 休みの組を押した（出発と帰着の2日をまとめて入れる・2026-11-12 資料 2a）
    func choose(_ pair: TripHolidays.Pair) {
        undated = false
        start = pair.start
        end = pair.end
    }
}
