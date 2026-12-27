import SwiftUI

/// 管理画面の行き先（画面の押し込みに使う）
enum AdminRoute: Hashable {
    case review
    case detail(String)
    case activity
    case siteHero
    case feedback
    case reports
    case aiUsage
    case aiConfig
}

/// 管理画面のトップ（管理者だけ・設定の「管理画面」から）。
///
/// 2026-12-18 判断（案 `iOS 管理画面案` の第1段階）: 上に**今日やること**（確認待ちの写真、古い下書き）を置き、
/// 数（公開の写真、今日の投稿、下書き、おすすめ）は押すとその一覧へ行く。下の「確認を始める」で、確認待ちを1枚ずつ進める。
/// 投稿はアプリのふつうの画面から（Web の管理画面は 2026-12-21 に消した）。押す回数: 設定 → 管理画面の2回で数字に着き、「確認を始める」でもう1回で1枚目。
///
/// 入口の確かめは `AdminEntryGate`（端末の確認・確認の手段が無い端末は確かめずに入れる）。
/// 出すかどうかは `AuthStore.isAdmin`（設定の行）。**許すかどうかはいつもサーバー**で、管理者でなければ
/// 403 が返り、この画面は数字も入口も出さず「この機能は使えません」だけにする。
/// 数は読むだけの口（`GET /admin/photos`）から数える。読み込み中は骨組み、読めなければ「—」と「もう一度」（0 を出さない）。
/// 確認待ちは**この端末が覚えた位置**から数える（運営が2人いると端末ごとに別の数になる）。他人の写真は見るだけ
struct AdminHomeView: View {

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore

    var body: some View {
        // 入るときに1回、Face ID かパスコードで確かめる（同じ起動の間は5分、確かめ直さない）。中身はそのあとで作る
        // （確かめる前に写真の一覧を読みに行かない）
        AdminEntryGateView {
            AdminHomeScreen(service: environment.adminPhotos, userId: auth.userId)
        }
    }
}

private struct AdminHomeScreen: View {

    @StateObject private var model: AdminPhotosModel
    @ToastSender private var toasts
    @State private var route: AdminRoute?

    init(service: any AdminPhotoServing, userId: String?) {
        _model = StateObject(wrappedValue: AdminPhotosModel(service: service, store: AdminDeviceStore(userId: userId)))
    }

    var body: some View {
        SettingsPage(AdminText.title) {
            if model.phase == .unavailable {
                AdminUnavailableView()
            } else {
                todo
                AdminNumbers(model: model) { filter in open(filter) }
                AdminTrendView(model: model) { day in
                    model.focus(day: day)
                    route = .review
                }
                entrances
                settings
            }
        }
        .safeAreaInset(edge: .bottom) { startBar }
        .refreshable { await model.load(force: true) }
        .task { await model.load() }
        .modifier(AdminNoticeToast(model: model))
        // 効いたことを手にも知らせる（成功は軽く、失敗は強く）。一覧と1枚の画面の操作もここで受ける
        .sensoryFeedback(.success, trigger: model.successTick)
        .sensoryFeedback(.error, trigger: model.failureTick)
        .onDisappear {
            // 子の画面へ進んだだけのときは続ける。管理画面を閉じたら、送る前の削除は取りやめる
            if route == nil, model.cancelWaitingDeletes() > 0 {
                toasts.show(AdminText.deleteCancelledOnLeave, kind: .success)
            }
        }
        .navigationDestination(item: $route) { route in
            switch route {
            case .review: AdminPhotoReviewView(model: model)
            case .detail(let id): AdminPhotoDetailView(model: model, photoId: id)
            case .activity: AdminActivityView(model: model)
            case .siteHero: SiteHeroAdminView()
            case .feedback: AdminFeedbackView()
            case .reports: AdminReportsView()
            case .aiUsage: AdminAiUsageView()
            case .aiConfig: AdminAiConfigView()
            }
        }
    }

    private func open(_ filter: AdminPhotoFilter) {
        model.query = ""
        model.select(filter)
        route = .review
    }

