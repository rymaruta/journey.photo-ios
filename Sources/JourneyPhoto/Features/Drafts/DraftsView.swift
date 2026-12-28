import SwiftUI
import UIKit

/// 下書きの一覧（2026-10-29・#400「下書きを複数持つ」・モック 9JzQWmYxF14BmUiZ9yWbe8）。
///
/// - **縦長 4:5 の3列の格子が既定**（owner「インスタみたいに3かける3で」）。右上の切り替えで行の一覧にも
///   できる（選んだほうを人ごとに覚える `DraftViewPreference`）。格子と行は「表示の切替」なので
///   繋がったセグメント、「すべて／投稿／ストーリー」は「絞り込み」なので独立の丸チップ（板 03）
/// - **マスの印はすべて白**（写真の上なので真鍮は置かない）: 左上に投稿／ストーリー（自動の書きかけは
///   「自動保存」）、右下に枚数、左下に期限が近いストーリーの「あと n 日」（黒 60% の丸に白）、右上に
///   読めない写真ありの「!」（危険の色の丸に白）。題・撮影地・日時はマスに出さず、**長押し**で出す
///   （浮く縮図の下に詳細・操作は 続きから編集／複製／削除）。読み上げは全部を1つの名前で読む
/// - 「選ぶ」で複数選んで「n件を削除」→ 約6秒「元に戻す」。**画像のファイルを消すのはその後**
///   （`DraftLibrary.hide` / `finalize`）
/// - 上の帯「n / 20件 · 容量 · この端末にだけ保存」（押すと説明のシート）
/// - 0件・読み込み中・読めなかった（「0件」と分ける・板 06）・英語（`DraftsText` の `L()`）
struct DraftsView: View {

    /// どこから開いたか
    enum Presentation: Equatable {
        /// マイページから積んだ（戻るは左上の矢印）
        case pushed
        /// 作る画面からシートで開いた（左上の「閉じる」）
        case sheet
    }

    let presentation: Presentation
    /// 格子／行の切り替えの見た目の高さ（モック 40）と、押せる範囲を 44 にする上下の余白
    nonisolated static let segmentFaceHeight: CGFloat = 40
    nonisolated static let segmentTapSlack: CGFloat = (44 - segmentFaceHeight) / 2
    /// 開いたときの絞り込み（ストーリーの作る画面からは「ストーリー」）
    var initialFilter: DraftLibrary.Kind? = nil
    /// 🔴 **いっぱいで保存できない書きかけから来た**（「下書きを整理する」）。選ぶ状態で開き、
    /// 「1件以上削除すると、いまの書きかけを保存できます。」の帯を出す。開く操作は出さない
    /// （書きかけを残したまま別の下書きを開くと、書きかけが行き場を失う）
    var tidying: Bool = false
    /// 下書きを開く（一覧を閉じるのは呼び手）
    let onOpen: (DraftLibrary.Entry) -> Void
    /// 0件の「写真を選ぶ」
    var onChoosePhotos: (() -> Void)? = nil

    @EnvironmentObject private var auth: AuthStore
    @ObservedObject private var library = DraftLibrary.shared
    private var tabRouter: TabRouter { TabRouter.shared }
    @Environment(\.dismiss) private var dismiss

    private enum Phase: Equatable { case loading, loaded, failed }

    @State private var phase: Phase = .loading
    @State private var entries: [DraftLibrary.Entry] = []
    @State private var filter: DraftLibrary.Kind?
    @State private var layout: DraftViewPreference.Layout = .grid
    @State private var selecting = false
    /// 選んだ順（マスの番号は選んだ順・モック）
    @State private var selection: [String] = []
    @State private var confirmDelete: [String]?
    @State private var showAbout = false
    /// 読めない写真のある下書きを開こうとした
    @State private var missingTarget: DraftLibrary.Entry?
    /// 削除と「元に戻す」（マイページの「下書き」の枠と同じもの・#408）
    @StateObject private var deleter = DraftDeleteUndo()
    /// 複製できなかったなどの一言（起きた所のすぐ上・板 06）
    @State private var notice: String?
    @State private var appliedInitial = false
    /// 上限に数える件数（`DraftLibrary.count`・「元に戻す」待ちも数える）。複製を押せるかに使う
    @State private var limitCount = 0

    private var userId: String { auth.userId ?? "" }
    private var now: Date { library.now() }

    private var visible: [DraftLibrary.Entry] {
        entries.filter { filter == nil || $0.kind == filter }
    }

    private var savedCount: Int { entries.filter { !$0.isAuto }.count }

