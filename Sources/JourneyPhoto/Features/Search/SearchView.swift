import SwiftUI

/// 探す。写真（題・撮影地・タグ）と人の両方を1画面で。
struct SearchView: View {

    // 起動直後の停止の切り分け（UI テストのときだけ・`PerfRecorder.event`・2026-11-07 札 #435 / #429）: 作られた時刻
    private let perfInit: Void = PerfRecorder.shared.event("SearchView.init")

    /// 見出しはどの画面でも同じ（`AppHeaderItems`）。未読の数と、
    /// お知らせを開く口は `RootView` が持っている
    var unread: Int = 0
    var onOpenNotifications: () -> Void = {}
    /// 見出しの吹き出しの点（受信箱に未読の会話がある・2026-11-10 札 #505）
    var messagesUnread = false

    @EnvironmentObject private var environment: AppEnvironment
    /// 電波があるか（無いときは上に帯・2026-11-12 第2章）
    @EnvironmentObject private var connectivity: Connectivity
    /// **「見せない」が変わったら控えを捨てるため**に見ている
    @EnvironmentObject private var hidden: ModerationStore
    /// 最近の検索を人ごとに覚えるため（`RecentSearchesStore`・2026-11-14 判断）
    @EnvironmentObject private var auth: AuthStore
    /// タブの切り替え（「地図で見る」）。**`TabRouter.shared` を直に見る**（ほかの画面と同じ）
    /// ——`@EnvironmentObject` はどこからも配られておらず、開いた瞬間に落ちた（verify.sh の NG）
    private var tabRouter: TabRouter { TabRouter.shared }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var model = SearchViewModel()
    /// 引き下げ・「もう一度試す」の読み直しの最中
    @State private var isReloading = false
    @State private var query = ""
    /// 送った字（2026-11-20 判断・札 #662・`SearchSubmit`）。**結果と答えはこの字で出す。** 欄の字（`query`）を打っている間は
    /// 変えない（人を探すときだけ打つたびに追う）。送信のボタン、キーボードの「検索」、最近の語、タグのチップで入れ替わる
    @State private var searched = ""
    /// 探す口に焦点があるか。**探すの札の上で見出しの「探す」を押したら、ここに字を打てるようにする**
    /// （2026-10-21・見出しの3つをどのタブにも置いたので、探すの札では押しても何も起きなかった）
    @FocusState private var fieldFocused: Bool
    /// 候補を出しているか（札 #797・案A）。**欄を押したら出し、送った・キャンセルした・最近の言葉を押したら閉じる**。
    /// 焦点（`fieldFocused`）とは分ける——候補を流してキーボードが下りても、候補は残す（流して下の候補を見られる）。
    /// 候補から積んだ画面から戻ったときも候補のまま（打った字も残る）
    @State private var suggesting = false
    /// 前に探した言葉（新しい順に5つまで・端末の中だけ。2026-11-14 判断・`RecentSearchesStore`）
    @State private var recentWords: [String] = []
    /// 「✦ AI に頼む」の1行で AI の画面へ渡した字（最近の検索に覚えない・札 #678。キーボードで探し直したら外す）
    @State private var handedToAsk: String?
    /// いまこの画面が出ているか。**詳細・人のページを上に積んでいる間は読み直さない**
    /// （`GalleryView` と同じ形）
    @State private var isOnScreen = false
    /// 出ていない間にブロック／通報があった。戻ってきたときに読み直す
    @State private var needsReload = false
    /// 人の結果から落とす「見せない」の写し。**前面が確定したときだけ取り直す**
    @State private var dropped = ModerationSnapshot()
    /// 戻るスワイプ途中の `onAppear` で絞らないための印（`FrontConfirm`）
    @State private var front = FrontConfirm()
    @State private var frontSettle: Task<Void, Never>?
    /// 撮影スポットの索引（`OfficialSpotService.fetchIndex` は一度取れば控える）。
    /// 語で探したとき、写真とは別の節でガイドへ案内する（2026-09-30 のレビュー:
    /// 「銀山温泉」で写真0件・ガイドは在るのに案内されない。Web の「さがす」と同じ直し）
    @State private var officialSpots: [OfficialSpot] = []
    /// 撮影スポットの別名（slug → 別名・`fetchAliases`）。取れなければ空で、名前と読みだけで当てる
    @State private var spotAliases: [String: [String]] = [:]
    /// 撮影スポットの節の行の控え（`spotHits`・2026-11-13 札 #590）。参照の型なので、body の中で控えても描き直しは起きない
    @State private var spotHitsMemo = SearchSpotHits()
    /// 字をそろえ終えた索引（`SearchSpotHits.prepare`）。当てる材料・別名が替わったら**主スレッドの外で**作り直す
    /// （2026-11-13 判断・札 #590）。作り直している間は前のものを使う
    @State private var spotSearchIndex: OfficialSpotIndex.Prepared?
    /// 0件のときの「もしかして」（`SpotSuggest`・最高の案「新しい案」2）。語が変わったときだけ、主スレッドの外で作る
    @State private var didYouMean: (query: String, spots: [OfficialSpot]) = ("", [])
    /// `spotSearchIndex` を作った世代（`spotMaterialGeneration` のどれで作ったか）
    @State private var spotSearchIndexGeneration: Int?
    /// 当てる材料（`SearchSpotHits.sameMaterial`）か別名が替わったときだけ進む。詳細を重ねただけでは進まない
    @State private var spotMaterialGeneration = 0
    /// 撮影スポットの節を全部出しているか（語が変わったら畳む）
    @State private var spotsExpandedFor: String? = nil
    /// 観光スポットの索引の読み込みの段階（場所の札の件数の読み込み中・失敗・札 #524）
    @State private var spotIndexLoad = SpotPrefectureIndex.Load.loading
    /// 「もう一度試す」で読み直している最中
    @State private var spotIndexRetrying = false
    /// 県ごと・見どころごとの観光スポットの数（場所の札と季節の札・索引が変わったときだけ数える・札 #797）
    @State private var placeCounts = SearchPlaceCounts()
    /// 打っている途中の候補の材料（索引が替わったときだけ、主スレッドの外で作る・`SearchSuggestions.Index`）
    @State private var suggestIndex: SearchSuggestions.Index?
    /// 打っている途中の候補（`suggestionsFor` の字で作ったもの）
    @State private var suggestions: SearchSuggestions.Result?
    @State private var suggestionsFor: String?
    /// 県の一覧を開いた回数（直近60日・場所の札6つの選び方・`PrefectureViewLog`）
    @State private var placeViews: [String: Int] = [:]
    /// 最近見た観光スポット（slug・`RecentSpotsStore`）
    @State private var recentSpotSlugs: [String] = []
    /// 最近見た観光スポットの行（索引にある物だけ）。**覚えた所を読み直したとき・索引が替わったときだけ作る**
    /// （body のたびに索引の辞書を作らない・`refreshRecentSpots`）
    @State private var recentSpots: [OfficialSpot] = []
    /// 場所の札と季節の札の件数を数え直す合図（索引が替わった回数。数えるのは主スレッドの外）
    @State private var placeCountGeneration = 0
    /// 探すから積む画面（最初の画面の段と候補・`SearchDestination`）
    @State private var destination: SearchDestination?
    /// 撮影スポットの側で当たるものがある時間帯（`ShootingTime.dayParts(photos: [], spots: officialSpots)`）。
    /// 🔴 **索引が替わったときだけ数える**（2026-11-14 札 #590）。以前は body の中で、時間帯のチップ1つごとに
    /// 全件（3,899 件）を見直していて、×で消した直後・打った直後の止まりの積みに出ていた（Mac の回 1235）
    @State private var spotDayParts = Set<ShootingTime.DayPart>()
    /// 今日の一問（2026-11-12 にホームの上の札から移した）。**取れた日だけ段を出す**（空き地を作らない）
    @State private var quiz: DailyQuiz?
    /// 今日の一問に答えたか（札の2行目を変える）
    @State private var quizAnswered = false
    /// 文で探したときの読み取り（「京都 紅葉 夜」→ 字「京都」＋秋＋夜・札 #623・`SearchSentence`）。
    /// 欄の字を打ち替えたら捨てる（`SearchSentence.keepsReading`）
    @State private var reading: SearchSentence.Reading?
    /// 端末の AI が読んでいる最中（「読み取っています」を出す）
    @State private var isReadingSentence = false
    @State private var readingTask: Task<Void, Never>?
    /// UI テストのときだけ: 0件の外し方の動きの記録（`PreviewSession.searchReadingProbe`・回 1383 の調べ）
    @State private var relaxProbe = ""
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

    var body: some View {
        // 探すの重さの記録（UI テストのときだけ・2026-11-13 札 #590）: body の評価回数を、いまの語ごとに数える
        let _ = PerfRecorder.shared.searchBody(query: query)
        // 段ごとの評価回数と、なぜ評価し直したか（UI テストのときだけ・札 #594・地図の `body.map` と同じ形・2026-11-24）
        let _ = PerfTimeline.shared.count("body.search")
        let _ = PerfChangeLog.note(Self.self)
        VStack(spacing: 0) {
            // 検索中も探す口と種類の切り替えを画面上部に残す。
            // 結果を下まで見た後に、上へ戻らず語と種類を変えられる。
            VStack(alignment: .leading, spacing: JPSpace.s) {
                // 2026-11-12 判断（第2章「画面の状態とそろえ」）: 電波が無いときは上に帯。前に読めた撮影スポットと
                // 写真はそのまま探せる（画面は閉じない）。「もう一度」は引き下げと同じ読み直し
                if connectivity.isOffline {
                    JPStateBand(kind: .offline, title: JPStateBand.offlineTitle,
                                message: L("前に見た観光スポットと写真だけを出しています",
                                           "Showing photo spots and photos you've already seen"),
                                isBusy: isReloading, actionIdentifier: "search.offline.retry") {
                        Task { await reloadAll() }
                    }
                    .padding(.horizontal, JPSpace.gutter)
                }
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
                    scopeChips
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
                    // 2026-11-21 判断（札 #675）: 頼みの形の字を打ったときは、結果（候補）のいちばん上に「✦ AI に頼む」の1行。
                    // 押すと AI の画面へ字を持って移る（押すまで AI は呼ばない）
                    if SearchSubmit.showsAskRow(text: query, scope: model.scope) {
                        askRow
                    }
                    if suggesting {
                        // 2026-12-02 判断（札 #797・案A）: **欄を押した後は、結果の代わりに候補**（`SearchSuggestionsView`）。
                        // 欄が空なら 近く・場所・季節・最近見た所・最近の検索、打っている途中は段に分けた候補。
                        // キーボードの「検索」・候補の「写真を見る」で送ると、今までの結果（写真・観光スポット・人）に戻る
                        suggestionsPanel
                    } else {
                    // 文で探したら、どう読んだかを結果のいちばん上に（札 #623・押すと外れる）
                    if isReadingSentence || SearchSentence.showsReading(reading, query: searched, filter: model.timeFilter) {
                        readingSection
                    }
                    if isDiscovering {
                        // **何も打っていないときは「発見」の顔**（板 11）。段の並びは
                        // `SearchDiscovery`、段の間は v2 で 32（`JPSpace.section`・板は 36）
                        ForEach(discoverySections) { section in
                            discoverySection(section)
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
                            emptyPhotoResults
                        }
                        // 探し始めたら絞り込みを出す。**板 11（発見の顔）には無い**ので、
                        // 発見の間は置かない
                        // 人を探しているときは写真の絞り込みを出さない（効かない札を置かない）
                        if model.scope.showsPhotos {
                            if Self.showsTimeChips(zeroHit: zeroHit, timeFilterEmpty: model.timeFilter.isEmpty) {
                                shootingTimeChips
                            }
                            // 2026-11-16 判断（A10）: 0件の間は種類のチップも畳む（キーボードの上に「見つかりませんでした」と
                            // 「地図で撮影地を探す」だけを置く）。選んでいる種類があれば外せるよう残す
                            if Self.showsCategoryChips(zeroHit: zeroHit, categoryChosen: model.category != nil) {
                                categoryChips
                            }
                        }
                        // 撮影地ではタグのチップを出さない（押しても枚数と結果が合わない）。0件の間は畳む（A10）
                        if model.scope.showsTagChips, !zeroHit {
                            tagChips
                        }
                    }
                    results
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 24)
                // いちばん下まで送ったか（短い最後の段は頭が上まで上がらないので、下に着いたら最後の段のチップを塗る）
                .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .scrollView).maxY }) { bottom in
                    jumpTracker.contentBottom = bottom
                    followJump()
                }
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
        // 2026-11-25 判断（人間工学の案 4）: 探すの欄を親指の届く下へ（iOS 26 の Apple のアプリと同じ所）。
        // 打ち始めるとキーボードのすぐ上に乗る。曲の再生器が下にあれば、その上に積む（`SearchBottomField`）
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SearchBottomField(content: searchField)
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
        // 今日の一問（取れなかった日は段を出さない）は `applyFrontModeration` が読む——初めて出たとき（`front.appear()` の
        // `.first`）も、前面に戻ったときも同じ所。2026-11-12 確かめ役: ここにも `.task` で読んでいて、初めての表示で2回読んでいた
        // 文で探して重ねた条件が0件と決まったら、1つ外して見せる（札 #623・2026-11-15 判断）
        .onChange(of: needsRelaxing) { _, needed in
            if PreviewSession.searchReadingProbe { relaxProbe += " onChange(needed=\(needed))" }
            if needed { relaxIfZeroHit() }
        }
        // 2026-11-21 判断（札 #675）: 打つたびに探す（AI は呼ばない・`SearchSubmit`）
        .onChange(of: query) { _, newValue in
            apply(SearchSubmit.plan(.typed, text: newValue, scope: model.scope, searched: searched))
        }
        // 結果は送った字で探す（写真は手元で絞り、人は 300ms 待ってから探す）
        .onChange(of: searched) { _, newValue in
            startSearch(newValue)
        }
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

