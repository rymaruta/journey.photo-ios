import XCTest
@testable import JourneyPhoto

/// 設定の並べ直し（2026-10-18 owner「設定の項目多くなってるのでわかりやすいように整理して」
/// 「キャンピングカーなどの入口は基本的に設定の中に入れたい」）。2026-12-10 に案 A（owner「推奨をさらにブラッシュアップしてから、
/// それにしよう」）へ組み直した: アカウント → 通知 → Pro → 見せる相手 → プライバシー → 旅と写真 → ヘルプ → 危ない操作。
///
/// 画面は Linux では描けないので、並びは `SettingsOutline`（値）と元のファイル（作り）の両方で見張る。
/// - 前にあった行が1つも消えていない（場所を移しただけ）
/// - 節の順・節の中の行の順が `SettingsOutline` のとおり
/// - 2026-11-12（案 第10章）: 旅の道具（トランク・キャンピングカー・すれちがい帳・アルバム・旅行プラン）は ≡ メニューへ移した。
///   トランクは口があるときだけ（`SiteMenuView`）。キャンピングカーは 2026-11-23 に消した（札 #709）。
///   すれちがい乗車券の入り切りは「公開範囲とプライバシー」
/// - 危ない操作（ログアウト・アカウントの削除）は最後に、別々の札で、危険の色
final class SettingsOutlineTests: XCTestCase {

    // MARK: - 読む道具

    private func slice(_ text: String, from start: String, to end: String,
                       file: StaticString = #filePath, line: UInt = #line) -> String {
        guard let a = text.range(of: start) else {
            XCTFail("「\(start)」が無い", file: file, line: line)
            return ""
        }
        guard let b = text.range(of: end, range: a.upperBound..<text.endIndex) else {
            XCTFail("「\(start)」の後に「\(end)」が無い", file: file, line: line)
            return ""
        }
        return String(text[a.lowerBound..<b.lowerBound])
    }

    private func assertInOrder(_ parts: [String], in text: String, _ what: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        var cursor = text.startIndex
        for part in parts {
            guard let found = text.range(of: part, range: cursor..<text.endIndex) else {
                XCTFail("\(what): 「\(part)」が無いか、順が違う", file: file, line: line)
                return
            }
            cursor = found.upperBound
        }
    }

    private func id(_ name: String) -> String { ".accessibilityIdentifier(\"\(name)\")" }

    /// 行の目印が置かれているファイル（設定の画面と、設定に札を出す部品）
    private func settingsSources() throws -> String {
        try ["Features/Settings/SettingsView.swift", "Features/Settings/NotificationSettings.swift",
             "Features/Settings/TrunkPrivacySection.swift", "Features/Settings/SettingsAccountRow.swift",
             "Features/Settings/AIServerConsentSettingRow.swift",
             "Features/Pro/ProSettingsSection.swift", "Features/Pro/LightAlertSettingsRows.swift",
             "Features/Trips/OfflineSavedView.swift",
             "Features/Settings/SearchHiddenSettingRow.swift", "Features/Settings/AppIconSettings.swift",
             "Features/Admin/AdminSettingsPage.swift"].map { try AppSources.code("Sources/JourneyPhoto/" + $0) }.joined(separator: "\n")
    }

    /// 設定と、設定から移した道具の置き場（≡ メニュー・2026-11-12）
    private func settingsAndMenuSources() throws -> String {
        try settingsSources() + "\n" + AppSources.code("Sources/JourneyPhoto/Features/Common/SiteMenuView.swift")
    }

    // MARK: - 並び（値）

    /// いちばん上の節の順（2026-12-10 判断・案 A）。危ない操作がいちばん下
    func testOutlineOrder() {
        XCTAssertEqual(SettingsOutline.Part.allCases,
                       [.account, .notifications, .pro, .audience, .privacy, .trips, .help, .danger])
        XCTAssertNil(SettingsOutline.Part.danger.title, "危ない操作の札に眉ラベルを付けている")
        XCTAssertEqual(SettingsOutline.Part.allCases.compactMap(\.title),
                       ["アカウント", "通知", "Pro", "見せる相手", "プライバシー", "旅と写真", "ヘルプ"])
        XCTAssertEqual(SettingsOutline.Part.account.items,
                       ["settings.me", "settings.password", "settings.signinMethods", "settings.admin"])
        XCTAssertEqual(SettingsOutline.Part.notifications.items, ["settings.push", "settings.lightAlert"])
        XCTAssertEqual(SettingsOutline.Part.pro.items, ["settings.pro", "settings.nameSide", "settings.supporterCard"])
        XCTAssertEqual(SettingsOutline.Part.audience.items, ["settings.closeFriends", "settings.blocked"])
        XCTAssertEqual(SettingsOutline.Part.privacy.items,
                       ["settings.pass", "settings.searchHidden", "settings.aiConsent", "settings.trunkPrivacy"])
        XCTAssertEqual(SettingsOutline.Part.trips.items,
                       ["settings.lightForecast", "settings.compositionCatalog", "settings.appIcon", "settings.storage",
                        "settings.offlineTrips"])
        XCTAssertEqual(SettingsOutline.Part.help.items,
                       ["settings.help", "settings.whatsNew", "settings.feedback", "settings.contact", "settings.legal"])
        // 道具の行は設定に無い（≡ にある）
        let topLevel = SettingsOutline.Part.allCases.flatMap(\.items)
        for moved in ["settings.trunk", "settings.camper", "settings.passBook", "settings.albums", "settings.plans",
                      "settings.favorites"] {
            XCTAssertFalse(topLevel.contains(moved), "\(moved) が設定に残っている（≡ へ移した）")
        }
        XCTAssertEqual(SettingsOutline.Part.danger.items, ["settings.logout", "settings.deleteAccount"])
        // 目印は重ならない
        let all = SettingsOutline.Part.allCases.flatMap(\.items) + SettingsOutline.subpages.values.flatMap { $0 }
        XCTAssertEqual(Set(all).count, all.count, "同じ目印が2か所にある")
    }

