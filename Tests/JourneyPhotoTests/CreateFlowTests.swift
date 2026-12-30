import XCTest
import PhotosUI
import SwiftUI
@testable import JourneyPhoto

/// 「投稿」を押したらすぐ写真の一覧（2026-11-18 owner 採用・案 B1「投稿の入口」）。
///
/// 選ぶシート（#187）と、0.9 秒待ってから開く OS の写真選びをやめ、1.1.96 でストーリーに作った一覧を
/// 投稿とストーリーで共通にした。下の「投稿 | ストーリー」と、左右に払う切り替え
final class CreateFlowTests: XCTestCase {

    private static let root = AppSources.repoRoot

    // MARK: - 押す回数

    /// 写真1枚の投稿は 6 → 4（B2 の裏で送ると合わせて 3）。数は配線から数える
    func testTapCountToPostOnePhoto() throws {
        XCTAssertEqual(CreateFlowRules.tapsBefore, 6)
        XCTAssertEqual(CreateFlowRules.tapsWithLibrary, 4)
        XCTAssertEqual(CreateFlowRules.tapsWithBackgroundSend, 3)
        // 1回目: 下の「投稿」で、すぐ一覧（選ぶシートを挟まない）
        let root = try AppSources.text("Sources/JourneyPhoto/App/RootView.swift")
        XCTAssertTrue(root.contains("""
            if tab == .post {
                select(previous == .post ? .home : previous, at: "post.revert")
                openCreateFlow(.post)
            }
"""), "下の「投稿」で一覧を開いていない")
        XCTAssertFalse(root.contains("PostSheet("), "選ぶシートが残っている")
        // 2回目: マスを押すとそのまま欄の段へ（「次へ」を挟まない）
        XCTAssertEqual(StoryLibraryRules.tapAction(selecting: false, isMarked: false, markedCount: 0, loading: false,
                                                   limit: UploadViewModel.maxSelection), .open)
        let upload = try AppSources.text("Sources/JourneyPhoto/Features/Upload/UploadView.swift")
        let tap = try XCTUnwrap(upload.range(of: "private func tapLibraryItem("))
        XCTAssertTrue(upload[tap.lowerBound...].prefix(900).contains("await model.loadLibraryAssets([item.id])"),
                      "マスを押しても読み込まない")
        // 0.9 秒待って OS の写真選びを開く道は無い
        XCTAssertFalse(upload.contains("autoOpenDelay"))
        // 許可が無い段（埋め込みの写真選び）では「選択」を出さない（run 1465 の絵で押しても何も起きない「選択」が出ていた）
        XCTAssertTrue(upload.contains("onToggleSelect: libraryGridShown ? {"), "許可が無い段にも「選択」を出している")
    }

    // MARK: - 切り替え

    /// 左へ払うとストーリー、右へ払うと投稿。縦の送り・短い動きでは替えない
    func testSwipeSwitchesOnlyOnAClearHorizontalMove() {
        XCTAssertEqual(CreateFlowRules.swiped(from: .post, dx: -60, dy: 5), .story)
        XCTAssertEqual(CreateFlowRules.swiped(from: .story, dx: 60, dy: -5), .post)
        XCTAssertNil(CreateFlowRules.swiped(from: .post, dx: 60, dy: 0), "同じ向きに替えた")
        XCTAssertNil(CreateFlowRules.swiped(from: .story, dx: -80, dy: 0), "同じ向きに替えた")
        XCTAssertNil(CreateFlowRules.swiped(from: .post, dx: -30, dy: 0), "短い動きで替えた")
        XCTAssertNil(CreateFlowRules.swiped(from: .post, dx: -60, dy: 120), "縦の送りを奪った")
        XCTAssertEqual(CreateFlowRules.swipeDistance, 40, "模型の 40pt と違う")
    }

    /// 一覧の上のチップの行で始まった指は払いに数えない（チップを横に送っただけで投稿とストーリーが替わらない）
    func testSwipeStartingOnTheChipsDoesNotSwitch() throws {
        XCTAssertNil(CreateFlowRules.swiped(from: .post, dx: -80, dy: 0, startsInChips: true), "チップの行の送りで替わった")
        XCTAssertEqual(CreateFlowRules.swiped(from: .post, dx: -80, dy: 0, startsInChips: false), .story)
        let parts = try AppSources.text("Sources/JourneyPhoto/Features/Common/LibraryPickParts.swift")
        XCTAssertTrue(parts.contains("startsInChips: flow.chipsFrame?.contains(value.startLocation) ?? false"))
        XCTAssertTrue(parts.contains("DragGesture(minimumDistance: 20, coordinateSpace: .global)"), "指の位置とチップの場所の座標がそろっていない")
        XCTAssertTrue(parts.contains(".onAppear { createFlow?.noteChipsFrame(geometry.frame(in: .global)) }"))
    }

