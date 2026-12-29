import XCTest
@testable import JourneyPhoto

/// 見直しの画面の選びと、「目の前で選びが跳ねない」決まり（`TripReviewBoard`・2026-12-22）
final class TripReviewBoardTests: XCTestCase {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    /// 2026-12-21 09:00 JST
    private let base = Date(timeIntervalSince1970: 1_797_811_200)

    /// 組ごとの枚数を渡して、今日の写真を作る（組の間は10分、組の中は3秒）。id は「組-枚目」
    private func today(_ counts: [Int]) -> LibraryTrip {
        makeTrip(counts, id: TodayDraft.idPrefix + "2026-12-21") { _ in 0 }
    }

    private func makeTrip(_ counts: [Int], id: String, located: Bool = false, day: (Int) -> Int) -> LibraryTrip {
        var shots: [LibraryShot] = []
        for (n, count) in counts.enumerated() {
            for k in 0..<count {
                let date = base.addingTimeInterval(Double(day(n)) * 86_400 + Double(n) * 600 + Double(k) * 3)
                shots.append(LibraryShot(id: "\(n)-\(k)", date: date, lat: located ? 36.56 : nil, lng: located ? 136.65 : nil))
            }
        }
        let empty = LibraryTrip(id: id, shots: [], start: shots[0].date, end: shots[shots.count - 1].date, days: [],
                                center: nil, timeZone: tokyo, zoneIsKnown: true)
        return LibraryTrips.keeping(empty, shots: shots, postedCount: 0)
    }

    /// 組をそのまま似た写真とし、どの組も最後の1枚がいちばんはっきりしている
    private func reading(_ counts: [Int]) -> SimilarShots.Reading {
        var reading = SimilarShots.Reading()
        for (n, count) in counts.enumerated() where count > 1 {
            reading.groups.append((0..<count).map { "\(n)-\($0)" })
            for k in 0..<count { reading.sharpness["\(n)-\(k)"] = k == count - 1 ? 1 : 0.1 }
        }
        return reading
    }

    private func places(_ trip: LibraryTrip) -> [TripAlbumDraft.Place] { TripAlbumDraft.places(trip, spots: []) }

    private func ready(_ counts: [Int]) -> TripReviewBoard {
        let trip = today(counts)
        var board = TripReviewBoard(trip: trip)
        board.placesArrived(places(trip), lost: TripAlbumDraft.lostGroups(trip, places: places(trip)))
        board.readingArrived(reading(counts))
        return board
    }

    private func stack(_ board: TripReviewBoard, _ n: Int) -> SimilarShots.Stack {
        board.stacks[n]
    }

    // MARK: - 何を選んでおくか

    /// 板 Trv6New: 20枚が7つの束になり、束から1枚ずつの7枚を選ぶ。ぶれの少ない1枚が上に来る
    func testPicksOneFromEachStack() {
        let counts = [4, 3, 1, 5, 2, 3, 2]
        let board = ready(counts)
        XCTAssertEqual(board.selected, ["0-3", "1-2", "2-0", "3-4", "4-1", "5-2", "6-1"])
        XCTAssertEqual(board.pickedCount, 7)
        XCTAssertEqual(board.stacks.map(\.ids.count), counts)
        XCTAssertTrue(board.stacks.allSatisfy { board.selected.contains(board.top(of: $0)) })
    }

    /// 束が10より多ければ、今までの均等の決まりで10枚（似た2枚は選ばない）
    func testThinsStacksEvenlyWhenThereAreMoreThanTheLimit() {
        let counts = Array(repeating: 2, count: 20)
        let picked = ready(counts).selected
        XCTAssertEqual(picked.count, TripAlbumDraft.maxSelection)
        XCTAssertEqual(Set(picked.map { $0.split(separator: "-")[0] }).count, picked.count, "同じ束から2枚選んだ")
        XCTAssertTrue(picked.allSatisfy { $0.hasSuffix("-1") }, "束の上の1枚でない写真を選んだ")
    }

