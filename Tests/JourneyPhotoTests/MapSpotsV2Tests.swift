import XCTest
@testable import JourneyPhoto

/// v2 の第4段: 地図・撮影スポットの画面（Artifact「デザインシステム v2」の Map・MapPlace・MapList・
/// OfficialSpotMap・SpotDetail・SpotPinOptions・2026-10-14）。
///
/// 画面の部品は Linux では描けないので、**値は数で**、**部品の作りは元のファイルを読んで**見張る
/// （`DesignFoundationTests` と同じやり方）。ソースは関数・型の範囲に絞り、呼び出しの**順**まで見る。
/// owner の決まり（板より優先・CLAUDE.md）——真鍮は黒地の上だけ・地図の札（ガラス）の中は白・
/// ピンは 40 のまま——もここで見張る
final class MapSpotsV2Tests: XCTestCase {

    // MARK: - 読む口

    /// `start` から、同じ深さの次の宣言（`\n    private func ` など）までを切り出す
    private func segment(_ text: String, from start: String,
                         file: StaticString = #filePath, line: UInt = #line) -> String {
        guard let range = text.range(of: start) else {
            XCTFail("「\(start)」が無い", file: file, line: line)
            return ""
        }
        let rest = text[range.upperBound...]
        let ends = ["\n    private func ", "\n    private var ", "\n    @ViewBuilder", "\n    nonisolated static ",
                    "\n    static func ", "\n    var body", "\n    /// ", "\n}\n"]
            .compactMap { rest.range(of: $0)?.lowerBound }
        return String(rest[..<(ends.min() ?? rest.endIndex)])
    }

    /// `parts` がこの順に `text` に現れる（並びの入れ替え・呼び出しの削除で落ちる）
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

