import SwiftUI

/// 管理画面の「AI の使用量」（管理者だけ・管理トップの「道具」から）。
///
/// 2026-12-18 判断（案 `iOS 管理画面案` の第2段階「AI の使用量」）: 上から、今月の全体（金額、上限、使った割合の棒）、
/// 1日ごとの推移（棒）、先月との比べ、利用者の内訳（押したときだけ読む）。読むだけで、上限を変える所は別の画面（設定の「AI の回数と金額」・`AdminAiConfigView`・2026-12-21）
/// （上限を変えるのは owner が決める）。上限の数は**サーバーが返した値をそのまま出す**（アプリの中に金額を書かない）。
/// 押す回数: 設定 → 管理画面 → AI の使用量の3回で数字に着く。
///
/// 読み込み中は骨組み、読めなかったときは「—」と「もう一度」（0 を出さない）、行が無い月は「記録がありません」。
/// 権限が無い（サーバーが 404）ときは「この機能は使えません」だけで、数も上限も出さない。
/// 上限が近いときの合図は、色（danger）だけでなく印（形）と文でも出す。棒の80%に切れ目を入れて、近さを形でも見せる
struct AdminAiUsageView: View {

    @EnvironmentObject private var environment: AppEnvironment

    var body: some View {
        AdminAiUsageScreen(service: environment.adminAiUsage)
    }
}

private struct AdminAiUsageScreen: View {

    @StateObject private var model: AdminAiUsageModel

    init(service: any AdminAiUsageServing) {
        _model = StateObject(wrappedValue: AdminAiUsageModel(service: service))
    }

    var body: some View {
        SettingsPage(AdminAiUsageText.title) {
            if model.phase == .unavailable {
                AdminUnavailableView()
            } else {
                monthCard
                if case .failed(let message) = model.phase { failedRow(message) }
                dailyCard
                compareCard
                if model.usage != nil { peopleSection }
            }
        }
        .refreshable { await model.load(force: true) }
        .task { await model.load() }
    }

    private var isLoading: Bool { model.phase == .loading }

    // MARK: 今月の全体

