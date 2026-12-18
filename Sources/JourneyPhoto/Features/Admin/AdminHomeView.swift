import SwiftUI

/// 管理画面のトップ（管理者だけ・設定の「管理画面」から）。
///
/// 2026-12-18 判断（案 `iOS 管理画面案` の第1段階）: 前は「Web のトップの写真」と「写真の管理（Web）」の2行だけで、
/// 写真の管理は Safari で Web を開いていた。**公開の写真・今日の投稿・下書き・おすすめの数**を上に出し、
/// 写真の確認（非公開・おすすめ・削除）とトップの大きな写真をアプリの中で触れるようにした。
/// アップロードは Web に残す（押す回数: 設定 → 管理画面 の2回で数字と入口に着く）。
///
/// 出すかどうかは `AuthStore.isAdmin`（設定の行）。**許すかどうかはいつもサーバー**で、管理者でなければ
/// 403 が返り、この画面は数字も入口も出さず「この機能は使えません」だけにする。
/// 数は読むだけの口（`GET /admin/photos`）から数える。読み込み中は骨組み、読めなければ「—」と「もう一度」
/// （0 を出さない）。他人の写真は見るだけで、保存・共有・書き出しは置かない
struct AdminHomeView: View {

    @EnvironmentObject private var environment: AppEnvironment

    var body: some View {
        AdminHomeScreen(service: environment.adminPhotos)
    }
}

private struct AdminHomeScreen: View {

    @StateObject private var model: AdminPhotosModel
    @Environment(\.openURL) private var openURL

    init(service: any AdminPhotoServing) {
        _model = StateObject(wrappedValue: AdminPhotosModel(service: service))
    }

    var body: some View {
        SettingsPage(AdminText.title) {
            if model.phase == .unavailable {
                AdminUnavailableView()
            } else {
                AdminNumbers(phase: model.phase) { Task { await model.load(force: true) } }
                entrances
            }
        }
        .refreshable { await model.load(force: true) }
        .task { await model.load() }
    }

    private var entrances: some View {
        SettingsGroup(AdminText.entranceHeader) {
            NavigationLink { AdminPhotoReviewView(model: model) } label: {
                JPRowLabel(title: AdminText.review, detail: AdminText.reviewDetail)
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("admin.review")
            JPCardDivider()
            NavigationLink { SiteHeroAdminView() } label: {
                JPRowLabel(title: AdminText.siteHero, detail: AdminText.siteHeroDetail)
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("admin.siteHero")
            JPCardDivider()
            // アップロードは Web に残す（アプリの外へ出るので ↗）
            Button {
                openURL(AppConfig.siteBaseURL.appendingPathComponent("admin"))
            } label: {
                JPRowLabel(title: AdminText.web, detail: AdminText.webDetail, external: true)
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityHint(L("Web の管理画面を開きます", "Opens the admin page on the web"))
            .accessibilityIdentifier("admin.web")
        }
    }
}

/// 4つの数（公開の写真・今日の投稿・下書き・おすすめ）。読み込み中は骨組み、失敗は「—」と「もう一度」
private struct AdminNumbers: View {

    let phase: AdminPhotosModel.Phase
    let retry: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    /// 大きな文字のときは1列（数字が切れない）
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: JPSpace.xs), count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            LazyVGrid(columns: columns, spacing: JPSpace.xs) {
                ForEach(AdminNumberKind.allCases, id: \.self) { kind in
                    AdminNumberTile(kind: kind, phase: phase)
                }
            }
            if case .failed(let message) = phase {
                // 数を「0」と見せない。何が起きたかと「もう一度」をその場に出す
                HStack(spacing: JPSpace.s) {
                    Text(message)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button(action: retry) {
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

    /// 読み込み中でも枠の高さは変えない（数が入って下が押し下げられない）
    private var numberText: String {
        if case .loaded(let book) = phase { return kind.value(book.summary()).formatted() }
        return "—"
    }

    var body: some View {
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phase == .loading ? "\(kind.title)、\(L("読み込み中", "loading"))" : "\(kind.title)、\(numberText)")
        .accessibilityIdentifier("admin.number.\(kind)")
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
    static var settingsDetail: String { L("写真の確認、トップの写真", "Photo review, top photo") }
    static var entranceHeader: String { L("入口", "Tools") }
    static var review: String { L("写真の確認", "Photo review") }
    static var reviewDetail: String { L("新しい順に見て、非公開やおすすめにする", "Browse newest first, hide or feature") }
    /// Web のトップに大きく出す写真を決める（アプリの中の画面・`SiteHeroAdminView`）
    static var siteHero: String { L("Web のトップの写真", "Website top photo") }
    static var siteHeroDetail: String { L("固定かランダムかを選ぶ", "Pick one photo or shuffle") }
    /// Web の /admin を開く。アプリの外へ出ることと、何をする所か（アップロードなど）を言う
    static var web: String { L("Web の管理を開く", "Open admin on the web") }
    static var webDetail: String { L("アップロードなど", "Uploads and more") }
}