    private func count(_ needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    private let map = "Features/Map/PhotoMapView.swift"
    /// 「リストで見る」のシート（2026-12-11 に `PhotoMapView` から分けた）
    private let listSheet = "Features/Map/MapListSheet.swift"
    private let official = "Features/Spots/OfficialSpotView.swift"

    // MARK: - 地図の上の欄・チップ・切り替え（板 MapList）

    /// 検索欄は 44 の丸。2026-12-11（札 #875 の案4）: 地図の上に浮かせたのでガラス（黒 55%＋ぼかし＋白 10% の縁）。
    /// 字と印は白（真鍮はガラスの上に置かない）。種類で絞っている間は欄の中に白の「建築 ×」（高さ 30）
    func testSearchFieldFloatsOnGlass() throws {
        XCTAssertEqual(PhotoMapView.searchFieldHeight, 44)
        // 「建築 ×」の高さは字に合わせる（13pt の行 18 ＋ 6 × 2 ＝ 30・決め打ちにしない）
        XCTAssertEqual(PhotoMapView.chosenChipInset, 6)
        let field = segment(try AppSources.code("Sources/JourneyPhoto/" + map), from: "private var searchField: some View {")
        assertInOrder(["model.submitQuery()", "if model.showsChosenCategoryChip, let category = model.category {",
                       "chosenCategoryChip(category)",
                       ".frame(minHeight: Self.searchFieldHeight)", ".jpGlass(in: Capsule())"],
                      in: field, "検索欄")
        XCTAssertFalse(field.contains("WebTheme.accent)"), "ガラスの上に真鍮を置いている")
        XCTAssertFalse(field.contains(".background(WebTheme.sheet, in: Capsule())"), "黒地の上の欄の形が残っている")
    }

    /// 種類の丸（44・ガラス）。絞っている間は白の点（地図の上なので真鍮ではない）
    func testFilterButtonIsGlass() throws {
        XCTAssertEqual(PhotoMapView.filterDotSize, 8)
        let button = segment(try AppSources.code("Sources/JourneyPhoto/" + map), from: "private var filterButton: some View {")
        assertInOrder(["showsCategories.toggle()", "if model.activeCategory != nil || model.withoutPhotos {", ".fill(WebTheme.foreground)",
                       ".jpGlass(in: Circle())", ".accessibilityIdentifier(\"map.filter\")"], in: button, "種類の丸")
        XCTAssertFalse(button.contains("WebTheme.accent"), "ガラスの上に真鍮を置いている")
    }

    /// チップは見た目 34・押せる 44（上下 5）・13pt。選んだ札は白 94% に墨＋チェック（色だけで伝えない）。
    /// 地図の上なので選んでいない札はガラス。押したら段を閉じる
    func testCategoryChipsAreV2() throws {
        XCTAssertEqual(PhotoMapView.chipHeight, 34)
        XCTAssertEqual(PhotoMapView.chipHeight + PhotoMapView.chipTapSlack * 2, WebTheme.minTapTarget)
        let chip = segment(try AppSources.code("Sources/JourneyPhoto/" + map), from: "private func chip(")
        assertInOrder(["action()", "showsCategories = false",
                       "if selected {", "Image(systemName: \"checkmark\")",
                       ".font(.footnote.weight(selected ? .semibold : .regular))",
                       ".frame(minHeight: Self.chipHeight)",
                       "AnyShapeStyle(WebTheme.accentBackground)",
                       ".jpGlass(in: Capsule(), border: selected ? 0 : 0.10)",
                       ".padding(.vertical, Self.chipTapSlack)",
                       ".frame(minHeight: WebTheme.minTapTarget)"], in: chip, "カテゴリのチップ")
    }

    /// 2026-12-11（案4）: 上に積んでいた「地図 / スポット / リスト」の札は無くした。地図はいつも出し、
    /// 一覧は「リストで見る」のシート（下の高さ・見出しの行にガラスの「閉じる」と「観光スポット / 県ごと」の切り替え）
    func testListLivesInASheet() throws {
        let code = try AppSources.code("Sources/JourneyPhoto/" + map)
        XCTAssertFalse(code.contains("ProfileTabBar("), "地図の上に切り替えの札が残っている")
        XCTAssertFalse(code.contains("private var modePicker"), "地図の上に切り替えの札が残っている")
        let sheetCode = try AppSources.code("Sources/JourneyPhoto/" + listSheet)
        XCTAssertTrue(code.contains("MapListSheet(model: model, here: here, regionOpen: $regionOpen"), "地図がシートを開かない")
        let sheet = segment(sheetCode, from: "var body: some View {")
        assertInOrder(["filterRows", "case .spots: spotsArea", "case .regions: listArea",
                       ".jpSheetHeader(closeIdentifier: \"map.list.close\", background: WebTheme.sheet)", "listModePicker",
                       ".jpSheetDetents([.medium, .large])", ".presentationBackground(WebTheme.sheet)",
                       ".presentationCornerRadius(JPRadius.xl)"], in: sheet, "一覧のシート")
        // 絞り込みの行: 外れるのは「×」の周り 44pt だけ（行の字を押しても外れない）
        let rows = segment(sheetCode, from: "private var filterRows: some View {")
        assertInOrder(["let filters = model.listFilters", "Text(PhotoMapViewModel.filterLine(filter.name))",
                       "Button {", "model.clear(filter)", "Image(systemName: \"xmark\")",
                       ".frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)",
                       ".accessibilityIdentifier(\"map.list.filter.clear\")"], in: rows, "絞り込みの行")
        let beforeText = rows.components(separatedBy: "Text(PhotoMapViewModel.filterLine(filter.name))").first ?? ""
        XCTAssertFalse(beforeText.contains("Button {"), "行全体を押して外れる形に戻っている")
        let picker = segment(sheetCode, from: "private var listModePicker: some View {")
        XCTAssertTrue(picker.contains("TravelStorySegment(items: PhotoMapViewModel.ListMode.allCases"), "切り替えが共通の繋がった形でない")
        XCTAssertTrue(picker.contains("idPrefix: \"map.list\""), "UI テストの道しるべが変わった")
        XCTAssertEqual(MapListSheet.listPickerWidth, 236)
        // 「リストで見る」は札が出ていないときだけ、地図の下の真ん中
        let button = segment(code, from: "private var listButton: some View {")
        assertInOrder(["showList = true", "L(\"リストで見る\"", ".jpGlass(in: Capsule())",
                       ".accessibilityIdentifier(\"map.listButton\")"], in: button, "リストで見る")
        assertInOrder(["} else if let chosenPlace {", "} else {", "listButton"], in: code, "札が出ている間は札に場所を譲る")
    }

    /// 地図は画面の上端まで敷き（案4: 約 530pt → 約 770pt）、バーの地を透かす。上の段と操作はバーの下
    func testMapFillsTheScreen() throws {
        let code = try AppSources.code("Sources/JourneyPhoto/" + map)
        let area = segment(code, from: "private func mapArea(topInset: CGFloat) -> some View {")
        assertInOrder([".coordinateSpace(.named(Self.mapSpace))", ".ignoresSafeArea(edges: .top)",
                       ".overlay(alignment: .top) { TopBarScrim(topInset: topInset) }",
                       ".overlay(alignment: .top) { topControls }"], in: area, "地図の広さ")
        XCTAssertTrue(code.contains(".toolbarBackground(.hidden, for: .navigationBar)"))
        XCTAssertTrue(code.contains("mapArea(topInset: geo.safeAreaInsets.top)"), "ロゴの裏のぼかしが無い")
        // Apple の地図のロゴと「リーガル」を下の物で隠さない（下の物は下から 34 上げる）
        XCTAssertTrue(area.contains(".padding(.bottom, 34)"))
        // 大きな文字の設定: 操作列の上端を「欄 44＋チップ 44」の決め打ちで計算しない（欄・チップが伸びた分だけ下がる）
        XCTAssertFalse(code.contains("controlsTop"), "操作列の上端を決め打ちで計算している")
        let controls = segment(code, from: "private var topControls: some View {")
        assertInOrder(["searchField", "filterButton", "if showsCategories {", "categoryChips",
                       "HStack(alignment: .top, spacing: JPSpace.xs) {", "statusLine", "mapControls",
                       ".frame(maxWidth: .infinity, alignment: .trailing)"], in: controls, "上の段")
        XCTAssertFalse(segment(code, from: "private func chosenCategoryChip(").contains(".frame(height:"),
                       "「建築 ×」の高さを決め打ちにしている")
    }

    // MARK: - ピン（板 Map・SpotPinOptions）

    /// みんなの写真のピンは 44 の白い札に 2 の余白で写真（角 12 / 10）・影なし。束も同じ枠を使う。
    /// 件数バッジは板の位置（真鍮の丸の角が top -6・right -8）に黒の縁 2 を足した所
    func testPhotoPinsHaveWhiteFrame() throws {
        XCTAssertEqual(PhotoMapView.photoPinSize, 44)
        XCTAssertEqual(PhotoMapView.photoPinRadius, 12)
        XCTAssertEqual(PhotoMapView.photoPinInset, 2)
        XCTAssertEqual(PhotoMapView.badgeOffset.x, 10)
        XCTAssertEqual(PhotoMapView.badgeOffset.y, -8)
        let text = try AppSources.code("Sources/JourneyPhoto/" + map)
        let frame = segment(text, from: "private static func photoPinFrame<")
        assertInOrder([".frame(width: photoPinSize - photoPinInset * 2, height: photoPinSize - photoPinInset * 2)",
                       ".clipShape(RoundedRectangle(cornerRadius: photoPinRadius - photoPinInset))",
                       ".padding(photoPinInset)",
                       ".background(Color.white, in: RoundedRectangle(cornerRadius: photoPinRadius))"], in: frame, "写真のピンの枠")
        // 2026-10-28: 影は外した（重さの直し・`PerfBatch2Tests.testMapPinsHaveNoShadow`）
        // 1つの撮影地のピンと束の両方が同じ枠を通る（2026-12-13 から絵は縮めて読む `PhotoPinImage`）
        XCTAssertEqual(count("Self.photoPinFrame(PhotoPinImage(", in: text), 2)
        XCTAssertEqual(count(".offset(x: Self.badgeOffset.x, y: Self.badgeOffset.y)", in: text), 2)
        XCTAssertFalse(text.contains(".clipShape(RoundedRectangle(cornerRadius: 8))"), "v1 の角 8 のピンが残っている")
    }

    /// 撮影スポットのピンは **40 のまま**（owner の決まり・板 v2 の 44 案は取らない）。
    /// 選んだときは 1.27 倍＋真鍮 16% の光の輪（外へ 10）・ばね 0.3 秒・触覚1回
    func testSpotMarkerKeepsFortyAndGrowsWhenSelected() throws {
        XCTAssertEqual(SpotMapMarker.photoSize, 40)
        XCTAssertEqual(SpotMapMarker.plainSize, 32)
        XCTAssertEqual(SpotMapMarker.selectedScale, 1.27)
        XCTAssertEqual(SpotMapMarker.haloWidth, 10)
        XCTAssertEqual(SpotMapMarker.haloOpacity, 0.16)
        let marker = try AppSources.code("Sources/JourneyPhoto/Features/Map/SpotMapMarker.swift")
        assertInOrder(["if isSelected {", ".fill(WebTheme.accent.opacity(Self.haloOpacity))",
                       ".padding(-Self.haloWidth)", ".scaleEffect(isSelected ? Self.selectedScale : 1)"],
                      in: marker, "選んだときのピン")
        assertInOrder([".frame(width: Self.photoSize, height: Self.photoSize)",
                       ".overlay(Circle().strokeBorder(WebTheme.accent, lineWidth: JPStroke.ringGap))"],
                      in: marker, "写真の丸（真鍮の縁 3）")
        let text = try AppSources.code("Sources/JourneyPhoto/" + map)
        assertInOrder(["if selectedOfficial?.id != pin.id { spotSelectTicks += 1 }",
                       "withAnimation(reduceMotion ? nil : Self.pinSelectAnimation)",
                       "officialMarker(pin, selected: selectedOfficial?.id == pin.id)"],
                      in: text, "観光スポットのピンを選ぶ")
        XCTAssertTrue(text.contains(".sensoryFeedback(.selection, trigger: spotSelectTicks)"), "触覚の合図が無い")
        // スポットの地図の画面は開いているスポットなので選んだ形
        XCTAssertTrue(try AppSources.code("Sources/JourneyPhoto/Features/Spots/OfficialSpotMapView.swift").contains(".selected(true)"))
        XCTAssertTrue(text.contains("SpotMapMarker(photoURL: pin.photo?.smallURL, fallbackURL: pin.photo?.smallFallbackURL)\n            .selected(selected)"))
    }

    // MARK: - 地図の操作・帯（板 Map の右の列）

    /// 現在地は1つのガラスの丸、拡大・縮小は1本のガラスの帯（間に線）。印は 17pt regular。
    /// 帯の中の線は地図へ素通しさせない（−を狙った2回が地図の拡大にならない）
    func testMapControlsAreGlassGroups() throws {
        XCTAssertEqual(PhotoMapView.controlDividerInset, 10)
        let text = try AppSources.code("Sources/JourneyPhoto/" + map)
        let controls = segment(text, from: "private var mapControls: some View {")
        assertInOrder(["MapCompass(scope: mapScope)", "locateButton", ".jpGlass(in: Capsule())",
                       "zoomButton(systemImage: \"plus\"", "Rectangle()", ".fill(WebTheme.border)",
                       "zoomButton(systemImage: \"minus\"", ".jpGlass(in: Capsule())",
                       ".contentShape(Rectangle())", ".onTapGesture {}"], in: controls, "地図の操作の列")
        let zoom = segment(text, from: "private func zoomButton(")
        XCTAssertTrue(zoom.contains(".font(.system(size: WebTheme.toolbarIconSize, weight: .regular))"))
        XCTAssertTrue(zoom.contains(".frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)"))
        XCTAssertTrue(segment(text, from: "private var locateButton: some View {")
            .contains(".font(.system(size: WebTheme.toolbarIconSize, weight: .regular))"))
        // 地図の上の札・丸は全部ガラス（v1 の黒 70% は残さない）
        XCTAssertFalse(text.contains("Color.black.opacity(0.7)"), "v1 の黒 70% の札が残っている")
    }

    // MARK: - 地図の上の札（ピン・撮影スポット・地点）

    /// 3枚の札は同じ形（ガラス・角 24・内側 16）。2026-11-16 から × は無く、地図を押すか読み上げの「閉じる」で閉じる。
    /// 主（経路・白）と線（撮影スポットを見る・場所の詳細）は共通のカプセルで 44 にそろえる
    func testMapCardsShareTheV2Parts() throws {
        XCTAssertEqual(PhotoMapView.cardButtonHeight, 44)
        let text = try AppSources.code("Sources/JourneyPhoto/" + map)
        XCTAssertEqual(count(".modifier(MapCardStyle())", in: text), 3, "札の地が1つの形を通っていない")
        // 2026-11-16（使い勝手の見直し A7）: 写真のピンと観光スポットの札は × をやめ、地図を押して閉じる（`MapCardDismiss`）。
        // 確かめ役の指摘（2026-11-16）で Apple の地点の札もそろえた。観光スポットの札の下の段は「行きたい | 経路 | 観光スポットを見る」
        XCTAssertFalse(text.contains("cardCloseButton"), "札に × が残っている")
        // 読み上げでは × の代わりに「閉じる」の操作。入れ物（.contain）にした後ろに付ける（前だと中のボタンの名前が消えた・run 1419）
        for (ident, clear) in [("map.pinCard", "selected = nil"), ("map.officialCard", "selectedOfficial = nil"),
                               ("map.placeCard", "chosenPlace = nil")] {
            assertInOrder([".accessibilityElement(children: .contain)", ".accessibilityAction(.escape) { \(clear) }",
                           ".accessibilityIdentifier(\"\(ident)\")"], in: text, "\(ident) の読み上げの閉じる")
        }
        XCTAssertEqual(count(".jpPillButton(.primary, height: Self.cardButtonHeight)", in: text), 1)
        XCTAssertEqual(count(".jpPillButton(.outline, height: Self.cardButtonHeight)", in: text), 1)
        // 2026-11-23（札 #710 の案7）: 写真の無い観光スポットの「最初の1枚を投稿する」も同じ顔（3つ＋1つ＋定義）
        XCTAssertEqual(count("cardActionFace(", in: text), 5, "観光スポットの札のボタンが同じ顔を通っていない")
        XCTAssertFalse(text.contains("cornerRadius: 18"), "v1 の角 18 の札が残っている")
        let card = segment(text, from: "struct MapCardStyle: ViewModifier {")
        assertInOrder([".padding(JPSpace.m)", ".jpGlass(in: RoundedRectangle(cornerRadius: JPRadius.xl)"],
                      in: card, "札の地")
        // 「観光スポットを見る」は1行に収める（`PlaceTermWordingTests` と同じ決まり）。札の顔は 13pt なので縮めても 12pt まで
        assertInOrder(["cardActionFace(L(\"観光スポットを見る\"", "fitsText: true", "private func cardActionFace(",
                       ".lineLimit(1)", ".minimumScaleFactor(0.93)", ".font(.footnote.weight(.semibold))"],
                      in: text, "観光スポットを見る")
    }

    /// **札はガラス（地図が透ける）なので真鍮を置かない**（CLAUDE.md の owner の決まり）。
    /// 撮影スポットの札の眉は白、地点の札の電話・Webサイトのリンクは白
    func testNoBrassInsideMapCards() throws {
        let text = try AppSources.code("Sources/JourneyPhoto/" + map)
        for name in ["private func pinCard(", "private func officialCard(", "private func placeCard(",
                     "private func placeInfo(", "private func placePhotos("] {
            XCTAssertFalse(segment(text, from: name).contains("WebTheme.accent)"), "\(name) の中に真鍮がある")
        }
        let officialCard = segment(text, from: "private func officialCard(")
        assertInOrder(["Text(eyebrow: SpotScreen.eyebrow(review: pin.isDraft))", ".jpEyebrow()",
                       ".foregroundStyle(WebTheme.muted)", "Text(pin.name)", ".font(JPFont.cardTitle)"],
                      in: officialCard, "観光スポットの札の眉と題")
        let info = segment(text, from: "private func placeInfo(")
        assertInOrder(["Link(destination: tel)", "Link(destination: site)", ".foregroundStyle(WebTheme.foreground)"],
                      in: info, "電話・Webサイトのリンクは白")
    }

    /// 地点の札の写真は正方形・すき間 2・外枠だけ角 12（板 MapPlace の格子）。全部の写真へ横に送れる
    func testPlacePhotosStripIsSquare() throws {
        XCTAssertEqual(PhotoMapView.photoStripSpacing, 2)
        XCTAssertEqual(PhotoMapView.placePhotoSize, 76)
        let strip = segment(try AppSources.code("Sources/JourneyPhoto/" + map), from: "private func placePhotos(")
        assertInOrder(["LazyHStack(spacing: Self.photoStripSpacing)", "ForEach(photos)",
                       ".frame(width: Self.placePhotoSize, height: Self.placePhotoSize)",
                       ".frame(height: Self.placePhotoSize)",
                       ".clipShape(RoundedRectangle(cornerRadius: JPRadius.field))"], in: strip, "地点の札の写真")
        XCTAssertTrue(strip.contains("RetryButton(isBusy: model.isLoading, compact: true)"))
    }

    // MARK: - 「リストで見る」の「観光スポット」「県ごと」（板 MapList）

    /// 行は札に入れず黒地に直に・明朝 18 の名前・12 の等幅の text-3・高さ 64・下に白 8% の線
    func testSpotRowsAreFlatV2Rows() throws {
        let text = try AppSources.code("Sources/JourneyPhoto/" + listSheet)
        // 行の部品は探すの撮影スポットの一覧と同じ `OfficialSpotRow`（札 #524 で切り出した）
        XCTAssertTrue(segment(text, from: "private func spotRow(").contains("OfficialSpotRow(row: row, photosKnown:"))
        let row = segment(try AppSources.code("Sources/JourneyPhoto/Features/Spots/OfficialSpotRow.swift"), from: "var body: some View")
        assertInOrder(["SpotThumbImage(image: photo)", "Text(row.spot.name)", ".font(JPFont.rowTitle)",
                       ".font(JPFont.meta)", ".foregroundStyle(WebTheme.text3)",
                       ".frame(minHeight: JPHeight.tallRow)", ".overlay(alignment: .bottom)",
                       "Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)"], in: row, "スポットの行")
        XCTAssertFalse(text.contains("Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16)"),
                       "v1 の白 7% の札が残っている")
        XCTAssertEqual(count("spotRow(row)", in: text), 2, "「観光スポット」「県ごと」の両方が同じ行を使う")
    }

    /// 「スポット」の札の見出しは真鍮の眉と消える線。読み込み・失敗・空は v2 の共通の部品
    func testSpotsAreaUsesSharedStates() throws {
        let area = segment(try AppSources.code("Sources/JourneyPhoto/" + listSheet), from: "private var spotsArea: some View {")
        assertInOrder(["JPEyebrowLine(spotsHeading(", "if model.officialIndexState == .loading {",
                       "JPLoadingState(kind: .places)", "ErrorBanner(title: L(\"観光スポットを読み込めませんでした\"",
                       "EmptyState(icon: \"mappin\", message: MapSearch.fold(model.textQuery).isEmpty"], in: area, "「スポット」の札の状態")
        XCTAssertFalse(area.contains("ProgressView()"), "手書きの輪が残っている")
        let list = segment(try AppSources.code("Sources/JourneyPhoto/" + listSheet), from: "private var listArea: some View {")
        // 2026-11-12（第2章）: リストの読み込み中は場所の行の形
        XCTAssertTrue(list.contains("JPLoadingState(kind: .places)"))
        XCTAssertFalse(list.contains("ProgressView()"))
    }

    /// 県の見出しは明朝 20・高さ 56・下に線。いまいる県は真鍮の字と真鍮 50% の縁の札（黒地の上）。
    /// 見出しは観光スポットの一覧と同じ部品（`RegionFoldHeader`・2026-11-30）。県の写真は 4:3
    func testRegionHeaderIsV2() throws {
        XCTAssertEqual(RegionFoldHeader.height, 56)
        XCTAssertEqual(MapListSheet.regionPhotoSize.width / MapListSheet.regionPhotoSize.height, 4.0 / 3.0, accuracy: 0.01)
        let text = try AppSources.code("Sources/JourneyPhoto/" + listSheet)
        let section = segment(text, from: "private func regionSection(")
        assertInOrder(["RegionFoldHeader(title: section.title, count: RegionList.countLabel(section)",
                       "tag: section.isCurrent ? currentTagText(section) : nil", "identifier: \"map.region\""],
                      in: section, "県の見出し")
        let header = try AppSources.code("Sources/JourneyPhoto/Features/Spots/RegionFoldHeader.swift")
        XCTAssertTrue(header.contains("static let titleFont = JPFont.display(JPTypeScale.stateTitle, relativeTo: .title3)"))
        assertInOrder([".font(Self.titleFont)", "Self.tagLabel(tag)", ".frame(minHeight: Self.height)",
                       ".overlay(alignment: .bottom)", ".accessibilityValue(SpotIndexFolds.spokenState(open: open))"],
                      in: header, "県の見出し")
        let tag = segment(header, from: "static func tagLabel(")
        assertInOrder([".foregroundStyle(WebTheme.accent)",
                       ".strokeBorder(WebTheme.accent.opacity(0.5), lineWidth: JPStroke.hairline)"], in: tag, "いまいる県の札")
        let photos = segment(text, from: "private func regionPhotos(")
        assertInOrder(["LazyHStack(spacing: PhotoMapView.photoStripSpacing)",
                       ".frame(width: Self.regionPhotoSize.width, height: Self.regionPhotoSize.height)",
                       ".clipShape(RoundedRectangle(cornerRadius: JPRadius.field))"], in: photos, "県の写真")
    }

    // MARK: - 撮影スポットの地図（板 OfficialSpotMap）

    /// 下の帯は黒地（上の角 24）に真鍮の眉 → 明朝の名前 → text-2 の地域 → 真鍮の塗りの「経路 ↗」→ 断り書き。
    /// 座標の行は出さない（約1km に丸めた値を小数4桁で出さない）
    func testOfficialSpotMapBottomBar() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Spots/OfficialSpotMapView.swift")
        let bar = segment(view, from: "private func bottomBar(")
        assertInOrder(["Text(eyebrow: SpotScreen.eyebrow(review: spot.isDraft))", ".jpEyebrow()",
                       "spot.isDraft ? WebTheme.muted : WebTheme.accent",
                       ".font(JPFont.cardTitle)", ".foregroundStyle(WebTheme.text2)",
                       "Text(\"↗\")", ".jpPillButton(.main(onPhoto: false))",
                       ".accessibilityIdentifier(\"spot.official.mapScreen.directions\")",
                       "L(\"経路だけ Apple のマップで開きます。", ".foregroundStyle(WebTheme.text3)",
                       ".background(Color.black, in: UnevenRoundedRectangle(topLeadingRadius: JPRadius.xl"],
                      in: bar, "スポットの地図の下の帯")
        XCTAssertFalse(view.contains(".jpBottomBar()"), "v1 のぼかしの帯が残っている")
        XCTAssertFalse(view.contains("° N"), "丸めた座標を出している")
    }

