import XCTest
import SwiftUI
@testable import JourneyPhoto

/// 写真集の棚の押さえる・開く・閉じる（2026-12-08 owner 承認）と、開閉を軽くする控え（2026-11-24）。
/// 2026-12-08 に `TripBookshelfTests` から分けた
final class TripBookshelfMotionTests: XCTestCase, TripShelfFixture {

    /// 動きは「押さえると 8pt 浮く」と「離すと表紙が手前に大きくなり（0.2 秒）、最初の見開きに替わる（0.2 秒）」の2つだけ
    func testOpeningMotionMatchesTheProposal() {
        XCTAssertEqual(TripBookshelf.liftOffset, 8)
        XCTAssertEqual(TripBookMotion.coverGrowDuration, 0.2)
        XCTAssertEqual(TripBookMotion.spreadAt, 0.2)
        XCTAssertEqual(TripBookMotion.spreadDuration, 0.2)
        XCTAssertEqual(TripBookMotion.openTotal, TripBookMotion.spreadAt + TripBookMotion.spreadDuration, accuracy: 0.0001,
                       "見開きに替わり切る前に一冊の頁へ移る")
        XCTAssertEqual(TripBookMotion.closeTotal, 0.36, accuracy: 0.0001)
        XCTAssertEqual(TripBookMotion.coverWidth, 150)
        XCTAssertEqual(TripBookMotion.coverHeight, 200)
        XCTAssertEqual(TripBookMotion.spreadWidth, 300)
        // 背の所の表紙は背の高さに縮める（200〜220 の背は表紙と同じ高さ・大きくはしない）
        XCTAssertEqual(TripBookMotion.shelvedScale(spineHeight: 200), 1)
        XCTAssertEqual(TripBookMotion.shelvedScale(spineHeight: 100), 0.5)
        XCTAssertEqual(TripBookMotion.shelvedScale(spineHeight: 0), 0.1)
    }

    /// 🔴 動きを減らす設定: 押しても浮かず縁だけ出す（接地の影も変えない）。離すとすぐ一冊の頁を開く
    func testReduceMotionBranches() {
        // ふつう: 8pt 浮き、縁が出て、接地の影が薄くなる
        XCTAssertEqual(TripBookshelf.lift(lifted: true, reduceMotion: false), 8)
        XCTAssertEqual(TripBookshelf.ringShown(lifted: true), 1)
        XCTAssertEqual(TripBookshelf.footShown(lifted: true, reduceMotion: false), TripBookshelf.liftedFoot)
        XCTAssertFalse(TripBookshelf.opensAtOnce(reduceMotion: false))
        // 動きを減らす設定
        XCTAssertEqual(TripBookshelf.lift(lifted: true, reduceMotion: true), 0, "動きを減らす設定で浮いた")
        XCTAssertEqual(TripBookshelf.footShown(lifted: true, reduceMotion: true), 1, "浮かないのに接地の影が薄くなる")
        XCTAssertTrue(TripBookshelf.opensAtOnce(reduceMotion: true), "動きを減らす設定で表紙と見開きの動きを見せている")
        // 押していないとき
        XCTAssertEqual(TripBookshelf.lift(lifted: false, reduceMotion: false), 0)
        XCTAssertEqual(TripBookshelf.ringShown(lifted: false), 0)
        XCTAssertEqual(TripBookshelf.footShown(lifted: false, reduceMotion: false), 1)
    }

    /// 見開きは見えている所の中央より少し上。上下にはみ出さない
    func testStageCenterStaysOnScreen() {
        // 棚が見えている所の上から 300pt にあるとき、見えている高さ 800 の 45% = 360 → 棚の座標で 60
        XCTAssertEqual(TripBookMotion.stageCenterY(visibleHeight: 800, shelfTopInScroll: 300), 60, accuracy: 0.001)
        // 低い画面でも見開きの上端が見えている所の上に出ない
        let y = TripBookMotion.stageCenterY(visibleHeight: 300, shelfTopInScroll: 0)
        XCTAssertGreaterThanOrEqual(y - TripBookMotion.coverHeight / 2, TripBookMotion.stageMargin - 0.001)
    }

