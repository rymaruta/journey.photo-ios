import Foundation

/// お知らせの絞り込み。**札はサーバーの種類から作る**（`api-user/src/notify.ts` の `type`）。受け取れない絞り込みを画面に出さない。
///
/// - 「コメント」: コメント、コメントへの返信（`commentreply`）、ストーリーの返信（`storyreply`）、メンション（`storymention`）。
///   どれも「言葉が届いた」もの
/// - 「すべて」だけに出す: 新しいメダル（`badge`）、この写真を見て撮影（`inspired`）、写真の紹介（`storyshare`）。数が少ないので札を増やさない
enum NotificationFilter: String, CaseIterable, Identifiable {
    case all, like, comment, follow

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return L("すべて", "All")
        case .like: return L("いいね", "Likes")
        case .comment: return L("コメント", "Comments")
        case .follow: return L("フォロー", "Follows")
        }
    }

    func matches(_ kind: AppNotification.Kind) -> Bool {
        switch self {
        case .all: return true
        case .like: return kind == .like
        case .comment:
            return kind == .comment || kind == .storyreply || kind == .storymention || kind == .commentreply || kind == .commentmention
        case .follow: return kind == .follow
        }
        // `badge`・`inspired`・`storyshare` は上のどれにも当たらない（「すべて」だけ）
    }
}
