import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 投稿の細かい欄の始まり（公開範囲は前に選んだ物、カテゴリは写真から、タグはまとめて・2026-12-30）
@MainActor
final class UploadStartTests: XCTestCase {

    private var defaults = UserDefaults(suiteName: UUID().uuidString)!

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: UUID().uuidString)!
        UserDefaults.standard.removeObject(forKey: OnDeviceAI.modeKey)
    }

    private func model(owner: String? = "a", labels: [UInt8: [PhotoLabel]] = [:]) -> UploadViewModel {
        // 通信は必ず失敗する（送り始めた所までを見る）
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OfflineStub.self]
        let session = URLSession(configuration: config)
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!,
                            tokenProvider: StubTokenProvider(token: "t"), session: session)
        let model = UploadViewModel(uploads: UploadService(api: api, session: session), albums: AlbumService(api: api),
                                    photos: PhotoService(api: api), discovery: DiscoveryService(api: api))
        model.audiencePreference = UploadAudiencePreference(defaults: defaults)
        model.locationPreference = UploadLocationPreference(defaults: defaults)
        model.draftOwner = owner
        model.readPhotoLabels = { data in labels[data.first ?? 0] ?? [] }
        return model
    }

    private func photo(_ byte: UInt8 = 1, takenOn: String? = nil, exif: ExifFields? = nil) -> PendingPhoto {
        PendingPhoto(prepared: ImagePreparer.Prepared(data: Data([byte]), fileName: "p.jpg", contentType: "image/jpeg",
                                                      exif: exif, coords: nil, takenOn: takenOn))
    }

    private var remembered: UploadAudiencePreference { UploadAudiencePreference(defaults: defaults) }

    // MARK: 公開範囲

    /// 選んで投稿した範囲で、次の投稿が始まる。選んだだけ、「非公開」、選ばずに送った回は覚えない
    func testNextPostStartsWithTheChosenAudience() async {
        let first = model()
        first.startAudience()
        XCTAssertEqual(first.audience, .everyone)
        first.chooseVisibility(published: true, audience: .followers)
        XCTAssertEqual(remembered.audience(userId: "a"), .everyone, "投稿する前に覚えた")
        first.items = [photo()]
        await first.submit()

        let next = model()
        next.startAudience()
        XCTAssertEqual(next.audience, .followers)
        XCTAssertTrue(next.published)
        XCTAssertFalse(next.hasDraft, "開いただけで書きかけになる")
        XCTAssertEqual(UploadDetails.summary(published: next.published, audience: next.audience, songTitle: nil,
                                             albumTitle: nil, category: ""), Audience.followers.label)
        // 間違えて「全体に公開」を押してから「非公開」で送っても、次は広くならない
        next.chooseVisibility(published: true, audience: .everyone)
        next.chooseVisibility(published: false, audience: nil)
        next.items = [photo()]
        await next.submit()
        XCTAssertEqual(remembered.audience(userId: "a"), .followers)

        // 自分で「全体に公開」に戻して送れば、次はそこから
        let wide = model()
        wide.startAudience()
        wide.chooseVisibility(published: true, audience: .everyone)
        wide.items = [photo()]
        await wide.submit()
        XCTAssertEqual(remembered.audience(userId: "a"), .everyone)
    }

    /// 🔴 本人が選んだあと、下書きの値を戻したあとは、覚えた値で上書きしない（狭めた物を広げない）
    func testStartNeverOverridesAChoice() {
        remembered.set(.followers, userId: "a")
        let late = model(owner: nil)
        late.startAudience()
        late.chooseVisibility(published: true, audience: .closeFriends)
        late.noteSignedInUser("a")
        late.startAudience()
        XCTAssertEqual(late.audience, .closeFriends)

        let hidden = model(owner: nil)
        hidden.chooseVisibility(published: false, audience: nil)
        hidden.noteSignedInUser("a")
        hidden.startAudience()
        XCTAssertFalse(hidden.published)

        // 人が分かる前に、自分で「全体に公開」を選んでいた
        let wide = model(owner: nil)
        wide.chooseVisibility(published: true, audience: .everyone)
        wide.noteSignedInUser("a")
        wide.startAudience()
        XCTAssertEqual(wide.audience, .everyone)

        // 戻ってくるたびに呼ばれても、入れるのは一度だけ
        let again = model()
        again.startAudience()
        again.chooseVisibility(published: true, audience: .everyone)
        again.startAudience()
        XCTAssertEqual(again.audience, .everyone)
    }

    /// 旅の写真、テーマ、グループの写真から開いた投稿は「全体に公開」で始まり、そこで選んだ範囲も覚えない
    func testSpecialEntriesKeepTheirStart() async {
        remembered.set(.followers, userId: "a")
        let trip = model()
        trip.applyInitialPhotos([photo().prepared], startPrivate: false)
        let theme = model()
        theme.initialTag = "夕焼け"
        let group = model()
        group.preset(album: Album(id: "g", title: "旅", createdAt: nil, memberCount: nil, inviteToken: nil,
                                  inviteExpiresAt: nil), groupId: "g1")
        for special in [trip, theme, group] {
            special.startAudience()
            XCTAssertEqual(special.audience, .everyone)
            special.chooseVisibility(published: true, audience: .closeFriends)
            if special.items.isEmpty { special.items = [photo()] }
            await special.submit()
            XCTAssertEqual(remembered.audience(userId: "a"), .followers)
        }
    }

    /// 旅の下書きをやめて別の写真を選んだら、旅の「全体に公開」を引き継がず、前に選んだ物に戻る
    func testLeavingATripDraftReturnsToTheStart() async throws {
        remembered.set(.followers, userId: "a")
        let model = model()
        model.readLibraryAsset = { _, _ in nil }
        model.startAudience()
        let shot = LibraryShot(id: "s1", date: Date(timeIntervalSince1970: 1_700_000_000), lat: nil, lng: nil)
        let trip = LibraryTrip(id: "s1", shots: [shot], start: shot.date, end: shot.date, days: [], center: nil, timeZone: .gmt)
        let plan = TripPostPlan(trip: trip, shotIds: ["s1"], published: true, audience: .everyone)
        await model.loadTrip(plan)
        XCTAssertEqual(model.audience, .everyone, "旅の見直しで決めた範囲")
        XCTAssertFalse(model.hasDraft, "読めなかった旅の下書きだけの画面が書きかけになる")
        await model.loadLibraryAssets(["other"])
        XCTAssertNil(model.tripPlan)
        XCTAssertEqual(model.audience, .followers)
    }

    /// 人ごとに覚える。読めない値は「全体に公開」。退会で消える
    func testMemoryBelongsToOnePerson() {
        remembered.set(.closeFriends, userId: "a")
        XCTAssertEqual(remembered.audience(userId: "b"), .everyone)
        XCTAssertEqual(remembered.audience(userId: nil), .everyone)
        defaults.set("neighbors", forKey: UploadAudiencePreference.key(for: "b")!)
        XCTAssertEqual(remembered.audience(userId: "b"), .everyone)
        defaults.set(3, forKey: UploadAudiencePreference.key(for: "b")!)
        XCTAssertEqual(remembered.audience(userId: "b"), .everyone)
        remembered.set(.followers, userId: nil)

        let switched = model()
        switched.startAudience()
        XCTAssertEqual(switched.audience, .closeFriends)
        switched.noteSignedInUser("b")
        switched.startAudience()
        XCTAssertNil(switched.draftOwner)
        XCTAssertEqual(switched.audience, .closeFriends, "人が替わった画面を、黙って広くした")

        AccountLocalData.remove(userId: "a", username: nil, defaults: defaults)
        XCTAssertEqual(remembered.audience(userId: "a"), .everyone)
        XCTAssertNil(defaults.object(forKey: UploadAudiencePreference.key(for: "a")!))
    }

    // MARK: カテゴリ

    func testCategoryNeedsOneClearKind() {
        func pick(_ labels: (String, Float)...) -> String? {
            PhotoCategoryPick.category(labels.map { PhotoLabel(name: $0.0, confidence: $0.1) })
        }
        XCTAssertEqual(pick(("outdoor", 0.95), ("mountain", 0.8), ("sky", 0.7)), "風景")
        XCTAssertNil(pick(("mountain", 0.5)), "自信が無い")
        XCTAssertNil(pick(("castle", 0.9), ("people", 0.4)), "城と人のどちらか決められない")
        XCTAssertNil(pick(("outdoor", 0.95)))
        for category in Set(PhotoCategoryPick.categories.values) { XCTAssertTrue(CategoryChoices.all.contains(category)) }
    }

    /// 全部の写真が同じ種類のときだけ入れる。違う写真を足したら外す。本人が外したら入れ直さない
    func testCategoryFollowsThePhotosUntilTouched() async {
        let castle = [PhotoLabel(name: "castle", confidence: 0.9)], food = [PhotoLabel(name: "food", confidence: 0.9)]
        let model = model(labels: [1: castle, 2: food])
        model.items = [photo(1), photo(1)]
        await model.fillCategory()
        XCTAssertEqual(model.category, "建築")
        model.items.append(photo(2))
        await model.fillCategory()
        XCTAssertEqual(model.category, "")
        model.items.removeLast()
        await model.fillCategory()
        XCTAssertEqual(model.category, "建築")
        // 写真を外したあとに残っていても、本人が書いた物ではない
        let kept = model.items
        model.items = []
        XCTAssertFalse(model.hasDraft)
        model.items = kept
        // カテゴリの札をもう一度押して外す
        model.chooseCategory(CategoryChoices.toggle(current: model.category, choice: "建築"))
        await model.fillCategory()
        XCTAssertEqual(model.category, "")
    }

    func testCategoryKeepsWhatThePersonChose() async {
        let model = model(labels: [1: [PhotoLabel(name: "castle", confidence: 0.9)]])
        model.chooseCategory("街")
        model.items = [photo(1)]
        await model.fillCategory()
        XCTAssertEqual(model.category, "街")
    }

    /// 題の候補とカテゴリが同時に頼んでも、写真を読むのは1枚1回。違うと分かった所でやめる
    func testEachPhotoIsReadOnce() async {
        let model = model()
        let reads = ReadLog()
        model.readPhotoLabels = { data in
            await reads.add(data.first ?? 0)
            try? await Task.sleep(nanoseconds: 20_000_000)
            return [PhotoLabel(name: data.first == 1 ? "castle" : "food", confidence: 0.9)]
        }
        model.items = [photo(1), photo(2), photo(3), photo(4)]
        let title = Task { _ = await model.photoReading(for: model.items[0]) }
        let category = Task { await model.fillCategory() }
        await title.value
        await category.value
        let log = await reads.bytes
        XCTAssertEqual(log, [1, 2])
        XCTAssertEqual(model.category, "")
    }

    // MARK: タグ

    func testTagIdeasComeFromFacts() {
        var input = PostSuggest.Input(place: "日吉大社", takenOn: "2026-11-20", takenHour: 8, labels: ["autumn_leaves", "sky"])
        XCTAssertEqual(PostTagIdeas.tags(input), ["秋", "紅葉", "朝"])
        input.latitude = -33
        XCTAssertEqual(PostTagIdeas.tags(input).first, "春")
        XCTAssertEqual(PostTagIdeas.tags(.init(place: "伏見稲荷神社, 京都市", takenHour: 17, labels: ["sunset_sunrise"])),
                       ["夕焼け", "神社"])
        XCTAssertEqual(PostTagIdeas.tags(.init(place: "金沢市")), [])
    }

    /// 押すと全部付き、もう一度押すと全部外れる。自分で付けた別のタグは残る
    func testAllTagsInOnePress() {
        let ideas = ["秋", "紅葉", "朝"]
        let added = TagInput.toggleAll("京都, 秋, さ", tags: ideas)
        XCTAssertEqual(TagInput.parse(added), ["京都", "秋", "紅葉", "朝"])
        XCTAssertEqual(TagInput.parse(TagInput.toggleAll(added, tags: ideas)), ["京都"])
        XCTAssertEqual(PostTagIdeas.allTitle(count: 3, added: false), L("3つとも付ける", "Add all 3"))
    }

    /// タグは写真全部に付くので、朝から夜まで撮った投稿に「朝」を勧めない
    func testTimeTagMustFitEveryPhoto() async {
        UserDefaults.standard.set("off", forKey: OnDeviceAI.modeKey)
        defer { UserDefaults.standard.removeObject(forKey: OnDeviceAI.modeKey) }
        let model = model()
        let morning = photo(1, takenOn: "2026-11-03", exif: ExifFields(dateTimeOriginal: "2026:11:03 07:10:00"))
        model.items = [morning]
        await model.loadPostSuggestion(for: morning.id)
        XCTAssertEqual(model.suggestedTags, ["秋", "朝"])
        XCTAssertFalse(model.suggestedTagsFromAI)
        XCTAssertEqual(model.tagsText, "", "押す前に入れた")
        model.items.append(photo(2, takenOn: "2026-11-03", exif: ExifFields(dateTimeOriginal: "2026:11:03 20:10:00")))
        XCTAssertEqual(model.suggestedTags, ["秋"])
    }
}

private actor ReadLog {
    var bytes: [UInt8] = []
    func add(_ byte: UInt8) { bytes.append(byte) }
}

private final class OfflineStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}
