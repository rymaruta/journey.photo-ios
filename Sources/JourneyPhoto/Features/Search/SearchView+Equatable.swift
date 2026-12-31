import SwiftUI

/// 探すを、**親（`RootView`）が描き直されただけでは描き直さない**（理由は `GalleryView+Equatable` と同じ）。
/// 下のタブは一度開いた画面を持ち続けるので、**ホームや地図にいる間も**、親が動くたびに探すの body が走ってしまう。
///
/// 比べるのは描く中身を変える値（未読の数・受信箱の未読）だけ。`onOpenNotifications` は中身がいつも同じなので比べない。
/// 探す自身の状態の変化では、今までどおり描き直す
extension SearchView: Equatable {
    nonisolated static func == (lhs: SearchView, rhs: SearchView) -> Bool {
        lhs.drawnInputs == rhs.drawnInputs
    }

    /// 親から渡される値のうち、描く中身を変えるもの（ホームと同じ形）
    nonisolated var drawnInputs: GalleryViewInputs {
        GalleryViewInputs(unread: unread, messagesUnread: messagesUnread)
    }
}
