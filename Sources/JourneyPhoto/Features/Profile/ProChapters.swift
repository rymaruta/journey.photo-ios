import Foundation

/// Pro 限定の章（板 ProBadges・BadgePicker の「PRO 限定」・第2段階・2026-10-09）。
///
/// ## 季節の章
///
/// 鍵は年ごと: `pro<Spring|Summer|Autumn|Winter><西暦4桁>`（例 `proAutumn2026`）。サーバーの
/// `api-user/src/badgeKeys.ts`（`parseProSeasonKey`）と同じ読み方。**冬は12月の年**
/// （`proWinter2026` は 2026年12月〜2027年2月）。月は日本時間で見る。
///
/// **絵は年ごと**（表に「AUTUMN · 2026」と刻んである）。いま絵があるのは板と同じ4枚
/// （春 2027・夏 2027・秋 2026・冬 2026）だけで、**絵の無い年の章は出さない**
/// （`BadgeCatalog` の「知らない鍵は出さない」と同じ判断）。新しい年の絵が届いたら
/// `artYears` と絵（`medal-pro-<季節>-<年>`）を足す。
///
/// ## 機能の章（暁・圏外）は並べない（2026-11-26 判断・審査 3.1.2 と 2.1）
///
/// 道具を使い込んだ証の章は、配る仕組み（鍵・サーバーの付け方）がまだ無い。「PRO 限定」に並べて
/// 「これから配ります」と出すと、課金の画面の約束（Pro で手に入る）が果たされていない形に読まれる。
/// **配れるようになるまで、並びからも課金の画面の文からも外す。** 絵（`medal-pro-dawn`・`-summit`・`-compose`）は
/// 使わないので消した（2026-11-29 判断・札 #763）。配る仕組みを作るときは、git の履歴（2026-10-10 に板 ProBadges から
/// 取り込んだ 600px の絵）から戻す
enum ProChapters {

    /// 名前の横で円が占める割合（素材の README: 91%）
    static let discRatio: Double = 0.91

    enum Season: String, CaseIterable {
        case spring, summer, autumn, winter

        /// 鍵の中の綴り（`Spring`）
        var keyName: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

        var ja: String {
            switch self {
            case .spring: return "春"
            case .summer: return "夏"
            case .autumn: return "秋"
            case .winter: return "冬"
            }
        }

        var en: String { keyName }

        var label: String { L(ja, en) }

        /// 季節の月（Web の `SEASON_NAMES` の `months` と同じ）
        var months: String {
            switch self {
            case .spring: return "3〜5月"
            case .summer: return "6〜8月"
            case .autumn: return "9〜11月"
            case .winter: return "12〜2月"
            }
        }
    }

    /// 季節の章1つ
    struct Chapter: Equatable {
        let season: Season
        let year: Int

        var key: String { "pro\(season.keyName)\(year)" }
        /// 名前の横の画面の札（板: 「秋 2026」）
        var shortName: String { "\(season.label) \(year)" }
        /// 読み上げ・お知らせ（「秋 2026」）。2026-12-21 に「秋の章 2026」から改めた。**「章」「メダル」を名前に入れない**
        /// ——読み上げ（「〜 のメダル」）、トランク（「メダル: 〜」）、お知らせ（「〜のメダルを手に入れました」）が後ろに足すので二重になる
        var fullName: String { shortName }
        /// 名前だけだと日付に見えるので、題の下に添える1行（2026-12-21。Web の `badgeDescription` と同じ文）
        var note: String {
            L("\(year)年の\(season.ja)（\(season.months)）を Pro で過ごした", "Was Pro in \(season.en.lowercased()) \(year)")
        }
        /// 絵の名前（`medal-pro-autumn-2026`。小さい絵は `-s`）
        var imageBase: String { "medal-pro-\(season.rawValue)-\(year)" }
    }

    /// 絵のある年（季節ごと）
    static let artYears: [Season: Set<Int>] = [
        .spring: [2027], .summer: [2027], .autumn: [2026], .winter: [2026],
    ]

    static func hasArt(_ chapter: Chapter) -> Bool {
        artYears[chapter.season]?.contains(chapter.year) ?? false
    }

    /// 鍵を読む。違えば nil。年は 2026〜2999（サーバーと同じ）
    static func parse(_ key: String) -> Chapter? {
        guard key.hasPrefix("pro") else { return nil }
        let body = key.dropFirst(3)
        for season in Season.allCases where body.hasPrefix(season.keyName) {
            let digits = body.dropFirst(season.keyName.count)
            guard digits.count == 4, digits.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let year = Int(digits), (2026...2999).contains(year) else { return nil }
            return Chapter(season: season, year: year)
        }
        return nil
    }

