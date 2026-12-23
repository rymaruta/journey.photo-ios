import Foundation

/// バッジ（メダル）の台帳。名前・段・絵の名前・金属・棚の並び（第1段階・2026-10-09）。
///
/// デザインの正はアーティファクト「journey.photo iOS」の 06 バッジ・Pro（板 61〜71）。
/// 絵は `medal-<key>-<tier>`（段は 1 銅・2 銀・3 金・4 虹。読み方は `MedalArt`）。初期ユーザーは段が無い。
/// 2026-12-22 判断: 段を「銅・銀・白金」から「銅・銀・金・虹」の4段にし、12種を足した。名前と単位は Web の
/// `lib/data/badges.ts` の `BADGE_NAMES` と `lib/data/badgeShelf.ts` の `UNITS` にそろえる。段の線はサーバーだけが持つ
///
/// **知らない鍵は出さない。** サーバーが先に新しいバッジを足しても、絵の無いものを
/// 空の丸で出すより、出さない方がまし（お知らせの種類と同じ判断）。
///
/// ## Pro 限定（第2段階・2026-10-09）
///
/// - `supporter`（サポーター章・羅針盤）・`supporterYear`（続けた年のメダル。段 1/2/3 ＝ 1年目/2年目/3年目）
/// - 季節の章は**年ごとの鍵** `pro<Spring|Summer|Autumn|Winter><西暦>`（例 `proAutumn2026`）。
///   サーバーの `badgeKeys.ts` と同じ形。**絵のある年だけ**出す（`ProChapters.artYears`）
/// - 縁と裏は真鍮。名前の横では円の 91%（季節の章）
/// - 機能の章（暁・圏外。構図は 2026-10-18 に外した）は第3段階で配る。鍵はまだ無いので、PRO 限定の段の「まだ」の絵だけ
///
/// 画面に依らない計算だけを持つ（Linux の模型でもテストできるように）。
enum BadgeCatalog {

    /// バッジの種類1つ
    struct Kind: Equatable {
        let key: String
        let ja: String
        let en: String
        /// いちばん上の段（最初の一枚・初期ユーザーは 1）
        let maxTier: Int
        /// 棚の「あと◯で次」の単位（無ければ数だけ）
        let unitJa: String
        let unitEn: String
        /// 後から取れない（初期ユーザー）。**持っていない人の棚には出さない**
        let closed: Bool

        var name: String { L(ja, en) }
    }

    /// 持っているバッジの並び（名前の横の画面・トランク）。棚は `ShelfSection` で3つに分ける
    static let kinds: [Kind] = [
        Kind(key: "earlyUser", ja: "初期ユーザー", en: "Early member", maxTier: 1, unitJa: "", unitEn: "", closed: true),
        Kind(key: "first", ja: "最初の一枚", en: "First photo", maxTier: 1, unitJa: "枚", unitEn: "photo", closed: false),
        Kind(key: "photos", ja: "投稿した写真", en: "Photos posted", maxTier: 4, unitJa: "枚", unitEn: "photo", closed: false),
        Kind(key: "spots", ja: "撮った観光スポット", en: "Spots photographed", maxTier: 4, unitJa: "か所", unitEn: "place", closed: false),
        Kind(key: "books", ja: "旅の一冊", en: "Travel books", maxTier: 4, unitJa: "冊", unitEn: "book", closed: false),
        Kind(key: "wish", ja: "行けた場所", en: "Wish fulfilled", maxTier: 4, unitJa: "か所", unitEn: "", closed: false),
        Kind(key: "morning", ja: "朝の光", en: "Morning light", maxTier: 4, unitJa: "枚", unitEn: "photo", closed: false),
        Kind(key: "evening", ja: "夕方の光", en: "Evening light", maxTier: 4, unitJa: "枚", unitEn: "photo", closed: false),
        Kind(key: "night", ja: "夜の光", en: "Night light", maxTier: 4, unitJa: "枚", unitEn: "photo", closed: false),
        // 数えるのは季節の数（線は 2・3・4・12。4つそろった年が1年で4、3年で12）
        Kind(key: "seasons", ja: "四季", en: "Four seasons", maxTier: 4, unitJa: "つの季節", unitEn: "season", closed: false),
        Kind(key: "months", ja: "十二か月", en: "Twelve months", maxTier: 4, unitJa: "か月", unitEn: "month", closed: false),
        Kind(key: "place", ja: "同じ場所の四季", en: "One place, four seasons", maxTier: 4, unitJa: "か所", unitEn: "place", closed: false),
        Kind(key: "prefectures", ja: "都道府県", en: "Prefectures", maxTier: 4, unitJa: "か所", unitEn: "prefecture", closed: false),
        Kind(key: "countries", ja: "国と地域", en: "Countries", maxTier: 4, unitJa: "か所", unitEn: "", closed: false),
        Kind(key: "ends", ja: "本土の四つの端", en: "Four ends of Japan", maxTier: 4, unitJa: "か所", unitEn: "place", closed: false),
        Kind(key: "mountain", ja: "山", en: "Mountains", maxTier: 4, unitJa: "か所", unitEn: "place", closed: false),
        Kind(key: "coast", ja: "海辺", en: "Coasts", maxTier: 4, unitJa: "か所", unitEn: "place", closed: false),
        Kind(key: "water", ja: "滝と湖", en: "Falls and lakes", maxTier: 4, unitJa: "か所", unitEn: "place", closed: false),
        Kind(key: "island", ja: "島", en: "Islands", maxTier: 4, unitJa: "か所", unitEn: "place", closed: false),
        Kind(key: "castle", ja: "城", en: "Castles", maxTier: 4, unitJa: "か所", unitEn: "place", closed: false),
        Kind(key: "shrine", ja: "寺と神社", en: "Temples and shrines", maxTier: 4, unitJa: "か所", unitEn: "place", closed: false),
        // Pro 限定（第2段階）。**後から取れない扱い**（持っていない人の棚には出さない）
        Kind(key: "supporter", ja: "サポーター", en: "Supporter", maxTier: 1, unitJa: "", unitEn: "", closed: true),
        // 進み具合の数は Pro を続けた**月数**（線は 12・24・36）。単位が無いと「あと7で次」が
        // 何の数か読めない——Web（`badgeShelf.ts` の `UNITS`）と同じく「か月」を付ける（2026-10-11）
        Kind(key: "supporterYear", ja: "続けた年", en: "Years of support", maxTier: 3, unitJa: "か月", unitEn: "month", closed: true),
    ]

