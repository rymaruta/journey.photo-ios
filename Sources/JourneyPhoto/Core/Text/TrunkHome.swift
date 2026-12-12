import Foundation

// 旅のトランクの最初の画面の並び・言葉。画面を持たない層（Linux でテストできる）。画面は `TrunkView`。
//
// 2026-12-12 判断（案1「集める棚と飾る棚」・owner が選んだ。デザインの板の頁19）: 前は状態で替わる大きいボタン1つと、
// 状態で並びが入れ替わる4つのカード（札 #711）で、押せる所が10か所、強さがみな同じだった（owner「どこに何があるかわからん」）。
// **入口を「集める」「飾る」の2つの棚に分け、6つの置き場をいつも同じにする。** やることがある所にだけ真鍮の数を付ける

/// 最初の画面のカード（6つ。置き場は状態で変えない）
enum TrunkHomeTile: String, Equatable, CaseIterable {
    case gacha, parts, tags, stick, open, models
}

/// カードを並べる2つの棚
enum TrunkHomeShelf: Equatable, CaseIterable {
    /// 集める: カプセル・部品箱・手荷物タグ
    case collect
    /// 飾る: ラベルを貼る・ふたを開ける・トランクの型
    case decorate
}

/// 最初の画面の見え方（テストと画面写真の見本で同じ名前を使う）
enum TrunkHomeScreen: Equatable {
    /// 読み込み中（形は同じで灰の骨格）
    case loading
    /// 圏外。前に読んだトランクが手元にあれば `saved`（薄く出して上にお知らせ）、無ければ今までどおりの「電波がありません」
    case offline(saved: Bool)
    /// まだ何も届いていない（初めて開いた人）
    case first
    /// 貼っていないラベルがある
    case labels
    /// ラベルは0、硬貨がある
    case coins
    /// ラベルも硬貨も0
    case none
    /// 部品が全部そろった（ラベルは0・札 #763）
    case complete
}

enum TrunkHome {

    // MARK: 棚とカード

    /// 棚に置くカード。**並びは状態で変えない**（手荷物タグはサーバーが選びに対応している間だけ・今までと同じ条件）
    static func tiles(_ shelf: TrunkHomeShelf, showsTags: Bool) -> [TrunkHomeTile] {
        switch shelf {
        case .collect: return [.gacha, .parts, .tags].filter { showsTags || $0 != .tags }
        case .decorate: return [.stick, .open, .models]
        }
    }

    static func shelfTitle(_ shelf: TrunkHomeShelf) -> String {
        switch shelf {
        case .collect: return L("集める", "Collect")
        case .decorate: return L("飾る", "Decorate")
        }
    }

    /// カードの真鍮の数（やることがある所だけ。無ければ nil）。
    /// 貼っていないラベル →「ラベルを貼る」、硬貨 →「カプセル」（部品が全部そろって機械を止めたあとは出さない・札 #763）
    static func badge(_ tile: TrunkHomeTile, state: TrunkState) -> Int? {
        switch tile {
        case .stick: return state.pocket.isEmpty ? nil : state.pocket.count
        case .gacha:
            guard state.coins > 0, !TrunkPartsBoxText.allCollected(state.ownedParts) else { return nil }
            return state.coins
        case .parts, .tags, .open, .models: return nil
        }
    }

    /// UI テストが探す目印。今までの入口の目印をそのまま使う
    static func identifier(_ tile: TrunkHomeTile) -> String {
        switch tile {
        case .gacha: return "trunk.gacha.open"
        case .parts: return "trunk.partsBox"
        case .tags: return "trunk.tags.open"
        case .stick: return "trunk.stick.open"
        case .open: return "trunk.open"
        case .models: return "trunk.models"
        }
    }

    static func tileTitle(_ tile: TrunkHomeTile) -> String {
        switch tile {
        case .gacha: return L("カプセル", "Capsules")
        case .parts: return L("部品箱", "Parts box")
        case .tags: return TrunkTagText.title
        case .stick: return L("ラベルを貼る", "Stick labels")
        case .open: return L("ふたを開ける", "Open the lid")
        case .models: return L("トランクの型", "Trunk style")
        }
    }

    /// カードの2行目（数は等幅の数字で出す。3列に収まる短さにする）
    static func tileValue(_ tile: TrunkHomeTile, state: TrunkState) -> String {
        switch tile {
        case .gacha: return L("硬貨\(state.coins)枚", Plural.count(state.coins, "coin"))
        case .parts:
            let c = TrunkPartsBoxText.collected(state.ownedParts)
            return "\(c.owned) / \(c.total)"
        case .tags:
            let posts = state.posts ?? 0
            let shown = TrunkLooks.tags(stuck: state.stuck, posts: posts, picks: state.tagPicks).count
            return TrunkTagText.rowValue(shown: shown, open: TrunkAging.tagCount(posts: posts))
        case .stick:
            let counter = TrunkText.pocketCounter(count: state.pocket.count, limit: state.limit)
            return L("手持ち \(counter)", "\(counter) in pocket")
        case .open: return L("メダルと乗車券", "Medals and tickets")
        case .models: return TrunkText.info(state.effectiveModel).name
        }
    }

