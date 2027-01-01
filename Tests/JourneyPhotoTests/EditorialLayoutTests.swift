import XCTest
@testable import JourneyPhoto

/// 写真を切らずに並べる組み方（2026-12-28）。**写真を1枚も落とさず、順番も変えず、枠を写真の形に合わせる**
@MainActor
final class EditorialLayoutTests: XCTestCase {

    /// 縦横比で作る。nil は寸法の無い写真
    private func photos(_ ratios: [Double?]) throws -> [Photo] {
        try ratios.enumerated().map { i, ratio in
            let size = ratio.map { ",\"width\":\($0 * 1000),\"height\":1000" } ?? ""
            let json = "{\"id\":\"p\(i)\",\"src\":\"https://x/\(i).jpg\"\(size)}"
            return try JSONDecoder.api.decode(Photo.self, from: Data(json.utf8))
        }
    }

    private typealias Arrange = ([Photo]) -> [EditorialLayout.Row]
    private let both: [(String, Arrange)] = [("ホーム", { EditorialLayout.homeRows($0) }), ("一覧", { EditorialLayout.listRows($0) })]

    /// 横長、縦長、正方形、細長い、寸法なし、壊れた寸法を混ぜた並び（決まった順で毎回同じ）
    private func mixes() -> [[Double?]] {
        let kinds: [Double?] = [1.5, 0.75, 1, nil, 5, 0.2, 1.78, 0.5625, 1.33, 0.67, 3.2, 0.1, 40]
        var seed: UInt64 = 7
        return (0..<60).map { count in
            (0..<count).map { _ in
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return kinds[Int((seed >> 33) % UInt64(kinds.count))]
            }
        }
    }

    // MARK: - どちらの組みでも守ること

    /// 🔴 どの写真も1回ずつ、もとの順番で出る
    func testKeepsEveryPhotoInOrder() throws {
        for ratios in mixes() {
            let input = try photos(ratios)
            for (name, arrange) in both {
                XCTAssertEqual(arrange(input).flatMap(\.photos).map(\.id), input.map(\.id), "\(name) \(ratios)")
            }
        }
    }

    /// 🔴 縦横比のある写真の枠は、写真と同じ形（切らない）
    func testFramesMatchThePhotoShape() throws {
        for ratios in mixes() {
            let input = try photos(ratios)
            for (name, arrange) in both {
                for row in arrange(input) {
                    XCTAssertEqual(row.ratios.count, row.photos.count)
                    let frames = PhotoRowLayout.frames(shape: row.shape, width: 374, gap: 4)
                    for (photo, frame) in zip(row.photos, frames) {
                        guard let ratio = photo.aspectRatio else { continue }
                        XCTAssertEqual(Double(frame.width / frame.height), ratio, accuracy: 0.001, "\(name) で切れている \(ratios)")
                    }
                }
            }
        }
    }

    /// 🔴 どんな比でも、枠は 0 より大きく有限で、画面の幅をはみ出さず、隣と重ならず、高さは幅の 1.25 倍まで
    func testFramesStayInsideTheScreen() throws {
        for ratios in mixes() {
            let input = try photos(ratios)
            for (name, arrange) in both {
                for (width, gap) in [(304.0, 4.0), (374, 4), (390, 2), (424, 10)] {
                    for row in arrange(input) {
                        let frames = PhotoRowLayout.frames(shape: row.shape, width: width, gap: gap)
                        var right = -gap
                        for frame in frames {
                            XCTAssertTrue(frame.width.isFinite && frame.height.isFinite && frame.width > 0 && frame.height > 0)
                            XCTAssertEqual(Double(frame.minX), right + gap, accuracy: 0.001)
                            XCTAssertLessThanOrEqual(Double(frame.height), width * 1.25 + 0.001, "\(name) \(ratios)")
                            right = Double(frame.maxX)
                        }
                        XCTAssertLessThanOrEqual(right, width + 0.001, "\(name) が画面からはみ出す \(ratios)")
                    }
                }
            }
        }
    }

    /// 🔴 続きを読み足しても、前に並んだ段は変わらない（変わってよいのは最後の段だけ）。最後の段も同じ段のまま続く
    func testAppendingKeepsEarlierRows() throws {
        for ratios in mixes() {
            let input = try photos(ratios)
            for (name, arrange) in both {
                let all = arrange(input)
                for count in 0...input.count {
                    let before = arrange(Array(input.prefix(count)))
                    XCTAssertEqual(Array(before.dropLast()), Array(all.prefix(max(before.count - 1, 0))), "\(name) \(count) 枚のとき \(ratios)")
                    if let last = before.last { XCTAssertEqual(last.id, all[before.count - 1].id, "\(name) の最後の段を作り直す") }
                }
            }
        }
    }