    var body: some View {
        page
            .viewTypeBoundary()
            .safeAreaInset(edge: .bottom) { bottomBar }
            .overlay(alignment: .bottom) { DraftUndoBar(deleter: deleter) }
            .onAppear {
                if !appliedInitial {
                    appliedInitial = true
                    filter = initialFilter
                    layout = DraftViewPreference().layout(for: auth.userId)
                    if tidying { selecting = true }
                }
            }
            .task(id: library.revision) { await reload() }
            // 作る画面を閉じたら読み直す（保存し直した・投稿して外れた）
            .tabRouterHooks { tabRouter in
                Color.clear.onChange(of: tabRouter.postSheetsClosed) { _, _ in Task { await reload() } }
            }
            // 一覧を閉じたら、元に戻すを待っていた削除を済ませる（画像を消す）
            .onDisappear { deleter.finish() }
            // 消す前の確かめと、読めない写真の問い（マイページの枠と同じもの・#408）
            .draftDialogs(confirmDelete: $confirmDelete, missingTarget: $missingTarget,
                          onOpen: onOpen, onDelete: delete)
            .sheet(isPresented: $showAbout) {
                DraftsAboutSheet(count: savedCount, megabytes: DraftLibrary.megabytes(entries))
            }
            .accessibilityIdentifier("drafts.list")
    }

    /// 中身と題と上のバー
    private var page: some View {
        content.viewTypeBoundary()
            // 撮影地の見つからない写真があれば、AI に見せてよいかを1回だけ聞く（ストーリーの一覧と、整理しに来た回では聞かない）
            .task {
                if !tidying, initialFilter != .story { await DraftPlaceOffer.shared.listOpened() }
            }
            .webScreen()
            .navigationTitle(selecting ? DraftsText.selectionTitle(selection.count) : DraftsText.title)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(selecting || presentation == .sheet)
            .toolbar { toolbar }
    }

