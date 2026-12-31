import Foundation

/// 自分の写真の取得・公開切替・削除。
struct PhotoService {

    private let api: APIClient
    /// この端末から送った写真の寸法（サーバーの行に付くまでの間・`PhotoSizeLedger`）
    private let sizes: PhotoSizeLedger

    init(api: APIClient, sizes: PhotoSizeLedger = .shared) {
        self.api = api
        self.sizes = sizes
    }

    /// パスに入れる ID。**英数字・`-`・`_` 以外は要求を出さずに失敗にする**（`PathID`）
    private func encoded(_ value: String) throws -> String {
        try PathID.segment(value)
    }

    /// 自分の写真（下書き＝非公開を含む）。応答は Photo の配列そのもの。
    ///
    /// **1行ずつ緩く読む**（公開一覧と同じ `LenientPhotoList`）。`[Photo]` で
    /// 読むと、1行でも形が違えば一覧ごと落ち、マイページが丸ごとエラーになる
    ///
    /// **旅の写真だけ**（2026-12-31 owner）。地図、行った県と距離、本棚、年のまとめ、去年の今日、人気、メダル、端末の検索は
    /// ここから作るので、日常を混ぜない。日常も要る所（編集、知らせから開く、写真選び、「投稿済み」の見分け）は `allMyPhotos()`
    func myPhotos() async throws -> [Photo] {
        try await myPhotos(kind: nil).filter { !$0.isDaily }
    }

    /// 自分の写真の、旅と日常の両方（下書きも）。分けるのは `Photo.isDaily`。
    /// 日常をまだ知らないサーバーは旅だけを返す（知らない `kind` は旅だけ）
    func allMyPhotos() async throws -> [Photo] {
        try await myPhotos(kind: "all")
    }

    private func myPhotos(kind: String?) async throws -> [Photo] {
        let list = try await api.authorized(.get, "/user/photos", query: kind.map { ["kind": $0] } ?? [:],
                                            as: LenientPhotoList.self)
        return sizes.apply(to: try Self.kept(list, from: "/user/photos"))
    }

    /// 写真を1枚引く（`GET /user/photos/{id}`・2026-12-31）。ほかの人の日常は、どの一覧にも無いのでここで引く。
    /// 見られない、無い、口の無いサーバーは nil。ほかの失敗は投げる
    func photo(id: String) async throws -> Photo? {
        do {
            let photo = try await api.authorized(.get, "/user/photos/\(encoded(id))", as: Photo.self)
            return sizes.apply(to: photo)
        } catch where SocialService.isNotFound(error) {
            return nil
        }
    }

    /// 自分の写真の**全件**（数を数える用・雑誌の Vol. の番号 `MagazineCard.volume`・2026-11-18）。
    /// `GET /user/photos` はサーバーが索引を最後まで読んで全件を返す（`listMyPhotos`・ページに分けない）。
    /// **1行でも読めなかったら nil**（数が合わない一覧で番号を出さない）
    func completeMyPhotos() async throws -> [Photo]? {
        let list = try await api.authorized(.get, "/user/photos", as: LenientPhotoList.self)
        return list.dropped == 0 ? list.photos.filter { !$0.isDaily } : nil
    }

    /// 公開範囲を絞った写真のうち、**自分に見えるぶん**。`GET /feed/restricted`。
    ///
    /// これらは静的サイトの一覧（`app/data/photos.json`）に載らないので、
    /// ここで取らないとアプリからも見えない。サーバーが
    /// 「フォロワーか」「親しい友達か」を判定して返す——**端末では決めない**。
    ///
    /// **1行ずつ緩く読む。** 公開一覧の側（`PublicGalleryService`）はここの失敗を
    /// 黙って空にするので、1行の崩れで限定写真が全部消えていた
    func restrictedFeed() async throws -> [Photo] {
        sizes.apply(to: try Self.kept(try await api.authorized(.get, "/feed/restricted", as: LenientPhotoList.self), from: "/feed/restricted"))
    }

