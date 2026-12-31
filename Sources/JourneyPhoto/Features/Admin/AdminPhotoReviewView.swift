import SwiftUI

/// 写真の確認（管理者だけ）。札と探す文字で絞り、行を払って確認済み・非公開にし、1枚を開いて続けて進める。
///
/// 2026-12-18 判断（案 `iOS 管理画面案` の「写真の確認の一覧」）:
/// - 行を**右へ払うと確認済み**（確認待ちの行だけ・この端末の中だけ）、**左へ払うと非公開**（おすすめの札では「おすすめを外す」）。
///   どちらも8秒は「元に戻す」で戻せる。払えない人のために、読み上げの操作と1枚の画面のボタンでも同じことができる
/// - 探す欄と「選ぶ」は**下**に置く（親指で届く）。探すのは読み込んだ一覧を端末の中で絞るだけ（通信は増えない）
/// - 選ぶと、確認済み・非公開・おすすめだけをまとめてできる。**削除はまとめて置かない**。非公開は5枚以上で確認を出す
/// - **他人の写真は見るだけ**——保存・共有・書き出し・編集は置かない（CLAUDE.md「他人の写真は、その人のもの」）
struct AdminPhotoReviewView: View {

    @ObservedObject var model: AdminPhotosModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var openId: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            content
        }
        .webScreen()
        .navigationTitle(AdminText.review)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .task { await model.load() }
        .navigationDestination(item: $openId) { id in AdminPhotoDetailView(model: model, photoId: id) }
        .confirmationDialog(bulkTitle, isPresented: bulkIsShown, titleVisibility: .visible) {
            // 窓は押すと閉じて `pendingBulkHide` が先に空になるので、ID は窓を組むときに取っておく
            let ids = model.pendingBulkHide ?? []
            Button(L("非公開にする", "Make private")) { Task { await model.confirmBulkHide(ids) } }
            Button(L("キャンセル", "Cancel"), role: .cancel) { model.cancelBulkHide() }
        } message: {
            Text(AdminPhotoText.bulkHideMessage)
        }
    }

    private var bulkTitle: String { AdminPhotoText.bulkHideTitle(model.pendingBulkHide?.count ?? 0) }

    private var bulkIsShown: Binding<Bool> {
        Binding(get: { model.pendingBulkHide != nil }, set: { if !$0 { model.cancelBulkHide() } })
    }

    // MARK: - 頭（題と札）

    private var header: some View {
        VStack(alignment: .leading, spacing: JPSpace.m) {
            Text(model.isSelecting ? AdminText.selecting(model.selection.count) : AdminText.review)
                .font(JPFont.display(SettingsLayout.titleSize, relativeTo: .largeTitle))
                .foregroundStyle(WebTheme.text)
                .accessibilityAddTraits(.isHeader)
            if model.book != nil { chips }
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, JPSpace.xxs)
        .padding(.bottom, JPSpace.xs)
    }

    /// 札。数が0の「古い下書き」「画像が読めない」は、選んでいる間だけ出す。大きな文字のときは縦に並べる
    @ViewBuilder
    private var chips: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: JPSpace.xs) { chipButtons }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: JPSpace.xs) { chipButtons }
            }
            .padding(.vertical, -PillChip.tapSlack)
        }
    }

    @ViewBuilder
    private var chipButtons: some View {
        // 「投稿の推移」で日を選んで来たときは、その日の札を先頭に出す（押すと外れる）
        if let day = model.day {
            PillChip(title: AdminTrendText.chip(day, calendar: model.context.calendar),
                     count: model.allRows().count, selected: true, removable: true) {
                model.clearDay()
            }
        }
        ForEach(AdminPhotoFilter.allCases.filter { shows($0) }, id: \.self) { filter in
            PillChip(title: filter.title, count: model.count(filter), selected: model.day == nil && model.filter == filter) {
                model.select(filter)
            }
        }
    }

    private func shows(_ filter: AdminPhotoFilter) -> Bool {
        AdminPhotoFilter.always.contains(filter) || model.filter == filter || model.count(filter) > 0
    }

    // MARK: - 中身

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            JPLoadingState(kind: .places).padding(.horizontal, JPSpace.gutter)
            Spacer(minLength: 0)
        case .unavailable:
            AdminUnavailableView()
            Spacer(minLength: 0)
        case .failed(let message):
            ErrorBanner(title: L("写真を読み込めませんでした", "Couldn't load photos"), message: message) {
                Task { await model.load(force: true) }
            }
            Spacer(minLength: 0)
        case .loaded(let book):
            list(book)
        }
    }

    @ViewBuilder
    private func list(_ book: AdminPhotoBook) -> some View {
        let page = model.visibleRows()
        if page.rows.isEmpty {
            EmptyState(title: model.query.isEmpty ? (model.day == nil ? model.filter.emptyText : AdminTrendText.noPosts) : AdminText.noMatchTitle,
                       message: model.query.isEmpty ? L("引いて、最新の状態に更新できます", "Pull down to refresh.")
                                                    : AdminText.noMatch(model.query))
                .frame(maxHeight: .infinity, alignment: .top)
                .refreshable { await model.load(force: true) }
        } else {
            List {
                ForEach(page.rows) { row in
                    rowButton(row)
                        .onAppear {
                            // 最後の行が見えたら続きを足す（1回に 60 行・全件を一度に組まない）
                            if page.hasMore, row.id == page.rows.last?.id { model.showMore() }
                        }
                }
                if book.dropped > 0 {
                    Text(AdminText.unreadablePhotos(book.dropped))
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .listRowSeparator(.hidden)
                        .listRowBackground(WebTheme.background)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable { await model.load(force: true) }
            .accessibilityIdentifier("admin.review.list")
        }
    }

    private func rowButton(_ row: AdminPhotoRow) -> some View {
        let context = model.context
        return Button {
            if model.isSelecting { model.toggleSelection(row.id) } else { openId = row.id }
        } label: {
            AdminPhotoRowView(row: row, context: context, selecting: model.isSelecting,
                              selected: model.selection.contains(row.id)) { loaded in
                model.noteImage(row.id, loaded: loaded)
            }
        }
        .buttonStyle(JPRowButtonStyle())
        .listRowInsets(EdgeInsets(top: 0, leading: JPSpace.gutter, bottom: 0, trailing: JPSpace.gutter))
        .listRowSeparator(.hidden)
        .listRowBackground(WebTheme.background)
        .accessibilityIdentifier("admin.review.row")
        // 右へ払う: 確認済み（確認待ちの行だけ）
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if !model.isSelecting, model.isPending(row) {
                Button { model.markReviewed([row.id]) } label: {
                    Label(AdminText.reviewed, systemImage: "checkmark")
                }
                .tint(WebTheme.accentDeep)
            }
        }
        // 左へ払う: 非公開（おすすめの札ではおすすめを外す）。どちらも8秒は戻せる
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if model.isSelecting {
                EmptyView()
            } else if model.filter == .featured, row.featured {
                Button { Task { await model.setFeatured(row.id, false) } } label: {
                    Label(AdminText.unfeature, systemImage: "star.slash")
                }
                .tint(WebTheme.surface8)
            } else if row.isPublic {
                Button { Task { await model.setPublished(row.id, false) } } label: {
                    Label(AdminText.hide, systemImage: "eye.slash")
                }
                .tint(WebTheme.surface8)
            }
        }
    }

    // MARK: - 下（探す・選ぶ）

    @ViewBuilder
    private var bottomBar: some View {
        if model.phase != .unavailable, model.book != nil {
            Group {
                if model.isSelecting { selectionBar } else { searchBar }
            }
            .jpBottomBar()
        }
    }

    private var searchBar: some View {
        HStack(spacing: JPSpace.xs) {
            HStack(spacing: JPSpace.xs) {
                Image(systemName: "magnifyingglass")
                    .font(.footnote)
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
                JPTextField(AdminText.searchPlaceholder, text: $model.query)
                    .font(JPFont.body)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("admin.search")
                if !model.query.isEmpty {
                    Button { model.query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(WebTheme.text3)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("探す文字を消す", "Clear search"))
                }
            }
            .padding(.leading, JPSpace.s)
            .frame(minHeight: JPHeight.field)
            .background(WebTheme.surface, in: RoundedRectangle(cornerRadius: JPRadius.field))
            Button { model.beginSelecting() } label: {
                Text(AdminText.select).jpOutlineButton(.regular)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("admin.select")
        }
    }

    private var selectionBar: some View {
        let hasSelection = !model.selection.isEmpty
        return VStack(spacing: JPSpace.xs) {
            Text(AdminText.selectingHint)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
            if typeSize.isAccessibilitySize {
                VStack(spacing: JPSpace.xs) { selectionButtons(hasSelection) }
            } else {
                HStack(spacing: JPSpace.xs) { selectionButtons(hasSelection) }
            }
        }
    }

    @ViewBuilder
    private func selectionButtons(_ enabled: Bool) -> some View {
        Button { model.bulkReview() } label: {
            Text(AdminText.reviewed).jpOutlineButton(.regular, fullWidth: true)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityIdentifier("admin.bulk.review")
        Button { model.requestBulkHide() } label: {
            Text(AdminText.hide).jpOutlineButton(.regular, fullWidth: true)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityIdentifier("admin.bulk.hide")
        Button { Task { await model.bulkFeature() } } label: {
            Text(AdminText.feature).jpOutlineButton(.regular, fullWidth: true)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityIdentifier("admin.bulk.feature")
        Button { model.endSelecting() } label: {
            Text(AdminText.done).jpPillButton(.primary, height: JPHeight.secondaryButton)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("admin.bulk.done")
    }
}

/// 一覧の1行。写真（44）・題・投稿した人と時刻・目印の札
private struct AdminPhotoRowView: View {

    let row: AdminPhotoRow
    let context: AdminFilterContext
    let selecting: Bool
    let selected: Bool
    let imageSettled: (Bool) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let marks = AdminPhotoText.marks(row, context)
        HStack(spacing: JPSpace.s) {
            if selecting {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? WebTheme.accent : WebTheme.text3)
                    .accessibilityHidden(true)
            }
            Color.clear
                .frame(width: 44, height: 44)
                .overlay { RemoteImage(url: row.photo.gridImageURL, onSettled: imageSettled) }
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                Text(AdminPhotoText.title(row.photo))
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                // 名前は白、時刻は小さい灰。中黒では区切らない（余白で分ける）
                HStack(spacing: JPSpace.xs) {
                    Text(AdminPhotoText.author(row.photo))
                        .foregroundStyle(WebTheme.text2)
                        .lineLimit(1)
                    if let time = RelativeTime.ago(row.photo.createdAt, now: context.now) {
                        Text(time).foregroundStyle(WebTheme.text3).lineLimit(1)
                    }
                }
                .font(JPFont.caption)
                // 大きな文字のときは札を横に置かず、下に出す（行が横に詰まらない）
                if typeSize.isAccessibilitySize, !marks.isEmpty {
                    Text(marks.joined(separator: "、")).font(JPFont.caption).foregroundStyle(WebTheme.text2)
                }
            }
            Spacer(minLength: JPSpace.xs)
            if !typeSize.isAccessibilitySize, let mark = marks.first {
                Text(mark)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text2)
                    .padding(.horizontal, JPSpace.xs)
                    .padding(.vertical, 2)
                    .overlay(Capsule().strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
            }
            if !selecting {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 64)
        .overlay(alignment: .bottom) { Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AdminPhotoText.rowLabel(row, context))
        // 子を畳む（`.ignore`）とボタンの印が落ちる（`DMSpotCard` の注記と同じ）。印を付け直す
        .accessibilityAddTraits(selecting && selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(selecting ? L("押すと選びます", "Tap to select")
                                     : L("開いて、非公開やおすすめにします", "Opens to hide or feature this photo"))
    }
}
