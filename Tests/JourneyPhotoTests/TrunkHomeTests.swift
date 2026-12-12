import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 旅のトランクの最初の画面（2026-12-12 案1「集める棚と飾る棚」・owner が選んだ。デザインの板の頁19）。
/// 2つの棚の6つのカード（置き場は状態で変えない）・真鍮の数・6つの状態・「回して見る」・圏外で前に読んだトランクを出す
final class TrunkHomeTests: XCTestCase {

    // MARK: 2つの棚

    /// 置き場は状態で変えない。6つは重ならず、目印も重ならない
    func testShelvesAreFixed() {
        XCTAssertEqual(TrunkHome.tiles(.collect, showsTags: true), [.gacha, .parts, .tags])
        XCTAssertEqual(TrunkHome.tiles(.decorate, showsTags: true), [.stick, .open, .models])
        XCTAssertEqual(TrunkHome.tiles(.collect, showsTags: false), [.gacha, .parts], "対応していないサーバーでタグを出す")
        XCTAssertEqual(TrunkHome.tiles(.decorate, showsTags: false), [.stick, .open, .models])
        let all = TrunkHomeShelf.allCases.flatMap { TrunkHome.tiles($0, showsTags: true) }
        XCTAssertEqual(Set(all), Set(TrunkHomeTile.allCases), "棚に無いカードがある")
        XCTAssertEqual(all.count, TrunkHomeTile.allCases.count, "同じカードが2つ並ぶ")
        let ids = all.map(TrunkHome.identifier) + [TrunkHome.postIdentifier, "trunk.allLabels", "trunk.spin.chip"]
        XCTAssertEqual(Set(ids).count, ids.count, "目印が重なる")
        XCTAssertEqual(TrunkHome.shelfTitle(.collect), "集める")
        XCTAssertEqual(TrunkHome.shelfTitle(.decorate), "飾る")
    }

    /// 真鍮の数は、やることがある所だけ（貼っていないラベル →「ラベルを貼る」、硬貨 →「カプセル」）
    func testBadgesOnlyWhereThereIsSomethingToDo() {
        let state = TrunkSample.state(isPro: false, coins: 3)
        XCTAssertEqual(TrunkHome.badge(.stick, state: state), state.pocket.count)
        XCTAssertEqual(TrunkHome.badge(.gacha, state: state), 3)
        for tile in [TrunkHomeTile.parts, .tags, .open, .models] {
            XCTAssertNil(TrunkHome.badge(tile, state: state), "\(tile) に数が付く")
        }
        let none = state.copy(pocket: [], coins: 0)
        XCTAssertNil(TrunkHome.badge(.stick, state: none), "手持ちが0なのに数が付く")
        XCTAssertNil(TrunkHome.badge(.gacha, state: none), "硬貨が0なのに数が付く")
    }

    func testTileWording() {
        let state = TrunkSample.state(isPro: false, coins: 3)
        XCTAssertEqual(TrunkHome.tileTitle(.gacha), "カプセル")
        XCTAssertEqual(TrunkHome.tileTitle(.parts), "部品箱")
        XCTAssertEqual(TrunkHome.tileTitle(.tags), TrunkTagText.title)
        XCTAssertEqual(TrunkHome.tileTitle(.stick), "ラベルを貼る")
        XCTAssertEqual(TrunkHome.tileTitle(.open), "ふたを開ける")
        XCTAssertEqual(TrunkHome.tileTitle(.models), "トランクの型")
        XCTAssertEqual(TrunkHome.tileValue(.gacha, state: state), "硬貨3枚")
        XCTAssertEqual(TrunkHome.tileValue(.stick, state: state),
                       "手持ち \(TrunkText.pocketCounter(count: state.pocket.count, limit: state.limit))")
        XCTAssertEqual(TrunkHome.tileValue(.open, state: state), "メダルと乗車券")
        XCTAssertEqual(TrunkHome.tileValue(.models, state: state), TrunkText.info(state.effectiveModel).name)
        let c = TrunkPartsBoxText.collected(state.ownedParts)
        XCTAssertEqual(TrunkHome.tileValue(.parts, state: state), "\(c.owned) / \(c.total)")
        XCTAssertEqual(TrunkHome.spinTitle, "回して見る")
        XCTAssertEqual(TrunkHome.postTitle, "写真を投稿する")
        XCTAssertEqual(TrunkHome.stuckCaption(10), "枚のラベル")
        // 「・」「·」で区切らない・「撮りどき」「捨てる」を出さない（CLAUDE.md の好み）
        var words = [TrunkHome.firstNote, TrunkHome.offlineSavedNote, TrunkHome.offlineRetry, TrunkHome.stillOffline,
                     TrunkHome.spinTitle, TrunkHome.spinLabel, TrunkHome.postTitle,
                     TrunkHome.stuckCaption(1), TrunkHome.countriesCaption(3), TrunkHome.countriesCaption(12),
                     TrunkHome.sinceCaption]
        words += TrunkHomeShelf.allCases.map(TrunkHome.shelfTitle)
        for tile in TrunkHomeTile.allCases {
            words += [TrunkHome.tileTitle(tile), TrunkHome.tileValue(tile, state: state),
                      TrunkHome.tileSpokenValue(tile, state: state)]
        }
        for word in words {
            XCTAssertFalse(word.contains("・") || word.contains("·"), "「\(word)」を中黒で区切っている")
            XCTAssertFalse(word.contains("撮りどき") || word.contains("捨て"), word)
        }
    }