    // MARK: - 撮影スポットの頁（板 SpotDetail）

    /// 写真は 460pt の主役。下端を黒へ溶かし、題（眉は白 88%・明朝 32・白 82%）を写真の上に白で載せる。
    /// 写真が無ければ地図の下の黒地に題（眉は真鍮）
    func testSpotPageHeroCarriesTheTitle() throws {
        XCTAssertEqual(OfficialSpotView.heroHeight, 460)
        XCTAssertEqual(OfficialSpotView.heroFadeHeight, 220)
        let text = try AppSources.code("Sources/JourneyPhoto/" + official)
        let hero = segment(text, from: "private func heroPhoto(")
        assertInOrder([".frame(height: Self.heroHeight)", ".overlay(RemoteImage(url: photo.url))",
                       "LinearGradient(colors: [Color.black.opacity(0), Color.black]",
                       ".frame(height: Self.heroFadeHeight)", "header(onPhoto: true)",
                       "CreditLinksMenu(", ".accessibilityIdentifier(\"spot.official.photoCredit\")"],
                      in: hero, "頭の写真")
        let header = segment(text, from: "private func header(onPhoto: Bool)")
        assertInOrder(["onPhoto ? Color.white.opacity(0.88) : (spot.isDraft ? WebTheme.muted : WebTheme.accent)",
                       ".font(JPFont.photoTitle)", "onPhoto ? WebTheme.muted : WebTheme.text2",
                       ".shadow(color: Color.black.opacity(onPhoto ? 0.6 : 0)"], in: header, "頁の頭")
        assertInOrder(["heroPhoto(photo)", "} else {", "heroMap", "header(onPhoto: false)"],
                      in: text, "写真が無いときの頭")
    }

