import XCTest
import SwiftUI
@testable import JourneyPhoto

/// ホームを軽くする直し（2026-12-14 軽量化・札 #899）の試験。見た目と動きは変えず、描き直しのたびの計算を減らした。
/// 値で確かめられる所は値で、画面の配線は Linux の模型では描けないのでソースで見る
@MainActor
final class HomeLightweightTests: XCTestCase {

    private func photo(_ id: String, user: String = "u1", tags: [String] = [], createdAt: String? = nil) throws -> Photo {
        let tagsJSON = tags.map { "\"\($0)\"" }.joined(separator: ",")
        let created = createdAt.map { ",\"createdAt\":\"\($0)\"" } ?? ""
        let json = "{\"id\":\"\(id)\",\"src\":\"/uploads/\(id).jpg\",\"userId\":\"\(user)\",\"tags\":[\(tagsJSON)]\(created)}"
        return try JSONDecoder.api.decode(Photo.self, from: Data(json.utf8))
    }

    private func story(_ id: String, user: String?, createdAt: String? = nil) throws -> Story {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x.test/\(id).jpg\""]
        if let user { fields.append("\"userId\":\"\(user)\"") }
        if let createdAt { fields.append("\"createdAt\":\"\(createdAt)\"") }
        return try JSONDecoder.api.decode(Story.self, from: Data(("{" + fields.joined(separator: ",") + "}").utf8))
    }

    /// 2つの並びが同じ入れ物か（中身を作り直していないか）
    private func sameStorage(_ a: [Photo], _ b: [Photo]) -> Bool {
        a.withUnsafeBufferPointer { left in b.withUnsafeBufferPointer { right in left.baseAddress == right.baseAddress } }
    }

    // MARK: - 1. ホームは TabRouter を丸ごと見ない

    /// 🔴 ホームは合図を見えない部品（`.tabRouterHooks`）で受ける。描くのに使うのはシートを閉じた回数の写しだけ
    func testHomeDoesNotObserveTheWholeTabRouter() throws {
        let home = try AppSources.code("Sources/JourneyPhoto/Features/Gallery/GalleryView.swift")
        XCTAssertFalse(home.contains("@ObservedObject private var tabRouter"), "合図のたびにホームを丸ごと組み直す")
        XCTAssertTrue(home.contains("private var tabRouter: TabRouter { TabRouter.shared }"))
        for hook in ["Color.clear.onChange(of: tabRouter.postSheetsClosed)",
                     "Color.clear.onChange(of: tabRouter.homeScreenRequests) { _, _ in openRequestedScreen() }",
                     "Color.clear.onChange(of: tabRouter.homeTopRequests) { _, _ in scrollToFeedTop(proxy) }",
                     "Color.clear.onChange(of: HomeClosedSheets(tabRouter), initial: true)"] {
            XCTAssertTrue(home.contains(hook), "\(hook) を見えない部品で受けていない")
        }
        // 「おすすめの人」でフォローした後の頭への送りも、今までどおり受ける
        XCTAssertTrue(home.contains(".onChange(of: scrollToTopRequests) { _, _ in scrollToFeedTop(proxy) }"))
        // 描くときに TabRouter を直に読まない（読むと、見張っていないので古い値のまま描く）
        XCTAssertFalse(home.contains("tabRouter.postSheetsClosed &+"), "輪の合図を TabRouter から直に読んでいる")
        XCTAssertFalse(home.contains("&+ tabRouter.menuSheetsClosed"), "上の札の合図を TabRouter から直に読んでいる")
        XCTAssertTrue(home.contains("StoriesRow(reloadToken: closedSheets.posts &+ storiesRefresh"))
        XCTAssertEqual(home.components(separatedBy: "reloadToken: storiesRefresh &+ closedSheets.menus").count - 1, 2,
                       "上の札と季節の段が同じ合図で読み直していない")
    }

    /// 閉じた回数の写しは、TabRouter の2つの数をそのまま持つ。どちらかが増えれば違う値になる
    func testClosedSheetsCopiesBothCounters() {
        let router = TabRouter()
        // 閉じると公開の一覧に重ねる控え（共有）にも書くので、ほかの試験に残さない
        defer { PostedPhotos.Ledger.shared.clear() }
        let before = HomeClosedSheets(router)
        XCTAssertEqual(before, HomeClosedSheets(posts: router.postSheetsClosed, menus: router.menuSheetsClosed))
        router.postSheetClosed()
        let afterPost = HomeClosedSheets(router)
        XCTAssertNotEqual(afterPost, before, "投稿のシートを閉じても読み直さない")
        XCTAssertEqual(afterPost.posts, before.posts + 1)
        XCTAssertEqual(afterPost.menus, before.menus)
        router.menuSheetClosed()
        let afterMenu = HomeClosedSheets(router)
        XCTAssertNotEqual(afterMenu, afterPost, "メニューを閉じても読み直さない")
        XCTAssertEqual(afterMenu.menus, afterPost.menus + 1)
        XCTAssertEqual(afterMenu.posts, afterPost.posts)
    }

    // MARK: - 2. 札に渡す並びの控え

    /// 🔴 材料と「見せない」の写しが同じなら、前と同じ入れ物を返す（受け取る札の `==` がすぐ同じと分かる）。
    /// 中身は `ModerationSnapshot.visible` と同じ
    func testShownPhotosAreReusedUntilInputsChange() throws {
        let all = [try photo("a", user: "u1"), try photo("b", user: "u2"), try photo("c", user: "u3")]
        var hidden = ModerationSnapshot()
        hidden.blocked = ["u2"]
        let memo = HomeShownPhotosMemo()
        let first = memo.visible(all, hiding: hidden)
        XCTAssertEqual(first, hidden.visible(all))
        XCTAssertEqual(first.map(\.id), ["a", "c"], "ブロックした人の写真が残っている")
        XCTAssertEqual(memo.computeCount, 1)
        let again = memo.visible(all, hiding: hidden)
        XCTAssertTrue(sameStorage(first, again), "描き直すたびに新しい並びを作っている")
        XCTAssertEqual(memo.computeCount, 1)

        hidden.reported = ["c"]
        XCTAssertEqual(memo.visible(all, hiding: hidden).map(\.id), ["a"], "通報したのに前の並びを返した")
        XCTAssertEqual(memo.computeCount, 2)
        let more = all + [try photo("d", user: "u4")]
        XCTAssertEqual(memo.visible(more, hiding: hidden).map(\.id), ["a", "d"], "全件が替わったのに前の並びを返した")
        XCTAssertEqual(memo.computeCount, 3)
    }

    /// 🔴 自分の写真は**消した印だけ**で落とす（全部の `gone` では絞らない・2026-10-12 判断）。同じなら前と同じ入れ物
    func testOwnPhotosDropOnlyDeletedAndAreReused() throws {
        let mine = [try photo("m1"), try photo("m2"), try photo("m3")]
        let memo = HomeShownPhotosMemo()
        let first = memo.own(mine, droppingDeleted: ["m2"])
        XCTAssertEqual(first.map(\.id), ["m1", "m3"])
        XCTAssertTrue(sameStorage(first, memo.own(mine, droppingDeleted: ["m2"])), "描き直すたびに新しい並びを作っている")
        XCTAssertEqual(memo.computeCount, 1)
        XCTAssertEqual(memo.own(mine, droppingDeleted: []).map(\.id), ["m1", "m2", "m3"], "消した印が外れたのに前の並びを返した")
        XCTAssertEqual(memo.computeCount, 2)

        let home = try AppSources.code("Sources/JourneyPhoto/Features/Gallery/GalleryView.swift")
        XCTAssertFalse(home.contains("dropped.visible(model.allPhotosForTheme)"), "ホームが描くたびに全件を絞り直している")
        XCTAssertFalse(home.contains("model.myPhotos.filter {"), "ホームが描くたびに自分の写真を絞り直している")
        XCTAssertTrue(home.contains("@State private var shownMemo = HomeShownPhotosMemo()"))
    }

    // MARK: - 3. 並び（HomeMosaic）は描く値だけで比べる

    /// 🔴 続きの目印は `AnyView` なので比べず、中身を決める値（`HomeFeedFooterState`）で比べる
    func testMosaicComparesFooterByState() throws {
        let groups = PhotoGroups.group([try photo("a"), try photo("b")])
        let state = HomeFeedFooterState(hasMorePages: true, pageFailed: false, isLoadingPage: false, loadedPageCount: 1)
        func mosaic(_ groups: [PhotoGroups.Group], _ state: HomeFeedFooterState?, first: Set<String> = []) -> HomeMosaic {
            HomeMosaic(groups: groups, footer: state == nil ? nil : AnyView(EmptyView()), footerState: state,
                       firstPostIds: first)
        }
        let base = mosaic(groups, state)
        XCTAssertTrue(base == mosaic(groups.map { $0 }, state), "目印を作り直しただけで並びを描き直す")
        XCTAssertFalse(base == mosaic(groups, nil), "目印が消えたのに描き直さない")
        XCTAssertFalse(base == mosaic(groups, HomeFeedFooterState(hasMorePages: true, pageFailed: true,
                                                                   isLoadingPage: false, loadedPageCount: 1)),
                       "読めなかったのに「もう一度」を出さない")
        XCTAssertFalse(base == mosaic(groups, HomeFeedFooterState(hasMorePages: true, pageFailed: false,
                                                                   isLoadingPage: false, loadedPageCount: 2)),
                       "次のページを読んだのに目印を作り直さない")
        XCTAssertFalse(base == mosaic(Array(groups.prefix(1)), state), "写真が替わったのに描き直さない")
        XCTAssertFalse(base == mosaic(groups, state, first: ["a"]), "はじめての投稿の印が替わったのに描き直さない")

        // ホームは3つの並びを `.equatable()` で包み、目印を渡す所では中身の値も渡す
        let home = try AppSources.code("Sources/JourneyPhoto/Features/Gallery/GalleryView.swift")
        let section = home.components(separatedBy: "private func feedSection(_ rows: HomeFeedPageMemo.Rows,")[1]
            .components(separatedBy: "nonisolated static let seasonShelfTopTrim")[0]
        XCTAssertEqual(section.components(separatedBy: "HomeMosaic(groups:").count - 1, 3)
        XCTAssertEqual(section.components(separatedBy: ".equatable()").count - 1, 3, "並びを .equatable() で包んでいない")
        XCTAssertEqual(section.components(separatedBy: "footer: ").count - 1,
                       section.components(separatedBy: "footerState: ").count - 1, "目印だけ渡して中身の値を渡していない")
        // 目印の中身（`pageFooter`）が読む値は、全部 `HomeFeedFooterState` に入れる
        let footer = home.components(separatedBy: "private var pageFooter: some View {")[1]
            .components(separatedBy: "private var feedEmptyState")[0]
        for read in ["model.hasMorePages", "model.pageFailed", "model.isLoadingPage", "model.loadedPageCount"] {
            XCTAssertTrue(footer.contains(read))
            XCTAssertTrue(home.contains(read.replacingOccurrences(of: "model.", with: "") + ": " + read),
                          "\(read) を比べる値に入れていない")
        }
    }

    // MARK: - 4. ストーリーの輪

    /// 🔴 人ごとの束の索引は、`StoryPlayback.siblings(of:in:)` と同じ並びを返す
    func testSiblingIndexMatchesStoryPlayback() throws {
        let stories = [
            try story("a2", user: "a", createdAt: "2026-12-14T03:00:00.000Z"),
            try story("b1", user: "b", createdAt: "2026-12-14T01:00:00.000Z"),
            try story("a1", user: "a", createdAt: "2026-12-14T02:00:00.000Z"),
            try story("n1", user: nil),
            try story("e1", user: ""),
            try story("a3", user: "a"),
            try story("b2", user: "b", createdAt: "2026-12-14T01:00:00.000Z"),
        ]
        let index = StorySiblingIndex(stories)
        for story in stories {
            XCTAssertEqual(index.siblings(of: story).map(\.id),
                           StoryPlayback.siblings(of: story, in: stories).stories.map(\.id), "\(story.id) の束が違う")
        }
        // 一覧に無い1本は、その1本だけ
        let stray = try story("x", user: "a")
        XCTAssertEqual(index.siblings(of: stray).map(\.id), ["x"])
        XCTAssertEqual(StoryPlayback.siblings(of: stray, in: stories).stories.map(\.id), ["x"])
    }

    /// 輪の束は一覧が替わったときだけ作り直す。「1年前」の旅は body で1回だけ探す。投稿した写真の日と位置は控えから
    func testStoriesRowComputesOncePerBody() throws {
        let row = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoriesRow.swift")
        XCTAssertTrue(row.contains("@Published private(set) var stories: [Story] = [] { didSet { siblingIndex = nil } }"),
                      "一覧が替わっても束の索引を捨てない")
        XCTAssertFalse(row.contains("StoryPlayback.siblings(of: story, in: stories).stories"), "束を引くたびに全件をなめている")
        let others = row.components(separatedBy: "ForEach(ordered.others) { story in")[1]
            .components(separatedBy: ".padding(.horizontal, 16)")[0]
        XCTAssertEqual(others.components(separatedBy: "model.siblings(of:").count - 1, 1, "輪1つで束を何度も引いている")
        XCTAssertTrue(row.contains("yearAgoRing(yearAgoPick)"))
        XCTAssertFalse(row.contains("private var yearAgoRing"), "輪の形と中身で去年の旅を2回探している")
        let ring = row.components(separatedBy: "private func yearAgoRing(_ found: YearAgoTrips.Pick?) -> some View {")[1]
            .components(separatedBy: "private func markYearAgoPosted()")[0]
        XCTAssertFalse(ring.contains("yearAgoPick"), "輪の中でもう一度去年の旅を探している")
        XCTAssertTrue(row.contains("@State private var postedMemo = DerivedMemo<[Photo], [LibraryTrips.PostedShot]>()"))
    }

    // MARK: - 5. 今週のお題の札

    /// 🔴 札の中身（みんなの参加・背景）は `WeeklyTheme.participants` と前の背景の決め方のまま
    func testWeeklyThemeContentMatchesTheOldRules() throws {
        let now = ServerDate.parse("2026-11-11T03:00:00.000Z")!
        let theme = WeeklyTheme.current(now)
        XCTAssertEqual(theme.tag, "紅葉")
        let joined = try photo("j1", tags: ["紅葉"], createdAt: "2026-11-10T03:00:00.000Z")
        let old = try photo("o1", tags: ["紅葉"], createdAt: "2026-10-01T03:00:00.000Z")
        let other = try photo("x1", tags: ["海"], createdAt: "2026-11-10T03:00:00.000Z")

        let withJoined = WeeklyThemeCardContent.make(theme: theme, photos: [other, old, joined], now: now)
        XCTAssertEqual(withJoined.participants, WeeklyTheme.participants(theme, photos: [other, old, joined], now: now))
        XCTAssertEqual(withJoined.participants.map(\.id), ["j1"])
        XCTAssertEqual(withJoined.backdrop?.id, "j1", "参加があるのに背景が1枚目でない")

        let noneJoined = WeeklyThemeCardContent.make(theme: theme, photos: [other, old], now: now)
        XCTAssertTrue(noneJoined.participants.isEmpty)
        XCTAssertEqual(noneJoined.backdrop?.id, "o1", "参加が無い週に、お題のタグの写真を背景にしていない")
        XCTAssertNil(WeeklyThemeCardContent.make(theme: theme, photos: [other], now: now).backdrop,
                     "別のお題の写真を背景に当てている")
    }

    /// 札は今週と公開の写真が同じあいだ、中身を作り直さない。お題は札を作るときに1回だけ決める
    func testWeeklyThemeCardRemembersItsContent() throws {
        let now = ServerDate.parse("2026-11-11T03:00:00.000Z")!
        let theme = WeeklyTheme.current(now)
        let photos = [try photo("j1", tags: ["紅葉"], createdAt: "2026-11-10T03:00:00.000Z")]
        let memo = DerivedMemo<WeeklyThemeCardContent.Key, WeeklyThemeCardContent>()
        let key = WeeklyThemeCardContent.Key(theme: theme, week: WeeklyTheme.weekRange(now), photos: photos)
        _ = memo.value(for: key) { WeeklyThemeCardContent.make(theme: theme, photos: photos, now: now) }
        _ = memo.value(for: key) { WeeklyThemeCardContent.make(theme: theme, photos: photos, now: now) }
        XCTAssertEqual(memo.computeCount, 1, "同じ週・同じ写真で作り直した")
        let nextWeek = ServerDate.parse("2026-11-18T03:00:00.000Z")!
        let next = WeeklyThemeCardContent.Key(theme: WeeklyTheme.current(nextWeek), week: WeeklyTheme.weekRange(nextWeek),
                                              photos: photos)
        XCTAssertNotEqual(key, next, "週が替わっても前の中身を使う")

        let card = try AppSources.code("Sources/JourneyPhoto/Features/Gallery/WeeklyThemeCard.swift")
        XCTAssertTrue(card.contains("private let theme = WeeklyTheme.current()"))
        XCTAssertFalse(card.contains("private var theme: WeeklyTheme.Theme"), "描くたびにお題を何度も決めている")
        XCTAssertTrue(card.contains("@State private var contentMemo"))
    }

    // MARK: - 6. 端末の旅の地名と時間帯

    /// 地名と時間帯は変わったときだけ入れる。時間帯が同じなら一冊の控えを捨てない
    func testDeviceTripNamesAndZonesAssignOnlyWhenChanged() throws {
        let store = try AppSources.code("Sources/JourneyPhoto/Services/DeviceTripLibrary.swift")
        XCTAssertTrue(store.contains("@Published private(set) var zones: [String: String] = [:] { didSet { if zones != oldValue { booksRevision &+= 1 } } }"),
                      "同じ時間帯を入れても一冊の控えを捨てている")
        XCTAssertTrue(store.contains("if names != current.names { names = current.names }"))
        XCTAssertTrue(store.contains("if zones != current.zones { zones = current.zones }"))
        XCTAssertFalse(store.contains("\n            names = current.names\n"), "同じ地名でも入れて画面を描き直させている")
    }

    // MARK: - 7. 「投稿しました」の絵

    /// 🔴 絵はカードごとに1回だけ作る。作れなかった（nil）ことも覚え、描くたびに作り直さない
    func testPostedSummaryDecodesTheCardOnce() throws {
        let memo = DerivedMemo<UUID, Int?>()
        let card = UUID()
        var made = 0
        for _ in 0..<3 { _ = memo.value(for: card) { made += 1; return nil } }
        XCTAssertEqual(made, 1, "作れなかった絵を描くたびに作り直している")
        _ = memo.value(for: UUID()) { made += 1; return 1 }
        XCTAssertEqual(made, 2, "別のカードなのに前の絵を使った")

        let sheet = try AppSources.code("Sources/JourneyPhoto/Features/Upload/PostedSummarySheet.swift")
        XCTAssertTrue(sheet.contains("@State private var cardImage = DerivedMemo<UUID, UIImage?>()"))
        XCTAssertTrue(sheet.contains("if let image = cardImage.value(for: card.id, { UIImage(data: card.photoData) }) {"),
                      "描くたびに絵を作り直している")
        XCTAssertEqual(sheet.components(separatedBy: "UIImage(data:").count - 1, 1)
    }
}
