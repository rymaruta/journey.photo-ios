import SwiftUI

/// 旅行プランを**まとめて作る**流れ（2026-11-10 判断・札 #521・案 A の第 1 段）。
///
/// 「旅行プランを作る」を押したら、①行き先をまとめて選ぶ → ②日付（決めないなら日数）→ ③下書き → 保存。
/// 空のプランから始めない。日ごとの割り振りと日の中の並びは下書きで出す（`TripDraft`）。
///
/// - ① 行き先: 「行きたい場所」のタブ（撮影スポットと撮影地・押すと選ぶ／押し直すと外れる）と
///   「写真から選ぶ」のタブ（`TripPickerView`・払った場所も同じ下書きに入る）
/// - ② 日付: 暦で出発と帰着を押す。「日付を決めずに、日数だけ選ぶ」もできる（日付は後から入れられる）
/// - ③ 下書き: 題（行き先から案を出す・直せる）・並べた理由の1行・日ごとの日の出と日の入り・重なりの1行
/// - 保存は1回（題・日程・日付を1回で送る今の口 `TripPlansModel.create`）。サーバー・プランの形は変えない
///
/// 押す回数（5 か所 · 1 泊 2 日）: 今 23 回 → 12 回（作る 1・選ぶ 5・次へ 1・月送り 1・日 2・下書きを見る 1・保存 1）。
/// 入口は一覧の「旅行プランを作る」・行きたい場所の地図（②から始める）・どの頁からも「旅行プランに入れる」の「新しい旅行プラン」
struct TripCreateView: View {

    @ObservedObject var plans: TripPlansModel
    /// 保存できた（作ったプランの ID）。呼び手が閉じて日程の画面を開く
    let onSaved: (String) -> Void

    @StateObject private var model: TripCreateModel
    @State private var showDates: Bool
    @State private var showDraft = false

    /// - `initial`: はじめから選んだ場所（地図から・撮影スポットの頁から）
    /// - `startAtDates`: ②から始める（①に戻れば選んだ場所が並んでいる）
    /// - `notice`: 日付の段の頭に出す1行（行きたい場所が上限より多く、上限まで選んだとき・`WishlistTripStart.overflowNotice`）
    /// - `start`: はじめから選んでおく出発日（「2027-08-07」）。写真の詳細の「旅行プランに入れる」が、写真のいちばん多い月の
    ///   週末を渡す（`VisitMonths.suggestedStart`・2026-12-14）。暦はその月で開き、変えられる
    /// - `title`: はじめから入れておく題（旅の一冊の「次の旅の種」が、下書きの名前を渡す・`NextTripSeeds`・2026-12-14）。変えられる
    init(plans: TripPlansModel, initial: [TripDraft.Place] = [], startAtDates: Bool = false, notice: String? = nil,
         start: String? = nil, title: String? = nil, onSaved: @escaping (String) -> Void) {
        self.plans = plans
        self.onSaved = onSaved
        let model = TripCreateModel(initial: initial)
        model.startNotice = notice
        model.start = start
        if let title { model.title = String(title.prefix(TripPlanService.titleMax)) }
        _model = StateObject(wrappedValue: model)
        _showDates = State(initialValue: startAtDates && !initial.isEmpty)
    }

    var body: some View {
        NavigationStack {
            TripCreatePickStep(model: model, next: { showDates = true })
                .navigationDestination(isPresented: $showDates) {
                    TripCreateDatesStep(model: model, next: { showDraft = true })
                        .navigationDestination(isPresented: $showDraft) {
                            TripCreateDraftStep(model: model, plans: plans, onSaved: onSaved)
                        }
                }
        }
        .sheetSwipeGuard(.busy(model.saving))
        // 全画面の板の上では、アプリの下の知らせ（`RootView`）が隠れるので、ここにも置く
        .overlay(alignment: .bottom) {
            ToastOverlay().padding(.bottom, 84)
        }
    }
}

/// 作る流れの状態。**段の画面ではなくここに持つ**（戻って開き直しても、選んだ場所・日付・題を消さない）
@MainActor
final class TripCreateModel: ObservableObject {

    enum Tab: Hashable { case wishlist, photos }

