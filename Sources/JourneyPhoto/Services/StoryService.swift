import Foundation

/// ストーリー（24時間で消える投稿）。
struct StoryService {

    private let api: APIClient
    private let uploads: UploadService

    init(api: APIClient) {
        self.api = api
        // 見本の通信（UI テスト・Debug のみ）では本体も端末の中の答え手へ。ふだんは今までどおり背景の転送
        // （`UploadService.app`・`AppEnvironment.uploads` と同じ）。2026-11-13 判断（札 #596）: 投稿 → ストーリーに載せる →
        // 見る、を UI テストで通すため。Release は `PreviewBackend.transfer` が nil なので変わらない
        self.uploads = UploadService.app(api: api)
    }

    /// パスに入れる ID。**英数字・`-`・`_` 以外は要求を出さずに失敗にする**（`PathID`）
    private func encoded(_ value: String) throws -> String {
        try PathID.segment(value)
    }

    /// 一覧。**応答は配列そのもの**（`{ items: [...] }` ではない）。
    /// ブロックした相手・された相手は両向きに落とされて返る。
    func list() async throws -> [Story] {
        try await api.authorized(.get, "/stories", as: [Story].self)
    }

    private struct Created: Decodable { let story: Story? }

    /// 上げ終えた画像。**送り直しで二重に出さないための目印**（`StoryUploadCenter` が
    /// 1本ごとに覚え、端末にも書く）
    struct UploadedMedia: Codable, Equatable {
        let key: String
        let publicUrl: String
        /// 上げた時刻。**古い目印は使わない**（`isFresh`）
        var uploadedAt: Date?

        /// 目印を使ってよいか。一覧（`GET /stories`）は期限内の行しか返さないので、
        /// 24時間を過ぎると「出ていたか」を確かめられない。しかも期限切れの掃除や
        /// 削除で画像の実体は消えている——古い目印で行を作ると、壊れた画像の
        /// 1本がフォロワーに出る。**少し手前（23時間）で上げ直しに切り替える**
        func isFresh(now: Date = Date()) -> Bool {
            guard let uploadedAt else { return false }
            return now.timeIntervalSince(uploadedAt) < 23 * 60 * 60
        }
    }

    /// 1本を出す（裏の係 `StoryUploadCenter` から呼ぶ）。
    ///
    /// 🔴 **送り直しで2本にしない。** サーバーは行の id を毎回新しく作る
    /// （`story-${randomUUID()}`・`stories.ts`）ので、行を作る要求が届いたのに
    /// 返事だけ落ちた回（圏外・タイムアウト・504）に送り直すと必ず2本になっていた。
    /// そこで:
    ///
    /// 1. 上げ終えた画像を `record` で覚えてもらう
    /// 2. 行を作る要求が**サーバーに断られた**（4xx）ときだけ画像を片づけ、目印を消す
    /// 3. **届いたか分からない**失敗（通信・5xx・応答の読み違い）では画像を残す
    /// 4. 送り直しで目印があれば、**先に一覧を読んで同じ画像の自分の1本を探す**。
    ///    在れば出せていたので何もしない。無ければ上げ直さずに行だけ作る
    /// 5. ただし目印が古ければ（`isFresh`）画像を片づけて上げ直す。片づけを 409 で
    ///    断られたら、その鍵を行が使っている（前の回に出せていた）ので送ったことにする。
    ///    掃除が行ごと消したあとは見分けられず、上げ直す
    func post(_ job: StoryUploadCenter.Job, ownerId: String,
              record: @escaping @MainActor @Sendable (UploadedMedia?) -> Void) async throws {  // 送る糸から渡して呼ぶ（2026-11-25 Swift 6）
        let media: UploadedMedia
        if let uploaded = job.uploaded {
            // **目印があれば、古くても先に一覧で探す**（期限内の1本がまだ出ていれば
            // 二重になる）。一覧を読めなければ投げる（出たか分からないまま行を作らない）
            let listed = try await list()
            if listed.contains(where: { Self.isSameMedia($0, uploaded, ownerId: ownerId) }) { return }
            if uploaded.isFresh() {
                media = uploaded
            } else {
                // 古い目印の画像は使わない（掃除で実体が消えている）。片づけてから上げ直す。
                // **片づけを断られたら（409）、その画像はもう行に使われている**——
                // 前の回に出せていた（期限切れから次の掃除までの間・「自分用に残す」で
                // 棚に移った行・写真として残した行）。送ったことにする。
                // ⚠️ 掃除が行ごと消したあと（既定の投稿は期限から遅くとも1時間以内。毎時5分の掃除）は
                // 409 が返らず見分けられない。そのときは上げ直して、もう1本出る
                if try await discardStale(key: uploaded.key) == .inUse { return }
                await record(nil)
                media = try await upload(job)
                await record(media)
            }
        } else {
            media = try await upload(job)
            await record(media)
        }
        // **catch の中で await しない**（Xcode 26.3 の SILGen が落ちた形に近い）。
        // 失敗を外へ持ち出してから片づける
        var failure: Error?
        do {
            _ = try await createRecord(media, audience: job.audience, caption: job.caption, location: job.location,
                                       coords: job.coords, song: job.song,
                                       durationSec: job.durationSec, archive: job.archive,
                                       allowReplies: job.allowReplies, texts: job.texts,
                                       songOnPhoto: job.songOnPhoto,
                                       locationOnPhoto: job.locationOnPhoto,
                                       mediaType: job.video == nil ? "image" : "video",
                                       sharedPhotoId: job.sharedPhotoId,
                                       photoText: job.photoText)
        } catch {
            failure = error
        }
        guard let failure else { return }
        if case .server(let status, _)? = failure as? APIError, (400..<500).contains(status) {
            // 断られた＝行は出来ていない。画像を片づけ、次は上げ直す
            await uploads.discard(key: media.key)
            await record(nil)
        }
        throw failure
    }

