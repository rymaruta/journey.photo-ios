import XCTest
@testable import JourneyPhoto

/// デザイン v2 の第2段（ホーム・探す・タグの写真・お知らせ・メニュー・2026-10-14）の見た目の決まり。
///
/// 画面は Linux では描けないので、`DesignFoundationTests` と同じく**値は数で**、**部品の作りは
/// 元のファイルを読んで**見張る。型・関数の範囲に絞り、呼び出しの**順**まで見る
/// （字があるかだけでは、修飾子の入れ替えや呼び出しの削除で落ちない）。
///
/// 見張るのは4つ: 使う部品（土台の部品を通っているか・写しを作っていないか）・字の段・
/// 真鍮の置き場所（黒地の上だけ）・写真の上は白。加えて、UI テストが探す道しるべ（識別子）を落とさない
final class V2HomeSearchNotificationsTests: XCTestCase {

    /// `start` から `end` の手前までを切り出す（ほかの型・関数の同じ字に当たらないように）
    private func slice(_ text: String, from start: String, to end: String,
                       file: StaticString = #filePath, line: UInt = #line) -> String {
        guard let s = text.range(of: start) else {
            XCTFail("「\(start)」が無い", file: file, line: line)
            return ""
        }
        guard let e = text.range(of: end, range: s.upperBound..<text.endIndex) else {
            XCTFail("「\(end)」が「\(start)」の後に無い", file: file, line: line)
            return ""
        }
        return String(text[s.lowerBound..<e.lowerBound])
    }

    /// `parts` がこの順に `text` に現れる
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

    // MARK: - 数（物差し）

    /// チップは見た目 34・当たり 44（板の chip）。行・札・写真の寸法も板の値
    func testMeasuresFollowTheBoards() {
        XCTAssertEqual(PillChip.height, 34)
        XCTAssertEqual(PillChip.height + PillChip.tapSlack * 2, WebTheme.minTapTarget,
                       "チップの当たりが 44 にならない")
        XCTAssertEqual(NotificationsView.rowHeight, 68)
        XCTAssertEqual(NotificationsView.followBackSlack * 2 + JPHeight.inlineButton, WebTheme.minTapTarget,
                       "フォローバックの当たりが 44 にならない")
        XCTAssertEqual(SiteMenuRow.height, 72)
        XCTAssertEqual(SiteMenuRow.iconTile, 40)
        XCTAssertEqual(HomeTopCardView.cardHeight, 116)
        XCTAssertEqual(HomeTopCardView.photoWidth, 112)
        XCTAssertEqual(HomeMosaic.edge, 8, "ホームの写真は端 8 まで広げる（板 Main）")
        XCTAssertEqual(HomeMosaic.corner, JPRadius.m)
        XCTAssertEqual(SearchView.colorCircleSize, 62)
        // 余白は 4 の倍数（土台の決まり）
        for value in [ProfileTabStyle.gap, HomeMosaic.edge, PillChip.height + PillChip.tapSlack * 2] {
            XCTAssertEqual(value.truncatingRemainder(dividingBy: 4), 0, "\(value) が 4 の倍数でない")
        }
    }

    /// タグの写真の眉は、何で集めた一覧かを言う
    func testCollectionEyebrowNamesTheKind() {
        // 2026-12-02: 日本語の表示は Web と同じ日本語（タグ・撮影地・カテゴリ・カメラ）。英語の表示は英字
        XCTAssertEqual(CollectionScreen.eyebrow(for: .tag("夕焼け"))?.text, L("タグ", "TAG"))
        XCTAssertEqual(CollectionScreen.eyebrow(for: .location("金沢"))?.text, L("撮影地", "PLACE"))
        XCTAssertEqual(CollectionScreen.eyebrow(for: .category("landscape"))?.text, L("カテゴリ", "CATEGORY"))
        XCTAssertEqual(CollectionScreen.eyebrow(for: .camera("X100V"))?.text, L("カメラ", "CAMERA"))
        XCTAssertNil(CollectionScreen.eyebrow(for: nil), "種類の無い入口は呼ぶ側が渡す")
        XCTAssertFalse(CollectionScreen.eyebrow(for: .tag("x"))?.spoken.isEmpty ?? true, "眉の読み上げが空")
    }

