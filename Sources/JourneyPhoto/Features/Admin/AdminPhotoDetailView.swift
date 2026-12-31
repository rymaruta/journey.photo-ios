import SwiftUI

/// 1枚の画面（管理者だけ）。写真は見るだけ。操作は**下に固定**する（長い題や大きな文字でも指が届く）。
///
/// 2026-12-18 判断（案 `iOS 管理画面案` の「1枚の画面」）:
/// - 下の帯: おすすめ、非公開、確認済み（確認待ちのとき・主）、そのほか「…」（削除はこの中だけ）
/// - **確認済みや非公開のあとは、今の一覧の次の写真へ進む**（なければ前の写真、それも無ければ一覧へ戻る）。
///   前後へは上の横向きの矢印のボタンで移る（画面の左端から払って戻る操作とぶつからないよう、払いは使わない）
/// - 失敗は管理トップが「もう一度」つきの知らせで出す（一覧からの操作と同じ）
/// - 削除は「…」→ 確認（取り消せないと書く）→ 一覧から外して8秒待つ。待つ間は知らせの「元に戻す」で取りやめられる
/// - 保存・共有・書き出し・長押しのメニューは置かない（他人の写真は、その人のもの）
/// - 2026-12-30: 写真の下に説明（4行まで。続きは「続きを読む」）とタグ。名前を押すとその人のプロフィール、
///   その人の初めての投稿には印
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
    }

    // MARK: - 前後へ

    private var previous: String? { model.neighbor(of: id, step: -1) }
    private var next: String? { model.neighbor(of: id, step: 1) }

    private var stepButtons: some View {
        HStack(spacing: 0) {
            Button { if let previous { id = previous } } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .disabled(previous == nil)
            .accessibilityLabel(AdminText.previousPhoto)
            Button { if let next { id = next } } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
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
                Text(AdminPhotoText.title(row.photo))
                    .font(JPFont.screenTitle)
                    .foregroundStyle(WebTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let text = AdminPhotoText.description(row.photo) { AdminPhotoDescription(text: text) }
                if let tags = AdminPhotoText.tags(row.photo) {
                    Text(verbatim: tags)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("admin.detail.tags")
                }
                facts(row, context)
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xxs)
            .padding(.bottom, JPSpace.m)
        }
        .id(row.id)
        .safeAreaInset(edge: .bottom) { actionBar(row, context) }
        .deleteConfirmation(.adminPhoto, isPresented: deleteIsShown) {
            // 窓は押すと閉じて `pendingDelete` が空になるので、ID はここで取る
            let target = id
            let step = model.neighbor(of: target, step: 1) ?? model.neighbor(of: target, step: -1)
            Task { if await model.confirmDelete(target), target == id { move(to: step) } }
        }
        .confirmationDialog(AdminPhotoText.republishTitle, isPresented: republishIsShown, titleVisibility: .visible) {
            Button(L("公開に戻す", "Publish again")) {
                let target = id
                perform(advance: false) { await model.confirmRepublish(target) }
            }
            Button(L("キャンセル", "Cancel"), role: .cancel) { model.cancelRepublish() }
        } message: {
            Text(AdminPhotoText.republishMessage(row))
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
            AdminPhotoAuthorLine(photo: row.photo, time: RelativeTime.ago(row.photo.createdAt, now: context.now),
                                 isFirstPost: model.isFirstPost(row.id))
            Text(AdminPhotoText.stateLine(row))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .accessibilityIdentifier("admin.detail.state")
            if let featured = AdminPhotoText.featuredLine(row, now: context.now, calendar: context.calendar) {
                Text(featured)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .accessibilityIdentifier("admin.detail.featuredAt")
            }
            let marks = AdminPhotoText.marks(row, context, omitsState: true)
            if !marks.isEmpty {
                Text(marks.joined(separator: "、")).font(JPFont.footnote).foregroundStyle(WebTheme.accent)
            }
            if let place = row.photo.location, !place.isEmpty {
                Text(place).font(JPFont.footnote).foregroundStyle(WebTheme.text3)
            }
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
            // ふだんは要らない（印が無かった頃に運営が隠した写真に付ける）ので、「…」の中に置く
            if row.mayBeHiddenByOwner && !row.isRestricted {
                // 「古い下書き」の一覧からは外れるので、ほかの操作と同じく次へ進む
                Button { perform(advance: false) { await model.setPublished(row.id, false) } } label: {
                    Label(AdminPhotoText.hideByOperator, systemImage: "eye.slash")
                }
                .accessibilityIdentifier("admin.detail.hideByOperator")
            }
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

/// 投稿した人の名前、時刻、「初めての投稿」。名前を押すとその人のプロフィールが開く（人が分からない写真は字だけ）。
/// 1行に収まらないとき（長い名前、大きな文字）は縦に並べる
private struct AdminPhotoAuthorLine: View {

    let photo: Photo
    let time: String?
    let isFirstPost: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: JPSpace.xs) { parts }
            VStack(alignment: .leading, spacing: JPSpace.xxs) { parts }
        }
        .font(JPFont.footnote)
    }

    @ViewBuilder
    private var parts: some View {
        if let userId = PhotoOwnership.ownerId(of: photo) {
            NavigationLink { UserProfileView(userId: userId) } label: {
                HStack(spacing: JPSpace.xxs) {
                    Text(verbatim: AdminPhotoText.author(photo)).foregroundStyle(WebTheme.text)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WebTheme.text3)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("プロフィールを開きます", "Opens the profile"))
            .accessibilityIdentifier("admin.detail.author")
        } else {
            Text(verbatim: AdminPhotoText.author(photo)).foregroundStyle(WebTheme.text2)
        }
        if let time { Text(time).foregroundStyle(WebTheme.text3) }
        if isFirstPost {
            Text(AdminPhotoText.firstPost)
                .foregroundStyle(WebTheme.accent)
                .accessibilityIdentifier("admin.detail.firstPost")
        }
    }
}

/// 写真の説明。4行を超えるときだけ「続きを読む」を出す。
/// 🔴 利用者の原文なので**文字としてだけ出す**（`Text(verbatim:)`。リンクや書式にしない）
private struct AdminPhotoDescription: View {

    let text: String
    @State private var expanded = false
    /// 全部の高さと、いま出している高さ（同じ幅で測る）
    @State private var fullHeight: CGFloat = 0
    @State private var shownHeight: CGFloat = 0

    private static let lines = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            label
                .lineLimit(expanded ? nil : Self.lines)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shownHeight = $0 }
                .background(alignment: .top) {
                    // 高さを測るだけの写し。見せず、読み上げない
                    label
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
                        .hidden()
                        .accessibilityHidden(true)
                }
                .accessibilityIdentifier("admin.detail.description")
            if !expanded, shownHeight > 0, fullHeight > shownHeight + 1 {
                Button { expanded = true } label: {
                    Text(AdminPhotoText.readMore)
                        .font(JPFont.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.text)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("admin.detail.readMore")
            }
        }
    }

    private var label: some View {
        Text(verbatim: text)
            .font(JPFont.body)
            .foregroundStyle(WebTheme.text2)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
