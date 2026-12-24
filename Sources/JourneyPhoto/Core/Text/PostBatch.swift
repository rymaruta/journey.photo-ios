import Foundation

/// まとめて出した投稿（`PhotoGroups`）の写真を、1枚ずつ順に直す・消すときの決まりと言葉（2026-12-21）。
///
/// **サーバーに「投稿をまとめて」の口は無い**（行は1枚ずつ）。今の `PUT /photos/{id}` と
/// `DELETE /photos/{id}` を枚数ぶん順に呼ぶ。途中で失敗したら**そこで止め、残りだけを続けられる**
/// ——終わった分は戻さず、何枚終わったかを言う
enum PostBatch {

    /// 順に送った結果
    struct Outcome {
        var done: [String] = []
        /// まだ終わっていない写真（失敗した1枚を先頭に、残り全部）
        var left: [String] = []
        /// 止まった理由。最後まで送れたら nil
        var error: Error?
    }

    /// 1枚ずつ順に送る。**失敗したら次へ進まず止める**（圏外で残り全部の時間切れを待たせない）
    @MainActor
    static func run(_ ids: [String], send: @MainActor (String) async throws -> Void) async -> Outcome {
        var outcome = Outcome()
        for (index, id) in ids.enumerated() {
            do {
                try await send(id)
                outcome.done.append(id)
            } catch {
                outcome.left = Array(ids[index...])
                outcome.error = error
                return outcome
            }
        }
        return outcome
    }

    /// 消す順。**いま見ている1枚を最後に**——途中で止まったとき、もう無い写真の画面に残さない
    static func deletionOrder(current: String, in post: [Photo]) -> [String] {
        post.map(\.id).filter { $0 != current } + [current]
    }

    // MARK: - 消すときの言葉

    static var deleteOnlyThis: String { L("この1枚だけ削除", "Delete only this photo") }

    static func deleteAll(_ count: Int) -> String {
        L("\(count)枚とも削除", "Delete all \(count) photos")
    }

    /// 1枚の投稿（と、投稿の枚数を読めていない間）の確認の文
    static var deleteMessage: String {
        L("元に戻せません。画像そのものも消えます。", "This cannot be undone. The image file is deleted too.")
    }

    /// 2枚以上の投稿の確認の文。**非公開の写真が混ざっていれば、その枚数も言う**
    /// ——公開の一覧から開いた人には見えていないので、黙って一緒に消さない
    static func deletePostMessage(_ post: [Photo]) -> String {
        let hidden = post.filter { $0.published == false }.count
        var parts = [L("この投稿には\(post.count)枚あります。", "This post has \(post.count) photos.")]
        if hidden > 0, hidden < post.count {
            parts.append(L("そのうち\(hidden)枚は非公開です。",
                           hidden == 1 ? "One of them is private." : "\(hidden) of them are private."))
        }
        parts.append(deleteMessage)
        return parts.joined(separator: L("", " "))
    }

    static var deleting: String { L("削除しています…", "Deleting…") }

    static func deleteStoppedTitle(done: Int, total: Int) -> String {
        L("\(total - done)枚を削除できませんでした", "Couldn't delete \(total - done) of \(total) photos")
    }

    static func deleteStoppedMessage(done: Int, reason: String) -> String {
        L("\(done)枚は削除しました。", done == 1 ? "1 photo was deleted." : "\(done) photos were deleted.")
            + "\n" + reason
    }

    static var deleteRest: String { L("残りを削除", "Delete the rest") }

    // MARK: - 直すときの言葉

    static func editStoppedTitle(done: Int, total: Int) -> String {
        L("\(total)枚のうち\(done)枚を直しました", "Updated \(done) of \(total) photos")
    }

    static func editStoppedMessage(left: Int, reason: String) -> String {
        L("残りの\(left)枚はまだ直っていません。",
          left == 1 ? "1 photo hasn't been updated yet." : "\(left) photos haven't been updated yet.")
            + "\n" + reason
    }

    static var retryRest: String { L("残りをもう一度", "Retry the rest") }
}
