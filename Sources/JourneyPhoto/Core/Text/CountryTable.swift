import Foundation

/// 海外の国と地域の表（2026-12-23 owner「国旗もつけたい」）。国の名前（台帳の `region.country`）から、
/// **国旗の2文字の符号**と、一覧の札に出す**代表の観光スポット**を引く。国旗も代表もここ1か所で決める。
///
/// - 国旗の絵は `Assets.xcassets/Flags/flag-<符号>`（flag-icons・MIT。作り方は `Tools/make-country-flags.cjs`）
/// - 符号は Web の `COUNTRY_SHARD_KEYS`（`lib/data/spotFeedShards.ts`）、代表は Web の `COUNTRY_COVERS`
///   （`lib/data/countryCovers.ts`）と同じ。食い違いは、Web の `lib/data` まである作業ツリーで
///   `Tools/check-api-parity.py` を流したときだけ知らせる
/// - **表に無い国が増えても画面は出る**（国旗の代わりに地球の印、代表は `CountryCover.pick` の決まりで選ぶ）
enum CountryTable {

    struct Entry: Equatable, Sendable {
        /// ISO 3166-1 の2文字（小文字）
        let code: String
        /// 代表の観光スポット（slug）。写真を見て、その国と分かる物を選んだ（2026-12-23）
        let cover: String
    }

