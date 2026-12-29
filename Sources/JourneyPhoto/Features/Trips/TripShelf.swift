import SwiftUI
import UIKit

/// 旅の記録の棚（札 #714・2026-11-23 owner 決定）。マイページの「旅の記録」のタブと、人のページの「すべての旅」の中身。
///
/// **年ごとの段に写真集を並べる本棚**（2026-12-08 owner 承認・案の頁「旅の本棚の写真集」・数と決まりは `TripBookshelf`）。
/// 投稿した旅と端末の旅を同じ棚に並べ、端末の旅は背に iPhone の印、自分だけの旅は鍵の印を付ける。
/// 背を押さえると浮き、離すと表紙が手前に大きくなって最初の見開きに替わり、一冊の頁が開く（`BookStageModel`）。
///
/// **説明の文は旅が無いときの1行だけ**（2026-11-23 owner 判断: 画面を説明文で埋めず、形と言葉の短さで分からせる）
struct TripShelfList: View {

    let trips: [TripBook.Trip]
    /// 写真に個別ページが在るか（`TripBookView.isPublic`）
    var isPublic: (Photo) -> Bool = { _ in false }
    /// 自分の棚か。人の棚（人のプロフィールの「すべての旅」）は偽——開いた一冊で「この一冊を送る」を出さず、
    /// 空のときの次の一手も出さない（2026-10-16 判断）。
    /// **既定の値を置かない**（2026-11-23 判断・`TripBookView.isMine` と同じ理由。呼び手が自分の棚か人の棚かを必ず言う）
    var isMine: Bool
    /// 端末の旅（マイページだけ・`DeviceTrips.books(isMine:)`）と、その地名
    var deviceBooks: [LibraryTrip] = []
    var deviceNames: [String: String] = [:]
    /// 端末の写真から旅が1つも見つからなかった理由（投稿した旅も無い自分の棚だけ・`DeviceTripShelfStore.notFound`）
    var deviceNotFound: DeviceTripNotFound? = nil
    /// これからの旅行プラン（マイページの自分の棚だけ・`TripPlanShelfLoader`）。人の棚は何も渡さない
    var upcoming = TripPlanShelf.Shown()
    /// 点線の背「旅を計画する」（自分の棚だけ）
    var onNewTrip: (() -> Void)? = nil

    /// 0冊のときの次の一手の題（下の「投稿」の行と同じ語・2026-10-16）
    nonisolated static var startTripTitle: String { L("旅の写真からまとめて", "From a trip in your photos") }

    nonisolated static var explanation: String { explanation(isMine: true) }

    /// 旅が無いときの1行（2026-11-23 owner「日本語として自然なのにして」・札 #714 のコメント）。
    /// アプリは近い日に撮った写真を1つの旅にまとめるので「同じ場所」ではなく「同じ旅」。人の棚は本人の操作を言わない
    nonisolated static func explanation(isMine: Bool) -> String {
        guard isMine else {
            return L("同じ旅で撮った写真が2枚以上載ると、旅の記録が一冊できます",
                     "Two or more photos from the same trip make one travel book")
        }
        return L("同じ旅で撮った写真を2枚以上載せると、旅の記録が一冊できます",
                 "Post two or more photos from the same trip to make a travel book")
    }

    /// 本のある自分の棚の下の1行（2026-12-10 owner「本棚は2枚以上写真ないとできない。その旨の注記を、ユーザがわかりやすいように」）。
    /// 1枚だけ載せた旅が棚に無い理由を、棚を見たその場で分かるようにする。11-23 の「旅があるときは出さない」を改めた。
    /// 人の棚では出さない（本人の操作の話なので）。枚数は `TripBook.minPhotos` から
    nonisolated static var footnote: String {
        L("同じ旅で撮った写真が\(TripBook.minPhotos)枚以上になると、一冊として棚に並びます",
          "A trip joins the shelf once it has \(TripBook.minPhotos) or more photos")
    }

    /// 一冊の控え（背の県を旅が変わったときだけ引く・`TripBookshelf.BookMemo`）。
    /// 本を開く・閉じるたびにマイページが描き直されても、ここでは県を引き直さない（2026-11-24 判断）
    @State private var memo = TripBookshelf.BookMemo()
    /// 先に作っておいた控え（マイページの自分の棚は `BookMemo.mine`）。nil なら、この棚だけの控え
    var sharedMemo: TripBookshelf.BookMemo? = nil
    /// 作り終えた一冊と、そのもとの旅（`makeBooks`）。nil はまだ作っている
    @State private var built: Built?

    /// 棚に並べる旅（投稿した旅と、棚に出す端末の旅と、その地名）。これが変わったときだけ一冊を作り直す
    struct ShelfInput: Equatable, Sendable {
        let posted: [TripBook.Trip]
        let device: [LibraryTrip]
        let names: [String: String]

        var isEmpty: Bool { posted.isEmpty && device.isEmpty }
    }

    struct Built: Equatable {
        let input: ShelfInput
        let books: [TripBookshelf.Book]
    }

    /// 一冊を作る（背の県と国を引く）。**主の糸の外で作る**（2026-12-10 判断・札 #857）。
    /// 前は棚の `body` で作り、本棚が出る直前に主の糸が 126〜168ms 塞がっていた（Mac run 2242・2243 の `books`）
    /// - Parameter make: 作り方（試験が、主の糸の外で走ったかを見るために差し替える）
    nonisolated static func makeBooks(
        _ input: ShelfInput, memo: TripBookshelf.BookMemo,
        make: (@Sendable (ShelfInput, TripBookshelf.BookMemo) -> [TripBookshelf.Book])? = nil
    ) async -> [TripBookshelf.Book] {
        await OffMain.run {
            if let make { return make(input, memo) }
            return memo.books(posted: input.posted, device: input.device, names: input.names)
        }
    }

    private var activeMemo: TripBookshelf.BookMemo { sharedMemo ?? memo }
    /// 棚に混ぜる旅行プラン（人の棚では空）
    private var plans: [TripPlanShelf.Plan] { upcoming.plans(isMine: isMine) }

