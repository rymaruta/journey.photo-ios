import SwiftUI

/// 探す。写真（題・撮影地・タグ）と人の両方を1画面で。
///
/// 2026-12-24 判断（札 #1059）: 約 2,500 行の1ファイルを、意味のまとまりごとに分けた（見た目と動きは変えない）。
/// 状態と body の組み立て・読み込みの配線はこのファイル。ほかは同じ型の拡張:
/// - `SearchView+Input.swift`: 欄・候補・送る・文の読み取り
/// - `SearchView+Chips.swift`: 種類・カテゴリ・タグ・季節と時間帯の札
/// - `SearchView+Discovery.swift`: 最初の画面の段・場所の札・積む画面
/// - `SearchView+Sections.swift`: 写真の段（今日の一問・人気の撮影地・季節・おすすめ・色・機材）
/// - `SearchView+Results.swift`: 結果（人・撮影スポット・写真・0件）
/// - `SearchViewModel.swift`: 写真の絞り込みと人の検索
///
/// 🔴 状態と、拡張から使う部品の `private` は外してある（Swift の `private` は別ファイルの拡張から読めない）。
/// 状態が `private` でなくなった分、メンバーごとの初期化では外から状態まで渡せてしまうので、受け取る値だけの `init` を明示する
struct SearchView: View {

    // 起動直後の停止の切り分け（UI テストのときだけ・`PerfRecorder.event`・2026-11-07 札 #435 / #429）: 作られた時刻
    private let perfInit: Void = PerfRecorder.shared.event("SearchView.init")

    /// 見出しはどの画面でも同じ（`AppHeaderItems`）。未読の数と、
    /// お知らせを開く口は `RootView` が持っている
    var unread: Int = 0
    var onOpenNotifications: () -> Void = {}
    /// 見出しの吹き出しの点（受信箱に未読の会話がある・2026-11-10 札 #505）
    var messagesUnread = false