    // MARK: - 共通の部品

    /// チップ: 白 7% の地に白 8% の縁、選ぶと白 94% の塗り＋墨＋チェック、件数は灰の等幅
    @MainActor
    func testPillChipIsTheV2Chip() throws {
        let chip = try AppSources.code("Sources/JourneyPhoto/Features/Common/PillChip.swift")
        let body = slice(chip, from: "var body: some View", to: ".buttonStyle(.plain)")
        assertInOrder(["if Self.showsCheckmark(selected: selected, removable: removable, fill: fill) {",
                       "Image(systemName: \"checkmark\")", "Text(title)"], in: body,
                      "選んだチップのチェックの印")
        XCTAssertTrue(PillChip.showsCheckmark(selected: true, removable: false, fill: .white), "選んだ白の札にチェックが無い")
        XCTAssertFalse(PillChip.showsCheckmark(selected: false, removable: false, fill: .white))
        XCTAssertTrue(body.contains("selected ? WebTheme.accentText : WebTheme.text3"), "件数が灰の数字でない")
        XCTAssertTrue(body.contains("JPFont.number("), "件数が等幅の数字でない")
        XCTAssertTrue(body.contains(".background(selected ? selectedBackground : WebTheme.surface, in: Capsule())"))
        // 選ぶと白（既定）。真鍮は今いる所の印だけ（探すの段へ飛ぶチップ・2026-12-04）
        XCTAssertTrue(chip.contains("fill == .brass ? WebTheme.accent : WebTheme.accentBackground"))
        XCTAssertEqual(PillChip(title: "a", selected: true) {}.fill, .white, "既定の塗りが白でない")
        XCTAssertTrue(body.contains("WebTheme.hairline"), "選んでいないチップの縁が白 8% でない")
        XCTAssertTrue(body.contains(".padding(.vertical, Self.tapSlack)"), "当たりを 44 に広げていない")
        XCTAssertFalse(body.contains("WebTheme.accent)"), "チップに真鍮を使っている（選択は白）")
        XCTAssertTrue(chip.contains(".accessibilityAddTraits(selected ? .isSelected : [])"))
    }

    /// 節の見出し: 眉（真鍮＋線）と右の「すべて ›」（灰）の行 → 明朝 22（#417 ②・2026-10-30 で「すべて ›」を眉の行へ）
    func testSectionHeadingOrder() throws {
        let text = try AppSources.code("Sources/JourneyPhoto/Features/Common/SectionHeading.swift")
        let heading = slice(text, from: "struct JPSectionHeading", to: "extension JPSectionHeading")
        assertInOrder(["JPEyebrowLine(eyebrow, spoken: spoken)", "if hasTrailing { trailingSlot }", ".font(JPFont.cardTitle)"],
                      in: heading, "節の見出しの並び")
        let more = slice(text, from: "struct MoreLink", to: ".contentShape(Rectangle())")
        XCTAssertTrue(more.contains(".foregroundStyle(WebTheme.text2)"), "「すべて ›」が灰でない")
        XCTAssertFalse(more.contains("WebTheme.accent"), "節の行き先を真鍮にしている（合図ではない）")
        XCTAssertTrue(more.contains("minHeight: WebTheme.minTapTarget"), "「すべて ›」の当たりが 44 でない")
    }

    // MARK: - ホーム

    /// 札 #595（2026-11-13 owner 決定）: ホームは**タブの無い1本の並び**。切り替えの札・横に払う入れ物を戻さない。
    /// 段の見出しは板の決まり（眉ラベルは真鍮・黒地の上／題は明朝）の共通の部品（`JPSectionHeading`）
    func testHomeHasNoFeedTabs() throws {
        let gallery = try AppSources.code("Sources/JourneyPhoto/Features/Gallery/GalleryView.swift")
        XCTAssertFalse(gallery.contains("ProfileTabBar("), "ホームに切り替えの札が戻っている")
        XCTAssertFalse(gallery.contains("ProfileTabPager("), "ホームに横に払う入れ物が戻っている")
        XCTAssertFalse(gallery.contains("home.feed.pinned"), "留まる札の行が戻っている")
        XCTAssertTrue(gallery.contains("JPSectionHeading(eyebrow: L(\"フォロー中\", \"FOLLOWING\")"),
                      "フォロー中の人の新しい写真の段が板の見出しの型でない")
        let heading = try AppSources.code("Sources/JourneyPhoto/Features/Common/SectionHeading.swift")
        XCTAssertTrue(heading.contains("JPEyebrowLine(eyebrow, spoken: spoken)"), "眉が共通の眉ラベルでない")
        XCTAssertTrue(heading.contains(".font(JPFont.cardTitle)"), "題が明朝の型でない")
    }

