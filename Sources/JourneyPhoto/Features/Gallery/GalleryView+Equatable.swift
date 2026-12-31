import SwiftUI

/// ホームを、**親（`RootView`）が描き直されただけでは描き直さない**。毎回新しく作られる閉包（`onOpenNotifications`）は
/// 比べられず、いつも「違う」になって、札や格子のマスまで描き直していた。
///
/// 比べるのは、描く中身を変える値（`GalleryViewInputs`）だけ。`onOpenNotifications` は中身がいつも同じなので比べない。
/// ホーム自身の状態の変化では、今までどおり描き直す
extension GalleryView: Equatable {
    nonisolated static func == (lhs: GalleryView, rhs: GalleryView) -> Bool {
        lhs.drawnInputs == rhs.drawnInputs
    }

    /// 親から渡される値のうち、描く中身を変えるもの
    nonisolated var drawnInputs: GalleryViewInputs {
        GalleryViewInputs(unread: unread, messagesUnread: messagesUnread)
    }
}

/// ホームが親から受け取る値のうち、描く中身を変えるもの（`GalleryView` の `==` が比べる・閉じた処理は入れない）
struct GalleryViewInputs: Equatable {
    let unread: Int
    let messagesUnread: Bool
}
