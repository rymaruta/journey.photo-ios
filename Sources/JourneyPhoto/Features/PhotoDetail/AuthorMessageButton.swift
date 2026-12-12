import SwiftUI

/// 写真の頁の作者の行の「メッセージ」（2026-12-11 owner 決定・札 #875 の 2・#767）。
///
/// 前は名前を押して人の頁へ行き、「メッセージ」を押す 2回で、会話にこの写真は出なかった。
/// 作者の行から 1回で、この写真の札が欄の上に入った会話を開く（`DMPhotoDraft`）。
///
/// 出す決まりは**今の DM の決まりのまま**（`DMStart.showsMessageButton`・人の頁と同じ）: ログイン中で、自分の写真ではなく、
/// ブロックの関係になく、フォローしていると分かっているときだけ（サーバーは相手をフォローしている人からの新しい会話しか
/// 受けない。分からない間は出さない＝押して断られる体験を作らない）
enum AuthorMessage {

    static func shows(postPreview: Bool, viewerId: String?, ownerId: String, isMine: Bool,
                      isFollowing: Bool?, blocked: Set<String>) -> Bool {
        guard !postPreview, !isMine else { return false }
        return DMStart.showsMessageButton(viewerId: viewerId, userId: ownerId, isFollowing: isFollowing == true,
                                          blocked: blocked)
    }

    /// 会話に持っていく写真の札。**全体に公開した写真だけ**（今の「送る」と同じ・`canSendPhoto`）。
    /// それ以外の写真では札を付けずに会話だけ開く。題が無い写真は撮影地の短い呼び名で呼ぶ（`DMPhotoDraftRules.lead`）
    static func draft(photoId: String, ownerId: String, title: String, location: String?, imageURL: URL?,
                      canQuote: Bool) -> DMPhotoDraft? {
        guard canQuote, !photoId.isEmpty else { return nil }
        return DMPhotoDraft(photoId: photoId, ownerId: ownerId, photoTitle: title, location: location, imageURL: imageURL)
    }

    /// 会話から開いた写真の作者が、その会話の相手か（id は大文字小文字を区別しない・`DMStart` のほかの比べ方と同じ）
    static func isConversationPeer(_ peer: String?, ownerId: String) -> Bool {
        guard let peer, !peer.isEmpty else { return false }
        return peer.lowercased() == ownerId.lowercased()
    }

    /// 読み上げのヒント（押すと何が起きるかを言う）
    static func hint(quoting: Bool) -> String {
        quoting ? L("この写真を付けて、この人とのメッセージを開きます", "Opens your messages with this person, with this photo attached")
                : DMStart.messageHint(fromConversation: false)
    }
}

/// 写真の頁の作者の行（2026-12-11 札 #875: `PhotoDetailView` から分けた）。顔・名前・@ユーザー名と、右にフォロー・メッセージ。
///
/// 認証の印と Pro マークは名前の横に出す（`NameMarks`・名前 15 に合わせる）。選んだバッジはここには出さない
/// （プロフィールの頁だけ・2026-10-09 判断）。@ユーザー名は取れたときだけ（「@」だけの行を作らない）。
///
/// **並べ方は3つ**（`ViewThatFits`。上から収まるものを使う）:
/// 1. 名前を切らずに、右に「フォロー中」「メッセージ」
/// 2. 名前が長いと「メッセージ」を印だけ（44×44・読み上げは「メッセージ」）にして名前を見せる（2026-12-11 確かめ役）
/// 3. それでも収まらなければ、名前の方を1行で切る（ボタンは切らない）
/// 大きな文字（アクセシビリティの大きさ）では、名前を2行まで折り返し、ボタンは名前の下の行（案8・板 P120LargeText）
struct PhotoAuthorRow<Follow: View>: View {

    let ownerId: String
    let owner: UserProfile?
    let photoDisplayName: String?
    let me: String?
    let showsFollow: Bool
    let showsMessage: Bool
    let draft: DMPhotoDraft?
    /// 会話から開いた写真で、作者がその会話の相手なら来た会話へ戻す（`DMStart.messageAction`）。それ以外は nil
    var backToConversation: (() -> Void)? = nil
    @ViewBuilder let follow: () -> Follow

    @Environment(\.dynamicTypeSize) private var typeSize

