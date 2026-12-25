import Foundation

/// 「AI に聞く」の質問の言葉を、観光スポットの情報で確かめられる形に置き換える表。
///
/// 1つの言葉につき、当たる**種類**（台帳の `category`）、**名前**の字、**案内の文**の字を持つ。
/// 言い換えは一般的で確かなものだけを置く（「雨」→ 屋内の種類、「子ども」→ 動物園や公園）。
/// 台帳に欄の無いこと（料金、混み具合、天気など）は `AskGap` に分け、分からないこととして材料に書く。
struct AskTopic: Equatable, Sendable {

    enum Kind: Equatable, Sendable {
        /// 見たいもの、写したいもの（滝、棚田、夜景）。合う所だけを選ぶ
        case subject
        /// 合う種類から見立てる条件（雨の日、涼しい所）。合う所だけを選び、見立てだと材料に書く
        case setting
        /// 向き不向きの希望（子ども連れ、デート）。合う所を先に並べる
        case wish
    }

    let id: String
    let kind: Kind
    /// 画面と材料に出す言い方（画面の言葉に合わせて、出すときに選ぶ）
    let ja: String
    let en: String
    var label: String { L(ja, en) }
    /// 質問の中の言い方（畳んだ字）
    let words: [String]
    /// 当たる種類
    var categories: Set<String> = []
    /// 名前にあれば当たる字
    var names: [String] = []
    /// 名前にあれば当てない字（「寺」の種類「寺社」から神社を外す）
    var notNames: [String] = []
    /// 名前にあれば、種類や文が合っても当てない字
    var never: [String] = []
    /// 案内の文にあれば当たる字
    var texts: [String] = []
    /// 案内の文から先に除いて読む字（「熱海の」を「海の」と読まない）
    var notTexts: [String] = []
    /// 種類の合う所が3つに足りないときだけ、案内の文にあれば当てる字（湖のほとり。台帳に琵琶湖そのものは無い）
    var shores: [String] = []
    /// 種類が `narrowed` のときは、名前か案内の文にも `names` が要る
    var narrowed: Set<String> = []
    var season: ShootingTime.Season?
    var dayPart: ShootingTime.DayPart?
    /// まわりにこの種類の観光スポットがあれば「近くにある」と言える（海、湖、温泉のように土地に広がるもの）
    var spreads = false
    /// 日本では見られず、見られる国が決まっているもの（オーロラ）。地名が書かれていなければ、この国から探す
    var countries: Set<String> = []

    static let all: [AskTopic] = subjects + seasonal + settings + wishes

    /// 屋内で過ごせる種類
    static let indoor: Set<String> = ["美術館", "博物館", "水族館", "劇場", "鍾乳洞", "科学館", "資料館", "図書館"]

    // MARK: 種類で決まるもの

