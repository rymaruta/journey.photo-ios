import Foundation

/// 「中身と確率」の画面の計算と言葉（SwiftUI を読まない。Linux で試せる）。確率はサーバーの `gachaPick` と同じ決まり
struct TrunkOdds: Equatable {
    /// 持っている部品（トランクをまだ読めていないときは空。印も「残り」も出さない）
    let owned: Set<String>
    /// 持っていない部品の数
    let left: Int
    /// 残りが少なく、持っていない部品だけが出る
    let onlyMissing: Bool
    private let percents: [TrunkPartRarity: Double]

    init(owned: Set<String> = []) {
        let missing = TrunkPartCatalog.all.filter { !owned.contains($0.id) }
        let onlyMissing = (1...TrunkGachaText.lastPartsMissingOnly).contains(missing.count)
        var percents: [TrunkPartRarity: Double] = [:]
        if onlyMissing {
            // 持っていない部品があるめずらしさだけで 70、25、5 の割合のまま引き、その中は等しく
            let counts = Dictionary(grouping: missing, by: \.rarity).mapValues(\.count)
            let total = counts.keys.reduce(0) { $0 + $1.percent }
            for (rarity, n) in counts { percents[rarity] = Double(rarity.percent) / Double(total) / Double(n) * 100 }
        } else {
            for rarity in TrunkPartRarity.allCases { percents[rarity] = TrunkGachaText.perPart(rarity) }
        }
        self.owned = owned
        self.left = missing.count
        self.onlyMissing = onlyMissing
        self.percents = percents
    }

    /// いまの1点あたりの確率（％）。もう出ないめずらしさは nil
    func perPart(_ rarity: TrunkPartRarity) -> Double? { percents[rarity] }

    func has(_ part: TrunkPart) -> Bool { owned.contains(part.id) }

    // MARK: 言葉

    func perPartText(_ rarity: TrunkPartRarity) -> String { perPart(rarity).map(TrunkGachaText.percentText) ?? Self.never }

    /// 部品1点の、いまの確率
    func perPartText(_ part: TrunkPart) -> String { onlyMissing && has(part) ? Self.never : perPartText(part.rarity) }

    /// 確率の前に置く名前（`lines` は狭い行で2行に分ける）
    func perPartTitle(lines: Bool = false) -> String {
        guard onlyMissing else { return Self.perPartTitle }
        return lines ? L("いまの\n1点あたり", "Per part\nnow") : L("いまの1点あたり", "Per part now")
    }

    /// 部品の読み上げ（「菊、めずらしい、1点あたり 0.60%、持っています」）
    func spoken(_ part: TrunkPart) -> String {
        ([part.name, part.rarity.name, "\(perPartTitle()) \(perPartText(part))"] + (has(part) ? [Self.have] : []))
            .joined(separator: L("、", ", "))
    }

    /// 上に残る1行の読み上げ
    var spokenStrip: String {
        ([perPartTitle()] + TrunkPartRarity.allCases.map { "\($0.name) \(perPartText($0))" }).joined(separator: L("、", ", "))
    }

    var leftTitle: String {
        L("いまは残り\(left)点です", left == 1 ? "1 part left to find" : "\(left) parts left to find")
    }

    static var title: String { L("中身と確率", "Odds") }
    static var perPartTitle: String { L("1点あたり", "Per part") }
    static var never: String { L("出ません", "Not now") }
    static var have: String { L("持っています", "You have it") }
    static var ownedNote: String { L("は持っている部品です", "Parts you have") }
    static var globeNote: String { L("ガラスの中の20個も、同じ割合です", "The 20 in the glass match these odds") }
    static func count(_ n: Int) -> String { L("\(n)点", Plural.count(n, "part")) }
    static var inside: String {
        L("\(TrunkPartKind.allCases.count)種類、\(TrunkPartCatalog.all.count)点",
          "\(TrunkPartKind.allCases.count) kinds, \(TrunkPartCatalog.all.count) parts")
    }

    /// 決まりの文（確率、持っている部品、残りが少ないとき、硬貨）
    static var rules: [String] {
        let last = TrunkGachaText.lastPartsMissingOnly
        return [
            L("同じめずらしさの部品は、どれも同じ確率です。", "Parts of the same rarity are equally likely."),
            L("持っている部品が出たときは、硬貨が戻ります。", "If a part you already have comes out, your coin is returned."),
            L("残りが\(last)点以下になると、持っていない部品だけが出ます。そのときは、1点あたりの確率も変わります。",
              "When \(last) or fewer parts are left, only parts you don\u{2019}t have come out, and the odds per part change."),
            L("硬貨は公開の投稿1件につき1枚（1日3枚まで）。お金では買えません。",
              "You get one coin per public post (up to 3 a day). Coins can\u{2019}t be bought."),
        ]
    }

    // MARK: 機械のガラスの中の20個

    struct Capsule: Equatable {
        let part: TrunkPart
        /// 球の中心を 0、縁を 1 とした位置と、傾き（度）
        let x: Double, y: Double, tilt: Double
    }

    /// ふつう14、めずらしい5、とてもめずらしい1（70、25、5% と同じ割合）。上から順
    static let globe: [Capsule] = """
        pin.1,-.291,-.277,-9 lock.2,.3,-.245,12 charm.6,-.001,-.153,7 pin.3,-.819,-.045,-14 lock.9,-.505,-.045,10
        tag.8,.506,-.008,-12 lining.1,.821,-.002,16 handle.1,-.2,.091,-6 key.12,.192,.095,14 patch.1,-.776,.267,-8
        tag.1,-.461,.267,9 key.8,.432,.298,-15 lining.5,.761,.307,-10 lock.8,.136,.405,6 corner.3,-.179,.405,-7
        pin.9,-.619,.539,13 key.4,.589,.571,-5 patch.11,-.021,.678,-13 handle.8,-.336,.678,11 corner.2,.293,.678,-9
        """.split(whereSeparator: \.isWhitespace).compactMap { item in
            let f = item.split(separator: ",").map(String.init)
            guard f.count == 4, let part = TrunkPartCatalog.part(f[0]), let x = Double(f[1]), let y = Double(f[2]), let tilt = Double(f[3])
            else { return nil }
            return Capsule(part: part, x: x, y: y, tilt: tilt)
        }

    /// 部品の見えている四角（96 の枠）。角金具と内張りは形で切り抜くので、枠の値を使う
    static func artBox(_ part: TrunkPart) -> TrunkRect {
        switch part.kind {
        case .corner: return TrunkRect(x: 12, y: 12, w: 72, h: 72)
        case .lining: return TrunkRect(x: 10, y: 10, w: 76, h: 76)
        default: return TrunkPartDrawing.contentBounds(TrunkPartDrawing.ops(part)) ?? TrunkRect(x: 0, y: 0, w: 96, h: 96)
        }
    }
}
