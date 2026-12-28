import XCTest
@testable import JourneyPhoto

/// 見た目を変えずに軽くする（2026-12-13・ひゃんさん「見た目はそのままで重さガッツリ削りたい」）。
/// 画面の組みは Linux で描けないので、見張りは書き方で見る。動きで確かめられる所は値で見る
final class LightweightPassTests: XCTestCase {

    // MARK: - 知らせを出すだけの画面は見張らない

    /// 知らせの中身を画面で読むのは2つだけ。ほかは `@ToastSender`（環境の参照）で受け、知らせのたびに描き直さない。
    /// 2026-12-16: 探すの欄が持っていた「知らせを帯の上に出す」見張りを、小さな部品 `KeepsToastsAbove`（ToastCenter.swift）に
    /// まとめた（スタンプ帳の帯も使う）。部品は帯の分だけを描き直し、画面の body は描き直さない
    func testOnlyToastReadersObserveToastCenter() throws {
        let readers: Set<String> = ["Features/Common/ToastOverlay.swift", "Core/Storage/ToastCenter.swift"]
        var observing: [String] = []
        for file in try AppSources.swiftFiles() {
            let code = AppSources.droppingCommentLines(file.text)
            if code.contains("@EnvironmentObject private var toasts: ToastCenter")
                || code.contains("@ObservedObject private var toasts: ToastCenter") {
                observing.append(file.path)
            }
        }
        // ToastOverlay.swift には入れ物（ToastOverlayHost）と本体の2つ
        XCTAssertEqual(Set(observing), readers, "知らせを出すだけの画面が ToastCenter を見張っている（知らせのたびに画面ごと描き直す）")
    }

    /// 見張らない口に、アプリが同じ1つを配っている（配り忘れると起動で止まる）
    func testAppInjectsToastSenderEnvironment() throws {
        let app = try AppSources.code("Sources/JourneyPhoto/App/JourneyPhotoApp.swift")
        XCTAssertTrue(app.contains(".environmentObject(toasts)"))
        XCTAssertTrue(app.contains(".environment(\\.toastCenter, toasts)"))
    }

    /// RootView は知らせを見張らない（高さの値も入れ物が読む）
    func testRootViewDoesNotObserveToasts() throws {
        let root = try AppSources.code("Sources/JourneyPhoto/App/RootView.swift")
        XCTAssertTrue(root.contains("@ToastSender private var toasts"))
        XCTAssertFalse(root.contains("toasts.keepClearAbove"), "RootView が知らせの高さを読むと、知らせのたびに全体を描き直す")
    }

    // MARK: - 小さな枠の絵は縮めて読み、展開した絵を控える

