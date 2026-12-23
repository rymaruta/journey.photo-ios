import XCTest
@testable import JourneyPhoto

/// 「AI に聞く」の、取り分けの問い3回目で落ちた形（2026-12-23）: 海外の都市名、地名で始まる別名の引き継ぎ、公開の範囲の質問、
/// 旅行プランの使い方の質問、全部出し終えたあとの「ほかにもある？」、「ナシで」。
/// どの試験も、直した聞き方と、**似ているが読みを変えてはいけない聞き方**の両方を見る
final class AskCityTests: XCTestCase {

    private typealias Past = AskConditions.Past

    static func rows() throws -> [OfficialSpot] {
        func row(_ id: String, _ name: String, _ country: String, _ prefecture: String?, _ city: String?, _ category: String, _ text: String = "名所です。") -> String {
            let region = ["\"country\":\"\(country)\"", prefecture.map { "\"prefecture\":\"\($0)\"" }, city.map { "\"city\":\"\($0)\"" }].compactMap { $0 }.joined(separator: ",")
            return """
            {"spotId":"\(id)","slug":"\(id)","name":"\(name)","region":{\(region)},"coords":{"lat":10.0,"lng":20.0},"category":"\(category)","stage":"published","summary":"\(text)"}
            """
        }
        func home(_ id: String, _ name: String, _ aliases: [String], _ prefecture: String, _ city: String, _ category: String, _ text: String, _ lat: Double, _ lng: Double) -> String {
            """
            {"spotId":"\(id)","slug":"\(id)","name":"\(name)","aliases":[\(aliases.map { "\"\($0)\"" }.joined(separator: ","))],"region":{"prefecture":"\(prefecture)","city":"\(city)"},"coords":{"lat":\(lat),"lng":\(lng)},"category":"\(category)","stage":"published","summary":"\(text)"}
            """
        }
        let extra = [
            row("keifuku", "景福宮", "韓国", "ソウル特別市", "鍾路区", "宮殿"),
            row("shotoku", "昌徳宮", "韓国", "ソウル特別市", nil, "宮殿"),
            row("keito", "京東市場", "韓国", "ソウル特別市", "東大門区", "市場"),
            row("namsan", "Nソウルタワー", "韓国", "ソウル特別市", "龍山区", "展望台"),
            row("seoulforest", "ソウルの森", "韓国", "ソウル特別市", "城東区", "公園"),
            row("seoulplaza", "ソウル広場", "韓国", "ソウル特別市", "中区", "広場"),
            row("seoulpark", "ソウル大公園", "韓国", "京畿道", "果川市", "公園"),
            row("jagalchi", "チャガルチ市場", "韓国", "釜山広域市", "中区", "市場"),
            row("bulguksa", "仏国寺", "韓国", "慶尚北道", "慶州市", "寺院"),
            row("louvre", "ルーヴル美術館", "フランス", nil, "パリ", "美術館"),
            row("orsay", "オルセー美術館", "フランス", "パリ", nil, "美術館"),
            row("picasso", "ピカソ美術館", "フランス", "パリ", "3区", "美術館"),
            row("parisart", "パリ市立近代美術館", "フランス", "パリ", "パリ", "美術館"),
            row("tower", "ロンドン塔", "イギリス", nil, "ロンドン", "城"),
            row("kenwood", "ケンウッド・ハウス", "イギリス", "イングランド", "ロンドン", "美術館"),
            row("bath", "ローマン・バス", "イギリス", "イングランド", "バース", "遺跡"),
            row("borghese", "ボルゲーゼ美術館", "イタリア", "ローマ県", "ローマ", "美術館"),
            row("marco", "サン・マルコ寺院", "イタリア", "ヴェネト州", "ヴェネツィア", "教会"),
            row("phrakaeo", "ワット・プラケーオ", "タイ", "バンコク", "プラナコーン区", "寺院"),
            row("arun", "ワット・アルン", "タイ", "バンコク", nil, "寺院"),
            row("chiangmai", "ワット・プラシン", "タイ", "チエンマイ県", "チエンマイ", "寺院"),
            row("schonbrunn", "シェーンブルン宮殿", "オーストリア", "ウィーン", nil, "宮殿"),
            row("belvedere", "ベルヴェデーレ宮殿", "オーストリア", nil, "ウィーン", "宮殿"),
            row("charles", "カレル橋", "チェコ", "プラハ", nil, "橋"),
            row("national", "国立博物館（プラハ）", "チェコ", "プラハ", "プラハ", "博物館"),
            row("liberty", "自由の女神像", "アメリカ", "ニューヨーク州", "ニューヨーク市", "建築"),
            row("met", "メトロポリタン美術館", "アメリカ", "ニューヨーク州", "ニューヨーク", "美術館"),
            row("niagara", "ナイアガラ滝州立公園", "アメリカ", "ニューヨーク州", nil, "滝"),
            row("lincoln", "リンカーン記念堂", "アメリカ", "ワシントンD.C.", nil, "建築"),
            row("seattle", "スペースニードル", "アメリカ", "ワシントン州", "シアトル", "展望台"),
            row("gyeongtaek", "饒河街観光夜市", "台湾", "台北市", "松山区", "市場"),
            row("yehliu", "野柳風景特定区", "台湾", "新北市", "万里区", "岬"),
            row("baisha", "白沙岬灯台", "台湾", "桃園市", "観音区", "灯台"),
            row("tamsui", "紅毛城", "台湾", "新北市", "淡水区", "史跡"),
            row("huacachina", "ワカチナ", "ペルー", "イカ県", nil, "砂漠"),
            row("cairo", "カイロ・タワー", "エジプト", "カイロ県", "カイロ", "展望台"),
            home("dogo", "道後温泉本館", [], "愛媛県", "松山市", "温泉", "古い湯屋です。", 33.85, 132.78),
            home("matsuyama", "松山城", [], "愛媛県", "松山市", "城", "山の上の城です。", 33.84, 132.76),
            home("inasa", "稲佐山", ["長崎の夜景"], "長崎県", "長崎市", "展望台", "山頂から夜景を見渡せます。", 32.75, 129.85),
            home("yumihari", "弓張岳", [], "長崎県", "佐世保市", "展望台", "市街の夜景が見えます。", 33.18, 129.70),
            home("ikeshima", "池島", [], "長崎県", "長崎市", "島", "炭鉱のあった島です。", 32.88, 129.60),
            home("hakodateyama", "函館山", ["函館の夜景"], "北海道", "函館市", "展望台", "夜景を見渡せます。", 41.76, 140.70),
            home("bugyo", "函館 八幡坂", [], "北海道", "函館市", "街並み", "坂の上から港の夜景が見えます。", 41.77, 140.71),
            home("magome", "馬籠宿", [], "岐阜県", "中津川市", "町並み", "石畳の宿場町です。", 35.53, 137.57),
        ]
        let data = Data("[\(extra.joined(separator: ","))]".utf8)
        // 見本の函館山は、別名のある行と重なるので外す
        return try AskSearchTests.fullRows().filter { !$0.name.hasPrefix("函館山") } + JSONDecoder.api.decode([OfficialSpot].self, from: data)
    }

