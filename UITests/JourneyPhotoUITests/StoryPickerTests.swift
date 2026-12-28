import XCTest

/// **ストーリーで写真をライブラリから選んだら、「載せる」が押せるようになる**（2026-10-09）。
///
/// owner の報告（TestFlight 1.0.72・1.0.73）: ストーリーを作り、ライブラリから写真を選ぶと、
/// 投稿のボタンが灰色（押せない）のまま戻らない。ここで実際にシミュレータの写真の見本を選び、
/// 各段を撮り、「載せる」が決まった時間のうちに押せるようになるかを確かめる。
///
/// 写真を選ぶ画面（PHPicker）は別プロセスで、中が木（accessibility）に出ない回がある。
/// **選ぶ所まで行けなかった回は落とさない**（撮れる所まで撮り、何が見えたかを書き残して抜ける）。
/// 選べた後に押せないままなら落とす——それがこの試験の見張り。
final class StoryPickerTests: JPUITestCase {

    override func setUp() {
        continueAfterFailure = true
    }

    /// 巡回（`ScreenshotTests`）と同じ、鍵を持たないログインの利用者
    private static let previewUserId = "67d49a68-80f1-7083-b0e0-c767886ef868"

    /// 「載せる」が押せるようになるまで待つ上限（秒）。
    /// 読み込みの上限（1枚 60 秒）より短く——返らない読み込みを「待てば直る」と見逃さない
    private static let shareDeadline: TimeInterval = 30

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func note(_ name: String, _ text: String) {
        print("STORYREPRO \(name): \(text)")
        let a = XCTAttachment(string: text)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// 一巡と同じ立ち上げ方で、投稿の2択 →「ストーリー」まで。開けなければ nil
    private func openComposer() -> XCUIApplication? {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        // 初期ユーザー章の贈り物（`FoundingGiftGate`・全画面）は「受け取り済み」にして出さない。
        // 見本の利用者は章を持っていて、まだ名前の横に飾っていないと、新しいシミュレータの
        // 最初の3回の起動で全画面が上に被さり、タブも名前の行も押せなくなる（run 403）
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        // 落ちたとき、写真1枚ごとの「読み始め、届いた、整え終わり」の時刻を残す（どの段で止まったか・`StoryPickLoader`）
        enablePerfProbe(app)
        app.launch()
        attachPerfProbeOnFailure(app)

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return nil }
        tabBar.buttons.element(boundBy: 2).tap()
        let toStory = app.buttons["post.choice.story"].firstMatch
        guard toStory.waitForExistence(timeout: 5), toStory.isHittable else { return nil }
        toStory.tap()
        return app
    }

