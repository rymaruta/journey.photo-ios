import XCTest

/// **ストーリーで場所・文字などを入力した後、札を動かせるか**を数で測る（札 #499・2026-11-08）。
///
/// owner の報告（TestFlight 1.1.72 の実機）:「ストーリーで場所などを入力した後に、自由に場所（位置）を移動できない」。
/// 原因を推定で直さず（CLAUDE.md）、見えない要素 `story.probe`（`-JPPreviewStoryProbe YES`・`StoryComposeProbe`）の値と、
/// 札の画面上の枠（XCUI の `frame`）を、**動かす前と後に**読んで 1 行ずつ残す（`STORYMOVE …`）。
///
/// 測る相手（どれも 1 回の起動で 6 回ずつ、上下に交互に指で運ぶ）:
///  - `chip`: 右の「足す」の「撮影地」で入れた撮影地の札（写真の真ん中の左の、丸い札・`captionBlock` の中）
///  - `song`: 見本の曲の札（動かせる札の基準。ここが動かなければ操作の仕組みごと壊れている）
///  - `text` / `place`: 打ち終えた文字の札・スタンプのトレイから置いた「撮影地」の札（動かせる札）
///
/// 見本の写真と曲（`-JPPreviewStorySong`・通信しない）で開く。**作る画面まで行けなかった回は落とさない**
/// （`StoryCaptionTests` と同じ抜け方）。動かなかった相手があれば、全部測り終えてから 1 回だけ落とす。
final class StoryPlaceMoveTests: JPUITestCase {

    override func setUp() {
        continueAfterFailure = true
    }

    private static let previewUserId = "67d49a68-80f1-7083-b0e0-c767886ef868"
    /// 動いたとみなす移動量（pt）。指で 90pt 運ぶ
    private static let movedThreshold: CGFloat = 20
    private static let trials = 6

    private var misses: [String] = []

    // MARK: - 道具

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func log(_ line: String) {
        print("STORYMOVE \(line)")
        XCTContext.runActivity(named: "STORYMOVE \(line)") { _ in }
        let a = XCTAttachment(string: line)
        a.name = "STORYMOVE"
        a.lifetime = .keepAlways
        add(a)
    }

    private func probe(_ app: XCUIApplication) -> String {
        let element = app.descendants(matching: .any)["story.probe"].firstMatch
        guard element.exists else { return "story.probe が読めない" }
        return (element.value as? String) ?? "story.probe の値が空"
    }

    private func launch() -> XCUIApplication? {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewStorySong", "YES", "-story.songSticker.style", "glass"]
        app.launchArguments += ["-JPPreviewStoryProbe", "YES"]
        // 入口の案内・「指で動かす」の案内は出さない（押す所に被らないように）
        app.launchArguments += ["-story.captionHintShown", "YES"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return nil }
        tabBar.buttons.element(boundBy: 2).tap()
        let toStory = app.buttons["post.choice.story"].firstMatch
        guard toStory.waitForExistence(timeout: 5), toStory.isHittable else { return nil }
        toStory.tap()
        guard app.descendants(matching: .any)["story.songSticker"].firstMatch.waitForExistence(timeout: 20) else {
            shoot(app, "作る画面が開けない")
            return nil
        }
        // 2026-12-17 判断（札 #961）: 決まった 1 秒ではなく、曲の札が押せる形になるまで待つ（遅い Mac では 1 秒で足りない）
        _ = waitUntil(app.descendants(matching: .any)["story.songSticker"].firstMatch, "isHittable == true", timeout: 10)
        return app
    }

    /// 要素が述語を満たすまで待つ（決まった秒数で寝ない）。満たせば true
    private func waitUntil(_ element: XCUIElement, _ format: String, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// 条件が真になるまで、短い間隔で確かめ直す（最長 `timeout` 秒）。真になれば true
    private func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return condition()
    }

