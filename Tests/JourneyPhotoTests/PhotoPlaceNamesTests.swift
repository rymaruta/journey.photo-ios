import XCTest
@testable import JourneyPhoto

/// AI の答えた名前を台帳に突き合わせる（`PhotoPlaceNames`・2026-12-26）。違う場所を出すくらいなら出さない
final class PhotoPlaceNamesTests: XCTestCase {

    /// 市区町村の表は、Linux の `swift test` ではアプリの束に無い
    private static let offices: [MunicipalOffices.Entry] = {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/JourneyPhoto/Resources/japan-municipal-offices.json")
        return (try? Data(contentsOf: file)).map(MunicipalOffices.parse) ?? []
    }()

    private func spot(_ slug: String, _ name: String, en: String? = nil, prefecture: String? = nil, city: String? = nil,
                      country: String? = nil, aliases: [String]? = nil, stage: String = "published") throws -> OfficialSpot {
        var region: [String: Any] = [:]
        region["prefecture"] = prefecture
        region["country"] = country
        region["city"] = city
        var row: [String: Any] = ["spotId": "sp_\(slug)", "slug": slug, "name": name, "stage": stage, "region": region,
                                  "coords": ["lat": 34.35, "lng": 130.89]]
        row["nameEn"] = en
        row["aliases"] = aliases
        return try JSONDecoder.api.decode(OfficialSpot.self, from: JSONSerialization.data(withJSONObject: row))
    }

    private func names() throws -> PhotoPlaceNames {
        PhotoPlaceNames(index: [
            try spot("tsunoshima", "角島大橋", en: "Tsunoshima Bridge", prefecture: "山口県"),
            try spot("kinkaku", "鹿苑寺（金閣寺）", en: "Kinkaku-ji", prefecture: "京都府"),
            try spot("zocalo", "ソカロ", en: "Zócalo", country: "メキシコ"),
            try spot("hase-nara", "長谷寺", prefecture: "奈良県"), try spot("hase-kana", "長谷寺", prefecture: "神奈川県"),
            try spot("karasu", "カラス", prefecture: "東京都"),
            try spot("draft", "下書きの岬", prefecture: "東京都", stage: "review"),
        ], aliases: ["kinkaku": ["金閣"]], offices: Self.offices)
    }

    func testOnlyExactLedgerNamesAreShown() throws {
        let names = try names()
        func match(_ name: String, en: String = "", area: String = "", country: String = "") -> [String] {
            names.match([.init(name: name, nameEn: en, area: area, country: country)]).map(\.slug)
        }
        XCTAssertEqual(match("角島大橋"), ["tsunoshima"])
        XCTAssertEqual(match("架空の岬"), [], "台帳に無い名前を出した")
        XCTAssertEqual(match("角島"), [], "含むだけの名前を出した")
        XCTAssertEqual(match("角島大橋の夕日"), [])
        XCTAssertEqual(match("鹿苑寺", area: "京都市", country: "日本"), ["kinkaku"], "かっこ書きを外した名前")
        XCTAssertEqual(match("金閣"), ["kinkaku"], "別名")
        XCTAssertEqual(match("", en: "KINKAKUJI", area: "京都府"), ["kinkaku"])
        XCTAssertEqual(match("", en: "zocalo", country: "メキシコ"), ["zocalo"])
        XCTAssertEqual(match("", en: "zocalo", country: "スペイン"), [])
        XCTAssertEqual(match("", en: "Tsunoshima Bridge", country: "日本"), [], "日本の所を、地域を確かめずに英語名だけで出した")
        XCTAssertEqual(match("ｶﾗｽ"), ["karasu"])
        XCTAssertEqual(match("ガラス"), [], "濁点を落とした")
        XCTAssertEqual(match("下書きの岬"), [], "公開していない所を出した")
        XCTAssertEqual(match(""), [])
        XCTAssertEqual(names.match([.init(name: "金閣"), .init(name: "角島大橋"), .init(name: "鹿苑寺", area: "京都市")]).map(\.slug),
                       ["kinkaku", "tsunoshima"])
    }

