import SwiftUI

/// 旅のトランク（モック Main.dc.html・2026-10-17 owner 承認）。入口は ≡ のメニューの「旅の楽しみ」（2026-12-11 札 #875 の3 にマイページの荷札から移した）。
///
/// **2026-12-12 判断（案1「集める棚と飾る棚」・owner が選んだ。デザインの板の頁19）**: 前（札 #711）は状態で替わる
/// 大きいボタン1つと、状態で並びが入れ替わる4つのカード、その下に手持ち・型・受け取りの行で、押せる所が10か所、
/// 強さがみな同じだった（owner「どこに何があるかわからん、ただおいただけ」）。上から:
/// 眉ラベル（MY TRUNK 型の名前）→ トランク（押すと回す・右下に「回して見る」）→ 数の行1行（「10枚のラベル ›」で一覧）→
/// **「集める」の棚**（カプセル・部品箱・手荷物タグ）→ **「飾る」の棚**（ラベルを貼る・ふたを開ける・トランクの型）。
/// 6つの置き場は状態で変えない。やることがあるカードにだけ真鍮の数と縁（`TrunkHome.badge`）。
/// 「手持ちのラベル」の行は「ラベルを貼る」に1つにした（貼る画面の「一覧と設定」から開く）。受け取りのスイッチは
/// 手持ちのラベルの画面へ移した。まだ何も届いていない人には、数の行の代わりに「写真を投稿」を出す
struct TrunkView: View {
    /// 名札に刻む名前（寝台列車・飛行艇の型）
    var ownerName: String?

    /// 文字の大きさの設定（アクセシビリティの大きさでは数え札・カードの字を折り返す・2026-10-21）
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var connectivity: Connectivity
    @ToastSender private var toasts
    @EnvironmentObject private var auth: AuthStore
    @StateObject private var model = TrunkViewModel()
    /// 投稿の画面を開くためだけに使う。**見張らない**（2026-12-11・トランクを軽くする）: 見張ると、タブの切り替えや
    /// 知らせの数が変わるたびに、この画面とトランクの絵まで描き直していた
    private var tabRouter: TabRouter { TabRouter.shared }
    @State private var showSpin = false
    @State private var showPaywall = false
    @State private var showStick = false
    /// カードから開く画面
    @State private var route: TrunkHomeTile?
    /// 前に読んだトランクの帯の「もう一度」を押して、読み直している間
    @State private var reloading = false
    /// 初めて開いたときの揺れ（トランクを左右に少し回す角度）と「回して見る」の光
    @State private var wiggle = 0.0
    @State private var chipGlow = false
    /// かけらを硬貨に替えた知らせ（2026-11-29 判断（札 #763）・替えた時刻ごとに1回だけ）
    @State private var converted: TrunkFragmentsConverted?