    private var todo: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(eyebrow: AdminText.todayHeader)
                .font(JPFont.eyebrow)
                .foregroundStyle(WebTheme.accent)
                .padding(.horizontal, JPSpace.xxs)
                .accessibilityAddTraits(.isHeader)
            AdminTodoCard(title: AdminText.pendingTitle, detail: AdminText.pendingDetail,
                          count: model.summary?.pending, phase: model.phase, tone: .brass,
                          id: "admin.todo.pending") { open(.pending) }
            if let stale = model.summary?.staleDrafts, stale > 0 {
                AdminTodoCard(title: AdminText.staleTitle, detail: AdminText.staleDetail(days: AdminPhotoFilter.staleDraftDays),
                              count: stale, phase: model.phase, tone: .calm,
                              id: "admin.todo.stale") { open(.staleDrafts) }
            }
            Text(AdminText.deviceNote)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, JPSpace.xxs)
        }
    }

    /// 下に固定する「確認を始める」。確認待ちが無いときは出さない（押すものが無い）
    @ViewBuilder
    private var startBar: some View {
        if let pending = model.summary?.pending, pending > 0, model.phase != .unavailable {
            Button {
                model.query = ""
                model.select(.pending)
                if let first = model.allRows().first { route = .detail(first.id) }
            } label: {
                Text(AdminText.start(pending)).jpPillButton(.accent)
            }
            .buttonStyle(.plain)
            .jpBottomBar()
            .accessibilityIdentifier("admin.start")
        }
    }

    private var entrances: some View {
        SettingsGroup(AdminText.entranceHeader) {
            Button { open(.latest) } label: {
                JPRowLabel(title: AdminText.review, detail: AdminText.reviewDetail)
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("admin.review")
            JPCardDivider()
            Button { route = .siteHero } label: {
                JPRowLabel(title: AdminText.siteHero, detail: AdminText.siteHeroDetail)
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("admin.siteHero")
            JPCardDivider()
            // 意見箱、通報、AI の使用量（読むだけ・件数は出さない）。1つの Group にして、ビルダーの子の上限（10）を越えない
            Group {
                Button { route = .feedback } label: {
                    JPRowLabel(title: AdminInboxText.feedbackTitle, detail: AdminInboxText.feedbackDetail)
                }
                .buttonStyle(JPRowButtonStyle())
                .accessibilityIdentifier("admin.feedback")
                JPCardDivider()
                Button { route = .reports } label: {
                    JPRowLabel(title: AdminInboxText.reportsTitle, detail: AdminInboxText.reportsDetail)
                }
                .buttonStyle(JPRowButtonStyle())
                .accessibilityIdentifier("admin.reports")
                JPCardDivider()
                Button { route = .aiUsage } label: {
                    JPRowLabel(title: AdminAiUsageText.title, detail: AdminAiUsageText.detail)
                }
                .buttonStyle(JPRowButtonStyle())
                .accessibilityIdentifier("admin.aiUsage")
            }
            JPCardDivider()
            Button { route = .activity } label: {
                JPRowLabel(title: AdminText.activity, detail: AdminText.activityDetail)
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("admin.activity")
        }
        // 2026-12-21 ひゃんさん承認: Web の管理画面を消したので「Web の管理を開く」の行も消した。管理はここだけ
    }

    /// 管理者が変えられる設定（2026-12-21「管理画面で設定できること増やしたいな！」。いまは AI の回数と金額だけ）
    private var settings: some View {
        SettingsGroup(AdminAiConfigText.settingsHeader) {
            Button { route = .aiConfig } label: {
                JPRowLabel(title: AdminAiConfigText.title, detail: AdminAiConfigText.detail)
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("admin.aiConfig")
        }
    }
}

/// 「今日やること」の札。左の太い線は真鍮（急ぎでない札は髪線の色）。数は大きく、押すとその一覧へ
private struct AdminTodoCard: View {

    enum Tone { case brass, calm }

    let title: String
    let detail: String
    let count: Int?
    let phase: AdminPhotosModel.Phase
    let tone: Tone
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: JPSpace.s) {
                number
                    .frame(minWidth: 44, alignment: .leading)
                VStack(alignment: .leading, spacing: JPSpace.xxs) {
                    Text(title)
                        .font(JPFont.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.text)
                    Text(detail)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: JPSpace.xs)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, JPSpace.s)
            .padding(.leading, JPSpace.m + 4)
            .padding(.trailing, JPSpace.m)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(WebTheme.card)
            .overlay(alignment: .leading) {
                Rectangle().fill(tone == .brass ? WebTheme.accent : WebTheme.line).frame(width: 4)
            }
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title)、\(numberText)")
        .accessibilityHint(detail)
        .accessibilityIdentifier(id)
    }

    private var numberText: String {
        if case .loaded = phase, let count { return count.formatted() }
        return phase == .loading ? L("読み込み中", "loading") : "—"
    }

    @ViewBuilder
    private var number: some View {
        if phase == .loading {
            RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.surface4).frame(width: 40, height: 28)
        } else if case .loaded = phase, let count {
            Text(count.formatted()).font(JPFont.figureLarge)
                .foregroundStyle(tone == .calm && count == 0 ? WebTheme.text3 : WebTheme.text)
        } else {
            Text("—").font(JPFont.figureLarge).foregroundStyle(WebTheme.text3)
        }
    }
}

/// 4つの数（公開の写真・今日の投稿・下書き・おすすめ）。押すとその一覧へ。読み込み中は骨組み、失敗は「—」と「もう一度」
private struct AdminNumbers: View {

