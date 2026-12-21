import SwiftUI

/// 管理画面の「AI の回数と金額」（管理者だけ・管理トップの「設定」から）。
///
/// 2026-12-21 ひゃんさん「管理画面で設定できること増やしたいな！」「まかせる」「進めていいよ」。案は「journey.photo 最高の案」の
/// 頁「管理画面」（案 AI の回数と金額）。上から、サーバーの AI を使うかのスイッチ、AI に頼むの回数、旅行プランの回数、月の金額の止め。
/// 押す回数: 設定 → 管理画面 → AI の回数と金額の3回で着き、変えて「保存する」。
///
/// 🔴 決められる範囲はサーバーが返す（1人の月は100円まで、全体の月は500円まで、回数は1以上で「上限なし」は無い）。
/// 範囲の外は保存を押せず、欄の下に何を直せばよいかを出す。正はサーバー（`api-user/src/aiConfig.ts`）。
/// 読み込み中は骨組み、読めなかったときは「もう一度」、権限が無い（404）ときは「この機能は使えません」だけ。
struct AdminAiConfigView: View {

    @EnvironmentObject private var environment: AppEnvironment

    var body: some View {
        AdminAiConfigScreen(service: environment.adminAiConfig)
    }
}

private struct AdminAiConfigScreen: View {

    let service: any AdminAiConfigServing

    @ToastSender private var toasts
    @State private var state: AdminAiConfigState?
    @State private var draft: AdminAiConfigDraft?
    @State private var loadError: String?
    @State private var unavailable = false
    @State private var isLoading = false
    @State private var isSaving = false

    var body: some View {
        SettingsPage(AdminAiConfigText.title) {
            if unavailable {
                AdminUnavailableView()
            } else if let loadError {
                ErrorBanner(title: AdminAiConfigText.loadFailed, message: loadError, isBusy: isLoading) {
                    Task { await load() }
                }
                .accessibilityIdentifier("admin.aiConfig.retry")
            } else if let state, let draft {
                content(state: state, draft: draft)
            } else {
                JPLoadingState(kind: .rows)
                    .accessibilityIdentifier("admin.aiConfig.loading")
            }
        }
        .task { await load() }
    }

    @ViewBuilder
    private func content(state: AdminAiConfigState, draft: AdminAiConfigDraft) -> some View {
        let bounds = state.bounds
        let check = draft.validate(bounds)

        SettingsGroup(nil) {
            JPToggleRow(title: AdminAiConfigText.serverAi, detail: AdminAiConfigText.serverAiDetail,
                        isOn: binding(\.serverAi))
                .accessibilityIdentifier("admin.aiConfig.serverAi")
        }

        SettingsGroup(AdminAiConfigText.askHeader) {
            AdminAiTierRow(name: AdminAiConfigText.free, kind: AdminAiConfigText.askHeader,
                           day: binding(\.askFreeDay), month: binding(\.askFreeMonth), id: "askFree")
            JPCardDivider()
            AdminAiTierRow(name: AdminAiConfigText.pro, kind: AdminAiConfigText.askHeader,
                           day: binding(\.askProDay), month: binding(\.askProMonth), id: "askPro")
        }

        SettingsGroup(AdminAiConfigText.tripHeader) {
            AdminAiTierRow(name: AdminAiConfigText.free, kind: AdminAiConfigText.tripHeader,
                           day: binding(\.tripFreeDay), month: binding(\.tripFreeMonth), id: "tripFree")
            JPCardDivider()
            AdminAiTierRow(name: AdminAiConfigText.pro, kind: AdminAiConfigText.tripHeader,
                           day: binding(\.tripProDay), month: binding(\.tripProMonth), id: "tripPro")
        }

        VStack(alignment: .leading, spacing: JPSpace.xs) {
            SettingsGroup(AdminAiConfigText.costHeader) {
                AdminAiYenRow(name: AdminAiConfigText.perPerson, text: binding(\.userCapYen),
                              maxYen: bounds.userCapMaxYen, id: "userCap")
                JPCardDivider()
                AdminAiYenRow(name: AdminAiConfigText.everyone, text: binding(\.globalCapYen),
                              maxYen: bounds.globalCapMaxYen, id: "globalCap")
            }
            Text(AdminAiConfigText.ceilingNote(bounds))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, JPSpace.xxs)
        }