    /// 一覧の段の題（SF 600 17）と格子（4列・正方形）は、owner が採った模型どおり。板とずれることを書いておく
    func testMockupDecisionsAreNoted() throws {
        let rules = try AppSources.text("Sources/JourneyPhoto/Core/Text/StoryLibraryRules.swift")
        XCTAssertEqual(rules.components(separatedBy: "2026-11-18 判断（owner 採用の模型 B1 どおり）").count - 1, 2)
        let parts = try AppSources.text("Sources/JourneyPhoto/Features/Common/LibraryPickParts.swift")
        XCTAssertTrue(parts.contains("2026-11-18 判断（owner 採用の模型 B1 どおり）: 題は SF 600 17"))
    }

    /// 切り替えは一覧を見ている間だけ（欄を書く・作る段で払っても書きかけを失わない）
    @MainActor
    func testSwitcherOnlyWhileTheLibraryIsShown() async throws {
        let flow = CreateFlow(mode: .post)
        XCTAssertTrue(flow.canSwitch)
        flow.noteLibrary(false, from: .post)
        XCTAssertFalse(flow.canSwitch)
        flow.switchMode(to: .story)
        XCTAssertEqual(flow.mode, .post, "欄を書いている段でも替わる")
        // 中の画面が一覧を離れたら知らせる（投稿は欄の段・ストーリーは作る段）
        let upload = try AppSources.text("Sources/JourneyPhoto/Features/Upload/UploadView.swift")
        XCTAssertTrue(upload.contains(".onChange(of: libraryShownForFlow) { _, shown in createFlow?.noteLibrary(shown, from: .post) }"))
        let story = try AppSources.text("Sources/JourneyPhoto/Features/Stories/StoryComposerView.swift")
        XCTAssertTrue(story.contains(".onDisappear { createFlow?.noteLibrary(false, from: .story) }"))
    }

    /// 写真を選んでいる間は切り替えを出さない（替えると印が全部消える）
    func testSwitcherHidesWhilePicking() {
        XCTAssertFalse(CreateFlowRules.showsSwitcher(libraryShown: true, picking: true))
        XCTAssertTrue(CreateFlowRules.showsSwitcher(libraryShown: true, picking: false))
        XCTAssertFalse(CreateFlowRules.showsSwitcher(libraryShown: false, picking: false))
        XCTAssertFalse(CreateFlowRules.showsSwitcher(libraryShown: false, picking: true))
    }

    /// アルバム、旅の下書き、カメラから選んだ写真の読み込み中も、選んでいる最中。1枚だけ押した読み込みは数えない
    func testPickingCoversLoadingFromAlbumsAndDrafts() {
        XCTAssertTrue(CreateFlowRules.picking(marking: false, loading: true, singleTap: false), "読み込み中に替えられて、選んだ写真が消える")
        XCTAssertFalse(CreateFlowRules.picking(marking: false, loading: true, singleTap: true), "1枚押すたびに切り替えが出入りする")
        XCTAssertTrue(CreateFlowRules.picking(marking: true, loading: false, singleTap: false))
        XCTAssertTrue(CreateFlowRules.picking(marking: true, loading: true, singleTap: true), "「次へ」の読み込み中に切り替えが出る")
        XCTAssertFalse(CreateFlowRules.picking(marking: false, loading: false, singleTap: false))
    }

    /// 「キャンセル」で選ぶのをやめたら、切り替えが戻る
    @MainActor
    func testPickingStopsSwitchingAndCancelBringsItBack() async {
        let flow = CreateFlow(mode: .post)
        flow.notePicking(true, from: .post)
        XCTAssertFalse(flow.canSwitch)
        XCTAssertEqual(flow.mode, .post)
        flow.notePicking(false, from: .post)
        XCTAssertTrue(flow.canSwitch)
    }

    /// 替えたあとに、離れた画面から届いた知らせは受けない
    @MainActor
    func testLeftScreenCannotChangePicking() async {
        let flow = CreateFlow(mode: .story)
        flow.switchMode(to: .post)
        flow.notePicking(true, from: .story)
        XCTAssertTrue(flow.canSwitch, "離れたストーリーの知らせで、投稿の切り替えが消えた")
        flow.notePicking(true, from: .post)
        flow.notePicking(false, from: .story)
        XCTAssertFalse(flow.canSwitch, "離れたストーリーの知らせで、選んでいる間に切り替えが出た")
    }

