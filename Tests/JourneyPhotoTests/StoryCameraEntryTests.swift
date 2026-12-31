import XCTest
@testable import JourneyPhoto

/// ストーリーの撮影の入口（札 #500）。カメラの本物は実機で確かめる。
/// ここは、アイコン長押しを受けてよい条件と、設定ファイル（マイクの文言・項目）。撮る画面は `StoryCaptureTests`
final class StoryCameraEntryTests: XCTestCase {

    // MARK: - アイコン長押し

    /// ログイン済みで、タブが出ていて、ほかの画面が無いときだけ受ける。それまでは持ち越す
    func testShortcutIsAcceptedOnlyWhenTheAppIsSettled() {
        XCTAssertTrue(StoryCameraRules.canOpenCamera(signedIn: true, tabsShown: true, anotherScreenShown: false))
        XCTAssertFalse(StoryCameraRules.canOpenCamera(signedIn: false, tabsShown: true, anotherScreenShown: false),
                       "ログインしていないのに作る画面を開いている")
        XCTAssertFalse(StoryCameraRules.canOpenCamera(signedIn: true, tabsShown: false, anotherScreenShown: false))
        XCTAssertFalse(StoryCameraRules.canOpenCamera(signedIn: true, tabsShown: true, anotherScreenShown: true),
                       "投稿やお知らせの上に重ねて開いている")
    }

    func testSettleWaitCoversTheColdStartStall() {
        XCTAssertEqual(StoryCameraRules.settleWait(sinceLaunch: 0), StoryCameraRules.settleSeconds)
        XCTAssertEqual(StoryCameraRules.settleWait(sinceLaunch: 1.5), 0.5, accuracy: 0.001)
        XCTAssertEqual(StoryCameraRules.settleWait(sinceLaunch: 10), 0)
        XCTAssertEqual(StoryCameraRules.settleWait(sinceLaunch: -3), StoryCameraRules.settleSeconds, "時計が戻っても待ちが伸びない")
        XCTAssertGreaterThan(StoryCameraRules.settleSeconds, 1.6, "#435 の計測の最大の停止（1.6秒）より長く待つ")
    }

    @MainActor
    func testShortcutCenterCarriesOverAndDeliversOnce() async {
        let center = StoryShortcutCenter()
        XCTAssertFalse(center.pending)
        center.request()
        center.request() // 冷えた起動は AppDelegate と場面の係の両方から届く
        XCTAssertTrue(center.pending)
        XCTAssertEqual(center.requests, 1, "同じ依頼を2回数えて、開いたあとにもう一度開く")
        XCTAssertTrue(center.take(), "持ち越した依頼を受け取れない")
        XCTAssertFalse(center.take(), "二重に開く")
        XCTAssertFalse(center.pending)
    }

    // MARK: - 設定ファイル

    /// アイコン長押しの項目は project.yml に1つ、種類は決まりと同じ。題は英語版もある。拡張は足さない
    func testShortcutItemIsDeclaredAndLocalized() throws {
        let yml = try AppSources.text("project.yml")
        XCTAssertTrue(yml.contains("UIApplicationShortcutItems:"))
        XCTAssertTrue(yml.contains("UIApplicationShortcutItemType: \(StoryCameraRules.shortcutType)"),
                      "項目の種類が決まりとずれている（長押しを受けても開かない）")
        XCTAssertTrue(yml.contains("UIApplicationShortcutItemTitle: ストーリーを撮る"))
        XCTAssertTrue(try AppSources.text("Sources/JourneyPhoto/Resources/en.lproj/InfoPlist.strings")
            .contains("\"ストーリーを撮る\" = \"Shoot a story\";"), "英語の題が無い")
        XCTAssertTrue(try AppSources.text("Sources/JourneyPhoto/Resources/ja.lproj/InfoPlist.strings")
            .contains("\"ストーリーを撮る\""))
        XCTAssertFalse(yml.contains("AppIntents"), "拡張・インテントは足さない決め")
    }

    /// 動画に音を入れるのでマイクの文言が要る（審査官が読む）。日本語・英語・project.yml の3か所
    func testMicrophoneUsageDescriptionIsDeclared() throws {
        XCTAssertTrue(try AppSources.text("project.yml")
            .contains("NSMicrophoneUsageDescription: ストーリーの動画に音声を録音するために使います。"))
        XCTAssertTrue(try AppSources.text("Sources/JourneyPhoto/Resources/ja.lproj/InfoPlist.strings")
            .contains("\"NSMicrophoneUsageDescription\" = \"ストーリーの動画に音声を録音するために使います。\";"))
        let en = try AppSources.text("Sources/JourneyPhoto/Resources/en.lproj/InfoPlist.strings")
        XCTAssertTrue(en.contains("\"NSMicrophoneUsageDescription\" = \"Used to record sound for the videos you shoot for your story.\";"))
    }

