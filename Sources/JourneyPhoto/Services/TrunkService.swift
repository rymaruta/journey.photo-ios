import Foundation

/// 旅のトランクの口（`api-user/src/trunk.ts`・2026-10-17）。**本人だけが読める**
/// （行は JWT の `sub` からしか作らない）。
///
///     GET    /user/trunk                              → 状態＋posts
///     POST   /user/trunk/labels/{id}/stick            → 状態
///     DELETE /user/trunk/labels/{id}                  → 状態
///     POST   /user/trunk/labels/{id}/reroll { n }     → 状態（ラベルの候補 `cs` に1つ足し、種を替える・#706）
///     POST   /user/trunk/labels/{id}/reroll/choose    → 状態
///     POST   /user/trunk/labels/{id}/custom { shape, palette, art } → 状態（好きなデザインで作る・#706）
///     PUT    /user/trunk/model { model }              → 状態
///     PUT    /user/trunk/settings { receiveLabels }   → 状態
///
/// 次の版（2026-10-17 owner 承認）:
///
///     POST   /user/trunk/labels/{id}/stick { x?, y?, rot? }  → 状態（置き場つきで貼る）
///     PUT    /user/trunk/labels/{id}/place { x, y, rot }     → 状態（貼ったラベルを置き直す）
///     POST   /user/trunk/labels/{id}/unstick                 → 状態（はがして手持ちに戻す・いっぱいなら 409 full）
///     POST   /user/trunk/gacha                               → { part, duplicate, refunded, coins }（硬貨 0 は 409 noCoins・
///                                                               全部そろっていれば 409 allOwned。持っている部品なら硬貨を戻す・#763）
///     PUT    /user/trunk/equip { handle…key, pins[], patches[] } → 状態
///
/// 人のトランク（2026-10-18）:
///
///     GET    /users/{uid}/trunk                              → 人のトランク（見せないときは 404 → nil）
///     PUT    /user/trunk/settings { showTrunk? , ticket? }   → 状態（見せる設定・わたしの乗車券）
///
/// 手荷物タグを自分で選ぶ（2026-11-08 owner 承認・札 #501）:
///
///     PUT    /user/trunk/settings { tagPicks: ["<ラベルの id>" | "" | "_", …] } → 状態（`tagPicks` つき）
///
/// はじめての硬貨（2026-10-18 owner 承認）:
///
///     POST   /user/trunk/welcome                             → { granted, added, coins }（`TrunkWelcome`）
///
/// アイコン・カバーを初めて設定したお礼（#304・2026-10-18）:
///
///     POST   /user/trunk/reward { kind: avatar | cover }      → { granted, added, coins }（`ProfileReward`）
///
/// **書き込みの応答は、書いたあとの状態。** 画面は自分で足し引きせず、返ってきた状態をそのまま映す
/// （`TripPlanService` と同じ判断——断られた回に嘘の状態を残さない）。書き込みの応答には `posts` が
/// 無いので、前に読んだ数を引き継ぐ（`TrunkState.keepingPosts`）。
///
/// 断り（`{ error, code }`）は `Refused` で返す。`code` は英字の印（`proOnly`・`noRerollsLeft` など）
struct TrunkService {

    private let api: APIClient

    /// 背面のラベルを描ける版だと伝える印（2026-12-11 トランクの背面）。サーバーは、この印の無い要求（古いアプリ）には
    /// 背面のラベルを返さない——古いアプリは置き場の `side` を知らず、背面のラベルを正面に描いてしまうため
    static let sides = ["sides": "1"]

    init(api: APIClient) {
        self.api = api
    }

    /// サーバーの断り。`message` はサーバーの言い分、`code` は画面の言葉を選ぶ印
    struct Refused: LocalizedError, Equatable {
        let message: String
        let code: String?
        var errorDescription: String? { TrunkText.refusal(code: code, fallback: message) }
    }

    /// 4xx の断りを `Refused` に包む。`code` は失敗の本文（`{ error, code }`）から読む
    /// （`APIClient.errorBodySink`・`PurchaseService` と同じ受け取り方）。401 はログイン切れのまま返す
    private func refusing<T>(_ call: () async throws -> T) async throws -> T {
        let errorBody = APIErrorBody()
        do {
            return try await APIClient.$errorBodySink.withValue(errorBody) { try await call() }
        } catch let APIError.server(status, message) where (400..<500).contains(status) && status != 401 {
            // 英語の画面では日本語の本文を出さない（状態の数の文に替える・`APIError.description`・2026-10-21 判断）
            throw Refused(message: message.isEmpty ? Labels.Common.loadFailed
                                                   : (APIError.server(status: status, message: message).errorDescription ?? message),
                          code: APIClient.errorCode(from: errorBody.data) ?? (status == 403 ? "proOnly" : nil))
        }
    }

    /// パスに入れる id。**英数字・`-`・`_` 以外は要求を出さずに失敗にする**（`PathID`）
    private func encoded(_ id: String) throws -> String {
        try PathID.segment(id)
    }