    /// 🔴 開く動き: 動かすのは位置・大きさ・透明度だけ（回す・めくる・はずむ・明るさは使わない）。質感は描き置き。
    /// 表紙と見開きは読み終えた絵だけで描き（読み込みの輪を出さない）、動いている間は棚にも一冊の頁にも押しが届かない。
    /// 動きを減らす設定ではすぐ開く。閉じると見開き → 表紙 → 背の所へ戻る
    func testOpeningIsLightAndSafe() throws {
        let stage = try source("Features/Trips/TripBookStage.swift")
        let shelf = try source("Features/Trips/TripShelf.swift")
        for word in ["rotation3DEffect", ".brightness(", "bounce", ".blur("] {
            XCTAssertFalse(stage.contains(word), "開く動きに \(word) を使っている")
        }
        let lift = try XCTUnwrap(shelf.range(of: "struct SpineLiftLook: ViewModifier {"))
        let liftBody = String(shelf[lift.lowerBound...].prefix(2200))
        XCTAssertFalse(liftBody.contains(".brightness("), "押さえた背の明るさを動かしている（描き置きを描き直す）")
        XCTAssertTrue(liftBody.contains(".offset(y: -CGFloat(TripBookshelf.lift(lifted: lifted, reduceMotion: reduceMotion)))"))
        XCTAssertTrue(liftBody.contains(".opacity(TripBookshelf.ringShown(lifted: lifted))"), "押した印の縁を透明度で出していない")
        XCTAssertTrue(liftBody.contains(".opacity(TripBookshelf.footShown(lifted: lifted, reduceMotion: reduceMotion))"))
        // 質感は描き置き（背1冊・壁・表紙・見開きを1枚の絵に）
        let spine = try XCTUnwrap(shelf.range(of: "struct BookSpine: View {"))
        XCTAssertTrue(String(shelf[spine.lowerBound...].prefix(1800)).contains(".shelfDrawingGroup()"), "背を1枚の絵にしていない")
        let wood = try source("Features/Trips/ShelfWood.swift")
        let wall = try declaration("struct ShelfWall: View {", in: wood)
        XCTAssertEqual(wall.components(separatedBy: ".shelfDrawingGroup()").count - 1, 1, "枠と奥の板と影を段ごとに1枚の絵にしていない")
        XCTAssertTrue(wall.contains("WoodGrainFill(horizontal: true)") && wall.contains("TripBookshelf.castOpacity"),
                      "枠と影が同じ絵に入っていない")
        XCTAssertFalse(wood.contains("struct ShelfFrame"), "枠を別の絵にしている（段ごとに絵が2枚になる）")
        XCTAssertEqual(wood.components(separatedBy: ".shelfDrawingGroup()").count - 1, 1, "木の部品の描き置きが1つでない")
        XCTAssertEqual(stage.components(separatedBy: ".drawingGroup()").count - 1, 2, "表紙と見開きを1枚の絵にしていない")
        // 表紙と見開きは控えに在る絵を `Image(uiImage:)` で描くだけ
        let face = try XCTUnwrap(stage.range(of: "struct BookCoverFace: View {"))
        let faceBody = String(stage[face.lowerBound...].prefix(2400))
        XCTAssertFalse(faceBody.contains("RemoteImage") || faceBody.contains("ProgressView") || faceBody.contains("LibraryThumbView"),
                       "表紙が開くたびに絵を読み直す")
        // 型の名前は分けて書く（検査 `check-swift-refs.js` は文字列の中の「型.関数(」もテストからの呼び出しと数える）
        let cache = "BookCover" + "Cache"
        // 離したらすぐ動き始める: 表紙を読み終えるのを待たず、控えに在るもの（大きな表紙 → 背の細い絵 → 月の色）で描き始め、
        // 大きな表紙が届いたら替える。長押しの表紙も同じ控えから
        let open0 = try XCTUnwrap(stage.range(of: "func open(_ book:"))
        let openHead = String(stage[open0.lowerBound...].prefix(2600))
        let startsAt = try XCTUnwrap(openHead.range(of: "stage = BookStageState("), "開き始めの形が無い")
        let loadsAt = try XCTUnwrap(openHead.range(of: "await \(cache).prepareOpen(book)"), "開くときに表紙を読んでいない")
        XCTAssertLessThan(startsAt.lowerBound, loadsAt.lowerBound, "表紙を読み終えるのを待ってから動き始めている")
        XCTAssertTrue(openHead.contains("let face = \(cache).openingFace(for: book)"))
        XCTAssertTrue(openHead.contains("self.stage?.image = cover"), "大きな表紙が届いても替えない")
        XCTAssertFalse(stage.contains("prepareOpen(book, wait:"), "読み終えるまで待つ処理が残っている")
        XCTAssertTrue(shelf.contains("BookCoverFace(book: book, image: \(cache).image(for: book), focusX: \(cache).focusX(for: book))"),
                      "長押しの表紙を控えから取っていない")
        XCTAssertTrue(shelf.contains("await \(cache).loadSpineArt(book)"), "背表紙が出たときに背の絵を作っていない")
        XCTAssertGreaterThanOrEqual(TripBookMotion.coverPixels, 512)
        // 閉じるときは逆の順（見開き → 表紙 → 背の所）
        let close = try XCTUnwrap(stage.range(of: "func close(arrived:"))
        let closeBody = String(stage[close.lowerBound...].prefix(1500))
        let back = try XCTUnwrap(closeBody.range(of: "model.stage?.phase = .cover"))
        let shelve = try XCTUnwrap(closeBody.range(of: "model.stage?.phase = .shelved"))
        XCTAssertLessThan(back.lowerBound, shelve.lowerBound, "見開きが表紙に戻る前に背の所へ帰している")
        // 開くときは表紙 → 見開き → 一冊の頁
        let open = try XCTUnwrap(stage.range(of: "func open(_ book:"))
        let openBody = String(stage[open.lowerBound...].prefix(3200))
        let cover = try XCTUnwrap(openBody.range(of: "model.stage?.phase = .cover"))
        let spread = try XCTUnwrap(openBody.range(of: "model.stage?.phase = .spread"))
        let push = try XCTUnwrap(openBody.range(of: "push()"))
        XCTAssertLessThan(cover.lowerBound, spread.lowerBound)
        XCTAssertLessThan(spread.lowerBound, push.lowerBound)
        // 動いている間の押し: 棚は本の層が止め、一冊の頁は広がり切るまで止める（下の頁に届かない）
        let opening = try XCTUnwrap(stage.range(of: "struct TripBookOpening: ViewModifier {"))
        let openingBody = String(stage[opening.lowerBound...].prefix(2000))
        XCTAssertTrue(openingBody.contains("if animated && settling {"), "広がっている間に下の頁が押せる")
        XCTAssertTrue(stage.contains("guard task == nil, stage == nil else { return }"), "動いている間に押すと二重に開く")
        XCTAssertTrue(shelf.contains("guard presented == nil, !stage.isBusy, stage.stage == nil else {"))
        // 動きを減らす設定ではすぐ開く（分かれ道は `opensAtOnce`）
        XCTAssertTrue(shelf.contains("if TripBookshelf.opensAtOnce(reduceMotion: reduceMotion) {\n            presented = book"),
                      "動きを減らす設定でも表紙と見開きの動きをしている")
        XCTAssertTrue(shelf.contains("TripBookOpening(book: book, namespace: bookSpace, animated: !reduceMotion)"))
        XCTAssertTrue(shelf.contains(".animation(reduceMotion ? nil : .easeOut(duration: TripBookshelf.liftDuration), value: lifted)"))
    }

    /// 見開きの右の頁は一冊の頁の頭と同じ値（題・期間）と、枚数・日数
    func testSpreadUsesTheBookHeadValues() throws {
        let book = TripBookshelf.book(try trip("s", year: 2026, month: 9, photos: 3, days: 3))
        XCTAssertEqual(book.period, "2026.09.10 — 09.12")
        let stage = try source("Features/Trips/TripBookStage.swift")
        let spread = try XCTUnwrap(stage.range(of: "struct BookSpread: View {"))
        let body = String(stage[spread.lowerBound...].prefix(3000))
        for part in ["Text(verbatim: book.period)", "Text(book.title)", "book.photoCount", "TripBook.daysLabel(book.days)"] {
            XCTAssertTrue(body.contains(part), "見開きの右の頁に \(part) が無い")
        }
        // 端末の旅は端末の期間の書き方
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!
        let device = TripBookshelf.book(LibraryTrip(id: "d", shots: [], start: start, end: start, days: [], center: nil,
                                                    timeZone: TimeZone(identifier: "Asia/Tokyo")!), name: nil)
        XCTAssertEqual(device.period, "2026.03.10")
    }

    /// 🔴 背表紙の当たりは背の幅＋間（隣と重ならない）。負の余白で広げない
    func testSpineHitAreaDoesNotOverlap() throws {
        let shelf = try source("Features/Trips/TripShelf.swift")
        let slot = try XCTUnwrap(shelf.range(of: "struct BookSpineSlot: View {"))
        let slotBody = String(shelf[slot.lowerBound...].prefix(1200))
        XCTAssertTrue(slotBody.contains(".padding(.horizontal, CGFloat(TripBookshelf.spineGap / 2))"))
        XCTAssertFalse(shelf.contains(".padding(.horizontal, -CGFloat(TripBookshelf.spineGap"), "負の余白で当たりを広げている（隣の背の当たりと重なる）")
        XCTAssertTrue(shelf.contains("HStack(alignment: .bottom, spacing: 0) {"), "背の間を当たりの外に空けている")
        XCTAssertTrue(shelf.contains("slots: row.map(\\.hitWidth)"))
        // 段の折り返しも当たりの幅で数える
        let widths = [40.0, 46, 44].map { $0 + TripBookshelf.spineGap }
        XCTAssertEqual(TripBookshelf.rows(widths: widths, available: 142, gap: 0), [[0, 1, 2]])
        XCTAssertEqual(TripBookshelf.rows(widths: widths, available: 141, gap: 0), [[0, 1], [2]])
    }

