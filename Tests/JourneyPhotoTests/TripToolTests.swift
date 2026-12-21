import XCTest
@testable import JourneyPhoto

/// 旅の記録のタブの頭の荷札の道具の列（`TripTool`）と、本棚の見本（UI テスト）。2026-12-08 に `TripBookshelfTests` から分けた
final class TripToolTests: XCTestCase, TripShelfFixture {

    /// 🔴 荷札の触覚は押しが決まったときだけ（押したまま送りに移った指では鳴らさない）
    func testTagHapticOnlyOnTap() throws {
        let tag = try source("Features/Profile/TripToolTag.swift")
        let style = try XCTUnwrap(tag.range(of: "struct TripToolTagStyle: ButtonStyle {"))
        let feedback = try XCTUnwrap(tag.range(of: "struct TripToolTapFeedback: ViewModifier {"))
        XCTAssertFalse(tag[style.lowerBound..<feedback.lowerBound].contains(".sensoryFeedback("), "押した・離しただけで鳴る")
        XCTAssertTrue(tag[feedback.lowerBound...].contains(".simultaneousGesture(TapGesture().onEnded { taps += 1 })"))
        let page = try source("Features/Profile/MyPageView.swift")
        XCTAssertEqual(page.components(separatedBy: ".buttonStyle(TripToolTagStyle())").count,
                       page.components(separatedBy: ".modifier(TripToolTapFeedback())").count, "触覚の無い荷札がある")
    }


    /// 並びは決まった順。2026-12-11 判断（札 #875 の3）: 荷札は旅行プランと共同アルバムの2つにした。
    /// すれちがい帳と旅のトランクは ≡ のメニューの「旅の楽しみ」へ移した（機能は消さない）。
    /// 2026-12-21（板 18e）: 旅のスタンプ帳を3つ目に足した（メニューの行も残す）
    func testToolOrderIsPlansAlbumsAndStamps() throws {
        XCTAssertEqual(TripTool.allCases, [.plans, .albums, .stamps])
        // 今までの目印は変えない（UI テスト）
        XCTAssertEqual(TripTool.allCases.map(\.identifier), ["trips.plans", "trips.albums", "trips.stampBook"])
        XCTAssertEqual(TripTool.allCases.map(\.systemImage), ["calendar", "rectangle.stack", StampBookEntry.systemImage])
        // スタンプ帳の荷札はメニューの行と同じ呼び名
        XCTAssertEqual(TripTool.stamps.title, StampBookEntry.title)
        for tool in TripTool.allCases {
            XCTAssertFalse(tool.title.contains("・") || tool.title.contains("·"), tool.title)
        }
        let page = try source("Features/Profile/MyPageView.swift")
        XCTAssertFalse(page.contains("StampBookToolTag"), "マイページにスタンプ帳の荷札が残っている")
        XCTAssertFalse(page.contains("MyPageTrunkRow"), "マイページにトランクの荷札が残っている")
        XCTAssertFalse(page.contains("PassBookView()"), "マイページにすれちがい帳の荷札が残っている")
        XCTAssertEqual(StampBookEntry.title, L("旅のスタンプ帳", "Travel stamp book"))
        // 移した先（メニューの「旅の楽しみ」）にどちらの行も在る
        let menu = try source("Features/Common/SiteMenuView.swift")
        XCTAssertTrue(menu.contains("NavigationLink { PassBookView() }"), "メニューにすれちがい帳の行が無い")
        XCTAssertTrue(menu.contains(".accessibilityIdentifier(\"menu.trunk\")"), "メニューにトランクの行が無い")
        XCTAssertTrue(menu.contains("badge: TrunkEntryText.badge(trunkEntry.summary)"), "メニューのトランクの行に件数が無い")
    }