    /// 持っている季節の章（絵のあるものだけ）。年 → 春夏秋冬の順（冬は12月の年なので、これが時間の順）
    static func owned(_ badges: BadgeSet) -> [EarnedBadge] {
        badges.byKey.values
            .compactMap { badge -> (Chapter, EarnedBadge)? in
                guard let chapter = parse(badge.key), hasArt(chapter) else { return nil }
                return (chapter, EarnedBadge(key: badge.key, tier: 1, at: badge.at))
            }
            .sorted { a, b in
                a.0.year != b.0.year ? a.0.year < b.0.year
                    : Season.allCases.firstIndex(of: a.0.season)! < Season.allCases.firstIndex(of: b.0.season)!
            }
            .map(\.1)
    }

    /// 日本時間
    static let japan = TimeZone(identifier: "Asia/Tokyo") ?? TimeZone(secondsFromGMT: 9 * 3600)!

    /// これから届く（いまの季節を含む）4つの季節の章。並びは春夏秋冬（板 BadgePicker:
    /// 2026年10月なら 春 2027・夏 2027・秋 2026・冬 2026）
    static func upcoming(now: Date = Date(), timeZone: TimeZone = japan) -> [Chapter] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month], from: now)
        let y = c.year ?? 2026
        let m = c.month ?? 1
        return Season.allCases.map { season in
            let year: Int
            switch season {
            case .spring: year = m <= 5 ? y : y + 1
            case .summer: year = m <= 8 ? y : y + 1
            case .autumn: year = m <= 11 ? y : y + 1
            // 冬は12月の年。1〜2月はいまの冬（前の年の鍵）
            case .winter: year = m <= 2 ? y - 1 : y
            }
            return Chapter(season: season, year: year)
        }
    }

    /// 名前の横の画面の「PRO 限定」に並べる1つ
    struct LockedItem: Equatable, Identifiable {
        enum Kind: Equatable {
            case supporter
            case season(Chapter)
        }

        let id: String
        let name: String
        let kind: Kind
        /// 出す絵。サポーター・季節の章とも**大きい絵**（表示の画素ちょうどに縮めて出す・板 BadgePicker）
        let image: String
    }

    /// 「PRO 限定」の並び（板 BadgePicker: サポーター → 季節の章4つ。機能の章は配れるまで並べない）。
    /// **持っているものは外す**（それは「持っているバッジ」に並ぶ）。絵の無い季節の章は出さない
    static func lockedItems(owned badges: BadgeSet, now: Date = Date()) -> [LockedItem] {
        var items: [LockedItem] = []
        if badges["supporter"] == nil {
            items.append(LockedItem(id: "supporter", name: BadgeCatalog.name("supporter"), kind: .supporter,
                                    image: BadgeCatalog.largeImage("supporter", tier: 1)))
        }
        for chapter in upcoming(now: now) where hasArt(chapter) && badges[chapter.key] == nil {
            items.append(LockedItem(id: chapter.key, name: chapter.shortName, kind: .season(chapter),
                                    image: chapter.imageBase))
        }
        return items
    }

    // MARK: - 届く時期（Pro の人が「PRO 限定」の章を押したとき・2026-10-09）

    /// 季節の始まりの月（日本時間）。春 3月・夏 6月・秋 9月・冬 12月（**冬は12月の年**）
    static func startMonth(_ season: Season) -> Int {
        switch season {
        case .spring: return 3
        case .summer: return 6
        case .autumn: return 9
        case .winter: return 12
        }
    }

    private static let englishMonths = ["January", "February", "March", "April", "May", "June", "July",
                                        "August", "September", "October", "November", "December"]

    /// Pro の人がまだ届いていない章を押したときの一言（知らせと読み上げに同じ文を使う）。
    ///
    /// - 季節の章: 「2026年12月から届きます」。もう始まっている季節は「いまの季節の章です。まもなく届きます」
    ///   （2026-10-09 判断: 過ぎた月を「から届きます」と言わない）
    /// - サポーター章: 「まもなく届きます」（この一言は Pro の人にしか出ない——Pro でない人は押すと
    ///   Pro の案内。「Pro になると届きます」は Pro の人には話が合わないのでやめた・2026-10-09 確かめ役の指摘）
    static func arrivalNote(_ item: LockedItem, now: Date = Date(), timeZone: TimeZone = japan) -> String {
        switch item.kind {
        case .supporter:
            return L("まもなく届きます", "It arrives soon")
        case .season(let chapter):
            let month = startMonth(chapter.season)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let c = calendar.dateComponents([.year, .month], from: now)
            let nowIndex = (c.year ?? 0) * 12 + (c.month ?? 1)
            if nowIndex >= chapter.year * 12 + month {
                return L("いまの季節のメダルです。まもなく届きます", "This season's medal. It arrives soon")
            }
            return L("\(chapter.year)年\(month)月から届きます",
                     "Arrives from \(englishMonths[month - 1]) \(chapter.year)")
        }
    }
}