    /// 読み込み中・空・失敗は共通の部品。空の一手の道しるべ（`home.emptyAction`）を落とさない
    func testHomeStatesUseSharedParts() throws {
        let gallery = try AppSources.code("Sources/JourneyPhoto/Features/Gallery/GalleryView.swift")
        let loading = slice(gallery, from: "case .loading:", to: "case .failed")
        XCTAssertTrue(loading.contains("JPLoadingState(kind: .grid)"), "読み込み中が骨格でない")
        XCTAssertFalse(loading.contains("ProgressView"))
        let empty = slice(gallery, from: "private var feedEmptyState: some View",
                          to: "private func suggestedPeople(_ userId: String)")
        XCTAssertTrue(empty.contains("EmptyState(title: nil, message: Labels.Gallery.empty,"))
        XCTAssertTrue(empty.contains("actionIdentifier: \"home.emptyAction\""), "UI テスト（10c）の道しるべが無い")
        XCTAssertFalse(empty.contains("Image(systemName:"), "空の状態に自前の印を置いている（共通の部品の外）")
        let common = try AppSources.code("Sources/JourneyPhoto/Features/Common/ErrorBanner.swift")
        let state = slice(common, from: "struct EmptyState", to: "private struct StateLayout")
        XCTAssertTrue(state.contains(".accessibilityIdentifier(actionIdentifier ?? \"\")"),
                      "空の状態の一手に道しるべを渡せない")
    }

    /// 上の札: 写真つきの横長カード（左に写真・薄めない）・眉は真鍮＋線・題は明朝 18・札の面と縁
    func testHomeTopCardIsPhotoCard() throws {
        // 札の面は 2026-11-12 に `TopCardFace` へ切り出した（探すの今日の一問も同じ面）
        let card = try AppSources.code("Sources/JourneyPhoto/Features/Gallery/TopCardFace.swift")
        assertInOrder(["cardPhoto(backdrop: backdrop, backdropURL: backdropURL)",
                       "JPEyebrowLine(eyebrow, spoken: eyebrowLabel)",
                       ".font(JPFont.rowTitle)",
                       ".foregroundStyle(WebTheme.text2)"], in: card, "札の並び（写真 → 眉 → 題 → 一行）")
        XCTAssertTrue(card.contains(".jpCardFace()"), "札の地（surface-1・白 8% の縁・角 16）が無い")
        XCTAssertFalse(card.contains(".opacity(0.35)"), "写真を薄く敷く v1 の形に戻っている")
        XCTAssertFalse(card.contains("WebTheme.surface"), "札の地が v1 の白 7% のまま")
        let theme = try AppSources.code("Sources/JourneyPhoto/Features/Gallery/WeeklyThemeCard.swift")
        XCTAssertTrue(theme.contains("JPEyebrowLine(L(\"今週のお題\", \"THIS WEEK\")"), "今週のお題の眉が v2 でない")
        // #417 ③: 「参加する」は題の右の小ボタン（見た目 36・当たり 44）。色は写真のある画面の主ボタン（白）のまま
        XCTAssertTrue(theme.contains("fill: JPPillStyle.main(onPhoto: true).fill"),
                      "「参加する」が写真のある画面の主ボタン（白）でない")
        XCTAssertTrue(theme.contains(".jpCardFace()"), "今週のお題の札の地が共通の札でない")
    }