    @ObservedObject var model: AdminPhotosModel
    let open: (AdminPhotoFilter) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// 大きな文字のときは1列（数字が切れない）
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: JPSpace.xs), count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            LazyVGrid(columns: columns, spacing: JPSpace.xs) {
                ForEach(AdminNumberKind.allCases, id: \.self) { kind in
                    AdminNumberTile(kind: kind, phase: model.phase, summary: model.summary) { open(kind.filter) }
                }
            }
            if case .failed(let message) = model.phase {
                // 数を「0」と見せない。何が起きたかと「もう一度」をその場に出す
                HStack(spacing: JPSpace.s) {
                    Text(message)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button { Task { await model.load(force: true) } } label: {
                        Text(L("もう一度", "Try again")).jpOutlineButton(.inline)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("admin.retry")
                }
                .padding(.horizontal, JPSpace.xxs)
            }
        }
    }
}

enum AdminNumberKind: CaseIterable {
    case published, today, drafts, featured

    var title: String {
        switch self {
        case .published: return L("公開の写真", "Public photos")
        case .today: return L("今日の投稿", "Posted today")
        case .drafts: return L("下書き", "Drafts")
        case .featured: return L("おすすめ", "Featured")
        }
    }

    /// 押したときに開く一覧
    var filter: AdminPhotoFilter {
        switch self {
        case .published: return .latest
        case .today: return .today
        case .drafts: return .drafts
        case .featured: return .featured
        }
    }

    func value(_ summary: AdminSummary) -> Int {
        switch self {
        case .published: return summary.published
        case .today: return summary.today
        case .drafts: return summary.drafts
        case .featured: return summary.featured
        }
    }
}

private struct AdminNumberTile: View {

    let kind: AdminNumberKind
    let phase: AdminPhotosModel.Phase
    let summary: AdminSummary?
    let action: () -> Void

    /// 読み込み中でも枠の高さは変えない（数が入って下が押し下げられない）
    private var numberText: String {
        if let summary { return kind.value(summary).formatted() }
        return "—"
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                Text(kind.title)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                if case .loading = phase {
                    RoundedRectangle(cornerRadius: JPRadius.xs)
                        .fill(WebTheme.surface4)
                        .frame(width: 56, height: 28)
                        .accessibilityHidden(true)
                } else {
                    Text(numberText)
                        .font(JPFont.figureLarge)
                        .foregroundStyle(WebTheme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .padding(.horizontal, JPSpace.m)
            .padding(.vertical, JPSpace.s)
            .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.l))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phase == .loading ? "\(kind.title)、\(L("読み込み中", "loading"))" : "\(kind.title)、\(numberText)")
        .accessibilityHint(L("一覧を開きます", "Opens the list"))
        .accessibilityIdentifier("admin.number.\(kind)")
    }
}

/// 操作の結果を知らせに出す。戻せる操作は「元に戻す」を添える（8秒・削除の待ちも8秒）。
/// 管理トップが1か所だけで受ける（一覧や1枚の画面が重なって開いていても、知らせは1回）
struct AdminNoticeToast: ViewModifier {
    @ObservedObject var model: AdminPhotosModel
    @ToastSender private var toasts

    func body(content: Content) -> some View {
        content.onChange(of: model.notice) { _, notice in
            guard notice != nil, let taken = model.takeNotice() else { return }
            if let failure = taken.retry {
                // 失敗は「もう一度」つき
                toasts.show(taken.text, kind: .failure, actionTitle: L("もう一度", "Try again")) {
                    Task { await model.retry(failure) }
                }
                return
            }
            let undo = taken.undo.map { action -> ToastCenter.Undo in
                // 削除の取りやめは送るまでの8秒だけ効く。ほかは後からでも戻せる
                var limit: TimeInterval?
                if case .cancelDelete = action { limit = taken.seconds }
                return ToastCenter.Undo(title: L("元に戻す", "Undo"), failure: AdminText.undoFailure(action), limit: limit) {
                    await model.undo(action)
                }
            }
            toasts.show(taken.text, kind: taken.isFailure ? .failure : .success, seconds: taken.seconds, undo: undo)
        }
    }
}

/// 権限が無いときの画面。**サーバーの文も数も出さない**
struct AdminUnavailableView: View {
    var body: some View {
        EmptyState(icon: JPStateIcon.failed, title: AdminAccess.unavailableTitle, message: AdminAccess.unavailableMessage)
            .accessibilityIdentifier("admin.unavailable")
    }
}

