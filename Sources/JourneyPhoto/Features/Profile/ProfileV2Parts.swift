import SwiftUI

/// **v2 のプロフィールまわりの値と小さな部品**（Artifact「デザインシステム v2」の MyPage・UserProfile・
/// FollowList・ProfileEdit・Shelf の板、2026-10-14）。
///
/// マイページと人のページ・フォロー一覧で同じ形を使う所だけをここに置く。値は土台（`JPSpace`・
/// `JPHeight`・`JPStroke`・`WebTheme`）から取り、新しい色・大きさは作らない。
/// 値を `nonisolated static` で持つのは、Linux のテストで見張るため（`ProfileV2DesignTests`）。
enum ProfileV2 {

    /// 写真の格子のすき間（板 v2 の `.g3`: gap 2）。v1 は 4 だった
    nonisolated static let gridSpacing: CGFloat = 2
    /// 写真の格子の縦横比（板 v2 の `.g3 a`: aspect-ratio 4/5・縦長）。v1 は正方形
    nonisolated static let gridAspect: CGFloat = 4.0 / 5.0
    /// 写真の格子の列（板 v2: 3 列）
    nonisolated static let gridColumns = 3

    /// 画面の左右の端（v1 は 20。v2 は全画面 16＝`JPSpace.gutter`）
    nonisolated static let gutter: CGFloat = JPSpace.gutter

    /// 見出しの横の線のボタン（「プロフィールを編集」）の見た目の高さ（板 v2: 36）。当たりは 44
    nonisolated static let headerButtonHeight: CGFloat = JPHeight.inlineButton
    /// 人のページの「フォローする」「フォロー中」「メッセージ」の高さ（2026-12-28 の板 UserProfile。
    /// フォローの前と後でボタンの場所も高さも動かない）
    nonisolated static let followButtonHeight: CGFloat = JPHeight.primaryButton

    /// 見た目の高さ `visible` のものを、当たり 44 まで上下に広げる量（それぞれ）
    nonisolated static func tapSlack(visible: CGFloat) -> CGFloat {
        max(0, (WebTheme.minTapTarget - visible) * 0.5)
    }

    // 下線の札の値は `ProfileTabStyle`（2026-10-30 owner 採用 #418 で札の間を 22 → 24 に）

    /// 写真の格子の列
    static var gridItems: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: gridSpacing), count: gridColumns)
    }
}

/// 数の札（板 v2 の `.st`: 数字が上・12pt の text-3 の名前が下）。並びには `ProfileStatCell` で置く。
///
/// **数字は `JPFont.statNumber`（SF の title3 semibold）のまま**——板は 20 の regular だが、
/// 2026-10-02 の owner の好み（白い大きい数字を SF らしく締める）が板より優先（CLAUDE.md）。
/// 数は合図ではないので白（真鍮にしない）
struct ProfileStat: View {

    /// nil は読み込み中。**数を出さずに高さだけ取る**（出たときに並びが動かない）
    let value: String?
    let label: String
    /// 読み上げの単位（「人」「件」）。見た目には出さない
    var spokenUnit: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value ?? "0")
                .font(JPFont.statNumber)
                .foregroundStyle(WebTheme.foreground)
                .opacity(value == nil ? 0 : 1)
            Text(label)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .lineLimit(1)
        }
        // 2026-12-21 判断: 数と名前を1回で読む。読み込み中と読めなかったときも言葉で言う（`ProfileLine.statSpoken`）
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ProfileLine.statSpoken(value: value, label: label, unit: spokenUnit))
    }
}

/// 顔の右の3列に置く数の札（マイページと人のページで同じもの）。列の幅いっぱい、高さ 44（そのまま押せる）
struct ProfileStatCell: View {
    let value: String?
    let label: String
    let unit: String

    var body: some View {
        ProfileStat(value: value, label: label, spokenUnit: unit)
            // 顔の右で列が狭い（幅 375 で約 65〜79pt）。6 桁や大きい文字でも数と名前を折らずに1行で縮める
            .lineLimit(1)
            .minimumScaleFactor(MyPageHeaderLayout.statMinimumScale)
            // 顔の段の中なので 44pt をそのまま取る（顔の下端にそろい、名前の段へ張り出さない）
            .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
    }
}