    /// 4段にしたときに足した12種。これを数えない古いサーバーでは、持っていないものを棚に並べない
    /// （進み具合が分からず、撮っても増えない）
    static let addedWithFourTiers: Set<String> = ["photos", "spots", "evening", "months", "place", "ends",
                                                  "mountain", "coast", "water", "island", "castle", "shrine"]

    /// Pro 限定の決まった鍵
    static let proKeys: Set<String> = ["supporter", "supporterYear"]

    static func kind(_ key: String) -> Kind? { kinds.first { $0.key == key } }

    /// 絵のあるバッジか（決まった鍵か、絵のある年の季節の章）
    static func isKnown(_ key: String) -> Bool {
        if kind(key) != nil { return true }
        guard let chapter = ProChapters.parse(key) else { return false }
        return ProChapters.hasArt(chapter)
    }

    /// Pro 限定のバッジか（縁と裏が真鍮・名前の横の画面の「PRO 限定」）
    static func isPro(_ key: String) -> Bool { proKeys.contains(key) || ProChapters.parse(key) != nil }

    /// 画面に出す名前（「朝の光」「秋 2026」）。知らない鍵は鍵のまま（出す前に `isKnown` で落とす）
    static func name(_ key: String) -> String {
        if let chapter = ProChapters.parse(key) { return chapter.shortName }
        return kind(key)?.name ?? key
    }

    /// 段の呼び名（1 銅・2 銀・3 金・4 虹）
    static func tierWord(_ tier: Int) -> String {
        switch tier {
        case ...1: return L("銅", "Bronze")
        case 2: return L("銀", "Silver")
        case 3: return L("金", "Gold")
        default: return L("虹", "Rainbow")
        }
    }

    /// その鍵の段の呼び名。続けた年のメダルは「1年目」、ほかは金属
    static func tierWord(_ key: String, _ tier: Int) -> String {
        key == "supporterYear" ? SupporterText.yearLabel(clampedTier(key, tier)) : tierWord(clampedTier(key, tier))
    }

    /// 段を台帳の範囲に収める（サーバーが上の段を先に足しても絵の無い名前を引かない）
    static func clampedTier(_ key: String, _ tier: Int) -> Int {
        min(max(1, tier), kind(key)?.maxTier ?? 1)
    }

    /// 段のあるバッジか（読み上げ・お知らせに段の名前を付けるか）
    static func hasTiers(_ key: String) -> Bool { (kind(key)?.maxTier ?? 1) > 1 }

    /// 読み上げ・お知らせに使う名前（「都道府県 銀」「続けた年 1年目」「秋 2026」）。段の無いものは名前だけ
    /// 季節のメダルにだけ添える説明（「2026年の秋（9〜11月）を Pro で過ごした」）。ほかは nil
    static func seasonNote(_ key: String) -> String? { ProChapters.parse(key)?.note }

