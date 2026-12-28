import Foundation

/// 取り消せない「消す」の確かめの文は、ここに1つずつ（2026-12-28 判断、札 #1108）。
///
/// 前は、中央の警告と下から出る選択が混ざり、ボタンも「削除」「削除する」「消す」と割れていた。決まり:
/// - 形は中央の警告（板 Components「確認」）。出すのは `View.deleteConfirmation`
/// - 題は「〜を削除しますか？」、本文は何が消えて何が残るか、ボタンは「キャンセル」と「削除する」
/// - 長押しのメニュー、払う操作、画面のボタン（確かめの前）は短い「削除」のまま
///
/// ここを通さないもの:
/// - 2つ以上の行き先から選ばせるもの（写真の「この1枚だけ削除／N枚とも削除」、書きかけの「続きから／削除」など）
/// - 札の中で確かめると板が決めている「端末から削除」（`JPDeleteConfirm`）と、縮図を入れるストーリーの確かめ。
///   ボタンの字だけ `confirm` にそろえる
/// - 「外す」「抜ける」「ブロック」「送信を取り消す」など、消すのではない操作
/// - 端末の履歴の「すべて消す」（最近の検索、最近見た観光スポット）。確かめずに消す（`RecentSearchesSection`）
struct DeleteConfirmationText: Equatable {
    let title: String
    let message: String

    /// 決めるボタンの字（アプリ全体で1つ）
    static var confirm: String { L("削除する", "Delete") }

    private static var noUndo: String { L("元に戻せません。", "This can't be undone.") }
    /// 消したあと、少しの間だけ「元に戻す」を出す所
    private static var undoRightAfter: String {
        L("すぐ後なら「元に戻す」で戻せます。", "You can undo right after.")
    }

    /// 文をつなぐ（日本語は「。」で続け、英語は空白を挟む）
    private static func sentences(_ parts: String...) -> String { parts.joined(separator: L("", " ")) }
}

// MARK: - 写真、コメント、下書き

extension DeleteConfirmationText {
    /// 写真の題。写真の詳細は、まとめて出した投稿で選び方が変わるので題だけを使う
    static var photoTitle: String { L("この写真を削除しますか？", "Delete this photo?") }

    /// 管理の画面から消す写真
    static var adminPhoto: Self {
        .init(title: photoTitle,
              message: L("投稿した人の画面からも消えます。元に戻せません。送る前の8秒だけ、取りやめられます。",
                         "It will also disappear from the owner's account. This can't be undone. You can cancel during the 8 seconds before it is sent."))
    }

    static func comment(by name: String) -> Self {
        .init(title: L("このコメントを削除しますか？", "Delete this comment?"),
              message: sentences(L("\(name)さんのコメントを削除します。", "Deletes the comment by \(name)."), noUndo))
    }

    static func drafts(_ count: Int) -> Self {
        .init(title: L("\(count)件の下書きを削除しますか？", count == 1 ? "Delete 1 draft?" : "Delete \(count) drafts?"),
              message: sentences(L("写真と書いた題、説明は、この端末から消えます。",
                                   "The photos and text will be removed from this device."), undoRightAfter))
    }
}

// MARK: - アルバム、ハイライト、トランク

extension DeleteConfirmationText {
    /// 本文は Web の `/user/albums` と同じ
    static func album(_ title: String) -> Self {
        .init(title: title.isEmpty ? L("このアルバムを削除しますか？", "Delete this album?")
                : L("「\(title)」を削除しますか？", "Delete “\(title)”?"),
              message: L("招待リンクは使えなくなり、参加者はこのアルバムを開けなくなります。写真そのものは消えません。",
                         "The invite link will stop working and members will no longer be able to open this album. The photos themselves are not deleted."))
    }

    static var highlight: Self {
        .init(title: L("このハイライトを削除しますか？", "Delete this highlight?"),
              message: L("輪が消えるだけで、ストーリーはアーカイブに残ります。",
                         "Only the circle goes away — the stories stay in your archive."))
    }

