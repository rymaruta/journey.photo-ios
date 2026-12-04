import SwiftUI
import UIKit

/// 旅の記録の棚（札 #714・2026-11-23 owner 決定）。マイページの「旅の記録」のタブと、人のページの「すべての旅」の中身。
///
/// **年ごとの段に背表紙を並べる本棚**（数と決まりは `TripBookshelf`）。投稿した旅と端末の旅を同じ棚に並べ、
/// 端末の旅は背に iPhone の印、自分だけの旅は鍵の印を付ける。背表紙を押すと本を開く動きで一冊が開く（`TripBookOpening`）。
///
/// **説明の文は旅が無いときの1行だけ**（2026-11-23 owner 判断: 前の「旅があっても出す」の決まりを改めた。
/// 画面を説明文で埋めず、形と言葉の短さで分からせる）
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

    /// 0冊のときの次の一手の題（下の「投稿」の行と同じ語・2026-10-16）
    nonisolated static var startTripTitle: String { L("旅の写真からまとめて", "From a trip in your photos") }

    nonisolated static var explanation: String { explanation(isMine: true) }

    /// 旅が無いときの1行（2026-11-23 owner「日本語として自然なのにして」・札 #714 のコメント）。
    /// アプリは近い日に撮った写真を1つの旅にまとめるので「同じ場所」ではなく「同じ旅」。人の棚は本人の操作を言わない
    nonisolated static func explanation(isMine: Bool) -> String {
        guard isMine else {
            return L("同じ旅で撮った写真が2枚載ると、旅の記録が一冊できます",
                     "Two photos from the same trip make one travel book")
        }
        return L("同じ旅で撮った写真を2枚載せると、旅の記録が一冊できます",
                 "Post two photos from the same trip to make a travel book")
    }

    /// 一冊の控え（背の県を旅が変わったときだけ引く・`TripBookshelf.BookMemo`）。
    /// 本を開く・閉じるたびにマイページが描き直されても、ここでは県を引き直さない（2026-11-24 判断）
    @State private var memo = TripBookshelf.BookMemo()

    private var books: [TripBookshelf.Book] {
        memo.books(posted: trips, device: deviceBooks.filter(TripBookshelf.showsOnShelf), names: deviceNames)
    }

    var body: some View {
        let books = self.books
        if books.isEmpty {
            // 空の状態（v2 Components 06: 明朝 20 の見出し → 1行 → 次の一手）。マイページは印なし（2026-11-12）。
            // 次の一手は自分の棚だけ（下の「投稿」と同じ道 `TabRouter.openPost`）
            EmptyState(icon: nil, title: L("まだ旅はありません", "No trips yet"), message: Self.explanation(isMine: isMine),
                       actionTitle: isMine ? Self.startTripTitle : nil,
                       actionIdentifier: "trips.emptyStart",
                       action: isMine ? { TabRouter.shared.openPost(.trip) } : nil)
                .padding(.horizontal, JPSpace.gutter)
        } else {
            TripBookshelfView(books: books) { book in
                switch book.source {
                case .posted(let trip):
                    TripBookView(trip: trip, isPublic: isPublic, isMine: isMine)
                case .device(let trip):
                    DeviceTripBookView(trip: trip, name: book.name)
                }
            }
        }
    }
}

/// 年ごとの段の本棚。押した一冊は本を開く動き（`BookStageModel`）のあと `open` の画面で開く
struct TripBookshelfView<Opened: View>: View {

    let books: [TripBookshelf.Book]
    @ViewBuilder let open: (TripBookshelf.Book) -> Opened

    @Namespace private var bookSpace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 棚の幅（折り返しの計算）。測るまでは 390pt の iPhone の幅で見積もる
    @State private var width: CGFloat = 390
    /// 開いている一冊（一冊の頁）
    @State private var presented: TripBookshelf.Book?
    /// 引き出す・めくる段取り。**棚はこれを見張らない**（動くたびに棚を作り直さない）
    @StateObject private var stage = BookStageModel()
    /// 押さえて浮かせている背（2026-11-25 判断・案 3）。**棚は見張らない**（見張るのは背の枠と振動の子だけ）
    @StateObject private var lifter = SpineLifter()