    private func conditions(_ q: String, past: [AskConditions.Past] = []) throws -> AskConditions {
        let rows = try Self.rows()
        return AskConditions.resolve(q, past: past, index: AskSpotIndexCache.index(for: rows), spots: rows)
    }

    private func brief(_ q: String, past: [AskConditions.Past] = [], here: Photo.Coords? = nil) throws -> AskBrief {
        AskBrief.now(q, past: past, spots: try Self.rows(), here: here)
    }

    private func names(_ b: AskBrief) -> [String] { b.wantsSpots ? b.picks.map(\.spot.name) : [] }

    /// 続きの質問を、前の答えの札を渡しながら順に聞く
    private func talk(_ turns: [String]) throws -> AskBrief {
        var past: [Past] = [], last = AskBrief.empty
        for q in turns {
            last = try brief(q, past: past)
            past.append(Past(question: q, spotIds: last.wantsSpots ? last.picks.map(\.spot.spotId) : []))
        }
        return last
    }

    // MARK: - 1. 海外の都市

    /// 県の欄、市の欄のどちらに都市があっても、その都市の中で合う所を選ぶ
    func testCityAbroadIsAPlace() throws {
        for (q, want) in [("ソウルで宮殿見たい", ["景福宮", "昌徳宮"]), ("ソウルで市場", ["京東市場"]), ("韓国のソウルの市場", ["京東市場"]), ("プサンで市場", ["チャガルチ市場"]),
                          ("パリの美術館", ["ルーヴル美術館", "オルセー美術館", "ピカソ美術館", "パリ市立近代美術館"]), ("バンコクで寺", ["ワット・プラケーオ", "ワット・アルン"]),
                          ("チェンマイのお寺", ["ワット・プラシン"]), ("ウィーンの宮殿", ["シェーンブルン宮殿", "ベルヴェデーレ宮殿"]), ("プラハ 観光", ["カレル橋", "国立博物館（プラハ）"]),
                          ("ベネチアの観光スポット", ["サン・マルコ寺院"]), ("ベニスで教会", ["サン・マルコ寺院"])] {
            XCTAssertEqual(Set(names(try brief(q))), Set(want), q)
        }
        let seoul = names(try brief("ソウル 観光"))
        XCTAssertTrue(seoul.contains("景福宮"), "\(seoul)")
        XCTAssertFalse(seoul.contains("ソウル大公園"), "名前に「ソウル」が付くだけの、果川市の所を出した")
        let york = names(try brief("ニューヨークの観光スポット"))
        XCTAssertTrue(Set(york).isSuperset(of: ["自由の女神像", "メトロポリタン美術館"]), "\(york)")
        XCTAssertFalse(york.contains("ナイアガラ滝州立公園"), "州の所を都市の所に混ぜた")
        XCTAssertTrue(names(try brief("ニューヨーク州の滝")).contains("ナイアガラ滝州立公園"))
        XCTAssertEqual(names(try brief("ワシントンの観光スポット")), ["リンカーン記念堂"])
        XCTAssertEqual(names(try brief("ワシントン州の観光スポット")), ["スペースニードル"])
        XCTAssertEqual(Set(names(try brief("パリ・ロンドン・ローマの美術館"))),
                       ["ルーヴル美術館", "オルセー美術館", "ピカソ美術館", "パリ市立近代美術館", "ケンウッド・ハウス", "ボルゲーゼ美術館"])
        XCTAssertEqual(try conditions("東京 ソウル 夜景").place?.label, "東京都、ソウル")
        XCTAssertEqual(try conditions("奈良の東大門").place?.label, "奈良県")
        XCTAssertEqual(try conditions("ロンドン橋").place?.label, "ロンドン")
        XCTAssertEqual(try conditions("ソウル以外の韓国でおすすめ").notPlaces.map(\.label), ["ソウル"])
    }

