import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 投稿の画面の題・説明・タグの候補（札 #622・2026-11-15）を、画面の持ち主（`UploadViewModel`）で見る。
/// AI は呼ばない（`runPostSuggest` を差し替える）
@MainActor
final class UploadPostSuggestTests: XCTestCase {

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: OnDeviceAI.modeKey)
        super.tearDown()
    }

    private func pending(location: String = "", takenOn: String? = nil, exif: ExifFields? = nil) -> PendingPhoto {
        var photo = PendingPhoto(prepared: ImagePreparer.Prepared(
            data: Data([0xff]), fileName: "photo.jpg", contentType: "image/jpeg",
            exif: exif, coords: nil, takenOn: takenOn))
        photo.location = location
        return photo
    }

    private func model() -> UploadViewModel {
        let session = URLSession(configuration: .ephemeral)
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!,
                            tokenProvider: StubTokenProvider(token: "t"), session: session)
        return UploadViewModel(uploads: UploadService(api: api, session: session), albums: AlbumService(api: api),
                               photos: PhotoService(api: api), discovery: DiscoveryService(api: api))
    }

    /// 候補は札に出すだけで、欄（題・説明・タグ）は書き換えない
    func testSuggestionsNeverWriteFields() async {
        UserDefaults.standard.set("sample", forKey: OnDeviceAI.modeKey)
        let model = model()
        let photo = pending(location: "兼六園", takenOn: "2026-11-03")
        model.items = [photo]
        await model.loadPostSuggestion(for: photo.id)

        XCTAssertEqual(model.items[0].title, "")
        XCTAssertEqual(model.items[0].caption, "")
        XCTAssertEqual(model.tagsText, "")
        XCTAssertEqual(model.titleSuggestions(for: model.items[0]), PostSuggest.sample.titles)
        XCTAssertEqual(model.captionSuggestion(for: model.items[0]), PostSuggest.sample.caption)
        XCTAssertEqual(model.suggestedTags, PostSuggest.sample.tags)
    }

    /// 打った題・説明の上には候補を出さない
    func testTypedFieldsHideCandidates() async {
        UserDefaults.standard.set("sample", forKey: OnDeviceAI.modeKey)
        let model = model()
        let photo = pending(location: "兼六園")
        model.items = [photo]
        await model.loadPostSuggestion(for: photo.id)
        model.items[0].title = "自分の題"
        model.items[0].caption = "自分の説明"
        XCTAssertEqual(model.titleSuggestions(for: model.items[0]), [])
        XCTAssertNil(model.captionSuggestion(for: model.items[0]))
    }

    /// 端末の AI が使えない機種・OS では、AI を呼ばない。説明の候補は出さない。
    /// 題とタグの候補は決まった型で作る（`PostTitleIdeas`、`PostTagIdeas`）が、材料が撮影地だけなら作れないので出さない
    func testUnavailableDeviceNeverCallsAI() async {
        UserDefaults.standard.set("off", forKey: OnDeviceAI.modeKey)
        let model = model()
        let calls = Counter()
        model.runPostSuggest = { _, _ in await calls.bump(); return PostSuggest.sample }
        let photo = pending(location: "兼六園")
        model.items = [photo]
        await model.loadPostSuggestion(for: photo.id)
        let count = await calls.value
        XCTAssertEqual(count, 0, "使えない機種で AI を呼んだ")
        XCTAssertEqual(model.titleSuggestions(for: photo), [])
        XCTAssertNil(model.captionSuggestion(for: photo))
        XCTAssertEqual(model.suggestedTags, [])
    }

    /// 🔴 AI の使えない機種の題の候補（案4）: 撮った時刻と日と場所から決まった文の型で作る。
    /// AI の候補と見分ける印が立ち、回数の上限には数えない（費用0）
    func testUnavailableDeviceOffersTemplateTitles() async {
        UserDefaults.standard.set("off", forKey: OnDeviceAI.modeKey)
        let model = model()
        let usedBefore = model.postSuggestQuota.usedToday
        let photo = pending(location: "兼六園, 石川県金沢市", takenOn: "2026-11-03",
                            exif: ExifFields(dateTimeOriginal: "2026:11:03 16:42:10"))
        model.items = [photo]
        XCTAssertNotNil(model.postSuggestKey(for: photo), "使えない機種でも題の候補を作る仕組みは動く")
        await model.loadPostSuggestion(for: photo.id)
        XCTAssertEqual(model.titleSuggestions(for: model.items[0]), ["夕方の兼六園", "秋の兼六園"])
        XCTAssertTrue(model.titleSuggestionsFromTemplate(for: model.items[0]))
        XCTAssertNil(model.captionSuggestion(for: model.items[0]), "型では説明を作らない")
        XCTAssertEqual(model.suggestedTags, ["秋"], "夕方はタグの選択肢に無い")
        XCTAssertNil(model.postSuggestLimitLine(for: model.items[0]))
        XCTAssertEqual(model.postSuggestQuota.usedToday, usedBefore, "型の候補を AI の回数に数えた")
    }

    /// 材料（撮影地）が同じなら作り直さない。変われば作り直す
    func testRegeneratesOnlyWhenMaterialChanges() async {
        UserDefaults.standard.set("sample", forKey: OnDeviceAI.modeKey)
        let model = model()
        let calls = Counter()
        model.runPostSuggest = { input, _ in
            await calls.bump()
            return PostSuggest.Result(titles: ["\(input.place)の朝"], caption: nil, tags: ["朝", "金沢"])
        }
        let photo = pending(location: "兼六園", takenOn: "2026-11-03",
                            exif: ExifFields(dateTimeOriginal: "2026:11:03 07:10:00"))
        model.items = [photo]
        await model.loadPostSuggestion(for: photo.id)
        await model.loadPostSuggestion(for: photo.id)
        var count = await calls.value
        XCTAssertEqual(count, 1)
        XCTAssertEqual(model.postSuggestInput(for: model.items[0]).takenHour, 7, "撮った時を材料に入れる")
        model.items[0].location = "金沢城"
        await model.loadPostSuggestion(for: photo.id)
        count = await calls.value
        XCTAssertEqual(count, 2)
        XCTAssertEqual(model.titleSuggestions(for: model.items[0]), ["金沢城の朝"])
        XCTAssertEqual(model.suggestedTags, ["朝"], "選択肢に無いタグ（金沢）は札に出さない")
    }

    /// 結んだ観光スポットの名前を材料に入れる
    func testPickedSpotIsMaterial() async {
        UserDefaults.standard.set("sample", forKey: OnDeviceAI.modeKey)
        let model = model()
        var photo = pending(location: "兼六園, 石川")
        photo.pickedSpot = UploadSpotTarget(spotId: "kenrokuen", name: "兼六園", coords: nil)
        model.items = [photo]
        XCTAssertEqual(model.postSuggestInput(for: photo).spotName, "兼六園")
    }

    /// 季節を決める緯度: 結んだ観光スポット、選んだ地名の順。どちらも無ければ分からない
    func testLatitudeComesFromTheNamedPlace() {
        let model = model()
        var photo = pending(location: "シドニー")
        XCTAssertNil(model.postSuggestInput(for: photo).latitude)
        photo.pickedCoords = Photo.Coords(lat: 35, lng: 135)
        XCTAssertEqual(model.postSuggestInput(for: photo).latitude, 35)
        photo.pickedSpot = UploadSpotTarget(spotId: "sydney", name: "シドニー", coords: Photo.Coords(lat: -33.9, lng: 151))
        XCTAssertEqual(model.postSuggestInput(for: photo).latitude, -33.9)
    }

    /// 候補の札が出た・消えたときに打っている欄へ送るか（#607 と同じ。下の札だけなら送らない）
    func testScrollOnlyWhenCandidatesAboveFocusedFieldChange() async {
        let a = UUID(), b = UUID()
        let before = UploadDetails.suggestLayoutRows(id: a, titles: 0, caption: false)
            + UploadDetails.suggestLayoutRows(id: b, titles: 0, caption: false)
        let titlesAppear = UploadDetails.suggestLayoutRows(id: a, titles: 3, caption: false)
            + UploadDetails.suggestLayoutRows(id: b, titles: 0, caption: false)
        XCTAssertFalse(UploadDetails.suggestMovesFocusedField(old: before, new: titlesAppear, focused: .title(a)),
                       "題を打っている写真の題の候補は題の欄より下（送らない）")
        XCTAssertTrue(UploadDetails.suggestMovesFocusedField(old: before, new: titlesAppear, focused: .caption(a)),
                      "説明を打っている写真の題の候補は説明の欄より上（送る）")
        XCTAssertTrue(UploadDetails.suggestMovesFocusedField(old: before, new: titlesAppear, focused: .title(b)),
                      "前の写真の候補は次の写真の欄より上（送る）")
        let captionAppears = UploadDetails.suggestLayoutRows(id: a, titles: 0, caption: true)
            + UploadDetails.suggestLayoutRows(id: b, titles: 0, caption: false)
        XCTAssertFalse(UploadDetails.suggestMovesFocusedField(old: before, new: captionAppears, focused: .caption(a)))
        XCTAssertFalse(UploadDetails.suggestMovesFocusedField(old: before, new: before, focused: .caption(b)))
    }
}

private actor Counter {
    private(set) var value = 0
    func bump() { value += 1 }
}
