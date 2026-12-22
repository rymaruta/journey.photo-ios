import Foundation

/// ストーリーとそこから作った写真の**関係**（2026-11-11 判断・owner「ストーリーとそこから作った写真の関係を明確にして」）。
///
/// - 写真にしたストーリーには「写真にしました ›」の札（押すとその写真へ）
/// - その写真には「ストーリーから作った写真 ›」の札（ストーリーがまだあれば押すと開く・無ければ文字だけ）
/// - 消すときは、関係があれば2つの選び方（既定の選び方は無し・危険の色は両方消える側だけ）:
///   ストーリーの側「写真も一緒に削除」「ストーリーだけ削除」／写真の側「ストーリーも一緒に削除」「写真だけ削除」
///   （2026-12-21 判断: 確かめの題「〜を削除しますか？」と同じ「削除」にそろえた。前は「消す」）
/// - サーバーは写真の口 `DELETE /photos/{id}?withStory=1|0` で受ける（`api-user/src/storyKeptDelete.ts`）。
///   ストーリーの側の「写真も一緒に削除」もこの口（`withStory=1`）
/// - 「捨てる」は使わない（`NoDiscardWordingTests`）。札の色は黒地なら真鍮、写真の上なら白
enum StoryPhotoLink {

    static var madeIntoPhoto: String { L("写真にしました", "Made into a photo") }
    static var madeFromStory: String { L("ストーリーから作った写真", "Made from a story") }

    static var deleteWithPhoto: String { L("写真も一緒に削除", "Delete with the photo") }
    static var deleteStoryOnly: String { L("ストーリーだけ削除", "Delete story only") }
    static var deleteWithStory: String { L("ストーリーも一緒に削除", "Delete with the story") }
    static var deletePhotoOnly: String { L("写真だけ削除", "Delete photo only") }

    // MARK: 投稿として残す（2026-12-21 owner 承認・最高の案 43b）

    /// 自分のストーリーの写真の下の方（足元の上）に出すボタン。押すと撮影地とひとことが入った投稿の画面
    /// （`EditPhotoView` の `posting`）が開き、公開するかを本人が決めて投稿する。
    /// 2026-12-21 判断: 足元の「…」にあった「写真として残す」は外した（同じ操作の入口を2つ置かない。ボタンが
    /// 出る条件と「…」に出していた条件は同じ）。言葉は「投稿として残す」（「ギャラリー」は使わない）
    static var postButtonTitle: String { L("投稿として残す", "Keep as a post") }

    /// 残せる1本か（サーバー `storyKeep.ts` が断らない形）。
    ///  - 動画は残せない（400）。写真を紹介した1本も残せない（409）。親しい友達だけの1本も残せない（400）
    ///  - もう写真にしていれば出さない（「写真にしました ›」の札が代わりに出る）
    ///  - **自分用に残すストーリーも残せる**（2026-11-11 から。サーバーが画像を写して切り離す）
    static func canKeep(_ story: Story, keptPhotoId: String?) -> Bool {
        !story.isVideo && (keptPhotoId?.isEmpty ?? true) && !story.isCloseFriendsOnly
            && (story.sharedPhotoId?.isEmpty ?? true)
    }

    /// 「投稿として残す」のボタンを出すか。自分の1本で、残せて（`canKeep`）、まだ消えていない（期限の切れた
    /// 1本はサーバーが 404 で断る）ときだけ。**ハイライトの中では出さない**（期限切れの並び）
    static func offersPost(_ story: Story, isMine: Bool, inHighlight: Bool, keptPhotoId: String?,
                           now: Date = Date()) -> Bool {
        guard isMine, !inHighlight, canKeep(story, keptPhotoId: keptPhotoId) else { return false }
        // 期限が読めない1本は出す（押せばサーバーが確かめる）
        guard let iso = story.expiresAt, let expires = ServerDate.parse(iso) else { return true }
        return expires > now
    }