    /// 選んでいる間は替えようとしても替わらない。選んでいなければ替わり、替えた先は選んでいない形で始まる
    @MainActor
    func testSwitchingWhilePickingIsIgnored() async {
        let flow = CreateFlow(mode: .post)
        flow.notePicking(true, from: .post)
        flow.switchMode(to: .story)
        XCTAssertEqual(flow.mode, .post, "選んでいる間に替わって、印が消える")
        flow.notePicking(false, from: .post)
        flow.switchMode(to: .story)
        XCTAssertEqual(flow.mode, .story)
        XCTAssertFalse(flow.picking)
        XCTAssertTrue(flow.canSwitch)
    }

    /// 題・字・道しるべ（前の選ぶシートの `post.choice.photo` / `post.choice.story` を切り替えが引き継ぐ）
    func testTitlesAndIdentifiers() {
        XCTAssertEqual(CreateFlowRules.title(.post), L("新規投稿", "New post"))
        XCTAssertEqual(CreateFlowRules.title(.story), L("新しいストーリー", "New story"))
        XCTAssertEqual(CreateFlowRules.segmentTitle(.post), L("投稿", "Post"))
        XCTAssertEqual(CreateFlowRules.segmentTitle(.story), L("ストーリー", "Story"))
        // 「・」「·」で区切らない（owner の好み 2026-11-12）
        for text in [CreateFlowRules.title(.post), CreateFlowRules.title(.story), StoryLibraryRules.compositionShortTitle] {
            XCTAssertFalse(text.contains("・") || text.contains("·"), text)
        }
    }

    /// 投稿の印の上限は1回に扱う枚数（10）。上限まで付いたら新しい印は付かない・外すことはできる
    func testPostMarksStopAtTheUploadLimit() {
        let limit = UploadViewModel.maxSelection
        let full = (0..<limit).map { "\($0)" }
        XCTAssertEqual(StoryLibraryRules.toggled(full, id: "x", limit: limit), full)
        XCTAssertEqual(StoryLibraryRules.toggled(full, id: "0", limit: limit).count, limit - 1)
        XCTAssertEqual(StoryLibraryRules.tapAction(selecting: true, isMarked: false, markedCount: limit, loading: false,
                                                   limit: limit), .ignore)
    }

    // MARK: - 一覧の入口

    /// 入口の画面を閉じきってから、選んだ入口（旅の写真から・構図）を呼び手が開く
    @MainActor
    func testChosenEntryIsHandedOverOnce() async {
        let flow = CreateFlow(mode: .story)
        XCTAssertEqual(flow.mode, .story)
        XCTAssertNil(flow.takeChosen())
        flow.choose(.trip)
        XCTAssertEqual(flow.takeChosen(), .trip)
        XCTAssertNil(flow.takeChosen(), "同じ入口を2回開く")
        XCTAssertFalse(flow.used)
        flow.noteLibrary(false, from: .story)
        XCTAssertFalse(flow.libraryShown)
        XCTAssertTrue(flow.used, "写真を選んだのに、閉じたあとマイページ・ホームを読み直さない")
    }

    /// run 1511 の値: ストーリーから投稿に替えると、投稿の「一覧」のあとに、離れたストーリーの画面の
    /// 「一覧でない」が届いて切り替えが消えた（`select:post,note:1,note:0`）。今の画面からの知らせだけを受ける
    @MainActor
    func testLeftScreenCannotHideTheSwitcher() async {
        let flow = CreateFlow(mode: .story)
        flow.noteLibrary(true, from: .story)
        // 投稿に替えた（`switchMode`）→ 投稿の画面が一覧を出す → 離れたストーリーの画面の onDisappear
        flow.switchMode(to: .post)
        flow.noteLibrary(true, from: .post)
        flow.noteLibrary(false, from: .story)
        XCTAssertTrue(flow.libraryShown, "離れたストーリーの画面の知らせで、投稿の切り替えが消える")
        XCTAssertFalse(flow.used, "替えただけなのに、作り始めたことにされる")
        // 今の画面（投稿）が欄の段へ進んだら、切り替えは消える
        flow.noteLibrary(false, from: .post)
        XCTAssertFalse(flow.libraryShown)
    }

    // MARK: - 一覧で選んだ写真を読む

