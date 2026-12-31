import XCTest
import Darwin

/// UI テストの共通の基（札 #681「UI テストが前のアプリの終わりに気づかず Failed to terminate で落ちる」）。
///
/// run 1696 の数字: 前の試験のアプリ（pid 53045）は、閉じろと言われて 5 秒以内に消えていた（見張り `Tools/hang-sample.sh`）。
/// それでも次の試験の `app.launch()` が「前のアプリを閉じる」仕事で約 60 秒待ち、「Failed to terminate」で落とした。
/// XCTest が、前のアプリの終わりに気づいていない。2026-11-21 は run 1677・1681・1683・1696 で、落ちる試験は毎回ちがった。
///
/// - **自分の試験で起動したアプリは、自分の試験の終わりに閉じる。** `XCUIApplication.jp()` が作ったアプリを覚え、
///   試験の後始末（teardown block）で `terminate()` し、`wait(for: .notRunning, timeout: 15)` で止まったことを確かめる。
///   次の試験の `launch()` に、前のアプリを閉じる仕事を残さない
/// - **「閉じられない」で落ちたときは、本当に残っているかを見てから決める**（失敗を見込む印で隠さない）。
///   失敗の文の pid が本当に無いか（`kill(pid, 0)` が ESRCH）を最大 15 秒待って確かめ、無ければ失敗にしない
///   （`measured [terminate]` の行を残す）。残っていれば今までどおり失敗にする（本当に固まったアプリは見逃さない）。
///   run 1681 では、自分の試験の終わりの `app.terminate()` で同じ失敗が出た。この扱いはその回も覆う
/// - pid を調べられない（`kill` が ESRCH 以外で断る）ときは「残っている」と見て、今までどおり失敗にする（安全側）
///
/// 2026-11-25 判断（Swift 6）: **UI テストはメインアクタの上で書く。** Xcode 27 の XCTest は `XCUIApplication`・
/// `XCUIElement` をメインアクタに置いた。XCTest は同期の試験をメインスレッドで走らせるので、試験のクラスを
/// `@MainActor` にしても動きは変わらない。この基に付ければ、子の試験のクラスはみな同じになる。
/// XCTestCase から受け継いだ口（`setUp`・`invokeTest`・`record`）は、元の宣言のとおりアクタに属さない
@MainActor
class JPUITestCase: XCTestCase {

    /// いま走っている試験（`XCUIApplication.jp()` が後始末を付ける先）
    nonisolated(unsafe) static weak var running: JPUITestCase?

    nonisolated override func invokeTest() {
        JPUITestCase.running = self
        defer { if JPUITestCase.running === self { JPUITestCase.running = nil } }
        super.invokeTest()
    }

    static let previewUserId = XCUIApplication.previewUserId

    /// 下の高さのシートの中の当たりの下限。浮いたシートは 0.9636 倍に縮んで描かれ、画面の上の大きさで当たりが決まる。
    /// アプリは 46pt で組む（46 × 0.9636 = 44.3）ので、縮んだあとの値で 43.5 以上を見る
    static let sheetTapFloor: CGFloat = 43.5

    /// 下の高さのシートの中の押せる部品の当たりを確かめ、値をログに出す（`measured [sheet-tap]`）
    func assertSheetTap(_ element: XCUIElement, _ name: String, width: Bool = false,
                        file: StaticString = #filePath, line: UInt = #line) {
        let frame = element.frame
        print("measured [sheet-tap] \(name) h=\(frame.height) w=\(frame.width)")
        XCTAssertGreaterThanOrEqual(frame.height, Self.sheetTapFloor,
                                    "\(name) の当たりが縮んだあと 43.5pt 未満（高さ \(frame.height)）", file: file, line: line)
        if width {
            XCTAssertGreaterThanOrEqual(frame.width, Self.sheetTapFloor,
                                        "\(name) の当たりが縮んだあと 43.5pt 未満（幅 \(frame.width)）", file: file, line: line)
        }
    }

