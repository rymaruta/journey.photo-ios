import Foundation

/// 地方の分け方（札 #797・2026-12-02 owner 決定）。**アプリの地方の表はこれ1つ**（2026-12-02 確かめ役の指摘で、
/// 8つの区分の `PrefectureRegions` をここにまとめた）。
///
/// - 地方は9つ: 北海道、東北、関東、中部、近畿、中国、四国、九州、沖縄。ふだん使われる8地方区分の「九州・沖縄」から
///   沖縄を分けた形。探すの「47都道府県」、全国の一覧の跳ぶチップ、行った県の一覧、スタンプ帳の朱肉の色が同じ表を読む
/// - 中部（9県）だけは、中を小見出しで3つに分ける: 北陸（富山、石川、福井）、甲信越（新潟、長野、山梨）、東海（岐阜、静岡、愛知）。
///   旅行では北陸、甲信越、東海で考える人が多い（じゃらん、楽天トラベルのエリアの分け方も同じ）。1つの塊だと3段の札が続き、
///   どこに何があるか分かりにくい。三重県は8地方区分どおり近畿のまま（地方のチップの「近畿」で探す人を迷わせない）。
///   新潟県は北陸に入れる分け方もあるが、旅行の分け方に合わせて甲信越
/// - 北海道と沖縄は1県だけの地方なので、見出しを置かず、横長の札を1枚置く（`isSolo`）
///
/// 県の読み（`reading`）と英語名（`ShareCardMap.englishPrefectures`）もここから引く（打っている途中の候補が読みとローマ字で当てる）。
/// 画面を持たない層に置いてあるので、Linux の `swift test` で確かめられる（`PrefectureAreasTests`）
enum PrefectureAreas {

    /// 中部の中の小見出し
    struct Subarea: Equatable, Identifiable {
        let name: String
        let english: String
        let prefectures: [String]

        var id: String { name }
        var title: String { L(name, english) }
    }

    /// 画面の地方（`RegionList.prefectures` の並びの区切り）
    struct Area: Equatable, Identifiable {
        let name: String
        let english: String
        let range: Range<Int>
        /// 小見出し（中部だけ）。空なら地方の県を北から並べる
        var subareas: [Subarea] = []

        var id: String { name }
        var title: String { L(name, english) }
        var prefectures: [String] { Array(RegionList.prefectures[range]) }
        /// 1県だけの地方（北海道、沖縄）。見出しを置かず横長の札1枚
        var isSolo: Bool { range.count == 1 }
    }

    static let all: [Area] = [
        Area(name: "北海道", english: "Hokkaido", range: 0..<1),
        Area(name: "東北", english: "Tohoku", range: 1..<7),
        Area(name: "関東", english: "Kanto", range: 7..<14),
        Area(name: "中部", english: "Chubu", range: 14..<23, subareas: [
            Subarea(name: "北陸", english: "Hokuriku", prefectures: ["富山県", "石川県", "福井県"]),
            Subarea(name: "甲信越", english: "Koshinetsu", prefectures: ["新潟県", "長野県", "山梨県"]),
            Subarea(name: "東海", english: "Tokai", prefectures: ["岐阜県", "静岡県", "愛知県"]),
        ]),
        Area(name: "近畿", english: "Kinki", range: 23..<30),
        Area(name: "中国", english: "Chugoku", range: 30..<35),
        Area(name: "四国", english: "Shikoku", range: 35..<39),
        Area(name: "九州", english: "Kyushu", range: 39..<46),
        Area(name: "沖縄", english: "Okinawa", range: 46..<47),
    ]

    /// 県の地方。日本の県でなければ nil
    static func area(of prefecture: String) -> Area? {
        guard let index = RegionList.prefectures.firstIndex(of: prefecture) else { return nil }
        return all.first { $0.range.contains(index) }
    }

    /// 「47都道府県」の画面で今見ている地方（跳ぶチップの印）。`tops` は地方の段の上端（窓の中・上が 0）。
    /// **上端が `line`（チップの帯の下＋少し）より上に来た地方のうち、いちばん下の地方**。どれもまだなら最初の地方。
    /// いちばん下まで流したら（`atEnd`）最後の地方（沖縄は短く、上端が線まで上がらないことがある）
    /// `names` は跳ぶチップの並び（地方と「海外」）
    static func current(tops: [String: CGFloat], line: CGFloat, atEnd: Bool,
                        names: [String] = all.map(\.name)) -> String {
        if atEnd, let last = names.last { return last }
        var picked = names.first ?? all[0].name
        for name in names {
            if let y = tops[name], y <= line { picked = name }
        }
        return picked
    }

    /// 県の読み（平仮名・JIS の順・`RegionList.prefectures` と同じ並び）
    static let readings = [
        "ほっかいどう", "あおもりけん", "いわてけん", "みやぎけん", "あきたけん", "やまがたけん", "ふくしまけん",
        "いばらきけん", "とちぎけん", "ぐんまけん", "さいたまけん", "ちばけん", "とうきょうと", "かながわけん",
        "にいがたけん", "とやまけん", "いしかわけん", "ふくいけん", "やまなしけん", "ながのけん", "ぎふけん",
        "しずおかけん", "あいちけん", "みえけん", "しがけん", "きょうとふ", "おおさかふ", "ひょうごけん",
        "ならけん", "わかやまけん", "とっとりけん", "しまねけん", "おかやまけん", "ひろしまけん", "やまぐちけん",
        "とくしまけん", "かがわけん", "えひめけん", "こうちけん", "ふくおかけん", "さがけん", "ながさきけん",
        "くまもとけん", "おおいたけん", "みやざきけん", "かごしまけん", "おきなわけん",
    ]

    static func reading(of prefecture: String) -> String? {
        RegionList.prefectures.firstIndex(of: prefecture).map { readings[$0] }
    }

    /// 英語の県名（「Hokkaido」）。日本の県でなければ nil
    static func englishName(of prefecture: String) -> String? {
        guard let index = RegionList.prefectures.firstIndex(of: prefecture),
              ShareCardMap.englishPrefectures.indices.contains(index) else { return nil }
        return ShareCardMap.englishPrefectures[index]
    }

    /// 画面に出す県の名前（英語の表示では英語名）
    static func displayName(_ prefecture: String) -> String {
        L(prefecture, englishName(of: prefecture) ?? prefecture)
    }

    /// 「都」「府」「県」を落とした名前（「京都府」→「京都」）。北海道はそのまま
    static func shortName(_ prefecture: String) -> String {
        guard prefecture != "北海道", let last = prefecture.last, "都府県".contains(last) else { return prefecture }
        return String(prefecture.dropLast())
    }

    /// 読みの「けん」「ふ」「と」を落とした形（「きょうとふ」→「きょうと」）
    static func shortReading(_ reading: String) -> String {
        for suffix in ["けん", "ふ", "と"] where reading.hasSuffix(suffix) && reading != "ほっかいどう" {
            return String(reading.dropLast(suffix.count))
        }
        return reading
    }
}