    /// 選んだ場所の鍵（選んだ順。最初に選んだ場所の地域から日を始める）
    @Published private(set) var selected: [String] = []
    /// 鍵 → 場所（行きたい場所・写真から選んだ場所・はじめから渡された場所）
    @Published private(set) var known: [String: TripDraft.Place] = [:]
    /// 「スクショから見つける」で足した場所（足した順。外しても一覧に残す）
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
            if !found.contains(where: { $0.id == place.id }) { found.append(place) }
            add(place)
        }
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

    var days: [[TripDraft.Place]] { TripDraft.plan(picked, dayCount: plannedDayCount) }
    var suggestedTitle: String { TripPicker.defaultTitle(TripPicker.grouped(picked)) }

    /// 日付の段の「下書きを見る」を押せるか
    var datesReady: Bool { !selected.isEmpty && (undated || start != nil) }

    /// 送る日付。日付を決めないときは送らない。帰着がまだなら出発と同じ日（日帰り）
    var sendDates: (start: String?, end: String?) {
        undated ? (nil, nil) : (start, end ?? start)
    }

    /// 保存する（題・日程・日付を1回で）。作れたらプランの ID、作れなければ nil（`error` に理由）。
    /// 下書きの段と、DM から作る流れの日付の段（2026-11-12）が同じここを通る
    func save(plans: TripPlansModel, environment: AppEnvironment) async -> String? {
        guard !picked.isEmpty, !saving, plans.busy == nil else { return nil }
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

// MARK: - ① 行き先を選ぶ

struct TripCreatePickStep: View {

    @ObservedObject var model: TripCreateModel
    let next: () -> Void

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var wishlist: WishlistStore
    @EnvironmentObject private var hidden: ModerationStore
    @ToastSender private var toasts

    @State private var index: [OfficialSpot] = []
    @State private var places: [DerivedSpot.Place] = []
    @State private var loaded = false
    @State private var failed = false
    /// 「もう一度試す」で読み直す
    @State private var attempt = 0
    /// 「スクショから見つける」（見つかった場所を、この行き先に足す）
    @State private var showScreenshots = false

    private var choices: [TripDraft.Place] {
        TripPlanText.choices(wishlistKeys: wishlist.spotIds, places: places, index: index)
            .map { TripDraft.place(for: $0.item, index: index, places: places) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                Text(L("行き先を選ぶ", "Choose places"))
                    .font(JPFont.screenTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .accessibilityAddTraits(.isHeader)
                // 読めなかったときは「0」と言わない（実際より少ない数を出さない）
                TripCreateTabs(tab: $model.tab, wishlistCount: loaded && !(failed && choices.isEmpty) ? choices.count : nil)
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.s)

            switch model.tab {
            case .wishlist:
                ScrollView {
                    VStack(alignment: .leading, spacing: JPSpace.s) {
                        VStack(spacing: 0) {
                            ScreenshotEntryRow { showScreenshots = true }
                            foundList
                        }
                        wishlistList
                    }
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.bottom, JPSpace.xl)
                }
            case .photos:
                TripPickerView(model: model.picker)
            }
        }
        .webScreen()
        .navigationTitle(L("旅行プランを作る", "New trip"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // 閉じるは左上（2026-11-13 owner 承認・#187・右上は決める操作だけ）
            ToolbarItem(placement: .cancellationAction) {
                SheetCloseButton().disabled(model.saving)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: next) {
                Text(Self.nextTitle(count: model.count))
                    .jpPillButton(.main(onPhoto: false))
            }
            .buttonStyle(.plain)
            .disabled(model.count == 0)
            .opacity(model.count == 0 ? TripStyle.disabledOpacity : 1)
            .accessibilityIdentifier("tripCreate.next")
            .jpBottomBar()
        }
        .navigationDestination(isPresented: $showScreenshots) { ScreenshotPlacesView(trip: model) }
        .task(id: attempt) {
            guard !loaded else { return }
            let fetchedIndex = try? await environment.spots.fetchIndex()
            let fetchedPhotos = try? await environment.gallery.fetchPhotos()
            // 撮影地の行は公開の写真を全部なめるので、主スレッドの外で作る（2026-12-14 軽量化・札 #899）。
            // 作り終えてから索引と一緒に入れる（それまでは今どおり読み込み中の骨組み）
            var fetchedPlaces: [DerivedSpot.Place]?
            if let fetchedPhotos {
                let snapshot = hidden.snapshot
                fetchedPlaces = await OffMain.run { DerivedSpot.allMergedBySlug(in: snapshot.visible(fetchedPhotos)) }
            }
            if let fetchedIndex { index = fetchedIndex }
            if let fetchedPlaces { places = fetchedPlaces }
            failed = fetchedIndex == nil || fetchedPhotos == nil
            loaded = true
        }
    }

    @ViewBuilder
    private var wishlistList: some View {
        let rows = choices
        if !loaded {
            JPLoadingState(kind: .rows)
        } else if rows.isEmpty && failed {
            ErrorBanner(title: L("行きたい場所を読み込めませんでした", "Couldn't load your saved places"),
                        message: Labels.Common.checkConnection) {
                loaded = false
                failed = false
                attempt += 1
            }
        } else if rows.isEmpty {
            EmptyState(title: L("行きたい場所はまだありません", "No saved places yet"),
                       message: L("写真を見て選ぶと、そのまま旅行プランの下書きになります",
                                  "Pick places by photo and they go straight into your trip."),
                       actionTitle: L("写真から選ぶ", "Pick by photo"),
                       action: { model.tab = .photos })
                .padding(.top, JPSpace.l)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text(L("いくつでも選べます。押し直すと外れます", "Pick as many as you like. Tap again to deselect."))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .padding(.bottom, JPSpace.xs)
                ForEach(rows) { choiceRow($0) }
            }
        }
    }

    /// スクショから足した場所（行きたい場所にある分は下の一覧に出るので、ここには出さない）
    @ViewBuilder
    private var foundList: some View {
        if !model.found.isEmpty {
            let wished = Set(choices.map(\.id))
            ForEach(model.found.filter { !wished.contains($0.id) }) { choiceRow($0) }
        }
    }

    private func choiceRow(_ place: TripDraft.Place) -> some View {
        TripChoiceRow(place: place, isOn: model.isSelected(place.id),
                      locked: model.isFull && !model.isSelected(place.id)) {
            if !model.toggle(place) {
                toasts.show(L("選べるのは\(TripPicker.pickMax)か所までです",
                              "You can pick up to \(TripPicker.pickMax) places."), kind: .failure)
            }
        }
    }

    /// 「5 か所で次へ」（0 のときは「次へ」）
    nonisolated static func nextTitle(count: Int) -> String {
        guard count > 0 else { return L("次へ", "Next") }
        return L("\(count)か所で次へ", count == 1 ? "Next with 1 place" : "Next with \(count) places")
    }
}

