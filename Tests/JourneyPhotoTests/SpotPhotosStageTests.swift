import XCTest
@testable import JourneyPhoto

/// 観光スポットの頁の写真の段（札 #1099 の4）: 写真との結びの表が届くまで枚数と「最初の1枚」を言わない、
/// 置き場所を途中で変えない、読めなかった回と圏外で待ち続けない
final class SpotPhotosStageTests: XCTestCase {

    private func stage(_ links: SpotPhotosStage.Links, shown: Int = 0, expected: Int = 0, known: Bool = true,
                       pinned: SpotPhotosStage.Place? = nil) -> SpotPhotosStage {
        SpotPhotosStage(photosKnown: known, links: links, shown: shown, expected: expected, pinned: pinned)
    }

    /// 待つ間は、枚数も、0枚の札も、「最初の1枚はあなたから」も出さない
    func testWaitingSaysNothingAboutTheCount() {
        for (shown, expected) in [(0, 0), (0, 3), (1, 3), (2, 2)] {
            let s = stage(.waiting, shown: shown, expected: expected)
            XCTAssertNil(s.count(shown), "\(shown) \(expected)")
            XCTAssertFalse(s.showsEmptyCard(shown: shown, postedHere: false))
            XCTAssertFalse(SpotScreen.subtitle(region: "香川県", photoCount: s.count(shown))
                .contains(SpotScreen.firstPhotoInvite))
        }
    }

    /// 並びそうな写真があれば本文の上、無ければ本文の下に、待つ間から場所を取る
    func testWaitingHoldsThePlaceTheAnswerWillTake() {
        let likely = stage(.waiting, expected: 3)
        XCTAssertEqual(likely.place, .aboveBody)
        XCTAssertTrue(likely.showsBones(shown: 0, expected: 3))
        XCTAssertFalse(likely.holdsEmptyCard(postedHere: false))
        XCTAssertFalse(likely.invitesFirst(shown: 0), "写真がありそうなのに「最初の1枚」と言う")
        XCTAssertEqual(stage(.read, shown: 3).place, likely.place)

        let none = stage(.waiting)
        XCTAssertEqual(none.place, .belowBody, "写真の無い観光スポットの1画面目に空きを作る")
        XCTAssertFalse(none.showsBones(shown: 0, expected: 0))
        XCTAssertTrue(none.holdsEmptyCard(postedHere: false))
        XCTAssertEqual(stage(.read).place, none.place)
        // 場所だけ取る札は、本物と同じ字で組む（ボタンの幅と高さがそろう）
        XCTAssertEqual(none.invitesFirst(shown: 0), stage(.read).invitesFirst(shown: 0))
    }

    /// 本人が選んだ写真だけで見込みを満たしていれば、骨組みではなく写真を出す
    func testChosenPhotosAreShownWhileWaiting() {
        XCTAssertFalse(stage(.waiting, shown: 2, expected: 2).showsBones(shown: 2, expected: 2))
        XCTAssertTrue(stage(.waiting, shown: 1, expected: 2).showsBones(shown: 1, expected: 2))
    }

    /// 決めた置き場所は、見込みが外れても変えない
    func testPinnedPlaceNeverMoves() {
        XCTAssertEqual(stage(.read, shown: 4, pinned: .belowBody).place, .belowBody)
        XCTAssertEqual(stage(.read, shown: 0, pinned: .aboveBody).place, .aboveBody)
        XCTAssertTrue(stage(.read, shown: 0, pinned: .aboveBody).showsEmptyCard(shown: 0, postedHere: false))
    }

    func testReadTableSaysTheCount() {
        XCTAssertEqual(stage(.read, shown: 3).count(3), 3)
        let empty = stage(.read)
        XCTAssertEqual(empty.count(0), 0)
        XCTAssertTrue(empty.showsEmptyCard(shown: 0, postedHere: false))
        XCTAssertFalse(empty.showsEmptyCard(shown: 0, postedHere: true))
        XCTAssertTrue(empty.invitesFirst(shown: 0))
    }

