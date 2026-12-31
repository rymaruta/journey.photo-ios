import Foundation

/// API のパスに入れる ID・トークンを確かめる。
///
/// 🔴 **英数字・`-`・`_` だけを通す。** `.urlPathAllowed` の符号化は `/` と `.` を通すので、`../user/account` のような値で
/// 写真の削除が別の口（`DELETE /user/account`）に化けうる。サーバーが配る ID（UUID、`story-<UUID>`、base64url の招待、`sp_<16進>`）は
/// どれもこの形に収まる。合わない値は要求を出さずに失敗にする（`APIError.invalidIdentifier`）。
///
/// 使わない口: 行きたい場所（`/user/spots/{slug}`）の鍵は日本語の地名を含む（`SavedSpotService.unsave`）
enum PathID {

    /// 長さの上限。いちばん長い `story-<UUID>` でも 42 文字。余裕を見て決める
    static let maxLength = 128

    static func isSafe(_ value: String) -> Bool {
        guard !value.isEmpty, value.utf8.count <= maxLength else { return false }
        return value.utf8.allSatisfy { byte in
            (byte >= 0x30 && byte <= 0x39)      // 0-9
                || (byte >= 0x41 && byte <= 0x5A) // A-Z
                || (byte >= 0x61 && byte <= 0x7A) // a-z
                || byte == 0x2D || byte == 0x5F   // - _
        }
    }

    /// パスに入れてよい値ならそのまま返す。合わなければ投げる
    static func segment(_ value: String) throws -> String {
        guard isSafe(value) else { throw APIError.invalidIdentifier }
        return value
    }
}