    private enum DiscardResult { case removed, inUse }

    /// 古い目印の画像を片づける。**使われている鍵はサーバーが 409 で断る**
    /// （`upload.ts` の `discardUpload`——写真とストーリーの行が指している鍵）。
    /// 確かめられなかった（503・通信）ときは投げる——出ていたか分からないまま上げ直さない
    private func discardStale(key: String) async throws -> DiscardResult {
        struct Body: Encodable { let key: String }
        do {
            try await api.authorizedVoid(.delete, "/upload/discard", body: Body(key: key))
            return .removed
        } catch {
            if case .server(let status, _)? = error as? APIError {
                if status == 409 { return .inUse }
                // 本文・鍵の形を断られた（400/403）は、使用中かを確かめたうえでの
                // 返事ではないが、同じ人の presign から出た鍵なので実際には来ない。
                // **401（ログイン切れ）・429（絞り込み）は確かめていないので投げる**
                // ——片づけた扱いにすると目印を失い、次の送り直しで二重になり得る
                if status == 400 || status == 403 { return .removed }
            }
            throw error
        }
    }

    /// その1本が、覚えておいた画像で出た自分のストーリーか。
    ///
    /// サーバーは `src` を `publicUrl` から導いた鍵で作り直す（`canonicalUploadUrl`
    /// ——配信元の URL に差し替える）ので、URL をそのまま比べずに**道（＝鍵）で比べる**
    static func isSameMedia(_ story: Story, _ media: UploadedMedia, ownerId: String) -> Bool {
        guard story.userId == ownerId, let url = URL(string: story.src) else { return false }
        let path = url.path.hasPrefix("/") ? String(url.path.dropFirst()) : url.path
        return !path.isEmpty && path == media.key
    }

    /// 1本ぶんの本体を上げる。動画（札 #500）なら動画のファイル、写真なら焼き込み済みの JPEG
    func upload(_ job: StoryUploadCenter.Job) async throws -> UploadedMedia {
        guard let video = job.video else { return try await upload(imageData: job.imageData) }
        return try await upload(videoFile: video.fileURL, fileType: video.fileType)
    }