    /// 🔴 ≡ の点（トランクの件数の点を移した先）: 前にメニューを開いたあとに届いたラベルがあり、トランクの行が出る人だけ。戻すと落ちる
    func testMenuDotOnlyForLabelsSinceTheMenuWasOpened() {
        XCTAssertTrue(SiteMenuDot.shows(signedIn: true, trunkAvailable: true, pocket: ["a", "b"], seen: ["a"]))
        XCTAssertFalse(SiteMenuDot.shows(signedIn: true, trunkAvailable: true, pocket: ["a", "b"], seen: ["a", "b"]),
                       "メニューで見たラベルだけなのに点が出る（出しっぱなし）")
        XCTAssertFalse(SiteMenuDot.shows(signedIn: true, trunkAvailable: true, pocket: [], seen: []), "ラベルが無いのに点が出る")
        XCTAssertFalse(SiteMenuDot.shows(signedIn: true, trunkAvailable: false, pocket: ["a"], seen: []), "トランクの行が無い人に点が出る")
        XCTAssertFalse(SiteMenuDot.shows(signedIn: false, trunkAvailable: true, pocket: ["a"], seen: []))
        XCTAssertEqual(SiteMenuDot.label(dot: false), L("メニュー", "Menu"))
        XCTAssertNotEqual(SiteMenuDot.label(dot: true), SiteMenuDot.label(dot: false), "点を言葉で言わない（色だけで伝える）")
    }

