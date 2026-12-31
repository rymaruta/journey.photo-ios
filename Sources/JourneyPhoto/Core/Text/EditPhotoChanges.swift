import Foundation

/// 写真の編集（`EditPhotoView`）の欄から、保存で送る差分を作る。
///
/// **送る差分と「未保存の変更があるか」を1つの判断にする。** 以前は差分を画面の
/// `save()` の中で組んでいて、閉じるとき（「閉じる」・下へ払う）は何も見ずに閉じていた
/// ——題や撮影地を直したあと払うと、確かめもなく消えた。閉じるときの判断を別に
/// 書くと「送る差分は空なのに確認が出る」「差分があるのに黙って閉じる」が割れるので、
/// 同じ関数の `isEmpty` で決める（`hasChanges`）。
///
/// 判定を画面の外に置くのは、Linux の模型では画面を動かせず試験できないため。
enum EditPhotoChanges {

    /// 欄に入っている姿
    struct Fields: Equatable {
        var title: String
        var caption: String
        var location: String
        var pickedCoords: Photo.Coords?
        var tagsText: String
        var category: String
        var date: String
        var published: Bool
        var audience: Audience
        /// 「この写真を見て撮影」の元の写真を外す（2026-10-14）。開いたときは false
        var removeInspired: Bool
        /// 付けた曲（2026-12-21）。無ければ nil
        var song: Photo.Song?
        /// 運営が非公開にした写真（2026-12-30）。公開と公開範囲は選べないので送らない
        var hiddenByOperator: Bool

        init(title: String, caption: String, location: String, pickedCoords: Photo.Coords?,
             tagsText: String, category: String, date: String, published: Bool, audience: Audience,
             removeInspired: Bool = false, song: Photo.Song? = nil, hiddenByOperator: Bool = false) {
            self.title = title
            self.caption = caption
            self.location = location
            self.pickedCoords = pickedCoords
            self.tagsText = tagsText
            self.category = category
            self.date = date
            self.published = published
            self.audience = audience
            self.removeInspired = removeInspired
            self.song = song
            self.hiddenByOperator = hiddenByOperator
        }

        /// 開いたときの欄（画面の初期値）。**知らない公開範囲は「全体」で置く**
        /// ——その段は出さず、送りもしない（`openedAudience` が nil）。
        ///
        /// - Parameter posting: 「投稿として残す」から開いた（2026-12-21・最高の案 43b）。**公開を選んだ状態で開く**
        ///   （ほかの欄は写真のまま）。写真は非公開なので、そのまま「投稿する」を押せば公開を送る。
        ///   閉じるときは「変更あり」として確かめる（`closeWording` の投稿の言葉）
        init(opening photo: Photo, posting: Bool = false) {
            self.init(title: LocalizedEdit.titleField(photo.title),
                      caption: LocalizedEdit.descriptionField(photo.description),
                      location: photo.location ?? "",
                      pickedCoords: nil,
                      tagsText: (photo.tags ?? []).joined(separator: ", "),
                      category: photo.category ?? "",
                      date: EditDay.field(date: photo.date),
                      published: (posting && !photo.isHiddenByAdmin) || photo.published != false,
                      audience: EditPhotoChanges.openedAudience(photo) ?? .everyone,
                      song: photo.song, hiddenByOperator: photo.isHiddenByAdmin)
        }
    }

    /// 開いたときの公開範囲。**知らない値なら nil**（触らせない・送らない）
    static func openedAudience(_ photo: Photo) -> Audience? {
        let raw = photo.audience ?? ""
        return raw.isEmpty ? Audience.everyone : Audience(rawValue: raw)
    }

    /// 公開範囲の行の下の一言。選んだものが何を起こすかを言う（投稿の画面と同じ言葉）
    /// - Parameter audience: 知らない公開範囲の写真なら nil（範囲のことは言わない）
    static func visibilityNote(openedPublished: Bool, published: Bool, audience: Audience?, daily: Bool = false) -> String? {
        if published { return audience?.photoNote(daily: daily) }
        // 出していた写真を下げる回だけ、サイトから消えることと時間を言う
        return openedPublished
            ? L("非公開にすると、サイトの一覧と個別ページから消えます（反映まで数分）。", "Making it private removes it from the site within a few minutes.")
            : Audience.privatePhotoNote
    }

