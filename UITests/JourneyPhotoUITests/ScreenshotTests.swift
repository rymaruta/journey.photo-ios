import XCTest
import CoreLocation
import UIKit

/// 各画面を撮る。
///
/// **見た目は Linux では一切確かめられない。** 手元にあるのは `Shims/` の
/// 模型で、修飾子は素通し＝配置も色も文字の折り返しも再現しない。
/// 実際に描かれた絵を見られるのは、CI の macOS ランナーで動く
/// シミュレータだけ。ここで撮って `.xcresult` に貼り、ワークフロー側が
/// 取り出す。
///
/// **落とさない。** 撮影は「確かめる」ものではなく「見る」ためのもの。
/// 1画面出なかったくらいで赤くすると、本来の見張り（`SmokeTests`）の
/// 結果が読めなくなる。出なかったところは撮らずに先へ進む。
final class ScreenshotTests: JPUITestCase {

    override func setUp() {
        continueAfterFailure = true
    }

    /// 絵を撮るときに「この人」として見る利用者。
    ///
    /// **公開 API が誰にでも返している値**（写真の行の `userId`）で、
    /// 資格情報ではない。この人の公開写真が本物のデータで並ぶので、
    /// マイページが**空の枠ではなく実物**で撮れる。
    private static let previewUserId = "67d49a68-80f1-7083-b0e0-c767886ef868"

    /// 入切の行（`JPToggleRow`）の枠を数で残す（2026-12-10・Mac run 2283 と 2289 で 36.67pt のまま直らなかった）。
    /// 識別子の要素、その識別子の入切、識別子の要素の中の入切、題の字の枠を1行に出す。押せる範囲（入切の枠）を返す
    @discardableResult
    private func measureToggleRow(_ app: XCUIApplication, id: String, title: String, tag: String) -> CGRect {
        let any = app.descendants(matching: .any)[id].firstMatch
        let toggle = app.switches[id].firstMatch
        let inner = any.switches.firstMatch
        let text = app.staticTexts[title].firstMatch
        let labelled = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        func frame(_ e: XCUIElement) -> String { e.exists ? "\(e.frame)" : "-" }
        let line = "measured toggleRow \(tag) id=\(frame(any)) idType=\(any.exists ? "\(any.elementType.rawValue)" : "-")"
            + " switch=\(frame(toggle)) innerSwitch=\(frame(inner)) titleText=\(frame(text)) titleLabel=\(frame(labelled))"
            + " labelledType=\(labelled.exists ? "\(labelled.elementType.rawValue)" : "-")"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
        return toggle.exists ? toggle.frame : any.frame
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        // **既定は「落ちた時だけ残す」。** これを付けないと緑の回には
        // 1枚も残らない（撮ったつもりで何も無い、がいちばん時間を捨てる）
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// **撮る画面まで届かなかったら落とす**（札 #531・2026-11-14）。前は撮るだけの試験が `guard … else { return }` で
    /// 抜けて黙って緑になり、run 42920469610 では SupporterCard・SearchGearCards が 1 枚も撮らずに緑だった。
    /// 止まった所（`step`）と、名指しした要素が在るか（`probes`）をログに出し、その時の画面と要素の木を残してから落とす
    private func unreached(_ app: XCUIApplication, _ step: String, probes: [String] = [],
                           file: StaticString = #filePath, line: UInt = #line) {
        let seen = probes.map { "\($0)=\(app.descendants(matching: .any)[$0].firstMatch.exists)" }.joined(separator: " ")
        let text = "[unreached] \(step)\(seen.isEmpty ? "" : " " + seen)"
        print(text)
        XCTContext.runActivity(named: text) { _ in }
        shoot(app, "届かない（\(step)）")
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "要素の木（\(step)）"
        tree.lifetime = .keepAlways
        add(tree)
        XCTFail("撮る画面まで届かない: \(text)", file: file, line: line)
    }

    /// **ホームの「いまの季節のスポット」の段を撮る**（2026-10-03・`HomeSpotShelfView`）。
    /// 札が画面の下に隠れていたら少しずつ送る（上限あり）。作例の写真は本文と Commons から来るので
    /// 少し待つ。段が出なければ撮らない（索引が取れない回・その季節の候補が無い回）。
    ///
    /// 🔴 **`swipeUp` は使わない・撮ったら上へ戻す。** 勢いで流れると、後の `20`・`21` が探す
    /// 1枚目の写真の位置が変わる（`feedPushes` の注記）。同じ短い引き（画面の 35%）で送り、
    /// 送った回数だけ逆に引いて戻す
    ///
    /// 2026-10-18: 札の下端の「行きたい」（`home.spotShelf.wish`）まで画面に入れて撮る
    /// （ボタンの位置・余白を写真で確かめる）。ボタンが無い版では札だけを待つ
    ///
    /// #417（2026-10-30）: 段は写真のはじめの3段の後ろへ移った。送る回数の上限を増やした。
    /// 札 #595（2026-11-13）: ホームは切り替えの無い1本の並び。下へ送った所でも**切り替えの札が出ない**ことと、
    /// 写真が続いていることを確かめる（前は「切り替えが見出しの下に留まる」を確かめていた）
    private func shootSpotShelf(_ app: XCUIApplication) {
        // 🔴 段は画面の下（約 1000pt）なので、**在って押せるまで送る**（先に待って見つからず黙って抜けていた・PR #422 の確かめ）。
        // 「行きたい」（札の下端）が在ればそれを、無ければ札を待つ
        let photo = app.buttons["home.spotShelf.card"].firstMatch
        let wish = app.buttons["home.spotShelf.wish"].firstMatch
        func shelfReady() -> Bool {
            let target = wish.exists ? wish : photo
            return target.exists && target.isHittable
        }
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        let high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        var pushes = 0
        while !shelfReady(), pushes < Self.shelfPushLimit {
            low.press(forDuration: 0.05, thenDragTo: high)
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        if shelfReady() {
            Thread.sleep(forTimeInterval: 4)
            shoot(app, "10d-ホーム（いまの季節のスポット・作例）")
        }
        // 下へ送った後も、写真が続き、切り替えの札は出ない。**段の無い日も確かめる**（数回は必ず送る）
        while pushes < Self.pinCheckPushes {
            low.press(forDuration: 0.05, thenDragTo: high)
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        XCTAssertFalse(app.buttons["home.feed.latest"].firstMatch.exists, "ホームに切り替えの札（新着）が出ている（札 #595 でやめた）")
        XCTAssertTrue(app.buttons["feed.photo"].firstMatch.exists, "下へ送ったら写真が無い")
        shoot(app, "10f-ホーム（下へ送った後・1本の並び）")
        for _ in 0..<pushes {
            high.press(forDuration: 0.05, thenDragTo: low)
            Thread.sleep(forTimeInterval: 1)
        }
    }

    /// 下へ送った所の確かめで、段が無い日でも必ず送る回数（1画面ぶんより下へ）
    private static let pinCheckPushes = 4

    /// 季節の段まで送る回数の上限（短い引き＝画面の 35%）。#417 で段が写真の5枚の後ろへ移ったので 3 から増やした
    private static let shelfPushLimit = 10

    /// **ホームの右上の見出し（探す・お知らせ・メニューのガラスの帯）を寄りで撮る**（2026-10-14）。
    /// 「デカすぎる」（owner）を 22pt → 19pt にしたので、前後の回で帯の高さ・絵の大きさを
    /// 見比べられるように、上のバーだけを切り出す。3つの押せる範囲（frame）も文で残す
    /// （帯の高さは絵より数字の方が比べやすい）。出なければ撮らない
    private func shootHeaderBand(_ app: XCUIApplication, tab: String = "10e-ホーム") {
        let bar = app.navigationBars.firstMatch
        guard bar.exists else { return }
        let shot = XCTAttachment(screenshot: bar.screenshot())
        shot.name = "\(tab)（右上の見出しの帯・寄り）"
        shot.lifetime = .keepAlways
        add(shot)
        let ids = ["header.messages", "header.notifications", "header.menu"]
        let lines = ids.map { id -> String in
            let button = app.buttons[id].firstMatch
            return button.exists ? "\(id): \(button.frame)" : "\(id): 無し"
        }
        let note = XCTAttachment(string: (["バー: \(bar.frame)"] + lines).joined(separator: "\n"))
        note.name = "\(tab)（見出しの寸法）"
        note.lifetime = .keepAlways
        add(note)
    }

    /// **撮影スポットのピンを撮る。** 公開済みのスポットは国内の4件だけで、
    /// 地図を開いた範囲（シミュレータの現在地＝パリ）には1本も出ない。名前で絞ると
    /// 地図がそのスポットへ寄るので、ピンと、押したときの札を撮る。
    /// 見つからなければ撮らない（名前と中身が食い違う絵は、無い絵より悪い）
    private func shootSpotPin(_ app: XCUIApplication) {
        // 検索が要る絵（13b・13c）と要らない絵（13d）を分ける。検索で撮れなかった回も
        // 13d は撮る（先に抜けると、撮れる絵まで黙って消えていた）
        shootSearchedSpot(app)
        shootMapFilter(app)
        // 「リストで見る」のシート（2026-12-11 札 #875 の案4）。撮ったら閉じる（あとの画面に持ち越さない）
        let list = app.buttons["map.listButton"].firstMatch
        if list.waitForExistence(timeout: 5) {
            list.tap()
            defer { closeMapList(app) }
            if app.buttons["map.spotRow"].firstMatch.waitForExistence(timeout: 10) {
                shoot(app, "13d-マップ（リストで見る・観光スポット）")
                let regions = app.buttons["map.list.regions"].firstMatch
                if regions.exists, regions.isHittable {
                    regions.tap()
                    Thread.sleep(forTimeInterval: 2)
                    shoot(app, "13d2-マップ（リストで見る・県ごと）")
                    let spots = app.buttons["map.list.spots"].firstMatch
                    if spots.exists { spots.tap() }
                    _ = app.buttons["map.spotRow"].firstMatch.waitForExistence(timeout: 10)
                }
                shootSpotLight(app)
            }
        }
    }

    /// 「リストで見る」のシートを閉じる（見出しの行のガラスの「閉じる」）。無ければ何もしない
    private func closeMapList(_ app: XCUIApplication) {
        let close = app.buttons["map.list.close"].firstMatch
        if close.waitForExistence(timeout: 3), close.isHittable { close.tap() }
        _ = close.waitForNonExistence(timeout: 5)
    }

    /// 種類の丸（2026-12-11 案4）。押すとチップの段が出る。撮ったら閉じる。出なければ撮らない
    private func shootMapFilter(_ app: XCUIApplication) {
        let filter = app.buttons["map.filter"].firstMatch
        guard filter.waitForExistence(timeout: 5), filter.isHittable else { return }
        // 地図の広さと浮かせた物の位置を数で残す（案4: 地図 約 770pt）
        let window = app.windows.firstMatch.frame
        let field = app.textFields["map.search"].firstMatch
        let list = app.buttons["map.listButton"].firstMatch
        let tabBar = app.tabBars.firstMatch
        let note = XCTAttachment(string: "window=\(window) search=\(field.frame) filter=\(filter.frame) "
            + "list=\(list.exists ? "\(list.frame)" : "無し") tabBar=\(tabBar.exists ? "\(tabBar.frame)" : "無し")")
        note.name = "13a-マップの寸法（地図は上端からタブの上まで）"
        note.lifetime = .keepAlways
        add(note)
        print("measured mapLayout \(note.name) window=\(window) search=\(field.frame) tabBar=\(tabBar.frame)")
        filter.tap()
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "13a-マップ（種類の段）")
        if filter.isHittable { filter.tap() }
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// **撮影スポットの「光の時刻」**（2026-10-03）。スポットの一覧の先頭の行から台帳の撮影スポットの画面
    /// （`OfficialSpotView`）を開き、日付の帯が画面の上の方に来るまで送って撮る。撮ったら一覧へ戻す。
    /// 「探す」の注目スポット（`search.spot`）は写真から導く撮影地の画面で、こちらの節は無い。
    /// 出なければ撮らない（この試験の決まり）
    private func shootSpotLight(_ app: XCUIApplication) {
        let row = app.buttons["map.spotRow"].firstMatch
        guard row.exists, row.isHittable else { return }
        row.tap()
        defer {
            // 一覧へ戻す（あとの画面に持ち越さない）
            goBack(app)
            Thread.sleep(forTimeInterval: 1)
        }
        // 画面の目印（`spot.official`）は ScrollView に付いていて中の要素に移ることがあるので、待つのは時間で
        Thread.sleep(forTimeInterval: 3)
        shootSpotTop(app)
        guard scrollToSpotLight(app) else { return }
        shoot(app, "13f-撮影スポット（光の時刻）")
        shootSpotSamples(app)
        shootSpotBottom(app)
    }

    /// **撮影スポットを下まで送ったとき、「このスポットの写真を投稿」がタブバーの上に出ているか**（2026-10-11）。
    ///
    /// 13g・13g2 は途中まで送った絵で、ボタンと「この場所の写真（0）」がタブバーの下に透けて見える
    /// （iOS 26 の浮いたタブバーは、送っている途中の中身を下に透かす）。下まで送り切ったときに
    /// ボタンの下端がタブバーの上端より上にあることを確かめ、その絵を撮る。
    /// ボタン・タブバーが見つからなければ撮らない（この試験の決まり）
    private func shootSpotBottom(_ app: XCUIApplication) {
        let post = app.buttons["spot.official.post"].firstMatch
        let tabBar = app.tabBars.firstMatch
        guard post.waitForExistence(timeout: 5), tabBar.exists else { return }
        // 送り切る（上限あり）。最後の1行（印の1行・無ければボタン）が動かなくなるまで
        var lastY = CGFloat.greatestFiniteMagnitude
        for _ in 0..<10 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            let y = post.frame.minY
            if abs(y - lastY) < 1 { break }
            lastY = y
        }
        guard post.exists else { return }
        XCTAssertLessThanOrEqual(post.frame.maxY, tabBar.frame.minY,
                                 "下まで送っても「このスポットの写真を投稿」がタブバーに掛かる: \(post.frame) / \(tabBar.frame)")
        shoot(app, "13g3-撮影スポット（下まで送った）")
    }

    /// **撮影スポットの頁の上（行動の札・2026-10-11）**。前提: 頁が開いて「行きたい」が出ている。
    /// 揃ったら、「行きたい」の右に「旅行プランに入れる」、その下に「経路」「地図で見る」「下見」があり、シェアは右上の1つだけ（違えば落とす）。
    /// 「地図で見る」を押して**アプリの中の地図**が出ることも見て撮り、頁へ戻す。
    /// 一覧の行（`map.spotRow`）から開くスポットは地図のピン＝座標があるので、2つの札は必ず出る
    private func shootSpotTop(_ app: XCUIApplication) {
        let wish = app.buttons["spot.official.wish"].firstMatch
        guard wish.waitForExistence(timeout: 5) else { return }
        shoot(app, "13e-撮影スポット（上・行動の札）")
        let toMap = app.buttons["spot.official.map"].firstMatch
        XCTAssertTrue(toMap.exists, "スポットの頁に「地図で見る」が無い")
        XCTAssertTrue(app.buttons["spot.official.directions"].firstMatch.exists, "スポットの頁に「経路」が無い")
        let trip = app.buttons["spot.official.trip"].firstMatch
        XCTAssertTrue(trip.exists, "スポットの頁に「旅行プランに入れる」が無い")
        // 主ボタンと副のボタンは同じ段、小さい札はその下の段（標準の字の大きさ）
        XCTAssertEqual(wish.frame.midY, trip.frame.midY, accuracy: 1, "「行きたい」と「旅行プランに入れる」が同じ段にない")
        XCTAssertGreaterThanOrEqual(toMap.frame.minY, wish.frame.maxY, "「地図で見る」が主ボタンの下の段にない")
        let shares = app.buttons.matching(NSPredicate(format: "label == %@", "共有"))
        XCTAssertEqual(shares.count, 1, "スポットの頁に共有が2つある")
        shootSpotLook(app)
        guard toMap.exists, toMap.isHittable else { return }
        toMap.tap()
        let screen = app.descendants(matching: .any).matching(identifier: "spot.official.mapScreen").firstMatch
        XCTAssertTrue(screen.waitForExistence(timeout: 5), "「地図で見る」がアプリの中の地図を開かない")
        XCTAssertEqual(app.state, .runningForeground, "「地図で見る」でアプリの外へ出た")
        guard screen.exists else { return }
        XCTAssertTrue(app.buttons["spot.official.mapScreen.directions"].firstMatch.exists, "地図の画面に「経路」が無い")
        // 地図のタイルとピンの写真を待つ
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "13g-撮影スポット（アプリの中の地図）")
        goBack(app)
        Thread.sleep(forTimeInterval: 1)
    }

    /// **「下見」**（2026-12-22）。「地図で見る」と同じ段にあり、押すと空から見た地図が全画面で出て、閉じると頁へ戻る。
    /// 「地上から」は Apple のマップに写真がある所だけなので、出たときだけ押して撮る（地図は `-JPNoSpotLookSpin` で回さない）
    private func shootSpotLook(_ app: XCUIApplication) {
        let entry = app.buttons["spot.official.look"].firstMatch
        XCTAssertTrue(entry.exists, "スポットの頁に「下見」が無い")
        guard entry.exists, entry.isHittable else { return }
        entry.tap()
        let close = app.buttons["spotLook.close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "「下見」が開かない")
        guard close.exists else { return }
        // 場所と地上の写真を探し終えるまで（上限 5秒ずつ）。無い所では出ないまま
        let ground = app.buttons["spotLook.side.ground"].firstMatch
        let hasGround = ground.waitForExistence(timeout: 12)
        shoot(app, "13h-観光スポット（下見、空から）")
        if hasGround {
            ground.tap()
            waitForPredicate(ground, "isSelected == true", timeout: 5)
            shoot(app, "13h2-観光スポット（下見、地上から）")
        }
        close.tap()
        XCTAssertTrue(waitUntilGone(close, timeout: 5), "「下見」が閉じない")
    }

    /// 観光スポットの頁で、「おすすめの時間」の札を画面に収める（日付の帯を真ん中へ寄せ、上の光の帯から下の注記まで1枚に入れる）。
    /// 帯が出なければ `false`（撮らない）
    private func scrollToSpotLight(_ app: XCUIApplication) -> Bool {
        let date = app.descendants(matching: .any).matching(identifier: "spot.official.light.date").firstMatch
        var swipes = 0
        while swipes < 6, !(date.exists && date.isHittable) {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            swipes += 1
        }
        guard date.exists, date.isHittable else { return false }
        date.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        Thread.sleep(forTimeInterval: 1)
        return true
    }

    /// **App Store 用の、日本の撮影スポットの絵**（2026-10-07・`Tools/store-screenshots.py` の材料）。
    /// 地図の札（鍋ヶ滝）から撮影スポットの画面を開き、上（70）と光の時刻（71）を撮って戻る。
    /// 一覧の先頭はシミュレータの現在地（パリ）に近いスポットになるので、ストアには使えない。
    /// 開けなければ撮らない（この試験の決まり）
    private func shootStoreSpot(_ app: XCUIApplication) {
        // **地図の札の「スポットを見る」からは開けなかった**（PR #171 の Mac の回で2回とも
        // 70・71 が欠けた）。13f が撮れている道——「スポット」の一覧の行（`map.spotRow`）——を使う。
        // 呼ぶのは「鍋ヶ滝」で絞っている間なので、一覧の先頭は鍋ヶ滝になる
        let list = app.buttons["map.listButton"].firstMatch
        guard list.waitForExistence(timeout: 5) else { return }
        list.tap()
        defer { closeMapList(app) }
        let row = app.buttons["map.spotRow"].firstMatch
        guard row.waitForExistence(timeout: 10), row.isHittable else { return }
        row.tap()
        defer {
            goBack(app)
            Thread.sleep(forTimeInterval: 1)
        }
        // 表紙の写真（作例）が読み込まれるのを待つ
        Thread.sleep(forTimeInterval: 5)
        // 開いたのが鍋ヶ滝でなければ撮らない（名前と中身が食い違う絵は、無い絵より悪い）
        let named = NSPredicate(format: "label CONTAINS %@", "鍋ヶ滝")
        guard app.staticTexts.matching(named).firstMatch.waitForExistence(timeout: 5) else { return }
        shoot(app, "70-ストア・撮影スポット（鍋ヶ滝）")
        if scrollToSpotLight(app) {
            shoot(app, "71-ストア・光の時刻（鍋ヶ滝）")
        }
    }

    /// **撮影スポットの作例**（Wikimedia Commons・2026-10-03）。光の時刻と同じ画面のまま下へ送り、
    /// 作例の帯（`spot.official.samples`）が出たら撮る。本文に `samples` の無いスポットでは出ないので撮らない
    /// （この試験の決まり）。戻るのは呼び出し元（`shootSpotLight` の defer）
    private func shootSpotSamples(_ app: XCUIApplication) {
        let credit = app.descendants(matching: .any).matching(identifier: "spot.official.sampleCredit").firstMatch
        var swipes = 0
        while swipes < 6, !(credit.exists && credit.isHittable) {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            swipes += 1
        }
        guard credit.exists, credit.isHittable else { return }
        // 出典の1行の当たりは 44pt 以上（押せるものの最小・2026-10-03）。
        // 端数（43.99999）は 44 と見る（同じファイルの 44pt の確かめと同じ決まり。
        // 2026-11-09 PR #509 の Mac で 43.999999999999886 が 44 未満として落ちた）
        XCTAssertGreaterThanOrEqual(credit.frame.height, 43.9, "作例の出典の当たりが 44pt 未満（\(credit.frame.height)）")
        XCTAssertGreaterThanOrEqual(credit.frame.width, 43.9, "作例の出典の当たりが 44pt 未満（\(credit.frame.width)）")
        // 写真が読み込まれるのを待つ（Commons の縮小版）
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "13g-撮影スポット（作例）")
        shootComposeGuide(app)
    }

    /// **作例を重ねて撮る**（2026-10-09・2026-10-17 から全員無料）。作例の帯の下の入口を押し、撮る画面を撮って閉じる。
    /// 開くのに鍵は要らない。起動の鍵（`-JPComposeGuidePreview`）は線を出すためだけ。シミュレータにカメラは無いので
    /// 映像の枠は「カメラを使えません」になる（下の黒い面・上の札・出典の行は板どおりに出る）。
    /// 2026-10-18: 鍵があるときは作例もその上に重ねる——横長の作例が開いたときから 90° 回って
    /// 縦の枠に収まっているか（`ComposeControls.autoRotation`）を、この絵で見る。
    /// 入口・画面が出なければ撮らない（この試験の決まり）
    private func shootComposeGuide(_ app: XCUIApplication) {
        let entry = app.buttons["spot.official.composeGuide"].firstMatch
        var swipes = 0
        while swipes < 2, !(entry.exists && entry.isHittable) {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            swipes += 1
        }
        guard entry.exists, entry.isHittable else { return }
        XCTAssertGreaterThanOrEqual(entry.frame.height, 44, "作例を重ねて撮るの入口が 44pt 未満")
        shoot(app, "13g2-撮影スポット（作例を重ねて撮るの入口）")
        entry.tap()
        // 🔴 **開いたら必ず閉じる。** 閉じられないと全画面のまま残り、あとの 14〜61 がこの画面の絵に
        // なる・消える（PR #195 の1回目: 閉じるボタンが見つからず、14 がこの画面だった）
        let close = app.buttons["composeGuide.close"].firstMatch
        let shutter = app.buttons["composeGuide.shutter"].firstMatch
        guard close.waitForExistence(timeout: 10) || shutter.exists else { return }
        // 作例のサムネが読み込まれるのを待つ
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "13h-作例を重ねて撮る")
        shootLandscapeSample(app)
        if close.exists, close.isHittable {
            close.tap()
        } else {
            // 板の閉じるの位置（左上 12pt・上 52pt・44pt の丸）を直に押す
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).tap()
        }
        Thread.sleep(forTimeInterval: 1)
        shootComposeGuideFromSecondSample(app)
    }

    /// **横長の作例が開いたときから 90° 回って縦の枠に収まる絵**（2026-10-18 owner「縦空くのは嫌」）。
    /// 右下の「作例を切り替える」で送り、回すボタンの値が「90度」になった作例で撮る
    /// （回す角度は作例の縦横から自動で決まる・`ComposeControls.autoRotation`）。
    /// 横長の作例が無い・切り替えが押せないスポットでは撮らない（この試験の決まり）
    private func shootLandscapeSample(_ app: XCUIApplication) {
        let rotate = app.buttons["composeGuide.rotate"].firstMatch
        let next = app.buttons["composeGuide.switch"].firstMatch
        func turned() -> Bool {
            guard rotate.exists, let value = rotate.value as? String else { return false }
            return value.hasPrefix("90")
        }
        var switches = 0
        while !turned(), switches < 6, next.exists, next.isHittable, next.isEnabled {
            next.tap()
            Thread.sleep(forTimeInterval: 1)
            switches += 1
        }
        guard turned() else { return }
        // 作例の写真が読み込まれるのを待つ（Commons の縮小版）
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "13h3-作例を重ねて撮る（横長の作例を回して収める）")
    }

    /// **作例の帯の2枚目を押して、その作例から撮る画面を開く**（2026-10-10・owner の報告「作例の1枚目しか
    /// 重ねられない」）。上の札が「作例 2 / N」になっていることを確かめて撮り、閉じる。
    /// 2枚目が無い・押せる所に無いスポットでは撮らない（この試験の決まり）
    private func shootComposeGuideFromSecondSample(_ app: XCUIApplication) {
        let cards = app.buttons.matching(identifier: "spot.official.sampleCard")
        guard cards.count >= 2 else { return }
        let second = cards.element(boundBy: 1)
        guard second.exists, second.isHittable else { return }
        second.tap()
        let close = app.buttons["composeGuide.close"].firstMatch
        guard close.waitForExistence(timeout: 10) else { return }
        // 札は必ず出る（作例が2枚以上ある）。出ているのに「作例 2」でなければ落とす
        let counter = app.descendants(matching: .any).matching(identifier: "composeGuide.counter").firstMatch
        XCTAssertTrue(counter.waitForExistence(timeout: 5), "撮る画面の上の札（作例の番号）が出ない")
        if counter.exists {
            // 読み上げは「<撮影地>、写真2枚目、全N枚」（`ComposeGuideText.counterAccessibility`）。
            // 2026-12-10 判断: 呼び名（2026-12-07 に「作例」→「写真」・札 #844）に頼らず、番号だけを見る（run 2299 で古い呼び名のまま落ちた）
            XCTAssertTrue(counter.label.contains("2枚目、全") || counter.label.contains(" 2 of "),
                          "2枚目の作例から開いていない: \(counter.label)")
        }
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "13h2-作例を重ねて撮る（2枚目から）")
        if close.isHittable {
            close.tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).tap()
        }
        Thread.sleep(forTimeInterval: 1)
    }

    /// 積んだ画面から1つ戻る（2026-10-03）。
    ///
    /// 🔴 **`navigationBars.buttons.element(boundBy: 0)` で戻らない。** 積んだ画面の下には地図の
    /// バーも残っていて、両方のバーのボタンがまとめて数えられる——1番目が地図の見出しの
    /// **お知らせのベル**（`header.notifications`）になり、押すとお知らせの札が開いたまま残った。
    /// その札がマイページを覆い、`14-マイページ` がお知らせの絵になり、15・20・21・30・31・
    /// 41・60・61 が黙って消えた（#148 から。PR の検証 run 8〜10）。
    ///
    /// 標準の戻るボタン（`BackButton`）→ 見出しのボタン（`header.*`）を除いた最初のボタン →
    /// 左端から払う、の順で戻る
    private func goBack(_ app: XCUIApplication) {
        let standard = app.navigationBars.buttons["BackButton"].firstMatch
        if standard.exists, standard.isHittable {
            standard.tap()
            return
        }
        let notHeader = NSPredicate(format: "NOT (identifier BEGINSWITH 'header.')")
        let other = app.navigationBars.buttons.matching(notHeader).firstMatch
        if other.exists, other.isHittable {
            other.tap()
            return
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
    }

    /// **写真のピンが地図に出ているか**を数えて残す（2026-10-02）。
    ///
    /// 「13-マップ」（パリ）で写真のピンが消えたように見えた回があった——丸い印は Apple の
    /// 名所の挿絵で、それが描かれる前に撮っていたと見られる（絵だけでは写真のピンと見分けにくい）。
    /// 印の目印（`map.photoPin`・束は `map.photoCluster`）で数えて、ログと添付に本数を書く。
    /// 1本も無ければ縮小を3回まで押して探し、見つかったら「13e」を撮る。
    ///
    /// **落とさない**（この試験の決まり）。本数は本番のデータと位置で変わるので、
    /// 0本を失敗にすると見張りが読めなくなる。0本のときは添付の本数で気づく
    private func shootPhotoPins(_ app: XCUIApplication) {
        // 地図はいつも出ている（2026-12-11 案4・一覧はシート）。開いていれば閉じる
        closeMapList(app)
        func count() -> Int {
            app.descendants(matching: .any).matching(identifier: "map.photoPin").count
                + app.descendants(matching: .any).matching(identifier: "map.photoCluster").count
        }
        let first = app.descendants(matching: .any).matching(identifier: "map.photoPin").firstMatch
        _ = first.waitForExistence(timeout: 5)
        var found = count()
        var zoomOuts = 0
        let zoomOut = app.buttons["縮小"].firstMatch
        while found == 0, zoomOuts < 3, zoomOut.exists, zoomOut.isHittable {
            zoomOut.tap()
            zoomOuts += 1
            Thread.sleep(forTimeInterval: 2)
            found = count()
        }
        print("ScreenshotTests: 写真のピン \(found) 本（縮小 \(zoomOuts) 回）")
        let note = XCTAttachment(string: "写真のピン（map.photoPin + map.photoCluster）: \(found) 本・縮小 \(zoomOuts) 回")
        note.name = "13e-写真のピンの本数"
        note.lifetime = .keepAlways
        add(note)
        if found > 0 {
            Thread.sleep(forTimeInterval: 2)
            shoot(app, "13e-マップ（写真のピン）")
        }
    }

    /// 名前で絞って、ピン（13b）と押したときの札（13c）を撮る
    private func shootSearchedSpot(_ app: XCUIApplication) {
        let field = app.textFields["map.search"].firstMatch
        guard field.waitForExistence(timeout: 5) else { return }
        field.tap()
        // 🔴 **焦点が来てから打つ。** 来ないまま `typeText` を呼ぶと XCTest は
        // 「keyboard focus が無い」を失敗として記録し、撮影ごと赤くなる（run 197・214。
        // 同じ木で緑の回もある）。来なければこのスポットの絵は撮らずに先へ進む
        guard waitForKeyboardFocus(field) else { return }
        field.typeText("鍋ヶ滝\n")
        Thread.sleep(forTimeInterval: 3)
        let pin = app.buttons["鍋ヶ滝"].firstMatch
        guard pin.waitForExistence(timeout: 10) else {
            // ピンが出なくても、絞りは解いてから戻る（13d・あとの画面に持ち越さない）
            let clear = app.buttons["消す"].firstMatch
            if clear.exists { clear.tap() }
            return
        }
        shoot(app, "13b-マップ（撮影スポットのピン）")
        pin.tap()
        if app.descendants(matching: .any).matching(identifier: "map.officialCard").firstMatch.waitForExistence(timeout: 5) {
            shoot(app, "13c-マップ（撮影スポットの札）")
            shootStoreSpot(app)
        }
        // 絞りを解いて、あとの画面に持ち越さない
        let clear = app.buttons["消す"].firstMatch
        if clear.exists { clear.tap() }
    }

    /// 入力欄にキーボードの焦点が来るまで待つ。来なければ押し直す（最長 `timeout` 秒）。
    ///
    /// 焦点は2通りで見る。`hasKeyboardFocus` は非公開の属性なので、**在るときだけ**読む
    /// （無い名前を KVC で読むと ObjC の例外でプロセスごと落ち、あとの絵が全部消える）。
    /// もう1つは公開の「キーボードが出ている」——出ていれば焦点はどこかの欄にある
    /// （画面に入力欄はこの1つだけ）。
    /// 焦点を奪う札（位置の許可）が遅れて出ていれば、ここで答える
    private func waitForKeyboardFocus(_ field: XCUIElement, timeout: TimeInterval = 6) -> Bool {
        let app = XCUIApplication.jp()
        func hasFocus() -> Bool {
            if field.responds(to: NSSelectorFromString("hasKeyboardFocus")),
               (field.value(forKey: "hasKeyboardFocus") as? Bool) == true {
                return true
            }
            return app.keyboards.firstMatch.exists
        }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if hasFocus() { return true }
            Thread.sleep(forTimeInterval: 1)
            if hasFocus() { return true }
            if XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.exists {
                answerLocationPrompt()
            }
            if field.isHittable { field.tap() }
        }
        // 最後の押し直しで来た分も数える
        Thread.sleep(forTimeInterval: 1)
        if hasFocus() { return true }
        // 撮らずに進む回は、焦点の見え方をログに残す（毎回ここに来るなら、見方が CI で効いていない）
        print("ScreenshotTests: 焦点が見えない（hasKeyboardFocus の有無=\(field.responds(to: NSSelectorFromString("hasKeyboardFocus")))・キーボード=\(app.keyboards.firstMatch.exists)）")
        return false
    }

    /// 位置の許可を、まだ聞かれていない状態に戻す。前に流れた試験が地図を開いたまま札に答えないと、
    /// 次の試験の操作で「許可しない」が押され、あとの試験でずっと現在地が取れない。
    /// 残った札を片付けるのが先（逆だと、その札がまた「許可しない」にされる）
    private func resetLocationPermission() {
        let left = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if left.exists {
            left.buttons.element(boundBy: 0).tap()
            _ = left.waitForNonExistence(timeout: 5)
        }
        XCUIApplication().resetAuthorizationStatus(for: .location)
    }

    /// **位置の許可の札に答える。** 地図は開いた最初の1回に現在地を取りにいく
    /// （2026-09-26〜）ので、初めて開くと iOS が許可を尋ねる。この札は
    /// アプリの外（SpringBoard）に出て、**残るとあとのタブが押せなくなる**。
    /// 「使用中は許可」を押す——既定の場所が現在地になる、いまの動きを撮るため
    private func answerLocationPrompt() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: 5) else { return }
        for label in ["アプリの使用中は許可", "Allow While Using App", "1度だけ許可", "Allow Once"] {
            let button = alert.buttons[label]
            if button.exists {
                button.tap()
                return
            }
        }
        // 文言が変わっていても札は残さない（残すと以降が全部撮れない）
        alert.buttons.element(boundBy: 0).tap()
    }

    /// **シミュレータに現在地を持たせる。** 持たせないと CI のシミュレータは
    /// 位置を返さず、地図は「現在地を探しています…」のまま写真に合わせた
    /// 絵になる（run 100）——既定の場所が現在地になる動きが絵で確かめられない。
    /// 場所はパリ（本番の写真がある所。ピンと現在地が同じ絵に入る）
    private func simulateLocation() {
        if #available(iOS 16.4, *) {
            XCUIDevice.shared.location = XCUILocation(
                location: CLLocation(latitude: 48.8566, longitude: 2.3522))
        }
    }

    func testCapturesEveryScreen() {
        // 2026-10-18 判断: この1本だけ時間の上限を 1200秒に上げる（実測 362〜462秒の約2.6倍）。
        // ほかの UI テストの既定は 300秒（`Tools/xcode-test.sh` の注記・上限の頭打ちも 1200秒）
        executionTimeAllowance = 1200
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        // **写真の出どころだけ本番に向ける。** テストは Debug＝staging 設定で
        // 走るが、staging には写真が1枚も無い（本番の写真はコピーしない方針）。
        // そのまま撮ると「No photos found.」ばかりで、人が見る画面の確認に
        // ならない。API とログインは staging のまま（ここでは誰もログインしない）
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        // **プロフィールも同じ本番から読む。** 巡回のビルドは Debug＝
        // `Config/Staging.xcconfig` なので、写真だけ本番・プロフィールは
        // staging という食い違った絵になっていた。staging にこの人は
        // 居ないので `/profile/{id}` が 404 になり、run 65 のマイページは
        // 本物の写真36枚の上に**「ユーザー」「名前を決めましょう」**が
        // 載っていた（この人の本当の名前は「丸田 竜平」）。
        //
        // **鍵は持たないままなので、叩けるのは公開の GET だけ**
        // （プロフィール・フォロー数・いいね数）。書き込む口は 401 で断られる。
        app.launchArguments += [
            "-JPUserApiBaseURL",
            "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com",
        ]
        // **日本語の端末として撮る。** CI のシミュレータは英語で、
        // そのまま撮ると「戻る」「キャンセル」など OS 側の文字まで英語になり、
        // 実際に人が見る画面と違う絵になる（アプリ自身の文字は日本語で固定）
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        // **マイページを撮るための、鍵を持たないログイン**（Debug のみ・
        // owner 承認済み・`AuthStore.restore()`）。トークンは1つも作らないので
        // 鍵の要る口は 401 になり、画面はその「取れなかった」側を出す
        // ——**嘘の中身は出ない**。渡す値は公開 API が返している `userId`
        // そのもので、資格情報ではない。
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        // 初期ユーザー章の贈り物（`FoundingGiftGate`・全画面）は「受け取り済み」にして出さない。
        // 見本の利用者は章を持っていて、まだ名前の横に飾っていないと、新しいシミュレータの
        // 最初の3回の起動で全画面が上に被さり、タブも名前の行も押せなくなる（run 403）
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        // **「作例を重ねて撮る」の線を、カメラの無いシミュレータでも出す鍵**（Debug のみ・`ComposeGuideAccess`）。
        // 撮る画面の絵（13h）を撮るため。2026-10-17 から全員無料なので、開くのに鍵は要らない
        app.launchArguments += ["-JPComposeGuidePreview", "YES"]
        // 撮る画面の構図は端末に覚える（`CompositionPreferences`）。前の試験で選んだ構図を引きずらないよう、
        // 13h は既定の三分割で撮る（2026-10-10）
        app.launchArguments += ["-journey-photo-composition-last", "thirds"]
        // ストーリー作成の入口の案内（端末に1回だけ・#404）は撮らない
        app.launchArguments += ["-story.captionHintShown", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) {
            shoot(app, "01-同意画面")
            agree.tap()
        }

        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20) else {
            shoot(app, "02-タブが出なかった")
            return
        }

        let names = ["ホーム", "探す", "投稿", "マップ", "マイページ"]
        // 中央（投稿）はシートが出るので、一巡の中では触らない
        for (index, name) in names.enumerated() where index < tabBar.buttons.count && index != 2 {
            if name == "マップ" { simulateLocation() }
            tabBar.buttons.element(boundBy: index).tap()
            if name == "マップ" { answerLocationPrompt() }
            // **マイページは上のバーを出さない**（板 05c）。バーを待つと 15 秒空振りする。
            // 見出しの「プロフィールを編集」を待つ（タブは読み込み中にも出ている）
            if name == "マイページ" {
                _ = app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 15)
            } else {
                _ = app.navigationBars.firstMatch.waitForExistence(timeout: 15)
            }
            // **少し待ってから撮る。** 写真は通信で来るので、描いた直後は
            // 枠だけの絵になる（それを「表示が壊れている」と読み違える）
            Thread.sleep(forTimeInterval: 3)
            // **出ているものを名前に書く。** マイページはログインしていない
            // 回に**ログイン画面**が出るので、そのまま「14-マイページ」と
            // 名付けると、見た人が「マイページはこういう画面だ」と誤読する
            // （run 55 までそうなっていた）
            // **種別を決め打ちしない。** `Form` は OS の版で `table` にも
            // `collectionView` にもなる（run 57 はここを外して、名前に
            // 何も付かなかった）。**どの種別でも拾う**
            let signedOut = app.descendants(matching: .any)
                .matching(identifier: "signin.form").firstMatch.exists
            shoot(app, "1\(index)-\(name)\(signedOut ? "（未ログイン＝ログイン画面）" : "")")
            // 見出しの帯はどのタブも同じ中身（2026-10-21）。探す・マップも寸法を残して見比べる
            if name == "ホーム" || name == "探す" || name == "マップ" { shootHeaderBand(app, tab: "1\(index)e-\(name)") }
            if name == "ホーム" {
                // 札 #595（2026-11-13 owner 決定）: 「おすすめ・フォロー中・新着」の切り替えはやめ、1本の並びにした。
                // 前は「新着」を押した直後（10b）と「フォロー中」が空の回（10c）を撮っていた。いまは札が無いことを確かめ、
                // フォロー中の人の新しい写真の段（`home.following`）が出ている日はそれを撮る。空の知らせは出た日だけ撮る
                for id in ["home.feed.recommended", "home.feed.following", "home.feed.latest"] {
                    XCTAssertFalse(app.buttons[id].firstMatch.exists, "ホームに切り替えの札（\(id)）が出ている")
                }
                XCTAssertFalse(app.buttons["home.exploreMap"].firstMatch.exists, "消したはずの「撮影地を探す」の札が出ている")
                if app.descendants(matching: .any)["home.following"].firstMatch.exists {
                    shoot(app, "10b-ホーム（フォロー中の人の新しい写真）")
                }
                if app.buttons["home.emptyAction"].firstMatch.exists {
                    shoot(app, "10c-ホーム（写真が無い日の次の行動）")
                }
            }
            if name == "ホーム" { shootSpotShelf(app) }
            if name == "探す" {
                let field = app.textFields["search.field"].firstMatch
                if field.exists, field.isHittable {
                    field.tap()
                    // 2026-11-20（札 #662）: 打っている間は結果を変えない。キーボードの「検索」で探す（押すとキーボードも閉じる）
                    field.typeText("zzzz-no-photo-result\n")
                    Thread.sleep(forTimeInterval: 2)
                    if app.buttons["search.emptyMap"].firstMatch.exists {
                        shoot(app, "11b-探す（0件から地図へ）")
                    }
                    // 🔴 **キーボードを閉じてから先へ進む**（2026-10-03・run 337 の絵 13・14 で確かめた）。
                    // 出たままだとタブの帯を覆い、「マップ」を押してもキーボードに当たり（13 が探す画面の
                    // まま）、右下の「マイページ」は🎤（音声入力）キーに当たって「Enable Dictation?」の札が
                    // 開いた。以降の操作が全部札に当たり、15・20・21・30・31・60・41 が黙って欠けていた。
                    // 「検索」（上の改行）で閉じた。焦点の無い `typeText` は失敗として記録されるので、ここでは打たない
                    // 消すボタンは入力欄の外にある自前のボタン（`search.clear`）。OS の「Clear text」は無い。
                    // 見つからなくても落とさない（この試験の決まり: 出なければ撮らないだけ）
                    let clear = app.buttons["search.clear"].firstMatch
                    if clear.waitForExistence(timeout: 3), clear.isHittable { clear.tap() }
                    // 閉じたのを確かめてからタブへ（閉じなければ待つだけ・落とさない）
                    let keyboardGone = NSPredicate(format: "count == 0")
                    _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: keyboardGone, object: app.keyboards)],
                                       timeout: 5)
                            }
            }
            if name == "マップ" {
                shootSpotPin(app)
                shootPhotoPins(app)
            }
        }

        // **マイページの下半分**（モック2）。ハイライトの輪・作品の格子・
        // 1画面に収まらないので、送ってもう1枚撮る。
        //
        // 🔴 **送れたときだけ撮る。** run 61 の `15-マイページ（下）` は
        // 14 と**同じ絵**だった——鍵なしログインでは作品の格子が出ないので
        // 中身が1画面に収まり、送っても動かない。「（下）」という名前で
        // 上と同じ絵を置くのは、名前と中身が食い違う絵の変種。
        //
        // 動いたかは**名前の付いた目印の位置**で見る（`profile.tab.trips`）。
        if tabBar.buttons.count > 4 {
            tabBar.buttons.element(boundBy: 4).tap()
            Thread.sleep(forTimeInterval: 3)
            let mark = app.buttons["profile.tab.trips"].firstMatch
            let before = mark.exists ? mark.frame.origin.y : nil
            app.swipeUp()
            Thread.sleep(forTimeInterval: 2)
            let after = mark.exists ? mark.frame.origin.y : nil
            if let before, let after, abs(before - after) > 1 {
                shoot(app, "15-マイページ（下）")
            }
        }

        // **旅を1冊開く。** 表紙・ページ・足取りは、開かないと絵にならない。
        //
        // 🔴 **位置で探さない。** run 60 はここで一覧の1つ目を位置で押して、
        // マイページの「投稿する」に当たり、**「30-旅の一冊」という名前で
        // 投稿の札を撮って**いた。同じ失敗は run 49（写真の詳細＝ログイン画面）・
        // run 55（マイページ＝ログイン画面）に続いて**3回目**。
        //
        // 名前の付いた入口だけを押し、**見つからなければ1枚も撮らない**
        // ——名前と中身が食い違う絵は、無い絵より悪い。
        if tabBar.buttons.count > 4 {
            tabBar.buttons.element(boundBy: 4).tap()
            Thread.sleep(forTimeInterval: 2)
            // 🔴 **上まで戻してから探す。** 1つ上の節（`15-マイページ（下）`）が
            // 画面を送りっぱなしにしていて、同じタブをもう一度押しても
            // **先頭には戻らない**（既に選ばれているタブの二度押しは
            // スクロールを戻すが、それは `List` / `ScrollView` の
            // `scrollToTop` が効く形のときだけ）。run 65 では `trips.entry` が
            // 画面の上に流れたままで `isHittable == false` になり、
            // **`30-旅の一冊` と `31-旅の足取り` が黙って消えた**
            // ——マイページに中身が出るようになった副作用で、run 64 までは
            // 送っても動かなかったので起きなかった。
            let tripsEntry = app.buttons["profile.tab.trips"].firstMatch
            var pullDowns = 0
            while tripsEntry.exists, !tripsEntry.isHittable, pullDowns < 4 {
                app.swipeDown()
                Thread.sleep(forTimeInterval: 1)
                pullDowns += 1
            }
            if tripsEntry.waitForExistence(timeout: 8), tripsEntry.isHittable {
                tripsEntry.tap()
                Thread.sleep(forTimeInterval: 4)
                let firstTrip = app.buttons["trips.book"].firstMatch
                // 旅の棚はタブの下に出る（整理案 05c でタブへ移した）。
                // **画面の下に隠れていたら1回だけ送る**
                if firstTrip.waitForExistence(timeout: 10), !firstTrip.isHittable {
                    app.swipeUp()
                    Thread.sleep(forTimeInterval: 2)
                }
                if firstTrip.waitForExistence(timeout: 10), firstTrip.isHittable {
                    firstTrip.tap()
                    Thread.sleep(forTimeInterval: 4)
                    shoot(app, "30-旅の一冊")
                    // **足取り（ルート図）が画面に収まるところまで送って撮る。**
                    // 板 03 に合わせてルート図は表紙のすぐ下へ移った（前は一番下）。
                    // 決め打ちで2回送ると通り過ぎて、名前と中身が食い違う。
                    // ルート図は2か所以上の旅にしか出ないので、無ければ数字の3枠で代える
                    let routeShown = app.descendants(matching: .any)["trips.route"].firstMatch
                    let target = routeShown.waitForExistence(timeout: 3)
                        ? routeShown
                        : app.descendants(matching: .any)["trips.stats"].firstMatch
                    // 下の余白はタブバーのぶん
                    let visibleBottom = app.windows.firstMatch.frame.maxY - 100
                    var pushes = 0
                    while target.exists, target.frame.maxY > visibleBottom, pushes < 3 {
                        app.swipeUp()
                        Thread.sleep(forTimeInterval: 1)
                        pushes += 1
                    }
                    Thread.sleep(forTimeInterval: 1)
                    shoot(app, "31-旅の足取り")
                    // **押し込めた回だけ戻る。** 旅が無い回に押すと、戻るではなく
                    // マイページの歯車（設定）に当たる（旅の一覧をタブへ畳んだので、
                    // 押し込み先が必ずあるとは限らなくなった）
                    if app.navigationBars.buttons.firstMatch.exists {
                        app.navigationBars.buttons.firstMatch.tap()
                    }
                }
                // **棚の下の「旅した場所」の地図**（2026-12-31）。旅の一冊から戻れなかった回は押せないので撮らない
                let places = app.descendants(matching: .any)["trips.places"].firstMatch
                let placesBottom = app.windows.firstMatch.frame.maxY - 100
                var placePushes = 0
                while places.exists, places.frame.maxY > placesBottom, places.frame.minY > 120, placePushes < 6 {
                    app.swipeUp()
                    placePushes += 1
                }
                if places.exists, app.buttons["profile.tab.trips"].firstMatch.isHittable {
                    shoot(app, "32-本棚の下の旅した場所の地図")
                }
                // **端末の写真の一冊の説明の札**（2026-10-16・写真の許可がまだのときだけ出る）。
                // 札は入口の行より上にあるので、押せる所まで戻して撮る。**許可のボタンは押さない**
                // （iOS の許可のダイアログが出て、後の節を覆う）。出なければ撮らない
                let deviceAllow = app.buttons["trips.deviceAllow"].firstMatch
                var allowPulls = 0
                while deviceAllow.exists, !deviceAllow.isHittable, allowPulls < 4 {
                    app.swipeDown()
                    Thread.sleep(forTimeInterval: 1)
                    allowPulls += 1
                }
                if deviceAllow.exists, deviceAllow.isHittable {
                    shoot(app, "33-端末の写真の一冊の説明")
                }
            }
        }

        // ギャラリーに戻って、1枚目の写真を開いたところ。
        //
        // 🔴 **この節を、旅の節を書き直したときに巻き添えで消していた**
        // （run 62 で `20-写真の詳細` と `21-人のページ` が丸ごと欠けた）。
        // 消えたことは**絵の枚数が減った**ことでしか分からない——
        // 巡回は「出なければ撮らない」ので、赤くもならない。
        tabBar.buttons.element(boundBy: 0).tap()
        Thread.sleep(forTimeInterval: 2)
        // **写真そのものを名指しで押す**（`feed.photo`）。
        // 位置で探していたときは、今日のテーマの「参加する」に当たって
        // **ログイン画面を「写真の詳細」として撮って**いた（run 49）。
        let firstPhoto = app.buttons["feed.photo"].firstMatch
        // **画面の下（タブバーの裏）に隠れていたら送る（上限あり・`21` と同じ考え）。**
        // ホームは写真の前に今日のテーマ・発見の節が並ぶので、1枚目がタブバーの裏に
        // 掛かって `isHittable == false` になり、`20` と `21` が**黙って欠けて**いた。
        // `swipeUp` は勢いで1枚目ごと画面の上へ流しうるので、勢いの付かない短い引き
        // （画面の 35% ぶん）で少しずつ送る
        //
        // **まだ作られていない間も送る**（2026-10-03）。写真の一覧は
        // `LazyVStack` の下の方（季節の段・入口・おすすめの横並びの下）にあり、画面の外では**要素が
        // まだ無い**ことがある。前は「在る・押せない」間だけ送っていたので、無いと送らずに抜けた。
        // 上限を広げ、在って押せるまで送る（run 316〜337 で欠けていた主な原因は 11b のキーボード）
        var feedPushes = 0
        while !(firstPhoto.waitForExistence(timeout: 2) && firstPhoto.isHittable), feedPushes < 8 {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            from.press(forDuration: 0.05, thenDragTo: to)
            Thread.sleep(forTimeInterval: 1)
            feedPushes += 1
        }
        if firstPhoto.waitForExistence(timeout: 10), firstPhoto.isHittable {
            firstPhoto.tap()
            Thread.sleep(forTimeInterval: 4)
            shoot(app, "20-写真の詳細")

            // 撮影地は1枚しかない場所でも必ず入口を持つ。スポット化できる地点は
            // spotLink、1枚だけなら placeLink。どちらでも「写真→場所」の流れを実画面で残す。
            let spotLink = app.buttons["photo.spotLink"].firstMatch
            let placeLink = app.buttons["photo.placeLink"].firstMatch
            let locationLink = spotLink.exists ? spotLink : placeLink
            if locationLink.waitForExistence(timeout: 3), locationLink.isHittable {
                locationLink.tap()
                Thread.sleep(forTimeInterval: 4)
                shoot(app, "20b-写真から撮影地へ")
                app.navigationBars.buttons.firstMatch.tap()
                Thread.sleep(forTimeInterval: 2)
            }

            // **写真から、次の旅へ**（2026-10-14）: 行き先の段（旅行プランに入れる・経路・いつ）。
            // 撮影地の無い写真では出ない——**出なければ撮らない**（この試験の決まり）。
            // 少しずつ送って見える位置まで出す（上限あり）
            let trip = app.descendants(matching: .any).matching(identifier: "photo.trip").firstMatch
            if trip.waitForExistence(timeout: 3) {
                var tripPushes = 0
                while !app.buttons["photo.trip.add"].firstMatch.isHittable, tripPushes < 3 {
                    let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                    let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
                    from.press(forDuration: 0.05, thenDragTo: to)
                    Thread.sleep(forTimeInterval: 1)
                    tripPushes += 1
                }
                let hasSpot = app.buttons["photo.trip.directions"].firstMatch.exists
                shoot(app, "20c-写真の詳細（行き先\(hasSpot ? "・撮影スポット" : "")）")
                // 撮影スポットの付いた写真なら、題の下の「観光スポット」の行からスポットの頁へ（本番にまだ少ない・出なければ撮らない）
                let guide = app.buttons["photo.spotGuide"].firstMatch
                if guide.exists {
                    app.swipeDown()
                    Thread.sleep(forTimeInterval: 1)
                    if guide.isHittable {
                        guide.tap()
                        if app.buttons["spot.official.wish"].firstMatch.waitForExistence(timeout: 10) {
                            Thread.sleep(forTimeInterval: 2)
                            shoot(app, "20d-写真から撮影スポットへ")
                        }
                        app.navigationBars.buttons.firstMatch.tap()
                        Thread.sleep(forTimeInterval: 2)
                    }
                }
            }

            // 「この写真を見て撮影」の行（2026-10-14）。元の写真が付いた写真はまだ少なく、口は本番に
            // まだ無いこともある——**出なければ撮らない**（この試験の決まり）。押して元の写真へ移るのも撮る
            let inspiredLine = app.buttons["photo.inspiredBy"].firstMatch
            // 送らない（このあとの作者の行を画面の外へ押し出さないため）。見えていなければ撮らない
            if inspiredLine.waitForExistence(timeout: 3) {
                if inspiredLine.isHittable {
                    shoot(app, "20e-写真の詳細（この写真を見て撮影）")
                    inspiredLine.tap()
                    Thread.sleep(forTimeInterval: 4)
                    shoot(app, "20f-元の写真へ")
                    app.navigationBars.buttons.firstMatch.tap()
                    Thread.sleep(forTimeInterval: 2)
                }
            }

            // **人のページ**（モック2 と同じ部品で組んである）。
            //
            // **画面の下に隠れていたら送る（上限あり）。** 作者の行は説明の
            // 後ろにあるので、長い説明の写真では画面の外（ログイン中は入力欄の下）
            // に出て `isHittable == false` になり、`21` が**黙って欠ける**
            let toAuthor = app.buttons["photo.author"].firstMatch
            revealAboveComposer(app, toAuthor)
            if toAuthor.waitForExistence(timeout: 5), toAuthor.isHittable {
                toAuthor.tap()
                Thread.sleep(forTimeInterval: 4)
                shoot(app, "21-人のページ（マイページと同じ部品）")
                // 見出しのフォロー一覧の丸は消した（2026-10-09）。一覧へは数の札から開く。
                // 未ログイン・0人のときは押せない札なので、出なければ撮らない
                let followers = app.descendants(matching: .any)["profile.count.followers"].firstMatch
                if followers.waitForExistence(timeout: 3), followers.isHittable {
                    followers.tap()
                    Thread.sleep(forTimeInterval: 3)
                    shoot(app, "21b-人のページの数の札からフォロワー一覧")
                    app.navigationBars.buttons.firstMatch.tap()
                    Thread.sleep(forTimeInterval: 1)
                }
            }
        }

        // **撮影スポットの画面**（モック5）。
        //
        // 🔴 **写真の詳細からは撮れない。** run 54 で試して撮れなかった
        // ——導線（`photo.spotLink`）が出るのは「開いた写真の撮影地に
        // 2枚以上ある」ときだけで、いちばん新しい写真の撮影地
        // （三条市, 日本）は1枚だった。**データ次第で出たり出なかったり
        // する入口では、絵は撮れない。**
        //
        // 「探す」の**注目スポットの札**は、写真の多い地点から順に並ぶ
        // （`DiscoverySections.popularSpots`）。先頭は必ず最多の地点なので、
        // 写真が2枚以上ある地点が1つでもあれば必ず出る。
        tabBar.buttons.element(boundBy: 1).tap()
        Thread.sleep(forTimeInterval: 4)
        let toSpot = app.buttons["search.spot"].firstMatch
        if toSpot.waitForExistence(timeout: 10), toSpot.isHittable {
            toSpot.tap()
            Thread.sleep(forTimeInterval: 4)
            shoot(app, "60-撮影スポット")
            app.swipeUp()
            Thread.sleep(forTimeInterval: 2)
            shoot(app, "61-撮影スポット（下）")
        }
        // **投稿の2択と、ストーリー作成**（モック4）。**巡回の最後に置く。**
        //
        // 🔴 run 58 はこれを途中に置いて落ちた——ストーリー作成は**覆う画面**で出る（当時はシート、
        // 2026-10-30 #406 から画面いっぱい）ので、閉じないまま次の手に進むと**タブの帯が覆われて**押せない
        // （`kAXErrorCannotComplete`。runs 46・47 と同じ形）。
        // 閉じる手を足すより、**後ろに何も無い場所に置く**方が確実。
        // 中央のタブは画面ではなく入口で、押すと2択の札が出る。
        // ログインしていない回に何が出るかも**そのまま撮る**
        // ——出ているものを名前に書く（「撮れなかった」を隠さない）
        if tabBar.buttons.count > 2 {
            tabBar.buttons.element(boundBy: 2).tap()
            Thread.sleep(forTimeInterval: 2)
            // 名前は App Store の絵の書き出し（`Tools/export-screenshots.sh`）の鍵なのでそのまま。2026-11-18 から中身は写真の一覧（案 B1）
            shoot(app, "40-投稿の2択")
            let toStory = app.buttons["post.choice.story"].firstMatch
            if toStory.waitForExistence(timeout: 5), toStory.isHittable {
                toStory.tap()
                Thread.sleep(forTimeInterval: 4)
                let signedOut = app.descendants(matching: .any)
                    .matching(identifier: "signin.form").firstMatch.exists
                shoot(app, "41-ストーリー作成\(signedOut ? "（未ログイン＝ログイン画面）" : "")")
            }
        }
    }

    /// **投稿画面から写真の編集へ入る口**（2026-10-03 owner「写真編集の仕方がわからなかった。
    /// どこから入るのか」）。帯のサムネの「編集」の札と、帯の下の「写真を編集」が見える1枚。
    ///
    /// **別の試験にしてある。** 投稿画面は札（sheet）で、書きかけがあると閉じるのに確認が要る——
    /// 一巡（`testCapturesEveryScreen`）の途中に置くと、閉じ損ねたときにあとの絵が全部消える。
    /// 🔴 **写真は見本の1枚を選んだ状態で開く**（`-JPPreviewUploadSample YES`・Debug のみ・2026-10-14）。
    /// 選ぶ画面（PHPicker）は別プロセスで、中の写真に触れない回が続き、run 428 まで 42〜45c が
    /// 1枚も撮れていなかった。見本が入らなかった回だけ、前の道（ライブラリから1枚選ぶ）を試す。
    /// どちらでも**出なければ撮らない**（この試験の決まり）
    func testCapturesUploadEditEntry() {
        let app = XCUIApplication.jp()
        // 一巡と同じ立ち上げ方（意味は `testCapturesEveryScreen` の注記）
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewUploadSample", "YES"]
        // 2026-11-16（A11）: 「最近使った撮影地」を2つ入れておく（位置の無い見本の写真に候補のチップが出る）
        app.launchArguments += ["-journey-photo-recent-places:\(Self.previewUserId)", "(\"鍋ヶ滝\", \"白石城\")"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return }
        tabBar.buttons.element(boundBy: 2).tap()
        // 2026-11-18（案 B1）: 下の「投稿」で写真の一覧が開き、見本の1枚（`-JPPreviewUploadSample`）はそのまま欄の段に入る
        // （前の選ぶシートの「写真を投稿」を押す手は無くなった）

        // 見本の1枚が帯に入れば、選ぶ画面を通らない
        let thumb = app.buttons["upload.thumb.0"].firstMatch
        if !thumb.waitForExistence(timeout: 15) {
            pickFirstLibraryPhoto(app)
        }
        captureUploadScreens(app, thumb: thumb)
    }

    /// 前の道: 帯の「追加」→「ライブラリから選ぶ」→ 1枚目（見本が入らなかった回だけ）
    private func pickFirstLibraryPhoto(_ app: XCUIApplication) {
        // 2026-10-03: 投稿画面は**開くと写真を選ぶ画面が自動で出る**（`UploadDetails.autoOpensLibrary`）。
        // 出るのを待ち、出なかった回（帯の「追加」がまだ押せる）だけ「追加」→「ライブラリから選ぶ」。
        // 未ログインの回はログイン画面で「追加」が無いので、ここで抜ける
        let add = app.descendants(matching: .any).matching(identifier: "upload.add").firstMatch
        guard add.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 2)
        if add.isHittable {
            add.tap()
            // 2026-11-12: 写真がまだ無いときの「写真を選ぶ」の大きな枠（`upload.add`）は、押すとすぐ選ぶ画面を開く。
            // 帯の「追加」（メニュー）のときだけ「ライブラリから選ぶ」を押す
            let library = app.buttons["ライブラリから選ぶ"].firstMatch
            if library.waitForExistence(timeout: 3) { library.tap() }
        }

        // 選ぶ画面の1枚目を選んで「追加」
        //
        // 🔴 run 37093238090 はここで落ちた——選ぶ画面は別プロセスで、中の写真がこちらの
        // 木（accessibility）に出てこない回がある。そのとき `images.firstMatch` は
        // **選ぶ画面の下に隠れた投稿画面の「曲（任意）」の `music.note`** を拾い、
        // 押せない（`Not hittable`）まま tap して試験ごと落ちた。
        // 下の画面の絵が先に並ぶこともあるので、**押せる最初の1枚**を探す。
        // 押せる1枚が見つからなければ撮らずに抜ける（この試験の決まり）
        let images = app.scrollViews.otherElements.images
        guard images.firstMatch.waitForExistence(timeout: 10) else { return }
        let candidates = images.allElementsBoundByIndex.prefix(30)
        guard let photo = candidates.first(where: { $0.exists && $0.isHittable }) else { return }
        photo.tap()
        for label in ["追加", "Add"] {
            let done = app.navigationBars.buttons[label].firstMatch
            if done.waitForExistence(timeout: 3) {
                done.tap()
                break
            }
        }
    }

    /// 42a・42a2（2026-11-16・使い勝手の見直し A11）: 見本の1枚は位置が無いので、撮影地の欄の下に
    /// 「写真に位置情報が無いので、入れてください」と候補のチップ（最近使った撮影地・起動の引数で2つ入れてある）。
    /// チップを1回押すと撮影地に入る（前は欄を押して字を打つ＝2回＋字）。数は文で残す（推定で直さない）
    private func capturePlaceChips(_ app: XCUIApplication) {
        let status = app.descendants(matching: .any)["upload.place.status"].firstMatch
        let chip = app.buttons["upload.place.chip"].firstMatch
        for _ in 0..<2 where !(chip.exists && chip.isHittable) {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        let line = "measured placeChips status=\(status.exists) label=\(status.exists ? status.label : "-") "
            + "chips=\(app.buttons.matching(identifier: "upload.place.chip").count) "
            + "chipFrame=\(chip.exists ? String(describing: chip.frame) : "-")"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
        XCTAssertTrue(status.exists, "位置の無い写真なのに、撮影地の欄の下の一言が出ない")
        guard chip.exists, chip.isHittable else { return XCTFail("候補のチップが出ない・押せない") }
        XCTAssertGreaterThanOrEqual(chip.frame.height, 44, "チップの当たりが 44pt 未満")
        shoot(app, "42a-投稿（撮影地の一言と候補のチップ）")
        chip.tap()
        let field = app.descendants(matching: .any)["upload.place"].firstMatch
        let deadline = Date().addingTimeInterval(5)
        var value = ""
        while Date() < deadline {
            value = (field.value as? String) ?? ""
            if value.contains("鍋ヶ滝") || value.contains("白石城") { break }
            Thread.sleep(forTimeInterval: 0.3)
        }
        let after = "measured placeChipPicked value=\(value) chipsLeft=\(app.buttons.matching(identifier: "upload.place.chip").count)"
        print(after)
        XCTContext.runActivity(named: after) { _ in }
        XCTAssertTrue(value.contains("鍋ヶ滝") || value.contains("白石城"), "チップを押しても撮影地に入らない（\(value)）")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "42a2-投稿（候補のチップを押した）")
        app.swipeDown()
        Thread.sleep(forTimeInterval: 1)
    }

    /// 42d〜42g（2026-12-26 owner 承認）: 位置の無い写真から見つけた撮影地の候補。探している間の薄い札 → 写真つきの札 →
    /// 打ってしぼる → 押すと入る。題の欄が動かないこと（薄い札と写真つきの札の高さが同じ）も数で見る
    func testCapturesPlaceCandidates() {
        let app = launchTrunk(["-JPPreviewUploadSample", "YES", "-JPPreviewPlaceCandidates", "YES",
                               "-\(CriticalFlowTests.postedCardHabitKey)", "0"])
        defer { app.terminate() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return XCTFail("下の札が出ない") }
        tabBar.buttons.element(boundBy: 2).tap()
        let title = app.textFields["upload.title"].firstMatch
        let searching = app.descendants(matching: .any)["upload.place.searching"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 20), "見本の写真が入らない")
        var before: CGFloat?
        if searching.waitForExistence(timeout: 3) {
            XCTAssertTrue(app.buttons["upload.submit"].firstMatch.isEnabled, "探している間に投稿できない")
            before = title.frame.minY
            shoot(app, "42d-投稿（撮影地を探している）")
        }
        let card = app.buttons["upload.place.card"].firstMatch
        guard card.waitForExistence(timeout: 25) else { return XCTFail("候補の札が出ない") }
        waitUntilStill(card)
        if let before { XCTAssertEqual(title.frame.minY, before, accuracy: 1, "候補が出たときに題の欄が動いた") }
        XCTAssertFalse(app.buttons["upload.place.askAI"].firstMatch.exists, "端末の中で見つかったのに、AI に見せる口が出た")
        shoot(app, "42e-投稿（写真から見つけた候補）")

        let place = app.textFields["upload.place"].firstMatch
        place.tap()
        place.typeText("沖縄")
        pollUntil(timeout: 5, what: "沖縄の札だけになる") { card.exists && card.label.contains("沖縄") }
        shoot(app, "42f-投稿（候補を打ってしぼる）")
        let narrowed = app.buttons["upload.place.card"].firstMatch
        guard narrowed.waitForExistence(timeout: 5) else { return XCTFail("打った字に合う候補が残らない") }
        narrowed.tap()
        let change = app.buttons["upload.place.change"].firstMatch
        XCTAssertTrue(change.waitForExistence(timeout: 5), "候補から入れた一言が出ない")
        XCTAssertNotEqual(place.value as? String, "沖縄")
        shoot(app, "42g-投稿（候補から入れた）")
        change.tap()
        XCTAssertTrue(app.buttons["upload.place.card"].firstMatch.waitForExistence(timeout: 5), "「変える」で札に戻らない")
    }

    /// 42i〜42k（2026-12-26 owner 採用）: 下書きの間に見つけた撮影地の候補。格子の上の帯 → 行の「撮影地の候補が◯つあります」→
    /// 開くと札が並んでいる
    func testCapturesDraftPlaceCandidates() {
        let app = launchTrunk(["-JPPreviewDrafts", "YES", "-JPPreviewPlaceCandidates", "YES"])
        defer { app.terminate() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return XCTFail("下の札が出ない") }
        tabBar.buttons.element(boundBy: 4).tap()
        let tile = app.buttons["mypage.drafts"].firstMatch
        guard tile.waitForExistence(timeout: 15) else { return XCTFail("下書きの枠が出ない") }
        tile.tap()
        let found = NSPredicate(format: "label CONTAINS %@", "撮影地の候補が")
        let cell = app.buttons.matching(identifier: "drafts.cell").matching(found).firstMatch
        guard cell.waitForExistence(timeout: 25) else { return XCTFail("候補の見つかった下書きが無い") }
        shoot(app, "42i-下書きの一覧（格子と、候補の帯）")
        app.buttons["drafts.layout.rows"].firstMatch.tap()
        let row = app.buttons.matching(identifier: "drafts.row").matching(found).firstMatch
        let hasRow = row.waitForExistence(timeout: 5)
        if hasRow { shoot(app, "42j-下書きの一覧（行と、候補の数）") }
        // 表示の形は端末が覚えるので、落ちる前に格子へ戻す（あとの `testCapturesDrafts` は格子から始まる）
        app.buttons["drafts.layout.grid"].firstMatch.tap()
        XCTAssertTrue(hasRow, "行に候補の数が出ない")
        guard cell.waitForExistence(timeout: 5) else { return XCTFail("格子に戻らない") }
        cell.tap()
        guard app.buttons["upload.place.card"].firstMatch.waitForExistence(timeout: 20) else {
            return XCTFail("下書きを開いても候補が並んでいない")
        }
        waitUntilStill(app.buttons["upload.place.card"].firstMatch)
        XCTAssertTrue(app.staticTexts["下書きの間に見つけた候補です。合えば押してください"].firstMatch.exists,
                      "下書きの間に見つけた候補を使わず、探し直している")
        shoot(app, "42k-投稿（下書きの間に見つけた候補）")
    }

    /// 42l・42m（2026-12-26 owner 承認）: 端末の中で分からなかった写真の「AI に写真を見せて探す」→ はじめに1回だけ聞く画面 →
    /// 許すと AI の候補の札。答えは見本で、サーバーへは送らない
    func testCapturesPlaceAskAI() {
        let app = launchTrunk(["-JPPreviewUploadSample", "YES", "-JPPreviewPlaceAsk", "YES",
                               "-\(CriticalFlowTests.postedCardHabitKey)", "0"])
        defer { app.terminate() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return XCTFail("下の札が出ない") }
        tabBar.buttons.element(boundBy: 2).tap()
        let link = app.buttons["upload.place.askAI"].firstMatch
        guard link.waitForExistence(timeout: 25) else { return XCTFail("「AI に写真を見せて探す」が出ない") }
        waitUntilStill(link)
        XCTAssertGreaterThanOrEqual(link.frame.height, 44, "当たりが 44 に足りない")
        link.tap()
        let agree = app.buttons["photoPlaceConsent.agree"].firstMatch
        guard agree.waitForExistence(timeout: 10) else { return XCTFail("聞く画面が出ない") }
        waitUntilStill(agree)
        let automatic = app.staticTexts["このあとは、選んだ写真も下書きの写真も、聞かずに自動で送ります"].firstMatch
        XCTAssertTrue(automatic.exists && automatic.frame.maxY < agree.frame.minY, "自動で送ることが、押す前に見えていない")
        XCTAssertFalse(app.buttons["upload.place.card"].firstMatch.exists, "許す前に候補が出た")
        shoot(app, "42l-写真を AI に見せてよいかを聞く")
        agree.tap()
        let card = app.buttons["upload.place.card"].firstMatch
        guard card.waitForExistence(timeout: 25) else { return XCTFail("AI の候補の札が出ない") }
        waitUntilStill(card)
        XCTAssertTrue(app.staticTexts["もしかして、ここですか？AI が写真から選びました"].firstMatch.exists, "AI が選んだと分からない")
        XCTAssertFalse(link.exists, "許したのに、まだ口が出ている")
        shoot(app, "42m-投稿（AI の候補）")
    }

    /// 42b・42c: 「撮影地の位置を付ける」のオンとオフ（2026-10-18）。撮ったらオンに戻す
    private func captureLocationToggle(_ app: XCUIApplication) {
        let toggle = app.switches["upload.attachLocation"].firstMatch
        for _ in 0..<2 where !(toggle.exists && toggle.isHittable) {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        guard toggle.exists, toggle.isHittable else { return }
        // 撮る前の値を確かめる（前の回のオフが残っていたら、まずオンに戻す）
        guard setLocationToggle(toggle, on: true) else {
            XCTFail("「撮影地の位置を付ける」をオンにできない（値: \(String(describing: toggle.value))）")
            return
        }
        shoot(app, "42b-投稿（撮影地の位置を付ける・オン）")
        if setLocationToggle(toggle, on: false) {
            shoot(app, "42c-投稿（撮影地の位置を付ける・オフ）")
        } else {
            XCTFail("押しても「撮影地の位置を付ける」がオフにならない（値: \(String(describing: toggle.value))）")
        }
        // 🔴 **最後は必ずオンに戻す**（値は人ごとに端末に残る。あとの絵・試験をオフのまま撮らない）
        XCTAssertTrue(setLocationToggle(toggle, on: true),
                      "「撮影地の位置を付ける」をオンに戻せなかった（値: \(String(describing: toggle.value))）")
        // 下の絵（43〜）は上から探すので、元の位置へ戻す
        app.swipeDown()
        Thread.sleep(forTimeInterval: 1)
    }

    /// 切り替えを `on` にする（押して値を確かめる・3回まで）。なれたら true
    private func setLocationToggle(_ toggle: XCUIElement, on: Bool) -> Bool {
        let want = on ? "1" : "0"
        for _ in 0..<3 {
            if (toggle.value as? String) == want { return true }
            // つまみは行の右端（文字の上を押しても切り替わらない版がある）
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 1)
        }
        return (toggle.value as? String) == want
    }

    /// 投稿画面の 42〜45c（帯に写真が1枚入った状態から）
    private func captureUploadScreens(_ app: XCUIApplication, thumb: XCUIElement) {
        // 帯のサムネと「写真を編集」が出たら撮る（読み込みに数秒かかる）
        guard thumb.waitForExistence(timeout: 15) else { return }
        // 2026-11-16（A11）: 帯の下の「色を編集」は無くした。入口は写真の札の「編集」1つ（`upload.thumb.0`）
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "42-投稿（写真の編集の入口）")
        // 2026-11-16（A11）: 位置の無い写真の撮影地の一言と候補のチップ → 押すと撮影地に入る
        capturePlaceChips(app)

        // 2026-10-18: 「撮影地の位置を付ける」の切り替え（撮影地の欄の上）。オンとオフの両方を撮り、
        // **オンに戻す**（選んだ値は人ごとに端末に残る・あとの絵をオフのまま撮らない）。出なければ撮らない
        captureLocationToggle(app)

        // 2026-10-03: 撮影地・作例の一言と、畳んだ「詳しい設定」（計画9）。下へ送って撮り、
        // 開いた絵も撮る。出なければ撮らない（この試験の決まり）
        let details = app.buttons["upload.details"].firstMatch
        for _ in 0..<3 where !(details.exists && details.isHittable) {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        guard details.exists, details.isHittable else { return }
        shoot(app, "43-投稿（撮影地と詳しい設定・畳んだ）")
        details.tap()
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "44-投稿（詳しい設定・開いた）")

        // 2026-10-14: 「この写真を見て撮影」の欄と、元の写真を選ぶ画面（保存した写真・行きたい場所）。
        // 選ぶ画面は閉じるだけ（選ぶと書きかけが増える）。出なければ撮らない（この試験の決まり）
        let inspired = app.buttons["upload.inspired"].firstMatch
        // 欄は「詳しい設定」の上にある。開いた設定の下に隠れていたら下へ送って探す（上限あり）
        for _ in 0..<3 where !(inspired.exists && inspired.isHittable) {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        guard inspired.exists, inspired.isHittable else { return }
        shoot(app, "45-投稿（この写真を見て撮影の欄）")
        inspired.tap()
        let savedShelf = app.buttons["inspiredPicker.shelf.saved"].firstMatch
        guard savedShelf.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "45b-元の写真を選ぶ")
        let wishShelf = app.buttons["inspiredPicker.shelf.wishlist"].firstMatch
        if wishShelf.exists, wishShelf.isHittable {
            wishShelf.tap()
            Thread.sleep(forTimeInterval: 2)
            shoot(app, "45c-元の写真を選ぶ（行きたい場所）")
        }
        let close = app.buttons["inspiredPicker.close"].firstMatch
        if close.exists, close.isHittable { close.tap() }
    }

    /// **「この写真を見て撮影」の見本**（2026-10-14・`-JPPreviewInspired YES`・Debug のみ）。
    /// 元の写真の付いた写真も `GET /user/inspired` も本番にまだ無いので、見本の鍵で
    /// 写真の詳細の行（20e）・元の写真へ（20f）・元の写真を選んだ投稿の欄（45d）を撮る。
    /// 見本は画面の状態だけ（サーバー・端末の控えには書かない）。**出なければ落とす**（札 #531）
    func testCapturesInspiredBy() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewUploadSample", "YES", "-JPPreviewInspired", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return unreached(app, "tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2") }

        // 写真の詳細（ホームの写真を名指しで押す・一巡と同じく短い引きで少しずつ送る）
        let firstPhoto = app.buttons["feed.photo"].firstMatch
        var pushes = 0
        while !(firstPhoto.waitForExistence(timeout: 2) && firstPhoto.isHittable), pushes < 8 {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            from.press(forDuration: 0.05, thenDragTo: to)
            pushes += 1
        }
        // 札 #531（2026-11-14）: 前はここで写真・行が出なくても黙って先へ進んだ。見本の鍵（`-JPPreviewInspired`）で
        // どの写真の詳細にも出る行なので、出なければ落とす
        guard firstPhoto.exists, firstPhoto.isHittable else { return unreached(app, "ホームの写真（feed.photo）を押せない") }
        firstPhoto.tap()
        let line = app.buttons["photo.inspiredBy"].firstMatch
        guard line.waitForExistence(timeout: 10) else {
            // 出ない理由（段階・見本の元の写真・隠す写真か）を見本の起動だけの要素から読む（`PhotoDetailView.inspiredProbe`）
            let probe = app.descendants(matching: .any)["photo.inspiredProbe"].firstMatch
            let value = probe.exists ? ((probe.value as? String) ?? "(値なし)") : "(probe 無し)"
            // 札 #531（run 1319: stage=ready・target=true・visible=true＝行を出す条件はそろっていた）。
            // 行は NavigationLink に `.accessibilityElement(children: .ignore)` を付けた形なので、ボタン以外の型で
            // 出ていないかを、型を問わずに引いて残す
            let any = app.descendants(matching: .any)["photo.inspiredBy"].firstMatch
            let anyText = any.exists ? "型=\(any.elementType.rawValue) 枠=\(any.frame)" : "型を問わずにも無い"
            return unreached(app, "写真の詳細に photo.inspiredBy（ボタン）が無い: \(anyText) \(value)")
        }
        // 作者の行の下にある。見えるまで短い引きで送る（上限あり）
        var linePushes = 0
        while !line.isHittable, linePushes < 4 {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            from.press(forDuration: 0.05, thenDragTo: to)
            Thread.sleep(forTimeInterval: 1)
            linePushes += 1
        }
        guard line.isHittable else { return unreached(app, "photo.inspiredBy を押せる所まで送れない") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "20e-写真の詳細（この写真を見て撮影）")
        line.tap()
        Thread.sleep(forTimeInterval: 4)
        shoot(app, "20f-元の写真へ")

        // 投稿画面（見本の1枚・見本の元の写真を選んだ状態）。開いた詳細は戻ってから（下のタブを出す）
        for _ in 0..<2 where !(tabBar.exists && tabBar.isHittable) {
            let back = app.navigationBars.buttons.firstMatch
            guard back.exists else { break }
            back.tap()
            Thread.sleep(forTimeInterval: 2)
        }
        guard tabBar.exists, tabBar.buttons.count > 2 else { return unreached(app, "tabBar.exists, tabBar.buttons.count > 2") }
        tabBar.buttons.element(boundBy: 2).tap()
        // 2026-11-18（案 B1）: 下の「投稿」で写真の一覧が開き、見本の1枚（`-JPPreviewUploadSample`）はそのまま欄の段に入る
        // （前の選ぶシートの「写真を投稿」を押す手は無くなった）
        let inspired = app.buttons["upload.inspired"].firstMatch
        guard app.buttons["upload.thumb.0"].firstMatch.waitForExistence(timeout: 15),
              inspired.waitForExistence(timeout: 10) else { return unreached(app, "app.buttons[\"upload.thumb.0\"].firstMatch.waitForExistence(timeout: 15), inspired.waitForExistence(timeout: 10)") }
        for _ in 0..<3 where !inspired.isHittable {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        guard inspired.isHittable else { return unreached(app, "inspired.isHittable") }
        // 見本の元の写真が欄に入る（公開一覧を読むので少し待つ）
        Thread.sleep(forTimeInterval: 4)
        shoot(app, "45d-投稿（元の写真を選んだ欄）")
    }

    /// **ストーリーとそこから作った写真の関係**（2026-11-11・owner「関係を明確にして」）。
    ///
    /// `-JPPreviewKeptStory YES` で、写真の詳細はどの写真も「本人のストーリーから作った」ものとして開く
    /// （口を呼ばない見本・`PreviewSession.keptStorySample`）。写真の詳細の「ストーリーから作った写真 ›」（20k）、
    /// 押して開いたストーリーの「写真にしました ›」（20l）、「…」→ 削除の2つから選ぶ確認（20m）を撮る。
    /// 🔴 **確認のボタンは押さない**（見本のストーリーで本番の写真を消しにいかない）。出なければ撮らずに抜ける
    func testCapturesKeptStoryRelation() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewKeptStory", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return }

        let firstPhoto = app.buttons["feed.photo"].firstMatch
        var pushes = 0
        while !(firstPhoto.waitForExistence(timeout: 2) && firstPhoto.isHittable), pushes < 8 {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            from.press(forDuration: 0.05, thenDragTo: to)
            pushes += 1
        }
        guard firstPhoto.exists, firstPhoto.isHittable else { return }
        firstPhoto.tap()

        let row = app.buttons["photo.storySource"].firstMatch
        guard row.waitForExistence(timeout: 10) else { return }
        var rowPushes = 0
        while !row.isHittable, rowPushes < 4 {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            from.press(forDuration: 0.05, thenDragTo: to)
            Thread.sleep(forTimeInterval: 1)
            rowPushes += 1
        }
        guard row.isHittable else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "20k-写真の詳細（ストーリーから作った写真）")

        row.tap()
        let kept = app.buttons["story.viewer.keptPhoto"].firstMatch
        guard kept.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "20l-ストーリー（写真にしました）")

        let more = app.buttons["story.viewer.more"].firstMatch
        guard more.waitForExistence(timeout: 5), more.isHittable else { return }
        more.tap()
        let delete = app.buttons["story.menu.delete"].firstMatch
        guard delete.waitForExistence(timeout: 5), delete.isHittable else { return }
        delete.tap()
        guard app.buttons["story.delete.withPhoto"].firstMatch.waitForExistence(timeout: 5) else { return }
        // 写真のいいね・コメントの数を読む間を置く
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "20m-写真にしたストーリーの消す確認")
    }

    /// **写真の色の日本の色の名前と「この色の写真」**（札 #710 の案10）。マイページの写真を開き、色の名前の行が出たら撮って押す。
    /// 出なければ撮らずに抜ける
    func testCapturesJapaneseColorName() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
        tabBar.buttons.element(boundBy: 4).tap()
        let photos = app.buttons.matching(identifier: "mypage.photo")
        guard photos.firstMatch.waitForExistence(timeout: 15), photos.firstMatch.isHittable else { return }
        photos.firstMatch.tap()
        let line = app.descendants(matching: .any).matching(identifier: "photo.japaneseColor").firstMatch
        var pushes = 0
        while !(line.exists && line.isHittable), pushes < 5 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard line.exists, line.isHittable else { return }
        shoot(app, "20k-写真の詳細（日本の色の名前）")
        line.tap()
        guard app.descendants(matching: .any).matching(identifier: "japaneseColor.photos").firstMatch
            .waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 4)
        shoot(app, "20l-この色の写真")
    }

    /// **写真を撮影スポットに自動で結ぶ（写真の詳細）**（2026-10-31・journey.photo-ios#425）。
    ///
    /// 見本の利用者の写真（マイページの格子）を頭から開き、自動で結ばれた1枚を探す。見つかったら
    /// 写真の裾の「撮影スポット · ◯◯」の札（20g）と、題の下の本人だけの「外す」の札（20h）を撮る。
    /// 🔴 **「違う場所なので外す」は押さない**（本番の写真の行に外した印を書いてしまう）。
    /// 自動で結ばれた写真が無い・表が読めない回は**落とす**（札 #531）
    func testCapturesSpotAutoNotice() {
        let app = XCUIApplication.jp()
        // 一巡と同じ立ち上げ方（意味は `testCapturesEveryScreen` の注記）
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return unreached(app, "tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4") }
        tabBar.buttons.element(boundBy: 4).tap()

        let photos = app.buttons.matching(identifier: "mypage.photo")
        guard photos.firstMatch.waitForExistence(timeout: 15) else { return unreached(app, "photos.firstMatch.waitForExistence(timeout: 15)") }
        let notice = app.descendants(matching: .any).matching(identifier: "photo.spotAuto").firstMatch
        // 頭から 9 枚まで（格子の1画面ぶん）。押せない枚は飛ばす
        for index in 0..<9 {
            let photo = photos.element(boundBy: index)
            guard photo.exists else { break }
            guard photo.isHittable else { continue }
            photo.tap()
            if notice.waitForExistence(timeout: 8) {
                // 写真の裾の札（自動で結んだ撮影スポット）。札の名前と台帳を読み終えるのを少し待つ
                Thread.sleep(forTimeInterval: 3)
                shoot(app, "20g-写真の詳細（自動で結んだ撮影スポットの札）")
                for _ in 0..<3 where !notice.isHittable {
                    let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                    let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
                    from.press(forDuration: 0.05, thenDragTo: to)
                    Thread.sleep(forTimeInterval: 1)
                }
                shoot(app, "20h-写真の詳細（外すの札・本人だけ）")
                return
            }
            // この1枚は結ばれていない。マイページへ戻って次へ
            let back = app.navigationBars.buttons.firstMatch
            guard back.exists else { return unreached(app, "back.exists") }
            back.tap()
            Thread.sleep(forTimeInterval: 1.5)
        }
        // 頭から 9 枚に自動で結ばれた写真が無かった（撮らずに抜けると黙って緑になる・札 #531）
        unreached(app, "頭から 9 枚に photo.spotAuto の写真が無い")
    }

    /// **投稿の「撮影スポット「◯◯」に結ぶ」**（2026-10-31・journey.photo-ios#425・板 UploadIOS）。
    ///
    /// 見本の1枚（位置なし）の撮影地に「蔵王キツネ村」と打ち、撮影地の欄の下に切り替えが出たら撮る（45e）。
    /// 候補の索引（`spot-match.json`）は本番を読む。**投稿は押さない**。切り替えが出ない回は落とす（札 #531）
    func testCapturesUploadSpotAutoToggle() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewUploadSample", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return unreached(app, "tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2") }
        tabBar.buttons.element(boundBy: 2).tap()
        // 2026-11-18（案 B1）: 下の「投稿」で写真の一覧が開き、見本の1枚（`-JPPreviewUploadSample`）はそのまま欄の段に入る
        // （前の選ぶシートの「写真を投稿」を押す手は無くなった）
        guard app.buttons["upload.thumb.0"].firstMatch.waitForExistence(timeout: 15) else { return unreached(app, "app.buttons[\"upload.thumb.0\"].firstMatch.waitForExistence(timeout: 15)") }

        let place = app.textFields["upload.place"].firstMatch
        guard place.waitForExistence(timeout: 10) else { return unreached(app, "place.waitForExistence(timeout: 10)") }
        for _ in 0..<3 where !place.isHittable {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        guard place.isHittable else { return unreached(app, "place.isHittable") }
        place.tap()
        // 焦点が来てから打つ（来ないまま打つと失敗として記録される・`shootSearchedSpot` と同じ）
        guard waitForKeyboardFocus(place) else { return unreached(app, "waitForKeyboardFocus(place)") }
        place.typeText("蔵王キツネ村\n")

        let toggle = app.switches["upload.autoSpot"].firstMatch
        // 索引（約 400KB・圧縮して配られる）を読み終えるまで待つ
        guard toggle.waitForExistence(timeout: 20) else { return unreached(app, "toggle.waitForExistence(timeout: 20)") }
        for _ in 0..<3 where !toggle.isHittable {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            from.press(forDuration: 0.05, thenDragTo: to)
            Thread.sleep(forTimeInterval: 1)
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "45e-投稿（撮影スポットに結ぶ）")
    }

    /// **投稿済みの写真の「色を編集」**（2026-10-03・段階1）。マイページ → 自分の写真 → 「…」→「編集」で、
    /// 写真の欄に「写真を差し替える」と並んだ「色を編集」が見える1枚。
    ///
    /// **別の試験にしてある**（「写真を編集」は札で、一巡の途中に置くと閉じ損ねたときにあとの絵が消える）。
    /// 鍵なしログインで自分の写真が出ない回・「…」に「編集」が無い回は**撮らずに抜ける**（この試験の決まり）。
    /// 「色を編集」は押さない——押すと公開中の画像を読みに行き、鍵の要らない GET でも撮る絵が通信次第になる
    func testCapturesEditPhotoRecolorEntry() {
        let app = XCUIApplication.jp()
        // 一巡と同じ立ち上げ方（意味は `testCapturesEveryScreen` の注記）
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
        tabBar.buttons.element(boundBy: 4).tap()

        // 自分の写真（名指し・位置で探さない）。タブの下に隠れていたら1回だけ送る
        let myPhoto = app.buttons["mypage.photo"].firstMatch
        guard myPhoto.waitForExistence(timeout: 15) else { return }
        if !myPhoto.isHittable {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        guard myPhoto.isHittable else { return }
        myPhoto.tap()

        let menu = app.buttons["photo.menu"].firstMatch
        guard menu.waitForExistence(timeout: 10), menu.isHittable else { return }
        menu.tap()
        let edit = app.buttons["photo.edit"].firstMatch
        guard edit.waitForExistence(timeout: 5), edit.isHittable else { return }
        edit.tap()

        let recolor = app.buttons["editPhoto.recolor"].firstMatch
        guard recolor.waitForExistence(timeout: 10) else { return }
        // 見本の写真が描かれるのを少し待つ（枠だけの絵を「壊れている」と読み違えない）
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "22-写真を編集（色を編集の入口）")

        // 2026-10-11: 前提（写真を編集が開いた）が揃ったら、保存は右上・撮影日は日付ピッカーか
        // 「日付を入れる」（手打ちの欄ではない）。違えば落とす
        XCTAssertTrue(app.navigationBars.buttons["editPhoto.save"].firstMatch.exists, "写真を編集の保存が右上に無い")
        let datePicker = app.descendants(matching: .any).matching(identifier: "editPhoto.date").firstMatch
        let dateSet = app.buttons["editPhoto.date.set"].firstMatch
        for _ in 0..<3 where !(datePicker.exists && datePicker.isHittable) && !(dateSet.exists && dateSet.isHittable) {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertTrue(datePicker.exists || dateSet.exists, "撮影日が日付ピッカーでない")
        // 撮影地は題より上（投稿の画面と同じ並び・2026-12-28）。送ったあとでも、欄の名前は画面の木に残る
        let placeLabel = app.descendants(matching: .any).matching(identifier: "editPhoto.placeLabel").firstMatch
        for _ in 0..<3 where !placeLabel.exists {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertTrue(placeLabel.exists, "撮影地の欄に名前が無い")
        shoot(app, "22b-写真を編集（欄の名前・撮影日）")
    }

    /// **自分の写真の ⋯ のピン留め**（資料「説明なしで分かるアプリ」項目9・1.1.85 束H・2026-11-12）。
    /// マイページの長押しだけだったピン留めを ⋯ にも置いた。行は写真の主のプロフィールを読んでから出る。
    /// 押さない（押すと見本の利用者のピンが変わる）。
    ///
    /// 2026-11-12（確かめ役の指摘）: 前は途中の確かめが `guard … else { return }` で、自分の写真が出ない・⋯ に行が無い
    /// 回も緑のまま抜けていた（何も守っていない）。**途中で欠けたら XCTFail で落とす**。プロフィールを読み終えるのを
    /// 固定の3秒で待っていたのもやめ、⋯ を開いて行が出るのを待つ（出なければ閉じて開き直す・合わせて 30 秒まで）
    func testCapturesPhotoMenuPin() {
        let app = XCUIApplication.jp()
        // 一巡と同じ立ち上げ方（意味は `testCapturesEveryScreen` の注記）
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else {
            return XCTFail("下のタブが出ない（\(tabBar.exists ? tabBar.buttons.count : 0) 個）")
        }
        tabBar.buttons.element(boundBy: 4).tap()

        let myPhoto = app.buttons["mypage.photo"].firstMatch
        guard myPhoto.waitForExistence(timeout: 15) else { return XCTFail("マイページに自分の写真が出ない") }
        if !myPhoto.isHittable {
            app.swipeUp()
            _ = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: myPhoto)],
                                 timeout: 3)
        }
        guard myPhoto.isHittable else { return XCTFail("自分の写真が押せる所に無い") }
        myPhoto.tap()

        let menu = app.buttons["photo.menu"].firstMatch
        guard menu.waitForExistence(timeout: 10) else { return XCTFail("写真の詳細に ⋯ が無い") }
        // ⋯ を開き、ピン留めの行が出るのを待つ。行は写真の主のプロフィールを読み終えてから出る作りなので、
        // 開いた時にまだ無ければ閉じて開き直す（固定の秒数は待たない）
        let pin = app.buttons["photo.pin"].firstMatch
        let edit = app.buttons["photo.edit"].firstMatch
        let deadline = Date().addingTimeInterval(30)
        var opens = 0
        while Date() < deadline {
            guard menu.isHittable else { return XCTFail("⋯ が押せない") }
            menu.tap()
            opens += 1
            XCTAssertTrue(edit.waitForExistence(timeout: 5), "⋯ を開いても「編集」が無い（自分の写真の ⋯ でない）")
            if pin.waitForExistence(timeout: 5) { break }
            // 行が無いまま開いている ⋯ を閉じる（押さずに外を押す）
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
            _ = edit.waitForNonExistence(timeout: 5)
        }
        guard pin.exists else {
            return XCTFail("⋯ を \(opens) 回開いても、30 秒のうちにピン留めの行が出ない（写真の主のプロフィールが読めていない）")
        }
        XCTAssertTrue(pin.label.contains("ピン留め"), "⋯ のピン留めの行の字が違う: \(pin.label)")
        shoot(app, "22d-自分の写真の ⋯（プロフィールの先頭にピン留め）")
    }

    /// **旅をストーリーに**（第9章・1.1.83・`TravelStorySheet`）。自分の写真の ⋯ →「SNS に載せる」→ 上の「ストーリー」
    /// （⋯ の行は増やさない・2026-11-12 秘書室の判断・`SocialShareSheet`）。
    /// 型を払って選ぶ1枚（はじめは切手と消印）と、払った次の型（フィルムの帯）、ステッカーの形を撮る。
    /// 見本の利用者の写真が全体に公開でない・読めないなど、出なければ撮らない（この試験の決まり）
    func testCapturesTravelStory() {
        let app = XCUIApplication.jp()
        // 一巡と同じ立ち上げ方（意味は `testCapturesEveryScreen` の注記）
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        // 前に選んだ型を残さない（はじめの既定＝切手と消印・写真に重ねる から撮る）
        for key in ["kind", "mode", "place", "date"] {
            app.launchArguments += ["-travelStory.\(key)", ""]
        }
        // 「SNS に載せる」の画面ははじめ投稿（4:5）から
        app.launchArguments += ["-socialShare.mode", ""]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
        tabBar.buttons.element(boundBy: 4).tap()

        let myPhoto = app.buttons["mypage.photo"].firstMatch
        guard myPhoto.waitForExistence(timeout: 15) else { return }
        if !myPhoto.isHittable {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        guard myPhoto.isHittable else { return }
        myPhoto.tap()

        let menu = app.buttons["photo.menu"].firstMatch
        guard menu.waitForExistence(timeout: 10), menu.isHittable else { return }
        menu.tap()
        let social = app.buttons["photo.socialShare"].firstMatch
        guard social.waitForExistence(timeout: 5), social.isHittable else { return }
        social.tap()
        // 写真を読み終えると開く（はじめは投稿）。上の切り替えでストーリーへ
        let story = app.buttons["socialShare.mode.story"].firstMatch
        guard story.waitForExistence(timeout: 20) else { return }
        XCTAssertTrue(app.buttons["signatureShare.share"].firstMatch.exists, "はじめが投稿（今のカードの画面）でない")
        // 投稿の画面: 型の小さな見本の並び（2026-11-14）。見本は後ろで1つずつ作るので、少し待ってから撮る
        let postShare = app.buttons["signatureShare.share"].firstMatch
        _ = XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: postShare)],
                           timeout: 20)
        Thread.sleep(forTimeInterval: 4)
        shoot(app, "22b-共有カード（投稿・型の見本の並び）")
        story.tap()

        let share = app.buttons["travelStory.share"].firstMatch
        guard share.waitForExistence(timeout: 15) else { return }
        // 写真を読んで描き終える（主ボタンが押せるようになる）まで待つ
        let ready = NSPredicate(format: "isEnabled == true")
        _ = XCTWaiter.wait(for: [expectation(for: ready, evaluatedWith: share)], timeout: 20)
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "22c-旅をストーリーに（切手と消印・写真に重ねる）")
        XCTAssertTrue(app.buttons["閉じる"].firstMatch.exists, "ストーリーにの左上に閉じるが無い")

        // 払って次の型（フィルムの帯）へ。払うのが効かなければ › で
        let stage = app.descendants(matching: .any)["travelStory.stage"].firstMatch
        if stage.exists { stage.swipeLeft() }
        Thread.sleep(forTimeInterval: 2)
        let name = app.staticTexts["travelStory.name"].firstMatch
        if name.exists, !(name.label.contains("フィルム")) {
            let next = app.buttons["travelStory.next"].firstMatch
            if next.exists, next.isHittable { next.tap() }
            Thread.sleep(forTimeInterval: 2)
        }
        _ = XCTWaiter.wait(for: [expectation(for: ready, evaluatedWith: share)], timeout: 20)
        shoot(app, "22d-旅をストーリーに（フィルムの帯）")

        // 搭乗券のステッカー
        let prev = app.buttons["travelStory.prev"].firstMatch
        for _ in 0..<2 where prev.exists && prev.isEnabled {
            prev.tap()
            Thread.sleep(forTimeInterval: 1)
        }
        let sticker = app.buttons["travelStory.mode.sticker"].firstMatch
        guard sticker.exists, sticker.isHittable else { return }
        sticker.tap()
        _ = XCTWaiter.wait(for: [expectation(for: ready, evaluatedWith: share)], timeout: 20)
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "22e-旅をストーリーに（搭乗券・ステッカー）")
        XCTAssertTrue(share.label.contains("コピー"), "ステッカーの主ボタンがコピーでない: \(share.label)")
    }

    /// **「新しくなったこと」**（2026-10-04・`WhatsNewView`）。更新して初めて開いた人に、ホームの小さな印（`home.whatsNew`）が出る。
    /// 2026-11-22（札 #628）から起動のシートは出さない（大きく変わる版の `announce` だけ）。印を押すとシートが開く。
    ///
    /// 更新した人を起動の引数で作る: 規約に同意済み（`-legal.consent.version 2`・今の版）・前に見た版が古い
    /// （`-whatsNew.seenVersion 0.0.1`）。どちらも UserDefaults の引数の領域で、端末には書かない。
    /// 印とシートを撮って、主ボタン「閉じる」で閉じられ、印が消えることも見る。出なければ落とす（札 #531）
    func testCapturesWhatsNew() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "2"]
        app.launchArguments += ["-whatsNew.seenVersion", "0.0.1"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launch()

        // 起動でシートは出ない。ホームの印で待つ
        let badge = app.buttons["home.whatsNew"].firstMatch
        guard badge.waitForExistence(timeout: 30) else { return unreached(app, "home.whatsNew.waitForExistence(timeout: 30)") }
        XCTAssertFalse(app.buttons["whatsNew.close"].firstMatch.exists, "起動で「新しくなったこと」のシートが出た")
        XCTAssertGreaterThanOrEqual(badge.frame.height, 43.9, "印の当たりが 44pt 未満")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "02a-新しくなったことの印（ホーム）")
        badge.tap()
        // 見出しの文字で待つ（目印が部品の作りで変わっても、出たかどうかは見分けられる）
        let title = app.staticTexts["新しくなったこと"].firstMatch
        let close = app.buttons["whatsNew.close"].firstMatch
        guard close.waitForExistence(timeout: 10) else { return XCTFail("印を押しても「新しくなったこと」が開かない") }
        // 2026-12-12: 開いても項目が1つも出ない（見出しと「閉じる」だけ）ことがあった。押す前の空の中身で
        // シートを開いていたため（`WhatsNewHomeBadge` の `.sheet(item:)`）。開いたことだけでなく、中身があることを見る
        let firstItem = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'whatsNew.item.'")).firstMatch
        XCTAssertTrue(firstItem.waitForExistence(timeout: 5), "印から開いた「新しくなったこと」に項目が1つも無い")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "02b-新しくなったこと")
        close.tap()
        // 閉じたあとはホームが見える（主ボタンで閉じられる）。札 #531: 前は待つだけで確かめていなかった
        let closed = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: title)], timeout: 5)
        XCTAssertEqual(closed, .completed, "主ボタンを押しても「新しくなったこと」が閉じない")
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5), "「新しくなったこと」を閉じても、下の札が出ない")
        XCTAssertTrue(badge.waitForNonExistence(timeout: 5), "読んだのに印が消えない")
    }

    /// **意見を送る**（2026-11-11 札 #546・`FeedbackSheet`）。設定の「意見を送る」の行から開き、
    /// 開いた姿（欄にすぐ書ける・任意の2つは控えめ）と、書いたあと（「送る」が押せる）を撮る。**送りはしない**
    func testCapturesFeedbackSheet() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 15) else { return }
        let gear = app.buttons["設定"].firstMatch
        guard gear.waitForExistence(timeout: 5), gear.isHittable else { return }
        gear.tap()
        let row = app.buttons["settings.feedback"].firstMatch
        guard row.waitForExistence(timeout: 10) else { return }
        var pushes = 0
        while !row.isHittable, pushes < 8 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard row.isHittable else { return }
        row.tap()
        let send = app.buttons["feedback.send"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 10), "設定の「意見を送る」から、意見のシートが開かない")
        guard send.exists else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "02g-意見を送る")
        let field = app.textViews["feedback.text"].firstMatch.exists
            ? app.textViews["feedback.text"].firstMatch : app.textFields["feedback.text"].firstMatch
        if field.exists {
            field.typeText("地図の画面がとても使いやすいです。")
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "02h-意見を送る（書いたあと）")
        }
    }

    /// **管理画面**（2026-12-18・`AdminHomeView`）。見本の管理者（`-JPPreviewAdmin`）で開く。
    /// 管理トップ、写真の確認、1枚の画面を撮る（削除はしない）
    func testCapturesAdminScreens() throws {
        guard let app = openAdminHome(sample: true) else { return XCTFail("見本の管理者で管理画面が開かない") }
        // 数が入るまで待つ（骨組みの「読み込み中」のままで撮らない）
        try requireAdminPhotos(app)
        XCTAssertTrue(app.descendants(matching: .any)["admin.todo.loading"].firstMatch.waitForNonExistence(timeout: 10),
                      "今日やることが骨組みのまま: \(marks(app, "admin."))")
        shoot(app, "02i-管理画面")
        let review = app.buttons["admin.review"].firstMatch
        var pushes = 0
        while !review.isHittable, pushes < 4 { app.swipeUp(); pushes += 1 }
        review.tap()
        let first = app.buttons["admin.review.row"].firstMatch
        guard first.waitForExistence(timeout: 20) else { return XCTFail("写真の行が出ない: \(marks(app, "admin."))") }
        shoot(app, "02j-写真の確認")
        first.tap()
        // 下に固定の帯の「…」（削除はこの中）。メニューなので型を決めずに探す
        guard app.descendants(matching: .any)["admin.detail.more"].firstMatch.waitForExistence(timeout: 10) else {
            return XCTFail("1枚の画面が開かない: \(marks(app, "admin."))")
        }
        shoot(app, "02k-写真の確認（1枚）")
    }

    /// 落ちたときの文に出す、画面に出ている目印の一覧（目印、要素の型、読み上げの字と値）。
    /// 目印があるのに見つからないとき、型の違い（ボタンの印が落ちた）か、まだ読んでいるだけか、本当に無いかが分かる
    private func marks(_ app: XCUIApplication, _ prefix: String) -> String {
        var found: [String] = []
        func visit(_ node: any XCUIElementSnapshot) {
            if node.identifier.hasPrefix(prefix) {
                let value = (node.value as? String) ?? ""
                found.append("\(node.identifier) 型=\(node.elementType.rawValue)「\(node.label)」\(value)")
            }
            for child in node.children { visit(child) }
        }
        guard let root = try? app.snapshot() else { return "画面の木が読めない" }
        visit(root)
        return found.isEmpty ? "\(prefix) の目印が1つも無い" : found.joined(separator: " / ")
    }

    /// 管理画面の写真の見本が届くまで待つ。見本は本物の新着を借りるので、**1枚も借りられない回だけ** XCTSkip（理由が残る）。
    /// 読み終わらない、読めない、権限が無い回は落とす
    private func requireAdminPhotos(_ app: XCUIApplication) throws {
        let published = app.buttons["admin.number.published"].firstMatch
        guard published.waitForExistence(timeout: 10),
              pollUntil(timeout: 20, what: "管理画面の写真の数", { !published.label.contains("読み込み中") }) else {
            return XCTFail("写真の数が出ない: \(marks(app, "admin."))")
        }
        XCTAssertFalse(published.label.contains("—"), "写真の見本が読めない: \(marks(app, "admin."))")
        if published.label.hasSuffix("、0") { throw XCTSkip("本物の新着を借りられず、写真の見本が0枚") }
    }

    /// **管理画面の「今日やること」と1枚の画面**（2026-12-30）。中身は見本（`PreviewBackend.adminReply`）。
    /// 通報を読むと札が消えること、説明の「続きを読む」、名前からプロフィールが開くことを見る
    func testAdminTodoAndPhotoDetail() throws {
        guard let app = openAdminHome(sample: true) else { return XCTFail("見本の管理者で管理画面が開かない") }
        func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        let reports = app.buttons["admin.todo.reports"].firstMatch
        guard reports.waitForExistence(timeout: 20) else {
            return XCTFail("新しい通報の札が出ない: \(marks(app, "admin."))")
        }
        XCTAssertTrue(reports.label.contains("2"), "通報の数が違う: \(reports.label)")
        XCTAssertGreaterThanOrEqual(reports.frame.height, 44)
        let feedback = app.buttons["admin.todo.feedback"].firstMatch
        XCTAssertTrue(feedback.label.contains("1件は返信を希望"), feedback.label)
        XCTAssertTrue(app.buttons["admin.todo.ai"].firstMatch.exists, "AI の費用の札が出ない")
        XCTAssertFalse(any("admin.todo.none").exists, "やることがあるのに「ありません」と言っている")
        shoot(app, "02o-管理画面（今日やること）")

        reports.tap()
        XCTAssertTrue(any("admin.reports.row").waitForExistence(timeout: 10), "札から通報の一覧が開かない")
        goBack(app)
        XCTAssertTrue(feedback.waitForExistence(timeout: 10))
        XCTAssertTrue(pollUntil(timeout: 10, what: "読んだ通報の札が消える") { !reports.exists }, "一覧を読んだのに札が残る")
        shoot(app, "02p-管理画面（通報を読んだあと）")

        try requireAdminPhotos(app)
        let start = app.buttons["admin.start"].firstMatch
        guard start.waitForExistence(timeout: 10) else { return XCTFail("「確認を始める」が出ない: \(marks(app, "admin."))") }
        XCTAssertTrue(start.label.contains("3"), "自分の写真が確認待ちに入っている: \(start.label)")
        start.tap()
        let author = app.buttons["admin.detail.author"].firstMatch
        XCTAssertTrue(author.waitForExistence(timeout: 10), "名前が押せない")
        XCTAssertGreaterThanOrEqual(author.frame.height, 44, "名前の当たりが 44pt 未満")
        XCTAssertTrue(any("admin.detail.firstPost").exists, "「初めての投稿」が出ない")
        XCTAssertTrue(any("admin.detail.tags").exists, "タグが出ない")
        let more = app.buttons["admin.detail.readMore"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5), "長い説明に「続きを読む」が出ない")
        shoot(app, "02q-写真の確認（説明と名前）")
        let text = any("admin.detail.description")
        let folded = text.frame.height
        // 下に固定の帯に隠れているときは送る
        var pushes = 0
        while !more.isHittable, pushes < 4 { app.swipeUp(); pushes += 1 }
        more.tap()
        XCTAssertTrue(pollUntil(timeout: 5, what: "説明が開く") { !more.exists && text.frame.height > folded }, "説明が開かない")
        shoot(app, "02r-写真の確認（説明を開いた）")
        pushes = 0
        while !author.isHittable, pushes < 4 { app.swipeUp(); pushes += 1 }
        author.tap()
        XCTAssertTrue(pollUntil(timeout: 10, what: "プロフィールが開く") { !author.exists }, "名前を押してもプロフィールが開かない")
        shoot(app, "02s-写真の確認からプロフィール")
    }

    /// **運営が非公開にした写真**（2026-12-30・管理画面）。非公開の一覧で、運営の非公開と、本人の非公開か下書きが
    /// 言葉で分かること、本人の側は公開に戻す前に確かめ、「…」に印だけを付ける操作があることを見る。押し切らない
    func testAdminHiddenPhotos() throws {
        guard let app = openAdminHome(sample: true) else { return XCTFail("見本の管理者で管理画面が開かない") }
        try requireAdminPhotos(app)
        app.buttons["admin.number.drafts"].firstMatch.tap()
        let rows = app.buttons.matching(identifier: "admin.review.row")
        guard rows.firstMatch.waitForExistence(timeout: 10) else {
            return XCTFail("非公開の一覧が開かない: \(marks(app, "admin."))")
        }
        XCTAssertTrue(rows.matching(NSPredicate(format: "label CONTAINS %@", "運営が非公開")).firstMatch.exists)
        let own = rows.matching(NSPredicate(format: "label CONTAINS %@", "本人が非公開か下書き")).firstMatch
        XCTAssertTrue(own.exists)
        shoot(app, "02t-写真の確認（非公開）")
        own.tap()
        let republish = app.buttons["admin.detail.republish"].firstMatch
        XCTAssertTrue(republish.waitForExistence(timeout: 10))
        app.descendants(matching: .any)["admin.detail.more"].firstMatch.tap()
        let keep = app.buttons["運営の非公開にする"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 5), "印だけを付ける操作が無い")
        shoot(app, "02u-写真の確認（運営の非公開にする）")
        XCTAssertTrue(dismissOverlay(keep, in: app), "メニューが閉じない")
        republish.tap()
        let asks = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "投稿した人が自分で非公開にした写真かもしれません"))
        XCTAssertTrue(asks.firstMatch.waitForExistence(timeout: 5), "確かめずに公開に戻す")
        shoot(app, "02v-写真の確認（公開に戻す前）")
    }

    /// **運営が非公開にした自分の写真の編集**（2026-12-30）。公開範囲の代わりに理由とお問い合わせの1行が出る
    func testEditPhotoHiddenByOperator() throws {
        guard let app = openMyPage(sample: true) else { return XCTFail("見本のマイページが開かない") }
        // 自分の写真の見本は本物の新着を借りる。1枚も借りられない回だけ XCTSkip（読めない回は落とす）
        let mine = app.buttons["mypage.photo"].firstMatch
        guard mine.waitForExistence(timeout: 20) else {
            if app.buttons["mypage.emptyPost"].firstMatch.exists { throw XCTSkip("本物の新着を借りられず、自分の写真の見本が0枚") }
            return XCTFail("自分の写真が出ない: \(marks(app, "mypage."))")
        }
        if !mine.isHittable { app.swipeUp() }
        mine.tap()
        let menu = app.buttons["photo.menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        let edit = app.buttons["photo.edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        let reason = app.descendants(matching: .any)["editPhoto.hiddenByOperator"].firstMatch
        guard reason.waitForExistence(timeout: 10) else {
            return XCTFail("理由の1行が出ない: \(marks(app, "editPhoto."))")
        }
        var pushes = 0
        while !reason.isHittable, pushes < 5 { app.swipeUp(); pushes += 1 }
        XCTAssertTrue(reason.label.contains("運営が非公開にしました"), reason.label)
        XCTAssertGreaterThanOrEqual(reason.frame.height, 44)
        XCTAssertFalse(app.descendants(matching: .any)["editPhoto.audience"].firstMatch.exists, "公開範囲が選べる")
        shoot(app, "22c-写真を編集（運営が非公開）")
    }

    /// 設定の「管理画面」を開いて、管理トップの入口（`admin.review`）が出るまで進める。管理者でなければ nil（撮らずに抜ける）
    private func openAdminHome(localBackend: Bool = false, sample: Bool = false) -> XCUIApplication? {
        guard let app = openMyPage(localBackend: localBackend, sample: sample) else { return nil }
        let gear = app.buttons["設定"].firstMatch
        guard gear.waitForExistence(timeout: 5), gear.isHittable else { return nil }
        gear.tap()
        let row = app.buttons["settings.admin"].firstMatch
        guard row.waitForExistence(timeout: 10) else { return nil }
        var pushes = 0
        while !row.isHittable, pushes < 8 {
            app.swipeUp()
            pushes += 1
        }
        guard row.isHittable else { return nil }
        row.tap()
        guard app.buttons["admin.review"].firstMatch.waitForExistence(timeout: 10) else { return nil }
        return app
    }

    /// 見本の利用者で立ち上げて、マイページを開く。開けなければ nil
    private func openMyPage(localBackend: Bool = false, sample: Bool = false) -> XCUIApplication? {
        let app = XCUIApplication.jp()
        // 見本の管理者（`-JPPreviewAdmin`）。前の回に覚えた「見た時刻」を消して、いつも同じ数から始める
        if sample {
            app.launchArguments += ["-JPPreviewAdmin", "YES"]
            for kind in ["reports", "feedback"] { app.launchArguments += ["-admin.inbox.v1.\(kind).\(Self.previewUserId)", ""] }
        }
        if localBackend || sample { app.launchArguments += ["-JPPreviewLocalBackend", "YES"] }
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        // 管理画面の入口の端末の確認（Face ID・パスコード）を飛ばす（Debug のみ）。無いと、パスコードのあるシミュレータは確認の窓で止まる
        app.launchArguments += ["-JPPreviewSkipDeviceAuth", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 20) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return nil }
        tabBar.buttons.element(boundBy: 4).tap()
        return app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 15) ? app : nil
    }

    /// **管理画面の「AI の使用量」**（2026-12-18・`AdminAiUsageView`）。管理者でなければ撮らずに抜ける。
    /// サーバーの口がまだ無い、または権限が無い回は「この機能は使えません」の絵になる（それも残す）
    func testCapturesAdminAiUsage() {
        guard let app = openAdminHome() else { return }
        let entrance = app.buttons["admin.aiUsage"].firstMatch
        guard entrance.waitForExistence(timeout: 10) else { return }
        var pushes = 0
        while !entrance.isHittable, pushes < 4 {
            app.swipeUp()
            pushes += 1
        }
        guard entrance.isHittable else { return }
        entrance.tap()
        // 骨組みのままで撮らない（読み込み中の札は `admin.aiUsage.loading`）。数、使えない、失敗のどれかが出るまで待つ
        let month = app.descendants(matching: .any)["admin.aiUsage.month"].firstMatch
        let unavailable = app.descendants(matching: .any)["admin.unavailable"].firstMatch
        let retry = app.descendants(matching: .any)["admin.aiUsage.retry"].firstMatch
        guard pollUntil(timeout: 20, what: "AI の使用量の数か、使えない・失敗の表示", { month.exists || unavailable.exists || retry.exists }) else { return }
        shoot(app, "02l-AI の使用量")
    }

    /// **管理画面の「AI の回数と金額」**（2026-12-21・`AdminAiConfigView`）。管理者でなければ撮らずに抜ける。
    /// 中身は見本の通信（`PreviewBackend` の `/user/admin/ai-config`）が答える。範囲の外の値で保存を押せないことも見る
    func testCapturesAdminAiConfig() {
        guard let app = openAdminHome(localBackend: true) else { return }
        let entrance = app.buttons["admin.aiConfig"].firstMatch
        guard entrance.waitForExistence(timeout: 10) else { return }
        var pushes = 0
        while !entrance.isHittable, pushes < 6 {
            app.swipeUp()
            pushes += 1
        }
        guard entrance.isHittable else { return }
        entrance.tap()
        let serverAi = app.descendants(matching: .any)["admin.aiConfig.serverAi"].firstMatch
        let unavailable = app.descendants(matching: .any)["admin.unavailable"].firstMatch
        let retry = app.descendants(matching: .any)["admin.aiConfig.retry"].firstMatch
        guard pollUntil(timeout: 20, what: "AI の回数と金額の中身か、使えない・失敗の表示",
                        { serverAi.exists || unavailable.exists || retry.exists }) else { return }
        shoot(app, "02m-AI の回数と金額")
        guard serverAi.exists else { return }
        // 1人の月の金額を天井（100円）より上にすると、保存は押せず、直す所が出る
        let userCap = app.textFields["admin.aiConfig.userCap"].firstMatch
        pushes = 0
        while userCap.exists && !userCap.isHittable && pushes < 6 {
            app.swipeUp()
            pushes += 1
        }
        guard userCap.exists, userCap.isHittable else { return }
        userCap.tap()
        userCap.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "150")
        let invalid = app.descendants(matching: .any)["admin.aiConfig.invalid"].firstMatch
        XCTAssertTrue(invalid.waitForExistence(timeout: 5), "範囲の外の金額で、直す所が出ない")
        XCTAssertFalse(app.buttons["admin.aiConfig.save"].firstMatch.isEnabled, "範囲の外の金額で、保存が押せる")
        shoot(app, "02n-AI の回数と金額（範囲の外）")
    }

    /// **設定から開いた「新しくなったこと」の履歴**（2026-10-18・`WhatsNewView(mode: .history)`）。
    ///
    /// 入口は設定の「新しくなったこと」の行（`settings.whatsNew`）。設定は全部の版を `mode: .history` で渡すので、
    /// 2枚目（「これまでのお知らせ」と月の区切りの見出し）まで撮れる。シートが開いたのに履歴が無ければ落とす
    /// プロフィールの QR（札 #545・2026-11-12）: マイページの名前の横の印 → 1枚の画面で「自分の QR」と「読み取る」。
    /// 「QR コードを更新」→ 確かめ → 新しい QR と知らせも撮る（見本の通信 `PreviewBackend` が合図を替える）。
    /// シミュレータにはカメラが無いので、読み取るは「この端末ではカメラを使えません」の状態を撮る
    func testCapturesProfileQR() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        // QR の中身はサーバーの口（GET /user/qr・POST /user/qr/rotate）が作る。見本の通信（`PreviewBackend`）で答える。
        // 無いと鍵が無く `notAuthenticated` で QR が出ない（run 1144 で事実を取った・2026-11-12）
        app.launchArguments += ["-JPPreviewLocalBackend", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return XCTFail("下の札が出ない") }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 15) else { return }
        let entry = app.buttons["mypage.qr"].firstMatch
        guard entry.waitForExistence(timeout: 5) else { return XCTFail("マイページの名前の横に QR の印が無い") }
        XCTAssertGreaterThanOrEqual(entry.frame.height, 44, "QR の印の当たりが 44pt 未満")
        XCTAssertGreaterThanOrEqual(entry.frame.width, 44, "QR の印の当たりが 44pt 未満")
        shoot(app, "120-マイページ（名前の横の QR）")
        entry.tap()
        let code = app.descendants(matching: .any)["profileQR.code"].firstMatch
        guard code.waitForExistence(timeout: 10) else {
            // 事実を取る（2026-11-12）: 読み込み中のままか、作れなかったか（作れなかった理由は読み上げの値）
            let failed = app.descendants(matching: .any)["profileQR.failed"].firstMatch
            let loading = app.descendants(matching: .any)["profileQR.loading"].firstMatch
            // 入れ物に付けた識別子は中の要素に移る（run 1138 で理由の要素が見つからなかった）ので、同じ識別子の全部の字を読む
            let labels = app.descendants(matching: .any).matching(identifier: "profileQR.failed")
                .allElementsBoundByIndex.map(\.label)
            let reasons = app.descendants(matching: .any).matching(identifier: "profileQR.failureReason")
                .allElementsBoundByIndex.map(\.label)
            return XCTFail("QR の画面に自分の QR が出ない（読み込み中: \(loading.exists)・失敗: \(failed.exists)"
                           + "・字: \(labels)・理由: \(reasons)）")
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "120a-プロフィールの QR（自分の QR）")
        // QR の下の「QR コードを更新」→ 確かめ → 新しい QR と知らせ（2026-11-12 札 #545・見本の通信が合図を替える）
        let renew = app.buttons["profileQR.renew"].firstMatch
        guard renew.waitForExistence(timeout: 5) else { return XCTFail("QR の下に「QR コードを更新」が無い") }
        XCTAssertGreaterThanOrEqual(renew.frame.height, 44, "「QR コードを更新」が 44pt 未満")
        renew.tap()
        let confirm = app.buttons["更新する"].firstMatch
        guard confirm.waitForExistence(timeout: 5) else { return XCTFail("更新の確かめが出ない") }
        Thread.sleep(forTimeInterval: 0.5)
        shoot(app, "120c-プロフィールの QR（更新の確かめ）")
        confirm.tap()
        let toast = app.descendants(matching: .any)["toast"].firstMatch
        guard toast.waitForExistence(timeout: 10) else { return XCTFail("更新したのに知らせが出ない") }
        XCTAssertTrue(toast.label.contains("新しい QR コードにしました") || app.staticTexts["新しい QR コードにしました"].exists,
                      "知らせの言葉が違う: \(toast.label)")
        shoot(app, "120d-プロフィールの QR（新しい QR）")
        let scan = app.buttons["profileQR.mode.scan"].firstMatch
        guard scan.waitForExistence(timeout: 5) else { return XCTFail("読み取るへの切り替えが無い") }
        XCTAssertGreaterThanOrEqual(scan.frame.height, 44, "切り替えが 44pt 未満")
        scan.tap()
        guard app.descendants(matching: .any)["profileQR.camera"].firstMatch.waitForExistence(timeout: 10) else {
            return XCTFail("読み取るに切り替えてもカメラの枠が出ない")
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "120b-プロフィールの QR（読み取る）")
    }

    /// プロフィールのリンクの共有（2026-11-15・札 #545 段1）: QR の画面の「リンクをコピー」「共有」（線のボタン2つ・44pt）と、
    /// 人の頁の ⋯ の「プロフィールを共有」。コピーは知らせまで確かめる。共有は iPhone の共有の画面を撮る。
    /// 人の頁は ホームの写真 → 作者 で開く（人のトランクの試験と同じ道）。作者が自分なら、その頁の「フォロワー」→ 一覧の最初の人。
    /// 作者の行・フォロワーが出ない（写真の並び・フォローの関係次第）なら、人の頁の分は撮らずに抜ける（事実は添付に出す）
    func testCapturesProfileShare() {
        func launch(localBackend: Bool) -> XCUIApplication {
            let app = XCUIApplication.jp()
            app.launchArguments += ["-legal.consent.version", "0"]
            app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
            app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
            app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
            app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
            app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
            // QR の中身（GET /user/qr）は見本の通信で答える（`testCapturesProfileQR` と同じ）。
            // 見本の通信はフォロワーの一覧に答えない（run 1347:「見本の通信では使えない口です」）ので、人の頁の分では使わない
            if localBackend { app.launchArguments += ["-JPPreviewLocalBackend", "YES"] }
            app.launch()
            let agree = app.buttons["legal.agree"]
            if agree.waitForExistence(timeout: 30) { agree.tap() }
            return app
        }
        // 1. 自分: マイページ → QR の印 → 「リンクをコピー」「共有」
        var app = launch(localBackend: true)
        var tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return XCTFail("下の札が出ない") }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 15) else { return }
        let entry = app.buttons["mypage.qr"].firstMatch
        guard entry.waitForExistence(timeout: 5) else { return XCTFail("マイページの名前の横に QR の印が無い") }
        entry.tap()
        guard app.descendants(matching: .any)["profileQR.code"].firstMatch.waitForExistence(timeout: 10) else {
            let reasons = app.descendants(matching: .any).matching(identifier: "profileQR.failureReason")
                .allElementsBoundByIndex.map(\.label)
            return XCTFail("QR の画面に自分の QR が出ない（理由: \(reasons)）")
        }
        let copy = app.buttons["profileQR.copyLink"].firstMatch
        let share = app.buttons["profileQR.share"].firstMatch
        guard copy.waitForExistence(timeout: 5) else { return XCTFail("QR の画面に「リンクをコピー」が無い") }
        guard share.waitForExistence(timeout: 5) else { return XCTFail("QR の画面に「共有」が無い") }
        for (button, name) in [(copy, "リンクをコピー"), (share, "共有")] {
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "「\(name)」が 44pt 未満: \(button.frame)")
            XCTAssertTrue(button.isHittable, "「\(name)」が押せない: \(button.frame)")
        }
        // 画面の中に収まっている（下の「QR コードを更新」も押せる）
        let renew = app.buttons["profileQR.renew"].firstMatch
        XCTAssertTrue(renew.waitForExistence(timeout: 5) && renew.isHittable, "「QR コードを更新」が画面の外: \(renew.frame)")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "121-プロフィールの QR（リンクをコピー、共有）")
        copy.tap()
        let toast = app.descendants(matching: .any)["toast"].firstMatch
        guard toast.waitForExistence(timeout: 5) else { return XCTFail("リンクをコピーしたのに知らせが出ない") }
        XCTAssertTrue(toast.label.contains("リンクをコピーしました") || app.staticTexts["リンクをコピーしました"].exists,
                      "知らせの言葉が違う: \(toast.label)")
        shoot(app, "121a-プロフィールの QR（リンクをコピーした）")
        Thread.sleep(forTimeInterval: 3) // 知らせが消えるのを待つ（共有の画面の絵に重ねない）
        share.tap()
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "121b-プロフィールの QR（共有の画面）")

        // 2. 他人: ホームの写真 → 作者 → ⋯ → 「プロフィールを共有」
        app.terminate()
        app = launch(localBackend: false)
        tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20) else { return XCTFail("タブが出ない") }
        let firstPhoto = app.buttons["feed.photo"].firstMatch
        var pushes = 0
        while !(firstPhoto.waitForExistence(timeout: 2) && firstPhoto.isHittable), pushes < 8 {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            from.press(forDuration: 0.05, thenDragTo: to)
            pushes += 1
        }
        guard firstPhoto.exists, firstPhoto.isHittable else { return }
        firstPhoto.tap()
        let toAuthor = app.buttons["photo.author"].firstMatch
        revealAboveComposer(app, toAuthor)
        guard toAuthor.exists, toAuthor.isHittable else { return }
        toAuthor.tap()
        // ホームの最初の写真は見本の利用者自身の写真のことがある（run 1342: 開いたのは自分の頁で、上のバーは「戻る」だけ）。
        // 自分の頁なら、数の札「フォロワー」→ 一覧の最初の人 で他人の頁へ進む
        let more = app.buttons["userProfile.more"].firstMatch
        if !more.waitForExistence(timeout: 8) {
            let followers = app.descendants(matching: .any)["profile.count.followers"].firstMatch
            if followers.waitForExistence(timeout: 5), followers.isHittable {
                followers.tap()
                let person = app.buttons["followList.person"].firstMatch
                if person.waitForExistence(timeout: 10), person.isHittable { person.tap() }
            }
        }
        guard more.waitForExistence(timeout: 15) else {
            // 作者が自分（見本の利用者）なら ⋯ は無い。撮らずに抜ける。事実を取る（2026-11-15・run 1337 で ⋯ が見つからなかった）:
            // 上のバーの押せるものの名前と目印、自分の頁の印（編集）の有無
            let bar = app.navigationBars.buttons.allElementsBoundByIndex.map { "\($0.identifier)|\($0.label)" }
            let ownPage = app.buttons["mypage.edit"].exists || app.buttons["プロフィールを編集"].exists
            let note = "人の頁に ⋯ が無い。上のバー: \(bar)・自分の頁の印: \(ownPage)"
            let attachment = XCTAttachment(string: note)
            attachment.name = "121c-人の頁の事実"
            attachment.lifetime = .keepAlways
            add(attachment)
            print("[ProfileShare] \(note)")
            shoot(app, "121c-人の頁（⋯ が見つからない）")
            return
        }
        more.tap()
        let shareProfile = app.buttons["userProfile.share"].firstMatch
        let byLabel = app.buttons["プロフィールを共有"].firstMatch
        guard shareProfile.waitForExistence(timeout: 5) || byLabel.waitForExistence(timeout: 2) else {
            return XCTFail("人の頁の ⋯ に「プロフィールを共有」が無い")
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "121c-人の頁の ⋯（プロフィールを共有）")
        (shareProfile.exists ? shareProfile : byLabel).tap()
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "121d-人の頁（共有の画面）")
    }

    /// **名前の横のバッジの入口**（2026-11-12 owner 案 A「メダル案 A だな」）: メダルを持っていて名前の横に何も
    /// 飾っていない人だけ、名前の横に点線の丸（見た目 22・当たり 44）。押すと名前の横の画面（選ぶ画面）。
    /// 並びは 名前 → 印 → 丸 → QR → 編集。**長い名前・大きい文字でも1行に収める**（名前を「…」で切り、ほかは縮めない）。
    ///
    /// 見本の利用者の持ち物は `-JPPreviewBadges`、飾っていないことは `-JPPreviewDisplayBadge none`（持っていない鍵＝出ない）、
    /// メダルが無いことは `-JPPreviewBadges none:1`（絵の無い鍵だけ）、長い名前は `-JPPreviewDisplayName` で渡す
    func testCapturesMyPageNameSlot() {
        let medals = ["-JPPreviewBadges", "prefectures:2,earlyUser:1"]
        let notShown = ["-JPPreviewDisplayBadge", "none"]
        let longName = ["-JPPreviewDisplayName", "とても長い名前の旅人さんのアカウント名です"]
        struct Case { let extra: [String]; let tag: String; let slot: Bool; let shot: String? }
        let cases = [
            Case(extra: medals + notShown, tag: "飾っていない人", slot: true,
                 shot: "121-マイページ（名前の横の点線の丸）"),
            Case(extra: medals + notShown + longName + ["-JPPreviewPro", "YES"], tag: "長い名前・Pro", slot: true,
                 shot: "121a-マイページ（名前の横の点線の丸・長い名前と Pro）"),
            Case(extra: medals + notShown + longName + Self.largeText, tag: "長い名前・大きい文字", slot: true,
                 shot: "121b-マイページ（名前の横の点線の丸・長い名前と大きい文字）"),
            Case(extra: medals + ["-JPPreviewDisplayBadge", "prefectures"], tag: "飾っている人", slot: false, shot: nil),
            Case(extra: ["-JPPreviewBadges", "none:1"] + notShown, tag: "メダルの無い人", slot: false, shot: nil),
        ]
        for c in cases {
            // 名前の行の当たりの張り出しを値で出す（`mypage.name.probe`・2026-11-13 確かめ役）
            let app = launchProfileLooks(c.extra + ["-JPPreviewLayoutProbe", "YES"])
            defer { app.terminate() }
            let tabBar = app.tabBars.firstMatch
            guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return XCTFail("\(c.tag): 下の札が出ない") }
            tabBar.buttons.element(boundBy: 4).tap()
            let edit = app.buttons["mypage.edit"].firstMatch
            guard edit.waitForExistence(timeout: 20) else { return XCTFail("\(c.tag): マイページの見出しが出ない") }
            // 名前の横の印の絵は画面の処理の外で縮めて作る
            Thread.sleep(forTimeInterval: 3)
            let slot = app.buttons["mypage.nameSlot"].firstMatch
            guard c.slot else {
                XCTAssertFalse(slot.exists, "\(c.tag): 点線の丸を出さないはずが出ている")
                continue
            }
            guard slot.exists else { return XCTFail("\(c.tag): 名前の横に点線の丸が無い") }
            XCTAssertEqual(slot.label, "名前の横にバッジを飾る", "\(c.tag): 読み上げが違う")
            // 位置が端数の所に来ると、44 が 43.99999999999997 と返る（Mac run 1166 の「長い名前・Pro」で事実を取った）。
            // 小数の誤差だけ許す
            XCTAssertGreaterThanOrEqual(slot.frame.width, 44 - 0.01, "\(c.tag): 丸の当たりが 44pt 未満")
            XCTAssertGreaterThanOrEqual(slot.frame.height, 44 - 0.01, "\(c.tag): 丸の当たりが 44pt 未満")
            // 1行に収まる: 名前の行 → 丸 → QR → 編集が横に並び、重ならず、右端（16）から出ない
            let nameLine = app.descendants(matching: .any)["mypage.nameLine"].firstMatch
            let qr = app.buttons["mypage.qr"].firstMatch
            let width = app.windows.firstMatch.frame.width
            let rows = "name=\(nameLine.frame) slot=\(slot.frame) qr=\(qr.frame) edit=\(edit.frame) width=\(width)"
            let note = XCTAttachment(string: rows)
            note.name = "121-名前の段の並び（\(c.tag)）"
            note.lifetime = .keepAlways
            add(note)
            // 名前の行と下の「@ユーザー名」の行の frame、当たりの張り出し（2026-11-13 確かめ役: 名前が折り返したとき重なるか）
            let handle = app.descendants(matching: .any)["mypage.handleLine"].firstMatch
            let nameProbe = app.descendants(matching: .any)["mypage.name.probe"].firstMatch
            print("measured mypageName tag=\(c.tag) name=\(nameLine.frame) handle=\(handle.exists ? "\(handle.frame)" : "none") "
                  + "probe=\(nameProbe.exists ? (nameProbe.value as? String ?? "") : "none")")
            // 名前の行の frame は当たりの範囲（Mac run 1213: 1行で高さ 44＝1行 36＋上下の張り出し 4）。
            // 折り返しても、下の「@ユーザー名」の行に掛からない（run 1213: 3件とも名前の下端＝下の行の上端）
            if handle.exists {
                XCTAssertLessThanOrEqual(nameLine.frame.maxY, handle.frame.minY + 0.5,
                                         "\(c.tag): 名前の当たりが下の行に重なる（\(rows)・handle=\(handle.frame)）")
            }
            XCTAssertTrue(qr.exists, "\(c.tag): QR の印が無い")
            XCTAssertGreaterThan(nameLine.frame.width, 0, "\(c.tag): 名前の行が潰れた（\(rows)）")
            XCTAssertLessThan(abs(slot.frame.midY - nameLine.frame.midY), 12, "\(c.tag): 丸が名前の段にない（\(rows)）")
            XCTAssertLessThan(abs(qr.frame.midY - nameLine.frame.midY), 12, "\(c.tag): QR が名前の段にない（\(rows)）")
            XCTAssertGreaterThan(slot.frame.minX, nameLine.frame.minX, "\(c.tag): 丸が名前の右でない（\(rows)）")
            XCTAssertLessThanOrEqual(slot.frame.maxX, qr.frame.minX + 1, "\(c.tag): 丸と QR の当たりが重なる（\(rows)）")
            XCTAssertLessThanOrEqual(qr.frame.maxX, edit.frame.minX + 1, "\(c.tag): QR と編集が重なる（\(rows)）")
            XCTAssertLessThanOrEqual(edit.frame.maxX, width - 16 + 1, "\(c.tag): 編集が右端から出た（\(rows)）")
            if let shot = c.shot { shoot(app, shot) }
            // 押すと名前の行と同じ選ぶ画面（決めずに閉じる）
            guard slot.isHittable else { return XCTFail("\(c.tag): 丸が押せない（\(rows)）") }
            slot.tap()
            XCTAssertTrue(app.descendants(matching: .any)["nameSide.save"].firstMatch.waitForExistence(timeout: 10),
                          "\(c.tag): 丸を押しても選ぶ画面が出ない")
        }
    }

    /// マイページ → 設定 → 「新しくなったこと」。履歴のシートが開いたら true
    private func openWhatsNewHistory(_ app: XCUIApplication) -> Bool {
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return false }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 15) else { return false }
        let gear = app.buttons["設定"].firstMatch
        guard gear.waitForExistence(timeout: 5), gear.isHittable else { return false }
        gear.tap()
        let row = app.buttons["settings.whatsNew"].firstMatch
        guard row.waitForExistence(timeout: 10) else { return false }
        var pushes = 0
        while !row.isHittable, pushes < 8 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard row.isHittable else { return false }
        row.tap()
        // シートの主ボタンで待つ——見出しの文字「新しくなったこと」は設定の行にもあり、開く前に通ってしまう
        return app.buttons["whatsNew.close"].firstMatch.waitForExistence(timeout: 10)
    }

    func testCapturesWhatsNewHistory() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        guard openWhatsNewHistory(app) else { return }
        let close = app.buttons["whatsNew.close"].firstMatch
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "02e-新しくなったこと（設定から）")

        // 履歴の形のときだけ: 「これまでのお知らせ」と月の区切りが見えるまで送って撮る
        let history = app.descendants(matching: .any)["whatsNew.history"].firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 5), "設定から開いた「新しくなったこと」が履歴の形でない")
        // 区切りの見出しは版の番号ではなく月（年が替わると「2026年10月」になる）
        let october = app.descendants(matching: .any)["whatsNew.month.2026-10"].firstMatch
        XCTAssertTrue(october.exists, "履歴に月の区切りが無い")
        if october.exists { XCTAssertTrue(october.label.hasSuffix("10月"), "月の見出しでない: \(october.label)") }
        if history.exists {
            // 見えているだけでは送らない——「これまでのお知らせ」が画面の上半分に来るまで送る（画面の下の端に
            // 見出しだけ覗いた姿は 02e と同じ絵になる）
            var down = 0
            while !history.isHittable || history.frame.minY > app.frame.height * 0.45, down < 4 {
                app.swipeUp()
                Thread.sleep(forTimeInterval: 1)
                down += 1
            }
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "02f-新しくなったこと（これまでのお知らせ）")
        }
        if close.exists, close.isHittable { close.tap() }
    }

    /// **Pro の画面**（第2段階・2026-10-09）: 設定の「Pro」の節（板 43）と、
    /// マイページの名前の行 → 名前の横の画面の「PRO 限定」（板 BadgePicker）。
    ///
    /// 鍵を持たないログイン（`-JPPreviewUserId`）なので、自分のプロフィールは読めない。名前の横の画面は
    /// 公開プロフィールで開き、見本の利用者は**公開プロフィールでは Pro**＝「Pro で集める」は出ない
    /// （2026-10-10・run 387 で 82・81 が撮れなかった理由）。82 は「PRO 限定」の眉ラベルで見つける。
    /// Pro の案内（81）は `testCapturesProPaywall` で撮る。**何も買わない**。出なければ撮らない（この試験の決まり）
    func testCapturesProScreens() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 15) else { return }

        // 名前の横の画面（PRO 限定の段まで送って撮る）。名前の行はプロフィールが読めてから出る
        // （`testCapturesNameSideBadge` と同じく 20 秒待つ）
        let nameLine = app.descendants(matching: .any)["mypage.nameLine"].firstMatch
        if nameLine.waitForExistence(timeout: 20), nameLine.isHittable {
            nameLine.tap()
            if app.descendants(matching: .any)["nameSide.save"].firstMatch.waitForExistence(timeout: 10) {
                // Pro でない人には「Pro で集める」、Pro の人には眉ラベルだけが出る
                let collect = app.buttons["nameSide.proCollect"].firstMatch
                let label = app.staticTexts["PRO 限定"].firstMatch
                let section = collect.exists ? collect : label
                if section.waitForExistence(timeout: 5) {
                    var pushes = 0
                    while !section.isHittable, pushes < 3 {
                        app.swipeUp()
                        Thread.sleep(forTimeInterval: 1)
                        pushes += 1
                    }
                    Thread.sleep(forTimeInterval: 2)
                    shoot(app, "82-名前の横（PRO 限定）")
                }
            }
            // シートを下ろす
            let close = app.buttons["閉じる"].firstMatch
            if close.waitForExistence(timeout: 3), close.isHittable { close.tap() }
            Thread.sleep(forTimeInterval: 1)
        }

        // 設定の Pro の節。鍵を持たないログインでは Pro かどうか分からず、Pro の行は
        // 「App Store で管理」を開く（ProStatusText.settingsAction）ので押さない
        let gear = app.buttons["設定"].firstMatch
        guard gear.waitForExistence(timeout: 5), gear.isHittable else { return }
        gear.tap()
        let proRow = app.buttons["settings.pro"].firstMatch
        guard proRow.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "80-設定（Pro の節）")
        shootCompositionCatalog(app)

        // **「朝焼けの前の晩に知らせる」の「通知がオフのため届きません」**（2026-10-11・`LightAlertPushNotice`。
        // 2026-12-10 に「通知」の札へ移した。端末で断られている回は「通知が許可されていません」の帯が代わりに出る）。
        // 見本の利用者は公開プロフィールで Pro なので入切の行が出る。CI のシミュレータは通知を許可して
        // いない（どの試験も通知の許可を押さない）ので、入切が「入」なら知らせも出るはず——出なければ落とす。
        // 入切の行が出ない（プロフィールが読めない）・「切」の回は撮らない（この試験の決まり）
        let lightAlert = app.switches["settings.lightAlert"].firstMatch
        guard lightAlert.waitForExistence(timeout: 10) else { return }
        var pushes = 0
        while !lightAlert.isHittable, pushes < 3 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard lightAlert.isHittable, (lightAlert.value as? String) == "1" else { return }
        let notice = app.buttons["settings.lightAlert.pushOff"].firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 5),
                      "通知を許可していない端末で「前の晩に知らせる」が入なのに、届かないことを知らせていない")
        guard notice.exists else { return }
        if !notice.isHittable { app.swipeUp(); Thread.sleep(forTimeInterval: 1) }
        XCTAssertGreaterThanOrEqual(notice.frame.height, 44, "「通知がオフのため届きません」の行が 44pt 未満")
        shoot(app, "80b-設定（Pro の節・通知がオフ）")
    }

    /// 設定の構図一覧と三分割の解説。撮影画面のガイドと同じデータを表示する。
    /// 開けない回はほかのスクリーンショットに影響させない。
    private func shootCompositionCatalog(_ app: XCUIApplication) {
        let entry = app.buttons["settings.compositionCatalog"].firstMatch
        var pushes = 0
        while !entry.isHittable, pushes < 6 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard entry.exists, entry.isHittable else { return }
        entry.tap()
        let third = app.buttons["composition.catalog.thirds"].firstMatch
        guard third.waitForExistence(timeout: 5) else {
            goBack(app)
            return
        }
        shoot(app, "83-設定（構図一覧）")
        if third.isHittable {
            third.tap()
            if app.staticTexts["どんな構図？"].firstMatch.waitForExistence(timeout: 5) {
                shoot(app, "84-構図の解説（三分割）")
            }
            goBack(app)
        }
        goBack(app)
    }

    /// **初めての投稿のあとの「投稿しました」1枚**（札 #628・2026-11-22・`PostedSummarySheet`）。見本（`-JPPreviewPostedSummary`）で
    /// 通知・カバー・ラベルの3行を出して撮る。行は 44pt 以上、左上の「閉じる」1回で閉じ、続けて別の画面が出ないことを見る
    func testCapturesPostedSummary() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewPostedSummary", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let title = app.staticTexts["postedSummary.title"].firstMatch
        guard title.waitForExistence(timeout: 20) else { return unreached(app, "postedSummary.title") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "02d-投稿しました（初めての投稿）")
        for id in ["postedSummary.push", "postedSummary.cover", "postedSummary.labels"] {
            let row = app.buttons[id].firstMatch
            XCTAssertTrue(row.exists, "\(id) の行が無い")
            if row.exists { XCTAssertGreaterThanOrEqual(row.frame.height, 43.9, "\(id) の行が 44pt 未満") }
        }
        let close = app.buttons["postedSummary.close"].firstMatch
        guard close.exists, close.isHittable else { return XCTFail("「閉じる」を押せない") }
        close.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5), "「閉じる」1回で閉じない")
        // 閉じたあとに通知の説明・届いた画面が続かないことは、ここでは見ない（見本の起動では投稿していないので、
        // どちらも元から出ない）。守るのは単体テスト `FewerInterstitialsTests`（行に入れる・知らせにする・評価を見送る）
    }

    /// **通知の説明**（2026-10-11・`PushPrimerView`）。ふだんは初めての投稿が上がったときに1回だけ出る。
    /// 鍵を持たない入り方では投稿できないので、起動の鍵（`-JPPreviewPushPrimer`・Debug のみ）で起動のときに出す。
    ///
    /// 出なければ撮らずに抜ける（この試験の決まり）。**出たのに主ボタンが「続ける」でない・44pt 未満・
    /// 「あとで」が残っていれば落とす**（2026-11-25 審査 5.1.1(iv)）。「続ける」は押さない（シミュレータに許可を残さない）
    func testCapturesPushPrimer() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        // 初期ユーザー章の贈り物（全画面）が説明の上に被さらないように止める（ほかの試験と同じ・run 403）
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewPushPrimer", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let allow = app.buttons["push.primer.allow"].firstMatch
        guard allow.waitForExistence(timeout: 20) else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "02c-通知の説明")
        // 2026-11-25（審査 5.1.1(iv)・札 #604）: 主ボタンは「続ける」だけ。「あとで」があれば落とす
        XCTAssertEqual(allow.label, "続ける", "通知の説明の主ボタンが「続ける」でない: \(allow.label)")
        XCTAssertFalse(app.buttons["push.primer.later"].exists, "通知の説明に「あとで」が残っている（審査 5.1.1(iv)）")
        XCTAssertGreaterThanOrEqual(allow.frame.height, 44, "「続ける」が 44pt 未満")
    }

    /// **通知の説明（初めてのフォロー・コメント・メッセージのあと）**（2026-11-15 札 #618・`PushPrimerMoment.reachOut`）。
    /// 起動の鍵（`-JPPreviewPushPrimer`・`-JPPreviewPushPrimerMoment reachOut`・Debug のみ）で起動のときに出す。
    /// 出なければ撮らずに抜ける。**出たのに見出しが返事の言い方でない・「あとで」が残っている・44pt 未満なら落とす**
    func testCapturesPushPrimerReachOut() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewPushPrimer", "YES", "-JPPreviewPushPrimerMoment", "reachOut"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let allow = app.buttons["push.primer.allow"].firstMatch
        guard allow.waitForExistence(timeout: 20) else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "02d-通知の説明_返事")
        let title = app.staticTexts["push.primer.title"].firstMatch
        XCTAssertTrue(title.exists && title.label.contains("返事や反応"), "見出しが返事の言い方でない: \(title.label)")
        XCTAssertFalse(app.buttons["push.primer.later"].exists, "通知の説明に「あとで」が残っている（審査 5.1.1(iv)）")
        XCTAssertGreaterThanOrEqual(allow.frame.height, 44, "「続ける」が 44pt 未満")
    }

    /// **すれちがい**（板「10 すれちがい」・きっぷは案C・2026-10-16）: ホームの「カードが届きました」の札 →
    /// 束を開く（表）→ 写真を押して全面 → 閉じる → 下を押して裏返す（裏）→「帳を開く」→ すれちがい帳。起動の鍵（`-JPPreviewPass`・Debug のみ）で、公開一覧の
    /// 写真から見本のカードを7枚入れる（シミュレータには Bluetooth が無く、本物のカードは届かない）。
    ///
    /// **札が出なければ落とす**（ほかの試験の「出なければ抜ける」とは違う・2026-10-16 の読み直し）。
    /// 束が開かない・閉じる／ありがとう／帳を開くが 44pt 未満・帳が開かなければ落とす
    func testCapturesPass() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewPass", "YES", "-JPPreviewLayoutProbe", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let open = app.buttons["pass.home.open"].firstMatch
        // 札が出なければ落とす（2026-10-16 の読み直し: 出ないまま抜けると、札の .task が走らない回を見逃した）
        guard open.waitForExistence(timeout: 45) else {
            return XCTFail("見本の乗車券を入れたのに、ホームに「乗車券が届きました」の札が出ない")
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "80-すれちがいの束")
        open.tap()

        let card = app.descendants(matching: .any)["pass.viewer.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "札を押しても束が開かない")
        Thread.sleep(forTimeInterval: 2)
        // 表はマルス券（2026-10-17 owner「マルス券いいね」）: 「〇〇発 → 〇〇着」と「ずっと有効」
        XCTAssertTrue(card.label.contains("着"), "表の区間が「〇〇発、〇〇着」と読めない（\(card.label)）")
        XCTAssertTrue(card.label.contains("ずっと有効"), "表に「すれちがいの日から ずっと有効」が無い（\(card.label)）")
        shoot(app, "81-すれちがいのカード（表）")
        // 写真（きっぷの上 214/430・マルス券）を押すと全面で見る
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        let photoClose = app.buttons["pass.photo.close"].firstMatch
        XCTAssertTrue(photoClose.waitForExistence(timeout: 5), "写真を押しても全面で見られない")
        Thread.sleep(forTimeInterval: 1.5)
        shoot(app, "84-すれちがいの写真（全面）")
        XCTAssertGreaterThanOrEqual(photoClose.frame.height, 44, "全面の × が 44pt 未満")
        photoClose.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        // きっぷの下（写真ではない所）を押すと裏返る
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(card.label.contains("ご案内"), "裏に「ご案内」の帯が無い（\(card.label)）")
        XCTAssertTrue(card.label.contains("届きました"), "裏の裾に由来の一行が無い（\(card.label)）")
        shoot(app, "82-すれちがいのカード（裏）")

        let close = app.buttons["pass.viewer.close"].firstMatch
        let thanks = app.buttons["pass.viewer.thanks"].firstMatch
        let file = app.buttons["pass.viewer.file"].firstMatch
        for (button, name) in [(close, "閉じる"), (thanks, "ありがとう"), (file, "帳を開く")] {
            XCTAssertTrue(button.exists, "「\(name)」が無い")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "「\(name)」が 44pt 未満")
        }
        // 2026-11-14: 標準の文字の大きさで「ありがとう」を押した後の名前が切れない（前は「ありがとうを返しました」が切れた）
        if thanks.isHittable {
            assertThanksFit(app, when: "押す前（標準）")
            thanks.tap()
            let sent = NSPredicate(format: "label CONTAINS %@", "送りました")
            XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: sent, evaluatedWith: thanks)], timeout: 5), .completed,
                           "「ありがとう」を押しても「送りました」にならない")
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "82a-すれちがいの束（ありがとうを送った）")
            assertThanksFit(app, when: "押した後（標準）")
        }
        guard file.exists, file.isHittable else { return XCTFail("「帳を開く」を押せない") }
        file.tap()
        let book = app.staticTexts["すれちがい帳"].firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 10), "「帳を開く」で帳が開かない")
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "83-すれちがい帳")
    }

    /// **乗車券から写真のページへ**（2026-11-29 判断（札 #763）・案2）: 券の下の「写真のページを開く」を押すと、
    /// この画面の中で持ち主の写真のページが開き、戻ると同じ券（同じ枚数の位置）に帰る。
    /// 見本の束（`-JPPreviewPass`）は網に出ないので、券の写真のまま開ける。束が開かなければ落とす
    func testCapturesPassOpenPhoto() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewPass", "YES"]
        app.launch()
        defer { app.terminate() }
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let open = app.buttons["pass.home.open"].firstMatch
        guard open.waitForExistence(timeout: 45) else {
            return XCTFail("見本の乗車券を入れたのに、ホームに札が出ない")
        }
        open.tap()
        let card = app.descendants(matching: .any)["pass.viewer.card"].firstMatch
        guard card.waitForExistence(timeout: 10) else { return XCTFail("札を押しても束が開かない") }
        // 2 枚目へ進めてから開く（戻ったときに同じ券に帰るかを見る）
        let next = app.buttons["pass.viewer.next"].firstMatch
        let count = app.staticTexts["pass.viewer.count"].firstMatch
        if next.exists, next.isEnabled { next.tap() }
        Thread.sleep(forTimeInterval: 1)
        let before = count.exists ? count.label : ""
        let link = app.buttons["pass.viewer.openPhoto"].firstMatch
        let ready = NSPredicate(format: "label == %@", "写真のページを開く")
        guard link.waitForExistence(timeout: 10),
              XCTWaiter().wait(for: [expectation(for: ready, evaluatedWith: link)], timeout: 10) == .completed else {
            shoot(app, "81r-すれちがいの束（写真のページの行が出ない）")
            return XCTFail("券の下に「写真のページを開く」が出ない（\(link.exists ? link.label : "無し")）")
        }
        XCTAssertGreaterThanOrEqual(link.frame.height, 44, "「写真のページを開く」の当たりが 44pt 未満")
        XCTAssertGreaterThan(link.frame.minY, card.frame.maxY - 1, "「写真のページを開く」が乗車券に重なっている")
        let thanks = app.buttons["pass.viewer.thanks"].firstMatch
        if thanks.exists {
            XCTAssertLessThanOrEqual(link.frame.maxY, thanks.frame.minY + 1, "「写真のページを開く」が「ありがとう」より下にある")
            XCTAssertLessThanOrEqual(thanks.frame.maxY, app.frame.maxY, "「ありがとう」が画面の外に押し出された")
        }
        shoot(app, "81r-すれちがいの束（写真のページを開く）")
        link.tap()
        let detail = app.buttons["photo.like"].firstMatch
        let opened = detail.waitForExistence(timeout: 15)
        Thread.sleep(forTimeInterval: 1.5)
        shoot(app, opened ? "81s-乗車券から開いた写真のページ" : "81s-乗車券から写真のページが開かない")
        guard opened else { return XCTFail("「写真のページを開く」で写真のページが開かない") }
        // 左の端から払って戻る → 同じ券
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
        XCTAssertTrue(card.waitForExistence(timeout: 10), "写真のページから戻っても乗車券に帰らない")
        if !before.isEmpty { XCTAssertEqual(count.label, before, "戻ったら別の券になった") }
    }

    /// **すれちがいの束の「‹ 1 / 7 枚 ›」**（2026-11-14・人間工学の点検・WCAG 2.5.1・`PassViewerPager`）: 払わなくても
    /// 押して前・次の乗車券へ行ける。払う操作は今までどおり次へ進む（速さの境目は変えていない）。
    /// 束が開かなければ落とす（見本のカードは端末の中だけで作る・`-JPPreviewPass`）。
    ///
    /// 1. 最初の1枚: 「1 / N 枚」・‹ は押せない（`isEnabled == false`）・› は押せる・どちらも 44pt 以上
    /// 2. › を押す → 「2 / N 枚」・‹ が押せるようになる
    /// 3. ‹ を押す → 「1 / N 枚」・‹ はまた押せない
    /// 4. きっぷの上で素早く短く払う → 「2 / N 枚」（払う操作は残っている）
    func testPassViewerPager() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewPass", "YES"]
        // 払いの決め方の材料を値で出す（`pass.viewer.dragProbe`・2026-11-14 Mac run 1317 の1回だけの失敗を数で見る）
        app.launchArguments += ["-JPPreviewLayoutProbe", "YES"]
        app.launch()
        defer { app.terminate() }
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let open = app.buttons["pass.home.open"].firstMatch
        guard open.waitForExistence(timeout: 45) else {
            return XCTFail("見本のカードを入れたのに、ホームに「カードが届きました」の札が出ない")
        }
        open.tap()
        let card = app.descendants(matching: .any)["pass.viewer.card"].firstMatch
        guard card.waitForExistence(timeout: 10) else { return XCTFail("札を押しても束が開かない") }
        Thread.sleep(forTimeInterval: 2)
        let previous = app.buttons["pass.viewer.previous"].firstMatch
        let next = app.buttons["pass.viewer.next"].firstMatch
        let count = app.staticTexts["pass.viewer.count"].firstMatch
        guard previous.exists, next.exists, count.exists else {
            return XCTFail("「‹」「›」・枚数が無い（‹=\(previous.exists)・›=\(next.exists)・枚数=\(count.exists)）")
        }
        // 「1 / 7枚」の分母（見本の枚数）。画面の文は 2026-11-30（de16bd2f）から「7枚」（数と枚の間に空白なし・`PassViewerPager.countParts`）。
        // 2026-12-06 判断（PR #846 の検証で落ちた）: 空白で切ると「7枚」が数にならなかった。「枚」を外して数を読む
        let first = count.label
        XCTContext.runActivity(named: "[passPager] 開いた時: 枚数「\(first)」・‹ \(previous.frame)・› \(next.frame)") { _ in }
        let total = first.dropFirst(4).replacingOccurrences(of: "枚", with: "").trimmingCharacters(in: .whitespaces)
        guard first.hasPrefix("1 / "), let n = Int(total), n >= 2 else {
            return XCTFail("開いた時の枚数が「1 / N 枚」（N は2以上）でない（\(first)）")
        }
        func waitCount(_ text: String) -> Bool {
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text),
                                                             object: count)], timeout: 5) == .completed
        }
        XCTAssertEqual(previous.label, "前の乗車券")
        XCTAssertEqual(next.label, "次の乗車券")
        for (button, name) in [(previous, "‹"), (next, "›")] {
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "「\(name)」の当たりが 44pt 未満")
            XCTAssertGreaterThanOrEqual(button.frame.width, 44, "「\(name)」の当たりが 44pt 未満")
        }
        // ボタンは下の「ありがとう」の行のすぐ上（親指の届く帯）
        let thanks = app.buttons["pass.viewer.thanks"].firstMatch
        if thanks.exists {
            XCTAssertLessThanOrEqual(next.frame.maxY, thanks.frame.minY + 1, "「›」が「ありがとう」より下にある")
            XCTAssertGreaterThan(next.frame.minY, card.frame.maxY - 1, "「›」が乗車券に重なっている")
        }
        // 1. 最初では ‹ を押せない
        XCTAssertFalse(previous.isEnabled, "最初の1枚で「‹」が押せる")
        XCTAssertTrue(next.isEnabled, "「›」が押せない")
        shoot(app, "81p-すれちがいの束（‹ 1 / 7枚 ›）")
        // 2. › → 2 枚目
        next.tap()
        XCTAssertTrue(waitCount("2 / \(n)枚"), "「›」を押しても2枚目にならない（\(count.label)）")
        XCTAssertTrue(previous.isEnabled, "2 枚目で「‹」が押せない")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "81q-すれちがいの束（› を押した）")
        // 3. ‹ → 1 枚目
        previous.tap()
        XCTAssertTrue(waitCount("1 / \(n)枚"), "「‹」を押しても1枚目に戻らない（\(count.label)）")
        XCTAssertFalse(previous.isEnabled, "1 枚目に戻っても「‹」が押せる")
        Thread.sleep(forTimeInterval: 1)
        // 4. 払う操作は今までどおり: きっぷの下（写真ではない所）で左へ素早く短く払う
        //    （今の決め方 `PassSpinGesture.classify`: 0.25 秒以内・動いた量 120pt 未満・勢いの見込み 200pt 以上で次へ）
        //    払うたびに、アプリが決めた材料（置いていた長さ・勢いの見込み・動いた量）を出す（`PassViewerDragProbe`）。
        //    1回だけでは落ちる形が取れない（run 1317 だけ落ちた）ので、最後の1枚まで続けて払い、全部を残してから確かめる
        let probe = app.descendants(matching: .any)["pass.viewer.dragProbe"].firstMatch
        func flick() {
            let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.85))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -80, dy: 0)),
                        withVelocity: XCUIGestureVelocity(rawValue: 2000), thenHoldForDuration: 0)
        }
        var missed: [String] = []
        for page in 1..<n {
            flick()
            let advanced = waitCount("\(page + 1) / \(n)枚")
            let line = "PASSFLICK from=\(page) advanced=\(advanced) count=\(count.label) "
                + "probe=\(probe.exists ? (probe.value as? String ?? "nil") : "無し")"
            print(line)
            XCTContext.runActivity(named: line) { _ in }
            guard advanced else {
                missed.append(line)
                break
            }
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertTrue(missed.isEmpty, "きっぷの上で素早く払っても次へ進まない（\(missed.joined(separator: " / "))）")
    }

    /// **すれちがいの設定の「届き方」**（2026-11-10 owner「すれちがったら即時交換されて欲しい」）: 既定はすぐ届く。
    /// 「夕方にまとめて受け取る」の行が出て、既定でオフになっているかを撮る。画面まで行けなければ撮らずに抜ける。
    /// **出たのに行がオンのまま・44pt 未満なら落とす**
    func testCapturesPassSettingsDelivery() throws {
        // 2026-12-10（Mac run 2292）: すれちがいの設定を開いた直後から主の糸が戻らず、画面の木も読めずに 5 分で落ちた。
        // 画面の木を読む前に、主の糸の積みと body の回数（`body=passSettings:…,toggleRow:…`）をファイルから出す
        let samplePath = Self.mainSamplePath("passSettings")
        guard let (app, _) = openPassPick(extra: ["-JPPreviewPerfProbe", "YES", "-JPMainSampleFile", samplePath],
                                          stopAtSettings: true) else { return }
        Thread.sleep(forTimeInterval: 3)
        Self.logPassSettingsCounts(samplePath, label: "開いて 3 秒")
        Self.logMainSamples(samplePath, label: "すれちがいの設定を開いて 3 秒")
        Self.logStallDetail(samplePath, label: "すれちがいの設定を開いて 3 秒")
        let toggle = app.switches["pass.settings.evening"].firstMatch
        guard toggle.waitForExistence(timeout: 10) else { return }
        var pushes = 0
        while !toggle.isHittable, pushes < 4 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        // 押せる範囲（行全体の入切）で見る。字の高さでは見ない（2026-12-10）
        let area = measureToggleRow(app, id: "pass.settings.evening", title: "夕方にまとめて受け取る", tag: "evening")
        XCTAssertGreaterThanOrEqual(area.height, 44, "「夕方にまとめて受け取る」の行が 44pt 未満")
        XCTAssertEqual(toggle.value as? String, "0", "既定が「夕方にまとめて」になっている（既定はすぐ届く）")
        // 行を押すと入切が変わる（行全体を押せる形・二重に切り替わらない）。見たら元に戻す
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "1", "行を押しても入切が変わらない（または二重に切り替わった）")
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "0", "もう一度押しても戻らない")
        shoot(app, "85-すれちがいの設定（届き方）")
    }

    /// **すれちがい帳の頭の行と空の状態**（札 #519・提案「旅の道具の置き場」第5版）。入口は設定の「新しくなったこと」の
    /// 「すれちがい乗車券」の項目（題で探す・行き先 passBook）——シートを閉じてホームに帳を積む道も同時に見る。
    /// ホームの印からは新しい項目（`WhatsNew.launchItemLimit`）しか出ず、10月の項目まで届かないので、履歴から開く。
    ///
    /// 1. 帳（オフ・0 枚）: 頭の行が「すれちがい乗車券はオフです」、主ボタン「説明を読んでオンにする」（`passBook.emptyTurnOn`）
    /// 2. 主ボタン → 設定を積み、はじめから「オンにする」前の説明（`pass.intro.confirm`）が出る
    /// 3. 「オンにする」→ 乗車券を選ぶ画面から帳へ戻ると、頭の行が「オンです · 乗車券を選ぶまで…」、主ボタンは出ない
    ///
    /// 「新しくなったこと」が出なければ撮らずに抜ける。**出たのに帳が積まれない・下の札がホームでない・頭の行が
    /// オフと言わない・主ボタンが無い／44pt 未満・説明が出なければ落とす**（仕様の「確かめていない」2つをここで見る）
    func testCapturesPassBookStatus() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "2"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 5) { agree.tap() }
        guard openWhatsNewHistory(app) else { return }
        // 2026-11-10 判断: 項目は位置（`whatsNew.item.0`）ではなく題で探す（項目を足すと位置がずれる）
        let item = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'whatsNew.item.' AND label CONTAINS %@",
                                                    "すれちがい乗車券")).firstMatch
        guard item.waitForExistence(timeout: 5) else { return XCTFail("履歴に「すれちがい乗車券」の項目が無い") }
        var down = 0
        while !item.isHittable, down < 8 {
            app.swipeUp()
            waitUntilStill(item)
            down += 1
        }
        guard item.isHittable else { return XCTFail("「すれちがい乗車券」の項目まで送れない") }
        shoot(app, "83a-新しくなったこと（すれちがい乗車券）")
        item.tap()

        let status = app.buttons["passBook.status"].firstMatch
        guard status.waitForExistence(timeout: 10) else {
            return XCTFail("「新しくなったこと」の帳の項目を押しても、ホームにすれちがい帳が積まれない")
        }
        XCTAssertFalse(app.buttons["whatsNew.close"].firstMatch.exists, "シートが閉じきっていない")
        let home = app.tabBars.firstMatch.buttons.element(boundBy: 0)
        XCTAssertTrue(home.isSelected, "帳を積んだあと、下の札がホームでない")
        XCTAssertEqual(status.label, "すれちがい乗車券はオフです")
        XCTAssertEqual(status.value as? String, "オンにすると、近くにいた人と乗車券を交換します")
        XCTAssertGreaterThanOrEqual(status.frame.height, 43.9, "頭の行が 44pt 未満")
        let turnOn = app.buttons["passBook.emptyTurnOn"].firstMatch
        XCTAssertTrue(turnOn.waitForExistence(timeout: 10), "オフで 0 枚なのに「説明を読んでオンにする」が無い")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "83b-すれちがい帳（オフ・まだ空）")
        guard turnOn.exists, turnOn.isHittable else { return XCTFail("「説明を読んでオンにする」を押せない") }
        XCTAssertEqual(turnOn.label, "説明を読んでオンにする")
        XCTAssertGreaterThanOrEqual(turnOn.frame.height, 43.9, "「説明を読んでオンにする」が 44pt 未満")
        turnOn.tap()

        let confirm = app.buttons["pass.intro.confirm"].firstMatch
        guard confirm.waitForExistence(timeout: 10) else {
            return XCTFail("帳の主ボタンで設定を積んでも、「オンにする」前の説明が出ない")
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "83c-すれちがい帳 → オンにする前の説明")
        guard confirm.isHittable else { return }
        confirm.tap()
        // Bluetooth の許可の確認が出たら許す（シミュレータでは出ないこともある）
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for title in ["許可", "OK", "Allow"] {
            let button = springboard.alerts.buttons[title].firstMatch
            if button.waitForExistence(timeout: 2) { button.tap(); break }
        }
        // 乗車券を選んでいないので、選ぶ画面へ進む。帳まで戻る（設定 → 帳）
        Thread.sleep(forTimeInterval: 2)
        var backs = 0
        while !(status.exists && status.isHittable), backs < 3 {
            goBack(app)
            Thread.sleep(forTimeInterval: 1)
            backs += 1
        }
        guard status.exists, status.isHittable else { return }
        XCTAssertEqual(status.label, "すれちがい乗車券はオンです")
        XCTAssertEqual(status.value as? String, "乗車券を選ぶまで、交換は止まっています")
        XCTAssertFalse(app.buttons["passBook.emptyTurnOn"].firstMatch.exists, "オンで0枚なのに主ボタンが出る")
        shoot(app, "83d-すれちがい帳（オン・乗車券を選んでいない）")
    }

    /// **設定から積まれたすれちがい帳の頭の行は、積まずに戻る**（札 #519・`PassBookView.fromSettings`）。
    /// 設定 → すれちがい → 帳 → 頭の行で、設定（`pass.settings.toggle`）に戻り、帳が残っていないこと。
    /// 画面まで行けなければ抜ける。**戻らずに設定を積み直したら落とす**
    func testCapturesPassBookStatusFromSettings() {
        guard let (app, _) = openPassPick(stopAtSettings: true) else { return }
        let toggle = app.switches["pass.settings.toggle"].firstMatch
        guard toggle.waitForExistence(timeout: 10) else { return }
        let bookRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "すれちがい帳")).firstMatch
        var pushes = 0
        while !(bookRow.exists && bookRow.isHittable), pushes < 6 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard bookRow.exists, bookRow.isHittable else { return }
        bookRow.tap()
        let status = app.buttons["passBook.status"].firstMatch
        guard status.waitForExistence(timeout: 10) else { return XCTFail("設定から開いた帳に頭の行が無い") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "83e-すれちがい帳（設定から）")
        status.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "設定から来た帳の頭の行で、設定に戻らない")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(status.exists, "設定から来た帳の頭の行で、設定を積み直した（帳が残っている）")
    }

    /// **大きい文字で、行動の札（行きたい・旅行プランに入れる・経路）の名前が切れないか**（2026-11-13 確かめ役の指摘）。
    ///
    /// 字の大きさを1段上（XL）とアクセシビリティの大きさ（AccessibilityXL）にして、観光スポットの頁（マップ →「スポット」の
    /// 一覧の先頭）と写真の詳細（ホームの先頭の写真・行き先の段）を撮る。字の切れは画面の木から取れないので、見えない要素
    /// （`spot.official.fit`・`photo.trip.fit`・`ActionRowFitProbe`）の「名前の要る幅・札1つの幅・入るか」をログに出す
    /// （`measured tripActions` の行）。**入らなければ落とす**。画面が出なければ撮らずに抜ける（この試験の決まり）
    func testCapturesTripActionsLargeText() {
        for (category, tag) in [("UICTContentSizeCategoryXL", "XL"), ("UICTContentSizeCategoryAccessibilityXL", "AXL")] {
            let app = XCUIApplication.jp()
            app.launchArguments += ["-legal.consent.version", "0"]
            app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
            app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", category, "-JPPreviewLayoutProbe", "YES"]
            app.launch()
            defer { app.terminate() }
            let agree = app.buttons["legal.agree"]
            if agree.waitForExistence(timeout: 30) { agree.tap() }
            let tabBar = app.tabBars.firstMatch
            guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 3 else { continue }

            // 観光スポットの頁
            tabBar.buttons.element(boundBy: 3).tap()
            let spots = app.buttons["map.listButton"].firstMatch
            if spots.waitForExistence(timeout: 15) {
                spots.tap()
                let row = app.buttons.matching(identifier: "map.spotRow").firstMatch
                if row.waitForExistence(timeout: 15), row.isHittable {
                    row.tap()
                    let fit = app.descendants(matching: .any).matching(identifier: "spot.official.fit").firstMatch
                    if fit.waitForExistence(timeout: 10) {
                        Thread.sleep(forTimeInterval: 2)
                        let value = fit.value as? String ?? ""
                        let trip = app.buttons["spot.official.trip"].firstMatch
                        print("measured tripActions screen=spot size=\(tag) \(value) tripButton=\(trip.frame)")
                        shoot(app, "13x-撮影スポット（行動の札・大きい文字 \(tag)）")
                        XCTAssertTrue(value.hasSuffix("fits=yes"), "観光スポットの頁の札に名前が入らない（\(tag)）: \(value)")
                    }
                    goBack(app)
                }
            }

            // 写真の詳細（ホームの先頭の写真。行き先の段の無い写真なら撮らない）
            tabBar.buttons.element(boundBy: 0).tap()
            let photo = app.buttons["feed.photo"].firstMatch
            var pushes = 0
            while !(photo.waitForExistence(timeout: 2) && photo.isHittable), pushes < 8 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
                pushes += 1
            }
            guard photo.exists, photo.isHittable else { continue }
            photo.tap()
            let wish = app.buttons["photo.trip.wish"].firstMatch
            guard wish.waitForExistence(timeout: 10) else { continue }
            // 「行きたい」は題の下の場所の行の右（2026-12-30）。名前と重ならず、入らない字の大きさでは下の行
            let places = app.buttons.matching(NSPredicate(format: "identifier IN {'photo.spotLink', 'photo.placeLink', 'photo.spotGuide'}"))
                .allElementsBoundByIndex.map(\.frame)
            print("measured placeWish size=\(tag) wish=\(wish.frame) places=\(places)")
            shoot(app, "20w-写真の詳細（場所の行の行きたい・大きい文字 \(tag)）")
            XCTAssertGreaterThanOrEqual(wish.frame.height, 43.99, "「行きたい」の当たりが 44pt 未満（\(tag)）")
            // 行どうしは当たりを上下 4pt ずつ重ねてある（`placeLinkLabel`）
            XCTAssertFalse(places.contains { $0.insetBy(dx: 1, dy: 9).intersects(wish.frame) }, "「行きたい」が場所の名前に重なる（\(tag)）")
            let add = app.buttons["photo.trip.add"].firstMatch
            var tripPushes = 0
            while !add.isHittable, tripPushes < 6 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
                Thread.sleep(forTimeInterval: 1)
                tripPushes += 1
            }
            let fit = app.descendants(matching: .any).matching(identifier: "photo.trip.fit").firstMatch
            guard add.isHittable, fit.exists else { continue }
            Thread.sleep(forTimeInterval: 1)
            let value = fit.value as? String ?? ""
            print("measured tripActions screen=photo size=\(tag) \(value) tripButton=\(add.frame)")
            shoot(app, "20x-写真の詳細（行き先の札・大きい文字 \(tag)）")
            XCTAssertTrue(value.hasSuffix("fits=yes"), "写真の詳細の札に名前が入らない（\(tag)）: \(value)")
        }
    }

    /// **撮影スポットの頁の「構図一覧を見る ›」**（札 #519）。マップ →「スポット」の一覧の行から撮影スポットを開き、
    /// 構図のヒントの下のリンク（`spot.compositionCatalog`）が出るまで送って撮る。押して構図一覧が積まれ、戻れることも見る。
    /// 先頭から 3 件までの撮影スポットで探し、ヒントのある所が無ければ撮らずに抜ける。
    /// **出たのに 44pt 未満・押しても構図一覧が出なければ落とす**
    func testCapturesSpotCompositionLink() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 3 else { return }
        tabBar.buttons.element(boundBy: 3).tap()
        let spots = app.buttons["map.listButton"].firstMatch
        guard spots.waitForExistence(timeout: 15) else { return }
        spots.tap()
        let rows = app.buttons.matching(identifier: "map.spotRow")
        guard rows.firstMatch.waitForExistence(timeout: 15) else { return }
        for index in 0..<min(3, rows.count) {
            let row = rows.element(boundBy: index)
            guard row.exists, row.isHittable else { continue }
            row.tap()
            Thread.sleep(forTimeInterval: 3)
            let link = app.buttons["spot.compositionCatalog"].firstMatch
            var swipes = 0
            while !(link.exists && link.isHittable), swipes < 8 {
                app.swipeUp()
                Thread.sleep(forTimeInterval: 1)
                swipes += 1
            }
            guard link.exists, link.isHittable else {
                goBack(app)
                Thread.sleep(forTimeInterval: 1)
                continue
            }
            XCTAssertEqual(link.label, "構図一覧を見る")
            XCTAssertGreaterThanOrEqual(link.frame.height, 43.9, "「構図一覧を見る ›」の当たりが 44pt 未満")
            shoot(app, "13h-撮影スポット（構図一覧を見る）")
            link.tap()
            let catalog = app.buttons["composition.catalog.thirds"].firstMatch
            XCTAssertTrue(catalog.waitForExistence(timeout: 10), "「構図一覧を見る ›」を押しても構図一覧が出ない")
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "13i-撮影スポット → 構図一覧")
            goBack(app)
            XCTAssertTrue(link.waitForExistence(timeout: 5), "構図一覧から撮影スポットに戻れない")
            return
        }
    }

    /// わたしの乗車券（マイページ → 設定 → すれちがい → わたしの乗車券）まで進めて、回る見本を返す。
    /// 画面まで行けなければ nil（撮らずに抜ける）。`pro` は見本の利用者を Pro の姿にする（`-JPPreviewPro`）
    /// `stopAtSettings` なら、すれちがいの設定を開いたところで返す（2つ目は乗車券の行）
    private func openPassPick(pro: Bool = false, extra: [String] = [],
                              stopAtSettings: Bool = false) -> (XCUIApplication, XCUIElement)? {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewPass", "YES"]
        if pro { app.launchArguments += ["-JPPreviewPro", "YES"] }
        app.launchArguments += extra
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return nil }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 15) else { return nil }
        let gear = app.buttons["設定"].firstMatch
        guard gear.waitForExistence(timeout: 5), gear.isHittable else { return nil }
        gear.tap()
        let row = app.buttons["settings.pass"].firstMatch
        guard row.waitForExistence(timeout: 10) else { return nil }
        var pushes = 0
        while !row.isHittable, pushes < 6 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard row.isHittable else { return nil }
        row.tap()
        if stopAtSettings { return (app, app.buttons["pass.settings.card"].firstMatch) }
        let cardRow = app.buttons["pass.settings.card"].firstMatch
        guard cardRow.waitForExistence(timeout: 10), cardRow.isHittable else { return nil }
        cardRow.tap()
        let card = app.descendants(matching: .any)["pass.pick.card"].firstMatch
        guard card.waitForExistence(timeout: 15) else {
            XCTFail("乗車券の画面に回る見本が無い")
            return nil
        }
        return (app, card)
    }

    /// **特別な券面**（Pro・2026-10-17 owner が確定）: わたしの乗車券で、券面を選ぶ欄の5つを順に押し、見本の表を撮る。
    /// 見本の利用者を Pro の姿（`-JPPreviewPro`）にして選べるようにする。最後に選ぶ欄を撮る。
    ///
    /// 画面まで行けなければ撮らずに抜ける。**欄が出たのに券面のボタンが無い・44pt 未満・押しても読み上げが
    /// 券面の名前を言わなければ落とす**
    func testCapturesPassFaces() {
        guard let (app, card) = openPassPick(pro: true) else { return }
        Thread.sleep(forTimeInterval: 3)
        let faces: [(id: Int, name: String, shot: String)] = [
            (1, "真鍮の金属板", "88a-券面 01 真鍮の金属板"), (2, "大圏航路", "88b-券面 06 大圏航路"),
            (3, "箔押しの硬券", "88c-券面 10 箔押しの硬券"), (4, "漆と蒔絵", "88d-券面 21 漆と蒔絵"),
            (5, "型押しの革", "88e-券面 26 型押しの革"),
        ]
        for face in faces {
            let button = app.buttons["pass.pick.face.\(face.id)"].firstMatch
            guard button.waitForExistence(timeout: 10) else { return XCTFail("券面「\(face.name)」のボタンが無い") }
            // 券面の欄は横に並ぶ。右に隠れていたら一つ前の券面の上で左へ払う・下に隠れていたら送る
            var pushes = 0
            while !button.isHittable, pushes < 4 {
                let previous = app.buttons["pass.pick.face.\(face.id - 1)"].firstMatch
                if button.frame.minX > app.frame.maxX - 40, previous.exists {
                    previous.swipeLeft()
                } else {
                    app.swipeUp()
                }
                Thread.sleep(forTimeInterval: 1)
                pushes += 1
            }
            guard button.isHittable else { return XCTFail("券面「\(face.name)」を押せない") }
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "券面「\(face.name)」のボタンが 44pt 未満")
            button.tap()
            Thread.sleep(forTimeInterval: 1)
            // 見本が画面の上に隠れていたら戻す
            pushes = 0
            while card.frame.minY < 60, pushes < 4 {
                app.swipeDown()
                Thread.sleep(forTimeInterval: 1)
                pushes += 1
            }
            Thread.sleep(forTimeInterval: 2)
            XCTAssertTrue(card.label.contains(face.name), "見本の読み上げが券面「\(face.name)」を言わない（\(card.label)）")
            shoot(app, face.shot)
        }
        // 選ぶ欄を左端に戻して撮る
        let last = app.buttons["pass.pick.face.5"].firstMatch
        if last.exists, last.isHittable {
            last.swipeRight()
            Thread.sleep(forTimeInterval: 1.5)
            shoot(app, "88f-券面を選ぶ")
        }
    }

    /// **券面ごとの裏**（2026-10-18 札 #306・板「すれちがい乗車券の裏面」）: わたしの乗車券で、マルス券と特別な券面の5つを
    /// 順に選び、「裏を見る」で裏返して撮り、表に戻す。見本の利用者は Pro の姿（`-JPPreviewPro`・Debug のみ）。
    ///
    /// 画面まで行けなければ撮らずに抜ける。**券面のボタンが無い・押せない・裏返らない・裏に「ご案内」が無い・
    /// 特別な券面の裏が券面の名前を言わない（＝裏がマルス券のまま）なら落とす**
    func testCapturesPassFaceBacks() {
        guard let (app, card) = openPassPick(pro: true) else { return }
        Thread.sleep(forTimeInterval: 3)
        let backs: [(id: Int, name: String, shot: String)] = [
            (0, "マルス券", "89a-裏 00 マルス券"), (1, "真鍮の金属板", "89b-裏 01 真鍮の金属板"),
            (2, "大圏航路", "89c-裏 06 大圏航路"), (3, "箔押しの硬券", "89d-裏 10 箔押しの硬券"),
            (4, "漆と蒔絵", "89e-裏 21 漆と蒔絵"), (5, "型押しの革", "89f-裏 26 型押しの革"),
        ]
        let flip = app.buttons["pass.pick.flip"].firstMatch
        let side = { (card.value as? String) ?? "" }
        for back in backs {
            let button = app.buttons["pass.pick.face.\(back.id)"].firstMatch
            guard button.waitForExistence(timeout: 10) else { return XCTFail("券面「\(back.name)」のボタンが無い") }
            // 券面の欄は横に並ぶ。右に隠れていたら一つ前の券面の上で左へ払う・下に隠れていたら送る（testCapturesPassFaces と同じ）
            var swipes = 0
            while !button.isHittable, swipes < 4 {
                let previous = app.buttons["pass.pick.face.\(back.id - 1)"].firstMatch
                if button.frame.minX > app.frame.maxX - 40, previous.exists {
                    previous.swipeLeft()
                } else {
                    app.swipeUp()
                }
                Thread.sleep(forTimeInterval: 1)
                swipes += 1
            }
            guard button.isHittable else { return XCTFail("券面「\(back.name)」を押せない") }
            button.tap()
            Thread.sleep(forTimeInterval: 1)
            // 見本が画面の上に隠れていたら戻す
            var pulls = 0
            while card.frame.minY < 60, pulls < 4 {
                app.swipeDown()
                Thread.sleep(forTimeInterval: 1)
                pulls += 1
            }
            guard flip.waitForExistence(timeout: 5), flip.isHittable else { return XCTFail("「裏を見る」を押せない") }
            flip.tap()
            Thread.sleep(forTimeInterval: 2)
            XCTAssertTrue(side().hasSuffix("裏"), "「裏を見る」で裏返らない（\(back.name)・\(side())）")
            XCTAssertTrue(card.label.contains("ご案内"), "裏に「ご案内」の帯が無い（\(back.name)・\(card.label)）")
            if back.id != 0 {
                XCTAssertTrue(card.label.contains(back.name), "裏が券面「\(back.name)」を言わない＝マルス券の裏のまま（\(card.label)）")
            }
            shoot(app, back.shot)
            // 表に戻す（次の券面を選ぶ）
            flip.tap()
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertTrue(side().hasSuffix("表"), "「表を見る」で表に戻らない（\(back.name)・\(side())）")
        }
    }

    /// **自分のカード（乗車券の見本）を回す**（2026-10-16 owner の頼み）: マイページ → 設定 → すれちがい →
    /// わたしの乗車券。見本は届いたカードと同じ回る部品（`PassSpinCard`）。起動の鍵（`-JPPreviewPass`）で区間を
    /// 「東京 → フランス」・ひとことつきにしてあるので、表（字数の違う発・着がそろうか）と裏を撮る。
    ///
    /// 画面まで行けなければ撮らずに抜ける。**出たのに「裏を見る」が無い・44pt 未満・押しても裏にならない・
    /// 横に回しても裏にならなければ落とす**
    func testCapturesPassOwnCard() {
        guard let (app, card) = openPassPick() else { return }
        Thread.sleep(forTimeInterval: 3)
        // 呼び名は「わたしの乗車券」（2026-10-17 owner）
        XCTAssertTrue(app.navigationBars["わたしの乗車券"].firstMatch.exists, "選ぶ画面の題が「わたしの乗車券」でない")
        // 表はマルス券（2026-10-17）: 「東京発、フランス着」と読む・「乗車券」の名
        XCTAssertTrue(card.label.contains("発、") && card.label.contains("着"),
                      "見本の区間が「〇〇発、〇〇着」と読めない（\(card.label)）")
        XCTAssertTrue(card.label.contains("乗車券"), "見本の表に「乗車券」が無い（\(card.label)）")
        // 見本の日付・区間・回数は空。**空の欄は出さない**（2026-10-21・前は「—」を出し、読み上げは「なし」）
        XCTAssertFalse(card.label.contains("日付 なし"), "空の欄を出している（\(card.label)）")
        XCTAssertFalse(card.label.contains("—"), "空の欄の「—」をそのまま読ませている（\(card.label)）")
        shoot(app, "85-自分のカード（表・東京→フランス）")
        let flip = app.buttons["pass.pick.flip"].firstMatch
        XCTAssertTrue(flip.exists, "回さずに裏を見る口（「裏を見る」）が無い")
        XCTAssertGreaterThanOrEqual(flip.frame.height, 44, "「裏を見る」が 44pt 未満")
        let value = { (card.value as? String) ?? "" }
        XCTAssertTrue(value().hasSuffix("表"), "読み上げで表と言わない（\(value())）")
        guard flip.isHittable else { return XCTFail("「裏を見る」を押せない") }
        flip.tap()
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(value().hasSuffix("裏"), "「裏を見る」で裏にならない（\(value())）")
        XCTAssertTrue(card.label.contains("届きます"), "見本の裏の裾が自分向け（「届きます」）でない（\(card.label)）")
        shoot(app, "86-自分のカード（裏）")
        // 表に戻してから、指を置いて横に回す（ScrollView の中でも回る・離すと近い面＝裏に吸い付く）
        flip.tap()
        Thread.sleep(forTimeInterval: 1.5)
        let from = card.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.75))
        let to = card.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.75))
        from.press(forDuration: 0.4, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(value().hasSuffix("裏"), "見本を指で横に回しても裏にならない（\(value())）")
        shoot(app, "87-自分のカード（指で回した後）")
    }

    /// **構図を重ねて撮る**（2026-10-10・2026-10-17 から全員無料）: 投稿のシートの4つ目の入口 → 作例なしの撮る画面 →
    /// 構図のシート → 黄金螺旋を選んで重ねた撮る画面。シミュレータにカメラは無いので映像の枠は「カメラを使えません」で、
    /// 線は起動の鍵（`-JPComposeGuidePreview`・Debug のみ）があるときだけ重なる。
    ///
    /// 入口・画面が出なければ撮らずに抜ける（この試験の決まり）。**出たのに中身が違えば落とす**
    /// （作例なしなのに上の札がある・構図の行が無い・選んだ構図にならない）。
    /// 終わったら三分割に戻す（構図は端末に覚えるので、あとの試験の絵に残さない）
    func testCapturesCompositionGuide() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPComposeGuidePreview", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return }
        tabBar.buttons.element(boundBy: 2).tap()
        let entry = app.buttons["post.choice.composition"].firstMatch
        guard entry.waitForExistence(timeout: 5) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "40b-投稿の選択（構図を重ねて撮るの入口）")
        guard entry.isHittable else { return }
        XCTAssertGreaterThanOrEqual(entry.frame.height, 44, "構図を重ねて撮るの入口が 44pt 未満")
        entry.tap()

        // 前提はそろった（入口が出て押せた・Pro の確かめは起動の鍵で飛ばす）。アプリは投稿のシートが
        // 閉じきってから撮る画面を開く（`RootView.openCompositionAfterPostSheet`）ので、出なければ落とす
        let close = app.buttons["composeGuide.close"].firstMatch
        guard close.waitForExistence(timeout: 15) else {
            shoot(app, "13i-構図を重ねて撮る（出なかった）")
            XCTFail("投稿のシートの「構図を重ねて撮る」を押したのに撮る画面が出ない")
            return
        }
        // 作例なし: 構図の行はある・上の札（作例の番号）と作例の切り替えは無い
        let row = app.buttons["composeGuide.composition"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "撮る画面に構図の行が無い")
        XCTAssertFalse(app.descendants(matching: .any)["composeGuide.counter"].firstMatch.exists,
                       "作例なしなのに作例の番号の札が出ている")
        XCTAssertFalse(app.buttons["composeGuide.switch"].firstMatch.exists, "作例なしなのに作例の切り替えが出ている")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "13i-構図を重ねて撮る（作例なし）")
        defer {
            if close.exists, close.isHittable { close.tap() }
            Thread.sleep(forTimeInterval: 1)
        }
        guard row.isHittable else { return }
        XCTAssertGreaterThanOrEqual(row.frame.height, 44, "構図の行が 44pt 未満")
        row.tap()

        // 構図のシート。黄金比の段へ飛んでから黄金螺旋を選ぶ
        let golden = app.buttons["composition.chip.golden"].firstMatch
        guard golden.waitForExistence(timeout: 8) else {
            XCTFail("構図の行を押したのに構図のシートが出ない")
            return
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "13j-構図のシート")
        // 段へ飛ぶチップは見た目 32、当たりは縮んだあとも 44 前後（札 #768）
        assertSheetTap(golden, "composition.chip.golden")
        if golden.isHittable { golden.tap() }
        Thread.sleep(forTimeInterval: 1)
        let spiral = app.buttons["composition.card.goldenSpiral"].firstMatch
        var swipes = 0
        while swipes < 4, !(spiral.exists && spiral.isHittable) {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            swipes += 1
        }
        guard spiral.exists, spiral.isHittable else { return }
        spiral.tap()
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("黄金螺旋"), "選んだ構図にならない: \(row.label)")
        shoot(app, "13k-黄金螺旋を重ねた撮る画面")

        // 三分割に戻す（あとの試験・次の回の絵に残さない）
        guard row.isHittable else { return }
        row.tap()
        let thirds = app.buttons["composition.card.thirds"].firstMatch
        let chip = app.buttons["composition.chip.classic"].firstMatch
        if chip.waitForExistence(timeout: 5), chip.isHittable { chip.tap() }
        Thread.sleep(forTimeInterval: 1)
        if thirds.waitForExistence(timeout: 5), thirds.isHittable { thirds.tap() }
        Thread.sleep(forTimeInterval: 1)
    }

    /// **Pro の案内**（板 63・審査に出す画面写真）。見本の利用者には Pro の案内へ行く口が無い
    /// （公開プロフィールでは Pro・設定の行は「App Store で管理」）ので、`-JPPreviewPaywall YES`
    /// （Debug のみ・見本の利用者で入っているときだけ・`PreviewSession.opensPaywall`）でマイページを
    /// 開いたときに1度だけ出す。**主ボタン（購入）は押さない**。出なければ落とす（札 #531・前は撮らずに抜けて黙って緑だった）
    func testCapturesProPaywall() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewPaywall", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return unreached(app, "tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4") }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["paywall.purchase"].firstMatch.waitForExistence(timeout: 20) else { return unreached(app, "app.buttons[\"paywall.purchase\"].firstMatch.waitForExistence(timeout: 20)") }
        // 上の写真（朝の公開写真・写真の一覧を読んでから選ぶ）と値段が届くのを待つ。
        // run 389 は 4 秒で撮り、上の写真がまだ黒かった
        Thread.sleep(forTimeInterval: 10)
        shoot(app, "81-Pro の案内")
        // 値段と主ボタンは画面の下に固定してあり、送らなくても押せる
        XCTAssertTrue(app.buttons["paywall.purchase"].firstMatch.isHittable, "開いた瞬間に「Pro をはじめる」が押せない")
        XCTAssertTrue(app.buttons["paywall.plan.yearly"].firstMatch.isHittable, "開いた瞬間に値段が見えない")
        // **送れたときだけ下を撮る**（1画面に収まる端末では 81 と同じ絵になる・「15-マイページ（下）」と同じ決まり）
        let restore = app.buttons["paywall.restore"].firstMatch
        let before = restore.exists ? restore.frame.origin.y : nil
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        let after = restore.exists ? restore.frame.origin.y : nil
        if let before, let after, abs(before - after) > 1 {
            shoot(app, "81b-Pro の案内（下・注記と復元）")
        }
        let close = app.buttons["paywall.close"].firstMatch
        if close.waitForExistence(timeout: 5), close.isHittable { close.tap() }
    }

    /// **行きたい場所の光と天気**（Pro・板 LightAlert・2026-10-09）: 設定の「旅と写真」の「行きたい場所の光と天気」→
    /// 一覧「行きたい場所の光（今週）」。見本（`-JPLightForecastPreview sample`・DEBUG だけ・本物の予報ではない）と
    /// 空の姿（`empty`）を1枚ずつ。出なければ撮らない（この試験の決まり）
    func testCapturesLightForecast() {
        for (mode, name) in [("sample", "84-光と天気の知らせ"), ("empty", "84b-光と天気の知らせ（空）")] {
            let app = XCUIApplication.jp()
            app.launchArguments += ["-legal.consent.version", "0"]
            app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
            app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
            app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
            app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
            app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
            app.launchArguments += ["-JPLightForecastPreview", mode]
            app.launch()

            let agree = app.buttons["legal.agree"]
            if agree.waitForExistence(timeout: 30) { agree.tap() }
            let tabBar = app.tabBars.firstMatch
            guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
            tabBar.buttons.element(boundBy: 4).tap()
            guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 15) else { return }
            let gear = app.buttons["設定"].firstMatch
            guard gear.waitForExistence(timeout: 5), gear.isHittable else { return }
            gear.tap()
            // 2026-12-10（設定の案 A）: 行は「旅と写真」の頭（前は Pro の節）。届くまで送る
            let row = app.buttons["settings.lightForecast"].firstMatch
            guard row.waitForExistence(timeout: 10) else { return }
            var swipes = 0
            while !row.isHittable || row.frame.maxY > app.windows.firstMatch.frame.maxY - 80, swipes < 6 {
                app.swipeUp()
                Thread.sleep(forTimeInterval: 1)
                swipes += 1
            }
            guard row.isHittable else { return }
            row.tap()
            let ready = mode == "sample"
                ? app.buttons["lightForecast.card"].firstMatch
                : app.descendants(matching: .any)["lightForecast.attribution"].firstMatch
            XCTAssertTrue(ready.waitForExistence(timeout: 20), "札か出典が出ない（\(mode)）")
            // 見本は索引の本物のスポットで組むので、札の写真が読み込まれるのを待つ
            Thread.sleep(forTimeInterval: mode == "sample" ? 4 : 1)
            shoot(app, name)
            if mode == "sample", ready.exists, ready.isHittable {
                // Apple Weather の出典は一覧に必ず出す（Apple の求め）
                XCTAssertTrue(app.descendants(matching: .any)["lightForecast.attribution"].firstMatch.exists, "天気の出典が無い")
                // 札を開いた姿（その場所の7日と「スポットを見る」「経路」）
                let closedValue = ready.value as? String
                ready.tap()
                Thread.sleep(forTimeInterval: 1)
                // 前提（札が開閉の値を持つ）が揃ったら、開いた値に変わる（印と読み上げ・2026-10-11）
                if let closedValue, !closedValue.isEmpty {
                    XCTAssertNotEqual(ready.value as? String, closedValue, "札を押しても開いた値にならない")
                }
                shoot(app, "84a-光と天気の知らせ（札を開いた）")
                let openSpot = app.buttons["lightForecast.openSpot"].firstMatch
                if openSpot.waitForExistence(timeout: 5) {
                    XCTAssertTrue(app.buttons["lightForecast.directions"].firstMatch.exists, "開いた札に「経路」が無い")
                    if openSpot.isHittable {
                        openSpot.tap()
                        XCTAssertTrue(app.buttons["spot.official.wish"].firstMatch.waitForExistence(timeout: 10),
                                      "「スポットを見る」でスポットの頁が開かない")
                        Thread.sleep(forTimeInterval: 2)
                        shoot(app, "84c-光と天気の知らせ（スポットを見る）")
                    }
                }
            }
            app.terminate()
        }
    }

    /// **探すの「季節・時間帯で絞る」**（2026-10-03・戦略の計画6）。発見の顔の「季節・時間帯から探す」で
    /// 「秋」を押した1枚（秋の案内のある撮影スポットと、秋に撮った写真）と、続けて「夕」を重ねた1枚。
    ///
    /// 札は名指しで探す（`search.season.autumn`・`search.dayPart.evening`）。段が画面の下にあれば少しずつ送る。
    /// **別の試験にしてある**（一巡の「11-探す」の絵に絞った状態を持ち越さない）。出なければ落とす（札 #531・前は撮らずに抜けて黙って緑だった）
    func testCapturesSearchSeasonTimeFilter() {
        let app = XCUIApplication.jp()
        // 一巡と同じ立ち上げ方（意味は `testCapturesEveryScreen` の注記）
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 1 else { return unreached(app, "tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 1") }
        tabBar.buttons.element(boundBy: 1).tap()
        // 2026-12-02（札 #797・案A）: 季節と時間帯のチップは最初の画面から外し、検索を送った後の絞り込みに残した
        let searchField = app.textFields["search.field"].firstMatch
        guard searchField.waitForExistence(timeout: 20) else { return unreached(app, "search.field") }
        searchField.tap()
        searchField.typeText("京都\n")

        let autumn = app.buttons["search.season.autumn"].firstMatch
        guard autumn.waitForExistence(timeout: 20) else { return unreached(app, "autumn.waitForExistence(timeout: 20)") }
        var swipes = 0
        while !autumn.isHittable, swipes < 6 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            swipes += 1
        }
        guard autumn.isHittable else { return unreached(app, "autumn.isHittable") }
        autumn.tap()
        // 撮影スポットの索引と写真の絵が描かれるのを待つ（枠だけの絵を「壊れている」と読み違えない）
        Thread.sleep(forTimeInterval: 4)
        shoot(app, "11c-探す（季節で絞る・秋）")

        let evening = app.buttons["search.dayPart.evening"].firstMatch
        guard evening.waitForExistence(timeout: 5) else { return unreached(app, "時間帯の札（search.dayPart.evening）が無い") }
        // 札 #531（run 1308 の絵）: 「秋」を押すと結果の並びが出て、季節と時間帯の札の段は画面の上へ送られている
        // （札は在るが押せない）。短い引きで上へ戻してから押す（上限あり）
        //
        // 札 #623（run 1387 の要素の木）: 結果を縦に送る枠の上端は y=284.7 で、その上（233.7〜277.7）は貼り付いた種類の
        // チップの段。季節と時間帯の段が y=251.7〜295.7 と半分以上その下に隠れていても、前の条件
        // （下端 < 高さ×0.3 = 286.8）では引かずに止まり、続けて横に送る指（「冬」の中心 y=273.7）が種類の段に当たって
        // 段が動かなかった。隠れているかは、縦に送る枠（「夕」を含む枠でいちばん高いもの）の上端と段の上端で見る
        let contentTop = app.scrollViews.containing(.button, identifier: "search.dayPart.evening")
            .allElementsBoundByIndex.map(\.frame).max { $0.height < $1.height }?.minY ?? app.frame.height * 0.3
        var pulls = 0
        while !evening.isHittable, evening.frame.minY < contentTop, pulls < 6 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)),
                       withVelocity: .slow, thenHoldForDuration: 0.3)
            Thread.sleep(forTimeInterval: 1)
            pulls += 1
        }
        // 札 #531（run 1319 の絵・枠 358,277 44x44）: 季節を選ぶと段の右端に「すべて解除」（固定）が出て、
        // 横に送る札の並びの右が狭まり、「夕」はその下に隠れていた。段の上で、隠れた分だけ左へ送る
        let clear = app.buttons["search.clearTimeFilters"].firstMatch
        if !evening.isHittable, clear.exists, evening.frame.maxX > clear.frame.minX {
            let from = app.buttons["search.season.winter"].firstMatch
            let start = (from.exists ? from : evening).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -(evening.frame.maxX - clear.frame.minX + 24), dy: 0)),
                        withVelocity: .slow, thenHoldForDuration: 0.3)
            Thread.sleep(forTimeInterval: 1)
        }
        guard evening.isHittable else {
            return unreached(app, "時間帯の「夕」を押せる所へ戻せない（\(pulls) 回引いた・枠 \(evening.frame)・縦に送る枠の上端 \(contentTop)・enabled=\(evening.isEnabled)）")
        }
        evening.tap()
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "11d-探す（季節と時間帯で絞る・秋の夕方）")
    }

    // MARK: - AI に頼む（札 #652、#662、#663、#675）

    /// **AI に頼む**の画面の絵（札 #675・2026-11-21 判断・Artifact「AI に頼む 独立の案」の案1。答えの見た目は #663 の案A）。
    /// 上の帯の「✦ AI に頼む」から開く全画面。見本の口（`-JPAskFixture`）で、サーバーへは送らない。
    ///
    /// 2026-11-20 判断（回 1619〜1650）: 1つの試験では1回だけ起動し、アプリを閉じるのは次の試験の頭に任せる（自分で閉じると
    /// 返らないことがあった）。終わりにキーボードを閉じる
    private func launchSearchAsk(mode: String = "", largeText: Bool = false, tabIndex: Int = 0, extra: [String] = []) -> XCUIApplication? {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPAskFixture", "YES"]
        // ログインした画面を撮る（ログインしていないと AI を使わず言葉の表で答えるので、答えと帯の絵にならない）
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        if !mode.isEmpty { app.launchArguments += ["-JPAskFixtureMode", mode] }
        if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"] }
        app.launchArguments += extra
        enablePerfProbe(app)
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > tabIndex else {
            unreached(app, "tabBar")
            return nil
        }
        tabBar.buttons.element(boundBy: tabIndex).tap()
        return app
    }

    /// 上の帯の「✦ AI に頼む」を押して、AI の画面を開く
    private func openAskScreen(_ app: XCUIApplication) -> Bool {
        let entry = app.buttons["header.ask"].firstMatch
        guard entry.waitForExistence(timeout: 20) else {
            unreached(app, "header.ask")
            return false
        }
        entry.tap()
        guard app.textFields["ask.field"].firstMatch.waitForExistence(timeout: 10) else {
            unreached(app, "ask.field")
            return false
        }
        return true
    }

    /// AI の画面の欄に打って、送信のボタンで頼む（札 #662 の決まり）。答えが出て、札の写真と地図が描かれるまで待つ
    private func askViaSendButton(_ app: XCUIApplication, _ text: String, answerID: String = "search.ask.answer") -> Bool {
        let field = app.textFields["ask.field"].firstMatch
        field.tap()
        guard waitForKeyboardFocus(field) else {
            unreached(app, "AI の欄に焦点が来ない")
            return false
        }
        field.typeText(text)
        let send = app.buttons["ask.send"].firstMatch
        guard send.waitForExistence(timeout: 5) else {
            unreached(app, "ask.send")
            return false
        }
        send.tap()
        guard app.descendants(matching: .any)[answerID].firstMatch.waitForExistence(timeout: 30) else {
            unreached(app, answerID, probes: ["search.ask.loading", "search.ask.thread"])
            return false
        }
        Thread.sleep(forTimeInterval: 4)
        return true
    }

    /// 終わりに状態を出し、キーボードを閉じる（閉じるのは次の試験の頭に任せる）
    private func finishSearchAsk(_ app: XCUIApplication, scene: String) {
        func value(_ id: String) -> String {
            let e = app.descendants(matching: .any)[id].firstMatch
            return e.exists ? (e.value as? String ?? "-") : "missing"
        }
        print("measured [ask-end] scene=\(scene) keyboard=\(app.keyboards.count) ask=[\(value("search.ask.probe"))]")
        if app.keyboards.count > 0 {
            app.typeText("\n")
            let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 0"), object: app.keyboards)
            _ = XCTWaiter.wait(for: [gone], timeout: 5)
        }
    }

    /// 11z1 AI の画面（何も頼んでいない: 例の札）。11z0 探すに頼みの形を打ったとき（結果の上の「✦ AI に頼む」の1行）
    func testCapturesSearchAskField() {
        guard let app = launchSearchAsk() else { return }
        // 帯の「✦ AI に頼む」とロゴが重ならないか（確かめ役の指摘・狭い iPhone は ✦ だけ・`AskEntryButton.labelMinWindowWidth`）
        // 回 1664: 「Journey Photo」の名前では帯（幅 440）全体が当たったので、ロゴの場所は「AI に頼む」の左端から測る。
        // ロゴは絵 19 ＋ 間 8 ＋ 字（縮めて約120）で約147 要る（左の余白 16 を引く）
        let entry = app.buttons["header.ask"].firstMatch
        if entry.waitForExistence(timeout: 20) {
            let window = app.windows.firstMatch.frame.width
            print("measured [header] window=\(window) ask=\(entry.frame) logoRoom=\(entry.frame.minX - 16)")
            XCTAssertGreaterThanOrEqual(entry.frame.minX - 16, 147, "ロゴの場所が足りない（窓 \(window)）")
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "11zf-ホーム（帯の ✦ AI に頼む、白）")
        }
        guard openAskScreen(app) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "11z1-AI に頼む（何も頼んでいない、例の札）")
        app.buttons["ask.close"].firstMatch.tap()
        // 探すに頼みの形を打つ → 結果の上に1行（押すまで AI は呼ばない）
        let tabBar = app.tabBars.firstMatch
        tabBar.buttons.element(boundBy: 1).tap()
        let field = app.textFields["search.field"].firstMatch
        guard field.waitForExistence(timeout: 20) else { return unreached(app, "search.field") }
        field.tap()
        guard waitForKeyboardFocus(field) else { return unreached(app, "探すの欄に焦点が来ない") }
        field.typeText("近くで夕日がきれいな所は？")
        guard app.buttons["search.askRow"].firstMatch.waitForExistence(timeout: 5) else { return unreached(app, "search.askRow") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "11z0-探す（頼みの形を打つと AI に頼むの1行）")
        finishSearchAsk(app, scene: "field")
    }

    /// 11z3 作りの質問は断る（明朝 18 の1行。回数を使わない）
    func testCapturesSearchAskRefusal() {
        guard let app = launchSearchAsk(), openAskScreen(app),
              askViaSendButton(app, "このアプリの作りを教えて", answerID: "search.ask.refusal") else { return }
        shoot(app, "11z3-AI に頼む（作りの質問は断る）")
        finishSearchAsk(app, scene: "refusal")
    }

    /// 11z5 端末の AI が「- 名前: 説明」の箇条で答えた形（札 #663）。11z7 札を横に送ると、地図のピンが大きくなる（案A）
    func testCapturesSearchAskBullets() {
        guard let app = launchSearchAsk(mode: "bullets"), openAskScreen(app),
              askViaSendButton(app, "香川でおすすめの観光スポットを教えて") else { return }
        shoot(app, "11z5-AI に頼む（箇条書きの答えを札に振り分けた）")
        let card = app.descendants(matching: .any)["search.ask.card"].firstMatch
        if card.waitForExistence(timeout: 5) {
            card.swipeLeft()
            Thread.sleep(forTimeInterval: 1.5)
            shoot(app, "11z7-AI に頼む（札を横に送った）")
        }
        finishSearchAsk(app, scene: "bullets")
    }

    /// 11z6 同じ箇条の答えを大きな字（アクセシビリティの L）で。帯の入口は ✦ だけになり、札の幅が 86% に広がる
    func testCapturesSearchAskLargeText() {
        guard let app = launchSearchAsk(mode: "bullets", largeText: true) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "11z8-ホーム（大きな字、帯の AI に頼むは ✦ だけ）")
        guard openAskScreen(app), askViaSendButton(app, "香川のおすすめの観光スポットを教えて") else { return }
        shoot(app, "11z6-AI に頼む（大きな字）")
        finishSearchAsk(app, scene: "largeText")
    }

    // MARK: 答えの形（札 #675・2026-11-21 判断・Artifact「AI に頼む 独立の案」版3「答えの形 磨いた推奨」）

    /// 11z9 札1枚を広く（見どころ3つ、小さな地図）。11za 下へ送って一手（旅行プランにする、仲間に送る）と次に頼めること。
    /// 11zb 仲間に送るのシート（送るのはリンクだけ）
    func testCapturesSearchAskOne() {
        // 頼みはほかの試験と違えておく（同じ日の同じ頼みは控えから出て、使い切った帯が出なかった・回 1658。`testSearchAskUsedUpShowsOneBand` と同じ）
        guard let app = launchSearchAsk(mode: "one"), openAskScreen(app),
              askViaSendButton(app, "京都で紅葉が見られる寺を教えて") else { return }
        shoot(app, "11z9-AI に頼む（札1枚を広く）")
        let chips = app.descendants(matching: .any)["ask.nextChips"].firstMatch
        if chips.waitForExistence(timeout: 5), !chips.isHittable {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1.5)
        }
        shoot(app, "11za-AI に頼む（一手と次に頼めること）")
        let share = app.buttons["ask.act.share"].firstMatch
        guard share.waitForExistence(timeout: 5) else { return unreached(app, "ask.act.share") }
        share.tap()
        // 回 1658、1660 の要素の木: 1行は出ていたが、送るシートの入れ物の名前（`sendSheet`）が中の名前を上書きしていた。字で探す
        let what = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", "をリンクで送ります")).firstMatch
        guard what.waitForExistence(timeout: 10) else { return unreached(app, "仲間に送るの「リンクで送ります」の1行") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "11zb-AI に頼む（仲間に送る、リンクで送る）")
        finishSearchAsk(app, scene: "one")
    }

    /// 11zc 旅行プランを作る頼み: 押した直後から流れの骨格。11zd 旅行プランの AI の答えを流れの形で（番号の線、移動の目安、
    /// 仲間に送る、旅行プランを開く）。見本の旅行プランと見本の旅行プランの AI（サーバーへは送らない）
    func testCapturesSearchAskPlan() {
        guard let app = launchSearchAsk(extra: ["-JPTripPlanFixture", "YES", "-JPTripAIFixture", "YES", "-JPTripAIFixtureDelay", "4"]),
              openAskScreen(app) else { return }
        let field = app.textFields["ask.field"].firstMatch
        field.tap()
        guard waitForKeyboardFocus(field) else { return unreached(app, "AI の欄に焦点が来ない") }
        field.typeText("京都で2日の旅行プランにして")
        let send = app.buttons["ask.send"].firstMatch
        guard send.waitForExistence(timeout: 5) else { return unreached(app, "ask.send") }
        send.tap()
        if app.descendants(matching: .any)["search.ask.loading"].firstMatch.waitForExistence(timeout: 5) {
            Thread.sleep(forTimeInterval: 0.5)
            shoot(app, "11zc-AI に頼む（旅行プランの流れの骨格）")
        }
        guard app.descendants(matching: .any)["search.ask.plan"].firstMatch.waitForExistence(timeout: 60) else {
            return unreached(app, "search.ask.plan", probes: ["search.ask.probe", "search.ask.thread"])
        }
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "11zd-AI に頼む（旅行プランの流れ）")
        finishSearchAsk(app, scene: "plan")
    }

    /// 11zf 旅行プランの流れの時刻（札 #677・案A）: 場所の左に着く時刻、上に「時刻は目安です」、「出発 9:00」を押して時刻を選ぶ。
    /// 11zg 11:00 を選ぶと時刻がそろってずれる。移動の目安の行は押すと経路を開く（見本では地図のアプリへ出ず、開いた手段を数えに残す）。
    /// 出なければ撮らずに抜ける。終わりに 9:00 へ戻す（覚えた時刻をほかの試験に残さない）
    func testCapturesSearchAskPlanTimes() {
        guard let app = launchSearchAsk(extra: ["-JPTripPlanFixture", "YES", "-JPTripAIFixture", "YES"]),
              openAskScreen(app) else { return }
        let field = app.textFields["ask.field"].firstMatch
        field.tap()
        guard waitForKeyboardFocus(field) else { return unreached(app, "AI の欄に焦点が来ない") }
        field.typeText("東京で1日の旅行プランを作って")
        let send = app.buttons["ask.send"].firstMatch
        guard send.waitForExistence(timeout: 5) else { return unreached(app, "ask.send") }
        send.tap()
        guard app.descendants(matching: .any)["search.ask.plan"].firstMatch.waitForExistence(timeout: 60) else {
            return unreached(app, "search.ask.plan", probes: ["search.ask.probe", "search.ask.thread"])
        }
        let note = app.staticTexts["trip.time.note"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5), "「時刻は目安です」の一行が無い")
        let start = app.buttons["search.ask.start"].firstMatch
        guard start.waitForExistence(timeout: 5) else { return unreached(app, "search.ask.start") }
        let move = app.buttons["search.ask.move"].firstMatch
        let moveLine = "ASKMOVE button=\(move.exists) hint=\(move.exists ? move.label : "-")"
        print(moveLine)
        XCTContext.runActivity(named: moveLine) { _ in }
        start.tap()
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "11zf-AI に頼む（旅行プランの時刻、出発を選ぶ）")
        let eleven = app.buttons.matching(identifier: "trip.time.choice").matching(NSPredicate(format: "label == %@", "11時")).firstMatch
        guard eleven.waitForExistence(timeout: 5) else { return unreached(app, "出発の時刻のチップ 11時") }
        eleven.tap()
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "11zg-AI に頼む（旅行プランの時刻、11時に出たとき）")
        XCTAssertTrue(start.label.contains("11時"), "出発の時刻が変わらない: \(start.label)")
        // 9:00 へ戻す
        start.tap()
        let nine = app.buttons.matching(identifier: "trip.time.choice").matching(NSPredicate(format: "label == %@", "9時")).firstMatch
        if nine.waitForExistence(timeout: 5) { nine.tap() }
        finishSearchAsk(app, scene: "planTimes")
    }

    /// 11ze 続けて頼むと、前の答えは「質問と中身の1行」に畳む（押すと開く）
    func testCapturesSearchAskFold() {
        guard let app = launchSearchAsk(), openAskScreen(app),
              askViaSendButton(app, "香川で夕日がきれいな所を教えて"),
              askViaSendButton(app, "京都で紅葉の名所を教えて", answerID: "ask.fold") else { return }
        app.swipeDown()
        Thread.sleep(forTimeInterval: 1.5)
        shoot(app, "11ze-AI に頼む（前の答えを畳んだ）")
        finishSearchAsk(app, scene: "fold")
    }

    /// **文で探す**（札 #623 の案2・2026-11-15 判断）。「京都 紅葉 夜」と打って「検索」を押すと、
    /// 字の語「京都」と季節「秋」と時間帯「夜」の札が「こう読みました」に出て、季節と時間帯のチップも選んだ状態になる。
    /// 札を押すと外れる。「雨でも撮れる所」は絞らず、そのことを1行で言う。
    ///
    /// 文は言葉の表で読む（AI は使わない）。端末の AI は切っておく（`-JPOnDeviceAI off`）——絵の中身を毎回同じにするため
    func testCapturesSearchSentence() {
        let app = XCUIApplication.jp()
        // 一巡と同じ立ち上げ方（意味は `testCapturesEveryScreen` の注記）
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPOnDeviceAI", "off"]
        // 0件の外し方の動きを見えない要素に出す（回 1383 で外さなかった理由を数で取る）
        app.launchArguments += ["-JPSearchReadingProbe", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 1 else { return unreached(app, "tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 1") }
        tabBar.buttons.element(boundBy: 1).tap()

        let field = app.textFields["search.field"].firstMatch
        guard field.waitForExistence(timeout: 20) else { return unreached(app, "search.field.waitForExistence(timeout: 20)") }
        field.tap()
        guard waitForKeyboardFocus(field) else { return unreached(app, "探すの欄に焦点が来ない") }
        field.typeText("京都 紅葉 夜\n")

        let dayPart = app.buttons["search.reading.dayPart"].firstMatch
        guard dayPart.waitForExistence(timeout: 10) || app.buttons["search.reading.dayPart.dropped"].firstMatch.exists else {
            return unreached(app, "「こう読みました」の時間帯の札が出ない",
                             probes: ["search.reading.text", "search.reading.season", "search.reading.season.dropped",
                                      "search.reading.busy"])
        }
        // 撮影スポットの索引と写真の絵が描かれるのを待つ（0件と決まれば、1つ外した形に替わる）
        Thread.sleep(forTimeInterval: 5)
        shoot(app, "11v-探す（文で探す、京都 紅葉 夜）")
        let probe = app.descendants(matching: .any)["search.reading.probe"].firstMatch
        print("measured [search-relax] probe=\(probe.exists ? (probe.value as? String ?? "-") : "missing")")

        // 2026-11-15 判断: 3つ重ねて0件なら、1つ外していちばん多く残る形を自動で見せる。外した札は薄く残り、1行で言う。
        // 押すと元の3つに戻る（本番のデータでは秋と夜の両方の案内がある京都の観光スポットが無く、0件だった・回 1381）
        let droppedIDs = ["search.reading.season.dropped", "search.reading.dayPart.dropped", "search.reading.text.dropped"]
        if let dropped = droppedIDs.map({ app.buttons[$0].firstMatch }).first(where: { $0.exists }) {
            let note = app.staticTexts["search.reading.note"].firstMatch
            XCTAssertTrue(note.exists && note.label.contains("当てはまる所は無いので"), "外したことを1行で言っていない")
            // 結果が出ている: 観光スポットの節か、写真の格子（`search.emptyMap` は写真が0件なら観光スポットがあっても出るので見ない・回 1385）
            let spots = app.descendants(matching: .any)["search.spots"].firstMatch
            let probeText = app.descendants(matching: .any)["search.reading.probe"].firstMatch.value as? String ?? ""
            XCTAssertTrue(spots.exists || probeText.contains("zero=false"), "1つ外しても0件のまま: \(probeText)")
            dropped.tap()
            XCTAssertTrue(dropped.waitForNonExistence(timeout: 5), "薄い札を押しても戻らない")
            Thread.sleep(forTimeInterval: 2)
            shoot(app, "11y-探す（文で探す、外した札を戻した）")
        }
        // 元の3つ（京都、秋、夜）がそろっている。季節と時間帯のチップ（今ある絞り込み）も選んだ状態
        let season = app.buttons["search.reading.season"].firstMatch
        guard season.waitForExistence(timeout: 5) else { return unreached(app, "季節の札が無い") }
        XCTAssertTrue(app.buttons["search.reading.text"].firstMatch.exists, "字の語「京都」の札が無い")
        XCTAssertTrue(dayPart.exists, "時間帯「夜」の札が無い")
        XCTAssertEqual(field.value as? String, "京都", "欄が字の語「京都」になっていない")
        XCTAssertTrue(app.buttons["search.season.autumn"].firstMatch.isSelected, "季節のチップ「秋」が選ばれていない")
        XCTAssertTrue(app.buttons["search.dayPart.night"].firstMatch.isSelected, "時間帯のチップ「夜」が選ばれていない")

        // 札を押すと外れる（季節の札が消え、季節のチップも外れる。ほかの札は残る）
        season.tap()
        XCTAssertTrue(season.waitForNonExistence(timeout: 5), "季節の札を押しても外れない")
        XCTAssertFalse(app.buttons["search.season.autumn"].firstMatch.isSelected, "季節の札を外しても「秋」のチップが残る")
        XCTAssertTrue(dayPart.exists, "季節を外したら時間帯の札まで消えた")
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "11w-探す（文で探す、季節の札を外した）")

        // 欄の無い条件（雨）は絞らず、1行で言う
        let clear = app.buttons["search.clear"].firstMatch
        if clear.exists, clear.isHittable { clear.tap() }
        let clearTimes = app.buttons["search.clearTimeFilters"].firstMatch
        if clearTimes.exists, clearTimes.isHittable { clearTimes.tap() }
        field.tap()
        guard waitForKeyboardFocus(field) else { return unreached(app, "探すの欄に2回目の焦点が来ない") }
        field.typeText("雨でも撮れる所\n")
        let note = app.staticTexts["search.reading.note"].firstMatch
        guard note.waitForExistence(timeout: 10) else { return unreached(app, "「雨」の1行が出ない") }
        XCTAssertTrue(note.label.contains("雨の日に向くか"), "1行が雨のことを言っていない: \(note.label)")
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "11x-探す（文で探す、雨は絞らない）")
    }

    /// **探すの「機材から探す」の札3枚**（2026-10-30 owner 採用・#419）。発見の顔のいちばん下の段なので、
    /// 札（`search.gear.wide` など）が押せる所まで少しずつ送ってから撮る。色の丸の段も同じ絵に入ることが多い。
    /// **別の試験にしてある**（一巡の「11-探す」は上のままの絵）。出なければ落とす（札 #531・前は撮らずに抜けて黙って緑だった）
    func testCapturesSearchGearCards() {
        let app = XCUIApplication.jp()
        // 一巡と同じ立ち上げ方（意味は `testCapturesEveryScreen` の注記）
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 1 else { return unreached(app, "tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 1") }
        tabBar.buttons.element(boundBy: 1).tap()

        // 写真の無い区分は札にしないので、どれか1枚が出ればよい
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'search.gear.'")).firstMatch
        // 札が出ないときは、探すの発見の顔が出ていたか（季節の札）・機材の段の見出しが在るかを一緒に残す
        guard card.waitForExistence(timeout: 20) else {
            return unreached(app, "探すに機材の札（search.gear.*）が 20 秒出ない", probes: ["search.season.autumn", "機材から探す"])
        }
        var swipes = 0
        while !card.isHittable, swipes < 10 {
            app.swipeUp(velocity: .slow)
            Thread.sleep(forTimeInterval: 1)
            swipes += 1
        }
        guard card.isHittable else { return unreached(app, "機材の札を押せる所まで送れない（\(swipes) 回送った・枠 \(card.exists ? "\(card.frame)" : "なし")）") }
        // 札の下に余白が出るまでもう少し送る（段の下端で切れた絵にしない）。
        // 札 #531（run 1308）: 前は `swipeUp(.slow)` を1回足していた。いまの探すは機材の段の下にも写真の並びが続くので、
        // 勢いで札が上の帯の下（枠 y=-9）まで流れて押せなくなった。足りない分（下の札の帯の上 140pt まで）だけ、止めて引く
        let bottom = app.frame.height - 140
        if card.frame.maxY > bottom {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -(card.frame.maxY - bottom))),
                        withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        Thread.sleep(forTimeInterval: 2)
        guard card.isHittable else { return unreached(app, "もう一度送ったら機材の札が押せなくなった（枠 \(card.exists ? "\(card.frame)" : "なし")）") }
        shoot(app, "11e-探す（機材の札・色の丸）")
    }

    /// **画面の状態とそろえ**（デザインの案 第2章・1.1.83・2026-11-12）。
    ///
    /// 1. 電波なし（`-JPPreviewOffline YES`・Debug のみ。**通信は止めない**ので、読めた写真を「前に見た写真」として
    ///    出した形）: ホームの上の帯・探すの上の帯・地図の上のガラスの帯
    /// 2. タグ・色・機材の写真の一覧（写真を切らない組み・すき間 2・端から端まで）——探すの機材の札から開く
    ///
    /// 帯の有無は道しるべ（`home.offline.band`・`search.offline.retry`・`map.stateBand`）で数え、ログに出す。
    /// **別の試験にしてある**（一巡の絵に電波なしを混ぜない）。出なければ撮らない（この試験の決まり）
    func testCapturesStatesOfflineBandsAndTagGrid() {
        let app = XCUIApplication.jp()
        // 一巡と同じ立ち上げ方（意味は `testCapturesEveryScreen` の注記）
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewOffline", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 3 else { return }

        // 1a. ホーム: 前に見た写真の上に帯
        let homeBand = app.descendants(matching: .any)["home.offline.band"].firstMatch
        let homeFound = homeBand.waitForExistence(timeout: 30)
        print("states.offline home.band=\(homeFound)")
        if homeFound {
            Thread.sleep(forTimeInterval: 3)
            shoot(app, "11s-ホーム（電波なし・前に見た写真の上に帯）")
        }

        // 1b. 探す: 上に帯
        tabBar.buttons.element(boundBy: 1).tap()
        let searchRetry = app.buttons["search.offline.retry"].firstMatch
        let searchFound = searchRetry.waitForExistence(timeout: 20)
        print("states.offline search.band=\(searchFound)")
        if searchFound {
            Thread.sleep(forTimeInterval: 3)
            shoot(app, "11t-探す（電波なし・上に帯）")
        }

        // 2. 機材の札 → タグ・色・機材の写真の格子（v2）
        let gear = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'search.gear.'")).firstMatch
        if gear.waitForExistence(timeout: 20) {
            var swipes = 0
            while !gear.isHittable, swipes < 10 {
                app.swipeUp(velocity: .slow)
                Thread.sleep(forTimeInterval: 1)
                swipes += 1
            }
            if gear.isHittable {
                gear.tap()
                // 写真が描かれるのを待つ（枠だけの絵を「壊れている」と読み違えない）
                Thread.sleep(forTimeInterval: 4)
                shoot(app, "11u-機材の写真（TagPhotos v2 の格子）")
                goBack(app)
            }
        }

        // 1c. 地図: ガラスの帯。いま出している帯・札の種類を `map.stateProbe` の値で記録する
        // （2026-11-12: run 1117 で帯が出なかった訳を数で取る）。時間を追って5回読む
        tabBar.buttons.element(boundBy: 3).tap()
        let probe = app.descendants(matching: .any)["map.stateProbe"].firstMatch
        let mapBand = app.descendants(matching: .any)["map.stateBand"].firstMatch
        _ = probe.waitForExistence(timeout: 15)
        for i in 0..<5 {
            Thread.sleep(forTimeInterval: i == 0 ? 1 : 4)
            print("states.offline map.probe[\(i)] band=\(mapBand.exists) \((probe.value as? String) ?? "-")")
        }
        let mapFound = mapBand.waitForExistence(timeout: 10)
        print("states.offline map.band=\(mapFound)")
        let probeNote = XCTAttachment(string: (probe.value as? String) ?? "-")
        probeNote.name = "13h-地図の帯の記録"
        probeNote.lifetime = .keepAlways
        add(probeNote)
        Thread.sleep(forTimeInterval: 2)
        shoot(app, mapFound ? "13h-マップ（電波なし・ガラスの帯）" : "13h-マップ（電波なし・帯の無い回）")
    }

    /// **探すの段へ飛ぶチップ**（2026-12-04 owner 採用の案「探すのチップ」。案の頁の模型と見比べる絵）。
    ///
    /// 1. 最初の画面の頭のチップの1列（頭にいる間はどれも塗らない）
    /// 2. 「機材」を押して、いちばん下の段まで動いた絵（「機材」が真鍮で、列は上に留まっている）。
    ///    手で少し戻してから、もう一度「機材」を押しても届くか（同じチップを続けて押す）
    /// 3. 「時間帯」を押して、時間帯で探すの段（出ていれば）
    ///
    /// **別の試験にしてある**（一巡の「11-探す」は上のまま）。出なければ落とす（`unreached`）
    func testCapturesSearchJumpChips() {
        let app = XCUIApplication.jp()
        // 一巡と同じ立ち上げ方（意味は `testCapturesEveryScreen` の注記）
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 1 else { return unreached(app, "タブ") }
        tabBar.buttons.element(boundBy: 1).tap()

        // 1. 頭のチップ。「場所」の段はいつも出すので、「場所」のチップはいつも在る
        let places = app.buttons["search.jump.places"].firstMatch
        guard places.waitForExistence(timeout: 30) else { return unreached(app, "段へ飛ぶチップ（場所）", probes: ["search.jumps"]) }
        Thread.sleep(forTimeInterval: 4)
        let chips = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'search.jump.'"))
        print("measured jumpChips count=\(chips.count) selected=\(places.isSelected)")
        XCTAssertFalse(places.isSelected, "頭にいる間にチップを塗っている")
        shoot(app, "11f2-探す（段へ飛ぶチップ）")

        // 2. 機材へ飛ぶ（写真が無い区分は段を出さないので、チップが無ければ飛ばす）
        let gear = app.buttons["search.jump.gear"].firstMatch
        if gear.waitForExistence(timeout: 20) {
            gear.tap()
            let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'search.gear.'")).firstMatch
            guard card.waitForExistence(timeout: 10) else { return unreached(app, "機材へ飛んだ後の機材の札") }
            Thread.sleep(forTimeInterval: 2)
            print("measured jumpGear selected=\(gear.isSelected) hittable=\(card.isHittable) chipY=\(gear.frame.minY)")
            XCTAssertTrue(card.isHittable, "機材のチップを押しても機材の段まで動かない")
            XCTAssertTrue(gear.isHittable, "下へ動いた後にチップの列が上に留まっていない")
            XCTAssertTrue(gear.isSelected, "機材の段にいるのに機材のチップを塗っていない")
            shoot(app, "11f3-探す（機材へ飛んだ）")

            // 同じチップを続けて押す: 手で少し戻してから、もう一度「機材」（2回目も届き、機材の段へ戻る）
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 320)),
                        withVelocity: .slow, thenHoldForDuration: 0.3)
            Thread.sleep(forTimeInterval: 1)
            print("measured jumpGearBack selected=\(gear.isSelected) hittable=\(card.isHittable)")
            gear.tap()
            Thread.sleep(forTimeInterval: 2)
            print("measured jumpGearAgain selected=\(gear.isSelected) hittable=\(card.isHittable)")
            XCTAssertTrue(card.isHittable, "同じチップを続けて押しても機材の段へ戻らない")
            XCTAssertTrue(gear.isSelected, "同じチップを続けて押した後に機材のチップを塗っていない")
        }

        // 3. 時間帯へ飛ぶ（当たる時間帯が無い日は段もチップも出さない）
        let dayParts = app.buttons["search.jump.dayParts"].firstMatch
        if dayParts.exists {
            dayParts.tap()
            let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'search.homeDayPart.'")).firstMatch
            guard tile.waitForExistence(timeout: 10) else { return unreached(app, "時間帯へ飛んだ後の時間帯の札") }
            Thread.sleep(forTimeInterval: 2)
            XCTAssertTrue(tile.isHittable, "時間帯のチップを押しても時間帯の段まで動かない")
            shoot(app, "11f4-探す（時間帯で探す）")
        }
    }

    /// **探すの「場所から探す」**（札 #797・2026-12-02・案A。案の頁の模型と見比べる絵）。
    ///
    /// 1. 最初の画面（近くの1行・場所の札6つ・「47都道府県から選ぶ」）。札6つまでが欄の上に収まるかを数で取る
    /// 2. 欄を押した後の候補（欄が空）と、「京都」「hokkaido」と打っている途中の候補
    /// 3. 「47都道府県」の画面（頭と、跳ぶチップで「中部」へ跳んだ小見出し）
    /// 4. 県の一覧（季節のチップと並び・冬で絞った形）、並びのメニュー
    /// 5. 観光スポットの頁で「行きたい」を押した知らせ
    ///
    /// 位置は `measured placeTiles …` でログに出す。**別の試験にしてある**（一巡の「11-探す」は上のまま）。
    /// 出なければ落とす（`unreached`・前は撮らずに抜けて黙って緑だった）
    func testCapturesSearchPlaces() {
        let app = XCUIApplication.jp()
        // 一巡と同じ立ち上げ方（意味は `testCapturesEveryScreen` の注記）
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 1 else { return unreached(app, "タブ") }
        tabBar.buttons.element(boundBy: 1).tap()

        // 1. 最初の画面。件数が入るまで待つ（札の写真はアプリに持つので、件数だけが後から入る）
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'search.place.'"))
        guard tiles.firstMatch.waitForExistence(timeout: 30) else { return unreached(app, "場所の札", probes: ["search.places"]) }
        Thread.sleep(forTimeInterval: 4)
        let field = app.textFields["search.field"].firstMatch
        let sixth = tiles.element(boundBy: min(5, tiles.count - 1))
        print("measured placeTiles count=\(tiles.count) sixthMaxY=\(sixth.frame.maxY) fieldMinY=\(field.frame.minY)")
        XCTAssertEqual(tiles.count, 6, "場所の札が6つでない")
        XCTAssertLessThan(sixth.frame.maxY, field.frame.minY, "場所の札6つが欄の上に収まらない")
        shoot(app, "11f-探す（場所から探す）")

        // 2. 欄を押した後の候補（空）→ 打っている途中
        field.tap()
        guard app.descendants(matching: .any)["search.suggest"].firstMatch.waitForExistence(timeout: 10) else {
            return unreached(app, "欄を押した後の候補")
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "11g-探す（欄を押した後の候補）")
        field.typeText("京都")
        guard app.buttons["search.suggest.prefecture"].firstMatch.waitForExistence(timeout: 10) else {
            return unreached(app, "「京都」の候補の都道府県", probes: ["search.suggest"])
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "11h-探す（打っている途中の候補・京都）")
        let clear = app.buttons["search.clear"].firstMatch
        if clear.exists { clear.tap() }
        field.typeText("hokkaido")
        if app.buttons["search.suggest.prefecture"].firstMatch.waitForExistence(timeout: 10) {
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "11h2-探す（打っている途中の候補・ローマ字）")
        }
        let cancel = app.buttons["search.cancel"].firstMatch
        guard cancel.waitForExistence(timeout: 5) else { return unreached(app, "キャンセル") }
        cancel.tap()

        // 3. 47都道府県
        let grid = app.buttons["search.prefectures"].firstMatch
        guard grid.waitForExistence(timeout: 10) else { return unreached(app, "47都道府県から選ぶ") }
        if !grid.isHittable { app.swipeUp(velocity: .slow); Thread.sleep(forTimeInterval: 1) }
        grid.tap()
        guard app.buttons["prefectures.jump.北海道"].firstMatch.waitForExistence(timeout: 15) else {
            return unreached(app, "47都道府県の画面", probes: ["prefectures.list"])
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "11i-47都道府県")
        let chubu = app.buttons["prefectures.jump.中部"].firstMatch
        if chubu.exists, chubu.isHittable {
            chubu.tap()
            Thread.sleep(forTimeInterval: 2)
            shoot(app, "11j-47都道府県（中部へ跳んだ・小見出し）")
        }
        goBack(app)

        // 4. 県の一覧（北海道は冬と夏と秋の札にある。無い月は47都道府県から）
        let hokkaido = app.buttons["search.place.北海道"].firstMatch
        if hokkaido.waitForExistence(timeout: 5), hokkaido.isHittable {
            hokkaido.tap()
        } else {
            grid.tap()
            let tile = app.buttons["prefectures.tile.北海道"].firstMatch
            guard tile.waitForExistence(timeout: 10) else { return unreached(app, "北海道の札") }
            tile.tap()
        }
        guard app.buttons.matching(identifier: "placeList.row").firstMatch.waitForExistence(timeout: 30) else {
            return unreached(app, "県の一覧の行", probes: ["placeList.header", "placeList.list"])
        }
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "11k-県の一覧（北海道）")
        let winter = app.buttons["placeList.chip.season.winter"].firstMatch
        if winter.exists, winter.isHittable {
            winter.tap()
            Thread.sleep(forTimeInterval: 2)
            shoot(app, "11l-県の一覧（冬で絞った）")
            // 絞ったままの一覧だけの地図（2026-12-22）
            let map = app.buttons["placeList.map"].firstMatch
            if map.exists, map.isHittable {
                map.tap()
                let pin = app.buttons["placeList.mapPin"].firstMatch
                if pin.waitForExistence(timeout: 15) {
                    waitUntilStill(pin)
                    shoot(app, "11l2-県の一覧の地図（冬で絞った）")
                }
                goBack(app)
            }
            // 冬のまま、季節の続きの種類も重ねる（2026-12-30）。列の右にあるので、見えるまで送る
            let kind = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'placeList.chip.' AND NOT identifier CONTAINS '.season.' AND NOT identifier CONTAINS '.sight.' AND identifier != 'placeList.chip.all'")).firstMatch
            if kind.exists {
                let chips = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'placeList.chip.'"))
                // 画面の外のチップに `isHittable` を聞くと試験が落ちるので、枠で見る（2026-12-30）
                for _ in 0..<4 where kind.frame.maxX > app.frame.width {
                    chips.allElementsBoundByIndex.last { app.frame.contains($0.frame) }?.swipeLeft(velocity: .slow)
                    waitUntilStill(kind)
                }
                kind.tap()
                pollUntil(what: "種類のチップが選ばれる") { kind.isSelected }
                waitUntilStill(kind)
                shoot(app, "11l3-県の一覧（冬と種類で絞った）")
                XCTAssertTrue(kind.isSelected, "種類のチップが選ばれない")
                XCTAssertTrue(winter.isSelected, "種類を選んだら冬が外れた")
            }
        }
        let sort = app.buttons["placeList.sort"].firstMatch
        if sort.exists, sort.isHittable {
            sort.tap()
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "11m-県の一覧（並びのメニュー）")
            // メニューの外を押して閉じる
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
            Thread.sleep(forTimeInterval: 1)
        }

        // 5. 観光スポットの頁で「行きたい」
        let row = app.buttons.matching(identifier: "placeList.row").firstMatch
        guard row.exists, row.isHittable else { return unreached(app, "県の一覧の行（押せない）") }
        row.tap()
        let wish = app.buttons["spot.official.wish"].firstMatch
        guard wish.waitForExistence(timeout: 20) else { return unreached(app, "行きたい") }
        if !wish.isHittable { app.swipeUp(velocity: .slow); Thread.sleep(forTimeInterval: 1) }
        wish.tap()
        if app.buttons["toast.action"].firstMatch.waitForExistence(timeout: 10) {
            shoot(app, "11n-観光スポット（行きたい場所に入れました）")
        }
        // 外して元に戻す（ほかの試験の絵に「行きたい」を持ち越さない）
        wish.tap()
        Thread.sleep(forTimeInterval: 2)
        goBack(app)
    }

    /// 観光スポットの一覧の見出し（押すと閉じる・開く）。読み上げの名前は「県・国の名前、件数」
    private static func spotIndexSection(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'spotIndex.section' AND label BEGINSWITH %@",
                                         title + "、")).firstMatch
    }

    /// **観光スポットの一覧の見出しを閉じる・開く**（2026-11-30 owner「海外とかアイスランドの他に違うのみたいのに
    /// 閉じれないからスクロールするしかないのめんどくさすぎる」・`SpotIndexFolds`）。
    ///
    /// 1. 「すべて見る」の先（全国の一覧）は、県・国の見出しが閉じて並ぶ（目次の形）。値が「閉じている」かを見て撮る
    /// 2. 「海外」のチップで国の見出しへ跳び、いちばん前の国を開いて撮る（値が「開いている」・行が出る）
    /// 3. 戻って開き直し、**開いた国と見ていた位置が残っている**か（見出しが画面に出ていて、値が「開いている」）を見て撮る
    /// 4. 閉じると、次の国の見出しがすぐ下に出る（行を越えるスクロールが要らない）
    ///
    /// 最後に開いた国を閉じ、頭へ戻してから抜ける（覚えた形を、ほかの試験の絵に持ち越さない）
    func testCapturesSpotIndexFolds() {
        let app = XCUIApplication.jp()
        // 一巡と同じ立ち上げ方（意味は `testCapturesEveryScreen` の注記）
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 1 else {
            return unreached(app, "タブ")
        }
        tabBar.buttons.element(boundBy: 1).tap()

        // 2026-12-02（札 #797・案A）: 全国の一覧は「47都道府県から選ぶ」→ 右上の「全国の一覧」から
        let grid = app.buttons["search.prefectures"].firstMatch
        guard grid.waitForExistence(timeout: 30) else { return unreached(app, "47都道府県から選ぶ", probes: ["search.places"]) }
        var swipes = 0
        while !grid.isHittable, swipes < 6 {
            app.swipeUp(velocity: .slow)
            Thread.sleep(forTimeInterval: 1)
            swipes += 1
        }
        guard grid.isHittable else { return unreached(app, "47都道府県から選ぶ（押せない）") }
        grid.tap()
        let all = app.buttons["prefectures.all"].firstMatch
        guard all.waitForExistence(timeout: 15) else { return unreached(app, "全国の一覧", probes: ["prefectures.list"]) }

        // 画面の中にあるか（`isHittable` は画面の外の要素で「押せる所が無い」と落ちるので、枠の真ん中で見る・run 1990）
        func onScreen(_ element: XCUIElement) -> Bool {
            guard element.exists else { return false }
            let frame = element.frame
            return !frame.isEmpty && app.windows.firstMatch.frame.contains(CGPoint(x: frame.midX, y: frame.midY))
        }
        func openAll() -> Bool {
            all.tap()
            return app.buttons.matching(identifier: "spotIndex.section").firstMatch.waitForExistence(timeout: 15)
        }
        guard openAll() else { return unreached(app, "全国の一覧", probes: ["spotIndex.field", "spotIndex.list"]) }
        Thread.sleep(forTimeInterval: 2)
        let first = app.buttons.matching(identifier: "spotIndex.section").firstMatch
        print("spotIndex.fold first=\(first.label) value=\(String(describing: first.value))")
        XCTAssertEqual(first.value as? String, "閉じている", "全国の一覧の見出しが、開いたときに閉じていない")
        let anyRow = app.buttons.matching(identifier: "spotIndex.row").firstMatch
        XCTAssertFalse(onScreen(anyRow), "閉じた見出しの下に行が出ている")
        shoot(app, "11l-観光スポットの一覧（全国・見出しを閉じた形）")

        // 海外の国へ跳ぶチップ。#785 から海外は地域ごとのチップになったので、国内の地方のすぐ後の「ヨーロッパ」を使う
        // （「海外」は地域の表に無い国だけのまとめで、見本のデータには無い）。見えるまでチップの列を横に送る
        let abroad = app.buttons.matching(NSPredicate(format: "identifier == 'spotIndex.jump' AND label == 'ヨーロッパ'")).firstMatch
        let chipRow = app.buttons.matching(identifier: "spotIndex.jump").firstMatch
        guard abroad.waitForExistence(timeout: 5), chipRow.exists else { return unreached(app, "海外のチップ") }
        let rowY = chipRow.frame.midY / max(app.windows.firstMatch.frame.height, 1)
        var slides = 0
        while !onScreen(abroad), slides < 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: rowY))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: rowY)))
            Thread.sleep(forTimeInterval: 0.5)
            slides += 1
        }
        guard onScreen(abroad), let country = abroad.value as? String, !country.isEmpty else {
            return unreached(app, "海外のチップ（押せない）")
        }
        abroad.tap()
        Thread.sleep(forTimeInterval: 2)
        let header = Self.spotIndexSection(app, country)
        guard header.waitForExistence(timeout: 5), onScreen(header) else {
            return unreached(app, "国の見出し（\(country)）")
        }
        header.tap()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(header.value as? String, "開いている", "「\(country)」を押しても開かない")
        XCTAssertTrue(app.buttons.matching(identifier: "spotIndex.row").firstMatch.waitForExistence(timeout: 5),
                      "「\(country)」を開いても行が出ない")
        shoot(app, "11m-観光スポットの一覧（全国・国を開いた）")

        // 戻って開き直す。開いた国と見ていた位置が残っている
        goBack(app)
        guard all.waitForExistence(timeout: 10), onScreen(all) else { return unreached(app, "すべて見る（戻った後）") }
        guard openAll() else { return unreached(app, "全国の一覧（開き直し）") }
        Thread.sleep(forTimeInterval: 2)
        let again = Self.spotIndexSection(app, country)
        _ = again.waitForExistence(timeout: 5)
        // 離れたときは「\(country)」の見出しがいちばん上だった（11m）。開き直しても、チップの列のすぐ下（見出し1つ分の内）にある。
        // 2026-11-30: 画面の中かだけを見ていた回（run 1997）は、約1画面上に戻ってタブの裏に見出しが隠れていても緑だった
        Thread.sleep(forTimeInterval: 1)
        let chipBottom = app.buttons.matching(identifier: "spotIndex.jump").firstMatch.frame.maxY
        let gap = again.exists ? again.frame.minY - chipBottom : -1
        print("spotIndex.fold reopen exists=\(again.exists) onScreen=\(onScreen(again)) gap=\(gap) value=\(again.exists ? String(describing: again.value) : "-")")
        XCTAssertTrue(onScreen(again) && gap >= 0 && gap < 72,
                      "開き直したら「\(country)」の位置に戻っていない（チップの列の下から \(gap)pt）")
        XCTAssertEqual(again.exists ? again.value as? String : nil, "開いている", "開き直したら「\(country)」が閉じていた")
        shoot(app, "11n-観光スポットの一覧（全国・開き直した）")

        // 閉じると、次の見出しがすぐ下に出る（行を越えるスクロールが要らない）
        guard onScreen(again) else { return }
        again.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(again.value as? String, "閉じている")
        let sections = app.buttons.matching(identifier: "spotIndex.section")
        var next: XCUIElement?
        for i in 0..<sections.count {
            let element = sections.element(boundBy: i)
            if element.label.hasPrefix(country + "、") {
                if i + 1 < sections.count { next = sections.element(boundBy: i + 1) }
                break
            }
        }
        if let next {
            XCTAssertTrue(onScreen(next), "「\(country)」を閉じても次の見出しが画面に出ない")
        }
        shoot(app, "11o-観光スポットの一覧（全国・国を閉じた）")

        // 頭へ戻してから抜ける（覚えた位置を、ほかの試験の絵に持ち越さない）
        // （開き直した一覧のチップの列は頭から並んでいるので、いちばん前の地方のチップが押せる）
        let firstJump = app.buttons.matching(identifier: "spotIndex.jump").firstMatch
        if onScreen(firstJump) { firstJump.tap(); Thread.sleep(forTimeInterval: 1) }
        goBack(app)
    }

    /// **「行きたい場所」を地図で見る**（2026-10-03・3か月の計画の7の第一歩）。マイページの
    /// 右上のしおりの「行きたい場所」（「地図で見る」が見える1枚）と、押した先の地図の1枚。
    ///
    /// 🔴 **鍵なしログインでは `/user/spots` が 401 で、行きたい場所は0件。** 撮るために
    /// **端末の控え（`WishlistStore` の鍵）へ公開済みの撮影スポットを3件、起動引数で入れる**
    /// （UserDefaults の引数の領域。端末には書き込まれず、サーバーにも送られない——同期は
    /// 401 で止まり、`replace` は呼ばれない）。絵の名前にもそう書く（中身と名前を食い違わせない）。
    /// スポットは索引（`app/data/spots.json`）の公開済み・座標ありの行。
    ///
    /// **別の試験にしてある**（一巡の絵に「入れた控え」を混ぜない）。出なければ落とす（札 #531・前は撮らずに抜けて黙って緑だった）
    func testCapturesWishlistMap() {
        let app = XCUIApplication.jp()
        // 一巡と同じ立ち上げ方（意味は `testCapturesEveryScreen` の注記）
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        // 京都・鎌倉・函館（離れた3か所＝枠が全部を囲むかが絵で分かる）
        app.launchArguments += ["-journey-photo-wishlist:\(Self.previewUserId)",
                                "(\"SPOT-fushimi-inari-taisha\",\"SPOT-kenchoji\",\"SPOT-goryokaku\")"]
        // 旅行プランの見本（Debug のときだけ・サーバーへは送らない・`TripPlanFixture`）。「旅行プランに入れる」のシートに出る
        app.launchArguments += ["-JPTripPlanFixture", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return unreached(app, "tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4") }
        tabBar.buttons.element(boundBy: 4).tap()

        // 右上のしおり → 「行きたい場所」
        let saved = app.buttons["mypage.savedButton"].firstMatch
        guard saved.waitForExistence(timeout: 15) else { return unreached(app, "右上のしおり", probes: ["mypage.savedButton"]) }
        waitUntilStill(saved)
        saved.tap()
        let wishTab = app.buttons["saved.tab.places"].firstMatch
        guard wishTab.waitForExistence(timeout: 15) else { return unreached(app, "行きたい場所の札", probes: ["saved.tab.places"]) }
        waitUntilStill(wishTab)
        wishTab.tap()

        let mapLink = app.buttons["mypage.wishlistMap"].firstMatch
        guard mapLink.waitForExistence(timeout: 15) else { return unreached(app, "mapLink.waitForExistence(timeout: 15)") }
        if !mapLink.isHittable {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        guard mapLink.isHittable else { return unreached(app, "mapLink.isHittable") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "62-行きたい場所（撮影用に端末の控えへ3件）")

        // マイページの行には「旅行プランに入れる」を置かない（2026-11-10 owner「マイページはかえなくていい」・札 #519）
        mapLink.tap()

        let pin = app.descendants(matching: .any).matching(identifier: "savedMap.pin").firstMatch
        guard pin.waitForExistence(timeout: 15) else { return unreached(app, "pin.waitForExistence(timeout: 15)") }
        // ピンの写真と地図の絵が描かれるのを待つ
        Thread.sleep(forTimeInterval: 4)
        shoot(app, "63-行きたい場所の地図（撮影用に端末の控えへ3件）")

        // ピンを押すと、その場所の札（「開く ›」つき）が下に出る。この地図からは旅行プランを作らない（2026-12-30）
        let pins = app.descendants(matching: .any).matching(identifier: "savedMap.pin")
        guard let shown = (0..<min(pins.count, 3)).map({ pins.element(boundBy: $0) }).first(where: { $0.isHittable }) else {
            return unreached(app, "押せるピン")
        }
        shown.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "savedMap.card").firstMatch.waitForExistence(timeout: 5),
                      "ピンを押しても場所の札が出ない")
        XCTAssertTrue(app.buttons["savedMap.open"].firstMatch.exists, "場所の札に「開く」が無い")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "savedMap.hint").firstMatch.exists,
                       "押したのに案内の一行が残っている")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "64-行きたい場所の地図でピンを押した（場所の札）")

        // 一覧の先頭の「旅行プランに入れる」から新しく作る: 行きたい場所を全部選んだ日付の段で始まる。
        // **日付と下書きを撮るだけで「保存」は押さない**（押すとプランを作りに行く）。出なければ撮らずに抜ける
        goBack(app)
        let create = app.buttons["mypage.wishlistTrip"].firstMatch
        guard create.waitForExistence(timeout: 10) else { return unreached(app, "mypage.wishlistTrip") }
        if !create.isHittable { app.swipeDown() }
        waitUntilStill(create)
        create.tap()
        // 見本には終わっていないプランがある: 今あるプランに入れるか、新しく作るかを選ぶ（2026-12-30）
        let newPlan = app.buttons["tripAdd.new"].firstMatch
        guard newPlan.waitForExistence(timeout: 15) else { return unreached(app, "tripAdd.new") }
        let add = app.buttons["tripAdd.add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), "入れるボタンが無い")
        XCTAssertFalse(add.isEnabled, "場所を1つも選んでいないのに押せる")
        waitUntilStill(newPlan)
        shoot(app, "64a-旅行プランに入れる（行きたい場所の一覧から）")
        // プランが多いと一覧は画面の下にあり、送るまで作られない
        let choice = app.buttons["tripCreate.choice"].firstMatch
        for _ in 0..<4 where !choice.waitForExistence(timeout: 3) { app.swipeUp() }
        guard choice.exists else { return unreached(app, "tripCreate.choice") }
        if !choice.isHittable { app.swipeUp() }
        waitUntilStill(choice)
        choice.tap()
        waitForPredicate(add, "label CONTAINS %@", ["1か所を"], timeout: 5)
        XCTAssertTrue(add.isEnabled, "場所を選んだのに押せない")
        choice.tap()
        if !newPlan.isHittable { app.swipeDown() }
        waitUntilStill(newPlan)
        newPlan.tap()
        let toDraft = app.buttons["tripCreate.toDraft"].firstMatch
        guard toDraft.waitForExistence(timeout: 10) else { return unreached(app, "toDraft.waitForExistence(timeout: 10)") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "64b-旅行プランを作る・日付（いつ行く？）")
        // 翌月の 10 日と 11 日（今日より前は押せないので、翌月にする）
        let next = app.buttons["tripCreate.nextMonth"].firstMatch
        guard next.waitForExistence(timeout: 5), next.isHittable else { return unreached(app, "next.waitForExistence(timeout: 5), next.isHittable") }
        next.tap()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        guard let month = calendar.date(byAdding: .month, value: 1, to: Date()) else { return unreached(app, "let month = calendar.date(byAdding: .month, value: 1, to: Date())") }
        let parts = calendar.dateComponents([.year, .month], from: month)
        let prefix = String(format: "tripCreate.day.%04d-%02d-", parts.year ?? 0, parts.month ?? 0)
        for day in ["10", "11"] {
            let cell = app.buttons[prefix + day].firstMatch
            guard cell.waitForExistence(timeout: 5), cell.isHittable else { return unreached(app, "cell.waitForExistence(timeout: 5), cell.isHittable") }
            cell.tap()
            Thread.sleep(forTimeInterval: 0.3)
        }
        Thread.sleep(forTimeInterval: 0.5)
        shoot(app, "64c-旅行プランを作る・日付を選んだ（1 泊 2 日）")
        guard toDraft.isHittable else { return unreached(app, "toDraft.isHittable") }
        toDraft.tap()
        let save = app.buttons["tripCreate.save"].firstMatch
        guard save.waitForExistence(timeout: 10) else { return unreached(app, "save.waitForExistence(timeout: 10)") }
        // 日の出・日の入りと写真の縮小版が描かれるのを待つ
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "64d-旅行プランを作る・下書き（時間帯の順・日の出と日の入り）")
    }

    // MARK: - AI で旅行プランを作る（2026-11-15 札 #621・待たせない作り）

    /// 一覧の「AI で作る」の札を押す（無ければ「自分で頼む」→「この内容で作る」）。押した回数を返す。出なければ nil
    private func startTripAI(_ app: XCUIApplication, shootList: Bool) -> Int? {
        guard openTripsRow(app, "trips.plans") else { return nil }
        let card = app.buttons["tripAI.suggestion"].firstMatch
        let ask = app.buttons["tripAI.ask"].firstMatch
        guard ask.waitForExistence(timeout: 20) else { unreached(app, "tripAI.ask"); return nil }
        // 札の写真（詳細）が描かれるのを待つ
        Thread.sleep(forTimeInterval: 3)
        if shootList { shoot(app, "65w-旅行プラン（AI で作るの札）") }
        if card.exists, card.isHittable {
            card.tap()
            return 1
        }
        ask.tap()
        let go = app.buttons["tripAI.askStart"].firstMatch
        guard go.waitForExistence(timeout: 10) else { unreached(app, "tripAI.askStart"); return nil }
        var taps = 2
        for _ in 0..<2 {
            let choice = app.buttons["tripAI.choice"].firstMatch
            if choice.exists, choice.isHittable { choice.tap(); taps += 1 }
        }
        go.tap()
        return taps
    }

    /// **押したらすぐ日程の画面（1日目から埋まる・まだの日は骨組み）→ 保存して日程の画面へ**。
    /// 見本のプラン（`-JPTripPlanFixture`）と見本の AI（`-JPTripAIFixture`・サーバーへは送らない・答えまで 6 秒）。
    /// シミュレーターでは端末の AI が使えない（run 1380 で `modelNotReady`）ので、サーバーの AI の道を通る。出なければ撮らずに抜ける
    func testCapturesTripAIBuilding() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripAIFixture", "YES", "-JPTripAIFixtureDelay", "6"])
        guard let taps = startTripAI(app, shootList: true) else { return }
        let line = "TRIPAI taps-to-plan=\(taps)"
        print(line); XCTContext.runActivity(named: line) { _ in }
        let status = app.descendants(matching: .any)["tripAI.status"].firstMatch
        guard status.waitForExistence(timeout: 10) else { return unreached(app, "tripAI.status") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "65x-AI で作っている日程（骨組み）")
        let card = app.descendants(matching: .any)["tripAI.card"].firstMatch
        guard card.waitForExistence(timeout: 60) else { return unreached(app, "tripAI.card") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "65y-AI で作った日程（並べた理由・替える）")
        // 並べた理由ははじめ1行に畳んである（2026-11-16 A6）。押して開いた姿も撮る
        let folded = app.buttons["tripAI.folded"].firstMatch
        if folded.waitForExistence(timeout: 5), folded.isHittable {
            folded.tap()
            if app.buttons["tripAI.fold"].firstMatch.waitForExistence(timeout: 5) {
                Thread.sleep(forTimeInterval: 1)
                shoot(app, "65y2-AI の並べた理由を開いた")
                app.buttons["tripAI.fold"].firstMatch.tap()
            } else {
                unreached(app, "tripAI.fold")
            }
        } else {
            unreached(app, "tripAI.folded")
        }
        let swap = app.buttons["tripAI.swap"].firstMatch
        if swap.waitForExistence(timeout: 5), swap.isHittable {
            swap.tap()
            if app.buttons["tripAI.swapChoice"].firstMatch.waitForExistence(timeout: 5) {
                Thread.sleep(forTimeInterval: 1.5)
                shoot(app, "65z-AI の日程で1か所を替える")
            }
        }
    }

    /// **画面を離れても作り続け、できたら上の帯で知らせる → 押すとその日程が開く**。一覧に真鍮の点（まだ見ていない）
    func testCapturesTripAIBanner() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripAIFixture", "YES", "-JPTripAIFixtureDelay", "4"])
        guard startTripAI(app, shootList: false) != nil else { return }
        let status = app.descendants(matching: .any)["tripAI.status"].firstMatch
        guard status.waitForExistence(timeout: 10) else { return unreached(app, "tripAI.status") }
        // すぐ戻る（作るのは続く）
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let banner = app.buttons["tripAI.banner"].firstMatch
        guard banner.waitForExistence(timeout: 60) else { return unreached(app, "tripAI.banner") }
        shoot(app, "65u-AI の旅行プランができた知らせ（上の帯）")
        if app.descendants(matching: .any)["trips.unseen"].firstMatch.waitForExistence(timeout: 5) {
            shoot(app, "65v-旅行プラン（まだ見ていない点）")
        }
        guard banner.isHittable else { return unreached(app, "banner.isHittable") }
        banner.tap()
        guard app.descendants(matching: .any)["tripAI.card"].firstMatch.waitForExistence(timeout: 20) else {
            return unreached(app, "帯から開いた日程")
        }
        Thread.sleep(forTimeInterval: 1.5)
        shoot(app, "65t-帯から開いた AI の日程")
    }

    /// **サーバーの AI に初めて送る前の同意のシート（2026-11-22 判断・審査 5.1.2(i)・`AIServerConsent`）**。
    /// 見本の AI でも `-JPAIConsentAsk` で同意前から始める。「やめる」→ 送らずに AI なしで組んだ帯 →「AI で整える」で
    /// もう一度聞く →「同意して続ける」で AI の日程。出なければ撮らずに抜ける
    func testCapturesAIServerConsent() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripAIFixture", "YES", "-JPTripAIFixtureDelay", "1",
                               "-JPAIConsentAsk", "YES"])
        guard startTripAI(app, shootList: false) != nil else { return }
        let sheet = app.descendants(matching: .any)["aiConsent.sheet"].firstMatch
        guard sheet.waitForExistence(timeout: 20) else { return unreached(app, "aiConsent.sheet") }
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.staticTexts["aiConsent.title"].firstMatch.label.contains("AI に送信"), "写真の同意と文が入れ替わった")
        XCTAssertTrue(app.descendants(matching: .any)["aiConsent.privacy"].firstMatch.exists, "プライバシーポリシーへの行が無い")
        shoot(app, "65s1-AI に送る前の同意")
        let cancel = app.buttons["aiConsent.cancel"].firstMatch
        guard cancel.waitForExistence(timeout: 5), cancel.isHittable else { return unreached(app, "aiConsent.cancel") }
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 44, "「やめる」の当たりが 44 に足りない")
        cancel.tap()
        guard sheet.waitForNonExistence(timeout: 10) else { return unreached(app, "aiConsent.sheet が閉じない") }
        let declined = app.buttons["tripAI.band.declined"].firstMatch
        guard declined.waitForExistence(timeout: 60) else { return unreached(app, "tripAI.band.declined") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "65s2-AI に送らずに組んだ帯")
        guard declined.isHittable else { return unreached(app, "tripAI.band.declined.isHittable") }
        declined.tap()
        guard sheet.waitForExistence(timeout: 20) else { return unreached(app, "やめたあとにもう一度聞かない") }
        let agree = app.buttons["aiConsent.agree"].firstMatch
        guard agree.waitForExistence(timeout: 5), agree.isHittable else { return unreached(app, "aiConsent.agree") }
        agree.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10), "同意しても同意のシートが閉じない")
        XCTAssertFalse(app.buttons["tripAI.band.declined"].firstMatch.waitForExistence(timeout: 30),
                       "同意したのに送らずに組んだ帯が残る")
        shoot(app, "65s3-同意して AI で整えた日程")
    }

    /// **今月の回数を使い切った（AI なしで組む・帯から Pro の案内）と、圏外で作れなかった（もう一度）**
    func testCapturesTripAIStates() {
        do {
            let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripAIFixture", "YES", "-JPTripAIFixtureMode", "usedUp"])
            defer { app.terminate() }
            if startTripAI(app, shootList: false) != nil {
                let band = app.buttons["tripAI.band.usedUp"].firstMatch
                if band.waitForExistence(timeout: 60) {
                    Thread.sleep(forTimeInterval: 1.5)
                    shoot(app, "65s-AI の回数を使い切った（AI なしで組んだ）")
                    band.tap()
                    if app.descendants(matching: .any)["paywall.benefit.ai"].firstMatch.waitForExistence(timeout: 10) {
                        Thread.sleep(forTimeInterval: 1)
                        shoot(app, "65r-使い切った帯から開いた Pro の案内（AI が先頭）")
                    }
                } else {
                    unreached(app, "tripAI.band.usedUp")
                }
            }
        }
        do {
            let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripAIFixture", "YES", "-JPTripAIFixtureMode", "offline"])
            defer { app.terminate() }
            if startTripAI(app, shootList: false) != nil {
                if app.descendants(matching: .any)["tripAI.failed"].firstMatch.waitForExistence(timeout: 60) {
                    Thread.sleep(forTimeInterval: 1)
                    shoot(app, "65q-AI の旅行プランを作れなかった（圏外・もう一度）")
                } else {
                    unreached(app, "tripAI.failed")
                }
            }
        }
    }

    // MARK: - 使い勝手の見直し「計画する」（2026-11-16・A2・A5・A6）

    /// **旅の日のホームの札 → 旅のいま → 今日の日程**（A2・2026-12-14 頁23の案3）: 見本の「金沢、福井の旅」（昨日出発・今日は2日目・`-JPTripPlanFixtureOnTrip`）。
    /// 札の右下に「＋」（投稿の入口・当たり 44）、札を1回押すと今日の日まで送った日程（見出し「今日」・縁が真鍮の札）。
    /// 出なければ撮らずに抜ける
    func testCapturesOnTripCardOpensToday() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripPlanFixtureOnTrip", "YES"])
        let post = app.buttons["home.onTrip.post"].firstMatch
        guard post.waitForExistence(timeout: 30) else {
            note(app, "旅の最中の札", "30 秒で札の「＋」が出ない")
            return
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "67a-ホーム（旅の最中の札と＋）")
        XCTAssertGreaterThanOrEqual(post.frame.width, 44, "「＋」の当たりが 44pt 未満")
        XCTAssertGreaterThanOrEqual(post.frame.height, 44, "「＋」の当たりが 44pt 未満")
        // 札の眉の読み上げ（2026-12-02 に「旅の最中」から「旅の途中」へ。アプリの中の同じ意味の言葉 `TravelStory.onTheRoad` にそろえた）
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "旅の途中")).firstMatch
        guard card.waitForExistence(timeout: 5), card.isHittable else {
            note(app, "旅の最中の札", "札が押せない")
            return
        }
        card.tap()
        // 2026-12-14（頁23の案3）: 札から開くのは「旅のいま」（次の場所と今日の予定）
        let next = app.descendants(matching: .any)["tripNow.next"].firstMatch
        guard next.waitForExistence(timeout: 20) else {
            note(app, "旅のいま", "札から開いた画面に次の場所が無い")
            return
        }
        // 次の場所のメモと、公式サイトの時間（2026-12-30）。時間は本文が届いてから出る
        XCTAssertTrue(app.descendants(matching: .any)["tripNow.next.note"].firstMatch.waitForExistence(timeout: 5), "日程に書いたメモが無い")
        if !app.descendants(matching: .any)["tripNow.next.hours"].firstMatch.waitForExistence(timeout: 20) {
            note(app, "旅のいま", "次の場所に公式サイトの時間が無い（本文を読めなかった回）")
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "67b-旅のいま（ホームの札から1回）")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "tripNow.row").count, 2, "今日の予定の行の数")
        let arrived = app.buttons["tripNow.arrived"].firstMatch
        XCTAssertTrue(arrived.isHittable, "「着いた」が押せない")
        XCTAssertGreaterThanOrEqual(arrived.frame.height, 43.9, "「着いた」の当たりが 44pt 未満")
        // 2026-12-23（札 #1055）: 次に押す「着いた」を「経路」より広く、高さは同じ
        let directions = app.buttons["tripNow.directions"].firstMatch
        XCTAssertTrue(directions.exists, "「経路」が無い")
        XCTAssertGreaterThan(arrived.frame.width, directions.frame.width * 1.2, "「着いた」が「経路」より広くない")
        XCTAssertEqual(arrived.frame.height, directions.frame.height, accuracy: 1, "2つのボタンの高さが違う")
        // 2026-12-22: 行かない場所は「飛ばす」。「済」にはならず、「元に戻す」で戻る
        let skip = app.buttons["tripNow.skip"].firstMatch
        XCTAssertTrue(skip.isHittable, "「飛ばす」が押せない")
        XCTAssertGreaterThanOrEqual(skip.frame.height, 43.9, "「飛ばす」の当たりが 44pt 未満")
        skip.tap()
        let undoSkip = app.buttons["tripNow.skip.undo"].firstMatch
        XCTAssertTrue(undoSkip.waitForExistence(timeout: 5), "飛ばしたあとに「元に戻す」が無い")
        shoot(app, "67b2-旅のいま（飛ばすを1回）")
        if undoSkip.exists { undoSkip.tap() }
        XCTAssertTrue(arrived.waitForExistence(timeout: 5), "元に戻したのに「着いた」が無い")
        arrived.tap()
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "67c-旅のいま（着いたを1回）")
        // 2026-12-22: 着いた所の案内（写真、見どころ、カメラ）。索引が読めない回は出ない
        if app.descendants(matching: .any)["tripNow.here"].firstMatch.exists {
            let onward = app.buttons["tripNow.arrived"].firstMatch
            XCTAssertTrue(onward.exists, "下の次の場所の1行に「着いた」が無い（次へ出る操作が増える）")
        } else {
            note(app, "旅のいま", "「着いた」のあとに、いま居る所の案内が無い")
        }
        // 右上の「日程」から、今日の日まで送った日程
        let plan = app.buttons["tripNow.plan"].firstMatch
        guard plan.waitForExistence(timeout: 5) else {
            note(app, "旅のいま", "右上の「日程」が無い")
            return
        }
        plan.tap()
        let today = app.descendants(matching: .any)["tripPlan.today"].firstMatch
        guard today.waitForExistence(timeout: 20) else {
            note(app, "今日の日程", "旅のいまから開いた日程に今日の札が無い")
            return
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "67d-今日の日程（旅のいまから）")
        XCTAssertTrue(today.frame.minY < app.frame.height * 0.6, "今日の日まで送られていない: \(today.frame)")
    }

    /// **旅のいまを開くと、近くで撮った写真から「着いた」が付いている**（2026-12-30・見本 `-JPTripNowPhotosFixture`）。
    /// 「元に戻す」を1回押すと次の場所に戻り、日程から戻ってきても二度と付かない
    func testCapturesTripNowArrivedFromPhotos() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripPlanFixtureOnTrip", "YES", "-JPTripNowPhotosFixture", "YES"])
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "旅の途中")).firstMatch
        guard card.waitForExistence(timeout: 25), card.isHittable else {
            note(app, "旅の最中の札", "札が押せない")
            return
        }
        card.tap()
        let band = app.descendants(matching: .any)["tripNow.skip.undo.text"].firstMatch
        guard band.waitForExistence(timeout: 20) else {
            XCTFail("写真から「着いた」が付いていない")
            return
        }
        shoot(app, "67e-旅のいま（写真から着いた）")
        XCTAssertTrue(band.label.hasPrefix("写真から、"), band.label)
        let undo = app.buttons["tripNow.skip.undo"].firstMatch
        XCTAssertGreaterThanOrEqual(undo.frame.height, 43.9, "「元に戻す」の当たりが 44pt 未満")
        undo.tap()
        XCTAssertTrue(app.descendants(matching: .any)["tripNow.next"].firstMatch.waitForExistence(timeout: 5), "戻したのに次の場所が出ない")
        app.buttons["tripNow.plan"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["tripPlan.today"].firstMatch.waitForExistence(timeout: 20), "日程が開かない")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.descendants(matching: .any)["tripNow.next"].firstMatch.waitForExistence(timeout: 10), "旅のいまに戻らない")
        XCTAssertFalse(band.waitForExistence(timeout: 3), "本人が戻した場所に、また付けた")
        shoot(app, "67f-旅のいま（元に戻したあと）")
    }

    /// **旅の知らせを押した先**（2026-12-30・見本 `-JPTripReminderFixture`）: 前の晩は明日からの旅の日程、
    /// 帰った次の日は旅の日の写真の見直しまで開く。閉じると帰着済みのプランに戻り、もう一度は開かない
    func testCapturesTripReminderTargets() {
        let eve = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripReminderFixture", "eve"])
        if eve.buttons["tripPlan.dates"].firstMatch.waitForExistence(timeout: 25) {
            waitUntilStill(eve.buttons["tripPlan.dates"].firstMatch)
            shoot(eve, "67g-旅の前の晩の知らせから（日程）")
        } else {
            XCTFail("前の晩の知らせから日程が開かない")
        }
        eve.terminate()

        let back = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripReminderFixture", "back", "-JPPreviewDevelop", "YES",
                                "-JPPreviewLocalBackend", "YES", "-JPPreviewDM", "YES", "-JPPreviewGroups", "YES"],
                               // グループの見本（自分の写真は0枚と答える）は DM の見本が無いと動かない。
                               // 前の試験が下書きに残した同じ見本の写真があると札が出ないので、この試験だけの人で開く
                               userId: "ui-reminder-\(UUID().uuidString)")
        let close = back.buttons["tripDraft.close"].firstMatch
        guard close.waitForExistence(timeout: 25) else {
            let hasPlan = back.buttons["tripPlan.dates"].firstMatch.exists
            let hasCard = back.buttons["tripPlan.homecoming.post"].firstMatch.exists
            XCTFail("帰った次の日の知らせから、写真の見直しが開かない（プラン \(hasPlan)、おかえりなさいの札 \(hasCard)）")
            return
        }
        waitUntilStill(close)
        shoot(back, "67h-帰った次の日の知らせから（写真の見直し）")
        close.tap()
        let card = back.buttons["tripPlan.homecoming.post"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "閉じたあとに「おかえりなさい」の札が無い")
        XCTAssertFalse(close.waitForExistence(timeout: 3), "閉じたのに、また見直しが開いた")
        shoot(back, "67i-帰った次の日の知らせから（閉じたあと）")
    }

    /// **日程の画面の「日付」の欄と暦のシート**（A5）・誘うは欄の右・無料の人の PRO の札は最後の日の下（A6）
    func testCapturesTripPlanDateField() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES"])
        guard openTripsRow(app, "trips.plans") else { return }
        let plan = app.descendants(matching: .any).matching(identifier: "trips.plan")
            .matching(NSPredicate(format: "label CONTAINS %@", "金沢")).firstMatch
        guard plan.waitForExistence(timeout: 10) else { return }
        plan.tap()
        let field = app.buttons["tripPlan.dates"].firstMatch
        guard field.waitForExistence(timeout: 15) else {
            note(app, "日付の欄", "日程の画面に「日付」の欄が無い")
            return
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "67c-旅行プランの日程（日付の欄と誘う）")
        XCTAssertGreaterThanOrEqual(field.frame.height, 52, "日付の欄が 52pt 未満")
        let invite = app.buttons["tripShare.invite"].firstMatch
        if invite.exists {
            XCTAssertEqual(invite.frame.midY, field.frame.midY, accuracy: 2, "誘うが日付の欄と同じ行に無い")
        }
        field.tap()
        let done = app.buttons["tripPlan.dates.done"].firstMatch
        guard done.waitForExistence(timeout: 10) else {
            note(app, "日付のシート", "欄を押してもシートが開かない")
            return
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "67d-日付のシート（暦と近くの休み）")
    }

    // MARK: - ホームの先頭の旅行プランの札（2026-12-11 札 #875 の3）

    /// **ホームの先頭の旅行プランの札**（owner 承認・案の頁「使いづらい画面の案」の 3）。見本のプランを持たない
    /// （`-JPTripPlanFixtureNone`）と、先頭は「観光スポットを探す」の札で、押すと1回で払う画面が開く。行きたい場所があれば
    /// 札は出ず、ほかの札が並ぶ（ホームからは旅行プランを作らない・2026-12-30）。見本のプラン（出発が30日後の金沢）があると、
    /// 先頭は今の出発前の札（7日より先でも出る）
    func testCapturesHomePlanEntry() {
        do {
            let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripPlanFixtureNone", "YES"])
            defer { app.terminate() }
            let entry = app.buttons["home.planEntry"].firstMatch
            guard entry.waitForExistence(timeout: 30) else {
                return unreached(app, "先頭の旅行プランの札", probes: ["home.planEntry", "home.planEntry.loading"])
            }
            Thread.sleep(forTimeInterval: 2)
            shoot(app, "10p-ホーム（先頭の旅行プランの札・プランなし）")
            XCTAssertLessThan(entry.frame.minX, 40, "旅行プランの札が先頭に無い: \(entry.frame)")
            XCTAssertGreaterThanOrEqual(entry.frame.height, 44, "旅行プランの札が 44pt 未満")
            guard entry.isHittable else { return XCTFail("旅行プランの札が押せない") }
            XCTAssertTrue(entry.label.contains("観光スポットを探す"), "札の言葉が違う: \(entry.label)")
            entry.tap()
            XCTAssertTrue(app.descendants(matching: .any)["tripPicker.card"].firstMatch.waitForExistence(timeout: 20),
                          "「観光スポットを探す」を押しても払う画面が開かない")
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "10q-観光スポットを探す（ホームの札から1回）")
        }
        // 行きたい場所を5か所持つ見本の利用者（`-JPPreviewWishlist`）: 旅行プランの札は出ず、ほかの札が残る
        do {
            let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripPlanFixtureNone", "YES", "-JPPreviewWishlist", "YES"])
            defer { app.terminate() }
            let swipe = app.buttons["home.spotSwipe"].firstMatch
            guard swipe.waitForExistence(timeout: 30) else { return unreached(app, "払う入口の札") }
            let loading = app.descendants(matching: .any)["home.planEntry.loading"].firstMatch
            XCTAssertTrue(waitUntilGone(loading), "旅行プランの札の骨組みが残る")
            XCTAssertFalse(app.buttons["home.planEntry"].firstMatch.exists, "行きたい場所があるのに旅行プランの札が出る")
            shoot(app, "10p2-ホーム（旅行プランの札が無い日・行きたい場所あり）")
        }
        do {
            let app = launchTrunk(["-JPTripPlanFixture", "YES"])
            defer { app.terminate() }
            let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "出発まで")).firstMatch
            guard card.waitForExistence(timeout: 30) else { return unreached(app, "先頭の出発前の札") }
            Thread.sleep(forTimeInterval: 2)
            shoot(app, "10r-ホーム（先頭の旅行プランの札・出発前）")
            XCTAssertLessThan(card.frame.minX, 40, "出発前の札が先頭に無い: \(card.frame)")
        }
    }

    // MARK: - ホームの旅行プランの札の「⋯」（2026-11-12）

    /// **ホームの上の札（出発が近い旅行プラン）の「⋯」と、削除の「元に戻す」**（owner「削除するときは旅行プランの
    /// ページに行かないといけないのめんどくさい」）。見本のプラン（`-JPTripPlanFixture`・Debug のときだけ・サーバーへは
    /// 送らない）に、出発が2日後の「週末の鎌倉」を足して札を出す（`-JPTripPlanFixtureSoon`）。
    /// 削除は押すだけで聞かずに札から消え、「元に戻す」で戻る（6秒の間はどこへも送らない）。出なければ撮らずに抜ける
    func testCapturesHomeTripCardMenu() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripPlanFixtureSoon", "YES"])
        let more = app.buttons["home.tripMenu"].firstMatch
        guard more.waitForExistence(timeout: 30) else {
            note(app, "旅行プランの札", "30 秒で札の「⋯」が出ない")
            return
        }
        // 札の光の時刻・季節の札の写真が描かれるのを待つ
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "10g-ホーム（旅行プランの札の⋯）")
        guard more.isHittable else {
            note(app, "旅行プランの札", "「⋯」が押せない")
            return
        }
        more.tap()
        let delete = app.buttons["旅行プランを削除"].firstMatch
        guard delete.waitForExistence(timeout: 5) else {
            note(app, "旅行プランの札", "メニューに「旅行プランを削除」が無い")
            return
        }
        XCTAssertTrue(app.buttons["この旅をホームに出さない"].firstMatch.exists, "メニューに「この旅をホームに出さない」が無い")
        Thread.sleep(forTimeInterval: 0.5)
        shoot(app, "10h-ホーム（旅行プランの札のメニュー）")

        // 削除: 確かめを出さずに札から消え、「元に戻す」が出る。
        // 2026-12-11（札 #875 の3）: 先頭の旅行プランの札は、消すと次のプラン（出発が30日後の金沢）に替わり「⋯」は残る。
        // 消えたかは鎌倉の札で見る
        let kamakura = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "週末の鎌倉")).firstMatch
        delete.tap()
        let undo = app.buttons["home.tripMenu.undo"].firstMatch
        guard undo.waitForExistence(timeout: 5) else {
            note(app, "旅行プランの札", "削除のあとに「元に戻す」が出ない")
            return
        }
        // 🔴 「元に戻す」は6秒で閉じる。run 1167 では出てから押すまでに検査と撮影で 4.2 秒かかり（t=38.57→42.74、
        // 削除を押したのは t=35.28〜37.52）、押しに行った時には閉じていた。出たらすぐ撮って押し、検査はその後
        shoot(app, "10i-ホーム（旅行プランの札を削除・元に戻す）")
        let cardGone = !kamakura.exists
        undo.tap()
        XCTAssertTrue(cardGone, "削除したのに札が残っている")
        XCTAssertFalse(app.alerts.firstMatch.exists, "削除で確かめのダイアログが出た")
        XCTAssertFalse(app.sheets.firstMatch.exists, "削除で確かめのダイアログが出た")
        XCTAssertTrue(kamakura.waitForExistence(timeout: 5), "「元に戻す」で札が戻らない")
    }

    // MARK: - 旅行プランの日程（見本のプラン・2026-11-10 札 #521）

    /// 見本のプラン（`-JPTripPlanFixture`・Debug のときだけ・サーバーへは送らない）で旅行プランの日程を開く。開けたら true
    /// **旅行プランの削除の確かめ**（中央の警告・2026-12-28 札 #1108。前は画面の中の札・札 #679）。
    /// 見本のプランで、日の削除（「…」→ この日を削除）とプランの削除（一番下の赤の行）の確かめを、ふつうの文字と
    /// いちばん大きな文字（AX XL）で撮る。ボタンの高さ（44 以上）と、キャンセルで閉じることを見る。どこへも送らない
    func testCapturesTripPlanDeleteConfirm() {
        for (category, tag) in [("UICTContentSizeCategoryL", "標準"), ("UICTContentSizeCategoryAccessibilityXL", "AXL")] {
            let app = launchTrunk(["-JPTripPlanFixture", "YES", "-UIPreferredContentSizeCategoryName", category])
            // 終わりに terminate しない（run 1681 で、確かめを全部通したあとの terminate が「Failed to terminate」で落ちた）。
            // 次の回の launch() が前のアプリを閉じる
            guard openFixturePlan(app) else { return unreached(app, "見本のプラン（\(tag)）", probes: ["trips.plans"]) }
            Thread.sleep(forTimeInterval: 2)

            // 画面の幅に収まる（札 #680: AX XL で日の見出しが1行のまま幅を固定し、画面全体が約 433pt に広がった）
            let dayMenu = app.buttons.matching(identifier: "tripPlan.dayMenu").firstMatch
            let screenWidth = app.windows.firstMatch.frame.width
            let dates = app.buttons["tripPlan.dates"].firstMatch
            if dayMenu.waitForExistence(timeout: 10), dates.exists {
                let fit = "TRIPPLAN width size=\(tag) screen=\(screenWidth) dayMenu=\(dayMenu.frame) dates=\(dates.frame)"
                print(fit)
                XCTContext.runActivity(named: fit) { _ in }
                XCTAssertLessThanOrEqual(dayMenu.frame.maxX, screenWidth + 0.5, "日の「…」が画面の右にはみ出す（\(tag)）")
                XCTAssertGreaterThanOrEqual(dates.frame.minX, -0.5, "日付の欄が画面の左にはみ出す（\(tag)）")
                XCTAssertLessThanOrEqual(dates.frame.maxX, screenWidth + 0.5, "日付の欄が画面の右にはみ出す（\(tag)）")
            }

            // 日の削除: 1 日目の「…」→ この日を削除 → 中央の警告（予定のある日は聞く・札 #1108）
            if dayMenu.waitForExistence(timeout: 10), dayMenu.isHittable {
                dayMenu.tap()
                let removeItem = app.buttons["この日を削除"].firstMatch
                if removeItem.waitForExistence(timeout: 5) {
                    removeItem.tap()
                    let confirm = app.alerts.buttons["削除する"].firstMatch
                    if confirm.waitForExistence(timeout: 5) {
                        Thread.sleep(forTimeInterval: 1)
                        shoot(app, "65g-旅行プランの日の削除の確かめ（\(tag)）")
                        let cancel = app.alerts.buttons["キャンセル"].firstMatch
                        let line = "DELETECONFIRM day size=\(tag) confirm=\(confirm.frame) cancel=\(cancel.frame)"
                        print(line)
                        XCTContext.runActivity(named: line) { _ in }
                        XCTAssertGreaterThanOrEqual(confirm.frame.height, 44, "「削除する」が 44 より低い（\(tag)）")
                        cancel.tap()
                        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: confirm)], timeout: 3), .completed, "キャンセルで確かめが閉じない（\(tag)）")
                    } else {
                        note(app, "日の削除の確かめ", "警告が出ない（\(tag)）")
                    }
                }
            }

            // プランの削除: 一番下の赤の行 → 中央の警告
            let row = app.buttons["tripPlan.delete"].firstMatch
            var pushes = 0
            while !(row.exists && row.isHittable), pushes < 10 {
                app.swipeUp()
                Thread.sleep(forTimeInterval: 0.8)
                pushes += 1
            }
            guard row.exists, row.isHittable else { return unreached(app, "プランの削除の行（\(tag)）", probes: ["tripPlan.delete"]) }
            row.tap()
            let confirm = app.alerts.buttons["削除する"].firstMatch
            guard confirm.waitForExistence(timeout: 5) else { return unreached(app, "プランの削除の確かめ（\(tag)）") }
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "65h-旅行プランの削除の確かめ（\(tag)）")
            let cancel = app.alerts.buttons["キャンセル"].firstMatch
            let line = "DELETECONFIRM plan size=\(tag) confirm=\(confirm.frame) cancel=\(cancel.frame)"
            print(line)
            XCTContext.runActivity(named: line) { _ in }
            XCTAssertGreaterThanOrEqual(confirm.frame.height, 44, "「削除する」が 44 より低い（\(tag)）")
            XCTAssertGreaterThanOrEqual(cancel.frame.height, 44, "キャンセルが 44 より低い（\(tag)）")
            let screenBottom = app.windows.firstMatch.frame.maxY
            XCTAssertLessThanOrEqual(max(confirm.frame.maxY, cancel.frame.maxY), screenBottom - 16, "確かめの下が画面の外に出ている（\(tag)）")
            cancel.tap()
            XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: confirm)], timeout: 3), .completed, "キャンセルで確かめが閉じない（\(tag)）")
        }
    }

    /// 日程の右上の「並べ替え」を押して持ち手 ≡ を出す（2026-12-11 札 #875・12-02 の決定: ≡ は並べ替えるときだけ）。出たら true
    @discardableResult
    private func startReorder(_ app: XCUIApplication) -> Bool {
        let button = app.buttons["tripPlan.reorder"].firstMatch
        guard button.waitForExistence(timeout: 10), button.isHittable else { return false }
        button.tap()
        return app.descendants(matching: .any)["tripPlan.dragHandle"].firstMatch.waitForExistence(timeout: 5)
    }

    private func openFixturePlan(_ app: XCUIApplication) -> Bool {
        guard openTripsRow(app, "trips.plans") else { return false }
        let plan = app.descendants(matching: .any).matching(identifier: "trips.plan").firstMatch
        guard plan.waitForExistence(timeout: 15), plan.isHittable else { return false }
        plan.tap()
        return app.descendants(matching: .any)["tripPlan.fixtureSends"].firstMatch.waitForExistence(timeout: 15)
    }

    // MARK: - 旅行プランを組み直す（札 #667・案のページの案1）

    /// 見本のプランを開き、「書いて頼む」に条件を打って組み直した案が出るまで進める。案が出たら true。
    /// 見本の AI（`-JPTripAIFixture`・サーバーへは送らない）は必ず変わる案を返す（日を入れ替え、候補を1つ足す）。
    /// 2026-11-24 判断: 「雨なら」「もっとゆっくり」のチップは AI を使わずにすぐ組み直すので、AI の案は「書いて頼む」で出す
    private func openTripReplanProposal(_ app: XCUIApplication) -> Bool {
        guard openFixturePlan(app) else { return false }
        // 観光スポットの名前（台帳）が読めてから押す（読めないと組み直す場所が無い）
        guard app.staticTexts["ひがし茶屋街"].firstMatch.waitForExistence(timeout: 30) else { return false }
        let write = app.buttons["tripReplan.write"].firstMatch
        guard write.waitForExistence(timeout: 10), write.isHittable else { return false }
        write.tap()
        let field = app.textFields["tripReplan.field"].firstMatch
        guard field.waitForExistence(timeout: 5) else { return false }
        field.tap()
        field.typeText("雨の日向けに")
        let send = app.buttons["tripReplan.send"].firstMatch
        guard send.waitForExistence(timeout: 5), send.isHittable else { return false }
        send.tap()
        return app.descendants(matching: .any)["tripReplan.preview"].firstMatch.waitForExistence(timeout: 30)
    }

    /// **プランを開く →「もっとゆっくり」**（2026-11-24 判断・`TripQuickReplan`）。押す回数は 1 回で、すぐ日程が変わる（AI を使わない）。
    /// 見本のプランは1日目3か所・2日目2か所なので、1日2か所になり、遠回りの千里浜が日の下の「外しました　戻す」へ行く。
    /// 「元に戻す」で戻る
    func testTripReplanSlowAppliesAtOnce() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripAIFixture", "YES"])
        guard openFixturePlan(app), app.staticTexts["ひがし茶屋街"].firstMatch.waitForExistence(timeout: 30) else {
            return unreached(app, "旅行プランの見本", probes: ["tripReplan.bar"])
        }
        let slow = app.buttons["tripReplan.chip.slow"].firstMatch
        XCTAssertTrue(slow.waitForExistence(timeout: 10) && slow.isHittable, "「もっとゆっくり」が押せない")
        slow.tap()
        // 案の見比べを出さずに、すぐ置き換わる（「元に戻す」が出る）
        let undo = app.buttons["tripReplan.undoApplied"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "押してもすぐ変わらない")
        XCTAssertFalse(app.descendants(matching: .any)["tripReplan.preview"].firstMatch.exists, "見比べの案が出ている")
        XCTAssertFalse(app.descendants(matching: .any)["tripReplan.working"].firstMatch.exists, "AI を待っている")
        Thread.sleep(forTimeInterval: 0.5)
        shoot(app, "65q-旅行プランをもっとゆっくりにした")
        undo.tap()
        XCTAssertTrue(waitGone(undo, timeout: 5), "元に戻したのに「元に戻す」が残っている")
    }

    /// **プランを開く →「書いて頼む」→ 案を見る →「この案にする」**（札 #667）。押す回数は送ると「この案にする」の 2 回。
    /// 案を見ている間は日程が変わらない（「今」に戻すと元の並び）。置き換えたら「元に戻す」で戻る
    func testTripReplanWrittenThenAccept() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripAIFixture", "YES", "-JPTripAIFixtureDelay", "1"])
        guard openTripReplanProposal(app) else { return unreached(app, "組み直した案", probes: ["tripReplan.bar", "tripReplan.notice"]) }
        XCTAssertTrue(app.descendants(matching: .any)["tripReplan.changedRow"].firstMatch.exists, "入れ替えた行に印が無い")
        // 「今」に切り替えると、元の並び（入れ替えの印は出ない）
        let before = app.buttons["tripReplan.showBefore"].firstMatch
        XCTAssertTrue(before.waitForExistence(timeout: 5))
        before.tap()
        XCTAssertFalse(app.descendants(matching: .any)["tripReplan.changedRow"].firstMatch.waitForExistence(timeout: 2),
                       "「今」に入れ替えの印が出ている")
        app.buttons["tripReplan.showAfter"].firstMatch.tap()
        let accept = app.buttons["tripReplan.accept"].firstMatch
        XCTAssertTrue(accept.waitForExistence(timeout: 5) && accept.isHittable, "「この案にする」が押せない")
        accept.tap()
        XCTAssertTrue(waitGone(app.descendants(matching: .any)["tripReplan.preview"].firstMatch, timeout: 5), "置き換えても案が残っている")
        let undo = app.buttons["tripReplan.undoApplied"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "置き換えたあとに「元に戻す」が無い")
        undo.tap()
        XCTAssertTrue(waitGone(undo, timeout: 5), "元に戻したのに「元に戻す」が残っている")
    }

    /// 組み直した案（「今 | 組み直した案」・入れ替えた所に真鍮の点・下に「元に戻す」「この案にする」）。出なければ落とす
    func testCapturesTripReplan() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripAIFixture", "YES", "-JPTripAIFixtureDelay", "1"])
        guard openTripReplanProposal(app) else { return unreached(app, "組み直した案", probes: ["tripReplan.bar", "tripReplan.notice"]) }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "65p-旅行プランを組み直した案（書いて頼む）")
    }

    private func waitGone(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)],
                         timeout: timeout) == .completed
    }

    /// 送った回数（見本のときだけ画面に出す `tripPlan.fixtureSends` の値）。ログにも残す
    private func fixtureSends(_ app: XCUIApplication, _ when: String) -> String? {
        let label = app.descendants(matching: .any)["tripPlan.fixtureSends"].firstMatch
        let value = label.value as? String
        let line = "TRIPFIXTURE when=\(when) sends=\(value ?? "nil")"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
        return value
    }

    /// 出発の日付を消す・入れるを交互に押す（画面の上にあって動かない2つ・1回ごとに日程が変わる）
    private func toggleStartDate(_ app: XCUIApplication, times: Int) -> Bool {
        let began = Date()
        for i in 0..<times {
            let label = i % 2 == 0 ? "出発の日付を消す" : "出発の日付を入れる"
            let button = app.buttons[label].firstMatch
            guard button.waitForExistence(timeout: 3), button.isHittable else {
                _ = fixtureSends(app, "tap\(i)-missing-\(label)")
                return false
            }
            button.tap()
            // 押した時刻（始めからの秒）と、その時点の送った回数を残す（押す間が 2 秒を越えていないかを数で見る）
            _ = fixtureSends(app, String(format: "tap%d-t+%.1fs", i, Date().timeIntervalSince(began)))
        }
        return true
    }

    /// **人間工学の直し A・B**（2026-11-25 判断・Artifact「人間工学アーティファクト」）。ログインした人のホームで、
    /// A: 上の右の当たり（AI に頼む、メッセージ、お知らせ、メニュー）が 44pt のまま 6pt ずつ離れ、ロゴと重ならないことを値で確かめ、
    /// 帯を寄りで撮る（標準の字と大きい字）。B: 「フォロー中の人の新しい写真」の段が出た日は、終わりの1行
    /// （`home.followingEnd`）まで送って撮る。フォロー中は見本の通信（`-JPPreviewDM`）で作る
    func testCapturesHomeHeaderGapAndFollowingEnd() {
        executionTimeAllowance = 600
        for (extra, tag) in [([String](), ""), (Self.largeText, "・大きい文字")] {
            let app = XCUIApplication.jp()
            app.launchArguments += ["-legal.consent.version", "0"]
            app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
            app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
            app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
            app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
            app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
            // 見本の通信でフォロー中を作る（`PreviewBackend.dmFollowing`: 公開の新着の作者をフォローしていることにする）。
            // 本物の通信だと見本の人はフォロー中の新しい写真が無く、段が出なかった（run 1818）
            app.launchArguments += ["-JPPreviewLocalBackend", "YES", "-JPPreviewDM", "YES"]
            // 前の試験がホームを開いて覚えた「フォロー中をどこまで見たか」を空にする（見本の写真の投稿日は毎回同じなので、
            // 残っていると新しい写真の段が出ず、試験の順番で結果が変わる・`PreviewSession.forgetFollowingSeenKey`・2026-11-28）
            app.launchArguments += ["-JPPreviewForgetFollowingSeen", "YES"]
            app.launchArguments += extra
            app.launch()
            defer { app.terminate() }
            let agree = app.buttons["legal.agree"]
            if agree.waitForExistence(timeout: 30) { agree.tap() }
            guard app.navigationBars.firstMatch.waitForExistence(timeout: 30) else { return unreached(app, "上の帯\(tag)") }
            Thread.sleep(forTimeInterval: 3)
            shootHeaderBand(app, tab: "69-ホーム\(tag)")

            // A: 当たりは 44pt、隣との間は 6pt（中心の間 50pt）
            let ids = ["header.ask", "header.messages", "header.notifications", "header.menu"]
            var frames: [(String, CGRect)] = []
            for id in ids {
                let button = app.buttons[id].firstMatch
                XCTAssertTrue(button.exists, "\(id) が無い\(tag)")
                if button.exists { frames.append((id, button.frame)) }
            }
            let lines = frames.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
            print("[header-gap\(tag)]\n\(lines)")
            let note = XCTAttachment(string: lines)
            note.name = "69-ホーム\(tag)（右の当たりの寸法）"
            note.lifetime = .keepAlways
            add(note)
            for (id, frame) in frames {
                XCTAssertGreaterThanOrEqual(frame.width, 43.5, "\(id) の当たりが 44pt 未満\(tag)")
                XCTAssertGreaterThanOrEqual(frame.height, 43.5, "\(id) の当たりが 44pt 未満\(tag)")
            }
            for (a, b) in zip(frames, frames.dropFirst()) {
                XCTAssertGreaterThanOrEqual(b.1.minX - a.1.maxX, 5.5, "\(a.0) と \(b.0) の間が 6pt 未満\(tag)")
                // 当たりの間が空きすぎていない（run 1818: 字つきの「AI に頼む」が押し縮められて、字が隣にかかっていた）
                XCTAssertLessThanOrEqual(b.1.minX - a.1.maxX, 6.5, "\(a.0) と \(b.0) の間が 6pt でない\(tag)")
            }
            // iPhone では「AI に頼む」も ✦ だけ（44pt）。字つきが帯に入り切らないと、当たりが押し縮められる
            if let ask = frames.first(where: { $0.0 == "header.ask" }) {
                XCTAssertEqual(ask.1.width, 44, accuracy: 0.5, "AI に頼むの当たりが 44pt でない（字つきがはみ出している）\(tag)")
            }
            // ロゴ（「Journey Photo」）が右の当たりに重ならない
            let logo = app.navigationBars.firstMatch.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", "Journey Photo")).firstMatch
            if logo.exists, logo.frame.width > 0, let first = frames.first {
                print("[header-gap\(tag)] logo: \(logo.frame)")
                XCTAssertLessThanOrEqual(logo.frame.maxX, first.1.minX + 0.5, "ロゴが右の当たりに重なる\(tag)")
            }

            // B: 新しい写真の終わりの1行（大きい字の回は A だけ見る）
            guard extra.isEmpty else { continue }
            guard app.descendants(matching: .any)["home.following"].firstMatch.waitForExistence(timeout: 20) else {
                unreached(app, "フォロー中の人の新しい写真", probes: ["home.following", "home.followingEnd"])
                continue
            }
            let end = app.descendants(matching: .any)["home.followingEnd"].firstMatch
            scrollUntilHittable(app, end, limit: 12)
            XCTAssertTrue(end.exists, "新しい写真の段の終わりに1行が無い")
            guard end.exists else { continue }
            // 1行が画面の真ん中あたりに来るよう引いて、上に新しい写真、下にほかの写真が見える絵にする
            let window = app.windows.firstMatch.frame
            let dy = window.midY - end.frame.midY
            if abs(dy) > 40 { dragFeed(app, by: dy); Thread.sleep(forTimeInterval: 2) }
            print("[following-end] \(end.frame) label=\(end.label)")
            XCTAssertEqual(end.label, "新しい写真は、ここまでです")
            shoot(app, "69b-ホーム（新しい写真の終わり）")
        }
    }

    /// **ホームの「登録するとできること」**（札 #618 の案1・2026-11-15 判断で案C・`HomeSignUpBenefitsView`）。**未ログイン**で、
    /// ホームを送って段を出し、標準の字と大きい字で撮る。札4枚の順・重なり・押せる大きさ・画面の幅に収まるかを値で確かめ、
    /// 札を押すと今のログイン画面（`signin.form`）が開くことを確かめる。寸法はログと添付に出す（`[home-signup-benefits]`）。
    /// 小さい画面（SE）の機種は CI に無いので、札が画面の端 16 の内に収まり、押せる大きさ（44）を保つかを値で見る
    func testCapturesHomeSignUpBenefits() {
        executionTimeAllowance = 600
        for (extra, tag) in [([String](), ""), (Self.largeText, "・大きい文字")] {
            let app = launchSignedOutHome(extra)
            let block = app.descendants(matching: .any)["home.signUpBenefits"].firstMatch
            guard app.tabBars.firstMatch.waitForExistence(timeout: 30) else { return unreached(app, "タブ\(tag)") }
            // 写真の並びが届くのを待ってから送る（段はひと回りと季節の段の後ろ）
            Thread.sleep(forTimeInterval: 4)
            var pushes = 0
            while !(block.exists && block.isHittable) && pushes < 14 {
                app.swipeUp(velocity: .slow)
                pushes += 1
            }
            guard block.exists else {
                return unreached(app, "登録するとできること\(tag)", probes: ["home.signUpBenefits", "home.spotShelf"])
            }
            // 段の頭から下のボタンまでを画面に入れる（撮る絵に札4枚とボタンを入れる）。
            // run 1373 の大きい文字の回: 送りすぎて段の頭が画面の上（y=-200）に出て、並びが遅れて作る仕組みのため
            // 先頭の札が画面の木から消えていた。段の頭が時計の下（上から 120）に来るよう、差の分だけ指で引く
            let action = app.buttons["home.signUpBenefits.action"].firstMatch
            let window0 = app.windows.firstMatch.frame
            for _ in 0..<4 {
                let top = block.frame.minY
                let wanted = window0.minY + 120
                let bottom = action.exists ? action.frame.maxY : block.frame.maxY
                let dy: CGFloat
                if top < wanted - 4 {
                    dy = wanted - top                    // 下へ引く（段を下げる）
                } else if bottom > window0.maxY - 110 && top - (bottom - (window0.maxY - 110)) >= wanted {
                    dy = -(bottom - (window0.maxY - 110)) // 上へ送る（ボタンをタブの上へ）
                } else { break }
                dragFeed(app, by: dy)
                Thread.sleep(forTimeInterval: 1)
            }
            Thread.sleep(forTimeInterval: 2)
            shoot(app, "68-ホームの登録するとできること（未ログイン\(tag)）")

            let ids = ["post", "wantToGo", "tripPlan", "message"]
            var frames: [(String, CGRect)] = []
            for id in ids {
                let card = app.buttons["home.signUpBenefit.\(id)"].firstMatch
                XCTAssertTrue(card.exists, "札 \(id) が無い\(tag)")
                if card.exists { frames.append((id, card.frame)) }
            }
            let order = frames.sorted { a, b in
                abs(a.1.minY - b.1.minY) > 4 ? a.1.minY < b.1.minY : a.1.minX < b.1.minX
            }.map(\.0)
            XCTAssertEqual(order, ids, "札の並びが輪の順でない\(tag)")
            let window = app.windows.firstMatch.frame
            for (id, frame) in frames {
                XCTAssertGreaterThanOrEqual(frame.height, 44, "札 \(id) が 44pt 未満\(tag)")
                XCTAssertGreaterThanOrEqual(frame.minX, window.minX + 15, "札 \(id) が左へはみ出す\(tag)")
                XCTAssertLessThanOrEqual(frame.maxX, window.maxX - 15, "札 \(id) が右へはみ出す\(tag)")
            }
            assertNoOverlap(frames, "登録するとできること\(tag)")
            XCTAssertGreaterThanOrEqual(action.frame.height, 44, "ログイン、新規登録のボタンが 44pt 未満\(tag)")
            let line = "[home-signup-benefits]\(tag) window=\(window) block=\(block.frame) cards=\(frames.map { "\($0.0)=\($0.1)" }) action=\(action.frame) pushes=\(pushes)"
            print(line)
            XCTContext.runActivity(named: line) { _ in }
            let note = XCTAttachment(string: line)
            note.name = "68-登録するとできること（寸法\(tag)）"
            note.lifetime = .keepAlways
            add(note)

            // 札を押すと、今のログイン画面（シート）が**登録の側**で開く（札 #630）。押す回数は1回
            let first = app.buttons["home.signUpBenefit.post"].firstMatch
            if first.isHittable {
                first.tap()
                let form = app.descendants(matching: .any)["signin.form"].firstMatch
                XCTAssertTrue(form.waitForExistence(timeout: 10), "札を押してもログイン画面が開かない\(tag)")
                assertSignInSide(app, signUp: true, "札を押した先\(tag)")
                if tag.isEmpty {
                    Thread.sleep(forTimeInterval: 2)
                    shoot(app, "68b-札を押した先（今のログイン画面の登録の側）")
                }
                // 閉じて「ログイン」を押すと、ログインの側で開く
                if closeSignInSheet(app), action.isHittable {
                    let login = app.buttons["home.signUpBenefits.signIn"].firstMatch
                    XCTAssertTrue(login.exists, "段の「ログイン」が無い\(tag)")
                    if login.isHittable {
                        XCTAssertGreaterThanOrEqual(login.frame.height, 44, "段の「ログイン」が 44pt 未満\(tag)")
                        login.tap()
                        XCTAssertTrue(form.waitForExistence(timeout: 10), "「ログイン」を押してもログイン画面が開かない\(tag)")
                        assertSignInSide(app, signUp: false, "段の「ログイン」を押した先\(tag)")
                    }
                }
            } else {
                XCTFail("札が押せる所に出ない\(tag)（\(first.frame)）")
            }
            app.terminate()
        }
    }

    /// ログイン画面がどちらの側で開いたか（主ボタンの字で見る。画面は変えていないので、今の字そのもの）
    private func assertSignInSide(_ app: XCUIApplication, signUp: Bool, _ step: String) {
        let submit = app.buttons["signin.submit"].firstMatch
        XCTAssertTrue(submit.waitForExistence(timeout: 10), "ログイン画面の主ボタンが無い（\(step)）")
        let expected = signUp ? "登録する" : "ログイン"
        let label = submit.label
        print("[signin-side] \(step) submit=\(label)")
        XCTAssertEqual(label, expected, "\(step): \(signUp ? "登録" : "ログイン")の側で開いていない（主ボタン「\(label)」）")
    }

    /// ログイン画面のシートを左上の「閉じる」で閉じる。閉じられたら true
    @discardableResult
    private func closeSignInSheet(_ app: XCUIApplication) -> Bool {
        let close = app.buttons["閉じる"].firstMatch
        guard close.waitForExistence(timeout: 5) else { return false }
        close.tap()
        return app.descendants(matching: .any)["signin.form"].firstMatch.waitForNonExistence(timeout: 10)
    }

    /// **ログインのお願いはすぐログイン画面**（札 #628・2026-11-22。前は札 #630 の確認「新規登録」「ログインする」「キャンセル」を挟んだ）。
    /// 未ログインでホームの写真のいいねを押すと、確かめの窓を出さず、すぐ今のログイン画面を登録の側で開く（押す回数 2 → 1）。
    /// 上の一言は登録の文。画面の「ログインに戻る」でログインの側へ行ける。開いた絵を撮る（`69-ログインのお願い`）
    func testSignInAskOffersSignUp() {
        let app = launchSignedOutHome([])
        guard app.tabBars.firstMatch.waitForExistence(timeout: 30) else { return unreached(app, "タブ") }
        let like = app.buttons.matching(identifier: "home.like").firstMatch
        guard like.waitForExistence(timeout: 30) else { return unreached(app, "ホームのいいね") }
        guard like.isHittable else { return unreached(app, "ホームのいいね（押せる所）") }

        like.tap()
        let form = app.descendants(matching: .any)["signin.form"].firstMatch
        XCTAssertTrue(form.waitForExistence(timeout: 10), "未ログインでいいねを押しても、すぐログイン画面が開かない")
        XCTAssertEqual(app.alerts.count, 0, "確かめの窓（ログインが必要です）を挟んだ")
        assertSignInSide(app, signUp: true, "いいねから")
        // 登録の側の上の一言は登録の文（「〜にはログインしてください」を出さない）
        XCTAssertTrue(app.staticTexts["登録すると、いいねできます"].firstMatch.waitForExistence(timeout: 5),
                      "登録の側の上の一言が登録の文でない")
        XCTAssertFalse(app.staticTexts["いいねするにはログインしてください"].firstMatch.exists, "登録の欄の上にログインの文が出ている")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "69-ログインのお願い（いいねからすぐ登録の側・未ログイン）")

        // 閉じて押し直しても、また1回で開く
        guard closeSignInSheet(app), like.waitForExistence(timeout: 10), like.isHittable else { return }
        like.tap()
        XCTAssertTrue(form.waitForExistence(timeout: 10), "2回目に押してもログイン画面が開かない")
        XCTAssertEqual(app.alerts.count, 0, "2回目に確かめの窓を挟んだ")
    }

    /// **ログインと新規登録の画面の置き方**（2026-11-23・模型 NL2x の直しと owner「スクロールしないといけないのが嫌だ」・`SignInLayout`）。
    /// 未ログインで Apple・Google のボタンを「使える」として描き（`-JPPreviewExternalSignIn YES`・通信しない）、いいねから
    /// 登録の側を開いて撮る。標準の字と大きい字（アクセシビリティ XL）で。値で見ること:
    /// - 標準の字: キーボードの出ていない1画面に、送らずに全部（欄、主ボタン、Apple と Google、下の切り替え）が入る
    /// - 大きい字: 主ボタンが1画面に入る
    /// - 並び（模型 NL2x の案）: Apple がいちばん上、Google と同じ幅と高さ、その下に欄、主ボタン、切り替えの一行
    /// - キーボードが出たとき（標準の字）: 打っている欄と主ボタンがキーボードの上に見える
    /// CI に 375×667 の機種は無いので、その寸法は単体テスト（`SignInLayoutTests`）の見積もりで見る。寸法はログに出す（`[signin-layout]`）
    func testCapturesSignInLayout() {
        for (extra, tag) in [([String](), ""), (Self.largeText, "・大きい文字")] {
            let app = launchSignedOutHome(["-JPPreviewExternalSignIn", "YES"] + extra)
            guard app.tabBars.firstMatch.waitForExistence(timeout: 30) else { return unreached(app, "タブ\(tag)") }
            let form = app.descendants(matching: .any)["signin.form"].firstMatch
            guard tapHomeLike(app, opens: form, tag) else { return unreached(app, "ログイン画面\(tag)") }

            for signUp in [true, false] {
                let name = (signUp ? "70-ログインの画面（登録の側・Apple と Google" : "70b-ログインの画面（ログインの側・Apple と Google") + tag + "）"
                assertSignInSide(app, signUp: signUp, name)
                let submit = app.buttons["signin.submit"].firstMatch
                let apple = app.buttons["signin.apple"].firstMatch
                let google = app.buttons["signin.google"].firstMatch
                let toggle = app.buttons["signin.switch"].firstMatch
                XCTAssertTrue(apple.waitForExistence(timeout: 5), "Apple のボタンが無い（\(name)）")
                XCTAssertTrue(google.waitForExistence(timeout: 5), "Google のボタンが無い（\(name)）")
                Thread.sleep(forTimeInterval: 1)
                // ボタンの字が今の側に合う（札 #730・Mac run 1808: 登録からログインへ切り替えても「Appleで登録」のまま残った）。
                // 登録の側は「Appleで登録」「Google で登録」、ログインの側は「Appleでサインイン」「Google でログイン」
                print("[signin-label] \(name) apple=\(apple.label) google=\(google.label)")
                // 字の国はシミュレーターに従うので、英語の字（Sign up／Sign in）も受ける
                let says = { (label: String, words: [String]) in words.contains { label.localizedCaseInsensitiveContains($0) } }
                if signUp {
                    XCTAssertTrue(says(apple.label, ["登録", "Sign up"]), "Apple のボタンが登録の字でない（\(name)・「\(apple.label)」）")
                    XCTAssertTrue(says(google.label, ["登録", "Sign up"]), "Google のボタンが登録の字でない（\(name)・「\(google.label)」）")
                } else {
                    XCTAssertTrue(says(apple.label, ["サインイン", "Sign in"]), "Apple のボタンがログインの字でない（\(name)・「\(apple.label)」）")
                    XCTAssertFalse(says(apple.label, ["登録", "Sign up"]), "切り替えても Apple のボタンが登録の字のまま（\(name)・「\(apple.label)」）")
                    XCTAssertTrue(says(google.label, ["ログイン", "Sign in"]), "Google のボタンがログインの字でない（\(name)・「\(google.label)」）")
                    XCTAssertFalse(says(google.label, ["登録", "Sign up"]), "切り替えても Google のボタンが登録の字のまま（\(name)・「\(google.label)」）")
                }
                let window = app.windows.firstMatch.frame
                let email = app.textFields["signin.email"].firstMatch
                let line = "[signin-layout] \(name) window=\(window) email=\(email.frame) submit=\(submit.frame) apple=\(apple.frame) google=\(google.frame) toggle=\(toggle.frame)"
                print(line)
                XCTContext.runActivity(named: line) { _ in }
                shoot(app, name)
                // キーボードの出ていない状態で、主ボタンが送らずに見える
                XCTAssertTrue(submit.isHittable, "主ボタンが1画面に入らない（\(name)・\(submit.frame)）")
                XCTAssertLessThanOrEqual(submit.frame.maxY, window.maxY, "主ボタンが下端より下（\(name)）")
                if tag.isEmpty {
                    // 標準の字では全部が送らずに入る（owner「スクロールしないといけないのが嫌だ」）
                    for (element, what) in [(email, "メールの欄"), (apple, "Apple"), (google, "Google"), (toggle, "下の切り替え")] {
                        XCTAssertTrue(element.isHittable, "\(what)が1画面に入らない（\(name)・\(element.frame)）")
                        XCTAssertLessThanOrEqual(element.frame.maxY, window.maxY, "\(what)が下端より下（\(name)）")
                    }
                }
                // 並び: Apple がいちばん上 → Google → 欄 → 主ボタン → 切り替え。Apple と Google は同じ幅と高さ
                XCTAssertLessThanOrEqual(apple.frame.maxY, google.frame.minY, "Apple が Google より上にない（\(name)）")
                XCTAssertLessThan(google.frame.maxY, email.frame.minY, "Google が欄より上にない（\(name)）")
                XCTAssertLessThan(email.frame.maxY, submit.frame.minY, "欄が主ボタンより上にない（\(name)）")
                XCTAssertLessThanOrEqual(submit.frame.maxY, toggle.frame.minY + 1, "切り替えが主ボタンの下にない（\(name)）")
                XCTAssertEqual(google.frame.height, apple.frame.height, accuracy: 1, "Google と Apple の高さが違う（\(name)）")
                XCTAssertEqual(google.frame.width, apple.frame.width, accuracy: 1, "Google と Apple の幅が違う（\(name)）")
                XCTAssertGreaterThanOrEqual(apple.frame.height, 44, "Apple のボタンが 44pt 未満（\(name)）")
                XCTAssertGreaterThanOrEqual(toggle.frame.height, 44, "切り替えの一行の当たりが 44pt 未満（\(name)）")
                if !signUp && tag.isEmpty {
                    // キーボードが出たとき: 打っている欄と主ボタンがキーボードの上に見える
                    let password = app.secureTextFields["signin.password"].firstMatch
                    password.tap()
                    let keyboard = app.keyboards.firstMatch
                    if keyboard.waitForExistence(timeout: 5) {
                        Thread.sleep(forTimeInterval: 1)
                        let top = keyboard.frame.minY
                        print("[signin-layout] キーボード keyboard=\(keyboard.frame) password=\(password.frame) submit=\(submit.frame)")
                        shoot(app, "70c-ログインの画面（キーボードが出たとき）")
                        XCTAssertLessThanOrEqual(password.frame.maxY, top + 1, "打っている欄がキーボードに隠れる")
                        XCTAssertLessThanOrEqual(submit.frame.maxY, top + 1, "主ボタンがキーボードに隠れる")
                        XCTAssertGreaterThanOrEqual(password.frame.minY, window.minY, "打っている欄が画面の上へ出た")
                    }
                }
                if signUp {
                    // 見えていなければ（大きい字）送って押す
                    var pushes = 0
                    while toggle.exists && !toggle.isHittable && pushes < 3 { app.swipeUp(velocity: .slow); pushes += 1 }
                    guard toggle.isHittable else { return unreached(app, "ログインに戻る\(tag)") }
                    // シートを下へ払うと閉じるので、戻すための払いはしない（ログインの側は短いので頭へ戻る）
                    toggle.tap()
                }
            }
            app.terminate()
        }
    }

    /// **確認コードの画面**（2026-11-23・模型 NL2x「登録の確認コード」）。未ログインで、登録の確認コードの画面から開く
    /// （`-JPPreviewVerificationCode YES`・本物の Cognito には送らない）。いいねからログインの板を開き、開いた姿（キーボードが出て
    /// 箱が見える）と3桁打った姿を撮る。6桁は打たない（見本の認証が無いので確かめが本物へ行く）。出なければ撮らずに抜ける。値で見ること:
    /// - キーボードが出ても、6桁の箱がキーボードより上にある（375×667 の寸法は単体テストの寸法と模型で見る）
    /// - 「登録を完了する」のボタンが無い。戻る（ガラスの丸）と「メールアドレスを変える」の当たりが 44pt 以上
    func testCapturesVerificationCode() {
        let app = launchSignedOutHome(["-JPPreviewVerificationCode", "YES"])
        guard app.tabBars.firstMatch.waitForExistence(timeout: 30) else { return unreached(app, "タブ") }
        let field = app.textFields["signin.code"].firstMatch
        guard tapHomeLike(app, opens: field, "") else { return unreached(app, "確認コードの画面") }
        let keyboard = app.keyboards.firstMatch
        if !keyboard.waitForExistence(timeout: 5) { field.tap() }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "70d-確認コードの画面")
        XCTAssertFalse(app.buttons["登録を完了する"].exists, "「登録を完了する」のボタンが残っている")
        let back = app.buttons["signin.code.back"].firstMatch
        let change = app.buttons["signin.code.changeEmail"].firstMatch
        XCTAssertTrue(back.exists, "左上の戻るが無い")
        XCTAssertGreaterThanOrEqual(back.frame.height, 44, "戻るの当たりが 44pt 未満")
        XCTAssertGreaterThanOrEqual(change.frame.height, 44, "「メールアドレスを変える」の当たりが 44pt 未満")
        if keyboard.exists {
            print("[signin-code] keyboard=\(keyboard.frame) field=\(field.frame)")
            XCTAssertLessThanOrEqual(field.frame.maxY, keyboard.frame.minY + 1, "6桁の箱がキーボードに隠れる")
        }
        field.typeText("482")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "70e-確認コードの画面（入力中）")
        app.terminate()
    }

    /// 並びを指で `dy` だけ動かす（正なら下へ引く）。1回で動かすのは画面の 40% まで
    private func dragFeed(_ app: XCUIApplication, by dy: CGFloat) {
        let window = app.windows.firstMatch
        let height = window.frame.height
        let step = max(-height * 0.4, min(height * 0.4, dy))
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: step > 0 ? 0.35 : 0.75))
        let end = start.withOffset(CGVector(dx: 0, dy: step))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    /// 未ログインでホームを開く（一巡と同じ本番の写真・日本語）。`-JPPreviewUserId` を渡さない
    /// 未ログインでホームの写真のいいねを押し、`target`（ログイン画面など）が出るまで。出たら true。
    ///
    /// 2026-11-23（1.2.0 の統合・Mac run 1769 `testCapturesSignInLayout` の大きい文字）: いいねを押したのに写真の詳細
    /// （蔵王キツネ村の1枚）が開き、ログイン画面に届かなかった。本物の公開一覧を読むホームは、上の段が後から読み込まれて
    /// 札が下へずれる。大きい文字では読み込みが遅く、いいねの位置を読んでから押すまでの約1秒の間にずれて、下の札の写真を押していた。
    /// **いいねの位置が 0.5 秒止まってから押す**。それでも詳細が開いたら、位置を記録して戻り、もう1回だけ押す
    private func tapHomeLike(_ app: XCUIApplication, opens target: XCUIElement, _ tag: String) -> Bool {
        let like = app.buttons.matching(identifier: "home.like").firstMatch
        for attempt in 1...2 {
            guard like.waitForExistence(timeout: 30) else { return false }
            var frame = like.frame
            for _ in 0..<12 {
                Thread.sleep(forTimeInterval: 0.5)
                let now = like.frame
                if now == frame { break }
                frame = now
            }
            guard like.isHittable else { return false }
            like.tap()
            if target.waitForExistence(timeout: 10) { return true }
            let detail = app.buttons["photo.menu"].firstMatch.exists
            let text = "[home-like]\(tag) \(attempt) 回目: いいね=\(frame) 押した後のいいね=\(like.exists ? "\(like.frame)" : "無し") 詳細が開いた=\(detail)"
            print(text)
            XCTContext.runActivity(named: text) { _ in }
            guard detail, attempt == 1 else { return false }
            app.navigationBars.buttons.firstMatch.tap()
            Thread.sleep(forTimeInterval: 1)
        }
        return false
    }

    private func launchSignedOutHome(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += extra
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        return app
    }

    /// **撮影スポットを払う**（2026-11-11 owner の要望の①・`SpotSwipeView`）。**未ログイン**で、ホームの上の札の
    /// 1枚目から開く → 1枚目を「行きたい」・4枚を「見送る」→ 山に挟む札 → 「ログインして見る」でログインの板。
    /// 「行きたい」は未ログインなので端末の共有の鍵に入るだけ（サーバーへは送らない）。出なければ撮らずに抜ける
    func testCapturesSpotSwipe() {
        let app = XCUIApplication.jp()
        // 一巡と同じ立ち上げ方（意味は `testCapturesEveryScreen` の注記）。**`-JPPreviewUserId` を渡さない**＝未ログイン
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        // 前の回の続き（見た札・開いた印）を残さない
        app.launchArguments += ["-journey-photo-spot-swipe-started", "NO", "-journey-photo-spot-swipe-seen", "()"]
        // 札の出典の行の幅と札の背を値で出す（`home.topCard.probe`・2026-11-14 出典の頭が切れる件）
        app.launchArguments += ["-JPPreviewLayoutProbe", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let entry = app.buttons["home.spotSwipe"].firstMatch
        guard entry.waitForExistence(timeout: 30) else { return }
        // 入口の札の写真（撮影スポットの詳細）が描かれるのを待つ
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "66-撮影スポットを払う（ホームの札の1枚目・未ログイン）")
        recordTopCardProbe(app, entry: entry)
        guard entry.isHittable else { return }
        entry.tap()

        let card = app.descendants(matching: .any).matching(identifier: "tripPicker.card").firstMatch
        guard card.waitForExistence(timeout: 20) else { return }
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "66b-撮影スポットを払う（全画面・未ログイン）")

        let want = app.buttons["tripPicker.want"].firstMatch
        let pass = app.buttons["tripPicker.pass"].firstMatch
        guard want.waitForExistence(timeout: 5), want.isHittable else { return }
        want.tap()
        Thread.sleep(forTimeInterval: 1)
        for _ in 0..<4 {
            guard pass.waitForExistence(timeout: 5), pass.isHittable else { return }
            pass.tap()
            Thread.sleep(forTimeInterval: 1)
        }
        let pause = app.descendants(matching: .any).matching(identifier: "tripPicker.pause").firstMatch
        guard pause.waitForExistence(timeout: 10) else { return }
        shoot(app, "66c-撮影スポットを払う（5枚で挟む札・未ログイン）")

        // 未ログインは「新規登録して見る」が主、「ログインして見る」は下の文字のボタン（札 #630）
        XCTAssertTrue(app.buttons["tripPicker.pause.secondary"].firstMatch.exists, "挟む札に「ログインして見る」が無い")
        let action = app.buttons["tripPicker.pause.action"].firstMatch
        guard action.waitForExistence(timeout: 5), action.isHittable else { return }
        action.tap()
        Thread.sleep(forTimeInterval: 2)
        assertSignInSide(app, signUp: true, "挟む札の「新規登録して見る」")
        XCTAssertTrue(app.staticTexts["登録すると、選んだ場所を地図と旅行プランで見られます"].firstMatch.waitForExistence(timeout: 5),
                      "登録の側の上の一言が登録の文でない（払う画面）")
        shoot(app, "66d-撮影スポットを払う（ログインの板の登録の側）")
    }

    /// **ホームの上の札の眉（文字 xxxLarge）**（2026-12-02 確かめ役の指摘）。眉を日本語にしたので、いちばん大きな字（AX の手前）で
    /// 眉が札の外へはみ出さないかを絵で見る。見積もりは `HomeTopCard.seasonCardEyebrow` の注記（375pt で9字まで）。
    /// 小さい機種では `screens` に `小さい画面` を足して流す。未ログインで札を左へ送り、1枚ずつ撮る。出なければ撮らずに抜ける
    func testCapturesHomeTopCardsLargeText() {
        let app = launchSignedOutHome(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL",
                                       "-journey-photo-spot-swipe-started", "NO"])
        defer { app.terminate() }
        let entry = app.buttons["home.spotSwipe"].firstMatch
        guard entry.waitForExistence(timeout: 30) else { return }
        Thread.sleep(forTimeInterval: 3)
        let window = app.windows.firstMatch.frame
        print("measured [topcard-large] window=\(window) entry=\(entry.frame)")
        shoot(app, "66l-ホームの上の札（文字 xxxLarge・1枚目）")
        // 札の行を横に送る。`swipeLeft()` は札を押したと取られて選ぶ画面が開いた（run 2069 の3枚目）ので、札の右端から左端へ速く引く
        for index in 2...3 {
            let from = entry.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
            let to = entry.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5))
            from.press(forDuration: 0.01, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 2)
            guard !app.descendants(matching: .any)["tripPicker.card"].firstMatch.exists else { return }
            shoot(app, "66l-ホームの上の札（文字 xxxLarge・\(index)枚目）")
        }
    }

    /// ホームの上の札の出典の行の幅（渡された幅・全文の要る幅）と札の背を書き出す（`home.topCard.probe`・2026-11-14）。
    /// 字が切れたかは画面の木から取れないので、`TopCardProbe` が札の中で測った値を読む
    private func recordTopCardProbe(_ app: XCUIApplication, entry: XCUIElement) {
        let probe = app.descendants(matching: .any)["home.topCard.probe"].firstMatch
        let value = probe.exists ? (probe.value as? String ?? "nil") : "無し"
        let line = "TOPCARD entry=\(entry.frame) width=\(app.windows.firstMatch.frame.width) probe=\(value)"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
        let note = XCTAttachment(string: value.replacingOccurrences(of: " | ", with: "\n"))
        note.name = "66-撮影スポットを払う（札の出典の寸法）"
        note.lifetime = .keepAlways
        add(note)
        // 2026-11-14 判断（`TopCardCredit`）: 札の背（96）と1行のまま、出典の頭（「写真: 作者」の頭）を必ず見せる。
        // 直す前（Mac run 1274）は「福岡県　久留米市　写…rio / CC BY-SA 4.0」（幅 222.0 に 307.0 要る字を真ん中で切った）
        guard probe.exists else { return XCTFail("札の寸法の要素（home.topCard.probe）が無い") }
        let parts = value.components(separatedBy: " | ")
        let credits = parts.filter { $0.hasPrefix("credit ") }
        XCTAssertFalse(credits.isEmpty, "写真のある札に出典の行（creditLine）が無い: \(value)")
        for credit in credits {
            XCTAssertTrue(credit.contains(" headVisible=yes"), "出典の頭が切れている: \(credit)")
            // 長い作者の見本（最後の形・作者の後ろを切る）でも頭が残る（本物の写真は日によって替わるので見本で確かめる）
            XCTAssertTrue(credit.contains("sampleHeadVisible=yes"), "長い作者で出典の頭が切れる: \(credit)")
        }
        XCTAssertFalse(parts.contains { $0.hasPrefix("detail ") && $0.contains("写真: ") },
                       "出典を1本の字（真ん中で切る小さい行）で出している: \(value)")
        for card in parts where card.hasPrefix("card ") {
            let height = card.components(separatedBy: "height=").last.flatMap { Double($0) } ?? 0
            XCTAssertEqual(height, 96, accuracy: 0.5, "札の背が 96 から変わった: \(card)")
        }
    }

    /// **旅行プランの行の写真**（札 #710 の案3・owner 2026-11-23「AIでプラン作った時に画像出てこないぞ」）。
    /// 番号の丸の右に観光スポットの写真（自分の写真があればそれ）。出なければ撮らずに抜ける
    func testCapturesTripPlanStopPhotos() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES"])
        guard openFixturePlan(app) else { return }
        // 行の写真は飾り（読み上げから外している）。写真のある行は、行の識別子が写真の種類になる（`TripStopLabel.identifier`）
        let thumb = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier IN %@", ["tripPlan.stopSpotPhoto", "tripPlan.stopPhoto"])).firstMatch
        guard thumb.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "65p-旅行プランの行の写真（観光スポットの写真・自分の写真）")
    }

    /// 65t 旅行プランの日程の時刻（札 #677・案A）: 場所の左に着く時刻、日の見出しの右「出発 9:00」を押して時刻を選ぶ。
    /// 65u 11:00 を選ぶと時刻がそろってずれる。出なければ撮らずに抜ける。終わりに 9:00 へ戻す（この iPhone に覚えるため）
    func testCapturesTripPlanTimes() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES"])
        guard openFixturePlan(app) else { return }
        // 移動の見込み（Apple のサーバー）と日の出・日の入りを待つ
        Thread.sleep(forTimeInterval: 8)
        let note = app.staticTexts["trip.time.note"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5), "「時刻は目安です」の一行が無い")
        let start = app.buttons.matching(identifier: "trip.time.start").firstMatch
        guard start.waitForExistence(timeout: 5), start.isHittable else { return unreached(app, "trip.time.start") }
        let first = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "1\u{2002}9時、")).firstMatch
        let firstLine = "TRIPTIME first=\(first.exists) start=\(start.label)"
        print(firstLine)
        XCTContext.runActivity(named: firstLine) { _ in }
        start.tap()
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "65t-旅行プランの日程（時刻、出発を選ぶ）")
        let eleven = app.buttons.matching(identifier: "trip.time.choice").matching(NSPredicate(format: "label == %@", "11時")).firstMatch
        guard eleven.waitForExistence(timeout: 5) else { return unreached(app, "出発の時刻のチップ 11時") }
        eleven.tap()
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "65u-旅行プランの日程（時刻、11時に出たとき）")
        XCTAssertTrue(start.label.contains("11時"), "出発の時刻が変わらない: \(start.label)")
        start.tap()
        let nine = app.buttons.matching(identifier: "trip.time.choice").matching(NSPredicate(format: "label == %@", "9時")).firstMatch
        if nine.waitForExistence(timeout: 5) { nine.tap() }
    }

    /// **旅行プランの日程**（自動保存・運ぶ・移動の見込み・区間のシート）。
    /// 自動保存は**手を止めてから 2 秒待ってまとめて送る**——続けて 5 回直しても送るのは 1 回（数で確かめる）。
    /// 出なければ撮らずに抜ける
    func testCapturesTripPlanDays() {
        // 自動保存の待ちを 10 秒に（見本のときだけ効く）。UI テストは押す間が 2.4〜4.9 秒あり（run 969）、
        // 2 秒の待ちでは「続けて直す」を作れない。まとめて送る仕組みは同じ
        let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripPlanAutosaveDelay", "10"])
        guard openFixturePlan(app) else { return }
        // 移動の見込み（Apple のサーバー）と日の出・日の入りを待つ
        Thread.sleep(forTimeInterval: 8)
        shoot(app, "65-旅行プランの日程（自動保存・移動の見込み）")
        perfLine(app, "opened")
        XCTAssertEqual(fixtureSends(app, "open"), "0", "開いただけで送っている")
        // 日をまたぐ区間（2026-11-11 owner の実機「バスとか出てこないよ」）: 2 日目の最初の上に「前の日の千里浜…から」
        let crossDay = app.descendants(matching: .any).matching(identifier: "trip.leg")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "前の日の")).firstMatch
        var crossPushes = 0
        while !crossDay.exists, crossPushes < 3 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            crossPushes += 1
        }
        let crossLine = "TRIPLEG crossDay exists=\(crossDay.exists) label=\(crossDay.exists ? crossDay.label : "-")"
        print(crossLine)
        XCTContext.runActivity(named: crossLine) { _ in }
        XCTAssertTrue(crossDay.exists, "日をまたぐ区間が出ていない")
        if crossDay.exists {
            Thread.sleep(forTimeInterval: 2)
            shoot(app, "65f-旅行プランの日程（前の日の最後の場所からの移動の目安）")
        }
        for _ in 0..<crossPushes { app.swipeDown(); Thread.sleep(forTimeInterval: 0.5) }

        // 運ぶ: 1 日目の最後（千里浜）を 2 日目の最初の行へ（日をまたぐ）。運んだら待って 1 回送る。
        // 千里浜の「…」の位置（「1 日目・3 番目」）を前後で見る。1 回目は止めずに離す。入らなければ 2 回目は行き先で止まってから離す。
        // **「止めずに離して 1 回目で入る」で縛らない理由**（札 #521・run 1031）: 試しの運びのあと 1.2 秒でも 7 回中 2 回入らなかった
        // （持ち上がったが drop が呼ばれない・落とす先から出た知らせも来ない）。各回の 1 回目の数と出来事の並びはログに残す
        // ≡ は「並べ替え」を押している間だけ（2026-12-11 札 #875・12-02 の決定）
        startReorder(app)
        let handles = app.descendants(matching: .any).matching(identifier: "tripPlan.dragHandle")
        let menu = app.buttons["「千里浜なぎさドライブウェイ」の操作"].firstMatch
        func order() -> String { (menu.value as? String) ?? "nil" }
        _ = fixtureSends(app, "dragHandles-count\(handles.count)")
        if handles.count >= 4 {
            let from = handles.element(boundBy: 2)
            let to = handles.element(boundBy: 3)
            // 🔴 **持ち手と行き先が、上の帯と下のタブの間に丸ごと見えているときだけ運ぶ**（回 1682・1689 の数）。
            // `isHittable` は上の帯の下に隠れた持ち手（y 33）でも真で、押した点は帯に落ちて持ち上がらなかった（lift=0）。
            // 行き先が下のタブに掛かっていた（y 865）回は、持ち上がったが落とせなかった（drop=0）。
            // 旅行プランの時刻（札 #677）で行が増え、持ち手の位置が変わってこの形に当たるようになった
            let placed = bringIntoBand(app, from, to)
            _ = fixtureSends(app, "dragPlaced-\(placed) from[\(frameText(from))] to[\(frameText(to))]")
            XCTAssertTrue(placed, "持ち手と行き先が、上の帯と下のタブの間に入らない")
            if placed {
                let before = order()
                _ = fixtureSends(app, "orderBefore[\(before)]")
                perfLine(app, "drag1-before from=\(frameText(from)) to=\(frameText(to))")
                let press1 = Date()
                from.press(forDuration: 1.2, thenDragTo: to)
                perfLine(app, "drag1-pressed began=\(clock(press1)) took=\(ms(since: press1))ms from=\(frameText(from))")
                Thread.sleep(forTimeInterval: 2)
                var after = order()
                _ = fixtureSends(app, "orderAfterPress[\(after)] drag[\(dragCounts(app))]")
                if after == before {
                    let again = handles.element(boundBy: 2)
                    _ = bringIntoBand(app, again, handles.element(boundBy: 3))
                    perfLine(app, "drag2-before from=\(frameText(again)) to=\(frameText(handles.element(boundBy: 3)))")
                    let press2 = Date()
                    again.press(forDuration: 1.2, thenDragTo: handles.element(boundBy: 3),
                                withVelocity: .slow, thenHoldForDuration: 1.0)
                    perfLine(app, "drag2-pressed began=\(clock(press2)) took=\(ms(since: press2))ms from=\(frameText(again))")
                    Thread.sleep(forTimeInterval: 2)
                    after = order()
                    _ = fixtureSends(app, "orderAfterHold[\(after)] drag[\(dragCounts(app))]")
                }
                Thread.sleep(forTimeInterval: 11)
                shoot(app, "65b-旅行プランの日程（運んだ・日をまたいで2日目へ）")
                let sent = fixtureSends(app, "afterDrag")
                XCTAssertNotEqual(after, before, "運んでも並びが変わらない")
                if after != before { XCTAssertEqual(sent, "1", "運んだあとに 1 回送っていない") }
            }
        }

        // 区間の行を押すと Apple のマップ（2026-11-12）。見本では地図のアプリへ出ず、開いた手段を数えに残す（`TripLegMaps`）
        //
        // 🔴 **押すのは、上の帯（ナビゲーションバー）と下のタブの間に丸ごと見えている行だけ**（run 1208・1212）。
        // `firstMatch` の行（1 日目の最初の区間）は運んだあと {16, 37.7, 364×44} で、上の帯（y 62〜116）の下に隠れていた。
        // それでも `isHittable` は真で、押した点（y 約 60）は画面の上の端に落ち、行のボタンは呼ばれなかった
        // （段の印 `LT` が 1 つも無い・同じ所にある「i」も開かなかった）。見えている枠を数で見て選ぶ
        let legs = app.descendants(matching: .any).matching(identifier: "trip.leg")
        let mores = app.buttons.matching(identifier: "trip.leg.more")
        let window = app.windows.firstMatch.frame
        func visibleBand() -> (top: CGFloat, bottom: CGFloat) {
            let bar = app.navigationBars.firstMatch
            let tabs = app.tabBars.firstMatch
            return (bar.exists ? bar.frame.maxY : window.minY, tabs.exists ? tabs.frame.minY : window.maxY)
        }
        func fullyVisible(_ query: XCUIElementQuery) -> XCUIElement? {
            let band = visibleBand()
            for i in 0..<query.count {
                let element = query.element(boundBy: i)
                let frame = element.frame
                if frame.minY >= band.top, frame.maxY <= band.bottom { return element }
            }
            return nil
        }
        var shown = fullyVisible(legs)
        var pushes = 0
        while shown == nil, legs.count > 0, pushes < 6 {
            // 上に隠れているなら下へ（swipeDown で上の方が出る）。先に 3 回、だめなら逆へ 3 回
            if pushes < 3 { app.swipeDown() } else { app.swipeUp() }
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
            shown = fullyVisible(legs)
        }
        let band = visibleBand()
        let pickLine = "TRIPLEG pick band=\(Int(band.top))-\(Int(band.bottom)) legs=\(legs.count) pushes=\(pushes) "
            + "frame=\(shown.map { "\(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))x\(Int($0.frame.height))" } ?? "nil")"
        print(pickLine)
        XCTContext.runActivity(named: pickLine) { _ in }
        XCTAssertNotNil(shown, "区間の行が画面の見える所に出ない")
        if let leg = shown {
            let legLine = "TRIPLEG row label=\(leg.label) before[\(dragCounts(app))]"
            print(legLine)
            XCTContext.runActivity(named: legLine) { _ in }
            perfLine(app, "leg-before")
            let tapped = Date()
            leg.tap()
            // 押す操作が返るまで（XCUITest はアプリの手が空くのを待つ）。回 1672 は 7 秒かかった
            perfLine(app, "leg-tapped began=\(clock(tapped)) took=\(ms(since: tapped))ms")
            // 待つ 6 秒は押す操作が返ってから数える（回 1672 は押す操作が 7 秒返らず、待つ前に時間が尽きて一度も読まなかった。
            // 回 1689 の数では時刻の計算は 1 回 約 2ms・頁を開いてから 42 回で 92ms、押す操作は 1.3 秒）
            let returned = Date()
            // 名前で探し直す（最大で数秒）のを待つ。少しずつ読んで、段の印（LT=・LM=・LR=・LX=・開いた M:）をその都度残す（run 1208）
            var trail = dragCounts(app)
            while !trail.contains("M:"), Date().timeIntervalSince(returned) < 6 {
                Thread.sleep(forTimeInterval: 0.5)
                trail = dragCounts(app)
                let pollLine = String(format: "TRIPLEG poll t+%.1fs trail[%@]", Date().timeIntervalSince(tapped), trail)
                print(pollLine)
                XCTContext.runActivity(named: pollLine) { _ in }
            }
            perfLine(app, "leg-after")
            if !trail.contains("M:") {
                // 押す操作が遅く返った回でも、あとから LR・M: が来るかを見る（数を取るだけ。判定は下の通り）
                Thread.sleep(forTimeInterval: 4)
                perfLine(app, "leg-later trail[\(dragCounts(app))]")
            }
            let mapsLine = "TRIPLEG maps trail[\(trail)]"
            print(mapsLine)
            XCTContext.runActivity(named: mapsLine) { _ in }
            XCTAssertTrue(trail.contains("LT="), "区間の行を押しても行のボタンが呼ばれていない: \(trail)")
            XCTAssertTrue(trail.contains("M:"), "区間の行を押しても Apple のマップを開いていない: \(trail)")
        }
        // 区間のシート（行の右端の「i」・出る時刻の目安と Google マップ）。同じく見えている「i」だけを押す
        if let more = fullyVisible(mores) {
            more.tap()
            let apple = app.buttons["trip.leg.apple"].firstMatch
            if apple.waitForExistence(timeout: 10) {
                Thread.sleep(forTimeInterval: 1)
                shoot(app, "65c-区間のシート（Apple のマップ／Google マップで乗り換えを見る）")
                XCTAssertTrue(app.buttons["trip.leg.google"].firstMatch.exists, "区間のシートに Google マップが無い")
                let close = app.buttons["閉じる"].firstMatch
                if close.exists { close.tap() }
                Thread.sleep(forTimeInterval: 1)
            }
        }

        // 続けて 5 回直す → 手を止めて 2 秒より長く待つ → 送ったのは 1 回だけ増える
        for _ in 0..<4 where !app.buttons["出発の日付を消す"].firstMatch.isHittable {
            app.swipeDown()
            Thread.sleep(forTimeInterval: 1)
        }
        // 直す前の回数は画面から読む（前の段の結果に頼らない）
        let sentBefore = Int(fixtureSends(app, "before5edits") ?? "") ?? -1
        guard toggleStartDate(app, times: 5) else { return }
        Thread.sleep(forTimeInterval: 13)
        XCTAssertEqual(fixtureSends(app, "after5edits"), "\(sentBefore + 1)",
                       "続けて 5 回直したのに、まとめて 1 回で送っていない")
    }

    /// 運ぶ操作の数（見本のときだけ画面に出す `tripPlan.fixtureDrag`）と出来事の並び（`tripPlan.fixtureDragTrail`）
    /// 2つの要素が、上の帯（ナビゲーションバー）と下のタブの間に丸ごと入るまで、ゆっくり動かして止める（勢いで流れない）。
    /// 入ったら真。`swipeUp` は一度に大きく流れて、持ち手が帯の下やタブの上に止まることがある（回 1689）
    private func bringIntoBand(_ app: XCUIApplication, _ a: XCUIElement, _ b: XCUIElement) -> Bool {
        let window = app.windows.firstMatch.frame
        func band() -> (top: CGFloat, bottom: CGFloat) {
            let bar = app.navigationBars.firstMatch
            let tabs = app.tabBars.firstMatch
            return ((bar.exists ? bar.frame.maxY : window.minY) + 8, (tabs.exists ? tabs.frame.minY : window.maxY) - 8)
        }
        for _ in 0..<6 {
            guard a.exists, b.exists else { return false }
            let edge = band()
            let top = min(a.frame.minY, b.frame.minY)
            let bottom = max(a.frame.maxY, b.frame.maxY)
            if top >= edge.top, bottom <= edge.bottom { return true }
            // 2つの真ん中を帯の真ん中へ。1回に動かすのは帯の 4 割まで
            let shift = (edge.top + edge.bottom) / 2 - (top + bottom) / 2
            let step = max(-(edge.bottom - edge.top) * 0.4, min((edge.bottom - edge.top) * 0.4, shift))
            let x = window.minX + window.width * 0.12
            let y = (edge.top + edge.bottom) / 2 - step / 2
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let start = origin.withOffset(CGVector(dx: x, dy: y))
            let end = origin.withOffset(CGVector(dx: x, dy: y + step))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
            Thread.sleep(forTimeInterval: 0.8)
        }
        let edge = band()
        return a.frame.minY >= edge.top && b.frame.maxY <= edge.bottom && b.frame.minY >= edge.top && a.frame.maxY <= edge.bottom
    }

    /// 速さの数（札 #677・回 1672/1682）: アプリの描き直し・時刻の計算・主の糸の止まり・出来事の壁時計を1行に
    private func perfLine(_ app: XCUIApplication, _ when: String) {
        let value = (app.descendants(matching: .any)["tripPlan.fixturePerf"].firstMatch.value as? String) ?? "nil"
        let line = "TRIPPERF when=\(when) now=\(clock(Date())) app[\(value)]"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
    }

    /// アプリの側（`TripPlanFixtureCounter.clock`）と同じ形の壁時計（秒の下3桁.ms）
    private func clock(_ date: Date) -> String {
        String(format: "%07.3f", date.timeIntervalSince1970.truncatingRemainder(dividingBy: 1000))
    }

    private func ms(since date: Date) -> Int { Int(Date().timeIntervalSince(date) * 1000) }

    private func frameText(_ e: XCUIElement) -> String {
        guard e.exists else { return "missing" }
        let f = e.frame
        return "\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height)) hit=\(e.isHittable)"
    }

    private func dragCounts(_ app: XCUIApplication) -> String {
        let counts = (app.descendants(matching: .any)["tripPlan.fixtureDrag"].firstMatch.value as? String) ?? "nil"
        let trail = (app.descendants(matching: .any)["tripPlan.fixtureDragTrail"].firstMatch.value as? String) ?? "nil"
        return "\(counts)] trail[\(trail)"
    }

    /// **数えない試しの運び**: 押さえて自分の行の上で離す（並びは変わらない）。テストの最初の起動の 1 回目は
    /// 持ち上がらないことがある（run 1016/1020/1025/1030 で 4/4）ので、測る運びの前に 1 回入れる。
    /// run 1031: 動かさずに離すこの形では 2 回とも持ち上がらなかった（lift=0）。試しとして効いているかは確かめていない
    private func warmUpDrag(_ app: XCUIApplication, _ source: XCUIElement) {
        source.press(forDuration: 1.2, thenDragTo: source)
        Thread.sleep(forTimeInterval: 2)
        let line = "TRIPDRAG warm-up after[\(dragCounts(app))]"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
    }

    /// 見本の旅を開き、運ぶ元（1 日目の 3 番目）と行き先（2 日目の「越前海岸 呼鳥門」の「…」）が押せる所まで上げる
    private func dragStage(_ app: XCUIApplication) -> (XCUIElement, XCUIElement, Int)? {
        guard openFixturePlan(app) else { return nil }
        Thread.sleep(forTimeInterval: 3)
        // ≡ は「並べ替え」を押している間だけ（2026-12-11 札 #875・12-02 の決定）
        guard startReorder(app) else { return nil }
        let source = app.descendants(matching: .any).matching(identifier: "tripPlan.dragHandle").element(boundBy: 2)
        let target = app.buttons["「越前海岸 呼鳥門」の操作"].firstMatch
        var pushes = 0
        while !(source.isHittable && target.isHittable), pushes < 4 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard source.isHittable, target.isHittable else { return nil }
        return (source, target, pushes)
    }

    /// **(b)「持ち上がったが落ちない」をどの部品で止まったかで分ける**（札 #521・2026-11-11）。
    /// run 1025 で押さえる時間 0.8 秒のとき 2/5 出た。0.8 秒で 6 起動 × 4 回運び、1 回ごとに出来事の並び
    /// （持ち上がった・落とす先に入った／出た・drop が呼ばれた・断った・preview が消えた）を残す。合否は無い。
    /// 名指しのときだけ（`screens=testMeasuresTripPlanDragTrail`）。1 起動 80 秒ほど × 6 で 20 分の上限に入れる
    func testMeasuresTripPlanDragTrail() {
        executionTimeAllowance = 1200
        for launch in 0..<6 {
            let app = launchTrunk(["-JPTripPlanFixture", "YES"])
            defer { app.terminate() }
            guard let stage = dragStage(app) else {
                let line = "TRIPDRAG trail launch=\(launch) not-ready"
                print(line); XCTContext.runActivity(named: line) { _ in }
                continue
            }
            let (source, target, pushes) = stage
            for drag in 1...4 {
                guard source.isHittable, target.isHittable else { break }
                source.press(forDuration: 0.8, thenDragTo: target)
                Thread.sleep(forTimeInterval: 2)
                let line = "TRIPDRAG trail launch=\(launch) drag=\(drag) hold=0.8 pushes=\(pushes) after[\(dragCounts(app))]"
                print(line)
                XCTContext.runActivity(named: line) { _ in }
            }
        }
    }

    /// **試しの運びを 1 回入れたあと、押さえて 1.2 秒・止めずに離して 1 回目で入るか**を続けて数える
    /// （`testCapturesTripPlanDays` を縛る前の裏づけ・札 #521）。7 起動。合否は無く、入ったかを位置で残す。
    /// 名指しのときだけ（`screens=testMeasuresTripPlanDragFirstTry`）。テストの最初の起動を含める
    func testMeasuresTripPlanDragFirstTry() {
        executionTimeAllowance = 1200
        for launch in 0..<7 {
            let app = launchTrunk(["-JPTripPlanFixture", "YES"])
            defer { app.terminate() }
            guard let stage = dragStage(app) else {
                let line = "TRIPDRAG first launch=\(launch) not-ready"
                print(line); XCTContext.runActivity(named: line) { _ in }
                continue
            }
            let (source, target, pushes) = stage
            let position = app.buttons["「千里浜なぎさドライブウェイ」の操作"].firstMatch
            let posBefore = (position.value as? String) ?? "nil"
            warmUpDrag(app, source)
            let posWarm = (position.value as? String) ?? "nil"
            source.press(forDuration: 1.2, thenDragTo: target)
            Thread.sleep(forTimeInterval: 2)
            let posAfter = (position.value as? String) ?? "nil"
            let line = "TRIPDRAG first launch=\(launch) pushes=\(pushes) entered=\(posAfter != posWarm) "
                + "pos[\(posBefore) -> \(posWarm) -> \(posAfter)] after[\(dragCounts(app))]"
            print(line)
            XCTContext.runActivity(named: line) { _ in }
        }
    }

    /// **動かす速さで (b)「持ち上がったが落ちない」の率を比べる**（札 #521・2026-11-11）。(b) は起動の最初の運びでだけ出た
    /// （4/27、2 回目以降 0/33）ので、1 起動 1 回だけ運ぶ。押さえて 1.2 秒・止めずに離す（`thenHoldForDuration: 0`）。
    /// 9 起動（テストの最初の起動は (a) が出るので数えない）。離して 2 秒後と 5 秒後に、真鍮の落とす先の線
    /// （`tripPlan.dropLine`・見本のときだけ数えられる）が残っているかも数える。合否は無い。1 本 10 分ほど
    private func measureDragVelocity(_ velocity: XCUIGestureVelocity, _ label: String) {
        executionTimeAllowance = 1200
        for launch in 0..<9 {
            let app = launchTrunk(["-JPTripPlanFixture", "YES"])
            defer { app.terminate() }
            guard let stage = dragStage(app) else {
                let line = "TRIPDRAG velocity=\(label) launch=\(launch) not-ready"
                print(line); XCTContext.runActivity(named: line) { _ in }
                continue
            }
            let (source, target, pushes) = stage
            let lines = app.descendants(matching: .any).matching(identifier: "tripPlan.dropLine")
            let linesBefore = lines.count
            source.press(forDuration: 1.2, thenDragTo: target, withVelocity: velocity, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 2)
            let at2 = lines.count
            let counts = dragCounts(app)
            Thread.sleep(forTimeInterval: 3)
            let at5 = lines.count
            let where5 = at5 > 0 ? lines.firstMatch.label : "-"
            let line = "TRIPDRAG velocity=\(label) launch=\(launch) pushes=\(pushes) "
                + "dropLine[before=\(linesBefore) 2s=\(at2) 5s=\(at5) at=\(where5)] after[\(counts)]"
            print(line)
            XCTContext.runActivity(named: line) { _ in }
        }
    }

    /// 名指しのときだけ（`screens=testMeasuresTripPlanDragVelocitySlow`）
    func testMeasuresTripPlanDragVelocitySlow() { measureDragVelocity(.slow, "slow") }
    /// 名指しのときだけ（`screens=testMeasuresTripPlanDragVelocityDefault`）
    func testMeasuresTripPlanDragVelocityDefault() { measureDragVelocity(.default, "default") }
    /// 名指しのときだけ（`screens=testMeasuresTripPlanDragVelocityFast`）
    func testMeasuresTripPlanDragVelocityFast() { measureDragVelocity(.fast, "fast") }

    /// **持ち手 ≡・「2日目へ移す」・外して戻す・場所を探して足す**（2026-11-12・1.1.85・札 #570・資料「みんなで埋める旅行プラン」
    /// の場面5〜7）。見本の「金沢・福井の旅」で:
    /// 1. 持ち手 ≡ が出ている。「…」の上へ → 1 番目へ、下へ → 2 番目へ戻る（持ち手の読み上げの上下と同じ `perform`。
    ///    iOS の XCUIElement には `increment()` が無く、読み上げの調整の操作は UI テストから押せない）
    /// 2. 「…」に日を選ぶ段を挟まず「2日目へ移す」（日が2つ）→ 2 日目の末尾へ
    /// 3. 「…」の「この日程から外す」→ 日の下に「戻す」→ 押すと戻る
    /// 4. 1 日目の「追加」→ 探す欄に「東尋坊」→ 観光スポットの結果を押す → 「入れました」→ 閉じると日程にある
    func testCapturesTripPlanSearchAndHandle() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES"])
        guard openFixturePlan(app) else { return }
        Thread.sleep(forTimeInterval: 3)
        // 🔴 並べ替えていない間は ≡ を出さない（2026-12-11 札 #875・12-02 の決定）。右上の「並べ替え」で出す
        XCTAssertFalse(app.descendants(matching: .any)["tripPlan.dragHandle"].firstMatch.exists, "並べ替えていないのに ≡ が出ている")
        shoot(app, "65g0-旅行プランの日程（並べ替える前・≡ なし）")
        XCTAssertTrue(startReorder(app), "「並べ替え」を押しても ≡ が出ない")
        shoot(app, "65g-旅行プランの日程（持ち手 ≡）")

        // 1. 持ち手を上へ・下へ（読み上げの上下のスワイプと同じ操作）
        let castleMenu = app.buttons["「金沢城公園」の操作"].firstMatch
        func castleHandle() -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: "tripPlan.dragHandle")
                .matching(NSPredicate(format: "label == %@", "「金沢城公園」を運ぶ")).firstMatch
        }
        XCTAssertTrue(castleHandle().waitForExistence(timeout: 10), "持ち手 ≡ が出ていない")
        XCTAssertEqual(castleMenu.value as? String, "1日目、2番目")
        XCTAssertEqual(castleHandle().value as? String, "1日目、2番目", "持ち手の読み上げの位置")
        func menuPick(_ title: String) {
            castleMenu.tap()
            let item = app.buttons[title].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 5), "「…」に「\(title)」が無い")
            item.tap()
            Thread.sleep(forTimeInterval: 1)
        }
        menuPick("上へ")
        XCTAssertEqual(castleMenu.value as? String, "1日目、1番目", "「上へ」で動かない")
        menuPick("下へ")
        XCTAssertEqual(castleMenu.value as? String, "1日目、2番目", "「下へ」で動かない")

        // 2. 「2日目へ移す」（日を選ぶ段を挟まない）
        castleMenu.tap()
        let direct = app.buttons["2日目へ移す"].firstMatch
        XCTAssertTrue(direct.waitForExistence(timeout: 5), "「…」に「2日目へ移す」が直接出ない")
        shoot(app, "65h-旅行プランの日程（…の2日目へ移す）")
        direct.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(app.buttons["「金沢城公園」の操作"].firstMatch.value as? String, "2日目、3番目")

        // 3. 外して戻す
        let capeMenu = app.buttons["「越前岬」の操作"].firstMatch
        var pushes = 0
        while !capeMenu.isHittable, pushes < 3 { app.swipeUp(); Thread.sleep(forTimeInterval: 1); pushes += 1 }
        capeMenu.tap()
        let remove = app.buttons["この日程から外す"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        let restore = app.buttons.matching(identifier: "tripPlan.restore")
            .matching(NSPredicate(format: "label == %@", "「越前岬」を戻す")).firstMatch
        XCTAssertTrue(restore.waitForExistence(timeout: 5), "外したあとに「戻す」が出ない")
        XCTAssertFalse(app.buttons["「越前岬」の操作"].firstMatch.exists, "外したのに日程に残っている")
        shoot(app, "65i-旅行プランの日程（外して戻す）")
        restore.tap()
        XCTAssertTrue(app.buttons["「越前岬」の操作"].firstMatch.waitForExistence(timeout: 5), "「戻す」で戻らない")
        XCTAssertEqual(app.buttons["「越前岬」の操作"].firstMatch.value as? String, "2日目、2番目", "外したときの位置へ戻らない")

        // 4. 場所を探して足す
        for _ in 0..<pushes { app.swipeDown(); Thread.sleep(forTimeInterval: 0.5) }
        let add = app.buttons["tripPlan.addRow.0"].firstMatch
        pushes = 0
        while !(add.exists && add.isHittable), pushes < 3 { app.swipeUp(); Thread.sleep(forTimeInterval: 1); pushes += 1 }
        XCTAssertTrue(add.isHittable, "1 日目の追加の行が押せない")
        add.tap()
        let field = app.textFields["trips.pick.search"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "場所を足すシートに探す欄が無い")
        field.tap()
        field.typeText("東尋坊")
        let result = app.buttons.matching(identifier: "trips.pick.row")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "東尋坊")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 20), "「東尋坊」が観光スポットの結果に出ない")
        result.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(((result.value as? String) ?? "").hasPrefix("入れました"), "押しても入らない（\(result.value as? String ?? "nil")）")
        XCTAssertTrue(field.exists, "押したらシートが閉じた（続けて足せない）")
        shoot(app, "65j-場所を足す（探して入れた）")
        let close = app.buttons["閉じる"].firstMatch
        if close.exists { close.tap() }
        XCTAssertTrue(app.buttons["「東尋坊」の操作"].firstMatch.waitForExistence(timeout: 5), "入れた場所が日程に無い")
        XCTAssertEqual(app.buttons["「東尋坊」の操作"].firstMatch.value as? String, "1日目、3番目")
    }

    /// **日をまたぐ区間と長い移動**（2026-11-11 owner の実機「バスとか出てこないよ」「日本からブラジルとか無理じゃん」）。
    /// 見本の「京都とブラジルの旅」（1 日 1 か所・空の日・サンパウロ）を開き、前の日からの区間と、海を越える区間の
    /// 「飛行機などの長い移動」・そのシート（Google フライト）を撮る。出なければ撮らずに抜ける
    func testCapturesTripPlanLongLegs() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES"])
        guard openTripsRow(app, "trips.plans") else { return }
        let plan = app.descendants(matching: .any).matching(identifier: "trips.plan")
            .matching(NSPredicate(format: "label CONTAINS %@", "京都とブラジル")).firstMatch
        var pushes = 0
        while plan.waitForExistence(timeout: 10), !plan.isHittable, pushes < 3 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard plan.exists, plan.isHittable else { return }
        plan.tap()
        guard app.descendants(matching: .any)["tripPlan.fixtureSends"].firstMatch.waitForExistence(timeout: 15) else { return }
        // 移動の見込み（Apple のサーバー）を待つ
        Thread.sleep(forTimeInterval: 8)
        shoot(app, "66-旅行プランの日程（1日1か所・前の日からの移動・空の日）")
        let legs = app.descendants(matching: .any).matching(identifier: "trip.leg")
        let cross = legs.matching(NSPredicate(format: "label BEGINSWITH %@", "前の日の伏見稲荷大社から")).firstMatch
        let long = legs.matching(NSPredicate(format: "label CONTAINS %@", "飛行機などの長い移動")).firstMatch
        let line = "TRIPLEG legs=\(legs.count) cross=\(cross.exists) long=\(long.exists)"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
        XCTAssertTrue(cross.exists, "1 日 1 か所のプランで、前の日からの区間が出ない")
        // 縦の線は行の高さいっぱい（見本のときだけ値に「line=… row=…」が出る・確かめ役の指摘）
        if cross.exists, let value = cross.value as? String {
            let nums = value.split(separator: " ").compactMap { Double($0.split(separator: "=").last ?? "") }
            let measured = "TRIPLEG connector \(value)"
            print(measured)
            XCTContext.runActivity(named: measured) { _ in }
            if nums.count == 2 {
                XCTAssertGreaterThanOrEqual(nums[0], nums[1] - 1, "縦の線が行の高さまで伸びていない: \(value)")
                XCTAssertGreaterThanOrEqual(nums[1], 44 - 0.5, "区間の行が 44pt より低い: \(value)")
            } else {
                XCTFail("線の高さが読めない: \(value)")
            }
        }
        XCTAssertTrue(long.exists, "日本 → ブラジルの区間が長い移動の形で出ない")
        pushes = 0
        while long.exists, !long.isHittable, pushes < 4 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard long.exists, long.isHittable else { return }
        shoot(app, "66b-旅行プランの日程（飛行機などの長い移動・空の日の追加）")
        long.tap()
        let flights = app.buttons["trip.leg.flights"].firstMatch
        XCTAssertTrue(flights.waitForExistence(timeout: 10), "長い移動のシートに Google フライトが無い")
        XCTAssertFalse(app.buttons["trip.leg.apple"].firstMatch.exists, "長い移動のシートに Apple のマップがある（経路が無い）")
        guard flights.exists else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "66c-長い移動のシート（Google フライトで探す）")
    }

    /// 旅行プランを仲間と共有（2026-11-12・札 #553・資料「SNS をもっと SNS に」2b）。見本は金沢のプランを「あお」と共有した形
    /// （`-JPTripShareFixture`）: 題・日付の下に「2人」と顔の段・「仲間を誘う」・「日程 | 会話」、あおが足した場所に
    /// 「あお が足しました」。会話に切り替えると吹き出しと「日程に足しました」の札・入力欄。誘うとリンクのシート
    /// 旅の記録のタブの棚と、開いた旅の一冊の表紙の題（2026-11-15 owner「毎回『の旅』が入るけど、分かるからいらない」）。
    /// 題は場所の名前だけ。読み上げは「旅、金沢」のように旅だと分かる形（`TripBook.spokenTitle`）
    func testCapturesTripShelfTitles() {
        let app = launchTrunk([])
        // 棚のいちばん新しい一冊を開く（`openTripsRow` は行を押すところまで）
        guard openTripsRow(app, "trips.book") else { return }
        guard app.descendants(matching: .any)["trips.stats"].firstMatch.waitForExistence(timeout: 15) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "30b-旅の一冊の表紙（題）")
        // 戻って棚を撮る
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        guard back.waitForExistence(timeout: 5) else { return }
        back.tap()
        let first = app.descendants(matching: .any).matching(identifier: "trips.book").firstMatch
        guard first.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "30a-旅の記録の棚（題）")
        XCTAssertTrue(first.label.contains("旅、"), "旅の記録の一冊の読み上げに「旅、」が無い: \(first.label)")
    }

    func testCapturesTripShare() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripShareFixture", "YES", "-JPTripMoneyFixture", "YES"])
        guard openTripsRow(app, "trips.plans") else { return }
        let plan = app.descendants(matching: .any).matching(identifier: "trips.plan")
            .matching(NSPredicate(format: "label CONTAINS %@", "金沢")).firstMatch
        guard plan.waitForExistence(timeout: 10) else { return }
        plan.tap()
        let strip = app.descendants(matching: .any)["tripShare.strip"].firstMatch
        guard strip.waitForExistence(timeout: 15) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "66c-旅行プラン（仲間と共有・日程）")
        XCTAssertTrue(app.descendants(matching: .any)["tripPlan.addedBy"].firstMatch.exists, "仲間が足した場所に「足しました」が出ない")
        let chatTab = app.buttons["tripShare.tab.chat"].firstMatch
        guard chatTab.waitForExistence(timeout: 5) else { return }
        chatTab.tap()
        guard app.descendants(matching: .any)["tripShare.event"].firstMatch.waitForExistence(timeout: 10) else { return }
        shoot(app, "66d-旅行プラン（仲間と共有・会話）")
        // お金のメモ（札 #1055）: 1人あたりが行より上、足すボタンは画面の中
        let moneyTab = app.buttons["tripShare.tab.money"].firstMatch
        if moneyTab.waitForExistence(timeout: 5) {
            moneyTab.tap()
            let per = app.descendants(matching: .any)["tripMoney.perPerson"].firstMatch
            let row = app.descendants(matching: .any)["tripMoney.row"].firstMatch
            let add = app.buttons["tripMoney.add"].firstMatch
            XCTAssertTrue(per.waitForExistence(timeout: 10), "お金のメモに「1人あたり」が出ない")
            shoot(app, "66m-旅行プラン（お金のメモ）")
            XCTAssertTrue(row.exists, "使ったお金の行が出ない")
            if per.exists, row.exists { XCTAssertLessThan(per.frame.maxY, row.frame.minY, "「1人あたり」が行より下") }
            XCTAssertTrue(add.isHittable, "「使ったお金を足す」が画面の中で押せない")
        }
        let invite = app.buttons["tripShare.invite"].firstMatch
        guard invite.waitForExistence(timeout: 5) else { return }
        invite.tap()
        guard app.descendants(matching: .any)["tripShare.line"].firstMatch.waitForExistence(timeout: 10) else { return }
        shoot(app, "66e-旅行プラン（仲間を誘う）")
    }

    /// 圏外の旅行プランの一覧（札 #1055 の行6）: 保存した旅が、AI で作る所より上。見本は `-JPPreviewSavedTrips`
    func testCapturesTripPlansOffline() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPPreviewSavedTrips", "YES", "-JPPreviewOffline", "YES"])
        guard openTripsRow(app, "trips.plans") else { return XCTFail("旅行プランの一覧が開かない") }
        let saved = app.descendants(matching: .any).matching(identifier: "trips.saved").firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10), "保存した旅が出ない")
        XCTAssertTrue(app.buttons["trips.retry"].firstMatch.exists, "「もう一度」が無い")
        waitUntilStill(saved)
        let ai = app.descendants(matching: .any).matching(identifier: "tripAI.ask").firstMatch
        if ai.exists { XCTAssertLessThan(saved.frame.maxY, ai.frame.minY, "保存した旅が AI で作る所より下") }
        shoot(app, "66n-旅行プランの一覧（圏外）")
        XCTAssertTrue(saved.isHittable, "保存した旅が最初の画面に入らない")
    }

    /// 写真が見られなくなった乗車券（札 #1055 の行8）: 灰色の窓と記号、押せない一行。見本は `-JPPreviewPassGone`
    func testCapturesPassPhotoGone() {
        let app = launchTrunk(["-JPPreviewPass", "YES", "-JPPreviewPassGone", "YES"])
        let open = app.buttons["pass.home.open"].firstMatch
        guard open.waitForExistence(timeout: 25) else { return XCTFail("ホームに乗車券の札が出ない") }
        open.tap()
        let line = app.staticTexts["この写真は見られなくなりました"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 10), "見られなくなった文が出ない")
        waitUntilStill(line)
        shoot(app, "81g-すれちがいの束（写真が見られない）")
    }

    /// みんなの一冊（2026-12-14・頁23の案4）。共有した金沢のプランの「写真」で、あおの写真が日ごとに並び、
    /// 「自分の写真を入れる」を押すと自分の写真も並んで「入れるのをやめる」に変わる。やめると元に戻る
    func testCapturesTripBookTogether() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripShareFixture", "YES"])
        guard openTripsRow(app, "trips.plans") else { XCTFail("旅行プランの一覧が開かない"); return }
        let plan = app.descendants(matching: .any).matching(identifier: "trips.plan")
            .matching(NSPredicate(format: "label CONTAINS %@", "金沢")).firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 10), "見本の金沢のプランが無い")
        guard plan.exists else { return }
        plan.tap()
        let bookTab = app.buttons["tripShare.tab.book"].firstMatch
        XCTAssertTrue(bookTab.waitForExistence(timeout: 15), "「写真」の切り替えが無い")
        guard bookTab.exists else { return }
        XCTAssertGreaterThanOrEqual(bookTab.frame.height, 44, "「写真」の切り替えが 44pt より低い")
        bookTab.tap()
        let join = app.buttons["tripBook.join"].firstMatch
        XCTAssertTrue(join.waitForExistence(timeout: 10), "「自分の写真を入れる」が出ない")
        let photos = app.descendants(matching: .any).matching(identifier: "tripBook.photo")
        XCTAssertTrue(photos.firstMatch.waitForExistence(timeout: 10), "あおの写真が並ばない")
        // 写真は撮った人ごとに分かれ、下の方は送るまで並ばないことがあるので、枚数ではなく撮った人で見る
        let mine = photos.matching(NSPredicate(format: "label CONTAINS %@", "わたし")).firstMatch
        XCTAssertFalse(mine.exists, "入れる前なのに自分の写真が並んでいる")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "66g-旅行プラン（みんなの一冊・入れる前）")
        guard join.exists else { return }
        join.tap()
        let leave = app.buttons["tripBook.leave"].firstMatch
        XCTAssertTrue(leave.waitForExistence(timeout: 10), "入れたあとに「入れるのをやめる」が出ない")
        XCTAssertTrue(mine.waitForExistence(timeout: 5), "入れたあとに自分の写真が並ばない。出ている写真の名前: "
                      + photos.allElementsBoundByIndex.map(\.label).joined(separator: " / "))
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "66h-旅行プラン（みんなの一冊・入れたあと）")
        guard leave.exists else { return }
        leave.tap()
        XCTAssertTrue(app.buttons["tripBook.join"].firstMatch.waitForExistence(timeout: 10), "やめたあとに「入れる」へ戻らない")
        XCTAssertFalse(mine.exists, "やめたあとも自分の写真が残っている")
    }

    /// 旅行プランの会話の1通を通報する（2026-11-14・札 #597・審査ガイドライン 1.2）。見本（`-JPTripShareFixture`）の
    /// 「あお」の通を長押しすると「コピー」「通報」「ブロック」が出て、「通報」で DM と同じ通報のシート（どの通か・理由・送られる範囲）が開く。
    /// 自分の通（「いいね、朝いちで行こう」）の長押しはコピーだけで、通報・ブロックは出ない
    func testCapturesTripChatReport() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripShareFixture", "YES"])
        guard openTripsRow(app, "trips.plans") else { XCTFail("旅行プランの一覧が開かない"); return }
        let plan = app.descendants(matching: .any).matching(identifier: "trips.plan")
            .matching(NSPredicate(format: "label CONTAINS %@", "金沢")).firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 10), "見本の金沢のプランが無い")
        guard plan.exists else { return }
        plan.tap()
        let chatTab = app.buttons["tripShare.tab.chat"].firstMatch
        XCTAssertTrue(chatTab.waitForExistence(timeout: 15), "「会話」の切り替えが無い")
        guard chatTab.exists else { return }
        chatTab.tap()
        // 自分の通には通報を出さない
        let mine = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "朝いちで行こう")).firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 10), "自分の通が出ない")
        if mine.exists {
            mine.press(forDuration: 1.0)
            XCTAssertTrue(app.buttons["コピー"].firstMatch.waitForExistence(timeout: 5), "自分の通の長押しに「コピー」が出ない")
            XCTAssertFalse(app.buttons["通報する"].exists, "自分の通の長押しに「通報」が出ている")
            XCTAssertFalse(app.buttons["ブロック"].exists, "自分の通の長押しに「ブロック」が出ている")
            // メニューの外を押して閉じる
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
            Thread.sleep(forTimeInterval: 1)
        }
        let theirs = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "ひがし茶屋街、人が少なくて")).firstMatch
        XCTAssertTrue(theirs.waitForExistence(timeout: 10), "あおの通が出ない")
        guard theirs.exists else { return }
        theirs.press(forDuration: 1.0)
        let report = app.buttons["通報する"].firstMatch
        XCTAssertTrue(report.waitForExistence(timeout: 5), "あおの通の長押しに「通報」が出ない")
        XCTAssertTrue(app.buttons["ブロック"].firstMatch.exists, "あおの通の長押しに「ブロック」が出ない")
        XCTAssertTrue(app.buttons["コピー"].firstMatch.exists, "あおの通の長押しに「コピー」が出ない")
        guard report.exists else { return }
        shoot(app, "66f-旅行プランの会話（1通の長押し・通報とブロック）")
        report.tap()
        let quoted = app.descendants(matching: .any)["report.tripMessage"].firstMatch
        XCTAssertTrue(quoted.waitForExistence(timeout: 10), "通報のシートに、どの通かが出ない")
        XCTAssertTrue(app.descendants(matching: .any)["report.dmScope"].firstMatch.exists, "送られる範囲の説明が無い")
        guard quoted.exists else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "66g-旅行プランの会話の通報")
    }

    /// **送れていないとき**（圏外・断られた）。直しは画面に残り、「まだ送れていません」と「もう一度」が出る
    func testCapturesTripPlanDaysUnsent() {
        for (extra, name) in [(["-JPTripPlanFixtureOffline", "YES"], "65d-旅行プランの日程（圏外・まだ送れていません）"),
                              (["-JPTripPlanFixtureFail", "YES"], "65e-旅行プランの日程（断られた・もう一度）")] {
            let app = launchTrunk(["-JPTripPlanFixture", "YES"] + extra)
            defer { app.terminate() }
            guard openFixturePlan(app) else { continue }
            guard toggleStartDate(app, times: 1) else { continue }
            Thread.sleep(forTimeInterval: 4)
            let banner = app.descendants(matching: .any)["tripPlan.unsent"].firstMatch
            XCTAssertTrue(banner.waitForExistence(timeout: 5), "\(name): 送れていない直しの札が出ない")
            if extra.first == "-JPTripPlanFixtureOffline" {
                XCTAssertEqual(fixtureSends(app, "offline"), "0", "圏外なのに送っている")
            }
            // 2026-12-22: 圏外の直しは端末に残るので、確かめずに標準の戻るで戻れる（自前の戻るに替わらない）
            if extra.first == "-JPTripPlanFixtureOffline" {
                XCTAssertFalse(app.buttons["unsavedLeave.back"].exists, "\(name): 端末に残したのに、戻るで確かめを出す")
                shoot(app, name)
                continue
            }
            // 2026-11-14（追加の点検 2）: 送れていない間の自前の戻るも、標準と同じ丸い矢印（題を添えない・読み上げは「戻る」）。
            // 前は「‹ 旅行プラン」（幅 120pt ほど）に替わっていた
            let back = app.buttons["unsavedLeave.back"].firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 5), "\(name): 送れていない間の戻るが無い")
            if back.exists {
                let line = "measured unsavedLeaveBack name=\(name) frame=\(back.frame) label=\(back.label)"
                print(line)
                XCTContext.runActivity(named: line) { _ in }
                XCTAssertEqual(back.label, "戻る", "\(name): 戻るの読み上げが「戻る」でない")
                XCTAssertLessThanOrEqual(back.frame.width, 60, "\(name): 戻るに題が付いている（標準の丸い矢印と形が違う・\(back.frame)）")
                XCTAssertFalse(app.buttons["旅行プラン"].exists && app.navigationBars.buttons["旅行プラン"].exists,
                               "\(name): 上のバーに「旅行プラン」の戻るが出ている")
            }
            shoot(app, name)
        }
    }

    /// **名前の横のバッジ**（大きいメダルの絵をそのまま縮める・案 C・2026-10-09 owner「そのままがいい」）。
    ///
    /// 見本の利用者は鍵を持たず、バッジも選んでいないので、持ち物は `-JPPreviewBadges`、
    /// 名前の横に出す鍵は `-JPPreviewDisplayBadge`（どちらも Debug のみ・`PreviewSession`）で渡す。
    /// 後光のある初期ユーザーと、段のあるメダル（都道府県 · 銀）を撮る。**保存は押さない**。
    /// 出なければ落とす（札 #531・前は撮らずに抜けて黙って緑だった）
    func testCapturesNameSideBadge() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewBadges", "earlyUser:1,prefectures:2"]
        app.launchArguments += ["-JPPreviewDisplayBadge", "earlyUser"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return unreached(app, "tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4") }
        tabBar.buttons.element(boundBy: 4).tap()
        let nameLine = app.descendants(matching: .any)["mypage.nameLine"].firstMatch
        guard nameLine.waitForExistence(timeout: 20) else { return unreached(app, "nameLine.waitForExistence(timeout: 20)") }
        // 縮めた絵ができるのを待つ（画面の処理の外で作る）
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "83-マイページ（名前の横のバッジ・初期ユーザー）")

        guard nameLine.isHittable else { return unreached(app, "nameLine.isHittable") }
        nameLine.tap()
        guard app.descendants(matching: .any)["nameSide.save"].firstMatch.waitForExistence(timeout: 10) else { return unreached(app, "app.descendants(matching: .any)[\"nameSide.save\"].firstMatch.waitForExistence(timeout: 10)") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "83b-名前の横（下見・初期ユーザー）")

        let plain = app.descendants(matching: .any)["nameSide.badge.prefectures"].firstMatch
        guard plain.waitForExistence(timeout: 5), plain.isHittable else { return unreached(app, "plain.waitForExistence(timeout: 5), plain.isHittable") }
        plain.tap()
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "83c-名前の横（下見・都道府県 · 銀）")
    }

    /// **名前の横の画面（Pro の人）**（2026-10-09）: 「PRO 限定」の段の説明の一行と、まだ届いていない章を
    /// 押したときの届く時期の知らせ。格子の絵は大きい絵を表示の画素ちょうどに縮めたもの。
    ///
    /// 見本の利用者は Pro を買っていないので `-JPPreviewPro YES`（Debug のみ・`PreviewSession.isPro`）で
    /// 本人のプロフィールにだけ Pro を重ねる。持ち物は 83 と同じ見本。**保存は押さない**。
    /// 出なければ落とす（札 #531・前は撮らずに抜けて黙って緑だった）
    func testCapturesProNameSide() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewBadges", "earlyUser:1,prefectures:2"]
        app.launchArguments += ["-JPPreviewDisplayBadge", "earlyUser"]
        app.launchArguments += ["-JPPreviewPro", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return unreached(app, "tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4") }
        tabBar.buttons.element(boundBy: 4).tap()
        let nameLine = app.descendants(matching: .any)["mypage.nameLine"].firstMatch
        guard nameLine.waitForExistence(timeout: 20), nameLine.isHittable else { return unreached(app, "nameLine.waitForExistence(timeout: 20), nameLine.isHittable") }
        nameLine.tap()
        guard app.descendants(matching: .any)["nameSide.save"].firstMatch.waitForExistence(timeout: 10) else { return unreached(app, "app.descendants(matching: .any)[\"nameSide.save\"].firstMatch.waitForExistence(timeout: 10)") }
        // 縮めた絵ができるのを待つ（画面の処理の外で作る）
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "83d-名前の横（Pro の人・持っているバッジ）")

        let note = app.descendants(matching: .any)["nameSide.proNote"].firstMatch
        guard note.waitForExistence(timeout: 5) else { return unreached(app, "note.waitForExistence(timeout: 5)") }
        var pushes = 0
        while !note.isHittable, pushes < 3 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        app.swipeUp()
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "83e-名前の横（Pro の人・PRO 限定の説明）")

        // まだ届いていない季節の章（無ければ機能の章）を押すと、届く時期が下に出る
        let season = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'nameSide.pro.proWinter'")).firstMatch
        let target = season.exists ? season : app.buttons["nameSide.pro.dawn"].firstMatch
        guard target.waitForExistence(timeout: 3) else { return unreached(app, "PRO 限定の章（冬の章・暁）が無い") }
        // 札 #531（run 1319）: 章は窓の中（枠 14,671.7 102x80・窓 440x956）に見えていて enabled なのに、isHittable が false。
        // 押して知らせが出るか（下の確かめ）で、指が届くかを見る。届かなければ下の `toast` の待ちで落ちる
        let hittable = target.isHittable
        let line = "[proNameSide] 章=\(target.identifier) isHittable=\(hittable) 枠=\(target.frame)"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
        if hittable {
            target.tap()
        } else {
            target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        guard app.descendants(matching: .any)["toast"].firstMatch.waitForExistence(timeout: 3) else {
            return unreached(app, "PRO 限定の章を押しても届く時期の知らせ（toast）が出ない（isHittable=\(hittable)）")
        }
        shoot(app, "83f-名前の横（Pro の人・届く時期の知らせ）")
    }

    /// **メダルの浮き彫りと面取り**（2026-10-14 owner「回転した時に表と裏があまりにも凹凸感なさすぎて…
    /// ほんの少しだけ凹凸感欲しい」）。メダルを回す全画面の硬貨を、決まった角度で止めて撮る。
    ///
    /// 硬貨は開くと正面へ回って止まるので、`-JPPreviewMedalPoses`（Debug のみ・`PreviewSession.medalPoses`）で
    /// 最初の向きに止め、硬貨を押すたびに次の向きへ進める。並びは「横の回り:浮き彫りの強さ」:
    /// 既定の強さ（1.2・2026-12-22 に弱めた）で少し傾けた（約26°）・正面・大きく傾けた（約63°）、
    /// 比べる用に少し傾けたまま強さ 0（前の作り）。メダルは段のある都道府県（銀）。
    ///
    /// 🔴 **浮き彫りを貼り終えた印を待ってから撮る**（run 427: 強さを変えた直後に撮り、2 と 0 が同じ絵だった）。
    /// 硬貨の読み上げの値が「pose-<番号>-ready」になるまで待つ。来なければ落とす（札 #531）
    func testCapturesMedalRelief() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewBadges", "prefectures:2,earlyUser:1"]
        app.launchArguments += ["-JPPreviewMedalPoses", "0.45:1.2,0:1.2,1.1:1.2,0.45:0"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return unreached(app, "tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4") }
        tabBar.buttons.element(boundBy: 4).tap()
        let nameLine = app.descendants(matching: .any)["mypage.nameLine"].firstMatch
        guard nameLine.waitForExistence(timeout: 20), nameLine.isHittable else { return unreached(app, "nameLine.waitForExistence(timeout: 20), nameLine.isHittable") }
        nameLine.tap()
        guard app.descendants(matching: .any)["nameSide.save"].firstMatch.waitForExistence(timeout: 10) else { return unreached(app, "app.descendants(matching: .any)[\"nameSide.save\"].firstMatch.waitForExistence(timeout: 10)") }
        // 名前の横の画面でメダルを長押しすると全画面で手に取れる（`MedalViewerTests` と同じ道）
        let badge = app.descendants(matching: .any)["nameSide.badge.prefectures"].firstMatch
        guard badge.waitForExistence(timeout: 15), badge.isHittable else { return unreached(app, "badge.waitForExistence(timeout: 15), badge.isHittable") }
        badge.press(forDuration: 1.0)
        let coin = app.descendants(matching: .any)["medalViewer.coin"].firstMatch
        guard coin.waitForExistence(timeout: 15) else { return unreached(app, "coin.waitForExistence(timeout: 15)") }

        let names = ["85a-メダルの浮き彫り（少し傾けた・既定の強さ1.2）",
                     "85b-メダルの浮き彫り（正面・既定の強さ1.2）",
                     "85c-メダルの浮き彫り（大きく傾けた・既定の強さ1.2）",
                     "85f-メダルの浮き彫り（少し傾けた・強さ0＝前の作り）"]
        for (index, name) in names.enumerated() {
            if index > 0 {
                guard coin.exists, coin.isHittable else { return unreached(app, "coin.exists, coin.isHittable") }
                coin.tap()
            }
            // 法線の絵は画面の処理の外で作る（強さを変えた回は作り直す）。貼り終えた印を待つ
            let ready = NSPredicate(format: "value == %@", "pose-\(index)-ready")
            let waited = XCTWaiter().wait(for: [expectation(for: ready, evaluatedWith: coin)], timeout: 30)
            guard waited == .completed else { return unreached(app, "waited == .completed") }
            // 貼った絵が次のコマで描かれるまで
            Thread.sleep(forTimeInterval: 1)
            shoot(app, name)
        }
    }

    /// **課金のあとの Pro のメダル**（2026-12-23 owner「課金したタイミングで手に入れたい」）。本物の購入はできない
    /// （Sandbox はサーバーが Pro のメダルを付けない）ので、`-JPPreviewPurchaseMedals` で買った直後の見せ方を再現する。
    /// サポーター章（1枚め）を撮り、閉じて季節の章（2枚め）を撮る。**出なければ撮らずに抜ける**
    func testCapturesPurchasedProMedals() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewPurchaseMedals", "supporter:1,proWinter2026:1"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 29) { agree.tap() }

        let close = app.buttons["medalEarned.close"].firstMatch
        for (index, name) in ["86a-課金のあと（サポーター章）", "86b-課金のあと（季節の章）"].enumerated() {
            let reached = pollUntil(timeout: 29) { close.exists && close.isHittable }
            guard reached else { return unreached(app, "pollUntil(close.exists && close.isHittable)") }
            // 硬貨が回って正面で止まるまで
            _ = holdsFor(seconds: 3) { close.exists }
            shoot(app, name)
            close.tap()
            if index == 0 {
                // 1枚ずつ: 閉じたあと、いったん消えてから次の1枚が出る
                _ = waitUntilGone(close, timeout: 10)
            }
        }
    }

    // MARK: - 旅のスタンプ帳（2026-11-23・札 #712）

    /// 旅のスタンプ帳。マイページの「行った県」の札 → 地図の下の「スタンプ」の行から入り、空・少し・たくさんの3つを撮る。
    /// たくさんの回は県のページと、1つのスタンプの札も撮る。
    /// `-JPPreviewStampBook empty|few|many`（Debug のみ・`PreviewSession.stampBookSample`）で見本の帳面を入れる
    /// （見本の利用者は自分の写真の口を叩けないため）。**出なければ撮らずに抜ける**。サーバーには何も送らない。
    /// 2026-11-29 判断（札 #763）: マイページの「スタンプ帳」の荷札はなくした（入口は行った県の中）。
    /// 2026-12-21（板 18e）にマイページの荷札へ戻し、2026-12-31 に荷札ごとなくした
    func testCapturesStampBook() {
        for (kind, tag) in [("empty", "87a-スタンプ帳（空）"), ("few", "87b-スタンプ帳（少し）"), ("many", "87c-スタンプ帳（たくさん）")] {
            let app = XCUIApplication.jp()
            app.launchArguments += ["-legal.consent.version", "0"]
            app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
            app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
            app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
            app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
            app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
            app.launchArguments += ["-JPPreviewStampBook", kind, "-JPPreviewVisitedMap", "YES"]
            app.launch()
            defer { app.terminate() }

            let agree = app.buttons["legal.agree"]
            if agree.waitForExistence(timeout: 30) { agree.tap() }
            let tabBar = app.tabBars.firstMatch
            guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
            tabBar.buttons.element(boundBy: 4).tap()
            // 2026-12-02（札 #794）: 「行った県」の札は、マイページの旅の記録の一行を押した先の画面にある
            guard openTravelRecord(app) else { return XCTFail("マイページの旅の記録の一行から旅の記録の画面へ行けない") }
            let visited = app.descendants(matching: .any)["profile.visitedMap"].firstMatch
            guard visited.waitForExistence(timeout: 20) else { return XCTFail("旅の記録の画面に「行った県」の札が無い") }
            var swipes = 0
            while !visited.isHittable, swipes < 4 {
                app.swipeUp()
                swipes += 1
            }
            guard visited.isHittable else { return XCTFail("「行った県」の札が押せない") }
            visited.tap()
            let entry = app.buttons["visitedMap.stamps"].firstMatch
            guard entry.waitForExistence(timeout: 15) else { return XCTFail("行った県の画面に「スタンプ」の行が無い") }
            var entrySwipes = 0
            while !entry.isHittable, entrySwipes < 6 {
                app.swipeUp()
                Thread.sleep(forTimeInterval: 0.5)
                entrySwipes += 1
            }
            guard entry.isHittable else { return XCTFail("「スタンプ」の行が押せない") }
            XCTAssertGreaterThanOrEqual(entry.frame.height, 44, "「スタンプ」の行が 44pt 未満")
            if kind == "empty" { shoot(app, "87-行った県の「スタンプ」の行") }
            entry.tap()

            let screen = app.descendants(matching: .any)[kind == "empty" ? "stampBook.empty" : "stampBook.map"].firstMatch
            guard screen.waitForExistence(timeout: 15) else { return }
            Thread.sleep(forTimeInterval: 1)
            shoot(app, tag)
            guard kind == "many" else { continue }

            // 県のページ（京都府）と、1つのスタンプの札
            let kyoto = app.buttons["stampBook.row.京都府"].firstMatch
            guard kyoto.waitForExistence(timeout: 5) else { return }
            var pushes = 0
            while !kyoto.isHittable, pushes < 4 {
                app.swipeUp()
                Thread.sleep(forTimeInterval: 1)
                pushes += 1
            }
            guard kyoto.isHittable else { return }
            shoot(app, "87d-スタンプ帳（県の行）")
            kyoto.tap()
            let page = app.descendants(matching: .any)["stampBook.page"].firstMatch
            guard page.waitForExistence(timeout: 10) else { return }
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "87e-スタンプ帳（京都府のページ）")
            let stamp = app.buttons["stampBook.stamp.sp_31047ba6ec8d"].firstMatch
            guard stamp.waitForExistence(timeout: 5), stamp.isHittable else { return }
            stamp.tap()
            let detail = app.descendants(matching: .any)["stampBook.detail"].firstMatch
            guard detail.waitForExistence(timeout: 10) else { return }
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "87f-スタンプ帳（1つのスタンプ）")
            // 2026-12-06（札 #779）: バーの「閉じる」は系統が高さを決め 34.7pt だった（Mac run 1967）。見出しの行の
            // ガラスの「閉じる」に移したので、当たりが 44pt 以上あることを確かめる
            let close = app.buttons["stampBook.detail.close"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 5), "スタンプの詳しい札の「閉じる」が無い")
            XCTAssertGreaterThanOrEqual(close.frame.height, 44, "スタンプの詳しい札の「閉じる」が 44pt 未満")
        }
    }

    // MARK: - スタンプ帳の道の駅の段（2026-12-06・札 #829）

    /// 道の駅の段。スタンプ帳の表紙の下の紙の段から入り、県の頁（山梨県・全部の駅の枠が先に並ぶ）、全国の頁、
    /// 押したスタンプを開いた画面を撮る。`-JPPreviewMichiStamps YES`（Debug のみ・`PreviewSession.michiStampSample`）で
    /// 見本の台帳を入れる（端末には書かない・絵は見本の印）。**出なければ撮らずに抜ける**。サーバーには何も送らない
    func testCapturesMichiStampBook() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewStampBook", "few", "-JPPreviewVisitedMap", "YES", "-JPPreviewMichiStamps", "YES"]
        app.launch()
        defer { app.terminate() }

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
        tabBar.buttons.element(boundBy: 4).tap()
        guard openTravelRecord(app) else { return }
        let visited = app.descendants(matching: .any)["profile.visitedMap"].firstMatch
        guard visited.waitForExistence(timeout: 20) else { return }
        var swipes = 0
        while !visited.isHittable, swipes < 4 {
            app.swipeUp()
            swipes += 1
        }
        guard visited.isHittable else { return }
        visited.tap()
        let entry = app.buttons["visitedMap.stamps"].firstMatch
        guard entry.waitForExistence(timeout: 15) else { return }
        var entrySwipes = 0
        while !entry.isHittable, entrySwipes < 6 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.5)
            entrySwipes += 1
        }
        guard entry.isHittable else { return }
        entry.tap()

        // 表紙の下の「道の駅」の紙の段
        let block = app.buttons["stampBook.michi"].firstMatch
        guard block.waitForExistence(timeout: 15) else { return }
        var blockSwipes = 0
        while !block.isHittable, blockSwipes < 6 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.5)
            blockSwipes += 1
        }
        guard block.isHittable else { return }
        XCTAssertGreaterThanOrEqual(block.frame.height, 44, "道の駅の段の見出しが 44pt 未満")
        shoot(app, "87g-スタンプ帳（道の駅の段）")
        block.tap()

        // 県の頁（最後に押した山梨県）
        let page = app.descendants(matching: .any)["michi.page.山梨県"].firstMatch
        guard page.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "87h-道の駅の頁（山梨県）")

        // 押した枠を開く（見本の山梨県の1番）
        let frames = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "michi.stamp.")).allElementsBoundByIndex
        if let frame = frames.first(where: { $0.isHittable }) {
            frame.tap()
            let detail = app.descendants(matching: .any)["michi.detail"].firstMatch
            if detail.waitForExistence(timeout: 10) {
                Thread.sleep(forTimeInterval: 1)
                shoot(app, "87i-道の駅のスタンプを開いた画面")
                app.navigationBars.buttons.element(boundBy: 0).tap()
            }
        }

        // まだの駅の枠を押すと、場所と経路の札（2026-12-13）
        let empties = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "michi.empty.")).allElementsBoundByIndex
        if let empty = empties.first(where: { $0.isHittable }) {
            empty.tap()
            let directions = app.buttons["michi.station.directions"].firstMatch
            if directions.waitForExistence(timeout: 10) {
                XCTAssertGreaterThanOrEqual(directions.frame.height, 44, "まだの駅の札の「経路」が 44pt 未満")
                Thread.sleep(forTimeInterval: 1)
                shoot(app, "87n-まだの道の駅の札")
                // 札は半分の高さで出るので、札の見出しの帯をつまんで下へ払って閉じる
                // （閉じるの識別子は帳面と同じで押し分けられないため）
                let bars = app.navigationBars.allElementsBoundByIndex
                if let bar = bars.max(by: { $0.frame.minY < $1.frame.minY }) {
                    let top = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
                    let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98))
                    top.press(forDuration: 0.1, thenDragTo: bottom)
                }
                Thread.sleep(forTimeInterval: 1)
            }
        }

        // 全国の頁
        let national = app.buttons["michi.national"].firstMatch
        guard national.waitForExistence(timeout: 10), national.isHittable else { return }
        national.tap()
        let nationalPage = app.descendants(matching: .any)["michi.national.page"].firstMatch
        guard nationalPage.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "87j-道の駅の頁（全国）")
        // 全国の頁の下の「記録」（見本は 11月3日に2駅）
        let records = app.descendants(matching: .any)["michi.records"].firstMatch
        var recordSwipes = 0
        while records.exists, !records.isHittable, recordSwipes < 6 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.5)
            recordSwipes += 1
        }
        if records.exists, records.isHittable {
            shoot(app, "87o-道の駅の記録と次に寄れる駅")
        }

        // 行った道の駅の地図（全国の頁の右上の「地図」）
        let mapButton = app.buttons["michi.map"].firstMatch
        guard mapButton.waitForExistence(timeout: 5), mapButton.isHittable else { return }
        mapButton.tap()
        let mapScreen = app.descendants(matching: .any)["michi.map.screen"].firstMatch
        guard mapScreen.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "87k-行った道の駅の地図")
    }

    /// 投稿のあとの「スタンプが写っています」と、読めなかった行から開く「どの道の駅のスタンプですか？」（札 #829）。
    /// `-JPPreviewMichiPrompt YES`（Debug のみ・`PreviewSession.michiPromptSample`）で、読めた1つと読めなかった1つの見本を
    /// 起動のときに1回出す。**出なければ撮らずに抜ける**。サーバーには何も送らない
    func testCapturesMichiStampPrompt() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewMichiStamps", "YES", "-JPPreviewMichiPrompt", "YES"]
        app.launch()
        defer { app.terminate() }

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let sheet = app.descendants(matching: .any)["michi.read"].firstMatch
        guard sheet.waitForExistence(timeout: 20) else { return }
        Thread.sleep(forTimeInterval: 1)
        let press = app.buttons["michi.read.press"].firstMatch
        if press.exists {
            XCTAssertGreaterThanOrEqual(press.frame.height, 44, "「スタンプ帳に押す」が 44pt 未満")
        }
        shoot(app, "87l-スタンプが写っています")
        let unread = app.buttons["michi.read.row.1"].firstMatch
        guard unread.waitForExistence(timeout: 5), unread.isHittable else { return }
        unread.tap()
        let pick = app.descendants(matching: .any)["michi.pick"].firstMatch
        guard pick.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "87m-どの道の駅のスタンプですか")
    }

    // MARK: - 行った県マップ（2026-11-08・札 #503）

    /// 行った県マップ。マイページの「旅の記録」の下の札から入り、地図・一覧・県の札を撮る。
    /// `-JPPreviewVisitedMap YES`（Debug のみ・`PreviewSession.visitedMapSeed`）で、北から 31 県の見本の記録と、
    /// 見本の写真の県（`visitedMapPhotoSeed`: 京都府・福岡県・長崎県・鹿児島県・沖縄県）を入れる。
    /// `-JPPreviewStampBook many` で県の札のスタンプを出す。サーバーには何も送らない。
    ///
    /// 2026-11-29 判断（札 #763）・案1: 写真の県は押さなくても塗る・県を押すと札が開いてスタンプが出る・回数は札の
    /// 「＋ 1 回」で足す。🔴 ここは本物の動きを守るので、出なければ落とす
    func testCapturesVisitedMap() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewVisitedMap", "YES", "-JPPreviewStampBook", "many"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
        tabBar.buttons.element(boundBy: 4).tap()
        // 2026-12-28: マイページは旅の記録の一行。行った県は、記録の 31 県と写真だけの 4 県
        let travelSummary = app.descendants(matching: .any)["profile.travelSummary"].firstMatch
        guard travelSummary.waitForExistence(timeout: 20) else { return XCTFail("マイページに旅の記録の一行が無い") }
        XCTAssertTrue(waitForLabel(travelSummary, "行った県 35 / 47", timeout: 10, contains: true), "旅の記録の一行の数: \(travelSummary.label)")
        shoot(app, "86a-マイページの旅の記録の一行")
        // 旅の記録の画面の「行った県」の札（右にスタンプの数）
        guard openTravelRecord(app) else { return XCTFail("旅の記録の一行から旅の記録の画面へ行けない") }
        let entry = app.descendants(matching: .any)["profile.visitedMap"].firstMatch
        guard entry.waitForExistence(timeout: 10) else { return XCTFail("旅の記録の画面に「行った県」の札が無い") }
        XCTAssertTrue(waitForLabel(entry, "行った県、35 / 47、スタンプ 23", timeout: 10), "入口の札の数: \(entry.label)")
        shoot(app, "86b-旅の記録の画面（行った県の札）")
        // 旅の記録の画面の「行った県」の札を押すと、行った県の画面へ1回で行く
        var entrySwipes = 0
        while !entry.isHittable, entrySwipes < 4 {
            app.swipeUp()
            entrySwipes += 1
        }
        guard entry.isHittable else { return XCTFail("「行った県」の札が押せない") }
        entry.tap()

        let map = app.descendants(matching: .any)["visitedMap.map"].firstMatch
        guard map.waitForExistence(timeout: 15) else { return XCTFail("地図が出ない") }
        Thread.sleep(forTimeInterval: 1)
        let count = app.descendants(matching: .any)["visitedMap.count"].firstMatch
        XCTAssertTrue(waitForLabel(count, "行った県、35 / 47"), "写真の県が塗られていない: \(count.label)")
        let breakdown = app.staticTexts["visitedMap.breakdown"].firstMatch
        XCTAssertTrue(breakdown.exists && breakdown.label.hasPrefix("写真で5か所"), "内訳が無い: \(breakdown.exists ? breakdown.label : "-")")
        shoot(app, "86b-行った県の地図（写真の県を塗った）")

        // 写真だけの沖縄県（1 回）を押す → 札が開く・回数は変わらない
        let okinawa = app.descendants(matching: .any)["visitedMap.pref.沖縄県"].firstMatch
        XCTAssertTrue(okinawa.waitForExistence(timeout: 5), "地図に沖縄県が無い")
        XCTAssertEqual(okinawa.label, "沖縄県、1回、写真から")
        okinawa.tap()
        let card = app.descendants(matching: .any)["visitedMap.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "県を押しても札が開かない")
        let summary = app.descendants(matching: .any)["visitedMap.card.summary"].firstMatch
        XCTAssertTrue(waitForLabel(summary, "行った1回"), "押しただけで回数が変わった: \(summary.label)")
        // その県のスタンプ（見本は沖縄県に 2 つ・61 か所）
        let stamps = app.descendants(matching: .any)["visitedMap.card.stamps"].firstMatch
        XCTAssertTrue(stamps.waitForExistence(timeout: 10), "札にスタンプの節が無い")
        XCTAssertEqual(stamps.label, "スタンプ、61か所のうち2か所")
        // 浮いたシートは縮んで描かれる（run 1911: 0.9636 倍）。指で押せる範囲は縮んだあとの大きさなので、
        // 画面の上の値で 44pt（±0.5）を確かめる。倍率は札の中の 100pt の物差しで記録する（次に外れたときの数）
        let probe = app.descendants(matching: .any)["visitedMap.card.probe"].firstMatch
        XCTAssertTrue(probe.waitForExistence(timeout: 5), "札に物差しが無い")
        print("measured [visited-card] detent=medium probe=\(probe.frame) scale=\(probe.frame.height / 100) stamps=\(stamps.frame.height)")
        XCTAssertGreaterThanOrEqual(stamps.frame.height, 43.5, "スタンプの節の当たりが画面の上で 44pt 未満")
        let minus = app.buttons["visitedMap.card.minus"].firstMatch
        let plus = app.buttons["visitedMap.card.plus"].firstMatch
        XCTAssertTrue(minus.exists && plus.exists, "札に「− 1 回」「＋ 1 回」が無い")
        XCTAssertLessThanOrEqual(plus.frame.maxY, stamps.frame.minY, "「＋ 1 回」がスタンプより上（見出しのすぐ下）に無い")
        XCTAssertGreaterThan(plus.frame.width, minus.frame.width, "主ボタンの「＋ 1 回」が「− 1 回」より広くない")
        XCTAssertFalse(minus.isEnabled, "写真の県なのに 1 回より減らせる")
        XCTAssertEqual(plus.frame.size.height, minus.frame.size.height, accuracy: 0.5)
        print("measured [visited-card] plus=\(plus.frame.height) minus=\(minus.frame.height)")
        XCTAssertGreaterThanOrEqual(plus.frame.size.height, 43.5, "「＋ 1 回」の当たりが画面の上で 44pt 未満")
        shoot(app, "86c-行った県の札（沖縄県・写真の県）")
        plus.tap()
        XCTAssertTrue(waitForLabel(summary, "行った2回"), "「＋ 1回」で2回にならない: \(summary.label)")
        // 札の中の「元に戻す」と日付の行も、画面の上で 44pt を割らない（札 #763 見直し 1・2）
        let undoInCard = app.buttons["visitedMap.undo"].firstMatch
        XCTAssertTrue(undoInCard.waitForExistence(timeout: 3), "札の中に「元に戻す」が出ない")
        // 帯は5秒で消える。ほかを待つ前に大きさを読む（run 51333586640: 日付の行を待つ間に消えた）
        let undoHeight = undoInCard.frame.height
        let dateRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "visitedMap.card.date.")).firstMatch
        XCTAssertTrue(dateRow.waitForExistence(timeout: 3), "札に日付の行が無い")
        print("measured [visited-card] undo=\(undoHeight) dateRow=\(dateRow.frame.height) dateRowWidth=\(dateRow.frame.width)")
        XCTAssertGreaterThanOrEqual(undoHeight, 43.5, "札の中の「元に戻す」が画面の上で 44pt 未満")
        XCTAssertGreaterThanOrEqual(dateRow.frame.height, 43.5, "日付の行が画面の上で 44pt 未満")
        XCTAssertGreaterThan(dateRow.frame.width, card.frame.width * 0.6, "日付の行の押せる所が行の幅になっていない")
        XCTAssertTrue(minus.isEnabled, "2 回にしても「− 1 回」が押せない")
        shoot(app, "86e-行った県の札（＋ 1 回を押した）")
        // スタンプの節 → 県のページ（札の中で積む）→ 戻る
        stamps.tap()
        let page = app.descendants(matching: .any)["stampBook.page"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 10), "スタンプの節から県のページへ行けない")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "86f-行った県の札から開いた県のページ")
        let back = app.navigationBars["沖縄県"].buttons.element(boundBy: 0)
        XCTAssertTrue(back.waitForExistence(timeout: 5), "県のページに戻るボタンが無い")
        back.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5), "県のページから札に戻れない")
        // 縮みの原因を確かめる数: 札を上まで引き上げた（.large）ときの物差し。100pt に戻れば、縮みは下の高さのシートの形
        let grab = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.midX, dy: card.frame.minY + 8))
        grab.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.midX, dy: 60)))
        Thread.sleep(forTimeInterval: 1.5)
        print("measured [visited-card] detent=large card=\(card.frame) probe=\(probe.frame) scale=\(probe.frame.height / 100)"
              + " stamps=\(stamps.frame.height) plus=\(plus.frame.height)")
        shoot(app, "86g-行った県の札（上まで引き上げた）")
        let close = app.buttons["visitedMap.card.close"].firstMatch
        XCTAssertTrue(close.isHittable)
        close.tap()

        // 一覧の行も押すと札が開く（回数は変えない）。見本の北海道は 2 回
        let list = app.buttons["visitedMap.mode.list"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5), "一覧の切り替えが無い")
        list.tap()
        XCTAssertTrue(app.descendants(matching: .any)["visitedMap.list"].firstMatch.waitForExistence(timeout: 5))
        shoot(app, "86d-行った県の一覧")
        let row = app.descendants(matching: .any)["visitedMap.row.北海道"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "一覧に北海道の行が無い")
        var listSwipes = 0
        while !row.isHittable, listSwipes < 3 {
            app.swipeUp()
            listSwipes += 1
        }
        XCTAssertTrue(row.isHittable, "北海道の行が押せない")
        XCTAssertEqual(row.label, "北海道、2回")
        row.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5), "一覧の行を押しても札が開かない")
        XCTAssertTrue(waitForLabel(summary, "行った2回"), "一覧の行を押しただけで回数が変わった: \(summary.label)")
    }

    /// 要素の読み上げの名前が `text` になるまで待つ（帯の数は押したあとに描き直される）。
    ///
    /// 2026-11-13 判断（値取り・待ち時間は変えない）: run 1203 で「一覧の長押しで帯が出ない／回数が変わった: 北海道、2 回」と落ちた。
    /// 3 秒の待ちの中で読めたのは 1 回（探すのに 2.2 秒）で、その値はログに残らず、直後に読み直した値は正しかった。
    /// 原因（アプリの描き直しが遅いのか・読んだ値が古いのか）を決めるため、0.3 秒ごとに読み、読み始めの時刻・
    /// 読むのにかかった秒・在るか・値を `[labelWait]` で記録する（ログの行と XCTest の活動の両方）
    /// `contains` が true なら、名前に `text` が含まれれば合う（3つの値をまとめて読む札の一部だけを見るとき）
    private func waitForLabel(_ element: XCUIElement, _ text: String, timeout: TimeInterval = 3,
                              contains: Bool = false) -> Bool {
        let start = Date()
        var reads: [String] = []
        var matched = false
        while true {
            let readStart = Date().timeIntervalSince(start)
            // 無い要素の `label` を読むと試験が落ちるので、先に在るかを見る
            let exists = element.exists
            let label = exists ? element.label : "-"
            let took = Date().timeIntervalSince(start) - readStart
            reads.append(String(format: "t=%.2f took=%.2f exists=%@ got=%@", readStart, took, exists ? "1" : "0", label))
            if exists, contains ? label.contains(text) : label == text { matched = true; break }
            if Date().timeIntervalSince(start) >= timeout { break }
            Thread.sleep(forTimeInterval: 0.3)
        }
        let line = "[labelWait] want=\(text) ok=\(matched) timeout=\(timeout) reads=\(reads.count): "
            + reads.joined(separator: " | ")
        print(line)
        XCTContext.runActivity(named: line) { _ in }
        return matched
    }

    /// マイページで旅の記録の一行を押し、旅の記録の画面を開く。開けなければ false
    private func openTravelRecord(_ app: XCUIApplication) -> Bool {
        let summary = app.descendants(matching: .any)["profile.travelSummary"].firstMatch
        guard summary.waitForExistence(timeout: 20) else { return false }
        var swipes = 0
        while !summary.isHittable, swipes < 3 {
            app.swipeUp()
            swipes += 1
        }
        guard summary.isHittable else { return false }
        // 写真を読み終えるまでは押せない。数がそろう（「読み込み中」が消える）のを待ってから押す
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "NOT (label CONTAINS %@)", "読み込み中"), object: summary)
        guard XCTWaiter().wait(for: [ready], timeout: 20) == .completed else { return false }
        summary.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        return app.navigationBars["旅の記録"].firstMatch.waitForExistence(timeout: 10)
    }

    // MARK: - 旅のトランク（2026-10-17・モック「旅のトランク」）

    /// 旅のトランクの見本で起動する（`-JPPreviewTrunk`・Debug のみ。サーバーには何も送らない）
    private func launchTrunk(_ extra: [String], userId: String = ScreenshotTests.previewUserId) -> XCUIApplication {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", userId]
        app.launchArguments += ["-foundingGift.done.\(userId)", "YES"]
        app.launchArguments += extra
        let launched = Date()
        app.launch()
        agreeToTerms(app, since: launched)
        return app
    }

    /// 規約の同意を押し、**同意の画面が消えるまで**確かめる（2026-10-22 run 686: 部屋の試験で、落ちた時の画面の木が
    /// 同意の画面のままだった。30 秒で出なかった・押しても消えなかった、のどちらでも黙って先へ進み、20 秒後に
    /// 「キャンピングカーの画面が開かない」と別の所で落ちていた・とおまわり号は 2026-11-23 に消した）。何秒で出て何回押したかを注記に残す
    private func agreeToTerms(_ app: XCUIApplication, since launched: Date = Date(), timeout: TimeInterval = 60) {
        let agree = app.buttons["legal.agree"]
        guard agree.waitForExistence(timeout: timeout) else {
            note(app, "規約の同意", "起動から \(Int(Date().timeIntervalSince(launched))) 秒で同意の画面が出ない")
            return
        }
        let shown = Date().timeIntervalSince(launched)
        var taps = 0
        while agree.exists, taps < 3 {
            if agree.isHittable { agree.tap() } else { agree.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            taps += 1
            let gone = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: agree)], timeout: 5)
            if gone == .completed { break }
        }
        if agree.exists || taps > 1 || shown > 20 {
            note(app, "規約の同意", "同意の画面が出るまで \(String(format: "%.1f", shown)) 秒・押した回数 \(taps)・まだ出ている \(agree.exists)")
        }
        XCTAssertFalse(agree.exists, "規約の同意を押しても同意の画面が消えない（押した回数 \(taps)）")
    }

    /// 道をたどれなかった時の手がかり（画面の絵と画面の木）を残す
    private func note(_ app: XCUIApplication, _ title: String, _ text: String) {
        print("UINOTE \(title): \(text)")
        let line = XCTAttachment(string: text + "\n\n" + app.debugDescription)
        line.name = "注記（\(title)）"
        line.lifetime = .keepAlways
        add(line)
        shoot(app, "注記（\(title)）の画面")
    }

    /// ホーム → 見出しの ≡ → 「旅の楽しみ」の「旅のトランク」の行。開けたら true。
    /// 2026-12-11（札 #875 の3）: 入口をマイページの荷札からメニューへ移した。ログイン中のマイページは上の帯を出さないので、ホームの ≡ から
    private func openTrunk(_ app: XCUIApplication) -> Bool {
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return false }
        tabBar.buttons.element(boundBy: 0).tap()
        let menu = app.buttons["header.menu"].firstMatch
        guard menu.waitForExistence(timeout: 10) else { return false }
        menu.tap()
        let row = app.buttons["menu.trunk"].firstMatch
        guard row.waitForExistence(timeout: 10) else { return false }
        scrollTo(row, in: app)
        guard row.isHittable else { return false }
        row.tap()
        return app.descendants(matching: .any)["trunk.spin"].firstMatch.waitForExistence(timeout: 15)
    }

    /// マイページの「本棚」の札を選ぶ。選べたら true。
    ///
    /// 2026-10-21（PR #354 の Mac・録画で確認）: マイページは開いた直後に見出し（カバー・名前・数）が後から読み込まれて
    /// 下へ伸び、タブの列が 150pt ほど動く。動いている最中に押すと空振りし、「本棚」が選ばれないまま
    /// 「旅のトランク」の行を待って落ちていた（`testCapturesTrunkOpen` の「旅のトランクを開けない」）。
    /// **位置が止まってから押し、選ばれたかを確かめ、選ばれなければ押し直す**（3回まで）
    private func selectTripsTab(_ app: XCUIApplication) -> Bool {
        let tripsTab = app.buttons["profile.tab.trips"].firstMatch
        guard tripsTab.waitForExistence(timeout: 15) else { return false }
        for _ in 0..<3 {
            // 位置が 1 秒止まるまで待つ（見出しの読み込みで動く間は押さない・最長 10 秒）
            var last = tripsTab.frame
            for _ in 0..<10 {
                Thread.sleep(forTimeInterval: 1)
                let now = tripsTab.frame
                if now == last { break }
                last = now
            }
            var pushes = 0
            while !tripsTab.isHittable, pushes < 4 {
                app.swipeUp()
                Thread.sleep(forTimeInterval: 1)
                pushes += 1
            }
            guard tripsTab.isHittable else { return false }
            tripsTab.tap()
            let selected = NSPredicate(format: "selected == true")
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: selected, object: tripsTab)], timeout: 3) == .completed {
                return true
            }
        }
        return false
    }

    // MARK: - 旅の記録の本棚（札 #714）

    /// **旅が無いとき**（`-JPPreviewTripShelf empty`）: 頭の旅行プランと、空の棚の点線の1冊、旅が無いときの1行と入口
    /// （2026-12-08 写真集の棚）
    func testCapturesTripShelfEmpty() {
        let app = launchTrunk(["-JPPreviewTripShelf", "empty"])
        guard openTripShelf(app) else { return XCTFail("本棚を開けない") }
        let start = app.buttons["trips.emptyStart"].firstMatch
        guard start.waitForExistence(timeout: 15) else { return XCTFail("旅が無いのに「まだ旅はありません」の次の一手が無い") }
        XCTAssertFalse(app.descendants(matching: .any)["trips.book"].firstMatch.exists, "旅が無いのに背表紙がある")
        XCTAssertTrue(app.staticTexts["同じ旅で撮った写真を2枚以上載せると、旅の記録が一冊できます"].firstMatch.exists,
                      "旅が無いときの1行が無い")
        assertShelfHeader(app)
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "34a-写真集の棚（空）")
    }

    /// **旅が増えたとき**（`-JPPreviewTripShelf many`・3年で14冊）: 年ごとの段と写真集の背。入りきらない分は下の段へ。説明の文は出さない
    func testCapturesTripShelfMany() {
        // `-JPPreviewLayoutProbe`: 日めくりの指の記録を `trips.flip.probe` に出す（2回外した後の事実取り・`DayFlipProbeLog`）
        let app = launchTrunk(["-JPPreviewTripShelf", "many", "-JPPreviewLayoutProbe", "YES"])
        guard openTripShelf(app) else { return XCTFail("本棚を開けない") }
        let spine = app.descendants(matching: .any)["trips.book"].firstMatch
        guard spine.waitForExistence(timeout: 20) else { return XCTFail("旅が増えたのに背表紙が無い") }
        XCTAssertFalse(app.staticTexts["同じ旅で撮った写真を2枚以上載せると、旅の記録が一冊できます"].firstMatch.exists,
                       "旅があるのに説明の1行が出ている")
        // 本のある自分の棚の下には、2枚以上で一冊になる注記（2026-12-10 owner）
        XCTAssertTrue(app.staticTexts["trips.footnote"].firstMatch.exists, "本のある棚の下に、2枚以上で一冊になる注記が無い")
        assertShelfHeader(app)
        // 背表紙の当たり: 高さと幅は 44pt 以上（写真集の背は 40〜54・押せる幅は背の幅＋間 4）、隣の背の当たりと重ならない
        XCTAssertGreaterThanOrEqual(spine.frame.height, 44, "背表紙の押せる高さが 44pt 未満")
        XCTAssertGreaterThanOrEqual(spine.frame.width, 44 - 0.01, "背表紙の押せる幅が 44pt 未満")
        let spines = app.descendants(matching: .any).matching(identifier: "trips.book")
        if spines.count > 1 {
            let first = spines.element(boundBy: 0).frame, second = spines.element(boundBy: 1).frame
            if abs(first.maxY - second.maxY) < 1 {
                XCTAssertLessThanOrEqual(first.maxX, second.minX + 0.5, "隣の背表紙の当たりが重なっている（\(first) と \(second)）")
            }
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "34b-写真集の棚（たくさん）")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "34c-写真集の棚（下の年の段）")
    }

    /// **ふつう**（見本の利用者の旅のまま）: 背いっぱいの代表の写真、ウォルナットの棚（2026-12-08 写真集の棚・2026-12-10 木の棚）。
    /// 背の写真は表紙を読んでから重なるので、読み終えるまで待って撮る
    func testCapturesPhotobookShelf() {
        let app = launchTrunk([])
        guard openTripShelf(app) else { return XCTFail("本棚を開けない") }
        let spine = app.descendants(matching: .any)["trips.book"].firstMatch
        guard spine.waitForExistence(timeout: 20) else { return XCTFail("背表紙が無い") }
        var pushes = 0
        while !spine.isHittable, pushes < 3 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        XCTAssertGreaterThanOrEqual(spine.frame.width, 44 - 0.01, "背表紙の押せる幅が 44pt 未満")
        XCTAssertTrue(spine.label.hasPrefix("旅、"), "背表紙の読み上げが「旅、」で始まらない: \(spine.label)")
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "34f-写真集の棚（ふつう）")
    }

    /// **たくさん（80冊・画面の外まで）でも、見えている段だけ組み、背の絵の控えは上限で止まる**（2026-12-09・Mac run 2222）。
    /// `-JPPreviewPullProbe` のときだけ画面の根に出る見えない要素 `trips.slide.probe` の値（alive・arts）で見る:
    /// - 開いた直後（送る前）: 組まれている背が、見えている背と、その前後の3段（21冊）まで。全冊の半分未満（Mac run 2224 で
    ///   見えている 10 冊に 25 冊。送るにつれて増えて減り、見えている所の前後だけ組まれていた）
    /// - 送ったあと: 控えに持つ背の絵が上限（60冊）を超えない。`LazyVStack` は一度組んだ背を画面から出ても持ち続けうるので、
    ///   送ったあとの「組まれている数」は見えている数の上限にしない（数は記録だけ）
    func testPhotobookShelfBuildsOnlyVisibleRows() {
        let app = launchTrunk(["-JPPreviewTripShelf", "lots", "-JPPreviewPullProbe", "YES"])
        guard openTripShelf(app) else { return XCTFail("本棚を開けない") }
        let spines = app.descendants(matching: .any).matching(identifier: "trips.book")
        guard spines.firstMatch.waitForExistence(timeout: 20) else { return XCTFail("背表紙が無い") }
        func number(_ key: String) -> Int? {
            let line = shelfProbeLine(app)
            return line.split(separator: ";").first { $0.hasPrefix("\(key)=") }.flatMap { Int($0.dropFirst(key.count + 1)) }
        }
        func visible() -> Int {
            let screen = app.windows.firstMatch.frame
            return spines.allElementsBoundByIndex.filter { $0.frame.intersects(screen) && $0.frame.height > 1 }.count
        }
        let total = 80, artLimit = 60
        // 本棚が出てから2秒の主の糸の塞がり（Mac run 2236 で、押さえの時計が 0.4〜0.9 秒遅れた）
        Thread.sleep(forTimeInterval: 2)
        print("measured shelfStall stall=\(number("stall").map(String.init) ?? "-")ms")
        // 開いた直後: 見えている背に、前後の3段（1段は 7冊ほど）
        Thread.sleep(forTimeInterval: 2)
        let first = number("alive"), shown = visible()
        print("measured shelfBuild start alive=\(first.map(String.init) ?? "-") visible=\(shown)")
        guard let first else { return XCTFail("組まれている背の数が出ていない（trips.slide.probe）") }
        XCTAssertLessThanOrEqual(first, shown + 21, "開いた直後に、見えている \(shown) 冊に対して \(first) 冊を組んでいる")
        XCTAssertLessThan(first, total / 2, "開いた直後に、見えない段まで組んでいる（\(first) / \(total) 冊）")
        shoot(app, "34h-写真集の棚（たくさん・見えている段だけ組む）")
        // 送ったあと: 背の絵の控えは上限で止まる（組まれている数は記録だけ）
        for step in 1...10 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            let arts = number("arts") ?? 0
            print("measured shelfBuild step=\(step) alive=\(number("alive").map(String.init) ?? "-") arts=\(arts) visible=\(visible())")
            XCTAssertLessThanOrEqual(arts, artLimit, "背の絵の控えが上限 \(artLimit) を超えた（\(arts)）")
        }
    }

    /// **本棚が出た直後の主の糸の塞がりを、作りごとに分けて測る**（2026-12-09・Mac run 2239。合否は付けない・値をログに出す）。
    /// ふつう、描き置き（`drawingGroup`）を外した形、背の絵を読まない形で、同じ見本（`many`）を開き、2秒の塞がり（stall）と
    /// 一冊を作る ms（books）を比べる。
    /// 2026-12-10（札 #857）: 木目の絵を作った ms と、メインで作ったか（wood）、2秒のあいだの塞がりと背の絵が届いた時刻（trail）も出す
    func testPhotobookShelfStallBreakdown() {
        for mode in ["normal", "nogroup", "noart"] {
            var args = ["-JPPreviewTripShelf", "many", "-JPPreviewPullProbe", "YES"]
            if mode != "normal" { args += ["-JPPreviewShelfCost", mode] }
            let app = launchTrunk(args)
            guard openTripShelf(app) else { XCTFail("本棚を開けない（\(mode)）"); continue }
            _ = app.descendants(matching: .any)["trips.book"].firstMatch.waitForExistence(timeout: 20)
            Thread.sleep(forTimeInterval: 2.5)
            let line = shelfProbeLine(app)
            func field(_ key: String) -> String {
                line.split(separator: ";").first { $0.hasPrefix("\(key)=") }.map { String($0.dropFirst(key.count + 1)) } ?? "?"
            }
            print("measured shelfStallBreakdown mode=\(mode) stall=\(field("stall"))ms books=\(field("books"))ms alive=\(field("alive"))"
                  + " wood=\(field("wood")) trail=\(field("trail"))")
            app.terminate()
        }
    }

    /// **開いたあと**（`-JPPreviewTripShelf spread`）: 離すと表紙が手前に大きくなり、最初の見開き（左に代表の写真、右の紙の頁に
    /// 日付・旅の名前・枚数・日数・小さな写真2枚）に替わる。見本では見開きで止めて撮る（一冊の頁へ移らない）
    func testCapturesPhotobookSpread() {
        let app = launchTrunk(["-JPPreviewTripShelf", "spread"])
        guard openTripShelf(app) else { return XCTFail("本棚を開けない") }
        let spine = app.descendants(matching: .any)["trips.book"].firstMatch
        guard spine.waitForExistence(timeout: 20) else { return XCTFail("背表紙が無い") }
        var pushes = 0
        while !spine.isHittable, pushes < 3 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard spine.isHittable else { return XCTFail("背表紙を押せない") }
        // 背の写真を読み終えてから押す（見開きは押した瞬間に控えに在る絵で描く）
        Thread.sleep(forTimeInterval: 3)
        spine.tap()
        // 表紙 0.2 秒 → 見開き 0.2 秒。替わり切ってから撮る
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(app.buttons["trips.share"].firstMatch.exists, "見本で見開きに止まらず一冊の頁へ移った")
        shoot(app, "34g-写真集の棚（開いたあと・最初の見開き）")
    }

    /// **これからの旅行プランの白い背表紙**（2026-12-23）: 見本のプラン（30日後）が白い布の背で並び、押すと見開きで止まる。
    /// 「棚に戻る」で閉じ、「旅行プランを開く」で日程の画面へ
    func testCapturesTripPlanSpines() {
        let app = launchTrunk(["-JPPreviewTripShelf", "many", "-JPTripPlanFixture", "YES"])
        guard let spine = planSpine(app) else { return XCTFail("これからの旅の白い背表紙が無い") }
        XCTAssertTrue(spine.label.hasPrefix("これからの旅、"), "白い背表紙の読み上げ: \(spine.label)")
        XCTAssertGreaterThanOrEqual(spine.frame.width, 44 - 0.01, "白い背表紙の押せる幅が 44pt 未満")
        shoot(app, "34h-これからの旅の白い背表紙")
        spine.tap()
        let open = app.buttons["trips.planBook.open"].firstMatch
        guard open.waitForExistence(timeout: 5) else { return XCTFail("押しても見開きが開かない") }
        waitUntilStill(open)
        shoot(app, "34i-白い本を開いたところ")
        app.buttons["trips.planBook.close"].firstMatch.tap()
        XCTAssertTrue(open.waitForNonExistence(timeout: 5), "「棚に戻る」で閉じない")
        spine.tap()
        guard open.waitForExistence(timeout: 5) else { return XCTFail("閉じたあと、もう一度開かない") }
        waitUntilStill(open)
        open.tap()
        XCTAssertTrue(open.waitForNonExistence(timeout: 8), "「旅行プランを開く」で日程の画面へ移らない")
    }

    /// **旅の途中の背表紙**（帯「2日目」）と、本も旅行プランも無いときの点線の背「旅を計画する」（2026-12-23）
    func testCapturesTripPlanSpineDuringTripAndNewTrip() {
        let during = launchTrunk(["-JPPreviewTripShelf", "many", "-JPTripPlanFixture", "YES", "-JPTripPlanFixtureOnTrip", "YES"])
        guard planSpine(during) != nil else { return XCTFail("旅の途中の背表紙が無い") }
        shoot(during, "34j-旅の途中の背表紙")
        during.terminate()

        let none = launchTrunk(["-JPPreviewTripShelf", "empty", "-JPTripPlanFixture", "YES", "-JPTripPlanFixtureNone", "YES"])
        guard openTripShelf(none) else { return XCTFail("本棚を開けない") }
        let newTrip = none.buttons["trips.newTrip"].firstMatch
        guard newTrip.waitForExistence(timeout: 20) else { return XCTFail("点線の背「旅を計画する」が無い") }
        waitUntilStill(newTrip)
        shoot(none, "34k-旅を計画する")
        // 押すと旅行プランの画面（2026-12-30）
        newTrip.tap()
        XCTAssertTrue(none.navigationBars["旅行プラン"].firstMatch.waitForExistence(timeout: 20), "点線の背から旅行プランの画面が開かない")
    }

    /// 本棚を開き、白い背表紙が押せる所まで送る
    private func planSpine(_ app: XCUIApplication) -> XCUIElement? {
        guard openTripShelf(app) else { return nil }
        let spine = app.descendants(matching: .any)["trips.planBook"].firstMatch
        guard spine.waitForExistence(timeout: 20) else { return nil }
        var pushes = 0
        while !spine.isHittable, pushes < 3 {
            app.swipeUp()
            waitUntilStill(spine)
            pushes += 1
        }
        return waitUntilStill(spine, hittable: true) ? spine : nil
    }

    /// **背表紙を押して本が開いたとき**: 開き切った一冊。左へ払って次の日へめくる。「戻る」で棚へ閉じる
    func testCapturesTripBookOpened() {
        // `-JPPreviewPullProbe`: 押した時間・開こうとした本・止めた理由・開く段階（`trips.slide.probe`・Mac run 2228 の3回目の外れの事実取り）
        let app = launchTrunk(["-JPPreviewTripShelf", "many", "-JPPreviewPullProbe", "YES"])
        guard openTripShelf(app) else { return XCTFail("本棚を開けない") }
        let spine = app.descendants(matching: .any)["trips.book"].firstMatch
        guard spine.waitForExistence(timeout: 20) else { return XCTFail("背表紙が無い") }
        var pushes = 0
        while !spine.isHittable, pushes < 3 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard spine.isHittable else { return XCTFail("背表紙を押せない") }
        spine.tap()
        // 開く動きは約 0.4 秒（表紙が大きくなる → 見開き）のあと一冊の頁へ広がる。開き切ってから撮る
        let share = app.buttons["trips.share"].firstMatch
        guard share.waitForExistence(timeout: 15) else { return XCTFail("背表紙を押しても一冊が開かない: \(shelfOpenFacts(app))") }
        print("measured shelfTap \(shelfOpenFacts(app))")
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "34d-旅の一冊（本が開いた）")
        // 表紙を読んでいる所で左へ払うと、1日目の見出しが画面の上へ来る（日がめくれた）
        let day1 = app.descendants(matching: .any)["trips.day.1"].firstMatch
        let before = day1.exists ? day1.frame.minY : nil
        app.swipeLeft()
        Thread.sleep(forTimeInterval: 2)
        // 落ちたときの値: 日めくりの記録（指の始まり・離したとき・めくった先）と、画面にある日の見出し（id と上端）
        func facts() -> String {
            let probe = app.descendants(matching: .any)["trips.flip.probe"].firstMatch
            let heads = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'trips.day.'")).allElementsBoundByIndex
                .map { "\($0.identifier)@\(Int($0.frame.minY))" }
            return "probe=[\(probe.exists ? (probe.value as? String ?? "") : "無し")] 見出し=\(heads)"
        }
        guard day1.waitForExistence(timeout: 5) else { return XCTFail("左へ払っても1日目の見出しが出ない（日がめくれない）\(facts())") }
        let top = app.navigationBars.firstMatch.exists ? app.navigationBars.firstMatch.frame.maxY : 100
        XCTAssertLessThan(day1.frame.minY, top + 120,
                          "左へ払っても1日目の見出しが上へ来ない（前 \(before.map { "\($0)" } ?? "無し")、後 \(day1.frame.minY)）\(facts())")
        shoot(app, "34e-旅の一冊（次の日へめくった）")
        let back = app.navigationBars.buttons.firstMatch
        guard back.waitForExistence(timeout: 5) else { return XCTFail("一冊に戻るボタンが無い") }
        back.tap()
        XCTAssertTrue(spine.waitForExistence(timeout: 10), "「戻る」で棚へ戻らない")
    }

    /// **開いた一冊の状態**（札 #859・2026-12-09 owner 承認「今の一冊を、細部まで磨く」）。見本 `states` の4冊
    /// （長い題・撮影地なし・ふつう・自分だけ）を開いて撮る: 長い題の表紙（2行まで・括弧の前で折る）、送った所（上のバーの題といまの日の表示）、
    /// 終わりの所（前と次の一冊・棚に戻る・一言）、撮影地なし（題は期間・数字の3つ目は日数・たどった場所なし）
    func testCapturesTripBookStates() {
        let app = launchTrunk(["-JPPreviewTripShelf", "states"])
        guard openTripShelf(app) else { return XCTFail("本棚を開けない") }
        // 長い題
        guard openBook(app, titled: "新倉山浅間公園") else { return XCTFail("長い題の一冊を開けない") }
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(app.descendants(matching: .any)["trips.dayPill"].firstMatch.exists, "表紙を読んでいる間に、いまの日の表示が出た")
        shoot(app, "34i-旅の一冊（長い題）")
        // 1日目の見出しを過ぎるまで送ると、上のバーに題、その下にいまの日の表示
        let pill = app.descendants(matching: .any)["trips.dayPill"].firstMatch
        var pushes = 0
        while !pill.exists, pushes < 4 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        XCTAssertTrue(pill.exists, "送っても、いまの日の表示が出ない")
        shoot(app, "34j-旅の一冊（送った所・いまの日の表示）")
        // 終わりの所（前と次の一冊・棚に戻る・一言）
        let back = app.buttons["trips.backToShelf"].firstMatch
        pushes = 0
        while !(back.exists && back.isHittable), pushes < 12 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.8)
            pushes += 1
        }
        guard back.exists, back.isHittable else { return XCTFail("終わりの所の「棚に戻る」が無い") }
        // 「棚に戻る」が下の端に見えただけの所では、終わりの所はまだ画面の下の3割にある（`TripBookReading.endShare`）。送りきって見る
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(pill.exists, "終わりの所で、いまの日の表示を出したまま")
        XCTAssertTrue(app.buttons.matching(identifier: "trips.neighbor").firstMatch.exists, "前と次の一冊が無い")
        shoot(app, "34k-旅の一冊（終わりの所）")
        back.tap()
        let spine = app.descendants(matching: .any)["trips.book"].firstMatch
        XCTAssertTrue(spine.waitForExistence(timeout: 10), "「棚に戻る」で棚へ戻らない")
        Thread.sleep(forTimeInterval: 1.5)
        // 撮影地なし（題は期間）
        guard openBook(app, titled: "2026.11.20") else { return XCTFail("撮影地の無い一冊を開けない") }
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(app.descendants(matching: .any)["trips.route"].firstMatch.exists, "撮影地の無い一冊にたどった場所が出た")
        shoot(app, "34l-旅の一冊（撮影地なし）")
    }

    /// **たどった場所の線を指でなぞる**（2026-12-22・`TripRouteTrace`）。見本 `trace` の一冊（兼六園 → ひがし茶屋街 → 近江町市場 → 内灘海岸）。
    /// 線の上を右へ動かすと場所の名前が替わり、同じ指の動きで日はめくれない。線の外を左へ払えば今までどおり1日目へめくれ、
    /// 線の上から縦に動かした指は今までどおり送るだけで、写真は替わらない
    func testTripBookRouteTrace() {
        let app = launchTrunk(["-JPPreviewTripShelf", "trace", "-JPPreviewLayoutProbe", "YES"])
        guard openTripShelf(app) else { return XCTFail("本棚を開けない") }
        guard openBook(app, titled: "金沢") else { return XCTFail("一冊を開けない") }
        let route = app.descendants(matching: .any)["trips.route"].firstMatch
        let window = app.descendants(matching: .any)["trips.trace.window"].firstMatch
        let day1 = app.descendants(matching: .any)["trips.day.1"].firstMatch
        let probe = app.descendants(matching: .any)["trips.flip.probe"].firstMatch
        func spoken() -> String { route.value as? String ?? "" }
        func facts() -> String { "値=\(spoken()) 図=\(route.frame) 窓=\(window.frame) 記録=[\(probe.value as? String ?? "無し")]" }
        // 窓と線が、上のバーと下の帯の間に収まる所まで送る
        let share = app.buttons["trips.share"].firstMatch
        guard route.waitForExistence(timeout: 15), share.waitForExistence(timeout: 15) else { return XCTFail("たどった場所が無い") }
        for _ in 0..<4 where route.frame.maxY > share.frame.minY {
            app.swipeUp(velocity: .slow)
            waitUntilStill(route)
        }
        guard window.exists, route.isHittable else { return XCTFail("写真の窓か線が無い \(facts())") }
        XCTAssertGreaterThanOrEqual(route.frame.height, 44 - 0.01, "線の帯が 44pt 未満")
        XCTAssertTrue(spoken().contains("兼六園"), "触る前に1か所目の写真が出ていない \(facts())")
        XCTAssertTrue(waitForPredicate(window, "isHittable == true", timeout: 10), "写真の窓を押せない \(facts())")
        shoot(app, "34s-旅の一冊（たどった場所の写真の窓）")

        // 右へなぞると、後の場所へ替わる。日はめくれず、図は動かない
        let before = route.frame
        route.swipeRight(velocity: .slow)
        XCTAssertTrue(pollUntil(timeout: 5, what: "場所の名前が替わる") { !spoken().isEmpty && !spoken().contains("兼六園") },
                      "なぞっても場所の名前が替わらない \(facts())")
        waitUntilStill(route)
        XCTAssertEqual(route.frame.minY, before.minY, accuracy: 1, "なぞったら画面が動いた \(facts())")
        let traced = spoken()
        shoot(app, "34t-旅の一冊（線をなぞったあと）")

        // 線の上から縦に動かした指は送るだけ
        route.swipeUp(velocity: .slow)
        waitUntilStill(route)
        XCTAssertLessThan(route.frame.minY, before.minY - 40, "線の上から縦に送れない \(facts())")
        XCTAssertEqual(spoken(), traced, "縦に動かした指で写真が替わった \(facts())")

        // 線の外（表紙の側）を左へ払えば、1日目へめくれる
        for _ in 0..<4 where !(window.isHittable && window.frame.minY > 160) {
            app.swipeDown(velocity: .slow)
            waitUntilStill(route)
        }
        window.swipeLeft()
        let top = app.navigationBars.firstMatch.exists ? app.navigationBars.firstMatch.frame.maxY : 100
        XCTAssertTrue(pollUntil(timeout: 10, what: "1日目の見出しが上へ来る") { day1.exists && day1.frame.minY < top + 120 },
                      "線の外を左へ払っても日がめくれない 見出し=\(day1.exists ? "\(day1.frame)" : "無し") \(facts())")
        XCTAssertEqual(spoken(), traced, "日をめくる払いで写真が替わった \(facts())")
    }

    /// **その日のことば**（デザインの頁24 案4・札 #942）。自分の一冊の1日目の見出しの下で「下書き」を押す →
    /// 下書き（まだ残していない）→「このまま残す」→ 残した文。端末の AI は見本（`-JPOnDeviceAI sample`・決まった下書き）、
    /// 残す口は端末の中の見本の通信（`-JPPreviewLocalBackend`）。サーバーには何も送らない
    func testCapturesTripBookDayWords() {
        let app = launchTrunk(["-JPPreviewTripShelf", "states", "-JPPreviewLocalBackend", "YES", "-JPOnDeviceAI", "sample"])
        guard openTripShelf(app) else { return XCTFail("本棚を開けない") }
        guard openBook(app, titled: "新倉山浅間公園") else { return XCTFail("一冊を開けない") }
        let draft = app.buttons["trips.dayWords.1.draft"].firstMatch
        var pushes = 0
        while !(draft.exists && draft.isHittable), pushes < 4 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard draft.exists, draft.isHittable else {
            let ids = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'trips.dayWords.'"))
                .allElementsBoundByIndex.map(\.identifier)
            return XCTFail("1日目の「この日のことばを下書き」が無い（ことばの部品: \(ids)）")
        }
        shoot(app, "34p-旅の一冊（その日のことば・何も無い日）")
        draft.tap()
        let keep = app.buttons["trips.dayWords.1.keep"].firstMatch
        guard keep.waitForExistence(timeout: 10) else { return XCTFail("下書きが出ない") }
        Thread.sleep(forTimeInterval: 0.5)
        shoot(app, "34q-旅の一冊（その日のことば・下書き）")
        keep.tap()
        let kept = app.descendants(matching: .any)["trips.dayWords.1.text"].firstMatch
        XCTAssertTrue(kept.waitForExistence(timeout: 10), "「このまま残す」を押しても、残した文が出ない")
        XCTAssertFalse(keep.exists, "残したあとも下書きの札が残っている")
        shoot(app, "34r-旅の一冊（その日のことば・残した文）")
    }

    /// **終わりの所の前と次の一冊で、別の一冊が開く**（2026-12-10・TestFlight 1.4.7 の実機「前の一冊を押しても反応しない」）。
    /// 同じ年の段: 見本 `states`（2026 の短い4冊）の「新倉山浅間公園」を開き、終わりの所の「前の一冊」（金沢）を押す → 題が替わる。
    /// 開いた金沢の終わりの所の「棚に戻る」で棚へ戻る（棚の背が出て、開く段階が idle）。
    /// 2026-12-10（Mac run 2275）: 前は見本 `many` の長い一冊を3回終わりまで送り、1本の時間の上限（5分）を超えた。2本に分け、短い一冊を送る
    func testTripBookNeighborSameYearAndBackToShelf() {
        let app = launchTrunk(["-JPPreviewTripShelf", "states", "-JPPreviewPullProbe", "YES"])
        guard openTripShelf(app) else { return XCTFail("本棚を開けない") }
        let book = TripBookNeighborDriver(app: app, shelf: self)
        guard book.open(titled: "新倉山浅間公園", step: "open-arakurayama") else { return }
        guard book.turn(to: "前の一冊", step: "same-year") else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "34o-旅の一冊（前の一冊を開いた）")
        // 開いた一冊の終わりの所の「棚に戻る」で棚へ
        guard book.scrollToEnd("back") else { return }
        app.buttons["trips.backToShelf"].firstMatch.tap()
        book.expectShelf(step: "back", after: "「棚に戻る」")
    }

    /// **別の年の段の一冊へ**（2026-12-10）: 見本 `many` の 2025 のいちばん新しい「日光」（15枚）を開き、終わりの所の「次の一冊」
    /// （2026 の段の「那覇」）を押す → 別の年の段の一冊が開く。「戻る」で棚へ戻る（棚の背が出て、開く段階が idle）
    func testTripBookNeighborOtherYear() {
        let app = launchTrunk(["-JPPreviewTripShelf", "many", "-JPPreviewPullProbe", "YES"])
        guard openTripShelf(app) else { return XCTFail("本棚を開けない") }
        let book = TripBookNeighborDriver(app: app, shelf: self)
        guard book.open(titled: "日光", step: "open-nikko") else { return }
        guard book.turn(to: "次の一冊", step: "other-year") else { return }
        Thread.sleep(forTimeInterval: 1)
        app.navigationBars.buttons.firstMatch.tap()
        book.expectShelf(step: "nav-back", after: "「戻る」")
    }

    /// 棚で、読み上げの題に `titled` を含む背を押して一冊を開く（数字の段が出るまで待つ）。
    ///
    /// 2026-12-09（Mac run 2247）: 前は題で絞った問い合わせ（`matching(NSPredicate(label CONTAINS))`）の `isHittable` を待ち、
    /// 背は在るのに3回送っても押せると出ず落ちた（34d・Ergo1125 は同じ棚の背を押せている）。並びの背を1つずつ取り、
    /// 題で選んだ背の枠が画面の見えている所（上のバーと下のタブの間）にあれば、枠の真ん中を座標で押す（Ergo1125 と同じ押し方）。
    /// 見えていなければ枠の位置で上か下へ送る。落ちたときに背の題と枠をログに出す。
    /// `opened` を渡すと、数字の段の代わりにそれで開いたかを見る（`TripBookNeighborDriver`）
    fileprivate func openBook(_ app: XCUIApplication, titled: String, opened: (() -> Bool)? = nil) -> Bool {
        let spines = app.descendants(matching: .any).matching(identifier: "trips.book")
        guard spines.firstMatch.waitForExistence(timeout: 20) else { return false }
        let window = app.windows.firstMatch.frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        var facts: [String] = []
        for attempt in 0..<5 {
            let all = spines.allElementsBoundByIndex
            facts = all.map { "\($0.label.prefix(24))@\(Int($0.frame.minX)),\(Int($0.frame.minY)),\(Int($0.frame.width))x\(Int($0.frame.height))" }
            guard let spine = all.first(where: { $0.label.contains(titled) }) else {
                app.swipeUp()
                Thread.sleep(forTimeInterval: 1)
                continue
            }
            let frame = spine.frame
            let mid = frame.minY + frame.height * 0.6
            if frame.width > 0, mid > window.minY + 120, mid < window.maxY - 140 {
                // 背の写真を読み終えてから押す（開く動きは押した瞬間に控えに在る絵で描く）
                Thread.sleep(forTimeInterval: 1.5)
                origin.withOffset(CGVector(dx: frame.midX, dy: mid)).tap()
                if let opened {
                    let deadline = Date().addingTimeInterval(30)
                    while Date() < deadline {
                        if opened() { return true }
                        Thread.sleep(forTimeInterval: 0.5)
                    }
                } else if app.descendants(matching: .any)["trips.stats"].firstMatch.waitForExistence(timeout: 15) {
                    return true
                }
                print("measured openBook titled=\(titled) attempt=\(attempt) 押しても開かない 背=\(facts) \(shelfOpenFacts(app))")
                return false
            }
            if mid >= window.maxY - 140 { app.swipeUp() } else { app.swipeDown() }
            Thread.sleep(forTimeInterval: 1)
        }
        print("measured openBook titled=\(titled) 見えている所に背が来ない 窓=\(window) 背=\(facts)")
        return false
    }

    /// **本棚の背は、押して・ずらして・離して開く**（2026-11-25・人間工学の案 3）。1冊目を押さえ、離さずに隣の背へずらして
    /// 離すと、隣の一冊が開く（押した背ではない）。開いた一冊の題（上の帯）で見分ける
    func testErgo1125ShelfSlideOpensNeighbor() {
        // `-JPPreviewPullProbe`: 押さえの始まり・ずらし始め・離した時刻と、開くと決めたか（`trips.slide.probe`・Mac の回 1798 の事実取り）
        let app = launchTrunk(["-JPPreviewTripShelf", "many", "-JPPreviewPullProbe", "YES"])
        func slideProbe() -> String {
            return shelfProbeLine(app)
        }
        guard openTripShelf(app) else { return XCTFail("本棚を開けない") }
        let spines = app.descendants(matching: .any).matching(identifier: "trips.book")
        guard spines.firstMatch.waitForExistence(timeout: 20) else { return XCTFail("背表紙が無い") }
        var pushes = 0
        while !spines.element(boundBy: 1).isHittable, pushes < 3 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        let first = spines.element(boundBy: 0), second = spines.element(boundBy: 1)
        guard first.isHittable, second.isHittable else { return XCTFail("背表紙を押せない") }
        guard abs(first.frame.maxY - second.frame.maxY) < 1 else { return XCTFail("1冊目と2冊目が同じ段に無い") }
        // 読み上げ「旅、題、年月、枚数」の2つ目が題（開いた一冊の上の帯の題と同じ）
        func title(_ spine: XCUIElement) -> String {
            let parts = spine.label.components(separatedBy: "、")
            return parts.count > 1 ? parts[1] : spine.label
        }
        let firstTitle = title(first), secondTitle = title(second)
        // 長押しのメニュー（表紙だけ見る）が出たら、指を離しても本は開かない（確かめ役の指摘・2026-11-25）
        // main と同じく、動かさずに長押しすると「開く」のメニューが出る（main の回 1825・この枝の回 1831 で出ることを確かめた）
        first.press(forDuration: 1.5)
        let menuOpen = app.buttons["開く"].firstMatch
        XCTAssertTrue(menuOpen.waitForExistence(timeout: 3), "背表紙の長押しで「開く」のメニューが出ない（main では出る）: \(shelfOpenFacts(app))")
        if menuOpen.exists {
            Thread.sleep(forTimeInterval: 0.5)
            XCTAssertFalse(app.buttons["trips.share"].firstMatch.exists, "長押しのメニューを出しただけで本が開いた")
            // メニューの外を押して閉じる（開くは押さない）
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
            Thread.sleep(forTimeInterval: 1)
        }
        print("measured shelfMenu probe=\(slideProbe())")
        print("measured shelfMenu \(shelfOpenFacts(app))")
        XCTAssertFalse(app.buttons["trips.share"].firstMatch.exists, "長押しのメニューを閉じたら本が開いた（probe=\(slideProbe())）")
        guard first.isHittable, second.isHittable else { return XCTFail("メニューを閉じた後に背表紙を押せない") }
        print("measured shelfSlide first=\(first.frame) \(firstTitle) second=\(second.frame) \(secondTitle)")
        // 押さえて（0.4 秒・押さえたとみなす 0.28 秒より長く、長押しのメニューより短い）、隣の背の真ん中へずらして離す
        // 行き先は画面の座標で渡す（Mac の回 1814: 要素の座標どうしだと、ログで始めと終わりが同じ "trips.book" の [0.50, 0.60] に見えた）
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let from = origin.withOffset(CGVector(dx: first.frame.midX, dy: first.frame.minY + first.frame.height * 0.6))
        let to = origin.withOffset(CGVector(dx: second.frame.midX, dy: second.frame.minY + second.frame.height * 0.6))
        print("measured shelfSlide drag from=(\(first.frame.midX), \(first.frame.minY + first.frame.height * 0.6)) to=(\(second.frame.midX), \(second.frame.minY + second.frame.height * 0.6))")
        from.press(forDuration: 0.4, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        let share = app.buttons["trips.share"].firstMatch
        let opened = share.waitForExistence(timeout: 15)
        print("measured shelfSlide probe=\(slideProbe())")
        guard opened else { return XCTFail("押さえてずらして離しても一冊が開かない: \(shelfOpenFacts(app))") }
        if firstTitle != secondTitle {
            let bar = app.navigationBars.firstMatch
            XCTAssertTrue(bar.staticTexts[secondTitle].firstMatch.waitForExistence(timeout: 5)
                          || bar.identifier == secondTitle,
                          "ずらした先（\(secondTitle)）ではない一冊が開いた（押した背 \(firstTitle)）: \(shelfOpenFacts(app))")
            XCTAssertFalse(bar.staticTexts[firstTitle].firstMatch.exists, "押した背（\(firstTitle)）が開いた: \(shelfOpenFacts(app))")
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "Ergo1125-旅の一冊（ずらして隣を開いた）")
    }

    /// 本を開く道の事実取り（`trips.slide.probe`・`-JPPreviewPullProbe YES` のときだけ）を、落ちたときの文にする（Mac run 2226・2228）。
    /// 押さえの始まり（began）、押していた時間（指の時刻の差 pressed）、押さえた背（lifted）、ずらした先（target）、
    /// 開こうとした本（opening）、止めた理由（blocked）、開く段階（stage: shelved → cover → spread → pushed）、開く先に入った本（presented）
    /// 事実取りの1行。**要素が無ければ "-" を返して続ける**（試験を止めない・Mac run 2231 は、要素が消えた所で値を読んで止まった）。
    /// 一致する要素を1度だけ取り、その写しから値を読む（`.exists` と `.value` の間に消えても止まらない）
    fileprivate func shelfProbeLine(_ app: XCUIApplication) -> String {
        let matches = app.descendants(matching: .any).matching(identifier: "trips.slide.probe")
        guard matches.count > 0 else { return "-" }
        let element = matches.element(boundBy: 0)
        guard element.exists else { return "-" }
        return (element.value as? String) ?? "-"
    }

    fileprivate func shelfOpenFacts(_ app: XCUIApplication) -> String {
        let line = shelfProbeLine(app)
        func field(_ key: String) -> String {
            line.split(separator: ";").first { $0.hasPrefix("\(key)=") }.map { String($0.dropFirst(key.count + 1)) } ?? "?"
        }
        return "押さえの始まり=\(field("began"))ms（\(field("beganBy"))） 押していた時間=\(field("pressed"))ms 押さえた背=\(field("lifted"))"
            + " ずらした先=\(field("target")) 動いた量=\(field("travelled"))pt 開くと決めた番号=\(field("opened"))"
            + " 開こうとした本=\(field("opening")) 止めた理由=\(field("blocked"))"
            + " メニューが出た時刻=\(field("menuAt"))ms 一冊を作る=\(field("books"))ms"
            + " 開く段階=\(field("stage")) 開く先=\(field("presented")) 受けた指=\(field("received")) すぐ押し=\(field("tapped"))"
            + " 流れていて受けなかった指=\(field("skipped")) 浮かせるのを止めた=\(field("liftBlocked"))"
            // 長押しのメニューがまだ出ていると、背に指が届かない（ずらす試験はメニューを出して閉じてからずらす）
            + " 長押しのメニュー=\(app.buttons["開く"].exists ? "出ている" : "無い")"
            + " 本棚が出てからの主の糸の塞がり=\(field("stall"))ms（probe=\(line)）"
    }

    /// 本棚を選ぶ（マイページ → 本棚）
    private func openTripShelf(_ app: XCUIApplication) -> Bool {
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return false }
        tabBar.buttons.element(boundBy: 4).tap()
        return selectTripsTab(app)
    }

    /// 本棚の頭の「自分だけに見えます」と旅行プラン（2026-12-31。共同アルバムと旅のスタンプ帳の入口はメニュー）
    private func assertShelfHeader(_ app: XCUIApplication) {
        XCTAssertTrue(app.descendants(matching: .any)["trips.onlyMe"].firstMatch.waitForExistence(timeout: 10), "本棚の頭に「自分だけに見えます」が無い")
        let plans = app.buttons["trips.plans"].firstMatch
        XCTAssertTrue(plans.exists, "本棚の頭に旅行プランの入口が無い")
        // 端数の丸め（run 2156: 43.99999999999994）を許す。ほかの 44pt の見張りと同じ `44 - 0.01`
        XCTAssertGreaterThanOrEqual(plans.frame.height, 44 - 0.01, "旅行プランの入口が 44pt 未満")
    }

    // MARK: - 旅の記録の行を開く・送る（2026-11-23 にとおまわり号の試験を消したときに残した道具・札 #709）

    /// マイページ → 本棚 → 行 `id` を押す。押せたら true
    private func openTripsRow(_ app: XCUIApplication, _ id: String) -> Bool {
        // 同意の画面がまだ（また）出ていたら、ここで押して記録する（run 686 は同意の画面のまま 20 秒待って落ちた）
        if app.buttons["legal.agree"].exists {
            note(app, "規約の同意", "旅の記録を開く時に同意の画面が出ている")
            agreeToTerms(app, timeout: 5)
        }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else {
            note(app, "本棚の行 \(id)", "下の札（タブ）が出ない")
            return false
        }
        tabBar.buttons.element(boundBy: 4).tap()
        let tripsTab = app.buttons["profile.tab.trips"].firstMatch
        guard tripsTab.waitForExistence(timeout: 15) else { return false }
        var pushes = 0
        while !tripsTab.isHittable, pushes < 4 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard tripsTab.isHittable else { return false }
        tripsTab.tap()
        // SwiftUI の NavigationLink は iOS/Xcode の組み合わせによって buttons ではなく
        // otherElements として公開されることがある。識別子を付けた行そのものを型に依存せず探す。
        let row = app.descendants(matching: .any).matching(identifier: id).firstMatch
        // 🔴 旅の記録のタブが「読み込み中」のまま 15 秒を越えることがある（PR #390 の検証 run 728・2026-10-28）。
        // 長めに待ち、出なければタブを押し直してもう一度待つ（`TripsTabWait`・`CriticalFlowTests` と共通）
        let shown = TripsTabWait.waitForRow(row, tripsTab: tripsTab) {
            note(app, "本棚の行 \(id)", "\(Int(TripsTabWait.firstWait)) 秒待っても \(id) が出ない。タブを押し直す")
        }
        guard shown else {
            note(app, "本棚の行 \(id)", "本棚に \(id) が出ない")
            return false
        }
        // 行の上の旅の棚・端末の一冊・旅のトランクの行は、読み終えた順に後から出て行を押し下げる（2026-10-22 run 672・684:
        // 5 回送っても行に届かなかった）。行が画面の下の帯より上で、0.5 秒動かなくなるまで送る（10 回まで）
        let bottom = app.windows.firstMatch.frame.maxY - 100
        pushes = 0
        while pushes < 10 {
            // 🔴 送っている間に、行の上の札（旅の一冊など）が押されて別の画面へ移ることがある（PR #390 の検証 2026-10-28:
            // 大きい文字で「山中湖の旅」の頁に移り、`row.frame` が「見つからない」で落ちた。10/27 run 40520085031 も同じ）。
            // 行が消えて戻るボタンがあれば、戻ってから探し直す（消えたまま frame を読まない）
            if !row.exists {
                let back = app.navigationBars.buttons["BackButton"].firstMatch
                guard back.exists else { break }
                note(app, "本棚の行 \(id)", "送っている間に別の画面へ移った。戻って探し直す")
                back.tap()
                guard row.waitForExistence(timeout: 10) else { break }
                pushes += 1
                continue
            }
            let before = row.frame
            Thread.sleep(forTimeInterval: 0.5)
            guard row.exists else { continue }
            if row.isHittable, row.frame == before, row.frame.maxY < bottom, row.frame.minY > 80 { break }
            if row.frame.minY <= 80 { app.swipeDown() } else if row.frame.maxY >= bottom || !row.isHittable { app.swipeUp() }
            Thread.sleep(forTimeInterval: 0.8)
            pushes += 1
        }
        guard row.exists, row.isHittable else {
            note(app, "本棚の行 \(id)", "\(pushes) 回送っても \(id) を押せない（\(row.exists ? "\(row.frame)" : "行が無い")）")
            return false
        }
        row.tap()
        return true
    }

    /// 押したい行が画面に収まるまで送る
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        let bottom = app.windows.firstMatch.frame.maxY - 60
        var pushes = 0
        while element.exists, element.frame.maxY > bottom || !element.isHittable, pushes < 5 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
    }

    /// 枠どうしが重ならない（片方がもう片方を丸ごと含むのは、札の中の印なので除く）
    private func assertNoOverlap(_ boxes: [(String, CGRect)], _ label: String) {
        for i in boxes.indices {
            for j in boxes.indices where j > i {
                let a = boxes[i].1, b = boxes[j].1
                let x = a.intersection(b)
                guard !x.isNull, x.width > 1, x.height > 1, !a.contains(b), !b.contains(a) else { continue }
                XCTFail("\(label): \(boxes[i].0) と \(boxes[j].0) が重なる（\(a) / \(b)）")
            }
        }
    }

    /// 旅のトランクの入口は ≡ メニューの「旅の楽しみ」（2026-11-12・案 第10章。前は設定の「旅の道具」）。
    /// 古い UI の期待値（mypage.trunk・settings.trunk）を復活させず、現行の入口が操作可能なことを確認する。
    func testCapturesTrunkEntry() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES", "-JPPreviewTrunkCoins", "3"])
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return XCTFail("下の札が出ない") }
        tabBar.buttons.element(boundBy: 4).tap()

        let obsoleteCard = app.buttons["mypage.trunk"].firstMatch
        XCTAssertFalse(obsoleteCard.waitForExistence(timeout: 3), "マイページに削除済みの旅のトランク札が残っている")

        // ≡ は見出し（`AppHeaderItems`・ホーム・探す・地図）にある。ログイン中のマイページは上のバーを出さない
        // （`MyPageView` の `.toolbar(.hidden)`）ので、ホームへ戻ってから押す（Mac run 1162 でマイページの上に ≡ が無く落ちた・
        // `CriticalFlowTests.testSignOutThenSignInReturnsToMyPage` と同じ道）
        tabBar.buttons.element(boundBy: 0).tap()
        let menu = app.buttons["header.menu"].firstMatch
        guard menu.waitForExistence(timeout: 10) else { return XCTFail("見出しにメニューが無い") }
        menu.tap()
        let row = app.buttons["menu.trunk"].firstMatch
        guard row.waitForExistence(timeout: 10) else { return XCTFail("メニューに旅のトランクの行が無い") }
        scrollTo(row, in: app)
        guard row.isHittable else { return XCTFail("メニューの旅のトランクの行に届かない") }
        XCTAssertGreaterThanOrEqual(row.frame.height, 44, "メニューの旅のトランクの行が 44pt 未満")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "90a-メニュー（旅のトランク入口）")
        row.tap()
        guard app.descendants(matching: .any)["trunk.spin"].firstMatch.waitForExistence(timeout: 15) else {
            return XCTFail("メニューの旅のトランクの行を押してもトランクが開かない")
        }
    }

    /// **≡ メニューの置き場**（2026-11-12・デザインの案 第10章「どこに何を置くか」）: 2026-12-21（板 18g）から Pro・旅を計画する・旅を残す・ほか。
    /// タブと重なる行（撮影地マップ・マイページ・保存）は無い。見本（`-JPPreviewTrunk`）ではトランクの行が必ず出るので、
    /// 出なければ落とす。とおまわり号の行は 2026-11-23 に消した（札 #709）ので、無いことも見る
    func testCapturesSiteMenuTools() {
        // 見本の利用者を Pro の人の姿にする（`-JPPreviewPro`）。Pro でない人は Pro の行で案内が開き、Pro の頁には来ない
        let app = launchTrunk(["-JPPreviewTrunk", "YES", "-JPPreviewTrunkCoins", "3", "-JPPreviewPass", "YES",
                               "-JPPreviewPro", "YES"])
        let menu = app.buttons["header.menu"].firstMatch
        guard menu.waitForExistence(timeout: 20) else { return XCTFail("見出しにメニューが無い") }
        menu.tap()
        let plans = app.buttons["menu.tripPlans"].firstMatch
        guard plans.waitForExistence(timeout: 10) else { return XCTFail("メニューに旅行プランの行が無い") }
        for id in ["menu.map", "menu.saved"] {
            XCTAssertFalse(app.buttons[id].firstMatch.exists, "タブと重なる \(id) が残っている")
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "102m-メニュー（Pro と旅を計画する）")
        let trunk = app.buttons["menu.trunk"].firstMatch
        guard trunk.waitForExistence(timeout: 10) else { return XCTFail("メニューに旅のトランクの行が無い") }
        scrollTo(trunk, in: app)
        XCTAssertFalse(app.buttons["menu.camper"].firstMatch.exists, "消したとおまわり号の行が残っている")
        // 旅のスタンプ帳の行（2026-11-23・札 #712）。2026-12-21（板 18g）: 一番上に Pro、行きたい場所の行も
        for id in ["menu.pro", "menu.wishlist", "menu.tripPlans", "menu.albums", "menu.lightForecast", "menu.pass",
                   "menu.trunk", "menu.stampBook"] {
            let row = app.buttons[id].firstMatch
            XCTAssertTrue(row.exists, "メニューに \(id) が無い")
            if row.exists { XCTAssertGreaterThanOrEqual(row.frame.height, 44, "\(id) が 44pt 未満") }
        }
        // すれちがい帳の行の呼び名は押した先の題と同じ（板 18g）
        XCTAssertTrue(app.buttons["menu.pass"].firstMatch.label.contains("すれちがい帳"), "メニューの呼び名が先の題とずれている")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "102n-メニュー（旅を残す）")
        // 一番上の Pro の行 → Pro の頁（Pro の人だけ。`SiteMenuView.proRow`）
        let pro = app.buttons["menu.pro"].firstMatch
        var pulls = 0
        while pro.exists, !pro.isHittable, pulls < 5 {
            app.swipeDown()
            pulls += 1
        }
        guard pro.isHittable else { return XCTFail("メニューの Pro の行に届かない") }
        pro.tap()
        let manage = app.buttons["proPage.manage"].firstMatch
        guard manage.waitForExistence(timeout: 15) else { return XCTFail("メニューの Pro の行を押しても Pro の頁が開かない") }
        XCTAssertGreaterThanOrEqual(manage.frame.height, 44, "Pro の頁の「App Store で管理」が 44pt 未満")
        XCTAssertTrue(app.buttons["proPage.aiTrips"].firstMatch.waitForExistence(timeout: 10), "Pro の頁に AI の行が無い")
        XCTAssertTrue(app.buttons["proPage.pass"].firstMatch.exists, "Pro の頁に特別な乗車券の行が無い")
        waitUntilStill(manage)
        shoot(app, "102p-Pro の頁（18m）")
        // AI に頼むの行（札 #874 の4）: メニューが閉じてから、上の帯と同じ全画面が開く
        let ask = app.buttons["proPage.ask"].firstMatch
        guard ask.exists, ask.isHittable else { return XCTFail("Pro の頁に「AI に頼む」の行が無い") }
        XCTAssertGreaterThanOrEqual(ask.frame.height, 44, "Pro の頁の「AI に頼む」が 44pt 未満")
        ask.tap()
        let close = app.buttons["ask.close"].firstMatch
        guard close.waitForExistence(timeout: 15) else { return XCTFail("Pro の頁の「AI に頼む」を押しても AI の画面が開かない") }
        close.tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "AI の画面を閉じても元の画面に戻らない")
        XCTAssertFalse(manage.exists, "メニューが閉じずに残っている")
    }

    /// 「サインインの方法」（札 #601・2026-11-23 owner）。設定の「アカウント」の行 → 画面 → 「解除」→ 確かめ → 解除した後。
    /// もう1つの形（Apple で作った人）は、最後の1つなので「解除」が無く、理由が出る。見本の通信（`-JPPreviewSigninMethods`）
    func testCapturesSigninMethods() {
        for shape in ["linked", "last"] {
            // 見本の答えは見本の通信の中だけ（`PreviewSession.signinMethods` は `localBackend` のときだけ値を返す）。
            // 2026-11-23（Mac run 1769）: `-JPPreviewLocalBackend` を渡さず、本物のサーバーに聞いて行が出なかった
            let app = launchTrunk(["-JPPreviewLocalBackend", "YES", "-JPPreviewSigninMethods", shape])
            let tabBar = app.tabBars.firstMatch
            guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return XCTFail("下の札が出ない") }
            tabBar.buttons.element(boundBy: 4).tap()
            let gear = app.buttons["設定"].firstMatch
            guard gear.waitForExistence(timeout: 15) else { return XCTFail("設定の丸が無い") }
            scrollTo(gear, in: app)
            gear.tap()
            let row = app.buttons["settings.signinMethods"].firstMatch
            guard row.waitForExistence(timeout: 10) else { return XCTFail("設定に「サインインの方法」の行が無い（\(shape)）") }
            scrollTo(row, in: app)
            XCTAssertGreaterThanOrEqual(row.frame.height, 44, "「サインインの方法」の行が 44pt 未満")
            if shape == "linked" {
                Thread.sleep(forTimeInterval: 1)
                shoot(app, "102h-設定（アカウントとサインインの方法）")
            }
            row.tap()
            let apple = app.descendants(matching: .any)["signinMethods.row.apple"].firstMatch
            guard apple.waitForExistence(timeout: 10) else { return XCTFail("サインインの方法が開かない（\(shape)）") }
            Thread.sleep(forTimeInterval: 1)
            let remove = app.buttons["signinMethods.remove.apple"].firstMatch
            if shape == "last" {
                XCTAssertFalse(remove.exists, "最後の1つなのに「解除」が出ている")
                XCTAssertTrue(app.descendants(matching: .any)["signinMethods.blocked.apple"].firstMatch.exists,
                              "解除できない理由が出ていない")
                shoot(app, "102j-サインインの方法（解除できない）")
                app.terminate()
                continue
            }
            shoot(app, "102i-サインインの方法")
            guard remove.exists else { return XCTFail("Apple の「解除」が無い") }
            XCTAssertGreaterThanOrEqual(remove.frame.height, 44, "「解除」が 44pt 未満")
            remove.tap()
            let confirm = app.buttons["解除する"].firstMatch
            guard confirm.waitForExistence(timeout: 5) else { return XCTFail("確かめのダイアログが出ない") }
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "102i2-サインインの方法（確かめ）")
            confirm.tap()
            // `waitForExpectations` は、起動の道具が `waitGone` で待ち終えた見張り（legal.agree）も
            // もう一度待とうとして落ちる（run 1772・API violation）。待つのはこの1つだけにする
            XCTAssertTrue(waitGone(app.buttons["signinMethods.remove.apple"].firstMatch, timeout: 10),
                          "解除したのに Apple の「解除」が残っている")
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "102i3-サインインの方法（解除した後）")
            app.terminate()
        }
    }

    /// **パスワードを変える・アカウントの削除**（2026-11-25・owner の実機の画面写真）: 欄の名前の頭（「い」）と、
    /// 節の最後の欄の下の縁が、節の角で欠けていた（`FormRowCornerTests`・`jpForm()`）。2つの画面を撮って目で見る。
    /// 欄の左の端が画面の端 16 にあること（0 に寄っていない・2つの欄で揃う）は数で見る
    func testCapturesChangePasswordAndDeleteAccount() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES"])
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return XCTFail("下の札が出ない") }
        tabBar.buttons.element(boundBy: 4).tap()
        let gear = app.buttons["設定"].firstMatch
        guard gear.waitForExistence(timeout: 15) else { return XCTFail("設定の丸が無い") }
        scrollTo(gear, in: app)
        gear.tap()
        let row = app.buttons["settings.password"].firstMatch
        guard row.waitForExistence(timeout: 10) else { return XCTFail("設定に「パスワードを変える」の行が無い") }
        scrollTo(row, in: app)
        row.tap()
        let current = app.secureTextFields["changePassword.current"].firstMatch
        let updated = app.secureTextFields["changePassword.new"].firstMatch
        guard current.waitForExistence(timeout: 10), updated.exists else { return XCTFail("パスワードを変える画面が開かない") }
        let window = app.windows.firstMatch.frame
        let measured = "measured changePassword current=\(current.frame) new=\(updated.frame) window=\(window)"
        print(measured)
        XCTContext.runActivity(named: measured) { _ in }
        // 欄の箱は画面の端 16、字はその内側 14（`jpFieldBox`）。run 1802 は一覧の余白 20 が足されて 50 だった
        XCTAssertEqual(current.frame.minX - window.minX, 30, accuracy: 1, "欄が画面の端 16 から始まっていない")
        XCTAssertEqual(current.frame.minX, updated.frame.minX, accuracy: 1, "2つの欄の左の端が揃わない")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "102k-パスワードを変える")
        goBack(app)
        Thread.sleep(forTimeInterval: 1)

        let delete = app.buttons["settings.deleteAccount"].firstMatch
        guard delete.waitForExistence(timeout: 5) else { return XCTFail("設定にアカウントの削除が無い") }
        var pushes = 0
        while !delete.isHittable || delete.frame.maxY > app.windows.firstMatch.frame.maxY - 60, pushes < 10 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard delete.isHittable else { return XCTFail("アカウントの削除の行に届かない") }
        delete.tap()
        guard app.textFields.firstMatch.waitForExistence(timeout: 10) else { return XCTFail("アカウントの削除の画面が開かない") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "102l-アカウントの削除")
    }

    /// **設定の並び**（2026-10-18 owner「設定の項目多くなってるのでわかりやすいように整理して」）: いちばん上・
    /// 2026-12-10（案 A）: 頭のアカウントの札・プライバシー（すれちがい乗車券）・最後の危ない操作・下の画面（データとストレージ・トランクを見せる）。
    /// 2026-11-12: 旅の道具は ≡ メニューへ（`testCapturesSiteMenuTools`）。押せる行が 44pt 未満なら落とす
    func testCapturesSettingsOutline() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES", "-JPPreviewTrunkCoins", "3"])
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return XCTFail("下の札が出ない") }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 15) else { return }
        let gear = app.buttons["設定"].firstMatch
        guard gear.waitForExistence(timeout: 5) else { return XCTFail("設定の丸が無い") }
        scrollTo(gear, in: app)
        gear.tap()
        let push = app.descendants(matching: .any)["settings.push"].firstMatch
        guard push.waitForExistence(timeout: 10) else { return XCTFail("設定が開かない") }
        // 2026-12-10 判断（案 A）: アカウント（自分の行・パスワード）がいちばん上、その下に通知、Pro。数は文で残す
        let me = app.descendants(matching: .any)["settings.me"].firstMatch
        let password = app.buttons["settings.password"].firstMatch
        let proRow = app.buttons["settings.pro"].firstMatch
        let order = "measured settingsTop me=\(me.exists ? String(describing: me.frame) : "-")"
            + " password=\(password.exists ? String(describing: password.frame) : "-") push=\(push.frame)"
            + " pro=\(proRow.exists ? String(describing: proRow.frame) : "-")"
        print(order)
        XCTContext.runActivity(named: order) { _ in }
        XCTAssertTrue(me.exists, "設定のいちばん上に自分の行が無い")
        XCTAssertTrue(password.exists, "設定のいちばん上にパスワードの行が無い")
        if me.exists, password.exists {
            XCTAssertLessThan(me.frame.minY, password.frame.minY, "自分の行がパスワードより下にある")
            XCTAssertLessThan(password.frame.minY, push.frame.minY, "パスワードが通知の入切より下にある")
            XCTAssertGreaterThanOrEqual(password.frame.height, 44, "パスワードの行が 44pt 未満")
        }
        if proRow.exists {
            XCTAssertLessThan(push.frame.minY, proRow.frame.minY, "通知の入切が Pro の節より下にある")
        }
        // 2026-11-12（案 第10章）: 「旅の道具」の節は ≡ メニューへ移した。設定に残っていないこと
        for id in ["settings.trunk", "settings.camper", "settings.passBook", "settings.albums", "settings.plans"] {
            XCTAssertFalse(app.buttons[id].firstMatch.exists, "設定に \(id) が残っている（≡ へ移した）")
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "102-設定（いちばん上）")

        // すれちがい乗車券の入り切りは「プライバシー」（2026-12-10 案 A）
        let pass = app.buttons["settings.pass"].firstMatch
        guard pass.waitForExistence(timeout: 5) else { return XCTFail("設定にすれちがい乗車券の行が無い") }
        scrollTo(pass, in: app)
        XCTAssertGreaterThanOrEqual(pass.frame.height, 44, "settings.pass が 44pt 未満")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "102a-設定（見せる相手とプライバシー）")

        // プライバシー: 「Google などの検索に出さない」（2026-11-11 owner 承認・#526。2026-12-10 に呼び名を縮めた）。
        // 自分のプロフィールが読めているときだけ出る行なので、出なければ撮らずに先へ（撮れないのを失敗にしない）
        let searchHidden = app.descendants(matching: .any)["settings.searchHidden"].firstMatch
        if searchHidden.waitForExistence(timeout: 5) {
            scrollTo(searchHidden, in: app)
            // 押せる範囲（行全体の入切）で見る。字の高さでは見ない（2026-12-10）
            let area = measureToggleRow(app, id: "settings.searchHidden", title: "Google などの検索に出さない", tag: "searchHidden")
            XCTAssertGreaterThanOrEqual(area.height, 44, "検索に出さないの入切が 44pt 未満")
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "102g-設定（プライバシーと旅と写真）")
        }

        // 最後の危ない操作（ログアウト・アカウントの削除は別々の札）
        let delete = app.buttons["settings.deleteAccount"].firstMatch
        guard delete.waitForExistence(timeout: 5) else { return XCTFail("設定にアカウントの削除が無い") }
        var pushes = 0
        while !delete.isHittable || delete.frame.maxY > app.windows.firstMatch.frame.maxY - 60, pushes < 10 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        for id in ["settings.logout", "settings.deleteAccount", "settings.storage", "settings.whatsNew"] {
            let row = app.buttons[id].firstMatch
            if row.exists { XCTAssertGreaterThanOrEqual(row.frame.height, 44, "\(id) が 44pt 未満") }
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "102b-設定（ヘルプと危ない操作）")

        // 下の画面: データとストレージ。**押せないときは黙って飛ばさず落とす**
        let storage = app.buttons["settings.storage"].firstMatch
        guard storage.waitForExistence(timeout: 5) else { return XCTFail("設定にデータとストレージの行が無い") }
        var down = 0
        while !storage.isHittable, down < 6 {
            app.swipeDown()
            Thread.sleep(forTimeInterval: 1)
            down += 1
        }
        guard storage.isHittable else { return XCTFail("データとストレージの行に届かない") }
        storage.tap()
        let clear = app.buttons["settings.clearCache"].firstMatch
        guard clear.waitForExistence(timeout: 5) else { return XCTFail("データとストレージに「一時保存した写真を消す」が無い") }
        XCTAssertGreaterThanOrEqual(clear.frame.height, 44, "「一時保存した写真を消す」が 44pt 未満")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "102c-設定（データとストレージ）")
        // 2026-12-10: 消したら「消しました」になり押せなくなる（消えたことがその場で分かる）
        clear.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(clear.isEnabled, "消したあとも「一時保存した写真を消す」が押せる")
        shoot(app, "102c2-設定（データとストレージ・消したあと）")
        goBack(app)
        Thread.sleep(forTimeInterval: 1)

        // 下の画面: トランクを見せる。見本（`-JPPreviewTrunk`）はサーバーが対応している形なので必ず出る——出なければ落とす
        let show = app.buttons["settings.trunkPrivacy"].firstMatch
        guard show.waitForExistence(timeout: 5) else { return XCTFail("設定に「トランクを見せる」の行が無い") }
        var up = 0
        while !show.isHittable, up < 6 {
            app.swipeDown()
            Thread.sleep(forTimeInterval: 1)
            up += 1
        }
        guard show.isHittable else { return XCTFail("「トランクを見せる」の行に届かない") }
        show.tap()
        guard app.descendants(matching: .any)["settings.showTrunk"].firstMatch.waitForExistence(timeout: 5) else {
            return XCTFail("「トランクを見せる」の画面に入切が無い")
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "102d-設定（トランクを見せる）")
        goBack(app)
        Thread.sleep(forTimeInterval: 1)

        // ヘルプのいちばん上の「使い方」（2026-11-12 札 #517）。行は必ずある——無ければ落とす。
        // 押すとアプリの中の Safari で /help が開く。開いた窓は撮るだけ（試験の機械から本番のサイトが読めるとは限らない）
        let help = app.buttons["settings.help"].firstMatch
        guard help.waitForExistence(timeout: 5) else { return XCTFail("設定に「使い方」の行が無い") }
        var toHelp = 0
        while !help.isHittable || help.frame.maxY > app.windows.firstMatch.frame.maxY - 60, toHelp < 10 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            toHelp += 1
        }
        guard help.isHittable else { return XCTFail("「使い方」の行に届かない") }
        XCTAssertGreaterThanOrEqual(help.frame.height, 44, "「使い方」の行が 44pt 未満")
        let whatsNew = app.buttons["settings.whatsNew"].firstMatch
        if whatsNew.exists { XCTAssertLessThan(help.frame.minY, whatsNew.frame.minY, "「使い方」がヘルプのいちばん上に無い") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "102h-設定（使い方）")
        help.tap()
        Thread.sleep(forTimeInterval: 4)
        shoot(app, "102i-使い方（アプリの中の Safari）")
    }

    /// **設定の一覧の姿**（2026-12-10 判断・案 A）: Pro の人（サポーター）・Pro でない人・大きな文字・英語の表示。
    /// どれも頭に「アカウント」の札（自分の行・パスワード）。Pro でない人はサポーター証と圏外で開ける旅が出ないだけで、
    /// 出ない行は節の最後なので、ほかの行の並びは変わらない。行が無ければ落とす。押せる行が 44pt 未満なら落とす
    func testCapturesSettingsListVariants() {
        let ja = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        let cases: [(name: String, extra: [String], pro: Bool)] = [
            ("102m-設定（Pro の人）", ja + ["-JPPreviewPro", "YES", "-JPPreviewSupporter", "7"], true),
            ("102n-設定（Pro でない人）", ja, false),
            ("102o-設定（大きな文字）", ja + Self.largeText + ["-JPPreviewPro", "YES", "-JPPreviewSupporter", "7"], true),
            ("102p-設定（英語）", ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-JPPreviewPro", "YES",
                                 "-JPPreviewSupporter", "7"], true),
        ]
        for item in cases {
            let app = XCUIApplication.jp()
            app.launchArguments += ["-legal.consent.version", "0"]
            app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
            app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
            app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
            app.launchArguments += item.extra
            let launched = Date()
            app.launch()
            agreeToTerms(app, since: launched)
            let tabBar = app.tabBars.firstMatch
            guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return XCTFail("\(item.name): 下の札が出ない") }
            tabBar.buttons.element(boundBy: 4).tap()
            guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 15) else {
                return XCTFail("\(item.name): マイページが開かない")
            }
            let gear = app.buttons.matching(NSPredicate(format: "label == '設定' OR label == 'Settings'")).firstMatch
            guard gear.waitForExistence(timeout: 5) else { return XCTFail("\(item.name): 設定の丸が無い") }
            scrollTo(gear, in: app)
            gear.tap()
            let me = app.descendants(matching: .any)["settings.me"].firstMatch
            let password = app.buttons["settings.password"].firstMatch
            guard me.waitForExistence(timeout: 10), password.waitForExistence(timeout: 5) else {
                return XCTFail("\(item.name): 設定の頭のアカウントの札が無い")
            }
            XCTAssertLessThan(me.frame.minY, password.frame.minY, "\(item.name): 自分の行がパスワードより下")
            XCTAssertGreaterThanOrEqual(password.frame.height, 44, "\(item.name): パスワードの行が 44pt 未満")
            Thread.sleep(forTimeInterval: 2)
            shoot(app, item.name)
            // 下へ送りながら撮る（節が全部写るまで・最大4枚）
            let delete = app.buttons["settings.deleteAccount"].firstMatch
            for page in 1...4 {
                app.swipeUp()
                Thread.sleep(forTimeInterval: 1)
                shoot(app, item.name + "（\(page)）")
                if delete.exists, delete.isHittable,
                   delete.frame.maxY < app.windows.firstMatch.frame.maxY - 40 { break }
            }
            // Pro でない人には、サポーター証と圏外で開ける旅が出ない（出し分けのある行は節の最後）
            if !item.pro {
                XCTAssertFalse(app.buttons["settings.supporterCard"].firstMatch.exists, "Pro でない人にサポーター証の行が出た")
            }
            for id in ["settings.closeFriends", "settings.blocked", "settings.pass", "settings.compositionCatalog",
                       "settings.storage", "settings.help", "settings.legal", "settings.logout"] {
                let row = app.buttons[id].firstMatch
                if row.exists { XCTAssertGreaterThanOrEqual(row.frame.height, 44, "\(item.name): \(id) が 44pt 未満") }
            }
            app.terminate()
        }
    }

    /// **設定から開く下の画面**（2026-12-10 判断・案 A）: ブロックした人・親しい友達・行きたい場所の光と天気・圏外で開ける旅。
    /// 行は Pro の見本の利用者なら必ずある——無ければ落とす。開いた先の題と状態（空・読み込み中・一覧）を撮る
    func testCapturesSettingsSubpages() {
        let app = launchTrunk(["-JPPreviewPro", "YES"])
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return XCTFail("下の札が出ない") }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 15) else { return XCTFail("マイページが開かない") }
        let gear = app.buttons["設定"].firstMatch
        guard gear.waitForExistence(timeout: 5) else { return XCTFail("設定の丸が無い") }
        scrollTo(gear, in: app)
        gear.tap()
        guard app.descendants(matching: .any)["settings.push"].firstMatch.waitForExistence(timeout: 10) else {
            return XCTFail("設定が開かない")
        }
        let pages: [(id: String, name: String)] = [
            ("settings.closeFriends", "102q-親しい友達"),
            ("settings.blocked", "102r-ブロックした人"),
            ("settings.lightForecast", "102s-行きたい場所の光と天気"),
            ("settings.compositionCatalog", "102t-構図一覧"),
        ]
        for page in pages {
            let row = app.buttons[page.id].firstMatch
            guard row.waitForExistence(timeout: 5) else { return XCTFail("設定に \(page.id) の行が無い") }
            var swipes = 0
            while !row.isHittable || row.frame.maxY > app.windows.firstMatch.frame.maxY - 80, swipes < 8 {
                app.swipeUp()
                Thread.sleep(forTimeInterval: 1)
                swipes += 1
            }
            guard row.isHittable else { return XCTFail("\(page.id) の行に届かない") }
            XCTAssertGreaterThanOrEqual(row.frame.height, 44, "\(page.id) が 44pt 未満")
            row.tap()
            Thread.sleep(forTimeInterval: 3)
            shoot(app, page.name)
            goBack(app)
            Thread.sleep(forTimeInterval: 1)
        }
    }

    /// **データの出典**（2026-11-19・`LegalLinksView`・`DataSources`）: 設定 → 利用規約とプライバシーポリシー の下の
    /// 「データの出典」に、国土数値情報・総務省のコード・Natural Earth の3行。行は必ずある——無ければ落とす。押せる行が 44pt 未満なら落とす
    func testCapturesSettingsDataSources() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES"])
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return XCTFail("下の札が出ない") }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 15) else { return }
        let gear = app.buttons["設定"].firstMatch
        guard gear.waitForExistence(timeout: 5) else { return XCTFail("設定の丸が無い") }
        scrollTo(gear, in: app)
        gear.tap()
        let legal = app.buttons["settings.legal"].firstMatch
        guard legal.waitForExistence(timeout: 10) else { return XCTFail("設定に「利用規約とプライバシーポリシー」の行が無い") }
        var swipes = 0
        while !legal.isHittable || legal.frame.maxY > app.windows.firstMatch.frame.maxY - 60, swipes < 10 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            swipes += 1
        }
        guard legal.isHittable else { return XCTFail("「利用規約とプライバシーポリシー」の行に届かない") }
        legal.tap()
        for id in ["legal.terms", "legal.privacy", "legal.source.ksj", "legal.license.ksj", "legal.source.soumu",
                   "legal.source.naturalEarth"] {
            let row = app.descendants(matching: .any)[id].firstMatch
            guard row.waitForExistence(timeout: 10) else { return XCTFail("利用規約の画面に \(id) が無い") }
            // 小数の誤差は許す（run 44448033816: CC BY 4.0 の行は minHeight 44 で、測った高さが 43.99999999999994。
            // 画面の位置の引き算の丸めで、44pt 未満の当たりではない）
            XCTAssertGreaterThanOrEqual(row.frame.height, 44 - 0.01, "\(id) が 44pt 未満（\(row.frame.height)）")
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "102k-利用規約とデータの出典")
        let last = app.descendants(matching: .any)["legal.source.naturalEarth"].firstMatch
        if !last.isHittable || last.frame.maxY > app.windows.firstMatch.frame.maxY - 20 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "102l-データの出典（下）")
        }
    }

    /// **お知らせ（ベル）の歯車 → お知らせの入切だけの画面**（2026-11-18 判断・案 B7）。前は設定のいちばん上（Pro の節）が開いた。
    /// 開いた画面に入切があり、Pro の行（設定のいちばん上の画面にだけある）が無いことを確かめる
    func testCapturesNotificationSettingsFromBell() {
        let app = launchTrunk([])
        let bell = app.buttons["header.notifications"].firstMatch
        guard bell.waitForExistence(timeout: 20) else { return XCTFail("見出しのお知らせが無い") }
        bell.tap()
        let gear = app.buttons["notifications.settings"].firstMatch
        guard gear.waitForExistence(timeout: 15) else { return XCTFail("お知らせに歯車が無い") }
        // 歯車の当たりは数だけ残す（run 1461・1464 で高さ 36.0。この枝より前からの形で、label を 44 に広げても 36 のままだった。
        // 原因を確かめてから別に直す）
        let gearLine = "measured notificationsGear frame=\(gear.frame)"
        print(gearLine)
        XCTContext.runActivity(named: gearLine) { _ in }
        gear.tap()
        let push = app.descendants(matching: .any)["settings.push"].firstMatch
        guard push.waitForExistence(timeout: 10) else { return XCTFail("歯車でお知らせの入切が開かない") }
        XCTAssertFalse(app.buttons["settings.pro"].firstMatch.exists, "歯車で設定のいちばん上（Pro の節）が開いた")
        XCTAssertFalse(app.buttons["settings.deleteAccount"].firstMatch.exists, "歯車で設定の全部が開いた")
        // 押せる範囲（行全体の入切）で見る。字の高さでは見ない（2026-12-10）
        let area = measureToggleRow(app, id: "settings.push", title: "プッシュ通知を受け取る", tag: "pushFromBell")
        XCTAssertGreaterThanOrEqual(area.height, 44, "お知らせの入切が 44pt 未満")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "102j-お知らせの設定（ベルの歯車から）")
    }

    /// **旅のトランク**（Pro の見本）: トランク → 手に取って回す → 手持ち（選んだ）→ 作り直し →
    /// 型 → 特別なトランク。出なければ撮らずに抜ける。**出たのに押せる所が 44pt 未満なら落とす**
    func testCapturesTrunk() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES", "-JPPreviewPro", "YES"])
        guard openTrunk(app) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "90-旅のトランク")

        let spin = app.buttons["trunk.spin"].firstMatch
        if spin.isHittable {
            spin.tap()
            let close = app.buttons["trunk.spin.close"].firstMatch
            if close.waitForExistence(timeout: 10) {
                Thread.sleep(forTimeInterval: 3)
                shoot(app, "91-トランクを手に取って回す")
                XCTAssertGreaterThanOrEqual(close.frame.height, 44, "回す画面の × が 44pt 未満")
                close.tap()
                Thread.sleep(forTimeInterval: 1)
            }
        }

        let modelsTile = app.buttons["trunk.models"].firstMatch
        scrollTo(modelsTile, in: app)
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "90a-旅のトランク（下・集める棚と飾る棚）")
        guard openTrunkPocket(app) else { return }
        let cell = app.buttons["trunk.pocket.cell"].firstMatch
        guard cell.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "92-手持ちのラベル")
        cell.tap()
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "92a-手持ちのラベル（選んでいる）")
        // 2026-11-23（札 #706）: Pro の月3回の作り直しはやめた。手持ちの帯は貼る・削除（作れる回数があれば「好きなデザインで作る」）
        for id in ["trunk.pocket.stick", "trunk.pocket.delete"] {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.exists, "\(id) が無い")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "\(id) が 44pt 未満")
        }
        // 回数が残っているラベルは手持ちからも作り直せる（届いた画面と同じ部品・確かめ役の指摘 2026-11-23）
        let pocketReroll = app.buttons["trunk.pocket.reroll"].firstMatch
        XCTAssertTrue(pocketReroll.exists, "手持ちで作り直せない")
        XCTAssertGreaterThanOrEqual(pocketReroll.frame.height, 44, "手持ちの「作り直す」が 44pt 未満")
        if pocketReroll.isHittable {
            pocketReroll.tap()
            Thread.sleep(forTimeInterval: 1)
            XCTAssertEqual(app.buttons.matching(identifier: "trunk.pocket.candidate").count, 2, "手持ちで作り直して候補が増えない")
            shoot(app, "92d-手持ちのラベル（作り直した）")
        }
        XCTAssertFalse(app.buttons["trunk.pocket.custom"].firstMatch.exists, "作れる回数が無いのに「好きなデザインで作る」が出ている")
        // 受け取りのスイッチは手持ちのラベルの画面のいちばん下（2026-12-12 案1 でトランクの画面から移した）
        let receive = app.switches["trunk.receive"].firstMatch
        scrollTo(receive, in: app)
        XCTAssertTrue(receive.exists, "手持ちのラベルに受け取りのスイッチが無い")
        closeTrunkPocket(app)
        Thread.sleep(forTimeInterval: 1)

        let modelsRow = app.buttons["trunk.models"].firstMatch
        scrollTo(modelsRow, in: app)
        guard modelsRow.waitForExistence(timeout: 5), modelsRow.isHittable else { return }
        modelsRow.tap()
        let proRow = app.buttons["trunk.models.pro"].firstMatch
        guard proRow.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "94-トランクの型")
        scrollTo(proRow, in: app)
        guard proRow.isHittable else { return }
        proRow.tap()
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "95-特別なトランク（Pro）")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "95a-特別なトランク（下）")
    }

    /// **旅のトランク（届いたラベルが1枚も無い人）**: 空の状態（「写真を投稿」の一手）と、空の手持ち
    /// **動かしてよれた切符**（札 #605）: owner の実機で「月崎」の切符に白い斜めの線が出た。同じ組の切符
    /// （`TrunkSample.creased`）を 3 回動かした絵と、同じラベルをよれなし（0 回・よれの層を描かない）で撮って比べる。
    /// トランクの絵だけも撮る（縮んだ全体の絵では細い線が見えにくい）
    func testCapturesTrunkCreasedTicket() {
        for (moves, name) in [(3, "90c-旅のトランク（動かした切符・よれ 3 回）"), (0, "90d-旅のトランク（同じ切符・よれなし）")] {
            let app = launchTrunk(["-JPPreviewTrunk", "YES", "-JPPreviewTrunkWrinkles", "\(moves)"])
            guard openTrunk(app) else { return XCTFail("見本のトランクが開かない（よれ \(moves) 回）") }
            Thread.sleep(forTimeInterval: 2)
            shoot(app, name)
            let trunk = app.buttons["trunk.spin"].firstMatch
            if trunk.exists {
                let part = XCTAttachment(screenshot: trunk.screenshot())
                part.name = name + "（トランクだけ）"
                part.lifetime = .keepAlways
                add(part)
            }
            app.terminate()
        }
    }

    func testCapturesTrunkEmpty() {
        let app = launchTrunk(["-JPPreviewTrunk", "empty"])
        guard openTrunk(app) else { return }
        let empty = app.buttons["trunk.emptyPost"].firstMatch
        XCTAssertTrue(empty.waitForExistence(timeout: 10), "ラベルの無い人に空の状態が出ない")
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "90b-旅のトランク（まだラベルが無い）")
        guard openTrunkPocket(app) else { return }
        if app.descendants(matching: .any)["trunk.pocket.empty"].firstMatch.waitForExistence(timeout: 10) {
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "92b-手持ちのラベル（空・Pro の案内）")
        }
    }

    /// **手持ちのラベルが0枚 →「写真を投稿する」（2026-12-26）**。メニュー、トランク、貼る画面、一覧のシートと4つ重なった所から、
    /// 全部閉じて写真の一覧（投稿の入口）が前に出ることを確かめる（92c・92d）
    func testTrunkEmptyPocketOpensPost() {
        let app = launchTrunk(["-JPPreviewTrunk", "empty"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkPocket(app) else { return XCTFail("手持ちのラベルの一覧を開けない") }
        tapEmptyPost(app, "trunk.pocket.post", shot: "92c-手持ちのラベル（0枚）", opened: "92d-手持ちのラベルから投稿へ")
    }

    /// **お知らせが0件 →「写真を投稿する」（2026-12-26）**。お知らせのシートが閉じて、写真の一覧が前に出る（86n1・86n2）
    func testNotificationsEmptyOpensPost() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewLocalBackend", "YES", "-JPPreviewFollowNone", "YES"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 25) { agree.tap() }
        let bell = app.buttons["header.notifications"].firstMatch
        guard bell.waitForExistence(timeout: 20) else { return XCTFail("お知らせのベルが無い") }
        bell.tap()
        tapEmptyPost(app, "notifications.emptyPost", shot: "86n1-お知らせ（0件）", opened: "86n2-お知らせから投稿へ")
    }

    /// 空の画面の「写真を投稿する」を押し、投稿の入口（写真の一覧）が前に出て押せることを確かめる
    private func tapEmptyPost(_ app: XCUIApplication, _ id: String, shot: String, opened: String) {
        let post = app.buttons[id].firstMatch
        guard post.waitForExistence(timeout: 20), waitUntilStill(post, hittable: true) else {
            shoot(app, shot + "（ボタンが出ない）")
            return XCTFail("\(id) が出ない、または押せない")
        }
        XCTAssertGreaterThanOrEqual(post.frame.height, 43.5, "\(id) の的が 44pt 未満")
        shoot(app, shot)
        post.tap()
        let entry = app.buttons["post.choice.photo"].firstMatch
        XCTAssertTrue(pollUntil(timeout: 20, what: "投稿の入口が前に出る") { entry.exists && entry.isHittable },
                      "「写真を投稿する」を押しても投稿の画面が前に出ない")
        shoot(app, opened)
    }

    /// **旅のトランクの最初の画面の状態**（2026-12-12 案1「集める棚と飾る棚」）: カードの置き場は変えず、
    /// やることがあるカードにだけ真鍮の数（ラベルあり →「ラベルを貼る」、ラベル0で硬貨あり →「カプセル」）。
    /// 初めて →「写真を投稿」。読み込み中、圏外（前に読んだトランクを薄く出してお知らせ）。出なければ撮らずに抜ける。
    /// **出たのにカード・「回して見る」が 44pt 未満なら落とす**
    func testCapturesTrunkHomeStates() {
        // 6 回起動する（1 回 約 50 秒。run 2342 で 5 分の枠をちょうど越えた）
        executionTimeAllowance = 600
        let cases: [(home: String?, primary: String?, name: String)] = [
            (nil, "trunk.stick.open", "90e-旅のトランク（ラベルあり）"),
            ("coins", "trunk.gacha.open", "90f-旅のトランク（ラベル0、硬貨あり）"),
            ("none", "trunk.stick.open", "90g-旅のトランク（どちらも0）"),
            ("first", "trunk.emptyPost", "90h-旅のトランク（初めて開いた）"),
            ("loading", nil, "90i-旅のトランク（読み込み中）"),
            ("offline", "trunk.stick.open", "90j-旅のトランク（圏外、前に見たトランク）"),
        ]
        for c in cases {
            var args = ["-JPPreviewTrunk", "YES"]
            if let home = c.home { args += ["-JPPreviewTrunkHome", home] }
            let app = launchTrunk(args)
            // 読み込み中はトランクの絵（`trunk.spin`）が出ないので、開けたかは骨格（`trunk.loading`）で見る
            let opened = openTrunk(app)
            guard opened || c.home == "loading" else { app.terminate(); continue }
            if let id = c.primary {
                let primary = app.buttons[id].firstMatch
                guard primary.waitForExistence(timeout: 10) else { app.terminate(); continue }
                XCTAssertGreaterThanOrEqual(primary.frame.height, 44, "\(c.name) の \(id) が 44pt 未満")
                let chip = app.buttons["trunk.spin.chip"].firstMatch
                if chip.exists { XCTAssertGreaterThanOrEqual(chip.frame.height, 44, "「回して見る」が 44pt 未満") }
                if c.home == "offline" {
                    XCTAssertTrue(app.descendants(matching: .any)["trunk.offlineSaved"].firstMatch.exists, "圏外のお知らせが無い")
                }
            } else {
                guard app.descendants(matching: .any)["trunk.loading"].firstMatch.waitForExistence(timeout: 10) else {
                    app.terminate(); continue
                }
            }
            // 初めて開いた: 揺れの途中と、光り終えたあと
            if c.home == "first" {
                Thread.sleep(forTimeInterval: 0.6)
                shoot(app, c.name + "（揺れ）")
            }
            Thread.sleep(forTimeInterval: 2)
            shoot(app, c.name)
            app.terminate()
        }
    }

    /// **トランクから開いた Pro の案内**（2026-10-18 判断）: Pro でない見本（`-JPPreviewTrunk empty`）の手持ち →
    /// 「Pro なら 150 枚まで持てます」→ 案内。トランクの利点がいちばん上に来ていなければ落とす。**何も買わない**。
    /// 2026-10-18 判断（見直し）: 見本の起動なので、途中で進めなければ黙って抜けずに落とす
    /// （トランクの入口のテストと同じ方針。何も確かめずに緑にしない）
    func testCapturesProPaywallFromTrunk() {
        let app = launchTrunk(["-JPPreviewTrunk", "empty"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkPocket(app) else { return XCTFail("貼る画面から手持ちのラベルを開けない") }
        let proLink = app.buttons["trunk.pocket.pro"].firstMatch
        guard proLink.waitForExistence(timeout: 10) else { return XCTFail("Pro でない見本の手持ちに「Pro なら…」が無い") }
        scrollTo(proLink, in: app)
        guard proLink.isHittable else { return XCTFail("「Pro なら…」を押せない") }
        proLink.tap()
        guard app.buttons["paywall.purchase"].firstMatch.waitForExistence(timeout: 20) else {
            return XCTFail("トランクから Pro の案内が開かない")
        }
        let trunk = app.descendants(matching: .any)["paywall.benefit.trunk"].firstMatch
        let light = app.descendants(matching: .any)["paywall.benefit.light"].firstMatch
        guard trunk.waitForExistence(timeout: 5) else { return XCTFail("トランクから開いたのにトランクの利点が無い") }
        guard light.exists else { return XCTFail("案内に光と天気の知らせの利点が無い") }
        XCTAssertLessThan(trunk.frame.minY, light.frame.minY, "トランクから開いたのにトランクの利点が上に無い")
        // 上の写真と値段が届くのを待つ（`testCapturesProPaywall` と同じ）
        Thread.sleep(forTimeInterval: 10)
        shoot(app, "92c-Pro の案内（トランクから）")
        let close = app.buttons["paywall.close"].firstMatch
        if close.waitForExistence(timeout: 5), close.isHittable { close.tap() }
    }

    /// **ラベルが届いた**（投稿のお礼・`-JPPreviewTrunkArrived`）。出なければ撮らずに抜ける。
    /// 出たのに3つの手が無い・44pt 未満・「あとで貼る（手持ちへ）」で閉じなければ落とす
    func testCapturesTrunkArrived() {
        let app = launchTrunk(["-JPPreviewTrunkArrived", "YES"])
        let stick = app.buttons["trunk.arrived.stick"].firstMatch
        guard stick.waitForExistence(timeout: 30) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "96-ラベルが届いた")
        // 静かな祝い（2026-11-08・案 A）: 動きのあと、事実の一文が出ている（見本は「京都、はじめての1枚です」）
        let fact = app.staticTexts["trunk.arrived.fact"].firstMatch
        XCTAssertTrue(fact.exists, "ラベルが届いた画面に、事実の一文が出ていない")
        XCTAssertTrue(fact.label.contains("はじめて") || fact.label.lowercased().contains("first"), "一文が「はじめて」を言っていない: \(fact.label)")
        let keep = app.buttons["trunk.arrived.keep"].firstMatch
        let reroll = app.buttons["trunk.arrived.reroll"].firstMatch
        let close = app.buttons["trunk.arrived.close"].firstMatch
        for (button, name) in [(stick, "トランクに貼る"), (keep, "あとで貼る（手持ちへ）"), (reroll, "作り直す"), (close, "閉じる")] {
            XCTAssertTrue(button.exists, "「\(name)」が無い")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "「\(name)」が 44pt 未満")
        }
        // 進み具合の2行（#706）
        XCTAssertTrue(app.descendants(matching: .any)["trunk.arrived.progress"].firstMatch.exists, "進み具合が出ていない")
        // 作り直す前は「最初」の1枚と空いた枠3つ、下に「作り直すと、ここに候補が並びます」
        XCTAssertEqual(app.buttons.matching(identifier: "trunk.arrived.candidate").count, 1, "作り直す前の候補が「最初」の1枚でない")
        XCTAssertTrue(app.staticTexts["trunk.arrived.candidatesHint"].firstMatch.exists, "候補の列の下の一行が無い")
        guard keep.isHittable else { return XCTFail("「あとで貼る（手持ちへ）」を押せない") }
        keep.tap()
        let gone = NSPredicate(format: "exists == false")
        let closed = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: stick)], timeout: 5)
        XCTAssertEqual(closed, .completed, "「あとで貼る（手持ちへ）」で閉じない")
        // 閉じたあとに、また出てこない（見本は起動から1回だけ・`TrunkArrivals.claimPreviewOffer`・2026-10-21）
        Thread.sleep(forTimeInterval: 4)
        XCTAssertFalse(stick.exists, "「あとで貼る（手持ちへ）」で閉じたあと、届いた画面がまた出た")
    }

    /// **届いた画面の中で、スタンプが押される**（札 #712・1.2.0 の統合・`-JPPreviewTrunkArrivedStamp`）。
    /// ラベル → 硬貨 → スタンプの順で同じ画面に出る。「旅のスタンプ帳を見る」が 44pt で押せて、帳面が開く
    func testCapturesTrunkArrivedStamp() {
        let app = launchTrunk(["-JPPreviewTrunkArrived", "YES", "-JPPreviewTrunkArrivedStamp", "YES"])
        let stick = app.buttons["trunk.arrived.stick"].firstMatch
        guard stick.waitForExistence(timeout: 30) else { return }
        let stamp = app.descendants(matching: .any)["stampBook.pressed"].firstMatch
        XCTAssertTrue(stamp.waitForExistence(timeout: 8), "届いた画面にスタンプが出ない")
        let open = app.buttons["stampBook.pressed.open"].firstMatch
        var swipes = 0
        while open.exists, !open.isHittable, swipes < 4 {
            app.scrollViews.firstMatch.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            swipes += 1
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "96s-ラベルが届いた（スタンプ）")
        guard open.exists, open.isHittable else { return XCTFail("「旅のスタンプ帳を見る」を押せない") }
        XCTAssertGreaterThanOrEqual(open.frame.height, 44, "「旅のスタンプ帳を見る」が 44pt 未満")
        open.tap()
        let book = app.descendants(matching: .any)["stampBook.screen"].firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 15), "「旅のスタンプ帳を見る」で帳面が開かない")
        shoot(app, "96t-ラベルが届いた（スタンプから帳面へ）")
    }

    /// **届いた画面のまま作り直す**（札 #706・`-JPPreviewTrunkArrived`）: 「作り直す」を押すたびに候補が横に増え、3回で
    /// 「作り直しは3回まで」に替わる。候補を押すと大きい絵が替わる。出なければ撮らずに抜けるが、出たのに候補が増えない・
    /// 3回のあとも押せる・44pt 未満なら落とす
    func testCapturesTrunkArrivedReroll() {
        let app = launchTrunk(["-JPPreviewTrunkArrived", "YES"])
        let reroll = app.buttons["trunk.arrived.reroll"].firstMatch
        guard reroll.waitForExistence(timeout: 30) else { return }
        Thread.sleep(forTimeInterval: 3)
        XCTAssertTrue(reroll.label.contains("3"), "「作り直す」に残りの回数が無い: \(reroll.label)")
        guard reroll.isHittable else { return XCTFail("「作り直す」を押せない") }
        reroll.tap()
        let candidates = app.buttons.matching(identifier: "trunk.arrived.candidate")
        _ = candidates.firstMatch.waitForExistence(timeout: 10)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(candidates.count, 2, "1回作り直して、候補が最初と1回目の2つになっていない")
        shoot(app, "96g-ラベルが届いた（1回作り直した）")
        for _ in 0..<2 where reroll.exists && reroll.isHittable {
            reroll.tap()
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertEqual(candidates.count, 4, "3回作り直して、候補が4つになっていない")
        XCTAssertFalse(app.buttons["trunk.arrived.reroll"].firstMatch.exists, "3回のあとも「作り直す」が出ている")
        XCTAssertTrue(app.descendants(matching: .any)["trunk.arrived.redoUsedUp"].firstMatch.exists, "使い切った一言が無い")
        shoot(app, "96h-ラベルが届いた（3回作り直した）")
        let first = candidates.element(boundBy: 0)
        XCTAssertGreaterThanOrEqual(first.frame.height, 44, "候補の札が 44pt 未満")
        first.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(first.isSelected, "最初の図柄を押したのに選ばれていない")
        shoot(app, "96i-ラベルが届いた（最初の図柄に戻した）")
    }

    /// **好きなデザインで作る**（札 #706・`-JPPreviewTrunkArrived` ＋ `-JPPreviewTrunkCustomReady`）: 作れるようになった投稿では
    /// 主ボタンが「好きなデザインで作る」。押すと作る画面（形・色・絵）、「このデザインで貼る」で貼って閉じる。
    /// 出なければ撮らずに抜けるが、出たのに主ボタンが替わらない・タブが無い・44pt 未満・貼って閉じないなら落とす
    func testCapturesTrunkArrivedCustom() {
        let app = launchTrunk(["-JPPreviewTrunkArrived", "YES", "-JPPreviewTrunkCustomReady", "YES"])
        let custom = app.buttons["trunk.arrived.custom"].firstMatch
        guard custom.waitForExistence(timeout: 30) else { return }
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "96j-ラベルが届いた（好きなデザインで作れる）")
        XCTAssertGreaterThanOrEqual(custom.frame.height, 44)
        XCTAssertTrue(app.buttons["trunk.arrived.stick"].firstMatch.exists, "「このまま貼る」が無い")
        XCTAssertFalse(app.buttons["trunk.arrived.reroll"].firstMatch.exists, "作れる投稿に作り直しのボタンも並んでいる")
        guard custom.isHittable else { return XCTFail("「好きなデザインで作る」を押せない") }
        custom.tap()
        let done = app.buttons["trunk.custom.done"].firstMatch
        guard done.waitForExistence(timeout: 10) else { return XCTFail("好きなデザインで作る画面が開かない") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "96k-好きなデザインで作る（形）")
        for tab in ["trunk.custom.tab.shape", "trunk.custom.tab.palette", "trunk.custom.tab.art"] {
            XCTAssertTrue(app.buttons[tab].firstMatch.exists, "\(tab) が無い")
            XCTAssertGreaterThanOrEqual(app.buttons[tab].firstMatch.frame.height, 44, "\(tab) が 44pt 未満")
        }
        let options = app.buttons.matching(identifier: "trunk.custom.option")
        XCTAssertEqual(options.count, 10, "形が10個並んでいない")
        options.element(boundBy: 9).tap()
        app.buttons["trunk.custom.tab.palette"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(options.count, 12, "色が12個並んでいない")
        shoot(app, "96l-好きなデザインで作る（色）")
        app.buttons["trunk.custom.tab.art"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(options.count, 12, "絵が12個並んでいない")
        shoot(app, "96m-好きなデザインで作る（絵）")
        XCTAssertGreaterThanOrEqual(done.frame.height, 44)
        done.tap()
        let gone = NSPredicate(format: "exists == false")
        let closed = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: custom)], timeout: 8)
        XCTAssertEqual(closed, .completed, "「このデザインで貼る」で届いた画面が閉じない")
    }

    /// **ラベルが3枚届いた**（`-JPPreviewTrunkArrived 3`・2026-11-12 判断・1.1.83 の案）: 主ボタンは「3 枚まとめて貼る」1回。
    /// 押すと閉じ、知らせに「取り消す」が出る。出なければ撮らずに抜けるが、出たのに主ボタンが「まとめて」でない・
    /// 取り消しが出ないなら落とす
    func testCapturesTrunkArrivedMany() {
        let app = launchTrunk(["-JPPreviewTrunkArrived", "3"])
        let stick = app.buttons["trunk.arrived.stick"].firstMatch
        guard stick.waitForExistence(timeout: 30) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "96f-ラベルが届いた（3 枚まとめて）")
        XCTAssertTrue(stick.label.contains("3"), "主ボタンが「3枚まとめて貼る」でない: \(stick.label)")
        XCTAssertGreaterThanOrEqual(stick.frame.height, 44)
        guard stick.isHittable else { return XCTFail("「まとめて貼る」を押せない") }
        stick.tap()
        let undo = app.buttons["toast.undo"].firstMatch
        guard undo.waitForExistence(timeout: 10) else { return XCTFail("まとめて貼ったあとに「元に戻す」が出ない") }
        shoot(app, "96g-まとめて貼った（元に戻す）")
        XCTAssertGreaterThanOrEqual(undo.frame.height, 44 - 0.01, "「元に戻す」が 44pt 未満")
        undo.tap()
    }

    /// **近くの写真**（2026-11-12 判断・1.1.83 の案）: 系統の List をやめ、写真の 3 列の格子・範囲の丸チップ・白の「閉じる」。
    /// 現在地（パリ）を渡してマップを開き、「近くの写真」が出なければ撮らずに抜ける（現在地が取れない回がある）。
    /// 出たのに範囲のチップ・閉じるが無い・44pt 未満なら落とす
    func testCapturesNearbyPhotos() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 3 else { return }
        simulateLocation()
        tabBar.buttons.element(boundBy: 3).tap()
        let nearby = app.buttons["map.nearby"].firstMatch
        guard nearby.waitForExistence(timeout: 20), nearby.isHittable else { return }
        nearby.tap()
        let close = app.buttons["nearby.close"].firstMatch
        guard close.waitForExistence(timeout: 10) else { return XCTFail("近くの写真の「閉じる」が無い") }
        // 写真の絵が描かれるのを待つ（枠だけの絵を「壊れている」と読み違えない）
        Thread.sleep(forTimeInterval: 4)
        shoot(app, "13i-近くの写真（格子）")
        XCTAssertGreaterThanOrEqual(close.frame.height, 44, "「閉じる」が 44pt 未満")
        for km in [5, 10, 50] {
            let chip = app.buttons["nearby.radius.\(km)"].firstMatch
            XCTAssertTrue(chip.exists, "範囲のチップ「約\(km)km」が無い")
            XCTAssertGreaterThanOrEqual(chip.frame.height, 43.99, "範囲のチップ「約\(km)km」の当たりが 44pt 未満")
        }
        XCTAssertFalse(app.segmentedControls.firstMatch.exists, "灰のセグメントが残っている")
        close.tap()
        shootPinPhotos(app)
    }

    /// 写真のピンの札: 写真を押すとその写真が開き（2026-12-30）、「12枚の写真を見る」で一覧が開く（札 #1099）。
    /// 1枚だけのピンには一覧のボタンが無い。一覧はほかの一覧と同じ組み（写真を切らずに大きく）。
    /// 本数は本番のデータと位置で変わるので、押せる写真のピンが無い回は撮らずに抜ける
    private func shootPinPhotos(_ app: XCUIApplication) {
        let pin = app.descendants(matching: .any).matching(identifier: "map.photoPin").firstMatch
        guard pin.waitForExistence(timeout: 5), pin.isHittable else { return }
        pin.tap()
        let photo = app.buttons["map.pinCard.photo"].firstMatch
        guard photo.waitForExistence(timeout: 5), photo.isHittable else { return }
        waitUntilStill(photo)
        shoot(app, "13i1-写真のピンの札")
        XCTAssertGreaterThanOrEqual(photo.frame.height, 44, "札の写真が 44pt 未満")
        photo.tap()
        XCTAssertTrue(app.buttons["photo.like"].firstMatch.waitForExistence(timeout: 15), "札の写真を押しても、その写真が開かない")
        goBack(app)
        XCTAssertTrue(photo.waitForExistence(timeout: 10), "写真から戻ったら札が消えた")
        let open = app.buttons["map.pinCard.all"].firstMatch
        guard open.waitForExistence(timeout: 2) else { return }
        waitUntilStill(open)
        open.tap()
        let close = app.buttons["map.pinPhotos.close"].firstMatch
        guard close.waitForExistence(timeout: 10) else { return XCTFail("写真のピンの一覧の「閉じる」が無い") }
        waitUntilStill(close)
        pollUntil(what: "ピンの一覧の絵") { app.activityIndicators.count == 0 }
        shoot(app, "13i2-写真のピンの一覧（切らずに大きく）")
        XCTAssertGreaterThanOrEqual(close.frame.height, 44, "「閉じる」が 44pt 未満")
        close.tap()
    }

    /// **マップの行きたい場所と旅行プランの札**（板「12 最高の案」18b・2026-12-20）。行きたい場所を5か所と、
    /// 見本の旅行プラン3つ（`-JPTripPlanFixture`: 金沢・福井、函館、京都とブラジル）を持つ見本の利用者で地図を開く。札が2つの口（行きたい場所・旅行プランの件数）で、
    /// 近くの写真と1段に並ぶことを確かめる。
    /// 近くの写真は現在地が取れた回だけ出るので、位置の許可の札に答えてから見る。
    /// 2026-12-21（板 18c）: 口を押すと地図の上に半分の高さのシートが開くことも見る
    func testCapturesMapWishlistBar() {
        resetLocationPermission()
        let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPPreviewWishlist", "YES"])
        defer { app.terminate() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 3 else {
            return unreached(app, "下のタブ")
        }
        // 現在地は下のタブが出てから渡す（近くの写真の試験と同じ順）
        simulateLocation()
        tabBar.buttons.element(boundBy: 3).tap()
        // 許可の札に答えないと現在地が取れず、下の「近い順と距離」の確かめが走らない
        answerLocationPrompt()
        let wish = app.buttons["map.wishlist"].firstMatch
        guard wish.waitForExistence(timeout: 25) else { return unreached(app, "マップの行きたい場所の札", probes: ["map.wishlist"]) }
        let plans = app.buttons["map.tripPlans"].firstMatch
        XCTAssertTrue(plans.waitForExistence(timeout: 10), "行きたい場所の札に旅行プランの口が無い")
        // 件数が読み終わるのを待つ（骨組みのまま撮らない）
        waitForPredicate(plans, "label CONTAINS %@", ["件"], timeout: 15)
        let nearby = app.buttons["map.nearby"].firstMatch
        _ = nearby.waitForExistence(timeout: 20)
        waitUntilStill(wish)
        shoot(app, "13w-マップ（行きたい場所と旅行プランの札・18b）")
        XCTAssertTrue(wish.label.contains("行きたい場所 5"), "行きたい場所の数が見本の5か所でない: \(wish.label)")
        XCTAssertTrue(plans.label.contains("旅行プラン 3件"), "旅行プランの件数が見本の3件でない: \(plans.label)")
        XCTAssertGreaterThanOrEqual(wish.frame.height, 44, "行きたい場所の口が 44pt 未満")
        XCTAssertGreaterThanOrEqual(plans.frame.height, 44, "旅行プランの口が 44pt 未満")
        XCTAssertGreaterThanOrEqual(plans.frame.width, 44, "旅行プランの口の幅が 44pt 未満")
        XCTAssertEqual(wish.frame.midY, plans.frame.midY, accuracy: 1, "2つの口が1つの札に並んでいない")
        XCTAssertLessThanOrEqual(wish.frame.maxX, plans.frame.minX + 1, "2つの口が重なっている")
        let hasHere = nearby.exists
        XCTAssertTrue(hasHere, "現在地を渡して許可したのに、近くの写真が出ない")
        if hasHere {
            XCTAssertEqual(nearby.frame.midY, wish.frame.midY, accuracy: 2, "近くの写真が行きたい場所の札と同じ段に無い")
            XCTAssertLessThan(plans.frame.maxX, nearby.frame.minX, "旅行プランの口と近くの写真が重なっている")
        }
        // 板 18c（2026-12-21）: 口を押すと地図の上に半分の高さのシート。右の口は旅行プランの側から開く
        guard plans.isHittable else { return XCTFail("旅行プランの口が押せない") }
        plans.tap()
        let allPlans = app.buttons["map.wishSheet.allPlans"].firstMatch
        XCTAssertTrue(allPlans.waitForExistence(timeout: 20), "旅行プランの口を押してもシートの旅行プランの側が開かない")
        XCTAssertEqual(app.buttons.matching(identifier: "map.wishSheet.plan").count, 3, "シートに見本の旅行プラン3件が並ばない")
        waitUntilStill(allPlans)
        shoot(app, "13x-マップのシート（旅行プランの側・18c）")
        // 行きたい場所の側: 5か所が並び、地図は上に見えたまま（半分の高さ）
        let wishesTab = app.buttons["map.wishSheet.tab.wishes"].firstMatch
        guard wishesTab.waitForExistence(timeout: 10) else { return XCTFail("シートに行きたい場所の側の切り替えが無い") }
        wishesTab.tap()
        let row = app.buttons["map.wishSheet.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "シートに行きたい場所の行が出ない")
        XCTAssertEqual(app.buttons.matching(identifier: "map.wishSheet.row").count, 5, "行きたい場所が見本の5か所でない")
        // 近い順に並んで距離が付く（観光スポットの索引が後から届いた回は、届いてから）
        if hasHere {
            waitForPredicate(row, "label CONTAINS %@", ["km"], timeout: 20)
            XCTAssertTrue(row.label.contains("km"), "現在地が分かっているのに行に距離が無い: \(row.label)")
        }
        XCTAssertGreaterThan(row.frame.minY, app.frame.height * 0.4, "シートが半分の高さで開いていない（地図が隠れる）")
        XCTAssertGreaterThanOrEqual(row.frame.height, 44, "行きたい場所の行が 44pt 未満")
        let create = app.buttons["map.wishSheet.create"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 10), "シートに「旅行プランに入れる」が無い")
        XCTAssertTrue(create.label.contains("旅行プランに入れる"), "何も選んでいないのにボタンの字が違う: \(create.label)")
        // 右の丸で選ぶ（1.6.33）
        let select = app.buttons["map.wishSheet.select"].firstMatch
        guard select.waitForExistence(timeout: 20) else { return XCTFail("行きたい場所の行に選ぶ丸が無い") }
        XCTAssertGreaterThanOrEqual(select.frame.width, 56, "選ぶ丸の当たりの幅が 56pt 未満")
        XCTAssertGreaterThanOrEqual(select.frame.height, 56, "選ぶ丸の当たりの高さが 56pt 未満")
        XCTAssertLessThanOrEqual(row.frame.maxX, select.frame.minX + 1, "名前と丸の当たりが重なっている")
        select.tap()
        waitForPredicate(create, "label CONTAINS %@", ["1か所を旅行プランに入れる"], timeout: 10)
        waitUntilStill(row)
        shoot(app, "13y-マップのシート（行きたい場所を1か所選んだ・18c）")
        // 写真と名前を押すと、シートの中でその場所のページが開く。戻ると、並びと選んだ物が残る
        let firstName = row.label
        row.tap()
        let share = app.buttons["spot.official.share"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 20), "名前を押しても、その場所のページが開かない")
        waitUntilStill(share)
        shoot(app, "13y2-マップのシート（名前を押して開いた場所のページ・1.6.33）")
        goBack(app)
        guard create.waitForExistence(timeout: 10) else { return XCTFail("場所のページから一覧へ戻れない") }
        waitUntilStill(row)
        XCTAssertEqual(row.label, firstName, "戻ったら並びが変わっている")
        XCTAssertTrue(create.label.contains("1か所を旅行プランに入れる"), "戻ったら選んだ場所が外れている: \(create.label)")
        XCTAssertTrue(select.isSelected, "戻ったら丸の印が消えている")
        // 旅行プランの一覧へは、シートの旅行プランの側のいちばん下の行から
        app.buttons["map.wishSheet.tab.plans"].firstMatch.tap()
        guard allPlans.waitForExistence(timeout: 10) else { return XCTFail("旅行プランの一覧への行が無い") }
        allPlans.tap()
        XCTAssertTrue(app.navigationBars["旅行プラン"].firstMatch.waitForExistence(timeout: 20),
                      "シートから旅行プランの一覧が開かない")
    }

    /// **行きたい場所が無くても、旅行プランがあればマップに札が出る**（札 #874 の1・2026-12-28）。
    /// 口は1つで「旅行プラン 3」。押すとシートの旅行プランの側が開く
    func testCapturesMapPlansOnlyBar() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES"])
        defer { app.terminate() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 3 else {
            return unreached(app, "下のタブ")
        }
        tabBar.buttons.element(boundBy: 3).tap()
        answerLocationPrompt()
        let plans = app.buttons["map.tripPlans"].firstMatch
        guard plans.waitForExistence(timeout: 25) else { return XCTFail("旅行プランがあるのに、マップに札が出ない") }
        XCTAssertFalse(app.buttons["map.wishlist"].firstMatch.exists, "行きたい場所が無いのに、その口が出ている")
        XCTAssertTrue(plans.label.contains("旅行プラン 3件"), "旅行プランの件数が見本の3件でない: \(plans.label)")
        XCTAssertGreaterThanOrEqual(plans.frame.height, 44, "旅行プランの口が 44pt 未満")
        waitUntilStill(plans)
        shoot(app, "13w2-マップ（旅行プランだけの札）")
        plans.tap()
        let allPlans = app.buttons["map.wishSheet.allPlans"].firstMatch
        XCTAssertTrue(allPlans.waitForExistence(timeout: 20), "札を押してもシートの旅行プランの側が開かない")
        XCTAssertEqual(app.buttons.matching(identifier: "map.wishSheet.plan").count, 3, "シートに見本の旅行プラン3件が並ばない")
    }

    /// **はじめてのいいね**（お知らせ・`-JPPreviewFirstReaction`・2026-11-08・案 A）。見本の行は必ず出るが、
    /// お知らせが開けなければ撮らずに抜ける。出たのに「はじめて」の一言が無いなら落とす
    func testCapturesFirstReaction() {
        let app = launchTrunk(["-JPPreviewFirstReaction", "YES"])
        let bell = app.buttons["header.notifications"].firstMatch
        guard bell.waitForExistence(timeout: 30), bell.isHittable else { return }
        bell.tap()
        let mark = app.descendants(matching: .any)["notifications.firstReaction"].firstMatch
        guard mark.waitForExistence(timeout: 20) else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "96e-はじめてのいいね（お知らせ）")
        let note = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'はじめて'")).firstMatch
        XCTAssertTrue(note.exists, "「はじめて」の一言が出ていない")
        let close = app.buttons["notifications.close"].firstMatch
        if close.exists, close.isHittable { close.tap() }
    }

    // MARK: - はじめての硬貨（2026-10-18 owner 承認）

    /// **はじめての硬貨**（`-JPPreviewTrunkWelcome YES`・サーバーには何も送らない）。見本は必ず出るので、
    /// **出ない・「カプセルを回す」「あとで」「閉じる」が無い・44pt 未満なら落とす**。
    /// 「カプセルを回す」でカプセルの機械へ進み、戻って「あとで」で閉じる
    func testCapturesTrunkWelcome() {
        let app = launchTrunk(["-JPPreviewTrunkWelcome", "YES", "-JPPreviewTrunk", "YES"])
        let turn = app.buttons["trunk.welcome.turn"].firstMatch
        guard turn.waitForExistence(timeout: 45) else { return XCTFail("はじめての硬貨の案内が出ない") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "96c-はじめての硬貨")
        let later = app.buttons["trunk.welcome.later"].firstMatch
        let close = app.buttons["trunk.welcome.close"].firstMatch
        for (button, name) in [(turn, "カプセルを回す"), (later, "あとで"), (close, "閉じる")] {
            XCTAssertTrue(button.exists, "「\(name)」が無い")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "「\(name)」が 44pt 未満")
        }
        XCTAssertTrue(app.descendants(matching: .any)["trunk.welcome.added"].firstMatch.exists, "「硬貨 +10 枚」が無い")
        XCTAssertFalse(app.descendants(matching: .any)["trunk.welcome.capped"].firstMatch.exists, "10 枚の回に上限の一言が出ている")
        guard turn.isHittable else { return XCTFail("「カプセルを回す」を押せない") }
        turn.tap()
        let insert = app.buttons["trunk.gacha.insert"].firstMatch
        XCTAssertTrue(insert.waitForExistence(timeout: 10), "「カプセルを回す」でカプセルの機械へ進まない")
        Thread.sleep(forTimeInterval: 1)
        // 機械の手持ちは案内と同じ「配ったあとの数」（見本は 2 + 10 = 12 枚）。2 枚に戻って見えたら落とす
        let coins = app.descendants(matching: .any)["trunk.gacha.coins"].firstMatch
        XCTAssertTrue(coins.waitForExistence(timeout: 5), "カプセルの機械に硬貨の数が無い")
        XCTAssertTrue(coins.label.contains("12"), "カプセルの機械の硬貨が案内の数（12）と違う: \(coins.label)")
        shoot(app, "96d-はじめての硬貨（カプセルの機械へ）")
        goBack(app)
        guard later.waitForExistence(timeout: 10), later.isHittable else { return XCTFail("機械から案内へ戻れない") }
        later.tap()
        let gone = NSPredicate(format: "exists == false")
        let closed = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: turn)], timeout: 5)
        XCTAssertEqual(closed, .completed, "「あとで」で閉じない")
    }

    /// **はじめての硬貨（上限に当たって 3 枚だけ）**: 実際の枚数と上限の一言
    func testCapturesTrunkWelcomeCapped() {
        let app = launchTrunk(["-JPPreviewTrunkWelcome", "3"])
        let turn = app.buttons["trunk.welcome.turn"].firstMatch
        guard turn.waitForExistence(timeout: 45) else { return XCTFail("はじめての硬貨の案内が出ない") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "96e-はじめての硬貨（上限に当たった）")
        XCTAssertTrue(app.descendants(matching: .any)["trunk.welcome.capped"].firstMatch.exists, "上限の一言が無い")
    }

    // MARK: - 旅のトランクの次の版（2026-10-17・自分の手で貼る・カプセルの機械・部品箱）

    /// トランクの画面の入口（`trunk.stick.open`・`trunk.partsBox`・`trunk.gacha.open`）を押す。押せたら true
    private func openTrunkRow(_ app: XCUIApplication, _ id: String) -> Bool {
        let row = app.buttons[id].firstMatch
        guard row.waitForExistence(timeout: 10) else { return false }
        scrollTo(row, in: app)
        guard row.isHittable else { return false }
        XCTAssertGreaterThanOrEqual(row.frame.height, 44, "\(id) の行が 44pt 未満")
        row.tap()
        return true
    }

    /// 手持ちのラベルを開く（2026-12-12 案1: トランクの画面の「ラベルを貼る」→ 貼る画面の「一覧と設定」のシート）。開けたら true
    private func openTrunkPocket(_ app: XCUIApplication) -> Bool {
        guard openTrunkRow(app, "trunk.stick.open") else { return false }
        let link = app.buttons["trunk.pocket"].firstMatch
        guard link.waitForExistence(timeout: 10), link.isHittable else { return false }
        XCTAssertGreaterThanOrEqual(link.frame.height, 44, "「一覧と設定」が 44pt 未満")
        link.tap()
        return true
    }

    /// 手持ちのラベル（シート）と貼る画面を閉じて、トランクの画面へ戻る
    private func closeTrunkPocket(_ app: XCUIApplication) {
        let close = app.buttons["trunk.pocket.close"].firstMatch
        if close.waitForExistence(timeout: 5), close.isHittable { close.tap() }
        let done = app.buttons["trunk.stick.done"].firstMatch
        if done.waitForExistence(timeout: 5), done.isHittable { done.tap() }
    }

    /// **自分の手で貼る**: 手持ちのラベルを押さえてトランクへ運ぶ → 貼った → 右に回す。出なければ撮らずに抜ける
    func testCapturesTrunkStick() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkRow(app, "trunk.stick.open") else { return XCTFail("「ラベルを貼る」の入口が無い") }
        let done = app.buttons["trunk.stick.done"].firstMatch
        guard done.waitForExistence(timeout: 10) else { return XCTFail("貼る画面が開かない") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "97-ラベルを貼る")
        for id in ["trunk.stick.done", "trunk.stick.undo", "trunk.stick.auto", "trunk.stick.peel"] {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.exists, "\(id) が無い")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "\(id) が 44pt 未満")
        }
        let cell = app.buttons.matching(identifier: "trunk.stick.tray").firstMatch
        let trunk = app.descendants(matching: .any)["trunk.stick.trunk"].firstMatch
        guard cell.waitForExistence(timeout: 5), trunk.exists else { return XCTFail("手持ちの札かトランクが無い") }
        do {
            cell.press(forDuration: 0.3, thenDragTo: trunk)
            Thread.sleep(forTimeInterval: 2)
            shoot(app, "97a-ラベルを貼る（運んで貼った）")
            let right = app.buttons["trunk.stick.rotateRight"].firstMatch
            if right.waitForExistence(timeout: 5) {
                XCTAssertGreaterThanOrEqual(right.frame.height, 44, "回すボタンが 44pt 未満")
                right.tap()
                right.tap()
                Thread.sleep(forTimeInterval: 2)
                shoot(app, "97b-ラベルを貼る（回した）")
            }
        }
        let auto = app.buttons["trunk.stick.auto"].firstMatch
        if auto.isHittable {
            auto.tap()
            Thread.sleep(forTimeInterval: 2)
            shoot(app, "97c-ラベルを貼る（おまかせで並べた）")
        }
        // 背面へ移す（2026-12-11 板の頁17）: 選んでいる1枚を同じ所のまま背面へ → 背面が見え、「正面へ移す」に替わる。
        // 背面では「おまかせで並べる」を出さない
        let move = app.buttons["trunk.stick.moveSide"].firstMatch
        if move.waitForExistence(timeout: 5) {
            XCTAssertGreaterThanOrEqual(move.frame.height, 44, "「背面へ移す」が 44pt 未満")
            move.tap()
            Thread.sleep(forTimeInterval: 2)
            shoot(app, "97g-ラベルを貼る（背面へ移した）")
            XCTAssertTrue(app.buttons["trunk.stick.face.back"].firstMatch.isSelected, "移した面が見えていない")
            XCTAssertFalse(app.buttons["trunk.stick.auto"].firstMatch.exists, "背面に「おまかせで並べる」が出ている")
            let front = app.buttons["trunk.stick.face.front"].firstMatch
            XCTAssertGreaterThanOrEqual(front.frame.height, 44, "「正面」が 44pt 未満")
            front.tap()
            Thread.sleep(forTimeInterval: 1)
        } else {
            XCTFail("「背面へ移す」が無い")
        }
        done.tap()
    }

    /// **貼り替えた後のトランク**（2026-10-19 の直し・owner「取って付け替えたときに、空洞のところが空洞になっていない」）:
    /// 見本（`-JPPreviewTrunk`・Debug のみ）の置き場なし9枚の真ん中（並びの5番目＝おまかせの置き場 0）を選んで
    /// はがす → はがした所が空いたまま（ほかはずれない）→ 手持ちから同じ所へ運んで貼り直す。見本は必ず出るので、
    /// 出なければ落とす（必ず撮る）
    func testCapturesTrunkStickSwap() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES", "-JPPreviewPro", "YES"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkRow(app, "trunk.stick.open") else { return XCTFail("「ラベルを貼る」の入口が無い") }
        let done = app.buttons["trunk.stick.done"].firstMatch
        guard done.waitForExistence(timeout: 10) else { return XCTFail("貼る画面が開かない") }
        let trunk = app.descendants(matching: .any)["trunk.stick.trunk"].firstMatch
        guard trunk.waitForExistence(timeout: 5) else { return XCTFail("トランクが無い") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "97d-ラベルを貼る（貼り替える前）")
        // おまかせの置き場 0（胴の 150,120 から 108×72）の真ん中。絵は 360×300 で、胴は上から 32
        let hole = trunk.coordinate(withNormalizedOffset: CGVector(dx: 204.0 / 360, dy: (32 + 156.0) / 300))
        hole.tap()
        Thread.sleep(forTimeInterval: 1)
        let peel = app.buttons["trunk.stick.peel"].firstMatch
        guard peel.isHittable else { return XCTFail("「はがして手持ちに戻す」が押せない") }
        peel.tap()
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "97e-ラベルを貼る（はがした所が空いた）")
        // はがした1枚は手持ちのいちばん上。持ち上げは指の 18pt 上に出るので、その分下へ運ぶ
        let cell = app.buttons.matching(identifier: "trunk.stick.tray").firstMatch
        guard cell.waitForExistence(timeout: 5) else { return XCTFail("手持ちの札が無い") }
        let from = cell.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.3, thenDragTo: hole.withOffset(CGVector(dx: 0, dy: 18)))
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "97f-ラベルを貼る（貼り替えた後のトランク）")
        XCTAssertTrue(app.buttons["trunk.stick.undo"].firstMatch.isEnabled, "貼り替えたのに「ひとつ戻す」が押せない")
        done.tap()
    }

    /// **カプセルの機械**: 「硬貨を入れて回す」1つでハンドルが自分で1周 → カプセルを開ける → 中身と確率
    /// （2026-11-12 判断・1.1.83 の案: 入れる → 回す → 開ける → 付けるの 4 回が 3 回に）
    func testCapturesTrunkGacha() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkRow(app, "trunk.gacha.open") else { return XCTFail("カプセルの機械の入口が無い") }
        let insert = app.buttons["trunk.gacha.insert"].firstMatch
        guard insert.waitForExistence(timeout: 10) else { return XCTFail("「硬貨を入れる」が無い") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "98-カプセルの機械")
        XCTAssertGreaterThanOrEqual(insert.frame.height, 44, "「硬貨を入れて回す」が 44pt 未満")
        let crank = app.buttons["trunk.gacha.crank"].firstMatch
        XCTAssertTrue(crank.exists, "ハンドルが無い（指で回しても出る）")
        XCTAssertGreaterThanOrEqual(crank.frame.height, 44, "ハンドルが 44pt 未満")
        insert.tap()
        // 硬貨が入れ口へ飛ぶ（0.42 秒）→ ハンドルが目盛りを点けながら回る（0.84 秒）の途中（札 #716）
        Thread.sleep(forTimeInterval: 0.8)
        shoot(app, "98-カプセルの機械（回している）")
        let open = app.buttons["trunk.gacha.openCapsule"].firstMatch
        guard open.waitForExistence(timeout: 10) else { return XCTFail("1周してもカプセルが出ない") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "98-カプセルの機械（出てきた）")
        open.tap()
        let equip = app.buttons["trunk.gachaOpen.equip"].firstMatch
        guard equip.waitForExistence(timeout: 10) else { return XCTFail("開けた画面が出ない") }
        // カプセルが手元へ来て割れ、文が出そろうまで（約 1.6 秒）
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "98a-カプセルを開けた")
        let title = app.descendants(matching: .any)["trunk.gachaOpen.title"].firstMatch
        XCTAssertTrue(title.exists && title.label.hasSuffix("が出ました"), "開けた見出しが「〜が出ました」でない: \(title.label)")
        for id in ["trunk.gachaOpen.equip", "trunk.gachaOpen.keep", "trunk.gachaOpen.close"] {
            XCTAssertGreaterThanOrEqual(app.buttons[id].firstMatch.frame.height, 44, "\(id) が 44pt 未満")
        }
        app.buttons["trunk.gachaOpen.keep"].firstMatch.tap()
        let odds = app.buttons["trunk.gacha.odds"].firstMatch
        guard odds.waitForExistence(timeout: 10) else { return XCTFail("「中身と確率」が無い") }
        odds.tap()
        guard app.descendants(matching: .any)["trunk.odds.perPart"].firstMatch.waitForExistence(timeout: 10) else {
            return XCTFail("中身と確率に1点あたりの確率が無い")
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "98b-中身と確率")
    }

    /// **開けた部品をトランクに付ける**: 出たカプセルを押して開け、「トランクに付ける」で部品が下のトランクへ飛び、
    /// 「付けました」のあと自分で機械へ戻る（押す回数は、回す、開ける、付けるの3回）
    func testCapturesTrunkGachaEquip() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkRow(app, "trunk.gacha.open") else { return XCTFail("カプセルの機械の入口が無い") }
        let insert = app.buttons["trunk.gacha.insert"].firstMatch
        guard insert.waitForExistence(timeout: 10) else { return XCTFail("「硬貨を入れて回す」が無い") }
        insert.tap()
        let capsule = app.buttons["trunk.gacha.capsule"].firstMatch
        guard capsule.waitForExistence(timeout: 10) else { return XCTFail("1周してもカプセルが出ない") }
        XCTAssertGreaterThanOrEqual(capsule.frame.height, 44, "出たカプセルの当たりが 44pt 未満")
        capsule.tap()
        let equip = app.buttons["trunk.gachaOpen.equip"].firstMatch
        guard equip.waitForExistence(timeout: 10) else { return XCTFail("開けた画面が出ない") }
        equip.tap()
        XCTAssertTrue(app.staticTexts["trunk.gachaOpen.attached"].firstMatch.waitForExistence(timeout: 5), "付けたことが分からない")
        shoot(app, "98h-部品がトランクに付く")
        XCTAssertTrue(insert.waitForExistence(timeout: 10), "付けたあと、自分で機械へ戻らない")
        XCTAssertFalse(equip.exists, "開けた画面が残っている")
        shoot(app, "98i-カプセルの機械（付けて戻った）")
    }

    /// **カプセルの機械（硬貨がありません）**: `-JPPreviewTrunkCoins 0`。回すボタンの代わりに「写真を投稿する」の一手
    /// （2026-11-12 判断・埋め方の一手）。回すボタンが出ていたら落とす
    func testCapturesTrunkGachaNoCoins() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES", "-JPPreviewTrunkCoins", "0"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkRow(app, "trunk.gacha.open") else { return XCTFail("カプセルの機械の入口が無い") }
        let post = app.buttons["trunk.gacha.post"].firstMatch
        guard post.waitForExistence(timeout: 10) else { return XCTFail("硬貨 0 で「写真を投稿する」が無い") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "98c-カプセルの機械（硬貨がありません）")
        XCTAssertGreaterThanOrEqual(post.frame.height, 44, "「写真を投稿する」が 44pt 未満")
        XCTAssertFalse(app.buttons["trunk.gacha.insert"].firstMatch.exists, "硬貨 0 で回すボタンが出ている")
    }

    /// **カプセルの機械（圏外）**（札 #716）: 回す前に「電波が戻ると回せます。硬貨は減りません」と言い、ボタンは押せない。
    /// 見本の入り方で電波なしの帯が出ない作りなら撮らずに抜ける
    func testCapturesTrunkGachaOffline() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES", "-JPPreviewOffline", "YES"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkRow(app, "trunk.gacha.open") else { return }
        let insert = app.buttons["trunk.gacha.insert"].firstMatch
        guard insert.waitForExistence(timeout: 10) else { return XCTFail("「硬貨を入れて回す」が無い") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "98f-カプセルの機械（圏外）")
        XCTAssertTrue(app.descendants(matching: .any)["trunk.gacha.offline"].firstMatch.exists, "圏外の一言が回す前に出ていない")
        XCTAssertFalse(insert.isEnabled, "圏外なのに「硬貨を入れて回す」が押せる")
    }

    /// **カプセルを開けた（持っている部品）**（札 #716・#763）: 見本の3回目は持っている部品（`TrunkSample.gachaOrder`）。
    /// 一行は「硬貨を1枚戻しました」、下のボタンは「もう1回まわす」だけ。押すと閉じて続けて回る。
    /// 閉じるは左上の「閉じる」1つだけ（下に「閉じる」を重ねない・2026-11-30 札 #766 の1）
    func testCapturesTrunkGachaRefund() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES", "-JPPreviewTrunkCoins", "5"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkRow(app, "trunk.gacha.open") else { return XCTFail("カプセルの機械の入口が無い") }
        for draw in 0..<3 {
            let insert = app.buttons["trunk.gacha.insert"].firstMatch
            guard insert.waitForExistence(timeout: 10), insert.isEnabled else { return XCTFail("\(draw + 1) 回目の硬貨を入れられない") }
            insert.tap()
            let capsule = app.buttons["trunk.gacha.openCapsule"].firstMatch
            guard capsule.waitForExistence(timeout: 10) else { return XCTFail("1周してもカプセルが出ない") }
            if draw == 2 {
                Thread.sleep(forTimeInterval: 1)
                shoot(app, "98-カプセルの機械（出てきた、ふたと重ねた硬貨）")
            }
            capsule.tap()
            let close = app.buttons["trunk.gachaOpen.close"].firstMatch
            guard close.waitForExistence(timeout: 10) else { return XCTFail("開けた画面が出ない") }
            let keep = app.buttons["trunk.gachaOpen.keep"].firstMatch
            guard draw == 2 else {
                guard keep.waitForExistence(timeout: 5) else { return XCTFail("新しい部品に「部品箱に入れる」が無い") }
                Thread.sleep(forTimeInterval: 1)
                keep.tap()
                Thread.sleep(forTimeInterval: 1)
                continue
            }
            // カプセルが手元へ来て割れ、文が出そろうまで（約 1.6 秒）
            Thread.sleep(forTimeInterval: 3)
            shoot(app, "98e-カプセルを開けた（持っている部品・硬貨が戻る）")
            let note = app.staticTexts["trunk.gachaOpen.note"].firstMatch
            XCTAssertTrue(note.exists && note.label.contains("硬貨を1枚戻しました"), "硬貨を戻した一行が無い: \(note.label)")
            XCTAssertFalse(keep.exists, "持っている部品なのに下に副ボタンがある（閉じるは左上だけ）")
            XCTAssertGreaterThanOrEqual(close.frame.height, 44, "左上の「閉じる」が 44pt 未満")
            XCTAssertTrue(app.staticTexts["trunk.gachaOpen.coins"].firstMatch.label.hasPrefix("手持ちの硬貨"), "手持ちの硬貨の行が無い")
            let again = app.buttons["trunk.gachaOpen.again"].firstMatch
            XCTAssertTrue(again.exists, "持っている部品で硬貨があるのに「もう1回まわす」が無い")
            XCTAssertGreaterThanOrEqual(again.frame.height, 44, "「もう1回まわす」が 44pt 未満")
            again.tap()
            XCTAssertTrue(app.buttons["trunk.gacha.openCapsule"].firstMatch.waitForExistence(timeout: 10),
                          "「もう1回まわす」で続けて回らない")
        }
    }

    /// **部品が全部そろった**（札 #763）: カプセルの機械を止め、見出し・一行・「部品箱を見る」だけ。回すボタンは出さない
    func testCapturesTrunkGachaComplete() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES", "-JPPreviewTrunkHome", "complete"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        // 部品箱のカードはいつもの置き場にある（2026-12-12 案1: 置き場は状態で変えない）
        XCTAssertTrue(app.buttons["trunk.partsBox"].firstMatch.waitForExistence(timeout: 10), "全部そろったのに部品箱のカードが無い")
        shoot(app, "98g0-トランク（部品が全部そろった）")
        guard openTrunkRow(app, "trunk.gacha.open") else { return XCTFail("カプセルの機械の入口が無い") }
        let title = app.staticTexts["trunk.gacha.complete"].firstMatch
        guard title.waitForExistence(timeout: 10) else { return XCTFail("「部品が全部そろいました」が出ない") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "98g-カプセルの機械（部品が全部そろった）")
        XCTAssertEqual(title.label, "部品が全部そろいました")
        XCTAssertFalse(app.buttons["trunk.gacha.insert"].firstMatch.exists, "全部そろったのに回すボタンがある")
        XCTAssertFalse(app.descendants(matching: .any)["trunk.gacha.coins"].firstMatch.label.contains("公開の投稿"),
                       "全部そろったのに硬貨の行にもらい方が残る")
        let open = app.buttons["trunk.gacha.openBox"].firstMatch
        XCTAssertTrue(open.exists, "「部品箱を見る」が無い")
        XCTAssertGreaterThanOrEqual(open.frame.height, 43.99, "「部品箱を見る」が 44pt 未満")
    }

    /// **かけらを硬貨に替えた知らせ**（札 #763）: トランクを開いたときに1回だけ。見出し・一行・「カプセルを回す」「あとで」
    func testCapturesTrunkFragmentsConverted() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES", "-JPPreviewTrunkHome", "converted",
                               "-trunk.fragmentsConverted.seen.\(Self.previewUserId)", "none"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        let later = app.buttons["trunk.fragmentsConverted.later"].firstMatch
        guard later.waitForExistence(timeout: 15) else { return XCTFail("かけらを硬貨に替えた知らせが出ない") }
        Thread.sleep(forTimeInterval: 1.5)
        shoot(app, "98h-かけらを硬貨に替えた知らせ")
        XCTAssertTrue(app.staticTexts["かけらを硬貨に替えました"].firstMatch.exists, "見出しが違う")
        XCTAssertTrue(app.staticTexts["かけら7つを、硬貨2枚にしました。"].firstMatch.exists, "一行が違う")
        XCTAssertTrue(app.buttons["trunk.fragmentsConverted.turn"].firstMatch.exists, "「カプセルを回す」が無い")
        XCTAssertGreaterThanOrEqual(later.frame.height, 43.99, "「あとで」が 44pt 未満")
        later.tap()
        XCTAssertFalse(later.waitForExistence(timeout: 2) && later.isHittable, "「あとで」で閉じない")
    }

    /// **持っていない部品（硬貨 0）**（札 #763）: もらい方だけ言い、回すボタンは出さない
    func testCapturesTrunkMissingPartNoCoins() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES", "-JPPreviewTrunkCoins", "0"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkRow(app, "trunk.partsBox") else { return XCTFail("部品箱の入口が無い") }
        let missing = app.buttons.matching(identifier: "trunk.parts.missing").firstMatch
        guard missing.waitForExistence(timeout: 10), missing.isHittable else { return XCTFail("持っていない部品が無い") }
        missing.tap()
        let note = app.staticTexts["trunk.missingSheet.note"].firstMatch
        guard note.waitForExistence(timeout: 10) else { return XCTFail("持っていない部品のシートが出ない") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "99k-持っていない部品（硬貨0）")
        XCTAssertTrue(note.label.contains("硬貨がありません。公開の投稿1件で1枚もらえます。"), "もらい方が無い: \(note.label)")
        XCTAssertFalse(app.buttons["trunk.missingSheet.gacha"].firstMatch.exists, "硬貨0なのに「カプセルを回す」がある")
    }

    /// **部品箱**: 種類のタブ（錠前）・押して付ける・元に戻す・持っていない部品のシート
    func testCapturesTrunkPartsBox() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkRow(app, "trunk.partsBox") else { return XCTFail("部品箱の入口が無い") }
        let lockTab = app.buttons["trunk.parts.tab.lock"].firstMatch
        guard lockTab.waitForExistence(timeout: 10) else { return XCTFail("部品箱の種類のタブが無い") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "99-部品箱")
        // 小数の誤差まで許す（Mac 1101 の実測 43.99999999999997・タブは minHeight 44 で組む）
        XCTAssertGreaterThanOrEqual(lockTab.frame.height, 43.99, "種類のタブが 44pt 未満")
        lockTab.tap()
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "99-部品箱（錠前）")
        // 持っている部品を押すとその場で付く。下に「付けました」と「元に戻す」（2026-11-23・札 #711。付け替えの画面はなくした）
        XCTAssertFalse(app.buttons["trunk.parts.equip"].firstMatch.exists, "「付け替える」の入口が残っている")
        // 見本の錠前は lock.1・lock.2…の順で、lock.2 は付けている（`TrunkSample.equipped`）。押すと「外しました」になるので、
        // 付けていない1つ目（lock.1）を押す（2026-11-23 確かめ役の指摘）
        let owned = app.buttons.matching(identifier: "trunk.parts.owned").element(boundBy: 0)
        if owned.exists, owned.isHittable {
            XCTAssertGreaterThanOrEqual(owned.frame.height, 44, "部品の札が 44pt 未満")
            owned.tap()
            Thread.sleep(forTimeInterval: 0.8)
            shoot(app, "99a-部品を付けた")
            let undo = app.buttons["toast.undo"].firstMatch
            if undo.waitForExistence(timeout: 3) {
                XCTAssertGreaterThanOrEqual(undo.frame.height, 44 - 0.01, "「元に戻す」が 44pt 未満")
                undo.tap()
                Thread.sleep(forTimeInterval: 1)
                shoot(app, "99b-部品を付けた（元に戻した）")
            }
        }
        // 持っていない部品を押すと手に入れ方と「カプセルを回す」
        let missing = app.buttons.matching(identifier: "trunk.parts.missing").firstMatch
        if missing.exists, missing.isHittable {
            missing.tap()
            let gacha = app.buttons["trunk.missingSheet.gacha"].firstMatch
            guard gacha.waitForExistence(timeout: 10) else { return XCTFail("持っていない部品を押しても手に入れ方が出ない") }
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "99j-持っていない部品")
            assertSheetTap(gacha, "trunk.missingSheet.gacha")
            let close = app.buttons["trunk.missingSheet.close"].firstMatch
            if close.exists { assertSheetTap(close, "trunk.missingSheet.close", width: true) }
            if close.exists, close.isHittable { close.tap() }
        }
    }

    /// **手荷物タグを自分で選ぶ**（2026-11-08・札 #501）: トランクの行 → 枠の一覧 → ラベルを選ぶシート → 完了 → タグを外す。
    /// 入口が無ければ落とす
    func testCapturesTrunkTags() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkRow(app, "trunk.tags.open") else { return XCTFail("「手荷物タグ」の入口が無い") }
        // 見本の投稿は 42 件＝吊るせるタグは1枚（50 件で2枚目）。1枠目だけが押せる行で、2枠目以降は押せない行（Button ではない）
        let slot = app.buttons["trunk.tags.slot.0"].firstMatch
        guard slot.waitForExistence(timeout: 10) else { return XCTFail("手荷物タグの画面が開かない") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "99t-手荷物タグ")
        XCTAssertTrue(app.descendants(matching: .any)["trunk.tags.slot.1"].firstMatch.exists, "まだ吊るせない枠の行が無い")
        XCTAssertFalse(app.buttons["trunk.tags.slot.1"].firstMatch.exists, "まだ吊るせない枠が押せる")
        XCTAssertGreaterThanOrEqual(slot.frame.height, 44, "枠の行が 44pt 未満")
        slot.tap()
        let done = app.buttons["trunk.tags.done"].firstMatch
        guard done.waitForExistence(timeout: 10) else { return XCTFail("載せるラベルを選ぶシートが開かない") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "99u-手荷物タグ（載せるラベルを選ぶ）")
        // 下の高さのシートは縮んで描かれる。縮んだあとの当たりを見る（札 #768）
        for id in ["trunk.tags.auto", "trunk.tags.remove", "trunk.tags.done"] {
            assertSheetTap(app.buttons[id].firstMatch, id)
        }
        // 押せる行（使用中・地名なしは押せない）の最初の1つを選ぶ
        let picks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'trunk.tags.pick.' AND enabled == true"))
        if picks.count > 0 {
            let pick = picks.element(boundBy: picks.count - 1)
            assertSheetTap(pick, "trunk.tags.pick")
            pick.tap()
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "99v-手荷物タグ（ラベルを選んだ）")
        }
        done.tap()
        guard slot.waitForExistence(timeout: 10) else { return XCTFail("完了のあとに枠の一覧へ戻らない") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "99w-手荷物タグ（選んだあと）")
        slot.tap()
        let remove = app.buttons["trunk.tags.remove"].firstMatch
        guard remove.waitForExistence(timeout: 10) else { return XCTFail("シートが開き直せない") }
        remove.tap()
        guard slot.waitForExistence(timeout: 10) else { return XCTFail("タグを外したあとに枠の一覧へ戻らない") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "99x-手荷物タグ（タグを外した）")
    }

    /// **部品箱の種類ごとの絵**（#305・2026-10-18）: 角金具・内張り・タグ・ワッペン・チャーム・鍵のタブの部品1点の絵（96pt）。
    /// 部品箱で錠前を押して付け、上の小さいトランクに付いた錠前の形も撮る。タブが無ければ落とす
    func testCapturesTrunkPartsKinds() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkRow(app, "trunk.partsBox") else { return XCTFail("部品箱の入口が無い") }
        let kinds = [("corner", "99c-部品箱（角金具）"), ("lining", "99d-部品箱（内張り）"), ("tag", "99e-部品箱（タグ）"),
                     ("patch", "99f-部品箱（ワッペン）"), ("charm", "99g-部品箱（チャーム）"), ("key", "99h-部品箱（鍵）")]
        for (kind, name) in kinds {
            let tab = app.buttons["trunk.parts.tab.\(kind)"].firstMatch
            guard tab.waitForExistence(timeout: 10) else { return XCTFail("部品箱に \(kind) のタブが無い") }
            revealTab(tab, in: app, toLeft: true)
            guard tab.frame.maxX <= app.windows.firstMatch.frame.width, tab.isHittable else { return XCTFail("部品箱の \(kind) のタブに届かない") }
            tab.tap()
            Thread.sleep(forTimeInterval: 1.5)
            shoot(app, name)
        }
        // 錠前を替えて、トランクに付けた錠前の形を撮る
        let lockTab = app.buttons["trunk.parts.tab.lock"].firstMatch
        revealTab(lockTab, in: app, toLeft: false)
        guard lockTab.frame.minX >= 0, lockTab.isHittable else { return XCTFail("錠前のタブに戻れない") }
        lockTab.tap()
        Thread.sleep(forTimeInterval: 1)
        // 部品箱の中で押して付ける（上の小さいトランクに映る・2026-11-23）。付けていない1つ目（lock.1）を押す
        // （2つ目の lock.2 は見本で付けているので、押すと外れる）
        let roundLock = app.buttons.matching(identifier: "trunk.parts.owned").element(boundBy: 0)
        if roundLock.exists, roundLock.isHittable {
            roundLock.tap()
            Thread.sleep(forTimeInterval: 1.5)
            shoot(app, "99i-部品箱（錠前を替えた）")
        }
    }

    /// 横に並んだタブの列を、`tab` が画面に入りきるまで送る（右のタブは左へ・左のタブは右へ。6回まで）。
    /// 画面の外のタブに `isHittable` を聞くと「押す点が決まらない」で落ちるので、枠で見る（Mac run 525）
    private func revealTab(_ tab: XCUIElement, in app: XCUIApplication, toLeft: Bool) {
        let width = app.windows.firstMatch.frame.width
        let origin = app.coordinate(withNormalizedOffset: .zero)
        func onScreen() -> Bool { isOnScreen(tab, in: app) }
        var slides = 0
        while !onScreen(), slides < 6 {
            let y = tab.frame.midY
            let start = origin.withOffset(CGVector(dx: width * (toLeft ? 0.8 : 0.2), dy: y))
            let end = origin.withOffset(CGVector(dx: width * (toLeft ? 0.3 : 0.7), dy: y))
            start.press(forDuration: 0.05, thenDragTo: end)
            Thread.sleep(forTimeInterval: 0.6)
            slides += 1
        }
    }

    /// **カプセルから錠前以外が出た**（#305）: 見本の1回目は錠前、2回目は金の星のチャーム（`TrunkSample.gachaOrder`）。
    /// 1回目（錠前）をしまって、もう1回回す。出なければ落とす
    func testCapturesTrunkGachaSecondDraw() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkRow(app, "trunk.gacha.open") else { return XCTFail("カプセルの機械の入口が無い") }
        for draw in 0..<2 {
            let insert = app.buttons["trunk.gacha.insert"].firstMatch
            guard insert.waitForExistence(timeout: 10), insert.isEnabled else { return XCTFail("\(draw + 1) 回目の硬貨を入れられない") }
            // 「硬貨を入れて回す」1つでハンドルが自分で1周する（2026-11-12 判断）
            insert.tap()
            let capsule = app.buttons["trunk.gacha.capsule"].firstMatch
            guard capsule.waitForExistence(timeout: 10) else { return XCTFail("1周してもカプセルが出ない") }
            capsule.tap()
            let keep = app.buttons["trunk.gachaOpen.keep"].firstMatch
            guard keep.waitForExistence(timeout: 10) else { return XCTFail("開けた画面が出ない") }
            Thread.sleep(forTimeInterval: 2)
            if draw == 1 { shoot(app, "98d-カプセルを開けた（チャーム）") }
            keep.tap()
            Thread.sleep(forTimeInterval: 1)
        }
    }

    // MARK: - 旅のトランクの中身と回したときの面（2026-10-18・板「旅のトランク」）

    /// 見本のメダル 10 枚（8 枠に 7 枚と「ほか 3」）・Pro とサポーターの番号（会員証）・すれちがいの見本（乗車券）
    private static let trunkInsideArgs = ["-JPPreviewTrunk", "YES", "-JPPreviewPro", "YES", "-JPPreviewSupporter", "7",
                                          "-JPPreviewPass", "YES",
                                          "-JPPreviewBadges",
                                          "earlyUser:1,first:1,prefectures:2,countries:1,seasons:1,morning:1,night:1,books:1,wish:1,supporter:1"]

    /// **ふたを開ける → 中身を手に取る**: 閉じた姿・開けた姿（胴に会員証と乗車券・ふたの裏にメダル）・
    /// メダルを持ち上げた・「ほか N」を持ち上げた。目印が無ければ落とす。押せる所は 44pt 以上
    /// トランクの中身を押して手に取る（持ち上がって出口「trunk.hold.go」が出るまで）。
    ///
    /// 🔴 2026-10-31 Mac run 41158764882 の `testCapturesTheirTrunk`: ふたが開き切って 10 秒たった会員証を押した記録は
    /// あるのに、録画でも画面の木でも何も持ち上がらず「会員証を押しても持ち上がらない」で落ちた（同じアプリの
    /// 3b1103c の回は通っている）。舞台にはふたを引く指（`LidDragPriority` の `highPriorityGesture`）が重なっていて、
    /// 押しがそちらに取られて中のボタンに届かない回があると見られる（根は確かめきれていない）。
    /// **前の出口が消えるのを待ってから押し**（戻した直後の消えかけの出口を「持ち上がった」と見ない）、
    /// 4 秒で持ち上がらず押せる所に残っていれば、押し直したことを記録に残してもう一度だけ押す。それでも出なければ false
    private func pickUp(_ item: XCUIElement, go: XCUIElement, in app: XCUIApplication) -> Bool {
        let gone = NSPredicate(format: "exists == false")
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: go)], timeout: 3)
        // 札 #424: 押す直前の見えない要素 `trunk.open.debug` の値（押し直しが要った回の原因を数で見る）
        let pre = trunkDebugValue(app)
        let began = Date()
        item.tap()
        if go.waitForExistence(timeout: 4) {
            notePick(app, item: item, outcome: "ok", pre: pre, since: began)
            return true
        }
        guard item.exists, item.isHittable else {
            let ok = go.waitForExistence(timeout: 6)
            notePick(app, item: item, outcome: ok ? "late" : "failed-unhittable", pre: pre, since: began)
            return ok
        }
        // 🔴 押し直す前の値（この回が「持ち上がらなかった回」）
        notePick(app, item: item, outcome: "missed", pre: pre, since: began)
        XCTContext.runActivity(named: "押しても持ち上がらなかったので押し直す（\(item.identifier)）") { activity in
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "押し直す前（\(item.identifier)）"
            shot.lifetime = .keepAlways
            activity.add(shot)
        }
        item.tap()
        let ok = go.waitForExistence(timeout: 10)
        notePick(app, item: item, outcome: ok ? "retry-ok" : "retry-failed", pre: pre, since: began)
        return ok
    }

    /// 見えない要素 `trunk.open.debug`（`TrunkPickProbe`・`-JPPreviewPerfProbe YES` のときだけ在る）の今の値
    private func trunkDebugValue(_ app: XCUIApplication) -> String {
        guard app.state == .runningForeground else { return "debug が読めない（アプリが前に居ない）" }
        let probe = app.descendants(matching: .any)["trunk.open.debug"].firstMatch
        guard probe.exists else { return "debug が読めない（要素が無い）" }
        return (probe.value as? String) ?? "debug が読めない（値が無い）"
    }

    /// 押した結果を1行で残す（ログ・活動の名前・添付）。`PERF-TRUNK` で引く
    private func notePick(_ app: XCUIApplication, item: XCUIElement, outcome: String, pre: String, since: Date) {
        let ms = Int(Date().timeIntervalSince(since) * 1000)
        if outcome != "ok" { pickMisses += 1 }
        let post = trunkDebugValue(app)
        let line = "PERF-TRUNK test=\(perfTestName) item=\(item.identifier) outcome=\(outcome) afterMs=\(ms)"
            + " hittable=\(item.exists && item.isHittable) PRE{\(pre)} POST{\(post)}"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
        if outcome != "ok" {
            let att = XCTAttachment(string: line)
            att.name = "trunk.open.debug \(outcome)（\(item.identifier)）"
            att.lifetime = .keepAlways
            add(att)
        }
    }

    /// 押して持ち上がらなかった回の数（`notePick`・`testTrunkPickRepeat` が最後に見る）
    private var pickMisses = 0

    /// **札 #424 の測り**: 開いたふたの中身を押す。新しく起動して → 開けて → 会員証・メダル・「ほか N」を戻しながら押す、を
    /// `rounds` 回。押す前の待ちは回ごとに替える（2 秒・10 秒）。押しが届かなかった回（`PERF-TRUNK … outcome=missed`）の
    /// `trunk.open.debug` の値で、A（引く指が押しを奪う）・B（`dragStart`/`lidSettled` が残る）・C（`held` が残る）を見分ける。
    /// 一度でも押し直しが要ったら最後に落とす（押し直しの仕組みが無くても通ることを数で示すため）
    func testTrunkPickRepeat() { trunkPickRounds([0, 1]) }
    func testTrunkPickRepeat2() { trunkPickRounds([2, 3]) }
    func testTrunkPickRepeat3() { trunkPickRounds([4, 5]) }
    func testTrunkPickRepeat4() { trunkPickRounds([6, 7]) }

    /// 1 回の起動で、会員証・メダル・「ほか N」・乗車券を 2 巡押す（1 つの試験は 5 分の上限に収まるよう 2 回の起動まで）
    private func trunkPickRounds(_ rounds: [Int]) {
        // 2026-11-10 判断: 既定の 300 秒では足りない。4 本とも 1 本で 2 回ずつ起動して回し、run 42765477592 で
        // 208〜221 秒（上限の 7 割）、PR #514 の run 42787091389 では回全体が平均 1.19 倍遅く、
        // 2 本目以降が 227〜262 秒、1 本目が 300 秒を越えて止められた（手順は同じで、どの手順も一様に遅い）。
        // `Tools/xcode-test.sh` の決まりどおり、既定は上げずにこの 4 本だけ実測の約 2.7 倍にする
        executionTimeAllowance = 600
        pickMisses = 0
        for round in rounds {
            let app = launchTrunk(Self.trunkInsideArgs + ["-JPPreviewPerfProbe", "YES"])
            defer { app.terminate() }
            guard openTrunk(app) else { return XCTFail("旅のトランクを開けない（\(round) 回目）") }
            guard openTrunkRow(app, "trunk.open") else { return XCTFail("「ふたを開ける」の入口が無い（\(round) 回目）") }
            // 開くとふたが自分で開く（2026-11-12 判断・前は「ふたを開ける」を押していた）
            let medal = app.buttons["trunk.inside.medal"].firstMatch
            guard medal.waitForExistence(timeout: 15) else { return XCTFail("開けたふたの裏にメダルが無い（\(round) 回目）") }
            Thread.sleep(forTimeInterval: round % 2 == 0 ? 2 : 10)
            let go = app.buttons["trunk.hold.go"].firstMatch
            let putBack = app.buttons["trunk.hold.putBack"].firstMatch
            for _ in 0..<2 {
                for id in ["trunk.inside.card", "trunk.inside.medal", "trunk.inside.more", "trunk.inside.tickets"] {
                    let item = app.buttons[id].firstMatch
                    guard item.waitForExistence(timeout: 10), item.isHittable else {
                        XCTContext.runActivity(named: "PERF-TRUNK round=\(round) item=\(id) 押せる所に無い \(trunkDebugValue(app))") { _ in }
                        continue
                    }
                    guard pickUp(item, go: go, in: app) else { XCTFail("\(id) を押しても持ち上がらない（\(round) 回目）"); return }
                    Thread.sleep(forTimeInterval: 0.5)
                    putBack.tap()
                }
            }
        }
        XCTAssertEqual(pickMisses, 0, "押しても持ち上がらなかった回が \(pickMisses) 回（PERF-TRUNK の行を見る）")
    }

    func testCapturesTrunkOpen() {
        let app = launchTrunk(Self.trunkInsideArgs + ["-JPPreviewPerfProbe", "YES"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkRow(app, "trunk.open") else { return XCTFail("「ふたを開ける」の入口が無い") }
        // 開くとふたが自分で開く（2026-11-12 判断）。「ふたを開ける」「中身を手に取る」のボタンは無い
        XCTAssertFalse(app.buttons["trunk.open.toggle"].firstMatch.exists, "「ふたを開ける」のボタンが残っている")
        let medal = app.buttons["trunk.inside.medal"].firstMatch
        guard medal.waitForExistence(timeout: 15) else { return XCTFail("開けたふたの裏にメダルが無い") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "100a-ふたを開けた")
        XCTAssertTrue(app.buttons["trunk.inside.card"].firstMatch.exists, "Pro の人の内ポケットに会員証が無い")
        XCTAssertTrue(app.buttons["trunk.inside.more"].firstMatch.exists, "メダル10枚なのに「ほか N」が無い")
        let go = app.buttons["trunk.hold.go"].firstMatch
        guard pickUp(medal, go: go, in: app) else { return XCTFail("メダルを押しても持ち上がらない") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "100b-中身を手に取った（メダル）")
        let putBack = app.buttons["trunk.hold.putBack"].firstMatch
        XCTAssertGreaterThanOrEqual(go.frame.height, 44, "出口のボタンが 44pt 未満")
        XCTAssertGreaterThanOrEqual(putBack.frame.height, 44, "「トランクに戻す」が 44pt 未満")
        putBack.tap()
        let more = app.buttons["trunk.inside.more"].firstMatch
        guard more.waitForExistence(timeout: 10), more.isHittable else { return XCTFail("戻したあと「ほか N」を押せない") }
        guard pickUp(more, go: go, in: app) else { return XCTFail("「ほか N」を押しても持ち上がらない") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "100c-中身を手に取った（ほかのメダル）")
        putBack.tap()
        let card = app.buttons["trunk.inside.card"].firstMatch
        guard card.waitForExistence(timeout: 5), card.isHittable else { return XCTFail("戻したあと会員証を押せない") }
        guard pickUp(card, go: go, in: app) else { return XCTFail("会員証を押しても持ち上がらない") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "100d-中身を手に取った（会員証）")
        putBack.tap()
    }

    /// **空のトランク**（メダルも会員証も乗車券も無い人・`-JPPreviewTrunk empty`）: 手に入れ方の3行と「写真を投稿する」
    func testCapturesTrunkOpenEmpty() {
        let app = launchTrunk(["-JPPreviewTrunk", "empty"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkRow(app, "trunk.open") else { return XCTFail("「ふたを開ける」の入口が無い") }
        let post = app.buttons["trunk.open.emptyPost"].firstMatch
        guard post.waitForExistence(timeout: 15) else { return XCTFail("空のトランクに「写真を投稿する」が無い") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "100e-空のトランク")
        XCTAssertGreaterThanOrEqual(post.frame.height, 44, "「写真を投稿する」が 44pt 未満")
    }

    /// **回したときの面**: 手に取って回す → 側面 → 背面 → 底（板 TrunkFaces）。向きのボタンが無ければ落とす
    func testCapturesTrunkSpinFaces() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES", "-JPPreviewPro", "YES"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        let spin = app.buttons["trunk.spin"].firstMatch
        guard spin.isHittable else { return XCTFail("トランクを押せない") }
        spin.tap()
        let close = app.buttons["trunk.spin.close"].firstMatch
        guard close.waitForExistence(timeout: 10) else { return XCTFail("回す画面が開かない") }
        // 面を描き終えるのを待ち、描いた時間を記録する（表を先に・残りを後で描く。引っかかりの見張り）
        let box = app.descendants(matching: .any)["trunk.spin.box"].firstMatch
        let ready = NSPredicate(format: "value BEGINSWITH %@", "faces-ready")
        if XCTWaiter().wait(for: [expectation(for: ready, evaluatedWith: box)], timeout: 20) == .completed {
            let took = (box.value as? String) ?? ""
            XCTContext.runActivity(named: "回す画面の面を描いた時間: \(took)") { _ in }
        } else {
            XCTFail("回す画面の面を描き終えない")
        }
        // 正面（吊るすタグ・チャーム・鍵が回しても消えない・#305）→ 側面 → 背面（背面のラベル・2026-12-11）→ 底
        for (id, name) in [("front", "91d-回した正面（吊るす部品）"), ("side", "91a-回した側面"), ("back", "91b-回した背面"),
                           ("bottom", "91c-回した底（蝶番と足）")] {
            let button = app.buttons["trunk.spin.view.\(id)"].firstMatch
            guard button.waitForExistence(timeout: 5) else { return XCTFail("向きのボタン \(id) が無い") }
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "向きのボタン \(id) が 44pt 未満")
            button.tap()
            Thread.sleep(forTimeInterval: 2)
            shoot(app, name)
        }
        close.tap()
    }

    // MARK: - 旅のトランクの重さを測る（2026-11-11・owner「旅のトランク重すぎるな」「重いのはトランクを回したり、Pro で使える
    // トランクの一覧を見たとき」）
    //
    // アプリ側の `TrunkPerfMeter`（`-JPPreviewTrunkPerf YES`・見えない要素 `trunk.perf`）の数を操作の前後で読み、差をログの
    // `TRUNKPERF:` の行に出す。主スレッドが止まった時刻と、止まっている最中の積み（`perf.probe` の `stalls=`・`samples=`）は
    // 最後に `PERF-PROBE` の行で残す。普段の回では流さない（`Tools/pick-ui-tests.py` の `ONLY_WHEN_NAMED`）。
    // 名指しは `screens=testMeasuresTrunk`。値は Mac の CI のシミュレーターのもの（実機ではない）。
    // `…Before` は 2026-11-11 の直しの前の作り（`-JPPreviewTrunkDiag spincont,spinlazy,spinlink`）で、同じ回の前後を比べる

    private static let trunkPerfArgs = ["-JPPreviewTrunk", "YES", "-JPPreviewPro", "YES", "-JPPreviewTrunkPerf", "YES",
                                        "-JPPreviewPerfProbe", "YES"]

    /// `trunk.perf` の値を「名前 → 欄=値」に分ける（`Process` の欄も同じ形）
    private func trunkPerf(_ app: XCUIApplication) -> [String: [String: String]] {
        let probe = app.descendants(matching: .any)["trunk.perf"].firstMatch
        guard probe.waitForExistence(timeout: 5) else { return [:] }
        // 読み上げの値は 0.5 秒ごとに読み直される。いちばん新しい値を読む
        Thread.sleep(forTimeInterval: 0.6)
        var out: [String: [String: String]] = [:]
        for entry in ((probe.value as? String) ?? "").split(separator: ";") {
            let words = entry.split(separator: " ")
            guard let name = words.first else { continue }
            var fields: [String: String] = ["_raw": words.dropFirst().joined(separator: " ")]
            for w in words.dropFirst() {
                let kv = w.split(separator: "=", maxSplits: 1)
                if kv.count == 2 { fields[String(kv[0])] = String(kv[1]) }
            }
            out[String(name)] = fields
        }
        return out
    }

    /// 1 つの操作の前後の差を行にする（回数・時間は差、コマの間隔は差、注記とメモリはそのまま）。
    /// 返す値は「名前.欄 → 差」（`GapMain.over100` など。試験の合否に使う）
    @discardableResult
    private func trunkPhase(_ app: XCUIApplication, _ label: String, lines: inout [String], _ body: () -> Void) -> [String: Double] {
        let before = trunkPerf(app)
        let start = Date()
        body()
        let secs = Date().timeIntervalSince(start)
        let after = trunkPerf(app)
        var deltas: [String: Double] = [:]
        if after.isEmpty { lines.append("\(label) | 数が読めない（trunk.perf が無い）"); return deltas }
        func d(_ k: String, _ f: String) -> Double {
            let v = (Double(after[k]?[f] ?? "") ?? 0) - (Double(before[k]?[f] ?? "") ?? 0)
            deltas["\(k).\(f)"] = v
            return v
        }
        if let a = after["Process"] {
            let cpu = d("Process", "cpu_ms")
            deltas["Process.mem_mb"] = Double(a["mem_mb"] ?? "") ?? 0
            lines.append(String(format: "%@ | Process secs=%.1f cpu_ms=%.0f cpu_pct=%.1f mem_mb_before=%@ mem_mb_after=%@ dev_mb_after=%@",
                                label, secs, cpu, cpu / max(secs, 0.001) / 10,
                                before["Process"]?["mem_mb"] ?? "-", a["mem_mb"] ?? "-", a["dev_mb"] ?? "-"))
        }
        for key in after.keys.sorted() where key != "Process" {
            let a = after[key]!
            if key.hasPrefix("Gap") {
                let frames = d(key, "frames")
                guard frames > 0 else { continue }
                // max は全体の最長（差は取れない）
                lines.append(String(format: "%@ | %@ frames=%.0f over25=%.0f over50=%.0f over100=%.0f dropped=%.0f excess_ms=%.1f avg_ms=%.2f max_all_ms=%@",
                                    label, key, frames, d(key, "over25"), d(key, "over50"), d(key, "over100"), d(key, "dropped"),
                                    d(key, "excess"), d(key, "sum") / max(frames, 1), a["max"] ?? "-"))
            } else if a["n"] != nil {
                let n = d(key, "n")
                guard n > 0 else { continue }
                let ms = d(key, "ms")
                lines.append(String(format: "%@ | %@ n=%.0f total_ms=%.1f avg_ms=%.2f slow=%.0f max_all_ms=%@",
                                    label, key, n, ms, ms / max(n, 1), d(key, "slow"), a["max"] ?? "-"))
            } else if before[key]?["_raw"] != a["_raw"] {
                // 生きている数・注記・途中のメモリは、変わったものだけ原文で
                lines.append("\(label) | \(key) \(a["_raw"] ?? "")")
            }
        }
        return deltas
    }

    private func trunkPerfReport(_ title: String, _ app: XCUIApplication, _ lines: [String]) {
        for line in lines { print("TRUNKPERF: \(perfTestName) \(line)") }
        let text = XCTAttachment(string: lines.joined(separator: "\n"))
        text.name = "計測（旅のトランク・\(title)）"
        text.lifetime = .keepAlways
        add(text)
        // 主スレッドの停止の起点と、止まっている最中の積み（`perf.probe`）
        notePerfProbe(app, label: title)
    }

    /// **回す**（owner「トランクを回したとき重い」）: 開く（面を描き終えるまで）→ 止まっている → 指で横・縦に払う →
    /// 止まり際の後 → 向きのボタン → 閉じる → もう一度開く。回している間の 1 コマ（`GapMain`・`GapSpin`・`SpinFrame`）・
    /// 主スレッドの停止・前後のメモリ。**直しの合否**（直しを戻すと落ちる）: 止まっている間に箱を描かない（2026-11-11 の
    /// 「動いている間だけ描く」）・2 回目に開くと絵を使い回す
    func testMeasuresTrunkSpin() { measureTrunkSpin(diag: nil) }
    /// 直しの前の作り（描き続ける・絵を塗り切らず使い回さない）。同じ回で前後を比べる。合否は付けない
    func testMeasuresTrunkSpinBefore() { measureTrunkSpin(diag: "spincont,spinlazy,spinlink") }
    /// 止まっている間も表示の刻みを止めない作り（2026-11-11 の `isPaused` の前）。止まっている間の CPU を比べる。合否は付けない
    func testMeasuresTrunkSpinLinkRunning() { measureTrunkSpin(diag: "spinlink") }

    /// **ラベルを貼る画面で指で運ぶ**（2026-12-11・ひゃんさん「トランク全体の動作周り軽くしたい」）: 手持ちの札をゆっくり運んで貼る。
    /// 運ぶ間は画面（`StickBody`）が毎コマ描き直される（run 2342: 画面 62 回に対し箱 5 回・札 19 回）。**直しの合否**（直しを戻すと落ちる）:
    /// そのたびに箱（`BoxBody`）と札（`LabelBody`）を描き直さない（渡す値が同じなら組み直さない・`TrunkBoxView` の `==`）
    func testMeasuresTrunkStick() {
        executionTimeAllowance = 300
        let app = launchTrunk(Self.trunkPerfArgs)
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        guard openTrunkRow(app, "trunk.stick.open") else { return XCTFail("「ラベルを貼る」の入口が無い") }
        guard app.buttons["trunk.stick.done"].firstMatch.waitForExistence(timeout: 10) else { return XCTFail("貼る画面が開かない") }
        var lines: [String] = []
        trunkPhase(app, "貼る画面・止まっている", lines: &lines) { Thread.sleep(forTimeInterval: 2) }
        let cell = app.buttons.matching(identifier: "trunk.stick.tray").firstMatch
        let trunk = app.descendants(matching: .any)["trunk.stick.trunk"].firstMatch
        guard cell.waitForExistence(timeout: 5), trunk.exists else { return XCTFail("手持ちの札かトランクが無い") }
        let carried = trunkPhase(app, "手持ちの札を運んで貼る", lines: &lines) {
            cell.press(forDuration: 0.3, thenDragTo: trunk, withVelocity: .slow, thenHoldForDuration: 0.3)
            Thread.sleep(forTimeInterval: 1.5)
        }
        trunkPerfReport("ラベルを貼る", app, lines)
        let stick = carried["StickBody.n"] ?? 0, box = carried["BoxBody.n"] ?? 0
        // 運ぶ間は画面が毎コマ描き直される（少なければ運べていない）
        XCTAssertGreaterThanOrEqual(stick, 20, "手持ちの札を運べていない（画面の描き直し \(Int(stick)) 回）")
        // 貼った瞬間は値が変わるので数回は描く。運ぶ間の毎コマは描かない
        XCTAssertLessThanOrEqual(box, max(6, stick / 4), "札を運ぶ間に、箱を毎コマ描き直している（画面 \(Int(stick)) 回、箱 \(Int(box)) 回）")
    }

    private func measureTrunkSpin(diag: String?) {
        executionTimeAllowance = 600
        let app = launchTrunk(Self.trunkPerfArgs + (diag.map { ["-JPPreviewTrunkDiag", $0] } ?? []))
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        var lines: [String] = []
        trunkPhase(app, "トランクの画面・止まっている", lines: &lines) { Thread.sleep(forTimeInterval: 3) }
        let spin = app.buttons["trunk.spin"].firstMatch
        let box = app.descendants(matching: .any)["trunk.spin.box"].firstMatch
        let close = app.buttons["trunk.spin.close"].firstMatch
        for round in 1...2 {
            guard spin.waitForExistence(timeout: 10), spin.isHittable else { return XCTFail("トランクを押せない（\(round) 回目）") }
            var marker = ""
            var wall = 0.0
            let opened = trunkPhase(app, "回す画面を開く\(round)（面を描き終えるまで）", lines: &lines) {
                let began = Date()
                spin.tap()
                let ready = NSPredicate(format: "value BEGINSWITH %@", "faces-ready")
                if XCTWaiter().wait(for: [expectation(for: ready, evaluatedWith: box)], timeout: 20) == .completed {
                    marker = (box.value as? String) ?? ""
                    wall = Date().timeIntervalSince(began)
                } else {
                    XCTFail("回す画面の面を描き終えない（\(round) 回目）")
                }
            }
            lines.append(String(format: "回す画面を開く%d | %@ test_wall_to_ready_s=%.2f（XCUITest の待ちを含む）", round, marker, wall))
            if diag == nil, round == 2 {
                XCTAssertGreaterThanOrEqual(opened["SpinReuse.n"] ?? 0, 1, "2 回目に開いても絵を使い回していない")
            }
            let still = trunkPhase(app, "回す画面・止まっている\(round)", lines: &lines) { Thread.sleep(forTimeInterval: 4) }
            if diag == nil {
                // 止まっている 4 秒（前の作りは 240 コマ）に描くのは、出した直後の数コマまで
                XCTAssertLessThanOrEqual(still["SpinFrame.n"] ?? 0, 12, "止まっている間も箱を描き続けている（\(round) 回目）")
            }
            trunkPhase(app, "回す画面・指で払う\(round)", lines: &lines) {
                for i in 0..<2 {
                    let top = box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
                    let bottom = box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
                    let (from, to) = i % 2 == 0 ? (top, bottom) : (bottom, top)
                    from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0)
                }
                // 最後は横に払って離す（惰性で回る）
                for i in 0..<6 {
                    let left = box.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
                    let right = box.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
                    let (from, to) = i % 2 == 0 ? (right, left) : (left, right)
                    from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0)
                }
            }
            // 惰性で回り終える間（止まり際まで描く）と、止まりきった後
            let coasting = trunkPhase(app, "回す画面・離した後の惰性\(round)", lines: &lines) { Thread.sleep(forTimeInterval: 6) }
            let settled = trunkPhase(app, "回す画面・止まりきった後\(round)", lines: &lines) { Thread.sleep(forTimeInterval: 4) }
            let perf = trunkPerf(app)
            let applied = perf["SpinApplied"]?["_raw"] ?? "-", drawn = perf["SpinDrawn"]?["_raw"] ?? "-"
            lines.append("回す画面・止まりきった後\(round) | 書いた向き \(applied) | 描いた向き \(drawn)")
            if diag == nil {
                XCTAssertGreaterThanOrEqual(Int(perf["SpinLinkPaused"]?["n"] ?? "") ?? 0, 1, "止まっても表示の刻みを止めていない（\(round) 回目）")
                XCTAssertGreaterThan(coasting["SpinFrame.n"] ?? 0, 0, "離した後の惰性を描いていない（\(round) 回目）")
                XCTAssertLessThanOrEqual(settled["SpinFrame.n"] ?? 0, 12, "止まりきった後も箱を描き続けている（\(round) 回目）")
                XCTAssertEqual(applied, drawn, "止まり際の向きを描いていない（\(round) 回目）")
            }
            trunkPhase(app, "回す画面・向きのボタン\(round)", lines: &lines) {
                for id in ["side", "back", "bottom", "front"] {
                    let button = app.buttons["trunk.spin.view.\(id)"].firstMatch
                    if button.waitForExistence(timeout: 5) { button.tap() }
                    Thread.sleep(forTimeInterval: 1.5)
                }
            }
            trunkPhase(app, "回す画面を閉じた後\(round)", lines: &lines) {
                close.tap()
                Thread.sleep(forTimeInterval: 4)
            }
        }
        trunkPerfReport("回す" + (diag.map { "・\($0)" } ?? ""), app, lines)
    }

    /// **メモリの内訳**（2026-11-11・run 1014 / 1019 で、回す画面の絵をトランクの画面で先に作るとメモリが戻らないと分かった）。
    /// トランクの画面 → 回す画面 → 閉じた後で、アプリの段ごとの印（`SpinReady`・`SpinGone`・`SpinGoneLater`）の
    /// phys_footprint と user_tag 別をログの `TRUNKMEM:` に出す。
    /// 今の作りと直しの前（`spincont,spinlazy,spinlink`）を、それぞれ起動し直して比べる
    func testMeasuresTrunkMemory() { measureTrunkMemory(diag: nil) }
    func testMeasuresTrunkMemoryBefore() { measureTrunkMemory(diag: "spincont,spinlazy,spinlink") }
    /// **回す箱の絵を塗る時間の内訳**（2026-11-11・測るだけ）: `-JPPreviewTrunkDiag rastercost` でトランクの画面を開くと、アプリが
    /// 回す箱の正面・背面と同じ絵を部品を 1 つずつ外して描き、組む時間と塗る時間を `RasterCost…` に残す。ログの `TRUNKRASTER:` に出す
    func testMeasuresTrunkRasterCost() {
        executionTimeAllowance = 300
        let app = launchTrunk(Self.trunkPerfArgs + ["-JPPreviewTrunkDiag", "rastercost"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        let until = Date().addingTimeInterval(150)
        var perf: [String: [String: String]] = [:]
        while Date() < until {
            perf = trunkPerf(app)
            if perf["RasterCostDone"] != nil { break }
            Thread.sleep(forTimeInterval: 2)
        }
        XCTAssertNotNil(perf["RasterCostDone"], "塗る時間の内訳を測り終えない")
        for key in perf.keys.sorted() where key.hasPrefix("RasterCost") && key != "RasterCostDone" {
            print("TRUNKRASTER: \(perf[key]?["_raw"] ?? "")")
        }
    }

    /// **文字を太くする設定が回す箱の正面の絵に効くか**（2026-11-11・確かめ役の指摘）: 正面と同じ絵を
    /// `legibilityWeight` なし・regular・bold で描き、違う画素の割合を残す（効くなら端末の絵の合図に入れておく必要がある）
    func testMeasuresTrunkBoldText() {
        executionTimeAllowance = 300
        let app = launchTrunk(Self.trunkPerfArgs + ["-JPPreviewTrunkDiag", "boldcheck"])
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        let until = Date().addingTimeInterval(120)
        var perf: [String: [String: String]] = [:]
        while Date() < until {
            perf = trunkPerf(app)
            if perf["BoldCheckDone"] != nil { break }
            Thread.sleep(forTimeInterval: 2)
        }
        XCTAssertNotNil(perf["BoldCheckDone"], "文字の太さの比べを終えない")
        print("TRUNKBOLD: \(perf["BoldCheck"]?["_raw"] ?? "")")
    }

    /// **1 回目に開く間の止まり**（2026-11-11）: 前の作りと今の作りを交互に 3 回ずつ起動し、回す画面を初めて開く間の
    /// 主スレッドの止まりを同じ回で比べる（run 1019: 今 5.25 秒・前 3.41 秒が揺れか悪化かを見る）。止まっている最中の積みも残す
    func testMeasuresTrunkSpinFirstOpen() {
        // 4 つの作り × 3 回の起動で 10 分を超えた（run 1057・時間切れで数が出なかった）
        executionTimeAllowance = 1200  // UI テストの上限（`Tools/xcode-test.sh` の UI_TIME_MAXIMUM）
        var lines: [String] = []
        for pair in 1...3 {
            // 前の作り → 今（端末の正面の絵を消してから＝トランクが変わった後の 1 回目）→ 今（その次＝端末の絵を使う）
            for diag in ["spincont,spinlazy,spinlink", "spindiskclear", "spindiskfront", "now"] {
                let app = launchTrunk(Self.trunkPerfArgs + (diag == "now" ? [] : ["-JPPreviewTrunkDiag", diag]))
                defer { app.terminate() }
                guard openTrunk(app) else { XCTFail("旅のトランクを開けない"); continue }
                Thread.sleep(forTimeInterval: 3)
                let box = app.descendants(matching: .any)["trunk.spin.box"].firstMatch
                trunkPhase(app, "\(diag) \(pair) 回目・回す画面を初めて開く（面を描き終えて 3 秒）", lines: &lines) {
                    app.buttons["trunk.spin"].firstMatch.tap()
                    let ready = NSPredicate(format: "value BEGINSWITH %@", "faces-ready")
                    _ = XCTWaiter().wait(for: [expectation(for: ready, evaluatedWith: box)], timeout: 20)
                    Thread.sleep(forTimeInterval: 3)
                }
                noteSpinDisk(app, diag: diag == "now" ? nil : diag)
                notePerfProbe(app, label: "初めて開く・\(diag)・\(pair)")
            }
        }
        for line in lines where line.contains("GapMain") || line.contains("| Spin") || line.contains("| TexL") || line.contains("| Process") {
            print("TRUNKPERF: \(perfTestName) \(line)")
        }
    }

    private func measureTrunkMemory(diag: String?) {
        executionTimeAllowance = 400
        let app = launchTrunk(Self.trunkPerfArgs + (diag.map { ["-JPPreviewTrunkDiag", $0] } ?? []))
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        let tag = diag ?? "now"
        func dump(_ label: String) {
            let perf = trunkPerf(app)
            print("TRUNKMEM: \(tag) \(label) | Process mem_mb=\(perf["Process"]?["mem_mb"] ?? "-") int_mb=\(perf["Process"]?["int_mb"] ?? "-") cmp_mb=\(perf["Process"]?["cmp_mb"] ?? "-")")
            for key in perf.keys.sorted() where key.hasPrefix("Mem") || key.hasPrefix("VM") || key == "WarmPx" || key == "SpinScene" {
                print("TRUNKMEM: \(tag) \(label) | \(key) \(perf[key]?["_raw"] ?? "")")
            }
        }
        Thread.sleep(forTimeInterval: 9)
        dump("トランクの画面（9秒後）")
        app.buttons["trunk.spin"].firstMatch.tap()
        let box = app.descendants(matching: .any)["trunk.spin.box"].firstMatch
        let ready = NSPredicate(format: "value BEGINSWITH %@", "faces-ready")
        guard XCTWaiter().wait(for: [expectation(for: ready, evaluatedWith: box)], timeout: 20) == .completed else {
            return XCTFail("回す画面の面を描き終えない")
        }
        Thread.sleep(forTimeInterval: 4)
        dump("回す画面（4秒後）")
        app.buttons["trunk.spin.close"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 6)
        dump("閉じた後（6秒後）")
    }

    /// **Pro で使えるトランクの一覧**（owner「Pro で使えるトランクの一覧を見たとき重い」）: 型の画面 → 特別なトランク（6 型）を開く
    /// （開くまで）→ 縦に送る（measure・送りのコマ落ち）→ 戻る、を 2 回。札を作った回数・作られているトランクの絵の数・
    /// メモリの増え方と戻り方
    func testMeasuresTrunkProModels() { measureTrunkPro(diag: nil) }

    private func measureTrunkPro(diag: String?) {
        executionTimeAllowance = 600
        let app = launchTrunk(Self.trunkPerfArgs + (diag.map { ["-JPPreviewTrunkDiag", $0] } ?? []))
        guard openTrunk(app) else { return XCTFail("旅のトランクを開けない") }
        var lines: [String] = []
        trunkPhase(app, "トランクの画面・止まっている", lines: &lines) { Thread.sleep(forTimeInterval: 3) }
        trunkPhase(app, "型の画面を開く", lines: &lines) {
            guard openTrunkRow(app, "trunk.models") else { return XCTFail("型の行が無い") }
            _ = app.buttons["trunk.models.pro"].firstMatch.waitForExistence(timeout: 10)
            Thread.sleep(forTimeInterval: 2)
        }
        let proRow = app.buttons["trunk.models.pro"].firstMatch
        let card = app.buttons["trunk.proModels.card"].firstMatch
        for round in 1...2 {
            scrollTo(proRow, in: app)
            guard proRow.isHittable else { return XCTFail("特別なトランクの行を押せない（\(round) 回目）") }
            var opened = 0.0
            trunkPhase(app, "特別なトランクを開く\(round)（札が出るまで＋2秒）", lines: &lines) {
                let began = Date()
                proRow.tap()
                _ = card.waitForExistence(timeout: 15)
                opened = Date().timeIntervalSince(began)
                Thread.sleep(forTimeInterval: 2)
            }
            lines.append(String(format: "特別なトランクを開く%d | test_wall_to_card_s=%.2f（XCUITest の待ちを含む）", round, opened))
            trunkPhase(app, "特別なトランク・止まっている\(round)", lines: &lines) { Thread.sleep(forTimeInterval: 3) }
            trunkPhase(app, "特別なトランク・縦に送る\(round)", lines: &lines) {
                if round == 1 {
                    let options = XCTMeasureOptions()
                    options.iterationCount = 3
                    measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric, XCTCPUMetric(application: app),
                                      XCTMemoryMetric(application: app)], options: options) {
                        app.swipeUp(velocity: .fast)
                        app.swipeUp(velocity: .fast)
                        app.swipeDown(velocity: .fast)
                        app.swipeDown(velocity: .fast)
                    }
                } else {
                    for _ in 0..<3 {
                        app.swipeUp(velocity: .fast)
                        app.swipeUp(velocity: .fast)
                        app.swipeDown(velocity: .fast)
                        app.swipeDown(velocity: .fast)
                    }
                }
            }
            trunkPhase(app, "特別なトランクから戻った後\(round)", lines: &lines) {
                goBack(app)
                Thread.sleep(forTimeInterval: 4)
            }
        }
        trunkPerfReport("特別なトランク" + (diag.map { "・\($0)" } ?? ""), app, lines)
    }

    // MARK: - 直しの前後で絵が同じか（2026-11-11・画素の差。owner はトランクの見た目を妥協しない）
    //
    // 同じ見本で、前の作り（`-JPPreviewTrunkDiag`）と今の作りを起動し直して同じ所を撮り、画素の差をログの `TRUNKPIXEL:` に出す。
    // 公開リポジトリでは絵が残らないので、数で比べる。差のある画素（どれかの色が 2 より大きく違う）が 0.1% を越えたら落とす

    struct TrunkPixelDiff {
        var width = 0
        var height = 0
        var meanAbs = 0.0
        var maxAbs = 0
        /// どれかの色が 2 より大きく違う画素の割合（%）
        var over2Pct = 0.0
        var over16Pct = 0.0
        var sizeMismatch = false

        var line: String {
            sizeMismatch ? "size-mismatch"
                : String(format: "w=%d h=%d mean_abs=%.4f max_abs=%d over2_pct=%.4f over16_pct=%.4f",
                         width, height, meanAbs, maxAbs, over2Pct, over16Pct)
        }
    }

    /// 2 枚の絵の画素の差（RGBA 8 ビット・sRGB に並べ直して比べる）
    private func pixelDiff(_ a: UIImage, _ b: UIImage) -> TrunkPixelDiff {
        func rgba(_ image: UIImage) -> (Int, Int, [UInt8])? {
            guard let cg = image.cgImage else { return nil }
            let w = cg.width, h = cg.height
            var data = [UInt8](repeating: 0, count: w * h * 4)
            let ok = data.withUnsafeMutableBytes { raw -> Bool in
                guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            return ok ? (w, h, data) : nil
        }
        var out = TrunkPixelDiff()
        guard let ra = rgba(a), let rb = rgba(b), ra.0 == rb.0, ra.1 == rb.1 else {
            out.sizeMismatch = true
            return out
        }
        let wa = ra.0, ha = ra.1, da = ra.2, db = rb.2
        out.width = wa
        out.height = ha
        var sum = 0, maxAbs = 0, over2 = 0, over16 = 0
        for p in 0..<(wa * ha) {
            var pixelMax = 0
            for c in 0..<3 {
                let diff = abs(Int(da[p * 4 + c]) - Int(db[p * 4 + c]))
                sum += diff
                pixelMax = max(pixelMax, diff)
            }
            maxAbs = max(maxAbs, pixelMax)
            if pixelMax > 2 { over2 += 1 }
            if pixelMax > 16 { over16 += 1 }
        }
        let pixels = Double(wa * ha)
        out.meanAbs = Double(sum) / (pixels * 3)
        out.maxAbs = maxAbs
        out.over2Pct = Double(over2) / pixels * 100
        out.over16Pct = Double(over16) / pixels * 100
        return out
    }

    private func notePixel(_ label: String, _ diff: TrunkPixelDiff, _ a: UIImage, _ b: UIImage) {
        let line = "TRUNKPIXEL: \(perfTestName) \(label) | \(diff.line)"
        print(line)
        XCTContext.runActivity(named: line) { activity in
            for (name, image) in [("前", a), ("今", b)] {
                let shot = XCTAttachment(image: image)
                shot.name = "\(label)（\(name)）"
                shot.lifetime = .keepAlways
                activity.add(shot)
            }
        }
        XCTAssertFalse(diff.sizeMismatch, "\(label): 前と今で絵の大きさが違う")
        XCTAssertLessThanOrEqual(diff.over2Pct, 0.1, "\(label): 前と今で絵が違う（\(diff.line)）")
    }

    /// 端末の正面の絵: 消してから開いた回は書き終えるまで待ち（次の起動で読めるように）、今の作りの回は読んだかを確かめる
    private func noteSpinDisk(_ app: XCUIApplication, diag: String?) {
        if diag == "spindiskclear" {
            let until = Date().addingTimeInterval(20)
            while Date() < until, trunkPerf(app)["SpinDiskSaved"] == nil { Thread.sleep(forTimeInterval: 1) }
            XCTAssertNotNil(trunkPerf(app)["SpinDiskSaved"], "正面の絵を端末に書き終えない")
            print("TRUNKPERF: \(perfTestName) 端末に置いた絵 | SpinDiskBytes \(trunkPerf(app)["SpinDiskBytes"]?["_raw"] ?? "-")")
        } else if diag == nil {
            let perf = trunkPerf(app)
            XCTAssertNotNil(perf["SpinDiskHit"], "端末に置いた正面の絵を使っていない")
            XCTAssertNotNil(perf["SpinDiskSidesHit"], "端末に置いた側面などの絵を使っていない")
        } else if diag == "spindiskfront" {
            XCTAssertNotNil(trunkPerf(app)["SpinDiskHit"], "端末に置いた正面の絵を使っていない")
        }
    }

    /// 回す箱を、開いた直後・向きのボタンで止めた所（側面・背面・底・正面）で撮る
    private func shootSpinFaces(diag: String?) -> [(String, UIImage)] {
        let app = launchTrunk(Self.trunkPerfArgs + (diag.map { ["-JPPreviewTrunkDiag", $0] } ?? []))
        defer { app.terminate() }
        guard openTrunk(app) else { XCTFail("旅のトランクを開けない"); return [] }
        app.buttons["trunk.spin"].firstMatch.tap()
        let box = app.descendants(matching: .any)["trunk.spin.box"].firstMatch
        let ready = NSPredicate(format: "value BEGINSWITH %@", "faces-ready")
        guard XCTWaiter().wait(for: [expectation(for: ready, evaluatedWith: box)], timeout: 20) == .completed else {
            XCTFail("回す画面の面を描き終えない")
            return []
        }
        Thread.sleep(forTimeInterval: 3)
        noteSpinDisk(app, diag: diag)
        var shots = [("開いた直後", box.screenshot().image)]
        for id in ["side", "back", "bottom", "front"] {
            let button = app.buttons["trunk.spin.view.\(id)"].firstMatch
            guard button.waitForExistence(timeout: 5) else { XCTFail("向きのボタン \(id) が無い"); return shots }
            button.tap()
            // 寄せ終えて止まるまで（止まり際まで描かれているか）
            Thread.sleep(forTimeInterval: 3)
            shots.append(("向き \(id)", box.screenshot().image))
        }
        return shots
    }

    /// **回す箱**: 前の作り（描き続ける・後で塗る絵）と今の作り（動く間だけ描く・塗り切った絵）で、止まった絵が同じか
    func testTrunkSpinMatchesBefore() {
        executionTimeAllowance = 500
        let before = shootSpinFaces(diag: "spincont,spinlazy,spinlink")
        // 同じ作りを 2 回起動した差（撮り方の揺れ）。今と前の差がこれと同じ程度なら、直しによる差ではない
        let again = shootSpinFaces(diag: "spincont,spinlazy,spinlink")
        // 今の作り: 端末の正面の絵を消してから（その場で塗る）と、その次（端末に置いた PNG を読む）の両方
        let cold = shootSpinFaces(diag: "spindiskclear")
        let now = shootSpinFaces(diag: nil)
        guard before.count == now.count, again.count == now.count, cold.count == now.count, !now.isEmpty else {
            return XCTFail("撮れた数が前と今で違う")
        }
        for (b, c) in zip(before, cold) {
            notePixel("回す箱（端末の絵なし）・\(c.0)", pixelDiff(b.1, c.1), b.1, c.1)
        }
        for (b, a) in zip(before, again) {
            let line = "TRUNKPIXEL: \(perfTestName) 揺れ（前と前）・\(a.0) | \(pixelDiff(b.1, a.1).line)"
            print(line)
            XCTContext.runActivity(named: line) { _ in }
        }
        for (b, n) in zip(before, now) {
            notePixel("回す箱（端末の絵あり）・\(n.0)", pixelDiff(b.1, n.1), b.1, n.1)
        }
    }

    // MARK: - 人のトランク（2026-10-18・板 TheirTrunk・TheirInside・ProfileTrunk）

    /// **人のトランク**（`-JPPreviewTheirTrunk`・Debug のみ。サーバーには何も送らない見本）: ホームの写真 → 作者の
    /// プロフィールのトランクの段 → 人のトランク（ラベルを選ぶ・地名の無いラベル）→ 回す → ふたを開ける。
    /// 作者の行が出ない（写真の並び次第）なら撮らずに抜ける。**プロフィールが出たのに段が無ければ落とす**。押せる所は 44pt 以上
    func testCapturesTheirTrunk() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        // 人のページの見出し（公開プロフィール）は本番から読む（staging にこの人は居ない・一巡と同じ）
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewTheirTrunk", "YES"]
        enablePerfProbe(app) // 札 #424: 見えない要素 `trunk.open.debug`
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20) else { return XCTFail("タブが出ない") }

        let firstPhoto = app.buttons["feed.photo"].firstMatch
        var pushes = 0
        while !(firstPhoto.waitForExistence(timeout: 2) && firstPhoto.isHittable), pushes < 8 {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            from.press(forDuration: 0.05, thenDragTo: to)
            pushes += 1
        }
        guard firstPhoto.exists, firstPhoto.isHittable else { return }
        firstPhoto.tap()
        let toAuthor = app.buttons["photo.author"].firstMatch
        revealAboveComposer(app, toAuthor)
        guard toAuthor.exists, toAuthor.isHittable else { return }
        toAuthor.tap()

        let card = app.buttons["profile.trunk"].firstMatch
        guard card.waitForExistence(timeout: 15) else { return XCTFail("人のプロフィールにトランクの段が無い") }
        scrollTo(card, in: app)
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "101-人のプロフィールのトランク")
        XCTAssertGreaterThanOrEqual(card.frame.height, 44, "トランクの段が 44pt 未満")
        card.tap()

        let open = app.buttons["trunk.their.open"].firstMatch
        guard open.waitForExistence(timeout: 15) else { return XCTFail("人のトランクの画面が開かない") }
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "101a-人のトランク")
        for id in ["trunk.their.open", "trunk.their.spin"] {
            XCTAssertGreaterThanOrEqual(app.buttons[id].firstMatch.frame.height, 44, "\(id) が 44pt 未満")
        }
        let labels = app.buttons.matching(identifier: "trunk.their.label")
        XCTAssertGreaterThan(labels.count, 0, "トランクのラベルが押せない")
        for i in 0..<labels.count {
            let frame = labels.element(boundBy: i).frame
            XCTAssertGreaterThanOrEqual(min(frame.width, frame.height), 44 - 0.5, "ラベルの押せる所が 44pt 未満")
        }
        // 地名の無いラベル（地名なしの形）を選ぶ
        let sealed = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@",
                                                      "trunk.their.label", "旅の記録")).firstMatch
        if sealed.exists, sealed.isHittable {
            sealed.tap()
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "101b-人のトランク（地名の無いラベル）")
        } else {
            XCTFail("見本の地名の無いラベルが押せない")
        }

        app.buttons["trunk.their.spin"].firstMatch.tap()
        let close = app.buttons["trunk.spin.close"].firstMatch
        if close.waitForExistence(timeout: 10) {
            Thread.sleep(forTimeInterval: 3)
            shoot(app, "101d-人のトランクを回した")
            close.tap()
        } else {
            XCTFail("人のトランクを回す画面が開かない")
        }

        guard open.waitForExistence(timeout: 10), open.isHittable else { return XCTFail("「ふたを開ける」が押せない") }
        open.tap()
        let medal = app.buttons["trunk.inside.medal"].firstMatch
        guard medal.waitForExistence(timeout: 15) else { return XCTFail("人のトランクのふたが開かない") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "101c-人のトランクの中")
        XCTAssertFalse(app.buttons["trunk.open.emptyPost"].firstMatch.exists, "人のトランクに「写真を投稿する」が出る")
        XCTAssertFalse(app.buttons["trunk.open.toggle"].firstMatch.exists, "人のトランクに開け閉めのボタンが出る")

        // 会員証を手に取って回す（番号と始めた年月を出さない）
        let go = app.buttons["trunk.hold.go"].firstMatch
        let putBack = app.buttons["trunk.hold.putBack"].firstMatch
        let insideCard = app.buttons["trunk.inside.card"].firstMatch
        guard insideCard.waitForExistence(timeout: 5), insideCard.isHittable else { return XCTFail("人のトランクの内ポケットに会員証が無い") }
        guard pickUp(insideCard, go: go, in: app) else { return XCTFail("会員証を押しても持ち上がらない") }
        go.tap()
        let viewerClose = app.buttons["supporter.viewer.close"].firstMatch
        guard viewerClose.waitForExistence(timeout: 10) else { return XCTFail("会員証を回す画面が開かない") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "101e-人の会員証を回す（番号なし）")
        XCTAssertFalse(app.staticTexts["supporter.viewer.number"].firstMatch.exists, "人の会員証を回す画面に番号が出る")
        let numbered = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "No.")).firstMatch
        XCTAssertFalse(numbered.exists, "人の会員証を回す画面に番号が出る")
        viewerClose.tap()

        // わたしの乗車券を手に取って回す
        let tickets = app.buttons["trunk.inside.tickets"].firstMatch
        guard tickets.waitForExistence(timeout: 10), tickets.isHittable else { return XCTFail("人のトランクに乗車券が無い") }
        guard pickUp(tickets, go: go, in: app) else { return XCTFail("乗車券を押しても持ち上がらない") }
        XCTAssertGreaterThanOrEqual(putBack.frame.height, 44, "「トランクに戻す」が 44pt 未満")
        go.tap()
        guard app.descendants(matching: .any)["trunk.their.ticket"].firstMatch.waitForExistence(timeout: 10) else {
            return XCTFail("乗車券を回す画面が開かない")
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "101f-人の乗車券を回す")
    }

    // MARK: - アイコンとカバー（#304・2026-10-18・板「12 アイコンとカバー」）

    /// マイページの「投稿」の右隣の札（「人気」は、いいねの付いた写真が足りる利用者だけに出る）
    private func rightOfPosts(_ app: XCUIApplication) -> XCUIElement {
        let popular = app.buttons["profile.tab.popular"].firstMatch
        return popular.exists ? popular : app.buttons["profile.tab.trips"].firstMatch
    }

    /// 起動（見本の利用者・`-JPPreviewNoCover` でカバーが無い姿）してマイページを開く
    /// - Parameter userId: 端末に残る操作（ブロック）をする試験は、ほかの試験と違う人にする
    private func launchProfileLooks(_ extra: [String] = [], userId: String? = nil) -> XCUIApplication {
        let userId = userId ?? Self.previewUserId
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", userId]
        app.launchArguments += ["-foundingGift.done.\(userId)", "YES"]
        app.launchArguments += extra
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agreeUntilGone(agree) }
        return app
    }

    /// 同意の画面を押して、閉じたことを確かめる。**押しが届かない回がある**（2026-10-31 Mac run 772 の
    /// `testCapturesCoverOffer`: 「同意して…」を押した記録はあるのに、アプリの画面の木は 45 秒後も同意の画面のまま
    /// ＝差し出しが出るはずのホームへ進まず「差し出しが出ない」で落ちた）。消えなければもう一度押し、
    /// それでも残れば**ここで落とす**（後の段で別の理由に見せない）
    private func agreeUntilGone(_ agree: XCUIElement) {
        let gone = NSPredicate(format: "exists == false")
        for _ in 0..<2 {
            agree.tap()
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: agree)], timeout: 5) == .completed { return }
            guard agree.exists, agree.isHittable else { break }
        }
        XCTAssertFalse(agree.exists, "同意の画面が閉じない（「同意して…」を押しても進まない）")
    }

    /// **マイページ 案 A**（2026-12-02 owner「マイページは確かにこのかんじいいね！」・札 #794）。表紙は 150 に細く、
    /// 曲は見出しの中の曲の行（高さ 44、曲名と歌手名の2段、右に「Apple Music で聴く ↗」）、旅の記録と行った県は
    /// 高さ 44 の一行（2026-12-28）、0件のハイライトは列を出さない。
    /// 開いてすぐ写真の格子が2段見える（2段目の上端が下のタブより上）ことを値で見て、日本語・英語・大きい文字と長い名前・
    /// 長い曲名と歌手名・旅の記録が0で曲も表紙も無い姿を1枚ずつ撮る。札を押した先の旅の記録の画面も撮る。
    /// 2026-12-10（owner「曲の枠は少し小さすぎる」）: 曲の行は高さ 44（ジャケット 44・曲名と歌手名の2段）。
    /// 出なければ撮らない（この試験の決まり）。曲の行が 44pt 未満・リンクが同じ段に無い・札が 64pt 未満・2段目が見えないなら落とす
    func testCapturesMyPageCompactHeader() {
        struct Case { let lang: String; let locale: String; let extra: [String]; let tag: String }
        let longName = ["-JPPreviewDisplayName", "とても長い名前の旅人さんのアカウント名です"]
        let cases = [
            Case(lang: "ja", locale: "ja_JP", extra: [], tag: "日本語"),
            Case(lang: "en", locale: "en_US", extra: [], tag: "英語"),
            Case(lang: "ja", locale: "ja_JP", extra: longName + Self.largeText, tag: "長い名前と大きい文字"),
            Case(lang: "ja", locale: "ja_JP",
                 extra: ["-JPPreviewSongTitle", "とても長い曲の名前が入ったときにどこで切れるかを見るための曲名",
                         "-JPPreviewSongArtist", "とても長いアーティストの名前とその仲間たちのバンド"],
                 tag: "長い曲名と歌手名"),
            Case(lang: "ja", locale: "ja_JP",
                 extra: ["-JPPreviewNoTravel", "YES", "-JPPreviewNoSong", "YES", "-JPPreviewBareHeader", "YES"],
                 tag: "旅の記録が0、曲と表紙なし"),
        ]
        for c in cases {
            let app = XCUIApplication.jp()
            app.launchArguments += ["-legal.consent.version", "0"]
            app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
            app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
            app.launchArguments += ["-AppleLanguages", "(\(c.lang))", "-AppleLocale", c.locale]
            app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
            app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
            app.launchArguments += c.extra
            app.launch()
            defer { app.terminate() }

            let agree = app.buttons["legal.agree"]
            if agree.waitForExistence(timeout: 30) { agreeUntilGone(agree) }
            let tabBar = app.tabBars.firstMatch
            guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
            tabBar.buttons.element(boundBy: 4).tap()
            guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 20) else { return }
            let summary = app.descendants(matching: .any)["profile.travelSummary"].firstMatch
            guard summary.waitForExistence(timeout: 20) else { return XCTFail("\(c.tag): 旅の記録の一行が無い") }
            // カバー・写真・数は通信で来る
            Thread.sleep(forTimeInterval: 4)
            XCTAssertGreaterThanOrEqual(summary.frame.height, 44 - 0.5, "\(c.tag): 旅の記録の一行が 44pt 未満")
            let song = app.descendants(matching: .any)["mypage.bgm"].firstMatch
            let link = app.buttons["song.appleMusic"].firstMatch
            if c.extra.contains("-JPPreviewNoSong") {
                XCTAssertFalse(song.exists, "\(c.tag): 曲の行が出ている")
                XCTAssertTrue(waitForLabel(summary, "投稿すると、行った県に色がつきます", timeout: 5, contains: true),
                              "\(c.tag): 0 のときの文が無い（\(summary.label)）")
            } else if song.exists {
                // 曲の行は高さ 44（2026-12-10）。Apple Music のリンクは同じ段の右で縦は真ん中（大きい文字では曲の下）
                XCTAssertTrue(link.exists, "\(c.tag): Apple Music のリンクが無い（審査 5.2.5）")
                XCTAssertGreaterThanOrEqual(song.frame.height, 44 - 0.5, "\(c.tag): 曲の行が 44pt より低い")
                if !c.extra.contains(Self.largeText[0]) {
                    XCTAssertLessThan(song.frame.height, 44 + 8, "\(c.tag): 曲の行が 44 より高い（曲名か歌手名が折り返している）")
                    XCTAssertLessThan(abs(link.frame.midY - song.frame.midY), 12, "\(c.tag): リンクが曲の行の右に無い")
                    XCTAssertGreaterThan(link.frame.minX, song.frame.minX, "\(c.tag): リンクが曲の右に無い")
                }
                XCTAssertLessThan(song.frame.maxY, summary.frame.minY + 1, "\(c.tag): 曲の行が札に重なる")
                // アプリの言葉は日本語で固定（`Locale.preferredAppLanguage`）。英語の端末でも読み上げは日本語（Mac run 2063）
                XCTAssertTrue(waitForLabel(summary, "旅した距離", timeout: 5, contains: true),
                              "\(c.tag): 札の読み上げ（\(summary.label)）")
            }
            // 開いてすぐ写真の格子が2段見える: 2段目の上端が下のタブより上（大きい文字の回は見るだけ）
            let photos = app.buttons.matching(identifier: "mypage.photo").allElementsBoundByIndex.prefix(9).map(\.frame)
            let rows = Array(Set(photos.map { ($0.minY * 2).rounded() / 2 })).sorted()
            let bar = tabBar.frame
            print("measured mypageCompact tag=\(c.tag) summary=\(summary.frame) song=\(song.exists ? "\(song.frame)" : "none") "
                  + "rows=\(rows) tabBar=\(bar) window=\(app.windows.firstMatch.frame)")
            if !c.extra.contains(Self.largeText[0]), rows.count >= 2 {
                XCTAssertLessThan(rows[1], bar.minY, "\(c.tag): 写真の格子の2段目が最初の画面に入らない（rows=\(rows) tabBar=\(bar)）")
            }
            shoot(app, "14m-マイページ（案 A・\(c.tag)）")

            // 札を押すと旅の記録の画面（線と数え方、行った県の札・0 なら空の状態）
            // 長い曲名の回は曲の行だけを見る（旅の記録の画面は日本語の回と同じ）
            if c.lang == "ja", !c.extra.contains(Self.largeText[0]), !c.extra.contains("-JPPreviewSongTitle") {
                guard openTravelRecord(app) else { return XCTFail("\(c.tag): 札を押しても旅の記録の画面へ行かない") }
                XCTAssertTrue(app.descendants(matching: .any)["profile.visitedMap"].firstMatch.waitForExistence(timeout: 10),
                              "\(c.tag): 旅の記録の画面に「行った県」の札が無い")
                Thread.sleep(forTimeInterval: 2)
                shoot(app, "14m2-旅の記録の画面（\(c.tag)）")
            }
        }
    }

    /// **格子の上を普通の速さで払っても札が替わる**（2026-10-28 owner の実機「投稿からマップにスライドしようと
    /// すると、うまくタブの切り替えができない」）。`testSwipesMyPageTabs` は札の行を勢いの無い送りで払うだけで、
    /// 指を写真の上に置いて勢いよく払う（`swipeLeft`）回を見ていなかった。写真を押すと詳細が開くこと・
    /// 格子の上で縦に送れることも続けて見る（払いが写真の押しや縦のスクロールを奪わない）。
    /// 写真が出なければ撮らない（この試験の決まり）。払って替わらなければ落とす
    func testSwipesMyPageGridQuickly() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 20) else { return }
        let posts = app.buttons["profile.tab.posts"].firstMatch
        guard posts.waitForExistence(timeout: 10) else { return }
        let photo = app.buttons["mypage.photo"].firstMatch
        guard photo.waitForExistence(timeout: 15) else { return }
        // 格子の写真が画面の真ん中あたりに来るまで、勢いを付けずに引き上げる
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let height = app.frame.height
        let width = app.frame.width
        let lift = photo.frame.midY - height * 0.55
        if lift > 0 {
            origin.withOffset(CGVector(dx: width * 0.5, dy: height * 0.8))
                .press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: width * 0.5, dy: height * 0.8 - lift)),
                       withVelocity: .slow, thenHoldForDuration: 0.5)
            Thread.sleep(forTimeInterval: 1)
        }
        guard photo.isHittable else { return }
        // 「投稿」の右隣。いいねの付いた写真が足りる利用者では「人気」、足りなければ「旅の記録」
        let next = rightOfPosts(app)
        // 写真の高さは先に控える（右隣の札へ替わると、投稿の格子は読み上げから外れて引けない）
        let photoY = photo.frame.midY
        let spot = origin.withOffset(CGVector(dx: width * 0.5, dy: photoY))

        // 写真の上で、勢いのある払い（指を離すまで止めない）
        photo.swipeLeft()
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(next.isSelected, "格子の上を勢いよく左へ払っても右隣の札に替わらない")
        shoot(app, "14q-マイページ（格子の上を払って右隣の札へ）")

        // 同じ所を右へ速く払って戻る
        origin.withOffset(CGVector(dx: width * 0.2, dy: photoY))
            .press(forDuration: 0.01, thenDragTo: origin.withOffset(CGVector(dx: width * 0.85, dy: photoY)),
                   withVelocity: .fast, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(posts.isSelected, "右隣の札の中身を右へ速く払っても「投稿」に戻らない")

        // 縦に送れる（払いが縦のスクロールを奪わない）
        let rowY = posts.frame.minY
        spot.press(forDuration: 0.05, thenDragTo: spot.withOffset(CGVector(dx: 0, dy: -height * 0.2)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertLessThan(posts.frame.minY, rowY - 40, "格子の上で縦に送れない")
        XCTAssertTrue(posts.isSelected, "縦に送っただけで札が替わった")

        // 写真を押すと詳細が開く（払いが押しを奪わない）
        let tapPhoto = app.buttons["mypage.photo"].firstMatch
        guard tapPhoto.isHittable else { return }
        tapPhoto.tap()
        XCTAssertTrue(app.buttons["photo.menu"].firstMatch.waitForExistence(timeout: 10), "格子の写真を押しても詳細が開かない")
    }

    /// **マイページの BGM の再生の輪**（2026-10-28 owner の決定・モック A。2026-12-02 札 #794 で1行に。2026-12-10 に 44）。止まっているとき
    /// （真鍮の輪と ▶）と、押して試聴が進んだとき（⏸ と満ちていく輪）を1枚ずつ撮る。曲の行が出なければ撮らない（この試験の決まり）
    func testCapturesMyPageBgmRing() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 20) else { return }
        let song = app.descendants(matching: .any)["mypage.bgm"].firstMatch
        guard song.waitForExistence(timeout: 20) else { return }
        // 2026-12-10（owner「曲の枠は少し小さすぎる」）: 行の高さは 44（押せる高さと同じ）
        XCTAssertGreaterThanOrEqual(song.frame.height, 44 - 0.5, "曲の行が 44pt より低い")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "14n-マイページ（BGM の1行と再生の輪・止まっているとき）")
        song.tap()
        // 試聴の読み込みと進みを待つ（輪が数割満ちたところ）
        Thread.sleep(forTimeInterval: 8)
        shoot(app, "14n-マイページ（BGM の1行と再生の輪・再生中）")
        song.tap()
        app.terminate()
    }

    /// **マイページの曲のカルーセル**（2026-12-14 owner「曲5個くらい」「カルーセルみたいにスワイプ」）。
    /// 見本の利用者の曲を3曲にそろえて（`-JPPreviewSongCount 3`）、1曲目と、左へ払った2曲目を撮る。
    /// 行の高さは1曲のときと同じ 44（マイページを縦に伸ばさない）。曲の行が出なければ撮らない（この試験の決まり）
    func testCapturesMyPageBgmCarousel() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewSongCount", "3"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 20) else { return }
        let first = app.descendants(matching: .any)["mypage.bgm"].firstMatch
        guard first.waitForExistence(timeout: 20) else { return }
        XCTAssertGreaterThanOrEqual(first.frame.height, 44 - 0.5, "曲の行が 44pt より低い")
        XCTAssertLessThanOrEqual(first.frame.height, 44 + 0.5, "カルーセルで曲の行が伸びた")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "14o-マイページ（曲のカルーセル・1曲目）")
        let startX = first.frame.minX
        // 行の右寄りから画面の左端の手前まで速く引いて離す。`swipeLeft()` では並びが動かなかった
        // （PR #924 の Mac・run 49286344315。ホームの上の札の試験と同じく、押したと取られた見込み）
        let from = first.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0))
            .withOffset(CGVector(dx: 0, dy: first.frame.midY))
        from.press(forDuration: 0.01, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 1)
        // 払うと2曲目の行が同じ場所に来る（読み上げの「3曲中2曲目」で見分ける）
        let second = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'mypage.bgm' AND label CONTAINS '3曲中2曲目'")).firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 5), "2曲目の行が無い")
        XCTAssertEqual(second.frame.minX, startX, accuracy: 2,
                       "払っても2曲目が1曲目の場所に来ない（1曲目の左端 \(first.frame.minX)）")
        shoot(app, "14o-マイページ（曲のカルーセル・2曲目）")
        app.terminate()
    }

    /// **全体の再生器を指で動かす**（2026-10-28 owner「再生中の音楽自由に動かせるといいね」・`MiniPlayerPlacement`）。
    /// マイページの BGM を鳴らしてホームへ移り、「いまの季節のスポット」の説明文の上に再生器が重なった所を1枚
    /// （地は透けるガラスで、それでも曲名・歌手名が読めること）。次に**長押しせずに**左上へ引いて離し、
    /// 左の端へ寄った所を1枚撮る（2026-10-28 owner 実機で動かせなかった: 長押しが要る形だった）。
    /// 曲の行・再生器・段が出なければ撮らない（この試験の決まり）。左の端へ寄らなければ落とす
    func testCapturesMiniPlayerDrag() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        // 引いた1回の間の、指の位置を受けた回数と再生器の body を組み直した回数（`MiniPlayerDragProbe`・2026-12-10）
        app.launchArguments += ["-JPPreviewMiniPlayerProbe", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }

        // 🔴 **先にホームで「いまの季節のスポット」の段まで送り、それから鳴らす**（PR #422 の Mac・run 41122249837）。
        // #417 ④で段が写真の5枚の後ろ（画面の下）へ移り、鳴らしてから送ると最大10回の引きの間に試聴（30 秒）が
        // 終わって再生器が消え、測る所で落ちた。タブを替えてもホームの送った位置は残る
        let card = app.buttons["home.spotShelf.card"].firstMatch
        _ = app.buttons["feed.photo"].firstMatch.waitForExistence(timeout: 20)
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        let high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        func pushToShelf() {
            var pushes = 0
            while !(card.exists && card.isHittable), pushes < Self.shelfPushLimit {
                low.press(forDuration: 0.05, thenDragTo: high)
                Thread.sleep(forTimeInterval: 1)
                pushes += 1
            }
        }
        pushToShelf()
        // 届かなかった回も黙って抜けない（どこで止まったかを絵で残す）
        guard card.exists, card.isHittable else {
            shoot(app, "10m-ホーム（季節の段まで届かない）")
            return
        }

        // マイページで鳴らして、すぐホームへ戻る（鳴らしてから測るまでを短く）
        let song = app.descendants(matching: .any)["mypage.bgm"].firstMatch
        let bar = app.descendants(matching: .any)["mini.player"].firstMatch
        /// 鳴らし直してホームへ戻る（鳴っていたら一度止めてから）。再生器が出なければ false
        func playAndReturnHome() -> Bool {
            tabBar.buttons.element(boundBy: 4).tap()
            guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 20),
                  song.waitForExistence(timeout: 20) else { return false }
            if bar.exists {
                song.tap()  // 鳴っていたら一度止める（押すと止まる）
                Thread.sleep(forTimeInterval: 1)
            }
            song.tap()
            guard bar.waitForExistence(timeout: 15) else { return false }
            tabBar.buttons.element(boundBy: 0).tap()
            // 送った位置が残っていなければ、段まで送り直す
            pushToShelf()
            return true
        }
        guard playAndReturnHome(), card.exists, card.isHittable else { return }
        // 札の説明文が再生器の高さに来るよう、もう一引き（札の下端が再生器より上に抜けない範囲で）
        if card.frame.maxY < bar.frame.minY {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
            Thread.sleep(forTimeInterval: 1)
        }
        guard bar.exists else { return }
        // 作例の写真とジャケットは通信で来るので少し待つ
        Thread.sleep(forTimeInterval: 4)
        XCTAssertLessThan(bar.frame.width, app.frame.width - 24, "全幅のまま（左右へ寄せられない）")
        shoot(app, "10m-ホーム（再生器・説明文に重なった所）")
        // 引く直前に、試聴が終わって再生器が消えていたら鳴らし直す（測る所で消えていて落ちない）
        if !bar.exists {
            guard playAndReturnHome(), bar.exists else { return }
        }

        // 曲名の辺り（停止ボタンでない所）に触れてすぐ（長押しせずに）左上へ引き、止めてから離す → 左の端へ寄る。
        // 触れてから動き出すまでは 0.05 秒（長押しが要る形なら、ここで動かずに落ちる）
        let start = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let target = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.45))
        start.press(forDuration: 0.05, thenDragTo: target, withVelocity: .fast, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 1.5)
        guard bar.exists else {
            XCTFail("引いただけで再生器が消えた")
            return
        }
        // 事実取り（2026-12-10 owner 1.4.8「まだ滑らかに移動ができてない」）: 引いている間に SwiftUI の body を
        // 何回組み直したか。指の知らせ（finger）に比べて bar・face・content が小さい（持ち上げ・下ろしの数回）のが正しい
        let probe = app.descendants(matching: .any)["mini.player.probe"].firstMatch
        if probe.waitForExistence(timeout: 2) {
            print("measured miniPlayerDrag \((probe.value as? String) ?? "?")")
        } else {
            print("measured miniPlayerDrag probe=missing")
        }
        XCTAssertEqual(bar.frame.minX, app.frame.minX + 12, accuracy: 3, "左の端へ寄っていない")
        XCTAssertLessThan(bar.frame.midY, app.frame.height * 0.6, "離した高さに残っていない")
        shoot(app, "10m-ホーム（再生器・左の端へ寄せた）")

        // 探すの札で、いちばん上まで引き上げる → 見出しの下の入力欄にかぶらない（`MiniPlayerPlacement.topReserved`）。
        // 試聴は 30 秒で終わり再生器が消える（run 734 はここで消えて落ちた）。マイページで鳴らし直してから行く
        tabBar.buttons.element(boundBy: 4).tap()
        guard song.waitForExistence(timeout: 10) else { return }
        if bar.exists {
            song.tap()  // 鳴っていたら一度止める（押すと止まる）
            Thread.sleep(forTimeInterval: 1)
        }
        song.tap()
        guard bar.waitForExistence(timeout: 15) else { return }
        tabBar.buttons.element(boundBy: 1).tap()
        let field = app.textFields["search.field"].firstMatch
        _ = field.waitForExistence(timeout: 10)
        guard bar.exists else { return }
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.02)),
                   withVelocity: .fast, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 1.5)
        guard bar.exists else {
            XCTFail("上へ引いただけで再生器が消えた")
            return
        }
        // 2026-11-25（人間工学の案 4）: 探すの欄は下。いちばん上の再生器は欄にかぶらない（欄より上か下）
        if field.exists {
            XCTAssertTrue(bar.frame.maxY <= field.frame.minY + 1 || bar.frame.minY >= field.frame.maxY - 1,
                          "いちばん上で探すの入力欄にかぶる（再生器 \(bar.frame)・欄 \(field.frame)）")
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "10m-探す（再生器・いちばん上）")

        // 2026-11-25（人間工学の案 4）: 再生器をいちばん下へ戻すと、探すの欄は再生器の上に積む（重ならない）
        if bar.exists {
            bar.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.97)),
                       withVelocity: .slow, thenHoldForDuration: 0.3)
            Thread.sleep(forTimeInterval: 1.5)
            if bar.exists, field.exists {
                print("measured searchFieldOverPlayer field=\(field.frame) bar=\(bar.frame)")
                XCTAssertLessThanOrEqual(field.frame.maxY, bar.frame.minY + 1,
                                         "いちばん下の再生器に探すの欄がかぶる（欄 \(field.frame)・再生器 \(bar.frame)）")
                shoot(app, "10m-探す（再生器・いちばん下・欄は上に積む）")
            }
        }

        // 停止ボタンのタップは引きとぶつからない（引きの始まりは 12pt 動いてから・`MiniPlayerPlacement.dragStartDistance`）
        let stop = bar.buttons["止める"].firstMatch
        if bar.exists, stop.exists {
            stop.tap()
            XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "停止ボタンを押しても止まらない（引きとぶつかる）")
        }
        app.terminate()
    }

    /// **全体の再生器の透け方**（2026-10-29 owner「背景透過させて、後ろの画像とかが見えるようにしたい」#402）。
    /// 地をぼかし無しの薄い黒にしたので、白い写真・模様の多い写真（白い字つき）・黒い写真の上で、曲名・歌手名・
    /// 停止ボタンが読めて、後ろの色と形が見えるかを撮る。後ろは見本の地（`-JPPreviewMiniPlayerBackdrop`・
    /// `MiniPlayerBackdrop`: 上から白 40%・模様 30%・黒 30%）。最初の置き場所（右下）が黒、真ん中が模様、
    /// いちばん上が白。曲の行・再生器が出なければ落とす（札 #531・前は撮らずに抜けて黙って緑だった）
    func testCapturesMiniPlayerSeeThrough() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewMiniPlayerBackdrop", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return unreached(app, "tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4") }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 20) else { return unreached(app, "app.buttons[\"mypage.edit\"].firstMatch.waitForExistence(timeout: 20)") }
        let song = app.descendants(matching: .any)["mypage.bgm"].firstMatch
        guard song.waitForExistence(timeout: 20) else { return unreached(app, "song.waitForExistence(timeout: 20)") }
        song.tap()
        let bar = app.descendants(matching: .any)["mini.player"].firstMatch
        guard bar.waitForExistence(timeout: 15) else { return unreached(app, "bar.waitForExistence(timeout: 15)") }
        // ジャケットは通信で来るので少し待つ
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "10m-再生器の透け方（黒い写真の上）")
        // Apple Music のリンク（審査 5.2.5）は帯の下の行に残り、別に押せる（札 #1055 の行12）
        let links = app.buttons.matching(identifier: "song.appleMusic").allElementsBoundByIndex
        let link = links.first { bar.frame.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
        XCTAssertNotNil(link, "帯の中に Apple Music のリンクが無い")
        if let link { XCTAssertGreaterThan(link.frame.midY, bar.frame.midY, "リンクが曲名の行に戻った") }

        // 真ん中（模様の段）へ。長押しせずに引いて止めてから離す
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.55)),
                   withVelocity: .fast, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 1.5)
        guard bar.exists else { return unreached(app, "bar.exists") }
        shoot(app, "10m-再生器の透け方（模様の多い写真の上）")

        // いちばん上（白の段）へ
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.02)),
                   withVelocity: .fast, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 1.5)
        guard bar.exists else { return unreached(app, "bar.exists") }
        shoot(app, "10m-再生器の透け方（白い写真の上）")
        app.terminate()
    }

    /// **マイページの札を横に払って切り替える**（2026-10-24 owner「切り替えスムーズに」・`ProfileTabPager`）。
    /// 札の行を左へ払うと「旅の記録」、右へ払うと「投稿」に戻る。戻ったとき「投稿」の格子が残っている
    /// （作り直さない）ことも見る。札が出なければ撮らない（この試験の決まり）。払って切り替わらなければ落とす
    func testSwipesMyPageTabs() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launch()

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 20) else { return }
        let posts = app.buttons["profile.tab.posts"].firstMatch
        guard posts.waitForExistence(timeout: 10) else { return }
        // 札の行を画面の上のほう（高さの 35%）まで、勢いを付けずに引き上げる。`swipeUp` は勢いで
        // 札の行を画面の外まで飛ばすことがあり、run 702 はそれで何も撮らずに抜けた
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let height = app.frame.height
        let lift = posts.frame.minY - height * 0.35
        if lift > 0 {
            let from = origin.withOffset(CGVector(dx: app.frame.width * 0.5, dy: height * 0.8))
            let to = origin.withOffset(CGVector(dx: app.frame.width * 0.5, dy: height * 0.8 - lift))
            from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.5)
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertTrue(posts.isHittable, "札の行が見えるところまで送れない")
        guard posts.isHittable else { return }
        let rowY = posts.frame.minY
        let hadPhoto = app.buttons["mypage.photo"].firstMatch.waitForExistence(timeout: 10)
        // 「投稿」の右隣。いいねの付いた写真が足りる利用者では「人気」、足りなければ「旅の記録」
        let next = rightOfPosts(app)

        // 札の行の高さで、画面の横幅の半分ほどを払う（小さな札1つの上の `swipeLeft` だと距離が足りないことがある）
        func swipeRow(left: Bool) {
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let y = posts.frame.midY
            let width = app.frame.width
            let from = origin.withOffset(CGVector(dx: left ? width * 0.8 : width * 0.2, dy: y))
            let to = origin.withOffset(CGVector(dx: left ? width * 0.2 : width * 0.8, dy: y))
            from.press(forDuration: 0.05, thenDragTo: to)
            Thread.sleep(forTimeInterval: 1)
        }
        swipeRow(left: true)
        XCTAssertTrue(next.isSelected, "札の行を左へ払っても右隣の札に替わらない")
        XCTAssertEqual(posts.frame.minY, rowY, accuracy: 2, "切り替えで札の行の位置が跳んだ")
        shoot(app, "14n-マイページ（払って右隣の札へ）")

        swipeRow(left: false)
        XCTAssertTrue(posts.isSelected, "札の行を右へ払っても「投稿」に戻らない")
        XCTAssertEqual(posts.frame.minY, rowY, accuracy: 2, "戻ったときに札の行の位置が跳んだ")
        if hadPhoto {
            // 作り直していなければ、待たずに格子がある
            XCTAssertTrue(app.buttons["mypage.photo"].firstMatch.exists, "戻ったときに投稿の格子が消えている")
        }
        shoot(app, "14o-マイページ（払って投稿へ戻る）")

        // **深く送ってから替えたら、新しい札は頭から**（札の行が上端へ戻る・2026-10-24 確かめ役の見直し）。
        // 格子の写真が無い回（読めなかった回）は深く送れないので見ない
        guard hadPhoto else { return }
        for _ in 0..<3 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        // 2026-10-30（#418）から札の行は上に留まる——深く送ったかは見出しの「編集」が見えないことで見る
        // （以前の「札の行が画面の外」は、留まるようになって成り立たず、黙って抜けていた）
        let edit = app.buttons["mypage.edit"].firstMatch
        XCTAssertFalse(edit.exists && edit.isHittable, "3回送っても見出しが見えている（深く送れていない）")
        guard !(edit.exists && edit.isHittable) else { return }
        // 格子の上で横に払う（札の行は上に留まっている）
        let gridY = height * 0.5
        origin.withOffset(CGVector(dx: app.frame.width * 0.8, dy: gridY))
            .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: app.frame.width * 0.2, dy: gridY)))
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(next.isSelected, "格子の上を左へ払っても右隣の札に替わらない")
        shoot(app, "14p-マイページ（深く送ってから替えると頭から）")
        // 札の行は上に留まるので、札の位置では「頭から」を言えない（いつも上端に居る）。
        // 投稿へ戻し、格子の1枚目が札の行のすぐ下に来ていれば、替えたときに頭へ送れている
        // （送れていなければ、投稿の格子は深く送ったまま＝1枚目は札の行より上）
        posts.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(posts.isSelected, "「投稿」に戻らない")
        let first = app.buttons["mypage.photo"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5), "投稿へ戻ったら格子が消えた")
        let gap = first.frame.minY - posts.frame.maxY
        XCTAssertTrue(gap >= 0 && gap < 240, "深く送ってから替えても頭から出ない（札の行と格子の1枚目の間 \(gap)）")
    }

    /// **ホームの新しい投稿・はじめての投稿・今週のお題の参加**（札 #537 案1・案2・2026-11-15 に1本の並びへ載せ替え）。
    /// 本番の公開一覧には 72 時間以内の投稿・今週のお題の写真が無い日が多いので、見本（`-JPPreviewSNSLoop`・
    /// `PreviewSNSLoopSample`）で公開一覧の新しい3枚を端末の中だけ書き替えて撮る。
    /// 新しい投稿が並びの 2・5・8 番目に来たかは、絵ではなく数（`home.feed.probe` の `freshTiles`）で見る。
    /// 🔴 はじめての投稿の印・みんなの参加の行が出ない・枠に来ないときは**落とす**（黙って通らない）
    func testCapturesSNSLoopSample() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewSNSLoop", "YES"]
        app.launchArguments += ["-JPPreviewFeedProbe", "YES"]
        app.launch()
        defer { app.terminate() }

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let photo = app.buttons["feed.photo"].firstMatch
        guard photo.waitForExistence(timeout: 30) else {
            unreached(app, "ホームの写真", probes: ["home.feed.probe"])
            return
        }

        // 新しい投稿の枠（数で見る）。見本の3枚はどれも 72 時間以内。フォロー中の人の写真は上の段へ行くので、
        // 並びに残った新しい投稿の数（`freshMain`）だけ 2・5・8 番目（0 から 1・4・7）を見る
        let probe = app.descendants(matching: .any)["home.feed.probe"].firstMatch
        XCTAssertTrue(probe.waitForExistence(timeout: 10), "並びの数の要素が無い")
        let value = (probe.value as? String) ?? ""
        print("[snsLoopProbe] \(value)")
        XCTContext.runActivity(named: "[snsLoopProbe] \(value)") { _ in }
        var fields: [String: String] = [:]
        for pair in value.split(separator: " ") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { fields[String(kv[0])] = String(kv[1]) }
        }
        let freshCount = Int(fields["freshMain"] ?? "") ?? 0
        let tiles = (fields["freshTiles"] ?? "").split(separator: ",").compactMap { Int($0) }
        XCTAssertGreaterThan(freshCount, 0, "見本の新しい投稿が並びに1つも無い: \(value)")
        // 2026-11-15（run 1338 の数 `freshMain=3 freshTiles=1,2,4`）: 新しい投稿がいいねを持っていて、今までの並びで既に
        // 先頭にいるときは、そこに出て枠を使わない（`HomeFreshMix` の決まり3・Web と同じ）。なので「1・4・7 ちょうど」ではなく、
        // **新しい投稿（3つまで）が全部 1画面目（先頭 10）に入り、2 番目（0 から 1）が新しい投稿**であることを見る。
        // 枠の位置そのものは単体テスト（`HomeFreshMixTests`）が決まった入力で縛る
        XCTAssertGreaterThanOrEqual(tiles.filter { $0 < 10 }.count, min(3, freshCount), "新しい投稿が1画面目に入らない: \(value)")
        XCTAssertTrue(tiles.contains(1) || tiles == [0], "2 番目が新しい投稿でない: \(value)")

        // 今週のお題の札は上の札の横並びの中。見えるところまで左へめくる
        let participants = app.buttons["home.theme.participants"].firstMatch
        guard participants.waitForExistence(timeout: 20) else {
            unreached(app, "今週のお題のみんなの参加", probes: ["home.theme.participants"])
            return
        }
        for _ in 0..<4 where participants.exists && !participants.isHittable {
            let row = participants.frame.midY
            let origin = app.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: app.frame.width * 0.85, dy: row))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: app.frame.width * 0.15, dy: row)))
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertTrue(participants.isHittable, "今週のお題の札までめくれない")
        XCTAssertTrue(participants.label.contains("今週"), "みんなの参加の読み上げが無い: \(participants.label)")
        shoot(app, "10n-ホーム（今週のお題とみんなの参加）")

        // はじめての投稿の印は札の読み上げに入る（見本の1枚目）。2番目の枠にあるので、少しずつ送って画面に入れる
        let firstPost = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "はじめての投稿")).firstMatch
        guard firstPost.waitForExistence(timeout: 10) else {
            unreached(app, "はじめての投稿の札")
            return
        }
        for _ in 0..<6 where firstPost.exists && !firstPost.isHittable {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertTrue(firstPost.isHittable, "はじめての投稿の札まで送れない")
        shoot(app, "10o-ホーム（新しい投稿とはじめての投稿の印）")
    }

    /// **ホームはタブの無い1本の並び**（札 #595・2026-11-13 owner 決定）。前の `testSwipesHomeFeedTabs`
    /// （札の行・中身を払って「おすすめ・フォロー中・新着」を替える・留まる札の行）を置き換えた。
    /// 切り替えの札が無い・下へ送ると写真が続き、読めた新着を使い切ったら続きのページを読む（読んだページの数が増える）・
    /// 「ホーム」をもう一度押すと頭へ戻る、を確かめる。
    /// 🔴 写真が出ない・送れない・続きを読まない・頭へ戻らないときは**落とす**（黙って通らない）
    func testScrollsHomeSingleFeed() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        // 1本の並びの数（読んだページ・並びの数・続きの目印）を見えない要素に出す
        app.launchArguments += ["-JPPreviewFeedProbe", "YES"]
        app.launch()
        defer { app.terminate() }

        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let photo = app.buttons["feed.photo"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 30), "ホームに写真が出ない")
        guard photo.exists else { return }
        for id in ["home.feed.recommended", "home.feed.following", "home.feed.latest", "home.feed.pinned"] {
            XCTAssertFalse(app.descendants(matching: .any)[id].firstMatch.exists, "ホームに切り替えの札（\(id)）が出ている")
        }

        /// 1本の並びの数をログに残し、値を返す（`home.feed.probe`・UI テストのときだけ出る）
        let probe = app.descendants(matching: .any)["home.feed.probe"].firstMatch
        func readProbe(_ step: String) -> [String: String] {
            let value = probe.exists ? ((probe.value as? String) ?? "-") : "probe missing"
            let line = "[feedProbe] \(step): \(value)"
            print(line)
            XCTContext.runActivity(named: line) { _ in }
            let note = XCTAttachment(string: line)
            note.name = "feedProbe \(step)"
            note.lifetime = .keepAlways
            add(note)
            var fields: [String: String] = [:]
            for pair in value.split(separator: " ") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                if kv.count == 2 { fields[String(kv[0])] = String(kv[1]) }
            }
            return fields
        }
        let start = readProbe("0-start")
        // 送る前は1ページだけ（続きの目印が画面の外で読んでいない・#426）
        let startPages = Int(start["pages"] ?? "") ?? -1
        XCTAssertTrue((0...1).contains(startPages), "送る前に続きのページを読んだ（pages=\(startPages)・目印が画面の外で動いた）")
        shoot(app, "10g-ホーム（1本の並び・開いたところ）")

        // 下へ送る。勢いを付けない短い引きで、続きの目印に届くまで（上限あり）
        let firstY = photo.frame.minY
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        let high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        var pages = startPages
        var more = start["more"] == "true"
        for push in 0..<Self.singleFeedPushLimit {
            low.press(forDuration: 0.05, thenDragTo: high)
            Thread.sleep(forTimeInterval: 0.6)
            if push == 2 {
                XCTAssertLessThan(photo.frame.minY, firstY, "下へ送れない（1枚目の写真が動かない）")
                shoot(app, "10h-ホーム（1本の並びを下へ送った）")
            }
            let now = readProbe("1-push\(push)")
            pages = Int(now["pages"] ?? "") ?? pages
            more = now["more"] == "true"
            if pages > startPages || !more { break }
        }
        _ = readProbe("2-after-push")
        if start["more"] == "true" {
            XCTAssertGreaterThan(pages, startPages, "下まで送っても続きのページを読まない")
        }
        XCTAssertFalse(app.descendants(matching: .any)["home.feed.latest"].firstMatch.exists, "送った先に切り替えの札が出ている")

        // 「ホーム」をもう一度押すと頭へ戻る（`TabRouter.homeTopRequests`）。中身の上端（probe の `top`）も開いたときと同じ
        app.tabBars.firstMatch.buttons.element(boundBy: 0).tap()
        Thread.sleep(forTimeInterval: 1.5)
        let back = readProbe("3-home-again")
        XCTContext.runActivity(named: "頭へ戻った: photoY=\(photo.frame.minY) firstY=\(firstY) top=\(back["top"] ?? "-") startTop=\(start["top"] ?? "-")") { _ in }
        XCTAssertEqual(photo.frame.minY, firstY, accuracy: 4, "「ホーム」を押しても頭へ戻らない")
        if let top = Double(back["top"] ?? ""), let startTop = Double(start["top"] ?? "") {
            XCTAssertEqual(top, startTop, accuracy: 1, "「ホーム」を押した後の中身の上端が、開いたときと違う")
        }
        shoot(app, "10i-ホーム（「ホーム」を押して頭へ）")
    }

    /// 1本の並びを下へ送る上限（画面の 60% の引き）。1ページ（30 枚）で並びはおよそ 120 個ぶんになる
    private static let singleFeedPushLimit = 60

    /// 1本の並び（札 #595）で、**新着の作者（自分以外でいちばん新しく載せた人）の写真の札**を画面に出して返す。
    /// 前は「新着」の札を押して1枚目を開いていた。札は `home.feed.probe` の `newestOther`（無ければ `firstLatest`）。
    /// 見本のストーリーは自分以外の新着の作者に付けてある（`PreviewBackend.previewStories`）。
    /// 2026-11-14（Mac の回 1239）: 新着の1枚目が見本の利用者自身の写真の日があり、`firstLatest` だと自分の写真を開いて
    /// 紹介のストーリーに届かなかった。出せなければ nil
    private func revealNewestFeedTile(_ app: XCUIApplication) -> XCUIElement? {
        let probe = app.descendants(matching: .any)["home.feed.probe"].firstMatch
        _ = app.buttons["feed.photo"].firstMatch.waitForExistence(timeout: 20)
        var index = 0
        var photoId: String?
        if probe.waitForExistence(timeout: 10), let value = probe.value as? String {
            var fields: [String: Int] = [:]
            for pair in value.split(separator: " ") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                if kv.count == 2, let n = Int(kv[1]) { fields[String(kv[0])] = n }
                if kv.count == 2, kv[0] == "newestOtherId", kv[1] != "-" { photoId = String(kv[1]) }
            }
            if let other = fields["newestOther"], other >= 0 {
                index = other
            } else if let first = fields["firstLatest"], first >= 0 {
                index = first
            }
            XCTContext.runActivity(named: "新着の札: index=\(index) probe=\(value)") { _ in }
        }
        // 写真の id で選ぶ。番号は、送って上へ消えた札が片づくとずれる（2026-12-27・Mac run 52049250081）
        let tiles = app.buttons.matching(identifier: "feed.photo")
        let photo = photoId.map { tiles.matching(NSPredicate(format: "value == %@", $0)).firstMatch } ?? tiles.element(boundBy: index)
        let lowPoint = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        let highPoint = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        var pushes = 0
        while !(photo.waitForExistence(timeout: 3) && photo.isHittable), pushes < Self.shelfPushLimit {
            lowPoint.press(forDuration: 0.05, thenDragTo: highPoint)
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        // 事実取り（2026-11-14 Mac の回 1246）: 開く札の読み上げ（題・作者）と位置を残す
        let picked = "[newestTile] index=\(index) label=\(photo.exists ? photo.label : "-") frame=\(photo.exists ? String(describing: photo.frame) : "-")"
        print(picked)
        XCTContext.runActivity(named: picked) { _ in }
        return photo.exists && photo.isHittable ? photo : nil
    }

    /// **区分の札は送ると上に留まる**（2026-10-30 owner 採用 #418・板「マイページ」の状態「区分の札が上に留まった」）。
    /// 下へ送っても札の行が時計の帯の下に残り、見出し（「編集」）は流れて見えない。留まった札を押すと替わり、
    /// 替えた札は頭から見せる（投稿へ戻すと格子の1枚目が札の行のすぐ下）。
    /// 🔴 段が見つからない・送れない・留まらないときは**落とす**（黙って通らない）
    func testPinsMyPageTabs() {
        // カバーのある回（時計の裏まで伸ばす）と、カバーの無い回（安全域の内側）で、留まり方が違う
        for (extra, suffix) in [([String](), "カバーあり"), (["-JPPreviewNoCover", "YES"], "カバーなし")] {
            checkPinnedTabs(extra, suffix)
        }
    }

    /// 名前 `identifier` の要素の写し（全部）と、1つ目の中心の点に重なっている要素（名前のあるもの・押せるもの）の frame を
    /// `COVER` の行に出す（UI テストの事実取り・2026-12-11 札 #875）。`isHittable` が偽になった理由を値で見る
    private func recordCovering(_ app: XCUIApplication, _ identifier: String, tag: String) {
        let matches = app.descendants(matching: .any).matching(identifier: identifier).allElementsBoundByIndex
        var lines = ["COVER \(tag) window=\(app.windows.firstMatch.frame) \(identifier) count=\(matches.count)"]
        for (i, e) in matches.enumerated() {
            lines.append("COVER \(tag) \(identifier)[\(i)] frame=\(e.frame) hittable=\(e.isHittable)")
        }
        if let first = matches.first {
            let point = CGPoint(x: first.frame.midX, y: first.frame.midY)
            let all = app.descendants(matching: .any).allElementsBoundByIndex.prefix(1500)
            for e in all where e.frame.contains(point) && !e.frame.isEmpty {
                let id = e.identifier
                let kind = e.elementType
                guard !id.isEmpty || kind == .button || kind == .other || kind == .scrollView else { continue }
                lines.append("COVER \(tag) over id=\(id.isEmpty ? "-" : id) type=\(kind.rawValue) frame=\(e.frame) label=\(e.label.prefix(30))")
            }
        }
        // 木の中の位置: 画面の木（`debugDescription`）で、札の中心を含み札より上に重なる「その他」の行を探し、
        // その行と親の行（字下げの浅い行）を、型・識別子・frame のまま出す（添付は成果物に残らないので、ログに出す）
        let tree = app.debugDescription.components(separatedBy: "\n")
        let center = matches.first.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
        func frameIn(_ line: String) -> CGRect? {
            guard let open = line.range(of: "{{"), let close = line.range(of: "}}", range: open.upperBound..<line.endIndex) else { return nil }
            let nums = line[open.lowerBound..<close.upperBound].components(separatedBy: CharacterSet(charactersIn: "{}, "))
                .compactMap { Double($0) }
            return nums.count == 4 ? CGRect(x: nums[0], y: nums[1], width: nums[2], height: nums[3]) : nil
        }
        func indent(_ line: String) -> Int { line.prefix { $0 == " " }.count }
        var shown = 0
        for (i, line) in tree.enumerated() where shown < 6 {
            guard let center, let f = frameIn(line), f.contains(center), f.height < 200, f.width >= 400,
                  !line.contains("profile.tab"), !line.contains("mypage.tabs.pinned") else { continue }
            shown += 1
            lines.append("COVER \(tag) tree[\(i)] \(line.trimmingCharacters(in: .whitespaces).prefix(200))")
            // 子の行（字下げの深い行・6行まで）も出す（何の部品かの手がかり）
            for k in (i + 1)..<min(i + 7, tree.count) where indent(tree[k]) > indent(line) {
                lines.append("COVER \(tag)   child \(tree[k].trimmingCharacters(in: .whitespaces).prefix(200))")
            }
            var depth = indent(line)
            var j = i - 1
            var parents = 0
            while j >= 0, parents < 12 {
                if indent(tree[j]) < depth {
                    depth = indent(tree[j])
                    parents += 1
                    lines.append("COVER \(tag)   parent\(parents) \(tree[j].trimmingCharacters(in: .whitespaces).prefix(200))")
                }
                j -= 1
            }
        }
        let text = lines.joined(separator: "\n")
        print(text)
        let attachment = XCTAttachment(string: text + "\n\n" + app.debugDescription)
        attachment.name = "重なり（\(tag)）"
        attachment.lifetime = .keepAlways
        add(attachment)
        shoot(app, "重なり（\(tag)）")
    }

    /// 要素の上端から `dy` 下の点を、座標で実際に押す（XCTest の `isHittable` ではなく、指と同じ道で押す）
    private func tapNearTop(_ app: XCUIApplication, _ element: XCUIElement, dy: CGFloat = 8) {
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: element.frame.midX, dy: element.frame.minY + dy))
            .tap()
    }

    private func checkPinnedTabs(_ extra: [String], _ suffix: String) {
        let app = launchProfileLooks(extra)
        defer { app.terminate() }
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20) && tabBar.buttons.count > 4, "\(suffix): 下のタブが出ない")
        guard tabBar.exists, tabBar.buttons.count > 4 else { return }
        tabBar.buttons.element(boundBy: 4).tap()
        let edit = app.buttons["mypage.edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 20), "\(suffix): マイページの見出しが出ない")
        let posts = app.buttons["profile.tab.posts"].firstMatch
        let trips = app.buttons["profile.tab.trips"].firstMatch
        XCTAssertTrue(posts.waitForExistence(timeout: 10), "\(suffix): 区分の札（投稿）が見つからない")
        let photo = app.buttons["mypage.photo"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 20), "\(suffix): 投稿の格子が出ない（深く送れない）")
        guard posts.exists, photo.exists else { return }
        // カバーは通信で来る（来てから測る）
        Thread.sleep(forTimeInterval: 3)
        let restY = posts.frame.minY
        let pinnedRow = app.descendants(matching: .any)["mypage.tabs.pinned"].firstMatch
        XCTAssertFalse(pinnedRow.exists, "\(suffix): 送る前から留まった札が出ている")

        // 下へ送る（見出しが流れて見えなくなるまで）
        for _ in 0..<3 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        let height = app.frame.height
        XCTAssertFalse(edit.exists && edit.isHittable, "\(suffix): 送っても見出しが見えている（深く送れていない）")
        // 留まった札: 重ねた札が出ていて、押せて、時計の帯のすぐ下（画面の上 15% の中）に居る。送る前より上
        XCTAssertTrue(pinnedRow.exists, "\(suffix): 下へ送っても区分の札が上に留まらない")
        // 2026-12-11（札 #878・Mac run 2387、2399、2400、2408、2419 の数）: カバーの無いとき、XCTest は留まった札を
        // `isHittable` が偽と答える。縦の送りの中に、名前の無い入れ物（画面の上端から、留まった札の上端の 40pt 下まで）が残り、
        // XCTest の当たりの判定がそれに当たるため。引き下げの更新を外しても、上のバーを出しても残った（バーを出すと 156 に伸びた）。
        // **指で押すと切り替わる**（札の上半分 y 70 を座標で押して「旅の記録」に替わった・run 2419 の3通りとも）ので、
        // 利用者が押せない不具合ではない。押せるかは `isHittable` ではなく、下で札の上半分を実際に押して替わるかで見る
        if !(posts.exists && posts.isHittable) { recordCovering(app, "profile.tab.posts", tag: "pinTabs \(suffix)") }
        XCTAssertTrue(posts.exists, "\(suffix): 下へ送ると区分の札が無い")
        XCTAssertLessThan(posts.frame.minY, height * 0.15, "\(suffix): 区分の札が上に留まっていない（minY \(posts.frame.minY)）")
        XCTAssertGreaterThan(posts.frame.minY, 20, "\(suffix): 区分の札が時計の帯の裏に入った（minY \(posts.frame.minY)）")
        XCTAssertLessThan(posts.frame.minY, restY, "\(suffix): 送る前と同じ位置のまま（送れていない）")
        guard posts.exists, posts.frame.minY < height * 0.15 else { return }
        // 留まった札の地は黒（格子の写真が透けない）: 札の行の右端の空き（字の無い所）の色を見る
        let luma = Self.luma(app.screenshot().image, at: CGPoint(x: app.frame.width - 6, y: posts.frame.midY))
        XCTAssertNotNil(luma, "\(suffix): 画面の絵を読めない")
        if let luma { XCTAssertLessThan(luma, 16, "\(suffix): 留まった札の地が黒でない（明るさ \(luma)）") }
        let pinnedY = posts.frame.minY
        shoot(app, "14x-マイページ（区分の札が留まる・\(suffix)）")

        // 留まった札を押すと替わる。札の行は同じ位置。**押すのは札の上半分**（見えない入れ物が重なる所・札 #878）
        tapNearTop(app, trips)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(trips.isSelected, "\(suffix): 留まった「本棚」の札の上半分を押しても替わらない")
        XCTAssertEqual(posts.frame.minY, pinnedY, accuracy: 2, "\(suffix): 替えたら札の行が留まった位置から動いた")

        // 投稿へ戻すと頭から（格子の1枚目が札の行のすぐ下）。こちらも札の上半分を押す
        tapNearTop(app, posts)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(posts.isSelected, "\(suffix): 留まった「投稿」の札を押しても戻らない")
        XCTAssertTrue(photo.waitForExistence(timeout: 5), "\(suffix): 投稿へ戻ったら格子が消えた")
        let gap = photo.frame.minY - posts.frame.maxY
        XCTAssertTrue(gap >= 0 && gap < 240, "\(suffix): 替えた札が頭から出ない（札の行と格子の1枚目の間 \(gap)）")
    }

    /// **とても大きい字で、留まった札の行を横に払う**（#187 案 B「絵と字」の確かめ役の指摘・2026-11-13）。
    /// 札の行は2行に折っても等しい列に入らないと、横に送る並び（`ProfileTabColumnRow` の `ScrollView(.horizontal)`）に替わる。
    /// 留まった札の払い（`ProfileTabOverlaySwipe` の `simultaneousGesture`）と、横に送る並びの指がぶつかるかは
    /// コードから読んだだけでは分からない——**推定で直さず、数を取る**（CLAUDE.md「推定で直さない」）。
    /// 字の大きさ（AX1・AX3・AX5）ごとに、留まったときと払った後の「選んでいる札・札の位置・横に送る並びか・中身の位置」を
    /// `[tabsAX]` の行でログ（と注記）に出す。合否: 選んでいる札がちょうど1つ・左へ払えば「投稿」の右隣、右へ払えば「投稿」に
    /// 替わる（2026-11-14 Mac run 1233 の記録で原因を確かめてから足した・`ProfileTabSwipe.yieldsToHorizontalScrollers`）・
    /// 中身が選んでいる札のもので、横にずれて止まっていない。
    /// 名指し: `screens=testPinsMyPageTabs`（既存の `testPinsMyPageTabs` と一緒に選ばれる）
    ///
    /// **字の大きさごとに1本ずつ・1本で1回だけ起動する**（ほかの大きい文字の試験 `testCapturesTrunkLargeText` などと同じ）。
    /// 1本で3つの大きさを続けて起動すると、AX3 の途中で XCTest の1本 5 分の持ち時間を越え、止める途中で
    /// 「Failed to terminate」で落ちた（Mac run 1227・AX1 と AX3 で 300 秒。1 回の値の書き出しに 4〜5 秒かかる）
    func testPinsMyPageTabsAtLargeTextAX1() {
        probePinnedTabsSwipe(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityMedium"], "AX1")
    }

    func testPinsMyPageTabsAtLargeTextAX3() {
        probePinnedTabsSwipe(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"], "AX3")
    }

    func testPinsMyPageTabsAtLargeTextAX5() {
        probePinnedTabsSwipe(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], "AX5")
    }

    private func probePinnedTabsSwipe(_ extra: [String], _ tag: String) {
        // どの指の操作が受けたかの記録（`mypage.tabs.probe`・`ProfileTabSwipeLog`・Debug のみ）
        let app = launchProfileLooks(extra + ["-JPPreviewTabSwipeProbe", "YES"])
        defer { app.terminate() }
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20) && tabBar.buttons.count > 4, "\(tag): 下のタブが出ない")
        guard tabBar.exists, tabBar.buttons.count > 4 else { return }
        tabBar.buttons.element(boundBy: 4).tap()
        let edit = app.buttons["mypage.edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 20), "\(tag): マイページの見出しが出ない")
        XCTAssertTrue(app.buttons["profile.tab.posts"].firstMatch.waitForExistence(timeout: 10), "\(tag): 区分の札（投稿）が見つからない")
        let photo = app.buttons["mypage.photo"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 20), "\(tag): 投稿の格子が出ない（深く送れない）")
        guard photo.exists else { return }
        // マイページの札の並び（`ProfileTab.tabs`）。「人気」は写真を読んだあとに、足りる利用者だけに出る
        let ids = ["posts", "popular", "trips"]
            .filter { $0 != "popular" || app.buttons["profile.tab.popular"].firstMatch.exists }
        let tabs = ids.map { app.buttons["profile.tab.\($0)"].firstMatch }
        // カバーは通信で来る（来てから測る）
        Thread.sleep(forTimeInterval: 3)
        let pinnedRow = app.descendants(matching: .any)["mypage.tabs.pinned"].firstMatch
        let swipeProbe = app.descendants(matching: .any)["mypage.tabs.probe"].firstMatch
        let width = app.frame.width
        // 本棚の中身の目印（左の端にある）
        let tripMarks = ["trips.onlyMe"]
            .map { app.descendants(matching: .any)[$0].firstMatch }

        /// 画面と交わっているか。**画面の外の要素に `isHittable` を聞かない**——横に送る並びで画面の外へ出た札に聞くと、
        /// XCTest が「押す点を決められない」で落ちる（Mac run 1222・AX3 の favorites x457.7-567.7・画面幅 440）
        func onScreen(_ e: XCUIElement) -> Bool {
            e.exists && !e.frame.isEmpty && e.frame.intersects(app.frame)
        }
        func frame(_ e: XCUIElement) -> String {
            guard e.exists else { return "-" }
            let f = e.frame
            let text = String(format: "x%.1f-%.1f,y%.1f-%.1f", f.minX, f.maxX, f.minY, f.maxY)
            guard onScreen(e) else { return text + ",off" }
            return text + (e.isHittable ? ",hit" : "")
        }
        func selected() -> [String] { zip(ids, tabs).filter { $0.1.exists && $0.1.isSelected }.map(\.0) }
        func tripMark() -> XCUIElement? { tripMarks.first { $0.exists } }
        func log(_ step: String) {
            let row = zip(ids, tabs).map { "\($0.0)(\(frame($0.1)))" }.joined(separator: " ")
            let scrolls = pinnedRow.exists ? "\(pinnedRow.scrollViews.count)" : "-"
            // 縦の送りの位置の目安: 見出し（「編集」）の位置・縦の送りの枠・旅の記録の目印の全部（中身の長さの目安）
            let marks = tripMarks.filter(\.exists).map { "\($0.identifier)(\(frame($0)))" }.joined(separator: " ")
            let scrollViews = (0..<min(app.scrollViews.count, 3))
                .map { frame(app.scrollViews.element(boundBy: $0)) }.joined(separator: " ")
            let line = "[tabsAX] \(tag) \(step): width=\(width) height=\(app.frame.height) sel=\(selected().joined(separator: "+")) "
                + "pinned=\(pinnedRow.exists) pinnedFrame=\(frame(pinnedRow)) rowScrollViews=\(scrolls) "
                + "tabs=[\(row)] photo=\(frame(photo)) edit=\(frame(edit)) trips=[\(marks)] scrollViews=[\(scrollViews)]"
                // どの指の操作が受けたか（UIKit のパン pan[row|content]・留まった札 overlay・横の送り hx・選んだ札 sel）
                + " probe={\(swipeProbe.exists ? ((swipeProbe.value as? String) ?? "-") : "missing")}"
            print(line)
            XCTContext.runActivity(named: line) { _ in }
            let note = XCTAttachment(string: line)
            note.name = "tabsAX \(tag) \(step)"
            note.lifetime = .keepAlways
            add(note)
        }
        /// 札の行の上を、画面の横幅の 6 割だけ払う（左へ払うと右隣の札）。留まった札が無ければ流れている元の行の上
        func swipeRow(left: Bool) {
            let y = pinnedRow.exists ? pinnedRow.frame.midY : tabs[0].frame.midY
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let from = origin.withOffset(CGVector(dx: left ? width * 0.8 : width * 0.2, dy: y))
            let to = origin.withOffset(CGVector(dx: left ? width * 0.2 : width * 0.8, dy: y))
            from.press(forDuration: 0.05, thenDragTo: to)
            Thread.sleep(forTimeInterval: 1.5)
        }
        /// どちらに転んでも崩れてはいけない所: 選んでいる札は1つ・`allowed` の中・中身がその札のもので横にずれていない
        func checkSettled(_ step: String, allowed: [String], photoX: CGFloat) {
            let sel = selected()
            XCTAssertEqual(sel.count, 1, "\(tag) \(step): 選んでいる札が1つでない（\(sel)）")
            guard let now = sel.first else { return }
            XCTAssertTrue(allowed.contains(now), "\(tag) \(step): 1回の払いで \(now) へ替わった（期待 \(allowed) のどれか）")
            switch now {
            case "posts":
                XCTAssertTrue(photo.exists, "\(tag) \(step): 投稿を選んでいるのに格子が見えない")
                if photo.exists {
                    XCTAssertEqual(photo.frame.minX, photoX, accuracy: 2, "\(tag) \(step): 投稿の中身が横にずれて止まった")
                }
            case "popular":
                XCTAssertFalse(onScreen(photo) && photo.isHittable, "\(tag) \(step): 人気を選んでいるのに投稿の格子が押せる")
                let popularPhoto = app.buttons["profile.popular.photo"].firstMatch
                XCTAssertTrue(popularPhoto.exists, "\(tag) \(step): 人気を選んでいるのに格子が見えない")
                if popularPhoto.exists {
                    // 1枚目はいつも左端の列（投稿の格子は下書きの札が先頭に並ぶことがあるので、位置を比べない）
                    XCTAssertTrue((-2...width * 0.2).contains(popularPhoto.frame.minX),
                                  "\(tag) \(step): 人気の中身が横にずれて止まった（\(frame(popularPhoto))）")
                }
            case "trips":
                // 選んでいない札は読み上げから外す（`ProfileTabPager`）——投稿の格子が押せれば中身が替わっていない
                XCTAssertFalse(onScreen(photo) && photo.isHittable, "\(tag) \(step): 本棚を選んでいるのに投稿の格子が押せる")
                if let mark = tripMark() {
                    XCTAssertTrue(mark.frame.minX >= -2 && mark.frame.minX < width * 0.5,
                                  "\(tag) \(step): 本棚の中身が横にずれて止まった（\(frame(mark))）")
                }
            default:
                break
            }
        }

        log("rest")
        // 下へ送る（重ねた札が出るまで。大きい字は見出しが長い）
        var pushes = 0
        while !pinnedRow.exists, pushes < 10 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        XCTAssertTrue(pinnedRow.exists, "\(tag): 下へ送っても区分の札が上に留まらない（\(pushes) 回送った）")
        guard pinnedRow.exists else { return }
        log("pinned(pushes=\(pushes))")
        XCTAssertEqual(selected(), ["posts"], "\(tag): 留まった時に「投稿」を選んでいない")
        let photoX = photo.exists ? photo.frame.minX : 0
        shoot(app, "14y-マイページ（大きい字で札が留まる・\(tag)）")

        // 1. 留まった札の行を左へ払う（投稿 → 右隣の札のはず。替わらなくても数は残す）
        swipeRow(left: true)
        log("after-left")
        shoot(app, "14y-マイページ（大きい字で留まった札を左へ払う・\(tag)）")
        checkSettled("左へ払った後", allowed: [ids[1]], photoX: photoX)

        // 2. 右へ払って戻す（替えた札は頭から見せるので、留まりが外れていれば元の行の上で払う。どちらかはログの pinned=）
        swipeRow(left: false)
        log("after-right")
        // 2026-11-14（Mac run 1233）: AX3・AX5 で横に送る並びの札の行の上を右へ払っても「旅の記録」のままだった
        // （`pan[row] receive -> no(hscroll)`）。直した後は、どの字の大きさでも払いで「投稿」に戻る
        checkSettled("右へ払った後", allowed: ["posts"], photoX: photoX)
    }

    /// 画面の絵の1点（ポイント）の明るさ（0〜255）。読めなければ nil
    private static func luma(_ image: UIImage, at point: CGPoint) -> Double? {
        guard let cg = image.cgImage else { return nil }
        let scale = image.scale
        let x = Int(point.x * scale), y = Int(point.y * scale)
        guard x >= 0, y >= 0, x < cg.width, y < cg.height,
              let one = cg.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return 0.299 * Double(px[0]) + 0.587 * Double(px[1]) + 0.114 * Double(px[2])
    }

    /// **カバーの下端のフェード**（2026-10-28 owner が案A を選んだ・`ProfileCoverFade`）。マイページの上を1枚と、
    /// カバーの下端と黒の継ぎ目を切り出した1枚を撮る。前の絵は main の回の `14-マイページ`。
    /// 見本の利用者にカバーが無い（額縁が出る・見出しが上に詰まる）回は落とす（札 #531）
    func testCapturesProfileCoverFade() {
        let app = launchProfileLooks()
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return unreached(app, "tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4") }
        tabBar.buttons.element(boundBy: 4).tap()
        let edit = app.buttons["mypage.edit"].firstMatch
        guard edit.waitForExistence(timeout: 20) else { return unreached(app, "edit.waitForExistence(timeout: 20)") }
        // カバーは通信で来る。「編集」はカバーの有無にかかわらず名前の段にある（#415）ので、
        // カバーが出たかは名前の段の高さで見る: カバー（150・2026-12-02 札 #794）の下端に顔（88）を 44 重ねた下＝約 200pt。
        // 無い人は時計の下の設定の丸の高さから 72pt の顔の下（約 140pt）。間の 170pt で分ける
        Thread.sleep(forTimeInterval: 4)
        let nameLine = app.descendants(matching: .any)["mypage.nameLine"].firstMatch
        guard nameLine.exists, !app.descendants(matching: .any)["mypage.coverFrame"].firstMatch.exists,
              nameLine.frame.minY > 170 else { return unreached(app, "nameLine.exists, !app.descendants(matching: .any)[\"mypage.coverFrame\"].firstMatch.exists, nameLine.frame.minY > 170") }
        shoot(app, "106-マイページ（カバーの下端のフェード）")

        // 継ぎ目の寄り: 帯の下の方（60% の透明 → 下端の黒）と、その下の黒い地。
        // 帯の下端はアイコン（88pt を 44pt 重ねる）の真ん中あたり＝名前の少し上
        let screen = app.screenshot().image
        let scale = screen.scale
        let seam = CGRect(x: 0, y: max(0, nameLine.frame.minY - 280), width: screen.size.width, height: 300)
        guard let cg = screen.cgImage?.cropping(to: CGRect(x: seam.minX * scale, y: seam.minY * scale,
                                                           width: seam.width * scale, height: seam.height * scale))
        else { return unreached(app, "let cg = screen.cgImage?.cropping(to: CGRect(x: seam.minX * scale, y: seam.minY * scale, width: seam.width * scale, height: seam.height * scale))") }
        let crop = XCTAttachment(image: UIImage(cgImage: cg, scale: scale, orientation: .up))
        crop.name = "106a-マイページ（カバーの継ぎ目の寄り）"
        crop.lifetime = .keepAlways
        add(crop)
    }

    /// **マイページの見出しの並び**（2026-10-30 owner #415・案 ①②）。数（投稿・フォロワー・フォロー中）は
    /// 顔の右（名前の段より上）、「編集」は名前の段の右端。見本の利用者のまま（カバーが出ればカバーの回）と、
    /// カバーの無い回（額縁が出る）の2回で撮り、並びが違えば落とす。出なければ撮らない（この試験の決まり）
    func testCapturesMyPageHeaderRows() {
        for (extra, suffix) in [([String](), "見本の利用者"), (["-JPPreviewNoCover", "YES"], "カバーなし"),
                                (["-JPPreviewBareHeader", "YES"], "カバーも額縁もなし")] {
            let app = launchProfileLooks(extra)
            let tabBar = app.tabBars.firstMatch
            guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
            tabBar.buttons.element(boundBy: 4).tap()
            let edit = app.buttons["mypage.edit"].firstMatch
            guard edit.waitForExistence(timeout: 20) else { return }
            // カバー・数は通信で来る
            Thread.sleep(forTimeInterval: 4)
            let nameLine = app.descendants(matching: .any)["mypage.nameLine"].firstMatch
            let stats = app.descendants(matching: .any)["mypage.stats"].firstMatch
            guard nameLine.exists else { return }
            XCTAssertTrue(stats.exists, "\(suffix): 数の並びが無い")
            let width = app.frame.width
            // ① 数は顔の右（顔 72 か 88 ＋左の端 16 より右）で、名前の段より上
            XCTAssertGreaterThanOrEqual(stats.frame.minX, 16 + 72, "\(suffix): 数が顔の右にない（minX \(stats.frame.minX)）")
            XCTAssertLessThanOrEqual(stats.frame.maxY, nameLine.frame.minY + 1,
                                     "\(suffix): 数が名前の段より下にある（BGM の下に戻っている）")
            // ② 「編集」は名前の段の右端（縦の真ん中がそろい、名前より右・右の端 16 に寄る）
            XCTAssertLessThan(abs(edit.frame.midY - nameLine.frame.midY), 12,
                              "\(suffix): 「編集」が名前の段にない（\(edit.frame.midY) / \(nameLine.frame.midY)）")
            XCTAssertGreaterThanOrEqual(edit.frame.minX, nameLine.frame.maxX, "\(suffix): 「編集」が名前の右でない")
            XCTAssertGreaterThanOrEqual(edit.frame.maxX, width - 16 - 2, "\(suffix): 「編集」が右端にない")
            XCTAssertGreaterThanOrEqual(edit.frame.height, 44, "\(suffix): 「編集」の当たりが 44pt 未満")
            XCTAssertEqual(edit.label, "プロフィールを編集", "\(suffix): 読み上げが変わった")
            // 額縁も無い回: 顔の段は右上の丸の下から始まる（数が丸の下に潜らない）
            if extra.contains("-JPPreviewBareHeader") {
                XCTAssertFalse(app.descendants(matching: .any)["mypage.coverFrame"].firstMatch.exists,
                               "\(suffix): 額縁が出ている")
                let gear = app.buttons["設定"].firstMatch
                if gear.exists {
                    XCTAssertGreaterThanOrEqual(stats.frame.minY, gear.frame.maxY - 1,
                                                "\(suffix): 数が設定の丸に重なっている（\(stats.frame.minY) / \(gear.frame.maxY)）")
                }
            }
            shoot(app, "108-マイページ（見出しの並び・\(suffix)）")
            app.terminate()
        }
    }

    /// **マイページの額縁 → プロフィールの編集（カバーのシートがすぐ開く）→ 候補を押す → 位置を合わせる →
    /// 上の見本（ほかの人からの見え方）→ アイコンの切り抜き → 見本の帯を押すとシートがまた開く**
    /// （板 52・50・50b。2026-12-15 に「ほかの人からの見え方」の別の画面をやめ、編集の上の見本にした）。
    /// サーバーには何も送らない（保存は押さない）。出なければ撮らない（この試験の決まり）。
    /// 額縁・候補・見本のカバーとアイコンが 44pt 未満なら落とす
    func testCapturesProfileCoverPick() {
        let app = launchProfileLooks(["-JPPreviewNoCover", "YES"])
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 20) else { return }
        let frame = app.descendants(matching: .any)["mypage.coverFrame"].firstMatch
        guard frame.waitForExistence(timeout: 10) else { return XCTFail("カバーが無いのに額縁が出ない") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "104-マイページ（カバーの額縁）")
        XCTAssertGreaterThanOrEqual(frame.frame.height, 44, "額縁が 44pt 未満")
        guard frame.isHittable else { return }
        frame.tap()

        // 額縁から来たときは、カバーを選ぶシートがすぐ開く
        let pick = app.descendants(matching: .any)["profileEdit.coverPick"].firstMatch
        guard pick.waitForExistence(timeout: 15) else { return XCTFail("額縁からカバーのシートが開かない") }
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "104a-プロフィールの編集（カバーのシート）")
        XCTAssertTrue(app.buttons["profileEdit.coverDevice"].firstMatch.exists, "「端末の写真から選ぶ」が無い")
        let first = app.buttons["profileEdit.coverPick.0"].firstMatch
        if first.waitForExistence(timeout: 10) {
            XCTAssertGreaterThanOrEqual(first.frame.height, 44, "候補が 44pt 未満")
            let recent = app.buttons["profileEdit.coverSort.recent"].firstMatch
            XCTAssertGreaterThanOrEqual(recent.frame.height, 44, "「最近」が 44pt 未満")
            if first.isHittable {
                first.tap()
                // シートが閉じてから、カバーの位置を合わせる画面（owner 2026-10-28）。出なければ撮らずに先へ
                let done = app.buttons["coverCrop.done"].firstMatch
                if done.waitForExistence(timeout: 20) {
                    Thread.sleep(forTimeInterval: 2)
                    shoot(app, "104a2-カバーの位置を調整")
                    // 「完了」「キャンセル」は上のバーの系統の部品（iOS 26 は見た目 36 で報告し、当たりは系統が広げる）。
                    // 高さではなく、出ていることを確かめる
                    XCTAssertTrue(app.buttons["coverCrop.cancel"].firstMatch.exists, "「キャンセル」が無い")
                    done.tap()
                }
            }
        } else {
            app.buttons["profileEdit.coverClose"].firstMatch.tap()
        }

        // 編集の上の見本（ほかの人からの見え方）
        let preview = app.descendants(matching: .any)["profileEdit.preview"].firstMatch
        guard preview.waitForExistence(timeout: 10) else { return XCTFail("編集の上に見本が無い") }
        Thread.sleep(forTimeInterval: 4)
        shoot(app, "104b-プロフィールの編集（ほかの人からの見え方）")
        let cover = app.buttons["profileEdit.cover"].firstMatch
        XCTAssertTrue(cover.exists, "見本のカバーが押せない")
        XCTAssertGreaterThanOrEqual(cover.frame.height, 44, "見本のカバーが 44pt 未満")

        let avatar = app.buttons["profileEdit.avatar"].firstMatch
        if avatar.waitForExistence(timeout: 5), avatar.isHittable {
            XCTAssertGreaterThanOrEqual(avatar.frame.height, 44, "見本のアイコンが 44pt 未満")
            avatar.tap()
            let done = app.buttons["avatarCrop.done"].firstMatch
            if done.waitForExistence(timeout: 10) {
                Thread.sleep(forTimeInterval: 4)
                shoot(app, "104c-アイコンを選ぶ（丸く切り抜く）")
                XCTAssertGreaterThanOrEqual(app.buttons["avatarCrop.device"].firstMatch.frame.height, 44, "「端末の写真から」が 44pt 未満")
                goBack(app)
            }
        }

        // 見本の帯を押すと、シートがまた開く（この編集で選んだ写真があれば「位置を調整」も出る）
        guard cover.waitForExistence(timeout: 10), cover.isHittable else { return }
        cover.tap()
        guard pick.waitForExistence(timeout: 10) else { return XCTFail("見本の帯を押してもカバーのシートが開かない") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "104d-カバーのシート（見本の帯から）")
    }

    /// **プロフィールの編集の「プロフィールの色」**（2026-11-29 owner「虹色のとこだけ残してデフォルト色消そう」）。
    /// 見本の8色の丸は無く、虹の丸と「なし」だけ。前の見本の色（#34d399）を持つ人は虹の丸がその色で選ばれた形、
    /// 「なし」を押すと虹に戻って「なし」が選ばれた形。ふつうの字・大きな字（AX3）で撮る。
    /// 英語は撮らない——アプリは日本語で固定（`Locale.preferredAppLanguage` が "ja"）で、
    /// `-AppleLanguages (en)` でも日本語の絵になった（run 1903）。英語の文は単体の側で見る
    /// 顔の輪に出ない色（真鍮に近い #c9a66b）の回は、色の欄の下に「この色は顔の周りの輪には出ません」の一言が出る（2026-11-29）。
    /// ふつうの色の回には出ない
    /// サーバーには何も送らない（保存は押さない）。出なければ撮らない（この試験の決まり）。丸と「なし」が 44pt 未満なら落とす
    func testCapturesProfileThemeColor() {
        let cases: [(String, [String], String)] = [
            ("ふつう", [], "#34d399"),
            ("大きな字", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityExtraLarge"], "#34d399"),
            ("輪に出ない色", [], "#c9a66b"),
        ]
        for (suffix, extra, color) in cases {
            let app = XCUIApplication.jp()
            app.launchArguments += ["-legal.consent.version", "0"]
            app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
            app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
            app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
            app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
            app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
            app.launchArguments += ["-JPPreviewThemeColor", color]
            app.launchArguments += extra
            app.launch()
            let agree = app.buttons["legal.agree"]
            if agree.waitForExistence(timeout: 30) { agreeUntilGone(agree) }

            let tabBar = app.tabBars.firstMatch
            guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { app.terminate(); continue }
            tabBar.buttons.element(boundBy: 4).tap()
            let edit = app.buttons["mypage.edit"].firstMatch
            guard edit.waitForExistence(timeout: 20), edit.isHittable else { app.terminate(); continue }
            edit.tap()
            // 色の欄はフォームの下の方で、List は画面に出るまで行を作らない（run 1896: 20 秒待っても木に無かった）。
            // 編集の画面が出たのを待ってから、欄が出るまで上へ送る
            guard app.buttons["profileEdit.avatar"].firstMatch.waitForExistence(timeout: 20) else { app.terminate(); continue }
            let swatch = app.buttons["profileEdit.themeColor"].firstMatch
            var pushes = 0
            while !swatch.exists, pushes < 8 {
                app.swipeUp()
                Thread.sleep(forTimeInterval: 1)
                pushes += 1
            }
            guard swatch.exists else { app.terminate(); continue }
            scrollTo(swatch, in: app)
            let none = app.buttons["profileEdit.themeColor.none"].firstMatch
            Thread.sleep(forTimeInterval: 2)
            let ringHidden = app.staticTexts["profileEdit.themeColor.ringHidden"].firstMatch
            if color == "#c9a66b" {
                XCTAssertTrue(ringHidden.waitForExistence(timeout: 5), "輪に出ない色なのに一言が出ない")
                XCTAssertEqual(ringHidden.label, "この色は顔の周りの輪には出ません。このままでも保存できます")
                shoot(app, "109c-プロフィールの色（輪に出ない色）")
            } else {
                XCTAssertFalse(ringHidden.exists, "ふつうの色なのに「輪には出ません」が出ている（\(suffix)）")
            }
            shoot(app, "109a-プロフィールの色（前の見本の色・\(suffix)）")
            // 大きな字では 43.999999999999886 と出る（run 1951）。浮動小数の誤差は許す（2001 行の丸と同じ 44 - 0.01）
            XCTAssertGreaterThanOrEqual(swatch.frame.height, 44 - 0.01, "虹の丸が 44pt 未満（\(suffix)）")
            XCTAssertTrue(swatch.isSelected, "前の見本の色なのに虹の丸が選ばれていない（\(suffix)）")
            XCTAssertFalse(none.isSelected, "色があるのに「なし」が選ばれている（\(suffix)）")
            XCTAssertFalse(app.buttons["色 #38bdf8"].exists, "見本の色の丸が残っている（\(suffix)）")
            guard none.exists, none.isHittable else { app.terminate(); continue }
            XCTAssertGreaterThanOrEqual(none.frame.height, 44 - 0.01, "「なし」が 44pt 未満（\(suffix)）")
            none.tap()
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "109b-プロフィールの色（なし・\(suffix)）")
            XCTAssertTrue(none.isSelected, "「なし」を押しても選ばれない（\(suffix)）")
            XCTAssertFalse(swatch.isSelected, "「なし」なのに虹の丸が選ばれている（\(suffix)）")
            app.terminate()
        }
    }

    /// **顔の周りのプロフィールの色の輪**（2026-11-29 判断・`ProfileColorRing`）。
    ///
    /// すべて見本の通信（`-JPPreviewLocalBackend`）で回し、ストーリーの有る無しを決めておく（「どちらでも通る」分かれ方をしない）。
    /// 輪が出ているか・色は見えない要素の値で見る（色は画面の木から取れない）。マイページは `mypage.colorRing`、
    /// 人のページは `profile.colorRing` と名前を分け、隣のタブに残った顔を拾わない。
    /// - ストーリーなし: 明るい色（カバー・カバーなし）は出す。真鍮に近い色（#c9a66b・72pt の顔）、
    ///   黒い地で見えにくい色（#1a1a2e）と「なし」は出さない（真鍮は run 1946 で未見のストーリーの輪と見分けがつかなかった）
    /// - ストーリーあり（`-JPPreviewStories`）: マイページも人のページも、ストーリーの輪だけで色の輪は出さない
    /// - ストーリーが無い人の人のページ: 色の輪を出す（`-JPPreviewOthersThemeColor` で色を決め、値まで見る）
    /// ストーリーの回と人のページは `testCapturesProfileColorRingOnUserPage`（1本 5 分の上限に収めるため分けた）
    /// サーバーには何も送らない
    func testCapturesProfileColorRing() {
        let cases: [(color: String, extra: [String], suffix: String, expected: String)] = [
            ("#34d399", [], "明るい色・カバー", "#34d399"),
            ("#34d399", ["-JPPreviewBareHeader", "YES"], "明るい色・カバーなし", "#34d399"),
            ("#c9a66b", ["-JPPreviewBareHeader", "YES"], "真鍮に近い色・カバーなし", "none"),
            ("#1a1a2e", [], "見えにくい色", "none"),
            ("none", ["-JPPreviewBareHeader", "YES"], "なし", "none"),
        ]
        for item in cases {
            let app = launchProfileLooks(["-JPPreviewLocalBackend", "YES", "-JPPreviewThemeColor", item.color,
                                          "-JPPreviewLayoutProbe", "YES"] + item.extra)
            defer { app.terminate() }
            guard openMyPage(app, item.suffix) else { return }
            let probe = app.descendants(matching: .any)["mypage.colorRing"].firstMatch
            XCTAssertTrue(probe.waitForExistence(timeout: 10), "\(item.suffix): 顔の見えない要素が無い（ストーリーの輪が出ているか、顔が描かれていない）")
            XCTAssertFalse(app.buttons["story.avatar.ring"].firstMatch.exists, "\(item.suffix): ストーリーが無いはずなのに輪が出ている")
            Thread.sleep(forTimeInterval: 3)
            shoot(app, "110a-プロフィールの色の輪（マイページ・\(item.suffix)）")
            XCTAssertEqual(probe.value as? String, item.expected, "\(item.suffix): 輪の色が違う")
        }
    }

    /// 顔の色の輪の、ストーリーがある人（マイページ → 人のページ）とストーリーが無い人の人のページ。
    /// `testCapturesProfileColorRing` から分けた——1本で7回起動すると 1 本 5 分の上限を超えた（run 1951 で 274 秒、run 1954 で超過）
    func testCapturesProfileColorRingOnUserPage() {
        // ストーリーがある人は、ストーリーの輪だけ（マイページ → 人のページ）
        let app = launchProfileLooks(["-JPPreviewLocalBackend", "YES", "-JPPreviewStories", "YES", "-JPPreviewFeedProbe", "YES",
                                      "-JPPreviewThemeColor", "#34d399", "-JPPreviewLayoutProbe", "YES"])
        defer { app.terminate() }
        guard openMyPage(app, "ストーリーあり") else { return }
        XCTAssertTrue(app.buttons["story.avatar.ring"].firstMatch.waitForExistence(timeout: 15), "マイページ: 見本の自分のストーリーの輪が出ない")
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "110b-プロフィールの色の輪（マイページ・ストーリーあり）")
        XCTAssertFalse(app.descendants(matching: .any)["mypage.colorRing"].firstMatch.exists, "マイページ: ストーリーの輪と色の輪が両方出ている")

        // 人のページ（新しく載った写真の作者。見本のストーリーは新着の作者から作るので、この人には輪がある）
        guard openNewestAuthorPage(app, "ストーリーあり") else { return }
        XCTAssertTrue(waitForHittableStoryRing(app), "人のページ: ストーリーの輪が出ない")
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "110c-プロフィールの色の輪（人のページ・ストーリーあり）")
        XCTAssertFalse(app.descendants(matching: .any)["profile.colorRing"].firstMatch.exists, "人のページ: ストーリーの輪と色の輪が両方出ている")
        app.terminate()

        // ストーリーが無い人の人のページは色の輪を出す（見本のストーリーを出さない回。色は `-JPPreviewOthersThemeColor` で決めておく）
        let plain = launchProfileLooks(["-JPPreviewLocalBackend", "YES", "-JPPreviewFeedProbe", "YES",
                                        "-JPPreviewOthersThemeColor", "#34d399", "-JPPreviewLayoutProbe", "YES"])
        defer { plain.terminate() }
        guard plain.tabBars.firstMatch.waitForExistence(timeout: 20) else { XCTFail("ストーリーなし: タブが出ない"); return }
        guard openNewestAuthorPage(plain, "ストーリーなし") else { return }
        let probe = plain.descendants(matching: .any)["profile.colorRing"].firstMatch
        XCTAssertTrue(probe.waitForExistence(timeout: 15), "人のページ（ストーリーなし）: 顔の見えない要素が無い")
        XCTAssertFalse(waitForHittableStoryRing(plain, timeout: 3), "人のページ（ストーリーなし）: ストーリーが無いはずなのに輪が出ている")
        Thread.sleep(forTimeInterval: 2)
        shoot(plain, "110d-プロフィールの色の輪（人のページ・ストーリーなし）")
        XCTAssertEqual(probe.value as? String, "#34d399", "人のページ（ストーリーなし）: 輪の色が違う")
    }

    /// **人のページの、フォローできなかった帯とブロック中の案内**（2026-12-23 判断、札 #1055）。見本の通信はフォローの一覧に
    /// 答えない（503）ので、「フォローする」は必ず失敗する。帯が押したボタンのすぐ下に出ること、「もう一度」が押せること、
    /// ブロックしたら「ブロックしています」と言うことを見る。ブロックは端末に残るので、この試験だけの人で開く
    func testCapturesUserPageFollowFailureAndBlocked() {
        let app = launchProfileLooks(["-JPPreviewLocalBackend", "YES", "-JPPreviewFeedProbe", "YES"], userId: "ui-block-\(UUID().uuidString)")
        defer { app.terminate() }
        guard app.tabBars.firstMatch.waitForExistence(timeout: 20) else { return XCTFail("タブが出ない") }
        guard openNewestAuthorPage(app, "フォローの失敗") else { return }
        // 上のバーの ⋯ は、目印（`userProfile.more`）でも名前でも見つからない回がある（run 1337、51333586640）。
        // 見つからなければ、上のバーのいちばん右の押せるものを使う（写真の詳細の「戻る」は左）
        let marked = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == %@ OR label == %@", "userProfile.more", "この人の操作")).firstMatch
        _ = marked.waitForExistence(timeout: 8)
        let bar = app.navigationBars.buttons.allElementsBoundByIndex.filter { $0.isHittable }
        print("[userPage] 上のバー: \(bar.map { "\($0.identifier)|\($0.label)|\($0.frame)" })")
        guard let more = marked.exists ? marked : bar.max(by: { $0.frame.maxX < $1.frame.maxX }),
              more.frame.midX > app.frame.midX else { return XCTFail("人のページの上のバーに ⋯ が無い") }
        // 写真の詳細の作者の行にも「フォローする」がある。押せる方（前の画面ではない方）を選ぶ
        let follows = app.buttons.matching(NSPredicate(format: "label == %@", "フォローする"))
        _ = follows.firstMatch.waitForExistence(timeout: 10)
        guard let follow = (0..<follows.count).map({ follows.element(boundBy: $0) }).first(where: { $0.isHittable }) else {
            return XCTFail("「フォローする」が押せない")
        }
        // 幅いっぱいの主ボタン（左右 16）
        XCTAssertEqual(follow.frame.width, app.frame.width - 32, accuracy: 2, "「フォローする」が幅いっぱいでない")
        follow.tap()
        let retry = app.buttons["userProfile.actionFailed.retry"].firstMatch
        guard retry.waitForExistence(timeout: 15) else { return XCTFail("フォローできなかった帯が出ない") }
        waitUntilStill(retry)
        shoot(app, "21c-人のページ（フォローできなかった）")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "フォローできませんでした")).firstMatch.exists,
                      "何ができなかったかの文が無い")
        XCTAssertGreaterThanOrEqual(retry.frame.height, 43.9, "「もう一度」の当たりが 44pt 未満")
        XCTAssertGreaterThanOrEqual(retry.frame.midY, follow.frame.maxY, "帯がボタンの下に無い")
        XCTAssertLessThan(retry.frame.minY - follow.frame.maxY, 40, "帯がボタンから離れている")
        retry.tap()
        XCTAssertTrue(retry.waitForExistence(timeout: 10), "やり直しも失敗したのに帯が消えた")

        more.tap()
        let block = app.buttons["この人をブロック"].firstMatch
        guard block.waitForExistence(timeout: 5) else { return XCTFail("⋯ に「この人をブロック」が無い") }
        block.tap()
        let confirm = app.alerts.buttons["ブロック"].firstMatch
        guard confirm.waitForExistence(timeout: 5) else { return XCTFail("ブロックの確かめが出ない") }
        confirm.tap()
        guard app.staticTexts["ブロックしています"].firstMatch.waitForExistence(timeout: 15) else {
            return XCTFail("ブロックしたのに「ブロックしています」が出ない")
        }
        // 「ブロックしました」の知らせが消えてから撮る
        let notice = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "ブロックしました")).firstMatch
        pollUntil(timeout: 10, what: "ブロックの知らせが消える") { !notice.exists }
        shoot(app, "21d-人のページ（ブロックしている人）")
        XCTAssertFalse(retry.exists, "ブロックしたのにフォローの失敗の帯が残っている")
    }

    /// ホームの新着の写真を開き、作者の行から人のページへ。行けなければ落とす
    private func openNewestAuthorPage(_ app: XCUIApplication, _ label: String) -> Bool {
        app.tabBars.firstMatch.buttons.element(boundBy: 0).tap()
        Thread.sleep(forTimeInterval: 2)
        guard let photo = revealNewestFeedTile(app) else { XCTFail("\(label): 新着の写真が見つからない"); return false }
        photo.tap()
        let author = app.buttons["photo.author"].firstMatch
        revealAboveComposer(app, author)
        guard author.exists, author.isHittable else { XCTFail("\(label): 写真の作者の行が押せない"); return false }
        author.tap()
        return true
    }

    /// 押せるストーリーの輪が出るまで待つ（前の画面に残った作者の顔は押せないので、押せる輪だけを数える）
    private func waitForHittableStoryRing(_ app: XCUIApplication, timeout: Int = 15) -> Bool {
        let rings = app.buttons.matching(identifier: "story.avatar.ring")
        for _ in 0..<timeout {
            if (0..<rings.count).contains(where: { rings.element(boundBy: $0).isHittable }) { return true }
            Thread.sleep(forTimeInterval: 1)
        }
        return false
    }

    /// マイページのタブを開き、見出しが出るまで待つ。出なければ落とす（黙って先へ進めない）
    private func openMyPage(_ app: XCUIApplication, _ label: String) -> Bool {
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else {
            XCTFail("\(label): タブが出ない")
            return false
        }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 20) else {
            XCTFail("\(label): マイページの「編集」が出ない")
            return false
        }
        return true
    }

    /// **初めての投稿のあと「この1枚をカバーに」**（板 51・`-JPPreviewCoverOffer first`・サーバーには何も送らない）。
    /// 見本は必ず出るので、出ない・「カバーにする」「あとで」「もう聞かないで」が無い・44pt 未満なら落とす。「あとで」で閉じる
    func testCapturesCoverOffer() {
        let app = launchProfileLooks(["-JPPreviewCoverOffer", "first"])
        let apply = app.buttons["coverOffer.apply"].firstMatch
        guard apply.waitForExistence(timeout: 45) else { return XCTFail("差し出しが出ない") }
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "105-この1枚をカバーに（初めての投稿）")
        let later = app.buttons["coverOffer.later"].firstMatch
        let never = app.buttons["coverOffer.never"].firstMatch
        for (button, name) in [(apply, "カバーにする"), (later, "あとで"), (never, "もう聞かないで")] {
            XCTAssertTrue(button.exists, "「\(name)」が無い")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "「\(name)」が 44pt 未満")
        }
        XCTAssertTrue(app.descendants(matching: .any)["coverOffer.coins"].firstMatch.exists, "硬貨の行が無い")
        guard later.isHittable else { return XCTFail("「あとで」を押せない") }
        later.tap()
        // 閉じたかは「カバーにする」が無くなった・押せなくなったで見る。2026-10-30 Mac run（41139085964）では、録画で
        // 札は 0.5 秒で下へ閉じてホームが出ているのに、`exists` だけで見た待ちが 5 秒で切れて落ちた（閉じた札の
        // 要素が読み上げの木にしばらく残ると見られる。確かめきれてはいない）。押せる所に残っていれば閉じていないので落とす
        let gone = NSPredicate(format: "exists == false OR hittable == false")
        let closed = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: apply)], timeout: 10)
        XCTAssertEqual(closed, .completed, "「あとで」で閉じない")
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5) && app.tabBars.firstMatch.isHittable,
                      "「あとで」のあと下のタブに戻らない")
    }

    /// **いいねが集まった1枚をカバーに**（板 51b・カバーあり・`-JPPreviewCoverOffer liked`）。「今のままにする」で閉じる
    func testCapturesCoverOfferLiked() {
        let app = launchProfileLooks(["-JPPreviewCoverOffer", "liked"])
        let apply = app.buttons["coverOffer.apply"].firstMatch
        guard apply.waitForExistence(timeout: 45) else { return XCTFail("差し出しが出ない") }
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "105a-この1枚をカバーに（いいねが集まった）")
        XCTAssertFalse(app.descendants(matching: .any)["coverOffer.coins"].firstMatch.exists, "カバーがあるのに硬貨を約束している")
        let keep = app.buttons["coverOffer.later"].firstMatch
        XCTAssertGreaterThanOrEqual(keep.frame.height, 44, "「今のままにする」が 44pt 未満")
        guard keep.isHittable else { return XCTFail("「今のままにする」を押せない") }
        keep.tap()
    }

    /// **アイコン・カバーのお礼**（板 53・`-JPPreviewCoinReward`）。1つ（アイコン）と、設定済みの人に両方まとめた +6。
    /// 見本は必ず出るので、出ない・「カプセルを回す」「あとで」「閉じる」が無い・44pt 未満なら落とす
    func testCapturesCoinReward() {
        for (arg, name) in [("avatar", "106-アイコンを設定したお礼"), ("both", "106a-アイコンとカバーのお礼（設定済みの人）")] {
            let app = launchProfileLooks(["-JPPreviewCoinReward", arg])
            let turn = app.buttons["coinReward.turn"].firstMatch
            guard turn.waitForExistence(timeout: 45) else { return XCTFail("お礼の知らせが出ない（\(arg)）") }
            Thread.sleep(forTimeInterval: 2)
            shoot(app, name)
            for id in ["coinReward.turn", "coinReward.later", "coinReward.close"] {
                let button = app.buttons[id].firstMatch
                XCTAssertTrue(button.exists, "\(id) が無い")
                XCTAssertGreaterThanOrEqual(button.frame.height, 44, "\(id) が 44pt 未満")
            }
            XCTAssertEqual(app.descendants(matching: .any)["coinReward.breakdown"].firstMatch.exists, arg == "both",
                           "内訳（アイコン +3 · カバー +3）の出し分けが違う")
            app.terminate()
        }
    }

    // MARK: - 大きい文字（Dynamic Type・2026-10-21）

    /// 文字の大きさの設定をアクセシビリティの XL にして起動する鍵（シミュレータの設定を変えずに、このアプリだけ）
    private static let largeText = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]

    /// 決まった所（画面の割合 `x`・`from` → `to`）から指で上へ送り、`element` の下端が下の帯（タブ）より上に来たら止める
    /// （12回まで）。送り過ぎると上の立体の車の下へ隠れるので、押せるかでは続けない（Mac run 631）。
    /// `swipeUp` は画面の真ん中から払うので、真ん中に回す物（立体の車・きっぷ）がある画面では送れない
    private func dragUp(_ app: XCUIApplication, until element: XCUIElement, x: CGFloat = 0.5, from: CGFloat, to: CGFloat) {
        let window = app.windows.firstMatch
        let bottom = window.frame.maxY - 120
        var pushes = 0
        while element.exists, element.frame.maxY > bottom, pushes < 12 {
            // ゆっくり引いて、離す前に止める（勢いが残ると目当てを越えて上の車の下へ隠れる・Mac run 647）
            window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: from))
                .press(forDuration: 0.1, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: to)),
                       withVelocity: .slow, thenHoldForDuration: 0.4)
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
    }

    /// **旅のトランク（大きい文字）**: 上と、手持ちのラベルの下のボタン（貼る・好きなデザインで作る・削除）。開けなければ撮らずに抜ける。
    /// **出たのにボタンが 44pt 未満・押せなければ落とす**（作れる回数のある見本 `-JPPreviewTrunkCustomReady` で3つを出す・#706）
    func testCapturesTrunkLargeText() {
        let app = launchTrunk(["-JPPreviewTrunk", "YES", "-JPPreviewPro", "YES", "-JPPreviewTrunkCustomReady", "YES"] + Self.largeText)
        guard openTrunk(app) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "90x-大きい文字（旅のトランク）")
        guard openTrunkPocket(app) else { return }
        let cell = app.buttons["trunk.pocket.cell"].firstMatch
        guard cell.waitForExistence(timeout: 10) else { return }
        cell.tap()
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "92x-大きい文字（手持ちのラベル）")
        for id in ["trunk.pocket.stick", "trunk.pocket.custom", "trunk.pocket.delete"] {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.exists, "\(id) が無い")
            guard button.exists else { continue }
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "\(id) が 44pt 未満")
            XCTAssertTrue(button.isHittable, "\(id) を押せない")
        }
        // 3つは縦に積まれる（横並びに戻すと上端がそろって落ちる）
        let ys = ["trunk.pocket.stick", "trunk.pocket.custom", "trunk.pocket.delete"].map { app.buttons[$0].firstMatch.frame.minY }
        XCTAssertTrue(ys[0] < ys[1] && ys[1] < ys[2], "大きい文字なのに手持ちのボタンが縦に積まれていない（上端 \(ys)）")
    }

    /// **乗車券の「写真のページを開く」（小さい iPhone・文字 xxxLarge）**（札 #763 確かめ役 10）。
    /// 束の字は xxxLarge で止まる（`PassViewerView.typeLimit`）。いちばん狭い画面で、券の下の1行が増えても、
    /// 下のボタン（ありがとう・帳を開く）が画面の外へ押し出されないか。いつもの機種でも流れる（数は同じ決まりで見る）。
    /// 小さい機種では `screens` に `小さい画面` を足して流す
    func testCapturesPassOpenPhotoSmallLargeText() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewPass", "YES"]
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        app.launch()
        defer { app.terminate() }
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let open = app.buttons["pass.home.open"].firstMatch
        guard open.waitForExistence(timeout: 45) else { return XCTFail("見本の乗車券を入れたのに、ホームに札が出ない") }
        scrollTo(open, in: app)
        guard open.isHittable else { return XCTFail("ホームの乗車券の札が押せない") }
        open.tap()
        let card = app.descendants(matching: .any)["pass.viewer.card"].firstMatch
        guard card.waitForExistence(timeout: 10) else { return XCTFail("札を押しても束が開かない") }
        let link = app.buttons["pass.viewer.openPhoto"].firstMatch
        let ready = NSPredicate(format: "label == %@", "写真のページを開く")
        XCTAssertTrue(link.waitForExistence(timeout: 10), "券の下に「写真のページを開く」が無い")
        _ = XCTWaiter().wait(for: [expectation(for: ready, evaluatedWith: link)], timeout: 10)
        Thread.sleep(forTimeInterval: 1)
        let window = app.windows.firstMatch.frame
        // 狭い画面では券を縮めて、下のボタンを画面の中に残す（run 1917 は × と「帳を開く」が画面の外だった）
        print("measured [pass-small] window=\(window) link=\(link.frame) card=\(card.frame) deckScale=\(card.frame.height / 430)")
        XCTAssertTrue(window.contains(card.frame), "乗車券が画面の外にはみ出した（\(card.frame)）")
        XCTAssertGreaterThan(link.frame.minY, card.frame.maxY - 1, "「写真のページを開く」が乗車券に重なっている")
        shoot(app, "81t-乗車券の写真のページの行（小さい画面・文字 xxxLarge）")
        for (id, name) in [("pass.viewer.openPhoto", "写真のページを開く"), ("pass.viewer.thanks", "ありがとう"),
                           ("pass.viewer.file", "帳を開く"), ("pass.viewer.close", "閉じる")] {
            let b = app.buttons[id].firstMatch
            XCTAssertTrue(b.exists, "「\(name)」が無い")
            guard b.exists else { continue }
            print("measured [pass-small] \(id)=\(b.frame)")
            XCTAssertGreaterThanOrEqual(b.frame.height, 44, "「\(name)」が 44pt 未満")
            XCTAssertTrue(window.contains(b.frame), "「\(name)」が画面の外に押し出された（\(b.frame)）")
            XCTAssertTrue(b.isHittable, "「\(name)」を押せない")
        }
    }

    /// **すれちがいの束（大きい文字）**: 束の画面は送らないので字の伸びを xxxLarge で止めている（`PassViewerView.typeLimit`）。
    /// 文字をアクセシビリティの XL にしても、下のボタン（ありがとう・帳を開く）と × が画面の中で押せるか。
    /// 「ありがとう」を押した後（「送りました」・見本の束ではサーバーに送らない）も見る。
    /// 札が出なければ撮らずに抜ける。**出たのにボタンが画面の外・44pt 未満・押せなければ落とす**
    func testCapturesPassViewerLargeText() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewPass", "YES", "-JPPreviewLayoutProbe", "YES"]
        app.launchArguments += Self.largeText
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let open = app.buttons["pass.home.open"].firstMatch
        guard open.waitForExistence(timeout: 45) else { return }
        scrollTo(open, in: app)
        guard open.isHittable else { return }
        open.tap()
        let card = app.descendants(matching: .any)["pass.viewer.card"].firstMatch
        guard card.waitForExistence(timeout: 10) else { return XCTFail("札を押しても束が開かない") }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "81x-大きい文字（すれちがいの束）")
        let window = app.windows.firstMatch.frame
        func checkButtons(_ when: String) {
            for (id, name) in [("pass.viewer.close", "閉じる"), ("pass.viewer.thanks", "ありがとう"), ("pass.viewer.file", "帳を開く"),
                               ("pass.viewer.next", "次の乗車券（›）")] {
                let b = app.buttons[id].firstMatch
                XCTAssertTrue(b.exists, "\(when)「\(name)」が無い")
                guard b.exists else { continue }
                XCTAssertGreaterThanOrEqual(b.frame.height, 44, "\(when)「\(name)」が 44pt 未満")
                XCTAssertTrue(window.contains(b.frame), "\(when)「\(name)」が画面の外（\(b.frame)）")
                XCTAssertTrue(b.isHittable, "\(when)「\(name)」を押せない")
            }
        }
        checkButtons("大きい文字で")
        let thanks = app.buttons["pass.viewer.thanks"].firstMatch
        guard thanks.isHittable else { return }
        thanks.tap()
        let sent = app.buttons["pass.viewer.thanks"].firstMatch
        let done = NSPredicate(format: "label CONTAINS %@", "送りました")
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: done, evaluatedWith: sent)], timeout: 5), .completed,
                       "「ありがとう」を押しても「送りました」にならない")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "81y-大きい文字（すれちがいの束・ありがとうを送った）")
        checkButtons("ありがとうの後に")
        assertThanksFit(app, when: "押した後（大きい文字）")
    }

    /// 束の下の「ありがとう」「すれちがい帳を開く」の名前が切れていないか（2026-11-14）。字の切れは画面の木に出ないので、
    /// 見えない要素 `pass.viewer.actionsFit`（`PassThanksFitProbe`・`-JPPreviewLayoutProbe YES`）の「名前の要る幅」と、
    /// ボタンの実の幅を比べる。数は `measured passActions` の行に出す
    private func assertThanksFit(_ app: XCUIApplication, when: String) {
        let probe = app.descendants(matching: .any).matching(identifier: "pass.viewer.actionsFit").firstMatch
        guard probe.waitForExistence(timeout: 5) else { return XCTFail("\(when): 寸法の見えない要素が無い") }
        let value = probe.value as? String ?? ""
        let thanks = app.buttons["pass.viewer.thanks"].firstMatch
        let file = app.buttons["pass.viewer.file"].firstMatch
        print("measured passActions \(when) \(value) thanksButton=\(thanks.frame) fileButton=\(file.frame) label=\(thanks.label)")
        var widths: [String: Double] = [:]
        for pair in value.split(separator: " ") {
            let kv = pair.split(separator: "=")
            if kv.count == 2, let v = Double(kv[1]) { widths[String(kv[0])] = v }
        }
        let thankedNow = thanks.label.contains("送りました")
        guard let needThanks = widths[thankedNow ? "thanked" : "thank"], let needFile = widths["file"],
              needThanks > 0, needFile > 0 else { return XCTFail("\(when): 寸法が読めない（\(value)）") }
        XCTAssertLessThanOrEqual(needThanks, thanks.frame.width + 0.5,
                                 "\(when): 「ありがとう」の名前が切れる（要る \(needThanks) > 幅 \(thanks.frame.width)）")
        if file.exists {
            XCTAssertLessThanOrEqual(needFile, file.frame.width + 0.5,
                                     "\(when): 「すれちがい帳を開く」が切れる（要る \(needFile) > 幅 \(file.frame.width)）")
        }
    }

    /// サポーター証（マイページ → 設定 → サポーター証）まで進める。開けたら nil、開けなければ止まった所（札 #531）
    private func openSupporterCard(_ app: XCUIApplication) -> String? {
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return "下の札が出ない" }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 15) else { return "マイページの「編集」が出ない" }
        let gear = app.buttons["設定"].firstMatch
        guard gear.waitForExistence(timeout: 5), gear.isHittable else { return "マイページの「設定」を押せない" }
        gear.tap()
        let row = app.buttons["settings.supporterCard"].firstMatch
        guard row.waitForExistence(timeout: 15) else { return "設定に settings.supporterCard の行が 15 秒出ない" }
        scrollTo(row, in: app)
        guard row.isHittable else { return "settings.supporterCard を押せる所まで送れない" }
        row.tap()
        guard app.buttons["supporter.card"].firstMatch.waitForExistence(timeout: 10) else { return "行を押してもサポーター証（supporter.card）が出ない" }
        return nil
    }

    /// **サポーター証**（既定の文字と、大きい文字）: 見本の利用者がサポーターのときだけ。行が無ければ落とす（札 #531）
    func testCapturesSupporterCard() {
        for (extra, name) in [([String](), "88-サポーター証"), (Self.largeText, "88x-大きい文字（サポーター証）")] {
            let app = XCUIApplication.jp()
            app.launchArguments += ["-legal.consent.version", "0"]
            app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
            app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
            app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
            app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
            app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
            // 札 #531（run 1308: settings.pro=true・settings.nameSide=true・settings.supporterCard=false）: 見本の利用者の
            // 公開プロフィールには `supporter` の欄が無い（`PreviewSession.supporter` の注記）ので、行が出なかった。
            // トランクの会員証の試験と同じく、本人にだけ番号を重ねる（`-JPPreviewSupporter`・Debug のみ）
            app.launchArguments += ["-JPPreviewSupporter", "7"]
            app.launchArguments += extra
            app.launch()
            if let stop = openSupporterCard(app) {
                // 行が出ないときは、プロフィールが読めていたか（`settings.nameSide` はプロフィールがあると出る）を一緒に残す
                return unreached(app, stop, probes: ["settings.pro", "settings.nameSide", "settings.supporterCard"])
            }
            Thread.sleep(forTimeInterval: 2)
            shoot(app, name)
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            shoot(app, name + "（下）")
            app.terminate()
        }
    }

    /// **わたしの乗車券（大きい文字）**: きっぷ（決まった大きさ）の下の「裏を見る」が手がかりの下へ回り、押せるか。
    /// 開けなければ撮らずに抜ける。**出たのに「裏を見る」が 44pt 未満・押せなければ落とす**
    func testCapturesPassOwnCardLargeText() {
        guard let (app, _) = openPassPick(extra: Self.largeText) else { return }
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "85x-大きい文字（自分のカード）")
        let flip = app.buttons["pass.pick.flip"].firstMatch
        XCTAssertTrue(flip.exists, "「裏を見る」が無い")
        XCTAssertGreaterThanOrEqual(flip.frame.height, 44, "「裏を見る」が 44pt 未満")
        // 送るのはきっぷの横の余白から（画面の真ん中はきっぷで、指を置くと回す側が受ける・Mac run 628 で
        // `swipeUp` では一度も送れなかった）
        dragUp(app, until: flip, x: 0.04, from: 0.75, to: 0.45)
        shoot(app, "85y-大きい文字（自分のカード・裏を見る）")
        XCTAssertTrue(flip.isHittable, "大きい文字で「裏を見る」を押せない")
    }

    /// **ストーリーを顔から開く・返信欄の絵文字の列**（2026-10-22・「インスタみたいに」第1弾）。
    ///
    /// 見本の通信（`-JPPreviewLocalBackend`）に `-JPPreviewStories` を足すと、`GET /stories` を端末の中で答える
    /// （公開の新着の作者ごとに1本・自分にも1本。写真は公開の写真をそのまま使う・`PreviewBackend.previewStories`）。
    /// ホームの輪（自分の輪の「＋」）→ 写真の詳細の作者の顔の輪 → 人のページの顔の輪 → 輪を押して開く →
    /// 返信欄に入って入力欄の上の絵文字の列、の順に撮る。**出なければ撮らずに抜ける**
    func testCapturesStoryRingsOnFaces() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewLocalBackend", "YES", "-JPPreviewStories", "YES"]
        // 新着の札を探す目印（`revealNewestFeedTile`・札 #595）
        app.launchArguments += ["-JPPreviewFeedProbe", "YES"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        guard app.tabBars.firstMatch.waitForExistence(timeout: 20) else { return }

        // ホームの輪（自分にストーリーがあっても右下の「＋」）。**輪が出なくても撮る**（どこで止まったかを絵で残す）。
        // 「＋」は読み上げでは輪の操作にしてある（要素として隠す）ので、自分の輪の名前で待つ
        let mine = app.buttons["あなたのストーリー"].firstMatch
        let mineShown = mine.waitForExistence(timeout: 20)
        Thread.sleep(forTimeInterval: 3)
        shoot(app, mineShown ? "60a-ストーリーの輪（自分の＋）" : "60a-ストーリーの輪（自分の輪が出ない）")

        // マイページの顔（見本の利用者はカバーがある。カバーの上の輪のすき間に写真が透けないか）
        let tabs = app.tabBars.firstMatch
        let myPage = tabs.buttons.element(boundBy: 4)
        if myPage.exists {
            myPage.tap()
            let myRing = app.buttons["story.avatar.ring"].firstMatch
            let myShown = myRing.waitForExistence(timeout: 15)
            Thread.sleep(forTimeInterval: 3)
            shoot(app, myShown ? "60f-ストーリーの輪（マイページの顔・カバーの上）" : "60f-ストーリーの輪（マイページの顔に輪が無い）")
            tabs.buttons.element(boundBy: 0).tap()
            Thread.sleep(forTimeInterval: 2)
        }

        // 写真の詳細の作者の顔。**新しく載った写真から開く**（見本のストーリーは新着の作者に付けてある・
        // `PreviewBackend.previewStories`）。札 #595 で「新着」の札は無くなり、新着は1本の並びに混ざる（`revealNewestFeedTile`）
        guard let photo = revealNewestFeedTile(app) else {
            shoot(app, "60b-ストーリーの輪（ホームに写真が出ない）")
            return
        }
        photo.tap()
        let author = app.buttons["photo.author"].firstMatch
        revealAboveComposer(app, author)
        let detailRing = app.buttons["story.avatar.ring"].firstMatch
        let detailShown = detailRing.waitForExistence(timeout: 10)
        Thread.sleep(forTimeInterval: 2)
        shoot(app, detailShown ? "60b-ストーリーの輪（写真の作者の顔）" : "60b-ストーリーの輪（作者の顔に輪が無い）")
        if detailShown {
            XCTAssertGreaterThanOrEqual(detailRing.frame.height, 44, "作者の顔の輪が 44pt 未満")
        }
        guard author.exists, author.isHittable else { return }

        // 人のページの顔
        author.tap()
        Thread.sleep(forTimeInterval: 4)
        // 積んだ下の写真の詳細にも同じ名前の輪が残っているので、**押せる方**を選ぶ
        let rings = app.buttons.matching(identifier: "story.avatar.ring")
        let profileRing = (0..<rings.count).map({ rings.element(boundBy: $0) }).first(where: { $0.isHittable })
        shoot(app, profileRing != nil ? "60c-ストーリーの輪（人のページの顔）" : "60c-ストーリーの輪（人のページの顔に輪が無い）")
        guard let profileRing else { return }

        // 輪を押すとその人のストーリーから開く → 返信欄に入ると入力欄の上に絵文字の列
        profileRing.tap()
        Thread.sleep(forTimeInterval: 3)
        let reply = app.textFields.firstMatch
        let replyShown = reply.waitForExistence(timeout: 15)
        shoot(app, replyShown ? "60d-ストーリー（顔から開いた）" : "60d-ストーリー（顔から開いた・返信欄が無い）")
        guard replyShown, reply.isHittable else { return }
        reply.tap()
        let row = app.descendants(matching: .any)["story.reply.reactions"].firstMatch
        let rowShown = row.waitForExistence(timeout: 10)
        Thread.sleep(forTimeInterval: 1)
        shoot(app, rowShown ? "60e-ストーリーの返信欄（絵文字の列）" : "60e-ストーリーの返信欄（絵文字の列が無い）")
        let heart = app.buttons["いいね"].firstMatch
        if rowShown, heart.exists {
            XCTAssertGreaterThanOrEqual(heart.frame.height, 44, "絵文字の列の的が 44pt 未満")
        }
    }

    // MARK: - SNS の輪（札 #541・2026-11-11）

    /// 見本の通信で起動する（紹介のストーリーつき）に、引数を足して起動する。開けなければ nil
    private func launchSNSPreviewWith(_ extra: [String]) -> XCUIApplication? {
        launchSNSPreview(sharedStory: true, extra: extra)
    }

    /// 見本の通信で起動する（ストーリー・紹介の見本つき）。開けなければ nil
    private func launchSNSPreview(sharedStory: Bool, extra: [String] = []) -> XCUIApplication? {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewLocalBackend", "YES", "-JPPreviewStories", "YES"]
        // 新着の札を探す目印（`revealNewestFeedTile`・札 #595）
        app.launchArguments += ["-JPPreviewFeedProbe", "YES"]
        if sharedStory { app.launchArguments += ["-JPPreviewSharedStory", "YES"] }
        // 入口の案内「写真を押してひとこと」（端末に1回だけ）は撮らない（札の絵に被る）
        app.launchArguments += ["-story.captionHintShown", "YES"]
        app.launchArguments += extra
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        guard app.tabBars.firstMatch.waitForExistence(timeout: 20) else { return nil }
        return app
    }

    /// 新しく載った写真の詳細を開く（見本のストーリーは新着の作者に付けてある・札 #595 で「新着」の札は無くなった）。
    /// 開けなければ false
    private func openFirstLatestPhoto(_ app: XCUIApplication) -> Bool {
        guard let photo = revealNewestFeedTile(app) else { return false }
        photo.tap()
        return true
    }

    /// 新着の札の読み上げから、同じ1枚を見分ける鍵を作る。**末尾の日付を落とす**（上の人の帯の札は「… 12月8日」、
    /// 新着の格子の札は日付なしで、同じ1枚でも読み上げが違う・回 2583 と 2584）
    static func feedTileKey(_ label: String) -> String {
        label.replacingOccurrences(of: #"\s*\d{1,2}月\d{1,2}日$"#, with: "", options: .regularExpression)
    }

    /// 一度戻ったホームで、`key` で始まる札を探して開く（`feedTileKey`）。下へ、だめなら上へ送って探す（上限あり）。
    /// 札は番号ではなく題で選ぶので、帯の数や並びが変わっても同じ1枚を開く。開けなければ false
    private func reopenFeedTile(_ app: XCUIApplication, key: String) -> Bool {
        let tile = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", "feed.photo", key)).firstMatch
        // 2026-12-18 判断（札 #961）: 送りは既にある `dragFeed`、待ちは `pollUntil`（座標の決め打ちと眠りを増やさない）。
        // 下へ（指は上へ）、だめなら上へ（指は下へ）。`dragFeed` は画面の高さの4割までに丸める
        for dy: CGFloat in [-1000, 1000] {
            var pushes = 0
            while !pollUntil(timeout: 3, what: "開き直す札 \(key)", { tile.exists && tile.isHittable }), pushes < Self.shelfPushLimit {
                dragFeed(app, by: dy)
                pushes += 1
            }
            if tile.exists && tile.isHittable { break }
        }
        print("[reopenTile] key=\(key) found=\(tile.exists) label=\(tile.exists ? tile.label : "-")")
        guard tile.exists, tile.isHittable else { return false }
        tile.tap()
        return true
    }

    /// 写真の詳細の部品（作者の行、メッセージ）が、下のコメントの帯より上に全部出るまで送る。`isHittable` は帯の裏でも真を返し、
    /// 押すと帯に当たる（2026-12-11 の回 2384 は入力欄、2026-12-23 の run 51380861758 は「ひとことの候補」に当たった）
    @discardableResult
    private func revealAboveComposer(_ app: XCUIApplication, _ element: XCUIElement) -> Bool {
        guard element.waitForExistence(timeout: 8) else { return false }
        let field = app.descendants(matching: .any)["photo.commentField"].firstMatch
        let suggestions = app.descendants(matching: .any)["photo.commentSuggestions"].firstMatch
        func isClear() -> Bool {
            // 帯はログイン中だけ。候補は、欄が空で他人の写真のときだけ欄の上に出る
            let top = suggestions.exists ? suggestions.frame.minY : (field.exists ? field.frame.minY : app.frame.maxY)
            return element.isHittable && element.frame.maxY < top - 8
        }
        for _ in 0..<4 where !isClear() {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            from.press(forDuration: 0.05, thenDragTo: to)
            waitUntilStill(element)
        }
        let line = "[aboveComposer] \(element.exists ? "\(element.identifier) \(element.frame)" : "-") 候補=\(suggestions.exists ? "\(suggestions.frame)" : "-")"
        print(line)
        return element.exists && isClear()
    }

    /// 画面の中に在って押せるか。シートが動いている途中や画面の外の要素は、押す点が決まらず `isHittable` を読むだけで
    /// 試験が落ちる（2026-12-25 の run 51751206553、2026-12-27 の run 52049269126）。枠が画面の中に入ってから読む
    private func isHittableOnScreen(_ app: XCUIApplication, _ element: XCUIElement) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame
        guard !frame.isEmpty, app.windows.firstMatch.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) else { return false }
        return element.isHittable
    }

    /// 要素が押せるまで短い引きで送る（上限あり）
    private func scrollUntilHittable(_ app: XCUIApplication, _ element: XCUIElement, limit: Int = 8) {
        var pushes = 0
        while element.waitForExistence(timeout: 3), !element.isHittable, pushes < limit {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            from.press(forDuration: 0.05, thenDragTo: to)
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
    }

    /// 投稿画面の欄が、下の主ボタンの帯（主ボタン `submit` の上 12pt から下・`jpBottomBar` の上の余白）より上に
    /// 全部出るまで送る（最大 limit 回）。`isHittable` は帯の裏の欄でも真を返すので、それに頼らない（2026-11-14・回 1304/1317）
    private func scrollAboveSubmitBar(_ app: XCUIApplication, _ element: XCUIElement, submit: XCUIElement,
                                      limit: Int = 8) {
        var pushes = 0
        while element.exists, submit.exists, element.frame.maxY > submit.frame.minY - 12, pushes < limit {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            from.press(forDuration: 0.05, thenDragTo: to)
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        print("[uploadFieldProbe] scrollAboveSubmitBar pushes=\(pushes)")
    }

    /// 投稿画面の欄の数を出す（2026-11-14・回 1304/1317）: 欄・下の主ボタン・欄を持つスクロールの領域・キーボード・窓の枠と、欄の焦点
    private func uploadFieldProbe(_ app: XCUIApplication, _ step: String, _ field: XCUIElement, submit: XCUIElement) {
        func frame(_ e: XCUIElement) -> String { e.exists ? "\(e.frame)" : "none" }
        let scroll = app.scrollViews.containing(.textField, identifier: "upload.title").firstMatch
        let keyboard = app.keyboards.firstMatch
        let focus = field.exists && field.responds(to: NSSelectorFromString("hasKeyboardFocus"))
            ? "\((field.value(forKey: "hasKeyboardFocus") as? Bool) == true)" : "unknown"
        print("[uploadFieldProbe] \(step) field=\(frame(field)) hittable=\(field.exists && field.isHittable)"
              + " focus=\(focus) value=\(field.exists ? "\(field.value ?? "nil")" : "none")"
              + " submit=\(frame(submit)) scroll=\(frame(scroll)) keyboard=\(frame(keyboard))"
              + " window=\(frame(app.windows.firstMatch))")
    }

    /// マイページの自分の写真の詳細を開く（「ストーリーに載せる」は自分の写真だけ・#577）。開けなければ false
    private func openFirstMyPhoto(_ app: XCUIApplication) -> Bool {
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return false }
        tabBar.buttons.element(boundBy: 4).tap()
        let myPhoto = app.buttons["mypage.photo"].firstMatch
        guard myPhoto.waitForExistence(timeout: 20) else { return false }
        scrollUntilHittable(app, myPhoto, limit: 3)
        guard myPhoto.isHittable else { return false }
        myPhoto.tap()
        return true
    }

    /// **写真の「共有」→ 送るシート → ストーリーに載せる**（札 #541 の ①・案の模型 1-C / 1-D）。
    /// 送るシート（63a）と、写真の札が置かれた作る画面（63b）を撮る。投稿はしない。**出なければ撮らずに抜ける**。
    /// 2026-11-12（#577）: ストーリーに載せられるのは自分の写真だけなので、マイページの自分の写真から開く
    func testCapturesSendSheetToStory() {
        guard let app = launchSNSPreview(sharedStory: false), openFirstMyPhoto(app) else { return }
        let share = app.buttons["photo.share"].firstMatch
        scrollUntilHittable(app, share)
        guard share.exists, share.isHittable else {
            shoot(app, "63a-送るシート（共有の印が出ない）")
            return
        }
        share.tap()
        // 🔴 顔の段があるシートでは、行動の丸の道しるべが入れ物の「sendSheet」になる（Mac run 1127 の画面の木・
        // 120d と同じ）。自分の写真はフォロー中の顔が出るので、**名前**で探す（run 1156 で道しるべでは見つからなかった）
        let story = app.buttons.matching(NSPredicate(format: "label == %@", "ストーリーに載せる")).firstMatch
        let shown = story.waitForExistence(timeout: 10)
        Thread.sleep(forTimeInterval: 1)
        XCTContext.runActivity(named: "63a の状態: story=\(shown) storyId=\(app.buttons["sendSheet.story"].firstMatch.exists)"
            + " buttons=\(app.buttons.allElementsBoundByIndex.suffix(10).map { $0.identifier + ":" + $0.label })") { _ in }
        shoot(app, shown ? "63a-送るシート" : "63a-送るシート（ストーリーに載せるが無い）")
        guard shown else { return XCTFail("自分の写真の送るシートに「ストーリーに載せる」が無い") }
        XCTAssertGreaterThanOrEqual(story.frame.height, 44, "「ストーリーに載せる」の的が 44pt 未満")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == %@", "ほかのアプリ")).firstMatch.exists,
                      "「ほかのアプリ」が無い（外への共有の口が消えた）")
        story.tap()
        let canvas = app.descendants(matching: .any)["story.canvas"].firstMatch
        let opened = canvas.waitForExistence(timeout: 30)
        Thread.sleep(forTimeInterval: 3)
        shoot(app, opened ? "63b-ストーリーに載せる（写真の札）" : "63b-ストーリーに載せる（作る画面が開かない）")
        XCTAssertTrue(opened, "「ストーリーに載せる」で作る画面が開かない")
    }

    /// 🔴 **人の写真の送るシートに「ストーリーに載せる」が無い**（2026-11-12 owner の原則・#577）。
    /// 新着の1枚目（人の写真）の「共有」を開き、リンクのコピーと「ほかのアプリ」だけが並ぶのを撮る（63a2）。
    /// 1枚目が自分の写真だった回（作者の横に「フォロー」が無い）は確かめずに抜ける
    func testCapturesSendSheetOthersPhotoHasNoStory() {
        guard let app = launchSNSPreview(sharedStory: false), openFirstLatestPhoto(app) else { return }
        // 人の写真か: 作者の横の「フォロー」「フォロー中」は人の写真にだけ出る（`PhotoDetailRules.showsFollow`）。
        // run 1159: ⋯ を開いて「編集」の有無で見ていた回は、閉じた後も共有の印が押せなかった（frame は画面の中・
        // isHittable=false・送っても動かない）。⋯ を開かずに見る
        // 2026-12-11: 言葉を人の頁と同じ「フォローする」にしたので、道しるべで見る
        let follow = app.buttons["photo.follow"].firstMatch
        guard follow.waitForExistence(timeout: 15) else {
            shoot(app, "63a2-送るシート（新着の1枚目が自分の写真か、フォローが読めない）")
            return
        }
        let share = app.buttons["photo.share"].firstMatch
        scrollUntilHittable(app, share)
        guard share.exists, share.isHittable else {
            XCTContext.runActivity(named: "63a2 の状態（送った後）: share.exists=\(share.exists)"
                + " frame=\(share.exists ? String(describing: share.frame) : "-")"
                + " buttons=\(app.buttons.allElementsBoundByIndex.suffix(12).map { $0.identifier + ":" + $0.label })") { _ in }
            shoot(app, "63a2-送るシート（人の写真・共有の印が出ない）")
            return
        }
        share.tap()
        // 顔の段があると丸の道しるべが入れ物の「sendSheet」になる（run 1127）ので、名前で探す
        func labeled(_ label: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
        }
        let shown = labeled("リンクをコピー").waitForExistence(timeout: 10)
        Thread.sleep(forTimeInterval: 1)
        shoot(app, shown ? "63a2-送るシート（人の写真）" : "63a2-送るシート（人の写真・開かない）")
        guard shown else { return XCTFail("人の写真の「共有」で送るシートが開かない") }
        XCTAssertFalse(labeled("ストーリーに載せる").exists || app.buttons["sendSheet.story"].firstMatch.exists,
                       "人の写真の送るシートに「ストーリーに載せる」が出ている（#577）")
        XCTAssertTrue(labeled("ほかのアプリ").exists, "「ほかのアプリ」（リンクの共有）が消えた")
    }

    /// **コメントに返信**（札 #541 の ②・案の模型 2-B）。見本の通信でコメントを1件書き、「返信」→
    /// 「〇〇さんに返信中」（63c）→ 送ると相手の下に1段下げて並ぶ（63d）。**出なければ撮らずに抜ける**
    func testCapturesCommentReply() {
        guard let app = launchSNSPreview(sharedStory: false), openFirstLatestPhoto(app) else { return }
        let field = app.textFields["photo.commentField"].firstMatch
        let fieldAny = field.exists ? field : app.descendants(matching: .any)["photo.commentField"].firstMatch
        guard fieldAny.waitForExistence(timeout: 15), fieldAny.isHittable else {
            shoot(app, "63c-コメントに返信（欄が無い）")
            return
        }
        fieldAny.tap()
        // 2026-12-17 判断（札 #788）: **焦点が来てから打つ。** 来ないまま打つとキーボードが入りきる前の字が化けて、
        // コメントが並ばず「返信の印が無い」で抜けていた（run 2002・2022）。来なければ撮らずに抜ける（この試験の決まり）
        guard waitForKeyboardFocus(fieldAny) else {
            shoot(app, "63c-コメントに返信（欄に焦点が来ない）")
            return
        }
        fieldAny.typeText("どこから撮りましたか？")
        let send = app.buttons["photo.commentSend"].firstMatch
        guard send.waitForExistence(timeout: 5) else { return }
        send.tap()
        let reply = app.buttons["photo.commentReply"].firstMatch
        scrollUntilHittable(app, reply)
        guard reply.exists, reply.isHittable else {
            shoot(app, "63c-コメントに返信（返信の印が無い）")
            return
        }
        XCTAssertGreaterThanOrEqual(reply.frame.height, 44, "「返信」の的が 44pt 未満")
        reply.tap()
        let replying = app.descendants(matching: .any)["photo.commentReplying"].firstMatch
        let replyingShown = replying.waitForExistence(timeout: 5)
        // 決まった秒数で寝ない: 「返信」の後は欄にキーボードの焦点が戻るのを待つ（絵にキーボードが入るまで）
        _ = waitForKeyboardFocus(fieldAny)
        shoot(app, replyingShown ? "63c-コメントに返信中" : "63c-コメントに返信中（返信中の行が出ない）")
        guard replyingShown else { return XCTFail("「返信」を押しても「〇〇さんに返信中」が出ない") }
        guard waitForKeyboardFocus(fieldAny) else { return shoot(app, "63c-コメントに返信（返信のあと欄に焦点が来ない）") }
        fieldAny.typeText("坂の上からです")
        send.tap()
        // 送った返信が並ぶまで待つ（前は 3 秒寝ていた）
        let posted = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "坂の上からです")).firstMatch
        XCTAssertTrue(posted.waitForExistence(timeout: 15), "送った返信「坂の上からです」が並ばない（打った字が化けた疑い）")
        // キーボードを閉じて並びを見る
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 5)
        shoot(app, "63d-コメントの返信（1段下げて並ぶ）")
        XCTAssertFalse(replying.exists, "送ったのに「返信中」が残っている")
    }

    /// **写真を開いたところの新しいコメント2件と、作者の行の「メッセージ」**（2026-12-11 owner 決定・札 #875 の 5 と 2・#767）。
    /// 見本の通信（`-JPPreviewDM` で新着の作者をフォロー中にする）で人の写真を開き、0件の1行（20p）→ コメントを3件書いて
    /// 説明のすぐ下に新しい2件と「すべて見る」（20q）→ 押すと下のコメントの欄へ（20r）→ 作者の行の「メッセージ」から
    /// 写真の札の入った会話（20s）。**出なければ撮らずに抜ける**（この試験の決まり）
    func testCapturesPhotoDetailCommentPreviewAndMessage() {
        guard let app = launchSNSPreview(sharedStory: false, extra: ["-JPPreviewDM", "YES"]),
              let tile = revealNewestFeedTile(app) else { return }
        // 2026-12-17 判断（札 #963）: 開いた1枚を覚えておき、開き直すときは**同じ1枚**を札の題で探す。
        // 前は「新着の何枚目か」で開き直していて、小さい iPhone（SE）では1回目が上の人の写真（index 0）、
        // 開き直しが新着の別の写真（index 3）になり、書いたコメントの無い別の1枚を開いていた（回 2584）
        let openedKey = Self.feedTileKey(tile.label)
        tile.tap()
        // 待つのは決まった秒数ではなく、出るはずの物（2026-12-11 確かめ役: `Thread.sleep` をやめた）
        let write = app.buttons["photo.commentPreview.write"].firstMatch
        if write.waitForExistence(timeout: 10) {
            shoot(app, "20p-写真の詳細（コメント0件）")
        }
        let field = app.textFields["photo.commentField"].firstMatch
        let fieldAny = field.exists ? field : app.descendants(matching: .any)["photo.commentField"].firstMatch
        guard fieldAny.waitForExistence(timeout: 15), fieldAny.isHittable else {
            shoot(app, "20q-写真の詳細（コメントの欄が無い）")
            return
        }
        let send = app.buttons["photo.commentSend"].firstMatch
        for text in ["朱色がきれい。何時ごろですか？", "来月行くので参考にします", "雨の日もきれいですよ"] {
            fieldAny.tap()
            // 2026-12-17 判断（札 #788 と同じ型）: 焦点が来てから打つ（来ないまま打つと字が化ける）
            guard waitForKeyboardFocus(fieldAny) else { return shoot(app, "20q-写真の詳細（コメントの欄に焦点が来ない）") }
            fieldAny.typeText(text)
            guard send.waitForExistence(timeout: 5) else { return }
            send.tap()
            // 書いたコメントが一覧に出るまで待つ
            let posted = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
            guard posted.waitForExistence(timeout: 10) else { return XCTFail("書いたコメントが出ない: \(text)") }
        }
        // 一度戻って開き直す（開いてすぐ2件が読めること＝押す回数 0 回を撮る）。キーボードを閉じるのに写真の辺りを
        // たたくと、写真が大きく見る画面で開いてしまう（2026-12-11 Mac の回 2355）
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        guard back.waitForExistence(timeout: 5) else { return XCTFail("写真の詳細から戻れない") }
        back.tap()
        guard reopenFeedTile(app, key: openedKey) else {
            shoot(app, "20q-写真の詳細（開き直せない）")
            return XCTFail("戻ったホームに、さっき開いた写真「\(openedKey)」の札が無い（別の写真を開くとコメントが無いので、開き直さない）")
        }
        let rows = app.buttons.matching(identifier: "photo.commentPreview.row")
        let all = app.buttons["photo.commentPreview.all"].firstMatch
        let shown = rows.firstMatch.waitForExistence(timeout: 15)
        scrollUntilHittable(app, all, limit: 3)
        shoot(app, shown ? "20q-写真の詳細（新しいコメント2件）" : "20q-写真の詳細（新しいコメント2件が出ない）")
        guard shown else { return XCTFail("3件書いたのに説明の下に新しいコメントが出ない") }
        XCTAssertEqual(rows.count, 2, "説明の下のコメントが2件でない")
        XCTAssertTrue(all.exists, "3件あるのに「すべて見る」が無い")
        if all.exists, all.isHittable {
            XCTAssertGreaterThanOrEqual(all.frame.height, 44 - 0.01, "「すべて見る」の当たりが 44pt 未満")
            all.tap()
            // 下のコメントの欄の「返信」が押せる位置に来るまで待つ
            if waitUntil(app.buttons["photo.commentReply"].firstMatch, "isHittable == true", timeout: 5) {
                shoot(app, "20r-写真の詳細（すべて見るでコメントの欄へ）")
            }
        }
        let message = app.buttons["photo.message"].firstMatch
        guard revealAboveComposer(app, message) else {
            shoot(app, "20s-写真から持ち主へメッセージ（作者の行に出ない）")
            return
        }
        // 送ったあとの位置が端数だと、44 が 43.99999999999994 と返る（2026-12-24 run 51525156278）
        XCTAssertGreaterThanOrEqual(message.frame.height, 44 - 0.01, "「メッセージ」の当たりが 44pt 未満")
        message.tap()
        let card = app.descendants(matching: .any)["dm.photoDraft"].firstMatch
        let blocked = app.descendants(matching: .any)["dm.photoDraft.blocked"].firstMatch
        let opened = card.waitForExistence(timeout: 15) || blocked.waitForExistence(timeout: 5)
        shoot(app, opened ? (card.exists ? "20s-写真から持ち主へメッセージ（写真の札）"
                                         : "20s-写真から持ち主へメッセージ（承認前で題を文に）")
                          : "20s-写真から持ち主へメッセージ（札が出ない）")
        XCTAssertTrue(opened, "「メッセージ」から開いた会話に写真の札も一言も無い")
    }

    /// 要素が述語を満たすまで待つ（決まった秒数で寝ない）。満たせば true
    private func waitUntil(_ element: XCUIElement, _ format: String, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// **コメントの知らせから、そのコメントへの返信へ**（2026-11-18 案 B4、owner 採用）。見本の通信でコメントを1件書く
    /// （`-JPPreviewCommentNotice` で、お知らせに「写真へのコメント」として本文とコメントの id つきで返る）。ホームへ戻って
    /// ベル → 本文の1行（63g）→ 行を押すと、写真の詳細がそのコメントの位置で「〇〇さんに返信中」とキーボードを出して開く（63h）。
    /// コメントの行が入力欄より上に見えていることを数で確かめる。**写真やお知らせが開けなければ撮らずに抜ける**
    func testCommentNoticeOpensReply() {
        commentNoticeFlow(scrollOnly: false)
    }

    /// 事実取り（2026-11-18・回 1462）: 知らせから来たとき**送るだけ**（返信の欄・キーボードを出さない
    /// `-JPPreviewArrivalScrollOnly`）で、コメントがどこに来るかを測る。回 1462 では返信の欄とキーボードを出した後、
    /// コメントが写真の頭のままの位置（y=736）にあった。送る処理が効いていないのか、キーボードで戻ったのかを分ける。
    /// 測るだけで落とさない
    func testCommentNoticeScrollProbe() {
        commentNoticeFlow(scrollOnly: true)
    }

    private func commentNoticeFlow(scrollOnly: Bool) {
        let extra = ["-JPPreviewCommentNotice", "YES"] + (scrollOnly ? ["-JPPreviewArrivalScrollOnly", "YES"] : [])
        guard let app = launchSNSPreview(sharedStory: false, extra: extra),
              openFirstLatestPhoto(app) else { return }
        let body = "稜線の色がきれいですね"
        let field = app.textFields["photo.commentField"].firstMatch
        let fieldAny = field.exists ? field : app.descendants(matching: .any)["photo.commentField"].firstMatch
        guard fieldAny.waitForExistence(timeout: 15), fieldAny.isHittable else {
            shoot(app, "63g-コメントの知らせ（欄が無い）")
            return
        }
        fieldAny.tap()
        fieldAny.typeText(body)
        let send = app.buttons["photo.commentSend"].firstMatch
        guard send.waitForExistence(timeout: 5) else { return }
        send.tap()
        Thread.sleep(forTimeInterval: 2)
        // ホームへ戻ってベルを開く
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        guard back.waitForExistence(timeout: 5) else { return XCTFail("写真の詳細から戻れない") }
        back.tap()
        let bell = app.buttons["header.notifications"].firstMatch
        guard bell.waitForExistence(timeout: 15), bell.isHittable else { return XCTFail("ホームのベルが押せない") }
        bell.tap()
        // 見た目は「だれが」と「文」の2行（札 #1055 の行11）。行のボタンの読み上げは1文のまま
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "がコメントしました：「\(body)」")).firstMatch
        let rowShown = row.waitForExistence(timeout: 20)
        Thread.sleep(forTimeInterval: 1)
        shoot(app, rowShown ? "63g-コメントの知らせ（本文の1行）" : "63g-コメントの知らせ（本文の行が出ない）")
        guard rowShown else { return XCTFail("お知らせにコメントの本文の1行が出ない") }
        row.tap()
        if scrollOnly {
            let comment = app.staticTexts.matching(NSPredicate(format: "label == %@", body)).firstMatch
            _ = comment.waitForExistence(timeout: 15)
            for wait in [0.5, 1.5, 3.0] {
                Thread.sleep(forTimeInterval: wait)
                let hero = app.buttons["detail.hero"].firstMatch
                XCTContext.runActivity(named: "measured commentNoticeScrollOnly after+\(wait)s"
                    + " comment=\(comment.exists ? String(describing: comment.frame) : "-")"
                    + " hero=\(hero.exists ? String(describing: hero.frame) : "-")"
                    + " keyboard=\(app.keyboards.firstMatch.exists)"
                    + " window=\(app.windows.firstMatch.frame)") { _ in }
            }
            shoot(app, "63h2-コメントの知らせから（送るだけ・事実取り）")
            return
        }
        // 着いたら「〇〇さんに返信中」とキーボード（光らせない）
        let replying = app.descendants(matching: .any)["photo.commentReplying"].firstMatch
        let replyingShown = replying.waitForExistence(timeout: 15)
        let early = app.staticTexts.matching(NSPredicate(format: "label == %@", body)).firstMatch
        XCTContext.runActivity(named: "measured commentNotice early comment=\(early.exists ? String(describing: early.frame) : "-")"
            + " keyboard=\(app.keyboards.firstMatch.exists)") { _ in }
        let keyboardShown = app.keyboards.firstMatch.waitForExistence(timeout: 5)
        Thread.sleep(forTimeInterval: 1.5)
        let comment = app.staticTexts.matching(NSPredicate(format: "label == %@", body)).firstMatch
        let fieldNow = app.descendants(matching: .any)["photo.commentField"].firstMatch
        XCTContext.runActivity(named: "measured commentNotice replying=\(replyingShown) keyboard=\(keyboardShown)"
            + " comment=\(comment.exists ? String(describing: comment.frame) : "-")"
            + " field=\(fieldNow.exists ? String(describing: fieldNow.frame) : "-")"
            + " keyboardFrame=\(app.keyboards.firstMatch.exists ? String(describing: app.keyboards.firstMatch.frame) : "-")"
            + " window=\(app.windows.firstMatch.frame)") { _ in }
        shoot(app, replyingShown ? "63h-コメントの知らせから返信中" : "63h-コメントの知らせから（返信中が出ない）")
        XCTAssertTrue(replyingShown, "知らせから来たのに「〇〇さんに返信中」が出ない")
        XCTAssertTrue(keyboardShown, "知らせから来たのにキーボードが出ない")
        XCTAssertTrue(comment.exists, "知らせのコメントが写真の詳細に無い")
        if comment.exists, fieldNow.exists {
            // 入力欄の帯の上端（「返信中」の行が出ていればその上端）
            let composerTop = replying.exists ? min(replying.frame.minY, fieldNow.frame.minY) : fieldNow.frame.minY
            XCTAssertGreaterThanOrEqual(comment.frame.minY, 0, "コメントが画面の上に外れている")
            XCTAssertLessThanOrEqual(comment.frame.maxY, composerTop,
                                     "コメントが入力欄（キーボードの上）の裏に入っている")
        }
    }

    /// **ストーリーで紹介された写真を見る**（札 #541 の ①・案の模型 1-E）。見本の通信の `-JPPreviewSharedStory` で、
    /// 新着の1人目の2本目のストーリーに紹介の写真を付ける（`PreviewBackend.previewStories`）。作者の顔の輪から開き、
    /// 2本目へ送って「写真を見る」（63e）→ 写真の詳細（63f）を撮る。**出なければ撮らずに抜ける**
    func testCapturesSharedPhotoStory() {
        guard let app = launchSNSPreview(sharedStory: true), openFirstLatestPhoto(app) else { return }
        /// 事実取り（2026-11-14 Mac の回 1246）: どの写真の詳細で、どの輪を押し、ストーリーの何本目が出ていたかを残す
        func note(_ step: String) {
            let author = app.buttons["photo.author"].firstMatch
            let rings = app.buttons.matching(identifier: "story.avatar.ring").allElementsBoundByIndex
                .map { "\($0.label)@\(Int($0.frame.minY))\($0.isHittable ? "" : "(hidden)")" }
            let probe = app.descendants(matching: .any)["story.viewer.probe"].firstMatch
            let line = "[sharedStory] \(step): author=\(author.exists ? author.label : "-") rings=\(rings)"
                + " viewer=\(probe.exists ? ((probe.value as? String) ?? "-") : "-")"
            print(line)
            XCTContext.runActivity(named: line) { _ in }
            let attachment = XCTAttachment(string: line)
            attachment.name = "sharedStory \(step)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        note("1-detail")
        let ring = app.buttons["story.avatar.ring"].firstMatch
        scrollUntilHittable(app, ring, limit: 3)
        guard ring.exists, ring.isHittable else {
            shoot(app, "63e-ストーリー（作者の顔に輪が無い）")
            return
        }
        // 「ひとことの候補」の裏でも押せると返る（run 52056160280 は候補の「行ってみたいです」に当たった）
        guard expect(revealAboveComposer(app, ring), "コメントの帯より上の輪", app) else { return }
        note("2-before-ring (押す輪: \(ring.label))")
        ring.tap()
        Thread.sleep(forTimeInterval: 3)
        note("3-opened")
        let viewPhoto = app.buttons["story.viewer.sharedPhoto"].firstMatch
        // 1本目には付いていない。**叩かずに、2本目へ自分で送られるのを待つ**（写真の秒数は 3〜15・読み込みも待つ）。
        // 2026-11-14 判断（回 1246 が落ち・1249 が通った値から）: 1249 では輪を押してから約6秒で 1本目（preview-story-1・
        // 紹介なし）→ 2本目（preview-story-1b・紹介あり）へ自分で送られた。1246 は押してから8秒たっても2本目が出ず、
        // 約10秒の所で決まった時間のあとに右を叩いていた。叩いた時に2本目へ送られていれば、叩きで2本目を飛ばして
        // 束が閉じる（その後10秒「写真を見る」が出ないのと合う）。決まった時間で叩くのは、この飛ばしと競うのでやめた
        let shown = viewPhoto.waitForExistence(timeout: 25)
        if !shown { note("4-not-advanced") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, shown ? "63e-ストーリー（写真を見る）" : "63e-ストーリー（写真を見るが出ない）")
        if !shown {
            note("5-failed")
            // 失敗した回は画面の木も残す（ログで読めるように、ストーリーと写真の詳細の行だけ）
            let tree = app.debugDescription
            let lines = tree.components(separatedBy: "\n").filter { $0.contains("story") || $0.contains("photo.") }
            print("[sharedStory] tree:\n" + lines.prefix(60).joined(separator: "\n"))
            let attachment = XCTAttachment(string: tree)
            attachment.name = "sharedStory tree"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        guard shown else { return XCTFail("紹介のストーリーに「写真を見る」が出ない") }
        XCTAssertGreaterThanOrEqual(viewPhoto.frame.height, 44, "「写真を見る」の的が 44pt 未満")
        viewPhoto.tap()
        let detail = app.buttons["photo.like"].firstMatch
        let opened = detail.waitForExistence(timeout: 20)
        Thread.sleep(forTimeInterval: 2)
        shoot(app, opened ? "63f-写真を見る（写真の詳細）" : "63f-写真を見る（詳細が開かない）")
        XCTAssertTrue(opened, "「写真を見る」で写真の詳細が開かない")
    }

    /// **ストーリーの曲の札の6つの形**（2026-10-28・owner「押して替える めっちゃいいね！」）。
    ///
    /// `-JPPreviewStorySong YES` で、見本の写真と見本の曲（同梱の画像をジャケットに使う・通信しない）を付けて
    /// ストーリー作成を開く（`PreviewStorySample`・Debug のみ）。曲の札を押すたびに A→F と替わるのを1枚ずつ撮る。
    /// 覚えた形は起動の引数で A に戻す（引数の値が端末の覚えより先に読まれる）。**出なければ撮らずに抜ける**
    func testCapturesStorySongStickerStyles() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewStorySong", "YES", "-story.songSticker.style", "glass"]
        // 入口の案内「写真を押してひとこと」（端末に1回だけ・#404）は撮らない（札の絵に被る）
        app.launchArguments += ["-story.captionHintShown", "YES"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return }
        tabBar.buttons.element(boundBy: 2).tap()
        let toStory = app.buttons["post.choice.story"].firstMatch
        guard toStory.waitForExistence(timeout: 5), toStory.isHittable else { return }
        toStory.tap()
        let sticker = app.descendants(matching: .any)["story.songSticker"].firstMatch
        guard sticker.waitForExistence(timeout: 20) else {
            shoot(app, "62-ストーリーの曲の札（札が出ない）")
            return
        }
        Thread.sleep(forTimeInterval: 2)
        // 🔴 2026-10-30 判断 #406: **作る画面は窓の上の端から始まる**（画面いっぱい・`fullScreenCover`）。
        // シートのカードで出していた間は、上の隙間（時計の帯〜✕ の上）に下の画面（ホーム）が透けた。
        // 写真の枠（`story.canvas`）の上の端が窓の上の端にあり、下の画面のタブの帯が押せないことを見る
        let canvas = app.descendants(matching: .any)["story.canvas"].firstMatch
        if canvas.waitForExistence(timeout: 5) {
            let window = app.windows.firstMatch.frame
            XCTAssertLessThanOrEqual(canvas.frame.minY, window.minY + 1,
                                     "作る画面の写真の枠が窓の上の端から始まっていない（上に下の画面が透ける・#406）: "
                                     + "\(canvas.frame) / \(window)")
            XCTAssertEqual(canvas.frame.width, window.width, accuracy: 1, "作る画面が窓の幅いっぱいでない")
        } else {
            XCTFail("作る画面の写真の枠（story.canvas）が見つからない")
        }
        XCTAssertFalse(tabBar.exists && tabBar.isHittable, "作る画面の下からタブの帯が押せる（下の画面が見えている）")
        let names = ["A ガラスの札", "B 白い札", "C 小さな帯", "D ジャケット大", "E レコード", "F 明朝の題字"]
        for (i, name) in names.enumerated() {
            shoot(app, "62\(["a", "b", "c", "d", "e", "f"][i])-ストーリーの曲の札（\(name)）")
            guard i < names.count - 1, sticker.isHittable else { break }
            sticker.tap()
            Thread.sleep(forTimeInterval: 1.5)
        }
    }

    /// **曲の流し始め**（2026-11-12・設計の案「ストーリーのデザイン 残り」03）: 曲の絵を大きく・30 秒の帯と白い枠・
    /// 下の「この位置にする」。`-JPPreviewStorySong YES` の見本の曲（通信しない）で作る画面を開き、右の「追加」の「曲」の
    /// メニューから「流し始め」を開く。試聴の URL は見本なので、鳴らない回は「流せない」の段で撮れる。
    /// 起動とタブ（端末の都合で出ないことがある）が出なければ撮らずに抜ける。作る画面が開いた後の部品が無ければ XCTSkip
    func testCapturesStorySongStart() throws {
        let app = launchTrunk(["-JPPreviewStorySong", "YES", "-story.captionHintShown", "YES"])
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return }
        tabBar.buttons.element(boundBy: 2).tap()
        let toStory = app.buttons["post.choice.story"].firstMatch
        guard toStory.waitForExistence(timeout: 5), toStory.isHittable else { return }
        toStory.tap()
        // 2026-12-21: 曲は右の「追加」の一覧の行（前の名前つきの札「曲・入れてあります」は案6で無くなり、
        // この試験は前の名前を探して**撮らずに黙って抜けていた**）。
        // 作る画面が開いた後の部品が無いときは **XCTSkip**（結果に「skipped」と残る・札 #531 の「撮らずに黙って緑」を防ぐ）。
        // XCTFail にしないのは、この試験が TestFlight の配信の画面の絵の段でも流れ、落ちると配信が止まるため
        // 見本の曲は開いた後に付く（`Task` で付けて曲の札を置く）。付く前に「追加」を開くと「流し始め」が出ないので、札を待つ
        let songSticker = app.descendants(matching: .any)["story.songSticker"].firstMatch
        guard songSticker.waitForExistence(timeout: 20) else {
            throw XCTSkip("撮れなかった: 見本の曲の札（story.songSticker）が出ない")
        }
        let addRail = app.buttons["story.rail.add"].firstMatch
        guard addRail.waitForExistence(timeout: 10), addRail.isHittable else {
            throw XCTSkip("撮れなかった: 作る画面の右の「追加」の丸が出ない")
        }
        addRail.tap()
        // 「曲」の行は Menu の中の入れ子の Menu。読み上げの名前「曲、追加済み」が届かず、表示の文字（「曲」
        // 「曲, 追加済み」）になることがあるので、頭の「曲」で探す（隣の `StoryPlaceMoveTests.tool()` と同じく名前で）
        let songTool = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "曲")).firstMatch
        guard songTool.waitForExistence(timeout: 5) else {
            throw XCTSkip("撮れなかった: 「追加」の一覧に「曲」の行が無い")
        }
        songTool.tap()
        let startItem = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "流し始め")).firstMatch
        guard startItem.waitForExistence(timeout: 5) else {
            throw XCTSkip("撮れなかった: 曲のメニューに「流し始め」が無い")
        }
        startItem.tap()
        let done = app.buttons["songStart.done"].firstMatch
        guard done.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 3)
        let failed = app.descendants(matching: .any)["songStart.failed"].firstMatch.exists
        shoot(app, failed ? "62g-ストーリーの曲の流し始め（流せない）" : "62g-ストーリーの曲の流し始め")
        XCTAssertGreaterThanOrEqual(done.frame.height, 44, "「この位置にする」の当たりが 44pt 未満")
    }

    /// **ハイライトを作る**（2026-11-12・設計の案 04）: 輪・名前・残したストーリーの 3 列の格子（見本に残したストーリーが
    /// 無ければ空の状態「ストーリーを作る」・読めなければ失敗の状態）を撮る。
    /// 2026-12-02（札 #794・案 A）: マイページのハイライトの列は0件の間は出さないので、1件目はプロフィールの編集の
    /// 「ハイライトを作る」から開く（列があればその「新規」から）。**出なければ撮らずに抜ける**
    func testCapturesHighlightEditor() {
        let app = launchTrunk(["-JPPreviewLocalBackend", "YES", "-JPPreviewStories", "YES"])
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["mypage.edit"].firstMatch.waitForExistence(timeout: 20) else { return }
        var create = app.buttons["ハイライトを作る"].firstMatch
        if !create.waitForExistence(timeout: 3) {
            // 0件: 名前の段の「編集」→「ハイライトを作る」
            app.buttons["mypage.edit"].firstMatch.tap()
            create = app.buttons["profileEdit.highlight"].firstMatch
        }
        var pushes = 0
        while !(create.waitForExistence(timeout: 5) && create.isHittable), pushes < 5 {
            app.swipeUp()
            pushes += 1
        }
        guard create.exists, create.isHittable else { return XCTFail("ハイライトを作る入口が無い（列にも編集にも）") }
        XCTAssertGreaterThanOrEqual(create.frame.height, 44 - 0.5, "「ハイライトを作る」の当たりが 44pt 未満")
        create.tap()
        let ring = app.buttons["highlightEditor.ring"].firstMatch
        guard ring.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 3)
        let empty = app.buttons["highlightEditor.makeStory"].firstMatch.exists
        shoot(app, empty ? "63a-ハイライトを作る（空・ストーリーを作る）" : "63a-ハイライトを作る")
        // 名前の欄の当たり: 欄そのものは字の高さ（run 1093 で 27pt）。44pt の行の、欄より上の所を押しても入れること
        let name = app.textFields["highlightEditor.name"].firstMatch
        if name.exists, name.isHittable {
            let gap = max(0, (44 - name.frame.height) / 2)
            if gap >= 4 {
                name.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: -(gap - 2))).tap()
                XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5),
                              "名前の欄の上（44pt の行の中）を押しても欄に入れない")
            }
        }
    }

    /// **下書きの一覧**（2026-10-29・#400「下書きを複数持つ」・モック 9JzQWmYxF14BmUiZ9yWbe8）: マイページの格子の
    /// 先頭の「下書き」の札 → 3列の格子（投稿・ストーリー・自動の書きかけ・あと n 日・読めない写真の「!」）→
    /// 「選ぶ」で2件 → 行の一覧 → 全部消した空の状態（「元に戻す」）。見本（`-JPPreviewDrafts YES`・端末の中だけ）で
    /// 起動する。出なければ撮らずに抜ける（この試験の決まり）
    func testCapturesDrafts() {
        let app = launchTrunk(["-JPPreviewDrafts", "YES"])
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return }
        tabBar.buttons.element(boundBy: 4).tap()
        let tile = app.buttons["mypage.drafts"].firstMatch
        guard tile.waitForExistence(timeout: 15) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "107a-マイページ（下書きの入口）")
        guard tile.isHittable else { return }
        // 枠の長押し（#408）: 浮く絵は最新の下書き、メニューは 続きから編集／下書きの一覧を開く／この下書きを削除／
        // 最近の下書き。撮ったらメニューの外を押して閉じる（何も選ばない）
        tile.press(forDuration: 1.2)
        let openList = app.buttons["下書きの一覧を開く"].firstMatch
        if openList.waitForExistence(timeout: 5) {
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "107a2-マイページ（下書きの枠を長押し）")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).tap()
            Thread.sleep(forTimeInterval: 1)
        } else {
            shoot(app, "107a2-マイページ（下書きの枠を長押し・メニューが出ない）")
        }
        guard tile.waitForExistence(timeout: 5), tile.isHittable else { return }
        tile.tap()
        let cell = app.buttons["drafts.cell"].firstMatch
        guard cell.waitForExistence(timeout: 10) else { return }
        // 縮図は後ろで読むので少し待つ
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "107b-下書きの一覧（格子）")

        let select = app.buttons["drafts.select"].firstMatch
        guard select.waitForExistence(timeout: 5), select.isHittable else { return }
        select.tap()
        let cells = app.buttons.matching(identifier: "drafts.cell")
        if cells.count > 2 {
            cells.element(boundBy: 1).tap()
            cells.element(boundBy: 2).tap()
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "107c-下書きの一覧（選ぶ）")
        let cancel = app.buttons["drafts.cancel"].firstMatch
        guard cancel.waitForExistence(timeout: 5) else { return }
        // 🔴 上のバーの「キャンセル」「すべて」が切れずに1行で出る（107c で「ャンセ」と切れていた）。
        // 17pt の5字は約 85pt——押し込まれると 44 の丸になる。44pt 以上も確かめる
        let selectAllButton = app.buttons["drafts.selectAll"].firstMatch
        XCTAssertGreaterThanOrEqual(cancel.frame.width, 80, "「キャンセル」が丸に押し込まれて切れている")
        // 高さ: iOS 26 のナビバーの項目は系統が描く丸い札（目で測ると約 44pt・PR #401 run の 107c）で、
        // 読み上げの枠は中の字の高さ（36pt）を返す。押せる範囲は系統が 44pt 以上にする（系統の部品）ので、
        // ここでは字の枠が潰れていない（36pt 以上）ことを見る（2026-10-29 判断）
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 36, "「キャンセル」の字が潰れている")
        if selectAllButton.exists {
            XCTAssertGreaterThanOrEqual(selectAllButton.frame.width, 56, "「すべて」が押し込まれて切れている")
            XCTAssertLessThan(cancel.frame.maxX, selectAllButton.frame.minX)
        }
        cancel.tap()

        let rows = app.buttons["drafts.layout.rows"].firstMatch
        if rows.waitForExistence(timeout: 5), rows.isHittable {
            rows.tap()
            Thread.sleep(forTimeInterval: 2)
            shoot(app, "107d-下書きの一覧（行）")
            // 一番下までずらすと、最後の行が下のタブの帯に隠れずに押せる（下の余白）
            for _ in 0..<3 { app.swipeUp() }
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "107d2-下書きの一覧（行・一番下）")
            let lastRow = app.buttons.matching(identifier: "drafts.row").allElementsBoundByIndex.last
            XCTAssertNotNil(lastRow, "下書きの行がボタンとして見つからない")
            if let lastRow, tabBar.exists {
                XCTAssertLessThanOrEqual(lastRow.frame.maxY, tabBar.frame.minY + 1,
                                         "一番下の行が下のタブの帯に隠れる")
            }
            for _ in 0..<3 { app.swipeDown() }
            // 覚えた表示を格子に戻しておく（次の起動の絵を変えない）
            let grid = app.buttons["drafts.layout.grid"].firstMatch
            if grid.isHittable { grid.tap() }
        }

        // 長押しの詳細と操作（浮く縮図・続きから編集／複製／削除）
        if cell.waitForExistence(timeout: 5), cell.isHittable {
            cell.press(forDuration: 1.2)
            Thread.sleep(forTimeInterval: 1.5)
            shoot(app, "107e-下書きの一覧（長押し）")
            // 閉じる（メニューの外を押す）
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
            Thread.sleep(forTimeInterval: 1)
        }

        // 全部を選んで削除 → 空の状態（「元に戻す」が出ている間）
        guard select.waitForExistence(timeout: 5), select.isHittable else { return }
        select.tap()
        let all = app.navigationBars.buttons["すべて"].firstMatch
        guard all.waitForExistence(timeout: 5) else { return }
        all.tap()
        let delete = app.buttons["drafts.deleteSelected"].firstMatch
        guard delete.waitForExistence(timeout: 5), delete.isHittable else { return }
        delete.tap()
        let confirm = app.alerts.buttons["削除する"].firstMatch
        guard confirm.waitForExistence(timeout: 5) else { return XCTFail("下書きを消す前の確かめ（中央の警告）が出ない") }
        confirm.tap()
        guard app.descendants(matching: .any)["drafts.empty"].firstMatch.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "107f-下書きの一覧（空・元に戻す）")
    }

    /// **投稿の入口の「下書き n」**（2026-11-18 案 B1。前は投稿のシートの「下書き n ›」）: 下書きの見本
    /// （`-JPPreviewDrafts YES`）で起動し、下の「投稿」→ 写真の一覧の上の「下書き」のチップ → 押して下書きの一覧。
    /// 出なければ撮らずに抜ける（この試験の決まり）
    func testCapturesPostSheetDrafts() {
        let app = launchTrunk(["-JPPreviewDrafts", "YES"])
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return }
        tabBar.buttons.element(boundBy: 2).tap()
        let drafts = app.buttons["post.choice.drafts"].firstMatch
        guard drafts.waitForExistence(timeout: 8) else { return }
        Thread.sleep(forTimeInterval: 1.5)
        shoot(app, "40c-投稿の入口（下書きのチップ）")
        guard drafts.isHittable else { return }
        drafts.tap()
        guard app.descendants(matching: .any)["drafts.list"].firstMatch.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "107g-下書きの一覧（投稿の入口のチップから）")
    }

    /// **メッセージ（DM・第1段・札 #505・2026-11-10）**。見本の通信（`-JPPreviewLocalBackend`）に `-JPPreviewDM` を足すと、
    /// `/dm` を端末の中で答える（`PreviewBackend.dmReply`: 受信箱・リクエスト2件・退会した相手・3通を使い切った会話）。
    /// 見出しの吹き出し → 受信箱 → リクエスト → リクエストの会話 → 会話（URL を断られた）→ 3通の上限 → 退会、の順に撮る。
    /// **出なければ撮らずに抜ける**
    func testCapturesDirectMessages() {
        let app = XCUIApplication.jp()
        // 2026-11-12（run 1164）: 会話を下へ払った直後から主スレッドが戻らず、画面の木も取れずに 5 分で落ちた。
        // 止まっている所を取るため、主スレッドの積みを 0.3 秒ごとにファイルへ書かせる（`PerfMainSampler`・Debug のみ）
        let samplePath = Self.mainSamplePath("dm")
        app.launchArguments += ["-JPPreviewPerfProbe", "YES", "-JPMainSampleFile", samplePath]
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewLocalBackend", "YES", "-JPPreviewDM", "YES"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        guard app.tabBars.firstMatch.waitForExistence(timeout: 20) else { return }

        // 見出しの吹き出し（未読の点つき）。帯の寸法も文で残す
        let bubble = app.buttons["header.messages"].firstMatch
        guard bubble.waitForExistence(timeout: 20) else { return }
        Thread.sleep(forTimeInterval: 2)
        shootHeaderBand(app, tab: "86m-メッセージ（見出しの吹き出し）")
        XCTAssertGreaterThanOrEqual(bubble.frame.height, 44, "吹き出しの当たりが 44pt 未満")
        bubble.tap()

        let inbox = app.descendants(matching: .any)["dm.inbox"].firstMatch
        guard inbox.waitForExistence(timeout: 15) else {
            shoot(app, "86m1-メッセージ（受信箱が出ない）")
            return
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "86m1-メッセージ（受信箱）")

        // リクエスト
        let entry = app.buttons["dm.requests.entry"].firstMatch
        if entry.waitForExistence(timeout: 5), entry.isHittable {
            entry.tap()
            if app.descendants(matching: .any)["dm.requests"].firstMatch.waitForExistence(timeout: 10) {
                Thread.sleep(forTimeInterval: 2)
                shoot(app, "86m2-メッセージ（リクエスト）")
                // 札を押す → リクエストの会話（案内の帯）
                // 札の名前の行（顔・名前・@ユーザー名を1つのボタンにまとめてある）
                let name = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "桜の便り")).firstMatch
                if name.waitForExistence(timeout: 5), name.isHittable {
                    name.tap()
                    if app.descendants(matching: .any)["dm.requestBand"].firstMatch.waitForExistence(timeout: 10) {
                        Thread.sleep(forTimeInterval: 2)
                        shoot(app, "86m3-メッセージ（リクエストの会話）")
                        // 2026-11-16（A8）: 帯の「承認」→ 帯が消え、書く欄にキーボード（欄を押させない）
                        let bandAccept = app.buttons["dm.band.accept"].firstMatch
                        if bandAccept.isHittable {
                            bandAccept.tap()
                            checkAcceptedConversation(app, tag: "86m3a-メッセージ（帯で承認したら、そのまま書ける）")
                        }
                    }
                    app.navigationBars.buttons.element(boundBy: 0).tap()
                    Thread.sleep(forTimeInterval: 1)
                }
                // 2026-11-16（A8）: 一覧の「承認」→ そのまま会話を開いて書く欄にキーボード（前は知らせの「メッセージを見る」を押した）
                let listAccept = app.buttons["dm.request.accept"].firstMatch
                if listAccept.waitForExistence(timeout: 5), listAccept.isHittable {
                    listAccept.tap()
                    checkAcceptedConversation(app, tag: "86m3b-メッセージ（一覧で承認したら、そのまま書ける）")
                    app.navigationBars.buttons.element(boundBy: 0).tap()
                    Thread.sleep(forTimeInterval: 1)
                }
            }
            app.navigationBars.buttons.element(boundBy: 0).tap()
            Thread.sleep(forTimeInterval: 1)
        }

        // 会話（ストーリーへの返信から始まった・未読あり）→ URL を送って断られる
        if openThread(app, named: "夕焼けの人") {
            shoot(app, "86m4-メッセージ（会話）")
            let field = app.descendants(matching: .any)["dm.field"].firstMatch
            if field.waitForExistence(timeout: 5), field.isHittable {
                field.tap()
                field.typeText("ここで撮りました https://example.com/spot")
                let send = app.buttons["dm.send"].firstMatch
                if send.isHittable { send.tap() }
                let refusal = app.descendants(matching: .any)["dm.fieldError"].firstMatch
                let shown = refusal.waitForExistence(timeout: 10)
                Thread.sleep(forTimeInterval: 1)
                // 出なかった回も撮る（どこで止まったかを絵で残す）。欄の中身と送信の丸の状態も文で残す
                shoot(app, shown ? "86m5-メッセージ（URLを断られた）" : "86m5-メッセージ（URLの断りが出ない）")
                let state = XCTAttachment(string: [
                    "fieldError: \(shown)",
                    "field.value: \(String(describing: field.value))",
                    "send.enabled: \(send.exists ? String(send.isEnabled) : "無し")",
                    "retry: \(app.buttons["dm.retry"].firstMatch.exists)",
                ].joined(separator: "\n"))
                state.name = "86m5-メッセージ（URLを送ったあとの状態）"
                state.lifetime = .keepAlways
                add(state)
                // 公開リポジトリの回は絵も添付も取り出せない（`スクリーンショットを保存` が無効）。**ログに出る行**で残す
                XCTContext.runActivity(named: "86m5 の状態: " + (state.name ?? "") + " / fieldError=\(shown)"
                    + " / field.value=\(String(describing: field.value))"
                    + " / send.enabled=\(send.exists ? String(send.isEnabled) : "無し")"
                    + " / retry=\(app.buttons["dm.retry"].firstMatch.exists)"
                    + " / probe=\(String(describing: app.descendants(matching: .any)["dm.probe"].firstMatch.value))"
                    + " / staticTexts=\(app.staticTexts.allElementsBoundByIndex.suffix(8).map(\.label))") { _ in }
            }
            app.navigationBars.buttons.element(boundBy: 0).tap()
            Thread.sleep(forTimeInterval: 1)
        }

        // 送信の取り消し（2026-11-12・owner の要望）: 自分の吹き出しを長押し → 「送信を取り消す」→ 跡を残さず消え、文が欄に戻る。
        // 確かめのダイアログは出さない。**出なければ撮らずに抜ける**
        if openThread(app, named: "夕焼けの人") {
            let mineText = "ありがとうございます。伊豆の海沿いです。"
            let bubble = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", mineText)).firstMatch
            // 見本の会話は下（新しい方）まで送られて開く。自分の文の吹き出しは上にあるので、届くまで戻す
            // （run 1121: 吹き出しは在るが押せない位置で、長押しまで行かなかった）
            let thread = app.descendants(matching: .any)["dm.conversation"].firstMatch
            var swipes = 0
            Self.logMainSamples(samplePath, label: "86m5a の払う前")
            while bubble.waitForExistence(timeout: 5), !bubble.isHittable, swipes < 4 {
                thread.swipeDown()
                swipes += 1
                Thread.sleep(forTimeInterval: 0.5)
                // 払ったあとは画面の木を読む前にファイルを読む（主スレッドが忙しいと木の読み取りで止まる）
                Self.logMainSamples(samplePath, label: "86m5a の払い \(swipes) 回目のあと")
            }
            XCTContext.runActivity(named: "86m5a の手前: exists=\(bubble.exists) / hittable=\(bubble.exists && bubble.isHittable) / swipes=\(swipes)") { _ in }
            if bubble.exists, bubble.isHittable {
                bubble.press(forDuration: 1.0)
                let unsend = app.buttons["dm.unsend"].exists ? app.buttons["dm.unsend"].firstMatch
                    : app.buttons.matching(NSPredicate(format: "label == %@", "送信を取り消す")).firstMatch
                if unsend.waitForExistence(timeout: 5) {
                    Thread.sleep(forTimeInterval: 1)
                    shoot(app, "86m5a-メッセージ（長押しの送信を取り消す）")
                    unsend.tap()
                    Thread.sleep(forTimeInterval: 1.5)
                    // 2026-11-16: run 1421 は吹き出しが残り、run 1426 は押したあと 60 秒アプリが待ち状態にならず画面が読めなかった。
                    // 画面を読む前に、主スレッドの積みのファイルを読む（固まっていても読める・推定で直さない）
                    Self.logMainSamples(samplePath, label: "86m5b の取り消しの直後")
                    Self.logStallDetail(samplePath, label: "86m5b の取り消しの直後")
                    Thread.sleep(forTimeInterval: 3)
                    Self.logMainSamples(samplePath, label: "86m5b の取り消しの 3 秒後")
                    Self.logStallDetail(samplePath, label: "86m5b の取り消しの 3 秒後")
                    let field = app.descendants(matching: .any)["dm.field"].firstMatch
                    let gone = !app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", mineText))
                        .allElementsBoundByIndex.contains { $0.frame.minY < field.frame.minY }
                    shoot(app, gone ? "86m5b-メッセージ（取り消した文が欄に戻る）" : "86m5b-メッセージ（取り消した吹き出しが残る）")
                    // 2026-11-16（run 1421 で gone=false・run 1415 では true）: 残った吹き出しの位置・知らせの字・会話の見張りを残す（推定で直さない）
                    let left = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", mineText)).allElementsBoundByIndex
                        .map { "\($0.frame)" }.joined(separator: ";")
                    XCTContext.runActivity(named: "86m5b の状態: gone=\(gone) / field.value=\(String(describing: field.value))"
                        + " / field.frame=\(field.frame) / left=\(left)"
                        + " / probe=\(String(describing: app.descendants(matching: .any)["dm.probe"].firstMatch.value))") { _ in }
                    // 判定のあとの会話の回数（取り消しの結果・読み直しが判定のあとに来ていないか）。staticTexts を並べ直す読み取りは
                    // 画面の木が変わる途中で落ちた（run 1447 の 10334 行）ので外した
                    Self.logStallDetail(samplePath, label: "86m5b の判定のあと")
                    XCTAssertTrue(gone, "取り消した吹き出しが会話に残っている")
                    // 読み直しで取り消した通が戻っていない（画面の外に戻っても気づけるように・run 1430 は readded=1 でも gone=true だった）
                    let probeValue = String(describing: app.descendants(matching: .any)["dm.probe"].firstMatch.value)
                    XCTAssertTrue(probeValue.contains("readded=0"), "読み直しで取り消した通が戻った（\(probeValue)）")
                    XCTAssertTrue(String(describing: field.value).contains(mineText), "取り消した文が入力欄に戻らない")
                }
            }
            app.navigationBars.buttons.element(boundBy: 0).tap()
            Thread.sleep(forTimeInterval: 1)
        }

        // 承認前の3通を使い切った会話（欄は止まり、理由を欄の上に）
        if openThread(app, named: "雪の駅") {
            if app.descendants(matching: .any)["dm.requestNote"].firstMatch.waitForExistence(timeout: 5) {
                shoot(app, "86m6-メッセージ（承認前の3通の上限）")
            }
            app.navigationBars.buttons.element(boundBy: 0).tap()
            Thread.sleep(forTimeInterval: 1)
        }

        // 相手が退会（送信欄の代わりに理由と「会話を削除」）
        if openThread(app, named: "退会したユーザー") {
            if app.buttons["dm.deleted.remove"].firstMatch.waitForExistence(timeout: 5) {
                shoot(app, "86m7-メッセージ（相手が退会）")
            }
        }
    }

    /// 承認した直後の会話（2026-11-16・使い勝手の見直し A8）: 帯が消え、書く欄にキーボード、上に「承認しました」。
    /// 数は文で残す（推定で直さない）
    private func checkAcceptedConversation(_ app: XCUIApplication, tag: String) {
        let keyboard = app.keyboards.firstMatch.waitForExistence(timeout: 8)
        let notice = app.descendants(matching: .any)["dm.acceptedNotice"].firstMatch.exists
        let band = app.descendants(matching: .any)["dm.requestBand"].firstMatch.exists
        let field = app.descendants(matching: .any)["dm.field"].firstMatch
        let focused = (field.value(forKey: "hasKeyboardFocus") as? Bool) ?? false
        let line = "measured dmAccepted \(tag) keyboard=\(keyboard) focused=\(focused) notice=\(notice) band=\(band)"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
        shoot(app, tag)
        XCTAssertTrue(keyboard, "承認したのに書く欄にキーボードが出ない")
        XCTAssertFalse(band, "承認したのにリクエストの帯が残っている")
    }

    // MARK: - 資料「SNS をもっと SNS に」（1.1.83・2026-11-12）

    /// **④ 誰もフォローしていない人のホームの「おすすめの人」**。見本の通信に `-JPPreviewFollowNone` を足すと、
    /// 誰もフォローしていないことにする（`PreviewBackend`）。札 #595 で「フォロー中」の札は無くなり、おすすめの人は
    /// 1本の並びの中（写真のひと回りと季節の段の後ろ）に出る。送って並び（120a）→ 1人をフォローして
    /// 「フォロー中の写真を見る」が出た所（120b）→ 押して並びの頭へ戻った所（120c）を撮る。**出なければ撮らずに抜ける**
    func testCapturesSuggestedPeople() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewLocalBackend", "YES", "-JPPreviewFollowNone", "YES"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        guard app.tabBars.firstMatch.waitForExistence(timeout: 20) else { return }
        _ = app.buttons["feed.photo"].firstMatch.waitForExistence(timeout: 20)
        let follow = app.buttons["home.suggested.follow"].firstMatch
        scrollUntilHittable(app, follow)
        let shown = follow.exists && follow.isHittable
        Thread.sleep(forTimeInterval: 2)
        shoot(app, shown ? "120a-ホーム（誰もフォローしていない・おすすめの人）" : "120a-ホーム（おすすめの人が出ない）")
        guard shown else { return }
        XCTAssertGreaterThanOrEqual(follow.frame.height, 44, "「フォロー」の的が 44pt 未満")
        follow.tap()
        let see = app.buttons["home.suggested.seeFeed"].firstMatch
        scrollUntilHittable(app, see)
        Thread.sleep(forTimeInterval: 1)
        shoot(app, see.exists ? "120b-ホーム（おすすめの人をフォローした）" : "120b-ホーム（フォロー中の写真を見るが出ない）")
        XCTAssertTrue(see.exists, "フォローしても「フォロー中の写真を見る」が出ない")
        guard see.exists, see.isHittable else { return }
        see.tap()
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "120c-ホーム（フォロー中の写真を見る→並びの頭へ）")
    }

    /// **⑤ 撮影スポットを DM で送る**。見本の会話（夕焼けの人）に撮影スポットの頁のリンクの1通を置いてある
    /// （`PreviewBackend.dmReply`）。会話の札（120c）→ 札から撮影スポットの頁 → 右上の「送る」シート（120d）を撮る。
    /// **出なければ撮らずに抜ける**
    func testCapturesSpotSend() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewLocalBackend", "YES", "-JPPreviewDM", "YES"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        guard app.tabBars.firstMatch.waitForExistence(timeout: 20) else { return }
        let bubble = app.buttons["header.messages"].firstMatch
        guard bubble.waitForExistence(timeout: 20) else { return }
        bubble.tap()
        guard app.descendants(matching: .any)["dm.inbox"].firstMatch.waitForExistence(timeout: 15),
              openThread(app, named: "夕焼けの人") else { return }
        let card = app.descendants(matching: .any)["dm.spotCard"].firstMatch
        let cardShown = card.waitForExistence(timeout: 20)
        Thread.sleep(forTimeInterval: 2)
        shoot(app, cardShown ? "120c-メッセージ（撮影スポットの札）" : "120c-メッセージ（撮影スポットの札が出ない）")
        guard cardShown else { return }
        let wish = app.buttons["dm.spotCard.wish"].firstMatch
        if wish.exists { XCTAssertGreaterThanOrEqual(wish.frame.height, 44, "「行きたい場所に入れる」の的が 44pt 未満") }
        let open = app.buttons["dm.spotCard.open"].firstMatch
        guard open.exists, open.isHittable else {
            XCTContext.runActivity(named: "120d: 札の「撮影スポットの頁を開く」が押せない exists=\(open.exists)") { _ in }
            return
        }
        open.tap()
        let share = app.buttons["spot.official.share"].firstMatch
        guard share.waitForExistence(timeout: 15), share.isHittable else { return }
        share.tap()
        let sheet = app.descendants(matching: .any)["sendSheet"].firstMatch
        let sheetShown = sheet.waitForExistence(timeout: 10)
        _ = app.buttons["dm.face"].firstMatch.waitForExistence(timeout: 10)
        Thread.sleep(forTimeInterval: 1)
        shoot(app, sheetShown ? "120d-撮影スポット（送るシート）" : "120d-撮影スポット（送るシートが出ない）")
        XCTAssertTrue(sheetShown, "撮影スポットの右上を押しても送るシートが出ない")
        // 🔴 顔の段があるシートでは、行動の丸の道しるべが入れ物の「sendSheet」になる（Mac run 1127 の画面の木:
        // `Button, identifier: 'sendSheet', label: 'ほかのアプリ'`・`label: 'リンクをコピー'`。顔の段の無い写真のシート（63a）では
        // `sendSheet.otherApps` で見つかる）。丸そのものは出ているので、ここは**名前**で確かめる
        for label in ["リンクをコピー", "ほかのアプリ"] {
            let button = app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
            XCTAssertTrue(button.exists, "送るシートに「\(label)」が無い")
            if button.exists { XCTAssertGreaterThanOrEqual(button.frame.height, 44, "「\(label)」の的が 44pt 未満") }
        }
    }

    /// **会話の「＋」（2026-12-11・札 #875 の 1・案「使いづらい画面の案」1）**。見本の会話（夕焼けの人・承認済み）で、
    /// 欄の左の ＋ を押して下から出るトレイ（自分の写真）を撮り（86m10）、行きたい場所と旅行プランの札も撮る（86m10a・b）。
    /// ＋ の的が 44pt あること、押すとトレイが出て、もう一度押すと閉じることを確かめる。**出なければ撮らずに抜ける**
    func testCapturesDMAttachTray() {
        guard let app = openDMAttachThread(extra: []) else { return }
        let plus = app.buttons["dm.attach"].firstMatch
        guard plus.waitForExistence(timeout: 10) else {
            shoot(app, "86m10-メッセージ（＋が出ない）")
            XCTFail("会話の欄の左に ＋ が無い")
            return
        }
        XCTAssertGreaterThanOrEqual(plus.frame.width, 43.5, "＋ の的が 44pt 未満")
        XCTAssertGreaterThanOrEqual(plus.frame.height, 43.5, "＋ の的が 44pt 未満")
        XCTAssertTrue(plus.isEnabled, "承認済みの会話で ＋ が押せない")
        plus.tap()
        let tray = app.descendants(matching: .any)["dm.attach.tray"].firstMatch
        let trayShown = tray.waitForExistence(timeout: 10)
        Thread.sleep(forTimeInterval: 2)
        shoot(app, trayShown ? "86m10-メッセージ（＋のトレイ・自分の写真）" : "86m10-メッセージ（＋のトレイが出ない）")
        XCTAssertTrue(trayShown, "＋ を押してもトレイが出ない")
        guard trayShown else { return }
        // 開いたあとも最後の通（見本の会話の「雪吊り、見に行かない？」）がトレイの上に見えている（run 2358 では隠れた）
        let last = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "雪吊り")).firstMatch
        XCTAssertTrue(last.exists, "最後の通が見つからない")
        if last.exists {
            print("[dm-attach] last=\(last.frame) tray=\(tray.frame)")
            XCTAssertLessThanOrEqual(last.frame.maxY, tray.frame.minY + 1, "トレイを開くと最後の通がトレイに隠れる")
        }
        for (id, tag) in [("dm.attach.tab.wish", "86m10a-メッセージ（＋のトレイ・行きたい場所）"),
                          ("dm.attach.tab.plan", "86m10b-メッセージ（＋のトレイ・旅行プラン）")] {
            let tab = app.buttons[id].firstMatch
            XCTAssertTrue(tab.exists, "\(id) が無い")
            guard tab.exists, tab.isHittable else { continue }
            tab.tap()
            Thread.sleep(forTimeInterval: 2)
            shoot(app, tag)
        }
        // もう一度押すと閉じる（欄はそのまま使える）
        plus.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(tray.exists, "＋ をもう一度押してもトレイが閉じない")
    }

    /// **会話の旅行プランの札（2026-12-25・札 #877）**。見本の会話（夕焼けの人）に、見られる札と見られなくなった札の2通を
    /// 足して（`-JPPreviewDMTripCards`・`PreviewBackend.dmReply`）、会話の下を撮る（86m11）。見られる札の的が 44pt あることを確かめる。
    /// **出なければ撮らずに抜ける**
    func testCapturesDMTripPlanCards() {
        guard let app = openDMAttachThread(extra: ["-JPPreviewDMTripCards", "YES"]) else { return }
        let live = app.buttons["dm.tripPlanCard.live"].firstMatch
        let gone = app.descendants(matching: .any)["dm.tripPlanCard.gone"].firstMatch
        let liveShown = live.waitForExistence(timeout: 20)
        _ = gone.waitForExistence(timeout: 5)
        shoot(app, liveShown ? "86m11-メッセージ（旅行プランの札）" : "86m11-メッセージ（旅行プランの札が出ない）")
        guard liveShown else { return }
        XCTAssertGreaterThanOrEqual(live.frame.height, 44, "旅行プランの札の的が 44pt 未満")
        XCTAssertTrue(gone.exists, "見られなくなった旅行プランの札が出ない")
    }

    /// **会話の「＋」を「視差効果を減らす」の設定で開く**（2026-12-11・札 #875）。動きが無いときも、次の描画のあとに
    /// 最後の通まで送り、最後の通がトレイの上に見えていることを確かめる（86m10c）。**出なければ撮らずに抜ける**
    func testCapturesDMAttachTrayReducedMotion() {
        guard let app = openDMAttachThread(extra: ["-JPPreviewReduceMotion", "YES"]) else { return }
        let plus = app.buttons["dm.attach"].firstMatch
        guard plus.waitForExistence(timeout: 10) else { return XCTFail("会話の欄の左に ＋ が無い") }
        plus.tap()
        let tray = app.descendants(matching: .any)["dm.attach.tray"].firstMatch
        let trayShown = tray.waitForExistence(timeout: 10)
        Thread.sleep(forTimeInterval: 2)
        shoot(app, trayShown ? "86m10c-メッセージ（＋のトレイ・動きを減らす）" : "86m10c-メッセージ（＋のトレイが出ない・動きを減らす）")
        XCTAssertTrue(trayShown, "動きを減らす設定で ＋ を押してもトレイが出ない")
        guard trayShown else { return }
        let last = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "雪吊り")).firstMatch
        XCTAssertTrue(last.exists, "最後の通が見つからない")
        if last.exists {
            print("[dm-attach-reduced] last=\(last.frame) tray=\(tray.frame)")
            XCTAssertLessThanOrEqual(last.frame.maxY, tray.frame.minY + 1, "動きを減らす設定で開くと最後の通がトレイに隠れる")
        }
    }

    /// **登録したばかりの人の「＋」（2026-12-26）**。行きたい場所が0件のとき、空の画面のボタンから
    /// 47都道府県（86m12）を開き、戻ると書きかけの文と開いたトレイが残っていることを確かめる。旅行プランが0件のときは
    /// 短い説明だけで、作るボタンは出さない（86m13・2026-12-30）
    func testDMAttachEmptyNextSteps() {
        guard let app = openDMAttachThread(extra: ["-JPTripPlanFixture", "YES", "-JPTripPlanFixtureNone", "YES"]) else {
            return XCTFail("見本の会話が開かない")
        }
        let field = app.descendants(matching: .any)["dm.field"].firstMatch
        guard field.waitForExistence(timeout: 10) else { return XCTFail("会話の欄が無い") }
        field.tap()
        guard typeIntoFocusedField(app, "kakikake", log: { print("[dm-empty] \($0)") }) else {
            return XCTFail("欄に打てない")
        }
        let plus = app.buttons["dm.attach"].firstMatch
        plus.tap()
        let tray = app.descendants(matching: .any)["dm.attach.tray"].firstMatch
        XCTAssertTrue(tray.waitForExistence(timeout: 10), "＋ を押してもトレイが出ない")

        // 欄から離れたときの字の直し（予測変換）は数えない。トレイを開いたあとの文と比べる
        let written = field.value as? String ?? ""
        XCTAssertTrue(written.lowercased().hasPrefix("kaki"), "トレイを開くと書きかけの文が消えた: \(written)")

        /// 札を選び、空の画面のボタンを押す
        func open(tab: String, button id: String, shot: String) -> Bool {
            app.buttons[tab].firstMatch.tap()
            let button = app.buttons[id].firstMatch
            guard button.waitForExistence(timeout: 20), waitUntilStill(button, hittable: true) else {
                shoot(app, shot + "（ボタンが出ない）")
                XCTFail("\(id) が出ない、または押せない")
                return false
            }
            XCTAssertGreaterThanOrEqual(button.frame.height, 43.5, "\(id) の的が 44pt 未満")
            shoot(app, shot)
            button.tap()
            return true
        }
        /// 会話に戻った: 書きかけの文とトレイが残っている
        func assertReturned(_ from: String) {
            XCTAssertTrue(pollUntil(timeout: 10, what: "\(from)から会話に戻る") { tray.exists && field.exists },
                          "\(from)から戻ると、トレイか欄が無い")
            XCTAssertEqual(field.value as? String, written, "\(from)から戻ると、書きかけの文が消えている")
        }

        guard open(tab: "dm.attach.tab.wish", button: "dm.attach.findSpots",
                   shot: "86m12-メッセージ（＋の行きたい場所が0件）") else { return }
        let prefectures = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'prefectures.tile.'")).firstMatch
        XCTAssertTrue(prefectures.waitForExistence(timeout: 20), "観光スポットを探す画面が開かない")
        shoot(app, "86m12a-メッセージ（観光スポットを探す）")
        // 会話の上に積んだ県の一覧で「行きたい」を押した知らせが、シートの上に見える（見本の通信は断るので失敗の知らせ）
        prefectures.tap()
        let flag = app.buttons["spotRow.wish"].firstMatch
        XCTAssertTrue(flag.waitForExistence(timeout: 20) && waitUntilStill(flag, hittable: true), "県の一覧に「行きたい」の旗が無い")
        flag.tap()
        let notice = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '行きたい場所に入れ'"))
        XCTAssertTrue(pollUntil(timeout: 10, what: "「行きたい」の知らせ") {
            notice.allElementsBoundByIndex.contains { $0.isHittable }
        }, "「行きたい」を押した知らせがシートの上に出ない")
        shoot(app, "86m12b-メッセージ（「行きたい」の知らせ）")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(prefectures.waitForExistence(timeout: 10), "県の一覧から戻らない")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        assertReturned("観光スポットを探す画面")

        app.buttons["dm.attach.tab.plan"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["dm.attach.emptyPlan"].firstMatch.waitForExistence(timeout: 20),
                      "旅行プランが0件の説明が出ない")
        shoot(app, "86m13-メッセージ（＋の旅行プランが0件）")
        // 会話の画面ごと閉じても（知らせの「見る」で受信箱が閉じるのと同じ）、開き直せば書きかけが戻る
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(waitUntilGone(field), "受信箱へ戻らない")
        XCTAssertTrue(openThread(app, named: "夕焼けの人"), "会話を開き直せない")
        XCTAssertEqual(field.value as? String, written, "会話を閉じて開き直すと、書きかけの文が消えている")
    }

    /// **登録したばかりの人のフォローの一覧（2026-12-26）**。フォロワー0人から QR の画面（88z1・88z2）、
    /// フォロー中0人からホーム（88z3）へ進めることを確かめる
    func testFollowListEmptyNextSteps() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewLocalBackend", "YES", "-JPPreviewFollowNone", "YES"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 25) { agree.tap() }
        guard openMyPage(app, "フォローの一覧が0人") else { return }
        let count = app.buttons.matching(NSPredicate(format: "label CONTAINS 'フォロワー'")).firstMatch
        guard count.waitForExistence(timeout: 10) else { return XCTFail("マイページにフォロワーの数が無い") }
        count.tap()
        let send = app.buttons["followList.sendProfile"].firstMatch
        guard send.waitForExistence(timeout: 29), waitUntilStill(send, hittable: true) else {
            shoot(app, "88z1-フォロワー0人（ボタンが出ない）")
            return XCTFail("フォロワー0人に「プロフィールを送る」が出ない")
        }
        shoot(app, "88z1-フォロワー0人")
        send.tap()
        let qr = app.navigationBars["プロフィールの QR"].firstMatch
        XCTAssertTrue(qr.waitForExistence(timeout: 15), "プロフィールの QR が開かない")
        shoot(app, "88z2-フォロワー0人からプロフィールの QR")
        qr.buttons.element(boundBy: 0).tap()
        guard waitUntilGone(qr) else { return XCTFail("プロフィールの QR が閉じない") }
        app.buttons["followList.tab.following"].firstMatch.tap()
        let browse = app.buttons["followList.browse"].firstMatch
        guard browse.waitForExistence(timeout: 10), waitUntilStill(browse, hittable: true) else {
            return XCTFail("フォロー中0人に「写真を見に行く」が出ない")
        }
        shoot(app, "88z3-フォロー中0人")
        browse.tap()
        XCTAssertTrue(pollUntil(timeout: 15, what: "ホームへ移る") { app.tabBars.buttons.element(boundBy: 0).isSelected },
                      "「写真を見に行く」でホームへ移らない")
    }

    /// 見本の通信で、承認済みの会話（夕焼けの人）を開く。開けなければ nil
    private func openDMAttachThread(extra: [String]) -> XCUIApplication? {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewLocalBackend", "YES", "-JPPreviewDM", "YES"]
        app.launchArguments += extra
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        guard app.tabBars.firstMatch.waitForExistence(timeout: 20) else { return nil }
        let bubble = app.buttons["header.messages"].firstMatch
        guard bubble.waitForExistence(timeout: 20) else { return nil }
        bubble.tap()
        guard app.descendants(matching: .any)["dm.inbox"].firstMatch.waitForExistence(timeout: 15),
              openThread(app, named: "夕焼けの人") else { return nil }
        return app
    }

    /// **① 投稿したら共有カード**。見本の1枚を選んだ投稿画面（`-JPPreviewUploadSample`）で、見本の通信に投稿し、
    /// 上がった直後のカードの画面（120e）を撮る。続けて「ストーリーに載せる」で開く作る画面（120f）を撮る。
    /// **出なければ撮らずに抜ける**
    func testCapturesPostedShareCard() {
        guard let app = postToSharedCard(extraArguments: []) else { return }
        shoot(app, "120e-投稿の完了（共有カード）")
        for id in ["postedCard.story", "postedCard.copyLink", "postedCard.close"] {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.exists, "\(id) が無い")
            if button.exists { XCTAssertGreaterThanOrEqual(button.frame.height, 44, "\(id) の的が 44pt 未満") }
        }
        // 2026-11-14（owner「投稿した後にストーリーに載せるの背景寂しいね」）: 「ストーリーに載せる」で開く作る画面の
        // 写真の札と、その後ろの地（`SharedPhotoStoryBackdrop`）を撮る（120f）。投稿はしない
        let story = app.buttons["postedCard.story"].firstMatch
        guard story.exists, story.isHittable else { return }
        story.tap()
        let canvas = app.descendants(matching: .any)["story.canvas"].firstMatch
        let opened = canvas.waitForExistence(timeout: 30)
        Thread.sleep(forTimeInterval: 3)
        shoot(app, opened ? "120f-投稿の完了からストーリーに載せる" : "120f-投稿の完了からストーリーに載せる（作る画面が開かない）")
        XCTAssertTrue(opened, "投稿の完了の「ストーリーに載せる」で作る画面が開かない")
    }

    /// 投稿の完了のカード（大きい文字 AX5・120e2）。「ストーリーに載せる」「リンクをコピー」が「…」で切れず、
    /// 収まらなければ縦に積む（2026-11-14・板 06「大きい文字」）。**出なければ撮らずに抜ける**
    func testCapturesPostedShareCardLargeText() {
        guard let app = postToSharedCard(extraArguments: ["-UIPreferredContentSizeCategoryName",
                                                          "UICTContentSizeCategoryAccessibilityXXXL"]) else { return }
        let story = app.buttons["postedCard.story"].firstMatch
        let copy = app.buttons["postedCard.copyLink"].firstMatch
        scrollUntilHittable(app, story, limit: 3)
        shoot(app, "120e2-投稿の完了（共有カード・大きい文字）")
        guard story.exists, copy.exists else { return XCTFail("大きい文字で「ストーリーに載せる」か「リンクをコピー」が無い") }
        XCTAssertGreaterThanOrEqual(story.frame.height, 44, "「ストーリーに載せる」の的が 44pt 未満")
        // 横に並べて字が切れるなら縦に積む（2つが同じ行に詰め込まれていない）
        XCTContext.runActivity(named: "120e2 の位置: story=\(story.frame) copy=\(copy.frame)") { _ in }
        XCTAssertGreaterThanOrEqual(copy.frame.minY, story.frame.maxY - 1,
                                    "大きい文字で2つのボタンを横に詰めている（字が「…」で切れる）")
        // 見本の高さが 0 にならず、下端の「閉じる」まで送れる
        let preview = app.descendants(matching: .any)["signatureShare.preview"].firstMatch
        if preview.exists { XCTAssertGreaterThanOrEqual(preview.frame.height, 200, "大きい文字で見本がつぶれている") }
        let close = app.buttons["postedCard.close"].firstMatch
        scrollUntilHittable(app, close, limit: 3)
        XCTAssertTrue(close.isHittable, "大きい文字で「閉じる」に届かない")
    }

    /// 見本の1枚を選んだ投稿画面から見本の通信に投稿し、共有カードの画面（「カードを共有」が押せるまで）を開く。
    /// 出なければ nil（撮らずに抜ける）。カードが出ないのは失敗（`XCTAssertTrue`）
    private func postToSharedCard(extraArguments: [String]) -> XCUIApplication? {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewLocalBackend", "YES", "-JPPreviewUploadSample", "YES"]
        // 閉じた回数に関係なくカードを出す（`CriticalFlowTests.postedCardHabitKey`・同じ模擬機で3回目の投稿から出なくなる道）
        app.launchArguments += ["-\(CriticalFlowTests.postedCardHabitKey)", "0"]
        app.launchArguments += extraArguments
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return nil }
        tabBar.buttons.element(boundBy: 2).tap()
        // 2026-11-18（案 B1）: 下の「投稿」で写真の一覧が開き、見本の1枚（`-JPPreviewUploadSample`）はそのまま欄の段に入る
        // （前の選ぶシートの「写真を投稿」を押す手は無くなった）
        guard app.buttons["upload.thumb.0"].firstMatch.waitForExistence(timeout: 20) else { return nil }
        let title = app.textFields["upload.title"].firstMatch
        scrollUntilHittable(app, title)
        // 2026-11-14 判断（統合 1.1.90・回 1304 → 1317 の数）: 大きい文字（AX5）では題の欄が下の主ボタンの帯の裏にあり
        // （欄 y=948.7〜1007.7・主ボタン y=853〜914・帯の上端 841）、系統は `isHittable` を真と返すので
        // `scrollUntilHittable` は送らず、押した所が帯で欄に焦点が来なかった（「keyboard focus が無い」で落ちた）。
        // 帯より上まで1回送れば（y=554）押せて焦点が来て打てる（アプリは正しく、試験の送り方の誤り）。
        // 枠と焦点は [uploadFieldProbe] で毎回出す
        let submitBar = app.buttons["upload.submit"].firstMatch
        uploadFieldProbe(app, "title.before", title, submit: submitBar)
        scrollAboveSubmitBar(app, title, submit: submitBar)
        uploadFieldProbe(app, "title.scrolled", title, submit: submitBar)
        if title.exists, title.isHittable {
            title.tap()
            uploadFieldProbe(app, "title.tapped", title, submit: submitBar)
            title.typeText("秋の兼六園")
            uploadFieldProbe(app, "title.typed", title, submit: submitBar)
        }
        let place = app.textFields["upload.place"].firstMatch
        scrollUntilHittable(app, place)
        if place.exists, place.isHittable {
            place.tap()
            place.typeText("Kanazawa")
        } else {
            // 札 #616（2026-11-15・run 1368・1369 の数）: 大きい文字では、題に「兼六園」と打つと撮影地の欄と題の間に
            // 「観光スポットに結ぶ」の札（高さ 716pt）が入り、撮影地の欄は画面の上の外（y=-474）へ出る。ここの送りは下へ
            // しか送らないので届かず、**題に焦点を残したまま投稿する**。この道で、直す前のアプリは落ちた（1.1.91・1.1.92
            // とも・`UploadViewModel.photoBinding`）。落ちる道の見張りなので、撮影地を先に打つ形には変えない。
            // 記録: そのときの入力欄の並び（識別子と枠）・撮影スポットに結ぶ札・キーボード
            let fields = app.textFields.allElementsBoundByIndex.prefix(8)
                .map { "\($0.identifier.isEmpty ? "-" : $0.identifier)@\($0.frame)" }
            let autoSpot = app.descendants(matching: .any)["upload.autoSpot"].firstMatch
            print("[uploadFieldProbe] place.missing exists=\(place.exists) fields=\(fields)"
                  + " autoSpot=\(autoSpot.exists ? "\(autoSpot.frame)" : "none")"
                  + " keyboard=\(app.keyboards.firstMatch.exists)")
        }
        let submit = app.buttons["upload.submit"].firstMatch
        scrollUntilHittable(app, submit)
        guard submit.waitForExistence(timeout: 5) else { return nil }
        let enabled = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: submit)],
                                       timeout: 15)
        guard enabled == .completed else { return nil }
        submit.tap()
        // 2026-11-18（案 B2・owner 採用）: 「投稿する」で画面がすぐ閉じ、ホームの自分の輪が満ちていく（裏の係が送る）。
        // 押した直後の絵（送信中の輪・投稿の画面が閉じたか）を撮る。絵の名前は標準と大きい文字で分ける
        let tapped = Date()
        _ = submit.waitForNonExistence(timeout: 10)
        // 上がったら知らせ「投稿しました　カードにする」。押すと共有カード。
        // run 1511 の絵: 120d（閉じた直後）にはもう知らせが出ていたが、120d と記録のあとに知らせを見つけ、
        // もう1枚撮ってから押す間に6秒の知らせが消え、120e はホームのまま（カードも知らせも無い）だった。
        // run 1531（大きい文字）: 押した t=92.12s、閉じたのを見た t=94.52s、120d2 を撮り終えた t=98.57s（絵には知らせが写る）、
        // 知らせを待ち始めた最初の見回り t=99.63s にはもう無かった（撮る4秒で6秒の知らせを使い切る）。
        // **閉じた時点で知らせがもう出ていれば、撮らずにすぐ押す。** まだ送っている間だけ 120d を撮る
        let makeCard = app.buttons["toast.action"].firstMatch
        let closedAt = Date().timeIntervalSince(tapped)
        let upAtClose = makeCard.exists
        if !upAtClose {
            shoot(app, extraArguments.isEmpty ? "120d-投稿（送信中・画面を閉じた後）" : "120d2-投稿（送信中・画面を閉じた後・大きい文字）")
        }
        let found = upAtClose || makeCard.waitForExistence(timeout: 60)
        if found { makeCard.tap() }
        print("[sendingShot] uploadOpen=\(submit.exists) closed=\(String(format: "%.2f", closedAt))"
              + " toastAtClose=\(upAtClose) toast=\(found) tappedAt=\(String(format: "%.2f", Date().timeIntervalSince(tapped)))")
        let header = app.descendants(matching: .any)["postedCard.header"].firstMatch
        let shown = header.waitForExistence(timeout: 60)
        // カードの絵ができるまで待つ（「カードを共有」が押せるようになる）
        let share = app.buttons["signatureShare.share"].firstMatch
        _ = XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: share)],
                             timeout: 20)
        Thread.sleep(forTimeInterval: 1)
        if !shown { shoot(app, "120e-投稿の完了（共有カードが出ない）") }
        XCTAssertTrue(shown, "投稿しても共有カードが出ない")
        return shown ? app : nil
    }

    /// **DM の会話から旅行プランを作る（2026-11-12・資料「SNS をもっと SNS に」2a の段①と段②）**。
    /// 見本の会話「夕焼けの人」には公開の新着の1枚目を送った通がある（撮影地つきなら帯が出る）。
    /// 帯 → 下書き → 日付（休みの組を押す）と、吹き出しの長押しのメニューを撮る。**出なければ撮らずに抜ける**
    func testCapturesDirectMessageTripPlan() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewLocalBackend", "YES", "-JPPreviewDM", "YES"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        guard app.tabBars.firstMatch.waitForExistence(timeout: 20) else { return }
        let bubble = app.buttons["header.messages"].firstMatch
        guard bubble.waitForExistence(timeout: 20) else { return }
        bubble.tap()
        guard app.descendants(matching: .any)["dm.inbox"].firstMatch.waitForExistence(timeout: 15),
              openThread(app, named: "夕焼けの人") else { return }

        // 吹き出しの長押し（段②）: 「旅行プランに入れる」「コピー」
        let said = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "行ってみたい")).firstMatch
        if said.waitForExistence(timeout: 5), said.isHittable {
            said.press(forDuration: 1.0)
            let add = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "旅行プランに入れる")).firstMatch
            if add.waitForExistence(timeout: 5) {
                Thread.sleep(forTimeInterval: 1)
                shoot(app, "86p1-メッセージ（吹き出しの長押し・旅行プランに入れる）")
            }
            // メニューを閉じる（押さずに外を押す）
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
            Thread.sleep(forTimeInterval: 1)
        }

        // 帯（段①）
        let band = app.buttons["dm.tripBand"].firstMatch
        let hasBand = band.waitForExistence(timeout: 15)
        Thread.sleep(forTimeInterval: 1)
        shoot(app, hasBand ? "86p2-メッセージ（旅行プランの帯）" : "86p2-メッセージ（旅行プランの帯が出ない）")
        XCTContext.runActivity(named: "86p2 の状態: band=\(hasBand)"
            + " / label=\(band.exists ? band.label : "無し")"
            + " / photoLive=\(app.buttons["dm.photoCard.live"].firstMatch.exists)") { _ in }
        guard hasBand, band.isHittable else { return }
        XCTAssertGreaterThanOrEqual(band.frame.height, 44, "帯の当たりが 44pt 未満")
        band.tap()
        let next = app.buttons["dmTrip.next"].firstMatch
        guard next.waitForExistence(timeout: 10) else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "86p3-メッセージ（旅行プランの下書き）")
        next.tap()
        let finish = app.buttons["tripCreate.finish"].firstMatch
        guard finish.waitForExistence(timeout: 10) else { return }
        let pair = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tripCreate.holiday.'")).firstMatch
        if pair.waitForExistence(timeout: 5), pair.isHittable {
            XCTAssertGreaterThanOrEqual(pair.frame.height, 44, "休みの組の当たりが 44pt 未満")
            pair.tap()
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "86p4-メッセージ（旅行プランの日付・休みの組）")
    }

    /// 主スレッドの積みを書かせるファイルの道（同じシミュレーターのアプリと試験の両方から見える所）
    /// 積みのファイルの最後の行の body の回数（`measured passSettingsBody …`）。画面の木は読まない
    static func logPassSettingsCounts(_ path: String, label: String) {
        let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        let lines = text.split(separator: "\n").map(String.init)
        let counts = lines.compactMap { $0.components(separatedBy: " body=").dropFirst().first?.split(separator: " ").first }
        let first = counts.first.map(String.init) ?? "-"
        let last = counts.last.map(String.init) ?? "-"
        let line = "measured passSettingsBody \(label) lines=\(lines.count) first=\(first) last=\(last)"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
    }

    static func mainSamplePath(_ name: String) -> String {
        let base = ProcessInfo.processInfo.environment["SIMULATOR_SHARED_RESOURCES_DIRECTORY"] ?? NSTemporaryDirectory()
        let path = (base as NSString).appendingPathComponent("jp-main-samples-\(name).txt")
        try? FileManager.default.removeItem(atPath: path)
        return path
    }

    /// ファイルの積みをログに出す（画面の木は読まない）。主スレッドの返事が遅い行（pending・200ms 以上）の数と、
    /// その行に多く出るこのアプリの段の上位、最後の 4 行
    static func logMainSamples(_ path: String, label: String) {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            XCTContext.runActivity(named: "主スレッドの積み（\(label)）: ファイルが読めない \(path)") { _ in }
            return
        }
        let lines = text.split(separator: "\n").map(String.init)
        let slow = lines.filter { line in
            guard let ping = line.components(separatedBy: "ping=").dropFirst().first?.split(separator: " ").first else { return false }
            return ping == "pending" || (Int(ping) ?? 0) >= 200
        }
        var counts: [String: Int] = [:]
        for line in slow {
            let frames = (line.components(separatedBy: " | ").dropFirst().first ?? "").components(separatedBy: " ; ")
            for frame in Set(frames) where frame.hasPrefix("JourneyPhoto") { counts[frame, default: 0] += 1 }
        }
        let top = counts.sorted { $0.value > $1.value }.prefix(12).map { "\($0.value)x \($0.key)" }
        XCTContext.runActivity(named: "主スレッドの積み（\(label)）: 行 \(lines.count) / 遅い行 \(slow.count)") { _ in }
        for (i, frame) in top.enumerated() {
            XCTContext.runActivity(named: "主スレッドの積み（\(label)）上位 \(i + 1): \(frame)") { _ in }
        }
        for line in lines.suffix(4) {
            XCTContext.runActivity(named: "主スレッドの積み（\(label)）最後: \(String(line.prefix(900)))") { _ in }
        }
    }

    /// 止まりの中身（2026-11-16・統合の枝の run 1439）。主スレッドの返事が遅い行に出る段を、**このアプリの段に限らず**
    /// 多い順に 30 まで（SwiftUI の配置のどこで回っているか）と、遅い行の全文を 2 行（最初と真ん中）。
    /// 会話の画面が書く回数のファイル（`.dm`・`DMStallProbe`）の最後の 6 行も出す。どれも画面の木は読まない
    static func logStallDetail(_ path: String, label: String) {
        let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        let lines = text.split(separator: "\n").map(String.init)
        let slow = lines.filter { line in
            guard let ping = line.components(separatedBy: "ping=").dropFirst().first?.split(separator: " ").first else { return false }
            return ping == "pending" || (Int(ping) ?? 0) >= 200
        }
        var counts: [String: Int] = [:]
        for line in slow {
            let frames = (line.components(separatedBy: " | ").dropFirst().first ?? "").components(separatedBy: " ; ")
            for frame in Set(frames) { counts[String(frame.prefix(160)), default: 0] += 1 }
        }
        for (i, item) in counts.sorted(by: { $0.value > $1.value }).prefix(30).enumerated() {
            print("STALL \(label) 段 \(i + 1): \(item.value)x \(item.key)")
        }
        for line in [slow.first, slow.isEmpty ? nil : slow[slow.count / 2]].compactMap({ $0 }) {
            print("STALL \(label) 全文: \(String(line.prefix(6000)))")
        }
        let dm = ((try? String(contentsOfFile: path + ".dm", encoding: .utf8)) ?? "読めない").split(separator: "\n").suffix(12)
        for line in dm { print("STALL \(label) 会話の回数: \(line)") }
    }

    /// 受信箱の行を名前で開き、会話が出るまで待つ（出なければ false）
    private func openThread(_ app: XCUIApplication, named name: String) -> Bool {
        let row = app.buttons.matching(NSPredicate(format: "identifier == 'dm.thread' AND label CONTAINS %@", name)).firstMatch
        guard row.waitForExistence(timeout: 10) else { return false }
        if !row.isHittable { app.swipeUp() }
        guard row.isHittable else { return false }
        row.tap()
        guard app.descendants(matching: .any)["dm.conversation"].firstMatch.waitForExistence(timeout: 10) else { return false }
        Thread.sleep(forTimeInterval: 2)
        return true
    }

    /// **メッセージを始める（2026-11-10 owner「普通にDMできる機能がいい」）**。見本の通信に `-JPPreviewDM` を足すと、
    /// フォロー中（公開の新着の作者＋見本の会話の相手・`PreviewBackend.dmFollowing`）も端末の中で答える。
    /// 受信箱の鉛筆 → 新しいメッセージ → まだ会話の無い人 → 1通目の前の画面、と
    /// ホームの新着の1枚目 → 作者のページ（フォロー中なので「メッセージ」）→ 会話、の順に撮る。**出なければ撮らずに抜ける**
    func testCapturesDirectMessageStart() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewLocalBackend", "YES", "-JPPreviewDM", "YES"]
        // 新着の札を探す目印（`revealNewestFeedTile`・札 #595）
        app.launchArguments += ["-JPPreviewFeedProbe", "YES"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        guard app.tabBars.firstMatch.waitForExistence(timeout: 20) else { return }

        // 受信箱の鉛筆 → 新しいメッセージ（フォロー中の人の一覧）
        let bubble = app.buttons["header.messages"].firstMatch
        if bubble.waitForExistence(timeout: 20) {
            bubble.tap()
            let open = app.buttons["dm.new.open"].firstMatch
            if open.waitForExistence(timeout: 15) {
                // 鉛筆は上のバーの系統の部品（iOS 26 は見た目 36 で報告し、当たりは系統が広げる・この試験の
                // 「カバーの位置を調整」の「完了」「キャンセル」と同じ）。run 42814992712 で 36.0 と報告された。高さではなく、押せることを確かめる
                XCTAssertTrue(open.isHittable, "鉛筆が押せない")
                open.tap()
                let person = app.buttons["dm.new.person"].firstMatch
                if person.waitForExistence(timeout: 15) {
                    Thread.sleep(forTimeInterval: 2)
                    shoot(app, "86n1-メッセージ（新しいメッセージ）")
                    XCTAssertGreaterThanOrEqual(person.frame.height, 44, "人の行の当たりが 44pt 未満")
                    // 1人目（公開の新着の作者＝まだ会話が無い）→ 空の会話と1通目の前の一言
                    person.tap()
                    let note = app.descendants(matching: .any)["dm.firstNote"].firstMatch
                    let shown = note.waitForExistence(timeout: 15)
                    Thread.sleep(forTimeInterval: 2)
                    shoot(app, shown ? "86n2-メッセージ（1通目の前）" : "86n2-メッセージ（1通目の前の一言が出ない）")
                    XCTContext.runActivity(named: "86n2 の状態: firstNote=\(shown)"
                        + " / newIntro=\(app.descendants(matching: .any)["dm.newIntro"].firstMatch.exists)"
                        + " / field=\(app.descendants(matching: .any)["dm.field"].firstMatch.exists)"
                        + " / staticTexts=\(app.staticTexts.allElementsBoundByIndex.suffix(8).map(\.label))") { _ in }
                    app.navigationBars.buttons.element(boundBy: 0).tap()
                    Thread.sleep(forTimeInterval: 1)
                } else {
                    shoot(app, "86n1-メッセージ（新しいメッセージの一覧が出ない）")
                }
            }
            let close = app.buttons["messages.close"].firstMatch
            if close.waitForExistence(timeout: 5), close.isHittable { close.tap() }
            Thread.sleep(forTimeInterval: 1)
        }

        // ホームの新しく載った写真 → 作者のページ（見本ではフォロー中）→「メッセージ」（札 #595 で「新着」の札は無くなった）
        guard let photo = revealNewestFeedTile(app) else { return }
        photo.tap()
        let author = app.buttons["photo.author"].firstMatch
        revealAboveComposer(app, author)
        guard author.exists, author.isHittable else { return }
        author.tap()
        let message = app.buttons["profile.message"].firstMatch
        let hasButton = message.waitForExistence(timeout: 15)
        Thread.sleep(forTimeInterval: 2)
        shoot(app, hasButton ? "86n3-メッセージ（プロフィールのボタン）" : "86n3-メッセージ（プロフィールにボタンが無い）")
        guard hasButton, message.isHittable else { return }
        // 送ったあとの位置が端数だと、44 が 43.99999999999994 と返る（2026-12-24 run 51525156278）
        XCTAssertGreaterThanOrEqual(message.frame.height, 44 - 0.01, "「メッセージ」の当たりが 44pt 未満")
        XCTAssertEqual(message.frame.width, (app.frame.width - 32 - 8) / 2, accuracy: 2, "「メッセージ」が半分の幅でない")
        message.tap()
        let conversation = app.descendants(matching: .any)["dm.conversation"].firstMatch
        guard conversation.waitForExistence(timeout: 15) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "86n4-メッセージ（プロフィールから開いた会話）")

        // 会話 → 見出し → 相手のプロフィール →「メッセージ」は、同じ会話を積まずに戻る（2026-11-10・確かめ役の指摘）。
        // 積み重ねは「写真 → プロフィール → 会話」のまま: 2回戻ると写真で、会話は残っていない
        let header = app.buttons["dm.header"].firstMatch
        guard header.waitForExistence(timeout: 5), header.isHittable else { return }
        header.tap()
        guard message.waitForExistence(timeout: 15), message.isHittable else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "86n5-メッセージ（会話から開いたプロフィール）")
        message.tap()
        XCTAssertTrue(conversation.waitForExistence(timeout: 10), "会話から開いたプロフィールの「メッセージ」で会話に戻らない")
        Thread.sleep(forTimeInterval: 1)
        goBack(app)
        XCTAssertTrue(message.waitForExistence(timeout: 10), "会話から1つ戻ってもプロフィールでない")
        Thread.sleep(forTimeInterval: 1)
        goBack(app)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(conversation.exists, "会話から開いたプロフィールの「メッセージ」で、同じ会話がもう1枚積まれた")
    }

    /// メッセージの見本（`-JPPreviewLocalBackend` と `-JPPreviewDM`）で起動し、規約に同意してタブが出るまで待つ。
    /// 出なければ nil（撮らずに抜ける）。`extra` は足す起動の引数（グループの見本など）
    private func launchDMPreview(_ extra: [String] = [], stallsNamed name: String? = nil) -> XCUIApplication? {
        let app = XCUIApplication.jp()
        if let name { logMainStalls(app, name) }
        app.launchArguments += extra
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewLocalBackend", "YES", "-JPPreviewDM", "YES"]
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: 30) { agree.tap() }
        return app.tabBars.firstMatch.waitForExistence(timeout: 20) ? app : nil
    }

    /// **顔写真の無い人の顔は名前の頭文字**（2026-12-01 owner「推奨でお願い」・案の頁「顔写真が無い人の顔」の案A）。
    /// メッセージの見本の相手は本番にいない人なので、顔の画像は「無い」（404）＝みんな顔写真の無い人。
    /// 受信箱（顔 52）→ 鉛筆 → 新しいメッセージ（フォロー中の人の一覧）の順に撮る。**出なければ撮らずに抜ける**
    func testCapturesFaceInitials() {
        guard let app = launchDMPreview() else { return }
        let bubble = app.buttons["header.messages"].firstMatch
        guard bubble.waitForExistence(timeout: 20) else { return }
        bubble.tap()
        guard app.buttons["dm.thread"].firstMatch.waitForExistence(timeout: 20) else {
            shoot(app, "86h1-顔写真の無い人の顔（受信箱が出ない）")
            return
        }
        // 顔の画像が「無い」と返るのを待つ（読み込み中は地の色だけ）
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "86h1-顔写真の無い人の顔（受信箱）")
        let open = app.buttons["dm.new.open"].firstMatch
        guard open.waitForExistence(timeout: 10), open.isHittable else { return }
        open.tap()
        guard app.buttons["dm.new.person"].firstMatch.waitForExistence(timeout: 15) else {
            shoot(app, "86h2-顔写真の無い人の顔（新しいメッセージが出ない）")
            return
        }
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "86h2-顔写真の無い人の顔（新しいメッセージ）")
    }

    /// **顔写真の無い人の頭文字の地**（2026-12-01 確かめ役の指摘: 地を塗らない画面で白い字だけが浮いていた）。
    /// 見本の通信の `-JPPreviewFaceSamples` で、見た人とユーザー検索に本番にいない人（顔は「無い」＝頭文字）を3人返す。
    /// マイページの自分のストーリー → 見出し（86h3）→「見た人」（86h4）、探す → 名前で探す（86h5）。**出なければ撮らずに抜ける**
    func testCapturesFaceInitialGrounds() {
        let app = launchProfileLooks(["-JPPreviewLocalBackend", "YES", "-JPPreviewStories", "YES", "-JPPreviewFeedProbe", "YES",
                                      "-JPPreviewFaceSamples", "YES", "-story.captionHintShown", "YES"])
        defer { app.terminate() }
        if openMyPage(app, "顔の地") {
            let ring = app.buttons["story.avatar.ring"].firstMatch
            if ring.waitForExistence(timeout: 15), ring.isHittable {
                ring.tap()
                Thread.sleep(forTimeInterval: 2)
                shoot(app, "86h3-顔写真の無い人の顔（自分のストーリーの見出し）")
                let insights = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "見た人")).firstMatch
                if insights.waitForExistence(timeout: 10), insights.isHittable {
                    insights.tap()
                    Thread.sleep(forTimeInterval: 3)
                    shoot(app, "86h4-顔写真の無い人の顔（ストーリーの見た人）")
                } else {
                    shoot(app, "86h4-顔写真の無い人の顔（見た人が出ない）")
                }
            }
        }
        app.terminate()

        let search = launchProfileLooks(["-JPPreviewLocalBackend", "YES", "-JPPreviewFaceSamples", "YES", "-JPOnDeviceAI", "off"])
        defer { search.terminate() }
        let tabBar = search.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 1 else { return }
        tabBar.buttons.element(boundBy: 1).tap()
        let field = search.textFields["search.field"].firstMatch
        guard field.waitForExistence(timeout: 20) else { return }
        field.tap()
        guard waitForKeyboardFocus(field) else { return }
        field.typeText("みなと\n")
        let found = search.staticTexts["みなと"].firstMatch.waitForExistence(timeout: 15)
        Thread.sleep(forTimeInterval: 3)
        shoot(search, found ? "86h5-顔写真の無い人の顔（ユーザー検索）" : "86h5-顔写真の無い人の顔（ユーザー検索の人が出ない）")
    }

    /// **受信箱の行から会話を消す・見られないアカウントの頁**（2026-11-30・動きの細かい直し）。
    /// 受信箱の1対1の行を左へ払う →「削除」→ 確かめ（会話の「…」と同じ文）→ キャンセル。
    /// 続けて会話 → 見出し → 相手の頁（見本の相手は本番にいない人なので `/profile/{id}` が 404）→「このアカウントは見られません」。
    /// **出なければ撮らずに抜ける**
    func testCapturesDMInboxDeleteAndMissingProfile() {
        guard let app = launchDMPreview() else { return }
        let bubble = app.buttons["header.messages"].firstMatch
        guard bubble.waitForExistence(timeout: 20) else { return }
        bubble.tap()
        let row = app.buttons["dm.thread"].firstMatch
        guard row.waitForExistence(timeout: 20) else {
            shoot(app, "86m9-メッセージ（受信箱に行が出ない）")
            return
        }
        Thread.sleep(forTimeInterval: 2)
        row.swipeLeft()
        let byId = app.buttons["dm.thread.swipeDelete"].firstMatch
        let swipeDelete = byId.waitForExistence(timeout: 3) ? byId : app.buttons["削除"].firstMatch
        guard swipeDelete.waitForExistence(timeout: 5) else {
            shoot(app, "86m9-メッセージ（行を払っても削除が出ない）")
            return
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "86m9-メッセージ（受信箱の行を払って削除）")
        swipeDelete.tap()
        let confirm = app.alerts.firstMatch
        guard confirm.waitForExistence(timeout: 5) else {
            shoot(app, "86m9a-メッセージ（削除の確かめが出ない）")
            return
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "86m9a-メッセージ（会話を削除する前の確かめ）")
        XCTAssertTrue(confirm.buttons["削除する"].exists, "確かめのボタンが「削除する」でない")
        confirm.buttons["キャンセル"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "キャンセルしたのに行が消えた")

        // 会話 → 見出し → 相手の頁（払った行が開いたままなら、1回目の押しは閉じるだけ）
        let conversation = app.descendants(matching: .any)["dm.conversation"].firstMatch
        for _ in 0..<2 where !conversation.exists {
            if row.isHittable { row.tap() }
            _ = conversation.waitForExistence(timeout: 5)
        }
        let header = app.buttons["dm.header"].firstMatch
        guard conversation.exists, header.waitForExistence(timeout: 10), header.isHittable else { return }
        header.tap()
        let missing = app.descendants(matching: .any)["profile.missing"].firstMatch
        guard missing.waitForExistence(timeout: 20) else {
            shoot(app, "86p-プロフィール（見られないアカウントの頁が出ない）")
            return
        }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "86p-プロフィール（見られないアカウント）")
        XCTAssertFalse(app.buttons["もう一度"].exists, "見られないアカウントに「もう一度」を出している")
        XCTAssertTrue(app.buttons["profile.missing.back"].exists, "戻る一手が無い")
    }

    /// **グループの DM（2026-11-20・札 #582・案「グループチャットを簡単に」の推奨 C）**。見本の通信に `-JPPreviewGroups` を足すと、
    /// `/groups` も端末の中で答える（`PreviewBackend.groupReply`: 名前の無いグループ1つ・招待1つ）。
    /// 受信箱（時刻の順に混ざる・重ねた顔）→ 新しいメッセージで2人選ぶ → 作った直後の空の会話 → 会話 → 詳しい画面 →
    /// リクエストの招待 → 招待の札、の順に撮る。模型と突き合わせるための絵（**出なければ撮らずに抜ける**）
    func testCapturesGroupDM() {
        guard let app = launchDMPreview(["-JPPreviewGroups", "YES"]) else { return }
        let bubble = app.buttons["header.messages"].firstMatch
        guard bubble.waitForExistence(timeout: 20) else { return }
        bubble.tap()
        let group = app.buttons["dm.group"].firstMatch
        guard group.waitForExistence(timeout: 20) else {
            shoot(app, "86g1-グループ（受信箱にグループが出ない）")
            return
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "86g1-グループ（受信箱）")

        // 新しいメッセージで2人選ぶ（印・選んだ人の札・主ボタン「グループで話す」）
        let open = app.buttons["dm.new.open"].firstMatch
        if open.waitForExistence(timeout: 10) {
            open.tap()
            let people = app.buttons.matching(identifier: "dm.new.person")
            if people.firstMatch.waitForExistence(timeout: 15), people.count >= 2 {
                people.element(boundBy: 0).tap()
                people.element(boundBy: 1).tap()
                Thread.sleep(forTimeInterval: 1)
                shoot(app, "86g2-グループ（新しいメッセージで2人選んだ）")
                let go = app.buttons["group.pick.go"].firstMatch
                if go.isHittable {
                    XCTAssertGreaterThanOrEqual(go.frame.height, 44, "主ボタンの当たりが 44pt 未満")
                    go.tap()
                    if app.buttons["group.starter"].firstMatch.waitForExistence(timeout: 15) {
                        Thread.sleep(forTimeInterval: 2)
                        shoot(app, "86g3-グループ（作った直後の空の会話）")
                    }
                    goBack(app)
                    Thread.sleep(forTimeInterval: 1)
                }
            }
        }

        // はじめから在るグループの会話（名前と顔・続けて送った通・時刻）→ 詳しい画面
        if group.waitForExistence(timeout: 10) {
            // 作ったグループが上に来るので、はじめから在るグループ（名前の無い・未読あり）を名前で探す
            // 作ったグループも同じ2人の名前なので、名前ではなく最後の1通（見本の「兼六園は外せない」）で探す
            let seeded = app.buttons.matching(identifier: "dm.group").matching(NSPredicate(format: "label CONTAINS %@", "兼六園")).firstMatch
            guard seeded.waitForExistence(timeout: 10) else {
                shoot(app, "86g4-グループ（はじめから在るグループが出ない）")
                return
            }
            seeded.tap()
            if app.descendants(matching: .any)["group.conversation"].firstMatch.waitForExistence(timeout: 15) {
                Thread.sleep(forTimeInterval: 2)
                // 観光スポットのリンクの1通は札で出る（2026-12-28 札 #1108）
                let wish = app.buttons["dm.spotCard.wish"].firstMatch
                // 索引を読めない回は、同じ枠に届いたリンクが出る（`dm.spotCard.link`）
                XCTAssertTrue(wish.waitForExistence(timeout: 15) || app.descendants(matching: .any)["dm.spotCard.link"].firstMatch.exists,
                              "グループの会話に観光スポットの札が出ない")
                if wish.exists { XCTAssertGreaterThanOrEqual(wish.frame.height, 44, "「行きたい場所に入れる」の的が 44pt 未満") }
                shoot(app, "86g4-グループ（会話）")
                let info = app.buttons["group.info"].firstMatch
                if info.waitForExistence(timeout: 5) {
                    info.tap()
                    if app.descendants(matching: .any)["group.detail"].firstMatch.waitForExistence(timeout: 10) {
                        Thread.sleep(forTimeInterval: 2)
                        shoot(app, "86g5-グループ（詳しい画面）")
                    }
                    goBack(app)
                    Thread.sleep(forTimeInterval: 1)
                }
                goBack(app)
                Thread.sleep(forTimeInterval: 1)
            }
        }

        // リクエスト → グループの招待 → 招待の札（参加するまで話は見えない）
        let entry = app.buttons["dm.requests.entry"].firstMatch
        if entry.waitForExistence(timeout: 5), entry.isHittable {
            entry.tap()
            let invite = app.buttons["dm.groupInvite"].firstMatch
            if invite.waitForExistence(timeout: 10) {
                Thread.sleep(forTimeInterval: 1)
                shoot(app, "86g6-グループ（リクエストの招待）")
                invite.tap()
                if app.buttons["group.invite.join"].firstMatch.waitForExistence(timeout: 10) {
                    Thread.sleep(forTimeInterval: 1)
                    shoot(app, "86g7-グループ（招待の札）")
                    XCTAssertGreaterThanOrEqual(app.buttons["group.invite.join"].firstMatch.frame.height, 44, "「参加する」の当たりが 44pt 未満")
                }
            }
        }
    }

    /// **グループの写真（共同アルバム・2026-12-11・札 #875 の 6）**。はじめから在るグループの会話の上の「会話 | 写真」の
    /// 「写真」を押す → 初めて開いたので作って結ぶ（見本の通信は公開の一覧の写真を入れる）→ 3 列の格子と「写真を足す」。
    /// 押す回数は「グループ、写真、写真を足す」の 3 回（今は 7 回）。足す画面（行き先のアルバムが決まっている）まで撮る
    func testCapturesGroupAlbum() {
        guard let app = launchDMPreview(["-JPPreviewGroups", "YES"]) else { return }
        let bubble = app.buttons["header.messages"].firstMatch
        guard bubble.waitForExistence(timeout: 20) else { return }
        bubble.tap()
        let seeded = app.buttons.matching(identifier: "dm.group").matching(NSPredicate(format: "label CONTAINS %@", "兼六園")).firstMatch
        guard expect(seeded.waitForExistence(timeout: 20), "はじめから在るグループ", app) else { return }
        seeded.tap()
        let photosTab = app.buttons["group.tab.photos"].firstMatch
        guard expect(photosTab.waitForExistence(timeout: 15), "「会話 | 写真」の写真の札", app) else { return }
        XCTAssertTrue(app.buttons["group.tab.chat"].firstMatch.exists, "会話の札が無い")
        XCTAssertGreaterThanOrEqual(photosTab.frame.height, 44, "写真の札の当たりが 44pt 未満")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "86g8-グループ（会話 | 写真の札）")
        photosTab.tap()
        let grid = app.descendants(matching: .any)["group.photos.grid"].firstMatch
        guard expect(grid.waitForExistence(timeout: 20), "グループの写真の格子", app) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "86g9-グループ（写真）")
        let add = app.buttons["group.photos.add"].firstMatch
        guard expect(add.waitForExistence(timeout: 5), "「写真を足す」", app) else { return }
        XCTAssertGreaterThanOrEqual(add.frame.height, 44, "「写真を足す」の当たりが 44pt 未満")
        add.tap()
        Thread.sleep(forTimeInterval: 3)
        shoot(app, "86g10-グループ（写真を足す）")
    }

    /// **自分のアルバムの中を見る**（2026-12-27・札 #1099）。メニュー → 共同アルバム → 招待リンクの無いアルバムの行 →
    /// 組み絵と4列の格子と「写真を足す」。写真の無いアルバムは空の状態。写真を押すと詳細が開く
    func testCapturesOwnAlbum() {
        guard let app = launchDMPreview(["-JPPreviewGroups", "YES"]) else { return XCTFail("見本の通信で起動しない") }
        let menu = app.buttons["header.menu"].firstMatch
        guard expect(menu.waitForExistence(timeout: 20), "見出しのメニュー", app) else { return }
        menu.tap()
        let albums = app.buttons["menu.albums"].firstMatch
        guard expect(albums.waitForExistence(timeout: 10), "メニューの共同アルバム", app) else { return }
        scrollTo(albums, in: app)
        albums.tap()
        let rows = app.buttons.matching(identifier: "albums.own.open")
        guard expect(rows.firstMatch.waitForExistence(timeout: 20), "作ったアルバムの行", app) else { return }
        XCTAssertGreaterThanOrEqual(rows.firstMatch.frame.height, 43.9, "行の当たりが 44pt 未満")
        shoot(app, "87a1-共同アルバム（作ったアルバムの行）")
        rows.element(boundBy: 0).tap()
        let photo = app.buttons["album.photo"].firstMatch
        guard expect(photo.waitForExistence(timeout: 20), "アルバムの写真の格子", app) else { return }
        waitUntilStill(photo)
        pollUntil(what: "アルバムの絵") { app.activityIndicators.count == 0 }
        shoot(app, "87a2-自分のアルバム（写真）")
        XCTAssertFalse(app.staticTexts["共同アルバムに招待されています"].exists, "自分のアルバムで招待と言っている")
        XCTAssertTrue(app.buttons["album.own.add"].firstMatch.exists, "「写真を足す」が無い")
        scrollTo(photo, in: app)
        photo.tap()
        XCTAssertTrue(photo.waitForNonExistence(timeout: 10), "写真の詳細が開かない")
        app.navigationBars.buttons.firstMatch.tap()
        guard expect(photo.waitForExistence(timeout: 10), "詳細から戻ったアルバム", app) else { return }
        app.navigationBars.buttons.firstMatch.tap()
        guard expect(rows.element(boundBy: 1).waitForExistence(timeout: 10), "写真の無いアルバムの行", app) else { return }
        rows.element(boundBy: 1).tap()
        let empty = app.staticTexts["まだ写真がありません"].firstMatch
        guard expect(empty.waitForExistence(timeout: 15), "空の状態", app) else { return }
        waitUntilStill(empty)
        shoot(app, "87a3-自分のアルバム（空）")
    }

    /// **旅の写真を、グループに持ち寄る**（2026-12-22・板 Tz1New・`GroupPhotoShare`）。見本の旅（`-JPPreviewDevelop`・同じ絵が続く
    /// 20枚）のうち、仲間が写真を足した1日目と2日目の18枚を、格子の上の札で差し出す → 「選んで足す」→ 見直し →
    /// 「N枚を載せる」→ 写真の並んだ投稿の画面 → やめて戻る → × で札が消え、「写真」を開き直しても出ない
    func testCapturesGroupPhotoShare() {
        guard let app = launchDMPreview(["-JPPreviewGroups", "YES", "-JPPreviewDevelop", "YES", "-JPPreviewDevelopSimilar", "YES"],
                                        stallsNamed: "groupShare") else {
            return XCTFail("見本の通信で起動しない")
        }
        let bubble = app.buttons["header.messages"].firstMatch
        guard expect(bubble.waitForExistence(timeout: 20), "見出しの吹き出し", app) else { return }
        bubble.tap()
        let seeded = app.buttons.matching(identifier: "dm.group").matching(NSPredicate(format: "label CONTAINS %@", "兼六園")).firstMatch
        guard expect(seeded.waitForExistence(timeout: 20), "はじめから在るグループ", app) else { return }
        seeded.tap()
        let photosTab = app.buttons["group.tab.photos"].firstMatch
        guard expect(photosTab.waitForExistence(timeout: 15), "「会話 | 写真」の写真の札", app) else { return }
        photosTab.tap()

        let choose = app.buttons["group.share.choose"].firstMatch
        guard expect(choose.waitForExistence(timeout: 20), "「選んで足す」の札", app) else { return }
        waitUntilStill(choose)
        let line = app.staticTexts["group.share.line"].firstMatch
        XCTAssertTrue(line.label.contains("18枚"), "同じ日の写真の数が違う（\(line.label)）")
        XCTAssertGreaterThanOrEqual(choose.frame.height, 43.9, "「選んで足す」が 44pt 未満")
        let close = app.buttons["group.share.close"].firstMatch
        XCTAssertGreaterThanOrEqual(close.frame.height, 43.9, "札の × が 44pt 未満")
        XCTAssertTrue(app.buttons["group.photos.add"].firstMatch.exists, "「写真を足す」が無い")
        shoot(app, "86g11-グループ（同じ日に撮ったあなたの写真）")

        choose.tap()
        let post = app.buttons["tripDraft.post"].firstMatch
        guard expect(post.waitForExistence(timeout: 15), "場所ごとの見直し", app) else { return }
        waitUntilStill(post)
        shoot(app, "86g12-グループ（足す写真の見直し）")
        post.tap()
        guard expect(app.buttons["upload.thumb.0"].firstMatch.waitForExistence(timeout: 25), "写真の並んだ投稿の画面", app) else { return }
        waitUntilStill(app.buttons["upload.thumb.0"].firstMatch)
        shoot(app, "86g13-グループ（足す写真の投稿の画面）")
        XCTAssertTrue(app.buttons["upload.thumb.1"].firstMatch.exists, "選んだ写真が並んでいない")
        app.buttons["キャンセル"].firstMatch.tap()
        let stop = app.buttons["投稿をやめる"].firstMatch
        guard expect(stop.waitForExistence(timeout: 5), "投稿をやめる確かめ", app) else { return }
        stop.tap()

        // 投稿しなかったので札は残る。× で閉じたら、開き直しても出ない
        guard expect(waitForPredicate(close, "isHittable == true", timeout: 15), "戻ったあとの札", app) else { return }
        close.tap()
        XCTAssertTrue(waitUntilGone(choose, timeout: 5), "× で札が消えない")
        let grid = app.descendants(matching: .any)["group.photos.grid"].firstMatch
        XCTAssertTrue(grid.waitForExistence(timeout: 5), "札を閉じたら格子も消えた")
        app.buttons["group.tab.chat"].firstMatch.tap()
        photosTab.tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 20), "開き直した格子が出ない")
        XCTAssertTrue(holdsFor(seconds: 3) { !choose.exists }, "閉じた札がまた出た")
        shoot(app, "86g14-グループ（札を閉じたあと）")
    }

    /// 第6章の絵の試験の歯止め: 出るはずのものが出なければ**落とす**（黙って抜けない・2026-11-12 確かめ役）
    private func expect(_ ok: Bool, _ what: String, _ app: XCUIApplication) -> Bool {
        if !ok {
            XCTFail("\(what) が出ない")
            print("UINOTE \(what) が出ない（画面の木）:\n\(app.debugDescription)")
        }
        return ok
    }

    /// **①旅の下書き・②「1年前」**（2026-11-12 札 #543、2026-12-11 案3 で払う画面を場所ごとの見直しに替えた）。
    /// 見本の旅（`-JPPreviewDevelop`・同梱の絵）で、ホームの「旅の下書き」の札 → 場所ごとの見直し（はじめ・1枚外した後）、
    /// ストーリーの列の「1年前」の輪 → 閲覧、の順に撮る。最後に × で札が下りるのを見る。見本で必ず出るので、**出なければ落とす**。
    /// 旅の下書きの控えは、見本の起動ごとに空から始まる（`DevelopProgressStore.forHome`）
    func testCapturesDevelopAndYearAgo() {
        let app = launchTrunk(["-JPPreviewDevelop", "YES", "-JPPreviewLayoutProbe", "YES"])
        let card = app.buttons["home.develop"].firstMatch
        guard expect(card.waitForExistence(timeout: 25), "ホームの旅の下書きの札", app) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "120a-ホーム（旅の下書きの札・1年前の輪）")
        guard expect(card.isHittable, "押せる「見て載せる」", app) else { return }
        XCTAssertGreaterThanOrEqual(card.frame.height, 44, "「見て載せる」が 44pt 未満")
        card.tap()
        let post = app.buttons["tripDraft.post"].firstMatch
        guard expect(post.waitForExistence(timeout: 10), "場所ごとの見直し", app) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "120b-旅の下書き（場所ごとの見直し・はじめ）")
        XCTAssertGreaterThanOrEqual(post.frame.height, 44, "「N枚を載せる」が 44pt 未満")
        let before = post.label
        // 1枚目を押すと外れる（読み上げの値が「載せない」に替わり、ボタンの枚数が1つ減る）
        let photo = app.buttons.matching(identifier: "tripDraft.photo").firstMatch
        if expect(photo.exists && photo.isHittable, "見直しの写真", app) {
            XCTAssertEqual(photo.value as? String, "載せる", "初めから選んだ写真が「載せる」で始まらない")
            photo.tap()
            XCTAssertEqual(photo.value as? String, "載せない", "押しても外れない")
            XCTAssertNotEqual(post.label, before, "外しても「N枚を載せる」の枚数が替わらない")
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "120c-旅の下書き（1枚外した後）")
        }
        // 戻る（上の帯は状態バーの下）
        let close = app.buttons["tripDraft.close"].firstMatch
        guard expect(close.waitForExistence(timeout: 5), "見直しの戻る", app) else { return }
        XCTAssertGreaterThan(close.frame.minY, 20, "見直しの戻るが状態バーに重なる（\(close.frame)）")
        close.tap()
        let ring = app.buttons["stories.yearAgo"].firstMatch
        guard expect(ring.waitForExistence(timeout: 10) && ring.isHittable, "「1年前」の輪", app) else { return }
        ring.tap()
        guard expect(app.buttons["yearAgo.share"].firstMatch.waitForExistence(timeout: 10), "1年前の閲覧", app) else { return }
        Thread.sleep(forTimeInterval: 1.5)
        shoot(app, "120e-1年前（閲覧）")
        // 「投稿にする」も同じ見直しを開く
        let yearPost = app.buttons["yearAgo.post"].firstMatch
        if yearPost.exists, yearPost.isHittable {
            yearPost.tap()
            guard expect(app.buttons["tripDraft.post"].firstMatch.waitForExistence(timeout: 10),
                         "1年前の「投稿にする」からの見直し", app) else { return }
            Thread.sleep(forTimeInterval: 1)
            shoot(app, "120k-旅の下書き（1年前から）")
            app.buttons["tripDraft.close"].firstMatch.tap()
        }
        // × で札が下りる
        app.terminate()
        let again = launchTrunk(["-JPPreviewDevelop", "YES"])
        let dismiss = again.buttons["home.tripDraft.close"].firstMatch
        guard expect(dismiss.waitForExistence(timeout: 25) && dismiss.isHittable, "旅の下書きの ×", again) else { return }
        dismiss.tap()
        XCTAssertTrue(again.buttons["home.develop"].firstMatch.waitForNonExistence(timeout: 5), "× を押しても札が残る")
        Thread.sleep(forTimeInterval: 1)
        shoot(again, "120j-ホーム（札を閉じた後）")
    }

    /// **今日撮った写真の札**（2026-12-21・板 41b・`TodayDraft`）。見本（`-JPPreviewDevelopToday`・家の近くで今日6枚、
    /// 1枚は位置なし）で、ホームの札 → 見直し（位置の付いた5枚を選んだまま）→ 戻って「ストーリーにする」で作る画面（板 43f）→
    /// 開き直して × で札が畳まれる、を見る
    func testCapturesTodayDraft() {
        let app = launchTrunk(["-JPPreviewDevelop", "YES", "-JPPreviewDevelopToday", "YES"])
        let card = app.descendants(matching: .any)["home.todayDraft"].firstMatch
        guard expect(card.waitForExistence(timeout: 25), "ホームの今日撮った写真の札", app) else { return }
        XCTAssertFalse(app.descendants(matching: .any)["home.tripDraft"].exists, "今日の見本で旅の札も出ている")
        waitUntilStill(card)
        shoot(app, "121a-ホーム（今日撮った写真の札）")
        let review = app.buttons["home.develop"].firstMatch
        guard expect(review.isHittable, "押せる「見て載せる」", app) else { return }
        XCTAssertGreaterThanOrEqual(review.frame.height, 44, "「見て載せる」が 44pt 未満")
        review.tap()
        let post = app.buttons["tripDraft.post"].firstMatch
        guard expect(post.waitForExistence(timeout: 10), "今日の写真の見直し", app) else { return }
        // 初めから選ぶのは位置の付いた5枚だけ。位置の無い1枚は並べるだけで選ばない（`TodayDraft.preferred`・2026-12-22）
        XCTAssertTrue(post.label.contains("5"), "位置の付いた5枚だけが初めから選ばれていない（\(post.label)）")
        waitUntilStill(post)
        shoot(app, "121b-今日の写真（場所ごとの見直し）")
        app.buttons["tripDraft.close"].firstMatch.tap()
        // 板 43f: 主ボタンの隣は「ストーリーにする」
        let story = app.buttons["home.todayDraft.story"].firstMatch
        guard expect(story.waitForExistence(timeout: 10) && story.isHittable, "今日の札の「ストーリーにする」", app) else { return }
        XCTAssertGreaterThanOrEqual(story.frame.height, 44, "「ストーリーにする」が 44pt 未満")
        story.tap()
        // 束が2つ以上ならメニュー（最後の行が「今日の写真ぜんぶ」）。1つならすぐ作る画面が開く
        let canvas = app.descendants(matching: .any)["story.canvas"].firstMatch
        if !canvas.waitForExistence(timeout: 3) {
            let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "今日の写真ぜんぶ")).firstMatch
            guard expect(all.waitForExistence(timeout: 5), "「ストーリーにする」の束のメニュー", app) else { return }
            shoot(app, "121c-今日の写真（ストーリーにする束のメニュー）")
            all.tap()
        }
        guard expect(canvas.waitForExistence(timeout: 20), "今日の写真から開くストーリーの作る画面", app) else { return }
        waitUntilStill(canvas)
        shoot(app, "121d-今日の写真からストーリー（作る画面）")
        // 「今日はもう出さない」は × に残る。開き直して × で札が畳まれるのを見る
        app.terminate()
        let again = launchTrunk(["-JPPreviewDevelop", "YES", "-JPPreviewDevelopToday", "YES"])
        let close = again.buttons["home.tripDraft.close"].firstMatch
        guard expect(close.waitForExistence(timeout: 25) && close.isHittable, "今日の札の ×", again) else { return }
        close.tap()
        XCTAssertTrue(again.descendants(matching: .any)["home.todayDraft"].firstMatch.waitForNonExistence(timeout: 5),
                      "× を押しても今日の札が残る")
    }

    /// **旅行プランの行き先を足す道**（2026-12-22・板 Trv2New・Trv8New）。行きたい場所を5か所持つ見本の利用者で
    /// 旅行プランの画面から作る流れを開き、「行き先を選ぶ」の「スクショから見つける」と「地図で囲む」を見る
    func testCapturesTripCreateMapAndScreenshots() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES", "-JPTripPlanFixtureNone", "YES", "-JPPreviewWishlist", "YES"])
        guard openTripsRow(app, "trips.plans") else { return }
        let entry = app.buttons["trips.create"].firstMatch
        guard entry.waitForExistence(timeout: 20), entry.isHittable else { return unreached(app, "旅行プランの画面の「自分で選んで作る」") }
        entry.tap()
        let screenshots = app.buttons["tripCreate.screenshots"].firstMatch
        guard expect(screenshots.waitForExistence(timeout: 10) && screenshots.isHittable, "「スクショから見つける」の行", app) else { return }
        waitUntilStill(screenshots)
        shoot(app, "123a-行き先を選ぶ（スクショから見つける）")
        screenshots.tap()
        guard expect(app.buttons["screenshots.pick"].firstMatch.waitForExistence(timeout: 10), "スクショを選ぶ画面", app) else { return }
        waitUntilStill(app.buttons["screenshots.pick"].firstMatch)
        shoot(app, "123b-スクショから見つける")
        goBack(app)

        let tab = app.buttons["tripCreate.tab.map"].firstMatch
        guard expect(tab.waitForExistence(timeout: 10) && tab.isHittable, "「地図で囲む」のタブ", app) else { return }
        tab.tap()
        let visible = app.buttons["tripCreate.map.visible"].firstMatch
        guard expect(visible.waitForExistence(timeout: 20), "地図で囲む画面", app) else { return }
        // 観光スポットを読み終えて、下の1行が落ち着くのを待つ
        waitUntilStill(app.descendants(matching: .any)["tripCreate.map.status"].firstMatch, timeout: 10, stablePolls: 12)
        shoot(app, "123c-地図で囲む")
        let draw = app.buttons["tripCreate.map.draw"].firstMatch
        XCTAssertGreaterThanOrEqual(draw.frame.height, 44, "「囲む」が 44pt 未満")
        visible.tap()
        waitUntilStill(app.descendants(matching: .any)["tripCreate.map.status"].firstMatch)
        shoot(app, "123d-地図で囲む（見えている範囲を選んだ）")
        let clear = app.buttons["tripCreate.map.clear"].firstMatch
        XCTAssertGreaterThanOrEqual(clear.frame.height, 44, "「やり直す」が 44pt 未満")
    }

    /// **途中で寄れる所**（2026-12-22・板 Mr1New）。見本の金沢のプランで、金沢城公園と千里浜の間の行の「途中に〇か所」を押し、
    /// 1つ入れて（入れました）、もう一度押して取り消す
    func testCapturesTripVia() {
        let app = launchTrunk(["-JPTripPlanFixture", "YES"])
        guard openFixturePlan(app) else { return unreached(app, "見本の旅行プラン") }
        let link = app.buttons["trip.via"].firstMatch
        guard link.waitForExistence(timeout: 25) else { return unreached(app, "「途中に〇か所」", probes: ["trip.leg"]) }
        for _ in 0..<4 where !link.isHittable { app.swipeUp() }
        waitUntilStill(link, stablePolls: 8)
        XCTAssertGreaterThanOrEqual(link.frame.height, 44, "「途中に〇か所」が 44pt 未満")
        shoot(app, "126a-旅行プランの日程（途中に〇か所）")
        link.tap()
        let row = app.buttons["trip.via.row"].firstMatch
        guard expect(row.waitForExistence(timeout: 10), "途中で寄れる所のシート", app) else { return }
        waitUntilStill(row, stablePolls: 8)
        shoot(app, "126b-途中で寄れる所")
        row.tap()
        let added = NSPredicate(format: "value CONTAINS %@", "入れました")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: added, object: row)], timeout: 5), .completed,
                       "押しても「入れました」にならない")
        shoot(app, "126c-途中で寄れる所（入れました）")
        row.tap()
        let undone = NSPredicate(format: "NOT (value CONTAINS %@)", "入れました")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: undone, object: row)], timeout: 5), .completed,
                       "もう一度押しても取り消されない")
    }

    /// **いまから回る**（2026-12-22・板 Trv1New）。現在地を京都にして、探すの「近くの観光スポット」の頭の行から開く。
    /// 見本の時刻は Mac の時計のままなので、夜や朝の形でもよい（形ごとの決まりは `NowRouteTests`）
    func testCapturesNowRoute() {
        if #available(iOS 16.4, *) {
            XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 35.0037, longitude: 135.7788))
        }
        // CI の Mac の時刻帯は日本ではないので、現在地に合わせる（日の出と日の入りが合わず「朝から」の形で空になった・run 1099）
        let app = launchTrunk([])
        JPAppClose.close(app) // 消えきる前に起動すると、XCTest が掴めず 200 秒止まる（札 #681）
        app.launchEnvironment["TZ"] = "Asia/Tokyo"
        app.launch()
        agreeToTerms(app)
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 1 else { return unreached(app, "下のタブ") }
        tabBar.buttons.element(boundBy: 1).tap()
        let near = app.buttons["search.near"].firstMatch
        guard near.waitForExistence(timeout: 20), near.isHittable else { return unreached(app, "近くの観光スポットの行") }
        near.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if springboard.alerts.firstMatch.waitForExistence(timeout: 5) {
            let alert = springboard.alerts.firstMatch
            let allow = ["アプリの使用中は許可", "Allow While Using App", "1度だけ許可", "Allow Once"]
                .map { alert.buttons[$0] }.first { $0.exists }
            (allow ?? alert.buttons.element(boundBy: 0)).tap()
        }
        let now = app.buttons["placeList.now"].firstMatch
        guard now.waitForExistence(timeout: 25), now.isHittable else {
            return unreached(app, "「いまから回る」の行", probes: ["placeList.header", "placeList.list"])
        }
        waitUntilStill(now)
        shoot(app, "125a-近くの観光スポット（いまから回る）")
        // 季節で絞っても「いまから回る」は残る（2026-12-30）。もう一度押して外す
        let season = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'placeList.chip.season.'")).firstMatch
        guard expect(season.waitForExistence(timeout: 10) && season.isHittable, "近くの一覧の季節のチップ", app) else { return }
        season.tap()
        pollUntil(what: "季節のチップが選ばれる") { season.isSelected }
        waitUntilStill(now)
        shoot(app, "125a2-近くの観光スポット（季節で絞った）")
        XCTAssertTrue(season.isSelected, "季節のチップを押しても選ばれない")
        XCTAssertTrue(now.exists, "季節で絞ったら「いまから回る」が消えた")
        season.tap()
        pollUntil(what: "季節のチップが外れる") { !season.isSelected }
        waitUntilStill(now)
        now.tap()
        let go = app.buttons["nowRoute.go"].firstMatch
        guard go.waitForExistence(timeout: 20) else {
            return unreached(app, "回る順番", probes: ["nowRoute.header", "nowRoute.back"])
        }
        waitUntilStill(go, stablePolls: 8)
        shoot(app, "125b-いまから回る（順番）")
    }

    /// **似た写真の束**（2026-12-22・板 Trv6New・`SimilarShots`）。見本（`-JPPreviewDevelopSimilar`・同じ絵が続く20枚）で、
    /// 見直し（束から1枚ずつの7枚）→ 束を押して見くらべる → 隣へ払って「この写真にする」→ もう一度開いて何枚も選ぶ、の順に見る
    func testCapturesSimilarShots() {
        let app = launchTrunk(["-JPPreviewDevelop", "YES", "-JPPreviewDevelopSimilar", "YES"])
        let card = app.buttons["home.develop"].firstMatch
        guard expect(card.waitForExistence(timeout: 25) && card.isHittable, "ホームの旅の下書きの札", app) else { return }
        card.tap()
        let post = app.buttons["tripDraft.post"].firstMatch
        guard expect(post.waitForExistence(timeout: 10), "場所ごとの見直し", app) else { return }
        XCTAssertTrue(post.label.contains("7"), "束から1枚ずつの7枚になっていない（\(post.label)）")
        let stack = app.buttons.matching(identifier: "tripDraft.stack").firstMatch
        guard expect(stack.waitForExistence(timeout: 5) && stack.isHittable, "似た写真の束", app) else { return }
        waitUntilStill(stack)
        shoot(app, "122a-旅の下書き（似た写真の束）")

        stack.tap()
        let use = app.buttons["similar.use"].firstMatch
        guard expect(use.waitForExistence(timeout: 10), "似た写真の見くらべ", app) else { return }
        waitUntilStill(use)
        XCTAssertGreaterThanOrEqual(use.frame.height, 44, "「この写真にする」が 44pt 未満")
        let caption = app.staticTexts["similar.caption"].firstMatch
        let first = caption.label
        shoot(app, "122b-似た写真（見くらべ）")
        app.swipeRight()
        waitUntilStill(use)
        XCTAssertNotEqual(caption.label, first, "横に払っても隣の写真へ移らない")
        use.tap()
        XCTAssertTrue(use.waitForNonExistence(timeout: 5), "「この写真にする」で閉じない")
        XCTAssertTrue(post.label.contains("7"), "写真を替えただけで枚数が替わった（\(post.label)）")

        stack.tap()
        let several = app.buttons["similar.several"].firstMatch
        guard expect(several.waitForExistence(timeout: 10), "「この束から何枚も選ぶ」", app) else { return }
        waitUntilStill(several)
        several.tap()
        app.swipeRight()
        waitUntilStill(use)
        app.tap()
        waitUntilStill(use)
        shoot(app, "122c-似た写真（何枚も選ぶ）")
        use.tap()
        XCTAssertTrue(use.waitForNonExistence(timeout: 5), "選び終えても閉じない")
        XCTAssertTrue(post.label.contains("8"), "同じ束からもう1枚選んでも枚数が増えない（\(post.label)）")
        shoot(app, "122d-旅の下書き（束から2枚）")
    }

    /// **①②の状態**（2026-11-12 札 #543・章「状態」）。一部の写真だけ許可（札の一言）と、
    /// 圏外（1年前の閲覧の一言）。見本で必ず出るので、**出なければ落とす**
    func testCapturesDevelopStates() {
        let limited = launchTrunk(["-JPPreviewDevelop", "YES", "-JPPreviewDevelopState", "limited"])
        let card = limited.buttons["home.develop"].firstMatch
        guard expect(card.waitForExistence(timeout: 25), "一部の写真だけ許可の札", limited) else { return }
        guard expect(limited.staticTexts["選んで許可した写真の中から見つけました"].firstMatch.exists,
                     "一部の写真だけ許可の一言", limited) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(limited, "120f-ホーム（旅の下書き・一部の写真だけ許可）")
        limited.terminate()

        let offline = launchTrunk(["-JPPreviewDevelop", "YES", "-JPPreviewDevelopState", "offline"])
        // 見直しは端末の中だけで済むので、圏外でも開ける（送るのは投稿の画面から）
        let offlineCard = offline.buttons["home.develop"].firstMatch
        guard expect(offlineCard.waitForExistence(timeout: 25) && offlineCard.isHittable, "圏外の札", offline) else { return }
        offlineCard.tap()
        let close = offline.buttons["tripDraft.close"].firstMatch
        guard expect(close.waitForExistence(timeout: 10), "圏外の見直し", offline) else { return }
        close.tap()
        let ring = offline.buttons["stories.yearAgo"].firstMatch
        guard expect(ring.waitForExistence(timeout: 10) && ring.isHittable, "「1年前」の輪", offline) else { return }
        ring.tap()
        guard expect(offline.staticTexts["通信できないので、送るのはあとで"].firstMatch.waitForExistence(timeout: 10),
                     "1年前の圏外の一言", offline) else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(offline, "120i-1年前（圏外・送るのはあとで）")
    }

    /// **写真の無い観光スポットへの「最初の1枚に」**（2026-11-29・集客の計画の案3・`FirstPhotoInvite`）。見本の旅（金沢のあたり・
    /// 同梱の絵）の撮影地が、本番の索引で写真の無い観光スポットの近くなら、ホームの上の札に誘いが出る。札 → 「投稿する」→
    /// 観光スポットの入った投稿の画面 → 投稿をやめてホームへ（**押しただけでは印を付けないので札は残る**）→ 「出さない」の順に撮る。
    /// 写真の数は本番の一覧で決まる（見本ではない）ので、**出なければ撮らずに抜ける**（ScreenshotTests の決まり）
    func testCapturesFirstPhotoInvite() {
        // 誘いの印（`FirstPhotoInviteMemory`）は起動の引数で空にしない——引数の値は書いた印より先に読まれ、「出さない」が効かなくなる
        let app = launchTrunk(["-JPPreviewDevelop", "YES"])
        let card = app.buttons["home.firstPhoto"].firstMatch
        guard card.waitForExistence(timeout: 30) else {
            note(app, "最初の1枚の誘い", "札が出ない（見本の旅の近くに写真の無い観光スポットが無い・一覧か結びの表が読めない）")
            return
        }
        bringTopCardIntoView(card, in: app)
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "120m-ホーム（最初の1枚の誘いの札）")
        let firstTitle = card.label
        let post = app.buttons["home.firstPhoto.post"].firstMatch
        guard expect(isOnScreen(post, in: app), "画面に入った「投稿する」", app) else { return }
        XCTAssertGreaterThanOrEqual(post.frame.height, 44, "「投稿する」の当たりが 44pt 未満")
        post.tap()
        // 投稿の画面の観光スポットの帯（`UploadView.spotBanner`）。投稿はしない
        let banner = app.staticTexts["観光スポットの写真として投稿"].firstMatch
        guard expect(banner.waitForExistence(timeout: 15), "誘いから開いた投稿の画面の観光スポット", app) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "120o-投稿（最初の1枚の誘いから・観光スポットが入った）")
        // 公開で始まる（詳しい設定の行の公開範囲に「非公開」が出ない）
        XCTAssertFalse(app.staticTexts["非公開"].firstMatch.exists, "誘いから開いた投稿が非公開で始まった")
        // 投稿をやめてホームへ（左上の「キャンセル」→「投稿をやめる」）
        let cancel = app.buttons["キャンセル"].firstMatch
        guard expect(cancel.waitForExistence(timeout: 5), "投稿の画面のキャンセル", app) else { return }
        cancel.tap()
        let stop = app.buttons["投稿をやめる"].firstMatch
        if stop.waitForExistence(timeout: 5) { stop.tap() }
        let again = app.buttons["home.firstPhoto"].firstMatch
        guard expect(again.waitForExistence(timeout: 15), "投稿をやめたあとの誘いの札（押しただけでは印を付けない）", app) else { return }
        bringTopCardIntoView(again, in: app)
        XCTAssertEqual(again.label, firstTitle, "投稿をやめただけで、誘いが別の観光スポットに替わった")
        // 「出さない」: ⋯ → 「この観光スポットは出さない」。次の候補に替わるか、札が消える
        let menu = app.buttons["home.firstPhoto.menu"].firstMatch
        guard expect(isOnScreen(menu, in: app), "誘いの札の ⋯", app) else { return }
        XCTAssertGreaterThanOrEqual(menu.frame.height, 44, "誘いの札の ⋯ の当たりが 44pt 未満")
        menu.tap()
        let mute = app.buttons["この観光スポットは出さない"].firstMatch
        guard expect(mute.waitForExistence(timeout: 5), "「この観光スポットは出さない」", app) else { return }
        mute.tap()
        Thread.sleep(forTimeInterval: 2)
        let next = app.buttons["home.firstPhoto"].firstMatch
        if next.exists {
            bringTopCardIntoView(next, in: app)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertNotEqual(next.label, firstTitle, "「出さない」を選んだ観光スポットがまた出た")
        }
        shoot(app, "120n-ホーム（最初の1枚の誘い・出さないを選んだ後）")
    }

    /// 横にめくる上の札の並びで、札が画面の幅に入るまで左へめくる（3回まで）。
    /// 2026-11-29 Mac run 1919: 画面の外（右）の札でも `isHittable` が true になり、めくらずに先へ進んで、⋯ の当たりを
    /// 「画面の外で決められない」で落ちた。**枠が画面の幅に入ったか**で見る
    private func bringTopCardIntoView(_ element: XCUIElement, in app: XCUIApplication) {
        var tries = 0
        while !isOnScreen(element, in: app), tries < 3 {
            let y = element.frame.midY / max(app.frame.height, 1)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: y))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: y)))
            Thread.sleep(forTimeInterval: 1)
            tries += 1
        }
    }

    /// 要素の枠が画面の幅の中に入りきっているか（横に送る並びの外は false）。**画面の外の要素に `isHittable` を聞かない**
    /// ——横の並びの外の札に聞くと XCTest が「押す点を決められない」で落ちる（Mac run 525・1222・1919）。
    /// 横に送る列を見る試験はこれを使う（2026-11-29 に、同じ形の写しを1つにまとめた）
    private func isOnScreen(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame, screen = app.frame
        return !frame.isEmpty && frame.minX >= screen.minX - 1 && frame.maxX <= screen.maxX + 1
    }

    /// **つまむと地図**（2026-11-12 札 #543・章 段1）。ホームの写真を開き、写真の詳細の写真をつまんで縮め、
    /// 地図（「この近くで撮られた写真」）を撮る。**出なければ落とす**
    ///
    /// 2026-11-13 判断: 前の `testCapturesLiftAndPinch` から「手に取って運ぶ」の段（右の半円へ運んで「取り消す」を撮る）を消した。
    /// 1.1.84 からホームの札の身振りを使わず、2026-11-25（札 #733）に身振りのコードも消した。
    /// その段は毎回落ちていた（run 1201「運んだ後の「取り消す」 が出ない」）
    func testCapturesPinchToMap() {
        // `detail.pull.probe`: 格子から広がって開いた詳細か（`zoom`）と、見張りが待たせた指（`held`・2026-12-02 Mac の回 2085）
        let app = launchTrunk(["-JPPreviewPullProbe", "YES"])
        let photo = app.buttons["feed.photo"].firstMatch
        var pushes = 0
        while !(photo.waitForExistence(timeout: 2) && photo.isHittable), pushes < 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard expect(photo.exists && photo.isHittable, "ホームの写真", app) else { return }
        photo.tap()
        let hero = app.buttons["detail.hero"].firstMatch
        guard expect(hero.waitForExistence(timeout: 10) && hero.isHittable, "写真の詳細の写真", app) else { return }
        Thread.sleep(forTimeInterval: 2)
        hero.pinch(withScale: 0.4, velocity: -1)
        let map = app.navigationBars["この近くで撮られた写真"].firstMatch
        let opened = map.waitForExistence(timeout: 8)
        // 2026-12-02 Mac の回 2094: つまむと詳細ごと閉じた。見張りへの問い合わせ・指の状態の移り（`trace`）・祖先の指
        // （`ancestors`）を全部残す（活動の名前は長いと切れるので、ログと添付にも出す）
        let raw = pullProbeValue(app)
        let line = "[pinchToMap] 地図=\(opened)・詳細=\(hero.exists)・目印=\(raw)"
        print(line)
        XCTContext.runActivity(named: "[pinchToMap] 地図=\(opened)・詳細=\(hero.exists)") { _ in }
        let note = XCTAttachment(string: line)
        note.name = "pinchToMap probe"
        note.lifetime = .keepAlways
        add(note)
        guard expect(opened, "つまんだ後の地図", app) else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "121b-写真の詳細（つまんで地図）")
    }

    /// **写真の詳細で、上で写真を下に引くと前の画面に戻る・上に払うと閉じない**（2026-11-13 owner 決定・札 #592・`PhotoDetailPull`）。
    /// 絵は撮らない。**閉じなければ・上へ払って閉じたら落とす**
    ///
    /// 1. 写真の上で上へ払う → 説明へ流れる（写真の上端が上へ動く）・写真の詳細のまま
    /// 2. 写真の下（説明）で下へ戻して、いちばん上へ戻す（写真の外の指なので閉じない）
    /// 3. 写真の上で少し（90pt）ゆっくり引いて止め、離す → 閉じずに元の位置へ戻る。
    ///    その間に写真の詳細の body が描き直されないこと（`perf.probe` の `photoDetail` の数・2026-11-13 確かめ役）
    /// 4. 写真の上で下へ引く → 前の画面（ホーム）に戻る
    func testDetailPullDownGoesBack() {
        // 2026-11-13 Mac の回 1228: 手順3（少し引いて離す）で閉じた。どの値で閉じたかを `detail.pull.probe` で取る
        let app = launchTrunk(["-JPPreviewPerfProbe", "YES", "-JPPreviewPullProbe", "YES"])
        defer { app.terminate() }
        let recommended = app.buttons["おすすめ"].firstMatch
        if recommended.waitForExistence(timeout: 15), recommended.isHittable { recommended.tap() }
        let photo = app.buttons["feed.photo"].firstMatch
        var pushes = 0
        while !(photo.waitForExistence(timeout: 2) && photo.isHittable), pushes < 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard expect(photo.exists && photo.isHittable, "ホームの写真", app) else { return }
        photo.tap()
        let hero = app.buttons["detail.hero"].firstMatch
        let menu = app.buttons["photo.menu"].firstMatch
        // 事実取り（2026-12-11 Mac の回 2379）: 開いて 10 秒のうちに写真が「在る・押せる」になったかを 0.5 秒ごとに残す。
        // 回 2379 では落ちた時点の画面の木に `detail.hero`（0,0,440,520）が在ったのに、在って押せるの判定で落ちた
        var heroTimeline: [String] = []
        let heroStart = Date()
        while Date().timeIntervalSince(heroStart) < 10, !(hero.exists && hero.isHittable) {
            heroTimeline.append(String(format: "%.1fs exists=%@ hittable=%@ frame=%@", Date().timeIntervalSince(heroStart),
                                       "\(hero.exists)", "\(hero.exists && hero.isHittable)",
                                       hero.exists ? String(describing: hero.frame) : "-"))
            Thread.sleep(forTimeInterval: 0.5)
        }
        let heroReady = hero.exists && hero.isHittable
        let heroNote = "[detailPull] 写真が押せるまで \(String(format: "%.1f", Date().timeIntervalSince(heroStart)))s ready=\(heroReady) "
            + heroTimeline.suffix(6).joined(separator: " | ")
        print(heroNote)
        XCTContext.runActivity(named: heroNote) { _ in }
        guard expect(heroReady, "写真の詳細の写真", app) else { return }
        guard expect(menu.waitForExistence(timeout: 5), "写真の詳細の「…」", app) else { return }
        Thread.sleep(forTimeInterval: 2)
        let topAtOpen = hero.frame.minY

        // 1. 写真の上で上へ払う（ゆっくり・止めてから離す＝勢いで流れ過ぎない）
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 1.5)
        let topAfterUp = hero.exists ? hero.frame.minY : .nan
        XCTContext.runActivity(named: "[detailPull] 上へ払う: 写真の上端 \(topAtOpen) → \(topAfterUp)・…=\(menu.exists)") { _ in }
        XCTAssertTrue(menu.exists && hero.exists, "上へ払ったら写真の詳細が閉じた")
        XCTAssertLessThan(topAfterUp, topAtOpen - 40, "上へ払っても説明へ流れない（送りを奪っている）")

        // 2. 写真の下（説明）で下へ戻す。写真の外の指なので、上に着いても閉じない
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 1.5)
        XCTContext.runActivity(named: "[detailPull] 下へ戻す: 写真の上端 \(hero.exists ? hero.frame.minY : .nan)・…=\(menu.exists)") { _ in }
        guard expect(menu.exists && hero.exists, "説明の上で下へ戻した後の写真の詳細", app) else { return }
        guard expect(abs(hero.frame.minY - topAtOpen) < 2, "いちばん上へ戻った写真の詳細", app) else { return }

        // 3. 少しだけゆっくり引いて止め、離す（120pt に届かない・止めてから離すので勢いも無い）→ 戻る・閉じない
        Thread.sleep(forTimeInterval: 2)
        let bodyBefore = perfProbeValue(app).map { PerfProbeReading($0).bodyCount("photoDetail") }
        let small = hero.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        small.press(forDuration: 0.05, thenDragTo: small.withOffset(CGVector(dx: 0, dy: 90)),
                    withVelocity: .slow, thenHoldForDuration: 1.5)
        Thread.sleep(forTimeInterval: 1.5)
        let bodyAfter = perfProbeValue(app).map { PerfProbeReading($0).bodyCount("photoDetail") }
        let topAfterSmall = hero.exists ? hero.frame.minY : .nan
        XCTContext.runActivity(named: "[detailPull] 少し引いて離す: 写真の上端 \(topAtOpen) → \(topAfterSmall)・…=\(menu.exists)"
            + "・photoDetail の body \(bodyBefore.map(String.init) ?? "-") → \(bodyAfter.map(String.init) ?? "-")"
            + "・probe=\(pullProbeValue(app))") { _ in }
        guard expect(menu.exists && hero.exists, "少し引いて離した後の写真の詳細（閉じた）", app) else { return }
        XCTAssertLessThan(abs(topAfterSmall - topAtOpen), 2, "少し引いて離した写真が元の位置へ戻らない")
        if let bodyBefore, let bodyAfter {
            // ゆっくり 90pt 引いて 1.5 秒止める間は 100 フレームを越える。引く量で画面ぜんぶを描き直していれば
            // その数だけ増える。読み込みの答えなどで数回は増えうるので、10 回未満を合格にする（数はログに残す）
            XCTAssertLessThan(bodyAfter - bodyBefore, 10, "写真を引いている間に写真の詳細の body が描き直された")
        } else {
            XCTFail("perf.probe が読めない（-JPPreviewPerfProbe）")
        }

        // 4. 写真の上で下へ引く → 前の画面へ
        hero.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
        let gone = XCTWaiter().wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: menu)], timeout: 5) == .completed
        XCTContext.runActivity(named: "[detailPull] 下へ引く: 閉じた=\(gone)・ホームの写真=\(photo.exists)・probe=\(pullProbeValue(app))") { _ in }
        guard expect(gone, "写真を下に引いた後に前の画面へ戻る", app) else { return }
        XCTAssertTrue(photo.waitForExistence(timeout: 5) && photo.isHittable, "下に引いて戻った先にホームの写真が無い")
        // 2026-12-02（`PhotoZoom`）: ホームの札から広がって開いた詳細でも、閉じるのは写真を引く指だけ。
        // 拡大の移りの「下へ引いて閉じる」が一緒に動けば、写真を引いている間に画面の器が下がる
        let probe = pullProbeValue(app)
        if let drop = Self.probeNumber(probe, "dropWhilePull") {
            XCTAssertLessThan(drop, 2, "写真を引いている間に画面ごと下がった（拡大の移りの閉じる指と二重）: \(probe)")
        } else {
            XCTFail("detail.pull.probe が読めない: \(probe)")
        }
    }

    /// `a=1;b=2` の形の値から1つ取る（`detail.pull.probe`）
    private static func probeNumber(_ value: String, _ key: String) -> Int? {
        probeText(value, key).flatMap { Int($0) }
    }

    /// `a=1;b=x` の形の値から1つ取る（字のまま・空の値は ""）。キーが無ければ nil
    private static func probeText(_ value: String, _ key: String) -> String? {
        value.split(separator: ";").lazy.compactMap { pair -> String? in
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, parts[0] == key else { return nil }
            return String(parts[1])
        }.first
    }

    /// **写真の格子から開いた詳細を閉じると、元の格子の同じ場所に同じ写真がある**（2026-12-02 owner・`PhotoZoom`）。
    /// 押した写真がマスから広がって開き、閉じるとマスへ縮んで戻る。絵は撮らない。**戻った格子で写真の場所がずれたら落とす**
    ///
    /// 1. ホームの札 → 左上の ‹ で閉じる
    /// 2. 写真の作者 → 人のページ（自分ならマイページ）の格子のマス → 左上の ‹ で閉じる
    /// 3. 同じマス → 写真を下へ引いて閉じる（同じマスへ戻る `source`）
    ///
    /// 2026-12-02 確かめ役: 配線（格子の `photoZoomScope`・詳細の `zoomSource`）を `detail.pull.probe` の `zoom`・`source` で見る。
    /// 中身へ元を渡さない `.environment(\.photoZoomSpace, nil)` は `testPhotoZoomNestedDetailStaysPlain` が見る
    func testPhotoZoomReturnsToGridCell() {
        let app = launchTrunk(["-JPPreviewPullProbe", "YES"])
        defer { app.terminate() }
        let recommended = app.buttons["おすすめ"].firstMatch
        if recommended.waitForExistence(timeout: 15), recommended.isHittable { recommended.tap() }
        let photo = app.buttons["feed.photo"].firstMatch
        var pushes = 0
        while !(photo.waitForExistence(timeout: 2) && photo.isHittable), pushes < 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard expect(photo.exists && photo.isHittable, "ホームの写真", app) else { return }
        Thread.sleep(forTimeInterval: 1.5)

        // 1. ホーム
        guard zoomRoundTrip(app, identifier: "feed.photo", cell: photo, close: .back, place: "ホーム") != nil else { return }

        // 2. 作者の頁の格子（見本の最初の札が自分の写真なら、マイページの格子）
        photo.tap()
        let author = app.buttons["photo.author"].firstMatch
        revealAboveComposer(app, author)
        guard expect(author.exists && author.isHittable, "写真の詳細の作者", app) else { return }
        author.tap()
        let theirs = app.buttons["profile.photo"].firstMatch
        let mine = app.buttons["mypage.photo"].firstMatch
        let found = XCTWaiter().wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true"), object: theirs)], timeout: 15) == .completed
        let (identifier, cell) = found || !mine.exists ? ("profile.photo", theirs) : ("mypage.photo", mine)
        var gridPushes = 0
        while !(cell.waitForExistence(timeout: 3) && cell.isHittable), gridPushes < 4 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            gridPushes += 1
        }
        guard expect(cell.exists && cell.isHittable, "人のページの格子の写真（\(identifier)）", app) else { return }
        Thread.sleep(forTimeInterval: 1.5)
        guard let source = zoomRoundTrip(app, identifier: identifier, cell: cell, close: .back, place: "人のページ") else { return }

        // 3. 下へ引いて閉じても同じマスへ戻る
        let pulled = zoomRoundTrip(app, identifier: identifier, cell: cell, close: .pull, place: "人のページ（下へ引く）")
        if let pulled { XCTAssertEqual(pulled, source, "同じマスから開いたのに、縮んで戻るマスの写真が違う") }
    }

    /// **詳細の中から積んだ次の詳細（「この近くで撮られた写真」の1枚）は広がらない**（2026-12-02 確かめ役・`PhotoZoom`）。
    /// 格子のマスから開いた詳細は `zoom=1`、その中の近くの写真から積んだ詳細は `zoom=0`（無いマスへ縮まない）、戻ると元の詳細は
    /// また `zoom=1`。積んだ行き先はナビゲーションの根の環境を受け継ぐので、`PhotoZoomLink` が元を手で渡す先（格子のマスの行き先）
    /// だけが広がる。`PhotoDetailView.body` の `.environment(\.photoZoomSpace, nil)` を外しても、ここは `zoom=0` のまま
    /// （2026-12-02 Mac の回 2113 で確かめた）。あの配線はシート・全画面を守る（`testDetailPullInStorySheet`）
    ///
    /// 本番の公開写真では近くの写真が見つからないことがある（Mac の回 2085・2094 はホームの5枚とも無かった）ので、見本の表示
    /// （`-JPStoreDemo`）で開く。事実取りの鍵（`-JPPreviewPullProbe`）の間だけ、見本の写真にスポットの位置が付き
    /// （`StoreDemo.feed(withPlaces:)`）、伏見稲荷大社の写真から 5km 以内の八坂の塔の写真が必ず引ける。絵は撮らない
    func testPhotoZoomNestedDetailStaysPlain() {
        let app = launchStoreDemo(["-JPPreviewPullProbe", "YES"])
        defer { app.terminate() }
        let cell = app.buttons.matching(identifier: "feed.photo")
            .matching(NSPredicate(format: "label CONTAINS %@", "朱の鳥居をくぐって")).firstMatch
        var pushes = 0
        while !(cell.waitForExistence(timeout: 3) && cell.isHittable), pushes < 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard expect(cell.exists && cell.isHittable, "見本のホームの「朱の鳥居をくぐって」の札", app) else { return }
        cell.tap()
        let probe = app.descendants(matching: .any)["detail.pull.probe"].firstMatch
        guard expect(app.buttons["detail.hero"].firstMatch.waitForExistence(timeout: 10), "ホームから開いた写真の詳細", app) else { return }
        let zoomed = XCTWaiter().wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS ';zoom=1;'"), object: probe)], timeout: 8) == .completed
        XCTAssertTrue(zoomed, "ホームの札から開いた詳細が広がる形で開いていない: \(pullProbeValue(app))")
        let nearby = app.buttons["photo.nearby"].firstMatch
        var swipes = 0
        while !(nearby.exists && nearby.isHittable), swipes < 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.68))   // 下の「ひとことの候補」より上
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)))
            Thread.sleep(forTimeInterval: 0.8)
            swipes += 1
        }
        guard expect(nearby.exists && nearby.isHittable, "写真の詳細の「この近くで撮られた写真」の1枚", app) else { return }
        nearby.tap()
        // 積んだ詳細が窓に載ると目印が書き替わる（`DetailPullProbe.detailShown`）
        let plain = XCTWaiter().wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS ';zoom=0;'"), object: probe)], timeout: 10) == .completed
        let nested = pullProbeValue(app)
        let line = "[photoZoom.nested] 近くの写真から積んだ詳細: zoom=\(Self.probeNumber(nested, "zoom").map(String.init) ?? "-")"
            + "・source=\(Self.probeText(nested, "source") ?? "-")"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
        XCTAssertTrue(plain, "詳細の中から積んだ次の詳細（近くの写真）が、無いマスから広がる形で開いた: \(nested)")
        XCTAssertEqual(Self.probeText(nested, "source"), "", "積んだ次の詳細に縮んで戻るマスが残っている: \(nested)")
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        guard expect(back.waitForExistence(timeout: 5), "積んだ詳細の戻る", app) else { return }
        back.tap()
        let again = XCTWaiter().wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS ';zoom=1;'"), object: probe)], timeout: 8) == .completed
        XCTAssertTrue(again, "近くの写真から戻った元の詳細が、広がって開いた詳細でなくなった: \(pullProbeValue(app))")
    }

    private enum ZoomClose { case back, pull }

    /// 格子のマスを押して詳細を開き、閉じて、**同じ写真（名前）が同じ場所に押せる形で在る**かを見る。
    /// 開いた詳細が広がる形か（`zoom=1`・縮んで戻るマスの写真 `source`）も見る。戻せたら `source` を返す（落ちたら nil）
    private func zoomRoundTrip(_ app: XCUIApplication, identifier: String, cell: XCUIElement,
                               close: ZoomClose, place: String) -> String? {
        let label = cell.label
        let before = cell.frame
        cell.tap()
        let hero = app.buttons["detail.hero"].firstMatch
        let menu = app.buttons["photo.menu"].firstMatch
        guard expect(hero.waitForExistence(timeout: 10) && menu.waitForExistence(timeout: 5),
                     "\(place)から開いた写真の詳細", app) else { return nil }
        Thread.sleep(forTimeInterval: 2)
        let opened = pullProbeValue(app)
        let source = Self.probeText(opened, "source") ?? ""
        XCTContext.runActivity(named: "[photoZoom] \(place)から開いた詳細: \(opened)") { _ in }
        XCTAssertEqual(Self.probeNumber(opened, "zoom"), 1, "\(place): 格子のマスから開いた詳細が広がる形で開いていない: \(opened)")
        XCTAssertFalse(source.isEmpty, "\(place): 縮んで戻るマスの写真が無い: \(opened)")
        switch close {
        case .back:
            let back = app.navigationBars.buttons["BackButton"].firstMatch
            guard expect(back.waitForExistence(timeout: 5) && back.isHittable, "\(place)の詳細の戻る", app) else { return nil }
            back.tap()
        case .pull:
            hero.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
        }
        // 戻った格子の同じ写真が押せるまで待つ（下に積んだ別の詳細の「…」は木に残りうるので、それでは見ない）
        let same = app.buttons.matching(identifier: identifier).matching(NSPredicate(format: "label == %@", label)).firstMatch
        let back = XCTWaiter().wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"), object: same)], timeout: 6) == .completed
        guard expect(back, "\(place)の詳細を閉じた後の格子", app) else { return nil }
        Thread.sleep(forTimeInterval: 1.5)
        let after = same.exists ? same.frame : .null
        XCTContext.runActivity(named: "[photoZoom] \(place): 「\(label)」 \(before) → \(after)・押せる=\(same.exists && same.isHittable)") { _ in }
        guard expect(same.exists && same.isHittable, "\(place)で閉じた後の同じ写真", app) else { return nil }
        XCTAssertLessThan(abs(after.minX - before.minX), 2, "\(place): 閉じた後に写真の場所が横にずれた")
        XCTAssertLessThan(abs(after.minY - before.minY), 2, "\(place): 閉じた後に写真の場所が縦にずれた")
        XCTAssertLessThan(abs(after.width - before.width), 2, "\(place): 閉じた後に写真の大きさが変わった")
        return source
    }

    /// 新着の写真を順に開き、作者の輪が「2本」（紹介の写真の付いた見本のストーリーの人）の写真の詳細で止まる。
    /// その輪（押せる）を返す。見つからなければ落として nil。
    /// 2026-11-14 判断（統合 1.1.87）: 札 #595 で「新着」の札（`home.feed.latest`）が無くなったので、先に1本の並びの
    /// 新着の作者の札（`revealNewestFeedTile`・自分以外でいちばん新しく載せた人）を開き、違えば画面の写真を順に開く
    private func openSharedStoryAuthorPhoto(_ app: XCUIApplication) -> XCUIElement? {
        let newest = revealNewestFeedTile(app)
        _ = app.buttons["feed.photo"].firstMatch.waitForExistence(timeout: 15)
        for attempt in -1..<6 {
            if attempt < 0 {
                guard let newest else { continue }
                newest.tap()
            } else {
                let photos = app.buttons.matching(identifier: "feed.photo").allElementsBoundByIndex.filter { $0.isHittable }
                guard attempt < photos.count else { break }
                photos[attempt].tap()
            }
            let ring = app.buttons["story.avatar.ring"].firstMatch
            _ = ring.waitForExistence(timeout: 15)
            scrollUntilHittable(app, ring, limit: 3)
            let ready = XCTWaiter().wait(for: [XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == true AND hittable == true"), object: ring)], timeout: 10) == .completed
            let label = ring.exists ? ring.label : "-"
            XCTContext.runActivity(named: "[detailPull.sheet] \(attempt < 0 ? "新着の作者の札" : "画面の \(attempt + 1) 枚目"): 輪 押せる=\(ready)・「\(label)」"
                + "・枠=\(ring.exists ? "\(ring.frame)" : "-")") { _ in }
            // 帯の裏でも押せると返るので、帯より上に出してから渡す（2026-12-25 の run 51742105584 は「ひとことの候補」に当たった）
            if ready, label.contains("2本") {
                guard expect(revealAboveComposer(app, ring), "コメントの帯より上の輪", app) else { return nil }
                return ring
            }
            let back = app.navigationBars.buttons["BackButton"].firstMatch
            guard back.waitForExistence(timeout: 5) else { break }
            back.tap()
            Thread.sleep(forTimeInterval: 1.5)
        }
        _ = expect(false, "紹介のストーリーの人（輪が「2本」）の写真", app)
        return nil
    }

    /// 「下に引いて戻る」の値（`detail.pull.probe`・`-JPPreviewPullProbe YES`）。写真の詳細の中とアプリの根の両方に在る
    /// （同じ1つの記録）。読めなければ「-」
    private func pullProbeValue(_ app: XCUIApplication) -> String {
        let probe = app.descendants(matching: .any)["detail.pull.probe"].firstMatch
        return (probe.exists ? probe.value as? String : nil) ?? "-"
    }

    /// **コメントを打っている間は、写真を下に引いても閉じない**（札 #592・`PhotoDetailView.pullCatcher`）。
    /// 下へ払う指はキーボードをしまいたい指で、書きかけのまま画面を閉じない。**閉じたら落とす**
    func testDetailPullKeepsWhileTyping() {
        guard let app = launchSNSPreview(sharedStory: false), openFirstLatestPhoto(app) else {
            return XCTFail("見本の写真の詳細が開かない")
        }
        defer { app.terminate() }
        let hero = app.buttons["detail.hero"].firstMatch
        let menu = app.buttons["photo.menu"].firstMatch
        guard expect(hero.waitForExistence(timeout: 10) && hero.isHittable, "写真の詳細の写真", app) else { return }
        let field = app.textFields["photo.commentField"].firstMatch
        let fieldAny = field.exists ? field : app.descendants(matching: .any)["photo.commentField"].firstMatch
        guard expect(fieldAny.waitForExistence(timeout: 15) && fieldAny.isHittable, "コメントの欄", app) else { return }
        fieldAny.tap()
        fieldAny.typeText("書きかけ")
        guard expect(app.keyboards.firstMatch.waitForExistence(timeout: 5), "コメントを打つキーボード", app) else { return }
        Thread.sleep(forTimeInterval: 1)
        let topAtOpen = hero.frame.minY
        hero.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        Thread.sleep(forTimeInterval: 2)
        XCTContext.runActivity(named: "[detailPull] 打っている間に下へ引く: …=\(menu.exists)・写真の上端 \(topAtOpen) → "
            + "\(hero.exists ? hero.frame.minY : .nan)・キーボード=\(app.keyboards.firstMatch.exists)") { _ in }
        XCTAssertTrue(menu.exists && hero.exists, "コメントを打っている間に写真を下に引いたら写真の詳細が閉じた")
    }

    /// **ストーリーの「写真を見る」のシートの根で写真を下に引く**（札 #592・2026-11-13 確かめ役）。
    /// シート（UIKit）の「下へ引いて閉じる」と写真を引く動きが二重になるかを**値で取る**（`detail.pull.probe`・`DetailPullProbe`）。
    /// 正しい姿は「写真の詳細が閉じて元のストーリーに戻る1つの動き」。
    /// 落とすのは、戻らない・写真を引いている間にシートも下がった（二重）とき。値はどの回もログと添付に残す
    func testDetailPullInStorySheet() {
        guard let app = launchSNSPreviewWith(["-JPPreviewPullProbe", "YES"]) else {
            return XCTFail("見本の通信で起動できない")
        }
        defer { app.terminate() }
        // 紹介の写真が付くのは「新着で自分以外の1人目」の2本目（`PreviewBackend.previewStories`）。その人の輪だけ「2本」と読む。
        // 2026-11-14 Mac の回 1232: 新着の1枚目が自分の写真で（輪は「あなたのストーリー」）、自分のストーリーを開いて
        // 「写真を見る」が無いまま落ちた（回 1228 は1枚目が人の写真だった）。新着の写真を順に開き、輪が「2本」の写真を探す
        // 2026-11-13 回 1228: 輪の存在を確かめた直後の1回きりの「押せるか」で落ちた（落ちた時の木には輪が在った）ので、押せるまで待つ
        guard let ring = openSharedStoryAuthorPhoto(app) else { return }
        // 2026-12-02 確かめ役（`PhotoZoom`）: 開いた詳細が格子から広がった形か。広がった詳細から出したシートの詳細には、
        // 元を渡さない（`PhotoDetailView.body` の `.environment(\.photoZoomSpace, nil)`・下で `zoom=0` を見る）
        let outer = pullProbeValue(app)
        ring.tap()
        Thread.sleep(forTimeInterval: 3)
        let viewPhoto = app.buttons["story.viewer.sharedPhoto"].firstMatch
        // 叩かずに2本目へ送られるのを待つ（`testCapturesSharedPhotoStory` と同じ。叩くと2本目を飛ばすことがある）
        guard expect(viewPhoto.waitForExistence(timeout: 25), "紹介のストーリーの「写真を見る」", app) else { return }
        viewPhoto.tap()
        guard expect(app.buttons["photo.like"].firstMatch.waitForExistence(timeout: 20), "シートの写真の詳細", app) else { return }
        Thread.sleep(forTimeInterval: 2)
        // シートの写真の詳細の写真（下に積んだ詳細は閲覧画面の裏で押せない）
        let hero = app.buttons.matching(identifier: "detail.hero").allElementsBoundByIndex.first { $0.isHittable }
        guard let hero else { return XCTFail("シートの写真の詳細の写真が押せない") }
        let probe = app.descendants(matching: .any)["detail.pull.probe"].firstMatch
        guard expect(probe.waitForExistence(timeout: 5), "下に引く動きの目印（detail.pull.probe）", app) else { return }
        let inSheet = pullProbeValue(app)
        let zoomLine = "[detailPull.sheet] 元の詳細 zoom=\(Self.probeNumber(outer, "zoom").map(String.init) ?? "-")"
            + "・シートの詳細 zoom=\(Self.probeNumber(inSheet, "zoom").map(String.init) ?? "-")"
            + "・presented=\(Self.probeNumber(inSheet, "presented").map(String.init) ?? "-")"
        print(zoomLine)
        XCTContext.runActivity(named: zoomLine) { _ in }
        XCTAssertEqual(Self.probeNumber(inSheet, "zoom"), 0,
                       "広がって開いた詳細から出したシートの詳細が、広がる元を受け継いだ: \(inSheet)")

        hero.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        // 離した直後（シートが閉じきる前）に1回読む。閉じた後は、シートの目印が消えて読めないことがある
        // （下に積んだ詳細にも同じ1つの記録の目印があるが、閲覧画面の裏で UI テストの木に出るかは確かめていない）
        let rawNow = probe.exists ? probe.value as? String : nil
        // シートが閉じて、閲覧画面の「写真を見る」がまた押せるまで
        let back = pollUntil(timeout: 10, what: "シートが閉じて「写真を見る」が押せる") { isHittableOnScreen(app, viewPhoto) }
        Thread.sleep(forTimeInterval: 0.5)
        let rawLater = probe.exists ? probe.value as? String : nil
        let raw = rawLater ?? rawNow ?? "読めない"
        func field(_ key: String) -> Int? {
            raw.split(separator: ";").compactMap { part -> Int? in
                let kv = part.split(separator: "=")
                return kv.count == 2 && kv[0] == key ? Int(kv[1]) : nil
            }.first
        }
        let line = "[detailPull.sheet] 戻った=\(back) 離した直後=\(rawNow ?? "-") 閉じた後=\(rawLater ?? "-")"
            + " 根の目印=\(pullProbeValue(app))"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
        let note = XCTAttachment(string: line)
        note.name = "detail.pull.probe sheet"
        note.lifetime = .keepAlways
        add(note)
        XCTAssertTrue(back, "シートの根で写真を下に引いても、元のストーリーに戻らない")
        if let pulled = field("pullMax"), let both = field("dropWhilePull") {
            XCTAssertFalse(pulled > 0 && both > 2, "写真を引いている間にシートも下がった（二重）: \(raw)")
        } else {
            XCTFail("下に引く動きの目印が読めない: \(raw)")
        }
    }

    /// **シートの中の、格子から広がって開いた詳細で、写真の外を下へ引くとシートが閉じる**
    /// （2026-12-02 確かめ役・`PhotoZoom.holdsOtherPan`）。ストーリーの作者の名前 → 作者のページ（シート）の格子のマス →
    /// 写真の詳細（広がって開く・`zoom=1;presented=1`）→ 写真の下（説明）を下へ引く → シートが閉じてストーリーに戻る。
    /// 見張り（`DetailPullCatcher.holdsOtherPulls`）がシートの「下へ引いて閉じる」まで止めていたら、シートが下がらずに落ちる。
    /// 絵は撮らない
    func testPhotoZoomSheetPullClosesSheet() {
        guard let app = launchSNSPreviewWith(["-JPPreviewPullProbe", "YES"]) else {
            return XCTFail("見本の通信で起動できない")
        }
        defer { app.terminate() }
        guard let ring = openSharedStoryAuthorPhoto(app) else { return }
        ring.tap()
        let author = app.buttons["story.viewer.author"].firstMatch
        guard expect(author.waitForExistence(timeout: 10) && author.isHittable, "ストーリーの作者の名前", app) else { return }
        author.tap()
        let cell = app.buttons["profile.photo"].firstMatch
        func cellIsReady() -> Bool { isHittableOnScreen(app, cell) }
        _ = cell.waitForExistence(timeout: 5)
        waitUntilStill(cell)
        var pushes = 0
        while !cellIsReady(), pushes < 4 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
            Thread.sleep(forTimeInterval: 1)
            _ = cell.waitForExistence(timeout: 5)
            pushes += 1
        }
        guard expect(cellIsReady(), "作者のページ（シート）の格子の写真", app) else { return }
        cell.tap()
        guard expect(app.buttons["photo.menu"].firstMatch.waitForExistence(timeout: 10), "シートの中の写真の詳細", app) else { return }
        Thread.sleep(forTimeInterval: 2)
        let hero = app.buttons.matching(identifier: "detail.hero").allElementsBoundByIndex.first { $0.isHittable }
        guard let hero else { return XCTFail("シートの中の写真の詳細の写真が押せない") }
        let opened = pullProbeValue(app)
        XCTContext.runActivity(named: "[photoZoom.sheet] 開いた詳細: \(opened)") { _ in }
        XCTAssertEqual(Self.probeNumber(opened, "zoom"), 1, "シートの格子のマスから開いた詳細が広がっていない: \(opened)")
        XCTAssertEqual(Self.probeNumber(opened, "presented"), 1, "シートの中の詳細と分かっていない: \(opened)")

        // 写真の下（説明・いいねの段）から下へ引く。写真の上の指は詳細を閉じる指（`PhotoDetailPull`）なので使わない
        let window = app.windows.firstMatch.frame
        let startY = min(hero.frame.maxY + 40, window.height * 0.75)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: window.width / 2, dy: startY))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)))
        let closed = XCTWaiter().wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"), object: author)], timeout: 6) == .completed
        let raw = pullProbeValue(app)
        let line = "[photoZoom.sheet] 写真の下を下へ引いた: シートが閉じた=\(closed)・始めの高さ \(startY)・目印=\(raw)"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
        XCTAssertTrue(closed, "シートの中の詳細で写真の下を下へ引いても、シートが閉じない（見張りがシートの指まで止めた）: \(raw)")
    }

    /// **写真を大きく見る画面で、1回押すと上下の情報が消え、もう1回で戻る**（2026-11-12 owner の要望・`ViewerChrome`）。
    /// 2回押し（拡大中なので倍率を戻す側・いいねは送らない）では消えないことも見る。**出なければ落とす**
    func testViewerTapHidesChrome() {
        // 上下の情報を出しているかは見えない要素の値で見る（`viewer.chrome.probe`・`PreviewSession.viewerProbe`）
        let app = launchTrunk(["-JPPreviewViewerProbe", "YES"])
        defer { app.terminate() }
        let photo = app.buttons["feed.photo"].firstMatch
        var pushes = 0
        while !(photo.waitForExistence(timeout: 2) && photo.isHittable), pushes < 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard expect(photo.exists && photo.isHittable, "ホームの写真", app) else { return }
        photo.tap()
        let hero = app.buttons["detail.hero"].firstMatch
        guard expect(hero.waitForExistence(timeout: 10) && hero.isHittable, "写真の詳細の写真", app) else { return }
        hero.tap()
        let close = app.buttons["viewer.close"].firstMatch
        // 下の情報は題・撮影情報の段で見る（`viewer.caption`・どの写真にもある）。**サムネイルの帯は2枚以上の投稿だけ**
        // （`PhotoViewerView.thumbnailStrip`）——run 1182 は1枚の写真（「夢の中」・送りの頁 1）を開き、帯を待って落ちた
        let caption = app.descendants(matching: .any)["viewer.caption"].firstMatch
        let strip = app.scrollViews["viewer.strip"].firstMatch
        let probe = app.descendants(matching: .any)["viewer.chrome.probe"].firstMatch
        guard expect(close.waitForExistence(timeout: 10), "大きく見る画面の ✕", app) else { return }
        guard expect(caption.waitForExistence(timeout: 5), "大きく見る画面の下の情報（題・撮影情報）", app) else { return }
        guard expect(probe.waitForExistence(timeout: 5), "上下の情報の状態の目印", app) else { return }
        let hasStrip = strip.exists
        XCTContext.runActivity(named: "大きく見る画面: サムネイルの帯=\(hasStrip)（2枚以上の投稿だけ）") { _ in }

        /// 上下の情報の状態（目印の値）が `want` になるまで待つ。✕ と下の情報が UI テストの木に在るか・押せるかも記録する
        /// （run 1193: 隠した後の絵では消えていたが、`exists` は真のままだった）
        func waitChrome(_ want: String, _ step: String) -> Bool {
            let ok = XCTWaiter().wait(for: [XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@", want), object: probe)], timeout: 3) == .completed
            XCTContext.runActivity(named: "[viewerChrome] \(step): probe=\((probe.value as? String) ?? "-")"
                + " close.exists=\(close.exists) close.hittable=\(close.exists && close.isHittable)"
                + " caption.exists=\(caption.exists) strip.exists=\(strip.exists)") { _ in }
            return ok
        }

        XCTAssertTrue(waitChrome("shown", "0-open"), "開いたときに上下の情報が出ていない")
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "122a-写真を大きく見る（情報あり）")
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        // 1回押す → 消える
        center.tap()
        XCTAssertTrue(waitChrome("hidden", "1-tap"), "1回押しても上下の情報が消えない")
        Thread.sleep(forTimeInterval: 0.5)
        shoot(app, "122b-写真を大きく見る（1回押して写真だけ）")
        // もう1回 → 戻る
        center.tap()
        XCTAssertTrue(waitChrome("shown", "2-tap-again"), "もう1回押しても上下の情報が戻らない")
        if hasStrip { XCTAssertTrue(strip.exists, "もう1回押してもサムネイルの帯が戻らない") }
        // 拡大してから2回押す（倍率を戻す側）→ 消えも出もしない
        // （広げられなかった回も、2回押しは見本の利用者のいいね＝鍵が無く届かないだけで、消える・出るは同じく見られる）
        app.windows.firstMatch.pinch(withScale: 2.5, velocity: 2)
        Thread.sleep(forTimeInterval: 0.5)
        center.doubleTap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(waitChrome("shown", "3-double-tap"), "2回押しで上下の情報が消えた（1回押しとぶつかっている）")
    }

    /// **写真を大きく見る画面で、写真を下へ引くと閉じる・少し引いて離すと戻る**（2026-11-14 判断・人間工学の点検・
    /// `PhotoDetailPull.viewerStarts`）。写真の詳細（#592）と同じ 120pt。絵は撮らない。
    /// 2枚以上の並びで開く（横の送りを見るため）。各段で `detail.pull.probe` の値をログに残す。
    ///
    /// **マイページの格子から開く**（Mac の回 1266）。ホームの1枚は並びが「同じ投稿の写真」だけ
    /// （`HomeFeedTile` の `siblings`）で、公開の写真（`photos.json` 53枚・本番の `/feed` 53枚・2026-11-14）は
    /// どれも `groupId` を持たない＝2枚以上の投稿が1つも無く、ホームの5枚を順に開いても「N枚中M枚目」が
    /// 一度も出なかった。マイページの1枚は並びが自分の写真の全部（`MyPageView` の `context: model.photos`・
    /// 見本の利用者の公開写真は 42 枚）なので、必ず2枚以上で開く
    ///
    /// 1. 少し（90pt）ゆっくり引いて止め、離す → 引く動きは始まる（began が増える）が閉じない
    /// 2. 横に払う → 隣の頁へ送られる（「N枚中M枚目」が替わる）・引く動きは始まらない（began が増えない）
    /// 3. 隣の頁で広げて拡大してから下へ動かす → 閉じない（拡大中は始めない・`viewer.zoom.probe` で拡大できた回だけ見る）
    /// 4. 2回押して等倍に戻し、隣の頁のまま下へ大きく引く → 大きく見る画面だけが閉じ、写真の詳細に戻る
    ///    （頁を替えた後もパンが付け替わっている）
    ///
    /// 引く動きが無ければ 1 の began が増えず、4 で ✕ が残るので落ちる
    func testViewerPullDownCloses() {
        let app = launchTrunk(["-JPPreviewPullProbe", "YES", "-JPPreviewViewerProbe", "YES"])
        defer { app.terminate() }
        let tabBar = app.tabBars.firstMatch
        guard expect(tabBar.waitForExistence(timeout: 20) && tabBar.buttons.count > 4, "下のタブ", app) else { return }
        tabBar.buttons.element(boundBy: 4).tap()
        // 自分の写真（名指し・位置で探さない）。タブの下に隠れていたら1回だけ送る
        let photo = app.buttons["mypage.photo"].firstMatch
        guard expect(photo.waitForExistence(timeout: 20), "マイページの写真の格子", app) else { return }
        if !photo.isHittable {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        guard expect(photo.isHittable, "マイページの写真（押せる）", app) else { return }
        let hero = app.buttons["detail.hero"].firstMatch
        let menu = app.buttons["photo.menu"].firstMatch
        let close = app.buttons["viewer.close"].firstMatch
        let zoomProbe = app.descendants(matching: .any)["viewer.zoom.probe"].firstMatch
        /// 何枚目か（上の列の「N枚中M枚目」）。1枚だけの並びでは出ない
        let position = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '枚中'")).firstMatch
        func page() -> String { position.exists ? position.label : "-" }

        photo.tap()
        guard expect(hero.waitForExistence(timeout: 10) && hero.isHittable, "写真の詳細の写真", app) else { return }
        hero.tap()
        guard expect(close.waitForExistence(timeout: 10), "大きく見る画面の ✕", app) else { return }
        Thread.sleep(forTimeInterval: 1.5)
        XCTContext.runActivity(named: "[viewerPull] マイページの1枚目を開いた: 位置=\(page())") { _ in }
        guard expect(position.exists, "2枚以上の並びの大きく見る画面", app) else { return }
        guard expect(zoomProbe.waitForExistence(timeout: 5), "拡大の目印（viewer.zoom.probe）", app) else { return }

        /// `detail.pull.probe` の値の1つ（`began=1;…`）。読めなければ nil
        func probeField(_ name: String) -> Int? {
            pullProbeValue(app).split(separator: ";").first { $0.hasPrefix(name + "=") }
                .flatMap { Int($0.dropFirst(name.count + 1)) }
        }
        /// 拡大の目印の値。**閉じた後は目印ごと無い**ので、在るときだけ読む（Mac の回 1269: 4b で閉じた後に
        /// `zoomProbe.value` を読み、「Failed to get matching snapshot」で落ちた。`pullProbeValue` と同じ読み方）
        func zoomState() -> String { (zoomProbe.exists ? zoomProbe.value as? String : nil) ?? "-" }
        func log(_ step: String) {
            XCTContext.runActivity(named: "[viewerPull] \(step): ✕=\(close.exists)・位置=\(page())"
                + "・拡大=\(zoomState())・probe=\(pullProbeValue(app))") { _ in }
        }
        log("0-開いた")

        // 1. 少しだけゆっくり引いて止め、離す（120pt に届かない・止めてから離すので勢いも無い）→ 戻る・閉じない
        let began0 = probeField("began") ?? 0
        let small = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        small.press(forDuration: 0.05, thenDragTo: small.withOffset(CGVector(dx: 0, dy: 90)),
                    withVelocity: .slow, thenHoldForDuration: 1.5)
        Thread.sleep(forTimeInterval: 1.5)
        log("1-少し引いて離す")
        guard expect(close.exists, "少し引いて離した後の大きく見る画面（閉じた）", app) else { return }
        let began1 = probeField("began") ?? 0
        XCTAssertGreaterThan(began1, began0, "大きく見る画面で写真を下へ引いても、引く動きが始まらない")
        XCTAssertEqual(probeField("endCloses"), 0, "少し引いて止めてから離したのに、閉じると決めた")

        // 2. 横に払う → 隣の頁へ（最後の頁なら前の頁へ）。引く動きは始まらない
        let before = page()
        // 「N枚中M枚目」: 最後の頁（M == N）だけ前へ払う
        let parts = before.components(separatedBy: "枚中")
        let total = parts.first.flatMap { Int($0) }
        let current = parts.dropFirst().first.flatMap { Int($0.replacingOccurrences(of: "枚目", with: "")) }
        let rightToLeft = !(total != nil && total == current)
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: rightToLeft ? 0.85 : 0.15, dy: 0.45))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: rightToLeft ? 0.1 : 0.9, dy: 0.45))
        from.press(forDuration: 0.05, thenDragTo: to)
        let paged = XCTWaiter().wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@", before), object: position)], timeout: 5) == .completed
        Thread.sleep(forTimeInterval: 1)
        log("2-横に払う（\(before) →）")
        guard expect(close.exists, "横に払った後の大きく見る画面（閉じた）", app) else { return }
        XCTAssertTrue(paged, "横に払っても隣の頁へ送られない（引く動きが送りを奪っている）: \(before) → \(page())")
        XCTAssertEqual(probeField("began") ?? 0, began1, "横に払う指で引く動きが始まった")

        // 3. 隣の頁で広げて拡大してから、1本指で下へ動かす → 閉じない（拡大中は写真を動かす指）
        var zoomed = false
        for _ in 0..<3 where !zoomed {
            app.windows.firstMatch.pinch(withScale: 2.5, velocity: 2)
            zoomed = XCTWaiter().wait(for: [XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@", "zoomed"), object: zoomProbe)], timeout: 3) == .completed
        }
        log("3a-広げた")
        guard expect(zoomed, "広げて拡大した大きく見る画面（viewer.zoom.probe=zoomed）", app) else { return }
        let began3 = probeField("began") ?? 0
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        Thread.sleep(forTimeInterval: 2)
        log("3b-拡大中に下へ動かす")
        guard expect(close.exists, "拡大中に下へ動かした後の大きく見る画面（閉じた）", app) else { return }
        XCTAssertEqual(probeField("began") ?? 0, began3, "拡大中に下へ動かす指で引く動きが始まった")

        // 4. 2回押して等倍に戻し、隣の頁のまま下へ大きく引く → 大きく見る画面だけが閉じ、写真の詳細に戻る
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).doubleTap()
        let flat = XCTWaiter().wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "flat"), object: zoomProbe)], timeout: 3) == .completed
        Thread.sleep(forTimeInterval: 1)
        log("4a-等倍に戻す")
        guard expect(flat, "2回押して等倍に戻った大きく見る画面", app) else { return }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        let gone = XCTWaiter().wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: close)], timeout: 5) == .completed
        log("4b-隣の頁で下へ引く: 閉じた=\(gone)・写真の詳細=\(menu.exists)")
        guard expect(gone, "頁を替えた後に写真を下へ引いて大きく見る画面が閉じる", app) else { return }
        XCTAssertTrue(hero.waitForExistence(timeout: 5) && menu.exists, "大きく見る画面を閉じた先が写真の詳細でない")
    }

    // MARK: - 人間工学の点検「追加の点検」（2026-11-14・角の当たり・大きい文字）

    /// アクセシビリティのいちばん大きい文字（AX5）で起動する鍵
    private static let largestText = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    /// 角の物の当たりを**指で押して測る**（`CornerTapArea`・追加の点検 5）。当たりは形（`contentShape`）だけ広げるので
    /// 読み上げの枠（`frame`）は見た目のまま。見た目の枠の外の点を押し、閉じたか（`isOpen` が偽になったか）を記録する。
    /// 点は「角の側へ `reach` pt の四方の、角に近い隅」（左上なら見た目の右下の角から左へ・上へ `reach`）。
    /// 画面の端より外は端の 0.5pt 内側にする（端まで届けば角まで押せる）。閉じたら `reopen` で開き直す。
    /// 行は `measured cornerHit …` で出す（成果物の記録と `xcodebuild` のログで読む）
    private func probeCornerHit(_ app: XCUIApplication, name: String, element: () -> XCUIElement,
                                corner: String, reaches: [CGFloat], isOpen: @escaping () -> Bool,
                                afterMiss: () -> Void = {}, reopen: () -> Bool) -> [CGFloat: Bool] {
        var results: [CGFloat: Bool] = [:]
        let window = app.windows.firstMatch.frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        for reach in reaches {
            guard isOpen() || reopen() else {
                XCTContext.runActivity(named: "measured cornerHit name=\(name) reach=\(reach) 開き直せない") { _ in }
                break
            }
            let target = element()
            guard target.waitForExistence(timeout: 5) else { break }
            let f = target.frame
            let x = corner == "topLeading" ? max(f.maxX - reach, window.minX + 0.5) : min(f.minX + reach, window.maxX - 0.5)
            let y = max(f.maxY - reach, window.minY + 0.5)
            origin.withOffset(CGVector(dx: x, dy: y)).tap()
            let closed = XCTWaiter().wait(for: [expectation(for: NSPredicate { _, _ in !isOpen() }, evaluatedWith: NSObject())],
                                          timeout: 2.5) == .completed
            results[reach] = closed
            let line = "measured cornerHit name=\(name) frame=\(f) reach=\(reach) point=(\(x), \(y)) closed=\(closed)"
            print(line)
            XCTContext.runActivity(named: line) { _ in }
            if !closed { afterMiss() }
        }
        return results
    }

    /// **写真の詳細の戻る（標準）と、写真を大きく見るの ×**（追加の点検 5）。
    /// × は見た目 44pt のまま当たりを角の側へ 60pt 四方まで広げた（`CornerTapArea`）——見た目の右下から 59.5pt 離れた
    /// 左上の点（見た目の 15.5pt 外）を押して閉じなければ落とす。詳細の戻るは標準の部品（UIKit が当たりを決める）なので測るだけ
    func testCornerTapAreaViewerAndDetailBack() {
        let app = launchTrunk(["-JPPreviewViewerProbe", "YES", "-JPPreviewLayoutProbe", "YES"])
        defer { app.terminate() }
        let photo = app.buttons["feed.photo"].firstMatch
        var pushes = 0
        while !(photo.waitForExistence(timeout: 2) && photo.isHittable), pushes < 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard expect(photo.exists && photo.isHittable, "ホームの写真", app) else { return }
        let hero = app.buttons["detail.hero"].firstMatch
        let viewerClose = app.buttons["viewer.close"].firstMatch
        let probe = app.descendants(matching: .any)["viewer.chrome.probe"].firstMatch
        func openDetail() -> Bool {
            let photo = app.buttons["feed.photo"].firstMatch
            guard photo.waitForExistence(timeout: 5), photo.isHittable else { return false }
            photo.tap()
            return hero.waitForExistence(timeout: 10)
        }
        guard expect(openDetail(), "写真の詳細", app) else { return }
        Thread.sleep(forTimeInterval: 1)

        // 1. 写真の詳細の戻る（標準の部品・測るだけ）
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        if back.waitForExistence(timeout: 5) {
            XCTContext.runActivity(named: "measured cornerHit name=detail.back frame=\(back.frame) window=\(app.windows.firstMatch.frame)") { _ in }
            _ = probeCornerHit(app, name: "detail.back", element: { app.navigationBars.buttons["BackButton"].firstMatch },
                               corner: "topLeading", reaches: [44, 52, 59.5],
                               isOpen: { hero.exists },
                               afterMiss: {
                                   // 外れて写真を押した（大きく見るが開いた）なら閉じる
                                   if viewerClose.waitForExistence(timeout: 1.5) { viewerClose.tap(); Thread.sleep(forTimeInterval: 1) }
                               },
                               reopen: openDetail)
        } else {
            XCTContext.runActivity(named: "measured cornerHit name=detail.back 標準の戻るが無い") { _ in }
        }

        // 2. 写真を大きく見るの ×（角の側へ 60pt 四方・上は安全な範囲の中まで）
        guard expect(hero.exists || openDetail(), "写真の詳細（2回目）", app) else { return }
        func openViewer() -> Bool {
            guard hero.waitForExistence(timeout: 5) || openDetail() else { return false }
            guard hero.isHittable else { return false }
            hero.tap()
            return viewerClose.waitForExistence(timeout: 10)
        }
        guard expect(openViewer(), "写真を大きく見る画面", app) else { return }
        Thread.sleep(forTimeInterval: 1)
        let results = probeCornerPoints(app, name: "viewer.close", element: { viewerClose },
                                        isOpen: { viewerClose.exists && !hero.isHittable },
                                        afterMiss: {
                                            // 外れて写真を1回押した（上下の情報が隠れた）なら、もう1回押して出す
                                            if probe.exists, (probe.value as? String) == "hidden" {
                                                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
                                                Thread.sleep(forTimeInterval: 0.6)
                                            }
                                        },
                                        state: { "closeExists=\(viewerClose.exists) closeHittable=\(viewerClose.exists && viewerClose.isHittable) heroHittable=\(hero.exists && hero.isHittable) chrome=\(probe.exists ? (probe.value as? String ?? "") : "none")" },
                                        reopen: openViewer)
        XCTAssertEqual(results["left"], true, "写真を大きく見るの × の当たりが左へ広がっていない（見た目の 14pt 外・安全な範囲の中で閉じない）")
    }

    /// 角の当たりを、**見た目の枠を基準にした点**で押して測る（`CornerTapArea`・追加の点検 5・2026-11-14 測り直し）。
    ///
    /// run 1278 で、読み上げの枠（`frame`）は見た目ではなく当たりの形の大きさになると分かった。見た目は当たりの右下（左上の物）の
    /// 44pt 四方として決める（× は見た目 44）。安全な範囲の上端と、上へ広げた幅は × の値（`safeTop=… maxUp=…`・
    /// `-JPPreviewLayoutProbe YES` のときだけ）から読む。押す点:
    /// - `left`: 見た目の左 14pt 外・見た目の縦の真ん中（安全な範囲の中）。画面の端より外なら端の 2pt 内側
    /// - `up`: 見た目の上 `min(maxUp, 14)` pt 外・横の真ん中（上へ広げた幅が 4pt 以上のときだけ）
    /// - `band`: 状態バーの帯の中（安全な範囲の上端の 6pt 上）・横の真ん中
    /// 行は `measured cornerPoint …`
    private func probeCornerPoints(_ app: XCUIApplication, name: String, element: () -> XCUIElement,
                                   isOpen: @escaping () -> Bool, afterMiss: () -> Void = {},
                                   state: () -> String = { "" },
                                   reopen: () -> Bool) -> [String: Bool] {
        var results: [String: Bool] = [:]
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let target = element()
        guard target.waitForExistence(timeout: 5) else { return results }
        let hit = target.frame
        let value = target.value as? String ?? ""
        func number(_ key: String) -> Double? {
            value.split(separator: " ").first { $0.hasPrefix("\(key)=") }.flatMap { Double($0.dropFirst(key.count + 1)) }
        }
        let safeTop = CGFloat(number("safeTop") ?? -1)
        let maxUp = CGFloat(number("maxUp") ?? 0)
        let visual = CGRect(x: hit.maxX - 44, y: hit.maxY - 44, width: 44, height: 44)
        let head = "measured cornerPoint name=\(name) hit=\(hit) visual=\(visual) value=\(value)"
        print(head)
        XCTContext.runActivity(named: head) { _ in }
        var points: [(String, CGPoint)] = [("left", CGPoint(x: max(visual.minX - 14, 2), y: visual.midY))]
        if maxUp >= 4 { points.append(("up", CGPoint(x: visual.midX, y: visual.minY - min(maxUp, 14) + 1))) }
        if safeTop > 8 { points.append(("band", CGPoint(x: visual.midX, y: safeTop - 6))) }
        for (label, point) in points {
            guard isOpen() || reopen() else {
                XCTContext.runActivity(named: "measured cornerPoint name=\(name) point=\(label) 開き直せない") { _ in }
                break
            }
            Thread.sleep(forTimeInterval: 0.6)
            origin.withOffset(CGVector(dx: point.x, dy: point.y)).tap()
            let closed = XCTWaiter().wait(for: [expectation(for: NSPredicate { _, _ in !isOpen() }, evaluatedWith: NSObject())],
                                          timeout: 2.5) == .completed
            results[label] = closed
            let line = "measured cornerPoint name=\(name) point=\(label) at=(\(point.x), \(point.y)) closed=\(closed) state=\(state())"
            print(line)
            XCTContext.runActivity(named: line) { _ in }
            if !closed { afterMiss() }
        }
        return results
    }

    /// **状態バーの帯で触れが取れるか**（事実取りだけ・合否なし・2026-11-14）。`-JPPreviewCornerNoClamp YES` で当たりを上へ止めずに
    /// 60pt 四方まで広げ、写真を大きく見るの × の、帯の中の点（`band`）と帯の外の点（`up`・`left`）を押して記録する。
    /// 帯の中だけ閉じなければ「帯が触れを取る」と言える（`CornerTapArea` の注記に書く数）
    func testCornerTapAreaStatusBand() {
        let app = launchTrunk(["-JPPreviewViewerProbe", "YES", "-JPPreviewLayoutProbe", "YES", "-JPPreviewCornerNoClamp", "YES"])
        defer { app.terminate() }
        let hero = app.buttons["detail.hero"].firstMatch
        let viewerClose = app.buttons["viewer.close"].firstMatch
        func openViewer() -> Bool {
            if !hero.exists {
                let photo = app.buttons["feed.photo"].firstMatch
                var pushes = 0
                while !(photo.waitForExistence(timeout: 2) && photo.isHittable), pushes < 8 {
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                        .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
                    Thread.sleep(forTimeInterval: 1)
                    pushes += 1
                }
                guard photo.exists, photo.isHittable else { return false }
                photo.tap()
                guard hero.waitForExistence(timeout: 10) else { return false }
            }
            guard hero.isHittable else { return false }
            hero.tap()
            return viewerClose.waitForExistence(timeout: 10)
        }
        guard openViewer() else { return }
        Thread.sleep(forTimeInterval: 1)
        let probe = app.descendants(matching: .any)["viewer.chrome.probe"].firstMatch
        _ = probeCornerPoints(app, name: "viewer.close.noClamp", element: { viewerClose },
                              isOpen: { viewerClose.exists && !hero.isHittable },
                              afterMiss: {
                                  if probe.exists, (probe.value as? String) == "hidden" {
                                      app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
                                      Thread.sleep(forTimeInterval: 0.6)
                                  }
                              },
                              state: { "closeExists=\(viewerClose.exists) closeHittable=\(viewerClose.exists && viewerClose.isHittable) heroHittable=\(hero.exists && hero.isHittable) chrome=\(probe.exists ? (probe.value as? String ?? "") : "none")" },
                              reopen: openViewer)
    }

    /// **大きいシートの「閉じる」（上のバーの中・`SheetCloseButton`）**（追加の点検 5）。バーの中は UIKit が当たりを決めるので、
    /// 見た目の外をどこまで押せるかを**測るだけ**（メッセージの受信箱のシート）
    func testCornerTapAreaSheetClose() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewLocalBackend", "YES", "-JPPreviewDM", "YES"]
        app.launch()
        defer { app.terminate() }
        agreeToTerms(app)
        let bubble = app.buttons["header.messages"].firstMatch
        let inbox = app.descendants(matching: .any)["dm.inbox"].firstMatch
        func openInbox() -> Bool {
            guard bubble.waitForExistence(timeout: 20), bubble.isHittable else { return false }
            bubble.tap()
            return inbox.waitForExistence(timeout: 15)
        }
        guard openInbox() else { return }
        Thread.sleep(forTimeInterval: 1.5)
        let close = app.navigationBars.buttons["閉じる"].firstMatch
        guard close.waitForExistence(timeout: 5) else {
            XCTContext.runActivity(named: "measured cornerHit name=sheet.close バーの閉じるが無い") { _ in }
            return
        }
        XCTContext.runActivity(named: "measured cornerHit name=sheet.close frame=\(close.frame) bar=\(app.navigationBars.firstMatch.frame)") { _ in }
        _ = probeCornerHit(app, name: "sheet.close", element: { app.navigationBars.buttons["閉じる"].firstMatch },
                           corner: "topLeading", reaches: [44, 52, 59.5, 70],
                           isOpen: { inbox.exists }, reopen: openInbox)
    }

    /// **すれちがいの束の上限を測る**（`PassViewerTypeLimit`・追加の点検 4）。文字は AX5 にして、上限を差し替えて
    /// （`-JPPreviewPassTypeLimit`）開き、× と下のボタンが画面の中で押せるかを段ごとに記録する。**合否は付けない**（測るだけ・
    /// 決めた上限は `testCapturesPassViewerLargestText` が確かめる）。名指しした回だけ流す
    func testMeasuresPassViewerTypeLimits() {
        for limit in ["xxxl", "ax1", "ax2", "ax3", "ax4", "ax5"] {
            let app = XCUIApplication.jp()
            app.launchArguments += ["-legal.consent.version", "0"]
            app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
            app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
            app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
            app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
            app.launchArguments += ["-JPPreviewPass", "YES", "-JPPreviewPassTypeLimit", limit]
            app.launchArguments += Self.largestText
            app.launch()
            agreeToTerms(app)
            let open = app.buttons["pass.home.open"].firstMatch
            guard open.waitForExistence(timeout: 45) else { app.terminate(); continue }
            scrollTo(open, in: app)
            guard open.isHittable else { app.terminate(); continue }
            open.tap()
            let card = app.descendants(matching: .any)["pass.viewer.card"].firstMatch
            guard card.waitForExistence(timeout: 10) else { app.terminate(); continue }
            Thread.sleep(forTimeInterval: 2)
            shoot(app, "81z-大きい文字 AX5（すれちがいの束・上限 \(limit)）")
            let window = app.windows.firstMatch.frame
            var parts = ["window=\(window)", "card=\(card.frame)"]
            for id in ["pass.viewer.close", "pass.viewer.thanks", "pass.viewer.file"] {
                let b = app.buttons[id].firstMatch
                parts.append("\(id)=\(b.exists ? "\(b.frame) inWindow=\(window.contains(b.frame)) hittable=\(b.isHittable)" : "none")")
            }
            let line = "measured passTypeLimit limit=\(limit) " + parts.joined(separator: " ")
            print(line)
            XCTContext.runActivity(named: line) { _ in }
            app.terminate()
        }
    }

    /// 見本の1枚を選んだ投稿画面から、写真の編集を開く。投稿の画面まで届かなければ nil（撮らずに抜ける）、
    /// 押しても編集の画面が出なければ落とす。最初の見本（おまかせ）が決まるまで待つ
    private func openPhotoEdit(_ extra: [String]) -> XCUIApplication? {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewUploadSample", "YES"]
        app.launchArguments += extra
        app.launch()
        agreeToTerms(app)
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return nil }
        tabBar.buttons.element(boundBy: 2).tap()
        // 2026-11-18（案 B1）: 下の「投稿」で写真の一覧が開き、見本の1枚（`-JPPreviewUploadSample`）はそのまま欄の段に入る。
        // 2026-11-16（A11）: 写真の札（`upload.thumb.0`）から開く
        let editButton = app.buttons["upload.thumb.0"].firstMatch
        guard editButton.waitForExistence(timeout: 20) else { return nil }
        scrollTo(editButton, in: app)
        guard editButton.isHittable else { return nil }
        let before = "frame=\(editButton.frame) enabled=\(editButton.isEnabled) hittable=\(editButton.isHittable)"
        editButton.tap()
        guard app.buttons["photoEdit.done"].firstMatch.waitForExistence(timeout: 10) else {
            // run 1289 で開かなかった（run 1278 では開いた）。何が出ていたかを残す（推定で直さない）
            shoot(app, "45w-写真の編集（押した後・開かなかった）")
            let after = editButton.exists ? "frame=\(editButton.frame) enabled=\(editButton.isEnabled)" : "none"
            let line = "measured photoEditOpenMiss before=\(before) after=\(after) sheets=\(app.sheets.count) alerts=\(app.alerts.count)"
            print(line)
            XCTContext.runActivity(named: line) { _ in }
            XCTFail("写真を編集を押しても編集の画面が開かない（\(before)）")
            return nil
        }
        _ = waitForPredicate(editPart(app, "photoEdit.film.auto"), "isEnabled == true", timeout: 15)
        return app
    }

    /// 編集の画面の部品（種類を問わず、目印で探す。「元の写真」とつまみの行はボタンではない）
    private func editPart(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// 編集の画面で、いつも出ている物が枠（`area`）の中にあり、押せる
    private func checkPhotoEditBars(_ app: XCUIApplication, in area: CGRect, _ state: String) {
        // 「写真に保存」は、「くわしく」では上のバーの「…」の中
        let ids = ["photoEdit.cancel", state.hasSuffix("くわしく") ? "photoEdit.more" : "photoEdit.save", "photoEdit.done", "photoEdit.original",
                   "photoEdit.mode.simple", "photoEdit.mode.detailed", "photoEdit.tab.film", "photoEdit.tab.adjust", "photoEdit.tab.crop"]
        var parts = ["photo=\(editPart(app, "photoEdit.photo").frame)"]
        for id in ids {
            let part = editPart(app, id)
            parts.append("\(id)=\(part.exists ? "\(part.frame)" : "none")")
            XCTAssertTrue(part.exists && part.isHittable && area.insetBy(dx: -0.5, dy: -0.5).contains(part.frame),
                          "\(state)の写真の編集で \(id) が画面の中で押せない（\(part.frame)）")
            XCTAssertGreaterThanOrEqual(part.frame.height, 43.5, "\(state): \(id) の当たりが低い")
        }
        let line = "measured photoEditBars \(state) area=\(area) " + parts.joined(separator: " ")
        print(line)
        XCTContext.runActivity(named: line) { _ in }
    }

    /// **写真の編集の「かんたん」と「くわしく」**（2026-12-29）。どちらの形でも、どの札でも写真の大きさが変わらず、
    /// 縦に並べたつまみは横の指で動き、縦の指では列が流れるだけ。最後にトーンカーブと色ごとの板、切り抜きまで撮る
    func testCapturesPhotoEditModes() {
        guard let app = openPhotoEdit(["-journey-photo-edit-mode", "simple"]) else { return }
        defer { app.terminate() }
        let window = app.windows.firstMatch.frame
        let photo = editPart(app, "photoEdit.photo")
        checkPhotoEditBars(app, in: window, "かんたん")
        shoot(app, "45a-写真の編集（かんたん・おすすめ）")
        let size = photo.frame
        // 組を替えて、フィルムを選ぶ
        let sea = editPart(app, "photoEdit.group.sea")
        if XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: sea)],
                            timeout: 5) == .completed {
            sea.tap()
            let lagoon = editPart(app, "photoEdit.film.lagoon")
            XCTAssertTrue(lagoon.waitForExistence(timeout: 5), "「海と空」の見本が出ない")
            lagoon.tap()
            XCTAssertTrue(editPart(app, "photoEdit.strength").waitForExistence(timeout: 5), "フィルムを選んでも強さが出ない")
            shoot(app, "45b-写真の編集（かんたん・海と空）")
        } else {
            XCTFail("「海と空」の組の札が押せない")
        }
        editPart(app, "photoEdit.tab.adjust").tap()
        let slider = editPart(app, "photoEdit.slider")
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.swipeRight()
        XCTAssertNotEqual(slider.value as? String, "0", "横に動かしてもつまみが動かない")
        shoot(app, "45c-写真の編集（かんたん・明るさと色）")
        XCTAssertEqual(photo.frame, size, "札を替えたら写真の大きさが変わった")

        editPart(app, "photoEdit.mode.detailed").tap()
        let exposure = editPart(app, "photoEdit.item.exposure")
        XCTAssertTrue(waitForPredicate(exposure, "exists == true", timeout: 5), "「くわしく」につまみの行が出ない")
        checkPhotoEditBars(app, in: window, "くわしく")
        XCTAssertEqual(photo.frame, size, "形を切り替えたら写真の大きさが変わった")
        let kept = exposure.value as? String
        shoot(app, "45d-写真の編集（くわしく・明るさ）")
        exposure.swipeUp()
        let curve = editPart(app, "photoEdit.item.curve")
        XCTAssertTrue(waitUntilStill(curve, hittable: true), "縦に流してもトーンカーブの行に届かない")
        curve.tap()
        let back = editPart(app, "photoEdit.board.back")
        XCTAssertTrue(back.waitForExistence(timeout: 5), "トーンカーブの板が開かない")
        shoot(app, "45e-写真の編集（くわしく・トーンカーブ）")
        XCTAssertEqual(photo.frame, size, "板を開いたら写真の大きさが変わった")
        back.tap()
        XCTAssertTrue(waitForPredicate(exposure, "exists == true", timeout: 5))
        XCTAssertEqual(exposure.value as? String, kept, "縦に流しただけで露出が動いた")
        editPart(app, "photoEdit.tab.color").tap()
        let temperature = editPart(app, "photoEdit.item.temperature")
        XCTAssertTrue(temperature.waitForExistence(timeout: 5))
        temperature.doubleTap()
        shoot(app, "45f-写真の編集（くわしく・色）")
        // 影と光の色の板と、光の分布の印でも、写真の大きさは変わらない
        editPart(app, "photoEdit.item.grading").tap()
        XCTAssertTrue(editPart(app, "photoEdit.grading.shadows").waitForExistence(timeout: 5), "影と光の色の板が開かない")
        editPart(app, "photoEdit.grading.shadows").swipeRight()
        XCTAssertNotEqual(editPart(app, "photoEdit.grading.shadows").value as? String, "色なし", "輪を動かしても色が付かない")
        editPart(app, "photoEdit.light").tap()
        shoot(app, "45f2-写真の編集（くわしく・影と光の色）")
        XCTAssertEqual(photo.frame, size, "影と光の色の板で写真の大きさが変わった")
        back.tap()
        XCTAssertTrue(editPart(app, "photoEdit.item.whitePicker").waitForExistence(timeout: 5))
        XCTAssertEqual(photo.frame, size, "白飛びと黒つぶれの説明で写真の大きさが変わった")
        shoot(app, "45f3-写真の編集（くわしく・白飛びと黒つぶれ）")
        editPart(app, "photoEdit.light").tap()
        editPart(app, "photoEdit.tab.effects").tap()
        let grain = editPart(app, "photoEdit.item.clarity")
        XCTAssertTrue(grain.waitForExistence(timeout: 5))
        grain.swipeRight()
        shoot(app, "45g-写真の編集（くわしく・効果）")
        // 範囲: 丸を足し、写真の上の点とつまみを出しても、写真の大きさは変わらない
        editPart(app, "photoEdit.tab.region").tap()
        let circle = editPart(app, "photoEdit.region.add.radial")
        XCTAssertTrue(waitForPredicate(circle, "isHittable == true", timeout: 5), "範囲の札に「丸」が無い")
        circle.tap()
        let regionExposure = editPart(app, "photoEdit.region.exposure")
        XCTAssertTrue(regionExposure.waitForExistence(timeout: 5), "丸を足してもつまみが出ない")
        XCTAssertTrue(editPart(app, "photoEdit.region.handles").exists, "写真の上に、丸を動かす点が出ない")
        regionExposure.swipeRight()
        XCTAssertNotEqual(regionExposure.value as? String, "0", "範囲の露出が動かない")
        shoot(app, "45g2-写真の編集（くわしく・範囲）")
        XCTAssertEqual(photo.frame, size, "範囲の札で写真の大きさが変わった")
        // 「かんたん」に戻すと、直した内容は残り、「くわしく」に印が付く
        let simple = editPart(app, "photoEdit.mode.simple")
        simple.tap()
        XCTAssertTrue(waitForPredicate(editPart(app, "photoEdit.mode.detailed"), "label CONTAINS %@", ["直した所"], timeout: 5),
                      "「くわしく」で直した印が付かない")
        shoot(app, "45h-写真の編集（かんたん・くわしくで直した印）")
        editPart(app, "photoEdit.mode.detailed").tap()
        editPart(app, "photoEdit.tab.film").tap()
        let own = editPart(app, "photoEdit.group.own")
        XCTAssertTrue(own.waitForExistence(timeout: 5), "「くわしく」に「自分の」の組が無い")
        revealTab(own, in: app, toLeft: true)
        own.tap()
        let save = editPart(app, "photoEdit.saveFilm")
        XCTAssertTrue(save.waitForExistence(timeout: 5) && save.isEnabled, "「今の色を残す」が押せない")
        save.tap()
        let film = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "photoEdit.film.own-")).firstMatch
        XCTAssertTrue(film.waitForExistence(timeout: 5), "残したフィルムが並ばない")
        shoot(app, "45i-写真の編集（くわしく・自分のフィルム）")
        editPart(app, "photoEdit.tab.crop").tap()
        XCTAssertTrue(editPart(app, "photoEdit.crop").waitForExistence(timeout: 5), "切り抜きの枠が出ない")
        XCTAssertEqual(photo.frame, size, "切り抜きで写真の欄の大きさが変わった")
        shoot(app, "45j-写真の編集（くわしく・切り抜き）")
    }

    /// **「くわしく」の2段目**（2026-12-29・承認済みの見本 editpro）: 範囲、影と光の色、白い所を選ぶ、遠近、ほかの写真に貼る、
    /// これまでの手順、数字の入力を順に開いて撮る。どの札と板でも、写真の枠の大きさは同じ
    func testCapturesPhotoEditDeep() {
        guard let app = openPhotoEdit(["-journey-photo-edit-mode", "detailed", "-JPPreviewUploadSampleCount", "3"]) else { return }
        defer { app.terminate() }
        let photo = editPart(app, "photoEdit.photo")
        let size = photo.frame
        func sameSize(_ place: String) { XCTAssertEqual(photo.frame, size, "\(place)で写真の枠の大きさが変わった") }
        for tab in ["adjust", "color", "effects", "region", "crop"] {
            editPart(app, "photoEdit.tab.\(tab)").tap()
            sameSize("札 \(tab)")
        }

        editPart(app, "photoEdit.tab.region").tap()
        let line = editPart(app, "photoEdit.region.add.linear")
        XCTAssertTrue(waitForPredicate(line, "isHittable == true", timeout: 5), "範囲の札に「まっすぐ」が無い")
        line.tap()
        let regionExposure = editPart(app, "photoEdit.region.exposure")
        XCTAssertTrue(regionExposure.waitForExistence(timeout: 5), "まっすぐを足してもつまみが出ない")
        regionExposure.swipeLeft()
        sameSize("範囲")
        shoot(app, "45q1-写真の編集（くわしく・範囲 まっすぐ）")

        editPart(app, "photoEdit.tab.color").tap()
        let grading = editPart(app, "photoEdit.item.grading")
        XCTAssertTrue(grading.waitForExistence(timeout: 5))
        grading.tap()
        let shadows = editPart(app, "photoEdit.grading.shadows")
        XCTAssertTrue(shadows.waitForExistence(timeout: 5), "影と光の色の板が開かない")
        shadows.swipeLeft()
        sameSize("影と光の色")
        shoot(app, "45q2-写真の編集（くわしく・影と光の色）")
        editPart(app, "photoEdit.board.back").tap()

        let picker = editPart(app, "photoEdit.item.whitePicker")
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
        let asking = "写真の白い所を押してください"
        XCTAssertTrue(waitForPredicate(picker, "label CONTAINS %@", [asking], timeout: 5), "白い所を選ぶ案内が出ない")
        sameSize("白い所を選ぶ")
        shoot(app, "45q3-写真の編集（くわしく・白い所を選ぶ）")
        photo.tap()
        XCTAssertTrue(waitForPredicate(picker, "NOT label CONTAINS %@", [asking], timeout: 10), "写真を押しても色が合わない")

        editPart(app, "photoEdit.tab.crop").tap()
        let vertical = editPart(app, "photoEdit.perspective.vertical")
        XCTAssertTrue(vertical.waitForExistence(timeout: 5), "切り抜きの札に遠近が無い")
        vertical.swipeRight()
        XCTAssertNotEqual(vertical.value as? String, "0", "遠近のつまみが動かない")
        sameSize("遠近")
        shoot(app, "45q4-写真の編集（くわしく・遠近）")

        let more = editPart(app, "photoEdit.more")
        more.tap()
        let paste = editPart(app, "photoEdit.more.paste")
        XCTAssertTrue(paste.waitForExistence(timeout: 5), "ほかの写真があるのに「貼る」が無い")
        sameSize("「…」")
        shoot(app, "45q5-写真の編集（くわしく・ほかの操作）")
        paste.tap()
        let apply = editPart(app, "photoEdit.paste.apply")
        XCTAssertTrue(waitForPredicate(apply, "label == %@", ["ほかの2枚に貼る"], timeout: 5), "貼る枚数が違う（\(apply.label)）")
        sameSize("貼る画面")
        shoot(app, "45q6-写真の編集（くわしく・ほかの写真に貼る）")
        apply.tap()
        XCTAssertTrue(waitForPredicate(apply, "label == %@", ["2枚に貼りました"], timeout: 5), "貼った後の言葉が出ない（\(apply.label)）")
        XCTAssertTrue(editPart(app, "photoEdit.paste.undo").exists, "貼った後に「元に戻す」が無い")
        sameSize("貼った後")
        shoot(app, "45q7-写真の編集（くわしく・貼った後）")

        editPart(app, "photoEdit.board.back").tap()
        let steps = editPart(app, "photoEdit.more.steps")
        XCTAssertTrue(steps.waitForExistence(timeout: 5))
        steps.tap()
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "photoEdit.step."))
        XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 5), "これまでの手順が並ばない")
        XCTAssertTrue(rows.element(boundBy: 0).isSelected, "今の手に印が無い")
        sameSize("これまでの手順")
        shoot(app, "45q8-写真の編集（くわしく・これまでの手順）")
        rows.element(boundBy: 1).tap()
        XCTAssertTrue(waitForPredicate(rows.element(boundBy: 1), "isSelected == true", timeout: 5), "押した手まで戻らない")
        sameSize("手順を戻した後")

        editPart(app, "photoEdit.tab.adjust").tap()
        let exposure = editPart(app, "photoEdit.item.exposure")
        XCTAssertTrue(exposure.waitForExistence(timeout: 5), "札を押しても「…」の中身が閉じない")
        // 値は行の右の端（左右の余白 16 の内側に、幅 38 以上）
        tap(CGPoint(x: exposure.frame.maxX - 32, y: exposure.frame.midY), in: app)
        let entry = app.alerts.firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "値を押しても数字を入れる窓が出ない")
        entry.textFields.firstMatch.typeText("25")
        sameSize("数字の入力")
        shoot(app, "45q9-写真の編集（くわしく・数字の入力）")
        entry.buttons["決める"].tap()
        XCTAssertTrue(waitForPredicate(exposure, "value == %@", ["+25"], timeout: 5), "入れた数字にならない（\(String(describing: exposure.value))）")
        sameSize("数字を入れた後")
    }

    /// **幅 320pt の写真の編集**（いちばん狭い画面の幅。`-JPPreviewPhotoEditWidth`）。どちらの形でも切れない。いちばん大きい文字でも撮る
    /// （英語は撮らない。アプリは日本語で固定なので、端末の言葉を替えても同じ画面になる・`Locale.preferredAppLanguage`）。切り抜きの4つのボタンも幅の中に収まる
    func testCapturesPhotoEditNarrow() {
        for extra in [[], Self.largestText] {
            guard let app = openPhotoEdit(["-journey-photo-edit-mode", "simple", "-JPPreviewPhotoEditWidth", "320"] + extra) else { return }
            defer { app.terminate() }
            let state = "幅320\(extra.isEmpty ? "" : " AX5")"
            let window = app.windows.firstMatch.frame
            let area = CGRect(x: window.midX - 160, y: window.minY, width: 320, height: window.height)
            checkPhotoEditBars(app, in: area, "\(state) かんたん")
            shoot(app, "45k-写真の編集（\(state) かんたん）")
            editPart(app, "photoEdit.tab.adjust").tap()
            shoot(app, "45l-写真の編集（\(state) 明るさと色）")
            editPart(app, "photoEdit.mode.detailed").tap()
            let exposure = editPart(app, "photoEdit.item.exposure")
            XCTAssertTrue(exposure.waitForExistence(timeout: 5))
            checkPhotoEditBars(app, in: area, "\(state) くわしく")
            shoot(app, "45m-写真の編集（\(state) くわしく）")
            editPart(app, "photoEdit.tab.crop").tap()
            for name in ["右に回す", "左右反転", "縦横を入れ替え", "切り抜きと回転を元に戻す"] {
                let button = app.buttons[name].firstMatch
                XCTAssertTrue(button.waitForExistence(timeout: 5) && area.insetBy(dx: -0.5, dy: -0.5).contains(button.frame),
                              "\(state)の切り抜きで「\(name)」が画面の幅に収まらない（\(button.frame)）")
            }
            shoot(app, "45n-写真の編集（\(state) 切り抜き）")
        }
    }

    /// **写真の編集（AX5）**（追加の点検 4）。いちばん大きい文字でも、キャンセル、完了、切り替え、札が画面の中で押せて、写真の欄が潰れない。
    /// 上限（`PhotoEditView.typeLimit`）は大きくできない帯だけで、つまみの行は伸びる（名前と値が上の段に回る）
    func testCapturesPhotoEditLargestText() {
        guard let app = openPhotoEdit(["-journey-photo-edit-mode", "simple"] + Self.largestText) else { return }
        defer { app.terminate() }
        let window = app.windows.firstMatch.frame
        let photo = editPart(app, "photoEdit.photo")
        checkPhotoEditBars(app, in: window, "AX5")
        shoot(app, "45x-大きい文字 AX5（写真の編集・かんたん）")
        editPart(app, "photoEdit.mode.detailed").tap()
        editPart(app, "photoEdit.tab.adjust").tap()
        let exposure = editPart(app, "photoEdit.item.exposure")
        XCTAssertTrue(exposure.waitForExistence(timeout: 5) && window.contains(exposure.frame),
                      "AX5 で露出の行が画面の外（\(exposure.frame)）")
        // 写真が主役のまま（欄が潰れない）。道具の段が伸びても、写真の欄は画面の高さの 3 分の 1 以上
        XCTAssertTrue(photo.exists && photo.frame.height >= window.height / 3, "AX5 で写真の欄が潰れた（\(photo.frame)）")
        shoot(app, "45y-大きい文字 AX5（写真の編集・明るさ）")
        // 端の札は画面の外にあることがある。画面の外の札に `isHittable` を聞くと試験が落ちる（run 49217418776）ので、枠で見る
        for (tab, name) in [("color", "色"), ("effects", "効果"), ("crop", "切り抜き")] {
            let button = editPart(app, "photoEdit.tab.\(tab)")
            guard button.exists, window.contains(button.frame) else { continue }
            button.tap()
            if tab == "crop" { XCTAssertTrue(editPart(app, "photoEdit.crop").waitForExistence(timeout: 5), "切り抜きの枠が出ない") }
            shoot(app, "45z-大きい文字 AX5（写真の編集・\(name)）")
        }
    }

    /// **写真の詳細の撮影情報の升（AX5）**（追加の点検 4）。上限（xxxLarge）を外し、アクセシビリティの大きさでは2列ずつに
    /// 積む（`PhotoMetaLine.settingsRows`）。升が2列以下で、どれも画面の幅に入っているか。撮影情報の無い写真なら撮らずに抜ける
    func testCapturesDetailExifLargestText() {
        let app = launchTrunk(Self.largestText)
        defer { app.terminate() }
        let photo = app.buttons["feed.photo"].firstMatch
        var pushes = 0
        while !(photo.waitForExistence(timeout: 2) && photo.isHittable), pushes < 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard photo.exists, photo.isHittable else { return }
        photo.tap()
        let toggle = app.buttons["detail.exif.toggle"].firstMatch
        var downs = 0
        while !(toggle.exists && toggle.isHittable), downs < 10 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.8)
            downs += 1
        }
        guard toggle.exists, toggle.isHittable else { return }
        toggle.tap()
        Thread.sleep(forTimeInterval: 1)
        let cells = app.descendants(matching: .any).matching(identifier: "detail.exif.cell")
        guard cells.firstMatch.waitForExistence(timeout: 5) else { return }
        // 升が画面に入るまで少し送る
        if cells.count > 0, cells.element(boundBy: cells.count - 1).frame.maxY > app.windows.firstMatch.frame.maxY - 100 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        shoot(app, "20x-大きい文字 AX5（写真の詳細・撮影情報の升）")
        let window = app.windows.firstMatch.frame
        let frames = (0..<cells.count).map { cells.element(boundBy: $0).frame }
        let line = "measured detailExifAX5 count=\(frames.count) frames=\(frames)"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
        let columns = Set(frames.map { Int($0.minX.rounded()) }).count
        XCTAssertLessThanOrEqual(columns, 2, "AX5 なのに撮影情報の升が \(columns) 列に並んでいる（\(frames)）")
        for f in frames {
            XCTAssertTrue(f.minX >= window.minX - 0.5 && f.maxX <= window.maxX + 0.5, "撮影情報の升が画面の幅からはみ出す（\(f)）")
            XCTAssertGreaterThanOrEqual(f.width, window.width / 2 - 40, "撮影情報の升が狭すぎる（\(f)）")
        }
    }

    /// **ストーリーの「…」のシートと削除の確認（AX5）**（追加の点検 4）。上限（AX1）を外し、入りきらない大きさでは中だけ送る
    /// （`StoryViewerView.menuSheet`・`deleteConfirm`）。見本の「写真にしたストーリー」（`-JPPreviewKeptStory`）で開く。
    /// 🔴 **確認のボタンは押さない**。出なければ撮らずに抜ける。出たのに項目が画面の外・押せなければ落とす
    func testCapturesStoryMenuLargestText() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-JPSiteBaseURL", "https://journey-photo.com"]
        app.launchArguments += ["-JPUserApiBaseURL", "https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewUserId", Self.previewUserId]
        app.launchArguments += ["-foundingGift.done.\(Self.previewUserId)", "YES"]
        app.launchArguments += ["-JPPreviewKeptStory", "YES"]
        app.launchArguments += Self.largestText
        app.launch()
        defer { app.terminate() }
        agreeToTerms(app)
        let photo = app.buttons["feed.photo"].firstMatch
        var pushes = 0
        while !(photo.waitForExistence(timeout: 2) && photo.isHittable), pushes < 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard photo.exists, photo.isHittable else { return }
        photo.tap()
        let row = app.buttons["photo.storySource"].firstMatch
        var downs = 0
        while !(row.exists && row.isHittable), downs < 10 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.8)
            downs += 1
        }
        guard row.exists, row.isHittable else { return }
        row.tap()
        let more = app.buttons["story.viewer.more"].firstMatch
        guard more.waitForExistence(timeout: 10), more.isHittable else { return }
        more.tap()
        let delete = app.buttons["story.menu.delete"].firstMatch
        guard delete.waitForExistence(timeout: 5) else { return XCTFail("AX5 で「…」を押しても削除の項目が出ない") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "20n-大きい文字 AX5（ストーリーの「…」）")
        let window = app.windows.firstMatch.frame
        var swipes = 0
        while !(delete.isHittable && window.contains(delete.frame)), swipes < 4 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.8)
            swipes += 1
        }
        let line = "measured storyMenuAX5 delete=\(delete.frame) hittable=\(delete.isHittable) swipes=\(swipes) window=\(window)"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
        XCTAssertTrue(delete.isHittable && window.contains(delete.frame), "AX5 で「…」の削除が画面の中で押せない（\(delete.frame)）")
        guard delete.isHittable else { return }
        delete.tap()
        let withPhoto = app.buttons["story.delete.withPhoto"].firstMatch
        guard withPhoto.waitForExistence(timeout: 5) else { return XCTFail("AX5 で削除の確認が出ない") }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "20o-大きい文字 AX5（ストーリーの削除の確認）")
        let storyOnly = app.buttons["story.delete.storyOnly"].firstMatch
        var confirmSwipes = 0
        while !(storyOnly.isHittable && window.contains(storyOnly.frame)), confirmSwipes < 4 {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.8)
            confirmSwipes += 1
        }
        let line2 = "measured storyDeleteAX5 withPhoto=\(withPhoto.frame) storyOnly=\(storyOnly.frame) swipes=\(confirmSwipes)"
        print(line2)
        XCTContext.runActivity(named: line2) { _ in }
        XCTAssertTrue(storyOnly.isHittable && window.contains(storyOnly.frame), "AX5 で削除の確認の「ストーリーだけ削除」が押せない（\(storyOnly.frame)）")
    }

    /// **共有カードの書き出し画像**（2026-11-14 owner「SNS に載せる、はちゃんとデザイン壊れてないか厳しく確認して」）。
    /// 見本の画面（`-JPPreviewShareCards YES`・`ShareCardGalleryPreview`）で、5 の型 × 3つの比 × ふつう／長い中身の
    /// 書き出し画像を1枚ずつ撮る（画像の所だけ）。数で測る点検は単体テスト `ShareCardAuditTests`。出なければ撮らずに抜ける。
    /// 2026-11-19: 最後に、座標の無い写真（「金沢市, 石川県」・金沢市役所の位置にピン）を地図を描く帯の型 × 3つの比で撮る
    func testCapturesShareCardDesigns() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewShareCards", "YES"]
        app.launch()
        let label = app.staticTexts["shareCardGallery.label"].firstMatch
        let card = app.images["shareCardGallery.card"].firstMatch
        let next = app.buttons["shareCardGallery.next"].firstMatch
        guard label.waitForExistence(timeout: 30) else { return }
        var index = 0
        while index < 100 {
            let ready = NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@", "\(index) ", "ready")
            let done = XCTNSPredicateExpectation(predicate: ready, object: label)
            guard XCTWaiter().wait(for: [done], timeout: 30) == .completed, card.exists else { break }
            let name = label.label.split(separator: " ").dropFirst().first.map(String.init) ?? "\(index)"
            let shot = XCTAttachment(screenshot: card.screenshot())
            shot.name = String(format: "130-共有カード（%02d %@）", index, name)
            shot.lifetime = .keepAlways
            add(shot)
            guard next.isEnabled else { break }
            next.tap()
            index += 1
        }
        XCTAssertGreaterThanOrEqual(index, 1, "共有カードの見本が出ない")
    }

    /// **暦（差し色）の書き出し画像**（2026-11-18 owner「暦 差し色採用」）。見本の画面（`-JPPreviewKoyomi YES`・
    /// `KoyomiGalleryPreview`）で、写真の形（縦長 3:4・横長 3:2・正方形）のストーリーと、
    /// 南半球・長い撮影地の見本を1枚ずつ撮る（画像の所だけ）。数で測る点検は単体テスト `KoyomiCardTests`。出なければ撮らずに抜ける
    func testCapturesKoyomiShareCards() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewKoyomi", "YES"]
        app.launch()
        let label = app.staticTexts["koyomiGallery.label"].firstMatch
        let card = app.images["koyomiGallery.card"].firstMatch
        let next = app.buttons["koyomiGallery.next"].firstMatch
        guard label.waitForExistence(timeout: 30) else { return }
        var index = 0
        while index < 20 {
            let ready = NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@", "\(index) ", "ready")
            let done = XCTNSPredicateExpectation(predicate: ready, object: label)
            guard XCTWaiter().wait(for: [done], timeout: 30) == .completed, card.exists else { break }
            let parts = label.label.split(separator: " ").map(String.init)
            let name = parts.count > 2 ? "\(parts[1]) \(parts[2])" : "\(index)"
            print("measured [koyomi] \(label.label)")
            let shot = XCTAttachment(screenshot: card.screenshot())
            shot.name = String(format: "131-暦（%02d %@）", index, name)
            shot.lifetime = .keepAlways
            add(shot)
            guard next.isEnabled else { break }
            next.tap()
            index += 1
        }
        XCTAssertGreaterThanOrEqual(index, 1, "暦の見本が出ない")
    }

    /// **写真の色の書き出し画像**（2026-11-18 owner 採用）。見本の画面（`-JPPreviewPhotoColor YES`・
    /// `PhotoColorGalleryPreview`）で、写真の形（縦長 3:4・横長 3:2・正方形）× 置き場（ストーリー・投稿 4:5・1:1）と、
    /// 白い写真・黒い写真・撮影地の長い見本・ストーリーの縦長 9:16 を1枚ずつ撮る（画像の所だけ）。数で測る点検は単体テスト
    /// `ShareCardAuditTests.testPhotoColor…`・`PhotoColorCardTests`。出なければ撮らずに抜ける
    func testCapturesPhotoColorShareCards() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewPhotoColor", "YES"]
        app.launch()
        let label = app.staticTexts["photoColorGallery.label"].firstMatch
        let card = app.images["photoColorGallery.card"].firstMatch
        let next = app.buttons["photoColorGallery.next"].firstMatch
        guard label.waitForExistence(timeout: 30) else { return }
        var index = 0
        while index < 20 {
            let ready = NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@", "\(index) ", "ready")
            let done = XCTNSPredicateExpectation(predicate: ready, object: label)
            guard XCTWaiter().wait(for: [done], timeout: 30) == .completed, card.exists else { break }
            let parts = label.label.split(separator: " ").map(String.init)
            let name = parts.count > 2 ? "\(parts[1]) \(parts[2])" : "\(index)"
            print("measured [photocolor] \(label.label)")
            let shot = XCTAttachment(screenshot: card.screenshot())
            shot.name = String(format: "132-写真の色（%02d %@）", index, name)
            shot.lifetime = .keepAlways
            add(shot)
            guard next.isEnabled else { break }
            next.tap()
            index += 1
        }
        XCTAssertGreaterThanOrEqual(index, 1, "写真の色の見本が出ない")
    }

    /// **雑誌の書き出し画像**（2026-11-18 owner 採用）。見本の画面（`-JPPreviewMagazine YES`・`MagazineGalleryPreview`）で、
    /// 写真の形（縦長 3:4・横長 3:2・正方形）× 置き場（ストーリー・投稿 4:5・1:1）と、全面に敷く形・長い題・字の少ない見本を
    /// 1枚ずつ撮る（画像の所だけ）。数で測る点検は単体テスト `ShareCardAuditTests.testMagazine…`・`MagazineCardTests`。
    /// 出なければ撮らずに抜ける
    func testCapturesMagazineShareCards() {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPPreviewMagazine", "YES"]
        app.launch()
        let label = app.staticTexts["magazineGallery.label"].firstMatch
        let card = app.images["magazineGallery.card"].firstMatch
        let next = app.buttons["magazineGallery.next"].firstMatch
        guard label.waitForExistence(timeout: 30) else { return }
        var index = 0
        while index < 20 {
            let ready = NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@", "\(index) ", "ready")
            let done = XCTNSPredicateExpectation(predicate: ready, object: label)
            guard XCTWaiter().wait(for: [done], timeout: 30) == .completed, card.exists else { break }
            let parts = label.label.split(separator: " ").map(String.init)
            let name = parts.count > 2 ? "\(parts[1]) \(parts[2])" : "\(index)"
            print("measured [magazine] \(label.label)")
            let shot = XCTAttachment(screenshot: card.screenshot())
            shot.name = String(format: "133-雑誌（%02d %@）", index, name)
            shot.lifetime = .keepAlways
            add(shot)
            guard next.isEnabled else { break }
            next.tap()
            index += 1
        }
        XCTAssertGreaterThanOrEqual(index, 1, "雑誌の見本が出ない")
    }

    // MARK: - App Store の絵（見本の表示・2026-11-23 札 #604）

    /// App Store の絵を撮るときの「この人」（`StoreDemo.userId` と同じ・公開の利用者ではない見本の自分）
    private static let storeDemoUserId = "5d0e5d0e-0000-4000-8000-000000000001"

    /// **App Store の絵は見本の表示（`-JPStoreDemo YES`）だけで撮る**（CLAUDE.md「他人の写真は、その人のもの」・絶対）。
    /// 画像はアプリに入っている構図の作例写真（CC0）、文は作った見本。見本の間はネットワークから何も読まない
    /// （`StoreDemo`・`PreviewBackend.handles`）。本番の向き先（`-JPSiteBaseURL` など）と実在の利用者（`previewUserId`）は渡さない。
    /// `Tools/store-screenshots.py --check-demo` が、`STORE_TESTS` の試験がこれで起動していることを見る
    private func launchStoreDemo(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication.jp()
        app.launchArguments += ["-legal.consent.version", "0"]
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launchArguments += ["-JPStoreDemo", "YES"]
        app.launchArguments += ["-JPPreviewStories", "YES", "-JPPreviewDM", "YES"]
        app.launchArguments += ["-JPPreviewDisplayName", "わたしの旅"]
        app.launchArguments += ["-foundingGift.done.\(Self.storeDemoUserId)", "YES"]
        app.launchArguments += ["-story.captionHintShown", "YES"]
        app.launchArguments += extra
        let launched = Date()
        app.launch()
        agreeToTerms(app, since: launched)
        return app
    }

    /// **画面の絵が出るまで待つ**（読み込み中の輪が画面から消えるまで・2026-11-23 Mac run 1736）。run 1736 は写真の詳細・
    /// 観光スポットの頁の上の絵・DM の写真が読み込み中の輪のまま撮れていた。出なければ落とす（ストアに読み込み中の絵を出さない）
    @discardableResult
    private func waitForImages(_ app: XCUIApplication, _ step: String, timeout: TimeInterval = 20) -> Bool {
        let none = NSPredicate(format: "count == 0")
        let done = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: none, object: app.activityIndicators)],
                                  timeout: timeout) == .completed
        if !done { unreached(app, "\(step)の絵が読み込み中のまま（読み込み中の輪 \(app.activityIndicators.count) 個）") }
        return done
    }

    /// 1 ホーム（みんなの写真の1本の並び）と 7 写真の詳細（1枚目）
    func testStoreDemoHomeAndDetail() {
        let app = launchStoreDemo()
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20) else { return unreached(app, "タブ") }
        tabBar.buttons.element(boundBy: 0).tap()
        let firstPhoto = app.buttons["feed.photo"].firstMatch
        guard firstPhoto.waitForExistence(timeout: 20) else { return unreached(app, "ホームの写真", probes: ["feed.photo"]) }
        // 写真が読み込まれるのを待つ（見本の画像は端末の中から来るが、縮めて展開するのに少しかかる）
        guard waitForImages(app, "ホーム") else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "10-ホーム")
        var pushes = 0
        while !firstPhoto.isHittable, pushes < 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            Thread.sleep(forTimeInterval: 1)
            pushes += 1
        }
        guard firstPhoto.isHittable else { return unreached(app, "ホームの1枚目が押せない") }
        firstPhoto.tap()
        guard app.buttons["photo.like"].firstMatch.waitForExistence(timeout: 15) else {
            return unreached(app, "写真の詳細", probes: ["photo.like"])
        }
        guard waitForImages(app, "写真の詳細") else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "20-写真の詳細")
    }

    /// 2 AI に頼む（問いと答え・2026-11-23 owner「AIに頼むって文字ないような」）。見本の AI（`-JPAskFixture`・端末の中で答える・
    /// サーバーへは送らない・同意済み扱い）が、見本の観光スポット（京都の3か所・同梱の写真）から選ぶ。画面は実機と同じ（回数の1行も出る）
    func testStoreDemoAsk() {
        let app = launchStoreDemo(["-JPAskFixture", "YES"])
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20) else { return unreached(app, "タブ") }
        tabBar.buttons.element(boundBy: 0).tap()
        // 頼む言葉は `StoreDemo.askQuestion` と同じ（単体テストが同じ言葉で答えを確かめる）
        guard openAskScreen(app), askViaSendButton(app, "京都で写真がきれいに撮れる所を教えて") else { return }
        let card = app.descendants(matching: .any)["search.ask.card"].firstMatch
        guard card.waitForExistence(timeout: 15) else { return unreached(app, "AI の答えの札", probes: ["search.ask.card"]) }
        if app.keyboards.count > 0 {
            app.typeText("\n")
            _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 0"), object: app.keyboards)],
                               timeout: 5)
        }
        guard waitForImages(app, "AI に頼むの答え") else { return }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "90-ストア・AI に頼む（答え）")
    }

    /// 2 観光スポットの頁（作例と光の時刻）。地図の「スポット」の一覧から、見本の伏見稲荷大社を開く
    func testStoreDemoSpot() {
        let app = launchStoreDemo()
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 3 else { return unreached(app, "タブ") }
        // 現在地は京都（見本の観光スポットが近くに並ぶ）
        if #available(iOS 16.4, *) {
            XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 34.9858, longitude: 135.7588))
        }
        tabBar.buttons.element(boundBy: 3).tap()
        answerLocationPrompt()
        let spots = app.buttons["map.listButton"].firstMatch
        guard spots.waitForExistence(timeout: 15) else { return unreached(app, "地図の「リストで見る」", probes: ["map.listButton"]) }
        spots.tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier == 'map.spotRow' AND label CONTAINS %@", "伏見稲荷大社")).firstMatch
        guard row.waitForExistence(timeout: 15) else { return unreached(app, "見本の観光スポットの行", probes: ["map.spotRow"]) }
        if !row.isHittable { app.swipeUp() }
        row.tap()
        let named = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "伏見稲荷大社")).firstMatch
        guard named.waitForExistence(timeout: 15) else { return unreached(app, "観光スポットの頁") }
        // 一覧のシートは下の半分の高さで開く。そのまま撮ると、後ろの地図の「撮影地の分かる写真がありません」が写り、
        // 中型では頁の名前が下で切れる（2026-12-25 run 2774）。いちばん上まで引き上げてから撮る
        let bar = app.navigationBars["伏見稲荷大社"].firstMatch
        guard bar.waitForExistence(timeout: 10) else { return unreached(app, "観光スポットの頁の上のバー", probes: ["spot.official.share"]) }
        waitUntilStill(bar)
        // バーを払う形は、バーの高さの分しか指が動かず上がらなかった（run 2778）。シートのつまみを押すと1段高くなる
        let grabber = app.buttons["シートグラバー"].firstMatch
        guard grabber.waitForExistence(timeout: 5) else { return unreached(app, "シートのつまみ") }
        for _ in 0..<2 where bar.frame.midY > app.frame.height * 0.25 {
            grabber.tap()
            pollUntil(timeout: 5, what: "シートが上まで上がる") { bar.frame.midY <= app.frame.height * 0.25 }
            waitUntilStill(bar)
        }
        guard bar.frame.midY <= app.frame.height * 0.25 else {
            return unreached(app, "観光スポットの頁を上まで引き上げる（上のバー \(bar.frame)）")
        }
        guard waitForImages(app, "観光スポットの頁") else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "70-ストア・撮影スポット（伏見稲荷大社）")
    }

    /// 3 旅行プラン（仲間と共有・日程）。見本のプラン（`-JPTripPlanFixture`・`-JPTripShareFixture`）。見本の表示では
    /// 見本の観光スポット4か所で組んだ「京都と富士山の旅」（`StoreDemo.tripPlan`）
    func testStoreDemoTripPlan() {
        let app = launchStoreDemo(["-JPTripPlanFixture", "YES", "-JPTripShareFixture", "YES"])
        guard openTripsRow(app, "trips.plans") else { return unreached(app, "旅行プランの一覧") }
        let plan = app.descendants(matching: .any).matching(identifier: "trips.plan")
            .matching(NSPredicate(format: "label CONTAINS %@", "京都と富士山")).firstMatch
        guard plan.waitForExistence(timeout: 10) else { return unreached(app, "見本の京都と富士山のプラン") }
        plan.tap()
        guard app.descendants(matching: .any)["tripShare.strip"].firstMatch.waitForExistence(timeout: 15) else {
            return unreached(app, "旅行プランの頁", probes: ["tripShare.strip"])
        }
        // 「移動の目安を調べています」のまま撮らない（run 2778 の大型）。見えている区間の全部に時間が出るまで待つ
        let legs = app.buttons.matching(identifier: "trip.leg")
        let bottom = app.tabBars.firstMatch.frame.minY
        guard pollUntil(timeout: 25, interval: 0.5, what: "移動の目安が出る", {
            let shown = legs.allElementsBoundByIndex.filter { $0.frame.minY < bottom }
            return !shown.isEmpty && shown.allSatisfy { $0.label.contains("分") }
        }) else { return unreached(app, "旅行プランの移動の目安", probes: ["trip.leg"]) }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "66c-旅行プラン（仲間と共有・日程）")
    }

    /// 4 投稿（写真の編集の入口）。見本の1枚（同梱の構図の作例写真・`-JPPreviewUploadSample`）を選んだ状態。
    /// 撮影地の候補（最近使った撮影地）は入れない（写真と合わない場所の名前を並べない）
    func testStoreDemoUpload() {
        let app = launchStoreDemo(["-JPPreviewUploadSample", "YES"])
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return unreached(app, "タブ") }
        tabBar.buttons.element(boundBy: 2).tap()
        let thumb = app.buttons["upload.thumb.0"].firstMatch
        guard thumb.waitForExistence(timeout: 20) else { return unreached(app, "投稿の写真", probes: ["upload.thumb.0"]) }
        Thread.sleep(forTimeInterval: 2)
        // 下の欄が止まってから撮る（「写真を押すと編集できます」の案内は `XCUIApplication.jp` が出さない）
        waitUntilStill(thumb)
        shoot(app, "42-投稿（写真の編集の入口）")
    }

    /// 5 ストーリー（曲の札）。見本の写真と見本の曲（同梱の画像・通信しない・`-JPPreviewStorySong`）
    func testStoreDemoStorySong() {
        let app = launchStoreDemo(["-JPPreviewStorySong", "YES", "-story.songSticker.style", "glass"])
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 2 else { return unreached(app, "タブ") }
        tabBar.buttons.element(boundBy: 2).tap()
        let toStory = app.buttons["post.choice.story"].firstMatch
        guard toStory.waitForExistence(timeout: 10), toStory.isHittable else { return unreached(app, "ストーリーの入口", probes: ["post.choice.story"]) }
        toStory.tap()
        guard app.descendants(matching: .any)["story.songSticker"].firstMatch.waitForExistence(timeout: 20) else {
            return unreached(app, "曲の札", probes: ["story.songSticker"])
        }
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "62a-ストーリーの曲の札（A ガラスの札）")
    }

    /// 6 メッセージ（会話）。見本の会話（`-JPPreviewDM`）の1人目（見本の表示では「京めぐり」）。写真の通は見本の写真、スポットの札は見本の観光スポット
    func testStoreDemoMessages() {
        let app = launchStoreDemo()
        guard app.tabBars.firstMatch.waitForExistence(timeout: 20) else { return unreached(app, "タブ") }
        let bubble = app.buttons["header.messages"].firstMatch
        guard bubble.waitForExistence(timeout: 20) else { return unreached(app, "メッセージの入口", probes: ["header.messages"]) }
        bubble.tap()
        guard app.descendants(matching: .any)["dm.inbox"].firstMatch.waitForExistence(timeout: 15) else {
            return unreached(app, "受信箱", probes: ["dm.inbox"])
        }
        // 見本の表示では1人目は「京めぐり」（`StoreDemo.dmPeer`）
        guard openThread(app, named: "京めぐり") else { return unreached(app, "見本の会話") }
        guard waitForImages(app, "メッセージの会話") else { return }
        Thread.sleep(forTimeInterval: 1)
        shoot(app, "86m4-メッセージ（会話）")
    }

    /// 審査用: Pro の案内（`-JPPreviewPaywall`）。上の写真は見本の一覧から選ばれる
    func testStoreDemoProPaywall() {
        let app = launchStoreDemo(["-JPPreviewPaywall", "YES"])
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 20), tabBar.buttons.count > 4 else { return unreached(app, "タブ") }
        tabBar.buttons.element(boundBy: 4).tap()
        guard app.buttons["paywall.purchase"].firstMatch.waitForExistence(timeout: 20) else {
            return unreached(app, "Pro の案内", probes: ["paywall.purchase"])
        }
        Thread.sleep(forTimeInterval: 10)
        shoot(app, "81-Pro の案内")
    }
}

/// 開いた一冊の終わりの所の前と次の一冊を押す試験の手順（`testTripBookNeighborSameYearAndBackToShelf`・`testTripBookNeighborOtherYear`）。
/// 落ちたときに原因が分かるよう、本を開く道の値（blocked・stage・presented・opening・handoff・links）を `measured` の行に出す
@MainActor
private struct TripBookNeighborDriver {
    let app: XCUIApplication
    let shelf: ScreenshotTests

    /// 事実取り（`trips.slide.probe`）の1つの値
    func probe(_ key: String) -> String {
        shelf.shelfProbeLine(app).split(separator: ";").first { $0.hasPrefix("\(key)=") }.map { String($0.dropFirst(key.count + 1)) } ?? "?"
    }

    func facts() -> String {
        "blocked=\(probe("blocked")) stage=\(probe("stage")) presented=\(probe("presented")) opening=\(probe("opening"))"
            + " handoff=\(probe("handoff")) links=\(probe("links"))"
    }

    /// 上のバーの題（バーの識別子と、バーの中の文）。表紙を読んでいる間、バーの題は透明で読み上げから外れる
    func barTitle() -> String {
        let bar = app.navigationBars.firstMatch
        guard bar.exists else { return "バー無し" }
        return "bar.id=\(bar.identifier) bar.texts=\(bar.staticTexts.allElementsBoundByIndex.map(\.label))"
    }

    /// 開いた一冊の表紙の題（見出しの文がちょうど `title` の文）が在るか
    func coverShows(_ title: String) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "label == %@", title)).firstMatch.exists
    }

    /// 一冊が開き切ったか: 事実取りの開く段階が「pushed」で、開く先が `before` から替わった（見本の id は
    /// `posted-preview-shelf-<番号>`・`posted-preview-states-<番号>`）。
    /// 2026-12-10（Mac run 2272）: 開いていたのに、数字の段（`trips.stats`）を 15 秒待っても見つけられず「開けない」と判定した。
    /// 開いたかは事実取りの値で見て、題は表紙の見出しで確かめる
    func pushed(after before: String) -> Bool {
        let presented = probe("presented")
        return probe("stage") == "pushed" && presented != "-" && presented != "?" && presented != before
    }

    /// 開いた一冊が `title` の一冊かを確かめ、見分けに使った値を出す
    func confirmTitle(_ step: String, _ title: String) -> Bool {
        let started = Date()
        var shown = coverShows(title)
        while !shown, Date().timeIntervalSince(started) < 15 {
            Thread.sleep(forTimeInterval: 0.5)
            shown = coverShows(title)
        }
        print("measured tripBookNeighbor \(step) title=\(title) 表紙の題が在る=\(shown) 待った=\(Int(Date().timeIntervalSince(started) * 1000))ms"
              + " \(barTitle()) \(facts())")
        if !shown {
            // 題を含む文（表紙の題の形が違うときに分かるように）
            let near = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", title)).allElementsBoundByIndex.prefix(6).map(\.label)
            XCTFail("\(step): 開いた一冊の表紙に「\(title)」の題が無い（題を含む文 \(near)）: \(barTitle()) \(facts())")
        }
        return shown
    }

    /// 棚で読み上げの題に `titled` を含む背を押して開き、開いた一冊の題（背の読み上げ「旅、題、年月、枚数」の2つ目）を確かめる
    func open(titled: String, step: String) -> Bool {
        let before = probe("presented")
        // 題は開く前に背の読み上げから取る（開いたあとは棚の背が画面の木から外れる。まだ組まれていない背なら `titled` のまま）
        _ = app.descendants(matching: .any)["trips.book"].firstMatch.waitForExistence(timeout: 20)
        let spine = app.descendants(matching: .any).matching(identifier: "trips.book").allElementsBoundByIndex
            .first { $0.label.contains(titled) }
        let parts = spine?.label.components(separatedBy: "、") ?? []
        let title = parts.count > 1 ? parts[1] : titled
        guard shelf.openBook(app, titled: titled, opened: { pushed(after: before) }) else {
            XCTFail("\(step): 「\(titled)」の一冊を開けない: \(facts()) \(barTitle())")
            return false
        }
        Thread.sleep(forTimeInterval: 1.5)
        return confirmTitle(step, title)
    }

    /// いま見えている日の見出し（id と上端）と、いまの日の表示
    func readingPosition() -> String {
        let heads = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'trips.day.'")).allElementsBoundByIndex
            .filter { $0.exists && $0.frame.height > 0 }.map { "\($0.identifier)@\(Int($0.frame.minY))" }
        let pill = app.descendants(matching: .any)["trips.dayPill"].firstMatch
        return "最後に見えた日の見出し=\(heads.last ?? "無し") 見出し=\(heads) いまの日の表示=\(pill.exists ? pill.label : "無し")"
    }

    /// 開いている一冊の終わりの所（「棚に戻る」が押せる所）まで送る。
    /// 2026-12-10（Mac run 2265）: 写真の多い一冊は、ふつうの払い 15 回では届かなかった。終わりの所（`trips.colophon`）が見えるまでは
    /// 速く払い、見えたらふつうに払う。届かなかったら、払った回数・いまの日の表示・最後に見えた日の見出しを `measured` に出す。
    /// 2026-12-10（Mac run 2273）: 「棚に戻る」が下の帯（「この一冊を送る」）の裏に入っていても `isHittable` は真になる。
    /// **「棚に戻る」の下端が下の帯の上端より上に来るまで**送る
    func scrollToEnd(_ step: String) -> Bool {
        let back = app.buttons["trips.backToShelf"].firstMatch
        let colophon = app.descendants(matching: .any)["trips.colophon"].firstMatch
        let window = app.windows.firstMatch.frame
        // 終わりの所は遅延でない並びにあり、画面の外でも木に在る。**画面の中に上端が来たか**で見る
        func colophonShown() -> Bool { colophon.exists && colophon.frame.minY < window.maxY }
        // 下の帯の上端（投稿した一冊は「この一冊を送る」、端末の一冊は「この旅の写真を投稿する」。無ければ下のタブの分を空ける）
        func barTop() -> CGFloat {
            for id in ["trips.share", "trips.devicePost"] {
                let button = app.buttons[id].firstMatch
                if button.exists, button.frame.height > 0 { return button.frame.minY - 12 }
            }
            return window.maxY - 100
        }
        func backClear() -> Bool { back.exists && back.isHittable && back.frame.maxY < barTop() }
        var pushes = 0
        while !backClear(), pushes < 60 {
            if colophonShown() {
                app.swipeUp()
            } else {
                app.swipeUp(velocity: .fast)
            }
            Thread.sleep(forTimeInterval: 0.6)
            pushes += 1
        }
        let reached = backClear()
        let shown = colophonShown()
        print("measured tripBookNeighbor \(step) scroll pushes=\(pushes) reached=\(reached) 終わりの所が見えた=\(shown)"
              + " 終わりの所の上端=\(colophon.exists ? "\(Int(colophon.frame.minY))" : "無し")"
              + " 棚に戻るの枠=\(back.exists ? "\(back.frame)" : "無し") 下の帯の上端=\(Int(barTop())) \(readingPosition())")
        if !reached {
            XCTFail("\(step): \(pushes) 回払っても終わりの所の「棚に戻る」に届かない（終わりの所 \(shown ? "見えた" : "見えない")）: \(readingPosition())")
        }
        return reached
    }

    /// 開いている一冊の終わりの所まで送り、`label`（「前の一冊」「次の一冊」）の札を押して、札の題の一冊が開くのを確かめる
    func turn(to label: String, step: String) -> Bool {
        guard scrollToEnd(step) else { return false }
        Thread.sleep(forTimeInterval: 1)
        let cards = app.buttons.matching(identifier: "trips.neighbor").allElementsBoundByIndex
        print("measured tripBookNeighbor \(step) cards=\(cards.map(\.label)) \(facts())")
        guard let card = cards.first(where: { $0.label.hasPrefix(label) }), card.isHittable else {
            XCTFail("\(step): 「\(label)」の札が無いか押せない（札 \(cards.map(\.label))）")
            return false
        }
        // 読み上げ「前の一冊　旅、題、年月、枚数」の2つ目が題
        let parts = card.label.components(separatedBy: "、")
        let title = parts.count > 1 ? parts[1] : card.label
        let before = probe("presented")
        card.tap()
        // 今の一冊が棚へ閉じ（約 0.4 秒）、頁が外れてから、選んだ一冊が開く（約 0.4 秒）
        let started = Date()
        var opened = false
        while Date().timeIntervalSince(started) < 30 {
            if pushed(after: before) { opened = true; break }
            Thread.sleep(forTimeInterval: 0.3)
        }
        print("measured tripBookNeighbor \(step) tapped=\(title) before=\(before) opened=\(opened)"
              + " 待った=\(Int(Date().timeIntervalSince(started) * 1000))ms \(facts())")
        guard opened else {
            XCTFail("\(step): 「\(label)」（\(title)）を押しても、その一冊が開かない（前に開いていた \(before)）: \(facts()) \(shelf.shelfOpenFacts(app))")
            return false
        }
        Thread.sleep(forTimeInterval: 1)
        return confirmTitle(step, title)
    }

    /// 棚へ戻ったか: 棚の背（`trips.book`）が出て、開く段階が idle（表紙が背の所へ閉じ切った）。押しが届いたか（links）も出す
    func expectShelf(step: String, after action: String) {
        let spine = app.descendants(matching: .any)["trips.book"].firstMatch
        let shown = spine.waitForExistence(timeout: 10)
        let started = Date()
        while probe("stage") != "idle", Date().timeIntervalSince(started) < 5 {
            Thread.sleep(forTimeInterval: 0.3)
        }
        print("measured tripBookNeighbor \(step) 棚の背=\(shown ? "出た" : "無い")"
              + " 共有の画面=\(app.otherElements["ActivityListView"].exists ? "出た" : "無い") \(facts())")
        XCTAssertTrue(shown, "\(action)で棚へ戻らない（棚の背が出ない）: \(facts())")
        XCTAssertEqual(probe("stage"), "idle", "\(action)のあと、表紙が背の所へ閉じ切らない: \(facts())")
    }
}