    func state() async throws -> TrunkState {
        try await api.authorized(.get, "/user/trunk", query: Self.sides, as: TrunkState.self)
    }

    func stick(_ id: String) async throws -> TrunkState {
        try await refusing {
            try await api.authorized(.post, "/user/trunk/labels/\(encoded(id))/stick", query: Self.sides, as: TrunkState.self)
        }
    }

    /// 置き場つきで貼る（自分の手で貼る画面）。置き場はサーバーの細かさに丸めて送る（`TrunkPlacement.clamp`）
    func stick(_ id: String, at pos: TrunkPos) async throws -> TrunkState {
        try await refusing {
            try await api.authorized(.post, "/user/trunk/labels/\(encoded(id))/stick", query: Self.sides,
                                     body: TrunkPlacement.clamp(pos), as: TrunkState.self)
        }
    }

    /// 貼ったラベルを置き直す（動かす・回す）
    func place(_ id: String, at pos: TrunkPos) async throws -> TrunkState {
        try await refusing {
            try await api.authorized(.put, "/user/trunk/labels/\(encoded(id))/place", query: Self.sides,
                                     body: TrunkPlacement.clamp(pos), as: TrunkState.self)
        }
    }

    /// はがして手持ちに戻す（手持ちが上限なら 409 `full`）。
    ///
    /// `slots`: ずれてしまうラベルのおまかせの置き場の番号（`TrunkPlacement.slotsBeforeUnstick`）。サーバーが
    /// **はがすのと同じ1回の書き込み**で覚える（2026-10-19）。空なら本文を送らない（今までと同じ要求）。
    /// 番号を知らない古いサーバーは本文を読まずにはがす（並びがずれるだけで、壊れない）
    func unstick(_ id: String, slots: [String: Int] = [:]) async throws -> TrunkState {
        try await refusing {
            if slots.isEmpty {
                return try await api.authorized(.post, "/user/trunk/labels/\(encoded(id))/unstick", query: Self.sides, as: TrunkState.self)
            }
            return try await api.authorized(.post, "/user/trunk/labels/\(encoded(id))/unstick", query: Self.sides,
                                            body: UnstickBody(slots: slots), as: TrunkState.self)
        }
    }

    /// 置き場なしで、おまかせの置き場の番号を添えて貼る（貼るたびに番号を決める・「ひとつ戻す」で元の所へ・2026-10-19）。
    /// `take`: その番号を持つ古いラベルから、同じ1回の更新で番号を移す（置き場が全部埋まっているとき）。
    /// 番号を知らない古いサーバーは番号なしで貼る（並びの何番目かで置く・壊れない）
    func stick(_ id: String, slot: Int, take: Bool = false) async throws -> TrunkState {
        try await refusing {
            try await api.authorized(.post, "/user/trunk/labels/\(encoded(id))/stick", query: Self.sides,
                                     body: SlotBody(slot: slot, take: take ? true : nil), as: TrunkState.self)
        }
    }

    private struct UnstickBody: Encodable { let slots: [String: Int] }
    private struct SlotBody: Encodable {
        let slot: Int
        let take: Bool?
    }

    /// カプセルの機械を回す（硬貨1枚）。応答は状態を丸ごと返さない（`TrunkGachaResult.applied`）
    func gacha() async throws -> TrunkGachaResult {
        try await refusing {
            try await api.authorized(.post, "/user/trunk/gacha", as: TrunkGachaResult.self)
        }
    }

    /// はじめての硬貨（硬貨が始まる前から居る人に一度だけ 10 枚）。配ったかどうかは `granted`。
    /// 断り（4xx）も `Refused` に包まずそのまま返す——呼ぶ側（`TrunkWelcome`）は失敗をみな「印を残さない」で扱う
    func welcome() async throws -> TrunkWelcomeResult {
        try await api.authorized(.post, "/user/trunk/welcome", as: TrunkWelcomeResult.self)
    }

    private struct RewardBody: Encodable { let kind: String }

    /// アイコン・カバーを初めて設定したお礼（それぞれ一度だけ 3 枚）。答えの形ははじめての硬貨と同じ。
    /// 断り（4xx）も包まずそのまま返す——呼ぶ側（`ProfileReward`）は失敗をみな「知らせない」で扱う
    func reward(_ kind: ProfileReward.Kind) async throws -> TrunkWelcomeResult {
        try await api.authorized(.post, "/user/trunk/reward", body: RewardBody(kind: kind.rawValue), as: TrunkWelcomeResult.self)
    }

    /// 付ける部品を全部まとめて送る（外した場所は null）
    func equip(_ equipped: TrunkEquipped) async throws -> TrunkState {
        try await refusing {
            try await api.authorized(.put, "/user/trunk/equip", query: Self.sides, body: equipped, as: TrunkState.self)
        }
    }

    /// 手持ちから削除（貼ったものは消せない）
    func remove(_ id: String) async throws -> TrunkState {
        try await refusing {
            try await api.authorized(.delete, "/user/trunk/labels/\(encoded(id))", query: Self.sides, as: TrunkState.self)
        }
    }

    private struct RerollBody: Encodable { let n: Int }

