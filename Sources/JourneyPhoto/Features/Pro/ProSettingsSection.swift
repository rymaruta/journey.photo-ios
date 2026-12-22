import StoreKit
import SwiftUI

/// 設定の「Pro」の節（板 43・2026-10-09）。
///
/// 2026-12-10 判断（設定の案 A）: 買う・見せるの3行だけにした。前の6行に混ざっていた今週の予報（`LightForecastSettingsRow`）と
/// 圏外で開ける旅（`OfflineSavedSettingsRow`）は「旅と写真」へ、前の晩の入切（`LightAlertSettingsRows`）は「通知」へ移した。
/// 1. 「Journey Photo Pro」（Pro マーク 24）。2行目は「次の更新 11月9日、App Store で管理」か、Pro でなければ値段。
///    Pro でないと読めたら押すと Pro の案内（板 63）、読めていなければ App Store の定期購入の管理。
///    Pro の人は Pro の頁（`ProPageView`・2026-12-21 板 18m）。管理は頁の上の札から
/// 2. 「名前の横のバッジ」。右の値は出しているバッジか「なし」（`ProStatusText.nameSideValue`）
/// 3. 「サポーター証」。右の値は「No. 0001」。**番号を持つ人だけ**なので節の最後（出なくてもほかの行が動かない）
///    （やめても番号は残るので、Pro でなくなっても出る・板 64 の注記）
///
/// **v2（2026-10-14・板 Settings）**: 節の見出しは真鍮の眉ラベル（`SettingsGroup`）。行の絵は外し、
/// 先頭の Pro の行の Pro マークだけ残す（`ProSettingsLayout.markSide`）
struct ProSettingsSection: View {

    /// 自分のプロフィール（読めていなければ nil＝Pro かどうか分からない。案内は出さない）
    let profile: UserProfile?
    /// プロフィールを読んでいる最中（行の場所に骨組みを置く。読み終えて行の中身が替わらない・2026-12-10）
    var isLoading = false

    @EnvironmentObject private var store: StoreService
    @State private var showPaywall = false
    @State private var showManage = false
    /// Pro の頁（Pro の人・板 18m）
    @State private var showPage = false

    /// Pro かどうか。プロフィールが読めていなければ nil（`ProStatusText.settingsAction` の注記）
    private var knownPro: Bool? { profile?.isPro }
    private var action: ProStatusText.SettingsAction {
        ProStatusText.settingsAction(isPro: knownPro, needsPayment: store.subscription?.needsPayment == true)
    }

    var body: some View {
        SettingsGroup(SettingsOutline.Part.pro.title) {
            if isLoading && profile == nil {
                SettingsRowSkeleton(leadingMark: true)
                JPCardDivider()
                SettingsRowSkeleton()
            } else {
                proRow
            }
            if let profile {
                ProShowRows(profile: profile, leadingDivider: true)
            }
        }
        .task {
            // 値段・次の更新日を出すため（読めなければ板の値段のまま）
            await store.loadProducts()
            await store.refreshSubscription()
        }
        .fullScreenCover(isPresented: $showPaywall) { PaywallView() }
        .manageSubscriptionsSheet(isPresented: $showManage)
        .navigationDestination(isPresented: $showPage) { ProPageView(profile: profile) }
    }

    private var proRow: some View {
        Button {
            switch action {
            case .manage: showManage = true
            case .paywall: showPaywall = true
            case .page: showPage = true
            }
        } label: {
            JPRowLabel(title: "Journey Photo Pro",
                       detail: ProStatusText.settingsDetail(isPro: knownPro, state: store.subscription,
                                                            monthlyPrice: store.product(.monthly)?.displayPrice),
                       icon: AnyView(ProMark(style: .iris, side: ProSettingsLayout.markSide)))
        }
        .buttonStyle(JPRowButtonStyle())
        .accessibilityHint(ProSettingsLayout.hint(action))
        .accessibilityIdentifier("settings.pro")
    }
}

/// Pro の「見せ方」の行（名前の横のバッジ・サポーター証）。設定の Pro の節と Pro の頁（`ProPageView`）が同じ行を使う
/// （2026-12-21 に設定の節から出した・写しを作らない）
struct ProShowRows: View {
    let profile: UserProfile
    /// 上に線を引くか（ほかの行の下に続けるとき）
    var leadingDivider = false

    @State private var showNameSide = false

    var body: some View {
        if leadingDivider { JPCardDivider() }
        Button { showNameSide = true } label: {
            JPRowLabel(title: NameSideText.title, detail: ProStatusText.nameSideDetail(profile),
                       value: ProStatusText.nameSideValue(profile))
        }
        .buttonStyle(JPRowButtonStyle())
        .accessibilityIdentifier("settings.nameSide")
        .sheet(isPresented: $showNameSide) { NameSideBadgeView(profile: profile) }
        if let supporter = profile.supporterInfo {
            JPCardDivider()
            NavigationLink { SupporterCardView(profile: profile) } label: {
                JPRowLabel(title: L("サポーター証", "Supporter card"),
                           value: ProStatusText.supporterValue(number: supporter.number))
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("settings.supporterCard")
        }
    }
}

/// 設定の Pro の節の見た目（v2 の板 Settings）
enum ProSettingsLayout {
    /// Pro の行の先頭の Pro マーク。板は 28 だが、行の絵の箱（`JPRowLabel` の幅 24）に収まる 24 にする
    /// （2026-10-14 判断: 箱を広げると、ほかの行と名前の頭がずれる）。15 以上なので大きい版（羽根の線あり）
    static let markSide: Double = 24

    /// Pro の行の読み上げの添え（押すと何が開くか）
    static func hint(_ action: ProStatusText.SettingsAction) -> String {
        switch action {
        case .manage: return L("App Store で定期購入を管理します", "Manage your subscription in the App Store")
        case .paywall: return L("Pro の案内を開きます", "Opens the Pro page")
        case .page: return L("Pro で使えるものと Pro の設定を開きます", "Opens what Pro includes and its settings")
        }
    }
}
