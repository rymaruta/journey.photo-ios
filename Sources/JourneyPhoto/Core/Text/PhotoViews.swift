import Foundation

/// 写真を見た人の数（2027-01-01 owner 承認）。**見えるのは写真の持ち主だけ**。だれが見たかは、持ち主にも出さない
///
/// - 詳細か大きく見る画面で `watchSeconds` 以上見たら、`POST /user/photos/{id}/view` を1回送る（`PhotoViewRecorder`）
/// - 数えるのはログインしている人だけ。同じ人は何回見ても1人。持ち主は数えない
/// - 持ち主は `GET /user/photos/{id}/views` の数を、写真の下に目の印と並べて見る（`PhotoViewCountLine`）
enum PhotoViews {

    /// 見たと数えるまでの秒数（左右に送って通り過ぎた写真は数えない）
    nonisolated static let watchSeconds: TimeInterval = 1

    /// 見たことを送る写真か（ログイン中で、人の写真）
    static func counts(_ photo: Photo, viewerId: String?) -> Bool {
        guard let viewerId, !viewerId.isEmpty, !photo.id.isEmpty else { return false }
        return !PhotoOwnership.isMine(photo: photo, me: viewerId)
    }

    /// 出す数。読めない間と 0 は nil（何も出さない）。
    /// **0 を出さない**: いいねとコメントの 0 も出していない。数え始める前の写真は全部 0 で、見られていないように読める
    static func shown(_ count: Int?) -> Int? {
        guard let count, count > 0 else { return nil }
        return count
    }

    /// 読み上げの文
    static func label(_ n: Int, language: String = Locale.preferredAppLanguage) -> String {
        L("\(n.formatted())人が閲覧", n == 1 ? "Seen by 1 person" : "Seen by \(n.formatted()) people", language: language)
    }
}