    /// 所の名前そのものは、今までどおりその所
    func testNamesThatContainACity() throws {
        for (q, want) in [("ソウルタワーに行きたい", "Nソウルタワー"), ("ソウルの森ってどんなところ？", "ソウルの森"), ("ロンドン塔に行きたい", "ロンドン塔"),
                          ("パリ市立近代美術館に行きたい", "パリ市立近代美術館"), ("スパリゾートハワイアンズに行きたい", "スパリゾートハワイアンズ")] {
            let b = try brief(q)
            XCTAssertEqual(names(b), [want], q)
            XCTAssertEqual(b.conditions.named, .itself, q)
        }
        // 台帳に無い名前は、ロンドンの別の所を出さずに、無いと言う
        let eye = try brief("ロンドン・アイはどこ？")
        XCTAssertNil(eye.conditions.place)
        XCTAssertEqual(names(eye), [])
        XCTAssertEqual(eye.missing, ["ロンドン・アイ"])
    }

    /// 都市の名前と同じ字の、ふつうの言葉と日本の地名
    func testCityNamesInsideOrdinaryWords() throws {
        for q in ["観音さまが見たい", "イカが食べたい", "ローマ字で書いて", "カイロは持って行くべき？", "パリみたいな町並み", "スイスみたいな景色", "淡水魚が見られる所", "パースの効いた写真が撮れる所", "ナポリタンが食べたい", "離島に行きたい", "万里の長城みたいな所"] {
            XCTAssertNil(try conditions(q).place, q)
        }
        let matsuyama = try brief("松山のおすすめ")
        XCTAssertEqual(matsuyama.conditions.place?.label, "松山市")
        XCTAssertEqual(Set(names(matsuyama)), ["道後温泉本館", "松山城"])
        for (q, label) in [("カイロに行きたい", "カイロ"), ("淡水の観光スポット", "淡水区"), ("ローマで遺跡", "ローマ")] { XCTAssertEqual(try conditions(q).place?.label, label, q) }
    }

    // MARK: - 2. 地名で始まる別名