    static let subjects: [AskTopic] = [
        .init(id: "sea", kind: .subject, ja: "海", en: "the sea",
              words: ["海岸", "海辺", "海沿い", "海", "ビーチ", "砂浜", "浜辺", "オーシャンビュー"],
              categories: ["海岸", "岬", "港"], names: ["海岸", "ビーチ", "海水浴場"],
              texts: ["海岸", "海辺", "海沿い", "海を", "海が", "海に", "海の", "海と", "海越し", "砂浜", "ビーチ", "水平線", "入り江"],
              notTexts: ["雲海", "熱海", "樹海", "北海道", "東海道", "海の京都"], spreads: true),
        .init(id: "waterfall", kind: .subject, ja: "滝", en: "waterfalls", words: ["滝", "瀑布"], categories: ["滝"], names: ["滝", "瀑布"]),
        .init(id: "lake", kind: .subject, ja: "湖", en: "lakes", words: ["湖畔", "湖", "池", "沼"], categories: ["湖沼", "湖", "池"],
              shores: ["湖岸", "湖畔", "湖に面", "湖に突き", "湖へせり出", "湖の中に", "湖に浮か", "湖上", "湖越し", "湖を望", "湖を見渡", "湖を一望"], spreads: true),
        .init(id: "mountain", kind: .subject, ja: "山", en: "mountains", words: ["山登り", "山のぼり", "登山", "ハイキング", "山頂", "山"],
              categories: ["山岳", "火山", "峠"], spreads: true),
        .init(id: "river", kind: .subject, ja: "川や渓谷", en: "rivers and gorges", words: ["渓谷", "渓流", "峡谷", "清流", "川"],
              categories: ["渓谷", "峡谷", "渓流", "河川", "川"], names: ["渓谷", "渓流", "峡"], notNames: ["海峡"]),
        .init(id: "island", kind: .subject, ja: "島", en: "islands", words: ["離島", "島"], categories: ["島"]),
        .init(id: "cape", kind: .subject, ja: "岬", en: "capes", words: ["岬"], categories: ["岬"], names: ["岬"]),
        .init(id: "highland", kind: .subject, ja: "高原", en: "highlands", words: ["高原", "草原"], categories: ["高原", "草原"], names: ["高原"]),
        .init(id: "wetland", kind: .subject, ja: "湿原", en: "wetlands", words: ["湿原", "湿地"], categories: ["湿原"], names: ["湿原"]),
        .init(id: "forest", kind: .subject, ja: "森", en: "forests", words: ["森林", "森", "竹林", "巨木", "大木"],
              categories: ["森林", "樹木"], names: ["森", "竹林"], texts: ["森林", "竹林", "巨木"]),
        .init(id: "cave", kind: .subject, ja: "洞窟", en: "caves", words: ["鍾乳洞", "洞窟"], categories: ["鍾乳洞", "洞窟"], names: ["鍾乳洞", "洞窟"]),
        .init(id: "dune", kind: .subject, ja: "砂丘", en: "sand dunes", words: ["砂丘", "砂漠"], categories: ["砂丘", "砂漠"], names: ["砂丘", "砂漠"]),
        .init(id: "spring", kind: .subject, ja: "湧水", en: "springs", words: ["湧水", "湧き水", "名水"], categories: ["湧水"], texts: ["湧水", "湧き水"]),
        .init(id: "onsen", kind: .subject, ja: "温泉", en: "hot springs", words: ["温泉街", "温泉地", "温泉", "露天風呂"],
              categories: ["温泉"], names: ["温泉"], texts: ["温泉街", "温泉地", "温泉郷", "温泉が", "温泉宿"], spreads: true),
        .init(id: "terrace", kind: .subject, ja: "棚田", en: "rice terraces", words: ["棚田", "段々畑", "千枚田", "田んぼ"],
              categories: ["棚田"], names: ["棚田", "千枚田", "段畑"], texts: ["棚田", "千枚田", "段々畑", "段畑"]),
        .init(id: "garden", kind: .subject, ja: "庭園", en: "gardens", words: ["日本庭園", "庭園", "庭"], categories: ["庭園"], names: ["庭園"], notNames: ["空中庭園"], texts: ["日本庭園", "回遊式", "枯山水"]),
        .init(id: "park", kind: .subject, ja: "公園", en: "parks", words: ["公園"], categories: ["公園"], names: ["公園"]),
        .init(id: "flowerfield", kind: .subject, ja: "花畑", en: "flower fields", words: ["花畑", "お花畑", "フラワーパーク"],
              categories: ["花畑", "花園", "植物園"], names: ["フラワーパーク", "花の丘"], texts: ["花畑"]),
        .init(id: "temple", kind: .subject, ja: "お寺", en: "temples", words: ["お寺", "寺院", "古寺", "寺"], categories: ["寺社", "寺院"],
              names: ["寺", "院", "堂", "観音", "大師", "不動"], notNames: ["神社", "大社", "神宮", "天満宮", "八幡宮", "東照宮"], narrowed: ["寺社"]),
        .init(id: "shrine", kind: .subject, ja: "神社", en: "shrines", words: ["神社", "お宮", "鳥居", "パワースポット"], categories: ["神社", "寺社"],
              names: ["神社", "大社", "神宮", "天満宮", "八幡宮", "東照宮", "稲荷", "宮"], notNames: ["寺"], narrowed: ["寺社"]),
        .init(id: "church", kind: .subject, ja: "教会", en: "churches", words: ["教会", "大聖堂", "聖堂", "修道院"], categories: ["教会"], names: ["教会", "大聖堂", "聖堂", "修道院"]),
        .init(id: "castle", kind: .subject, ja: "城", en: "castles", words: ["お城", "城跡", "城郭", "天守", "城"], categories: ["城", "城跡"]),
        .init(id: "palace", kind: .subject, ja: "宮殿", en: "palaces", words: ["宮殿", "王宮"], categories: ["宮殿"], names: ["宮殿", "王宮"]),
        .init(id: "town", kind: .subject, ja: "町並み", en: "townscapes", words: ["古い町並み", "町並み", "街並み", "町並", "街並", "宿場町", "城下町", "レトロ", "町歩き", "街歩き"],
              categories: ["町並み", "街並み", "街"], texts: ["町並み", "街並み", "宿場町", "レトロ"]),
        .init(id: "artmuseum", kind: .subject, ja: "美術館", en: "art museums", words: ["美術館", "ギャラリー"], categories: ["美術館"], names: ["美術館"]),
        .init(id: "art", kind: .subject, ja: "アート", en: "art", words: ["アート"], categories: ["美術館", "アート"], texts: ["アート", "現代美術"]),
        .init(id: "museum", kind: .subject, ja: "博物館", en: "museums", words: ["博物館", "資料館", "科学館", "記念館"], categories: ["博物館", "資料館", "科学館"],
              names: ["博物館", "資料館", "科学館", "記念館"]),
        .init(id: "aquarium", kind: .subject, ja: "水族館", en: "aquariums", words: ["水族館"], categories: ["水族館"], names: ["水族館"]),
        .init(id: "zoo", kind: .subject, ja: "動物園", en: "zoos", words: ["動物園", "サファリ"], categories: ["動物園"], names: ["動物園", "動物公園", "動植物園", "サファリ"]),
        .init(id: "botanical", kind: .subject, ja: "植物園", en: "botanical gardens", words: ["植物園"], categories: ["植物園"], names: ["植物園"]),
        .init(id: "amusement", kind: .subject, ja: "遊園地", en: "amusement parks", words: ["遊園地", "テーマパーク"], categories: ["遊園地", "テーマパーク"], names: ["遊園地"]),
        .init(id: "viewpoint", kind: .subject, ja: "展望台", en: "viewpoints", words: ["展望台", "展望", "タワー", "見晴らし", "高台"], categories: ["展望台"], names: ["展望台", "タワー"]),
        .init(id: "bridge", kind: .subject, ja: "橋", en: "bridges", words: ["大橋", "石橋", "橋"], categories: ["橋"], names: ["橋"]),
        .init(id: "suspension", kind: .subject, ja: "吊り橋", en: "suspension bridges", words: ["吊り橋", "吊橋", "つり橋"], names: ["吊り橋", "吊橋", "つり橋", "かずら橋"],
              texts: ["吊り橋", "吊橋", "つり橋"]),
        .init(id: "lighthouse", kind: .subject, ja: "灯台", en: "lighthouses", words: ["灯台"], categories: ["灯台"], names: ["灯台"]),
        .init(id: "harbor", kind: .subject, ja: "港", en: "harbors", words: ["漁港", "港町", "港"], categories: ["港"], names: ["港"], texts: ["港町", "漁港"]),
        .init(id: "dam", kind: .subject, ja: "ダム", en: "dams", words: ["ダム"], categories: ["ダム"], names: ["ダム"]),
        .init(id: "canal", kind: .subject, ja: "運河", en: "canals", words: ["運河"], categories: ["運河"], names: ["運河"], texts: ["運河"]),
        .init(id: "market", kind: .subject, ja: "市場", en: "markets", words: ["市場", "朝市"], categories: ["市場"], names: ["市場", "朝市"]),
        .init(id: "nightmarket", kind: .subject, ja: "夜市", en: "night markets", words: ["夜市", "ナイトマーケット"], names: ["夜市", "ナイトマーケット"], texts: ["夜市", "ナイトマーケット"]),
        .init(id: "ruins", kind: .subject, ja: "遺跡", en: "ruins", words: ["遺跡", "古墳", "史跡"], categories: ["遺跡", "史跡"], names: ["遺跡", "古墳"]),
        .init(id: "industry", kind: .subject, ja: "工場や産業遺産", en: "industrial heritage", words: ["産業遺産", "廃墟", "工場夜景", "工場", "炭鉱", "鉱山"],
              categories: ["産業遺産"], texts: ["工場夜景", "廃墟", "炭鉱", "鉱山跡"]),
        .init(id: "railway", kind: .subject, ja: "鉄道", en: "railways", words: ["鉄道", "ローカル線", "列車", "ケーブルカー"], categories: ["鉄道", "駅"], texts: ["ローカル線", "ケーブルカー"]),
        .init(id: "building", kind: .subject, ja: "建築", en: "architecture", words: ["建築", "建物", "洋館"], categories: ["建築"], names: ["洋館"], texts: ["洋館"]),
        .init(id: "avenue", kind: .subject, ja: "並木道", en: "tree-lined roads", words: ["並木道", "並木"], categories: ["並木道"], names: ["並木"], texts: ["並木"]),
        .init(id: "festival", kind: .subject, ja: "祭り", en: "festivals", words: ["お祭り", "祭り", "祭"], categories: ["祭り"], names: ["祭り", "まつり"], texts: ["祭り", "まつり"]),
        .init(id: "heritage", kind: .subject, ja: "世界遺産", en: "World Heritage", words: ["世界遺産", "世界文化遺産", "世界自然遺産"], texts: ["世界遺産", "世界文化遺産", "世界自然遺産"]),
        .init(id: "treasure", kind: .subject, ja: "国宝", en: "national treasures", words: ["国宝"], texts: ["国宝"]),
        .init(id: "deer", kind: .subject, ja: "鹿", en: "deer", words: ["鹿"], texts: ["鹿が", "鹿の", "鹿に", "鹿と", "シカ"]),
        .init(id: "history", kind: .subject, ja: "歴史", en: "history", words: ["歴史"],
              categories: ["史跡", "城", "城跡", "寺社", "寺院", "神社", "遺跡", "町並み", "街並み", "宮殿", "教会", "博物館"], texts: ["歴史"]),
        .init(id: "nature", kind: .subject, ja: "自然", en: "nature", words: ["自然", "大自然"],
              categories: ["山岳", "湖沼", "湖", "渓谷", "峡谷", "渓流", "滝", "海岸", "岬", "島", "高原", "湿原", "森林", "火山", "自然現象", "洞窟", "鍾乳洞", "砂丘"]),
    ]

