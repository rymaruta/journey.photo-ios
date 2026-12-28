import XCTest
@testable import JourneyPhoto

/// ホームの整理（#417・2026-10-30 owner 採用の①〜⑨・板 Main の先頭の注記）。
///
/// 画面は Linux では描けないので、**値は数で**見張る。
/// 2026-12-17 判断（札 #961・#816）: 部品の作り（色・並び・呼び出しの順）を元のファイルの文字で照らす試験は、実装を直すたびに壊れるので消した。見た目は UI テストと画面写真が見る。⑨の判定と既読は振る舞いで確かめる
final class HomeTidyTests: XCTestCase {

    private func photo(_ id: String, owner: String?, at date: String?, published: Bool? = nil) throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x/\(id).jpg\""]
        if let date { fields.append("\"createdAt\":\"\(date)\"") }
        if let owner { fields.append("\"userId\":\"\(owner)\"") }
        if let published { fields.append("\"published\":\(published)") }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    // MARK: - ① すれちがいの束の札は低い帯

    /// 板: 高さ 76・内側 12/4・間 12・束の絵 44×54（前の1枚の高さ 50）
    func testPassBandMeasures() {
        XCTAssertEqual(PassHomeCard.height, 76)
        XCTAssertEqual(PassHomeCard.leadingInset, 12)
        XCTAssertEqual(PassHomeCard.trailingInset, 4)
        XCTAssertEqual(PassHomeCard.gap, 12)
        XCTAssertEqual(PassMiniStack.bandSize, CGSize(width: 44, height: 54))
        XCTAssertEqual(PassMiniStack.bandScale * PassCardStyle.stackSize.height, 50, accuracy: 0.001,
                       "帯の絵の前の1枚が板の 50 にならない")
    }

    func testPassBandCountWords() {
        let today = PassHomeCard.countParts(count: 7, isToday: true)
        XCTAssertEqual(today.prefix + "7" + today.suffix, L("今日7枚", "7 today"))
        let other = PassHomeCard.countParts(count: 3, isToday: false)
        XCTAssertEqual(other.prefix + "3" + other.suffix, L("3枚", "3 cards"))
    }

    // MARK: - ③ 上段の札の背 116

    func testTopCardsAreOneLineEach() throws {
        XCTAssertEqual(HomeTopCardView.cardHeight, 116)
        XCTAssertEqual(HomeTopCardView.lineLimit, 1, "札の字が2行に戻ると並びの背が 156 に伸びる")
    }

    /// 出典は1行（地域　作者とライセンス）。改行で2行にしない（`TopCardCredit`・2026-11-14 判断）
    func testSpotDetailIsOneLine() {
        let photo = SpotImage(url: URL(string: "https://example.com/a.jpg")!, author: "A", license: "CC BY-SA 4.0",
                              pageUrl: nil)
        let credit = TopCardCredit(region: "岡山", prefecture: "岡山", photo: photo)
        XCTAssertEqual(credit.spoken, "岡山\u{2002}" + L("写真: A", "Photo: A") + " / CC BY-SA 4.0")
        XCTAssertTrue(credit.wholeLines.allSatisfy { !$0.contains("\n") })
        XCTAssertEqual(TopCardCredit(photo: photo).spoken, photo.credit)
    }

    /// 今週のお題（#537 案2・前は今日のテーマ）: 「参加する」は題の右（見た目 36・当たり 44）・説明は1行・背は隣の札と同じ 116
    func testThemeJoinSitsRightOfTheTitle() throws {
        XCTAssertEqual(JPOutlineSize.inline.height, 36)
        XCTAssertEqual(JPOutlineSize.inline.height + JPOutlineSize.inline.tapSlack * 2, WebTheme.minTapTarget)
        XCTAssertEqual(WeeklyThemeCard.joinInset, 14)
    }

    // MARK: - ④ 季節の段は1本の並びの中・写真のはじめの3段の後ろ（札 #595 で「おすすめ」の札は無くなった）

    /// 段の前は写真の3段（大 → 2枚 → 大）。2枚の段の途中で切らず、後ろの写真も大きい段から始まる
    func testSeasonShelfSplitsBetweenRows() throws {
        func groups(_ sizes: [(Int, Int)]) throws -> [PhotoGroups.Group] {
            PhotoGroups.group(try sizes.enumerated().map { i, size in
                let json = #"{"id":"p\#(i)","src":"https://x/\#(i).jpg","width":\#(size.0),"height":\#(size.1)}"#
                return try JSONDecoder.api.decode(Photo.self, from: Data(json.utf8))
            })
        }
        let wide = (1500, 1000), tall = (750, 1000)
        // 横長ばかり: 1 + 2 + 1
        let flat = HomeFeed.splitForSeasonShelf(try groups(Array(repeating: wide, count: 8)))
        XCTAssertEqual(flat.lead.map(\.id), ["p0", "p1", "p2", "p3"])
        XCTAssertEqual(flat.rest.map(\.id), ["p4", "p5", "p6", "p7"])
        // 縦長ばかり: 2 + 2 + 2
        XCTAssertEqual(HomeFeed.splitForSeasonShelf(try groups(Array(repeating: tall, count: 8))).lead.count, 6)
        // 割ったあとの前半は、割らずに組んだときの頭の3段と同じ
        let mixed = try groups([tall, wide, wide, tall, tall, wide, wide, wide, tall])
        let split = HomeFeed.splitForSeasonShelf(mixed)
        XCTAssertEqual(EditorialLayout.homeRows(split.lead.map(\.cover)),
                       Array(EditorialLayout.homeRows(mixed.map(\.cover)).prefix(3)))
        XCTAssertEqual((split.lead + split.rest).map(\.id), mixed.map(\.id))
        // 3段に満たなければ全部が前（段は一覧の最後）
        let short = HomeFeed.splitForSeasonShelf(Array(mixed.prefix(3)))
        XCTAssertEqual(short.lead.count, 3)
        XCTAssertTrue(short.rest.isEmpty)
        XCTAssertTrue(HomeFeed.splitForSeasonShelf([]).lead.isEmpty)
    }

    func testSeasonShelfMovedIntoTheFeed() throws {
        XCTAssertEqual(GalleryView.seasonShelfTopTrim, -8)
        XCTAssertEqual(GalleryView.seasonShelfBottomTrim, -12)
    }

    // MARK: - ⑥ 「行きたい」は行の中の小ボタン

    func testWishIsAnInlineButton() throws {
        XCTAssertEqual(HomeSpotShelfView.wishHeight, 36)
        XCTAssertEqual(HomeSpotShelfView.wishHeight + JPOutlineSize.inline.tapSlack * 2, WebTheme.minTapTarget)
        XCTAssertEqual(HomeSpotShelfView.wishInset, 14)
    }

    // MARK: - ⑧⑨ 札 #595: 切り替え（留まる札の行・「フォロー中」の点）はやめて1本の並び

    /// 🔴 振る舞い: 覚えが無い → 全部が新しい（上に出す）。出したら覚える。**見ている間は基準を替えない**
    /// （上の段が消えて下がずれない）。引き下げ（基準の読み直し）で、出した分は上から外れ、届いた新しい分だけが上に出る。
    /// 人ごとに分かれる・戻さない・退会で消える
    func testFollowingSectionLifecycle() throws {
        let suite = "HomeTidyTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = FollowingSeenStore(defaults: defaults)
        var baseline = FollowingBaseline()
        var photos = [try photo("old", owner: "f", at: "2026-10-01T00:00:00Z")]

        /// 画面と同じ順: 基準で上の段を作る → 出したら、いちばん新しい投稿日を覚える（基準は替えない）
        func render() -> [String] {
            let shown = HomeFeed.followingFresh(photos, viewerId: "me", followingIds: ["f"], seen: baseline.seen)
            // 画面（`GalleryView.markFollowingShown`）と同じく、上に出した写真のいちばん新しい投稿日
            if let newest = shown.compactMap(\.createdAt).max() {
                store.mark(newest, for: "me")
            }
            return shown.map(\.id)
        }

        baseline.capture(viewer: "me", store: store)
        XCTAssertEqual(render(), ["old"], "覚えが無いのに上に出さない")
        XCTAssertEqual(store.seen(for: "me"), "2026-10-01T00:00:00Z")
        XCTAssertEqual(render(), ["old"], "見ている間に上の段が消えた（基準を替えた）")
        baseline.capture(viewer: "me", store: store)   // 引き下げ
        XCTAssertEqual(render(), [], "一度上に出した写真を、引き下げのあともまた上に出した")
        photos.append(try photo("new", owner: "f", at: "2026-10-30T00:00:00Z"))
        XCTAssertEqual(render(), ["new"], "フォロー中の人の新しい写真が上に出ない")
        // 別の人には前の人の覚えを使わない
        baseline.capture(viewer: "other", store: store)
        XCTAssertEqual(baseline.viewer, "other")
        XCTAssertNil(baseline.seen)
        // 古い値で戻さない
        store.mark("2026-01-01T00:00:00Z", for: "me")
        XCTAssertEqual(store.seen(for: "me"), "2026-10-30T00:00:00Z")
        store.removeData(for: "me")
        XCTAssertNil(store.seen(for: "me"))
    }

    /// 🔴 札 #967: 詳細から戻ると `.task` が走り直す。同じ人のまま基準を読み直すと、上に出して進んだ覚えで帯が空になった。
    /// 同じ人なら読み直さず（帯は残る）、人が替わったときと引き下げだけが読み直す
    func testFollowingStripSurvivesTaskRerunForSameViewer() throws {
        let suite = "HomeTidyTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = FollowingSeenStore(defaults: defaults)
        var baseline = FollowingBaseline()
        let photos = [try photo("a", owner: "f", at: "2026-10-01T00:00:00Z"),
                      try photo("b", owner: "f", at: "2026-10-02T00:00:00Z"),
                      try photo("c", owner: "g", at: "2026-10-03T00:00:00Z")]

        func strip() -> [String] {
            let shown = HomeFeed.followingFresh(photos, viewerId: "me", followingIds: ["f", "g"], seen: baseline.seen)
            if let newest = shown.compactMap(\.createdAt).max() { store.mark(newest, for: "me") }   // 画面が出した端から覚える
            return shown.map(\.id)
        }

        baseline.captureIfViewerChanged(viewer: "me", store: store)
        XCTAssertEqual(strip().count, 3, "最初は3件出る")
        // 詳細から戻って `.task` が走り直した回（同じ人）
        baseline.captureIfViewerChanged(viewer: "me", store: store)
        XCTAssertEqual(strip().count, 3, "戻ると帯が3件から0件になった")
        // 引き下げは読み直す（出した分は上から外れる）
        baseline.capture(viewer: "me", store: store)
        XCTAssertEqual(strip(), [])
        // 人が替わったら読み直す
        baseline.captureIfViewerChanged(viewer: "other", store: store)
        XCTAssertEqual(baseline.viewer, "other")
        XCTAssertNil(baseline.seen)
    }
}
