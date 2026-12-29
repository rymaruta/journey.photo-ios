import SwiftUI

/// 旅の見直しの画面を開く部品（ホームの札、「1年前」の輪、帰ってきた旅行プランで同じ・2026-12-28）。
/// 閉じきってから次を開く: 投稿したなら旅の一冊、「1枚ずつ直す」なら投稿の画面。閉じただけなら何も変わらない
private struct TripReviewCover: ViewModifier {

    @Binding var trip: LibraryTrip?
    let name: (LibraryTrip) -> String?
    let spots: [OfficialSpot]
    let onClosed: () -> Void

    @State private var editing: TripPostPlan?

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $trip, onDismiss: {
            let plan = editing
            editing = nil
            onClosed()
            if let plan { TabRouter.shared.openTripUpload(plan) } else { TripPostCenter.shared.openWaiting() }
        }) { trip in
            TripDraftReviewView(trip: trip, name: name(trip), spots: spots, mode: .post(onEdit: { editing = $0 }))
        }
    }
}

extension View {
    func tripReview(_ trip: Binding<LibraryTrip?>, spots: [OfficialSpot] = [], onClosed: @escaping () -> Void = {},
                    name: @escaping (LibraryTrip) -> String?) -> some View {
        modifier(TripReviewCover(trip: trip, name: name, spots: spots, onClosed: onClosed))
    }
}
