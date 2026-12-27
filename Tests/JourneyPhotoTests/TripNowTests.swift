import XCTest
@testable import JourneyPhoto

/// 「旅のいま」（2026-12-14・頁23の案3）: 次の場所、着く時刻の目安、移動と日の入りの一行、進み具合
final class TripNowTests: XCTestCase {

    private let higashi = TripNow.Stop(key: "spot:a", name: "ひがし茶屋街", coords: Photo.Coords(lat: 36.5725, lng: 136.6669))
    private let kenrokuen = TripNow.Stop(key: "spot:b", name: "兼六園", coords: Photo.Coords(lat: 36.5621, lng: 136.6627))
    private let port = TripNow.Stop(key: "spot:c", name: "金沢港", coords: Photo.Coords(lat: 36.6100, lng: 136.6000))
    private let noCoords = TripNow.Stop(key: "location:x", name: "どこか", coords: nil)

    private var day: [TripNow.Stop] { [higashi, kenrokuen, port] }

    func testRowsMarkDoneNextLater() {
        let rows = TripNow.rows(day, .init(arrived: arrived(day, 0)), arrive: [540, 605, nil])
        XCTAssertEqual(rows.map(\.mark), [.done, .next, .later])
        XCTAssertEqual(rows.map(\.stop.name), ["ひがし茶屋街", "兼六園", "金沢港"])
        XCTAssertEqual(rows.map(\.arrive), [540, 605, nil])
        XCTAssertEqual(marks(day, TripNow.Progress()), [.next, .later, .later])
        XCTAssertEqual(marks(day, arrived(day, 0, 1, 2)), [.done, .done, .done])
    }

    /// 着いた場所の鍵（`at` 番目の場所）
    private func arrived(_ stops: [TripNow.Stop], _ at: Int...) -> Set<String> {
        let keys = TripNow.arrivedKeys(stops)
        return Set(at.map { keys[$0] })
    }

    private func marks(_ stops: [TripNow.Stop], _ arrived: Set<String>) -> [TripNow.Mark] {
        TripNow.rows(stops, .init(arrived: arrived), arrive: []).map(\.mark)
    }

    private func marks(_ stops: [TripNow.Stop], _ progress: TripNow.Progress) -> [TripNow.Mark] {
        TripNow.rows(stops, progress, arrive: []).map(\.mark)
    }

    private let nine = Date(timeIntervalSince1970: 1_800_000_000)

    /// 日程で場所を足す、外す、並べ替えても、「済」は着いた場所だけ。次は、まだ着いていない最初の場所
    func testMarksFollowThePlacesWhenThePlanChanges() {
        let done = arrived(day, 0)   // ひがし茶屋街だけ着いた
        // 前に1か所足した: 足した場所が次になり、着いた場所は「済」のまま
        XCTAssertEqual(marks([noCoords, higashi, kenrokuen], done), [.next, .done, .later])
        // 着いた場所を後ろへ動かした
        XCTAssertEqual(marks([kenrokuen, port, higashi], done), [.next, .later, .done])
        // 着いた場所を外した: 残りはどれも着いていない
        XCTAssertEqual(marks([kenrokuen, port], done), [.next, .later])
        // まだの場所を外した
        XCTAssertEqual(marks([higashi, port], done), [.done, .next])
    }

    /// 同じ日に同じ場所が2回あっても、着いた回だけが「済」
    func testTheSamePlaceTwiceIsCountedSeparately() {
        let twice = [higashi, kenrokuen, higashi]
        XCTAssertEqual(Set(TripNow.arrivedKeys(twice)).count, 3)
        XCTAssertEqual(marks(twice, TripNow.arriving(at: 0, twice, .init(), now: nine)), [.done, .next, .later])
    }

