import XCTest
@testable import JourneyPhoto

/// 体験の行き止まりの直し（2026-10-16・完成度レビュー）。
///
/// 目指す体験は「写真から、次の旅が始まる」——写真に出会う → 撮影場所と撮り方を知る → 行きたい →
/// 撮る → 投稿 → 旅の記録。その途中で、押しても何も起きない・次の一手が無い所を塞いだ。
/// 画面の部品は Linux で動かせないので、決まりは値で、配線は元のコードを読んで確かめる
@MainActor
final class UXDeadEndsTests: XCTestCase {

    // MARK: - 道具

    private func slice(_ text: String, from start: String, to end: String) -> String {
        guard let head = text.range(of: start) else { return "" }
        let rest = text[head.lowerBound...]
        guard let tail = rest.range(of: end, range: rest.index(after: rest.startIndex)..<rest.endIndex) else {
            return String(rest)
        }
        return String(rest[..<tail.lowerBound])
    }

    private func spot(_ id: String, lat: Double?, lng: Double?, slug: String? = nil,
                      stage: String = "published") throws -> OfficialSpot {
        var fields = ["\"spotId\":\"\(id)\"", "\"slug\":\"\(slug ?? id)\"", "\"name\":\"[\(id)]\"", "\"stage\":\"\(stage)\""]
        if let lat, let lng { fields.append("\"coords\":{\"lat\":\(lat),\"lng\":\(lng)}") }
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    private func photo(_ id: String, spotId: String? = nil, lat: Double? = nil, lng: Double? = nil) throws -> Photo {
        var json = "{\"id\":\"\(id)\",\"src\":\"/uploads/\(id).jpg\""
        if let spotId { json += ",\"spotId\":\"\(spotId)\"" }
        if let lat, let lng { json += ",\"coords\":{\"lat\":\(lat),\"lng\":\(lng)}" }
        return try JSONDecoder.api.decode(Photo.self, from: Data((json + "}").utf8))
    }

    // MARK: - 1. 未ログインのストーリー

    /// 開いた時点で決める: 未ログインはログイン画面、確認中は待つ、ログイン済みは作る
    func testStoryComposerAsksToSignInWhenOpened() async {
        XCTAssertEqual(StoryComposerView.stage(userId: nil, isResolving: false), .signIn)
        XCTAssertEqual(StoryComposerView.stage(userId: nil, isResolving: true), .resolving)
        XCTAssertEqual(StoryComposerView.stage(userId: "u1", isResolving: false), .compose)
        XCTAssertEqual(StoryComposerView.signInReason, "ストーリーを投稿するにはログインしてください")
    }

    /// 画面がこの見分けを通り、既存のログイン画面を出す。送る所でも黙って抜けない
    func testStoryComposerWiresSignInAndNeverSilentlyDrops() async throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryComposerView.swift")
        let body = slice(view, from: "    var body: some View {", to: "    private var composer: some View {")
        XCTAssertTrue(body.contains("switch Self.stage(userId: auth.userId, isResolving: auth.isResolving)"))
        XCTAssertTrue(body.contains("SignInView(reason: Self.signInReason, signUpReason: SignInPrompt.storySignUp)"), "未ログインでログイン画面を出していない")
        XCTAssertTrue(body.contains("case .compose:\n            composer"))
        XCTAssertFalse(view.contains("let ownerId = auth.userId else { return }"),
                       "送る所で未ログインのまま黙って抜ける道が残っている")
        let post = slice(view, from: "private func post(waitedSpots:", to: "guard waitedSpots != nil")
        XCTAssertTrue(post.contains("guard let ownerId = auth.userId else {\n            message = Self.signInReason"))
    }

    // MARK: - 2. この近くの撮影スポット