    /// たくさん: 入りきらない分は下の段へ（段ごとに棚板）。段の終わりには何も置かない
    func testManyBooksWrapToMoreRows() throws {
        let widths = (0..<10).map { TripBookshelf.hitWidth(photos: [22, 30, 24, 41, 12, 58, 46, 18, 9, 8][$0]) }
        let rows = TripBookshelf.rows(widths: widths, available: TripBookshelf.rowWidth(screen: 390), gap: 0)
        XCTAssertGreaterThan(rows.count, 1, "10冊が1段に詰まった")
        XCTAssertEqual(rows.flatMap { $0 }, Array(0..<10), "並びが崩れた")
        for row in rows {
            XCTAssertLessThanOrEqual(row.map { widths[$0] }.reduce(0, +), TripBookshelf.rowWidth(screen: 390))
        }
        let shelf = try source("Features/Trips/TripShelf.swift")
        XCTAssertTrue(shelf.contains("case .row(let row, let lastInYear):\n                        shelfRow(row)"), "段ごとに棚を作っていない")
        XCTAssertTrue(shelf.contains("ShelfCase(spines:"), "段を木の棚に並べていない")
        XCTAssertTrue(try declaration("struct ShelfCase<Books: View>: View {", in: try source("Features/Trips/ShelfWood.swift"))
                        .contains("ShelfPlank()"), "段に棚板が無い")
    }

    /// 空の棚: 点線の1冊と、今と同じ文と入口（自分の棚だけ）
    func testEmptyShelfShowsAGhostBook() throws {
        let shelf = try source("Features/Trips/TripShelf.swift") + source("Features/Trips/ShelfWood.swift")
        let list = try XCTUnwrap(shelf.range(of: "private var emptyShelf: some View {"))
        let body = String(shelf[list.lowerBound...].prefix(1200))
        let ghost = try XCTUnwrap(body.range(of: "EmptyShelfCase()"))
        let state = try XCTUnwrap(body.range(of: "EmptyState(icon: nil, title: L(\"まだ旅はありません\""))
        XCTAssertLessThan(ghost.lowerBound, state.lowerBound, "点線の1冊の棚が文の上に無い")
        XCTAssertTrue(shelf.contains("StrokeStyle(lineWidth: 1, dash: [4, 3])"), "空の1冊が点線でない")
        XCTAssertEqual(TripShelfList.explanation(isMine: true), L("同じ旅で撮った写真を2枚以上載せると、旅の記録が一冊できます",
                                                                  "Post two or more photos from the same trip to make a travel book"))
    }


    /// 🔴 背の県は旅が変わったときだけ引く。同じ旅なら前の一冊を返し、変わった旅だけ作り直し、棚から消えた旅は落とす
    func testBookMemoResolvesPrefectureOnlyWhenTripChanges() throws {
        let memo = TripBookshelf.BookMemo()
        let a = try trip("a", year: 2026, month: 9), b = try trip("b", year: 2025, month: 4, photos: 3)
        let device = LibraryTrip(id: "d", shots: [], start: Date(), end: Date(), days: [], center: nil, timeZone: .current)
        let first = memo.books(posted: [a, b], device: [device], names: ["d": "函館"])
        XCTAssertEqual(first.map(\.id), ["posted-a", "posted-b", "device-d"])
        XCTAssertEqual(memo.builtCount, 3)
        // 描き直し（開く・閉じるでマイページが作り直される）: 何も引き直さない
        let again = memo.books(posted: [a, b], device: [device], names: ["d": "函館"])
        XCTAssertEqual(memo.builtCount, 3, "同じ旅なのに背の県を引き直した（動きの最中に重い計算が走る）")
        XCTAssertEqual(again.map(\.spineText), first.map(\.spineText))
        // 旅が変わった（写真が増えた）・地名が分かった: その一冊だけ作り直す
        let b2 = try trip("b", year: 2025, month: 4, photos: 4)
        _ = memo.books(posted: [a, b2], device: [device], names: ["d": "函館市"])
        XCTAssertEqual(memo.builtCount, 5)
        // 中身は直に作ったものと同じ
        let direct = TripBookshelf.book(b2)
        XCTAssertEqual(memo.books(posted: [b2], device: [], names: [:]).first?.photoCount, direct.photoCount)
        XCTAssertEqual(memo.builtCount, 5)
        // 消えた旅は控えから落ちる（戻ってきたら作り直す）
        _ = memo.books(posted: [a], device: [], names: [:])
        XCTAssertEqual(memo.builtCount, 6, "棚から消えた旅を控えに持ち続けている")
    }

    /// 作り方の呼ばれ方を控える（主の糸の外から書くので鍵を掛ける）
    private final class BuildRecord: @unchecked Sendable {
        private let lock = NSLock()
        private var calls: [Bool] = []
        var onMain: [Bool] { lock.withLock { calls } }
        func add(onMain: Bool) { lock.withLock { calls.append(onMain) } }
    }

    /// 🔴 本棚の一冊は主の糸の外で1回だけ作る（札 #857）。前は棚の `body` で作り、本棚が出る直前に主の糸が
    /// 126〜168ms 塞がっていた（Mac run 2242・2243 の `books`）。画面（主の糸）から呼んでも、作るのは外
    @MainActor
    func testShelfBooksAreMadeOnceOffTheMainThread() async throws {
        let input = TripShelfList.ShelfInput(posted: [try trip("a", year: 2026, month: 9)], device: [], names: [:])
        let record = BuildRecord()
        let made = await TripShelfList.makeBooks(input, memo: TripBookshelf.BookMemo()) { input, memo in
            record.add(onMain: Thread.isMainThread)
            return memo.books(posted: input.posted, device: input.device, names: input.names)
        }
        XCTAssertEqual(made.map(\.id), ["posted-a"])
        XCTAssertEqual(record.onMain, [false], "一冊を主の糸で作っている（または2回以上作った）")
    }

    /// 既定の作り方は控え（`BookMemo`）を通す。同じ旅でもう一度呼んでも県を引き直さない
    @MainActor
    func testShelfBooksDefaultMakerGoesThroughTheMemo() async throws {
        let input = TripShelfList.ShelfInput(posted: [try trip("a", year: 2026, month: 9), try trip("b", year: 2025, month: 4)],
                                             device: [], names: [:])
        let memo = TripBookshelf.BookMemo()
        let first = await TripShelfList.makeBooks(input, memo: memo)
        let again = await TripShelfList.makeBooks(input, memo: memo)
        XCTAssertEqual(first.map(\.id), ["posted-a", "posted-b"])
        XCTAssertEqual(again, first)
        XCTAssertEqual(memo.builtCount, 2, "同じ旅なのに背の県を引き直した")
    }

