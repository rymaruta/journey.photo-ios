import SwiftUI

/// ギャラリーの上に出す、ストーリーの横並び。
struct StoriesRow: View {

    /// **外から「読み直せ」と言うための数**（`TabRouter.postSheetsClosed`）。
    ///
    /// この行は自分の投稿口（`+`）からの帰りは自分で読み直すが、
    /// **下の札の「投稿」から出したストーリー**は `RootView` のシートなので
    /// 気づけず、投稿したのに自分のストーリーが並ばなかった。
    /// 真偽値にしないのは `NotificationRouter` と同じ理由（2回目が効かない）。
    var reloadToken: Int = 0
    /// 自分の投稿（②「1年前」で**投稿済みの旅を出さない**・2026-11-12 確かめ役。ホームの札と同じ
    /// `LibraryTrips.postedShots(of:)` で、投稿済みの日と重なる旅を落とす）
    var myPhotos: [Photo] = []

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var hidden: ModerationStore
    /// 見たかどうか（リングの色）。**サーバーに口が無いので端末に覚える**
    @EnvironmentObject private var seen: SeenStoriesStore
    /// ストーリーが消える前の知らせを予約してよいか（受け取る設定と端末の許可・`StoryKeepReminder`）
    @EnvironmentObject private var push: PushCenter
    @StateObject private var model = StoriesViewModel()
    @State private var opened: Story?
    /// 開いたときの兄弟の並び。**開いた瞬間に写して、閉じるまで変えない**
    /// ——開く前に始まった読み直しが開いたあとに返ってきても、閲覧画面の並びは動かない
    /// 開いたときに写した**人ごとの束の並び**と、押した人の位置（`StoryReel`）
    @State private var openedReel: (groups: [StoryReel.Group], start: Int) = ([], 0)
    @State private var showComposer = false
    /// 作る画面と閲覧画面を出す印の守り（ほかの画面が閉じる途中に押しても、「＋」と輪が効かないまま残らない）
    @State private var coverGate = PresentationGate()
    /// 裏で送っているストーリー（板 27「投稿した直後」）
    @ObservedObject private var uploads = StoryUploadCenter.shared
    @State private var showUploadFailure = false
    /// 裏で送っている投稿（写真・2026-11-18 案 B2）。同じ自分の輪が進み具合を出す
    @ObservedObject private var posts = PostUploadCenter.shared
    @State private var showPostFailure = false
    /// 写真の投稿を送っている間に輪を押した（「送信をやめる」）
    @State private var showPostSending = false
    /// ストーリーを送っている間に輪を押した（「送信をやめる」・2026-11-30。前は押しても何も起きなかった）
    @State private var showStorySending = false
    /// 一覧を一度も読めなかった回の「もう一度」の読み直しの最中（重ねて走らせない）
    @State private var retryingRings = false
    /// 輪の列の幅（見えている輪の数を出す・`StoryPlayback.visibleRingCount`）
    @State private var rowWidth: CGFloat = 0

    // ②「1年前」の輪（2026-11-12 札 #543・`YearAgoTrips`）
    /// 端末の写真の一冊（去年の旅を探す）。読むのは店（起動・ログインで後ろで読む）
    @ObservedObject private var deviceTrips = DeviceTripShelfStore.shared
    @State private var showYearAgo = false
    /// 閲覧で押したもの（閉じきってから次の画面を開く）
    @State private var yearAgoNext: YearAgoNext?
    /// 作る画面に最初から入れる写真と文字（「ストーリーに出す」から）
    @State private var composerSeed: StoryComposerSeed?
    /// 「投稿にする」で開く①現像の旅
    @State private var developTrip: LibraryTrip?
    /// 見た・出したの印を読み直す合図
    @State private var yearAgoRevision = 0
    private let yearAgoStore = YearAgoRingStore()
    /// 投稿した写真の日と位置（`LibraryTrips.postedShots`）の控え。自分の写真が変わったときだけ作る
    /// （`HomeTopCardMemo.postedShots` と同じ形・2026-12-14 軽量化・札 #899）
    @State private var postedMemo = DerivedMemo<[Photo], [LibraryTrips.PostedShot]>()

    /// 閲覧のあとに開くもの
    enum YearAgoNext {
        case share(Data)
        case post
    }