    /// 2km 以内でいちばん近い行。遠い・座標が無い・スラッグが空の行は出さない
    func testNearbySpotPicksClosestWithinLimit() async throws {
        let near = try spot("near", lat: 35.01, lng: 135.01)    // 約1.4km
        let nearer = try spot("nearer", lat: 35.00, lng: 135.01) // 約0.9km
        let far = try spot("far", lat: 35.05, lng: 135.00)       // 約5.6km
        let noCoords = try spot("nocoords", lat: nil, lng: nil)
        let blank = try spot("blank", lat: 35.00, lng: 135.00, slug: " ")
        let index = [far, near, noCoords, blank, nearer]
        let here = Photo.Coords(lat: 35.00, lng: 135.00)
        XCTAssertEqual(PhotoTrip.nearbySpot(to: here, in: index)?.spotId, "nearer")
        XCTAssertNil(PhotoTrip.nearbySpot(to: here, in: [far, noCoords, blank]), "2km より遠い・座標やスラッグの無い行を出した")
        XCTAssertNil(PhotoTrip.nearbySpot(to: nil, in: index))
        XCTAssertEqual(PhotoTrip.nearbySpotMaxKm, 2)
        // 運営の下書きの行は、いちばん近くても出さない
        let draft = try spot("draft", lat: 35.00, lng: 135.001, stage: "draft")
        XCTAssertTrue(draft.isDraft)
        XCTAssertEqual(PhotoTrip.nearbySpot(to: here, in: [draft, near])?.spotId, "near", "下書きの行を勧めた")
        XCTAssertNil(PhotoTrip.nearbySpot(to: here, in: [draft]))
    }

    /// 鍵は `spotId` の無い写真で、座標のあるときだけ。写真と座標で変わる
    func testNearbySpotKeyOnlyForPhotosWithoutSpotId() async throws {
        XCTAssertNil(PhotoTrip.nearbySpotKey(photo: try photo("p1", spotId: "SPOT-1", lat: 35, lng: 135)),
                     "spotId のある写真は「観光スポット」の行が受け持つ")
        XCTAssertNil(PhotoTrip.nearbySpotKey(photo: try photo("p2")))
        let a = try XCTUnwrap(PhotoTrip.nearbySpotKey(photo: try photo("p3", lat: 35, lng: 135)))
        XCTAssertNotEqual(a, PhotoTrip.nearbySpotKey(photo: try photo("p4", lat: 35, lng: 135)))
        XCTAssertNotEqual(a, PhotoTrip.nearbySpotKey(photo: try photo("p3", lat: 35.01, lng: 135)))
        // 読み込みの段は、今の写真の鍵で読んだ結果だけを使う（前の写真の行を出さない）
        let loaded = PhotoTrip.Loaded(spotId: a, spot: nil, index: [], photos: nil)
        XCTAssertNotNil(PhotoTrip.stage(photoSpotId: a, loaded: loaded).loaded)
        XCTAssertNil(PhotoTrip.stage(photoSpotId: "other", loaded: loaded).loaded)
    }

    /// 撮影地の頁の行: 調べている間は場所を取り、近くに無い、読めなかった、座標が無いときだけ詰める
    func testNearbyRowHoldsItsPlaceWhileSearching() async throws {
        func kind(_ row: PhotoTrip.NearbyRow) -> String {
            switch row {
            case .hidden: return "hidden"
            case .searching: return "searching"
            case .found(_, let spot): return spot.spotId
            }
        }
        let found = PhotoTrip.Loaded(spotId: "a", spot: try spot("near", lat: 35, lng: 135), index: [], photos: nil)
        let none = PhotoTrip.Loaded(spotId: "a", spot: nil, index: [], photos: nil)
        XCTAssertEqual(kind(PhotoTrip.nearbyRow(key: nil, loaded: nil, failedKey: nil)), "hidden")
        XCTAssertEqual(kind(PhotoTrip.nearbyRow(key: "a", loaded: nil, failedKey: nil)), "searching")
        XCTAssertEqual(kind(PhotoTrip.nearbyRow(key: "b", loaded: found, failedKey: "a")), "searching", "前の撮影地の行を出した")
        XCTAssertEqual(kind(PhotoTrip.nearbyRow(key: "a", loaded: none, failedKey: nil)), "hidden")
        XCTAssertEqual(kind(PhotoTrip.nearbyRow(key: "a", loaded: nil, failedKey: "a")), "hidden", "骨組みが残る")
        XCTAssertEqual(kind(PhotoTrip.nearbyRow(key: "a", loaded: found, failedKey: "a")), "near")
    }

