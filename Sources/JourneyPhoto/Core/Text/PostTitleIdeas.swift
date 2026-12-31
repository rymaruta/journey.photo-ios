import Foundation

/// 端末の AI が使えない iPhone で出す「題の候補」（2026-12-19 板「最高の案」の案4・40h）。
///
/// **AI ではない。決まった文の型に、端末の中にある事実だけをはめる。** 費用は0、回数の上限も要らない
/// （`OnDeviceAIQuota` で数えない）。AI が使える機種は今までどおり AI の候補（`PostSuggester`）。
///
/// 材料（`PostSuggest.Input` と同じもの）:
/// - 場所: 結んだ観光スポットの名前、無ければ撮影地の欄の最初の区切り（「高屋神社, 香川県観音寺市」→「高屋神社」）
/// - 時刻: 撮った時（EXIF）から朝、昼、夕方、夜（`PostSuggest.partOfDay`。AI への材料と同じ言い方）
/// - 季節: 撮った日の月と場所の緯度から春夏秋冬（`SpotBodyText.season(ofMonth:latitude:)`）
/// - 写っているもの: Vision の分類のうち、**確からしさ `labelConfidence`（0.6）以上**で、下の表にある語だけ。
///   AI の材料（0.3）より厳しくする——ここは言葉をそのまま題に出すので、自信の低い分類は使わない
///
/// 作り話をしない: 材料に無い語は出さない。材料が足りなければ候補は少なく（0〜3個）、無ければ出さない
///
/// 画面を持たない層に置いてあるので、Linux の `swift test` で確かめられる
enum PostTitleIdeas {

    /// 題に使ってよい分類の確からしさの下限（AI の材料の `PostSuggest.labelConfidence` より厳しい）
    static let labelConfidence: Float = 0.6
    /// 場所の名前の長さの上限（長い撮影地を題に丸ごと入れない）
    static let placeLength = 2...14

    /// Vision の分類の識別子 → 題に入れる日本語。**ここに無い識別子は使わない**（訳の分からない語を出さない）。
    /// 2026-12-19: 識別子の綴りは Apple の分類の一覧で確かめていない。無い識別子は当たらないだけ（害は無い）
    static let words: [String: String] = [
        "mountain": "山", "volcano": "山", "hill": "丘",
        "ocean": "海", "sea": "海", "beach": "浜辺", "coast": "海岸", "shore": "海辺",
        "lake": "湖", "river": "川", "waterfall": "滝", "pond": "池",
        "snow": "雪", "ice": "氷",
        "sky": "空", "cloudy": "雲", "clouds": "雲", "cloud": "雲", "rainbow": "虹",
        "sunset_sunrise": "朝夕の空", "night_sky": "夜空", "starry_sky": "星空", "moon": "月",
        "forest": "森", "flower": "花", "cherry_blossom": "桜", "sakura": "桜", "autumn_leaves": "紅葉",
        "field": "野原", "garden": "庭園",
        "bridge": "橋", "castle": "城", "temple": "寺", "shrine": "神社", "tower": "塔",
        "cityscape": "街並み", "street": "街角", "harbor": "港", "train": "電車",
        "fireworks": "花火", "festival": "祭り",
    ]

    /// 写っているもの（確からしさの下限を通った識別子、確からしい順）を題の語にする。同じ語は1つ
    static func subjects(_ labels: [String]) -> [String] {
        var seen = Set<String>()
        return labels.compactMap { words[$0.lowercased()] }.filter { seen.insert($0).inserted }
    }

    /// 題に入れる場所の名前。観光スポットの名前を先に、無ければ撮影地の最初の区切り（「富士吉田市（山梨県）」は「富士吉田市」）。
    /// 長すぎる名前は使わない
    static func placeName(spotName: String?, place: String) -> String? {
        let candidates = [spotName ?? "", place]
        for raw in candidates {
            let first = (LocationMatch.bracketed(raw)?.name ?? raw).split(whereSeparator: { ",、，/".contains($0) }).first.map(String.init) ?? ""
            let name = first.trimmingCharacters(in: .whitespacesAndNewlines)
            if placeLength.contains(name.count) { return name }
        }
        return nil
    }

    /// 題の候補（最大 `PostSuggest.titleCount` 個）。
    /// - Parameter labels: Vision の分類（**`labelConfidence` 以上**に絞ってから渡す・`PhotoLabel.names`）
    static func titles(_ input: PostSuggest.Input) -> [String] {
        let place = placeName(spotName: input.spotName, place: input.place)
        // 場所の名前に既に入っている語（「高屋神社」の「神社」）は重ねない
        let things = subjects(input.labels).filter { word in place.map { !$0.contains(word) } ?? true }
        let time = input.takenHour.flatMap { (0...23).contains($0) ? PostSuggest.partOfDay($0) : nil }
        let season = month(of: input.takenOn)
            .flatMap { SpotBodyText.seasonLabel(SpotBodyText.season(ofMonth: $0, latitude: input.latitude)) }

        // 題は写真の中身の言葉なので日本語だけ（画面の言語は日本語で固定・`Locale.preferredAppLanguage`）
        var ideas: [String] = []
        if let place {
            if let thing = things.first { ideas.append("\(place)の\(thing)") }
            if let time { ideas.append("\(time)の\(place)") }
            if let season { ideas.append("\(season)の\(place)") }
            if things.count > 1 { ideas.append("\(place)の\(things[1])") }
        } else {
            if let thing = things.first {
                if let time { ideas.append("\(time)の\(thing)") }
                if let season { ideas.append("\(season)の\(thing)") }
            }
            if things.count > 1 { ideas.append("\(things[0])と\(things[1])") }
        }
        // 言葉の決まり（中黒、禁じた言葉、長さ）は AI の候補と同じ整え方を通す
        return PostSuggest.result(titles: ideas, caption: nil, tags: []).titles
    }

    /// 「YYYY-MM-DD」の月。読めなければ nil
    static func month(of day: String?) -> Int? {
        guard let day, day.count >= 7 else { return nil }
        let parts = day.prefix(10).split(separator: "-")
        guard parts.count >= 2, let m = Int(parts[1]), (1...12).contains(m) else { return nil }
        return m
    }

    /// 札の下の1行（板 40h）
    static var note: String {
        L("撮った時刻、場所、写っているものから作った候補です。押すと題に入ります",
          "Ideas from when and where you took it and what's in it. Tap to use one")
    }
}