    /// 「着いた」、行を押す、「最後の場所に戻す」
    func testArrivingAndGoingBack() {
        var done = TripNow.arriving(at: 0, day, .init(), now: nine)
        XCTAssertEqual(TripNow.nextIndex(day, done), 1)
        done = TripNow.arriving(at: 1, day, done, now: nine)
        done = TripNow.arriving(at: 2, day, done, now: nine)
        XCTAssertNil(TripNow.nextIndex(day, done), "全部着いた")
        // 最後の場所に戻す
        XCTAssertEqual(marks(day, TripNow.makingNext(2, day, done)), [.done, .done, .next])
        // 着いた行を押すと、そこから後ろを着いていないに戻す（着いた時刻も残さない）
        let back = TripNow.makingNext(0, day, done)
        XCTAssertEqual(marks(day, back), [.next, .later, .later])
        XCTAssertEqual(back.times, [:])
        // 並べ替えで後ろへ回った着いた場所は、次の行を押しても、先の行へ進んでも「済」のまま
        let moved = [kenrokuen, port, higashi]
        let one = TripNow.Progress(arrived: arrived(day, 0))
        XCTAssertEqual(marks(moved, TripNow.makingNext(0, moved, one)), [.next, .later, .done])
        XCTAssertEqual(marks(moved, TripNow.makingNext(1, moved, one)), [.skipped, .next, .done])
        XCTAssertEqual(TripNow.arriving(at: 9, day, .init(), now: nine), .init(), "無い場所は何も変えない")
        XCTAssertEqual(TripNow.makingNext(-1, [], .init()), .init(), "場所の無い日")
    }

    /// 🔴 行かなかった場所を「済」にしない（2026-12-22）: 先の行を押しても、「飛ばす」でも、着いた場所には入らない
    func testSkippedPlacesAreNotArrived() {
        let jumped = TripNow.makingNext(2, day, .init())
        XCTAssertEqual(marks(day, jumped), [.skipped, .skipped, .next])
        XCTAssertEqual(jumped.arrived, [], "行っていない場所を着いたことにした")

        let skipped = TripNow.skipping(1, day, TripNow.arriving(at: 0, day, .init(), now: nine))
        XCTAssertEqual(marks(day, skipped), [.done, .skipped, .next])
        XCTAssertEqual(skipped.arrived, arrived(day, 0))
        // 押し間違えは、行を押せば次に戻る
        XCTAssertEqual(marks(day, TripNow.makingNext(1, day, skipped)), [.done, .next, .later])
        // 着いた場所は飛ばせない。飛ばした場所に着いたら「済」
        XCTAssertEqual(TripNow.skipping(0, day, skipped), skipped)
        XCTAssertEqual(marks(day, TripNow.arriving(at: 1, day, skipped, now: nine)), [.done, .done, .next])
        // 残りを全部飛ばしたら、次の場所は無い
        XCTAssertNil(TripNow.nextIndex(day, TripNow.skipping(2, day, skipped)))
        // 戻りすぎた分: 着いた行を押すと、その後ろの「飛ばした」もまだに戻る
        XCTAssertEqual(marks(day, TripNow.makingNext(0, day, skipped)), [.next, .later, .later])
    }

    // MARK: - 着いた実際の時刻から積み直す（2026-12-22）

    /// `nine` を今日の 9:00 と見なした分
    private func minute(_ date: Date) -> Int? { 540 + Int(date.timeIntervalSince(nine) / 60) }
    private func at(_ minutes: Int) -> Date { nine.addingTimeInterval(Double(minutes - 540) * 60) }

    private func times(_ stops: [TripNow.Stop], _ progress: TripNow.Progress, now: Int, light: TripTimes.Light? = nil) -> [Int?] {
        TripNow.arrivals(stops, progress, start: 540, now: now, minute: minute, light: light)
    }

    /// 🔴 9:00 の予定の所に 10:12 に着いたら、残りも後ろへずれる（9:00 着なら 10:05、11:25）
    func testArrivingLateMovesTheRest() {
        let late = TripNow.arriving(at: 0, day, .init(), now: at(612))
        XCTAssertEqual(times(day, late, now: 612), [612, 680, 760], "着いた 10:12 を 10:15 と見て、滞在60、移動5、滞在60、移動20")
        XCTAssertEqual(times(day, .init(), now: 612), [540, 605, 685], "着くまでは日程のまま")
        // 早く着いたら前へ
        let early = TripNow.arriving(at: 1, day, late, now: at(660))
        XCTAssertEqual(times(day, early, now: 660), [612, 660, 740])
        // 前の版で「着いた」にした、時刻の無い場所だけなら今までどおり
        XCTAssertEqual(times(day, .init(arrived: arrived(day, 0)), now: 612), [540, 605, 685])
    }

