import XCTest
@testable import JourneyPhoto
// `PhotosPickerItem` は PhotosUI と SwiftUI の重なりにある。**両方要る**（`Tools/check-cross-imports.py`）
import SwiftUI
import PhotosUI
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 投稿画面と写真の編集（Phase 2・2026-10-02）: 写真ごとのレシピ・送るときの書き出し・
/// 再試行の鍵（staged）の扱い・編集の元の一時ファイルの片付け。
///
/// 書き出しそのもの（Core Image）は模型では描けないので差し替え口（`exportEdited`）で見る。
/// 本物の書き出しは `PhotoRendererExportTests`（Mac）
final class UploadPhotoEditTests: XCTestCase {

    private var session: URLSession!

    override func setUp() async throws {
        try await super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedProtocol.self]
        session = URLSession(configuration: config)
        ScriptedProtocol.reset()
    }

    override func tearDown() async throws {
        ScriptedProtocol.reset()
        try await super.tearDown()
    }

    private func api() -> APIClient {
        APIClient(baseURL: URL(string: "https://api.example.test")!,
                  tokenProvider: StubTokenProvider(token: "t"), session: session)
    }

    @MainActor
    private func model() -> UploadViewModel {
        let model = UploadViewModel(uploads: UploadService(api: api(), session: session), albums: AlbumService(api: api()),
                                    photos: PhotoService(api: api()), discovery: DiscoveryService(api: api()))
        model.renderStripPreview = { _, _ in nil }
        // 端末に覚えた「カードを閉じるだけが続いた」に左右されない（`PostedCardHabit`）
        model.showsCardSheet = { true }
        return model
    }

    private let presignBody = """
    {"presignedUrl":"https://s3.example.test/put?sig=1",
     "key":"uploads/u1/abc.jpg",
     "publicUrl":"https://cdn.example.test/uploads/u1/abc.jpg",
     "photoId":"p1","contentType":"image/jpeg"}
    """
    private let thumbPresignBody = """
    {"presignedUrl":"https://s3.example.test/put?sig=2",
     "key":"uploads/u1/thumb.jpg",
     "publicUrl":"https://cdn.example.test/uploads/u1/thumb.jpg",
     "photoId":"p2","contentType":"image/jpeg"}
    """
    private let saved = #"{"success":true,"photo":{"id":"p1","src":"https://x/p1.jpg"}}"#

    /// 原本から整えた1枚（撮影情報・座標・撮影日・代表色・サムネを持つ）
    private func original(bytes: Int = 16) -> ImagePreparer.Prepared {
        var exif = ExifFields()
        exif.camera = "Apple iPhone 15 Pro"
        exif.iso = 100
        exif.dateTimeOriginal = "2026-09-13T08:21:05"
        return ImagePreparer.Prepared(data: Data(repeating: 0x11, count: bytes), fileName: "photo.jpg",
                                      contentType: "image/jpeg", exif: exif,
                                      coords: Photo.Coords(lat: 35.68, lng: 139.77), takenOn: "2026-09-13",
                                      dominantColor: "#112233", thumbnail: Data(repeating: 0x22, count: 3))
    }

    private func json(_ data: Data?) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(data)) as? [String: Any])
    }

    /// 呼ばれた回数と受け取った値（書き出しの差し替え口から）
    private final class ExportLog: @unchecked Sendable {
        var calls: [(source: Data, recipe: PhotoRecipe, base: ImagePreparer.Prepared)] = []
    }

    /// 書き出しの差し替え: 本体 33 バイト・サムネ 5 バイト・代表色 #abcdef（画素だけ差し替え）
    private func fakeExport(_ log: ExportLog) -> @Sendable (Data, PhotoRecipe, ImagePreparer.Prepared) throws -> ImagePreparer.Prepared {
        { source, recipe, base in
            log.calls.append((source, recipe, base))
            return base.replacingPixels(data: Data(repeating: 0xEE, count: 33),
                                        thumbnail: Data(repeating: 0xDD, count: 5), dominantColor: "#abcdef")
        }
    }

    // MARK: - 写真ごと

    @MainActor
    func testEditStaysWithItsPhoto() async {
        let model = model()
        model.items = [PendingPhoto(prepared: original()), PendingPhoto(prepared: original())]
        let first = model.items[0].id
        XCTAssertTrue(model.applyEdit(first, recipe: PhotoRecipe(preset: .init(id: "dusk", strength: 0.8))))
        XCTAssertEqual(model.items[0].recipe.preset?.id, "dusk")
        XCTAssertEqual(model.items[1].recipe, .identity, "別の写真に反映されない")
        XCTAssertEqual(model.items[0].editBadge, "夕凪")
        XCTAssertNil(model.items[1].editBadge)

        model.applyEdit(model.items[1].id, recipe: PhotoRecipe(exposure: 0.4))
        XCTAssertEqual(model.items[0].recipe.preset?.id, "dusk", "あとの写真の編集で前の写真が変わらない")
        XCTAssertEqual(model.items[1].editBadge, "調整")

        // なしに戻せば札も消える（送るのは元の prepared のまま）
        model.applyEdit(first, recipe: .identity)
        XCTAssertNil(model.items[0].editBadge)
        XCTAssertFalse(UploadEditRules.needsExport(model.items[0].recipe))
    }

    // MARK: - 1枚の色を、ほかの写真にも（`LookSpread`・2026-12-22）

    private let dusk = PhotoRecipe(preset: .init(id: "dusk", strength: 0.8))

    /// 色だけを写す。切り抜きは写す先のもの、自分で直した写真は変えない。「元に戻す」で全部戻る
    @MainActor
    func testLookSpreadsToTheOthersAndComesBack() {
        let model = model()
        model.items = (0..<4).map { _ in PendingPhoto(prepared: original()) }
        let ids = model.items.map(\.id)
        var turned = PhotoRecipe()
        turned.geometry.quarterTurns = 1
        model.items[1].recipe = turned
        model.items[2].recipe = PhotoRecipe(exposure: 0.4)

        var edited = dusk
        edited.geometry.quarterTurns = 2
        model.finishEdit(ids[0], recipe: edited)
        XCTAssertEqual(model.lookBar, .offer(count: 2), "自分で直した写真まで数えている")

        model.spreadLook()
        XCTAssertEqual(model.items[1].recipe.preset?.id, "dusk")
        XCTAssertEqual(model.items[1].recipe.geometry, turned.geometry, "切り抜きや回転まで写している")
        XCTAssertEqual(model.items[2].recipe, PhotoRecipe(exposure: 0.4))
        XCTAssertEqual(model.items[3].recipe.geometry, .identity)
        XCTAssertEqual(model.items[3].recipe.preset?.id, "dusk")
        XCTAssertEqual(model.lookBar, .done(count: 2))

        // 色を変えずに「完了」を押しても、「元に戻す」は残る
        model.finishEdit(ids[2], recipe: PhotoRecipe(exposure: 0.4))
        XCTAssertEqual(model.lookBar, .done(count: 2))
        // 写したあとに自分で直した写真は、戻さない
        model.applyEdit(ids[3], recipe: PhotoRecipe(contrast: 0.2))
        XCTAssertEqual(model.lookBar, .done(count: 1))
        model.undoLookSpread()
        XCTAssertEqual(model.items[1].recipe, turned)
        XCTAssertEqual(model.items[3].recipe, PhotoRecipe(contrast: 0.2))
        XCTAssertEqual(model.items[0].recipe.preset?.id, "dusk", "元の1枚まで戻している")
        XCTAssertNil(model.lookBar)
    }

    /// 同じ1枚をもう一度直したら、前に写した写真にも新しい色を写せる
    @MainActor
    func testLookCanBeReplacedAfterSpreading() {
        let model = model()
        model.items = (0..<3).map { _ in PendingPhoto(prepared: original()) }
        let first = model.items[0].id
        model.finishEdit(first, recipe: dusk)
        model.spreadLook()
        model.finishEdit(first, recipe: PhotoRecipe(preset: .init(id: "sumi", strength: 1)))
        XCTAssertEqual(model.lookBar, .offer(count: 2))
        model.spreadLook()
        XCTAssertEqual(model.items.map { $0.recipe.preset?.id }, ["sumi", "sumi", "sumi"])
    }

    /// 「おまかせ」と「自分のフィルム」も、色ごとほかの写真へ写り、元に戻せる
    @MainActor
    func testFilmsWithTheirOwnLookSpread() {
        let model = model()
        model.items = (0..<2).map { _ in PendingPhoto(prepared: original()) }
        let auto = PhotoRecipe(preset: .init(id: "auto", look: PhotoLook(exposure: 0.3, tint: 0.1)))
        model.finishEdit(model.items[0].id, recipe: auto)
        XCTAssertEqual(model.lookBar, .offer(count: 1))
        model.spreadLook()
        XCTAssertEqual(model.items[1].recipe, auto)
        XCTAssertEqual(model.lookBar, .done(count: 1))
        model.undoLookSpread()
        XCTAssertTrue(model.items[1].recipe.isIdentity)
    }

    /// 今の色をフィルムに残しただけでは、「ほかの写真も」を出さず、帯の絵も描き直さない。控えは写真に入る。
    /// 写したあとに残しただけの写真も「元に戻す」で戻る
    @MainActor
    func testSavingAFilmDoesNotCountAsAColorChange() {
        let model = model()
        model.items = (0..<2).map { _ in PendingPhoto(prepared: original()) }
        let (first, second) = (model.items[0].id, model.items[1].id)
        let bright = PhotoRecipe(exposure: 0.4)
        var noted = bright
        noted.savedDials = ["own-a": bright]
        model.finishEdit(first, recipe: bright)
        model.items[0].editedRatio = 1.5
        model.finishEdit(first, recipe: noted)
        XCTAssertEqual(model.items[0].recipe, noted)
        XCTAssertEqual(model.items[0].editedRatio, 1.5, "描き直した")
        XCTAssertNil(model.lookBar)

        model.finishEdit(first, recipe: dusk)
        model.spreadLook()
        var copied = model.items[1].recipe
        copied.savedDials = ["own-b": bright]
        model.applyEdit(second, recipe: copied)
        model.undoLookSpread()
        XCTAssertTrue(model.items[1].recipe.isIdentity)
    }

    /// 編集画面から貼る（くわしくの「…」・2026-12-29）: 選んだ部分だけを、色を直してある写真にも。閉じた後も「元に戻す」が残る
    @MainActor
    func testPastingFromTheEditor() {
        let model = model()
        model.items = (0..<3).map { _ in PendingPhoto(prepared: original()) }
        let ids = model.items.map(\.id)
        let theirs = PhotoRecipe(exposure: 0.4, saturation: 0.3, geometry: PhotoGeometry(quarterTurns: 1))
        model.items[1].recipe = theirs
        let look = PhotoRecipe(exposure: 1, contrast: 0.1, temperature: 0.2)
        XCTAssertEqual(model.pasteTargetCount(from: ids[0]), 2)
        XCTAssertEqual(model.pasteLook(from: ids[0], look: look, parts: []), 0)
        XCTAssertNil(model.lookBar)
        XCTAssertEqual(model.pasteLook(from: ids[0], look: look, parts: [.light]), 2)
        XCTAssertEqual(model.items[1].recipe, PhotoRecipe(exposure: 1, contrast: 0.1, saturation: 0.3, geometry: theirs.geometry))
        XCTAssertEqual(model.items[2].recipe, PhotoRecipe(exposure: 1, contrast: 0.1))
        XCTAssertTrue(model.items[0].recipe.isIdentity, "編集中の1枚は「完了」で入れる")
        // 貼った色のまま「完了」: もう一度は勧めず、「元に戻す」を出す
        model.finishEdit(ids[0], recipe: look)
        XCTAssertEqual(model.lookBar, .pasted(count: 2))
        // もう一度貼っても、戻るのは最初に貼る前
        XCTAssertEqual(model.pasteLook(from: ids[0], look: look, parts: [.color]), 2)
        model.undoLookSpread()
        XCTAssertEqual(model.items[1].recipe, theirs)
        XCTAssertTrue(model.items[2].recipe.isIdentity)
        XCTAssertEqual(model.items[0].recipe, look)
        XCTAssertNil(model.lookBar)
        XCTAssertEqual(LookSpread.pastedTitle(2), "2枚に貼りました")
    }

    /// 貼った後に色を変えて「完了」したら、貼った写真にまとめて新しい色を勧める。写せる写真が無ければ「元に戻す」を残す
    @MainActor
    func testChangingTheLookAfterPasting() {
        for (parts, bar) in [(Set(LookSpread.Part.allCases), LookSpread.Bar.offer(count: 2)), ([.light], .pasted(count: 2))] {
            let model = model()
            model.items = (0..<3).map { _ in PendingPhoto(prepared: original()) }
            let first = model.items[0].id
            _ = model.pasteLook(from: first, look: PhotoRecipe(exposure: 1, temperature: 0.2), parts: parts)
            model.finishEdit(first, recipe: PhotoRecipe(exposure: 0.8, temperature: 0.2))
            XCTAssertEqual(model.lookBar, bar)
        }
    }

    /// 切り抜いただけ、色を元に戻した、1枚だけの投稿では出さない
    @MainActor
    func testLookIsNotOfferedWithoutAColorChange() {
        let model = model()
        model.items = [PendingPhoto(prepared: original()), PendingPhoto(prepared: original())]
        let first = model.items[0].id
        var turned = PhotoRecipe()
        turned.geometry.quarterTurns = 1
        model.finishEdit(first, recipe: turned)
        XCTAssertNil(model.lookBar)
        model.finishEdit(first, recipe: dusk)
        XCTAssertEqual(model.lookBar, .offer(count: 1))
        model.finishEdit(first, recipe: .identity)
        XCTAssertNil(model.lookBar)
        model.items.removeLast()
        model.finishEdit(first, recipe: dusk)
        XCTAssertNil(model.lookBar)
    }

    // MARK: - 送るとき

    /// 編集した写真は**元から書き出したもの**を置く。サムネも書き出しのもの、代表色は取り直し、
    /// 撮影情報・座標・撮影日は原本のまま
    @MainActor
    func testEditedPhotoSendsTheExportedPicture() async throws {
        ScriptedProtocol.script = [
            .init(match: "/upload/presigned-url", status: 200, body: presignBody, once: true),
            .init(match: "/upload/presigned-url", status: 200, body: thumbPresignBody, once: true),
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: saved),
        ]
        let log = ExportLog()
        let model = model()
        model.exportEdited = fakeExport(log)
        // 編集の元（原本）の一時ファイル
        let source = Data(repeating: 0x77, count: 9)
        let url = try XCTUnwrap(PhotoEditSources.write(source))
        var photo = PendingPhoto(prepared: original())
        photo.editSource = url
        model.items = [photo]
        let recipe = PhotoRecipe(exposure: 0.4, preset: .init(id: "sumi", strength: 0.8))
        model.applyEdit(model.items[0].id, recipe: recipe)

        await model.submit()

        XCTAssertEqual(log.calls.count, 1)
        XCTAssertEqual(log.calls.first?.source, source, "元は一時ファイルの原本（整えた本体ではない）")
        XCTAssertEqual(log.calls.first?.recipe, recipe)
        let presigns = ScriptedProtocol.calls.filter { $0.path == "/upload/presigned-url" }
        XCTAssertEqual(presigns.count, 2)
        XCTAssertEqual(try json(presigns[0].body)["fileSize"] as? Int, 33, "本体は書き出したもの")
        XCTAssertEqual(try json(presigns[1].body)["fileSize"] as? Int, 5, "一覧用のサムネも書き出しから")
        let save = try json(ScriptedProtocol.calls.last?.body)
        XCTAssertEqual(save["dominantColor"] as? String, "#abcdef", "代表色は書き出した絵から")
        XCTAssertEqual(save["date"] as? String, "2026-09-13", "撮影日は原本から")
        let exif = try XCTUnwrap(save["exif"] as? [String: Any])
        XCTAssertEqual(exif["camera"] as? String, "Apple iPhone 15 Pro", "撮影情報は原本から")
        let coords = try XCTUnwrap(save["coords"] as? [String: Any])
        XCTAssertEqual(coords["lat"] as? Double, 35.68)
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "投稿したら編集の元を片付ける")
    }

    /// 無編集なら書き出さない（整えた `prepared` をそのまま）
    @MainActor
    func testUneditedPhotoIsSentAsPrepared() async throws {
        ScriptedProtocol.script = [
            .init(match: "/upload/presigned-url", status: 200, body: presignBody, once: true),
            .init(match: "/upload/presigned-url", status: 200, body: thumbPresignBody, once: true),
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: saved),
        ]
        let log = ExportLog()
        let model = model()
        model.exportEdited = fakeExport(log)
        model.items = [PendingPhoto(prepared: original(bytes: 16))]
        await model.submit()
        XCTAssertTrue(log.calls.isEmpty, "無編集で書き出した")
        let presigns = ScriptedProtocol.calls.filter { $0.path == "/upload/presigned-url" }
        XCTAssertEqual(try json(presigns[0].body)["fileSize"] as? Int, 16)
        XCTAssertEqual(try json(ScriptedProtocol.calls.last?.body)["dominantColor"] as? String, "#112233")
    }

    /// 書き出せなかったら、その写真は送らずに残す（元の絵で黙って送らない）
    @MainActor
    func testExportFailureKeepsThePhoto() async throws {
        ScriptedProtocol.script = []
        let model = model()
        model.exportEdited = { _, _, _ in throw ImagePreparer.PrepareError.encodeFailed }
        model.items = [PendingPhoto(prepared: original())]
        model.applyEdit(model.items[0].id, recipe: PhotoRecipe(contrast: 0.3))
        await model.submit()
        XCTAssertEqual(model.items.count, 1)
        XCTAssertNotNil(model.errorMessage)
        XCTAssertTrue(ScriptedProtocol.calls.isEmpty, "書き出せないまま何かを送った")
    }

    // MARK: - 再試行の鍵（#136 の二重投稿の守り）

    /// 保存が落ちて鍵を控えている写真は**編集させない**。やり直しは同じ鍵・書き出し直さない
    @MainActor
    func testStagedPhotoCannotBeEditedAndRetryReusesTheKey() async throws {
        ScriptedProtocol.script = [
            .init(match: "/upload/presigned-url", status: 200, body: presignBody, once: true),
            .init(match: "/upload/presigned-url", status: 200, body: thumbPresignBody, once: true),
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 500, body: #"{"error":"x"}"#),
        ]
        let log = ExportLog()
        let model = model()
        model.exportEdited = fakeExport(log)
        // 共有に載せる設定だと、共有の絵を作るために書き出す（ここは置く絵の書き出しだけを数える）
        if model.shareToThreads { model.shareToThreads = false }
        model.items = [PendingPhoto(prepared: original())]
        let id = model.items[0].id
        XCTAssertNil(model.editLockReason(for: id))
        model.applyEdit(id, recipe: PhotoRecipe(exposure: 0.4))
        await model.submit()
        XCTAssertEqual(model.items.count, 1, "保存が落ちた写真は残る")

        XCTAssertNotNil(model.editLockReason(for: id), "鍵を控えている間は編集を開かせない")
        XCTAssertFalse(model.applyEdit(id, recipe: PhotoRecipe(exposure: -1)), "画面をすり抜けても入れない")
        XCTAssertEqual(model.items[0].recipe, PhotoRecipe(exposure: 0.4))

        ScriptedProtocol.script = [.init(match: "/upload/save", status: 200, body: saved)]
        await model.submit()
        let paths = ScriptedProtocol.calls.map(\.path)
        XCTAssertEqual(paths.filter { $0 == "/upload/presigned-url" }.count, 2, "やり直しは前の鍵で（置き直さない）")
        XCTAssertEqual(log.calls.count, 1, "やり直しで書き出し直さない")
        XCTAssertEqual(try json(ScriptedProtocol.calls.last?.body)["dominantColor"] as? String, "#abcdef",
                       "やり直しの代表色も置いた絵のもの")
        XCTAssertTrue(model.items.isEmpty)
    }

    // MARK: - 編集の元の一時ファイル

    @MainActor
    func testEditSourcesAreRemovedWithTheirPhotos() async throws {
        let a = try XCTUnwrap(PhotoEditSources.write(Data([1])))
        let b = try XCTUnwrap(PhotoEditSources.write(Data([2])))
        var model: UploadViewModel? = model()
        var first = PendingPhoto(prepared: original())
        first.editSource = a
        var second = PendingPhoto(prepared: original())
        second.editSource = b
        model?.items = [first, second]
        model?.remove(first.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.path), "外した写真の元を消す")
        XCTAssertTrue(FileManager.default.fileExists(atPath: b.path))
        XCTAssertEqual(model?.items.first?.editSourceReader(), Data([2]), "編集の元は一時ファイルから読む")
        weak var gone = model
        model = nil
        XCTAssertNil(gone)
        XCTAssertFalse(FileManager.default.fileExists(atPath: b.path), "画面を閉じたら全部消す")
    }

    /// 一時ファイルが無い（旅の写真から来た・書けなかった）写真は、整えた本体を元にする
    @MainActor
    func testEditSourceFallsBackToPrepared() async {
        let photo = PendingPhoto(prepared: original(bytes: 4))
        XCTAssertEqual(photo.editSourceReader(), Data(repeating: 0x11, count: 4))
        var missing = PendingPhoto(prepared: original(bytes: 4))
        missing.editSource = URL(fileURLWithPath: "/nonexistent/photo-edit-source")
        XCTAssertEqual(missing.editSourceReader(), Data(repeating: 0x11, count: 4))
    }

    /// 選んだ写真を読むとき、**原本**を編集の元として残す（`keepEditSource`。整えた本体ではない）
    @MainActor
    func testLibraryPickKeepsTheOriginalAsEditSource() async throws {
        let model = model()
        let kept = URL(fileURLWithPath: "/tmp/kept-source")
        let received = ExportLog()
        model.loadPickedData = { _ in Data([9, 9, 9]) }
        model.prepareData = { _ in
            ImagePreparer.Prepared(data: Data([1]), fileName: "photo.jpg", contentType: "image/jpeg",
                                   exif: nil, coords: nil, takenOn: nil)
        }
        model.keepEditSource = { data in
            received.calls.append((data, .identity, ImagePreparer.Prepared(data: data, fileName: "", contentType: "",
                                                                           exif: nil, coords: nil, takenOn: nil)))
            return kept
        }
        model.pickerItems = [PhotosPickerItem(itemIdentifier: "a")]
        for _ in 0..<500 where model.items.isEmpty || model.isLoadingPicked {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(model.items.first?.editSource, kept)
        XCTAssertEqual(received.calls.map(\.source), [Data([9, 9, 9])], "残すのは原本")
    }

    // MARK: - レビューの穴（2026-10-02）

    private var twoPresigns: [ScriptedProtocol.Step] {
        [.init(match: "/upload/presigned-url", status: 200, body: presignBody, once: true),
         .init(match: "/upload/presigned-url", status: 200, body: thumbPresignBody, once: true)]
    }

    private var discardedKeys: [String] {
        ScriptedProtocol.calls.filter { $0.path == "/upload/discard" }.compactMap {
            (try? JSONSerialization.jsonObject(with: $0.body ?? Data())) as? [String: Any]
        }.compactMap { $0["key"] as? String }
    }

    /// 錠をすり抜けて（画面を通らずに）レシピが変わったら、控えた鍵は**使わない**:
    /// 書き出し直して置き直し、前の鍵は片付けに回す（`reusesStaged`）
    @MainActor
    func testStagedKeyIsNotReusedForADifferentEdit() async throws {
        ScriptedProtocol.script = twoPresigns + [
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 500, body: #"{"error":"x"}"#),
        ]
        let log = ExportLog()
        let model = model()
        model.exportEdited = fakeExport(log)
        if model.shareToThreads { model.shareToThreads = false }
        model.items = [PendingPhoto(prepared: original())]
        model.applyEdit(model.items[0].id, recipe: PhotoRecipe(exposure: 0.4))
        await model.submit()

        model.items[0].recipe = PhotoRecipe(exposure: -0.4)
        ScriptedProtocol.script = twoPresigns + [
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/discard", status: 200, body: #"{"success":true}"#),
            .init(match: "/upload/save", status: 200, body: saved),
        ]
        await model.submit()
        for _ in 0..<500 where discardedKeys.count < 2 { try await Task.sleep(nanoseconds: 10_000_000) }

        XCTAssertEqual(ScriptedProtocol.calls.filter { $0.path == "/upload/presigned-url" }.count, 4, "置き直した")
        XCTAssertEqual(log.calls.map(\.recipe), [PhotoRecipe(exposure: 0.4), PhotoRecipe(exposure: -0.4)])
        XCTAssertEqual(Set(discardedKeys), ["uploads/u1/abc.jpg", "uploads/u1/thumb.jpg"], "前の鍵を片付ける")
        XCTAssertTrue(model.items.isEmpty)
    }

    /// カメラで撮った1枚も、撮った JPEG を編集の元に残す
    @MainActor
    func testCameraCaptureKeepsItsJPEGAsEditSource() async throws {
        let model = model()
        let kept = URL(fileURLWithPath: "/tmp/kept-camera-source")
        let received = ExportLog()
        model.prepareData = { _ in
            ImagePreparer.Prepared(data: Data([1]), fileName: "photo.jpg", contentType: "image/jpeg",
                                   exif: nil, coords: nil, takenOn: nil)
        }
        model.keepEditSource = { data in
            received.calls.append((data, .identity, ImagePreparer.Prepared(data: data, fileName: "", contentType: "",
                                                                           exif: nil, coords: nil, takenOn: nil)))
            return kept
        }
        model.accept(capture: CameraCapture(metadata: [:], capturedAt: Date(), encode: { Data([5, 5]) }))
        for _ in 0..<500 where model.items.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(model.items.first?.editSource, kept)
        XCTAssertEqual(received.calls.map(\.source), [Data([5, 5])])
    }

    /// 選び直しで捨てた回（整えている間に選択が変わった）の一時ファイルは消す
    @MainActor
    func testDiscardedPickRemovesItsEditSource() async throws {
        let model = model()
        let written = ExportLog()
        model.loadPickedData = { _ in Data([3, 3]) }
        model.prepareData = { _ in
            Thread.sleep(forTimeInterval: 0.3)
            return ImagePreparer.Prepared(data: Data([1]), fileName: "photo.jpg", contentType: "image/jpeg",
                                          exif: nil, coords: nil, takenOn: nil)
        }
        let urls = URLBox()
        model.keepEditSource = { data in
            let url = PhotoEditSources.write(data)
            urls.value = url
            written.calls.append((data, .identity, ImagePreparer.Prepared(data: data, fileName: "", contentType: "",
                                                                          exif: nil, coords: nil, takenOn: nil)))
            return url
        }
        model.pickerItems = [PhotosPickerItem(itemIdentifier: "a")]
        try await Task.sleep(nanoseconds: 100_000_000)
        model.pickerItems = []
        for _ in 0..<500 where urls.value == nil { try await Task.sleep(nanoseconds: 10_000_000) }
        try await Task.sleep(nanoseconds: 100_000_000)
        let url = try XCTUnwrap(urls.value, "整え終わる前に止まった（試験の前提が崩れている）")
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "捨てた回の元が残っている")
    }

    private final class URLBox: @unchecked Sendable { var value: URL? }

    /// 編集しない写真のサムネは元のまま（描き直さない・編集後の絵を出さない）
    @MainActor
    func testUneditedPhotoKeepsItsOriginalThumbnail() async throws {
        let model = model()
        let rendered = ExportLog()
        model.renderStripPreview = { data, recipe in
            rendered.calls.append((data, recipe, ImagePreparer.Prepared(data: data, fileName: "", contentType: "",
                                                                        exif: nil, coords: nil, takenOn: nil)))
            return nil
        }
        model.items = [PendingPhoto(prepared: original()), PendingPhoto(prepared: original())]
        model.applyEdit(model.items[0].id, recipe: PhotoRecipe(exposure: 0.4))
        model.applyEdit(model.items[1].id, recipe: .identity)
        for _ in 0..<200 where rendered.calls.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(rendered.calls.map(\.recipe), [PhotoRecipe(exposure: 0.4)], "編集した1枚だけ描く")

        // 無編集の写真は、編集後の絵が残っていても元の絵を出す
        var photo = PendingPhoto(prepared: original())
        photo.editedPreview = Image(systemName: "photo")
        XCTAssertNil(photo.stripPreview, "元の preview（ここでは無し）を出す")
        photo.recipe = PhotoRecipe(contrast: 0.2)
        XCTAssertNotNil(photo.stripPreview)
    }

    /// SNS（Threads）に渡すのも**編集後**。作れなければ共有に回さず知らせる（編集前を黙って渡さない）
    @MainActor
    func testThreadsGetsTheEditedPictureOrNothing() async throws {
        let log = ExportLog()
        let savedOverrides = AppConfig.testOverrides
        defer { AppConfig.testOverrides = savedOverrides }
        AppConfig.testOverrides = (savedOverrides ?? [:]).merging(["JPSiteBaseURL": "https://site.example.test"]) { $1 }
        let model = model()
        defer { model.shareToThreads = false }
        model.shareToThreads = true
        model.exportEdited = fakeExport(log)
        ScriptedProtocol.script = twoPresigns + [
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: saved),
        ]
        model.items = [PendingPhoto(prepared: original())]
        model.applyEdit(model.items[0].id, recipe: PhotoRecipe(exposure: 0.4))
        await model.submit()
        XCTAssertEqual(model.postedCard?.photoData, Data(repeating: 0xEE, count: 33), "共有カードは編集後の絵")
    }

    /// 1.1.83（資料「SNS をもっと SNS に」①）: **切り替えを入れなくても**、全体に公開の投稿のあとに共有カードが出る
    /// （先頭の1枚・投稿に使った絵・保存できた写真・写真の短縮リンク）
    @MainActor
    func testPostedCardComesByDefaultForAPublicPost() async throws {
        let savedOverrides = AppConfig.testOverrides
        defer { AppConfig.testOverrides = savedOverrides }
        AppConfig.testOverrides = (savedOverrides ?? [:]).merging(["JPSiteBaseURL": "https://site.example.test"]) { $1 }
        let model = model()
        XCTAssertTrue(model.shareToThreads, "既定で出す（画面の切り替えは無くした）")
        ScriptedProtocol.script = twoPresigns + [
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: saved),
        ]
        model.items = [PendingPhoto(prepared: original())]
        await model.submit()
        let card = try XCTUnwrap(model.postedCard, "全体に公開の投稿のあとにカードが出る")
        XCTAssertEqual(card.photo.id, "p1")
        XCTAssertEqual(card.photoData, Data(repeating: 0x11, count: 16), "投稿に使った絵")
        XCTAssertTrue(card.link?.absoluteString.hasPrefix("https://site.example.test") ?? false,
                      card.link?.absoluteString ?? "nil")
        XCTAssertTrue(model.didPostAll)
    }

    /// 公開範囲を絞った投稿にはカードを出さない（外の SNS に流さない・`ThreadsShare.isEligible`）
    @MainActor
    func testNoPostedCardForAFollowersOnlyPost() async throws {
        let model = model()
        model.chooseVisibility(published: true, audience: .followers)
        ScriptedProtocol.script = twoPresigns + [
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: saved),
        ]
        model.items = [PendingPhoto(prepared: original())]
        await model.submit()
        XCTAssertTrue(model.didPostAll)
        XCTAssertNil(model.postedCard)
    }

    /// 🔴 カードに使うのは先頭の1枚だけ。2枚目の編集した写真を作り直せなくても、先頭が無事なら閉じてカードを出す
    /// （前は全部の写真を控えて書き出し直し、どれか1枚でも作れないと投稿画面が閉じなかった・確かめ役の指摘）
    @MainActor
    func testCardUsesOnlyTheLeadPhoto() async throws {
        let log = ExportLog()
        let savedOverrides = AppConfig.testOverrides
        defer { AppConfig.testOverrides = savedOverrides }
        AppConfig.testOverrides = (savedOverrides ?? [:]).merging(["JPSiteBaseURL": "https://site.example.test"]) { $1 }
        let model = model()
        model.exportEdited = fakeExport(log)
        ScriptedProtocol.script = twoPresigns + twoPresigns + [
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: saved, once: true),
            .init(match: "/upload/save", status: 500, body: #"{"error":"x"}"#),
        ]
        model.items = [PendingPhoto(prepared: original()), PendingPhoto(prepared: original(bytes: 20))]
        model.applyEdit(model.items[1].id, recipe: PhotoRecipe(exposure: 0.4))
        await model.submit()
        XCTAssertEqual(model.items.count, 1, "前提: 2枚目の保存が落ちて残る")
        // やり直しでは2枚目を書き出し直せない
        model.exportEdited = { _, _, _ in throw ImagePreparer.PrepareError.encodeFailed }
        ScriptedProtocol.script = [.init(match: "/upload/save", status: 200, body: saved)]
        await model.submit()
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertTrue(model.didPostAll, "先頭が無事なのに投稿画面が閉じない")
        XCTAssertEqual(model.postedCard?.photoData, Data(repeating: 0x11, count: 16), "カードは先頭の1枚")
    }

    /// カードを閉じるだけが続いた人（`PostedCardHabit`）には、カードの画面を出さず知らせだけ
    @MainActor
    func testQuietCardWhenTheHabitSaysSo() async throws {
        let model = model()
        model.showsCardSheet = { false }
        ScriptedProtocol.script = twoPresigns + [
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: saved),
        ]
        model.items = [PendingPhoto(prepared: original())]
        await model.submit()
        XCTAssertNil(model.postedCard, "知らせだけの回にカードの画面を出した")
        XCTAssertEqual(model.quietPostedCard?.photo.id, "p1")
        XCTAssertTrue(model.didPostAll)
    }

    @MainActor
    func testThreadsSkipsAnEditedPictureThatCannotBeRebuilt() async throws {
        let log = ExportLog()
        let savedOverrides = AppConfig.testOverrides
        defer { AppConfig.testOverrides = savedOverrides }
        AppConfig.testOverrides = (savedOverrides ?? [:]).merging(["JPSiteBaseURL": "https://site.example.test"]) { $1 }
        let model = model()
        defer { model.shareToThreads = false }
        model.shareToThreads = true
        model.exportEdited = fakeExport(log)
        ScriptedProtocol.script = twoPresigns + [
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 500, body: #"{"error":"x"}"#),
        ]
        model.items = [PendingPhoto(prepared: original())]
        model.applyEdit(model.items[0].id, recipe: PhotoRecipe(exposure: 0.4))
        await model.submit()
        // やり直しは書き出し直さない。共有の絵を作り直そうとして落ちる
        model.exportEdited = { _, _, _ in throw ImagePreparer.PrepareError.encodeFailed }
        ScriptedProtocol.script = [.init(match: "/upload/save", status: 200, body: saved)]
        await model.submit()
        XCTAssertTrue(model.items.isEmpty, "投稿自体は済んでいる")
        XCTAssertNil(model.postedCard, "編集前の絵を渡さない")
        XCTAssertFalse(model.didPostAll, "知らせを見せるため閉じない")
        XCTAssertTrue(model.errorMessage?.contains("カードは出していません") ?? false, model.errorMessage ?? "nil")
    }

    /// 書き出しが落ちたときの知らせに、編集を「なし」に戻せば送れることを添える
    @MainActor
    func testExportFailureTellsHowToSendTheOriginal() async throws {
        ScriptedProtocol.script = []
        let model = model()
        model.exportEdited = { _, _, _ in throw ImagePreparer.PrepareError.encodeFailed }
        model.items = [PendingPhoto(prepared: original())]
        model.applyEdit(model.items[0].id, recipe: PhotoRecipe(contrast: 0.3))
        await model.submit()
        XCTAssertTrue(model.errorMessage?.contains("編集を「なし」に戻すと元の写真で送れます") ?? false,
                      model.errorMessage ?? "nil")
    }

    // MARK: - 端末での直し（2026-10-03）

    /// 🔴 **編集した写真の書き出しは、最初の1枚を置く前に全部済ませる**（裏に回ってから
    /// Core Image で書き出して落ちていた）。書き出しは1枚ずつ順に・無編集は書き出さない
    @MainActor
    func testAllEditsAreExportedBeforeTheFirstStage() async throws {
        ScriptedProtocol.script = [
            .init(match: "/upload/presigned-url", status: 200, body: presignBody),
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: saved),
        ]
        /// 書き出したときに、もう何本の通信が出ていたか
        final class Seen: @unchecked Sendable { var requestsAtExport: [Int] = [] }
        let seen = Seen()
        let log = ExportLog()
        let model = model()
        if model.shareToThreads { model.shareToThreads = false }
        let export = fakeExport(log)
        model.exportEdited = { source, recipe, base in
            seen.requestsAtExport.append(ScriptedProtocol.calls.count)
            return try export(source, recipe, base)
        }
        model.items = [PendingPhoto(prepared: original()), PendingPhoto(prepared: original()),
                       PendingPhoto(prepared: original())]
        model.applyEdit(model.items[0].id, recipe: PhotoRecipe(exposure: 0.4))
        model.applyEdit(model.items[2].id, recipe: PhotoRecipe(contrast: 0.2))

        await model.submit()

        XCTAssertEqual(log.calls.map(\.recipe), [PhotoRecipe(exposure: 0.4), PhotoRecipe(contrast: 0.2)],
                       "編集した2枚だけ、並びの順に書き出す")
        XCTAssertEqual(seen.requestsAtExport, [0, 0], "最初の stage（presign）より前に全部書き出していない")
        XCTAssertFalse(ScriptedProtocol.calls.isEmpty)
        XCTAssertTrue(model.items.isEmpty, model.errorMessage ?? "")
    }

    /// 書き出せなかった写真だけ残し、ほかは送る（先に書き出しても今までと同じ結末）
    @MainActor
    func testExportFailureBeforeStagingKeepsOnlyThatPhoto() async throws {
        ScriptedProtocol.script = [
            .init(match: "/upload/presigned-url", status: 200, body: presignBody),
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: saved),
        ]
        let model = model()
        model.exportEdited = { _, recipe, base in
            if recipe.exposure != 0 { throw ImagePreparer.PrepareError.encodeFailed }
            return base
        }
        model.items = [PendingPhoto(prepared: original()), PendingPhoto(prepared: original())]
        let failing = model.items[0].id
        model.applyEdit(failing, recipe: PhotoRecipe(exposure: 0.4))
        await model.submit()
        XCTAssertEqual(model.items.map(\.id), [failing])
        XCTAssertTrue(model.errorMessage?.contains("編集を「なし」に戻すと元の写真で送れます") ?? false,
                      model.errorMessage ?? "nil")
    }

    /// 保存が通った行を外へ渡す（マイページ・ホームが先に並べる・`PostedPhotos`）
    @MainActor
    func testSavedPhotoIsHandedOut() async throws {
        ScriptedProtocol.script = twoPresigns + [
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: saved),
        ]
        let model = model()
        if model.shareToThreads { model.shareToThreads = false }
        var handed: [String] = []
        model.onSaved = { handed.append($0.id) }
        model.items = [PendingPhoto(prepared: original())]
        await model.submit()
        XCTAssertEqual(handed, ["p1"])
    }

    /// 🔴 外へ渡す行に、送った画像の寸法が入っている（サーバーの行には、サイトの作り直しまで無い）
    @MainActor
    func testSavedPhotoCarriesTheUploadedSize() async throws {
        PhotoSizeLedger.shared.clear()
        defer { PhotoSizeLedger.shared.clear() }
        ScriptedProtocol.script = twoPresigns + [
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: saved),
        ]
        let model = model()
        if model.shareToThreads { model.shareToThreads = false }
        var handed: [Photo] = []
        model.onSaved = { handed.append($0) }
        model.items = [PendingPhoto(prepared: ImagePreparer.Prepared(
            data: PhotoSizeLedgerTests.jpeg(width: 1440, height: 1920), fileName: "photo.jpg", contentType: "image/jpeg",
            exif: nil, coords: nil, takenOn: nil))]
        await model.submit()
        XCTAssertEqual(handed.map(\.aspectRatio), [0.75])
    }

    /// 帯のサムネは**一覧用のサムネ（512px）から**、画面の処理の外で作る（1920px の本体を UIImage にしない）
    @MainActor
    func testStripThumbIsMadeFromTheSmallThumbnail() async throws {
        let model = model()
        final class Received: @unchecked Sendable { var data: [Data] = [] }
        let received = Received()
        model.makeStripThumb = { data in
            received.data.append(data)
            return UIImage()
        }
        model.append(original())
        for _ in 0..<500 where model.items.first?.preview == nil { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(received.data, [Data(repeating: 0x22, count: 3)], "本体ではなく一覧用のサムネから作る")
        XCTAssertNotNil(model.items.first?.preview)
    }

    /// 🔴 **iCloud の写真が返らなくても、上限時間で「読めなかった」に回し、読めた分だけで投稿できる。**
    /// 「もう一度読み込む」で読み直せる
    @MainActor
    func testPickedPhotoThatNeverLoadsTimesOut() async throws {
        let model = model()
        final class Gate: @unchecked Sendable { var slowLoads = true }
        let gate = Gate()
        model.pickedLoadTimeout = 0.3
        model.loadPickedData = { item in
            if item.itemIdentifier == "slow", gate.slowLoads {
                // 試験が門を開けるまで返らない（取り消しにも応えない）
                while gate.slowLoads { try? await Task.sleep(nanoseconds: 50_000_000) }
            }
            return Data([1])
        }
        model.prepareData = { _ in
            ImagePreparer.Prepared(data: Data([1]), fileName: "photo.jpg", contentType: "image/jpeg",
                                   exif: nil, coords: nil, takenOn: nil)
        }
        model.keepEditSource = { _ in nil }
        model.pickerItems = [PhotosPickerItem(itemIdentifier: "fast"), PhotosPickerItem(itemIdentifier: "slow")]
        try await Task.sleep(nanoseconds: 20_000_000)
        for _ in 0..<300 where model.isLoadingPicked { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertFalse(model.isLoadingPicked, "返らない1枚のために読み込み中が解けない")
        XCTAssertEqual(model.items.map(\.pickerItem?.itemIdentifier), ["fast"])
        XCTAssertTrue(model.canSubmit, "読めた分だけで投稿できる")
        XCTAssertEqual(model.errorMessage, "1枚は読み込めませんでした")
        XCTAssertTrue(model.canRetryUnreadable)

        // 「もう一度読み込む」
        gate.slowLoads = false
        model.retryUnreadable()
        try await Task.sleep(nanoseconds: 20_000_000)
        for _ in 0..<300 where model.isLoadingPicked || model.items.count < 2 {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(model.items.map(\.pickerItem?.itemIdentifier), ["fast", "slow"], "読めた写真は残し、読み直した分を足す")
        XCTAssertFalse(model.canRetryUnreadable)
        XCTAssertNil(model.errorMessage)
    }

    /// 書き出しの間は「書き出し中 n/N」を出す（「0/N」のまま止まって見えない）。終わったら消す
    @MainActor
    func testExportShowsProgress() async throws {
        ScriptedProtocol.script = [
            .init(match: "/upload/presigned-url", status: 200, body: presignBody),
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: saved),
        ]
        final class Seen: @unchecked Sendable { var progress: [UploadEditRules.ExportProgress?] = [] }
        let seen = Seen()
        let model = model()
        if model.shareToThreads { model.shareToThreads = false }
        let log = ExportLog()
        let export = fakeExport(log)
        model.exportEdited = { source, recipe, base in
            // 書き出しは画面の処理の外。画面の処理の上で今の進みを読む
            seen.progress.append(DispatchQueue.main.sync { MainActor.assumeIsolated { model.exportProgress } })
            return try export(source, recipe, base)
        }
        model.items = [PendingPhoto(prepared: original()), PendingPhoto(prepared: original()),
                       PendingPhoto(prepared: original())]
        model.applyEdit(model.items[0].id, recipe: PhotoRecipe(exposure: 0.4))
        model.applyEdit(model.items[2].id, recipe: PhotoRecipe(contrast: 0.2))
        await model.submit()
        XCTAssertEqual(seen.progress, [.init(index: 1, total: 2), .init(index: 2, total: 2)])
        XCTAssertNil(model.exportProgress)
    }

    // MARK: - 2026-12-30 の直し

    /// 編集画面を開いたまま裏に回ったら、「完了」の前の直しも書きかけに残る。並んでいる写真は変えず、「キャンセル」で残さない
    @MainActor
    func testUnfinishedEditIsKeptInTheAutoDraft() async throws {
        let suite = "UploadPhotoEditTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let store = UploadDraftStore(defaults: defaults, directory: directory, slot: .auto)
        let model = model()
        model.drafts = store.sibling(.entry(UUID().uuidString))
        model.autoDrafts = store
        model.draftOwner = "u1"
        model.items = [PendingPhoto(prepared: original()), PendingPhoto(prepared: original())]
        let id = model.items[1].id
        model.noteEditing(id, recipe: PhotoRecipe(exposure: 0.4))
        await model.autoSaveDraft()
        XCTAssertEqual(store.draft(for: "u1")?.items.map(\.recipe), [nil, PhotoRecipe(exposure: 0.4)], "「完了」の前の直しが消えた")
        XCTAssertEqual(model.items[1].recipe, .identity)

        model.applyEdit(id, recipe: .identity)
        await model.autoSaveDraft()
        XCTAssertEqual(store.draft(for: "u1")?.items.map(\.recipe), [nil, nil], "やめた直しを残した")
    }

    /// 書き出している途中で裏に回ったら、前面に戻るまで待ってもう一度書き出す（裏では GPU を使えず落ちる）
    @MainActor
    func testExportWaitsUntilTheAppIsInFront() async throws {
        ScriptedProtocol.script = [
            .init(match: "/upload/presigned-url", status: 200, body: presignBody),
            .init(match: "/put", status: 200, body: ""),
            .init(match: "/upload/save", status: 200, body: saved),
        ]
        final class App: @unchecked Sendable {
            let lock = NSLock()
            var hidden = false, checks = 0, tries = 0
            func with<T>(_ body: (App) -> T) -> T { lock.lock(); defer { lock.unlock() }; return body(self) }
        }
        let app = App()
        let model = model()
        if model.shareToThreads { model.shareToThreads = false }
        model.backgroundPollNanos = 1_000_000
        // 裏に回って3回確かめたら、前面に戻る
        model.isInBackground = {
            app.with { app in
                if app.hidden { app.checks += 1; if app.checks > 3 { app.hidden = false } }
                return app.hidden
            }
        }
        let export = fakeExport(ExportLog())
        model.exportEdited = { source, recipe, base in
            let fails = app.with { app -> Bool in
                app.tries += 1
                if app.tries == 1 { app.hidden = true }
                return app.hidden
            }
            if fails { throw ImagePreparer.PrepareError.encodeFailed }
            return try export(source, recipe, base)
        }
        model.items = [PendingPhoto(prepared: original())]
        model.applyEdit(model.items[0].id, recipe: PhotoRecipe(exposure: 0.4))
        await model.submit()
        XCTAssertTrue(model.items.isEmpty, "裏に回っただけで、書き出せない写真として残した: \(model.errorMessage ?? "")")
        XCTAssertEqual(app.tries, 2)
    }
}
