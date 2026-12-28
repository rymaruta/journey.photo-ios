import SwiftUI
// Linux では URLSession が別モジュールに居る（次の写真の先読み・iOS では何も起きない）
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// ストーリーを全画面で見る。
///
/// **同じ投稿者の兄弟をまとめて受ける**（`StoryPlayback.siblings`）。
/// 上の進行バーは1本ごとの区切りで、写真は投稿者が選んだ秒数で自動送り、
/// 動画は鳴り終わりで次へ。決まりは `StoryPlayback` にあり、ここは描くだけ。
///
/// **止まる条件**は `StoryPlayback.isFrozen`——長押し・メニュー・シート・
/// 返信欄の焦点・送信中・絵がまだ出ていない、のどれか。
struct StoryViewerView: View {

    /// 同じ投稿者のストーリー（古い順）
    let stories: [Story]
    /// 見ている人。投稿者と同じなら本人の画面
    let viewerId: String?

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var hidden: ModerationStore
    @ToastSender private var toasts
    /// アプリの状態（前面・通知センターを出した・ホームへ戻った）
    @Environment(\.scenePhase) private var scenePhase
    /// 前面に居るか。**`scenePhase` を直に読まず、ここへ写してから読む。**
    ///
    /// 時計（`runClock`）は1本ごとに一度だけ始まり、始めた瞬間の画面の
    /// 写しを持ち続ける。`@State` は入れ物を指しているので写しからでも
    /// 今の値が見えるが、`@Environment` は値を写しの中に持つので、
    /// 始めた瞬間の値のまま固まる——通知センターを出している間に次の1本へ
    /// 送られると、前面へ戻っても「止まっている」を見続け、その1本が
    /// 進まなくなる（2026-09-26 のレビューで見つかった）
    @State private var isForeground = true
    @Environment(\.dismiss) private var dismiss
    /// 読み上げ（VoiceOver）が動いているか。**`isForeground` と同じ理由で `@State` へ写して読む**
    /// （時計の写しの中で固まらないように）。動いている間はひとりでに次へ送らない
    /// （`StoryPlayback.autoAdvances`）
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnv
    /// 「動きを減らす」。入っていたら ♡ を弾ませない（`popHeart`）
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var voiceOverOn = false
    /// メニューの行の絵の幅。**文字の大きさに付いてくる**（固定の 22 だと大きい文字で
    /// 絵が枠からはみ出し、行の字とずれた）
    @ScaledMetric(relativeTo: .body) private var menuIconWidth: CGFloat = 22

    @State private var index: Int
    /// 通報して落とした・自分で消した1本。**兄弟の並びから消す**（左タップで戻れないように）
    @State private var dropped: Set<String> = []

    // 進行
    /// 写真の時計（`StoryPlayback.Clock`）。**書き換わるのは動く／止まるの切り替えと、
    /// 1本を頭から始めたときだけ**——バーは `TimelineView` が描画ごとに読む
    @State private var clock = StoryPlayback.Clock()
    @State private var pressing = false
    /// 0.35秒押し続けた（`pressing` は触れた瞬間に立つので、見た目はこちらで決める）
    @State private var longHeld = false
    @State private var paused = false
    /// 止めている間に終わった1本（解けたら進める）
    @State private var pendingEnd: String?
    /// 終わりの知らせを受け取った1本（同じ1本の2回目を捨てる。移ったら空にする）
    @State private var endedIds: Set<String> = []
    /// 通報している1本。**押した時点で控える**——シートの `onDismiss` は閉じる動きの
    /// 後に走り、その間に次の1本へ進んでいると、描き直された閉包の `story` は
    /// 次の1本になっている（通報した1本が並びから落ちなかった）
    @State private var reportingStory: Story?
    /// 音を消しているか。**覚えた設定から始める**（`StoryAudioPreference`）
    @State private var muted = StoryAudioPreference().muted
    /// ♡ の長押しで出す反応の並び（6つ）
    @State private var showReactions = false
    /// この画面が鳴らした曲の回（`MusicPreviewPlayer.session`）。鳴らしていなければ nil
    @State private var songSession: Int?
    /// この画面の札（`MusicPreviewPlayer.beginStoryViewing`）。作り直すと新しくなる
    @State private var viewingToken = UUID()
    @State private var captionHidden = false
    /// 左を押して頭から見直した回数（動画を 0 へ戻す合図・`StoryMedia.restartToken`）
    @State private var restartCount = 0
    /// いまの1本の写真が敷かれた大きさ（データで置いた文字の置き場所を決める）。移ったら nil
    @State private var mediaImageSize: CGSize?
    /// 票を入れたあとの票の状態（1本ごと）。**一覧を読み直すまでの間、入れた票を見せる**
    @State private var voteStates: [String: StoryVoteState] = [:]
    /// 票を送っている最中（二度押しを止める）
    @State private var voting = false
    /// 絵が出た（動画は出どころが無いので最初から true）
    @State private var mediaReady: Bool
    /// 読めなかった写真の読み直しのボタンを出している（`StoryPlayback.mediaSettled`）
    @State private var offersMediaRetry = false
    /// いまの1本で押して読み直した回数（上限は `RemoteImageRetry.manualLimit`）。移ったら 0
    @State private var mediaRetries = 0
    /// 写真を作り直した回数（`StoryMedia` の `.id` に混ぜる——替えるともう一度読む）
    @State private var mediaReloads = 0

    // メニューと確認
    @State private var showMenu = false
    @State private var showReport = false
    @State private var showBlockConfirm = false
    /// 見出しの名前を押して開く投稿者のページ
    @State private var showAuthor = false
    /// 動画の位置（進行バー）。**いまの1本の id と一緒に持つ**（前の1本の知らせを当てない）
    @State private var videoProgress: (storyId: String, progress: StoryPlayback.VideoProgress)?
    /// 撮影地から開いた撮影スポットのガイド（`StorySpotLink`）
    @State private var guideSpot: OfficialSpot?
    /// 「写真を見る」で開いた紹介の写真（札 #541 の ①）。**見ている間は止める**（`frozen` の sheetOpen）
    @State private var sharedPhoto: Photo?
    /// 開く写真（「写真を見る」「写真にしました」）を探している最中。**その間も止める**（`frozen`）
    @State private var photoOpening = StoryPlayback.PhotoOpening()
    /// 自分で読んだ撮影スポットの索引（外から渡されないとき）。**取れなかった回は空**＝つながないだけ
    @State private var loadedSpots: [OfficialSpot] = []
    /// いま見ている1本の撮影地から結んだスポット（`StorySpotLink`）。**1本ごとに一度だけ解く**
    /// ——描き直しのたびに全件を当て直すと、1回 数十ms かかっていた（Linux のデバッグ実測）
    @State private var spotLink: (storyId: String, spot: OfficialSpot?)?
    /// 自分のストーリーを消す前の確認（板「25f 削除の確認」）。
    /// **以前は確認なしで即座に消えていた**
    @State private var showDeleteConfirm = false
    /// この画面で写真にした1本（ストーリーの id → 写真の id）。一覧の `keptAs` より新しい
    @State private var keptIds: [String: String] = [:]
    /// 「写真にしました ›」で開いた写真（下書きなので編集の画面で開く・2026-11-11）
    @State private var openedKeptPhoto: Photo?
    /// 開いた写真の画面を「投稿として残す」の形（公開を選んだ状態・`EditPhotoView` の `posting`）で出すか。
    /// 「投稿として残す」のボタンから開いた回だけ立てる（「写真にしました ›」からは今までどおりの編集）
    @State private var keptPhotoPosting = false
    /// 写真にした1本を消す確認に出す、写真のいいね・コメントの数（読めなければ nil）
    @State private var keptCounts: (likes: Int?, comments: Int?)?

    // 返信と反応
    @State private var reply = ""
    @FocusState private var replyFocused: Bool
    @State private var message: String?
    /// 返信が写る会話の門（承認前の残り・URL。札 #505・2026-11-10・`DMReplyGate`）。返信欄に入ったときに読む
    @State private var dmGate: DMReplyGate?
    /// 返信を断った訳（URL・3通を使い切った）。欄の上に出す（入力は消さない・板の案 D）
    @State private var replyRefusal: String?
    /// 返信を送れなかった（圏外・サーバーの失敗）。**欄のすぐ上に危険の色で出し、「もう一度送る」を置く**
    /// （板 DesignSystem 06「起きた所のすぐ上に、危険の色で。トーストにしない」・2026-11-30）。打った文は欄に残す
    @State private var replyFailure: StoryPlayback.ReplyFailure?
    /// 送った直後の「送りました ›メッセージを見る」の会話（板の案 C・4秒）
    @State private var sentConversation: String?
    /// 「メッセージを見る」で開いた会話（シート）
    @State private var openedConversation: DMSheetTarget?
    @State private var viewers: [StoryViewer] = []
    @State private var showInsights = false
    @State private var replies: [StoryReply] = []
    /// 返信を読み終えた（**「まだ」と「0件」を分ける**——同じ空の配列で
    /// 見分けていたので、読み込み中に反応込みの数を出して後で減っていた）
    @State private var repliesLoaded = false
    /// 見た人を読めたか。nil＝読み込み中、false＝読めなかった
    @State private var viewersLoaded: Bool?
    @State private var showReplies = false
    /// 返信を読めなかった。**空の一覧と区別する**（数は出ているのに
    /// 何も無い画面は「消えた」に見える）
    @State private var repliesFailed = false
    /// 返信を読み直している最中（「もう一度」を止める・重ねて走らせない）
    @State private var repliesReloading = false
    /// 読めていた返信の読み直しに失敗した（一覧はそのまま、短く知らせる）
    @State private var repliesNotice: String?
    /// 送っている最中。**二度押しで2件送らない**。自動送りも止める
    @State private var isSending = false
    /// 送った反応（`StoryPlayback.SentReactions`）。**同じ1本に二度送らない**。
    /// 人から人への並びでは `StoryReelView` が覚えて渡す（人を回して戻っても忘れない）
    @State private var sentReactions: StoryPlayback.SentReactions
    /// ♡ を押した回数（弾む動きと振動の合図・`sendReaction`）
    @State private var heartPops = 0

    /// 見終えた1本を知らせる。**送るたびに呼ぶ**——次へ送ったぶんも
    /// 既読にしないと、閉じたときに輪が点いたまま残る
    let onSeen: ((String) -> Void)?
    /// 消し終えた1本を知らせる。**消している間に払って閉じても**、一覧から外せるように
    /// （閉じたときの読み直しが削除より先に走ると、消した1本が輪に戻っていた）
    let onDeleted: ((String) -> Void)?
    /// 「写真も一緒に消す」で写真まで消えた（写真の id）。写真の詳細から開いた回は、詳細も閉じる
    let onPhotoDeleted: ((String) -> Void)?

    /// ハイライトとして見ている（板 38）。**期限の切れたストーリーの並び**なので、
    /// 返信欄・見た人・削除を出さない（返信はサーバーが期限切れを断り、
    /// 削除はハイライトではなくストーリーそのものを消してしまう）
    struct HighlightContext {
        let title: String
        let coverURL: URL?
        let count: Int
        /// 自分のハイライトなら「編集」
        let onEdit: (() -> Void)?
    }
    let highlight: HighlightContext?
    /// 外の画面が止めている（ハイライトの編集シートなど）。**時計は直に読まない**（`isHeld`）
    let holds: Bool
    /// `holds` の写し。**`isForeground` と同じ理由で `@State` に写してから読む**——
    /// `holds` はただの `let` なので、時計（`runClock`）が持つ画面の写しの中では
    /// 始めた瞬間の `false` のまま固まる。編集シートを開いても時計が進み、最後の1本
    /// なら画面ごと戻されていた（`HighlightPlayerView` の「止める」が効いていなかった）
    @State private var isHeld: Bool

    /// 束の最後まで見た。**あれば閉じずにこれを呼ぶ**（人から人への並び・`StoryReelView`
    /// が次の人へ回す）。無ければ今までどおり閉じる
    let onGroupEnd: (() -> Void)?
    /// 束の先頭で、始まってすぐ左を押した。**あれば前の人へ**（無ければ頭から）
    let onGroupBack: (() -> Void)?
    /// 払う動き（横・下）を外の画面が受け持つ（`StoryReelView` が指に付けて回す・縮める）。
    /// true のときこの画面の払いは何もしない——両方が動くと1回の払いで2つ進む
    let swipesHandledOutside: Bool
    /// 並びから落とした1本（通報・削除）を外へ知らせる。**人を行き来して閲覧画面が
    /// 作り直されても、落とした1本を戻さない**ため（`StoryReelView` が覚える）
    let onDropped: ((String) -> Void)?
    /// いま払ってはいけない（返信欄に入力中・メニューや確認が開いている・送信中）を
    /// 外へ知らせる。**外の払い（`StoryReelView`）が見る**——返信の一言の候補を横に
    /// 流しただけで次の人へ回り、書きかけが消えていた
    let onSwipeLockChange: ((Bool) -> Void)?
    /// 返信欄に入力中かを外へ知らせる。**外の払い（`StoryReelView`）は入力中の払いで
    /// 閉じない・回らない**（この画面がキーボードを閉じるだけ）
    let onTypingChange: ((Bool) -> Void)?
    /// 撮影スポットの索引。**人から人への並び（`StoryReelView`）が一度だけ読んで渡す**——
    /// 人ごとに閲覧画面を作り直すので、ここで読むと人が替わるたびに読み直していた。
    /// nil なら自分で読む（ハイライトなど）
    let providedSpots: [OfficialSpot]?
    /// 票を入れた1本を外へ知らせる。**人を行き来して閲覧画面が作り直されても
    /// 入れた票を消さない**ため（`StoryReelView` が覚えて `voteStates` で戻す）
    let onVoted: ((String, StoryVoteState) -> Void)?
    /// 反応を送れた1本を外へ知らせる（ストーリー id・絵文字）。`onVoted` と同じく、
    /// **人を行き来して閲覧画面が作り直されても送った印を消さない**ため（`StoryReelView` が `sentReactions` で戻す）
    let onReacted: ((String, String) -> Void)?
    /// 先に塗った反応を送れなかった（ストーリー id・絵文字）。**並びの印も外す**（`onReacted` は
    /// 2026-10-22 から返事を待たずに呼ぶ）
    let onReactionFailed: ((String, String) -> Void)?
    /// 外（並び）が覚えている反応。**変わったら写し直す**——返事を待つ間に人を回して戻ると、作り直した
    /// 閲覧画面は塗った写しを持ち、あとで届いた失敗（並びの `rollback`）を知らずに塗ったままだった
    let providedReactions: StoryPlayback.SentReactions

    init(stories: [Story], startIndex: Int, viewerId: String?,
         highlight: HighlightContext? = nil,
         holds: Bool = false,
         onGroupEnd: (() -> Void)? = nil,
         onGroupBack: (() -> Void)? = nil,
         swipesHandledOutside: Bool = false,
         onDropped: ((String) -> Void)? = nil,
         onSwipeLockChange: ((Bool) -> Void)? = nil,
         onTypingChange: ((Bool) -> Void)? = nil,
         spotIndex: [OfficialSpot]? = nil,
         voteStates: [String: StoryVoteState] = [:],
         onVoted: ((String, StoryVoteState) -> Void)? = nil,
         sentReactions: StoryPlayback.SentReactions = StoryPlayback.SentReactions(),
         onReacted: ((String, String) -> Void)? = nil,
         onReactionFailed: ((String, String) -> Void)? = nil,
         onSeen: ((String) -> Void)? = nil,
         onDeleted: ((String) -> Void)? = nil,
         onPhotoDeleted: ((String) -> Void)? = nil) {
        self.onGroupEnd = onGroupEnd
        self.onGroupBack = onGroupBack
        self.swipesHandledOutside = swipesHandledOutside
        self.onDropped = onDropped
        self.onSwipeLockChange = onSwipeLockChange
        self.onTypingChange = onTypingChange
        self.providedSpots = spotIndex
        self.onVoted = onVoted
        _voteStates = State(initialValue: voteStates)
        self.onReacted = onReacted
        self.onReactionFailed = onReactionFailed
        _sentReactions = State(initialValue: sentReactions)
        self.providedReactions = sentReactions
        self.stories = stories
        self.onDeleted = onDeleted
        self.onPhotoDeleted = onPhotoDeleted
        self.viewerId = viewerId
        self.highlight = highlight
        self.holds = holds
        _isHeld = State(initialValue: holds)
        self.onSeen = onSeen
        let start = stories.indices.contains(startIndex) ? startIndex : 0
        _index = State(initialValue: start)
        // 開いた1本に書きかけがあれば欄に戻す（人を回して戻ってきた・並びを閉じてまた開いた）
        _reply = State(initialValue: Self.openingReply(stories: stories, start: start))
        _mediaReady = State(initialValue: stories.indices.contains(start) ? stories[start].isVideo : false)
    }

    /// 通報で落としたぶんを除いた並び
    private var visible: [Story] { stories.filter { !dropped.contains($0.id) } }

    private var current: Story? {
        visible.indices.contains(index) ? visible[index] : nil
    }

    private func isMine(_ story: Story) -> Bool {
        viewerId != nil && story.userId == viewerId
    }

    private var frozen: Bool {
        StoryPlayback.isFrozen(
            pressing: pressing,
            paused: paused,
            menuOpen: showMenu,
            sheetOpen: showReplies || showInsights || showReport || showBlockConfirm
                || showAuthor || showDeleteConfirm || guideSpot != nil || showReactions || isHeld
                || openedConversation != nil || sharedPhoto != nil || openedKeptPhoto != nil,
            replyFocused: replyFocused,
            isSending: isSending,
            mediaReady: mediaReady,
            // 前面に居ない間は止める（動画も止まり、戻ると続きから）
            inBackground: !isForeground,
            // 送っていない返信が欄に残っている間も止める（2026-11-30・札を出す）
            draftHeld: draftHeld,
            // 開く写真を探している間も止める（次の1本へ進むと、押したのに何も開かない）
            findingPhoto: photoOpening.isFinding(on: current?.id)
        )
    }

    /// 送っていない返信が欄に残っていて、キーボードは閉じている（`StoryPlayback.draftHolds`）
    private var draftHeld: Bool {
        StoryPlayback.draftHolds(reply: reply, replyFocused: replyFocused, isSending: isSending)
    }

    /// 撮影スポットの索引（渡されたもの、無ければ自分で読んだもの）
    private var spots: [OfficialSpot] { providedSpots ?? loadedSpots }

    /// 払ってはいけない間（`onSwipeLockChange`）。長押し・絵の読み込みは含めない
    /// （止まっていても払って次へは行ける）
    private var swipeLocked: Bool {
        replyFocused || isSending || showMenu || showReplies || showInsights || showReport
            || showBlockConfirm || showAuthor || showDeleteConfirm || guideSpot != nil || showReactions
            || openedConversation != nil || sharedPhoto != nil || photoOpening.isFinding(on: current?.id)
    }

    /// 上に重ねた画面の中でこの人をブロックしたら、閲覧画面を離れる（「…」からのブロックと同じ後始末）。
    /// 離れないとブロックした人のストーリーが流れ続ける
    private func leaveIfBlocked(_ story: Story) {
        if StoryPlayback.leavesAfterSheet(ownerId: story.userId, blocked: hidden.blockedUserIds) { leaveGroup() }
    }

