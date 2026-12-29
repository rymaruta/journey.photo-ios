import XCTest
import SwiftUI
@testable import JourneyPhoto

/// 観光スポットの頁の頭の写真を、切らずに全体で見せる（2026-12-27 owner 承認）。
///
/// 守ること: 枠の高さは写真の形どおりで上限 460、写真が届く前も後も同じ高さ、壊れた縦横比でも写真も行も落とさない、
/// 出典の押せる範囲は 44pt で名前の行に重ならない
@MainActor
final class SpotHeroTests: XCTestCase {

    private static let image = #""url":"https://example.com/a.jpg","author":"A","license":"CC BY-SA 4.0""#

    private func spot(id: String = "s1", _ extra: String = "", indexOnly: Bool = false) throws -> OfficialSpot {
        let row = #"{"spotId":"\#(id)","slug":"\#(id)","name":"田沢湖","stage":"published"\#(extra)}"#
        var spot = try JSONDecoder().decode(OfficialSpot.self, from: Data(row.utf8))
        spot.isIndexOnly = indexOnly
        return spot
    }

    // MARK: - 撮影地の頁と旅の一冊（2026-12-28 owner「写真は切らずに全体」）

    /// 旅の一冊の表紙: 3:4 の写真は幅 390 で板の 390×520、縦長は 520 で止まり、横長は写真の形どおり（切らない）
    func testTripBookCoverFollowsThePhoto() async {
        func height(_ ratio: Double?, width: Double = 390) -> Double {
            SpotScreen.heroHeight(width: width, ratio: ratio, fit: .bookCover)
        }
        XCTAssertEqual(height(0.75), 520, accuracy: 0.001)
        XCTAssertEqual(height(9.0 / 16.0), 520, "縦長の写真で題が画面の外へ出る")
        XCTAssertEqual(height(1.5), 260, accuracy: 0.001, "横長の写真を 3:4 の枠で切っている")
        XCTAssertEqual(height(nil), 260, accuracy: 0.001)
        // どの幅でも 3:4 の写真は幅いっぱい（左右に黒い帯を出さない）
        for width in [320.0, 375, 393, 402, 430, 440] {
            XCTAssertEqual(height(0.75, width: width), width / 0.75, accuracy: 0.001, "3:4 の写真の左右に黒い帯が出る 幅\(width)")
            XCTAssertEqual(height(0.5, width: width), width * 4 / 3, accuracy: 0.001, "縦長が 3:4 で止まらない 幅\(width)")
        }
    }

    /// 絵の大きさから形を出す（つぶれた大きさでは出さない）
    func testRatioFromPictureSize() async {
        XCTAssertEqual(SpotScreen.ratio(of: CGSize(width: 1200, height: 800)), 1.5)
        XCTAssertNil(SpotScreen.ratio(of: CGSize(width: 1200, height: 0)))
        XCTAssertNil(SpotScreen.ratio(of: nil))
    }

    /// 旅のいまの札: 写真の枠は 3 対 2 で、よくある横長の写真（3 対 2）は切らずに枠いっぱい
    func testHereCardFrameFitsTheCommonPhoto() async {
        XCTAssertEqual(TripNowHereCard.heroAspect, SpotScreen.heroFallbackRatio)
    }

    /// 撮影地の頁で写真が2枚以上: 先頭が細長くても、枠は 3 対 2 より低くしない（払った先の写真が小さくならない）
    func testPagerKeepsRoomForTheOtherPhotos() async {
        for width in [375.0, 390, 402, 440] {
            XCTAssertEqual(SpotScreen.heroHeight(width: width, ratio: 3.5, fit: .pager), width / 1.5, accuracy: 0.001)
            XCTAssertEqual(SpotScreen.heroHeight(width: width, ratio: 4.0 / 3.0, fit: .pager), width * 0.75, accuracy: 0.001)
            XCTAssertEqual(SpotScreen.heroHeight(width: width, ratio: 0.5, fit: .pager), 460)
            // 1枚だけなら写真の形どおり
            XCTAssertEqual(SpotScreen.heroHeight(width: width, ratio: 3.5), width / 3.5, accuracy: 0.001)
        }
        XCTAssertEqual(SpotScreen.heroHeight(width: 1024, ratio: 3.5, fit: .pager), 460, "広い画面で上限を超えた")
    }