    static var trunkLabel: Self {
        .init(title: L("このラベルを削除しますか？", "Delete this label?"),
              message: L("削除したラベルは戻せません。同じ写真のラベルは、もう一度は届きません。",
                         "A deleted label can\u{2019}t be restored, and the same photo won\u{2019}t bring it again."))
    }
}

// MARK: - 旅

extension DeleteConfirmationText {
    /// 自分だけの旅行プラン
    static func tripPlan(_ title: String) -> Self {
        .init(title: L("この旅行プランを削除しますか？", "Delete this trip?"),
              message: sentences(L("「\(title)」の日程とメモが消えます。投稿した写真は残ります。",
                                   "The schedule and notes in \"\(title)\" will be deleted. Photos you posted will stay."), noUndo))
    }

    /// 仲間と共有した旅行プラン（作った人が消すと、仲間全員から消える）。
    /// - Parameter canUndo: 消したあとに「元に戻す」が出るか（ホームの札から消したとき）
    static func sharedTripPlan(_ title: String, canUndo: Bool) -> Self {
        .init(title: L("「\(title)」を仲間全員から削除しますか？", "Delete \"\(title)\" for everyone?"),
              message: sentences(L("仲間のプランと会話も消えます。",
                                   "It will also be removed for everyone in the trip, along with the chat."),
                                 canUndo ? undoRightAfter : noUndo))
    }

    static func tripDay(_ number: Int) -> Self {
        .init(title: L("\(number)日目と、その日の予定を削除しますか？", "Delete day \(number) and its plans?"),
              message: sentences(L("ほかの日の予定は残ります。", "Plans on the other days will stay."), noUndo))
    }

    static var tripExpense: Self {
        .init(title: L("このメモを削除しますか？", "Delete this item?"),
              message: sentences(L("合計と精算の計算からも外れます。", "It will also be taken out of the total and the settle-up."),
                                 noUndo))
    }

    static var dayWords: Self {
        .init(title: L("この日のことばを削除しますか？", "Delete the words for this day?"),
              message: sentences(L("書いた文が消えます。この日の写真は残ります。", "What you wrote will be deleted. The photos for this day will stay."),
                                 noUndo))
    }
}

// MARK: - 会話

extension DeleteConfirmationText {
    /// メッセージの会話（会話の「…」と、受信箱の行を払う操作と長押しで同じ文、2026-11-30 判断）
    static var conversation: Self {
        .init(title: L("この会話を削除しますか？", "Delete this conversation?"),
              message: L("あなたの画面から会話が消えます。相手の画面には残ります。",
                         "The conversation is removed from your screen. It stays on theirs."))
    }

    static var allMessageRequests: Self {
        .init(title: L("リクエストをすべて削除しますか？", "Delete all requests?"),
              message: L("届いているリクエストが一覧から消えます。相手には知らされません。",
                         "All requests are removed from your list. The senders won't be told."))
    }

    /// グループから外されたあとに残っている会話。ボタンの字は1対1の会話と同じ「会話を削除」なので、同じ題で聞く
    static var removedGroupConversation: Self {
        .init(title: conversation.title,
              message: sentences(L("あなたの画面から会話が消えます。グループにいる人の画面には残ります。",
                                   "The conversation is removed from your screen. It stays for people in the group."), noUndo))
    }

    /// AI との前の会話（この端末だけに残している）。
    /// - Parameter keepsOpen: いま開いている会話があるか（消さずに残す）。開いていなければ「残ります」と言わない
    static func askConversations(keepsOpen: Bool) -> Self {
        let deleted = L("この端末に残した会話が消えます。", "Conversations kept on this device will be deleted.")
        let kept = L("いま開いている会話は残ります。", "The one you have open will stay.")
        return .init(title: L("前の会話をすべて削除しますか？", "Delete all earlier conversations?"),
                     message: keepsOpen ? sentences(deleted, kept, noUndo) : sentences(deleted, noUndo))
    }
}
