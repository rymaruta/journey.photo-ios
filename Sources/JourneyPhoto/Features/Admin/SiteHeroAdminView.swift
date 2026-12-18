import SwiftUI

/// Web のトップの大きな写真を決める画面（管理者だけ・設定の「管理画面」から・`AdminHomeView`）。
///
/// 2026-12-16 ひゃんさん「管理者だけ変更できる機能も欲しい。選択かランダムにできるのがいい」「アプリ側から変更できると嬉しい」。
/// Web の管理画面の「トップの大きな写真」（`app/admin/SiteHeroPanel.tsx`）と同じ口・同じ言葉。
/// 選び方は2つ: 自分の写真から1枚を選んで固定するか、範囲を選んでランダム（開くたびに最大8枚の中から1枚）。
/// 保存しても Web のトップは作り直しのあとに替わるので、知らせでそう言う。
struct SiteHeroAdminView: View {

    @EnvironmentObject private var environment: AppEnvironment
    @ToastSender private var toasts
    @State private var state: SiteHeroState?
    @State private var loadError: String?
    /// 権限が無い（サーバーが 404・管理者でない人には口があることも見せない）。中身は出さない（2026-12-18）
    @State private var unavailable = false
    @State private var isLoading = false
    /// 画面の上で選んでいる設定（保存するまでサーバーには送らない）
    @State private var draft: SiteHeroSetting?
    @State private var isSaving = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: JPSpace.xs), count: 3)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                Text(AdminText.siteHero)
                    .font(JPFont.display(SettingsLayout.titleSize, relativeTo: .largeTitle))
                    .foregroundStyle(WebTheme.text)
                    .accessibilityAddTraits(.isHeader)
                Text(L("Web のトップに大きく出す写真です。保存すると、サイトを作り直したあとに替わります。",
                       "The large photo at the top of the website. It changes after the site is rebuilt."))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)

                if unavailable {
                    AdminUnavailableView()
                } else if let loadError {
                    ErrorBanner(title: L("設定を読み込めませんでした", "Couldn't load the setting"),
                                message: loadError, isBusy: isLoading) {
                        Task { await load() }
                    }
                } else if let state, let draft {
                    content(state: state, draft: draft)
                } else {
                    JPLoadingState(kind: .photoGrid(count: 6))
                }
            }
            .padding(.horizontal, JPSpace.m)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.section)
        }
        .webScreen()
        .navigationTitle(AdminText.siteHero)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
        }
        .task { await load() }
    }

    @ViewBuilder
    private func content(state: SiteHeroState, draft: SiteHeroSetting) -> some View {
        Text(state.nowText)
            .font(JPFont.caption)
            .foregroundStyle(WebTheme.text3)
            .accessibilityIdentifier("siteHero.now")

        // 選び方
        HStack(spacing: JPSpace.xs) {
            PillChip(title: L("選んで固定", "Pick one"), selected: !draft.isRandom) {
                self.draft = SiteHeroDraft.switchToFixed(draft, state: state)
            }
            PillChip(title: L("ランダム", "Random"), selected: draft.isRandom) {
                self.draft = SiteHeroDraft.switchToRandom(draft, state: state)
            }
        }
        .padding(.vertical, -PillChip.tapSlack)

        switch draft {
        case .fixed(let photoId):
            let choices = state.shownChoices
            if choices.isEmpty {
                Text(L("大きく出せる写真がまだありません（公開で、長い辺が1200以上の写真）",
                       "No photos large enough yet (published, long edge 1200px or more)"))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
            } else {
                LazyVGrid(columns: columns, spacing: JPSpace.xs) {
                    ForEach(choices) { choice in
                        thumb(choice, selected: choice.id == photoId)
                    }
                }
            }
        case .random(let scope):
            SiteHeroScopeChips(scopes: SiteHeroScope.allCases, selected: scope) { self.draft = .random($0) }
            Text(L("開くたびに、いちばん多くて8枚の中から1枚が出ます。",
                   "Each visit shows one of up to 8 photos."))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
        }

        Button {
            Task { await save(draft) }
        } label: {
            Text(isSaving ? L("保存中…", "Saving…") : L("保存する", "Save"))
                .jpPillButton(.accent)
        }
        .buttonStyle(.plain)
        .disabled(!SiteHeroDraft.canSave(draft, saved: state.setting) || isSaving)
        .opacity(SiteHeroDraft.canSave(draft, saved: state.setting) ? 1 : 0.4)
        .padding(.top, JPSpace.s)
        .accessibilityIdentifier("siteHero.save")
    }

    private func thumb(_ choice: SiteHeroChoice, selected: Bool) -> some View {
        Button {
            draft = .fixed(photoId: choice.id)
        } label: {
            Color.clear
                .aspectRatio(4.0 / 3.0, contentMode: .fit)
                .overlay { RemoteImage(url: choice.thumbURL) }
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
                .overlay {
                    // 選んだ写真は真鍮の輪（黒い地の上の選ぶ印）と、色だけに頼らないチェック
                    RoundedRectangle(cornerRadius: JPRadius.xs)
                        .strokeBorder(selected ? WebTheme.accent : WebTheme.hairline, lineWidth: selected ? 2 : JPStroke.hairline)
                }
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(WebTheme.accentText)
                            .frame(width: 22, height: 22)
                            .background(WebTheme.accent, in: Circle())
                            .padding(6)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let loaded = try await environment.siteHero.load()
            state = loaded
            draft = loaded.setting
            loadError = nil
        } catch is CancellationError {
            return
        } catch {
            if AdminAccess.isUnavailable(error) {
                unavailable = true
                state = nil
                draft = nil
            } else {
                loadError = AdminAccess.failureMessage(error)
            }
        }
    }

    private func save(_ setting: SiteHeroSetting) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let rebuilt = try await environment.siteHero.save(setting)
            toasts.show(rebuilt
                        ? L("保存しました。数分で Web のトップに出ます", "Saved. It will show on the website in a few minutes.")
                        : L("保存しました。次にサイトを作り直したときに出ます", "Saved. It will show after the next site rebuild."))
            await load()
        } catch is CancellationError {
            return
        } catch {
            if AdminAccess.isUnavailable(error) {
                unavailable = true
            } else {
                toasts.show(AdminAccess.failureMessage(error), kind: .failure)
            }
        }
    }
}

