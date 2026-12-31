import Foundation

/// プロフィールの「旅の記録」の中身。**マイページと人のページで同じ作り方**で、ここは**どの写真から作るか**だけを決める:
///
/// - **マイページ**: 自分の写真すべて（下書きも入る）
/// - **人のページ**: 🔴 **その人の公開写真だけ**（`PhotoTrip.isPublic`）。フォロワー限定や親しい友達の写真を数に入れると、その人の公の実績に
///   限定の撮影地が入り、見る人によって数が変わる。**ブロックの関係なら何も作らない**。自分専用の口や、その人の端末にしか無いものは使わない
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

        /// 2026-10-28 判断（マイページの送りの重さ）: 距離・線・最初の年は**同じ写真を同じ古い順に並べたもの**から
        /// 作るので、並べ替えは1回にする。答えは `TravelDistance.total`・`TravelRoute.coordinates`・
        /// `TravelRoute.firstYear` と同じ（テストで見張る）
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

    /// 人のページで旅の記録を作ってよい写真（上の注記）。
    /// - Parameter blocked: 見ている人がこの人をブロックしている。**何も返さない**
    static func othersPhotos(_ photos: [Photo], blocked: Bool) -> [Photo] {
        guard !blocked else { return [] }
        return photos.filter(PhotoTrip.isPublic)
    }

    /// 人のページの旅の記録の数
    static func othersSummary(_ photos: [Photo], blocked: Bool) -> Summary {
        Summary(photos: othersPhotos(photos, blocked: blocked))
    }

    /// 人の旅の棚。一冊と、**一冊の写真に個別ページが在るか**を一緒に持つ（開く入口が自分で
    /// 「全部ある」と決めない——限定公開・下書きの写真の個別ページへ案内しない）
    struct OthersShelf {
        let trips: [TripBook.Trip]
        /// 個別ページが在る写真（公開写真だけ）
        private let pageIds: Set<String>

        init(trips: [TripBook.Trip], publicPhotos: [Photo]) {
            self.trips = trips
            self.pageIds = Set(publicPhotos.map(\.id))
        }

        /// 写真に個別ページが在るか（`TripBookView.isPublic` に渡す）
        func hasPage(_ photo: Photo) -> Bool { pageIds.contains(photo.id) }
    }

    /// 人のページの旅の棚（公開写真だけをマイページの棚と同じ規則で束ねた一冊と、個別ページの在る写真）
    static func othersShelf(_ photos: [Photo], blocked: Bool,
                            timeZone: TimeZone = .current) -> OthersShelf {
        let shown = othersPhotos(photos, blocked: blocked)
        return OthersShelf(trips: TripBook.shelfTrips(from: shown, timeZone: timeZone), publicPhotos: shown)
    }

    // MARK: - 数え方の説明（押すと出る）

    /// 国・地域の数え方。人のページは公開写真だけを数えると言う。
    ///
    /// 2026-12-10 判断（長い説明の移し先・owner「過剰な説明はプライバシーポリシーとかなどの方に移設したい」）:
    /// 「地名から国を推測はしません」と「国名を足すと増えます」は、知らなくても困らない仕組みの話なので消し、何を数えたかだけ言う
    static func countriesNote(isMine: Bool) -> String {
        if isMine {
            return L("撮影地に国や地域の名前がある写真だけを数えています。",
                     "Counts only photos whose location names a country or region.")
        }
        return L("公開されている写真のうち、撮影地に国や地域の名前がある写真だけを数えています。",
                 "Counts only public photos whose location names a country or region.")
    }

    /// 距離の数え方。画面の名前は「旅した距離」（札 #794 でそろえた）なので、ここで**実際の道のりではない**ことを必ず
    /// 書く（指示書 8-3）。2026-12-10 判断: かっこの中の細かい点（撮っていない区間、約1kmの丸め）は消した
    static func distanceNote(isMine: Bool) -> String {
        if isMine {
            return L("撮影地の分かる写真を、古い順に直線で結んだ合計です。実際の道のりではありません。",
                     "The straight-line total between photos that have coordinates, oldest first. Not the route you actually travelled.")
        }
        return L("撮影地の分かる公開写真を、古い順に直線で結んだ合計です。実際の道のりではありません。",
                 "The straight-line total between public photos that have coordinates, oldest first. Not the route actually travelled.")
    }
}
