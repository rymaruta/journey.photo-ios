import XCTest
@testable import JourneyPhoto

/// v2 の板（StoryRings・Main・StoryInsights・StoryReplies・HighlightPlayer）に合わせた直し（2026-10-16）。
///
/// 画面の部品は Linux では描けないので、`StoryV2DesignTests` と同じく**値は数で**、**部品の作りは
/// 元のファイルを読んで**見張る。番号は直しの一覧（18・19・23〜25・27〜29・36〜42）。
final class StoryV2RingsFixTests: XCTestCase {

    /// `start` から `end` の手前までを切り出す（ほかの関数の同じ字に当たらないように）
    private func slice(_ text: String, from start: String, to end: String,
                       file: StaticString = #filePath, line: UInt = #line) -> String {
        guard let s = text.range(of: start) else {
            XCTFail("「\(start)」が無い", file: file, line: line)
            return ""
        }
        guard let e = text.range(of: end, range: s.upperBound..<text.endIndex) else {
            XCTFail("「\(start)」の後に「\(end)」が無い", file: file, line: line)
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

    // MARK: - 18 戻すばねの間も時計を止める

    func testReelHoldsTheClockWhileSpringingBack() throws {
        let reel = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryReelView.swift")
        XCTAssertTrue(reel.contains("holds: finger.axis != nil || turning || settling"),
                      "戻すばねの間に時計が進む")
        // 閉じずに戻る縮み・回らずに戻る横のどちらも `settle` を通す
        XCTAssertTrue(reel.contains("settle { settleY = 0 }"), "下へ払って戻すばねが止めていない")
        XCTAssertFalse(reel.contains("withAnimation(settleAnimation) { settleY = 0 }"))
        XCTAssertFalse(reel.contains("withAnimation(settleAnimation) { settleX = 0 }"))
        let settle = slice(reel, from: "private func settle(", to: "private func face<")
        assertInOrder(["settleRun += 1", "settling = true", "withAnimation(settleAnimation, change)",
                       "Task.sleep(for: .milliseconds(Int(Self.settleDuration * 1000)))",
                       "if run == settleRun { settling = false }"], in: settle, "戻すばね")
        // ばね（response 0.3）より先に解かない
        XCTAssertGreaterThanOrEqual(StoryReelView.settleDuration, 0.3)
    }

    // MARK: - 19 隣の面を本物の閲覧画面と同じ形に

    func testReelFaceMatchesTheViewerFrame() throws {
        XCTAssertEqual(StoryViewerMetrics.photoRadius, JPRadius.xl)
        XCTAssertEqual(StoryViewerMetrics.footerHeight, 60)
        let reel = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryReelView.swift")
        let face = slice(reel, from: "private struct StoryReelFace", to: ".accessibilityHidden(true)")
        assertInOrder(["VStack(spacing: 0)", "StoryPoster(story: story",
                       "UnevenRoundedRectangle(bottomLeadingRadius: StoryViewerMetrics.photoRadius",
                       "bottomTrailingRadius: StoryViewerMetrics.photoRadius",
                       ".ignoresSafeArea(edges: .top)",
                       "Color.black.frame(height: StoryViewerMetrics.footerHeight)"], in: face, "隣の面")
        // 閲覧画面も同じ値（片方だけ変えると、回りきった瞬間に跳ねる）
        let viewer = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryViewerView.swift")
        XCTAssertTrue(viewer.contains("footerHeight: CGFloat = StoryViewerMetrics.footerHeight"))
        // ハイライトも同じ角丸（2026-10-16・板 HighlightPlayer）。隣の面と同じ値を読む
        XCTAssertTrue(viewer.contains("UnevenRoundedRectangle(bottomLeadingRadius: StoryViewerMetrics.photoRadius"),
                      "閲覧画面の写真の角が StoryViewerMetrics.photoRadius を読んでいない（隣の面と跳ねる）")
    }

    // MARK: - 23・24 反応の画面の印と読み上げ

    func testInsightsRowMarksMatchTheViewer() throws {
        XCTAssertEqual(StoryInsightsView.replySymbol, "message")
        // 2026-11-30: 反応は送られた絵文字の名前で読む（何でも「いいねしました」にしない）
        XCTAssertEqual(StoryInsightsView.reactionLabel("❤️"), L("いいねのリアクション", "Like reaction"))
        XCTAssertEqual(StoryInsightsView.reactionLabel("😂"), L("笑ったのリアクション", "Haha reaction"))
        XCTAssertEqual(StoryInsightsView.repliedLabel, L("返信しました", "Replied"))
        let insights = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryInsightsView.swift")
        XCTAssertFalse(insights.contains("bubble.left"), "角の吹き出しが残っている")
        XCTAssertTrue(insights.contains("Image(systemName: Self.replySymbol)"))
        XCTAssertTrue(insights.contains(".accessibilityLabel(Self.repliedLabel)"))
        // 閲覧画面の自分の足元の返信の丸と同じ記号
        let viewer = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryViewerView.swift")
        XCTAssertTrue(viewer.contains("ownCircle(symbol: \"\(StoryInsightsView.replySymbol)\")"))
    }

    // MARK: - 25 「閉じる」は左上（2026-11-13 owner 承認・#187。前は見出しの行の右端）

    func testInsightsCloseSitsInTheHeaderRow() throws {
        let insights = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryInsightsView.swift")
        let header = slice(insights, from: "private var header: some View", to: "private var postedLine")
        // 閉じるは見出しの行の HStack の先頭（左端）。他のバーの無いシートとそろえる
        assertInOrder(["HStack(alignment: .top", "SheetCloseButton(onContent: true)", "StoryPoster(story: story)",
                       "ストーリーの反応", "Spacer(minLength: 0)"], in: header, "見出しの行")
        XCTAssertEqual(header.components(separatedBy: "SheetCloseButton").count - 1, 1, "閉じるが見出しの行に2つある")
        let head = slice(insights, from: "var body: some View", to: "private var header: some View")
        XCTAssertFalse(head.contains("SheetCloseButton"), "閉じるが見出しの上の別の行に残っている")
        // 上のバーは隠す（呼び出し側のバーの「閉じる」と2つ出さない）
        let body = slice(insights, from: "var body: some View", to: "private var header: some View")
        XCTAssertTrue(body.contains(".toolbar(.hidden, for: .navigationBar)"), "上のバーに2つ目の「閉じる」が出る")
    }

    // MARK: - 27・28 返信の一覧のシート

    func testRepliesSheetStopsAtTheBoardTop() throws {
        XCTAssertEqual(StoryRepliesSheet.boardTop, 160)
        XCTAssertEqual(Double(StoryRepliesSheet.detentFraction), 1 - 160.0 / 844.0, accuracy: 0.0001)
        let sheet = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryRepliesSheet.swift")
        // 下の高さのシートなので当たりを 46 にする開き方（札 #768）
        XCTAssertTrue(sheet.contains(".jpSheetDetents([.fraction(Self.detentFraction)])"))
    }

    func testRepliesLockNoteSitsAtTheSheetBottom() throws {
        let sheet = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryRepliesSheet.swift")
        let body = slice(sheet, from: "var body: some View", to: "private var heading")
        // 一覧の中（ForEach の後）に続けて置かない。シートの下端に留める
        let list = slice(body, from: "ScrollView {", to: ".refreshable")
        XCTAssertFalse(list.components(separatedBy: "\n").contains { $0.trimmingCharacters(in: .whitespaces) == "footnote" },
                       "錠の注記が一覧の終わりに続いている")
        assertInOrder([".refreshable", ".safeAreaInset(edge: .bottom", "footnote"], in: body, "錠の注記")
    }

    // MARK: - 29・36 ハイライトの再生

    func testHighlightHidesTheTabBar() throws {
        let player = try AppSources.code("Sources/JourneyPhoto/Features/Profile/HighlightPlayerView.swift")
        let body = slice(player, from: "var body: some View", to: "static func showsNavigationBar")
        XCTAssertTrue(body.contains(".toolbar(.hidden, for: .tabBar)"), "再生中に下のタブバーが残る")
    }

    func testHighlightBarDoesNotFlashWhileLoading() throws {
        // 読み込み中・中身があるときは出さない。札（空・失敗・もう無い）のときだけ出す
        XCTAssertFalse(HighlightPlayerView.showsNavigationBar(itemCount: nil, failed: false, gone: false),
                       "読み込み中にバーと題が出て、中身が出た瞬間に消える")
        XCTAssertFalse(HighlightPlayerView.showsNavigationBar(itemCount: 3, failed: false, gone: false))
        XCTAssertFalse(HighlightPlayerView.showsNavigationBar(itemCount: 3, failed: true, gone: false),
                       "中身を出したまま読み直しに失敗した回にバーが重なる")
        XCTAssertTrue(HighlightPlayerView.showsNavigationBar(itemCount: 0, failed: false, gone: false))
        XCTAssertTrue(HighlightPlayerView.showsNavigationBar(itemCount: nil, failed: true, gone: false))
        XCTAssertTrue(HighlightPlayerView.showsNavigationBar(itemCount: nil, failed: false, gone: true))
        let player = try AppSources.code("Sources/JourneyPhoto/Features/Profile/HighlightPlayerView.swift")
        let body = slice(player, from: "var body: some View", to: "static func showsNavigationBar")
        XCTAssertTrue(body.contains(".toolbar(Self.showsNavigationBar(itemCount:"))
        // 読み込み中も出口を置く（バーを隠すので戻るが無い）
        let loading = slice(body, from: "ProgressView()", to: ".webScreen()")
        XCTAssertTrue(loading.contains("loadingClose"), "読み込み中に出口が無い")
    }

    /// 中身が空のハイライト（2026-11-30）: 見る人には「まだストーリーがありません」だけ（持ち主の事情を言わない）、
    /// 本人には札の中に「編集」。もう無い札の言葉は編集の画面と同じ
    func testEmptyHighlightNote() throws {
        let theirs = HighlightPlayerView.emptyNote(isMine: false)
        XCTAssertEqual(theirs.title, L("まだストーリーがありません", "No stories yet"))
        XCTAssertNil(theirs.actionTitle, "見る人に編集の一手を出した")
        XCTAssertFalse(theirs.message.contains(L("アーカイブ", "archive")), "見る人に持ち主のアーカイブの話をした")
        let mine = HighlightPlayerView.emptyNote(isMine: true)
        XCTAssertEqual(mine.title, theirs.title)
        XCTAssertEqual(mine.actionTitle, L("編集", "Edit"))
        XCTAssertEqual(HighlightPlayerView.goneMessage, L("削除されたか、見られなくなりました。", "It was deleted or is no longer available."))
        // 「もう一度」は共通の部品（`ErrorBanner` の中の `RetryButton`）。自前の `.bordered` を残さない
        let player = try AppSources.code("Sources/JourneyPhoto/Features/Profile/HighlightPlayerView.swift")
        XCTAssertFalse(player.contains(".buttonStyle(.bordered)"))
        let editor = try AppSources.code("Sources/JourneyPhoto/Features/Profile/HighlightEditorView.swift")
        XCTAssertTrue(editor.contains("EmptyState(title: HighlightPlayerView.goneTitle, message: HighlightPlayerView.goneMessage)"))
        // 単位は「本」（ストーリーの数・見出しの「ストーリーハイライト 5本」とそろえる）
        XCTAssertTrue(editor.contains("L(\"\\(picked.count)本を選択\""))
        XCTAssertTrue(editor.contains("L(\"\\(index + 1)本目\""))
        XCTAssertFalse(editor.contains("件を選択"))
        // 一覧の字は JPFont（系統の字の直書きを残さない）
        let list = String(player[player.range(of: "struct HighlightsListView")!.lowerBound...])
        XCTAssertFalse(list.contains(".font(.subheadline") || list.contains(".font(.caption)") || list.contains(".font(.callout)"))
        // 「＋」は文字の大きさの設定に合わせる（固定の 20pt にしない）
        let row = try AppSources.code("Sources/JourneyPhoto/Features/Profile/HighlightsRow.swift")
        XCTAssertFalse(row.contains(".font(.system(size: 20))"))
    }

    // MARK: - 37 自分のハイライトの「…」

    func testOwnHighlightAlwaysHasTheTopMenu() {
        XCTAssertTrue(StoryPlayback.showsTopMenu(isMine: true, inHighlight: true))
        // 「…」を開けば止められる（音が無くても中身が空にならない）
        let items = StoryPlayback.menuItems(isMine: true, isVideo: false, hasCaption: true, hasOwner: true,
                                            inHighlight: true)
        XCTAssertEqual(items, [.pause, .hideCaption])
        // ハイライト以外の自分の投稿は足元の「…」と2つ並べない（今まで通り）
        XCTAssertFalse(StoryPlayback.showsTopMenu(isMine: true, inHighlight: false))
    }

    // MARK: - 38・42 自分の輪の「＋」

    /// 2026-10-22 判断で決まりを替えた（板 StoryRings「いつもの並び」の「あなた」にも「＋」）:
    /// ストーリーがあるときも「＋」を出す。ただし**輪を開くボタンと「＋」のボタンは別**
    /// （10-16 に外した理由＝輪全体が1つの的で、開くつもりで投稿画面が開いた、を起こさない）
    func testOwnRingHasSeparatePlusWhenThereIsAStory() throws {
        let row = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoriesRow.swift")
        let mine = slice(row, from: "private func mineRing(", to: "private var myFace")
        let hasStory = slice(mine, from: "if let mine {", to: "} else {")
        assertInOrder(["Button {", "open(mine)", "} label: {", "ringItem(story: mine",
                       ".overlay(alignment: .topLeading) {", "Button {", "showComposer = true", "} label: {",
                       "plusBadge"], in: hasStory, "輪と「＋」のボタン")
        let ringLabel = slice(hasStory, from: "} label: {", to: ".overlay(alignment: .topLeading)")
        XCTAssertFalse(ringLabel.contains("plusBadge"), "「＋」が輪を開くボタンの中にある（同じ的になる）")
        // 無いときは今まで通り「＋」で投稿の入口
        let noStory = slice(row, from: "private func mineRing(", to: "private var myFace")
            .components(separatedBy: "} else {").dropFirst().joined()
        assertInOrder(["showComposer = true", "StoryRing(count: 1, unseen: false) { myFace }", "plusBadge",
                       ".frame(width: StoryRingMetrics.size)", "L(\"ストーリーを投稿\""], in: noStory, "自分の入口")
    }

    /// 「＋」の見た目は 22 のまま、押せるのは輪と名前の全体（44pt 以上）
    func testOwnPlusTapTargetIsAtLeast44() throws {
        XCTAssertEqual(StoryRingMetrics.plusSize, 22)
        XCTAssertGreaterThanOrEqual(StoryRingMetrics.size, WebTheme.minTapTarget)
        let row = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoriesRow.swift")
        XCTAssertFalse(row.contains(".frame(width: 30, height: 30)"), "「＋」だけの 30pt の的が残っている")
    }

    // MARK: - 39 輪の切れ目

    func testRingSegmentGapIsFourPointsWithButtCaps() throws {
        let ring = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryRing.swift")
        XCTAssertTrue(ring.contains("lineCap: .butt"), "線の端を丸めると切れ目が潰れる")
        let body = slice(ring, from: "var body: some View", to: "static func style(")
        XCTAssertFalse(body.contains("lineCap: .round"))
        XCTAssertEqual(StoryRingMetrics.strokeCircumference, 2 * Double.pi * 31, accuracy: 0.0001)
        let segments = StoryPlayback.ringSegments(count: 3)
        let gapPoints = (segments[1].start - segments[0].end) * StoryRingMetrics.strokeCircumference
        XCTAssertEqual(gapPoints, Double(StoryRingMetrics.segmentGap), accuracy: 0.05, "板の切れ目は約 4pt")
    }

    // MARK: - 40 人の輪の読み上げ

    func testRingAccessibilityLabel() throws {
        XCTAssertEqual(StoriesRow.ringLabel(name: "haru_t", count: 3, unseen: true),
                       L("haru_t のストーリー3本（まだ見ていない）", "haru_t's story, 3 items (not seen yet)"))
        XCTAssertEqual(StoriesRow.ringLabel(name: "nagi", count: 1, unseen: false),
                       L("nagi のストーリー1本（見た）", "nagi's story, 1 item (seen)"))
        let row = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoriesRow.swift")
        let others = slice(row, from: "ForEach(ordered.others)", to: ".padding(.horizontal, 16)")
        assertInOrder(["ringItem(story: story", ".accessibilityLabel(Self.ringLabel(name: story.authorName",
                       "unseen: unseen))"], in: others, "人の輪の読み上げ")
    }

    // MARK: - 41 読み込み中は輪の列を出さない

    func testRingsHideWhileFirstLoading() throws {
        XCTAssertFalse(StoriesRow.showsRings(settled: false, hasRings: false, uploading: false),
                       "読み込み中に輪の列が出る")
        XCTAssertTrue(StoriesRow.showsRings(settled: false, hasRings: true, uploading: false),
                      "持っている輪を読み直しのたびに消す（ちらつく）")
        XCTAssertTrue(StoriesRow.showsRings(settled: false, hasRings: false, uploading: true))
        XCTAssertTrue(StoriesRow.showsRings(settled: true, hasRings: false, uploading: false))
        let row = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoriesRow.swift")
        // 2026-11-18（案 B2）: 写真の投稿を裏で送っている間も、自分の輪を出す
        XCTAssertTrue(row.contains("Self.showsRings(settled: model.settled, hasRings: !model.stories.isEmpty,\n                                uploading: uploads.isBusy || posts.isBusy)"))
        // 取れなかった回も「終わった」にする（圏外で投稿の入口が出なくならない）
        let load = slice(row, from: "func load(environment:", to: "let fetched = try? await")
        XCTAssertTrue(load.contains("defer { settled = true }"))
    }

    /// 🔴 1.1.5: 読み込み中は入れ物（`Group`）の中身が空で `.task` が走らず、ホームの輪の列がいつまでも
    /// 出なかった。**出さない間も中身を置き、`.task` はその入れ物に付いている**
    func testRowLoadsEvenWhileRingsAreHidden() throws {
        let row = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoriesRow.swift")
        let body = slice(row, from: "var body: some View {", to: ".fullScreenCover(item: $opened")
        XCTAssertFalse(body.contains("        Group {\n"), "中身が空になりうる Group に .task を付けている")
        assertInOrder(["VStack(spacing: 0) {",
                       "Self.showsRings(settled: model.settled",
                       "} else {", "Self.loadingAnchor",
                       ".task(id: \"\\(auth.userId ?? \"-\")#\\(reloadToken)\")"],
                      in: body, "読み込み中も .task が走る形")
        XCTAssertTrue(row.contains("Color.clear.frame(height: 0).accessibilityHidden(true)"))
    }

    /// 同じ形の2か所: 旅の「電波なしで使えるようにする」の札（Pro かどうか読む前は中身が空だった）と、
    /// プロフィールのハイライト（読み終わる前は中身が空）。どちらも見えない1枚を置いて `.task` を走らせる
    func testOtherLoadersKeepAnAnchor() throws {
        // 2026-11-16（A6・確かめ役の指摘）: 電波なしの札は上と下の2か所に置き、出さない側は並びに置かない
        // （高さ 0 の札で縦の間隔が余分に空いた）。**Pro かどうかを読む `.task` は日程の画面が持つ**ので、
        // 札を置かない間（読み込み中の `.hidden` を含む）も読みが走る
        let detail = try AppSources.code("Sources/JourneyPhoto/Features/Trips/TripPlanDetailView.swift")
        XCTAssertTrue(detail.contains(".task { offlinePro = (try? await environment.profiles.myProfile())?.isPro }"),
                      "Pro かどうかを読む .task が、札を置かない間も走る場所に無い")
        let card = try AppSources.code("Sources/JourneyPhoto/Features/Trips/OfflineTripCard.swift")
        let cardBody = slice(card, from: "var body: some View {", to: ".fullScreenCover(isPresented: $showPaywall)")
        XCTAssertFalse(cardBody.contains("myProfile()"), "札が自分で読むと、置かない間は読みが走らない")
        XCTAssertFalse(cardBody.contains("EmptyView()"), "中身が EmptyView だけになる")
        let highlights = try AppSources.code("Sources/JourneyPhoto/Features/Profile/HighlightsRow.swift")
        let hBody = slice(highlights, from: "var body: some View {", to: ".sheet(isPresented: $showEditor")
        assertInOrder(["if ProfileSections.showsHighlights(", "} else {", "StoriesRow.loadingAnchor",
                       ".task(id: \"\\(userId)#\\(revision.value)\") { await load() }"], in: hBody, "ハイライトの読み込み")
    }
}