    /// 写真の詳細と撮影地の頁が行を出し、台帳の撮影スポットの頁（`OfficialSpotView`）へ行く
    func testNearbySpotRowsAreWired() async throws {
        let detail = try AppSources.code("Sources/JourneyPhoto/Features/PhotoDetail/PhotoDetailView.swift")
        XCTAssertTrue(detail.contains("placeRow.viewTypeBoundary()\n            spotGuideRow.viewTypeBoundary()\n            nearbySpotRow.viewTypeBoundary()"), "題の下に行が無い")
        XCTAssertTrue(detail.contains(".task(id: nearbySpotKey ?? \"\") { await loadNearbySpot() }"))
        // 鍵は自動の結びも見る（結ばれた写真には出さない・表を読む前も出さない・#425）
        XCTAssertTrue(detail.contains("photoLinks == nil ? nil : PhotoTrip.nearbySpotKey(photo: shown, linkedSpotId: linkedSpotId)"))
        XCTAssertTrue(detail.contains("PhotoTrip.nearbySpot(to: shown.coords, in: rows)"))
        let row = slice(detail, from: "private var nearbySpotRow: some View {", to: "private var inspiredRow")
        XCTAssertTrue(row.contains("OfficialSpotView(spot: spot"))
        // 当たり 44 と字の形は、撮影地と観光スポットの行と同じ部品が持つ
        XCTAssertTrue(row.contains("placeLinkLabel("))

        let place = try AppSources.code("Sources/JourneyPhoto/Features/Spots/SpotDetailView.swift")
        XCTAssertTrue(place.contains("stats\n                nearbySpotRow"), "撮影地の頁に行が無い")
        XCTAssertTrue(place.contains("PhotoTrip.nearbySpot(to: coords, in: rows)"))
        XCTAssertTrue(place.contains("OfficialSpotView(spot: official"))
        XCTAssertTrue(place.contains("WebTheme.minTapTarget"))
        XCTAssertEqual(PhotoTrip.nearbySpotTitle, "この近くの観光スポット")
    }

    // MARK: - 3. 空の画面の次の一手

    /// 空の画面から投稿の流れを開く口。受け取ったら消える
    func testOpenPostHandsOverOnce() async {
        let router = TabRouter()
        let before = router.postRequests
        router.openPost(.trip)
        XCTAssertEqual(router.postRequests, before + 1)
        XCTAssertEqual(router.takePendingPost(), .trip)
        XCTAssertNil(router.takePendingPost(), "2度目に同じ画面を開いた")
        XCTAssertTrue(PostRequestGate.opens(busy: [false, false]))
        XCTAssertFalse(PostRequestGate.opens(busy: [false, true]), "ほかの投稿の画面の上に重ねた")
    }

    /// 受信箱やお知らせの中から投稿を頼んだ回は、シートを閉じきってから開く。閉じなければ開かない（2026-12-25）
    @MainActor
    func testPostWaitsUntilTheHeaderSheetsAreGone() async {
        var closed = 0
        var slept = 0
        // 2回待つと閉じきる
        let opened = await TabRouter.waitUntilFree(tries: 5, closing: { closed += 1 }, isFree: { slept >= 2 }, sleep: { slept += 1 })
        XCTAssertTrue(opened, "シートが閉じたのに投稿の画面を開かない")
        XCTAssertEqual(slept, 2)
        XCTAssertEqual(closed, 3, "確かめるたびに閉じていない（上に重なった画面が後から閉じた回に残る）")
        // 閉じないまま: 決まった回数でやめる
        slept = 0
        let stuck = await TabRouter.waitUntilFree(tries: 5, isFree: { false }, sleep: { slept += 1 })
        XCTAssertFalse(stuck, "シートの上に投稿の画面を重ねた")
        XCTAssertEqual(slept, 5)
        // 何も出ていなければ待たない
        slept = 0
        let free = await TabRouter.waitUntilFree(isFree: { true }, sleep: { slept += 1 })
        XCTAssertTrue(free)
        XCTAssertEqual(slept, 0)
    }