    /// 動画を上げる。**申告する大きさは実際に置く本体の長さ**（加工前の長さを申告すると 403・`upload.ts` の注記）。
    /// 50MB を超える本体は要求を出さずに断る（書き出しの段で収めているので、ここに来るのは想定外）
    func upload(videoFile url: URL, fileType: String) async throws -> UploadedMedia {
        guard let ext = StoryVideoRules.fileExtension(forFileType: fileType) else {
            throw StoryVideoRules.Problem.exportFailed
        }
        // 50MB を一度に載せる（`transfer.upload` が Data を受ける形）。ファイルの写しで済むよう map する
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), !data.isEmpty else {
            throw StoryVideoRules.Problem.importFailed
        }
        if let problem = StoryVideoRules.problem(exportedBytes: data.count) { throw problem }
        let presigned = try await uploads.presign(fileName: "story.\(ext)", fileType: fileType, fileSize: data.count)
        do {
            try await uploads.put(data: data, to: presigned)
        } catch {
            await uploads.discard(key: presigned.key)
            throw error
        }
        return UploadedMedia(key: presigned.key, publicUrl: presigned.publicUrl, uploadedAt: Date())
    }

    /// 画像を上げる（置き場所をもらって本体を置く）。置けなかったら片づけて投げる
    func upload(imageData: Data) async throws -> UploadedMedia {
        let presigned = try await uploads.presign(
            fileName: "story.jpg", fileType: "image/jpeg", fileSize: imageData.count
        )
        do {
            try await uploads.put(data: imageData, to: presigned)
        } catch {
            await uploads.discard(key: presigned.key)
            throw error
        }
        return UploadedMedia(key: presigned.key, publicUrl: presigned.publicUrl, uploadedAt: Date())
    }

    /// 上げた画像でストーリーの行を作る。**失敗しても画像は片づけない**
    /// （届いたか分からない回に片づけると、出来ていた1本の画像が消える。
    /// 片づけるかは呼び手 `post` が失敗の種類で決める）。
    ///
    /// **`key` は送らない。** サーバーは検証済みの `publicUrl` から導く。
    /// 受け取っていた頃は、自分の正当な URL と一緒に他人のキーを送り、
    /// 自分のストーリーを消すだけで相手のファイルを消せた
    /// （`api-user/src/stories.ts` の注記）。
    ///
    /// 🔴 **見せる相手（`audience`）に既定の値を置かない**（札 #1108）。渡し忘れると、親しい友達だけの
    /// つもりの1本がフォロワー全員に出る。サーバーは知らない値を 400 で断る（`api-user/src/storyAudience.ts`）。
    @discardableResult
    func createRecord(_ media: UploadedMedia, audience: StoryAudience, caption: String?, location: String?,
                      coords: Photo.Coords?, song: Photo.Song? = nil, durationSec: Int? = nil,
                      archive: Bool = false, allowReplies: Bool = true,
                      texts: [StoryPostText]? = nil, songOnPhoto: Bool = false,
                      locationOnPhoto: Bool = false,
                      mediaType: String = "image",
                      sharedPhotoId: String? = nil, photoText: String? = nil) async throws -> Story? {
        struct Body: Encodable {
            let publicUrl: String
            let caption: String?
            let mediaType: String
            let location: String?
            let coords: Coords?
            /// ストーリーのBGM。**`title` と https の `previewUrl` が要る**
            /// （`stories.ts` はホストまで見て、外部の任意URLを弾く）
            let song: Photo.Song?
            /// 表示秒数。**3〜15**（`stories.ts` が丸める）。既定の5なら送らない
            let durationSec: Int?
            /// 24時間のあとも自分用に残すか。**`true` のときだけ送る**
            /// ——サーバーは `archive === true` だけを見る（`stories.ts`）。
            /// 残したものだけがハイライトに入れられる
            let archive: Bool?
            /// 返信を受けるか。**切ったときだけ `false` を送る**（Web の `StoriesBar` と同じ）
            /// ——サーバーは `false` のときだけ返信と ♡ を断る（`storyAllowsReplies`）
            let allowReplies: Bool?
            /// 写真の上にデータで置くもの（投票など）。**文字の項目があると、サーバーは `caption` を
            /// この中の文字から作り直す**（photo-gallery #257 より前のサーバーは、文字が無くても
            /// 作り直していた。`StoryPostText.caption` の注釈）
            let texts: [StoryPostText]?
            /// 曲の札を写真に焼き込んだ（見る画面の ♪ の行を出さない）。**曲があって、
            /// 札を置いたときだけ `true` を送る**
            let songOnPhoto: Bool?
            /// 撮影地の札を写真に焼き込んだ（見る画面は固定の撮影地の札を出さない・札 #499）。
            /// **撮影地の文字があって、札を置いたときだけ `true` を送る**（`songOnPhoto` と同じ形）
            let locationOnPhoto: Bool?
            /// 紹介した写真の id（札 #541 の ①）。**紹介のときだけ送る**。紹介できるのは自分の、全体に公開した
            /// 写真だけ（2026-11-12・#577）。サーバーは人の写真を 403「この写真はストーリーで紹介できません」、
            /// 無い・公開でない写真を 404 で断る（`storyPhotoShare.ts`）。断りの文は送る係がそのまま出す
            /// （`APIError.description`・`StoryQueue.partialFailure`）
            let sharedPhotoId: String?
            /// 写真に焼き込んだ文字の文（`StoryTextEditing.photoText`・2026-12-22）。投稿として残したときの題と
            /// 読み上げに使う。`caption` に入れないのは、見る画面が下の欄にも描いて2度出るため
            let photoText: String?
            /// 見せる相手。**親しい友達のときだけ `"closeFriends"` を送る**（フォロワーは欄ごと送らない）
            let audience: String?
            struct Coords: Encodable { let lat: Double; let lng: Double }
        }
        // 座標は地名とセットのときだけ持つ（名前の無い点は画面に出しようがない）
        let body = Body(
            publicUrl: media.publicUrl,
            caption: caption?.isEmpty == true ? nil : caption,
            mediaType: mediaType,
            // **動画には位置・座標・表示秒数を付けない**（札 #500・サーバーは動画の分を捨てる。送らないことで
            // 片側だけの防御にしない・`StoryVideoRules.sendsLocation`）
            location: StoryVideoRules.sendsLocation(mediaType: mediaType) && location?.isEmpty == false ? location : nil,
            coords: StoryVideoRules.sendsLocation(mediaType: mediaType) && location?.isEmpty == false
                ? coords.map { Body.Coords(lat: $0.lat, lng: $0.lng) } : nil,
            song: song,
            durationSec: StoryVideoRules.sendsDuration(mediaType: mediaType) ? Self.storedDuration(durationSec) : nil,
            archive: archive ? true : nil,
            allowReplies: allowReplies ? nil : false,
            texts: texts?.isEmpty == false ? texts : nil,
            songOnPhoto: song != nil && songOnPhoto ? true : nil,
            locationOnPhoto: StoryVideoRules.sendsLocation(mediaType: mediaType) && location?.isEmpty == false
                && locationOnPhoto ? true : nil,
            sharedPhotoId: sharedPhotoId?.isEmpty == false ? sharedPhotoId : nil,
            photoText: photoText?.isEmpty == false ? photoText : nil,
            audience: audience.wireValue
        )
        return try await api.authorized(.post, "/stories", body: body, as: Created.self).story
    }

    /// 捨てた送信の画像を片づける。**使われている鍵はサーバーが消さない**
    /// （`upload.ts` の `discardUpload` は保存済みの写真とストーリーの鍵を残す）ので、
    /// 実は出来ていた1本の画像を消してしまうことは無い
    func discardUpload(key: String) async {
        await uploads.discard(key: key)
    }

    /// 既定（5秒）なら送らない——サーバーも既定は保存しない
    /// （`stories.ts` の `STORY_DEFAULT_DURATION_SEC`）。
    static let defaultDurationSec = 5
    static let durationRange = 3...15
    /// 作る画面で選べる秒数（2026-09-30・owner「細かい時間いらない」で 3〜15 の13択から3択に）。
    /// **幅（`durationRange`）は変えない**——前に選べた秒数で出したストーリーも、そのまま読む
    static let durationChoices = [5, 10, 15]

    /// いま選べる秒数のうち近いもの（同じ近さなら短い方）
    static func nearestDurationChoice(_ value: Int) -> Int {
        durationChoices.min { abs($0 - value) < abs($1 - value) } ?? defaultDurationSec
    }

    static func storedDuration(_ value: Int?) -> Int? {
        guard let value else { return nil }
        let clamped = min(durationRange.upperBound, max(durationRange.lowerBound, value))
        return clamped == defaultDurationSec ? nil : clamped
    }

    func delete(id: String) async throws {
        try await api.authorizedVoid(.delete, "/stories/\(encoded(id))")
    }

    /// 見たことを伝える。**失敗しても画面は止めない**（既読が付かないだけ）。
    func markViewed(id: String) async {
        _ = try? await api.authorizedVoid(.post, "/stories/\(encoded(id))/view")
    }

    /// **応答の鍵は `viewers`**（`users` ではない）。`api-user/src/stories.ts`
    /// の `getStoryViewers` が `{ viewers, count }` を返す。
    struct ViewerList: Decodable { let viewers: [StoryViewer]? }

    /// 見た人の一覧。**本人だけが読める**（他人が叩くと 403）。
    func viewers(id: String) async throws -> [StoryViewer] {
        try await api.authorized(.get, "/stories/\(encoded(id))/viewers", as: ViewerList.self).viewers ?? []
    }

    struct ReplyList: Decodable { let items: [StoryReply]? }

    func replies(id: String) async throws -> [StoryReply] {
        try await api.authorized(.get, "/stories/\(encoded(id))/replies", as: ReplyList.self).items ?? []
    }

    /// 文字の返信。応答の `dm` 欄（2026-11-10・会話に写ったか）を返す。**欄が無い・読めない応答でも返信は成功**
    /// （`StoryReplyOutcome.unknown`＝今までの作り）
    ///
    /// 返信も反応も、同じ中身の送り直しは同じ鍵（`id`・`SendKeys`）で送る。答えだけ落ちて届いていた回に、2つ付かない
    @discardableResult
    func reply(id: String, text: String, store: Locked<TypingDrafts> = TypingDrafts.session) async throws -> StoryReplyOutcome {
        struct Body: Encodable { let text: String; let id: String }
        let key = store.withLock { $0.sendKeys.key(for: .storyReply(id), text: text) }
        let data = try await api.authorizedVoid(.post, "/stories/\(encoded(id))/replies", body: Body(text: text, id: key))
        store.withLock { $0.sendKeys.sent(.storyReply(id), text: text) }
        return (try? JSONDecoder.api.decode(StoryReplyOutcome.self, from: data)) ?? .unknown
    }

    /// 定型の反応。**サーバーが受けるのはこの6つだけ**
    /// （`api-user/src/storyReplies.ts` の `REACTIONS`。一覧に無い絵文字は
    /// 本文として扱われ、上限と切り詰めを通る）。
    static let reactions = ["❤️", "😍", "😂", "😮", "😢", "👏"]

    func react(id: String, emoji: String, store: Locked<TypingDrafts> = TypingDrafts.session) async throws {
        struct Body: Encodable { let emoji: String; let id: String }
        let key = store.withLock { $0.sendKeys.key(for: .storyReaction(id), text: emoji) }
        try await api.authorizedVoid(.post, "/stories/\(encoded(id))/replies", body: Body(emoji: emoji, id: key))
        store.withLock { $0.sendKeys.sent(.storyReaction(id), text: emoji) }
    }

    /// 投票スタンプに票を入れる（`POST /stories/{id}/vote`・`choice` は "a" か "b"）。
    /// **1人1票・入れ直せない**（サーバーが断る）。返りは入れたあとの票の状態
    func vote(id: String, choice: String) async throws -> StoryVoteState {
        struct Body: Encodable { let choice: String }
        return try await api.authorized(.post, "/stories/\(encoded(id))/vote", body: Body(choice: choice),
                                        as: StoryVoteState.self)
    }

    /// 24時間で消える前に、自分の写真として残す。**作った写真の id を返す**（2026-11-11・
    /// 「写真にしました ›」の札で写真へ飛ぶため）。読めなければ nil（残すのは成功している）。
    /// 自分用に残すストーリー（`archive`）も残せる——サーバーが画像を写して切り離す（`storyKeptMedia.ts`）
    @discardableResult
    func keep(id: String) async throws -> String? {
        struct Kept: Decodable { let photoId: String? }
        let data = try await api.authorizedVoid(.post, "/stories/\(encoded(id))/keep")
        return (try? JSONDecoder().decode(Kept.self, from: data))?.photoId
    }
}