    /// 長く居て目安を過ぎたら、過ぎた時刻は言わず、残りもずらす
    func testStayingLongPushesTheRest() {
        let here = TripNow.arriving(at: 0, day, .init(), now: at(540))
        XCTAssertEqual(times(day, here, now: 600), [540, 605, 685])
        XCTAssertEqual(times(day, here, now: 633), [540, 635, 715])
    }

    /// 飛ばした場所の滞在と寄り道は数えない。着いた所から、次に行く所への移動で言う
    func testSkippedPlacesAreLeftOutOfTheTimes() {
        let skipped = TripNow.skipping(1, day, TripNow.arriving(at: 0, day, .init(), now: at(540)))
        XCTAssertEqual(TripNow.route(day, skipped), [0, 2])
        let direct = 540 + 60 + TripTimes.roughMoveMinutes(higashi.coords!, port.coords!)
        XCTAssertEqual(times(day, skipped, now: 540), [540, nil, direct])
        XCTAssertEqual(times(day, TripNow.skipping(0, day, .init()), now: 540), [nil, 540, 620], "最初の場所を飛ばしたら、次の場所から出発の時刻")
    }

    /// 遅れて日の入りに間に合わなくなった夕方の場所に、日程の画面と同じ言葉を添える
    func testCautionWhenTheSunsetIsMissed() {
        let evening = TripNow.Stop(key: "spot:e", name: "千里浜", coords: port.coords, times: ["goldenHour"])
        let stops = [higashi, kenrokuen, evening]
        let light = TripTimes.Light(sunset: 1000, goldenStart: 940)
        func cautions(_ progress: TripNow.Progress, now: Int) -> [String?] {
            TripNow.rows(stops, progress, arrive: times(stops, progress, now: now, light: light), light: light).map(\.caution)
        }
        XCTAssertEqual(cautions(TripNow.arriving(at: 0, stops, .init(), now: at(540)), now: 540), [nil, nil, nil])
        let late = TripNow.arriving(at: 0, stops, .init(), now: at(870))
        XCTAssertEqual(cautions(late, now: 870), [nil, nil, TripTravel.missesSunset("千里浜")])
        XCTAssertEqual(cautions(TripNow.skipping(2, stops, late), now: 870), [nil, nil, nil], "飛ばした場所には言わない")
        XCTAssertFalse(TripNow.missesSunset(["goldenHour", "night"], arrive: 1100, light: light), "夜の案内もある場所は、遅く着いても向いている")
    }

    /// 着く時刻は `TripTimes.schedule` と同じ積み方: 9:00 → 滞在60 → 移動5（概算の最小）→ 10:05 → 滞在60 → 移動20 → 11:25
    func testArrivalsStackStayAndRoughMoves() {
        XCTAssertEqual(TripNow.arrivals(day, start: 540), [540, 605, 685])
        // 座標の分からない場所から先は時刻を言わない
        XCTAssertEqual(TripNow.arrivals([higashi, noCoords, port], start: 540), [540, nil, nil])
        XCTAssertEqual(TripNow.arrivals([], start: 540), [])
    }

    /// 日程の画面と同じ計算: Apple の見込みがあればそれで積み、夕方の場所は光の時刻まで待つ
    func testArrivalsUseTheSameEstimatesAndWaitsAsThePlan() {
        // 見込み 12 分 → 5 分の単位へ切り上げて 15 分。2つめの区間は見込みが無いので概算の 20 分
        let answered: (TripTravel.Leg) -> [TripTravel.Estimate] = { leg in
            leg.to.number == 2 ? [TripTravel.Estimate(mode: .transit, seconds: 12 * 60)] : []
        }
        XCTAssertEqual(TripNow.arrivals(day, start: 540, estimates: answered), [540, 615, 695])
        // 日没後の場所は日の入りまで待つ（16:40）。光の時刻が分からない（端末に保存した中身）なら待たせない
        let evening = TripNow.Stop(key: "spot:e", name: "夜景", coords: port.coords, times: ["dusk"])
        let light = TripTimes.Light(sunset: 1000, goldenStart: nil)
        XCTAssertEqual(TripNow.arrivals([higashi, evening], start: 14 * 60, light: light), [840, 1000])
        XCTAssertEqual(TripNow.arrivals([higashi, evening], start: 14 * 60), [840, 920])
        // 国をまたぐ区間から先は時刻を言わない（近くても）
        let abroad = TripNow.Stop(key: "spot:x", name: "国境の先", coords: kenrokuen.coords, country: "フランス")
        let here = TripNow.Stop(key: "spot:a", name: "手前", coords: higashi.coords, country: TripTravel.japan)
        XCTAssertEqual(TripNow.arrivals([here, abroad], start: 540), [540, nil])
    }