    /// 読めなかった回: 骨組みを残さず、少ない数や「まだ写真がありません」を言わない
    func testUnreadTableStopsWaitingWithoutClaims() {
        for shown in [0, 2] {
            let s = stage(.unread, shown: shown, expected: 5)
            XCTAssertEqual(s.phase, .unread)
            XCTAssertNil(s.count(shown))
            XCTAssertFalse(s.showsBones(shown: shown, expected: 5))
            XCTAssertFalse(s.holdsEmptyCard(postedHere: false))
            XCTAssertFalse(s.showsEmptyCard(shown: shown, postedHere: false))
            XCTAssertFalse(s.invitesFirst(shown: shown))
        }
        XCTAssertGreaterThan(SpotPhotosStage.waitSeconds, OfficialSpotService.slowWait, "前の控えが出る前に待つのをやめる")
        XCTAssertLessThanOrEqual(SpotPhotosStage.waitSeconds, 5)
    }

    /// 写真の一覧を持たない画面から開いた回は、場所も取らず、枚数も言わない
    func testNoPhotoListHoldsNothing() {
        for links in [SpotPhotosStage.Links.waiting, .read, .unread] {
            let s = stage(links, known: false)
            XCTAssertEqual(s.phase, .noList)
            XCTAssertNil(s.count(0))
            XCTAssertFalse(s.holdsEmptyCard(postedHere: false))
            XCTAssertFalse(s.showsEmptyCard(shown: 0, postedHere: false))
            XCTAssertFalse(s.invitesFirst(shown: 0), "一覧を持っていないのに「最初の1枚」と言う")
        }
    }

    // MARK: - 待つ上限と「もう一度」

    /// 時間と答えから次の状態を決める
    func testNextLinksFollowTheAnswerAndTheLimit() {
        typealias Links = SpotPhotosStage.Links
        let limit = SpotPhotosStage.waitSeconds
        XCTAssertEqual(Links.waiting.next(answer: nil, waited: limit - 0.1), .waiting)
        XCTAssertEqual(Links.waiting.next(answer: nil, waited: limit), .unread, "上限を過ぎても待ち続ける")
        XCTAssertEqual(Links.waiting.next(answer: true, waited: 0), .read)
        XCTAssertEqual(Links.waiting.next(answer: false, waited: 0), .unread)
        // 上限を過ぎて届いた答えも使う
        XCTAssertEqual(Links.unread.next(answer: true, waited: limit * 2), .read)
        // 「もう一度」を待つ間と、また読めなかった回は、待つ形（骨組み）に戻らない
        XCTAssertEqual(Links.unread.next(answer: nil, waited: 0), .unread)
        XCTAssertEqual(Links.unread.next(answer: false, waited: 0), .unread)
        // 一度読めた表は手放さない
        XCTAssertEqual(Links.read.next(answer: false, waited: 0), .read)
        XCTAssertEqual(Links.read.next(answer: nil, waited: limit), .read)
    }

    /// 本文の上で場所を取っていた回は、読めなくても枠を残し、届いたら写真に替わる（本文が動かない）
    func testFrameStaysAboveTheBodyAfterTheLimit() {
        let late = stage(.unread, shown: 0, expected: 3, pinned: .aboveBody)
        XCTAssertTrue(late.keepsFrame(expected: 3))
        XCTAssertFalse(late.showsBones(shown: 0, expected: 3))
        XCTAssertTrue(stage(.unread, shown: 3, expected: 3, pinned: .aboveBody).keepsFrame(expected: 3), "帯の分だけ本文が下がる")
        XCTAssertFalse(stage(.read, shown: 3, pinned: .aboveBody).keepsFrame(expected: 0))
        XCTAssertFalse(stage(.waiting, expected: 3).keepsFrame(expected: 3))
        XCTAssertFalse(stage(.unread, pinned: .aboveBody).keepsFrame(expected: 0), "見込みの無い枠を残す")
        XCTAssertFalse(stage(.unread, expected: 3, pinned: .belowBody).keepsFrame(expected: 3))
    }

    // MARK: - 置き場所を決める時

