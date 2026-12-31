import Foundation

/// 投稿した写真を **Threads などの SNS にも載せる**。共有の画面（`UIActivityViewController`）に写真と文を渡す（Threads の公開の口は写真を
/// 渡せず、API は審査と利用者ごとの鍵が要る）。型の名前は Threads のままだが、中身はどの SNS でも同じ。
///
/// 渡す絵は共有カード（画素から描き直したもので、位置などの付帯情報は乗らない）。🔴 端末の原本は渡さない。
/// 文を受け取らないアプリのために、文はクリップボードにも置く（`ShareSheet`）
enum ThreadsShare {

    /// 投稿したら共有の画面を開くか（端末に覚える）
    static let defaultsKey = "upload.shareToThreads"
    /// 本文の上限（Threads の500字。X は280字で、長い説明は X の入力画面で削ってもらう）
    static let maxTextLength = 500

    /// 共有の画面に渡すもの（写真のデータと文）
    struct Bundle: Identifiable {
        let id = UUID()
        let images: [Data]
        let text: String
    }

    /// 外へ渡してよい投稿か。**公開・全体に公開だけ**——非公開・親しい友達だけの写真を外の SNS に流す口を作らない
    static func isEligible(published: Bool, audience: Audience) -> Bool {
        published && audience == .everyone
    }

    /// 末尾の見出し（owner 2026-10-02「Journey Photo／リンク」の形）。**すぐ下の行に写真のリンク**を
    /// 置く（Threads の本文は文字にリンクを付けられないので、名前の下に URL を並べる）
    static let signature = "Journey Photo"

    /// 添える文: 題・説明・撮影地を**空行で段落に分け**（owner 2026-10-02「タイトル／文章／撮影地(あれば) みたいな
    /// 改行を入れたい」）、最後に署名（と URL）を置く。無い項目の段落は作らない。上限を超えるときは前の方を詰めて、
    /// **署名と URL は必ず丸ごと残す**（途中で切れた URL は開けない）。**タグは入れない**——Threads は1投稿に1つしか
    /// トピックにならず、並べても飾りの文字になる
    static func text(title: String, description: String = "", location: String, url: URL?,
                     signature: String? = ThreadsShare.signature) -> String {
        var lines: [String] = []
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { lines.append(t) }
        // 説明の中の空行は詰める（段落の区切りと見分けがつかなくなる）
        let d = description.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
        if !d.isEmpty { lines.append(d) }
        let l = location.trimmingCharacters(in: .whitespacesAndNewlines)
        if !l.isEmpty { lines.append("📍 \(l)") }
        var head = lines.joined(separator: "\n\n")
        // 見出しと URL は**空行を挟まず**続ける（「Journey Photo」の下にリンク）
        let tail = [signature ?? "", url?.absoluteString ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
        let budget = maxTextLength - tail.count - (tail.isEmpty || head.isEmpty ? 0 : 2)
        if head.count > budget {
            head = budget > 1 ? String(head.prefix(budget - 1)) + "…" : ""
        }
        return [head, tail].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}