    /// ホームの写真: 写真の上は白だけ（真鍮を置かない）。いいねのハートも白
    func testHomeMosaicKeepsPhotoTextWhite() throws {
        let mosaic = try AppSources.code("Sources/JourneyPhoto/Features/Gallery/HomeMosaic.swift")
        let tile = slice(mosaic, from: "struct HomeFeedTile", to: "enum HomeTileText")
        XCTAssertFalse(tile.contains("WebTheme.accent"), "写真の上に真鍮を置いている（読めない）")
        XCTAssertFalse(tile.contains("WebTheme.text2") || tile.contains("WebTheme.text3"),
                       "写真の上に不透明の灰を置いている（明るい写真で沈む）")
        let caption = slice(tile, from: "private var caption: some View", to: "private var multipleMark")
        assertInOrder([".font(large ? JPFont.cardTitle : JPFont.rowTitle)", ".foregroundStyle(Color.white)"],
                      in: caption, "撮影地は明朝の白")
        let like = slice(tile, from: "private var likeButton: some View", to: "private var liked")
        XCTAssertTrue(like.contains(".foregroundStyle(Color.white)"), "いいねのハートが白でない")
        XCTAssertTrue(mosaic.contains(".padding(.horizontal, Self.edge)"), "写真を端 8 まで広げていない")
        XCTAssertTrue(tile.contains(".clipShape(RoundedRectangle(cornerRadius: HomeMosaic.corner))"))
        XCTAssertTrue(tile.contains(".accessibilityIdentifier(\"feed.photo\")"), "UI テストの道しるべが無い")
    }

    /// いまの季節のスポットの段: 見出しは共通の節の見出し、札は v2 の面と縁
    func testHomeSpotShelfUsesSectionHeading() throws {
        let shelf = try AppSources.code("Sources/JourneyPhoto/Features/Gallery/HomeSpotShelfView.swift")
        XCTAssertTrue(shelf.contains("JPSectionHeading(eyebrow: HomeSpotShelf.eyebrow(shelf.season)"))
        XCTAssertTrue(shelf.contains(".background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.m))"))
        XCTAssertFalse(shelf.contains("WebTheme.surface, in: RoundedRectangle"), "札の地が v1 のまま")
        XCTAssertTrue(shelf.contains(".accessibilityIdentifier(\"home.spotShelf.card\")"), "UI テスト（10d）の道しるべが無い")
    }

    // MARK: - メニュー

    /// メニュー: 眉の節・72 の行（印の札・明朝の題・説明）・規約のリンクは真鍮・道しるべはそのまま
    func testSiteMenuIsV2() throws {
        let menu = try AppSources.code("Sources/JourneyPhoto/Features/Common/SiteMenuView.swift")
        let view = slice(menu, from: "struct SiteMenuView", to: "struct SiteMenuRow")
        // 2026-11-12（案 第10章）: 旅の準備・旅の楽しみ・ほか の3つ
        XCTAssertEqual(view.components(separatedBy: "JPEyebrowLine(").count - 1, 3, "節の眉が3つでない")
        XCTAssertFalse(view.contains("JPSectionTitle"), "v1 の灰の小さい見出しが残っている")
        XCTAssertFalse(view.contains("JPCard"), "行を札で囲む v1 の形が残っている")
        for id in ["menu.tripPlans", "menu.albums", "menu.pass", "menu.trunk", "menu.favorites",
                   "menu.settings", "menu.logout"] {
            XCTAssertTrue(view.contains("\"\(id)\""), "\(id) の道しるべを落とした")
        }
        // タブと重なる行（撮影地マップ・マイページ・保存）は 2026-11-12 に外した
        for id in ["menu.map", "menu.saved"] {
            XCTAssertFalse(view.contains("\"\(id)\""), "\(id) がタブと重なったまま")
        }
        let footer = slice(view, from: "private var footer: some View", to: "private static var version")
        assertInOrder(["LegalConsent.termsURL", "LegalConsent.privacyURL", ".foregroundStyle(WebTheme.accent)"],
                      in: footer, "規約のリンク（真鍮・黒地の上）")
        let row = slice(menu, from: "struct SiteMenuRow", to: "struct SiteMenuPlainRow")
        assertInOrder([".background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: JPRadius.field))",
                       ".font(JPFont.rowTitle)", ".font(JPFont.caption)", ".foregroundStyle(WebTheme.text3)"],
                      in: row, "「見る」の行（印の札 → 明朝の題 → 説明）")
        XCTAssertTrue(row.contains(".frame(minHeight: Self.height)"))
        // 「いいね＝作者に届く」を説明の一行で読ませる（板の付箋）。保存（自分だけ）の行は 2026-11-12 に ≡ から外した
        // （マイページの保存のタブと同じ所）
        XCTAssertTrue(view.contains("作者に届きます"))
    }

