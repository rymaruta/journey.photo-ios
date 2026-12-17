import XCTest

/// **メダルを回す全画面（`MedalViewerView`）を × で閉じると、元の画面に戻る**（2026-10-09）。
///
/// owner の報告（TestFlight 1.0.75 でも）: メダルを回す画面から戻れない。どこで起きたかは
/// 分かっていないので、開く経路 × 閉じ方3つを全部ここで流す。
///
/// 経路:
/// - shelf: マイページ → 名前の横（シート）→ バッジの棚 → メダルを押す
/// - nameSide: マイページ → 名前の横（シート）→ メダルを長押し
/// （プロフィールの編集 → 名前の横の経路は、2026-11-12 owner 案 A で編集の「バッジ」の節ごと外した）
///
/// 閉じ方: 開いてすぐ × / 回した後（払って2秒待つ）に × / 回している最中（払った直後）に ×
///
/// 🔴 **owner の実機の絵（2026-10-09）: 初期ユーザー（earlyUser）のメダルで、右上の × が画面に無く、
/// 中身が右へずれ、説明の1行が右端で切れていた。** 初期ユーザーだけに敷く後光（硬貨の 1.3 倍）が
/// 画面の幅を超え、組み全体が画面より広くなって × が画面の外へ押し出されていた。
/// だから試すのは初期ユーザーのメダル。比べるために段のあるメダル（都道府県）も1つ流す。
///
/// 見本の利用者は鍵を持たないので、持ち物は `-JPPreviewBadges`（Debug のみ・`PreviewSession.badges`）で渡す。
/// **全画面まで行けなかった回は飛ばす（skip）**——通信の都合で開けないのを「直っていない」と取り違えない。
/// 開けたのに × で戻れなければ落とす——それがこの試験の見張り。
final class MedalViewerTests: JPUITestCase {

    enum Route: String { case shelf, nameSide }
    enum Close: String { case immediately, afterSpin, whileSpinning }

    override func setUp() {
        continueAfterFailure = true
    }

    private static let previewUserId = "67d49a68-80f1-7083-b0e0-c767886ef868"
    /// 後光の出るメダル（owner の絵のもの）と、出ないメダル（比べる用）
    private static let haloKey = "earlyUser"
    private static let plainKey = "prefectures"
    /// 戻ったと見なすまで待つ上限（秒）。閉じる動きは 0.5 秒ほど。
    ///
    /// 2026-10-17（run 465）: アプリは閉じていたのに、全画面のメダルを描いている間の XCUITest の問い合わせが
    /// 1回 7.3 秒かかり、8 秒の待ちを使い切って「閉じない」と落ちた。問い合わせの遅さで落ちないよう 20 秒にし、
    /// 待ちは `waitForNonExistence`（消えたら即座に戻る）で。**本当に閉じないとき**は 20 秒たっても × が残るので落ちる
    private static let closeDeadline: TimeInterval = 20

    func testShelfCloseImmediately() throws { try run(.shelf, .immediately) }
    /// 比べる用: 後光の無いメダルは前から閉じられたか
    func testPlainMedalCloseImmediately() throws { try run(.nameSide, .immediately, key: Self.plainKey) }
    func testShelfCloseAfterSpin() throws { try run(.shelf, .afterSpin) }
    func testShelfCloseWhileSpinning() throws { try run(.shelf, .whileSpinning) }
    func testNameSideCloseImmediately() throws { try run(.nameSide, .immediately) }
    func testNameSideCloseAfterSpin() throws { try run(.nameSide, .afterSpin) }
    func testNameSideCloseWhileSpinning() throws { try run(.nameSide, .whileSpinning) }

    // MARK: - 流れ

