import SwiftUI

/// ホームの上段の札（元は板 01・55「開く場面ごとに1枚」。いまは横にめくる並び）。
///
/// どれを出すかは `HomeTopCard.cards` が決める。**当たる札と「今日のテーマ」を
/// 横にめくる並び**にする（2026-09-28・owner「両方欲しい」）。縦に積まないのは、
/// 写真の一覧が札の数だけ下がるため（写真が主役）。次の札の端を少し見せて、
/// めくれることを分からせる。並びは 旅の札 → 季節の札（今月の見ごろ）→ 今日のテーマ → 1年前
/// （owner・2026-09-29）。季節の札はほぼ毎日当たるので、テーマは2枚目になる日が多い。
///
/// 旅行プランはログイン中だけ読む。**取れなかった回は空のまま**
/// （札が出ないだけで、ホームは壊さない）。
///
/// 読み直すのは、人が替わったとき・`reloadToken` が変わったとき（引き下げ更新・
/// 前面に戻った・メニューのシートを閉じた）・札から旅行プランを開いて戻ったときだけ。
/// **ホームに戻るたびには取りに行かない**（Lambda の同時実行はアカウント全体で10）
struct HomeTopCardView: View {

    /// 今週のお題の札の背景と、みんなの参加に使う写真（`WeeklyThemeCard` に渡す）
    let themePhotos: [Photo]
    /// 自分の写真（一冊・1年前の判定と、今週のお題の参加の判定に使う）
    let myPhotos: [Photo]
    /// 自分の写真をこの人のぶんとして読めたか（読めるまでは常連の並び・`HomeTopCard.Audience.of`）
    var myPhotosKnown = false
    /// 変わったら旅行プランを読み直す（`GalleryView` が渡す）
    var reloadToken: Int = 0
    /// 「いまの季節のスポット」の段の中身を、写真の一覧の中（`GalleryView`）へ渡す口（#417 ④・2026-10-30）。
    /// 段の中身（索引・今日の一問・日・上の札に出ている場所）はこの画面が持っているので、決めるのはここのまま。
    /// 描くのは「おすすめ」の写真の大1→2→2 の後ろ（`GalleryView.feedSection`）
    @Binding var seasonShelf: HomeSeasonShelfSlot?
    /// ホームの縦の送りで、この札が見えている上端より上へ流れ切っているか（2026-10-31 #426）。
    /// ホームの外側を `VStack` にしたので、流れ出ても `onDisappear` が来ない。main（外側が `LazyVStack`）では
    /// 流れ出ると `onDisappear`、戻ると `onAppear` が来ていた——その扱い（見えていない間は差し替えを後回し・戻ったら
    /// 前面の確定を待って `landHomeCards`）を、この値の変わり目で続ける
    /// 公開の写真の一覧と、フォローしている人（友達が行きたい場所で撮った札・札 #710 の案9・`FriendWish`）
    var friendPhotos: [Photo] = []
    var followingIds: Set<String> = []
    /// 写真の無い観光スポットへの誘い（`FirstPhotoInvite`）が数える公開の一覧（**ブロックで絞る前**の全件）と、
    /// 読めたか（読めたときだけ誘う・2026-11-29）
    var inviteCensus: FirstPhotoInvite.Census = .init()
    var scrolledAway: Bool = false

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var environment: AppEnvironment
    /// 「行きたい」の鍵（「行きたい場所のこの季節」の札）
    @EnvironmentObject private var wishlist: WishlistStore
    /// 見頃のお知らせを予約してよいか（受け取る設定・端末の許可）
    @EnvironmentObject private var push: PushCenter
    @EnvironmentObject private var connectivity: Connectivity

    @State private var plans: [TripPlan] = []
    /// `plans` が誰のものか。**人が替わったら、取れるまで前の人のプランを出さない**
    @State private var plansOwner: String?
    /// 取り直した旅行プラン。**差し替えは見えている間だけ**（今日の一問の `pendingQuiz` と同じ形）
    /// ——旅行プランを開いたまま前面に戻ると、裏で札の並びが変わって開いていた画面が閉じていた
    @State private var pendingPlans: [TripPlan]?
    /// 最後に取れた条件（人と `reloadToken`）。同じなら取り直さない
    @State private var loadedKey: String?
    /// この人の旅行プランを一度も読めずに失敗した（先頭の旅行プランの札を出さない・`HomeTopCard.planLoad`）
    @State private var plansFailed = false
    /// 札に入れ終えたプランの持ち主（取れても差し替えを待つ間は骨組みのまま・`HomeTopCard.planLoad`）
    @State private var plansShownOwner: String?
    /// 選べる行きたい場所の数（`WishlistTripStart.count`・作る流れと同じ数え方）。数え終えるまで nil。
    /// 材料（行きたい場所・索引・公開の写真）が変わったときだけ、メインの外で数える
    @State private var wishPlaceCount: Int?
    /// 索引を取りに行ったか（取れなかったら、引けない鍵も含めた数で出す。骨組みのまま残さない）
    @State private var spotsTried = false
    /// 先頭の札から開くプラン（`existing`）。一覧は `HomePlanTarget.list`
    @State private var planTarget: HomePlanTarget?
    /// 先頭の旅行プランの札の「旅行プランを作る」（行きたい場所を全部選んで日付の段から・`wishlistTripCreate`）
    @State private var showWishlistCreate = false
    /// 札から旅行プランを開いた。戻ってきたら読み直す（そこで変えたかもしれない）
    @State private var reloadPlansOnReturn = false
    /// 札から開いた旅行プランから戻った回数。**読み込みの入口を `.task` 1つにまとめる**
    /// ——`onAppear` で別の `Task` を立てると、戻った瞬間の `.task` と2本同時に取りに行った
    @State private var returnReloads = 0
    @State private var openedBooks: Set<String> = []
    /// 「行きたい」の鍵の写し。**ホームに戻ったとき・人が替わったときだけ読み直す**——
    /// `wishlist.spotIds` をそのまま札に使うと、札から開いたスポットの画面で「行きたい」を
    /// 押した瞬間に札が差し替わり、押した元のリンクが裏で消えて**開いた画面が閉じる・
    /// 別のスポットに替わる**（一冊の札で踏んだのと同じ形・311fb3b のレビュー）
    @State private var wishedKeys: Set<String> = []
    /// 撮影スポットの索引（「この季節の撮影スポット」の札）。**取れなかった回は空のまま**
    /// ——札が出ないだけ。索引は静的な JSON（Lambda を通らない）で、サービスが
    /// 60秒の控えと端末の控えを持つ。**一度取れたら画面が生きている間は取り直さない**
    @State private var spots: [OfficialSpot] = []
    /// `spots` を書き換えた回数（段の中身を `seasonShelf` へ渡し直す合図。1,400件の配列を毎回比べない）
    @State private var spotsRevision = 0
    /// `spots` の新しさ（`takeFinishedSpots`）
    @State private var heldSpots = HeldSpotIndex()
    @ToastSender private var toasts
    /// 「N枚を載せる」を押して、写真を読んでいる途中の旅。読む間は札を出さない（もう一度押すと投稿の画面が2回開く）
    @State private var openingDevelopId: String?
    /// 重い計算の控え（写真の候補の並び・季節の段・詳細を取りに行く場所。材料が変わったときだけ計算し直す・
    /// `HomeTopCardMemo`・2026-11-14 札 #594）。中身を書き換えても画面は描き直さない（入れ物は同じ）
    @State private var memo = HomeTopCardMemo()
    /// 今日の一問（取れなかった日は nil のまま＝札を出さない）。サービスが日付ごとに覚えるので、
    /// 札から開いた画面は取り直さない
    @State private var quiz: DailyQuiz?
    /// 取り直した今日の一問。**差し替えはホームに戻ったとき（`onAppear`）だけ**——札の並びを
    /// 読み込みの最中に変えると、札から開いていた問題の画面が閉じる（押した元のリンクが消える・
    /// 一冊の札と同じ形・f3bcf5a のレビュー）
    @State private var pendingQuiz: DailyQuiz?
    /// ホームがいま見えているか（`onAppear`〜`onDisappear`）。**見えている間は札をその場で差し替え、
    /// 札から開いた画面が前に出ている間だけ後回しにする**——ホームのまま前面に戻る回（いちばん多い）は
    /// `onAppear` が来ないので、後回しだけにすると昨日の札が残り続けた（4621e39 のレビュー）
    @State private var isShown = false
    /// 戻るスワイプ途中の `onAppear` で札を差し替えない印（`FrontConfirm`）
    @State private var front = FrontConfirm()
    @State private var frontSettle: Task<Void, Never>?
    /// 今日の一問に答えたか（札の2行目を変える）。ホームに戻ったときに読み直す
    @State private var quizAnswered = false
    /// 今日の一問が決着したか（取れた・取れなかった）。**決着するまで「いまの季節のスポット」の段を出さない**
    /// （`HomeSpotShelf.visibleShelf`）。差し替えと同じく、見えている間に移す（`pendingQuizSettled`）
    @State private var quizSettled = false
    @State private var pendingQuizSettled = false
    /// 札と段の「今日」。🔴 **`Date()` をその場で読まない**（2026-10-18・スポットを日替わりにしたとき）。
    /// 札・段は毎日 0 時に替わるので、その場で読むと、札から開いた撮影スポットの画面が前に出ている間に
    /// 日をまたいだあと、何かで描き直した瞬間に押した元のリンクが消えて**開いていた画面が閉じる**
    /// （一冊の札・今日の一問と同じ形）。進めるのはホームが見えているときだけ（`advanceDay`）:
    /// 前面が確定したとき（`landHomeCards`）・アプリが前面に戻ったとき（`scenePhase` が `.active`）・
    /// 今日の一問を読み直したとき（早抜けの回も）・ホームのまま 0 時を過ぎたとき（`waitForNextDay`）。
    /// 🔴 **一問の読み直しだけに頼らない**——一問は日本時間で替わるので、日本の外では前面に戻っても
    /// 一問が「もう今日の分」で早抜けし、札が昨日のまま残った（96e499b7 のレビュー）
    @State private var cardsNow = Date()
    /// 撮影スポットを払う全画面（入口は札の1枚目・`SpotSwipeView`・2026-11-11）
    @State private var showSwipe = false
    /// 一度でも払う画面を開いたか（入口の一行を「行きたい n か所 · 続きから」にする）。閉じたときに読み直す
    @State private var swipeStarted = SpotSwipeProgress().started
    @Environment(\.scenePhase) private var scenePhase
    /// 端末の写真の一冊（①現像の「現像前の旅」を探す・2026-11-12 札 #543）。読むのは店（起動・ログインで後ろで読む）
    @ObservedObject private var deviceTrips = DeviceTripShelfStore.shared
    /// 旅の下書きの見直し（案3・板 15e）。閉じたあとに投稿の画面を開くなら `draftPost`
    @State private var draftReviewing: LibraryTrip?
    @State private var draftPost: (trip: LibraryTrip, ids: [String])?
    /// 今日撮った写真の束から開くストーリーの作る画面（板 43f・`TodayStory`）
    @State private var todayStory: StoryComposerSeed?
    /// 現像の控え（払った途中・閉じた旅）を読み直す合図（画面を閉じたら上げる）
    @State private var developRevision = 0
    /// 札から消した・抜けた旅行プランと、ホームに出さない印（2026-11-12・`TripPlanRemovalQueue`）
    @ObservedObject private var removal = TripPlanRemovalQueue.shared
    /// 「仲間全員から削除」の確かめ（他人に影響する操作だけ聞く・`HomeTripCardMenu`）
    @State private var confirmingEveryone: TripPlan?