    /// 数の行の言葉は数に合わせる（2026-12-12: 「10つの国と地域」「1 labels」を出さない）
    func testSummaryCaptionsFollowTheCount() {
        XCTAssertEqual(TrunkHome.countriesCaption(1), L("つの国と地域", "country or region"))
        XCTAssertEqual(TrunkHome.countriesCaption(9), L("つの国と地域", "countries & regions"))
        XCTAssertEqual(TrunkHome.countriesCaption(10), L("の国と地域", "countries & regions"))
        XCTAssertEqual(TrunkHome.countriesCaption(23), L("の国と地域", "countries & regions"))
        XCTAssertEqual(TrunkHome.stuckCaption(1), L("枚のラベル", "label"))
        XCTAssertEqual(TrunkHome.stuckCaption(2), L("枚のラベル", "labels"))
    }

    /// 0の国と地域、分からない年は数の行に並べない。貼ったラベルの数は一覧への入口なので残す
    func testSummaryHidesEmptyItems() {
        let none = TrunkText.Stats(stuck: 2, countries: 0, sinceYear: nil)
        XCTAssertFalse(TrunkHome.summaryShowsCountries(none))
        XCTAssertFalse(TrunkHome.summaryShowsSince(none))
        let some = TrunkText.Stats(stuck: 2, countries: 1, sinceYear: 2024)
        XCTAssertTrue(TrunkHome.summaryShowsCountries(some))
        XCTAssertTrue(TrunkHome.summaryShowsSince(some))
    }

    /// 読み上げは「21 / 108」を「108個中21個」の言い方にする（板の模型と同じ）
    func testTileSpokenValues() {
        let state = TrunkSample.state(isPro: false, coins: 3)
        let c = TrunkPartsBoxText.collected(state.ownedParts)
        XCTAssertEqual(TrunkHome.tileSpokenValue(.parts, state: state), L("\(c.total)個中\(c.owned)個", "\(c.owned) of \(c.total)"))
        XCTAssertEqual(TrunkHome.tileSpokenValue(.gacha, state: state), TrunkHome.tileValue(.gacha, state: state))
        for tile in TrunkHomeTile.allCases {
            XCTAssertFalse(TrunkHome.tileSpokenValue(tile, state: state).contains(" / "), "\(tile) の読み上げにスラッシュが残る")
        }
    }

    // MARK: 6つの状態

    @MainActor
    private func screen(_ home: String?, empty: Bool = false) async -> TrunkHomeScreen {
        let model = TrunkViewModel(preview: empty ? .empty : .sample, previewPro: false, previewCoins: nil, previewHome: home)
        await model.load(offline: false)
        return TrunkHome.screen(loading: model.phase == .loading, offline: model.phase == .offline,
                                showingSaved: model.showingSaved, state: model.state)
    }

    @MainActor
    func testSixStatesFromTheSamples() async {
        let labels = await screen(nil)
        XCTAssertEqual(labels, .labels)
        let coins = await screen("coins")
        XCTAssertEqual(coins, .coins)
        let none = await screen("none")
        XCTAssertEqual(none, .none)
        let first = await screen("first")
        XCTAssertEqual(first, .first)
        let loading = await screen("loading")
        XCTAssertEqual(loading, .loading)
        let offline = await screen("offline")
        XCTAssertEqual(offline, .offline(saved: true))
        XCTAssertEqual(TrunkHome.screen(loading: false, offline: true, showingSaved: false, state: nil), .offline(saved: false))
    }

    // MARK: 圏外: 前に読んだトランクを出す（無ければ今までどおり）