    /// 1字の話題（山、海、花、池、桜…）で始まるが、その話題ではない言葉（2026-12-23 判断）。
    /// 「梅雨」を梅、「池袋」を池、「桜島」を桜と読んでいた。都道府県の名前（山形、島根）は `RegionList` から足す。
    /// 台帳に同じ名前の地名か観光スポットがあれば、そちらが先に当たる。どこにも無ければ探す言葉として残す
    static let notTopicWords: Set<String> = Set([
        // 地名と駅の名前
        "梅田", "梅小路", "池袋", "池田", "池上", "池尻", "山中湖", "山中温泉", "山手", "山科", "山鹿", "山武", "山県", "山陰", "山陽", "滝川", "滝沢", "滝野川",
        "桜島", "桜井", "桜川", "桜木町", "桜新町", "桜坂", "橋本", "橋立", "島原", "島田", "川崎", "川越", "川口", "川西", "川根", "海老名", "海津", "海南",
        "城崎", "城ヶ崎", "城ヶ島", "城陽", "花巻", "花見川", "花見小路", "鹿島", "鹿嶋", "鹿沼", "鹿屋", "鹿角", "沼津", "沼田", "湖南", "湖西", "湖北",
        "寺泊", "森町", "港区", "星野リゾート", "蓮田",
        // ふつうの言葉
        "梅雨", "梅酒", "梅干", "海外", "海鮮", "海産", "海苔", "海老", "花粉", "花屋", "花嫁", "花婿", "花束", "花瓶", "山菜", "山鉾", "川魚", "島国", "蓮根", "庭師",
    ] + RegionList.prefectures + RegionList.prefectures.map(TripAIDestination.prefectureShort))