    /// 作り直す（#706・全員・ラベルごとに3回）。`n` は何回目か（1〜3）——サーバーは同じ回の送り直しを二度数えない。
    /// 新しい種は応答のラベルの `seed`、候補は `candidates`（`cs`）
    func reroll(_ id: String, n: Int) async throws -> TrunkState {
        try await refusing {
            try await api.authorized(.post, "/user/trunk/labels/\(encoded(id))/reroll", query: Self.sides, body: RerollBody(n: n),
                                     as: TrunkState.self)
        }
    }

    /// 好きなデザインで作る（#706）。使える回数を1つ使う（同じデザインの送り直しは使わない）
    func custom(_ id: String, _ custom: TrunkLabelCustom) async throws -> TrunkState {
        try await refusing {
            try await api.authorized(.post, "/user/trunk/labels/\(encoded(id))/custom", query: Self.sides, body: custom, as: TrunkState.self)
        }
    }

    private struct ChooseBody: Encodable { let seed: Int }

    /// 候補（またはいまの図柄）を選ぶ
    func choose(_ id: String, seed: Int) async throws -> TrunkState {
        try await refusing {
            try await api.authorized(.post, "/user/trunk/labels/\(encoded(id))/reroll/choose", query: Self.sides,
                                     body: ChooseBody(seed: seed), as: TrunkState.self)
        }
    }

    private struct ModelBody: Encodable { let model: String }

    func setModel(_ model: TrunkModel) async throws -> TrunkState {
        try await refusing {
            try await api.authorized(.put, "/user/trunk/model", query: Self.sides, body: ModelBody(model: model.rawValue), as: TrunkState.self)
        }
    }

    private struct SettingsBody: Encodable { let receiveLabels: Bool }

    func setReceiveLabels(_ on: Bool) async throws -> TrunkState {
        try await refusing {
            try await api.authorized(.put, "/user/trunk/settings", query: Self.sides, body: SettingsBody(receiveLabels: on), as: TrunkState.self)
        }
    }

    // MARK: 人のトランク（2026-10-18）

    /// `PUT /user/trunk/settings { showTrunk }` の本文（**送るのはこの1項目だけ**。ほかの設定は変えない）
    struct ShowTrunkBody: Encodable, Equatable { let showTrunk: Bool }

    /// ほかの人にトランクを見せるか（オフの間は人の口が 404）
    func setShowTrunk(_ on: Bool) async throws -> TrunkState {
        try await refusing {
            try await api.authorized(.put, "/user/trunk/settings", query: Self.sides, body: ShowTrunkBody(showTrunk: on), as: TrunkState.self)
        }
    }

    /// `PUT /user/trunk/settings { tagPicks }` の本文。**枠の選びを全部まとめて送る**（`[]` で全部おまかせ）
    struct TagPicksBody: Encodable, Equatable { let tagPicks: [String] }

    /// 手荷物タグの枠ごとの選びを置く（全部まとめて置き換える）。
    /// 貼っていない・地名の無い・同じ地名のラベルは 409（`tagPickNotStuck`・`tagPickNoPlace`・`tagPickDuplicate`）
    func setTagPicks(_ picks: [TrunkTagPick]) async throws -> TrunkState {
        try await refusing {
            try await api.authorized(.put, "/user/trunk/settings", query: Self.sides,
                                     body: TagPicksBody(tagPicks: TrunkTagPick.normalized(picks).map(\.wire)), as: TrunkState.self)
        }
    }

    /// `PUT /user/trunk/settings { ticket }` の本文。**外すときは `null` を書く**（項目を落とすと「変えない」になる）
    struct TicketBody: Encodable, Equatable {
        let ticket: TrunkTicket?

        private enum CodingKeys: String, CodingKey { case ticket }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            if let ticket { try c.encode(ticket, forKey: .ticket) } else { try c.encodeNil(forKey: .ticket) }
        }
    }

    /// わたしの乗車券をサーバーに置く（人のトランクの中に出す1枚）。nil で外す。
    /// 写真が本人の公開写真でなければ 409 `ticketNotPublic`・字の形が違えば 400 `badTicket`
    func setTicket(_ ticket: TrunkTicket?) async throws -> TrunkState {
        try await refusing {
            try await api.authorized(.put, "/user/trunk/settings", query: Self.sides, body: TicketBody(ticket: ticket), as: TrunkState.self)
        }
    }

    /// 人のトランク（`GET /users/{uid}/trunk`・ログインした人だけ）。
    /// **見せていない（404）は nil**——見せない設定・ブロック・退会・行が無いを、サーバーは区別せずに返すので、
    /// 画面も区別しない（段ごと出さない）。人の id の形でない値は要求を出さずに nil（サーバーも 404 にする形）
    func theirs(_ userId: String) async throws -> TheirTrunk? {
        let segment: String
        do { segment = try encoded(userId) } catch { return nil }
        do {
            return try await api.authorized(.get, "/users/\(segment)/trunk", query: Self.sides, as: TheirTrunk.self)
        } catch let APIError.server(status, _) where status == 404 {
            return nil
        }
    }
}