    // MARK: 中身

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            ScrollView { skeleton }
                .scrollDisabled(true)
        case .failed:
            failedState
        case .loaded:
            if entries.isEmpty {
                emptyState
            } else {
                ScrollView {
                    // 2026-11-12 判断（1.1.83・案「投稿まわりのデザイン」03）: 写真の前の4段（帯・絞り込み・容量・
                    // 案内と切り替え）を2段に詰めた。絞り込みと切り替えは1段（`viewRow`）、容量の行は格子の下の注記
                    // （`storageRow`）、「長押しで…」の一言は外した（押せば開く。長押しは慣れた人の近道）
                    list.viewTypeBoundary()
                }
            }
        }
    }

    /// 帯 → 絞り込みと切り替え → 格子か行 → 容量の行
    private var list: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            bands
            viewRow
            if let notice { noticeLine(notice) }
            if visible.isEmpty {
                Text(DraftsText.noneOfKind)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text2)
                    .frame(maxWidth: .infinity)
                    .padding(.top, JPSpace.emptyTop)
            } else if layout == .grid {
                grid
            } else {
                rows
            }
            if !selecting { storageRow }
        }
        .padding(.bottom, JPSpace.screenEnd)
    }

    /// 期限が近い（あしたまでに消える）ストーリーの帯と、いっぱいの帯（真鍮 8% の地に真鍮の字・黒地の上）
    @ViewBuilder
    private var bands: some View {
        if tidying && DraftLibrary.isFull(count: savedCount) {
            band(symbol: "info.circle", text: DraftsText.limitBand)
        }
        let soon = entries.filter { entry in
            DraftLibrary.daysLeft(kind: entry.kind, savedAt: entry.lifetimeStart, now: now).map { $0 <= 1 } ?? false
        }.count
        if soon > 0 && !selecting {
            band(symbol: "clock", text: DraftsText.expiringBand(soon))
        }
        let placed = visible.filter { $0.placeCount > 0 }.count
        if placed > 0 && layout == .grid && !selecting {
            band(symbol: "mappin.and.ellipse", text: DraftsText.placesBand(placed))
        }
    }

    private func band(symbol: String, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
            Image(systemName: symbol)
                .font(JPFont.footnote)
                .accessibilityHidden(true)
            Text(text)
                .font(JPFont.footnote)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(WebTheme.accent)
        .padding(.horizontal, JPSpace.s)
        .padding(.vertical, 10)
        .background(WebTheme.accentSoft, in: RoundedRectangle(cornerRadius: JPRadius.m))
        .padding(.horizontal, JPSpace.m)
        .padding(.vertical, JPSpace.xxs)
    }

    /// 絞り込み（すべて／投稿／ストーリー）。独立の丸チップ（板 03）。切り替えと同じ段に置き、残りの幅で横に送る
    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: JPSpace.xs) {
                chip(nil)
                chip(.post)
                chip(.story)
            }
        }
        .padding(.vertical, -PillChip.tapSlack)
        .accessibilityLabel(L("絞り込み", "Filter"))
    }

    private func chip(_ kind: DraftLibrary.Kind?) -> some View {
        PillChip(title: DraftsText.filter(kind),
                 count: entries.filter { kind == nil || $0.kind == kind }.count,
                 selected: filter == kind) {
            filter = kind
            // 絞り込みで見えなくなったものは選んだままにしない（見えないまま消さない）
            if selecting {
                selection = selection.filter { id in visible.contains { $0.id == id } }
            }
        }
        .accessibilityIdentifier("drafts.filter.\(kind?.rawValue ?? "all")")
    }

    /// 格子の下の注記「n / 20件 · 容量 · この端末にだけ保存」（押すと説明のシート）。
    /// 2026-11-12 判断: 写真の上の札から、格子の下の地の文（12 の text-3・札の地なし）にした。押せる高さは 44
    private var storageRow: some View {
        Button { showAbout = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "iphone")
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
                Text(DraftsText.storageLine(count: savedCount, megabytes: DraftLibrary.megabytes(entries)))
                    .font(JPFont.number(JPTypeScale.caption, weight: .regular, relativeTo: .caption))
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "info.circle")
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, JPSpace.m)
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, JPSpace.xxs)
        .accessibilityHint(DraftsText.aboutTitle)
        .accessibilityIdentifier("drafts.storage")
    }

    /// 絞り込みのチップと、格子／行の切り替え（繋がったセグメント）を1段に（2026-11-12 判断）
    private var viewRow: some View {
        HStack(spacing: JPSpace.xs) {
            chips.viewTypeBoundary()
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                // 2026-12-21 判断: 読み上げを中の言葉（格子、行の一覧）でなく、押すと何になるかで言う
                layoutButton(.grid, symbol: "square.grid.3x3.fill", label: L("グリッドで表示", "Show as grid"))
                layoutButton(.rows, symbol: "list.bullet", label: L("リストで表示", "Show as list"))
            }
            .viewTypeBoundary()
            // 上下の 2 は中の押せる範囲（44）に入れた。見た目は前と同じ（地は 44・選んだ面は 40）
            .padding(.horizontal, 2)
            .background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(.leading, JPSpace.m)
        .padding(.trailing, JPSpace.m)
        .padding(.top, JPSpace.xxs)
        .padding(.bottom, JPSpace.xs)
    }

    private func layoutButton(_ value: DraftViewPreference.Layout, symbol: String, label: String) -> some View {
        Button {
            layout = value
            DraftViewPreference().set(value, for: auth.userId)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(layout == value ? WebTheme.text : WebTheme.text3)
                .frame(width: WebTheme.minTapTarget, height: Self.segmentFaceHeight)
                .background(layout == value ? WebTheme.surface8 : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                // 見た目は 40（モックのセグメント）、押せる範囲は上下に 2 ずつ足して 44（板 03）
                .padding(.vertical, Self.segmentTapSlack)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(layout == value ? .isSelected : [])
        .accessibilityIdentifier("drafts.layout.\(value.rawValue)")
    }

    private func noticeLine(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.circle")
                .accessibilityHidden(true)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(JPFont.footnote)
        .foregroundStyle(WebTheme.danger)
        .padding(.horizontal, JPSpace.m)
        .padding(.bottom, JPSpace.xs)
    }

    // MARK: 格子

    /// 格子の横の隙間は 4・角なし（DesignSystem 02b「写真の格子」・2026-11-12 判断で 2 から）。
    /// 段の間は 12（字が写真の下にあるので、次の段の写真に寄らないように）。写真の上端は段でそろえる
    static let gridSpacing: CGFloat = WebTheme.gridSpacing
    private static var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: gridSpacing, alignment: .top), count: 3)
    }

    private var grid: some View {
        LazyVGrid(columns: Self.gridColumns, spacing: JPSpace.s) {
            ForEach(visible) { entry in
                gridCell(entry)
            }
        }
    }

    @ViewBuilder
    private func gridCell(_ entry: DraftLibrary.Entry) -> some View {
        let position = selection.firstIndex(of: entry.id)
        let face = DraftGridCell(entry: entry, now: now, selecting: selecting,
                                 selectedNumber: position.map { $0 + 1 })
        if selecting {
            Button { toggle(entry) } label: { face }
                .buttonStyle(.plain)
                .accessibilityLabel(DraftsText.accessibility(entry, now: now))
                .accessibilityAddTraits(position != nil ? .isSelected : [])
                .accessibilityIdentifier("drafts.cell")
        } else {
            Button { open(entry) } label: { face }
                .buttonStyle(.plain)
                .accessibilityLabel(DraftsText.accessibility(entry, now: now))
                .accessibilityIdentifier("drafts.cell")
                // 長押し: 浮く縮図の下に題・撮影地・日時・期限、操作は 続きから編集／複製／削除
                // （系統のメニュー。削除は系統の赤のまま——CLAUDE.md「メニューは系統の部品なのでそのまま」）
                .contextMenu {
                    actions(entry)
                } preview: {
                    DraftPreviewCard(entry: entry, now: now)
                }
        }
    }

    @ViewBuilder
    private func actions(_ entry: DraftLibrary.Entry) -> some View {
        if !tidying {
            Button { open(entry) } label: {
                Label(DraftsText.continueEditing, systemImage: "pencil")
            }
        }
        Button { duplicate(entry) } label: {
            Label(DraftsText.duplicate, systemImage: "plus.square.on.square")
        }
        // いっぱいかは上限と同じ数え方（「元に戻す」待ちも数える `DraftLibrary.count`）——押せるのに
        // 「複製できませんでした」を出さない（2回目の見直し）
        .disabled(DraftLibrary.isFull(count: limitCount) || entry.readableCount == 0)
        Button(role: .destructive) { confirmDelete = [entry.id] } label: {
            Label(DraftsText.delete, systemImage: "trash")
        }
    }

    // MARK: 行

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(visible.enumerated()), id: \.element.id) { index, entry in
                DraftRow(entry: entry, now: now, selecting: selecting,
                         selected: selection.contains(entry.id),
                         onTap: { selecting ? toggle(entry) : open(entry) }) {
                    Menu {
                        actions(entry)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(WebTheme.text2)
                            .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(L("ほかの操作", "More"))
                }
                .overlay(alignment: .top) {
                    if index > 0 { Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline) }
                }
            }
        }
    }

    // MARK: 状態

    /// 読み込み中の骨格（surface-4）。上の段（チップ2つ）と格子の形だけ（2026-11-12 判断・案 03）
    private var skeleton: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            HStack(spacing: JPSpace.xs) {
                Capsule().fill(WebTheme.surface4).frame(width: 84, height: 34)
                Capsule().fill(WebTheme.surface4).frame(width: 64, height: 34)
            }
            .padding(.horizontal, JPSpace.m)
            .padding(.vertical, JPSpace.xxs)
            LazyVGrid(columns: Self.gridColumns, spacing: JPSpace.s) {
                ForEach(0..<12, id: \.self) { _ in
                    // 写真の下の字の1行目も同じ高さで空けておく（読み終えたときに下の段が動かない）
                    VStack(spacing: JPSpace.xxs) {
                        WebTheme.surface4
                            .aspectRatio(DraftGridCell.aspect, contentMode: .fit)
                        Text(verbatim: "0")
                            .font(JPFont.caption)
                            .hidden()
                            .frame(minHeight: DraftCellCaption.markSide)
                    }
                }
            }
        }
        .padding(.top, JPSpace.xxs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DraftsText.loading)
    }

    private var emptyState: some View {
        VStack(spacing: JPSpace.s) {
            Text(DraftsText.emptyTitle)
                .font(JPFont.stateTitle)
                .foregroundStyle(WebTheme.text)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(DraftsText.emptyMessage)
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let onChoosePhotos {
                // 写真の無い画面の主ボタン（真鍮の塗り＋墨・CLAUDE.md）
                Button(action: onChoosePhotos) {
                    Text(DraftsText.emptyAction).jpPillButton(.main(onPhoto: false))
                }
                .buttonStyle(.plain)
                .frame(maxWidth: 240)
                .padding(.top, JPSpace.xs)
                .accessibilityIdentifier("drafts.empty.choose")
            }
        }
        .padding(.horizontal, JPSpace.section)
        .padding(.top, JPSpace.emptyTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drafts.empty")
    }

    /// 読めなかった（「0件」と分ける・板 06）。下書きは消えていないと言い、もう一度試す
    private var failedState: some View {
        VStack(spacing: JPSpace.s) {
            Text(DraftsText.errorTitle)
                .font(JPFont.stateTitle)
                .foregroundStyle(WebTheme.text)
                .multilineTextAlignment(.center)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
                Text(DraftsText.errorMessage).fixedSize(horizontal: false, vertical: true)
            }
            .font(JPFont.footnote)
            .foregroundStyle(WebTheme.danger)
            Button { Task { await reload(showLoading: true) } } label: {
                Text(DraftsText.retry).jpPillButton(.outline)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: 200)
        }
        .padding(.horizontal, JPSpace.section)
        .padding(.top, JPSpace.emptyTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: 上と下のバー

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if selecting {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    selecting = false
                    selection = []
                    // 整理しに来た回は「キャンセル」で作る画面へ戻る
                    if tidying { dismiss() }
                } label: {
                    barLabel(Labels.Common.cancel, color: WebTheme.text)
                }
                .accessibilityIdentifier("drafts.cancel")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { selectAll() } label: {
                    barLabel(DraftsText.selectAll, color: WebTheme.text)
                }
                .accessibilityIdentifier("drafts.selectAll")
                .disabled(visible.isEmpty)
            }
        } else {
            if presentation == .sheet {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        barLabel(Labels.Common.close, color: WebTheme.text)
                    }
                    .accessibilityIdentifier("drafts.close")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                // ヘッダーの文字アクション＝黒地の上なので真鍮（板 04）
                Button {
                    selection = []
                    selecting = true
                } label: {
                    barLabel(DraftsText.select, weight: .semibold,
                             color: entries.isEmpty || phase != .loaded ? WebTheme.text3 : WebTheme.accent)
                }
                .disabled(entries.isEmpty || phase != .loaded)
                .accessibilityIdentifier("drafts.select")
            }
        }
    }

    /// 上のバーの文字ボタン（キャンセル・すべて・閉じる・選ぶ）。
    ///
    /// 🔴 **字を縮めず・切らずに1行で出す**（2026-10-29・Mac の画面写真 107c で「キャンセル」が「ャンセ」と両端が
    /// 切れていた）。ボタンに 44×44 の枠を付けると、iOS 26 のバーはそれを丸い札の大きさに使い、字が枠に
    /// 押し込まれた。字の幅に合わせて広げ（`fixedSize`）、高さと最小の幅だけ 44 にする（英語の Cancel・Select all も同じ）
    private func barLabel(_ text: String, weight: Font.Weight = .regular, color: Color) -> some View {
        Text(text)
            .font(.body.weight(weight))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, JPSpace.xxs)
            .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
    }

    /// 選んでいる間の下の段（件数・写真の枚数と「n件を削除」——危険の色・画面の行なので系統の赤にしない）
    @ViewBuilder
    private var bottomBar: some View {
        if selecting {
            HStack(spacing: JPSpace.s) {
                Text(DraftsText.selectionCaption(drafts: selection.count, photos: selectedPhotos))
                    .font(JPFont.number(JPTypeScale.caption, weight: .regular, relativeTo: .caption))
                    .foregroundStyle(WebTheme.text3)
                Spacer(minLength: 0)
                Button { confirmDelete = selection } label: {
                    Text(DraftsText.deleteButton(selection.count))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(WebTheme.danger.opacity(selection.isEmpty ? 0.35 : 1))
                        .padding(.horizontal, JPSpace.xs)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(selection.isEmpty)
                .accessibilityIdentifier("drafts.deleteSelected")
            }
            .viewTypeBoundary()
            .padding(.horizontal, JPSpace.m)
            .padding(.vertical, JPSpace.xs)
            .background(WebTheme.card.opacity(0.96))
            .overlay(alignment: .top) { Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline) }
        }
    }

    private var selectedPhotos: Int {
        selection.reduce(0) { sum, id in sum + (entries.first { $0.id == id }?.photoCount ?? 0) }
    }

    // MARK: 操作

    private func reload(showLoading: Bool = false) async {
        if showLoading { phase = .loading }
        // 読み込み中の骨格を一度描いてから読む（縮図の読み込みは各マスが後ろで）
        await Task.yield()
        guard library.storageReadable() else {
            phase = .failed
            return
        }
        entries = library.entries(for: userId, sendingStoryStamp: StoryUploadCenter.shared.pendingDraftStamp)
        limitCount = library.count(for: userId)
        selection = selection.filter { id in entries.contains { $0.id == id } }
        phase = .loaded
    }

    private func open(_ entry: DraftLibrary.Entry) {
        guard !tidying else { return }
        switch DraftOpenRoute.route(entry) {
        case .askMissing: missingTarget = entry
        case .open: onOpen(entry)
        }
    }

    private func toggle(_ entry: DraftLibrary.Entry) {
        if let index = selection.firstIndex(of: entry.id) {
            selection.remove(at: index)
        } else {
            selection.append(entry.id)
        }
    }

    private func selectAll() {
        let ids = visible.map(\.id)
        if ids.allSatisfy(selection.contains) {
            selection = []
        } else {
            for id in ids where !selection.contains(id) { selection.append(id) }
        }
    }

    private func duplicate(_ entry: DraftLibrary.Entry) {
        notice = nil
        if library.duplicate(entry.id, kind: entry.kind, for: userId) == nil {
            notice = DraftsText.duplicateFailed
        }
    }

    /// 削除（一覧から隠す）→ 約6秒「元に戻す」→ 本当に消す（`DraftDeleteUndo`）
    private func delete(_ ids: [String]) {
        deleter.delete(ids, owner: userId)
        selection = []
        selecting = tidying && DraftLibrary.isFull(count: savedCount - ids.count) ? true : false
    }
}