/// 範囲の札を折り返して並べる（4つ。狭い画面でも切れない）
private struct SiteHeroScopeChips: View {
    let scopes: [SiteHeroScope]
    let selected: SiteHeroScope
    let pick: (SiteHeroScope) -> Void

    var body: some View {
        // 2つずつ2段（4つの札は字の長さがそろうので、折り返しの部品を使わずに並べる）
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            ForEach(Array(stride(from: 0, to: scopes.count, by: 2)), id: \.self) { start in
                HStack(spacing: JPSpace.xs) {
                    ForEach(scopes[start..<min(start + 2, scopes.count)], id: \.self) { scope in
                        PillChip(title: scope.label, selected: scope == selected) { pick(scope) }
                    }
                }
            }
        }
        .padding(.vertical, -PillChip.tapSlack)
    }
}

/// 画面の上の選び方の決まり（試験で確かめる）
enum SiteHeroDraft {
    /// 固定に切り替える。前に固定していた写真があればそれ、無ければ並びの先頭。
    /// 選べる写真が無いときは写真なしの固定（「まだありません」を出し、保存は押せない）
    static func switchToFixed(_ draft: SiteHeroSetting, state: SiteHeroState) -> SiteHeroSetting {
        if case .fixed = draft { return draft }
        if case .fixed = state.setting { return state.setting }
        return .fixed(photoId: state.shownChoices.first?.id ?? "")
    }

    /// ランダムに切り替える。前にランダムにしていた範囲があればそれ、無ければ「自分の写真」
    static func switchToRandom(_ draft: SiteHeroSetting, state: SiteHeroState) -> SiteHeroSetting {
        if case .random = draft { return draft }
        if case .random = state.setting { return state.setting }
        return .random(.mine)
    }

    /// 保存できるか（保存した設定から変えたときだけ）
    static func canSave(_ draft: SiteHeroSetting, saved: SiteHeroSetting) -> Bool {
        if case .fixed(let id) = draft, id.isEmpty { return false }
        return draft != saved
    }
}