/// 顔の段（マイページと人のページ、読み込み中の骨組みで同じもの）。顔の右に数を置き、顔の下端にそろえる。
/// 字を大きくしている人では、数がカバーの写真に掛からないよう顔の下へ（`MyPageHeaderLayout.statsBelowFace`）
struct ProfileFaceRow<Face: View, Stats: View>: View {
    @ViewBuilder let face: Face
    @ViewBuilder let stats: Stats
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if MyPageHeaderLayout.statsBelowFace(typeSize) {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                face
                stats
            }
        } else {
            HStack(alignment: .bottom, spacing: MyPageHeaderLayout.avatarStatsGap) {
                face
                stats
            }
        }
    }
}

/// 数の3列。アクセシビリティの大きさでは、3つに割ると名前が切れるので縦に並べる
struct ProfileStatColumns<Cells: View>: View {
    @ViewBuilder let cells: Cells
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: JPSpace.xs) { cells }
        } else {
            HStack(alignment: .bottom, spacing: MyPageHeaderLayout.statColumnGap) { cells }
        }
    }
}

/// 見出しの横の線のボタン（「プロフィールを編集」・板 v2 Components 01 の副ボタンの形）。
/// 見た目は 36・透明の地に真鍮の字と縁（2026-12-30 owner）・13pt semibold。**当たりは 44**。
/// 形は土台の `jpOutlineButton(.inline)`（2026-10-14 判断: 線の小ボタンを1つに寄せた）
struct ProfileOutlinePill: View {

    static let tone = JPOutlineTone.accentLine
    let title: String

    var body: some View {
        Text(title)
            .jpOutlineButton(.inline, tone: Self.tone)
    }
}

/// 人のページの「フォローする」／「フォロー中 ▾」（板 v2 UserProfile）。
///
/// **形で分ける**（色だけで状態を言わない）: フォローしていなければ白 94% の塗りに墨の字、
/// フォロー中は透明の地に白 14% の線と下向きの印（押すと外す確認が出ることの手がかり）。
/// 人のページは写真のある画面なので主ボタンは白（CLAUDE.md の owner の好み）
struct ProfileFollowButtonLabel: View {

    let isFollowing: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text(isFollowing ? L("フォロー中", "Following") : L("フォローする", "Follow"))
            if isFollowing {
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
        }
        .profileHeaderButton(filled: !isFollowing)
    }
}

/// 人のページの「メッセージ」（2026-11-10 owner「普通にDMできる機能がいい」）。**フォロー中の人にだけ**出す
/// （サーバーはフォローしている人からの新しい会話だけを受ける）ので、隣の「フォロー中 ▾」と同じ線の形にそろえる。
/// 塗りにしない——主ボタンは1画面に1つ（板 v2 Components 03）
struct ProfileMessageButtonLabel: View {
    var body: some View {
        HStack(spacing: JPSpace.xs) {
            Image(systemName: "bubble.left")
                .accessibilityHidden(true)
            Text(DMText.messageButtonTitle)
        }
        .profileHeaderButton(filled: false)
    }
}

extension View {
    /// 人のページの見出しのボタンの形（「フォローする／フォロー中」と「メッセージ」で同じ・2026-11-10 に分けた）。
    /// 塗り＝白 94% に墨の字、線＝透明の地に白 14% の線。幅いっぱい、高さ 50。大きな文字では折り返す
    func profileHeaderButton(filled: Bool) -> some View {
        self
            .jpCapsuleFace(font: filled ? .callout.weight(.semibold) : JPFont.bodyEmphasis,
                           text: filled ? WebTheme.accentText : WebTheme.foreground,
                           fill: filled ? WebTheme.accentBackground : Color.clear,
                           border: filled ? Color.clear : WebTheme.line,
                           fullWidth: true, minHeight: ProfileV2.followButtonHeight, textInset: JPSpace.s, wraps: true)
            .contentShape(Capsule())
    }
}

extension View {
    /// 一覧（`List`）の行を v2 の作法にする（板 v2 Albums・FollowList: 左右 16・地は黒・系統の区切り線は出さない）。
    /// `divider` の行だけ下に白 8% の線（板の `.al`・`.pr`）
    func profileListRow(divider: Bool = false) -> some View {
        self
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) {
                if divider {
                    Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
                }
            }
            .listRowInsets(EdgeInsets(top: 4, leading: ProfileV2.gutter, bottom: 4, trailing: ProfileV2.gutter))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}