// MARK: - 部品

/// 格子の1マス（写真は縦 4:5・角なし）。
/// 種類、自動保存、枚数、残り日数、読めない写真の印、ストーリーの題は写真の**下**（`DraftCellCaption`・2026-12-28 owner
/// 「写真に字を重ねない」）。写真の上に出るのは、選んでいる間の選ぶ丸と白い縁だけ
struct DraftGridCell: View {
    let entry: DraftLibrary.Entry
    let now: Date
    let selecting: Bool
    /// 選んだ順の番号（選んでいなければ nil）
    let selectedNumber: Int?

    /// 写真の縦横（読み込み中の骨格も同じ形）
    nonisolated static let aspect: CGFloat = 4.0 / 5.0

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            Color.clear
                .aspectRatio(Self.aspect, contentMode: .fit)
                .overlay { DraftCover(url: entry.cover) }
                .clipped()
                .overlay(alignment: .topTrailing) { if selecting { selectMark } }
                .overlay {
                    if selectedNumber != nil {
                        Rectangle().fill(Color.white.opacity(0.12))
                        Rectangle().strokeBorder(WebTheme.accentBackground, lineWidth: 3)
                    }
                }
            DraftCellCaption(facts: .init(entry, now: now))
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
    }

    /// 選ぶ丸（白の縁・選ぶと白の塗りに墨で選んだ順の番号）
    private var selectMark: some View {
        ZStack {
            Circle()
                .fill(selectedNumber == nil ? Color.black.opacity(0.25) : WebTheme.accentBackground)
            Circle()
                .strokeBorder(selectedNumber == nil ? Color.white : WebTheme.accentBackground, lineWidth: 1.5)
            if let selectedNumber {
                Text("\(selectedNumber)")
                    .font(JPFont.number(JPTypeScale.caption, weight: .bold, relativeTo: .caption))
                    .foregroundStyle(WebTheme.accentText)
            }
        }
        .frame(width: 24, height: 24)
        .shadow(color: .black.opacity(0.5), radius: 2)
        .padding(6)
    }
}

