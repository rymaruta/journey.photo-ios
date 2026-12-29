import SwiftUI
// Linux では `URLCache` が別モジュールに居る（iOS では何も起きない）
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 設定。**審査で必要な導線をここに集める**
/// （規約・プライバシー・ブロック一覧・退会・問い合わせ）。
struct SettingsView: View {

    @EnvironmentObject private var auth: AuthStore
    /// ログアウトで宛先を外す（`push.signingOut`）。入切は `PushSettingsGroup`
    @EnvironmentObject private var push: PushCenter
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var pass: PassStore
    /// 旅のトランクの口が在るか（無い間は行を出さない・メニューと同じ）と、入口の数（2026-10-18）
    @ObservedObject private var trunkAvailability = TrunkAvailability.shared
    @ObservedObject private var trunkEntry = TrunkEntryStore.shared
    /// 自分のプロフィール（頭のアカウントの札・Pro の節の中身）の読み込みの段。
    /// マイページで読んだものを渡されれば、開いたときからそろう（2026-12-10 判断・設定の案 A）
    @State private var profileLoad: SettingsProfileLoad
    /// 「もう一度試す」で読み直している最中
    @State private var isReloadingProfile = false
    private var myProfile: UserProfile? { profileLoad.profile }

    /// - Parameter profile: 呼ぶ画面が読んであるプロフィール（マイページ）。無ければ開いてから読む
    init(profile: UserProfile? = nil) {
        _profileLoad = State(initialValue: profile.map { .loaded($0) } ?? .loading)
    }
    /// ログアウトの最中。宛先を外し終えるまで（最大20秒）二度押させず、進み具合を見せる
    /// （`DeleteAccountView.isWorking` と同じ形）
    /// 印は `AuthStore` の共有のもの（メニューから押した分とも1本にまとめる）
    private var isSigningOut: Bool { auth.isSigningOut }
    /// 「新しくなったこと」を開き直す（起動で出たものと同じ画面・2026-10-04）
    @State private var showWhatsNew = false
    /// 意見を送るシート（2026-11-11 札 #546）
    @State private var showFeedback = false
    /// 使い方（Web の /help）をアプリの中の Safari で開く（2026-11-12 札 #517・`HelpLink`）
    @State private var showHelp = false
    /// サインインの方法（サーバーが口を持つときだけ・`loadSigninMethods`）。nil なら「サインインの方法」の行を出さない
    @State private var signinMethods: [SigninMethod]?
    /// トランクを見せる（板 TrunkPrivacy・2026-10-18）。トランクの口がある人にだけ出す（`TrunkAvailability`）
    @StateObject private var trunkPrivacy = TrunkPrivacyModel()

    /// 「トランクを見せる」を出すか（口が読めたことがあり、いまの設定が読めたとき）
    /// サーバーが対応していない（`GET /user/trunk` に `showTrunk` の欄が無い）間は出さない（`TrunkState.supportsSharing`）
    private var showsTrunkPrivacy: Bool { trunkAvailability.isAvailable && trunkPrivacy.supported }

