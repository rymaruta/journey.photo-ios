import Foundation

/// 探すの「場所から探す」の札と「47都道府県」の札、「季節で探す」の札に置く写真（札 #797・2026-12-02）。
///
/// **アプリに持つ作例**（Wikimedia Commons・案の頁と同じ写真。利用者の写真は使わない——他人の写真はその人のもの）。
/// 通信しないので、圏外でも初めての人でも札がすぐ並ぶ。写真の画像は `Assets.xcassets/PlaceCovers` に置く（480×360 の JPEG）。
/// 作者とライセンスは必ず一緒に出す（CC BY・CC BY-SA の条件・`PlaceCoverCreditsSheet`）。
///
/// 2026-12-02（確かめ役の指摘）: 富山県と鳥取県にも写真を足し、県の顔として弱かった6枚（高知、茨城、岩手、愛知、青森、群馬）と、
/// 作者名が途中で切れていた岡山を差し替えた。47県すべてに写真がある
struct PlaceCover: Equatable, Identifiable {
    /// 県の名前（季節の札は見どころの名前 `SpotSight.rawValue`）
    let key: String
    /// 画像の名前（`Assets.xcassets`）
    let asset: String
    /// 写っている観光スポット
    let spot: String
    let author: String
    let license: String
    /// 出典のページ（Commons のファイルのページ）
    let page: String

    var id: String { asset }

    var pageURL: URL? { URL(string: page) }

    /// ライセンスの文面。パブリックドメインは無い
    var licenseURL: URL? { Self.licenseURL(license) }

    /// 元の写真を 4:3 に切り抜いたか（元の縦横の比が 4:3 でない写真。`croppedAssets`）
    var cropped: Bool { Self.croppedAssets.contains(asset) }

    /// 出典の1行（「写真: 作者 / ライセンス」・スポットの写真と同じ形 `SpotImage.credit`）。
    /// 切り抜いた写真は「一部を切り抜き」と書く（CC BY・CC BY-SA は手を加えたことを示す条件がある）
    var credit: String {
        let base = L("写真: \(author) / \(license)", "Photo: \(author) / \(license)")
        return cropped ? base + L(" / 一部を切り抜き", " / cropped") : base
    }

    /// 出典の1行から開ける先（出典のページ → ライセンスの文面）
    var creditLinks: [CreditLink] {
        (pageURL.map { [CreditLink.commonsPage($0)] } ?? []) + (licenseURL.map { [CreditLink.license(license, url: $0)] } ?? [])
    }

    /// 「写真の出典」の1件
    var photoCredit: PhotoCredit { PhotoCredit(id: asset, spot: spot, line: credit, links: creditLinks) }