    /// 輪の列（いちばん内側の段。段の頭は型の境目で切る・`ScreenTypeStackTests`・札 #1074）
    private var ringsColumn: some View {
        // 🔴 **入れ物は中身が空にならない形にする**（2026-10-16 判断）。前は `Group` の中を `if` だけにして
        // いたので、読み込み中（輪の列を出さない間）は中身が無く、`Group` に付けた `.task` が一度も走らな
        // かった。読み込まない → `settled` が立たない → 輪の列がいつまでも出ない（1.1.5 でホームの
        // ストーリーが消えた）。ログインしていない間も高さ 0 の見えない1枚を置き、`.task` を必ず走らせる
        VStack(spacing: 0) {
            // 2026-12-29 判断（板 StoriesRow「読み込んでいる間」）: **読み込み中から列を出す**。前は読み終えてから出していて、
            // 下の写真が押し下げられた。前回だれかいた人は輪と同じ高さの灰色の丸、いなかった人は低い行のまま（`lead`）
            if auth.userId != nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: StoryRingMetrics.spacing) {
                        // **1人＝1つの輪。自分は先頭、未読 → 既読の順**（板 27・v2 StoryRings）
                        let ordered = StoryPlayback.orderedRings(
                            StoryPlayback.rings(model.stories, isSeen: { seen.contains($0) }),
                            me: auth.userId,
                            isUnseen: { seen.hasUnseen(model.siblings(of: $0)) })
                        let lead = Self.lead(settled: model.settled, loaded: model.loaded,
                                             hasRings: ordered.mine != nil || !ordered.others.isEmpty,
                                             hadRings: { model.hadRings(for: auth.userId) })
                        // **送っている間・失敗した残りがある間は、自分の輪がそれを示す**（板 27）
                        if uploads.isBusy || posts.isBusy {
                            uploadRing(ordered.mine).viewTypeBoundary()
                        } else if lead == .emptyRow {
                            // **フォロー中の輪が無いとき**（v2 StoryRings の4つ目）。丸1つだけ置くと
                            // 何の列か分からないので、入口の行を出す。輪の列より低い（最初の写真を下げない）
                            emptyRow.viewTypeBoundary()
                        } else if lead == .placeholders {
                            ringPlaceholders.viewTypeBoundary()
                        } else {
                            mineRing(ordered.mine).viewTypeBoundary()
                        }
                        // ②「1年前」の輪: 自分の輪の右、人の輪より前（章）。去年の旅は body で1回だけ探す
                        // （2026-12-14 軽量化・札 #899。前は輪の形と中身で2回探していた）
                        // 灰色の丸の間は出さない（読み終えたときに横へ動く）
                        if lead != .placeholders { yearAgoRing(yearAgoPick) }
                        // 一度も一覧を読めなかった（圏外で開いた）: 自分の輪の右に小さな「もう一度」（2026-11-30）
                        if Self.offersRetry(settled: model.settled, loaded: model.loaded,
                                            hasRings: !model.stories.isEmpty) {
                            ringsRetry.viewTypeBoundary()
                        }
                        ForEach(ordered.others) { story in
                            // **見たものは輪を落とす。** 全部同じ輪だと
                            // 「どれがまだか」が分からず、行が意味を失う
                            let siblings = model.siblings(of: story)
                            let unseen = seen.hasUnseen(siblings)
                            Button {
                                open(story)
                            } label: {
                                ringItem(story: story,
                                         count: siblings.count,
                                         unseen: unseen,
                                         name: story.authorName)
                            }
                            .buttonStyle(.plain)
                            // 「haru_t のストーリー 3本（まだ見ていない）」（板 v2 StoryRings の `aria-label`）。
                            // 輪の色と切れ目で見せていることを、読み上げでも言う
                            .accessibilityLabel(Self.ringLabel(name: story.authorName,
                                                               count: siblings.count,
                                                               unseen: unseen))
                            .viewTypeBoundary()
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 2)
                    .padding(.bottom, 8)
                }
                // 見えている輪の数を知るための幅（先読みを画面に見えている人までにする）
                .background {
                    GeometryReader { g in
                        Color.clear
                            .onAppear { rowWidth = g.size.width }
                            .onChange(of: g.size.width) { _, w in rowWidth = w }
                    }
                }
            } else {
                Self.loadingAnchor
            }
        }
    }

    /// 読み直しの段
    private var rowLoads: some View {
        ringsColumn
        .viewTypeBoundary()
        // UI テストのときだけ（`PreviewSession.feedProbe`・札 #596・2026-11-14）: 一覧から読んだ並びを見えない要素に出す。
        // 2本載せたあとに落ちる件で、サーバーの並びに同じ id が2回入っていないか・自分の束の順を値で見る。ふだんは何も足さない
        .overlay(alignment: .topLeading) {
            if PreviewSession.feedProbe {
                let ids = model.stories.map(\.id)
                Text(".")
                    .font(.caption2)
                    .foregroundStyle(Color.clear)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("stories.probe")
                    .accessibilityValue("total=\(ids.count) dupIds=\(ids.count - Set(ids).count)"
                        + " mine=\(model.stories.filter { $0.userId == auth.userId }.map(\.id).joined(separator: ","))"
                        + " uploading=\(uploads.isBusy)")
            }
        }
        // 🔴 **閲覧画面を開いている間は読み直さない**（下の `hidden.revision` と同じ理由）。
        // 裏で送っていたストーリーが送り終わる・投稿シートが閉じる、で読み直すと、
        // 閲覧画面に渡す並びが開いたまま作り直され、見ている1本の位置がずれる。
        // 閉じたときに `onDismiss` が読み直すので、ここで止めても取りこぼさない
        .task(id: "\(auth.userId ?? "-")#\(reloadToken)") {
            guard auth.userId != nil, opened == nil else { return }
            await reload()
        }
        // 裏の送信が全部終わったら読み直す（自分の新しいストーリーを並べる）
        .onChange(of: uploads.finished) { _, _ in
            guard opened == nil else { return }
            Task { await reload() }
        }
        // 投稿が全部届いたときの触覚（札 #500・成功）。送っている間に画面を閉じてもここで鳴る
        .sensoryFeedback(.success, trigger: uploads.finished)
        // 写真の投稿も同じ（案 B2: 画面を閉じて裏で送る。上がったら触覚と「投稿しました」の知らせ）
        .sensoryFeedback(.success, trigger: posts.finished)
        .sensoryFeedback(.error, trigger: posts.failures)
        .onChange(of: posts.finished) { _, _ in
            guard opened == nil else { return }
            Task { await reload() }
        }
    }

    /// 送信の確かめの段
    private var rowDialogs: some View {
        rowLoads
        .viewTypeBoundary()
        // 送れなかった投稿（写真と文は係が持っている）。もう一度送るか、投稿の画面で開き直して直す
        .confirmationDialog(PostUploadOutcome.failedText, isPresented: $showPostFailure, titleVisibility: .visible) {
            // アルバムが消えた回は「もう一度」では直らない（行き先を選び直す）ので出さない
            if posts.canRetry(posts.failedJob) {
                Button(Labels.Common.sendAgain) { posts.retry() }
            }
            // 開くのはアプリの根（`RootView`）。どのタブにいても同じ口で開く（知らせの「直す」と同じ）
            Button(L("投稿の画面で直す", "Edit the post")) {
                if let job = posts.failedJob { posts.requestEditing(job.id) }
            }
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: {
            if case .failed(let message) = posts.phase {
                Text(message)
            }
        }
        // ストーリーを送っている間に輪を押した: 写真の投稿と同じ「送信をやめる」（2026-11-30）
        .confirmationDialog(StoryQueue.sendingTitle, isPresented: $showStorySending, titleVisibility: .visible) {
            Button(StoryQueue.stopSendingTitle, role: .destructive) { uploads.cancelSending() }
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: {
            Text(StoryQueue.stopSendingMessage)
        }
        // 送っている間に輪を押した: やめる口（2026-11-18・前は投稿の画面の「やめる」。画面を閉じて送るので輪に移した）。
        // いま送っている1枚は最後まで通し、残りは上げ始めない。写真と文は持ったまま（送れなかった投稿として残る）
        .confirmationDialog(L("投稿を送っています", "Sending your post"), isPresented: $showPostSending,
                            titleVisibility: .visible) {
            Button(L("送信をやめる", "Stop sending"), role: .destructive) { posts.cancelSending() }
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: {
            Text(L("いま送っている1枚のあと、残りは送りません。写真と文は残ります",
                   "The photo being sent now will finish. The rest won't be sent. Your photos and text are kept."))
        }
        // 途中で止まったとき。**出たぶんは残し、残りを送り直すかやめるかを選ばせる**
        .confirmationDialog(L("ストーリーを送れませんでした", "Couldn't send your story"),
                            isPresented: $showUploadFailure, titleVisibility: .visible) {
            // 言葉の判定で断られた並び（2026-11-26）は送り直さない。作る画面で開き直して文を直す（開くと戻る・`StoryComposerView`）
            if uploads.needsEditing {
                if uploads.canTakeBackForEditing {
                    Button(L("ストーリーの画面で直す", "Edit the story")) { openComposer() }
                }
            } else {
                Button(Labels.Common.sendAgain) { uploads.retry() }
            }
            // 2026-11-30: 「やめる」では何が消えるか分からなかった。説明に消える本数を足した
            Button(StoryQueue.discardTitle, role: .destructive) {
                uploads.discard()
                // 出せたぶんがあれば並べる
                Task { await reload() }
            }
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: {
            if case .failed(let message, let remaining) = uploads.phase {
                Text(message + "\n" + StoryQueue.discardNote(remaining: remaining))
            }
        }
    }

    /// 閲覧と作る画面の段
    private var rowCovers: some View {
        rowDialogs
        .viewTypeBoundary()
        // 閲覧画面で通報・ブロックしたら読み直す（`GalleryView` と同じ形）。
        // 読み直さないと、消したはずの輪が並んだまま
        //
        // 🔴 **閲覧画面を開いている間は読み直さない**（閉じたときに読み直す）。
        // 開いている間に一覧が変わると、閲覧画面に渡す並びが作り直され、
        // 通報した1本が消えて「残り0本」で閉じたり、真っ黒な画面に閉じ込められたりした
        .onChange(of: hidden.revision) { _, _ in
            guard opened == nil else { return }
            Task { await reload() }
        }
        // 🔴 **閉じたら読み直す。** 閲覧画面で自分のストーリーを消しても、
        // 閉じるだけで一覧を読み直さず、消した輪が並んだままだった
        .fullScreenCover(item: $opened, onDismiss: {
            Task { await reload() }
        }) { story in
            viewer(for: story)
        }
        .onChange(of: opened?.id) { _, id in
            // **開いた1本を見たことにする。** 閲覧画面の中で次へ送ったぶんは
            // あちらが知らせる（この行は開いた1本しか知らない）
            if let id { seen.markSeen(id) }
        }
        // 2026-10-30 判断 #406: 作る画面は端末の画面いっぱい（`fullScreenCover`）。シートだと上の隙間に
        // ホームが透けた（`RootView` の作る画面と同じ出し方・`StoryComposerPresentationTests`）
        .fullScreenCover(isPresented: $showComposer, onDismiss: {
            Task { await reload() }
        }) {
            // 2026-11-15 判断（札 #627・owner「ストーリーを追加押すとカメラ起動しちゃう！」）: 「＋」は**写真と動画の一覧**を
            // 先に開く（今のインスタと同じ・一覧の最初のマスがカメラ）。前は札 #500 の A 案でカメラを先頭に開いていた。
            // カメラを先頭に開くのは、アイコン長押しの「ストーリーを撮る」（`RootView`）だけ
            NavigationStack { StoryComposerView() }
        }
    }

    var body: some View {
        rowCovers
        .viewTypeBoundary()
        // ②「1年前」の「ストーリーに出す」: その写真と文字を入れて作る画面を開く（カメラは出さない）。送り始めたら輪は消える
        .fullScreenCover(item: $composerSeed, onDismiss: {
            Task { await reload() }
        }) { seed in
            NavigationStack { StoryComposerView(seed: seed, onStarted: { markYearAgoPosted() }) }
        }
        // ②「1年前」の閲覧（2026-11-12 札 #543）。閉じきってから作る画面・現像の画面を開く
        .fullScreenCover(isPresented: $showYearAgo, onDismiss: {
            yearAgoRevision += 1
            switch yearAgoNext {
            case .share(let data)?:
                composerSeed = StoryComposerSeed(
                    photo: data, text: YearAgoTrips.storyText(years: yearAgoPick?.yearsAgo ?? 1,
                                                              name: yearAgoPick.flatMap { yearAgoName($0.trip) }))
            case .post?:
                developTrip = yearAgoPick?.trip
            case nil:
                break
            }
            yearAgoNext = nil
        }) {
            if let pick = yearAgoPick {
                YearAgoStoryView(pick: pick, name: yearAgoName(pick.trip),
                                 onShare: { yearAgoNext = .share($0) },
                                 onPost: { yearAgoNext = .post })
            }
        }
        // 「投稿にする」は、ホームの旅の下書きと同じ場所ごとの見直しを、その旅で開く（案3・2026-12-11）
        .tripReview($developTrip) { yearAgoName($0) }
    }

    // MARK: - ②「1年前」の輪

    /// 去年（無ければ2年前・3年前）の今日の旅。**許可が無ければ出さない**（`books` が空）
    private var yearAgoPick: YearAgoTrips.Pick? {
        guard auth.userId != nil else { return nil }
        let preview = DevelopPreview.trips()
        let trips = preview.isEmpty
            ? deviceTrips.books(posted: postedShots, isMine: true) : preview
        return YearAgoTrips.find(trips: trips, now: Date())
    }

    /// 投稿した写真の日と位置（`postedMemo`）。同じ自分の写真なら前と同じ並びを返す
    private var postedShots: [LibraryTrips.PostedShot] {
        let photos = myPhotos
        return postedMemo.value(for: photos) { LibraryTrips.postedShots(of: photos) }
    }

    private func yearAgoName(_ trip: LibraryTrip) -> String? {
        DevelopPreview.names()[trip.id] ?? deviceTrips.names[trip.id]
    }

    private func yearAgoState(_ pick: YearAgoTrips.Pick?) -> YearAgoTrips.RingState {
        _ = yearAgoRevision
        let today = YearAgoTrips.todayKey(Date())
        return YearAgoTrips.ringState(pick: pick, todayKey: today,
                                      seenDay: yearAgoStore.seenDay(for: auth.userId),
                                      postedDay: yearAgoStore.postedDay(for: auth.userId))
    }

    /// 輪（未見の輪と同じ真鍮・見たら灰の細い輪）。写真はその日の1枚目。`found` は body で1回探した去年の旅
    @ViewBuilder
    private func yearAgoRing(_ found: YearAgoTrips.Pick?) -> some View {
        let state = yearAgoState(found)
        if state != .hidden, let pick = found, let first = pick.photoIds.first {
            Button {
                yearAgoStore.markSeen(YearAgoTrips.todayKey(Date()), for: auth.userId)
                coverGate.open($showYearAgo)
            } label: {
                VStack(spacing: StoryRingMetrics.nameSpacing) {
                    StoryRing(count: 1, unseen: state == .unseen) {
                        LibraryShotImage(id: first, side: StoryRingMetrics.photo)
                            .frame(width: StoryRingMetrics.photo, height: StoryRingMetrics.photo)
                            .clipShape(Circle())
                    }
                    ringName(YearAgoTrips.ringName(pick.yearsAgo), color: Self.nameColor(unseen: state == .unseen))
                }
                .frame(width: StoryRingMetrics.size)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("\(YearAgoTrips.headline(pick.yearsAgo))の旅（\(state == .unseen ? "まだ見ていない" : "見た")）",
                                  "Your trip \(YearAgoTrips.headline(pick.yearsAgo)) (\(state == .unseen ? "not seen yet" : "seen"))"))
            .accessibilityIdentifier("stories.yearAgo")
            .viewTypeBoundary()
        }
    }

    /// 出したら輪は消える（同じ日に二重に出さない）。自分のストーリーの輪になる
    private func markYearAgoPosted() {
        yearAgoStore.markPosted(YearAgoTrips.todayKey(Date()), for: auth.userId)
        yearAgoRevision += 1
    }

    // MARK: - 輪

    /// 自分の輪。**ストーリーがあれば真鍮の輪と右下の「＋」、無ければ自分の顔に白 22% の輪と「＋」**。
    /// どちらも名前は「あなた」（板 StoryRings「いつもの並び」「自分のストーリーが無いとき」）
    ///
    /// 2026-10-22 判断（owner「インスタみたいに」・板 StoryRings の「いつもの並び」も「あなた」に「＋」）:
    /// ストーリーがあるときも**右下の「＋」で2本目を足せる**。2026-10-16 に外した理由（輪を開くつもりで
    /// 投稿画面が開いた）は、輪全体を1つのボタンにして「＋」も同じ的にしていたため。今は
    /// **「＋」だけを別のボタン**（見た目 22・当たり 44 を丸の中心に置く）にし、輪の残りは開く。
    /// 「＋」の当たりは輪の右下の 1/4 ほどに留まる（Instagram と同じ配分）
    @ViewBuilder
    private func mineRing(_ mine: Story?) -> some View {
        if let mine {
            Button {
                open(mine)
            } label: {
                // 自分の輪は**見たかどうかに関係なく真鍮**（板の「あなた」の輪）
                ringItem(story: mine, count: model.siblings(of: mine).count,
                         unseen: true, name: L("あなた", "You"))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("あなたのストーリー", "Your story"))
            // 読み上げでは「＋」を別の要素にせず、輪の操作として選べるようにする
            .accessibilityAction(named: SendSheetLayout.storyLabel) { openComposer() }
            .overlay(alignment: .topLeading) {
                Button {
                    // 押しが届いたかを残す（2026-12-29。押しても作る画面が開かない回が試験で1回あった。原因は分かっていない）
                    ExitTrail.mark("story.plus open=\(showComposer)")
                    openComposer()
                } label: {
                    // 2026-12-17 判断（札 #972）: 押せる枠（44）を右下へ `plusHitInset` ずらし、丸の絵は逆向きに戻す。
                    // 枠が丸の中心から対称だと左上の端が輪の中心（32）を 2pt 越え、自分の輪の真ん中を押すと
                    // 閲覧画面でなく投稿画面が開いていた（UI テストの Mac の回 2602・2607）
                    plusBadge
                        .viewTypeBoundary()
                        .offset(x: -StoryRingMetrics.plusHitInset.width, y: -StoryRingMetrics.plusHitInset.height)
                        .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // 丸の中心を、輪が無いときの「＋」と同じ所（輪の右下・外へ 2pt）に置く
                .offset(x: Self.plusHitOrigin.x, y: Self.plusHitOrigin.y)
                .accessibilityHidden(true)
                .accessibilityIdentifier("stories.mine.add")
                .viewTypeBoundary()
            }
        } else {
            // **自分の入口を先頭に置く。** ストーリーが1本も無いときに
            // 行ごと消すと、投稿する場所が無くなる
            // 「＋」は見た目 22 の丸だが、**押せるのは輪と名前の全体**（幅 64・44pt 以上）。
            // 「＋」だけの小さな的は置かない
            Button {
                openComposer()
            } label: {
                VStack(spacing: StoryRingMetrics.nameSpacing) {
                    StoryRing(count: 1, unseen: false) { myFace }
                        .overlay(alignment: .bottomTrailing) {
                            plusBadge.viewTypeBoundary().offset(x: 2, y: 2)
                        }
                    ringName(L("あなた", "You"), color: WebTheme.text2)
                }
                .frame(width: StoryRingMetrics.size)
            }
            .buttonStyle(.plain)
            // 2026-12-21 判断: 前は「ストーリーを投稿」。入口の名前を「ストーリーに載せる」にそろえた
            .accessibilityLabel(SendSheetLayout.storyLabel)
        }
    }

    /// 輪の上の「＋」の丸の中心（輪の左上から・縦横とも）。輪の右下に揃え、外へ 2pt 出す
    /// （輪が無いときの `.overlay(alignment: .bottomTrailing) { plusBadge.offset(x: 2, y: 2) }` と同じ所）
    nonisolated static var plusCenter: CGFloat {
        StoryRingMetrics.size - (StoryRingMetrics.plusSize / 2 + StoryRingMetrics.gap) + 2
    }

    /// 「＋」の押せる枠（`WebTheme.minTapTarget` 四方）の左上の端（輪の左上から）。丸の中心 `plusCenter` から枠の半分を引き、
    /// `plusHitInset` だけ右下へずらす。ビューと単体テストが同じ値を使う（札 #972）
    nonisolated static var plusHitOrigin: CGPoint {
        CGPoint(x: plusCenter - WebTheme.minTapTarget / 2 + StoryRingMetrics.plusHitInset.width,
                y: plusCenter - WebTheme.minTapTarget / 2 + StoryRingMetrics.plusHitInset.height)
    }

    /// 自分の顔（顔写真が無ければ名前の頭文字。プロフィールをまだ読んでいなければ人の印・`MyProfileCache`）
    private var myFace: some View {
        FaceImage(profile: MyProfileCache.shared.profile(for: auth.userId),
                  url: auth.userId.flatMap { UserProfile.profileAssetURL(userId: $0, suffix: nil, cacheBust: nil) })
    }

    /// 「＋」の白い丸（22・墨の「＋」・黒 3 の縁。板の `.plus`）。
    /// 丸は輪に重ねる決まった大きさなので、記号も既定の大きさで止める（大きい文字でも丸からはみ出さない）
    private var plusBadge: some View {
        Image(systemName: "plus")
            .font(.caption2.weight(.bold))
            .dynamicTypeSize(...DynamicTypeSize.large)
            .foregroundStyle(WebTheme.accentText)
            .frame(width: StoryRingMetrics.plusSize, height: StoryRingMetrics.plusSize)
            .background(Color.white, in: Circle())
            .padding(StoryRingMetrics.gap)
            .background(Color.black, in: Circle())
            .accessibilityHidden(true)
    }

    /// **フォロー中の輪が無いとき**（v2 StoryRings の4つ目）。自分の顔＋「＋」と「ストーリーに載せる」だけ
    /// （板の一行の説明は 2026-11-11 owner「説明長すぎてめんどい」で外した）。重複する「探す」へのリンクは置かない。
    private var emptyRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                openComposer()
            } label: {
                HStack(spacing: JPSpace.s) {
                    myFace
                        .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                        .clipShape(Circle())
                        .overlay(alignment: .bottomTrailing) {
                            plusBadge
                                .viewTypeBoundary()
                                .scaleEffect(StoryRingMetrics.smallPlusSize / StoryRingMetrics.plusSize)
                                .offset(x: 6, y: 6)
                        }
                    // 2026-11-11 owner「説明長すぎてめんどい」: 説明の一行は置かない。顔＋「＋」と入口の名前だけで
                    // 押せば何が起きるか分かる（CLAUDE.md「直感的で簡単に」の「見れば分かる」）
                    // 2026-12-21 判断: 入口の名前を「ストーリーに載せる」にそろえた（送る札、ふり返り、1年前の今日と同じ）
                    Text(SendSheetLayout.storyLabel)
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.text)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: JPHeight.row)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("stories.empty.add")
        }
        // 横に流れる列の中なので、幅を決める（いちばん狭い iPhone の幅 320 − 左右の端 16×2）
        .frame(width: StoryRingMetrics.emptyRowWidth, alignment: .leading)
    }

    /// **送っている間の自分の輪**（板 27「投稿した直後——上がるまで、自分の輪の真鍮が時計回りに満ちていく」）。
    /// 進み具合は「出し終えた本数 ÷ 全部」。0本目でも少しだけ点ける（止まって見えない）。
    /// 失敗したら輪を赤くし、名前を「未送信」に。押すと送り直すかやめるかを選ぶ
    @ViewBuilder
    private func uploadRing(_ mine: Story?) -> some View {
        // ストーリーと写真の投稿のどちらを送っていても同じ輪（`UploadRing`・2026-11-18 案 B2）
        let ring = UploadRing.of(story: uploads.phase, post: posts.phase)
        let failed = ring.failed != nil
        let progress = ring.progress
        let postSending: Bool = { if case .sending = posts.phase { return true }; return false }()
        let storySending: Bool = { if case .sending = uploads.phase { return true }; return false }()
        Button {
            switch ring.failed {
            case .story?: showUploadFailure = true
            case .post?: showPostFailure = true
            case nil:
                // 送っている間は、やめる口を出す（写真の投稿もストーリーも同じ・2026-11-30 にストーリーも足した）
                if storySending { showStorySending = true } else if postSending { showPostSending = true }
            }
        } label: {
            VStack(spacing: StoryRingMetrics.nameSpacing) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(StoryRingMetrics.uploadTrackOpacity),
                                lineWidth: StoryRingMetrics.stroke)
                        .padding(StoryRingMetrics.stroke / 2)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(failed ? WebTheme.danger : WebTheme.accent,
                                style: StrokeStyle(lineWidth: StoryRingMetrics.stroke, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(StoryRingMetrics.stroke / 2)
                    Group {
                        if let mine {
                            StoryThumb(story: mine, size: StoryRingMetrics.photo)
                        } else {
                            myFace
                                .frame(width: StoryRingMetrics.photo, height: StoryRingMetrics.photo)
                                .clipShape(Circle())
                        }
                    }
                    .opacity(StoryRingMetrics.uploadPhotoOpacity)
                    if failed {
                        Image(systemName: "exclamationmark")
                            .font(.body.weight(.bold))
                            .dynamicTypeSize(...StoryViewerView.chromeTypeLimit)
                            .foregroundStyle(.white)
                    }
                }
                .viewTypeBoundary()
                .frame(width: StoryRingMetrics.size, height: StoryRingMetrics.size)
                ringName(UploadRing.name(ring),
                         // 案 B2 の模型: 送っている間の名前は真鍮（黒地の上の合図）。止まったら危険の色
                         color: failed ? WebTheme.danger : WebTheme.accent)
            }
            .frame(width: StoryRingMetrics.size)
        }
        .buttonStyle(.plain)
        .disabled(!failed && !postSending && !storySending)
        .accessibilityLabel(uploadAccessibilityLabel)
        .accessibilityIdentifier("stories.uploading")
    }

    private var uploadAccessibilityLabel: String {
        // 写真の投稿を送っている・止まった（ストーリーが静かなとき）
        if !uploads.isBusy {
            switch posts.phase {
            case .sending(let done, let total):
                return L("投稿を送信中（\(total)枚中\(done)枚）。押すと送信をやめられます",
                         "Sending your post (\(done) of \(total)). Tap to stop sending.")
            case .failed:
                return L("投稿を送れませんでした。押すと送り直すか、投稿の画面で直すかを選べます",
                         "Couldn't send your post. Tap to retry or open it.")
            case .idle:
                break
            }
        }
        switch uploads.phase {
        case .sending(let done, let total):
            return L("ストーリーを送信中（\(total)本中\(done)本）。押すと送信をやめられます",
                     "Sending your story (\(done) of \(total)). Tap to stop sending.")
        case .failed:
            return L("ストーリーを送れませんでした。押すと送り直すかやめるかを選べます",
                     "Couldn't send your story. Tap to retry or discard.")
        case .idle:
            return L("あなた", "You")
        }
    }

    /// 列の先頭に置く形
    enum Lead: Equatable {
        /// 自分の輪（うしろに人の輪が続く）
        case mine
        /// だれも載せていないときの低い行
        case emptyRow
        /// 読み込み中の灰色の丸。自分の輪も入る——読み終えるまで自分のストーリーがあるか分からず、
        /// 「まだ載せていない」形で出すと、押したときに閲覧でなく作る画面が開いていた
        case placeholders
    }

    /// `hadRings` は前回読めたときにだれかいたか（`StoryRowMemory`）。読み込み中だけ聞く
    nonisolated static func lead(settled: Bool, loaded: Bool, hasRings: Bool, hadRings: () -> Bool) -> Lead {
        if hasRings { return .mine }
        if !settled { return hadRings() ? .placeholders : .emptyRow }
        // 一度も読めなかった回は、自分の輪と「もう一度」
        return loaded ? .emptyRow : .mine
    }

    /// 灰色の丸の数（自分の1つと、人の4つ）
    nonisolated static let placeholderCount = 5

    /// 読み込み中の輪（丸と名前の棒）。押せない。0.3 秒より早く読めたら見せない（場所は初めから取る・`revealsLate`）
    private var ringPlaceholders: some View {
        HStack(alignment: .top, spacing: StoryRingMetrics.spacing) {
            ForEach(0..<Self.placeholderCount, id: \.self) { _ in
                ringSizer.hidden()
                    .overlay(alignment: .top) {
                        Circle().fill(WebTheme.surface4)
                            .frame(width: StoryRingMetrics.size, height: StoryRingMetrics.size)
                    }
                    .overlay(alignment: .bottom) {
                        Capsule().fill(WebTheme.surface4)
                            .frame(width: 48, height: 10)
                            .padding(.bottom, 2)
                    }
            }
        }
        .revealsLate()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("読み込み中", "Loading"))
        .accessibilityIdentifier("stories.loading")
    }

    /// 輪1つと名前の大きさだけを取る見えない形。灰色の丸の高さを、本物の輪と同じにする
    private var ringSizer: some View {
        VStack(spacing: StoryRingMetrics.nameSpacing) {
            Color.clear.frame(width: StoryRingMetrics.size, height: StoryRingMetrics.size)
            ringName(L("あなた", "You"), color: Color.clear)
        }
        .frame(width: StoryRingMetrics.size)
        .accessibilityHidden(true)
    }

    /// 小さな「もう一度」を出すか。**一度も一覧を読めていない（読み込みは終わった）ときだけ**（2026-11-30）。
    /// 一度でも読めたあとの失敗は前の輪を出し続けるので出さない（`StoryPlayback.afterLoad`）
    nonisolated static func offersRetry(settled: Bool, loaded: Bool, hasRings: Bool) -> Bool {
        settled && !loaded && !hasRings
    }

    /// 一覧を読めなかったときの小さな「もう一度」（`RetryButton` の小さい形）。輪の高さの真ん中にそろえる
    private var ringsRetry: some View {
        VStack(spacing: StoryRingMetrics.nameSpacing) {
            RetryButton(isBusy: retryingRings, compact: true) {
                guard !retryingRings else { return }
                retryingRings = true
                Task {
                    await reload()
                    retryingRings = false
                }
            }
            .frame(height: StoryRingMetrics.size)
            .accessibilityLabel(L("ストーリーを読み込めませんでした。もう一度",
                                  "Couldn't load stories. Try again"))
            .accessibilityIdentifier("stories.retry")
            // 輪の名前と同じ字（12・灰）。輪の幅（64）には収まらないので幅は文字に合わせる
            Text(L("読み込めませんでした", "Couldn't load"))
                .font(JPFont.caption)
                .dynamicTypeSize(...StoryViewerView.chromeTypeLimit)
                .foregroundStyle(WebTheme.text3)
                .lineLimit(1)
                .fixedSize()
                .accessibilityHidden(true)
        }
    }

    /// 輪の列を出さない間（ログインしていない）に置く、高さ 0 の見えない1枚。**これが無いと入れ物が空になり、`.task` が走らない**
    static var loadingAnchor: some View {
        Color.clear.frame(height: 0).accessibilityHidden(true)
    }

    /// 人の輪の読み上げ（板 v2 StoryRings の「haru_t のストーリー 3本（まだ見ていない）」）
    nonisolated static func ringLabel(name: String, count: Int, unseen: Bool) -> String {
        let n = max(1, count)
        return L("\(name) のストーリー\(n)本（\(unseen ? "まだ見ていない" : "見た")）",
                 "\(name)'s story, \(n == 1 ? "1 item" : "\(n) items") (\(unseen ? "not seen yet" : "seen"))")
    }

    /// 輪1つと名前（`StoryRing`・下に名前 12pt。板 27 は 10pt だが本文の最小 12 に合わせる）
    private func ringItem(story: Story, count: Int, unseen: Bool, name: String) -> some View {
        VStack(spacing: StoryRingMetrics.nameSpacing) {
            StoryRing(count: count, unseen: unseen) {
                StoryThumb(story: story, size: StoryRingMetrics.photo)
            }
            ringName(name, color: Self.nameColor(unseen: unseen))
        }
        .frame(width: StoryRingMetrics.size)
    }

    /// 名前の色。**未読は白、既読は灰（text-3・黒地の上）**（v2 StoryRings。輪の色でも見分ける）
    @MainActor static func nameColor(unseen: Bool) -> Color {
        unseen ? WebTheme.text : WebTheme.text3
    }

    private func ringName(_ name: String, color: Color) -> some View {
        Text(name)
            // 本文の最小は 12pt（CLAUDE.md。板 27 は 10 だが、決まりを優先）。
            // **眉ラベル（11）扱いにはしない**——名前は人を見分ける本文なので 12（.caption）。
            // 輪の幅（64）は決まっているので、大きい文字は xxLarge で止める（1行で切れる）。
            // 2026-11-14: 下の札と同じく大きくできない帯なので、長押しで名前を大きく見せる（Large Content Viewer）
            .font(JPFont.caption)
            .dynamicTypeSize(...StoryViewerView.chromeTypeLimit)
            .accessibilityShowsLargeContentViewer()
            .foregroundStyle(color)
            .lineLimit(1)
            .frame(maxWidth: StoryRingMetrics.size)
    }

    private func reload() async {
        // 🔴 **読む人は待つ前に決める**（読んでいる間にアカウントを切り替えると、前の人の一覧を
        // 新しい人の控えに入れていた・2026-10-22 の確かめ）
        let viewer = auth.userId
        let applied = await model.load(environment: environment, viewerId: viewer,
                                       blockedUserIds: hidden.blockedUserIds,
                                       reportedPhotoIds: hidden.reportedPhotoIds)
        // 顔の輪（人のページ・写真の作者・`StoryAvatar`）にも同じ一覧を渡す（もう一度読まない）。
        // **この回で実際に入れた一覧だけ**、**読み始めた人と今の人が同じときだけ**（`publish` が見る）
        if let applied {
            StoryRingDirectory.shared.publish(applied, loadedFor: viewer, current: auth.userId)
            // 消える前の知らせ（2026-12-21・最高の案 43b）。**読めた回だけ**入れ替える（読めなかった回に
            // 空の一覧で前の予約を消さない）。残した・消した1本はこの一覧で候補から外れ、予約が消える。
            // 通知の窓口を待つので、読み直し（「もう一度」の輪・先読み）を待たせないよう別の仕事で回す
            // （入れ替えは部品の中で1本ずつ順に流れる・`LocalReminderScheduler`）
            if viewer == auth.userId {
                let allowed = viewer != nil && push.isEnabled && push.isAuthorized
                let stories = model.stories
                Task { await StoryKeepReminderScheduler.shared.update(stories: stories, viewerId: viewer, allowed: allowed) }
            }
        }
        prefetchFirstVideo()
    }

    /// **見えている輪の1本目を先に読む**（2026-10-22・`StoryPlayback.ringPrefetchVideo`）。
    /// 写真は輪のサムネが同じ URL を読んでいるので重ねない。動画は輪に記号しか出さないので、
    /// 見えている中で最初の1本だけ再生器を作っておく（数秒だけ読む・1つしか持たない）
    private func prefetchFirstVideo() {
        guard opened == nil else { return }
        let ordered = StoryPlayback.orderedRings(
            StoryPlayback.rings(model.stories, isSeen: { seen.contains($0) }),
            me: auth.userId,
            isUnseen: { seen.hasUnseen(model.siblings(of: $0)) })
        let openers = [ordered.mine].compactMap { $0 } + ordered.others
        // 幅がまだ分からない（初めの1回）ときは、いちばん狭い iPhone の幅で数える
        let count = StoryPlayback.visibleRingCount(width: rowWidth > 0 ? rowWidth : 320,
                                                   ringSize: StoryRingMetrics.size,
                                                   spacing: StoryRingMetrics.spacing)
        if let url = StoryPlayback.ringPrefetchVideo(openers: openers, visibleCount: count) {
            StoryVideoPreloader.shared.preload(url)
        }
    }

    /// 押した輪から開く。**輪の並び（自分 → 未読 → 既読）の順に人ごとの束を写し**、
    /// 押した人から始めて、見終えたら次の人へ進む（`StoryReelView`）。
    /// 輪は1人＝1つで、各束は輪に出していた1本から開く
    private func open(_ story: Story) {
        let ordered = StoryPlayback.orderedRings(
            StoryPlayback.rings(model.stories, isSeen: { seen.contains($0) }),
            me: auth.userId,
            isUnseen: { seen.hasUnseen(model.siblings(of: $0)) })
        let rings = [ordered.mine].compactMap { $0 } + ordered.others
        let groups = StoryReel.groups(rings: rings, in: model.stories)
        let start = groups.firstIndex { $0.stories.contains { $0.id == story.id } }
        // 前に居るまま終わったときの足跡（札 #596・本番の版でも書く）。ホームの輪を押した（人の数・押した人の位置・その束の数）
        ExitTrail.mark("story.ring.home groups=\(groups.count) start=\(start ?? -1)"
                       + " n=\(start.map { groups[$0].stories.count } ?? 0)")
        if let start {
            openedReel = (groups, start)
        } else {
            // 念のため（押した1本が並びに無い）: その人の束だけ
            let group = StoryPlayback.siblings(of: story, in: model.stories)
            openedReel = ([StoryReel.Group(stories: group.stories, start: group.index)], 0)
        }
        // 開いている間は読み直しを止めているので、出なかった回はここで読み直す
        let owner = auth.userId
        coverGate.open($opened, item: story, stillWanted: { auth.userId == owner }, onDropped: { Task { await reload() } })
    }

    /// 「＋」と「ストーリーに載せる」から作る画面を開く
    private func openComposer() { coverGate.open($showComposer) }

    /// 閲覧画面。**開いたときに写した並びを渡す**（`model.stories` から毎回作り直すと、
    /// 開いている間の読み直しで並びが変わり、見ている1本の位置がずれる）
    private func viewer(for story: Story) -> some View {
        var reel = openedReel
        // 写しが無い・別の1本の写し（念のため）なら、いまの一覧から作る
        if !reel.groups.contains(where: { $0.stories.contains { $0.id == story.id } }) {
            let group = StoryPlayback.siblings(of: story, in: model.stories)
            reel = ([StoryReel.Group(stories: group.stories, start: group.index)], 0)
        }
        return StoryReelView(groups: reel.groups, startGroup: reel.start,
                             viewerId: auth.userId, onSeen: { seen.markSeen($0) },
                             onDeleted: { model.remove(id: $0) })
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = StoriesRow
        typealias D = ViewTypeDepth
        return [
            ("StoriesRow.body", V.Body.self),
            ("StoriesRow.ringsColumn", D.type { (v: V) in v.ringsColumn }),
            ("StoriesRow.rowLoads", D.type { (v: V) in v.rowLoads }),
            ("StoriesRow.rowDialogs", D.type { (v: V) in v.rowDialogs }),
            ("StoriesRow.rowCovers", D.type { (v: V) in v.rowCovers }),
            ("StoriesRow.uploadRing", D.type { (v: V, s: Story?) in v.uploadRing(s) }),
            ("StoriesRow.mineRing", D.type { (v: V, s: Story?) in v.mineRing(s) }),
            ("StoriesRow.yearAgoRing", D.type { (v: V, p: YearAgoTrips.Pick?) in v.yearAgoRing(p) }),
            ("StoriesRow.emptyRow", D.type { (v: V) in v.emptyRow }),
            ("StoriesRow.ringsRetry", D.type { (v: V) in v.ringsRetry }),
            ("StoriesRow.ringPlaceholders", D.type { (v: V) in v.ringPlaceholders }),
            ("StoriesRow.ringItem", D.type { (v: V, s: Story, n: String) in v.ringItem(story: s, count: 1, unseen: true, name: n) }),
            ("StoriesRow.plusBadge", D.type { (v: V) in v.plusBadge }),
        ]
    }
}

