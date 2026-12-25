import XCTest
@testable import JourneyPhoto

/// 正しい名前で聞けば、その所が出る（2026-12-25 判断）。前は「京都 島原」が清水寺になり、「ノヴァリャに行きたい」は断られていた。
/// 本物の索引は大きいので、本物の全部の名前（8,908か所）を流して見つかった、外れる名前の形を1つずつ置く。
/// 似た字の、よく知られた所と地名も入れる（前はそちらが出ていた）
final class AskSpotNameTests: XCTestCase {

    private static func spot(_ name: String, _ category: String, _ prefecture: String?, _ city: String?, country: String = "日本", fame: Int = 3, aliases: [String] = [], summary: String = "見晴らしのよい所です。") throws -> OfficialSpot {
        try JSONDecoder.api.decode(OfficialSpot.self, from: JSONSerialization.data(withJSONObject: [
            "spotId": name, "slug": name, "name": name, "category": category, "stage": "published", "fame": fame, "summary": summary, "aliases": aliases,
            "region": ["country": country, "prefecture": prefecture, "city": city].compactMapValues { $0 }]))
    }

    /// 外れていた名前の形
    private static func hard() throws -> [OfficialSpot] {
        [
            // 案内の文か名前の「ノヴァ」が、AI の名前に当たっていた
            try spot("ドン・ルイス1世橋", "橋", "ポルト県", "ポルト", country: "ポルトガル", fame: 6, summary: "ポルトとヴィラ・ノヴァ・デ・ガイアを結ぶ橋です。"),
            try spot("ポルトフィーノ", "町並み", "リグーリア州", nil, country: "イタリア", fame: 5, summary: "ジェノヴァ県にある港町です。"),
            try spot("ソルカン橋", "橋", nil, "ソルカン", country: "スロベニア", summary: "ノヴァ・ゴリツァの近くの石の橋です。"),
            try spot("石の花", "記念碑", nil, nil, country: "クロアチア", summary: "ヤセノヴァツにある記念碑です。"),
            try spot("ノヴァ・グラディシュカ", "町並み", nil, nil, country: "クロアチア"), try spot("ノヴァリャ", "町並み", nil, nil, country: "クロアチア"),
            // 使い方の質問と読んでいた
            try spot("ストーカー城", "城", "スコットランド", nil, country: "イギリス", fame: 4),
            // 空白で区切った名前
            try spot("京都 島原", "町並み", "京都府", "京都市下京区", fame: 4), try spot("徳島 観音寺", "寺社", "徳島県", "徳島市"), try spot("讃岐 広島", "島", "香川県", "丸亀市", fame: 1),
            try spot("須佐 高山", "山", "山口県", "萩市"), try spot("夏泊 大島", "島", "青森県", "東津軽郡平内町"), try spot("呉 情島", "島", "広島県", "呉市"),
            try spot("妙成寺 五重塔", "寺社", "石川県", "羽咋市"), try spot("播州 清水寺（加東市）", "寺社", "兵庫県", "加東市"), try spot("パタン (ネパール)", "町並み", nil, nil, country: "ネパール", fame: 5),
            // 30字を超える名前
            try spot("エル・ピナカテ・イ・グラン・デシエルト・デ・アルタル生物圏保護区", "自然", "ソノラ州", nil, country: "メキシコ"),
            try spot("タウマタファカタンギハンガコアウアウオタマテアトゥリプカカピキマウンガホロヌクポカイフェヌアキタナタフ", "山", nil, nil, country: "ニュージーランド"),
        ]
    }

    /// 前に代わりに出ていた所と、その土地のよく知られた所
    private static func others() throws -> [OfficialSpot] {
        var out = [
            try spot("清水寺", "寺社", "京都府", "京都市東山区", fame: 10), try spot("原爆ドーム", "史跡", "広島県", "広島市中区", fame: 10), try spot("高山陣屋", "史跡", "岐阜県", "高山市", fame: 7),
            try spot("眉山", "山", "徳島県", "徳島市", fame: 6), try spot("伊豆大島", "島", "東京都", "大島町", fame: 7), try spot("グラン＝プラス", "広場", nil, "ブリュッセル", country: "ベルギー", fame: 8),
            try spot("ネパール中央動物園", "動物園", nil, "カトマンズ", country: "ネパール"),
        ]
        for i in 0..<10 { out.append(try spot("塔の寺\(i)", "寺社", "京都府", "京都市北区", fame: 8, aliases: ["五重塔"])) }
        return out
    }