    /// 同じ名前の、ほかの国や県の所を出さない（見直しで見つかった実例）
    func testNamesInAnotherCountryOrPrefectureAreDropped() throws {
        let names = PhotoPlaceNames(index: [
            try spot("merdeka", "ムルデカ・スクエア", en: "Merdeka Square", prefecture: "クアラルンプール", country: "マレーシア",
                     aliases: ["独立広場", "Independence Square"]),
            try spot("central", "セントラル・マーケット", en: "Central Market", prefecture: "クアラルンプール", country: "マレーシア"),
            try spot("kiyomizu", "清水寺", en: "Kiyomizu-dera", prefecture: "京都府", city: "京都市東山区"),
            try spot("hase", "長谷寺", en: "Hasedera Temple", prefecture: "奈良県", city: "桜井市"),
            try spot("jindai-tokyo", "深大寺", en: "Jindaiji Temple", prefecture: "東京都", city: "調布市"),
            try spot("jindai-chiba", "甚大寺", en: "Jindaiji Temple", prefecture: "千葉県", city: "佐倉市"),
            try spot("oiran", "花魁淵の吊橋", prefecture: "長野県", city: "木曽郡大桑村"),
            try spot("hyde-london", "ハイド・パーク", en: "Hyde Park", prefecture: "イングランド", city: "ロンドン", country: "イギリス"),
            try spot("hyde-sydney", "シドニーのハイド・パーク", en: "Hyde Park", prefecture: "ニューサウスウェールズ州", city: "シドニー", country: "オーストラリア"),
            try spot("portland-or", "ポートランド", prefecture: "オレゴン州", city: "ポートランド", country: "アメリカ"),
            try spot("portland-me", "ポートランド", prefecture: "メイン州", city: "ポートランド", country: "アメリカ"),
            try spot("eiffel", "エッフェル塔", en: "Eiffel Tower", prefecture: "イル＝ド＝フランス", city: "パリ", country: "フランス"),
        ], aliases: [:], offices: Self.offices)
        func match(_ name: String, _ en: String, _ area: String, _ country: String) -> [String] {
            names.match([.init(name: name, nameEn: en, area: area, country: country)]).map(\.slug)
        }
        XCTAssertEqual(match("独立広場", "Independence Square", "キーウ", "ウクライナ"), [], "ウクライナの写真にマレーシアの札")
        XCTAssertEqual(match("独立広場", "Independence Square", "クアラルンプール", "マレーシア"), ["merdeka"])
        XCTAssertEqual(match("中央市場", "Central Market", "アデレード", "オーストラリア"), [])
        XCTAssertEqual(match("セントラル・マーケット", "Central Market", "", "マレーシア"), [], "どの町にもある名前を、地域を確かめずに出した")
        XCTAssertEqual(match("清水寺", "Kiyomizu-dera", "安来市", "日本"), [], "島根の写真に京都の札")
        XCTAssertEqual(match("清水寺", "Kiyomizu-dera", "島根県", "日本"), [])
        XCTAssertEqual(match("清水寺", "Kiyomizu-dera", "", "日本"), [])
        XCTAssertEqual(match("清水寺", "Kiyomizu-dera", "京都市左京区", "日本"), ["kiyomizu"], "政令市の区は、市で見る")
        XCTAssertEqual(match("長谷寺", "Hase-dera", "鎌倉市", "日本"), [], "鎌倉の写真に奈良の札")
        XCTAssertEqual(match("長谷寺", "Hase-dera", "鎌倉", ""), [])
        XCTAssertEqual(match("長谷寺", "Hase-dera", "奈良県 桜井市", "日本"), ["hase"])
        XCTAssertEqual(match("深大寺", "Jindaiji Temple", "調布市", "日本"), ["jindai-tokyo"], "英語名の当たりを足した")
        XCTAssertEqual(match("深大寺", "Jindaiji Temple", "調布", "日本"), ["jindai-tokyo"])
        XCTAssertEqual(match("", "Jindaiji Temple", "佐倉市", "日本"), ["jindai-chiba"])
        XCTAssertEqual(match("", "Jindaiji Temple", "", "日本"), [])
        XCTAssertEqual(match("花魁淵の吊橋", "", "大桑村", "日本"), ["oiran"])
        XCTAssertEqual(match("花魁淵の吊橋", "", "", ""), ["oiran"], "ほかに無い名前は、地域が無くても出す")
        XCTAssertEqual(match("花魁淵の吊橋", "", "", "フランス"), [])
        XCTAssertEqual(match("ハイド・パーク", "Hyde Park", "シドニー", "オーストラリア"), ["hyde-sydney"], "シドニーの写真にロンドンの札")
        XCTAssertEqual(match("ポートランド", "", "オレゴン州", "アメリカ合衆国"), ["portland-or"])
        XCTAssertEqual(match("ポートランド", "", "", "アメリカ"), [], "決まらない同名を2枚並べた")
        XCTAssertEqual(match("ポートランド", "", "ポートランド", "アメリカ"), [])
        XCTAssertEqual(match("エッフェル塔", "Eiffel Tower", "パリ", "フランス"), ["eiffel"])
        XCTAssertEqual(match("エッフェル塔", "Eiffel Tower", "", "フランス"), ["eiffel"])
        XCTAssertEqual(match("エッフェル塔", "Eiffel Tower", "ラスベガス", "アメリカ"), [])
    }