    private func run(_ route: Route, _ close: Close, key: String = MedalViewerTests.haloKey) throws {
        let tag = "\(route.rawValue)-\(close.rawValue)-\(key)"
        let app = launch()
        let started = Date()
        guard open(route, key: key, in: app, tag: tag) else {
            shoot(app, "\(tag)-0-開けなかった")
            note("\(tag)-画面の木", app.debugDescription)
            throw XCTSkip("\(tag): メダルの全画面まで行けなかった（見本のデータ・通信）")
        }
        let closeButton = element(app, "medalViewer.close")
        guard closeButton.waitForExistence(timeout: 15) else {
            shoot(app, "\(tag)-1-全画面が出ない")
            note("\(tag)-画面の木", app.debugDescription)
            throw XCTSkip("\(tag): メダルを押したが全画面が出なかった")
        }
        note("\(tag)-開いた", String(format: "%.1fs hittable=%@ frame=%@", Date().timeIntervalSince(started),
                                   closeButton.isHittable.description, "\(closeButton.frame)"))
        shoot(app, "\(tag)-1-開いた")

        // × が画面（窓）の中にあり、押せること（owner の絵では画面の外へ押し出されていた）
        let window = app.windows.firstMatch.frame
        // 2026-12-02 判断（Mac run 2069）: × は 2026-11-14 から角の当たり（`cornerTapArea(.topTrailing)`）を持ち、読み上げの枠は
        // 当たりの形（右と上へ 60pt 四方）になる。run 2069 は枠 (384, 62, 60, 52) で、見た目の × は左下の 44 四方（右端 428）なのに、
        // 当たりの右の張り出し 16pt で窓（幅 440）の外と言っていた。`CornerTapArea` の注記どおり、見た目の枠で比べる
        let hit = closeButton.frame
        let visual = CGRect(x: hit.minX, y: hit.maxY - min(hit.height, 44), width: min(hit.width, 44), height: min(hit.height, 44))
        let frame = visual
        let inside = window.contains(visual)
        note("\(tag)-×の位置", "window=\(window) close=\(frame) inside=\(inside) hittable=\(closeButton.isHittable)")
        XCTAssertTrue(inside, "\(tag): × が画面の外にある（\(frame) / 画面 \(window)）")
        XCTAssertTrue(closeButton.isHittable, "\(tag): × が押せない")
        // 説明の文が画面の幅の中に収まっている（折り返さず右端で切れていた）
        // 2026-12-02: 説明の文は「横にスワイプすると裏返ります。」（「払う」をやめた）。見つからなければ落とす
        // （前は見つからないと黙って飛ばしていて、言葉が変わっても確かめが抜けたことに気づけなかった）
        let hint = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '横にスワイプすると'")).firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "\(tag): 説明の文「横にスワイプすると…」が無い")
        note("\(tag)-説明の位置", "hint=\(hint.frame)")
        XCTAssertTrue(window.contains(hint.frame), "\(tag): 説明の文が画面からはみ出している")

        let coin = element(app, "medalViewer.coin")
        switch close {
        case .immediately:
            break
        case .afterSpin:
            if coin.exists { coin.swipeLeft() } else { app.swipeLeft() }
            Thread.sleep(forTimeInterval: 2)
            shoot(app, "\(tag)-2-回した後")
        case .whileSpinning:
            if coin.exists { coin.swipeLeft(velocity: .fast) } else { app.swipeLeft(velocity: .fast) }
        }

        let tapStart = Date()
        closeButton.tap()
        let tapTook = Date().timeIntervalSince(tapStart)

        // 戻ったか: × が消え、元の画面の目印が見える
        let closed = closeButton.waitForNonExistence(timeout: Self.closeDeadline)
        let back = backMarker(route, key: key, in: app)
        let backVisible = back.waitForExistence(timeout: 3)
        note("\(tag)-閉じた結果", String(format: "tap=%.2fs closed=%@ back=%@", tapTook,
                                     closed.description, backVisible.description))
        shoot(app, "\(tag)-3-閉じた後")
        if !closed {
            // もう一度押して、押しても効かないのか・1回目が届かなかっただけかを書き残す
            let hittable = closeButton.isHittable
            if hittable { closeButton.tap() }
            Thread.sleep(forTimeInterval: 2)
            note("\(tag)-2回目", "hittable=\(hittable) stillOpen=\(closeButton.exists)")
            shoot(app, "\(tag)-4-2回目の後")
            note("\(tag)-画面の木", app.debugDescription)
        }
        XCTAssertTrue(closed, "\(tag): × を押してもメダルの全画面が閉じない")
        XCTAssertTrue(backVisible, "\(tag): 閉じた後に元の画面が見えない")
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication.jp()
        // 一巡（`ScreenshotTests`）と同じ立ち上げ方
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        // 初期ユーザー章の贈り物（`FoundingGiftGate`・全画面）は「受け取り済み」にして出さない。
        // 見本の利用者は章を持っていて、まだ名前の横に飾っていないと、新しいシミュレータの
        // 最初の3回の起動で全画面が上に被さり、タブも名前の行も押せなくなる（run 403）
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewBadges", "\(Self.plainKey):2,\(Self.haloKey):1"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        return app
    }

