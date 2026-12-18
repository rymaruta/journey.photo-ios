import SwiftUI

/// 管理画面に入るときの確認の流れ（Face ID・Touch ID・端末のパスコード）。
///
/// 2026-12-18 判断（案 `iOS 管理画面案`「端末をなくしたとき」）:
/// - 入口で**1回だけ**確認する。同じ起動の間は**5分**、確かめ直さない（出入りのたびに窓を出さない）
/// - 失敗や取りやめのときは入口（この画面）に戻して「もう一度」を出す。中身（写真の一覧）は読みに行かない
/// - 端末に確認の手段（生体認証もパスコード）が無いときは、確認なしで入れる（運営が締め出されない）
/// - 許すかどうかはいつもサーバー。これは端末をなくしたときの備えで、サーバーの権限の代わりではない
///
/// 割り切り（2026-12-18）:
/// - 5分は**最後に確認できた時刻から**数える（使っている間は延びない）。5分たってから入り直すと、また確認する
/// - すでに開いている画面は、アプリが背景から戻っても**閉じない**（戻ったときに確かめ直さない）。
///   端末をなくしたときの備えは、端末自体のロック（開くのにパスコードが要る）に任せる。確かめ直すのは次に入り直すとき
/// - ログアウトと人の切り替えでは覚えを消す（`AuthStore.settleSignedOut`）
/// - UI テスト（`ScreenshotTests.testCapturesAdminScreens`）は `-JPPreviewSkipDeviceAuth YES` で確認を飛ばす（Debug のみ）。
///   この引数が無いと、パスコードのあるシミュレータでは確認の窓で止まる
@MainActor
final class AdminEntryGate: ObservableObject {

    enum State: Equatable {
        /// 入ってよい
        case open
        /// 確認の窓を出している（出す前も含む）
        case checking
        /// 確認できなかった。入口に戻して「もう一度」を出す
        case locked(Failure)
    }

    enum Failure: Equatable { case cancelled, failed }

    /// 確かめ直さない時間（秒）
    nonisolated static let graceSeconds: TimeInterval = 300

    @Published private(set) var state: State

    private let authenticator: any DeviceOwnerAuthenticating
    private let memory: DeviceOwnerAuthMemory
    private let now: () -> Date
    private var running = false

    /// 確かめ直さなくてよい（5分以内に確認できた）か、確認の手段が無ければ、初めから開いておく
    /// （窓も、確認中の画面も出さない）
    init(authenticator: any DeviceOwnerAuthenticating = DeviceOwnerAuthenticators.standard,
         memory: DeviceOwnerAuthMemory = .shared, now: @escaping () -> Date = Date.init) {
        self.authenticator = authenticator
        self.memory = memory
        self.now = now
        let open = memory.isFresh(now: now(), within: Self.graceSeconds) || !authenticator.isAvailable()
        self.state = open ? .open : .checking
    }

    /// 確認する。開いているときと、確認の最中は何もしない。「もう一度」もここ
    func check() async {
        guard state != .open, !running else { return }
        running = true
        defer { running = false }
        state = .checking
        switch await authenticator.authenticate(reason: AdminEntryText.reason) {
        case .success:
            memory.record(now())
            state = .open
        case .unavailable:
            // 手段が無くなっていた（確認の途中でパスコードを消した、など）。記録は残さず入れる
            state = .open
        case .cancelled:
            state = .locked(.cancelled)
        case .failed:
            state = .locked(.failed)
        }
    }
}

/// 管理画面の入口。確認できたら中身を作る（確認の前に写真の一覧を読みに行かない）
struct AdminEntryGateView<Content: View>: View {

    @StateObject private var gate: AdminEntryGate
    private let content: () -> Content

    init(gate: @autoclosure @escaping () -> AdminEntryGate = AdminEntryGate(),
         @ViewBuilder content: @escaping () -> Content) {
        _gate = StateObject(wrappedValue: gate())
        self.content = content
    }

    var body: some View {
        Group {
            switch gate.state {
            case .open:
                content()
            case .checking:
                SettingsPage(AdminText.title) {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, JPSpace.emptyTop)
                        .accessibilityLabel(AdminEntryText.checking)
                }
            case .locked(let failure):
                SettingsPage(AdminText.title) {
                    EmptyState(icon: JPStateIcon.failed, title: AdminEntryText.lockedTitle,
                               message: AdminEntryText.lockedMessage(failure),
                               actionTitle: L("もう一度", "Try again"), actionIdentifier: "admin.gate.retry") {
                        Task { await gate.check() }
                    }
                    .accessibilityIdentifier("admin.gate.locked")
                }
            }
        }
        .task { await gate.check() }
    }
}

/// 入口の確認の文（試験で名前を確かめるため、ここに置く）
enum AdminEntryText {
    /// 確認の窓に出る一文。何のための確認かを言う
    static var reason: String { L("管理画面を開くため、ご本人であることを確認します", "Confirm it's you to open the admin screen") }
    static var checking: String { L("確認しています", "Checking") }
    static var lockedTitle: String { L("確認できませんでした", "Couldn't confirm") }
    static func lockedMessage(_ failure: AdminEntryGate.Failure) -> String {
        switch failure {
        case .cancelled:
            return L("管理画面を開くには、Face ID かパスコードでの確認が必要です。", "To open the admin screen, confirm with Face ID or your passcode.")
        case .failed:
            return L("うまく確認できませんでした。もう一度お試しください。", "That didn't work. Please try again.")
        }
    }
}
