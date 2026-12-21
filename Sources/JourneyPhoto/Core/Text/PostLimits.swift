import Foundation

/// 投稿で受け付けられる長さ。**サーバーの値を写したもの**
/// （`api-user/src/sanitize.ts` の `sanitizeTitle` / `sanitizeDescription`
/// / `sanitizeText(location, 200)`）。
///
/// **画面に出す数はここから取る。** 提案の絵には「6/50」「25/500」と
/// あったが、**サーバーは 200 と 2000 で切る**。画面だけ短く見せると、
/// 書ける文章を書けないと思わせるし、逆に長く見せると**黙って切られる**。
///
/// 超えたぶんは**サーバーが黙って切る**ので、画面側で止める
/// （切られたことに気づけないのがいちばん困る）。
enum PostLimits {
    static let title = 200
    static let description = 2_000
    /// 段落の形で送る説明の段落の数（`sanitizeDescription` の `slice(0, 50)`）
    static let descriptionParagraphs = 50
    static let location = 200
    /// ストーリーのひとこと（`stories.ts` の `truncate(caption, 200)`）
    static let storyCaption = 200
    /// コメント（`comments.ts` の `TEXT_MAX`）
    static let comment = 500
    /// ストーリーへの返信（`storyReplies.ts` の `TEXT_MAX`）
    static let storyReply = 200

    /// プロフィールの欄（`userProfile.ts` の `updateMyProfile`）。**超えたぶんはサーバーが黙って切る**
    /// ので、欄で止める。数え方は上と同じ UTF-16 の単位（`truncate` も `slice` も JavaScript の `length`）
    enum Profile {
        /// `truncate(displayName, 100)`
        static let displayName = 100
        /// `truncate(bio, 300)`
        static let bio = 300
        /// `instagram.slice(0, 100)`
        static let instagram = 100
        /// `website.slice(0, 200)`
        static let website = 200
        /// ひとこと（`truncate(statusText, 60)`）
        static let statusText = 60
        /// 居住地（`truncate(homeLocation, 60)`）
        static let homeLocation = 60
    }

    /// **サーバーと同じ数え方（UTF-16 の単位）。** `truncate`（`sanitize.ts`）は JavaScript の
    /// `length` で数えるので、絵文字は2つ以上に数える。字（書記素）で数えると、画面では上限内に
    /// 見えてもサーバーで黙って切られていた
    static func length(_ text: String) -> Int { text.utf16.count }

    /// 残りが少ないときだけ数を出す。**いつも出すと数字が気になって
    /// 書けなくなる**ので、2割を切ってから
    static func shouldShowCount(_ text: String, limit: Int) -> Bool {
        length(text) >= Int(Double(limit) * 0.8)
    }

    /// 欄の下に出す「あと12字」（残りが2割を切ってから。それまでは nil で何も出さない）。
    /// 2026-12-21 判断（細かい直し 10）: 上限で止める欄は、止まる手前で残りを見せる。前は数を出さずに
    /// 黙って打てなくなっていた（自己紹介、ひとこと、居住地、表示名、意見、通報の補足）。数え方はサーバーと同じ UTF-16
    static func remainingNote(_ text: String, limit: Int) -> String? {
        guard limit > 0, shouldShowCount(text, limit: limit) else { return nil }
        let left = max(0, limit - length(text))
        return L("あと\(left)字", "\(left) characters left")
    }

