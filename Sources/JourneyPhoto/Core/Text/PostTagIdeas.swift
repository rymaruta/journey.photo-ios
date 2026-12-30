import Foundation

/// 端末の AI が使えない iPhone で出す「タグの候補」（2026-12-30）。題の候補（`PostTitleIdeas`）と同じ材料で作る。
///
/// 前は AI の使える機種だけにタグの候補があり、ほかの人は20個の札から1つずつ選んでいた。
/// 出すのは決まった選択肢（`TagChoices.all`）の語だけ。札に印を付けて先頭に並べるだけで、押すまで入らない
enum PostTagIdeas {

    static let seasons = ["春", "夏", "秋", "冬"]

    /// 1枚の候補（3つまで）。季節、写っている物、時刻の順
    /// - Parameter input: 分類は `PostTitleIdeas.labelConfidence` 以上に絞ってから渡す
    static func tags(_ input: PostSuggest.Input) -> [String] {
        let time = input.takenHour.flatMap { (0...23).contains($0) ? PostSuggest.partOfDay($0) : nil }
        var things = PostTitleIdeas.subjects(input.labels)
        // 夕方の「朝夕の空」だけが夕焼け（朝焼けは選択肢に無い）
        if time == "夕方", input.labels.contains(where: { $0.lowercased() == "sunset_sunrise" }) { things.insert("夕焼け", at: 0) }
        // 名前で分かる場所の種類
        let place = [input.spotName ?? "", input.place]
            .compactMap { $0.split(whereSeparator: { ",、，/（(".contains($0) }).first.map(String.init) }
        for kind in ["神社", "公園"] where place.contains(where: { $0.trimmingCharacters(in: .whitespaces).hasSuffix(kind) }) {
            things.append(kind)
        }
        let known = things.filter(TagChoices.all.contains)
        let season = season(on: input.takenOn, latitude: input.latitude)
        let ideas = [season, known.first, time] + known.dropFirst().map(Optional.some)
        return PostSuggest.choices(ideas.compactMap { $0 })
    }

    /// 撮った日と場所の季節（「秋」）。日が読めなければ nil
    static func season(on day: String?, latitude: Double?) -> String? {
        PostTitleIdeas.month(of: day)
            .flatMap { SpotBodyText.seasonLabel(SpotBodyText.season(ofMonth: $0, latitude: latitude)) }
    }

    /// 1枚の写真の、季節と時刻の分かる材料
    struct Shot: Equatable {
        var takenOn: String?
        var latitude: Double?
        var hour: Int?
    }

    /// そのタグが、並んだ写真全部に合うか。タグは写真全部に付くので、朝から夜まで撮った写真に「朝」を勧めない。
    /// 日や時刻の分からない写真は見ない
    static func fits(_ tag: String, shots: [Shot]) -> Bool {
        if seasons.contains(tag) {
            return shots.allSatisfy { shot in season(on: shot.takenOn, latitude: shot.latitude).map { $0 == tag } ?? true }
        }
        if tag == "朝" || tag == "夜" {
            return shots.allSatisfy { shot in shot.hour.map { PostSuggest.partOfDay($0) == tag } ?? true }
        }
        return true
    }

    /// まとめて付けるボタンの字。付いたら、もう一度押すと外れる
    static func allTitle(count: Int, added: Bool) -> String {
        added ? L("\(count)つとも付けました", "Added all \(count)") : L("\(count)つとも付ける", "Add all \(count)")
    }

    /// 並びの頭の印。端末の AI の候補はきらめき、写真の日時や場所から作った候補は題の候補と同じ場所の印
    static func symbol(fromAI: Bool) -> String { fromAI ? "sparkles" : "mappin.and.ellipse" }
}