    /// 前面が確定したあとに写しを当て、必要なら読み直す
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

    /// 送った言葉を最近の検索に覚える（空・覚えている言葉のままなら並びを上げるだけ）。
    /// 送っていない欄の字は覚えない（2026-11-20 札 #662: 打ちかけで欄を離れた字を残さない）
    private func rememberQuery(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let handedToAsk, SearchSubmit.handedToAsk(trimmed, handed: handedToAsk) { return }
        // 文を読み替えて欄に入れた語（「京都」）は覚えない。覚えるのは打った文（`readSentence`）
        if let reading, reading.text == trimmed { return }
        recentWords = RecentSearchesStore().remember(trimmed, userId: auth.userId)
    }

    /// 探すの最近の検索（AI に頼んだ文を除く・札 #678）。AI に頼んだ文は答えの控えにある文で見分ける
    static func recentSearchWords(userId: String?) -> [String] {
        RecentSearchesStore().searchWords(userId: userId, asked: Set(AskHistoryStore().all(userId: userId).keys))
    }

    /// 最近の言葉を押した: その言葉で探し、語を並べた文なら言葉の表で読む（AI は呼ばない）。いちばん上へ上げる
    private func pickRecent(_ word: String) {
        query = word
        fieldFocused = false
        suggesting = false
        recentWords = RecentSearchesStore().remember(word, userId: auth.userId)
        apply(SearchSubmit.plan(.recent, text: word, scope: model.scope, searched: searched))
    }

    /// キーボードの「検索」: 語を並べた文を言葉の表で読む（「こう読みました」）とキーボードを閉じるだけ。**AI は呼ばない**
    private func submitFromKeyboard() {
        handedToAsk = nil
        rememberQuery(query)
        fieldFocused = false
        suggesting = false
        apply(SearchSubmit.plan(.keyboard, text: query, scope: model.scope, searched: searched))
    }

    /// `SearchSubmit` の決めたことを画面に当てる（探す字、言葉の表で読む）
    private func apply(_ plan: SearchSubmit.Plan) {
        guard let next = plan.searched else { return }
        searched = next
        if plan.readsSentence { readSentence(next) }
        startSearch(next)
    }

    /// 欄の字を打った・消した（`JPTextField` の字の受け口）。
    /// **欄の字・送った字・人の検索を同じ回で替える**（2026-12-13 軽量化・札 #899）。前は欄の字が替わって1回、
    /// `onChange` で送った字を替えて1回、人の検索の `Task` が一覧を替えて1回と、1字ごとに画面を3回組んでいた
    private var queryField: Binding<String> {
        Binding(get: { query }, set: { text in
            guard text != query else { return }
            query = text
            apply(SearchSubmit.plan(.typed, text: text, scope: model.scope, searched: searched))
        })
    }

    /// 送った字で人を探し始める。**同じ語ではもう一度始めない**——`apply` がその場で始めたあと、
    /// `onChange(of: searched)` からもう一度呼ばれる（直に `searched` を替える道はこちらだけで始まる）
    private func startSearch(_ text: String) {
        guard model.lastSearchedQuery != text else { return }
        // 読み取りで入れた字のままでなければ、読み取りを捨てる（打ち直して送った・×で消した）
        if let current = reading, !SearchSentence.keepsReading(current, afterQueryChange: text) {
            reading = nil
        }
        model.startSearch(text, environment: environment)
    }

