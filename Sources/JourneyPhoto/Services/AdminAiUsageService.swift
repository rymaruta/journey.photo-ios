import Foundation

/// 管理画面の「AI の使用量」の口（管理者だけ・読むだけ）。
///
/// 2026-12-18 判断（iOS 管理画面案の第2段階）: 口はユーザー API（`api-user/src/adminAiUsage.ts`・
/// `serverless.admin-ai-usage.yml`）の `GET /user/admin/ai-usage`。写真の口（管理 API の根）とは別の根なので、
/// `AppEnvironment.adminPhotos` ではなく、トップの大きな写真（`SiteHeroService`）と同じユーザー API の `api` を使う。
/// - 通常: 今月と先月の全体の使用量（全体の行だけを読む。安い）
/// - `?people=1`: 上に、今月の利用者の行を数えた内訳（人数と回数の合計だけ）を足す。**表を Scan する重い読み取り**なので、
///   運営が押したときだけ呼ぶ
///
/// 権限はサーバーが決める。管理者でなければ 404（口があることも見せない）、未ログインは 401。
/// 画面は `AdminAccess.isUnavailable` で見分け、中身を出さない。何も書かない（上限を変える口も無い）
protocol AdminAiUsageServing: Sendable {
    func load(people: Bool) async throws -> AdminAiUsage
}

struct AdminAiUsageService: AdminAiUsageServing {

    private let api: APIClient

    init(api: APIClient) {
        self.api = api
    }

    func load(people: Bool) async throws -> AdminAiUsage {
        try await api.authorized(.get, "/user/admin/ai-usage", query: people ? ["people": "1"] : [:],
                                 cachePolicy: .reloadIgnoringLocalCacheData, as: AdminAiUsage.self)
    }
}

/// サーバーの答え。**欠けた項目は nil**（0 にしない）。行が無い月は `nil`、記録の無い日は `days` に出ない
struct AdminAiUsage: Decodable, Equatable, Sendable {

    let generatedAt: String?
    let limits: Limits?
    let thisMonth: Month?
    let lastMonth: Month?
    /// `people=1` を付けなかったときは nil
    let people: People?

    /// 上限（円）。**画面はこの値をそのまま出す**（アプリの中に金額を書かない）
    struct Limits: Decodable, Equatable, Sendable {
        let globalMonthCapYen: Double?
        let userMonthCapYen: Double?

        init(globalMonthCapYen: Double? = nil, userMonthCapYen: Double? = nil) {
            self.globalMonthCapYen = globalMonthCapYen
            self.userMonthCapYen = userMonthCapYen
        }

