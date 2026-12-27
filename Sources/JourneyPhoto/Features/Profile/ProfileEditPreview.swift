import SwiftUI
import UIKit

/// プロフィールの編集のいちばん上の見本（2026-12-15 owner「編集ボタン押した後の画面もっとシンプルかつわかりやすく」
/// 「いまだと、他人からの見え方とかもよくわからん」）。
///
/// **ほかの人が開くあなたのページの上の部分を、打っている内容のまま描く。** カバー、アイコン（色の輪つき）、
/// 名前と印、「@ユーザー名 居住地」、ひとことと自己紹介、BGM。並びと字は人のページ（`UserProfileView.header`）と同じ。
/// 入力欄はこの見本と同じ順に下へ並ぶ（上から見て、どこを直せばどこが変わるかが分かる）。
///
/// 前はアイコンとカバーだけの見本が別の画面（「ほかの人からの見え方」）にあり、名前や自己紹介の見え方は
/// 保存して人のページを開くまで分からなかった。その画面は消し、ここに1つにした。
///
/// 押せるのはカバーとアイコンだけ（押すと選び直す）。文字は下の欄で直す。
/// カバーが無いときは、帯の場所に真鍮の額縁（マイページの `CoverFrameBand` と同じ、自分にだけ見える手がかり）。
struct ProfileEditPreview: View {
    /// 選んだばかりの（まだ保存していない）カバー。無ければ `coverURL` を読む
    let coverImage: UIImage?
    let coverURL: URL?
    /// いまカバーが置かれているか（nil は分からない＝読みにいく）
    let hasCover: Bool?
    let avatarImage: UIImage?
    let avatarURL: URL?
    let name: String
    let username: String
    let home: String
    let status: String
    let bio: String
    let themeColor: String
    let songs: [Photo.Song]
    /// 名前の横の印（公式・Pro・初期メンバー・飾ったバッジ）を出すための、読めたプロフィール
    let profile: UserProfile?
    /// 中身を読んでいる間（名前と紹介の所を骨組みにする）
    var isWaiting = false
    let disabled: Bool
    let onCover: () -> Void
    let onAvatar: () -> Void

    /// 帯の高さとアイコンの大きさ、重ねる量は**人のページと同じ値**（`ProfileCover`）。見本と本物で形を割らない
    /// （前の編集画面は板 v2 ProfileEdit の 84・40 で、人のページの 88・44 と少し違っていた）
    nonisolated static let coverHeight: CGFloat = ProfileCover.height
    nonisolated static let avatarSide: CGFloat = ProfileCover.avatarSize
    nonisolated static let avatarOverlap: CGFloat = ProfileCover.avatarOverlap