    /// 地図のピンは真鍮（owner の好み）。頁の頭の地図・撮影地の頁の地図も地図のタブと同じ印
    func testSpotPageMapPinsAreBrass() throws {
        for path in [official, "Features/Spots/SpotDetailView.swift"] {
            let text = try AppSources.code("Sources/JourneyPhoto/" + path)
            XCTAssertTrue(text.contains("SpotMapMarker(photoURL: nil)"), "\(path) の地図のピンが真鍮の印でない")
            XCTAssertFalse(text.contains("mappin.circle.fill"), "\(path) に白のピンが残っている")
        }
    }

    /// 行動の札は同じ幅の大きな札（高さ 64・角 14・印 18 と 13 の太字を縦に）。押した状態は白 94% に墨
    func testActionTilesAreV2() throws {
        XCTAssertEqual(SpotDetailParts.actionHeight, 64)
        XCTAssertEqual(SpotDetailParts.actionIconSize, 18)
        XCTAssertTrue(try AppSources.code("Sources/JourneyPhoto/Features/Spots/SpotDetailParts.swift").contains("static let actionTitleFont: Font = .footnote.weight(.semibold)"))
        let parts = try AppSources.code("Sources/JourneyPhoto/Features/Spots/SpotDetailParts.swift")
        let label = segment(parts, from: "static func actionLabel(")
        assertInOrder(["VStack(spacing: JPSpace.xxs)", ".font(.system(size: actionIconSize))",
                       ".font(actionTitleFont)", ".frame(minHeight: actionHeight)",
                       "AnyShapeStyle(WebTheme.accentBackground)", "RoundedRectangle(cornerRadius: JPRadius.m)"],
                      in: label, "行動の札")
        XCTAssertFalse(label.contains(".frame(height: 48)"), "v1 の 48 が残っている")
    }