    /// 「CC BY-SA 4.0」→ creativecommons.org の文面。CC0 は公有の宣言。パブリックドメインなど分からないものは nil
    static func licenseURL(_ license: String) -> URL? {
        let t = license.trimmingCharacters(in: .whitespaces)
        if t == "CC0" { return URL(string: "https://creativecommons.org/publicdomain/zero/1.0/") }
        let parts = t.split(separator: " ")
        guard parts.count == 3, parts[0] == "CC", ["BY", "BY-SA"].contains(parts[1]),
              parts[2].allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }
        return URL(string: "https://creativecommons.org/licenses/\(parts[1].lowercased())/\(parts[2])/")
    }

    /// 県の写真（無い県は nil）
    static func prefecture(_ name: String) -> PlaceCover? {
        prefectures.first { $0.key == name }
    }

    /// 見どころの写真（「季節で探す」の札）
    static func sight(_ sight: SpotSight) -> PlaceCover? {
        sights.first { $0.key == sight.rawValue }
    }

    /// 「季節で探す」の札の写真。季節の札は、その季節の見どころの写真を使い回す（冬は雪景色、春は桜、秋は紅葉）。
    /// 夏は見どころが無いので、夏に撮られた千葉県の札の写真（大山千枚田）を使う（同じ写真を2つ持たない）
    static func filter(_ filter: SpotListFilter) -> PlaceCover? {
        switch filter {
        case .sight(let s): return sight(s)
        case .season(.winter): return sight(.snow)
        case .season(.spring): return sight(.sakura)
        case .season(.autumn): return sight(.koyo)
        case .season(.summer): return prefecture("千葉県")
        }
    }

    /// 県の写真（JIS の順・47県）
    static let prefectures: [PlaceCover] = [
        PlaceCover(key: "北海道", asset: "prefcover-hokkaido", spot: "白金 青い池",
                   author: "Noriyoshi Emura", license: "CC BY-SA 3.0",
                   page: "https://commons.wikimedia.org/wiki/File:Shirogane_Blue_Pond_2015-09-15.jpg"),
        PlaceCover(key: "青森県", asset: "prefcover-aomori", spot: "奥入瀬渓流",
                   author: "Daderot", license: "CC0",
                   page: "https://commons.wikimedia.org/wiki/File:Oirase_Mountain_Stream_-_Towada,_Aomori_-_DSC01162.jpg"),
        PlaceCover(key: "岩手県", asset: "prefcover-iwate", spot: "浄土ヶ浜",
                   author: "くろふね", license: "CC BY 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:%E6%B5%84%E5%9C%9F%E3%83%B6%E6%B5%9C%E3%81%AE%E9%A2%A8%E6%99%AF20220625-P1390500.jpg"),
        PlaceCover(key: "宮城県", asset: "prefcover-miyagi", spot: "鳴子峡",
                   author: "Hiroaki Kaneko", license: "CC BY-SA 3.0",
                   page: "https://commons.wikimedia.org/wiki/File:Autumn_Leaves_at_Naruko_Gorge-Narukokyo007.jpg"),
        PlaceCover(key: "秋田県", asset: "prefcover-akita", spot: "角館 武家屋敷通り",
                   author: "(Tea-making tea) 掬茶", license: "CC BY-SA 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:Bukeyashiki_Street_in_Kakunodate_20161106b.jpg"),
        PlaceCover(key: "山形県", asset: "prefcover-yamagata", spot: "山寺 宝珠山立石寺",
                   author: "663highland", license: "CC BY-SA 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:211029_Risshaku-ji_Yamagata_Yamagata_pref_Japan01s5.jpg"),
        PlaceCover(key: "福島県", asset: "prefcover-fukushima", spot: "大内宿",
                   author: "Raita Futo from Tokyo, Japan", license: "CC BY 2.0",
                   page: "https://commons.wikimedia.org/wiki/File:Ouchijuku_(24003559718).jpg"),
        PlaceCover(key: "茨城県", asset: "prefcover-ibaraki", spot: "国営ひたち海浜公園（ネモフィラ）",
                   author: "Miyuki Meinaka", license: "CC BY-SA 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:Nemophila_and_a_Tree_in_Hitachi_Seaside_Park.jpg"),
        PlaceCover(key: "栃木県", asset: "prefcover-tochigi", spot: "華厳の滝",
                   author: "くろふね", license: "CC BY 3.0",
                   page: "https://commons.wikimedia.org/wiki/File:%E8%8F%AF%E5%8E%B3%E3%81%AE%E6%BB%9D_-_panoramio_(2).jpg"),
        PlaceCover(key: "群馬県", asset: "prefcover-gunma", spot: "草津温泉 湯畑",
                   author: "Aspere", license: "CC0",
                   page: "https://commons.wikimedia.org/wiki/File:251130_Yubatake,_Kusatsu_10.jpg"),
        PlaceCover(key: "埼玉県", asset: "prefcover-saitama", spot: "川越 蔵造りの町並み（時の鐘）",
                   author: "Dandy1022", license: "CC BY-SA 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:Kurazukuri_Street_in_Little_Edo.jpg"),
        PlaceCover(key: "千葉県", asset: "prefcover-chiba", spot: "大山千枚田",
                   author: "Fffkk", license: "CC BY-SA 3.0",
                   page: "https://commons.wikimedia.org/wiki/File:Oyama_Senmaida_in_Summer.JPG"),
        PlaceCover(key: "東京都", asset: "prefcover-tokyo", spot: "千鳥ヶ淵",
                   author: "Aimaimyi", license: "CC BY-SA 3.0",
                   page: "https://commons.wikimedia.org/wiki/File:Chidorigafuchi_-01.jpg"),
        PlaceCover(key: "神奈川県", asset: "prefcover-kanagawa", spot: "江の島",
                   author: "Miyuki Meinaka", license: "CC BY-SA 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:Enoshima_Escar_2.jpg"),
        PlaceCover(key: "新潟県", asset: "prefcover-niigata", spot: "星峠の棚田",
                   author: "Fumihiko Ueno", license: "CC BY 3.0",
                   page: "https://commons.wikimedia.org/wiki/File:Hoshitoge_no_Tanada_2010-08-22_(2).jpg"),
        PlaceCover(key: "富山県", asset: "prefcover-toyama", spot: "雨晴海岸と立山連峰",
                   author: "くろふね", license: "CC BY 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:%E9%9B%A8%E6%99%B4%E6%B5%B7%E5%B2%B8%EF%BC%88%E5%A5%B3%E5%B2%A9%E3%83%BB%E7%AB%8B%E5%B1%B1%E9%80%A3%E5%B3%B0%EF%BC%8920250215-IMG_2923.jpg"),
        PlaceCover(key: "石川県", asset: "prefcover-ishikawa", spot: "兼六園",
                   author: "Raita Futo from Tokyo, Japan", license: "CC BY 2.0",
                   page: "https://commons.wikimedia.org/wiki/File:Kenroku-en_Garden_(50154363381).jpg"),
        PlaceCover(key: "福井県", asset: "prefcover-fukui", spot: "東尋坊",
                   author: "663highland", license: "CC BY-SA 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:081101_Tojinbo_Sakai_Fukui_pref_Japan01bs11.jpg"),
        PlaceCover(key: "山梨県", asset: "prefcover-yamanashi", spot: "新倉山浅間公園（忠霊塔）",
                   author: "Supanut Arunoprayote", license: "CC BY 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:Chureito_Pagoda_and_Mount_Fuji_20241022.jpg"),
        PlaceCover(key: "長野県", asset: "prefcover-nagano", spot: "御射鹿池",
                   author: "TAKAO_Tsushima", license: "CC BY 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:Mishaka_pond.jpg"),
        PlaceCover(key: "岐阜県", asset: "prefcover-gifu", spot: "飛騨高山 古い町並",
                   author: "lienyuan lee", license: "CC BY 3.0",
                   page: "https://commons.wikimedia.org/wiki/File:%E4%B8%8A%E4%B8%89%E4%B9%8B%E7%94%BA_Upper_3-cho,_Takayama_-_panoramio.jpg"),
        PlaceCover(key: "静岡県", asset: "prefcover-shizuoka", spot: "三保松原",
                   author: "Drivephotographer", license: "CC0",
                   page: "https://commons.wikimedia.org/wiki/File:Miho-no_Matsubara.jpg"),
        PlaceCover(key: "愛知県", asset: "prefcover-aichi", spot: "名古屋城",
                   author: "Gryffindor", license: "Public domain",
                   page: "https://commons.wikimedia.org/wiki/File:Nagoya_Castle_Feb_2011_100.jpg"),
        PlaceCover(key: "三重県", asset: "prefcover-mie", spot: "二見興玉神社 夫婦岩",
                   author: "Zeimusu", license: "Public domain",
                   page: "https://commons.wikimedia.org/wiki/File:%E5%A4%AB%E5%A9%A6%E5%B2%A9.jpg"),
        PlaceCover(key: "滋賀県", asset: "prefcover-shiga", spot: "彦根城",
                   author: "Raita Futo from Tokyo, Japan", license: "CC BY 2.0",
                   page: "https://commons.wikimedia.org/wiki/File:Hikone_castle_(50156990521).jpg"),
        PlaceCover(key: "京都府", asset: "prefcover-kyoto", spot: "貴船神社",
                   author: "くろふね", license: "CC BY 3.0",
                   page: "https://commons.wikimedia.org/wiki/File:%E8%B2%B4%E8%88%B9%E7%A5%9E%E7%A4%BE_-_panoramio_-_%E3%81%8F%E3%82%8D%E3%81%B5%E3%81%AD_(2).jpg"),
        PlaceCover(key: "大阪府", asset: "prefcover-osaka", spot: "道頓堀（グリコサイン）",
                   author: "Tokumeigakarinoaoshima", license: "CC0",
                   page: "https://commons.wikimedia.org/wiki/File:Neon_signs_in_Dotonbori_(day).JPG"),
        PlaceCover(key: "兵庫県", asset: "prefcover-hyogo", spot: "姫路城",
                   author: "そらみみ", license: "CC BY-SA 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:View_of_Mizunonimon_Gate_of_Himeji_Castle.jpg"),
        PlaceCover(key: "奈良県", asset: "prefcover-nara", spot: "春日大社",
                   author: "Nekosuki", license: "CC BY-SA 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:Kasuga_Taisha_Kasuga_Grand_Shrine_National_Treasure_World_heritage_%E5%9B%BD%E5%AE%9D%E3%83%BB%E4%B8%96%E7%95%8C%E9%81%BA%E7%94%A3%E6%98%A5%E6%97%A5%E5%A4%A7%E7%A4%BE18.JPG"),
        PlaceCover(key: "和歌山県", asset: "prefcover-wakayama", spot: "那智の滝（飛瀧神社）",
                   author: "Raita Futo from Tokyo, Japan", license: "CC BY 2.0",
                   page: "https://commons.wikimedia.org/wiki/File:Nachi_Falls_(51929773666).jpg"),
        PlaceCover(key: "鳥取県", asset: "prefcover-tottori", spot: "鳥取砂丘",
                   author: "Zairon", license: "CC BY 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:Tottori_Tottori_Sand_Dunes_50.jpg"),
        PlaceCover(key: "島根県", asset: "prefcover-shimane", spot: "出雲大社",
                   author: "Raita Futo from Tokyo, Japan", license: "CC BY 2.0",
                   page: "https://commons.wikimedia.org/wiki/File:Izumo_Taisha_Grand_Shrine_(51822283475).jpg"),
        PlaceCover(key: "岡山県", asset: "prefcover-okayama", spot: "倉敷美観地区",
                   author: "Suicasmo", license: "CC BY-SA 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:Kurashiki_Bikan_historical_quarter_20190324.jpg"),
        PlaceCover(key: "広島県", asset: "prefcover-hiroshima", spot: "厳島神社 大鳥居（宮島）",
                   author: "そらみみ", license: "CC BY-SA 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:View_of_grand_torii_of_Itsukushima_Shrine.jpg"),
        PlaceCover(key: "山口県", asset: "prefcover-yamaguchi", spot: "角島大橋",
                   author: "Amy00", license: "CC BY-SA 3.0",
                   page: "https://commons.wikimedia.org/wiki/File:Tsunoshima_Ohashi_Bridge.jpg"),
        PlaceCover(key: "徳島県", asset: "prefcover-tokushima", spot: "鳴門の渦潮（渦の道）",
                   author: "そらみみ (Soramimi)", license: "CC BY-SA 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:View_from_Uzunomichi_Promenade_5.JPG"),
        PlaceCover(key: "香川県", asset: "prefcover-kagawa", spot: "父母ヶ浜",
                   author: "Dokudami", license: "CC BY-SA 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:Titibugahama_01.jpg"),
        PlaceCover(key: "愛媛県", asset: "prefcover-ehime", spot: "松山城",
                   author: "z tanuki", license: "CC BY 3.0",
                   page: "https://commons.wikimedia.org/wiki/File:Matsuyama_Castle_,_%E6%9D%BE%E5%B1%B1%E5%9F%8E_-_panoramio_(20).jpg"),
        PlaceCover(key: "高知県", asset: "prefcover-kochi", spot: "桂浜",
                   author: "京浜にけ", license: "CC BY-SA 3.0",
                   page: "https://commons.wikimedia.org/wiki/File:Kochi_Katsurahama_Daytime_1.JPG"),
        PlaceCover(key: "福岡県", asset: "prefcover-fukuoka", spot: "門司港レトロ",
                   author: "663highland", license: "CC BY 2.5",
                   page: "https://commons.wikimedia.org/wiki/File:140721_Mojiko_Retro_Kitakyushu_Japan01s3.jpg"),
        PlaceCover(key: "佐賀県", asset: "prefcover-saga", spot: "唐津城",
                   author: "そらみみ", license: "CC BY-SA 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:View_from_Tenshu_of_Karatsu_Castle_(Matsuuragawa_River_and_Machidagawa_River).JPG"),
        PlaceCover(key: "長崎県", asset: "prefcover-nagasaki", spot: "眼鏡橋",
                   author: "そらみみ (Soramimi)", license: "CC BY-SA 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:Meganebashi_Bridge_on_Nakashimagawa_River_3.JPG"),
        PlaceCover(key: "熊本県", asset: "prefcover-kumamoto", spot: "熊本城",
                   author: "Sean Young", license: "CC BY-SA 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:Kumamoto-castle-2018JAN-00.jpg"),
        PlaceCover(key: "大分県", asset: "prefcover-oita", spot: "金鱗湖（由布院）",
                   author: "Sharon Hahn Darlin", license: "CC BY 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:%E6%B9%AF%E5%B8%83%E9%99%A2,_Oita_Prefecture,_Kyushu,_Japan_%F0%9F%87%AF%F0%9F%87%B5_-_55116169357.jpg"),
        PlaceCover(key: "宮崎県", asset: "prefcover-miyazaki", spot: "高千穂峡",
                   author: "Hiroaki Kaneko", license: "CC BY-SA 3.0",
                   page: "https://commons.wikimedia.org/wiki/File:%E7%A7%8B%E8%89%B2%E3%81%AE%E9%AB%98%E5%8D%83%E7%A9%82%E5%B3%A1_(Autumn_Colored_Takachiho_Gorge)_24_Nov,_2012_-_panoramio.jpg"),
        PlaceCover(key: "鹿児島県", asset: "prefcover-kagoshima", spot: "桜島 湯之平展望所",
                   author: "At by At", license: "CC BY-SA 3.0",
                   page: "https://commons.wikimedia.org/wiki/File:Sakurajima_Island_View_2013-08A.JPG"),
        PlaceCover(key: "沖縄県", asset: "prefcover-okinawa", spot: "川平湾",
                   author: "Tokyo-Good", license: "CC BY-SA 4.0",
                   page: "https://commons.wikimedia.org/wiki/File:Kabira-Bay-Kabira-park-2019.jpg"),
    ]

    /// 元の縦横の比が 4:3 でなく、札に合わせて切り抜いた写真（2026-12-02 に Commons の元の大きさで確かめた）
    static let croppedAssets: Set<String> = [
        "prefcover-aomori", "prefcover-yamagata", "prefcover-fukushima", "prefcover-tochigi",
        "prefcover-gunma", "prefcover-saitama", "prefcover-niigata", "prefcover-ishikawa", "prefcover-fukui",
        "prefcover-yamanashi", "prefcover-nagano", "prefcover-shizuoka", "prefcover-shiga", "prefcover-kyoto",
        "prefcover-wakayama", "prefcover-shimane", "prefcover-kagawa", "prefcover-ehime",
        "prefcover-fukuoka", "prefcover-kumamoto", "prefcover-oita", "prefcover-kagoshima",
        "prefcover-toyama", "prefcover-tottori", "prefcover-okayama",
        "sightcover-sakura", "sightcover-koyo",
    ]

    /// 見どころの写真
    static let sights: [PlaceCover] = [
        PlaceCover(key: "snow", asset: "sightcover-snow", spot: "小樽運河",
                   author: "bryan...", license: "CC BY-SA 2.0",
                   page: "https://commons.wikimedia.org/wiki/File:Otaru_Canal,_Otaru,_Hokkaido,_Japan,_%E5%B0%8F%E6%A8%BD%E9%81%8B%E6%B2%B3,_%E5%B0%8F%E6%A8%BD,_%E5%8C%97%E6%B5%B7%E9%81%93,_%E6%97%A5%E6%9C%AC,_%E3%81%8A%E3%81%9F%E3%82%8B%E3%81%86%E3%82%93%E3%81%8C,_%E3%81%8A%E3%81%9F%E3%82%8B%E3%81%97,_%E3%81%BB%E3%81%A3%E3%81%8B%E3%81%84%E3%81%A9%E3%81%86,_%E3%81%AB%E3%81%A3%E3%81%BD%E3%82%93,_%E3%81%AB%E3%81%BB%E3%82%93_(16143124084).jpg"),
        PlaceCover(key: "sakura", asset: "sightcover-sakura", spot: "又兵衛桜",
                   author: "coniferconifer", license: "CC BY 2.0",
                   page: "https://commons.wikimedia.org/wiki/File:Matabei-zakura_(33934707101).jpg"),
        PlaceCover(key: "koyo", asset: "sightcover-koyo", spot: "神護寺",
                   author: "663highland", license: "CC BY 2.5",
                   page: "https://commons.wikimedia.org/wiki/File:Jingoji_Kyoto_Kyoto15s3s4500.jpg"),
    ]
}

/// 「写真の出典」に並べる1件（アプリに持つ札の写真 `PlaceCover` と、観光スポットの写真 `SpotImage` を同じ形で出す）
struct PhotoCredit: Equatable, Identifiable {
    let id: String
    /// 写っている観光スポット
    let spot: String
    /// 「写真: 作者 / ライセンス」
    let line: String
    let links: [CreditLink]

    init(id: String, spot: String, line: String, links: [CreditLink]) {
        self.id = id
        self.spot = spot
        self.line = line
        self.links = links
    }

    init(spot: OfficialSpot, image: SpotImage) {
        self.init(id: spot.spotId, spot: spot.name, line: image.credit, links: image.creditLinks)
    }
}