    @EnvironmentObject var environment: AppEnvironment
    /// 電波があるか（無いときは上に帯・2026-11-12 第2章）
    @EnvironmentObject var connectivity: Connectivity
    /// **「見せない」が変わったら控えを捨てるため**に見ている
    @EnvironmentObject private var hidden: ModerationStore
    /// 最近の検索を人ごとに覚えるため（`RecentSearchesStore`・2026-11-14 判断）
    @EnvironmentObject var auth: AuthStore
    /// タブの切り替え（「地図で見る」）。**`TabRouter.shared` を直に見る**（ほかの画面と同じ）
    /// ——`@EnvironmentObject` はどこからも配られておらず、開いた瞬間に落ちた（verify.sh の NG）
    var tabRouter: TabRouter { TabRouter.shared }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject var model = SearchViewModel()
    /// 引き下げ・「もう一度」の読み直しの最中
    @State var isReloading = false
    @State var query = ""
    /// 送った字（2026-11-20 判断・札 #662・`SearchSubmit`）。**結果と答えはこの字で出す。** 欄の字（`query`）を打っている間は
    /// 変えない（人を探すときだけ打つたびに追う）。送信のボタン、キーボードの「検索」、最近の語、タグのチップで入れ替わる
    @State var searched = ""
    /// 探す口に焦点があるか。**探すの札の上で見出しの「探す」を押したら、ここに字を打てるようにする**
    /// （2026-10-21・見出しの3つをどのタブにも置いたので、探すの札では押しても何も起きなかった）
    @FocusState var fieldFocused: Bool
    /// 候補を出しているか（札 #797・案A）。**欄を押したら出し、送った・キャンセルした・最近の言葉を押したら閉じる**。
    /// 焦点（`fieldFocused`）とは分ける——候補を流してキーボードが下りても、候補は残す（流して下の候補を見られる）。
    /// 候補から積んだ画面から戻ったときも候補のまま（打った字も残る）
    @State var suggesting = false
    /// 前に探した言葉（新しい順に5つまで・端末の中だけ。2026-11-14 判断・`RecentSearchesStore`）
    @State var recentWords: [String] = []
    /// いまこの画面が出ているか。**詳細・人のページを上に積んでいる間は読み直さない**
    /// （`GalleryView` と同じ形）
    @State var isOnScreen = false
    /// 出ていない間にブロック／通報があった。戻ってきたときに読み直す
    @State private var needsReload = false
    /// 人の結果から落とす「見せない」の写し。**前面が確定したときだけ取り直す**
    @State var dropped = ModerationSnapshot()
    /// 戻るスワイプ途中の `onAppear` で絞らないための印（`FrontConfirm`）
    @State private var front = FrontConfirm()
    @State private var frontSettle: Task<Void, Never>?
    /// 撮影スポットの索引（`OfficialSpotService.fetchIndex` は一度取れば控える）。
    /// 語で探したとき、写真とは別の節でガイドへ案内する（2026-09-30 のレビュー:
    /// 「銀山温泉」で写真0件・ガイドは在るのに案内されない。Web の「さがす」と同じ直し）
    @State var officialSpots: [OfficialSpot] = []
    /// `officialSpots` の新しさ（引き下げで、中身が替わった時だけ入れ替える）
    @State private var heldSpots = HeldSpotIndex()
    /// 撮影スポットの別名（slug → 別名・`fetchAliases`）。取れなければ空で、名前と読みだけで当てる
    @State private var spotAliases: [String: [String]] = [:]
    /// 撮影スポットの節の行の控え（`spotHits`・2026-11-13 札 #590）。参照の型なので、body の中で控えても描き直しは起きない
    @State var spotHitsMemo = SearchSpotHits()
    /// 字をそろえ終えた索引（`SearchSpotHits.prepare`）。当てる材料・別名が替わったら**主スレッドの外で**作り直す
    /// （2026-11-13 判断・札 #590）。作り直している間は前のものを使う
    @State var spotSearchIndex: OfficialSpotIndex.Prepared?
    /// 0件のときの「もしかして」（`SpotSuggest`・最高の案「新しい案」2）。語が変わったときだけ、主スレッドの外で作る
    @State var didYouMean = SpotSuggest.Found()
    /// `spotSearchIndex` を作った世代（`spotMaterialGeneration` のどれで作ったか）
    @State private var spotSearchIndexGeneration: Int?
    /// 当てる材料（`SearchSpotHits.sameMaterial`）か別名が替わったときだけ進む。詳細を重ねただけでは進まない
    @State private var spotMaterialGeneration = 0
    /// 撮影スポットの節を全部出しているか（語が変わったら畳む）
    @State var spotsExpandedFor: String? = nil
    /// 観光スポットの索引の読み込みの段階（場所の札の件数の読み込み中・失敗・札 #524）
    @State var spotIndexLoad = SpotPrefectureIndex.Load.loading
    /// 「もう一度」で読み直している最中
    @State var spotIndexRetrying = false
    /// 県ごと・見どころごとの観光スポットの数（場所の札と季節の札・索引が変わったときだけ数える・札 #797）
    @State var placeCounts = SearchPlaceCounts()
    /// 打っている途中の候補の材料（索引が替わったときだけ、主スレッドの外で作る・`SearchSuggestions.Index`）
    @State var suggestIndex: SearchSuggestions.Index?
    /// 打っている途中の候補（`suggestionsFor` の字で作ったもの）
    @State var suggestions: SearchSuggestions.Result?
    @State var suggestionsFor: String?
    /// 県の一覧を開いた回数（直近60日・場所の札6つの選び方・`PrefectureViewLog`）
    @State var placeViews: [String: Int] = [:]
    /// 最近見た観光スポット（slug・`RecentSpotsStore`）
    @State var recentSpotSlugs: [String] = []
    /// 最近見た観光スポットの行（索引にある物だけ）。**覚えた所を読み直したとき・索引が替わったときだけ作る**
    /// （body のたびに索引の辞書を作らない・`refreshRecentSpots`）
    @State var recentSpots: [OfficialSpot] = []
    /// 場所の札と季節の札の件数を数え直す合図（索引が替わった回数。数えるのは主スレッドの外）
    @State private var placeCountGeneration = 0
    /// 探すから積む画面（最初の画面の段と候補・`SearchDestination`）
    @State var destination: SearchDestination?
    /// 撮影スポットの側で当たるものがある時間帯（`ShootingTime.dayParts(photos: [], spots: officialSpots)`）。
    /// 🔴 **索引が替わったときだけ数える**（2026-11-14 札 #590）。以前は body の中で、時間帯のチップ1つごとに
    /// 全件（3,899 件）を見直していて、×で消した直後・打った直後の止まりの積みに出ていた（Mac の回 1235）
    @State private var spotDayParts = Set<ShootingTime.DayPart>()
    /// 今日の一問（2026-11-12 にホームの上の札から移した）。**取れた日だけ段を出す**（空き地を作らない）
    @State var quiz: DailyQuiz?
    /// 今日の一問に答えたか（札の2行目を変える）
    @State var quizAnswered = false
    /// 文で探したときの読み取り（「京都 紅葉 夜」→ 字「京都」＋秋＋夜・札 #623・`SearchSentence`）。
    /// 欄の字を打ち替えたら捨てる（`SearchSentence.keepsReading`）
    @State var reading: SearchSentence.Reading?
    /// 端末の AI が読んでいる最中（「読み取っています」を出す）
    @State var isReadingSentence = false
    @State var readingTask: Task<Void, Never>?
    /// UI テストのときだけ: 0件の外し方の動きの記録（`PreviewSession.searchReadingProbe`・回 1383 の調べ）
    @State var relaxProbe = ""
    /// 結果を下へ送ったか（明朝の「探す」を畳む・2026-11-16 判断 A10・`SearchHeader`）
    @State private var scrolledDown = false
    /// 段へ飛ぶチップの今の印（今見ている段・2026-12-04）と、送るたびの段の位置の控え（`SearchJumpTracker`）
    @State private var jumpSelected: SearchDiscovery.Jump?
    @State private var jumpTracker = SearchJumpTracker()
    @State private var jumpRequest: SearchJumpRequest?
    /// 飛んで動き終えたら、印を1回追い直し、読み上げの焦点を移った先の段の見出しへ移す（取り消せる待ち）
    @State private var jumpSettle: Task<Void, Never>?
    /// 読み上げの焦点を移す先の段（その段の見出しにだけ `jpHeadingFocus` を渡す）
    @State private var jumpFocusSection: SearchDiscovery.Section?
    @AccessibilityFocusState private var jumpHeadingFocused: Bool
    // 2026-11-21 判断（札 #675）: AI に頼むは別の画面（`AskScreen`）。探すの欄は探すだけで、AI を呼ばない

    /// 親（`RootView`）から渡すのは、未読の数・お知らせを開く口・受信箱の未読だけ
    init(unread: Int = 0, onOpenNotifications: @escaping () -> Void = {}, messagesUnread: Bool = false) {
        self.unread = unread
        self.onOpenNotifications = onOpenNotifications
        self.messagesUnread = messagesUnread
    }

