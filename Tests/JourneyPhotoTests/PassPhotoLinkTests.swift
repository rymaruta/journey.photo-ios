import XCTest
@testable import JourneyPhoto

/// 乗車券の下の「写真のページを開く」（2026-11-29 判断（札 #763）・案2）
final class PassPhotoLinkTests: XCTestCase {

    private func photo(_ id: String, _ extra: String = "") throws -> Photo {
        try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"\#(id)","src":"/u/\#(id).jpg"\#(extra)}"#.utf8))
    }

    func testOpensOnlyWhenThePhotoIsStillPublic() throws {
        let p = try photo("p1")
        XCTAssertEqual(PassPhotoLink.state(photoId: "p1", offline: false, fetched: [p]), .ready(p))
        XCTAssertTrue(PassPhotoLink.canOpen(.ready(p)))
        XCTAssertEqual(PassPhotoLink.label(.ready(p)), "写真のページを開く")
    }

    /// 行の頭の顔に持ち主の表示名を渡す（顔写真の無い人は頭文字・2026-12-01 確かめ役の指摘）
    func testFaceGetsTheOwnerName() throws {
        let p = try photo("p1", #","displayName":"みなと""#)
        XCTAssertEqual(PassPhotoLink.ownerName(.ready(p)), "みなと")
        XCTAssertEqual(FaceInitial.of(displayName: PassPhotoLink.ownerName(.ready(p)), username: nil), "み")
        XCTAssertNil(PassPhotoLink.ownerName(.checking))
        XCTAssertNil(PassPhotoLink.ownerName(.gone))
    }

    func testDeletedOrMadePrivateIsGone() throws {
        // 消された（一覧に無い）
        XCTAssertEqual(PassPhotoLink.state(photoId: "p1", offline: false, fetched: [try photo("p2")]), .gone)
        // 範囲を絞った・下書きに戻した
        XCTAssertEqual(PassPhotoLink.state(photoId: "p1", offline: false,
                                           fetched: [try photo("p1", #","audience":"followers""#)]), .gone)
        XCTAssertEqual(PassPhotoLink.state(photoId: "p1", offline: false,
                                           fetched: [try photo("p1", #","published":false"#)]), .gone)
        XCTAssertFalse(PassPhotoLink.canOpen(.gone))
        XCTAssertEqual(PassPhotoLink.label(.gone), "この写真は見られなくなりました")
    }

    func testOfflineOrFailedReadIsOfflineNotGone() throws {
        // 圏外なら、手元の控えに写真があっても開かせない（写真のページが読めない）
        XCTAssertEqual(PassPhotoLink.state(photoId: "p1", offline: true, fetched: [try photo("p1")]), .offline)
        // 電波があるのに読み込めなかった回は「消された」とも「通信できる所で」とも言わない（札 #763 確かめ役 10）
        XCTAssertEqual(PassPhotoLink.state(photoId: "p1", offline: false, fetched: nil), .failed)
        XCTAssertEqual(PassPhotoLink.label(.failed), "写真を読み込めませんでした。押すと、もう一度試します")
        XCTAssertTrue(PassPhotoLink.retries(.failed) && PassPhotoLink.retries(.offline))
        XCTAssertFalse(PassPhotoLink.retries(.checking) || PassPhotoLink.retries(.gone))
        XCTAssertFalse(PassPhotoLink.canOpen(.failed))
        XCTAssertFalse(PassPhotoLink.canOpen(.offline))
        XCTAssertFalse(PassPhotoLink.canOpen(.checking))
        XCTAssertEqual(PassPhotoLink.label(.offline), "通信できる所で開けます")
        XCTAssertEqual(PassPhotoLink.label(.checking), "写真を確かめています")
    }

    /// 🔴 札 #763 見直し 4: 狭い画面では券だけを縮める（案内は縮めない）。入るときは 1 倍
    func testDeckShrinksOnlyWhenItDoesNotFit() {
        XCTAssertEqual(PassViewerDeckFit.scale(room: 700, hint: 20, deckHeight: 430), 1)
        // 残り 330 − 26 − 18 − 20 = 266 → 266 / 430
        XCTAssertEqual(PassViewerDeckFit.scale(room: 330, hint: 20, deckHeight: 430), 266.0 / 430, accuracy: 1e-9)
        XCTAssertEqual(PassViewerDeckFit.scale(room: 10, hint: 20, deckHeight: 430), PassViewerDeckFit.minScale)
    }
}
