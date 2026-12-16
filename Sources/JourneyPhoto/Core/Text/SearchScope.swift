import Foundation

/// 探すの種類チップ（板 11 の「すべて／写真／人／タグ／撮影地」）。
///
/// **いまの検索の中身を種類で絞る**だけで、新しい検索は増やさない。
/// 写真は手元の一覧から（`PhotoQuery`）、人は `/users/search` から——
/// どちらも前から引いていたもので、チップはどちらを出すかと、
/// 写真を**どの欄で**当てるかを決める。
enum SearchScope: String, CaseIterable, Identifiable {
    case all, photos, people, tags, places

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return L("すべて", "All")
        case .photos: return L("写真", "Photos")
        case .people: return L("人", "People")
        case .tags: return L("タグ", "Tags")
        case .places: return L("撮影地", "Places")
        }
    }

    /// 人の結果を出すか。**名前で探している**ときだけ
    var showsPeople: Bool { self == .all || self == .people }
    /// 写真の結果を出すか
    var showsPhotos: Bool { self != .people }
    /// 撮影スポット（公式ガイド）の節を出すか。**すべて・撮影地のときだけ**
    /// （写真・タグで探しているときに「山」で山形県のスポットが並ぶ、を作らない）
    var showsSpots: Bool { self == .all || self == .places }
    /// タグのチップ（「winter 13」）を出すか。
    /// **撮影地では出さない**——押すとタグの語が撮影地の欄に当たり、
    /// チップの枚数（タグを持つ写真の数）と結果が合わなくなる
    var showsTagChips: Bool { self == .all || self == .photos || self == .tags }
    /// 0件の出口（地図で撮影地を探す）へ持っていく語。**タグで探していた語は渡さない**
    /// ——地図は撮影地とスポット名で当てるので、タグの語で絞ると地図まで0件になる。
    /// 代わりに空の語を渡して、地図に前の語が残らないようにする（`TabRouter.openMap`）。
    /// 欄が空のまま（カテゴリだけで）探していた回も空の語になり、地図の語・範囲・カテゴリは外れる
    /// ——探すのカテゴリは地図へ持っていかない
    func mapQuery(for query: String) -> String {
        self == .tags ? "" : query
    }

    /// 検索欄の案内。人を探しているときは人向けに。
    /// 2026-11-15 判断（札 #623）: 文で探せる（「京都 紅葉 夜」→ 京都、秋、夜）と分かる例にした。
    /// 前は「写真を検索（題、説明、タグなど）」で、文を打てることが見て分からなかった。
    /// 2026-12-02 判断（札 #797・案A の模型）: 打つと候補が段に分かれて出る（場所、観光スポット、人）ので、何で探せるかを言う
    var prompt: String {
        switch self {
        case .people: return L("人を検索（名前）", "Search people")
        default: return L("場所、観光スポット、人", "Places, spots, people")
        }
    }

    /// 写真を種類で絞る。
    ///
    /// - 打っていないとき: タグ／撮影地は**その欄を持つ写真**だけ、写真とすべては全部
    /// - 打っているとき: すべて・写真は `PhotoQuery.match`（題・説明・撮影地・カテゴリ・タグ）、
    ///   タグはタグだけ、撮影地は撮影地だけに当てる（撮影地は地図と同じ `MapSearch.matches`）。
    ///   **大文字小文字と全角半角は区別しない**（`PhotoQuery.match` と同じ）
    /// - `texts`: `PhotoQuery.searchTexts` で作っておいた畳んだ字（無ければその場で作る）
    func photos(_ photos: [Photo], query: String, texts: [String: String] = [:]) -> [Photo] {
        guard showsPhotos else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let needle = Self.fold(trimmed)
        // **タグは日英の別名も拾う**（`TagChoices.key`）。チップの枚数は別名を
        // まとめて数える（「冬 13」＝冬1枚＋winter 12枚）のに、押した後は
        // 綴りでしか当てていなかったので、結果が1枚しか出なかった
        let alias = TagChoices.key(trimmed)
        let hasAlias: (Photo) -> Bool = { photo in
            !alias.isEmpty && (photo.tags ?? []).contains { TagChoices.key($0) == alias }
        }
        switch self {
        case .people:
            return []
        case .all, .photos:
            guard !trimmed.isEmpty else { return photos }
            let matched = Set(PhotoQuery.match(photos, query: trimmed, texts: texts).map(\.id))
            return photos.filter { matched.contains($0.id) || hasAlias($0) }
        case .tags:
            return photos.filter { photo in
                let tags = (photo.tags ?? []).map(Self.fold).filter { !$0.isEmpty }
                return needle.isEmpty ? !tags.isEmpty : (tags.contains { $0.contains(needle) } || hasAlias(photo))
            }
        case .places:
            // 撮影地は地図の `MapSearch.matches` と同じ当て方（2026-10-07: 字の部分一致だと
            // 「福岡」が宮城県の「福岡八宮」に、「京都」が「東京都」に当たっていた）
            return photos.filter { photo in
                let place = Self.fold(photo.location ?? "")
                return needle.isEmpty ? !place.isEmpty : MapSearch.matches(photo, needle: needle)
            }
        }
    }

    private static func fold(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
    }
}

