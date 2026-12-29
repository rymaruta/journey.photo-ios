import SwiftUI
import UIKit

/// 行った県マップの画面（札 #503・owner 2026-11-08「案はA」）。
/// 提案書（Artifact・第2版。モックで、実画面ではない）: https://claude.ai/artifact/W9TRaGdrv1LJCYGw3i4z8y
///
/// 置き場はマイページ「旅の記録」の下の札（`VisitedMapEntryCard`）とバッジ「都道府県」の詳細。地図タブには混ぜない。
/// 作りは `VisitedMapModel` の注記のとおり——**写真の県は自動で塗り（メダルと同じ当て方）、回数は本人が札で足す・
/// 報酬にも公開にも結ばない・端末の中だけ**。この画面は自分の写真（`myPhotos`）と観光スポットの台帳を読むが、書くのは端末の記録だけ。
///
/// 状態（2026-11-29 判断（札 #763）・承認済みの頁の「行った県マップの状態」）: 読み込み中（数の所だけ骨組み）・
/// 空（塗られた県が無い）・失敗と圏外（自分で足した県だけを出し、「もう一度」）。
///
/// 2026-11-08 判断:
/// - 主ボタンは写真の無い画面なので真鍮の塗り＋墨（板）。数字は SF の等幅数字、題は明朝
/// - 拡大しているあいだは画面のスクロールを止め、地図の移動に譲る（`scrollDisabled`）
/// - 祝いは静かに（札を1枚・触覚の成功を1回・連続や順位や紙吹雪は作らない）
///
/// 2026-11-10 判断（札 #510・owner「Aで作って」）: スイッチ「タップで回数を足す」をなくし、
/// 県を押すたびに 1 回足す（`VisitedMapModel.tap`）。押した県は下の小さな帯（`VisitedQuickBar`）で
/// ［−］［＋］［詳しく］。長押しは足さずに帯だけ。地図の下にモック A の一言「押す＝1 回足す · 長押し＝見るだけ」
///
/// 2026-11-12 判断（1.1.83 の案「行った県」）: 「47県ぜんぶ行った」「記録をすべて外す」は右上の「…」へ畳み、
/// 「ひとつ戻す」は印に。県の札にその県で撮った自分の写真を出す
///
/// 2026-11-29 判断（札 #763）・案1: 写真の候補のチップと「押す＝1 回足す」の帯をなくした。県を押すと札が開き、
/// その県のスタンプが出る。地図の下に「スタンプ」の行（スタンプ帳の全体へ）
struct VisitedMapScreen: View {

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var auth: AuthStore
    @StateObject private var model = VisitedMapModel()
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverOn

    @State private var viewport = VisitedMapViewport()
    @State private var mode: Mode = .map
    @State private var geometry: PrefectureMapGeometry?
    @State private var lastTap: (unit: CGPoint, name: String)?
    @State private var confirmAll = false
    @State private var confirmClear = false
    @State private var openStamps = false
    @ObservedObject private var stamps = StampBookModel.shared