    /// 🔴 続きを読むホーム: 続きを読み足しても、**最後の段も含めて**もう出ている段は変わらない。
    /// 続きが無くなれば全部出る。1枚しか無いときも何かは出す
    func testHomePagingNeverRebuildsShownRows() throws {
        func rows(_ photos: [Photo], hasMore: Bool) -> [EditorialLayout.Row] {
            let whole = HomeFeed.splitForSeasonShelf(PhotoGroups.group(photos))
            let split = HomeFeed.holdingBackWaitingTile(lead: whole.lead, rest: whole.rest, hasMore: hasMore)
            return EditorialLayout.homeRows(split.lead.map(\.cover)) + EditorialLayout.homeRows(split.rest.map(\.cover))
        }
        for ratios in mixes() where !ratios.isEmpty {
            let input = try photos(ratios)
            let all = rows(input, hasMore: false)
            XCTAssertEqual(all.flatMap(\.photos).map(\.id), input.map(\.id), "続きが無いのに出していない写真がある")
            for count in 1...input.count {
                let shown = rows(Array(input.prefix(count)), hasMore: true)
                XCTAssertGreaterThanOrEqual(shown.flatMap(\.photos).count, max(count - 1, 1), "取っておくのは1枚まで")
                // 1枚だけの回は、待たずに見せる
                guard count > 1 else { continue }
                XCTAssertEqual(shown, Array(all.prefix(shown.count)), "\(count) 枚のときの段が組み直される \(ratios)")
            }
        }
    }

    /// 取っておいても、続きの目印は残る（`truncated` か続きのページがある限り）。並びの控えも同じ決まりを通す
    func testFeedRowsHoldBackUntilTheLastPage() throws {
        let input = try photos([1.5, 1.5])
        func make(more: Bool) -> HomeFeedPageMemo.Rows {
            HomeFeedPageMemo.make(HomeFeedPageMemo.Input(following: [], recommended: [], latest: input,
                                                         latestHasMore: more, excluding: []), hidden: ModerationSnapshot())
        }
        XCTAssertEqual(make(more: true).lead.map(\.cover.id), ["p0"])
        XCTAssertTrue(make(more: true).truncated)
        XCTAssertEqual(make(more: false).lead.map(\.cover.id), ["p0", "p1"])
    }

    func testEmptyStaysEmpty() {
        XCTAssertTrue(EditorialLayout.homeRows([]).isEmpty)
        XCTAssertTrue(EditorialLayout.listRows([]).isEmpty)
    }

    /// 幅がまだ決まっていないときに、割り算で壊れない
    func testZeroWidthDoesNotBreak() throws {
        let rows = EditorialLayout.listRows(try photos([1.5, 0.75, 0.75, 0.75]))
        for row in rows {
            for frame in PhotoRowLayout.frames(shape: row.shape, width: 0, gap: 10) {
                XCTAssertEqual(frame.height, 0)
                XCTAssertEqual(frame.width, 0)
            }
        }
    }

    // MARK: - 小さめの格子（マイページ、保存、グループのアルバム など）

    private let densities: [EditorialLayout.Density] = [.regular, .compact]

    /// 🔴 どの写真も1回ずつ、もとの順で、切らずに出る。画面に収まり、どれも押せる大きさ（いちばん狭い iPhone の幅 375）
    func testEvenRowsKeepOrderShapeAndTapSize() throws {
        for ratios in mixes() {
            let input = try photos(ratios)
            for density in densities {
                for lead in [nil, 0.8] {
                    let rows = EditorialLayout.evenRows(input, lead: lead, density: density)
                    XCTAssertEqual(rows.flatMap(\.photos).map(\.id), input.map(\.id), "\(ratios)")
                    XCTAssertEqual(Set(rows.map(\.id)).count, rows.count)
                    XCTAssertEqual(rows.filter(\.hasLead).count, lead == nil ? 0 : 1)
                    for row in rows {
                        let frames = PhotoRowLayout.frames(shape: row.shape, width: 375, gap: 2)
                        XCTAssertLessThanOrEqual(frames.count, density.perRow)
                        XCTAssertLessThanOrEqual(Double(try XCTUnwrap(frames.last).maxX), 375.001)
                        if row.hasLead { XCTAssertGreaterThanOrEqual(Double(frames[0].width), 90, "下書きの字が入らない \(ratios)") }
                        for frame in frames {
                            XCTAssertGreaterThanOrEqual(Double(min(frame.width, frame.height)), 44, "\(density) \(ratios)")
                            XCTAssertLessThanOrEqual(Double(frame.height), 375 * 0.65)
                        }
                        for (photo, frame) in zip(row.photos, frames.dropFirst(row.hasLead ? 1 : 0)) {
                            XCTAssertEqual(Double(frame.width / frame.height), photo.aspectRatio ?? 1, accuracy: 0.001, "切れている \(ratios)")
                        }
                    }
                }
            }
        }
    }