        private enum Keys: String, CodingKey { case globalMonthCapYen, userMonthCapYen }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            globalMonthCapYen = (try? c.decodeIfPresent(Double.self, forKey: .globalMonthCapYen)) ?? nil
            userMonthCapYen = (try? c.decodeIfPresent(Double.self, forKey: .userMonthCapYen)) ?? nil
        }
    }

    /// 1か月の使用量
    struct Month: Decodable, Equatable, Sendable {
        /// "2026-12"
        let month: String?
        let costYen: Double?
        let capYen: Double?
        /// 使った割合（1 を少し越えることがある）
        let usedRatio: Double?
        let calls: Int?
        /// 記録のある日だけ（日付の昇順）
        let days: [Day]

        init(month: String? = nil, costYen: Double? = nil, capYen: Double? = nil, usedRatio: Double? = nil,
             calls: Int? = nil, days: [Day] = []) {
            self.month = month
            self.costYen = costYen
            self.capYen = capYen
            self.usedRatio = usedRatio
            self.calls = calls
            self.days = days
        }

        private enum Keys: String, CodingKey { case month, costYen, capYen, usedRatio, calls, days }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            month = (try? c.decodeIfPresent(String.self, forKey: .month)) ?? nil
            costYen = (try? c.decodeIfPresent(Double.self, forKey: .costYen)) ?? nil
            capYen = (try? c.decodeIfPresent(Double.self, forKey: .capYen)) ?? nil
            usedRatio = (try? c.decodeIfPresent(Double.self, forKey: .usedRatio)) ?? nil
            calls = (try? c.decodeIfPresent(Int.self, forKey: .calls)) ?? nil
            // 読めない1日は捨てて、残りは生かす
            let rows = (try? c.decodeIfPresent([Lenient<Day>].self, forKey: .days)) ?? nil
            days = (rows ?? []).compactMap(\.value)
        }
    }

    struct Day: Decodable, Equatable, Sendable {
        /// "2026-12-05"
        let date: String
        let calls: Int?
        let costYen: Double?

        init(date: String, calls: Int? = nil, costYen: Double? = nil) {
            self.date = date
            self.calls = calls
            self.costYen = costYen
        }

        private enum Keys: String, CodingKey { case date, calls, costYen }

        /// 日付が読めない行は、どの日か分からないので読まない（`Lenient` が捨てる）
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            date = try c.decode(String.self, forKey: .date)
            calls = (try? c.decodeIfPresent(Int.self, forKey: .calls)) ?? nil
            costYen = (try? c.decodeIfPresent(Double.self, forKey: .costYen)) ?? nil
        }
    }

    /// 利用者の内訳（人数と回数の合計だけ。人ごとの値は返ってこない）
    struct People: Decodable, Equatable, Sendable {
        /// false のときは数えられなかった（読む量か時間の上限を越えた）。数字は出さない
        let available: Bool
        let usersWithUse: Int?
        /// 1人の月の止めに届いて、次の1回が取れない人数
        let usersAtCostCap: Int?
        let tripCalls: Int?
        let askCalls: Int?

        init(available: Bool, usersWithUse: Int? = nil, usersAtCostCap: Int? = nil, tripCalls: Int? = nil, askCalls: Int? = nil) {
            self.available = available
            self.usersWithUse = usersWithUse
            self.usersAtCostCap = usersAtCostCap
            self.tripCalls = tripCalls
            self.askCalls = askCalls
        }

        private enum Keys: String, CodingKey { case available, usersWithUse, usersAtCostCap, byKind }
        private enum KindKeys: String, CodingKey { case trip, ask }
        private struct Calls: Decodable { let calls: Int? }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            // 欠けていたら「数えられなかった」側に倒す（実際より少ない数を正しい数のように出さない）
            available = ((try? c.decodeIfPresent(Bool.self, forKey: .available)) ?? nil) ?? false
            usersWithUse = (try? c.decodeIfPresent(Int.self, forKey: .usersWithUse)) ?? nil
            usersAtCostCap = (try? c.decodeIfPresent(Int.self, forKey: .usersAtCostCap)) ?? nil
            let kinds = try? c.nestedContainer(keyedBy: KindKeys.self, forKey: .byKind)
            tripCalls = kinds.flatMap { (try? $0.decodeIfPresent(Calls.self, forKey: .trip)) ?? nil }?.calls
            askCalls = kinds.flatMap { (try? $0.decodeIfPresent(Calls.self, forKey: .ask)) ?? nil }?.calls
        }
    }

    init(generatedAt: String? = nil, limits: Limits? = nil, thisMonth: Month? = nil, lastMonth: Month? = nil, people: People? = nil) {
        self.generatedAt = generatedAt
        self.limits = limits
        self.thisMonth = thisMonth
        self.lastMonth = lastMonth
        self.people = people
    }

    private enum Keys: String, CodingKey { case generatedAt, limits, thisMonth, lastMonth, people }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        generatedAt = (try? c.decodeIfPresent(String.self, forKey: .generatedAt)) ?? nil
        limits = (try? c.decodeIfPresent(Limits.self, forKey: .limits)) ?? nil
        thisMonth = (try? c.decodeIfPresent(Month.self, forKey: .thisMonth)) ?? nil
        lastMonth = (try? c.decodeIfPresent(Month.self, forKey: .lastMonth)) ?? nil
        people = (try? c.decodeIfPresent(People.self, forKey: .people)) ?? nil
    }
}
