import SwiftUI

/// 写真の確認（管理者だけ）。新着・下書き・おすすめで絞り、1枚を開いて非公開・おすすめ・削除をする。
///
/// 2026-12-18 判断（案 `iOS 管理画面案` の「写真の確認」）: Web の `/admin` の一覧と同じことをアプリの中で。
/// **他人の写真は見るだけ**——保存・共有・書き出し・編集は置かない（CLAUDE.md「他人の写真は、その人のもの」）。
/// 運営の仕事として残すのは、非公開にする・おすすめに出す／外す・削除の3つだけ。
/// 一覧は管理トップが読んだ値を使う（`AdminPhotosModel`）。引いて更新で読み直す
struct AdminPhotoReviewView: View {

    @ObservedObject var model: AdminPhotosModel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                Text(AdminText.review)
                    .font(JPFont.display(SettingsLayout.titleSize, relativeTo: .largeTitle))
                    .foregroundStyle(WebTheme.text)
                    .accessibilityAddTraits(.isHeader)
                content
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xxs)
            .padding(.bottom, JPSpace.emptyTop)
        }
        .webScreen()
        .navigationTitle(AdminText.review)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
        }
        .refreshable { await model.load(force: true) }
        .task { await model.load() }
        .modifier(AdminNoticeToast(model: model))
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            JPLoadingState(kind: .places)
        case .unavailable:
            AdminUnavailableView()
        case .failed(let message):
            ErrorBanner(title: L("写真を読み込めませんでした", "Couldn't load photos"), message: message) {
                Task { await model.load(force: true) }
            }
        case .loaded(let book):
            chips(book)
            let page = model.visibleRows()
            if page.rows.isEmpty {
                EmptyState(title: model.filter.emptyText,
                           message: L("引いて、最新の状態に更新できます", "Pull down to refresh."))
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(page.rows) { row in
                        NavigationLink { AdminPhotoDetailView(model: model, photoId: row.id) } label: {
                            AdminPhotoRowView(row: row)
                        }
                        .buttonStyle(JPRowButtonStyle())
                        .accessibilityIdentifier("admin.review.row")
                        .onAppear {
                            // 最後の行が見えたら続きを足す（1回に 60 行・全件を一度に組まない）
                            if page.hasMore, row.id == page.rows.last?.id { model.showMore() }
                        }
                        JPCardDivider()
                    }
                }
            }
            if book.dropped > 0 {
                Text(L("形が読めなかった写真が\(book.dropped)枚あります", "\(Plural.count(book.dropped, "photo")) couldn't be read"))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
            }
        }
    }

    @ViewBuilder
    private func chips(_ book: AdminPhotoBook) -> some View {
        // 大きな文字のときは縦に並べる（3つの札が横に詰まらない）
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: JPSpace.xs) { chipButtons(book) }
        } else {
            HStack(spacing: JPSpace.xs) { chipButtons(book) }
                .padding(.vertical, -PillChip.tapSlack)
        }
    }

    private func chipButtons(_ book: AdminPhotoBook) -> some View {
        ForEach(AdminPhotoFilter.allCases, id: \.self) { filter in
            PillChip(title: filter.title, count: book.count(for: filter), selected: model.filter == filter) {
                model.select(filter)
            }
        }
    }
}

/// 一覧の1行。写真（44）・題・投稿した人と時刻・状態の札
private struct AdminPhotoRowView: View {

    let row: AdminPhotoRow
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: JPSpace.s) {
            Color.clear
                .frame(width: 44, height: 44)
                .overlay { RemoteImage(url: row.photo.gridImageURL) }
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
                    if let time = RelativeTime.ago(row.photo.createdAt) {
                        Text(time).foregroundStyle(WebTheme.text3).lineLimit(1)
                    }
                }
                .font(JPFont.caption)
                if typeSize.isAccessibilitySize, let status = AdminPhotoText.status(row) {
                    Text(status).font(JPFont.caption).foregroundStyle(WebTheme.text2)
                }
            }
            Spacer(minLength: JPSpace.xs)
            // 大きな文字のときは札を出さず、読み上げと下の文に任せる（行が横に詰まらない）
            if !typeSize.isAccessibilitySize, let status = AdminPhotoText.status(row) {
                Text(status)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text2)
                    .padding(.horizontal, JPSpace.xs)
                    .padding(.vertical, 2)
                    .overlay(Capsule().strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.text3)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AdminPhotoText.rowLabel(row))
        .accessibilityHint(L("開いて、非公開やおすすめにします", "Opens to hide or feature this photo"))
    }
}