    private static var space: String { TripBookshelf.coordinateSpace }

    var body: some View {
        let shelves = TripBookshelf.shelves(books)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(shelves) { shelf in
                yearHeader(shelf)
                // 押せる幅は背の幅＋間（間の半分ずつを両側に・`spineSlot`）。段の幅もその分で数える
                let inner = max(0, Double(width) - Double(JPSpace.gutter) * 2)
                let rows = TripBookshelf.rows(widths: shelf.books.map { TripBookshelf.spineWidth(photos: $0.photoCount)
                                                                        + TripBookshelf.spineGap },
                                              available: inner + TripBookshelf.spineGap, gap: 0)
                VStack(alignment: .leading, spacing: TripBookshelf.rowGap) {
                    ForEach(rows, id: \.first) { row in
                        shelfRow(row.map { shelf.books[$0] })
                    }
                }
                .padding(.bottom, JPSpace.s)
            }
        }
        .coordinateSpace(.named(Self.space))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
            if $0 > 0 { width = $0; stage.shelfWidth = $0 }
        }
        // 引き出す先を決める: 縦の送りの見えている所の中の棚の位置と、見えている高さ
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .scrollView) } action: { stage.shelfInScroll = $0 }
        .background {
            Color.clear
                .containerRelativeFrame(.vertical) { length, _ in length }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { stage.visibleHeight = $0 }
                .accessibilityHidden(true)
        }
        // 開いている一冊（本の層）。棚の上に重ね、動いている間は棚への押しを止める
        .overlay(alignment: .topLeading) {
            BookStageLayer(model: stage, namespace: bookSpace)
        }
        .navigationDestination(item: $presented) { book in
            open(book)
                .modifier(TripBookOpening(book: book, namespace: bookSpace, animated: !reduceMotion))
        }
        // 一冊の頁が閉じた（「戻る」・下へ引いた）: 表紙を戻して棚へ帰す。
        // 2026-11-25 判断（案 3）: 帰り着いた時の振動はやめた（振動はずらして替わった時と開き切った時だけ）
        .onChange(of: presented) { old, new in
            guard old != nil, new == nil else { return }
            stage.close {}
        }
        .onDisappear {
            lifter.lift(nil)
            if presented == nil { stage.reset() }
        }
        // ずらして別の背に替わった時の軽い振動（見張るのはこの子だけ）
        .background {
            SpineSlideFeedback(lifter: lifter)
            // UI テストの事実取り（`-JPPreviewPullProbe YES` のときだけ・Mac の回 1798）
            if PreviewSession.pullProbe { SpineSlideProbeView() }
        }
    }

    /// 押さえて浮かせてよいか（本が開く・閉じる動きの最中は受けない）
    private var canLift: Bool { presented == nil && !stage.isBusy && stage.stage == nil }

    /// 背表紙を押した（長押しの「開く」も同じ）。動きを減らす設定ではすぐ開く
    private func openBook(_ book: TripBookshelf.Book) {
        guard presented == nil, !stage.isBusy, stage.stage == nil else { return }
        if reduceMotion {
            presented = book
        } else {
            stage.open(book) { presented = book }
        }
    }

    private func yearHeader(_ shelf: TripBookshelf.Shelf) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
            Text(verbatim: "\(shelf.year)")
                .font(JPFont.number(13, weight: .semibold))
                .foregroundStyle(WebTheme.text2)
            Text(L("\(shelf.books.count)冊", shelf.books.count == 1 ? "1 trip" : "\(shelf.books.count) trips"))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, 14)
        .padding(.bottom, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// 1段。背表紙は下でそろえ、下に棚板（`ShelfPlank`）
    private func shelfRow(_ row: [TripBookshelf.Book]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(row) { book in
                    spine(book)
                }
            }
            // 押して・ずらして・離して開く（2026-11-25 判断・人間工学の案 3・`SpineSlideCatcher`）。
            // 押せる幅は背の幅＋間（`hitWidth`）で、並びと同じ順に左から数える
            .background {
                SpineSlideCatcher(
                    slots: row.map { TripBookshelf.hitWidth(photos: $0.photoCount) },
                    // 受けるかは押した時に読む（描いた時の値を渡すと、閉じる動きのあと棚が描き直されるまで押せなくなる）
                    isEnabled: true,
                    onLift: { index in
                        guard canLift || index == nil else { return }
                        lifter.lift(index.flatMap { row.indices.contains($0) ? row[$0].id : nil })
                    },
                    onSwitch: { lifter.switched() },
                    onOpen: { index in
                        guard row.indices.contains(index) else { return }
                        openBook(row[index])
                    })
            }
            .frame(maxWidth: .infinity, minHeight: TripBookshelf.rowHeight, alignment: .bottomLeading)
            // 背の当たりが間の半分ずつ外へ出る分、段の左を詰める（背の見た目の位置は前と同じ）
            .padding(.horizontal, JPSpace.gutter - CGFloat(TripBookshelf.spineGap / 2))
            ShelfPlank()
        }
    }

    /// 背表紙。**押すのは段の指の部品**（`SpineSlideCatcher`・押して・ずらして・離して開く）。ボタンにしない——
    /// ボタンは押した背に指が縛られ、ずらして隣に替えられない。読み上げでは今どおりボタンとして「開く」
    private func spine(_ book: TripBookshelf.Book) -> some View {
        BookSpineSlot(book: book, hider: stage.hider, lifter: lifter, reduceMotion: reduceMotion)
        // 本を引き出す元の枠（棚の座標・知らせない）と、表紙を先に読んでおく
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named(TripBookshelf.coordinateSpace)).insetBy(dx: CGFloat(TripBookshelf.spineGap / 2), dy: 0)
        } action: { stage.spineFrames[book.id] = $0 }
        .task(id: book.id) { await BookCoverCache.prefetch(book) }
        // 長押しは本の形で表紙だけ見る（中は開かない）。「開く」で開く
        .contextMenu {
            Button {
                openBook(book)
            } label: {
                Label(L("開く", "Open"), systemImage: "book")
            }
        } preview: {
            BookCoverFace(book: book, image: BookCoverCache.image(for: book))
                .frame(width: BookCoverFace.size.width, height: BookCoverFace.size.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TripBookshelf.spokenLabel(book))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { openBook(book) }
        .accessibilityIdentifier(book.isDevice ? "trips.deviceBook" : "trips.book")
    }
}

