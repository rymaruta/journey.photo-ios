import Foundation

/// 行きたい場所を全部選んだ状態で旅行プランを作るときの、はじめに選んでおく場所（2026-12-11 札 #875 の3・`WishlistTripCreateCover`）。
/// 並びと名前は作る流れの①の「行きたい場所」のタブと同じ（`TripPlanText.choices` → `TripDraft.place`）。数は作る流れの上限まで
enum WishlistTripStart {

    static func places(wishlistKeys: Set<String>, places: [DerivedSpot.Place], index: [OfficialSpot]) -> [TripDraft.Place] {
        TripPlanText.choices(wishlistKeys: wishlistKeys, places: places, index: index)
            .prefix(TripPicker.pickMax)
            .map { TripDraft.place(for: $0.item, index: index, places: places) }
    }
}

/// マイページの行きたい場所のタブの言葉（2026-12-11 札 #875・12-02 の決定）
enum MyPageWishlistText {
    /// 一覧の先頭のボタン。押すと行きたい場所を全部選んだ状態で日付の画面
    static var makeTrip: String { L("この中から旅行プランを作る", "Make a trip plan from these") }
}