    var body: some View {
        let input = ShelfInput(posted: trips, device: deviceBooks.filter(TripBookshelf.showsOnShelf), names: deviceNames)
        // 1つの入れ物に `task` を付ける（`Group` だと中身ごとに付き、骨組み → 棚に替わるたびに作り直しが走る）
        VStack(spacing: 0) {
            switch Self.content(input: input, cached: activeMemo.cachedBooks(posted: input.posted, device: input.device, names: input.names),
                                built: built?.books, hasPlans: !plans.isEmpty) {
            case .empty:
                emptyShelf
            case .shelf(let books):
                // 2026-12-10 判断（確かめ役の指摘）: 控えから出す棚と、作り直している間の前の棚を**同じ1つの枝**にする。
                // 枝を分けると、旅が変わるたびに本棚（`TripBookshelfView`）が組み直され、開いていた一冊が閉じる
                shelf(books)
            case .loading:
                // 初めの一冊を作っている間は、マイページの読み込み中と同じ骨組み（「まだ旅はありません」を出さない）
                JPLoadingState(kind: .rows)
                    .padding(.horizontal, JPSpace.gutter)
            }
        }
        .task(id: input) {
            guard !input.isEmpty else {
                // 旅が無くなった: 前の棚を持ち続けない（あとで旅が戻ったとき、消えた旅の棚を一瞬出さない）
                built = nil
                return
            }
            let memo = activeMemo
            if let ready = memo.cachedBooks(posted: input.posted, device: input.device, names: input.names) {
                // 控えから出した棚も覚えておく（旅が変わって控えに無くなっても、作り終えるまで今の棚のまま）
                built = Built(input: input, books: ready)
                return
            }
            let start = ProcessInfo.processInfo.systemUptime
            let books = await Self.makeBooks(input, memo: memo)
            guard !Task.isCancelled else { return }
            // UI テストの事実取り: 一冊を作るのにかかった ms（主の糸の外・Mac run 2239）
            if PreviewSession.pullProbe { ShelfBuildProbe.shared.noteBooks(ProcessInfo.processInfo.systemUptime - start) }
            built = Built(input: input, books: books)
        }
    }

    /// 棚の中身の出し方
    enum Content: Equatable {
        case empty
        case shelf([TripBookshelf.Book])
        case loading
    }

    /// 旅が無ければ空の状態（これからの旅行プランがあれば、白い本だけの棚）。控えにあればそれ、無ければ作り直している間の前の棚（どちらも同じ「棚」）。どちらも無ければ骨組み
    nonisolated static func content(input: ShelfInput, cached: [TripBookshelf.Book]?, built: [TripBookshelf.Book]?,
                                    hasPlans: Bool = false) -> Content {
        if input.isEmpty { return hasPlans ? .shelf([]) : .empty }
        if let books = cached ?? built { return .shelf(books) }
        return .loading
    }

    /// 空の状態: 空の棚に点線の1冊を置き、今と同じ文と入口（v2 Components 06: 明朝 20 の見出し → 1行 → 次の一手）。
    /// 次の一手は自分の棚だけ（下の「投稿」と同じ道 `TabRouter.openPost`）
    private var emptyShelf: some View {
        VStack(spacing: 0) {
            Group {
                if let onNewTrip, isMine, TripPlanShelf.showsNewTrip([], plansKnown: upcoming.isKnown) {
                    ShelfCase(spines: []) { NewTripSpine(action: onNewTrip) }
                } else {
                    EmptyShelfCase()
                }
            }
            .padding(.top, JPSpace.m)
            if let deviceNotFound {
                DeviceTripNotFoundState(result: deviceNotFound, store: .shared)
            } else {
                EmptyState(icon: nil, title: L("まだ旅はありません", "No trips yet"), message: Self.explanation(isMine: isMine),
                           actionTitle: isMine ? Self.startTripTitle : nil,
                           actionIdentifier: "trips.emptyStart",
                           action: isMine ? { TabRouter.shared.openPost(.trip) } : nil)
                    .padding(.horizontal, JPSpace.gutter)
            }
        }
    }

    private func shelf(_ photoBooks: [TripBookshelf.Book]) -> some View {
        let books = TripPlanShelf.shelf(photoBooks, plans: plans)
        let newTrip = isMine && TripPlanShelf.showsNewTrip(books, plansKnown: upcoming.isKnown) ? onNewTrip : nil
        return VStack(spacing: 0) {
            TripBookshelfView(books: books, isMine: isMine, onNewTrip: newTrip) { book in
                switch book.source {
                case .posted(let trip):
                    TripBookView(trip: trip, isPublic: isPublic, isMine: isMine)
                case .device(let trip):
                    DeviceTripBookView(trip: trip, name: book.name)
                case .plan:
                    // 白い本は棚の上の見開きだけで、一冊の頁は無い（`TripBookshelfView.openBook`）
                    EmptyView()
                }
            }
            // 白い本の見開きは棚の下まで出るので、下の注記より手前に描く
            .zIndex(plans.isEmpty ? 0 : 1)
            if let deviceNotFound {
                // 旅行プランの白い本だけの棚でも、写真を許可したあとの答えを出す
                DeviceTripNotFoundState(result: deviceNotFound, store: .shared)
            } else if isMine {
                Text(Self.footnote)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.top, JPSpace.m)
                    .accessibilityIdentifier("trips.footnote")
            }
        }
    }
}

/// 開いている旅行プラン（`TripPlanOpenView`）
struct OpenedPlan: Hashable, Identifiable {
    let planId: String
    /// 旅が始まっていれば、今日の日まで送って開く
    let opensToday: Bool
    var id: String { planId }
}

/// 年ごとの段の本棚。離した一冊は表紙と見開きの動き（`BookStageModel`）のあと `open` の画面で開く
struct TripBookshelfView<Opened: View>: View {

    let books: [TripBookshelf.Book]
    /// 自分の棚か。開いた一冊の終わりの所の前と次の一冊を、人の棚では公開している一冊だけにする（`TripBookReading.neighbors`）
    let isMine: Bool
    /// 点線の背「旅を計画する」。nil なら出さない（`TripPlanShelf.showsNewTrip`）
    var onNewTrip: (() -> Void)? = nil
    @ViewBuilder let open: (TripBookshelf.Book) -> Opened