/// 格子の写真の下の字。1行目はどのマスにもあり高さは同じ（骨格もこの高さを取る）。残り日数とストーリーの題は、あるときだけ下に足す
struct DraftCellCaption: View {

    struct Facts: Equatable {
        /// 種類の印（時計＝ストーリー、写真＝投稿）
        let symbol: String
        let isAuto: Bool
        /// 2枚以上のときだけ
        let photoCount: Int?
        /// 期限が近いときだけ（「あと2日」）
        let daysLeft: String?
        let hasMissing: Bool
        /// ストーリーの題（写真の上に置いた字）。投稿の題は、行の表示と長押しで見せる
        let storyTitle: String?

        init(_ entry: DraftLibrary.Entry, now: Date) {
            let days = DraftLibrary.daysLeft(kind: entry.kind, savedAt: entry.lifetimeStart, now: now)
            symbol = entry.kind == .story ? "clock" : "photo"
            isAuto = entry.isAuto
            photoCount = entry.photoCount > 1 ? entry.photoCount : nil
            daysLeft = DraftLibrary.showsDaysLeft(days) ? days.map(DraftsText.daysLeftShort) : nil
            hasMissing = entry.missingCount > 0
            storyTitle = entry.kind == .story && !entry.title.isEmpty ? entry.title : nil
        }
    }