    /// 読めた行を返す。**落とした行は黙って捨てない**（記録に残す）
    ///
    /// 🔴 **1行も読めなかったら失敗にする。** 空の一覧で成功にすると、
    /// マイページが「まだ写真がありません」を出し、限定写真は前回の控えを
    /// 空で上書きする（公開一覧の `fetchStaticList` と同じ守り）
    private static func kept(_ list: LenientPhotoList, from path: String) throws -> [Photo] {
        if list.dropped > 0 {
            DevLog.print("[photos] \(path): 読めなかった写真の行を\(list.dropped)件落としました")
        }
        if list.photos.isEmpty && list.dropped > 0 {
            throw APIError.decoding("\(path): 写真の行を1件も読めませんでした")
        }
        return list.photos
    }

    /// 自分の写真を1枚だけ引き直す。
    ///
    /// **編集したあとに画面を作り直すため。** 個別に引く口はサーバーに
    /// 無いので、自分の一覧から拾う（編集できるのは本人だけなので足りる）。
    /// **見つからなくても投げない**——消した直後などに 1件も無いのは
    /// 異常ではなく、呼ぶ側は「変えない」で済ませたい。
    func myPhoto(id: String) async throws -> Photo? {
        try await allMyPhotos().first { $0.id == id }
    }

    /// 写真の中身を書き換える。`PUT /photos/{id}`。
    ///
    /// **送った項目だけが変わる。** 何も送らないと 400「更新項目がありません」。
    /// - Returns: 下書きを初めて公開した回に配られた旅のトランクのラベル（`label`・`labelSkipped`・2026-10-17）。
    ///   それ以外の回・古いサーバーでは空
    @discardableResult
    func update(photoId: String, patch: PhotoPatch) async throws -> TrunkDealt {
        let data = try await api.authorizedVoid(
            .put,
            "/photos/\(encoded(photoId))",
            body: patch
        )
        // 公開を替えると Vol. の数え方が変わる（`MagazineVolume`・2026-11-19）
        MagazineVolume.forget()
        return TrunkDealt.read(data)
    }

    /// 並び順を保存する。`PUT /user/photos/order`（1回 100 枚まで。同じものを送り直しても結果は同じ）
    func saveOrder(_ kind: PhotoArrange.Kind, of photos: [Photo]) async throws {
        for start in stride(from: 0, to: photos.count, by: 100) {
            let items = photos[start..<min(start + 100, photos.count)].map {
                PhotoOrderBody.Item(id: $0.id, profileAt: kind == .profile ? $0.profileAt : nil,
                                    postOrder: kind == .post ? $0.postOrder : nil)
            }
            try await api.authorizedVoid(.put, "/user/photos/order", body: PhotoOrderBody(field: kind.rawValue, items: items))
        }
    }

    /// `DailyMove` に渡す口
    @MainActor
    func sendPatch(_ photoId: String, _ patch: PhotoPatch) async throws {
        try await update(photoId: photoId, patch: patch)
    }

    /// 自動の結びを外す（`off: true`・`"spotAuto": "off"`）・自動に戻す（`false`・`"spotAuto": null`）。
    /// `PUT /photos/{id}`（本人だけ・Web の `SpotAutoNotice.tsx` と同じ口）。2026-10-31・journey.photo-ios#425
    func setSpotAuto(photoId: String, off: Bool) async throws {
        var patch = PhotoPatch()
        patch.spotAuto = off ? .off : .auto
        try await update(photoId: photoId, patch: patch)
    }

    /// 写真 `photoId` に付いている「この写真を見て撮影」の元の写真（`GET /user/inspired/{id}`・認証）。
    ///
    /// サーバーが**読むときにも見られるか確かめた**ものだけが返る（閲覧者・付けた人と元の作者の
    /// ブロック、非公開・削除）。`{ inspiredBy: null }` と **404**（この写真を見せられない）は nil——
    /// どちらも「出すものが無い」。それ以外の失敗（500・圏外）は投げる（画面は何も出さない）
    func inspiredSource(photoId: String) async throws -> InspiredBy.Source? {
        do {
            let response = try await api.authorized(.get, "/user/inspired/\(encoded(photoId))",
                                                    as: InspiredBy.Response.self)
            return response.inspiredBy
        } catch where SocialService.isNotFound(error) {
            return nil
        }
    }