@MainActor
final class StoriesViewModel: ObservableObject {

    @Published private(set) var stories: [Story] = [] { didSet { siblingIndex = nil } }
    /// 人ごとの束の索引（`StorySiblingIndex`）。一覧が替わったら捨て、次に引いたときに1回だけ作る
    /// （2026-12-14 軽量化・札 #899。前は輪1つにつき全件をなめて並べ替えるのを、描くたびに5回していた）
    private var siblingIndex: StorySiblingIndex?
    /// 一度でも一覧を読めたか（読み終える前に「輪が無い」の行を出さない・2026-10-14）
    @Published private(set) var loaded = false
    /// 一度でも読み込みが終わったか（**取れなかった回も含む**）。終わるまで灰色の丸を出す
    /// （`StoriesRow.lead`）。取れなかった回も立てる——立てないと、圏外で開いた人に
    /// 灰色の丸がいつまでも残る
    @Published private(set) var settled = false

    /// その1本と**同じ投稿者の束**（輪の色は束ごとに決める——1本でも
    /// 未読なら点ける）
    func siblings(of story: Story) -> [Story] {
        if let siblingIndex { return siblingIndex.siblings(of: story) }
        let made = StorySiblingIndex(stories)
        siblingIndex = made
        return made.siblings(of: story)
    }