    /// 管理者の入口は設定の「管理画面」だけ（2026-12-16 ひゃんさん「入口はマイページの設定に管理画面というのを追加して」）。
    /// メニュー（≡）には管理者の行を置かない。管理画面の行は、押すと何が起きるかを名前で言う（2026-11-15 判断）
    func testAdminEntryLivesInSettings() throws {
        XCTAssertEqual(AdminText.title, "管理画面")
        XCTAssertEqual(AdminText.webPhotos, "写真の管理（Web）")
        XCTAssertEqual(AdminText.siteHero, "Web のトップの写真")
        let menu = try AppSources.code("Sources/JourneyPhoto/Features/Common/SiteMenuView.swift")
        XCTAssertFalse(menu.contains("auth.isAdmin"), "メニューに管理者の行が残っている（設定の「管理画面」へ移した）")
        let settings = try AppSources.code("Sources/JourneyPhoto/Features/Settings/SettingsView.swift")
        let account = slice(settings, from: "private var accountSection: some View", to: "private func loadSigninMethodsAvailability")
        assertInOrder(["if auth.isAdmin {", "AdminSettingsPage()", "JPRowLabel(title: AdminText.title",
                       ".accessibilityIdentifier(\"settings.admin\")"],
                      in: account, "管理画面の行（管理者だけ → 開く画面 → 名前 → 目印）")
        let page = try AppSources.code("Sources/JourneyPhoto/Features/Admin/AdminSettingsPage.swift")
        assertInOrder(["SiteHeroAdminView()", "AdminText.siteHero", "appendingPathComponent(\"admin\")",
                       "AdminText.webPhotos, external: true"],
                      in: page, "管理画面の中（トップの写真 → Web の写真の管理）")
        XCTAssertFalse(page.contains("L(\"管理\", \"Admin\")"), "何をする所か分からない「管理」の名前が残っている")
    }

    // MARK: - 探す

    /// 探す: 大見出し（明朝）・節の見出しは共通の部品・欄は v2 の地・道しるべはそのまま
    func testSearchIsV2() throws {
        let search = try AppSources.code("Sources/JourneyPhoto/Features/Search/SearchView.swift")
        let view = slice(search, from: "struct SearchView: View", to: "final class SearchViewModel")
        assertInOrder(["Text(Labels.Navigation.searchTab)", ".font(JPFont.photoTitle)", "searchField", "scopeChips"],
                      in: view, "大見出し → 探す欄 → 種類のチップ")
        XCTAssertFalse(view.contains("JPSectionTitle"), "段の見出しが v1 の灰の小さい字のまま")
        XCTAssertFalse(view.contains("moreLabel("), "「すべて ›」が自前の形のまま")
        XCTAssertGreaterThanOrEqual(view.components(separatedBy: "sectionHeader(eyebrow:").count - 1, 6,
                                    "発見の段の見出しが眉＋明朝になっていない")
        XCTAssertTrue(view.contains("JPSectionHeading(eyebrow: eyebrow, spoken: spoken, title: title, trailing: trailing)"))
        let field = slice(view, from: "private var searchField: some View", to: "private var scopeChips")
        // 地と縁は撮影スポットの一覧の欄と同じ部品（`jpSearchBoxFace`・札 #524 で切り出した）
        XCTAssertTrue(field.contains(".jpSearchBoxFace()"))
        let face = try AppSources.code("Sources/JourneyPhoto/Features/Common/SearchBox.swift")
        XCTAssertTrue(face.contains(".background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: JPRadius.field))"))
        XCTAssertTrue(face.contains("strokeBorder(WebTheme.hairline"))
        for id in ["search.field", "search.clear", "search.emptyMap", "search.season.", "search.dayPart.",
                   "search.spot", "search.spots", "search.clearTimeFilters", "search.time.note"] {
            XCTAssertTrue(view.contains("\"\(id)"), "\(id) の道しるべを落とした")
        }
    }

