import Foundation

/// 行きたい場所の一覧の「旅行プランに入れる」の決まり（2026-12-11 札 #875 の3、2026-12-30 owner 承認・`WishlistTripEntry`）。
/// 並びと名前は作る流れの①の「行きたい場所」のタブと同じ（`TripPlanText.choices` → `TripDraft.place`）
enum WishlistTripStart {

    /// 押したあとの行き先
    enum Way: Equatable {
        /// まだ終わっていないプランが無い: そのまま新しく作る（日付の段）
        case create
        /// ある: そのプランに入れるか、新しく作るかを選ぶ（`TripAddSheet`）
        case choose
    }

    static func way(openPlans: [TripPlan]) -> Way { openPlans.isEmpty ? .create : .choose }

    /// 旅行プランに入れられる行きたい場所の全部（引けない鍵は落とす）
    static func places(wishlistKeys: Set<String>, places: [DerivedSpot.Place], index: [OfficialSpot]) -> [TripDraft.Place] {
        TripPlanText.choices(wishlistKeys: wishlistKeys, places: places, index: index)
            .map { TripDraft.place(for: $0.item, index: index, places: places) }
    }

    /// 新しく作るときに選んでおく場所（作る流れの上限まで）と、上限を超えたときに日付の段に出す1行
    static func initial(_ all: [TripDraft.Place]) -> (places: [TripDraft.Place], notice: String?) {
        (Array(all.prefix(TripPicker.pickMax)), overflowNotice(total: all.count))
    }

    /// 上限より多いときに日付の段に出す1行（選んだ数と、ほかを選べる所）。上限までなら nil
    static func overflowNotice(total: Int) -> String? {
        guard total > TripPicker.pickMax else { return nil }
        let n = TripPicker.pickMax
        return L("\(n)か所を選びました。ほかは「行き先を選ぶ」で選べます",
                 "\(Plural.count(n, "place")) picked. You can choose others in Choose places.")
    }
}