/// 「行きたい場所 12 ｜ 写真から選ぶ」（選んでいるタブは真鍮の字と下線・owner の好み「選んでいるタブ＝真鍮」）
struct TripCreateTabs: View {
    @Binding var tab: TripCreateModel.Tab
    let wishlistCount: Int?

    var body: some View {
        HStack(spacing: JPSpace.l) {
            item(.wishlist, L("行きたい場所", "Want to go"), count: wishlistCount)
            item(.photos, L("写真から選ぶ", "By photo"), count: nil)
            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
    }

    private func item(_ value: TripCreateModel.Tab, _ title: String, count: Int?) -> some View {
        let on = tab == value
        return Button { tab = value } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(on ? JPFont.bodyEmphasis : JPFont.body)
                if let count {
                    Text("\(count)").font(JPFont.meta)
                }
            }
            .foregroundStyle(on ? WebTheme.accent : WebTheme.text2)
            .frame(minHeight: WebTheme.minTapTarget)
            .overlay(alignment: .bottom) {
                if on { Rectangle().fill(WebTheme.accent).frame(height: 2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(value == .wishlist ? "tripCreate.tab.wishlist" : "tripCreate.tab.photos")
    }
}

/// 選ぶ行（板 TripPlanPick: 48 の枠の印 → 名前（撮影スポットは明朝）・県と市 → 選んだ印）
struct TripChoiceRow: View {
    let place: TripDraft.Place
    let isOn: Bool
    let locked: Bool
    /// 2行目を差し替える（DM の会話から作る下書きの「撮影スポット · 送られた写真から」・2026-11-12）。nil は県と市
    var detail: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: JPSpace.s) {
                Image(systemName: place.isSpot ? "mappin.and.ellipse" : "map")
                    .font(.system(size: 17))
                    .foregroundStyle(WebTheme.text2)
                    .frame(width: TripStyle.pickThumb, height: TripStyle.pickThumb)
                    .background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: JPRadius.s))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name)
                        .font(place.isSpot ? JPFont.rowTitle : JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.foreground)
                        .lineLimit(1)
                    if let detail {
                        Text(detail)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                    } else if let region = place.regionLabel {
                        Text(region)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                    } else if !place.isSpot {
                        Text(L("撮影地", "Photo location"))
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                    }
                }
                Spacer(minLength: JPSpace.xs)
                TripPickMark(isOn: isOn)
            }
            .padding(.vertical, JPSpace.xs)
            .frame(minHeight: TripStyle.pickRowMinHeight)
            .overlay(alignment: .bottom) {
                Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .opacity(locked ? 0.5 : 1)
        .accessibilityLabel([place.name, detail ?? place.regionLabel].compactMap { $0 }.joined(separator: L("、", ", ")))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityHint(isOn ? L("押すと外します", "Tap to deselect") : L("押すと選びます", "Tap to select"))
        .accessibilityIdentifier("tripCreate.choice")
    }
}

