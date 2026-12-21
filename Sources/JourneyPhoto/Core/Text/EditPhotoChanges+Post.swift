import Foundation

/// 写真の編集を、同じ投稿のほかの写真にも入れるときの決まり（2026-12-21）。
///
/// 投稿するときに題と説明を1組だけ書いて全部の写真に写しているので、直すときも同じにする。
/// **送るのは今と同じく、開いた写真で変えた項目だけ。** ほかの写真の触っていない項目には触らない
extension EditPhotoChanges {

    /// 送る1枚と、その中身
    struct Job {
        let photo: Photo
        let patch: PhotoPatch
    }

    /// 撮影地も一緒に入れてよいか。**ほかの写真の撮影地が全部、開いた写真の元の撮影地と同じときだけ**
    /// ——何か所も回った投稿で、1枚の撮影地を直したら全部がその場所になる、をしない
    static func sharesPlace(_ photo: Photo, others: [Photo]) -> Bool {
        others.allSatisfy {
            !EditPlaceRules.changedByUser(openedLocation: photo.location, currentLocation: $0.location ?? "")
        }
    }

    /// 「すべてに反映」を入れて始めるか。**題と説明が全部の写真で同じ**（投稿のときに1組だけ書いた）ときだけ。
    /// 写真ごとに書き分けた投稿では切って始める——1枚の題を直しただけで、ほかの写真の題が消えない
    static func startsApplyingToPost(_ photo: Photo, others: [Photo]) -> Bool {
        others.allSatisfy {
            LocalizedEdit.titleField($0.title) == LocalizedEdit.titleField(photo.title)
                && LocalizedEdit.descriptionField($0.description) == LocalizedEdit.descriptionField(photo.description)
        }
    }

    /// 送る順（開いた写真が先頭）。何も変えていなければ空。ほかの写真は、もう同じ値なら送らない
    ///
    /// - Parameter others: 「すべてに反映」で一緒に直す写真。反映しないなら空
    static func jobs(photo: Photo, openedAudience: Audience?, fields: Fields, others: [Photo],
                     spots: [OfficialSpot]? = []) -> [Job] {
        let own = patch(photo: photo, openedAudience: openedAudience, fields: fields, spots: spots)
        guard !own.isEmpty else { return [] }
        let place = sharesPlace(photo, others: others)
        let rest = others.map { Job(photo: $0, patch: patch(other: $0, following: own, fields: fields,
                                                            sharesPlace: place, spots: spots)) }
        return [Job(photo: photo, patch: own)] + rest.filter { !$0.patch.isEmpty }
    }

    /// ほかの写真1枚に送るもの。**開いた写真で送る項目（`own`）だけを、その写真の今の値と比べて**作る。
    /// 撮影日と「この写真を見て撮影」は写真ごとのものなので入れない
    private static func patch(other: Photo, following own: PhotoPatch, fields f: Fields,
                              sharesPlace: Bool, spots: [OfficialSpot]?) -> PhotoPatch {
        var patch = PhotoPatch()
        if own.title != nil { patch.title = LocalizedEdit.title(original: other.title, field: f.title) }
        if own.description != nil {
            patch.description = LocalizedEdit.description(original: other.description, field: f.caption)
        }
        if let tags = own.tags, tags != TagInput.parse((other.tags ?? []).joined(separator: ", ")) {
            patch.tags = tags
        }
        if let category = own.category,
           category != (other.category ?? "").trimmingCharacters(in: .whitespacesAndNewlines) {
            patch.category = category
        }
        if let song = own.song, song != other.song { patch.song = song }
        patch.clearSong = own.clearSong && other.song != nil
        // 公開と公開範囲は、その写真の今の値と比べる（知らない範囲の写真は触らない・`EditVisibilityRules`）
        let visibility = EditVisibilityRules.patch(openedPublished: other.published != false,
                                                   openedAudience: openedAudience(other),
                                                   published: f.published, audience: f.audience)
        if own.published != nil { patch.published = visibility.published }
        if own.audience != nil { patch.audience = visibility.audience }
        if sharesPlace, own.location != nil {
            patch.location = f.location
            patch.coords = f.pickedCoords
            // 座標とスポットの紐付けを残すかは、**その写真の位置と紐付け**で決める
            patch.clearCoords = EditPlaceRules.clearsCoords(openedLocation: other.location,
                                                            currentLocation: f.location,
                                                            pickedCoords: f.pickedCoords != nil,
                                                            photoCoords: other.coords, spots: spots)
            patch.clearSpotId = EditPlaceRules.clearsSpotId(spotId: other.spotId, openedLocation: other.location,
                                                            currentLocation: f.location, spots: spots)
        }
        return patch
    }

    /// 保存の前に観光スポットの索引を待つか（どれか1枚でも要るなら・`EditPlaceRules.needsIndexBeforeSave`）
    static func needsIndexBeforeSave(photo: Photo, fields: Fields, others: [Photo]) -> Bool {
        let targets = [photo] + (sharesPlace(photo, others: others) ? others : [])
        return targets.contains {
            EditPlaceRules.needsIndexBeforeSave(openedLocation: $0.location, currentLocation: fields.location,
                                                pickedCoords: fields.pickedCoords != nil, photoCoords: $0.coords,
                                                spotId: $0.spotId)
        }
    }

    /// 保存の前に告げる、説明の長さの断り。写真ごとに送る形（英語の有無）で上限が違うので、直す写真を全部見る
    static func descriptionOverLimit(photo: Photo, fields: Fields, others: [Photo]) -> String? {
        if let over = LocalizedEdit.descriptionOverLimit(original: photo.description, field: fields.caption) { return over }
        // 説明を触っていなければ、ほかの写真へも送らない
        guard LocalizedEdit.description(original: photo.description, field: fields.caption) != nil else { return nil }
        return others.lazy.compactMap {
            LocalizedEdit.descriptionOverLimit(original: $0.description, field: fields.caption)
        }.first
    }

    // MARK: - 切り替えの言葉

    static func applyTitle(count: Int) -> String {
        L("この投稿の\(count)枚すべてに反映", "Apply to all \(count) photos in this post")
    }

    /// 切り替えの下の一言。**何がこの1枚だけに入るか**を言う
    static func applyDetail(on: Bool, sharesPlace: Bool) -> String {
        guard on else { return L("この写真だけを直します。", "Only this photo changes.") }
        return sharesPlace
            ? L("変えた項目だけ、ほかの写真にも入ります。撮影日はこの写真だけに入ります。",
                "Only what you change is applied to the other photos. The date taken stays on this photo.")
            : L("変えた項目だけ、ほかの写真にも入ります。撮影地が写真ごとに違うので、撮影地と撮影日はこの写真だけに入ります。",
                "Only what you change is applied to the other photos. Places differ, so the place and date taken stay on this photo.")
    }

    static var postLoading: String {
        L("この投稿のほかの写真を読み込んでいます…", "Loading the other photos in this post…")
    }

    static var postLoadFailed: String {
        L("この投稿のほかの写真を読み込めませんでした。保存すると、この写真だけが変わります。",
          "Couldn't load the other photos in this post. Saving changes only this photo.")
    }
}
