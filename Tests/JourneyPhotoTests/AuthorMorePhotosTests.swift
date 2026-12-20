import XCTest
@testable import JourneyPhoto

/// 写真の詳細の「〇〇さんの写真」（2026-12-19 板「最高の案」の案1）
final class AuthorMorePhotosTests: XCTestCase {

    private func photo(_ id: String, owner: String? = "u1", uploadedBy: String? = nil, group: String? = nil,
                       location: String? = nil) throws -> Photo {
        let o = owner.map { ",\"userId\":\"\($0)\"" } ?? ""
        let u = uploadedBy.map { ",\"uploadedBy\":\"\($0)\"" } ?? ""
        let g = group.map { ",\"groupId\":\"\($0)\"" } ?? ""
        let l = location.map { ",\"location\":\"\($0)\"" } ?? ""
        return try JSONDecoder.api.decode(Photo.self, from: Data(
            "{\"id\":\"\(id)\",\"src\":\"/uploads/\(id).jpg\"\(o)\(u)\(g)\(l)}".utf8))
    }

    /// 同じ人の写真だけ・開いた1枚は入れない・4枚まで（公開一覧の並びのまま）
    func testSameOwnerOnlyWithoutSelfUpToFour() throws {
        let me = try photo("me")
        let others = try (1...6).map { try photo("p\($0)") }
        let stranger = try photo("x", owner: "u2")
        let shelf = AuthorMorePhotos.shelf(for: me, in: [stranger, others[0], me] + others.dropFirst(), isMine: false)
        XCTAssertEqual(shelf.photos.map(\.id), ["p1", "p2", "p3", "p4"])
        // 数はこの人の公開写真の全部（開いた1枚も含む・他人は数えない）
        XCTAssertEqual(shelf.total, 7)
    }

    /// 持ち主は人のページと同じく `userId ?? uploadedBy` で見る
    func testOwnerFallsBackToUploadedBy() throws {
        let me = try photo("me", owner: nil, uploadedBy: "u9")
        let mine = try photo("a", owner: nil, uploadedBy: "u9")
        let other = try photo("b", owner: nil, uploadedBy: "u8")
        XCTAssertEqual(AuthorMorePhotos.shelf(for: me, in: [me, mine, other], isMine: false).photos.map(\.id), ["a"])
    }

    /// 上の束で送れる写真は、ここに二度並べない（近くの写真と同じ数え方）
    func testSiblingsShownAboveAreLeftOut() throws {
        let me = try photo("me", group: "g1")
        let sibling = try photo("sib", group: "g1")
        let other = try photo("other", group: "g2")
        let shelf = AuthorMorePhotos.shelf(for: me, in: [me, sibling, other], context: [me, sibling], isMine: false)
        XCTAssertEqual(shelf.photos.map(\.id), ["other"])
    }

    /// 自分の写真・持ち主の分からない写真・ほかに1枚も無い人では、節ごと出さない
    func testEmptyCases() throws {
        let me = try photo("me")
        let other = try photo("a")
        XCTAssertEqual(AuthorMorePhotos.shelf(for: me, in: [me, other], isMine: true), .empty)
        XCTAssertEqual(AuthorMorePhotos.shelf(for: try photo("n", owner: nil), in: [other], isMine: false), .empty)
        XCTAssertEqual(AuthorMorePhotos.shelf(for: me, in: [me], isMine: false), .empty)
    }

    /// 開いた1枚が公開一覧に無い回（控えが古い）も、上に出ている1枚を数に入れる
    func testCountIncludesOpenedPhotoMissingFromList() throws {
        let me = try photo("me")
        let shelf = AuthorMorePhotos.shelf(for: me, in: [try photo("a"), try photo("b")], isMine: false)
        XCTAssertEqual(shelf.total, 3)
    }

    /// 下の1行: 県は正式名で読めた分だけ、多い順に2つ。ほかにも撮った所があれば「など」
    func testCaptionNamesTopPrefectures() throws {
        let me = try photo("me", location: "高屋神社, 香川県観音寺市")
        let all = [me,
                   try photo("a", location: "香川県三豊市"),
                   try photo("b", location: "愛媛県松山市"),
                   try photo("c", location: "高知県"),
                   try photo("d", location: "香川県")]
        let shelf = AuthorMorePhotos.shelf(for: me, in: all, isMine: false)
        XCTAssertEqual(shelf.prefectures, ["香川県", "愛媛県", "高知県"])
        XCTAssertEqual(AuthorMorePhotos.caption(shelf), L("香川県、愛媛県などで 5枚", "5 photos in 香川県, 愛媛県 and more"))
    }

    /// 全部が言えた県の中なら「など」を付けない
    func testCaptionWithoutMoreWhenEveryPhotoIsPlaced() throws {
        let me = try photo("me", location: "香川県")
        let shelf = AuthorMorePhotos.shelf(for: me, in: [me, try photo("a", location: "愛媛県")], isMine: false)
        XCTAssertEqual(AuthorMorePhotos.caption(shelf), L("香川県、愛媛県で 2枚", "2 photos in 香川県, 愛媛県"))
    }

    /// 🔴 **言えないことは言わない。** 県の読めない写真（海外・「京都」だけ）があれば「など」を付ける。
    /// 1枚も読めなければ枚数だけ。「京都」だけでは東京都と区別できないので県として数えない
    func testCaptionDoesNotOverclaim() throws {
        let me = try photo("me", location: "香川県")
        let paris = try photo("a", location: "パリ, フランス")
        let shelf = AuthorMorePhotos.shelf(for: me, in: [me, paris], isMine: false)
        XCTAssertEqual(AuthorMorePhotos.caption(shelf), L("香川県などで 2枚", "2 photos in 香川県 and more"))

        let kyoto = try photo("k", location: "京都")
        let none = AuthorMorePhotos.shelf(for: kyoto, in: [kyoto, paris], isMine: false)
        XCTAssertEqual(none.prefectures, [])
        XCTAssertEqual(AuthorMorePhotos.caption(none), L("2枚", "2 photos"))
    }

    /// ブロック・通報で落ちた写真は、並びと枚数の両方から引く。全部落ちたら節ごと出さない
    func testKeepingDropsHiddenPhotos() throws {
        let me = try photo("me")
        let a = try photo("a"), b = try photo("b")
        let shelf = AuthorMorePhotos.shelf(for: me, in: [me, a, b], isMine: false)
        let kept = shelf.keeping([b])
        XCTAssertEqual(kept.photos.map(\.id), ["b"])
        XCTAssertEqual(kept.total, 2)
        XCTAssertEqual(shelf.keeping([]), .empty)
    }
}