    /// 節の見出しは真鍮の眉と消える線（`JPEyebrowLine`）→ 明朝 22。頁の4つの節が眉を持つ
    func testSectionHeadersCarryEyebrows() throws {
        let parts = try AppSources.code("Sources/JourneyPhoto/Features/Spots/SpotDetailParts.swift")
        let header = segment(parts, from: "static func sectionHeader(")
        // 形は共通の節の見出し（2026-10-14: 撮影スポットだけ眉と題の間が 12 だった）
        XCTAssertTrue(header.contains("JPSectionHeading(eyebrow: eyebrow, spoken: spoken, title: title, titleLineLimit: nil)"),
                      "観光スポットの節の見出しが共通の JPSectionHeading を通っていない")
        let text = try AppSources.code("Sources/JourneyPhoto/" + official)
        for section in ["about", "guide", "light", "examples"] {
            XCTAssertTrue(text.contains("eyebrow: SpotScreen.sectionEyebrow(.\(section)).text"), "\(section) の眉が無い")
        }
        XCTAssertEqual(SpotScreen.Section.allCases.map { SpotScreen.sectionEyebrow($0).text }, ["概要", "撮り方", "写真", "光"])
    }

    /// 見どころは真鍮の等幅番号「01」と線の行。今の季節は札に「いま」（英語の表示は「NOW」）
    func testHighlightsAndSeasonAreV2() throws {
        XCTAssertEqual(OfficialSpotView.highlightNumber(0), "01")
        XCTAssertEqual(OfficialSpotView.highlightNumber(9), "10")
        XCTAssertTrue(OfficialSpotView.isCurrentSeason("autumn", current: "autumn"))
        XCTAssertFalse(OfficialSpotView.isCurrentSeason("winter", current: "autumn"))
        let text = try AppSources.code("Sources/JourneyPhoto/" + official)
        XCTAssertTrue(text.contains("highlightList(body.highlights)"))
        XCTAssertFalse(text.contains("bullet(line)"), "見どころが「—」の行頭のまま")
        let list = segment(text, from: "private func highlightList(")
        assertInOrder(["Text(Self.highlightNumber(index))", ".font(JPFont.mono(JPTypeScale.footnote",
                       ".foregroundStyle(WebTheme.accent)", "JPCardDivider()"], in: list, "見どころ")
        let seasons = segment(text, from: "private func seasonGroup(")
        assertInOrder(["Self.isCurrentSeason(season.season, current: current)", "JPCard {", "Text(eyebrow: L(\"いま\", \"NOW\"))",
                       ".background(WebTheme.accent, in: RoundedRectangle(cornerRadius: 4))"], in: seasons, "季節")
        // 光の時刻は v2 の札（JPCard）
        XCTAssertTrue(segment(text, from: "private var lightSection: some View {").contains("JPCard {"))
    }