    /// 保存で送るもの。**変えた項目だけ**（各項目の決まりは下の注記と、それぞれの型）。
    ///
    /// - Parameter openedAudience: 開いたときの公開範囲。知らない値なら nil（`EditVisibilityRules`）
    /// - Parameter spots: 撮影スポットの索引（座標を消すかの判断・`EditPlaceRules.clearsCoords`）。無ければ空。
    ///   **nil は読めなかった（時間切れ）**——書き換えた撮影地の座標を消さない
    static func patch(photo: Photo, openedAudience: Audience?, fields f: Fields,
                      spots: [OfficialSpot]? = []) -> PhotoPatch {
        var patch = PhotoPatch()
        // **触った欄だけ、英語側を残して送る**（`LocalizedEdit`）。
        // 表示用の1言語を平文で送っていたので、`{ja, en}` の写真を
        // 保存するたびに英語の題と説明が消えていた
        patch.title = LocalizedEdit.title(original: photo.title, field: f.title)
        patch.description = LocalizedEdit.description(original: photo.description, field: f.caption)
        // **変えた項目だけ送る**（Web の `/user/edit` の `changedFields` と同じ）。
        // 開いた時点の値を毎回全部送っていたので、古い写し（公開 JSON は
        // 建て直しまで古い）から開いてタグだけ直すと、Web で直した説明や
        // 撮影地が黙って巻き戻っていた
        if f.location != (photo.location ?? "") || f.pickedCoords != nil {
            patch.location = f.location
        }
        // **選んだ回だけ載せる。** nil は「触らない」なので、
        // 地名を手で直しただけの回に既存の座標を壊さない
        patch.coords = f.pickedCoords
        // **本人が撮影地を空にした・書き換えたら座標も消す。** nil だけでは「触らない」になり、
        // 地図とページにピンが残っていた。2026-10-07 判断で投稿・ストーリーと同じ決まり（`PlaceCoordsRule`）:
        // 変えていない撮影地（開いたときから空の写真を含む）と、写真の近くの撮影スポットを指す撮影地
        // （「, 香川」を足した）は座標を残す。それ以外に書き換えたら消す（`EditPlaceRules.clearsCoords`）
        patch.clearCoords = EditPlaceRules.clearsCoords(openedLocation: photo.location,
                                                        currentLocation: f.location,
                                                        pickedCoords: f.pickedCoords != nil,
                                                        photoCoords: photo.coords, spots: spots)
        // 撮影地を台帳のスポットの名前から離したら、スポットの紐付けも外す（2026-10-14）
        patch.clearSpotId = EditPlaceRules.clearsSpotId(spotId: photo.spotId, openedLocation: photo.location,
                                                        currentLocation: f.location, spots: spots)
        // タグは欄と同じ割り方で比べる（区切りの文字を含む古いタグは欄に出した
        // 時点で割れて見えるので、元の配列と直に比べると毎回「変わった」になる）
        let tags = TagInput.parse(f.tagsText)
        if tags != TagInput.parse((photo.tags ?? []).joined(separator: ", ")) {
            patch.tags = tags
        }
        let trimmedCategory = f.category.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedCategory != (photo.category ?? "").trimmingCharacters(in: .whitespacesAndNewlines) {
            patch.category = trimmedCategory
        }
        // 公開と公開範囲も**変えたときだけ**（`EditVisibilityRules`）。知らない値の写真では
        // 範囲を送らない——キーを外せばサーバーは既にある印を残す
        if !f.hiddenByOperator {
            let visibility = EditVisibilityRules.patch(openedPublished: photo.published != false,
                                                       openedAudience: openedAudience,
                                                       published: f.published, audience: f.audience)
            patch.published = visibility.published
            patch.audience = visibility.audience
        }
        // **触っていなければ送らない**（時刻付きの撮影日を日付だけに落とさない）。
        // 入っていた日付を消したら空文字を送る（サーバーが撮影日を消す）
        patch.date = EditDay.toSend(opened: EditDay.field(date: photo.date), field: f.date)
        // 元の写真は**付いている写真で、外すを選んだときだけ** null を送る（付いていない写真に送らない）
        patch.clearInspiredBy = f.removeInspired && InspiredBy.isAttached(photo)
        // 曲は替えたときだけ。外したら null を送る（サーバーは null で外す・`photoUpdate.ts`）
        if f.song != photo.song {
            patch.song = f.song
            patch.clearSong = f.song == nil
        }
        return patch
    }

