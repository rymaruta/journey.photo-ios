import Foundation

/// 旅の見直しの画面（`TripDraftReviewView`）で決めたことを、投稿の1つのモデルに入れる（2026-12-28）。
/// 見直しからそのまま送る道（`TripPoster`）と、「1枚ずつ直す」で投稿の画面を開く道（`UploadView`）が同じここを通る
extension UploadViewModel {

    /// 本物の口をつないだモデル（投稿の画面と、画面を開かずに送る `TripPoster`）
    static func app(api: APIClient) -> UploadViewModel {
        let model = UploadViewModel(
            // 見本の通信（UI テスト）では本体も端末の中の答え手へ（`UploadService.app`・ふだんは背景の転送）
            uploads: UploadService.app(api: api),
            albums: AlbumService(api: api),
            photos: PhotoService(api: api),
            discovery: DiscoveryService(api: api)
        )
        // 一緒に行った人（最高の案 21h）を、上がった写真ごとに付ける口
        model.companionService = CompanionService(api: api)
        return model
    }

    /// 旅の写真を読み込み、見直しで決めた撮影地、ひとこと、公開範囲、一冊の束を入れる。
    /// - Returns: 1枚でも並んだか（読めなかった写真は `unreadableLibraryIds`）
    @discardableResult
    func loadTrip(_ plan: TripPostPlan) async -> Bool {
        await loadLibraryAssets(plan.shotIds, trip: plan.trip, places: plan.places)
        guard !items.isEmpty else { return false }
        tripPlan = plan
        joinTripBook(plan.groupId)
        chooseVisibility(published: plan.published, audience: plan.audience)
        let word = plan.word.trimmingCharacters(in: .whitespacesAndNewlines)
        // 並びは日時順。先頭の写真に、旅に1つのひとことを入れる
        if !word.isEmpty, items[0].caption.isEmpty { items[0].caption = word }
        return true
    }

    /// 写真の位置から引いている地名を、`seconds` 秒だけ待つ（観光スポットに当たらなかった写真の町の名前）。
    /// 待たずに送ると、先に上がる写真ほど撮影地が空のままになる。引けなければ今までどおり座標だけを送る
    func waitForPlaceNames(seconds: Double) async {
        let tasks = Array(placeTasks.values)
        guard !tasks.isEmpty else { return }
        _ = await AsyncTimeout.firstWithin(seconds: seconds) { () async -> Bool? in
            for task in tasks { await task.value }
            return true
        }
    }
}

extension PendingPhoto {
    /// 決まっている撮影地を入れる。座標の決まりは撮影地の欄で選んだときと同じ
    /// （観光スポットの近くで撮った写真は写真の位置、遠い写真と位置の無い写真は観光スポットの位置・`PlaceCoordsRule`）
    mutating func take(_ place: TripShotPlace) {
        pickedSpot = place.spot
        pickedCoords = place.spot.map { PlaceCoordsRule.coordsForPickedSpot($0.coords, photo: prepared.coords) } ?? place.coords
        location = place.name
    }
}
