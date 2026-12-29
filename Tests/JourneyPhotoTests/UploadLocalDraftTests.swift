import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 写真の投稿の端末の下書き（`UploadDraftStore`・`UploadViewModel.saveDraft/restoreDraft`・2026-10-11）。
///
/// 🔴 投稿の画面を閉じると、選んだ写真と書いた題・説明が全部消えていた（「投稿をやめる」「書き続ける」の2択）
@MainActor
final class UploadLocalDraftTests: XCTestCase {

    /// 試験ごとに別の控えと置き場（端末の控えを汚さない・`PushPrimerTests` と同じ形）
    private let defaults = UserDefaults(suiteName: "UploadLocalDraftTests.\(UUID().uuidString)")!
    nonisolated private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("UploadLocalDraftTests-\(UUID().uuidString)")

    override func setUp() {
        super.setUp()
        ScriptedProtocol.reset()
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        ScriptedProtocol.reset()
        super.tearDown()
    }

    private func store() -> UploadDraftStore { UploadDraftStore(defaults: defaults, directory: directory) }

    private func model(owner: String?, session: URLSession? = nil) -> UploadViewModel {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedProtocol.self]
        let session = session ?? URLSession(configuration: config)
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!,
                            tokenProvider: StubTokenProvider(token: "t"), session: session)
        let model = UploadViewModel(uploads: UploadService(api: api, session: session), albums: AlbumService(api: api),
                                    photos: PhotoService(api: api), discovery: DiscoveryService(api: api))
        model.drafts = store()
        model.draftOwner = owner
        // 縮小画像は作らない（Linux の模型では作れない。作り直すことは別の試験で見る）
        model.makeDraftThumbnail = { _ in nil }
        return model
    }

    private func shot(_ byte: UInt8, coords: Photo.Coords? = nil) -> ImagePreparer.Prepared {
        var exif = ExifFields()
        exif.camera = "Apple iPhone 15 Pro"
        return ImagePreparer.Prepared(data: Data(repeating: byte, count: 16), fileName: "photo\(byte).jpg",
                                      contentType: "image/jpeg", exif: exif, coords: coords,
                                      takenOn: "2026-09-12", dominantColor: "#334455")
    }

    /// 本人の下書き（と書きかけ）の画像。**送信の控え（`Slot.send`・2026-10-16）の画像は数えない**——
    /// 送るたびに投稿ごとの控えを書くので、ここで見たい下書きの片づけと混ざる（控えは `NoDataLossTests`）
    private func imageFiles() -> [String] {
        let journalHead = String(UploadDraftStore.filePrefix(forKey: UploadDraftStore.keyPrefix + ":send:").dropLast())
        return ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasPrefix("upload-draft-") && !$0.hasPrefix(journalHead) }
    }

    /// 🔴 下書きの画像が読めなかった回は、知らせ(`errorMessage`)を入れて false を返す。知らせが無いと呼び出し側
    /// (`UploadView.restoreDraft`)が下書きを消す。知らせを外すと、ここで nil になって落ちる。下書きそのものも残る
    func testUnreadableDraftImageReportsInsteadOfSilentlyFailing() async {
        let first = model(owner: "a")
        var one = PendingPhoto(prepared: shot(1))
        one.title = "読めない"
        first.items = [one]
        XCTAssertTrue(first.saveDraft())
        // 「ファイルはあるのに読めない」を作る: 画像のファイルを消して、同じ名前の**ディレクトリ**に置き換える。
        // ファイルを消すだけだと、`draft(for:)` が(画像が無い記録は無効として)記録ごと外し(`UploadDraftStore` の
        // `allSatisfy hasImage`)、`restoreDraft` はその手前で知らせ無しに false を返す——別の経路で、画像を読む段階に来ない。
        // ディレクトリなら `fileExists` は真で `Data(contentsOf:)` だけが失敗する(`images(of:)` が nil を返す条件)
        let names = imageFiles()
        XCTAssertFalse(names.isEmpty, "前提: 画像のファイルがある")
        for name in names {
            let url = directory.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        }
        XCTAssertNotNil(store().draft(for: "a"), "前提: 記録は有効(ファイルは在る)のまま")

        let next = model(owner: "a")
        let restored = await next.restoreDraft()
        XCTAssertFalse(restored)
        XCTAssertNotNil(next.errorMessage, "知らせが無い(呼び出し側が下書きを消す)")
        XCTAssertNotNil(store().draft(for: "a"), "読めなかっただけで下書きの記録まで消えた")
    }

    // MARK: - 保存して開き直す

    /// 🔴 **閉じる前の写真・題・説明・まとめて付く欄が、開き直すとそのまま戻る**
    func testSavedDraftRestoresPhotosTextAndFields() async {
        let first = model(owner: "a")
        var one = PendingPhoto(prepared: shot(1, coords: Photo.Coords(lat: 34.12, lng: 133.66)))
        one.title = "高屋神社の雲海"
        one.caption = "朝5時"
        one.fillAutomatically("観音寺市")
        var two = PendingPhoto(prepared: shot(2))
        two.location = "どこか"
        two.pickedCoords = Photo.Coords(lat: 35.0, lng: 135.0)
        first.items = [one, two]
        first.tagsText = "雲海, 香川"
        first.category = "風景"
        first.chooseVisibility(published: true, audience: .followers)
        first.groupsAsOnePost = true
        first.selectedAlbumId = "album1"
        XCTAssertTrue(first.saveDraft(), "書けなかった")

        // 次に開いた画面（別のモデル）
        let next = model(owner: "a")
        XCTAssertNotNil(next.storedDraft, "開いたときに下書きが見つからない")
        let restored1 = await next.restoreDraft()
        XCTAssertTrue(restored1)
        XCTAssertEqual(next.items.map(\.prepared.data), [Data(repeating: 1, count: 16), Data(repeating: 2, count: 16)],
                       "写真の並びが変わった・戻らない")
        XCTAssertEqual(next.items.map(\.title), ["高屋神社の雲海", ""])
        XCTAssertEqual(next.items.map(\.caption), ["朝5時", ""])
        XCTAssertEqual(next.items.map(\.location), ["観音寺市", "どこか"])
        XCTAssertEqual(next.items[0].prepared.exif?.camera, "Apple iPhone 15 Pro")
        XCTAssertEqual(next.items[0].prepared.takenOn, "2026-09-12")
        XCTAssertEqual(next.items[1].pickedCoords, Photo.Coords(lat: 35.0, lng: 135.0))
        XCTAssertEqual(next.tagsText, "雲海, 香川")
        XCTAssertEqual(next.category, "風景")
        XCTAssertEqual(next.audience, .followers)
        XCTAssertTrue(next.published)
        XCTAssertTrue(next.groupsAsOnePost)
        XCTAssertEqual(next.selectedAlbumId, "album1")
        XCTAssertTrue(next.canSubmit, "戻した写真で投稿できない")
    }

    /// 選んだ「一緒に行った人」も戻る。選んだだけで書きかけに数える（確かめずに閉じて失わない）
    func testDraftKeepsCompanions() async {
        let first = model(owner: "a")
        XCTAssertFalse(first.hasDraft, "前提: 何も選んでいない")
        first.companions = [FollowUser(id: "u1", name: "mika_trip", deleted: nil, username: "mika"),
                            FollowUser(id: "u2", name: "ken", deleted: nil)]
        XCTAssertTrue(first.hasDraft, "選んだ人があるのに書きかけに数えない")
        first.items = [PendingPhoto(prepared: shot(1))]
        XCTAssertTrue(first.saveDraft())

        let next = model(owner: "a")
        let restored = await next.restoreDraft()
        XCTAssertTrue(restored)
        XCTAssertEqual(next.companions, first.companions)

        // 外して保存し直したら、もう戻らない
        next.companions = []
        XCTAssertTrue(next.saveDraft())
        let last = model(owner: "a")
        let restoredAgain = await last.restoreDraft()
        XCTAssertTrue(restoredAgain)
        XCTAssertTrue(last.companions.isEmpty)
    }

    /// 前の版が書いた下書き（一緒に行った人の欄が無い）も読める
    func testDraftWithoutCompanionsStillReads() throws {
        let old = #"{"items":[],"tagsText":"海","category":"","published":true,"audience":"everyone","groupsAsOnePost":false,"savedAt":"2026-12-01T00:00:00Z"}"#
        let draft = try JSONDecoder().decode(UploadDraftStore.Draft.self, from: Data(old.utf8))
        XCTAssertEqual(draft.tagsText, "海")
        XCTAssertNil(draft.companions)
    }

    /// 🔴 **自動で入れた地名は、戻しても「自動の地名」のまま**（座標を送る）。空にした写真は戻しても送らない
    /// ——欄の文字だけ戻すと、自動の地名が「人が書いた地名」になってピンが消える（`PlaceCoordsRule`）
    func testRestoredPlaceKeepsTheCoordsRule() async {
        let first = model(owner: "a")
        var auto = PendingPhoto(prepared: shot(1, coords: Photo.Coords(lat: 34.12, lng: 133.66)))
        auto.fillAutomatically("観音寺市")
        var cleared = PendingPhoto(prepared: shot(2, coords: Photo.Coords(lat: 34.12, lng: 133.66)))
        cleared.fillAutomatically("観音寺市")
        cleared.location = ""
        first.items = [auto, cleared]
        XCTAssertNotNil(first.items[0].coordsToSend(spots: []), "前提")
        XCTAssertNil(first.items[1].coordsToSend(spots: []), "前提")
        XCTAssertTrue(first.saveDraft())

        let next = model(owner: "a")
        let restored2 = await next.restoreDraft()
        XCTAssertTrue(restored2)
        XCTAssertNotNil(next.items[0].coordsToSend(spots: []), "戻した自動の地名で座標が落ちた")
        XCTAssertNil(next.items[1].coordsToSend(spots: []), "空にした撮影地の座標が、戻したら送られる")
    }

    /// 編集のレシピも戻る（元の写真に掛け直す——編集し直せる）
    func testRestoredDraftKeepsTheEditRecipe() async {
        let first = model(owner: "a")
        first.items = [PendingPhoto(prepared: shot(1))]
        let recipe = PhotoRecipe(exposure: 0.4, contrast: 0.3)
        XCTAssertTrue(first.applyEdit(first.items[0].id, recipe: recipe))
        XCTAssertTrue(first.saveDraft())

        let next = model(owner: "a")
        let restored3 = await next.restoreDraft()
        XCTAssertTrue(restored3)
        XCTAssertEqual(next.items[0].recipe, recipe.sanitized, "編集が消えた")
        XCTAssertEqual(next.items[0].prepared.data, Data(repeating: 1, count: 16), "書き出した絵ではなく元を残す")
    }

    /// 「自分のフィルム」や「おまかせ」で直した下書きは、色を持ったまま戻る（元のフィルムを消していても）
    func testRestoredDraftKeepsTheFilmLook() async {
        let first = model(owner: "a")
        first.items = [PendingPhoto(prepared: shot(1))]
        let look = PhotoLook(tint: 0.2, clarity: 0.3, curves: PhotoCurves(blue: PhotoToneCurve(ys: [0.1, 0.3, 0.5, 0.75, 1])))
        var recipe = PhotoRecipe(shadows: 0.2, preset: .init(id: "own-gone", strength: 0.7, look: look))
        // つまみを自分のフィルムに残した控えも戻る
        recipe.savedDials = ["own-b": PhotoRecipe(shadows: 0.2)]
        XCTAssertTrue(first.applyEdit(first.items[0].id, recipe: recipe))
        XCTAssertTrue(first.saveDraft())

        let next = model(owner: "a")
        let restored = await next.restoreDraft()
        XCTAssertTrue(restored)
        XCTAssertEqual(next.items[0].recipe, recipe, "フィルムの色が消えた")
    }

    // MARK: - 人ごと

    /// 🔴 **同じ端末で別の人がログインしても、前の人の下書きは見えない・戻らない**
    func testDraftIsPerUser() async {
        let a = model(owner: "a")
        a.items = [PendingPhoto(prepared: shot(1))]
        XCTAssertTrue(a.saveDraft())

        let b = model(owner: "b")
        XCTAssertNil(b.storedDraft, "別の人に前の人の下書きが見えた")
        let restored4 = await b.restoreDraft()
        XCTAssertFalse(restored4)
        XCTAssertTrue(b.items.isEmpty)

        // b が保存しても a の下書きは置き換わらない
        b.items = [PendingPhoto(prepared: shot(9))]
        XCTAssertTrue(b.saveDraft())
        let again = model(owner: "a")
        let restored5 = await again.restoreDraft()
        XCTAssertTrue(restored5)
        XCTAssertEqual(again.items.map(\.prepared.data), [Data(repeating: 1, count: 16)])
    }

    /// ログインしていない（持ち主が決まらない）なら保存しない
    func testNoOwnerSavesNothing() async {
        let model = model(owner: nil)
        model.items = [PendingPhoto(prepared: shot(1))]
        XCTAssertEqual(model.draftSaveBlock, .signedOut)
        XCTAssertFalse(model.saveDraft())
        XCTAssertTrue(imageFiles().isEmpty)
        XCTAssertNil(UploadDraftStore.key(for: ""), "空の userId の鍵を作った（人の区別が無くなる）")
    }

    // MARK: - 消す

    /// 「下書きを削除」で、記録も画像のファイルも消える。保存し直すと前の画像は残らない
    func testDiscardRemovesRecordAndImages() async {
        let first = model(owner: "a")
        first.items = [PendingPhoto(prepared: shot(1)), PendingPhoto(prepared: shot(2))]
        XCTAssertTrue(first.saveDraft())
        XCTAssertEqual(imageFiles().count, 2)
        // 1枚にして保存し直す → 前の2枚は消え、新しい1枚だけ
        first.items = [PendingPhoto(prepared: shot(3))]
        XCTAssertTrue(first.saveDraft())
        XCTAssertEqual(imageFiles().count, 1, "保存し直した前の画像が残っている")

        let next = model(owner: "a")
        next.discardDraft()
        XCTAssertNil(next.storedDraft)
        XCTAssertTrue(imageFiles().isEmpty, "画像のファイルが端末に残った")
    }

    /// 画像が消えていたら（端末の掃除）下書きは無いものとして片づける（欠けたまま戻さない）
    func testMissingImageDropsTheDraft() async throws {
        let first = model(owner: "a")
        first.items = [PendingPhoto(prepared: shot(1)), PendingPhoto(prepared: shot(2))]
        XCTAssertTrue(first.saveDraft())
        let one = try XCTUnwrap(imageFiles().first)
        try FileManager.default.removeItem(at: directory.appendingPathComponent(one))
        XCTAssertNil(store().draft(for: "a"), "欠けた下書きを出した（題が別の写真に付く）")
        XCTAssertTrue(imageFiles().isEmpty, "残りの画像が片づいていない")
    }

    /// 書けなかった（容量不足など）ときは前の下書きに触らない
    func testFailedSaveKeepsThePreviousDraft() async throws {
        let first = model(owner: "a")
        first.items = [PendingPhoto(prepared: shot(1))]
        XCTAssertTrue(first.saveDraft())
        // 置き場をファイルで塞いで、書けない形にする
        let blocked = UploadDraftStore(defaults: defaults, directory: directory.appendingPathComponent("blocked"))
        try Data().write(to: directory.appendingPathComponent("blocked"))
        XCTAssertFalse(blocked.save([.init(imageData: Data([1]), item: store().draft(for: "a")!.items[0])],
                                    fields: store().draft(for: "a")!, for: "a"))
        XCTAssertEqual(store().draft(for: "a")?.items.count, 1, "書けなかったのに前の下書きが消えた")
    }

    /// 🔴 **開き直した下書きは、投稿が上がったら消える**（残すと、開き直して同じ写真を二重に上げる）
    func testRestoredDraftIsClearedAfterASuccessfulPost() async {
        let first = model(owner: "a")
        first.items = [PendingPhoto(prepared: shot(1))]
        XCTAssertTrue(first.saveDraft())

        scriptOneSuccessfulUpload()
        let next = model(owner: "a")
        let restored6 = await next.restoreDraft()
        XCTAssertTrue(restored6)
        await next.submit()
        XCTAssertTrue(next.didPostAll, "前提: 上がった")
        XCTAssertNil(store().draft(for: "a"), "投稿したのに下書きが残った")
        XCTAssertTrue(imageFiles().isEmpty)
    }

    /// 開き直していない下書き（旅の写真から来た回など・尋ねていない）は、別の投稿が上がっても消さない
    func testUnrelatedDraftSurvivesAnotherPost() async {
        let first = model(owner: "a")
        first.items = [PendingPhoto(prepared: shot(1))]
        XCTAssertTrue(first.saveDraft())

        scriptOneSuccessfulUpload()
        let other = model(owner: "a")
        other.items = [PendingPhoto(prepared: shot(5))]
        await other.submit()
        XCTAssertTrue(other.didPostAll, "前提: 上がった")
        XCTAssertNotNil(store().draft(for: "a"), "尋ねてもいない下書きを、別の投稿で消した")
    }

    /// 🔴 **上がった写真は1枚ずつすぐ下書きから外れ、送っている最中の写真には「送り始めた」印が立つ**
    /// ——束の終わりまで待つと、途中でアプリが落ちたときに上がった写真が下書きに残り、開き直して
    /// 二重に投稿した。届いていないと分かった写真は印を下ろして残す（開き直せる）
    func testPostedPhotoLeavesTheDraftRightAwayAndUndeliveredStays() async {
        let first = model(owner: "a")
        var one = PendingPhoto(prepared: shot(1))
        one.title = "上がる"
        var two = PendingPhoto(prepared: shot(2))
        two.title = "届かない"
        first.items = [one, two]
        XCTAssertTrue(first.saveDraft())

        // 1枚目は上がる。2枚目は鍵を取れずに落ちる（本体を置いていない＝届いていないと分かる）
        ScriptedProtocol.script = [
            .init(match: "/upload/presigned-url", status: 200, body: """
            {"presignedUrl":"https://s3.example.test/put?sig=1","key":"uploads/u1/abc.jpg",
             "publicUrl":"https://cdn.example.test/uploads/u1/abc.jpg","photoId":"p1","contentType":"image/jpeg"}
            """, once: true),
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: #"{"success":true,"photo":{"id":"p1","src":"https://x/p1.jpg"}}"#),
        ]
        let next = model(owner: "a")
        let restored7 = await next.restoreDraft()
        XCTAssertTrue(restored7)
        var inFlightWhileSaving: Bool?
        let peek = store()
        next.onSaved = { _ in
            // 保存が通った瞬間（ここで落ちても）、下書きの1枚目には「送り始めた」印が立っている
            inFlightWhileSaving = peek.draft(for: "a")?.items.first?.inFlight
        }
        await next.submit()
        XCTAssertEqual(inFlightWhileSaving, true, "送っている写真に印が無い（落ちたら開き直して二重に上げる）")
        let left = store().draft(for: "a")
        XCTAssertEqual(left?.items.map(\.title), ["届かない"], "上がった写真が下書きに残った・届かない写真まで消えた")
        XCTAssertNil(left?.items.first?.inFlight, "届いていないと分かった写真の印が下りていない")
        XCTAssertEqual(imageFiles().count, 1, "外した写真の画像が残った")

        let again = model(owner: "a")
        let restored8 = await again.restoreDraft()
        XCTAssertTrue(restored8)
        XCTAssertEqual(again.items.map(\.title), ["届かない"])
    }

    /// 🔴 **届いたか分からない写真**（本体は置けたが保存の答えが来ない）は、閉じたあと開き直しても戻さない
    func testUnsurePhotoIsNotRestored() async {
        let first = model(owner: "a")
        var one = PendingPhoto(prepared: shot(1))
        one.title = "上がる"
        var two = PendingPhoto(prepared: shot(2))
        two.title = "分からない"
        first.items = [one, two]
        XCTAssertTrue(first.saveDraft())

        // 1枚目の保存は通る。2枚目は本体を置いたあと保存が 500（届いたか分からない）
        ScriptedProtocol.script = [
            .init(match: "/upload/presigned-url", status: 200, body: """
            {"presignedUrl":"https://s3.example.test/put?sig=1","key":"uploads/u1/abc.jpg",
             "publicUrl":"https://cdn.example.test/uploads/u1/abc.jpg","photoId":"p1","contentType":"image/jpeg"}
            """),
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: #"{"success":true,"photo":{"id":"p1","src":"https://x/p1.jpg"}}"#,
                  once: true),
            .init(match: "/upload/save", status: 500, body: #"{"error":"だめでした"}"#),
        ]
        let next = model(owner: "a")
        let restored9 = await next.restoreDraft()
        XCTAssertTrue(restored9)
        await next.submit()
        XCTAssertTrue(next.hasUnsureDraftPhotos, "前提: 2枚目は届いたか分からない")
        XCTAssertTrue(UploadDraftRules.closeDialog(block: next.draftSaveBlock, replacesOther: false, restored: true,
                                                   unsure: next.hasUnsureDraftPhotos)
                        .message.contains(L("二重に投稿しない", "posted twice")), "閉じる確認で言っていない")
        XCTAssertEqual(store().draft(for: "a")?.items.map(\.title), ["分からない"])
        XCTAssertEqual(store().draft(for: "a")?.items.first?.inFlight, true)

        // 「投稿をやめる」で閉じる（閉じた時点で外す・閉じる確認の文言どおり）
        next.dropUnsureDraftPhotos()
        XCTAssertNil(store().draft(for: "a"), "閉じても届いたか分からない写真が下書きに残った")
        XCTAssertTrue(imageFiles().isEmpty)

        let later = model(owner: "a")
        let restored10 = await later.restoreDraft()
        XCTAssertFalse(restored10, "届いたか分からない写真を戻した（二重に投稿される）")
        XCTAssertTrue(later.items.isEmpty)
    }

    /// 🔴 **帯の × で外した下書きの写真は端末からも消える**（残すと次に蘇る）
    func testRemovedRestoredPhotoLeavesTheDraftOnDisk() async {
        let first = model(owner: "a")
        var keep = PendingPhoto(prepared: shot(1))
        keep.title = "残す"
        var drop = PendingPhoto(prepared: shot(2))
        drop.title = "外す"
        first.items = [keep, drop]
        XCTAssertTrue(first.saveDraft())

        let next = model(owner: "a")
        let restoredDrop = await next.restoreDraft()
        XCTAssertTrue(restoredDrop)
        let dropId = next.items.first { $0.title == "外す" }!.id
        next.remove(dropId)
        XCTAssertEqual(next.items.map(\.title), ["残す"])
        XCTAssertEqual(store().draft(for: "a")?.items.map(\.title), ["残す"],
                       "帯で外した写真が端末の下書きに残った")
        XCTAssertEqual(imageFiles().count, 1)

        let again = model(owner: "a")
        let restoredAgain = await again.restoreDraft()
        XCTAssertTrue(restoredAgain)
        XCTAssertEqual(again.items.map(\.title), ["残す"], "外した写真が蘇った")
    }

    /// 2026-12-16（頁28 案2）: 帯の × は**戻せる形で外す**。戻せる間は端末の下書きに残し、
    /// 「取り消す」で同じ所へ戻る。戻した写真は題も下書きの印もそのまま
    func testUndoableRemovalComesBackInPlace() async {
        let first = model(owner: "a")
        var a = PendingPhoto(prepared: shot(1))
        a.title = "一"
        var b = PendingPhoto(prepared: shot(2))
        b.title = "二"
        var c = PendingPhoto(prepared: shot(3))
        c.title = "三"
        first.items = [a, b, c]
        XCTAssertTrue(first.saveDraft())

        let next = model(owner: "a")
        let restored = await next.restoreDraft()
        XCTAssertTrue(restored)
        let middle = next.items[1].id
        XCTAssertTrue(next.removeUndoably(middle))
        XCTAssertEqual(next.items.map(\.title), ["一", "三"])
        XCTAssertEqual(store().draft(for: "a")?.items.map(\.title), ["一", "二", "三"],
                       "戻せる間に端末の下書きから消した")
        XCTAssertTrue(next.undoRemoval())
        XCTAssertEqual(next.items.map(\.title), ["一", "二", "三"], "同じ所へ戻らない")
        XCTAssertEqual(next.items[1].id, middle)
        XCTAssertFalse(next.undoRemoval(), "二度戻した")

        // 戻せる時間が過ぎた（ここでは片付けを直に呼ぶ）後は、今までどおり端末からも外れる
        XCTAssertTrue(next.removeUndoably(middle))
        next.commitPendingRemoval()
        XCTAssertFalse(next.undoRemoval(), "片付けた後に戻した")
        XCTAssertEqual(store().draft(for: "a")?.items.map(\.title), ["一", "三"],
                       "片付けた後も外した写真が端末の下書きに残った")
    }

    /// 戻せる間に別の写真を外したら、前の1枚は片付ける（戻せるのは最後に外した1枚だけ）。
    /// 下書きに残す・投稿するときも、先に片付ける
    func testUndoableRemovalIsCommittedByTheNextStep() async {
        let first = model(owner: "a")
        var a = PendingPhoto(prepared: shot(1))
        a.title = "一"
        var b = PendingPhoto(prepared: shot(2))
        b.title = "二"
        var c = PendingPhoto(prepared: shot(3))
        c.title = "三"
        first.items = [a, b, c]
        XCTAssertTrue(first.saveDraft())

        let next = model(owner: "a")
        _ = await next.restoreDraft()
        XCTAssertTrue(next.removeUndoably(next.items[0].id))
        XCTAssertTrue(next.removeUndoably(next.items[0].id))
        XCTAssertEqual(next.items.map(\.title), ["三"])
        XCTAssertTrue(next.undoRemoval())
        XCTAssertEqual(next.items.map(\.title), ["二", "三"], "最後に外した1枚だけ戻る")
        XCTAssertEqual(store().draft(for: "a")?.items.map(\.title), ["二", "三"], "前の1枚を片付けていない")

        XCTAssertTrue(next.removeUndoably(next.items[0].id))
        XCTAssertTrue(next.saveDraft())
        XCTAssertFalse(next.undoRemoval(), "下書きに残した後に戻した")
        XCTAssertEqual(store().draft(for: "a")?.items.map(\.title), ["三"])
    }

    /// 最後の1枚を外して戻したら、開き直した印も戻る（閉じる確認の言い方が変わらない）
    func testUndoingTheLastPhotoKeepsTheRestoredMark() async {
        let first = model(owner: "a")
        var only = PendingPhoto(prepared: shot(1))
        only.title = "一"
        first.items = [only]
        XCTAssertTrue(first.saveDraft())
        let next = model(owner: "a")
        _ = await next.restoreDraft()
        XCTAssertTrue(next.restoredDraft)
        XCTAssertTrue(next.removeUndoably(next.items[0].id))
        XCTAssertTrue(next.items.isEmpty)
        XCTAssertTrue(next.undoRemoval())
        XCTAssertTrue(next.restoredDraft)
        XCTAssertEqual(next.items.map(\.title), ["一"])
    }

    /// 戻した写真には一覧用の縮小画像（512px）を作り直して付ける（無いと一覧がサムネ無しになる）
    func testRestoredPhotosGetThumbnailsAgain() async {
        let first = model(owner: "a")
        first.items = [PendingPhoto(prepared: shot(1)), PendingPhoto(prepared: shot(2))]
        XCTAssertTrue(first.saveDraft())
        let next = model(owner: "a")
        next.makeDraftThumbnail = { data in Data([0x7E]) + data.prefix(1) }
        let restored11 = await next.restoreDraft()
        XCTAssertTrue(restored11)
        XCTAssertEqual(next.items.map(\.prepared.thumbnail), [Data([0x7E, 1]), Data([0x7E, 2])])
    }

    /// スポットの紐付けも戻る
    func testRestoredDraftKeepsTheSpot() async {
        let first = model(owner: "a")
        first.spot = UploadSpotTarget(spotId: "s1", name: "高屋神社", coords: Photo.Coords(lat: 34.1, lng: 133.6))
        first.items = [PendingPhoto(prepared: shot(1))]
        XCTAssertTrue(first.saveDraft())
        let next = model(owner: "a")
        let restored12 = await next.restoreDraft()
        XCTAssertTrue(restored12)
        XCTAssertEqual(next.spot, UploadSpotTarget(spotId: "s1", name: "高屋神社",
                                                   coords: Photo.Coords(lat: 34.1, lng: 133.6)))
    }

    /// 起動のときの掃除: どの下書きからも指されない画像だけ消す（下書きの画像は残す）
    func testSweepRemovesOnlyOrphans() async throws {
        let a = model(owner: "a")
        a.items = [PendingPhoto(prepared: shot(1))]
        XCTAssertTrue(a.saveDraft())
        let orphan = UploadDraftStore.imageFileName(forKey: UploadDraftStore.key(for: "b")!, token: "dead", index: 0)
        try Data([1]).write(to: directory.appendingPathComponent(orphan))
        XCTAssertEqual(imageFiles().count, 2)
        store().sweepOrphans()
        XCTAssertEqual(imageFiles().count, 1, "持ち主のいない画像が残った")
        XCTAssertNotNil(store().draft(for: "a"), "下書きの画像まで消した")
    }

    /// 退会: 記録から外れて残った画像も、その人の前置きで消す（"a" と "ab" を取り違えない）
    func testAccountRemovalSweepsThatPersonsStrayImages() async throws {
        let ab = model(owner: "ab")
        ab.items = [PendingPhoto(prepared: shot(3))]
        XCTAssertTrue(ab.saveDraft())
        let stray = UploadDraftStore.imageFileName(forKey: UploadDraftStore.key(for: "a")!, token: "dead", index: 0)
        try Data([1]).write(to: directory.appendingPathComponent(stray))
        store().removeData(for: "a")
        XCTAssertFalse(imageFiles().contains(stray), "退会した人の取りこぼしの画像が残った")
        XCTAssertNotNil(store().draft(for: "ab"), "前置きが似た別の人の下書きを消した")
    }

    private func scriptOneSuccessfulUpload() {
        ScriptedProtocol.script = [
            .init(match: "/upload/presigned-url", status: 200, body: """
            {"presignedUrl":"https://s3.example.test/put?sig=1","key":"uploads/u1/abc.jpg",
             "publicUrl":"https://cdn.example.test/uploads/u1/abc.jpg","photoId":"p1","contentType":"image/jpeg"}
            """),
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: #"{"success":true,"photo":{"id":"p1","src":"https://x/p1.jpg"}}"#),
        ]
    }

    /// 退会したら、写真の投稿の下書きも端末から消える（別の人の分は残る）
    func testAccountRemovalDeletesUploadDraft() async {
        let a = model(owner: "a")
        a.items = [PendingPhoto(prepared: shot(1))]
        XCTAssertTrue(a.saveDraft())
        let b = model(owner: "b")
        b.items = [PendingPhoto(prepared: shot(2))]
        XCTAssertTrue(b.saveDraft())

        AccountLocalData.remove(userId: "a", username: nil, defaults: defaults, draftDirectory: directory,
                                offlineTripsRoot: directory.appendingPathComponent("offline"))
        XCTAssertNil(store().draft(for: "a"), "退会した人の下書きが残った")
        XCTAssertNotNil(store().draft(for: "b"), "別の人の下書きまで消した")
        XCTAssertEqual(imageFiles().count, 1)
    }

    // MARK: - 決まり（`UploadDraftRules`）

    /// 閉じる確認: 保存できるときだけ「下書きに保存」を出す。読み込み中・送りかけは理由を言う
    func testCloseDialogOffersSaveOnlyWhenPossible() async {
        XCTAssertTrue(UploadDraftRules.closeDialog(block: nil, replacesOther: false, restored: false).canSave)
        for block: UploadDraftRules.SaveBlock in [.noPhotos, .loading, .sending, .signedOut] {
            XCTAssertFalse(UploadDraftRules.closeDialog(block: block, replacesOther: false, restored: false).canSave,
                           "\(block) なのに保存を出した")
        }
        XCTAssertEqual(UploadDraftRules.saveBlock(hasPhotos: true, loading: false, sending: false, signedIn: true), nil)
        XCTAssertEqual(UploadDraftRules.saveBlock(hasPhotos: false, loading: false, sending: false, signedIn: true), .noPhotos)
        XCTAssertEqual(UploadDraftRules.saveBlock(hasPhotos: true, loading: true, sending: false, signedIn: true), .loading)
        XCTAssertEqual(UploadDraftRules.saveBlock(hasPhotos: true, loading: false, sending: true, signedIn: true), .sending)
        XCTAssertEqual(UploadDraftRules.saveBlock(hasPhotos: true, loading: false, sending: false, signedIn: false), .signedOut)
    }

    /// 写真の無い画面からは保存しない（モデルも止める・ボタンの `.disabled` だけに頼らない）
    func testModelBlocksSavingWithoutPhotos() async {
        let model = model(owner: "a")
        XCTAssertEqual(model.draftSaveBlock, .noPhotos)
        XCTAssertFalse(model.saveDraft())
        XCTAssertTrue(imageFiles().isEmpty)
    }

    /// 開いたときの問い: 写真を持って開いた回・もう尋ねた回は出さない
    func testAsksRestoreOnlyOnPlainOpen() async {
        XCTAssertTrue(UploadDraftRules.asksRestore(hasStoredDraft: true, opensWithContent: false, alreadyAsked: false))
        XCTAssertFalse(UploadDraftRules.asksRestore(hasStoredDraft: false, opensWithContent: false, alreadyAsked: false))
        XCTAssertFalse(UploadDraftRules.asksRestore(hasStoredDraft: true, opensWithContent: true, alreadyAsked: false),
                       "旅の写真・テーマ・スポットから来た人に前の下書きを尋ねた")
        XCTAssertFalse(UploadDraftRules.asksRestore(hasStoredDraft: true, opensWithContent: false, alreadyAsked: true),
                       "選ぶ画面から戻るたびに尋ねる")
    }

}

/// お知らせの一覧の上の「通知をオンにする」（`ActivityPushBanner`・2026-10-11）
final class ActivityPushBannerTests: XCTestCase {

    /// まだ聞いていない → 許可を求める。断られた → 設定アプリ。許可済み・読めていない → 出さない
    func testBannerFollowsSystemPermission() {
        XCTAssertEqual(ActivityPushBanner.state(permission: .notDetermined), .turnOn)
        XCTAssertEqual(ActivityPushBanner.state(permission: .denied), .openSettings)
        XCTAssertNil(ActivityPushBanner.state(permission: .allowed), "許可済みの人に帯を出した")
        XCTAssertNil(ActivityPushBanner.state(permission: .unknown), "読めていないうちに出す（ちらつく）")
        XCTAssertEqual(ActivityPushBanner.openSettings.action, L("設定を開く", "Open Settings"))
        XCTAssertEqual(ActivityPushBanner.turnOn.action, L("オンにする", "Turn on"))
    }
}