    /// 写真そのものを差し替える。`PUT /photos/{id}` に `key` と `publicUrl` を送る。
    ///
    /// **サーバーは派生（AVIF・256px・寸法）を消す**（`photoReplace.ts` の
    /// `REPLACE_CLEARS`）。残すと端末によって古い写真が出続ける。
    /// 上げ方は投稿と同じ3手（presign → S3 → 保存）で、EXIF は端末で落とす。
    /// - Parameter keepCoords: 新しい写真の座標を書くか（`EditPlaceRules.keepsCoordsOnReplace`）。
    ///   ピンの無い写真・撮影地を消した写真では false——外した位置が戻らないように
    /// - Parameter keepCurrentMetadata: **撮影情報（EXIF・撮影日・座標）を本文に載せない**（色の編集し直し・
    ///   `PhotoRecolor`）。公開中の画像は EXIF も GPS も持たないので、そこから読んだ空の値で上書きしない——
    ///   サーバーは送られなかった項目を今の値のまま残す（`photoReplace.ts` の `buildReplace`）。
    ///   代わりに**代表色を送る**（書き出した画像から取ったもの。送らないとサーバーが消してビルド待ちになる）。
    ///   このとき `keepCoords` は見ない
    /// - Returns: **撮影日を載せずに差し替えたか**（`replaceDate` が落とした）。
    ///   true なら保存済みの撮影日は前のまま残る——画面で知らせる（黙って古い日付が残らないように）。
    ///   `keepCurrentMetadata` の回は撮影日を触らないので常に false
    @discardableResult
    func replace(photoId: String, prepared: ImagePreparer.Prepared,
                 uploads: UploadService, keepCoords: Bool = true,
                 keepCurrentMetadata: Bool = false) async throws -> Bool {
        // ID の形は**上げる前に**確かめる（上げ切ってから弾くと、実体が無駄に残る）
        _ = try encoded(photoId)
        // **投稿と同じ関所を通す。** 50MB と対応形式はサーバーも見るが、
        // 手前で弾かないと、上げ切ってから 400 を食う（投稿側と同じ理由）
        try UploadService.checkAcceptable(size: prepared.data.count, type: prepared.contentType)
        let presigned = try await uploads.presign(
            fileName: prepared.fileName,
            fileType: prepared.contentType,
            fileSize: prepared.data.count
        )
        do {
            try await uploads.put(data: prepared.data, to: presigned)
        } catch {
            await uploads.discard(key: presigned.key)
            throw error
        }
        // 一覧用の 512px も替える（`photoReplace.ts` の `buildReplace` は `thumbUrl` を
        // `publicUrl` と同じ検査で受けて `thumbSrc` に書く。送らなければ消してビルドに作らせる）。
        // 置けなくても差し替えは止めない
        let thumb = await uploads.stageThumbnail(data: prepared.thumbnail, fileName: prepared.thumbnailFileName)

        // **`replace` で包む。** サーバーは `body.replace` しか見ない
        // （`photoUpdate.ts` の `hasReplace`）。包まないと、包まれていない
        // 項目だけが「中身の更新」として通り、**画像は古いまま
        // 撮影日と座標だけ黙って上書き**される（Web は包んでいる）。
        struct Body: Encodable { let replace: Replace }
        struct Replace: Encodable {
            let key: String
            let publicUrl: String
            /// 無ければ送らない（キーごと落ちる）
            let thumbUrl: String?
            let exif: ExifFields?
            let date: String?
            let coords: Coords?
            /// 代表色（`#rrggbb`）。色の編集し直しの回だけ載せる（無ければキーごと落ちる）
            let dominantColor: String?
            struct Coords: Encodable { let lat: Double; let lng: Double }
        }
        // サーバーが弾く撮影日は載せない（載せると差し替えごと 400）。
        // 色の編集し直しは撮影情報を一切載せない（今の値を残す）
        let date = keepCurrentMetadata ? nil : Self.replaceDate(prepared.takenOn)
        let body = Body(replace: Replace(
            key: presigned.key,
            publicUrl: presigned.publicUrl,
            thumbUrl: thumb?.publicUrl,
            exif: keepCurrentMetadata ? nil : prepared.exif,
            date: date,
            // 送る前に端末でも丸める（投稿と同じ）
            coords: (keepCoords && !keepCurrentMetadata ? prepared.coords : nil).map {
                Replace.Coords(lat: ($0.lat * 100).rounded() / 100, lng: ($0.lng * 100).rounded() / 100)
            },
            dominantColor: keepCurrentMetadata ? prepared.dominantColor : nil
        ))
        do {
            try await api.authorizedVoid(
                .put,
                "/photos/\(encoded(photoId))",
                body: body
            )
        } catch {
            // 保存できなかったぶんの実体を残さない（投稿と同じ後始末）
            await uploads.discard(key: presigned.key)
            if let thumb { await uploads.discard(key: thumb.key) }
            throw error
        }
        // 前の写真の寸法を残さない
        sizes.note(photoId: photoId, src: presigned.publicUrl, size: JPEGSize(jpeg: prepared.data))
        return !keepCurrentMetadata && prepared.takenOn != nil && date == nil
    }

