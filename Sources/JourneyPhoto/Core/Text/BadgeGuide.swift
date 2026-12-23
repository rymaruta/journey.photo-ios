import Foundation

/// バッジが何を数えているか・どうすればもらえるかの文（2026-12-22・棚の「まだ」のバッジと、手に取った画面）。
///
/// 段の線（10枚・30枚…）はここに書かない。サーバーの `next` だけを使う（線を2か所に持つとずれる）
enum BadgeGuide {

    /// 数えているもの（手に取った画面の「日の入り前の1時間に撮った写真　128枚」の前半）。数えないものは nil
    static func counted(_ key: String) -> String? {
        switch key {
        case "photos": return L("載せた写真", "Photos posted")
        case "spots": return L("写真を撮った観光スポット", "Travel spots photographed")
        case "books": return L("まとめた旅の一冊", "Travel books made")
        case "wish": return L("行きたい場所のうち、撮った所", "Wishlist spots photographed")
        case "morning": return L("日の出の前後1時間に撮った写真", "Photos within an hour of sunrise")
        case "evening": return L("日の入り前の1時間に撮った写真", "Photos in the hour before sunset")
        case "night": return L("日の入りのあとに撮った写真", "Photos after sunset")
        case "seasons": return L("年ごとに撮った季節", "Seasons photographed each year")
        case "months": return L("同じ年に撮った月", "Months photographed in one year")
        case "place": return L("春夏秋冬を撮った観光スポット", "Spots photographed in all four seasons")
        // 札 #572: 行った県の地図は別の記録で、この数には入らない
        case "prefectures": return L("写真の撮影地の都道府県", "Prefectures from photo locations")
        case "countries": return L("写真を撮った国と地域", "Countries photographed")
        case "ends": return L("宗谷岬、納沙布岬、佐多岬、神崎鼻", "Soya, Nosappu, Sata and Kozakibana")
        case "mountain": return L("写真を撮った山", "Mountains photographed")
        case "coast": return L("写真を撮った海岸、岬、灯台", "Coasts, capes and lighthouses photographed")
        case "water": return L("写真を撮った滝、湖、渓谷", "Falls, lakes and gorges photographed")
        case "island": return L("写真を撮った島", "Islands photographed")
        case "castle": return L("写真を撮った城と城跡", "Castles photographed")
        case "shrine": return L("写真を撮った寺と神社", "Temples and shrines photographed")
        case "supporterYear": return L("Pro を続けた月", "Months with Pro")
        default: return nil
        }
    }

    /// 「載せた写真　100枚」（1行の文）。数が分からなければ nil
    static func countLine(_ key: String, progress: BadgeProgress?) -> String? {
        guard let counted = counted(key), let progress else { return nil }
        return "\(counted)\u{2002}\(amount(key, progress.count))"
    }

    /// 今の数（「128枚」「2か所」「3つ」）
    static func amount(_ key: String, _ count: Int) -> String {
        guard let kind = BadgeCatalog.kind(key) else { return "\(count)" }
        // 棚の「あと2」に単位を付けないもの（Web と同じ）も、文の中では何の数か分かるようにする
        if key == "wish" { return L("\(count)か所", count == 1 ? "1 spot" : "\(count) spots") }
        // 季節と国は「つ」で数える（「10つ」とは言わないので、10 からは数だけ）
        if key == "seasons" || key == "countries" { return L(count < 10 ? "\(count)つ" : "\(count)", "\(count)") }
        let en = kind.unitEn.isEmpty ? "" : " " + (count == 1 ? kind.unitEn : kind.unitEn + "s")
        return L("\(count)\(kind.unitJa)", "\(count)\(en)")
    }

    /// まだ持っていないバッジのもらい方。「城や城跡を3か所で撮ると、銅のメダル。いまは2か所です。」
    ///
    /// 進み具合が読めていない（`progress` が無い）ときは、数を言わずに何のバッジかだけを言う
    static func howTo(_ key: String, progress: BadgeProgress?) -> String {
        if key == "first" { return L("写真を1枚載せると、メダルがもらえます。", "Post your first photo to earn this medal.") }
        guard let progress, let next = progress.next else {
            guard let counted = counted(key) else { return "" }
            return L("\(counted)を数えるメダルです。", "This medal counts: \(counted).")
        }
        let metal = BadgeCatalog.tierWord(progress.tier + 1)
        let now = amount(key, progress.count)
        return L("\(condition(key, next))と、\(metal)のメダル。\nいまは\(now)です。",
                 "\(condition(key, next)) for a \(metal.lowercased()) medal.\nYou have \(now).")
    }