    private var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(short) (\(build))"
    }

    /// 最下部の1行
    private var versionLine: String { Self.versionLine(version: version, environment: AppConfig.environment) }

    /// 2026-11-30 判断: 接続先は **staging のときだけ**出す。利用者が見るのはいつも本番なので、「接続先 本番」は
    /// 意味の分からない言葉だった。確かめる人が staging の版を見分けられれば足りる
    nonisolated static func versionLine(version: String, environment: AppConfig.Environment) -> String {
        let base = L("バージョン \(version)", "Version \(version)")
        return environment == .staging ? base + "\u{2002}" + L("接続先 staging", "staging") : base
    }

    var body: some View {
        list
            // Pro の節のためのプロフィール。名前の横を決めた・購入した（`noteProfileChanged`）ら読み直す
            .task(id: auth.profileRevision) { await loadMyProfile() }
            .task(id: auth.userId) { await loadSigninMethods() }
            // 旅のトランクの行（メニューを開く前に設定へ来た人にも出す）と、トランクの見せる設定・わたしの乗車券の揃え。
            // 読むかはどちらも決まりのとおり（覚えている人は 6 時間に1回・`TrunkAvailabilityRule`・`TrunkEntryRule`）。
            // `GET /user/trunk` は入口の店（`TrunkEntryStore`）の1本にまとめる
            .task(id: auth.userId) {
                // 入っている人が替わったら、前の人の設定・見本の札を消してから読む
                trunkPrivacy.reset(for: auth.userId)
                await trunkAvailability.refresh(userId: auth.userId, service: environment.trunk)
                await trunkEntry.refresh(userId: auth.userId, available: trunkAvailability.isAvailable,
                                         service: environment.trunk)
                guard let userId = auth.userId, trunkAvailability.isAvailable else { return }
                await trunkPrivacy.load(userId: userId, service: environment.trunk, pass: pass.settings)
            }
    }

    private func loadMyProfile() async {
        guard auth.userId != nil else { return }
        let profiles = environment.profiles
        let fresh = try? await profiles.myProfile()
        profileLoad = SettingsProfileLoad.next(current: profileLoad, fresh: fresh)
    }

    /// 頭の札の「もう一度試す」
    private func reloadMyProfile() {
        guard !isReloadingProfile else { return }
        isReloadingProfile = true
        Task {
            defer { isReloadingProfile = false }
            await loadMyProfile()
        }
    }

    /// 端末に溜まっている画像の控え。**見えないものは消せない**ので数を出す
    @State private var cacheSize: String = SettingsView.formattedCacheSize()

    static func formattedCacheSize() -> String {
        let bytes = URLCache.shared.currentDiskUsage + URLCache.shared.currentMemoryUsage
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }

    /// **並びはアーティファクト 43 の「設定」**（2026-09-26）。左寄せの明朝の
    /// 大見出し、節ごとに角丸の札、行の説明は行の中の2行目、最下部に等幅の版。
    ///
    /// **v2（2026-10-14・板 Settings）**: 節の見出しを真鍮の眉ラベルに（`SettingsGroup`）、節の間を
    /// 物差しの「節と節の間」（`JPSpace.section`）に、行の絵を外した（Pro の行の Pro マークだけ残す）。
    /// アカウントの削除は名前ごと危険の色（`WebTheme.danger`）
    ///
    /// **2026-12-10 判断（設定の案 A・owner「推奨をさらにブラッシュアップしてから、それにしよう」）**: 並びの決まりは
    /// `SettingsOutline`（テストで見張る）。押す回数はどのやりたいことも増やさない。
    /// 1. アカウント（いま入っている自分・パスワードを変える・サインインの方法）。パスワードは 21 行目から 2 行目へ
    /// 2. 通知（プッシュ通知・朝焼けの前の晩。知らせの入切を全部ここに）。2026-11-18 判断（案 B7）の「通知を Pro の上に」のまま
    /// 3. Pro（買う・名前の横のバッジ・サポーター証）。予報と圏外の旅は「旅と写真」へ
    /// 4. 見せる相手（親しい友達・ブロックした人）——人を選ぶ所
    /// 5. プライバシー（すれちがい・検索・AI・トランク）——自分の情報が外へ出るかを決める所
    /// 6. 旅と写真（光と天気・構図一覧・データとストレージ・圏外で開ける旅）。構図一覧とデータは未ログインでも出す
    /// 7. ヘルプ（未ログインでも出す＝審査 1.2 の連絡先）
    /// 8. ログアウトとアカウントの削除を別々の札で。**同じ札に並べない**（押し間違い・確認なしで効くログアウト）。
    ///    危険の色は削除だけ。ログアウトは白い行のまま（メニューの `SiteMenuPlainRow(isQuiet:)` と同じく控えめ）
    ///
    /// **人によって出たり消えたりする行は、どれも節の最後に置く**（`SettingsOutline.conditional`）。ほかの行の位置が動かない
    ///
    /// 2026-11-12 判断（デザインの案 第10章）: 設定はオン・オフと決まりだけ。旅の道具は ≡ メニュー（`SiteMenuView`）
    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SettingsLayout.sectionSpacing) {
                Text(L("設定", "Settings"))
                    .font(JPFont.display(SettingsLayout.titleSize, relativeTo: .largeTitle))
                    .foregroundStyle(WebTheme.text)
                    .padding(.horizontal, JPSpace.xxs)
                    .accessibilityAddTraits(.isHeader)
                if auth.userId != nil {
                    accountSection
                    PushSettingsGroup(title: SettingsOutline.Part.notifications.title, profile: myProfile,
                                      profileLoading: profileLoad == .loading)
                    ProSettingsSection(profile: myProfile, isLoading: profileLoad == .loading)
                    audienceSection
                    privacySection
                }
                tripsSection
                helpSection
                if auth.userId != nil {
                    logoutSection
                    deleteSection
                }
                // 板の最下部の1行「バージョン [0.0.0]」。接続先は staging のときだけ（`versionLine`）
                Text(versionLine)
                    .font(JPFont.meta)
                    // 白 45% は黒地で 4.43:1 と文字の線（4.5:1）を割る。注記の text-3（v2 の #9A9A9A・黒地だけ）
                    .foregroundStyle(WebTheme.text3)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xxs)
            .padding(.bottom, JPSpace.emptyTop)
            // **ログアウトの途中は、ほかの行も押させない**（`DeleteAccountView` と同じ考え方）。
            // 退会・パスワード変更に進めると、ログアウトが先に終わって Cognito の
            // 呼び出しが落ち続けた。ログアウトの行の進み具合はそのまま出る
            .disabled(isSigningOut)
        }
        .webScreen()
        // 下の画面（データとストレージ）で一時保存した写真を消して戻ったら、行の値を読み直す
        .onAppear { cacheSize = Self.formattedCacheSize() }
        // 戻るボタンの文言（子の画面の「< 設定」）のために題は持つが、
        // **バーの中央には出さない**（板は左寄せの大見出しだけ）
        .navigationTitle(L("設定", "Settings"))
        // ログアウトの途中は戻らせない・シートも払わせない（戻って開き直すと門が新しくなり、
        // 二度押せる。`DeleteAccountView` と同じ2つ）
        // 設定から開いたときは履歴（新しい版が上・版ごとに区切りの見出し・2026-10-18 owner「過去の履歴を見れるようにしたい」）
        // 設定から読んでも、ホームの印（`WhatsNewHomeBadge`）を消す（札 #628）
        .sheet(isPresented: $showWhatsNew, onDismiss: { WhatsNewGate.shared.markSeen() }) {
            WhatsNewView(releases: WhatsNew.bundled(), mode: .history, primaryTitle: Labels.Common.close)
        }
        .sheet(isPresented: $showFeedback) { FeedbackSheet(screen: "settings") }
        .fullScreenCover(isPresented: $showHelp) {
            InAppSafariView(url: HelpLink.url)
                .ignoresSafeArea()
        }
        .navigationBarBackButtonHidden(isSigningOut)
        .sheetSwipeGuard(.busy(isSigningOut))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
        }
    }

    private func section<Content: View>(_ title: String?, @ViewBuilder content: () -> Content) -> some View {
        SettingsGroup(title) { content() }
    }

    /// アカウント（2026-12-10 判断・設定の案 A）: いちばん上に、いま入っている自分とパスワード。
    /// 前はヘルプの下の21行目にパスワードがあった。サインインの方法は出せるときだけ（節の最後）
    private var accountSection: some View {
        section(SettingsOutline.Part.account.title) {
            SettingsAccountRow(load: profileLoad, isRetrying: isReloadingProfile) { reloadMyProfile() }
            // パスワードをまだ決めていない人には出さない（いまのパスワードを答えられず行き止まりになる）
            if SigninMethod.canChangePassword(signinMethods) {
                JPCardDivider()
                NavigationLink { ChangePasswordView() } label: {
                    JPRowLabel(title: L("パスワードを変える", "Change password"))
                }
                .buttonStyle(JPRowButtonStyle())
                .accessibilityIdentifier("settings.password")
            }
            // 「サインインの方法」（札 #601・2026-11-23 owner）。🔴 サーバーが口を持つときだけ出す
            // （Apple のスタックを配っていない本番は道の無い 404 → 出さない・`SigninMethodsService.list`）
            if signinMethods != nil {
                JPCardDivider()
                NavigationLink { SigninMethodsView() } label: {
                    JPRowLabel(title: SigninMethodsText.title,
                               detail: L("メールアドレス、Apple、Google", "Email, Apple, Google"))
                }
                .buttonStyle(JPRowButtonStyle())
                .accessibilityIdentifier("settings.signinMethods")
            }
            // 管理画面（2026-12-16 ひゃんさん「入口はマイページの設定に管理画面というのを追加して」）。
            // 管理者だけ（`AuthStore.isAdmin`）。出し分けのある行なので節の最後（ほかの人の並びは動かない）
            if auth.isAdmin {
                JPCardDivider()
                NavigationLink { AdminHomeView() } label: {
                    JPRowLabel(title: AdminText.title, detail: AdminText.settingsDetail)
                }
                .buttonStyle(JPRowButtonStyle())
                .accessibilityIdentifier("settings.admin")
            }
        }
    }

    /// サインインの方法を読む（口の無いサーバー、読めなかった回は nil）
    private func loadSigninMethods() async {
        guard auth.userId != nil else { signinMethods = nil; return }
        let methods = (try? await environment.signinMethods.list()) ?? nil
        signinMethods = methods
    }

    /// 見せる相手（2026-12-10 判断・設定の案 A）: 人を選ぶ所。前の「公開範囲とプライバシー」の6行から分けた
    private var audienceSection: some View {
        section(SettingsOutline.Part.audience.title) {
            NavigationLink { CloseFriendsView() } label: {
                JPRowLabel(title: L("親しい友達", "Close friends"))
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("settings.closeFriends")
            JPCardDivider()
            NavigationLink { BlockedUsersView() } label: {
                JPRowLabel(title: L("ブロックした人", "Blocked people"))
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("settings.blocked")
        }
    }

    /// すれちがい乗車券（板 PassSettings の戻り先が設定・2026-10-16）。近くにいた人に届く機能なので「プライバシー」
    /// （すれちがい帳は ≡ メニューの「すれちがい乗車券」から）
    private var passRow: some View {
        NavigationLink { PassSettingsView() } label: {
            JPRowLabel(title: PassTicket.featureName,
                       detail: L("旅先で近くの人と乗車券を交換", "Swap tickets with people nearby"),
                       value: pass.settings.enabled ? pass.settings.mode.label : L("オフ", "Off"))
        }
        .buttonStyle(JPRowButtonStyle())
        .accessibilityIdentifier("settings.pass")
    }

    /// プライバシー（2026-12-10 判断・設定の案 A）: 自分の情報が外へ出るかを決める所。
    /// 「トランクを見せる」は出せる人だけなので節の最後（入切と長い見本は下の画面 `SettingsTrunkPrivacyPage`）
    private var privacySection: some View {
        section(SettingsOutline.Part.privacy.title) {
            passRow
            // 2026-11-11 owner 承認（#526）: Google などの検索に出さない（既定はオフ＝表示する）
            SearchHiddenSettingRow(profile: myProfile)
            // 2026-11-22 判断（審査 5.1.2(i)）: サーバーの AI への送信の同意を取り消す行（`AIServerConsent`）
            AIServerConsentSettingRow()
            // 撮影地を探すために写真を AI に見せる（2026-12-26）
            PhotoPlaceConsentSettingRow()
            if showsTrunkPrivacy {
                JPCardDivider()
                NavigationLink {
                    SettingsTrunkPrivacyPage(model: trunkPrivacy, profile: myProfile, userId: auth.userId)
                } label: {
                    JPRowLabel(title: L("トランクを見せる", "Show my trunk"),
                               detail: L("ほかの人からの見え方を決める", "Choose how others see it"),
                               value: SettingsOutline.onOff(trunkPrivacy.showTrunk))
                }
                .buttonStyle(JPRowButtonStyle())
                .accessibilityIdentifier("settings.trunkPrivacy")
            }
        }
    }

    /// 旅と写真（2026-12-10 判断・設定の案 A。前の「写真と撮影」に Pro の節から予報と圏外の旅を移した）。
    /// 構図一覧・データとストレージは未ログインでも出す。圏外で開ける旅は Pro か保存がある人だけなので節の最後。
    /// 構図一覧（構図の説明を読む頁）は残す（2026-11-12 判断）。カメラの中から説明の頁へ行く口はまだ無い
    private var tripsSection: some View {
        section(SettingsOutline.Part.trips.title) {
            if auth.userId != nil {
                LightForecastSettingsRow(profile: myProfile)
                JPCardDivider()
            }
            NavigationLink { CompositionCatalogView() } label: {
                JPRowLabel(title: CompositionCatalogText.title,
                           detail: L("構図の説明と配置図を見る", "Compositions and layouts"))
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("settings.compositionCatalog")
            JPCardDivider()
            // ホーム画面のアイコンを選ぶ（札 #902・誰でも・未ログインでも）
            AppIconSettingsRow()
            JPCardDivider()
            // **データとストレージ**（モック12）は下の画面へ。行の値は一時保存した写真の大きさ（見えないものは消せない）
            NavigationLink { SettingsStoragePage() } label: {
                JPRowLabel(title: SettingsOutline.storageTitle,
                           detail: SettingsStorageText.cacheTitle, value: cacheSize)
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("settings.storage")
            if auth.userId != nil {
                // Pro が切れても、保存した旅があれば出す（見る・消すは誰でも・板 72e）
                OfflineSavedSettingsRow(isPro: myProfile?.isPro ?? false)
            }
        }
    }

    // **規約・問い合わせは未ログインでも出す**（審査 1.2 の連絡先）
    // 2026-12-10 判断（設定の案 A）: アプリの外（Web の使い方・メールの問い合わせ）が開く行は ↗。
    // 並びは よく使う順（使い方・新しくなったこと・意見・問い合わせ）→ 規約
    private var helpSection: some View {
        section(SettingsOutline.Part.help.title) {
            // 使い方（2026-11-12 札 #517）。**節のいちばん上**・アプリの入口はここだけ（`HelpLink`）。未ログインでも出す
            Button { showHelp = true } label: {
                JPRowLabel(title: HelpLink.title, detail: HelpLink.detail, external: true)
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityHint(L("Web の使い方のページを開きます", "Opens the guide on the web"))
            .accessibilityIdentifier("settings.help")
            JPCardDivider()
            // 「新しくなったこと」はいつでも開き直せる（未ログインでも出す）
            Button { showWhatsNew = true } label: {
                JPRowLabel(title: L("新しくなったこと", "What\u{2019}s new"))
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("settings.whatsNew")
            // 意見を送る（2026-11-11 札 #546）。未ログインでも出す（ログインしていない人の口 `POST /feedback`）。
            // 押すとシートが開いてすぐ書ける（開く → 書く → 送る）
            JPCardDivider()
            Button { showFeedback = true } label: {
                JPRowLabel(title: L("意見を送る", "Send feedback"))
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("settings.feedback")
            if let contact = LegalConsent.contactURL {
                JPCardDivider()
                Link(destination: contact) {
                    JPRowLabel(title: L("問い合わせ", "Contact"), detail: L("メールで送ります", "Opens email"),
                               external: true)
                }
                .buttonStyle(JPRowButtonStyle())
                .accessibilityHint(L("メールを開きます", "Opens email"))
                .accessibilityIdentifier("settings.contact")
            }
            JPCardDivider()
            NavigationLink { LegalLinksView() } label: {
                JPRowLabel(title: L("利用規約とプライバシーポリシー", "Terms & Privacy"))
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("settings.legal")
        }
    }

    // **ログアウトは板に無いが残す。** 板ではメニュー（01d）にあり、
    // アプリもメニューに置いた（2026-09-26）。設定から抜けられる口も
    // 残しておく（ここを探す人がいる）。
    // 確認なしで効くので、**削除と同じ札に並べない**（押し間違い）。
    // 2026-10-18 判断: 最後（削除の上）に置く。色は白い行のまま——板の danger は削除・通報・エラー文だけで、
    // メニューでもログアウトは控えめな行（`SiteMenuPlainRow(isQuiet: true)`）
    private var logoutSection: some View {
        section(nil) {
            Button {
                // **門は押したその場で閉じる**（`startSigningOut` が共有の印を立てる）。
                // **通知の宛先は、ログアウトの前に外す。** あとだと認証が通らず、
                // 外せないまま次にこの端末を使う人へ前の人あての通知が飛ぶ
                auth.startSigningOut { await push.signingOut() }
            } label: {
                JPRowLabel(title: isSigningOut ? L("ログアウトしています…", "Signing out…") : Labels.Navigation.logout,
                           chevron: false)
                    .overlay(alignment: .trailing) {
                        if isSigningOut { ProgressView().padding(.trailing, 14) }
                    }
            }
            .buttonStyle(JPRowButtonStyle())
            .disabled(isSigningOut)
            .accessibilityIdentifier("settings.logout")
        }
    }

    /// アカウントの削除（いちばん下・ログアウトとは別の札）
    private var deleteSection: some View {
        section(nil) {
            // 板 v2: 名前ごと危険の色（#F0565A）・行き先があるので矢印あり（v1 はアイコンだけ赤・矢印なし）
            // Pro かどうか（定期購入の知らせ）を渡す。読めていなければ nil のまま＝知らせを出す
            NavigationLink { DeleteAccountView(profile: myProfile) } label: {
                SettingsActionLabel(title: L("アカウントの削除", "Delete account"), color: WebTheme.danger,
                                        chevron: true)
            }
            .buttonStyle(JPRowButtonStyle())
            .accessibilityIdentifier("settings.deleteAccount")
        }
    }
}

/// 設定のいちばん上の並び（2026-10-18 判断・owner「わかりやすいように整理して」。2026-12-10 に案 A へ組み直した）。
/// 画面（`SettingsView.list`）とテストが同じ並びを見る。`items` は行の目印（`accessibilityIdentifier`）で、
/// 出し分けのある行（サポーター証・トランクなど）も含めた**全部**。下の画面へ移した行は `subpages` に
enum SettingsOutline {

    enum Part: String, CaseIterable {
        /// 2026-12-10 判断（設定の案 A）: アカウント → 通知 → Pro → 見せる相手 → プライバシー → 旅と写真 → ヘルプ → 危ない操作
        case account, notifications, pro, audience, privacy, trips, help, danger

        /// 眉ラベル（危ない操作の札は見出しなし）。**大文字にしない**（`SettingsGroup`・2026-12-10）
        var title: String? {
            switch self {
            case .account: return L("アカウント", "Account")
            case .notifications: return L("通知", "Notifications")
            case .pro: return "Pro"
            case .audience: return L("見せる相手", "Who can see")
            case .privacy: return L("プライバシー", "Privacy")
            case .trips: return L("旅と写真", "Trips & photos")
            case .help: return L("ヘルプ", "Help")
            case .danger: return nil
            }
        }

        /// 節の中の行（上からの順）。ログインしていないときに出るのは `trips` の構図・データと `help` だけ
        var items: [String] {
            switch self {
            case .account: return ["settings.me", "settings.password", "settings.signinMethods", "settings.admin"]
            case .notifications: return ["settings.push", "settings.lightAlert"]
            case .pro: return ["settings.pro", "settings.nameSide", "settings.supporterCard"]
            case .audience: return ["settings.closeFriends", "settings.blocked"]
            case .privacy: return ["settings.pass", "settings.searchHidden", "settings.aiConsent",
                                    "settings.photoPlaceAI", "settings.trunkPrivacy"]
            case .trips: return ["settings.lightForecast", "settings.compositionCatalog", "settings.appIcon",
                                 "settings.storage", "settings.offlineTrips"]
            case .help: return ["settings.help", "settings.whatsNew", "settings.feedback", "settings.contact", "settings.legal"]
            case .danger: return ["settings.logout", "settings.deleteAccount"]
            }
        }
    }

    /// 人によって出たり消えたりする行（パスワードを決めている人・サーバーが対応しているとき・サポーターだけ・出せる人だけ・Pro か保存がある人だけ）。
    /// **どれも節の最後に置く**ので、出なくてもほかの行の位置は動かない（2026-12-10 判断・テストで見張る）
    static let conditional: Set<String> = ["settings.password", "settings.signinMethods", "settings.admin", "settings.supporterCard",
                                           "settings.trunkPrivacy", "settings.offlineTrips"]

    /// 下の画面へ移した行（行の目印 → その画面の中の目印）
    static let subpages: [String: [String]] = [
        "settings.admin": ["admin.review", "admin.siteHero", "admin.activity", "admin.web"],
        "settings.trunkPrivacy": ["settings.showTrunk", "settings.ticketInTrunk", "settings.showTrunk.preview"],
        "settings.storage": ["settings.cache", "settings.clearCache"],
    ]

    static var storageTitle: String { L("データとストレージ", "Data & storage") }

    /// 行の右の入切の値（色だけで状態を言わない・文字で言う）
    static func onOff(_ on: Bool) -> String { on ? L("オン", "On") : L("オフ", "Off") }
}

/// 設定の下の画面の入れ物（2026-10-18）。設定と同じ形: 左寄せの明朝の大見出し・節の間 32・黒地。
/// 戻るは左上の矢印（板: 題だけの画面にも左上の矢印）
struct SettingsPage<Content: View>: View {

    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SettingsLayout.sectionSpacing) {
                Text(title)
                    .font(JPFont.display(SettingsLayout.titleSize, relativeTo: .largeTitle))
                    .foregroundStyle(WebTheme.text)
                    .padding(.horizontal, JPSpace.xxs)
                    .accessibilityAddTraits(.isHeader)
                content
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xxs)
            .padding(.bottom, JPSpace.emptyTop)
        }
        .webScreen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
        }
    }
}

/// 「トランクを見せる」の画面（2026-10-18・設定のいちばん上から移した）。入切の2行と、ほかの人から見た姿の見本。
/// 中身は今までと同じ部品（`TrunkShowRow`・`TrunkPrivacyPreview`）。設定が読んだ同じ model を使う（読み直さない）
struct SettingsTrunkPrivacyPage: View {
    @ObservedObject var model: TrunkPrivacyModel
    let profile: UserProfile?
    let userId: String?

    @EnvironmentObject private var environment: AppEnvironment

    var body: some View {
        SettingsPage(L("トランクを見せる", "Show my trunk")) {
            SettingsGroup(nil) {
                TrunkShowRow(model: model, service: environment.trunk)
            }
            TrunkPrivacyPreview(model: model, profile: profile, userId: userId)
        }
    }
}

/// データとストレージ（モック12・2026-10-18 に下の画面へ）。一時保存した写真は端末に溜まる
///
/// 2026-12-10 判断（設定の案 A）: 「控え」をふだんの言葉「一時保存した写真」に。**消したら、消えたことがその場で分かる**:
/// 値が 0 になり、ボタンは「消しました」の薄い字で押せなくなる（前は値の数字だけが変わり、ボタンはそのまま押せた）
struct SettingsStoragePage: View {

    /// 端末に溜まっている一時保存した写真の大きさ。**見えないものは消せない**ので数を出す
    @State private var cacheSize: String = SettingsView.formattedCacheSize()
    /// この画面で消した（開き直すまで「消しました」）
    @State private var cleared = false

    var body: some View {
        SettingsPage(SettingsOutline.storageTitle) {
            SettingsGroup(nil) {
                JPRowLabel(title: SettingsStorageText.cacheTitle, detail: SettingsStorageText.cacheDetail,
                           value: cacheSize, chevron: false)
                    // 読み上げは「一時保存した写真、12 MB」を先に（説明は後ろのヒントへ）
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(SettingsStorageText.cacheTitle)
                    .accessibilityValue(cacheSize)
                    .accessibilityHint(SettingsStorageText.cacheDetail)
                    .accessibilityIdentifier("settings.cache")
                JPCardDivider()
                Button {
                    // **消すのは画像の一時保存だけ。** ログインの情報や
                    // 保存した写真の印（`FavoritesStore`）は消さない
                    URLCache.shared.removeAllCachedResponses()
                    // 縮めて展開した絵の控え（メモリの中・2026-10-28。人の顔の控えも）も一緒に空にする
                    DownsampledRemoteImage.removeAllMemory()
                    cacheSize = SettingsView.formattedCacheSize()
                    cleared = true
                } label: {
                    // 板 v2: 押すとその場で効く行は真鍮の字（黒地の札の上の手がかり）。消したあとは白 35% の「消しました」
                    SettingsActionLabel(title: SettingsStorageText.clearTitle(cleared: cleared),
                                        color: SettingsStorageText.clearColor(cleared: cleared))
                }
                .buttonStyle(JPRowButtonStyle())
                .disabled(cleared)
                .accessibilityIdentifier("settings.clearCache")
            }
        }
    }
}

/// データとストレージの言葉（テストで見張る）
enum SettingsStorageText {
    static var cacheTitle: String { L("一時保存した写真", "Temporarily saved photos") }
    static var cacheDetail: String {
        L("見た写真を端末に置いて、すぐ表示しています", "Photos you\u{2019}ve seen are kept on this device so they show quickly")
    }

    /// 消すボタンの字。消したあとは「消しました」
    static func clearTitle(cleared: Bool) -> String {
        cleared ? L("消しました", "Cleared") : L("一時保存した写真を消す", "Clear saved photos")
    }

    /// 消すボタンの色（押せる間は真鍮、消したあとは白 35%）
    static func clearColor(cleared: Bool) -> Color {
        cleared ? Color.white.opacity(JPRowStyle.chevronOpacity) : WebTheme.accent
    }
}

/// 設定の見た目の決まり（v2 の板 Settings・2026-10-14）。テストで見張る
enum SettingsLayout {
    /// 大見出し「設定」（明朝 30・板の値。積む画面の大見出しは板の全画面で 30）
    static let titleSize: Double = 30
    /// 節と節の間（物差しの「節と節の間」）
    static let sectionSpacing: CGFloat = JPSpace.section
    /// 眉ラベルと札の間
    static let headerSpacing: CGFloat = JPSpace.xs
}

/// 設定の節（v2 の板 Settings の `.grp`）: **真鍮の眉ラベル**（黒地の上の合図）＋ 札（`JPCard`）。
///
/// v1 は白 60% の小さい見出し（`JPSectionTitle`）だった。見出しが無い節（ログアウト）は札だけ。
/// Pro の節（`ProSettingsSection`）も同じ形で組む
struct SettingsGroup<Content: View>: View {

    let title: String?
    let content: Content

    init(_ title: String?, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.headerSpacing) {
            if let title {
                // 2026-12-10 判断（設定の案 A）: **大文字にしない**（「PRO」「NOTIFICATIONS」にしない）。
                // 字と字間は眉ラベルのまま（`Text(eyebrow:)` が和文と英字の字間を付ける）
                Text(eyebrow: title)
                    .font(JPFont.eyebrow)
                    .foregroundStyle(WebTheme.accent)
                    .padding(.horizontal, JPSpace.xxs)
                    .accessibilityAddTraits(.isHeader)
            }
            JPCard { content }
        }
    }
}

/// 押すとその場で効く行・危ない行の見た目（板 v2: 名前だけを色で——「控えを空にする」は真鍮、
/// 「アカウントの削除」は #F0565A）。寸法は `JPRowLabel` と同じ（最小 54・左右 14）。
/// **色だけで危なさを伝えない**: 名前そのものが「削除」と言う
struct SettingsActionLabel: View {

    let title: String
    let color: Color
    var chevron = false

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(color)
                .frame(maxWidth: .infinity, alignment: .leading)
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.35))
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }
}
