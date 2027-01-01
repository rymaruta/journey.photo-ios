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
        let twelve = ProfilePopular(closed + (try photos(12, liked: 5)))
        XCTAssertEqual(twelve.photos.map(\.id), ["p4", "p3", "p2", "p1", "p0"])
        XCTAssertFalse(twelve.isEnough, "公開でない写真を足して 13枚と数えている")
    }

    /// ピン留めで一覧の頭が変わっても、並びは同じ
    func testPinsDoNotChangeTheOrder() throws {
        let all = try photos(10, liked: 4)
        XCTAssertEqual(ProfilePopular(PhotoPinning.pinnedFirst(all, pinned: ["p9", "p0"])), ProfilePopular(all))
    }

    /// 公開の写真が13枚以上（12枚までなら「投稿」とほとんど同じ並びになる）、いいねの付いた写真が3枚以上
    func testTabNeedsThirteenPublicAndThreeLiked() throws {
        XCTAssertTrue(ProfilePopular(try photos(13, liked: 3)).isEnough)
        XCTAssertFalse(ProfilePopular(try photos(12, liked: 12)).isEnough)
        XCTAssertFalse(ProfilePopular(try photos(20, liked: 2)).isEnough)
        XCTAssertFalse(ProfilePopular([]).isEnough, "読み込む前から札が出る")
    }

    /// 開いている間にいいねが減っても札は残り、離れたら消える。写真が無くなったら開いていても消えて「投稿」へ
    func testOpenTabDoesNotVanish() throws {
        let fewer = ProfilePopular(try photos(13, liked: 2))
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

    /// 🔴 どの写真も切らず、重ならず、画面に収まる。1枚目がいちばん大きい。右の2枚は1枚目と上下の端がそろう
    func testNothingIsCroppedAndTheFirstIsTheLargest() {
        let shapes = [0.2, 0.5625, 0.75, 1, 1.5, 1.78, 3, 5]
        for width in [CGFloat(375), 440] {
            for first in shapes {
                for second in shapes {
                    for third in shapes {
                        let ratios = [first, second, third, 0.75, 1.5, 0.75, 1, 5, 0.2]
                        let frames = PopularGridLayout.frames(ratios: ratios, width: width)
                        XCTAssertEqual(frames.count, ratios.count)
                        for (index, frame) in frames.enumerated() {
                            XCTAssertEqual(Double(frame.width / frame.height), ratios[index], accuracy: 0.001, "\(index)枚目が切れている")
                            XCTAssertGreaterThanOrEqual(min(frame.width, frame.height), WebTheme.minTapTarget, "\(index)枚目 \(ratios)")
                            XCTAssertTrue(frame.minX >= 0 && frame.maxX <= width + 0.01, "\(index)枚目が画面の外に出る")
                            for other in frames[(index + 1)...] {
                                XCTAssertFalse(frame.insetBy(dx: 0.01, dy: 0.01).intersects(other), "マスが重なる \(ratios)")
                            }
                        }
                        if frames[1].minX > 0, frames[1].minY == 0 {
                            XCTAssertEqual(frames[2].maxY, frames[0].maxY, accuracy: 0.01, "右の2枚の下端がそろわない")
                            XCTAssertEqual(frames[2].maxX, width, accuracy: 0.01)
                            for frame in frames[1...2] {
                                XCTAssertGreaterThan(frames[0].width * frames[0].height, frame.width * frame.height)
                            }
                        }
                    }
                }
            }
        }
    }

    /// 同じ形の写真なら、1枚目は縦横とも2倍（2026-12-31 owner の決めた形）。3枚に足りない回も並ぶ
    func testFirstPhotoIsTwiceAsLarge() {
        for ratio in [0.75, 1, 1.5] {
            let frames = PopularGridLayout.frames(ratios: Array(repeating: ratio, count: 12), width: 390)
            XCTAssertEqual(frames[0].width / frames[1].width, 2, accuracy: 0.05)
            XCTAssertEqual(frames[1].minY, 0)
        }
        for count in 0...2 {
            XCTAssertEqual(PopularGridLayout.frames(ratios: Array(repeating: 0.75, count: count), width: 390).count, count)
        }
        XCTAssertEqual(PopularGridLayout.frames(ratios: [1, 1, 1], width: 0), [.zero, .zero, .zero])
    }

    /// 大きい絵で読むのは、1枚目と、段の幅いっぱい近くまで広がる横長
    func testWidePhotosUseTheLargeImage() throws {
        let sizes = [(1500, 2000), (1500, 2000), (4000, 1000), (1500, 1000)]
        let all = try sizes.enumerated().map { try photo("p\($0)", extra: ["width": $1.0, "height": $1.1]) } + [try photo("none")]
        XCTAssertEqual(all.map { ProfilePopularGrid.isLarge($0, in: all) }, [true, false, true, false, false])
    }

    /// 幅 320 の4つの札は、どれも44以上
    func testFourTabsFitTheNarrowestPhone() {
        let mine = ProfileTab.tabs(isMe: true, showsDaily: true, showsPopular: true)
        let column = ProfileTabColumnStyle.columnWidths(count: mine.count, available: 320, narrowest: 0)[0]
        XCTAssertGreaterThanOrEqual(column, WebTheme.minTapTarget)
    }
}