    /// 🔴 控えは主の糸の外から呼ぶので、同時に呼ばれても壊れない（同じ旅は1回だけ作る）
    func testBookMemoIsSafeAcrossThreads() throws {
        let trips = try (0..<6).map { try trip("t\($0)", year: 2026, month: $0 + 1) }
        let memo = TripBookshelf.BookMemo()
        let results = BuildRecord()
        DispatchQueue.concurrentPerform(iterations: 24) { _ in
            let made = memo.books(posted: trips, device: [], names: [:])
            results.add(onMain: made.count == trips.count)
        }
        XCTAssertEqual(results.onMain, Array(repeating: true, count: 24))
        // 作っている間は鍵を持たないので、同時に呼ばれた回は同じ旅を重ねて作りうる。書き戻したあとは控えから返す
        XCTAssertGreaterThanOrEqual(memo.builtCount, trips.count)
        let settled = memo.builtCount
        XCTAssertEqual(memo.cachedBooks(posted: trips, device: [], names: [:])?.count, trips.count, "書き戻した控えが壊れた")
        _ = memo.books(posted: trips, device: [], names: [:])
        XCTAssertEqual(memo.builtCount, settled, "控えにある旅を作り直した")
    }

    /// 🔴 ログアウトで自分の棚の控えを空にする（次の人に前の人の旅の題・県・期間を残さない）
    func testBookMemoClearForgetsEveryBook() throws {
        let memo = TripBookshelf.BookMemo()
        let a = try trip("a", year: 2026, month: 9)
        _ = memo.books(posted: [a], device: [], names: [:])
        XCTAssertNotNil(memo.cachedBooks(posted: [a], device: [], names: [:]))
        memo.clear()
        XCTAssertNil(memo.cachedBooks(posted: [a], device: [], names: [:]), "ログアウトのあとも前の人の一冊が控えにある")
    }

    /// 🔴 ログアウト（`clear`）の前に写して外で作っていた一冊は、空にした控えへ書き戻さない（確かめ役の指摘 2026-12-11）
    func testBookMemoDropsWriteBackFromBeforeClear() throws {
        let memo = TripBookshelf.BookMemo()
        let a = try trip("a", year: 2026, month: 9)
        let start = memo.snapshot()
        let made = memo.build(posted: [a], device: [], names: [:], from: start)
        memo.clear()
        XCTAssertFalse(memo.commit(made, over: start), "ログアウトの前の一冊を書き戻した")
        XCTAssertNil(memo.cachedBooks(posted: [a], device: [], names: [:]), "前の人の一冊が控えに戻った")
        XCTAssertEqual(memo.builtCount, 0)
        // ログアウトのあとに写した回は書ける
        let again = memo.snapshot()
        XCTAssertTrue(memo.commit(memo.build(posted: [a], device: [], names: [:], from: again), over: again))
        XCTAssertNotNil(memo.cachedBooks(posted: [a], device: [], names: [:]))
    }

    /// 🔴 先に始めた回が遅れて終わっても、あとから始めた回の新しい一冊を控えから落とさない（札 #857）。
    /// 落とすと、棚を開き直したときに控えに無く、骨組みに戻って県を引き直す
    func testBookMemoKeepsNewerBooksWhenAnOlderBuildEndsLate() throws {
        let memo = TripBookshelf.BookMemo()
        let old = try trip("a", year: 2026, month: 9), new = try trip("a", year: 2026, month: 9, photos: 3)
        let added = try trip("b", year: 2026, month: 10)
        let early = memo.snapshot()
        let late = memo.snapshot()
        let earlyMade = memo.build(posted: [old], device: [], names: [:], from: early)
        let lateMade = memo.build(posted: [new, added], device: [], names: [:], from: late)
        XCTAssertTrue(memo.commit(lateMade, over: late))
        XCTAssertFalse(memo.commit(earlyMade, over: early), "遅れて終わった古い回が、新しい控えを上書きした")
        XCTAssertEqual(memo.cachedBooks(posted: [new, added], device: [], names: [:]), lateMade.books, "新しい一冊が控えから落ちた")
        XCTAssertNil(memo.cachedBooks(posted: [old], device: [], names: [:]), "古い一冊が控えに戻った")
        XCTAssertEqual(memo.builtCount, 2)
        // 始めた順に終わる、ふつうの流れでは、どちらも書ける
        let next = memo.snapshot(), last = memo.snapshot()
        XCTAssertTrue(memo.commit(memo.build(posted: [new], device: [], names: [:], from: next), over: next))
        XCTAssertTrue(memo.commit(memo.build(posted: [new, added], device: [], names: [:], from: last), over: last))
        XCTAssertNotNil(memo.cachedBooks(posted: [new, added], device: [], names: [:]))
    }

    /// 🔴 一冊を開いたまま旅が変わっても（写真の URL を取り直した、いいねの数が変わった）、棚の出し方は同じ「棚」のまま
    /// （確かめ役の指摘 2026-12-10）。控えにある時も、作り直している間の前の棚も、同じ1つの枝（`.shelf`）で出す。
    /// 枝が替わると本棚（`TripBookshelfView`）が組み直され、開いていた一冊（`presented`）が閉じる
    func testShelfStaysOneBranchWhileTripsChange() throws {
        let before = [TripBookshelf.book(try trip("a", year: 2026, month: 9))]
        let changed = TripShelfList.ShelfInput(posted: [try trip("a", year: 2026, month: 9, photos: 3)], device: [], names: [:])
        // 控えにある → 旅が変わって控えに無い（前の棚で待つ） → 作り終えた（控えにある）: どれも .shelf
        let steps: [TripShelfList.Content] = [
            TripShelfList.content(input: changed, cached: before, built: before),
            TripShelfList.content(input: changed, cached: nil, built: before),
            TripShelfList.content(input: changed, cached: nil, built: before.map { $0 }),
        ]
        for step in steps {
            guard case .shelf = step else { return XCTFail("旅が変わる途中で棚でない出し方（\(step)）に替わった") }
        }
        XCTAssertEqual(TripShelfList.content(input: changed, cached: nil, built: nil), .loading, "初めの一冊を作っている間は骨組み")
        XCTAssertEqual(TripShelfList.content(input: TripShelfList.ShelfInput(posted: [], device: [], names: [:]), cached: before, built: before),
                       .empty, "旅が無いのに棚を出した")
    }