    /// タグのチップは共通のチップに件数を添える（自前の札を作らない）
    func testSearchTagChipsUseSharedChip() throws {
        let search = try AppSources.code("Sources/JourneyPhoto/Features/Search/SearchView.swift")
        let tags = slice(search, from: "private var tagChips: some View", to: "private var shootingTimeChips")
        XCTAssertTrue(tags.contains("PillChip(title: item.tag, count: item.count,"), "タグのチップが共通のチップでない")
        XCTAssertFalse(search.contains("private func chip("), "自前のチップが残っている")
    }

    /// 「すべて解除」は黒地の上の手がかり＝真鍮。墨の字（黒地の上で見えない）に戻さない
    func testSearchClearAllIsReadableBrass() throws {
        let search = try AppSources.code("Sources/JourneyPhoto/Features/Search/SearchView.swift")
        let chips = slice(search, from: "private var shootingTimeChips: some View", to: "private var availableDayParts")
        let clear = slice(chips, from: "Text(L(\"すべて解除\", \"Clear all\"))", to: ".accessibilityLabel(")
        XCTAssertTrue(clear.contains(".foregroundStyle(WebTheme.accent)"), "「すべて解除」が真鍮でない")
        XCTAssertFalse(clear.contains("WebTheme.accentText"), "「すべて解除」が墨の字（黒地で見えない）")
    }

    /// 写真の上の撮影地の札は白だけ（真鍮・不透明の灰を置かない）。名前は明朝
    func testSearchPlaceCardKeepsPhotoTextWhite() throws {
        let search = try AppSources.code("Sources/JourneyPhoto/Features/Search/SearchView.swift")
        let card = slice(search, from: "private func spotCard(", to: "private var colors: some View")
        XCTAssertFalse(card.contains("WebTheme.accent"), "写真の上に真鍮")
        XCTAssertFalse(card.contains("WebTheme.text2") || card.contains("WebTheme.text3"), "写真の上に不透明の灰")
        assertInOrder([".font(JPFont.rowTitle)", ".foregroundStyle(Color.white)",
                       ".padding(.bottom, Self.spotNameBottomInset)"],
                      in: card, "撮影地の名前（明朝・白）→ 下端から 10")
    }

    /// タグの写真: 眉（真鍮）→ 明朝 32 の題 → 枚数の一行。バーの中央に題を二重に出さない
    func testCollectionHeadingIsV2() throws {
        let screen = try AppSources.code("Sources/JourneyPhoto/Features/Gallery/CollectionPhotosScreen.swift")
        let heading = slice(screen, from: "private var heading: some View", to: "private var eyebrowMark")
        assertInOrder([".jpEyebrow()", ".foregroundStyle(WebTheme.accent)", "Text(title)",
                       ".font(JPFont.photoTitle)", "CollectionScreen.subtitle("], in: heading,
                      "眉 → 題 → 枚数")
        let toolbar = slice(screen, from: ".toolbar {", to: "ShareLink(")
        XCTAssertFalse(toolbar.contains("Text(title)"), "バーにも題を出している（二重）")
        XCTAssertTrue(screen.contains("PillChip(title: option.chipLabel, selected: sort == option)"))
        for (path, mark) in [("Features/Search/ColorPhotosView.swift", "eyebrow: L(\"色\", \"COLOR\")"),
                             ("Features/Search/GearPhotosView.swift", "eyebrow: L(\"機材\", \"GEAR\")"),
                             ("Features/Search/SearchView.swift", "eyebrow: L(\"いまの季節\", \"THIS SEASON\"), eyebrowSpoken:")] {
            XCTAssertTrue(try AppSources.code("Sources/JourneyPhoto/" + path).contains(mark), "\(path) が眉を渡していない")
        }
    }

    // MARK: - お知らせ

