import SwiftUI

/// パスワードを変える（ログインしたまま）。
///
/// 忘れたときの再設定はログイン画面にあるが、**覚えているけど変えたい**は
/// そこからだと一度ログアウトすることになる。
///
/// **v2（2026-10-14・板 ChangePassword）**: 左寄せの明朝 30 の大見出し（設定と同じ・バーの中央には出さない）、
/// 入力中の欄は真鍮の縁（`ChangePasswordLayout.focusRing`）、主ボタンは写真の無い画面なので真鍮の塗りに墨。
/// 板の「目の印」（表示・非表示）は**足さない**（新しい機能を入れない・owner の決め）
///
/// 2026-12-10 判断（設定の案 A）: 決まりは1つの長い文をやめ、打ちながら満たした物に真鍮の印が付く形（`PasswordRuleList`）。
/// 全部そろうまで「変える」は押せない（送ってから断られるのを減らす）。変えたら「パスワードを変えました」と知らせて戻る
/// （前は黙って戻り、変わったのか分からなかった）
struct ChangePasswordView: View {

    @EnvironmentObject private var auth: AuthStore
    @ToastSender private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var current = ""
    @State private var updated = ""
    /// 送っている間。**押したその場で立てる**（続けて押しても2回送らない・ボタンに輪を出す）
    @State private var isSending = false

    /// いま打っている欄。**右下のキーで「新しいパスワード」へ進み、そこで押すと変える**
    /// （2026-11-14 判断・ログインと同じ決まり `AuthFieldFlow`）
    @FocusState private var focused: AuthFieldFlow.Field?

    private var canSubmit: Bool {
        !auth.isWorking && !current.isEmpty && PasswordRule.allMet(updated)
    }