    private var monthCard: some View {
        let usage = model.usage
        let month = usage?.thisMonth
        let level = AdminAiUsageText.level(ratio: month?.usedRatio)
        return AdminAiCard(title: AdminAiUsageText.thisMonthHeader) {
            if isLoading {
                AdminAiSkeleton(width: 140, height: 28)
                AdminAiSkeleton(width: nil, height: 8)
            } else if usage != nil && month == nil {
                Text(AdminAiUsageText.noRecord)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) { heroCost(month); heroCap(usage, month) }
                    VStack(alignment: .leading, spacing: JPSpace.xxs) { heroCost(month); heroCap(usage, month) }
                }
                AdminAiUsageBar(ratio: month?.usedRatio, level: level)
                if let text = AdminAiUsageText.levelText(level), let symbol = AdminAiUsageText.levelSymbol(level) {
                    HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
                        Image(systemName: symbol).accessibilityHidden(true)
                        Text(text).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.danger)
                    .accessibilityIdentifier("admin.aiUsage.level")
                }
                AdminAiFigureRow(label: AdminAiUsageText.usedShare, value: AdminAiUsageText.percent(month?.usedRatio))
                AdminAiFigureRow(label: AdminAiUsageText.calls, value: AdminAiUsageText.callCount(month?.calls))
            }
            if let usage {
                Text(AdminAiUsageText.limitNote(usage.limits, fallbackGlobal: month?.capYen))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(AdminAiUsageText.dailyStopNote)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                if let asOf = AdminAiUsageText.asOf(usage.generatedAt) {
                    Text(asOf).font(JPFont.caption).foregroundStyle(WebTheme.text3)
                        .accessibilityIdentifier("admin.aiUsage.asOf")
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(isLoading ? "admin.aiUsage.loading" : "admin.aiUsage.month")
    }

    private func heroCost(_ month: AdminAiUsage.Month?) -> some View {
        Text(AdminAiUsageText.yen(month?.costYen))
            .font(JPFont.figureLarge)
            .foregroundStyle(month?.costYen == nil ? WebTheme.text3 : WebTheme.text)
    }

    private func heroCap(_ usage: AdminAiUsage?, _ month: AdminAiUsage.Month?) -> some View {
        Text("/ \(AdminAiUsageText.yen(usage.flatMap { AdminAiUsageText.globalCap($0, month: month) }))")
            .font(JPFont.footnote.monospacedDigit())
            .foregroundStyle(WebTheme.text3)
    }

    /// 読めなかったとき。数を 0 と見せず、何が起きたかと「もう一度」をその場に出す
    private func failedRow(_ message: String) -> some View {
        ErrorBanner(title: AdminAiUsageText.loadFailedTitle, message: message) {
            Task { await model.load(force: true) }
        }
        .accessibilityIdentifier("admin.aiUsage.retry")
    }

    // MARK: 1日ごとの推移

    private var dailyCard: some View {
        let month = model.usage?.thisMonth
        return AdminAiCard(title: AdminAiUsageText.dailyHeader) {
            if isLoading {
                AdminAiSkeleton(width: nil, height: AdminAiDailyChart.height)
            } else if let month, !month.days.isEmpty {
                AdminAiDailyChart(month: month)
                Text(AdminAiUsageText.chartSummary(month))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(AdminAiUsageText.gapNote)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
            } else {
                Text(model.usage == nil ? "—" : AdminAiUsageText.noRecord)
                    .font(JPFont.footnote)
                    .foregroundStyle(model.usage == nil ? WebTheme.text3 : WebTheme.text2)
            }
        }
        .accessibilityIdentifier("admin.aiUsage.daily")
    }

    // MARK: 先月との比べ

    private var compareCard: some View {
        let usage = model.usage
        let scale = max(usage?.thisMonth?.costYen ?? 0, usage?.lastMonth?.costYen ?? 0)
        return AdminAiCard(title: AdminAiUsageText.compareHeader) {
            if isLoading {
                AdminAiSkeleton(width: nil, height: 44)
            } else {
                AdminAiCompareRow(label: AdminAiUsageText.thisMonthSoFar, month: usage?.thisMonth, loaded: usage != nil, scale: scale)
                AdminAiCompareRow(label: AdminAiUsageText.lastMonthLabel, month: usage?.lastMonth, loaded: usage != nil, scale: scale)
            }
        }
        .accessibilityIdentifier("admin.aiUsage.compare")
    }

    // MARK: 利用者の内訳（押したときだけ読む）

    private var peopleSection: some View {
        AdminAiCard(title: AdminAiUsageText.peopleHeader) {
            switch model.peoplePhase {
            case .loaded(let people) where people.available:
                AdminAiFigureRow(label: AdminAiUsageText.usersWithUse, value: AdminAiUsageText.peopleCount(people.usersWithUse))
                AdminAiFigureRow(label: AdminAiUsageText.usersAtCostCap, value: AdminAiUsageText.peopleCount(people.usersAtCostCap))
                AdminAiFigureRow(label: AdminAiUsageText.tripCalls, value: AdminAiUsageText.callCount(people.tripCalls))
                AdminAiFigureRow(label: AdminAiUsageText.askCalls, value: AdminAiUsageText.callCount(people.askCalls))
                Text(AdminAiUsageText.peopleNote)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
            case .loaded:
                // 数えられなかった。人数を 0 と見せない
                Text(AdminAiUsageText.peopleUnavailable)
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text)
                    .accessibilityIdentifier("admin.aiUsage.peopleUnavailable")
                Text(AdminAiUsageText.peopleUnavailableDetail)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                peopleButton(title: AdminAiUsageText.retry)
            case .failed(let message):
                ErrorBanner(title: AdminAiUsageText.peopleFailedTitle, message: message) {
                    Task { await model.loadPeople() }
                }
            case .idle, .loading:
                Text(AdminAiUsageText.loadPeopleNote)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                peopleButton(title: model.peoplePhase == .loading ? L("読み込み中", "Loading") : AdminAiUsageText.loadPeople)
            }
        }
    }

    private func peopleButton(title: String) -> some View {
        Button { Task { await model.loadPeople() } } label: {
            Text(title).jpOutlineButton()
        }
        .buttonStyle(.plain)
        .disabled(model.peoplePhase == .loading)
        .accessibilityIdentifier("admin.aiUsage.loadPeople")
    }
}

// MARK: - 部品

/// 札（眉ラベルと中身）。管理トップの札と同じ地と角
private struct AdminAiCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            Text(eyebrow: title)
                .font(JPFont.eyebrow)
                .foregroundStyle(WebTheme.accent)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .padding(JPSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.l))
    }
}

/// 骨組み（形を変えない。数が入っても下が押し下げられない）
private struct AdminAiSkeleton: View {
    let width: CGFloat?
    let height: CGFloat

    var body: some View {
        Group {
            if let width {
                RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.surface4).frame(width: width, height: height)
            } else {
                RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.surface4).frame(height: height)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel(L("読み込み中", "Loading"))
    }
}