    /// 旅では日ごとにばらける決まりを保つ
    func testTripPicksStaySpreadAcrossDays() {
        let counts = Array(repeating: 3, count: 15)
        let trip = makeTrip(counts, id: "a", located: true) { $0 / 5 }
        var board = TripReviewBoard(trip: trip)
        board.placesArrived(places(trip), lost: TripAlbumDraft.lostGroups(trip, places: places(trip)))
        board.readingArrived(reading(counts))
        let perDay = Dictionary(grouping: board.selected) { Int($0.split(separator: "-")[0])! / 5 }.mapValues(\.count)
        XCTAssertEqual(board.selected.count, 10)
        XCTAssertEqual(perDay.values.sorted(), [3, 3, 4])
    }

    /// ぜんぶが1つの束でも、一冊になる2枚は選ぶ
    func testFillsUpToTheSmallestBook() {
        let picked = ready([6]).selected
        XCTAssertEqual(picked.count, TripBook.minPhotos)
        XCTAssertTrue(picked.contains("0-5"), "束の上の1枚が入っていない")
    }

    /// 似た写真が無い・読めなかったときは、今までと同じ選び
    func testKeepsTheOldPicksWithoutStacks() {
        let trip = today(Array(repeating: 1, count: 14))
        for result in [SimilarShots.Reading(), nil] {
            var board = TripReviewBoard(trip: trip)
            board.placesArrived(places(trip), lost: TripAlbumDraft.lostGroups(trip, places: places(trip)))
            board.readingArrived(result)
            XCTAssertTrue(board.isReady)
            XCTAssertEqual(board.selected, TripAlbumDraft.initialSelection(trip))
            XCTAssertFalse(board.hasStacks)
        }
    }

    // MARK: - 跳ねない

    /// 場所の並びがそろい、読み取りか短い待ちのどちらかが済むまで出さない
    func testWaitsForPlacesAndEitherReadingOrGrace() {
        let trip = today([3, 1])
        var byReading = TripReviewBoard(trip: trip)
        byReading.placesArrived(places(trip), lost: TripAlbumDraft.lostGroups(trip, places: places(trip)))
        XCTAssertFalse(byReading.isReady, "骨組みを出さずに、替わるかもしれない選びを見せた")
        XCTAssertTrue(byReading.selected.isEmpty)
        byReading.readingArrived(reading([3, 1]))
        XCTAssertTrue(byReading.isReady)
        XCTAssertTrue(byReading.hasStacks)

        var byGrace = TripReviewBoard(trip: trip)
        byGrace.graceEnded()
        XCTAssertFalse(byGrace.isReady, "場所の並びの前に出した")
        byGrace.placesArrived(places(trip), lost: TripAlbumDraft.lostGroups(trip, places: places(trip)))
        XCTAssertTrue(byGrace.isReady)
        XCTAssertFalse(byGrace.hasStacks)
        XCTAssertEqual(byGrace.selected, TripAlbumDraft.initialSelection(trip))
    }

    /// 遅れて届いた読み取りは、触っていなければ1度だけ替える
    func testLateReadingRearrangesOnceWhenUntouched() {
        let trip = today([3, 2])
        var board = TripReviewBoard(trip: trip)
        board.placesArrived(places(trip), lost: TripAlbumDraft.lostGroups(trip, places: places(trip)))
        board.graceEnded()
        XCTAssertEqual(board.pickedCount, 5)
        board.readingArrived(reading([3, 2]))
        XCTAssertEqual(board.selected, ["0-2", "1-1"])
        XCTAssertEqual(board.pickedCount, 2)
        let once = board
        board.readingArrived(SimilarShots.Reading(groups: [["0-0", "0-1"]]))
        XCTAssertEqual(board, once, "2度目の読み取りで替わった")
    }

    /// 触ったあと・並べ替えてはいけないときは、何が届いても替えない
    func testLateReadingNeverMovesWhatTheUserTouched() {
        let trip = today([3, 2])
        var shown = TripReviewBoard(trip: trip)
        shown.placesArrived(places(trip), lost: TripAlbumDraft.lostGroups(trip, places: places(trip)))
        shown.graceEnded()

        var pressed = shown
        pressed.toggle("0-0")
        let selected = pressed.selected
        pressed.readingArrived(reading([3, 2]))
        XCTAssertEqual(pressed.selected, selected)
        XCTAssertFalse(pressed.hasStacks)

        var scrolled = shown
        scrolled.touch()
        scrolled.readingArrived(reading([3, 2]))
        XCTAssertFalse(scrolled.hasStacks)

        var spoken = shown
        spoken.readingArrived(reading([3, 2]), canRearrange: false)
        XCTAssertFalse(spoken.hasStacks)
        XCTAssertEqual(spoken.selected, shown.selected)
    }

