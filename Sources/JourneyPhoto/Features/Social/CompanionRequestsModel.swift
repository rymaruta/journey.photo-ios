import Foundation
import SwiftUI

/// 「一緒に行った人の確認」（自分あての確認待ち）の読み込み。お知らせの画面が、開いたとき、引っぱったとき、
/// お知らせの通知を押したとき、「もう一度」を押したときに、同じ `load` を呼ぶ。
///
/// サーバーはこの確認をお知らせの一覧に積まない（`api-user/src/companions.ts`）。読めなかったことを黙ると、
/// 通知を押して来た人に何も残らない
@MainActor
final class CompanionRequestsModel: ObservableObject {

    enum State: Equatable {
        /// まだ一度も読めていない（読んでいる途中も）
        case unread
        case loaded
        /// 最後の読み込みが失敗した。前に読めた行は残っている
        case failed
    }

    @Published private(set) var requests: [CompanionService.Request] = []
    @Published private(set) var state = State.unread
    @Published private(set) var isLoading = false

    private var viewerId: String?
    /// 読み込みの回。あとから始まった回があれば、古い回の答えは捨てる
    private var generation = 0
    /// 今の回を読み始めてから答えた写真。読み始めが先だと、答えたはずの行が戻ってくる
    private var answered: Set<String> = []

    /// 読み直す。人が替わっていれば、前の人の行を先に捨てる。
    ///
    /// 画面の `task` や引っぱる手に乗せずに読む（乗せると、行を押して進んだだけで「読めなかった」ことになる）
    func load(viewerId: String?, fetch: @escaping @MainActor () async throws -> [CompanionService.Request]) async {
        if viewerId != self.viewerId {
            self.viewerId = viewerId
            requests = []
            state = .unread
        }
        generation += 1
        answered = []
        isLoading = viewerId != nil
        guard viewerId != nil else { return }
        let turn = generation
        await Task {
            let fetched = try? await fetch()
            guard turn == generation else { return }
            isLoading = false
            if let fetched {
                requests = fetched.filter { !answered.contains($0.photoId) }
                state = .loaded
            } else {
                state = .failed
            }
        }.value
    }

    /// 認めた、断った。その行を外す
    func noteAnswered(_ photoId: String) {
        answered.insert(photoId)
        requests.removeAll { $0.photoId == photoId }
    }

    /// 認める、断るが失敗した。もう無い確認（付けた人が外した、写真が消えた、別の画面で答えた）なら行を外して true
    func noteAnswerFailed(_ photoId: String, error: Error) -> Bool {
        guard (error as? APIError)?.isNotFound == true else { return false }
        noteAnswered(photoId)
        return true
    }

    /// 画面に出す行（ブロックした人からの確認は出さない。お知らせを開いたままブロックした回も）
    func visible(blocked: Set<String>) -> [CompanionService.Request] {
        requests.filter { !blocked.contains($0.owner.uid) }
    }
}
