import Foundation

/// 「新しくなったこと」の中身と、出すかどうかの決まり（2026-10-04）。
///
/// 中身は `Resources/WhatsNew.json`（版ごとに配列）。**次の版からは JSON に1つ足すだけで出る**
/// ——画面もこの型も触らない。
///
/// 出す決まり（`WhatsNew.pending`）:
/// - **新しくインストールした人には出さない。** 前の版を開いたことがある人だけ
/// - 見た版（`MARKETING_VERSION`）を UserDefaults に覚え、版が変わった最初の起動で1回だけ
/// - 2026-10-04 判断: この仕組みより前の版の人は「見た版」を持っていない。そこで
///   **規約に同意済みか**（`legal.consent.version`・起動した時点の値）で「前に開いたことがある」と見る。
///   新しくインストールした人はこの起動で同意するので、起動した時点では 0 のまま
enum WhatsNew {

    /// 押したときに行ける先。下の札（`TabRouter`）で行ける所と、ホームに積む画面（札 #519）。無い項目は説明だけ
    enum Destination: String, Equatable {
        case home, search, map, mypage
        /// すれちがい帳・行った県の地図（2026-11-10・札 #519）。ホームの札に替えて、その画面を積む。
        /// 積んだあとも下の札は「ホーム」のまま。マイページの積み重ねには触らない
        case passBook, visitedMap
        /// 旅行プランの一覧（2026-11-16・1.1.99 の「AI で旅行プラン」・札 #621）。ホームに積む
        case tripPlans
    }

    /// 押したときの動き（画面は描くだけ・Linux で試せるように値で返す）
    enum Route: Equatable {
        /// 下の札を切り替える
        case tab(Destination)
        /// ホームの札に替えて、その画面を積む
        case home(HomeScreenRequest)
        /// ログインしていない: ログインの画面（`SignInSheet`）を理由の字つきで出す
        case signIn(String)
        /// 起動直後のログインの確認中は何もしない（ログイン済みの人にもログインの画面が出る・`HomeLikeGate` と同じ）
        case wait
    }

    /// 行き先 → 動き。すれちがい帳・行った県の地図は自分の記録なので、ログインしていなければログインの画面へ
    static func route(_ destination: Destination, userId: String?, isResolving: Bool) -> Route {
        let screen: HomeScreenRequest
        let reason: String
        switch destination {
        case .home, .search, .map, .mypage: return .tab(destination)
        case .passBook:
            screen = .passBook
            reason = L("すれちがい帳を見るにはログインしてください", "Sign in to see your Pass book")
        case .visitedMap:
            screen = .visitedMap
            reason = L("行った県の記録を見るにはログインしてください", "Sign in to see your visited prefectures")
        case .tripPlans:
            screen = .tripPlans
            reason = L("旅行プランを見るにはログインしてください", "Sign in to see your trip plans")
        }
        switch HomeLikeGate.decide(userId: userId, isResolving: isResolving) {
        case .send: return .home(screen)
        case .askToSignIn: return .signIn(reason)
        case .ignore: return .wait
        }
    }

    /// 行のボタンの読み上げのヒント（行き先を言う）
    static func hint(_ destination: Destination) -> String {
        switch destination {
        case .home: return L("ホームを開きます", "Opens Home")
        case .search: return L("探すを開きます", "Opens Search")
        case .map: return L("マップを開きます", "Opens the map")
        case .mypage: return L("マイページを開きます", "Opens My Page")
        case .passBook: return L("すれちがい帳を開きます", "Opens the Pass book")
        case .visitedMap: return L("行った県の地図を開きます", "Opens the visited prefectures map")
        case .tripPlans: return L("旅行プランを開きます", "Opens your trip plans")
        }
    }

    struct Localized: Decodable, Equatable {
        let ja: String
        let en: String
        var localized: String { L(ja, en) }
    }

    struct Item: Decodable, Equatable {
        let symbol: String
        let title: Localized
        let detail: Localized
        /// 知らない値は nil（説明だけ）。古いアプリが新しい JSON を読んでも落ちない
        let destination: Destination?

        private enum CodingKeys: String, CodingKey { case symbol, title, detail, destination }

        init(symbol: String, title: Localized, detail: Localized, destination: Destination?) {
            self.symbol = symbol
            self.title = title
            self.detail = detail
            self.destination = destination
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            symbol = try c.decode(String.self, forKey: .symbol)
            title = try c.decode(Localized.self, forKey: .title)
            detail = try c.decode(Localized.self, forKey: .detail)
            destination = (try? c.decodeIfPresent(String.self, forKey: .destination))
                .flatMap { $0 }.flatMap(Destination.init(rawValue:))
        }
    }

    /// 版を出した日（"YYYY-MM-DD"）。時刻と時差を持たない暦の日だけ——日付をまたいで1日ずれないように
    struct Day: Equatable {
        let year: Int
        let month: Int
        let day: Int

