import Foundation
import Combine

/// 自分の写真の印（いいね、保存）の、端末の控え。**サーバーが本体**で、圏外でも一覧が出て、押した瞬間に画面が変わるように持つ。
///
/// 🔴 鍵はアカウントごとに分け、人が替わったら持ち越さない（前の人の印を次の人の控えに書かない）
@MainActor
class OwnedPhotoIDs: ObservableObject {

    @Published private(set) var ids: Set<String> = []

    /// いまの控えの持ち主。**答えを待つ前に取り、書くときに渡す**
    private(set) var owner: String?

    private let sharedKey: String
    private let defaults: UserDefaults
    /// 手元で押した分（同期の入れ替えで消さないため）
    private var edits = LocalEdits()

    init(sharedKey: String, defaults: UserDefaults) {
        self.sharedKey = sharedKey
        self.defaults = defaults
    }

    private func key(for userId: String?) -> String {
        guard let userId, !userId.isEmpty else { return sharedKey }
        return "\(sharedKey):\(userId)"
    }

    /// ログイン状態が変わったら呼ぶ
    func use(userId: String?) {
        owner = userId
        ids = Set(defaults.stringArray(forKey: key(for: userId)) ?? [])
        edits.reset(owner: userId)
    }

    func contains(_ id: String) -> Bool { ids.contains(id) }

    /// 手元で押した分を書く
    func mark(_ id: String, on: Bool) {
        if on { ids.insert(id) } else { ids.remove(id) }
        edits.note(id, on: on)
        save()
    }

    /// 同期で一覧を取りに行く**前に**取る。`replace(with:for:since:)` に渡す
    var syncMark: LocalEdits.Mark { edits.mark }

    /// 使っている途中の同期の印。`since` より後に押した分も残す（nil なら `syncMark` と同じ）
    func syncMark(keepingSince since: Date?) -> LocalEdits.Mark {
        since.map { edits.mark(keepingSince: $0) } ?? edits.mark
    }

    /// サーバーの一覧と入れ替える。**取れた回だけ呼ぶこと**（取れなかった回に空で上書きすると、控えごと消える）。
    /// 足すのではなく入れ替えるのは、サーバーに無い古い id が一覧に出続けないようにするため
    ///
    /// - Parameters:
    ///   - owner: 取りに行ったときの人。**返ってくる間に人が替わっていたら書かない**
    ///   - mark: 取りに行く前の `syncMark`。**その後に押した分は残す**。別の人の印なら書かない
    func replace(with photoIds: [String], for owner: String?, since mark: LocalEdits.Mark? = nil) {
        guard owner == self.owner else { return }
        var next = Set(photoIds)
        if let mark {
            guard let merged = edits.merged(next, since: mark) else { return }
            next = merged
        }
        ids = next
        save()
        replaced()
    }

    /// `replace` で控えが替わったあと（子の型が、自分の覚えを合わせる）
    func replaced() {}

    /// 退会した人の控えを消す（`AccountLocalData`）
    func removeData(for userId: String) {
        defaults.removeObject(forKey: key(for: userId))
    }

    private func save() { defaults.set(Array(ids), forKey: key(for: owner)) }
}