    var body: some View {
        // 探すの重さの記録（UI テストのときだけ・2026-11-13 札 #590）: body の評価回数を、いまの語ごとに数える
        let _ = PerfRecorder.shared.searchBody(query: query)
        // 段ごとの評価回数と、なぜ評価し直したか（UI テストのときだけ・札 #594・地図の `body.map` と同じ形・2026-11-24）
        let _ = PerfTimeline.shared.count("body.search")
        let _ = PerfChangeLog.note(Self.self)
        // 修飾子は元の並びのまま、まとまりごとの関数で順に重ねる
        // 段の頭ごとに型の境目で切る（札 #1068・`viewTypeBoundary`）。修飾子や部品を足すときは近い段に入れて、
        // `ScreenTypeStackTests` の上限（24）を守る
        let page = pageLayout.viewTypeBoundary()
        let loading = withPhotoLoading(page).viewTypeBoundary()
        let typing = withTypingObservers(loading).viewTypeBoundary()
        let index = withSpotIndexObservers(typing).viewTypeBoundary()
        withAppearance(index)
    }

    /// 画面の骨組み: 上の帯（欄の上の札）、結果の送り、下の探す口、積む画面と見出し
    private var pageLayout: some View {
        VStack(spacing: 0) {
            searchHeader.viewTypeBoundary()
            resultsScroller.viewTypeBoundary()
        }
        // 2026-11-25 判断（人間工学の案 4）: 探すの欄を親指の届く下へ（iOS 26 の Apple のアプリと同じ所）。
        // 打ち始めるとキーボードのすぐ上に乗る。曲の再生器が下にあれば、その上に積む（`SearchBottomField`）
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SearchBottomField(content: searchField.viewTypeBoundary())
                .accessibilitySortPriority(SearchReadOrder.field)
        }
        // 最初の画面の段と候補から積む画面（`SearchDestination`）。候補は焦点を外してから積む
        .navigationDestination(item: $destination) { target in
            destinationView(target)
        }
        .webScreen()
        .navigationTitle(Labels.Navigation.searchTab)  // 見た目はロゴ（AppHeaderItems）。この字は次の画面の「戻る」と読み上げに使う
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { AppHeaderItems(unread: unread, onOpenNotifications: onOpenNotifications, messagesUnread: messagesUnread) }
    }

    /// 上の帯。検索中も探す口と種類の切り替えを画面上部に残す。
    /// 結果を下まで見た後に、上へ戻らず語と種類を変えられる。
    private var searchHeader: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            // 電波が無いときの帯は `offlineBand`（`SearchView+Discovery.swift`）
            offlineBand
            // v2（2026-10-14・Search の板）: 大見出し「探す」を明朝で置く。板は 30 だが字の段に無いので
            // いちばん近い Display の 32（`JPFont.photoTitle`・タグの写真の題と同じ段）
            // 2026-11-16 判断（使い勝手の見直し A10）: **下へ送ったら・字を打ったら畳む**（`SearchHeader.showsTitle`）。
            // 最初の画面に見える中身を約 80pt 増やす。何も打たずに頭にいる間は今までどおり出す
            if SearchHeader.showsTitle(scrolledDown: scrolledDown, query: query, focused: suggesting) {
                Text(Labels.Navigation.searchTab)
                    .font(JPFont.photoTitle)
                    .foregroundStyle(WebTheme.text)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("search.title")
                    // 読む順: 見出し「探す」→ 下の欄 → 結果（欄は下に置いたが、読む順は見出しのすぐ後・`SearchReadOrder`）
                    .accessibilitySortPriority(SearchReadOrder.title)
                    .padding(.horizontal, JPSpace.gutter)
                    .transition(.opacity)
            }
            // 2026-11-25 判断（人間工学の案 4）: 探すの欄は下（下のタブのすぐ上・`SearchBottomField`）。ここには置かない
            // 2026-11-16 判断（A10）: 範囲のチップ（すべて・写真・人・タグ・撮影地）は**字を打ってから**出す。
            // 打つ前に押しても効く中身が無い。選んでいる範囲があれば、外せるように残す（`SearchHeader.showsScopeChips`）
            if SearchHeader.showsScopeChips(query: query, scopeIsAll: model.scope == .all, focused: suggesting) {
                scopeChips.viewTypeBoundary()
                    .transition(.opacity)
            }
            // 2026-12-04 判断（owner 採用の案「探すのチップ」）: 最初の画面だけ、段へ飛ぶチップの1列。
            // 送りの外に置くので、下へ流しても上に留まる（`SearchJumpChips`）
            // 読み込みの途中は5つ分の骨組み、読み終えて飛ぶ先が1つなら出さない（`SearchDiscovery.jumpRow`）
            switch SearchDiscovery.jumpRow(discovering: isDiscovering && !suggesting, loading: jumpsLoading,
                                           jumps: SearchDiscovery.jumps(in: discoverySections)) {
            case .hidden:
                EmptyView()
            case .skeleton:
                SearchJumpChipsSkeleton()
                    .transition(.opacity)
            case .chips(let jumps):
                SearchJumpChips(jumps: jumps, selected: jumpSelected) { jump in
                    jumpRequest = SearchJumpRequest(jump: jump, serial: (jumpRequest?.serial ?? 0) + 1)
                }
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2),
                   value: SearchHeader.showsTitle(scrolledDown: scrolledDown, query: query, focused: suggesting))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2),
                   value: SearchHeader.showsScopeChips(query: query, scopeIsAll: model.scope == .all, focused: suggesting))
        .padding(.top, JPSpace.xs)
        .padding(.bottom, JPSpace.s)
        .background(WebTheme.background)
    }

    /// 結果の送り。頭の印・段へ飛ぶチップの追い・引き下げ・下の「探す」をもう一度押したときの頭戻し
    private var resultsScroller: some View {
        ScrollViewReader { proxy in
        ScrollView {
            // 頭の印（下の「探す」をもう一度押したら、ここへ戻す・`TabRouter.searchFocusRequests`）
            Color.clear.frame(height: 0).id(Self.resultsTopID)
                // 下へ送ったかを測る（明朝の「探す」を畳む・`SearchHeader.scrolledDown`）
                .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .scrollView).minY }) { top in
                    let next = SearchHeader.scrolledDown(top: top, was: scrolledDown)
                    if next != scrolledDown { scrolledDown = next }
                }
            VStack(alignment: .leading, spacing: suggesting ? 0 : (isDiscovering ? JPSpace.section : 20)) {
                scrollColumn
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
            // いちばん下まで送ったか（短い最後の段は頭が上まで上がらないので、下に着いたら最後の段のチップを塗る）
            .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .scrollView).maxY }) { bottom in
                jumpTracker.contentBottom = bottom
                followJump()
            }
            .viewTypeBoundary()
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height - $0.safeAreaInsets.bottom }) { visible in
            jumpTracker.visibleBottom = visible
        }
        // 段へ飛ぶチップを押したら、その段まで動かす（動きを減らす設定では動きを付けずに飛ぶ）。
        // 印は押した札にすぐ移し、動いている間は途中の段で動かさない
        .onChange(of: jumpRequest) { _, request in
            guard let request else { return }
            jumpSelected = request.jump
            jumpFocusSection = request.jump.section
            let settle = jumpTracker.lock(reduceMotion: reduceMotion)
            withAnimation(reduceMotion ? nil : .easeOut(duration: SearchJumpTracker.jumpDuration)) {
                proxy.scrollTo(request.jump.section, anchor: .top)
            }
            // 動き終えたら（印を止める時間が切れたら）印を1回追い直す。飛んだ先で画面の位置が動かないと
            // 位置の知らせが来ず、押した札のまま残る（頭で「場所」を押したときなど）。
            // 読み上げの焦点は、押したチップから移った先の段の見出しへ移す
            jumpSettle?.cancel()
            jumpSettle = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(settle * 1_000_000_000))
                guard !Task.isCancelled else { return }
                followJump()
                jumpHeadingFocused = true
            }
        }
        // 頭に戻った・頭から出たときも印を追い直す（頭にいる間はどれも塗らない）
        .onChange(of: scrolledDown) { _, _ in followJump() }
        .onDisappear { jumpSettle?.cancel() }
        // 結果だけを引き下げて読み直す。検索欄は固定したまま。
        .refreshable { await reloadAll() }
        // 候補を流したらキーボードを下ろす（候補の下の方を見られるように）
        .scrollDismissesKeyboard(.immediately)
        // 2026-11-14 判断（点検「画面と手ざわり」）: **探すを開いたまま下の「探す」をもう一度押したら、
        // 結果を頭へ戻して探す口に字を打てるようにする。** 詳細を積んでいた回は iOS が根へ戻すだけ
        // （`TabRouter.searchRootOnScreen` を押した瞬間に見る）
        .tabRouterHooks { tabRouter in
            Color.clear.onChange(of: tabRouter.searchFocusRequests) { _, _ in
                guard isOnScreen else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) {
                    proxy.scrollTo(Self.resultsTopID, anchor: .top)
                }
                fieldFocused = true
            }
        }
        }
    }

    /// 送りの中身。候補・発見の顔・結果のどれを出すかを決める
    @ViewBuilder
    private var scrollColumn: some View {
        // 2026-11-21 判断（札 #675）: 頼みの形の字を打ったときは、結果（候補）のいちばん上に「✦ AI に頼む」の1行。
        // 押すと AI の画面へ字を持って移る（押すまで AI は呼ばない）
        if SearchSubmit.showsAskRow(text: query, scope: model.scope) {
            askRow.viewTypeBoundary()
        }
        if suggesting {
            // 2026-12-02 判断（札 #797・案A）: **欄を押した後は、結果の代わりに候補**（`SearchSuggestionsView`）。
            // 欄が空なら 近く・場所・季節・最近見た所・最近の検索、打っている途中は段に分けた候補。
            // キーボードの「検索」・候補の「写真を見る」で送ると、今までの結果（写真・観光スポット・人）に戻る
            suggestionsPanel.viewTypeBoundary()
        } else {
        // 文で探したら、どう読んだかを結果のいちばん上に（札 #623・押すと外れる）
        if isReadingSentence || SearchSentence.showsReading(reading, query: searched, filter: model.timeFilter) {
            readingSection.viewTypeBoundary()
        }
        if isDiscovering {
            // **何も打っていないときは「発見」の顔**（板 11）。段の並びは
            // `SearchDiscovery`、段の間は v2 で 32（`JPSpace.section`・板は 36）
            ForEach(discoverySections) { section in
                discoverySection(section).viewTypeBoundary()
                    // 今見ている段を追う（段へ飛ぶチップの印・`SearchDiscovery.current`）
                    .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .scrollView).minY }) { top in
                        jumpTracker.tops[section] = top
                        followJump()
                    }
                    .onDisappear { jumpTracker.tops[section] = nil }
                    // 飛んだ後の読み上げの焦点（飛ぶ先の段の見出しだけ）
                    .environment(\.jpHeadingFocus, jumpFocusSection == section ? $jumpHeadingFocused : nil)
                    .searchJumpAnchor(section)
            }
        } else {
            // 🔴 **0件の文と「地図で撮影地を探す」はチップのすぐ下に**（2026-10-21・run 609 の 11b）。
            // 結果の場所（絞り込みの段の下）に出すと、打っている間はキーボードの裏に隠れて
            // 「何も起きない」に見えた。0件の間は季節・時間帯のチップも畳む（選んでいれば外せるよう残す）
            let zeroHit = zeroHitOnTop
            if zeroHit {
                emptyPhotoResults.viewTypeBoundary()
            }
            // 探し始めたら絞り込みを出す。**板 11（発見の顔）には無い**ので、
            // 発見の間は置かない
            // 人を探しているときは写真の絞り込みを出さない（効かない札を置かない）
            if model.scope.showsPhotos {
                if Self.showsTimeChips(zeroHit: zeroHit, timeFilterEmpty: model.timeFilter.isEmpty) {
                    shootingTimeChips.viewTypeBoundary()
                }
                // 2026-11-16 判断（A10）: 0件の間は種類のチップも畳む（キーボードの上に「見つかりませんでした」と
                // 「地図で撮影地を探す」だけを置く）。選んでいる種類があれば外せるよう残す
                if Self.showsCategoryChips(zeroHit: zeroHit, categoryChosen: model.category != nil) {
                    categoryChips.viewTypeBoundary()
                }
            }
            // 撮影地ではタグのチップを出さない（押しても枚数と結果が合わない）。0件の間は畳む（A10）
            if model.scope.showsTagChips, !zeroHit {
                tagChips.viewTypeBoundary()
            }
        }
        results
        }
    }

    /// 読み込みの配線: 限定公開の読み出し口の替わりと、期限切れの画像の取り直し
    private func withPhotoLoading(_ content: some View) -> some View {
        content
        // 最初の読み込みと、**限定公開の読み出し口が替わったとき**（ログアウト・
        // 別の人のログイン）の読み直し。替わった後に届くので前の人の口を通らない
        .task {
            for await epoch in await environment.gallery.restrictedChanges() {
                await model.loadPhotos(environment: environment, epoch: epoch)
            }
        }
        // 限定公開の写真の画像が期限切れで割れたら、限定公開だけ取り直して新しい URL をもらう
        // （2026-10-18・札 #294）。**この画面の写真のときだけ**・15秒に1回まで。
        // **人は替わっていない**ので選択は外さない（回は進めない）。`force` なし＝全件の控えはそのまま
        .task {
            var gate = SignedImageRefetchGate()
            for await url in SignedImageExpiry.signals() {
                guard model.everything.containsImageURL(url), gate.shouldRefetch(after: url, now: Date()) else { continue }
                await environment.gallery.expireRestricted(containing: url)
                await model.reloadPhotos(environment: environment)
            }
        }
    }

    /// 撮影スポットの索引・別名・候補の材料・札の件数を、替わったときだけ作り直す配線
    private func withSpotIndexObservers(_ content: some View) -> some View {
        content
        // 場所の札と季節の札の件数・時間帯の控えは、索引が変わったとき（届いた・詳細を重ねた）だけ数え直す
        .onChange(of: officialSpots) { old, spots in
            // 書き換わった回数と時間を語ごとに数える（UI テストのときだけ・2026-11-14 札 #590）
            PerfRecorder.shared.searchSpotsChanged {
                // 札の件数は主スレッドの外で数える（`placeCountGeneration` の task）
                placeCountGeneration += 1
                refreshRecentSpots(in: spots)
                spotDayParts = ShootingTime.dayParts(photos: [], spots: spots)
                // 当てる材料が替わったときだけ、語で当てる索引を作り直す（詳細を重ねただけでは作り直さない・札 #590）
                if !SearchSpotHits.sameMaterial(old, spots) { spotMaterialGeneration += 1 }
            }
        }
        .onChange(of: spotAliases) { _, _ in
            spotMaterialGeneration += 1
        }
        // 場所の札と季節の札の件数（札 #797）。索引が替わったときだけ、主スレッドの外で数える
        .task(id: placeCountGeneration) {
            let spots = officialSpots
            guard !spots.isEmpty else { return }
            let counted = await OffMain.run { SearchPlaceCounts.count(spots) }
            guard !Task.isCancelled else { return }
            placeCounts = counted
        }
        // 打っている途中の候補の材料（札 #797）。当てる材料が替わったときだけ、主スレッドの外で作る
        .task(id: spotMaterialGeneration) {
            let spots = officialSpots
            guard !spots.isEmpty else { return }
            let built = await OffMain.run { SearchSuggestions.Index(spots: spots) }
            guard !Task.isCancelled else { return }
            suggestIndex = built
        }
        // 打つたびに候補を作り直す（主スレッドの外・3,000件を超える行に当てる）。欄を押している間だけ。
        // 次の字を打ったら、前の字の分は取り消す（`OffMain.run`）
        .task(id: SuggestNeed(query: query, focused: suggesting, ready: suggestIndex != nil)) {
            guard suggesting, let index = suggestIndex else { return }
            let text = query, month = month
            let built = await OffMain.run { SearchSuggestions.build(text, index: index, month: month) }
            guard !Task.isCancelled else { return }
            suggestions = built
            suggestionsFor = text
        }
        // 候補の観光スポットの上位4つと最近見た観光スポットは、詳細を重ねて写真を出す（索引だけの行は写真を持たない）
        .task(id: SpotDetailNeeds.key(placePhotoNeeds)) {
            let needs = placePhotoNeeds
            guard !needs.isEmpty else { return }
            let merged = await environment.spots.withDetails(officialSpots, for: needs)
            guard !Task.isCancelled else { return }
            officialSpots = merged
            suggestions = suggestions?.withDetails(merged)
        }
        // 🔴 語で当てる相手の索引（字をそろえ終えたもの）は、**語があるときだけ**、当てる材料か別名が替わったときに
        // **主スレッドの外で**作る（2026-11-13 判断・札 #590。Linux の Release で約 220ms、シミュレータでその約2倍。
        // body の中で作ると、索引・別名が届いた字で画面が止まる）。作り直している間は前の索引で当てる。
        // 発見の表紙・季節の案内の詳細を重ねたとき・画面に戻ったときは、材料が同じなので作り直さない（確かめ役の指摘）
        .task(id: SearchSpotHits.IndexNeed(generation: spotMaterialGeneration,
                                           needed: !searched.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)) {
            let need = SearchSpotHits.IndexNeed(generation: spotMaterialGeneration,
                                                needed: !searched.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            guard SearchSpotHits.shouldBuild(need, builtGeneration: spotSearchIndexGeneration,
                                             hasSpots: !officialSpots.isEmpty) else { return }
            let spots = officialSpots, aliases = spotAliases
            let built = await Task.detached(priority: .userInitiated) {
                SearchSpotHits.prepare(spots: spots, aliases: aliases)
            }.value
            // 語を消して取り消された回も、作り終えた索引が今の世代なら使う（打ち直したときに作り直さない）
            if spotMaterialGeneration == need.generation {
                spotSearchIndex = built
                spotSearchIndexGeneration = need.generation
            }
        }
        // 見出しの「探す」: **この札が前に出ているときだけ**探す口に焦点を当てる。ほかの札（ホーム・マップ）から
        // 押した回は札を移るだけ（移った途端にキーボードを出さない・`isOnScreen` はまだ false）
        .tabRouterHooks { tabRouter in
            Color.clear.onChange(of: tabRouter.searchRequests) { _, _ in
                if isOnScreen { fieldFocused = true }
            }
        }
        // 索引は語が入ったときに取る（取れなければ節を出さないだけ・写真の検索はそのまま）
        // **語が変わるたびに見直す**（取れていなければ取り直す・取れたら何もしない。
        // `fetchIndex` は控えを持ち、404 は60秒覚えるので叩きすぎない）
        .task(id: SpotIndexNeed(query: searched, filter: model.timeFilter)) {
            // 撮影スポットの索引は語が入ったとき・季節／時間帯を選んだときに要る。
            // 発見の顔でも1度は取る（「季節・時間帯から探す」は季節の案内を持つ撮影地だけでも出す。
            // `fetchIndex` は控えを持つので叩きすぎない）
            if officialSpots.isEmpty {
                await loadSpotIndex(force: false)
            }
            // 別名は語で当てるときだけ要る（季節・時間帯だけで絞っているときは取らない）
            guard !searched.isEmpty else { return }
            // 別名は控えがあれば通信しない（取れなかった回は1分叩き直さない）
            // 🔴 **詳細を開いている間は入れ替えない。** 別名で当たる行が前に割り込み、開いた
            // スポットの行が最初の5件から押し出されると、開いている画面がその場で閉じる
            // （`fetchAliases` は取り消しを受けないので、画面を離れた後にも届く）
            if spotAliases.isEmpty {
                let fetched = await environment.spots.fetchAliases()
                if isOnScreen { spotAliases = fetched }
            }
        }
    }

    /// 前に出た・隠れたときと、ブロック／通報の直後の読み直し
    private func withAppearance(_ content: some View) -> some View {
        content
        // **ブロック／通報の直後に消す。** `loadPhotos` は
        // `guard allPhotos.isEmpty` で二度と読まない作りなので、
        // 控えを捨ててから読み直す
        //
        // 🔴 **詳細・人のページを開いている間は読み直さない。** 読み直すと押した元の
        // 写真・人が結果から消え、開いている画面がその場で閉じる（通報シートの
        // ブロック失敗の文言も一緒に消える）。戻ってきたとき（`onAppear`）に読み直す
        .onChange(of: hidden.revision) { _, _ in
            if isOnScreen {
                dropped = hidden.snapshot
                reloadHidden()
            } else {
                needsReload = true
            }
        }
        .onAppear {
            PerfRecorder.shared.event("search.onAppear")   // 起動直後の停止の切り分け（UI テストのときだけ・2026-11-07）
            switch front.appear() {
            case .first:
                applyFrontModeration(reloadIfNeeded: true)
            case .returning:
                // 🔴 **戻りは前面確定後に絞る**（2026-10-12）。スワイプ途中の onAppear で
                // applyHidden すると押した元が消えて詳細が閉じる（#223 の LikedPhotos と同型）
                frontSettle?.cancel()
                frontSettle = Task {
                    try? await Task.sleep(nanoseconds: FrontConfirm.settleNanoseconds)
                    guard !Task.isCancelled, front.confirm() else { return }
                    applyFrontModeration(reloadIfNeeded: true)
                }
            }
            // 🔴 詳細を開いている間に届いた別名は捨てている（`.task(id: query)` の注記）。
            // 同じ語のまま戻ると `.task(id:)` は走らないので、ここで取り直す
            if !searched.isEmpty, spotAliases.isEmpty {
                Task {
                    let fetched = await environment.spots.fetchAliases()
                    if front.isConfirmed { spotAliases = fetched }
                }
            }
        }
        .onDisappear {
            frontSettle?.cancel()
            frontSettle = nil
            front.disappear()
            isOnScreen = false
            tabRouter.searchRootOnScreen = false
        }
    }

    /// 人だけを探して**見つからなかった**か（打つ前・探している最中・読めなかった・短すぎる語は別の文）。
    /// 見つからなかった時だけ空の部品（`EmptyState`）にする
    nonisolated static func showsPeopleNoHit(query: String, searching: Bool, failed: Bool, tooShort: Bool) -> Bool {
        !query.isEmpty && !searching && !failed && !tooShort
    }

    /// 結果の頭の印（`TabRouter.searchFocusRequests`）
    static let resultsTopID = "search.results.top"

    /// 前面が確定したあとに写しを当て、必要なら読み直す。
    /// 今日の一問（取れなかった日は段を出さない）もここで読む——初めて出たとき（`front.appear()` の `.first`）も、
    /// 前面に戻ったときも同じ所。2026-11-12 確かめ役: `.task` でも読んでいて、初めての表示で2回読んでいた
    private func applyFrontModeration(reloadIfNeeded: Bool) {
        isOnScreen = true
        tabRouter.searchRootOnScreen = true
        dropped = hidden.snapshot
        // 最近見た観光スポット・県を開いた回数（観光スポットの頁・県の一覧から戻ったときに増えている）
        refreshPlaceMemory()
        // 手元の一覧を写しで絞る（読み直し完了を待たない——ブロックのフラッシュ止め）
        model.applyHidden(dropped)
        if reloadIfNeeded, needsReload { reloadHidden() }
        Task { await loadQuiz() }
    }

    /// 今日の一問を読む（静的な JSON・サービスが日ごとに覚える）。答えたかも読み直す。
    /// 🔴 **段から一問を開いている間は差し替えない**——押した元の段が消えると開いている画面が閉じる
    /// （ホームの札と同じ形）。差し替えるのは、まだ出していないとき・この画面が前に出ているときだけ
    private func loadQuiz() async {
        let date = DailyQuiz.today()
        if quiz?.date != date {
            let result = try? await environment.quiz.fetch(date: date)
            guard !Task.isCancelled, quiz == nil || isOnScreen else { return }
            if case .ready(let fetched)? = result {
                quiz = fetched
            } else {
                quiz = nil
            }
        }
        quizAnswered = quiz.map { QuizAnswers().chosen(for: $0) != nil } ?? false
    }

    private func reloadHidden() {
        needsReload = false
        Task {
            await environment.gallery.setHidden(hidden.snapshot)
            await model.reloadPhotos(environment: environment, hidden: hidden.snapshot)
            await model.search(searched, environment: environment)
        }
    }

    /// 何も打たず、種類もカテゴリも選んでいない＝「発見」の顔
    var isDiscovering: Bool {
        searched.isEmpty && model.category == nil && model.scope == .all && model.timeFilter.isEmpty
    }

    /// 当たるものがある時間帯（写真の側はモデル、撮影地の側は索引の `timeOfDayGuide` から。
    /// 索引は時間帯の案内を載せている——2026-10-07 の実データで 1079件中 315件）。
    /// 撮影地の側は索引が替わったときに数えた控え（`spotDayParts`）を使う——body の中で全件を見直さない
    var availableDayParts: Set<ShootingTime.DayPart> {
        model.dayPartsWithPhotos.union(spotDayParts)
    }

    /// 最初の画面に出す段（`SearchDiscovery.order` の並び・中身の無い段は出さない）。段の並びと、頭のチップの両方で使う
    private var discoverySections: [SearchDiscovery.Section] {
        model.discovery(hasQuiz: quiz != nil, hasRecentSpots: !recentSpots.isEmpty,
                        hasSights: !placeCounts.seasonTiles(month: month).isEmpty,
                        hasDayParts: !SearchDayPartsSection.shown(available: availableDayParts).isEmpty)
    }

    /// 今見ている段のチップの印を追う。**替わったときだけ** `@State` を書き換える（送るたびに body を描き直さない）
    private func followJump() {
        guard isDiscovering, let next = jumpTracker.follow(from: jumpSelected, scrolled: scrolledDown), next.changed else { return }
        jumpSelected = next.jump
    }

    /// 最初の画面の中身（写真、観光スポットの索引、札の件数）を読んでいる途中か。
    /// 途中はチップの数が決まらないので、チップの列は骨組みにする
    private var jumpsLoading: Bool {
        !model.hasLoaded || spotIndexLoad == .loading || (!officialSpots.isEmpty && placeCounts.prefectures == nil)
    }

    /// いまの月（場所の札6つ・季節の並び）
    var month: Int { Calendar.current.component(.month, from: Date()) }

    /// 撮影スポットの索引を読む**ただ1つの口**（最初の `.task`・段の「もう一度」・引き下げの `reloadAll`）。
    /// 失敗を空と分けて覚える（場所の段が「読み込めませんでした」の帯を出し、札の件数を骨格のままにしない・札 #524・#797）。
    /// 語の検索での使い方は前と同じ（取れなければ空で、節を出さないだけ）。
    /// 2026-11-11（確かめ役の指摘）: 以前は引き下げが索引を別に読んでいて、取れても段が「読み込めませんでした」のままだった
    ///
    /// 2026-12-26: 引き下げでは、行があっても読み直す（`waitsForLatest`＝続けている通信の終わりまで待つ）。手元に行があれば、
    /// 中身が新しくなった時だけ入れ替え（`HeldSpotIndex`）、読めなければそのまま。詳細を開いている間は入れ替えない
    /// （押した元の行が消えると、開いている画面が閉じる）
    private func loadSpotIndex(force: Bool, waitsForLatest: Bool = false) async {
        let service = environment.spots
        var read: OfficialSpotService.IndexRead?
        guard let result = await SpotPrefectureIndex.loaded({
            let latest = try await service.readIndex(force: force, waitsForLatest: waitsForLatest)
            read = latest
            return latest.rows
        }) else { return }
        if officialSpots.isEmpty {
            if let read {
                officialSpots = read.rows
                heldSpots = HeldSpotIndex(read)
            }
            spotIndexLoad = result.load
        } else if let read, isOnScreen, heldSpots.replace(with: read) {
            officialSpots = read.rows
        }
    }

    /// 段の「もう一度」（圏外から戻ったときなど）。404 の「無い」を覚えていても読み直す（`force`）
    func retrySpotIndex() {
        guard !spotIndexRetrying else { return }
        spotIndexRetrying = true
        Task {
            defer { spotIndexRetrying = false }
            await loadSpotIndex(force: true)
        }
    }

    /// 引き下げ・「もう一度」の読み直し。**重ねて走らせない**（続けて押すと古い回が
    /// 新しい回を上書きした・2026-10-02 のレビュー）
    func reloadAll() async {
        guard !isReloading else { return }
        isReloading = true
        defer { isReloading = false }
        await model.reloadPhotos(environment: environment, force: true, hidden: hidden.snapshot)
        await model.search(searched, environment: environment)
        // 撮影スポットの索引も読み直す（`.task(id:)` は語・絞り込みが変わらないと走らない）。発見の顔の「季節・時間帯から探す」も
        // 索引を使うので、語が無くても読む。force は付けない——404 の「無い」は60秒覚えたまま叩かない
        await loadSpotIndex(force: false, waitsForLatest: !officialSpots.isEmpty)
        // 別名も同じ（詳細を開いている間に届いた回は捨てているので、ここで取り直す）
        // 引き下げの途中で詳細を開いたら入れ替えない（`.task(id: query)` の 🔴）
        if !searched.isEmpty, spotAliases.isEmpty {
            let fetched = await environment.spots.fetchAliases()
            if isOnScreen { spotAliases = fetched }
        }
    }
}