    /// 主スレッドの積みを 0.3 秒ごとにファイルへ書かせ（`-JPMainSampleFile`・`PerfMainSampler`・Debug のみ）、試験の
    /// 終わりに、返事が遅かった行を同じ積みごとに数えてログへ出す（`measured [main-stall]`）。起動の前に呼ぶ。画面の
    /// 木が取れないほど主スレッドが塞がっていても読める
    func logMainStalls(_ app: XCUIApplication, _ name: String) {
        let path = ScreenshotTests.mainSamplePath(name)
        app.launchArguments += ["-JPPreviewPerfProbe", "YES", "-JPMainSampleFile", path]
        addTeardownBlock {
            let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
            let lines = PerfMainTraceLine.lines(text)
            let slow = lines.filter(\.isSlow)
            print("measured [main-stall] \(name) 行=\(lines.count) 遅い行=\(slow.count)")
            var stacks: [String: (count: Int, first: String)] = [:]
            for line in slow {
                let head = line.frames.prefix(2).map { String($0.prefix(90)) }
                let own = line.frames.filter { $0.hasPrefix("JourneyPhoto") }.prefix(6).map { String($0.prefix(110)) }
                let wall = line.raw.components(separatedBy: " wall=").dropFirst().first?.prefix(12) ?? "-"
                stacks[(head + ["…"] + own).joined(separator: " ; "), default: (0, String(wall))].count += 1
            }
            for (stack, seen) in stacks.sorted(by: { $0.value.count > $1.value.count }).prefix(25) {
                print("measured [main-stall] \(name) \(seen.count)回 初め=\(seen.first) \(stack)")
            }
        }
    }

    /// `jp()` が作ったアプリを、この試験の終わりに閉じる
    func closeAtEnd(_ app: XCUIApplication) {
        addTeardownBlock { JPAppClose.close(app) }
    }

    nonisolated override func record(_ issue: XCTIssue) {
        if let pid = JPAppClose.staleTerminatePid(issue.compactDescription) {
            if JPAppClose.waitGone(pid: pid, timeout: JPAppClose.goneTimeout) {
                print("measured [terminate] pid=\(pid) XCTest は閉じられないと言ったが、アプリはもう無い。失敗にしない（札 #681）")
                return
            }
            print("measured [terminate] pid=\(pid) 閉じられず、まだ残っている。失敗にする")
        }
        super.record(issue)
    }
}

// MARK: - 起動、下のタブ、送り、残す絵と字

extension JPUITestCase {

    /// 起動して、規約の画面が出たら同意する
    func launchAndAgree(_ app: XCUIApplication, timeout: TimeInterval = 30) {
        app.launch()
        let agree = app.buttons["legal.agree"]
        if agree.waitForExistence(timeout: timeout) { agree.tap() }
    }