/// 1枚の画面。写真は見るだけ。操作は 公開／おすすめ／削除
struct AdminPhotoDetailView: View {

    @ObservedObject var model: AdminPhotosModel
    let photoId: String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let row = model.row(photoId) {
                detail(row)
            } else {
                // 消した・もう無い。一覧へ戻る
                Color.clear.onAppear { dismiss() }
            }
        }
        .webScreen()
        .navigationTitle(AdminText.review)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(AdminNoticeToast(model: model))
        .onDisappear { if model.failure?.id == photoId { model.clearFailure() } }
        // 効いたことを手にも知らせる（成功は軽く、失敗は強く）
        .sensoryFeedback(.success, trigger: model.successTick)
        .sensoryFeedback(.error, trigger: model.failureTick)
    }

    private func detail(_ row: AdminPhotoRow) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                Text(AdminPhotoText.title(row.photo))
                    .font(JPFont.screenTitle)
                    .foregroundStyle(WebTheme.text)
                    .accessibilityAddTraits(.isHeader)
                // **見るだけ**: 長押しの保存・共有の道を付けない
                Color.clear
                    .aspectRatio(row.photo.aspectRatio ?? 4.0 / 3.0, contentMode: .fit)
                    .overlay { RemoteImage(url: row.photo.detailImageURL, contentMode: .fit) }
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
                    .accessibilityLabel(row.photo.accessibilityText)
                facts(row)
                if let failure = model.failure, failure.id == row.id {
                    failureRow(failure)
                }
                actions(row)
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xxs)
            .padding(.bottom, JPSpace.emptyTop)
        }
        .confirmationDialog(AdminPhotoText.deleteTitle, isPresented: deleteIsShown, titleVisibility: .visible) {
            Button(L("削除", "Delete"), role: .destructive) {
                // 消せたら一覧から行が無くなり、この画面は自分で閉じる（上の `Color.clear`）。
                // 窓は押すと閉じて `pendingDelete` が空になるので、ID はここで取る
                let id = photoId
                Task { await model.confirmDelete(id) }
            }
            Button(L("キャンセル", "Cancel"), role: .cancel) { model.cancelDelete() }
        } message: {
            Text(AdminPhotoText.deleteMessage)
        }
        .confirmationDialog(AdminPhotoText.republishTitle, isPresented: republishIsShown, titleVisibility: .visible) {
            Button(L("公開に戻す", "Publish again")) {
                let id = photoId
                Task { await model.confirmRepublish(id) }
            }
            Button(L("キャンセル", "Cancel"), role: .cancel) { model.cancelRepublish() }
        } message: {
            Text(AdminPhotoText.republishMessage)
        }
    }

    private var deleteIsShown: Binding<Bool> {
        Binding(get: { model.pendingDelete?.id == photoId }, set: { if !$0 { model.cancelDelete() } })
    }

    private var republishIsShown: Binding<Bool> {
        Binding(get: { model.pendingRepublish?.id == photoId }, set: { if !$0 { model.cancelRepublish() } })
    }

    private func facts(_ row: AdminPhotoRow) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            HStack(spacing: JPSpace.xs) {
                Text(AdminPhotoText.author(row.photo)).foregroundStyle(WebTheme.text2)
                if let time = RelativeTime.ago(row.photo.createdAt) {
                    Text(time).foregroundStyle(WebTheme.text3)
                }
            }
            .font(JPFont.footnote)
            Text(AdminPhotoText.stateLine(row))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .accessibilityIdentifier("admin.detail.state")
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

    @ViewBuilder
    private func actions(_ row: AdminPhotoRow) -> some View {
        let isBusy = model.busy.contains(row.id)
        VStack(spacing: JPSpace.xs) {
            if row.isPublic {
                // 写真のある画面の主ボタンは白
                Button { Task { await model.setFeatured(row.id, !row.featured) } } label: {
                    Text(row.featured ? L("おすすめから外す", "Remove from featured") : L("おすすめに出す", "Add to featured"))
                        .jpPillButton(.primary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("admin.detail.featured")
                Button { Task { await model.setPublished(row.id, false) } } label: {
                    Text(L("非公開にする", "Make private")).jpPillButton(.outline)
                }
                .buttonStyle(.plain)
                .accessibilityHint(L("元に戻せます", "You can undo this"))
                .accessibilityIdentifier("admin.detail.hide")
            } else if !row.published && !row.isRestricted {
                Button { model.requestRepublish(row.id) } label: {
                    Text(L("公開に戻す", "Publish again")).jpPillButton(.outline)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("admin.detail.republish")
            }
            Button { model.requestDelete(row.id) } label: {
                Text(L("削除", "Delete")).jpOutlineButton(tone: .danger, fullWidth: true)
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("確認が出ます。削除すると元に戻せません", "Asks first. Deleting can't be undone"))
            .accessibilityIdentifier("admin.detail.delete")
        }
        .disabled(isBusy)
        .opacity(isBusy ? 0.5 : 1)
    }
}

/// 操作の結果を知らせに出す（成功の一言・読み直しの失敗）
private struct AdminNoticeToast: ViewModifier {
    @ObservedObject var model: AdminPhotosModel
    @ToastSender private var toasts

    func body(content: Content) -> some View {
        content.onChange(of: model.notice) { _, notice in
            // 一覧と1枚の画面が同時に開いていても、最初の1つだけが取り出して出す
            guard notice != nil, let taken = model.takeNotice() else { return }
            toasts.show(taken.text, kind: taken.isFailure ? .failure : .success)
        }
    }
}

/// 画面の文（試験で確かめる）
enum AdminPhotoText {
    static func title(_ photo: Photo) -> String {
        let title = photo.displayTitle
        return title.isEmpty ? L("題のない写真", "Untitled photo") : title
    }

    /// 投稿した人の名前。ID は出さない
    static func author(_ photo: Photo) -> String {
        let name = (photo.displayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? L("名前なし", "No name") : name
    }

    /// 一覧の右の札。公開で印の無い写真は何も出さない
    static func status(_ row: AdminPhotoRow) -> String? {
        if !row.published { return L("非公開", "Private") }
        if row.featured { return L("おすすめ", "Featured") }
        return nil
    }

    /// 1枚の画面の「いまの状態」の一行
    static func stateLine(_ row: AdminPhotoRow) -> String {
        if !row.published { return L("非公開（下書き）", "Private (draft)") }
        return row.featured ? L("公開、おすすめに出しています", "Public, featured") : L("公開", "Public")
    }

    /// 一覧の1行の読み上げ（題、投稿した人、時刻、状態を続けて）
    static func rowLabel(_ row: AdminPhotoRow, now: Date = Date()) -> String {
        [title(row.photo), author(row.photo), RelativeTime.ago(row.photo.createdAt, now: now), status(row)]
            .compactMap { $0 }.joined(separator: "、")
    }

    static var deleteTitle: String { L("この写真を削除しますか", "Delete this photo?") }
    static var deleteMessage: String {
        L("投稿した人の画面からも消えます。元に戻せません。", "It will also disappear from the owner's account. This can't be undone.")
    }
    static var republishTitle: String { L("この写真を公開に戻しますか", "Publish this photo again?") }
    static var republishMessage: String {
        L("持ち主が下書きにしていた写真は、みんなに見えるようになります。", "If the owner kept it as a draft, everyone will be able to see it.")
    }
}
