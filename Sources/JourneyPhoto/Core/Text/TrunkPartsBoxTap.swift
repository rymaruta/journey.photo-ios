import Foundation

/// 部品箱の言葉（押すとその場で付く・2026-11-23 判断・札 #711）
extension TrunkPartsBoxText {

    /// 付けた・外した知らせの「元に戻す」と、出している時間（案: 3 秒）
    static var undoTitle: String { L("元に戻す", "Undo") }
    static let undoSeconds: TimeInterval = 3

    static func equippedNotice(_ part: TrunkPart, on: Bool) -> String {
        on ? L("「\(part.name)」を付けました", "Put on \u{201C}\(part.name)\u{201D}")
            : L("「\(part.name)」を外しました", "Took off \u{201C}\(part.name)\u{201D}")
    }

    /// 上の小さいトランクの左上（「9 / 108 集めました」）
    static func collectedCaption(owned: Int, total: Int) -> String {
        L("\(owned) / \(total) 集めました", "\(owned) / \(total) collected")
    }

    /// 格子の下の一行
    static var tapHint: String { L("押すと付けます。もう一度押すと外します。", "Tap to put it on. Tap again to take it off.") }

    /// 持っていない部品を押したシート
    static var missingTitle: String { L("まだ持っていない部品です", "You don\u{2019}t have this part yet") }

    /// 持っていない部品のシートの文（2026-11-29 判断（札 #763）: 部品はカプセルからだけ出る）。
    /// 硬貨が無ければ、回せないので次の行でもらい方を言う（ボタンは出さない・`missingShowsGacha`）
    static func missingNote(coins: Int) -> String {
        let gacha = L("カプセルを回すと出ることがあります。", "It may come out of the capsule machine.")
        guard coins <= 0 else { return gacha }
        return gacha + "\n" + L("硬貨がありません。公開の投稿1件で1枚もらえます。", "No coins. You get one for each public post.")
    }

    static func missingShowsGacha(coins: Int) -> Bool { coins > 0 }

    static var missingGachaTitle: String { L("カプセルを回す", "Turn the capsule machine") }

    /// 下の帯の硬貨（押すとカプセルの機械）
    static func coinsTitle(_ coins: Int) -> String { L("硬貨 \(coins) 枚", Plural.count(coins, "coin")) }
}