    /// 写真0枚は破線の札（明朝 18 の見出し・13 の text-2・投稿のボタン）。投稿のボタンは1つの口
    func testEmptyPhotosCardIsDashed() throws {
        // 2026-11-23（札 #710 の案7）: 破線は真鍮 60%・1.5（黒地の上の合図）
        XCTAssertEqual(OfficialSpotView.emptyDashOpacity, 0.6)
        XCTAssertEqual(OfficialSpotView.emptyDashWidth, 1.5)
        let text = try AppSources.code("Sources/JourneyPhoto/" + official)
        let photos = segment(text, from: "private var spotPhotos: some View {")
        assertInOrder(["if showsEmptyPhotosCard {", ".font(JPFont.rowTitle)", ".foregroundStyle(WebTheme.text2)",
                       "postButton", "StrokeStyle(lineWidth: Self.emptyDashWidth, dash: [4, 4])",
                       "} else {", "PhotoGrid(photos: linked)", "postButton"], in: photos, "この観光スポットの写真")
        XCTAssertEqual(count(".accessibilityIdentifier(\"spot.official.post\")", in: text), 1)
        // 主ボタンの色は共通の決まりのまま（写真があれば白・無ければ真鍮）
        XCTAssertTrue(segment(text, from: "private var postButton: some View {")
            .contains(".jpPillButton(Self.postButtonStyle(hasCover: shown.photo != nil,"))
    }