    /// 「城や城跡を3か所で撮る」。`n` は次の段の線
    static func condition(_ key: String, _ n: Int) -> String {
        switch key {
        case "photos": return L("写真を\(n)枚載せる", "Post \(many(n, "photo"))")
        case "spots": return L("観光スポット\(n)か所で撮る", "Photograph \(n) travel spots")
        case "books": return L("旅を\(n)冊にまとめる", "Make \(n) travel books")
        case "wish": return L("行きたい場所を\(n)か所で撮る", "Photograph \(n) wishlist spots")
        case "morning": return L("日の出の前後1時間に\(n)枚撮る", "Take \(many(n, "photo")) within an hour of sunrise")
        case "evening": return L("日の入り前の1時間に\(n)枚撮る", "Take \(many(n, "photo")) in the hour before sunset")
        case "night": return L("日の入りのあとに\(n)枚撮る", "Take \(many(n, "photo")) after sunset")
        case "seasons":
            // 線は 2・3・4・12（4つそろった年が3年で12・サーバーの `countSeasons`）
            if n > 4 { return L("春夏秋冬を撮った年が3年になる", "Photograph all four seasons in 3 years") }
            return L("同じ年に\(n)つの季節で撮る", "Take photos in \(n) seasons of one year")
        case "months": return L("同じ年に\(n)か月で撮る", "Take photos in \(n) months of one year")
        case "place":
            if n == 1 { return L("同じ観光スポットを春夏秋冬に撮る", "Photograph one spot in all four seasons") }
            return L("観光スポット\(n)か所を春夏秋冬に撮る", "Photograph \(n) spots in all four seasons")
        case "prefectures": return L("\(n)の都道府県で撮る", "Take photos in \(n) prefectures")
        case "countries": return L("\(n)の国と地域で撮る", "Take photos in \(n) countries")
        case "ends":
            if n == 1 { return L("宗谷岬、納沙布岬、佐多岬、神崎鼻のどれかで撮る", "Photograph one of Soya, Nosappu, Sata or Kozakibana") }
            return L("宗谷岬、納沙布岬、佐多岬、神崎鼻のうち\(n)か所で撮る", "Photograph \(n) of Soya, Nosappu, Sata and Kozakibana")
        case "mountain": return L("山を\(n)か所で撮る", "Photograph \(n) mountains")
        case "coast": return L("海岸や岬、灯台を\(n)か所で撮る", "Photograph \(n) coasts, capes or lighthouses")
        case "water": return L("滝や湖、渓谷を\(n)か所で撮る", "Photograph \(n) falls, lakes or gorges")
        case "island": return L("島を\(n)か所で撮る", "Photograph \(n) islands")
        case "castle": return L("城や城跡を\(n)か所で撮る", "Photograph \(n) castles")
        case "shrine": return L("寺や神社を\(n)か所で撮る", "Photograph \(n) temples or shrines")
        default: return ""
        }
    }

    private static func many(_ n: Int, _ one: String) -> String { n == 1 ? "1 \(one)" : "\(n) \(one)s" }

    // MARK: - 手に取った画面の4段

    /// 段の並びの1つ
    struct Step: Equatable, Identifiable {
        let tier: Int
        /// 「銅」「1年目」
        let name: String
        let state: State
        /// 下の行（受け取った日・「あと72枚」）。言えることが無ければ nil
        let note: String?

        var id: Int { tier }

        enum State: Equatable { case earned, current, next, later }

        /// 読み上げ（「金、受け取りました、12月23日」「虹、あと72枚」）
        var label: String {
            let owned = state == .earned || state == .current
            return [name, owned ? L("受け取りました", "earned") : (note == nil ? L("まだ持っていません", "not earned yet") : nil), note]
                .compactMap { $0 }.joined(separator: L("、", ", "))
        }
    }

    /// 段の並び。段の無いバッジ（最初の一枚・初期ユーザー・季節の章）は空。
    ///
    /// **日付はいま持っている段だけ。** サーバーは今の段を受け取った日しか持たない（前の段の日は分からないので出さない）
    static func steps(_ badge: EarnedBadge, progress: BadgeProgress?, now: Date = Date(),
                      timeZone: TimeZone = .current) -> [Step] {
        guard let kind = BadgeCatalog.kind(badge.key), kind.maxTier > 1 else { return [] }
        let current = BadgeCatalog.clampedTier(badge.key, badge.tier)
        return (1...kind.maxTier).map { tier in
            let state: Step.State = tier < current ? .earned : tier == current ? .current : tier == current + 1 ? .next : .later
            let note: String? = switch state {
            case .current: earnedDay(badge.at, now: now, timeZone: timeZone)
            case .next: BadgeCatalog.remaining(badge.key, progress: progress)
            case .earned, .later: nil
            }
            return Step(tier: tier, name: BadgeCatalog.tierWord(badge.key, tier), state: state, note: note)
        }
    }

    /// 「12月23日」。今年でなければ「2025年12月23日」
    static func earnedDay(_ iso: String?, now: Date = Date(), timeZone: TimeZone = .current) -> String? {
        guard let digits = BadgeCatalog.awardDate(iso, timeZone: timeZone) else { return nil }
        let parts = digits.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if parts[0] == calendar.component(.year, from: now) {
            return L("\(parts[1])月\(parts[2])日", "\(parts[1])/\(parts[2])")
        }
        return L("\(parts[0])年\(parts[1])月\(parts[2])日", "\(parts[1])/\(parts[2])/\(parts[0])")
    }

    // MARK: - 新しい段になったとき

    /// 「夕方の光が、金になりました」。最初の段・段の無いものは「城のメダルを手に入れました」（お知らせの文と同じ）
    static func earnedTitle(_ badge: EarnedBadge) -> String {
        let name = BadgeCatalog.name(badge.key)
        guard BadgeCatalog.hasTiers(badge.key), badge.tier > 1 else {
            return L("\(name)のメダルを\n手に入れました", "You earned\n\(name)")
        }
        let tier = BadgeCatalog.tierWord(badge.key, badge.tier)
        return L("\(name)が、\n\(tier)になりました", "\(name)\nis now \(tier)")
    }
}
