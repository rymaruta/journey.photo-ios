import XCTest
@testable import JourneyPhoto

/// 設定の案 A（2026-12-10 owner「推奨をさらにブラッシュアップしてから、それにしよう」）で整えた、一覧から開く下の画面。
/// 値で確かめられる所は値で、画面の作りは元のファイルを読んで見張る（Linux では画面を描けない）
final class SettingsPlanASubpageTests: XCTestCase {

    // MARK: - パスワードを変える

    /// 決まりは打ちながら1つずつ確かめる。全部そろうまで「変える」は押せない
    func testPasswordRulesAreCheckedOneByOne() throws {
        XCTAssertEqual(PasswordRule.allCases.count, 5)
        XCTAssertFalse(PasswordRule.allMet(""))
        XCTAssertFalse(PasswordRule.allMet("abcdefgh"))
        XCTAssertEqual(PasswordRule.allCases.filter { $0.isMet(by: "abcdefgh") }, [.length, .lower])
        XCTAssertEqual(PasswordRule.allCases.filter { $0.isMet(by: "Ab1!") }, [.upper, .lower, .digit, .symbol])
        XCTAssertFalse(PasswordRule.allMet("Abcdefg1"), "記号が無いのに通した")
        XCTAssertTrue(PasswordRule.allMet("Abcdef1!"))
        XCTAssertTrue(PasswordRule.symbol.isMet(by: "a_b"))
        XCTAssertFalse(PasswordRule.symbol.isMet(by: "あいう"), "和文を記号と数えた")
        XCTAssertFalse(PasswordRule.upper.isMet(by: "Ａ"), "全角の英字を英大文字と数えた")
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Settings/ChangePasswordView.swift")
        XCTAssertTrue(view.contains("!auth.isWorking && !current.isEmpty && PasswordRule.allMet(updated)"))
        XCTAssertTrue(view.contains("PasswordRuleList(password: updated)"))
        // 変えたら知らせて戻る（前は黙って戻った）
        let submit = try XCTUnwrap(view.range(of: "private func submit()"))
        let rest = String(view[submit.lowerBound...])
        let toast = try XCTUnwrap(rest.range(of: "toasts.show(L(\"パスワードを変えました\""))
        let dismiss = try XCTUnwrap(rest.range(of: "dismiss()"))
        XCTAssertLessThan(toast.lowerBound, dismiss.lowerBound)
        // 目のボタンは足さない（新しい機能を入れない・owner の決め）
        XCTAssertFalse(view.contains("eye"), "パスワードの画面に目のボタンがある")
    }

    // MARK: - ブロックした人

    /// 0人・読み込み中・失敗は共通の部品。一覧があれば読み直し中・失敗でもそのまま出す
    func testBlockedUsersStates() throws {
        XCTAssertEqual(BlockedUsersPhase.of(isLoading: true, hasLoaded: false, isEmpty: true, failed: false), .loading)
        XCTAssertEqual(BlockedUsersPhase.of(isLoading: false, hasLoaded: false, isEmpty: true, failed: false), .loading,
                       "読み終える前に「いません」と出した")
        XCTAssertEqual(BlockedUsersPhase.of(isLoading: false, hasLoaded: true, isEmpty: true, failed: false), .empty)
        XCTAssertEqual(BlockedUsersPhase.of(isLoading: false, hasLoaded: false, isEmpty: true, failed: true), .failed)
        XCTAssertEqual(BlockedUsersPhase.of(isLoading: true, hasLoaded: true, isEmpty: false, failed: false), .list)
        // 一覧があるときの読み直しの失敗は、一覧の上に帯（「もう一度試す」）を出す
        XCTAssertEqual(BlockedUsersPhase.of(isLoading: false, hasLoaded: true, isEmpty: false, failed: true), .listFailed,
                       "一覧があるときの読み直しの失敗を黙っている")
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Settings/BlockedUsersView.swift")
        for part in ["JPLoadingState(kind: .personRows(trailing: .pill))", "case .failed, .listFailed:", "ErrorBanner(message: loadError",
                     "Task { await load() }", "EmptyState(icon: BlockedUsersLayout.emptyIcon"] {
            XCTAssertTrue(view.contains(part), "ブロックした人に「\(part)」が無い")
        }
        XCTAssertFalse(view.contains(".overlay { if isLoading { ProgressView() } }"), "回る印だけの読み込み中が残っている")
    }

    // MARK: - 親しい友達