    /// 友達の行きたい場所の札の印（出した組・今日の1枚・出さない人）を読み直す合図
    @State private var friendWishRevision = 0
    /// 友達の行きたい場所の札の「話す」で開くシート
    @State private var friendTalk: FriendWish.Hit?
    private let friendWishMemory = FriendWishMemory()

    /// 写真の無い観光スポットへの誘い（2026-11-29・集客の計画の案3・`FirstPhotoInviteModel`）
    @ObservedObject private var invite = FirstPhotoInviteModel.shared

    private let opened = OpenedTripBooks()
    private let developStore = DevelopProgressStore.forHome()

    var body: some View {
        let _ = PerfChangeLog.note(Self.self)   // なぜ評価し直したか（UI テストのときだけ・札 #594 の下調べ）
        let _ = PerfRecorder.shared.hit("home.topCard.body")   // 評価の回数（UI テストのときだけ・札 #594）
        // 「いまの季節のスポット」の段は、2026-10-03 から札の並びの下に置いていたが、**#417 ④（2026-10-30 owner 採用）で
        // 「おすすめ」の写真の大1→2→2 の後ろへ移した**（札の「AUTUMN SPOT」との2段続きが解け、切り替えが1画面目に上がる）。
        // 中身はここで決めて `seasonShelf` で渡す（札の並びは**1回だけ計算して**、札と段の両方に使う）
        let choices = self.choices
        cardsReturn(choices)
            .viewTypeBoundary()
            // 送って流れ出た・戻った（`scrolledAway`）も、画面に出た・出なくなったと同じに扱う
            .onChange(of: scrolledAway) { _, away in
                if away { wentOutOfView() } else { cameIntoView() }
            }
            // 起動直後は許可の読み込みが索引より遅いことがある（初めは「許可なし」）。分かったときに入れ直す
            .onChange(of: push.isAuthorized) { _, _ in scheduleSeasonReminder() }
            .onChange(of: push.isEnabled) { _, _ in scheduleSeasonReminder() }
            .onChange(of: auth.userId) { _, userId in
                // 前の人の行きたい場所の数を出さない（数え直すまで骨組み）
                wishPlaceCount = nil
                openedBooks = opened.ids(for: userId)
                wishedKeys = wishlist.spotIds
                removal.userChanged()
                removal.loadHidden(userId: userId, today: cardsDay)
            }
            // 旅の下書きの見直し（案3・板 15e）。「N枚を載せる」なら、閉じきってから今の投稿の画面へ
            .fullScreenCover(item: $draftReviewing, onDismiss: {
                guard let post = draftPost else { developRevision += 1; return }
                draftPost = nil
                developRevision += 1
                // 載せると決めた旅は札から下ろす（投稿の画面を途中で閉じても、送信の控えの「続きから」で戻れる）。
                // **下ろすのは写真を読めて投稿の画面を開くとき**（2026-12-22。読めなかった回に札だけ消えていた）
                DevelopPhotos.openUploadScreen(ids: post.ids, trip: post.trip, toasts: toasts,
                                               loading: { openingDevelopId = $0 ? post.trip.id : nil }) {
                    developStore.close(post.trip.id, for: auth.userId, now: cardsNow)
                    openingDevelopId = nil
                    developRevision += 1
                }
            }) { trip in
                TripDraftReviewView(trip: trip, name: developName(trip), spots: spots) { ids in draftPost = (trip, ids) }
            }
            // 今日の写真の束からストーリーを作る（板 43f）。写真は端末の写真のまま渡し、作る画面が一覧と同じ道で読む
            .fullScreenCover(item: $todayStory) { seed in
                NavigationStack { StoryComposerView(seed: seed) }
            }
    }

    /// 札の並びと、札から開く画面（いちばん内側の段。段の頭は型の境目で切る・`ScreenTypeStackTests`・札 #1074）
    private func cardsOpening(_ choices: [HomeTopCard.Choice]) -> some View {
        content(choices)
            .viewTypeBoundary()
            // UI テストのときだけ: 札の小さい行（出典）の幅と札の背を、札の外の見えない要素に出す（`TopCardProbe`・2026-11-14）
            .overlayPreferenceValue(TopCardProbeKey.self) { values in
                LayoutProbe(identifier: "home.topCard.probe", value: values.joined(separator: " | "))
            }
            .fullScreenCover(isPresented: $showSwipe, onDismiss: { swipeStarted = SpotSwipeProgress().started }) {
                SpotSwipeView()
            }
            // 先頭の旅行プランの札の「旅行プランを作る」。作ったプランを開いたら、戻ったときに札を読み直す
            .wishlistTripCreate(isPresented: $showWishlistCreate) { reloadPlansOnReturn = true }
            // 先頭の札の「開く」「一覧を開く」（日付の無いプラン・過ぎた旅だけの人）。戻ったら札を読み直す
            .navigationDestination(item: $planTarget) { target in
                Group {
                    switch target {
                    case .plan(let planId): TripPlanOpenView(planId: planId)
                    case .list: TripPlansView()
                    }
                }
                .onAppear { reloadPlansOnReturn = true }
            }
    }