        VStack(alignment: .leading, spacing: JPSpace.xs) {
            if case .failure(let message) = check {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("admin.aiConfig.invalid")
            }
            let canSave = AdminAiConfigDraft.canSave(check, saved: state.config) && !isSaving
            Button {
                if case .success(let config) = check { Task { await save(config) } }
            } label: {
                Text(isSaving ? AdminAiConfigText.saving : AdminAiConfigText.save)
                    .jpPillButton(.accent)
            }
            .buttonStyle(.plain)
            .disabled(!canSave)
            .opacity(canSave ? 1 : 0.4)
            .accessibilityIdentifier("admin.aiConfig.save")
            Text(AdminAiConfigText.appliesNote(bounds))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, JPSpace.xxs)
        }
    }

    /// 下書きの1項目への結びつけ（読み込む前は何もしない）
    private func binding<T>(_ key: WritableKeyPath<AdminAiConfigDraft, T>) -> Binding<T> {
        Binding(
            get: { draft![keyPath: key] },
            set: { draft?[keyPath: key] = $0 }
        )
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let loaded = try await service.load()
            state = loaded
            draft = AdminAiConfigDraft(loaded.config)
            loadError = nil
        } catch is CancellationError {
            return
        } catch {
            if AdminAccess.isUnavailable(error) {
                unavailable = true
                state = nil
                draft = nil
            } else {
                loadError = AdminAccess.failureMessage(error)
            }
        }
    }

    private func save(_ config: AdminAiConfig) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let saved = try await service.save(config)
            state = saved
            draft = AdminAiConfigDraft(saved.config)
            toasts.show(AdminAiConfigText.saved)
        } catch is CancellationError {
            return
        } catch {
            if AdminAccess.isUnavailable(error) {
                unavailable = true
            } else {
                // 打った値は残す（失敗しても下書きを消さない）
                toasts.show(AdminAiConfigText.saveFailed(AdminAccess.failureMessage(error)), kind: .failure)
            }
        }
    }
}

/// 無料か Pro の1行。名前と、1日と月の回数の欄
private struct AdminAiTierRow: View {
    let name: String
    let kind: String
    @Binding var day: String
    @Binding var month: String
    let id: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: JPSpace.s) {
                nameText
                Spacer(minLength: 0)
                fields
            }
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                nameText
                fields
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: JPRowStyle.rowMinHeight)
    }

    private var nameText: some View {
        Text(name)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(WebTheme.text)
    }

    private var fields: some View {
        HStack(spacing: JPSpace.s) {
            AdminAiNumberField(prefix: AdminAiConfigText.perDay, suffix: AdminAiConfigText.times, text: $day,
                               spoken: AdminAiConfigText.spokenDay(kind: kind, tier: name))
                .accessibilityIdentifier("admin.aiConfig.\(id).day")
            AdminAiNumberField(prefix: AdminAiConfigText.perMonth, suffix: AdminAiConfigText.times, text: $month,
                               spoken: AdminAiConfigText.spokenMonth(kind: kind, tier: name))
                .accessibilityIdentifier("admin.aiConfig.\(id).month")
        }
    }
}

/// 金額の1行（円）。右に「最大 100円」
private struct AdminAiYenRow: View {
    let name: String
    @Binding var text: String
    let maxYen: Int
    let id: String

    var body: some View {
        HStack(spacing: JPSpace.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(WebTheme.text)
                Text(AdminAiConfigText.maxYen(maxYen))
                    .font(JPRowStyle.detailFont)
                    .foregroundStyle(JPRowStyle.detailColor)
            }
            Spacer(minLength: 0)
            AdminAiNumberField(prefix: nil, suffix: AdminAiConfigText.yen, text: $text,
                               spoken: AdminAiConfigText.spokenYen(name))
                .accessibilityIdentifier("admin.aiConfig.\(id)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: JPRowStyle.rowMinHeight)
    }
}

/// 数だけを打つ小さな欄（「1日」[20]「回」）。押せる高さは 44
private struct AdminAiNumberField: View {
    let prefix: String?
    let suffix: String
    @Binding var text: String
    let spoken: String