    static func fullName(_ key: String, tier: Int) -> String {
        if let chapter = ProChapters.parse(key) { return chapter.fullName }
        return hasTiers(key) ? "\(name(key))\u{2002}\(tierWord(key, tier))" : name(key)
    }

    /// 名前の横のバッジの読み上げ（「名前の横のバッジ: 都道府県 銀」）
    static func nameSideLabel(_ badge: EarnedBadge) -> String {
        let name = fullName(badge.key, tier: badge.tier)
        return L("名前の横のバッジ: \(name)", "Badge: \(name)")
    }

    // MARK: - 絵の名前

    private static func baseImage(_ key: String, _ tier: Int) -> String {
        if let chapter = ProChapters.parse(key) { return chapter.imageBase }
        switch key {
        case "earlyUser": return "medal-earlyUser"
        case "supporter": return "medal-supporter"
        case "supporterYear": return SupporterText.yearImage(clampedTier(key, tier))
        default: return "medal-\(key)-\(clampedTier(key, tier))"
        }
    }

    /// 大（780px・Pro の章 600px・サポーター 520px）。棚・手に取って回す画面の表
    static func largeImage(_ key: String, tier: Int) -> String { baseImage(key, tier) }

    /// 名前の横（`NameBadgeImage`）の絵。**大きい絵をそのまま縮める**（案 C・2026-10-09 owner
    /// 「そのままがいい」）。文字の帯を省いた小さい絵（`-s`）は使わない
    static func nameSideImage(_ key: String, tier: Int) -> String { largeImage(key, tier: tier) }

    // MARK: - 金属（手に取って回す画面の裏と縁）

    enum Metal: String, CaseIterable {
        case bronze, silver, gold, rainbow, brass

        var reverseImage: String { "reverse-\(rawValue)" }
        var edgeImage: String { "edge-\(rawValue)" }
    }

    /// 段ごとの金属。初期ユーザー・サポーター・続けた年・Pro の章は真鍮
    static func metal(_ key: String, tier: Int) -> Metal {
        if key == "earlyUser" || isPro(key) { return .brass }
        switch clampedTier(key, tier) {
        case 1: return .bronze
        case 2: return .silver
        case 3: return .gold
        default: return .rainbow
        }
    }

    /// 表の絵のうち、硬貨の円が占める割合（直径）。素材の README の値。
    /// 無料のメダル・サポーター・続けた年は画像の 98.4%、初期ユーザーは後光の余白があるので 71.5%、
    /// Pro の章は 91%。
    ///
    /// **大きい絵（名前の横・棚・手に取って回す画面が使う絵）を測って確かめた**（2026-10-09）:
    /// 円の縁（不透明が切れるところ）は 無料のメダル 98.2%・サポーター／続けた年 98.1%・
    /// Pro の章 91.2%・初期ユーザー 71.0%（その外は後光で、絵の 94% まで薄く広がる）。
    /// 小さい絵（`-s`）も同じ割合で描かれているので、名前の横を大きい絵に替えても値は変わらない
    static func discRatio(_ key: String) -> Double {
        if key == "earlyUser" { return 0.715 }
        if ProChapters.parse(key) != nil { return ProChapters.discRatio }
        return 0.984
    }

    // MARK: - 棚

    /// 棚の1枚
    struct ShelfItem: Equatable, Identifiable {
        let key: String
        /// 絵に使う段（持っていなければ 1 の絵を暗くして出す）
        let tier: Int
        let earned: EarnedBadge?
        /// 「あと◯枚で虹」（人の棚・進み具合の無いときは nil）
        let progress: String?

        var id: String { key }
        var isEarned: Bool { earned != nil }
    }

    /// 棚の並び。
    ///
    /// - 自分の棚（`progress` あり）: 持っているもの＋まだのもの（暗く）。
    ///   後から取れないもの（初期ユーザー）は持っているときだけ。足した12種は、サーバーが数えているときだけ
    /// - 人の棚（`progress` が nil）: **持っているものだけ**。進み具合は出さない
    static func shelf(badges: BadgeSet, progress: [String: BadgeProgress]?) -> [ShelfItem] {
        let fixed: [ShelfItem] = kinds.compactMap { kind in
            let earned = badges[kind.key]
            guard earned != nil || (progress != nil && !kind.closed && isCounted(kind.key, progress ?? [:])) else { return nil }
            let tier = earned.map { clampedTier(kind.key, $0.tier) } ?? 1
            let text = progress.flatMap { map in
                progressText(kind.key, progress: map[kind.key], earned: earned != nil)
            }
            return ShelfItem(key: kind.key, tier: tier, earned: earned, progress: text)
        }
        // 季節の章は持っているものだけ（後から取れない）。年 → 春夏秋冬の順
        let chapters = ProChapters.owned(badges).map {
            ShelfItem(key: $0.key, tier: 1, earned: $0, progress: nil)
        }
        return fixed + chapters
    }

