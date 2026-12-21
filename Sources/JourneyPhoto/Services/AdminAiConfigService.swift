import Foundation

/// 管理画面の「AI の回数と金額」の口（管理者だけ）。
///
/// 2026-12-21 ひゃんさん「管理画面で設定できること増やしたいな！」「まかせる」「進めていいよ」。
/// 口はユーザー API の `GET/PUT /user/admin/ai-config`（`api-user/src/adminAiConfig.ts`・`aiConfig.ts`）。
/// 設定は写真の表の1行 `config#ai`。行が無いときはサーバーの既定（`tripAiConfig.ts`）。
///
/// 🔴 決められる範囲はサーバーが決めて返す（`bounds`）。1人の月は100円まで、全体の月は500円まで、
/// 回数は1以上で「上限なし」は無い（CLAUDE.md「AI の機能には必ず回数の上限を付ける」）。
/// アプリも同じ範囲で先に確かめるが、正はサーバー（範囲の外は 400 で何も変えない）。
/// 管理者でなければ 404（口があることも見せない）。画面は `AdminAccess.isUnavailable` で見分ける
protocol AdminAiConfigServing: Sendable {
    func load() async throws -> AdminAiConfigState
    func save(_ config: AdminAiConfig) async throws -> AdminAiConfigState
}

struct AdminAiConfigService: AdminAiConfigServing {

    static let path = "/user/admin/ai-config"

    private let api: APIClient

    init(api: APIClient) {
        self.api = api
    }

    func load() async throws -> AdminAiConfigState {
        try await api.authorized(.get, Self.path, cachePolicy: .reloadIgnoringLocalCacheData, as: AdminAiConfigState.self)
    }

    func save(_ config: AdminAiConfig) async throws -> AdminAiConfigState {
        try await api.authorized(.put, Self.path, body: config, as: AdminAiConfigState.self)
    }
}

/// 1つの回数の組（1日と月）
struct AdminAiLimit: Codable, Equatable, Sendable {
    var day: Int
    var month: Int
}

/// 無料と Pro（管理者は Pro と同じ）
struct AdminAiTierLimits: Codable, Equatable, Sendable {
    var free: AdminAiLimit
    var pro: AdminAiLimit
}

/// AI に頼むと旅行プラン
struct AdminAiLimits: Codable, Equatable, Sendable {
    var ask: AdminAiTierLimits
    var trip: AdminAiTierLimits
}

/// 設定そのもの（送る形と同じ）
struct AdminAiConfig: Codable, Equatable, Sendable {
    var limits: AdminAiLimits
    var userCapYen: Int
    var globalCapYen: Int
    var serverAi: Bool
}

/// 決められる範囲（サーバーが返す）
struct AdminAiConfigBounds: Decodable, Equatable, Sendable {
    let userCapMaxYen: Int
    let globalCapMaxYen: Int
    let dayMax: Int
    let monthMax: Int
    /// 変えてから AI の口に効くまでの秒数（サーバーが覚えておく時間）
    let appliesWithinSeconds: Int?

    /// 答えに無いときの範囲（CLAUDE.md の天井と同じ。サーバーの `aiConfig.ts` が正）
    static let fallback = AdminAiConfigBounds(userCapMaxYen: 100, globalCapMaxYen: 500, dayMax: 500, monthMax: 10_000,
                                              appliesWithinSeconds: nil)
}

/// 読んだ答え
struct AdminAiConfigState: Decodable, Equatable, Sendable {
    let config: AdminAiConfig
    let bounds: AdminAiConfigBounds
    let defaults: AdminAiConfig?

    private enum Keys: String, CodingKey { case config, bounds, defaults }

    init(config: AdminAiConfig, bounds: AdminAiConfigBounds = .fallback, defaults: AdminAiConfig? = nil) {
        self.config = config
        self.bounds = bounds
        self.defaults = defaults
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        config = try c.decode(AdminAiConfig.self, forKey: .config)
        bounds = (try? c.decodeIfPresent(AdminAiConfigBounds.self, forKey: .bounds)) ?? .fallback
        defaults = try? c.decodeIfPresent(AdminAiConfig.self, forKey: .defaults)
    }
}
