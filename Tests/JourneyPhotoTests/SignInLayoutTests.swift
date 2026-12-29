import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// ログイン・新規登録の画面の置き方（2026-11-23・模型 NL2x で見つかった2つ）。
///
/// 1. Apple・Google のボタンが答えの後から出て、メールの欄が約 150pt ずれた
///    → 前回の答えを覚えて最初からその形で描く。画面の下から積むので、出し入れで欄が動かない（上の写真とロゴが縮む）
/// 2. 失敗の文が1画面の下端より下に出ていた・小さい画面の新規登録で「登録する」が下端にかかった
///    → 失敗の文は欄のすぐ上。owner「スクロールしないといけないのが嫌だ」: 送らずに全部が1画面に収まる（模型 NL2x の寸法）
///
/// 画面は Linux の模型では描けないので、**決まりの値**と**書いてあること**を見る。直しを戻すと落ちる
final class SignInLayoutTests: XCTestCase {

    private var suite: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        try await super.setUp()
        suite = "SignInLayoutTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        StubProtocol.reset()
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        StubProtocol.reset()
        try await super.tearDown()
    }

    private func slice(_ text: String, from start: String, to end: String) throws -> String {
        let lower = try XCTUnwrap(text.range(of: start), "「\(start)」が見つからない")
        let upper = try XCTUnwrap(text.range(of: end, range: lower.upperBound..<text.endIndex), "「\(end)」が見つからない")
        return String(text[lower.lowerBound..<upper.lowerBound])
    }

    private func position(of part: String, in text: String) throws -> String.Index {
        try XCTUnwrap(text.range(of: part), "「\(part)」が見つからない").lowerBound
    }

    private func api() -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return APIClient(baseURL: URL(string: "https://api.example.test")!,
                         tokenProvider: StubTokenProvider(token: nil),
                         session: URLSession(configuration: config))
    }

    // MARK: - 1. 前回の答えを覚える

    /// 覚えが無い（初めて）ときは出さない形から。Apple と Google は別々に覚える
    func testMemoryStartsHiddenAndKeepsEachProvider() {
        let memory = ExternalSignInMemory(defaults: defaults)
        XCTAssertNil(memory.remembered(.apple))
        XCTAssertFalse(memory.initiallyShown(.apple), "初めては出さない形から始める")
        XCTAssertFalse(memory.initiallyShown(.google))

        memory.remember(true, for: .apple)
        memory.remember(false, for: .google)
        XCTAssertTrue(memory.initiallyShown(.apple), "前回「使える」なら最初から出す（答えを待って欄をずらさない）")
        XCTAssertFalse(memory.initiallyShown(.google))
        XCTAssertEqual(memory.remembered(.google), false, "「使えない」もはっきり覚える")
    }

    /// 確かめられなかった（圏外・サーバーの不調）は、覚えも今の形も変えない
    func testUnknownAnswerKeepsMemoryAndShape() {
        let memory = ExternalSignInMemory(defaults: defaults)
        memory.remember(true, for: .apple)
        memory.remember(nil, for: .apple)
        XCTAssertEqual(memory.remembered(.apple), true, "圏外で開いただけで、次からボタンが消えてはいけない")

        XCTAssertTrue(ExternalSignInMemory.shown(current: true, answer: nil))
        XCTAssertFalse(ExternalSignInMemory.shown(current: false, answer: nil))
        XCTAssertFalse(ExternalSignInMemory.shown(current: true, answer: false), "答えが変わったら替える")
        XCTAssertTrue(ExternalSignInMemory.shown(current: false, answer: true))
    }

    /// 動きを減らす設定では動かさずに替える
    func testChangeFollowsReduceMotion() {
        XCTAssertNil(ExternalSignInMemory.changeDuration(reduceMotion: true))
        XCTAssertEqual(ExternalSignInMemory.changeDuration(reduceMotion: false), 0.25)
    }

    /// ログアウト・退会で覚えを消す（`settleSignedOut` は両方の道が通る）
    @MainActor
    func testSignOutForgetsMemory() async {
        let memory = ExternalSignInMemory(defaults: defaults)
        memory.remember(true, for: .apple)
        memory.remember(true, for: .google)
        let auth = AuthStore()
        auth.externalSignInMemory = memory
        auth.settleSignedOut()
        XCTAssertNil(memory.remembered(.apple), "ログアウト・退会で Apple の覚えが残っている")
        XCTAssertNil(memory.remembered(.google), "ログアウト・退会で Google の覚えが残っている")
    }

    /// 404（口がまだ無い）と読めない答えは「使えない」、圏外・5xx は「分からない」
    func testAvailabilityErrorsSplitIntoNoAndUnknown() {
        XCTAssertEqual(ExternalSignInAvailability.answer(for: APIError.server(status: 404, message: "")), false)
        XCTAssertEqual(ExternalSignInAvailability.answer(for: APIError.decoding("x")), false)
        XCTAssertNil(ExternalSignInAvailability.answer(for: APIError.unreachable))
        XCTAssertNil(ExternalSignInAvailability.answer(for: APIError.server(status: 503, message: "")))
    }

    func testServiceAvailabilityReadsServer() async {
        StubProtocol.respond(path: "/auth/apple/status", status: 200, body: #"{"available":true}"#)
        let yes = await AppleSignInService(api: api()).availability()
        XCTAssertEqual(yes, true)

        StubProtocol.reset()
        StubProtocol.respond(path: "/elsewhere", status: 200, body: "{}")   // 当てはまる道が無い＝404
        let missing = await GoogleSignInService(api: api()).availability()
        XCTAssertEqual(missing, false, "口がまだ無い本番は「使えない」と覚える")

        StubProtocol.reset()
        StubProtocol.respond(path: "/auth/google/status", status: 503, body: #"{"error":"x"}"#)
        let down = await GoogleSignInService(api: api()).availability()
        XCTAssertNil(down, "サーバーの不調は前回の答えを変えない")
        let downBool = await GoogleSignInService(api: api()).isAvailable()
        XCTAssertFalse(downBool, "isAvailable は今までどおり false")
    }

    /// 画面: 最初は覚えで描く・答えで覚えを書き換える・ログアウトで消す
    func testViewDrawsFromMemory() throws {
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Auth/SignInView.swift")
        XCTAssertTrue(view.contains("@State private var appleAvailable = ExternalSignInMemory().initiallyShown(.apple)"))
        XCTAssertTrue(view.contains("@State private var googleAvailable = ExternalSignInMemory().initiallyShown(.google)"))
        XCTAssertFalse(view.contains("@State private var appleAvailable = false"), "答えを待ってから出す形に戻っている")
        let refresh = try slice(view, from: "private func refreshExternal", to: "private func startGoogle")
        XCTAssertTrue(refresh.contains("externalMemory.remember(answer, for: provider)"))
        XCTAssertTrue(refresh.contains("ExternalSignInMemory.changeDuration(reduceMotion: reduceMotion)"),
                      "動きを減らす設定を見ていない")
        let store = try AppSources.text("Sources/JourneyPhoto/Core/Auth/AuthStore.swift")
        let settle = try slice(store, from: "func settleSignedOut(", to: "state = .signedOut")
        XCTAssertTrue(settle.contains("externalSignInMemory.forget()"))
    }

    /// 並び（模型 NL2x の案）: Apple → Google → 失敗の文 → メール → パスワード → 主ボタン → 切り替えの一行
    func testOrderStacksFromBottom() throws {
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Auth/SignInView.swift")
        let section = try slice(view, from: "private var credentialsSection", to: "/// 下の切り替えの一行")
        let order = ["externalSection", "\n            messages\n", "signin.email", "signin.password", "signin.submit", "switchLine"]
        let positions = try order.map { try position(of: $0, in: section) }
        XCTAssertEqual(positions, positions.sorted(), "並びが Apple と Google → 失敗の文 → 欄 → 主ボタン → 切り替え でない")
        let stack = try slice(view, from: "private var externalSection", to: "private func refreshExternal")
        XCTAssertLessThan(try position(of: "appleButton", in: stack), try position(of: "googleButton", in: stack),
                          "Apple のボタンがいちばん上でない")
        XCTAssertTrue(view.contains(".frame(height: metrics.external)"), "Apple のボタンの高さが決まっていない")
        // 2026-12-21: Google は大きな文字で伸びるよう、同じ値を最小の高さにした（既定の大きさでは Apple とそろう）
        XCTAssertTrue(view.contains(".frame(minHeight: metrics.external)"), "Google のボタンの最小の高さが Apple とそろっていない")
        // 上の段は見せられる高さから下の段を引いた残り（下から積む）
        XCTAssertTrue(view.contains(".frame(height: SignInLayout.photoHeight(viewport: viewportHeight, below: formHeight))"))
        XCTAssertTrue(view.contains(".onGeometryChange(for: CGFloat.self) { $0.size.height } action: { formHeight = $0 }"))
        XCTAssertTrue(view.contains("if focusedField == nil { viewportHeight = height }"),
                      "キーボードが出て形が替わると、打ち始めに欄が跳ねる")
    }

    /// 枠つきの「新規登録」をやめ、1行（リンクは真鍮）
    func testSwitchIsOneLineWithBrassLink() throws {
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Auth/SignInView.swift")
        let line = try slice(view, from: "private var switchLine", to: "/// 外のアカウントの入口")
        for part in [#"L("はじめての方は", "New here?")"#, #"L("新規登録", "Create an account")"#,
                     #"L("アカウントをお持ちの方は", "Have an account?")"#, "WebTheme.accent", "signin.switch",
                     "minHeight: SignInLayout.switchHeight"] {
            XCTAssertTrue(line.contains(part), "切り替えの一行に \(part) が無い")
        }
        let section = try slice(view, from: "private var credentialsSection", to: "/// 外のアカウントの入口")
        XCTAssertFalse(section.contains("jpPillButton(.outline)"), "ログインと新規登録に枠つきの切り替えが残っている")
        XCTAssertGreaterThanOrEqual(SignInLayout.switchHeight, 44)
    }

    // MARK: - 2. 失敗の文と、送らずに全部が1画面に見える

    /// 失敗の文は欄のすぐ上。出たら読み上げる。板どおり danger・13pt・丸に！の印
    func testErrorSitsRightAboveFieldsAndIsAnnounced() throws {
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Auth/SignInView.swift")
        let messages = try slice(view, from: "private var messages", to: "/// 欄（いちばん詰めた形では")
        for part in ["WebTheme.danger", "JPFont.footnote", "exclamationmark.circle", "signin.error"] {
            XCTAssertTrue(messages.contains(part), "失敗の文に \(part) が無い")
        }
        XCTAssertFalse(view.contains("Text(error).foregroundStyle(WebTheme.danger).font(.callout)"),
                       "いちばん下に出す前の失敗の文が残っている")
        XCTAssertTrue(view.contains("UIAccessibility.post(notification: .announcement, argument: message)"),
                      "失敗の文を読み上げに伝えていない")
    }

    /// 失敗の文と欄の間は模型 NL2x の並びの間（12・10・8）のまま。UI テストは欄のまとまり（欄の名前の行を含む・
    /// `signin.email.field`）の上端までを測り、20 以下を求める（Mac run 1769: 箱の内側の打つ所を測って 47.67pt と出していた）
    func testErrorKeepsMockGapAboveFieldGroup() throws {
        for density in SignInLayout.Density.allCases {
            XCTAssertLessThanOrEqual(SignInLayout.metrics(density).gap, 12, "並びの間が模型より広い（\(density)）")
        }
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Auth/SignInView.swift")
        let messages = try slice(view, from: "private var messages", to: "/// 欄（いちばん詰めた形では")
        XCTAssertFalse(messages.contains(".padding(.bottom"), "失敗の文の下の間を模型の寸法から変えている")
        XCTAssertTrue(view.contains("authField(L(\"メールアドレス\", \"Email\"), group: \"signin.email.field\", isWrong: wrongCredentials)"),
                      "メールの欄のまとまりに試験が測る識別子が無い")
        let flow = try AppSources.text("UITests/JourneyPhotoUITests/CriticalFlowTests.swift")
        XCTAssertTrue(flow.contains("XCTAssertLessThanOrEqual(field.frame.minY - error.frame.maxY, 20"),
                      "UI テストが欄のまとまりの上端までを測っていない")
    }

    /// 主ボタンで送ったらキーボードを下ろす（右下のキーで送るときと同じ）。Mac run 1771: 違うパスワードの知らせのあと、
    /// 残ったキーボードの下に主ボタンが隠れた
    func testSubmitButtonDismissesKeyboard() throws {
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Auth/SignInView.swift")
        let button = try slice(view, from: "focusedField = nil\n                Task { await submitCredentials() }", to: ".accessibilityIdentifier(\"signin.submit\")")
        XCTAssertFalse(button.isEmpty, "主ボタンで送るときにキーボードを下ろしていない")
        // 送っている間の輪と読み上げ、違う欄の赤い縁と読み上げ、再設定の題（札 #1055 の行10）
        XCTAssertTrue(button.contains("primaryLabel(") && button.contains(".accessibilityValue(sendingValue)"), "送信中の輪か読み上げが無い")
        XCTAssertEqual(view.components(separatedBy: "isWrong: wrongCredentials").count - 1, 2, "赤い縁がメールとパスワードの2つの欄に無い")
        XCTAssertEqual(view.components(separatedBy: ".accessibilityHint(wrongHint)").count - 1, 2, "違う欄の読み上げが無い")
        let reset = try slice(view, from: "private var resetSection", to: "private func requestReset")
        XCTAssertLessThan(try position(of: "Text(Self.resetTitle)", in: reset), try position(of: "signin.reset.email", in: reset),
                          "再設定の最初の画面の題が欄の上に無い")
    }

    // MARK: - 札 #1055 の行10

    /// 欄の縁を赤にするのは、ログインでメールアドレスかパスワードが違うときだけ
    @MainActor
    func testMarksFieldsOnlyForWrongCredentials() {
        let wrong = AuthMessage.text(for: .notAuthorized)
        XCTAssertTrue(SignInLayout.marksFields(mode: .signIn, failure: .notAuthorized, message: wrong))
        // アカウントが無いときも同じ見え方（在るかどうかを教えない）
        XCTAssertTrue(SignInLayout.marksFields(mode: .signIn, failure: .userNotFound, message: wrong))
        for failure in [AuthFailure.network, .limitExceeded, .userNotConfirmed, .passwordResetRequired, .other] {
            XCTAssertFalse(SignInLayout.marksFields(mode: .signIn, failure: failure, message: AuthMessage.text(for: failure)),
                           "欄を直しても変わらない失敗で赤くした（\(failure)）")
        }
        XCTAssertFalse(SignInLayout.marksFields(mode: .signIn, failure: .notAuthorized, message: AuthStore.appleSignInFailed),
                       "Apple の失敗で欄を赤くした")
        XCTAssertFalse(SignInLayout.marksFields(mode: .signIn, failure: .notAuthorized, message: nil), "文を消したのに赤が残る")
        XCTAssertFalse(SignInLayout.marksFields(mode: .resetRequested, failure: .notAuthorized, message: wrong))
    }

    /// 送っている間、主ボタンは薄くしない（中の輪が見える）
    func testPrimaryButtonStaysClearWhileSending() {
        XCTAssertEqual(SignInLayout.primaryOpacity(enabled: false, sending: true), 1)
        XCTAssertEqual(SignInLayout.primaryOpacity(enabled: true, sending: false), 1)
        XCTAssertEqual(SignInLayout.primaryOpacity(enabled: false, sending: false), 0.4)
    }

    /// マイページのタブを未ログインで開いた人には、登録すると何が残るかを1行で言う（2026-12-29）。
    /// 欄を詰める小さい画面でも切れないよう、幅320（1行に17字）の2行までに収める
    func testMyPageTellsWhatAnAccountKeeps() {
        XCTAssertEqual(SignInPrompt.myPageSignUp, L("登録すると、旅の写真と行った県が残ります",
                                                    "Sign up to keep your trips and the places you've been"))
        for text in [SignInPrompt.myPage, SignInPrompt.myPageSignUp] {
            XCTAssertLessThanOrEqual(text.count, 34, text)
        }
    }

    /// 再設定では、上の「いいねするにはログインしてください」などの一言を出さない
    func testResetHidesReason() {
        XCTAssertEqual(SignInView.shownReason(mode: .signIn, signIn: "a", signUp: "b"), "a")
        XCTAssertEqual(SignInView.shownReason(mode: .signUp, signIn: "a", signUp: "b"), "b")
        XCTAssertEqual(SignInView.shownReason(mode: .signUp, signIn: "a", signUp: nil), "a")
        XCTAssertNil(SignInView.shownReason(mode: .resetRequested, signIn: "a", signUp: "b"))
        XCTAssertNil(SignInView.shownReason(mode: .resetConfirm, signIn: "a", signUp: "b"))
    }

    /// 模型 NL2x の寸法（見出しは 2026-11-25 owner「タイトルとかも小さい」で 40・32・28）
    func testMetricsMatchMock() {
        XCTAssertEqual(SignInLayout.metrics(.regular),
                       .init(external: 50, externalGap: 10, field: 50, primary: 52, gap: 12, brand: 40,
                             fieldLabels: true, orLine: true, externalSideBySide: false))
        XCTAssertEqual(SignInLayout.metrics(.compact),
                       .init(external: 46, externalGap: 8, field: 44, primary: 48, gap: 10, brand: 32,
                             fieldLabels: true, orLine: true, externalSideBySide: false))
        XCTAssertEqual(SignInLayout.metrics(.tight).gap, 8)
        XCTAssertFalse(SignInLayout.metrics(.tight).fieldLabels)
        XCTAssertFalse(SignInLayout.metrics(.tight).externalSideBySide)
        XCTAssertTrue(SignInLayout.metrics(.paired).externalSideBySide)
        for density in SignInLayout.Density.allCases {
            let m = SignInLayout.metrics(density)
            XCTAssertGreaterThanOrEqual(min(m.external, m.field, m.primary), 44, "押せるものが 44 未満（\(density)）")
        }
        XCTAssertEqual(SignInLayout.compactTypeLimit, .xxxLarge)
    }

    /// 見出しと一文は、どの形でも出す（2026-11-25 owner「タイトルとかも小さいし、サブタイトルも消えるの嫌だ」）。
    /// 見出しは前の小さい画面の 22 より大きく、28 以上
    func testBrandAndTaglineAlwaysShown() throws {
        for density in SignInLayout.Density.allCases {
            XCTAssertGreaterThanOrEqual(SignInLayout.metrics(density).brand, 28, "見出しが小さい（\(density)）")
            XCTAssertGreaterThanOrEqual(SignInLayout.brandHeight(density), 28 + 30, "見積もりに一文の分が無い（\(density)）")
        }
        XCTAssertEqual(SignInLayout.brandHeight(.regular), 82)
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Auth/SignInView.swift")
        let brand = try slice(view, from: "private var brand: some View", to: "/// いまの形。")
        XCTAssertTrue(brand.contains("Text(Labels.Brand.tagline)"), "一文が無い")
        XCTAssertTrue(brand.contains("AppLogo(size: .points(metrics.brand))"), "見出しの大きさが形の値でない")
        XCTAssertFalse(brand.contains("if "), "形によって一文や見出しを出し分けている")
    }

    /// 375×667 で見せられる高さ（タブ: 667 − 上 20 − 見出し 44 − タブ 49 ≈ 554、シート: 見出し 56 を引いて約 581、見出しなしのタブ 598）
    private let smallViewports: [CGFloat] = [554, 581, 598]

    /// 小さい画面でも、新規登録（3つの欄、Apple と Google、お願いの一文、失敗の文まで）が送らずに1画面に収まる
    func testEverythingFitsOnSmallScreen() {
        for viewport in smallViewports {
            for signUp in [true, false] {
                for external in [0, 2] {
                    for reason in [false, true] {
                        let density = SignInLayout.density(viewport: viewport, signUp: signUp, externalCount: external,
                                                           hasReason: reason, largeText: false)
                        let need = SignInLayout.need(density, signUp: signUp, externalCount: external, hasReason: reason)
                        XCTAssertLessThanOrEqual(need, viewport,
                                                 "高さ \(viewport)・登録 \(signUp)・外 \(external)・一文 \(reason) で収まらない（\(density) \(need)）")
                    }
                }
            }
        }
        // 375×667 のタブのログインは、Apple と Google を横に並べて写真を残す（板 SignIn の小さい画面・2026-12-29）。
        // ロゴと一文が写真の上から下へ移った分、縦に積むと失敗の文が出たとき写真が細い帯になる
        XCTAssertEqual(SignInLayout.density(viewport: 554, signUp: false, externalCount: 2, hasReason: false, largeText: false), .paired)
        XCTAssertGreaterThan(554 - SignInLayout.need(.paired, signUp: false, externalCount: 2, hasReason: false), 96)
        // Apple と Google が使えない回は並べる物が無いので、縦の形のまま
        XCTAssertNotEqual(SignInLayout.density(viewport: 554, signUp: false, externalCount: 0, hasReason: false, largeText: false), .paired)
        // 390×844 のタブ（見せられる高さ 約 666）のログインは、欄の名前のある板どおりの形
        XCTAssertEqual(SignInLayout.density(viewport: 666, signUp: false, externalCount: 2, hasReason: false, largeText: false), .regular)
        XCTAssertEqual(SignInLayout.density(viewport: 554, signUp: true, externalCount: 2, hasReason: true, largeText: false), .paired)
        XCTAssertGreaterThan(SignInLayout.need(.tight, signUp: true, externalCount: 2, hasReason: true), 554)
        // 前の作り（帯 380 決め打ち・ロゴの始まり 250、枠つきの切り替え）では 375×667 の新規登録が収まらなかった
        XCTAssertGreaterThan(250 + SignInLayout.formNeed(.regular, signUp: true, externalCount: 2, hasReason: false), 598)
    }

    /// 大きい画面は板どおりの寸法、大きい字はいちばん詰めた形（字の上限つき）。測れる前は板どおり
    func testDensityChoice() {
        XCTAssertEqual(SignInLayout.density(viewport: 0, signUp: true, externalCount: 2, hasReason: true, largeText: false), .regular)
        XCTAssertEqual(SignInLayout.density(viewport: 760, signUp: false, externalCount: 2, hasReason: false, largeText: false), .regular)
        XCTAssertEqual(SignInLayout.density(viewport: 598, signUp: false, externalCount: 2, hasReason: false, largeText: false), .compact)
        XCTAssertEqual(SignInLayout.density(viewport: 900, signUp: true, externalCount: 2, hasReason: false, largeText: true), .tight)
        XCTAssertEqual(SignInLayout.density(viewport: 400, signUp: true, externalCount: 2, hasReason: true, largeText: true), .tight,
                       "大きい字で横に並べると字が切れる（送れる形のまま）")
    }

    /// 上の写真は残りの高さ。残りが無ければ 0（写真より主ボタンを先に見せる）、余ってもタイルの下の端は見せない
    func testPhotoTakesTheRest() {
        XCTAssertEqual(SignInLayout.photoHeight(viewport: 0, below: 400), SignInLayout.photoInitial)
        XCTAssertEqual(SignInLayout.photoHeight(viewport: 700, below: 500), 200)
        XCTAssertEqual(SignInLayout.photoHeight(viewport: 500, below: 900), 0)
        XCTAssertEqual(SignInLayout.photoHeight(viewport: 900, below: 300), SignInLayout.photoMax)
        XCTAssertLessThanOrEqual(SignInLayout.photoMax, SignInLayout.tileHeight * 3 + SignInLayout.tileGap * 2 + SignInLayout.tileShift)
        // 下の段が伸びた分だけ上が縮む（下から積む: 欄は動かない）
        let before = SignInLayout.photoHeight(viewport: 700, below: 500)
        let after = SignInLayout.photoHeight(viewport: 700, below: 536)
        XCTAssertEqual(before - after, 36)
    }
}