    /// 英語の節の名前（2026-12-10 の案の頁のとおり）
    func testEnglishPartTitles() {
        let english: [SettingsOutline.Part: String] = [.account: "Account", .notifications: "Notifications", .pro: "Pro",
                                                       .audience: "Who can see", .privacy: "Privacy",
                                                       .trips: "Trips & photos", .help: "Help"]
        let view = try? AppSources.code("Sources/JourneyPhoto/Features/Settings/SettingsView.swift")
        for (part, name) in english {
            // 「Pro」は日本語でも同じ字（`return "Pro"`）
            let written = part == .pro ? "return \"Pro\"" : "\"\(name)\")"
            XCTAssertTrue(view?.contains(written) ?? false, "\(part) の英語の名前が「\(name)」でない")
        }
    }

    /// 🔴 人によって出たり消えたりする行は、どれも節の最後（出なくてもほかの行の位置が動かない・2026-12-10 判断）
    func testConditionalRowsSitAtTheEndOfTheirPart() {
        XCTAssertEqual(SettingsOutline.conditional,
                       ["settings.signinMethods", "settings.admin", "settings.supporterCard", "settings.trunkPrivacy",
                        "settings.offlineTrips"])
        for part in SettingsOutline.Part.allCases {
            let items = part.items
            guard let first = items.firstIndex(where: SettingsOutline.conditional.contains) else { continue }
            XCTAssertTrue(items[first...].allSatisfy(SettingsOutline.conditional.contains),
                          "\(part) の出し分けのある行の後ろに、いつも出る行がある（位置が動く）: \(items)")
        }
        // 出し分けのある行は全部どこかの節にある
        let all = Set(SettingsOutline.Part.allCases.flatMap(\.items))
        XCTAssertTrue(SettingsOutline.conditional.isSubset(of: all))
    }

    /// いちばん上は一目で見渡せる長さ: 節は 8 つまで・どの節も 6 行まで（長いものは下の画面へ）
    func testTopLevelStaysShort() {
        XCTAssertLessThanOrEqual(SettingsOutline.Part.allCases.count, 8)
        for part in SettingsOutline.Part.allCases {
            XCTAssertLessThanOrEqual(part.items.count, 6, "\(part) の節が長い")
        }
        // 長かった2つ（トランクの見本・一時保存した写真）は下の画面
        XCTAssertEqual(SettingsOutline.subpages["settings.trunkPrivacy"],
                       ["settings.showTrunk", "settings.ticketInTrunk", "settings.showTrunk.preview"])
        XCTAssertEqual(SettingsOutline.subpages["settings.storage"], ["settings.cache", "settings.clearCache"])
    }

    /// 入切の値は文字で言う（色だけで状態を伝えない）
    func testOnOffIsSpelledOut() {
        XCTAssertFalse(SettingsOutline.onOff(true).isEmpty)
        XCTAssertNotEqual(SettingsOutline.onOff(true), SettingsOutline.onOff(false))
        XCTAssertEqual(SettingsOutline.onOff(true), L("オン", "On"))
        XCTAssertEqual(SettingsOutline.onOff(false), L("オフ", "Off"))
    }

    // MARK: - 行の字（2026-12-10 判断・案 A）