    /// 種類は町並みでも、古い町並みではない所（名前の字）
    static let modernTowns = ["スクランブル交差点", "みなとみらい", "道頓堀", "中華街"]

    // MARK: 季節と時間で決まるもの

    static let seasonal: [AskTopic] = [
        .init(id: "sakura", kind: .subject, ja: "桜", en: "cherry blossoms", words: ["桜の名所", "お花見", "花見", "桜", "さくら", "夜桜"],
              texts: ["桜", "サクラ", "ソメイヨシノ"], season: .spring),
        .init(id: "nanohana", kind: .subject, ja: "菜の花", en: "rapeseed flowers", words: ["菜の花"], texts: ["菜の花"]),
        .init(id: "wisteria", kind: .subject, ja: "藤", en: "wisteria", words: ["藤の花", "藤棚"], texts: ["藤棚", "藤の花", "フジの", "藤が"]),
        .init(id: "nemophila", kind: .subject, ja: "ネモフィラ", en: "nemophila", words: ["ネモフィラ"], texts: ["ネモフィラ"]),
        .init(id: "tulip", kind: .subject, ja: "チューリップ", en: "tulips", words: ["チューリップ"], texts: ["チューリップ"]),
        .init(id: "azalea", kind: .subject, ja: "つつじ", en: "azaleas", words: ["つつじ", "ツツジ"], texts: ["つつじ", "ツツジ"]),
        .init(id: "shibazakura", kind: .subject, ja: "芝桜", en: "moss phlox", words: ["芝桜"], texts: ["芝桜", "シバザクラ"]),
        .init(id: "plum", kind: .subject, ja: "梅", en: "plum blossoms", words: ["梅の花", "梅林", "梅"], texts: ["梅林", "梅が", "梅の", "梅と", "ウメ"]),
        .init(id: "hydrangea", kind: .subject, ja: "あじさい", en: "hydrangeas", words: ["あじさい", "アジサイ", "紫陽花"], texts: ["あじさい", "アジサイ", "紫陽花"]),
        .init(id: "sunflower", kind: .subject, ja: "ひまわり", en: "sunflowers", words: ["ひまわり畑", "ひまわり", "ヒマワリ", "向日葵"], texts: ["ひまわり", "ヒマワリ", "向日葵"]),
        .init(id: "lavender", kind: .subject, ja: "ラベンダー", en: "lavender", words: ["ラベンダー畑", "ラベンダー"], texts: ["ラベンダー"]),
        .init(id: "lotus", kind: .subject, ja: "蓮", en: "lotus", words: ["蓮の花", "蓮", "ハスの花"], texts: ["蓮が", "蓮の", "ハスが", "ハスの"]),
        .init(id: "firefly", kind: .subject, ja: "ほたる", en: "fireflies", words: ["蛍", "ホタル", "ほたる"], texts: ["蛍が", "蛍の", "ホタル", "ほたる"]),
        .init(id: "fireworks", kind: .subject, ja: "花火", en: "fireworks", words: ["花火大会", "花火"], texts: ["花火"]),
        .init(id: "cosmos", kind: .subject, ja: "コスモス", en: "cosmos", words: ["コスモス畑", "コスモス"], texts: ["コスモス"]),
        .init(id: "pampas", kind: .subject, ja: "すすき", en: "pampas grass", words: ["ススキ", "すすき"], names: ["ススキ", "すすき"], texts: ["ススキ", "すすき"]),
        .init(id: "higanbana", kind: .subject, ja: "彼岸花", en: "spider lilies", words: ["彼岸花", "曼珠沙華"], names: ["曼珠沙華"], texts: ["彼岸花", "曼珠沙華"]),
        .init(id: "koyo", kind: .subject, ja: "紅葉", en: "autumn leaves", words: ["紅葉狩り", "紅葉", "もみじ", "モミジ", "黄葉"],
              texts: ["紅葉", "もみじ", "モミジ", "黄葉"], season: .autumn),
        .init(id: "ginkgo", kind: .subject, ja: "いちょう", en: "ginkgo", words: ["銀杏並木", "いちょう並木", "イチョウ", "いちょう", "銀杏"], texts: ["イチョウ", "いちょう", "銀杏"], season: .autumn),
        .init(id: "snow", kind: .subject, ja: "雪景色", en: "snow", words: ["雪景色", "雪見", "雪"], texts: ["雪景色", "雪が", "雪の", "雪に", "雪と", "雪を", "積雪", "樹氷", "霧氷"], season: .winter),
        .init(id: "juhyo", kind: .subject, ja: "樹氷", en: "rime ice", words: ["樹氷", "霧氷"], texts: ["樹氷", "霧氷"], season: .winter),
        .init(id: "driftice", kind: .subject, ja: "流氷", en: "drift ice", words: ["流氷"], texts: ["流氷"], season: .winter),
        .init(id: "flower", kind: .subject, ja: "花", en: "flowers", words: ["お花", "花"], categories: ["花畑", "花園", "植物園"],
              texts: ["花が", "花の", "花畑", "花々", "咲"]),
        .init(id: "sunrise", kind: .subject, ja: "朝日", en: "sunrise", words: ["初日の出", "日の出", "朝日", "朝焼け"], texts: ["日の出", "朝日", "朝焼け", "昇る太陽"], dayPart: .morning),
        .init(id: "sunset", kind: .subject, ja: "夕日", en: "sunsets", words: ["夕日", "夕陽", "夕焼け", "サンセット", "マジックアワー"],
              texts: ["夕日", "夕陽", "夕焼け", "日没", "沈む太陽"], dayPart: .evening),
        .init(id: "nightview", kind: .subject, ja: "夜景", en: "night views", words: ["夜景"], texts: ["夜景"], dayPart: .night),
        .init(id: "lightup", kind: .subject, ja: "ライトアップ", en: "illuminations", words: ["ライトアップ", "イルミネーション", "イルミ"], texts: ["ライトアップ", "イルミネーション", "照らされ"], dayPart: .night),
        .init(id: "stars", kind: .subject, ja: "星空", en: "starry skies", words: ["満天の星", "星空", "天の川", "星"], texts: ["星空", "天の川", "満天の星", "星が", "星の観"], dayPart: .night),
        .init(id: "seaofclouds", kind: .subject, ja: "雲海", en: "sea of clouds", words: ["雲海"], texts: ["雲海"]),
        .init(id: "aurora", kind: .subject, ja: "オーロラ", en: "the northern lights", words: ["オーロラ"], texts: ["オーロラ"],
              countries: ["ノルウェー", "スウェーデン", "フィンランド", "アイスランド", "カナダ", "アメリカ"]),
    ]