    /// 埋め込みの写真選びの初回に出る「写真へのプライベートアクセス」の「OK」。閉じたら true。
    ///
    /// 🔴 PR #201 の run（2026-10-09）: 案内は格子より遅れて出ることがあり、3秒待って見つからずに進むと、
    /// 印を付けるはずの押しが案内に吸われて「写真を選んでください」のまま落ちた。`timeout` まで見張る
    @discardableResult
    private func dismissPrivacyNotice(_ app: XCUIApplication, timeout: TimeInterval = 8) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            for label in ["OK", "了解"] {
                let ok = app.buttons[label].firstMatch
                if ok.exists, ok.isHittable {
                    ok.tap()
                    Thread.sleep(forTimeInterval: 1)
                    return true
                }
            }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return false
    }

    /// 写真の格子のマス（押す位置）。
    ///
    /// 🔴 run 362: 格子の写真は木に `Image`（`PXGGridLayout-Info`）で出るが **`isHittable` が偽**で、
    /// 枠も1枚目だけ外れた値（y=20）だった。**格子の組（`PXGGridLayout-Group`・3列）の枠から
    /// マスの真ん中を計算して、座標で押す**。シートの写真選びが重なっていれば、後ろ（最後の組）を使う
    private func pickerCells(_ app: XCUIApplication) -> [XCUICoordinate] {
        let groups = app.descendants(matching: .any).matching(identifier: "PXGGridLayout-Group")
        guard groups.count > 0 else { return [] }
        let group = groups.element(boundBy: groups.count - 1)
        guard group.exists else { return [] }
        let f = group.frame
        let columns = 3
        let side = f.width / CGFloat(columns)
        guard side > 20, f.height > 20 else { return [] }
        let rows = max(1, Int((f.height / side).rounded(.down)))
        let origin = app.coordinate(withNormalizedOffset: .zero)
        var cells: [XCUICoordinate] = []
        for row in 0..<rows {
            for col in 0..<columns {
                cells.append(origin.withOffset(CGVector(dx: f.minX + side * (CGFloat(col) + 0.5),
                                                        dy: f.minY + side * (CGFloat(row) + 0.5))))
            }
        }
        note("格子", "frame=\(f) rows=\(rows) cells=\(cells.count)")
        return cells
    }

    /// 「載せる」が押せるまで待つ。途中を撮る。押せたら秒数、押せなければ nil
    private func waitForShare(_ app: XCUIApplication, tag: String) -> TimeInterval? {
        let share = app.buttons["載せる"].firstMatch
        let start = Date()
        var shotAt: Set<Int> = []
        var log: [String] = []
        while Date().timeIntervalSince(start) < Self.shareDeadline {
            let t = Date().timeIntervalSince(start)
            let exists = share.exists
            let enabled = exists && share.isEnabled
            let value = exists ? String(describing: share.value ?? "") : "-"
            log.append(String(format: "%.1fs exists=%@ enabled=%@ value=%@", t,
                              exists.description, enabled.description, value))
            for mark in [1, 5, 15] where t >= Double(mark) && !shotAt.contains(mark) {
                shotAt.insert(mark)
                shoot(app, "\(tag)-待ち\(mark)秒")
            }
            if enabled {
                note("\(tag)-待ちの記録", log.joined(separator: "\n"))
                return t
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        shoot(app, "\(tag)-押せないまま\(Int(Self.shareDeadline))秒")
        note("\(tag)-待ちの記録", log.joined(separator: "\n"))
        note("\(tag)-画面の木", app.debugDescription)
        return nil
    }

    /// 写真を選ぶ段（埋め込みの格子）で `count` 枚に印を付け、「次へ（N枚）」で仕上げる段へ
    private func pickOnPickStage(count: Int, tag: String) {
        guard let app = openComposer() else {
            note("\(tag)-開けなかった", "投稿の2択からストーリーを開けなかった")
            return
        }
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "\(tag)-1-開いた")
        dismissPrivacyNotice(app)

        let next = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '次へ' OR label BEGINSWITH 'Next'")).firstMatch
        var photos = pickerCells(app)
        if photos.count < count {
            Thread.sleep(forTimeInterval: 3)
            photos = pickerCells(app)
        }
        guard photos.count >= count else {
            shoot(app, "\(tag)-2-写真が木に出ない")
            note("\(tag)-画面の木", app.debugDescription)
            return
        }
        for (i, photo) in photos.prefix(count).enumerated() {
            photo.tap()
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "\(tag)-2-印\(i + 1)枚目")
        }
        // 押しているあいだに案内が出て押しを吸った回は、閉じてから印を付け直す
        if !next.waitForExistence(timeout: 2), dismissPrivacyNotice(app, timeout: 1) {
            for (i, photo) in photos.prefix(count).enumerated() {
                photo.tap()
                Thread.sleep(forTimeInterval: 1)
                shoot(app, "\(tag)-2-印\(i + 1)枚目-付け直し")
            }
        }
        // 🔴 run 364: 格子に印（1・2・3）が付いても、下のボタンは「写真を選んでください」で押せないまま
        // だった（選択が `librarySelection` に渡らない）。それを見逃さないよう、ここは落とす
        guard next.waitForExistence(timeout: 5) else {
            shoot(app, "\(tag)-3-次へが出ない")
            note("\(tag)-次へが無い", app.debugDescription)
            XCTFail("\(count)枚に印を付けたのに、下のボタンが「次へ（\(count)枚）」にならない")
            return
        }
        note("\(tag)-次へ", "label=\(next.label) enabled=\(next.isEnabled)")
        XCTAssertTrue(next.label.contains("\(count)"), "印の数が「次へ」に出ない: \(next.label)")
        guard next.isEnabled else {
            shoot(app, "\(tag)-3-次へが押せない")
            XCTFail("\(count)枚に印を付けたのに「次へ」が押せない（\(next.label)）")
            return
        }
        next.tap()
        shoot(app, "\(tag)-3-次へを押した直後")

        let took = waitForShare(app, tag: "\(tag)-4")
        shoot(app, "\(tag)-5-おわり")
        XCTAssertNotNil(took, "\(count)枚を選んで「次へ」の後、\(Int(Self.shareDeadline))秒たっても「載せる」が押せない")
        if let took { note("\(tag)-押せるまで", String(format: "%.1f 秒", took)) }

        // 続けて、仕上げる段の「＋」→「ライブラリから選ぶ」（シートの写真選び）から1枚足す
        guard took != nil else { return }
        addFromLibrarySheet(app, tag: "\(tag)-6", before: count)
    }

    /// 仕上げる段の並びの「＋」→「ライブラリから選ぶ」で1枚足す。足した後も「載せる」が押せること。
    /// `before` は足す前に並んでいる枚数
    private func addFromLibrarySheet(_ app: XCUIApplication, tag: String, before: Int) {
        let plus = app.buttons["写真を追加"].firstMatch
        guard plus.waitForExistence(timeout: 5), plus.isHittable else {
            note("\(tag)-＋が無い", app.debugDescription)
            return
        }
        plus.tap()
        let library = app.buttons["ライブラリから選ぶ"].firstMatch
        guard library.waitForExistence(timeout: 5) else {
            shoot(app, "\(tag)-メニューが出ない")
            return
        }
        library.tap()
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "\(tag)-1-シートの写真選び")
        let photos = pickerCells(app)
        guard let photo = photos.first else {
            note("\(tag)-写真が木に出ない", app.debugDescription)
            return
        }
        photo.tap()
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "\(tag)-2-印")
        var added = false
        for label in ["追加", "Add", "完了", "Done"] {
            let done = app.navigationBars.buttons[label].firstMatch
            if done.exists, done.isHittable {
                done.tap()
                added = true
                break
            }
            let any = app.buttons[label].firstMatch
            if any.exists, any.isHittable {
                any.tap()
                added = true
                break
            }
        }
        note("\(tag)-追加を押せた", added.description)
        shoot(app, "\(tag)-3-追加の直後")
        // 🔴 **足した1枚が並びに出るのを待ってから**「載せる」を見る（2026-10-16）。前の写真だけで
        // 「載せる」は押せるので、待たないと読み込みの前に通ってしまい、足した1枚が届かなくても緑になった
        let addedShot = app.buttons["\(before + 1)枚目"].firstMatch
        guard addedShot.waitForExistence(timeout: Self.shareDeadline) else {
            shoot(app, "\(tag)-並びに出ない")
            note("\(tag)-並びに出ない", app.debugDescription)
            XCTFail("＋から1枚足したのに、\(Int(Self.shareDeadline))秒たっても並びに「\(before + 1)枚目」が出ない")
            return
        }
        let took = waitForShare(app, tag: "\(tag)-4")
        XCTAssertNotNil(took, "＋から1枚足した後、「載せる」が押せない")
    }

    func testPickOnePhotoEnablesShare() {
        pickOnPickStage(count: 1, tag: "90-ストーリー1枚")
        captureAudienceSheet(tag: "90-ストーリー1枚")
    }

    /// 「誰に見せる？」のシートの「撮影地の位置を付ける」（2026-10-18・投稿と同じ人ごとの覚え）。
    /// 出なければ撮らずに抜ける（この試験の決まり）。切り替えは押さない（値は人ごとに端末に残る）
    private func captureAudienceSheet(tag: String) {
        let app = XCUIApplication.jp()
        // 言葉ではなく印で探す（英語の端末でも見つかる）
        let audience = app.buttons["story.audience"].firstMatch
        guard audience.waitForExistence(timeout: 5), audience.isHittable else { return }
        audience.tap()
        let toggle = app.switches["story.attachLocation"].firstMatch
        guard toggle.waitForExistence(timeout: 5) else {
            shoot(app, "\(tag)-7-誰に見せる（切り替えが出ない）")
            return
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "\(tag)-7-誰に見せる（撮影地の位置を付ける）")
        // 親しい友達を選ぶと、人数の行と「変更」が出る（札 #1108）。撮ったらフォロワーに戻す
        let close = app.buttons["story.audience.closeFriends"].firstMatch
        XCTAssertTrue(close.exists, "「誰に見せる？」に親しい友達の行が無い")
        if close.exists, close.isHittable {
            close.tap()
            XCTAssertTrue(app.buttons["story.audience.edit"].firstMatch.waitForExistence(timeout: 5),
                          "親しい友達を選んでも、人を選びに行くボタンが出ない")
            shoot(app, "\(tag)-8-誰に見せる（親しい友達）")
            app.buttons["story.audience.followers"].firstMatch.tap()
        }
        let done = app.buttons["story.audience.done"].firstMatch
        if done.exists, done.isHittable { done.tap() }
    }

    func testPickThreePhotosEnablesShare() {
        pickOnPickStage(count: 3, tag: "91-ストーリー3枚")
    }
}
