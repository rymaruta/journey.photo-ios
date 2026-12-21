import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// まとめて出した投稿を、まとめて直す・まとめて消す（2026-12-21・`EditPhotoChanges.jobs`・`PostBatch`）
final class EditPostTests: XCTestCase {

    private func photo(_ id: String, _ extra: String = "") throws -> Photo {
        try JSONDecoder.api.decode(Photo.self, from: Data(
            "{\"id\":\"\(id)\",\"src\":\"/uploads/\(id).jpg\",\"userId\":\"me\",\"groupId\":\"g\"\(extra)}".utf8))
    }

    private func jobs(_ opened: Photo, _ others: [Photo],
                      _ change: (inout EditPhotoChanges.Fields) -> Void) -> [EditPhotoChanges.Job] {
        var fields = EditPhotoChanges.Fields(opening: opened)
        change(&fields)
        return EditPhotoChanges.jobs(photo: opened, openedAudience: EditPhotoChanges.openedAudience(opened),
                                     fields: fields, others: others, spots: [])
    }

    private func keys(_ patch: PhotoPatch) throws -> Set<String> {
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(patch)) as? [String: Any])
        return Set(object.keys)
    }

    // MARK: - 直す

    /// 何も変えていなければ、ほかの写真にも送らない
    func testNothingChangedSendsNothing() throws {
        let opened = try photo("a", #","title":"題""#)
        XCTAssertTrue(jobs(opened, [try photo("b", #","title":"違う題""#)]) { _ in }.isEmpty)
    }

    /// 変えた項目だけが全部の写真に入る。開いた写真が先頭
    func testOnlyTheChangedFieldGoesToEveryPhoto() throws {
        let opened = try photo("a", #","title":"題","tags":["海"]"#)
        let sent = jobs(opened, [try photo("b", #","title":"題","tags":["山"]"#), try photo("c", #","title":"題""#)]) {
            $0.title = "新しい題"
        }
        XCTAssertEqual(sent.map(\.photo.id), ["a", "b", "c"])
        for job in sent { XCTAssertEqual(try keys(job.patch), ["title"], "触っていない項目まで送っている") }
        XCTAssertEqual(sent[1].patch.title, .plain("新しい題"))
    }

    /// もう同じ題の写真には送らない（空の本文はサーバーが 400 で断る）
    func testPhotosAlreadyAtTheNewValueAreSkipped() throws {
        let opened = try photo("a", #","title":"海""#)
        let sent = jobs(opened, [try photo("b", #","title":"山""#), try photo("c")]) { $0.title = "山" }
        XCTAssertEqual(sent.map(\.photo.id), ["a", "c"])
    }

    /// 🔴 タグ・カテゴリは、元の値が全部同じときだけほかの写真にも入れる（1枚に足したら、ほかの写真のタグが消えない）
    func testTagsAndCategoryStayOnThisPhotoWhenTheyDiffer() throws {
        let opened = try photo("a", #","tags":["海"],"category":"風景""#)
        let change: (inout EditPhotoChanges.Fields) -> Void = {
            $0.tagsText = "海, 夕日"
            $0.category = "自然"
        }
        let same = jobs(opened, [try photo("b", #","tags":["海"],"category":"風景""#)], change)
        XCTAssertEqual(same.map(\.patch.tags), [["海", "夕日"], ["海", "夕日"]])
        XCTAssertEqual(same.map(\.patch.category), ["自然", "自然"])
        let differ = jobs(opened, [try photo("b", #","tags":["海"],"category":"風景""#), try photo("c", #","tags":["猫"]"#)], change)
        XCTAssertEqual(differ.map(\.photo.id), ["a"])
    }

    /// 英語の題を持つ写真は、英語を残して日本語だけ替える
    func testEachPhotoKeepsItsOwnEnglishTitle() throws {
        let opened = try photo("a", #","title":"題""#)
        let other = try photo("b", #","title":{"ja":"題","en":"Title"}"#)
        let sent = jobs(opened, [other]) { $0.title = "新しい題" }
        XCTAssertEqual(sent.last?.patch.title, .texts(["ja": "新しい題", "en": "Title"]))
    }

    /// 撮影地が全部同じなら撮影地も入れる。座標を残すかはその写真ごと（書き換えたので消す）
    func testPlaceGoesToEveryPhotoWhenAllShareIt() throws {
        let opened = try photo("a", #","location":"京都","coords":{"lat":35.0,"lng":135.7}"#)
        let sent = jobs(opened, [try photo("b", #","location":"京都 ","coords":{"lat":35.1,"lng":135.8}"#)]) {
            $0.location = "奈良"
        }
        XCTAssertEqual(sent.map(\.patch.location), ["奈良", "奈良"])
        XCTAssertEqual(sent.map(\.patch.clearCoords), [true, true])
    }

    /// 🔴 1枚でも撮影地が違えば、撮影地はこの1枚だけ（ほかの項目は全部に入る）
    func testPlaceStaysOnThisPhotoWhenPlacesDiffer() throws {
        let opened = try photo("a", #","location":"京都","title":"旅""#)
        let others = [try photo("b", #","location":"京都","title":"旅""#), try photo("c", #","location":"大阪","title":"旅""#)]
        XCTAssertFalse(EditPhotoChanges.shared(opened, others: others).place)
        let sent = jobs(opened, others) {
            $0.location = "奈良"
            $0.pickedCoords = Photo.Coords(lat: 34.7, lng: 135.8)
            $0.title = "秋の旅"
        }
        XCTAssertEqual(try keys(sent[0].patch), ["title", "location", "coords"])
        XCTAssertEqual(try keys(sent[1].patch), ["title"])
        XCTAssertEqual(try keys(sent[2].patch), ["title"], "別の場所の写真の撮影地を書き換えている")
        // 撮影地だけを変えた回は、ほかの写真に送るものが無い
        XCTAssertEqual(jobs(opened, others) { $0.location = "奈良" }.map(\.photo.id), ["a"])
    }

    /// 撮影日と「この写真を見て撮影」は写真ごと
    func testDateAndInspirationStayOnThisPhoto() throws {
        let opened = try photo("a", #","date":"2026-10-01","inspiredBy":"x""#)
        let sent = jobs(opened, [try photo("b", #","date":"2026-10-01","inspiredBy":"x""#)]) {
            $0.date = "2026-10-02"
            $0.removeInspired = true
        }
        XCTAssertEqual(sent.map(\.photo.id), ["a"])
    }

    /// 曲はあとから付ける・替える・外すができ、全部の写真に入る。外すは `"song": null`
    func testSongIsAddedChangedAndRemoved() throws {
        let song = Photo.Song(title: "海", artist: "A", artwork: nil, previewUrl: "https://x/a.m4a", trackUrl: nil)
        let other = Photo.Song(title: "山", artist: nil, artwork: nil, previewUrl: "https://x/b.m4a", trackUrl: nil)
        let songJSON = #","song":{"title":"海","artist":"A","previewUrl":"https://x/a.m4a"}"#
        let bare = try photo("a")
        let withSong = try photo("b", songJSON)
        XCTAssertEqual(withSong.song, song, "前提")

        XCTAssertTrue(jobs(withSong, []) { _ in }.isEmpty, "触っていない曲を送っている")
        // 付ける
        XCTAssertEqual(jobs(bare, [try photo("c")]) { $0.song = song }.map(\.patch.song), [song, song])
        // 写真ごとに曲が違うなら、この1枚だけ
        XCTAssertEqual(jobs(bare, [withSong, try photo("c")]) { $0.song = song }.map(\.photo.id), ["a"])
        // 替える
        XCTAssertEqual(jobs(withSong, [try photo("d", songJSON)]) { $0.song = other }.map(\.patch.song), [other, other])
        // 外す
        let removed = jobs(withSong, [try photo("d", songJSON)]) { $0.song = nil }
        XCTAssertEqual(removed.map(\.photo.id), ["b", "d"])
        for job in removed {
            XCTAssertFalse(job.patch.isEmpty)
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(job.patch)) as? [String: Any])
            XCTAssertEqual(Set(body.keys), ["song"])
            XCTAssertTrue(body["song"] is NSNull, "外すのに null を送っていない")
        }
    }

    /// 公開と公開範囲は、元の設定が全部同じときだけほかの写真にも入れる
    func testVisibilityGoesToEveryPhotoWhenAllShareIt() throws {
        let opened = try photo("a", #","published":true"#)
        let others = [try photo("b"), try photo("c", #","published":true"#)]
        let hidden = jobs(opened, others) { $0.published = false }
        XCTAssertEqual(hidden.map(\.patch.published), [false, false, false])
        XCTAssertTrue(hidden.allSatisfy { $0.patch.audience == nil })
        let narrowed = jobs(opened, others) { $0.audience = .followers }
        XCTAssertEqual(narrowed.map(\.patch.audience), Array(repeating: Audience.followers.patchValue, count: 3))
        XCTAssertTrue(narrowed.allSatisfy { $0.patch.published == nil }, "公開範囲だけ変えたのに、公開を送っている")
        // 題だけの保存で、公開を触らない
        XCTAssertNil(jobs(opened, others) { $0.title = "題" }[1].patch.published)
    }

    /// 🔴 非公開の1枚を公開しても、ほかの非公開の写真は公開しない。知らない公開範囲の写真も触らない
    func testPublishingOnePhotoKeepsTheOthersPrivate() throws {
        let opened = try photo("a", #","published":false"#)
        let mixed = [try photo("b", #","published":true"#), try photo("c", #","published":false"#)]
        XCTAssertEqual(jobs(opened, mixed) { $0.published = true }.map(\.photo.id), ["a"])
        let open = try photo("a", #","published":true"#)
        let unknown = [try photo("d", #","published":true,"audience":"future""#)]
        XCTAssertEqual(jobs(open, unknown) { $0.audience = .followers }.map(\.photo.id), ["a"])
    }

    /// 撮影地がどれも空の投稿: 撮った位置が近ければ一緒に入れる。遠い・分からないならこの1枚だけ
    func testEmptyPlacesAreSharedOnlyWhenTakenNearby() throws {
        let opened = try photo("a", #","coords":{"lat":35.0,"lng":135.7}"#)
        let near = try photo("b", #","coords":{"lat":35.01,"lng":135.71}"#)
        let far = try photo("c", #","coords":{"lat":34.7,"lng":135.5}"#)
        let place: (inout EditPhotoChanges.Fields) -> Void = { $0.location = "京都" }
        XCTAssertEqual(jobs(opened, [near], place).map(\.patch.location), ["京都", "京都"])
        XCTAssertEqual(jobs(opened, [near, far], place).map(\.photo.id), ["a"])
        XCTAssertEqual(jobs(opened, [try photo("d")], place).map(\.photo.id), ["a"])
    }

    /// 題と説明が全部同じなら入れて始める。書き分けた投稿は切って始める
    func testSwitchStartsOffForPhotosWrittenSeparately() throws {
        let opened = try photo("a", #","title":"題","description":"文""#)
        XCTAssertTrue(EditPhotoChanges.startsApplyingToPost(opened, others: [try photo("b", #","title":"題","description":"文""#)]))
        XCTAssertFalse(EditPhotoChanges.startsApplyingToPost(opened, others: [try photo("b", #","title":"別","description":"文""#)]))
        XCTAssertFalse(EditPhotoChanges.startsApplyingToPost(opened, others: [try photo("b", #","title":"題""#)]))
    }

    func testSwitchWording() {
        XCTAssertEqual(EditPhotoChanges.applyTitle(count: 5), "この投稿の5枚すべてに反映")
        XCTAssertEqual(EditPhotoChanges.applyDetail(on: true, shared: .init()),
                       "変えた項目だけ、ほかの写真にも入ります。撮影日は、この写真だけに入ります。")
        XCTAssertEqual(EditPhotoChanges.applyDetail(on: true, shared: .init(place: false, visibility: false)),
                       "変えた項目だけ、ほかの写真にも入ります。撮影地、公開の設定、撮影日は、この写真だけに入ります。")
        XCTAssertEqual(EditPhotoChanges.applyDetail(on: false, shared: .init()), "この写真だけを直します。")
    }

    /// 索引を待つのは、直す写真のどれか1枚でも要るとき
    func testWaitsForTheSpotIndexWhenAnyPhotoNeedsIt() throws {
        let opened = try photo("a", #","location":"高屋神社""#)
        let other = try photo("b", #","location":"高屋神社","coords":{"lat":34.1,"lng":133.6}"#)
        var fields = EditPhotoChanges.Fields(opening: opened)
        fields.location = "高屋神社, 香川"
        XCTAssertFalse(EditPhotoChanges.needsIndexBeforeSave(photo: opened, fields: fields, others: []))
        XCTAssertTrue(EditPhotoChanges.needsIndexBeforeSave(photo: opened, fields: fields, others: [other]))
    }

    // MARK: - 順に送る

    private struct Broken: Error {}

    /// 途中で失敗したら次へ進まず、残り（失敗した1枚から）を返す。続きは残りだけ
    @MainActor
    func testStopsAtTheFirstFailureAndResumesWithTheRest() async {
        var sent: [String] = []
        let outcome = await PostBatch.run(["a", "b", "c", "d"]) { id in
            sent.append(id)
            if id == "c" { throw Broken() }
        }
        XCTAssertEqual(sent, ["a", "b", "c"], "失敗したあとも送っている")
        XCTAssertEqual(outcome.done, ["a", "b"])
        XCTAssertEqual(outcome.left, ["c", "d"])
        XCTAssertNotNil(outcome.error)
        let rest = await PostBatch.run(outcome.left) { _ in }
        XCTAssertEqual(rest.done, ["c", "d"])
        XCTAssertTrue(rest.left.isEmpty)
        XCTAssertNil(rest.error)
    }

    // MARK: - 消す

    /// いま見ている1枚は最後（途中で止まっても、もう無い写真の画面に残さない）
    func testCurrentPhotoIsDeletedLast() throws {
        let post = [try photo("a"), try photo("b"), try photo("c")]
        XCTAssertEqual(PostBatch.deletionOrder(current: "a", in: post), ["b", "c", "a"])
        XCTAssertEqual(PostBatch.deletionOrder(current: "c", in: post), ["a", "b", "c"])
    }

    func testDeleteWordingSaysHowManyAndHowManyArePrivate() throws {
        let shown = [try photo("a"), try photo("b")]
        XCTAssertEqual(PostBatch.deletePostMessage(shown), "この投稿には2枚あります。元に戻せません。画像そのものも消えます。")
        XCTAssertEqual(PostBatch.deletePostMessage(shown + [try photo("c", #","published":false"#)]),
                       "この投稿には3枚あります。そのうち1枚は非公開です。元に戻せません。画像そのものも消えます。")
        // 全部が非公開なら、分けて言わない
        XCTAssertEqual(PostBatch.deletePostMessage([try photo("c", #","published":false"#), try photo("d", #","published":false"#)]),
                       "この投稿には2枚あります。元に戻せません。画像そのものも消えます。")
        XCTAssertEqual(PostBatch.deleteAll(5), "5枚とも削除")
        XCTAssertEqual(PostBatch.editStoppedTitle(done: 3, total: 5), "5枚のうち3枚を直しました")
        XCTAssertEqual(PostBatch.deleteStoppedMessage(left: 2, reason: "通信できません"), "残りの2枚はまだ残っています。\n通信できません")
    }

    /// 詳細の「N 枚とも削除」: 順に消し、消している間に押しても重ねて送らない
    @MainActor
    func testDetailDeletesEveryPhotoOnce() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        StubProtocol.reset()
        StubProtocol.respondInOrder([(200, "{}"), (404, #"{"error":"写真が見つかりません"}"#), (500, "{}")])
        // 1枚目だけ止める（守りが外れて2本目が通信しに来ても、止めずに通して落とす）
        let gate = Gate(holds: 1)
        let gates = PathGates(["DELETE /photos/b": gate])
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!,
                            tokenProvider: StubTokenProvider(token: "t"), session: URLSession(configuration: config),
                            beforeRequest: { @Sendable (request: URLRequest) async in await gates.wait(for: request) })
        let photos = PhotoService(api: api)
        let model = PhotoDetailViewModel(photoId: "a", social: SocialService(api: api))
        let first = Task { await model.deletePhotos(["b", "c", "d", "a"], photos: photos) }
        await gate.untilWaiting()
        XCTAssertEqual(model.deletingPhotoIds, ["a", "b", "c", "d"])
        let second = await model.deletePhotos(["c", "a"], photos: photos)
        XCTAssertNil(second, "消している最中に重ねて送っている")
        await gate.open()
        let outcome = await first.value
        // 404（もう無い）は消せたのと同じ。500 で止まり、残りはそのまま
        XCTAssertEqual(outcome?.done, ["b", "c"])
        XCTAssertEqual(outcome?.left, ["d", "a"])
        XCTAssertTrue(model.deletingPhotoIds.isEmpty)
        XCTAssertEqual(StubProtocol.requests.filter { $0.hasPrefix("DELETE ") }.count, 3)
    }
}