    /// `DownsampledRemoteImage(` の中にも `RemoteImage(` が含まれるので、前に `Downsampled` が無いものを数える
    private func plainRemoteImages(_ text: String) -> Int {
        let plain = try! NSRegularExpression(pattern: "(?<!Downsampled)RemoteImage\\(")
        return plain.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    private func block(_ start: String, until end: String, in text: String) throws -> String {
        let a = try XCTUnwrap(text.range(of: start), "見つからない: \(start)")
        let b = text.range(of: end, range: a.upperBound..<text.endIndex)?.lowerBound ?? text.endIndex
        return String(text[a.lowerBound..<b])
    }

    /// 原寸（1920px）のストーリーの写真を、ハイライトの丸と DM の札で原寸のまま展開しない（2026-12-13）
    func testStoryCoversAreDownsampled() throws {
        let row = try AppSources.code("Sources/JourneyPhoto/Features/Profile/HighlightsRow.swift")
        XCTAssertEqual(plainRemoteImages(row), 0, "ハイライトの丸が原寸のまま展開している")
        let viewer = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryViewerView.swift")
        for start in ["private func highlightLabel(", "private func menuHeader("] {
            let part = try block(start, until: "\n    private func ", in: viewer)
            XCTAssertEqual(plainRemoteImages(part), 0, "\(start) の丸が原寸のまま展開している")
            XCTAssertTrue(part.contains("assumedRatioLimit: StoryThumbnailSize.assumedRatioLimit"))
        }
        let card = try AppSources.code("Sources/JourneyPhoto/Features/Messages/DMStoryReplyCard.swift")
        XCTAssertEqual(plainRemoteImages(card), 0, "DM のストーリーの札が原寸のまま展開している")
    }

    /// 地図の写真の印・探すの格子・写真の詳細の近くの格子は、縮めて展開した絵を控える部品で読む
    func testPinsAndGridsUseTheCachedDownsampledImage() throws {
        let map = try AppSources.code("Sources/JourneyPhoto/Features/Map/PhotoMapView.swift")
        XCTAssertEqual(map.components(separatedBy: "Self.photoPinFrame(PhotoPinImage(").count - 1, 2, "地図の印と束が同じ部品で読んでいない")
        // 残る1つは札の頭の大きな写真（縮めない・SpotThumbTests.testLargeImagesKeepTheFullURL）
        XCTAssertEqual(plainRemoteImages(map), 1, "地図の印が展開した絵を控えない部品に戻っている")
        XCTAssertTrue(map.contains(".overlay(RemoteImage(url: photo.url))"))
        let mine = try AppSources.code("Sources/JourneyPhoto/Features/Profile/MyPhotosMap.swift")
        XCTAssertTrue(mine.contains("PhotoPinImage(photo: pin.photos.first)"))
        XCTAssertEqual(plainRemoteImages(mine), 0)
        let search = try AppSources.code("Sources/JourneyPhoto/Features/Search/SearchGrid.swift")
        XCTAssertEqual(plainRemoteImages(search), 0, "探すの格子が展開した絵を控えない部品に戻っている")
        // 写真の詳細の近くの写真と「〇〇さんの写真」（案1）の格子は同じ部品（`DetailPhotoGrid`・2026-12-19 に切り出した）。
        // 大きな写真は今までどおり（ImageDownsampleWiringTests.testLargeFramesKeepTheRemoteImage）
        let grid = try AppSources.code("Sources/JourneyPhoto/Features/PhotoDetail/AuthorMorePhotosSection.swift")
        XCTAssertTrue(grid.contains("DownsampledRemoteImage(url: item.gridImageURL, contentMode: .fill,"), "近くの写真の格子が縮めて読んでいない")
        XCTAssertEqual(plainRemoteImages(grid), 0, "写真の詳細の格子が展開した絵を控えない部品に戻っている")
    }

    /// 印の絵は 44pt を 3 倍で覆う大きさまで縮める（256px の版でも足りる）
    func testPinImageNeedsFewPixels() throws {
        let pixels = try XCTUnwrap(DownsampledImageSize.pixels(filling: CGSize(width: 40, height: 40), scale: 3,
                                                                assumedRatioLimit: PhotoFrame.assumedRatioLimit))
        XCTAssertLessThan(pixels, DownsampledImageSize.maximum)
        XCTAssertLessThanOrEqual(pixels, 512)
    }

    // MARK: - 打ちかけの文は欄だけが見る

    /// 写真詳細のコメントの文は `CommentDraft` に持ち、`CommentInputRow` だけが見る（打つたびに画面全体を描き直さない）
    func testCommentDraftIsObservedOnlyByTheInputRow() throws {
        let model = try AppSources.code("Sources/JourneyPhoto/Features/PhotoDetail/PhotoDetailViewModel.swift")
        XCTAssertFalse(model.contains("@Published var draftComment"))
        XCTAssertTrue(model.contains("let comment = CommentDraft()"))
        let view = try AppSources.code("Sources/JourneyPhoto/Features/PhotoDetail/PhotoDetailView.swift")
        XCTAssertFalse(view.contains("draftComment"), "写真詳細の画面全体が打ちかけの文を見ている")
        XCTAssertTrue(view.contains("CommentInputRow("))
        let row = try AppSources.code("Sources/JourneyPhoto/Features/PhotoDetail/CommentInputRow.swift")
        XCTAssertTrue(row.contains("@ObservedObject var draft: CommentDraft"))
        XCTAssertTrue(row.contains("PostLimits.limited(old: old, new: value, limit: PostLimits.comment)"), "上限で止める直しが抜けた")
    }

    /// メッセージとグループの会話も、打ちかけの文は欄の部品（`DMComposer`）だけが見る。
    /// 前は画面の `@State` の文で、1字ごとに吹き出しの一覧ごと描き直していた
    func testMessageDraftIsObservedOnlyByTheComposer() throws {
        for path in ["Sources/JourneyPhoto/Features/Messages/DMConversationView.swift",
                     "Sources/JourneyPhoto/Features/Messages/GroupConversationView.swift"] {
            let view = try AppSources.code(path)
            XCTAssertTrue(view.contains("@State private var draft = TextDraft()"), path)
            XCTAssertFalse(view.contains("@State private var draft = \"\""), "\(path): 画面全体が打ちかけの文を見ている")
            XCTAssertFalse(view.contains(".onChange(of: draft)"), "\(path): 画面が文の変化を見張っている")
            XCTAssertTrue(view.contains("onEdit: edited(old:new:)"), "\(path): 上限と打ちかけの始末が欄につながっていない")
        }
        let composer = try AppSources.code("Sources/JourneyPhoto/Features/Messages/DMParts.swift")
        XCTAssertTrue(composer.contains("@ObservedObject var draft: TextDraft"))
        XCTAssertTrue(composer.contains(".onChange(of: draft.text) { old, new in onEdit(old, new) }"))
    }

    // MARK: - トランクを2本指で回す

    /// 回している間の角度は `TrunkLiveTurn` に持ち、トランクと選んでいる枠だけが見る。指を離したら保存へ書く
    func testTrunkRotationRedrawsOnlyTheTrunk() throws {
        let stick = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TrunkStickView.swift")
        XCTAssertTrue(stick.contains("@State private var liveTurn = TrunkLiveTurn()"), "画面全体が回す角度を見ている")
        XCTAssertTrue(stick.contains("liveTurn.set(id, from: base, to: TrunkPlacement.rotated(base, by: value.rotation.degrees))"))
        XCTAssertFalse(stick.contains("places.note(id, from: base, to: TrunkPlacement.rotated(base, by: value.rotation.degrees))"),
                       "1コマごとに保存の予定へ書いて、画面全体を描き直している")
        XCTAssertTrue(stick.contains("TrunkLiveTurnReader(live: liveTurn, base: overrides) { overrides in"))
        // 指を離した・取り消された・閉じた・完了、のどれでも回した置き場を保存へ渡す
        XCTAssertEqual(stick.components(separatedBy: "if let turn = liveTurn.take() { places.note(turn.id, from: turn.from, to: turn.to) }").count - 1, 3)
        // 重なる順は前のまま: トランク → 選んでいる枠 → 離す所の影
        let area = stick.components(separatedBy: "private func trunkArea(").last ?? ""
        let box = try XCTUnwrap(area.range(of: "TrunkBoxView(")?.lowerBound)
        let frame = try XCTUnwrap(area.range(of: "selection(layout, overrides: overrides)")?.lowerBound)
        let ghost = try XCTUnwrap(area.range(of: "ghost(layout)")?.lowerBound)
        XCTAssertLessThan(box, frame)
        XCTAssertLessThan(frame, ghost)
    }

    @MainActor
    func testLiveTurnMergesAndHandsOverOnce() {
        let live = TrunkLiveTurn()
        let a = TrunkPos(x: 0.5, y: 0.5, rot: 0)
        let b = TrunkPos(x: 0.2, y: 0.2, rot: 0)
        XCTAssertEqual(live.merged(["b": b]), ["b": b])
        live.set("a", from: a, to: TrunkPos(x: 0.5, y: 0.5, rot: 8))
        live.set("a", from: a, to: TrunkPos(x: 0.5, y: 0.5, rot: 12))
        XCTAssertEqual(live.merged(["b": b])["a"]?.rot, 12)
        XCTAssertEqual(live.merged(["b": b])["b"], b)
        let taken = live.take()
        XCTAssertEqual(taken?.from, a, "回し始めた置き場を失った（ひとつ戻すで戻せない）")
        XCTAssertEqual(taken?.to.rot, 12)
        XCTAssertNil(live.take(), "同じ1枚を2回送る")
        XCTAssertNil(live.turn)
    }

    // MARK: - メダルを開く

    /// メダルを開いたときの貼り絵2枚は、縮める仕事と同じ専用の列で描く（画面の処理を止めない）
    func testMedalViewerDrawsTexturesOffTheMainThread() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Profile/MedalViewerView.swift")
        XCTAssertTrue(view.contains("let made = await NameBadgeRaster.onRenderQueue {\n                MedalTextures.make(badge: badge, ownerName: ownerName)"))
        XCTAssertFalse(view.contains("textures = MedalTextures.make("), "開く瞬間に画面の処理で描いている")
        XCTAssertFalse(view.contains("Task.detached(priority: .userInitiated) {\n                MedalTextures.make("), "決まった列の外で描いている")
    }

