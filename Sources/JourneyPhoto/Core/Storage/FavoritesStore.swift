import Foundation

/// いいねした写真の控え（端末）。**サーバーのいいねの写し**
@MainActor
final class FavoritesStore: OwnedPhotoIDs {

    private nonisolated static let sharedKey = "photo-gallery-favorites"

    /// **この起動中に、この端末で外した** ID（人が替わると捨てる）。
    ///
    /// サーバーの一覧の読み取りは強い整合でないので、外した直後に「いいねした写真」を開くと、外したいいねが
    /// 古い一覧で戻ってくる。その画面はここに載っているものを引く（`listedIds(server:)`）
    private(set) var removedHere: Set<String> = []

    init(defaults: UserDefaults = .standard) {
        super.init(sharedKey: Self.sharedKey, defaults: defaults)
    }

    /// この端末に、だれかの（ログインした人の）控えがあるか（`SignInHistory.adoptEarlierUse`）
    nonisolated static func hasAnyAccount(in defaults: UserDefaults) -> Bool {
        defaults.dictionaryRepresentation().keys.contains { $0.hasPrefix(sharedKey + ":") }
    }

    override func use(userId: String?) {
        super.use(userId: userId)
        removedHere = []
    }

    /// 「いいねした写真」に並べる ID。**サーバーの一覧 ∪ 端末の控え − この起動中にこの端末で外したもの**。
    /// 控えは、サーバーの一覧の書き込みが落ちた回の救済（口は失敗しても成功を返す）。🔴 **ここで控えを入れ替えない**。
    /// 画面を開くたびにその救済を消し、古い一覧で外したいいねを控えに戻す
    /// - Parameter server: 取れなければ nil（控えだけ）
    func listedIds(server: [String]?) -> Set<String> {
        ids.union(server ?? []).subtracting(removedHere)
    }

    /// 押すたびに入れ替える（ホームのフィードから1タップで）
    func toggle(_ id: String) { set(id, favorite: !contains(id)) }

    /// この端末で外した後に、Web や別の端末で付け直した分の印を外す（残ると `listedIds` に出ない）
    override func replaced() { removedHere.subtract(ids) }

    /// 答えを待った後に書く。**待っている間に人が替わっていたら書かない**。
    ///
    /// 🔴 書くと前の人のいいねが次の人の控えに入り、しかも「同期の間に押した分」（`LocalEdits`）として
    /// 次の人の同期の入れ替えでも消えずに残る
    func set(_ id: String, favorite: Bool, for owner: String?) {
        guard owner == self.owner else { return }
        set(id, favorite: favorite)
    }

    func set(_ id: String, favorite: Bool) {
        if favorite { removedHere.remove(id) } else { removedHere.insert(id) }
        mark(id, on: favorite)
    }
}