    /// サーバーがそのバッジを数えているか（足した12種を知らない古いサーバーかどうか）
    private static func isCounted(_ key: String, _ progress: [String: BadgeProgress]) -> Bool {
        !addedWithFourTiers.contains(key) || progress[key] != nil
    }

    /// 棚の3つの分け方（2026-12-22 owner・Web の `SHELF_SECTIONS` と同じ）
    enum ShelfSection: String, CaseIterable, Identifiable {
        case trips, light, places

        var id: String { rawValue }

        var title: String {
            switch self {
            case .trips: return L("投稿と旅", "Posts and trips")
            case .light: return L("光と季節", "Light and seasons")
            case .places: return L("行った場所", "Places")
            }
        }

        var keys: [String] {
            switch self {
            case .trips: return ["first", "photos", "spots", "books", "wish", "earlyUser", "supporter", "supporterYear"]
            case .light: return ["morning", "evening", "night", "seasons", "months", "place"]
            case .places: return ["prefectures", "countries", "ends", "mountain", "coast", "water", "island", "castle", "shrine"]
            }
        }
    }

    /// 棚を3つに分ける。並びは `ShelfSection.keys` の順、季節の章は「光と季節」の後ろ。空の分け目は出さない
    static func sections(_ items: [ShelfItem]) -> [(section: ShelfSection, items: [ShelfItem])] {
        let placed = Set(ShelfSection.allCases.flatMap(\.keys))
        return ShelfSection.allCases.compactMap { section in
            var rows = section.keys.compactMap { key in items.first { $0.key == key } }
            if section == .light { rows += items.filter { !placed.contains($0.key) } }
            return rows.isEmpty ? nil : (section, rows)
        }
    }

    /// 棚の数（「4 / 6」）。持っている数と、並ぶ数
    static func shelfCount(_ items: [ShelfItem]) -> (earned: Int, total: Int) {
        (items.filter(\.isEarned).count, items.count)
    }

    /// 次の段まであといくつか（「あと72枚」）。線に届いていて数え直しを待っている間は「まもなく」。
    /// 上の段が無い・数が分からないときは nil
    static func remaining(_ key: String, progress: BadgeProgress?) -> String? {
        guard let kind = kind(key), let progress, let next = progress.next else { return nil }
        let left = next - progress.count
        guard left > 0 else { return L("まもなく", "Soon") }
        return L("あと\(left)\(kind.unitJa)", "\(left) more\(enUnit(kind, left))")
    }

    private static func enUnit(_ kind: Kind, _ n: Int) -> String {
        kind.unitEn.isEmpty ? "" : " " + (n == 1 ? kind.unitEn : kind.unitEn + "s")
    }

    /// 棚の1枚の下の行。Web の `progressText` と同じ文:
    ///
    /// - 持っていて上の段が無い → 達成
    /// - 持っていて次がある → あと272枚で虹（続けた年は金属の段ではないので「で次」）
    /// - まだ持っていない → あと5枚
    /// - 進み具合が無い（読めなかった） → 段の無いものだけ達成、ほかは何も出さない
    static func progressText(_ key: String, progress: BadgeProgress?, earned: Bool) -> String? {
        guard let kind = kind(key) else { return nil }
        if earned, progress?.next == nil || (progress?.tier ?? 0) >= kind.maxTier {
            // 進み具合が無くても、上の段の無いもの（最初の一枚・初期ユーザー）は達成と言える
            if progress == nil && kind.maxTier > 1 { return nil }
            return L("達成", "Complete")
        }
        guard let progress, let next = progress.next else { return nil }
        let left = next - progress.count
        guard left > 0 else { return L("まもなく次の段", "Next tier soon") }
        guard earned else { return L("あと\(left)\(kind.unitJa)", "\(left) more\(enUnit(kind, left)) to earn") }
        guard kind.maxTier == 4 else { return L("あと\(left)\(kind.unitJa)で次", "\(left) more\(enUnit(kind, left)) to next") }
        let word = tierWord(progress.tier + 1)
        return L("あと\(left)\(kind.unitJa)で\(word)", "\(left) more\(enUnit(kind, left)) for \(word)")
    }