    /// 結果のいちばん上の「✦ AI に頼む」の1行（札 #675・案1 の模型 `.askrow`: 真鍮 8% の地、真鍮の字、角 12、高さ 52 以上）。
    /// 押すと AI の画面へ、打った字を欄に入れた形で移る。押すまで AI は呼ばない
    private var askRow: some View {
        Button {
            // 2026-11-21 判断（札 #678）: AI の画面へ渡した字は探すの最近の検索に覚えない（覚えていたら外す）。
            // 最近の検索に覚えないのはこの1行を押したときだけ（文の形では見分けない）
            handedToAsk = query
            recentWords = RecentSearchesStore().remove(query, userId: auth.userId)
            fieldFocused = false
            TabRouter.shared.openAsk(text: query)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "sparkle")
                    .font(.system(size: 18))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(AskEntry.askRowTitle)
                        .font(JPFont.footnote.weight(.semibold))
                    Text(AskEntry.askRowDetail(query.trimmingCharacters(in: .whitespacesAndNewlines)))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(WebTheme.accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(WebTheme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, JPSpace.gutter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AskEntry.askRowTitle + L("、", ", ") + query)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("search.askRow")
    }

    /// 欄の字と送った字をそろえる（読み取りの字を入れた・札を外した・タグを選んだ）
    private func setSearched(_ text: String) {
        query = text
        searched = text
    }

    /// 欄の見本の字（2026-11-21 判断・札 #675: 探すだけの欄に戻したので、見本の字の入れ替えはやめた）
    private var fieldPrompt: String {
        model.scope.prompt
    }


    /// 打った文を今の絞り込みに読み替える（札 #623・2026-11-15 判断）。**1語だけの語は読まない**
    /// （今の字の検索のまま・`SearchSentence.looksLikeSentence`）。端末の AI か言葉の表で読み、外へは何も送らない。
    /// 読んでいる間に欄を打ち替えたら、その読み取りは使わない
    private func readSentence(_ raw: String) {
        readingTask?.cancel()
        let sentence = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SearchSentence.looksLikeSentence(sentence) else {
            isReadingSentence = false
            return
        }
        isReadingSentence = true
        readingTask = Task { @MainActor in
            // 2026-11-20 判断（札 #652）: 語を並べた文は**言葉の表だけ**で読む。端末の AI で読むと、回数を数えずに AI を使う
            // ことになる（CLAUDE.md「AI の機能には必ず回数の上限を付ける」）。AI に回すのは頼みと質問の形だけ（`AskQuery.form`）
            // 写真の検索なので、月（「11月」）は季節の札にするだけでなく字の語にも残す（2026-11-23 判断）
            let result = SearchSentence.readByTable(sentence, monthAsText: true)
            guard !Task.isCancelled else { return }
            isReadingSentence = false
            guard searched.trimmingCharacters(in: .whitespacesAndNewlines) == sentence, result.changesSearch else { return }
            reading = result
            model.apply(reading: result)
            setSearched(result.text ?? "")
        }
    }

    /// 「こう読みました」の札を外す。字の語は欄から消し、季節・時間帯はそのチップを外す
    private func removeReading(_ chip: SearchSentence.Chip) {
        switch chip.kind {
        case .text:
            // 先に読み取りから字を外す（欄を空にしても、季節・時間帯の札は残す）
            reading?.text = nil
            setSearched("")
        case .season: model.select(season: model.timeFilter.season)
        case .dayPart: model.select(dayPart: model.timeFilter.dayPart)
        }
    }

    /// 0件で自動で外した札を戻す（元の条件に戻る。もう一度は自動で外さない）
    private func restoreReading(_ chip: SearchSentence.Chip) {
        guard var current = reading else { return }
        let back = SearchSentence.restoring(chip.kind, reading: current, query: searched, filter: model.timeFilter)
        current.dropped = nil
        reading = current
        model.set(timeFilter: back.filter)
        setSearched(back.query)
    }

    /// 重ねて0件になったら、1つ外していちばん多く残る形を見せる（`SearchSentence.relaxation`・2026-11-15 判断）。
    /// 0件と決まった（写真も観光スポットも読み終えて0件）ときに1回だけ
    private func relaxIfZeroHit() {
        guard let before = reading, !before.relaxTried else { return }
        // 🔴 回 1384 の記録: 先に `relaxTried` を立ててから `relaxation` を呼び、そこで弾かれて（数は 季節 5、時間帯 36、
        // 地名 55）外さなかった。外し方を選ぶのと印を立てるのを `SearchSentence.relax` 1つにまとめた
        let (current, kind) = SearchSentence.relax(before, query: searched, filter: model.timeFilter) { q, f in
            resultCount(query: q, filter: f)
        }
        reading = current
        if PreviewSession.searchReadingProbe {
            let counts = [SearchSentence.Chip.Kind.season, .dayPart, .text].map { k -> String in
                let next = SearchSentence.removing(k, query: searched, filter: model.timeFilter)
                return "\(k.rawValue):\(resultCount(query: next.query, filter: next.filter))"
            }
            relaxProbe += " relax(query=\(searched) season=\(model.timeFilter.season?.rawValue ?? "-")"
                + " dayPart=\(model.timeFilter.dayPart?.rawValue ?? "-") counts=\(counts.joined(separator: ","))"
                + " index=\(spotSearchIndex != nil) spots=\(officialSpots.count) kind=\(kind?.rawValue ?? "nil"))"
        }
        guard let kind else { return }
        let next = SearchSentence.removing(kind, query: searched, filter: model.timeFilter)
        model.set(timeFilter: next.filter)
        setSearched(next.query)
    }

    /// 語と季節・時間帯を替えたときの写真と観光スポットの数（画面の結果と同じ当て方）
    private func resultCount(query q: String, filter f: ShootingTime.Filter) -> Int {
        let photos = model.scope.showsPhotos ? model.count(query: q, filter: f) : 0
        guard model.scope.showsSpots else { return photos }
        let published = officialSpots.filter { !$0.isDraft }
        let trimmed = q.trimmingCharacters(in: .whitespacesAndNewlines)
        let matched: [OfficialSpot]
        if trimmed.isEmpty {
            matched = published
        } else if let index = spotSearchIndex {
            matched = index.matchPositions(query: trimmed).map { index.spots[$0] }.filter { !$0.isDraft }
        } else {
            matched = []
        }
        return photos + ShootingTime.spots(matched, filter: f).count
    }

    /// 「こう読みました」の段（札 #623 の案2の模型どおり: 眉 → 外せる札 → 欄の無い条件の1行 → この iPhone の中で読んだ）
    private var readingSection: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            JPEyebrowLine(L("こう読みました", "Read as"))
            if isReadingSentence {
                HStack(spacing: JPSpace.xs) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(WebTheme.text3)
                    Text(L("読み取っています", "Reading your search"))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                }
                .frame(minHeight: PillChip.height)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("search.reading.busy")
            } else if let reading {
                let chips = SearchSentence.chips(for: reading, query: searched, filter: model.timeFilter)
                if !chips.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(chips) { chip in
                                if chip.isDropped {
                                    // 0件で自動で外した札: 薄く残し、押すと戻る（2026-11-15 判断）
                                    PillChip(title: chip.label, selected: false) {
                                        restoreReading(chip)
                                    }
                                    .opacity(0.5)
                                    .accessibilityLabel(chip.spoken)
                                    .accessibilityIdentifier("search.reading.\(chip.kind.rawValue).dropped")
                                } else {
                                    PillChip(title: chip.label, selected: true, removable: true) {
                                        removeReading(chip)
                                    }
                                    .accessibilityLabel(chip.spoken)
                                    .accessibilityIdentifier("search.reading.\(chip.kind.rawValue)")
                                }
                            }
                        }
                    }
                    .padding(.vertical, -PillChip.tapSlack)
                }
                if let note = SearchSentence.note(for: reading, chips: chips) {
                    Text(note)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("search.reading.note")
                }
            }
            if PreviewSession.searchReadingProbe {
                Text(".")
                    .font(.caption2)
                    .foregroundStyle(Color.clear)
                    .accessibilityIdentifier("search.reading.probe")
                    .accessibilityValue("needs=\(needsRelaxing) zero=\(zeroHitOnTop) tried=\(reading?.relaxTried ?? false)"
                                        + " busy=\(isReadingSentence) pending=\(spotHitsResult.pending)"
                                        + " photos=\(model.shown.count) spotsHit=\(spotHits.count) loaded=\(model.hasLoaded)"
                                        + " log=\(relaxProbe)")
            }
            // どちらで読んでも端末の中だけ（外へは送らない）
            Label(L("この iPhone の中で読み取りました", "Read on this iPhone"), systemImage: "iphone")
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
        }
        .padding(.horizontal, JPSpace.gutter)
    }

    /// 何も打たず、種類もカテゴリも選んでいない＝「発見」の顔
    private var isDiscovering: Bool {
        searched.isEmpty && model.category == nil && model.scope == .all && model.timeFilter.isEmpty
    }

    // MARK: - 探す口

    /// 探す口（板 11: 高さ44・角丸12・地 白8%・縁 白6%・虫眼鏡 白60%）。
    /// **並び替えの印は置かない**（板に無い）。並び替えは結果の上の札から
    private var searchField: some View {
        HStack(spacing: 10) {
            // 2026-11-21 判断（札 #675）: 探すだけの欄に戻したので、左は虫めがね（✦ は上の帯の「AI に頼む」へ）
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17))
                .foregroundStyle(WebTheme.text3)
                .accessibilityHidden(true)
            JPTextField(fieldPrompt, text: queryField)
                .focused($fieldFocused)
                .textFieldStyle(.plain)
                // 押せる高さは 44 以上（Mac の回 1798: 字の欄の高さ 22 のままだった。枠は 44 でも、欄そのものの当たりは字の高さだった）
                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
                // 板の 16（`.callout`）
                .font(.callout)
                .foregroundStyle(WebTheme.foreground)
                // 実機の絵の道しるべ（`ScreenshotTests` が「11b」で探している名前。付いていなかった）
                .accessibilityIdentifier("search.field")
                // キーボードの「検索」は語を並べた文を季節・時間帯のチップと字の語に読み替える（札 #623）。AI は呼ばない
                .submitLabel(.search)
                .onSubmit { submitFromKeyboard() }
                .accessibilityLabel(model.scope.prompt)
                .onChange(of: fieldFocused) { _, focused in
                    if !focused { rememberQuery(searched) }
                    // 欄を押したら候補を出す（下りるときは閉じない・`suggesting`）
                    if focused { suggesting = true }
                }
                // 人が替わったら、その人の言葉を読み直す（前の人の言葉を並べない）
                .onChange(of: auth.userId) { _, id in
                    recentWords = Self.recentSearchWords(userId: id)
                    refreshPlaceMemory()
                }
                .onAppear { recentWords = Self.recentSearchWords(userId: auth.userId) }
            if !query.isEmpty {
                Button {
                    query = ""
                    apply(SearchSubmit.plan(.cleared, text: "", scope: model.scope, searched: searched))
                } label: {
                    // 押せる幅は 44pt（地図の探す口の「×」と同じ）
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(WebTheme.text3)
                        .webTappable()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("消す", "Clear"))
                .accessibilityIdentifier("search.clear")
            }
        }
        // 枠のどこを押しても打てる（虫めがねの上・欄の左右の余白も。消す「×」は自分のボタンが先に受ける）
        .contentShape(Rectangle())
        .onTapGesture { fieldFocused = true }
        // 地・縁・高さは撮影スポットの一覧の探す欄と同じ（`jpSearchBoxFace`・札 #524 で切り出した）
        .jpSearchBoxFace()
        // 2026-12-02（札 #797・案A）: 欄を押している間は右に「キャンセル」。字を消して最初の画面に戻る
        .modifier(SearchCancelSlot(focused: suggesting) { cancelSearch() })
        .padding(.horizontal, JPSpace.gutter)
    }

    /// 「キャンセル」: 字を消し、焦点を外して最初の画面へ（送っていた字の結果も外す）
    private func cancelSearch() {
        query = ""
        apply(SearchSubmit.plan(.cleared, text: "", scope: model.scope, searched: searched))
        fieldFocused = false
        suggesting = false
    }

    /// 種類（板 11 の「すべて／写真／人／タグ／撮影地」）。
    /// **いまの検索の中身を種類で絞る**（`SearchScope`）——新しい検索は増やさない
    private var scopeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SearchScope.allCases) { scope in
                    PillChip(title: scope.label, selected: model.scope == scope) {
                        model.select(scope: scope)
                    }
                    // UI テストが「字を打つ前は出ない」を見る所（2026-11-16 A10）
                    .accessibilityIdentifier("search.scope.\(scope.rawValue)")
                }
            }
            .padding(.horizontal, 16)
        }
        // 札の押せる余白（上下 4）の分だけ詰め、並びの見た目の間隔は前のまま
        .padding(.vertical, -PillChip.tapSlack)
    }

    /// カテゴリ（モック9-2 の丸い札）。**絵はその分類でいちばん人気の1枚**
    /// ——決め打ちの絵を持たないので、写真が増えれば札の顔も変わる。
    /// **「すべて」を先頭に置く**（戻れない絞り込みを作らない）
    private var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                circleChip(label: L("すべて", "All"), selected: model.category == nil) {
                    model.select(category: nil)
                } face: {
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(model.category == nil ? WebTheme.accentText : WebTheme.muted2)
                }

                ForEach(model.categoryCovers) { item in
                    let selected = model.category.map {
                        CategoryChoices.isChosen(current: $0, choice: item.category)
                    } ?? false
                    circleChip(label: Labels.Category.name(item.category), selected: selected) {
                        model.select(category: item.category)
                    } face: {
                        DownsampledRemoteImage(url: item.cover.gridImageURL, contentMode: .fill,
                                               aspectRatio: item.cover.aspectRatio.map { CGFloat($0) },
                                               alignment: item.cover.gridAlignment,
                                               assumedRatioLimit: PhotoFrame.assumedRatioLimit)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 2)
        }
    }

    /// 丸い札。選んでいる間は**白い輪**で囲む（色だけだと分かりにくい）
    private func circleChip<Face: View>(label: String, selected: Bool,
                                        action: @escaping () -> Void,
                                        @ViewBuilder face: () -> Face) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                face()
                    .frame(width: 56, height: 56)
                    .background(selected ? AnyShapeStyle(WebTheme.foreground)
                                         : AnyShapeStyle(WebTheme.surface),
                                in: Circle())
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(
                        selected ? WebTheme.foreground : WebTheme.hairline,
                        lineWidth: selected ? 2.5 : 1))
                Text(label)
                    .font(.caption)
                    .foregroundStyle(selected ? WebTheme.foreground : WebTheme.text2)
                    .lineLimit(1)
            }
            .frame(width: 68)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// タグ。**枚数を添える**（押す前に手応えが分かる）
    private var tagChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // 0枚のチップは出さない。**ただし選んでいるものは残す**——カテゴリで
                // 0 になったとき、押して外す手立てが消える
                ForEach(model.tagChips.filter { $0.count > 0 || TagChoices.key(searched) == TagChoices.key($0.tag) },
                        id: \.tag) { item in
                    // v2（2026-10-14・Search の板の県のチップ）: 共通のチップに、枚数を灰の等幅で添える。
                    // 以前はここだけ自前の大きい札（42 前後）で、枚数も同じ字の色だった
                    PillChip(title: item.tag, count: item.count,
                             selected: TagChoices.key(searched) == TagChoices.key(item.tag)) {
                        // タグのチップは送ったのと同じ（すぐ結果・札 #662）
                        setSearched(TagChoices.key(searched) == TagChoices.key(item.tag) ? "" : item.tag)
                    }
                }
            }
            .padding(.horizontal, JPSpace.gutter)
        }
        // 札の押せる余白（上下 5）の分だけ詰め、並びの見た目の間隔は前のまま
        .padding(.vertical, -PillChip.tapSlack)
    }

    /// 季節と時間帯の札（2026-10-03・戦略の計画6）。**1列に 春 夏 秋 冬 ｜ 朝 日中 夕 夜**。
    ///
    /// 札は板の「絞り込み」の丸チップ（`PillChip`・選ぶと白塗り）。季節と時間帯は**1つずつ選べて、
    /// 重ねられる**（「秋」＋「夕」＝秋の夕方）。押し直すと外す。2つの群の間には細い縦線を置き、
    /// 読み上げは「季節 秋」「時間帯 夕」と群の名前から言う（字だけでは「夕」が何の札か分からない）
    private var shootingTimeChips: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ShootingTime.Season.allCases) { season in
                        PillChip(title: season.label, selected: model.timeFilter.season == season) {
                            model.select(season: season)
                        }
                        .accessibilityLabel(L("季節 \(season.label)", "Season: \(season.label)"))
                        .accessibilityIdentifier("search.season.\(season.rawValue)")
                    }
                    Rectangle()
                        .fill(WebTheme.line)
                        .frame(width: JPStroke.hairline, height: 20)
                        .padding(.horizontal, 2)
                        .accessibilityHidden(true)
                    ForEach(ShootingTime.DayPart.allCases) { part in
                        let selected = model.timeFilter.dayPart == part
                        // 当たる写真も撮影地も無い時間帯は薄く出して押せなくする（選んでいる札は外せるよう残す）
                        let usable = selected || availableDayParts.contains(part)
                        PillChip(title: part.label, selected: selected) {
                            model.select(dayPart: part)
                        }
                        .disabled(!usable)
                        .opacity(usable ? 1 : 0.35)
                        .accessibilityLabel(L("時間帯 \(part.label)（\(part.hours)）", "Time of day: \(part.label) (\(part.hours))"))
                        .accessibilityIdentifier("search.dayPart.\(part.rawValue)")
                    }
                }
                .padding(.horizontal, 12)
            }
            .padding(.vertical, -PillChip.tapSlack)

            // 条件を選んだときだけ表示。横スクロールしなくても解除できるよう固定する。
            if !model.timeFilter.isEmpty {
                Button {
                    model.clearTimeFilter()
                } label: {
                    // 🔴 2026-10-14: 字が墨（`accentText` #07090A）で、黒地の上で見えなかった。
                    // 黒地の上の手がかりなので真鍮（CLAUDE.md の owner の好み「デザインの箇所は白より真鍮」）
                    Text(L("すべて解除", "Clear all"))
                        .font(JPFont.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.accent)
                        .padding(.horizontal, 8)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("季節、時間帯の絞り込みをすべて解除", "Clear all season and time filters"))
                .accessibilityIdentifier("search.clearTimeFilters")
                .fixedSize()
                .padding(.trailing, 8)
            }
        }
    }

    /// 当たるものがある時間帯（写真の側はモデル、撮影地の側は索引の `timeOfDayGuide` から。
    /// 索引は時間帯の案内を載せている——2026-10-07 の実データで 1079件中 315件）。
    /// 撮影地の側は索引が替わったときに数えた控え（`spotDayParts`）を使う——body の中で全件を見直さない
    private var availableDayParts: Set<ShootingTime.DayPart> {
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

    // MARK: - 発見

    @ViewBuilder
    private func discoverySection(_ section: SearchDiscovery.Section) -> some View {
        switch section {
        case .places: placesSection
        case .recentSpots:
            SearchRecentSpotsSection(spots: recentSpots, open: openDestination,
                                     onRemove: { slug in
                                         let left = RecentSpotsStore().remove(slug, userId: auth.userId)
                                         recentSpotSlugs = left
                                         refreshRecentSpots(in: officialSpots, slugs: left)
                                     },
                                     onRemoveAll: {
                                         RecentSpotsStore().removeAll(userId: auth.userId)
                                         recentSpotSlugs = []
                                         recentSpots = []
                                     })
        case .sights:
            SearchSightsSection(tiles: placeCounts.seasonTiles(month: month), open: openDestination)
                .opacity(connectivity.isOffline && officialSpots.isEmpty ? 0.45 : 1)
        case .dayParts:
            // 押すと、検索の後の絞り込みと同じ時間帯で絞った結果へ移る
            SearchDayPartsSection(parts: SearchDayPartsSection.shown(available: availableDayParts),
                                  covers: model.dayPartCovers, photosLoaded: model.hasLoaded,
                                  onSelect: { model.select(dayPart: $0) })
        case .quiz: quizSection
        case .spots: popularSpots
        case .featured: featured
        case .colors: colors
        case .seasonal: seasonal
        case .gear: gear
        case .composition: SearchCompositionSection()
        }
    }

    /// いまの月（場所の札6つ・季節の並び）
    private var month: Int { Calendar.current.component(.month, from: Date()) }

    /// 近くの観光スポットの1行と「場所から探す」（札 #797・案A）。近くの1行と場所の段の間は 24（案の模型）
    private var placesSection: some View {
        VStack(alignment: .leading, spacing: JPSpace.xl) {
            // 索引が無い（圏外で読めていない）間は、近くの一覧を作れないので薄く出す
            SearchNearRow(unavailable: officialSpots.isEmpty && spotIndexLoad == .failed) { openDestination(.near) }
            VStack(alignment: .leading, spacing: JPSpace.s) {
                SearchPlacesSection(prefectures: PlaceTilePicker.pick(month: month, counts: placeViews),
                                    counts: spotIndexLoad == .loading ? nil : placeCounts.prefectures,
                                    loading: spotIndexLoad == .loading, countries: CountriesEntry.make(load: spotIndexLoad, hasSpots: !officialSpots.isEmpty,
                                                                   abroad: placeCounts.prefectures == nil ? nil : placeCounts.abroad),
                                    open: openDestination)
                // 索引が読めなかった（電波はある）ときだけ帯。圏外は上の電波なしの帯が言う（帯を2本重ねない）
                if spotIndexLoad == .failed, !connectivity.isOffline {
                    JPStateBand(kind: .partial, title: L("観光スポットを読み込めませんでした", "Couldn't load spots"),
                                message: L("写真と撮影地はそのまま探せます", "You can still search photos and places"),
                                isBusy: spotIndexRetrying, actionIdentifier: "search.spotIndex.retry", action: retrySpotIndex)
                        .padding(.horizontal, JPSpace.gutter)
                }
            }
        }
    }

    /// 最近見た観光スポットの行を作り直す（索引にある物だけ・消された物と下書きは出さない・`RecentSpotsStore.shown`）
    private func refreshRecentSpots(in spots: [OfficialSpot], slugs: [String]? = nil) {
        let next = RecentSpotsStore.shown(slugs ?? recentSpotSlugs, in: spots)
        if next != recentSpots { recentSpots = next }
    }

    /// 最近見た所と県を開いた回数を読み直す（画面に戻ったとき・人が替わったとき）
    private func refreshPlaceMemory() {
        placeViews = PrefectureViewLog().counts(userId: auth.userId)
        let slugs = RecentSpotsStore().slugs(userId: auth.userId)
        recentSpotSlugs = slugs
        refreshRecentSpots(in: officialSpots, slugs: slugs)
    }

    /// 写真を出すために詳細を重ねる行: 候補の観光スポットの上位4つ（欄を押している間）と、最近見た観光スポット（候補は2つ、段は全部）
    private var placePhotoNeeds: [OfficialSpot] {
        let hits = suggesting ? (suggestions?.spots.map(\.spot) ?? []) : []
        return SpotDetailNeeds.indexOnly(hits + recentSpots)
    }

    /// 積む。候補からは焦点を外してから（キーボードを下ろし、戻ったときに最初の画面か結果に戻る）
    private func openDestination(_ target: SearchDestination) {
        fieldFocused = false
        destination = target
    }

    @ViewBuilder
    private func destinationView(_ target: SearchDestination) -> some View {
        let known = SpotScreen.photosKnown(loadFailed: model.loadFailed || !model.hasLoaded, photos: model.everything)
        switch target {
        case .prefecture(let p, let city, let filter):
            PlaceSpotListView(kind: .prefecture(p, city: city), spots: officialSpots, photos: model.everything,
                              photosKnown: known, initialFilter: filter)
        case .filtered(let filter):
            PlaceSpotListView(kind: .filtered(filter), spots: officialSpots, photos: model.everything, photosKnown: known)
        case .near:
            PlaceSpotListView(kind: .near, spots: officialSpots, photos: model.everything, photosKnown: known)
        case .matched(let q, let slugs):
            PlaceSpotListView(kind: .matched(query: q, slugs: slugs), spots: officialSpots, photos: model.everything,
                              photosKnown: known)
        case .prefectures:
            PrefectureGridView(spots: officialSpots, photos: model.everything, photosKnown: known)
        case .countries:
            CountryGridView(spots: officialSpots, photos: model.everything, photosKnown: known)
        case .spot(let slug):
            if let spot = officialSpots.first(where: { $0.slug == slug }) {
                OfficialSpotView(spot: spot, spots: officialSpots, photos: model.everything, photosKnown: known)
            }
        case .person(let userId):
            UserProfileView(userId: userId)
        case .screenshots:
            ScreenshotPlacesView()
        }
    }

    /// 欄を押している間の候補（札 #797・`SearchSuggestionsView`）
    private var suggestionsPanel: some View {
        let typed = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // 2026-12-21 判断: 索引が読めない・空の回は段を作れない。骨組みを出したまま終えない
        let indexState = SearchSuggestionsView.spotIndexState(hasIndex: suggestIndex != nil,
                                                              hasSpots: !officialSpots.isEmpty, load: spotIndexLoad)
        return SearchSuggestionsView(
            query: query,
            // 今の字で作り終えた候補だけ（前の字の候補を出さない・作っている間は「ありません」と言わない）
            result: suggestionsFor == query ? suggestions
                : (typed && indexState != .empty ? nil : SearchSuggestions.Result()),
            people: typed && SearchViewModel.isSearchablePeopleQuery(query) ? dropped.users(model.users) : [],
            peopleSearching: typed && model.isSearching,
            picks: PlaceTilePicker.pick(month: month, counts: placeViews),
            counts: placeCounts.prefectures,
            abroad: placeCounts.abroad,
            sights: placeCounts.seasonTiles(month: month),
            recentSpots: recentSpots,
            recentWords: RecentSearchesStore.shows(query: query, words: recentWords) ? recentWords : [],
            open: openDestination,
            onRecentWord: { pickRecent($0) },
            onRemoveWord: { recentWords = RecentSearchesStore().remove($0, userId: auth.userId) },
            // 2026-11-21 判断（札 #678）: 探すの言葉だけを消す。AI の会話は AI の画面で消す
            onRemoveAllWords: {
                RecentSearchesStore().removeAll(userId: auth.userId)
                recentWords = []
            },
            onPhotos: { submitFromKeyboard() },
            onTag: { tag in
                fieldFocused = false
                suggesting = false
                model.select(scope: .tags)
                setSearched(tag)
            },
            onPeople: {
                model.select(scope: .people)
                submitFromKeyboard()
            },
            spotsFailed: indexState == .failed,
            spotsRetrying: spotIndexRetrying,
            onRetrySpots: retrySpotIndex)
    }

    /// 今日の一問の段（2026-11-12 にホームの上の札から移した・案 第10章）。札の面はホームの上の札と同じ（`TopCardFace`）
    @ViewBuilder
    private var quizSection: some View {
        if let quiz {
            NavigationLink {
                DailyQuizView(photos: model.everything)
            } label: {
                TopCardFace(eyebrow: L("今日の一問", "DAILY QUIZ"), eyebrowLabel: L("今日の一問", "Today's question"),
                            title: L("この写真はどこ？", "Where is this?"),
                            line: quizAnswered
                                ? L("答えました、明日また新しい写真", "Answered, a new photo tomorrow")
                                : L("4つの中から撮影地を当てる", "Guess the spot from four choices"),
                            // 写真を出すなら作者とライセンスも出す（ホームの札と同じ・出典の頭は切らない `TopCardCredit`）
                            detail: nil, credit: TopCardCredit(photo: quiz.photo),
                            backdrop: nil, backdropURL: quiz.photo.url)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("search.quiz")
        }
    }

    /// 撮影スポットの索引を読む**ただ1つの口**（最初の `.task`・段の「もう一度試す」・引き下げの `reloadAll`）。
    /// 失敗を空と分けて覚える（場所の段が「読み込めませんでした」の帯を出し、札の件数を骨格のままにしない・札 #524・#797）。
    /// 語の検索での使い方は前と同じ（取れなければ空で、節を出さないだけ）。
    /// 2026-11-11（確かめ役の指摘）: 以前は引き下げが索引を別に読んでいて、取れても段が「読み込めませんでした」のままだった
    private func loadSpotIndex(force: Bool) async {
        let service = environment.spots
        guard let result = await SpotPrefectureIndex.loaded({ try await service.fetchIndex(force: force) }) else { return }
        if let spots = result.spots { officialSpots = spots }
        spotIndexLoad = result.load
    }

    /// 段の「もう一度試す」（圏外から戻ったときなど）。404 の「無い」を覚えていても読み直す（`force`）
    private func retrySpotIndex() {
        guard !spotIndexRetrying else { return }
        spotIndexRetrying = true
        Task {
            defer { spotIndexRetrying = false }
            await loadSpotIndex(force: true)
        }
    }

    /// 人気スポット（モック2）。**写真から数えた件数**を出す。
    ///
    /// モックの「富士山 12,421件」のような数は、場所そのものの台帳が
    /// 無いので出せない（`api-user` に場所のマスタは無い）。
    /// **この写真たちの中で何枚あるか**なら正確に言える。
    @ViewBuilder
    private var popularSpots: some View {
        let spots = model.popularSpots
        if !spots.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                sectionHeader(eyebrow: L("撮影地", "PLACES"), spoken: L("撮影地", "Places"),
                              title: L("人気の撮影地", "Popular places")) {
                    // 行き先はマップの札（板 11）。撮影地のピンが並ぶ
                    Button {
                        TabRouter.shared.openMap()
                    } label: {
                        MoreLink(text: L("地図で見る", "View on map"))
                    }
                    .buttonStyle(.plain)
                }
                // 156×116 の札を横に送る（板 11）
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(spots) { spot in
                            spotLink(spot) { spotCard(spot) }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    /// 「人気の撮影地」の札の行き先（2026-10-11 判断: 旧「注目スポット」。指すのは写真から導く撮影地）。
    ///
    /// **2枚以上ある地点は、スポットの画面へ**（モック5）。この札が
    /// 指しているのは写真ではなく**場所**で、スポットの画面はその場所の
    /// 写真も並べる（`spotPhotos`）ので、集約へ行くより出るものが多い。
    ///
    /// 🔴 **ここを繋ぐまで、モック5 は誰にも出なかった。** 入口は
    /// 写真の詳細と地図のピンの2つだけで、どちらも「開いた写真の撮影地に
    /// 2枚以上あるか」「ピンをうまく押せるか」に左右される。実際 run 54 の
    /// 巡回では、いちばん新しい写真の撮影地（三条市, 日本）が1枚だったので
    /// 導線が出ず、**実機の絵を1枚も撮れなかった**。
    ///
    /// 1枚だけの地点は今までどおり集約（`TagPhotosView`）へ。どちらにするかは `PopularSpotDestination` が決める
    @ViewBuilder
    private func spotLink<Label: View>(_ spot: DiscoverySections.Spot,
                                       @ViewBuilder label: () -> Label) -> some View {
        NavigationLink {
            // 行き先の計算は開いたときだけ（`PopularSpotDestination`・2026-11-28 判断）。ここで呼ぶと body のたびに走る
            PopularSpotDestination(label: spot.id, photos: model.everything)
        } label: {
            label()
        }
        .buttonStyle(.plain)
        // 実機の絵の道しるべ（`ScreenshotTests`）。**位置で探させない**
        .accessibilityIdentifier("search.spot")
    }

    /// 季節のおすすめ（モック2）。**いまの季節のタグ**から新しい順に。
    /// 3列の格子に1段ぶん、「すべて →」で全部（形は板 12）
    @ViewBuilder
    private var seasonal: some View {
        let photos = model.seasonal
        if !photos.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                // **「おすすめ」とは書かない**——推薦の口は無く、
                // 中身は「いまの季節のタグが付いた写真」そのもの。
                // どのタグで集めたかは「すべて」の先の注記に出す（板 11 はこの段に説明を置かない）
                sectionHeader(eyebrow: L("いまの季節", "THIS SEASON"), spoken: L("いまの季節", "This season"),
                              title: L("いまの季節の写真", "This season")) {
                    NavigationLink {
                        CollectionPhotosScreen(title: L("いまの季節の写真", "This season"),
                                               note: model.seasonalNote,
                                               photos: model.seasonalAll,
                                               eyebrow: L("いまの季節", "THIS SEASON"), eyebrowSpoken: L("いまの季節", "This season"))
                    } label: {
                        MoreLink(text: Labels.Common.seeAll)
                    }
                    .buttonStyle(.plain)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: WebTheme.gridSpacing),
                                         count: 3),
                          spacing: WebTheme.gridSpacing) {
                    ForEach(photos) { photo in
                        PhotoZoomLink(photo: photo) {
                            PhotoDetailView(photo: photo, context: model.seasonalAll)
                        } label: {
                            PhotoFrame(photo: photo, aspect: 1, corner: 0)
                        }
                        .buttonStyle(.plain)
                    }
                }
                // 押したマスから写真の詳細が広がる（`PhotoZoom`）
                .photoZoomScope(photos)
                // v2（Search の板の `.grid3`）: 格子は端 16 の内側に置き、外枠だけ角 14 で丸める（中のすき間 2 はそのまま）
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
                .padding(.horizontal, JPSpace.gutter)
            }
        }
    }

    /// おすすめ · [カテゴリ名]（板 11）。**ホームと同じ塊**（`FeaturedGroups`）の
    /// 先頭の1つ。「すべて見る」の行き先もホームと同じそのカテゴリの集約
    @ViewBuilder
    private var featured: some View {
        if let group = model.featured {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                // 2026-12-02 判断: 眉は「ピックアップ」、題は「おすすめ」（Web のホームの節と同じ順）。何のカテゴリかは眉の後ろに添える
                // （「すべて見る」の行き先がそのカテゴリなので、名前を消さない。英語の表示と同じ形）
                sectionHeader(eyebrow: L("ピックアップ\u{2002}\(group.label)", "PICKS\u{2002}\(group.label)"),
                              spoken: L("ピックアップ\u{2002}\(group.label)", "Picks\u{2002}\(group.label)"),
                              title: L("おすすめ", "Picks")) {
                    NavigationLink {
                        TagPhotosView(kind: .category(group.id))
                    } label: {
                        MoreLink(text: Labels.Common.seeAll)
                    }
                    .buttonStyle(.plain)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: WebTheme.gridSpacing) {
                        ForEach(group.photos) { photo in
                            PhotoZoomLink(photo: photo, corner: JPRadius.s) {
                                PhotoDetailView(photo: photo, context: group.photos)
                            } label: {
                                PhotoFrame(photo: photo, aspect: 3.0 / 4.0, corner: JPRadius.s)
                                    .frame(width: 120)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    // 押した札から写真の詳細が広がる（`PhotoZoom`）
                    .photoZoomScope(group.photos)
                }
            }
        }
    }

    /// 撮影地の札（板 11: 156×116・角丸14・枚数は等幅 12——板の 10 は本文の最小 12 に上げた）。
    /// **枚数は数えたもの**
    ///
    /// v2（2026-10-14・Search の板の PLACES）: 名前は明朝（板 16 → 明朝の下限の 18）。写真の上なので白だけ。
    ///
    /// 2026-10-30 判断（owner 採用・#419・Search の板の①）: **「◯枚の写真」の行を外し、名前だけにした。**
    /// 枚数は選ぶ手がかりにならない（並びはもう多い順）。名前は札の下端から 10（板の `padding: 28px 12px 10px`）
    private func spotCard(_ spot: DiscoverySections.Spot) -> some View {
        Color.clear
            .frame(width: 156, height: 116)
            .overlay {
                DownsampledRemoteImage(url: spot.cover.gridImageURL, contentMode: .fill,
                                       aspectRatio: spot.cover.aspectRatio.map { CGFloat($0) },
                                       alignment: spot.cover.gridAlignment,
                                       assumedRatioLimit: PhotoFrame.assumedRatioLimit)
            }
            .overlay(alignment: .bottomLeading) {
                Text(LocationMatch.display(spot.id))
                    .font(JPFont.rowTitle)
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .padding(.horizontal, JPSpace.s)
                    .padding(.top, JPSpace.section)
                    .padding(.bottom, Self.spotNameBottomInset)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.8)],
                                   startPoint: .top, endPoint: .bottom)
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
            .contentShape(RoundedRectangle(cornerRadius: JPRadius.m))
    }

    /// 撮影地の札の名前と札の下端のあいだ（板の 10・2026-10-30 owner 採用）
    nonisolated static let spotNameBottomInset: CGFloat = 10

    /// 色から探す（モック9-5）。
    ///
    /// **色を持たない写真は出さない。** 代表色はアップロードのときに
    /// 計算して保存するもので、持っていない写真は「色が分からない」の
    /// であって「黒い」のではない。
    @ViewBuilder
    private var colors: some View {
        let sections = model.colors
        if !sections.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                sectionHeader(eyebrow: L("色", "COLORS"), spoken: L("色", "Colors"), title: L("色から探す", "Browse by color"))
                // 丸い写真に名前（板 11）。**幅を5つに割り、左から詰めて置く**——色味は最大5つ。
                //
                // 2026-10-30 判断（owner 採用・#419・Search の板の③）: 以前は並んだ数で幅を割っていたので、
                // 色が3つだと1つ1つが広がり、丸が左右に離れて浮いた。いまは数によらず5等分の位置
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0, alignment: .top),
                                         count: Self.colorColumnCount),
                          alignment: .leading, spacing: JPSpace.s) {
                    ForEach(sections) { section in
                        NavigationLink {
                            ColorPhotosView(section: section)
                        } label: {
                            colorCircle(section)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
            }
        }
    }

    private func colorCircle(_ section: ColorFamilies.Section) -> some View {
        VStack(spacing: 6) {
            DownsampledRemoteImage(url: section.photos.first?.gridImageURL, contentMode: .fill,
                                       aspectRatio: section.photos.first?.aspectRatio.map { CGFloat($0) },
                                       alignment: section.photos.first?.gridAlignment ?? .center,
                                       assumedRatioLimit: PhotoFrame.assumedRatioLimit)
                // v2（Search の板）: 実際の写真の丸 62・縁は白 8%
                .frame(width: Self.colorCircleSize, height: Self.colorCircleSize)
                .background(WebTheme.surface, in: Circle())
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
            // 本文の最小 12pt（`.caption` は標準で 12pt・字の大きさの設定に追従する）。
            // 縮めずに2行まで折る（英語の「Forest & nature」が5列に入らない）
            Text(section.family.note)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text2)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ColorFamilies.accessibilityLabel(section.family, count: section.count))
    }

    /// 色の丸の大きさ（v2 の板の 62）
    nonisolated static let colorCircleSize: CGFloat = 62

    /// 色の丸の列の数。**並んだ色の数ではなく常に5**（色味の最大の数・2026-10-30 owner 採用）
    nonisolated static let colorColumnCount = 5

    /// 機材から探す。
    ///
    /// 2026-10-30 判断（owner 採用・#419・Search の板の②）: **縦の3行をやめ、横に並べた札3枚にした。**
    /// 札の中は上から カメラの印 → 名前 → 焦点距離。枚数と「›」は外した（数は合図ではなく、
    /// 札全体が押せることは形で分かる）。**写真の無い区分は出さず、残りで幅を等分する**
    /// （`GearGroups.sections` が空の区分を落とす。札は並んだ数の列に割る）。
    ///
    /// **分け方を隠さない**——名前の下の小さい字に「〜35mm」を出す。
    /// レンズ名で分けないのは、ズーム1本が広角も望遠も撮れるから。
    @ViewBuilder
    private var gear: some View {
        let sections = model.gear
        if !sections.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                sectionHeader(eyebrow: L("機材", "GEAR"), spoken: L("機材", "Gear"), title: L("機材から探す", "Browse by gear"))
                HStack(spacing: Self.gearCardSpacing) {
                    ForEach(sections) { section in
                        NavigationLink {
                            GearPhotosView(section: section)
                        } label: {
                            gearCard(section)
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(section.group.accessibilityLabel)
                        .accessibilityAddTraits(.isButton)
                        // 実機の絵の道しるべ（`ScreenshotTests`）
                        .accessibilityIdentifier("search.gear.\(section.group.rawValue)")
                    }
                }
                // 3枚の高さをそろえる（大きい字で1枚だけ伸びても、残りも同じ高さに伸ばす。
                // `minHeight` だけでは HStack は高さをそろえず、下端がずれた・2026-10-30 確かめ役の指摘）
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, JPSpace.gutter)
            }
        }
    }

    /// 機材の札（板: 390 幅で約112×88・内側 上下10 左右12・角14・地 surface-1・縁 白8%）
    private func gearCard(_ section: GearGroups.Section) -> some View {
        // 今と同じ線のカメラの印（時間帯の札と同じ部品・`SearchIconCard`）
        SearchIconCard(symbol: "camera", title: section.group.label, detail: section.group.range)
    }

    /// 機材の札の寸法（Search の板の②・2026-10-30 owner 採用）。高さは押せる所の 44 を上回る
    nonisolated static let gearCardHeight: CGFloat = 88
    nonisolated static let gearCardSpacing: CGFloat = 8
    nonisolated static let gearCardPaddingV: CGFloat = 10
    nonisolated static let gearCardPaddingH: CGFloat = 12
    nonisolated static let gearIconSize: CGFloat = 24
    nonisolated static let gearIconGap: CGFloat = 6
    /// 機材の札の名前の行の上限（大きい字で切らずに折る）
    nonisolated static let gearNameLineLimit = 2

    private func sectionHeader(eyebrow: String, spoken: String, title: String) -> some View {
        sectionHeader(eyebrow: eyebrow, spoken: spoken, title: title) { EmptyView() }
    }

    /// 段の見出し。**v2（2026-10-14・Search の板）**: 眉（真鍮＋消える線）と右の「すべて ›」の行（#417 ②）→ 明朝 22
    /// （共通の `JPSectionHeading`・`MoreLink`）。以前は 12pt の灰の小さい見出しだった
    private func sectionHeader<Trailing: View>(eyebrow: String, spoken: String, title: String,
                                               @ViewBuilder trailing: () -> Trailing) -> some View {
        JPSectionHeading(eyebrow: eyebrow, spoken: spoken, title: title, trailing: trailing)
            .padding(.horizontal, JPSpace.gutter)
    }

    // MARK: - 結果

    /// 引き下げ・「もう一度試す」の読み直し。**重ねて走らせない**（続けて押すと古い回が
    /// 新しい回を上書きした・2026-10-02 のレビュー）
    private func reloadAll() async {
        guard !isReloading else { return }
        isReloading = true
        defer { isReloading = false }
        await model.reloadPhotos(environment: environment, force: true, hidden: hidden.snapshot)
        await model.search(searched, environment: environment)
        // 撮影スポットの索引も、取れていなければ取り直す（`.task(id:)` は
        // 語・絞り込みが変わらないと走らないので、引き下げても節が出ないままだった）。
        // 発見の顔の「季節・時間帯から探す」も索引を使うので、語が無くても取る。force は付けない——取り損ねた回
        // （圏外）は控えが無いので取り直し、404 の「無い」は60秒覚えたまま叩かない
        if officialSpots.isEmpty {
            await loadSpotIndex(force: false)
        }
        // 別名も同じ（詳細を開いている間に届いた回は捨てているので、ここで取り直す）
        // 引き下げの途中で詳細を開いたら入れ替えない（`.task(id: query)` の 🔴）
        if !searched.isEmpty, spotAliases.isEmpty {
            let fetched = await environment.spots.fetchAliases()
            if isOnScreen { spotAliases = fetched }
        }
    }

    @ViewBuilder
    private var results: some View {
        // 人は写真より先に出す（名前で探しているなら、それが目当て）。
        // ブロックした人は出さない（`/users/search` はブロックを知らない）。
        // **写しで落とす**——描くたびに今の集合で絞ると、人のページでブロックした瞬間に
        // 元の行が消え、そのページが閉じる
        let users = model.scope.showsPeople ? dropped.users(model.users) : []
        if !users.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                // v2: 結果の節の名前は眉（真鍮＋消える線・黒地の上）
                JPEyebrowLine(L("人", "People"))
                ForEach(users) { user in
                    NavigationLink {
                        UserProfileView(userId: user.userId)
                    } label: {
                        HStack(spacing: 12) {
                            // その人が選んだプロフィールの色の細い輪（札 #772・2026-12-06 判断。Web のユーザー検索の行と同じ。
                            // 出さない色の決まりは人のページと同じ部品 `ProfileColorRing`。行にストーリーの輪は無いので重ならない）
                            FaceImage(profile: user, url: user.avatarURL())
                                .frame(width: 44, height: 44)
                                .clipShape(Circle())
                                .profileColorRing(ProfileColorRing.shownColor(user.themeColor, userId: user.userId),
                                                  probe: "search.user.colorRing")
                            Text(user.name)
                                .font(JPFont.bodyEmphasis)
                                .foregroundStyle(WebTheme.text)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(WebTheme.text3)
                                .accessibilityHidden(true)
                        }
                        // v2: 人の行は 64（`JPHeight.tallRow`）
                        .frame(minHeight: JPHeight.tallRow)
                        // `.plain` は字と絵の上だけが当たる——間の空き（Spacer）も押せるように
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }

        if model.scope.showsPhotos {
            spotResults
            photoResults
        } else if users.isEmpty, Self.showsPeopleNoHit(query: searched, searching: model.isSearching,
                                                       failed: model.usersFailed, tooShort: model.peopleQueryTooShort) {
            // 2026-11-14 判断（前回の点検の「空と0件の形をそろえる」の残り）: 人の0件も空の部品（印・明朝 20 の見出し・
            // 説明・一手）にする。前は灰の本文「見つかりませんでした」だけで、写真の0件（地図への出口）と形が割れていた。
            // 一手は「すべてで探す」——打った語のまま写真・撮影地・観光スポットにも当てる（語を打ち直させない）
            EmptyState(icon: "person.2", title: L("見つかりませんでした", "No results"),
                       message: L("名前か @ユーザー名の一部で探せます", "Search by part of a name or @username"),
                       actionTitle: L("すべてで探す", "Search everything"),
                       actionIdentifier: "search.people.noHit") {
                model.select(scope: .all)
            }
        } else if users.isEmpty, peopleLoadFailed {
            // **「読み込めなかった」と「見つからなかった」を分ける**。2026-11-30 判断: 失敗は共通の帯
            // （文と「もう一度試す」を合わせる。前は「引き下げて読み直せます」の文の下に「もう一度試す」があった）。
            // 探している間は押せない（`isSearching`。語ごとの回の番号で古い答えも捨てている）。
            // 圏外で読めなかった回は、上の圏外の帯だけ（帯を2本重ねない・「見つかりませんでした」とも言わない・`DMOfflineStrip.showsFailure`）
            if DMOfflineStrip.showsFailure(offline: connectivity.isOffline) {
                ErrorBanner(title: Labels.Common.loadFailed, message: Labels.Common.checkConnection,
                            isBusy: model.isSearching) {
                    Task { await model.search(searched, environment: environment) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 24)
            }
        } else if users.isEmpty {
            // 人だけを探しているとき。**打つ前と見つからなかったを分ける**
            Text(searched.isEmpty
                 ? L("名前を入れると人を探せます", "Type a name to find people")
                 : (model.isSearching ? L("探しています…", "Searching…")
                    : (model.peopleQueryTooShort
                       ? L("英数字は2文字から探せます", "Type at least 2 letters or numbers")
                       : L("見つかりませんでした", "No results"))))
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
                .padding(.horizontal, 16)
                .padding(.vertical, 24)
        }
    }

    /// 人を読み込めなかった（打った語があり、探し終わって失敗した）
    private var peopleLoadFailed: Bool {
        !searched.isEmpty && !model.isSearching && model.usersFailed
    }

    /// 語に当たる撮影スポット（名前・読み・英語名・別名・都道府県・市区町村）。地図の検索と同じ当て方に、別名を足したもの
    ///
    /// 季節・時間帯を選んでいるときは、その季節・時間帯の案内を持つ撮影地に絞る（`ShootingTime`）。
    /// **語が無くても出す**——「秋」だけ選べば、秋の案内のある撮影地が並ぶ（場所の図鑑が主役・戦略の計画6）
    ///
    /// 🔴 **控えを通す（2026-11-13 判断・札 #590「探すの検索が重い」）。** body の中で何度も呼ばれる
    /// （1字ごとに 9〜12 回・Mac の回 1219）。以前は呼ばれるたびに全件（3,899 件）の字をそろえて当て直し、
    /// 1字で 3.8〜7.3 秒、画面が止まっていた。いまは語・絞り込み・索引・別名が同じ間は1回だけ当てる
    /// （`SearchSpotHits`）。**下書きは出さない**（地図の一覧・ホームと同じ。「撮影地ガイド」と名乗らせない）
    private var spotHits: [OfficialSpot] {
        spotHitsResult.rows
    }

    /// `spotHits` と、まだ分からない（そろえた索引を作っている最中）か。
    /// **作っている最中は0件と扱わない**（「見つかりませんでした」と言わない・2026-11-13 確かめ役の指摘）
    private var spotHitsResult: SearchSpotHits.Hits {
        // 呼ばれた回数と時間を語ごとに数える（UI テストのときだけ・2026-11-13 札 #590）
        PerfRecorder.shared.searchSpotHits { () -> SearchSpotHits.Hits in
            spotHitsMemo.hits(spots: officialSpots, index: spotSearchIndex, query: searched,
                              filter: model.timeFilter, showsSpots: model.scope.showsSpots)
        }
    }

    /// 撮影スポットの節を開いた鍵（語と絞り込みが変わったら畳む）
    private var spotsExpandKey: String {
        "\(searched)|\(model.timeFilter.season?.rawValue ?? "")|\(model.timeFilter.dayPart?.rawValue ?? "")"
    }

    /// **撮影スポットの節**（写真の件数とは混ぜない）。最初は5件、押すと全部
    @ViewBuilder
    private var spotResults: some View {
        let hits = spotHits
        if !hits.isEmpty {
            let expanded = spotsExpandedFor == spotsExpandKey
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                // 季節・時間帯で絞っているときは「冬の案内がある撮影スポット」（`ShootingTime.Filter.spotsHeading`）。
                // v2: 結果の節の名前は眉（真鍮＋消える線）
                JPEyebrowLine(model.timeFilter.spotsHeading(count: hits.count))
                // v2: 行を束ねる札（#0E0E0F・白 8% の縁・角 16）と白 8% の区切り線（共通の `JPCard`）
                JPCard {
                    ForEach(Array((expanded ? hits : Array(hits.prefix(5))).enumerated()), id: \.element.id) { i, spot in
                        if i > 0 { JPCardDivider() }
                        NavigationLink {
                            OfficialSpotView(spot: spot, spots: officialSpots, photos: model.everything,
                                             photosKnown: SpotScreen.photosKnown(loadFailed: model.loadFailed || !model.hasLoaded, photos: model.everything))
                        } label: {
                            spotRow(spot)
                        }
                        .buttonStyle(.plain)
                        .spotWishFlag(spot, inset: JPSpace.m)
                    }
                }
                if hits.count > 5 {
                    Button {
                        spotsExpandedFor = expanded ? nil : spotsExpandKey
                    } label: {
                        Text(expanded ? L("閉じる", "Show fewer") : L("すべて表示（\(hits.count)か所）", "Show all \(hits.count)"))
                            .font(JPFont.bodyEmphasis)
                            .foregroundStyle(WebTheme.accent)
                            .frame(minHeight: WebTheme.minTapTarget)
                            // `.plain` は字の上だけが当たる——44 の帯ぜんぶを押せるように
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .accessibilityIdentifier("search.spots")
            // 季節・時間帯で絞っているときは、出ている行に案内の文を添える。分けた置き場の索引だけの行は
            // 文を持たないので、**出ている行だけ**詳細を重ねる（`SpotDetailNeeds`・2026-10-07）
            .task(id: SpotDetailNeeds.key(model.timeFilter.isEmpty ? [] : (expanded ? hits : Array(hits.prefix(5))))) {
                let needs = SpotDetailNeeds.indexOnly(model.timeFilter.isEmpty ? [] : (expanded ? hits : Array(hits.prefix(5))))
                guard !needs.isEmpty else { return }
                let merged = await environment.spots.withDetails(officialSpots, for: needs)
                guard !Task.isCancelled, isOnScreen else { return }
                officialSpots = merged
            }
        }
    }

    private func spotRow(_ spot: OfficialSpot) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 17))
                .foregroundStyle(WebTheme.accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                // v2（Search の板の撮影スポットの行）: 名前は明朝（板 17 → 明朝の下限の 18）
                Text(spot.name)
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(1)
                Text(Self.spotSubtitle(spot))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .lineLimit(1)
                // 季節・時間帯で絞っているときは、その案内の文を添える（なぜ並ぶのかを見せる・板 11 の
                // 「THIS SEASON」の札と同じ中身）
                if let guide = ShootingTime.guide(for: spot, filter: model.timeFilter) {
                    Text(guide)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .lineLimit(2)
                }
            }
            .padding(.vertical, JPSpace.s)
            Spacer(minLength: 0)
            SpotWishFlagSpace()
        }
        .padding(.horizontal, JPSpace.m)
        .frame(minHeight: JPHeight.tallRow)
        .contentShape(Rectangle())
    }

    /// 「撮影スポット・山形県 尾花沢市」（海外は国から）。2026-10-11 判断: 呼び名をそろえた（旧「撮影地ガイド」）
    nonisolated static func spotSubtitle(_ spot: OfficialSpot) -> String {
        let r = spot.region
        let place = [r?.country, r?.prefecture, r?.city].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        let head = L("観光スポット", "Photo spot")
        return place.isEmpty ? head : "\(head)\u{2002}\(place)"
    }

    /// 文の読み取りを重ねて0件と決まったか（まだ外し方を見ていない間だけ）
    private var needsRelaxing: Bool {
        guard let reading, !reading.relaxTried, !isReadingSentence else { return false }
        return zeroHitOnTop
    }

    /// 0件の文を絞り込みの上（チップのすぐ下）に出すか（`zeroHitOnTop(...)`）
    private var zeroHitOnTop: Bool {
        Self.zeroHitOnTop(discovering: isDiscovering, showsPhotos: model.scope.showsPhotos,
                          hasLoaded: model.hasLoaded, photosEmpty: model.shown.isEmpty,
                          spotsEmpty: spotHits.isEmpty, spotsPending: spotHitsResult.pending,
                          usersEmpty: !model.scope.showsPeople || dropped.users(model.users).isEmpty,
                          loadFailed: model.loadFailed && model.everything.isEmpty)
    }

    /// **0件の文と地図への出口を、絞り込みの上に出すか**（2026-10-21 判断・run 609 の 11b）。
    /// 写真も撮影スポットも人も0件で、読み終えていて、読み込みの失敗ではないとき。
    /// 失敗は「引き下げて読み直せます」を結果の場所に出したまま（0件と言わない）
    /// 撮影スポットがまだ分からない間（`spotsPending`・そろえた索引を作っている最中）は出さない（2026-11-13・札 #590）
    nonisolated static func zeroHitOnTop(discovering: Bool, showsPhotos: Bool, hasLoaded: Bool,
                                         photosEmpty: Bool, spotsEmpty: Bool, spotsPending: Bool = false,
                                         usersEmpty: Bool, loadFailed: Bool) -> Bool {
        !discovering && showsPhotos && hasLoaded && photosEmpty && spotsEmpty && !spotsPending && usersEmpty && !loadFailed
    }

    /// 季節・時間帯のチップを出すか。**0件の間は畳む**（チップの列が0件の文をキーボードの裏へ押し下げていた）。
    /// ただし季節・時間帯を選んでいる間は残す（外す手立てを消さない）
    /// 種類のチップを出すか（2026-11-16 判断 A10）。季節・時間帯と同じく**0件の間は畳み**、選んでいる種類があれば外せるよう残す
    nonisolated static func showsCategoryChips(zeroHit: Bool, categoryChosen: Bool) -> Bool {
        !zeroHit || categoryChosen
    }

    nonisolated static func showsTimeChips(zeroHit: Bool, timeFilterEmpty: Bool) -> Bool {
        !zeroHit || !timeFilterEmpty
    }

    @ViewBuilder
    private var photoResults: some View {
        if !zeroHitOnTop {
            photoResultsBody
        }
    }

    @ViewBuilder
    private var photoResultsBody: some View {
        // **件数と並び替えは結果の上**（提案の絵）
        HStack {
            // 撮影スポットの節が上に出るので、ここは「写真」と名乗る（スポットまで0件に読ませない）
            Text(searched.isEmpty
                 ? L("検索結果: \(model.shown.count)件", "\(model.shown.count) results")
                 : L("写真: \(model.shown.count)件", "Photos: \(model.shown.count)"))
                .font(JPFont.footnote.monospacedDigit())
                .foregroundStyle(WebTheme.text2)
            Spacer()
            Menu {
                ForEach(GallerySort.feedChoices) { option in
                    Button(option.label) { model.select(sort: option) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(model.sort.label)
                    Image(systemName: "chevron.down").font(.caption2)
                }
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .frame(minHeight: WebTheme.minTapTarget)
            }
        }
        .padding(.horizontal, 16)

        // 季節・時間帯の分け方（撮影日・撮影時刻のどちらで、どこで区切ったか）を隠さない
        if let note = model.timeFilter.note {
            Text(note)
                .font(.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .accessibilityIdentifier("search.time.note")
        }

        if model.shown.isEmpty && !model.hasLoaded {
            // 最初の読み込みが返るまでは何も言わない（失敗とも0件とも言わない）。
            // v2（Components 06）: 回る印ではなく格子の形の灰の骨格
            JPLoadingState(kind: .grid)
        } else if model.shown.isEmpty {
            emptyPhotoResults
        } else {
            SearchGrid(photos: model.shown)
        }
    }

    /// 写真が0件・読み込めなかったときの文と一手
    ///
    /// **「読み込めなかった」と「見つからなかった」を分ける。**
    /// 2026-11-30 判断: 読み込めなかったときは共通の帯（文と「もう一度試す」を合わせる。前は
    /// 「引き下げて読み直せます」の文の下に「もう一度試す」があった）。
    /// 0件なら検索語を捨てさせず、地図で同じ目的を続けられる出口を出す。
    @ViewBuilder
    private var emptyPhotoResults: some View {
        if model.loadFailed && model.everything.isEmpty {
            // 圏外で読めなかった回は、上の圏外の帯だけ（帯を2本重ねない・0件の文にも落とさない・`DMOfflineStrip.showsFailure`）
            if DMOfflineStrip.showsFailure(offline: connectivity.isOffline) {
                ErrorBanner(title: Labels.Common.loadFailed, message: Labels.Common.checkConnection,
                            isBusy: isReloading) {
                    Task { await reloadAll() }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 24)
            }
        } else {
            VStack(spacing: 18) {
                // 上に撮影スポットが当たっているとき・まだ分からないとき（索引を作っている最中）は
                // 「写真は」と言う（全部0件に読ませない・2026-11-13 札 #590）
                Text(spotHitsResult.isEmpty ? L("見つかりませんでした", "No results")
                     : L("写真は見つかりませんでした", "No photos found"))
                    // 2026-11-16 判断（A10・案の模型）: 0件の見出しは明朝 20（空の部品 `EmptyState` と同じ段）
                    .font(JPFont.stateTitle)
                    .foregroundStyle(WebTheme.text)
                    .multilineTextAlignment(.center)
                // 観光スポットにも当たらないときは、名前と読みの近いものを「もしかして」で（3件まで）
                if spotHitsResult.isEmpty, !spotHitsResult.pending, didYouMean.query == searched, !didYouMean.spots.isEmpty {
                    didYouMeanList(didYouMean.spots)
                }
                // 打った語を地図へ持っていく（地図で打ち直させない。タグの語は除く）。
                // 2026-11-16 判断（A10・案の模型）: 0件の画面の一手なので**主ボタン**（写真の無い画面＝真鍮の塗りに墨・高さ 50）
                Button { tabRouter.openMap(query: model.scope.mapQuery(for: searched)) } label: {
                    Label(L("地図で撮影地を探す", "Explore shooting places on the map"), systemImage: "map")
                        .jpCapsuleFace(font: .callout.weight(.semibold), text: WebTheme.accentText,
                                       fill: JPPillStyle.accent.fill, border: Color.clear, fullWidth: false,
                                       minHeight: JPHeight.primaryButton, textInset: JPSpace.l)
                        // `.plain` は字と絵の上だけが当たる——塗りの全体を押せるように
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search.emptyMap")
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 24)
            // 索引が後から届いたら探し直す（空の索引で出した「候補なし」を残さない・2026-12-22）
            .task(id: "\(officialSpots.count)#\(searched)") {
                let query = searched, spots = officialSpots
                let found = await Task.detached(priority: .userInitiated) {
                    SpotSuggest.closest(query: query, spots: spots)
                }.value
                guard !Task.isCancelled else { return }
                didYouMean = (query, found)
            }
        }
    }

    /// 「もしかして」の行（押すとその観光スポットの頁）。札は撮影スポットの節と同じ `JPCard`
    private func didYouMeanList(_ spots: [OfficialSpot]) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(SpotSuggest.heading)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .accessibilityAddTraits(.isHeader)
            JPCard {
                ForEach(Array(spots.enumerated()), id: \.element.id) { i, spot in
                    if i > 0 { JPCardDivider() }
                    NavigationLink {
                        OfficialSpotView(spot: spot, spots: officialSpots, photos: model.everything,
                                         photosKnown: SpotScreen.photosKnown(loadFailed: model.loadFailed || !model.hasLoaded,
                                                                             photos: model.everything))
                    } label: {
                        spotRow(spot)
                    }
                    .buttonStyle(.plain)
                    .spotWishFlag(spot, inset: JPSpace.m)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("search.didYouMean")
    }
}

/// 打っている途中の候補を作り直す鍵（字・焦点・材料ができたか）
private struct SuggestNeed: Hashable {
    let query: String
    let focused: Bool
    let ready: Bool
}

/// 欄の右の「キャンセル」（欄を押している間だけ・案A の模型 `.p-cancel`）。当たりは 44
private struct SearchCancelSlot: ViewModifier {
    let focused: Bool
    let cancel: () -> Void

    func body(content: Content) -> some View {
        HStack(spacing: JPSpace.xs) {
            content
            if focused {
                Button(action: cancel) {
                    Text(L("キャンセル", "Cancel"))
                        .font(JPFont.body)
                        .foregroundStyle(WebTheme.text)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityIdentifier("search.cancel")
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
    }
}

/// 撮影スポットの索引を取りに行く鍵（語と季節・時間帯。どちらかが変わったら見直す）
private struct SpotIndexNeed: Hashable {
    let query: String
    let filter: ShootingTime.Filter
}

@MainActor
final class SearchViewModel: ObservableObject {

    @Published private(set) var users: [UserProfile] = []
    @Published private(set) var popularTags: [String] = []
    @Published private(set) var isSearching = false
    /// 人の検索が**通信などで失敗した**（「見つかりませんでした」と分ける）
    @Published private(set) var usersFailed = false
    /// 人の検索に**短すぎる語**（英数字1字・`@` だけ）。サーバーは探さずに空で返すので、
    /// 「見つかりませんでした」と言わずに何字から探せるかを出す
    @Published private(set) var peopleQueryTooShort = false
    /// いまの `users` を引いた語。**同じ語で失敗した回は一覧を残す**
    /// （通報・引き下げで読み直して圏外だった回に、開いているプロフィールの元の行を消さない）
    private var usersQuery: String?
    /// 写真の一覧を取れなかった（読み込み中・0枚と分ける）
    @Published private(set) var loadFailed = false
    /// 最初の読み込みが（成功でも失敗でも）返ったか
    @Published private(set) var hasLoaded = false
    /// 候補タグと枚数（提案の絵の「winter 13」）
    @Published private(set) var tagCounts: [(tag: String, count: Int)] = []
    @Published private(set) var categories: [String] = []
    /// 丸い札に出す分類と、その代表写真（モック9-2）
    @Published private(set) var categoryCovers: [CategoryCovers.Item] = []
    /// 発見の塊（モック2）
    @Published private(set) var popularSpots: [DiscoverySections.Spot] = []
    /// 格子に出す数だけ（`SearchDiscovery.seasonalPreview`）
    @Published private(set) var seasonal: [Photo] = []
    /// 「すべて →」の先に並べる全部
    @Published private(set) var seasonalAll: [Photo] = []
    /// おすすめ · [カテゴリ名]（板 11）
    @Published private(set) var featured: FeaturedGroups.Group?
    /// 種類チップ（板 11）
    @Published private(set) var scope: SearchScope = .all
    /// 機材から探す（モック9）。**焦点距離で分ける**——レンズ名では
    /// ズーム1本が広角も望遠も含んでしまう
    @Published private(set) var gear: [GearGroups.Section] = []
    /// 色から探す（モック9-5）
    @Published private(set) var colors: [ColorFamilies.Section] = []
    @Published private(set) var category: String?
    @Published private(set) var sort: GallerySort = .new
    /// 季節・時間帯で絞る（2026-10-03・戦略の計画6）。写真と撮影スポットの両方に効く（`ShootingTime`）
    @Published private(set) var timeFilter = ShootingTime.Filter()
    /// 撮影時刻の分かる写真がある時間帯（無い札は薄く出す）
    @Published private(set) var dayPartsWithPhotos = Set<ShootingTime.DayPart>()
    /// 「時間帯で探す」の札の写真（`ShootingTime.covers`）。**nil はまだ選んでいない**（札は骨組み）。
    /// 写真の一覧が替わったときだけ、主スレッドの外で選び直す（`refreshDayPartCovers`）
    @Published private(set) var dayPartCovers: [ShootingTime.DayPart: Photo]?
    /// 札の写真を選んでいる途中の仕事。一覧が続けて替わったら前の分は取り消す
    private var dayPartCoverTask: Task<Void, Never>?

    /// 画面に出す写真。**打っていないときはカテゴリ／タグの結果を出す**
    /// ——空の画面にしない（探しに来た人を手ぶらで帰さない）
    ///
    /// 2026-10-28 判断: **絞り方の材料が同じ間は1回だけ作る**（`ShownKey`）。画面は1回の描き直しで
    /// 件数・空かどうか・格子のために5〜6回読むので、そのたびに全写真を絞って並べ替えていた
    /// （1打鍵ごとに5〜6回）。材料（語・並び・種類・カテゴリ・季節と時間帯・一覧）が1つでも
    /// 変われば作り直す
    var shown: [Photo] {
        let key = ShownKey(query: query, sort: sort, scope: scope, category: category,
                           timeFilter: timeFilter, photosVersion: photosVersion)
        if let cached = shownCache, cached.key == key { return cached.photos }
        // 打っていないときは全部（タグ／撮影地はその欄を持つ写真）、
        // 打っているときは種類ごとの欄に当てる（`SearchScope`）
        let photos = sort.apply(filtered(query: query))
        shownCache = (key, photos)
        shownBuilds += 1
        return photos
    }

    /// `shown` を作る材料。**`filtered(query:)` と `sort` が読むものを全部入れる**
    /// （足し忘れると、材料が変わっても古い結果を出す）
    private struct ShownKey: Equatable {
        let query: String
        let sort: GallerySort
        let scope: SearchScope
        let category: String?
        let timeFilter: ShootingTime.Filter
        /// 一覧（`allPhotos`）と探すための字（`searchTexts`）の版
        let photosVersion: Int
    }

    /// 最後に作った `shown` と、その材料。`@Published` にしない（読むだけで描き直させない）
    private var shownCache: (key: ShownKey, photos: [Photo])?
    /// `shown` を作り直した回数（試験で「1回だけ作る」を確かめる口）
    private(set) var shownBuilds = 0
    /// `allPhotos`・`searchTexts` が替わるたびに上げる（`ShownKey.photosVersion`）
    private var photosVersion = 0

    /// タグのチップと、**押したときに出る枚数**（0 もそのまま持つ。出すかどうかは画面）。
    ///
    /// 並びと候補は `tagCounts`（タグを持つ写真の数）で決め、数は押した後の
    /// 結果（`shown` と同じ絞り方）で出す。「すべて」「写真」はタグの語を題・
    /// 撮影地にも当てる（`SearchScope`）ので、タグの数を出すと「山 1」を押して
    /// 富士山・山中湖の写真まで出て数が合わなかった。
    /// **打鍵ごとには数え直さない**——一覧・種類・カテゴリが変わったときだけ
    /// （`refreshTagChips`）。描くたびに数えると、12語×全写真の文字の畳み込みが走る
    @Published private(set) var tagChips: [(tag: String, count: Int)] = []

    private func refreshTagChips() {
        tagChips = tagCounts.map { (tag: $0.tag, count: filtered(query: $0.tag).count) }
    }

    /// 写真 id → 探すための畳んだ字（題・説明・撮影地・カテゴリ・タグ）。一覧が変わったときだけ作る
    /// ——`shown` は描くたびに何度も読まれるので、そのたびに全写真の説明を畳み直さない（2026-10-07）
    private var searchTexts: [String: String] = [:] {
        didSet { photosVersion &+= 1 }
    }

    /// `shown` の絞り方（並べ替えの前まで）
    private func filtered(query: String, filter: ShootingTime.Filter? = nil) -> [Photo] {
        // 季節・時間帯はカテゴリと同じく、語と種類で絞った上にかける（「秋の京都」）
        let base = ShootingTime.photos(scope.photos(allPhotos, query: query, texts: searchTexts), filter: filter ?? timeFilter)
        guard let category else { return base }
        let key = CategoryChoices.key(category)
        return base.filter { CategoryChoices.key($0.category ?? "") == key }
    }

    /// いま打っている文字（`shown` の出し分けに使う）。
    /// **変わったら描き直す**——写真の絞り込みはここから導く
    @Published private var query = ""

    /// 発見の段（`SearchDiscovery.order` の並び）。中身の無い段は出さない。
    /// - Parameter hasQuiz: 今日の一問が取れた（取れた日だけ段を置く・2026-11-12）
    /// - Parameter hasRecentSpots: 最近見た観光スポットがある（初めての人には出さない・札 #797）
    /// - Parameter hasSights: 「季節で探す」の札が1つ以上ある（0件の札は出さない）
    /// - Parameter hasDayParts: 当たるものがある時間帯が1つ以上ある（「時間帯で探す」・0件の札は出さない）
    func discovery(hasQuiz: Bool = false, hasRecentSpots: Bool = false, hasSights: Bool = false,
                   hasDayParts: Bool = false) -> [SearchDiscovery.Section] {
        var present = Set<SearchDiscovery.Section>()
        if hasQuiz { present.insert(.quiz) }
        if hasRecentSpots { present.insert(.recentSpots) }
        if hasSights { present.insert(.sights) }
        if hasDayParts { present.insert(.dayParts) }
        if !popularSpots.isEmpty { present.insert(.spots) }
        // 場所から探すの段はいつも置く（札はアプリに持つ写真・件数の読み込み中は札が骨格を出す・札 #797）
        present.insert(.places)
        if featured != nil { present.insert(.featured) }
        if !colors.isEmpty { present.insert(.colors) }
        if !seasonal.isEmpty { present.insert(.seasonal) }
        if !gear.isEmpty { present.insert(.gear) }
        // 構図のガイドはアプリの中の作例なので、いつも置く（頁29 案4）
        present.insert(.composition)
        return SearchDiscovery.sections(present: present)
    }

    /// 「いまの季節の写真」の先の小さい字（どのタグで集めたかを隠さない。英語表示では英語）
    var seasonalNote: String {
        DiscoverySections.seasonalNote()
    }

    func select(scope: SearchScope) {
        self.scope = scope
        refreshTagChips()
    }

    func select(category: String?) {
        // 押し直したら外す
        if let category, let current = self.category,
           CategoryChoices.isChosen(current: current, choice: category) {
            self.category = nil
        } else {
            self.category = category
        }
        refreshTagChips()
    }

    func select(sort: GallerySort) { self.sort = sort }

    /// 季節を選ぶ。**押し直したら外す**（カテゴリと同じ）
    func select(season: ShootingTime.Season?) {
        timeFilter.season = (season == timeFilter.season) ? nil : season
        refreshTagChips()
    }

    /// 時間帯を選ぶ。押し直したら外す
    func select(dayPart: ShootingTime.DayPart?) {
        timeFilter.dayPart = (dayPart == timeFilter.dayPart) ? nil : dayPart
        refreshTagChips()
    }

    /// 文で探したときの読み取りを、季節・時間帯のチップに入れる（札 #623・`SearchSentence.filter(applying:to:)`）。
    /// 押し直しで外す `select` と違い、**読めた軸を選んだ状態にする**（もう選んでいても外さない）
    func apply(reading: SearchSentence.Reading) {
        let next = SearchSentence.filter(applying: reading, to: timeFilter)
        guard next != timeFilter else { return }
        timeFilter = next
        refreshTagChips()
    }

    /// 語と季節・時間帯を替えたら何枚になるか（文で探して0件のときの外し方を選ぶ・`SearchSentence.relaxation`）。
    /// 種類とカテゴリは今のまま
    func count(query: String, filter: ShootingTime.Filter) -> Int {
        filtered(query: query, filter: filter).count
    }

    /// 季節・時間帯をそのまま置く（0件で1つ外す・戻す。`SearchSentence.removing` / `restoring`）
    func set(timeFilter next: ShootingTime.Filter) {
        guard next != timeFilter else { return }
        timeFilter = next
        refreshTagChips()
    }

    /// 季節・時間帯をまとめて外す。**画面にボタンは置いていない**（札を押し直せば1つずつ外れる）。
    /// 試験と、これから置く「すべて外す」のための口
    func clearTimeFilter() {
        timeFilter = ShootingTime.Filter()
        refreshTagChips()
    }

    /// 読み込んだ写真そのもの。**スポットの画面に渡す**
    /// ——`shown` は絞り込んだあとなので、突き合わせ（近くの地点など）に
    /// 使うと、絞った瞬間に「近く」が消える
    var everything: [Photo] { allPhotos }

    private var allPhotos: [Photo] = [] {
        didSet { photosVersion &+= 1 }
    }
    /// 打つたびに投げない。**最後の打鍵から少し待つ**
    private var searchTask: Task<Void, Never>?
    /// 何回目の検索か。**返事を反映してよいのは、いちばん新しい回だけ**
    /// ——取り消した回の返事が後から届いても捨てる
    private var searchGeneration = 0

    /// どの読み出し口の回で読んだか（`PublicGalleryService.restrictedEpoch`）
    /// 最後に知らされた読み出し口の回（`restrictedChanges`）
    private var loadedEpoch: Int?
    /// **手元の一覧を作った回**（サービスが返す）。画面が知らされた回ではなく、
    /// 一覧の中身が誰の読み出し口で読まれたかで「前の人の一覧か」を見分ける。
    /// 知らせより先に読み直しが終わると、画面の回は nil のままでも、中身は
    /// 前の人（切り替え前）の限定公開を含みうる
    private var listEpoch: Int?

    func loadPhotos(environment: AppEnvironment, epoch: Int) async {
        // **2つを分けて見る。**
        // - 人が替わった（知らされた回が進んだ）→ 画面の選択を片づける
        // - 一覧が古い（一覧を作った回が今の回より前）→ 一覧を捨てて読み直す
        // 新しい人の一覧が知らせより先に届くことがある（ブロックの差し替えで
        // 読み直しが先に走る）。一覧の古さだけで決めると、そのとき選択が残った
        // まだ知らされていない（最初の知らせ）ときは、手元の一覧の回と比べる
        // ——知らせより先に読み直しが一覧を埋め、その一覧でカテゴリを選んだ後に
        // 人が替わると、最初の知らせで選択が外れなかった
        let switched = (loadedEpoch ?? listEpoch).map { $0 < epoch } ?? false
        let stale = listEpoch.map { $0 < epoch } ?? false
        // 回は戻さない（2回続けて替わった後に古い知らせが届いても、古い一覧を通さない）
        loadedEpoch = max(loadedEpoch ?? epoch, epoch)
        if switched {
            // 選んでいたカテゴリを外す（次の人の一覧に無いと、0件で選択中の札も見えない）
            category = nil
        }
        guard allPhotos.isEmpty || stale else {
            if switched { rebuildDerived() }
            return
        }
        // 🔴 **一覧が古ければ、読み直しに失敗しても前の一覧を残さない**
        // （前の人の限定公開の写真が入っている）
        if stale {
            allPhotos = []
            listEpoch = nil
            // 読み直しが返るまでは「読み込み中」（前の結果で「見つかりません」を出さない）
            hasLoaded = false
            rebuildDerived()
        }
        await reloadPhotos(environment: environment)
    }

    /// 手元の公開一覧を「見せない」の写しで絞り直す（通信なし）。
    /// **戻った瞬間のフラッシュを止める**（`SearchView.onAppear`）。何度掛けても同じ
    func applyHidden(_ hidden: ModerationSnapshot) {
        allPhotos = hidden.visible(allPhotos)
        rebuildDerived()
    }

    /// 控えがあっても読み直す。**ブロック／通報のあとに使う**
    /// ——`loadPhotos` は一度読んだら二度と読まないので、そのままだと
    /// ブロックした相手の写真が検索結果に残り続ける。
    /// - Parameter hidden: いまの「見せない」。取れなかった回に手元の一覧を絞る
    ///   （公開一覧の絞り込みは返す値にしか掛からない——ブロックの直後に
    ///   読み直しが落ちると、ブロックした人の写真が手元に残っていた）
    func reloadPhotos(environment: AppEnvironment, force: Bool = false,
                      hidden: ModerationSnapshot? = nil) async {
        let startedAt = loadedEpoch
        do {
            let fetched = try await environment.gallery.fetchPhotosTagged(force: force)
            // **知らされた回より古い一覧は書かない**（人の切り替えの前に読んだもの）。
            // 新しい回の一覧は、知らせより先に届いても書く（中身は今の人のもの）
            // 一覧の回とも比べる（知らせより先に新しい一覧が入った後、古い取得が
            // 遅れて返っても上書きしない）
            let newest = max(loadedEpoch ?? .min, listEpoch ?? .min)
            if fetched.epoch < newest { return }
            allPhotos = fetched.photos
            listEpoch = fetched.epoch
            loadFailed = false
        } catch {
            // 失敗の知らせは、始めてから回が替わっていなければ出す
            // （替わっていれば、今の回の読み込みが状態を決める）
            guard startedAt == loadedEpoch else { return }
            // 取れなかった回は手元のぶんを残す（引き下げの失敗で一覧を消さない）
            if let hidden { allPhotos = hidden.visible(allPhotos) }
            loadFailed = true
        }
        hasLoaded = true
        rebuildDerived()
    }

    /// 一覧から作る段（チップ・発見の段・カテゴリ）を作り直す。
    /// **人が替わって一覧を空にしたときも呼ぶ**——呼ばないと、読み直しが返るまで
    /// 前の人の一覧（限定公開を含む）から作ったチップ・季節の写真・機材が残っていた
    private func rebuildDerived() {
        // 先に作る（下の `refreshTagChips` も `filtered` を通る）
        searchTexts = PhotoQuery.searchTexts(allPhotos)
        popularTags = PhotoQuery.topTags(in: allPhotos)
        tagCounts = PhotoQuery.tagCounts(in: allPhotos)
        refreshTagChips()
        popularSpots = DiscoverySections.popularSpots(in: allPhotos)
        seasonalAll = DiscoverySections.seasonal(in: allPhotos, limit: .max)
        seasonal = Array(seasonalAll.prefix(SearchDiscovery.seasonalPreview))
        featured = SearchDiscovery.featured(in: allPhotos)
        // **機材・色は枚数で切らない**（既定は12）。行の「N枚」と押した先の一覧は
        // 段の写真そのものなので、12で切ると13枚目から先が数えられず出てこなかった。
        // 行に描くのは先頭の1枚だけ。押した先の格子（`PhotoGrid`）は `LazyVStack` で
        // 見える段だけを作る（2026-10-28）
        gear = GearGroups.sections(in: allPhotos, limit: .max)
        categoryCovers = CategoryCovers.items(in: allPhotos)
        colors = ColorFamilies.sections(in: allPhotos, limit: .max)
        categories = CategoryChoices.present(in: allPhotos)
        dayPartsWithPhotos = ShootingTime.dayParts(photos: allPhotos, spots: [])
        refreshDayPartCovers()
    }

    /// 時間帯の札の写真を選び直す（全部の写真をなめるので主スレッドの外・`OffMain.run`）。
    /// 選び終わるまでは前の札を残す（戻るたびに骨組みへ瞬かない）。ただし**一覧から消えた写真**
    /// （ブロック、通報、人の切り替え）は、待たずにすぐ外す
    private func refreshDayPartCovers() {
        let photos = allPhotos
        let version = photosVersion
        if let current = dayPartCovers {
            let left = current.filter { cover in photos.contains { $0.id == cover.value.id } }
            if left.count != current.count { dayPartCovers = left }
        }
        dayPartCoverTask?.cancel()
        dayPartCoverTask = Task { [weak self] in
            let covers = await OffMain.run { ShootingTime.covers(photos: photos) }
            guard !Task.isCancelled, let self, self.photosVersion == version else { return }
            self.dayPartCovers = covers
        }
    }

    func search(_ query: String, environment: AppEnvironment) async {
        startSearch(query, environment: environment)
    }

    /// 人の検索を始める（待たずに返す）。打った字を受けたその場で呼ぶ（2026-12-13 軽量化・札 #899）。
    /// 欄の字・送った字・人の一覧を同じ回で替えるので、1字打つたびの画面の組み直しが1回で済む
    func startSearch(_ query: String, environment: AppEnvironment) {
        let service = environment.search
        startSearch(query) { try await service.search(query: $0) }
    }

    /// 人の一覧を最後に探し始めた語（同じ語で2回始めないための目印）
    var lastSearchedQuery: String { query }

    /// サーバーが探す語か（`userSearch.ts` の `normalizeQuery` と `isSearchableQuery` と同じ）
    nonisolated static func isSearchablePeopleQuery(_ raw: String) -> Bool {
        var q = Substring(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        while q.first == "@" { q = q.dropFirst() }
        let normalized = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return false }
        if normalized.unicodeScalars.contains(where: { !$0.isASCII }) { return true }
        return normalized.utf16.count >= 2
    }

    /// 人の検索の本体。**引き先を差し替えられる**（テストで返事の順を操るため）。
    ///
    /// - 待ちの間（打鍵のあとの 300ms）も**探している扱い**にする。
    ///   そうしないと、その間だけ「見つかりませんでした」がちらつく
    /// - 返事を反映するのは**いちばん新しい回だけ**。取り消した回の返事が
    ///   後から届いて人の一覧を上書きしたり、新しい回の途中で
    ///   「探しています…」を消したりしない
    /// - 空にしたら人の一覧も空にする（前の語の人を残さない）
    func search(_ query: String,
                debounce: Duration = .milliseconds(300),
                fetchUsers: @escaping @MainActor (String) async throws -> [UserProfile]) async {
        startSearch(query, debounce: debounce, fetchUsers: fetchUsers)
    }

    /// `search(_:debounce:fetchUsers:)` の本体。待つ所は中の `searchTask` だけなので、呼んだその場で終わる
    func startSearch(_ query: String,
                     debounce: Duration = .milliseconds(300),
                     fetchUsers: @escaping @MainActor (String) async throws -> [UserProfile]) {
        searchTask?.cancel()
        searchGeneration += 1
        let generation = searchGeneration
        self.query = query
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // **サーバーが探さない語は送らない。** `userSearch.ts` は先頭の `@` を落とし、英数字だけ
        // なら2字から探す（満たさないと探さずに空を返す）。空の答えを「見つかりませんでした」
        // と出すと、居る人を居ないと言う（Web は `isSearchableQuery` を満たすまで言わない）
        let searchable = Self.isSearchablePeopleQuery(trimmed)
        peopleQueryTooShort = !trimmed.isEmpty && !searchable
        guard searchable else {
            users = []
            usersQuery = nil
            isSearching = false
            usersFailed = false
            return
        }
        // 写真は手元の一覧から即座に絞る（往復しない・`shown` が `query` から導く）

        // 2026-11-22 判断（札 #695）: 別の語に打ち替えたら、返事を待つ間も前の語の人を出さない（「探しています…」を出す）。
        // 前は返事が着くまで前の語の人が「人」の段に残り、押すと関係ない人のページが開いた。
        // 同じ語での読み直し（通報・ブロックの後）は今の一覧を残す
        if usersQuery != trimmed {
            users = []
            usersQuery = nil
        }
        isSearching = true
        searchTask = Task {
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled, generation == self.searchGeneration else { return }
            // **失敗を0人にしない。** 圏外で「見つかりませんでした」と出すと、
            // 居る人を「居ない」と言うことになる
            let found: [UserProfile]?
            do {
                found = try await fetchUsers(trimmed)
            } catch {
                found = nil
            }
            guard !Task.isCancelled, generation == self.searchGeneration else { return }
            if let found {
                users = found
                usersQuery = trimmed
            } else if usersQuery != trimmed {
                // 別の語の人を残さない
                users = []
                usersQuery = nil
            }
            usersFailed = found == nil
            isSearching = false
        }
    }

}