    var body: some View {
        content
            .viewTypeBoundary()
            .webScreen()
            .navigationTitle(L("旅のトランク", "Travel trunk"))
            .navigationBarTitleDisplayMode(.inline)
            .task {
                model.bind(environment.trunk, userId: auth.userId)
                await model.load(offline: connectivity.isOffline, saved: savedState)
                noteAging()
                await playIntroIfNeeded()
                showConvertedIfNeeded()
            }
            .refreshable { await model.load(offline: connectivity.isOffline, saved: savedState) }
            // 投稿して戻ったら、届いたラベルを出す
            .tabRouterHooks { tabRouter in
                Color.clear.onChange(of: tabRouter.postSheetsClosed) { _, _ in
                    Task { await model.load(offline: connectivity.isOffline, saved: savedState) }
                }
            }
            // 測る起動（`-JPPreviewTrunkDiag rastercost`・Debug のみ）のときだけ: 回す箱の絵を塗る時間の内訳（2026-11-11・測るだけ）
            .task(id: model.state != nil) {
                guard let state = model.state else { return }
                if PreviewSession.trunkDiag.contains("boldcheck") {
                    TrunkBoldProbe.run(model: state.effectiveModel, posts: state.posts ?? 0, stuck: state.stuck, ownerName: ownerName,
                                       parts: state.equipped, wrinkles: TrunkWrinkles(userId: auth.userId).strengths,
                                       tagPicks: state.tagPicks)
                }
                guard PreviewSession.trunkDiag.contains("rastercost") else { return }
                try? await Task.sleep(for: .seconds(1))
                await TrunkRasterProbe.run(model: state.effectiveModel, posts: state.posts ?? 0, stuck: state.stuck, ownerName: ownerName,
                                           parts: state.equipped, wrinkles: TrunkWrinkles(userId: auth.userId).strengths,
                                           tagPicks: state.tagPicks)
            }
            // 2026-11-11 判断: 回す画面の絵はトランクの画面では先に作らない。先に作ると開くのは速いが、塗るときの作業用の
            // メモリが戻らず、トランクの画面にいる間が +80MB・閉じた後も +30MB だった（run 1014 / 1019・owner の「重い」と逆向き）。
            // 回す画面を開いたときに描き、2 回目は使い回す（`TrunkTextures.kept`）。画面から戻ったら手放す
            // （回す画面などを上に出している間は持っておく）
            .onDisappear {
                if !showSpin, !showStick, !showPaywall { TrunkTextures.forget() }
            }
            .fullScreenCover(isPresented: $showSpin) {
                if let state = model.state {
                    TrunkSpinViewer(model: state.effectiveModel, posts: state.posts ?? 0, stuck: state.stuck,
                                    ownerName: ownerName, parts: state.equipped,
                                    wrinkles: TrunkWrinkles(userId: auth.userId).strengths, tagPicks: state.tagPicks)
                }
            }
            .fullScreenCover(isPresented: $showPaywall, onDismiss: {
                // 買えたかもしれない: Pro かどうか・上限・回数を読み直す
                Task { await model.refreshAfterPaywall(offline: connectivity.isOffline) }
            }) { PaywallView(origin: .trunk) }
            // 子の画面を閉じたら、そこでの失敗の一行は持ち帰らない（2026-12-12）
            .fullScreenCover(isPresented: $showStick, onDismiss: { model.actionError = nil }) {
                TrunkStickView(model: model, ownerName: ownerName)
            }
            // 「カプセルを回す」はこの全画面の中で機械へ進む（はじめての硬貨と同じ画面・`TrunkWelcomeView`）。
            // 閉じたら硬貨と部品を読み直す（中で回していれば数が変わっている）
            .fullScreenCover(item: $converted, onDismiss: {
                Task { await model.load(offline: connectivity.isOffline, saved: savedState) }
            }) { c in
                TrunkWelcomeView(grant: TrunkWelcome.Grant(added: c.coins, coins: model.state?.coins ?? c.coins),
                                 copy: .fragmentsConverted(c)) {
                    TrunkFragmentsNotice.noteShown(c, userId: auth.userId)
                }
            }
            .navigationDestination(item: $route) { tile in destination(tile) }
            .onChange(of: route) { _, now in if now == nil { model.actionError = nil } }
            // 電波が戻ったら読み直す（圏外で前に読んだトランク・「電波がありません」を出している間だけ。
            // 2026-11-23 確かめ役の指摘: 「もう一度」を押すまで薄いままだった。見張りは他の画面と同じ `Connectivity`）
            .onChange(of: connectivity.isOffline) { _, offline in
                guard TrunkHome.reloadsWhenBack(offline: offline, showingSaved: model.showingSaved,
                                                phaseOffline: model.phase == .offline) else { return }
                Task { await model.load(offline: connectivity.isOffline, saved: savedState) }
            }
            // タグに載せていたラベルをはがして、その枠がおまかせに戻った（一度だけ知らせる・2026-11-08）
            .onChange(of: model.tagPickReset) { _, reset in
                guard reset else { return }
                model.tagPickReset = false
                toasts.show(TrunkTagText.pickResetNotice, kind: .info)
            }
            // 知らせは `RootView` の全体の知らせで出る（押して進む画面なので重ねない・2026-10-17 の読み直し）
    }

    /// かけらを硬貨に替えた知らせを出すか見る（読めたトランクに替えた印があり、この人でまだ出していない）
    private func showConvertedIfNeeded() {
        guard let c = model.state?.fragmentsConverted,
              TrunkFragmentsNotice.shouldShow(c, userId: auth.userId) else { return }
        converted = c
    }