    /// 読み込みの段
    private func cardsLoading(_ choices: [HomeTopCard.Choice]) -> some View {
        cardsOpening(choices)
            .viewTypeBoundary()
            .task(id: wishCountKey) { await countWishPlaces() }
            // 行きたい場所が変わったら（払う画面で足した・外した）、見えている間だけ数え直す（見えていない間は戻ったとき）
            .onChange(of: wishlist.spotIds) { _, ids in
                if isShown { wishedKeys = ids }
            }
            // 友達の行きたい場所の札の「話す」（札 #710 の案9）
            .sheet(item: $friendTalk) { hit in
                FriendWishTalkSheet(photo: hit.photo, place: hit.place, peerId: hit.ownerId)
            }
            .onChange(of: shelfKey(choices), initial: true) { _, _ in
                seasonShelf = visibleShelf(choices).map { HomeSeasonShelfSlot(shelf: $0, spots: spots) }
                PerfRecorder.shared.mark("home.seasonShelf.set")   // 起動直後の停止の切り分け（UI テストのときだけ・2026-11-07）
            }
            .task(id: "\(auth.userId ?? "-")#\(reloadToken)#\(returnReloads)") { await load() }
            .task { await loadSpots() }
            // 写真の無い観光スポットへの誘いが数える、自動の結びの表（ログイン中だけ・索引と同じ控えの口）
            .task(id: "links#\(auth.userId ?? "-")#\(reloadToken)") {
                guard auth.userId != nil else { return }
                let links = await environment.spots.fetchPhotoLinks()
                if !Task.isCancelled { invite.useLinks(links) }
            }
            // 札・段・当日の行に出るスポットの詳細（写真・季節の文）。分けた置き場の索引だけの行のときだけ読む
            // （`SpotDetailNeeds`・2026-10-07）。重ねたら鍵が空になって止まる
            .task(id: SpotDetailNeeds.key(detailNeeds(choices))) { await loadDetails(choices) }
            // 日が進んだら今日の一問も取り直す（ホームのまま 0 時を過ぎた回）
            .task(id: "\(reloadToken)#\(cardsDay)") { await loadQuiz() }
            // ホームのまま 0 時を過ぎたら札と段を今日へ（`advanceDay`・壁時計で確かめ直す）
            .task(id: cardsDay) { await waitForNextDay() }
    }

    /// 前面と画面への出入りの段
    private func cardsReturn(_ choices: [HomeTopCard.Choice]) -> some View {
        cardsLoading(choices)
            .viewTypeBoundary()
            // 前面に戻ったら、一問の読み直しを待たずに日を確かめる（ホームが見えているときだけ）
            .onChange(of: scenePhase) { _, phase in
                if phase == .active, isShown { advanceDay() }
                // 札から消した旅行プラン: 裏に回ったら6秒を待たずに送る・前面に戻ったら送れなかった分を送り直す
                if phase == .background { removal.commitNow() }
                if phase == .active { resumeRemovals() }
            }
            // 電波が戻ったら、圏外で送れなかった削除を送り直す
            .onChange(of: connectivity.isOffline) { _, offline in
                if !offline { resumeRemovals() }
            }
            .confirmationDialog(HomeTripCardMenu.confirmTitle(confirmingEveryone.map(\.displayTitle) ?? ""),
                                isPresented: Binding(get: { confirmingEveryone != nil },
                                                     set: { if !$0 { confirmingEveryone = nil } }),
                                titleVisibility: .visible) {
                Button(HomeTripCardMenu.confirmButton, role: .destructive) {
                    if let plan = confirmingEveryone { remove(plan, .deleteForEveryone) }
                    confirmingEveryone = nil
                }
                Button(Labels.Common.cancel, role: .cancel) { confirmingEveryone = nil }
            } message: {
                Text(HomeTripCardMenu.confirmMessage)
            }
            // ホームに戻ってきたら、開いた一冊の印を読み直す（札を下げる）。
            // 札から旅行プランを開いていたら、プランも読み直す（`.task` の鍵を変えて）
            //
            // 🔴 **開いた印を読み直すのはここと人が替わったときだけ。** 読み込み（`load`）で
            // 読み直すと、一冊を読んでいる最中に前面へ戻った合図で札が差し替わり、
            // 押した元のリンクが消えて一冊の画面が閉じることがある
            .onAppear { cameIntoView() }
            .onDisappear { wentOutOfView() }
    }

    // MARK: - ①現像前の旅（2026-11-12 札 #543）

    /// 端末の写真の一冊（見本の通信では同梱の見本・`DevelopPreview`）
    private var deviceBooks: [LibraryTrip] {
        let preview = DevelopPreview.trips(now: cardsNow)
        if !preview.isEmpty { return preview }
        // 投稿した写真の日と位置は写真が変わったときだけ作る（`HomeTopCardMemo.postedShots`・2026-11-24 札 #594）
        return deviceTrips.books(posted: memo.postedShots(myPhotos), isMine: auth.userId != nil)
    }

    private func developName(_ trip: LibraryTrip) -> String? {
        if TodayDraft.isToday(trip) {
            return memo.todayPlace(.init(trip: trip, spotsRevision: spotsRevision), spots: spots)
        }
        return DevelopPreview.names(now: cardsNow)[trip.id] ?? deviceTrips.names[trip.id]
    }

    /// 今日撮った写真の一冊（`TodayDraft`・2026-12-21）。見本の通信では同梱の見本（`DevelopPreview.todayShots`）
    private var todayTrip: LibraryTrip? {
        let preview = DevelopPreview.todayShots(now: cardsNow)
        // 端末の写真は新しい順。今日の分は頭にあるので、頭の2000枚だけを見る（描くたびに全部を回さない）
        let shots = preview.isEmpty ? Array(deviceTrips.shots.prefix(2000)) : preview
        // 写真、投稿、日付が替わったときだけ作る（2026-12-22。描くたびに最大2000枚を投稿と突き合わせていた）
        return memo.todayTrip(.init(shots: shots, myPhotos: myPhotos, now: Date()))
    }

    /// ホームに出す「旅の下書き」の札（`DevelopTrips.candidate`）。旅が無ければ、今日撮った写真の札（`TodayDraft`）。
    /// `developRevision` で閉じた旅を読み直す
    private var developChoice: HomeTopCard.Choice? {
        _ = developRevision
        guard auth.userId != nil else { return nil }
        var hidden = developStore.hidden(for: auth.userId, now: cardsNow)
        if let openingDevelopId { hidden.insert(openingDevelopId) }
        if let trip = DevelopTrips.candidate(books: deviceBooks, now: cardsNow, closed: hidden) {
            return .develop(trip: trip, name: developName(trip))
        }
        guard let today = todayTrip, !hidden.contains(today.id) else { return nil }
        return .develop(trip: today, name: developName(today))
    }

    /// 友達が行きたい場所で撮った写真の、今日の1枚（札 #710 の案9）。印は描いたあとに付ける（`recordFriendWish`）
    /// 鍵（写真、フォロー、行きたい場所の鍵、日）が変わったときだけ計算する（`HomeTopCardMemo.friendWishHit`・2026-11-23）
    private var friendWishHit: FriendWish.Hit? {
        guard let me = auth.userId else { return nil }
        let today = cardsDay
        let key = HomeTopCardMemo.FriendWishKey(photos: friendPhotos, following: followingIds, me: me, keys: wishedKeys,
                                                day: today, spotsRevision: spotsRevision, revision: friendWishRevision)
        return memo.friendWishHit(key) {
            let state = friendWishMemory.state(for: me)
            let hits = FriendWish.hits(photos: friendPhotos, following: followingIds, me: me, keys: wishedKeys, spots: spots,
                                       muted: Set(state.muted), now: cardsNow)
            return FriendWish.pick(hits, state: state, today: today)
        }
    }

    /// 写真の無い観光スポットへの誘い（2026-11-29・`FirstPhotoInviteModel.hit`。材料が変わったときだけ探す）
    private var firstPhotoHit: FirstPhotoInvite.Hit? {
        invite.hit(me: auth.userId, trips: deviceBooks, spots: spots, spotsRevision: spotsRevision,
                   photos: inviteCensus.photos, photosKnown: inviteCensus.known, offline: connectivity.isOffline)
    }

    /// 出した札に印を付ける（同じ人と同じ場所の組は1回・1日に1枚）
    private func recordFriendWish(_ hit: FriendWish.Hit) {
        guard let me = auth.userId else { return }
        let state = friendWishMemory.state(for: me)
        let next = FriendWish.record(hit, state: state, today: cardsDay)
        if next != state { friendWishMemory.save(next, for: me) }
    }

    /// 札のあいだ
    private static let spacing: CGFloat = JPSpace.xs
    /// 左右の余白（1枚の日の札と同じ）
    private static let margin: CGFloat = JPSpace.gutter
    /// 画面の右端に見せる次の札の幅（めくれることの合図）
    private static let peek: CGFloat = JPSpace.xl