    /// 見たラベルは人ごとに覚え、メニューを開くたびに今の手持ちで置き換える（貼った・消したラベルは忘れる）。退会で消える
    @MainActor
    func testMenuDotMemory() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "menuDot-\(UUID().uuidString)"))
        let memory = SiteMenuDotMemory(defaults: defaults)
        XCTAssertEqual(memory.seen(for: "u1"), [])
        memory.markSeen(["a", "b"], for: "u1")
        XCTAssertEqual(memory.seen(for: "u1"), ["a", "b"])
        XCTAssertEqual(memory.seen(for: "u2"), [], "別の人に前の人の見た印が残る")
        memory.markSeen(["b"], for: "u1")
        XCTAssertEqual(memory.seen(for: "u1"), ["b"])
        AccountLocalData.remove(userId: "u1", username: nil, defaults: defaults,
                                draftDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        XCTAssertEqual(memory.seen(for: "u1"), [], "退会で見た印が残る")
    }

    /// 荷札の寸法（案の頁）。押せる高さ 44、字の地の差は濃い灰の面の段から読む
    func testTagMetrics() throws {
        XCTAssertEqual(TripToolTag.height, 44)
        XCTAssertEqual(TripToolTag.spacing, 10)
        XCTAssertEqual(TripToolTag.chamfer, 8)
        XCTAssertEqual(TripToolTag.cornerRadius, 7)
        XCTAssertEqual(TripToolTag.holeDiameter, 7)
        XCTAssertEqual(TripToolTag.holeCenterX, 11)
        XCTAssertEqual(TripToolTag.leadingInset, 24)
        XCTAssertEqual(TripToolTag.trailingInset, 13)
        XCTAssertEqual(TripToolTag.faceTop, 0x1C1C1E)
        XCTAssertEqual(TripToolTag.faceBottom, 0x161617)
        XCTAssertEqual(TripToolTagStyle.pressedAngle, -1)
        XCTAssertEqual(TripToolTagStyle.pressedScale, 0.98)
        let tag = try source("Features/Profile/TripToolTag.swift")
        // 真鍮は呼び手が決める（旅行プランの印だけ）。荷札そのものは真鍮を持たない
        XCTAssertFalse(tag.contains("WebTheme.accent"), "荷札の中に真鍮を直に書いている")
        XCTAssertFalse(tag.contains("CountBadge"), "件数バッジ（トランクの分）が残っている")
        // 動きを減らす設定では明るくなるだけ
        XCTAssertTrue(tag.contains("pressed && !reduceMotion ? Self.pressedAngle : 0"))
        XCTAssertTrue(tag.contains("pressed && !reduceMotion ? Self.pressedScale : 1"))
    }

    /// 🔴 道具の列は旅の記録のタブの頭（旅の棚より上）。2026-12-21 から3つを横に送る列
    func testToolStripSitsAboveTheShelf() throws {
        let page = try source("Features/Profile/MyPageView.swift")
        let area = try XCTUnwrap(page.range(of: "private var tripsArea: some View {"))
        let rest = page[area.upperBound...]
        let tools = try XCTUnwrap(rest.range(of: "tripToolsCard"))
        let shelf = try XCTUnwrap(rest.range(of: "MyPageTripsShelf("))
        XCTAssertLessThan(tools.lowerBound, shelf.lowerBound, "道具の列が旅の棚の下にある")
        let card = try XCTUnwrap(page.range(of: "private var tripToolsCard: some View {"))
        let strip = String(page[card.upperBound...].prefix(3000))
        // 2026-12-21（板 18e）: 3つは幅に収まらないので横に送る列。右の端を薄くし、列の終わりにも同じ幅の余白
        XCTAssertTrue(strip.contains("ScrollView(.horizontal, showsIndicators: false)"), "3つなのに横に送れない")
        XCTAssertTrue(strip.contains(".frame(width: TripTool.fadeWidth)"), "右の端が薄くなっていない（送れると分からない）")
        XCTAssertTrue(strip.contains(".padding(.trailing, ProfileV2.gutter + TripTool.fadeWidth)"), "送り切っても最後の札が薄いまま")
        XCTAssertTrue(strip.contains("ForEach(TripTool.allCases)"))
        XCTAssertTrue(strip.contains(".accessibilityIdentifier(tool.identifier)"))
        XCTAssertFalse(strip.contains("JPRowLabel"), "縦の行が残っている")
    }

    /// 🔴 大きな字（アクセシビリティの大きさ）では荷札を縦に積み、全部を画面の中に並べる（Mac run 1765 の
    /// `testCapturesTrunkLargeText`: 横の列では画面の右の外に出て押せなかった）。ふつうの大きさは横に2つ
    func testToolStripStacksAtAccessibilitySizes() throws {
        XCTAssertTrue(TripTool.wrapsTags(isAccessibilitySize: true), "大きな字で荷札が横の列のまま（入口が画面の外に出る）")
        XCTAssertFalse(TripTool.wrapsTags(isAccessibilitySize: false), "ふつうの字で縦に積んでいる")
        let page = try source("Features/Profile/MyPageView.swift")
        let card = try XCTUnwrap(page.range(of: "private var tripToolsCard: some View {"))
        let tags = try XCTUnwrap(page.range(of: "private var tripToolTags: some View {"))
        let body = String(page[card.upperBound..<tags.lowerBound])
        let wrap = try XCTUnwrap(body.range(of: "if TripTool.wrapsTags(isAccessibilitySize: typeSize.isAccessibilitySize) {"))
        let stack = try XCTUnwrap(body.range(of: "VStack(spacing: TripToolTag.spacing) { tripToolTags }"))
        let row = try XCTUnwrap(body.range(of: "HStack(spacing: TripToolTag.spacing) { tripToolTags }"))
        XCTAssertTrue(wrap.lowerBound < stack.lowerBound && stack.lowerBound < row.lowerBound, "大きな字の枝が縦に積む形になっていない")
        XCTAssertTrue(page.contains("@Environment(\\.dynamicTypeSize) private var typeSize"))
    }

    /// タブは4つのまま（2026-11-23 owner「一旦3つのタブにするのは却下」）
    func testTabsStayFour() {
        XCTAssertEqual(ProfileTab.tabs(isMe: true), [.posts, .trips, .wishlist, .favorites])
    }

    /// 🔴 棚に説明の文を出さない（端末の旅のプライバシーの文は初めの許可の札だけ）
    func testShelfHasNoExplanations() throws {
        let device = try source("Features/Trips/DeviceTripShelf.swift")
        let section = try XCTUnwrap(device.range(of: "struct DeviceTripSection: View {"))
        let end = try XCTUnwrap(device.range(of: "struct DeviceOnlyChip"))
        let body = device[section.upperBound..<end.lowerBound]
        XCTAssertFalse(body.contains("撮影日時と場所から見つけた旅です"), "棚にプライバシーの文が残っている")
        XCTAssertFalse(body.contains("50km"), "棚に「家から50km」の文が残っている")
        XCTAssertFalse(body.contains(".jpEyebrow()"), "棚に「端末の中だけ」の眉が残っている")
        XCTAssertTrue(device.contains("DeviceTripText.introPrivacy"), "許可の札からプライバシーの文が消えた")
    }


    /// 見本の「旅が増えたとき」は3年に分けた14冊。同じ写真を1冊に2度入れない
    func testPreviewSampleSpansThreeYears() throws {
        let photos = try (0..<20).map { try photo("p\($0)", date: "2026-01-01") }
        let many = PreviewTripShelf.many(photos: photos)
        XCTAssertEqual(many.count, 14)
        XCTAssertEqual(Set(TripBookshelf.shelves(many.map(TripBookshelf.book)).map(\.year)), [2026, 2025, 2024])
        for trip in many {
            XCTAssertEqual(Set(trip.photos.map(\.id)).count, trip.photos.count, "\(trip.id) に同じ写真が2度入っている")
        }
        XCTAssertEqual(PreviewTripShelf.many(photos: []), [])
    }

    /// 見本の日の置き直しは、欄の多い写真（寸法・いいね・タグ・題・公開）でも作り直せる（元のまま残さない）。id は変えない
    func testPreviewSampleRedatesFullPhotos() throws {
        let json = ##"{"id":"full","src":"https://x/full.jpg","thumbSrc":"https://x/t.webp","userId":"owner","date":"2019-01-01","##
            + ##""createdAt":"2019-01-01T00:00:00.000Z","location":"金沢","width":4032,"height":3024,"likes":12,"published":true,"##
            + ##""tags":["秋"],"title":"兼六園","dominantColor":"#334455","displayName":"見本"}"##
        let full = try JSONDecoder.api.decode(Photo.self, from: Data(json.utf8))
        for trip in PreviewTripShelf.many(photos: [full]) {
            XCTAssertEqual(trip.photos.map(\.id), ["full"])
            XCTAssertNil(trip.photos.first?.date, "\(trip.id) の写真が置き直されていない（元の撮影日のまま）")
            XCTAssertEqual(TripBook.days(of: trip).map(\.number), [1])
        }
    }

    /// 見本の一冊の日の段は 1日目から旅の日数まで（写真の撮影日が旅の外でも、旅の日に置き直す）。
    /// 2026-11-23・Mac run 1765 と 1769: 見本の写真の撮影日のままで「-23日目」「5日目」になり、1日目が無く日めくりの試験が落ちた
    func testPreviewSampleDaysStartAtOne() throws {
        let photos = try (0..<30).map { try photo("p\($0)", date: $0 % 2 == 0 ? "2026-10-10" : "2023-03-01") }
        for trip in PreviewTripShelf.many(photos: photos) {
            let days = TripBook.days(of: trip).map(\.number)
            XCTAssertEqual(days.first, 1, "\(trip.id) が1日目から始まらない: \(days)")
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(identifier: "UTC")!
            let span = (utc.dateComponents([.day], from: trip.start, to: trip.end).day ?? 0) + 1
            XCTAssertTrue(days.allSatisfy { (1...span).contains($0) }, "\(trip.id) の日が旅の外: \(days)（\(span)日間）")
            XCTAssertEqual(days, days.sorted(), "\(trip.id) の日が順に並ばない")
            XCTAssertEqual(TripBookPageFlip.targetID(dayIDs: days.map { TripBookPageFlip.headerID(day: $0) }, passed: [], direction: 1),
                           "day-1", "表紙から左へ払っても1日目へめくれない")
        }
    }

    /// 見本の `lots`: 80冊を16年に分ける（画面の外まで続く棚。背の絵の控えの上限 60冊より多い）
    func testPreviewLotsSpansManyRows() throws {
        let photos = try (0..<6).map { try photo("p\($0)", date: "2026-05-0\($0 + 1)") }
        let lots = PreviewTripShelf.many(photos: photos, count: PreviewTripShelf.lotsCount)
        XCTAssertEqual(lots.count, PreviewTripShelf.lotsCount)
        XCTAssertGreaterThan(PreviewTripShelf.lotsCount, TripBookshelf.spineArtLimit, "控えの上限を試せない")
        XCTAssertEqual(Set(lots.map(\.id)).count, lots.count, "同じ id の本がある")
        let books = lots.map(TripBookshelf.book)
        let rows = TripBookshelf.shelves(books).flatMap { shelf in
            TripBookshelf.rows(widths: shelf.books.map { TripBookshelf.hitWidth(photos: $0.photoCount) },
                               available: TripBookshelf.rowWidth(screen: 390), gap: 0)
        }
        XCTAssertGreaterThan(rows.count, 4, "画面の外まで続かない")
        // 14冊のときは前と同じ（2026 に5冊、2025 に5冊、2024 に4冊）
        XCTAssertEqual(PreviewTripShelf.many(photos: photos).map { TripBookshelf.book($0).year },
                       Array(repeating: 2026, count: 5) + Array(repeating: 2025, count: 5) + Array(repeating: 2024, count: 4))
    }
}
