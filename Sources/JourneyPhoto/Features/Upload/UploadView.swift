import SwiftUI
import PhotosUI
import UIKit

struct UploadView: View {

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var joined: JoinedAlbumsStore
    /// 撮影スポットの索引を読むため（`model.fetchSpotIndex`）。撮影地の欄（`PlaceSearchField`）も同じものを読む
    @EnvironmentObject private var environment: AppEnvironment
    @ToastSender private var toasts
    /// 圏外か（「圏外のため送れません」の一言と「下書きに保存」・2026-11-12）
    @EnvironmentObject private var connectivity: Connectivity
    @StateObject private var model: UploadViewModel
    /// 日常の口がサーバーに在るか（無い間は、上の「旅 日常」を出さない）
    @ObservedObject private var daily = DailyAvailability.shared
    /// 下書きの一覧（件数・入口・#400）
    @ObservedObject private var draftLibrary = DraftLibrary.shared
    /// 上の「下書き n ›」から開く一覧（2026-10-29・#400）
    @State private var showDrafts = false
    /// いっぱいで保存できない書きかけから「下書きを整理する」で開いた一覧
    @State private var tidyingDrafts = false
    /// 下書きの件数（上限に数えるもの）と、合計の大きさ
    @State private var draftCount = 0
    /// 「下書き n ›」に出す件数（一覧に並ぶ数）。`draftCount` は上限に数える件数で、裏で送っている投稿の元なども入る
    @State private var shownDraftCount = 0
    @State private var draftMegabytes = 0
    @State private var showCamera = false
    @State private var showSongPicker = false
    /// 一緒に行った人を選ぶシート（最高の案 21h）
    @State private var showCompanionPicker = false
    /// 「この写真を見て撮影」の元の写真を選ぶ画面（`InspiredPickerView`・2026-10-14）
    @State private var showInspiredPicker = false
    @State private var showLibrary = false
    @State private var appliedInitialSpot = false
    /// 「構図を重ねて撮る」で撮った1枚を入れたか（一度だけ・2026-10-10）
    @State private var appliedInitialCapture = false
    /// 「書きかけを捨てて閉じますか？」
    @State private var confirmDiscard = false
    /// 「下書きを続けますか？」（開いたときに一度だけ・`UploadDraftRules.asksRestore`・2026-10-11）
    @State private var showRestore = false
    /// 開いたときの問いをもう済ませたか（選ぶ画面・カメラから戻るたびに onAppear が走る）
    @State private var askedRestore = false
    /// 「書きかけの続きがあります」（自動で残した書きかけ・送れなかった投稿・2026-10-16）
    @State private var showRestoreAuto = false
    /// 「送れなかった投稿があります」で尋ねている控え（古い順に1件ずつ・2026-10-16）
    @State private var askingJournal: String?
    /// 裏に回ったら書きかけを黙って残す（`UploadViewModel.autoSaveDraft`）
    @Environment(\.scenePhase) private var scenePhase
    /// 編集画面を開いている写真（帯のサムネを押した）
    @State private var editing: EditTarget?
    /// 編集できない理由（再試行の鍵を控えている写真・`UploadEditRules.canEdit`）
    @State private var editLockMessage: String?

    /// 「写真を押すと編集できます」の案内（写真を選んだ直後に一度だけ・`UploadEditHint`）
    @State private var hint = UploadEditHint()
    /// 「詳しい設定」（公開範囲・曲・アルバム・SNS・カテゴリ）を開いているか。**畳んで始める**
    /// （2026-10-03 判断・`UploadDetails`）。畳んでいても今の値は行の右に出る
    @State private var showsDetails = false
    /// 旅の写真から来た回に「詳しい設定」を開いたか（一度だけ開く）
    @State private var openedDetailsForTrip = false
    /// 写真の一覧の段（2026-11-18 判断・案 B1）。写真がまだ無い間は、欄の代わりに写真の一覧を出す
    /// （前は開いて 0.9 秒待ってから OS の写真選びを開いていた・`UploadDetails.showsLibraryStage`）。
    /// 一覧は投稿の写真だけ（動画は並べない）
    @StateObject private var libraryFeed = LibraryFeed(includesVideos: false)
    /// 一覧の「選択」（何枚かに印を付けて「次へ（N枚）」）
    @State private var librarySelecting = false
    @State private var libraryMarked: [String] = []
    /// 一覧の上の「旅の下書き」（`TripDraftWatch` が読む）と、開いている見直し
    @State private var tripDrafts: [TripDraftShelf.Draft] = []
    @State private var reviewingDraft: TripDraftShelf.Draft?
    /// 見直しで「1枚ずつ直す」を押した（見直しが閉じきってから読み込む）
    @State private var pickedDraft: TripPostPlan?
    /// 見直しからそのまま送り始めた（見直しが閉じきったら、この画面も閉じる）
    @State private var tripStarted = false
    /// 開いたときに読み込む旅を読んだか（一度だけ・`openTrip`）
    @State private var openedTrip = false
    /// 一覧で押して読み込んでいる1枚（そのマスに丸を出す）
    @State private var loadingAssetId: String?
    /// 許可の無い人の埋め込みの写真選びで選んだもの（「次へ（N枚）」で読み込む）
    @State private var systemPicks: [PhotosPickerItem] = []
    /// 埋め込みの写真選びの「次へ」を押してから、読み込みが始まるまでの間（選んでいる最中として扱う・`pickingPhotos`）
    @State private var startingSystemPicks = false
    /// 下書き・送れなかった投稿を戻している途中（戻し始める前の一瞬に一覧が出ないように）
    @State private var openingRestore = false
    /// 投稿の入口（下の「投稿」）の中で開いたか。中なら一覧に「旅の写真から」「構図」の入口を出す
    @Environment(\.createFlow) private var createFlow
    /// 写真を許可していない人の「設定で写真へのアクセスを許可」
    @Environment(\.openURL) private var openURL
    /// 投稿の前のプレビューを開いているか（札 #409・下の帯の「プレビュー」）
    @State private var showPreview = false
    /// プレビューの中で「投稿する」を押した。**シートが閉じきってから送る**（送り終わりの共有カードは
    /// この画面のシートなので、プレビューが開いたままだと出せない）
    @State private var postAfterPreview = false
    /// アクセシビリティの大きさでは帯の2つのボタンを縦に積む（`PostPreview.stacksBar`）
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// 編集画面の行き先（写真の id）
    private struct EditTarget: Identifiable { let id: UUID }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 打っている題・説明の欄（写真ごと）。上に札が差し込まれたとき、その欄へ送り直す（`UploadFieldFocus`・#607）
    @FocusState private var focusedField: UploadFieldFocus?
    /// 撮影地の候補のチップで選んだもの（写真ごと。欄が受け取って同じ道で入れ、nil に戻す・2026-11-16 判断 A11）
    @State private var placeChipPicks: [UUID: UploadPlaceStatus.Chip] = [:]
    /// 「変える」で欄に字を打てるようにする合図（写真ごとの回数）
    @State private var placeFocusRequests: [UUID: Int] = [:]
    /// 最近使った撮影地（開いたとき・人が替わったときに読む）
    @State private var recentPlaceNames: [String] = []
    /// 写真の近くの場所（寺、公園、店など）と観光スポットの候補（2026-12-14・`UploadPlaceHintsModel`）
    @StateObject private var placeHints = UploadPlaceHintsModel()
    /// 位置情報の無い写真から見つけた、撮影地の候補（2026-12-26）
    @StateObject private var placeCandidates = UploadPlaceCandidatesModel()
    /// 候補を探す係（画面が出たときに作る。名前の表を持つので、画面ごとに1つ）
    @State private var placeSearch: PlaceCandidateSearch?

    /// 最初から入れておくタグ（今日のテーマの「参加する」から来たとき）。
    /// **入れるだけで、消せる**——決めつけない
    private let initialTag: String?
    /// スポットの画面から開いたときの行き先
    private let initialSpot: UploadSpotTarget?
    /// スポットのページに並ぶ形で1枚上がるたび・全部上がって閉じるときに呼ぶ。
    /// 渡すのは**スポットのページに並ぶ形で上がった枚数**（スポットの画面が
    /// 「投稿しました」を出すか決める）。**何度呼ばれても同じ結果になる受け手に渡す**
    private let onPosted: ((Int) -> Void)?
    /// 最初から並べておく写真（旅の写真からまとめて来たとき・`LibraryTripFlowView`）。
    /// **整えてあるもの**（選ぶ画面が読みながら1枚ずつ `ImagePreparer` に通した）。**一度だけ入れる**
    private let initialPhotos: [ImagePreparer.Prepared]
    /// 非公開で始める（旅の写真から来たとき）。**変えられる**——決めつけない
    private let startPrivate: Bool
    /// 開いたときに一度だけ言うこと（旅の写真のうち読めなかった枚数）
    private let openingNotice: String?
    /// 最初から入れておく、カメラで撮った1枚（投稿のシートの「構図を重ねて撮る」で撮って
    /// 「投稿」を押したとき・2026-10-10）。帯の「追加」→カメラと同じ道（`UploadViewModel.accept(capture:)`）で入れる
    private let initialCaptures: [CameraCapture]
    /// 起動のときの「送れなかった投稿があります」で「続きから」を押して来た。**もう一度尋ねずに戻す**（2026-10-16）
    private let resumeJournal: String?
    /// 下書きの一覧から開いた下書き（`DraftLibrary.Entry.id`・2026-10-29・#400）。尋ねずに戻す
    private let openDraft: String?
    /// 旅の見直しの「1枚ずつ直す」から来た旅（`TripPostPlan`・2026-12-28）
    private let openTrip: TripPostPlan?
    /// 「旅の写真から」で `initialPhotos` を選んだ旅（ほかの入口では nil）
    private let importedTrip: LibraryTrip?

    init(initialTag: String? = nil, spot: UploadSpotTarget? = nil, onPosted: ((Int) -> Void)? = nil,
         initialPhotos: [ImagePreparer.Prepared] = [], startPrivate: Bool = false,
         openingNotice: String? = nil,
         initialCapture: CameraCapture? = nil,
         resumeJournal: String? = nil,
         openDraft: String? = nil,
         openTrip: TripPostPlan? = nil,
         importedTrip: LibraryTrip? = nil,
         resuming: UploadViewModel? = nil,
         initialAlbum: Album? = nil,
         initialGroupId: String? = nil,
         onSaved: ((Photo) -> Void)? = nil,
         onSubmitFinished: (([Photo]) -> Void)? = nil) {
        self.resumeJournal = resumeJournal
        // 送れなかった投稿を開き直した（ホームの輪の「投稿の画面で直す」・案 B2）: 開いたときの問いは出さない
        // （自分の送信の控えを「送れなかった投稿があります」と尋ねて、同じ写真を二重に並べない）
        _askedRestore = State(initialValue: resuming != nil)
        self.openDraft = openDraft
        self.openTrip = openTrip
        self.importedTrip = importedTrip
        // 画面写真の試験だけ: 見本の1枚を選んだ状態で開く（`PreviewSession.opensUploadSample`・Debug のみ。
        // 鍵の無いときは nil で、ふだんの投稿画面は変わらない）
        initialCaptures = initialCapture.map { [$0] } ?? PreviewUploadSample.captures()
        self.initialTag = initialTag
        self.initialSpot = spot
        self.onPosted = onPosted
        self.initialPhotos = initialPhotos
        self.startPrivate = startPrivate
        self.openingNotice = openingNotice
        // AppEnvironment を init で受け取れない（EnvironmentObject は body 以降）
        // ため、ここでは既定の組み立てを使う
        let api = APIClient.app()
        // （`StateObject` の引数は最初の1回だけ評価される。毎回の init でモデルを作らない）
        _model = StateObject(wrappedValue: {
            // 送れなかった投稿を開き直した: 係が持っていた画面のモデル（写真と文）をそのまま使う
            if let resuming { return resuming }
            let model = UploadViewModel.app(api: api)
            // 保存が通った行を外へ渡す（下の「投稿」から開いたときだけ・`TabRouter.notePosted`）
            model.onSaved = onSaved
            // グループの「写真を足す」から来た: 行き先のアルバムを決めて開く（2026-12-11・札 #875 の 6）
            if let initialAlbum { model.preset(album: initialAlbum, groupId: initialGroupId) }
            model.onSubmitFinished = onSubmitFinished
            return model
        }())
    }

    // **画面は段に分け、段の頭を型の境目（`viewTypeBoundary`）で切る**（札 #1068。写真の詳細と同じ形）。
    // 修飾子や部品を足すときは、近い段に入れて `ScreenTypeStackTests` の上限（24）を守る

    /// 写真選びか投稿の画面と、カメラと写真選びを開く段（いちばん内側）
    private var uploadPage: some View {
        Group {
            if auth.isResolving {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if auth.userId == nil {
                SignInView(reason: L("写真を投稿するにはログインしてください", "Sign in to post a photo"),
                           signUpReason: SignUpBenefit.post.signUpReason)
            } else if libraryStage {
                libraryStageView.viewTypeBoundary()
            } else {
                form.viewTypeBoundary()
            }
        }
        .navigationTitle(L("新規投稿", "New post"))
        .navigationBarTitleDisplayMode(.inline)
        // 一覧の段は自分の見出しの行（ガラスの丸の「閉じる」・題・選択）を持つので、上のバーは隠す
        .toolbar(libraryStage && auth.userId != nil ? .hidden : .visible, for: .navigationBar)
        // 題の場所に「旅 日常」（2026-12-31 owner・`PostKindSwitch`）
        .toolbar {
            // 出さないときは部品ごと置かない（空の部品でも、題「新規投稿」が消える）
            if showsKindSwitch {
                ToolbarItem(placement: .principal) { PostKindSwitch(model: model) }
            }
        }
        // 投稿の入口の中なら、一覧を見ている間を知らせる（下の「投稿 | ストーリー」を出す・払って替える）
        .onChange(of: libraryShownForFlow) { _, shown in createFlow?.noteLibrary(shown, from: .post) }
        // カメラと OS の写真選び（「アルバム」・帯の「追加」）は一覧の段と欄の段の両方から開くので、外側に付ける
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { capture in
                model.accept(capture: capture)
            }
            .ignoresSafeArea()
        }
        // **まとめて選べる**（Web の投稿画面と同じ）。一度に扱う数は
        // `maxSelection` まで——1枚ずつ題と説明を書く画面なので、
        // 多すぎるとどれを書いているか見失う
        // **元の形のまま受け取る（`.current`）**（2026-10-16・ストーリーの埋め込みの写真選びと同じ理由）。
        // 既定（`.automatic`）だと写真を JPEG などに作り直し終えるまで選択が知らされず、大きな写真・
        // iCloud の写真ほど長く待たされる。読み込みは `Data` で受けて `ImagePreparer` が整えるので HEIC のままで困らない
        // 選べる数は、印の付かない写真（カメラなど）の分だけ減らす。0 は「上限なし」になるので 1 を切らせない
        // （足せないときは入口を押せなくしてある・`addTile`）
        .photosPicker(isPresented: $showLibrary,
                      selection: $model.pickerItems,
                      maxSelectionCount: max(1, model.pickerLimit),
                      matching: .images,
                      preferredItemEncoding: .current,
                      // **前の選択に印を付けて開く。** 無いと毎回まっさらで開き、
                      // 「追加」が選び直しになる（前の写真と打った題が消える）
                      photoLibrary: .shared())
    }