    /// 名前の横の画面に並べる、持っているバッジ（台帳の順・知らない鍵は落とす）
    static func owned(_ badges: BadgeSet) -> [EarnedBadge] {
        kinds.compactMap { badges[$0.key] } + ProChapters.owned(badges)
    }

    // MARK: - 日付（裏に刻む）

    /// 受け取った日（「2026.10.09」）。読めなければ nil
    static func awardDate(_ iso: String?, timeZone: TimeZone = .current) -> String? {
        guard let iso, let date = parse(iso) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        guard let y = c.year, let m = c.month, let d = c.day else { return nil }
        return String(format: "%04d.%02d.%02d", y, m, d)
    }

    /// 時刻（`ServerDate`）か、日付だけ（「2026-10-09」・UTC の 0 時）
    private static func parse(_ iso: String) -> Date? {
        ServerDate.parse(iso) ?? dayOnly.withLock { $0.date(from: iso) }
    }

    /// 日付だけの読み手は一度だけ作る（2026-12-10 判断: 前は呼ぶたびに3つ作っていた）
    private static let dayOnly: Locked<ISO8601DateFormatter> = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        return Locked(formatter)
    }()
}

/// 名前の横のバッジの大きさ（板 BadgePicker・MyPage）。
///
/// **バッジの円の部分を、公式の封印（`VerifiedBadge`）と同じ見た目の大きさにそろえる**
/// ——明朝 26 の名前で円が 22pt。名前の字の大きさに比例させる。
/// 絵（大きいメダルの絵を縮めたもの・`BadgeCatalog.nameSideImage`）には円の外に余白があるので、
/// 絵はそのぶん大きく置き、はみ出した分は負の余白で打ち消して**行の高さを変えない**
/// （初期ユーザーは後光ごと描くので、後光の分だけ大きい）
enum BadgeFit {
    /// 基準: 明朝 26 の名前のとき、円は 22pt
    static let referenceNameSize: Double = 26
    static let referenceCircle: Double = 22

    /// 円の直径
    static func circle(nameSize: Double) -> Double {
        nameSize * referenceCircle / referenceNameSize
    }

    /// 絵の一辺（無料のメダル 22.4・初期ユーザー 30.8 @ 名前 26）。0.1pt に丸める
    static func imageSide(_ key: String, nameSize: Double) -> Double {
        ((circle(nameSize: nameSize) / BadgeCatalog.discRatio(key)) * 10).rounded() / 10
    }

    /// 上下左右にはみ出す量（負の余白に使う。初期ユーザー 4.4 @ 名前 26）
    static func overhang(_ key: String, nameSize: Double) -> Double {
        ((imageSide(key, nameSize: nameSize) - circle(nameSize: nameSize)) / 2 * 10).rounded() / 10
    }
}

/// Pro マークの大きさ（板 ProMarkOptions）。
///
/// **公式の封印（`VerifiedBadge`）と同じ見た目の大きさ。** 明朝の名前では字の 0.835 倍
/// （26 → 21.7）、本文の書体（写真の詳細の作者・13）では板の 11.5 に合わせて 0.885 倍。
/// 15pt を切ったら線を太らせた小さい版にする（細い羽根の線は小さいと潰れる）
enum ProMarkFit {
    static let minchoRatio: Double = 0.835
    static let systemRatio: Double = 0.885
    /// これより小さいときは小さい版
    static let smallBelow: Double = 15
    /// 公式の封印（`checkmark.seal.fill`）の見た目の中央に合わせて、印の高さに対して下へずらす量。
    /// 封印は記号なので、見た目の中央が枠の中央より少し下にある。印は正方形の枠の真ん中に描くので、
    /// 同じ中央に置くと印だけ少し上に見えた（2026-10-14 owner「中心ズレてる？」。実機の絵を画素で測って
    /// 封印の中央 y=77・印 y=75（約3倍）＝約 0.66pt 上 ÷ 印の高さ 21.7pt ≈ 0.03）
    static let sealCenterNudge: Double = 0.03

    /// 印の高さ（絞り羽根は一辺）
    static func side(nameSize: Double, mincho: Bool) -> Double {
        ((nameSize * (mincho ? minchoRatio : systemRatio)) * 10).rounded() / 10
    }

    static func isSmall(side: Double) -> Bool { side < smallBelow }

    /// 印の幅。小さいPRO札は文字と縁が接しないよう余白を増やす（大 42:24・小 44:24）
    static func width(side: Double, style: ProMarkStyle) -> Double {
        switch style {
        case .iris: return side
        case .plate: return side * (isSmall(side: side) ? 44 : 42) / 24
        }
    }
}