    func testAliasWithAPlaceCarriesThePlace() throws {
        // その質問の札は、今までどおり別名の所
        XCTAssertEqual(names(try brief("長崎の夜景どこがいい？")), ["稲佐山"])
        XCTAssertEqual(names(try talk(["長崎の夜景どこがいい？", "ほかには？"])), ["弓張岳"])
        let day = try talk(["長崎の夜景どこがいい？", "やっぱ夜じゃなくて昼間にする"])
        XCTAssertEqual(day.conditions.place?.label, "長崎県")
        XCTAssertEqual(day.conditions.subjects.map(\.id), [], "断られた夜の夜景を引き継いだ")
        XCTAssertEqual(names(try talk(["長崎の夜景どこがいい？", "やっぱ夜じゃなくて昼間にする", "島とかわたってみたい"])), ["池島"])
        for q in ["函館の夜景、函館山は混むから違う所", "函館の夜景、函館山以外で"] {
            let b = try brief(q)
            XCTAssertEqual(b.conditions.place?.label, "函館市", q)
            XCTAssertEqual(b.conditions.subjects.map(\.id), ["nightview"], q)
            XCTAssertTrue(names(b).contains("函館 八幡坂"), "\(q): \(names(b))")
            XCTAssertFalse(names(b).contains("函館山"), q)
        }
        let other = names(try brief("函館の夜景以外でおすすめは？"))
        XCTAssertTrue(other.contains("五稜郭"), "\(other)")
        XCTAssertFalse(other.contains("函館山"))
        // 「近くでは？」は、別名の所の近く
        XCTAssertEqual(try conditions("近くでは？", past: [Past(question: "函館の夜景", spotIds: ["hakodateyama"])]).named, .around)
        // 地名を含むだけの所の名前は、続きに地名を引き継がない
        for q in ["姫路城に行きたい", "ソウルの森に行きたい"] {
            XCTAssertNil(try conditions(q).aliasPlace, q)
            XCTAssertNil(try conditions("ほかにお城ある？", past: [Past(question: q, spotIds: [])]).place, q)
        }
    }

    // MARK: - 3. 公開の範囲

    func testPrivacyQuestionsAreHowTo() async throws {
        _ = AskSpotIndexCache.index(for: try Self.rows())
        for q in ["家の近くで撮った写真のせたら住所ばれない？", "写真の場所を隠したい", "撮影地を隠して投稿できる？", "写真に位置情報って残る？", "投稿した写真って誰でも見れるの？", "写真を知らない人に見られたくない",
                  "友達だけに見せたい", "自宅の場所を特定されたくない", "家がバレるのこわい", "子どもの顔をぼかしたい", "鍵アカにしたい", "位置情報をオフにしたい"] {
            XCTAssertTrue(AskQuery.asksHowToUse(q), q)
            XCTAssertEqual(names(try brief(q)), [], q)
            XCTAssertEqual(AskHelpPages.matching(q).first?.slug, "photo-place", q)
            let needs = await AskBrief.needsLocation(q, past: [])
            XCTAssertFalse(needs, "現在地を取りに行く: \(q)")
            XCTAssertFalse(AskGuard.declinesBeforeAsking(q), "ふつうの質問を断った: \(q)")
        }
        for q in ["あまり知られていない場所", "人に知られてない滝", "隠れた絶景スポット", "忍者が隠れた場所", "財宝を隠した場所", "誰でも見られる夜景", "雲に隠れた富士山が見える所", "人に見られない静かな海",
                  "家族だけで楽しめる所", "家の近くで夕日が見える所", "うちの近くの公園", "顔が映るくらいきれいな湖", "家族でバレエが見られる所", "友達に見せたい絶景", "写真で場所が特定できる絶景", "家の近くで木漏れ日がきれいな森"] {
            XCTAssertFalse(AskQuery.asksHowToUse(q), q)
        }
        let needs = await AskBrief.needsLocation("家の近くで夕日が見える所", past: [])
        XCTAssertTrue(needs)
    }

    // MARK: - 4. 旅行プランの使い方

    func testTripPlanQuestionsAreHowTo() throws {
        for q in ["旅行の計画って友だちと一緒に編集できますか？", "旅行プランを友達と共有するには？", "旅程を共有できる？", "作った旅行プランを消したい", "旅行の予定をみんなで編集したい", "旅行プランは一緒に作れる？", "旅行プランに清水寺を追加したい"] {
            XCTAssertTrue(AskQuery.asksHowToUse(q), q)
            XCTAssertEqual(names(try brief(q)), [], q)
            XCTAssertEqual(AskHelpPages.matching(q).first?.slug, "trip-plans", q)
            XCTAssertEqual(AskEntry.route(q), .ask, "旅行プランを作り始める: \(q)")
        }
        XCTAssertFalse(names(try brief("旅行の計画を立てたい、京都でおすすめは？")).isEmpty)
        for q in ["旅行の計画を立てたい、京都でおすすめは？", "友だちと一緒に行く旅行のプランを作って", "京都旅行の計画を立てたい", "東京の観光を一緒に楽しめる所", "金沢に1泊2日の旅行プランを作って"] { XCTAssertFalse(AskQuery.asksHowToUse(q), q) }
        for q in ["友だちと一緒に行く旅行のプランを作って", "京都旅行の計画を立てたい"] { XCTAssertEqual(AskEntry.route(q), .tripPlan, q) }
    }