    /// 縦長は3枚、横長は2枚で1段。余った1枚は段の高さのまま左に寄せる。骨組みの 4:5 は3枚ずつ
    func testEvenRowsPacking() throws {
        func counts(_ ratios: [Double?], lead: Double? = nil) throws -> [Int] {
            EditorialLayout.evenRows(try photos(ratios), lead: lead).map(\.photos.count)
        }
        XCTAssertEqual(try counts(Array(repeating: 0.75, count: 7)), [3, 3, 1])
        XCTAssertEqual(try counts(Array(repeating: 1.5, count: 5)), [2, 2, 1])
        XCTAssertEqual(try counts(Array(repeating: 0.8, count: 8), lead: 0.8), [2, 3, 3])
        XCTAssertEqual(try counts([], lead: 0.8), [0], "写真が無くても下書きの札は出る")
        let last = try XCTUnwrap(EditorialLayout.evenRows(try photos([0.75, 0.75, 0.75, 0.75])).last)
        XCTAssertFalse(last.isLarge)
        XCTAssertLessThanOrEqual(last.shape.height(width: 390, gap: 2), 178)
        // 端末の写真は比に上下の限りが無い。糸のように細い1枚でも、画面より高い段にしない
        let thread = EditorialLayout.pickRows(["a"], ratios: ["a": 0.01])[0]
        XCTAssertLessThanOrEqual(thread.shape.height(width: 390, gap: 4), 390 * 1.25)
        let panorama = EditorialLayout.evenRows(try photos([3, 0.75]))
        XCTAssertEqual(panorama.map(\.isLarge), [true, false], "幅いっぱいの横長だけ大きい絵で読む")
    }

    /// 骨組みは、縦長の写真が並んだときとほぼ同じ高さ（写真に替わったとき、下が大きく動かない）
    func testGridBonesMatchTallPhotos() throws {
        func height(_ photos: [Photo]) -> Double {
            EditorialLayout.evenRows(photos).reduce(0) { $0 + $1.shape.height(width: 390, gap: 2) }
        }
        XCTAssertEqual(EditorialLayout.evenRows(PhotoBones.grid).map(\.photos.count), [3, 3, 3])
        XCTAssertEqual(height(PhotoBones.grid), height(try photos(Array(repeating: 0.75, count: 9))), accuracy: 40)
    }

    /// 🔴 人のページの日常は続きを読み足す。読み足しても、前の段は変わらない
    func testEvenRowsStayWhenMoreArrive() throws {
        for ratios in mixes() {
            let input = try photos(ratios)
            let all = EditorialLayout.evenRows(input)
            for count in 1..<max(input.count, 2) where count <= input.count {
                let before = EditorialLayout.evenRows(Array(input.prefix(count)))
                XCTAssertEqual(Array(before.dropLast()), Array(all.prefix(before.count - 1)))
                XCTAssertEqual(before.last?.id, all[before.count - 1].id)
            }
        }
    }

    // MARK: - ホーム

    /// 横長ばかりなら 大 → 2枚 → 大 → 2枚
    func testHomeAlternatesOneAndTwo() throws {
        let rows = EditorialLayout.homeRows(try photos(Array(repeating: 1.5, count: 9)))
        XCTAssertEqual(rows.map(\.photos.count), [1, 2, 1, 2, 1, 2])
        XCTAssertEqual(rows.map(\.isLarge), [true, false, true, false, true, false])
    }

    /// 大きい段に縦長が来たら、次の写真と並べる。並ぶ2枚は高さがそろい、幅いっぱいに収まる
    func testHomePairsATallPhotoInTheLargeSlot() throws {
        let rows = EditorialLayout.homeRows(try photos([0.75, 1.5, 1.5, 1.5, 1.5]))
        XCTAssertEqual(rows.map(\.photos.count), [2, 2, 1])
        let frames = PhotoRowLayout.frames(shape: rows[0].shape, width: 374, gap: 4)
        XCTAssertEqual(frames[0].height, frames[1].height)
        XCTAssertEqual(Double(frames[1].maxX), 374, accuracy: 0.001)
        XCTAssertEqual(Double(frames[1].width / frames[0].width), 2, accuracy: 0.001)
    }

