import Foundation

/// 起動のときの下書きの画像の掃除を、**起動ごとに1回だけ**にする（2026-12-13 軽量化・札 #899）。
///
/// 掃除する `task(id: auth.state)` は、ログインの確認中と確認後の少なくとも2回走る。掃除は全員ぶんの
/// 記録を読んで指されていない画像を消すので、人が替わっても結果は同じ。確認が終わった最初の回だけ掃除する
@MainActor
enum LaunchDraftSweep {

    private static var swept = false

    /// この回に掃除するか。掃除すると決めた回は、以後 false を返す
    static func take(resolving: Bool) -> Bool {
        guard sweeps(resolving: resolving, alreadySwept: swept) else { return false }
        swept = true
        return true
    }

    /// 決まり（画面を持たない形・`LightweightPassTests`）。確認中は掃除しない、掃除は1回だけ
    nonisolated static func sweeps(resolving: Bool, alreadySwept: Bool) -> Bool {
        !resolving && !alreadySwept
    }
}