    private var name: String { AuthorName.shown(profile: owner, photoDisplayName: photoDisplayName) }
    /// 名前と @ユーザー名の行数。大きな文字では2行まで（`LargeTextLayout`）
    private var nameLines: Int { LargeTextLayout.nameLines(isAccessibilitySize: typeSize.isAccessibilitySize) }

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                HStack(spacing: 10) { identity }
                buttons(compact: false)
            }
        } else {
            ViewThatFits(in: .horizontal) {
                line(compact: false)
                line(compact: true)
            }
        }
    }

    private func line(compact: Bool) -> some View {
        HStack(spacing: 10) {
            identity
            Spacer(minLength: JPSpace.xs)
            buttons(compact: compact)
                .fixedSize()
        }
    }

    /// 右のボタン: フォロー ＋ メッセージ。間は 8（当たりの中心は 50 以上離れる）
    private func buttons(compact: Bool) -> some View {
        HStack(spacing: JPSpace.xs) {
            if showsFollow { follow() }
            if showsMessage {
                AuthorMessageButton(me: me, ownerId: ownerId, ownerName: name, ownerUsername: owner?.username,
                                    draft: draft, iconOnly: compact, backToConversation: backToConversation)
            }
        }
    }

    /// 顔と名前（顔と名前は別のボタン）
    @ViewBuilder
    private var identity: some View {
        // **作者にストーリーがあれば顔に輪を描き、押すとその人のストーリーから**（2026-10-22・`StoryAvatar`）。
        // 輪の無い人の顔は今までどおりプロフィールへ。顔と名前を別のボタンに分けた（輪を押してプロフィールへ行かないように）
        StoryAvatar(userId: ownerId, name: name, diameter: PhotoDetailView.authorAvatarSize) {
            face
        } plain: {
            NavigationLink {
                UserProfileView(userId: ownerId)
            } label: {
                face
                    // v2 の板: 40pt（押せる高さは行の 44pt）
                    .frame(width: PhotoDetailView.authorAvatarSize, height: PhotoDetailView.authorAvatarSize)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
                    // **輪のあるときと同じ 44 の幅**（`StoryAvatar` の輪は 44 四方）。輪の有無で名前が
                    // 4pt ずれていた（2026-10-22 の確かめ）
                    .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // 名前のリンクと同じ行き先なので、読み上げは名前の方だけ
            .accessibilityHidden(true)
        }
        NavigationLink {
            UserProfileView(userId: ownerId)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(name)
                        // v2 の板: 15px の太字（以前は 13）
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.foreground)
                        .lineLimit(nameLines)
                    // 公式の封印と Pro マークだけ。大きさは名前の字（15・subheadline）に合わせる（`NameMarks` の注記）
                    NameMarks(profile: owner, nameSize: JPTypeScale.body, relativeTo: .subheadline)
                }
                if let username = owner?.username, !username.isEmpty {
                    Text("@\(username)")
                        // v2 の板: 12px・黒地の灰（写真の下なので不透明の `text3`）
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .lineLimit(nameLines)
                }
            }
            // アイコンを 34pt にしても、押せる高さは 44pt を保つ
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // 実機の絵の道しるべ（`ScreenshotTests`）。人のページは同じ部品で組んである——ここから撮る
        .accessibilityIdentifier("photo.author")
    }

    /// 作者の顔の写真だけ（枠と丸めは呼ぶ側・`StoryAvatar`）。頭文字は作者のプロフィールの名前、読めていなければ写真の名前
    private var face: some View {
        FaceImage(url: UserProfile.profileAssetURL(userId: ownerId, suffix: nil, cacheBust: nil),
                  name: owner?.displayName ?? photoDisplayName, username: owner?.username)
    }
}

/// 「メッセージ」。押すとこの人との会話を積む（人の頁の「メッセージ」と同じ画面・`DMConversationView`）。
///
/// 2026-12-11 判断（確かめ役「人の頁の『メッセージ』と形をそろえる」・デザインの板で決めた）: 形は人の頁と同じ
/// **線のボタン**（透明の地に白 14% の線・白の字。板 03 の「線のボタン（副ボタン）の縁」）にそろえ、高さだけは板の
/// 「行の中の小ボタン（フォロー、プロフィールを編集）は見た目 36、13pt Semibold、当たり 44」に従う（人の頁の 40 は
/// 見出しのボタンの決まり）。土台は `jpOutlineButton(.inline)`。印だけのときは同じ線の 36 の丸（当たり 44×44）
struct AuthorMessageButton: View {

    let me: String?
    let ownerId: String
    let ownerName: String?
    let ownerUsername: String?
    let draft: DMPhotoDraft?
    /// 作者の行が狭いとき: 印だけ（名前を見せるため・読み上げは「メッセージ」のまま）
    var iconOnly = false
    /// 会話から開いた写真で、作者がその会話の相手のとき: 積まずに来た会話へ戻す
    var backToConversation: (() -> Void)? = nil

    var body: some View {
        if let backToConversation {
            Button(action: backToConversation) { label }
                .buttonStyle(.plain)
                .accessibilityLabel(DMText.messageButtonTitle)
                .accessibilityHint(DMStart.messageHint(fromConversation: true))
                .accessibilityIdentifier("photo.message")
        } else if let id = DMStart.conversationId(me: me, peer: ownerId) {
            NavigationLink {
                DMConversationView(conversationId: id,
                                   startingWith: DMPeerSeed(id: ownerId, name: ownerName, username: ownerUsername),
                                   quoting: draft)
            } label: {
                label
            }
            .buttonStyle(.plain)
            .accessibilityLabel(DMText.messageButtonTitle)
            .accessibilityHint(AuthorMessage.hint(quoting: draft != nil))
            .accessibilityIdentifier("photo.message")
        }
    }

    @ViewBuilder
    private var label: some View {
        if iconOnly {
            Image(systemName: "bubble.left")
                .font(JPOutlineSize.inline.font)
                .foregroundStyle(JPOutlineTone.plain.text)
                .frame(width: JPOutlineSize.inline.height, height: JPOutlineSize.inline.height)
                .overlay(Circle().strokeBorder(JPOutlineTone.plain.border, lineWidth: JPStroke.hairline))
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        } else {
            HStack(spacing: JPSpace.xxs + 1) {
                Image(systemName: "bubble.left")
                    .accessibilityHidden(true)
                Text(DMText.messageButtonTitle)
            }
            .jpOutlineButton(.inline)
        }
    }
}
