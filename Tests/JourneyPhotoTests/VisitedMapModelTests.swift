import XCTest
@testable import JourneyPhoto

/// 行った県マップの画面の状態（札 #503・#763）。押す・写真の県・取り消し・祝いが記録に結ばれていること。
@MainActor
final class VisitedMapModelTests: XCTestCase {

    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }

    private func model(day: Int = 8, defaults: UserDefaults? = nil) -> VisitedMapModel {
        let calendar = cal
        let date = calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: 12))!
        let d = defaults ?? UserDefaults(suiteName: UUID().uuidString)!
        return VisitedMapModel(store: VisitedPrefectureStore(defaults: d), now: { date }, calendar: calendar)
    }

    private func photo(_ id: String, location: String) throws -> Photo {
        try JSONDecoder.api.decode(Photo.self, from: Data(
            "{\"id\":\"\(id)\",\"src\":\"/uploads/\(id).jpg\",\"location\":\"\(location)\"}".utf8))
    }

    // MARK: - 2026-11-29 判断（札 #763）: 押すと札が開く・写真の県は押さなくても塗る

    /// 🔴 県を押す＝札を開く。回数は変えない（前は押すたびに 1 回足していた）
    func testTapOpensTheCardWithoutAdding() async {
        let m = model()
        m.open(userId: "u")
        m.openCard("沖縄県")
        XCTAssertEqual(m.selected, "沖縄県")
        XCTAssertEqual(m.record.count("沖縄県"), 0)
        XCTAssertNil(m.toast)
        m.openCard("パリ")
        XCTAssertEqual(m.selected, "沖縄県", "知らない県は無視する")
    }

    /// 🔴 地図の指を離した: 押した・長く押した＝札を開く。動かした・ピンチした・長押しで開き終えた指は何もしない
    func testMapReleaseOpensTheCardOnly() async {
        let m = model()
        m.open(userId: "u")
        m.release(VisitedMapTouch.onRelease(moved: true, pinched: false, longPressFired: false, heldSeconds: 0.1),
                  on: "東京都")
        m.release(VisitedMapTouch.onRelease(moved: false, pinched: true, longPressFired: false, heldSeconds: 0.1),
                  on: "東京都")
        XCTAssertNil(m.selected, "動かした・ピンチした指で札が開いた")
        m.release(VisitedMapTouch.onRelease(moved: false, pinched: false, longPressFired: false, heldSeconds: 0.1),
                  on: "東京都")
        XCTAssertEqual(m.selected, "東京都")
        XCTAssertEqual(m.record.visitedCount, 0, "押しただけで回数が増えた")
    }

    /// 🔴 写真の県は押さなくても塗る（1 回）。写真の枚数では増えない。内訳は「写真で」と「自分で足した」
    func testPhotoPrefecturesArePaintedWithoutTapping() async throws {
        let m = model()
        m.open(userId: "u")
        m.add("北海道")
        m.applyPhotos([try photo("a", location: "長野県"), try photo("b", location: "京都市"),
                       try photo("c", location: "長野県 松本市")], spots: [])
        XCTAssertEqual(m.photosState, .loaded)
        XCTAssertEqual(m.record.count("長野県"), 1, "写真が2枚でも 1 回")
        XCTAssertEqual(m.record.count("京都府"), 1)
        XCTAssertEqual(m.record.visitedCount, 3)
        XCTAssertEqual(m.breakdown.fromPhotos, 2)
        XCTAssertEqual(m.breakdown.byHand, 1)
        XCTAssertEqual(m.photosByPrefecture["長野県"]?.count, 2)
        XCTAssertFalse(m.isEmpty)
        XCTAssertNil(m.celebration)
    }

    /// 🔴 写真だけの県で「＋ 1 回」を押すと 2 回になる（押したら必ず 1 回増える）。写真の県は 1 回より減らせない
    func testPlusOnAPhotoPrefectureMakesTwoAndMinusStopsAtOne() async throws {
        let m = model()
        m.open(userId: "u")
        m.applyPhotos([try photo("a", location: "長野県")], spots: [])
        XCTAssertFalse(m.record.canRemove("長野県"))
        m.remove("長野県")
        XCTAssertEqual(m.record.count("長野県"), 1, "写真の県が 0 回になった")
        m.add("長野県")
        XCTAssertEqual(m.record.count("長野県"), 2)
        XCTAssertTrue(m.record.canRemove("長野県"))
        m.remove("長野県")
        XCTAssertEqual(m.record.count("長野県"), 1)
        XCTAssertFalse(m.record.canRemove("長野県"))
        m.add("長野県")
        m.undo()
        XCTAssertEqual(m.record.count("長野県"), 1, "「ひとつ戻す」で写真の 1 回まで戻る")
    }

    /// 🔴 写真を読んで周がそろっても祝わない（押して足したものではない）。そのあと本人が足してそろえば祝う
    func testPhotosDoNotCelebrateButLaterAddsDo() async throws {
        let m = model()
        m.open(userId: "u")
        for name in RegionList.prefectures.dropLast() { m.add(name) }
        m.applyPhotos([try photo("o", location: "沖縄県 那覇市")], spots: [])
        XCTAssertEqual(m.record.completedRounds, 1)
        XCTAssertNil(m.celebration, "写真を読んだだけで祝った")
        for name in RegionList.prefectures where m.record.count(name) < 2 { m.add(name) }
        XCTAssertEqual(m.celebration, .roundCompleted(2))
    }

    /// 開き直しても（同じ人）読み込んだ写真の県は残る。人が替われば消す。写真の県は端末に書かない
    func testPhotoPrefecturesSurviveReopenButNotAnotherUser() async throws {
        let d = UserDefaults(suiteName: UUID().uuidString)!
        let m = model(defaults: d)
        m.open(userId: "u")
        m.applyPhotos([try photo("a", location: "長野県")], spots: [])
        m.open(userId: "u")
        XCTAssertEqual(m.record.count("長野県"), 1)
        m.open(userId: "v")
        XCTAssertEqual(m.record.count("長野県"), 0, "前の人の写真の県が残った")
        let fresh = model(defaults: d)
        fresh.open(userId: "u")
        XCTAssertEqual(fresh.record.count("長野県"), 0, "写真の県を端末に書いた")
    }

    /// 2026-11-21（バグ調べ）: 知らせの帯は画面の字が「3+ 回」でも、読み上げは本当の数（「3 たす」と読ませない）
    func testToastSpeaksTheRealCount() async {
        let m = model()
        m.open(userId: "u")
        for _ in 0..<4 { m.add("北海道") }
        XCTAssertEqual(m.record.count("北海道"), 4)
        XCTAssertEqual(m.toast?.message, "北海道を記録しました（3+ 回）")
        XCTAssertEqual(m.toast?.spoken, "北海道を記録しました（4 回）", "知らせの読み上げが「3+」のまま")
        m.remove("北海道")
        XCTAssertEqual(m.toast?.message, "北海道を 1 回減らしました（3+ 回）")
        XCTAssertEqual(m.toast?.spoken, "北海道を 1 回減らしました（3 回）")
        // 帯は読み上げの文を使う
        let bar = (try? String(contentsOfFile: Self.sourceRoot + "/Features/Profile/VisitedBottomBar.swift", encoding: .utf8)) ?? ""
        XCTAssertTrue(bar.contains(".accessibilityLabel(toast.spoken ?? toast.message)"))
    }

    private static var sourceRoot: String {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/JourneyPhoto").path
    }

    /// 札の ＋ は「取り消す」を出す。「取り消す」で戻せる
    func testCardPlusOffersUndo() async {
        let m = model()
        m.open(userId: "u")
        m.add("北海道")
        XCTAssertEqual(m.toast?.offersUndo, true)
        m.undo()
        XCTAssertEqual(m.record.count("北海道"), 0)
        XCTAssertNil(m.toast)
    }

    func testUndoAndMinusAndPersistence() async {
        let d = UserDefaults(suiteName: UUID().uuidString)!
        let m = model(defaults: d)
        m.open(userId: "u")
        m.add("北海道")
        m.add("北海道")
        XCTAssertEqual(m.record.count("北海道"), 2)
        m.undo()
        XCTAssertEqual(m.record.count("北海道"), 1)
        XCTAssertNil(m.toast)
        m.remove("北海道")
        XCTAssertEqual(m.record.count("北海道"), 0)
        XCTAssertEqual(m.record.visitedCount, 0)
        m.undo()
        XCTAssertEqual(m.record.count("北海道"), 1)
        // 端末に残っている（別のモデルで開き直しても同じ）
        let again = model(defaults: d)
        again.open(userId: "u")
        XCTAssertEqual(again.record.count("北海道"), 1)
        XCTAssertEqual(model(defaults: d).record.visitedCount, 0, "開く前は空")
        let other = model(defaults: d)
        other.open(userId: "someone-else")
        XCTAssertEqual(other.record.visitedCount, 0, "別の人の記録は見えない")
    }

    func testPhotoFailureKeepsRecord() async {
        let m = model()
        m.open(userId: "u")
        m.add("沖縄県")
        m.failPhotos()
        XCTAssertEqual(m.photosState, .failed)
        XCTAssertEqual(m.record.count("沖縄県"), 1)
    }

    // MARK: - 祝い

    func testCelebrationOnlyWhenTheRoundCompletesNotOnFirstOpen() async {
        let m = model()
        m.open(userId: "u")
        for name in RegionList.prefectures.dropLast() { m.add(name) }
        XCTAssertNil(m.celebration)
        XCTAssertEqual(m.successTick, 0)
        m.add("沖縄県")
        XCTAssertEqual(m.celebration, .allVisited)
        XCTAssertEqual(m.successTick, 1)
        m.dismissCelebration()
        XCTAssertNil(m.celebration)
    }

    func testNoCelebrationForSomeoneWhoAlreadyHas47() async {
        let d = UserDefaults(suiteName: UUID().uuidString)!
        var book = VisitedPrefectures()
        for name in RegionList.prefectures { book.add(name, day: "2026-01-01") }
        VisitedPrefectureStore(defaults: d).save(book, for: "u")
        let m = model(defaults: d)
        m.open(userId: "u")
        XCTAssertNil(m.celebration)
        m.add("東京都")
        XCTAssertNil(m.celebration, "すでにそろっていた人には、足しても祝わない")
        XCTAssertEqual(m.successTick, 0)
    }

    func testBulkRecordDoesNotCelebrateAndCanBeUndone() async {
        let m = model()
        m.open(userId: "u")
        m.markAllVisited()
        XCTAssertEqual(m.record.visitedCount, 47)
        XCTAssertNil(m.celebration)
        m.undo()
        XCTAssertEqual(m.record.visitedCount, 0)
        m.markAllVisited()
        m.add("東京都")
        XCTAssertNil(m.celebration, "一括のあとは、そろった周を見せたことになっている")
    }

    func testClearAllCanBeUndone() async {
        let m = model()
        m.open(userId: "u")
        m.markAllVisited()
        m.clearAll()
        XCTAssertEqual(m.record.visitedCount, 0)
        m.undo()
        XCTAssertEqual(m.record.visitedCount, 47)
    }

    func testAnnouncementAfterChange() async {
        let m = model()
        m.open(userId: "u")
        m.add("東京都")
        XCTAssertEqual(m.announcement, "東京都、1 回。行った県 1")
    }

    func testUnknownPrefectureIsIgnored() async {
        let m = model()
        m.open(userId: "u")
        m.add("パリ")
        m.openCard("パリ")
        XCTAssertNil(m.selected)
        XCTAssertEqual(m.record.visitedCount, 0)
    }

    /// 99 回で足せないときは、黙らず一言と警告の触覚（「取り消す」は添えない）
    func testLimitReachedGivesNoticeAndWarning() async {
        let m = model()
        m.open(userId: "u")
        for _ in 0..<VisitedPrefectures.maxCount { m.add("沖縄県") }
        XCTAssertEqual(m.warningTick, 0)
        m.add("沖縄県")
        XCTAssertEqual(m.warningTick, 1)
        XCTAssertEqual(m.record.count("沖縄県"), VisitedPrefectures.maxCount)
        XCTAssertEqual(m.toast?.message, VisitedMapText.limitReached("沖縄県"))
        XCTAssertEqual(m.toast?.offersUndo, false)
    }

    /// 周がそろったときは成功の触覚だけ（軽い触覚と重ねない）・祝いを読み上げにも出す
    func testCelebrationHapticIsSuccessOnlyAndAnnounced() async {
        let m = model()
        m.open(userId: "u")
        for name in RegionList.prefectures.dropLast() { m.add(name) }
        let lightBefore = m.lightTick
        m.add("沖縄県")
        XCTAssertEqual(m.successTick, 1)
        XCTAssertEqual(m.lightTick, lightBefore, "祝いのときは軽い触覚を鳴らさない")
        XCTAssertTrue(m.announcement?.contains(VisitedMapText.celebrationTitle(.allVisited)) == true)
    }

    func testNormalChangeOffersUndoAndLightHaptic() async {
        let m = model()
        m.open(userId: "u")
        m.add("東京都")
        XCTAssertEqual(m.toast?.offersUndo, true)
        XCTAssertEqual(m.lightTick, 1)
        XCTAssertEqual(m.successTick, 0)
    }

    /// 2026-11-10 判断（札 #510）: 押せば同じ日に 2 回入るので、日付もほかの記録と同じ日に直せる
    func testChangeDayAllowsTheSameDayAsAnotherVisit() async {
        let m = model()
        m.open(userId: "u")
        m.add("京都府")
        m.add("京都府")
        XCTAssertEqual(m.record.days("京都府"), ["2026-11-08", "2026-11-08"])
        m.changeDay("京都府", at: 0, to: "2026-10-01")
        XCTAssertEqual(m.record.days("京都府"), ["2026-10-01", "2026-11-08"])
        m.changeDay("京都府", at: 0, to: "2026-11-08")
        XCTAssertEqual(m.record.days("京都府"), ["2026-11-08", "2026-11-08"], "ほかの記録と同じ日に直せない")
        XCTAssertTrue(m.canUndo)
    }
}