    /// 並びは `WorldRegions` と同じ
    static let entries: [String: Entry] = [
        "フランス": Entry(code: "fr", cover: "eiffel-tower"),
        "イタリア": Entry(code: "it", cover: "colosseum"),
        "スペイン": Entry(code: "es", cover: "sagrada-familia"),
        "イギリス": Entry(code: "gb", cover: "tower-bridge"),
        "ドイツ": Entry(code: "de", cover: "neuschwanstein-castle"),
        "ギリシャ": Entry(code: "gr", cover: "parthenon"),
        "スイス": Entry(code: "ch", cover: "matterhorn"),
        "オーストリア": Entry(code: "at", cover: "hallstatt"),
        "ポルトガル": Entry(code: "pt", cover: "pena-palace"),
        "オランダ": Entry(code: "nl", cover: "kinderdijk"),
        "ベルギー": Entry(code: "be", cover: "grand-place-brussels"),
        "チェコ": Entry(code: "cz", cover: "charles-bridge"),
        "ハンガリー": Entry(code: "hu", cover: "hungarian-parliament-building"),
        "クロアチア": Entry(code: "hr", cover: "dubrovnik"),
        "ポーランド": Entry(code: "pl", cover: "malbork-castle"),
        "アイルランド": Entry(code: "ie", cover: "cliffs-of-moher"),
        "スロベニア": Entry(code: "si", cover: "lake-bled"),
        "バチカン市国": Entry(code: "va", cover: "st-peters-basilica"),
        "ノルウェー": Entry(code: "no", cover: "lofoten"),
        "スウェーデン": Entry(code: "se", cover: "stockholm-city-hall"),
        "デンマーク": Entry(code: "dk", cover: "nyhavn"),
        "フィンランド": Entry(code: "fi", cover: "helsinki-cathedral"),
        "アイスランド": Entry(code: "is", cover: "skogafoss"),
        "マルタ": Entry(code: "mt", cover: "grand-harbour-malta"),
        "モナコ": Entry(code: "mc", cover: "princes-palace-of-monaco"),
        "ルクセンブルク": Entry(code: "lu", cover: "grand-ducal-palace-luxembourg"),
        "エストニア": Entry(code: "ee", cover: "tallinn-old-town"),
        "ラトビア": Entry(code: "lv", cover: "vecriga-old-riga"),
        "リトアニア": Entry(code: "lt", cover: "trakai-island-castle"),
        "スロバキア": Entry(code: "sk", cover: "spis-castle"),
        "ルーマニア": Entry(code: "ro", cover: "bran-castle"),
        "ブルガリア": Entry(code: "bg", cover: "rila-monastery"),
        "モンテネグロ": Entry(code: "me", cover: "bay-of-kotor"),
        "ボスニア・ヘルツェゴビナ": Entry(code: "ba", cover: "stari-most-mostar"),
        "セルビア": Entry(code: "rs", cover: "studenica-monastery"),
        "アメリカ": Entry(code: "us", cover: "statue-of-liberty"),
        "カナダ": Entry(code: "ca", cover: "moraine-lake"),
        "メキシコ": Entry(code: "mx", cover: "chichen-itza"),
        "オーストラリア": Entry(code: "au", cover: "sydney-opera-house"),
        "ニュージーランド": Entry(code: "nz", cover: "milford-sound"),
        "フィジー": Entry(code: "fj", cover: "ovalau-island"),
        "パラオ": Entry(code: "pw", cover: "jellyfish-lake-palau"),
        "ブラジル": Entry(code: "br", cover: "sugarloaf-mountain"),
        "ペルー": Entry(code: "pe", cover: "machu-picchu"),
        "アルゼンチン": Entry(code: "ar", cover: "perito-moreno-glacier"),
        "チリ": Entry(code: "cl", cover: "torres-del-paine-national-park"),
        "ボリビア": Entry(code: "bo", cover: "laguna-colorada"),
        "キューバ": Entry(code: "cu", cover: "castillo-de-san-pedro-de-la-roca"),
        "コスタリカ": Entry(code: "cr", cover: "arenal-volcano"),
        "トルコ": Entry(code: "tr", cover: "hagia-sophia"),
        "エジプト": Entry(code: "eg", cover: "great-pyramid-of-giza"),
        "モロッコ": Entry(code: "ma", cover: "chefchaouen"),
        "ヨルダン": Entry(code: "jo", cover: "petra"),
        "アラブ首長国連邦": Entry(code: "ae", cover: "burj-al-arab"),
        "ジョージア": Entry(code: "ge", cover: "gergeti-trinity-church"),
        "ウズベキスタン": Entry(code: "uz", cover: "registan"),
        "イラン": Entry(code: "ir", cover: "naqsh-e-rustam"),
        "南アフリカ": Entry(code: "za", cover: "cape-of-good-hope"),
        "ケニア": Entry(code: "ke", cover: "amboseli-national-park"),
        "タンザニア": Entry(code: "tz", cover: "mount-kilimanjaro"),
        "ジンバブエ": Entry(code: "zw", cover: "victoria-falls"),
        "チュニジア": Entry(code: "tn", cover: "byrsa-hill-carthage"),
        "アルメニア": Entry(code: "am", cover: "noravank-monastery"),
        "モーリシャス": Entry(code: "mu", cover: "aapravasi-ghat"),
        "ナミビア": Entry(code: "na", cover: "namib-naukluft-national-park"),
        "台湾": Entry(code: "tw", cover: "taipei-101"),
        "韓国": Entry(code: "kr", cover: "gyeongbokgung"),
        "タイ": Entry(code: "th", cover: "wat-phra-kaew"),
        "ベトナム": Entry(code: "vn", cover: "ha-long-bay"),
        "シンガポール": Entry(code: "sg", cover: "marina-bay-sands"),
        "香港": Entry(code: "hk", cover: "international-commerce-centre"),
        "マカオ": Entry(code: "mo", cover: "ruins-of-st-pauls-macau"),
        "中国": Entry(code: "cn", cover: "forbidden-city"),
        "インド": Entry(code: "in", cover: "taj-mahal"),
        "インドネシア": Entry(code: "id", cover: "borobudur"),
        "マレーシア": Entry(code: "my", cover: "petronas-twin-towers"),
        "フィリピン": Entry(code: "ph", cover: "vigan"),
        "カンボジア": Entry(code: "kh", cover: "angkor-wat"),
        "ラオス": Entry(code: "la", cover: "pha-that-luang"),
        "ミャンマー": Entry(code: "mm", cover: "shwedagon-pagoda"),
        "ネパール": Entry(code: "np", cover: "phewa-lake"),
        "スリランカ": Entry(code: "lk", cover: "sigiriya"),
        "モンゴル": Entry(code: "mn", cover: "erdene-zuu-monastery"),
        "ブータン": Entry(code: "bt", cover: "paro-taktsang"),
        "ブルネイ": Entry(code: "bn", cover: "omar-ali-saifuddien-mosque"),
    ]

    /// 国旗の画像の名前。表に無い国は nil
    static func flagAsset(_ country: String?) -> String? {
        country.flatMap { entries[$0] }.map { "flag-\($0.code)" }
    }
}

/// 国の代表の写真の選び方。表の観光スポットに写真があればそれ、無ければ写真のある所から選ぶ
enum CountryCover {

