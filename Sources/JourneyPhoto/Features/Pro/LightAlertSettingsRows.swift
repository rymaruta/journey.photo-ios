import SwiftUI
import UIKit

/// 設定の「通知」の札の「朝焼けの前の晩に知らせる」の入切（Pro・2026-10-09）。`PushSettingsGroup` の札の中に置く。
///
/// プロフィールの `lightAlert`（既定 受け取る）を部分更新で送る。**Pro でなければ押すと Pro の案内**（入切は動かさない）。
/// 2026-11-18 判断（案 B7）: **Pro でない人には入切をオフに見せる**（`LightAlertToggleRule.shownOn`）。
/// 前は既定の「受け取る」のままオンに見え、押すと Pro の案内が出た——オンなのに何も届かない形だった。
/// プロフィールが読めていない（圏外など）ときは出さない。
///
/// 2026-12-10 判断（設定の案 A・owner「推奨をさらにブラッシュアップしてから、それにしよう」）: 知らせの入切を「通知」の札に集めた。
/// 前は Pro の節の6行目で、お知らせの歯車から開く画面にも無かった。今週の予報を開く行（`LightForecastSettingsRow`）は
/// 「旅と写真」へ分けた。端末で通知が許可されていないときの帯は札が1つだけ出す（`PushSettingsGroup`）ので、ここでは出さない
struct LightAlertSettingsRows: View {

    /// 自分のプロフィール。読めていなければ nil
    let profile: UserProfile?
    /// プロフィールを読んでいる最中（行の場所に骨組みを置く。読み終えて現れた行が下を押し下げない・2026-12-10）
    var isLoading = false

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var store: StoreService
    @EnvironmentObject private var auth: AuthStore
    /// 通知が届く端末か（`LightAlertPushNotice`・2026-10-11）
    @EnvironmentObject private var push: PushCenter
    /// 通知を受け取るように切り替えている最中（二度押しで重ねて尋ねない）
    @State private var isTurningOnPush = false

    @State private var wants: Bool
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var paywall = ProPaywallGate()

    init(profile: UserProfile?, isLoading: Bool = false) {
        self.profile = profile
        self.isLoading = isLoading
        _wants = State(initialValue: profile?.wantsLightAlert ?? true)
    }

    /// Pro でないと分かっている（読めていない人には案内を出さない）
    private var knownNotPro: Bool { LightAlertSettingsText.knownNotPro(profile) }

    var body: some View {
        Group {
            if profile != nil {
                toggleRows
            } else if isLoading {
                JPCardDivider()
                SettingsRowSkeleton(trailing: .toggle)
            }
        }
        // 許可の段階を読む（設定の `.task` も読むが、こちらが先に描かれても「読んでいない」で止まらない）
        .task { if push.permission == .unknown { await push.refreshAuthorization() } }
        // 読み直したプロフィールに合わせる（Web で切り替えた分。送っている最中は送った値のまま）
        .onChange(of: profile?.wantsLightAlert) { _, now in
            if !isSaving, let now { wants = now }
        }
        .proPaywall($paywall)
    }

    @ViewBuilder
    private var toggleRows: some View {
        JPCardDivider()
        JPToggleRow(title: LightAlertSettingsText.toggleTitle, detail: LightAlertSettingsText.toggleDetail, pro: true,
                    isOn: binding)
            .disabled(isSaving)
            // Pro でない人は押すと Pro の案内（オフに見せる・押す前に何が起きるか言う）
            .accessibilityHint(knownNotPro ? ProPaywallGate.hint : "")
            .accessibilityIdentifier("settings.lightAlert")
        // 🔴 **通知が届かない端末では、オンに見えて何も来なかった**（既定がオン・2026-10-11）。
        // 板 Settings の「通知が切られています」の行と同じ形で、押すと直せる所へ進む。
        // 端末で許可されていない（断られた）ときは、すぐ上の札の帯（`PushSettingsGroup`）が言うので重ねない
        if let notice = LightAlertPushNotice.inNotificationsCard(wants: wants, knownNotPro: knownNotPro,
                                                                 permission: push.permission, enabled: push.isEnabled) {
            JPCardDivider()
            pushNoticeRow(notice)
        }
        if let errorMessage {
            Text(errorMessage)
                .font(.caption)
                .foregroundStyle(WebTheme.danger)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
        }
    }

    /// 「通知がオフのため届きません」の行（`PushOffNoticeRow`・すれちがいの設定と同じ部品）
    private func pushNoticeRow(_ notice: LightAlertPushNotice) -> some View {
        PushOffNoticeRow(notice: notice, isBusy: isTurningOnPush,
                         identifier: "settings.lightAlert.pushOff") {
            Task { await fixPush(notice) }
        }
    }

    /// 行を押した。まだ聞いていない・アプリでオフにした → 受け取る（必要なら OS が尋ねる）
    private func fixPush(_ notice: LightAlertPushNotice) async {
        guard notice == .turnOn, !isTurningOnPush else { return }
        isTurningOnPush = true
        defer { isTurningOnPush = false }
        // 断られたら `push.permission` が `.denied` になり、札の帯が設定アプリへの案内に替わる
        await push.enable()
    }