    @Namespace private var bookSpace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// いま選ばれている札の中の棚か（`ProfileTabPager`）
    @Environment(\.isShownTabPage) private var isShownTabPage
    /// 棚の幅（折り返しの計算）。測るまでは 390pt の iPhone の幅で見積もる
    @State private var width: CGFloat = 390
    /// 開いている一冊（一冊の頁）
    @State private var presented: TripBookshelf.Book?
    /// 開いている旅行プラン（白い本の「旅行プランを開く」）
    @State private var openedPlan: OpenedPlan?
    /// 一冊の終わりの所で選んだ前と次の一冊。今の一冊が棚へ閉じ切り、頁が画面から外れてから開く（札 #859・`NeighborHandoff`）
    @State private var handoff = TripBookReading.NeighborHandoff()
    /// 表紙と見開きの段取り。**棚はこれを見張らない**（動くたびに棚を作り直さない）
    @StateObject private var stage = BookStageModel()
    /// 押さえて浮かせている背（2026-11-25 判断・案 3）。**棚は見張らない**（見張るのは背の枠と振動の子だけ）
    @StateObject private var lifter = SpineLifter()
    /// 年ごとの段（`shelfLines`）の控え。一冊か棚の幅が変わったときだけ並べ直す（2026-12-10 判断・本を開く・閉じる・押さえるたびに
    /// 全冊を年で分けて並べ替えていた）
    @State private var lineMemo = DerivedMemo<LinesKey, [TripBookshelf.ShelfLine]>()

    private static var space: String { TripBookshelf.coordinateSpace }

    struct LinesKey: Equatable {
        let books: [TripBookshelf.Book]
        let width: Double
    }

    /// 年の見出しと段（`TripBookshelf.lines`）。同じ一冊と幅なら控えから返す
    static func shelfLines(_ books: [TripBookshelf.Book], width: Double,
                           memo: DerivedMemo<LinesKey, [TripBookshelf.ShelfLine]>) -> [TripBookshelf.ShelfLine] {
        memo.value(for: LinesKey(books: books, width: width)) {
            TripBookshelf.lines(TripBookshelf.shelves(books), rowWidth: TripBookshelf.rowWidth(screen: width))
        }
    }