    /// 食い違いと言えるのは、同じ段で違う時だけ。台帳に地域の無い行、市だけの行、都市国家も、正しい答えなら出す
    func testMissingOrOtherLevelRegionsAreNotConflicts() throws {
        let names = PhotoPlaceNames(index: [
            try spot("merlion", "マーライオン公園", city: "ダウンタウン・コア", country: "シンガポール"),
            try spot("changi", "チャンギ博物館", prefecture: "シンガポール", city: "シンガポール", country: "シンガポール"),
            try spot("pietro", "サン・ピエトロ大聖堂", country: "バチカン市国"),
            try spot("vatican", "バチカン美術館", prefecture: "バチカン市国", country: "バチカン市国"),
            try spot("matterhorn", "マッターホルン", country: "スイス"),
            try spot("zermatt", "ツェルマット", prefecture: "ヴァレー州", city: "ツェルマット", country: "スイス"),
            try spot("guell", "グエル公園", city: "バルセロナ", country: "スペイン"),
            try spot("sagrada", "サグラダ・ファミリア", prefecture: "カタルーニャ州", city: "バルセロナ", country: "スペイン"),
            try spot("alcazar", "セビリアのアルカサル", prefecture: "セビリア県", city: "セビリア", country: "スペイン"),
            try spot("giralda", "ヒラルダの塔", prefecture: "アンダルシア州", city: "セビリア", country: "スペイン"),
            try spot("malaga", "ヒブラルファロ城", prefecture: "マラガ県", city: "マラガ", country: "スペイン"),
            try spot("bigben", "ビッグ・ベン", city: "ロンドン", country: "イギリス"),
            try spot("greenwich", "グリニッジ天文台", prefecture: "イングランド", city: "ロンドン", country: "イギリス"),
            try spot("edinburgh", "カールトン・ヒル", prefecture: "スコットランド", city: "エディンバラ", country: "イギリス"),
            try spot("stpaul", "セント・ポール大聖堂", city: "シティ・オブ・ロンドン", country: "イギリス"),
            try spot("york", "フリック・コレクション", prefecture: "ニューヨーク州", city: "ニューヨーク", country: "アメリカ"),
            try spot("york-pa", "ヨーク農業博物館", prefecture: "ペンシルベニア州", city: "ヨーク", country: "アメリカ"),
            try spot("lal-agra", "アーグラ城塞", prefecture: "ウッタル・プラデーシュ州", country: "インド", aliases: ["ラール・キラー"]),
            try spot("lal-delhi", "赤い城", prefecture: "デリー", country: "インド", aliases: ["ラール・キラー"]),
            try spot("echternach", "エヒタナハ修道院", city: "エヒタナハ", country: "ルクセンブルク"),
            try spot("adolphe", "アドルフ橋", city: "ルクセンブルク", country: "ルクセンブルク"),
            try spot("mysore", "マイソール宮殿", prefecture: "カルナータカ州", country: "インド"),
        ], aliases: [:], offices: Self.offices)
        func match(_ name: String, _ area: String, _ country: String) -> [String] {
            names.match([.init(name: name, area: area, country: country)]).map(\.slug)
        }
        XCTAssertEqual(match("マーライオン公園", "シンガポール", "シンガポール"), ["merlion"], "国と同じ名前の地域を、別の地域と数えた")
        XCTAssertEqual(match("マーライオン公園", "シンガポール", ""), ["merlion"])
        XCTAssertEqual(match("エヒタナハ修道院", "ルクセンブルク", "ルクセンブルク"), ["echternach"], "国と同じ名前の市と読んで落とした")
        XCTAssertEqual(match("サン・ピエトロ大聖堂", "バチカン市国", "バチカン市国"), ["pietro"], "都市国家は、国が合えば地域も合う")
        XCTAssertEqual(match("サン・ピエトロ大聖堂", "ローマ", "イタリア"), [])
        XCTAssertEqual(match("マッターホルン", "ツェルマット", "スイス"), ["matterhorn"], "地域の書いていない行を落とした")
        XCTAssertEqual(match("グエル公園", "カタルーニャ州", "スペイン"), ["guell"], "市だけの行を、州の答えで落とした")
        XCTAssertEqual(match("グエル公園", "アンダルシア州", "スペイン"), [], "同じ市の行から分かる州と違う")
        XCTAssertEqual(match("ビッグ・ベン", "イングランド", "イギリス"), ["bigben"])
        XCTAssertEqual(match("ビッグ・ベン", "スコットランド", "イギリス"), [])
        XCTAssertEqual(match("ビッグ・ベン", "エディンバラ", "イギリス"), [])
        XCTAssertEqual(match("セビリアのアルカサル", "アンダルシア州", "スペイン"), ["alcazar"])
        XCTAssertEqual(match("セビリアのアルカサル", "マラガ県", "スペイン"), [], "県どうしが違う")
        XCTAssertEqual(match("セント・ポール大聖堂", "ロンドン", "イギリス"), ["stpaul"])
        XCTAssertEqual(match("ヨーク農業博物館", "ニューヨーク", "アメリカ"), [], "「ニューヨーク」を「ヨーク」と読んだ")
        XCTAssertEqual(match("ラール・キラー", "カルナータカ州", "インド"), [], "同じ国に2か所ある名前を、残った方だけ出した")
        XCTAssertEqual(match("ラール・キラー", "デリー", "インド"), ["lal-delhi"])
    }

