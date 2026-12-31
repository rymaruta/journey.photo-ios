import SwiftUI

/// ホームの上の札を、**ホーム（`GalleryView`）が描き直されただけでは描き直さない**。渡す写真の並びは毎回作り直す配列なので、
/// SwiftUI の比べ方では中身が同じでも「違う」になる。
///
/// 比べるのは、描く中身を変える値（`HomeTopCardViewInputs`）だけ。`seasonShelf`（`@Binding`）は書くだけなので比べない。
/// 札自身の状態が変わったときは、今までどおり描き直す
extension HomeTopCardView: Equatable {
    nonisolated static func == (lhs: HomeTopCardView, rhs: HomeTopCardView) -> Bool {
        let same = lhs.drawnInputs == rhs.drawnInputs
        // 違ったら、どの値が違ったかを数える（UI テストのときだけ・`PerfChangeLog.noteDifferences`）
        if !same { PerfChangeLog.noteDifferences("HomeTopCardView", lhs.drawnInputs, rhs.drawnInputs) }
        return same
    }

    /// 親から渡される値のうち、描く中身を変えるもの
    nonisolated var drawnInputs: HomeTopCardViewInputs {
        HomeTopCardViewInputs(themePhotos: themePhotos, myPhotos: myPhotos, postedPhotos: postedPhotos, myPhotosKnown: myPhotosKnown,
                              reloadToken: reloadToken, friendPhotos: friendPhotos, followingIds: followingIds,
                              scrolledAway: scrolledAway, inviteCensus: inviteCensus)
    }
}

/// 上の札が親から受け取る値のうち、描く中身を変えるもの（`HomeTopCardView` の `==` が比べる・書くだけの口は入れない）
struct HomeTopCardViewInputs: Equatable {
    let themePhotos: [Photo]
    let myPhotos: [Photo]
    let postedPhotos: [Photo]
    let myPhotosKnown: Bool
    let reloadToken: Int
    let friendPhotos: [Photo]
    let followingIds: Set<String>
    let scrolledAway: Bool
    let inviteCensus: FirstPhotoInvite.Census
}