    /// メニューの中の旅行プランから「1枚ずつ直す」を押した回も、メニューを閉じてから投稿の画面を開く。こちらから閉じられない画面が
    /// 出ていれば1度だけ知らせ、閉じられるまで頼みを持って待つ
    @MainActor
    func testTripUploadWaitsForTheMenuAndIsNotLost() async {
        let trip = LibraryTrip(id: "t", shots: [], start: Date(), end: Date(), days: [], center: nil, timeZone: .current, zoneIsKnown: true)
        let request = TabRouter.DevelopUploadRequest(tripPlan: TripPostPlan(trip: trip, shotIds: ["k0"], word: "風が強かった"))
        var menu = true, moving = 2
        var shown: [String] = [], told = 0
        await TabRouter.deliver(request, tries: 5, closing: { menu = false }, isFree: { !menu && moving <= 0 }, sleep: { moving -= 1 },
                                present: { shown.append($0.tripPlan?.word ?? "") }, waiting: { told += 1 })
        XCTAssertEqual(shown, ["風が強かった"], "メニューの下で旗だけ立って、投稿の画面が出ない")
        XCTAssertEqual(told, 0)

        // 知らせのあと、本人がシートを閉じるまでに何度確かめても、選んだ写真とひとことを持っている
        var open = 10
        await TabRouter.deliver(request, tries: 3, closing: {}, isFree: { open <= 0 }, sleep: { open -= 1 },
                                present: { shown.append($0.tripPlan?.word ?? "") }, waiting: { told += 1 })
        XCTAssertEqual(shown, ["風が強かった", "風が強かった"], "シートを閉じても、投稿の画面が開かない")
        XCTAssertEqual(told, 1, "同じ知らせを何度も出した")

        // 人が替わったら（取り消したら）開かない
        let wait = Task { @MainActor in
            await TabRouter.deliver(request, tries: 3, closing: {}, isFree: { false }, sleep: { await Task.yield() },
                                    present: { shown.append($0.tripPlan?.word ?? "") }, waiting: { told += 1 })
        }
        while told < 2 { await Task.yield() }
        wait.cancel()
        await wait.value
        XCTAssertEqual(shown.count, 2)
    }

    func testEmptyStatesOfferOneNextStep() async throws {
        XCTAssertEqual(MyPageEmpty.postTitle, "写真を投稿する")

        let shelf = try AppSources.code("Sources/JourneyPhoto/Features/Trips/TripShelf.swift")
        XCTAssertTrue(shelf.contains("actionTitle: isMine ? Self.startTripTitle : nil"), "人の棚にも出している／自分の棚に無い")
        XCTAssertTrue(shelf.contains("action: isMine ? { TabRouter.shared.openPost(.trip) } : nil"))
        XCTAssertEqual(TripShelfList.startTripTitle, "旅の写真からまとめて")

        let book = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassBookView.swift")
        // 帳の空の状態（札 #519）: オフなら「説明を読んでオンにする」、オンならボタンを出さない（止まっている訳は頭の行）
        XCTAssertTrue(book.contains("actionTitle: actionTitle, actionIdentifier: PassBookStatus.emptyActionIdentifier) {\n                            openSettings(intro: true)"))
        XCTAssertEqual(PassBookStatus.off.emptyActionTitle, "説明を読んでオンにする")
        XCTAssertNil(PassBookStatus.noTicket.emptyActionTitle)
        XCTAssertEqual(PassBookStatus.emptyActionIdentifier, "passBook.emptyTurnOn")
        XCTAssertTrue(book.contains(".navigationDestination(isPresented: $showSettings) { PassSettingsView(startsWithIntro: settingsIntro) }"))

        let root = try AppSources.code("Sources/JourneyPhoto/App/RootView.swift")
        XCTAssertTrue(root.contains(".onChange(of: tabRouter.postRequests)"))
        XCTAssertTrue(root.contains("guard let kind = tabRouter.takePendingPost(),"))
        XCTAssertTrue(root.contains("                choosePost(kind)\n            }"), "下の「投稿」と別の道で開いている")
        // ホームの札から登録した人を、押した札の画面へ運ぶ（`SignUpNextStep`。決まりは `SignUpNextStepTests`）
        XCTAssertTrue(root.contains("SignUpNextStep.shared.userChanged(from: previous, to: userId, current: { auth.userId },"),
                      "登録のあと、押した札の続きへ進まない")
        XCTAssertTrue(root.contains("isFree: { signUpNextMayOpen() }"), "ログインの画面が閉じ切る前に開く")
    }