    /// 年ごとの段は、一冊か棚の幅が変わったときだけ並べ直す（開く・閉じる・押さえるたびに全冊を並べ替えない）。答えは直に作ったものと同じ
    @MainActor
    func testShelfLinesAreMemoizedByBooksAndWidth() throws {
        typealias Shelf = TripBookshelfView<EmptyView>
        let books = [TripBookshelf.book(try trip("a", year: 2026, month: 9)), TripBookshelf.book(try trip("b", year: 2025, month: 4))]
        let memo = DerivedMemo<Shelf.LinesKey, [TripBookshelf.ShelfLine]>()
        let first = Shelf.shelfLines(books, width: 390, memo: memo)
        XCTAssertEqual(first.map(\.id),
                       TripBookshelf.lines(TripBookshelf.shelves(books), rowWidth: TripBookshelf.rowWidth(screen: 390)).map(\.id))
        _ = Shelf.shelfLines(books, width: 390, memo: memo)
        XCTAssertEqual(memo.computeCount, 1, "同じ一冊と幅なのに並べ直した")
        _ = Shelf.shelfLines(books, width: 430, memo: memo)
        _ = Shelf.shelfLines(Array(books.prefix(1)), width: 430, memo: memo)
        XCTAssertEqual(memo.computeCount, 3, "幅か一冊が変わったのに並べ直していない")
    }

    /// 🔴 背の絵の現れ方は描き置きの外で重ねる（札 #857）。止まっているときはいつも1冊1枚の描き置き。
    /// 絵が現れている間だけ、無地の背の上に絵の背を重ねる（描き置きの中の透明度を動かさない）
    func testSpineLayersStayOneDrawingWhenSettled() {
        XCTAssertTrue(TripBookshelf.spineLayers(hasArt: false, arriving: false) == (plain: true, art: false), "絵の無い背")
        XCTAssertTrue(TripBookshelf.spineLayers(hasArt: true, arriving: true) == (plain: true, art: true), "現れている間は無地の上に重ねる")
        XCTAssertTrue(TripBookshelf.spineLayers(hasArt: true, arriving: false) == (plain: false, art: true), "現れ終えたら絵の背だけ")
        // 読む前に「現れている」が立っても、絵が無ければ無地だけ
        XCTAssertTrue(TripBookshelf.spineLayers(hasArt: false, arriving: true) == (plain: true, art: false))
    }

    /// 🔴 先に作っておいた控え（`BookMemo.mine`・マイページが写真を読み終えたとき）があれば、棚はそこから出すだけ（札 #857）。
    /// 控えを見るだけでは作らない。1冊でも変わっていれば nil（棚は主の糸の外で作り直す）
    func testCachedBooksServeTheWarmMemoWithoutBuilding() throws {
        let memo = TripBookshelf.BookMemo()
        let a = try trip("a", year: 2026, month: 9), b = try trip("b", year: 2025, month: 4)
        XCTAssertNil(memo.cachedBooks(posted: [a], device: [], names: [:]), "作る前から控えにある")
        let made = memo.books(posted: [a, b], device: [], names: [:])
        XCTAssertEqual(memo.cachedBooks(posted: [a, b], device: [], names: [:]), made)
        XCTAssertEqual(memo.cachedBooks(posted: [b], device: [], names: [:])?.map(\.id), ["posted-b"])
        XCTAssertNil(memo.cachedBooks(posted: [a, try trip("b", year: 2025, month: 4, photos: 3)], device: [], names: [:]),
                     "変わった旅を古い一冊で出した")
        let device = LibraryTrip(id: "d", shots: [], start: Date(), end: Date(), days: [], center: nil, timeZone: .current)
        XCTAssertNil(memo.cachedBooks(posted: [a], device: [device], names: [:]), "作っていない端末の旅を出した")
        XCTAssertEqual(memo.builtCount, 2, "控えを見ただけで作った")
    }

    /// 🔴 木目の絵は主の糸の外で先に作れる（札 #857）。本棚を初めて描く1コマで、約1万8千の升を塗らない
    @MainActor
    func testWoodGrainIsPreparedOffTheMainThread() async {
        // `static let`（アプリで1回だけ）に頼らず、作る関数を直に呼ぶ。外の糸で呼べば外で作り、主の糸で呼べば主で作る（値の意味の確かめ）
        let off = await OffMain.run { WoodGrain.makeTiles() }
        XCTAssertFalse(off.madeOnMain, "メインの外で呼んだのに主の糸で作った")
        let onMain = WoodGrain.makeTiles()
        XCTAssertTrue(onMain.madeOnMain)
        // 同じ描き方（大きさが同じ）
        XCTAssertEqual(off.vertical.size, onMain.vertical.size)
        XCTAssertEqual(off.horizontal.size, onMain.horizontal.size)
        XCTAssertEqual(TripBookshelf.woodProbe(milliseconds: 12, onMain: false), "12off")
        XCTAssertTrue(TripBookshelf.buildProbeLine(alive: 1, built: 1, arts: 0, wood: "12off").hasSuffix(";wood=12off"))
    }

    /// 塞がりの記録の書き方（本棚が出てからの ms と塞がった ms。背の絵が届いた時刻は art）。50ms 未満は記録しない
    func testStallTrailEntries() {
        XCTAssertEqual(TripBookshelf.trailEntry(atMs: 120, stallMs: 340), "+120:340")
        XCTAssertEqual(TripBookshelf.trailEntry(atMs: 300, stallMs: nil), "+300:art")
        XCTAssertTrue(TripBookshelf.recordsStall(50))
        XCTAssertFalse(TripBookshelf.recordsStall(49))
        XCTAssertTrue(TripBookshelf.buildProbeLine(alive: 1, built: 1, arts: 0, trail: "+0:120,+300:art").hasSuffix(";books=0;trail=+0:120,+300:art"))
        XCTAssertFalse(TripBookshelf.buildProbeLine(alive: 1, built: 1, arts: 0).contains("trail"))
    }

    /// 棚の作り直しの鍵: 旅・端末の旅・地名のどれかが変わったときだけ
    func testShelfInputChangesOnlyWithTrips() throws {
        let a = try trip("a", year: 2026, month: 9)
        let base = TripShelfList.ShelfInput(posted: [a], device: [], names: [:])
        XCTAssertEqual(base, TripShelfList.ShelfInput(posted: [a], device: [], names: [:]))
        XCTAssertNotEqual(base, TripShelfList.ShelfInput(posted: [a], device: [], names: ["d": "函館"]))
        XCTAssertNotEqual(base, TripShelfList.ShelfInput(posted: [try trip("a", year: 2026, month: 9, photos: 3)], device: [], names: [:]))
        XCTAssertTrue(TripShelfList.ShelfInput(posted: [], device: [], names: [:]).isEmpty)
        XCTAssertFalse(base.isEmpty)
    }