/// 棚の板（2026-12-04 判断・布装）。前の灰の平らな帯をやめ、暗い板に上の縁の細い光と、本の下に接する影を付けた。
/// 高さは前と同じ 6pt（段の並びは変えない）。本の下の影は板の上に重ねるだけで、場所を取らず、押しも受けない
struct ShelfPlank: View {
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.white.opacity(TripBookshelf.plankEdgeOpacity))
                .frame(height: CGFloat(TripBookshelf.plankEdge))
            LinearGradient(colors: [ProMarkColors.color(TripBookshelf.plankTop),
                                    ProMarkColors.color(TripBookshelf.plankBottom)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: CGFloat(TripBookshelf.plankBoard))
            LinearGradient(colors: [Color.black.opacity(0.9), Color.black.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: CGFloat(TripBookshelf.plankUnder))
        }
        .overlay(alignment: .top) {
            LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(TripBookshelf.contactShadowOpacity)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: CGFloat(TripBookshelf.contactShadowHeight))
                .offset(y: -CGFloat(TripBookshelf.contactShadowHeight))
                .allowsHitTesting(false)
        }
        .accessibilityHidden(true)
    }
}

/// 背表紙の枠。**押せる所は背の幅＋間**（間の半分ずつを両側に・隣の背との真ん中で区切る）。
/// 引き出している一冊の背は隠す（棚に隙間が空く）。見張るのはここだけ（棚ぜんぶを作り直さない）。
/// 見張るのは「どの一冊を出しているか」だけ（`BookSpineHider`）。開く・閉じる動きの1段ずつでは作り直さない（2026-11-24 判断）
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
            .modifier(SpineLiftLook(lifted: lifter.liftedId == book.id, reduceMotion: reduceMotion))
            .opacity(hider.hiddenId == book.id ? 0 : 1)
            .padding(.horizontal, CGFloat(TripBookshelf.spineGap / 2))
            .contentShape(Rectangle())
    }
}

