import Foundation

/// プロフィールの「旅の記録」の数。数え方は `TravelDistance`・`TravelRoute` のままで、ここは**どの写真から数えるか**だけを決める:
///
/// - **マイページ**: 自分の写真すべて（`myPhotos()`・下書きも入る）
/// - **人のページ**: その人の公開写真だけ（`PhotoTrip.isPublic`・2026-10-16 判断）。見ている人がフォロワーなら
///   限定の写真も手元に混ざるので、入れると見る人によって数が変わる。**ブロックの関係なら何も作らない**。
///   出すのは国と距離の数だけで、旅の一冊・線・地図は本人にしか見せない（2026-12-31 owner）
enum ProfileTravelRecord {

    /// 旅の記録の数（`TravelRecordView` に渡すもの）
    struct Summary: Equatable {
        /// 写真をつないだ距離（km）
        let kilometers: Double
        /// 訪れた国・地域（初めて訪れた順）
        let countries: [String]
        /// 線の点（距離と同じ写真・同じ順）
        let coordinates: [Photo.Coords]
        /// 一番古い写真の年
        let firstYear: Int?

        /// 2026-10-28 判断（マイページの送りの重さ）: 距離・線・最初の年は**同じ写真を同じ古い順に並べたもの**
        /// から作るので、並べ替えは1回にする（以前は `total`・`coordinates`・`firstYear` がそれぞれ並べ直していた）。
        /// 答えは `TravelDistance.total`・`TravelRoute.coordinates`・`TravelRoute.firstYear` と同じ（テストで見張る）
        init(photos: [Photo]) {
            let dated = TravelRoute.datedOldestFirst(photos)
            kilometers = TravelDistance.connect(dated)
            countries = TravelRoute.countriesInOrder(photos)
            coordinates = dated.compactMap(\.coords)
            firstYear = TravelRoute.firstYear(ofDatedOldestFirst: dated)
        }

        /// **0 のものは出さない**（マイページの決まり）。国も距離も無ければ節ごと出さない
        /// （板 UserProfile F33「無ければ節ごと出さず、灰色の空き地も置かない」）
        var isEmpty: Bool { countries.isEmpty && !(kilometers > 0) }
    }

    /// 人のページで旅の記録を作ってよい写真（2026-10-16 判断・上の注記）。
    /// - Parameter blocked: 見ている人がこの人をブロックしている。**何も返さない**
    static func othersPhotos(_ photos: [Photo], blocked: Bool) -> [Photo] {
        guard !blocked else { return [] }
        return photos.filter(PhotoTrip.isPublic)
    }

    /// 人のページの旅の記録の数
    static func othersSummary(_ photos: [Photo], blocked: Bool) -> Summary {
        Summary(photos: othersPhotos(photos, blocked: blocked))
    }

    // MARK: - 数え方の説明（押すと出る）

    /// 国・地域の数え方
    static var countriesNote: String {
        L("撮影地に国や地域の名前がある写真だけを数えています。",
          "Counts only photos whose location names a country or region.")
    }

    /// 距離の数え方。画面の名前は「旅した距離」なので、**実際の道のりではない**ことを必ず書く（指示書 8-3）
    static var distanceNote: String {
        L("撮影地の分かる写真を、古い順に直線で結んだ合計です。実際の道のりではありません。",
          "The straight-line total between photos that have coordinates, oldest first. Not the route you actually travelled.")
    }
}
