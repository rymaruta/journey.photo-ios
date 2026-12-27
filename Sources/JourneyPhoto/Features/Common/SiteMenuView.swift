import SwiftUI

/// 見出しの「メニュー（≡）」から開く一覧（板 01d・Web のハンバーガーと同じ並び）。
///
/// 2026-09-26 owner「ヘッダーのハンバーガーは残す（サイトから外さない）」。
/// **下の札にある場所（マップ・マイページ）は札へ移す**——同じ画面をこの中に
/// もう1つ積むと、戻る先が2通りになる。札に無い場所（いいねした写真・
/// 共同アルバム・設定）はこの中で開く。
///
/// 「保存した写真」は板 35 の一覧（`SavedPhotosView`）。管理者の入口はこのメニューに置かず、
/// 設定の「管理画面」（`AdminHomeView`・2026-12-16）。
///
/// **v2（2026-10-14・SiteMenu の板）**:
/// - 「見る」の行は 72 の行に、左に 40 の角 12 の印の札、題は明朝、下に一行の説明（12・text-3）。
///   説明で「いいね＝作者に届く」を読ませる（板の付箋。保存の行は 2026-11-12 に外した）
/// - 「アカウント」の行は 52 の素の行（題 15・右に ›）。ログアウトは text-2 の字で › を付けない
/// - 節の見出しは眉（真鍮＋消える線・`JPEyebrowLine`）。行は札で囲まず、白 8% の線で区切る
/// - 下に利用規約・プライバシーポリシーの真鍮のリンク（黒地の上・外へ出るリンク）と版
/// - 板は「旅行プラン」「共同アルバム」を「見る」に置く。並びは板どおり（2026-10-14 判断）
///
/// **2026-11-12 判断（デザインの案 第10章「どこに何を置くか」）: 道具の一覧はここ1か所。**
/// - タブと重なる3行（撮影地マップ＝マップのタブ・マイページ＝タブ・保存＝マイページの保存のタブ）を外した
/// - 設定の「旅の道具」の節（6行）をここへ移した。設定はオン・オフと決まりだけ（設定の中にしか無い入口を作らない）
/// - 節は「旅の準備」（旅行プラン・共同アルバム・朝焼けと夕焼けの予報・圏外で開ける旅）と
///   「旅の楽しみ」（すれちがい乗車券・旅のトランク・旅のスタンプ帳）にした。輪から外れる楽しみは下の段
///   （とおまわり号は 2026-11-23 に消し、同じ所に旅のスタンプ帳を置いた・札 #709・#712）
/// - いいねした写真・設定・ログアウトは「ほか」。眉の節は3つ
/// - 意見を送る（札 #546）・使い方（札 #517）は、それぞれの札の担当がこの「ほか」に足す
///
/// **2026-12-21 判断（板「journey.photo 最高の案」18g・ひゃんさんの許可「最高の案作業していいよ！」）: 全部の機能の一覧にした。**
/// - 一番上に Journey Photo Pro（Pro の人は Pro の頁 `ProPageView`、Pro でない人は Pro の案内。押す回数 3 → 2）
/// - 「旅を計画する」（行きたい場所・旅行プラン・光と天気・圏外で開ける旅）と「旅を残す」（共同アルバム・旅のトランク・
///   すれちがい帳・旅のスタンプ帳）。呼び名は押した先の題とマップ・マイページの呼び名にそろえた（「すれちがい乗車券」の行は
///   押すと「すれちがい帳」が開いていた）。行きたい場所は地図（`WishlistMapScreen`）
struct SiteMenuView: View {

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var push: PushCenter
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var pass: PassStore
    @EnvironmentObject private var offline: OfflineTripStore
    @ObservedObject private var trunkAvailability = TrunkAvailability.shared
    @ObservedObject private var trunkEntry = TrunkEntryStore.shared
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: StoreService
    /// 自分のプロフィール（Pro の行の行き先を決める。読めていなければ nil）
    @State private var myProfile: UserProfile?
    @State private var showProPage = false
    @State private var paywall = ProPaywallGate()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.section) {
                // 2026-12-21（板 18g）: 一番上に Pro。Pro の人は Pro の頁、Pro でない人は Pro の案内（押す回数 3 → 2）
                if auth.userId != nil {
                    proRow
                }

                if auth.userId != nil || offline.hasLocalData {
                    VStack(alignment: .leading, spacing: JPSpace.xxs) {
                        JPEyebrowLine(L("旅を計画する", "Plan a trip"),
                                      trailing: L("マップの下にもあります", "Also under the map"))
                            .padding(.bottom, JPSpace.xxs)
                        // 行きたい場所・旅行プラン・光と天気は本人だけ（中身は本人しか読めない）。**ログイン中だけ**
                        // （未ログインの人に中身の無い画面を開かせない）
                        if auth.userId != nil {
                            NavigationLink { WishlistMapScreen() } label: {
                                SiteMenuRow(title: L("行きたい場所", "Want to go"), systemImage: "flag",
                                            note: L("地図で選んで、旅行プランを作る", "Pick on the map and plan a trip"))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("menu.wishlist")
                            NavigationLink { TripPlansView() } label: {
                                SiteMenuRow(title: L("旅行プラン", "Trip plans"), systemImage: "calendar",
                                            note: L("行きたい場所から日程を組む", "Plan days from places you want to go"))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("menu.tripPlans")
                            // 朝焼けと夕焼けの予報（Pro）。呼び名は押した先の題・設定の行と同じ
                            // （2026-11-14 判断・前はメニューだけ「光と天気の予報」。2026-12-10 に「行きたい場所の光と天気」へ、2026-12-21 に「朝焼けと夕焼けの予報」へそろえた）。
                            // Pro でない人には一覧の画面が Pro の案内を出す（`LightForecastView` の `.notPro`）
                            NavigationLink { LightForecastView() } label: {
                                SiteMenuRow(title: LightForecastText.screenTitle, systemImage: "sun.max",
                                            note: LightForecastText.menuNote)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("menu.lightForecast")
                        }
                        // 保存した旅（Pro）。端末に保存した旅があるときだけ（無い人に空の画面を開かせない。
                        // 保存は旅行プラン・撮影スポットの頁から）。前は設定の Pro の節にしか入口が無かった
                        if offline.hasLocalData {
                            NavigationLink { OfflineSavedView() } label: {
                                SiteMenuRow(title: OfflineTripText.featureName, systemImage: "arrow.down.circle",
                                            note: L("圏外でも開ける\u{2002}Pro", "Opens without a connection\u{2002}Pro"),
                                            value: OfflineTripText.settingsDetail(count: offline.saved.count,
                                                                                  bytes: offline.totalBytes))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("menu.offlineTrips")
                        }
                    }
                }

                VStack(alignment: .leading, spacing: JPSpace.xxs) {
                    JPEyebrowLine(L("旅を残す", "Keep your travels"))
                        .padding(.bottom, JPSpace.xxs)
                    NavigationLink { AlbumsView() } label: {
                        SiteMenuRow(title: Labels.Navigation.albums, systemImage: "rectangle.stack",
                                    note: L("招待リンクで、旅の仲間と写真を集める", "Collect photos with your travel companions"))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("menu.albums")
                    if auth.userId != nil {
                        trunkRow
                        // すれちがい帳（帳の頭に入り切りの行がある・`PassBookView`）。呼び名は押した先の題と同じ（板 18g）。
                        // 右の値はいまの入り切り
                        NavigationLink { PassBookView() } label: {
                            SiteMenuRow(title: L("すれちがい帳", "Pass book"), systemImage: "ticket",
                                        note: PassTicket.menuNote(enabled: pass.settings.enabled),
                                        value: pass.settings.enabled ? pass.settings.mode.label : L("オフ", "Off"))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("menu.pass")
                        // 旅のスタンプ帳（2026-11-23・札 #712）。中身と行き先は `StampBookEntry`
                        StampBookMenuRow()
                    }
                }

                VStack(alignment: .leading, spacing: JPSpace.xxs) {
                    JPEyebrowLine(L("ほか", "More"))
                        .padding(.bottom, JPSpace.xxs)
                    if auth.userId != nil {
                        NavigationLink { FavoritesView() } label: {
                            SiteMenuRow(title: Labels.Navigation.favorites, systemImage: "heart",
                                        note: L("ハートを押した写真、作者に届きます", "Photos you liked, the author is told"))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("menu.favorites")
                    }
                    NavigationLink { SettingsView() } label: {
                        SiteMenuPlainRow(title: L("設定", "Settings"))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("menu.settings")
                    // **ログアウトはログイン中だけ。** 設定の最下部と同じ手順
                    // （通知の宛先を外してから抜ける・`SettingsView.logoutSection`）
                    if auth.userId != nil {
                        Button {
                            // 印は `AuthStore` の共有のもの（メニューは先に閉じるので、
                            // 画面の印では閉じる間の2発目を止められない）
                            guard !auth.isSigningOut else { return }
                            dismiss()
                            auth.startSigningOut { await push.signingOut() }
                        } label: {
                            SiteMenuPlainRow(title: Labels.Navigation.logout, isQuiet: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("menu.logout")
                        .disabled(auth.isSigningOut)
                    }
                }

                footer
            }
            .padding(.horizontal, JPSpace.l)
            .padding(.top, JPSpace.l)
            .padding(.bottom, JPSpace.section)
        }
        .webScreen()
        .navigationTitle(L("メニュー", "Menu"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
        }
        // 旅のトランクの行（口が読めたことのある人だけ）と硬貨の数。読むかは決まりのとおり
        // （覚えている人は 6 時間に1回・`TrunkAvailabilityRule`・`TrunkEntryRule`）。設定から移した（2026-11-12）
        .task(id: auth.userId) {
            await trunkAvailability.refresh(userId: auth.userId, service: environment.trunk)
            await trunkEntry.refresh(userId: auth.userId, available: trunkAvailability.isAvailable,
                                     service: environment.trunk)
            // 開いたときの手持ちのラベルを見たことにする（見出しの ≡ の点を消す・`SiteMenuDot`）
            markLabelsSeen()
        }
        .onAppear { markLabelsSeen() }
        .task(id: auth.userId) {
            guard auth.userId != nil else { return }
            myProfile = try? await environment.profiles.myProfile()
        }
        .navigationDestination(isPresented: $showProPage) { ProPageView(profile: myProfile) }
        .proPaywall($paywall)
    }

    /// 一番上の Pro の行（板 18g）。Pro でないと読めた人は Pro の案内、ほか（Pro、支払いができていない、読めていない）は Pro の頁。
    /// 読めていない人には、頁が読み終えてから会員の中身か案内を出す（`ProPagePhase`）
    private var proRow: some View {
        Button {
            if ProStatusText.settingsAction(isPro: myProfile?.isPro, state: store.subscription) == .paywall {
                paywall.open(store: store)
            } else {
                showProPage = true
            }
        } label: {
            SiteMenuRow(title: ProPageText.title, systemImage: "", note: ProPageText.menuNote,
                        icon: AnyView(ProMark(style: .iris, side: ProSettingsLayout.markSide)))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("menu.pro")
    }

    /// 旅のトランク（2026-11-12 に設定の「旅の道具」から移した）。**口が読めたことのある人だけ**（`TrunkEntryRule.shows`）。
    /// 2026-11-23（札 #709・案の頁 版3）: 説明の行で「いま何があるか」を言い（`TrunkEntryText.stock`）、
    /// 貼っていないラベルの枚数を真鍮の件数バッジで出す（0 は出さない）。右の「硬貨 N」の値はやめた（説明の行と重なる）。
    /// 読み上げは硬貨と貼っていないラベルの有無
    @ViewBuilder
    private var trunkRow: some View {
        if TrunkEntryRule.shows(signedIn: auth.userId != nil, available: trunkAvailability.isAvailable) {
            NavigationLink {
                MyNameLoader { name in
                    TrunkView(ownerName: name)
                }
                .onDisappear { trunkEntry.markStale() }
            } label: {
                SiteMenuRow(title: TrunkEntryText.title, systemImage: "suitcase",
                            note: TrunkEntryText.stock(trunkEntry.summary),
                            badge: TrunkEntryText.badge(trunkEntry.summary))
            }
            .buttonStyle(.plain)
            // 押せる1つのボタンのまま、名前と値を付ける（`.ignore` で包むと VoiceOver の2回叩きで開けない）
            .accessibilityLabel(TrunkEntryText.title)
            .accessibilityValue(TrunkEntryText.accessibilityValue(trunkEntry.summary))
            .accessibilityIdentifier("menu.trunk")
            // トランクから戻ったら数を読み直す（`markStale` のときだけ読む）
            .onAppear {
                Task {
                    await trunkEntry.refresh(userId: auth.userId, available: trunkAvailability.isAvailable,
                                             service: environment.trunk)
                }
            }
        }
    }

    /// 見出しの ≡ の点のために、いまの手持ちのラベルを見たことにする（読めていなければ何もしない）
    private func markLabelsSeen() {
        // いまの人の中身だけ（人が替わった直後に、前の人のラベルを見たことにしない）
        guard let userId = auth.userId, let pocket = trunkEntry.state(for: userId)?.pocket else { return }
        SiteMenuDotMemory().markSeen(pocket.map(\.id), for: userId)
        TabRouter.shared.noteMenuSeen()
    }

    /// 規約のリンク（真鍮・黒地の上・外へ出るリンク——CLAUDE.md の owner の好み「出典と規約のリンクは真鍮」）と版
    private var footer: some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            HStack(spacing: JPSpace.m) {
                Link(destination: LegalConsent.termsURL) {
                    Text(L("利用規約", "Terms of Use")).underline()
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                Link(destination: LegalConsent.privacyURL) {
                    Text(L("プライバシーポリシー", "Privacy Policy")).underline()
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
            }
            .font(JPFont.caption)
            .foregroundStyle(WebTheme.accent)
            Text("Journey Photo \(Self.version)\u{2002}journey-photo.com")
                .font(JPFont.meta)
                .foregroundStyle(WebTheme.text3)
        }
    }

    /// 表に出る版（`MARKETING_VERSION`）
    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}

/// 「見る」の行（v2 の板 SiteMenu の `.mi`）: 72 の高さ・左に 40 の角 12 の印の札（#161617）・
/// 明朝の題（板 19 → 字の段の 18）・下に一行の説明（12・text-3）・右に ›・下に白 8% の線
struct SiteMenuRow: View {
    let title: String
    let systemImage: String
    let note: String
    /// 右の値（入り切り・硬貨の枚数・保存した旅の数。2026-11-12 に設定の行から移したもの）。無ければ出さない
    var value: String? = nil
    /// 右の件数バッジ（真鍮・`CountBadge`）。無ければ出さない（旅のトランクの貼っていないラベル・2026-11-23）
    var badge: Int? = nil
    /// 右の小さな絵（矢印の手前・旅のスタンプ帳の最近の3つ・2026-11-23 札 #712）。無ければ出さない
    var accessory: AnyView? = nil
    /// 印の札の中の絵（`systemImage` の代わり・Pro の行の Pro マーク・2026-12-21 板 18g）。無ければ `systemImage`
    var icon: AnyView? = nil

    /// 行の高さ（板の 72）
    nonisolated static let height: CGFloat = 72
    /// 印の札の大きさ（板の 40）
    nonisolated static let iconTile: CGFloat = 40

    var body: some View {
        HStack(spacing: JPSpace.m) {
            Group {
                if let icon {
                    icon
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 18))
                        .foregroundStyle(WebTheme.text)
                }
            }
            .frame(width: Self.iconTile, height: Self.iconTile)
            .background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: JPRadius.field))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(1)
                Text(note)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let value {
                // 設定の行の値と同じ形（等幅の数字・text-2）
                Text(value)
                    .font(JPFont.meta)
                    .foregroundStyle(WebTheme.text2)
                    .lineLimit(1)
            }
            if let badge {
                CountBadge(count: badge, maximum: 99)
            }
            if let accessory { accessory }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.text3)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Self.height)
        .overlay(alignment: .bottom) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// 「アカウント」の行（板: 52 の高さ・題 15・右に ›・下に白 8% の線）。
/// `isQuiet`（ログアウト）は text-2 の字で、› も線も付けない（板の最後の行）
struct SiteMenuPlainRow: View {
    let title: String
    var isQuiet = false

    var body: some View {
        HStack(spacing: JPSpace.s) {
            Text(title)
                .font(JPFont.body)
                .foregroundStyle(isQuiet ? WebTheme.text2 : WebTheme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !isQuiet {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: JPHeight.row)
        .overlay(alignment: .bottom) {
            if !isQuiet {
                Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
            }
        }
        .contentShape(Rectangle())
    }
}

/// 自分の名前を読んでから中身に渡す（旅のトランクの画面は持ち主の名前を出す）。
/// 読めるまでは nil で出す（どちらの画面も名前なしの形で描ける）。2026-11-12・メニューから開く口のため
struct MyNameLoader<Content: View>: View {
    @ViewBuilder let content: (String?) -> Content
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var environment: AppEnvironment
    @State private var name: String?

    var body: some View {
        content(name)
            .task(id: auth.userId) {
                guard auth.userId != nil else { return }
                let profiles = environment.profiles
                let fresh = try? await profiles.myProfile()
                if let fresh { name = fresh.name }
            }
    }
}