    let facts: Facts

    /// 1行目の高さ（「!」の丸の 20）
    nonisolated static let markSide: CGFloat = 20

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: JPSpace.xxs) {
                Image(systemName: facts.symbol)
                if facts.isAuto {
                    Text(L("自動保存", "Auto"))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                if facts.hasMissing {
                    // 読めない写真がある（危険の色の丸に白の「!」・形でも伝える）
                    Text("!")
                        .font(JPFont.caption.weight(.bold))
                        .foregroundStyle(Color.white)
                        .frame(width: Self.markSide, height: Self.markSide)
                        .background(WebTheme.danger, in: Circle())
                }
                if let count = facts.photoCount {
                    HStack(spacing: 3) {
                        Image(systemName: "square.on.square")
                        Text("\(count)")
                    }
                    .fixedSize()
                }
            }
            .font(JPFont.number(JPTypeScale.caption, weight: .regular, relativeTo: .caption))
            .foregroundStyle(WebTheme.text2)
            .frame(minHeight: Self.markSide)
            if let days = facts.daysLeft {
                Text(days)
                    .font(JPFont.caption.weight(.semibold))
                    .foregroundStyle(WebTheme.accent)
                    .lineLimit(1)
            }
            if let title = facts.storyTitle {
                Text(title)
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.text)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 行の1件（縮図・題（明朝）・撮影地・種類と枚数・日時・期限・読めない写真）
private struct DraftRow<Trailing: View>: View {
    let entry: DraftLibrary.Entry
    let now: Date
    let selecting: Bool
    let selected: Bool
    let onTap: () -> Void
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        let days = DraftLibrary.daysLeft(kind: entry.kind, savedAt: entry.lifetimeStart, now: now)
        HStack(spacing: JPSpace.s) {
            Button(action: onTap) {
                HStack(spacing: JPSpace.s) {
                    if selecting {
                        ZStack {
                            Circle().fill(selected ? WebTheme.accentBackground : Color.clear)
                            Circle().strokeBorder(selected ? WebTheme.accentBackground : Color.white.opacity(0.6), lineWidth: 1.5)
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(WebTheme.accentText)
                            }
                        }
                        .frame(width: 24, height: 24)
                    }
                    Color.clear
                        .frame(width: entry.kind == .story ? 42 : 56, height: 56)
                        .overlay { DraftCover(url: entry.cover) }
                        .clipShape(RoundedRectangle(cornerRadius: entry.kind == .story ? 8 : JPRadius.s))
                    VStack(alignment: .leading, spacing: 2) {
                        // 題は明朝（モックは 17・板の明朝の下限 18＝rowTitle に合わせた）
                        Text(DraftsText.title(entry))
                            .font(JPFont.rowTitle)
                            .foregroundStyle(entry.title.isEmpty ? WebTheme.text3 : WebTheme.text)
                            .lineLimit(1)
                        if !entry.place.isEmpty && !selecting {
                            HStack(spacing: 4) {
                                Image(systemName: "mappin").accessibilityHidden(true)
                                Text(entry.place).lineLimit(1)
                            }
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text2)
                        }
                        detailLine(days: days)
                        if entry.placeCount > 0 { DraftPlacesLine(count: entry.placeCount) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // 読み上げの字だけを差し替える（`accessibilityElement(children: .ignore)` を付けると、ボタンだと読まれなくなる・2026-12-26）
            .accessibilityLabel(DraftsText.accessibility(entry, now: now))
            .accessibilityAddTraits(selecting && selected ? .isSelected : [])
            .accessibilityIdentifier("drafts.row")
            if !selecting { trailing() }
        }
        .padding(.leading, JPSpace.m)
        .padding(.trailing, JPSpace.xs)
        .padding(.vertical, 10)
        .frame(minHeight: 76)
    }

    /// 種類・枚数・日時（灰の等幅数字）、自動の書きかけ・期限（真鍮・黒地の上）・読めない写真（危険の色）
    private func detailLine(days: Int?) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { detailParts(days: days) }
            VStack(alignment: .leading, spacing: 2) { detailParts(days: days) }
        }
        .font(JPFont.number(JPTypeScale.caption, weight: .regular, relativeTo: .caption))
    }

    @ViewBuilder
    private func detailParts(days: Int?) -> some View {
        Text(DraftsText.kindAndPhotos(entry)).foregroundStyle(WebTheme.text3)
        Text(DraftsText.saved(entry.savedAt, now: now)).foregroundStyle(WebTheme.text3)
        if entry.isAuto { Text(DraftsText.autoNote).foregroundStyle(WebTheme.text3) }
        if DraftLibrary.showsDaysLeft(days), let days {
            Text(DraftsText.daysLeftLong(days)).foregroundStyle(WebTheme.accent)
        }
        if entry.missingCount > 0 {
            Text(DraftsText.missing(entry.missingCount)).foregroundStyle(WebTheme.danger)
        }
    }
}

