import Foundation

/// 海外の国を、地域ごとにまとめる（観光スポットの全国の一覧の並びと、上の「跳ぶ」チップ）。
///
/// 並べ方（2026-11-29 owner）: 旅行で人気の高いヨーロッパを先に、アジアは最後の方。
/// 各地域の中の国は、人気の順（この表の並び）。表に無い国は、その地域の外の「その他の国」として最後に名前順で並べる。
/// 国の名前は台帳（`region.country`）の日本語表記。
enum WorldRegions {

    struct Area: Equatable {
        let name: String
        let english: String
        let countries: [String]
    }

    static let all: [Area] = [
        Area(name: "ヨーロッパ", english: "Europe", countries: [
            "フランス", "イタリア", "スペイン", "イギリス", "ドイツ", "ギリシャ", "スイス", "オーストリア", "ポルトガル",
            "オランダ", "ベルギー", "チェコ", "ハンガリー", "クロアチア", "ポーランド", "アイルランド", "スロベニア",
            "バチカン市国", "ノルウェー", "スウェーデン", "デンマーク", "フィンランド", "アイスランド",
            // 2026-12-22: 海外の第13束で増えた国（下の各地域の最後も）
            "マルタ", "モナコ", "ルクセンブルク", "エストニア", "ラトビア", "リトアニア", "スロバキア", "ルーマニア",
            "ブルガリア", "モンテネグロ", "ボスニア・ヘルツェゴビナ", "セルビア",
        ]),
        Area(name: "北米", english: "North America", countries: ["アメリカ", "カナダ", "メキシコ"]),
        Area(name: "オセアニア", english: "Oceania", countries: ["オーストラリア", "ニュージーランド", "フィジー", "パラオ"]),
        Area(name: "中南米", english: "Latin America", countries: [
            "ブラジル", "ペルー", "アルゼンチン", "チリ", "ボリビア", "キューバ", "コスタリカ",
        ]),
        Area(name: "中東とアフリカ", english: "Middle East & Africa", countries: [
            "トルコ", "エジプト", "モロッコ", "ヨルダン", "アラブ首長国連邦", "ジョージア", "ウズベキスタン", "イラン",
            "南アフリカ", "ケニア", "タンザニア", "ジンバブエ", "チュニジア", "アルメニア", "モーリシャス", "ナミビア",
        ]),
        Area(name: "アジア", english: "Asia", countries: [
            "台湾", "韓国", "タイ", "ベトナム", "シンガポール", "香港", "マカオ", "中国", "インド", "インドネシア",
            "マレーシア", "フィリピン", "カンボジア", "ラオス", "ミャンマー", "ネパール", "スリランカ", "モンゴル",
            "ブータン", "ブルネイ",
        ]),
    ]

    /// 国の並び順の鍵（地域の番号 × 100 + 地域の中の順）。表に無い国は最後（大きい数）
    static func order(of country: String) -> Int {
        for (i, area) in all.enumerated() {
            if let j = area.countries.firstIndex(of: country) { return i * 100 + j }
        }
        return Int.max
    }

    /// 国が属する地域（表に無ければ nil）
    static func area(of country: String) -> Area? {
        all.first { $0.countries.contains(country) }
    }
}
