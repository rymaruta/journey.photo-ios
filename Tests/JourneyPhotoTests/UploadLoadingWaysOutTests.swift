import XCTest
import PhotosUI
import SwiftUI
@testable import JourneyPhoto

/// **写真を選んだのに「投稿する」が押せない**（2026-12-01 owner「写真選んだ時に選べるけど投稿できないときある。機種によって違うのかな？」）。
///
/// 🔴 守ること:
/// - iCloud から落とす写真は1枚に数十秒かかり、1枚ずつ上限（60 秒）まで待つ。待っている間はいつでも
///   「残りの読み込みをやめる」でやめられ、読めた分だけで投稿できる。やめた写真・読めなかった写真は黙って減らさず、
///   「もう一度読み込む」で読み直せる
/// - 写真の一覧（`LibraryGrid`）から選んで読めなかった写真も「もう一度読み込む」で読み直せる（前は口が無かった）
/// - 読み込み中は「（2/5）」と、iCloud から落としているかを帯の1行で言う（止まって見えない）
/// - 起動直後の確認中に開いた投稿の画面でも、人が分かったらその人を持ち主にする（持ち主が無いと係が受けず、押しても送られない）
@MainActor
final class UploadLoadingWaysOutTests: XCTestCase {

    /// 読むのを待たせる口（試験が `open` を呼ぶまで返さない）。メインアクタに置いて、読む口の閉包へ安全に渡す
    @MainActor
    private final class Gate {
        private var waiting: [CheckedContinuation<Void, Never>] = []
        private var opened = false
        func wait() async {
            if opened { return }
            await withCheckedContinuation { waiting.append($0) }
        }
        func open() {
            opened = true
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    private func model() -> UploadViewModel {
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"))
        let model = UploadViewModel(uploads: UploadService(api: api), albums: AlbumService(api: api),
                                    photos: PhotoService(api: api), discovery: DiscoveryService(api: api))
        model.prepareData = { data in
            ImagePreparer.Prepared(data: data, fileName: "p.jpg", contentType: "image/jpeg",
                                   exif: nil, coords: nil, takenOn: nil)
        }
        model.keepEditSource = { _ in nil }
        model.makeStripThumb = { _ in nil }
        model.setAttachesLocation(false)
        return model
    }

    /// 条件がそろうまで待つ（返ってこなければ落とす）
    private func waitUntil(_ what: String, _ condition: () -> Bool) async {
        let limit = Date().addingTimeInterval(5)
        while !condition() {
            if Date() > limit { XCTFail("待っても \(what) にならない"); return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    // MARK: - 読み込みをやめて、読めた分で投稿する

    /// 2枚目が iCloud から返ってこない間も、やめれば1枚目で投稿できる。やめた1枚は読み直せる
    func testStopLoadingLetsTheLoadedPhotosPost() async {
        let model = model()
        model.pickedLoadTimeout = 60
        let gate = Gate()
        model.readLibraryAsset = { id, _ in
            if id == "cloud" { await gate.wait() }
            return id == "local" ? Data([1]) : Data([2])
        }
        let load = Task { await model.loadLibraryAssets(["local", "cloud"]) }
        await waitUntil("1枚目が並ぶ") { model.items.count == 1 }
        XCTAssertFalse(model.canSubmit, "読み込み中は押せない（送り始めたあとに写真が足される）")
        XCTAssertTrue(model.canStopLoading, "読めた写真があるのに、やめる口が無い")

        model.stopLoading()
        XCTAssertTrue(model.canSubmit, "やめたのに、読めた1枚で投稿できない")
        XCTAssertFalse(model.isLoadingPicked)
        XCTAssertNil(model.loadProgress)
        XCTAssertEqual(model.unreadableAssets, ["cloud"], "やめた写真を黙って減らした")
        XCTAssertTrue(model.canRetryUnreadable, "やめた写真を読み直す口が無い")
        XCTAssertEqual(model.errorMessage, L("読み込んでいない写真が1枚あります", "1 photo(s) weren\u{2019}t loaded"))
        // やめた読み込みが後から返っても、並びに混ざらない
        gate.open()
        await load.value
        XCTAssertEqual(model.items.map { $0.prepared.data }, [Data([1])])

        // 「もう一度読み込む」で読み直せる
        model.retryUnreadable()
        await waitUntil("読み直した1枚が並ぶ") { model.items.count == 2 && !model.isLoadingPicked }
        XCTAssertEqual(model.items.map { $0.prepared.data }, [Data([1]), Data([2])])
        XCTAssertTrue(model.unreadableAssets.isEmpty)
        XCTAssertFalse(model.canRetryUnreadable)
        XCTAssertTrue(model.canSubmit)
    }

    /// まだ1枚も読めていない間もやめられる（全部が iCloud にあって圏外でも、60 秒×枚数待たせない）。
    /// 写真が無いので一覧の段に戻り、選び直す前に戻る（読めなかった印・「もう一度読み込む」を残さない・2026-12-02）
    func testCanStopBeforeAnyPhotoIsLoaded() async {
        let model = model()
        let gate = Gate()
        model.readLibraryAsset = { _, _ in await gate.wait(); return Data([1]) }
        let load = Task { await model.loadLibraryAssets(["cloud1", "cloud2"]) }
        await waitUntil("読み込み中") { model.isLoadingPicked }
        XCTAssertTrue(model.canStopLoading, "1枚も読めていない間は抜け道が無い")
        model.stopLoading()
        XCTAssertFalse(model.isLoadingPicked)
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertTrue(model.unreadableAssets.isEmpty, "選び直す段に戻ったのに、あきらめた写真を読み直しの対象に残した")
        XCTAssertFalse(model.canRetryUnreadable)
        XCTAssertEqual(model.errorMessage, L("写真の読み込みをやめました", "Stopped loading the photos"))
        XCTAssertTrue(UploadDetails.showsLibraryStage(hasPhotos: !model.items.isEmpty, restoring: false,
                                                      preparingCaptures: model.preparingCaptures,
                                                      isWorking: model.isWorking, awaitingInitial: false),
                      "やめたあと一覧の段に戻らない")
        gate.open()
        let finished = await load.value
        XCTAssertFalse(finished, "やめた読み込みを、最後まで読んだと答えた（画面が選択の印を消してしまう）")
        XCTAssertTrue(model.items.isEmpty, "やめた読み込みが後から並んだ")
    }

    /// 写真の一覧の道: 1枚も読めていないうちにやめても、同じ写真を選び直せば並ぶ（2026-12-02 確かめ役の指摘）
    func testStopThenReselectSameLibraryPhoto() async {
        let model = model()
        let gate = Gate()
        model.readLibraryAsset = { _, _ in await gate.wait(); return Data([1]) }
        let load = Task { await model.loadLibraryAssets(["a", "b"]) }
        await waitUntil("読み込み中") { model.isLoadingPicked }
        model.stopLoading()
        gate.open()
        _ = await load.value
        let finished = await model.loadLibraryAssets(["a"])
        XCTAssertTrue(finished)
        XCTAssertEqual(model.items.count, 1, "やめたあと、同じ写真を選び直しても並ばない")
        XCTAssertTrue(model.unreadableAssets.isEmpty, "あきらめた写真が、次の読み直しの対象に混ざった")
        XCTAssertNil(model.errorMessage)
    }

    /// OS の写真選びの道: 1枚も読めていないうちにやめても、同じ写真を選び直せば並ぶ（2026-12-02 確かめ役の指摘）。
    /// 前は、やめた写真が「読めなかった」と選択の両方に残り、選び直しが読み込まれなかった
    func testStopThenReselectSameSystemPickerPhoto() async {
        let model = model()
        let gate = Gate()
        model.loadPickedData = { _ in await gate.wait(); return Data([1]) }
        let picked = PhotosPickerItem(itemIdentifier: "cloud")
        model.pickerItems = [picked]
        await waitUntil("読み込み中") { model.isLoadingPicked }
        model.stopLoading()
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertTrue(model.pickerItems.isEmpty, "やめた写真が選択に残った")
        XCTAssertFalse(model.canRetryUnreadable, "選び直す段に戻ったのに「もう一度読み込む」が残った")
        gate.open()
        // 一覧の段で同じ写真を選び直して「次へ」
        model.pickerItems = [picked]
        await waitUntil("選び直した写真が並ぶ") { model.items.count == 1 && !model.isLoadingPicked }
        XCTAssertEqual(model.items.map(\.pickerItem?.itemIdentifier), ["cloud"])
        XCTAssertNil(model.errorMessage)
    }

    /// 🔴 OS の写真選びの道: 1枚も読めずに終わったあと、同じ写真を選び直しても読み込む。
    /// 前は「新しく選んだ写真なし」で何も始まらず、一覧の段に「もう一度」も出なかった
    func testReselectingThePhotoThatFailedLoadsItAgain() async {
        let model = model()
        model.loadPickedData = { _ in nil }
        let picked = PhotosPickerItem(itemIdentifier: "cloud")
        model.pickerItems = [picked]
        await waitUntil("読めずに終わる") { !model.isLoadingPicked && model.errorMessage != nil }
        XCTAssertEqual(model.errorMessage, L("写真を読み込めませんでした", "Couldn't load the photos"))

        model.loadPickedData = { _ in Data([1]) }
        model.pickerItems = [picked]
        await waitUntil("選び直した写真が並ぶ") { model.items.count == 1 && !model.isLoadingPicked }
        XCTAssertEqual(model.items.map(\.pickerItem?.itemIdentifier), ["cloud"])
        XCTAssertNil(model.errorMessage)
    }

    /// 2枚目が読めず、3枚目を iCloud から読んでいる間にやめても、2枚目は読み直しの対象に残る（確かめ役の指摘・2026-12-01）
    func testFailedThenStopKeepsFailed() async {
        let model = model()
        let gate = Gate()
        model.readLibraryAsset = { id, _ in
            switch id {
            case "a": return Data([1])
            case "b": return nil
            default:
                await gate.wait()
                return Data([3])
            }
        }
        let load = Task { await model.loadLibraryAssets(["a", "b", "c"]) }
        await waitUntil("3枚目を読み始める") { model.loadProgress?.done == 2 }
        model.stopLoading()
        XCTAssertEqual(Set(model.unreadableAssets), ["b", "c"], "先に読めなかった写真が、やめたときに消えた")
        XCTAssertEqual(model.errorMessage, L("読み込んでいない写真が2枚あります", "2 photo(s) weren\u{2019}t loaded"))
        XCTAssertTrue(model.canRetryUnreadable)
        gate.open()
        await load.value
        XCTAssertEqual(model.items.map { $0.prepared.data }, [Data([1])])
    }

    /// OS の写真選びの道（`loadPicked`）でも、やめれば読めた分で投稿でき、やめた写真を読み直せる
    func testStopLoadingFromSystemPicker() async {
        let model = model()
        let gate = Gate()
        model.loadPickedData = { item in
            if item.itemIdentifier == "cloud" { await gate.wait() }
            return item.itemIdentifier == "local" ? Data([1]) : Data([2])
        }
        model.pickerItems = [PhotosPickerItem(itemIdentifier: "local"), PhotosPickerItem(itemIdentifier: "cloud")]
        await waitUntil("1枚目が並ぶ") { model.items.count == 1 }
        XCTAssertFalse(model.canSubmit)
        model.stopLoading()
        XCTAssertTrue(model.canSubmit, "やめたのに、読めた1枚で投稿できない")
        XCTAssertTrue(model.canRetryUnreadable, "やめた写真を読み直す口が無い")
        XCTAssertEqual(model.errorMessage, L("読み込んでいない写真が1枚あります", "1 photo(s) weren\u{2019}t loaded"))
        gate.open()
        model.retryUnreadable()
        await waitUntil("読み直した1枚が並ぶ") { model.items.count == 2 && !model.isLoadingPicked }
        XCTAssertEqual(model.items.map(\.pickerItem?.itemIdentifier), ["local", "cloud"])
        XCTAssertFalse(model.canRetryUnreadable)
    }

    /// 写真の一覧から選んで読めなかった写真も、「もう一度読み込む」で読み直せる
    func testUnreadableLibraryAssetCanBeRetried() async {
        let model = model()
        var tries = 0
        model.readLibraryAsset = { id, _ in
            if id == "a" { return Data([1]) }
            tries += 1
            return tries == 1 ? nil : Data([2])
        }
        await model.loadLibraryAssets(["a", "b"])
        XCTAssertEqual(model.items.count, 1)
        XCTAssertEqual(model.unreadableAssets, ["b"])
        XCTAssertTrue(model.canRetryUnreadable, "読めなかった写真を読み直す口が無い")
        XCTAssertTrue(model.canSubmit, "読めた分で投稿できない")

        model.retryUnreadable()
        await waitUntil("読み直した1枚が並ぶ") { model.items.count == 2 && !model.isLoadingPicked }
        XCTAssertTrue(model.unreadableAssets.isEmpty)
        XCTAssertNil(model.errorMessage)
    }

    // MARK: - 読み込み中に、何が起きているかを言う

    /// 何枚中何枚かを数える（読めなかった分も数える）。終わったら消える
    func testLoadProgressCountsEachPhoto() async {
        let model = model()
        var seen: [UploadViewModel.LoadProgress?] = []
        model.readLibraryAsset = { [unowned model] id, _ in
            seen.append(model.loadProgress)
            return id == "b" ? nil : Data([1])
        }
        await model.loadLibraryAssets(["a", "b", "c"])
        XCTAssertEqual(seen, [.init(done: 0, total: 3), .init(done: 1, total: 3), .init(done: 2, total: 3)])
        XCTAssertNil(model.loadProgress, "読み終えたのに進み具合が残った")
    }

    /// iCloud から落とし始めたら、その間だけ印が立つ
    func testCloudDownloadIsShownWhileLoading() async {
        let model = model()
        let gate = Gate()
        model.readLibraryAsset = { _, onDownload in
            onDownload()
            await gate.wait()
            return Data([1])
        }
        let load = Task { await model.loadLibraryAssets(["cloud"]) }
        await waitUntil("iCloud の印が立つ") { model.loadingFromCloud }
        gate.open()
        await load.value
        XCTAssertFalse(model.loadingFromCloud, "読み終えたのに iCloud の印が残った")
    }

    /// 帯の1行: iCloud から・（読んだ枚数/選んだ枚数）。1枚だけなら枚数は言わない
    func testLoadingTextSaysWhereAndHowMany() {
        XCTAssertEqual(UploadSubmitBar.loadingText(progress: .init(done: 2, total: 5), fromCloud: true),
                       L("iCloud から写真を読み込んでいます（2/5）", "Downloading photos from iCloud (2/5)"))
        XCTAssertEqual(UploadSubmitBar.loadingText(progress: .init(done: 0, total: 1), fromCloud: false),
                       L("写真を読み込んでいます", "Loading photos"))
        XCTAssertEqual(UploadSubmitBar.blockedReason(hasPhotos: true, loading: true, working: false,
                                                     progress: .init(done: 1, total: 3), fromCloud: false),
                       L("写真を読み込んでいます（1/3）", "Loading photos (1/3)"))
    }

    // MARK: - 開いた時にまだ人が分かっていなかった

    /// 起動直後の確認中に開いた（持ち主が nil）: 人が分かったら、その人を持ち主にする
    func testOwnerIsAdoptedWhenSignInResolvesAfterOpening() {
        let model = model()
        model.draftOwner = nil
        model.noteSignedInUser("u1")
        XCTAssertEqual(model.draftOwner, "u1", "持ち主が無いままで、押しても係が受けない")
    }

    /// 持ち主がいて別の人に替わったら外し、同じ人が入り直しても戻さない（前の人の写真を次の人のものにしない）
    func testOwnerIsReleasedWhenTheUserChanges() {
        let model = model()
        model.draftOwner = "u1"
        model.noteSignedInUser("u1")
        XCTAssertEqual(model.draftOwner, "u1")
        model.noteSignedInUser("u2")
        XCTAssertNil(model.draftOwner, "別の人に替わったのに、前の人の書きかけを持ったまま")
        model.noteSignedInUser("u1")
        XCTAssertNil(model.draftOwner, "一度外した書きかけを、また誰かのものにした")
        model.noteSignedInUser(nil)
        model.noteSignedInUser("u3")
        XCTAssertNil(model.draftOwner)
    }

    // MARK: - 「追加」で開く写真選びの印（2026-12-21）

    /// 🔴 写真の一覧から選んだ写真は、OS の写真選びにも印が付く。選び足しても同じ写真が2枚入らず、書いた題も残る
    func testGridPhotosAreMarkedInTheSystemPicker() async {
        let model = model()
        model.readLibraryAsset = { _, _ in Data([1]) }
        model.loadPickedData = { _ in Data([2]) }
        await model.loadLibraryAssets(["a", "b"])
        XCTAssertEqual(model.pickerItems.map(\.itemIdentifier), ["a", "b"], "「追加」を開いても印が付かない")
        model.items[0].title = "海"
        XCTAssertFalse(model.isLoadingPicked)

        // 写真選びが返す選択: 前の2枚と、足した1枚
        model.pickerItems = [PhotosPickerItem(itemIdentifier: "a"), PhotosPickerItem(itemIdentifier: "b"),
                             PhotosPickerItem(itemIdentifier: "c")]
        await waitUntil("足した1枚が並ぶ") { model.items.count == 3 && !model.isLoadingPicked }
        XCTAssertEqual(model.items.map(\.pickerItem?.itemIdentifier), ["a", "b", "c"], "同じ写真が2枚入った")
        XCTAssertEqual(model.items[0].title, "海")

        // 印を外したら、並びからも外れる
        model.pickerItems = [PhotosPickerItem(itemIdentifier: "a"), PhotosPickerItem(itemIdentifier: "c")]
        await waitUntil("外した1枚が消える") { model.items.count == 2 }
        XCTAssertEqual(model.items.map(\.pickerItem?.itemIdentifier), ["a", "c"])

        // もう並んでいる写真は、一覧の道からも読まない
        let again = await model.loadLibraryAssets(["a"])
        XCTAssertFalse(again)
        XCTAssertEqual(model.items.count, 2)
    }

    /// 🔴 一覧の写真を読んでいる途中に帯の × で1枚外しても、残りは最後まで読む（2026-12-25）
    func testRemovingOnePhotoKeepsLoadingTheRest() async {
        let model = model()
        let gate = Gate()
        model.readLibraryAsset = { id, _ in
            if id == "b" { await gate.wait() }
            return Data([1])
        }
        let load = Task { await model.loadLibraryAssets(["a", "b", "c"]) }
        await waitUntil("1枚目が並ぶ") { model.items.count == 1 }
        XCTAssertFalse(model.removeUndoably(model.items[0].id), "読み込み中は戻せる形にしない")
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertTrue(model.pickerItems.isEmpty, "外した写真の印が残った")
        XCTAssertTrue(model.isLoadingPicked, "1枚外しただけで読み込みが止まった")
        gate.open()
        await load.value
        XCTAssertEqual(model.items.map(\.pickerItem?.itemIdentifier), ["b", "c"], "残りの写真が並ばない")
        XCTAssertTrue(model.unreadableAssets.isEmpty)
        XCTAssertNil(model.errorMessage)
    }

    /// 一覧の写真を読んでいる間は「ライブラリから選ぶ」を開かせない。それでも選び直しが届いたら、
    /// 読み終えていない写真を「もう一度読み込む」に残す（2026-12-25）
    func testPickingWhileLoadingNeverLosesPhotos() async {
        let model = model()
        let gate = Gate()
        model.readLibraryAsset = { id, _ in
            if id == "b" { await gate.wait() }
            return Data([1])
        }
        model.loadPickedData = { _ in Data([2]) }
        XCTAssertTrue(model.canOpenLibrary)
        let load = Task { await model.loadLibraryAssets(["a", "b", "c"]) }
        await waitUntil("1枚目が並ぶ") { model.items.count == 1 }
        XCTAssertFalse(model.canOpenLibrary, "読み込み中に選び直せる")

        model.pickerItems = [PhotosPickerItem(itemIdentifier: "a"), PhotosPickerItem(itemIdentifier: "x")]
        await waitUntil("足した1枚が並ぶ") { model.items.count == 2 && !model.isLoadingPicked }
        gate.open()
        _ = await load.value
        XCTAssertEqual(model.items.map(\.pickerItem?.itemIdentifier), ["a", "x"])
        XCTAssertEqual(Set(model.unreadableAssets), ["b", "c"], "読み終えていない写真が黙って消えた")
        XCTAssertTrue(model.canRetryUnreadable)
        XCTAssertEqual(model.errorMessage, L("読み込んでいない写真が2枚あります", "2 photo(s) weren\u{2019}t loaded"))
        XCTAssertTrue(model.canOpenLibrary, "読み込みが終わったのに選べない")

        model.retryUnreadable()
        await waitUntil("読み直した2枚が並ぶ") { model.items.count == 4 && !model.isLoadingPicked }
        XCTAssertTrue(model.unreadableAssets.isEmpty)
    }

    /// 写真選びの上限は「10 − 印の付かない写真」。印の付く写真は写真選びの側が数える
    func testPickerLimitCountsPhotosThatCannotBeMarked() async {
        let model = model()
        model.readLibraryAsset = { id, _ in id == "bad" ? nil : Data([1]) }
        XCTAssertEqual(model.pickerLimit, 10)
        await model.loadLibraryAssets(["a", "b"])
        XCTAssertEqual(model.pickerLimit, 10)
        // カメラの写真は印が付かない
        let camera = ImagePreparer.Prepared(data: Data([9]), fileName: "p.jpg", contentType: "image/jpeg",
                                            exif: nil, coords: nil, takenOn: nil)
        for _ in 0..<3 { model.append(camera) }
        XCTAssertEqual(model.pickerLimit, 7)
        XCTAssertFalse(model.isFull)
        for _ in 0..<5 { model.append(camera) }
        XCTAssertTrue(model.isFull)
        XCTAssertEqual(model.pickerLimit, 2)

        let failed = self.model()
        failed.readLibraryAsset = { id, _ in id == "bad" ? nil : Data([1]) }
        await failed.loadLibraryAssets(["a", "bad"])
        XCTAssertEqual(failed.pickerLimit, 9, "読み直せる写真の席を空けていない")
        // 読めなかった写真を写真選びで選び直したら、「もう一度読み込む」には残さない
        failed.loadPickedData = { _ in Data([2]) }
        failed.pickerItems = [PhotosPickerItem(itemIdentifier: "a"), PhotosPickerItem(itemIdentifier: "bad")]
        await waitUntil("選び直した1枚が並ぶ") { failed.items.count == 2 && !failed.isLoadingPicked }
        XCTAssertTrue(failed.unreadableAssets.isEmpty, "あとで読み直すと2枚になる")
    }

    /// カメラの写真（印なし）は、選び直しで外れない
    func testUnmarkedPhotosStayWhenReselecting() {
        let a = PhotosPickerItem(itemIdentifier: "a")
        let b = PhotosPickerItem(itemIdentifier: "b")
        let diff = PickerReconcile.reconcile(items: [nil, a], picked: [b, b])
        XCTAssertEqual(diff.keep, [true, false])
        XCTAssertEqual(diff.added, [b])
    }
}
