import XCTest
@testable import JourneyPhoto

/// 写真を開いたとき、元の写真を読み終えるまで一覧の小さい写真を見せる（`SmallPhoto`・2026-12-27）
final class SmallPhotoFirstTests: XCTestCase {

    private let big = URL(string: "https://example.com/uploads/p1.jpg")!
    private let next = URL(string: "https://example.com/uploads/p2.jpg")!
    private let thumb = URL(string: "https://example.com/uploads/p1_thumb.webp")!

    private func photo(_ extra: String) throws -> Photo {
        try JSONDecoder.api.decode(Photo.self, from: Data(
            #"{"id":"p1","src":"https://example.com/uploads/p1.jpg","createdAt":"2026-10-03T00:00:00Z"\#(extra)}"#.utf8))
    }

    /// 先に見せるのは、一覧が読んだのと**同じ URL**（控えに当たる）
    func testOpensWithTheSamePictureAsTheList() throws {
        let item = try photo(#","thumbSrc":"https://example.com/uploads/p1_thumb.webp","width":1920,"height":1280"#)
        let small = try XCTUnwrap(item.smallPhoto)
        XCTAssertEqual(small.url, item.gridImageURL)
        XCTAssertNotEqual(small.url, item.detailImageURL)
        XCTAssertEqual(try XCTUnwrap(small.aspectRatio), 1.5, accuracy: 0.0001)
        // 寸法を持たない写真でも出す
        let noSize = try XCTUnwrap(try photo(#","src256":"https://example.com/uploads/p1_256.webp""#).smallPhoto)
        XCTAssertNil(noSize.aspectRatio)
    }

    /// 小さい版の無い写真（元の写真と同じ URL になる）では敷かない
    func testNothingIsLaidWithoutASmallVersion() throws {
        XCTAssertNil(try photo("").smallPhoto)
        XCTAssertNil(SmallPhoto(url: big, original: big))
        XCTAssertNil(SmallPhoto(url: nil, original: big))
        XCTAssertNil(SmallPhoto(url: thumb, original: nil))
    }

    /// 読み込み中と失敗の間は敷く。元の写真が出終わったら外す。別の写真に替わったらまた敷く
    func testIsLaidOnlyUntilTheOriginalIsShown() {
        let small = SmallPhoto(url: thumb, original: big)
        XCTAssertTrue(SmallPhoto.isLaid(small, original: big, finished: nil))
        XCTAssertFalse(SmallPhoto.isLaid(small, original: big, finished: big), "元の写真の下に小さい写真が残っている")
        XCTAssertTrue(SmallPhoto.isLaid(small, original: next, finished: big), "前の写真の印で、次の写真が灰色から始まる")
        XCTAssertFalse(SmallPhoto.isLaid(nil, original: big, finished: nil))
        // 外すのは、元の写真の淡い出（0.15 秒）が終わってから
        XCTAssertGreaterThan(SmallPhoto.removalDelay, 0.15)
    }

    /// 元の写真を読めなかったとき、小さい写真が見えていれば記号も「もう一度」も出さない
    func testFailureMarkOnlyWithoutASmallPhoto() {
        let small = SmallPhoto(url: thumb, original: big)
        XCTAssertFalse(SmallPhoto.showsFailureMark(small, shown: thumb), "写真の上に記号を重ねている")
        XCTAssertTrue(SmallPhoto.showsFailureMark(small, shown: nil), "小さい写真も出ていないのに、何も出ない")
        XCTAssertTrue(SmallPhoto.showsFailureMark(small, shown: next), "前の写真の印で判断している")
        // 小さい写真を渡さない画面は今までどおり
        XCTAssertTrue(SmallPhoto.showsFailureMark(nil, shown: nil))
    }

    /// 🔴 控えは**大きさを問わずに**引く。大きい枠の画素数で引くと一覧の控えに当たらず、灰色から始まる
    func testListPictureIsFoundWhateverItsSize() {
        let memory = DecodedImageMemory<String>()
        memory.store("一覧の絵", pixels: 256, for: thumb, cost: 1)
        XCTAssertNil(memory.entry(for: thumb, atLeast: DownsampledImageSize.maximum))
        XCTAssertEqual(SmallPhoto.kept(thumb, in: memory), "一覧の絵")
        XCTAssertNil(SmallPhoto.kept(big, in: memory))
    }

    /// 切り抜かれた小さい写真は出さない（替わる瞬間に絵が動く）。縮めたときの丸めのずれは通す
    func testCroppedSmallPhotosAreNotUsed() {
        XCTAssertFalse(SmallPhoto.matches(size: CGSize(width: 512, height: 512), original: 1.5))
        XCTAssertFalse(SmallPhoto.matches(size: CGSize(width: 512, height: 341), original: 341.0 / 512))
        XCTAssertFalse(SmallPhoto.matches(size: .zero, original: 1.5))
        XCTAssertTrue(SmallPhoto.matches(size: CGSize(width: 512, height: 288), original: nil))
        for step in 20...500 {
            let ratio = CGFloat(step) / 100
            let long = CGFloat(ImagePreparer.thumbnailMaxPixelSize)
            let size = ratio >= 1 ? CGSize(width: long, height: (long / ratio).rounded())
                                  : CGSize(width: (long * ratio).rounded(), height: long)
            XCTAssertTrue(SmallPhoto.matches(size: size, original: ratio), "縦横比 \(ratio) のふつうの小さい版を落としている")
        }
    }

    /// 控えに無いときも、小さい版の大きさでしか読まない（大きい枠の画素数で頼まない）
    func testReadsOnlyTheSmallSize() {
        XCTAssertEqual(SmallPhoto.pixels, 512)
    }

    /// 渡さない画面は今までどおり（灰色の面から・押して読み直す記号も出さない）
    @MainActor
    func testOtherCallersAreUnchanged() {
        let plain = RemoteImage(url: big)
        XCTAssertNil(plain.smallPhoto)
        XCTAssertFalse(plain.allowsManualRetry)
    }
}