struct Story: Decodable, Identifiable, Equatable {
    let id: String
    let src: String
    let userId: String?
    let displayName: String?
    let caption: String?
    let mediaType: String?
    let location: String?
    let coords: Photo.Coords?
    let createdAt: String?
    let expiresAt: String?
    /// **本人にしか返らない**（見た人には落として返る）
    let replyCount: Int?
    /// 投稿者が選んだ表示秒数（3〜15）。**既定の5は保存されないので `nil`**。
    /// 復号していなかった頃は、投稿画面で選んだ秒数が閲覧では一度も効いていなかった
    let durationSec: Int?
    /// 付けた曲（`stories.ts` が保存して返している）。**復号していなかったので、
    /// 曲つきのストーリーでも閲覧画面に曲名が出なかった**
    let song: Photo.Song?
    /// 返信（♡ も含む）を受けるか。**`false` のときだけ入って返る**（既定の「受ける」は
    /// 保存されない・`stories.ts`）。読んでいなかった頃は、Web で「返信を許可」を
    /// 切った投稿にも返信欄と ♡ が出て、送ると 403 で断られていた
    let allowReplies: Bool?
    /// 「アーカイブに自動保存」の印。**本人にだけ返る**（`stories.ts`）。
    /// 2026-11-11 から写真にもできる（前は `storyKeep.ts` が 409 で断っていた）
    let archive: Bool?
    /// 写真にしたときの写真の id（`POST /stories/{id}/keep`）。**本人にだけ返る**。
    /// 「写真にしました ›」の札と、消すときの「写真も一緒に消す」に使う（2026-11-11）
    let keptAs: String?
    /// 写真の上に**データで**置いたもの（文字・スタンプ・投票・`StoryTextItem`）。
    /// 置いていなければ空。**読んでいなかったので、Web で置いた文字も投票もアプリでは
    /// 見えなかった**
    let texts: [StoryTextItem]
    /// 票の状態（投票のあるストーリーにだけ付く）。**数は投稿者と入れた人にだけ返る**
    let vote: StoryVoteState?
    /// 曲の札を写真に焼き込んだ印（2026-09-30・owner「曲名が2か所に出てやだ」）。
    /// 2026-10-28 判断: **見る画面の ♪ の行はこの印に関わらず出す**（名前の下の1行・`songLineShown`）。
    /// 札は形を選べる飾りになり（`SongStickerStyle`）、明朝の題字・小さな帯では歌手が切れる・
    /// 札を外した人・Web の投稿では曲名がどこにも無い。印は送る形を変えないために読み書きだけ残す。
    /// **曲を鳴らすかどうかには使わない**（`songLine` は鳴らす判定にも使う）
    let songOnPhoto: Bool?
    /// 撮影地の札を写真に焼き込んだ印（札 #499）。立っていれば見る画面は固定の撮影地の札を出さない
    /// （札と二重に見える）。**撮影スポットへのひも付け（`location`・`coords`）は変わらない**。
    /// 旧版のアプリは印を読まないので、新版のストーリーが二重に見える（owner 了承・2026-11-08）
    let locationOnPhoto: Bool?
    /// **紹介した写真の id**（2026-11-11・札 #541 の ①「写真をストーリーで紹介」）。写真の詳細の
    /// 「共有 → ストーリーに載せる」で作った1本だけが持つ。見る画面は「写真を見る」でその写真へ。
    /// 写真がもう見られない（非公開・範囲を絞った・消した・退会・ブロック）とき、サーバーは本人以外に
    /// その1本ごと返さず、本人にはこの欄を落として返す（`api-user/src/storyPhotoShare.ts`）。
    /// 形の崩れた値は読まない（`PathID.isSafe`）
    let sharedPhotoId: String?
    /// 写真に焼き込んだ文字の文（2026-12-22）。**画面には描かない**（写真の中に在る）。読み上げに使う
    let photoText: String?
    /// 見せる相手（`audience`・`api-user/src/storyAudience.ts`）。本人にも、親しい友達として見る人にも返る
    /// （どちらの見る画面にも「★ 親しい友達」を出す）。無い・`"everyone"` はフォロワー全員向け。それ以外は親しい友達だけ（空や知らない値も狭い側に読む・サーバーの
    /// `storyAudienceOf` と同じ）
    let audience: String?