    /// 同じ1日を日程の画面の計算（通し番号が 4 から始まる2日目）に通しても、同じ時刻になる
    func testArrivalsMatchThePlanPage() {
        let stops = day.map { TripTimes.Stop(name: $0.name, stay: $0.stay, times: $0.times) }
        let numbers = [4, 5, 6]
        let legs = TripTravel.legs(zip(day, numbers).map { TripTravel.Stop($0.name, $0.coords, $1) })
        let page = TripTimes.planDay(start: 600, stops: stops, numbers: numbers, coords: day.map(\.coords), legs: legs,
                                     estimates: legs.map { _ in [] }, settled: legs.map { _ in true }, light: nil)
        XCTAssertEqual(page.rows.map(\.arrive), TripNow.arrivals(day, start: 600))
    }

    /// 何から組むか: 圏外と判定されていなくても、読み込みに失敗したら保存した中身
    func testSourceFallsBackToTheSavedTrip() {
        func source(plan: Bool = false, tried: Bool = false, index: Bool = false, saved: Bool = true,
                    offline: Bool = false, failed: Bool = false) -> TripNowDay.Source {
            TripNowDay.source(hasPlan: plan, indexTried: tried, hasIndex: index, hasSaved: saved, offline: offline, failed: failed)
        }
        XCTAssertEqual(source(plan: true, tried: true, index: true), .plan)
        XCTAssertEqual(source(failed: true), .saved, "弱い電波で読めなかった")
        XCTAssertEqual(source(offline: true), .saved)
        XCTAssertEqual(source(), .nothing, "読んでいる途中は骨組み")
        XCTAssertEqual(source(plan: true, saved: false), .nothing, "名前を引く前に出さない")
        XCTAssertEqual(source(saved: false, failed: true), .nothing)
        XCTAssertEqual(source(plan: true, tried: true), .saved, "索引が読めなければ、名前の分かる保存した中身")
        XCTAssertEqual(source(plan: true, tried: true, saved: false), .plan)
    }

    /// 日付が変わると、次の日の場所になる
    @MainActor
    func testTheDayMovesOnAtMidnight() throws {
        let plan = TripPlan(planId: "p", title: "旅", startDate: "2026-12-20", endDate: "2026-12-21",
                            days: [TripDay(items: [.location(slug: "a", note: nil)]),
                                   TripDay(items: [.location(slug: "b", note: nil)])])
        func at(_ d: Int) throws -> Date {
            var local = Calendar(identifier: .gregorian)
            local.timeZone = .current
            return try XCTUnwrap(local.date(from: DateComponents(year: 2026, month: 12, day: d, hour: 12)))
        }
        let first = try XCTUnwrap(TripNowDay.make(plan: plan, index: [], places: [], now: at(20)))
        let second = try XCTUnwrap(TripNowDay.make(plan: plan, index: [], places: [], now: at(21)))
        XCTAssertEqual([first.ymd, second.ymd], ["2026-12-20", "2026-12-21"])
        XCTAssertEqual(second.stops.map(\.key), ["location:b"])
        XCTAssertNil(TripNowDay.make(plan: plan, index: [], places: [], now: try at(22)), "帰ったあとは日程の画面")
    }

