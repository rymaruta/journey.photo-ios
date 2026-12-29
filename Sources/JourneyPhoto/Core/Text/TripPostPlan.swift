import Foundation

/// 写真に付ける撮影地（見直しの画面で決まったもの）。観光スポットなら `spot`、地名の候補なら `coords` を持つ
struct TripShotPlace: Equatable {
    let name: String
    var spot: UploadSpotTarget? = nil
    /// 地名の候補を選んだときの、その地名の座標（約1km）
    var coords: Photo.Coords? = nil

    init(_ spot: UploadSpotTarget) {
        self.name = spot.name
        self.spot = spot
    }

    init(name: String, spot: UploadSpotTarget?, coords: Photo.Coords?) {
        self.name = name
        self.spot = spot
        self.coords = coords
    }
}

/// 見直しの画面で決めた、1回分の旅の投稿（2026-12-28 owner「帰った後にアップする」「いちばん面倒なのは場所や題名や文」）。
///
/// 見直しの画面がそのまま送る（`TripPoster`）ときも、「1枚ずつ直す」で投稿の画面へ渡す（`UploadView`）ときも、同じ1つを使う。
/// 前は写真の id だけを渡していたので、見直しの画面が分けた場所を投稿の画面が地名から引き直していた
struct TripPostPlan: Identifiable, Equatable {
    /// 送っている間の印（できた一冊の画面と知らせが、どの投稿かを見分ける）
    var id = UUID()
    let trip: LibraryTrip
    /// 載せる写真（日時順）
    var shotIds: [String]
    /// 写真の id → 撮影地。無い写真は今までどおり（写真の位置から地名を引く。位置も無ければ撮影地なし）
    var places: [String: TripShotPlace] = [:]
    /// 撮った位置を付けずに載せる写真（家の近くで撮った写真・`LibraryTrip.nearHomeIds`）。`places` に入っていれば、その撮影地は付く
    var withoutLocation: Set<String> = []
    /// 旅の名前（端末の中だけで覚える・`TripBookNames`）
    var name: String = ""
    /// 旅のひとこと。先頭の写真の説明に入れる（サーバーに旅の欄は無い。日ごとの「その日のことば」は本人にしか見えない）
    var word: String = ""
    var published = DevelopTrips.startsPublic
    var audience: Audience = .everyone
    /// 旅の一冊の束の印。同じ旅を前に載せていれば、その印（残りの写真が同じ一冊に入る・`TripBook.groupToContinue`）
    var groupId: String = UploadGrouping.newGroupId(fromTrip: true)

    /// この束でもう1枚でも上がったか（残りを送るのは「続き」・`UploadViewModel.settleTripPlan`）。送り直しても、下書きや控えから
    /// 開き直しても消えない
    var hasPosted = false

    /// 送り終えたら（待たずに）できた一冊を開く投稿か。今日の写真は旅ではないので開かない。1枚では一冊にならない
    var opensBook: Bool { !TodayDraft.isToday(trip) && shotIds.count >= TripBook.minPhotos }
}
