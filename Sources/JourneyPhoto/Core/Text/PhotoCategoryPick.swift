import Foundation

/// 写真の分類の1つ（Vision の識別子と確からしさ・`PostSuggester.readings`）
struct PhotoLabel: Equatable, Sendable {
    let name: String
    let confidence: Float

    /// `minimum` 以上の識別子を、確からしい順に `PostSuggest.labelCount` 個まで
    static func names(_ labels: [PhotoLabel], minimum: Float) -> [String] {
        labels.filter { $0.confidence >= minimum }.prefix(PostSuggest.labelCount).map(\.name)
    }
}

/// 投稿のカテゴリを、写真の分類から1つ選ぶ（2026-12-30）。**迷ったら選ばない。**
///
/// - 1枚: 確からしさ `minimum` 以上の種類がちょうど1つで、ほかの種類が `rival` 以上で見えていないときだけ
/// - 何枚か: 全部の写真が同じ種類のときだけ（カテゴリは投稿の写真全部に付く。`UploadViewModel.fillCategory`）
///
/// 識別子の綴りは Apple の分類の一覧で確かめていない（`PostTitleIdeas.words` と同じ）。無い識別子は当たらないだけ
enum PhotoCategoryPick {

    static let minimum: Float = 0.6
    static let rival: Float = 0.3

    /// Vision の識別子 → `CategoryChoices.all` の語。空、木、水、屋外のように、どの種類の写真にも写る物は入れない
    static let categories: [String: String] = [
        "mountain": "風景", "volcano": "風景", "hill": "風景", "cliff": "風景", "canyon": "風景", "desert": "風景",
        "ocean": "風景", "beach": "風景", "coast": "風景", "lake": "風景", "waterfall": "風景",
        "sunset_sunrise": "風景", "night_sky": "風景", "rainbow": "風景",
        "building": "建築", "castle": "建築", "temple": "建築", "shrine": "建築", "pagoda": "建築", "church": "建築",
        "tower": "建築", "skyscraper": "建築", "bridge": "建築", "house": "建築",
        "flower": "自然", "blossom": "自然", "cherry_blossom": "自然", "autumn_leaves": "自然", "forest": "自然",
        "mushroom": "自然", "moss": "自然",
        "street": "街", "cityscape": "街", "crosswalk": "街", "alley": "街",
        "people": "人物", "adult": "人物", "child": "人物", "baby": "人物", "crowd": "人物", "portrait": "人物",
        "animal": "動物", "mammal": "動物", "dog": "動物", "cat": "動物", "bird": "動物", "fish": "動物", "insect": "動物",
        "food": "食べ物", "dessert": "食べ物", "meal": "食べ物", "drink": "食べ物", "fruit": "食べ物", "bread": "食べ物",
    ]

    static func category(_ labels: [PhotoLabel]) -> String? {
        var best: [String: Float] = [:]
        for label in labels where label.confidence >= rival {
            guard let category = categories[label.name.lowercased()] else { continue }
            best[category] = max(best[category] ?? 0, label.confidence)
        }
        guard best.count == 1, let only = best.first, only.value >= minimum else { return nil }
        return only.key
    }
}