        /// "2026-10-04" だけを読む。形が違う・暦に無い日（2026-02-30）は nil
        init?(_ text: String) {
            let parts = text.split(separator: "-", omittingEmptySubsequences: false)
            guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
                  parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
                  let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
            self.init(year: y, month: m, day: d)
        }

        /// 暦に無い日（月 0・13、2026-02-30）は nil。**作る口はどれもここを通る**ので、
        /// `dayText` の月の表を範囲の外で引かない
        init?(year: Int, month: Int, day: Int) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
            guard (1...12).contains(month), (1...31).contains(day),
                  DateComponents(year: year, month: month, day: day).isValidDate(in: calendar) else { return nil }
            self.year = year
            self.month = month
            self.day = day
        }
    }

    struct Release: Decodable, Equatable {
        let version: String
        let items: [Item]
        /// 任意。無い・壊れた値は nil（見出しは版だけになる）。古い JSON もそのまま読める
        let date: Day?
        /// 起動のときにシートで知らせる版か（JSON の `"announce": true`・札 #628・2026-11-22）。
        /// 無い・壊れた値は false＝ホームの印だけ。**大きく変わる版にだけ付ける。付けるかは owner が決める**
        let announce: Bool

        private enum CodingKeys: String, CodingKey { case version, items, date, announce }

        init(version: String, items: [Item], date: Day? = nil, announce: Bool = false) {
            self.version = version
            self.items = items
            self.date = date
            self.announce = announce
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = try c.decode(String.self, forKey: .version)
            items = try c.decode([Item].self, forKey: .items)
            // 文字でない値（数・null）も、形の違う文字も、版ごと捨てずに日付だけ無視する
            date = (try? c.decodeIfPresent(String.self, forKey: .date)).flatMap { $0 }.flatMap(Day.init)
            announce = ((try? c.decodeIfPresent(Bool.self, forKey: .announce)) ?? nil) ?? false
        }
    }

    /// 起動のときの出し方（札 #628・2026-11-22 判断）。
    ///
    /// owner「入口みたいな画面、多すぎるかな？」（2026-11-15）。版が上がるたびに開いた瞬間のシートが出ていた
    /// （11/15 は TestFlight 5版で5枚）。**いまはホームの小さな印（`WhatsNewHomeBadge`）だけ**にし、押した人だけ読む。
    /// 大きく変わる版（`announce`）が1つでも入っていれば、今までどおり起動でシートを出す
    enum LaunchPresentation: Equatable {
        /// 新しい項目が無い（新しく入れた人・同じ版・読んだ後）
        case none
        /// ホームの見出しの下に印だけ
        case badge
        /// 起動でシート（大きく変わる版）
        case sheet
    }

    static func launchPresentation(_ pending: [Release]) -> LaunchPresentation {
        if pending.isEmpty { return .none }
        return pending.contains(where: \.announce) ? .sheet : .badge
    }

    /// 画面の出し方。**起動時のシート・ホームの印から開いたときは `.launch`**（新しい分を平らに並べる・2026-10-04 から同じ見た目）、
    /// **設定から開いたときは `.history`**（最新の版を上に、その下に「これまでのお知らせ」と版ごとの区切り）
    enum Mode: Equatable {
        case launch, history
    }

    /// 画面の1かたまり。`heading` があれば区切りの見出し（「1.0.82 · 10月10日」）を上に出す。
    /// `spokenHeading` はその読み上げ（「バージョン 1.0.82、10月10日」）
    struct Section: Equatable {
        let id: String
        let heading: String?
        var spokenHeading: String? = nil
        let items: [Item]
    }

    /// 並べ方の決まり（画面は描くだけ）。
    /// - `.launch`: 渡された版の項目を全部、見出し無しの1かたまりに（今までどおり）
    /// - `.history`: 1つ目（いちばん新しい版）は見出し無しで上に。2つ目からは版ごとに見出し付き
    static func sections(_ releases: [Release], mode: Mode, now: Date = Date()) -> [Section] {
        switch mode {
        case .launch:
            let items = launchItems(releases)
            return items.isEmpty ? [] : [Section(id: "all", heading: nil, items: items)]
        case .history:
            return releases.enumerated().map { index, release in
                Section(id: release.version,
                        heading: index == 0 ? nil : heading(for: release, now: now),
                        spokenHeading: index == 0 ? nil : spokenHeading(for: release, now: now),
                        items: release.items)
            }
        }
    }

    /// 起動の知らせに並べる項目の目安。App Store の更新は TestFlight の何十版分にもなり、全部を並べると60を超える
    /// （1.4.22 → 1.5.39 で66項目・2026-12-22）。残りは設定の「新しくなったこと」の履歴で読める
    static let launchItemLimit = 12

    /// 新しい版から順に、目安に届くまで版ごと入れる（版の途中では切らない）
    static func launchItems(_ releases: [Release]) -> [Item] {
        var items: [Item] = []
        for release in releases where items.count < launchItemLimit { items += release.items }
        return items
    }

    /// 版の区切りの見出し: 「1.0.82 · 10月10日」（英語 "1.0.82 · Oct 10"）。日付が無ければ版だけ。
    /// 今年でない日は年も付ける（「2025年12月1日」・"Dec 1, 2025"）——履歴が年をまたいでも読み違えない
    static func heading(for release: Release, now: Date = Date(),
                        english: Bool = Locale.preferredAppLanguage == "en") -> String {
        guard let date = release.date else { return release.version }
        return "\(release.version)\(PhotoMetaLine.separator)\(dayText(date, now: now, english: english))"
    }

    /// 見出しの読み上げ: 「バージョン 1.0.82、10月10日」・"Version 1.0.82, October 10"。
    /// 「·」や "Oct" を読ませない
    static func spokenHeading(for release: Release, now: Date = Date(),
                              english: Bool = Locale.preferredAppLanguage == "en") -> String {
        let version = english ? "Version \(release.version)" : "バージョン \(release.version)"
        guard let date = release.date else { return version }
        return version + (english ? ", " : "、") + dayText(date, now: now, english: english, spoken: true)
    }

    /// `english` は試験のため（画面の言語はいま日本語で固定・`Locale.preferredAppLanguage`）
    static func dayText(_ date: Day, now: Date = Date(),
                        english: Bool = Locale.preferredAppLanguage == "en", spoken: Bool = false) -> String {
        let thisYear = Calendar(identifier: .gregorian).component(.year, from: now)
        let showYear = date.year != thisYear
        let months = spoken
            ? ["January", "February", "March", "April", "May", "June", "July",
               "August", "September", "October", "November", "December"]
            : ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        // `Day` は作る時点で 1〜12 に収めてあるが、表を範囲の外で引かないよう念のため収める
        let month = months[min(max(date.month, 1), 12) - 1]
        let en = "\(month) \(date.day)" + (showYear ? ", \(date.year)" : "")
        let ja = (showYear ? "\(date.year)年" : "") + "\(date.month)月\(date.day)日"
        return english ? en : ja
    }

    private struct File: Decodable {
        let releases: [Release]
    }

    /// JSON を読む。読めなければ空（画面を出さないだけで、起動は止めない）。
    /// 新しい版が上に来るよう、版で並べ直す（JSON の並びに頼らない）
    static func decode(_ data: Data) -> [Release] {
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return file.releases
            .filter { !$0.items.isEmpty }
            .sorted { isNewer($0.version, than: $1.version) }
    }

    /// アプリに同梱した `WhatsNew.json`
    static func bundled(_ bundle: Bundle = .main) -> [Release] {
        guard let url = bundle.url(forResource: "WhatsNew", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return decode(data)
    }

    /// `1.0.10` は `1.0.9` より新しい（文字の比較ではなく数の比較）。足りない桁は 0
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    private static func parts(_ v: String) -> [Int] {
        v.split(separator: ".").map { Int($0.trimmingCharacters(in: .whitespaces)) ?? 0 }
    }

    /// 起動したときに出す版（新しい順）。空なら出さない。
    ///
    /// - Parameters:
    ///   - seen: 前に見た版（UserDefaults）。この仕組みより前の版・新しいインストールでは nil
    ///   - current: いまの版（`CFBundleShortVersionString` ＝ `MARKETING_VERSION`）
    ///   - usedBefore: 起動した時点で規約に同意済みだったか（＝前の版を開いたことがある）
    /// 版の一覧を読む必要があるか。**読まなくても出さないと決まる回**（新しいインストール・同じ版をもう一度開いた）は
    /// 一覧（同梱の JSON）を開かない（起動を軽くする・2026-12-13）。`pending` の最初の2つの断りと同じ決まり
    static func needsReleases(seen: String?, current: String, usedBefore: Bool) -> Bool {
        guard let seen else { return usedBefore }
        return seen != current
    }

    static func pending(releases: [Release], seen: String?, current: String, usedBefore: Bool) -> [Release] {
        guard let seen else {
            // 見た版が無い: 新しいインストールなら出さない。前の版を使っていた人には一番新しい版だけ
            // （何版前から来たか分からないので、昔の項目まで並べない）
            guard usedBefore, let latest = releases.first else { return [] }
            return [latest]
        }
        // 同じ版をもう一度開いた: 出さない（2回目は出ない）
        guard seen != current else { return [] }
        // 前に見た版より後の分だけ（飛ばして更新した人には、飛ばした版の分もまとめて）
        return releases.filter { isNewer($0.version, than: seen) }
    }
}