    /// 「ほかの投稿の画面が出ていたら開かない」の並びに、投稿の画面の旗が全部入っている
    /// （1つ抜けると、その画面の上に別の投稿の画面が重なる）
    func testPostRequestGateCoversEveryPostScreen() async throws {
        let root = try AppSources.code("Sources/JourneyPhoto/App/RootView.swift")
        let gate = slice(root, from: "private var postScreensShown: [Bool] {", to: "]\n    }")
        let flags = ["showTripImport", "showPhotoUpload", "showStoryComposer", "showPostChoice", "showPostCamera"]
        for flag in flags {
            XCTAssertTrue(root.contains("@State private var \(flag) = false"), "\(flag) が RootView に無い")
            XCTAssertTrue(gate.contains(flag), "\(flag) が出ている間も空の画面の一手が投稿の画面を開く")
        }
        // 空の画面の一手と、端末の旅の一冊の「この旅の写真を投稿する」が、同じ並びを見る（別々に書くと抜ける）
        // 下書きの一覧から下書きを開く道（`openDraftWhenFree`・2026-10-29・#400）も同じ並びを見る
        // アイコン長押しの「ストーリーを撮る」(`StoryShortcutOpener`・札 #500)も同じ並びを見る(4つ目の入口)
        // ①現像の「題・公開範囲を変える」（`developUploadRequests`・2026-11-12 札 #543）は、2026-12-30 から下書きと同じ
        // `postScreensAreFree` を待つ
        XCTAssertEqual(root.components(separatedBy: "PostRequestGate.opens(busy: postScreensShown)").count - 1, 4,
                       "投稿の画面を開く入口が、まとめた並びとは別の確かめをしている")
        XCTAssertFalse(root.contains("guard !showTripImport, !showPhotoUpload"), "手書きの確かめが残っている")
    }

    /// 設定から来たすれちがい帳では、頭の行（札 #519）も空の状態の主ボタンも、設定を積み直さず戻る
    func testPassBookFromSettingsGoesBack() async throws {
        let book = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassBookView.swift")
        XCTAssertTrue(book.contains("""
    private func openSettings(intro: Bool) {
        if fromSettings {
            dismiss()
        } else {
            settingsIntro = intro
            showSettings = true
        }
    }
"""), "設定から来た帳で、設定を積み直している")
        // 設定へ積む道はこの1つだけ（頭の行と主ボタンが別々に積まない）
        XCTAssertEqual(book.components(separatedBy: "showSettings = true").count - 1, 1)
        XCTAssertTrue(book.contains("Button { openSettings(intro: false) } label: {"))
        XCTAssertTrue(book.contains("openSettings(intro: true)"))
        let settings = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassSettingsView.swift")
        XCTAssertTrue(settings.contains("PassBookView(fromSettings: true)"))
        XCTAssertFalse(settings.contains("PassBookView()"), "設定から開く帳が、設定を積み直す")
    }

    // MARK: - 4. アプリの一言

    func testOneTagline() async throws {
        XCTAssertEqual(Labels.Brand.tagline, "写真から、次の旅が始まる。")
        let gate = try AppSources.code("Sources/JourneyPhoto/Features/Legal/LegalGateView.swift")
        let signIn = try AppSources.code("Sources/JourneyPhoto/Features/Auth/SignInView.swift")
        // 同意の画面は同じ一言を「写真から、／次の旅が始まる。」の改行で出す（2026-10-21・`taglineLines`）
        XCTAssertTrue(gate.contains("Text(Labels.Brand.taglineLines)"))
        XCTAssertTrue(signIn.contains("Text(Labels.Brand.tagline)"))
        XCTAssertFalse(gate.contains("次に撮りたい場所が、見つかる。"))
        XCTAssertFalse(signIn.contains("旅の写真を、一冊の記録に。"))
    }

    // MARK: - 5. 「保存」の呼び名

    func testSavedIsCalledSaveEverywhere() async throws {
        XCTAssertEqual(ProfileTab.favorites.label, "保存")
        let menu = try AppSources.code("Sources/JourneyPhoto/Features/Common/SiteMenuView.swift")
        // 2026-11-12（デザインの案 第10章）: 保存は ≡ から外した（マイページの保存のタブと同じ所・タブと重なる行を置かない）
        XCTAssertFalse(menu.contains("SiteMenuRow(title: ProfileTab.favorites.label"), "≡ に保存が残っている")
        XCTAssertFalse(menu.contains("保存した写真\", \"Saved photos\""))
    }

    // MARK: - 6. カメラで撮る

