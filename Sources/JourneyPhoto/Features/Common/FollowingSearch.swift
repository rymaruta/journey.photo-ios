import SwiftUI

/// 自分のフォロー中の人を、**一覧に載っていない分まで**名前で探す（「新しいメッセージ」とフォロー中の一覧で同じ物）。
///
/// 名前つきの一覧はサーバーが50人で切る（`FOLLOWING_PAGE`）。その外の人は、語を打ったときだけ人の検索
/// （`/users/search`）で探し、**フォロー中の全員の ID**（`/user/following`）に入っている人だけ足す（`DMStart.searchHits`）
@MainActor
final class FollowingSearch: ObservableObject {

    /// 50人の外で、語に当たったフォロー中の人
    @Published private(set) var beyond: [FollowUser] = []
    @Published private(set) var searching = false
    /// 50人の外を探せなかった（「見つかりませんでした」と混ぜない・2026-12-12 判断）
    @Published private(set) var failed = false
    /// 同じ語でもう一度探す（`task(id:)` は語が同じだと走り直さないので、回数を鍵に足す）
    @Published private(set) var attempt = 0

    func retry() { attempt += 1 }

    /// 語で探す。語が空、または `followingIds` が nil（全員が一覧に載っている・全員の ID が読めていない）なら探さない。
    /// 打ち終わるのを少し待つ。呼ぶ側の `.task(id:)` が、語が変わったときに前の分を取り消す
    /// - Parameters:
    ///   - listed: 一覧に載っている人（重ねて出さない）
    ///   - wait: 打ち終わりを待つ時間（試験で 0 にする）
    func run(_ query: String, followingIds: Set<String>?, listed: [FollowUser], me: String?, blocked: Set<String>,
             wait: UInt64 = 300_000_000, search: (String) async throws -> [UserProfile]) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let followingIds else {
            beyond = []
            searching = false
            failed = false
            return
        }
        searching = true
        failed = false
        try? await Task.sleep(nanoseconds: wait)
        guard !Task.isCancelled else { return }
        let profiles = try? await search(trimmed)
        guard !Task.isCancelled else { return }
        failed = profiles == nil
        beyond = DMStart.searchHits(profiles ?? [], following: followingIds, me: me, blocked: blocked,
                                    excluding: Set(listed.map(\.id)))
        searching = false
    }
}