    /// 現在地は撮影地の候補に使わない（位置情報の許可を増やさない）。カメラの画面は CoreLocation を読まない
    func testCameraDoesNotTouchLocation() throws {
        for path in ["Sources/JourneyPhoto/Features/Stories/StoryCaptureView.swift",
                     "Sources/JourneyPhoto/Services/StoryVideoPipeline.swift",
                     "Sources/JourneyPhoto/App/StoryShortcut.swift"] {
            let source = try AppSources.text(path)
            XCTAssertFalse(source.contains("CoreLocation") || source.contains("CLLocationManager"), path)
        }
    }

    /// 起動直後の受け口は、タブの選択（#435 の書き込み）に触らない
    func testShortcutDoesNotWriteTheTabSelection() throws {
        let source = try AppSources.text("Sources/JourneyPhoto/App/StoryShortcut.swift")
        XCTAssertFalse(source.contains("selection =") || source.contains("select("), "起動直後にタブの選択を書くと #435 と競う")
        let root = try AppSources.text("Sources/JourneyPhoto/App/RootView.swift")
        let start = try XCTUnwrap(root.range(of: ".modifier(StoryShortcutOpener("))
        let block = String(root[start.lowerBound...].prefix(500))
        XCTAssertFalse(block.contains("select("), "アイコン長押しの受け口がタブを切り替えている")
    }

    /// 作る画面の入口。**カメラを先頭に開くのはアイコン長押しの「ストーリーを撮る」だけ**（`RootView` の旗）。
    /// 2026-11-15（札 #627）: ホームの輪の「＋」とハイライトの「ストーリーを作る」は写真と動画の一覧から開く
    func testOnlyTheShortcutOpensTheCameraFirst() throws {
        let row = try AppSources.text("Sources/JourneyPhoto/Features/Stories/StoriesRow.swift")
        XCTAssertTrue(row.contains("NavigationStack { StoryComposerView() }"), "「＋」の入口が見つからない")
        XCTAssertFalse(row.contains("startsWithCamera"), "「＋」でカメラが先に開く（owner「カメラ起動しちゃう！」）")
        let highlight = try AppSources.text("Sources/JourneyPhoto/Features/Profile/HighlightEditorView.swift")
        XCTAssertFalse(highlight.contains("startsWithCamera"), "ハイライトの「ストーリーを作る」でカメラが先に開く")
        let root = try AppSources.text("Sources/JourneyPhoto/App/RootView.swift")
        XCTAssertTrue(root.contains("StoryComposerView(openDraft: openStoryDraftId, startsWithCamera: storyStartsWithCamera)"))
        // 旗を立てるのはアイコン長押しの受け口（`StoryShortcutOpener` の open）だけ
        let shortcut = try XCTUnwrap(root.range(of: ".modifier(StoryShortcutOpener("))
        let flagSet = try XCTUnwrap(root.range(of: "storyStartsWithCamera = CameraPicker.isAvailable"))
        XCTAssertGreaterThan(flagSet.lowerBound, shortcut.lowerBound, "長押し以外でカメラ先頭の旗を立てている")
        XCTAssertEqual(root.components(separatedBy: "storyStartsWithCamera = CameraPicker.isAvailable").count, 2)
    }

    func testCameraWaitsForTransitions() {
        XCTAssertTrue(StoryComposerView.cameraMayOpen(transitioning: false))
        XCTAssertFalse(StoryComposerView.cameraMayOpen(transitioning: true))
    }

    /// 場面の係は、冷えた起動(`willConnectTo`)と起動中(`performActionFor`)の両方を受ける
    func testSceneDelegateReceivesBothPaths() throws {
        let scene = try AppSources.text("Sources/JourneyPhoto/App/StoryShortcutScene.swift")
        XCTAssertTrue(scene.contains("scene(_ scene: UIScene, willConnectTo session: UISceneSession"))
        XCTAssertTrue(scene.contains("connectionOptions.shortcutItem"))
        XCTAssertTrue(scene.contains("windowScene(_ windowScene: UIWindowScene, performActionFor"))
        let delegate = try AppSources.text("Sources/JourneyPhoto/App/AppDelegate.swift")
        XCTAssertTrue(delegate.contains("configuration.delegateClass = StorySceneDelegate.self"))
    }
}