    var body: some View {
        // 年の見出しと段を1つの並びにして、見えている所だけ組む（`LazyVStack`）。押せる幅は背の幅＋間（`BookSpineSlot`）で、
        // 段の幅もその分で数え、入りきらない分は下の段へ。
        // 注: `LazyVStack` は、一度組んだ背を画面から出ても持ち続けることがある。背は大きな絵を持たず、絵は上限つきの控え
        // （`BookCoverCache.memos`・背の絵 60冊）にだけあるので、送り続けてもメモリは控えの上限で止まる
        //
        // 2026-12-09 判断（Mac run 2224）: 一冊を開く `navigationDestination`・表紙と見開きの層・事実取りは、外側の `VStack` に付ける。
        // 根を `LazyVStack` にした回（b2f29fc）で、背を押しても一冊が開かなくなった（変えたのは根の型だけ）。
        // Apple の文書は `navigationDestination` を lazy な入れ物の中に置かないよう求めているので、修飾子は lazy でない入れ物に載せる
        let lines = Self.shelfLines(books, width: Double(width), memo: lineMemo)
        VStack(alignment: .leading, spacing: 0) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(lines) { line in
                    switch line.kind {
                    case .header(let count):
                        yearHeader(year: line.year, count: count, upcoming: line.upcoming)
                    case .row(let row, let lastInYear):
                        shelfRow(row)
                            .padding(.bottom, lastInYear ? JPSpace.s : CGFloat(TripBookshelf.rowGap))
                    }
                }
            }
        }
        .coordinateSpace(.named(Self.space))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
            if $0 > 0 { width = $0; stage.shelfWidth = $0 }
        }
        // 見開きを置く所を決める: 縦の送りの見えている所の中の棚の位置と、見えている高さ
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .scrollView) } action: { stage.shelfInScroll = $0 }
        .background {
            Color.clear
                .containerRelativeFrame(.vertical) { length, _ in length }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { stage.visibleHeight = $0 }
                .accessibilityHidden(true)
        }
        // 開いている一冊（表紙と見開きの層）。棚の上に重ね、動いている間は棚への押しを止める
        .overlay(alignment: .topLeading) {
            BookStageLayer(model: stage, namespace: bookSpace, onDismiss: { closeStage() },
                           onOpenPlan: { plan in openPlan(plan.planId, opensToday: plan.band.hasStarted) })
        }
        .navigationDestination(item: $presented) { book in
            open(book)
                .modifier(TripBookOpening(book: book, namespace: bookSpace, animated: !reduceMotion))
                // 終わりの所の前と次の一冊・棚に戻る（札 #859）
                .environment(\.tripBookShelfLinks, links(for: book))
                // 頁が画面から外れた（戻る動きが終わった）。前と次の一冊を選んでいたら、ここまで待ってから開く
                .onDisappear { pageDisappeared() }
        }
        .navigationDestination(item: $openedPlan) { plan in
            TripPlanOpenView(planId: plan.planId, opensToday: plan.opensToday)
        }
        // 一冊の頁が閉じた（「戻る」・下へ引いた）: 見開き → 表紙 → 背の所へ戻す。
        // 2026-11-25 判断（案 3）: 帰り着いた時の振動はやめた（振動はずらして替わった時と開き切った時だけ）
        .onChange(of: presented) { old, new in
            if let new {
                SpineSlideProbe.note { $0.presented = new.id }
                // 一冊が開いたら、前に選んだ前と次の一冊は捨てる（後で勝手に開かない）
                handoff.cancel()
                noteHandoff()
            }
            guard old != nil, new == nil else { return }
            stage.close {
                // 前と次の一冊へ: 今の一冊が背の所へ閉じ切り、頁も外れてから、選んだ一冊を開く（閉じる・開く動きは今のまま・札 #859）
                let next = handoff.stageClosed()
                noteHandoff()
                if let next { openNeighbor(next) }
            }
        }
        // UI テストの事実取り: 本棚が出てから2秒の、主の糸のいちばん長い塞がり（`ShelfBuildProbe.watchStalls`・Mac run 2236）
        .onAppear { if PreviewSession.pullProbe { ShelfBuildProbe.shared.watchStalls() } }
        .onDisappear { leaveShelf() }
        // 🔴 札を替えても棚は捨てられずに残る（`ProfileTabPager`）ので、`onDisappear` は来ない。見開きを出したまま別の札へ
        // 移ると、見開きが止めた縦の送り（`AncestorScrollLock`）が止まったままで、移った先が送れなくなっていた（2026-12-25）
        .onChange(of: isShownTabPage) { _, shown in if !shown { leaveShelf() } }
        // ずらして別の背に替わった時の軽い振動（見張るのはこの子だけ）
        // UI テストの事実取りは画面の根に1つだけ置く（`ShelfProbeView`・`RootView`）
        .background {
            SpineSlideFeedback(lifter: lifter)
        }
    }

    /// 棚を離れた（別の画面、別の札）: 浮かせた背と、出している本を棚へ戻す
    private func leaveShelf() {
        lifter.lift(nil)
        // 一冊の頁を上に積んで隠れただけなら、閉じる動きのために残す
        guard presented == nil else { return }
        stage.reset()
        // 閉じ切る前に棚を離れたら、選んだ前と次の一冊は開かない（後で戻ったときに勝手に開かない）
        handoff.cancel()
        noteHandoff()
    }

    /// 開いた一冊の終わりの所の道（前と次の一冊・棚に戻る）。前と次は撮った順の前後（`TripBookReading.neighbors`）
    private func links(for book: TripBookshelf.Book) -> TripBookShelfLinks {
        let near = TripBookReading.neighbors(of: book.id, in: books, isMine: isMine)
        return TripBookShelfLinks(previous: near.previous, next: near.next,
                                  open: { other in
                                      // 閉じ始めたあとの押し（二度押し・動きを減らす設定・VoiceOver）は捨てる
                                      guard presented != nil else {
                                          SpineSlideProbe.note { $0.droppedTaps += 1 }
                                          return
                                      }
                                      SpineSlideProbe.note { $0.openTaps += 1 }
                                      handoff.choose(other)
                                      noteHandoff()
                                      presented = nil
                                  },
                                  backToShelf: {
                                      SpineSlideProbe.note { $0.backTaps += 1 }
                                      presented = nil
                                  })
    }

    /// 一冊の頁が画面から外れた。**上に写真の詳細などを積んで隠れただけ（まだ開いている）なら何もしない**
    private func pageDisappeared() {
        guard presented == nil else { return }
        let next = handoff.pageDisappeared()
        noteHandoff()
        if let next { openNeighbor(next) }
    }

    /// 前と次の一冊を開く。閉じる段取りの仕事が終わり切ってから（`BookStageModel.isBusy` が下りてから）
    private func openNeighbor(_ book: TripBookshelf.Book) {
        Task { @MainActor in openBook(book) }
    }

    /// UI テストの事実取り: 前と次の一冊が何を待っているか（`NeighborHandoff.waiting`）
    private func noteHandoff() {
        let waiting = handoff.waiting
        SpineSlideProbe.note { $0.handoff = waiting }
    }

    /// 押さえて浮かせてよいか（本が開く・閉じる動きの最中は受けない）
    private var canLift: Bool { presented == nil && openedPlan == nil && !stage.isBusy && stage.stage == nil }

    /// 背表紙を離した（すぐ押して離した・長押しの「開く」も同じ）。動きを減らす設定では、表紙と見開きの動きを飛ばして、すぐ一冊の頁を開く
    private func openBook(_ book: TripBookshelf.Book) {
        SpineSlideProbe.note { $0.opening = book.id }
        guard presented == nil, !stage.isBusy, stage.stage == nil else {
            let reason = presented != nil ? "presented" : (stage.isBusy ? "busy" : "stage")
            SpineSlideProbe.note { $0.blocked = reason }
            return
        }
        if book.isPlan {
            // 白い本は最初の見開きで止まり、下の「旅行プランを開く」を待つ
            stage.open(book, holds: true, animated: !reduceMotion) {}
        } else if TripBookshelf.opensAtOnce(reduceMotion: reduceMotion) {
            presented = book
        } else {
            stage.open(book, holds: PreviewSession.holdsShelfSpread) { presented = book }
        }
    }

    /// 見開きから棚へ戻す（白い本の「棚に戻る」・暗い所を押した）
    private func closeStage() {
        if reduceMotion { stage.reset() } else { stage.close {} }
    }

    private func openPlan(_ planId: String, opensToday: Bool) {
        guard openedPlan == nil, presented == nil else { return }
        openedPlan = OpenedPlan(planId: planId, opensToday: opensToday)
    }

    private func yearHeader(year: Int, count: Int, upcoming: TripPlanShelf.Upcoming?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
            Text(verbatim: "\(year)")
                .font(JPFont.number(13, weight: .semibold))
                .foregroundStyle(WebTheme.text2)
            Text(upcoming?.label ?? L("\(count)冊", count == 1 ? "1 trip" : "\(count) trips"))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, JPSpace.m)
        .padding(.bottom, JPSpace.xs)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// 1段: 木の棚（`ShelfCase`）に写真集を下でそろえて並べる。段の終わりには何も置かない（奥の板を見せる）
    private func shelfRow(_ row: [TripBookshelf.Book]) -> some View {
        ShelfCase(spines: row.map { CGSize(width: $0.spineWidth,
                                           height: TripBookshelf.spineHeight(days: $0.days)) }) {
            HStack(alignment: .bottom, spacing: 0) {
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(row) { book in
                        spine(book)
                    }
                }
                // 押して・ずらして・離して開く（2026-11-25 判断・人間工学の案 3・`SpineSlideCatcher`）。
                // 押せる幅は背の幅＋間（`hitWidth`）で、並びと同じ順に左から数える
                .background {
                    SpineSlideCatcher(
                        slots: row.map(\.hitWidth),
                        // 受けるかは押した時に読む（描いた時の値を渡すと、閉じる動きのあと棚が描き直されるまで押せなくなる）
                        isEnabled: true,
                        onLift: { index in
                            guard canLift || index == nil else {
                                SpineSlideProbe.note { $0.liftBlocked += 1 }
                                return
                            }
                            let book = index.flatMap { row.indices.contains($0) ? row[$0] : nil }
                            lifter.lift(book?.id)
                            // 押さえた（長押しの判定が始まった）・ずらして替わった背だけ、開くときの表紙と見開きの小さな写真を読み始める。
                            // 縦に送るために指を置いただけでは読まない（同じ本は束ねる）
                            if let book { Task { await BookCoverCache.prepareOpen(book) } }
                        },
                        onSwitch: { lifter.switched() },
                        onOpen: { index in
                            guard row.indices.contains(index) else { return }
                            openBook(row[index])
                        })
                }
                // 棚に本が1冊のときの点線の背（指の部品の枠の外に置き、ふつうのボタンとして押す）
                if let onNewTrip { NewTripSpine(action: onNewTrip) }
            }
        }
    }

    /// 背表紙。**押すのは段の指の部品**（`SpineSlideCatcher`・押して・ずらして・離して開く）。ボタンにしない——
    /// ボタンは押した背に指が縛られ、ずらして隣に替えられない。読み上げでは今どおりボタンとして「開く」
    private func spine(_ book: TripBookshelf.Book) -> some View {
        BookSpineSlot(book: book, hider: stage.hider, lifter: lifter, reduceMotion: reduceMotion)
        // 表紙が大きくなり始める元の枠（棚の座標・知らせない）
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named(TripBookshelf.coordinateSpace)).insetBy(dx: CGFloat(TripBookshelf.spineGap / 2), dy: 0)
        } action: { stage.spineFrames[book.id] = $0 }
        // 長押しは本の形で表紙だけ見る（中は開かない）。「開く」で開く
        .contextMenu {
            Button {
                openBook(book)
            } label: {
                Label(L("開く", "Open"), systemImage: "book")
            }
            if let planId = book.planId {
                Button {
                    openPlan(planId, opensToday: book.band?.hasStarted == true)
                } label: {
                    Label(L("旅行プランを開く", "Open trip plan"), systemImage: "calendar")
                }
            }
        } preview: {
            BookCoverFace(book: book, image: BookCoverCache.image(for: book), focusX: BookCoverCache.focusX(for: book))
                .frame(width: BookCoverFace.size.width, height: BookCoverFace.size.height)
                // UI テストの事実取り: 長押しのメニュー（表紙）が出た時刻（Mac run 2239）
                .onAppear { SpineSlideProbe.note { $0.menuAt = ProcessInfo.processInfo.systemUptime - $0.down } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TripBookshelf.spokenLabel(book))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { openBook(book) }
        .accessibilityIdentifier(book.isPlan ? "trips.planBook" : book.isDevice ? "trips.deviceBook" : "trips.book")
    }
}

