import Foundation

/// 行きたい場所を全部選んだ状態で旅行プランを作るときの、はじめに選んでおく場所（2026-12-11 札 #875 の3・`WishlistTripCreateCover`）。
/// 並びと名前は作る流れの①の「行きたい場所」のタブと同じ（`TripPlanText.choices` → `TripDraft.place`）。数は作る流れの上限まで
enum WishlistTripStart {

    static func places(wishlistKeys: Set<String>, places: [DerivedSpot.Place], index: [OfficialSpot]) -> [TripDraft.Place] {
        TripPlanText.choices(wishlistKeys: wishlistKeys, places: places, index: index)
            .prefix(TripPicker.pickMax)
            .map { TripDraft.place(for: $0.item, index: index, places: places) }
    }

    /// 選べる行きたい場所の数（`places` と同じ数え方・上限の前）。上限を超えたときの1行（`overflowNotice`）に使う
    static func count(wishlistKeys: Set<String>, places: [DerivedSpot.Place], index: [OfficialSpot]) -> Int {
        TripPlanText.choices(wishlistKeys: wishlistKeys, places: places, index: index).count
    }

    /// 上限より多いときに日付の段に出す1行（選んだ数と、ほかを選べる所）。上限までなら nil
    static func overflowNotice(total: Int) -> String? {
        guard total > TripPicker.pickMax else { return nil }
        let n = TripPicker.pickMax
        return L("\(n)か所を選びました。ほかは「行き先を選ぶ」で選べます",
                 "\(Plural.count(n, "place")) picked. You can choose others in Choose places.")
    }
}

/// マイページの行きたい場所のタブの言葉（2026-12-11 札 #875・12-02 の決定）
enum MyPageWishlistText {
    /// 一覧の先頭のボタン。押すと行きたい場所を全部選んだ状態で日付の画面
    static var makeTrip: String { L("この中から旅行プランを作る", "Make a trip plan from these") }
}