    var body: some View {
        HStack(spacing: 4) {
            if let prefix {
                Text(prefix)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .accessibilityHidden(true)
            }
            JPTextField("0", text: $text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .font(.subheadline.monospacedDigit())
                .accessibilityLabel(spoken)
                .frame(width: 44)
                .jpFieldBox(height: 44)
                .frame(width: 72)
            Text(suffix)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .accessibilityHidden(true)
        }
    }
}

/// 画面の上の下書き（欄は字で持つ）と、保存してよいかの決まり（試験で確かめる）
struct AdminAiConfigDraft: Equatable {
    var serverAi: Bool
    var askFreeDay: String
    var askFreeMonth: String
    var askProDay: String
    var askProMonth: String
    var tripFreeDay: String
    var tripFreeMonth: String
    var tripProDay: String
    var tripProMonth: String
    var userCapYen: String
    var globalCapYen: String

    init(_ c: AdminAiConfig) {
        serverAi = c.serverAi
        askFreeDay = String(c.limits.ask.free.day)
        askFreeMonth = String(c.limits.ask.free.month)
        askProDay = String(c.limits.ask.pro.day)
        askProMonth = String(c.limits.ask.pro.month)
        tripFreeDay = String(c.limits.trip.free.day)
        tripFreeMonth = String(c.limits.trip.free.month)
        tripProDay = String(c.limits.trip.pro.day)
        tripProMonth = String(c.limits.trip.pro.month)
        userCapYen = String(c.userCapYen)
        globalCapYen = String(c.globalCapYen)
    }

    enum Check: Equatable {
        case success(AdminAiConfig)
        case failure(String)
    }

    /// 欄の字を数に読む（全角の数字も読む。空や数でない字は nil）
    static func number(_ text: String) -> Int? {
        let half = text.trimmingCharacters(in: .whitespaces)
            .applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text
        guard !half.isEmpty, half.allSatisfy(\.isASCII), half.allSatisfy(\.isNumber) else { return nil }
        return Int(half)
    }

    /// 範囲の中か確かめて、送る形にする。外なら、何を直せばよいかの文
    func validate(_ b: AdminAiConfigBounds) -> Check {
        func limit(_ dayText: String, _ monthText: String, _ label: String) -> Result<AdminAiLimit, CheckError> {
            guard let day = Self.number(dayText), let month = Self.number(monthText) else {
                return .failure(CheckError(AdminAiConfigText.needNumber(label)))
            }
            guard (1...b.dayMax).contains(day), (1...b.monthMax).contains(month) else {
                return .failure(CheckError(AdminAiConfigText.countRange(label, b)))
            }
            guard day <= month else { return .failure(CheckError(AdminAiConfigText.dayOverMonth(label))) }
            return .success(AdminAiLimit(day: day, month: month))
        }
        do {
            let ask = AdminAiConfigText.askHeader, trip = AdminAiConfigText.tripHeader
            let free = AdminAiConfigText.free, pro = AdminAiConfigText.pro
            let limits = AdminAiLimits(
                ask: AdminAiTierLimits(free: try limit(askFreeDay, askFreeMonth, "\(ask)の\(free)").get(),
                                       pro: try limit(askProDay, askProMonth, "\(ask)の\(pro)").get()),
                trip: AdminAiTierLimits(free: try limit(tripFreeDay, tripFreeMonth, "\(trip)の\(free)").get(),
                                        pro: try limit(tripProDay, tripProMonth, "\(trip)の\(pro)").get()))
            guard let user = Self.number(userCapYen), (1...b.userCapMaxYen).contains(user) else {
                return .failure(AdminAiConfigText.yenRange(AdminAiConfigText.perPerson, b.userCapMaxYen))
            }
            guard let global = Self.number(globalCapYen), (1...b.globalCapMaxYen).contains(global) else {
                return .failure(AdminAiConfigText.yenRange(AdminAiConfigText.everyone, b.globalCapMaxYen))
            }
            return .success(AdminAiConfig(limits: limits, userCapYen: user, globalCapYen: global, serverAi: serverAi))
        } catch let e as CheckError {
            return .failure(e.message)
        } catch {
            return .failure(AdminAiConfigText.saveFailed(""))
        }
    }