    /// 差し替えに載せる撮影日。**サーバーが弾く日付なら nil（送らない）。**
    ///
    /// `photoUpdate.ts` は `replace.date` が読めない（1990年より前・未来）と
    /// `dateWasRejected` で**差し替えごと 400** にする。カメラの日付未設定
    /// （1970・1980）の EXIF を持つ写真で、写真そのものが差し替えられなかった。
    /// 境界は `sanitize.ts` の `sanitizeDate` と同じ（UTC の年が 1990 未満・今より24時間先を超える）
    static func replaceDate(_ takenOn: String?, now: Date = Date()) -> String? {
        guard let takenOn else { return nil }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(identifier: "UTC")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: takenOn) else { return nil }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        guard utc.component(.year, from: date) >= 1990,
              date <= now.addingTimeInterval(24 * 60 * 60) else { return nil }
        return takenOn
    }

    /// 削除。**画像の実体と CloudFront の控えもサーバー側で消える**
    /// （`cloudfrontDistributionId` が渡されていれば。渡し忘れると
    /// 消した写真が最大1年 公開URLに残る——CLAUDE.md の LEFT-4）。
    /// 写真を消す。**404（もう無い）は消せたのと同じ**（別の端末で先に消した回。
    /// `photoUpdate.ts` の `deleteMyPhoto` は行が無ければ 404）。失敗と読むと、
    /// もう無い写真の画面に留まり、削除を押すたびにエラーになる
    ///
    /// `withStory`（2026-11-11 判断・`api-user/src/storyKeptDelete.ts`）: ストーリーから作った写真は、
    /// 元のストーリーも一緒に消す（true）／写真だけ消す（false）を選んで送る。nil は今までの動き
    func delete(photoId: String, withStory: Bool? = nil) async throws {
        // 消すと Vol. の番号が繰り上がる（`MagazineVolume`・2026-11-19）。消せなかった回も捨てて読み直させる
        defer { MagazineVolume.forget() }
        do {
            try await api.authorizedVoid(
                .delete,
                "/photos/\(encoded(photoId))",
                query: withStory.map { ["withStory": $0 ? "1" : "0"] } ?? [:]
            )
        } catch where SocialService.isNotFound(error) {
            return
        }
    }
}

/// `PUT /user/photos/order` の本文
private struct PhotoOrderBody: Encodable {
    let field: String
    let items: [Item]

    struct Item: Encodable {
        let id: String
        let profileAt: String?
        let postOrder: Int?

        private enum CodingKeys: CodingKey { case id, value }

        /// 値を消す写真は `value: null` を**省かずに**書く（鍵が無いとサーバーが 400 で断る）
        func encode(to encoder: any Encoder) throws {
            var row = encoder.container(keyedBy: CodingKeys.self)
            try row.encode(id, forKey: .id)
            if let postOrder { try row.encode(postOrder, forKey: .value) } else { try row.encode(profileAt, forKey: .value) }
        }
    }
}

/// 写真の部分更新。nil は JSON に載らない＝「触らない」。
///
/// **撮影日は 1990年以降・未来でない日付**でないとサーバーが 400 を返す。
struct PhotoPatch: Encodable {
    /// 題・説明。**`{ja, en}` の写真で英語を消さない形**を `LocalizedEdit` が作る
    var title: LocalizedPatchValue?
    var description: LocalizedPatchValue?
    var location: String?
    var category: String?
    var tags: [String]?
    var date: String?
    var published: Bool?
    /// 撮影地の座標。**候補から選んだときだけ送る。**
    ///
    /// 送らずに `location` だけ変えると、サーバーは
    /// 「地名から起こした座標（`geoApprox`）」を**消す**
    /// （`photoUpdate.ts`。新しい地名に古い近似座標は合わないため）。
    /// ＝**撮影地を直した写真が地図から消える**。候補から選んだ回は
    /// 座標も一緒に送って、地図に残す。
    var coords: Photo.Coords?
    /// 写真に付ける曲。**`POST /upload/save` は受け取らない**ので、
    /// 投稿のあとに `PUT /photos/{id}` で付ける（`api-user/src/upload.ts` の
    /// 本文には song が無く、`photoUpdate.ts` にはある）
    var song: Photo.Song?
    /// 付けた曲を**外す**（本文に `"song": null`・2026-12-21）。`song` の nil は「触らない」
    var clearSong = false

