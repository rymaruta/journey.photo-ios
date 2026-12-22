import Foundation

/// ストーリーを裏で送る係（`StoryUploadCenter`）の様子を、**どの画面の上でも**知らせで出す（板 P41 案3・2026-12-22）。
///
/// 前は送っている間・載ったとき・送れなかったときの様子が、ホームの自分の輪にしか出なかった。地図やマイページへ
/// 移ると、送れたのか落ちたのか分からなかった。出すのは今ある知らせの部品（`ToastCenter`・`ToastOverlay`）で、
/// 置き場所もいつもの所（下のタブの上。下に押せる帯がある画面ではその上・`ToastPlacement`）。
///
/// 係が出来事を渡し（`Event`）、ここが知らせの中身（`Toast`）を決める。画面を持たないので値で試せる。
enum StoryUploadNotice {

    /// 係で起きたこと
    enum Event: Equatable {
        /// 送り始めた・送り直し始めた。`done` 本出して、全部で `total` 本
        case sending(done: Int, total: Int)
        /// 1本出して、次の1本へ進んだ（出ている「送っています」の2行目だけを替える）
        case progressed(done: Int, total: Int)
        /// 全部送り終えた
        case posted(total: Int)
        /// 送れずに止まった。`canRetry` は「もう一度」で直る見込みがあるか（言葉の判定の断りは同じ文では通らない）
        case failed(message: String, canRetry: Bool)
        /// 本人がやめた・人が替わって残りを捨てた。輪の確かめが言うので知らせは出さず、「送っています」を下ろす
        case ended

        /// 「送っています」の知らせ（印 `storySending` を付け、あとで2行目を替える・下ろす）
        var isSending: Bool {
            if case .sending = self { return true }
            return false
        }
    }

    /// 押せる一手
    enum Action: Equatable {
        /// 送れなかった残りを送り直す（`StoryUploadCenter.retry`）
        case retry
    }

    /// 出す知らせ
    struct Toast: Equatable {
        let text: String
        let detail: String?
        let kind: ToastCenter.Message.Kind
        let action: Action?
        /// 出しておく長さ。nil なら知らせの部品の決まり（3秒、一手つきは6秒）
        let seconds: TimeInterval?
    }

    /// 「送っています」を出しておく長さ。**送り終わる・落ちるまで出す**（次の知らせが上書きする）。
    /// ただし長い動画で画面の下をずっと覆わないよう、ここで下ろす（輪には出たまま。押せばすぐ下ろせる）
    static let sendingSeconds: TimeInterval = 20

    static var postedText: String { L("ストーリーを載せました", "Your story is up") }
    static var postedDetail: String { L("24時間見えます", "Visible for 24 hours") }
    static var failedText: String { L("ストーリーを送れませんでした", "Couldn\u{2019}t send your story") }

    /// 2行目の「2本中1本目」。1本だけのときは出さない
    static func position(done: Int, total: Int) -> String? {
        guard total > 1 else { return nil }
        let now = min(max(done + 1, 1), total)
        return L("\(total)本中\(now)本目", "\(now) of \(total)")
    }

    /// 出来事から知らせを決める。`ended` と、送り終えた後の「次の1本へ」は新しい知らせを出さない（nil）
    static func toast(for event: Event) -> Toast? {
        switch event {
        case .sending(let done, let total):
            return Toast(text: StoryQueue.sendingTitle, detail: position(done: done, total: total),
                         kind: .info, action: nil, seconds: sendingSeconds)
        case .progressed:
            return nil
        case .posted:
            return Toast(text: postedText, detail: postedDetail, kind: .success, action: nil, seconds: nil)
        case .failed(let message, let canRetry):
            let reason = message.trimmingCharacters(in: .whitespacesAndNewlines)
            // 写真の投稿の知らせと同じ一手の言葉（同じ操作は同じボタンの文・`PostUploadOutcome.retryAction`）
            return Toast(text: failedText, detail: reason.isEmpty ? nil : reason, kind: .failure,
                         action: canRetry ? .retry : nil, seconds: nil)
        case .ended:
            return nil
        }
    }

    /// 出ている「送っています」の2行目に入れる文（`progressed` のときだけ）
    static func progressDetail(for event: Event) -> String? {
        guard case .progressed(let done, let total) = event, done < total else { return nil }
        return position(done: done, total: total)
    }
}