/// 探すの「発見」の段（何も打っていない最初の画面・板 11）。
/// 中身の無い段は出さない（押しても空になる段を置かない）。
enum SearchDiscovery {

    enum Section: String, CaseIterable, Identifiable {
        /// `places`: 近くの観光スポットの1行と、場所から探す（札6つと「47都道府県から選ぶ」・札 #797）。
        /// `recentSpots`: 最近見た観光スポット（見たことのある人だけ）。`sights`: 季節で探す（桜、紅葉、雪景色・0件の札は出さない）。
        /// `dayParts`: 時間帯で探す（朝、日中、夕方、夜・0件の札は出さない・2026-12-04）。
        /// `quiz`: 今日の一問（その日の問題が取れた日だけ）。`spots`・`featured`・`seasonal` は みんなの写真の段。
        /// `composition`: 構図のガイド（作例4つと「37種をすべて見る」・頁29 案4）
        case places, recentSpots, sights, dayParts, quiz, spots, featured, seasonal, colors, gear, composition
        var id: String { rawValue }

        /// この段へ飛ぶチップ。チップを持たない段は nil
        var jump: Jump? {
            switch self {
            case .places: return .places
            case .sights: return .seasons
            case .dayParts: return .dayParts
            case .colors: return .colors
            case .gear: return .gear
            case .composition: return .composition
            case .recentSpots, .quiz, .spots, .featured, .seasonal: return nil
            }
        }
    }

    /// 段へ飛ぶチップ（最初の画面の頭の1列・2026-12-04 owner 採用の案「探すのチップ」）。
    /// 押すとその段まで画面が動くだけで、新しい画面は開かない
    enum Jump: String, CaseIterable, Identifiable {
        case places, seasons, dayParts, colors, gear, composition
        var id: String { rawValue }

        var label: String {
            switch self {
            case .places: return L("場所", "Places")
            case .seasons: return L("季節", "Seasons")
            case .dayParts: return L("時間帯", "Time of day")
            case .colors: return L("色", "Colors")
            case .gear: return L("機材", "Gear")
            case .composition: return L("構図", "Composition")
            }
        }

        /// 飛ぶ先の段
        var section: Section {
            switch self {
            case .places: return .places
            case .seasons: return .sights
            case .dayParts: return .dayParts
            case .colors: return .colors
            case .gear: return .gear
            case .composition: return .composition
            }
        }
    }

    /// 出すチップ。**出している段のチップだけ**を段の順に（段が無いのにチップを置くと、押しても何も起きない）
    static func jumps(in sections: [Section]) -> [Jump] {
        sections.compactMap(\.jump)
    }