    /// 説明は 13pt の text-2、題と説明の間 3、右の値も text-2、矢印は 13pt の白 35%。外へ出る行は ↗
    func testRowTypeValues() throws {
        XCTAssertEqual(JPRowStyle.detailSize, 13)
        XCTAssertEqual(JPRowStyle.titleDetailGap, 3)
        XCTAssertEqual(JPRowStyle.chevronSize, 13)
        XCTAssertEqual(JPRowStyle.chevronOpacity, 0.35)
        XCTAssertEqual(JPTypeScale.footnote, JPRowStyle.detailSize, "説明の字が Footnote（13）でない")
        XCTAssertEqual(JPRowStyle.Trailing.chevron.symbol, "chevron.right")
        XCTAssertEqual(JPRowStyle.Trailing.external.symbol, "arrow.up.right")
        XCTAssertNil(JPRowStyle.Trailing.none.symbol)
        XCTAssertEqual(JPRowStyle.trailing(chevron: true, external: false), .chevron)
        XCTAssertEqual(JPRowStyle.trailing(chevron: true, external: true), .external)
        XCTAssertEqual(JPRowStyle.trailing(chevron: false, external: false), .none)
        // text-2（#B8B8B8）は黒地の札の上で 4.5:1 を超える
        XCTAssertGreaterThanOrEqual(BrandPalette.contrast(BrandPalette.text2, BrandPalette.surface), 4.5)
        let parts = try AppSources.code("Sources/JourneyPhoto/Core/Design/FormParts.swift")
        let rowText = slice(parts, from: "private struct JPRowText: View {", to: "struct JPToggleRow: View {")
        assertInOrder(["VStack(alignment: .leading, spacing: JPRowStyle.titleDetailGap)", ".font(JPRowStyle.detailFont)",
                       ".foregroundStyle(JPRowStyle.detailColor)"], in: rowText, "行の説明の字")
        // 題と説明の2段は、行と入切の行で同じ部品（前は 3 と 4 で割れていた）
        let toggle = slice(parts, from: "struct JPToggleRow: View {", to: "struct JPRowLabel: View {")
        XCTAssertTrue(toggle.contains("JPRowText(title: title, detail: detail, pro: pro)"))
        // 🔴 入切は行全体を押せる範囲にする（Mac run 2283・2289: Toggle の題の側を押しても入切せず、
        // 入切の要素は字の高さ 36.67pt だった）。行の最小の高さは 44 以上、押したら切り替え、押せないときは変えない
        XCTAssertGreaterThanOrEqual(JPRowStyle.rowMinHeight, WebTheme.minTapTarget)
        XCTAssertEqual(JPRowStyle.tappedToggle(isOn: false, isEnabled: true), true)
        XCTAssertEqual(JPRowStyle.tappedToggle(isOn: true, isEnabled: true), false)
        XCTAssertNil(JPRowStyle.tappedToggle(isOn: true, isEnabled: false), "押せない間に入切が変わる")
        assertInOrder([".allowsHitTesting(false)", ".frame(minHeight: JPRowStyle.rowMinHeight)", ".contentShape(Rectangle())",
                       ".onTapGesture {", "JPRowStyle.tappedToggle(isOn: isOn, isEnabled: isEnabled)",
                       ".accessibilityRepresentation {", "Toggle(JPRowStyle.spokenLabel(title: title, detail: detail, pro: pro), isOn: $isOn)"],
                      in: toggle, "入切の押せる範囲")
        // 表す入切は字だけの軽い形（Mac run 2292: 見た目の行の部品を入れ子にした形で、すれちがいの設定の主の糸が戻らなかった）
        let representation = toggle.components(separatedBy: ".accessibilityRepresentation {").last ?? ""
        XCTAssertFalse(representation.contains("JPRowText("), "表す入切に見た目の行の部品を入れ子にしている")
        XCTAssertEqual(JPRowStyle.spokenLabel(title: "夕方にまとめて受け取る", detail: "その日の分を、18時にまとめて受け取ります", pro: false),
                       "夕方にまとめて受け取る、その日の分を、18時にまとめて受け取ります")
        XCTAssertEqual(JPRowStyle.spokenLabel(title: "朝焼けの前の晩に知らせる", detail: nil, pro: true), "朝焼けの前の晩に知らせる、Pro")
        XCTAssertEqual(JPRowStyle.spokenLabel(title: "公開する", detail: "", pro: false), "公開する")
        let row = slice(parts, from: "struct JPRowLabel: View {", to: "struct JPRowButtonStyle")
        // アクセシビリティの大きな文字だけ値を題の下へ。ふつうの大きさでは右のまま1行で切る（確かめ役の指摘・
        // `ViewThatFits` だと、ふつうの文字でも長い値が題の下へ落ちた）
        XCTAssertTrue(JPRowStyle.valueBelowTitle(isAccessibilitySize: true))
        XCTAssertFalse(JPRowStyle.valueBelowTitle(isAccessibilitySize: false), "ふつうの文字で値が題の下へ落ちる")
        XCTAssertFalse(row.contains("ViewThatFits"), "値の置き場を幅で決めている")
        assertInOrder(["JPRowStyle.valueBelowTitle(isAccessibilitySize: typeSize.isAccessibilitySize)", "valueBelow: value)",
                       "Text(value)", ".lineLimit(1)"], in: row, "値の置き場")
        XCTAssertFalse(row.contains("WebTheme.faint"), "行の説明・値が白 60% のまま")
    }