/// 左に名前、右に数（等幅）
private struct AdminAiFigureRow: View {
    let label: String
    let value: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: JPSpace.s) {
                name
                Spacer(minLength: JPSpace.xs)
                number.lineLimit(1)
            }
            VStack(alignment: .leading, spacing: JPSpace.xxs) { name; number }
        }
    }

    private var name: some View {
        Text(label).font(JPFont.footnote).foregroundStyle(WebTheme.text2)
    }

    private var number: some View {
        Text(value)
            .font(JPFont.mono(15, relativeTo: .subheadline))
            .foregroundStyle(value == "—" ? WebTheme.text3 : WebTheme.text)
    }
}

/// 使った割合の棒。上限が近い、達したときは danger。80% に切れ目を入れて、近さを形でも見せる
private struct AdminAiUsageBar: View {
    let ratio: Double?
    let level: AdminAiUsageLevel

    private static let height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(WebTheme.surface4)
                if let ratio, ratio > 0 {
                    Capsule()
                        .fill(level == .near || level == .reached ? WebTheme.danger : WebTheme.accent)
                        .frame(width: max(Self.height, geo.size.width * min(ratio, 1)))
                }
                Rectangle()
                    .fill(WebTheme.card)
                    .frame(width: 2, height: Self.height)
                    .offset(x: geo.size.width * AdminAiUsageText.nearRatio - 1)
            }
        }
        .frame(height: Self.height)
        .accessibilityHidden(true)
    }
}

/// 1日ごとの棒。**記録の無い日は空き**（0 の棒を描かない）。高さは金額
private struct AdminAiDailyChart: View {
    let month: AdminAiUsage.Month

    static let height: CGFloat = 72

    var body: some View {
        let slots = AdminAiUsageText.slots(month)
        let top = slots.compactMap { $0.entry?.costYen }.max() ?? 0
        VStack(spacing: JPSpace.xxs) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(slots, id: \.day) { slot in
                    bar(slot, top: top)
                }
            }
            .frame(height: Self.height, alignment: .bottom)
            .overlay(alignment: .bottom) {
                Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
            }
            HStack {
                Text(L("1日", "1")).font(JPFont.caption).foregroundStyle(WebTheme.text3)
                Spacer()
                Text(L("\(slots.count)日", "\(slots.count)")).font(JPFont.caption).foregroundStyle(WebTheme.text3)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AdminAiUsageText.chartSummary(month))
        .accessibilityIdentifier("admin.aiUsage.chart")
    }

    @ViewBuilder
    private func bar(_ slot: AdminAiDaySlot, top: Double) -> some View {
        if let entry = slot.entry {
            let cost = entry.costYen ?? 0
            let h = top > 0 ? max(2, Self.height * cost / top) : 2
            RoundedRectangle(cornerRadius: 1.5)
                .fill(WebTheme.accent)
                .frame(height: h)
                .frame(maxWidth: .infinity)
        } else {
            Color.clear.frame(maxWidth: .infinity)
        }
    }
}

/// 先月との比べの1行（名前、金額と回数、棒）。棒は2か月のうち多いほうに合わせる
private struct AdminAiCompareRow: View {
    let label: String
    let month: AdminAiUsage.Month?
    /// 答えを受け取れたか（読めなかったときは「—」、行が無いときは「記録がありません」）
    let loaded: Bool
    let scale: Double

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            if loaded && month == nil {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: JPSpace.s) { name; Spacer(minLength: JPSpace.xs); empty }
                    VStack(alignment: .leading, spacing: JPSpace.xxs) { name; empty }
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: JPSpace.s) { name; Spacer(minLength: JPSpace.xs); figures.lineLimit(1) }
                    VStack(alignment: .leading, spacing: JPSpace.xxs) { name; figures }
                }
            }
            if let cost = month?.costYen, scale > 0 {
                GeometryReader { geo in
                    Capsule().fill(WebTheme.accent).frame(width: max(4, geo.size.width * cost / scale))
                }
                .frame(height: 4)
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    var name: some View { Text(label).font(JPFont.footnote).foregroundStyle(WebTheme.text2) }
    var empty: some View { Text(AdminAiUsageText.noRecord).font(JPFont.footnote).foregroundStyle(WebTheme.text3) }
    var figures: some View {
        Text("\(AdminAiUsageText.yen(month?.costYen))  \(AdminAiUsageText.callCount(month?.calls))")
            .font(JPFont.mono(15, relativeTo: .subheadline))
            .foregroundStyle(WebTheme.text)
    }
}
