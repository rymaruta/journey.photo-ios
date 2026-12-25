import Foundation

/// ホームの「登録するとできること」の札（`SignUpBenefit`）を押して登録した人を、押した札の画面まで運ぶ（2026-12-25 判断）。
///
/// 前は、名前からコードまで入れ終えてもホームに戻るだけで、押した札の段も消えて続きの手がかりが残らなかった。
/// **ログインした瞬間に段が画面から消える**ので、続きは画面の外のここに持つ（`SignInReactions` と同じ考え）。
///
/// - 覚えるのは最後に押した札1つだけ。端末には保存しない（アプリを終えたら忘れる）
/// - ログインせずに閉じたら忘れる。あとでマイページから入っても何も開かない
/// - 続きを開くのは、ログインしていない人が入った1回だけ
@MainActor
final class SignUpNextStep {

    static let shared = SignUpNextStep()

    /// ログインの画面が閉じ切るのを待つ回数（`TabRouter.waitUntilFree` の1回は 0.15 秒なので、およそ15秒）。
    /// ほかの画面が無ければすぐ開くので、待つのは何かが出ている間だけ。メールで登録した直後は、iOS の「パスワードを保存しますか」に
    /// 答える時間が要る
    /// 別の画面が出たままなら開かずに忘れる（登録は済んでいて、いつもの入口から開ける）
    static let closeTries = 100

    private(set) var waiting: SignUpBenefit?
    private var opening: Task<Void, Never>?

    /// 札を押した
    func remember(_ benefit: SignUpBenefit) { waiting = benefit }

    /// どの札でもない「新規登録」「ログイン」を押した
    func forget() { waiting = nil }

    /// ログインの画面のシートが閉じた。ログインせずに閉じた回は忘れる。
    /// `reopened`: 閉じる動きの間に別の札を押して、次の頼みがもう入っている（新しい札を消さない）
    func sheetClosed(userId: String?, reopened: Bool) {
        if userId == nil, !reopened { forget() }
    }

    /// 覚えた札を取り出す。渡すのは、ログインしていない人が入ったときだけ。
    /// ログアウトと別の人への切り替えでは渡さずに捨てる
    func take(previous: String?, userId: String?) -> SignUpBenefit? {
        defer { waiting = nil }
        guard previous == nil, userId != nil else { return nil }
        return waiting
    }

    /// 人が替わった（`RootView`）。続きがあれば、ログインの画面が閉じ切ってから `open` を呼ぶ
    /// （閉じ切る前に次の画面を出すと、iOS が黙って出さない）。待つ間に人が替わったら開かない
    @discardableResult
    func userChanged(from previous: String?, to userId: String?, current: @escaping @MainActor () -> String?,
                     isFree: @escaping @MainActor () -> Bool, open: @escaping @MainActor (SignUpBenefit) -> Void,
                     sleep: @escaping @MainActor () async -> Void = { try? await Task.sleep(nanoseconds: 150_000_000) })
        -> Task<Void, Never>? {
        opening?.cancel()
        opening = nil
        guard let benefit = take(previous: previous, userId: userId) else { return nil }
        let task = Task { @MainActor in
            guard await TabRouter.waitUntilFree(tries: Self.closeTries, isFree: isFree, sleep: sleep),
                  !Task.isCancelled, current() == userId else { return }
            open(benefit)
        }
        opening = task
        return task
    }

    // MARK: - 行き先

    /// 「探す」を開いたときの知らせ（札の「行きたい場所を保存」は、観光スポットを開いてからなので）
    static var wantToGoNote: String {
        L("観光スポットを開くと、行きたい場所に入れられます", "Open a spot to save it to your places")
    }

    /// 札の画面を開く。どれも今ある入口（`TabRouter`）。`default` は書かない（札を足したらコンパイルで気づく）
    static func open(_ benefit: SignUpBenefit, router: TabRouter, toasts: ToastCenter) {
        switch benefit {
        case .post: router.openPost(.photo)
        case .wantToGo:
            router.openSearch()
            toasts.show(wantToGoNote, kind: .info)
        case .tripPlan: router.openOnHome(.tripPlans)
        case .message: router.openMessages()
        }
    }
}