    /// 保存できるか（範囲の中で、保存してある設定から変えたときだけ）
    static func canSave(_ check: Check, saved: AdminAiConfig) -> Bool {
        guard case .success(let config) = check else { return false }
        return config != saved
    }

    struct CheckError: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }
}

enum AdminAiConfigText {
    static var title: String { L("AI の回数と金額", "AI limits and cost") }
    static var detail: String { L("回数の上限、1人と全体の月の金額", "Usage limits and monthly cost caps") }
    static var settingsHeader: String { L("設定", "Settings") }
    static var loadFailed: String { L("設定を読み込めませんでした", "Couldn't load the settings") }
    static var serverAi: String { L("サーバーの AI を使う", "Use the server AI") }
    static var serverAiDetail: String {
        L("切ると、みんなの答えは端末の AI だけになります（費用は0円）。端末の AI が無い iPhone では「AI に頼む」が休みになります",
          "When off, answers come only from the on-device AI (no cost). On iPhones without it, Ask AI pauses.")
    }
    static var askHeader: String { L("AI に頼む", "Ask AI") }
    static var tripHeader: String { L("旅行プラン", "Trip plans") }
    static var costHeader: String { L("月の金額の止め", "Monthly cost caps") }
    static var free: String { L("無料", "Free") }
    static var pro: String { L("Pro", "Pro") }
    static var perPerson: String { L("1人あたり", "Per person") }
    static var everyone: String { L("全体", "Everyone") }
    static var perDay: String { L("1日", "Day") }
    static var perMonth: String { L("月", "Month") }
    static var times: String { L("回", "") }
    static var yen: String { L("円", "yen") }
    static var save: String { L("保存する", "Save") }
    static var saving: String { L("保存中…", "Saving…") }
    static var saved: String { L("保存しました。1分ほどで効きます", "Saved. It takes effect within a minute.") }
    static func saveFailed(_ reason: String) -> String {
        reason.isEmpty ? L("保存できませんでした", "Couldn't save") : L("保存できませんでした。\(reason)", "Couldn't save. \(reason)")
    }
    static func maxYen(_ yen: Int) -> String { L("最大 \(yen)円", "Up to \(yen) yen") }
    static func ceilingNote(_ b: AdminAiConfigBounds) -> String {
        L("1人は\(b.userCapMaxYen)円、全体は\(b.globalCapMaxYen)円より上にはできません。回数を「上限なし」にもできません。管理者の回数は Pro と同じです",
          "Per person can't go above \(b.userCapMaxYen) yen, everyone above \(b.globalCapMaxYen) yen. Limits can't be removed. Admins share the Pro limits.")
    }
    static func appliesNote(_ b: AdminAiConfigBounds) -> String {
        let s = b.appliesWithinSeconds ?? 60
        return s >= 60 ? L("保存すると、\(s / 60)分ほどでみんなに効きます", "Takes effect for everyone within \(s / 60) min.")
            : L("保存すると、\(s)秒ほどでみんなに効きます", "Takes effect for everyone within \(s) sec.")
    }
    static func needNumber(_ label: String) -> String { L("\(label)の回数を数字で入れてください", "Enter numbers for \(label)") }
    static func countRange(_ label: String, _ b: AdminAiConfigBounds) -> String {
        L("\(label)は、1日は1〜\(b.dayMax)回、月は1〜\(b.monthMax)回にしてください",
          "\(label): 1–\(b.dayMax) a day and 1–\(b.monthMax) a month")
    }
    static func dayOverMonth(_ label: String) -> String {
        L("\(label)の1日の回数が、月の回数より多くなっています", "\(label): the daily limit is above the monthly limit")
    }
    static func yenRange(_ label: String, _ max: Int) -> String {
        L("\(label)の金額は、1〜\(max)円にしてください", "\(label): 1–\(max) yen")
    }
    static func spokenDay(kind: String, tier: String) -> String { L("\(kind)、\(tier)の1日の回数", "\(kind), \(tier), per day") }
    static func spokenMonth(kind: String, tier: String) -> String { L("\(kind)、\(tier)の月の回数", "\(kind), \(tier), per month") }
    static func spokenYen(_ name: String) -> String { L("\(name)の月の金額（円）", "\(name) monthly cap in yen") }
}
