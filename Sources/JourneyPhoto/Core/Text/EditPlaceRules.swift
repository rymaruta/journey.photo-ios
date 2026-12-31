import Foundation

/// 写真の編集で、座標を**消すか**・差し替えで**書くか**の決まり。
///
/// **保存済みの値ではなく、この画面での操作で決める。** 判定を画面の外に
/// 置くのは、Linux の模型では画面を動かせず試験できないため。
enum EditPlaceRules {

    /// 撮影地の文字を、開いたときから変えたか（前後の空白は見ない）。空にした回も含む
    static func changedByUser(openedLocation: String?, currentLocation: String) -> Bool {
        trim(openedLocation ?? "") != trim(currentLocation)
    }

    /// 保存で `coords: null` を送るか（決まりは投稿・ストーリーと同じ `PlaceCoordsRule`・2026-10-07 判断）。
    ///
    /// 写真の座標を残すのは、撮影地を**変えていない**（開いたときから空の写真も、題を直しただけなら
    /// 残す）か、変えた撮影地が**写真の近くの撮影スポットを指す**（「高屋神社」に「, 香川」を足した）
    /// ときだけ。**消した・それ以外に書き換えたときは消す**——自宅の町の地名を「東京」に直しても、
    /// 写真の位置のピンが自宅のあたりに残っていた。候補から選び直した回は、その座標を送るので消さない
    ///
    /// - Parameters:
    ///   - photoCoords: 写真のいまの座標（(c) を見る）
    ///   - spots: 撮影スポットの索引。空なら (c) は当たらない（消す側に倒れる）。
    ///     🔴 **nil は「索引を読めなかった（時間切れ・圏外）」**——書き換えた撮影地がスポットを指すか
    ///     分からないので**消さない**（分からないまま消すと、サーバーのピンが黙って消える・2026-10-09 のレビュー）。
    ///     撮影地を空にした回は索引が要らないので、nil でも消す
    static func clearsCoords(openedLocation: String?, currentLocation: String, pickedCoords: Bool,
                             photoCoords: Photo.Coords? = nil, spots: [OfficialSpot]? = []) -> Bool {
        guard !pickedCoords, changedByUser(openedLocation: openedLocation, currentLocation: currentLocation)
        else { return false }
        guard let spots else { return trim(currentLocation).isEmpty }
        return !PlaceCoordsRule.namesSpotNear(currentLocation, photo: photoCoords, spots: spots)
    }

    /// 撮影スポットの紐付け（`Photo.spotId`）を外すか（2026-10-14）。**撮影地を書き換えて、
    /// 台帳のスポットの名前を含まなくなった**とき（空にしたときも）。投稿の `UploadSpotTarget.spotIdToSend`
    /// と同じ線（「, 香川」を足しただけなら残す）。
    ///
    /// 🔴 **分からないときは外さない**: 索引が読めない（nil）・索引にその `spotId` が無い・撮影地を
    /// 変えていない。分からないまま外すと、スポットの頁から写真が黙って消える
    static func clearsSpotId(spotId: String?, openedLocation: String?, currentLocation: String,
                             spots: [OfficialSpot]?) -> Bool {
        guard let id = spotId?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty,
              changedByUser(openedLocation: openedLocation, currentLocation: currentLocation) else { return false }
        // 撮影地を空にした（場所を伏せた）なら索引が無くても外す——紐付けで場所が分かってしまう
        if trim(currentLocation).isEmpty { return true }
        guard let spot = spots?.first(where: { $0.spotId == id }) else { return false }
        // **開いたときの撮影地にもスポットの名前が無かったなら外さない**（Web で書き換えた写真・台帳の
        // 名前が変わった写真）。名前の線で付いていた紐付けではないので、ここで触ると黙って外れる
        guard (openedLocation ?? "").contains(spot.name) else { return false }
        return !currentLocation.contains(spot.name)
    }

