import XCTest
@testable import JourneyPhoto

/// ストーリーとそこから作った写真の関係（2026-11-11 判断・`StoryPhotoLink`）。
/// 消すときの約束（画像の置き去り・退会）はサーバーの `storyKeptMedia.test.ts` が縛る。ここは画面の側
final class StoryPhotoLinkTests: XCTestCase {

    private func story(_ extra: String) throws -> Story {
        try JSONDecoder.api.decode(Story.self, from: Data("""
        {"id":"s1","src":"https://example.com/a.jpg"\(extra)}
        """.utf8))
    }

    private func photo(_ extra: String) throws -> Photo {
        try JSONDecoder.api.decode(Photo.self, from: Data("""
        {"id":"p1","src":"https://example.com/p.jpg"\(extra)}
        """.utf8))
    }

    /// 写真にしたときの写真の id（`keptAs`）を読む。空は無いのと同じ
    func testStoryReadsKeptAs() throws {
        XCTAssertEqual(try story(#","keptAs":"p9""#).keptAs, "p9")
        XCTAssertNil(try story("").keptAs)
        XCTAssertNil(try story(#","keptAs":"""#).keptAs)
        // 形が崩れていても一覧ごと落とさない
        XCTAssertNil(try story(#","keptAs":3"#).keptAs)
    }

    /// 写真の元のストーリー（共有の `keptFrom`・写しの `fromStory`）
    func testPhotoReadsSourceStory() throws {
        XCTAssertEqual(try photo(#","keptFrom":"s1""#).sourceStoryId, "s1")
        XCTAssertEqual(try photo(#","fromStory":"s2""#).sourceStoryId, "s2")
        XCTAssertNil(try photo("").sourceStoryId)
    }

    /// 自分用に残すストーリーも写真にできる。動画・写真にしたあとは出さない。
    /// **サーバーが断る1本（親しい友達だけ・写真の紹介）も出さない**（2026-12-21。前は押すと断りの文が出た）
    func testCanKeep() throws {
        XCTAssertTrue(StoryPhotoLink.canKeep(try story(""), keptPhotoId: nil))
        XCTAssertFalse(StoryPhotoLink.canKeep(try story(#","mediaType":"video""#), keptPhotoId: nil))
        XCTAssertFalse(StoryPhotoLink.canKeep(try story(""), keptPhotoId: "p1"))
        XCTAssertTrue(StoryPhotoLink.canKeep(try story(""), keptPhotoId: ""), "空の id は残していないのと同じ")
        XCTAssertFalse(StoryPhotoLink.canKeep(try story(#","audience":"closeFriends""#), keptPhotoId: nil),
                       "親しい友達だけの1本はサーバーが 400 で断る")
        XCTAssertTrue(StoryPhotoLink.canKeep(try story(#","audience":"everyone""#), keptPhotoId: nil))
        XCTAssertFalse(StoryPhotoLink.canKeep(try story(#","sharedPhotoId":"p7""#), keptPhotoId: nil),
                       "写真を紹介した1本はサーバーが 409 で断る")
    }

    /// 見せる範囲はサーバー（`storyAudienceOf`）と同じ読み方: 無い・"everyone" だけが全員向け、
    /// 空・知らない値・文字でない値は狭い側（親しい友達）
    func testStoryReadsAudienceTheServerWay() throws {
        XCTAssertFalse(try story("").isCloseFriendsOnly)
        XCTAssertFalse(try story(#","audience":null"#).isCloseFriendsOnly)
        XCTAssertFalse(try story(#","audience":"everyone""#).isCloseFriendsOnly)
        XCTAssertTrue(try story(#","audience":"closeFriends""#).isCloseFriendsOnly)
        XCTAssertTrue(try story(#","audience":"""#).isCloseFriendsOnly)
        XCTAssertTrue(try story(#","audience":"later""#).isCloseFriendsOnly)
        XCTAssertTrue(try story(#","audience":3"#).isCloseFriendsOnly, "形が崩れていても一覧ごと落とさず、狭い側に読む")
    }

    // MARK: 投稿として残す（2026-12-21・最高の案 43b）

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static func iso(_ offset: TimeInterval) -> String {
        ISO8601DateFormatter().string(from: now.addingTimeInterval(offset))
    }

    /// ボタンは自分の、残せる、まだ消えていない1本だけ。ハイライトの中・人の1本には出さない
    func testOffersPostOnlyOnOwnLiveKeepableStory() throws {
        let live = try story(#","expiresAt":"\#(Self.iso(3600))""#)
        func offers(_ s: Story, mine: Bool = true, highlight: Bool = false, kept: String? = nil) -> Bool {
            StoryPhotoLink.offersPost(s, isMine: mine, inHighlight: highlight, keptPhotoId: kept, now: Self.now)
        }
        XCTAssertTrue(offers(live))
        XCTAssertFalse(offers(live, mine: false), "人のストーリーに出している")
        XCTAssertFalse(offers(live, highlight: true), "ハイライトの中に出している")
        XCTAssertFalse(offers(live, kept: "p1"), "もう残した1本に出している（「写真にしました ›」の札が出る）")
        XCTAssertFalse(offers(try story(#","mediaType":"video","expiresAt":"\#(Self.iso(3600))""#)), "動画に出している")
        XCTAssertFalse(offers(try story(#","expiresAt":"\#(Self.iso(-1))""#)), "消えた1本に出している（サーバーが 404）")
        XCTAssertTrue(offers(try story("")), "期限が分からない1本は出す（押せばサーバーが確かめる）")
    }

    /// 投稿の画面の言葉。公開を選んでいる間だけ「投稿する」。ふだんの編集は今までどおり
    func testEditorWording() {
        XCTAssertEqual(StoryPhotoLink.editorTitle(posting: true), "投稿として残す")
        XCTAssertEqual(StoryPhotoLink.editorTitle(posting: false), "写真を編集")
        XCTAssertEqual(StoryPhotoLink.editorSaveTitle(posting: true, published: true), "投稿する")
        XCTAssertEqual(StoryPhotoLink.editorSaveTitle(posting: true, published: false), Labels.Common.save)
        XCTAssertEqual(StoryPhotoLink.editorSaveTitle(posting: false, published: true), Labels.Common.save)
        XCTAssertFalse(StoryPhotoLink.postButtonTitle.contains("ギャラリー"))
    }

    /// 作った直後の写真の読み直しは、決まった回数で必ず終わる（合わせて数秒）
    func testKeptPhotoRetryIsBounded() {
        let total = StoryPhotoLink.keptPhotoRetryDelays.reduce(Duration.zero, +)
        XCTAssertLessThanOrEqual(total, .seconds(3))
        XCTAssertFalse(StoryPhotoLink.keptPhotoRetryDelays.isEmpty, "作った直後は一覧に載っていないことがある")
    }

    /// 消す確認: 写真のいいね・コメントがあれば数を添える。無ければ添えない
    func testStoryDeleteMessageCounts() {
        let none = StoryPhotoLink.storyDeleteMessage(likes: nil, comments: nil)
        XCTAssertFalse(none.contains("消えます"), none)
        XCTAssertTrue(StoryPhotoLink.storyDeleteMessage(likes: 3, comments: 2).contains("いいね 3、コメント 2 も消えます"))
        XCTAssertTrue(StoryPhotoLink.storyDeleteMessage(likes: 0, comments: 1).contains("コメント 1 も消えます"))
    }

    /// 「捨てる」を使わない（owner の好み・`NoDiscardWordingTests`）
    func testNoDiscardWording() {
        let all = [StoryPhotoLink.madeIntoPhoto, StoryPhotoLink.madeFromStory,
                   StoryPhotoLink.deleteWithPhoto, StoryPhotoLink.deleteStoryOnly,
                   StoryPhotoLink.deleteWithStory, StoryPhotoLink.deletePhotoOnly,
                   StoryPhotoLink.photoDeleteMessage,
                   StoryPhotoLink.storyDeleteMessage(likes: 4, comments: 5)]
        for text in all { XCTAssertFalse(text.contains("捨"), text) }
    }

    /// 元のストーリーを探す: 写真が元の id を持っていればそれ、無ければストーリーの `keptAs` で
    func testSourceLookup() throws {
        let a = try story(#","keptAs":"p1""#)
        let other = try JSONDecoder.api.decode(Story.self, from: Data(#"{"id":"s2","src":"x"}"#.utf8))
        XCTAssertEqual(StoryPhotoLink.source(of: "p1", sourceStoryId: nil, in: [other, a])?.id, "s1")
        XCTAssertEqual(StoryPhotoLink.source(of: "p9", sourceStoryId: "s2", in: [other, a])?.id, "s2")
        XCTAssertNil(StoryPhotoLink.source(of: "p9", sourceStoryId: "gone", in: [other, a]))
    }

    /// 画面のつなぎ（Linux では描けないのでソースを見る）: 写真にした1本は2つの選び方、
    /// 「写真も一緒に消す」は写真の口に withStory（true）で頼む
    func testViewerWiring() throws {
        let viewer = try AppSources.text("Sources/JourneyPhoto/Features/Stories/StoryViewerView.swift")
        XCTAssertTrue(viewer.contains("confirmButton(StoryPhotoLink.deleteWithPhoto, color: Self.storyDanger"))
        XCTAssertTrue(viewer.contains("confirmButton(StoryPhotoLink.deleteStoryOnly, color: .white"))
        XCTAssertTrue(viewer.contains("try await environment.photos.delete(photoId: withPhoto, withStory: true)"))
        XCTAssertTrue(viewer.contains("Text(StoryPhotoLink.madeIntoPhoto)"))
        let detail = try AppSources.text("Sources/JourneyPhoto/Features/PhotoDetail/PhotoDetailView.swift")
        XCTAssertTrue(detail.contains("Button(StoryPhotoLink.deleteWithStory, role: .destructive) { Task { await deletePhoto(withStory: true) } }"))
        XCTAssertTrue(detail.contains("Button(StoryPhotoLink.deletePhotoOnly) { Task { await deletePhoto(withStory: false) } }"))
        // 「写真も一緒に消す」: 写真が 404 でもストーリーの口でも消す・消した写真を一覧から落とす・詳細も閉じる
        XCTAssertTrue(viewer.contains("try await environment.stories.delete(id: story.id)\n                } catch where SocialService.isNotFound(error) {"),
                      "写真がもう無い（404）ときにストーリーを残す")
        XCTAssertTrue(viewer.contains("await hidden.hideGone(withPhoto, for: owner, environment: environment, deleted: true)"),
                      "消した写真が公開一覧・控えに残る")
        XCTAssertTrue(viewer.contains("onPhotoDeleted?(withPhoto)"))
        // **写真を消せた直後に一覧から落とす**——ストーリーの口より前（ストーリーの口が転んでも写真を残さない）
        let photoDelete = try XCTUnwrap(viewer.range(of: "try await environment.photos.delete(photoId: withPhoto, withStory: true)"))
        let hide = try XCTUnwrap(viewer.range(of: "await hidden.hideGone(withPhoto, for: owner, environment: environment, deleted: true)"))
        let storyDelete = try XCTUnwrap(viewer.range(of: "try await environment.stories.delete(id: story.id)\n                } catch where SocialService.isNotFound(error) {"))
        XCTAssertLessThan(photoDelete.lowerBound, hide.lowerBound)
        XCTAssertLessThan(hide.lowerBound, storyDelete.lowerBound, "ストーリーの口が転ぶと、消えた写真が一覧に残る")
        XCTAssertTrue(detail.contains("onPhotoDeleted: { photoId in"))
        // 元のストーリーは、元の id を持つ写真のときだけ読む（開くたびに一覧2つを読まない）
        XCTAssertTrue(detail.contains("guard isMine, auth.userId != nil, photo.sourceStoryId != nil else { sourceStory = nil; return }"),
                      "自分の写真を開くたびにストーリーの一覧を読んでいる")
        let service = try AppSources.text("Sources/JourneyPhoto/Services/PhotoService.swift")
        XCTAssertTrue(service.contains(#"query: withStory.map { ["withStory": $0 ? "1" : "0"] } ?? [:]"#))
    }
}