    /// 公開範囲。**`nil` は「触らない」**。外すときは空文字を送る
    /// ——キーが本文に無いと、サーバーは既にある印をそのまま残す
    /// （`photoUpdate.ts` の `hasAudience`）。`Audience.patchValue` が作る。
    var audience: String?

    /// 座標を**消す**（本文に `"coords": null` を載せる）。
    ///
    /// `coords` の `nil` は「触らない」なので、それだけでは消せない——撮影地を
    /// 空にして保存しても座標が残り、地図とページに約1kmのピンが立ち続けていた。
    /// サーバーは `"coords" in body` で見て、使えない値（null）なら消す
    /// （`photoUpdate.ts` の `applyMeta("coords", …)`）
    var clearCoords = false
    /// 撮影スポットの紐付けを**外す**（本文に `"spotId": null`・2026-10-14）。
    /// 撮影地を台帳のスポットの名前から離したとき（`EditPlaceRules.clearsSpotId`）。
    /// サーバーは null か空文字で外す（`photoUpdate.ts` の `applyMeta("spotId", …)`）。付ける口はここに無い
    var clearSpotId = false
    /// 「この写真を見て撮影」の元の写真を**外す**（本文に `"inspiredBy": null`・2026-10-14）。
    /// サーバーは null か空文字で外す（`photoUpdate.ts`。確かめずに REMOVE）。付け直す口はここに無い
    var clearInspiredBy = false
    /// 自動の結び（2026-10-31・journey.photo-ios#425）。`.off` は `"spotAuto": "off"`（外す）、
    /// `.auto` は `"spotAuto": null`（外した印を消して自動に戻す）。nil は触らない。本人だけ
    /// （サーバーの `photoUpdate.ts` の `sanitizeSpotAuto`）
    var spotAuto: SpotAutoChange?
    /// 旅と日常の入れ替え（`"daily"` か `"trip"`・2026-12-31）。nil は触らない。送るのは `DailyMove` だけ
    var kind: String?

    enum SpotAutoChange: Equatable {
        case off
        case auto
    }

    var isEmpty: Bool {
        title == nil && description == nil && location == nil
            && category == nil && tags == nil && date == nil && published == nil
            && song == nil && coords == nil && audience == nil && !clearCoords && !clearSpotId
            && !clearInspiredBy && !clearSong && spotAuto == nil && kind == nil
    }

    private enum CodingKeys: String, CodingKey {
        case title, description, location, category, tags, date, published, coords, song, audience, spotId
        case inspiredBy, spotAuto, kind
    }

    /// 自動生成と同じく **nil のキーは載せない**。`clearCoords` のときだけ
    /// `coords: null` を明示する
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(title, forKey: .title)
        try c.encodeIfPresent(description, forKey: .description)
        try c.encodeIfPresent(location, forKey: .location)
        try c.encodeIfPresent(category, forKey: .category)
        try c.encodeIfPresent(tags, forKey: .tags)
        try c.encodeIfPresent(date, forKey: .date)
        try c.encodeIfPresent(published, forKey: .published)
        try c.encodeIfPresent(kind, forKey: .kind)
        if let coords {
            try c.encode(coords, forKey: .coords)
        } else if clearCoords {
            try c.encodeNil(forKey: .coords)
        }
        if let song {
            try c.encode(song, forKey: .song)
        } else if clearSong {
            try c.encodeNil(forKey: .song)
        }
        try c.encodeIfPresent(audience, forKey: .audience)
        if clearSpotId { try c.encodeNil(forKey: .spotId) }
        if clearInspiredBy { try c.encodeNil(forKey: .inspiredBy) }
        switch spotAuto {
        case .off?: try c.encode(SpotAutoLink.off, forKey: .spotAuto)
        case .auto?: try c.encodeNil(forKey: .spotAuto)
        case nil: break
        }
    }
}
