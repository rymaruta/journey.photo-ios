import Foundation

/// 「場所の写真を見る」（Siri・ショートカット・案8）で受け取った場所の言葉を、地図の検索の言葉にする。
enum ShortcutPlace {

    /// 前後の空白と、話し言葉の終わり（「の写真」「の写真を見せて」）を落とす。空なら nil（地図だけ開く）
    static func query(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for tail in ["の写真を見せて", "の写真を見る", "の写真", "を見せて"] where text.hasSuffix(tail) {
            text = String(text.dropLast(tail.count))
            break
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