    /// お知らせ: 共通のチップ・日付の眉・空と失敗は共通の部品・危険の赤を出さない・行は札で囲まない
    func testNotificationsAreV2() throws {
        let notes = try AppSources.code("Sources/JourneyPhoto/Features/Notifications/NotificationsView.swift")
        let chips = slice(notes, from: "private var filterChips: some View", to: "private var shownRows")
        XCTAssertTrue(chips.contains("PillChip(title: option.label, selected: filter == option)"))
        let list = slice(notes, from: "private var list: some View", to: "extension NotificationsView")
        XCTAssertTrue(list.contains("JPEyebrowLine(group.bucket.label)"), "日付の区切りが眉＋線でない")
        XCTAssertTrue(list.contains("ErrorBanner(message: message, isBusy: model.isLoading)"),
                      "読めなかった回が共通の失敗の形でない")
        XCTAssertFalse(list.contains("WebTheme.danger"), "読めなかった回を危険の赤で出している")
        // 2026-11-12（第2章）: お知らせの行と同じ形の骨格
        XCTAssertTrue(list.contains("JPLoadingState(kind: .personRows(trailing: .thumb))"), "読み込み中が骨格でない")
        XCTAssertTrue(list.contains(".listStyle(.plain)"))
        let empty = slice(notes, from: "private var emptyState: some View", to: "private var list: some View")
        XCTAssertTrue(empty.contains("EmptyState(icon: \"bell\", title:"), "空の状態が共通の部品でない")
        XCTAssertTrue(notes.contains(".accessibilityIdentifier(\"notifications.settings\")"))
        XCTAssertTrue(notes.contains(".accessibilityIdentifier(\"notifications.pushBanner\")"))
    }

    /// お知らせの行: 誰が＝白、何をした＝text-2、時刻＝text-3。未読は真鍮の点（黒地の上）。
    /// フォローバックは白の小ボタン（36・当たり 44）
    func testNotificationRowTypography() throws {
        let notes = try AppSources.code("Sources/JourneyPhoto/Features/Notifications/NotificationsView.swift")
        let content = slice(notes, from: "private func mainContent(", to: "private var avatar: some View")
        assertInOrder(["Text(line.who).bold().foregroundStyle(WebTheme.text)",
                       "Text(line.rest).foregroundStyle(WebTheme.text2)",
                       ".font(JPFont.body)",
                       ".font(JPFont.caption)", ".foregroundStyle(WebTheme.text3)"], in: content,
                      "行の字の明るさの段")
        let row = slice(notes, from: "private struct NotificationRow", to: "private func main(")
        assertInOrder(["if entry.unread {", ".fill(WebTheme.accent)", ".frame(width: 8, height: 8)"], in: row,
                      "未読の真鍮の点")
        let follow = slice(notes, from: "private var followBackButton: some View", to: "final class NotificationsViewModel")
        assertInOrder([".frame(height: JPHeight.inlineButton)",
                       ".background(WebTheme.accentBackground, in: Capsule())",
                       ".foregroundStyle(WebTheme.accentText)",
                       ".padding(.vertical, NotificationsView.followBackSlack)"], in: follow,
                      "フォローバックの白の小ボタン")
        // 印は送りの側が持つ。ボタンが自分で下ろすと、送らなかった2回目が送信中に押せる姿へ戻す
        XCTAssertTrue(follow.contains("followBackSending.contains(userId)"))
        XCTAssertFalse(follow.contains("busy"))
        XCTAssertTrue(notes.contains("guard followBackSending.insert(userId).inserted else { return }"))
    }

    // MARK: - 字の段

    /// 第2段で触った画面は本文 12 未満の字を作らない（眉の 11 は `jpEyebrow` / `JPEyebrowLine` だけ）
    func testNoTextBelowTwelveInTouchedScreens() throws {
        let paths = ["Features/Gallery/GalleryView.swift", "Features/Gallery/HomeTopCardView.swift",
                     "Features/Gallery/WeeklyThemeCard.swift", "Features/Gallery/HomeSpotShelfView.swift",
                     "Features/Gallery/CollectionPhotosScreen.swift", "Features/Common/SiteMenuView.swift",
                     "Features/Common/SectionHeading.swift", "Features/Common/PillChip.swift",
                     "Features/Search/SearchView.swift", "Features/Notifications/NotificationsView.swift"]
        for path in paths {
            let text = try AppSources.code("Sources/JourneyPhoto/" + path)
            for small in ["JPFont.mono(10", "JPFont.mono(11", "size: 10)", "size: 11)", "JPTypeScale.eyebrow"] {
                XCTAssertFalse(text.contains(small), "\(path) が 12 未満の字（\(small)）を作っている")
            }
        }
    }
}