/// 背表紙の枠。**押せる所は背の幅＋間**（間の半分ずつを両側に・隣の背との真ん中で区切る）。
/// 出している一冊の背は隠す（棚に隙間が空く）。見張るのはここだけ（棚ぜんぶを作り直さない）。
/// 見張るのは「どの一冊を出しているか」（`BookSpineHider`）と「どの背を浮かせているか」（`SpineLifter`）だけ
struct BookSpineSlot: View {
    let book: TripBookshelf.Book
    @ObservedObject var hider: BookSpineHider
    /// 押さえて浮かせている背（2026-11-25 判断・案 3・見た目は `SpineLiftLook`）
    @ObservedObject var lifter: SpineLifter
    var reduceMotion = false

    var body: some View {
        BookSpine(book: book)
            // 背の見た目が変わったときだけ描き直す（`TripBookshelf.SpineLook`）
            .equatable()
            .modifier(SpineLiftLook(width: book.spineWidth,
                                    lifted: lifter.liftedId == book.id, reduceMotion: reduceMotion))
            .opacity(hider.hiddenId == book.id ? 0 : 1)
            .padding(.horizontal, CGFloat(TripBookshelf.spineGap / 2))
            .contentShape(Rectangle())
            // UI テストの事実取り: いま組まれている背の数（段は見えている所だけ組む・`LazyVStack`）
            .onAppear { if PreviewSession.pullProbe { ShelfBuildProbe.shared.appeared() } }
            .onDisappear { if PreviewSession.pullProbe { ShelfBuildProbe.shared.disappeared() } }
    }
}

/// UI テストの事実取りだけ（`-JPPreviewPullProbe YES`）: いま組まれている背の数、組んだ回数の合計、控えに持つ背の絵の数
/// （2026-12-09 確かめ役の指摘・Mac run 2222）。画面の根の見えない要素 `trips.slide.probe`（`ShelfProbeView`）の値に、押す道の値と並べて出す。UI テストは、開いた直後に組んだ背が
/// 全冊より十分少ないことと、送り続けても控えの背の絵が上限を超えないことを値で見る（`LazyVStack` は組んだ背を持ち続けうるので、
/// 送ったあとの「組まれている数」は見えている数の上限にしない）
@MainActor
final class ShelfBuildProbe: ObservableObject {
    static let shared = ShelfBuildProbe()
    @Published private(set) var alive = 0
    @Published private(set) var arts = 0
    /// 本棚が出てから2秒のあいだに、主の糸がいちばん長く塞がった ms（`watchStalls`）
    @Published private(set) var stall = 0
    private(set) var built = 0
    /// 一冊を作るのにかかった ms のいちばん長い1回（主の糸の外・札 #857）。知らせない（ほかの値が変わるときに一緒に出る）
    private(set) var booksMs = 0

