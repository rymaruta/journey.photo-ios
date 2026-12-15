import Foundation

/// 旅の一冊の「その日のことば」のサーバーの口（`api-user/src/dayWords.ts`・`daywords#<uid>`）。
///
/// **本人だけの行。** 行 ID は JWT の `sub` からしか作らないので、他人のことばは読めない。
/// 鍵はその日の日付（`YYYY-MM-DD`・`DayWords.key`）。空の文を送るとその日の分が消える。
/// 応答はいつもサーバーの全部の分（`{ words }`）なので、画面はそれで置き換える。
struct DayWordsService {

    private let api: APIClient

    init(api: APIClient) {
        self.api = api
    }

    private struct Words: Decodable { let words: [String: String] }
    private struct Body: Encodable { let text: String }

    /// 自分のことばを全部（日付 → 文）
    func myWords() async throws -> [String: String] {
        try await api.authorized(.get, "/user/day-words", as: Words.self).words
    }

    /// その日のことばを残す（空なら消す・`PUT /user/day-words/{day}`）。応答はサーバーの全部の分
    @discardableResult
    func save(day: String, text: String) async throws -> [String: String] {
        guard DayWords.isDayKey(day) else { throw APIError.invalidIdentifier }
        return try await api.authorized(.put, "/user/day-words/\(day)", body: Body(text: text), as: Words.self).words
    }
}