    /// 経路をたどってメダルの全画面を開く。途中で行き止まれば false
    private func open(_ route: Route, key: String, in app: XCUIApplication, tag: String) -> Bool {
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return false }
        tabBar.buttons.element(boundBy: 4).tap()

        // どちらの経路も、マイページの名前の行から名前の横（シート）を開く
        guard openNameSide(in: app, tag: tag) else { return false }
        shoot(app, "\(tag)-0-名前の横")

        switch route {
        case .shelf:
            let link = element(app, "nameSide.shelf")
            guard link.waitForExistence(timeout: 5) else { return false }
            if !link.isHittable { app.swipeUp(); _ = waitUntilHittable(link, timeout: 3) }
            guard link.isHittable else { return false }
            link.tap()
            let medal = element(app, "shelf.medal.\(key)")
            guard medal.waitForExistence(timeout: 15), medal.isHittable else { return false }
            shoot(app, "\(tag)-0-棚")
            medal.tap()
        case .nameSide:
            let badge = element(app, "nameSide.badge.\(key)")
            guard badge.waitForExistence(timeout: 15), badge.isHittable else { return false }
            badge.press(forDuration: 1.0)
        }
        return true
    }

    /// マイページの名前の行を押して、名前の横（シート）を開く。**押しても開かなければ押し直す（最大 3 回）**。
    ///
    /// 2026-12-17 判断（札 #805・Mac の run 2081 と 2091）: 小さい iPhone（SE 第3世代・375pt）の**最初の1件**
    /// （`testNameSideCloseAfterSpin`。名前順で先頭）だけ、名前の行を押しても名前の横が開かず（押してから 10〜12 秒、
    /// 画面の木にシートが無い）、`XCTSkip` で飛んでいた。同じ道の後ろの6件は同じ機種で通る。最初の1件だけの差は
    /// 「作ったばかりのシミュレータの最初の起動」（立ち上がりに 36 秒）で、マイページの中身が読み込み途中
    /// （画面の木で「行った県 0/47」のまま）に押していた、と見ている（**確かめていない**）。**行の位置が止まってから押し、開かなければ押し直し、
    /// 何回目で開いたか・行の枠・押せる状態を `MEDALREPRO` に残す**（押し直しで開けば、最初の押しが読み込みで
    /// 取りこぼされた証拠。3回押しても開かなければ本当に開かない）
    private func openNameSide(in app: XCUIApplication, tag: String) -> Bool {
        let nameLine = element(app, "mypage.nameLine")
        guard nameLine.waitForExistence(timeout: 20) else { return false }
        let save = element(app, "nameSide.save")
        for attempt in 1...3 {
            // 並びが止まる（枠が 0.4 秒たっても変わらない）まで待つ。読み込みで押し下げられている間に押すと外れる
            let settled = settle(nameLine, timeout: 6)
            let frame = nameLine.frame
            nameLine.tap()
            let opened = save.waitForExistence(timeout: 8)
            note("\(tag)-名前の行を押した", "attempt=\(attempt) settled=\(settled) frame=\(frame) hittable=\(nameLine.isHittable) opened=\(opened)")
            if opened { return true }
        }
        return false
    }

    /// 押せる形になるまで待つ（決まった秒数で寝ない）。なれば true
    private func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// 要素の枠が `interval` 秒のあいだ動かなくなるまで待つ（最長 `timeout` 秒）。止まれば true
    private func settle(_ element: XCUIElement, timeout: TimeInterval, interval: TimeInterval = 0.4) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var last = element.frame
        while Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(interval))
            let now = element.frame
            if now == last { return true }
            last = now
        }
        return false
    }

    /// 閉じた後に見えるはずの元の画面の目印
    private func backMarker(_ route: Route, key: String, in app: XCUIApplication) -> XCUIElement {
        switch route {
        case .shelf: return element(app, "shelf.medal.\(key)")
        case .nameSide: return element(app, "nameSide.save")
        }
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "medal-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func note(_ name: String, _ text: String) {
        print("MEDALREPRO \(name): \(text)")
        let a = XCTAttachment(string: text)
        a.name = "medal-\(name)"
        a.lifetime = .keepAlways
        add(a)
    }
}