    /// 左右の端は 16・見出しはどちらも真鍮の眉ラベル・0人と読み込み中は共通の部品
    func testCloseFriendsLayout() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Social/CloseFriendsView.swift")
        XCTAssertTrue(view.contains(".listStyle(.plain)"))
        XCTAssertTrue(view.contains(".jpPlainListRow("), "親しい友達の行が素の一覧の行（左右 16）でない")
        XCTAssertTrue(view.contains("JPEyebrowLine(L(\"フォロー中の一覧に出ない人\""), "1つめの見出しが眉ラベルでない")
        XCTAssertFalse(view.contains("} header: {"), "iOS の一覧の見出し（灰色の字）が残っている")
        XCTAssertTrue(view.contains("JPLoadingState(kind: .personRows(trailing: .none))"))
        XCTAssertTrue(view.contains("EmptyState(icon: CloseFriendsText.emptyIcon"))
        XCTAssertFalse(CloseFriendsText.lead.hasPrefix("公開範囲を"))
        XCTAssertFalse(CloseFriendsText.othersNote.contains("保存すると"))
    }

    // MARK: - 「くわしく」へ移した説明（消していない）

    /// 「くわしく」の行き先: プライバシーポリシーの当たる節（URL の定数に節を付ける）
    func testPrivacySectionURLs() throws {
        AppConfig.testOverrides = ["JPSiteBaseURL": "https://journey-photo.com"]
        defer { AppConfig.testOverrides = nil }
        XCTAssertEqual(MoreInfo.privacyFeatures.url.absoluteString, "https://journey-photo.com/privacy#section-5")
        XCTAssertEqual(MoreInfo.privacyProfile.url.fragment, "section-4")
        XCTAssertEqual(MoreInfo.privacyThirdParties.url.fragment, "section-9")
        let consent = try AppSources.code("Sources/JourneyPhoto/Features/Legal/LegalConsent.swift")
        XCTAssertTrue(consent.contains("URLComponents(url: privacyURL"), "ポリシーの URL の定数を使い回していない")
    }

    /// すれちがい・トランク・サポーター証は要点と「くわしく」。細かい点は「くわしく」から開く Web の頁（ポリシー・使い方）
    @MainActor
    func testLongNotesMoveIntoMoreDetails() throws {
        // すれちがい: 3つの要点。細かい点（読まれる中身の一覧など）はポリシーの第5条
        XCTAssertEqual(PassPrivacyText.summaryPoints.count, 3)
        let intro = PassPrivacyText.introPoints.map(\.text).joined()
        for word in ["暗号化していません", "持ち主も分かります"] {
            XCTAssertTrue(intro.contains(word), "「\(word)」がオンにする前の説明から消えた")
        }
        let pass = try AppSources.code("Sources/JourneyPhoto/Features/Pass/PassSettingsView.swift")
        XCTAssertTrue(pass.contains("MoreInfoLink(.privacyFeatures, identifier: \"pass.settings.privacyMore\")"))
        XCTAssertEqual(PassSettingsText.route(PassSettings()), "発は居住地、着はすれちがった所")
        // トランク: 3行の要点と「くわしく」（細かい点はポリシーの第5条）
        XCTAssertEqual(TrunkPrivacyText.neverShownSummary.count, 3)
        let trunk = try AppSources.code("Sources/JourneyPhoto/Features/Settings/TrunkPrivacySection.swift")
        XCTAssertTrue(trunk.contains("MoreInfoLink(.privacyFeatures, identifier: \"settings.showTrunk.more\")"))
        XCTAssertEqual(TrunkPrivacyText.seenEyebrow, "ほかの人からの見え方")
        // サポーター証: Web の使い方に頁が無いので「くわしく」は置かず、細かい点も要点の文で言う
        let supporter = try AppSources.code("Sources/JourneyPhoto/Features/Pro/SupporterCardView.swift")
        XCTAssertFalse(supporter.contains("MoreInfoLink("), "頁の無い使い方へ「くわしく」で飛ばしている")
        XCTAssertTrue(SupporterText.noteSummary.contains("同じ番号は二度と出ません"))
        XCTAssertTrue(SupporterText.noteSummary.contains("再開すると続きから数えます"))
        // AI の同意のシートは第9条、Google などの検索は第4条へ（2026-12-10 owner 了承）
        let sheet = try AppSources.code("Sources/JourneyPhoto/Features/Search/AIServerConsentSheet.swift")
        XCTAssertTrue(sheet.contains("Link(destination: MoreInfo.privacyThirdParties.url)"))
        let search = try AppSources.code("Sources/JourneyPhoto/Features/Settings/SearchHiddenSettingRow.swift")
        XCTAssertTrue(search.contains("MoreInfoLink(.privacyProfile, identifier: \"settings.searchHidden.more\")"))
        XCTAssertTrue(supporter.contains(".padding(.horizontal, JPSpace.gutter)"), "サポーター証の端が設定と割れている")
        // 「くわしく」は1つの部品（2026-12-10: 前の `MoreDetailsLink` をまとめた）。外へ出るポリシーは ↗、中で開く使い方は ›
        XCTAssertEqual(MoreInfo.help(page: nil).label, "くわしく")
        XCTAssertEqual(MoreInfo.privacyFeatures.symbol, "arrow.up.right")
        XCTAssertEqual(MoreInfo.help(page: nil).symbol, "chevron.right")
        let link = try AppSources.code("Sources/JourneyPhoto/Features/Common/MoreInfoLink.swift")
        XCTAssertTrue(link.contains(".frame(minHeight: WebTheme.minTapTarget"), "「くわしく」の当たりが 44 未満")
        XCTAssertTrue(link.contains(".foregroundStyle(WebTheme.accent)"), "「くわしく」の字が真鍮でない")
        XCTAssertTrue(link.contains("case .privacy: openURL(destination.url)"), "ポリシーがほかの入口と同じ開き方でない")
    }

    // MARK: - そのほかの下の画面

    func testOtherSubpages() throws {
        // 新しくなったこと: 閉じるは板の 50、矢印は白 35%
        let whatsNew = try AppSources.code("Sources/JourneyPhoto/Features/Settings/WhatsNewView.swift")
        XCTAssertTrue(whatsNew.contains("minHeight: JPHeight.primaryButton"))
        XCTAssertFalse(whatsNew.contains("minHeight: 52"))
        XCTAssertEqual(JPHeight.primaryButton, 50)
        // 意見を送る: 欄の名前は「ご意見」（2026-12-21 に「内容」から。Web と同じ）、添える物は 13
        let feedback = try AppSources.code("Sources/JourneyPhoto/Features/Settings/FeedbackSheet.swift")
        XCTAssertTrue(feedback.contains("JPField(Self.fieldTitle"))
        XCTAssertEqual(FeedbackSheet.fieldTitle, "ご意見")
        XCTAssertFalse(feedback.contains("JPField(L(\"ひとこと\""))
        // 構図一覧: 上のバーの題「撮影ガイド」をやめ、端は 16
        let comp = try AppSources.code("Sources/JourneyPhoto/Features/Settings/CompositionCatalogView.swift")
        XCTAssertFalse(comp.contains("撮影ガイド"))
        XCTAssertTrue(comp.contains(".navigationTitle(CompositionCatalogText.title)"))
        let catalog = try XCTUnwrap(comp.range(of: "struct CompositionCatalogView: View {"))
        let catalogEnd = try XCTUnwrap(comp.range(of: "struct CompositionExplanationView", range: catalog.upperBound..<comp.endIndex))
        XCTAssertTrue(comp[catalog.upperBound..<catalogEnd.lowerBound].contains(".padding(.horizontal, JPSpace.gutter)"))
        // 圏外で開ける旅: 大見出しは設定と同じ 30
        let offline = try AppSources.code("Sources/JourneyPhoto/Features/Trips/OfflineSavedView.swift")
        XCTAssertTrue(offline.contains("Text(OfflineTripText.featureName)\n                    .font(JPFont.display(SettingsLayout.titleSize"))
        // 行きたい場所の光と天気: 設定の下の画面の入れ物・読み込み中は札の骨組み
        let light = try AppSources.code("Sources/JourneyPhoto/Features/Pro/LightForecastView.swift")
        XCTAssertTrue(light.contains("SettingsPage(LightForecastText.screenTitle) {"))
        XCTAssertTrue(light.contains("JPLoadingState(kind: .places)"))
        // 名前の横のバッジ: シートの題と「なし」
        let nameSide = try AppSources.code("Sources/JourneyPhoto/Features/Profile/NameSideBadgeView.swift")
        XCTAssertTrue(nameSide.contains(".navigationTitle(NameSideText.title)"))
        XCTAssertFalse(nameSide.contains("バッジを出さない"))
        XCTAssertEqual(NameSideChoice.intro(isPro: false, verified: false), "出すバッジを1つ選びます。長押しで回せます。")
        // AI への送信: 委託先の名前は出さない。コロンで区切らない
        XCTAssertFalse(AIServerConsentText.askItem.contains(":"))
        XCTAssertEqual(AIServerConsentText.revokeNote, "同意は設定からいつでも取り消せます。")
    }
}
