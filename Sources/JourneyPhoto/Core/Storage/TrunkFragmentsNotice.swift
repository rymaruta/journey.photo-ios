import Foundation

/// かけらを硬貨に替えた知らせ（2026-11-29 判断（札 #763））。サーバーが残ったかけらを硬貨に替えると、
/// `GET /user/trunk` の `fragmentsConverted` に替えた時刻が載る。トランクを開いたとき、その時刻ごとに1回だけ出す。
///
/// - 出したかの印は人（uid）ごとに端末へ控える（`trunk.fragmentsConverted.seen.<uid>` に時刻）。退会で消す（`AccountLocalData`）
/// - 足せた硬貨が 0 枚（99 枚の上限）の回は出さない（「硬貨 0 枚にしました」と言わない）
/// - 端末を替えると、もう一度出ることがある（印は端末にだけある）
enum TrunkFragmentsNotice {
    nonisolated static func key(_ userId: String) -> String { "trunk.fragmentsConverted.seen.\(userId)" }

    static func shouldShow(_ converted: TrunkFragmentsConverted?, userId: String?, defaults: UserDefaults = .standard) -> Bool {
        guard let converted, let userId, converted.coins > 0, converted.fragments > 0 else { return false }
        return defaults.string(forKey: key(userId)) != converted.at
    }

    static func noteShown(_ converted: TrunkFragmentsConverted, userId: String?, defaults: UserDefaults = .standard) {
        guard let userId else { return }
        defaults.set(converted.at, forKey: key(userId))
    }

    nonisolated static func removeData(for userId: String, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key(userId))
    }
}
