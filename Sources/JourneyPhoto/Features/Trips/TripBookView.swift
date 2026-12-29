import SwiftUI
import UIKit

/// 旅の一冊（板 03）。
///
/// **表紙 → 数字 → たどった場所 → 日ごとのページ → 終わりの所**の順に、下へ流れる1本の読み物にする。
/// 写真を「並べる」のではなく「読ませる」——ここが一覧との違い。
///
/// 札 #859（2026-12-09 owner 承認・案の頁「今の一冊を、細部まで磨く」）: 上のバーは表紙の間は「戻る」だけ、数字はいつも3つ、
/// たどった場所の下に1か所1行、日の区切りに枚数といまの日の表示、題の無い縦長の2枚並び、終わりの所（前と次の一冊）。
/// 部品は端末の一冊と同じ（`TripBookParts`）、決まりと数は `TripBookReading`
struct TripBookView: View {

    /// 開いたときの旅。**描くのは `book`**（消した写真を落としたもの）
    let trip: TripBook.Trip
    /// 写真に個別ページが在るか（`PhotoDetailView.fromPublicFeed`）。
    /// **公開一覧に載っている写真だけ真**（`LikedPhotos.fromPublicFeed`）——旅は自分の
    /// 写真から作るので、投稿直後の写真はページがまだ無い。一覧を持たない入口は既定の偽
    /// （必ず開ける `/?photo=` に落ちる）
    var isPublic: (Photo) -> Bool = { _ in false }
    /// 自分の一冊か。人のプロフィールから開いた一冊は偽で、「この一冊を送る」を出さない
    /// （`TripBook.canShare(_:isMine:)`・2026-10-16 判断）。
    /// **既定の値を置かない**（2026-11-23 判断）: 前は既定が真で、入口が渡し忘れると人の一冊でも画像を送れる形だった。
    /// 開く側が、自分の写真から作った一冊かを必ず書く（`OthersPhotoExportGuardTests`）
    var isMine: Bool
    /// 投稿したすぐあとに開いた一冊だけ: 新しい県に色がついた1行（`TripPostedView`）
    var arrival: NewPrefecture? = nil

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var hidden: ModerationStore
    /// 一冊から落とす「見せない」の写し。**戻ってきたとき（`onAppear`）に取る**
    /// （`CollectionPhotosScreen` と同じ）。旅は開いた時点の値なので、ここから開いた
    /// 詳細で消した写真が、戻っても表紙・数字・ページに残っていた
    @State private var dropped = ModerationSnapshot()
    /// 戻るスワイプ途中の `onAppear` でページを消さない印（`FrontConfirm`）
    @State private var front = FrontConfirm()
    @State private var frontSettle: Task<Void, Never>?

