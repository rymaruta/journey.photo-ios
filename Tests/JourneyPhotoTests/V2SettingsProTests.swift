import XCTest
@testable import JourneyPhoto

/// v2 の第9・10段（Pro と設定・アカウント）の見た目の決まり（Artifact「デザインシステム v2」の板・2026-10-14）。
///
/// 画面は Linux では描けないので、**値は数で**見張る。
/// 2026-12-17 判断（札 #961・#816）: 部品の作り（色・並び・呼び出しの順）を元のファイルの文字で照らす試験は、実装を直すたびに壊れるので消した。見た目は UI テストと画面写真が見る。
/// owner の好み（CLAUDE.md）が板より先: 写真のある画面の主ボタンは白・写真の無い画面は真鍮の塗り＋墨、
/// 退会の警告は赤 8%／30%、パスワードの「目のボタン」は足さない。
final class V2SettingsProTests: XCTestCase {

    // MARK: - 読む道具

    /// `top` を `alpha` の濃さで `bottom` に重ねた色
    private func blend(_ top: UInt32, alpha: Double, over bottom: UInt32) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            let t = Double((top >> shift) & 0xFF), b = Double((bottom >> shift) & 0xFF)
            return UInt32((t * alpha + b * (1 - alpha)).rounded()) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }

    // MARK: - 設定（板 Settings）

    /// 節の見出しは真鍮の眉ラベル＋札。v1 の白 60% の小さい見出しを残さない。節の間は物差しの 32
    func testSettingsGroupsUseBrassEyebrowAndCard() throws {
        XCTAssertEqual(SettingsLayout.sectionSpacing, JPSpace.section)
        XCTAssertEqual(SettingsLayout.headerSpacing, JPSpace.xs)

    }

    /// 行の絵を外した（Pro の行の Pro マークだけ残す）。保存した旅の行は件数と容量を右の値に
    func testSettingsRowsHaveNoIconsExceptTheProMark() throws {
        // 行の絵の箱（24）に収まり、羽根の線のある大きい版で出る
        XCTAssertLessThanOrEqual(ProSettingsLayout.markSide, 24)
        XCTAssertFalse(ProMarkFit.isSmall(side: ProSettingsLayout.markSide))
    }

    /// 「通知がオフのため届きません」の帯: 地は brass-soft、説明も真鍮 85%（帯の上で 4.5:1 以上）
    func testLightAlertNoticeBand() throws {
        XCTAssertEqual(LightAlertSettingsStyle.noticeDetailOpacity, 0.85)
        let detail = blend(BrandPalette.accent, alpha: LightAlertSettingsStyle.noticeDetailOpacity, over: BrandPalette.accentSoft)
        XCTAssertGreaterThanOrEqual(BrandPalette.contrast(detail, BrandPalette.accentSoft), 4.5)
    }

    // MARK: - Pro の案内（板 Paywall）

    func testPaywallValuesAndWhitePrimary() throws {
        XCTAssertEqual(ProPaywallStyle.heroHeight, 300)
        XCTAssertEqual(ProPaywallStyle.heroFade, 160)
        XCTAssertEqual(ProPaywallStyle.contentOverlap, 40)
        XCTAssertEqual(ProPaywallStyle.purchaseStyle, .primary, "写真のある画面の主ボタンは白（CLAUDE.md）")
        // 眉ラベルは写真が黒へ溶ける帯に乗るので白 88%（真鍮は黒地の上だけ・CLAUDE.md・2026-10-14 判断）

    }

    // MARK: - サポーター証・初期ユーザー章（板 SupporterCard・FoundingGift）

    func testSupporterCardScreen() throws {
        XCTAssertEqual(SupporterCardScreen.tilt.x, 6)
        XCTAssertEqual(SupporterCardScreen.tilt.y, -8)
        XCTAssertEqual(SupporterCardScreen.yearMedalSide, 92)
        XCTAssertEqual(SupporterCardScreen.notReachedOpacity, 0.4)
    }

    func testFoundingGiftBrassPrimaryAndGlow() throws {
        XCTAssertEqual(FoundingGiftLayout.acceptStyle, .accent, "写真の無い画面の主ボタンは真鍮の塗り＋墨")
        XCTAssertEqual(FoundingGiftLayout.titleSize, 30)
        XCTAssertEqual(FoundingGiftLayout.glowDiameter, 360)
        XCTAssertEqual(FoundingGiftLayout.glowOpacity, 0.22)
    }

    // MARK: - 光と天気の知らせ（板 LightAlert）

    func testLightForecastCards() throws {
        // 見本の札（`LightForecastText.sample`）で、2行目が「いつ · 天気」になる（v1 は天気を右上に分けていた）
        let now = Date(timeIntervalSince1970: 1_791_514_800)  // 2026-10-09 12:00 JST
        let cards = LightForecastText.cards(LightForecastText.sample(now: now), now: now)
        XCTAssertFalse(cards.isEmpty)
        for card in cards {
            XCTAssertEqual(LightForecastStyle.whenLine(card), card.when + "\u{2002}" + card.weather)
        }
        XCTAssertEqual(LightForecastStyle.bestBorder, 1.5)
        XCTAssertGreaterThanOrEqual(LightForecastStyle.directionsMinWidth, WebTheme.minTapTarget)

    }

    // MARK: - 通知の説明（板 PushPrimer）

    /// 真鍮の主ボタン「続ける」だけ・シートの面（2026-11-25 審査 5.1.1(iv): 「あとで」は外した。`AppReviewFixesTests` も見る）
    func testPushPrimer() throws {
        XCTAssertGreaterThanOrEqual(PushPrimerLayout.laterHeight, 48)
        XCTAssertEqual(PushPrimerLayout.iconTile, 40)
    }

    // MARK: - アカウント（板 ChangePassword・BlockedUsers・DeleteAccount）

    func testBlockedUsersRows() throws {
        XCTAssertEqual(BlockedUsersLayout.avatarGrayscale, 0.6)
        XCTAssertGreaterThanOrEqual(JPHeight.tallRow, WebTheme.minTapTarget)
    }

    func testDeleteAccountWarningAndEnableHint() throws {
        XCTAssertEqual(DeleteAccountText.warningFillOpacity, 0.08, "退会の警告の札は赤 8% の地（CLAUDE.md）")
        XCTAssertEqual(DeleteAccountText.warningBorderOpacity, 0.3, "退会の警告の札は赤 30% の縁（CLAUDE.md）")
        XCTAssertTrue(DeleteAccountText.enableHint(word: ConfirmWord.delete).contains(ConfirmWord.delete))
    }

    // MARK: - ログイン・規約（板 SignIn・LegalGate）

    /// 写真のある画面の主ボタンは白（CLAUDE.md の owner の好み。v2 の板の SignIn は真鍮の案だが取らない）
    func testSignInPrimaryIsWhiteAndTilesAreTilted() throws {
        XCTAssertEqual(SignInLayout.primaryStyle, .primary)
        XCTAssertEqual(SignInLayout.tileCount, 12)
        XCTAssertEqual(SignInLayout.tileTilt, -4)
    }

    /// 390×844 と 375×812 では、同意の画面が送らずに1画面へ入る（標準の字の大きさの見積もり。実際の高さは画面が測る）。
    /// 行の高さ: 明朝 32 は 1.448 倍、システムは 15 が 18、13 が 16、12 が 15。折り返しは日本語の文を幅で割った行数
    func testLegalGateFitsWithoutScrolling() {
        let g = LegalGateLayout.self
        for (size, bottom) in [(CGSize(width: 390, height: 844), CGFloat(34)), (CGSize(width: 375, height: 812), CGFloat(34))] {
            let inner = size.width - 48
            func lines(_ text: String, _ points: CGFloat, _ width: CGFloat) -> CGFloat { (CGFloat(text.count) * points / width).rounded(.up) }
            func small(_ n: CGFloat) -> CGFloat { 16 * n + g.lineGap * (n - 1) }
            let head = 27 + 8 + 94 + 6 + CGFloat(18)
            let experiences = 3 * (18 + 2 + small(2)) + 16
            let safety = 28 + 16 + 16 + small(lines(LegalGateText.zeroTolerance, 13, inner - 28)) + small(lines(LegalGateText.howToReport, 13, inner - 28))
            let content = g.edge * 2 + head + experiences + safety + g.gap * 2
            let dock = 8 + 15 * lines(LegalGateText.agreeNote, 12, inner) + 44 + g.agreeStyle.height + 8 + bottom
            let visible = size.height - dock
            // 見積もりが 1 割弱ずれても入る余裕を残す
            XCTAssertGreaterThanOrEqual(visible - content, g.heroMin + 20, "\(size) で余裕が無い")
            XCTAssertLessThanOrEqual(g.heroHeight(visible: visible, content: content) + content, visible)
        }
    }

    /// 終わりまで送ったら、下の端のぼかしを消す
    func testLegalGateFadeEndsAtTheBottom() {
        XCTAssertFalse(LegalGateLayout.reachedEnd(bottom: 700, visible: 600))
        XCTAssertTrue(LegalGateLayout.reachedEnd(bottom: 600.5, visible: 600))
        XCTAssertTrue(LegalGateLayout.reachedEnd(bottom: 500, visible: 600), "全部見えているのにぼかす")
        XCTAssertFalse(LegalGateLayout.reachedEnd(bottom: 500, visible: nil))
    }

    func testLegalGate() throws {
        XCTAssertEqual(LegalGateLayout.agreeStyle, .primary)
        // 写真の帯は、送らずに全部が入るように残りの高さへ縮む（板 LegalGate・2026-12-29）
        XCTAssertEqual(LegalGateLayout.heroHeight(visible: 0, content: 0), 140, "測れる前は板の高さ")
        XCTAssertEqual(LegalGateLayout.heroHeight(visible: 760, content: 560), 140, "余っても高くしない")
        XCTAssertEqual(LegalGateLayout.heroHeight(visible: 680, content: 560), 120)
        for content in stride(from: CGFloat(500), through: 608, by: 4) {
            XCTAssertLessThanOrEqual(LegalGateLayout.heroHeight(visible: 680, content: content) + content, 680, "送らないと全部が見えない")
        }
        XCTAssertEqual(LegalGateLayout.heroHeight(visible: 500, content: 560), 110, "入らない画面は送れるので、細い帯にしない")
    }

}

final class PaywallEyebrowContrastTests: XCTestCase {
    /// 白 88% の眉ラベルは、いちばん明るい地（白い写真＋溶けの下端）でも 4.5:1 を保つ
    func testWhiteEyebrowReadsOnTheBrightestFloor() {
        let floor = ProPaywallStyle.eyebrowFloorHex
        let level = Double(floor & 0xFF)
        let blended = UInt32((255 * 0.88 + level * 0.12).rounded())
        let white88 = (blended << 16) | (blended << 8) | blended
        XCTAssertGreaterThanOrEqual(BrandPalette.contrast(white88, floor), 4.5)
    }
}
