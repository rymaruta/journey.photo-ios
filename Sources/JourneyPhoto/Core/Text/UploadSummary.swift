import Foundation

/// まとめて投稿したときの結果の伝え方。
///
/// **`@MainActor` の型に置かない**（`TagInput` と同じ理由——テストから
/// 呼べなくなる。この轍は3回目なので、最初からこちらに置く）。
enum UploadSummary {

    /// 送れなかったあとの「もう一度」の名前（2026-11-12 判断・案「投稿まわりのデザイン」02）。
    /// 前の写真が上がっていれば「n枚目からもう一度」（どこから送り直すかを言う）、1枚目から落ちていれば「もう一度送る」
    ///
    /// - Parameter from: 最初に送れなかった写真の、送った束の中の番号（1 から）
    static func resendTitle(from: Int) -> String {
        from <= 1 ? Labels.Common.sendAgain : L("\(from)枚目からもう一度", "Retry from photo \(from)")
    }

    /// 最初に送れなかった写真の番号（1 から）。送れなかった写真が無ければ nil
    ///
    /// - Parameters:
    ///   - queue: 送った順の写真
    ///   - failed: 送れなかった写真
    static func resendStart<ID: Equatable>(queue: [ID], failed: [ID]) -> Int? {
        queue.firstIndex(where: { failed.contains($0) }).map { $0 + 1 }
    }

    /// 送り終えたあとに「n枚目からもう一度」を出す番号。**やめた回は出さない**（自分で止めたのに
    /// 送り直しを勧めない・2026-11-12 確かめ役）。送れなかった写真が無ければ nil
    static func resendAfterSubmit<ID: Equatable>(queue: [ID], failed: [ID], cancelled: Bool) -> Int? {
        cancelled ? nil : resendStart(queue: queue, failed: failed)
    }

    /// この失敗で**次の写真へ進まずに止める**か（2026-12-21）。通信が届かない・時間切れのときだけ。
    ///
    /// 🔴 止めずに進むと、1枚目だけ届かず2枚目から上がることがある。投稿の並びは保存した順（`createdAt`）なので、
    /// あとから送り直した1枚目が最後に回り、順番と表紙が入れ替わっていた。写真そのものの断り（言葉の判定・
    /// 大きさ・形式）は、その1枚だけの理由なので次へ進む
    static func stopsSending(_ error: Error) -> Bool {
        (error as? APIError) == .unreachable
    }

    /// 写真の並び（id の順）が変わっていなければ、送り直しの番号を残してよい。外した・足した・並べ替えたら下ろす
    /// （題や説明を直しただけなら残す）
    static func keepsResend<ID: Equatable>(old: [ID], new: [ID]) -> Bool {
        old == new
    }

    /// 圏外のときの一言（案 02）。書いた物は残っている・つながれば送れる、を言う（トーストにしない）
    static var offlineNote: String {
        L("圏外のため送れません。書いた内容は残っています。つながると「投稿する」で送れます。",
          "You\u{2019}re offline, so this can\u{2019}t be sent. What you wrote is kept. Tap \u{201C}Post\u{201D} once you\u{2019}re connected.")
    }

    /// 結果の一言。**何枚上がって、何枚残ったか**を必ず出す。
    ///
    /// - Parameter songFailures: 写真は上がったが**曲を付けられなかった**枚数。
    ///   写真の投稿としては成功なので `failures` には入らない。ここを数えないと
    ///   「全部成功」と見なされて画面が閉じ、**曲が付いていないことが
    ///   本人に一度も伝わらない**（`UploadView` は `didPostAll` で閉じる）。
    static func message(done: Int, failures: [String], cancelled: Bool,
                        songFailures: Int = 0) -> String? {
        if failures.isEmpty && !cancelled {
            guard songFailures > 0 else { return nil }
            return L("\(done)枚を投稿しましたが、曲を付けられませんでした",
                     "Posted \(done), but the song couldn't be attached")
        }
        if cancelled && failures.isEmpty {
            let head = done == 0
                ? L("やめました", "Stopped")
                : L("やめました（\(done)枚は投稿しました）", "Stopped (\(done) posted)")
            return head + songNote(songFailures)
        }
        let head = done == 0
            ? L("投稿できませんでした", "Couldn't post")
            : L("\(done)枚は投稿しました。残りは投稿できていません", "\(done) posted; the rest didn't go through")
        guard let reason = failures.first else { return head + songNote(songFailures) }
        return "\(head)（\(reason)）" + songNote(songFailures)
    }