    func noteBooks(_ seconds: Double) { booksMs = max(booksMs, Int((seconds * 1000).rounded())) }
    private var watching: Task<Void, Never>?
    /// 本棚が出てから2秒のあいだの、50ms 以上の塞がりと背の絵が届いた時刻（`TripBookshelf.trailEntry`・札 #857）。
    /// どの塞がりが、出た直後の組み立てか、背の絵が届いたときかを見分ける
    @Published private(set) var trail: [String] = []
    private var watchStart: Double?
    /// 木目の絵を作った ms と、主の糸で作ったか（本棚が出たときに読む・`TripBookshelf.woodProbe`）
    private(set) var wood = ""

    /// 主の糸の小さな時計（16ms ごと）で、本棚が出てから `seconds` 秒のあいだの、いちばん長い塞がりを測る。
    /// 決まった時間で必ず終わる（タイマーを残さない）
    func watchStalls(for seconds: Double = 2) {
        watching?.cancel()
        stall = 0
        trail = []
        #if DEBUG
        let tiles = WoodGrain.tiles
        wood = TripBookshelf.woodProbe(milliseconds: tiles.milliseconds, onMain: tiles.madeOnMain)
        #endif
        let interval = 0.016
        let begin = ProcessInfo.processInfo.systemUptime
        watchStart = begin
        watching = Task { @MainActor [weak self] in
            var last = begin
            let end = last + seconds
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                let now = ProcessInfo.processInfo.systemUptime
                guard let self else { return }
                let gap = TripBookshelf.stallMilliseconds(gap: now - last, interval: interval)
                self.stall = max(self.stall, gap)
                if TripBookshelf.recordsStall(gap) {
                    self.trail.append(TripBookshelf.trailEntry(atMs: Int(((last - begin) * 1000).rounded()), stallMs: gap))
                }
                last = now
                if now >= end { break }
            }
            self?.watchStart = nil
        }
    }

    func noteArts(_ count: Int) {
        arts = count
        // 見張っている2秒のあいだに届いた背の絵の時刻
        if let start = watchStart {
            trail.append(TripBookshelf.trailEntry(atMs: Int(((ProcessInfo.processInfo.systemUptime - start) * 1000).rounded()), stallMs: nil))
        }
    }

    func appeared() {
        alive += 1
        built += 1
    }

    func disappeared() { alive = max(0, alive - 1) }
}

/// 押さえて浮かせた背（2026-12-08 owner 承認）: 8pt 浮き、白の細い縁で「いま離せばこれが開く」を形でも見せ、接地の影が薄くなる。
/// 縁は前は墨（明るい壁の上）。暗い木の上では墨が見えないので白にした（2026-12-10・板の「白＝選択」）。
/// **動かすのは位置だけ。縁と接地の影は透明度だけ**（描き置きの背の明るさは動かさない）。
/// 動きを減らす設定では浮かせず、縁だけ出す（`TripBookshelf.lift`・`footShown`）
struct SpineLiftLook: ViewModifier {
    let width: Double
    let lifted: Bool
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            // 押した印の縁（背の外へ 3pt）。暗い木の上なので白（真鍮は黒地の上だけ）
            .overlay {
                RoundedRectangle(cornerRadius: CGFloat(TripBookshelf.ringRadius))
                    .strokeBorder(ProMarkColors.color(TripBookshelf.ringColor), lineWidth: CGFloat(TripBookshelf.ringWidth))
                    .padding(-CGFloat(TripBookshelf.ringOutset))
                    .opacity(TripBookshelf.ringShown(lifted: lifted))
                    .accessibilityHidden(true)
            }
            .offset(y: -CGFloat(TripBookshelf.lift(lifted: lifted, reduceMotion: reduceMotion)))
            // 本の下の接地の影（奥の板と棚板の境）。浮くと薄くなる
            .background(alignment: .bottom) {
                EllipticalGradient(colors: [ProMarkColors.color(TripBookshelf.footColor).opacity(TripBookshelf.footOpacity),
                                            ProMarkColors.color(TripBookshelf.footColor).opacity(0)])
                    .frame(width: CGFloat(width) + 3, height: CGFloat(TripBookshelf.footHeight))
                    .offset(x: 1.5, y: CGFloat(TripBookshelf.footHeight) / 2)
                    .opacity(TripBookshelf.footShown(lifted: lifted, reduceMotion: reduceMotion))
                    .accessibilityHidden(true)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: TripBookshelf.liftDuration), value: lifted)
    }
}

/// 写真集の背（2026-12-08 owner 承認・案の頁「旅の本棚の写真集」）。背いっぱいに旅の代表の写真を、主役を真ん中に寄せて切り出す。
/// 上と下に字の下の影の帯（濃さは写真の明るさ・`TripBookshelf.scrimOpacity`）、縦に白の明朝の県名、下に縦の漢数字の月。
/// つや（光の筋1本と左右の陰、上下の端の反射）、背と表紙の境の溝、本の頭の紙の厚み、角の丸み 2pt。写真の無い旅は撮った月の色の無地。
///
/// **質感は描き置き**（背1冊を `drawingGroup` で1枚の絵に）。描くのは控えの細い絵（`BookCoverCache.spineArt`・約 0.4MB）と、
/// 表紙を読んだときに1回だけ測った値だけ。**背は絵を `@State` に持たない**（持つのは「控えに入った」の合図の数だけ。
/// 冊数が増えても、背の絵は控えの上限 `spineArtLimit` で止まる）
///
/// 2026-12-10 判断（札 #857）: 背の絵が届いたときの 0.15 秒の現れ方は、**描き置きの外で**重ねる（`TripBookshelf.spineLayers`）。
/// 前は描き置きの中の写真の透明度を動かしていたので、動きの1コマごとに背1冊ぶんの描き置きを描き直しうる形だった。
/// いまは無地の背と絵の背をそれぞれ1回だけ描き置き、絵の背の透明度だけを動かす。動き終えたら無地の背を外す
/// （止まった絵は前と同じ1枚・Mac run 2317・2319 の画面写真で棚の画素が同じ）。塞がりが減ったかは、ぶれが大きく数では確かめていない
struct BookSpine: View {

