import XCTest
import SwiftUI
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 「あの日と同じ場所で、もう一度撮る」（2026-12-22）: 前の写真の選び方、言い方、2枚の置き方、投稿への渡し方
final class AgainShotTests: XCTestCase {

    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }()
    /// 京都のあたり
    private let here = Photo.Coords(lat: 34.9671, lng: 135.7727)
    private lazy var now = day(2026, 12, 22)

    private func day(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
    }

    /// `here` から北へ `meters` の所で撮った1枚
    private func shot(_ id: String, _ date: Date, meters: Double = 0) -> LibraryShot {
        LibraryShot(id: id, date: date, lat: here.lat + meters / 111_194.9, lng: here.lng)
    }

    private func pick(_ shots: [LibraryShot], accuracy: Double? = 30) -> [AgainShot.Candidate] {
        AgainShot.candidates(shots, at: here, accuracy: accuracy, now: now, calendar: calendar)
    }

    // MARK: - 近さと「ここ」

    func testNearbyOldPhotoIsOfferedAsHere() {
        let found = pick([shot("a", day(2024, 11, 3), meters: 40)])
        XCTAssertEqual(found.map(\.id), ["a"])
        XCTAssertEqual(found.first?.title, L("2年前のここ", "Here 2 years ago"))
        XCTAssertEqual(found.first?.day, L("2024年11月3日", "November 3, 2024"))
        XCTAssertEqual(found.first?.month, L("2024年11月", "November 2024"))
    }

    /// 位置の外れを足して150mを超えたら「ここ」と言わない
    func testSaysNearbyWhenThePositionIsRough() {
        let near = L("2年前、この近くで", "Near here 2 years ago")
        XCTAssertEqual(pick([shot("a", day(2024, 11, 3), meters: 140)], accuracy: 65).first?.title, near)
        XCTAssertEqual(pick([shot("a", day(2024, 11, 3), meters: 0)], accuracy: 1000).first?.title, near)
        XCTAssertEqual(pick([shot("a", day(2024, 11, 3), meters: 600)], accuracy: 1000).first?.title, near)
        // 外れうる幅が分からないときも km 級とみなし、「ここ」と言わない
        XCTAssertEqual(pick([shot("a", day(2024, 11, 3))], accuracy: nil).first?.title, near)
    }

    /// 位置が細かく分かっているのに遠い写真、粗すぎる位置、使えない位置では出さない
    func testFarPhotosAndUselessPositionsOfferNothing() {
        XCTAssertEqual(pick([shot("a", day(2024, 11, 3), meters: 160)], accuracy: 30), [])
        XCTAssertEqual(pick([shot("a", day(2024, 11, 3), meters: 1100)], accuracy: 1000), [])
        XCTAssertEqual(pick([shot("a", day(2024, 11, 3))], accuracy: 5000), [], "「おおよその位置」だけの人に出した")
        XCTAssertEqual(pick([shot("a", day(2024, 11, 3))], accuracy: -1), [])
        let noPlace = LibraryShot(id: "x", date: day(2024, 11, 3), lat: nil, lng: nil)
        let zero = LibraryShot(id: "z", date: day(2024, 11, 3), lat: 0, lng: 0)
        XCTAssertEqual(pick([noPlace, zero]), [])
        XCTAssertEqual(AgainShot.candidates([zero], at: Photo.Coords(lat: 0, lng: 0), accuracy: 30, now: now,
                                            calendar: calendar), [])
    }

    func testRecentPhotosAreNotOffered() {
        XCTAssertEqual(pick([shot("a", day(2026, 11, 23))]), [], "29日前の写真を出した")
        XCTAssertEqual(pick([shot("a", day(2026, 11, 22))]).map(\.id), ["a"], "30日前の写真が出ない")
    }

    // MARK: - 選ぶ順

    /// 1日1枚（いちばん近い1枚）、最大5枚。近い段から、同じ段なら古い順
    func testOnePerDayNearestStepThenOldest() {
        let found = pick([
            shot("far-old", day(2024, 2, 1), meters: 120),
            shot("near-new", day(2026, 5, 5), meters: 10),
            shot("near-old", day(2025, 4, 4), meters: 30),
            shot("same-day-farther", day(2025, 4, 4, hour: 9), meters: 80),
        ])
        XCTAssertEqual(found.map(\.id), ["near-old", "near-new", "far-old"])
        let many = pick((1...8).map { shot("d\($0)", day(2025, $0, 10)) })
        XCTAssertEqual(many.map(\.id), ["d1", "d2", "d3", "d4", "d5"])
    }

    /// 位置が粗い回は、近さの差に意味が無いので古い順
    func testRoughPositionOrdersByAge() {
        let found = pick([shot("new", day(2026, 5, 5), meters: 10), shot("old", day(2024, 2, 1), meters: 900)], accuracy: 1000)
        XCTAssertEqual(found.map(\.id), ["old", "new"])
    }

    // MARK: - いつも居る所

    func testPlacesVisitedOnManyDaysAreSkipped() {
        let start = day(2025, 1, 1)
        func days(_ count: Int, meters: Double) -> [LibraryShot] {
            (0..<count).map { shot("h\($0)", start.addingTimeInterval(Double($0) * 86_400), meters: meters) }
        }
        XCTAssertEqual(pick(days(20, meters: 0)), [], "家の近くで出した")
        XCTAssertEqual(pick(days(19, meters: 0)).count, AgainShot.limit)
        // 札に出すには少し遠い写真も、いつも居る所かどうかには数える
        XCTAssertEqual(pick(days(20, meters: 400) + [shot("a", day(2024, 11, 3))]), [])
        XCTAssertEqual(pick(days(20, meters: 700) + [shot("a", day(2024, 11, 3))]).map(\.id), ["a"])
        // 1日に何枚撮っても1日
        let oneDay = (0..<60).map { shot("o\($0)", start.addingTimeInterval(Double($0) * 60)) }
        XCTAssertEqual(pick(oneDay).count, 1)
    }

    // MARK: - 言い方

    private func when(_ date: Date, now: Date, latitude: Double = 35) -> String {
        AgainShot.when(date, now: now, latitude: latitude, calendar: calendar)
    }

    func testWhenWording() {
        XCTAssertEqual(when(day(2026, 9, 1), now: now), L("3か月前", "3 months ago"))
        XCTAssertEqual(when(day(2026, 2, 1), now: now), L("10か月前", "10 months ago"))
        // 年をまたいだばかりの写真を「去年の冬」と言わない
        XCTAssertEqual(when(day(2025, 12, 20), now: day(2026, 1, 25)), L("1か月前", "1 month ago"))
        XCTAssertEqual(when(day(2025, 12, 23), now: now), L("去年の冬", "in winter 2025"))
        XCTAssertEqual(when(day(2025, 4, 5), now: now), L("去年の春", "in spring 2025"))
        XCTAssertEqual(when(day(2025, 8, 5), now: now), L("去年の夏", "in summer 2025"))
        XCTAssertEqual(when(day(2025, 10, 5), now: day(2026, 6, 1)), L("去年の秋", "in autumn 2025"))
        // 日本の季節が合わない土地では月で言う
        XCTAssertEqual(when(day(2025, 7, 5), now: now, latitude: -33.8), L("去年の7月", "in July 2025"))
        XCTAssertEqual(when(day(2024, 11, 3), now: now), L("2年前", "2 years ago"))
        XCTAssertEqual(when(day(2024, 12, 30), now: day(2026, 12, 5)), L("2年前", "2 years ago"))
        XCTAssertEqual(when(day(2024, 6, 1), now: now), L("2年前", "2 years ago"))
        XCTAssertEqual(when(day(2024, 12, 10), now: day(2026, 1, 10)), L("1年前", "1 year ago"))
    }

    func testSpokenValueCountsOnlyWhenThereAreSeveral() {
        XCTAssertEqual(AgainShot.spokenValue(shown: true, index: 0, count: 1), L("重ねています", "Shown"))
        XCTAssertEqual(AgainShot.spokenValue(shown: false, index: 1, count: 3),
                       L("重ねていません、2枚目、全3枚", "Not shown, 2 of 3"))
    }

    // MARK: - 2枚の置き方

    func testSideBySideLayout() {
        let portrait = AgainPair.layout(afterAspect: 3.0 / 4)
        XCTAssertEqual(portrait.canvas, CGSize(width: 2412, height: 1600))
        XCTAssertEqual(portrait.before, CGRect(x: 0, y: 0, width: 1200, height: 1600))
        XCTAssertEqual(portrait.after, CGRect(x: 1212, y: 0, width: 1200, height: 1600))
        XCTAssertEqual(AgainPair.layout(afterAspect: 4.0 / 3).canvas, CGSize(width: 2412, height: 900))
        // 壊れた値は縦の写真、極端に細長い写真は 9:16 まで
        XCTAssertEqual(AgainPair.layout(afterAspect: .nan), portrait)
        XCTAssertEqual(AgainPair.layout(afterAspect: 0.1).canvas.height, 2133)
    }

    /// 比が近い写真は枠いっぱい、縦と横は切らずに収める
    func testPhotoPlacementInACell() {
        let cell = CGRect(x: 100, y: 0, width: 300, height: 400)
        XCTAssertEqual(AgainPair.place(imageAspect: 0.75, in: cell), cell)
        XCTAssertEqual(AgainPair.place(imageAspect: 1, in: cell), CGRect(x: 50, y: 0, width: 400, height: 400))
        XCTAssertEqual(AgainPair.place(imageAspect: 0.6, in: cell), CGRect(x: 100, y: -50, width: 300, height: 500))
        XCTAssertFalse(AgainPair.fills(imageAspect: 4.0 / 3, cellAspect: 0.75))
        XCTAssertEqual(AgainPair.place(imageAspect: 1.5, in: cell), CGRect(x: 100, y: 100, width: 300, height: 200))
        XCTAssertEqual(AgainPair.fitted(aspect: 0.75, width: 300, height: 1000), CGSize(width: 300, height: 400))
        XCTAssertEqual(AgainPair.fitted(aspect: 0.75, width: 900, height: 400), CGSize(width: 300, height: 400))
    }

    func testLabelsUseMonthsAndFallBackToDays() {
        let far = AgainPair.labels(before: day(2024, 11, 3), after: now, calendar: calendar)
        XCTAssertEqual(far.before, L("2024年11月", "November 2024"))
        XCTAssertEqual(far.after, L("2026年12月", "December 2026"))
        let same = AgainPair.labels(before: day(2026, 10, 1), after: day(2026, 10, 31), calendar: calendar)
        XCTAssertEqual(same.before, L("2026年10月1日", "October 1, 2026"))
        XCTAssertEqual(same.after, L("2026年10月31日", "October 31, 2026"))
    }

    func testSplitStaysInsideAndMovesByTenths() {
        XCTAssertEqual(AgainPair.split(x: 90, width: 300), 0.3, accuracy: 1e-9)
        XCTAssertEqual(AgainPair.split(x: -20, width: 300), 0)
        XCTAssertEqual(AgainPair.split(x: 400, width: 300), 1)
        XCTAssertEqual(AgainPair.split(x: 10, width: 0), 0.5)
        XCTAssertEqual(AgainPair.nudged(0.5, towardBefore: true), 0.6, accuracy: 1e-9)
        XCTAssertEqual(AgainPair.nudged(0.04, towardBefore: false), 0)
        XCTAssertEqual(AgainPair.nudged(1, towardBefore: true), 1)
        XCTAssertEqual(AgainPair.spokenSplit(0.3), L("あの日が30%、今日が70%", "Then 30%, today 70%"))
        // 今日の写真だけが見えているときに、あの日の年月を出さない
        XCTAssertFalse(AgainPair.showsLabels(split: 0).before)
        XCTAssertFalse(AgainPair.showsLabels(split: 1).after)
        XCTAssertTrue(AgainPair.showsLabels(split: 0.5).before && AgainPair.showsLabels(split: 0.5).after)
    }

    // MARK: - 札のモデル

    @MainActor
    private func waitUntil(_ what: String, _ condition: () -> Bool) async {
        let limit = Date().addingTimeInterval(5)
        while !condition() {
            if Date() > limit { return XCTFail("待っても \(what) にならない") }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    @MainActor
    func testModelOverlaysTheChosenPhotoAndForgetsItWhenReplaced() async {
        let model = AgainPhotoModel()
        model.readImage = { $0 == "gone" ? nil : UIImage() }
        model.adopt(pick([shot("gone", day(2024, 1, 1)), shot("b", day(2025, 1, 1))]))
        XCTAssertEqual(model.current?.id, "gone")
        // 読めなければ重ねたことにしない
        let answers = Locked<[Bool]>([])
        model.load { image in answers.withLock { $0.append(image != nil) } }
        XCTAssertEqual(model.loadingId, "gone")
        await waitUntil("読めない知らせ") { answers.value.count == 1 }
        XCTAssertEqual(answers.value, [false])
        XCTAssertNil(model.loadingId)
        XCTAssertFalse(model.currentIsOverlaid)
        // 払って次へ
        XCTAssertTrue(model.move(to: 1))
        XCTAssertFalse(model.move(to: 1))
        model.load { image in answers.withLock { $0.append(image != nil) } }
        await waitUntil("重なる") { answers.value.count == 2 }
        XCTAssertEqual(answers.value, [false, true])
        XCTAssertTrue(model.currentIsOverlaid)
        XCTAssertTrue(model.move(to: 0))
        XCTAssertFalse(model.currentIsOverlaid, "別の1枚を見ているのに、重ねていることになっている")
        model.release()
        XCTAssertNil(model.overlaid)
        // 見ている札を途中で差し替えない
        model.adopt(pick([shot("c", day(2025, 3, 3))]))
        XCTAssertEqual(model.candidates.map(\.id), ["gone", "b"])
    }

    // MARK: - 2枚で投稿する

    @MainActor
    private func uploadModel(reading: @escaping (String) -> Data?) -> UploadViewModel {
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"))
        let model = UploadViewModel(uploads: UploadService(api: api), albums: AlbumService(api: api),
                                    photos: PhotoService(api: api), discovery: DiscoveryService(api: api))
        model.readLibraryAsset = { id, _ in reading(id) }
        model.prepareData = { data in
            ImagePreparer.Prepared(data: data, fileName: "p.jpg", contentType: "image/jpeg",
                                   exif: nil, coords: nil, takenOn: nil)
        }
        model.keepEditSource = { _ in nil }
        model.makeStripThumb = { _ in nil }
        model.setAttachesLocation(false)
        return model
    }

    private var todayWithEarlier: CameraCapture {
        CameraCapture(metadata: [:], capturedAt: now, encode: { Data([2]) }).paired(withEarlier: "old")
    }

    /// 前の写真、今日の写真の順に並び、1つの投稿にまとまる
    @MainActor
    func testPairIsPlacedEarlierFirst() async {
        let model = uploadModel { $0 == "old" ? Data([1]) : nil }
        model.accept(capture: todayWithEarlier)
        await waitUntil("2枚並ぶ") { model.items.count == 2 && !model.isLoadingPicked }
        XCTAssertEqual(model.items.map { $0.prepared.data }, [Data([1]), Data([2])])
        XCTAssertTrue(model.groupsAsOnePost)
    }

    /// 前の写真が読めなくても、撮った1枚は残る。読み直せたら、その前に入る
    @MainActor
    func testTodayStaysWhenTheEarlierPhotoCannotBeRead() async {
        let earlier = Locked<Data?>(nil)
        let model = uploadModel { _ in earlier.value }
        model.accept(capture: todayWithEarlier)
        await waitUntil("読めなかった印") { model.unreadableAssets == ["old"] && !model.isLoadingPicked }
        XCTAssertEqual(model.items.map { $0.prepared.data }, [Data([2])], "撮った1枚が消えた")
        XCTAssertNotNil(model.errorMessage, "1枚に減ったことを黙っている")
        earlier.value = Data([1])
        model.retryUnreadable()
        await waitUntil("2枚並ぶ") { model.items.count == 2 && !model.isLoadingPicked }
        XCTAssertEqual(model.items.map { $0.prepared.data }, [Data([1]), Data([2])])
    }

    /// 前の写真を待つ間に書いた題は、先頭に入った前の写真（欄の持ち主）へ移る。2枚目だけに残さない
    @MainActor
    func testTitleWrittenWhileWaitingMovesToTheFirstPhoto() async {
        let earlier = Locked<Data?>(nil)
        let model = uploadModel { _ in earlier.value }
        model.accept(capture: todayWithEarlier)
        await waitUntil("読めなかった印") { model.unreadableAssets == ["old"] && !model.isLoadingPicked }
        model.items[0].title = "また来た橋"
        earlier.value = Data([1])
        model.retryUnreadable()
        await waitUntil("2枚並ぶ") { model.items.count == 2 && !model.isLoadingPicked }
        XCTAssertEqual(model.items[0].prepared.data, Data([1]))
        XCTAssertEqual(model.items[0].title, "また来た橋")
    }

    /// 1枚だけの投稿（今までの「投稿」）は、前の写真を読みにいかない
    @MainActor
    func testSingleCaptureReadsNothingElse() async {
        let model = uploadModel { _ in XCTFail("前の写真を読みにいった"); return nil }
        model.accept(capture: CameraCapture(metadata: [:], capturedAt: now, encode: { Data([2]) }))
        await waitUntil("1枚並ぶ") { model.items.count == 1 }
        XCTAssertEqual(model.unreadableAssets, [])
    }
}