    private func prepared(_ byte: UInt8) -> ImagePreparer.Prepared {
        ImagePreparer.Prepared(data: Data([byte]), fileName: "p.jpg", contentType: "image/jpeg",
                               exif: nil, coords: nil, takenOn: nil)
    }

    @MainActor
    private func model(reading assets: [String: Data?]) -> UploadViewModel {
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"))
        let model = UploadViewModel(uploads: UploadService(api: api), albums: AlbumService(api: api),
                                    photos: PhotoService(api: api), discovery: DiscoveryService(api: api))
        model.readLibraryAsset = { id, _ in assets[id] ?? nil }
        model.prepareData = { data in
            ImagePreparer.Prepared(data: data, fileName: "p.jpg", contentType: "image/jpeg",
                                   exif: nil, coords: nil, takenOn: nil)
        }
        model.keepEditSource = { _ in nil }
        model.makeStripThumb = { _ in nil }
        model.setAttachesLocation(false)
        return model
    }

    /// 選んだ順に並ぶ。読めた分は受け、読めなかった枚数は黙らずに言う
    @MainActor
    func testLibraryAssetsLoadInOrderAndReportFailures() async {
        let model = model(reading: ["a": Data([1]), "b": nil, "c": Data([3])])
        await model.loadLibraryAssets(["c", "b", "a"])
        XCTAssertEqual(model.items.map { $0.prepared.data }, [Data([3]), Data([1])], "選んだ順に並ばない")
        XCTAssertFalse(model.isLoadingPicked)
        XCTAssertEqual(model.errorMessage, L("1枚は読み込めませんでした", "1 photo(s) couldn't be loaded"))
    }

    /// 1回に扱う枚数（10）を超えて並べない（並んでいる写真と合わせて）
    @MainActor
    func testLibraryAssetsRespectTheUploadLimit() async {
        let ids = (0..<15).map { "id\($0)" }
        var assets: [String: Data?] = [:]
        for (index, id) in ids.enumerated() { assets[id] = Data([UInt8(index)]) }
        let model = model(reading: assets)
        model.append(prepared(200))
        await model.loadLibraryAssets(ids)
        XCTAssertEqual(model.items.count, UploadViewModel.maxSelection)
        XCTAssertEqual(model.items.last?.prepared.data, Data([UInt8(UploadViewModel.maxSelection - 2)]))
    }

    /// 返ってこない1枚で読み込み中のまま止まらない（1枚ごとの上限時間）
    @MainActor
    func testLibraryAssetTimesOut() async {
        let model = model(reading: [:])
        model.pickedLoadTimeout = 0.2
        model.readLibraryAsset = { _, _ in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            return Data([9])
        }
        let started = Date()
        await model.loadLibraryAssets(["slow"])
        XCTAssertLessThan(Date().timeIntervalSince(started), 3, "上限時間を待たずに止まった・待ちすぎた")
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertEqual(model.errorMessage, L("写真を読み込めませんでした", "Couldn't load the photos"))
        XCTAssertFalse(model.isLoadingPicked, "読み込み中のまま残った")
    }

    /// 送っている間・読み込み中は受けない（二重に並ばない）
    @MainActor
    func testLibraryAssetsIgnoredWhileLoading() async {
        let model = model(reading: ["a": Data([1]), "b": Data([2])])
        model.readLibraryAsset = { id, _ in
            try? await Task.sleep(nanoseconds: 100_000_000)
            return id == "a" ? Data([1]) : Data([2])
        }
        // 1枚目を押して読み込み中になってから、2枚目を押す（押す順を決める・`async let` は始まる順が決まらない）
        let first = Task { await model.loadLibraryAssets(["a"]) }
        while !model.isLoadingPicked { await Task.yield() }
        await model.loadLibraryAssets(["b"])
        await first.value
        XCTAssertEqual(model.items.map { $0.prepared.data }, [Data([1])],
                       "読み込み中に押した別のマスが、先に押したマスを押しのけた・一緒に並んだ")
    }

    // MARK: - 写真アプリに付いた位置