/// 押さえて浮かせた背（2026-11-25 判断・案 3）: 持ち上がって明るくなり、真鍮の細い縁で「いま離せばこれが開く」を
/// 形でも見せる（黒地の上なので真鍮）。動きを減らす設定では浮かせず、明るくなるだけ（前の押した時と同じ）
struct SpineLiftLook: ViewModifier {
    let lifted: Bool
    let reduceMotion: Bool

    nonisolated static let offset: CGFloat = 12
    nonisolated static let brightness: Double = 0.12
    /// 縁の太さ。背の外へこの分だけ広げた線を、背の後ろに描く（線の内側の半分も背の外に収まる）
    nonisolated static let ringWidth: CGFloat = 1.5

    func body(content: Content) -> some View {
        content
            .brightness(lifted ? Self.brightness : 0)
            // 縁は背の外側だけ（背の後ろに置き、背より一回り大きく描く）。真鍮は布の上にかけない（黒地の上だけ・板の決まり）
            .background {
                if lifted {
                    UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 2,
                                           bottomTrailingRadius: 2, topTrailingRadius: 3)
                        .stroke(WebTheme.accent, lineWidth: Self.ringWidth)
                        .padding(-Self.ringWidth)
                        .accessibilityHidden(true)
                }
            }
            .offset(y: lifted && !reduceMotion ? -Self.offset : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: lifted)
    }
}

/// 背表紙（案の頁「背表紙」）。上に表紙の写真の窓、地は撮った月の色の布、縦書きの明朝で旅でいちばん多い県
/// （取れなければ旅の名前・`Book.spineText`）、下に月。
/// 2026-12-04 判断（案A「布装」）: 窓は細い暗い縁と上の内側の影で貼った札に、題はごく弱い型押しの影（下に 1pt の黒）、
/// 月の上に空押しの帯2本。真鍮は布の上に置かない（黒地の上だけ）。数は `TripBookshelf` の「布装」
struct BookSpine: View {

    let book: TripBookshelf.Book