/// 管理画面の文言（試験で名前を確かめるため、ここに置く）
enum AdminText {
    /// 設定の行の名前と、開いた画面の題
    static var title: String { L("管理画面", "Admin") }
    /// 設定の行の下の一行
    static var settingsDetail: String { L("確認待ち、写真の確認、トップの写真", "To review, photos, top photo") }
    static var todayHeader: String { L("今日やること", "To do today") }
    static var pendingTitle: String { L("確認待ちの写真", "Photos to review") }
    static var pendingDetail: String { L("この端末で最後に確認したあとの、新しい投稿", "New posts since you last reviewed on this device") }
    static var staleTitle: String { L("古い下書き", "Old drafts") }
    static func staleDetail(days: Int) -> String {
        L("\(days)日以上、持ち主がそのままにしています", "Left untouched by the owner for \(days) days or more")
    }
    /// 確認待ちの数え方の注記（運営が2人いるときの見え方）
    static var deviceNote: String {
        L("確認待ちは、この端末で最後に確認した所から数えています。運営が2人いると、端末ごとに別の数になります。",
          "To review is counted from where you last reviewed on this device. With two admins, each device shows its own count.")
    }
    static func start(_ count: Int) -> String { L("確認を始める（\(count)）", "Start reviewing (\(count))") }
    static var previousPhoto: String { L("前の写真", "Previous photo") }
    static var nextPhoto: String { L("次の写真", "Next photo") }
    static var moreActions: String { L("そのほかの操作", "More actions") }
    /// 読み込めなかった写真（トップの推移と一覧で同じ文）。数に入っていないことを言う
    static func unreadablePhotos(_ count: Int) -> String {
        L("読み込めなかった写真が\(count)枚あり、数に入っていません",
          "\(Plural.count(count, "photo")) couldn't be loaded and aren't counted")
    }
    static var viewOnly: String { L("写真は見るだけです（保存や共有はできません）", "Photos are view-only (no saving or sharing)") }
    static var activityEmpty: String { L("まだ操作の記録はありません", "No actions yet") }
    static var activityEmptyHint: String { L("確認済み、非公開、おすすめ、削除をすると、ここに残ります", "Reviews, hides, features and deletes show up here") }
    static var activityNote: String {
        L("この端末だけに残る記録です。写真の ID と時刻と操作だけで、題や人の名前は入りません。サーバーには送りません。",
          "Kept on this device only: photo ID, time and action. No titles or names. Never sent to the server.")
    }
    static var activityClear: String { L("記録を消す", "Clear the record") }
    static var entranceHeader: String { L("道具", "Tools") }
    static var deleteCancelledOnLeave: String {
        L("画面を閉じたので、送る前の削除を取りやめました", "Closed the screen, so the pending deletion was cancelled")
    }
    /// 「元に戻す」が効かなかったときの文。確認済みは端末の中だけなので、通信の文は合わない
    static func undoFailure(_ undo: AdminUndo) -> String {
        if case .unreview = undo {
            return L("確認の位置が進んだため、元に戻せませんでした", "The review position has moved on, so it couldn't be undone")
        }
        return L("元に戻せませんでした。電波の届く所でもう一度お試しください",
                 "Couldn\u{2019}t undo. Try again where you have a signal.")
    }
    // 写真の確認
    static var reviewed: String { L("確認済み", "Reviewed") }
    static var hide: String { L("非公開", "Make private") }
    static var feature: String { L("おすすめ", "Feature") }
    static var unfeature: String { L("おすすめを外す", "Unfeature") }
    static var select: String { L("選ぶ", "Select") }
    static var done: String { L("終わる", "Done") }
    static func selecting(_ count: Int) -> String { L("\(count)枚を選んでいます", "\(Plural.count(count, "photo")) selected") }
    static var selectingHint: String { L("確認済み、非公開、おすすめをまとめてできます。削除はまとめてできません", "Review, hide or feature in bulk. Delete isn't available in bulk") }
    static var searchPlaceholder: String { L("投稿者、題、場所、タグで探す", "Search author, title, place, tag") }
    static var noMatchTitle: String { L("見つかりません", "No matches") }
    static func noMatch(_ query: String) -> String { L("「\(query)」に合う写真はありません", "No photos match \"\(query)\"") }
    static var review: String { L("写真の確認", "Photo review") }
    static var reviewDetail: String { L("新しい順に見て、非公開やおすすめにする", "Browse newest first, hide or feature") }
    /// Web のトップに大きく出す写真を決める（アプリの中の画面・`SiteHeroAdminView`）
    static var siteHero: String { L("Web のトップの写真", "Website top photo") }
    static var siteHeroDetail: String { L("固定かランダムかを選ぶ", "Pick one photo or shuffle") }
    static var activity: String { L("最近の操作", "Recent actions") }
    static var activityDetail: String { L("この端末の記録（20件まで）", "Kept on this device (up to 20)") }
    /// Web の /admin を開く。アプリの外へ出ることと、何をする所か（アップロードなど）を言う
}