    /// 消した・非公開にした写真を落とした一冊
    private var book: TripBook.Trip { Self.visible(trip, dropped: dropped) }
    /// 共有する1枚の画像（`TripBookCard`）。**作れるまでは文だけを配る**（表紙が読めない・圏外でも共有できる）
    @State private var cardURL: URL?
    /// その画像を作った人。**人が替わったときだけ**共有を文に戻す（表紙が替わっただけなら前の画像のまま・
    /// 同じファイルを上書きするので、作り直しの間に共有のボタンが文に切り替わらない）
    @State private var cardOwner: String?
    /// 旅をストーリーに（`TravelStorySheet`）
    @State private var showStory = false
    /// 一冊の中身（距離・数字・たどった場所・行）。一冊が替わったときだけ数える。**数え終えるまでは骨組み**
    @State private var summary: TripBookReading.Summary?
    /// 縦の動画にする中身（`TripReel.plan`）。一冊を数えるときに一緒に作る。公開した写真が2枚未満なら nil（入口を出さない）
    @State private var reelPlan: TripReel.Plan?
    @State private var showReel = false
    /// 日の見出しの下の「その日のことば」（デザインの頁24 案4・自分の一冊だけ）
    @StateObject private var dayWords = DayWordsModel()
    /// 書く、直すシートで開いている日
    @State private var editingWords: DayWordsEdit?
    /// ほかの人の一冊の「同じ順で旅行プランにする」を押した（`TripRouteCopyHost` が受けて false に戻す）
    @State private var copyingRoute = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                cover
                // ほかの人の一冊は、表紙の下に持ち主（押すとプロフィール）
                if !isMine, let owner = Self.owner(of: book) {
                    TripBookOwnerRow(userId: owner.userId, name: owner.name)
                }
                // 旅のひとこと（先頭の写真の説明・`TripBook.word`）と、新しく色がついた県
                TripBookWordLine(text: TripBook.word(of: book)?.text ?? "")
                    .padding(.top, JPSpace.s)
                if let arrival {
                    NewPrefectureLine(arrival: arrival).padding(.top, JPSpace.m)
                }
                TripBookFigureRow(figures: summary?.figures)
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.top, JPSpace.m)
                reelButton
                if let stops = summary?.stops, !stops.isEmpty {
                    TripBookRouteCard(stops: stops, routeLine: summary?.routeLine, trace: summary?.trace, isPublic: isPublic)
                        .padding(.horizontal, JPSpace.gutter)
                        .padding(.top, JPSpace.xl)
                }
                pages
                // 次の旅の種（頁23の案5）。自分の一冊だけ。種が無ければ何も出さない
                if isMine {
                    NextTripSeedsSection(book: book)
                } else {
                    TripRouteCopyHost(book: book, isRequested: $copyingRoute)
                }
                TripBookColophon(note: TripBookReading.colophonNote(byUploadDate: TripStyle.groupedByUploadDate(book.photos)))
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.top, CGFloat(TripBook.daySpacing))
            }
            .padding(.bottom, JPSpace.emptyTop)
            // 横の払いは UIKit のパンで受ける（`TripDayFlipCatcher`）
            .tripDayFlipCatcher()
        }
        // 日のページを左右でめくる（札 #714・`TripDayFlip`）。行の id は `TripBook.pageRows` の見出しの id（`TripBookReading.summary`）
        .modifier(TripDayFlip(dayIDs: summary?.dayIDs ?? []))
        .webScreen()
        // **共有は下端の白い全幅「この一冊を送る」に一本化**（v2 の板 TripBookShare の C-1・2026-10-14）。
        // 右上の印は探しにくく、何を配るのか分からなかった。写真のある画面なので主ボタンは白
        // （`JPPillStyle.main(onPhoto: true)`）。自分だけの一冊は出さない（`TripBook.canShare`）
        .safeAreaInset(edge: .bottom) {
            if TripBook.canShare(book, isMine: isMine) {
                HStack(spacing: JPSpace.xs) {
                    shareButton
                    storyButton
                }
                // 一冊を数え終えるまでは薄くして押せない（札 #859・案の頁「読み込み中」）
                .opacity(summary == nil ? 0.35 : 1)
                .allowsHitTesting(summary != nil)
                .jpBottomBar()
            } else if !isMine {
                TripRouteCopyBar(book: book) { copyingRoute = true }
            }
        }
        // 旅をストーリーに（第9章・2026-11-12 判断）。一冊はもう帰ってきた旅なので、搭乗券は「ただいま」から
        // 旅を縦の動画にする（次のおすすめ6案の案2・2026-12-13 判断）
        .sheet(isPresented: $showReel) {
            if let reelPlan {
                TripReelView(plan: reelPlan, name: book.id)
            }
        }
        .sheet(item: $editingWords) { edit in
            DayWordsEditorSheet(edit: edit, model: dayWords, backend: dayWordsBackend)
        }
        // 自分のことばを読む（人が替わったら前の人の分を消して読み直す）。人の一冊では読まない
        .task(id: isMine ? auth.userId : nil) {
            dayWords.isPro = auth.isAdmin || MyProfileCache.shared.profile(for: auth.userId)?.isPro == true
            await dayWords.open(owner: isMine ? auth.userId : nil, backend: dayWordsBackend)
        }
        .sheet(isPresented: $showStory) {
            if let story = storySource {
                TravelStorySheet(leadURL: story.lead, filmURLs: story.film, facts: story.facts, phase: .home)
            }
        }
        .onAppear {
            switch front.appear() {
            case .first:
                dropped = hidden.snapshot
            case .returning:
                frontSettle?.cancel()
                frontSettle = Task {
                    try? await Task.sleep(nanoseconds: FrontConfirm.settleNanoseconds)
                    guard !Task.isCancelled, front.confirm() else { return }
                    dropped = hidden.snapshot
                }
            }
        }
        .onDisappear {
            frontSettle?.cancel()
            frontSettle = nil
            front.disappear()
        }
        // 題は戻る文字と読み上げのために持つ。上のバーに出すのは、表紙の題が上に届いてから（`TripBookChrome`）
        .navigationTitle(TripBook.title(of: book))
        .navigationBarTitleDisplayMode(.inline)
        .modifier(TripBookChrome(title: TripBook.title(of: book), pills: summary?.pills ?? [:]))
        // 一冊（写真の並び）が替わったときだけ数える（消した写真を落としたときも）
        // **数えるのは画面の処理の外**（`TripBookReading.offMain`）。id が替わったら前の計算は取り消して捨てる
        .task(id: book.photos.map(\.id)) {
            let trip = book
            guard let made = await TripBookReading.offMain({ TripBookReading.summary(of: trip) }) else { return }
            summary = made
            let distance = made.distance
            reelPlan = await TripBookReading.offMain({ TripReel.plan(of: trip, distance: distance) }) ?? nil
        }
        // 開いたときに1回だけ作っておく（押してから待たせない）。同じ旅なら同じファイルを上書き。
        // **表紙・枚数が変わったら作り直す**（表紙はいいねの数で選ぶので、写真が同じでも替わる）
        // **人が替わったら作り直す**（サインアウトしても この画面は残る。前の人の画像を指したままにしない）
        .task(id: "\(book.id)|\(book.cover?.id ?? "")|\(book.photos.count)|\(auth.userId ?? "")") {
            if cardOwner != auth.userId { cardURL = nil }
            cardOwner = auth.userId
            // **本を開く動きの間は作らない**（大きな表紙を読んでカードを描くのは、開き切ってから・2026-11-24 判断）
            try? await Task.sleep(nanoseconds: UInt64(TripBookMotion.openTotal * 1_000_000_000))
            guard !Task.isCancelled else { return }
            // **作れなかったら前の画像を捨てる**（表紙・枚数が替わったのに前の1枚を配っていた・
            // eaf0c48 のレビュー）。取り消されただけ（すぐ次の作り直しが来る）なら触らない
            let made = await makeCard()
            if !Task.isCancelled { cardURL = made }
        }

    }

    /// 「15秒の動画にする」（次のおすすめ6案の案2・2026-12-13 判断）。数字の下に置く——下の帯は「送る」と
    /// 「ストーリーに」で埋まっているので、帯を詰めずに一冊の流れの中に置いた。自分の一冊で、公開した写真が2枚以上のときだけ
    @ViewBuilder
    private var reelButton: some View {
        if TripBook.canShare(book, isMine: isMine), reelPlan != nil {
            Button { showReel = true } label: {
                Label(L("15秒の動画にする", "Make a 15-second video"), systemImage: "play.rectangle")
                    .jpOutlineButton(.inline)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.m)
            .accessibilityIdentifier("trips.reel")
        }
    }

    /// 下端の「この一冊を送る」。**配るのは表紙と題・期間・数字を載せた1枚**（2026-09-30）。
    /// 作れるまでは題と期間の文（URL を持たない理由は `TripBook.shareText`）
    @ViewBuilder
    private var shareButton: some View {
        if let cardURL {
            // 共有シートに題を出す（ファイル名を出さない）
            ShareLink(item: cardURL, preview: SharePreview(TripBook.tripTitle(of: book))) { shareLabel }
                .buttonStyle(.plain)
                .accessibilityIdentifier("trips.share")
        } else {
            ShareLink(item: TripBook.shareText(of: book)) { shareLabel }
                .buttonStyle(.plain)
                .accessibilityIdentifier("trips.share")
        }
    }

    /// 旅をストーリーに（第9章「旅の一冊 →『ストーリーに』→ 払う → 共有」）。「この一冊を送る」の横に置く
    /// （章は「この一冊を送る」の中に足す案。押す回数を増やさないよう、同じ帯に並べた・2026-11-12 判断）。
    /// 載せるのは**全体に公開した写真だけ**（`CollectionScreen.isShareable`）。1枚も無ければ出さない
    @ViewBuilder
    private var storyButton: some View {
        if storySource != nil {
            Button { showStory = true } label: {
                Text(L("ストーリーに", "To your story"))
                    .jpPillButton(.outline, height: JPHeight.primaryButton)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: 150)
            .accessibilityIdentifier("trips.story")
        }
    }

    /// 先頭は旅の最後の1枚（ただいまの場所）、フィルムの帯は始め・中ほど・終わり（全体に公開した写真だけ・`TravelStory.source`）
    private var storySource: TravelStory.Source? {
        let last = book.photos.last(where: CollectionScreen.isShareable)
        let name = last?.displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return TravelStory.source(of: book, name: name, distance: summary?.distance)
    }

    private var shareLabel: some View {
        Label(Self.shareTitle, systemImage: "square.and.arrow.up")
            .jpPillButton(.main(onPhoto: true))
    }

    nonisolated static var shareTitle: String { L("この一冊を送る", "Send this trip book") }

    /// 共有する1枚を作って、端末の一時置き場に書く。**作れなければ nil**（文で共有する）。
    /// 描くのは**画面の処理の外で**（写真の展開と JPEG の書き出しで画面を引っかけない）
    private func makeCard() async -> URL? {
        let owner = auth.userId
        guard owner != nil else { return nil }
        var cover: Data?
        if let url = book.cover?.detailImageURL {
            cover = await TripBookCardRenderer.coverData(url)
        }
        guard !Task.isCancelled else { return nil }
        let lines = TripBookCard.lines(of: book, distance: summary?.distance
            ?? TravelDistance.countableTotal(of: book.photos, timeZone: book.timeZone))
        let focal = book.cover?.focalPoint
        let data = await Task.detached(priority: .utility) {
            TripBookCardRenderer.render(lines, cover: cover, focal: focal)
        }.value
        // 🔴 **作っている間に人が替わっていたら書かない**。サインアウトの片付け（`TripBookCard.removeAll`）の
        // 後に書くと、前の人の表紙の写真が次の人の端末に残った（6ff1954 のレビュー）
        guard !Task.isCancelled, !data.isEmpty, auth.userId == owner, owner != nil else { return nil }
        return TripBookCard.write(data, for: book)
    }

    // MARK: - 表紙

    /// 写真 → 眉 → 題 → 期間の範囲（板 TripBook）。形は `TripBookCover`
    private var cover: some View {
        // 題が期間（撮影地の無い旅）なら期間を重ねない（`TripStyle.coverDateLine`）
        let quick = BookCoverCache.image(posted: book)
        return TripBookCover(title: TripBook.title(of: book), dateLine: TripStyle.coverDateLine(book),
                             shape: book.cover.map { Self.coverShape($0, quick: quick) }) {
            if let cover = book.cover {
                // 縮めて読む部品には替えない（2026-10-31 判断・札 #429）。縦長の表紙（390×520）は
                // 元の画像とほぼ同じ画素が要り縮まない。同じ大きさの写真の詳細で替えた回は、メモリが減らず
                // 閉じた後に増えた（`PhotoDetailView.heroImage` の注記）
                // 頁が広がっている間は棚で読んでおいた表紙を描き、大きな写真は開き切ってから（2026-11-24・`TripBookCoverPhoto`）
                TripBookCoverPhoto(cover: cover, quick: quick)
            }
        } badge: {
            // 撮影日の無い写真だけの旅（投稿した日でまとめた）
            if TripStyle.groupedByUploadDate(book.photos) {
                UploadDateChip()
            }
        }
    }

    /// 表紙の形。写真の寸法、無ければ（古い投稿）棚で読んだ絵の寸法。どちらも無ければ 3 対 2 の枠に全体を収める
    static func coverShape(_ cover: Photo, quick: UIImage?) -> SpotScreen.HeroShape {
        SpotScreen.HeroShape(id: cover.id, ratio: cover.aspectRatio ?? SpotScreen.ratio(of: quick?.size))
    }

    // MARK: - ページ

    /// **日ごとの段に、写真を1枚ずつ大きく。** 一覧の格子と同じ見せ方にすると、
    /// 「一冊」にならない（板 03 は小さく3枚並べるが、ここは意図して変えない）。
    /// 題も文も無い縦長の写真が続く所だけ2枚を横に並べる（続けて1段まで・`TripBookReading.slots`・札 #859）
    ///
    /// **`LazyVStack` に平らに並べる（2026-10-02）。** 入れ子の `VStack` だと開いた瞬間に全ページの
    /// 元画像（`detailImageURL`）を読んでいた。間は行ごとの上の余白（`TripBook.pageRows`）
    private var pages: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if let rows = summary?.rows {
                ForEach(rows) { row in
                    Group {
                        switch row.kind {
                        case .header(let day):
                            dayHeader(day)
                        case .page(let photo, let dayPlace):
                            page(photo, dayPlace: dayPlace)
                        case .pair(let left, let right):
                            // 2枚並びの写真の下は撮影時刻だけ（題・文・曲・その日と違う撮影地のある写真は並べない）
                            TripBookPairRow(leftTime: TripStyle.pageTime(left), rightTime: TripStyle.pageTime(right)) {
                                pairImage(left)
                            } right: {
                                pairImage(right)
                            }
                        }
                    }
                    .padding(.top, row.topSpacing)
                    .padding(.bottom, row.bottomSpacing)
                }
            } else {
                TripBookPageSkeleton(showsPlace: true)
            }
        }
        .padding(.horizontal, JPSpace.gutter)
        // 1日目の見出しの行は中に `headerLead` を持つので、その分を引く（見出しの位置は前と同じ）
        .padding(.top, JPSpace.section - CGFloat(TripBook.headerLead))
    }

    /// 日の見出し（眉と右の枚数 → 明朝の地名・`TripBookDayHeading`）。地名は画面に出す形（`LocationMatch.display`）
    ///
    /// 自分の一冊だけ、見出しの下に「その日のことば」（`TripBookDayWordsRow`）
    private func dayHeader(_ day: TripBook.Day) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            TripBookDayHeading(number: day.number, monthDay: TripBook.monthDay(day.date), place: day.place,
                               count: day.photos.count, flipID: TripBookPageFlip.headerID(day: day.number))
            if isMine, auth.userId != nil {
                TripBookDayWordsRow(day: day, isFirstDay: TripBookPageFlip.headerID(day: day.number) == summary?.dayIDs.first,
                                    model: dayWords, backend: dayWordsBackend) { text in
                    let key = DayWords.key(day)
                    editingWords = DayWordsEdit(day: key, dayNumber: day.number, text: text,
                                                isKept: dayWords.words[key] != nil)
                }
            }
        }
    }

    private var dayWordsBackend: DayWordsModel.Backend { .live(environment.dayWords) }

    /// ページの写真。**寸法が分かれば、読み込む前に縦横比で枠を取る**（2026-10-02）——
    /// ページは `LazyVStack` で遅れて読むので、枠が無いと絵が出た瞬間に下のページが跳ねる
    ///
    /// **表示する幅に縮めて読む**（`DownsampledRemoteImage`・2026-10-03）。元の画像（1920px）を
    /// そのまま展開すると、通り過ぎたページの絵を抱えたまま長い旅でメモリが膨らみうる
    @ViewBuilder
    private func pageImage(_ photo: Photo) -> some View {
        if let ratio = photo.aspectRatio {
            DownsampledRemoteImage(url: photo.detailImageURL, contentMode: .fit, aspectRatio: CGFloat(ratio))
                .aspectRatio(ratio, contentMode: .fit)
        } else {
            DownsampledRemoteImage(url: photo.detailImageURL, contentMode: .fit)
        }
    }

    /// 2枚並びの1枚（3:4 の枠を覆う・縮めて読む）。押すと写真の詳細
    private func pairImage(_ photo: Photo) -> some View {
        photoLink(photo) {
            DownsampledRemoteImage(url: photo.detailImageURL, contentMode: .fill, alignment: photo.gridAlignment)
        }
    }

    /// 写真の詳細へ（`TripBookPhotoLink`）
    private func photoLink<Label: View>(_ photo: Photo, @ViewBuilder label: () -> Label) -> some View {
        TripBookPhotoLink(photo: photo, isPublic: isPublic, context: { book.photos }, label: label())
    }

    /// 1枚を大きく。写真のすぐ下に、題・本文1行・時刻・撮影地・曲の行（札 #859）
    private func page(_ photo: Photo, dayPlace: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            photoLink(photo) {
                pageImage(photo)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
            }
            // 写真は文字の端より左右 8 ずつ広げる（板 TripBook の margin 0 -8・写真が主役）
            .padding(.horizontal, -JPSpace.xs)

            // 表紙の下に出した旅のひとことは、写真の下でくり返さない
            let toldOnCover = TripBook.word(of: book)?.photoId == photo.id
            if Self.hasCaption(photo, dayPlace: dayPlace, toldOnCover: toldOnCover) {
                VStack(alignment: .leading, spacing: JPSpace.xxs) {
                    if !photo.displayTitle.isEmpty {
                        Text(photo.displayTitle)
                            .font(JPFont.rowTitle)
                            .foregroundStyle(WebTheme.foreground)
                    }
                    // 本文は1行（続きは写真の詳細で読む）
                    if !toldOnCover, let first = photo.paragraphs.first {
                        Text(first)
                            .font(JPFont.body)
                            .foregroundStyle(WebTheme.text2)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    // 撮影時刻と設定（板「07:12 24mm f/8」・等幅）
                    if let meta = TripStyle.pageMeta(photo) {
                        Text(meta)
                            .font(JPFont.meta)
                            .foregroundStyle(WebTheme.text3)
                    }
                    // 撮影地は**段の頭と違うときだけ**（同じ地名を毎枚くり返さない）
                    if let place = TripBookReading.extraPlace(photo, dayPlace: dayPlace) {
                        Text(LocationMatch.display(place))
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                    }
                    // その日に聴いていた曲（付けてあれば）
                    if let song = photo.song {
                        SongRow(song: song)
                            .padding(.top, 2)
                    }
                }
            }
        }
    }

    // MARK: - 計算

    /// 一冊から消した・非公開にした写真を落とす（`ModerationSnapshot.visible`・他の一覧と同じ）。
    /// 題・期間は開いたときのまま（`id` も変えない——共有の画像を同じファイルに書く）。
    ///
    /// **束の一冊（`groupId`）は、非公開にした写真を落とさない**（2026-10-07 判断）。束は公開・非公開に
    /// 関係なく一冊（`TripBook.groupTrips`）で、棚もそう数える。落とすと一冊の中だけ消えて、
    /// 棚の枚数とずれた。落とすのはブロック・通報と、**消した**写真（`ModerationSnapshot.deleted`）だけ
    nonisolated static func visible(_ trip: TripBook.Trip, dropped: ModerationSnapshot) -> TripBook.Trip {
        let photos: [Photo]
        if trip.groupId != nil {
            photos = BlockFilter.photos(trip.photos, blocked: dropped.blocked, reported: dropped.reported)
                .filter { !dropped.deleted.contains($0.id) }
        } else {
            photos = dropped.visible(trip.photos)
        }
        // 束の印・「自分だけ」の印も引き継ぐ（落とすと、開いた一冊で鍵と札の鍵が食い違う）
        return TripBook.Trip(id: trip.id, place: trip.place, start: trip.start, end: trip.end,
                             photos: photos, timeZone: trip.timeZone,
                             groupId: trip.groupId, isPrivate: trip.isPrivate, name: trip.name)
    }

    /// 写真の下に字を置くか（題・本文・撮影情報・段の頭と違う撮影地・曲のどれかがある）
    nonisolated static func hasCaption(_ photo: Photo, dayPlace: String, toldOnCover: Bool = false) -> Bool {
        !photo.displayTitle.isEmpty || (!toldOnCover && !photo.paragraphs.isEmpty) || TripStyle.pageMeta(photo) != nil
            || TripBookReading.extraPlace(photo, dayPlace: dayPlace) != nil || photo.song != nil
    }

    /// ほかの人の一冊の持ち主（表紙の下の行）。写真の持ち主の id と、写真に添えられた名前（無ければ「ユーザー」）。
    /// 持ち主の分からない一冊は nil（行を出さない）
    nonisolated static func owner(of trip: TripBook.Trip) -> (userId: String, name: String)? {
        guard let userId = trip.photos.lazy.compactMap({ $0.userId ?? $0.uploadedBy }).first(where: { !$0.isEmpty }) else {
            return nil
        }
        let named = trip.photos.first { !($0.displayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return (userId, AuthorName.shown(profile: nil, photoDisplayName: named?.displayName))
    }
}