    /// 消した1本を外す。**閲覧画面には開いたときの写しを渡している**ので、
    /// 開いている間に外しても閲覧画面の並びは動かない
    ///
    /// **消した id は覚えておき、読み直しの結果からも外す**——削除より先に始まった
    /// 読み直し（閉じたときの `onDismiss`）があとから返ると、消した1本が戻るため
    func remove(id: String) {
        deletedIds.insert(id)
        stories.removeAll { $0.id == id }
    }

    private var deletedIds: Set<String> = []

    private let rowMemory: StoryRowMemory

    init(rowMemory: StoryRowMemory = StoryRowMemory()) { self.rowMemory = rowMemory }

    /// 前回読めたときに、列にだれかいたか
    func hadRings(for userId: String?) -> Bool { rowMemory.hadRings(for: userId) }

    /// いまの一覧を読んだ人（切り替えたら前の人の一覧を残さない）
    private var loadedFor: String?

    /// 読み込みの回。🔴 **取れた答えは、それより後に始めた回の取れた答えがもう入っていたら書かない。**
    /// 人が替わった直後は `.task` と `hidden.revision` の読み直しが同時に走り、先に始めた回が
    /// 後から着くと、前の人のブロックの集合で絞った一覧で戻していた。
    /// **取れなかった回は番号を進めない**——後の回が圏外で落ちたときに、先の回で取れた一覧まで
    /// 捨てると輪が空のまま残る（3dbf727 のレビュー）。先の回の答えは、最後に頼まれた
    /// ブロック・通報の集合で絞る
    private var loadSeq = 0
    private var appliedSeq = 0
    private var latestViewer: String??
    private var latestBlocked: Set<String> = []
    private var latestReported: Set<String> = []