    /// 欄が変わったときに残す文。**ブラウザの `maxLength` に寄せて、入れようとした字のほうを削る。**
    ///
    /// 先頭から残して末尾を切ると、上限いっぱいの文の途中に打ち込んだ・貼った回に、画面の外の
    /// 末尾が黙って消えた。前の文と共通の頭と尻を残し、差し込んだ部分だけを残りの字数まで入れる
    /// （置き換えて貼った長い文も、入るぶんだけ入る）。
    /// - 頭と尻は**Unicode のスカラーで**比べる（結合文字を足した回に、直前の字を差し込みに
    ///   数えて消さない）
    /// - 差し込みの末尾の空白・改行は残す（カーソルの位置は分からないので、区切りを貼った文の
    ///   側に数える。段落の区切りが消えて、次の段落とつながらない）
    /// - 前の文がもう上限を超えていれば、減らす変更だけ受ける（入れた回に黙って切らない）
    static func limited(old: String, new: String, limit: Int) -> String {
        guard length(new) > limit else { return new }
        guard length(old) <= limit else { return length(new) <= length(old) ? new : old }
        let oldScalars = Array(old.unicodeScalars), newScalars = Array(new.unicodeScalars)
        var head = 0
        while head < oldScalars.count, head < newScalars.count, oldScalars[head] == newScalars[head] { head += 1 }
        var tail = 0
        while tail < oldScalars.count - head, tail < newScalars.count - head,
              oldScalars[oldScalars.count - 1 - tail] == newScalars[newScalars.count - 1 - tail] { tail += 1 }
        func text(_ scalars: ArraySlice<Unicode.Scalar>) -> String {
            var view = String.UnicodeScalarView()
            view.append(contentsOf: scalars)
            return String(view)
        }
        let prefix = text(newScalars[..<head])
        let suffix = text(newScalars[(newScalars.count - tail)...])
        let inserted = text(newScalars[head..<(newScalars.count - tail)])
        let room = limit - length(prefix) - length(suffix)
        guard room > 0 else { return old }
        // 末尾の空白・改行（区切り）は残し、その前を削る。後ろから数える（正規表現の `\s+$` は
        // 空白の長い並びで2乗の時間がかかった）。区切りが残りより長ければ、最後の1つだけ残す
        let insertedScalars = Array(inserted.unicodeScalars)
        var cut = insertedScalars.count
        while cut > 0, CharacterSet.whitespacesAndNewlines.contains(insertedScalars[cut - 1]) { cut -= 1 }
        let body = text(insertedScalars[..<cut])
        // 空白だけを貼った回は、入るぶんだけ入れる（区切りを1つに減らさない）
        guard !body.isEmpty else { return prefix + clamp(inserted, limit: room) + suffix }
        var trail = text(insertedScalars[cut...])
        if length(trail) >= room {
            // 区切りが残りより長ければ最後の1つだけ残す。残りが1字なら本文を入れる
            // （1行の欄で改行だけが入り、貼ったのに何も入らないように見えた）
            // （`\r\n` は2単位——本文が入らないなら区切りも入れない）
            let last = trail.last.map(String.init) ?? ""
            trail = length(last) < room ? last : ""
        }
        let kept = clamp(body, limit: room - length(trail)) + trail
        return prefix + (length(kept) <= room ? kept : clamp(inserted, limit: room)) + suffix
    }

    /// 読み込んだ値のある欄の `limited`。**読み込んだ値をそのまま入れた回は切らない**——
    /// 読み込みで欄に値を入れた瞬間にも欄の変化として届くので、上限を超えて保存されている値
    /// （上限ができる前の値など）が、開いただけで切られ、触っていない欄まで保存で送られた。
    /// 一度入れば、そのあとは `limited` の「前の文が超えていれば減らす変更だけ受ける」で扱う
    static func limitedEdit(old: String, new: String, limit: Int, loaded: String?) -> String {
        if let loaded, new == loaded { return new }
        return limited(old: old, new: new, limit: limit)
    }

    /// 上限を超えている欄の知らせ（「72/60・60字まで。この欄を直して保存すると 60字に切れます」）。
    /// **超えていなければ nil。** `limitedEdit` は読み込んだ値を切らずに残す。触らなければ
    /// 送らない（`ProfileDraft.patch`）ので切れないが、直して保存するとサーバーで上限に切られる。
    /// 数え方は `length`（サーバーと同じ UTF-16。投稿の字数の表示と同じ出し方）
    static func overLimitNote(_ text: String, limit: Int) -> String? {
        let count = length(text)
        guard count > limit else { return nil }
        return L("\(count)/\(limit)、\(limit)字まで。この欄を直して保存すると \(limit)字に切れます",
                 "\(count)/\(limit), up to \(limit) characters. If you edit this field and save, it will be cut to \(limit)")
    }

    /// 上限で切る（画面側で止める）。**字の途中では切らない**（サーバーの `truncate` と同じく、
    /// 上限に収まる最後の字まで）
    static func clamp(_ text: String, limit: Int) -> String {
        guard length(text) > limit else { return text }
        var used = 0
        var end = text.startIndex
        for index in text.indices {
            let next = text.index(after: index)
            used += text[index..<next].utf16.count
            guard used <= limit else { break }
            end = next
        }
        return String(text[..<end])
    }
}