    // MARK: - 描き直しのたびに計算しない

    /// マイページの行きたい場所（観光スポットの行と行けた場所）は、入力が変わったときだけ計算する
    func testWishlistRowsAreMemoized() {
        let memo = MyPageTabMemo()
        let keys: Set<String> = ["SPOT-takaya-jinja"]
        let first = memo.officialWishRows(keys: keys, index: WishSpotIndex())
        XCTAssertEqual(memo.officialWishRows(keys: keys, index: WishSpotIndex()), first)
        XCTAssertEqual(memo.officialRows.computeCount, 1)
        _ = memo.officialWishRows(keys: ["SPOT-other"], index: WishSpotIndex())
        XCTAssertEqual(memo.officialRows.computeCount, 2, "鍵が変わったのに前の行を返した")
        var failed = WishSpotIndex()
        failed.apply(.failed)
        XCTAssertEqual(memo.officialWishRows(keys: ["SPOT-other"], index: failed).phase, .failed, "読めなかったのに前の答えを返した")
        _ = memo.wishVisits(keys: keys, mine: [], spots: [])
        _ = memo.wishVisits(keys: keys, mine: [], spots: [])
        XCTAssertEqual(memo.visits.computeCount, 1)
    }

    /// プロフィールの地図のピンは、描き直しのたびに組み直さない
    func testProfileMapPinsAreMemoized() throws {
        let map = try AppSources.code("Sources/JourneyPhoto/Features/Profile/MyPhotosMap.swift")
        XCTAssertTrue(map.contains("pinMemo.value(for: PinKey(photos: photos, dropped: dropped))"))
        let page = try AppSources.code("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        XCTAssertFalse(page.contains("OfficialWishlist.rows("))
        XCTAssertFalse(page.contains("WishVisit.visits("))
    }

    /// ストーリーの進行バーで毎フレーム描き直すのは今の1本だけ（区切り全部を組み直さない）
    func testStoryProgressRedrawsOnlyTheCurrentSegment() throws {
        let viewer = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryViewerView.swift")
        guard let start = viewer.range(of: "private func progressBar(for story: Story)"),
              let end = viewer.range(of: "private func segment(fill:", range: start.upperBound..<viewer.endIndex)
        else { return XCTFail("進行バーが見つからない") }
        let bar = String(viewer[start.upperBound..<end.lowerBound])
        guard let current = bar.range(of: "if i == index {"), let timeline = bar.range(of: "TimelineView(.animation(") else {
            return XCTFail("今の1本だけを時計で描く形になっていない")
        }
        XCTAssertLessThan(current.lowerBound, timeline.lowerBound, "区切り全部を時計で描き直している")
        XCTAssertEqual(bar.components(separatedBy: "TimelineView(").count - 1, 1)
    }

    // MARK: - 起動

    /// ふだんの起動（同じ版・新しいインストール）では、お知らせの一覧を読まない。読まなくても答えは同じ
    func testWhatsNewSkipsTheListWhenNothingCanShow() {
        XCTAssertFalse(WhatsNew.needsReleases(seen: "1.4.21", current: "1.4.21", usedBefore: true))
        XCTAssertFalse(WhatsNew.needsReleases(seen: nil, current: "1.4.21", usedBefore: false))
        XCTAssertTrue(WhatsNew.needsReleases(seen: nil, current: "1.4.21", usedBefore: true))
        XCTAssertTrue(WhatsNew.needsReleases(seen: "1.4.20", current: "1.4.21", usedBefore: true))
        // 読まないと決めた回は、どんな一覧でも出すものが無い（決まりが `pending` とずれていない）
        let list = [WhatsNew.Release(version: "9.9.9", items: [])]
        for (seen, used) in [("1.4.21", true), (nil, false)] as [(String?, Bool)]
        where !WhatsNew.needsReleases(seen: seen, current: "1.4.21", usedBefore: used) {
            XCTAssertTrue(WhatsNew.pending(releases: list, seen: seen, current: "1.4.21", usedBefore: used).isEmpty)
        }
    }

    // MARK: - 探すの入力、下の札の合図、起動の掃除

    /// 探すは1字打つたびに、欄の字・送った字・人の検索を同じ回で替える（画面の組み直しを1回にする）
    func testSearchTypingChangesEverythingInOneTurn() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Search/SearchView+Input.swift")
        XCTAssertTrue(view.contains("JPTextField(fieldPrompt, text: queryField)"), "欄が字だけを替えている")
        XCTAssertFalse(view.contains("Task { await model.search(newValue"), "人の検索を次の回へ送っている")
        XCTAssertTrue(view.contains("guard model.lastSearchedQuery != text else { return }"), "同じ語で2回探し始める")
    }

    /// 人の検索は呼んだその場で始まる（待たずに一覧と「探しています」を替える）
    @MainActor
    func testPeopleSearchStartsWithoutWaiting() {
        let model = SearchViewModel()
        model.startSearch("hakone", debounce: .seconds(30)) { _ in [] }
        XCTAssertTrue(model.isSearching)
        XCTAssertEqual(model.lastSearchedQuery, "hakone")
        // 30 秒待つ探し物を残さない（空の語で前の探し物を止める）
        model.startSearch("") { _ in [] }
        XCTAssertFalse(model.isSearching)
    }

    /// 合図を受けるだけの4画面は `TabRouter` を丸ごと見張らない（見えない部品が受ける）
    func testScreensDoNotObserveTheWholeTabRouter() throws {
        for path in ["Sources/JourneyPhoto/Features/Search/SearchView.swift",
                     "Sources/JourneyPhoto/Features/Map/PhotoMapView.swift",
                     "Sources/JourneyPhoto/Features/Profile/MyPageView.swift",
                     "Sources/JourneyPhoto/Features/Drafts/DraftsView.swift"] {
            let view = try AppSources.code(path)
            XCTAssertFalse(view.contains("@ObservedObject private var tabRouter"), "\(path) が合図のたびに画面ごと組み直す")
            XCTAssertTrue(view.contains(".tabRouterHooks { tabRouter in"), "\(path) が合図を受けていない")
        }
    }

    /// 起動の下書きの掃除は、ログインの確認が終わった最初の回だけ
    func testLaunchDraftSweepRunsOnceAfterSignInIsKnown() throws {
        XCTAssertFalse(LaunchDraftSweep.sweeps(resolving: true, alreadySwept: false), "確認中に掃除している")
        XCTAssertTrue(LaunchDraftSweep.sweeps(resolving: false, alreadySwept: false))
        XCTAssertFalse(LaunchDraftSweep.sweeps(resolving: false, alreadySwept: true), "2回掃除している")
        let app = try AppSources.code("Sources/JourneyPhoto/App/JourneyPhotoApp.swift")
        XCTAssertTrue(app.contains("storyDrafts.use(userId: auth.userId, sweeping: sweeps)"))
        let composer = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryComposerView.swift")
        XCTAssertTrue(composer.contains("autoDrafts.use(userId: auth.userId, sweeping: false)"), "作る画面で同じ掃除を2回している")
    }
}
