import XCTest
@testable import JourneyPhoto

/// 設定の並べ直し（2026-10-18 owner「設定の項目多くなってるのでわかりやすいように整理して」
/// 「キャンピングカーなどの入口は基本的に設定の中に入れたい」）。2026-12-10 に案 A（owner「推奨をさらにブラッシュアップしてから、
/// それにしよう」）へ組み直した: アカウント → 通知 → Pro → 見せる相手 → プライバシー → 旅と写真 → ヘルプ → 危ない操作。
///
/// 画面は Linux では描けないので、並びは `SettingsOutline`（値）で見張る。
/// - 前にあった行が1つも消えていない（場所を移しただけ）
/// - 節の順・節の中の行の順が `SettingsOutline` のとおり
/// - 2026-11-12（案 第10章）: 旅の道具（トランク・キャンピングカー・すれちがい帳・アルバム・旅行プラン）は ≡ メニューへ移した。
///   トランクは口があるときだけ（`SiteMenuView`）。キャンピングカーは 2026-11-23 に消した（札 #709）。
///   すれちがい乗車券の入り切りは「公開範囲とプライバシー」
/// - 危ない操作（ログアウト・アカウントの削除）は最後に、別々の札で、危険の色
final class SettingsOutlineTests: XCTestCase {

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
                       ["settings.pass", "settings.searchHidden", "settings.aiConsent",
                        "settings.photoPlaceAI", "settings.placeParts", "settings.trunkPrivacy"])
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

    /// 🔴 人によって出たり消えたりする行は、どれも節の最後（出なくてもほかの行の位置が動かない・2026-12-10 判断）
    func testConditionalRowsSitAtTheEndOfTheirPart() {
        XCTAssertEqual(SettingsOutline.conditional,
                       ["settings.signinMethods", "settings.admin", "settings.supporterCard", "settings.placeParts", "settings.trunkPrivacy",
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
        // 🔴 入切は行全体を押せる範囲にする（Mac run 2283・2289: Toggle の題の側を押しても入切せず、
        // 入切の要素は字の高さ 36.67pt だった）。行の最小の高さは 44 以上、押したら切り替え、押せないときは変えない
        XCTAssertGreaterThanOrEqual(JPRowStyle.rowMinHeight, WebTheme.minTapTarget)
        XCTAssertEqual(JPRowStyle.tappedToggle(isOn: false, isEnabled: true), true)
        XCTAssertEqual(JPRowStyle.tappedToggle(isOn: true, isEnabled: true), false)
        XCTAssertNil(JPRowStyle.tappedToggle(isOn: true, isEnabled: false), "押せない間に入切が変わる")
        XCTAssertEqual(JPRowStyle.spokenLabel(title: "夕方にまとめて受け取る", detail: "その日の分を、18時にまとめて受け取ります", pro: false),
                       "夕方にまとめて受け取る、その日の分を、18時にまとめて受け取ります")
        XCTAssertEqual(JPRowStyle.spokenLabel(title: "朝焼けの前の晩に知らせる", detail: nil, pro: true), "朝焼けの前の晩に知らせる、Pro")
        XCTAssertEqual(JPRowStyle.spokenLabel(title: "公開する", detail: "", pro: false), "公開する")
        // アクセシビリティの大きな文字だけ値を題の下へ。ふつうの大きさでは右のまま1行で切る（確かめ役の指摘・
        // `ViewThatFits` だと、ふつうの文字でも長い値が題の下へ落ちた）
        XCTAssertTrue(JPRowStyle.valueBelowTitle(isAccessibilitySize: true))
        XCTAssertFalse(JPRowStyle.valueBelowTitle(isAccessibilitySize: false), "ふつうの文字で値が題の下へ落ちる")
    }

    /// 呼び名をそろえる（2026-12-10 判断・案 A）
    func testNamesMatchAcrossScreens() throws {
        XCTAssertEqual(OfflineTripText.featureName, "圏外で開ける旅")
        XCTAssertEqual(LightForecastText.screenTitle, "朝焼けと夕焼けの予報")
        // 題から外した「行きたい場所の」は一覧の眉とメニューの小さい字で補う（Web の眉と同じ・2026-12-21）
        XCTAssertEqual(LightForecastText.weekEyebrow, "行きたい場所の今週の予報")
        XCTAssertEqual(LightForecastText.menuNote, "行きたい場所の今週の予報\u{2002}Pro")
        XCTAssertEqual(NameSideText.title, "名前の横のバッジ")
        XCTAssertEqual(NameSideText.none, "なし")
        XCTAssertEqual(CompositionCatalogText.title, "構図一覧")
        XCTAssertEqual(SettingsStorageText.cacheTitle, "一時保存した写真")
        XCTAssertEqual(SettingsStorageText.clearTitle(cleared: false), "一時保存した写真を消す")
        XCTAssertEqual(SettingsStorageText.clearTitle(cleared: true), "消しました")
        XCTAssertEqual(LightAlertSettingsText.toggleTitle, "朝焼けの前の晩に知らせる")
        // 言い切らない文（「…前の晩に。」）をやめた
        XCTAssertFalse(LightAlertSettingsText.toggleDetail.hasSuffix("に。"))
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
    }

    /// 端末で通知が許可されていない（断られた）ときだけ、押すと設定が開く帯
    func testNotAllowedBandOnlyWhenDenied() throws {
        XCTAssertTrue(PushSettingsRule.showsNotAllowedBand(permission: .denied))
        for p in [PushPermission.unknown, .notDetermined, .allowed] {
            XCTAssertFalse(PushSettingsRule.showsNotAllowedBand(permission: p), "\(p) で帯を出している")
        }
        XCTAssertEqual(LightAlertPushNotice.notAllowed.title, "通知が許可されていません")
        XCTAssertEqual(LightAlertPushNotice.notAllowed.detail, "押すと iPhone の設定が開きます")
    }

    // MARK: - 旅の道具の入口

    /// トランクは口があるときだけ（今の決まりのまま）。出さないときは区切り線も出さない
    func testTrunkRowOnlyWhenAvailable() throws {
        XCTAssertTrue(TrunkEntryRule.shows(signedIn: true, available: true))
        XCTAssertFalse(TrunkEntryRule.shows(signedIn: true, available: false))
    }

    // MARK: - お知らせ（2026-11-18 判断・案 B7）

    /// お知らせ（ベル）の画面の歯車は、設定のいちばん上ではなくお知らせの入切だけの画面を開く
    func testBellGearOpensNotificationSettings() throws {
        // 読めなかったときに朝焼けの行を黙って消さない（「もう一度」を出す。前に読めた値があればそのまま）
        XCTAssertTrue(NotificationSettingsRule.showsRetry(loadFailed: true, hasProfile: false))
        XCTAssertFalse(NotificationSettingsRule.showsRetry(loadFailed: true, hasProfile: true))
        XCTAssertFalse(NotificationSettingsRule.showsRetry(loadFailed: false, hasProfile: false))
    }

    /// Pro でない人には「前の晩に知らせる」をオンに見せない（既定は受け取るでも、届かない）
    func testLightAlertLooksOffWhenNotPro() throws {
        XCTAssertFalse(LightAlertToggleRule.shownOn(wants: true, knownNotPro: true), "Pro でない人にオンに見える")
        XCTAssertTrue(LightAlertToggleRule.shownOn(wants: true, knownNotPro: false))
        XCTAssertFalse(LightAlertToggleRule.shownOn(wants: false, knownNotPro: false))
        XCTAssertFalse(LightAlertToggleRule.shownOn(wants: false, knownNotPro: true))
    }
}