    // MARK: - 5. 全部出し終えた

    @MainActor func testSaysWhenEverythingHasBeenShown() async throws {
        let done = try talk(["岐阜で滝", "滝はもういいや、古い町並みにして", "ほかにもある？"])
        XCTAssertEqual(names(done), [])
        XCTAssertTrue(done.allShown)
        XCTAssertEqual(done.emptyReason, "岐阜県の町並みは、これで全部です。")
        XCTAssertEqual(done.about?.contains("情報に無い"), false, done.about ?? "")
        XCTAssertTrue(try talk(["岐阜の町並み", "ほかの町並みは？"]).allShown, "全部出したのに、合う所が無いとして岐阜の外から選んだ")
        // 言葉で探した回も、出し切ったあとに関係のない所を足さない
        let word = try talk(["長崎で炭鉱", "ほかには？"])
        XCTAssertTrue(word.allShown)
        XCTAssertEqual(names(word), [])
        // AI を使わない答えも「合う観光スポットがありません」の形にしない
        let engine = AskEngine(history: AskHistoryStore(defaults: UserDefaults(suiteName: "AskCityTests.\(UUID().uuidString)")!))
        let rows = try Self.rows()
        var library = AskLibrary(spots: rows, photos: [])
        library.brief = done
        let a = await engine.tableAnswer("ほかにもある？", library: library, backend: AskQualityTests.backend(rows: rows), note: nil, state: .answered)
        XCTAssertNotEqual(a.state, .empty)
        XCTAssertEqual(a.text, "岐阜県の町並みは、これで全部です。")
        XCTAssertEqual(try talk(["北海道の夜景、函館山じゃなくて別の所", "ほかには？", "ほかには？"]).emptyReason, "函館山のほかの北海道の夜景は、これで全部です。")
        // もともと無いときと、まだあるときは、今までどおり
        let none = try brief("岐阜で灯台")
        XCTAssertFalse(none.allShown)
        XCTAssertEqual(none.emptyReason, "岐阜県で灯台に合う所はありませんでした。")
        XCTAssertFalse(try talk(["岐阜で灯台", "ほかには？"]).allShown)
        XCTAssertFalse(try talk(["長崎の夜景どこがいい？", "ほかには？"]).allShown)
    }

    // MARK: - 6. 「ナシで」

    func testTurningDownAnActivity() throws {
        for q in ["山登りはしんどいからナシで", "山登りはなしで", "山登りナシで", "山登りなしで", "登山はナシ", "山登り以外で", "山歩きはきついからパス", "山のぼりは苦手だから"] {
            for c in [try conditions("長野の紅葉、" + q), try conditions(q, past: [Past(question: "長野の紅葉", spotIds: [])])] {
                XCTAssertEqual(c.notTopics.map(\.id), ["mountain"], q)
                XCTAssertEqual(c.subjects.map(\.id), ["koyo"], q)
                XCTAssertEqual(c.place?.label, "長野県", q)
                XCTAssertFalse(c.keywords.contains("ナシ"), q)
            }
        }
        XCTAssertEqual(try conditions("京都で寺めぐり以外").notTopics.map(\.id), ["temple"])
        XCTAssertEqual(try conditions("京都の紅葉、清水寺は混むからなしで").notNames, ["清水寺"])
        XCTAssertEqual(try conditions("京都は遠いからナシで、紅葉が見たい").notPlaces.map(\.label), ["京都府"])
        // 同じ仲間を並べたときは、両方
        XCTAssertEqual(Set(try conditions("京都でお寺、神社以外").notTopics.map(\.id)), ["temple", "shrine"])
        let indoor = try brief("海は寒いからなし、屋内がいい")
        XCTAssertFalse(names(indoor).isEmpty)
        XCTAssertFalse(indoor.conditions.subjects.contains { $0.id == "sea" })
        for q in ["山登りできる所", "山登りしやすい山は？"] {
            XCTAssertEqual(try conditions(q).subjects.map(\.id), ["mountain"], q)
            XCTAssertEqual(try conditions(q).notTopics, [], q)
        }
        for q in ["鳥取のナシが食べたい", "京都は寒いからやめた方がいい？", "京都で入場料なしの寺"] { XCTAssertEqual(try conditions(q).notPlaces, [], q) }
        XCTAssertEqual(try conditions("階段なしで行ける展望台").subjects.map(\.id), ["viewpoint"])
    }
}