    func testMoveLineWalksWhenCloseAndRidesWhenFar() {
        XCTAssertEqual(TripNow.moveLine(from: higashi, to: kenrokuen),
                       L("ひがし茶屋街から歩いて約21分", "About 21 min on foot from ひがし茶屋街"))
        XCTAssertEqual(TripNow.moveLine(from: kenrokuen, to: port),
                       L("兼六園から車で約20分", "About 20 min by car from 兼六園"))
        XCTAssertNil(TripNow.moveLine(from: nil, to: kenrokuen), "1か所目は前の場所が無い")
        XCTAssertNil(TripNow.moveLine(from: noCoords, to: kenrokuen), "座標が分からない")
        XCTAssertNil(TripNow.moveLine(from: higashi, to: higashi), "同じ場所")
        let far = TripNow.Stop(key: "spot:far", name: "東京駅", coords: Photo.Coords(lat: 35.681, lng: 139.767))
        XCTAssertNil(TripNow.moveLine(from: higashi, to: far), "遠すぎる区間は概算を言わない")
        // Apple の見込みがあれば、着く時刻に使った数と同じ数で言う
        XCTAssertEqual(TripNow.moveLine(from: kenrokuen, to: port, estimate: TripTravel.Estimate(mode: .automobile, seconds: 25 * 60)),
                       L("兼六園から車で約25分", "By car from 兼六園, about 25 min"))
        XCTAssertEqual(TripNow.moveLine(from: higashi, to: far, estimate: TripTravel.Estimate(mode: .transit, seconds: 9000)),
                       L("ひがし茶屋街から電車などで約2時間30分", "By transit from ひがし茶屋街, about 2 h 30 min"))
    }

    func testLightLineCountsDownOnlyNearSunset() {
        XCTAssertEqual(TripNow.lightLine(now: 15 * 60, sunset: 16 * 60 + 50),
                       L("日の入りまであと1時間50分", "1 h 50 min until sunset"))
        XCTAssertEqual(TripNow.lightLine(now: 9 * 60, sunset: 16 * 60 + 45),
                       L("今日の日の入りは16:45", "Sunset today at 16:45"))
        XCTAssertNil(TripNow.lightLine(now: 17 * 60, sunset: 16 * 60 + 45), "沈んだあとは言わない")
        XCTAssertNil(TripNow.lightLine(now: 9 * 60, sunset: nil))
    }

    func testWords() {
        XCTAssertEqual(TripNow.plannedLine(660), L("11:00ごろの予定", "Planned around 11:00"))
        XCTAssertNil(TripNow.plannedLine(nil))
        XCTAssertEqual(TripNow.tomorrowLine(firstName: "白山", start: 540),
                       L("明日は9:00ごろに白山へ向かう予定です", "Tomorrow you head to 白山 around 9:00."))
        XCTAssertNil(TripNow.tomorrowLine(firstName: nil, start: 540))
        XCTAssertNil(TripNow.tomorrowLine(firstName: "", start: 540))
        XCTAssertEqual(TripNow.eyebrow(dayNumber: 2), L("旅の途中\u{2002}2日目", "On a trip\u{2002}Day 2"))
        let row = TripNow.Row(index: 1, stop: kenrokuen, arrive: 660, mark: .next)
        XCTAssertEqual(TripNow.spokenNext(row, move: nil, light: nil),
                       L("次の場所、兼六園、11時ごろの予定", "Next stop, 兼六園, planned around 11:00"))
    }

    /// 今日の予定の縦の線（2026-12-23・札 #1055）: 先頭の上と最後の下は無し。通り過ぎた場所（済、飛ばした）から出る線だけ色が替わり、
    /// 前の行の下と次の行の上は同じ色
    func testTimelineLinks() {
        let marks: [TripNow.Mark] = [.done, .skipped, .next, .later]
        let links = marks.indices.map { TripNow.links(marks, at: $0) }
        XCTAssertEqual(links.map(\.above), [.none, .passed, .passed, .ahead])
        XCTAssertEqual(links.map(\.below), [.passed, .passed, .ahead, .none])
        XCTAssertEqual(TripNow.links([.next], at: 0), .init(above: .none, below: .none))
    }

    /// 「着いた」は「経路」の 1.3 倍の幅、高さは同じ。1つだけなら幅いっぱい。大きな文字では縦に積み「着いた」が上
    func testActionRowWidths() {
        let widths = TripNowActionRow.widths(count: 2, width: 330, spacing: 8, stacks: false)
        XCTAssertEqual(widths.reduce(0, +) + 8, 330, accuracy: 0.01)
        XCTAssertEqual(widths[1] / widths[0], 1.3, accuracy: 0.001)
        let row = TripNowActionRow.arrange(widths: widths, heights: [44, 50], spacing: 8, stacks: false)
        XCTAssertEqual(row.map(\.height), [50, 50])
        XCTAssertEqual(row[1].maxX, 330, accuracy: 0.01)
        XCTAssertEqual(TripNowActionRow.widths(count: 1, width: 330, spacing: 8, stacks: false), [330])
        XCTAssertEqual(TripNowActionRow.widths(count: 0, width: 330, spacing: 8, stacks: false), [])

        let stacked = TripNowActionRow.arrange(widths: TripNowActionRow.widths(count: 2, width: 330, spacing: 8, stacks: true),
                                               heights: [60, 70], spacing: 8, stacks: true)
        XCTAssertEqual(stacked.map(\.width), [330, 330])
        XCTAssertEqual(stacked[1].minY, 0)
        XCTAssertEqual(stacked[0].minY, 78)
    }