    /// 表紙は上のバーの裏まで伸ばす。バーにほとんど隠れる平たい写真だけ、バーの下から見せる
    func testCoverRisesBehindTheBarUnlessTooFlat() async {
        XCTAssertEqual(SpotScreen.heroRise(height: 520, barHeight: 103), 103)
        XCTAssertEqual(SpotScreen.heroRise(height: 260, barHeight: 103), 103)
        XCTAssertEqual(SpotScreen.heroRise(height: 130, barHeight: 103), 0, "細長い写真がバーに隠れる")
        XCTAssertEqual(SpotScreen.heroRise(height: 260, barHeight: 0), 0, "バーの裏へ伸ばさない頁がずれた")
    }

    /// 表紙の形: 写真の寸法が先、無ければ棚で読んだ絵。開いた後に大きな写真が届いて寸法が分かっても、枠は変えない
    func testCoverShapeStaysAsOpened() async throws {
        func photo(_ id: String, _ size: String = "") throws -> Photo {
            try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"\#(id)","src":"/uploads/\#(id).jpg"\#(size)}"#.utf8))
        }
        XCTAssertEqual(TripBookView.coverShape(try photo("a", #","width":3000,"height":2000"#), quick: nil),
                       .init(id: "a", ratio: 1.5))
        let unknown = TripBookView.coverShape(try photo("b"), quick: nil)
        XCTAssertEqual(unknown, .init(id: "b", ratio: nil))
        let later = SpotScreen.HeroShape(id: "b", ratio: 0.75)
        XCTAssertEqual(SpotScreen.heroShape(pinned: unknown, now: later), unknown, "写真が届いてから題が動く")
        XCTAssertEqual(SpotScreen.heroShape(pinned: nil, now: later), later)
        let other = SpotScreen.HeroShape(id: "c", ratio: 1)
        XCTAssertEqual(SpotScreen.heroShape(pinned: unknown, now: other), other, "表紙が替わったのに前の形のまま")
    }

    // MARK: - 枠の高さ

    /// 横長は幅いっぱいで写真の形どおり
    func testHeightFollowsThePhotoAtEveryWidth() async {
        for width in [320.0, 375, 390, 402, 430, 440] {
            XCTAssertEqual(SpotScreen.heroHeight(width: width, ratio: 1.5), width / 1.5, accuracy: 0.001, "3対2 幅\(width)")
            XCTAssertEqual(SpotScreen.heroHeight(width: width, ratio: 1.333), width / 1.333, accuracy: 0.001, "4対3 幅\(width)")
            XCTAssertEqual(SpotScreen.heroHeight(width: width, ratio: 3.491), width / 3.491, accuracy: 0.001, "細長い横長 幅\(width)")
        }
        XCTAssertEqual(SpotScreen.heroHeight(width: 390, ratio: 1.333), 292.6, accuracy: 0.1)
    }

    /// 縦長と、広い画面（iPad）は 460 で止まる
    func testHeightStopsAtTheLimit() async {
        for width in [390.0, 430] {
            XCTAssertEqual(SpotScreen.heroHeight(width: width, ratio: 0.667), 460)
            XCTAssertEqual(SpotScreen.heroHeight(width: width, ratio: 0.451), 460)
        }
        XCTAssertEqual(SpotScreen.heroHeight(width: 1024, ratio: 1.5), 460)
        // 正方形は 460 まで届かない
        XCTAssertEqual(SpotScreen.heroHeight(width: 390, ratio: 1), 390)
    }

    /// 会話の札は、頁の頭より低い上限で止まる（同じ計算を使う）
    func testHeightStopsAtTheGivenLimit() async {
        let limit = Double(SpotWholePhoto.maxHeight)
        XCTAssertLessThan(limit, SpotScreen.heroMaxHeight)
        XCTAssertEqual(SpotScreen.heroHeight(width: 358, ratio: 0.667, maxHeight: limit), limit)
        XCTAssertEqual(SpotScreen.heroHeight(width: 358, ratio: 1.5, maxHeight: limit), 358 / 1.5, accuracy: 0.001)
        XCTAssertEqual(SpotHeroFrame.width(proposed: nil, ratio: 1.5, maxHeight: limit), limit * 1.5, accuracy: 0.001)
    }

    /// 「AI に頼む」の横に送る並び: 高さの要る写真に合わせ、上限で止め、分からない写真があれば今の枠より低くしない
    func testAskRowHeightShowsEveryPhotoWhole() async throws {
        func height(_ ratios: [Double?]) -> Double {
            SpotWholePhoto.rowHeight(width: 268, ratios: ratios, unknown: 190, upper: 240)
        }
        XCTAssertEqual(height([1.5, 1.5]), 268 / 1.5, accuracy: 0.001, "3 対 2 だけなら、上下に空きが出ない高さ")
        XCTAssertEqual(height([1.5, 1.333]), 268 / 1.333, accuracy: 0.001, "いちばん高さの要る写真に合わせる")
        XCTAssertEqual(height([1.5, 0.667]), 240, "縦長は上限で止める")
        XCTAssertEqual(height([1.5, nil]), 190, "分からない写真があれば今の枠")
        XCTAssertEqual(height([.nan, 0]), 190)
        XCTAssertEqual(height([]), 190)
        // 写真の無い札は高さを決めない。索引の行だけ（詳細が届く前）でも、届いたあとと同じ高さになる
        let photo = try spot(id: "a", #","hasImage":true,"ar":1.5"#, indexOnly: true)
        let none = try spot(id: "b", #","hasImage":false"#, indexOnly: true)
        let detail = try spot(id: "a", #","image":{\#(Self.image),"ar":0.667}"#)
        XCTAssertEqual(Double(AskSpotCarousel.photoRowHeight([photo, none])), 268 / 1.5, accuracy: 0.001)
        XCTAssertEqual(AskSpotCarousel.photoRowHeight([photo.merged(with: detail), none]), AskSpotCarousel.photoRowHeight([photo, none]))
    }

    /// 縦横比が分からない・使えない値なら 3 対 2。枠が潰れたり伸びたりしない
    func testUnknownOrBrokenRatioFallsBackToThreeByTwo() async {
        for ratio: Double? in [nil, 0, -1.5, .nan, .infinity, -.infinity, 0.0001, 9_999] {
            XCTAssertEqual(SpotScreen.heroHeight(width: 390, ratio: ratio), 260, accuracy: 0.001, "\(String(describing: ratio))")
            XCTAssertEqual(SpotHeroFrame.width(proposed: nil, ratio: ratio), 690, accuracy: 0.001)
        }
        XCTAssertEqual(SpotScreen.heroHeight(width: 0, ratio: 1.5), 0)
        XCTAssertEqual(SpotScreen.heroHeight(width: .infinity, ratio: 1.5), 0)
        XCTAssertEqual(SpotScreen.heroHeight(width: .nan, ratio: 1.5), 0)
        XCTAssertEqual(SpotHeroFrame.width(proposed: 390, ratio: 0.5), 390)
        XCTAssertEqual(SpotHeroFrame.width(proposed: .infinity, ratio: 1.5), 690)
    }

    // MARK: - 縦横比を読む

    func testRatioIsReadFromTheIndexAndTheDetail() async throws {
        let index = try spot(#","hasImage":true,"ar":1.333"#, indexOnly: true)
        XCTAssertEqual(index.knownPhotoRatio, 1.333)
        let detail = try spot(#","image":{\#(Self.image),"ar":0.667}"#)
        XCTAssertEqual(detail.photo?.ratio, 0.667)
        XCTAssertEqual(detail.knownPhotoRatio, 0.667)
        // 重ねても索引の値のまま（届いた後に枠を変えない）
        XCTAssertEqual(index.merged(with: detail).knownPhotoRatio, 1.333)
    }

    /// 壊れた値で、行も写真も落とさない
    func testBrokenRatioDropsOnlyTheRatio() async throws {
        for bad in ["0", "-1.5", "0.01", "1000", "\"1.5\"", "null", "[]", "{}", "true"] {
            let index = try spot(#","hasImage":true,"ar":\#(bad)"#, indexOnly: true)
            XCTAssertTrue(index.hasPhoto, bad)
            XCTAssertNil(index.knownPhotoRatio, bad)
            let detail = try spot(#","image":{\#(Self.image),"ar":\#(bad)}"#)
            XCTAssertNotNil(detail.photo, "縦横比が壊れているだけで写真を落とした: \(bad)")
            XCTAssertNil(detail.photo?.ratio, bad)
        }
        // 前の索引（欄が無い）
        XCTAssertNil(try spot(#","hasImage":true"#, indexOnly: true).knownPhotoRatio)
    }

    // MARK: - 開いた時に決めた形を変えない

    /// 前の索引で開いた（形が分からない）あとに詳細や新しい索引が届いても、枠は 3 対 2 のまま
    func testShapeIsDecidedWhenThePageOpens() async throws {
        let old = try spot(#","hasImage":true"#, indexOnly: true)
        let pinned = SpotScreen.heroShape(pinned: nil, spot: old)
        XCTAssertNil(pinned.ratio)
        let fresh = try spot(#","hasImage":true,"ar":0.667"#)
        XCTAssertEqual(SpotScreen.heroShape(pinned: pinned, spot: fresh), pinned)
        // 別の場所には使わない
        let other = try spot(id: "s2", #","hasImage":true,"ar":0.667"#)
        XCTAssertEqual(SpotScreen.heroShape(pinned: pinned, spot: other).ratio, 0.667)
    }

    // MARK: - 題と出典

    /// 出典の押せる範囲は、ふつうの字の2行（32pt）に上へ広げた分を足して 44pt。写真との間より広げた分だけが写真に重なる
    func testCreditTapAreaGrowsUpward() async {
        XCTAssertGreaterThanOrEqual(32 + SpotHeroCredit.tapLift, CreditLink.tapHeight)
        XCTAssertGreaterThan(SpotHeroCredit.tapLift, SpotHeroCredit.topSpace)
        XCTAssertEqual(SpotHeroCredit.placeholder.split(separator: "\n").count, 2)
    }

    /// 大きな文字では出典を次の行へ
    func testLargeTypeStacksTheCredit() async {
        for size in [DynamicTypeSize.xSmall, .large, .xLarge] { XCTAssertFalse(SpotHeroCredit.stacks(size)) }
        for size in [DynamicTypeSize.xxLarge, .xxxLarge, .accessibility1, .accessibility5] { XCTAssertTrue(SpotHeroCredit.stacks(size)) }
    }

    /// 枚数が後から付く頁は、いちばん長い文の場所を取る。一覧を持たない頁では余計な行を置かない
    func testSubtitleReservesItsLongestText() async {
        let longest = SpotScreen.longestSubtitle(region: "秋田県", hasList: true)
        for count in [nil, 0, 1, 12, 999] {
            XCTAssertGreaterThanOrEqual(longest.count, SpotScreen.subtitle(region: "秋田県", photoCount: count).count)
        }
        XCTAssertEqual(SpotScreen.longestSubtitle(region: "秋田県", hasList: false), "秋田県")
        XCTAssertEqual(SpotScreen.longestSubtitle(region: nil, hasList: false), "")
    }

    /// 遅れて届いた「今月の行きたい」の行は足さない。もう出ている行は消さない
    func testLateWantsLineIsNotInserted() async throws {
        let json = Data(#"{"month":"2026-12","spots":[{"slug":"a","name":"A","n":12,"rank":1},{"slug":"b","name":"B","n":11,"rank":2}]}"#.utf8)
        let file = try XCTUnwrap(SpotWants.decode(json))
        let a = try XCTUnwrap(file.entry(slug: "a")), b = try XCTUnwrap(file.entry(slug: "b"))
        XCTAssertEqual(SpotWants.pageEntry(current: nil, answer: a, slug: "a", waited: .milliseconds(20)), a)
        XCTAssertNil(SpotWants.pageEntry(current: nil, answer: a, slug: "a", waited: .seconds(2)))
        XCTAssertEqual(SpotWants.pageEntry(current: a, answer: nil, slug: "a", waited: .seconds(2)), a)
        XCTAssertNil(SpotWants.pageEntry(current: b, answer: a, slug: "a", waited: .seconds(2)), "前の場所の数が残る")
        XCTAssertNil(SpotWants.pageEntry(current: b, answer: nil, slug: "a", waited: .zero))
    }
}