    /// 近くの撮影スポットは線で区切った行（明朝の名前・等幅の距離・高さ 56）。公式サイトは真鍮のまま
    func testNearbyRowsAndOfficialSite() throws {
        XCTAssertEqual(OfficialSpotView.nearbyRowHeight, 56)
        let text = try AppSources.code("Sources/JourneyPhoto/" + official)
        let row = segment(text, from: "private func nearbyRow(")
        assertInOrder([".font(JPFont.rowTitle)", "NearbyPhotos.label(km: km)",
                       ".font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))",
                       ".frame(minHeight: Self.nearbyRowHeight)"], in: row, "近くの行")
        XCTAssertFalse(row.contains("mappin.circle"))
        // 外へ出る「公式サイト」は真鍮（owner の決まり 2026-10-02）
        assertInOrder(["L(\"公式サイト\"", ".frame(minHeight: WebTheme.minTapTarget)",
                       ".foregroundStyle(WebTheme.accent)"], in: text, "公式サイト")
    }

    // MARK: - 識別子（UI テスト・画面写真が使う）

    /// 作り替えで UI テストの目印を落とさない
    func testUITestIdentifiersSurvive() throws {
        let expected: [(String, [String])] = [
            (map, ["map.search", "map.photoPin", "map.photoCluster", "map.showAll", "map.pinCard",
                   "map.officialCard", "map.officialCard.open", "map.placeCard", "map.listButton", "map.filter",
                   "map.category.clear", "map.categoryEmpty.clear"]),
            (listSheet, ["map.spotRow", "map.region", "map.regionSpotRow", "map.list.close", "map.list", "map.list.filter"]),
            (official, ["spot.official", "spot.official.photoCredit", "spot.official.draftNotice",
                        "spot.official.wish", "spot.official.map", "spot.official.directions",
                        "spot.official.samples", "spot.official.composeGuide",
                        "spot.official.sampleCard", "spot.official.sampleCredit", "spot.official.light",
                        "spot.official.light.date", "spot.official.light.prev", "spot.official.light.next",
                        "spot.official.light.today", "spot.official.check", "spot.official.post",
                        "spot.official.share"]),
            ("Features/Spots/OfficialSpotMapView.swift", ["spot.official.mapScreen", "spot.official.mapScreen.directions"]),
        ]
        for (path, ids) in expected {
            let text = try AppSources.code("Sources/JourneyPhoto/" + path)
            for id in ids {
                XCTAssertTrue(text.contains("\"\(id)"), "\(path) から「\(id)」が消えた")
            }
        }
    }
}