    /// 下の帯の `index` 番目（0 から）を押す。帯が出なければ false（落とすか抜けるかは呼ぶ側が決める）
    func openTab(_ app: XCUIApplication, _ index: Int, timeout: TimeInterval = 20) -> Bool {
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: timeout), tabBar.buttons.count > index else { return false }
        tabBar.buttons.element(boundBy: index).tap()
        return true
    }

    /// 積んだ画面から1つ戻る。標準の戻るボタン → 見出しのボタン（`header.*`）を除いた最初のボタン → 左端から払う、の順。
    /// 🔴 `navigationBars.buttons.element(boundBy: 0)` で戻らない。下に残っている画面の帯のボタンもまとめて数えられ、
    /// 1番目がお知らせのベルになって、開いた札が次の画面をふさぐ
    func goBack(_ app: XCUIApplication) {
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

    /// `ready` が成り立つまで、画面を上へ払って送る（多くて `limit` 回、毎回 `pause` 秒あける）。
    /// 届いたかは返さない。送ったあとに呼ぶ側が確かめる
    func swipeUp(_ app: XCUIApplication, upTo limit: Int, pause: TimeInterval = 0, until ready: () -> Bool) {
        var pushes = 0
        while !ready(), pushes < limit {
            pushes += 1
            app.swipeUp()
            Thread.sleep(forTimeInterval: pause)
        }
    }

    /// `swipeUp` の、短い引きで少しずつ送る形（払うと行き過ぎて、目当てが画面の外へ抜ける所で使う）。
    /// `from` と `to` は画面の高さの割合
    func dragUp(_ app: XCUIApplication, from: CGFloat, to: CGFloat, upTo limit: Int, pause: TimeInterval = 0,
                until ready: () -> Bool) {
        var pushes = 0
        while !ready(), pushes < limit {
            pushes += 1
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
            start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)))
            Thread.sleep(forTimeInterval: pause)
        }
    }

    /// 画面（または部品）の絵を残す。`name` は `Tools/export-screenshots.sh` が絵を取り出す名前
    func shoot(_ element: XCUIElement, _ name: String) {
        keep(XCTAttachment(screenshot: element.screenshot()), name)
    }

    /// ログと、試験の記録（xcresult の段）の両方に1行残す
    func logLine(_ line: String) {
        print(line)
        XCTContext.runActivity(named: line) { _ in }
    }

    /// 字を添付に残す
    func attach(_ text: String, as name: String) {
        keep(XCTAttachment(string: text), name)
    }

    /// 既定は「落ちた時だけ残す」なので、緑の回にも残るように `.keepAlways` にする
    private func keep(_ attachment: XCTAttachment, _ name: String) {
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

// MARK: - 待つ道具と、メニューやシートを閉じる道具（2026-12-17・札 #961）

/// UI テストの「決まった時間を眠る」と「画面の割合で決め打ちした座標」を、この道具に替える。同じ日に、長押しの
/// メニューを閉じる決め打ちの座標（`withNormalizedOffset(dx: 0.5, dy: 0.08)`）が、375pt の iPhone SE ではメニューの中に
/// 入り、「一覧」が押せずに落ちた。
/// - **待つ道具は、上限の秒で必ず終わる。** 条件が成り立った瞬間に返る（成り立っていれば待たない）。眠る時間を固定しない。
///   上限は「この条件が通常かかる時間の数倍」にし、通すために延ばさない
/// - **閉じる道具は、画面の大きさに頼らない。** 閉じたい部品の枠を避けた外の帯の中心を、広い順に押し、閉じたかを毎回確かめる
/// - 数は `Tools/ui-test-ratchet.json` で見張る（増えると `Tools/check-config.py` が NG。減らしたら基準値も下げる）
extension JPUITestCase {

    /// 条件が成り立つまで待つ。成り立てば true、`timeout` 秒たっても成り立たなければ false。
    /// 間隔をあける間も XCTest の待ちの仕組み（`XCTWaiter`）を通すので、固定の眠りではない。
    /// **条件の関数が1回かかる時間は上限に含まれない**（画面を読む条件は1回に数百ミリ秒かかり、その分、上限を超えて返ることがある）。
    /// 時間切れは失敗にしない（戻り値で呼ぶ側が決める）が、何を待って切れたかを `measured [timeout]` の行に残す（記録に原因が残る）
    @discardableResult
    func pollUntil(timeout: TimeInterval = 10, interval: TimeInterval = 0.1, what: String? = nil,
                   file: StaticString = #fileID, line: UInt = #line, _ condition: () -> Bool) -> Bool {
        let ok = poll(timeout: timeout, interval: interval, condition)
        if !ok { print("measured [timeout] \(timeout) 秒待っても成り立たない: \(what ?? "(条件の名前なし)") at \(file):\(line)") }
        return ok
    }

    /// `pollUntil` の中身（時間切れを記録しない。`holdsFor` は時間切れが成功なのでこちらを使う）
    private func poll(timeout: TimeInterval, interval: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            if condition() { return true }
            if Date() >= deadline { return false }
            let pace = XCTestExpectation(description: "poll")
            pace.isInverted = true
            _ = XCTWaiter().wait(for: [pace], timeout: min(interval, max(0.01, deadline.timeIntervalSinceNow)))
        }
    }

    /// `element` が `predicate`（例: `"exists == true"`、`"label CONTAINS %@"`）を満たすまで待つ。時間切れは false（記録に残す）
    @discardableResult
    func waitForPredicate(_ element: XCUIElement, _ predicate: String, _ args: [Any] = [],
                          timeout: TimeInterval = 15, file: StaticString = #fileID, line: UInt = #line) -> Bool {
        let p = NSPredicate(format: predicate, argumentArray: args)
        let ok = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: p, object: element)],
                                  timeout: timeout) == .completed
        if !ok { print("measured [timeout] \(timeout) 秒待っても \(predicate) にならない: \(element) at \(file):\(line)") }
        return ok
    }

    /// `element` が画面から消えるまで待つ。時間切れは false（記録に残す）
    @discardableResult
    func waitUntilGone(_ element: XCUIElement, timeout: TimeInterval = 10,
                       file: StaticString = #fileID, line: UInt = #line) -> Bool {
        pollUntil(timeout: timeout, what: "消える \(element)", file: file, line: line) { !element.exists }
    }

    /// `element` の枠が動き終わるまで待つ（出てくる動き、シートの上がり、スクロールの慣性のあと）。
    /// 連続した `stablePolls` 回、枠が同じなら止まったと見る。止まれば true、上限までに止まらなければ false（記録に残す）。
    /// `orGone` を true にすると、部品が消えたときも「動き終わった」と見る（払って閉じる動きのあと）。
    /// `hittable` を true にすると、押せる状態で止まったときだけ止まったと見る（送ったあとの慣性が止まるまで）。
    /// **動かないことしか見ない。** 絵や文字の読み込みが終わったかは分からない（それは読み込み済みの印で見る）
    @discardableResult
    func waitUntilStill(_ element: XCUIElement, timeout: TimeInterval = 5, stablePolls: Int = 3,
                        orGone: Bool = false, hittable: Bool = false,
                        file: StaticString = #fileID, line: UInt = #line) -> Bool {
        var last = CGRect.null
        var same = 0
        return pollUntil(timeout: timeout, interval: 0.1, what: "止まる \(element)", file: file, line: line) {
            guard element.exists else { same = 0; last = .null; return orGone }
            let frame = element.frame
            same = (frame == last) ? same + 1 : 1
            last = frame
            return same >= stablePolls && (!hittable || element.isHittable)
        }
    }

    /// 押しても反応が無かったときに、上に何が出ていたかを記録に残す（2026-12-29。ストーリーの「＋」と投稿の題の欄で、押したのに
    /// 何も起きない回があり、記録からは決められなかった）。システムの確認の札はアプリの要素の木に出ないので別に読む
    func noteWhatIsOnTop(_ app: XCUIApplication, tapped: XCUIElement? = nil) {
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        let focus = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        let keyboard = app.keyboards.firstMatch
        var parts = ["systemAlert=\(system.exists ? system.label : "none")",
                     "alert=\(app.alerts.firstMatch.exists ? app.alerts.firstMatch.label : "none")",
                     "sheets=\(app.sheets.count)",
                     "keyboard=\(keyboard.exists ? "\(keyboard.frame)" : "none")",
                     "focus=\(focus.exists ? "\(focus.identifier)\(focus.frame)" : "none")"]
        if let tapped {
            parts.append("tapped=\(tapped.exists ? "\(tapped.identifier)\(tapped.frame) hittable=\(tapped.isHittable)" : "none")")
        }
        let line = "measured whatIsOnTop " + parts.joined(separator: " ")
        logLine(line)
        print("measured whatIsOnTop tree " + app.debugDescription)
    }

    /// キーボードのピントを持つ欄に打ち、**打った字が欄に入ったこと**まで確かめる。入れば true。遅い Mac では、欄に
    /// ピントが来ていても打った字が落ちることがある。入っていなければピントを取り直して1回だけ打ち直し、何が起きたかを
    /// `log` に渡す
    func typeIntoFocusedField(_ app: XCUIApplication, _ text: String, log: (String) -> Void) -> Bool {
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        guard field.waitForExistence(timeout: 8) else {
            log("欄にピントが来ない(\(text)) kb=\(app.keyboards.count)")
            return false
        }
        func typedIn() -> Bool { field.exists && (field.value as? String)?.contains(text) == true }
        for attempt in 1...2 {
            app.typeText(text)
            if pollUntil(timeout: 3, interval: 0.2, what: "打った字が欄に入る", typedIn) { return true }
            log("打った字が欄に入らない(\(text)) \(attempt) 回目 value=\(field.exists ? (field.value as? String) ?? "" : "欄なし")")
            if field.exists, field.isHittable { field.tap() }
        }
        return false
    }

    /// 「`seconds` 秒の間、`condition` が成り立ち続ける」ことを確かめる（「押したあとで印が戻らない」「札がすぐ閉じない」など、
    /// 何も起きないことの確かめ）。途中で崩れたらその場で false を返す（眠って待たない）。最後まで保てば true
    func holdsFor(seconds: TimeInterval, interval: TimeInterval = 0.1, _ condition: () -> Bool) -> Bool {
        !poll(timeout: seconds, interval: interval) { !condition() }
    }

    /// 閉じたい部品（メニュー、シート）の枠 `avoiding` を避けた、`container`（画面）の中の押す場所を、広い帯の順に返す。
    /// 上、下、左、右の4つの帯のうち、枠の周り 8pt を空け、幅と高さが 24pt 以上あるものの中心。画面の大きさにも枠の位置にも頼らない
    static func outsideTapPoints(container: CGRect, avoiding: CGRect) -> [CGPoint] {
        let margin: CGFloat = 8
        let minSide: CGFloat = 24
        let hole = avoiding.insetBy(dx: -margin, dy: -margin)
        let bands = [
            CGRect(x: container.minX, y: container.minY, width: container.width, height: hole.minY - container.minY),
            CGRect(x: container.minX, y: hole.maxY, width: container.width, height: container.maxY - hole.maxY),
            CGRect(x: container.minX, y: container.minY, width: hole.minX - container.minX, height: container.height),
            CGRect(x: hole.maxX, y: container.minY, width: container.maxX - hole.maxX, height: container.height),
        ]
        return bands
            .filter { $0.width >= minSide && $0.height >= minSide }
            .sorted { $0.width * $0.height > $1.width * $1.height }
            .map { CGPoint(x: $0.midX, y: $0.midY) }
    }

    /// 外を押して、メニューやシート（`overlay`）を閉じる。閉じたら true。
    /// `outsideTapPoints` の場所を広い順に押し、押すたびに `overlay` が消えたかを確かめる（閉じたと思い込まない）。
    /// どこを押しても閉じなければ false（呼ぶ側が `XCTAssertTrue` で理由を書く）
    @discardableResult
    func dismissOverlay(_ overlay: XCUIElement, in app: XCUIApplication, timeout: TimeInterval = 2) -> Bool {
        guard overlay.exists else { return true }
        for point in Self.outsideTapPoints(container: app.frame, avoiding: overlay.frame) {
            tap(point, in: app)
            if waitUntilGone(overlay, timeout: timeout) { return true }
        }
        return !overlay.exists
    }

    /// 部品の枠から出した点（画面の座標）を押す
    func tap(_ point: CGPoint, in app: XCUIApplication) {
        coordinate(point, in: app).tap()
    }

    /// 部品の枠から出した点（画面の座標）
    func coordinate(_ point: CGPoint, in app: XCUIApplication) -> XCUICoordinate {
        let origin = app.coordinate(withNormalizedOffset: .zero) // ui-ratchet:allow 画面の左上を原点にして、枠から出した点へ寄せる
        return origin.withOffset(CGVector(dx: point.x - app.frame.minX, dy: point.y - app.frame.minY))
    }
}