    /// 親しい友達だけに見せる1本か。**この1本は投稿として残せない**（サーバーが 400 で断る・`storyKeep.ts`）
    var isCloseFriendsOnly: Bool {
        guard let audience else { return false }
        return audience != "everyone"
    }

    /// 見る画面に固定の撮影地の札を出すか。焼き込んだ1本は出さない
    var showsLocationCard: Bool { locationOnPhoto != true }

    var imageURL: URL? { URL(string: src) }

    /// 返信欄と ♡ を出すか（Web の `item?.allowReplies !== false` と同じ）
    var acceptsReplies: Bool { allowReplies != false }

    /// 曲の行に出す文字（「曲名 · アーティスト」）。曲が無ければ nil
    /// **作成画面の曲の札と同じ文字**（`SongSticker.text`。2か所で作ると片方だけ変わる）
    var songLine: String? {
        song.flatMap(SongSticker.text(for:))
    }
    /// 見る画面の名前の下に出す曲の行。**札を焼き込んだ1本でも出す**（2026-10-28 判断・`songOnPhoto` の注記）
    var songLineShown: String? {
        songLine
    }
    var isVideo: Bool { mediaType == "video" }

    var authorName: String {
        if let displayName, !displayName.isEmpty { return displayName }
        return Labels.Common.unnamedUser
    }
    private enum CodingKeys: String, CodingKey {
        case id, src, userId, displayName, caption, mediaType, location, coords
        case createdAt, expiresAt, replyCount, durationSec, song, allowReplies, archive, keptAs, texts, vote
        case songOnPhoto, locationOnPhoto, sharedPhotoId, audience, photoText
    }