    /// 前に読んだその人のトランク（入口の数のために `TrunkEntryStore` がこの起動の間だけメモリに持つ写し・端末には書かない）。
    /// 圏外で読めないときだけ使う（2026-11-23 判断・札 #711: 写しがあるかをコードで確かめた——ディスクの控えは無く、
    /// メモリの写しはメニューの入口・見出しの ≡ が一度読んだ起動の間だけある）
    private var savedState: TrunkState? {
        auth.userId.flatMap { TrunkEntryStore.shared.state(for: $0) }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            loadingSkeleton
        case .failed(let message):
            ErrorBanner(title: L("トランクを開けませんでした", "Couldn\u{2019}t open your trunk"), message: message,
                        retry: { Task { await model.load(offline: connectivity.isOffline, saved: savedState) } })
                .frame(maxHeight: .infinity)
                // 子の目印（押せるもの）を消さないよう、入れ物の要素にしてから名前を付ける（2026-10-17・run 464）
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("trunk.failed")
        case .offline:
            // 前に読んだトランクが手元に無い（この起動でまだ一度も読めていない）ときだけ。あれば `loaded` で薄く出す
            ErrorBanner(title: JPStateBand.offlineTitle,
                        message: L("電波の届く所で開くと、トランクを読み込みます。",
                                   "Open this again where you have a signal to load your trunk."),
                        retry: { Task { await model.load(offline: connectivity.isOffline, saved: savedState) } })
                .frame(maxHeight: .infinity)
                // 子の目印（押せるもの）を消さないよう、入れ物の要素にしてから名前を付ける（2026-10-17・run 464）
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("trunk.offline")
        case .loaded:
            if let state = model.state { loaded(state).viewTypeBoundary() }
        }
    }

    /// 読み込み中（形は同じで灰。眉ラベル・薄いトランク・数の行・2つの棚の3枚ずつのカード）
    private var loadingSkeleton: some View {
        ScrollView {
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 4).fill(WebTheme.surface4)
                    .frame(width: 120, height: 12)
                    .padding(.top, 6)
                // 読めた後の `trunkStage` と同じ大きさと余白（前は 300 幅で、読めると棚が 85pt ほど下へ跳ねた・2026-12-12）
                TrunkFigureFit(model: .leather, posts: 0, maxWidth: 360)
                    .opacity(0.22)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .frame(maxWidth: 378)
                    .padding(.top, 18)
                // 足元の光の分
                Color.clear.frame(height: 14)
                // 数の行（`summary`）と同じ 44 の高さ
                RoundedRectangle(cornerRadius: 6).fill(WebTheme.surface4)
                    .frame(width: 240, height: 16)
                    .frame(minHeight: WebTheme.minTapTarget)
                    .padding(.top, 8)
                ForEach(0..<2, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 10) {
                        RoundedRectangle(cornerRadius: 4).fill(WebTheme.surface4)
                            .frame(width: 56, height: 16)
                        HStack(spacing: Self.tileSpacing) {
                            ForEach(0..<3, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: Self.tileRadius).fill(WebTheme.surface4)
                                    .frame(height: Self.tileHeight)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 22)
                }
            }
            // 読み上げは「読み込み中」1つ（骨格の一つずつを読ませない）
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("読み込み中", "Loading"))
        }
        // 子の目印（押せるもの）を消さないよう、入れ物の要素にしてから名前を付ける（2026-10-17・run 464）
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trunk.loading")
    }

    private func loaded(_ state: TrunkState) -> some View {
        let saved = model.showingSaved
        return ScrollView {
            VStack(spacing: 0) {
                if saved {
                    offlineSavedBanner.viewTypeBoundary()
                        .padding(.horizontal, 20)
                        .padding(.bottom, 10)
                }
                if let error = model.actionError {
                    Text(error)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.danger)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 8)
                }
                Text(eyebrow: TrunkText.eyebrow(state.effectiveModel))
                    .font(JPFont.eyebrow)
                    .foregroundStyle(WebTheme.accent)
                    .lineLimit(1)
                    .padding(.top, 4)
                trunkStage(state).viewTypeBoundary()
                    .opacity(saved ? 0.55 : 1)
                if model.isEmpty {
                    firstStep(disabled: saved).viewTypeBoundary()
                } else {
                    summary(state).viewTypeBoundary()
                }
                // 棚の間（模型: 数の行から 12、棚と棚の間 16。初めての一歩のあとは主ボタンから少し離す）
                ForEach(TrunkHomeShelf.allCases, id: \.self) { shelf in
                    self.shelf(shelf, state: state, disabled: saved).viewTypeBoundary()
                        .padding(.top, shelf == TrunkHomeShelf.allCases.first ? (model.isEmpty ? 24 : 12) : 16)
                }
                Color.clear.frame(height: 32)
            }
        }
        // 子の目印（押せるもの）を消さないよう、入れ物の要素にしてから名前を付ける（2026-10-17・run 464）
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trunk.screen")
    }

    /// 圏外で前に読んだトランクを出しているときの上のお知らせ（板 OfflineTrip の帯の形に「もう一度」を足す）
    private var offlineSavedBanner: some View {
        HStack(alignment: .center, spacing: JPSpace.s) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(WebTheme.accent)
                .accessibilityHidden(true)
            Text(TrunkHome.offlineSavedNote)
                .font(JPFont.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                guard !reloading else { return }
                reloading = true
                Task {
                    await model.load(offline: connectivity.isOffline, saved: savedState)
                    reloading = false
                    if model.showingSaved { toasts.show(TrunkHome.stillOffline, kind: .info) }
                }
            } label: {
                Text(TrunkHome.offlineRetry)
                    .jpCapsuleFace(font: JPFont.footnote, text: WebTheme.foreground, fill: Color.clear, border: WebTheme.line,
                                   fullWidth: false, minHeight: PillChip.height, textInset: 12)
                    .padding(.vertical, PillChip.tapSlack)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // 読み直している間は押せない（続けて押すと、読み直しと「まだ電波がありません」が重なっていた）
            .disabled(reloading)
            .opacity(reloading ? 0.4 : 1)
            .accessibilityIdentifier("trunk.offlineSaved.retry")
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 2)
        .background(WebTheme.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trunk.offlineSaved")
    }

    /// トランク（モック: 378×318 の押せる枠・少し傾けて置く・足元に真鍮の淡い光）と、右下の「回して見る」。
    /// 「押すと手に取って回せます」の文はやめ、押せることをボタンの形で見せる（2026-11-23・札 #711）
    private func trunkStage(_ state: TrunkState) -> some View {
        VStack(spacing: 0) {
            Button { showSpin = true } label: {
                // モック: 360×300 を 1.05 倍・少し傾けて（rotateX 5°・rotateY -7°・rotate -1°）378×318 の枠に。
                // 幅の狭い画面では枠ごと縮める（左右に 6 ずつ）。初めて開いたときだけ rotateY を少し揺らす（`wiggle`）
                TrunkFigureFit(model: state.effectiveModel, posts: state.posts ?? 0, stuck: state.stuck,
                               ownerName: ownerName, parts: state.equipped,
                               wrinkles: TrunkWrinkles(userId: auth.userId).strengths, maxWidth: 360,
                               tagPicks: state.tagPicks)
                    .scaleEffect(1.05)
                    .rotation3DEffect(.degrees(5), axis: (x: 1, y: 0, z: 0), perspective: 0.36)
                    .rotation3DEffect(.degrees(-7 + wiggle), axis: (x: 0, y: 1, z: 0), perspective: 0.36)
                    .rotationEffect(.degrees(-1))
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .frame(maxWidth: 378)
                    // 押せる範囲は枠いっぱい（絵の透けた所・縁の余白でも開く。絵の層の押し分けに頼らない）
                    .contentShape(Rectangle())
            }
            .buttonStyle(TrunkPressStyle())
            .accessibilityLabel(L("トランクを手に取って回す", "Pick up and turn your trunk"))
            .accessibilityIdentifier("trunk.spin")
            .padding(.top, 18)
            .overlay(alignment: .bottomTrailing) { spinChip.padding(.trailing, 22) }
            EllipticalGradient(colors: [WebTheme.accent.opacity(0.16), Color.clear])
                .frame(width: 320, height: 18)
                .padding(.top, -4)
                .accessibilityHidden(true)
            // 背面にもラベルがあるときだけ、ひとこと添える（正面の絵からは見えないため・2026-12-11 板の頁17）
            let back = state.supportsSides ? TrunkPlacement.layout(state.stuck, stage: 0, side: .back).count : 0
            if back > 0 {
                Text(TrunkText.backLabelsNote(back))
                    .font(JPFont.footnote)
                    .foregroundStyle(TrunkStyle.muted)
                    .padding(.top, 2)
                    .accessibilityIdentifier("trunk.backNote")
            }
        }
    }

    /// 「回して見る」（見た目 32・当たり 46。黒の半透明の丸に白の字。初めて開いたときだけ真鍮の光が3回）。
    /// 当たりは 44 ちょうどにしない（置く位置の端数で 44 を割る・`TrunkHome.spinChipTapInset`）
    private var spinChip: some View {
        Button { showSpin = true } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 13, weight: .medium))
                    .accessibilityHidden(true)
                Text(TrunkHome.spinTitle)
                    .font(JPFont.caption)
            }
            // 丸いボタンの面（`jpCapsuleFace`）を通す。地はトランクの絵に重なるので黒の半透明
            .jpCapsuleFace(font: JPFont.caption, text: WebTheme.text, fill: WebTheme.card.opacity(0.82), border: WebTheme.line,
                           fullWidth: false, minHeight: CGFloat(TrunkHome.spinChipFace), textInset: 11)
            .shadow(color: WebTheme.accent.opacity(chipGlow ? 0.55 : 0), radius: chipGlow ? 8 : 0)
            .padding(.vertical, CGFloat(TrunkHome.spinChipTapInset))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(TrunkHome.spinLabel)
        .accessibilityIdentifier("trunk.spin.chip")
    }

    /// 初めて開いたときだけ（端末に1回・`TrunkHome.takeIntro`）、トランクを少し揺らして「回して見る」を光らせる。
    /// 見本の「初めて開いた」（`-JPPreviewTrunkHome first`）は毎回。動きを減らす設定では揺らさず、光だけ
    private func playIntroIfNeeded() async {
        guard model.phase == .loaded, !model.showingSaved else { return }
        let forced = PreviewSession.trunkHome == "first"
        guard forced || TrunkHome.takeIntro() else { return }
        try? await Task.sleep(for: .milliseconds(250))
        if !reduceMotion {
            withAnimation(.easeInOut(duration: 0.36)) { wiggle = -15 }
            try? await Task.sleep(for: .milliseconds(360))
            withAnimation(.easeInOut(duration: 0.42)) { wiggle = 9 }
            try? await Task.sleep(for: .milliseconds(420))
            withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { wiggle = 0 }
        }
        for _ in 0..<3 {
            withAnimation(.easeInOut(duration: 0.7)) { chipGlow = true }
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.easeInOut(duration: 0.7)) { chipGlow = false }
            try? await Task.sleep(for: .milliseconds(700))
        }
    }

    // MARK: 数の行・初めての一歩

    /// 数の行（模型: トランクの下の1行。数は 15 の白、言葉は 12 の灰）。「10枚のラベル ›」は真鍮で、押すと
    /// 貼ったラベルの一覧（前の数え札の「貼ったラベル ›」と同じ1回）。大きい字の設定では縦に積む
    private func summary(_ state: TrunkState) -> some View {
        let s = TrunkText.stats(state)
        let stuck = NavigationLink {
            TrunkStuckLabelsView(labels: state.stuck)
        } label: {
            summaryItem(String(s.stuck), TrunkHome.stuckCaption(s.stuck), link: true)
                .viewTypeBoundary()
                .frame(minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("trunk.allLabels")
        // 0の国と地域、分からない年（「—年から」）は並べない（2026-12-12 判断）
        let countries = TrunkHome.summaryShowsCountries(s)
            ? summaryItem(String(s.countries), TrunkHome.countriesCaption(s.countries)) : nil
        let since = s.sinceYear.map { summaryItem(String($0), TrunkHome.sinceCaption) }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) { stuck; countries; since }
            VStack(spacing: 4) { stuck; countries; since }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private func summaryItem(_ value: String, _ caption: String, link: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value)
                .font(JPFont.number(15, weight: .semibold, relativeTo: .subheadline))
                .foregroundStyle(WebTheme.text)
            Text(caption)
                .font(JPFont.caption)
                .foregroundStyle(link ? WebTheme.accent : TrunkStyle.muted)
            if link {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(WebTheme.accent)
                    .accessibilityHidden(true)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    /// まだ何も届いていない人（数の行の代わり）: ひとことと「写真を投稿」（写真の無い画面の主ボタン: 真鍮の塗りに墨・50 の丸）
    private func firstStep(disabled: Bool) -> some View {
        VStack(spacing: 14) {
            Text(TrunkHome.firstNote)
                .font(.subheadline)
                .foregroundStyle(TrunkStyle.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button { tabRouter.openPost(.photo) } label: {
                Text(TrunkHome.postTitle)
                    .font(.callout.weight(.bold))
                    .foregroundStyle(WebTheme.accentText)
                    .frame(maxWidth: .infinity, minHeight: JPHeight.primaryButton)
                    .background(WebTheme.accentFill, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(TrunkPressStyle())
            .disabled(disabled)
            .opacity(disabled ? Self.dimmed : 1)
            .accessibilityIdentifier(TrunkHome.postIdentifier)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        // 子の目印（押せるもの）を消さないよう、入れ物の要素にしてから名前を付ける（2026-10-17・run 464）
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trunk.empty")
    }

    // MARK: 2つの棚

    /// カードの高さ・角・間（模型: 3列・高さ 112・角 16・間 8）
    private static let tileHeight: CGFloat = 112
    private static let tileRadius: CGFloat = 16
    private static let tileSpacing: CGFloat = 8
    /// 押せない間の薄さ（圏外で前のトランクを出している間。カードと「写真を投稿」で同じにする・2026-12-12 判断）
    static let dimmed: Double = 0.4

    /// 棚（明朝の見出しと、右へ消える真鍮の線。下に3枚のカード）。手荷物タグに対応していないサーバーでは
    /// 「集める」が2枚になり、2枚で横いっぱいを分ける（右に穴を空けない）
    private func shelf(_ shelf: TrunkHomeShelf, state: TrunkState, disabled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(TrunkHome.shelfTitle(shelf))
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.text)
                    .accessibilityAddTraits(.isHeader)
                LinearGradient(colors: [WebTheme.accent.opacity(0.5), WebTheme.accent.opacity(0)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(height: 1)
                    .accessibilityHidden(true)
            }
            HStack(alignment: .top, spacing: Self.tileSpacing) {
                ForEach(TrunkHome.tiles(shelf, showsTags: state.supportsTagPicks), id: \.self) { tile in
                    // 押した手ざわりは札ごと少し沈む形（四角い地の色は丸い札の外にはみ出すので使わない・2026-12-12 判断）
                    Button { open(tile) } label: { tileFace(tile, state: state).viewTypeBoundary() }
                        .buttonStyle(TrunkPressStyle())
                        .disabled(disabled)
                        .opacity(disabled ? Self.dimmed : 1)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(TrunkHome.tileTitle(tile))
                        .accessibilityValue(TrunkHome.tileSpokenValue(tile, state: state))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier(TrunkHome.identifier(tile))
                }
            }
        }
        .padding(.horizontal, 20)
    }

    /// カード（模型: 札の地・角 16・高さ 112。上に真鍮の線画、下に名前と数。やることがあれば真鍮の縁と右上の数）
    private func tileFace(_ tile: TrunkHomeTile, state: TrunkState) -> some View {
        let badge = TrunkHome.badge(tile, state: state)
        return VStack(alignment: .leading, spacing: 6) {
            TrunkShelfIcon(tile: tile)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 2) {
                // 6字の名前（「ラベルを貼る」）も 375pt 幅の iPhone で縮まずに入る 13（2026-12-12 判断: 15 では札ごとに
                // 縮み方が割れた）
                Text(TrunkHome.tileTitle(tile))
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text)
                Text(TrunkHome.tileValue(tile, state: state))
                    .font(JPFont.meta)
                    .foregroundStyle(TrunkStyle.muted)
            }
            // アクセシビリティの大きさでは折り返す（1行では字が切れる・2026-10-21 Mac run 628 と同じ）
            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            .minimumScaleFactor(0.75)
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, minHeight: Self.tileHeight, alignment: .leading)
        // やることがある札は縁を真鍮に替える（白の縁に重ねると2本に見える・2026-12-12 判断）
        .trunkCard(radius: Self.tileRadius, border: badge != nil ? WebTheme.accent.opacity(0.55) : WebTheme.hairline)
        .overlay(alignment: .topTrailing) {
            if let badge {
                CountBadge(count: badge, maximum: 99)
                    .padding(8)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: Self.tileRadius))
    }

    private func open(_ tile: TrunkHomeTile) {
        if tile == .stick { showStick = true } else { route = tile }
    }

    @ViewBuilder
    private func destination(_ tile: TrunkHomeTile) -> some View {
        switch tile {
        case .gacha:
            TrunkGachaView(model: model, ownerName: ownerName)
        case .parts:
            TrunkPartsBoxView(model: model, ownerName: ownerName)
        case .tags:
            TrunkTagsView(model: model, onStick: { showStick = true })
        case .open:
            // ふたを開ける（2026-10-18 次の版・板 TrunkOpen）: 中にメダル・会員証・乗車券
            if let state = model.state {
                TrunkOpenView(model: state.effectiveModel, posts: state.posts ?? 0, stuck: state.stuck,
                              ownerName: ownerName, parts: state.equipped,
                              wrinkles: TrunkWrinkles(userId: auth.userId).strengths, tagPicks: state.tagPicks)
            }
        case .models:
            TrunkModelsView(model: model, ownerName: ownerName)
        case .stick:
            EmptyView()
        }
    }

    /// 区切りの投稿を越えたら「変わったところ」を短く知らせる（モック Aging の注記）。人ごと・区切りごとに1回
    private func noteAging() {
        guard let posts = model.state?.posts, let milestone = TrunkAging.latestMilestone(posts: posts),
              let uid = auth.userId else { return }
        let key = TrunkAgingNotice.key(uid)
        let seen = UserDefaults.standard.integer(forKey: key)
        guard milestone.posts > seen else { return }
        UserDefaults.standard.set(milestone.posts, forKey: key)
        // はじめて開いた人には、いまの姿の言葉だけを出す（過ぎた区切りを全部は言わない）
        toasts.show(L("投稿 \(milestone.posts)\u{2002}\(milestone.ja)", "Post \(milestone.posts)\u{2002}\(milestone.en)"), kind: .info)
    }
}

/// トランクを押さえたときの手ざわり（少し沈む）
struct TrunkPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// 貼ったラベルをすべて（「すべて見る」）。新しい順の格子
struct TrunkStuckLabelsView: View {
    let labels: [TrunkLabel]

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        ScrollView {
            if labels.isEmpty {
                EmptyState(title: L("まだ貼っていません", "Nothing stuck yet"),
                           message: L("手持ちのラベルを選んで「貼る」を押すと、トランクに貼れます。",
                                      "Choose a label in your pocket and tap Stick to put it on your trunk."))
                    .padding(.top, 60)
            } else {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(labels) { label in
                        VStack(spacing: 6) {
                            TrunkLabelThumb(label: label, maxWidth: 92, maxHeight: 76)
                                .frame(height: 104)
                                .frame(maxWidth: .infinity)
                                .trunkCard(radius: 14)
                            Text(TrunkLabelDesign.caption(label))
                                .font(.caption)
                                .foregroundStyle(TrunkStyle.muted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(TrunkLabelDesign.accessibilityLabel(label))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
        }
        .webScreen()
        .navigationTitle(L("貼ったラベル", "Stuck labels"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension TrunkView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = TrunkView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("content", D.type { (v: V) in v.content }),
            ("loadingSkeleton", D.type { (v: V) in v.loadingSkeleton }),
            ("loaded", D.type { (v: V, a: TrunkState) in v.loaded(a) }),
            ("offlineSavedBanner", D.type { (v: V) in v.offlineSavedBanner }),
            ("trunkStage", D.type { (v: V, a: TrunkState) in v.trunkStage(a) }),
            ("spinChip", D.type { (v: V) in v.spinChip }),
            ("summary", D.type { (v: V, a: TrunkState) in v.summary(a) }),
            ("summaryItem", D.type { (v: V, a: String, b: String) in v.summaryItem(a, b) }),
            ("firstStep", D.type { (v: V, a: Bool) in v.firstStep(disabled: a) }),
            ("shelf", D.type { (v: V, a: TrunkHomeShelf, b: TrunkState, c: Bool) in v.shelf(a, state: b, disabled: c) }),
            ("tileFace", D.type { (v: V, a: TrunkHomeTile, b: TrunkState) in v.tileFace(a, state: b) }),
            ("destination", D.type { (v: V, a: TrunkHomeTile) in v.destination(a) }),
        ]
    }
}