    let book: TripBookshelf.Book
    /// 控えに背の絵が入った合図（絵そのものは持たない）
    @State private var arrivals = 0
    /// 背の絵が現れている間（無地の背を下に残す）
    @State private var arriving = false

    var body: some View {
        let _ = arrivals
        let art = BookCoverCache.spineArt(for: book)
        let layers = TripBookshelf.spineLayers(hasArt: art != nil, arriving: arriving)
        ZStack {
            if layers.plain {
                BookSpineFace(book: book, art: nil).shelfDrawingGroup()
            }
            if layers.art, let art {
                BookSpineFace(book: book, art: art).shelfDrawingGroup()
                    .transition(.opacity)
            }
        }
        // 背が画面に出たら、控えに無ければ表紙を読んで背の絵を作る（同時に 2 本まで・測った値は控えから）
        .task(id: TripBookshelf.SpineLook(book)) {
            guard !PreviewSession.shelfSkipsArt, BookCoverCache.spineArt(for: book) == nil, await BookCoverCache.loadSpineArt(book) != nil else { return }
            withAnimation(.easeOut(duration: 0.15)) {
                arriving = true
                arrivals += 1
            } completion: {
                arriving = false
            }
            if PreviewSession.pullProbe { ShelfBuildProbe.shared.noteArts(BookCoverCache.memos.spineArts.count) }
        }
    }
}

/// 背1冊の見た目（本の頭・面・字）。`BookSpine` がこれを1枚に描き置く
struct BookSpineFace: View {
    let book: TripBookshelf.Book
    let art: BookCoverCache.SpineArt?

    var body: some View {
        let width = CGFloat(book.spineWidth)
        // 写真のまだ無い白い本
        let isCloth = book.isPlan && art == nil
        let height = CGFloat(TripBookshelf.spineHeight(days: book.days))
        VStack(spacing: 0) {
            BookHead(edge: art.map { $0.tone.edgeColor } ?? (isCloth ? TripPlanShelf.clothColor : TripBookshelf.plainColor(book.monthColor)))
                .frame(width: width, height: CGFloat(TripBookshelf.headHeight))
            ZStack(alignment: .top) {
                if isCloth {
                    ClothSpineSurface(size: CGSize(width: width, height: height))
                } else {
                    SpineSurface(book: book, art: art, size: CGSize(width: width, height: height))
                }
                SpineLettering(book: book, width: width, isCloth: isCloth)
                if let band = book.band {
                    SpineBand(band: band, width: width)
                        .padding(.bottom, CGFloat(TripPlanShelf.bandBottom))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: CGFloat(TripBookshelf.cornerRadius)))
        }
    }
}

extension BookSpine: Equatable {
    /// 背の見た目を決める値が同じなら描き直さない（2026-11-24 判断・開く・閉じるたびに棚の背をすべて組み直していた）
    nonisolated static func == (lhs: BookSpine, rhs: BookSpine) -> Bool {
        TripBookshelf.SpineLook(lhs.book) == TripBookshelf.SpineLook(rhs.book)
    }
}

/// 本の頭（上から見える紙の厚みと、左右の表紙の板）
struct BookHead: View {
    let edge: UInt32

    var body: some View {
        let board = CGFloat(TripBookshelf.headBoard)
        HStack(spacing: 0) {
            ProMarkColors.color(edge).frame(width: board)
            LinearGradient(colors: TripBookshelf.paperColors.map(ProMarkColors.color), startPoint: .leading, endPoint: .trailing)
            ProMarkColors.color(edge).frame(width: board)
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 1.5, bottomLeadingRadius: 0,
                                          bottomTrailingRadius: 0, topTrailingRadius: 1.5))
    }
}

/// 背の面: 写真（または無地）・字の下の影の帯・丸みの陰・光の筋・溝・上下の端の反射
struct SpineSurface: View {
    let book: TripBookshelf.Book
    let art: BookCoverCache.SpineArt?
    let size: CGSize

    var body: some View {
        // 影の帯は、題の下端と月の上端に合わせる（明るさを測る行も同じ範囲・4字以上の題も帯の中）
        let scrim = TripBookshelf.scrimOpacity(book, tone: art?.tone)
        let titleEnd = TripBookshelf.titleEndFraction(book), monthTop = TripBookshelf.monthTopFraction(book)
        ZStack(alignment: .topLeading) {
            // 写真を読み終えるまでは撮った月の色の無地（形と大きさは変えない）。読めたら写真を重ねる
            SpinePlain(monthColor: book.monthColor)
            if let art {
                // 細い絵は主役を真ん中にして切ってあるので、真ん中で覆う
                BookPhoto(image: art.image, focusX: 0.5, monthColor: book.monthColor, size: size)
            }
            LinearGradient(stops: TripBookshelf.topScrim(scrim, titleEnd: titleEnd).map { .init(color: Color.black.opacity($0.opacity), location: $0.location) },
                           startPoint: .top, endPoint: .bottom)
            LinearGradient(stops: TripBookshelf.bottomScrim(scrim, monthTop: monthTop).map { .init(color: Color.black.opacity($0.opacity), location: $0.location) },
                           startPoint: .bottom, endPoint: .top)
            SpineShading(size: size)
        }
        .frame(width: size.width, height: size.height)
    }
}