    /// 決まった書き方のゆれだけを、台帳の1件に決まるときにそろえる（実際の答えで見つかった形）
    func testSpellingVariantsMeetTheLedgerName() throws {
        let names = PhotoPlaceNames(index: [
            try spot("shiraito", "白糸ノ滝（富士宮）", prefecture: "静岡県", city: "富士宮市"),
            try spot("shiraito-itoshima", "白糸の滝", prefecture: "福岡県", city: "糸島市"),
            try spot("victoria", "ヴィクトリアの滝", prefecture: "北マタベレランド州", country: "ジンバブエ"),
            try spot("mbs", "マリーナベイ・サンズ", city: "ダウンタウン・コア", country: "シンガポール"),
            try spot("gorge", "ロイヤルゴージ", prefecture: "コロラド州", country: "アメリカ"),
            try spot("qingshui", "清水断崖", prefecture: "花蓮県", city: "秀林郷", country: "台湾"),
            try spot("zakimi", "座喜味城跡", prefecture: "沖縄県", city: "読谷村"),
            try spot("tsumago", "妻籠宿", prefecture: "長野県", city: "木曽郡南木曽町"),
        ], aliases: [:], offices: Self.offices)
        func match(_ name: String, _ area: String, _ country: String) -> [String] {
            names.match([.init(name: name, area: area, country: country)]).map(\.slug)
        }
        XCTAssertEqual(match("白糸の滝", "富士宮市", "日本"), ["shiraito"], "糸島の白糸の滝と食い違うので、ゆれを見る")
        XCTAssertEqual(match("白糸の滝", "糸島市", "日本"), ["shiraito-itoshima"])
        XCTAssertEqual(match("白糸の滝", "", "日本"), [])
        XCTAssertEqual(match("白糸ノ滝", "富士宮市", "日本"), ["shiraito"])
        XCTAssertEqual(match("ビクトリアの滝", "ビクトリアフォールズ", "ジンバブエ"), ["victoria"])
        XCTAssertEqual(match("ビクトリアの滝", "", "ザンビア"), [], "国が違う")
        XCTAssertEqual(match("マリナベイサンズ", "シンガポール市", "シンガポール"), ["mbs"])
        XCTAssertEqual(match("ロイヤル・ゴージ", "コロラド州", "アメリカ合衆国"), ["gorge"])
        XCTAssertEqual(match("清水断崖", "花蓮県", "台湾"), ["qingshui"])
        XCTAssertEqual(match("座喜味城跡", "沖縄県中頭郡読谷村", "日本"), ["zakimi"])
        XCTAssertEqual(match("妻籠宿", "木曽郡南木曽町", "日本"), ["tsumago"])
        XCTAssertEqual(match("妻籠", "木曽郡南木曽町", "日本"), [])
    }