/// 「撮影地の候補が6つあります」（真鍮・黒地の上。写真の上には置かない・2026-12-26）
private struct DraftPlacesLine: View {
    let count: Int

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "mappin.and.ellipse").accessibilityHidden(true)
            Text(DraftsText.places(count)).fixedSize(horizontal: false, vertical: true)
        }
        .font(JPFont.caption)
        .foregroundStyle(WebTheme.accent)
    }
}

/// 長押しで浮く縮図と詳細（題・撮影地・種類・枚数・日時・期限・読めない写真）
struct DraftPreviewCard: View {
    let entry: DraftLibrary.Entry
    let now: Date

    var body: some View {
        let days = DraftLibrary.daysLeft(kind: entry.kind, savedAt: entry.lifetimeStart, now: now)
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(width: 280, height: 350)
                .overlay { DraftCover(url: entry.cover) }
                .clipped()
            VStack(alignment: .leading, spacing: 4) {
                Text(DraftsText.title(entry))
                    .font(JPFont.rowTitle)
                    .foregroundStyle(entry.title.isEmpty ? WebTheme.text3 : WebTheme.text)
                    .lineLimit(2)
                if !entry.place.isEmpty {
                    Text(entry.place).font(JPFont.footnote).foregroundStyle(WebTheme.text2)
                }
                Text("\(DraftsText.kindAndPhotos(entry))\u{2002}\(DraftsText.saved(entry.savedAt, now: now))")
                    .font(JPFont.number(JPTypeScale.caption, weight: .regular, relativeTo: .caption))
                    .foregroundStyle(WebTheme.text3)
                if DraftLibrary.showsDaysLeft(days), let days {
                    Text(DraftsText.daysLeftLong(days)).font(JPFont.caption).foregroundStyle(WebTheme.accent)
                }
                if entry.placeCount > 0 { DraftPlacesLine(count: entry.placeCount) }
                if entry.missingCount > 0 {
                    Text(DraftsText.missing(entry.missingCount)).font(JPFont.caption).foregroundStyle(WebTheme.danger)
                }
            }
            .padding(JPSpace.s)
            .frame(width: 280, alignment: .leading)
        }
        .background(WebTheme.card)
    }
}

