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
        // 写真ライブラリの許可がある人（模型の PhotoKit は許可を持たないので、ここで決める）
        model.keepableLibraryIds = { $0 }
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

    /// 下書きから読み直す写真には、OS の写真選びで（位置を外して）選んだ写真が混ざるので、写真アプリの位置を入れない
    func testReloadedDraftPhotoDoesNotTakeTheLibraryLocation() async {
        _ = await savedWithUnreadableLibraryPhoto()
        let next = model { _ in Data([2]) }
        next.setAttachesLocation(true)
        next.libraryLocation = { _ in Photo.Coords(lat: 35.01, lng: 135.77) }
        let restored = await next.restoreDraft()
        XCTAssertTrue(restored)
        await waitUntil("読み直した写真が並ぶ") { next.items.count == 2 && !next.isLoadingPicked }
        XCTAssertNil(next.items.last?.prepared.coords)
    }

    /// 旅の下書きの「もう一度」（`unreadDraft`）で読み直しても、旅のものでない写真には入れない
    func testTripRetryKeepsThePickedPhotoWithoutLocation() async {
        _ = await savedWithUnreadableLibraryPhoto()
        var isOnline = false
        let next = model { _ in isOnline ? Data([2]) : nil }
        next.setAttachesLocation(true)
        next.libraryLocation = { _ in Photo.Coords(lat: 35.01, lng: 135.77) }
        let restored = await next.restoreDraft()
        XCTAssertTrue(restored)
        await waitUntil("読み直しが終わる") { !next.isLoadingPicked && next.errorMessage != nil }
        next.items = []
        isOnline = true
        let shot = LibraryShot(id: "trip", date: Date(timeIntervalSince1970: 1_789_263_000), lat: 35, lng: 135)
        let trip = LibraryTrip(id: "t", shots: [shot], start: shot.date, end: shot.date, days: [], center: nil, timeZone: .current)
        await next.loadLibraryAssets(["cloud", "trip"], plan: TripPostPlan(trip: trip, shotIds: ["cloud", "trip"]))
        XCTAssertEqual(next.items.map { $0.prepared.coords != nil }, [false, true])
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

    // MARK: - 写真へのアクセスを許していない人（2026-12-06 確かめ役の指摘）

    /// 許可が無い人は、開き直しても読めない（「もう一度読み込む」が空回りする）ので、下書きに書かない
    func testNoLibraryAccessWritesNoUnreadableIds() async {
        let first = model { $0 == "ok" ? Data([1]) : nil }
        first.keepableLibraryIds = { _ in [] }
        await first.loadLibraryAssets(["ok", "cloud"])
        XCTAssertTrue(first.saveDraft())
        XCTAssertNil(store().draft(for: "a")?.unreadableAssetIds, "許可が無いのに、読めない写真を下書きに残した")
        XCTAssertNil(store().draft(for: "a")?.unreadablePositions)
    }

    /// 一部だけ許している人は、許した写真（写真ライブラリで見つかる id）だけを書く
    func testLimitedAccessWritesOnlyReachableIds() async {
        let first = model { $0 == "ok" ? Data([1]) : nil }
        first.keepableLibraryIds = { ids in ids.filter { $0 == "allowed" } }
        await first.loadLibraryAssets(["ok", "allowed", "hidden"])
        XCTAssertEqual(first.unreadableAssets, ["allowed", "hidden"], "前提: 2枚読めなかった")
        XCTAssertTrue(first.saveDraft())
        XCTAssertEqual(store().draft(for: "a")?.unreadableAssetIds, ["allowed"])
    }

    /// 本物の口: 許可が決まっていない（模型の PhotoKit）なら、何も残さない
    func testReachableIdsWithoutPermissionIsEmpty() {
        XCTAssertEqual(PhotoLibrary.reachableIds(["a", "b"]), [])
    }

    // MARK: - 外す

    /// 「読み込めなかった写真を外す」で、知らせと読み直しの口が消え、次に書く下書きにも入らない
    func testDropUnreadableRemovesThemFromTheDraft() async {
        _ = await savedWithUnreadableLibraryPhoto()
        let next = model { _ in nil }
        let restored = await next.restoreDraft()
        XCTAssertTrue(restored)
        await waitUntil("読み直しが終わる") { !next.isLoadingPicked && next.errorMessage != nil }
        XCTAssertTrue(next.canRetryUnreadable)

        next.dropUnreadable()
        XCTAssertTrue(next.unreadableAssets.isEmpty)
        XCTAssertFalse(next.canRetryUnreadable, "外したのに「もう一度読み込む」が残った")
        XCTAssertNil(next.errorMessage, "外したのに知らせが残った")
        XCTAssertEqual(next.items.count, 1, "読めた写真まで外れた")
        XCTAssertTrue(next.saveDraft())
        XCTAssertNil(store().draft(for: "a")?.unreadableAssetIds, "外した写真が下書きの記録に残った")
    }

    /// OS の写真選びの分も外れる（選択からも外し、読み直しの対象に戻らない）
    func testDropUnreadableFromSystemPicker() async {
        let first = model()
        first.loadPickedData = { item in item.itemIdentifier == "local" ? Data([1]) : nil }
        first.pickerItems = [PhotosPickerItem(itemIdentifier: "local"), PhotosPickerItem(itemIdentifier: "cloud")]
        await waitUntil("読み終える") { first.items.count == 1 && !first.isLoadingPicked }
        first.dropUnreadable()
        XCTAssertEqual(first.pickerItems.map(\.itemIdentifier), ["local"], "外した写真が選択に残った")
        XCTAssertFalse(first.canRetryUnreadable)
        XCTAssertFalse(first.hasOnlyUnreadable)
        XCTAssertTrue(first.saveDraft())
        XCTAssertNil(store().draft(for: "a")?.unreadableAssetIds)
    }

    // MARK: - 選んだ順

    /// 開き直して読み直した写真は、一番後ろではなく選んだ順の場所に戻る（a・b・c の b が読めなかった）
    func testReloadedPhotoReturnsToItsPlaceAfterRestore() async {
        let first = model { $0 == "b" ? nil : Data([$0 == "a" ? 1 : 3]) }
        await first.loadLibraryAssets(["a", "b", "c"])
        XCTAssertTrue(first.saveDraft())
        XCTAssertEqual(store().draft(for: "a")?.unreadablePositions, [1])

        let next = model { _ in Data([2]) }
        let restored = await next.restoreDraft()
        XCTAssertTrue(restored)
        await waitUntil("読み直した写真が並ぶ") { next.items.count == 3 && !next.isLoadingPicked }
        XCTAssertEqual(next.items.map(\.prepared.data), [Data([1]), Data([2]), Data([3])], "読み直した写真が選んだ順に戻らない")
    }

    /// 先頭と、同じ写真の後ろに続いた2枚も、選んだ順に戻る（x・a・y・z の x・y・z が読めなかった）
    func testSeveralReloadedPhotosKeepTheirOrder() async {
        let first = model { $0 == "a" ? Data([2]) : nil }
        await first.loadLibraryAssets(["x", "a", "y", "z"])
        XCTAssertTrue(first.saveDraft())
        let values: [String: UInt8] = ["x": 1, "y": 3, "z": 4]
        let next = model { values[$0].map { Data([$0]) } }
        let restored = await next.restoreDraft()
        XCTAssertTrue(restored)
        await waitUntil("読み直した写真が並ぶ") { next.items.count == 4 && !next.isLoadingPicked }
        XCTAssertEqual(next.items.map(\.prepared.data), [Data([1]), Data([2]), Data([3]), Data([4])])
    }

    /// 同じ画面で「もう一度読み込む」を押したときも、選んだ順の場所に入る
    func testRetryInTheSameScreenKeepsTheOrder() async {
        var readable = false
        let first = model { id in id == "b" && !readable ? nil : Data([id == "a" ? 1 : id == "b" ? 2 : 3]) }
        await first.loadLibraryAssets(["a", "b", "c"])
        XCTAssertEqual(first.items.count, 2)
        readable = true
        first.retryUnreadable()
        await waitUntil("読み直した写真が並ぶ") { first.items.count == 3 && !first.isLoadingPicked }
        XCTAssertEqual(first.items.map(\.prepared.data), [Data([1]), Data([2]), Data([3])])
    }

    /// 並びの場所の計算: 合わせた並びの番号と、すぐ前の写真の行き来
    func testUnreadableOrderRoundTrip() {
        let a = UUID(), b = UUID()
        let missing: [UnreadableOrder.Anchor] = [.init(after: nil), .init(after: a), .init(after: a), .init(after: b)]
        let positions = UnreadableOrder.positions(items: [a, b], missing: missing)
        XCTAssertEqual(positions, [0, 2, 3, 5])
        XCTAssertEqual(UnreadableOrder.anchors(items: [a, b], positions: positions), missing)
        // 並びの外の番号は一番後ろ
        XCTAssertEqual(UnreadableOrder.anchors(items: [a, b], positions: [99]), [.init(after: b)])
        // すぐ前の写真が外されていたら一番後ろ
        XCTAssertEqual(UnreadableOrder.insertIndex(items: [b], anchor: .init(after: a)), 1)
        XCTAssertEqual(UnreadableOrder.insertIndex(items: [b], anchor: .init(after: nil)), 0)
    }

    // MARK: - 閉じる確認

    /// 読めた写真が無く、読めなかった写真だけのときは、保存できない理由を一言そえる
    func testCloseDialogExplainsWhyOnlyUnreadableCannotBeSaved() async {
        let first = model { _ in nil }
        await first.loadLibraryAssets(["cloud"])
        XCTAssertTrue(first.hasOnlyUnreadable)
        let dialog = UploadDraftRules.closeDialog(block: first.draftSaveBlock, replacesOther: false, restored: false,
                                                  onlyUnreadable: first.hasOnlyUnreadable)
        XCTAssertFalse(dialog.canSave)
        XCTAssertTrue(dialog.message.hasPrefix(L("読み込めなかった写真は、下書きに保存できません。",
                                                 "Photos that didn't load can't be saved as a draft. ")),
                      "理由が無い: \(dialog.message)")
        // 何も選んでいないときは言わない
        let plain = UploadDraftRules.closeDialog(block: .noPhotos, replacesOther: false, restored: false)
        XCTAssertFalse(plain.message.contains(L("読み込めなかった", "didn't load")))
    }
}