    /// チップの列の出し方
    enum JumpRow: Equatable {
        /// 出さない（最初の画面でない、または飛ぶ先が1つしかない）
        case hidden
        /// 読み込みの途中。チップの種類の数の薄い骨組み（読み終えてから数を決める。途中でチップの数を変えない）
        case skeleton
        case chips([Jump])
    }

    /// 骨組みのチップの数（チップの種類の数と同じ）
    static let skeletonCount = Jump.allCases.count

    /// チップの列を出すか（2026-12-04 確かめ役の指摘）。
    /// - 読み込みの途中は骨組み（読み終えて段が無いと決まってから外す）
    /// - 読み終えて飛ぶ先が1つ（「場所」だけ）なら列ごと出さない（飛んでも今いる所と同じ）
    static func jumpRow(discovering: Bool, loading: Bool, jumps: [Jump]) -> JumpRow {
        guard discovering else { return .hidden }
        if loading { return .skeleton }
        return jumps.count > 1 ? .chips(jumps) : .hidden
    }

    /// 段の頭がここ（送りの枠の上から）より上に来たら「今見ている段」とする
    static let jumpLine: CGFloat = 24

    /// 今見ている段のチップ（真鍮にする）。
    /// - `tops`: 出している段の頭の位置（送りの枠の上からの距離・上へ出ると負）
    /// - 頭にいる間（`scrolled` が false）はどれも塗らない
    /// - いちばん下まで送ったら最後の段（短い段は頭が線まで上がらないので）
    /// - 今見ている段がチップを持たない段（今日の一問など）なら、どれも塗らない
    static func current(tops: [Section: CGFloat], scrolled: Bool, atBottom: Bool) -> Jump? {
        guard scrolled else { return nil }
        let shown = order.filter { tops[$0] != nil }
        if atBottom { return shown.last?.jump }
        return shown.last { (tops[$0] ?? .infinity) <= jumpLine }?.jump
    }

    /// 段の順。`CaseIterable` の並びに頼らず、ここに書いておく。
    ///
    /// 2026-12-02 判断（札 #797・案A「場所から探す」・owner「案Aいいかも」）: 近くの観光スポット（1行）→ 場所から探す →
    /// 最近見た観光スポット → 季節で探す → 今日の一問 → みんなの写真（人気の撮影地、おすすめ、いまの季節の写真）→ 色 → 機材。
    /// 「近く」は1行で場所を取らず、旅の途中に使う回数が多いので頭。最近見た所は欄を押した後の候補にも出るので、場所の後で足りる。
    /// 前（2026-11-12）は 撮影スポット（地方 → 県の段）→ 今日の一問 → 人気の撮影地 → おすすめ → いまの季節 → 季節と時間帯 → 色 → 機材。
    /// 2026-12-04 判断（owner 採用の案「探すのチップ」）: 時間帯で探す（朝、日中、夕方、夜）を季節で探すの次に置いた。
    /// 前は季節で探すの下に時間帯のチップ（朝、夕方、夜）の1行があった。字を打たずに時間帯で探す道は残したまま、段に分けてチップから飛べるようにした
    /// 2026-12-16 判断（頁29 案4・owner「4,5も欲しいね」）: 最後に構図のガイドを置いた（作例はアプリの中にあり、いつも出せる）
    static let order: [Section] = [.places, .recentSpots, .sights, .dayParts, .quiz, .spots, .featured, .seasonal, .colors, .gear,
                                   .composition]

    static func sections(present: Set<Section>) -> [Section] {
        order.filter { present.contains($0) }
    }

    /// 「おすすめ · [カテゴリ名]」に出す塊。**ホームと同じ規則**
    /// （`FeaturedGroups`——owner が選んだ公開写真、多い塊が先）の先頭の1つ。
    /// 探すは段を1つだけ置く（ホームはカテゴリごとに並べている）
    static func featured(in photos: [Photo]) -> FeaturedGroups.Group? {
        FeaturedGroups.groups(from: photos).first
    }

    /// 「いまの季節の写真」の格子に出す枚数。**3列で1段**（板 11）。
    /// 続きは「すべて →」の先
    static let seasonalPreview = 3
}