    /// 写真の一覧が無いまま 0.3 秒を過ぎたら本文の下に決め、あとから届いても上へ動かさない
    func testLatePhotoListStaysBelowTheBody() {
        func pin(_ pinned: SpotPhotosStage.Place?, _ s: SpotPhotosStage, list: Bool, links: SpotPhotosStage.Links,
                 settled: Bool) -> SpotPhotosStage.Place? {
            SpotPhotosStage.pin(pinned, current: s.place, hasList: list, links: links, settled: settled)
        }
        // 一覧が無い間は、表が先に読めても 0.3 秒までは決めない
        XCTAssertNil(pin(nil, stage(.read, known: false), list: false, links: .read, settled: false))
        let pinned = pin(nil, stage(.waiting, known: false), list: false, links: .waiting, settled: true)
        XCTAssertEqual(pinned, .belowBody)
        // 0.3 秒までに届いた一覧は、見込みで上に置ける
        XCTAssertNil(pin(nil, stage(.waiting, expected: 3), list: true, links: .waiting, settled: false))
        XCTAssertEqual(pin(nil, stage(.waiting, expected: 3), list: true, links: .waiting, settled: true), .aboveBody)
        XCTAssertEqual(pin(nil, stage(.read, shown: 2), list: true, links: .read, settled: false), .aboveBody)

        // あとから届いた一覧: 下のまま、写真の骨組みを出す。「最初の1枚」とも言わない
        let arrived = stage(.waiting, expected: 3, pinned: pinned)
        XCTAssertEqual(pin(pinned, arrived, list: true, links: .waiting, settled: true), .belowBody)
        XCTAssertEqual(arrived.place, .belowBody)
        XCTAssertTrue(arrived.showsBones(shown: 0, expected: 3))
        XCTAssertFalse(arrived.holdsEmptyCard(postedHere: false), "写真がありそうなのに0枚の札の場所を取る")
        XCTAssertFalse(arrived.invitesFirst(shown: 0), "写真がありそうなのに「最初の1枚」と言う")
        XCTAssertEqual(stage(.read, shown: 3, pinned: pinned).place, .belowBody)
    }

    // MARK: - 並びそうな写真の見込み

    private func spot(name: String = "高屋神社", id: String = "sp_takaya") throws -> OfficialSpot {
        try JSONDecoder.api.decode(OfficialSpot.self, from: Data("""
        {"spotId":"\(id)","slug":"takaya","name":"\(name)","stage":"published",
         "region":{"country":"日本","prefecture":"香川県"},"coords":{"lat":34.14,"lng":133.64}}
        """.utf8))
    }

    private func photo(_ id: String, _ extra: String) throws -> Photo {
        try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"\#(id)","src":"photos/u/\#(id).webp",\#(extra)}"#.utf8))
    }