    /// 🔴 棚は一冊を `body` で毎回作らない（控えを通す）。背表紙は「どれを出しているか」だけを見張る
    func testShelfDoesNotRebuildOnEveryMotionStep() throws {
        let shelf = try source("Features/Trips/TripShelf.swift")
        let stage = try source("Features/Trips/TripBookStage.swift")
        XCTAssertTrue(shelf.contains("@State private var memo = TripBookshelf.BookMemo()"))
        XCTAssertFalse(shelf.contains("trips.map(TripBookshelf.book)"), "棚の body で毎回すべての旅の県を引いている")
        // 背表紙は段取り（stage）を見張らない
        let slot = try XCTUnwrap(shelf.range(of: "struct BookSpineSlot: View {"))
        let slotBody = String(shelf[slot.lowerBound...].prefix(900))
        XCTAssertTrue(slotBody.contains("@ObservedObject var hider: BookSpineHider"))
        XCTAssertFalse(slotBody.contains("BookStageModel"), "背表紙が開く・閉じるの1段ずつで作り直される")
        XCTAssertTrue(slotBody.contains(".equatable()"))
        // 印が変わるのは出すときと戻し終えたときだけ
        XCTAssertEqual(stage.components(separatedBy: "hider.hide(book.id)").count - 1, 1)
        // 表紙と見開き: 動きの1段ずつで作り直すのは位置・大きさ・透明度だけ（中身は1枚の絵のまま）
        XCTAssertFalse(stage.contains("Animatable"), "表紙や見開きを毎フレーム組み直している")
        // 一冊の頁: 広がる間は控えの表紙、大きな写真とカードは開き切ってから
        let book = try source("Features/Trips/TripBookView.swift")
        let cache = "BookCover" + "Cache"
        XCTAssertTrue(book.contains("TripBookCoverPhoto(cover: cover, quick: quick)"))
        XCTAssertTrue(book.contains("let quick = \(cache).image(posted: book)"))
        XCTAssertFalse(book.contains("RemoteImage(url: cover.detailImageURL"), "広がっている間に大きな表紙を読んで展開している")
        let task = try XCTUnwrap(book.range(of: "cardOwner = auth.userId"))
        XCTAssertTrue(String(book[task.lowerBound...].prefix(400)).contains("TripBookMotion.openTotal"),
                      "開く動きの間に共有のカードを作っている")
    }

    /// 背の見た目の値: 同じ一冊は同じ、背の字・窓の表紙が変われば違う（違えば背を描き直す）
    func testSpineLookChangesOnlyWithWhatIsDrawn() throws {
        let a = TripBookshelf.book(try trip("a", year: 2026, month: 9))
        XCTAssertEqual(TripBookshelf.SpineLook(a), TripBookshelf.SpineLook(TripBookshelf.book(try trip("a", year: 2026, month: 9))))
        XCTAssertNotEqual(TripBookshelf.SpineLook(a), TripBookshelf.SpineLook(TripBookshelf.book(try trip("a", year: 2026, month: 10))))
        XCTAssertNotEqual(TripBookshelf.SpineLook(a), TripBookshelf.SpineLook(TripBookshelf.book(try trip("a", year: 2026, month: 9, photos: 40))))
        var other = a
        other.prefecture = "富山"
        XCTAssertNotEqual(TripBookshelf.SpineLook(a), TripBookshelf.SpineLook(other), "背の字が変わったのに描き直さない")
    }

    /// 決まった大きさの表紙・見開き・背の字は、大きな文字の設定でも Large で止める（はみ出さない）。押した印の縁は内側に描く
    func testFixedBookPartsCapDynamicType() throws {
        let stage = try source("Features/Trips/TripBookStage.swift")
        let shelf = try source("Features/Trips/TripShelf.swift")
        for name in ["struct BookCoverFace: View {", "struct BookSpread: View {"] {
            XCTAssertTrue(try declaration(name, in: stage).contains(".dynamicTypeSize(...DynamicTypeSize.large)"), "\(name) の字が大きな文字で伸びる")
        }
        let lettering = try declaration("struct SpineLettering: View {", in: shelf)
        XCTAssertTrue(lettering.contains(".dynamicTypeSize(...DynamicTypeSize.large)"))
        XCTAssertTrue(lettering.contains("JPFont.number(TripBookshelf.monthDigitSize"), "英語の月の数字が字の段の数字でない")
        let lift = try declaration("struct SpineLiftLook: ViewModifier {", in: shelf)
        XCTAssertTrue(lift.contains(".strokeBorder("), "縁を線の真ん中で描いている（案は内側）")
        XCTAssertFalse(lift.contains(".stroke("))
    }

    /// 🔴 大きな表紙は、押さえ（長押しの判定が始まった）か、ずらしで替わったときに読む。縦に送るために指を置いただけでは読まない。
    /// 同じ本は束ねる
    func testCoverLoadsOnHoldNotOnTouch() throws {
        let shelf = try source("Features/Trips/TripShelf.swift")
        let catcher = try source("Features/Trips/SpineSlideCatcher.swift")
        XCTAssertFalse(catcher.contains("onTouch"), "指が触れただけで表紙を読む")
        XCTAssertFalse(shelf.contains("onTouch"))
        let cache = "BookCover" + "Cache"
        let lift = try XCTUnwrap(shelf.range(of: "onLift: { index in"))
        XCTAssertTrue(String(shelf[lift.lowerBound...].prefix(700)).contains("if let book { Task { await \(cache).prepareOpen(book) } }"),
                      "押さえ・ずらしで表紙を読んでいない")
        let stage = try source("Features/Trips/TripBookStage.swift")
        let prepare = try declaration("static func prepareOpen(_ book: TripBookshelf.Book) async {", in: stage)
        XCTAssertTrue(prepare.contains("if let running = opening[id] { return await running.value }"), "同じ本を2回読む")
    }

    /// 🔴 見えている段だけ組む: 事実取りの1行の書き方と読み方（UI テスト `testPhotobookShelfBuildsOnlyVisibleRows` が使う）
    func testBuildProbeLine() throws {
        let line = TripBookshelf.buildProbeLine(alive: 12, built: 30, arts: 25, stall: 420)
        XCTAssertEqual(line, "alive=12;built=30;arts=25;stall=420;books=0")
        XCTAssertEqual(TripBookshelf.probeNumber("stall", in: line), 420)
        // 主の糸の塞がり: 16ms ごとの時計が 0.5 秒たって起きたら 484ms。予定どおりなら 0
        XCTAssertEqual(TripBookshelf.stallMilliseconds(gap: 0.5, interval: 0.016), 484)
        XCTAssertEqual(TripBookshelf.stallMilliseconds(gap: 0.010, interval: 0.016), 0)
        XCTAssertEqual(TripBookshelf.probeNumber("alive", in: line), 12)
        XCTAssertEqual(TripBookshelf.probeNumber("arts", in: line), 25)
        XCTAssertNil(TripBookshelf.probeNumber("alive", in: "-"))
        let shelf = try source("Features/Trips/TripShelf.swift")
        XCTAssertTrue(shelf.contains("LazyVStack(alignment: .leading, spacing: 0) {\n                ForEach(lines) { line in"),
                      "段を1つの並びで見えている所だけ組んでいない")
        // 一冊を開く `navigationDestination` と表紙の層は、lazy でない外側の入れ物に付ける（Mac run 2224: 根を LazyVStack にして開かなくなった）
        let view = try declaration("struct TripBookshelfView<Opened: View>: View {", in: shelf)
        let outer = try XCTUnwrap(view.range(of: "        VStack(alignment: .leading, spacing: 0) {\n            LazyVStack("), "根が lazy な入れ物")
        let destination = try XCTUnwrap(view.range(of: ".navigationDestination(item: $presented)"))
        XCTAssertLessThan(outer.lowerBound, destination.lowerBound)
    }