    /// 🔴 予定の行をうっかり押しても、押す前に戻せる（着いた印、飛ばした印、着いた時刻、いま居る所の全部）
    func testPickingARowCanBeUndone() throws {
        var before = TripNow.arriving(at: 0, day, .init(), now: nine)
        before = TripNow.skipping(1, day, before)
        before = TripNow.arriving(at: 2, day, before, now: nine.addingTimeInterval(3600))
        let here = TripNow.Here(key: TripNow.arrivedKeys(day)[2], at: nine.addingTimeInterval(3600))

        // 着いた行: 後ろの印と時刻が消える
        let back = try XCTUnwrap(TripNow.pickingNext(0, day, before, here: here))
        XCTAssertEqual(back.progress, TripNow.Progress(), "前提: 行を押すと印と時刻が消える")
        XCTAssertNil(back.here)
        XCTAssertEqual(back.undo.before, before, "押す前の印と時刻に戻せない")
        XCTAssertEqual(back.undo.here, here, "いま居る所に戻せない")
        XCTAssertEqual(back.undo.text, "ひがし茶屋街を次の場所にしました")

        // まだの行: 間が「飛ばした」になる
        let ahead = try XCTUnwrap(TripNow.pickingNext(2, day, .init(), here: nil))
        XCTAssertEqual(marks(day, ahead.progress), [.skipped, .skipped, .next])
        XCTAssertEqual(ahead.undo.before, TripNow.Progress())

        // もう次の行・無い行: 何も変わらないので帯を出さない
        XCTAssertNil(TripNow.pickingNext(0, day, .init(), here: nil))
        XCTAssertNil(TripNow.pickingNext(9, day, .init(), here: nil))
    }

    /// 🔴 開いた直後に材料（名前、座標、撮影地）が後から届いただけでは、進み具合を読み直さない（「元に戻す」の帯が消えない）
    func testLateMaterialsKeepTheUndoBar() {
        func today(_ stops: [TripNow.Stop], plan: String = "p", ymd: String = "2026-12-28", settled: Bool = false) -> TripNowDay {
            TripNowDay(planId: plan, title: "金沢", dayNumber: 1, dayIndex: 0, ymd: ymd, stops: stops,
                       placesSettled: settled, tomorrowFirst: nil, tomorrowStart: 540)
        }
        let first = today([higashi, noCoords])
        let filled = TripNow.Stop(key: noCoords.key, name: "主計町", coords: port.coords, stay: 30, times: ["dusk"])
        let late = today([higashi, filled], settled: true)
        XCTAssertNotEqual(first, late, "前提: 材料が届くと日の値は変わる")
        XCTAssertTrue(late.sharesProgress(with: first), "材料が届いただけで帯が消える")
        // 場所、並び、日、プランが変わったら読み直す
        XCTAssertFalse(today([higashi]).sharesProgress(with: first))
        XCTAssertFalse(today([noCoords, higashi]).sharesProgress(with: first))
        XCTAssertFalse(today([higashi, noCoords], ymd: "2026-12-29").sharesProgress(with: first))
        XCTAssertFalse(today([higashi, noCoords], plan: "q").sharesProgress(with: first))
    }

    /// 「飛ばす」も同じ形。いま居る所はそのまま
    func testSkippingCanBeUndone() throws {
        let before = TripNow.arriving(at: 0, day, .init(), now: nine)
        let here = TripNow.Here(key: TripNow.arrivedKeys(day)[0], at: nine)
        let step = try XCTUnwrap(TripNow.leavingOut(1, day, before, here: here))
        XCTAssertEqual(marks(day, step.progress), [.done, .skipped, .next])
        XCTAssertEqual(step.here, here)
        XCTAssertEqual(step.undo.before, before)
        XCTAssertEqual(step.undo.text, "兼六園を飛ばしました")
        XCTAssertNil(TripNow.leavingOut(0, day, before, here: here), "着いた場所を飛ばした")
    }

