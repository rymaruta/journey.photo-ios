import SwiftUI

/// 設定のいちばん上の「アカウント」の札の1行目: **いま入っている自分**（顔、名前、@名前、Pro の人は PRO の札）。
///
/// 2026-12-10 判断（設定の案 A・owner「推奨をさらにブラッシュアップしてから、それにしよう」）:
/// - 押せない行（行き先が無い）なので矢印を付けない。どのアカウントに入っているかが一目で分かる
/// - どの方法でログインしたか（メール、Apple、Google）は端末に残っていないので出さない（「サインインの方法」の行で見る）
/// - マイページで読んだプロフィールを渡されれば、開いたときからそろう。まだ読めていない間は同じ形の骨組み、
///   読めなかったら「読み込めませんでした」と「もう一度試す」（`SettingsProfileLoad`）
struct SettingsAccountRow: View {

    let load: SettingsProfileLoad
    /// 読み直している最中（「もう一度試す」を止める）
    var isRetrying = false
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            switch load {
            case .loading:
                skeleton
            case .failed:
                failed
            case .loaded(let profile):
                me(profile)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: SettingsAccountRowStyle.minHeight, alignment: .leading)
        .accessibilityIdentifier("settings.me")
    }

    private func me(_ profile: UserProfile) -> some View {
        Group {
            FaceImage(profile: profile, url: profile.avatarURL())
                .frame(width: SettingsAccountRowStyle.face, height: SettingsAccountRowStyle.face)
                .clipShape(Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: JPRowStyle.titleDetailGap) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(profile.name)
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.text)
                        .lineLimit(2)
                    if profile.isPro { ProTag() }
                }
                if let handle = SettingsAccountRowStyle.handle(profile.username) {
                    Text(handle)
                        .font(JPRowStyle.detailFont)
                        .foregroundStyle(JPRowStyle.detailColor)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(L("ログイン中のアカウント", "Signed in as") + L("、", ", ")
                                + [profile.name, SettingsAccountRowStyle.handle(profile.username)]
                                    .compactMap { $0 }.joined(separator: L("、", ", ")))
        }
    }

    /// 骨組み（顔の丸と2本の線・`JPLoadingState` と同じ灰）
    private var skeleton: some View {
        Group {
            Circle().fill(bone).frame(width: SettingsAccountRowStyle.face, height: SettingsAccountRowStyle.face)
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                RoundedRectangle(cornerRadius: JPRadius.xs).fill(bone).frame(width: 140, height: 15)
                RoundedRectangle(cornerRadius: JPRadius.xs).fill(bone).frame(width: 90, height: 12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("読み込み中", "Loading"))
    }

    private var failed: some View {
        Group {
            Circle().fill(bone).frame(width: SettingsAccountRowStyle.face, height: SettingsAccountRowStyle.face)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: JPRowStyle.titleDetailGap) {
                Text(SettingsAccountRowStyle.failedTitle)
                    .font(.subheadline)
                    .foregroundStyle(WebTheme.text)
                Text(SettingsAccountRowStyle.failedDetail)
                    .font(JPRowStyle.detailFont)
                    .foregroundStyle(JPRowStyle.detailColor)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            // 共通の「もう一度試す」（`ErrorBanner` と同じ部品・押せる当たりは 44）
            RetryButton(isBusy: isRetrying, compact: true, action: retry)
                .accessibilityIdentifier("settings.me.retry")
        }
    }

    private var bone: Color { SettingsRowSkeleton.bone }
}

/// 自分のプロフィールの読み込みの段（設定の「アカウント」の札・`SettingsAccountRow`）
enum SettingsProfileLoad: Equatable {
    case loading
    case loaded(UserProfile)
    case failed

    var profile: UserProfile? {
        if case .loaded(let profile) = self { return profile }
        return nil
    }

    /// 読んだ結果から次の段を決める。**読めなくても、前に読めた（渡された）プロフィールがあればそれを出し続ける**
    /// （開き直したときに一瞬「読み込めませんでした」に替わらない）
    static func next(current: SettingsProfileLoad, fresh: UserProfile?) -> SettingsProfileLoad {
        if let fresh { return .loaded(fresh) }
        if case .loaded = current { return current }
        return .failed
    }
}

/// 自分の行の見た目と文言（テストで見張る）
enum SettingsAccountRowStyle {
    /// 顔の大きさ（板の人の行と同じ 44）
    nonisolated static let face: CGFloat = 44
    /// 行の最小の高さ（顔 44 と上下 10）
    nonisolated static let minHeight: CGFloat = 64

    static var failedTitle: String { L("読み込めませんでした", "Couldn\u{2019}t load") }
    static var failedDetail: String { L("通信を確かめてください", "Check your connection") }

    /// 「@名前」。無ければ出さない
    static func handle(_ username: String?) -> String? {
        ProfileLine.handleAndHome(username: username, home: nil)?.handle
    }
}

/// 設定の行の骨組み（自分のプロフィールを読んでいる間・2026-12-10 判断）。読み終えてから行が現れて下の行を押し下げないよう、
/// 出る場所に同じ高さの灰の形を置く（`JPLoadingState` と同じ灰）。入切の行は右にスイッチの形、先頭に絵のある行は丸
struct SettingsRowSkeleton: View {
    enum Trailing { case none, toggle }
    var leadingMark = false
    var trailing: Trailing = .none

    var body: some View {
        HStack(spacing: 12) {
            if leadingMark { Circle().fill(bone).frame(width: 24, height: 24) }
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                RoundedRectangle(cornerRadius: JPRadius.xs).fill(bone).frame(width: 150, height: 15)
                RoundedRectangle(cornerRadius: JPRadius.xs).fill(bone).frame(width: 200, height: 12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if trailing == .toggle { Capsule().fill(bone).frame(width: 51, height: 31) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("読み込み中", "Loading"))
    }

    private var bone: Color { Self.bone }

    /// 骨組みの灰（`JPLoadingState.boneGray`）
    static var bone: Color {
        Color(red: Double((JPLoadingState.boneGray >> 16) & 0xFF) / 255,
              green: Double((JPLoadingState.boneGray >> 8) & 0xFF) / 255,
              blue: Double(JPLoadingState.boneGray & 0xFF) / 255)
    }
}