/// アプリを閉じる決まり（`JPUITestCase` の後始末と、失敗の扱い）
enum JPAppClose {

    /// 止まるのを待つ・消えたのを確かめる上限（秒）
    static let goneTimeout: TimeInterval = 15

    /// 試験の終わりに閉じる。もう止まっていれば何もしない（試験の本文・後始末の塊と同じくメインアクタの上で呼ぶ・2026-11-25 Swift 6）
    @MainActor
    static func close(_ app: XCUIApplication) {
        switch app.state {
        case .notRunning, .unknown: return
        default: break
        }
        // 閉じる前に pid を覚える（閉じたあとは 0 になる）
        let pid = processID(of: app)
        let started = Date()
        app.terminate()
        let stopped = app.wait(for: .notRunning, timeout: goneTimeout)
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        // `.notRunning` になっても、本当のプロセスはまだ消えていないことがある（グループの会話の画面の後のアプリは 7
        // 秒で `.notRunning`、見張りでは 9 秒で消えた）。その直後に次の試験が起動すると、XCTest が新しいアプリを掴めず
        // 「does not have a process ID」で 200 秒止まった。pid が分かれば、それが消えるまで待ってから次へ進む。
        // 分からなければ今の形（`.notRunning` まで）のまま
        guard let pid else {
            print("measured [terminate] 試験の終わりに閉じた \(ms)ms stopped=\(stopped) pid=不明")
            return
        }
        let gone = waitGone(pid: pid, timeout: goneTimeout)
        let total = Int(Date().timeIntervalSince(started) * 1000)
        print("measured [terminate] 試験の終わりに閉じた \(ms)ms stopped=\(stopped) pid=\(pid) 消えるまで \(total)ms gone=\(gone)")
    }