    /// 撮った写真が並んだあとの一言。**今の状態から言い直す。**
    ///
    /// - 読めなかったライブラリの写真が選ばれたままなら、その枚数を言う。言わないと、
    ///   その写真が抜けたまま投稿できる（写真を外しても読み直さない）
    /// - 前の送信で曲を付けられなかったなら、それも言う。その写真はもう並びに居ない
    ///   ので、消すと二度と伝わらない
    /// - 「残りは投稿できていません」とその理由は引き継がない。写真を足すと送信の
    ///   まとめが消えるのは以前から同じ（落ちた写真は並びに残るが、失敗の印は無い。
    ///   理由まで残すなら別の作りが要る）
    static func afterCapture(unreadable: Int, songFailures: Int) -> String? {
        var parts: [String] = []
        if unreadable > 0 {
            parts.append(L("\(unreadable)枚は読み込めませんでした", "\(unreadable) photo(s) couldn't be loaded"))
        }
        if songFailures > 0 {
            parts.append(L("前に投稿した\(songFailures)枚に曲を付けられませんでした",
                           "The song couldn't be attached to \(songFailures) photo(s) posted earlier"))
        }
        // 一文ならこれまでの知らせと同じく句点なし。二文なら両方に付けて揃える
        guard parts.count > 1 else { return parts.first }
        return parts.map { $0 + L("。", ".") }.joined(separator: L("", " "))
    }

    /// 保存が「保存済み」の 409 で断られたか（`api-user/src/upload.ts` の
    /// `ConditionalCheckFailedException` の枝。本文は `{ error }` だけで、コードは無い）。
    ///
    /// **前の送信の保存が通っていて、今回は公開範囲が違う**ときだけ返る。同じ 409 の
    /// 「この画像はすでに登録されています」（他人の写真とぶつかった・行と画像が合わない）は
    /// 上がっていないので含めない。サーバーの文言が変わったらここも直す（日本語だけで返る）
    static func isSavedAlready(_ serverMessage: String) -> Bool {
        // **前方一致で見る。** 部分一致だと、別の断りの文中に「保存済み」が出ただけで上がったことにする
        serverMessage.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("この写真は保存済み")
    }

    static func isSavedAlready(_ error: APIError) -> Bool {
        if case .server(409, let message) = error { return isSavedAlready(message) }
        return false
    }

    /// 前の公開範囲で投稿済みだった写真と、そのあと運営が非公開にした写真の知らせを、結果の一言に足す
    static func withSavedEarlier(_ summary: String?, savedEarlier: Int, hiddenByAdmin: Bool = false) -> String? {
        if hiddenByAdmin {
            let rest = withSavedEarlier(summary, savedEarlier: savedEarlier)
            return [rest, APIError.hiddenByAdminText()].compactMap { $0 }.joined(separator: L("　", " "))
        }
        guard savedEarlier > 0 else { return summary }
        let note = savedEarlier == 1
            ? L("前に選んだ公開範囲で投稿済みです。公開範囲は写真の編集から変えられます",
                "This photo was already posted with the visibility you chose before. You can change it from Edit photo.")
            : L("\(savedEarlier)枚は前に選んだ公開範囲で投稿済みです。公開範囲は写真の編集から変えられます",
                "\(savedEarlier) photos were already posted with the visibility you chose before. You can change it from Edit photo.")
        guard let summary else { return note }
        return summary + L("　", " ") + note
    }

    /// 元の写真が付かなかったこと（`InspiredBy.droppedNote`）を、結果の一言に足す。
    /// **投稿は成功**——ほかの知らせが無ければこの一言だけ（画面は閉じずに見せる）
    static func withInspiredDropped(_ summary: String?, dropped: Bool) -> String? {
        guard dropped else { return summary }
        guard let summary else { return InspiredBy.droppedNote }
        return summary + L("　", " ") + L("元の写真は付けられませんでした（非公開になったか、削除された可能性があります）",
                                          "The original photo couldn't be attached (it may have been made private or deleted).")
    }

    /// **曲のことは、どの結末でも言う。** 先頭の分岐でしか見ていなかった頃は、
    /// 途中でやめた回・他の写真が失敗した回に、曲が付かなかったことが
    /// 一度も伝わらなかった。
    private static func songNote(_ songFailures: Int) -> String {
        guard songFailures > 0 else { return "" }
        return L("　曲は付けられませんでした。", " The song couldn't be attached.")
    }
}