    /// 一覧から選んだ写真は、ファイルに位置が無ければ写真アプリの位置を使う。「地図に位置を載せる」がオフなら読まない
    @MainActor
    func testLibraryPhotoTakesItsOwnLocation() async {
        let kyoto = Photo.Coords(lat: 35.01234, lng: 135.67891)
        for attaches in [true, false] {
            let model = model(reading: ["a": Data([1])])
            model.setAttachesLocation(attaches)
            let asked = Locked<[String]>([])
            model.libraryLocation = { id in asked.withLock { $0.append(id) }; return kyoto }
            await model.loadLibraryAssets(["a"])
            XCTAssertEqual(asked.value, attaches ? ["a"] : [])
            XCTAssertEqual(model.items.first?.prepared.coords, attaches ? Photo.Coords(lat: 35.01, lng: 135.68) : nil)
            XCTAssertEqual(model.items.first?.location, "", "撮影地に字を入れるのは町名の問い合わせだけ")
        }
    }

    /// 旅の見直しで家の近くと分かっている写真に、位置を戻さない
    @MainActor
    func testTripPhotoNearHomeStaysWithoutLocation() async {
        let model = model(reading: ["k0": Data([1]), "k1": Data([2])])
        model.setAttachesLocation(true)
        model.libraryLocation = { _ in Photo.Coords(lat: 35.01, lng: 135.77) }
        await model.loadLibraryAssets(["k0", "k1"], plan: TripPostPlan(trip: trip(), shotIds: [], withoutLocation: ["k0"]))
        XCTAssertEqual(model.items.map { $0.prepared.coords != nil }, [false, true])
        XCTAssertNil(model.items.first?.prepared.placeHint?.exactCoords)
    }

    // MARK: - 旅の下書き（2026-12-27・札 #874 の 6）

    /// 旅の下書きはいちばん前。0件なら出さず、投稿の入口の外でも出さない
    func testTripDraftsChipComesFirst() {
        XCTAssertEqual(CreateFlowRules.entries(inCreateFlow: true, tripDrafts: 2, drafts: 1), [.tripDrafts(2), .trip, .drafts(1)])
        XCTAssertEqual(CreateFlowRules.entries(inCreateFlow: true, tripDrafts: 0, drafts: 0), [.trip])
        XCTAssertEqual(CreateFlowRules.entries(inCreateFlow: false, tripDrafts: 2, drafts: 0), [])
    }

    private func trip() -> LibraryTrip {
        let base = Date(timeIntervalSince1970: 1_789_138_800)
        let shots = (0..<6).map { LibraryShot(id: "k\($0)", date: base.addingTimeInterval(Double(10 + $0) * 3600),
                                              lat: 35.01, lng: 135.77) }
        return LibraryTrips.find(shots, home: (lat: 35.68, lng: 139.76), timeZone: TimeZone(identifier: "Asia/Tokyo")!)[0]
    }

    /// 旅の下書きから読んだ写真は「旅の写真から」の投稿になり、撮影日の無い写真には写真アプリの日が入る
    @MainActor
    func testTripDraftLoadsAsATripPost() async {
        let model = model(reading: ["k0": Data([1]), "k1": Data([2])])
        await model.loadLibraryAssets(["k0", "k1"], plan: TripPostPlan(trip: trip(), shotIds: []))
        XCTAssertEqual(model.items.count, 2)
        XCTAssertTrue(model.fromTripImport)
        XCTAssertTrue(model.groupsForSubmit)
        XCTAssertEqual(model.items.map(\.prepared.takenOn), ["2026-09-12", "2026-09-12"])
    }

    /// 一覧を開いたあとに見つかった旅は、先頭に割り込まない（次に開いたときに出す）。出ているチップの中身は追う
    func testLateTripDraftsWaitForTheNextOpening() {
        XCTAssertEqual(CreateFlowRules.tripDrafts(shown: [], latest: ["a"], opening: false), [], "押そうとしたチップがずれる")
        XCTAssertEqual(CreateFlowRules.tripDrafts(shown: [], latest: ["a"], opening: true), ["a"])
        XCTAssertEqual(CreateFlowRules.tripDrafts(shown: ["a"], latest: ["b", "a"], opening: false), ["b", "a"])
        XCTAssertEqual(CreateFlowRules.tripDrafts(shown: ["a"], latest: [], opening: false), [], "載せた旅が残った")
    }

