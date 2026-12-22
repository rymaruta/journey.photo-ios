import StoreKit
import SwiftUI

/// Pro の頁（板「journey.photo 最高の案」18m・2026-12-21）。Pro の人が設定の「Journey Photo Pro」かメニューの Pro を押すと開く。
///
///     ╭ Journey Photo Pro ─────────────╮   真鍮の縁の札（黒地の上だけの真鍮）
///     │ 次の更新 1月9日                │
///     │ App Store で管理               │
///     ╰────────────────────────────────╯
///     Pro で使えるもの   AI で旅行プランを作る（今月 あと N回）・光と天気・前の晩の知らせ・圏外で開ける旅・
///                       特別な乗車券・旅のトランク
///     見せ方             名前の横のバッジ・サポーター証
///
/// 行はどれも設定やメニューにある行と同じ部品・同じ行き先（写しを作らない）。読めない数は出さない（「0」と言い切らない）。
/// Pro でない人は今までどおり Pro の案内（`PaywallView`）で、この頁には来ない（`ProStatusText.settingsAction`）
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

    private var shown: UserProfile? { loaded ?? profile }

    var body: some View {
        SettingsPage(ProPageText.title) {
            membershipCard
            SettingsGroup(ProPageText.featuresTitle) {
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
        .manageSubscriptionsSheet(isPresented: $showManage)
        .task {
            await store.refreshSubscription()
        }
        .task(id: auth.userId) {
            guard auth.userId != nil else { return }
            let fresh = try? await environment.profiles.myProfile()
            if let fresh { loaded = fresh }
            // 旅行プランの AI の今月の残り（読むだけ・数えない）。読めなければ出さない
            let usage = try? await environment.tripAI.status()
            if let usage { aiRemaining = usage.remaining }
            await trunkAvailability.refresh(userId: auth.userId, service: environment.trunk)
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
