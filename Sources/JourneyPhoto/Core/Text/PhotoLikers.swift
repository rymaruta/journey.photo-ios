import Foundation

/// 自分の写真の「いいねしてくれた人」（2026-12-19 板「最高の案」の案5・40j）。
///
/// サーバーの口は `GET /user/photos/{id}/likers`（持ち主だけ・新しい順・50人ずつ・`api-user/src/likers.ts`）。
/// 応答はフォロー一覧と同じ形（`users`・`total`・`listed`）。
///
/// - **開けるのは自分の写真で、いいねが1つ以上あるときだけ**（他人の写真の数は今までどおり押せない）
/// - **この一覧を始める前（2026-12）のいいねは、名前が出ない**（サーバーが写真ごとの一覧を持ち始めたのがそこから）。
///   その分は「このほか N人」と数だけ言う（`earlier`）。名前を作らない、数を小さく見せない
/// - 退会した人は出さない（名前が無く、押してもページが無い）
///
/// 画面を持たない層に置いてあるので、Linux の `swift test` で確かめられる
enum PhotoLikers {

    /// 数を押して一覧を開けるか
    static func opens(isMine: Bool, likes: Int?) -> Bool {
        isMine && (likes ?? 0) > 0
    }

    /// 一覧に出す人（退会した人、ブロックの関係の人、重複を落とす）
    static func shown(_ users: [FollowUser], hidden: Set<String>) -> [FollowUser] {
        var seen = Set<String>()
        return users.filter { $0.deleted != true && !hidden.contains($0.id) && seen.insert($0.id).inserted }
    }

    /// 名前の出ない、前のいいねの人数（数 − 一覧に入っている人数）
    static func earlier(total: Int, listed: Int) -> Int {
        max(0, total - listed)
    }

    /// まだ読んでいない続きがあるか（50人ずつ）
    static func hasMore(loaded: Int, listed: Int) -> Bool {
        loaded < listed
    }

    // MARK: - 言葉（板 40j）

    static var title: String { L("いいねしてくれた人", "Liked by") }
    static var privacyNote: String { L("この一覧は、あなただけに見えます", "Only you can see this list") }
    static func count(_ n: Int) -> String { L("\(n)人", n == 1 ? "1 person" : "\(n) people") }
    static var followsYou: String { L("あなたをフォロー中", "Follows you") }
    static func earlierLine(_ n: Int) -> String {
        L("このほか \(n)人がいいねしています（前のいいねは名前が出ません）",
          n == 1 ? "1 more person liked this earlier (names aren't shown for earlier likes)"
                 : "\(n) more people liked this earlier (names aren't shown for earlier likes)")
    }
    static var more: String { L("もっと見る", "Show more") }
    /// 数のボタンの読み上げ（板 40j の aria-label）
    static func buttonLabel(_ likes: Int) -> String {
        L("いいねしてくれた人 \(likes)人", likes == 1 ? "Liked by 1 person" : "Liked by \(likes) people")
    }
}