    // MARK: - 触る

    func testChooseReplacesThePickedPhotoAndMovesItToTheTop() {
        var board = ready([4, 2])
        let first = stack(board, 0)
        XCTAssertTrue(board.choose("0-1", in: first))
        XCTAssertEqual(board.selected, ["0-1", "1-1"])
        XCTAssertEqual(board.top(of: first), "0-1")
        // 外しても、上の1枚は選んだ写真のまま。戻すと同じ写真を載せる
        board.toggle(first)
        XCTAssertEqual(board.selected, ["1-1"])
        XCTAssertEqual(board.top(of: first), "0-1")
        board.toggle(first)
        XCTAssertEqual(board.selected, ["0-1", "1-1"])
    }

    /// 何枚も選んだ束は、外して戻しても同じ何枚か
    func testSeveralFromOneStackSurviveTurningItOff() {
        var board = ready([4, 2])
        let first = stack(board, 0)
        board.toggle("0-0")
        XCTAssertEqual(board.count(in: first), 2)
        XCTAssertEqual(board.top(of: first), "0-3")
        board.toggle(first)
        XCTAssertEqual(board.count(in: first), 0)
        board.toggle(first)
        XCTAssertEqual(board.selected, ["0-0", "0-3", "1-1"])
    }

    /// 上の1枚を外して別の1枚だけ残したら、残した写真を上に見せる
    func testTopFollowsWhatWillBePosted() {
        var board = ready([4, 2])
        let first = stack(board, 0)
        board.toggle("0-0")
        board.toggle("0-3")
        XCTAssertEqual(board.top(of: first), "0-0")
    }

    /// 10枚の上限は束の中からでも越えない。替えるだけなら10枚のままできる
    func testLimitHoldsInsideStacks() {
        var board = ready(Array(repeating: 2, count: 11))
        XCTAssertEqual(board.selected.count, 10)
        let off = board.stacks.first { board.count(in: $0) == 0 }!
        let on = board.stacks.first { board.count(in: $0) == 1 }!

        XCTAssertFalse(board.choose(off.ids[0], in: off))
        XCTAssertTrue(board.refused)
        board.touch()
        XCTAssertFalse(board.refused, "次に触っても「上限です」が残る")
        board.toggle(off)
        XCTAssertTrue(board.refused)
        XCTAssertEqual(board.selected.count, 10)

        XCTAssertTrue(board.choose(on.ids[0], in: on))
        XCTAssertFalse(board.refused)
        XCTAssertEqual(board.selected.count, 10)
        XCTAssertTrue(board.selected.contains(on.ids[0]))
    }

    // MARK: - 字

    func testWords() {
        XCTAssertEqual(TripAlbumDraft.pickedLine(total: 20, picked: 7, hasStacks: true),
                       "20枚から7枚を選びました。似た写真は重ねてあります")
        XCTAssertEqual(TripAlbumDraft.pickedLine(total: 6, picked: 6, hasStacks: false), "6枚すべてを選びました")
        XCTAssertEqual(TripAlbumDraft.stackBadge(count: 7, selected: 1), "7枚")
        XCTAssertEqual(TripAlbumDraft.stackBadge(count: 7, selected: 2), "7枚から2枚")
        XCTAssertEqual(TripAlbumDraft.comparePosition(1, of: 4), "4枚中2枚目")
        XCTAssertEqual(TripAlbumDraft.pickedSeveralTitle(0), "この束からは載せない")
        XCTAssertEqual(TripAlbumDraft.pickedSeveralTitle(3), "この3枚にする")
        XCTAssertEqual(TripAlbumDraft.footer(selected: 10, refused: false, hasStacks: true), "一度に載せられるのは10枚までです")
    }
}
