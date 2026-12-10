import SwiftUI

/// 設定の「プライバシー」の1行: **Google などの検索に出さない**
/// （2026-11-11 owner 承認・#526。Web の設定の同じ行と対）。
///
/// - プロフィールの `searchHidden` を部分更新で送る。**既定はオフ＝表示する**
/// - 効くのは Web の `/users/<id>`（検索エンジンに載せない・サイトマップから外す）。保存でサイトが作り直される
/// - 確かめのダイアログは出さない（取り消せる操作。CLAUDE.md「聞く、選ばせるのは最小に」）
/// - プロフィールが読めていない（圏外など）ときは行を出さない（今の値が分からないまま切り替えさせない）
///
/// 2026-11-11 判断: 置き場所は「トランクを見せる」の下（板 Settings の「公開範囲とプライバシー」＝人に見せるもの・
/// 見せない人を集める札）。入切は板の「前の晩に知らせる」と同じ `JPToggleRow`（説明つき）
struct SearchHiddenSettingRow: View {

    /// 自分のプロフィール。読めていなければ nil
    let profile: UserProfile?

    @EnvironmentObject private var environment: AppEnvironment

    @State private var hidden: Bool
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(profile: UserProfile?) {
        self.profile = profile
        _hidden = State(initialValue: profile?.hidesFromSearch ?? false)
    }

    var body: some View {
        // 🔴 onChange は**いつも在る外側の Group** に付ける（確かめ役 2026-11-11）。
        // 行の側に付けると、プロフィールが後から届いた（nil → 値）ときに、付けた行そのものが今やっと現れるので
        // 変化を受けられず、`@State` は init の時の nil 由来の false のまま——オンの人の行が「オフ」に見えていた。
        // `initial: true` で、現れた時点の値にも合わせる（`LightAlertSettingsRows` と同じ置き方）
        Group {
            if profile != nil {
                JPCardDivider()
                JPToggleRow(title: SearchHiddenSettingText.title, detail: SearchHiddenSettingText.detail, isOn: binding)
                    .disabled(isSaving)
                    .accessibilityIdentifier("settings.searchHidden")
                // 「くわしく」はプライバシーポリシーの第4条へ（2026-12-10 owner 了承）。説明の下に控えめに置く
                MoreDetailsLink(url: LegalConsent.privacySectionURL(.searchEngines), identifier: "settings.searchHidden.more")
                    .padding(.horizontal, 14)
                    .padding(.top, -10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(WebTheme.danger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 12)
                }
            }
        }
        // 読み直したプロフィールに合わせる（後から届いた分・Web で切り替えた分。送っている最中は送った値のまま）
        .onChange(of: profile?.hidesFromSearch, initial: true) { _, now in
            hidden = Self.synced(current: hidden, profileValue: now, isSaving: isSaving)
        }
    }

    /// 画面の入切を、届いたプロフィールの値に合わせる。読めていない（nil）・送っている最中は今の値のまま
    nonisolated static func synced(current: Bool, profileValue: Bool?, isSaving: Bool) -> Bool {
        guard !isSaving, let profileValue else { return current }
        return profileValue
    }

    /// 押された瞬間だけ受ける（`SettingsView.pushBinding` と同じ理由——画面から戻したときに送り直さない）
    private var binding: Binding<Bool> {
        Binding(get: { hidden }, set: { on in
            guard !isSaving else { return }
            let before = hidden
            hidden = on
            isSaving = true
            errorMessage = nil
            Task {
                defer { isSaving = false }
                do {
                    try await environment.profiles.update(ProfilePatch(searchHidden: on))
                } catch {
                    // 送れなければ元に戻す（隠したつもりで出ている、を作らない）
                    hidden = before
                    errorMessage = LightAlertSettingsText.saveFailed(error)
                }
            }
        })
    }
}

/// 文言（テストで見張る）
enum SearchHiddenSettingText {
    /// 押す前に何が起きるか分かる言い方（owner 2026-11-11「検索エンジンにプロフィールを表示しない」）。
    /// 2026-12-10 判断（設定の案 A）: 題だけで2行に折れていたので「Google などの検索に出さない」に。説明は1行で、
    /// 対象がプロフィールのページだけ（写真ごとの公開の設定は変わらない）ことを言う
    static var title: String { L("Google などの検索に出さない", "Hide from Google and other search") }
    static var detail: String {
        L("対象はプロフィールのページだけです", "Only your profile page")
    }
}