/// 縮図（下書きの写しの JPEG を小さくして読む・読めるまで骨格の色・読めなければ割れた写真の印）
struct DraftCover: View {
    let url: URL?
    /// 読めないときに割れた写真の印を出すか（マイページの枠の地に敷くときは出さない——札の字と重なる・#408）
    var showsFailure = true
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            WebTheme.surface4
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else if showsFailure && (url == nil || failed) {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(WebTheme.text3)
            }
        }
        .task(id: url) {
            guard let url else { return }
            if let cached = DraftCoverCache.shared.image(for: url) {
                image = cached
                return
            }
            let data = await Task.detached(priority: .userInitiated) { () -> Data? in
                guard let jpeg = try? Data(contentsOf: url) else { return nil }
                return ImagePreparer.makeThumbnail(fromJPEG: jpeg)
            }.value
            guard !Task.isCancelled else { return }
            if let data, let loaded = UIImage(data: data) {
                DraftCoverCache.shared.store(loaded, for: url)
                image = loaded
            } else {
                failed = true
            }
        }
        .accessibilityHidden(true)
    }
}

/// 縮図の控え（画像の名前は保存のたびに変わるので、古い絵を出し続けることは無い）
@MainActor
final class DraftCoverCache {
    static let shared = DraftCoverCache()
    private var images: [URL: UIImage] = [:]
    private var order: [URL] = []
    /// 持っておく枚数（20件＋並べ替えの余り）
    private let capacity = 48

    func image(for url: URL) -> UIImage? { images[url] }

    func store(_ image: UIImage, for url: URL) {
        if images[url] == nil { order.append(url) }
        images[url] = image
        while order.count > capacity {
            images[order.removeFirst()] = nil
        }
    }
}

/// 「下書きについて」（端末だけ・ログアウトしても消えない・期限・件数と容量）
struct DraftsAboutSheet: View {
    let count: Int
    let megabytes: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // 閉じるは見出しの左のシートの「閉じる」（2026-11-13 owner 承認・#187。前は右端）
                HStack(spacing: JPSpace.s) {
                    SheetCloseButton(onContent: true)
                    Text(DraftsText.aboutTitle)
                        .font(JPFont.cardTitle)
                        .foregroundStyle(WebTheme.text)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                }
                .padding(.bottom, JPSpace.s)
                ForEach(Array(DraftsText.facts(count: count, megabytes: megabytes).enumerated()), id: \.offset) { index, fact in
                    HStack(alignment: .top, spacing: JPSpace.s) {
                        Image(systemName: fact.symbol)
                            .font(.system(size: 17))
                            .foregroundStyle(WebTheme.text2)
                            .frame(width: 24)
                            .accessibilityHidden(true)
                        Text(fact.text)
                            .font(JPFont.body)
                            .foregroundStyle(WebTheme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, JPSpace.s)
                    .overlay(alignment: .top) {
                        if index > 0 { Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline) }
                    }
                }
                MoreInfoLink(DraftsText.moreInfo)
                Button { dismiss() } label: {
                    Text(DraftsText.gotIt).jpPillButton(.main(onPhoto: false))
                }
                .buttonStyle(.plain)
                .padding(.top, JPSpace.s)
            }
            .padding(.horizontal, JPSpace.l)
            .padding(.top, JPSpace.l)
            .padding(.bottom, JPSpace.xl)
        }
        .jpSheetDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(WebTheme.sheet)
    }
}

extension DraftsView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = DraftsView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("page", D.type { (v: V) in v.page }),
            ("content", D.type { (v: V) in v.content }),
            ("list", D.type { (v: V) in v.list }),
            ("bands", D.type { (v: V) in v.bands }),
            ("band", D.type { (v: V, a: String, b: String) in v.band(symbol: a, text: b) }),
            ("chips", D.type { (v: V) in v.chips }),
            ("chip", D.type { (v: V, a: DraftLibrary.Kind?) in v.chip(a) }),
            ("storageRow", D.type { (v: V) in v.storageRow }),
            ("viewRow", D.type { (v: V) in v.viewRow }),
            ("layoutButton", D.type { (v: V, a: DraftViewPreference.Layout, b: String, c: String) in v.layoutButton(a, symbol: b, label: c) }),
            ("noticeLine", D.type { (v: V, a: String) in v.noticeLine(a) }),
            ("grid", D.type { (v: V) in v.grid }),
            ("gridCell", D.type { (v: V, a: DraftLibrary.Entry) in v.gridCell(a) }),
            ("actions", D.type { (v: V, a: DraftLibrary.Entry) in v.actions(a) }),
            ("rows", D.type { (v: V) in v.rows }),
            ("skeleton", D.type { (v: V) in v.skeleton }),
            ("emptyState", D.type { (v: V) in v.emptyState }),
            ("failedState", D.type { (v: V) in v.failedState }),
            ("barLabel", D.type { (v: V, a: String, b: Color) in v.barLabel(a, color: b) }),
            ("bottomBar", D.type { (v: V) in v.bottomBar }),
        ]
    }
}