    /// **曲だけは壊れていても捨てる。** 一覧は配列1本で復号するので、
    /// 1本の曲の形が崩れていると**全員のストーリーが消える**。曲は飾りなので、
    /// 読めなければ曲なしとして出す
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        src = try c.decode(String.self, forKey: .src)
        userId = try c.decodeIfPresent(String.self, forKey: .userId)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
        caption = try c.decodeIfPresent(String.self, forKey: .caption)
        mediaType = try c.decodeIfPresent(String.self, forKey: .mediaType)
        location = try c.decodeIfPresent(String.self, forKey: .location)
        coords = try c.decodeIfPresent(Photo.Coords.self, forKey: .coords)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
        expiresAt = try c.decodeIfPresent(String.self, forKey: .expiresAt)
        replyCount = try c.decodeIfPresent(Int.self, forKey: .replyCount)
        durationSec = try c.decodeIfPresent(Int.self, forKey: .durationSec)
        song = (try? c.decodeIfPresent(Photo.Song.self, forKey: .song)) ?? nil
        // 形が崩れていても一覧ごと落とさない（読めなければ既定＝受ける）
        allowReplies = (try? c.decodeIfPresent(Bool.self, forKey: .allowReplies)) ?? nil
        archive = (try? c.decodeIfPresent(Bool.self, forKey: .archive)) ?? nil
        keptAs = ((try? c.decodeIfPresent(String.self, forKey: .keptAs)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
        // **壊れた1つで一覧ごと落とさない**（1つずつ読み、読めないものは捨てる）
        let raws = ((try? c.decodeIfPresent([StoryTextItem.Lossy].self, forKey: .texts)) ?? nil) ?? []
        texts = StoryTextItem.parseList(raws.compactMap(\.raw))
        vote = (try? c.decodeIfPresent(StoryVoteState.self, forKey: .vote)) ?? nil
        songOnPhoto = (try? c.decodeIfPresent(Bool.self, forKey: .songOnPhoto)) ?? nil
        locationOnPhoto = (try? c.decodeIfPresent(Bool.self, forKey: .locationOnPhoto)) ?? nil
        photoText = ((try? c.decodeIfPresent(String.self, forKey: .photoText)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
        // 紹介した写真の id。形の崩れた値（`/` を含む等）は捨てる（行き先の URL に入れるため）
        let shared = (try? c.decodeIfPresent(String.self, forKey: .sharedPhotoId)) ?? nil
        sharedPhotoId = shared.flatMap { PathID.isSafe($0) ? $0 : nil }
        // 形が崩れていても一覧ごと落とさない。**文字でない値は狭い側**（親しい友達）に読む
        if c.contains(.audience), (try? c.decodeNil(forKey: .audience)) == false {
            audience = (try? c.decode(String.self, forKey: .audience)) ?? "closeFriends"
        } else {
            audience = nil
        }
    }
}

/// ストーリーを見た人。名前を出していない人は `displayName` が無い。
struct StoryViewer: Decodable, Identifiable, Equatable {
    let userId: String
    let displayName: String?
    let deleted: Bool?
    /// 見た時刻（ISO8601）
    let at: String?

    var id: String { userId }

    var name: String {
        if deleted == true { return Labels.Common.deletedUser }
        if let displayName, !displayName.isEmpty { return displayName }
        return Labels.Common.unnamedUser
    }
}

struct StoryReply: Decodable, Identifiable, Equatable {
    /// サーバーが id を持たない回があるので、無ければ相手と時刻で作る
    let rawId: String?
    let uid: String?
    let name: String?
    let text: String?
    /// **定型の反応**（❤️😍😂😮😢👏）。`api-user/src/storyReplies.ts` は
    /// これを `text` ではなく `emoji` に入れて返す——見ていないと**空行**になる
    let emoji: String?
    let t: String?
    /// 返信した人が退会している（`storyReplies.ts` が読むときに立てる）。
    /// 見た人の一覧（`StoryViewer.deleted`）と同じ扱い——**その人のページへは行かせない**
    let deleted: Bool?

    var id: String { rawId ?? [(uid ?? ""), (t ?? "")].joined(separator: "|") }

    /// 行から行ける人のページ。**退会した人は nil**（ページはもう無い。`StoryInsightsView` の
    /// 退会した人の行が押せないのと同じ）
    var profileUserId: String? { deleted == true ? nil : uid }

    /// 出す名前。退会した人は端末の言葉で「退会したユーザー」（`StoryViewer.name` と同じ）
    var displayName: String {
        if deleted == true { return Labels.Common.deletedUser }
        return name ?? L("だれか", "Someone")
    }

    /// ブロックの項目に出す名前（`StoryPlayback.blockTitle`）。**名前が無い人・退会した人は nil**
    /// ——「だれか をブロック」「退会したユーザー をブロック」と言わず「この人をブロック」にする（2026-11-30）
    var blockName: String? { deleted == true ? nil : name }

    /// 画面に出す中身。絵文字の反応は `emoji` に入っている。
    var body: String { (text?.isEmpty == false ? text : nil) ?? emoji ?? "" }

    /// 定型の反応（♡ など）か。**返信の数・一覧には数えない**
    /// ——反応の画面（`StoryInsightsView`）の「いいね」と「返信」の分け方と同じ
    var isReaction: Bool { emoji?.isEmpty == false }

    private enum CodingKeys: String, CodingKey {
        case rawId = "id"
        case uid, name, text, emoji, t, deleted
    }
}

extension Array where Element == StoryReply {
    /// 文章の返信だけ（反応を除く）
    var textReplies: [StoryReply] { filter { !$0.isReaction } }
    /// 反応（いいね）の数。**1人1つに数える**——サーバーは反応を1件ずつ足し
    /// （1人10件まで・`storyReplies.ts`）、♡ を3回押した人が「いいね 3」になって
    /// いた（反応の一覧は1人1行なので数と並びが合わなかった）。相手の分からない
    /// 反応（`uid` が無い）は1件ずつ数える
    var reactionCount: Int {
        let reactions = filter(\.isReaction)
        let people = Set(reactions.compactMap(\.uid))
        return people.count + reactions.filter { $0.uid == nil }.count
    }
}
