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

        /// 公開と公開範囲を除いたもの（運営が非公開にした写真だと断られたあと、残りを送る）
        func withoutVisibility() -> Job {
            var rest = patch
            rest.published = nil
            rest.audience = nil
            return Job(photo: photo, patch: rest)
        }
    }

    /// ほかの写真にも一緒に入れてよい項目。**ほかの写真の今の値が全部、開いた写真の元の値と同じ項目だけ。**
    /// 写真ごとに違う項目は、開いた写真だけを直す——1枚を公開したら非公開の写真まで公開された、
    /// 1枚の撮影地を直したら全部がその場所になった、をしない。題と説明は切り替えを入れた人が選んだものなので、いつも入れる
    struct Shared: Equatable {
        var place = true
        var tags = true
        var category = true
        var song = true
        /// 公開するかと公開範囲。運営が非公開にした写真が混じるときも入れない（その写真は断られる）
        var visibility = true
    }

    static func shared(_ photo: Photo, others: [Photo]) -> Shared {
        func same<Value: Equatable>(_ value: (Photo) -> Value) -> Bool {
            let opened = value(photo)
            return others.allSatisfy { value($0) == opened }
        }
        return Shared(place: sharesPlace(photo, others: others),
                      tags: same { TagInput.parse(($0.tags ?? []).joined(separator: ", ")) },
                      category: same { ($0.category ?? "").trimmingCharacters(in: .whitespacesAndNewlines) },
                      song: same(\.song),
                      visibility: photo.isHiddenByAdmin || (others.allSatisfy { !$0.isHiddenByAdmin }
                          && same { $0.published != false } && same { openedAudience($0) }))
    }

    /// 撮影地。**全部が空なら、撮った位置がどれも近いときだけ**（空だけでは同じ場所か分からない）
    private static func sharesPlace(_ photo: Photo, others: [Photo]) -> Bool {
        guard others.allSatisfy({
            !EditPlaceRules.changedByUser(openedLocation: photo.location, currentLocation: $0.location ?? "")
        }) else { return false }
        guard (photo.location ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return true }
        guard let here = photo.coords else { return others.isEmpty }
        return others.allSatisfy {
            guard let there = $0.coords else { return false }
            return TravelDistance.kilometers(from: here, to: there) <= PlaceCoordsRule.photoKm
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
        let shared = shared(photo, others: others)
        let rest = others.map { Job(photo: $0, patch: patch(other: $0, following: own, fields: fields,
                                                            shared: shared, spots: spots)) }
        return [Job(photo: photo, patch: own)] + rest.filter { !$0.patch.isEmpty }
    }

    /// ほかの写真1枚に送るもの。**開いた写真で送る項目（`own`）のうち、一緒に入れてよいもの（`shared`）だけ**。
    /// 撮影日と「この写真を見て撮影」は写真ごとのものなので入れない
    private static func patch(other: Photo, following own: PhotoPatch, fields f: Fields,
                              shared: Shared, spots: [OfficialSpot]?) -> PhotoPatch {
        var patch = PhotoPatch()
        if own.title != nil { patch.title = LocalizedEdit.title(original: other.title, field: f.title) }
        if own.description != nil {
            patch.description = LocalizedEdit.description(original: other.description, field: f.caption)
        }
        // ここから下は元の値が全部同じなので、開いた写真と同じものを送る
        if shared.tags { patch.tags = own.tags }
        if shared.category { patch.category = own.category }
        if shared.song {
            patch.song = own.song
            patch.clearSong = own.clearSong
        }
        if shared.visibility {
            patch.published = own.published
            patch.audience = own.audience
        }
        if shared.place, own.location != nil {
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
        let targets = [photo] + (shared(photo, others: others).place ? others : [])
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
    static func applyDetail(on: Bool, shared: Shared) -> String {
        guard on else { return L("この写真だけを直します。", "Only this photo changes.") }
        let own = ownOnly(shared)
        let ja = own.map { $0.ja }.joined(separator: "、")
        let en = own.map { $0.en }.joined(separator: ", ")
        return L("変えた項目だけ、ほかの写真にも入ります。\(ja)は、この写真だけに入ります。",
                 "Only what you change is applied to the other photos. Stays on this photo: \(en).")
    }

    /// この1枚だけに入る項目の名前（写真ごとに違うものと、いつも写真ごとの撮影日）
    private static func ownOnly(_ shared: Shared) -> [(ja: String, en: String)] {
        var own: [(ja: String, en: String)] = []
        if !shared.place { own.append(("撮影地", "place")) }
        if !shared.tags { own.append(("タグ", "tags")) }
        if !shared.category { own.append(("カテゴリ", "category")) }
        if !shared.song { own.append(("曲", "song")) }
        if !shared.visibility { own.append(("公開の設定", "visibility")) }
        own.append(("撮影日", "date taken"))
        return own
    }

    static var postLoading: String {
        L("この投稿のほかの写真を読み込んでいます…", "Loading the other photos in this post…")
    }

    static var postLoadFailed: String {
        L("この投稿のほかの写真を読み込めませんでした。保存すると、この写真だけが変わります。",
          "Couldn't load the other photos in this post. Saving changes only this photo.")
    }
}