    /// 名前は合うのに出さなかった所。どこにでもある名前で地域が食い違う所と、国が違う所は入れない
    func testSameNamesAreKeptAside() throws {
        let names = PhotoPlaceNames(index: [
            try spot("sugar", "台湾糖業博物館", prefecture: "高雄市", country: "台湾"),
            try spot("hase-nara", "長谷寺", prefecture: "奈良県", city: "桜井市"),
            try spot("hase-kana", "長谷寺", prefecture: "神奈川県", city: "鎌倉市"),
            try spot("bou", "棒ノ折山", prefecture: "埼玉県", city: "飯能市", aliases: ["棒ノ嶺"]),
        ], aliases: [:], offices: Self.offices)
        func ask(_ name: String, _ area: String, _ country: String) -> [[String]] {
            let answer = [PhotoPlaceReply.Candidate(name: name, area: area, country: country)]
            return [names.match(answer), names.sameNames(answer)].map { $0.map(\.slug) }
        }
        XCTAssertEqual(ask("棒の嶺", "秩父市", "日本"), [[], ["bou"]])
        XCTAssertEqual(ask("長谷寺", "", "日本"), [[], ["hase-nara", "hase-kana"]])
        XCTAssertEqual(ask("長谷寺", "長野市", "日本"), [[], []], "長野の長谷寺を、奈良や鎌倉の写真の近くで出してしまう")
        XCTAssertEqual(ask("台湾糖業博物館", "台南市", "日本"), [[], []])
        XCTAssertEqual(ask("長谷寺", "鎌倉市", "日本"), [["hase-kana"], []], "決まった答えの、同じ名前の別の所まで残した")
    }

    /// 国の無い答えでは、日本の外の英語名を見ない
    func testEnglishNameNeedsACountry() throws {
        let names = PhotoPlaceNames(index: [try spot("cordoba", "コルドバ（スペイン）", en: "Córdoba", prefecture: "コルドバ県", country: "スペイン")],
                                    aliases: [:], offices: Self.offices)
        XCTAssertEqual(names.match([.init(name: "コルドバ市", nameEn: "Córdoba")]).map(\.slug), [], "アルゼンチンのコルドバかもしれない")
        XCTAssertEqual(names.match([.init(name: "コルドバ市", nameEn: "Córdoba", country: "スペイン")]).map(\.slug), ["cordoba"])
    }

    func testReadsJapaneseAreas() throws {
        let areas = JapanAreas(offices: Self.offices, spots: [])
        XCTAssertEqual(areas.read("神奈川県鎌倉市").cities, ["神奈川県/鎌倉市"])
        XCTAssertEqual(areas.read("東村山市").prefectures, ["東京都"], "山形の村山市と読んだ")
        XCTAssertEqual(areas.read("京都").prefectures, ["京都府"])
        XCTAssertEqual(areas.read("東京都 台東区").cities, ["東京都/台東区"])
        XCTAssertEqual(areas.read("名古屋市中区").cities, ["愛知県/名古屋市"])
        XCTAssertEqual(areas.read("郡山市").cities, ["福島県/郡山市"])
        XCTAssertEqual(areas.read("府中市").prefectures, ["東京都", "広島県"])
        XCTAssertTrue(areas.read("嵐山のあたり").isEmpty)
        XCTAssertTrue(areas.read("").isEmpty)
    }
}