    /// `clearsSpotId` を決めるのに索引が要るか（スポットに紐づいた写真の撮影地を書き換えた）
    /// 撮影地を空にしただけなら要らない（索引なしで外す・保存を最大2秒待たせない）
    static func needsSpotIndexForSpotId(spotId: String?, openedLocation: String?, currentLocation: String) -> Bool {
        !(spotId ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !trim(currentLocation).isEmpty
            && changedByUser(openedLocation: openedLocation, currentLocation: currentLocation)
    }

    /// 保存の前に索引を待つか（座標を消すか・スポットの紐付けを外すかのどちらかに要る）。
    /// 写真の編集の保存（`EditPhotoView.save`）はこれだけを見る
    static func needsIndexBeforeSave(openedLocation: String?, currentLocation: String, pickedCoords: Bool,
                                     photoCoords: Photo.Coords?, spotId: String?) -> Bool {
        needsSpotIndex(openedLocation: openedLocation, currentLocation: currentLocation,
                       pickedCoords: pickedCoords, photoCoords: photoCoords)
            || needsSpotIndexForSpotId(spotId: spotId, openedLocation: openedLocation, currentLocation: currentLocation)
    }

    /// 索引が無いと `clearsCoords` を決められないか（保存の前に索引を待つかどうか）
    static func needsSpotIndex(openedLocation: String?, currentLocation: String, pickedCoords: Bool,
                               photoCoords: Photo.Coords?) -> Bool {
        !pickedCoords && photoCoords != nil && !trim(currentLocation).isEmpty
            && changedByUser(openedLocation: openedLocation, currentLocation: currentLocation)
    }

    /// 差し替えで新しい写真の位置を書くか。**元からピンがあった写真だけ**、
    /// ピンを新しい写真の位置へ動かす。ピンの無い写真（Web の「地図に出さない」で
    /// 外した・撮影地も無い）に位置を戻さない。この画面で撮影地を消した・書き換えたときも
    /// 書かない——ただし書き換えた撮影地が新しい写真の近くのスポットを指すなら書く
    /// （`clearsCoords` と同じ決まり・2026-10-07 判断）
    ///
    /// 🔴 **`spots` が nil（索引を読めなかった）なら、撮影地を空にした回のほかはピンを残す**
    /// （`clearsCoords` と同じ理由。分からないことを「落とす」にしない）
    ///
    /// 2026-10-18 判断: 「撮影地の位置を付ける」（投稿と同じ人ごとの覚え・`UploadLocationPreference`）が**オフなら書かない**
    /// （`replace.coords` を送らない＝今のピンはそのまま）。オフの人の差し替えた写真の位置を送らない
    static func keepsCoordsOnReplace(openedLocation: String?, openedHasCoords: Bool, currentLocation: String,
                                     newPhotoCoords: Photo.Coords? = nil, spots: [OfficialSpot]? = [],
                                     attachesPhotoLocation: Bool = true) -> Bool {
        guard attachesPhotoLocation, openedHasCoords else { return false }
        guard changedByUser(openedLocation: openedLocation, currentLocation: currentLocation) else { return true }
        guard let spots else { return !trim(currentLocation).isEmpty }
        return PlaceCoordsRule.namesSpotNear(currentLocation, photo: newPhotoCoords, spots: spots)
    }

    private static func trim(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// 写真の編集で、公開（`published`）と公開範囲（`audience`）を**送るか**の決まり。
///
/// 🔴 **変えたときだけ送る**（ほかの項目と同じ）。開いた値を毎回送っていたので、
/// 公開一覧の古い写し（建て直しまで古い）から開いて題だけ直すと、別の画面で
/// 絞った公開範囲や非公開が**黙って全体公開に戻った**。
///
/// 🔴 **非公開にするときは公開範囲を送らない。** 空（全体）を送っていたので、
/// 「フォロワーのみ」の写真を非公開にすると範囲が消え、公開に戻すと全体に
/// 公開されていた。送らなければサーバーは範囲を残す（`photoUpdate.ts`）
enum EditVisibilityRules {
    /// - Parameters:
    ///   - openedAudience: 開いたときの範囲。**知らない値なら nil**（送らない＝広げも狭めもしない）
    static func patch(openedPublished: Bool, openedAudience: Audience?,
                      published: Bool, audience: Audience) -> (published: Bool?, audience: String?) {
        let sendPublished: Bool? = published != openedPublished ? published : nil
        guard let openedAudience, published, audience != openedAudience else {
            return (sendPublished, nil)
        }
        return (sendPublished, audience.patchValue)
    }

    /// 公開範囲だけを変える本文か（送る前に、いまの公開の状態を読む）
    static func needsCurrentVisibility(_ patch: PhotoPatch) -> Bool {
        patch.audience != nil && patch.published == nil
    }

    /// 実際に送る本文。公開範囲だけを変える回は、**いま公開中の写真なら** `published: true` も添える（2026-12-25）。
    ///
    /// 🔴 サーバーは `published` が来たときだけ一覧の索引（`publicFeed`）を書き直す（`photoUpdate.ts`）。範囲だけを送ると
    /// 索引が前の範囲のまま残り、「フォロワーのみ」から全体に広げた写真が誰の一覧にも出なくなった。
    /// 🔴 開いたときの値（古い写しのことがある）では決めない——別の画面で非公開にした写真を公開に戻してしまう。
    /// いま非公開なら範囲だけを送る（非公開の写真は索引に載っていないので、直すものも無い。公開したときに書かれる）
    static func patchToSend(_ patch: PhotoPatch, isPublicNow: Bool) -> PhotoPatch {
        guard isPublicNow, needsCurrentVisibility(patch) else { return patch }
        var patch = patch
        patch.published = true
        return patch
    }

    /// 保存した後、その写真を全員が見られるか（すれちがいの乗車券にしてよいか）。公開も範囲も触っていなければ nil。
    /// `isPublicNow` を見るのは範囲だけを変えた回（公開を切り替えた回は、送った値で決まる）
    static func isOpenToEveryone(after patch: PhotoPatch, photo: Photo, isPublicNow: Bool) -> Bool? {
        guard patch.published != nil || patch.audience != nil else { return nil }
        return PassExchange.isPublicCard(published: patch.published ?? isPublicNow, audience: patch.audience ?? photo.audience)
    }

    /// 自分の写真の一覧のうち、いま公開中の写真の id
    static func publicIds(_ mine: [Photo]) -> Set<String> {
        Set(mine.filter { $0.published != false }.map(\.id))
    }
}