    /// 今日の札の並び（`HomeTopCard.cards` から、その人に出す**最大3枚**・`HomeTopCard.arrange`・2026-11-12）。
    /// 段（`spotShelf`）も同じ並びを見て、札に出ている場所を除く。今日の一問は探すの段へ移したので札に出さない
    /// （問題は読み続ける——段から一問の選択肢の場所を除くため・`HomeSpotShelf.visibleShelf`）。
    /// 撮影スポットを払う入口（`HomeTopCard.withSwipe`・2026-11-11）も候補に入れ、何枚目に出すかは人ごとの表
    /// （`HomeTopCard.priority`・`order` の `spotSwipe`・第10章）で決める（1.1.84 のまとめ）
    private var choices: [HomeTopCard.Choice] {
        // 時間を測る（UI テストのときだけ・`PerfTimeline.measure`・札 #594 の下調べ。無効ならそのまま計算する）
        PerfTimeline.shared.measure("home.topCard.choices") { computeChoices() }
    }

    private func computeChoices() -> [HomeTopCard.Choice] {
        let today = HomeTopCard.today(cardsNow, in: .current)
        // 索引から決まる2枚と入口の写真は、材料が変わったときだけ（`HomeTopCardMemo.seasonCards`・`swipeCover`・2026-11-26 判断）
        let seasonCards = today.map {
            memo.seasonCards(.init(today: $0, spotsRevision: spotsRevision, wishlist: wishedKeys, quiz: quiz), spots: spots)
        }
        // ホームに出さない旅・札から消した旅行プランは渡さない（2026-11-12・`HomeHiddenTrips`）
        let shownPlans = HomeHiddenTrips.visible(plansOwner == auth.userId ? plans : [],
                                                 hidden: removal.hiddenTrips, excluding: removal.removedIds)
        let cards = HomeTopCard.cards(now: cardsNow,
                              plans: shownPlans,
                              myPhotos: myPhotos, openedBookDays: openedBooks, spots: spots,
                              wishlist: wishedKeys, quiz: quiz,
                              develop: PerfTimeline.shared.measure("home.topCard.develop") { developChoice },
                              friendWish: PerfTimeline.shared.measure("home.topCard.friendWish") { friendWishHit },
                              firstPhoto: PerfTimeline.shared.measure("home.topCard.firstPhoto") { firstPhotoHit },
                              // 一冊ができた・1年前は写真・開いた印・今日が変わったときだけ（`HomeTopCardMemo.photoCards`・2026-11-24 札 #594）
                              photoCards: memo.photoCards(.init(myPhotos: myPhotos, openedBookDays: openedBooks,
                                                                today: today, timeZone: .current)),
                              seasonCards: seasonCards)
        let cover = memo.swipeCover(.init(spotsRevision: spotsRevision, shown: HomeTopCard.swipeShown(cards),
                                          day: HomeTopCard.swipeDay(today)), spots: spots)
        let all = HomeTopCard.withSwipe(cards, cover: cover)
        let audience = HomeTopCard.Audience.of(signedIn: auth.userId != nil,
                                               myPhotos: myPhotosKnown ? myPhotos : nil)
        // 先頭の旅行プランの札（ログイン中だけ・2026-12-11 札 #875 の3）。3枚の並びの外に、いつも1枚目に置く
        let plan = auth.userId == nil ? nil
            : HomeTopCard.planCard(today: today, plans: shownPlans, load: planLoad, wishCount: wishPlaceCount)
        return HomeTopCard.lineup(all, audience: audience, plan: plan)
    }

    /// 旅行プランの読み込み（先頭の旅行プランの札）。**一度読めたら、読み直しの失敗では札を消さない**
    private var planLoad: HomeTopCard.PlanLoad {
        HomeTopCard.planLoad(me: auth.userId, shownOwner: plansShownOwner, failed: plansFailed)
    }

    /// 行きたい場所の数を数え直す鍵（行きたい場所・索引・公開の写真の並び）
    private var wishCountKey: String {
        "\(auth.userId ?? "-")#\(wishedKeys.sorted().joined(separator: ","))#\(spotsRevision)#\(spotsTried)#\(inviteCensus.known)"
            + "#\(themePhotos.count)#\(themePhotos.first?.id ?? "-")"
    }

    /// 選べる行きたい場所を数える（メインの外・`WishlistTripStart.count`）。索引が取れなかったら鍵の数のまま。
    /// **公開の写真を全部読めるまで（`inviteCensus.known`）待つ**——途中の一覧で数えると、撮影地の行きたい場所が欠けて少なく出る
    private func countWishPlaces() async {
        guard spotsTried || !spots.isEmpty, inviteCensus.known else { return }
        let keys = wishedKeys, index = spots, photos = themePhotos   // 公開の写真（ブロックを落としたもの）
        let counted: Int
        if index.isEmpty {
            counted = keys.count
        } else {
            counted = await OffMain.run {
                WishlistTripStart.count(wishlistKeys: keys, places: DerivedSpot.allMergedBySlug(in: photos), index: index)
            }
        }
        guard !Task.isCancelled else { return }
        wishPlaceCount = counted
    }

    /// 「いまの季節のスポット」の段の中身。**索引が取れていない・候補が無い日・今日の一問が決着する前は nil**
    /// （空き地を作らない・`HomeSpotShelf.visibleShelf`）。上の札に出ている場所と今日の一問の選択肢は除く。
    /// 並びが変わるのは、札と同じく索引が取れたとき・ホームに戻ったとき（行きたい場所）・
    /// 見えている間（今日の一問）だけ——段から開いた画面が前に出ている間に札が消えて閉じることはない
    private func visibleShelf(_ choices: [HomeTopCard.Choice]) -> HomeSpotShelf.Shelf? {
        PerfTimeline.shared.measure("home.topCard.visibleShelf") {   // 時間を測る（UI テストのときだけ・札 #594）
            memo.visibleShelf(shelfMemoKey(choices)) {
                HomeSpotShelf.visibleShelf(today: HomeTopCard.today(cardsNow, in: .current), spots: spots,
                                           choices: choices, quiz: quiz, quizSettled: quizSettled)
            }
        }
    }

    /// 季節の段と詳細の控えの鍵（`visibleShelf` の材料。索引は書き換えの番号で見る）
    private func shelfMemoKey(_ choices: [HomeTopCard.Choice]) -> HomeTopCardMemo.ShelfKey {
        HomeTopCardMemo.ShelfKey(today: HomeTopCard.today(cardsNow, in: .current), spotsRevision: spotsRevision,
                                 choices: choices, quiz: quiz, quizSettled: quizSettled)
    }

    /// 段を渡し直す合図（段の中身と、索引の書き換え）
    private func shelfKey(_ choices: [HomeTopCard.Choice]) -> HomeSeasonShelfKey {
        HomeSeasonShelfKey(shelf: visibleShelf(choices), spotsRevision: spotsRevision)
    }

    @ViewBuilder
    private func content(_ choices: [HomeTopCard.Choice]) -> some View {
        // 旅の下書き（案3・板 15d）は写真4枚と場所の札を持つ背の高い札なので、横にめくる並びに入れず上に1枚で置く
        let draft = choices.first(where: \.isTripDraft)
        let rest = choices.filter { !$0.isTripDraft }
        VStack(spacing: JPSpace.m) {
            if let draft { card(for: draft, inCarousel: false).viewTypeBoundary() }
            if !rest.isEmpty { carousel(rest).viewTypeBoundary() }
        }
    }