    /// 右の丸から道具を開き、押す先を返す（2026-12-21 案6: 写真の下の名前つきの札は無くなった）。
    /// 「文字」は丸を押して出る選択肢の「写真の上に文字を置く」、ほか（スタンプ・撮影地）は「足す」の一覧の行
    private func tool(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        let text = name == "文字"
        let rail = app.buttons[text ? "story.rail.text" : "story.rail.add"].firstMatch
        guard rail.waitForExistence(timeout: 5) else { return rail }
        rail.tap()
        let item = text ? "写真の上に文字を置く" : name
        return app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", item)).firstMatch
    }

    /// キーボードのピントを持つ要素（打つ欄）
    private func focusedField(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
    }

    /// 打つ画面に文字を入れて「完了」。入れられなければ false
    ///
    /// 2026-12-17 判断（札 #522・#961）: **キーボードが出ただけでは打たない。** 欄にピントが来てから打ち、打った字が
    /// 欄に入ったことを確かめる。入っていなければ（run 42886441355 は完了の後の札に `Texttest` が無く、`typing=0` で
    /// キーボードも残っていた）、ピントを取り直して 1 回だけ打ち直し、何が起きたかを `STORYMOVE` に残す
    private func typeAndDone(_ app: XCUIApplication, _ text: String) -> Bool {
        guard app.keyboards.firstMatch.waitForExistence(timeout: 8) else { return false }
        let field = focusedField(app)
        guard field.waitForExistence(timeout: 8) else {
            log("キーボードは出たが欄にピントが来ない(\(text)) kb=\(app.keyboards.count) probe=\(probe(app))")
            return false
        }
        func typedIn() -> Bool { (focusedField(app).value as? String)?.contains(text) == true }
        app.typeText(text)
        if !waitUntil(timeout: 3, typedIn) {
            log("打った字が欄に入らない(\(text)) value=\(keyboardFocus(app)) probe=\(probe(app))")
            if field.isHittable { field.tap() }
            _ = field.waitForExistence(timeout: 3)
            app.typeText(text)
            if !waitUntil(timeout: 3, typedIn) { log("打ち直しても欄に入らない(\(text)) value=\(keyboardFocus(app))") }
        }
        let done = app.buttons["story.typing.done"].firstMatch
        guard done.waitForExistence(timeout: 3) else { return false }
        done.tap()
        let tappedAt = Date()
        // 札 #522（2026-11-14）: 「完了」の後にキーボードが 6 秒で消えない回を数で見る。押した直後と、待ちが切れた時に、
        // アプリの記録（`typing.finish`・`typing.focus`・キーボードの `kb.*`・指の `touch.*`）と、キーボードの
        // ピントを持つ要素を残す。待ちの長さ（押してから 6 秒・記録を読んだ時間も含める）・落とし方は変えない
        log("完了を押した直後(\(text)) focus=\(keyboardFocus(app)) probe=\(probe(app))")
        let gone = NSPredicate(format: "exists == false")
        let keyboardGone = expectation(for: gone, evaluatedWith: app.keyboards.firstMatch)
        let result = XCTWaiter().wait(for: [keyboardGone], timeout: max(0.5, 6 - Date().timeIntervalSince(tappedAt)))
        if result != .completed {
            log("完了の後 6 秒でキーボードが消えない(\(text)) kb=\(app.keyboards.count) focus=\(keyboardFocus(app)) probe=\(probe(app))")
            shoot(app, "完了の後もキーボードが残る")
            XCTFail("「完了」を押して 6 秒たってもキーボードが消えない（\(text)）")
        }
        // 打つ画面が閉じて、作る画面に戻るまで待つ（前は 0.6 秒寝ていた）
        _ = done.waitForNonExistence(timeout: 5)
        return true
    }

    /// キーボードのピントを持つ要素（型・識別子・値の頭）。無ければ「なし」
    private func keyboardFocus(_ app: XCUIApplication) -> String {
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        guard focused.exists else { return "なし" }
        let value = String(((focused.value as? String) ?? "").prefix(20))
        return "\(focused.elementType.rawValue):\(focused.identifier):\"\(value)\""
    }