    /// 2026-11-18（案 B1）: 撮るのは写真の一覧の先頭のマス（前の選ぶシートの「カメラで撮る」）。カメラの無い端末では押せない形
    func testLibraryOffersCameraThroughExistingFlow() async throws {
        let upload = try AppSources.code("Sources/JourneyPhoto/Features/Upload/UploadView.swift")
        XCTAssertTrue(upload.contains("cameraAvailable: CameraPicker.isAvailable,"), "カメラの無い端末でも押せる")
        XCTAssertTrue(upload.contains("onCamera: { showCamera = true },"), "カメラのマスが投稿の画面のカメラを開かない")
        // 撮った1枚は帯の「追加」→ カメラと同じ道（`accept(capture:)`）
        XCTAssertTrue(upload.contains("CameraPicker { capture in\n                model.accept(capture: capture)"))
        // 空の画面の「カメラで撮る」（`TabRouter.openPost(.camera)`）は前のまま
        let root = try AppSources.code("Sources/JourneyPhoto/App/RootView.swift")
        XCTAssertTrue(root.contains("case .camera:\n            pendingCapture = nil\n            showPostCamera = true"))
        // 撮った1枚は構図を重ねて撮ったあとと同じ道（閉じきってから投稿画面へ・`UploadView.initialCapture`）
        XCTAssertTrue(root.contains(".fullScreenCover(isPresented: $showPostCamera, onDismiss: postCapturedPhotoIfAny) {\n                CameraPicker { capture in pendingCapture = capture }"))
    }

    // MARK: - 7. ストーリーへの返信の通知

    private func storyReply(_ storyId: String?) throws -> AppNotification {
        let id = storyId.map { ",\"photoId\":\"\($0)\"" } ?? ""
        return try JSONDecoder.api.decode(AppNotification.self, from: Data(
            "{\"type\":\"storyreply\",\"byId\":\"x\",\"t\":\"2026-10-16T01:00:00Z\"\(id)}".utf8))
    }

    private func story(_ id: String, owner: String, expiresAt: String = "2099-01-01T00:00:00.000Z") throws -> Story {
        try JSONDecoder.api.decode(Story.self, from: Data(
            "{\"id\":\"\(id)\",\"src\":\"/uploads/\(id).jpg\",\"userId\":\"\(owner)\",\"expiresAt\":\"\(expiresAt)\"}".utf8))
    }

    /// まだ出ている自分のストーリーなら返信の一覧へ。消えた・分からない・id が無いなら押せないまま
    func testStoryReplyOpensRepliesWhileStoryIsLive() async throws {
        let model = NotificationsViewModel()
        let reply = try storyReply("S1")
        XCTAssertNil(model.route(for: reply), "分からない間に押せる行にした")
        model.setLiveStoryIdsForTesting(["S1"])
        XCTAssertEqual(model.route(for: reply), .storyReplies("S1"))
        // 終わったと分かったストーリーは、押すと「終了しました」と言う（空の一覧は開かない・2026-11-30）
        XCTAssertEqual(model.route(for: try storyReply("S2")), .storyEnded, "終わったストーリーの返信を押して何も起きない")
        XCTAssertNil(model.route(for: try storyReply(nil)))
        model.forget()
        XCTAssertNil(model.route(for: reply), "人が替わっても前の人のストーリーを覚えている")
        XCTAssertNil(model.route(for: try storyReply("S2")), "出ているか分からない間に「終了しました」と言った")
    }