/// 背の丸みの陰、光の筋、溝、上下の端の反射（写真の背と白い布の背で同じ形）
struct SpineShading: View {
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            // 左右の丸みの陰
            LinearGradient(stops: [.init(color: Color.black.opacity(TripBookshelf.roundLeft), location: 0),
                                   .init(color: Color.black.opacity(0), location: 0.14),
                                   .init(color: Color.black.opacity(0), location: 0.82),
                                   .init(color: Color.black.opacity(TripBookshelf.roundRight), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
            // 丸みに沿った光の筋1本
            LinearGradient(stops: [.init(color: Color.white.opacity(0), location: 0),
                                   .init(color: Color.white.opacity(0.20), location: 0.45),
                                   .init(color: Color.white.opacity(TripBookshelf.glossPeak), location: 0.5),
                                   .init(color: Color.white.opacity(0), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: CGFloat(TripBookshelf.glossWidth), height: size.height)
                .offset(x: size.width * CGFloat(TripBookshelf.glossAt))
            // 背と表紙の境の溝（左右）
            groove.offset(x: CGFloat(TripBookshelf.grooveInset))
            groove.offset(x: size.width - CGFloat(TripBookshelf.grooveInset) - 2)
            // 上下の端の反射
            VStack(spacing: 0) {
                Color.white.opacity(TripBookshelf.edgeTopLight).frame(height: 1)
                Spacer(minLength: 0)
                Color.black.opacity(TripBookshelf.edgeBottomDark).frame(height: 1)
                Color.white.opacity(TripBookshelf.edgeBottomLight).frame(height: 1)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// 溝（暗い 1pt と明るい 1pt）
    private var groove: some View {
        HStack(spacing: 0) {
            Color.black.opacity(TripBookshelf.grooveDark).frame(width: 1)
            Color.white.opacity(TripBookshelf.grooveLight).frame(width: 1)
        }
        .frame(height: size.height)
    }
}

/// 背の字（2026-12-10 owner・案A）: 上に印（iPhone・鍵）と縦の県名、下に縦の月。県名も月も白の明朝で、縦書きの背を1つの書体にそろえる。
/// 県名は 15pt・字の間 0.3 字、月は 12pt の漢数字（「十一月」）・字の間 0.12 字。月の上の線は置かない（漢数字の「一」と紛れる）。
/// 同梱の明朝に無い字を含む題は、語ぜんぶを端末の明朝にする（`JPFont.fixedMincho`）。英語の表示の月は数字だけ（SF の等幅の数字）
struct SpineLettering: View {
    let book: TripBookshelf.Book
    let width: CGFloat
    /// 白い布の上の墨の字（影は付けない）
    var isCloth = false

    var body: some View {
        let ink = isCloth ? ProMarkColors.color(TripPlanShelf.clothInk) : Color.white
        let marks = (book.isDevice ? 1 : 0) + (book.isPrivate ? 1 : 0)
        let title = book.spineLetters
        // 書体は縦に置き換える前の元の字で決める（縦の字形は同梱の明朝に無い・`fontProbe`）
        let titleFont = JPFont.fixedMincho(TripBookshelf.titleSize, for: TripBookshelf.fontProbe(title))
        let month = TripBookshelf.monthLetters(book.month)
        let kanji = month.count > 1
        ZStack(alignment: .top) {
            VStack(spacing: CGFloat(TripBookshelf.markGap)) {
                if book.isDevice { mark("iphone") }
                if book.isPrivate { mark("lock.fill") }
                // 1字ずつ同じ高さの箱に入れる（字の行の高さで並びが割れない）。長音は 90° 回して縦向きに
                VStack(spacing: CGFloat(TripBookshelf.titleSpacing)) {
                    ForEach(Array(title.enumerated()), id: \.offset) { _, char in
                        let glyph = TripBookshelf.spineGlyph(char)
                        Text(verbatim: glyph.text)
                            .font(titleFont)
                            .foregroundStyle(ink)
                            .rotationEffect(.degrees(glyph.rotated ? 90 : 0))
                            .frame(width: width, height: CGFloat(TripBookshelf.titleSize))
                    }
                }
            }
            .padding(.top, CGFloat(marks > 0 ? TripBookshelf.markTop : TripBookshelf.titleTop))
            .compositingGroup()
            .shadow(color: Color.black.opacity(isCloth ? 0 : 0.35), radius: 3)
            .shadow(color: Color.black.opacity(isCloth ? 0 : 0.35), radius: 0.5, y: 1)
            .frame(maxHeight: .infinity, alignment: .top)
            // 帯のある背は、月の所に帯が掛かる
            if book.band == nil {
                VStack(spacing: CGFloat(kanji ? TripBookshelf.monthSpacing : 0)) {
                    if kanji {
                        let monthFont = JPFont.fixedMincho(TripBookshelf.monthSize, for: month.joined())
                        ForEach(Array(month.enumerated()), id: \.offset) { _, char in
                            Text(verbatim: char)
                                .font(monthFont)
                                .frame(width: width, height: CGFloat(TripBookshelf.monthSize))
                        }
                    } else {
                        Text(verbatim: month.joined())
                            .font(JPFont.number(TripBookshelf.monthDigitSize, weight: .regular, relativeTo: .footnote))
                            .tracking(0.26)
                            .frame(height: CGFloat(TripBookshelf.monthDigitLine))
                    }
                }
                .foregroundStyle(Color.white)
                .compositingGroup()
                .shadow(color: Color.black.opacity(0.45), radius: 1, y: 1)
                .padding(.bottom, CGFloat(TripBookshelf.monthBottom))
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .frame(width: width)
        // 背の大きさは決まっているので、英語の月の数字（字の段に合わせた `JPFont.number`）も大きな文字の設定で Large で止める
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    private func mark(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: TripBookshelf.markSize, weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(height: CGFloat(TripBookshelf.markSize))
            .accessibilityHidden(true)
    }
}

/// 「投稿日でまとめています」の線の札（板 Trips・TripBook: 撮影日の無い写真だけの旅）。
/// text-2 の字に白 14% の線
struct UploadDateChip: View {
    var body: some View {
        Text(L("投稿日でまとめています", "Grouped by upload date"))
            .font(JPFont.caption)
            .foregroundStyle(WebTheme.text2)
            .padding(.horizontal, JPSpace.xs)
            .padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: JPRadius.s)
                .strokeBorder(WebTheme.line, lineWidth: JPStroke.hairline))
    }
}

extension View {
    /// 本棚の描き置き（`drawingGroup`）。UI テストで重さを測るときだけ外せる（`-JPPreviewShelfCost nogroup`・Mac run 2239）
    @ViewBuilder
    func shelfDrawingGroup() -> some View {
        if PreviewSession.shelfSkipsDrawingGroup {
            self
        } else {
            drawingGroup()
        }
    }
}