    /// 眉ラベルは大文字にしない（「PRO」「NOTIFICATIONS」にしない・2026-12-10）
    func testEyebrowIsNotUppercased() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Settings/SettingsView.swift")
        let group = slice(view, from: "struct SettingsGroup<Content: View>: View {", to: "struct SettingsActionLabel")
        XCTAssertTrue(group.contains("Text(eyebrow: title)"))
        XCTAssertTrue(group.contains(".font(JPFont.eyebrow)"))
        XCTAssertFalse(group.contains(".jpEyebrow()"), "設定の眉ラベルが大文字になる（jpEyebrow は大文字にする）")
    }

    /// 呼び名をそろえる（2026-12-10 判断・案 A）
    func testNamesMatchAcrossScreens() throws {
        XCTAssertEqual(OfflineTripText.featureName, "圏外で開ける旅")
        XCTAssertEqual(LightForecastText.screenTitle, "行きたい場所の光と天気")
        XCTAssertEqual(NameSideText.title, "名前の横のバッジ")
        XCTAssertEqual(NameSideText.none, "なし")
        XCTAssertEqual(CompositionCatalogText.title, "構図一覧")
        XCTAssertEqual(SettingsStorageText.cacheTitle, "一時保存した写真")
        XCTAssertEqual(SettingsStorageText.clearTitle(cleared: false), "一時保存した写真を消す")
        XCTAssertEqual(SettingsStorageText.clearTitle(cleared: true), "消しました")
        XCTAssertEqual(LightAlertSettingsText.toggleTitle, "朝焼けの前の晩に知らせる")
        // 言い切らない文（「…前の晩に。」）をやめた
        XCTAssertFalse(LightAlertSettingsText.toggleDetail.hasSuffix("に。"))
        // 「控え」「電波なしで使える旅」「撮影ガイド」を設定と下の画面に残さない
        for path in ["Features/Settings/SettingsView.swift", "Features/Trips/OfflineSavedView.swift",
                     "Features/Settings/CompositionCatalogView.swift", "Features/Pro/PaywallView.swift"] {
            let text = try AppSources.code("Sources/JourneyPhoto/" + path)
            for word in ["L(\"写真の控え\"", "L(\"控えを空にする\"", "電波なしで使える旅", "L(\"撮影ガイド\""] {
                XCTAssertFalse(text.contains(word), "\(path) に「\(word)」が残っている")
            }
        }
        // 説明に中黒を使わない
        for text in [HelpLink.detail, SearchHiddenSettingText.title, SearchHiddenSettingText.detail,
                     AIServerConsentText.settingDetail, LightAlertSettingsText.toggleDetail,
                     SettingsStorageText.cacheDetail] {
            XCTAssertFalse(text.contains("・") || text.contains("·"), "中黒で区切っている: \(text)")
        }
    }

    /// 頭の札: 渡されたプロフィールがあれば、読めなくてもそれを出し続ける。無ければ「読めなかった」
    func testProfileLoadKeepsWhatItHad() throws {
        let profile = try JSONDecoder.api.decode(UserProfile.self, from: Data(#"{"userId":"u1","username":"tabi"}"#.utf8))
        XCTAssertEqual(SettingsProfileLoad.next(current: .loading, fresh: profile), .loaded(profile))
        XCTAssertEqual(SettingsProfileLoad.next(current: .loading, fresh: nil), .failed)
        XCTAssertEqual(SettingsProfileLoad.next(current: .loaded(profile), fresh: nil), .loaded(profile),
                       "前に読めたのに、読み直しの失敗で「読み込めませんでした」に替わった")
        XCTAssertEqual(SettingsProfileLoad.next(current: .failed, fresh: profile), .loaded(profile))
        XCTAssertEqual(SettingsAccountRowStyle.handle("tabi"), "@tabi")
        XCTAssertNil(SettingsAccountRowStyle.handle(nil))
        XCTAssertNil(SettingsAccountRowStyle.handle("  "))
        XCTAssertEqual(SettingsAccountRowStyle.face, 44)
        XCTAssertEqual(SettingsAccountRowStyle.failedTitle, "読み込めませんでした")
        // マイページは読んであるプロフィールを渡す（開いたときから頭の札がそろう）
        let mypage = try AppSources.code("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        XCTAssertTrue(mypage.contains("NavigationLink { SettingsView(profile: model.profile) } label: {"))
        // 頭の札は押せない（矢印も行き先も無い）。読めなかったら「もう一度試す」
        let row = try AppSources.code("Sources/JourneyPhoto/Features/Settings/SettingsAccountRow.swift")
        XCTAssertFalse(row.contains("NavigationLink"), "自分の行が押せる")
        XCTAssertFalse(row.contains("chevron.right"))
        XCTAssertTrue(row.contains("RetryButton(isBusy: isRetrying, compact: true, action: retry)"))
    }

    /// 端末で通知が許可されていない（断られた）ときだけ、押すと設定が開く帯
    func testNotAllowedBandOnlyWhenDenied() throws {
        XCTAssertTrue(PushSettingsRule.showsNotAllowedBand(permission: .denied))
        for p in [PushPermission.unknown, .notDetermined, .allowed] {
            XCTAssertFalse(PushSettingsRule.showsNotAllowedBand(permission: p), "\(p) で帯を出している")
        }
        XCTAssertEqual(LightAlertPushNotice.notAllowed.title, "通知が許可されていません")
        XCTAssertEqual(LightAlertPushNotice.notAllowed.detail, "押すと iPhone の設定が開きます")
        let page = try AppSources.code("Sources/JourneyPhoto/Features/Settings/NotificationSettings.swift")
        let group = slice(page, from: "struct PushSettingsGroup: View {", to: "enum PushSettingsRule")
        assertInOrder([id("settings.push"), "if PushSettingsRule.showsNotAllowedBand(permission: push.permission) {",
                       "PushOffNoticeRow(notice: .notAllowed,", "UIApplication.openNotificationSettingsURLString",
                       "LightAlertSettingsRows(profile: profile, isLoading: profileLoading)"], in: group, "通知の札")
        XCTAssertFalse(group.contains("「設定 → 通知 → Journey Photo」"), "許可の案内が押せない文のまま")
        // 朝焼けの入切の帯は、許可されていない帯と重ねない（値は `PushPrimerTests` が見る）
        let rows = try AppSources.code("Sources/JourneyPhoto/Features/Pro/LightAlertSettingsRows.swift")
        XCTAssertTrue(rows.contains("LightAlertPushNotice.inNotificationsCard("))
    }

    /// 下の画面（データとストレージ）で一時保存した写真を消して戻ったら、いちばん上の行の値を読み直す
    func testCacheSizeIsReadAgainOnReturn() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Settings/SettingsView.swift")
        let list = slice(view, from: "private var list: some View {", to: "private func section<")
        XCTAssertTrue(list.contains(".onAppear { cacheSize = Self.formattedCacheSize() }"),
                      "下の画面から戻っても一時保存した写真の大きさが古いまま")
        let trips = slice(view, from: "private var tripsSection: some View {", to: "private var helpSection")
        XCTAssertTrue(trips.contains("detail: SettingsStorageText.cacheTitle, value: cacheSize)"))
    }

    /// いいねした写真は ≡ メニューだけ（2026-11-12・ログインしているときだけ）。構図一覧・データとストレージは設定にいつも
    func testFavoritesOnlyInTheMenu() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Settings/SettingsView.swift")
        let trips = slice(view, from: "private var tripsSection: some View {", to: "private var helpSection")
        XCTAssertFalse(trips.contains("FavoritesView()"), "いいねした写真が設定にも残っている（≡ と重なる）")
        // 構図一覧・データとストレージは、ログインの出し分けの外（光と天気の行の `if` を閉じた後、圏外の旅の `if` の前）
        let always = slice(trips, from: "LightForecastSettingsRow(profile: myProfile)\n                JPCardDivider()\n            }",
                           to: "OfflineSavedSettingsRow(")
        assertInOrder(["CompositionCatalogView()", id("settings.compositionCatalog"), "AppIconSettingsRow()",
                       "SettingsStoragePage()", id("settings.storage"), "if auth.userId != nil {"], in: always, "旅と写真")
        XCTAssertEqual(always.components(separatedBy: "if auth.userId != nil {").count, 2,
                       "構図一覧・データとストレージを未ログインで隠している")
        let menu = try AppSources.code("Sources/JourneyPhoto/Features/Common/SiteMenuView.swift")
        assertInOrder(["if auth.userId != nil {", "FavoritesView()", "\"menu.favorites\""], in: menu, "≡ のいいねした写真")
    }

    // MARK: - 消えていない（作り）

    /// 並べ直す前の設定にあった行が、全部どこかに残っている（場所と呼び名を変えただけ）
    func testNoRowWasRemoved() throws {
        // 2026-11-12: 道具の行は ≡ メニューへ移した（消していない）ので、設定と ≡ を合わせて見る
        let settings = try settingsAndMenuSources()
        let before = [
            "L(\"プッシュ通知を受け取る\"", "PassTicket.featureName", "TrunkEntryText.title",
            "L(\"ブロックした人\"", "L(\"親しい友達\"", "L(\"トランクを見せる\"", "L(\"わたしの乗車券もトランクに入れる\"",
            "Labels.Navigation.favorites", "Labels.Navigation.albums", "CompositionCatalogText.title",
            "SettingsStorageText.cacheTitle", "SettingsStorageText.clearTitle(", "L(\"パスワードを変える\"",
            "L(\"新しくなったこと\"", "L(\"利用規約とプライバシーポリシー\"", "L(\"問い合わせ\"", "L(\"アカウントの削除\"",
            "Labels.Navigation.logout", "TrunkPrivacyPreview(model:", "ProSettingsSection(profile: myProfile",
            "LightForecastSettingsRow(profile: myProfile)", "OfflineSavedSettingsRow(", "LightAlertSettingsRows(profile: profile,",
            "SearchHiddenSettingRow(profile: myProfile)", "AIServerConsentSettingRow()", "SigninMethodsView()",
        ]
        for row in before {
            XCTAssertTrue(settings.contains(row), "設定から「\(row)」の行が消えた")
        }
        // 行き先の画面も全部つながっている（設定か ≡ のどちらか）
        for destination in ["PassSettingsView()", "TrunkView(ownerName:", "BlockedUsersView()", "CloseFriendsView()",
                            "FavoritesView()", "AlbumsView()", "CompositionCatalogView()", "ChangePasswordView()",
                            "LegalLinksView()", "DeleteAccountView(profile: myProfile)", "SettingsTrunkPrivacyPage(",
                            "SettingsStoragePage()", "PassBookView()", "TripPlansView()", "LightForecastView()",
                            "showWhatsNew = true", "Link(destination: contact)", "auth.startSigningOut {"] {
            XCTAssertTrue(settings.contains(destination), "設定から「\(destination)」へ行けない")
        }
    }

    /// `SettingsOutline` の目印は全部、画面のどこかに置かれている（並びの表と画面がずれない）
    func testEveryOutlineIdIsWired() throws {
        let settings = try settingsSources()
        let all = SettingsOutline.Part.allCases.flatMap(\.items) + SettingsOutline.subpages.values.flatMap { $0 }
        for name in all {
            XCTAssertTrue(settings.contains(id(name)), "「\(name)」の目印が画面に無い")
        }
    }

    // MARK: - 並び（作り）

    /// 画面の節の順が `SettingsOutline` のとおり
    func testScreenFollowsTheOutline() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Settings/SettingsView.swift")
        let list = slice(view, from: "private var list: some View {", to: "Text(versionLine)")
        assertInOrder(["accountSection",
                       "PushSettingsGroup(title: SettingsOutline.Part.notifications.title, profile: myProfile,",
                       "ProSettingsSection(profile: myProfile, isLoading: profileLoad == .loading)", "audienceSection", "privacySection",
                       "tripsSection", "helpSection", "logoutSection", "deleteSection"], in: list, "設定の節の順")
        XCTAssertFalse(list.contains("tripToolsSection"), "「旅の道具」の節が設定に戻った（≡ へ移した）")
        // 節の中の行の順
        let account = slice(view, from: "private var accountSection: some View {", to: "private func loadSigninMethodsAvailability")
        assertInOrder(["SettingsOutline.Part.account.title", "SettingsAccountRow(load: profileLoad",
                       id("settings.password"), "if signinMethodsAvailable {", id("settings.signinMethods")],
                      in: account, "アカウントの順")
        let audience = slice(view, from: "private var audienceSection: some View {", to: "private var passRow")
        assertInOrder(["SettingsOutline.Part.audience.title", id("settings.closeFriends"), id("settings.blocked")],
                      in: audience, "見せる相手の順")
        let privacy = slice(view, from: "private var privacySection: some View {", to: "private var tripsSection")
        assertInOrder(["SettingsOutline.Part.privacy.title", "passRow", "SearchHiddenSettingRow(profile: myProfile)",
                       "AIServerConsentSettingRow()", "if showsTrunkPrivacy {", id("settings.trunkPrivacy")],
                      in: privacy, "プライバシーの順")
        let trips = slice(view, from: "private var tripsSection: some View {", to: "private var helpSection")
        assertInOrder(["SettingsOutline.Part.trips.title", "LightForecastSettingsRow(profile: myProfile)",
                       id("settings.compositionCatalog"), "AppIconSettingsRow()", id("settings.storage"),
                       "OfflineSavedSettingsRow("],
                      in: trips, "旅と写真の順")
        let help = slice(view, from: "private var helpSection: some View {", to: "private var logoutSection")
        assertInOrder(["SettingsOutline.Part.help.title", id("settings.help"), id("settings.whatsNew"),
                       id("settings.feedback"), id("settings.contact"), id("settings.legal")], in: help, "ヘルプの順")
        // 外へ出る行（Web の使い方・メールの問い合わせ）は ↗
        XCTAssertEqual(help.components(separatedBy: "external: true").count, 3, "外へ出る2行に ↗ が無い")
        // Pro の節: 買う → 名前の横のバッジ → サポーター証（出し分けがあるので最後）
        let pro = try AppSources.code("Sources/JourneyPhoto/Features/Pro/ProSettingsSection.swift")
        assertInOrder(["SettingsGroup(SettingsOutline.Part.pro.title) {", "proRow", id("settings.nameSide"),
                       "profile.supporterInfo", id("settings.supporterCard")], in: pro, "Pro の順")
        XCTAssertFalse(pro.contains("OfflineSavedSettingsRow("), "Pro の節に圏外の旅が残っている")
        XCTAssertFalse(pro.contains("LightAlertSettingsRows("), "Pro の節に朝焼けの入切が残っている")
        // ヘルプ・構図一覧は未ログインでも出す（審査 1.2 の連絡先）
        let signedOut = slice(list, from: "privacySection\n                }", to: "if auth.userId != nil {")
        assertInOrder(["tripsSection", "helpSection"], in: signedOut, "未ログインでも出す節")
        // 長い見本はいちばん上に置かない
        XCTAssertFalse(list.contains("TrunkPrivacyPreview("), "トランクの見本がいちばん上の画面に戻った")
        XCTAssertFalse(list.contains("TrunkShowRow("))
    }

    // MARK: - 旅の道具の入口

    /// トランクは口があるときだけ（今の決まりのまま）。出さないときは区切り線も出さない
    func testTrunkRowOnlyWhenAvailable() throws {
        // 2026-11-12: 行は ≡ メニュー（`SiteMenuView.trunkRow`）
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Common/SiteMenuView.swift")
        let row = slice(view, from: "private var trunkRow: some View {", to: "private var footer")
        // 2026-11-23（札 #709）: 説明の行で「いま何があるか」、右に貼っていないラベルの件数バッジ
        assertInOrder(["if TrunkEntryRule.shows(signedIn: auth.userId != nil, available: trunkAvailability.isAvailable) {",
                       "TrunkView(ownerName: name)", ".onDisappear { trunkEntry.markStale() }",
                       "note: TrunkEntryText.stock(trunkEntry.summary)", "badge: TrunkEntryText.badge(trunkEntry.summary)",
                       "\"menu.trunk\""],
                      in: row, "旅のトランクの行")
        XCTAssertTrue(TrunkEntryRule.shows(signedIn: true, available: true))
        XCTAssertFalse(TrunkEntryRule.shows(signedIn: true, available: false))
    }

    /// キャンピングカー（とおまわり号）の入口は 2026-11-23 に消した（札 #709）。メニュー・マイページ・ほかの人のページの
    /// どこにも戻っていない。マイページの旅の記録のほかの行は残っている
    func testCamperEntriesAreGone() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Settings/SettingsView.swift")
        let menu = try AppSources.code("Sources/JourneyPhoto/Features/Common/SiteMenuView.swift")
        XCTAssertFalse(menu.contains("camperRow"), "メニューにとおまわり号の行が戻った")
        XCTAssertFalse(menu.contains(#""menu.camper""#))
        let page = try AppSources.code("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        let card = slice(page, from: "private var tripToolsCard: some View {", to: "nonisolated static func wishlistPool")
        XCTAssertFalse(card.contains(#""trips.camper""#), "マイページにとおまわり号の行が戻った")
        XCTAssertFalse(page.contains("Camper"), "マイページにとおまわり号の部品が残っている")
        // 2026-12-11（札 #875 の3）: マイページの荷札は旅行プランと共同アルバムだけ。トランクとすれちがい帳はメニューへ移した
        XCTAssertTrue(card.contains("ForEach(TripTool.allCases)"), "マイページの旅の道具の荷札が消えた")
        XCTAssertEqual(TripTool.allCases.map(\.identifier), ["trips.plans", "trips.albums"])
        XCTAssertTrue(menu.contains(id("menu.trunk")), "メニューの旅のトランクの行が消えた")
        XCTAssertTrue(menu.contains(id("menu.pass")), "メニューのすれちがいの行が消えた")
        let profile = try AppSources.code("Sources/JourneyPhoto/Features/Profile/UserProfileView.swift")
        XCTAssertFalse(profile.contains(#""profile.camper""#), "ほかの人のページに「とおまわり号を訪ねる」が戻った")
        // キャンプ場は #339 で外した（`trips.camper` に `trips.camp` が含まれるので識別子は引用ごと見る）
        XCTAssertFalse(card.contains(#""trips.camp""#), "マイページにキャンプ場の行が残っている")
        XCTAssertFalse(card.contains("CampHomeView"), "マイページにキャンプ場の行き先が残っている")
        XCTAssertFalse(view.contains(#""settings.camp""#), "設定にキャンプ場の行が残っている")
        XCTAssertFalse(view.contains("CampHomeView"), "設定にキャンプ場の行き先が残っている")
    }

    // MARK: - 危ない操作

    /// ログアウトとアカウントの削除は最後に、別々の札で。危険の色は削除だけ（板: danger は削除・通報・エラー文）。
    /// ログアウトは白い行（メニューと同じく控えめ）
    func testDangerRowsAreLastAndApart() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Settings/SettingsView.swift")
        let logout = slice(view, from: "private var logoutSection: some View {", to: "private var deleteSection")
        assertInOrder(["section(nil) {", "auth.startSigningOut {", "JPRowLabel(title: isSigningOut", "chevron: false)",
                       id("settings.logout")], in: logout, "ログアウト")
        XCTAssertFalse(logout.contains("WebTheme.danger"), "ログアウトを危険の色にしている")
        XCTAssertFalse(logout.contains("SettingsActionLabel("), "ログアウトが色の行になっている")
        XCTAssertFalse(logout.contains("DeleteAccountView"), "ログアウトと削除が同じ札にある")
        let delete = slice(view, from: "private var deleteSection: some View {", to: "enum SettingsOutline")
        assertInOrder(["section(nil) {", "DeleteAccountView(profile: myProfile)", "color: WebTheme.danger",
                       id("settings.deleteAccount")], in: delete, "アカウントの削除")
        XCTAssertFalse(view.contains("role: .destructive"), "系統の赤を画面の行に出している")
    }

    /// 下の画面は設定と同じ形（明朝の大見出し・眉ラベルの節・黒地）。控えを空にするは真鍮の字
    func testSubpagesShareTheSettingsLook() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Settings/SettingsView.swift")
        let page = slice(view, from: "struct SettingsPage<Content: View>: View {", to: "struct SettingsTrunkPrivacyPage")
        assertInOrder(["JPFont.display(SettingsLayout.titleSize, relativeTo: .largeTitle)", ".accessibilityAddTraits(.isHeader)",
                       "content", ".webScreen()", ".navigationTitle(title)"], in: page, "下の画面の形")
        let trunk = slice(view, from: "struct SettingsTrunkPrivacyPage: View {", to: "struct SettingsStoragePage")
        assertInOrder(["TrunkShowRow(model: model, service: environment.trunk)",
                       "TrunkPrivacyPreview(model: model, profile: profile, userId: userId)"], in: trunk, "トランクを見せる")
        let storage = slice(view, from: "struct SettingsStoragePage: View {", to: "enum SettingsLayout")
        assertInOrder(["URLCache.shared.removeAllCachedResponses()", "cleared = true",
                       "SettingsActionLabel(title: SettingsStorageText.clearTitle(cleared: cleared),",
                       ".disabled(cleared)"],
                      in: storage, "データとストレージ")
    }

    // MARK: - お知らせ（2026-11-18 判断・案 B7）

    /// お知らせ（ベル）の画面の歯車は、設定のいちばん上ではなくお知らせの入切だけの画面を開く
    func testBellGearOpensNotificationSettings() throws {
        let bell = try AppSources.code("Sources/JourneyPhoto/Features/Notifications/NotificationsView.swift")
        XCTAssertTrue(bell.contains("NavigationLink { NotificationSettingsPage() } label: {"),
                      "ベルの歯車がお知らせの入切の画面を開かない")
        XCTAssertFalse(bell.contains("SettingsView()"), "ベルの歯車が設定のいちばん上を開いている")
        // 入切の札は設定と同じもの（写しを作らない）。お知らせだけの画面では題と重なるので眉ラベルなし
        let page = try AppSources.code("Sources/JourneyPhoto/Features/Settings/NotificationSettings.swift")
        let body = slice(page, from: "struct NotificationSettingsPage: View {", to: "\n}")
        XCTAssertTrue(body.contains("PushSettingsGroup(title: nil, profile: profile, profileLoading: loading)"))
        XCTAssertTrue(body.contains("SettingsPage("), "設定の下の画面と同じ入れ物でない")
        // 読めなかったときに朝焼けの行を黙って消さない（「もう一度」を出す。前に読めた値があればそのまま）
        XCTAssertTrue(NotificationSettingsRule.showsRetry(loadFailed: true, hasProfile: false))
        XCTAssertFalse(NotificationSettingsRule.showsRetry(loadFailed: true, hasProfile: true))
        XCTAssertFalse(NotificationSettingsRule.showsRetry(loadFailed: false, hasProfile: false))
        XCTAssertTrue(body.contains("ErrorBanner(message: NotificationSettingsRule.loadFailedMessage"))
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Settings/SettingsView.swift")
        XCTAssertFalse(view.contains("JPToggleRow(title: L(\"プッシュ通知を受け取る\""), "設定に入切の写しがある")
        XCTAssertEqual(page.components(separatedBy: "JPToggleRow(title: L(\"プッシュ通知を受け取る\"").count, 2)
    }

    /// Pro でない人には「前の晩に知らせる」をオンに見せない（既定は受け取るでも、届かない）
    func testLightAlertLooksOffWhenNotPro() throws {
        XCTAssertFalse(LightAlertToggleRule.shownOn(wants: true, knownNotPro: true), "Pro でない人にオンに見える")
        XCTAssertTrue(LightAlertToggleRule.shownOn(wants: true, knownNotPro: false))
        XCTAssertFalse(LightAlertToggleRule.shownOn(wants: false, knownNotPro: false))
        XCTAssertFalse(LightAlertToggleRule.shownOn(wants: false, knownNotPro: true))
        let rows = try AppSources.code("Sources/JourneyPhoto/Features/Pro/LightAlertSettingsRows.swift")
        let binding = slice(rows, from: "private var binding: Binding<Bool> {", to: "struct LightForecastSettingsRow: View {")
        XCTAssertTrue(binding.contains("get: { LightAlertToggleRule.shownOn(wants: wants, knownNotPro: knownNotPro) }"),
                      "入切がプロフィールの値をそのまま映している")
        // 押したら今までどおり Pro の案内（値は送らない）
        assertInOrder(["guard !knownNotPro else {", "paywall.open(store: store)", "return"], in: binding, "Pro でない人が押した")
    }
}
