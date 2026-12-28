import XCTest
@testable import JourneyPhoto

/// マイページの見出しの下の文字（板 05c）
final class ProfileLineTests: XCTestCase {

    func testHandleAndHome() {
        XCTAssertEqual(ProfileLine.handleAndHome(username: "yuki", home: "東京"),
                       .init(handle: "@yuki", home: "東京"))
        XCTAssertEqual(ProfileLine.handleAndHome(username: "yuki", home: " "),
                       .init(handle: "@yuki", home: nil))
        XCTAssertEqual(ProfileLine.handleAndHome(username: nil, home: "東京"),
                       .init(handle: nil, home: "東京"))
        XCTAssertNil(ProfileLine.handleAndHome(username: "", home: nil))
    }

    /// **居住地に絵文字のピンを混ぜない**（板は線のピンの印で、画面側で描く）
    func testHomeHasNoEmojiPin() {
        let line = ProfileLine.handleAndHome(username: "yuki", home: "東京")
        XCTAssertEqual(line?.home, "東京")
        XCTAssertFalse(line?.spoken.contains("📍") ?? true)
    }

    /// 印は読まれないので、読み上げでは「居住地」と言葉で添える
    func testSpokenNamesTheHome() {
        XCTAssertEqual(ProfileLine.handleAndHome(username: "yuki", home: "東京")?.spoken,
                       "@yuki、居住地 東京")
        XCTAssertEqual(ProfileLine.handleAndHome(username: "yuki", home: nil)?.spoken, "@yuki")
    }

    /// 人のページの数: **マイページと同じ「投稿・フォロワー・フォロー中」**の順と名前で、数が先
    /// （2026-10-21・前は「フォロワー・フォロー中・写真」で、自分のページと食い違っていた）
    func testCountsOrderAndValues() {
        let counts = ProfileLine.counts(followers: .loaded(12), following: .loaded(3), photos: .loaded(0))
        XCTAssertEqual(counts.map(\.kind), [.photos, .followers, .following])
        XCTAssertEqual(counts.map(\.value), ["0", "12", "3"])
        XCTAssertEqual(counts.map(\.label), ["投稿", "フォロワー", "フォロー中"])
    }

    /// **読み終える前と失敗したときに「0」と言わない**（フォロワー・フォロー中・写真）
    func testPhotoCountIsNotZeroUntilLoaded() {
        // 顔の右の3列なので、読み込み中も場所は取る（後から列が増えて並びが動かない）。数は出さない
        let pending = ProfileLine.counts(followers: .pending, following: .pending, photos: .pending)
        XCTAssertEqual(pending.map(\.kind), [.photos, .followers, .following])
        XCTAssertEqual(pending.map(\.value), [nil, nil, nil], "読み込み中に数を出している")
        let photosOnly = ProfileLine.counts(followers: .pending, following: .pending, photos: .loaded(1))
        XCTAssertEqual(photosOnly.map(\.value), ["1", nil, nil])
        let failed = ProfileLine.counts(followers: .failed, following: .failed, photos: .failed)
        XCTAssertEqual(failed.map(\.value), ["—", "—", "—"])
    }

    /// ブロックして一覧を伏せている人では、「投稿」の列ごと外す（「読み込み中」とも「0」とも言わない）
    func testCountsDropPostsWhenHidden() {
        let counts = ProfileLine.counts(followers: .loaded(12), following: .loaded(3), photos: nil)
        XCTAssertEqual(counts.map(\.kind), [.followers, .following])
    }

    /// 骨組みで「フォローする」の場所を取るのは、ボタンが出る相手だけ（ログイン前も出る）
    func testFollowPlaceIsReservedOnlyWhenButtonShows() {
        XCTAssertTrue(ProfileLine.reservesFollow(viewerId: "me", userId: "u", blocked: []))
        XCTAssertTrue(ProfileLine.reservesFollow(viewerId: nil, userId: "u", blocked: []))
        XCTAssertFalse(ProfileLine.reservesFollow(viewerId: "u", userId: "u", blocked: []), "自分")
        XCTAssertFalse(ProfileLine.reservesFollow(viewerId: "me", userId: "u", blocked: ["u"]), "ブロック中")
    }

    /// マイページの3列の数も同じ決まり: 読み込み中は出さず、取れなければ「—」
    func testStatValueHidesPendingAndDashesFailure() {
        XCTAssertNil(ProfileLine.statValue(.pending))
        XCTAssertEqual(ProfileLine.statValue(.failed), "—")
        XCTAssertEqual(ProfileLine.statValue(.loaded(0)), "0")
    }

    /// ブロック中の相手には、フォロー・一覧・ハイライト・ブロックを出さない
    func testCanActExcludesBlockedSelfAndSignedOut() {
        XCTAssertTrue(ProfileLine.canAct(viewerId: "me", userId: "u", blocked: []))
        XCTAssertFalse(ProfileLine.canAct(viewerId: "me", userId: "u", blocked: ["u"]))
        XCTAssertFalse(ProfileLine.canAct(viewerId: "u", userId: "u", blocked: []))
        XCTAssertFalse(ProfileLine.canAct(viewerId: nil, userId: "u", blocked: []))
    }

    /// フォローを変えたらハイライトの列を読み直す（鍵が変わる）
    func testHighlightsKeyChangesWithFollowing() {
        XCTAssertNotEqual(ProfileLine.highlightsKey(userId: "u", isFollowing: true),
                          ProfileLine.highlightsKey(userId: "u", isFollowing: false))
    }

    /// 空は出さず、同じ文は二度出さない
    func testAboutSkipsEmptyAndDuplicates() {
        XCTAssertEqual(ProfileLine.about(status: "旅が好き", bio: "旅が好き"), ["旅が好き"])
        XCTAssertEqual(ProfileLine.about(status: " ", bio: "写真を撮ります"), ["写真を撮ります"])
        XCTAssertEqual(ProfileLine.about(status: "春", bio: "写真"), ["春", "写真"])
        XCTAssertEqual(ProfileLine.about(status: nil, bio: nil), [])
    }

    /// 格子の印は値として全部読む（題だけにすると非公開が読まれない）。
    /// 非公開の写真は「非公開」と読む（「下書き」は端末の書きかけだけ・#400）
    func testGridStateListsAllMarks() {
        let all = ProfileLine.gridState(pinned: true, draft: true, multiple: true)
        XCTAssertTrue(all.contains(L("ピン留め中", "Pinned")))
        XCTAssertTrue(all.contains(L("非公開", "Private")))
        XCTAssertFalse(all.contains(L("下書き", "Draft")), "非公開の写真を「下書き」と読む（端末の下書きと紛れる）")
        XCTAssertTrue(all.contains(L("複数枚の投稿", "Multiple photos")))
        XCTAssertEqual(ProfileLine.gridState(pinned: false, draft: false, multiple: false), "")
    }

    /// 🔴 写真の数は**格子に並べた枚数**で言う。ブロック・通報した写真を
    /// 格子から落としても、札が落とす前の枚数のままだった
    func testPhotoCountFollowsShownPhotos() {
        XCTAssertEqual(ProfileLine.PhotoCount.loaded(5).shown(3), .loaded(3))
        XCTAssertEqual(ProfileLine.PhotoCount.pending.shown(0), .pending)
        XCTAssertEqual(ProfileLine.PhotoCount.failed.shown(2), .failed)
    }
}