    private func element(_ app: XCUIApplication, label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// 相手を `trials` 回、上下に交互に運び、動いたかを 1 行ずつ残す
    ///
    /// `horizontal`: 横に運ぶ。**ほかの札と縦に重なる位置へ運ばない**ための向き。縦に運ぶと、運んだ先で別の札
    /// （文字・撮影地の札）の枠に重なり、次の回の指がそちらを掴む（Mac の run 42447081301:
    /// song(打った後) #1 は text@0.350 と song@0.385 が重なり、掴まれたのは text で 0.350→0.465 に動き、
    /// song は 0.385 のまま。ov.begin の kind=text が証拠）。札を動かせるかの測定が、札どうしの重なりで外れないようにする
    private func dragTrials(_ app: XCUIApplication, name: String, horizontal: Bool = false,
                            find: () -> XCUIElement) {
        var moved = 0
        for i in 0..<Self.trials {
            let target = find()
            guard target.exists else {
                log("\(name) #\(i) 要素が見つからない probe=\(probe(app))")
                continue
            }
            let before = target.frame
            let dy: CGFloat = (i % 2 == 0) ? -90 : 90
            let start = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let offset = horizontal ? CGVector(dx: dy, dy: 0) : CGVector(dx: 0, dy: dy)
            let end = start.withOffset(offset)
            // 2026-11-12: 空振りの回（run 1124）を数で見るため、運ぶ直前の前面（キーボード・アラート・シート）と
            // 指の始点・終点の画面座標、札の枠を残す。届き先はアプリの `touch.*`（`StoryTouchProbe`）で見る
            let front = "kb=\(app.keyboards.count) alerts=\(app.alerts.count) sheets=\(app.sheets.count)"
            let from = start.screenPoint, to = end.screenPoint
            let frame = "frame=\(Int(before.minX)),\(Int(before.minY)),\(Int(before.width))x\(Int(before.height))"
            start.press(forDuration: 0.1, thenDragTo: end)
            // 2026-12-17 判断（札 #961）: 決まった 0.7 秒ではなく、札が動き終えるまで（最長 3 秒）。動かなければ 3 秒で「動かない」と数える
            func delta() -> CGFloat {
                let f = find().frame
                return abs(f.midY - before.midY) + abs(f.midX - before.midX)
            }
            _ = waitUntil(timeout: 3) { delta() > Self.movedThreshold }
            let after = find().frame
            let didMove = delta() > Self.movedThreshold
            if didMove { moved += 1 }
            log("\(name) #\(i) dragDy=\(Int(dy)) before=\(Int(before.midX)),\(Int(before.midY)) after=\(Int(after.midX)),\(Int(after.midY)) moved=\(didMove) from=\(Int(from.x)),\(Int(from.y)) to=\(Int(to.x)),\(Int(to.y)) \(frame) \(front) probe=\(probe(app))")
        }
        log("\(name) 動いた回=\(moved)/\(Self.trials)")
        if moved < Self.trials { misses.append("\(name) \(moved)/\(Self.trials)") }
    }

    private func finish(_ app: XCUIApplication) {
        shoot(app, "終わり")
        XCTAssertTrue(misses.isEmpty, "動かせなかった相手: \(misses.joined(separator: ", "))")
    }

    // MARK: - 試験

    /// 右の「足す」の「撮影地」で撮影地を入れた後、その札と、曲の札を動かす
    func testMovesAfterPlaceTool() {
        guard let app = launch() else { return }
        log("開いた probe=\(probe(app))")
        dragTrials(app, name: "song(場所の前)") { app.descendants(matching: .any)["story.songSticker"].firstMatch }

        let placeTool = tool(app, "撮影地")
        guard placeTool.waitForExistence(timeout: 5) else { log("場所の道具が無い"); return }
        placeTool.tap()
        // 2026-11-14: 撮影地は候補つきの欄のシート（`StoryPlaceSheet`）。候補に無い名前は打って「決める」
        let field = app.textFields["story.place.field"].firstMatch
        guard field.waitForExistence(timeout: 5) else { log("撮影地の入力欄が出ない"); shoot(app, "入力欄なし"); return }
        if app.keyboards.firstMatch.waitForExistence(timeout: 3) {
            app.typeText("Capetest")
        } else {
            field.tap()
            field.typeText("Capetest")
        }
        app.buttons["story.place.set"].firstMatch.tap()
        _ = field.waitForNonExistence(timeout: 5)
        // 札が写真の上に出るまで待つ（前は 0.8 秒寝ていた）
        _ = element(app, label: "Capetest").waitForExistence(timeout: 5)
        log("場所を入れた probe=\(probe(app))")
        shoot(app, "場所を入れた")

        dragTrials(app, name: "chip(場所の道具)") { self.element(app, label: "Capetest") }
        dragTrials(app, name: "song(場所の後)") { app.descendants(matching: .any)["story.songSticker"].firstMatch }
        finish(app)
    }

    /// **「場所」で数文字打つと候補が出て、押すと撮影地に入りシートが閉じる**（2026-11-14 判断・`StoryPlaceSheet`）。
    /// 前は字を打つだけの窓で、地名を最後まで打って「決める」を押していた。
    /// 開いたらすぐ打てる（欄を押さない）・候補を押したら決まる（「決める」を押さない）まで、出なければ落とす
    func testPlaceToolPicksSuggestion() {
        guard let app = launch() else { XCTFail("作る画面まで行けない"); return }
        let placeTool = tool(app, "撮影地")
        XCTAssertTrue(placeTool.waitForExistence(timeout: 5), "場所の道具が無い")
        placeTool.tap()
        let field = app.textFields["story.place.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "場所を押しても候補つきの欄が出ない")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "開いてもすぐ打てない（キーボードが出ない）")
        // 欄を押さずに打つ（開いた時点で焦点が欄にある）。撮影スポットの英語の名前の頭（Takaya Shrine Hongu）
        app.typeText("Takaya Shr")
        let candidate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "観光スポット 高屋神社")).firstMatch
        let shown = candidate.waitForExistence(timeout: 20)
        shoot(app, "撮影地の候補")
        XCTAssertTrue(shown, "数文字打っても撮影スポットの候補が出ない")
        guard shown else { return }
        candidate.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "候補を押してもシートが閉じない")
        let chip = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "高屋神社")).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "候補を押しても撮影地に入らない probe=\(probe(app))")
        log("候補を選んだ probe=\(probe(app))")
        shoot(app, "候補を選んだ")
    }

    /// 文字・撮影地の札を打ち終えた後、その札と曲の札を動かす
    func testMovesAfterTypedOverlays() {
        guard let app = launch() else { return }
        log("開いた probe=\(probe(app))")

        let textTool = tool(app, "文字")
        guard textTool.waitForExistence(timeout: 5) else { log("文字の道具が無い"); return }
        textTool.tap()
        if typeAndDone(app, "Texttest") {
            log("文字を打ち終えた probe=\(probe(app))")
            dragTrials(app, name: "text(打った後)") { self.element(app, label: "Texttest") }
        } else {
            log("文字を打てなかった"); shoot(app, "文字を打てない")
        }

        let stickerTool = tool(app, "スタンプ")
        if stickerTool.waitForExistence(timeout: 5) {
            stickerTool.tap()
            let place = app.buttons["story.add.place"].firstMatch
            if place.waitForExistence(timeout: 5) {
                place.tap()
                if typeAndDone(app, "Pintest") {
                    log("撮影地の札を打ち終えた probe=\(probe(app))")
                    dragTrials(app, name: "place札(打った後)") { self.element(app, label: "Pintest") }
                } else {
                    log("撮影地の札を打てなかった"); shoot(app, "撮影地の札を打てない")
                }
            } else {
                log("トレイに撮影地が無い"); shoot(app, "トレイ")
            }
        }
        // 文字・撮影地の札が縦に並んだあとなので、曲の札は横に運ぶ(縦だと運んだ先で文字の札に重なり、そちらを掴む)
        dragTrials(app, name: "song(打った後)", horizontal: true) { app.descendants(matching: .any)["story.songSticker"].firstMatch }
        finish(app)
    }
}