    // MARK: 種類から見立てるもの

    /// 雨の日の過ごし方を聞く言い方。「雨が降りそう？」「雨が降るのはいつ？」は天気の予報
    static let rainPattern = "雨が?(降|ふ)(っ(ても|ていても|てても|ていたら|てたら|てきたら|たら)|れば|るなら|りでも|りそう(なら|でも)"
        + "|(っている|ってる|った|る|りそうな|りの)(時(?!間|刻|期)|とき|日|場合)(?!(は|って)?(いつ|ある|何)))"

    static let settings: [AskTopic] = [
        .init(id: "indoor", kind: .setting, ja: "雨の日や屋内", en: "rainy days", words: ["雨の日", "雨でも", "梅雨でも", "梅雨の時期でも", "雨天",
                      "雨の時", "雨のとき", "雨の場合", "雨なら", "雨だったら", "雨だと", "屋内", "室内", "インドア"],
              categories: indoor, names: ["美術館", "博物館", "水族館", "資料館", "科学館", "記念館", "文学館"]),
        .init(id: "cool", kind: .setting, ja: "涼しさ", en: "cool places", words: ["避暑地", "避暑", "涼しい", "涼しく", "涼める", "涼し"],
              categories: ["高原", "滝", "渓谷", "峡谷", "渓流", "鍾乳洞", "洞窟", "湿原", "湖沼", "湖"], texts: ["涼し", "避暑"], season: .summer),
    ]

