import XCTest
@testable import JourneyPhoto

/// プロフィールの札「人気」（`ProfilePopular`・2026-12-31 owner）
final class ProfilePopularTests: XCTestCase {

    private func photo(_ id: String, likes: Int? = 0, day: Int = 1, extra: [String: Any] = [:]) throws -> Photo {
        var row: [String: Any] = ["id": id, "src": "/uploads/\(id).jpg",
                                  "createdAt": String(format: "2026-01-%02dT00:00:00Z", day)]
        row["likes"] = likes
        row.merge(extra) { $1 }
        return try JSONDecoder.api.decode(Photo.self, from: JSONSerialization.data(withJSONObject: row))
    }

    /// `liked` 枚にいいねが付いた `count` 枚（番号の大きいほど多い）
    private func photos(_ count: Int, liked: Int) throws -> [Photo] {
        try (0..<count).map { try photo("p\($0)", likes: $0 < liked ? $0 + 1 : 0, day: $0 + 1) }
    }

    func testMostLikedFirstAndNewerFirstOnTies() throws {
        let popular = ProfilePopular([try photo("old", likes: 3, day: 1), try photo("none", likes: nil, day: 9),
                                      try photo("top", likes: 8, day: 2), try photo("new", likes: 3, day: 5),
                                      try photo("zero", day: 8)])
        XCTAssertEqual(popular.photos.map(\.id), ["top", "new", "old"], "いいねの無い写真を人気に入れている、または順が違う")
    }

    func testStopsAtTwelve() throws {
        let popular = ProfilePopular(try photos(20, liked: 15))
        XCTAssertEqual(popular.photos.map(\.id), (3...14).reversed().map { "p\($0)" })
    }

    /// 誰でも見られる写真だけ。非公開、運営が非公開にした写真、見せる相手を絞った写真は、並びにも枚数にも入れない
    func testOnlyPublicPhotosCount() throws {
        let closed = [try photo("private", likes: 90, extra: ["published": false]),
                      try photo("operator", likes: 80, extra: ["published": false, "hiddenByAdmin": true]),
                      try photo("followers", likes: 70, extra: ["audience": "followers"]),
                      try photo("close", likes: 60, extra: ["audience": "closeFriends"])]
        let eight = ProfilePopular(closed + (try photos(8, liked: 5)))
        XCTAssertEqual(eight.photos.map(\.id), ["p4", "p3", "p2", "p1", "p0"])
        XCTAssertFalse(eight.isEnough, "公開でない写真を足して 9枚と数えている")
    }

    /// ピン留めで一覧の頭が変わっても、並びは同じ
    func testPinsDoNotChangeTheOrder() throws {
        let all = try photos(10, liked: 4)
        XCTAssertEqual(ProfilePopular(PhotoPinning.pinnedFirst(all, pinned: ["p9", "p0"])), ProfilePopular(all))
    }

    func testTabNeedsNinePublicAndThreeLiked() throws {
        XCTAssertTrue(ProfilePopular(try photos(9, liked: 3)).isEnough)
        XCTAssertFalse(ProfilePopular(try photos(8, liked: 3)).isEnough)
        XCTAssertFalse(ProfilePopular(try photos(9, liked: 2)).isEnough)
        XCTAssertFalse(ProfilePopular([]).isEnough, "読み込む前から札が出る")
    }

    /// 開いている間にいいねが減っても札は残り、離れたら消える。写真が無くなったら開いていても消えて「投稿」へ
    func testOpenTabDoesNotVanish() throws {
        let fewer = ProfilePopular(try photos(9, liked: 2))
        XCTAssertTrue(fewer.showsTab(open: .popular), "見ている札が消える")
        XCTAssertFalse(fewer.showsTab(open: .posts))

        let gone = ProfilePopular([])
        XCTAssertFalse(gone.showsTab(open: .popular))
        for isMe in [true, false] {
            let kept = ProfileTab.tabs(isMe: isMe, showsPopular: fewer.showsTab(open: .popular))
            XCTAssertNil(ProfileTabPages.landing(from: .popular, in: kept))
            let left = ProfileTab.tabs(isMe: isMe, showsPopular: gone.showsTab(open: .popular))
            XCTAssertEqual(ProfileTabPages.landing(from: .popular, in: left), .posts, "消えた札に残される")
        }
    }

    /// 「投稿」のすぐ右。ほかの札の順は変わらない
    func testTabSitsRightAfterPosts() {
        XCTAssertEqual(ProfileTab.tabs(isMe: true, showsPopular: true), [.posts, .popular, .trips, .wishlist, .favorites])
        XCTAssertEqual(ProfileTab.tabs(isMe: false, showsPopular: true), [.posts, .popular, .map])
        XCTAssertEqual(ProfileTab.popular.label, L("人気", "Popular"))
        XCTAssertEqual(ProfileTab.popular.systemImage, "star")
    }

    /// 描き直しでは並べ直さず、いいねの数が変わった一覧が来たときだけ並べ直す
    func testReordersOnlyWhenTheListChanges() throws {
        let memo = MyPageTabMemo()
        var all = try photos(10, liked: 4)
        for _ in 0..<5 { _ = memo.popular.value(for: all) { ProfilePopular(all) } }
        XCTAssertEqual(memo.popular.computeCount, 1)
        all[0].likes = 50
        XCTAssertEqual(memo.popular.value(for: all) { ProfilePopular(all) }.photos.first?.id, "p0")
        XCTAssertEqual(memo.popular.computeCount, 2)
    }

    /// 幅 320 の5つの札: 1列 64、名前に使える幅は 60。和文は1字が字の大きさと同じ幅なので、
    /// 2行に折った名前（いちばん長い「行きたい」4字）は字の大きさ 15 まで入る。それより大きい字は横に送る並びになる
    func testFiveTabsFitTheNarrowestPhone() {
        let mine = ProfileTab.tabs(isMe: true, showsPopular: true)
        let column = ProfileTabColumnStyle.columnWidths(count: mine.count, available: 320, narrowest: 0)[0]
        let room = column - ProfileTabColumnStyle.labelPadding * 2
        let longest = mine.flatMap { ($0.tabTitleWrapped ?? $0.tabTitle).components(separatedBy: "\n") }.map(\.count).max() ?? 0
        XCTAssertLessThanOrEqual(CGFloat(longest) * 15, room)
        XCTAssertGreaterThanOrEqual(column, WebTheme.minTapTarget)
    }
}
