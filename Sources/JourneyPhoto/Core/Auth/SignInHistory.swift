import Foundation

/// **この端末でログインしたことがあるか**の印（端末に1つ・真偽だけ。メールや名前は残さない・2026-12-22 判断）。
///
/// ログインの画面（`SignInView`）を開く側を決めるためだけに使う。アプリを入れたばかりの人にも「ログイン」の側で
/// 開いていたので、アカウントの無い人が、下の切り替えの一行に気づくまで先へ進めなかった。
///
/// - 付ける: ログイン中になったとき（`AuthStore.state`）。前の版から上げた人は、起動の確かめのときに
///   端末に残る跡で付ける（`adoptEarlierUse`）
/// - ログアウトしても残す（同じ人が入り直すことが多い）
/// - **退会したら外す。** 消したアカウントではもうログインできないので、次に要るのは登録の側。
///   前の跡から付け直さないよう、消すのではなく「無い」とはっきり書く
struct SignInHistory {

    static let key = "auth.hasSignedInHere"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var hasSignedIn: Bool { defaults.bool(forKey: Self.key) }

    /// 側を名指ししないで開くログインの画面の側
    var entry: SignInEntry { hasSignedIn ? .signIn : .signUp }

    func noteSignedIn() {
        guard !hasSignedIn else { return }
        defaults.set(true, forKey: Self.key)
    }

    /// 退会した
    func noteAccountDeleted() {
        defaults.set(false, forKey: Self.key)
    }

    /// この印の無い版で使っていた人に付ける。跡は、ログインの記録（`ExitTrail.session`・ログインした人にだけ在る）か、
    /// 人ごとのいいねの控え。**跡が無い回は何も書かない**（端末のロックが解ける前の起動では控えを読めない。
    /// 「無い」と書くと、前から使っている人が登録の側に固まる）
    func adoptEarlierUse() {
        guard defaults.object(forKey: Self.key) == nil else { return }
        guard ExitTrail.session(defaults: defaults) != nil || FavoritesStore.hasAnyAccount(in: defaults) else { return }
        noteSignedIn()
    }
}