    /// アプリの pid（XCUIApplication の公にしていない値 `processID`）。持っていなければ nil（KVC で落とさないよう先に確かめる）
    @MainActor
    static func processID(of app: XCUIApplication) -> pid_t? {
        guard app.responds(to: NSSelectorFromString("processID")),
              let value = app.value(forKey: "processID") as? NSNumber else { return nil }
        let pid = value.int32Value
        return pid > 0 ? pid : nil
    }

    /// 「Failed to terminate com.journeyphoto.…:<pid>」の pid（この形でなければ nil）
    static func staleTerminatePid(_ text: String) -> pid_t? {
        guard let r = text.range(of: "Failed to terminate com.journeyphoto.") else { return nil }
        let rest = text[r.upperBound...]
        guard let colon = rest.firstIndex(of: ":") else { return nil }
        let digits = rest[rest.index(after: colon)...].prefix { $0.isNumber }
        guard let pid = pid_t(digits), pid > 0 else { return nil }
        return pid
    }

    /// pid が無くなったか（`kill(pid, 0)` が ESRCH）。上限まで 0.25 秒ごとに見る
    static func waitGone(pid: pid_t, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if kill(pid, 0) != 0 && errno == ESRCH { return true }
            Thread.sleep(forTimeInterval: 0.25)
        } while Date() < deadline
        return false
    }
}
