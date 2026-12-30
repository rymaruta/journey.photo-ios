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
        model.announceToGroup = { groupId, saved in
            let ids = GroupAlbumRules.announced(saved)
            guard !ids.isEmpty else { return }
            Task { _ = try? await GroupService(api: api).openAlbum(groupId, addedPhotoIds: ids) }
        }
        return model
    }

    /// 旅の写真を読み込み、見直しで決めた撮影地、ひとこと、公開範囲、一冊の束を入れる。
    /// - Returns: 1枚でも並んだか（読めなかった写真は `unreadableLibraryIds`）
    @discardableResult
    func loadTrip(_ plan: TripPostPlan) async -> Bool {
        await loadLibraryAssets(plan.shotIds, plan: plan)
        guard !items.isEmpty else { return false }
        let word = plan.word.trimmingCharacters(in: .whitespacesAndNewlines)
        // 並びは日時順。先頭の写真に、旅に1つのひとことを入れる
        if !word.isEmpty, items[0].caption.isEmpty { items[0].caption = word }
        return true
    }

    /// 送り始める前に、この投稿の旅を**いま並んでいる写真と文**に合わせる（2026-12-29）。見直しのときのままだと、
    /// 「1枚ずつ直す」で外した写真や直す前のひとことが、送っている間の一冊に出ていた。
    /// 旅の写真が1枚も残っていなければ、旅の投稿ではない（一冊を開かず、札も下ろさない）
    func settleTripPlan() {
        guard var plan = tripPlan else { return }
        let ids = items.compactMap(\.libraryId)
        // 途中まで上がった旅の残りを、直して送り直す回。旅の写真がもう残っていなくても、同じ一冊の続き
        let continues = plan.hasPosted
        guard continues || !Set(plan.trip.shots.map(\.id)).isDisjoint(with: ids) else {
            // 旅でない写真を、旅の一冊に入れない。写真ごとに見せていた欄は、1組に畳まない（先頭の撮影地で上書きされる）
            if items.count > 1 { writesPerPhoto = true }
            endDraftTrip()
            return
        }
        plan.shotIds = ids
        // 旅のひとことを書かずに写真ごとの説明を書いた回は、先頭の説明を旅のひとことと呼ばない
        // （残りだけを送り直す回は、先に上がった写真のひとことのまま）
        let captions = items.map { $0.caption.trimmingCharacters(in: .whitespacesAndNewlines) }
        if !continues { plan.word = plan.word.isEmpty && captions.dropFirst().contains { !$0.isEmpty } ? "" : captions.first ?? "" }
        plan.published = published
        plan.audience = audience
        // 読み込みの途中で並んでいた写真を全部外すと束の印が下りる。残りは同じ一冊へ
        if let groupId { plan.groupId = groupId } else { joinTripBook(plan.groupId) }
        tripPlan = plan
    }

    /// 並んでいる旅の写真のうち、編集した分の、編集後の絵（帯のサムネ）と縦横比。送っている間の一冊に出す（`TripPostCenter.edited`）
    var editedTripShots: [String: TripPostCenter.EditedShot] {
        var shots: [String: TripPostCenter.EditedShot] = [:]
        for item in items where !item.recipe.isIdentity {
            guard let id = item.libraryId else { continue }
            shots[id] = .init(image: item.editedPreview, ratio: item.editedRatio)
        }
        return shots
    }

    /// 帯の編集後の絵を描き終えるまで待つ
    func waitForStripRenders() async {
        for render in items.map(\.id).compactMap(stripRender) { await render.value }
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

extension TripPostPlan {
    /// 位置を付けない写真の全部。見直しで選ばなかった家の近くの写真も入る（「追加」から足しても、家の位置を付けない）
    var keptOffMap: Set<String> { withoutLocation.union(trip.nearHomeIds) }

    /// 読んだ写真1枚に、旅の側で分かっていることを入れる（撮影日が無ければ写真アプリの日、家の近くなら位置を外す）
    func settled(_ made: ImagePreparer.Prepared, id: String) -> ImagePreparer.Prepared {
        var prepared = made
        if let shot = trip.shots.first(where: { $0.id == id }) {
            prepared = ImagePreparer.fillingTakenDate(prepared, takenAt: shot.date, timeZone: trip.timeZone)
        }
        return keptOffMap.contains(id) ? prepared.withoutLocation() : prepared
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
