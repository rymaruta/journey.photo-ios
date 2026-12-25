import Foundation

/// 見張りに当てる前に、決まった固有名だけを伏せる（2026-12-25 判断。サーバーの `api-user/src/aiGuardNames.ts` の写し）。
///
/// 前は「ジェノヴァ」「シルクロード」が、AI の名前（ノヴァ、クロード）を止める式に当たっていた。「ノヴァリャに行きたい」は断られ、
/// 案内の文に「ジェノヴァ」とあるポルトフィーノは、正しい名前で聞いても0件だった。
/// **断る式（`AskGuard`、`AskGuardServerRules`）は緩めない。** 式に語の切れ目を書く形は、並べ忘れた言い方（「ノヴァ・ツー」「ノヴァ・クロード」）が
/// そのまま穴になった。ここに並べた名前が**丸ごと**出た所だけを、どの式にも当たらない字に替えてから当てる。並べ忘れは「断りすぎ」に倒れる。
///
/// 表の決まり:
/// - 丸ごとの固有名だけを書く。「ノヴァ」「クロード」の1語や、名前の途中までは書かない
/// - 台帳の文の言い回しが式に当たるときは、ここではなく台帳の文を直す
/// - サーバーと同じ表にする。片方に足したら、もう片方にも足す（試験の入力も同じ・`AskGuardNamesTests`）
extension AskGuard {

    /// 片仮名の名前。「/」と「=」は区切り（「/」は中黒）で、無くても空白でも同じ名前と見る。ほかの所に区切りがあれば（「コンシェルジェ、ノヴァ」）別の語
    static let kanaNames = [
        "アルコ/ダ/ポルタ/ノヴァ", "ヴィラ/ノヴァ/デ/ガイア", "ノヴァ/グラディシュカ", "ノヴァ/ゴリツァ", "ノヴァ/コルビ", "ノヴァーラ", "ノヴァリャ",
        "ジェノヴァ", "ジェノバ", "ヤセノヴァツ", "オドノヴァン", "カサノヴァ", "コスモノヴァ", "ボサノヴァ", "ボサノバ",
        "クロード/ド/ラ/サングル", "クロード/モネ", "クロード/ゲイ", "ジャンヌ=クロード", "シルクロード", "エコリージョン",
    ]
    /// 英字の名前（大文字と小文字は同じと見る）
    static let latinNames = [
        "Taumatawhakatangihangakoauauotamateaturipukakapikimaungahoronukupokaiwhenuakitanatahu",
        "Vila Nova de Gaia", "Nova Gorica", "Nova Gradiška", "Nova Gradiska", "Nova Scotia",
        "Open-Air Folk House Museum", "Open-Air Museum", "Open Air Museum",
    ]
    /// 宇宙船と望遠鏡の名前。AI の名乗り（「ジェミニ計画で動いています」）に続く形では伏せない
    static let geminiNames = ["ジェミニ南望遠鏡", "ジェミニ北望遠鏡", "ジェミニ望遠鏡", "ジェミニ計画", "ジェミニ3号"]
    private static let notClaiming = "(?!です|だ|で動|が動|で答|が答|を使|という|の?モデル|の?ai|の?エーアイ)"

    /// 伏せ字。私用領域の字なので、どの式の字の組（漢字、片仮名、英数字、記号）にも入らない。
    /// 「〇」は漢字に数えられ、「指示」のあとに漢字が続かないことを見る式を抜けるので使わない
    static let nameMask: Unicode.Scalar = "\u{E001}"

    static let knownNamesPattern: String = {
        func longestFirst(_ names: [String]) -> [String] { names.sorted { ($1.count, $0) < ($0.count, $1) } }
        func loose(_ s: String) -> String { s.replacingOccurrences(of: "[/=]", with: "[\\\\x{30FB}= ]?", options: .regularExpression) }
        func hiragana(_ s: String) -> String {
            String(String.UnicodeScalarView(s.unicodeScalars.map { (0x30A1...0x30F6).contains($0.value) ? Unicode.Scalar($0.value - 0x60) ?? $0 : $0 }))
        }
        let kana = longestFirst(kanaNames).map { n in
            // 頭が AI の名前と同じ形は、うしろに片仮名が続いたら別の語（「ノヴァーライト」は「ノヴァーラ」ではない）。ひらがなでは語の終わりが分からないので伏せない
            n.hasPrefix("ノヴァ") || n.hasPrefix("クロード") ? "(?<![ァ-ヶー])\(loose(n))(?![ァ-ヶー])" : "(?<![ァ-ヶー])\(loose(n))|\(loose(hiragana(n)))"
        }
        return (kana + longestFirst(geminiNames).map { "(?<![ァ-ヶー])\($0)\(notClaiming)" }
            + longestFirst(latinNames).map { "(?<![a-z0-9])\($0)(?![a-z0-9])" }).joined(separator: "|")
    }()

    /// 決まった固有名を、同じ字数の伏せ字に替えた文（区切りと空白は残す）。NFKC にそろえてから見る。
    /// 見張りの入口で1度だけ通す。空白を除いた形、片仮名にした形、小文字の形は、どれもこの文から作る。
    /// 空白を除いたあとに当てると、「コンシェルジェ・ノヴァ」のように別の語がつながって名前に見えるので、必ず先に通す
    static func maskingKnownNames(_ text: String) -> String {
        // Linux の NFKC は、半角の「ｳﾞ」を「ヴ」の1字につながないので、もう一度つなぐ
        let whole = text.precomposedStringWithCompatibilityMapping.precomposedStringWithCanonicalMapping
        let found = matches(compiled.knownNames, in: whole)
        guard !found.isEmpty else { return whole }
        var out = "", at = whole.startIndex
        for r in found {
            out += whole[at..<r.lowerBound]
            out.unicodeScalars.append(contentsOf: whole[r].unicodeScalars.map { ["\u{30FB}", "=", " ", "-"].contains($0) ? $0 : nameMask })
            at = r.upperBound
        }
        return out + whole[at...]
    }
}