    /// 画面の言葉の決まり（中黒で区切らない・「捨てる」「撮りどき」「この場所」を使わない）
    func testWordingRules() {
        let texts = [TripNow.doneTitle, TripNow.emptyTitle, TripNow.offlineNote, TripNow.estimateNote,
                     TripNow.Mark.done.label, TripNow.Mark.next.label, TripNow.Mark.later.label,
                     TripNow.moveLine(from: higashi, to: kenrokuen) ?? "", TripNow.moveLine(from: kenrokuen, to: port) ?? "",
                     TripNow.Mark.skipped.label, TripNow.skipTitle, TripNow.skipHint, TripNow.skippedText("兼六園"), TripNow.madeNextText("兼六園"),
                     TripTravel.missesSunset("千里浜"),
                     TripNow.lightLine(now: 900, sunset: 1000) ?? "", TripNow.tomorrowLine(firstName: "白山", start: 540) ?? ""]
        for text in texts {
            XCTAssertFalse(text.contains("・") || text.contains("·"), text)
            XCTAssertFalse(text.contains("捨て") || text.contains("撮りどき") || text.contains("この場所"), text)
        }
    }

    @MainActor
    func testProgressStoreKeepsPerPlanAndDay() throws {
        let suite = "TripNowTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = TripNowProgress(defaults: defaults)
        let two = arrived(day, 0, 1)
        XCTAssertEqual(store.progress(planId: "p1", ymd: "2026-12-14", stops: day).arrived, [])
        store.set(.init(arrived: two), planId: "p1", ymd: "2026-12-14")
        XCTAssertEqual(store.progress(planId: "p1", ymd: "2026-12-14", stops: day).arrived, two)
        XCTAssertEqual(store.progress(planId: "p1", ymd: "2026-12-15", stops: day).arrived, [], "別の日は別")
        XCTAssertEqual(store.progress(planId: "p2", ymd: "2026-12-14", stops: day).arrived, [], "別のプランは別")
        // 開き直しても残る
        XCTAssertEqual(TripNowProgress(defaults: defaults).progress(planId: "p1", ymd: "2026-12-14", stops: day).arrived, two)
        // 飛ばした場所と着いた時刻も残る
        let whole = TripNow.Progress(arrived: arrived(day, 0), skipped: arrived(day, 1), times: [TripNow.arrivedKeys(day)[0]: nine])
        store.set(whole, planId: "p1", ymd: "2026-12-14")
        XCTAssertEqual(TripNowProgress(defaults: defaults).progress(planId: "p1", ymd: "2026-12-14", stops: day), whole)
        // 空に戻したら鍵ごと消す
        store.set(.init(), planId: "p1", ymd: "2026-12-14")
        XCTAssertNil(defaults.dictionary(forKey: TripNowProgress.defaultsKey)?["p1|2026-12-14"])
    }

    /// ログアウトと退会で、着いた場所も最後に押した所も残さない（2026-12-22）
    @MainActor
    func testForgetAllLeavesNothing() throws {
        let suite = "TripNowTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["p2|2026-12-14": 2], forKey: TripNowProgress.oldDefaultsKey)
        let store = TripNowProgress(defaults: defaults)
        store.set(.init(arrived: arrived(day, 0, 1), skipped: arrived(day, 2), times: [TripNow.arrivedKeys(day)[0]: nine]), planId: "p1", ymd: "2026-12-14")
        store.setHere(.init(key: "k", at: Date()), planId: "p1", ymd: "2026-12-14")
        store.forgetAll()
        XCTAssertEqual(store.progress(planId: "p1", ymd: "2026-12-14", stops: day), .init())
        XCTAssertNil(store.here(planId: "p1", ymd: "2026-12-14"))
        for key in [TripNowProgress.defaultsKey, TripNowProgress.skippedKey, TripNowProgress.timesKey, TripNowProgress.oldDefaultsKey, TripNowProgress.hereKey] {
            XCTAssertNil(defaults.object(forKey: key), key)
        }
    }