    var body: some View {
        let width = TripBookshelf.spineWidth(photos: book.photoCount)
        let height = TripBookshelf.spineHeight(days: book.days)
        let marks = (book.isDevice ? 1 : 0) + (book.isPrivate ? 1 : 0)
        let title = TripBookshelf.spineTitle(book.spineText,
                                             maxCharacters: TripBookshelf.spineTitleCapacity(height: height, marks: marks))
        VStack(spacing: 0) {
            window(width: width)
            if book.isDevice { mark("iphone") }
            if book.isPrivate { mark("lock.fill") }
            // 1字ずつ同じ高さの箱に入れる（字の行の高さで並びが割れない・`TripBookshelf.titleBox`）
            VStack(spacing: 0) {
                ForEach(Array(title.enumerated()), id: \.offset) { _, char in
                    let glyph = TripBookshelf.spineGlyph(char)
                    titleGlyph(glyph.text)
                        .rotationEffect(.degrees(glyph.rotated ? 90 : 0))
                        .frame(width: width, height: TripBookshelf.titleBox)
                }
            }
            .padding(.top, TripBookshelf.titleTop)
            Spacer(minLength: 0)
            if TripBookshelf.showsBands(height: height, marks: marks, characters: title.count) {
                VStack(spacing: CGFloat(TripBookshelf.bandSpacing)) {
                    band
                    band
                }
                .padding(.horizontal, CGFloat(TripBookshelf.windowInset) + 1)
                .padding(.bottom, CGFloat(TripBookshelf.bandToMonth))
                .accessibilityHidden(true)
            }
            VStack(spacing: 1) {
                Text(verbatim: "\(book.month)")
                    .font(.system(size: TripBookshelf.monthSize, weight: .semibold).monospacedDigit())
                Text(L("月", ""))
                    .font(.system(size: TripBookshelf.monthSize))
            }
            .foregroundStyle(Color.white.opacity(0.75))
            .padding(.bottom, 6)
        }
        .frame(width: width, height: height)
        .background { BookCloth(color: book.cloth) }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 1,
                                          bottomTrailingRadius: 1, topTrailingRadius: 2))
    }

    /// 表紙の写真の窓。背の端から `windowInset` だけ内へ寄せ、細い暗い縁と上の内側の影で、布に貼った札に見せる。
    /// 窓の塊の高さは前と同じ `windowHeight`（題の入る字の数を変えない）
    private func window(width: Double) -> some View {
        let inset = CGFloat(TripBookshelf.windowInset)
        return BookCoverImage(book: book, side: CGFloat(TripBookshelf.spineMaxWidth))
            .frame(width: CGFloat(width) - inset * 2, height: CGFloat(TripBookshelf.windowHeight) - inset - 2)
            .clipped()
            .overlay(alignment: .top) {
                LinearGradient(colors: [Color.black.opacity(TripBookshelf.windowShadeOpacity), Color.black.opacity(0)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: CGFloat(TripBookshelf.windowShadeHeight))
            }
            .overlay {
                Rectangle().strokeBorder(Color.black.opacity(TripBookshelf.windowBorderOpacity), lineWidth: 0.5)
            }
            .padding(.top, inset)
            .padding(.bottom, 2)
            .frame(width: CGFloat(width))
    }

    /// 題の1字。下に 1pt の黒い字を敷いて、布に押した型押しに見せる（影の修飾子は使わない。字を2回描くだけで軽い）
    private func titleGlyph(_ text: String) -> some View {
        let font = Font.custom(JPFont.displayName, fixedSize: TripBookshelf.titleSize)
        return Text(verbatim: text)
            .font(font)
            .foregroundStyle(Color.white)
            .background {
                Text(verbatim: text)
                    .font(font)
                    .foregroundStyle(Color.black.opacity(0.32))
                    .offset(y: 1)
                    .accessibilityHidden(true)
            }
    }

    /// 空押しの帯1本（暗い 1pt の上に明るい 1pt）
    private var band: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.black.opacity(0.30)).frame(height: CGFloat(TripBookshelf.bandLine))
            Rectangle().fill(Color.white.opacity(0.09)).frame(height: CGFloat(TripBookshelf.bandLine))
        }
    }

    private func mark(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(height: 12)
            .padding(.top, 5)
            .accessibilityHidden(true)
    }
}

extension BookSpine: Equatable {
    /// 背の見た目を決める値が同じなら描き直さない（2026-11-24 判断・開く・閉じるたびに棚の背をすべて組み直していた）
    nonisolated static func == (lhs: BookSpine, rhs: BookSpine) -> Bool {
        TripBookshelf.SpineLook(lhs.book) == TripBookshelf.SpineLook(rhs.book)
    }
}