    enum Mode: Hashable { case map, list }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.xl) {
                header
                modePicker
                if model.isEmpty && model.photosState == .loaded { emptyBlock }
                photoStatus
                if mode == .map { mapBlock } else { VisitedPrefectureList(model: model) }
                stampsRow
                footer
            }
            .padding(.horizontal, ProfileV2.gutter)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.screenEnd + JPSpace.xl)
        }
        .scrollDisabled(viewport.isZoomed && mode == .map)
        .webScreen()
        .navigationTitle(VisitedMapText.title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $openStamps) { StampBookScreen() }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { model.undo() } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: WebTheme.toolbarIconSize, weight: .regular))
                        .foregroundStyle(model.canUndo ? WebTheme.accent : WebTheme.text3)
                        .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                }
                .disabled(!model.canUndo)
                .accessibilityLabel(VisitedMapText.undoStep)
                .accessibilityIdentifier("visitedMap.undoStep")
            }
            ToolbarItem(placement: .topBarTrailing) {
                // まれに使う2つは「…」に畳む（確かめは今のまま・取り消せない一括の操作）
                Menu {
                    if model.record.visitedCount < VisitedPrefectures.total {
                        Button(VisitedMapText.allVisited47) { confirmAll = true }
                            .accessibilityIdentifier("visitedMap.all47")
                    }
                    // 外せるのは本人が足した記録だけ（写真で塗った県は外せない・札 #763 確かめ役 6）
                    if model.hasRecordedVisits {
                        Button(VisitedMapText.clearAll, role: .destructive) { confirmClear = true }
                            .accessibilityIdentifier("visitedMap.clearAll")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: WebTheme.toolbarIconSize, weight: .regular))
                        .foregroundStyle(WebTheme.foreground)
                        .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                }
                .accessibilityLabel(L("その他", "More"))
                .accessibilityIdentifier("visitedMap.more")
            }
        }
        // 札（シート）が開いている間は、帯は札の中に出る（`VisitedPrefectureCard`・親の帯は札の下に隠れる）
        .overlay(alignment: .bottom) { if model.selected == nil { VisitedBottomBar(model: model) } }
        .overlay(alignment: .bottom) { celebrationCard }
        .sheet(isPresented: cardBinding) {
            VisitedPrefectureCard(model: model, prefecture: model.selected ?? "", nearby: nearbyNames,
                                  onClose: { model.selected = nil })
                .sheetToasts(tabMoves: false)
                .jpSheetDetents([.medium, .large])
        }
        .confirmationDialog(VisitedMapText.allVisitedConfirmTitle, isPresented: $confirmAll, titleVisibility: .visible) {
            Button(VisitedMapText.confirm) { model.markAllVisited() }
            Button(VisitedMapText.cancel, role: .cancel) {}
        } message: {
            Text(VisitedMapText.allVisitedConfirmBody)
        }
        .confirmationDialog(VisitedMapText.clearAllConfirmTitle, isPresented: $confirmClear, titleVisibility: .visible) {
            Button(VisitedMapText.clearConfirm, role: .destructive) { model.clearAll() }
            Button(VisitedMapText.cancel, role: .cancel) {}
        } message: {
            Text(VisitedMapText.clearAllConfirmBody)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: model.lightTick)
        .sensoryFeedback(.success, trigger: model.successTick)
        .sensoryFeedback(.warning, trigger: model.warningTick)
        .onAppear { model.voiceOverOn = voiceOverOn }
        .onChange(of: voiceOverOn) { _, on in model.voiceOverOn = on }
        .onChange(of: model.announcement) { _, text in
            guard let text else { return }
            UIAccessibility.post(notification: .announcement, argument: text)
            model.clearAnnouncement()
        }
        .task(id: auth.userId) {
            model.open(userId: auth.userId)
            if let seed = PreviewSession.visitedMapSeed { model.seedForPreview(seed) }
            if geometry == nil { geometry = PrefectureMapGeometry.bundled }
            async let book: Void = stamps.loadIfNeeded(userId: auth.userId, environment: environment)
            await loadPhotos()
            await book
        }
    }

    // MARK: - 読み込み

    private func loadPhotos() async {
        guard auth.userId != nil else { return }
        // 見本の利用者（UI テスト）は鍵を持たず、自分の写真の口は叩けない。見本の写真の県で塗る
        if PreviewSession.userId != nil, PreviewSession.visitedMapSeed != nil {
            model.seedPhotosForPreview(PreviewSession.visitedMapPhotoSeed)
            return
        }
        // 読み始めた人。読み終えたときに今の人と違えば書かない（前の人の県を次の人の分にしない）
        let reader = auth.userId
        model.beginLoadingPhotos()
        do {
            async let photos = environment.photos.myPhotos()
            async let spots = try? await environment.spots.fetchIndex()
            let loaded = try await photos
            // 台帳だけ読めなかった回は、撮影地の文字だけで県を探す（メダルより少なく出ることがある・次に開いたときに直る）
            let index = await spots
            guard !Task.isCancelled, auth.userId == reader else { return model.cancelLoadingPhotos(readBy: reader) }
            model.applyPhotos(loaded, spots: index ?? [], readBy: reader)
        } catch {
            guard !Task.isCancelled, auth.userId == reader else { return model.cancelLoadingPhotos(readBy: reader) }
            model.failPhotos(readBy: reader)
        }
    }

    // MARK: - 見出し

    /// 数の所を骨組みにするか。**端末の記録がまだ0件の、はじめの読み込みだけ**（「0 / 47」と言わない）。
    /// 記録があれば、読んでいる間もその数を出す
    private var isCounting: Bool {
        Self.isCounting(model.photosState, signedIn: auth.userId != nil, recorded: model.record.visitedCount)
    }

    nonisolated static func isCounting(_ state: VisitedMapModel.PhotosState, signedIn: Bool, recorded: Int) -> Bool {
        guard recorded == 0 else { return false }
        switch state {
        case .idle: return signedIn   // 開いた直後（すぐに読み始める）
        case .loading: return true
        case .loaded, .failed: return false
        }
    }

    /// 数の所の骨組み（本物と同じ高さ。0.3 秒より早く読めたら見せない）
    private var countBones: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            JPTextBone(font: JPFont.figureLarge, width: 92)
            JPTextBone(font: JPFont.caption, width: 200)
        }
        .revealsLate()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(VisitedMapText.loadingPhotos)
        .accessibilityIdentifier("visitedMap.loadingPhotos")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(VisitedMapText.title)
                .font(JPFont.screenTitle)
                .foregroundStyle(WebTheme.foreground)
                .accessibilityAddTraits(.isHeader)
            if isCounting { countBones } else { counts }
        }
    }

    /// 「35 / 47」と周の数、内訳
    private var counts: some View {
        let visited = model.record.visitedCount
        return VStack(alignment: .leading, spacing: JPSpace.xs) {
            HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
                Text("\(visited)")
                    .font(JPFont.figureLarge)
                    .foregroundStyle(WebTheme.foreground)
                Text("/ \(VisitedPrefectures.total)")
                    .font(JPFont.number(JPTypeScale.body, weight: .regular, relativeTo: .body))
                    .foregroundStyle(WebTheme.text2)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(VisitedMapText.entryAccessibility(visited))
            .accessibilityIdentifier("visitedMap.count")
            if let rounds = VisitedMapText.roundsLine(completed: model.record.completedRounds,
                                                      inProgress: model.record.inProgress) {
                Text(rounds)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.accent)
            }
            if model.photosState == .loaded {
                let b = model.breakdown
                Text(VisitedMapText.breakdown(fromPhotos: b.fromPhotos, byHand: b.byHand))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("visitedMap.breakdown")
            } else if model.photosState == .loading {
                // 内訳の行の場所を取り、写真の県を読んでいることを伝える
                HStack { JPTextBone(font: JPFont.caption, width: 200) }
                    .revealsLate()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(VisitedMapText.loadingPhotos)
            }
        }
    }

    // MARK: - 切り替え

    /// 地図／一覧（つながったセグメント・板 Components の「表示の切替」）
    private var modePicker: some View {
        HStack(spacing: 2) {
            segment(.map, title: VisitedMapText.showMap, id: "visitedMap.mode.map")
            segment(.list, title: VisitedMapText.showList, id: "visitedMap.mode.list")
        }
        .padding(3)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: JPRadius.field))
    }

    private func segment(_ value: Mode, title: String, id: String) -> some View {
        Button { mode = value } label: {
            Text(title)
                .font(mode == value ? JPFont.bodyEmphasis : JPFont.body)
                .foregroundStyle(mode == value ? WebTheme.foreground : WebTheme.text2)
                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                .background(mode == value ? WebTheme.surface8 : Color.clear,
                            in: RoundedRectangle(cornerRadius: JPRadius.s))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mode == value ? [.isSelected] : [])
        .accessibilityIdentifier(id)
    }

    // MARK: - 地図

    @ViewBuilder
    private var mapBlock: some View {
        if let geometry {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                VisitedMapCanvasView(geometry: geometry, model: model, viewport: $viewport,
                                     onTap: { unit, name in lastTap = (unit, name) })
                    .aspectRatio(geometry.size.width / geometry.size.height, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                legend
            }
        } else {
            // 地図の形を読めなかった（同梱のファイルなので通常は起きない）。一覧で続けられる
            Text(VisitedMapText.mapUnavailable)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
        }
    }

    /// 凡例（段の見本＋字。色だけに頼らない）。板 04b: 少ない → 多いの順（0・1・2・3 回以上）に並べる。
    /// 読み上げは1つの要素で順に読む
    private var legend: some View {
        // 大きな字では 1 行に収まらないので、折り返して並べる
        FlowLayout(spacing: JPSpace.m, lineSpacing: JPSpace.xs) {
            legendItem(level: 0, text: VisitedMapText.legendZero)
            legendItem(level: 1, text: VisitedMapText.legendTimes(1))
            legendItem(level: 2, text: VisitedMapText.legendTimes(2))
            legendItem(level: 3, text: VisitedMapText.legendThreePlus)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("凡例: 0回、1回、2回、3回以上", "Legend: 0, 1, 2, 3 or more"))
    }

    private func legendItem(level: Int, text: String) -> some View {
        HStack(spacing: JPSpace.xxs) {
            VisitedSwatch(level: level).frame(width: 16, height: 16)
            Text(text).font(JPFont.caption).foregroundStyle(WebTheme.text2).fixedSize()
        }
    }

    // MARK: - 写真の県の読み込み・空

    /// 地図の上の帯。地図と自分で足した県はすぐ使えるので、読めなかったときだけ出す（待つ間は見出しの骨組みが伝える）
    @ViewBuilder
    private var photoStatus: some View {
        switch model.photosState {
        case .failed:
            // 失敗と圏外の帯（どの画面も同じ形）。自分で足した県は端末の中なので出したまま
            JPStateBand(kind: connectivity.isOffline ? .offline : .partial,
                        title: connectivity.isOffline ? JPStateBand.offlineTitle : VisitedMapText.failedPhotosTitle,
                        message: model.showsSavedPhotoPrefectures ? VisitedMapText.failedPhotosSavedMessage
                                                                  : VisitedMapText.failedPhotosMessage,
                        isBusy: model.isRereading, actionIdentifier: "visitedMap.photos.retry",
                        action: { Task { await loadPhotos() } })
            .accessibilityIdentifier("visitedMap.photos.failed")
        case .idle, .loading, .loaded:
            EmptyView()
        }
    }

    /// 空（塗られた県が無い）。何が無いか → どうすれば埋まるか → 一手（写真を投稿・写真の無い画面の主ボタン）。
    /// 「47県ぜんぶ行った」は右上の「…」にある（2026-11-12 判断）
    private var emptyBlock: some View {
        EmptyState(title: VisitedMapText.emptyTitle, message: VisitedMapText.emptyBody,
                   actionTitle: VisitedMapText.postPhoto, actionIdentifier: "visitedMap.empty.post") {
            TabRouter.shared.openPost(.photo)
        }
        .jpCardFace()
    }

    // MARK: - スタンプ（2026-11-29 判断（札 #763）: スタンプ帳の全体への入口）

    /// 地図の下の「スタンプ 12 ›」。帳面がまだ読めていない間は数を出さない（行は出したまま・押せば帳面が読み込む）
    private var stampsRow: some View {
        let count = stamps.book?.stamps.count
        return JPCard {
            Button { openStamps = true } label: {
                JPRowLabel(title: VisitedMapText.stamps, value: count.map { "\($0)" })
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("visitedMap.stamps")
        }
    }

    // MARK: - 足元

    private var footer: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(VisitedMapText.privateNote)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("visitedMap.private")
        }
    }

    // MARK: - 札・取り消し

    private var cardBinding: Binding<Bool> {
        Binding(get: { model.selected != nil }, set: { if !$0 { model.selected = nil } })
    }

    /// 札の「近くの県」。地図を押した点が分かればその近く、一覧などから開いたときは県の中心の近く
    private var nearbyNames: [String] {
        guard let geometry, let name = model.selected else { return [] }
        if let lastTap, lastTap.name == name {
            return geometry.nearby(to: lastTap.unit, excluding: name)
        }
        guard let piece = geometry.piece(name) else { return [] }
        return geometry.nearby(to: piece.anchor, excluding: name)
    }

    // MARK: - 祝い

    /// 静かな祝い。札を1枚（真鍮の細い縁）。連続・順位・紙吹雪は作らない
    @ViewBuilder
    private var celebrationCard: some View {
        // 札を開いている間は出さない（札の下に隠れる）。閉じたあとに出る
        if let celebration = model.celebration, model.selected == nil {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                Text(eyebrow: VisitedMapText.celebrationEyebrow(celebration))
                    .jpEyebrow()
                    .foregroundStyle(WebTheme.accent)
                Text(VisitedMapText.celebrationTitle(celebration))
                    .font(JPFont.cardTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .accessibilityAddTraits(.isHeader)
                Text(VisitedMapText.celebrationBody(celebration))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                Button { model.dismissCelebration() } label: {
                    Text(VisitedMapText.close).jpPillButton(.outline)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("visitedMap.celebration.close")
            }
            .padding(JPSpace.l)
            .background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: JPRadius.xl))
            .overlay(RoundedRectangle(cornerRadius: JPRadius.xl).strokeBorder(WebTheme.accent.opacity(0.45), lineWidth: JPStroke.hairline))
            .padding(.horizontal, JPSpace.m)
            .padding(.bottom, JPSpace.m)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("visitedMap.celebration")
        }
    }
}
