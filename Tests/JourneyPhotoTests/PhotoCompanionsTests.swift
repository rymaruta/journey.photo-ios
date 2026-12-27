import XCTest
@testable import JourneyPhoto

/// 写真の「一緒に行った人」（2026-12-21・最高の案 21h）。選べる人、5人まで、サーバーの答えの読み方
final class PhotoCompanionsTests: XCTestCase {
    private func user(_ id: String, deleted: Bool? = nil) -> FollowUser { FollowUser(id: id, name: id, deleted: deleted) }

    /// おたがいにフォローしている人だけ。自分、退会した人、ブロックした人は出さない
    func testCandidatesAreMutualFollowsOnly() {
        let followers = [user("mika"), user("ken"), user("sato", deleted: true), user("me"), user("blocked"), user("oneway")]
        let following: Set<String> = ["mika", "ken", "sato", "blocked", "me"]
        let picked = PhotoCompanions.candidates(followers: followers, following: following, me: "me", blocked: ["blocked"])
        XCTAssertEqual(picked.map(\.id), ["mika", "ken"])
    }

    /// 投稿の欄の字。誰も選んでいなければ見本の字、選んだら名前を並べる
    func testFieldTextListsNames() {
        XCTAssertNil(PhotoCompanions.fieldText([]))
        XCTAssertEqual(PhotoCompanions.fieldText([user("mika"), user("ken")]), L("mika、ken", "mika, ken"))
    }

    /// 5人まで。押し直すと外れる
    func testToggleStopsAtFive() {
        var selected: [FollowUser] = []
        for i in 0..<6 { selected = PhotoCompanions.toggled(selected, user("u\(i)")) }
        XCTAssertEqual(selected.count, PhotoCompanions.max)
        XCTAssertFalse(selected.contains { $0.id == "u5" }, "6人目が入った")
        selected = PhotoCompanions.toggled(selected, user("u0"))
        XCTAssertEqual(selected.map(\.id), ["u1", "u2", "u3", "u4"])
    }

    /// サーバーの答え（`companions.ts`）を読む。確認待ちと、自分の状態
    func testDecodesListingAndRequests() throws {
        let listing = try JSONDecoder().decode(CompanionService.Listing.self, from: Data("""
        {"companions":[{"uid":"u1","name":"mika_trip","status":"pending"},{"uid":"u2","name":"ken","username":"ken.photo","status":"accepted"}],
         "canEdit":false,"mine":"pending"}
        """.utf8))
        XCTAssertEqual(listing.companions.map(\.isPending), [true, false])
        XCTAssertEqual(listing.mine, "pending")
        XCTAssertNil(listing.notAdded)
        let requests = try JSONDecoder().decode([CompanionService.Request].self, from: Data("""
        [{"photoId":"p1","at":"2026-12-21T00:00:00Z","owner":{"uid":"o1","name":"ゆう"},"title":"朝の竹林","thumbSrc":"https://journey-photo.com/uploads/a.jpg"}]
        """.utf8))
        XCTAssertEqual(requests.first?.thumbURL?.host, "journey-photo.com")
    }

    func testWordsAreNaturalAndHaveNoMiddleDot() {
        let words = [PhotoCompanions.title, PhotoCompanions.addHint, PhotoCompanions.pickNote, PhotoCompanions.acceptNote,
                     PhotoCompanions.pending, PhotoCompanions.decide, PhotoCompanions.none, PhotoCompanions.limitText,
                     PhotoCompanions.accept, PhotoCompanions.decline, PhotoCompanions.leave, PhotoCompanions.edit,
                     PhotoCompanions.requestsTitle, PhotoCompanions.pendingNote("mika_trip"), PhotoCompanions.askNote(owner: "ゆう")]
        for word in words { XCTAssertFalse(word.contains("・") || word.contains("·"), word) }
        XCTAssertNil(PhotoCompanions.notAddedNote(0))
        XCTAssertEqual(PhotoCompanions.notAddedNote(2), "2人は付けられませんでした")
    }
}