// MARK: - ② 日付

struct TripCreateDatesStep: View {

    @ObservedObject var model: TripCreateModel
    let next: () -> Void
    /// 下の主ボタンの字。nil は「下書きを見る」。DM の会話から作る流れは「旅行プランを作る」で、
    /// この段で保存まで進む（2026-11-12 判断・資料 2a の押す回数 4 回: 帯 → 日付を選ぶ → 休みの組 → 作る）
    var finishTitle: String? = nil

    @State private var month: (year: Int, month: Int) = TripCreateDatesStep.initialMonth(nil)
    /// 休みの組。**開いたときに1回だけ探す**（描き直しのたびに 120 日を見直さない・2026-11-12）
    @State private var pairs: [TripHolidays.Pair] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                Text(L("いつ行く？", "When are you going?"))
                    .font(JPFont.screenTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .accessibilityAddTraits(.isHeader)
                if let notice = model.startNotice {
                    Text(notice)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .accessibilityIdentifier("tripCreate.notice")
                }

                if model.undated {
                    undatedCard
                } else {
                    TripCalendar(month: $month, start: model.start, end: model.end,
                                 today: TripPlanText.ymd(pickedIn: .current, Date())) { day in
                        let next = TripDraft.tap(start: model.start, end: model.end, day: day)
                        model.start = next.start
                        model.end = next.end
                    }
                    holidayPairs
                    summary
                }

                Button {
                    model.undated.toggle()
                    if model.undated { model.dayCount = TripDraft.suggestedDayCount(places: model.count) }
                } label: {
                    Text(model.undated ? L("カレンダーで日付を選ぶ", "Pick dates on the calendar")
                                       : L("日付を決めずに、日数だけ選ぶ", "Choose the number of days instead"))
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.accent)
                        .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tripCreate.undated")
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.xl)
        }
        .webScreen()
        .navigationTitle(L("旅行プランを作る", "New trip"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            month = Self.initialMonth(model.start)
            if pairs.isEmpty { pairs = TripHolidays.pairs(from: TripPlanText.ymd(pickedIn: .current, Date())) }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: JPSpace.xxs) {
                if let error = model.error, finishTitle != nil {
                    Text(error)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("tripCreate.error")
                }
                Button(action: next) {
                    HStack(spacing: JPSpace.xs) {
                        if model.saving { ProgressView().tint(WebTheme.accentText) }
                        Text(finishTitle ?? L("下書きを見る", "See the draft"))
                    }
                    .jpPillButton(.main(onPhoto: false))
                }
                .buttonStyle(.plain)
                .disabled(!canGo)
                .opacity(canGo ? 1 : TripStyle.disabledOpacity)
                .accessibilityIdentifier(finishTitle == nil ? "tripCreate.toDraft" : "tripCreate.finish")
            }
            .jpBottomBar()
        }
        // 保存の最中は戻らせない（DM から作る流れはこの段で保存する）
        .navigationBarBackButtonHidden(model.saving)
    }

    private var canGo: Bool { model.datesReady && !model.saving }

    nonisolated static var holidayHeading: String { L("近くの休み", "Upcoming days off") }

    /// 休みの組（2026-11-12 資料 2a）。押すと出発と帰着の2日がまとめて入る。
    /// 選んでいる組は真鍮の字と縁（owner の好み「選んでいるもの＝真鍮」）、ほかは outline の縁に白の字。
    /// 見出しは「近くの休み」だけ（説明文に頼らない・2026-11-12 確かめ役の指摘。祝日を含む組もあるので「週末」と言わない）
    private var holidayPairs: some View {
        TripHolidayChips(pairs: pairs, start: model.start, end: model.end) { pair in
            model.choose(pair)
            month = Self.initialMonth(pair.start)
        }
    }

    /// 期間の1行と、割り振りの1行（選んでいないときは押し方）
    private var summary: some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            if let line = TripDraft.rangeLine(start: model.start, end: model.end) {
                Text(line)
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.foreground)
                Text(TripDraft.allocationNote(places: model.count, days: model.plannedDayCount ?? 1))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(L("出発の日を押し、続けて帰着の日を押してください", "Tap the day you leave, then the day you return."))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
            }
        }
        .padding(JPSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jpCardFace()
        .accessibilityElement(children: .combine)
    }

    private var undatedCard: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Stepper(value: $model.dayCount, in: 1...TripPlanService.daysMax) {
                Text(L("\(model.dayCount)日", Plural.count(model.dayCount, "day")))
                    .font(JPFont.figureLarge)
                    .foregroundStyle(WebTheme.foreground)
            }
            Text(TripDraft.allocationNote(places: model.count, days: model.dayCount))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(JPSpace.m)
        .jpCardFace()
    }

    nonisolated static func initialMonth(_ start: String?) -> (year: Int, month: Int) {
        if let (y, m, _) = TakenDay.ymd(start) { return (y, m) }
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: Date())
        return (c.year ?? 2026, c.month ?? 1)
    }
}