    private var showsCover: Bool { coverImage != nil || hasCover != false }

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(eyebrow: L("ほかの人からの見え方", "How others see you"))
                .jpEyebrow()
                .foregroundStyle(WebTheme.accent)
                .accessibilityAddTraits(.isHeader)
            card
            Text(L("入力すると、すぐここに出ます。写真を押すと変えられます。",
                   "Your edits show up here right away. Tap a photo to change it."))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profileEdit.preview")
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            coverButton
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                avatarButton
                    .padding(.top, showsCover ? -Self.avatarOverlap : JPSpace.m)
                    .padding(.bottom, JPSpace.xxs)
                nameLine
                    .jpBone(isWaiting, width: 150, height: 24)
                if isWaiting {
                    aboutBones
                }
                if let line = ProfileLine.handleAndHome(username: username, home: home) {
                    ProfileHandleLine(line: line, showsPin: false)
                }
                ForEach(ProfileLine.about(status: status, bio: bio), id: \.self) { text in
                    Text(text)
                        .font(JPFont.body)
                        .lineSpacing(6)
                        .foregroundStyle(WebTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, JPSpace.xxs)
                }
                if !songs.isEmpty {
                    ProfileBgmCarousel(songs: songs)
                        .padding(.top, JPSpace.xs)
                        // 曲の数の点は行の下 12pt の間に描く（`ProfileBgmCarousel`）
                        .padding(.bottom, songs.count > 1 ? JPSpace.s : 0)
                }
            }
            .padding(.horizontal, JPSpace.m)
            .padding(.bottom, JPSpace.m)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WebTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.l).strokeBorder(WebTheme.hairline, lineWidth: 1))
        // 行の中に押せるものが複数ある（カバー・アイコン・曲）。既定の形だと行全体が1つのボタンになる
        .buttonStyle(.borderless)
    }

    /// ユーザー名と紹介の骨組み。読み上げはここの「読み込み中」1つ
    private var aboutBones: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            JPBoneBar(width: 120, height: 13)
            JPBoneBar(width: 220, height: 15)
        }
        .padding(.vertical, JPSpace.xxs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("読み込み中", "Loading"))
    }

    // MARK: カバー

    private var coverButton: some View {
        Button(action: onCover) {
            Group {
                if showsCover {
                    coverPhoto
                } else {
                    coverFrame
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: Self.coverHeight)
            .contentShape(Rectangle())
        }
        .disabled(disabled)
        .accessibilityLabel(showsCover ? L("カバーを変える", "Change cover") : L("カバーを選ぶ", "Choose a cover"))
        .accessibilityIdentifier("profileEdit.cover")
    }

    /// 写真は重ね（overlay）に置く——引き伸ばした写真を直に包むと、横長のカバーで行の幅が画面より広くなる
    private var coverPhoto: some View {
        Color.clear
            .overlay {
                if let coverImage {
                    Image(uiImage: coverImage).resizable().scaledToFill()
                } else {
                    RemoteImage(url: coverURL)
                }
            }
            // 人のページと同じ黒の掛け（上端の黒と、下端で地の黒へ溶ける）
            .overlay { ProfileCoverFade().allowsHitTesting(false) }
            .clipped()
            .overlay(alignment: .topTrailing) {
                // 写真の上なのでガラスに白の字
                Label(L("カバーを変える", "Change cover"), systemImage: "photo")
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.foreground)
                    .padding(.horizontal, 12)
                    .frame(minHeight: JPHeight.inlineButton)
                    .jpGlass(in: Capsule())
                    .padding(10)
                    .accessibilityHidden(true)
            }
    }

    /// カバーが無いとき（自分にだけ見える額縁・マイページと同じ真鍮の細い縁）
    private var coverFrame: some View {
        VStack(spacing: 6) {
            Image(systemName: "photo")
                .font(.system(size: 20, weight: .light))
            Text(L("カバーを選ぶ", "Choose a cover"))
                .font(JPFont.body.weight(.semibold))
            Text(L("選ぶまで、ほかの人には何も出ません", "Others see nothing here until you choose one"))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
        }
        .foregroundStyle(WebTheme.accent)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(RoundedRectangle(cornerRadius: JPRadius.m)
            .strokeBorder(WebTheme.accent.opacity(0.8), lineWidth: 1)
            .padding(10))
    }

    // MARK: アイコン

    private var avatarButton: some View {
        Button(action: onAvatar) {
            Group {
                if let avatarImage {
                    Image(uiImage: avatarImage).resizable().scaledToFill()
                } else {
                    FaceImage(url: avatarURL, name: name, username: username)
                }
            }
            .frame(width: Self.avatarSide, height: Self.avatarSide)
            .background(WebTheme.card)
            .clipShape(Circle())
            // 人のページと同じ、選んだ色の輪（見えにくい色は出さない・`ProfileColorRing`）。打っている色をそのまま
            .profileColorRing(themeColor, probe: "profileEdit.colorRing")
            .coverCutout(showsCover)
            // どこを押せば変わるかを絵で言う（白い丸に墨のカメラ・黒 3pt の縁）
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "camera")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WebTheme.accentText)
                    .frame(width: 28, height: 28)
                    .background(Color.white, in: Circle())
                    .overlay(Circle().strokeBorder(Color.black, lineWidth: 3).padding(-3))
                    .offset(x: 2, y: 2)
            }
            .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
            .contentShape(Circle())
        }
        .disabled(disabled)
        .accessibilityLabel(L("アイコンを変える", "Change avatar"))
        .accessibilityIdentifier("profileEdit.avatar")
    }

    // MARK: 名前

    private var nameLine: some View {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return HStack(spacing: 6) {
            Text(trimmed.isEmpty ? "—" : trimmed)
                .font(JPFont.screenTitle)
                .foregroundStyle(Color.white)
                .lineLimit(2)
            NameMarks(profile: profile, nameSize: 26, relativeTo: .title, fit: .mincho, showsBadge: true)
        }
        .accessibilityElement(children: .combine)
    }
}