    /// 🔴 年の見出しと段を1つの並びにする（年ごとに分けると、1年が1段の棚で後回しにできる段が無い・Mac run 2222）
    func testShelfLinesAreOneFlatList() throws {
        let trips = try (0..<12).map { try trip("t\($0)", year: 2026 - $0 / 2, month: 10 - $0 % 2, photos: 30) }
        let shelves = TripBookshelf.shelves(trips.map(TripBookshelf.book))
        let lines = TripBookshelf.lines(shelves, rowWidth: TripBookshelf.rowWidth(screen: 390))
        XCTAssertEqual(lines.count, 6 * 2, "1年ごとに見出し1つと段1つ")
        XCTAssertEqual(Set(lines.map(\.id)).count, lines.count, "行の id が重なる")
        var books = 0
        for line in lines {
            if case .row(let row, let last) = line.kind {
                books += row.count
                XCTAssertTrue(last)
            }
        }
        XCTAssertEqual(books, 12, "並べた本の数が合わない")
        // 1年に段が2つあれば、最後の段だけが年の終わり
        let many = try (0..<10).map { try trip("m\($0)", year: 2026, month: 1 + $0, photos: 60) }
        let wide = TripBookshelf.lines(TripBookshelf.shelves(many.map(TripBookshelf.book)), rowWidth: TripBookshelf.rowWidth(screen: 390))
        let lasts = wide.compactMap { line -> Bool? in if case .row(_, let last) = line.kind { return last } else { return nil } }
        XCTAssertGreaterThan(lasts.count, 1)
        XCTAssertEqual(lasts.filter { $0 }.count, 1)
        XCTAssertEqual(lasts.last, true)
    }

    /// 押さえてずらして開く道の事実取り（Mac run 2226・2回目の外れ）: 押さえた背・ずらした先・開こうとした本・止めた理由・開く先に入った本を
    /// 1行に出す。棚は開く前後で値を書く
    func testSlideProbeLineCarriesTheOpenPath() throws {
        let line = TripBookshelf.probeLine(began: 0.3, moved: 0.4, ended: 0.9, travelled: 52, cancels: 0, opened: 1, decided: true,
                                           received: 1, lifted: 0, target: 1, opening: "posted-a", blocked: nil,
                                           presented: "posted-a", skipped: 0, liftBlocked: 0)
        for part in ["began=300", "lifted=0", "target=1", "opening=posted-a", "blocked=-", "presented=posted-a", "skipped=0",
                     "liftBlocked=0"] {
            XCTAssertTrue(line.contains(part), "\(part) が無い: \(line)")
        }
        let shelf = try source("Features/Trips/TripShelf.swift")
        XCTAssertTrue(shelf.contains("SpineSlideProbe.note { $0.opening = book.id }"), "開こうとした本を書いていない")
        XCTAssertTrue(shelf.contains("if let new {\n                SpineSlideProbe.note { $0.presented = new.id }"), "開く先に入った本を書いていない")
        // 見えない要素は画面の根に1つだけ（棚の中に置くと、一冊の頁へ移ったときに消える・Mac run 2231）
        XCTAssertFalse(shelf.contains("ProbeView()"), "事実取りを棚の中に置いている")
        let root = try source("App/RootView.swift")
        XCTAssertTrue(root.contains("if PreviewSession.pullProbe { ShelfProbeView() }"), "事実取りが画面の根に無い")
        let catcher = try source("Features/Trips/SpineSlideCatcher.swift")
        let view = try declaration("struct ShelfProbeView: View {", in: catcher)
        XCTAssertTrue(view.contains(".frame(width: 2, height: 2)"), "大きさが 0 に近い")
        XCTAssertEqual(view.components(separatedBy: ".accessibilityIdentifier(").count - 1, 1, "要素が1つでない")
    }

    /// 🔴 押していた秒は、指が触れた時刻と離した時刻の差で測る（Mac run 2228: 主の糸が重いと処理が遅れ、すぐ押した指を長押しと数えて
    /// 開かなかった）。処理した時刻（`CACurrentMediaTime()`）で開くかを決めない
    func testPressIsMeasuredByTouchTimes() throws {
        // 0.12 秒押して離した指は、処理が 0.6 秒遅れても 0.12 秒
        XCTAssertEqual(TripBookshelf.pressedSeconds(down: 100.0, up: 100.12, now: 100.72), 0.12, accuracy: 0.0001)
        XCTAssertTrue(TripBookshelf.tapOpens(pressedSeconds: TripBookshelf.pressedSeconds(down: 100.0, up: 100.12, now: 100.72)))
        XCTAssertTrue(TripBookshelf.releaseOpens(heldSeconds: TripBookshelf.pressedSeconds(down: 100.0, up: 100.12, now: 100.72),
                                                 travelled: 2), "すぐ離した指が、遅れて始まった押さえで開かない")
        // 離した時刻がまだ無ければ、いままで
        XCTAssertEqual(TripBookshelf.pressedSeconds(down: 100.0, up: nil, now: 100.4), 0.4, accuracy: 0.0001)
        XCTAssertEqual(TripBookshelf.pressedSeconds(down: 100.0, up: 99.0, now: 100.4), 0, "負の秒")
        let catcher = try source("Features/Trips/SpineSlideCatcher.swift")
        XCTAssertTrue(catcher.contains("let held = recognizer.pressedSeconds"))
        XCTAssertTrue(catcher.contains("let pressed = hold.pressedSeconds"))
        XCTAssertFalse(catcher.contains("CACurrentMediaTime() - touchDownTime"), "処理した時刻で押した時間を測っている")
        XCTAssertTrue(catcher.contains("downStamp = touch.timestamp"))
    }

