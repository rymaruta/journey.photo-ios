import StoreKit
import SwiftUI

/// Pro の頁（板「journey.photo 最高の案」18m・2026-12-21）。Pro の人が設定の「Journey Photo Pro」かメニューの Pro を押すと開く。
///
///     ╭ Journey Photo Pro ─────────────╮   真鍮の縁の札（黒地の上だけの真鍮）
///     │ 次の更新 1月9日                │
///     │ App Store で管理               │
///     ╰────────────────────────────────╯
///     Pro で使えるもの   AI に頼む・AI で旅行プランを作る（今月 あと N回）・光と天気・前の晩の知らせ・圏外で開ける旅・
///                       特別な乗車券・旅のトランク
///     見せ方             名前の横のバッジ・サポーター証
///
/// 行はどれも設定やメニューにある行と同じ部品・同じ行き先（写しを作らない）。読めない数は出さない（「0」と言い切らない）。
/// Pro でないと分かっている人は Pro の案内（`PaywallView`）が開き、この頁には来ない（`ProStatusText.settingsAction`）。
/// まだ分からないまま開いた人には、読めるまで会員の中身を出さず、Pro でなければこの場で案内に替える（`ProPagePhase`・2026-12-27 判断。
/// 前は入っていない人にも「App Store で管理」の札が出たままだった）
struct ProPageView: View {

    /// 開いた側が読んでいたプロフィール（無ければこの頁で読む）
    let profile: UserProfile?

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var store: StoreService
    @EnvironmentObject private var pass: PassStore
    @ObservedObject private var trunkAvailability = TrunkAvailability.shared

    @State private var loaded: UserProfile?
    @State private var aiRemaining: Int?
    @State private var showManage = false
    /// プロフィールを読んでいる最中
    @State private var isReading = true

    private var shown: UserProfile? { loaded ?? profile }

    private var phase: ProPagePhase {
        ProPagePhase.of(isPro: shown?.isPro, isReading: isReading, state: store.subscription)
    }

    var body: some View {
        content
            .viewTypeBoundary()
            .manageSubscriptionsSheet(isPresented: $showManage)
            .task {
                await store.refreshSubscription()
            }
            .task(id: auth.userId) { await read() }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .paywall:
            // 案内は自分の「閉じる」を持つ。上の帯の戻ると2つ並べない
            PaywallView()
                .toolbar(.hidden, for: .navigationBar)
                .viewTypeBoundary()
        case .member:
            memberPage.viewTypeBoundary()
        case .loading:
            SettingsPage(ProPageText.title) { skeleton }.viewTypeBoundary()
        case .failed:
            SettingsPage(ProPageText.title) {
                ErrorBanner(message: Labels.Common.loadFailed, isBusy: isReading) { Task { await read() } }
            }
            .viewTypeBoundary()
        }
    }

    /// 読み込み中: 会員の札と、下の行の形
    private var skeleton: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.sectionSpacing) {
            JPBoneBar(width: 200, height: 24)
                .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
                .padding(.horizontal, 18)
                .background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: JPRadius.l))
            SettingsGroup(ProPageText.featuresTitle) {
                ForEach(0..<5, id: \.self) { row in
                    if row > 0 { JPCardDivider() }
                    SettingsRowSkeleton()
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("読み込み中", "Loading"))
    }

    private func read() async {
        guard auth.userId != nil else {
            isReading = false
            return
        }
        isReading = true
        let fresh = try? await environment.profiles.myProfile()
        if let fresh { loaded = fresh }
        guard !Task.isCancelled else { return }
        isReading = false
        // 旅行プランの AI の今月の残り（読むだけ・数えない）。読めなければ出さない
        let usage = try? await environment.tripAI.status()
        if let usage { aiRemaining = usage.remaining }
        await trunkAvailability.refresh(userId: auth.userId, service: environment.trunk)
    }

    private var memberPage: some View {
        SettingsPage(ProPageText.title) {
            membershipCard
            SettingsGroup(ProPageText.featuresTitle) {
                // 上の帯の「AI に頼む」と同じ全画面（`RootView` が出す。メニューの中から来た回は、メニューを閉じてから）
                Button { TabRouter.shared.openAsk() } label: {
                    JPRowLabel(title: AskEntry.title, value: ProPageText.askValue)
                }
                .buttonStyle(JPRowButtonStyle())
                .accessibilityIdentifier("proPage.ask")
                JPCardDivider()
                NavigationLink { TripPlansView() } label: {
                    JPRowLabel(title: ProPageText.aiTripTitle, value: ProPageText.aiRemaining(aiRemaining))
                }
                .buttonStyle(JPRowButtonStyle())
                .accessibilityIdentifier("proPage.aiTrips")
                JPCardDivider()
                LightForecastSettingsRow(profile: shown)
                LightAlertSettingsRows(profile: shown, isLoading: shown == nil)
                OfflineSavedSettingsRow(isPro: true)
                JPCardDivider()
                NavigationLink { PassCardPickView() } label: {
                    JPRowLabel(title: ProPageText.passTitle, value: ProPageText.passValue(faceStyle: pass.settings.faceStyle))
                }
                .buttonStyle(JPRowButtonStyle())
                .accessibilityIdentifier("proPage.pass")
                if TrunkEntryRule.shows(signedIn: auth.userId != nil, available: trunkAvailability.isAvailable) {
                    JPCardDivider()
                    NavigationLink {
                        MyNameLoader { name in TrunkView(ownerName: name) }
                    } label: {
                        JPRowLabel(title: TrunkEntryText.title, value: ProPageText.trunkValue)
                    }
                    .buttonStyle(JPRowButtonStyle())
                    .accessibilityIdentifier("proPage.trunk")
                }
            }
            if let shown {
                SettingsGroup(ProPageText.showTitle) {
                    ProShowRows(profile: shown)
                }
            }
        }
    }

    /// 上の札（板 18m: 真鍮の縁・Pro マーク・明朝 20 の名前・次の更新・App Store で管理）
    private var membershipCard: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            HStack(spacing: JPSpace.s) {
                ProMark(style: .iris, side: ProSettingsLayout.markSide)
                    .accessibilityHidden(true)
                Text(ProPageText.title)
                    .font(JPFont.display(JPTypeScale.stateTitle, relativeTo: .title3))
                    .foregroundStyle(WebTheme.text)
            }
            if let renewal = ProStatusText.renewalLine(isPro: shown?.isPro, state: store.subscription) {
                Text(renewal)
                    .font(JPFont.mono(13, relativeTo: .footnote))
                    .foregroundStyle(WebTheme.text2)
            }
            Button { showManage = true } label: {
                Text(ProPageText.manage)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.accent)
                    .webTappable(width: false, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("App Store で定期購入を管理します", "Manage your subscription in the App Store"))
            .accessibilityIdentifier("proPage.manage")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: JPRadius.l))
        .overlay {
            RoundedRectangle(cornerRadius: JPRadius.l)
                .stroke(WebTheme.accent.opacity(0.55), lineWidth: JPStroke.hairline)
        }
        .accessibilityElement(children: .contain)
    }
}