    // MARK: 希望

    static let wishes: [AskTopic] = [
        .init(id: "kids", kind: .wish, ja: "子ども連れ", en: "families",
              words: ["子ども連れ", "子供連れ", "子連れ", "子どもと", "子供と", "子ども", "子供", "こども", "家族連れ", "家族", "ファミリー", "親子", "赤ちゃん", "孫", "幼児"],
              categories: ["動物園", "水族館", "遊園地", "テーマパーク", "公園", "植物園", "科学館", "博物館", "農場"],
              texts: ["子ども", "こども", "家族", "親子", "体験"]),
        .init(id: "date", kind: .wish, ja: "デート", en: "dates", words: ["デートスポット", "デート", "カップル", "ロマンチック", "恋人"],
              categories: ["展望台", "水族館", "遊園地", "美術館", "庭園", "植物園", "海岸"], texts: ["夜景", "ライトアップ", "イルミネーション"]),
        .init(id: "scenic", kind: .wish, ja: "絶景", en: "great views", words: ["絶景", "写真映え", "映えスポット", "映え", "フォトジェニック", "迫力", "壮大", "景色"],
              categories: ["展望台"], texts: ["絶景", "一望", "見渡", "見晴らし", "パノラマ", "眺望"]),
        .init(id: "calm", kind: .wish, ja: "静かさ", en: "quiet places", words: ["静かな", "静かに", "静か", "落ち着いた", "落ち着ける", "ゆっくりできる"],
              texts: ["静か", "静けさ", "閑静", "ひっそり"]),
        .init(id: "station", kind: .wish, ja: "駅からの近さ", en: "access by train",
              words: ["車がなくても", "車がなくて", "車なし", "車無し", "電車で", "公共交通", "駅から近い", "駅から近", "駅近", "駅チカ", "駅から"],
              categories: ["駅", "鉄道"], names: ["駅"], texts: ["駅前", "駅の近く", "駅から", "駅に近", "徒歩"]),
        .init(id: "famous", kind: .wish, ja: "定番", en: "classics", words: ["定番", "有名", "人気", "王道", "メジャー"]),
    ]
}

