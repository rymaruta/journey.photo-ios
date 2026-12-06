import XCTest
import PhotosUI
import SwiftUI
@testable import JourneyPhoto

/// **読めなかった写真を、下書きに保存しても失わない**（札 #793・2026-12-06）。
///
/// 🔴 前は、iCloud から読めなかった・時間切れの写真があるまま「下書きに保存」すると、読めた写真だけが下書きに入り、
/// 読めなかった写真は黙って消えた（写真の一覧の分 `unreadableAssets` も、OS の写真選びの分 `unreadable` も）。
/// 今は id を下書き・書きかけ・送信の控えに残し、開き直したときに読み直す。読み直せなければ枚数と「もう一度読み込む」を出す
@MainActor
final class UploadUnreadableDraftTests: XCTestCase {

    private let defaults = UserDefaults(suiteName: "UploadUnreadableDraftTests.\(UUID().uuidString)")!
    nonisolated private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("UploadUnreadableDraftTests-\(UUID().uuidString)")

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private func store() -> UploadDraftStore { UploadDraftStore(defaults: defaults, directory: directory) }

    private func model(read: @escaping (String) -> Data? = { _ in nil }) -> UploadViewModel {
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"))
        let model = UploadViewModel(uploads: UploadService(api: api), albums: AlbumService(api: api),
                                    photos: PhotoService(api: api), discovery: DiscoveryService(api: api))
        model.drafts = store()
        model.draftOwner = "a"
        model.makeDraftThumbnail = { _ in nil }
        model.prepareData = { data in
            ImagePreparer.Prepared(data: data, fileName: "p.jpg", contentType: "image/jpeg",
                                   exif: nil, coords: nil, takenOn: nil)
        }
        model.keepEditSource = { _ in nil }
        model.makeStripThumb = { _ in nil }
        model.setAttachesLocation(false)
        model.readLibraryAsset = { id, _ in read(id) }
        return model
    }

    private func waitUntil(_ what: String, _ condition: () -> Bool) async {
        let limit = Date().addingTimeInterval(5)
        while !condition() {
            if Date() > limit { XCTFail("待っても \(what) にならない"); return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    /// 写真の一覧で1枚読めず、題を書いて下書きに保存した画面（読めた "ok" と、読めなかった "cloud"）
    private func savedWithUnreadableLibraryPhoto() async -> UploadViewModel {
        let first = model { $0 == "ok" ? Data([1]) : nil }
        await first.loadLibraryAssets(["ok", "cloud"])
        XCTAssertEqual(first.items.count, 1, "前提: 1枚だけ読めた")
        XCTAssertEqual(first.unreadableAssets, ["cloud"], "前提: 1枚読めなかった")
        first.items[0].title = "朝の雲海"
        XCTAssertTrue(first.saveDraft())
        return first
    }

    // MARK: - 写真の一覧の分

    /// 下書きに読めなかった写真の id が残り、開き直すと読み直して並ぶ。書いた題も残る
    func testUnreadableLibraryPhotoSurvivesDraftAndIsReloaded() async {
        _ = await savedWithUnreadableLibraryPhoto()
        XCTAssertEqual(store().draft(for: "a")?.unreadableAssetIds, ["cloud"], "読めなかった写真が下書きに入らず消えた")

        // 次に開いたときは iCloud から読めた
        let next = model { _ in Data([2]) }
        let restored = await next.restoreDraft()
        XCTAssertTrue(restored)
        await waitUntil("読み直した写真が並ぶ") { next.items.count == 2 && !next.isLoadingPicked }
        XCTAssertEqual(next.items.map(\.prepared.data), [Data([1]), Data([2])])
        XCTAssertEqual(next.items.first?.title, "朝の雲海", "打った題が消えた")
        XCTAssertTrue(next.unreadableAssets.isEmpty)
        XCTAssertFalse(next.canRetryUnreadable)
        XCTAssertNil(next.errorMessage)
    }

    /// 開き直しても読めなければ、枚数を言い「もう一度読み込む」を出す。もう一度保存しても、まだ残る
    func testStillUnreadableAfterRestoreOffersRetryAndStaysInDraft() async {
        _ = await savedWithUnreadableLibraryPhoto()
        let next = model { _ in nil }
        let restored = await next.restoreDraft()
        XCTAssertTrue(restored)
        await waitUntil("読み直しが終わる") { !next.isLoadingPicked && next.errorMessage != nil }
        XCTAssertEqual(next.items.count, 1)
        XCTAssertEqual(next.unreadableAssets, ["cloud"])
        XCTAssertTrue(next.canRetryUnreadable, "読み直せなかった写真を、もう一度読む口が無い")
        XCTAssertEqual(next.errorMessage, L("1枚は読み込めませんでした", "1 photo(s) couldn't be loaded"))

        XCTAssertTrue(next.saveDraft())
        XCTAssertEqual(store().draft(for: "a")?.unreadableAssetIds, ["cloud"], "2回目の保存で読めなかった写真が消えた")
    }

    // MARK: - OS の写真選びの分

    /// OS の写真選びで読めなかった写真も、id で下書きに残り、開き直すと読み直す
    func testUnreadableSystemPickerPhotoSurvivesDraft() async {
        let first = model()
        first.loadPickedData = { item in item.itemIdentifier == "local" ? Data([1]) : nil }
        first.pickerItems = [PhotosPickerItem(itemIdentifier: "local"), PhotosPickerItem(itemIdentifier: "cloud")]
        await waitUntil("読み終える") { first.items.count == 1 && !first.isLoadingPicked }
        XCTAssertTrue(first.canRetryUnreadable, "前提: 読めなかった写真がある")
        XCTAssertTrue(first.saveDraft())
        XCTAssertEqual(store().draft(for: "a")?.unreadableAssetIds, ["cloud"], "OS の写真選びの読めなかった写真が消えた")

        let next = model { $0 == "cloud" ? Data([2]) : nil }
        let restored = await next.restoreDraft()
        XCTAssertTrue(restored)
        await waitUntil("読み直した写真が並ぶ") { next.items.count == 2 && !next.isLoadingPicked }
        XCTAssertEqual(next.items.map(\.prepared.data), [Data([1]), Data([2])])
    }

    // MARK: - 書きかけ・閉じるとき

    /// 裏に回ったときの書きかけにも残る（アプリを終了されても失わない）
    func testAutoDraftKeepsUnreadablePhotos() async {
        let first = model { $0 == "ok" ? Data([1]) : nil }
        let auto = store().sibling(.auto)
        first.autoDrafts = auto
        await first.loadLibraryAssets(["ok", "cloud"])
        await first.autoSaveDraft()
        XCTAssertEqual(auto.draft(for: "a")?.unreadableAssetIds, ["cloud"])
    }

    /// 読めた写真が無くても、読めなかった写真があれば「書きかけ」——確かめずに閉じて黙って失わない
    func testOnlyUnreadablePhotosStillAskBeforeClosing() async {
        let first = model { _ in nil }
        await first.loadLibraryAssets(["cloud"])
        XCTAssertTrue(first.items.isEmpty)
        XCTAssertTrue(first.hasDraft, "読めなかった写真しか無いと、確かめずに閉じて写真を失う")
    }

    /// 読めなかった写真が無ければ、記録に欄を書かない（前の版の下書きと同じ形）
    func testNoUnreadableWritesNoField() async {
        let first = model { _ in Data([1]) }
        await first.loadLibraryAssets(["ok"])
        XCTAssertTrue(first.saveDraft())
        XCTAssertNil(store().draft(for: "a")?.unreadableAssetIds)
    }
}
