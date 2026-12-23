import Foundation

/// 人のページで押した操作の失敗（2026-12-23 判断、札 #1055）。押した操作を覚えておき、「もう一度」で**同じ向き**に送り直す
struct ProfileActionFailure: Equatable {
    enum Action: Equatable {
        /// `true` はフォローする、`false` は外す
        case follow(Bool)
        case block
    }

    let action: Action
    /// わけ（圏外、ログイン切れ、サーバーの断り）。見出しと同じ文なら出さない
    let reason: String?

    init(_ action: Action, reason: String? = nil) {
        self.action = action
        self.reason = reason == Self.title(action) ? nil : reason
    }

    init(_ action: Action, error: Error) {
        self.init(action, reason: (error as? LocalizedError)?.errorDescription)
    }

    var title: String { Self.title(action) }
    /// 読み上げで知らせる文
    var spoken: String { [title, reason].compactMap { $0 }.joined(separator: L("。", ". ")) }

    private static func title(_ action: Action) -> String {
        switch action {
        case .follow(let wanted): return HomeSuggestedPeopleView.followFailed(wanted: wanted)
        case .block: return BlockConfirmationText.failed
        }
    }
}

/// 札の中身に何を出すか（読み込み、失敗、ブロック中、0枚、写真）。画面を建てずに確かめる
enum UserProfileContent: Equatable {
    case error(String)
    /// ブロックしている人（2026-12-23 判断、札 #1055）。前は「公開された写真はまだありません」と出ていた
    case blocked
    case photosFailed
    case loading
    case empty
    case photos

    /// - Parameter shown: 画面に並べる写真の数（見せない写真を落としたあと）
    static func resolve(errorMessage: String?, isBlocked: Bool,
                        photoCount: ProfileLine.PhotoCount, fetched: Int, shown: Int) -> UserProfileContent {
        if let errorMessage { return .error(errorMessage) }
        // ブロック中かは端末が知っているので、写真を読み終えるのも、読めたかも待たない
        if isBlocked { return .blocked }
        // **取れなかったのを「まだありません」と言わない**（数の札も「—」）
        if fetched == 0 && photoCount == .failed { return .photosFailed }
        guard shown == 0 else { return .photos }
        // 読み終えるまで（ブロックを解いて読み直す間も）「まだありません」と言わない。
        // 0枚と分かっている頁の読み直しでは、案内を消さない
        return photoCount == .pending ? .loading : .empty
    }
}