/// 布の地（2026-12-04 判断・案A「布装」）。月の色を布の色（`TripBookshelf.clothLook`）にし、ごく弱い織り目
/// （`ClothWeave` の小さな絵を敷き詰める）と、丸みの陰（`clothShade` の1枚のグラデーション）を重ねる。
/// 層はこの3枚だけ。ぼかしは使わない（棚の背の数だけ描くので）
struct BookCloth: View {
    let color: UInt32

    var body: some View {
        ZStack {
            ProMarkColors.color(TripBookshelf.clothLook(color))
            Image(uiImage: ClothWeave.tile)
                .resizable(resizingMode: .tile)
            LinearGradient(stops: TripBookshelf.clothShade.map {
                               .init(color: ($0.white ? Color.white : Color.black).opacity($0.opacity), location: $0.location)
                           },
                           startPoint: .leading, endPoint: .trailing)
        }
    }
}

/// 背の窓の小さな表紙。**縮めた画像だけを読む**（投稿した旅は 256px の `pinImageURL`、端末の旅は辺の 3 倍の画素）
struct BookCoverImage: View {
    let book: TripBookshelf.Book
    let side: CGFloat

    var body: some View {
        switch book.source {
        case .posted(let trip):
            if let cover = trip.cover {
                RemoteImage(url: cover.pinImageURL, alignment: cover.gridAlignment)
            } else {
                BookCloth(color: book.cloth)
            }
        case .device(let trip):
            if let cover = trip.cover {
                LibraryThumbView(id: cover.id, side: side)
            } else {
                BookCloth(color: book.cloth)
            }
        }
    }
}

/// 本の表紙（約 196×266pt）。長押しで見る形と、開くときにめくれる表紙。
/// **絵は読み終えたものを受け取って描くだけ**（`BookCoverCache`）。無ければ布の色だけ（読み込みの輪は出さない）
struct BookCoverFace: View {
    nonisolated static let size = CGSize(width: 196, height: 266)

    let book: TripBookshelf.Book
    let image: UIImage?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: Self.size.width, height: Self.size.height)
                    .clipped()
            } else {
                BookCloth(color: book.cloth)
            }
            LinearGradient(stops: [.init(color: Color.black.opacity(TripStyle.coverCardShade), location: 0),
                                   .init(color: Color.black.opacity(0), location: 0.6)],
                           startPoint: .bottom, endPoint: .top)
            VStack(alignment: .leading, spacing: 2) {
                Text(book.title)
                    .font(JPFont.display(22, relativeTo: .title2))
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(2)
                Text(L("\(book.year)年\(book.month)月", "\(book.month)/\(book.year)"))
                    .font(JPFont.mono(13, relativeTo: .footnote))
                    .foregroundStyle(WebTheme.muted)
            }
            .padding(JPSpace.m)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        // 背の側（左）に布の帯。本の形に見せる
        .overlay(alignment: .leading) {
            BookCloth(color: book.cloth).frame(width: 10)
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 2,
                                          bottomTrailingRadius: 6, topTrailingRadius: 6))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TripBookshelf.spokenLabel(book))
    }
}

/// 「投稿日でまとめています」の線の札（板 Trips・TripBook: 撮影日の無い写真だけの旅）。
/// 黒地の上は text-2 の字に白 14% の線、写真の上は白の字に黒 45% の地・白 30% の線
struct UploadDateChip: View {
    var onPhoto = false

    var body: some View {
        Text(L("投稿日でまとめています", "Grouped by upload date"))
            .font(JPFont.caption)
            .foregroundStyle(onPhoto ? WebTheme.foreground : WebTheme.text2)
            .padding(.horizontal, JPSpace.xs)
            .padding(.vertical, 1)
            .background(onPhoto ? Color.black.opacity(0.45) : Color.clear, in: RoundedRectangle(cornerRadius: JPRadius.s))
            .overlay(RoundedRectangle(cornerRadius: JPRadius.s)
                .strokeBorder(onPhoto ? Color.white.opacity(0.3) : WebTheme.line, lineWidth: JPStroke.hairline))
    }
}