    var body: some View {
        Form {
            Section {
                Text(L("パスワードを変える", "Change password"))
                    .font(JPFont.display(SettingsLayout.titleSize, relativeTo: .largeTitle))
                    .foregroundStyle(WebTheme.text)
                    .accessibilityAddTraits(.isHeader)
            }
            .jpFormRow()

            // 板 44: 欄の上に小さい見出し
            Section {
                JPField(L("いまのパスワード", "Current password")) {
                    JPSecureField("", text: $current)
                        .textContentType(.password)
                        .focused($focused, equals: .currentPassword)
                        .submitLabel(AuthFieldFlow.key(for: .currentPassword, in: .changePassword).label)
                        .onSubmit { advance(from: .currentPassword) }
                        .accessibilityIdentifier("changePassword.current")
                }
                .overlay(alignment: .bottom) { focusRing(focused == .currentPassword) }
                JPField(L("新しいパスワード", "New password")) {
                    JPSecureField("", text: $updated)
                        .textContentType(.newPassword)
                        .focused($focused, equals: .newPassword)
                        .submitLabel(AuthFieldFlow.key(for: .newPassword, in: .changePassword).label)
                        .onSubmit { advance(from: .newPassword) }
                        .accessibilityIdentifier("changePassword.new")
                }
                .overlay(alignment: .bottom) { focusRing(focused == .newPassword) }
                // 板には無いが残す——決まりを知らずに打つと、送ってから断られる。
                // 節の footer ではなく行に置く（2026-11-25）: footer の左の端は端末の余白（大きい iPhone は 20）で、
                // 行の端 16（`JPFormLayout.sideInset`）と揃わない
                PasswordRuleList(password: updated)
            }
            .jpFormRow()

            if let error = auth.errorMessage {
                Section { Text(error).foregroundStyle(WebTheme.danger).font(JPFont.body) }
                    .jpFormRow()
            }

            Section {
                Button {
                    submit()
                } label: {
                    // 写真の無い画面の主ボタンは真鍮の塗り（owner「デザインの箇所は白より真鍮色が好き」（2026-09-29））
                    JPBusyLabel(title: L("変える", "Change"), isBusy: isSending)
                        .jpPillButton(ChangePasswordLayout.submitStyle)
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit || isSending)
                .opacity(SignInLayout.primaryOpacity(enabled: canSubmit, sending: isSending))
                .accessibilityValue(JPBusyLabel.spokenValue(isBusy: isSending))
            }
            .jpFormRow()
        }
        .jpForm()
        .webScreen()
        // 戻るボタンの文言のために題は持つが、バーの中央には出さない（板は左寄せの大見出しだけ・設定と同じ）
        .navigationTitle(L("パスワードを変える", "Change password"))
        // **前に開いたときの失敗を持ち越さない。** 失敗の文は共有の `auth.errorMessage`
        // なので、戻って開き直すと何も押していないのに赤い文が出ていた
        .onAppear { auth.errorMessage = nil }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
        }
    }

    private func submit() {
        guard canSubmit, !isSending else { return }
        isSending = true
        Task {
            defer { isSending = false }
            auth.errorMessage = nil
            if await auth.changePassword(current: current, new: updated) {
                toasts.show(L("パスワードを変えました", "Password changed"))
                dismiss()
            }
        }
    }

    /// 右下のキーを押した。次の欄へ移るか、最後の欄なら「変える」と同じことをする
    private func advance(from field: AuthFieldFlow.Field) {
        var filled: Set<AuthFieldFlow.Field> = []
        if !current.isEmpty { filled.insert(.currentPassword) }
        if !updated.isEmpty { filled.insert(.newPassword) }
        switch AuthFieldFlow.step(after: field, in: .changePassword, filled: filled) {
        case .focus(let next): focused = next
        case .submit:
            focused = nil
            submit()
        }
    }

    /// 入力中の欄の真鍮の縁（板 v2: 真鍮 1 の縁＋真鍮 18% の 3 の光）。欄（`JPField` の 48 の箱）の上に重ねる。
    /// **色だけでなく、カーソルと鍵盤でも入力中と分かる**
    private func focusRing(_ on: Bool) -> some View {
        ZStack {
            // 外の光（線の太さ 6 の半分＝3 が欄の外に出る）
            RoundedRectangle(cornerRadius: JPRadius.field)
                .stroke(WebTheme.accent.opacity(ChangePasswordLayout.focusGlowOpacity), lineWidth: 6)
            RoundedRectangle(cornerRadius: JPRadius.field)
                .strokeBorder(WebTheme.accent, lineWidth: JPStroke.hairline)
        }
            .frame(height: JPHeight.field)
            .opacity(on ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// パスワードを変える画面の決まり（v2 の板 ChangePassword）。テストで見張る
enum ChangePasswordLayout {
    /// 主ボタン: 写真の無い画面なので真鍮の塗りに墨
    static let submitStyle = JPPillStyle.main(onPhoto: false)
    /// 入力中の欄の外の光（板: 真鍮 18%・3pt）
    static let focusGlowOpacity = 0.18
}

/// 新しいパスワードの決まり（Cognito のパスワードの決まりと同じ5つ・`AuthMessage.passwordRule`、サーバーは photo-gallery の
/// `scripts/provision-env.js` の `PasswordPolicy`）。打ちながら1つずつ確かめる
enum PasswordRule: CaseIterable, Equatable {
    case length, upper, lower, digit, symbol

    /// 印の横の字（短く）
    var label: String {
        switch self {
        case .length: return L("8文字以上", "8+ characters")
        case .upper: return L("英大文字", "Uppercase")
        case .lower: return L("英小文字", "Lowercase")
        case .digit: return L("数字", "Number")
        case .symbol: return L("記号（!@#$% など）", "Symbol (!@#$% etc.)")
        }
    }

    func isMet(by password: String) -> Bool {
        switch self {
        case .length: return password.count >= 8
        case .upper: return password.unicodeScalars.contains { ("A"..."Z").contains($0) }
        case .lower: return password.unicodeScalars.contains { ("a"..."z").contains($0) }
        case .digit: return password.unicodeScalars.contains { ("0"..."9").contains($0) }
        // 見える ASCII の記号か、先頭と末尾を除く途中の空白（Cognito の記号の決まり。AWS の文書
        // 「Adding user pool password requirements」の "Non-leading, non-trailing space characters"、2026-12-27 確認）
        case .symbol:
            return password.unicodeScalars.contains { $0.isASCII && $0.properties.isPunctuationOrSymbol }
                || password.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.contains(" ")
        }
    }

    static func allMet(_ password: String) -> Bool { allCases.allSatisfy { $0.isMet(by: password) } }
}

private extension Unicode.Scalar.Properties {
    /// 句読点か記号（`!@#$%^&*()_+-=[]{}|;:'",.<>/?\`~` など）
    var isPunctuationOrSymbol: Bool {
        switch generalCategory {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation,
             .finalPunctuation, .otherPunctuation, .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol:
            return true
        default:
            return false
        }
    }
}

/// 決まりの一覧。新規登録、パスワードの再設定、パスワードを変える画面で同じ物を使う（満たした物は真鍮の ✓、まだの物は灰の丸。色だけでなく印の形でも分かる）
struct PasswordRuleList: View {
    let password: String

    var body: some View {
        // 折り返して並べる（狭い iPhone・大きな文字でも切れない。写真の詳細の札と同じ `FlowLayout`）
        FlowLayout(spacing: 14, lineSpacing: 4) { items }
            .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var items: some View {
        ForEach(PasswordRule.allCases, id: \.self) { rule in
            let met = rule.isMet(by: password)
            HStack(spacing: 6) {
                Image(systemName: met ? "checkmark" : "circle")
                    .font(.system(size: 12, weight: met ? .bold : .regular))
                    .foregroundStyle(met ? WebTheme.accent : WebTheme.text3)
                    .accessibilityHidden(true)
                Text(rule.label)
                    .font(JPFont.footnote)
                    .foregroundStyle(met ? WebTheme.text2 : WebTheme.text3)
                    .fixedSize()
            }
            .accessibilityLabel(rule.label + (met ? L("、満たしています", ", met") : L("、まだです", ", not yet")))
        }
    }
}
