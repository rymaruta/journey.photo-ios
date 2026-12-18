import SwiftUI

/// 1枚の画面（管理者だけ）。写真は見るだけ。操作は**下に固定**する（長い題や大きな文字でも指が届く）。
///
/// 2026-12-18 判断（案 `iOS 管理画面案` の「1枚の画面」）:
/// - 下の帯: おすすめ、非公開、確認済み（確認待ちのとき・主）、そのほか「…」（削除はこの中だけ）
/// - **確認済みや非公開のあとは、今の一覧の次の写真へ進む**（なければ前の写真、それも無ければ一覧へ戻る）。
///   写真を左右へ払うか、上のボタンでも前後へ移れる
/// - 削除は「…」→ 確認（取り消せないと書く）→ 一覧から外して5秒待つ。待つ間は知らせの「元に戻す」で取りやめられる
/// - 保存・共有・書き出し・長押しのメニューは置かない（他人の写真は、その人のもの）
struct AdminPhotoDetailView: View {

    @ObservedObject var model: AdminPhotosModel
    @State private var id: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    init(model: AdminPhotosModel, photoId: String) {
        self.model = model
        _id = State(initialValue: photoId)
    }

    var body: some View {
        Group {
            if let row = model.row(id), !model.deleting.contains(id) {
                detail(row)
            } else {
                // 消した・もう無い。一覧へ戻る
                Color.clear.onAppear { dismiss() }
            }
        }
        .webScreen()
        .navigationTitle(AdminText.review)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { stepButtons }
        }
        .onDisappear { if model.failure?.id == id { model.clearFailure() } }
        // 効いたことを手にも知らせる（成功は軽く、失敗は強く）
        .sensoryFeedback(.success, trigger: model.successTick)
        .sensoryFeedback(.error, trigger: model.failureTick)
    }

    // MARK: - 前後へ

    private var previous: String? { model.neighbor(of: id, step: -1) }
    private var next: String? { model.neighbor(of: id, step: 1) }

    private var stepButtons: some View {
        HStack(spacing: 0) {
            Button { if let previous { id = previous } } label: {
                Image(systemName: "chevron.up").frame(width: 44, height: 44)
            }
            .disabled(previous == nil)
            .accessibilityLabel(AdminText.previousPhoto)
            Button { if let next { id = next } } label: {
                Image(systemName: "chevron.down").frame(width: 44, height: 44)
            }
            .disabled(next == nil)
            .accessibilityLabel(AdminText.nextPhoto)
        }
    }

    /// 操作のあと、行き先を決める。`advance` なら必ず次へ。そうでなくても、今の一覧から外れたら次へ（なければ前、なければ戻る）
    private func perform(advance: Bool, _ work: @escaping () async -> Void) {
        let target = id
        let step = model.neighbor(of: target, step: 1) ?? model.neighbor(of: target, step: -1)
        Task {
            await work()
            guard target == id else { return }
            if advance || !model.isListed(target) { move(to: step) }
        }
    }

    private func move(to other: String?) {
        if let other { id = other } else { dismiss() }
    }

    // MARK: - 中身

    private func detail(_ row: AdminPhotoRow) -> some View {
        let context = model.context
        return ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                // **見るだけ**: 長押しの保存・共有の道を付けない。左右へ払うと前後の写真へ
                Color.clear
                    .aspectRatio(row.photo.aspectRatio ?? 4.0 / 3.0, contentMode: .fit)
                    .frame(maxHeight: 420)
                    .overlay { RemoteImage(url: row.photo.detailImageURL, contentMode: .fit, onSettled: { loaded in
                        model.noteImage(row.id, loaded: loaded)
                    }) }
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
                    .accessibilityLabel(row.photo.accessibilityText)
                    .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { value in
                        let width = value.translation.width
                        guard abs(width) > 60, abs(width) > abs(value.translation.height) * 1.5 else { return }
                        if width < 0, let next { id = next } else if width > 0, let previous { id = previous }
                    })
                Text(AdminPhotoText.title(row.photo))
                    .font(JPFont.screenTitle)
                    .foregroundStyle(WebTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                facts(row, context)
                if let failure = model.failure, failure.id == row.id {
                    failureRow(failure)
                }
                Text(AdminText.viewOnly)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xxs)
            .padding(.bottom, JPSpace.m)
        }
        .id(row.id)
        .safeAreaInset(edge: .bottom) { actionBar(row, context) }
        .confirmationDialog(AdminPhotoText.deleteTitle, isPresented: deleteIsShown, titleVisibility: .visible) {
            Button(L("削除", "Delete"), role: .destructive) {
                // 窓は押すと閉じて `pendingDelete` が空になるので、ID はここで取る
                let target = id
                let step = model.neighbor(of: target, step: 1) ?? model.neighbor(of: target, step: -1)
                Task { if await model.confirmDelete(target), target == id { move(to: step) } }
            }
            Button(L("キャンセル", "Cancel"), role: .cancel) { model.cancelDelete() }
        } message: {
            Text(AdminPhotoText.deleteMessage)
        }
        .confirmationDialog(AdminPhotoText.republishTitle, isPresented: republishIsShown, titleVisibility: .visible) {
            Button(L("公開に戻す", "Publish again")) {
                let target = id
                perform(advance: false) { await model.confirmRepublish(target) }
            }
            Button(L("キャンセル", "Cancel"), role: .cancel) { model.cancelRepublish() }
        } message: {
            Text(AdminPhotoText.republishMessage)
        }
    }

    private var deleteIsShown: Binding<Bool> {
        Binding(get: { model.pendingDelete?.id == id }, set: { if !$0 { model.cancelDelete() } })
    }

    private var republishIsShown: Binding<Bool> {
        Binding(get: { model.pendingRepublish?.id == id }, set: { if !$0 { model.cancelRepublish() } })
    }

    private func facts(_ row: AdminPhotoRow, _ context: AdminFilterContext) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            HStack(spacing: JPSpace.xs) {
                Text(AdminPhotoText.author(row.photo)).foregroundStyle(WebTheme.text2)
                if let time = RelativeTime.ago(row.photo.createdAt, now: context.now) {
                    Text(time).foregroundStyle(WebTheme.text3)
                }
            }
            .font(JPFont.footnote)
            Text(AdminPhotoText.stateLine(row))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .accessibilityIdentifier("admin.detail.state")
            let marks = AdminPhotoText.marks(row, context)
            if !marks.isEmpty {
                Text(marks.joined(separator: "、")).font(JPFont.footnote).foregroundStyle(WebTheme.accent)
            }
            if let place = row.photo.location, !place.isEmpty {
                Text(place).font(JPFont.footnote).foregroundStyle(WebTheme.text3)
            }
        }
    }

    private func failureRow(_ failure: AdminPhotosModel.Failure) -> some View {
        HStack(spacing: JPSpace.s) {
            Text(failure.message)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button { Task { await model.retry(failure) } } label: {
                Text(L("もう一度", "Try again")).jpOutlineButton(.inline)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("admin.detail.retry")
        }
    }

    // MARK: - 下に固定の操作

    @ViewBuilder
    private func actionBar(_ row: AdminPhotoRow, _ context: AdminFilterContext) -> some View {
        let isBusy = model.busy.contains(row.id)
        Group {
            if typeSize.isAccessibilitySize {
                VStack(spacing: JPSpace.xs) { buttons(row) }
            } else {
                HStack(spacing: JPSpace.xs) { buttons(row) }
            }
        }
        .jpBottomBar()
        .disabled(isBusy)
        .opacity(isBusy ? 0.5 : 1)
    }

    @ViewBuilder
    private func buttons(_ row: AdminPhotoRow) -> some View {
        if row.isPublic {
            Button { perform(advance: false) { await model.setFeatured(row.id, !row.featured) } } label: {
                Label(AdminText.feature, systemImage: row.featured ? "star.fill" : "star")
                    .jpOutlineButton(.regular, fullWidth: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.featured ? AdminText.unfeature : AdminText.feature)
            .accessibilityAddTraits(row.featured ? .isSelected : [])
            .accessibilityIdentifier("admin.detail.featured")
            Button { perform(advance: false) { await model.setPublished(row.id, false) } } label: {
                Text(AdminText.hide).jpOutlineButton(.regular, fullWidth: true)
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("8秒は元に戻せます", "You can undo for 8 seconds"))
            .accessibilityIdentifier("admin.detail.hide")
            if model.isPending(row) {
                Button { perform(advance: true) { model.markReviewed([row.id]) } } label: {
                    Text(AdminText.reviewed).jpPillButton(.primary, height: JPHeight.secondaryButton)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("admin.detail.reviewed")
            }
        } else if !row.published && !row.isRestricted {
            Button { model.requestRepublish(row.id) } label: {
                Text(L("公開に戻す", "Publish again")).jpPillButton(.primary, height: JPHeight.secondaryButton)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("admin.detail.republish")
        }
        Menu {
            Button(role: .destructive) { model.requestDelete(row.id) } label: {
                Label(L("削除", "Delete"), systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .overlay(Circle().strokeBorder(WebTheme.line, lineWidth: JPStroke.hairline))
        }
        .accessibilityLabel(AdminText.moreActions)
        .accessibilityHint(L("削除はここにあります。確認が出ます。削除すると元に戻せません", "Delete is here. It asks first, and can't be undone"))
        .accessibilityIdentifier("admin.detail.more")
    }
}
