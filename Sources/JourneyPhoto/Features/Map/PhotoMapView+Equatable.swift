import SwiftUI

/// 地図を、**親（`RootView`）が描き直されただけでは描き直さない**（理由は `GalleryView+Equatable` と同じ）。
/// 地図は一度開くと下のタブが持ち続けるので、**ほかのタブにいる間も**、親が動くたびに body が走ってしまう。
///
/// 比べるのは描く中身を変える値（未読の数・受信箱の未読）だけ。`onOpenNotifications`・`onPost` は中身がいつも同じなので比べない。
/// 地図自身の状態の変化と、外側に付いた `.id(mapStackId)` では、今までどおり描き直す
extension PhotoMapView: Equatable {
    nonisolated static func == (lhs: PhotoMapView, rhs: PhotoMapView) -> Bool {
        lhs.drawnInputs == rhs.drawnInputs
    }

    /// 親から渡される値のうち、描く中身を変えるもの（ホームと同じ形）
    nonisolated var drawnInputs: GalleryViewInputs {
        GalleryViewInputs(unread: unread, messagesUnread: messagesUnread)
    }
}
