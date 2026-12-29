import SwiftUI
import UIKit

/// 設定の「通知」の札（プッシュ通知の入切・朝焼けの前の晩の入切・許可されていないときの帯）。
///
/// 2026-11-18 判断（案 B7・owner「まかせる」）: お知らせ（ベル）の画面の歯車から、設定のいちばん上ではなく
/// **お知らせの入切だけの画面**（`NotificationSettingsPage`）を開く。設定の画面と同じ札を2か所で使うので、
/// 入切の状態と処理を `SettingsView` からここへ移した（写しを作らない）。
/// 種類ごとの入切（あなたの旅／コメント、返信、フォロー／いいね・板 Settings）はサーバーに利用者ごとの好みが要るので、
/// まだ無い（作るときはこの札に足す）
///
/// 2026-12-10 判断（設定の案 A・owner「推奨をさらにブラッシュアップしてから、それにしよう」）:
/// - 知らせの入切を全部ここに集めた（朝焼けの前の晩の入切 `LightAlertSettingsRows` は Pro の節から移した）。
///   お知らせの歯車から開く画面にも同じ2行が出る
/// - 端末で通知が許可されていないときは、押すと iPhone の設定の通知の所が開く帯（`PushOffNoticeRow`・`.notAllowed`）。
///   前は押したあとに「iPhone の「設定 → 通知 → Journey Photo」から許可してください」の文が出るだけで、アプリを出て4回押した
struct PushSettingsGroup: View {

    /// 眉ラベル（設定の画面では「通知」。お知らせだけの画面では題と重なるので nil）
    let title: String?
    /// 自分のプロフィール（朝焼けの入切に使う。読めていなければ nil で、その行を出さない）
    let profile: UserProfile?
    /// プロフィールを読んでいる最中（朝焼けの行の場所に骨組みを置く）
    var profileLoading = false

    @EnvironmentObject private var push: PushCenter
    @Environment(\.openURL) private var openURL
    @State private var wantsPush = false
    /// 切り替えている最中。二度押しで登録と解除が交差しないようにする
    @State private var isApplying = false

    var body: some View {
        SettingsGroup(title) {
            JPToggleRow(title: L("プッシュ通知を受け取る", "Push notifications"),
                        detail: L("いいね、コメント、返信などを知らせます", "Likes, comments, replies and more"),
                        isOn: pushBinding)
                .disabled(isApplying)
                .accessibilityIdentifier("settings.push")
            if PushSettingsRule.showsNotAllowedBand(permission: push.permission) {
                // **端末の許可は取り消せない。** 断られたあとは設定アプリへ行ってもらうしかないので、
                // 押すとそこが開く帯にする（黙って戻るだけだと「押しても何も起きない」に見える）
                JPCardDivider()
                PushOffNoticeRow(notice: .notAllowed, identifier: "settings.push.notAllowed") {
                    push.willOpenSystemSettings()
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            }
            if let message = push.errorMessage {
                JPCardDivider()
                note(message, color: WebTheme.danger)
            }
            // 朝焼けの前の晩に知らせる（Pro）。プロフィールが読めたときだけ（`LightAlertSettingsRows`）
            LightAlertSettingsRows(profile: profile, isLoading: profileLoading)
        }
        .task {
            await push.refreshAuthorization()
            // **本人の意思で見る。** 「預けられたか」で見ると、
            // シミュレータや圏外では必ず false になり、画面に入り直す
            // たびにオフへ戻る。端末の許可だけで見ると、オフにしたのに
            // 復活する（OS の許可は残る）
            wantsPush = push.isEnabled && push.isAuthorized
        }
        // **iOS の設定で許可を変えて戻ったら合わせ直す。** 開いたまま通知を切って戻ると、
        // 前面に戻ったときの読み直しで `isAuthorized` は倒れるのに、トグルが「入」のまま残った。
        // 切り替えの最中（`isApplying`）は `apply` が決めるので触らない。
        // 案内どおり許可して戻ったら、「許可されていません」の帯も下りる（`push.permission` を読み直すので）
        .onChange(of: push.isAuthorized) { _, authorized in
            guard !isApplying else { return }
            wantsPush = push.isEnabled && authorized
        }
        // **ほかの所から「受け取る」にしたときも合わせる**（Pro の「朝焼けの前の晩に知らせる」の
        // 「通知がオフのため届きません」を押した・2026-10-11）。端末の許可が前から
        // あると `isAuthorized` は変わらず、上だけではトグルが「切」のまま残る
        .onChange(of: push.isEnabled) { _, enabled in
            guard !isApplying else { return }
            wantsPush = enabled && push.isAuthorized
        }
    }

    /// 受け取る／受け取らないの切り替え。
    ///
    /// **`onChange` で拾わない。** 画面側から `wantsPush` を戻したときにも
    /// 発火し、**許可した直後に自分でオフへ戻す**（`enable()` の返りは APNs の
    /// トークンより先に来る）。押された瞬間だけを受ける形にする
    private var pushBinding: Binding<Bool> {
        Binding(get: { wantsPush },
                set: { on in
                    // **門は同期で閉じる。** `Task` の中で立てると、連打の
                    // 2発目が来る時点ではまだ開いている
                    guard !isApplying else { return }
                    isApplying = true
                    wantsPush = on
                    Task { await apply(on: on) }
                })
    }

    /// 受け取る／受け取らないを切り替える。
    /// 押されたあとの本体（門は呼ぶ側で閉じてある）。
    private func apply(on: Bool) async {
        defer { isApplying = false }
        if on {
            // **許可されたかだけで決める。** 宛先を預け終えたかで見ると、
            // APNs のトークンは少し遅れて届くので**必ず false になる**
            // ——押した直後に自分でオフへ戻る
            // 断られたら `push.permission` が `.denied` になり、許可されていない帯が出る
            let granted = await push.enable()
            wantsPush = granted
        } else {
            await push.disable()
            wantsPush = false
        }
    }

    /// 札の中の注記（行ではない1文）
    private func note(_ text: String, color: Color) -> some View {
        Text(text)
            .font(JPFont.caption)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, JPSpace.s)
    }
}