    /// 前の版の「押した数」は、読んだときに先頭からその数ぶんの場所に読み替える（そのあとは場所で覚える）
    @MainActor
    func testOldCountsBecomePlaces() throws {
        let suite = "TripNowTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["p1|2026-12-14": 1, "p2|2026-12-14": 9], forKey: TripNowProgress.oldDefaultsKey)
        let store = TripNowProgress(defaults: defaults)
        XCTAssertEqual(store.progress(planId: "p1", ymd: "2026-12-14", stops: day).arrived, arrived(day, 0))
        // 読み替えたあとに並べ替えても、着いた場所は変わらない
        let moved = [kenrokuen, higashi, port]
        XCTAssertEqual(marks(moved, store.progress(planId: "p1", ymd: "2026-12-14", stops: moved).arrived), [.next, .done, .later])
        XCTAssertEqual(defaults.dictionary(forKey: TripNowProgress.oldDefaultsKey) as? [String: Int], ["p2|2026-12-14": 9])
        // 日程が減ったあとの大きすぎる数は、全部着いた扱い。読み終えたら前の版の覚えは残さない
        XCTAssertEqual(store.progress(planId: "p2", ymd: "2026-12-14", stops: day).arrived, arrived(day, 0, 1, 2))
        XCTAssertNil(defaults.object(forKey: TripNowProgress.oldDefaultsKey))
    }

    @MainActor
    func testProgressStoreDropsOldestDays() throws {
        let suite = "TripNowTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = TripNowProgress(defaults: defaults)
        for d in 1...(TripNowProgress.keep + 5) {
            store.set(.init(arrived: ["spot:a#0"]), planId: "p", ymd: String(format: "2026-%02d-%02d", 1 + d / 28, 1 + d % 28))
        }
        let saved = defaults.dictionary(forKey: TripNowProgress.defaultsKey) as? [String: [String]] ?? [:]
        XCTAssertEqual(saved.count, TripNowProgress.keep)
        XCTAssertNil(saved["p|2026-01-02"], "いちばん古い日から落とす")
    }

    /// 端末に保存した旅（圏外）から今日の日を組む
    @MainActor
    func testDayFromOfflineManifest() throws {
        let now = Date()
        let today = TripPlanText.ymd(pickedIn: .current, now)
        func stop(_ n: Int, _ name: String) -> OfflineTripManifest.Stop {
            OfflineTripManifest.Stop(number: n, key: "spot:\(n)", name: name, address: nil,
                                     coords: Photo.Coords(lat: 36.5, lng: 136.6), note: nil, light: nil, samples: [], map: nil)
        }
        let manifest = OfflineTripManifest(planId: "p", title: "金沢の旅", startDate: nil, endDate: nil, savedAt: now,
                                           print: OfflineTripPrint(TripPlan(planId: "p", title: "金沢の旅")),
                                           days: [.init(number: 1, date: "2000-01-01", stops: [stop(1, "a")]),
                                                  .init(number: 2, date: today, stops: [stop(2, "兼六園"), stop(3, "金沢港")]),
                                                  .init(number: 3, date: "2999-01-01", stops: [stop(4, "白山")])],
                                           overviewMap: nil, bytes: 0)
        let day = try XCTUnwrap(TripNowDay.make(manifest: manifest, now: now))
        XCTAssertEqual(day.dayNumber, 2)
        XCTAssertEqual(day.dayIndex, 1)
        XCTAssertEqual(day.stops.map(\.name), ["兼六園", "金沢港"])
        XCTAssertEqual(day.tomorrowFirst, "白山")
        XCTAssertNil(day.light, "保存した中身では時間帯が分からないので待たせない")
        XCTAssertEqual(day.title, "金沢の旅")
        // 明日が空の日（保存した中身には入らない）なら、明後日の場所を「明日」と言わない
        let gap = OfflineTripManifest(planId: "p", title: "金沢の旅", startDate: nil, endDate: nil, savedAt: now,
                                      print: manifest.print,
                                      days: [manifest.days[1], .init(number: 4, date: "2999-01-02", stops: [stop(4, "白山")])],
                                      overviewMap: nil, bytes: 0)
        XCTAssertNil(try XCTUnwrap(TripNowDay.make(manifest: gap, now: now)).tomorrowFirst)
    }
}
