import Foundation

/// コメント欄が空のときに出す「ひとことの候補」（2026-12-19 板「最高の案」の案6・40l）。
///
/// **押すと欄に入るだけで、送らない。** 入れたあとに書き足しても消してもよい（送るのはいつもの送信ボタン）。
/// 決まった文だけを出す（AI ではないので費用0、回数の上限も要らない）。
///
/// - 出すのは**欄が空のとき**だけ（空白と改行だけも空と見る・送信ボタンの判定と同じ）。1文字でも打てば消える
/// - **自分の写真では出さない**（「行ってみたいです」を自分に言わない）
/// - **返信中は出さない**（決まった文は写真への言葉で、人への返事の形ではない）
///
/// 画面を持たない層に置いてあるので、Linux の `swift test` で確かめられる
enum CommentSuggestions {

    /// 板 40l の4つ。並びもこの順
    static var phrases: [String] {
        [
            L("行ってみたいです", "I'd love to go there"),
            L("どこから撮りましたか？", "Where did you take this from?"),
            L("何時ごろですか？", "What time was it?"),
            L("すてきな色です", "Lovely colors"),
        ]
    }

    /// 候補を出すか
    static func shows(text: String, isMine: Bool, replying: Bool) -> Bool {
        !isMine && !replying && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 押したときに欄へ入れる文。**欄が空でなければ何もしない**（打ちかけを上書きしない）
    static func filled(_ phrase: String, into current: String) -> String {
        current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? phrase : current
    }
}