    @ViewBuilder
    private func carousel(_ choices: [HomeTopCard.Choice]) -> some View {
        if choices.count == 1, let only = choices.first {
            // 1枚の日はいまと同じ（左右 16 の余白で画面いっぱい）
            card(for: only, inCarousel: false).viewTypeBoundary()
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: Self.spacing) {
                    ForEach(choices, id: \.slot) { choice in
                        card(for: choice, inCarousel: true)
                            .viewTypeBoundary()
                            // 渡る幅は左右の余白を除いたもの。**右の余白は中身を切らない**ので
                            // 次の札はその 16 の上にも見える——見せ幅から余白ぶんを戻して引く
                            // （引き忘れると 24 ではなく 40 見えていた）
                            .containerRelativeFrame(.horizontal) { width, _ in
                                max(width - Self.spacing - (Self.peek - Self.margin), 0)
                            }
                    }
                }
                // 1枚ずつ止まる目印は**並びに直接**付ける（Apple の例と同じ。間に別の
                // 修飾を挟むと子に届くかが仕様から読めない）
                .scrollTargetLayout()
                // **背を揃える。** いちばん高い札（今日のテーマの「参加する」・季節の札の案内の2行）に
                // 合わせ、めくるたびに下の一覧が上下しないようにする
                .fixedSize(horizontal: false, vertical: true)
            }
            // 1枚ずつ止まり、札の左端は余白 16 の位置（1枚の日の札と同じ）。
            // **最後の札だけは右端に寄せて止まる**——流せるのは中身の
            // 右端までなので、左に1枚前の札の端が見える（横の並びの普通の止まり方）
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, Self.margin, for: .scrollContent)
        }
    }

    /// 札1枚。`inCarousel` のときは外の余白を持たず、並びの高さいっぱいに伸びる
    @ViewBuilder
    private func card(for choice: HomeTopCard.Choice, inCarousel: Bool) -> some View {
        switch choice {
        case .departure(let plan, let daysUntil):
            NavigationLink {
                // 出発の当日は、一覧を挟まずに「旅のいま」（2026-11-16 判断・使い勝手の見直し A2・
                // 押す回数 札 → 一覧 → プラン → 送る（2＋送る）→ 1。2026-12-14 から日程ではなく「旅のいま」・頁23の案3）。
                // 出発の前の日までは今どおり一覧
                if Self.opensPlan(daysUntil: daysUntil) {
                    TripNowOpenView(planId: plan.planId)
                        .onAppear { reloadPlansOnReturn = true }
                } else {
                    TripPlansView()
                        .onAppear { reloadPlansOnReturn = true }
                }
            } label: {
                card(eyebrow: L("旅行プラン", "TRIP PLAN"), eyebrowLabel: L("旅行プラン", "Trip plan"),
                     title: plan.displayTitle,
                     line: daysUntil == 0
                        ? L("今日から\u{2002}1日目", "Starts today\u{2002}Day 1")
                        : L("出発まで\(daysUntil)日", daysUntil == 1 ? "1 day to go" : "\(daysUntil) days to go"),
                     // 前日と当日は、予定した撮影スポットの光の時刻（当日モード・`TripLight`）
                     detail: tripLight(plan) ?? (plan.itemCount > 0 ? TripPlanText.placeCount(plan.itemCount) : nil),
                     backdrop: nil, detailTruncation: .tail, reservesMenu: true, inCarousel: inCarousel)
            }
            .buttonStyle(.plain)
            .tripCardMenu(menuItems(for: plan), label: HomeTripCardMenu.menuLabel, inCarousel: inCarousel) { item in
                choose(item, plan)
            }
        case .onTrip(let plan, let dayNumber):
            // 2026-11-16 判断（使い勝手の見直し A2）: 札を押すと今日の日程（今日の日まで送った姿）。
            // 前は札が投稿の画面を開き、日程は メニュー → 旅行プラン → プラン → 送る（3＋送る）だった → 1。
            // 投稿の入口は札の右の「＋」（36 の丸・当たり 44）だけに残す（押す回数は今どおり 1）。
            // 2026-12-14（頁23の案3・owner「3つとも作る」）: 開くのは「旅のいま」（次の場所と今日の予定）。
            // 日程の全体は、その画面の右上の「日程」から（押す回数 2）
            NavigationLink {
                TripNowOpenView(planId: plan.planId)
                    .onAppear { reloadPlansOnReturn = true }
            } label: {
                card(eyebrow: L("旅の途中", "ON TRIP"), eyebrowLabel: L("旅の途中", "On a trip"),
                     title: plan.displayTitle,
                     line: Self.onTripLine(dayNumber: dayNumber),
                     detail: tripLight(plan),
                     backdrop: nil,
                     // 右は「＋」を重ねるので印を置かない（字が「＋」の下に潜らない幅だけ空ける）
                     trailingSymbol: nil, detailTruncation: .tail, reservesMenu: true, inCarousel: inCarousel)
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("次の場所と今日の予定を開きます", "Opens your next stop and today's plan"))
            .overlay(alignment: .bottomTrailing) { onTripPostButton(inCarousel: inCarousel) }
            .tripCardMenu(menuItems(for: plan), label: HomeTripCardMenu.menuLabel, inCarousel: inCarousel) { item in
                choose(item, plan)
            }
        case .bookReady(let trip):
            NavigationLink {
                TripBookView(trip: trip, isPublic: LikedPhotos.fromPublicFeed(themePhotos),
                            // 一冊ができた知らせは自分の写真（`HomeTopCard.bookReady` の `myPhotos`）から作る
                            isMine: true)
                    // **開いたら札を下げる**（何度も同じ知らせを出さない）。
                    // 🔴 **ここでは印を残すだけ**——いま札を差し替えると、押した元の
                    // リンクが裏で消え、開いたばかりの一冊が勝手に閉じることがある。
                    // 差し替えはホームに戻ってきたとき（`body` の `onAppear`）
                    .onAppear { opened.mark(HomeTopCard.bookKey(trip), for: auth.userId) }
            } label: {
                card(eyebrow: L("旅の一冊", "TRIP BOOK"), eyebrowLabel: L("旅の一冊", "Trip book"),
                     title: L("旅の一冊ができました", "Your trip book is ready"),
                     line: "\(TripBook.tripTitle(of: trip))\u{2002}\(TripBook.daysLabel(trip.days))\u{2002}"
                        + PhotoMapViewModel.photoCountLabel(trip.photos.count),
                     detail: nil,
                     backdrop: trip.cover, inCarousel: inCarousel)
            }
            .buttonStyle(.plain)
        case .develop(let trip, let name):
            // 旅の下書き（案3・2026-12-11・板 15d）。前の「まだ載せていない旅」の札（色を抜いたフィルムの3コマ・払う画面）を
            // 場所ごとの見直しに替えた。「1年前」の輪の「投稿にする」も同じ見直しを開く
            HomeTripDraftCard(trip: trip, name: name, spots: spots,
                              limited: deviceTrips.status == .limited || PreviewSession.developLimited,
                              onReview: { draftReviewing = trip },
                              onLater: {
                                  developStore.later(trip.id, for: auth.userId, now: cardsNow)
                                  developRevision += 1
                              },
                              onClose: {
                                  developStore.close(trip.id, for: auth.userId, now: cardsNow)
                                  developRevision += 1
                              },
                              onStory: { choice in
                                  todayStory = StoryComposerSeed(libraryIds: choice.picked, place: choice.sticker)
                              })
        case .oneYearAgo(let photo, let byUploadDate):
            NavigationLink {
                // 1年前の札は自分の写真（`HomeTopCard.oneYearAgo(myPhotos:)`）。個別ページが
                // 在るのは公開一覧（`themePhotos`＝ホームの一覧）に載っているときだけ（`PhotoLink`）
                PhotoDetailView(photo: photo, fromPublicFeed: LikedPhotos.fromPublicFeed(themePhotos)(photo),
                                context: [photo])
            } label: {
                card(eyebrow: L("1年前の今日", "ONE YEAR AGO"), eyebrowLabel: L("1年前の今日", "A year ago"),
                     title: byUploadDate ? L("1年前に投稿", "Posted a year ago")
                                         : L("1年前の今ごろ", "A year ago"),
                     line: yearAgoLine(photo),
                     detail: nil,
                     backdrop: photo, inCarousel: inCarousel)
            }
            .buttonStyle(.plain)
        case .yearRecap(let summary):
            // 今年の旅（2026-12-12 案「次のおすすめ6案」の1）。12月と1月の最初の週だけ。押すとまとめの画面
            NavigationLink {
                YearRecapView(summary: summary, publicPhotos: themePhotos)
            } label: {
                card(eyebrow: summary.eyebrow, eyebrowLabel: L("\(summary.year)年の旅", "Your \(summary.year) in travel"),
                     title: summary.cardTitle,
                     line: L("写真で1年をふり返る", "Look back on your year in photos"),
                     detail: summary.cardDetail,
                     backdrop: summary.best ?? summary.covers.first, inCarousel: inCarousel)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.yearRecap")
        case .inSeason(let spot, let season, let guide):
            NavigationLink {
                OfficialSpotView(spot: spot, spots: spots, photos: themePhotos)
            } label: {
                // 見出しは**季節の名前**（「秋の撮影スポット」）。「いま見頃」とは言わない
                card(eyebrow: HomeTopCard.seasonCardEyebrow(season),
                     eyebrowLabel: HomeTopCard.seasonEyebrow(season),
                     title: spot.name,
                     line: guide,
                     // **写真を出すなら作者とライセンスも出す**（CC BY・CC BY-SA の条件。
                     // 薄い背景でも写真は写真）。出典の頭は切らない（`TopCardCredit`・2026-11-14 判断）
                     detail: Self.spotDetail(spot), credit: Self.spotCredit(spot),
                     backdrop: nil, backdropURL: spot.photo?.url, inCarousel: inCarousel)
            }
            .buttonStyle(.plain)
        case .wishlistSeason(let spot, let season, let guide):
            NavigationLink {
                OfficialSpotView(spot: spot, spots: spots, photos: themePhotos)
            } label: {
                card(eyebrow: L(HomeTopCard.wishlistEyebrow(season), "WISHLIST"),
                     eyebrowLabel: HomeTopCard.wishlistEyebrow(season),
                     title: spot.name,
                     line: guide,
                     // 写真を出すなら作者とライセンスも出す（季節の札と同じ）
                     detail: Self.spotDetail(spot), credit: Self.spotCredit(spot),
                     backdrop: nil, backdropURL: spot.photo?.url, inCarousel: inCarousel)
            }
            .buttonStyle(.plain)
        case .friendWish(let hit):
            // 友達が行きたい場所で撮った（札 #710 の案9）。札は写真の詳細へ、右下の「話す」はメッセージへ、⋯ で出さない
            NavigationLink {
                PhotoDetailView(photo: hit.photo, fromPublicFeed: LikedPhotos.fromPublicFeed(themePhotos)(hit.photo),
                                context: [hit.photo])
            } label: {
                card(eyebrow: L(FriendWish.eyebrowLabel, "WISH LIST"), eyebrowLabel: FriendWish.eyebrowLabel,
                     title: hit.place,
                     line: FriendWish.takenBy(hit.photo.displayName ?? ""),
                     detail: FriendWish.yourPlace,
                     backdrop: hit.photo, trailingSymbol: nil, reservesMenu: true, inCarousel: inCarousel)
            }
            .buttonStyle(.plain)
            .friendWishActions(inCarousel: inCarousel, talk: { friendTalk = hit }) {
                if let me = auth.userId {
                    friendWishMemory.save(FriendWish.mute(hit.ownerId, state: friendWishMemory.state(for: me)), for: me)
                }
                friendWishRevision += 1
            }
            .onAppear { recordFriendWish(hit) }
            .accessibilityIdentifier("home.friendWish")
        case .firstPhoto(let hit):
            // 写真の無い観光スポットへの誘い（2026-11-29・集客の計画の案3）。左は本人の写真（色のまま）、右下の「投稿する」と札のどこを
            // 押しても同じ（投稿の画面）。押す回数: 札 → 投稿する の2回
            Button {
                Task { await invite.open(hit) }
            } label: {
                card(eyebrow: FirstPhotoInvite.eyebrow, eyebrowLabel: FirstPhotoInvite.eyebrowSpoken,
                     title: hit.spot.name,
                     line: FirstPhotoInvite.line,
                     detail: invite.unreadable == hit.shot.id
                        ? FirstPhotoInvite.unreadable
                        : FirstPhotoInvite.shotLine(hit.shot.date, timeZone: hit.trip.timeZone),
                     backdrop: nil, ownShot: hit.shot.id, trailingSymbol: nil, detailTruncation: .tail,
                     reservesMenu: true, inCarousel: inCarousel)
            }
            .buttonStyle(.plain)
            .disabled(invite.preparing)
            .accessibilityHint(FirstPhotoInvite.hint)
            .accessibilityIdentifier("home.firstPhoto")
            .firstPhotoInviteActions(inCarousel: inCarousel, preparing: invite.preparing,
                                     post: { Task { await invite.open(hit) } },
                                     mute: { invite.decline(hit.spot.spotId, userId: auth.userId) })
        case .swipe(let cover):
            // 押すと全画面の払う画面。**札の上で払う操作は置かない**（札の並びは横にめくるので、指を取り合う）。
            // 未ログインでも開ける（払った「行きたい」は端末に入り、ログインで引き継ぐ）
            Button {
                showSwipe = true
            } label: {
                card(eyebrow: L(SpotSwipe.eyebrowLabel, "WHERE TO NEXT"), eyebrowLabel: SpotSwipe.eyebrowLabel,
                     title: SpotSwipe.cardTitle,
                     line: SpotSwipe.cardLine(started: swipeStarted, wishCount: wishlist.spotIds.count,
                                              signedIn: auth.userId != nil),
                     // 写真を出すなら作者とライセンスも出す（季節の札と同じ）
                     detail: nil, credit: cover.flatMap(Self.spotCredit),
                     backdrop: nil, backdropURL: cover?.photo?.url, inCarousel: inCarousel)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.spotSwipe")
        case .planEntry(let entry):
            // 日付のあるプランが無い日の旅行プランの札（2026-12-11 札 #875 の3）。行きたい場所があれば作る流れを日付の段から、
            // 無ければ観光スポットを払う画面（「行きたい」を押した場所から作れる）
            HomePlanEntryCard(entry: entry, inCarousel: inCarousel) {
                switch entry {
                case .create: showWishlistCreate = true
                case .explore: showSwipe = true
                case .existing(let plan, _): planTarget = plan.map { .plan($0.planId) } ?? .list
                case .loading: break
                }
            }
        case .theme:
            WeeklyThemeCard(photos: themePhotos, myPhotos: myPhotos, inCarousel: inCarousel)
        case .quiz(let quiz):
            NavigationLink {
                DailyQuizView(photos: themePhotos)
            } label: {
                card(eyebrow: L("今日の一問", "DAILY QUIZ"), eyebrowLabel: L("今日の一問", "Today's question"),
                     title: L("この写真はどこ？", "Where is this?"),
                     line: quizAnswered
                        ? L("答えました、明日また新しい写真", "Answered, a new photo tomorrow")
                        : L("4つの中から撮影地を当てる", "Guess the spot from four choices"),
                     // 写真を出すなら作者とライセンスも出す（季節の札と同じ）
                     detail: nil, credit: TopCardCredit(photo: quiz.photo),
                     backdrop: nil, backdropURL: quiz.photo.url, inCarousel: inCarousel)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 札1枚（今日のテーマの札と同じ地・角・余白）

    private func card(eyebrow: String, eyebrowLabel: String, title: String, line: String,
                      detail: String?, credit: TopCardCredit? = nil, backdrop: Photo?, backdropURL: URL? = nil,
                      ownShot: String? = nil,
                      trailingSymbol: String? = "chevron.right", detailTruncation: Text.TruncationMode = .middle,
                      reservesMenu: Bool = false, inCarousel: Bool) -> some View {
        // 札の面は探すの「今日の一問」の段と同じ部品（`TopCardFace`・2026-11-12 に切り出した）。
        // 旅行プランの札は右上の「⋯」の分を空ける（`reservesMenu`・1.1.84 のまとめで面に移した）
        TopCardFace(eyebrow: eyebrow, eyebrowLabel: eyebrowLabel, title: title, line: line, detail: detail,
                    credit: credit, backdrop: backdrop, backdropURL: backdropURL, ownShot: ownShot,
                    trailingSymbol: trailingSymbol,
                    detailTruncation: detailTruncation, reservesMenu: reservesMenu, inCarousel: inCarousel)
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = HomeTopCardView
        typealias D = ViewTypeDepth
        return [
            ("HomeTopCardView.body", V.Body.self),
            ("HomeTopCardView.cardsOpening", D.type { (v: V, c: [HomeTopCard.Choice]) in v.cardsOpening(c) }),
            ("HomeTopCardView.cardsLoading", D.type { (v: V, c: [HomeTopCard.Choice]) in v.cardsLoading(c) }),
            ("HomeTopCardView.cardsReturn", D.type { (v: V, c: [HomeTopCard.Choice]) in v.cardsReturn(c) }),
            ("HomeTopCardView.content", D.type { (v: V, c: [HomeTopCard.Choice]) in v.content(c) }),
            ("HomeTopCardView.carousel", D.type { (v: V, c: [HomeTopCard.Choice]) in v.carousel(c) }),
            ("HomeTopCardView.card", D.type { (v: V, c: HomeTopCard.Choice) in v.card(for: c, inCarousel: true) }),
            ("HomeTopCardView.onTripPostButton", D.type { (v: V, c: Bool) in v.onTripPostButton(inCarousel: c) }),
        ]
    }

    /// 出発の札を押すと、そのプランを直に開くか（出発の当日だけ・2026-11-16 判断・A2）。前の日までは一覧
    nonisolated static func opensPlan(daysUntil: Int) -> Bool { daysUntil == 0 }

    /// 旅の最中の札の2行目（「2日目　今日の日程」）。札を押すと日程が開く（2026-11-16 判断・A2。前は「写真を投稿する」）
    nonisolated static func onTripLine(dayNumber: Int) -> String {
        L("\(dayNumber)日目\u{2002}今日の日程", "Day \(dayNumber)\u{2002}Today's plan")
    }

    /// 旅の最中の札の右の「＋」（投稿の入口・2026-11-16 判断・A2・模型: 36 の丸・白 12% の地・当たり 44）。
    /// 札の右下に重ねる（右上は「⋯」の当たり 44）。丸の右端と下端は札の端から 12（札の右の余白とそろえる）
    private func onTripPostButton(inCarousel: Bool) -> some View {
        Button {
            MissionRouter.shared.post()
        } label: {
            Image(systemName: "plus")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.foreground)
                .frame(width: Self.postCircle, height: Self.postCircle)
                .background(Color.white.opacity(0.12), in: Circle())
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("写真を投稿する", "Post a photo"))
        .accessibilityIdentifier("home.onTrip.post")
        .viewTypeBoundary()
        .padding(.trailing, (inCarousel ? 0 : JPSpace.gutter) + JPSpace.xs)
        .padding(.bottom, JPSpace.xs)
    }

    /// 「＋」の丸（模型 A2 の 36）
    nonisolated static let postCircle: CGFloat = 36

    /// 旅行プランの札で、右上の「⋯」の当たり（44）に眉と題が潜らないよう空ける幅
    /// （当たり 44 から、札の右の余白 12・「›」の列・その間 8 で既に空いている分を除いた分）
    nonisolated static let menuReserve: CGFloat = 20

    /// 札の背（板の 116）。字を大きくする設定ではそれより伸びる
    nonisolated static let cardHeight: CGFloat = 116
    /// 札の字の行の上限（#417 ③: 題・一行・出典とも1行）
    nonisolated static let lineLimit = 1
    /// 札の左の写真の幅（板の 112）
    nonisolated static let photoWidth: CGFloat = 112

    /// スポットの札の小さい行のうち、**写真の無い札**の分（地域だけ）。写真があれば出典の行（`spotCredit`）を出し、
    /// こちらは使わない（`TopCardFace` は `credit` を先に見る）。どちらも無ければ出さない（空の行が並んでいた）
    private static func spotDetail(_ spot: OfficialSpot) -> String? {
        spot.photo == nil ? spot.regionLabel : nil
    }

    /// スポットの札の写真の出典（地域つき）。**2026-11-14 判断**: 前は「地域　写真: … / ライセンス」の1本の字を
    /// 真ん中で切っていて、ちょうど出典の頭（「写真: 作者」）が消えていた。いまは地域から削り、出典の頭を必ず残す
    /// （`TopCardCredit`・`TopCardFace.creditLine`）
    nonisolated static func spotCredit(_ spot: OfficialSpot) -> TopCardCredit? {
        spot.photo.map { TopCardCredit(spot: spot, photo: $0) }
    }

    /// 当日モードの小さい行（今日か明日の撮影スポットの光の時刻）。当たらなければ nil
    private func tripLight(_ plan: TripPlan) -> String? {
        guard let today = HomeTopCard.today(cardsNow, in: .current),
              let entry = TripLight.entry(plan: plan, today: today, spots: spots) else { return nil }
        return TripLight.line(entry)
    }

    // MARK: - 旅行プランの札の「⋯」（2026-11-12）

    private func menuItems(for plan: TripPlan) -> [HomeTripCardMenu.Item] {
        HomeTripCardMenu.items(for: HomeTripCardMenu.role(of: plan, me: auth.userId))
    }

    /// メニューで選んだ。出さない・削除・抜けるは聞かずにすぐ（元に戻すを6秒）。仲間全員から削除だけ確かめる
    private func choose(_ item: HomeTripCardMenu.Item, _ plan: TripPlan) {
        guard let userId = auth.userId else { return }
        switch item {
        case .hideFromHome:
            removal.hide(plan, title: plan.displayTitle, userId: userId)
        case .delete, .deleteForEveryone, .leave:
            if item.needsConfirm { confirmingEveryone = plan } else { remove(plan, item) }
        }
    }

    private func remove(_ plan: TripPlan, _ item: HomeTripCardMenu.Item) {
        guard let userId = auth.userId else { return }
        removal.remove(planId: plan.planId, title: plan.displayTitle, item: item, userId: userId, send: sendRemoval)
    }

    /// 送る口。**押した人と今の人が違えば送らない**（書き残しのまま・その人が戻ったら送る）
    private var sendRemoval: TripPlanRemovalQueue.Send {
        let trips = environment.trips
        let auth = self.auth
        return { job in
            guard auth.userId == job.userId else { throw TripPlanRemovalQueue.NotNow() }
            _ = try await trips.delete(planId: job.planId)
        }
    }

    private func resumeRemovals() {
        removal.resume(userId: auth.userId, send: sendRemoval)
    }

    /// 撮影地があれば撮影地、無ければ題。どちらも無ければ一言だけ
    private func yearAgoLine(_ photo: Photo) -> String {
        let place = LocationMatch.display(photo.location)
        if !place.isEmpty { return place }
        let title = photo.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? L("あの日の1枚", "A photo from that day") : title
    }

    // MARK: - 読み込み

    /// 撮影スポットの索引。**取れたら二度と取りに行かない**（画面が生きている間。前回の索引だった回は `takeFinishedSpots`）。
    /// 取れなかった回は空のまま（札が出ないだけ）
    private func loadSpots() async {
        guard spots.isEmpty else { return }
        let read = try? await environment.spots.readIndex()
        guard !Task.isCancelled else { return }
        spotsTried = true
        guard let read else { return }
        spots = read.rows
        heldSpots = HeldSpotIndex(read)
        spotsRevision &+= 1
        PerfRecorder.shared.mark("home.spots.loaded")
        scheduleSeasonReminder()
    }

    /// 前回の索引を受け取っていたら、ホームに戻った時に新しい索引へ替える（決まりは `HeldSpotIndex`）
    private func takeFinishedSpots() async {
        guard let latest = await heldSpots.onReturn(environment.spots), isShown,
              heldSpots.replace(with: latest) else { return }
        spots = latest.rows
        spotsRevision &+= 1
        scheduleSeasonReminder()
    }

    /// 札・段・当日の行に出る、まだ索引だけのスポット
    private func detailNeeds(_ choices: [HomeTopCard.Choice]) -> [OfficialSpot] {
        // 時間を測る（UI テストのときだけ・札 #594 の下調べ）
        PerfTimeline.shared.measure("home.topCard.detailNeeds") {
            memo.detailNeeds(shelfMemoKey(choices)) { computeDetailNeeds(choices) }
        }
    }

    private func computeDetailNeeds(_ choices: [HomeTopCard.Choice]) -> [OfficialSpot] {
        guard !spots.isEmpty else { return [] }
        return SpotDetailNeeds.home(choices: choices, shelf: visibleShelf(choices), spots: spots)
    }

    /// 出すスポットの詳細を重ねる（`OfficialSpotService.withDetails`）。取れなければ索引のまま（写真・文が出ないだけ）
    private func loadDetails(_ choices: [HomeTopCard.Choice]) async {
        let needs = detailNeeds(choices)
        guard !needs.isEmpty else { return }
        let merged = await environment.spots.withDetails(spots, for: needs)
        guard !Task.isCancelled else { return }
        spots = merged
        spotsRevision &+= 1
        PerfRecorder.shared.mark("home.details.merged")
    }

    /// 前面が確定したときだけ、一冊の印・行きたい・取り直した札を入れる
    /// 画面に出た（ホームに戻った・送って戻った）
    private func cameIntoView() {
        switch front.appear() {
        case .first:
            landHomeCards()
        case .returning:
            // スワイプ途中で一冊の印や行きたいを読むと、開いている画面が閉じる
            frontSettle?.cancel()
            frontSettle = Task {
                try? await Task.sleep(nanoseconds: FrontConfirm.settleNanoseconds)
                guard !Task.isCancelled, front.confirm() else { return }
                landHomeCards()
            }
        }
    }

    /// 画面から出た（上に別の画面を積んだ・送って流れ出た）
    private func wentOutOfView() {
        frontSettle?.cancel()
        frontSettle = nil
        front.disappear()
        isShown = false
    }

    private func landHomeCards() {
        openedBooks = opened.ids(for: auth.userId)
        wishedKeys = wishlist.spotIds
        removal.loadHidden(userId: auth.userId, today: cardsDay)
        resumeRemovals()
        isShown = true
        applyPendingQuiz()
        applyPendingPlans()
        scheduleSeasonReminder()
        Task { await takeFinishedSpots() }
        if reloadPlansOnReturn {
            reloadPlansOnReturn = false
            returnReloads &+= 1
        }
    }

    /// 見頃のお知らせ（次の季節の始まりに1件だけ・端末の中だけ・`SeasonReminder`）を入れ替える。
    /// 索引が取れたとき・ホームに戻ったとき（「行きたい」を変えたかもしれない）に呼ぶ。
    /// 索引が取れていない間は触らない（空の索引で前の予約を消さない）
    private func scheduleSeasonReminder() {
        guard !spots.isEmpty else { return }
        let plan = SeasonReminder.plan(now: Date(), spots: spots, wishlist: wishlist.spotIds, calendar: SeasonReminder.calendar)
        let allowed = auth.userId != nil && push.isEnabled && push.isAuthorized
        Task { await SeasonReminderScheduler.shared.reschedule(plan, allowed: allowed) }
    }

    /// 今日の一問。**取れなかった日は札を出さない**（404・圏外とも）。静的な JSON なので
    /// Lambda の同時実行には乗らない
    private func loadQuiz() async {
        let date = DailyQuiz.today()
        if quiz?.date == date {
            // 一問は日本時間で替わる。**早抜けでも札と段の日は確かめる**（日本の外では端末の 0 時が別）
            if isShown { advanceDay() }
            quizSettled = true
            return
        }
        let result = try? await environment.quiz.fetch(date: date)
        // 止められた回は決着にしない（次の `.task` が取り直す）
        guard !Task.isCancelled else { return }
        if case .ready(let fetched)? = result {
            pendingQuiz = fetched
        }
        pendingQuizSettled = true
        // 見えていればその場で整える（取れなければ昨日の札を下げる）。**見えていない＝札から開いた
        // 画面が前に出ている間は触らない**——今日の一問の札・答えと同じスポットの季節の札が
        // 消えると、押した元のリンクが消えて開いている画面が閉じる
        if isShown { applyPendingQuiz() }
    }

    /// 札と段の日（`cardsNow` の端末の暦の日）。変わったら今日の一問と 0 時の待ちを掛け直す
    private var cardsDay: String { TripPlanText.ymd(pickedIn: .current, cardsNow) }

    /// 札と段の「今日」を今へ進める（**ホームが見えているときだけ呼ぶ**）。日が替わって今日の一問がまだ
    /// 昨日のものなら、一問が決着するまで段を下げる（`quizSettled`・昨日の選択肢で除いた段を一瞬出さない）
    private func advanceDay() {
        let now = Date()
        guard HomeDailySpots.shouldAdvance(shown: cardsNow, now: now, in: .current) else { return }
        cardsNow = now
        if let current = quiz, current.date != DailyQuiz.today(now) { quizSettled = false }
    }

    /// ホームのまま日をまたぐのを待つ。次の 0 時（端末の暦）か最大15分ごとに起き、**壁時計で日を確かめ直す**
    /// （`HomeDailySpots.secondsUntilRecheck`）——端末が眠っている間は待ちが進まない見込みで、時計や時刻帯が
    /// 変わることもある。日が変わっていてホームが見えていれば進める（`cardsDay` が変わり、この待ちは掛け直される）。
    /// 見えていなければ待ち続ける（戻ったときの `landHomeCards` が進める）。止められたら抜ける
    private func waitForNextDay() async {
        while !Task.isCancelled {
            let seconds = HomeDailySpots.secondsUntilRecheck(now: Date(), in: .current)
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            if isShown, HomeDailySpots.shouldAdvance(shown: cardsNow, now: Date(), in: .current) {
                advanceDay()
                return
            }
        }
    }

    /// 今日の一問の札を整える（ホームが見えているときだけ呼ぶ）: 取り直したものがあれば差し替え、
    /// **昨日の札は下げる**（0時をまたいだ・取り直しに失敗した）。答えたかも読み直す。
    /// 先に札と段の日を今日へ進める（`advanceDay`）
    private func applyPendingQuiz() {
        advanceDay()
        if let pendingQuiz {
            quiz = pendingQuiz
            self.pendingQuiz = nil
        } else if let current = quiz, current.date != DailyQuiz.today() {
            quiz = nil
        }
        quizAnswered = quiz.map { QuizAnswers().chosen(for: $0) != nil } ?? false
        if pendingQuizSettled {
            quizSettled = true
            pendingQuizSettled = false
        }
    }

    private func load() async {
        let userId = auth.userId
        // 🔴 **人が替わったら、まず前の人のプランを捨てる**（取れなかった回に残さない）
        if plansOwner != userId {
            plans = []
            plansOwner = nil
            pendingPlans = nil
            loadedKey = nil
            plansFailed = false
            plansShownOwner = nil
        }
        guard userId != nil else { return }
        let key = "\(userId ?? "-")#\(reloadToken)#\(returnReloads)"
        guard loadedKey != key else { return }
        // ⚠️ `if let x = try? await …` は構文検査（tree-sitter）が読めない。2文に割る
        let fetched = try? await environment.trips.list()
        // **画面を離れて止められた・待っている間に人が替わった回は書かない**
        guard !Task.isCancelled, auth.userId == userId else { return }
        guard let fetched else {
            // 一度も読めていなければ、先頭の旅行プランの札を出さない（骨組みのまま残さない）
            if plansOwner != userId { plansFailed = true }
            return
        }
        plansFailed = false
        pendingPlans = fetched
        plansOwner = userId
        loadedKey = key
        // 見えていればその場で差し替える。**札から開いた画面が前に出ている間は触らない**
        // （`loadQuiz` と同じ）——戻ったとき（`onAppear`）に移す
        if isShown { applyPendingPlans() }
    }

    /// 取り直した旅行プランを札に移す（ホームが見えているときだけ呼ぶ）
    private func applyPendingPlans() {
        if let pendingPlans {
            plans = pendingPlans
            self.pendingPlans = nil
            plansShownOwner = plansOwner
        }
    }
}

// MARK: - 旅行プランの札の「⋯」と長押し（2026-11-12）

extension View {
    /// 旅行プランの札に、右上の「⋯」（当たり 44・黒い札の上なので「›」と同じ text-2 の字）と、同じ中身の長押しのメニュー
    /// （系統のコンテキストメニュー）を付ける。「⋯」は札のリンクの**外**に重ねる（リンクの中にボタンを入れると、押した所で
    /// どちらが動くかが決まらない）。1枚の日の札は左右に 16 の余白を持つので、その分だけ内へ寄せる
    func tripCardMenu(_ items: [HomeTripCardMenu.Item], label: String, inCarousel: Bool,
                      choose: @escaping (HomeTripCardMenu.Item) -> Void) -> some View {
        self
            .contextMenu { TripCardMenuItems(items: items, choose: choose) }
            .overlay(alignment: .topTrailing) {
                Menu {
                    TripCardMenuItems(items: items, choose: choose)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.text2)
                        // 字の右端を下の「›」の右端（札の右の余白 12）にそろえ、当たりは札の右上の 44 角
                        .padding(.trailing, JPSpace.s)
                        .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(label)
                .accessibilityIdentifier("home.tripMenu")
                .viewTypeBoundary()
                .padding(.trailing, inCarousel ? 0 : JPSpace.gutter)
            }
    }
}

/// 「⋯」と長押しで同じ中身（`HomeTripCardMenu.items`）
private struct TripCardMenuItems: View {
    let items: [HomeTripCardMenu.Item]
    let choose: (HomeTripCardMenu.Item) -> Void

    var body: some View {
        ForEach(items, id: \.self) { item in
            Button(role: item.isDestructive ? .destructive : nil) {
                choose(item)
            } label: {
                Label(item.title, systemImage: item.systemImage)
            }
            .accessibilityIdentifier(item.identifier)
        }
    }
}

/// 先頭の旅行プランの札から開く先（そのプランか一覧）
enum HomePlanTarget: Hashable, Identifiable {
    case plan(String)
    case list

    var id: String {
        switch self {
        case .plan(let planId): return "plan:\(planId)"
        case .list: return "list"
        }
    }
}