    /// 🔴 取り消された開く・閉じる仕事は、先へ進まず（一冊の頁へ移らない）、新しい仕事の印（`task`）を消さない（Mac run 2228）
    func testCancelledStageWorkStops() throws {
        let stage = try source("Features/Trips/TripBookStage.swift")
        let run = try declaration("private func run(_ work:", in: stage)
        XCTAssertTrue(run.contains("if self.taskNumber == number { self.task = nil }"), "古い仕事が新しい仕事の印を消す")
        XCTAssertTrue(run.contains("return self.taskNumber == number && !Task.isCancelled"))
        let open = try declaration("    func open(_ book: TripBookshelf.Book, holds: Bool = false", in: stage)
        let push = try XCTUnwrap(open.range(of: "push()"))
        let guardBefore = try XCTUnwrap(open.range(of: "guard isCurrent(), !holds else { return }"))
        XCTAssertLessThan(guardBefore.lowerBound, push.lowerBound, "取り消された後も一冊の頁へ移る")
        for phase in ["\"shelved\"", "\"cover\"", "\"spread\"", "\"pushed\"", "\"closing\"", "\"idle\""] {
            XCTAssertTrue(stage.contains("notePhase(\(phase))"), "段階 \(phase) を事実取りに出していない")
        }
        let line = TripBookshelf.probeLine(began: nil, moved: nil, ended: nil, travelled: 0, cancels: 0, opened: nil, decided: nil,
                                           pressed: 0.12, stage: "spread")
        XCTAssertTrue(line.contains(";pressed=120;stage=spread;"), line)
    }

    /// 🔴 押さえの始まりも指の時刻で決める（Mac run 2233: 時計が遅れ、0.4 秒押さえてからずらした指が「動いた」で失敗した）
    func testHoldBeginsByTouchTimeEvenIfTheClockIsLate() throws {
        // 時計が遅れても、触れてから 0.28 秒以上たって動いた指は、動いた量にかかわらず始まる
        XCTAssertEqual(TripBookshelf.holdStep(elapsed: 0.402, travelled: 0), .begin)
        XCTAssertEqual(TripBookshelf.holdStep(elapsed: 0.47, travelled: 40), .begin, "時計が遅れた間に動いた指を失敗にした")
        XCTAssertEqual(TripBookshelf.holdStep(elapsed: TripBookshelf.holdSeconds, travelled: 200), .begin)
        // 差が足りないまま動いた指は失敗（送り・払いの指）。動いていなければ、まだ決めない
        XCTAssertEqual(TripBookshelf.holdStep(elapsed: 0.15, travelled: 11), .fail)
        XCTAssertEqual(TripBookshelf.holdStep(elapsed: 0.27, travelled: 40), .fail)
        XCTAssertEqual(TripBookshelf.holdStep(elapsed: 0.15, travelled: 4), .wait)
        let catcher = try source("Features/Trips/SpineSlideCatcher.swift")
        XCTAssertTrue(catcher.contains("switch TripBookshelf.holdStep(elapsed: touch.timestamp - downStamp, travelled: travelled) {"),
                      "動いた指の時刻で始まりを決めていない")
        XCTAssertTrue(catcher.contains("slide = TripBookshelf.Slide(start: target(atWindow: recognizer.startPoint))"),
                      "動いた所で始まったときに、触れた背ではなく指の今の所の背を浮かせる")
    }

    /// 🔴 どの押し方でも、押さえの時計が鳴ったかどうかで、開く・開かないが変わらない（2026-12-09・時計は主の糸の重さで遅れる）。
    /// 0.1・0.3・0.45 秒は開き、0.6 秒（長押しのメニューの時間を過ぎた）は開かない
    func testReleaseDoesNotDependOnTheClock() throws {
        let expected: [(seconds: Double, opens: Bool)] = [(0.1, true), (0.3, true), (0.45, true), (0.6, false)]
        for press in expected {
            let rang = TripBookshelf.pressOpens(pressedSeconds: press.seconds, travelled: 0, holdBegan: true)
            let late = TripBookshelf.pressOpens(pressedSeconds: press.seconds, travelled: 0, holdBegan: false)
            XCTAssertEqual(rang, late, "\(press.seconds) 秒の押しで、時計が鳴った回（\(rang)）と鳴らなかった回（\(late)）が違う")
            XCTAssertEqual(late, press.opens, "\(press.seconds) 秒の押し")
        }
        // ずらして離した指は、長く押していても開く（時計が遅れても同じ）
        XCTAssertTrue(TripBookshelf.pressOpens(pressedSeconds: 1.4, travelled: 120, holdBegan: true))
        XCTAssertTrue(TripBookshelf.pressOpens(pressedSeconds: 1.4, travelled: 120, holdBegan: false))
        // 押さえを離した所も、すぐ押しの所も、同じ決まりを使う
        let catcher = try source("Features/Trips/SpineSlideCatcher.swift")
        XCTAssertEqual(catcher.components(separatedBy: "TripBookshelf.pressOpens(").count - 1, 2)
    }

    /// 🔴 ずらして離したら、離した所の背が開く。指の動きがまとめて1回で届き、`.changed` を通らずに離れても同じ（Mac run 2239:
    /// 押した背が開いた）。始まった時と離した時に、いまの指の下の背へ替える
    func testSlideOpensWhereTheFingerIsEvenWithoutChangedEvents() throws {
        // 触れた背 0 で始まり、`.changed` 無しで背 4 の上で離した
        var slide = TripBookshelf.Slide(start: 0)
        XCTAssertTrue(slide.move(to: 4), "離した所の背へ替わらない")
        XCTAssertEqual(slide.opens, 4)
        let catcher = try source("Features/Trips/SpineSlideCatcher.swift")
        let began = try XCTUnwrap(catcher.range(of: "slide = TripBookshelf.Slide(start: target(atWindow: recognizer.startPoint))"))
        let after = String(catcher[began.upperBound...].prefix(600))
        XCTAssertTrue(after.contains("if slide.move(to: target(recognizer)) { handlers.onSwitch() }"), "始まった時に、いまの指の下の背へ替えていない")
        let ended = try XCTUnwrap(catcher.range(of: "case .ended:"))
        let endBody = String(catcher[ended.upperBound...].prefix(900))
        let move = try XCTUnwrap(endBody.range(of: "if slide.move(to: target(recognizer)) { handlers.onSwitch() }"), "離した所の背へ替えていない")
        let decide = try XCTUnwrap(endBody.range(of: "let decided = TripBookshelf.pressOpens("))
        XCTAssertLessThan(move.lowerBound, decide.lowerBound, "離した所の背へ替える前に開く背を決めている")
        // 事実取りの欄（始まり方・メニューが出た時刻・一冊を作る ms）
        let line = TripBookshelf.probeLine(began: 0.6, moved: nil, ended: 0.7, travelled: 199, cancels: 0, opened: 4, decided: true,
                                           beganBy: "move", menuAt: 0.62)
        XCTAssertTrue(line.contains(";beganBy=move;menuAt=620;"), line)
        XCTAssertTrue(TripBookshelf.probeLine(began: nil, moved: nil, ended: nil, travelled: 0, cancels: 0, opened: nil, decided: nil,
                                              handoff: "page", links: "back1,open0,dropped0")
                        .hasSuffix(";handoff=page;links=back1,open0,dropped0"))
        XCTAssertTrue(TripBookshelf.buildProbeLine(alive: 1, built: 1, arts: 0, stall: 0, books: 12).hasSuffix(";books=12"))
    }
}