/// 観光スポットの情報に欄の無いこと。**分からないと材料に書き、答えに作らせない**
enum AskGap: String, CaseIterable, Sendable {
    case price, hours, parking, access, crowd, weather, pet, barrierFree, food, stay, rules, duration

    var words: [String] {
        switch self {
        case .price: return ["料金", "入場料", "入館料", "入園料", "拝観料", "値段", "いくら", "無料", "タダで", "有料", "費用"]
        case .hours: return ["何時から", "何時まで", "何時に開", "何時にあ", "何時にオープン", "何時に始", "何時に閉", "何時にしま", "何時に終", "何時に入", "営業時間", "開館時間", "開園時間", "拝観時間", "閉館", "開館", "開園", "休館", "定休", "開いて", "あいてる", "閉ま", "営業"]
        case .parking: return ["駐車場", "駐車", "車を停め", "車を止め"]
        case .access: return ["アクセス", "行き方", "行きかた", "車がなくて", "車なし", "車無し", "電車で", "電車だけ", "バスで", "公共交通", "駅から", "駅近", "駅チカ", "徒歩"]
        case .crowd: return ["人が少な", "人の少な", "人が居な", "人がいな", "混まな", "混んで", "混む", "混雑", "空いて", "すいて", "穴場", "静か", "落ち着"]
        case .weather: return ["天気", "晴れる", "晴れます", "晴れそう", "雨が降", "雨降", "気温", "予報", "台風"]
        case .pet: return ["ペット", "愛犬", "犬と", "犬連れ", "犬も", "猫と"]
        case .barrierFree: return ["車椅子", "車いす", "バリアフリー", "ベビーカー", "階段が少な", "歩かなくて"]
        case .food: return ["ランチ", "グルメ", "レストラン", "ラーメン", "カフェ", "食べ", "ご飯", "ごはん", "居酒屋", "名物料理", "海鮮"]
        case .stay: return ["ホテル", "旅館", "宿泊", "お宿", "泊まれる"]
        // 「待ち時間でサクッと行ける所」。前は「サクッ」を探す言葉にして、0件になっていた（2026-12-25 判断）
        // 「サクッとした天ぷら」は歯ざわりのことなので、後ろまで見る（`AskConditions.parse`）
        case .duration: return ["サクッと", "サクっと", "さくっと"]
        case .rules: return ["三脚", "ドローン", "撮影禁止", "撮影ok", "撮影可", "撮ってもいい", "撮っていい"]
        }
    }

    /// 材料と画面に出す言い方
    var label: String {
        switch self {
        case .price: return L("料金", "fees")
        case .hours: return L("開いている時間", "opening hours")
        case .parking: return L("駐車場", "parking")
        case .access: return L("アクセス", "access")
        case .crowd: return L("混み具合", "how crowded it is")
        case .weather: return L("天気の予報", "the weather forecast")
        case .pet: return L("ペットを連れて入れるか", "whether pets are allowed")
        case .barrierFree: return L("段差の少なさ", "step-free access")
        case .food: return L("食事の店", "places to eat")
        case .stay: return L("泊まる所", "places to stay")
        case .duration: return L("かかる時間", "how long a visit takes")
        case .rules: return L("撮影の決まり", "photo rules")
        }
    }
}