    /// 読み上げの値（2026-12-12 判断: 「21 / 108」を「21 スラッシュ 108」と読ませない。板の模型の aria と同じ言い方）
    static func tileSpokenValue(_ tile: TrunkHomeTile, state: TrunkState) -> String {
        switch tile {
        case .parts:
            let c = TrunkPartsBoxText.collected(state.ownedParts)
            return L("\(c.total)個中\(c.owned)個", "\(c.owned) of \(c.total)")
        case .stick:
            let count = state.pocket.count, limit = max(1, state.limit)
            return L("手持ち \(limit)枚中\(count)枚", "\(count) of \(limit) in pocket")
        case .tags:
            let posts = state.posts ?? 0
            let open = TrunkAging.tagCount(posts: posts)
            guard open > 0 else { return tileValue(tile, state: state) }
            let shown = TrunkLooks.tags(stuck: state.stuck, posts: posts, picks: state.tagPicks).count
            return L("\(open)枚中\(shown)枚", "\(shown) of \(open) tags")
        case .gacha, .open, .models:
            return tileValue(tile, state: state)
        }
    }

    // MARK: 状態

    /// 最初の画面の見え方を決める
    /// - Parameters:
    ///   - loading: まだ読めていない（`TrunkViewModel.phase == .loading`）
    ///   - offline: 読めずに圏外（`phase == .offline`）
    ///   - showingSaved: 圏外で、前に読んだトランクを出している
    static func screen(loading: Bool, offline: Bool, showingSaved: Bool, state: TrunkState?) -> TrunkHomeScreen {
        if showingSaved { return .offline(saved: true) }
        if offline { return .offline(saved: false) }
        guard !loading, let state else { return .loading }
        if state.pocket.isEmpty && state.stuck.isEmpty { return .first }
        if !state.pocket.isEmpty { return .labels }
        if TrunkPartsBoxText.allCollected(state.ownedParts) { return .complete }
        return state.coins > 0 ? .coins : .none
    }

    // MARK: 初めての人

    /// まだ何も届いていない人に、数の行の代わりに出すボタン（初めの一歩は投稿。硬貨とラベルは投稿のお礼で届く）
    static var postTitle: String { L("写真を投稿する", "Post a photo") }
    static let postIdentifier = "trunk.emptyPost"

    // MARK: 回して見る

    static var spinTitle: String { L("回して見る", "Turn it") }
    static var spinLabel: String { L("トランクを回して見る", "Pick up and turn your trunk") }

    /// 「回して見る」の見た目の高さ（丸い面）と、当たりを上下へ広げる余白（片側）。
    ///
    /// 2026-11-23 判断（1.2.0 の統合・Mac run 1765 の `testCapturesTrunkHomeStates`）: 前は 32 ＋ 6 × 2 で当たりがちょうど 44 だった。
    /// トランクの絵の右下に重ねて置くので位置が端数になり、画面の上で測ると 43.99999999999994 と 44 を割った。
    /// **当たりは 44 ちょうどにせず、端数で割れない分（片側 1）を足して 46 にする**。見た目の面は 32 のまま
    static let spinChipFace: Double = 32
    static let spinChipTapInset: Double = 7
    /// 当たりの高さ（面の高さ ＋ 上下の余白）
    static var spinChipTapHeight: Double { spinChipFace + spinChipTapInset * 2 }

    /// 初めて開いたときだけ揺らして光らせた印（**端末に1回だけ**・人ごとではない。退会で消す物を増やさない）
    static let introKey = "trunk.homeIntroShown"

    /// 揺らすか。揺らす時は印を付けて true（2回目からは false）
    static func takeIntro(_ defaults: UserDefaults = .standard) -> Bool {
        guard !defaults.bool(forKey: introKey) else { return false }
        defaults.set(true, forKey: introKey)
        return true
    }

    // MARK: 数の行・空

    /// 数の行（トランクの下の1行。「10枚のラベル ›」は押すと貼ったラベルの一覧）。数のあとに続ける言葉
    /// 2026-12-12 判断（細かい所を整える）: 数に合わせて言葉を変える。「10つの国と地域」「1 labels」を出さない
    /// （「つ」で数えるのは9まで。10からは「10の国と地域」）
    static func stuckCaption(_ count: Int) -> String { L("枚のラベル", count == 1 ? "label" : "labels") }
    static func countriesCaption(_ count: Int) -> String {
        L((1...9).contains(count) ? "つの国と地域" : "の国と地域", count == 1 ? "country or region" : "countries & regions")
    }
    static var sinceCaption: String { L("年から", "onward") }

    /// 数の行に並べるもの。国と地域が0、年が分からない（日付の無いラベルだけ）ときは、その項目を出さない
    /// （「0の国と地域」「—年から」を並べない。貼ったラベルの数は一覧への入口なので、0でも出す）
    static func summaryShowsCountries(_ stats: TrunkText.Stats) -> Bool { stats.countries > 0 }
    static func summaryShowsSince(_ stats: TrunkText.Stats) -> Bool { stats.sinceYear != nil }

    static var firstNote: String {
        L("写真を投稿すると、お礼に旅のラベルが1枚届きます。届いたラベルをトランクに貼っていきましょう。",
          "Each photo you post brings a travel label as thanks. Stick them on your trunk.")
    }

    // MARK: 圏外

    static var offlineSavedNote: String {
        L("電波がありません。前に見たときのトランクです。", "No signal. This is your trunk as you last saw it.")
    }

    static var offlineRetry: String { L("もう一度", "Retry") }

    /// 電波が戻ったときに読み直すか（2026-11-23 判断・札 #711）。圏外で前に読んだトランクを出している、または
    /// 「電波がありません」を出しているときだけ（読めている画面は読み直さない。書き込みの途中を上書きしない）
    static func reloadsWhenBack(offline: Bool, showingSaved: Bool, phaseOffline: Bool) -> Bool {
        !offline && (showingSaved || phaseOffline)
    }

    /// 「もう一度」を押しても読めなかった
    static var stillOffline: String { L("まだ電波がありません", "Still no signal") }
}