    /// 開いたときと、見出しのバーの段
    private var uploadLifecycle: some View {
        uploadPage
        .viewTypeBoundary()
        // 開いたときの支度（下書き・送れなかった投稿の問い・最初から入れる写真）。**一覧の段でも欄の段でも走るよう、
        // 画面の外側に付ける**（2026-11-18・案 B1。欄だけに付けると、写真の一覧から始まる回に問いが出ない）
        .onAppear {
            createFlow?.noteLibrary(libraryShownForFlow, from: .post)
            // 「撮影地の位置を付ける」の持ち主（人ごとの値・2026-10-18）。**写真を並べるより先に**——
            // 旅の写真・撮った1枚は下で並べた瞬間に撮影地を引き始める（`UploadViewModel.startPlaceLookup`）
            model.useLocationOwner(auth.userId)
            // 撮影地の候補のチップの「最近使った撮影地」（2026-11-16 判断 A11）
            recentPlaceNames = model.recentPlaceNames()
            // 投稿で「アルバムが無い」と分かったら、端末の控えからも外す
            model.onAlbumGone = { [joined] id in joined.forget(id: id) }
            // 撮影地が写真の近くのスポットを指すかを見る索引（送るときだけ読む・`PlaceCoordsRule`）。
            // **索引の行だけ**（区分の詳細を待つと、遅い通信で2秒の待ちを過ぎて座標を落とす）
            model.fetchSpotIndex = { [spots = environment.spots] in await spots.fetchIndexRows() }
            // 撮影スポットの自動の候補を選ぶ索引（Web と同じ `spot-match.json`・2026-10-31 #425）
            model.fetchSpotMatchIndex = { [spots = environment.spots] in await spots.fetchMatchIndex() }
            // **今日のテーマから来たときだけ、一度だけ。** 既に何か打っていれば触らない。
            // 選択画面などから戻ると onAppear はまた呼ばれるので、印が無いと
            // 利用者が空にしたタグがまた入る（印は model が持つ・送ったあとの reset で下ろす）
            // 送れなかったテーマの投稿を開き直した画面は、テーマを渡されない。テーマの投稿のままにする（公開範囲を覚えない・`usesOwnAudience`）
            if let initialTag { model.initialTag = initialTag }
            model.applyInitialTag()
            // 観光スポットの行き先は**一度だけ入れる**（外したあとに戻さない）。旅の写真と「非公開で始める」も一度だけ
            // （印は model が持つ）。行き先は写真より先に入れる（`UploadViewModel.applyOpening`・2026-11-29）
            let openingSpot = appliedInitialSpot ? nil : initialSpot
            if openingSpot != nil { appliedInitialSpot = true }
            model.applyOpening(spot: openingSpot, photos: initialPhotos, startPrivate: startPrivate, notice: openingNotice)
            // 「旅の写真から」で同じ旅の残りを載せるなら、前に載せた一冊へ足す（2026-12-28）。ほかのアプリからの共有や、
            // グループのアルバムへ足す回は `importedTrip` を渡さないので、前の旅の束に混ざらない
            if model.groupId == nil, let importedTrip,
               let book = TripDraftShelf.shared.groupToContinue(importedTrip, for: auth.userId) {
                model.joinTripBook(book)
            }
            // 旅の写真から来たら「詳しい設定」を開いて始める（2026-12-21・公開で始めるので、公開範囲の行を畳んだまま送らせない）。
            // 一度だけ（本人が畳んだあと、曲やアルバムの画面から戻っても開き直さない）
            if !openedDetailsForTrip, UploadDetails.opensAtStart(fromTripImport: model.fromTripImport) {
                openedDetailsForTrip = true
                showsDetails = true
            }
            // 撮った1枚も一度だけ（外したあとに戻さない）
            if !initialCaptures.isEmpty, !appliedInitialCapture {
                appliedInitialCapture = true
                initialCaptures.forEach(model.accept(capture:))
            }
            // 端末の下書き（人ごと・2026-10-11）。開いたときに一度だけ尋ねる
            // 持ち主は**開いたときの人に決める**（途中で人が替わったら、下の onChange が外す）
            // 2026-10-29（#400）: この画面の下書きは**新しい1件**（保存するまで記録は無い）。
            // 一覧から開いた回はその1件（下の `openEntry`）
            if model.drafts == nil { model.drafts = UploadDraftStore(slot: .entry(UUID().uuidString)) }
            if !askedRestore { model.draftOwner = auth.userId }
            // 前に選んだ公開範囲で始める。旅の写真、テーマ、グループの行き先（上で入れた）を見てから
            model.startAudience()
            refreshDraftCount()
            prepareDraftsOnce()
            // 旅の見直しの「1枚ずつ直す」から来た旅（一度だけ）
            if let openTrip, !openedTrip {
                openedTrip = true
                loadDraft(openTrip)
            }
        }
        // **閉じる口を置く。** シートで出しているので、下に払う以外の
        // 出口が無いと戻れないと思う人が出る
        // 2026-11-14（#188・点検「直すべき 2」）: 「投稿する」は**下の主ボタン**（`submitBar`・板の投稿画面
        // `project/Upload.dc.html`）。右上の真鍮の字はやめた（親指からいちばん遠い角。板は上のバーの右を空ける）。
        // 前の判断「板 22: 右に真鍮の『投稿する』（下の大きいボタンはやめる）」は、今の板で覆った（`UploadSubmitBar` の注記）
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                // 🔴 **書きかけを黙って捨てない**（2026-09-30）。選んだ写真と書いた題・説明が
                // 確認なしで消えていた。写真を選び始めたら一度聞く（旅行プランの日程と同じ判断）
                // v2 Upload・Components 04「シート · 左に『キャンセル』/右に確定（真鍮の字）」。
                // 以前は ×。動き（書きかけがあれば確かめる）は同じ
                Button {
                    attemptClose()
                } label: {
                    Text(Labels.Common.cancel)
                        .font(.body)
                        .foregroundStyle(WebTheme.text2)
                }
                .accessibilityLabel(Labels.Common.cancel)
                // 🔴 **送っている間は閉じさせない。** 閉じても送信は裏で続き、
                // 残りの写真が公開され、失敗の知らせは閉じた画面に書かれていた。
                // 途中でやめるのは送信中の「やめる」（`model.cancel()`）
                .disabled(model.isWorking)
            }
        }
        // 🔴 **人が替わったら、この画面の書きかけを誰の下書きにも保存しない**（前の人の写真が
        // 次の人の下書きに入る）。下書きは人ごと（`UploadDraftStore`）。開いた時にまだ人が分かっていなかった
        // （起動直後の確認中・ログインの前）なら、分かった人を持ち主にする（`UploadViewModel.noteSignedInUser`・2026-12-01）
        .onChange(of: auth.userId) { _, id in
            model.noteSignedInUser(id)
            // 「撮影地の位置を付ける」も次の人の値に替える（前の人の値を使わない・2026-10-18）
            model.useLocationOwner(id)
            model.startAudience()
            recentPlaceNames = model.recentPlaceNames()
            // 開いた時にまだ人が分かっていなかった回は、ここで下書きの支度をする
            refreshDraftCount()
            prepareDraftsOnce()
        }
    }

    var body: some View {
        // UI テストのときだけ: body の評価を数える（`PerfTimeline`・札 #594 の下調べ。無効なら何もしない）
        let _ = PerfTimeline.shared.count("body.upload")
        uploadLifecycle
        .viewTypeBoundary()
        .photoSaveNotice(.camera)
        // 書きかけがある間は、下へ払っても閉じず、**左上の「キャンセル」と同じ閉じる確認を出す**
        // （2026-11-14・#188・点検「直すべき 1」。前は跳ね返るだけで何も言わなかった）。送っている間は止めるだけ
        .sheetSwipeGuard(SheetSwipe.from(leave)) { attemptClose() }
        // 2026-10-11: **「下書きに保存」を足した**（端末に残す・`UploadDraftStore`）。以前は
        // 「投稿をやめる」「書き続ける」の2択で、閉じると選んだ写真と題・説明が全部消えていた。
        // 保存できないとき（読み込み中・送りかけ）は出さずに理由を言う（`UploadDraftRules.closeDialog`）
        //
        // 2026-10-29（#400「下書きを複数持つ」）: **下書きから開いた回**は「この下書きを更新」（先頭・既定）／
        // 「別の下書きとして保存」／「変更を残さずに閉じる」。**新しい投稿で下書きがいっぱい**なら保存を出さず
        // 「下書きを整理する」へ（黙って古いものを消して保存しない）。新しい投稿は前の3択のまま
        .confirmationDialog(closeTitle, isPresented: $confirmDiscard, titleVisibility: .visible) {
            if closeChoice == .update {
                Button(DraftsText.update) { saveDraftAndClose(update: true) }
                if !DraftLibrary.isFull(count: draftCount) {
                    Button(DraftsText.saveAsNew) { saveAsNewDraftAndClose() }
                }
                Button(DraftsText.closeWithoutChanges, role: .destructive) { stopPosting() }
            } else if closeChoice == .full {
                Button(DraftsText.tidy) { openDraftList(tidying: true) }
                Button(L("投稿をやめる", "Stop posting"), role: .destructive) { stopPosting() }
            } else {
                if closeDialog.canSave {
                    Button(L("下書きに保存", "Save draft")) { saveDraftAndClose() }
                }
                Button(L("投稿をやめる", "Stop posting"), role: .destructive) { stopPosting() }
            }
            Button(L("書き続ける", "Keep editing"), role: .cancel) { }
        } message: {
            Text(closeMessage)
        }
        // 下書きの一覧（上の「下書き n ›」・いっぱいのときの「下書きを整理する」）
        // 削除を本当に済ませた（一覧を閉じた・約6秒たった）ら件数を読み直す。閉じたときの読み直しが削除より
        // 先に走ると、いっぱいのまま残った（2回目の見直し）
        .onChange(of: draftLibrary.revision) { _, _ in refreshDraftCount() }
        .sheet(isPresented: $showDrafts, onDismiss: refreshDraftCount) {
            NavigationStack {
                DraftsView(presentation: .sheet, tidying: tidyingDrafts,
                           onOpen: { entry in openFromList(entry) },
                           // 写真がまだ無ければ、閉じた所が写真の一覧（2026-11-18・案 B1）
                           onChoosePhotos: { showDrafts = false })
            }
        }
        // 開いたときに一度だけ。黙って戻すと、新しく投稿しに来た人が前の写真に驚く（ストーリーと同じ）
        .alert(L("下書きを続けますか？", "Continue your draft?"), isPresented: $showRestore) {
            Button(L("続きから", "Continue")) { restoreDraft() }
            Button(L("下書きを削除", "Delete draft"), role: .destructive) {
                model.discardDraft()
            }
        } message: {
            Text(L("この端末に保存した下書きがあります。続きから編集できます。",
                   "You have a draft saved on this device. You can pick up where you left off."))
        }
        // 🔴 **アプリが途中で終了した書きかけ**（2026-10-16）。裏に回ったときに黙って残した分
        // （`autoSaveDraft`）。本人の下書きとは別の枠なので、別に尋ねる
        .alert(L("書きかけの続きがあります", "Pick up where you left off?"), isPresented: $showRestoreAuto) {
            Button(L("続きから", "Continue")) { restoreDraft(from: .auto) }
            Button(L("削除", "Delete"), role: .destructive) {
                model.discardAutoDraft()
            }
        } message: {
            Text(L("前回、投稿の途中でアプリが終了しました。続きから編集できます。",
                   "The app closed while you were writing a post. You can pick up where you left off."))
        }
        // 🔴 **送れなかった投稿**（送信の控え・古い順に1件ずつ・2026-10-16）。残りは次に開いたとき
        .alert(L("送れなかった投稿があります", "A post didn\u{2019}t finish sending"),
               isPresented: Binding(get: { askingJournal != nil }, set: { if !$0 { askingJournal = nil } }),
               presenting: askingJournal) { id in
            Button(L("続きから", "Continue")) { restoreDraft(from: .send(id)) }
            Button(L("削除", "Delete"), role: .destructive) {
                if let owner = model.draftOwner { model.drafts?.sibling(.send(id)).clear(for: owner) }
            }
            // 「あとで」は控えに触らない（次に開いたとき・次の起動でまた尋ねる。起動時の知らせと同じ形）
            Button(L("あとで", "Later"), role: .cancel) { }
        } message: { _ in
            Text(L("送り終える前にアプリが終了した投稿です。続きから送り直せます。",
                   "This post didn\u{2019}t finish sending before the app closed. You can send it again."))
        }
        // 裏に回ったら書きかけを黙って残す（OS にアプリを終了されても消えない・2026-10-16）。
        // 裏の猶予は**裏に回ったこの瞬間に**取る（Task が走るのを待つと、その前に止められうる）
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                let window = BackgroundWindow(name: "upload-autosave")
                Task {
                    await model.autoSaveDraft()
                    window.end()
                }
            }
        }
        // 2026-11-18 判断（案 B2「投稿を送る」・owner 採用）: 「投稿する」で画面を閉じ、裏の係（`PostUploadCenter`）が送る。
        // 上がった知らせ（「投稿しました　カードにする」）・失敗の知らせ・触覚・観光スポットの頁への枚数・共有カードは係が出す。
        // 前は送り終えるまでこの画面で待ち、送ったあと共有カードを毎回画面いっぱいに出していた（1.1.83 の決めを置き換えた）
    }

    /// 閉じようとしたときの扱い（左上の「キャンセル」と下へ払うで同じ・`UploadDraftRules.leave`）
    private var leave: UnsavedLeave {
        UploadDraftRules.leave(hasDraft: model.hasDraft, isWorking: model.isWorking)
    }

    /// 閉じる。撮影地の候補のために、まだ送っていない写真を AI に見せない（投稿したあと、やめたあとに送らない）
    private func close() {
        placeCandidates.close()
        dismiss()
    }

    /// 「投稿する」（下の帯・プレビューの中・「n枚目からもう一度」）。**裏の係に渡して、すぐ閉じる**（2026-11-18・案 B2）。
    /// 渡せない（読み込み中・写真が無い・もう送っている）ときは閉じない。写真と文は係が持ち、失敗しても消さない
    private func sendInBackground() {
        guard PostUploadCenter.shared.start(model, onPosted: onPosted) else {
            // 送れる形なのに受けなかった: 持ち主がいまの人でない（途中でログインし直した）。黙って止まらない
            if model.canSubmit {
                model.errorMessage = L("ログインしている人が替わりました。この投稿は前の人のものなので送れません",
                                       "A different account is signed in. This post belongs to the previous account.")
            }
            return
        }
        close()
    }

    /// 左上の「キャンセル」と、書きかけのまま下へ払ったとき（`sheetSwipeGuard`）の同じ手。
    /// 書きかけがあれば閉じる確認、無ければ片づけて閉じる。送っている間は何もしない（「キャンセル」も押せない）
    private func attemptClose() {
        switch leave {
        case .confirm:
            confirmDiscard = true
        case .now:
            // 中身が無くなった自動の書きかけ・この画面の控えを片づけてから閉じる（モデルの注記）
            model.closeWithoutDraft()
            close()
        case .wait:
            break
        }
    }

    /// 閉じる確認の中身（`UploadDraftRules.closeDialog`）。下書きは何件でも持てるので「置き換わります」は
    /// 言わない（`replacesOther: false`・#400）
    private var closeDialog: UploadDraftRules.CloseDialog {
        UploadDraftRules.closeDialog(block: model.draftSaveBlock,
                                     replacesOther: false,
                                     restored: model.restoredDraft,
                                     unsure: model.hasUnsureDraftPhotos,
                                     draftCount: draftCount,
                                     onlyUnreadable: model.hasOnlyUnreadable)
    }

    /// 閉じるときの選び方（`UploadDraftRules.closeChoice`・#400）
    private var closeChoice: UploadDraftRules.CloseChoice {
        UploadDraftRules.closeChoice(block: model.draftSaveBlock, openedDraft: model.restoredDraft,
                                     full: DraftLibrary.isFull(count: draftCount))
    }

    private var closeTitle: String {
        switch closeChoice {
        case .update: return DraftsText.updateTitle
        case .full: return DraftsText.fullTitle
        case .standard: return closeDialog.title
        }
    }

    private var closeMessage: String {
        switch closeChoice {
        case .update:
            return model.hasUnsureDraftPhotos
                ? DraftsText.updateMessage + L("届いたか分からない写真は、二重に投稿しないよう下書きから外します。",
                                               " Photos that may have already been sent are taken out of the draft so they aren't posted twice.")
                : DraftsText.updateMessage
        case .full: return DraftsText.fullMessage(megabytes: draftMegabytes)
        case .standard: return closeDialog.message
        }
    }

    /// 「投稿をやめる」「変更を残さずに閉じる」。開いていた下書きは残る（この回の変更だけ残さない）
    private func stopPosting() {
        // 閉じる確認で「下書きから外します」と言うので、閉じた時点で外す（モデルの注記）
        model.dropUnsureDraftPhotos()
        // やめると決めたので、黙って残した書きかけ・この画面の送信の控えも消す（次に開いて尋ねない）
        model.discardAutoDraft()
        model.discardJournal()
        close()
    }

    /// 圏外の「下書きに保存」を出してよいか。閉じる確認と同じ決まり（いっぱい・読み込み中・送りかけなら出さない）
    private var offlineCanSaveDraft: Bool {
        switch closeChoice {
        case .update: return true
        case .full: return false
        default: return closeDialog.canSave
        }
    }

    /// 失敗・圏外の一言（危険の色・13pt・丸に！の印・DesignSystem 06）
    private func alertLine(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
            Image(systemName: "exclamationmark.circle")
                .accessibilityHidden(true)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(JPFont.footnote)
        .foregroundStyle(WebTheme.danger)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 「下書きに保存」「この下書きを更新」。**書けたときだけ閉じる**（書けなければ上に知らせを出して残る）
    private func saveDraftAndClose(update: Bool = false) {
        if model.saveDraft() {
            draftLibrary.noteChanged()
            toasts.show(update ? DraftsText.updatedToast : DraftsText.savedToast)
            close()
        } else {
            model.errorMessage = L("下書きを保存できませんでした（端末の空き容量を確かめてください）",
                                   "Couldn't save the draft. Check your device's free space.")
        }
    }

    /// 「別の下書きとして保存」（開いていた下書きはそのまま残す）
    private func saveAsNewDraftAndClose() {
        if model.saveDraftAsNew() {
            draftLibrary.noteChanged()
            toasts.show(DraftsText.savedAsNewToast)
            close()
        } else {
            model.errorMessage = L("下書きを保存できませんでした（端末の空き容量を確かめてください）",
                                   "Couldn't save the draft. Check your device's free space.")
        }
    }

    /// 開いたときの下書きの支度（尋ねる・戻す・書きかけの枠を持つ）。**誰か分かってから一度だけ**
    /// （`UploadDraftRules.openPlan`。起動直後の確認中に開いた回は、人が分かったときに走る）
    private func prepareDraftsOnce() {
        let userId = auth.userId
        let opensWithContent = !initialPhotos.isEmpty || !initialCaptures.isEmpty
            || initialTag != nil || initialSpot != nil || openDraft != nil || openTrip != nil
        // 送れなかった投稿（控え・古い順に1件）→ アプリが途中で終了した書きかけ
        let autoStore = UploadDraftStore(slot: .auto)
        // 裏の係が送っている・送れずに持っている投稿の控えは尋ねない（二重に送らない・2026-11-18 案 B2）
        let journalIds = PostUploadCenter.askable(
            userId.map { id in model.drafts?.journals(for: id).map(\.id) ?? [] } ?? [],
            held: PostUploadCenter.shared.heldJournalIds)
        guard let plan = UploadDraftRules.openPlan(signedIn: userId != nil, journalIds: journalIds,
                                                   hasAutoDraft: userId.flatMap { autoStore.draft(for: $0) } != nil,
                                                   opensWithContent: opensWithContent, alreadyAsked: askedRestore,
                                                   resumeJournal: resumeJournal) else { return }
        // 🔴 尋ねていない書きかけには触らない（`ownsAutoSlot`）。触らない回は書きかけの枠を渡さない
        // （送信の控えは投稿ごとの別の枠なので、この回も必ず書く）
        if plan.ownsAutoSlot { model.autoDrafts = autoStore }
        switch plan.action {
        case .resumeJournal(let id): restoreDraft(from: .send(id))
        case .askJournal(let id): askingJournal = id
        case .askAuto: showRestoreAuto = true
        case .askSaved: showRestore = true
        case .none: break
        }
        // 一覧から開いた下書き（一度だけ）
        if let openDraft {
            if openDraft == DraftLibrary.autoPostId {
                if model.autoDrafts == nil { model.autoDrafts = autoStore }
                restoreDraft(from: .auto)
            } else {
                openEntry(openDraft)
            }
        }
        askedRestore = true
    }

    /// 件数を読み直す（上の入口・閉じる確認の「いま n / 20件」・いっぱいか）
    private func refreshDraftCount() {
        guard let userId = auth.userId else {
            draftCount = 0
            shownDraftCount = 0
            return
        }
        draftCount = draftLibrary.count(for: userId)
        shownDraftCount = draftLibrary.shownCount(for: userId)
        draftMegabytes = DraftLibrary.megabytes(draftLibrary.entries(for: userId))
    }

    /// 下書きの一覧を開く（上の「下書き n ›」・いっぱいのときの「下書きを整理する」）
    private func openDraftList(tidying: Bool) {
        tidyingDrafts = tidying
        Task {
            // 確認のダイアログが閉じきってから出す（閉じる途中に重ねると出ないことがある）
            if tidying { try? await Task.sleep(nanoseconds: 350_000_000) }
            showDrafts = true
        }
    }

    /// 一覧で選んだ下書きを開く。投稿はこの画面に戻す。**ストーリーはこの画面を閉じてストーリーの画面へ渡す**
    /// （入口は写真がまだ無いときだけ出すので、閉じても失うものは無い）
    private func openFromList(_ entry: DraftLibrary.Entry) {
        showDrafts = false
        guard entry.kind == .post else {
            TabRouter.shared.openDraft(entry)
            model.closeWithoutDraft()
            close()
            return
        }
        Task {
            // 一覧が閉じきってから戻す
            try? await Task.sleep(nanoseconds: 350_000_000)
            if entry.id == DraftLibrary.autoPostId {
                if model.autoDrafts == nil { model.autoDrafts = UploadDraftStore(slot: .auto) }
                restoreDraft(from: .auto)
            } else {
                openEntry(entry.id)
            }
        }
    }

    /// 一覧から選んだ下書きを開く。**戻せなくても下書きは消さない**（一覧に残り、そこで削除を選べる）
    private func openEntry(_ id: String) {
        openingRestore = true
        Task {
            defer { openingRestore = false }
            guard await model.openEntry(id) else {
                if model.errorMessage == nil {
                    model.errorMessage = L("下書きの写真を読み込めませんでした", "Couldn't load the draft's photos")
                }
                return
            }
        }
    }

    /// 「続ける」。画像が読めなければ何も戻さず、そう言う（選ぶ画面を開く）
    private func restoreDraft(from slot: UploadDraftStore.Slot = .saved) {
        openingRestore = true
        Task {
            defer { openingRestore = false }
            guard await model.restoreDraft(from: slot) else {
                // 戻せる写真が無かった（届いたか分からない写真だけだった）ときは、モデルがもう知らせている
                if model.errorMessage == nil {
                    switch slot {
                    case .saved: model.discardDraft()
                    // 一覧から開いた下書きは消さない（一覧が「読めない写真」を知らせて選ばせる・#400）
                    case .entry: break
                    case .auto: model.discardAutoDraft()
                    case .send:
                        if let owner = model.draftOwner { model.drafts?.sibling(slot).clear(for: owner) }
                    }
                    model.errorMessage = L("下書きの写真を読み込めませんでした", "Couldn't load the draft's photos")
                }
                // 戻せなければ、写真の一覧の段に戻る（前は 0.9 秒待って OS の写真選びを開いた・2026-11-18 案 B1）
                return
            }
        }
    }

    /// **段ごとに割ってある。** 一本の長い式にすると、Swift の型検査が
    /// 現実的な時間で終わらなくなることがある
    /// （"unable to type-check this expression in reasonable time"）。
    /// 落ちたときに、どの段かがすぐ分かる利点もある。
    /// どのスポットの写真として上げるか。**外せる**（普通の投稿に戻る）。
    /// 撮影地は写真ごとに直せるが、スポットの紐付けは全部の写真に同じものが付く
    private func spotBanner(_ spot: UploadSpotTarget) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "mappin.and.ellipse")
                .foregroundStyle(WebTheme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("観光スポットの写真として投稿", "Posting to a photo spot"))
                    .font(.caption)
                    .foregroundStyle(WebTheme.text2)
                Text(spot.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                model.removeSpot()
            } label: {
                Text(L("外す", "Remove"))
                    .font(.footnote)
                    .foregroundStyle(WebTheme.muted)
                    .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // 送っている間は外せない——送信は1枚ごとに `spot` を読むので、束の途中で紐付けが割れる
            .disabled(model.isWorking)
            .accessibilityLabel(L("観光スポットを外す", "Remove the sightseeing spot"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(WebTheme.surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(WebTheme.border, lineWidth: 1))
    }

    /// 知らせ（`form` の VStack の上限 10 を超えないよう、ひとまとめ）
    @ViewBuilder
    private var topBlock: some View {
        progressAndErrors
    }

    /// 上の「下書き n ›」（件数バッジは真鍮＋墨＋黒の縁・黒地の上）
    private var draftsEntryRow: some View {
        Button { openDraftList(tidying: false) } label: {
            HStack(spacing: 10) {
                Image(systemName: "square.and.pencil")
                    .font(.body)
                    .foregroundStyle(WebTheme.text2)
                    .accessibilityHidden(true)
                Text(DraftsText.title)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                CountBadge(count: shownDraftCount)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            // 2026-11-12 判断（案 02）: 札の行（地・縁・角 16・高さ 52）にして、大きな2枚の枠の下に置く
            .padding(.horizontal, 14)
            .frame(minHeight: JPHeight.row)
            .jpCardFace()
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
            .contentShape(RoundedRectangle(cornerRadius: JPRadius.l))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(DraftsText.entryAccessibility(shownDraftCount))
        .accessibilityIdentifier("upload.drafts")
    }

    /// 案内・帯・「写真を編集」・一言。**ひとまとめにしてある**——`form` の VStack に直に並べると
    /// 10 個を超えて型検査が通らない（ViewBuilder の上限）
    @ViewBuilder
    private var photosBlock: some View {
        if hint.isShown { editHint }
        // 2026-11-12 判断（1.1.83・案「投稿まわりのデザイン」02）: 写真がまだ無いとき（選ぶ画面を閉じた）は
        // 大きな2枚の枠「写真を選ぶ」「撮る」。「追加」→ メニューの2手を1手にする
        if model.items.isEmpty && !model.isLoadingPicked {
            emptyPickers.viewTypeBoundary()
            // 下書きの入口（「下書き n ›」・2026-10-29・#400）。**写真がまだ無いときだけ**——並べた写真を
            // 残したまま別の下書きを開くと、今の書きかけが行き場を失う。2026-11-12: 大きな枠の下へ（案 02）
            if !model.isWorking && !model.isRestoringDraft && shownDraftCount > 0 {
                draftsEntryRow.viewTypeBoundary()
            }
        } else {
            // 2026-11-16 判断（使い勝手の見直し A11）: 帯の下の色の編集のボタンはやめ、編集の入口は写真の札の「編集」1つ
            // （同じ画面を開く入口が2つ重なっていた。札は常に見える・`UploadEditEntry.thumbTag`。写真を選んだ直後は
            // 一度だけ「写真を押すと編集できます」・`editHint`）
            strip.viewTypeBoundary()
            UploadLookBar(model: model)
        }
    }

    /// 写真がまだ無いときの「写真を選ぶ」「撮る」（案 02 の 120×150・真鍮の点線と字＝「追加」と同じ扱い）
    private var emptyPickers: some View {
        HStack(spacing: UploadStripLayout.spacing) {
            emptyPicker(symbol: "plus", title: L("写真を選ぶ", "Choose photos"), action: openLibrary)
                .accessibilityIdentifier("upload.add")
            if CameraPicker.isAvailable {
                emptyPicker(symbol: "camera", title: L("撮る", "Take"), action: { showCamera = true })
                    .accessibilityIdentifier("upload.camera")
            }
        }
        // 🔴 送っている間・下書きを戻している間は足させない（`addTile` と同じ）
        .disabled(model.isWorking || model.isRestoringDraft)
    }

    private func emptyPicker(symbol: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: JPSpace.xxs) {
                Image(systemName: symbol).font(.system(size: 28, weight: .light))
                Text(title).font(JPFont.footnote)
            }
            .foregroundStyle(WebTheme.accent)
            .frame(width: UploadStripLayout.emptyTileWidth, height: UploadStripLayout.emptyTileHeight)
            .overlay(RoundedRectangle(cornerRadius: JPRadius.field)
                .strokeBorder(WebTheme.accent.opacity(UploadStripLayout.addBorderOpacity),
                              style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
            .contentShape(RoundedRectangle(cornerRadius: JPRadius.field))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 写真の一覧の段（2026-11-18 判断・案 B1「投稿の入口」・owner 採用）

    /// 写真の一覧の段を出すか（`UploadDetails.showsLibraryStage`）。写真がまだ無く、戻している・撮った1枚を整えている・
    /// 送っている・最初から入れる写真を待っている間でなければ、欄の代わりに一覧
    private var libraryStage: Bool {
        UploadDetails.showsLibraryStage(
            hasPhotos: !model.items.isEmpty,
            restoring: model.isRestoringDraft || openingRestore,
            preparingCaptures: model.preparingCaptures,
            isWorking: model.isWorking,
            awaitingInitial: !askedRestore && (!initialPhotos.isEmpty || !initialCaptures.isEmpty
                                               || openDraft != nil || resumeJournal != nil))
    }

    /// 上に「旅 日常」を出すか。旅の写真、観光スポット、今週のお題から来た投稿では出さない（`mayChooseKind`）
    private var showsKindSwitch: Bool {
        auth.userId != nil && !libraryStage
            && (model.isDaily || (daily.isAvailable && model.mayChooseKind && importedTrip == nil))
    }

    /// 投稿の入口に「一覧を見ている」と知らせる値（ログインの画面も一覧と同じに扱う——どちらの切り替えでもログインが要る）
    private var libraryShownForFlow: Bool {
        auth.userId == nil || libraryStage
    }

    /// 写真を選んでいる最中か（この間は「投稿 | ストーリー」を出さず、ほかの入口も押せない。替えると選んだ写真が全部消える）
    private var pickingPhotos: Bool {
        guard auth.userId != nil, libraryStage else { return false }
        return CreateFlowRules.picking(marking: libraryGridShown ? librarySelecting : (!systemPicks.isEmpty || startingSystemPicks),
                                       loading: model.isLoadingPicked, singleTap: loadingAssetId != nil)
    }

    /// 一覧の段。上に見出しの行（閉じる・新規投稿・アルバム・選択）、入口のチップ（旅の写真から・下書き）、
    /// 許可の段に合わせて一覧か埋め込みの写真選び、下に知らせと「次へ（N枚）」
    private var libraryStageView: some View {
        VStack(spacing: 0) {
            LibraryPickHeader(title: CreateFlowRules.title(.post),
                              onClose: { attemptClose() },
                              selecting: librarySelecting,
                              // 許可が無い段（埋め込みの写真選び）では「選択」を出さない（写真選びが印を付ける）
                              onToggleSelect: libraryGridShown ? {
                                  librarySelecting.toggle()
                                  if !librarySelecting { libraryMarked = [] }
                              } : nil,
                              onAlbums: libraryGridShown ? { openLibrary() } : nil,
                              busy: model.isLoadingPicked,
                              idPrefix: "post.library",
                              selectHint: L("何枚かに印を付けて、まとめて投稿します", "Mark several to post them together"))
            if let spot = model.spot {
                spotBanner(spot).viewTypeBoundary()
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            LibraryEntryChips(entries: CreateFlowRules.entries(inCreateFlow: createFlow != nil,
                                                               tripDrafts: tripDrafts.count, drafts: shownDraftCount),
                              onTrip: { chooseFlowEntry(.trip) },
                              tripDrafts: tripDrafts,
                              onTripDraft: { if !model.isLoadingPicked { reviewingDraft = $0 } },
                              onDrafts: { openDraftList(tidying: false) },
                              enabled: !pickingPhotos)
            switch libraryFeed.content {
            case .grid(let limited):
                if limited {
                    LibraryAccessRows.limited(idPrefix: "post.library") {
                        Task { await libraryFeed.addAllowedPhotos() }
                    }
                        .viewTypeBoundary()
                }
                LibraryGrid(items: libraryFeed.items, order: libraryFeed.order, loaded: libraryFeed.loaded,
                            selecting: librarySelecting, marked: libraryMarked,
                            loadingId: loadingAssetId, loading: model.isLoadingPicked,
                            limit: UploadViewModel.maxSelection,
                            idPrefix: "post.library",
                            cameraHint: L("撮った1枚から、そのまま投稿します。", "Take a photo and post it right away."),
                            cameraAvailable: CameraPicker.isAvailable,
                            onCamera: { showCamera = true },
                            onComposition: createFlow != nil && CameraPicker.isAvailable
                                ? { chooseFlowEntry(.composition) } : nil,
                            onOrder: { libraryFeed.sort(by: $0) },
                            onTap: tapLibraryItem,
                            onSweep: { librarySelecting = true; libraryMarked = $0 })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .systemPicker(let offer):
                if let offer {
                    LibraryAccessRows.offer(offer, idPrefix: "post.library", enabled: !pickingPhotos,
                                            onAsk: { Task { await libraryFeed.requestAccess() } },
                                            onSettings: {
                                                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                                            })
                        .viewTypeBoundary()
                }
                // 許可の無い人は前の写真選び（許可が要らない・埋め込み）。選んだ順に「次へ（N枚）」で読み込む
                PhotosPicker(selection: $systemPicks,
                             maxSelectionCount: UploadViewModel.maxSelection,
                             selectionBehavior: .continuousAndOrdered,
                             matching: .images,
                             preferredItemEncoding: .current) {
                    Text(L("写真を選ぶ", "Choose photos"))
                }
                .photosPickerStyle(.inline)
                .photosPickerDisabledCapabilities(.selectionActions)
                .photosPickerAccessoryVisibility(.hidden, edges: .all)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            libraryFooter.viewTypeBoundary()
        }
        .viewTypeBoundary()
        .background { WebTheme.background.ignoresSafeArea() }
        .modifier(CreateFlowPickingNote(picking: pickingPhotos, sender: .post))
        .modifier(TripDraftWatch(active: createFlow != nil, userId: auth.userId, drafts: $tripDrafts))
        // 旅の下書きの見直し（ホームの札と同じ画面）。戻れば写真の一覧、「1枚ずつ直す」ならこの画面の欄へ
        .fullScreenCover(item: $reviewingDraft, onDismiss: reviewClosed) { draft in
            TripDraftReviewView(trip: draft.trip, name: draft.name,
                                mode: .post(onEdit: { pickedDraft = $0 }, onStarted: { tripStarted = true }))
        }
        // 許可の段は開くたび・設定から戻ったたびに読み直す
        .onAppear { libraryFeed.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { libraryFeed.refresh() }
        }
        // 埋め込みの写真選びで付けた印は、一覧に替わったら持ち越さない
        .onChange(of: libraryFeed.content) { _, content in
            if case .grid = content { systemPicks = [] }
        }
    }

    /// 一覧（自前の格子）を出している段か（許可が「すべて」か「一部」）
    private var libraryGridShown: Bool {
        if case .grid = libraryFeed.content { return true }
        return false
    }

    /// 一覧の段の下（知らせと、「選択」の間・埋め込みの写真選びで選んだときの白い「次へ（N枚）」）
    @ViewBuilder
    private var libraryFooter: some View {
        let picked = libraryGridShown ? libraryMarked.count : systemPicks.count
        let showsNext = libraryGridShown ? librarySelecting : !systemPicks.isEmpty
        let next = StorySimpleRules.nextButton(selected: picked, loading: model.isLoadingPicked)
        let message = model.errorMessage
        // OS の写真選び（アルバム・埋め込み）から読んでいる間は、どのマスにも丸が出ないので下に出す。
        // マスの丸が出ていても、iCloud から落としている間は遅い理由を下に言う（2026-12-01）
        let loadingElsewhere = model.isLoadingPicked && (loadingAssetId == nil || model.loadingFromCloud) && !showsNext
        if message != nil || showsNext || loadingElsewhere || model.canStopLoading {
            VStack(spacing: 10) {
                if let message {
                    alertLine(message)
                }
                // 旅の下書きの写真が1枚も読めなかった。選んだ写真と旅のまま読み直す
                if let draft = model.unreadDraft {
                    retryUnreadableButton { loadDraft(draft) }.viewTypeBoundary()
                }
                if loadingElsewhere {
                    PhotoLoadingRow(progress: model.loadProgress, fromCloud: model.loadingFromCloud)
                        .frame(minHeight: WebTheme.minTapTarget)
                }
                // 読み込み中はいつでもやめられる（全部が iCloud にあって圏外だと、60 秒×枚数待つことになる）
                if model.canStopLoading { stopLoadingButton }
                if showsNext {
                    Button {
                        if libraryGridShown {
                            // 選んだ順に読む。読み終えたら「選択」を下ろす。途中でやめた回は印を残す
                            // （一覧の段に戻ったとき、同じ写真を選び直しやすい・2026-12-02 確かめ役の指摘）
                            let ids = libraryMarked
                            Task {
                                guard await model.loadLibraryAssets(ids) else { return }
                                librarySelecting = false
                                libraryMarked = []
                            }
                        } else {
                            // 埋め込みの写真選びの分は、今の読み込みの道（`pickerItems`）へ渡す
                            // 読み込みは次の回に始まる。それまで「投稿 | ストーリー」を一瞬出さない
                            startingSystemPicks = true
                            model.pickerItems = systemPicks
                            systemPicks = []
                            Task { startingSystemPicks = false }
                        }
                    } label: {
                        Group {
                            if model.isLoadingPicked {
                                ProgressView().tint(WebTheme.accentText)
                            } else {
                                Text(next.title)
                            }
                        }
                        // 写真のある画面の主ボタン（白・50）
                        .jpPillButton(.main(onPhoto: true))
                        .opacity(next.enabled || model.isLoadingPicked ? 1 : UploadSubmitBar.disabledOpacity)
                        .accessibilityLabel(next.title)
                    }
                    .buttonStyle(.plain)
                    .disabled(!next.enabled)
                    .accessibilityIdentifier("post.library.next")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 8)
        }
    }

    /// マスを押した。ふだんは**そのまま読み込んで欄の段へ**（投稿 → 写真 → 投稿する）。「選択」の間は印を付ける・外す
    private func tapLibraryItem(_ item: StoryLibraryRules.Item) {
        switch StoryLibraryRules.tapAction(selecting: librarySelecting,
                                           isMarked: libraryMarked.contains(item.id),
                                           markedCount: libraryMarked.count, loading: model.isLoadingPicked,
                                           limit: UploadViewModel.maxSelection) {
        case .open:
            loadingAssetId = item.id
            Task {
                await model.loadLibraryAssets([item.id])
                loadingAssetId = nil
            }
        case .toggle:
            libraryMarked = StoryLibraryRules.toggled(libraryMarked, id: item.id, limit: UploadViewModel.maxSelection)
        case .ignore:
            break
        }
    }

    /// 見直しが閉じきった。そのまま投稿したなら、この画面も閉じる（一冊は `TripPostCenter` が開く）
    private func reviewClosed() {
        if tripStarted {
            tripStarted = false
            model.closeWithoutDraft()
            close()
            return
        }
        guard let plan = pickedDraft else { return }
        pickedDraft = nil
        loadDraft(plan)
    }

    /// 旅の写真を、一覧で選んだ写真と同じ道で読み込む（進み具合と「やめる」は一覧の下に出る）。
    /// 旅の下書きの札は、写真が上がるまで下ろさない（やめた人には札が残る・`TripDraftShelf.markPosted`）
    private func loadDraft(_ plan: TripPostPlan) {
        // 欄は1枚目が並んだら出る。「詳しい設定」は出る前に開いておく（書いている途中で下が開いて欄がずれないように）
        let opensDetails = UploadDetails.opensAtStart(fromTripImport: true)
        if opensDetails { showsDetails = true }
        Task {
            guard await model.loadTrip(plan) else {
                if opensDetails { showsDetails = false }
                return
            }
            openedDetailsForTrip = true
        }
    }

    /// 一覧の上・中の入口（旅の写真から・構図）。投稿の入口を閉じてから、呼び手（`RootView`）が開く
    private func chooseFlowEntry(_ entry: PostEntry) {
        createFlow?.choose(entry)
        model.closeWithoutDraft()
        close()
    }

    /// 欄の並びと送るボタンの帯の段（いちばん内側）
    private var formScroll: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // **知らせは上に。** 下の主ボタンの帯に隠れない所（送れなかった理由は書いた所の近くで読む）
                    topBlock
                    if let spot = model.spot { spotBanner(spot).viewTypeBoundary() }
                    // 旅の流れでは切り替えを出さない（いつもまとめる）。代わりに一言。
                    // 2026-11-18（案 B3）: 切り替えは写真の上（模型の順: 切り替え → 写真 → 欄）
                    if model.isDaily {
                        EmptyView()
                    } else if let note = UploadGrouping.tripNote(fromTrip: model.fromTripImport, count: model.items.count) {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(WebTheme.text3)
                            .padding(.horizontal, 4)
                    } else if model.items.count > 1 {
                        groupChoice.viewTypeBoundary()
                    }
                    photosBlock
                    // 「地図に位置を載せる」の1行（2026-11-16 判断・A11）。写真があるときは1枚目の撮影地の欄の下
                    // （`detailSection`）。**写真を選ぶ前もここに出す**——撮影地は読み込んだ瞬間に写真の位置から
                    // 引き始めるので、選んでから出しても遅い（2026-10-18 の決まり・Web の切り替えと同じ）
                    if model.items.isEmpty, !model.isDaily { locationToggle.viewTypeBoundary() }
                    if model.isDaily {
                        captionField.viewTypeBoundary()
                    } else {
                        detailSection
                        inspiredCard.viewTypeBoundary()
                    }
                    rowsCard.viewTypeBoundary()
                    if !model.isDaily { tagsAndCategory.viewTypeBoundary() }
                    // 板: 本文の最後に注記（板は 11px だが、本文系の最小は 12pt）。
                    // 2026-12-10 判断（長い説明の移し先）: 細かい点はポリシーの3節へ移し、「くわしく ›」を置く
                    VStack(alignment: .leading, spacing: 0) {
                        Text(model.isDaily ? UploadDetails.dailyNote : UploadDetails.metadataNote)
                            .font(.caption)
                            .foregroundStyle(WebTheme.text3)
                        MoreInfoLink(.privacyLocation)
                    }
                    .padding(.horizontal, 4)
                }
                .padding(16)
                .viewTypeBoundary()
            }
            .scrollDismissesKeyboard(.interactively)
            // 下の帯に幅いっぱいの主ボタン（板の投稿画面）。キーボードが出ている間はその上に乗る（系統の動き）。
            // 2026-11-14 判断（1.1.91 の統合）: 帯は ScrollView に付けたまま（main と同じ所）。下の `scrollTo(.bottom)` は
            // この帯を除いた見える所の下端に合わせる——帯の上で止まることは Mac の `UploadTitleFieldTests` の数で確かめる
            .safeAreaInset(edge: .bottom, spacing: 0) { submitBar.viewTypeBoundary() }
            // 🔴 打っている欄を見失わせない（2026-11-14・札 #607）。題・説明から撮影スポットの候補が出ると、
            // 撮影地の欄の下（打っている題の欄より上）に「観光スポット「◯◯」に結ぶ」の札が差し込まれ、欄だけが下へ押される。
            // UI テスト（回 1324・`UploadTitleFieldTests`）で「秋の兼六園」と打つと、題の欄より上で増えたのはこの札だけ
            // （標準の文字 高さ 71pt → 欄 y=359→460、大きい文字 716pt → 欄 y=176→922 でキーボード（y=655）の裏）。
            // 札が出た・消えた・名前や入り切りで高さが変わったときに、打っている欄を見える所（キーボードと下の帯の上）へ送る
            // 題・説明の候補の札（#622）が出た・消えたときも同じく送る（題を打っている写真の題の候補だけなら送らない）
            .onChange(of: suggestLayoutKey) { old, new in
                guard let field = focusedField,
                      UploadDetails.suggestMovesFocusedField(old: old, new: new, focused: field) else { return }
                DispatchQueue.main.async {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        proxy.scrollTo(field, anchor: .bottom)
                    }
                }
            }
            .onChange(of: autoSpotLayoutKey) { old, new in
                guard let field = focusedField, UploadDetails.placeRowsMoveField(old: old, new: new) else { return }
                // 札を描いた後の回に送る（札の高さが決まってから欄の位置を求めさせる）
                DispatchQueue.main.async {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        proxy.scrollTo(field, anchor: .bottom)
                    }
                }
            }
        }
    }

    /// 読み込みの段
    private var formLoads: some View {
        formScroll
        .viewTypeBoundary()
        .webScreen()
        .task(id: joined.entries) { await model.loadAlbums(joined: joined.entries) }
        // 撮影スポットの自動の候補の索引（撮影地・題・説明のどれかが入ってから1回だけ・#425）
        .task(id: model.wantsAutoSpotIndex) { await model.loadAutoSpotIndexIfNeeded() }
        // 撮影地の候補のチップの近くの観光スポット（チップを出す写真に位置の手がかりがあるときだけ・1回・2026-11-16 判断 A11）
        .task(id: wantsChipSpots) {
            guard wantsChipSpots, placeHints.spotIndex == nil else { return }
            // 読めなければ空（最近使った撮影地と近くの場所だけを出す）
            placeHints.useSpots((try? await environment.spots.fetchIndex()) ?? [])
        }
        // 撮影地の候補のチップの、写真の近くの場所（チップを出す写真が替わったとき・2026-12-14）
        .task(id: placeHintKey) {
            await placeHints.refresh(wanted: chipItems, in: model.items, attaches: model.usesLocation)
        }
        // 位置情報の無い写真の候補（写真を選んだ時から裏で。欄を出している写真だけ・2026-12-26）
        .task(id: placeCandidates.key(shown: shownItems, in: model.items, attaches: model.usesLocation)) {
            await searchPlaceCandidates()
        }
        .task(id: PlaceRetrySignal(isReady: !connectivity.isOffline && scenePhase == .active, isTyping: focusedField != nil)) {
            if focusedField == nil { placeCandidates.showLate(in: model.items) }
            guard !connectivity.isOffline, scenePhase == .active else { return }
            PhotoPlaceAI.shared.backOnline()
            placeCandidates.lookAgain()
            if focusedField == nil { placeCandidates.lookAgain(access: PhotoLibrary.access, in: shownItems) }
        }
        // 画面写真の試験だけ: 公開一覧の1枚を元の写真に選んだ状態にする（`PreviewSession.showsInspiredSample`・
        // Debug のみ。画面の状態だけで、控えにもサーバーにも書かない）
        .task {
            guard PreviewSession.showsInspiredSample, model.inspired == nil,
                  let feed = try? await environment.gallery.fetchPhotos(),
                  let sample = InspiredBy.previewSample(feed: feed, excluding: nil),
                  model.inspired == nil else { return }
            model.inspired = InspiredBy.Pick(photo: sample)
        }
        // 2026-11-18 判断（案 B1・owner 採用）: **開いて 0.9 秒待ってから OS の写真選びを開くのはやめた。**
        // 写真がまだ無い間は、この画面そのものが写真の一覧（`libraryStage`）。押す回数が1回減り、待ちも無い
        // 写真を選んだ直後（0枚 → 1枚以上）に、一度だけ案内を出す（旅の写真から来た回も同じ）
        .onChange(of: model.items.isEmpty) { _, empty in
            let hasEditable = model.items.contains { model.editLockReason(for: $0.id) == nil }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                hint.photosChanged(isEmpty: empty, hasEditablePhoto: hasEditable, memory: UploadEditHintMemory())
            }
        }
    }

    private var form: some View {
        formLoads
        .viewTypeBoundary()
        // 投稿の前のプレビュー（札 #409・案A）。閉じれば書きかけのまま戻る。中で「投稿する」を押した回だけ、閉じてから送る
        .sheet(isPresented: $showPreview, onDismiss: {
            guard postAfterPreview else { return }
            postAfterPreview = false
            sendInBackground()
        }) {
            PostPreviewSheet(model: model) { postAfterPreview = true }
        }
        .sheet(isPresented: $showSongPicker) {
            NavigationStack {
                SongPickerView { song in model.song = song }
            }
        }
        .sheet(isPresented: $showInspiredPicker) {
            NavigationStack {
                InspiredPickerView(currentLocation: model.items.first?.location,
                                   selectedId: model.inspired?.id,
                                   selectedLabel: model.inspired.map { pick in
                                       [pick.label, pick.authorName ?? ""].filter { !$0.isEmpty }
                                           .joined(separator: PhotoMetaLine.separator)
                                   },
                                   onPick: { pick in model.inspired = pick },
                                   // 2026-11-12: 選ぶ画面の下の段でも外せる（案 06）
                                   onRemove: { model.inspired = nil })
            }
        }
        // 写真の編集（帯のサムネを押す）。その写真にレシピを入れ、色を直したら「ほかの写真も」を帯の下に出す（`finishEdit`）
        .fullScreenCover(item: $editing) { target in
            if let item = model.items.first(where: { $0.id == target.id }) {
                PhotoEditView(recipe: item.recipe, source: item.editSourceReader,
                              // 編集済みなら帯の編集後サムネを仮に出す（無編集なら nil）
                              placeholder: item.recipe.isIdentity ? nil : item.editedPreview,
                              paste: PhotoEditPaste(count: model.pasteTargetCount(from: target.id),
                                                    paste: { model.pasteLook(from: target.id, look: $0, parts: $1) },
                                                    undo: { model.undoLookSpread() }),
                              onEditing: { model.noteEditing(target.id, recipe: $0) },
                              onDone: { recipe in
                                  model.finishEdit(target.id, recipe: recipe)
                                  editing = nil
                              },
                              // 色は変えない。フィルムに残した控えだけ入れる
                              onCancel: { recipe in
                                  model.applyEdit(target.id, recipe: recipe)
                                  editing = nil
                              })
            } else {
                // 開いている間に写真が無くなった（ふつうは起きない。送信中は開かせない）
                Color.black.ignoresSafeArea().onAppear { editing = nil }
            }
        }
        .alert(L("この写真は編集できません", "Can't edit this photo"),
               isPresented: Binding(get: { editLockMessage != nil }, set: { if !$0 { editLockMessage = nil } })) {
            Button(Labels.Common.close, role: .cancel) { editLockMessage = nil }
        } message: {
            Text(editLockMessage ?? "")
        }
    }

    /// 下の帯（板の投稿画面: 白の主ボタン「3枚を投稿する」・`UploadSubmitBar`）。
    /// 送信中は輪を前に足して何枚目かを出す。押せない間は薄めて理由を下に1行。
    ///
    /// 2026-11-15（札 #409・案A）: 主ボタンの左に線の副ボタン「プレビュー」（44・`jpOutlineButton(.regular)`）。
    /// 主は1画面に1つのまま（Components 01）。投稿の押す回数は今と同じ 1 回、見え方を見るのは 1 回、見てから投稿で 2 回。
    /// 読み込み中・送っている間・写真が無い間はプレビューも押せない（主ボタンと同じ 32% に薄める・理由は下の1行）。
    /// **アクセシビリティの大きさでは縦に積む**（DesignSystem 06）。それより小さくても1行に入らなければ（英語の
    /// 「Post 3 photos」など）`ViewThatFits` が縦に替える。積むときは上にプレビュー、下（親指の側）に主ボタン
    private var submitBar: some View {
        let loading = model.isLoadingPicked || model.preparingCaptures > 0 || model.isRestoringDraft
        let reason = UploadSubmitBar.blockedReason(hasPhotos: !model.items.isEmpty,
                                                   loading: loading,
                                                   working: model.isWorking,
                                                   progress: model.loadProgress,
                                                   fromCloud: model.loadingFromCloud)
        return VStack(spacing: JPSpace.xs) {
            if PostPreview.stacksBar(accessibilitySize: dynamicTypeSize.isAccessibilitySize) {
                VStack(spacing: JPSpace.xs) {
                    previewButton(loading: loading, fullWidth: true).viewTypeBoundary()
                    postButton.viewTypeBoundary()
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: JPSpace.xs) {
                        previewButton(loading: loading, fullWidth: false).viewTypeBoundary()
                        postButton.viewTypeBoundary()
                    }
                    VStack(spacing: JPSpace.xs) {
                        previewButton(loading: loading, fullWidth: true).viewTypeBoundary()
                        postButton.viewTypeBoundary()
                    }
                }
            }
            if let reason {
                Text(reason)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("upload.submitReason")
            }
            if model.canStopLoading { stopLoadingButton }
        }
        .jpBottomBar()
    }

    /// 「残りの読み込みをやめる」（2026-12-01・iCloud から落とす写真で数分「投稿する」が押せなかった）。
    /// 下の帯と一覧の段の下に出す。帯は写真が透けるぼかしの上なので真鍮にせず、上の「もう一度読み込む」と同じ線の丸ボタン。
    /// やめた写真は「もう一度読み込む」で読み直せる。写真が1枚も無ければ一覧の段に戻る
    private var stopLoadingButton: some View {
        StopLoadingButton(hint: model.items.isEmpty ? "" : UploadSubmitBar.stopLoadingHint,
                          identifier: "upload.stopLoading") { model.stopLoading() }
    }

    /// 帯の副ボタン「プレビュー」（札 #409）。目の印と字・線の 44。押すと投稿したあとの見え方のシート
    private func previewButton(loading: Bool, fullWidth: Bool) -> some View {
        let enabled = PostPreview.canOpen(hasPhotos: !model.items.isEmpty, loading: loading, working: model.isWorking)
        return Button {
            showPreview = true
        } label: {
            Label(PostPreview.buttonTitle, systemImage: PostPreview.buttonSymbol)
                .fixedSize(horizontal: !fullWidth, vertical: false)
                .jpOutlineButton(.regular, fullWidth: fullWidth)
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : UploadSubmitBar.disabledOpacity)
        .disabled(!enabled)
        .accessibilityIdentifier("upload.preview")
    }

    /// 上で旅か日常かを選べるときは、どちらに出すかを主ボタンで言う
    private var submitTitle: String {
        UploadSubmitBar.title(count: model.items.count, daily: showsKindSwitch ? model.isDaily : nil)
    }

    /// 帯の主ボタン「3枚を投稿する」（送信中は輪と何枚目か）
    private var postButton: some View {
        Button {
            sendInBackground()
        } label: {
            HStack(spacing: JPSpace.xs) {
                if let export = model.exportProgress {
                    // 送り始める前の書き出し（「0/N」のまま止まって見えないように）
                    ProgressView().tint(WebTheme.accentText)
                    Text(export.label)
                        .font(JPFont.mono(15, relativeTo: .callout))
                } else if model.isWorking {
                    // **何枚目かを出す。** 5枚選んだときに、進んでいるのか
                    // 止まっているのかが分からないのがいちばん不安
                    ProgressView().tint(WebTheme.accentText)
                    Text(UploadSubmitBar.sendingTitle)
                    if model.items.count > 1 {
                        Text("\(model.uploadingIndex)/\(model.items.count)")
                            .font(JPFont.mono(15, relativeTo: .callout))
                    }
                } else {
                    if model.isLoadingPicked { ProgressView().tint(WebTheme.accentText) }
                    Text(submitTitle)
                }
            }
            .jpPillButton(.primary)
        }
        .buttonStyle(.plain)
        .opacity(model.canSubmit || model.isWorking ? 1 : UploadSubmitBar.disabledOpacity)
        .disabled(!model.canSubmit)
        .accessibilityLabel(model.exportProgress?.accessibilityLabel ?? (model.isWorking
                            ? L("送信中 \(model.uploadingIndex) / \(model.items.count)枚目",
                                "Sending \(model.uploadingIndex) of \(model.items.count)")
                            : submitTitle))
        // UI テストが名指しで押す（`CriticalFlowTests`・2026-10-22）
        .accessibilityIdentifier("upload.submit")
    }

    /// 選んだ写真の帯（v2 の板: 84×104・角丸12、右上に外す丸、左上に番号、最後に「追加」）。
    ///
    /// **サーバーは1行＝1枚**で、選んだ枚数ぶんの投稿になる（題も説明も1枚ずつ）。
    /// 「まとめる」は見せ方だけ（`groupChoice`）
    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: UploadStripLayout.spacing) {
                ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                    thumb(item, index: index).viewTypeBoundary()
                }
                addTile.viewTypeBoundary()
            }
            // 外す丸の当たり（44pt）が上に 14pt はみ出すぶん。6 だと上の 8pt が
            // ScrollView の枠の外に出て押せなかった（縦 約36pt）
            .padding(.top, 14)
            .padding(.trailing, 6)
        }
        // 帯の見た目の位置は前のまま（上の余白を 6 → 14 にした 8pt を詰める）
        .padding(.top, -8)
    }

    /// 写真の編集を開く（帯のサムネ・「写真を編集」）。開けない写真なら理由を出す
    private func openEditor(_ id: UUID) {
        hideEditHint()
        if let reason = model.editLockReason(for: id) {
            editLockMessage = reason
        } else {
            editing = EditTarget(id: id)
        }
    }

    private func hideEditHint() {
        guard hint.isShown else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { hint.close() }
    }

    /// 写真を選んだ直後に一度だけ出す案内（帯の上）。案内の帯なので accent-soft の地に
    /// 真鍮のアイコン（黒地の上の合図）と白の文字。押すと消える
    private var editHint: some View {
        Button { hideEditHint() } label: {
            HStack(spacing: 8) {
                Image(systemName: "hand.tap")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WebTheme.accent)
                    .accessibilityHidden(true)
                Text(L("写真を押すと編集できます", "Tap a photo to edit it"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(WebTheme.text2)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: WebTheme.minTapTarget)
            .background(WebTheme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
        .accessibilityLabel(L("写真を押すと編集できます", "Tap a photo to edit it"))
        .accessibilityHint(L("押すとこの案内を閉じます", "Dismisses this tip"))
        .accessibilityIdentifier("upload.editHint")
    }

    /// 帯の1枚。**押すと編集画面**（写真ごと）。左下に一本の札（未編集は「編集」・編集済みは今の札）
    private func thumb(_ item: PendingPhoto, index: Int) -> some View {
        let canEdit = model.editLockReason(for: item.id) == nil
        let tag = UploadEditEntry.thumbTag(badge: item.editBadge, canEdit: canEdit)
        return Button {
            openEditor(item.id)
        } label: {
            Group {
                if let preview = item.stripPreview {
                    preview.resizable().aspectRatio(contentMode: .fill)
                } else {
                    WebTheme.surface
                }
            }
            .frame(width: UploadStripLayout.thumbWidth, height: UploadStripLayout.thumbHeight)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        // 送っている間は開かせない（送信は1枚ごとにその時点の写真を読む）
        .disabled(model.isWorking)
        .accessibilityLabel(item.editBadge.map { L("\(index + 1)枚目、\($0)で編集済み", "Photo \(index + 1), edited: \($0)") }
                            ?? L("\(index + 1)枚目、未編集", "Photo \(index + 1), not edited"))
        .accessibilityHint(canEdit
                           ? L("押すと色や明るさを編集できます", "Opens the editor to adjust color and light")
                           : L("押すと、いま編集できない理由を表示します", "Shows why this photo can't be edited now"))
        .accessibilityIdentifier("upload.thumb.\(index)")
        .overlay(alignment: .topLeading) {
            // 送る順の番号。2026-10-02 判断: 左下は編集済みの札（見本 3 の位置）に譲り、左上に移した
            // （右上の外す丸とは 96pt の幅の両端で離れている）
            Text("\(index + 1)")
                .font(JPFont.number(JPTypeScale.caption, weight: .bold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 4)
                .frame(minWidth: UploadStripLayout.numberSize, minHeight: UploadStripLayout.numberSize)
                .background(Color.black.opacity(0.6), in: Capsule())
                .padding(6)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .bottomLeading) {
            // 札（見本 3: 左下・黒 66% の地に白 12pt）。写真の上なので白。
            // 2026-10-03: **一本の札**——未編集なら「編集」、編集済みならプリセット名か「調整」
            // （`UploadEditEntry.thumbTag`）。押せる合図を常に見せる（owner「どこから入るのか」）。
            // 名前が読める幅に: サムネの幅いっぱい（左右 6pt を残す）まで・1行・入らなければ 0.8 まで縮める
            // （文字を詰めて「旅の葉…」にしない）
            if let badge = tag.text {
                // 2026-11-12 判断（案 02）: 札の字と印は固定の 12・10 をやめ、caption の段に追従させる
                // （大きい文字の設定で読める。外す丸の × 11 は決まった枠の記号なので固定のまま）
                HStack(spacing: 4) {
                    Image(systemName: "slider.horizontal.3")
                        .font(JPFont.caption.weight(.bold))
                    Text(badge)
                        .font(JPFont.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.66), in: Capsule())
                .frame(maxWidth: UploadStripLayout.thumbWidth - 12, alignment: .leading)
                .padding(6)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topTrailing) {
            Button {
                removePhoto(item.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: UploadStripLayout.removeDot, height: UploadStripLayout.removeDot)
                    .background(WebTheme.surface7, in: Circle())
                    .overlay(Circle().strokeBorder(Color.black, lineWidth: 2))
                    // 丸は板の位置のまま、押せる範囲だけ左へずらす（`UploadStripLayout` の注記）
                    .offset(x: UploadStripLayout.removeDotNudge)
                    // 押せる範囲は 44pt（見た目は 28pt）
                    .frame(width: UploadStripLayout.removeHit, height: UploadStripLayout.removeHit)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // 送っている間は並びを変えさせない（送る順の番号がずれる）
            .disabled(model.isWorking)
            .offset(x: UploadStripLayout.removeHitOffsetX, y: -UploadStripLayout.removeOffset)
            .accessibilityLabel(L("\(index + 1)枚目を外す", "Remove photo \(index + 1)"))
        }
    }

    /// 帯の × で外す。**約6秒「元に戻す」で戻せる**（2026-12-16・デザインの頁28 案2・ひゃんさん「4つとも作る」）。
    /// 前はすぐ消えて戻せず、端末の下書きからも外れていた。読み込み中は今までどおり外すだけ（`removeUndoably`）
    private func removePhoto(_ id: UUID) {
        guard model.removeUndoably(id) else { return }
        toasts.show(UploadViewModel.removedToast, kind: .info,
                    undo: ToastCenter.Undo(title: L("元に戻す", "Undo"),
                                           failure: L("写真を戻せませんでした", "Couldn\u{2019}t bring the photo back.")) { [model] in
                        model.undoRemoval()
                    })
    }

    /// 写真を選ぶ画面を開く（「ライブラリから選ぶ」）。
    ///
    /// 🔴 **立ったままの印を立て直す。** 自動で開いた回に選ぶ画面が出なかった（シートの出る途中に
    /// 重なった）と、`showLibrary` が true のまま残り、もう一度 true を入れても変わらないので
    /// 二度と開かない。立っていたら一度下ろしてから立てる（`UploadDetails.libraryOpenSteps`）
    private func openLibrary() {
        let steps = UploadDetails.libraryOpenSteps(isPresented: showLibrary)
        guard steps.count > 1 else {
            showLibrary = true
            return
        }
        showLibrary = false
        Task {
            // 下ろしたのが反映されてから立てる（同じ描画の中で false → true にすると変化にならない）
            try? await Task.sleep(nanoseconds: 150_000_000)
            showLibrary = true
        }
    }

    /// 「追加」の点線の枠。**カメラを先に置く**（このアプリがネイティブである
    /// 理由＝4.2 で、旅先でいちばん使う入口でもある）
    private var addTile: some View {
        Menu {
            // 上限まで並んでいるときは、足せない理由を先に言う（ライブラリは選び直しのために開ける）
            if model.isFull {
                Text(L("一度に投稿できるのは\(UploadViewModel.maxSelection)枚までです",
                       "You can post up to \(UploadViewModel.maxSelection) photos at a time"))
            }
            // 選んだ写真を読んでいる間は選び直させない（`UploadViewModel.canOpenLibrary`）。押せない理由を言う
            if model.isLoadingLibraryAssets {
                Text(L("写真を読み込んでいます", "Loading photos"))
            }
            if CameraPicker.isAvailable {
                Button { showCamera = true } label: {
                    Label(L("写真を撮る", "Take a photo"), systemImage: "camera")
                }
                .disabled(model.isFull)
            }
            Button { openLibrary() } label: {
                Label(L("ライブラリから選ぶ", "Choose from library"), systemImage: "photo.on.rectangle")
            }
            .disabled(!model.canOpenLibrary)
        } label: {
            // v2 Upload:「写真を追加で選ぶ」は**真鍮の点線と真鍮の字**（黒地の上・owner の好み
            // 「旅の写真からの『写真を追加で選ぶ』は真鍮」と同じ扱い）
            VStack(spacing: 4) {
                Image(systemName: "plus").font(.system(size: 22, weight: .light))
                Text(L("追加", "Add")).font(JPFont.caption)
            }
            .foregroundStyle(WebTheme.accent)
            .frame(width: UploadStripLayout.thumbWidth, height: UploadStripLayout.thumbHeight)
            .overlay(RoundedRectangle(cornerRadius: JPRadius.field)
                .strokeBorder(WebTheme.accent.opacity(UploadStripLayout.addBorderOpacity),
                              style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .accessibilityLabel(L("写真を追加", "Add photos"))
        // 実機の絵の道しるべ（`ScreenshotTests`）。**位置で探させない**
        .accessibilityIdentifier("upload.add")
        // 🔴 **送っている間・下書きを戻している間は足させない。** 送信中に足すと
        // `reset()` で黙って消え、復元中に足すと `restoreDraft` が失敗して下書きごと消えていた
        .disabled(model.isWorking || model.isRestoringDraft)
    }

    /// 「1つの投稿にまとめる／それぞれ別の投稿」（板: 2択・選んでいる側は白）。
    ///
    /// **行は1枚ずつのまま。** まとめても個別ページとサイトマップは変わらない
    /// ——写真1枚＝1ページがこのサイトの検索での面積なので、1行にまとめると
    /// 出せるページが減る。束ねるのは見せ方だけ。
    private var groupChoice: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                // 2026-11-18（案 B3）: 模型どおり左が「それぞれ別の投稿」、右が「1つの投稿」（既定）
                segment(L("それぞれ別の投稿", "Separate posts"), selected: !model.groupsAsOnePost) {
                    model.groupsAsOnePost = false
                }
                segment(L("1つの投稿", "One post"), selected: model.groupsAsOnePost) {
                    model.groupsAsOnePost = true
                }
            }
            .padding(3)
            .background(WebTheme.surface, in: RoundedRectangle(cornerRadius: 12))
            // 2026-11-15（札 #409・案A）: 切り替えの下の説明の1行（「一覧では1枚のカードにまとまり…」）は消した。
            // どう並ぶかは下の帯の「プレビュー」で見れば分かる（入口を1つ足す代わりに、説明を1つ減らす）
        }
    }

    /// つながったセグメントの1つ（v2 Upload・Components 02「表示の切り替え」）。
    /// **選んだ側は一段明るい面（#2C2C2E）に白の太字**、選んでいない側は text-2。
    /// v1 は白の塗りに墨だったが、白の塗りは1画面に1つ（主ボタン）の決まりに合わせた
    private func segment(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(JPFont.footnote.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? WebTheme.text : WebTheme.text2)
                // 押せるものは 44pt
                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                .background(selected ? Self.segmentSelectedFill : Color.clear,
                            in: RoundedRectangle(cornerRadius: 9))
                .shadow(color: Color.black.opacity(selected ? 0.4 : 0), radius: 1.5, x: 0, y: 1)
                .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// 欄を出している写真（1組だけ書く投稿では先頭だけ）
    private var shownItems: [PendingPhoto] {
        // 日常には撮影地の欄が無い（候補も探さない）
        if model.isDaily { return [] }
        return model.sharesFields ? Array(model.items.prefix(1)) : model.items
    }

    /// 決まっていない写真を探し直す合図（電波が戻った、前面に戻った、打ち終わった）
    private struct PlaceRetrySignal: Equatable {
        let isReady: Bool
        let isTyping: Bool
    }

    private func searchPlaceCandidates() async {
        let search = placeSearch ?? PreviewPlaceCandidates.search(spots: environment.spots)
            ?? PlaceCandidateSearch(spots: environment.spots)
        placeSearch = search
        let items = model.items
        let attaches = model.usesLocation
        await placeCandidates.refresh(shown: shownItems, in: items, attaches: attaches,
                                      using: placeFinder(search, in: items, attaches: attaches))
        await placeCandidates.finishAsking()
        if Task.isCancelled { return }
        await placeCandidates.lookAgainLater(after: PhotoPlaceAI.shared.wait)
    }

    private func placeFinder(_ search: PlaceCandidateSearch, in items: [PendingPhoto],
                             attaches: Bool) -> UploadPlaceCandidatesModel.Finder {
        .init(find: { await search.find(for: $0, in: items, attaches: attaches) },
              saved: { model.savedPlaces[$0] },
              restore: { await search.restore($0) },
              details: { [spots = environment.spots] in await spots.withDetails($0, for: $0) },
              answered: { model.notePlaceAnswer($0, for: $1) },
              askAI: !PhotoPlaceAI.shared.isOn || model.draftOwner != AIServerConsent.currentUserId ? nil : { item in
                  await search.askAI(for: item, in: items) {
                      !placeCandidates.isClosed && model.mayShowToAI(item.id, userId: AIServerConsent.currentUserId)
                  }
              },
              canAskAI: { PhotoPlaceAI.shared.canAsk },
              savedAskedAI: { model.savedAskedAI.contains($0) },
              savedBreadth: { model.savedBreadth[$0] ?? 0 },
              clockShift: { search.hints.clockShift(for: $0) },
              day: { await search.day(for: $0, in: items, includesNear: $1) },
              isTyping: { focusedField != nil })
    }

    /// 同じ場所で撮った写真を1枚選んだ
    private func choosePlacePhoto(_ picked: PhotosPickerItem, for item: PendingPhoto) {
        guard let search = placeSearch else { return }
        Task {
            await placeCandidates.choose(for: item, in: { shownItems }, attaches: { model.usesLocation }, search: search,
                                         using: placeFinder(search, in: model.items, attaches: model.usesLocation)) {
                await PlaceCandidates.ChosenRead(PickedPhoto.read(picked), id: picked.itemIdentifier)
            }
        }
    }

    /// 近くの観光スポットのチップを作る索引が要るか（チップを出す写真があって、近くを探す位置があるとき）
    private var wantsChipSpots: Bool {
        chipItems.contains { placeHints.center(for: $0, in: model.items, attaches: model.usesLocation) != nil }
    }

    /// 写真の位置の近くのチップを出す写真。**位置のある写真だけ**（無い写真は候補の札・`placeCandidates`）
    private var chipItems: [PendingPhoto] {
        model.items.filter { $0.prepared.coords != nil && placeStatusOf($0).showsChips }
    }

    /// 近くの場所を探し直す合図（チップを出す写真と「地図に位置を載せる」）
    private var placeHintKey: [String] {
        chipItems.map(\.id.uuidString) + ["\(model.usesLocation)", "\(model.items.count)"]
    }

    /// その写真の撮影地の状態（`UploadPlaceStatus.of`）
    private func placeStatusOf(_ item: PendingPhoto) -> UploadPlaceStatus {
        UploadPlaceStatus.of(location: item.location, photoPlaceName: item.photoPlaceName,
                             photoHasCoords: item.prepared.coords != nil,
                             attaches: model.usesLocation, clearedByUser: item.locationClearedByUser,
                             isNotFound: placeCandidates.isNotFound(item, attaches: model.usesLocation))
    }

    /// 選んだセグメントの面（v2 の `#2C2C2E`）。土台の面の段 `surface8`
    private static let segmentSelectedFill = WebTheme.surface8

    /// 選んだ写真ごとの欄。**題・説明・撮影地は1枚ずつ**（Web と同じ）。
    @ViewBuilder
    private var detailSection: some View {
        // 2026-11-18 判断（案 B3「何枚かの投稿」・owner 採用）: 1つの投稿では撮影地・題・説明を**1組だけ**（先頭の写真の欄）。
        // 送るときに全部の写真に写す（`UploadViewModel.applySharedFields`）。写真ごとに書くのは畳んだ「写真ごとに書く ›」から
        detailFields(shownItems)
        if model.sharesFields {
            // 欄に見えているのは先頭の地名だけなので、ほかの写真が自分の撮影地で送られることを一言で言う（2026-12-21・#1011）
            if UploadSharedFields.othersKeepOwnPlace(model.items) {
                Text(UploadSharedFields.ownPlaceNote)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("upload.ownPlaceNote")
            }
            perPhotoLink.viewTypeBoundary()
        }
    }

    /// 「写真ごとに書く ›」（案 B3: 上下に髪線・高さ 44・13pt の text-2・右に ›）。押すと先頭の値を写してから写真ごとの欄を出す
    private var perPhotoLink: some View {
        Button { model.openPerPhotoFields() } label: {
            HStack(spacing: JPSpace.xs) {
                Text(L("写真ごとに書く", "Write for each photo"))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: WebTheme.minTapTarget)
            .overlay(alignment: .top) { Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline) }
            .overlay(alignment: .bottom) { Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.isWorking)
        .accessibilityHint(L("撮影地、題、説明を写真ごとに書きます。いまの題と説明はどの写真にも入っています",
                             "Write the place, title and description per photo. Each starts with your title and description."))
        .accessibilityIdentifier("upload.perPhoto")
    }

    /// 日常の欄（ひとことだけ・書かなくてもよい）。何枚選んでも1つで、送るときに全部の写真に写す
    @ViewBuilder
    private var captionField: some View {
        if let item = model.items.first {
            JPField(L("ひとこと", "A few words"), multiline: true) {
                JPTextField(L("書かなくてもかまいません", "Optional"), text: model.photoBinding(item).caption, axis: .vertical)
                    .lineLimit(3...8)
                    .focused($focusedField, equals: .caption(item.id))
                    .accessibilityIdentifier("upload.dailyCaption")
                    .onChange(of: item.caption) { old, value in
                        let kept = PostLimits.limited(old: old, new: value, limit: PostLimits.description)
                        if kept != value { model.photoBinding(item).wrappedValue.caption = kept }
                    }
            }
            .id(UploadFieldFocus.caption(item.id))
            count(item.caption, limit: PostLimits.description)
        }
    }

    /// 写真ごとの欄（撮影地・題・説明）。1組だけのときは先頭の写真の欄だけを渡す
    private func detailFields(_ shown: [PendingPhoto]) -> some View {
        // 🔴 欄の窓は id で引く（`photoBinding`・2026-11-15・札 #616）。並びの番号で引く窓（`ForEach` に `$model.items` を渡す形）は、
        // 題を打ったまま投稿して写真が並びから外れると、欄の字の確定で外れた番号を読んで落ちた
        ForEach(shown) { item in
            let photo = model.photoBinding(item)
            VStack(alignment: .leading, spacing: 14) {
                // 何枚目かの見出しは写真ごとに書くときだけ（1組のときは全部の写真の欄）
                if model.items.count > 1 && !model.sharesFields {
                    JPSectionTitle(L("\(indexOf(item))枚目", "Photo \(indexOf(item))"))
                }
                // 2026-10-03 判断: **撮影地を題・説明より先に**（いちばん多い道は 写真 → 撮影地 → 投稿。
                // 題と説明は任意）。撮影地は写真の位置から自動で入る（`fillPlaceName`）
                VStack(alignment: .leading, spacing: 6) {
                    // 見出しと枠はタイトル・説明と同じ形（`JPFieldTitle`・`jpFieldBox`・2026-10-21）
                    JPFieldTitle(L("撮影地", "Place"))
                    PlaceSearchField(location: photo.location, coords: photo.pickedCoords,
                                     near: item.prepared.coords, offersSpots: true,
                                     pickedSpot: photo.pickedSpot, pickedNearby: photo.pickedNearby, boxed: true,
                                     externalPick: Binding(get: { placeChipPicks[item.id] },
                                                           set: { placeChipPicks[item.id] = $0 }),
                                     focusRequests: placeFocusRequests[item.id] ?? 0,
                                     showsCards: placeCandidates.area(for: item, attaches: model.usesLocation).isCards)
                        // 🔴 撮影地の長さを止める(2026-11-07)。サーバーは 200 で黙って切る(`PostLimits.location`)ので、
                        // 画面の字と保存された字が食い違っていた。題・説明と同じ止め方
                        .onChange(of: item.location) { old, value in
                            let kept = PostLimits.limited(old: old, new: value, limit: PostLimits.location)
                            if kept != value { photo.wrappedValue.location = kept }
                        }
                    // 投稿が撮影地の作例になることを一言（実際に並ぶときだけ・`UploadDetails.showsSampleNote`）
                    if UploadDetails.showsSampleNote(location: item.location, published: model.published,
                                                     audience: model.audience) {
                        Label {
                            Text(UploadDetails.sampleNote)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            // 黒地の上の手がかりなので真鍮（板: 真鍮＝合図と手がかり）
                            Image(systemName: "mappin.and.ellipse")
                                .foregroundStyle(WebTheme.accent)
                                .accessibilityHidden(true)
                        }
                        .font(.caption)
                        .foregroundStyle(WebTheme.text2)
                        .padding(.horizontal, 4)
                        .accessibilityIdentifier("upload.sampleNote")
                    }
                    // 位置情報の無い写真は、写真から見つけた候補の札（2026-12-26）。ほかは、撮影地が入ったか・
                    // 入らなかったかの一言と、候補のチップ（2026-11-16 判断・A11）
                    if placeCandidates.tracks(item.id) {
                        placeCandidateArea(item).viewTypeBoundary()
                    } else {
                        placeStatus(item)
                    }
                    // 「地図に位置を載せる」の1行は1枚目の欄の下だけ（投稿の全部の写真に効く・2026-11-16 判断 A11）
                    if item.id == model.items.first?.id { locationToggle }
                    // 撮影スポットに結ぶ切り替え（撮影地の欄の下・板 UploadIOS・Web の `upload-auto-spot`）
                    if let row = model.autoSpotRow(for: item) {
                        autoSpotToggle(row, itemId: item.id).viewTypeBoundary()
                    }
                }
                .viewTypeBoundary()
                // 欄の名前は写真の編集・写真の詳細の見出しと同じ「題」「説明」（2026-11-14 判断・前回の点検の残り。
                // 前は投稿が「タイトル」「説明文」、編集が「題」「説明」で、同じ欄が2つの名前だった）
                JPField(L("題", "Title")) {
                    JPTextField(L("例: 高屋神社の雲海", "e.g. Sea of clouds at Takaya"),
                              text: photo.title)
                        .focused($focusedField, equals: .title(item.id))
                        // UI テストが名指しで打つ（`CriticalFlowTests`・2026-10-22）
                        .accessibilityIdentifier("upload.title")
                        .onChange(of: item.title) { old, value in
                            let kept = PostLimits.limited(old: old, new: value, limit: PostLimits.title)
                            if kept != value { photo.wrappedValue.title = kept }
                        }
                }
                // 送り先（`form` の `scrollTo`）
                .id(UploadFieldFocus.title(item.id))
                count(item.title, limit: PostLimits.title)
                // 端末の AI の題の候補（札 #622・2026-11-15 判断）。欄が空のときだけ出し、押したときだけ入れる。
                // 使えない機種・OS では、撮った時刻と場所と写っているものから決まった文の型で作る（2026-12-19 案4・`PostTitleIdeas`）
                let titleIdeas = model.titleSuggestions(for: item)
                if !titleIdeas.isEmpty && !model.isWorking {
                    PostSuggestChips(kind: .title, candidates: titleIdeas,
                                     fromTemplate: model.titleSuggestionsFromTemplate(for: item)) { photo.wrappedValue.title = $0 }
                } else if let line = model.postSuggestLimitLine(for: item), item.title.isEmpty {
                    // 札 #658: 候補の上限（1日20回かつ月300回）。投稿は止めず、候補の場所に小さく1行だけ
                    Text(line)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .accessibilityIdentifier("upload.suggest.usedUp")
                }
                // 一緒に行った人（最高の案 21h・板 CompanionPick: 題と説明の間）。投稿の写真全部に付くので1枚目の欄の下だけ
                if item.id == model.items.first?.id { companionsRow.viewTypeBoundary() }
                JPField(L("説明", "Description"), multiline: true) {
                    JPTextField(L("どんな写真ですか", "What is this photo about?"),
                              text: photo.caption, axis: .vertical)
                        .lineLimit(3...8)
                        .focused($focusedField, equals: .caption(item.id))
                        .onChange(of: item.caption) { old, value in
                            let kept = PostLimits.limited(old: old, new: value, limit: PostLimits.description)
                            if kept != value { photo.wrappedValue.caption = kept }
                        }
                }
                .id(UploadFieldFocus.caption(item.id))
                count(item.caption, limit: PostLimits.description)
                if let captionIdea = model.captionSuggestion(for: item), !model.isWorking {
                    PostSuggestChips(kind: .caption, candidates: [captionIdea]) { photo.wrappedValue.caption = $0 }
                }
            }
            // 候補を作る（撮影地・観光スポットが変わったら作り直す）。打っている間の撮影地の字で毎回作らないよう、
            // 少し待ってから（待っている間に変われば前の回は取り消される）。使えない機種では鍵が nil で何もしない
            .task(id: model.postSuggestKey(for: item)) {
                guard model.postSuggestKey(for: item) != nil else { return }
                try? await Task.sleep(nanoseconds: UploadDetails.suggestDelayNanoseconds)
                guard !Task.isCancelled else { return }
                await model.loadPostSuggestion(for: item.id)
            }
        }
    }

    /// 題・説明の候補の札（#622）の並び（`UploadDetails.suggestLayoutRows`）。候補は後から届くので、
    /// 説明を打っている間に上の題の候補が出ると、打っている欄が下へ押される（#607 と同じ）
    private var suggestLayoutKey: [String] {
        model.items.flatMap { item in
            UploadDetails.suggestLayoutRows(id: item.id, titles: model.titleSuggestions(for: item).count,
                                            caption: model.captionSuggestion(for: item) != nil)
        }
    }

    /// 打っている欄より上の高さを変える「観光スポットに結ぶ」の札の並び（写真ごとに 候補の id と入り切り。無ければ空）。
    /// 変わったら打っている欄へ送り直す（`form` の `onChange`・#607）
    private var autoSpotLayoutKey: [String] {
        model.items.map { item in model.autoSpotRow(for: item).map { "\($0.spotId)|\($0.on)" } ?? "" }
            + shownItems.filter { placeCandidates.area(for: $0, attaches: model.usesLocation).isTall }
                .map { UploadDetails.placeCardsRow($0.id) }
    }

    /// 「撮影スポット「◯◯」に結ぶ」（2026-10-31 判断・journey.photo-ios#425・板 UploadIOS）。
    ///
    /// 撮影地・題・説明・写真の位置から自動で選んだ撮影スポット（`SpotUploadAuto`）。**入りから**で、
    /// 切ると外した印だけを送る（自動の候補は `spotId` にしない）。写真ごと——触っていない写真には何も書かない。
    /// 見た目は「撮影地の位置を付ける」と同じ札（`JPCard`）と切り替え（軌道は暗い真鍮・板: Toggle のオン＝accent-deep）。
    /// 名前は 15pt（板）、注記は 12 の text-3
    private func autoSpotToggle(_ row: UploadViewModel.AutoSpotRow, itemId: UUID) -> some View {
        JPCard {
            Toggle(isOn: Binding(get: { row.on }, set: { model.setAutoSpot($0, for: itemId, spotId: row.spotId) })) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(SpotUploadAuto.title(spotName: row.name))
                        .font(JPFont.body)
                        .foregroundStyle(WebTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(SpotUploadAuto.note(on: row.on))
                        .font(.caption)
                        .lineSpacing(3)
                        .foregroundStyle(WebTheme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(WebTheme.accentDeep)
            .disabled(model.isWorking)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: WebTheme.minTapTarget)
            .accessibilityIdentifier("upload.autoSpot")
        }
    }

    /// 上限が近いときだけ文字数を出す。
    ///
    /// **数はいつも出さない。** 書いている最中に数字が目に入ると、
    /// 書ける文章を短く削ってしまう。2割を切ってから出す（`PostLimits`）
    @ViewBuilder
    private func count(_ text: String, limit: Int) -> some View {
        if PostLimits.shouldShowCount(text, limit: limit) {
            // 数え方はサーバーと同じ（`PostLimits.length`）——字で数えると、止まったのに
            // 「150/200」のように余っている数が出る
            Text("\(PostLimits.length(text))/\(limit)")
                .font(JPFont.mono(12))
                .foregroundStyle(PostLimits.length(text) >= limit ? WebTheme.danger : WebTheme.text3)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.top, -8)
        }
    }

    /// 見出しに出す番号（1始まり）。並びが変わっても id で引き直す。
    private func indexOf(_ item: PendingPhoto) -> Int {
        (model.items.firstIndex(where: { $0.id == item.id }) ?? 0) + 1
    }

    /// 「詳しい設定」の行の右に出す、いまの値（`UploadDetails.summary`）
    private var detailsSummary: String {
        UploadDetails.summary(
            published: model.published, audience: model.audience,
            songTitle: model.song?.title,
            albumTitle: model.albums.first { $0.id == model.selectedAlbumId }.map(albumTitle),
            category: model.isDaily ? "" : model.category)
    }

    /// 「詳しい設定」の開け閉めの行。**畳んでいても今の値を出す**（公開範囲はいつも先頭）
    private var detailsToggle: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { showsDetails.toggle() }
        } label: {
            // 2026-11-12 判断（案 02）: 閉じたままでも今の値を**行の右に1行で**（「全体に公開 · 曲なし · アルバムなし」）。
            // 入らない長さ（SNS・カテゴリ・大きい文字）のときだけ、前のように題の下に回す（切って隠さない）
            HStack(spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        Text(L("詳しい設定", "More settings"))
                            .font(.subheadline)
                            .foregroundStyle(WebTheme.text)
                            .fixedSize()
                        Spacer(minLength: 0)
                        Text(detailsSummary)
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L("詳しい設定", "More settings"))
                            .font(.subheadline)
                            .foregroundStyle(WebTheme.text)
                        Text(detailsSummary)
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WebTheme.text3)
                    .rotationEffect(.degrees(showsDetails ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("詳しい設定", "More settings"))
        .accessibilityValue(detailsSummary)
        .accessibilityHint(showsDetails
                           ? L("押すと畳みます", "Collapses the settings")
                           : L("押すと公開範囲、曲、アルバムなどを変えられます",
                               "Shows visibility, song, album and more"))
        .accessibilityIdentifier("upload.details")
    }

    /// まとめて付く行（板: 札に 曲・入れるアルバム・公開範囲。カテゴリも同じ形で）。
    ///
    /// 2026-10-03 判断: **「詳しい設定」に畳む**（計画9・`UploadDetails`）。機能は消さない。
    /// 既定値（全体に公開・曲なし・アルバムなし）のまま投稿できるので、いちばん多い道では開かない
    private var rowsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            JPCard {
                detailsToggle.viewTypeBoundary()
                if showsDetails {
                    JPCardDivider()
                    detailRows
                }
            }
            // 付けた曲は試し聴きできる形で出す（アートワーク・アーティスト・再生）
            if showsDetails, let song = model.song {
                SongRow(song: song)
            }
            // 公開範囲を変えられない理由（送りかけの写真がある間だけ）。**畳んでいても出す**
            if let reason = model.visibilityLockReason {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(WebTheme.text3)
                    .padding(.horizontal, 4)
            }
            // 公開範囲の説明（何が起きるかを先に言う）。**畳んでいても出す**（レビュー 2026-10-03）
            // ——「ウェブサイトにも載り、検索から…」が見えないまま、意図せず公開させない
            Text(model.published
                 ? model.audience.photoNote(daily: model.isDaily)
                 : Audience.privatePhotoNote)
                .font(.caption)
                .foregroundStyle(WebTheme.text3)
                .padding(.horizontal, 4)
                .accessibilityIdentifier("upload.audienceNote")
        }
    }

    /// 「詳しい設定」の中身（前の札の行そのまま）
    @ViewBuilder
    private var detailRows: some View {
        // **送っている間は変えさせない**（公開範囲・カテゴリ・タグも同じ）。
        // 送信は1枚ごとにその時点の値を読むので、同じ束で割れる
        // （Web の AudiencePicker disabled={uploading} と同じ）。
        // アルバムは送信中に選び直せる作り（`onAlbumGone`）なので止めない
        songRow
            .disabled(model.isWorking)
        if !model.albums.isEmpty {
            JPCardDivider()
            albumRow.viewTypeBoundary()
        }
        JPCardDivider()
        // 鍵を控えている写真がある間も変えさせない（`visibilityLocked` の注記）
        audienceRow
            .disabled(model.isWorking || model.visibilityLocked)
        // 1.1.83（資料「SNS をもっと SNS に」①・2026-11-12）: 「SNS にも載せる」の行は無くした。
        // 公開・全体に公開の投稿は、投稿のあとに毎回共有カードが出る（`PostedShareCard`）
        // **選ぶ先が空なら誰にも見えない。** 選びに行く口をここに置く
        if model.published && model.audience == .closeFriends {
            JPCardDivider()
            PostCloseFriendsRow()
            // **送っている間は積ませない。** 積んだ画面は変更が無いとき「払って閉じてよい」
            // （`unsavedLeaveGuard`）を出すので、このシートの「送信中は払って閉じない」を
            // 打ち消すおそれがある（どちらが勝つかは SwiftUI 任せ）
            .disabled(model.isWorking)
        }
        if !model.isDaily { categoryRow }
    }

    @ViewBuilder
    private var categoryRow: some View {
        JPCardDivider()
        PostCategoryRow(category: Binding(get: { model.category }, set: { model.chooseCategory($0) }))
            .disabled(model.isWorking)
    }

    /// 「この写真を見て撮影」（2026-10-14・`InspiredBy`）。**詳しい設定に畳まない**——「写真から、次の旅が
    /// 始まる」の入口なので、いつも見える所に1行。任意（付けずに投稿できる）。
    /// 行の形は曲の行と同じ（板 Upload の札の行）。選んだら小さな写真と題・作者を出す
    private var inspiredCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            JPCard {
                inspiredRow
                    // 送っている間は変えない（1枚目に付けるかを送りながら決めている）
                    .disabled(model.isWorking)
            }
            if model.inspired != nil {
                Text(L("投稿のうち1枚に付きます。元の写真が非公開になっていたら付きません。",
                       "Attached to one photo of the post. It won't attach if the original is no longer public."))
                    .font(.caption)
                    .foregroundStyle(WebTheme.text3)
                    .padding(.horizontal, 4)
            }
        }
    }

    @ViewBuilder
    private var inspiredRow: some View {
        if let pick = model.inspired {
            Menu {
                Button { showInspiredPicker = true } label: {
                    Label(L("選び直す", "Choose another"), systemImage: "photo.on.rectangle")
                }
                Button(role: .destructive) { model.inspired = nil } label: {
                    Label(L("外す", "Remove"), systemImage: "xmark")
                }
            } label: {
                JPRowLabel(title: L("この写真を見て撮影", "Inspired by"),
                           detail: [pick.label, pick.authorName ?? ""].filter { !$0.isEmpty }
                               .joined(separator: PhotoMetaLine.separator),
                           icon: AnyView(inspiredThumb(pick)))
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityLabel(L("この写真を見て撮影: \(pick.label)", "Inspired by: \(pick.label)"))
            .accessibilityHint(L("選び直す、外す", "Choose another or remove"))
            .accessibilityIdentifier("upload.inspired")
        } else {
            Button { showInspiredPicker = true } label: {
                // 2026-11-12 判断（案 02）: 印は「写真と矢印」。構図（camera.viewfinder）と同じ印で紛れていた
                JPRowLabel(title: L("この写真を見て撮影（任意）", "Inspired by (optional)"),
                           systemImage: UploadDetails.inspiredSymbol,
                           value: L("元の写真を付ける", "Add"))
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("upload.inspired")
        }
    }

    /// 選んだ元の写真の小さな画像（行のアイコンの場所・24pt の枠に収める）
    private func inspiredThumb(_ pick: InspiredBy.Pick) -> some View {
        RemoteImage(url: pick.thumbURL.flatMap(URL.init(string:)))
            .frame(width: 24, height: 24)
            // 2026-11-12 判断（案 02）: 白 20% の縁は字の段に無いのでやめ、角を段の 6（`JPRadius.xs`）に
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
    }

    /// 「一緒に行った人」の行（最高の案 21h）。押すと、おたがいにフォローしている人から選ぶシート。
    /// 選んだ人の名前を並べ、相手が認めると写真に名前が出ることを1行で添える
    ///
    /// 前後の「題」「説明」と同じ、欄の名前と箱（板 CompanionPick: 高さ48、角12、縁つき。2026-12-27 判断。前は枠も地も無い行だった）
    private var companionsRow: some View {
        let names = PhotoCompanions.fieldText(model.companions)
        return VStack(alignment: .leading, spacing: 6) {
            JPFieldTitle(PhotoCompanions.title)
            Button { showCompanionPicker = true } label: {
                HStack(spacing: JPSpace.xs) {
                    Text(names ?? PhotoCompanions.addHint)
                        .font(.subheadline)
                        .foregroundStyle(names == nil ? WebTheme.placeholder : WebTheme.text)
                        .multilineTextAlignment(.leading)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.system(size: JPRowStyle.chevronSize, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(JPRowStyle.chevronOpacity))
                }
                .jpFieldBox()
                .contentShape(RoundedRectangle(cornerRadius: JPRadius.field))
            }
            .buttonStyle(.plain)
            .disabled(model.isWorking)
            .accessibilityLabel(PhotoCompanions.title)
            .accessibilityValue(names ?? PhotoCompanions.addHint)
            .accessibilityIdentifier("upload.companions")
            if !model.companions.isEmpty {
                Text(PhotoCompanions.acceptNote)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .padding(.horizontal, 4)
            }
        }
        .sheet(isPresented: $showCompanionPicker) {
            CompanionPickSheet(initial: model.companions) { model.companions = $0 }
        }
    }

    private var songRow: some View {
        SongChoiceRow(song: $model.song) { showSongPicker = true }
    }

    private var albumRow: some View {
        Menu {
            Button { model.selectedAlbumId = nil } label: {
                PostChoiceLabel(title: L("入れない", "None"), selected: model.selectedAlbumId == nil)
            }
            ForEach(model.albums) { album in
                Button { model.selectedAlbumId = album.id } label: {
                    PostChoiceLabel(title: albumTitle(album), selected: model.selectedAlbumId == album.id)
                }
            }
        } label: {
            JPRowLabel(title: L("入れるアルバム", "Add to album"), systemImage: "rectangle.stack",
                       value: model.albums.first { $0.id == model.selectedAlbumId }.map(albumTitle) ?? L("入れない", "None"))
        }
        .buttonStyle(JPRowButtonStyle())
    }

    private func albumTitle(_ album: Album) -> String {
        album.title.isEmpty ? L("無題のアルバム", "Untitled album") : album.title
    }

    /// 「地図に位置を載せる（約1kmに丸める）」の1行（2026-10-18 判断・`UploadViewModel.attachesLocation`）。投稿の全部の写真に効く。
    /// 人ごとに端末に覚える（`UploadLocationPreference`）。軌道は「SNS にも載せる」と同じ暗い真鍮
    /// （板: Toggle のオン＝accent-deep。黒地の上）。
    ///
    /// 2026-11-16 判断（使い勝手の見直し A11・模型 MBEk の A11）: 撮影地の欄の上の3行の札（名前と2行の説明）をやめ、
    /// 欄の下の1行に縮めた。**切り替えと既定（オン）はそのまま**（プライバシーにかかわるので既定は変えない）。
    /// 写真の位置から撮影地を入れたかは欄の下の一言（`UploadPlaceStatus`）が言う。長い説明は読み上げの説明に残す
    private var locationToggle: some View {
        Toggle(isOn: Binding(get: { model.attachesLocation },
                             set: { model.setAttachesLocation($0) })) {
            Text(UploadDetails.uploadLocationLineTitle)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .tint(WebTheme.accentDeep)
        // 送っている間は変えさせない（送る中身は1枚ずつ作り直すので、途中で変わると写真ごとに割れる）
        .disabled(model.isWorking)
        .padding(.horizontal, 4)
        .frame(minHeight: WebTheme.minTapTarget)
        .accessibilityHint(UploadDetails.uploadLocationToggleNote(attaches: model.attachesLocation))
        .accessibilityIdentifier("upload.attachLocation")
    }

    /// 写真から見つけた候補の札（無いときは `placeStatus`）
    private func placeCandidateArea(_ item: PendingPhoto) -> some View {
        PlaceCandidateSection(area: placeCandidates.area(for: item, attaches: model.usesLocation),
                              note: placeCandidates.choiceNote(for: item, attaches: model.usesLocation),
                              fromDraft: placeCandidates.fromDraft.contains(item.id),
                              holds: focusedField != nil, disabled: model.isWorking,
                              onPick: { candidate in
                                  placeCandidates.notePicked(candidate, for: item)
                                  placeChipPicks[item.id] = candidate.chip
                                  guard let hints = placeSearch?.hints else { return }
                                  Task { await placeCandidates.learnClock(from: candidate, for: item, in: { shownItems }, hints: hints) }
                              },
                              // 欄を空にして、候補の札に戻す（打ちたい人は欄を押す）
                              onChange: {
                                  placeCandidates.undoPick(&model.photoBinding(item).wrappedValue)
                                  if let hints = placeSearch?.hints { placeCandidates.forgetClock(of: item, in: shownItems, hints: hints) }
                              },
                              offersFind: placeCandidates.foundNothing(for: item, attaches: model.usesLocation),
                              onFind: { await placeCandidates.opensPicker(for: item, access: $0, in: { shownItems }) },
                              onChoose: { choosePlacePhoto($0, for: item) },
                              line: { placeLine(item).viewTypeBoundary() },
                              rest: {
                                  VStack(alignment: .leading, spacing: 6) {
                                      placeChipRow(item)
                                      PlaceAskAILink(isShown: placeCandidates.foundNothing(for: item, attaches: model.usesLocation)
                                                        && !model.savedAskedAI.contains(item.id),
                                                     disabled: model.isWorking) { placeCandidates.allowedAI(in: shownItems) }
                                  }.viewTypeBoundary()
                              })
    }

    /// 撮影地の欄の下の一言（真鍮 12）と「変える」、候補のチップ（2026-11-16 判断・A11・`UploadPlaceStatus`）
    @ViewBuilder
    private func placeStatus(_ item: PendingPhoto) -> some View {
        placeLine(item)
        placeChipRow(item)
    }

    @ViewBuilder
    private func placeLine(_ item: PendingPhoto) -> some View {
        let status = placeStatusOf(item)
        if let line = status.line {
            PlaceStatusLine(text: line, disabled: model.isWorking, onChange: !status.offersChange ? nil : {
                // 欄を空にして候補を出し、字を打てるようにする（空にしたので写真の座標も送らない・`locationClearedByUser`）
                model.photoBinding(item).wrappedValue.location = ""
                placeFocusRequests[item.id, default: 0] += 1
            })
        }
    }

    @ViewBuilder
    private func placeChipRow(_ item: PendingPhoto) -> some View {
        if placeStatusOf(item).showsChips {
            let chips = placeChips(for: item)
            if !chips.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: JPSpace.xs) {
                        ForEach(chips) { chip in placeChip(chip, itemId: item.id).viewTypeBoundary() }
                    }
                }
                .accessibilityIdentifier("upload.place.chips")
            }
        }
    }

    /// その写真のチップ（すぐ近くの観光スポット → 写真の近くの場所 → 残りの観光スポット → 最近使った撮影地・
    /// `UploadPlaceStatus.chips`）。写真の位置から入れた回は、最近使った撮影地を混ぜない。
    /// 位置の無い写真は最近使った撮影地だけ（ほかの写真の位置から見つけた所は、候補の札に出る）
    private func placeChips(for item: PendingPhoto) -> [UploadPlaceStatus.Chip] {
        let recent = placeStatusOf(item).showsRecentChips ? recentPlaceNames : []
        guard item.prepared.coords != nil else { return UploadPlaceStatus.chips(nearSpots: [], recent: recent) }
        let center = placeHints.center(for: item, in: model.items, attaches: model.usesLocation)
        var near: [OfficialSpot] = []
        var closeSpot = false
        if let center {
            near = placeHints.nearSpots(around: center.coords)
            closeSpot = near.first?.coords.map {
                TravelDistance.kilometers(from: center.coords, to: $0) <= UploadPlaceStatus.closeSpotKm
            } ?? false
        }
        let nearby = placeHints.nearby(for: item, in: model.items, attaches: model.usesLocation)
        return UploadPlaceStatus.chips(nearSpots: near, nearby: nearby, recent: recent, closeSpot: closeSpot)
    }

    /// 候補のチップ1つ（模型: 高さ 36・白 14%・字 13。最近使った撮影地は頭に「最近」）。当たりは 44
    private func placeChip(_ chip: UploadPlaceStatus.Chip, itemId: UUID) -> some View {
        Button {
            placeChipPicks[itemId] = chip
        } label: {
            HStack(spacing: 6) {
                if case .recent = chip {
                    Text(L("最近", "Recent"))
                        .foregroundStyle(WebTheme.text3)
                }
                Text(chip.name)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(1)
            }
            .font(JPFont.footnote)
            .padding(.horizontal, JPSpace.s)
            .frame(height: UploadPlaceChipLayout.height)
            .background(Color.white.opacity(UploadPlaceChipLayout.fillOpacity), in: Capsule())
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.isWorking)
        .accessibilityLabel(UploadPlaceChipLayout.label(chip))
        .accessibilityIdentifier("upload.place.chip")
    }

    /// 公開範囲（板: 1行。全体・フォロワー・親しい友達・非公開の4択）
    private var audienceRow: some View {
        PostVisibilityRow(published: model.published, audience: model.audience) { choice in
            model.chooseVisibility(published: choice.published, audience: choice.audience)
        }
        // UI テストが非公開を選ぶ目印（`UploadPreviewTests`・札 #409）
        .accessibilityIdentifier("upload.audience")
    }

    /// タグ（まとめて同じものが付く）
    private var tagsAndCategory: some View {
        // タグの候補を先頭に並べる（札 #622。札は増やさない）
        TagField(tagsText: $model.tagsText, suggested: model.suggestedTags, suggestedFromAI: model.suggestedTagsFromAI)
            .disabled(model.isWorking)
            // カテゴリを写真から1つ入れる（`UploadViewModel.fillCategory`）。欄が出ている間だけ
            .task(id: model.categoryKey) { await model.fillCategory() }
    }

    /// 読めなかった写真（時間切れ・iCloud から落とせなかった）を読み直す口（2026-10-03）。
    /// 「残りをやめる」と同じ縁取りの丸ボタン（線のボタン・高さ 44pt）。文言は今日の一問の再試行と同じ
    private func retryUnreadableButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(Labels.Common.retry).jpPillButton(.outline)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("upload.retryUnreadable")
    }

    /// 送信の途中・失敗の知らせと、残りをやめる口
    @ViewBuilder
    private var progressAndErrors: some View {
        // 2026-11-12 判断（案 02・DesignSystem 06）: 失敗・圏外は起きた所（上）に、危険の色の 13pt と丸に！の印。
        // トーストにしない。書いた題・説明・選んだ写真は消さない
        if connectivity.isOffline && !model.items.isEmpty && !model.isWorking {
            alertLine(UploadSummary.offlineNote)
                .accessibilityIdentifier("upload.offline")
            if offlineCanSaveDraft {
                Button { saveDraftAndClose(update: closeChoice == .update) } label: {
                    Text(L("下書きに保存", "Save draft")).jpPillButton(.outline)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("upload.offline.saveDraft")
            }
        }
        if let error = model.errorMessage {
            alertLine(error)
        }
        // 送れなかった写真があれば、そこから送り直す口（「2枚目からもう一度」）。圏外の間は出さない（押しても届かない）
        if let from = model.resendFrom, !model.items.isEmpty, !model.isWorking, !connectivity.isOffline {
            Button { sendInBackground() } label: {
                Text(UploadSummary.resendTitle(from: from)).jpPillButton(.outline)
            }
            .buttonStyle(.plain)
            .disabled(!model.canSubmit)
            .accessibilityIdentifier("upload.resend")
        }
        if model.canRetryUnreadable {
            retryUnreadableButton { model.retryUnreadable() }
            // 読み直しても読めない写真（写真へのアクセスを許していない・消された）を外す口（2026-12-06・札 #793）。
            // 無いと、知らせと「もう一度読み込む」が消えず、下書きにも残り続けた
            Button { model.dropUnreadable() } label: {
                Text(L("読み込めなかった写真を外す", "Remove photos that didn't load")).jpPillButton(.outline)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("upload.dropUnreadable")
        }
        if model.isWorking && model.items.count > 1 {
            // **やめられるようにする。** いま上げている1枚は最後まで通す
            // （途中で切ると S3 に迷子が残る）。残りは始めない
            Button(role: .destructive) { model.cancel() } label: {
                Text(L("残りをやめる", "Stop the rest")).jpPillButton(.outline)
            }
            .buttonStyle(.plain)
        }
    }
}

/// 選んだ写真の帯の寸法（板 `project/Upload.dc.html`: v2 で 84×104・間 8（v1 は 96×120・間 10）、
/// 右上の外す丸は見た目 28・押せる所 44 で、写真の右上の角から右へ・上へ 14 はみ出す）。
///
/// 2026-10-14 判断: v2 の板は外す印を写真の角の内側（30 の枠に 18 の丸）に入れたが、**外す丸は v1 の形のまま**
/// にした——小さな丸は押し間違えやすく、下の押せる範囲の調整（2026-10-07）を保つため。帯の間が 8 になったので、
/// 押せる範囲を寄せる量は 6 になる（見た目の位置は同じ・下の式で決まる）
///
/// 🔴 **2026-10-07 判断: 丸は板の位置のまま、押せる範囲だけ左へずらす（間 10 のとき 4）。** 板どおりに
/// 押せる範囲を 14 はみ出させると、帯の間（10）を越えて隣の写真に 4 重なり、隣の写真の左上を
/// 押したつもりで1つ前の写真が外れた（2026-10-01 の既知の残り）。見た目（丸の位置と大きさ）は
/// 変えない——押せる範囲（見えない）を、丸が収まる範囲で寄せるだけ。44 も保つ
/// 撮影地の候補のチップと「変える」の寸法（2026-11-16 判断・A11・模型 MBEk の A11: 高さ 36・白 14%・字 13）
enum UploadPlaceChipLayout {
    /// 見た目の高さ（当たりは 44）
    static let height: CGFloat = 36
    /// 地の白の濃さ（黒地の上）
    static let fillOpacity: Double = 0.14
    /// 「変える」の当たり（44）が一言の行（12pt の字・約 16pt）から上下にはみ出す量。行の高さは広げない
    static let changeOverhang: CGFloat = (WebTheme.minTapTarget - 16) / 2

    /// 読み上げ（何が入るかを言う）
    static func label(_ chip: UploadPlaceStatus.Chip) -> String {
        switch chip {
        case .spot(let spot): return L("観光スポット \(spot.name) を撮影地に入れる", "Use the spot \(spot.name) as the place")
        case .nearby(let place): return L("近くの場所 \(place.name) を撮影地に入れる", "Use the nearby place \(place.name)")
        case .recent(let name): return L("最近使った撮影地 \(name) を入れる", "Use your recent place \(name)")
        }
    }
}

enum UploadStripLayout {
    /// 写真と写真の間（v2 の板 gap 8。v1 は 10）
    static let spacing: CGFloat = 8
    /// 写真がまだ無いときの「写真を選ぶ」「撮る」の大きな枠（案「投稿まわりのデザイン」02 の 120×150・2026-11-12）
    static let emptyTileWidth: CGFloat = 120
    static let emptyTileHeight: CGFloat = 150
    /// 1枚の大きさ（v2 の板 84×104。v1 は 96×120）。「追加」の枠も同じ
    static let thumbWidth: CGFloat = 84
    static let thumbHeight: CGFloat = 104
    /// 左上の順番の丸（v2: 最小 22・12pt の太字・黒 60%）
    static let numberSize: CGFloat = 22
    /// 「追加」の真鍮の点線の濃さ（v2 の板 `rgba(201,166,107,.6)`）
    static let addBorderOpacity = 0.6
    /// 外す丸の見た目の大きさ（板 28）
    static let removeDot: CGFloat = 28
    /// 外す丸が押せる範囲（CLAUDE.md の最小 44）
    static let removeHit: CGFloat = 44
    /// 丸（44 の枠の真ん中に置いたとき）を写真の右上の角から右へ・上へずらす量（板 right/top -14）
    static let removeOffset: CGFloat = 14
    /// 押せる範囲を右へずらす量。**帯の間を越えない**
    static let removeHitOffsetX: CGFloat = min(removeOffset, spacing)
    /// 押せる範囲を左へ寄せたぶん、丸を戻す（見た目の位置は `removeOffset` のまま）
    static let removeDotNudge: CGFloat = removeOffset - removeHitOffsetX

    /// 押せる範囲が写真の右の端から右へはみ出す量（隣の写真に重なってはいけない）
    static var hitOverhangRight: CGFloat { removeHitOffsetX }
    /// 丸の見た目の右の端が、写真の右の端から右へはみ出す量（板どおり 6）
    static var dotOverhangRight: CGFloat {
        removeHitOffsetX + removeDotNudge - (removeHit - removeDot) / 2
    }
    /// 丸が押せる範囲に収まっているか（ずらした丸の右の端が枠の中）
    static var dotInsideHit: Bool {
        (removeHit + removeDot) / 2 + removeDotNudge <= removeHit
    }
}

/// 投稿の画面で打っている欄（写真ごとの題・説明）。焦点（`@FocusState`）と送り先（`.id`）に使う（#607）
enum UploadFieldFocus: Hashable {
    case title(UUID)
    case caption(UUID)
}

extension UploadView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = UploadView
        typealias D = ViewTypeDepth
        return [
            ("captionField", D.type { (v: V) in v.captionField }),
            ("body", V.Body.self),
            ("uploadPage", D.type { (v: V) in v.uploadPage }),
            ("uploadLifecycle", D.type { (v: V) in v.uploadLifecycle }),
            ("alertLine", D.type { (v: V, a: String) in v.alertLine(a) }),
            ("spotBanner", D.type { (v: V, a: UploadSpotTarget) in v.spotBanner(a) }),
            ("topBlock", D.type { (v: V) in v.topBlock }),
            ("draftsEntryRow", D.type { (v: V) in v.draftsEntryRow }),
            ("photosBlock", D.type { (v: V) in v.photosBlock }),
            ("emptyPickers", D.type { (v: V) in v.emptyPickers }),
            ("emptyPicker", D.type { (v: V, a: String, b: String, c: @escaping () -> Void) in v.emptyPicker(symbol: a, title: b, action: c) }),
            ("libraryStageView", D.type { (v: V) in v.libraryStageView }),
            ("libraryFooter", D.type { (v: V) in v.libraryFooter }),
            ("formScroll", D.type { (v: V) in v.formScroll }),
            ("formLoads", D.type { (v: V) in v.formLoads }),
            ("form", D.type { (v: V) in v.form }),
            ("submitBar", D.type { (v: V) in v.submitBar }),
            ("stopLoadingButton", D.type { (v: V) in v.stopLoadingButton }),
            ("previewButton", D.type { (v: V, a: Bool, b: Bool) in v.previewButton(loading: a, fullWidth: b) }),
            ("postButton", D.type { (v: V) in v.postButton }),
            ("strip", D.type { (v: V) in v.strip }),
            ("editHint", D.type { (v: V) in v.editHint }),
            ("thumb", D.type { (v: V, a: PendingPhoto, b: Int) in v.thumb(a, index: b) }),
            ("addTile", D.type { (v: V) in v.addTile }),
            ("groupChoice", D.type { (v: V) in v.groupChoice }),
            ("segment", D.type { (v: V, a: String, b: Bool, c: @escaping () -> Void) in v.segment(a, selected: b, action: c) }),
            ("detailSection", D.type { (v: V) in v.detailSection }),
            ("perPhotoLink", D.type { (v: V) in v.perPhotoLink }),
            ("detailFields", D.type { (v: V, a: [PendingPhoto]) in v.detailFields(a) }),
            ("autoSpotToggle", D.type { (v: V, a: UploadViewModel.AutoSpotRow, b: UUID) in v.autoSpotToggle(a, itemId: b) }),
            ("count", D.type { (v: V, a: String, b: Int) in v.count(a, limit: b) }),
            ("detailsToggle", D.type { (v: V) in v.detailsToggle }),
            ("rowsCard", D.type { (v: V) in v.rowsCard }),
            ("detailRows", D.type { (v: V) in v.detailRows }),
            ("inspiredCard", D.type { (v: V) in v.inspiredCard }),
            ("inspiredRow", D.type { (v: V) in v.inspiredRow }),
            ("inspiredThumb", D.type { (v: V, a: InspiredBy.Pick) in v.inspiredThumb(a) }),
            ("companionsRow", D.type { (v: V) in v.companionsRow }),
            ("songRow", D.type { (v: V) in v.songRow }),
            ("albumRow", D.type { (v: V) in v.albumRow }),
            ("locationToggle", D.type { (v: V) in v.locationToggle }),
            ("placeCandidateArea", D.type { (v: V, a: PendingPhoto) in v.placeCandidateArea(a) }),
            ("PlaceCandidateSection.body", PlaceCandidateSection<AnyView, AnyView>.Body.self),
            ("PlaceStatusLine.body", PlaceStatusLine.Body.self),
            ("PlaceFindButton.body", PlaceFindButton.Body.self),
            ("PlaceAskAILink.body", PlaceAskAILink.Body.self),
            ("placeLine", D.type { (v: V, a: PendingPhoto) in v.placeLine(a) }),
            ("placeStatus", D.type { (v: V, a: PendingPhoto) in v.placeStatus(a) }),
            ("placeChip", D.type { (v: V, a: UploadPlaceStatus.Chip, b: UUID) in v.placeChip(a, itemId: b) }),
            ("audienceRow", D.type { (v: V) in v.audienceRow }),
            ("tagsAndCategory", D.type { (v: V) in v.tagsAndCategory }),
            ("retryUnreadableButton", D.type { (v: V, a: @escaping () -> Void) in v.retryUnreadableButton(a) }),
            ("progressAndErrors", D.type { (v: V) in v.progressAndErrors }),
        ]
    }
}