/// 打っている途中の候補を作り直す鍵（字・焦点・材料ができたか）
private struct SuggestNeed: Hashable {
    let query: String
    let focused: Bool
    let ready: Bool
}

/// 撮影スポットの索引を取りに行く鍵（語と季節・時間帯。どちらかが変わったら見直す）
private struct SpotIndexNeed: Hashable {
    let query: String
    let filter: ShootingTime.Filter
}

extension SearchView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = SearchView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("pageLayout", D.type { (v: V) in v.pageLayout }),
            ("withPhotoLoading", D.type { (v: V, page: AnyView) in v.withPhotoLoading(page) }),
            ("withTypingObservers", D.type { (v: V, page: AnyView) in v.withTypingObservers(page) }),
            ("withSpotIndexObservers", D.type { (v: V, page: AnyView) in v.withSpotIndexObservers(page) }),
            ("withAppearance", D.type { (v: V, page: AnyView) in v.withAppearance(page) }),
            ("searchHeader", D.type { (v: V) in v.searchHeader }),
            ("resultsScroller", D.type { (v: V) in v.resultsScroller }),
            ("scrollColumn", D.type { (v: V) in v.scrollColumn }),
            ("scopeChips", D.type { (v: V) in v.scopeChips }),
            ("categoryChips", D.type { (v: V) in v.categoryChips }),
            ("tagChips", D.type { (v: V) in v.tagChips }),
            ("shootingTimeChips", D.type { (v: V) in v.shootingTimeChips }),
            ("offlineBand", D.type { (v: V) in v.offlineBand }),
            ("discoverySection", D.type { (v: V, a: SearchDiscovery.Section) in v.discoverySection(a) }),
            ("destinationView", D.type { (v: V, a: SearchDestination) in v.destinationView(a) }),
            ("askRow", D.type { (v: V) in v.askRow }),
            ("readingSection", D.type { (v: V) in v.readingSection }),
            ("searchField", D.type { (v: V) in v.searchField }),
            ("suggestionsPanel", D.type { (v: V) in v.suggestionsPanel }),
            ("placesSection", D.type { (v: V) in v.placesSection }),
            ("spotCard", D.type { (v: V, s: DiscoverySections.Spot) in v.spotCard(s) }),
            ("quizSection", D.type { (v: V) in v.quizSection }),
            ("popularSpots", D.type { (v: V) in v.popularSpots }),
            ("seasonal", D.type { (v: V) in v.seasonal }),
            ("featured", D.type { (v: V) in v.featured }),
            ("colors", D.type { (v: V) in v.colors }),
            ("gear", D.type { (v: V) in v.gear }),
        ] + resultTypeSegments()
    }
}