    func testExpectedPhotosFollowTheLinkingRules() throws {
        let photos = [
            try photo("chosen", #""spotId":"sp_takaya""#),
            try photo("named", #""location":"高屋神社, 香川県""#),
            try photo("other", #""location":"高屋神社, 香川県","spotId":"sp_other""#),
            try photo("off", #""location":"高屋神社, 香川県","spotAuto":"off""#),
            try photo("private", #""location":"高屋神社, 香川県","published":false"#),
            try photo("far", #""location":"高屋神社","coords":{"lat":43.0,"lng":141.3}"#),
            try photo("elsewhere", #""location":"父母ヶ浜, 香川県""#),
        ]
        XCTAssertEqual(SpotPhotoLinks.expected(photos, for: try spot()).map(\.id), ["chosen", "named"])
        // 短い名前はほかの地名に当たりやすいので、本人が選んだ写真だけ
        XCTAssertEqual(SpotPhotoLinks.expected([try photo("a", #""location":"金閣, 京都府""#)], for: try spot(name: "金閣")).count, 0)
    }

}

/// 観光スポットの小さな写真の枠（札 #1099 の6）
final class SpotThumbContentTests: XCTestCase {
    /// 索引だけの行（サービスが `isIndexOnly` を付ける）
    private func row(_ extra: String) throws -> OfficialSpot {
        var row = try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            #"{"spotId":"sp_a","slug":"a","name":"A","stage":"published"\#(extra)}"#.utf8))
        row.isIndexOnly = true
        return row
    }

    /// 写真があると分かっていて届いていない行は、「写真なし」の印ではなく無地の枠
    func testKnownPhotoWaitsWithoutTheNoPhotoMark() throws {
        let known = try row(#","hasImage":true"#)
        XCTAssertEqual(SpotThumbContent(known), .waiting)
        XCTAssertEqual(SpotThumbContent(try row(#","hasImage":false"#)), .none)
        XCTAssertEqual(SpotThumbContent(try row("")), .none)
        // 詳細が届いたら写真。詳細に写真が無かった回は、待ち続けずに印を出す
        let image = #","image":{"url":"https://journey-photo.com/images/spots/a.jpg","author":"A","license":"CC0"}"#
        let detailed = known.merged(with: try row(image))
        XCTAssertEqual(SpotThumbContent(detailed), .photo(try XCTUnwrap(detailed.photo)))
        XCTAssertEqual(SpotThumbContent(known.merged(with: try row(""))), .none)
    }
}

/// 写真のピンの一覧（札 #1099 の8）
final class PinPhotosSheetTests: XCTestCase {
    private func photo(_ id: String, _ extra: String = "") throws -> Photo {
        try JSONDecoder.api.decode(Photo.self, from: Data(
            #"{"id":"\#(id)","src":"photos/u/\#(id).webp","coords":{"lat":34.1,"lng":133.6}\#(extra)}"#.utf8))
    }

    func testTitleNeverPassesAPlaceholderAsAPlaceName() throws {
        let named = try XCTUnwrap(MapPin.group([try photo("a", #","location":"高屋神社""#)]).first)
        XCTAssertEqual(PinPhotosSheet.title(named), "高屋神社")
        let unnamed = try XCTUnwrap(MapPin.group([try photo("b")]).first)
        XCTAssertEqual(PinPhotosSheet.title(unnamed), L("場所の名前なし", "No place name"))
    }

    /// シートの中の詳細でブロックや報告をして戻ったら、一覧からも落ちる
    @MainActor
    func testBlockedPhotosLeaveTheSheet() throws {
        let photos = [try photo("mine", #","userId":"u1""#), try photo("blocked", #","userId":"u2""#),
                      try photo("reported", #","userId":"u3""#)]
        let list = PinPhotosSheet(pin: try XCTUnwrap(MapPin.group(photos).first)).visiblePhotos
        XCTAssertEqual(Set(list.shown(hiding: nil).map(\.id)), ["mine", "blocked", "reported"])
        XCTAssertEqual(list.shown(hiding: ModerationSnapshot(blocked: ["u2"], reported: ["reported"])).map(\.id), ["mine"])
    }

    /// 近くの写真の距離は写真の下の字。読み上げは「約3km」と言う
    func testNearbyCaptionsCarryTheDistance() throws {
        let captions = NearbyPhotosSheet.captions([(try photo("a"), 0.4), (try photo("b"), 3.2)])
        XCTAssertEqual(captions["a"], PhotoGridCaption(text: NearbyPhotos.chipLabel(km: 0.4), spoken: NearbyPhotos.label(km: 0.4)))
        XCTAssertEqual(captions["b"]?.text, L("約3km", "~3 km"))
        XCTAssertEqual(captions.count, 2)
    }

    /// 札の見本は2枚目から（左の写真と同じ物を2度出さない）。枚数の合計は合う
    func testPinCardSamplesSkipTheFirstPhoto() throws {
        for count in 1...12 {
            let photos = try (0..<count).map { try photo("p\($0)") }
            let samples = PhotoMapView.pinSamples(photos)
            XCTAssertFalse(samples.photos.contains { $0.id == "p0" })
            XCTAssertLessThanOrEqual(samples.photos.count, 2)
            XCTAssertEqual(1 + samples.photos.count + samples.more, count)
        }
    }
}