    /// - Returns: **この回で取れて、実際に一覧へ入れたサーバーの一覧**（顔の輪の控えへ渡す・
    ///   `StoryRingDirectory.publish`）。取れなかった・古い回で捨てた・別の人の鍵だった回は nil
    @discardableResult
    func load(environment: AppEnvironment, viewerId: String?, blockedUserIds: Set<String> = [],
              reportedPhotoIds: Set<String> = []) async -> [Story]? {
        loadSeq += 1
        let seq = loadSeq
        defer { settled = true }
        latestViewer = .some(viewerId)
        latestBlocked = blockedUserIds
        latestReported = reportedPhotoIds
        // 取れなくても画面は壊さない（ストーリーは添え物）
        // ⚠️ `if let x = try? await …` は構文検査（tree-sitter）が読めない。2文に割る
        let fetched = try? await environment.stories.list()
        if fetched != nil {
            // 別の人の鍵で取った一覧は使わない・もっと新しい一覧が入っていたら使わない
            guard latestViewer == .some(viewerId), seq > appliedSeq else { return nil }
            appliedSeq = seq
        } else {
            // 取れなかった回は、いちばん新しい回のときだけ扱う（古い失敗で消さない）
            guard seq == loadSeq else { return nil }
        }
        stories = StoryPlayback.afterLoad(fetched: fetched, previous: stories,
                                          sameViewer: loadedFor == viewerId,
                                          blockedUserIds: latestBlocked,
                                          reportedPhotoIds: latestReported)
            .filter { !deletedIds.contains($0.id) }
        if fetched != nil {
            loadedFor = viewerId
            loaded = true
            rowMemory.remember(!stories.isEmpty, for: viewerId)
        }
        return fetched
    }
}

/// 送れなかった投稿を開き直す画面に渡すもの（`sheet(item:)` の印）
struct EditingPost: Identifiable {
    let id = UUID()
    let model: UploadViewModel
}

/// 人ごとの束の索引（2026-12-14 軽量化・札 #899）。`StoryPlayback.siblings(of:in:)` と同じ並び
/// （同じ人の分を一覧の順に集め、投稿の古い順に並べる）を、一覧1つにつき1回だけ作る
struct StorySiblingIndex {
    private let byUser: [String: [Story]]

    init(_ stories: [Story]) {
        var grouped: [String: [Story]] = [:]
        for story in stories {
            guard let userId = story.userId, !userId.isEmpty else { continue }
            grouped[userId, default: []].append(story)
        }
        byUser = grouped.mapValues { same in same.sorted { ($0.createdAt ?? "") < ($1.createdAt ?? "") } }
    }

    /// その1本と同じ投稿者の束。人の分からない1本・一覧に無い1本は、その1本だけ（`StoryPlayback.siblings` と同じ）
    func siblings(of story: Story) -> [Story] {
        guard let userId = story.userId, !userId.isEmpty, let same = byUser[userId],
              same.contains(where: { $0.id == story.id }) else { return [story] }
        return same
    }
}