    /// 1枚も読めなかった旅は、選んだ写真と旅を残し、読み直しても旅の投稿になる
    @MainActor
    func testUnreadableTripDraftCanBeRetriedAsATrip() async throws {
        let model = model(reading: [:])
        await model.loadLibraryAssets(["k1", "k0"], plan: TripPostPlan(trip: trip(), shotIds: []))
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertNotNil(model.errorMessage, "読めなかったことを黙った")
        let left = try XCTUnwrap(model.unreadDraft, "読み直す口が無い")
        XCTAssertEqual(left.shotIds, ["k1", "k0"])
        XCTAssertEqual(left.trip.id, trip().id)

        model.readLibraryAsset = { id, _ in Data([id == "k1" ? 1 : 2]) }
        await model.loadLibraryAssets(left.shotIds, plan: left)
        XCTAssertEqual(model.items.map(\.prepared.data), [Data([1]), Data([2])], "選んだ順に並ばない")
        XCTAssertEqual(model.items.map(\.prepared.takenOn), ["2026-09-12", "2026-09-12"])
        XCTAssertTrue(model.fromTripImport, "読み直したら旅の投稿でなくなった")
        XCTAssertNil(model.unreadDraft)
        XCTAssertNil(model.errorMessage)
    }

    /// 1枚も並ばないうちに読み込みをやめた旅も、選んだ写真を残す
    @MainActor
    func testStoppedTripDraftKeepsTheChosenPhotos() async throws {
        let model = model(reading: [:])
        model.readLibraryAsset = { id, _ in
            if id == "k0" { return nil }
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            return nil
        }
        let trip = trip()
        let load = Task { await model.loadLibraryAssets(["k0", "k1", "k2"], plan: TripPostPlan(trip: trip, shotIds: [])) }
        while model.loadProgress?.done != 1 { await Task.yield() }
        XCTAssertNil(model.unreadDraft, "読み込み中に「もう一度」を出した")
        model.stopLoading()
        _ = await load.value
        XCTAssertEqual(try XCTUnwrap(model.unreadDraft).shotIds, ["k0", "k1", "k2"])
        XCTAssertEqual(model.pickerLimit, UploadViewModel.maxSelection, "やめた旅の分だけ、アルバムで選べる枚数が減った")
        XCTAssertFalse(model.hasDraft, "旅の下書きに残っているのに、閉じる確認が出る")
    }

    /// 1枚も読めなかった旅のあとに一覧から選んだ写真は、ふつうの投稿のまま
    @MainActor
    func testPickingAfterAnUnreadableTripDraftIsAPlainPost() async {
        let model = model(reading: ["a": Data([1])])
        await model.loadLibraryAssets(["k0"], plan: TripPostPlan(trip: trip(), shotIds: []))
        await model.loadLibraryAssets(["a"])
        XCTAssertFalse(model.fromTripImport)
        XCTAssertTrue(model.unreadableAssets.isEmpty, "やめた旅の写真が残った")
        XCTAssertNil(model.items.first?.prepared.takenOn)
    }

    /// 旅の下書きの写真を全部外して選び直したら、一覧からでもアルバム（OS の写真選び）からでもふつうの投稿に戻る
    @MainActor
    func testReplacingEveryTripDraftPhotoMakesAPlainPost() async throws {
        for viaAlbum in [false, true] {
            let model = model(reading: ["k0": Data([1]), "k1": Data([2]), "a": Data([3])])
            model.loadPickedData = { _ in Data([3]) }
            await model.loadLibraryAssets(["k0", "k1", "gone"], plan: TripPostPlan(trip: trip(), shotIds: []))
            model.remove(try XCTUnwrap(model.items.first).id)
            XCTAssertTrue(model.fromTripImport, "1枚外しただけで旅の投稿でなくなった")
            model.remove(try XCTUnwrap(model.items.first).id)
            if viaAlbum {
                model.pickerItems = [PhotosPickerItem(itemIdentifier: "a")]
                while model.items.isEmpty || model.isLoadingPicked { await Task.yield() }
            } else {
                await model.loadLibraryAssets(["a"])
            }
            XCTAssertEqual(model.items.map(\.prepared.data), [Data([3])])
            XCTAssertFalse(model.fromTripImport, viaAlbum ? "アルバムから" : "一覧から")
            XCTAssertFalse(model.canRetryUnreadable, "やめた旅の写真が残った")
        }
    }

    /// 旅の写真の流れ（ホームの札、旅の写真からまとめて）から来た画面は、写真を全部入れ替えても旅の投稿のまま（2026-10-02 判断）
    @MainActor
    func testReplacingEveryPhotoInTheTripFlowStaysATripPost() async throws {
        let model = model(reading: ["a": Data([3])])
        model.applyInitialPhotos([prepared(1)], startPrivate: false)
        model.remove(try XCTUnwrap(model.items.first).id)
        await model.loadLibraryAssets(["a"])
        XCTAssertEqual(model.items.count, 1)
        XCTAssertTrue(model.fromTripImport, "旅の写真の流れの投稿が、選び直しで旅の一冊から外れた")
    }
}