    /// 表の代表が使えないときに先に選ぶ種類（ひと目でその国と分かりやすい順）
    static let categories = ["宮殿", "城", "遺跡", "教会", "寺院", "町並み", "史跡", "建築", "橋", "山岳", "滝", "湖沼", "海岸", "島"]

    /// `spots` は1つの国の公開中の観光スポット。写真のある所が無ければ nil（札は国旗だけにする）。
    /// 同じ順位は slug の順なので、索引の並びが変わっても写真は変わらない
    static func pick(_ spots: [OfficialSpot], country: String) -> OfficialSpot? {
        let photographed = spots.filter(\.hasPhoto)
        if let slug = CountryTable.entries[country]?.cover,
           let named = photographed.first(where: { $0.slug == slug }) { return named }
        func rank(_ spot: OfficialSpot) -> Int {
            spot.category.flatMap { categories.firstIndex(of: $0) } ?? categories.count
        }
        return photographed.min { a, b in
            let (x, y) = (rank(a), rank(b))
            return x != y ? x < y : a.slug < b.slug
        }
    }
}

/// 海外の国と地域の一覧の中身（地域 → 国と、その数と代表）。**索引が替わったときだけ、主スレッドの外で作る**
struct CountryTally: Equatable, Sendable {

    struct Row: Equatable, Identifiable, Sendable {
        let country: String
        let count: Int
        /// 代表の観光スポット（写真のある所が無ければ nil）
        let cover: OfficialSpot?
        var id: String { country }
    }

    struct Area: Equatable, Identifiable, Sendable {
        /// 地域の名前（跳ぶチップの鍵）
        let id: String
        let title: String
        let rows: [Row]
        var count: Int { rows.reduce(0) { $0 + $1.count } }
    }

    /// 地域の表に無い国をまとめる段の鍵
    static let other = "other"
    /// 「47都道府県」の海外の段に並べる札の数
    static let featuredCount = 6

    /// 観光スポットのある地域だけ。地域も国も `WorldRegions` の並び（人気の順・2026-11-29 owner）
    private(set) var areas: [Area] = []

    var rows: [Row] { areas.flatMap(\.rows) }
    /// 観光スポットの数
    var total: Int { areas.reduce(0) { $0 + $1.count } }
    var countryCount: Int { areas.reduce(0) { $0 + $1.rows.count } }

    init(_ spots: [OfficialSpot] = []) {
        var byCountry: [String: [OfficialSpot]] = [:]
        for spot in spots where !spot.isDraft {
            if let country = spot.countryAbroad { byCountry[country, default: []].append(spot) }
        }
        func row(_ country: String) -> Row? {
            guard let list = byCountry.removeValue(forKey: country) else { return nil }
            return Row(country: country, count: list.count, cover: CountryCover.pick(list, country: country))
        }
        for area in WorldRegions.all {
            let rows = area.countries.compactMap(row)
            if !rows.isEmpty { areas.append(Area(id: area.name, title: L(area.name, area.english), rows: rows)) }
        }
        let rest = byCountry.keys.sorted().compactMap(row)
        if !rest.isEmpty { areas.append(Area(id: Self.other, title: L("そのほか", "Other"), rows: rest)) }
    }

    /// 「47都道府県」の海外の段に並べる札。**地域が偏らないように**、地域ごとに1つずつ順に取る
    /// （1周目は フランス、アメリカ、オーストラリア、ブラジル、トルコ、台湾）
    var featured: [Row] {
        var out: [Row] = []
        for turn in 0..<(areas.map(\.rows.count).max() ?? 0) {
            for area in areas where turn < area.rows.count && out.count < Self.featuredCount {
                out.append(area.rows[turn])
            }
        }
        return out
    }
}

/// 国の画面と国の一覧の言葉
enum CountryText {
    /// 「230か所」
    static func count(_ n: Int) -> String {
        L("\(n.formatted())か所", n == 1 ? "1 spot" : "\(n.formatted()) spots")
    }

    /// 一覧の頭（「85の国と地域　3,975か所」）
    static func summary(countries: Int, spots: Int) -> String {
        L("\(countries.formatted())の国と地域", countries == 1 ? "1 country or region" : "\(countries.formatted()) countries and regions")
            + "\u{3000}" + count(spots)
    }

    /// 札の読み上げ（「イギリス、観光スポット230か所」）。国旗の絵と写真は読まない
    static func spoken(_ row: CountryTally.Row) -> String {
        row.country + L("、観光スポット", ", ") + count(row.count)
    }
}
