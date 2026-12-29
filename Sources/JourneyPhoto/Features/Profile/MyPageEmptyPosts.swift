import SwiftUI

/// マイページの「投稿」のタブで、写真が1枚も無いとき。
///
/// 写真を許可していて端末の写真から旅が見つかっている人には、「旅の記録」のタブへ行く口も出す（2026-12-29）。
/// 登録した直後は、旅がもう棚に並んでいても、はじめに開くこのタブには「まだ写真がありません」しか無かった。
/// **端末の一冊の店を見張るのはこの部品の中だけ**（`MyPageTripsShelf` と同じ。マイページ全体を描き直さない）
struct MyPageEmptyPosts: View {
    @ObservedObject var deviceTrips: DeviceTripShelfStore
    let onPost: () -> Void
    let onShowTrips: () -> Void

    /// 旅の記録に、端末の旅が並んでいるか（投稿は0枚なので、外す旅は無い。許可が無ければ `books` が空）
    static func offersTrips(_ store: DeviceTripShelfStore) -> Bool {
        !PreviewSession.hidesDeviceTrips && !store.books(posted: [], isMine: true).isEmpty
    }

    static var tripsMessage: String { L("端末の写真から、旅が見つかっています。", "We found trips in the photos on your iPhone.") }
    static var tripsTitle: String { L("旅の記録を見る", "See your trips") }

    var body: some View {
        VStack(spacing: 0) {
            EmptyState(title: L("まだ写真がありません", "No photos yet"), message: MyPageEmpty.postsMessage,
                       actionTitle: MyPageEmpty.postTitle, actionIdentifier: "mypage.emptyPost", action: onPost)
            if Self.offersTrips(deviceTrips) {
                EmptyState(icon: nil, message: Self.tripsMessage, actionTitle: Self.tripsTitle,
                           actionIdentifier: "mypage.emptyTrips", actionLook: .outline, action: onShowTrips)
                    // 状態の表示は上下に余白を持つので、2つ続けた分の片方を引く
                    .padding(.top, -JPSpace.xl)
            }
        }
    }
}