    /// この人の束をもう見せられない（最後の1本を消した・通報した・ブロックした）。
    /// **並びの中なら次の人へ**、そうでなければ閉じる
    private func leaveGroup() {
        if let onGroupEnd { onGroupEnd() } else { dismiss() }
    }

    /// 画面の土台と前半の修飾子（札 #596: `body` の修飾子の鎖を途中で切るために分けた・`storyTypeBoundary`）
    private var viewerBase: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let story = current {
                content(for: story)
            }
        }
        // UI テストのときだけ（`PreviewSession.feedProbe`）: いま出しているストーリーを見えない要素に出す
        // （2026-11-14 Mac の回 1246・`testCapturesSharedPhotoStory` で「写真を見る」が出なかった件。どの人の何本目を
        // 出していたかを、推定でなく値で見るため）。ふだんは何も足さない
        .overlay(alignment: .bottomLeading) {
            if PreviewSession.feedProbe {
                Text(".")
                    .font(.caption2)
                    .foregroundStyle(Color.clear)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("story.viewer.probe")
                    .accessibilityValue("story=\(current?.id ?? "-") index=\(index)/\(visible.count)"
                        + " user=\(current?.userId ?? "-") shared=\(current?.sharedPhotoId ?? "-")"
                        + " ids=\(visible.map(\.id).joined(separator: ","))"
                        // 札 #596（2026-11-14）: 2本載せたあとに落ちる件。束の数・同じ id の重なり・アプリのメモリを値で見る
                        + " count=\(stories.count) dupIds=\(stories.count - Set(stories.map(\.id)).count)"
                        + " mem=\((PerfTimeline.physFootprint() ?? 0) / 1_048_576)MB")
            }
        }
        // 曲（板の「♪」）。**鳴らしていなかった**——曲名を文字で出すだけだった
        .onAppear {
            // 前に居るまま終わったときの足跡（札 #596）。閲覧画面を開いた（束の数と開く位置）
            ExitTrail.mark("story.viewer.open n=\(stories.count) i=\(index)")
            // 開いている間は場を返さない（動画の音を切らない）。返すのは閉じたとき
            MusicPreviewPlayer.shared.beginStoryViewing(viewingToken)
            // **ほかで鳴っている曲は止める**（Web の `stopGlobalMusic`）。止めないと
            // 動画の音と重なり、「音を消す」がその曲を消音していた
            if MusicPreviewPlayer.shared.playingURL != nil {
                MusicPreviewPlayer.shared.stop(releaseSession: false)
            }
            syncSong(restart: true)
        }
        .onChange(of: current?.id) { _, _ in syncSong(restart: true) }
        .onAppear { voiceOverOn = voiceOverEnv }
        .onChange(of: voiceOverEnv) { _, now in voiceOverOn = now }
        // 読み上げを切ったら、読み上げ中に控えた動画の終わりで進む
        .onChange(of: voiceOverOn) { _, _ in settlePendingEnd() }
        // 読み上げの「閉じる」（2本指で Z を描く）
        .accessibilityAction(.escape) { dismiss() }
    }

    var body: some View {
        // 型の境目（札 #596・`storyTypeBoundary`）。前半は `viewerBase`
        viewerBase.storyTypeBoundary()
        .onChange(of: frozen) { _, isFrozen in
            // **止まった瞬間にバーも止める。** 時計の見回り（`runClock`）を待つと、長押しから
            // 最大 `clockStep` だけバーが進み続けて見える
            syncClock(frozen: isFrozen)
            syncSong(restart: false)
            settlePendingEnd()
        }
        // 知らせが消えたら（`DMActionToast.duration` で消える）、待たせていた1本を進める
        .onChange(of: message) { _, _ in settlePendingEnd() }
        .onChange(of: holds) { _, now in isHeld = now }
        .onChange(of: providedReactions) { _, now in sentReactions = now }
        // 閲覧画面の中から開くページ（名前・見た人・返信から）では顔の輪を出さない（`StoryAvatar`）
        .environment(\.insideStoryViewer, true)
        // 反応を押した手応え（iOS 17 の `sensoryFeedback`）と ♡ の弾み（`sendReaction` が `heartPops` を進める）。
        // **画面の側に付ける**——返信欄の絵文字の列から送ったときは ♡ が送信の丸に替わっていて見えない
        .sensoryFeedback(.impact(weight: .light), trigger: heartPops)
        .onChange(of: heartPops) { _, _ in popHeart() }
        // 返信欄・メニュー・シート・確認を開いたら反応の並びを閉じる（♡ が隠れたまま並びだけ
        // 残り、止まったまま進まなかった）
        .onChange(of: StoryPlayback.closesReactionPicker(
            replyFocused: replyFocused, menuOpen: showMenu,
            sheetOpen: showReplies || showInsights || showReport || showBlockConfirm
                || showAuthor || showDeleteConfirm || guideSpot != nil)) { _, close in
            if close { showReactions = false }
        }
        .onChange(of: muted) { _, now in
            if ownsSong { MusicPreviewPlayer.shared.setMuted(now) }
            // 次の1本・次に開いたときも同じにする
            StoryAudioPreference().muted = now
        }
        // 閉じたら止める（閉じたあとも鳴り続けないように）。場は最後の閲覧画面が
        // 閉じたときに返す（返さないと他のアプリの音楽が戻らない）
        .onDisappear {
            ExitTrail.mark("story.viewer.close")
            stopSong()
            MusicPreviewPlayer.shared.endStoryViewing(viewingToken)
            // 先読みした動画の再生器を持ち越さない（閉じたあとも読み続けない）
            StoryVideoPreloader.shared.clear()
        }
    }

    // MARK: - 曲

    /// 表示中の1本に合わせて曲を鳴らす・止める。
    ///
    /// - 別の1本に移った・頭から見直した（`restart`）→ 頭から
    /// - 止めている間（長押し・一時停止・メニュー・シート・背面）→ 一時停止、解けたら続きから
    /// - 曲の無い1本 → 止める
    private func syncSong(restart: Bool) {
        let player = MusicPreviewPlayer.shared
        guard let story = current, let url = StoryPlayback.songURL(for: story) else {
            // 曲の無い1本では止めるが、場は返さない（その1本の動画の音を切らない）
            stopSong()
            return
        }
        if restart || songSession == nil {
            // `song` は渡さない——ストーリーの曲は画面の下の再生バーに出す曲ではない
            // Web で選んだ「好きな部分」から鳴らす（繰り返しもそこから）
            songSession = player.play(url, song: nil, loops: true, from: StoryPlayback.songStart(for: story))
        }
        // 自分の曲でなくなっていたら（ほかの画面が鳴らした）触らない
        guard ownsSong else { return }
        player.setMuted(muted)
        if frozen { player.pause() } else { player.resume() }
    }

    /// いま鳴っているのがこの画面の鳴らした曲か
    private var ownsSong: Bool {
        songSession != nil && songSession == MusicPreviewPlayer.shared.session
            && MusicPreviewPlayer.shared.playingURL != nil
    }

    /// **自分が鳴らした曲だけ止める。** 見分けは URL ではなく鳴らした回の番号
    /// ——通報で並びから外れた1本の曲も止まり、同じ曲を別の画面が鳴らし直しても
    /// そちらは止めない
    private func stopSong() {
        defer { songSession = nil }
        guard ownsSong else { return }
        // 場は返さない（閉じたときに `endStoryViewing` が返す）
        MusicPreviewPlayer.shared.stop(releaseSession: false)
    }

    /// **写真の上の飾り（見出し・足元・ひとこと・知らせ）の文字の大きさの上限。**
    /// 文字は Dynamic Type に付いてくる（2026-10-02 まで `.system(size:)` の固定だった）が、
    /// 写真の上は広さが決まっているので、ここで止める。写真に焼き込む文字
    /// （`StoryTextLayer`）は見る人と同じ位置に出すため固定のまま。
    ///
    /// 2026-11-14 判断（人間工学の点検「追加の点検 4」）: 上限を残すのは**写真の上に重なる字**と、写真の下の決まった高さの
    /// 帯（足元の返信欄・`StoryViewerMetrics.footerHeight`。下の札・道具の帯と同じく大きくできない帯）だけ。そこで押せる字には
    /// 長押しで大きく見せる仕組み（`accessibilityShowsLargeContentViewer`）を付けた。「…」のシートと削除の確認は
    /// ボタンなので上限を外した（`menuSheet`・`deleteConfirm`）
    nonisolated static let chromeTypeLimit = DynamicTypeSize.xxLarge

    /// 写真の下に残す黒い帯の高さ（足元の操作がここに乗る。板は 844 のうち 84）
    private static let footerHeight: CGFloat = StoryViewerMetrics.footerHeight

    /// **写真を画面いっぱいに敷き、全部をその上に重ねる**（ストーリーの板）。
    ///
    /// 以前は 進行バー → 見出し → 写真（`.fit`）→ ひとこと → 足元 と縦に積んでいて、
    /// 写真の上下に黒い帯が出ていた。板は写真が上端まで伸び、下の角だけ丸く、
    /// その下の黒い帯に返信欄が乗る
    ///
    /// **戻り値は `AnyView`、中身は5つに分けて境目でつなぐ**（札 #596・2026-11-14 判断）。この塊は写真・足元・
    /// 進行バー・見出し・札・暗幕・メニュー・削除の確認に、`.task`・`.sheet` などの修飾子が 20 余り続く。
    /// 1つの `some View` のままだと、実機で型の名前の解読が入れ子の深さだけ再帰し、メインスレッドのスタックを
    /// 使い切って落ちた（TestFlight 1.1.87）。修飾子の順番は前と同じ
    private func content(for story: Story) -> AnyView {
        let layers = contentLayers(for: story).storyTypeBoundary()
        let lifecycle = contentLifecycle(layers, for: story).storyTypeBoundary()
        let sheetsA = contentSheetsA(lifecycle, for: story).storyTypeBoundary()
        let sheetsB = contentSheetsB(sheetsA, for: story).storyTypeBoundary()
        return contentSheetsC(sheetsB, for: story).storyTypeBoundary()
    }

    /// 重ねた層（写真・足元・進行バー・見出し・札・暗幕・メニュー・削除の確認）。`content(for:)` の1つ目
    private func contentLayers(for story: Story) -> some View {
        ZStack(alignment: .top) {
            // **写真の枠はキーボードで縮めない**（2026-10-16・板 StoryViewerReply は写真 752 のまま、
            // 返信欄だけがキーボードの上へ上がる）。写真と足元の黒帯の場所はキーボードを無視して敷き、
            // 足元の中身だけを上に重ねてキーボードに付いていかせる。
            // **ハイライトも同じ形**（2026-10-16・板 HighlightPlayer: 写真の下の角丸 24＋足元 92 の黒帯）
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    // 型の境目（札 #596・`storyTypeBoundary`）
                    photoArea(for: story).storyTypeBoundary()
                        .ignoresSafeArea(edges: .top)
                    // 足元の黒帯の場所（中身は下で重ねる）。高さは足元の中身と同じ
                    Color.clear.frame(height: Self.footerHeight)
                }
                .ignoresSafeArea(.keyboard, edges: .bottom)
                Group {
                    // 型の境目（札 #596・`storyTypeBoundary`）
                    if let highlight {
                        highlightFooter(for: story, highlight: highlight).storyTypeBoundary()
                    } else {
                        footer(for: story).storyTypeBoundary()
                    }
                }
                .dynamicTypeSize(...Self.chromeTypeLimit)
                .frame(minHeight: Self.footerHeight)
                // 止めている間は足元を隠す（板「25b」は進行バーだけ残す）
                .opacity(chrome.hidesChrome ? 0 : 1)
                .allowsHitTesting(!chrome.hidesChrome)
            }
            VStack(spacing: 9) {
                // 型の境目（札 #596・`storyTypeBoundary`）
                progressBar(for: story).storyTypeBoundary()
                header(for: story).storyTypeBoundary()
                    .opacity(chrome.hidesChrome ? 0 : 1)
                    .allowsHitTesting(!chrome.hidesChrome)
            }
            .padding(.top, 5)
            .dynamicTypeSize(...Self.chromeTypeLimit)

            if chrome.showsPill {
                // 板 StoryViewerPaused: 札は**上から 360（中心 380／844）**——真ん中より少し上
                GeometryReader { geo in
                    // 型の境目（札 #596・`storyTypeBoundary`）
                    pausedPill.storyTypeBoundary()
                        .dynamicTypeSize(...Self.chromeTypeLimit)
                        .position(x: geo.size.width / 2,
                                  y: geo.size.height * StoryViewerMetrics.pausedPillCenter)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
            // **暗幕は画面全体に**（2026-10-16・板 StoryViewerMenu 50%・StoryDeleteConfirm 60% は
            // `inset: 0`）。写真の中だけに敷いていたので、足元の黒帯と見出しが暗くならなかった
            if overlayDimOpacity > 0 {
                Color.black
                    .opacity(overlayDimOpacity)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
            // 「…」のシートと削除の確認は**文字の大きさの上限を置かない**（項目はボタン・HIG「少なくとも 200%」・
            // 2026-11-14）。入りきらない大きさでは中だけ送る（`menuSheet`・`deleteConfirm` の `ViewThatFits`）
            if showMenu {
                menuSheet(for: story)
            }
            if showDeleteConfirm {
                // 型の境目（札 #596・`storyTypeBoundary`）。メニュー（`menuSheet`）は動きの `.transition` を外に残すため中で切る
                deleteConfirm(for: story).storyTypeBoundary()
            }
        }
        .animation(.easeOut(duration: 0.18), value: showMenu)
        .animation(.easeOut(duration: 0.18), value: showDeleteConfirm)
        .animation(.easeOut(duration: 0.18), value: chrome)
    }

    /// 1本ごとの読み込み・時計・先読み・会話のシート・前面の見張り。`content(for:)` の2つ目
    private func contentLifecycle(_ base: AnyView, for story: Story) -> some View {
        base
        .task(id: story.id) {
            // 前に居るまま終わったときの足跡（札 #596・本番の版でも書く・id は書かない）。この1本を出し始めた
            ExitTrail.mark("story.show i=\(index)/\(visible.count) video=\(story.isVideo) mine=\(isMine(story))")
            // 端末の既読（輪の色）。**サーバーの応答を待たない**
            // ——圏外でも、見たものは見たことにする
            onSeen?(story.id)
            // ハイライトは期限切れの並び。見た印も見た人・返信も、サーバーは
            // 期限で消しているので叩かない
            guard highlight == nil else { return }
            // **見たことを伝えるのは1回。** 失敗しても画面は止めない。
            // この task の外で送る——次へ早送りすると task が取り消され、
            // 送る前に止まって既読が届かなかった（APIClient がトークンの後に取り消しを見る）
            let stories = environment.stories
            let storyId = story.id
            Task { await stories.markViewed(id: storyId) }
            if isMine(story) {
                // **次の1本へ移ったあとに返ってきた答えは書かない。** 書くと、`go` で
                // 空にしたあとへ前の1本の見た人・返信が入り、いまの1本の数に見える
                do {
                    let loaded = try await environment.stories.viewers(id: story.id)
                    guard !Task.isCancelled else { return }
                    // ブロックした人は**読んだときに**落とす（数・顔が反応の画面の一覧と合うように・2026-10-07）
                    viewers = BlockFilter.viewers(loaded, blocked: hidden.blockedUserIds)
                    viewersLoaded = true
                } catch {
                    guard !Task.isCancelled else { return }
                    viewersLoaded = false
                }
                // **返信は本人だけが読める。** 読めないと、送られた返信が
                // どこにも出ない（送る側の画面だけあった）
                do {
                    let loaded = try await environment.stories.replies(id: story.id)
                    guard !Task.isCancelled else { return }
                    replies = BlockFilter.replies(loaded, blocked: hidden.blockedUserIds)
                    repliesFailed = false
                    repliesLoaded = true
                } catch {
                    guard !Task.isCancelled else { return }
                    // 引き下げの読み直しが先に読めていたら、失敗で上書きしない
                    if !repliesLoaded { repliesFailed = true }
                }
            }
        }
        // 時計は読み込みと別に回す。同じ task に入れると、見た人の一覧を
        // 待っている間、写真が出ているのに秒数が始まらない
        .task(id: story.id) { await runClock(for: story) }
        // 次の写真と次の動画を先に読んでおく（1本ごとにバーが 0 のまま待たないように）
        .task(id: story.id) { prefetchNext() }
        // 返信欄に入ったら、返信が写る会話の門を読む（承認前の残り・URL・札 #505）
        .task(id: replyFocused ? story.userId : nil) {
            guard replyFocused else { return }
            await loadDMGate(for: story)
        }
        // 「メッセージを見る」で開く会話（見ている間は止める・`frozen` の sheetOpen）
        .sheet(item: $openedConversation, onDismiss: { leaveIfBlocked(story) }) { target in
            NavigationStack {
                DMConversationView(conversationId: target.id)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                    }
            }
            .sheetToasts(tabMoves: false)
        }
        .onAppear {
            isForeground = scenePhase == .active
            onSwipeLockChange?(swipeLocked)
            onTypingChange?(replyFocused)
        }
        .onChange(of: swipeLocked) { _, locked in onSwipeLockChange?(locked) }
        .onChange(of: replyFocused) { _, focused in onTypingChange?(focused) }
        .onChange(of: scenePhase) { _, phase in isForeground = phase == .active }
    }

    /// ブロックの確認・通報・返信のシート。`content(for:)` の3つ目
    private func contentSheetsA(_ base: AnyView, for story: Story) -> some View {
        base
        .blockConfirmation(isPresented: $showBlockConfirm) {
            Task { await block(story) }
        }
        .sheet(isPresented: $showReport, onDismiss: {
            let reported = reportingStory ?? story
            reportingStory = nil
            afterReport(reported)
        }) {
            // **写真の通報と同じ口。** サーバーの `report.ts` は id で行を引き、
            // ストーリー行（`story-<uuid>`）も `src` を持つので通る
            let target = reportingStory ?? story
            ReportSheet(photoId: target.id, ownerId: target.userId)
        }
        // 一覧から開いたページでブロックしたら、その人の返信を外す。**見た人も外す**——返信を外すだけだと、
        // ブロックした人が「見た人 N」の数と顔に残る（反応の一覧を閉じたときと同じ後始末・2026-10-07 のレビュー）
        .sheet(isPresented: $showReplies, onDismiss: {
            viewers = BlockFilter.viewers(viewers, blocked: hidden.blockedUserIds)
            replies = BlockFilter.replies(replies, blocked: hidden.blockedUserIds)
        }) {
            repliesSheet
        }
    }

    /// 投稿者のページ・紹介の写真・写真にした1本・撮影スポットのシート。`content(for:)` の4つ目
    private func contentSheetsB(_ base: AnyView, for story: Story) -> some View {
        base
        .sheet(isPresented: $showAuthor, onDismiss: { leaveIfBlocked(story) }) {
            if let userId = story.userId {
                NavigationStack {
                    UserProfileView(userId: userId)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                        }
                }
                .sheetToasts(tabMoves: false)
                // 閲覧画面の中から開いたページ。**顔の輪を出さない**（押すと閲覧画面が二重に重なる・`StoryAvatar`）
                .environment(\.insideStoryViewer, true)
            }
        }
        // 「写真を見る」（札 #541 の ①）。紹介された写真の詳細。**見ている間は止める**（`frozen` の sheetOpen）
        .sheet(item: $sharedPhoto, onDismiss: { leaveIfBlocked(story) }) { photo in
            NavigationStack {
                PhotoDetailView(photo: photo, fromPublicFeed: true)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                    }
            }
            .sheetToasts(tabMoves: false)
            // 閲覧画面の中から開いたページ。**顔の輪を出さない**（押すと閲覧画面が二重に重なる・`StoryAvatar`）
            .environment(\.insideStoryViewer, true)
        }
        // 撮影地から開いた撮影スポットのガイド。**見ている間は止める**（`frozen` の sheetOpen）
        // 「写真にしました ›」（2026-11-11 判断）。写真は下書きで作るので、編集の画面で開く（Web と同じ）
        // 2026-12-21: 「投稿として残す」から開いた回は投稿の形（`keptPhotoPosting`）。**見ている間は止める**
        // （`frozen` の sheetOpen。前は止めておらず、編集している間に次の1本へ進んでいた）
        .sheet(item: $openedKeptPhoto) { photo in
            NavigationStack { EditPhotoView(photo: photo, posting: keptPhotoPosting) }
        }
        .sheet(item: $guideSpot) { spot in
            NavigationStack {
                // 写真の一覧はこの画面に無い。**「この場所の写真（0）まだありません」を言わせない**
                OfficialSpotView(spot: spot, spots: spots, photos: [], photosKnown: false)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                    }
            }
            .sheetToasts(tabMoves: false)
        }
    }

    /// 撮影スポットの索引・結び付け・反応の画面。`content(for:)` の5つ目
    private func contentSheetsC(_ base: AnyView, for story: Story) -> some View {
        base
        // 撮影スポットの索引。**外から渡されないときだけ一度読む**（静的な JSON）
        .task {
            guard providedSpots == nil, loadedSpots.isEmpty else { return }
            let fetched = try? await environment.spots.fetchIndex()
            guard !Task.isCancelled, let fetched else { return }
            loadedSpots = fetched
        }
        // 撮影地 → スポットは**1本ごと・索引が変わったときだけ**解く
        .task(id: "\(story.id)#\(spots.count)") {
            spotLink = (story.id, StorySpotLink.spot(for: story, in: spots))
        }
        // 反応の画面で見た人のページへ行きブロックしたら、閉じたときに数・顔からも外す
        .sheet(isPresented: $showInsights, onDismiss: {
            viewers = BlockFilter.viewers(viewers, blocked: hidden.blockedUserIds)
            replies = BlockFilter.replies(replies, blocked: hidden.blockedUserIds)
        }) {
            NavigationStack {
                // **閲覧画面が読んだ見た人・返信を渡す**（2026-10-16）。開くたびに同じ一覧を読み直していた。
                // 両方読めていないときは渡さない（反応の画面が自分で読む）
                StoryInsightsView(story: story,
                                  seed: StoryInsightsView.Seed.from(viewers: viewers, viewersLoaded: viewersLoaded,
                                                                    replies: replies, repliesLoaded: repliesLoaded))
            }
            .sheetToasts(tabMoves: false)
        }
    }

    // MARK: - 写真

    /// 写真・上下の暗がり・指の操作・ひとこと。**下の角だけ丸める**（板は半径24）
    private func photoArea(for story: Story) -> some View {
        ZStack(alignment: .bottomLeading) {
            // **写真は「透明な枠の上に重ねる」形で置く。** `.fill` の絵は枠より
            // 大きい寸法を申告するので、そのまま並べると ZStack ごと画面より
            // 広がり、上に重ねた文字や操作が画面の外へずれる
            Color.black
            // 型の境目（札 #596・`storyTypeBoundary`）
            mediaLayer(for: story).storyTypeBoundary()
            // 上と下の暗がり（白い文字を写真の明るさに負けさせない。v2 の板は上 170・60%、下 260・70%）。
            // **重ねて置き、寸法の申告に加えない**（縦に積むと合わせて 430pt を求め、狭い枠で
            // 枠ごと画面からあふれる）。**止めている間は消す**（板 StoryViewerPaused は写真と札だけ）
            .overlay(alignment: .top) {
                LinearGradient(colors: [Color.black.opacity(StoryViewerMetrics.topShadeOpacity), Color.black.opacity(0)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: StoryViewerMetrics.topShadeHeight)
                    .opacity(chrome.hidesChrome ? 0 : 1)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(StoryViewerMetrics.bottomShadeOpacity)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: highlight == nil ? StoryViewerMetrics.bottomShadeHeight
                                                    : StoryViewerMetrics.highlightBottomShadeHeight)
                    .opacity(chrome.hidesChrome ? 0 : 1)
                    .allowsHitTesting(false)
            }

            // 型の境目（札 #596・`storyTypeBoundary`）
            tapZones.storyTypeBoundary()
                // 「投稿として残す」（2026-12-21 owner 承認・最高の案 43b）。写真の下の方・足元の上の真ん中に、
                // ガラスの丸い札。**送る的の上に重ねる**（押せるように。ZStack の子を増やさず、`photoArea` の
                // 型を深くしない・札 #596）。止めている間は隠す（ひとことと同じ）
                .overlay(alignment: .bottom) { keepPostLayer(for: story) }

            // Web で置いた文字・スタンプ・投票（`texts`）。**送る的より上**——投票のボタンを
            // 押せるように（ほかは指を素通りさせる）。「テキストを非表示」で隠す（Web と同じ）
            if !story.texts.isEmpty && !captionHidden {
                StoryTextLayer(texts: story.texts,
                               imageSize: story.isVideo ? nil : mediaImageSize,
                               voteState: voteStates[story.id] ?? story.vote,
                               canVote: viewerId != nil && !isMine(story) && highlight == nil,
                               voting: voting,
                               onVote: { choice in Task { await sendVote(choice, to: story) } })
                    .id(story.id)
            }

            // 返信を書いている間の暗幕（板 StoryViewerReply 55%）。「…」・削除の確認の暗幕は
            // 画面全体に敷く（`overlayDimOpacity`・`content(for:)`）
            Color.black
                .opacity(photoDimOpacity)
                .allowsHitTesting(false)

            // **撮影地の行だけ押せる**（撮影スポットのガイドへ）。ひとことと曲は指を素通りさせ、
            // 左右の送る的を塞がない（中で1つずつ `allowsHitTesting(false)` を付ける）。
            // **止めている間は隠す**（板 StoryViewerPaused は進み線・写真・札だけ）。
            // ハイライトも同じ高さ（日付はひとことの下に入った・板 HighlightPlayer）
            // 型の境目（札 #596・`storyTypeBoundary`）
            captionBlock(for: story).storyTypeBoundary()
                .dynamicTypeSize(...Self.chromeTypeLimit)
                .padding(.horizontal, StoryViewerMetrics.captionInset)
                .padding(.bottom, 96)
                .opacity(chrome.hidesChrome ? 0 : 1)
                .allowsHitTesting(!chrome.hidesChrome)

            // **紹介した写真へ「写真を見る」**（札 #541 の ①・案の模型 1-E）。札の絵の下・真ん中にガラスの丸い帯。
            // **送る的より上**（押せるように）。止めている間は隠す（ひとことと同じ）
            if let sharedId = story.sharedPhotoId, highlight == nil {
                GeometryReader { geo in
                    // 型の境目（札 #596・`storyTypeBoundary`）
                    sharedPhotoButton(photoId: sharedId).storyTypeBoundary()
                        .position(x: geo.size.width / 2, y: geo.size.height * SharedPhotoStoryCard.buttonCenterY)
                }
                .opacity(chrome.hidesChrome ? 0 : 1)
                .allowsHitTesting(!chrome.hidesChrome)
            }

            // 読めなかった写真の読み直し（`StoryPlayback.mediaSettled`）。**送る的より上**に置く
            // ——`RemoteImage` の中の読み直しの印は送る的の下になり、押せない
            if offersMediaRetry {
                // 型の境目（札 #596・`storyTypeBoundary`）。Mac の回 1298 で、これを含む `photoArea` が深さ 27（上限 24）だった
                mediaRetryButton.storyTypeBoundary()
            }

            // 送った直後（板の案 C）: 「送りました ›メッセージを見る」を4秒。押すと会話（戻るとストーリー）
            if let sentConversation {
                // 型の境目（札 #596・`storyTypeBoundary`）
                sentNotice(sentConversation).storyTypeBoundary()
            }
            if let message {
                Text(message)
                    .font(.footnote)
                    .dynamicTypeSize(...Self.chromeTypeLimit)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .jpGlass(in: Capsule())
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 24)
                    .allowsHitTesting(false)
                    // **少しで消す。** 画面の外の知らせ（`ToastCenter`）は全画面の
                    // 上には出ないので、ここで出して自分で片づける。長さは「送りました ›メッセージを見る」と
                    // 同じ（`DMActionToast.duration`・2026-11-30 にそろえた。前は 2.5秒で、読み切る前に消えた）
                    .task(id: message) {
                        try? await Task.sleep(for: DMActionToast.duration)
                        if !Task.isCancelled { self.message = nil }
                    }
            }
        }
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: StoryViewerMetrics.photoRadius,
                                           bottomTrailingRadius: StoryViewerMetrics.photoRadius))
        // **止めている間は写真をわずかに縮める**（v2 StoryViewerPaused・名前やひとことを消しても
        // 「止まった」が形で分かる）。動きは `chrome` の切り替えに付いている
        .scaleEffect(chrome.showsPill ? StoryViewerMetrics.pausedScale : 1)
    }

    /// 「投稿として残す」のボタン（`StoryKeepPostButton`）。出す条件は `StoryPhotoLink.offersPost`。
    /// 知らせ（`message`）が出ている間は同じ場所に重なるので引っ込める（知らせは数秒で消える）
    private func keepPostLayer(for story: Story) -> AnyView {
        guard message == nil,
              StoryPhotoLink.offersPost(story, isMine: isMine(story), inHighlight: highlight != nil,
                                        keptPhotoId: keptPhotoId(story)) else { return AnyView(EmptyView()) }
        return StoryKeepPostButton(busy: isSending) {
            Task { await keepAsPost(story) }
        }
        .padding(.bottom, StoryViewerMetrics.keepPostBottom)
        .opacity(chrome.hidesChrome ? 0 : 1)
        .allowsHitTesting(!chrome.hidesChrome)
        // 型の境目（札 #596・`storyTypeBoundary`）
        .storyTypeBoundary()
    }

    /// 写真・動画（`StoryMedia`）を枠いっぱいに敷いた層。`photoArea` の一番下（札 #596 で分けた）
    private func mediaLayer(for story: Story) -> some View {
        Color.clear.overlay {
        StoryMedia(
            story: story,
            isMuted: StoryPlayback.videoMuted(muted: muted,
                                              hasSong: StoryPlayback.songURL(for: story) != nil),
            isPaused: frozen,
            onEnded: { [id = story.id] in mediaEnded(id) },
            // 読めなかった回は時計を回さず、読み直しのボタンを出す（`StoryPlayback.mediaSettled`）。
            // 読み直しを使い切ったら進める——止めたままだと永久に固まる
            onSettled: { [id = story.id, hasURL = story.imageURL != nil] loaded in
                mediaSettled(loaded, storyId: id, hasURL: hasURL)
            },
            onImageLayout: { [id = story.id] size in
                // 前の1本の絵の知らせが遅れて来ても、いまの1本に当てない
                if visible.indices.contains(index), visible[index].id == id { mediaImageSize = size }
            },
            restartToken: restartCount,
            onVideoProgress: { [id = story.id] seconds, length, playing in
                // 前の1本の知らせが遅れて来ても、いまの1本に当てない（`onImageLayout` と同じ）
                guard visible.indices.contains(index), visible[index].id == id else { return }
                let next = StoryPlayback.VideoProgress(seconds: seconds, duration: length,
                                                       at: Date(), playing: playing)
                let old = videoProgress?.storyId == id ? videoProgress?.progress : nil
                // **ずれた・止まった・動き出したときだけ書く**（毎回書くと画面全体を描き直す）
                if StoryPlayback.VideoProgress.needsUpdate(from: old, to: next) {
                    videoProgress = (id, next)
                }
            }
        )
        // 🔴 **1本ごとに作り直す。** 同じ型・同じ場所のままだと SwiftUI は
        // 部品を使い回し、動画の再生器（`StoryVideo` の `@State`）が前の1本の
        // まま残る——動画が2本続くと、2本目は1本目の終わりの絵で止まり、
        // 鳴り終わりの合図も来ないので先へ進めなかった
        // 読み直しのボタンを押したら作り直して読み直す（`mediaReloads`）
        .id("\(story.id)#\(mediaReloads)")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    /// 送った直後の「送りました ›メッセージを見る」（板の案 C・4秒）。`photoArea` から分けた（札 #596）
    private func sentNotice(_ conversation: String) -> some View {
        Button {
            openedConversation = DMSheetTarget(id: conversation)
            self.sentConversation = nil
        } label: {
            HStack(spacing: 6) {
                Text(L("送りました", "Sent"))
                Text(L("メッセージを見る", "View message")).font(.footnote.weight(.semibold))
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
            }
            .font(.footnote)
            .dynamicTypeSize(...Self.chromeTypeLimit)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minHeight: WebTheme.minTapTarget)
            .jpGlass(in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 24)
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier("story.reply.openMessage")
        .task(id: conversation) {
            try? await Task.sleep(for: DMActionToast.duration)
            if !Task.isCancelled { self.sentConversation = nil }
        }
    }

    /// 「写真を見る ›」（ガラス・白 15 の 600・高さ 44・案の模型 1-E）。写真の上なので白（真鍮を置かない）
    private func sharedPhotoButton(photoId: String) -> some View {
        Button {
            Task { await openSharedPhoto(photoId) }
        } label: {
            HStack(spacing: 6) {
                Text(L("写真を見る", "View photo"))
                    .font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .dynamicTypeSize(...Self.chromeTypeLimit)
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(minHeight: WebTheme.minTapTarget)
            .jpGlass(in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(photoOpening.isFinding)
        // 字の大きさに上限を置いた写真の上の字。長押しで大きく見せる（Large Content Viewer・2026-11-14）
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier("story.viewer.sharedPhoto")
    }

    /// 紹介の写真を**確かめてから**開く（`StorySharedPhoto.verified`）。一覧は控えでなく取り直したもの、
    /// そのうえでサーバーのコメントの読み口（いまの公開・範囲・削除を見る）が通ったときだけ開く。
    /// 外れたら（非公開にされた・消された・ブロック・読めなかった）「今は開けません」——空の詳細・見られない写真を開かない
    private func openSharedPhoto(_ id: String) async {
        guard let storyId = current?.id, photoOpening.begin(on: storyId) else { return }
        let feed = try? await environment.gallery.fetchPhotos(force: true)
        let social = environment.social
        let signedIn = viewerId != nil
        let photo = await StorySharedPhoto.verified(id, in: feed, blocked: hidden.blockedUserIds) { photoId in
            _ = try await social.comments(photoId: photoId, signedIn: signedIn)
        }
        // 探している間に別の1本へ移った・ほかの画面を開いた回は、開かず知らせも出さない
        guard photoOpening.finish(on: current?.id, otherScreenOpen: otherScreenOpen) else { return }
        if let photo {
            sharedPhoto = photo
        } else {
            message = StorySharedPhoto.unavailableMessage
        }
    }

    /// ひとこと（明朝30・影）・撮影地・曲。**写真の左下に重ねる**（板の配置）。
    /// 撮影地は以前は見出しの2行目にあった
    @ViewBuilder
    private func captionBlock(for story: Story) -> some View {
        // **文字の項目を置いた1本はひとことを出さない**——`caption` はその文字から作られた
        // もので、写真の上の文字と二重になる。投票・スタンプだけなら出す（サーバーは送られた
        // `caption` を保存する・Web の `hasStoryTextItem` と同じ判定）
        let caption = captionHidden ? nil : StoryTextItem.bottomCaption(story.caption, texts: story.texts)
        // 画面に出す形（郵便番号・国を落とす・`LocationMatch.display`）。スポットへの結び付けは `spotLink` 側で元の文字から
        // 撮影地の札を写真に焼き込んだ1本は固定の札を出さない（札 #499・二重に見える）。結び付け（`spotLink`）は変わらない
        let displayPlace = story.location.map { LocationMatch.display($0) }.flatMap { $0.isEmpty ? nil : $0 }
        let place = story.showsLocationCard ? displayPlace : nil
        // 焼き込み済みでも、スポットに結べたときだけ小さな導線を残す（札 #499 の直し・ガイドを開く・行きたい）
        let spotEntry = StoryPlaceLink.entry(showsCard: story.showsLocationCard, location: displayPlace,
                                             spotLinked: spotLink?.storyId == story.id && spotLink?.spot != nil)
        // 曲は 2026-10-28 から**名前の下の1行**（`header`・`SongMarqueeLine`）。ここには出さない
        // ハイライトの日付「2026.09.12 · 残したストーリー」（板 HighlightPlayer: ひとことの下・13 の等幅・白 82%）
        let keptDate = highlight == nil ? nil : StoryPlayback.dotDate(story.createdAt)
        // 写真にした1本の関係の札（2026-11-11 判断）。写真の上なので白
        let keptPhoto = keptPhotoId(story)
        if caption != nil || place != nil || keptDate != nil || spotEntry != nil || keptPhoto != nil {
            VStack(alignment: .leading, spacing: 8) {
                if let caption {
                    Text(caption)
                        // 板 StoryViewer 30・HighlightPlayer 28
                        .font(JPFont.display(highlight == nil ? StoryViewerMetrics.captionSize
                                                              : StoryViewerMetrics.highlightCaptionSize,
                                             relativeTo: .largeTitle))
                        .lineSpacing(6)
                        // 長い文でも写真の枠を押し広げない（ひとことは200字まで）
                        .lineLimit(5)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(.white)
                        .jpPhotoTextShadow()
                        .allowsHitTesting(false)
                }
                if let keptDate {
                    Text(L("\(keptDate)\u{2002}残したストーリー", "\(keptDate)\u{2002}Kept story"))
                        .font(JPFont.mono(13, relativeTo: .footnote))
                        .foregroundStyle(Color.white.opacity(StoryViewerMetrics.highlightDateOpacity))
                        .jpPhotoTextShadow()
                        .allowsHitTesting(false)
                }
                if let keptPhoto {
                    Button {
                        Task { await openKeptPhoto(keptPhoto) }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "photo").font(JPFont.footnote)
                            Text(StoryPhotoLink.madeIntoPhoto).font(JPFont.footnote)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(.white)
                        .jpPhotoTextShadow()
                        // 押せる所だけ上下に広げて 44pt に（並びは変えない・下の撮影スポットの行と同じ作り）
                        .padding(.vertical, 15)
                        .contentShape(Rectangle())
                        .padding(.vertical, -15)
                    }
                    .buttonStyle(.plain)
                    .disabled(isSending || photoOpening.isFinding)
                    .accessibilityLabel(L("写真にしました。写真を開く", "Made into a photo. Open the photo"))
                    .accessibilityIdentifier("story.viewer.keptPhoto")
                }
                if place == nil, spotEntry != nil, let spot = spotLink?.spot {
                    Button {
                        guideSpot = spot
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "mappin").font(JPFont.footnote)
                            Text(L("観光スポットを見る", "See the tourist spot")).font(JPFont.footnote)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(Color.white.opacity(StoryViewerMetrics.metaOpacity))
                        .jpPhotoTextShadow()
                        // 押せる所だけ上下に広げて 44pt に（並びは変えない・上の行と同じ作り）
                        .padding(.vertical, 15)
                        .contentShape(Rectangle())
                        .padding(.vertical, -15)
                    }
                    .buttonStyle(.plain)
                    // 2026-12-21 判断: 「画面」「頁」と揺れていた呼び方を「観光スポットのページ」にそろえた
                    .accessibilityLabel(L("観光スポットのページを開く", "Open the spot page"))
                    .accessibilityIdentifier("story.viewer.spotEntry")
                }
                if let place {
                    if let spot = spotLink?.storyId == story.id ? spotLink?.spot : nil {
                        // 撮影地 → 観光スポットの画面（「行きたい」もそこで押せる）
                        Button {
                            guideSpot = spot
                        } label: {
                            // **押せる所は文字の幅だけ**（枠で幅を決めると、短い撮影地でも 260pt 広がり、
                            // 右の「進む」の的を塞いだ）。長い撮影地は文字を詰めて短くする
                            HStack(spacing: 4) {
                                photoMeta(symbol: "mappin", text: StorySpotLink.shortened(place))
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(WebTheme.muted)
                                    .jpPhotoTextShadow()
                            }
                            // **押せる所だけ上下に広げて 44pt に、並びは変えない**（`minHeight` にすると
                            // 行が 44pt になり、索引が届いた瞬間にひとことの塊が上へ跳ねた）
                            .padding(.vertical, 15)
                            .contentShape(Rectangle())
                            .padding(.vertical, -15)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("撮影地 \(place)。観光スポットのページを開く",
                                              "Location \(place). Open the spot page"))
                    } else {
                        // 結べた行と同じく詰める（索引が届いた瞬間に文字が変わらないように）
                        photoMeta(symbol: "mappin", text: StorySpotLink.shortened(place))
                            .allowsHitTesting(false)
                            // 詰めた文字でなく全文を読み上げる
                            .accessibilityLabel(L("撮影地 \(place)", "Location \(place)"))
                    }
                }
            }
        }
    }

    /// 名前の下の「♪ 曲名 · 歌手」の行（2026-10-28 判断・モック「見る側の ♪ の行」）。
    /// **札を焼き込んだ1本でも出す**（`Story.songLineShown`）。長い曲名は横に流し、動きを減らす設定では「…」で切る
    @ViewBuilder
    private func songRow(for story: Story) -> some View {
        if let line = story.songLineShown {
            SongMarqueeLine(text: line, reduceMotion: reduceMotion, paused: frozen)
                .allowsHitTesting(false)
        }
    }

    /// 写真の上の小さい行（ピン・音符＋12pt）
    /// v2: 13pt・白 88%（写真の上なので**白の透過**）・影
    private func photoMeta(symbol: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(JPFont.footnote)
            Text(text)
                .font(JPFont.footnote)
                .lineLimit(1)
        }
        .foregroundStyle(Color.white.opacity(StoryViewerMetrics.metaOpacity))
        .jpPhotoTextShadow()
    }

    // MARK: - 進行バー

    /// 1本ごとの区切り。写真は時計の経過、**動画は再生器が知らせた位置**で塗る
    /// （2026-09-30）。動画の位置の知らせがまだ無い間だけ、少し明るい地で「今ここ」を示す
    ///
    /// **画面の描画ごとに伸ばす**（`TimelineView(.animation)`）。止まっている間は
    /// 描き直しも止める（`paused`）。時計の刻みで伸ばすと、刻みの遅れがそのまま
    /// 「一瞬止まってから動く」段差に見えた（`StoryPlayback.Clock`）
    ///
    /// **時計で描き直すのは今の1本だけ**（2026-12-13 判断・見た目は同じ）。前は区切り全部を毎フレーム組み直していた。
    /// 前の区切りは塗り切り、後ろは空なので時刻で変わらない
    private func progressBar(for story: Story) -> some View {
        let video = videoProgress?.storyId == story.id ? videoProgress?.progress : nil
        let duration = StoryPlayback.duration(seconds: story.durationSec)
        let fills = { (date: Date) in
            StoryPlayback.segmentFills(
                count: visible.count,
                current: index,
                elapsed: clock.elapsed(at: date),
                duration: duration,
                isVideo: story.isVideo,
                videoFraction: video?.fraction(at: date)
            )
        }
        let still = fills(Date())
        return HStack(spacing: StoryViewerMetrics.progressGap) {
            ForEach(still.indices, id: \.self) { i in
                if i == index {
                    TimelineView(.animation(minimumInterval: nil,
                                            paused: !clock.isRunning && !(video?.playing ?? false))) { context in
                        segment(fill: fills(context.date)[i], isCurrent: true)
                    }
                } else {
                    segment(fill: still[i], isCurrent: false)
                }
            }
        }
        .frame(height: StoryViewerMetrics.progressHeight)
        // **バーには外の動きを乗せない。** 一時停止を解いて次へ移ると、同じ更新で
        // 見出しの出し入れ（`.animation(value: chrome)`）が走り、0へ戻る縮みが見えた
        .transaction { $0.animation = nil }
        .padding(.horizontal, 10)
        // 止めている間は「・止まっています」、ハイライトは「件」（`StoryPlayback.progressLabel`）
        .accessibilityLabel(StoryPlayback.progressLabel(count: visible.count, index: index,
                                                        paused: spokenAsPaused, inHighlight: highlight != nil))
    }

    /// v2: 地は白 32%。**止めている間は地 22%・塗り 70% に沈める**（板 StoryViewerPaused——
    /// 名前やひとことを隠しても、線の濃さで「止まっている」が分かる）
    private func segment(fill: Double?, isCurrent: Bool) -> some View {
        let held = chrome.showsPill
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(isCurrent && fill == nil ? 0.6
                                                   : held ? StoryViewerMetrics.pausedTrack
                                                   : StoryViewerMetrics.progressTrack))
                if let fill {
                    // アニメーションは付けない——描画ごとに正しい幅を描くので、
                    // 付けると0へ戻るとき（次の1本・頭から）に縮む動きが見える
                    Capsule().fill(Color.white.opacity(held ? StoryViewerMetrics.pausedFill : 1))
                        .frame(width: geo.size.width * fill)
                }
            }
        }
    }

    // MARK: - 見出し

    /// アバター34・名前14・経過時間12を1行に。右に音の丸・「…」と ✕（44）。
    /// 名前を押すと投稿者のページ（板のリンク）。
    /// 2026-12-22（板 P41 案2）: 曲の頁へのリンクは名前の下の段へ移した（同じ段に音の丸が入り、名前が詰まるため）
    private func header(for story: Story) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            headerRow(for: story)
            // 曲の頁へのリンク（2026-11-26・審査 5.2.5）。曲の試聴を流しているストーリーだけ。写真の上なので白。
            // 名前の列の左端（12＋顔 34＋間 10）にそろえる
            if let song = story.song, StoryPlayback.songURL(for: story) != nil {
                AppleMusicLink(song: song, ground: .photo, compact: true)
                    .padding(.leading, 12 + 34 + 10)
            }
        }
    }

    /// 見出しの1段目（顔と名前、音の丸、「…」、✕）
    private func headerRow(for story: Story) -> some View {
        HStack(spacing: 10) {
            // 自分の名前は押せない形で描く（自分のページはマイページ）。
            // 無効のボタンにすると薄く描かれ、読み上げも「使用不可」になる
            // 型の境目（札 #596・`storyTypeBoundary`）
            if let highlight {
                highlightLabel(highlight, story: story).storyTypeBoundary()
            } else if isMine(story) || story.userId == nil {
                authorLabel(for: story).storyTypeBoundary()
            } else {
                Button {
                    showAuthor = true
                } label: {
                    authorLabel(for: story).storyTypeBoundary()
                }
                .buttonStyle(.plain)
                // UI テストの目印（作者のページのシートの中の写真の詳細・`testPhotoZoomSheetPullClosesSheet`）
                .accessibilityIdentifier("story.viewer.author")
                // 字の大きさに上限を置いた写真の上の字。長押しで大きく見せる（Large Content Viewer・2026-11-14）
                .accessibilityShowsLargeContentViewer()
            }
            Spacer(minLength: 0)
            // 音の入切の丸（板 P41 案2・2026-12-22）。音が出る1本だけ（`StoryPlayback.showsSpeaker`）。
            // 1回で消せる・戻せる（前は「…」の奥にあった）。覚え方は前と同じ `muted`（`StoryAudioPreference` へ書く）。
            // 写真の上なのでガラスの丸に白の印
            if StoryPlayback.showsSpeaker(isVideo: story.isVideo, hasSong: StoryPlayback.songURL(for: story) != nil) {
                Button {
                    muted.toggle()
                } label: {
                    Image(systemName: StoryPlayback.speakerSymbol(muted: muted))
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white)
                        .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                        .jpGlass(in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(StoryPlayback.speakerLabel(muted: muted))
                .accessibilityIdentifier("story.viewer.speaker")
            }
            // 上の「…」は人の投稿（通報とブロックの入口・審査 1.2。人のハイライトも）と、
            // **自分のハイライト**（足元に「…」が無く、止める・文字を隠す口がここにしか無い）。
            // 自分のストーリー（ハイライト以外）は足元の「…」が同じシートを開くので出さない
            // （同じ印が上下に2つ並ぶ）
            if StoryPlayback.showsTopMenu(isMine: isMine(story), inHighlight: highlight != nil) {
                Button {
                    showMenu = true
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .webTappable()
                        .accessibilityLabel(L("その他の操作", "More actions"))
                }
            }
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                    // 角の物は当たりを角の側へ 60pt 四方まで広げる（見た目はそのまま・`CornerTapArea`・2026-11-14）
                    .cornerTapArea(.topTrailing)
                    .accessibilityLabel(Labels.Common.close)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
    }

    /// ハイライトの見出し（表紙・題・「ストーリーハイライト · 5件」。板 38）
    private func highlightLabel(_ highlight: HighlightContext, story: Story) -> some View {
        HStack(spacing: 10) {
            Group {
                if let url = highlight.coverURL {
                    // 原寸の写真を 34pt の丸に。縮めて読む（2026-12-13・ストーリーの輪と同じ）
                    DownsampledRemoteImage(url: url, contentMode: .fill,
                                           assumedRatioLimit: StoryThumbnailSize.assumedRatioLimit,
                                           appearAnimation: .easeOut(duration: 0.15))
                } else {
                    Circle().fill(WebTheme.surface)
                }
            }
            .frame(width: 34, height: 34)
            .clipShape(Circle())
            // v2 HighlightPlayer: 表紙の丸の縁は白 50%（真っ白の輪はストーリーの輪と紛れる）
            .overlay(Circle().strokeBorder(Color.white.opacity(StoryViewerMetrics.highlightCoverRing), lineWidth: 1.5))
            VStack(alignment: .leading, spacing: 0) {
                // 2026-10-14 判断: 板は明朝 16 だが、明朝は 18 未満に使わない決まり（細い横画が潰れる）。
                // 見出しの行は高さが決まっているので SF の太字のまま
                Text(highlight.title)
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(L("ストーリーハイライト\u{2002}\(highlight.count)本", "Story highlight\u{2002}\(highlight.count)"))
                    .font(JPFont.meta)
                    .foregroundStyle(WebTheme.muted)
                if story.isCloseFriendsOnly { StoryCloseFriendsMark() }
                songRow(for: story)
            }
            .jpPhotoTextShadow()
        }
        .frame(minHeight: WebTheme.minTapTarget)
    }

    /// ハイライトの足元（写真の下の黒帯）。**自分なら右に「編集」だけ**（2026-10-16・板 HighlightPlayer。
    /// 日付はひとことの下へ移した・`captionBlock`）
    private func highlightFooter(for story: Story, highlight: HighlightContext) -> some View {
        HStack {
            Spacer(minLength: 0)
            if let onEdit = highlight.onEdit {
                Button(action: onEdit) {
                    // v2 HighlightPlayer: 鉛筆の印＋「編集」の線のボタン（40・白 14% の縁）。当たりは 44
                    HStack(spacing: 6) {
                        Image(systemName: "pencil")
                        Text(L("編集", "Edit"))
                    }
                    // 板 14・600
                    .jpSystemFont(StoryViewerMetrics.smallTextSize, weight: .semibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(minHeight: StoryViewerMetrics.highlightEditHeight)
                    // 板: **透明の地に白 14% の縁**（足元は写真の外の黒地。ガラスにしない）
                    .overlay(Capsule().strokeBorder(Color.white.opacity(StoryViewerMetrics.highlightEditBorder),
                                                    lineWidth: JPStroke.hairline))
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, JPSpace.m)
        .frame(height: Self.footerHeight)
    }

    /// 見出しの左（アバター・名前・時刻）
    private func authorLabel(for story: Story) -> some View {
        HStack(spacing: 10) {
            if let userId = story.userId {
                FaceImage(url: UserProfile.profileAssetURL(userId: userId, suffix: nil, cacheBust: nil), name: story.displayName)
                    .frame(width: 34, height: 34)
                    .clipShape(Circle())
            }
            if isMine(story) {
                // 自分: 「あなた」と、下に等幅で「2時間前 · あと 22 時間で消えます」（板 25e）
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 8) {
                        Text(L("あなた", "You"))
                            // 板 14・600（`.subheadline` と同じだけ伸びる）
                            .jpSystemFont(StoryViewerMetrics.smallTextSize, weight: .semibold)
                            .foregroundStyle(.white)
                        // 名前の行に添える（人の1本は名前と時刻で埋まるので、名前の下の行）
                        if story.isCloseFriendsOnly { StoryCloseFriendsMark() }
                    }
                    if let line = ownTimeLine(for: story) {
                        Text(line)
                            .font(JPFont.mono(12))
                            .foregroundStyle(WebTheme.muted2)
                            .lineLimit(1)
                    }
                    songRow(for: story)
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(story.authorName)
                            // 板 14・600（`.subheadline` と同じだけ伸びる）
                            .jpSystemFont(StoryViewerMetrics.smallTextSize, weight: .semibold)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let ago = RelativeTime.elapsedAgo(story.createdAt) {
                            // v2: 名前と同じ行に、白 75%（写真の上なので白の透過の muted2）
                            Text(ago)
                                .font(JPFont.caption)
                                .foregroundStyle(WebTheme.muted2)
                                .lineLimit(1)
                        }
                    }
                    if story.isCloseFriendsOnly { StoryCloseFriendsMark() }
                    songRow(for: story)
                }
            }
        }
        // 写真の上の字（v2 の板は名前と時刻に影を落とす）
        .jpPhotoTextShadow()
        .frame(minHeight: WebTheme.minTapTarget)
        .contentShape(Rectangle())
    }

    // MARK: - 指の操作

    /// 左 1/3 は前へ、右 2/3 は次へ（`StoryPlayback.leftTapFraction`・2026-10-22 判断。以前は半々）。
    /// **押している間は止まる**（離すと再開）。
    private var tapZones: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                Color.clear
                    .frame(width: geo.size.width * StoryPlayback.leftTapFraction)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        // 反応の並び・返信の入力が開いていたら、押しても送らずに閉じるだけ
                        // （送ると `go(to:)` が返信の書きかけを消す。`StoryPlayback.tapGuard`）
                        if let guarded = StoryPlayback.tapGuard(replyFocused: replyFocused,
                                                                showReactions: showReactions) {
                            apply(guarded)
                        } else {
                            leftTap()
                        }
                    }
                    .onLongPressGesture(minimumDuration: 0.35, perform: { longHeld = true }, onPressingChanged: { pressedNow in
                        pressing = pressedNow
                        if !pressedNow { longHeld = false }
                    })
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { forward() }
                    .onLongPressGesture(minimumDuration: 0.35, perform: { longHeld = true }, onPressingChanged: { pressedNow in
                        pressing = pressedNow
                        if !pressedNow { longHeld = false }
                    })
            }
        }
        // **払っても動く。** 他のアプリのストーリーは全部そうなので、
        // タップしか効かないと「反応しない」と受け取られる。
        // 行き先はタップと同じに寄せた（`StoryPlayback.swipe`）——同じ画面で
        // 「押すと進む」と「払うと別の動き」が並ぶと、人が覚えられない
        .simultaneousGesture(
            DragGesture(minimumDistance: StoryPlayback.swipeThreshold)
                .onEnded { value in
                    // 返信を打っている間の払いはキーボードを閉じるだけ（押したときと同じ・書きかけを消さない）。
                    // **払いを外が受け持つときも閉じる**——外は入力中の払いで動かない（`onTypingChange`）
                    if replyFocused { replyFocused = false; return }
                    let swipe = StoryPlayback.swipe(dx: value.translation.width, dy: value.translation.height)
                    // **上へ払うと返信欄・自分の投稿なら見た人の一覧**（2026-10-22）。外の並び
                    // （`StoryReelView`）は上への払いを受けないので、並びの中でもここで受ける
                    if swipe == .up { swipeUp(); return }
                    guard !swipesHandledOutside else { return }
                    switch swipe {
                    case .next: if !isSending { advance() }
                    case .back: leftTap()
                    case .close: dismiss()
                    case .up, .ignore: break
                    }
                }
        )
        // **読み上げ（VoiceOver）で操作できるように。** 左右の押す場所は `Color.clear` と
        // 押す・払う動きだけで、読み上げでは触れられなかった（2026-10-02 の調査）。
        // 画面いっぱいの1つの要素にして、上下に払う操作で選ぶ
        .accessibilityElement()
        .accessibilityLabel(storyAccessibilityLabel)
        .accessibilityHint(L("上下にスワイプして、次へ、前へ、一時停止を選べます",
                             "Swipe up or down to choose next, previous or pause"))
        // 「次へ」は右を押したときと同じ判定（返信を打っている間は閉じるだけ）
        .accessibilityAction(named: L("次へ", "Next")) { forward() }
        // 「前へ」は経過を見ずに1つ前へ（`StoryPlayback.voiceOverPrevious`）
        .accessibilityAction(named: L("前へ", "Previous")) { voiceOverBack() }
        .accessibilityAction(named: paused ? L("再開", "Resume") : L("一時停止", "Pause")) {
            paused.toggle()
        }
    }

    /// 上へ払った（`StoryPlayback.swipeUpAction`。反応の並びが開いていたら閉じるだけ）
    private func swipeUp() {
        guard let story = current else { return }
        switch StoryPlayback.swipeUpAction(isMine: isMine(story), acceptsReplies: story.acceptsReplies,
                                           expired: isExpired(story), inHighlight: highlight != nil,
                                           reactionsOpen: showReactions) {
        case .closeReactions: showReactions = false
        case .reply: replyFocused = true
        case .insights: showInsights = true
        case .none: break
        }
    }

    private func apply(_ guarded: StoryPlayback.TapGuard) {
        switch guarded {
        case .dismissKeyboard: replyFocused = false
        case .closeReactions: showReactions = false
        }
    }

    /// 右を押した・読み上げの「次へ」（`StoryPlayback.forward`）
    private func forward() {
        switch StoryPlayback.forward(replyFocused: replyFocused, showReactions: showReactions,
                                     paused: paused, isSending: isSending) {
        case .guarded(let guarded): apply(guarded)
        case .resume: paused = false
        case .advance: advance()
        case .none: break
        }
    }

    /// 読み上げの「前へ」。左タップと違い、経過を見ずに1つ前へ
    private func voiceOverBack() {
        if let guarded = StoryPlayback.tapGuard(replyFocused: replyFocused, showReactions: showReactions) {
            apply(guarded)
            return
        }
        paused = false
        // 送っている間は前後へ送らない（`leftTap` と同じ）
        guard !isSending else { return }
        switch StoryPlayback.voiceOverPrevious(index: index, hasPreviousGroup: onGroupBack != nil) {
        case .previous(let target): go(to: target)
        case .previousGroup: onGroupBack?()
        case .restart: restartCurrent()
        }
    }

    /// 読み上げで読む名前（「〇〇のストーリー、2 / 5」）
    private var storyAccessibilityLabel: String {
        let position = "\(index + 1) / \(visible.count)"
        if let highlight { return L("\(highlight.title)、\(position)", "\(highlight.title), \(position)") }
        guard let story = current else { return L("ストーリー", "Story") }
        let name = isMine(story) ? L("あなた", "You") : story.authorName
        var label = L("\(name)のストーリー、\(position)", "\(name)'s story, \(position)")
        if story.isCloseFriendsOnly { label += L("、親しい友達だけ", ", close friends only") }
        // 写真に焼き込んだ文字は絵なので、読み上げにはここで渡す
        guard let text = story.photoText else { return label }
        return L("\(label)、写真の文字、\(text)", "\(label), text on photo, \(text)")
    }

    private func leftTap() {
        // **メニューで止めているなら、押すと続きから**（板「25b」）
        if paused { paused = false; return }
        // 🔴 **送っている間（返信・♡・残す・削除）は前後へ送らない。** 止めていたのは
        // 時計だけで、タップや払いでは移れたため、結果の「残しました」「送れません
        // でした」が別の1本の画面に出ていた。**払って閉じるのは止めない**（圏外で
        // 返事を待つ間に閉じられなくなる）
        guard !isSending else { return }
        // **いつも1つ前へ**（経過を見ない・2026-10-22 判断。`StoryPlayback.leftTap`）
        switch StoryPlayback.leftTap(index: index, hasPreviousGroup: onGroupBack != nil) {
        case .previousGroup:
            onGroupBack?()
        case .restart:
            restartCurrent()
        case .previous(let target):
            go(to: target)
        }
    }

    /// 今の1本を頭から
    private func restartCurrent(at now: Date = Date()) {
        // 動画は時計を回さない（回すと次の1本まで毎フレーム描き直す）
        clock.restart(running: !frozen && !(current?.isVideo ?? false), at: now)
        // **控えていた終わりを捨てる**（`StoryPlayback.afterRestart`）。読めなかった動画は
        // 見直しの合図を受けて終わりを知らせ直す（`StoryPlayback.restartAction`）
        (pendingEnd, endedIds) = StoryPlayback.afterRestart(pendingEnd: pendingEnd, endedIds: endedIds,
                                                            currentId: current?.id)
        restartCount += 1
        // 動画の位置も捨てる（残すと 0 へ戻した動画のバーが、次の知らせまで元の位置で伸びる）
        videoProgress = nil
        syncSong(restart: true)
    }

    /// 動画の終わり（読めずに諦めた回も）。`StoryPlayback.mediaEnded`
    ///
    /// **知らせ（「送りました」・失敗）が出ている間も待つ。** 進むと `go` が消し、
    /// 一瞬も読めなかった。知らせは `DMActionToast.duration` で消え、そこで `settlePendingEnd` が進める
    private func mediaEnded(_ id: String) {
        switch StoryPlayback.mediaEnded(storyId: id, currentId: current?.id,
                                        frozen: frozen || message != nil,
                                        voiceOver: voiceOverOn) {
        case .ignore: break
        case .hold: pendingEnd = id
        case .advance:
            // 同じ1本の2回目（失敗の通知と状態の見張りの両方）は捨てる——最後の1本だと
            // 2回閉じていた
            guard endedIds.insert(id).inserted else { return }
            advance()
        }
    }

    /// 待たせていた終わりを、止めも知らせも無くなったところで進める
    private func settlePendingEnd() {
        guard !frozen, message == nil, let pending = pendingEnd else { return }
        pendingEnd = nil
        mediaEnded(pending)
    }

    /// 次へ。**最後なら閉じる**（人から人への並びの中なら、次の人へ）
    private func advance() {
        if let target = StoryPlayback.next(after: index, count: visible.count) {
            go(to: target)
        } else if let onGroupEnd {
            onGroupEnd()
        } else {
            dismiss()
        }
    }

    /// 別の1本へ移る。**前の1本の状態を持ち越さない**——返信の下書き・
    /// 「送りました」・見た人・返信の一覧が別のストーリーの画面に出ないように
    private func go(to target: Int) {
        guard visible.indices.contains(target) else { return }
        // 打ちかけの返信は消さずに覚え、移った先の書きかけを欄に戻す（2026-11-30・`StoryPlayback.ReplyDrafts`）
        if let leaving = current { StoryPlayback.ReplyDrafts.remember(reply, on: leaving) }
        index = target
        // 反応の並びは前の1本のもの（開いたまま次へ持ち越さない）
        showReactions = false
        videoProgress = nil
        // 止めておく。絵が出て（`mediaReady`）止める理由が無くなったら `syncClock` が動かす
        clock.restart(running: false, at: Date())
        pendingEnd = nil
        endedIds = []
        // 別の1本へ移ったら止めていたのを解く（払って移ると止まったまま進んでいた）
        paused = false
        mediaReady = visible[target].isVideo
        offersMediaRetry = false
        mediaRetries = 0
        captionHidden = false
        mediaImageSize = nil
        reply = StoryPlayback.ReplyDrafts.recalled(on: visible[target])
        replyRefusal = nil
        replyFailure = nil
        message = nil
        viewers = []
        replies = []
        repliesFailed = false
        repliesLoaded = false
        repliesNotice = nil
        viewersLoaded = nil
    }

    /// 時計の見回りの間隔。**バーの動きはこの長さに縛られない**（描画ごとに伸びる）。
    /// 決めるのは「使い切ったら次へ」の遅れの上限だけ
    private static let clockStep: TimeInterval = 0.05

    /// 時計を今の止まる条件に合わせる。**変わったときだけ `@State` を書く**
    /// （同じ値を書き続けると、それだけで画面全体が描き直される）
    private func syncClock(frozen isFrozen: Bool) {
        guard current.map({ !$0.isVideo }) ?? false else { return }
        var next = clock
        if next.set(running: !isFrozen, at: Date()) { clock = next }
    }

    /// 写真の時計の見回り。**動画は回さない**（鳴り終わりが送る）。
    /// 経過は `StoryPlayback.Clock` が時刻から計算するので、`sleep` の遅れで
    /// バーが止まって見えることはない。ここは「使い切ったら次へ」だけを見る。
    /// **アプリが背面にある間は止まっている**（`isForeground` が `frozen` に入る）ので、
    /// その時間は数えない
    private func runClock(for story: Story) async {
        guard !story.isVideo else { return }
        let duration = StoryPlayback.duration(seconds: story.durationSec)
        syncClock(frozen: frozen)
        while !Task.isCancelled {
            let before = Date()
            try? await Task.sleep(for: .milliseconds(Int(Self.clockStep * 1000)))
            if Task.isCancelled { return }
            // 🔴 **間があきすぎた分は数えない**（`StoryPlayback.stalledSeconds`）。前面に戻る
            // 合図（`isForeground`）より先にここが走ると、背面にいた時間を丸ごと足して
            // 次の1本へ飛んでいた（2026-09-26 のバグ探し。旧 `tickDelta` と同じ守り）
            // **間のうち、時計が動いていた部分だけを見る**（見回りが眠った後で動き出した
            // 分まで捨てない）
            let now = Date()
            if let since = clock.runningSince {
                let stalled = StoryPlayback.stalledSeconds(gap: now.timeIntervalSince(max(before, since)))
                if stalled > 0 {
                    var next = clock
                    next.discard(stalled, at: now)
                    clock = next
                }
            }
            // `onChange(of: frozen)` の取りこぼしに備えて、ここでも合わせる
            syncClock(frozen: frozen)
            // 知らせ（「送りました」など）が出ている間は進めない（`go` が消して読めない）。
            // 知らせは `DMActionToast.duration` で消える
            // 読み上げが動いている間は送らない（`StoryPlayback.timeUp`）
            if StoryPlayback.timeUp(elapsed: clock.elapsed(at: Date()), duration: duration,
                                    frozen: frozen, messageShown: message != nil,
                                    voiceOver: voiceOverOn) {
                advance()
                return
            }
        }
    }

    /// 次の1本が写真なら、先に読んでおく。`AsyncImage` と同じ `URLSession.shared`
    /// （＝`URLCache.shared`・`JourneyPhotoApp` で容量を広げてある）に入れるだけ。
    /// **失敗は気にしない**（表示のときにもう一度読む）
    ///
    /// 2026-10-16: **次の動画も読み始める**（`StoryPlayback.nextVideo`・`StoryVideoPreloader`）。
    /// 持つのは1つ・先に読むのは数秒だけ（重くしすぎない）
    private func prefetchNext() {
        let shown = visible
        if let video = StoryPlayback.nextVideo(after: index, isVideo: shown.map(\.isVideo)),
           let url = shown[video].imageURL {
            StoryVideoPreloader.shared.preload(url)
        }
        guard let target = StoryPlayback.next(after: index, count: shown.count),
              shown.indices.contains(target),
              !shown[target].isVideo,
              let url = shown[target].imageURL else { return }
        URLSession.shared.dataTask(with: url).resume()
    }

    /// 写真の読み込みが片付いた（`StoryPlayback.mediaSettled`）。**前の1本の知らせは当てない**
    private func mediaSettled(_ loaded: Bool, storyId: String, hasURL: Bool) {
        guard current?.id == storyId else { return }
        // 絵を読み終えた（展開した後）の足跡（札 #596）
        ExitTrail.mark("story.media \(loaded ? "ok" : "fail") i=\(index)/\(visible.count)")
        let settle = StoryPlayback.mediaSettled(loaded: loaded, hasURL: hasURL, retriesUsed: mediaRetries)
        offersMediaRetry = settle.offersRetry
        if settle.ready { mediaReady = true }
    }

    /// 読めなかった写真の「読み直す」（ガラスの札・14・当たり 44）。押すと写真を作り直して読み直す
    private var mediaRetryButton: some View {
        Button {
            mediaRetries += 1
            offersMediaRetry = false
            mediaReloads += 1
        } label: {
            VStack(spacing: JPSpace.xs) {
                Text(L("写真を読み込めませんでした", "Couldn't load the photo"))
                    .font(JPFont.footnote)
                    .foregroundStyle(Color.white.opacity(StoryViewerMetrics.metaOpacity))
                    .jpPhotoTextShadow()
                HStack(spacing: 8) {
                    Image(systemName: "arrow.clockwise")
                    Text(Labels.Common.retry)
                }
                .jpSystemFont(StoryViewerMetrics.smallTextSize, weight: .semibold)
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(minHeight: StoryViewerMetrics.pausedPillHeight)
                .jpGlass(in: Capsule(), border: 0)
                .frame(minHeight: WebTheme.minTapTarget)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...Self.chromeTypeLimit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("写真を読み込めませんでした。もう一度", "Couldn't load the photo. Try again"))
        .accessibilityShowsLargeContentViewer()
        .accessibilityAddTraits(.isButton)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 「…」のメニュー

    /// 止めている間の見せ方（`StoryPlayback.chrome`）。**メニュー・削除の確認を開いている間は
    /// 札を出さず、見出し・足元・ひとことを隠す**（板 StoryViewerMenu・StoryDeleteConfirm）
    private var chrome: StoryPlayback.Chrome {
        StoryPlayback.chrome(longHeld: longHeld, paused: paused,
                             overlayOpen: showMenu || showDeleteConfirm, draftHeld: draftHeld)
    }

    /// 画面全体の暗幕（v2 の板: 削除の確認 60%・「…」50%）。足元の黒帯と見出しの上まで敷く
    private var overlayDimOpacity: Double {
        if showDeleteConfirm { return StoryViewerMetrics.deleteDim }
        if showMenu { return StoryViewerMetrics.menuDim }
        return 0
    }

    /// 写真の上の暗幕（返信を書いている間 55%・板 StoryViewerReply）。返信欄と一言の候補は写真の上に上がる
    private var photoDimOpacity: Double {
        replyFocused && overlayDimOpacity == 0 ? StoryViewerMetrics.replyDim : 0
    }

    /// 読み上げで「止まっています」と言うか（長押し・一時停止・メニュー・削除の確認・返信を書いている間・書きかけがある間）
    private var spokenAsPaused: Bool {
        paused || longHeld || showMenu || showDeleteConfirm || replyFocused || draftHeld
    }

    /// 危ない操作の文字（ブロック・通報・削除）。**危険の色 `WebTheme.danger`（#F0565A）**。
    /// 以前は `#ff8a80` で「黒地用の danger は暗い面で読めない」としていたが、実際は
    /// シート #161618 の上で 5.32:1、確認の面 #1E1E20 の上で 4.9:1 と文字の線を越える（デザインシステム「黒塗りの真鍮」）
    private static let storyDanger = WebTheme.danger

    /// 板「25b 長押しで一時停止」の札（v2 StoryViewerPaused: ガラス・高さ 40・左右 18・本文の字）
    private var pausedPill: some View {
        HStack(spacing: 10) {
            Image(systemName: "pause.fill")
                .font(JPFont.footnote)
            // 板 14
            Text(StoryPlayback.pausedNote(chrome.note))
                .jpSystemFont(StoryViewerMetrics.smallTextSize)
                .lineLimit(1)
                .minimumScaleFactor(WebTheme.minimumScale(forTextSize: StoryViewerMetrics.smallTextSize))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .frame(minHeight: StoryViewerMetrics.pausedPillHeight)
        .jpGlass(in: Capsule(), border: 0)
    }

    // MARK: - 「…」のメニュー

    /// 板「25c」の下からのシート。**開いている間は止まる**ことを上に書く。
    /// 出す項目は `StoryPlayback.menuItems` が決める（押しても何も起きない
    /// 項目は出さない）
    private func menuSheet(for story: Story) -> some View {
        // 型の境目（札 #596・`storyTypeBoundary`）。動きの `.transition` はこの外に置いたまま（出し入れの動きを変えない）
        menuPanel(for: story).storyTypeBoundary()
            // 読み上げでも裏（見出し・返信欄）に触れさせない
            .accessibilityAddTraits(.isModal)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// 「…」のシートの中身（`menuSheet` から分けた・札 #596）
    private func menuPanel(for story: Story) -> some View {
        let items = StoryPlayback.menuItems(
            isMine: isMine(story),
            hasCaption: story.caption?.isEmpty == false || !story.texts.isEmpty,
            hasOwner: story.userId != nil,
            inHighlight: highlight != nil
        )
        // 2026-11-14 判断（人間工学の点検「追加の点検 4」）: 文字の大きさの上限（AX1）を外した。項目はボタンなので
        // 設定どおりに大きくし、画面に入りきらない大きさでは中だけ送れるようにする（入るときは今までどおり下に寄せる）。
        // 中身は型の境目（`storyTypeBoundary`・札 #596）で切ってから2回使う（`ViewThatFits` で型の入れ子を深くしない）
        let panel = VStack(spacing: 8) {
            VStack(spacing: 0) {
                // **誰のストーリーかを先に出してから操作**（v2 StoryViewerMenu）。
                // ブロック・通報を取り違えないように、顔と名前を先頭に置く
                // 型の境目（札 #596・`storyTypeBoundary`）
                menuHeader(for: story).storyTypeBoundary()
                if items.contains(.pause) {
                    menuRow(symbol: paused ? "play" : "pause",
                            title: paused ? L("再開", "Resume") : L("一時停止", "Pause")) {
                        paused.toggle()
                    }
                }
                if items.contains(.hideCaption) {
                    // 2026-10-16: 板 StoryViewerMenu の「文字を隠す」。印は打ち消しの入った文字
                    // （`strikethrough`）。出すときは打ち消しの無い文字（`textformat`）
                    menuRow(symbol: captionHidden ? "textformat" : "strikethrough",
                            title: captionHidden ? L("文字を出す", "Show text") : L("文字を隠す", "Hide text")) {
                        captionHidden.toggle()
                    }
                }
                if items.contains(.block) {
                    // 「非表示」とは書かない。サーバーにあるのは両向きのブロックだけで、
                    // 片向きに隠す口は無い（相手からも見えなくなる）
                    menuRow(symbol: "nosign", title: StoryPlayback.blockTitle(story.displayName),
                            danger: true) {
                        showBlockConfirm = true
                    }
                }
                if items.contains(.report) {
                    menuRow(symbol: "flag", title: StoryPlayback.reportTitle, danger: true) {
                        reportingStory = story
                        showReport = true
                    }
                }
                // **確かめてから消す**（以前は押した瞬間に消えていた）
                if items.contains(.delete) {
                    menuRow(symbol: "trash", title: Labels.Common.delete, danger: true) {
                        showDeleteConfirm = true
                    }
                    .disabled(isSending)
                    .accessibilityIdentifier("story.menu.delete")
                }
            }
            .background(Self.sheetColor,
                        in: RoundedRectangle(cornerRadius: StoryViewerMetrics.menuRadius))
            .clipShape(RoundedRectangle(cornerRadius: StoryViewerMetrics.menuRadius))

            Button {
                showMenu = false
            } label: {
                Text(Labels.Common.cancel)
                    .font(JPFont.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: StoryViewerMetrics.menuRowHeight)
                    .background(Self.sheetColor,
                                in: RoundedRectangle(cornerRadius: StoryViewerMetrics.menuRadius))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, JPSpace.xs)
        .padding(.bottom, JPSpace.xs)
        .storyTypeBoundary()
        return ZStack(alignment: .bottom) {
            // 外を押したら閉じる
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { showMenu = false }
                .ignoresSafeArea()
            ViewThatFits(in: .vertical) {
                panel
                ScrollView { panel }
            }
        }
    }

    /// 「…」のシートの先頭（v2: 顔 28・「〇〇 のストーリー」14 の太字・「開いている間は止まっています」12）。
    /// シートの地は不透明な #1E1E20 だが、灰は**写真の上と同じ白の透過**のまま（このファイルは
    /// 写真の上の字を持つので、不透明の灰を置かない・`DesignFoundationTests`）
    private func menuHeader(for story: Story) -> some View {
        HStack(spacing: 10) {
            if let highlight {
                Group {
                    if let url = highlight.coverURL {
                        // 原寸の写真を小さな丸に。縮めて読む（2026-12-13）
                        DownsampledRemoteImage(url: url, contentMode: .fill,
                                               assumedRatioLimit: StoryThumbnailSize.assumedRatioLimit,
                                               appearAnimation: .easeOut(duration: 0.15))
                    } else { Circle().fill(WebTheme.surface) }
                }
                .frame(width: StoryViewerMetrics.menuAvatar, height: StoryViewerMetrics.menuAvatar)
                .clipShape(Circle())
            } else if let userId = story.userId {
                FaceImage(url: UserProfile.profileAssetURL(userId: userId, suffix: nil, cacheBust: nil), name: story.displayName)
                    .frame(width: StoryViewerMetrics.menuAvatar, height: StoryViewerMetrics.menuAvatar)
                    .clipShape(Circle())
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(menuTitle(for: story))
                    // 板 14・600
                    .jpSystemFont(StoryViewerMetrics.smallTextSize, weight: .semibold)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(1)
                Text(L("開いている間は止まっています", "Paused while this is open"))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.faint)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, StoryViewerMetrics.menuInset)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .accessibilityElement(children: .combine)
    }

    /// 「mio.k のストーリー」。自分なら「あなたのストーリー」、ハイライトはその題
    private func menuTitle(for story: Story) -> String {
        if let highlight { return highlight.title }
        if isMine(story) { return L("あなたのストーリー", "Your story") }
        return L("\(story.authorName) のストーリー", "\(story.authorName)'s story")
    }

    /// シートの地（v2 StoryViewerMenu の `#1E1E20`・系統のシートの形）。土台の面の段 `surface5`
    private static let sheetColor = WebTheme.surface5

    /// メニューの1行（v2: 56・17pt・左右 20・印との間 14・上に白 10% の線）。**押したらメニューを閉じてから動く**
    ///
    /// **`AnyView` を返す**（型の境目（札 #596・`storyTypeBoundary`）。中身は `menuRowContent`）
    private func menuRow(symbol: String, title: String, danger: Bool = false,
                         action: @escaping () -> Void) -> AnyView {
        menuRowContent(symbol: symbol, title: title, danger: danger, action: action).storyTypeBoundary()
    }

    private func menuRowContent(symbol: String, title: String, danger: Bool,
                                action: @escaping () -> Void) -> some View {
        Button {
            showMenu = false
            action()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.body)
                    .frame(width: menuIconWidth)
                Text(title)
                    .font(.body)
                Spacer(minLength: 0)
            }
            .foregroundStyle(danger ? Self.storyDanger : WebTheme.text)
            .padding(.horizontal, StoryViewerMetrics.menuInset)
            .frame(minHeight: StoryViewerMetrics.menuRowHeight)
            .contentShape(Rectangle())
            .overlay(alignment: .top) {
                Rectangle().fill(Color.white.opacity(StoryViewerMetrics.menuDivider)).frame(height: JPStroke.hairline)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 削除の確認

    /// 板「25f」。**見た人の記録と返信も消える**ことを書く（`stories.ts` の
    /// deleteStory が返信と票を消してから行を消す）
    private func deleteConfirm(for story: Story) -> some View {
        // 2026-11-14 判断（追加の点検 4）: 文字の大きさの上限（AX1）を外した。入りきらない大きさでは札の中だけ送る
        let card = VStack(spacing: 0) {
            VStack(spacing: 6) {
                // **何を消すかが分かるよう、ストーリーの写真を小さく入れる**（v2 StoryDeleteConfirm）
                StoryPoster(story: story)
                    .frame(width: StoryViewerMetrics.confirmThumb.width,
                           height: StoryViewerMetrics.confirmThumb.height)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .shadow(color: Color.black.opacity(0.5), radius: 8, x: 0, y: 6)
                    .padding(.bottom, JPSpace.xs)
                    .accessibilityHidden(true)
                Text(L("このストーリーを削除しますか？", "Delete this story?"))
                    .font(JPFont.headline)
                Text(keptPhotoId(story) == nil
                     ? StoryPlayback.deleteMessage
                     : StoryPhotoLink.storyDeleteMessage(likes: keptCounts?.likes, comments: keptCounts?.comments))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.muted2)
                    .lineSpacing(4)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .padding(.horizontal, JPSpace.l)
            .padding(.top, 22)
            .padding(.bottom, 18)
            if let keptPhoto = keptPhotoId(story) {
                // 2026-11-11 判断: 写真にした1本は「写真も一緒に消す」「ストーリーだけ消す」を縦に並べる
                // （既定の選び方は無し・危険の色は写真も消える側だけ）。キャンセルは一番下
                VStack(spacing: 0) {
                    confirmButton(StoryPhotoLink.deleteWithPhoto, color: Self.storyDanger, weight: .semibold) {
                        showDeleteConfirm = false
                        Task { await deleteStory(story, withPhoto: keptPhoto) }
                    }
                    .accessibilityIdentifier("story.delete.withPhoto")
                    Rectangle().fill(Color.white.opacity(0.12)).frame(height: JPStroke.hairline)
                    confirmButton(StoryPhotoLink.deleteStoryOnly, color: .white, weight: .semibold) {
                        showDeleteConfirm = false
                        Task { await deleteStory(story) }
                    }
                    .accessibilityIdentifier("story.delete.storyOnly")
                    Rectangle().fill(Color.white.opacity(0.12)).frame(height: JPStroke.hairline)
                    confirmButton(Labels.Common.cancel, color: .white, weight: .regular) {
                        showDeleteConfirm = false
                    }
                }
                .overlay(alignment: .top) {
                    Rectangle().fill(Color.white.opacity(0.12)).frame(height: JPStroke.hairline)
                }
                .task(id: keptPhoto) { await loadKeptCounts(keptPhoto) }
            } else {
            // v2: **キャンセル｜削除する の2つ並び**（系統の確認の形・削除は右で #F0565A。字はアプリ全体で同じ・札 #1108）。
            // 横に入らない文字の大きさでは縦に積む（削除が上・2026-11-14 上限を外したため）
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    confirmButton(Labels.Common.cancel, color: .white, weight: .regular) {
                        showDeleteConfirm = false
                    }
                    Rectangle().fill(Color.white.opacity(0.12)).frame(width: JPStroke.hairline)
                    confirmButton(DeleteConfirmationText.confirm, color: Self.storyDanger, weight: .semibold) {
                        showDeleteConfirm = false
                        Task { await deleteStory(story) }
                    }
                }
                VStack(spacing: 0) {
                    confirmButton(DeleteConfirmationText.confirm, color: Self.storyDanger, weight: .semibold) {
                        showDeleteConfirm = false
                        Task { await deleteStory(story) }
                    }
                    Rectangle().fill(Color.white.opacity(0.12)).frame(height: JPStroke.hairline)
                    confirmButton(Labels.Common.cancel, color: .white, weight: .regular) {
                        showDeleteConfirm = false
                    }
                }
            }
            // 型の境目（札 #596）: 横・縦の2つの並びを持つ `ViewThatFits` で入れ子を深くしない
            .storyTypeBoundary()
            .fixedSize(horizontal: false, vertical: true)
            .overlay(alignment: .top) {
                Rectangle().fill(Color.white.opacity(0.12)).frame(height: JPStroke.hairline)
            }
            }
        }
        .frame(width: StoryViewerMetrics.confirmWidth)
        .background(Self.confirmFill, in: RoundedRectangle(cornerRadius: StoryViewerMetrics.confirmRadius))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("このストーリーを削除しますか？", "Delete this story?"))
        // 型の境目（札 #596）: 札を `ViewThatFits` で2回使うので、先に切る
        .storyTypeBoundary()
        return ZStack {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { showDeleteConfirm = false }
                .ignoresSafeArea()
            ViewThatFits(in: .vertical) {
                card
                ScrollView { card.padding(.vertical, JPSpace.m) }
            }
        }
        .accessibilityAddTraits(.isModal)
    }

    /// 確認の地（v2 の `rgba(40,40,42,.96)`）
    private static let confirmFill = WebTheme.surface6.opacity(StoryViewerMetrics.confirmFillOpacity)

    /// 確認のボタン。**`AnyView` を返す**（型の境目（札 #596・`storyTypeBoundary`）。中身は `confirmButtonContent`）
    private func confirmButton(_ title: String, color: Color, weight: Font.Weight,
                               action: @escaping () -> Void) -> AnyView {
        confirmButtonContent(title, color: color, weight: weight, action: action).storyTypeBoundary()
    }

    private func confirmButtonContent(_ title: String, color: Color, weight: Font.Weight,
                                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(weight))
                .foregroundStyle(color)
                .frame(maxWidth: .infinity, minHeight: StoryViewerMetrics.confirmButtonHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// ブロックの手順は `UserProfileViewModel.block` と同じ
    /// （サーバー → 端末の控え → 公開一覧 → toast）。兄弟は全部同じ投稿者
    /// なので、成功したら画面ごと閉じる
    ///
    /// **返事を待つ間は送っている扱い**（`keep`・`deleteStory` と同じ）。確認を閉じた時点で
    /// 時計と払いが動き出し、次の1本・次の人へ移った後に `leaveGroup` がもう1人飛ばしていた
    private func block(_ story: Story) async {
        guard !isSending, let userId = story.userId else { return }
        isSending = true
        defer { isSending = false }
        let owner = hidden.owner
        let storyId = story.id
        do {
            try await environment.moderation.block(userId: userId)
            hidden.block(userId, for: owner)
            await environment.gallery.setHidden(hidden.snapshot)
            // 人が替わった、または別の1本を見ているなら、束を飛ばさない
            guard hidden.owner == owner, owner != nil, current?.id == storyId else { return }
            toasts.show(BlockConfirmationText.done)
            leaveGroup()
        } catch {
            guard hidden.owner == owner, owner != nil, current?.id == storyId else { return }
            message = (error as? LocalizedError)?.errorDescription ?? BlockConfirmationText.failed
        }
    }

    /// 通報のシートが閉じたあと。**通報が成立した1本だけ**を並びから落とす
    /// （閉じただけなら何もしない）。中でブロックもしていれば画面ごと閉じる
    private func afterReport(_ story: Story) {
        if let userId = story.userId, hidden.blockedUserIds.contains(userId) {
            leaveGroup()
            return
        }
        guard hidden.reportedPhotoIds.contains(story.id) else { return }
        // **いま見ている1本を id で覚えてから外す**（`deleteStory` と同じ）。シートの
        // `onDismiss` は閉じる動きの後に走るので、その前に止めが解けて次の1本へ
        // 進んでいた回に、位置で詰めると1本飛ばしていた
        let viewingId = current?.id
        dropped.insert(story.id)
        onDropped?(story.id)
        let remaining = visible
        if remaining.isEmpty {
            leaveGroup()
            return
        } else if viewingId != story.id,
                  let stay = remaining.firstIndex(where: { $0.id == viewingId }) {
            index = stay
        } else {
            // 落とした位置に次の1本が詰まる。最後だったら1つ手前
            go(to: min(index, remaining.count - 1))
        }
        // **並びの外では、受け付けたことをここでも伝える。** 人から人への並び
        // （`StoryReelView`）は通報シートの知らせ（`ToastCenter`）を上に重ねて出すので、
        // ここで出すと同じ文が2つ重なる。並びの外（シートの中から開いたハイライトなど）は
        // その知らせがシートの裏に隠れるので、閲覧画面の欄で伝える
        if !swipesHandledOutside {
            message = L("通報を受け付けました。ありがとうございます。", "Thanks — your report was received.")
        }
    }

    // MARK: - 足元

    @ViewBuilder
    private func footer(for story: Story) -> some View {
        if isMine(story) {
            // **1行にまとめる**（owner が候補Bを選んだ・2026-09-29）。左に反応（顔と数・押すと
            // 反応の画面）、右に返信と「…」の丸。削除は「…」の中へ（「投稿として残す」は写真の下のボタン・2026-12-21）。
            // **高さは他の人のストーリーの返信欄と同じ**（上下 7 ＋ 46）——自分の投稿と
            // 人の投稿を行き来しても写真の枠が変わらない。以前は反応の札と丸の列の2段で
            // 足元が 134pt あり、写真が小さくなっていた
            HStack(spacing: 10) {
                // 期限が切れた投稿は見た人・返信の記録が無い（サーバーが期限で消す）
                if !isExpired(story) {
                    // 型の境目（札 #596・`storyTypeBoundary`）
                    insightsButton.storyTypeBoundary()
                    replyButton(for: story).storyTypeBoundary()
                } else {
                    Spacer(minLength: 0)
                }
                moreButton.storyTypeBoundary()
            }
            // 送っている間（返信・残す・削除）は足元を押させない。「投稿として残す」を待つ間に反応や返信の画面を
            // 開くと、写真の画面が出せずにストーリーが止まったままになった（2026-12-21 のレビュー）
            .disabled(isSending)
            .frame(height: 46)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        } else if story.acceptsReplies {
            // 返信欄（ガラスの丸）と ♡。**書いている間は ♡ が送信の白い丸に替わり、
            // 上に一言の候補と「だれに届くか」が出る**（板「25d 返信を書く」）
            VStack(alignment: .leading, spacing: 10) {
                if replyFocused {
                    // **反応の6つを入力欄の上に並べる**（2026-10-22・Instagram と同じ）。♡ の長押しの
                    // 並びは知られていなかった。押すとキーボードを閉じて送る（書きかけは消さない）
                    // 型の境目（札 #596・`storyTypeBoundary`）
                    replyReactionRow(for: story).storyTypeBoundary()
                    quickReplyRow(for: story).storyTypeBoundary()
                }
                // URL を断った訳（板の案 D: 写真の上なので白い字＋印・黒 55% のガラスの札。赤に頼らない）
                if let replyRefusal {
                    // 型の境目（札 #596・`storyTypeBoundary`）
                    replyRefusalNote(replyRefusal).storyTypeBoundary()
                } else if let replyFailure, replyFailure.storyId == story.id {
                    // 送れなかった（板 DesignSystem 06: 起きた所のすぐ上に危険の色で・その場で「もう一度送る」）
                    // 型の境目（札 #596・`storyTypeBoundary`）
                    replyFailureNote(replyFailure, story: story).storyTypeBoundary()
                }
                HStack(spacing: 6) {
                    // 型の境目（札 #596・`storyTypeBoundary`）
                    replyField(for: story).storyTypeBoundary()
                    if canSend || replyFocused {
                        Button {
                            Task { await sendReply(to: story) }
                        } label: {
                            // 板 StoryViewerReply: 上向きの矢印（白い丸に墨）
                            Image(systemName: "arrow.up")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(WebTheme.accentText)
                                .frame(width: StoryViewerMetrics.sendSize, height: StoryViewerMetrics.sendSize)
                                .background(WebTheme.accentBackground, in: Circle())
                        }
                        // 承認前の3通を使い切ったら送れない（板の案 E・反応の絵文字は送れる）
                        .disabled(isSending || !canSend || replyGate(for: story)?.limitReached == true)
                        .accessibilityLabel(Labels.Common.send)
                    } else {
                        // 型の境目（札 #596・`storyTypeBoundary`）
                        heartButton(for: story).storyTypeBoundary()
                    }
                }
                // 2026-10-16: 板 StoryViewerReply の並び「一言の候補 → 欄 → だれに届くか」。**欄の下**に置く。
                // 2026-11-10（札 #505・画面案 A・B・E）: 返信はメッセージとして残るので、その一言に替えた。
                // 2026-11-30: 返信の一覧の下と同じ言い方（`StoryPlayback.repliesStayInMessages`）。
                // 承認前の相手には2行目で上限を先に伝える
                if replyFocused {
                    Text(StoryPlayback.repliesStayInMessages)
                        .font(.caption)
                        .foregroundStyle(WebTheme.muted2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 6)
                    if let note = replyGate(for: story)?.note(name: story.authorName) {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(WebTheme.muted2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 6)
                            .accessibilityIdentifier("story.reply.dmNote")
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        } else {
            // 返信を受けない投稿。**足元の場所は残す**（空にすると写真の枠が
            // 1本ごとに伸び縮みする）。**高さを決めて置く**——`Color.clear` は
            // 与えられた高さを全部取るので、決めないと写真と半分ずつ分け合う
            Color.clear.frame(height: Self.footerHeight)
        }
    }

    /// ♡ を大きくしている最中（弾む動きの山）
    @State private var heartPopped = false

    /// 返信を書いている間の一言の候補（横に流す）。`footer` から分けた（札 #596）
    private func quickReplyRow(for story: Story) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(StoryPlayback.quickReplies.indices, id: \.self) { i in
                    let text = L(StoryPlayback.quickReplies[i], StoryPlayback.quickRepliesEnglish[i])
                    Button {
                        Task { await sendReply(text, to: story) }
                    } label: {
                        // 板 `.qr`: 14・白 14% の地・縁なし・高さ 36
                        Text(text)
                            .jpSystemFont(StoryViewerMetrics.smallTextSize)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(minHeight: StoryViewerMetrics.quickReplyHeight)
                            .background(Color.white.opacity(StoryViewerMetrics.quickReplyFill), in: Capsule())
                            // 見た目は 36 の札のまま、押せる所は 44
                            .frame(minHeight: WebTheme.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isSending)
                }
            }
        }
    }

    /// 返信を断った訳の札（板の案 D）。`footer` から分けた（札 #596）
    private func replyRefusalNote(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(0.1), lineWidth: JPStroke.hairline))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("story.reply.refusal")
    }

    /// 返信を送れなかった知らせ（板 DesignSystem 06: 危険の色・footnote 13・丸に！の印・トーストにしない）。
    /// 形は断りの訳の札（`replyRefusalNote`）と同じ角 16 の札。**地は不透明の #1C1C1E**——札は写真の下の端に
    /// かかることがあり、黒 55% の地では明るい写真の上で危険の色の字が 4.5:1 を切る（#1C1C1E の上で 5.0:1）。
    /// 縁は危険の色 30%（退会の警告の札と同じ）。右に「もう一度送る」（当たり 44pt）
    private func replyFailureNote(_ failure: StoryPlayback.ReplyFailure, story: Story) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
            Text(StoryPlayback.replyFailedMessage)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                Task { await retryReply(failure, to: story) }
            } label: {
                Text(Labels.Common.sendAgain)
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    // 見た目は札の高さのまま、押せる所は 44pt（上下に広げて並びは変えない）
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                    .padding(.vertical, -12)
            }
            .buttonStyle(.plain)
            .disabled(isSending)
            .opacity(isSending ? 0.4 : 1)
            .accessibilityIdentifier("story.reply.retry")
        }
        .font(JPFont.footnote)
        .foregroundStyle(Self.storyDanger)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(WebTheme.surface4, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16)
            .strokeBorder(Self.storyDanger.opacity(0.3), lineWidth: JPStroke.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("story.reply.failure")
    }

    /// 返信欄（線だけの丸い欄・書いている間は暗い地）。`footer` から分けた（札 #596）
    private func replyField(for story: Story) -> some View {
        JPTextField(L("返信する", "Reply"), text: $reply)
            // サーバーの上限（200）で止める——超えたぶんは黙って切られる
            .onChange(of: reply) { old, value in
                let kept = PostLimits.limited(old: old, new: value, limit: PostLimits.storyReply)
                if kept != value { reply = kept }
                // 打ち直したら断りの訳・送れなかった知らせを消す（URL を消した・書き直した）
                if replyRefusal != nil, value != old { replyRefusal = nil }
                if replyFailure?.clearsOnEdit == true, value != old { replyFailure = nil }
                // 書きかけを覚える（人を回して戻っても、並びを閉じてまた開いても欄に戻す）。**今の1本で**
                // （`go(to:)` が欄を入れ替えたときも、ここが読むのは移った先の1本）
                if let story = current { StoryPlayback.ReplyDrafts.remember(kept, on: story) }
            }
            .accessibilityLabel(L("\(story.authorName)さんに返信", "Reply to \(story.authorName)"))
            .font(.subheadline)
            .foregroundStyle(.white)
            // 打っている間は止める（打ち終わる前に次へ送られない）
            .focused($replyFocused)
            .submitLabel(.send)
            // **空なら送らない**（送信キーは空でも押せる。空の本文は
            // サーバーが 400 で断り、その間は再生も止まっていた）
            .onSubmit { if canSend { Task { await sendReply(to: story) } } }
            .padding(.horizontal, 16)
            .frame(minHeight: StoryViewerMetrics.replyFieldHeight)
            // v2: ふだんは**線だけの欄**（白 30%・足元は写真の外の黒地）。書いている間は
            // 暗い地（#1C1C1E の 90%）＋白 20% の縁（板 StoryViewer・StoryViewerReply）
            .background(replyFocused ? Self.replyFocusedFill : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(
                Color.white.opacity(replyFocused ? StoryViewerMetrics.replyFieldFocusedBorder
                                                 : StoryViewerMetrics.replyFieldBorder),
                lineWidth: JPStroke.hairline))
    }

    /// ♡ の絵（送ったら塗る・弾む）。`footer` から分けた（札 #596）
    @ViewBuilder
    private func heartImage(for story: Story) -> some View {
        // ♡ は定型の反応の ❤️ を送る（Web の ♡ と同じ `STORY_REACTIONS[0]`）。
        // **長押しで6つから選ぶ**（サーバーは6つとも受ける。以前は ❤️ だけだった）。
        // 🔴 **Button にしない。** Button に長押しを足すと、OS の版によっては長押しの
        // あとに Button の送信も走る（❤️ が送られてから並びが開く）。押すと長押しを
        // 別々の手振りにして、どちらか片方だけが効くようにする
        // **送る前から真鍮の線、送れたら真鍮の塗り**（足元は写真の外の黒地・CLAUDE.md の
        // 「ストーリーの反応のハートは真鍮」・v2 StoryViewer）。送ったかは塗りの形でも分かる
        // **押した瞬間に塗る**（返事を待たない・`sendReaction`）。弾ませて震わせる
        let reacted = sentReactions.emoji(on: story.id) != nil
        Image(systemName: reacted ? "heart.fill" : "heart")
            // 板 26
            .jpSystemFont(StoryViewerMetrics.heartSize, relativeTo: .title2)
            .foregroundStyle(Self.heartColor)
            .scaleEffect(heartPopped ? StoryViewerMetrics.heartPopScale : 1)
            .webTappable()
            .opacity(isSending ? 0.4 : 1)
            .contentShape(Rectangle())
    }

    /// ♡（押すと ❤️・長押しで6つから選ぶ）。修飾子の鎖が 20 余りあるので、絵（`heartImage`）との間に境目を置く（札 #596）
    @ViewBuilder
    private func heartButton(for story: Story) -> some View {
        let reacted = sentReactions.emoji(on: story.id) != nil
        // 型の境目（札 #596・`storyTypeBoundary`）
        heartImage(for: story).storyTypeBoundary()
            .onTapGesture {
                guard !isSending else { return }
                showReactions = false
                Task { await sendReaction(StoryService.reactions[0], to: story) }
            }
            .onLongPressGesture(minimumDuration: 0.35, perform: {
                guard !isSending else { return }
                StoryReactionHint.markShown()
                showReactions = true
            })
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(L("いいね", "Like"))
            .accessibilityAddTraits(reacted ? .isSelected : [])
            .accessibilityHint(L("長押しでほかの反応を選べます", "Press and hold for more reactions"))
            .accessibilityAction {
                guard !isSending else { return }
                Task { await sendReaction(StoryService.reactions[0], to: story) }
            }
            .accessibilityAction(named: L("反応を選ぶ", "Choose a reaction")) {
                guard !isSending else { return }
                showReactions = true
            }
        .overlay(alignment: .bottomTrailing) {
            if showReactions {
                // 型の境目（札 #596・`storyTypeBoundary`）
                reactionPicker(for: story).storyTypeBoundary()
                    .dynamicTypeSize(...Self.chromeTypeLimit)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            StoryReactionHintBubble(reacted: reacted, held: frozen, voiceOver: voiceOverOn).storyTypeBoundary()
                // ♡ の当たり（44）の真上（足元の行を押し広げない）
                .offset(y: -52)
        }
    }

    /// ♡ を弾ませる（大きく → ばねで戻す）。**「動きを減らす」なら弾ませない**（塗りと振動だけ）
    private func popHeart() {
        guard !reduceMotion else { return }
        withAnimation(.spring(response: 0.18, dampingFraction: 0.5)) { heartPopped = true }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(160))
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { heartPopped = false }
        }
    }

    /// ストーリーの反応のハートの色（**真鍮**・CLAUDE.md の owner の好み）
    private static let heartColor = WebTheme.accent

    /// 返信を書いている間の欄の地（v2 の `rgba(28,28,30,.9)`）
    private static let replyFocusedFill = WebTheme.surface4.opacity(StoryViewerMetrics.replyFieldFocusedFillOpacity)

    /// 送信の丸を出すか（送れるか）。**空白だけでない文字が入っているとき**
    private var canSend: Bool {
        !reply.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// 出す返信の数。**文章の返信だけ**（反応は「リアクション」に数える）。
    /// 一覧をまだ読めていなければサーバーの `replyCount`（反応も含む数）
    private func replyBadge(for story: Story) -> Int? {
        if repliesLoaded { return replies.textReplies.count }
        // 読めなかったときはサーバーの数（反応も含む）を残す。読み込み中は出さない
        return repliesFailed ? story.replyCount : nil
    }

    /// このストーリーから作った写真の id（本人の1本だけ。この画面で作ったぶんが先）
    private func keptPhotoId(_ story: Story) -> String? {
        guard isMine(story) else { return nil }
        return keptIds[story.id] ?? story.keptAs
    }

    /// 「写真にしました ›」: 写真（下書き）を本人の一覧から引いて、編集の画面で開く
    private func openKeptPhoto(_ photoId: String) async {
        // 🔴 **「投稿として残す」を待っている間は何もしない**（2026-12-21 のレビュー）。待つ間に札が出て押せると、
        // 後から返ったこちらが投稿の形の印を下ろし、「公開する」が入ったまま「写真を編集」「保存」の画面になって、
        // 保存で公開されていた。札もその間は押せない見た目にする
        guard !isSending else { return }
        guard let storyId = current?.id, photoOpening.begin(on: storyId) else { return }
        var found: Photo?
        var failure = L("写真が見つかりませんでした", "Couldn't find the photo")
        do {
            found = try await environment.photos.myPhoto(id: photoId)
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? L("写真を開けませんでした", "Couldn't open the photo")
        }
        guard photoOpening.finish(on: current?.id, otherScreenOpen: otherScreenOpen) else { return }
        if let found {
            keptPhotoPosting = false
            openedKeptPhoto = found
        } else {
            message = failure
        }
    }

    /// 写真にした1本を消す確認に出す数（写真のいいね・コメント）。読めなければ数を出さない
    private func loadKeptCounts(_ photoId: String) async {
        keptCounts = nil
        let likes = try? await environment.social.likeCount(photoId: photoId)
        let page = try? await environment.social.comments(photoId: photoId, signedIn: viewerId != nil)
        keptCounts = (likes, page?.count)
    }

    /// 「返信 3」。数が分からないうちは「返信」だけ
    private func replyTitle(for story: Story) -> String {
        guard let n = replyBadge(for: story) else { return L("返信", "Replies") }
        return L("返信 \(n)", n == 1 ? "1 reply" : "\(n) replies")
    }

    /// 期限が切れた（ハイライト・アーカイブから開いた）。**見た人と返信の記録は
    /// サーバーが期限で消す**ので、「0 人が見ました」と言い切らない
    private func isExpired(_ story: Story) -> Bool {
        story.expiresAt != nil && StoryPlayback.remaining(until: story.expiresAt) == nil
    }

    /// 自分のストーリーの見出しの2行目（「2時間前 · あと 22 時間で消えます」）
    private func ownTimeLine(for story: Story) -> String? {
        let parts = [RelativeTime.elapsedAgo(story.createdAt),
                     StoryPlayback.remaining(until: story.expiresAt)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "\u{2002}")
    }

    /// 見た人の顔を3つ重ねる（26pt・黒の縁・8pt ずつ重ねる）
    private var viewerFaces: some View {
        HStack(spacing: -8) {
            ForEach(Array(viewers.prefix(3))) { viewer in
                FaceImage(url: UserProfile.profileAssetURL(userId: viewer.userId, suffix: nil, cacheBust: nil),
                          name: viewer.deleted == true ? nil : viewer.displayName)
                    .frame(width: 26, height: 26)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(Color.black, lineWidth: 2))
            }
        }
        .accessibilityHidden(true)
    }

    /// 反応（左）。顔と「見た人 N」「リアクション N」。押すと反応の画面。
    /// **読み込み中も場所を取る**——読み終えてから出すと、右の丸が押す直前にずれる。
    /// まだ誰も見ていないときは顔の代わりに目の印を置き、0 を並べない
    private var insightsButton: some View {
        Button {
            showInsights = true
        } label: {
            HStack(spacing: 10) {
                if viewersLoaded != true || viewers.isEmpty {
                    Image(systemName: "eye")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(WebTheme.muted2)
                        .frame(width: 30, height: 30)
                        .background(WebTheme.raised, in: Circle())
                } else {
                    viewerFaces
                }
                // v2 StoryMine: **「見た人 12　リアクション 4」を1行に**（2026-11-30 に「いいね」から。反応は6つある）。名札は 13 の灰、数は 15 の SF 600 の白
                // （数は合図ではないので白・件数バッジだけ真鍮）
                HStack(alignment: .firstTextBaseline, spacing: JPSpace.s) {
                    if viewersLoaded != true {
                        // 読み込み中・読めなかった。**数は言わない**（0 と言い切らない）
                        Text(L("反応を見る", "Insights"))
                            .font(JPFont.bodyEmphasis)
                    } else if isQuiet {
                        Text(StoryInsightsView.noViewersYet)
                            .font(JPFont.bodyEmphasis)
                    } else {
                        ownCount(StoryInsightsView.viewersTitle, viewers.count)
                        // **返信を読めていなければリアクションの数は言わない**
                        // （読めなかった回に空の一覧から「いいね 0」と言い切っていた）
                        if repliesLoaded {
                            ownCount(StoryInsightsView.reactionsTitle, replies.reactionCount)
                        }
                    }
                }
                .foregroundStyle(.white)
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(insightsLabel)
        // 読み込み中・失敗は文そのものが「反応を見る」なので、同じ言葉を重ねない
        .accessibilityHint(viewersLoaded == true ? L("反応を見る", "Show insights") : "")
    }

    /// 「見た人 12」の1組（名札 13・写真の外の黒地だが、このファイルの灰は白の透過の muted2 で書く）
    private func ownCount(_ label: String, _ value: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.muted2)
            Text("\(value)")
                .font(JPFont.number(StoryViewerMetrics.ownCountSize, weight: .semibold, relativeTo: .subheadline))
                .foregroundStyle(WebTheme.text)
        }
    }

    /// 誰も見ておらず、リアクションも（読めた範囲で）無い
    private var isQuiet: Bool {
        viewers.isEmpty && (!repliesLoaded || replies.reactionCount == 0)
    }

    private var insightsLabel: String {
        // 画面に出している文と同じことを読む
        if viewersLoaded != true { return L("反応を見る", "Insights") }
        if isQuiet { return StoryInsightsView.noViewersYet }
        // 英語は1つなら単数（「1 viewers」「1 likes」にしない）
        let seen = L("見た人\(viewers.count)人", viewers.count == 1 ? "1 viewer" : "\(viewers.count) viewers")
        guard repliesLoaded else { return seen }
        let reactions = replies.reactionCount
        return seen + L("、リアクション \(reactions)", reactions == 1 ? ", 1 reaction" : ", \(reactions) reactions")
    }

    /// 返信（届いた返信の一覧）。**丸い吹き出し**（`message`・メッセージの App と同じ形）。
    /// 以前の角の吹き出し（`bubble.left`）は安っぽく、封筒は四角いと言われた（owner・2026-09-29）
    private func replyButton(for story: Story) -> some View {
        Button {
            showReplies = true
        } label: {
            ownCircle(symbol: "message")
                .overlay(alignment: .topTrailing) {
                    if let badge = replyBadge(for: story), badge > 0 {
                        // **件数バッジは共通の部品**（真鍮＋墨＋外側の黒 2・12pt の等幅・v2 Components 03）。
                        // 以前はここだけ 10pt の字で、本文の最小 12 を割っていた。板の位置（上 −4・右 −6）
                        CountBadge(count: badge, maximum: 99)
                            .offset(x: 6, y: -4)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(replyTitle(for: story))
    }

    /// 「…」。削除をしまう（**削除の赤をふだん見せない**）。
    /// **標準の `Menu` は使わない**——開いているかを画面が知れず、開いている間も
    /// 再生が進んで次の1本へ移ってしまう。人の投稿の「…」と同じ下からのシート（止まる）
    private var moreButton: some View {
        Button {
            showMenu = true
        } label: {
            ownCircle(symbol: "ellipsis")
        }
        .buttonStyle(.plain)
        // 上の「…」と同じ名前（同じシートを開く）。削除がこの奥にあることをヒントで言う
        .accessibilityLabel(L("その他の操作", "More actions"))
        .accessibilityHint(L("削除など", "Delete and more"))
        .accessibilityIdentifier("story.viewer.more")
    }

    /// 操作の丸（v2 StoryMine: 46・地は surface-2・縁は白 12%）。足元は写真の外の黒地なので、
    /// ガラスではなく面の丸にした
    private func ownCircle(symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.body.weight(.medium))
            .foregroundStyle(.white)
            .frame(width: StoryViewerMetrics.ownCircle, height: StoryViewerMetrics.ownCircle)
            .background(WebTheme.sheet, in: Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(StoryViewerMetrics.ownCircleBorder),
                                           lineWidth: JPStroke.hairline))
            .contentShape(Circle())
    }

    // MARK: - 返信の一覧（自分）

    /// 板「26b 返信（自分）」。**文章の返信だけ**を並べ、顔を押すとその人のページ。
    /// 見た目は `StoryRepliesSheet`（v2 StoryReplies）。読み込みと読み直しはこの画面が持つ
    private var repliesSheet: some View {
        StoryRepliesSheet(items: replies.textReplies, loaded: repliesLoaded, failed: repliesFailed,
                          reloading: repliesReloading, notice: repliesNotice,
                          onReload: { await reloadReplies() }, storyId: current?.id)
    }

    /// 返信を読み直す（返信のシートの引き下げ）。**読み直しの間に別の1本へ移ったら書かない**。
    /// 読めなければ今の表示のまま
    ///
    /// **重ねて走らせない**（続けて押すと古い回が新しい回を上書きした）。**失敗を黙らせない**——
    /// 以前は `catch {}` で、引き下げても「もう一度」を押しても何も起きないように見えた。
    /// 何を出すかは反応の画面と同じ決まり（`StoryInsightsView.failureOutcome`）
    private func reloadReplies() async {
        guard let story = current, !repliesReloading else { return }
        repliesReloading = true
        defer { repliesReloading = false }
        do {
            let loaded = try await environment.stories.replies(id: story.id)
            guard current?.id == story.id else { return }
            replies = BlockFilter.replies(loaded, blocked: hidden.blockedUserIds)
            repliesFailed = false
            repliesLoaded = true
            repliesNotice = nil
        } catch {
            guard current?.id == story.id else { return }
            switch StoryInsightsView.failureOutcome(error, firstLoad: !repliesLoaded, pulled: true) {
            case .silent: break
            case .errorMessage: repliesFailed = true
            case .refreshNotice: repliesNotice = L("読み直せませんでした", "Couldn't refresh")
            }
        }
    }

    /// 投票スタンプに票を入れる。**入れたあとの数をすぐ見せる**（一覧の読み直しを待たない）
    private func sendVote(_ choice: String, to story: Story) async {
        guard !voting else { return }
        voting = true
        defer { voting = false }
        do {
            let state = try await environment.stories.vote(id: story.id, choice: choice)
            voteStates[story.id] = state
            onVoted?(story.id, state)
        } catch {
            // **いま出している1本のときだけ知らせる**（送っている間に移った先に出さない）
            guard visible.indices.contains(index), visible[index].id == story.id else { return }
            message = (error as? LocalizedError)?.errorDescription ?? L("投票できませんでした", "Couldn't vote")
        }
    }

    /// 返信欄に入っている間、入力欄の上に出す反応の6つ（`StoryService.reactions`）。
    /// 写真の上の暗幕（55%）に直に置く——**色は付けない**（絵文字そのもの・写真の上は白だけ）。
    /// 1つ 44pt の的を横いっぱいに均等に並べる
    private func replyReactionRow(for story: Story) -> some View {
        HStack(spacing: 0) {
            ForEach(StoryService.reactions, id: \.self) { emoji in
                Button {
                    replyFocused = false
                    Task { await sendReaction(emoji, to: story) }
                } label: {
                    Text(emoji)
                        .font(.title)
                        .dynamicTypeSize(...Self.chromeTypeLimit)
                        .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(StoryPlayback.reactionName(emoji))
            }
        }
        // 並びを1つの入れ物にして名前を付ける（UI テストが探す。中の6つはそれぞれ押せるまま）
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("story.reply.reactions")
    }

    /// ♡ の長押しで出す6つの反応。**選んだら送って閉じる**。写真を押すと送らずに閉じる
    private func reactionPicker(for story: Story) -> some View {
        HStack(spacing: 4) {
            ForEach(StoryService.reactions, id: \.self) { emoji in
                Button {
                    showReactions = false
                    Task { await sendReaction(emoji, to: story) }
                } label: {
                    Text(emoji)
                        .font(.title)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(StoryPlayback.reactionName(emoji))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .jpGlass(in: Capsule(), border: 0.35)
        .fixedSize()
        // ♡ の真上に出す（足元の行を押し広げない）
        .offset(y: -56)
    }

    /// 定型の反応を送る。
    ///
    /// その1本にもう送っていたら**送らない**（`StoryPlayback.SentReactions`・サーバーは重ねて消さない）
    ///
    /// 🔴 **返事を待たずに先に塗る**（2026-10-22 判断・Instagram と同じ）。押した瞬間に ♡ を塗り、
    /// 弾ませて端末を震わせる（`heartPops`）。**送っている間も再生を止めない**——反応は
    /// `isSending` を立てない（立てると時計が止まり、前後へも送れなくなる）。送れなかったら
    /// 塗りを戻し、控えめに知らせる（`StoryPlayback.reactionFailedMessage`）。
    /// 並び（`StoryReelView`）にも先に知らせ、失敗したら取り消す——返事を待つ間に人を回して
    /// 戻っても、作り直した閲覧画面が塗りを忘れて2回目を送らないように
    private func sendReaction(_ emoji: String, to story: Story) async {
        guard sentReactions.begin(emoji, on: story.id) else {
            message = StoryPlayback.reactionAlreadySentMessage(sentReactions.emoji(on: story.id) ?? emoji)
            return
        }
        heartPops += 1
        onReacted?(story.id, emoji)
        do {
            try await environment.stories.react(id: story.id, emoji: emoji)
            if StoryPlayback.announcesReactionSent(emoji) {
                message = StoryPlayback.reactionSentMessage(emoji)
            }
        } catch {
            sentReactions.rollback(emoji, on: story.id)
            if let onReactionFailed {
                // **知らせは並びが出す**（この閲覧画面は人を回すと消えているかもしれない）
                onReactionFailed(story.id, emoji)
            } else {
                message = StoryPlayback.reactionFailedMessage(emoji)
            }
        }
    }

    private func sendReply(to story: Story) async {
        guard canSend else { return }
        await sendReply(reply, to: story, clearsDraft: true)
    }

    /// いま見ている人の会話の門（読んだ相手が違えば nil）
    private func replyGate(for story: Story) -> DMReplyGate? {
        guard let gate = dmGate, gate.peerId == story.userId else { return nil }
        return gate
    }

    /// 返信が写る会話を読んで門を作る（札 #505）。404＝まだ会話が無い（3通まで）。
    /// **読めなかったときは門を置かない**（止めすぎない。サーバーが写すときに断る）
    private func loadDMGate(for story: Story) async {
        guard let me = viewerId, let peer = story.userId, peer != me, !isMine(story) else { return }
        if dmGate?.peerId == peer { return }
        do {
            let conversation = try await environment.dm.conversation(DMRules.conversationId(me, peer))
            guard !Task.isCancelled else { return }
            dmGate = DMReplyGate.from(conversation, peerId: peer)
        } catch let refused as DMService.Refused where refused.isConversationMissing {
            guard !Task.isCancelled else { return }
            dmGate = DMReplyGate.from(nil, peerId: peer)
        } catch {
            // 読めない（圏外・サーバーがまだ古い）: 門を置かない
        }
    }

    /// 返信を送る。候補の一言は**下書きを消さない**（書きかけの文を残す）
    private func sendReply(_ text: String, to story: Story, clearsDraft: Bool = false) async {
        guard !isSending, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        // 承認前の会話に写せない返信は送らない（3通を使い切った・URL。板の案 D・E）
        if let gate = replyGate(for: story) {
            if gate.limitReached {
                replyFailure = nil
                replyRefusal = gate.note(name: story.authorName)
                return
            }
            if gate.refusesURL(in: text) {
                replyFailure = nil
                replyRefusal = DMReplyGate.urlRefusal
                return
            }
        }
        replyFailure = nil
        isSending = true
        defer { isSending = false }
        do {
            let outcome = try await environment.stories.reply(id: story.id, text: text)
            // 送った書きかけは忘れる（閉じてまた開いても欄に戻さない）。送っている間に打った続きは残す
            if clearsDraft { StoryPlayback.ReplyDrafts.sent(text, on: story) }
            let after = StoryPlayback.ReplySent(typed: reply, sent: text, fromDraft: clearsDraft)
            if after.clearsField { reply = "" }
            if after.closesKeyboard { replyFocused = false }
            replyRefusal = nil
            // 返信は会話の1通として写る（板の案 C: 「送りました ›メッセージを見る」を4秒）
            if let gate = replyGate(for: story) {
                // サーバーが「承認前の3通を使い切った」と答えたら、残りを 0 にする（欄が無ければ1つ減らすだけ）
                dmGate = outcome.skipped == "requestLimit" ? DMReplyGate(peerId: gate.peerId, remaining: 0) : gate.afterSending()
            }
            // **応答に `dm` の欄があれば、写ったときだけ**「メッセージを見る」を出す（承認前の4通目・URL・日の上限で
            // 写らなかった返信で会話へ誘わない）。欄が無い（口が古い）ときは2人から会話を組む（今までの作り）
            if let conversation = outcome.conversationToOpen(me: viewerId, owner: story.userId) {
                sentConversation = conversation
            } else {
                message = L("送りました", "Sent")
            }
        } catch where APIError.isContentRejected(error) {
            // 言葉の判定の断り（2026-11-26）: 欄の下に出す。書いた文は欄に残す（打ち直させない）
            replyRefusal = APIError.contentRejectedText()
        } catch {
            // 2026-11-30: 写真の下の知らせ（`message`）は遠く、すぐ消えて「黙って失敗した」に見えた。
            // 欄のすぐ上に危険の色で残し、「もう一度送る」を置く。打った文は欄に残す
            replyFailure = StoryPlayback.ReplyFailure(storyId: story.id, text: text, fromDraft: clearsDraft)
        }
    }

    /// 「もう一度送る」。欄の文を送った回は欄の今の文、一言の候補はその文を送り直す
    private func retryReply(_ failure: StoryPlayback.ReplyFailure, to story: Story) async {
        await sendReply(failure.retryText(draft: reply), to: story, clearsDraft: failure.fromDraft)
    }

    /// 「投稿として残す」（2026-12-21 owner 承認・最高の案 43b）。
    ///
    /// 既にある道を2つつなぐ: ① ストーリーの口 `POST /stories/{id}/keep` が、撮影地・座標・ひとこと（題）を
    /// 引き継いだ**非公開の写真**を作る（`storyKeep.ts`）② その写真を、公開を選んだ状態の編集の画面
    /// （`EditPhotoView` の `posting`）で開く。本人が「投稿する」を押したときに初めて公開になる
    /// （サーバーの公開の道 `PUT /photos/{id}` そのまま。新しい口・新しい項目は作らない）。
    ///
    /// 残している間も止める（Web の `keeping`）。終わる前に次へ送られると、開く画面が別の1本の上に出る
    private func keepAsPost(_ story: Story) async {
        guard !isSending else { return }
        isSending = true
        defer { isSending = false }
        do {
            guard let photoId = try await environment.stories.keep(id: story.id) else {
                // 残すのはできている（id だけ読めなかった）。写真はマイページにある
                message = StoryPhotoLink.keptPrivately
                return
            }
            keptIds[story.id] = photoId
            // 残した1本の「消える前の知らせ」は、その場で取り消す（ほかの入口から開いた回も）
            Task { await StoryKeepReminderScheduler.shared.forget(storyId: story.id) }
            let photo = await findKeptPhoto(photoId)
            // 🔴 **待っている間にほかの画面が出ていたら、写真の画面は出さない**（シートは1枚しか出せず、値だけ残って
            // ストーリーが止まったままになる）。そのときは知らせで伝える（写真の上は「写真にしました ›」の札に替わる）
            guard let photo, !otherScreenOpen else {
                message = StoryPhotoLink.keptPrivately
                return
            }
            keptPhotoPosting = true
            openedKeptPhoto = photo
        } catch {
            message = StoryPhotoLink.keepFailureMessage(error)
        }
    }

    /// 閲覧の上にほかの画面（シート・確認・メニュー）が出ているか（写真の画面を重ねて出せない）
    private var otherScreenOpen: Bool {
        showMenu || showReplies || showInsights || showReport || showBlockConfirm || showAuthor || showDeleteConfirm
            || guideSpot != nil || showReactions || openedConversation != nil || sharedPhoto != nil
            || openedKeptPhoto != nil
    }

    /// 作ったばかりの写真を、本人の一覧から引く。**一覧は索引から読むので、作った直後は載っていないことがある**
    /// ——少し待って読み直す（`StoryPhotoLink.keptPhotoRetryDelays` の回数と間だけ。必ず終わる）
    private func findKeptPhoto(_ photoId: String) async -> Photo? {
        for delay in [Duration.zero] + StoryPhotoLink.keptPhotoRetryDelays {
            if delay > .zero { try? await Task.sleep(for: delay) }
            if Task.isCancelled { return nil }
            // ⚠️ `if let x = try? await …` は構文検査（tree-sitter）が読めない。2文に割る
            let found = try? await environment.photos.myPhoto(id: photoId)
            if let found { return found }
        }
        return nil
    }

    /// `withPhoto` があれば「写真も一緒に消す」——写真の口に `withStory=1` で頼む（2026-11-11・
    /// 写真を消すには再ビルドの依頼まで要り、その鍵は写真の口にしか無い・`storyKeptDelete.ts`）
    private func deleteStory(_ story: Story, withPhoto: String? = nil) async {
        guard !isSending else { return }
        isSending = true
        defer { isSending = false }
        do {
            if let withPhoto {
                let owner = hidden.owner
                // 404（写真はもう無い）は消せたのと同じ（`PhotoService.delete`）。そのときストーリーは
                // 残っているので、続けてストーリーの口でも消す（一緒に消えていれば 404＝消せた）
                try await environment.photos.delete(photoId: withPhoto, withStory: true)
                // **写真を消せた直後に**公開一覧・控えから落とす（写真の詳細の削除と同じ・`ModerationStore.goneMarks`）。
                // ストーリーの口があとで転んでも、消えた写真を一覧・詳細に残さない（確かめ役の指摘・2026-11-11）
                await hidden.hideGone(withPhoto, for: owner, environment: environment, deleted: true)
                do {
                    try await environment.stories.delete(id: story.id)
                } catch where SocialService.isNotFound(error) {
                } catch {
                    // 写真はもう無く、ストーリーだけ残った: 理由を知らせ、もう無い写真の詳細は閉じる
                    toasts.show((error as? LocalizedError)?.errorDescription
                                ?? L("写真は消しました。ストーリーは消せませんでした",
                                     "The photo was deleted, but the story couldn't be"))
                    onPhotoDeleted?(withPhoto)
                    return
                }
                onPhotoDeleted?(withPhoto)
            } else {
                try await environment.stories.delete(id: story.id)
            }
            onDeleted?(story.id)
            // 消した1本の「消える前の知らせ」は、その場で取り消す
            Task { await StoryKeepReminderScheduler.shared.forget(storyId: story.id) }
            // 🔴 **残りがあれば閉じない。** 以前は1本消すと画面ごと閉じ、3本のうち
            // 1本を消しただけで残りの2本が見られなくなった。通報で落としたときと
            // 同じく並びから外し、次の1本へ詰める（一覧は閉じたときに読み直す）
            //
            // **いま見ている1本を id で覚えてから外す**（位置で詰めると、消している間に
            // 前後へ送っていた回に1本飛ばしたり、同じ1本の見た人・返信を空にしたりする）
            let viewingId = current?.id
            dropped.insert(story.id)
            onDropped?(story.id)
            let remaining = visible
            if remaining.isEmpty {
                leaveGroup()
            } else if viewingId != story.id,
                      let stay = remaining.firstIndex(where: { $0.id == viewingId }) {
                // 別の1本を見ている: その1本のまま、位置だけ直す（状態は空にしない）
                index = stay
                message = L("削除しました", "Deleted")
            } else {
                go(to: min(index, remaining.count - 1))
                message = L("削除しました", "Deleted")
            }
        } catch {
            message = (error as? LocalizedError)?.errorDescription ?? L("削除できませんでした", "Couldn't delete")
        }
    }
}

// MARK: - 型の境目（札 #596）

extension View {
    /// **型の境目**（札 #596・2026-11-14 判断）。`AnyView` で包み、これより内側の具体的な型を外の型の名前から外す。
    ///
    /// 実機（TestFlight 1.1.87）で、ストーリーを開くとメインスレッドのスタックを使い切って落ちた。落ちた記録の段は、
    /// `StoryViewerView.content(for:)` の具体的な型のメタデータを作る所（`__swift_instantiateConcreteTypeFromMangledNameV2`）
    /// から上の 141 段がすべて型の名前の解読（`decodeMangledType` ⇄ `decodeGenericArgs` の再帰）だった。
    /// `some View` を返す関数に分けても、外の型の名前には中の型がまるごと入る（解読は中まで再帰する）。
    /// `AnyView` で包むと外の型の名前は `AnyView` の1語になり、中の型は包んだ所で別に（浅い深さで）作られる。
    ///
    /// **小さい `struct` に切り出さなかった訳**: この画面の部品は `@State`・`@FocusState` と画面の関数を数十個
    /// 読み書きしていて、切り出すと全部を `Binding` と閉包で渡し直すことになる。見た目・動きを変えずに移すのが難しく、
    /// 時計の写しで値が固まる件（`isForeground` の注記）と同じ種類の危険もある。`AnyView` は同じ画面の `body` の
    /// 中で評価されたまま型だけを隠すので、描き方・状態・識別子・読み上げは今のまま。包む中の型は毎回同じなので、
    /// SwiftUI は作り直さず差分で更新する（`.transition` を持つ所は、その外で包まないようにした・`menuSheet`）。
    ///
    /// 深さは `StoryViewTypeDepthTests` が Mac で塊ごとに測る（上限を超えたら落ちる）
    func storyTypeBoundary() -> AnyView { AnyView(self) }

    /// **型の境目**（`storyTypeBoundary` と同じもの・ストーリー以外の画面で使う名前）。
    ///
    /// 2026-11-16 判断: TestFlight 1.1.99 が実機（iOS 27.2.1）の起動で落ちた。落ちた記録は「Thread stack size exceeded」で、
    /// `RootView.tabsBase.getter` の `__swift_instantiateConcreteTypeFromMangledNameV2` から上がすべて型の名前の解読の
    /// 再帰だった（札 #596 と同じ形）。起動の画面（`RootView`）は修飾子の段（`tabsBase` → … → `tabsWithFoundingGift`）が
    /// 12 段つながり、`some View` の段に分けても型の名前は全部入れ子になる。段の頭で切る。
    /// 測るのは `RootViewTypeStackTests`（名前から組み立て直すスタックの量）
    func viewTypeBoundary() -> AnyView { AnyView(self) }
}

/// 画面の型の深さを測る（札 #596・`StoryViewTypeDepthTests`）
enum ViewTypeDepth {
    /// `String(reflecting:)` の型の名前の、`<`・`(` の入れ子の最大の深さ（`->` の `>` は数えない）
    static func depth(of name: String) -> Int {
        var current = 0
        var deepest = 0
        var previous: Character = " "
        for ch in name {
            if ch == "<" || ch == "(" {
                current += 1
                deepest = max(deepest, current)
            } else if (ch == ">" && previous != "-") || ch == ")" {
                current -= 1
            }
            previous = ch
        }
        return deepest
    }

    /// 画面の `body` の具体的な型の名前（値を作らずに、型だけから取る）
    static func bodyTypeName<V: View>(_ view: V.Type) -> String {
        String(reflecting: V.Body.self)
    }

    /// 関数の戻り値の具体的な型の名前（呼ばずに、型だけから取る）
    static func name<R>(_ f: () -> R) -> String { String(reflecting: R.self) }
    static func name<A, R>(_ f: (A) -> R) -> String { String(reflecting: R.self) }
    static func name<A, B, R>(_ f: (A, B) -> R) -> String { String(reflecting: R.self) }
    static func name<A, B, C, D, R>(_ f: (A, B, C, D) -> R) -> String { String(reflecting: R.self) }

    /// 関数の戻り値の具体的な型（呼ばずに、型だけから取る）
    static func type<A, R>(_ f: (A) -> R) -> Any.Type { R.self }
    static func type<A, B, R>(_ f: (A, B) -> R) -> Any.Type { R.self }
    static func type<A, B, C, R>(_ f: (A, B, C) -> R) -> Any.Type { R.self }
    static func type<A, B, C, D, R>(_ f: (A, B, C, D) -> R) -> Any.Type { R.self }
    static func type<A, B, C, D, E, R>(_ f: (A, B, C, D, E) -> R) -> Any.Type { R.self }
    static func type<A, B, C, D, E, F, R>(_ f: (A, B, C, D, E, F) -> R) -> Any.Type { R.self }
    static func type<A, B, C, D, E, F, G, R>(_ f: (A, B, C, D, E, F, G) -> R) -> Any.Type { R.self }
}

extension StoryViewerView {
    /// 開いたときに欄へ入れる文（開いた1本の書きかけ・`TypingDrafts.session`）
    static func openingReply(stories: [Story], start: Int,
                             from store: Locked<TypingDrafts> = TypingDrafts.session) -> String {
        stories.indices.contains(start) ? StoryPlayback.ReplyDrafts.recalled(on: stories[start], from: store) : ""
    }
}

extension StoryViewerView {
    /// **型の境目（`storyTypeBoundary`）で切った塊ごとの、具体的な型の名前**（札 #596・`StoryViewTypeDepthTests`）。
    /// 包む前の部品と、その部品を中に持つ関数を全部並べる（どの塊も、ここのどれかの型の名前に丸ごと出る）。
    /// 値は作るが `body` は呼ばない（環境の物を読まない）
    static func typeSegments() -> [(name: String, type: String)] {
        let v = StoryViewerView(stories: [], startIndex: 0, viewerId: nil)
        typealias D = ViewTypeDepth
        return [
            ("body", D.bodyTypeName(StoryViewerView.self)),
            ("viewerBase", D.name { v.viewerBase }),
            ("contentLayers", D.name(v.contentLayers(for:))),
            ("contentLifecycle", D.name(v.contentLifecycle(_:for:))),
            ("contentSheetsA", D.name(v.contentSheetsA(_:for:))),
            ("contentSheetsB", D.name(v.contentSheetsB(_:for:))),
            ("contentSheetsC", D.name(v.contentSheetsC(_:for:))),
            ("photoArea", D.name(v.photoArea(for:))),
            ("mediaLayer", D.name(v.mediaLayer(for:))),
            ("tapZones", D.name { v.tapZones }),
            ("captionBlock", D.name(v.captionBlock(for:))),
            ("sharedPhotoButton", D.name(v.sharedPhotoButton(photoId:))),
            ("sentNotice", D.name(v.sentNotice(_:))),
            ("mediaRetryButton", D.name { v.mediaRetryButton }),
            ("progressBar", D.name(v.progressBar(for:))),
            ("header", D.name(v.header(for:))),
            ("headerRow", D.name(v.headerRow(for:))),
            ("highlightLabel", D.name(v.highlightLabel(_:story:))),
            ("authorLabel", D.name(v.authorLabel(for:))),
            ("highlightFooter", D.name(v.highlightFooter(for:highlight:))),
            ("pausedPill", D.name { v.pausedPill }),
            ("menuSheet", D.name(v.menuSheet(for:))),
            ("menuPanel", D.name(v.menuPanel(for:))),
            ("menuHeader", D.name(v.menuHeader(for:))),
            ("menuRowContent", D.name(v.menuRowContent(symbol:title:danger:action:))),
            ("deleteConfirm", D.name(v.deleteConfirm(for:))),
            ("confirmButtonContent", D.name(v.confirmButtonContent(_:color:weight:action:))),
            ("footer", D.name(v.footer(for:))),
            ("insightsButton", D.name { v.insightsButton }),
            ("replyButton", D.name(v.replyButton(for:))),
            ("moreButton", D.name { v.moreButton }),
            ("replyReactionRow", D.name(v.replyReactionRow(for:))),
            ("quickReplyRow", D.name(v.quickReplyRow(for:))),
            ("replyRefusalNote", D.name(v.replyRefusalNote(_:))),
            ("replyFailureNote", D.name(v.replyFailureNote(_:story:))),
            ("replyField", D.name(v.replyField(for:))),
            ("heartImage", D.name(v.heartImage(for:))),
            ("heartButton", D.name(v.heartButton(for:))),
            ("reactionPicker", D.name(v.reactionPicker(for:))),
            ("repliesSheet", D.name { v.repliesSheet }),
            ("songRow", D.name(v.songRow(for:))),
            ("photoMeta", D.name(v.photoMeta(symbol:text:))),
            ("segment", D.name(v.segment(fill:isCurrent:))),
            ("ownCount", D.name(v.ownCount(_:_:))),
            ("ownCircle", D.name(v.ownCircle(symbol:))),
            ("viewerFaces", D.name { v.viewerFaces }),
        ]
    }
}