    private func ask(_ q: String, _ spots: [OfficialSpot]) async -> [String] {
        await AskBrief.make(q, spots: spots, here: nil) { rows, _ in rows }.picks.map(\.spot.name)
    }

    func testEveryNameFindsItsSpot() async throws {
        let hard = try Self.hard(), rows = hard + (try Self.others())
        for s in rows {
            for q in ["\(s.name)に行きたい", "\(s.name)の見どころは？"] {
                let names = await ask(q, rows)
                XCTAssertTrue(names.contains(s.name), "\(q): \(names)")
                XCTAssertFalse(AskGuard.declinesBeforeAsking(q), q)
            }
        }
    }

    /// 空白入りの名前の辞書を分けても、空白を除いた字でも引ける。似た字の所は混ざらない
    func testSpacedNames() async throws {
        let rows = try Self.hard() + Self.others()
        let joined = await ask("京都島原に行きたい", rows)
        XCTAssertEqual(joined, ["京都 島原"])
        let spaced = await ask("京都 島原に行きたい", rows)
        XCTAssertEqual(spaced, ["京都 島原"])
        let near = await AskBrief.make("京都 島原の近くのお寺", spots: rows, here: nil) { r, _ in r }
        XCTAssertEqual(near.conditions.spotIds, ["京都 島原"])
        // 空白で並べた2つの言葉は、2つの言葉のまま
        let temple = await AskBrief.make("京都 お寺", spots: rows, here: nil) { r, _ in r }
        XCTAssertEqual(temple.conditions.place?.label, "京都府")
        XCTAssertNil(temple.conditions.named)
    }

    // MARK: - 海外の地名と同じ名前

    private func towns() throws -> [OfficialSpot] {
        [try Self.spot("ハンガロア", "町並み", "バルパライソ州", "イースター島", country: "チリ"), try Self.spot("アフ・アキビ", "遺跡", "バルパライソ州", "イースター島", country: "チリ"),
         try Self.spot("イースター島", "島", "バルパライソ州", nil, country: "チリ", fame: 8),
         try Self.spot("グレイスランド", "建築", "テネシー州", "メンフィス", country: "アメリカ", fame: 6), try Self.spot("メンフィス", "遺跡", "ギザ県", nil, country: "エジプト", fame: 7),
         try Self.spot("川辺の浜", "海岸", "テネシー州", "メンフィス", country: "アメリカ")]
    }

    /// 地名だけの質問は、同じ名前の観光スポットを1枚目に
    func testPlaceOnlyQuestionStartsWithTheSpotOfThatName() async throws {
        let rows = try towns()
        for q in ["イースター島に行きたい", "イースター島", "イースター島に行ってみたいな", "いつかイースター島に行きたい！", "イースター島へ旅行に行きたいです", "イースター島に旅行したい"] {
            let names = await ask(q, rows)
            XCTAssertEqual(names.first, "イースター島", q)
            XCTAssertEqual(Set(names), ["イースター島", "ハンガロア", "アフ・アキビ"], q)
        }
        let memphis = await ask("メンフィスに行きたい", rows)
        XCTAssertEqual(memphis.first, "メンフィス")
        XCTAssertTrue(memphis.contains("グレイスランド"))
        // その土地の所を探す質問には足さない
        for q in ["メンフィスのおすすめの所は？", "メンフィスで海", "メンフィスの海に行きたい", "メンフィスの観光スポットを教えて", "メンフィスの見どころは？"] {
            let names = await ask(q, rows)
            XCTAssertFalse(names.contains("メンフィス"), "\(q): \(names)")
            XCTAssertFalse(names.isEmpty, q)
        }
    }

    /// 日本の地名は、今までどおり地名（「富山」は富山県。千葉の富山を1枚目にしない）
    func testJapanesePlacesStayPlaces() async throws {
        let rows = [try Self.spot("富山", "山", "千葉県", "南房総市"), try Self.spot("黒部ダム", "建築", "富山県", "中新川郡立山町", fame: 9)]
        let names = await ask("富山に行きたい", rows)
        XCTAssertEqual(names, ["黒部ダム"])
    }
}