    /// 送っていない変更があるか（＝保存すれば何か送る）。
    ///
    /// **写真そのものの差し替えは数えない**——差し替えは選んだその場で送り終わっている
    /// （閉じても消えない）。2026-10-03 判断: 末尾に空白を打っただけの題など、
    /// 送る差分が出る打ち直しは「変更あり」として確かめる（送る差分と判断を割らないため）
    static func hasChanges(photo: Photo, openedAudience: Audience?, fields: Fields) -> Bool {
        !patch(photo: photo, openedAudience: openedAudience, fields: fields).isEmpty
    }

    /// 閉じるときの確認に「保存して閉じる」を出すか。**保存（`EditPhotoView.save`）と同じ関所**
    /// ——説明が上限を超えている間は保存しても断って開いたままになるので、出さない
    /// （「変更を捨てる」「キャンセル」だけ。戻って説明を縮めれば保存できる）
    static func canSaveAndClose(photo: Photo, fields: Fields) -> Bool {
        LocalizedEdit.descriptionOverLimit(original: photo.description, field: fields.caption) == nil
    }

    /// 閉じるときの確認の言葉
    struct CloseWording: Equatable {
        let title: String
        let save: String
        let discard: String
        let message: String
    }

    /// 閉じるときの確認の言葉。**投稿の形（「投稿として残す」）で公開を選んでいる間は投稿の言葉**で聞く
    /// ——「変更を保存しますか？」だと、投稿をやめたのか分からない。閉じても写真は非公開で残る
    /// （ストーリーの「写真にしました ›」とマイページから開き直せる）ことを書く。「捨てる」は使わない
    /// - readingPick: 差し替える写真を読んでいる最中。閉じるとその写真は使わないので、文の頭でそう言う
    static func closeWording(posting: Bool, published: Bool, readingPick: Bool = false) -> CloseWording {
        let left = readingPick
            ? L("読み込み中の写真は入りません（いまの写真のままです）。",
                "The photo still loading won't be included (the current photo stays). ")
            : ""
        if posting && published {
            return CloseWording(
                title: L("投稿しますか？", "Post this photo?"),
                save: L("投稿する", "Post"),
                discard: L("投稿せずに閉じる", "Close without posting"),
                message: left + L("投稿せずに閉じても、写真は非公開でマイページに残ります。",
                           "If you close without posting, the photo stays private on your page."))
        }
        return CloseWording(
            title: L("変更を保存しますか？", "Save your changes?"),
            save: L("保存して閉じる", "Save and close"),
            discard: L("保存せずに閉じる", "Close without saving"),
            message: left + L("保存せずに閉じると、直した内容は残りません。",
                       "If you close without saving, your edits will be lost."))
    }

    /// 閉じようとしたときの扱い（`UnsavedLeave`）。保存・差し替えの最中は閉じさせない。
    /// **差し替える写真を読んでいる間（`readingPick`）は、欄を直していなくても確かめる**——選んだ写真も変更のうち。
    /// 確かめずに下へ払えると、閉じ終わるまで取り消しが届かず、その間に読み終えた写真を送ってしまう
    static func leave(photo: Photo, openedAudience: Audience?, fields: Fields,
                      isSaving: Bool, readingPick: Bool = false) -> UnsavedLeave {
        UnsavedLeave.decide(hasChanges: readingPick || hasChanges(photo: photo, openedAudience: openedAudience, fields: fields),
                            isSaving: isSaving)
    }
}