    /// 終わったストーリーへの文字の返信が受信箱に入っていたら、その会話を開く（2026-11-30）。
    /// まだ出ていれば今までどおり返信の一覧
    func testEndedStoryReplyOpensTheConversation() async throws {
        let model = NotificationsViewModel()
        let reply = try JSONDecoder.api.decode(AppNotification.self, from: Data(
            #"{"type":"storyreply","byId":"x","t":"1","photoId":"S2","dmConvId":"a_b"}"#.utf8))
        XCTAssertEqual(model.route(for: reply), .conversation("a_b"), "会話が分かっているのに開かない")
        model.setLiveStoryIdsForTesting(["S1"])
        XCTAssertEqual(model.route(for: reply), .conversation("a_b"))
        model.setLiveStoryIdsForTesting(["S2"])
        XCTAssertEqual(model.route(for: reply), .storyReplies("S2"))
    }

    /// メンションは、ストーリーがまだ出ていればその1本を直接開く（押す回数 2→1・2026-11-30）。
    /// 終わった・分からない・投稿者が違う行はプロフィールへ
    func testStoryMentionOpensTheLiveStory() async throws {
        let model = NotificationsViewModel()
        let mention = try JSONDecoder.api.decode(AppNotification.self, from: Data(
            #"{"type":"storymention","byId":"u2","t":"1","photoId":"S9"}"#.utf8))
        XCTAssertEqual(model.route(for: mention), .user("u2"), "分からない間はプロフィール")
        let live = try story("S9", owner: "u2")
        model.setOthersLiveStoriesForTesting([live, try story("S1", owner: "me")])
        XCTAssertEqual(model.route(for: mention), .story(live))
        model.setOthersLiveStoriesForTesting([try story("S9", owner: "u3")])
        XCTAssertEqual(model.route(for: mention), .user("u2"), "投稿者の違う1本を開いた")
        model.setOthersLiveStoriesForTesting([])
        XCTAssertEqual(model.route(for: mention), .user("u2"), "終わったストーリーを開こうとした")
        // 並びを読んだあとに期限が過ぎた1本は開かない（開くと何も映らない・2026-11-30 確かめ役の指摘）
        model.setOthersLiveStoriesForTesting([try story("S9", owner: "u2", expiresAt: "2020-01-01T00:00:00.000Z")])
        XCTAssertEqual(model.route(for: mention), .user("u2"), "期限切れの1本を開こうとした")
        model.setOthersLiveStoriesForTesting([live])
        model.forget()
        XCTAssertEqual(model.route(for: mention), .user("u2"), "人が替わっても前の人の並びを覚えている")
        // 自分のストーリーはメンションの行き先に入れない（自分をメンションする道は無い）
        XCTAssertEqual(NotificationsViewModel.othersLiveStories([try story("S1", owner: "me"), live], viewerId: "me").keys.sorted(),
                       ["S9"])
    }

    func testLiveStoryIdsAreOnlyMine() async throws {
        let stories = [try story("S1", owner: "me"), try story("S2", owner: "other")]
        XCTAssertEqual(NotificationsViewModel.liveStoryIds(stories, viewerId: "me"), ["S1"])
    }

    func testStoryRepliesRouteOpensSheet() async throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Notifications/NotificationsView.swift")
        XCTAssertTrue(view.contains("if case .storyReplies(let storyId) = target {\n            repliesStory = StoryRepliesTarget(storyId: storyId)"))
        XCTAssertTrue(view.contains(".sheet(item: $repliesStory) { target in\n            StoryRepliesLoader(storyId: target.storyId)"))
        XCTAssertTrue(view.contains("open(destination, fromPush: true)"), "通知を押して開いた回がシートを通らない")
        // 返信のシートが出たまま別の行き先へ行くときは閉じる（シートの下で積まれて見えない）
        let open = slice(view, from: "private func open(_ target:", to: "private var emptyState")
        XCTAssertTrue(open.contains("repliesStory = nil\n            opened = Self.box(for: target"))
        // 積む道には返信の一覧を置かない（自分の NavigationStack を持つので入れ子になる）
        let destination = slice(view, from: "extension NotificationsViewModel.Route: BoxedPage", to: "StoryRepliesSheet(")
        XCTAssertTrue(destination.contains("UserProfileView(userId: userId)"), "行き先を読み取れていない")
        XCTAssertFalse(destination.contains("StoryRepliesLoader"))
        let loader = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryRepliesSheet.swift")
        XCTAssertTrue(loader.contains("try await environment.stories.replies(id: storyId)"))
        XCTAssertTrue(loader.contains("BlockFilter.replies(fetched, blocked: hidden.blockedUserIds)"))
    }

    private func notifications(_ json: String) throws -> [AppNotification] {
        try JSONDecoder.api.decode([AppNotification].self, from: Data(json.utf8))
    }

    /// 🔴 **返信の一覧のシート・人のページでブロックして戻っても、お知らせにその人の行が残っていた**（2026-10-16）。
    /// ブロックで落としてから種類で絞る。送り手の無い行（メダル）は残す
    func testNotificationsDropBlockedSendersOnScreen() async throws {
        let rows = try notifications(#"[{"type":"storyreply","byId":"a","photoId":"S1","t":"4"},{"type":"like","byId":"a","photoId":"p1","t":"3"},{"type":"like","byId":"b","photoId":"p2","t":"2"},{"type":"badge","key":"first","tier":1,"t":"1"}]"#)
        XCTAssertEqual(NotificationsView.shown(rows, blocked: ["a"], filter: .all).map(\.byId), ["b", nil])
        XCTAssertEqual(NotificationsView.shown(rows, blocked: ["a"], filter: .like).map(\.byId), ["b"])
        XCTAssertEqual(NotificationsView.shown(rows, blocked: ["a"], filter: .comment).count, 0,
                       "ブロックした人の返信が「コメント」に残った")
        XCTAssertEqual(NotificationsView.shown(rows, blocked: [], filter: .comment).map(\.byId), ["a"])
        // 画面はこの関数を呼ぶだけ（自前で絞らない）
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Notifications/NotificationsView.swift")
        XCTAssertTrue(view.contains("Self.shown(model.rows, blocked: hidden.blockedUserIds, filter: filter)"))
        XCTAssertTrue(view.contains("Self.emptyIsTotal(rows: model.rows, blocked: hidden.blockedUserIds)"))
    }

    /// 空の画面の文言: 全部ブロックした人の行なら、どの種類を選んでいても「まだお知らせはありません」側
    func testNotificationsEmptyIsTotalAfterBlocking() async throws {
        let rows = try notifications(#"[{"type":"like","byId":"a","photoId":"p1","t":"2"},{"type":"comment","byId":"a","photoId":"p1","t":"1"}]"#)
        XCTAssertTrue(NotificationsView.shown(rows, blocked: ["a"], filter: .like).isEmpty)
        XCTAssertTrue(NotificationsView.emptyIsTotal(rows: rows, blocked: ["a"]),
                      "全員ブロック済みなのに「この種類のお知らせはありません」と言う")
        XCTAssertFalse(NotificationsView.emptyIsTotal(rows: rows, blocked: []))
        XCTAssertTrue(NotificationsView.emptyIsTotal(rows: [], blocked: []))
        // 「フォロー」が空でもほかの人の行が残っていれば「この種類が無い」側
        XCTAssertFalse(NotificationsView.emptyIsTotal(rows: rows, blocked: ["b"]))
    }

    /// 🔴 **ブロックの前に届いたプッシュを後で押すと、その人の写真・人のページへ進んでいた**（2026-10-16）
    func testPushTargetFromBlockedSenderDoesNotOpen() async throws {
        let follow = try XCTUnwrap(AppNotification.fromPush(["type": "follow", "byId": "a", "targetUserId": "a"]))
        let like = try XCTUnwrap(AppNotification.fromPush(["type": "like", "byId": "a", "photoId": "p1"]))
        let badge = try XCTUnwrap(AppNotification.fromPush(["type": "badge", "key": "first", "tier": "1"]))
        XCTAssertFalse(NotificationsView.opensPushTarget(follow, blocked: ["a"]))
        XCTAssertFalse(NotificationsView.opensPushTarget(like, blocked: ["a"]))
        XCTAssertTrue(NotificationsView.opensPushTarget(like, blocked: ["b"]))
        XCTAssertTrue(NotificationsView.opensPushTarget(badge, blocked: ["a"]), "送り手の無い通知まで止めた")
        // 押した通知の行き先を受け取るのはお知らせ画面だけで、そこで止める
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Notifications/NotificationsView.swift")
        let task = slice(view, from: ".task(id: router.openActivityRequests)", to: ".sheet(item: $repliesStory)")
        XCTAssertTrue(task.contains("Self.opensPushTarget(target, blocked: hidden.blockedUserIds),\n                  let destination = model.route(for: target)"))
    }

    // MARK: - 8. 文言

    func testWishlistEmptyDoesNotRepeatNothingYet() async throws {
        // いいねした写真の空の文は「いいね」と呼ぶ（「お気に入り」はもう使わない）
        let liked = try AppSources.code("Sources/JourneyPhoto/Features/Profile/FavoritesView.swift")
        XCTAssertTrue(liked.contains("まだいいねした写真がありません"))
        XCTAssertFalse(liked.contains("まだお気に入りがありません"))
        // 撮影地の頁の近くのスポットは、座標を `place` を作らずに取る
        let place = try AppSources.code("Sources/JourneyPhoto/Features/Spots/SpotDetailView.swift")
        XCTAssertTrue(place.contains("private var nearbyCoords: Photo.Coords? { linked.compactMap(\\.coords).first }"))
        XCTAssertTrue(place.contains("let coords = nearbyCoords"))
        XCTAssertFalse(place.contains("place.coords.map { \"near|"))
        XCTAssertFalse(MyPageEmpty.wishlistMessage.contains("まだありません"), "見出しと本文で「まだありません」を重ねた")
        let search = try AppSources.code("Sources/JourneyPhoto/Features/Search/SearchView+Sections.swift")
        XCTAssertTrue(search.contains("\"Browse by color\""))
        XCTAssertFalse(search.contains("colour"))
    }
}