    /// 押された瞬間だけ受ける（`SettingsView.pushBinding` と同じ理由——画面から戻したときに送り直さない）
    private var binding: Binding<Bool> {
        Binding(get: { LightAlertToggleRule.shownOn(wants: wants, knownNotPro: knownNotPro) }, set: { on in
            guard !isSaving else { return }
            guard !knownNotPro else {
                paywall.open(store: store)
                return
            }
            let before = wants
            wants = on
            isSaving = true
            errorMessage = nil
            Task {
                defer { isSaving = false }
                do {
                    try await environment.profiles.update(ProfilePatch(lightAlert: on))
                    // 設定とお知らせの歯車の画面で、読んであるプロフィールを読み直させる（同じ入切が2か所で食い違わない）
                    auth.noteProfileChanged()
                } catch {
                    // 送れなければ元に戻す（入っているように見せて届かない／止めたつもりで届く、を作らない）
                    wants = before
                    errorMessage = LightAlertSettingsText.saveFailed(error)
                }
            }
        })
    }
}

/// 設定の「旅と写真」の「朝焼けと夕焼けの予報」の行（Pro・2026-10-09）。今週の予報の一覧（`LightForecastView`）を開く。
///
/// 2026-12-10 判断（設定の案 A）: 前は Pro の節の「光と天気の知らせ」で、行の名前と開く中身（今週の予報の一覧）がずれていた。
/// 「知らせ」は前の晩の入切のほう（`LightAlertSettingsRows`・「通知」の札）。**Pro でなければ押すと Pro の案内**。
/// プロフィールが読めていない（圏外など）ときも出す（Pro かは一覧が 403 で知る）
struct LightForecastSettingsRow: View {

    /// 自分のプロフィール。読めていなければ nil
    let profile: UserProfile?

    @EnvironmentObject private var store: StoreService
    @State private var paywall = ProPaywallGate()

    var body: some View {
        Group {
            if LightAlertSettingsText.knownNotPro(profile) {
                Button { paywall.open(store: store) } label: { label }
                    .buttonStyle(JPRowButtonStyle())
                    .accessibilityHint(ProPaywallGate.hint)
                    .accessibilityIdentifier("settings.lightForecast")
            } else {
                NavigationLink { LightForecastView() } label: { label }
                    .buttonStyle(JPRowButtonStyle())
                    .accessibilityIdentifier("settings.lightForecast")
            }
        }
        .proPaywall($paywall)
    }

    private var label: some View {
        JPRowLabel(title: LightForecastText.screenTitle, detail: L("行きたい場所の今週の予報を見る", "See this week\u{2019}s forecast for your wishlist places"),
                   pro: true)
    }
}

/// PRO の行から開く Pro の案内（`LightAlertSettingsRows`、`LightForecastSettingsRow`、`MapWishProLine` などが同じ形で使う。写しを作らない）。
/// 開いたときの届いた数を覚え、案内で Pro になったらプロフィールを読み直す（設定の `loadMyProfile`）
struct ProPaywallGate {
    /// 押すと案内が開く行の、読み上げの案内
    static var hint: String { L("Pro の案内を開きます", "Opens the Pro page") }

    var isShowing = false
    var deliveredAtOpen = 0

    @MainActor mutating func open(store: StoreService) {
        deliveredAtOpen = store.deliveredRevision
        isShowing = true
    }
}

private struct ProPaywallCover: ViewModifier {
    @Binding var gate: ProPaywallGate
    @EnvironmentObject private var store: StoreService
    @EnvironmentObject private var auth: AuthStore

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $gate.isShowing, onDismiss: {
            guard store.deliveredRevision != gate.deliveredAtOpen else { return }
            auth.noteProfileChanged()
        }) {
            PaywallView()
        }
    }
}

extension View {
    /// PRO の行の Pro の案内（`ProPaywallGate`）
    func proPaywall(_ gate: Binding<ProPaywallGate>) -> some View {
        modifier(ProPaywallCover(gate: gate))
    }
}

/// 「前の晩に知らせる」の入切の見え方（2026-11-18 判断・案 B7）
enum LightAlertToggleRule {
    /// オンに見せるか。**Pro でないと分かっている人には、届かないのでオンに見せない**
    /// （プロフィールの `lightAlert` の既定は「受け取る」なので、そのまま映すとオンに見えた）。
    /// プロフィールの値は変えない（Pro になったら、前に選んだ値のまま届く）
    static func shownOn(wants: Bool, knownNotPro: Bool) -> Bool {
        wants && !knownNotPro
    }
}

/// 「通知がオフのため届きません」の帯の見た目（v2 の板 Settings）
enum LightAlertSettingsStyle {
    /// 帯の説明の真鍮の濃さ（板: rgba(201,166,107,.85)）
    static let noticeDetailOpacity = 0.85
}

/// 入切の文言（テストで見張る）
enum LightAlertSettingsText {
    /// 「通知」の札の入切（2026-12-10 判断: 前は Pro の節の「前の晩に知らせる」。「通知」の札では何の知らせか言う）
    static var toggleTitle: String { L("朝焼けの前の晩に知らせる", "Sunrise alert") }
    /// 1行で言い切る（前は「…前の晩に。」で終わっていた）
    static var toggleDetail: String {
        L("行きたい場所で朝焼けが見えそうなとき", "The evening before a likely glow")
    }

    /// Pro でないと分かっている（読めていない人には案内を出さない。見本の予報を出す撮影の回は除く）
    static func knownNotPro(_ profile: UserProfile?) -> Bool {
        guard let profile else { return false }
        return !profile.isPro && LightForecastText.preview == nil
    }

    /// 送れなかったときの1行。圏外はそう言う
    static func saveFailed(_ error: Error) -> String {
        if case .unreachable = error as? APIError {
            return L("圏外のため切り替えられませんでした。電波の届く所でもう一度お試しください。",
                     "You\u{2019}re offline, so this couldn\u{2019}t be changed. Please try again with a signal.")
        }
        return L("切り替えられませんでした。もう一度お試しください。", "Couldn\u{2019}t change this. Please try again.")
    }
}