    /// 作った直後の写真を本人の一覧から読み直す間（一覧は索引から読むので、作った直後は載っていないことがある）。
    /// 最初の1回のあと、この間をあけて読み直す。合わせて 2 秒で必ず終わる
    static let keptPhotoRetryDelays: [Duration] = [.milliseconds(700), .milliseconds(1300)]

    /// 残したが投稿の画面を開けなかったとき（写真の id が読めない・一覧に載る前・ほかの画面が出ていた）
    static var keptPrivately: String {
        L("非公開の写真として残しました。マイページから公開できます",
          "Kept as a private photo. You can publish it from your page")
    }

    /// 残せなかったときの知らせ。**サーバーの断りの文に「ギャラリー」が残っている**（`storyKeep.ts`）ので、
    /// アプリの言葉に替える（2026-12-21 のレビュー）。
    ///  - 409: 写真を紹介したストーリー。紹介した写真が見られなくなった自分の1本は、一覧が `sharedPhotoId` を
    ///    落として返す（`stories.ts`）ので、押す前には見分けられない
    ///  - 「ギャラリー」を含むほかの断り（動画・親しい友達だけ）: 「このストーリーは投稿として残せません」
    ///  - それ以外（上限・圏外など）はサーバーと通信の文のまま
    static func keepFailureMessage(_ error: Error) -> String {
        if case .server(let status, let text)? = error as? APIError {
            if status == 409 {
                return L("この写真は紹介したストーリーなので、投稿として残せません",
                         "This story shares a photo, so it can't be kept as a post")
            }
            if text.contains("ギャラリー") {
                return L("このストーリーは投稿として残せません", "This story can't be kept as a post")
            }
        }
        return (error as? LocalizedError)?.errorDescription ?? L("残せませんでした", "Couldn't keep it")
    }

    /// 投稿の画面の題。ふだんの写真の編集は「写真を編集」
    static func editorTitle(posting: Bool) -> String {
        posting ? postButtonTitle : L("写真を編集", "Edit photo")
    }

    /// 投稿の画面の右上。**公開を選んでいる間だけ「投稿する」**（公開を切ったら写真は非公開で残るだけなので「保存」）
    static func editorSaveTitle(posting: Bool, published: Bool) -> String {
        posting && published ? L("投稿する", "Post") : Labels.Common.save
    }

    /// 写真にしたストーリーを消す確認の説明。写真のいいね・コメントがあれば数を添える
    static func storyDeleteMessage(likes: Int?, comments: Int?) -> String {
        let head = L("このストーリーから写真を作っています。写真も一緒に削除するか選んでください。元に戻せません。",
                     "You made a photo from this story. Choose whether to delete the photo too. This can't be undone.")
        let l = max(likes ?? 0, 0), c = max(comments ?? 0, 0)
        guard l > 0 || c > 0 else { return head }
        let ja = [l > 0 ? "いいね \(l)" : nil, c > 0 ? "コメント \(c)" : nil].compactMap { $0 }.joined(separator: "、")
        let en = [l > 0 ? "\(l) like\(l == 1 ? "" : "s")" : nil,
                  c > 0 ? "\(c) comment\(c == 1 ? "" : "s")" : nil].compactMap { $0 }.joined(separator: " and ")
        return head + L("写真を消すと、\(ja) も消えます。", " Deleting the photo also removes its \(en).")
    }

    /// ストーリーから作った写真を消す確認の説明
    static var photoDeleteMessage: String {
        L("この写真はストーリーから作りました。ストーリーも一緒に削除するか選んでください。元に戻せません。",
          "This photo was made from a story. Choose whether to delete the story too. This can't be undone.")
    }

    /// 写真の元のストーリーを、本人のストーリー（いま出ている・自分用に残した棚）から探す。
    /// 写真の側に元の id が無い（公開の一覧から開いた）ときは、ストーリーの `keptAs` で探す
    static func source(of photoId: String, sourceStoryId: String?, in stories: [Story]) -> Story? {
        if let sourceStoryId, let hit = stories.first(where: { $0.id == sourceStoryId }) { return hit }
        return stories.first { $0.keptAs == photoId }
    }
}