    private var session: URLSession!

    override func setUp() {
        super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        StubProtocol.reset()
    }

    override func tearDown() {
        StubProtocol.reset()
        super.tearDown()
    }

    @MainActor
    private func offlineModel() -> TrunkViewModel {
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!,
                            tokenProvider: StubTokenProvider(token: "t"), session: session)
        let model = TrunkViewModel(preview: nil)
        model.bind(TrunkService(api: api))
        StubProtocol.fail(with: URLError(.notConnectedToInternet))
        return model
    }

    @MainActor
    func testOfflineShowsSavedTrunkWhenWeHaveOne() async {
        let saved = TrunkSample.state(isPro: false)
        let model = offlineModel()
        await model.load(offline: true, saved: saved)
        XCTAssertEqual(model.phase, .loaded, "前に読んだトランクがあるのに「電波がありません」だけになる")
        XCTAssertTrue(model.showingSaved)
        XCTAssertEqual(model.state?.stuck.map(\.id), saved.stuck.map(\.id))
        XCTAssertNil(model.actionError, "上のお知らせに赤の一行を重ねている")
        // もう一度押しても読めない: 出したまま、赤の一行も出さない
        await model.load(offline: true, saved: saved)
        XCTAssertTrue(model.showingSaved)
        XCTAssertNil(model.actionError)
    }

    @MainActor
    func testOfflineWithoutSavedTrunkKeepsTheNoSignalScreen() async {
        let model = offlineModel()
        await model.load(offline: true, saved: nil)
        XCTAssertEqual(model.phase, .offline)
        XCTAssertFalse(model.showingSaved)
        XCTAssertNil(model.state)
    }

    /// 電波はあるのに読めない（サーバーの失敗）ときは、前に読んだトランクで隠さない
    @MainActor
    func testServerFailureIsNotHiddenBySavedTrunk() async {
        let model = offlineModel()
        await model.load(offline: false, saved: TrunkSample.state(isPro: false))
        XCTAssertFalse(model.showingSaved)
        if case .failed = model.phase {} else { XCTFail("失敗の画面にならない: \(model.phase)") }
    }

    /// 圏外で前に読んだトランクを出している間は、棚のカードも押せない（薄くし、読み上げでも淡色表示）
    func testShelvesAreDisabledWhileShowingSaved() throws {
        let main = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TrunkView.swift")
        XCTAssertTrue(main.contains("self.shelf(shelf, state: state, disabled: saved)"), "圏外の間もカードが押せる")
        XCTAssertTrue(main.contains("firstStep(disabled: saved)"), "圏外の間も「写真を投稿」が押せる")
        XCTAssertTrue(main.contains("""
                        .disabled(disabled)
                        .opacity(disabled ? Self.dimmed : 1)
"""), "カードが圏外の間も押せる、薄くならない")
        XCTAssertTrue(main.contains(".opacity(disabled ? Self.dimmed : 1)\n            .accessibilityIdentifier(TrunkHome.postIdentifier)"),
                      "「写真を投稿」とカードで薄さが割れている")
    }

    /// 電波が戻ったら読み直す（前に読んだトランク・「電波がありません」を出しているときだけ）
    func testReloadsWhenSignalComesBack() throws {
        XCTAssertTrue(TrunkHome.reloadsWhenBack(offline: false, showingSaved: true, phaseOffline: false))
        XCTAssertTrue(TrunkHome.reloadsWhenBack(offline: false, showingSaved: false, phaseOffline: true))
        XCTAssertFalse(TrunkHome.reloadsWhenBack(offline: true, showingSaved: true, phaseOffline: false), "圏外になったときに読み直す")
        XCTAssertFalse(TrunkHome.reloadsWhenBack(offline: false, showingSaved: false, phaseOffline: false), "読めている画面を読み直す")
        let main = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TrunkView.swift")
        XCTAssertTrue(main.contains(".onChange(of: connectivity.isOffline) { _, offline in"), "電波の見張りを使っていない")
        XCTAssertTrue(main.contains("guard TrunkHome.reloadsWhenBack(offline: offline, showingSaved: model.showingSaved,"))
    }

    // MARK: 初めて開いたときだけ揺らす（端末に1回）

    func testIntroPlaysOncePerDevice() throws {
        let suite = "TrunkHomeTests.intro.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertTrue(TrunkHome.takeIntro(defaults))
        XCTAssertFalse(TrunkHome.takeIntro(defaults), "2回目も揺れる")
        XCTAssertFalse(TrunkHome.introKey.contains("userId"), "人ごとの印にしない（端末に1回）")
    }

    // MARK: 「回して見る」の当たり

    /// 当たりが 44 ちょうどだと、置く位置の端数で 43.99999999999994 と測られて 44 を割った（Mac run 1765）。
    /// 端数で割れないよう 44 より 1 以上大きくし、画面はこの値で組む
    func testSpinChipTapHeightClearsMinimumWithMargin() throws {
        XCTAssertGreaterThanOrEqual(TrunkHome.spinChipTapHeight, 44 + 1, "「回して見る」の当たりが 44 ちょうど（端数で 44 を割る）")
        XCTAssertEqual(TrunkHome.spinChipFace, 32, "見た目の面は 32 のまま")
        let main = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TrunkView.swift")
        XCTAssertTrue(main.contains(".padding(.vertical, CGFloat(TrunkHome.spinChipTapInset))"), "「回して見る」の当たりを決まりの値で広げていない")
        XCTAssertTrue(main.contains("minHeight: CGFloat(TrunkHome.spinChipFace)"), "「回して見る」の面の高さを決まりの値で組んでいない")
    }

    // MARK: 画面の組み（Linux では描けないので書き方で見る）

    func testScreenLayout() throws {
        let main = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TrunkView.swift")
        XCTAssertFalse(main.contains("押すと手に取って回せます"), "「押すと手に取って回せます」の文が残っている")
        XCTAssertFalse(main.contains("最近貼ったラベル"), "最近貼ったラベルの段が残っている")
        XCTAssertTrue(main.contains("\"trunk.spin.chip\""), "「回して見る」が無い")
        XCTAssertTrue(main.contains("TrunkStuckLabelsView(labels: state.stuck)"), "「貼ったラベル」から一覧へ行けない")
        // 写真の無い画面の主ボタン: 真鍮の塗りに墨（板・CLAUDE.md の owner の好み）
        XCTAssertTrue(main.contains(".foregroundStyle(WebTheme.accentText)"))
        XCTAssertTrue(main.contains(".background(WebTheme.accentFill, in: Capsule())"))
        XCTAssertTrue(main.contains("minHeight: JPHeight.primaryButton"), "「写真を投稿」が 50 でない")
        // 圏外は前に読んだトランク（メモリの写し）を渡す
        XCTAssertTrue(main.contains("TrunkEntryStore.shared.state(for: $0)"))
        XCTAssertTrue(main.contains("await model.load(offline: connectivity.isOffline, saved: savedState)"))
        // 揺れは「動きを減らす」で止める
        XCTAssertTrue(main.contains("if !reduceMotion {"))
        // 「10枚のラベル ›」から貼ったラベルの一覧、2つの棚
        XCTAssertTrue(main.contains(".accessibilityIdentifier(\"trunk.allLabels\")"))
        XCTAssertTrue(main.contains("ForEach(TrunkHomeShelf.allCases, id: \\.self)"))
        XCTAssertTrue(main.contains(".accessibilityIdentifier(TrunkHome.postIdentifier)"))
        // 受け取りの設定は手持ちのラベルの画面へ移した（2026-12-12 案1）。手持ちのラベルは貼る画面の「一覧と設定」から
        XCTAssertFalse(main.contains("\"trunk.receive\""), "受け取りのスイッチがトランクの画面に残っている")
        let pocket = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TrunkPocketView.swift")
        XCTAssertTrue(pocket.contains(".accessibilityIdentifier(\"trunk.receive\")"), "受け取りのスイッチが無い")
        let stick = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TrunkStickView.swift")
        XCTAssertTrue(stick.contains(".accessibilityIdentifier(\"trunk.pocket\")"), "貼る画面から手持ちのラベルへ行けない")
        XCTAssertTrue(stick.contains("TrunkPocketView(model: model)"))
    }

    /// 見本の鍵は Debug だけ
    func testPreviewKeyIsDebugOnly() throws {
        XCTAssertNil(PreviewSession.trunkHome, "テストで見本が効いている")
        // UI テストの起動の引数（`-JPPreviewTrunkHome coins`）の名前で効く。トランクの見本で入っているときだけ
        PreviewDefaults.with(["JPPreviewTrunkHome": "coins"]) {
            XCTAssertNil(PreviewSession.trunkHome, "トランクの見本でないのに効いた")
        }
        PreviewDefaults.with(["JPPreviewTrunkHome": "coins", "JPPreviewTrunk": "YES", PreviewSession.defaultsKey: "me"]) {
            XCTAssertEqual(PreviewSession.trunkHome, "coins")
        }
    }
}