/// 1か月の暦（板の案: 日〜土・選んだ出発と帰着は白 94% の丸に墨の字・間は白 8% の帯）。
/// 押せる日は 44pt。今日より前の日は押せない
struct TripCalendar: View {
    @Binding var month: (year: Int, month: Int)
    let start: String?
    let end: String?
    /// 今日（`YYYY-MM-DD`）。これより前は押せない（`allowsPast` のときを除く）
    let today: String
    /// 今日より前の日も押せる（2026-11-16 判断: 日程の画面の「日付」のシート。帰ってきた旅や Web で作った過去の
    /// プランの日付を直せるように——前の端末の日付ピッカーも過去を選べた。作る流れは今どおり今日から）
    var allowsPast = false
    let tap: (String) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        VStack(spacing: JPSpace.xs) {
            HStack {
                arrow("chevron.left", L("前の月", "Previous month"), delta: -1)
                Spacer(minLength: 0)
                Text(L("\(String(month.year))年\(month.month)月", "\(monthTitle)"))
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.foreground)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                arrow("chevron.right", L("次の月", "Next month"), delta: 1)
                    .accessibilityIdentifier("tripCreate.nextMonth")
            }
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, w in
                    Text(w)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .frame(height: 24)
                        .accessibilityHidden(true)
                }
                ForEach(Array(TripDraft.monthGrid(year: month.year, month: month.month).enumerated()), id: \.offset) { _, day in
                    if let day {
                        cell(day)
                    } else {
                        Color.clear.frame(height: WebTheme.minTapTarget).accessibilityHidden(true)
                    }
                }
            }
        }
        .padding(JPSpace.s)
        .jpCardFace()
    }

    private var monthTitle: String {
        let names = ["January", "February", "March", "April", "May", "June", "July",
                     "August", "September", "October", "November", "December"]
        return "\(names[max(0, min(11, month.month - 1))]) \(month.year)"
    }

    private var weekdays: [String] {
        [L("日", "S"), L("月", "M"), L("火", "T"), L("水", "W"), L("木", "T"), L("金", "F"), L("土", "S")]
    }

    private func arrow(_ symbol: String, _ label: String, delta: Int) -> some View {
        Button {
            month = TripDraft.shiftMonth(year: month.year, month: month.month, by: delta)
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(WebTheme.text2)
                .webTappable()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// 端の日（出発・帰着）の丸（白 94%・`WebTheme.accentBackground`）。字は墨（`accentText`）
    static let endFill = WebTheme.accentBackground
    /// 間の日の帯（白 8%）
    static let insideFill = Color.white.opacity(0.08)

    private func cell(_ day: String) -> some View {
        let isEnd = day == start || day == (end ?? start)
        let inside = start.map { s in day > s && day < (end ?? s) } ?? false
        let past = !allowsPast && day < today
        let number = Int(day.suffix(2)) ?? 0
        return Button { tap(day) } label: {
            Text("\(number)")
                .font(JPFont.number(JPTypeScale.body, weight: isEnd ? .bold : .regular))
                .foregroundStyle(isEnd ? WebTheme.accentText : WebTheme.foreground)
                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                // 2026-11-14 判断（前回の点検の残り・板 04「選択中は白」「10px 以上の塗りの丸に真鍮を使わない」）:
                // **端の日は白 94% の丸に墨、間の日は白 8% の帯。** 前は真鍮の塗りの丸と真鍮 18% の帯で、
                // 下の真鍮の主ボタン「旅行プランを作る」と色が重なり、選んだ日が先に目に入らなかった
                .background {
                    if isEnd {
                        Circle().fill(Self.endFill).frame(width: 40, height: 40)
                    } else if inside {
                        Rectangle().fill(Self.insideFill)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(past)
        .opacity(past ? TripStyle.disabledOpacity : 1)
        .accessibilityLabel(TakenDay.label(day) ?? day)
        .accessibilityAddTraits(isEnd || inside ? .isSelected : [])
        .accessibilityIdentifier("tripCreate.day.\(day)")
    }
}

/// 休みの組のチップ（2026-11-12 資料 2a）。押すと出発と帰着の2日がまとめて入る。
/// 選んでいる組は真鍮の字と縁（owner の好み「選んでいるもの＝真鍮」）、ほかは outline の縁に白の字。
/// 見出しは「近くの休み」だけ（説明文に頼らない・2026-11-12 確かめ役の指摘。祝日を含む組もあるので「週末」と言わない）。
/// 作る流れの「いつ行く？」と、日程の画面の「日付」のシート（`TripPlanDatesSheet`）が同じものを使う（2026-11-16）
struct TripHolidayChips: View {
    let pairs: [TripHolidays.Pair]
    let start: String?
    let end: String?
    let choose: (TripHolidays.Pair) -> Void

    var body: some View {
        if !pairs.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                Text(eyebrow: TripCreateDatesStep.holidayHeading)
                    .jpEyebrow()
                    .foregroundStyle(WebTheme.accent)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: JPSpace.xs) {
                    ForEach(pairs) { pair in
                        let on = start == pair.start && end == pair.end
                        Button {
                            choose(pair)
                        } label: {
                            Text(pair.label)
                                .font(JPFont.footnote.weight(.semibold).monospacedDigit())
                                .foregroundStyle(on ? WebTheme.accent : WebTheme.foreground)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .padding(.horizontal, JPSpace.s)
                                .frame(minHeight: WebTheme.minTapTarget)
                                .overlay(Capsule().strokeBorder(on ? WebTheme.accent : WebTheme.outline,
                                                                lineWidth: JPStroke.hairline))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(TripHolidays.spoken(pair))
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityIdentifier("tripCreate.holiday.\(pair.start)")
                    }
                }
            }
        }
    }
}

/// 日程の画面の「日付」のシート（2026-11-16 判断・使い勝手の見直し A5）。作る流れの「いつ行く？」と同じ暦と近くの休み。
///
/// - 出発の日 → 帰着の日と2回押すと、**そのまま入れて閉じる**（休みのチップなら1回）。押す回数は欄を入れて 3（休み 2）。
///   前は出発と帰着の2つの欄で、端末の日付の選び方を2回開いていた（約9回）
/// - 1日だけ（日帰り）は、出発の日を押してから「決める」（同じ日をもう一度押しても日帰りで閉じる）
/// - 日付のあるプランは「日付を外す」で日付の無いプランに戻せる（前の欄の × と同じ。片方だけ外す道は無くした）
/// - 今日より前の日も押せる（`TripCalendar.allowsPast`）
/// - 決めた値は画面の `start`・`end` に入り、ほかの直しと同じく自動で保存する（共有したプランは仲間の変更に重ね直す）
struct TripPlanDatesSheet: View {
    let initialStart: String?
    let initialEnd: String?
    let apply: (_ start: String?, _ end: String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var start: String?
    @State private var end: String?
    @State private var month: (year: Int, month: Int)
    @State private var pairs: [TripHolidays.Pair] = []
    /// 決めて閉じている途中（2回目の押しで閉じるまでの一瞬に、もう一度押しても2度入れない）
    @State private var closing = false
    /// 次の押しは出発の選び直し（開いた時の日付が「出発だけ」・`restartsOnFirstTap`）
    @State private var restart: Bool

    init(start: String?, end: String?, apply: @escaping (_ start: String?, _ end: String?) -> Void) {
        initialStart = start
        initialEnd = end
        self.apply = apply
        _restart = State(initialValue: Self.restartsOnFirstTap(start: start, end: end))
        _start = State(initialValue: start)
        _end = State(initialValue: end)
        _month = State(initialValue: TripCreateDatesStep.initialMonth(start ?? end))
    }

    /// 押した日のあと、どうなるか（`TripDraft.tap` の続き）。出発と帰着がそろったら閉じる。
    /// `restart`: 開いた時に入っていた「出発だけ」の日付は、自分で今選んだ出発ではない（Web で作ったプランなど）。
    /// そのまま帰着の押しとして数えると、最初の1回で知らない期間が入って閉じてしまうので、最初の押しは出発の選び直しにする
    nonisolated static func tapped(start: String?, end: String?, day: String,
                                   restart: Bool = false) -> (start: String?, end: String?, closes: Bool) {
        if restart { return (day, nil, false) }
        let next = TripDraft.tap(start: start, end: end, day: day)
        return (next.start, next.end, next.start != nil && next.end != nil)
    }

    /// 開いた時に入っている日付が「出発だけ」なら、最初の押しは出発の選び直し（`tapped` の `restart`）
    nonisolated static func restartsOnFirstTap(start: String?, end: String?) -> Bool {
        start != nil && end == nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: JPSpace.m) {
                    TripHolidayChips(pairs: pairs, start: start, end: end) { pair in
                        start = pair.start
                        end = pair.end
                        month = TripCreateDatesStep.initialMonth(pair.start)
                        finish(pair.start, pair.end)
                    }
                    TripCalendar(month: $month, start: start, end: end,
                                 today: TripPlanText.ymd(pickedIn: .current, Date()), allowsPast: true) { day in
                        let next = Self.tapped(start: start, end: end, day: day, restart: restart)
                        restart = false
                        start = next.start
                        end = next.end
                        if next.closes { finish(next.start, next.end) }
                    }
                    if initialStart != nil || initialEnd != nil {
                        Button {
                            finish(nil, nil)
                        } label: {
                            Text(L("日付を外す", "Remove dates"))
                                .font(JPFont.body)
                                .foregroundStyle(WebTheme.text2)
                                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("tripPlan.dates.clear")
                    }
                }
                .padding(.horizontal, JPSpace.gutter)
                .padding(.top, JPSpace.xs)
                .padding(.bottom, JPSpace.l)
            }
            .webScreen()
            .navigationTitle(L("日付", "Dates"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                // 選んでいる期間（「12月16日（水）〜 17日（木）」・模型の右上の小さい字）
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text(L("日付", "Dates")).font(JPFont.bodyEmphasis).foregroundStyle(WebTheme.foreground)
                        Text(TripDraft.rangeLine(start: start, end: end) ?? L("出発の日を押してください", "Tap the day you leave"))
                            .font(JPFont.caption.monospacedDigit())
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .safeAreaInset(edge: .bottom) {
                // 1日だけの旅（出発だけ押した）を決める。写真の無い画面の主ボタンは真鍮の塗りに墨（owner の好み・
                // 2026-11-16 判断: 模型は白の主ボタンだったが、CLAUDE.md の owner の好みを先にする）
                Button {
                    finish(start, end ?? start)
                } label: {
                    Text(L("決める", "Done")).jpPillButton(.main(onPhoto: false))
                }
                .buttonStyle(.plain)
                .disabled(start == nil || closing)
                .opacity(start == nil ? TripStyle.disabledOpacity : 1)
                .accessibilityIdentifier("tripPlan.dates.done")
                .jpBottomBar()
            }
        }
        .onAppear {
            if pairs.isEmpty { pairs = TripHolidays.pairs(from: TripPlanText.ymd(pickedIn: .current, Date())) }
        }
    }

    /// 入れて閉じる。選んだ日が見えるよう、閉じるのを少し待つ
    private func finish(_ s: String?, _ e: String?) {
        guard !closing else { return }
        closing = true
        apply(s, e)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 250_000_000)
            dismiss()
        }
    }
}

// MARK: - ③ 下書き

struct TripCreateDraftStep: View {

    @ObservedObject var model: TripCreateModel
    @ObservedObject var plans: TripPlansModel
    let onSaved: (String) -> Void

    @EnvironmentObject private var environment: AppEnvironment
    @State private var index: [OfficialSpot] = []

    var body: some View {
        let days = model.days
        let dates = model.sendDates
        let numbers = TripStyle.stopNumbers(days.map(\.count))
        return ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                VStack(alignment: .leading, spacing: JPSpace.xs) {
                    Text(eyebrow: L("下書き", "Draft"))
                        .jpEyebrow()
                        .foregroundStyle(WebTheme.accent)
                    // 題（行き先から案を出す・直せる）
                    JPTextField(model.suggestedTitle, text: $model.title)
                        .font(JPFont.screenTitle)
                        .foregroundStyle(WebTheme.foreground)
                        .submitLabel(.done)
                        .onChange(of: model.title) { old, new in
                            let kept = PostLimits.limited(old: old, new: new, limit: TripPlanService.titleMax)
                            if kept != new { model.title = kept }
                        }
                        .accessibilityLabel(L("旅行プランのタイトル", "Trip title"))
                        .accessibilityIdentifier("tripCreate.title")
                    // 並べた理由（入っていないものは「入っていません」）。細かい点は使い方へ（2026-12-10）
                    VStack(alignment: .leading, spacing: 0) {
                        Text(TripDraft.explanation)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                            .fixedSize(horizontal: false, vertical: true)
                        MoreInfoLink(TripDraft.explanationMoreInfo)
                    }
                }

                if let error = model.error {
                    Text(error)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.danger)
                        .accessibilityIdentifier("tripCreate.error")
                }

                ForEach(Array(days.enumerated()), id: \.offset) { di, day in
                    daySection(di, day, start: dates.start, end: dates.end,
                               numbers: numbers.indices.contains(di) ? numbers[di] : [])
                }
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.xl)
        }
        .webScreen()
        .navigationTitle(L("旅行プランを作る", "New trip"))
        .navigationBarTitleDisplayMode(.inline)
        // 保存の最中は戻らせない（戻ってもう一度保存すると、作る途中のプランと重なる）
        .navigationBarBackButtonHidden(model.saving)
        .task {
            // 日の出・日の入りの時刻帯（行の `timeZone`）。取れなければ国の表で決める（`SunTimes.timeZone`）
            guard index.isEmpty else { return }
            let fetched = try? await environment.spots.fetchIndex()
            if let fetched { index = fetched }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: JPSpace.xxs) {
                Button(action: save) {
                    HStack(spacing: JPSpace.xs) {
                        if model.saving { ProgressView().tint(WebTheme.accentText) }
                        Text(L("旅行プランを保存", "Save trip"))
                    }
                    .jpPillButton(.main(onPhoto: false))
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
                .opacity(canSave ? 1 : TripStyle.disabledOpacity)
                .accessibilityIdentifier("tripCreate.save")
                Text(L("保存したあとも並べ替えられます", "You can rearrange it after saving."))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
            }
            .jpBottomBar()
        }
    }

    private func daySection(_ di: Int, _ day: [TripDraft.Place], start: String?, end: String?,
                            numbers: [Int]) -> some View {
        let ymd = TripPlanText.dayDate(index: di, day: TripDay(), start: start, end: end)
        let spots = day.compactMap { place -> OfficialSpot? in
            guard case .spot(let id, _) = place.item else { return nil }
            return index.first { $0.spotId == id }
        }
        let sun = TripDraft.sun(ymd: ymd, spots: spots)
        return VStack(alignment: .leading, spacing: JPSpace.xs) {
            JPEyebrowLine(TripPlanText.dayHeading(index: di, day: TripDay(), start: start, end: end))
            if let sun, let line = TripSunText.line(sun) {
                TripDayNote(text: [line, TripPicker.regionLabel(of: day)].compactMap { $0 }.joined(separator: "\u{2002}"),
                            symbol: "sun.max")
            }
            if let overlap = TripDraft.overlapNote(day.map(\.times)) {
                TripDayNote(text: overlap, symbol: "exclamationmark.circle", strong: true)
            }
            VStack(spacing: 0) {
                if day.isEmpty {
                    Text(L("まだ何も入っていません。保存したあと、日程の画面で入れられます。",
                           "Nothing planned. You can add places after saving."))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text3)
                        .frame(maxWidth: .infinity, minHeight: JPHeight.row, alignment: .leading)
                }
                ForEach(Array(day.enumerated()), id: \.element.id) { ii, place in
                    if ii > 0 { Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline) }
                    row(place, number: numbers.indices.contains(ii) ? numbers[ii] : ii + 1)
                }
            }
            .padding(.horizontal, JPSpace.m)
            .jpCardFace()
        }
    }

    private func row(_ place: TripDraft.Place, number: Int) -> some View {
        HStack(spacing: JPSpace.xs) {
            TripStopLabel(number: number, name: place.name, isSpot: place.isSpot,
                          timeChips: TripDraft.timeChips(place.times))
            if let photo = spotPhoto(place) {
                Color.clear
                    .frame(width: 44, height: 44)
                    // 44pt の枠なので縮小版（読めなければ元の画像・`SpotThumbImage`）
                    .overlay(SpotThumbImage(image: photo))
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs + 2))
                    .accessibilityHidden(true)
            }
            // **この下書きから外すだけ**（「行きたい」には残る）。保存の間は外させない
            Button {
                guard !model.saving else { return }
                model.remove(place.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.subheadline)
                    .foregroundStyle(WebTheme.text3)
                    .webTappable()
            }
            .buttonStyle(.plain)
            .disabled(model.saving)
            .accessibilityLabel(L("「\(place.name)」をこの下書きから外す", "Remove \(place.name) from this draft"))
        }
    }

    private func spotPhoto(_ place: TripDraft.Place) -> SpotImage? {
        guard case .spot(let id, _) = place.item else { return nil }
        return index.first { $0.spotId == id }?.photo
    }

    private var canSave: Bool { !model.picked.isEmpty && !model.saving && plans.busy == nil }

    private func save() {
        guard canSave else { return }
        Task {
            if let made = await model.save(plans: plans, environment: environment) { onSaved(made) }
        }
    }
}