/// 「通知」の札の出し分け（テストで見張る）
enum PushSettingsRule {
    /// 端末で通知が許可されていない（断られた）ときだけ、設定が開く帯を出す。
    /// まだ聞いていない（`.notDetermined`）は入切を押せば OS が尋ねるので出さない。読めていない間も出さない（ちらつく）
    static func showsNotAllowedBand(permission: PushPermission) -> Bool {
        permission == .denied
    }
}

/// お知らせの入切だけの画面の出し分け（テストで見張る）
enum NotificationSettingsRule {
    /// プロフィールを読めず、朝焼けの行を出せないときだけ「もう一度」を出す（前に読めた値があれば、それで出す）
    static func showsRetry(loadFailed: Bool, hasProfile: Bool) -> Bool { loadFailed && !hasProfile }

    static var loadFailedMessage: String {
        L("「朝焼けの前の晩に知らせる」を読み込めませんでした。", "Couldn\u{2019}t load the sunrise alert setting.")
    }
}

/// お知らせ（ベル）の画面の歯車から開く、お知らせの入切だけの画面（2026-11-18 判断・案 B7）。
/// 前は設定のいちばん上（Pro の節）が開き、入切を探して下へ送る必要があった。設定の下の画面と同じ入れ物（`SettingsPage`）。
/// 2026-12-10 判断（設定の案 A）: 設定の「通知」の札と同じ2行（朝焼けの前の晩の入切も）を出す。そのためにプロフィールを読む
struct NotificationSettingsPage: View {
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var environment: AppEnvironment
    @State private var profile: UserProfile?
    @State private var loading = true
    /// プロフィールを読めなかった（朝焼けの行が出せない）
    @State private var loadFailed = false
    /// 「もう一度試す」で読み直す
    @State private var retryCount = 0

    var body: some View {
        SettingsPage(SettingsOutline.Part.notifications.title ?? L("通知", "Notifications")) {
            PushSettingsGroup(title: nil, profile: profile, profileLoading: loading)
            // 2026-12-10 判断（確かめ役の指摘）: 読めなかったときに朝焼けの行を黙って消さない。何が出せないかと「もう一度」を出す
            if NotificationSettingsRule.showsRetry(loadFailed: loadFailed, hasProfile: profile != nil) {
                ErrorBanner(message: NotificationSettingsRule.loadFailedMessage, isBusy: loading) { retryCount += 1 }
            }
        }
        // 名前の横を決めた・購入した（`noteProfileChanged`）ら読み直す（設定の `loadMyProfile` と同じ）
        .task(id: "\(auth.profileRevision)-\(retryCount)") {
            loading = true
            defer { loading = false }
            guard auth.userId != nil else { return }
            let profiles = environment.profiles
            do {
                profile = try await profiles.myProfile()
                loadFailed = false
            } catch is CancellationError {
                // 画面を離れた。失敗と言わない
            } catch {
                loadFailed = true
            }
        }
    }
}