    /// 縦長が1枚だけ残ったら、切らずに高さを抑える（9:16 をそのまま幅いっぱいにすると画面を超える）
    func testHomeCapsTheLastTallPhoto() throws {
        let row = try XCTUnwrap(EditorialLayout.homeRows(try photos([1.5, 1.5, 1.5, 0.5625])).last)
        XCTAssertEqual(row.photos.count, 1)
        let frame = PhotoRowLayout.frames(shape: row.shape, width: 374, gap: 4)[0]
        XCTAssertEqual(Double(frame.height), 374 * 1.25, accuracy: 0.001)
        XCTAssertEqual(Double(frame.width / frame.height), 0.5625, accuracy: 0.001)
        XCTAssertEqual(frame.minX, 0, "左に寄せる（相方が届いたときに動かない）")
    }

    /// 🔴 どの写真にも、いいねの丸（当たり 56×44）と上の印（高さ 32）が重ならずに入る
    func testHomeTilesHaveRoomForTheMarks() throws {
        for ratios in mixes() {
            for row in EditorialLayout.homeRows(try photos(ratios)) {
                for frame in PhotoRowLayout.frames(shape: row.shape, width: 359, gap: 4) {
                    XCTAssertGreaterThanOrEqual(Double(frame.width), 70, "\(ratios)")
                    XCTAssertGreaterThanOrEqual(Double(frame.height), 71, "\(ratios)")
                    // 狭い写真は印を2行に積む（札 40 + 複数枚 32 + いいね 44）
                    if frame.width < 120, frame.height < 116 { XCTFail("印が入らない \(frame) \(ratios)") }
                }
            }
        }
    }

    /// 縦横比の無い写真: 1枚なら 3:2、並べるなら正方形の枠（切って入れる）
    func testPhotosWithoutSizeUseTheFixedFrames() throws {
        let home = EditorialLayout.homeRows(try photos([nil, nil, nil]))
        XCTAssertEqual(home.map(\.ratios), [[1.5], [1, 1]])
        let list = EditorialLayout.listRows(try photos([nil, nil, nil, nil]))
        XCTAssertEqual(list.map(\.ratios), [[1.5], [1, 1, 1]])
    }

    // MARK: - 一覧

    /// 先頭が横長なら大きく1枚。あとは1段に2枚か3枚で、高さは約 175 以下
    func testListFillsRowsWithTwoOrThree() throws {
        let wide = EditorialLayout.listRows(try photos(Array(repeating: 1.5, count: 7)))
        XCTAssertEqual(wide.map(\.photos.count), [1, 2, 2, 2])
        let tall = EditorialLayout.listRows(try photos([1.5] + Array(repeating: 0.75, count: 6)))
        XCTAssertEqual(tall.map(\.photos.count), [1, 3, 3])
        for row in (wide + tall) where row.photos.count > 1 {
            XCTAssertLessThanOrEqual(row.height(width: 390, gap: 2), 176)
        }
        // 先頭が縦長なら、大きくせずに並べる
        XCTAssertEqual(EditorialLayout.listRows(try photos([0.75, 1.5, 1.5])).map(\.photos.count), [2, 1])
    }

    /// 最後の段が縦長1枚だけなら、高さを抑えて左に寄せる。横長は幅いっぱい
    func testListCapsTheLastSinglePhoto() throws {
        let tall = try XCTUnwrap(EditorialLayout.listRows(try photos([1.5, 0.67])).last)
        let frame = PhotoRowLayout.frames(shape: tall.shape, width: 390, gap: 2)[0]
        XCTAssertEqual(Double(frame.height), 312, accuracy: 0.001)
        XCTAssertEqual(frame.minX, 0)
        XCTAssertLessThan(Double(frame.width), 390)
        let wide = try XCTUnwrap(EditorialLayout.listRows(try photos([1.5, 1.2])).last)
        XCTAssertEqual(Double(PhotoRowLayout.frames(shape: wide.shape, width: 390, gap: 2)[0].width), 390, accuracy: 0.001)
    }

    /// 一部だけ分かっている写真を並べても、見込んだ高さに収まり、帯を置く空きが残る
    func testLeadingPhotosLeaveRoomForTheBand() throws {
        for ratios in mixes().prefix(16) {
            let all = try photos(ratios)
            for shown in 0...all.count {
                let fitted = EditorialLayout.leading(Array(all.prefix(shown)), leavingLastRowOf: all)
                XCTAssertEqual(fitted.map(\.id), all.prefix(fitted.count).map(\.id), "順番が変わった")
                guard !fitted.isEmpty else { continue }
                let left = EditorialLayout.listHeight(EditorialLayout.listRows(all))
                    - EditorialLayout.listHeight(EditorialLayout.listRows(fitted))
                XCTAssertGreaterThanOrEqual(left, 0.36, "\(shown)/\(all.count) \(ratios)")
            }
        }
        let wide = try photos(Array(repeating: 1.5, count: 9))
        XCTAssertEqual(EditorialLayout.leading(Array(wide.prefix(3)), leavingLastRowOf: wide).count, 3, "収まる写真まで隠した")
    }
}
