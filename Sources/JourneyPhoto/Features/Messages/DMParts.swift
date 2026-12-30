import SwiftUI

// メッセージ（DM・第1段）の画面の部品。見た目は画面案（Artifact「メッセージ 第1段 画面案」）と
// デザインの板（DesignSystem「黒塗りの真鍮」）に合わせる。数は `DMLook` に集め、試験で見張る

/// シートで開く会話（ストーリーの「メッセージを見る」・返信の一覧の行から）
struct DMSheetTarget: Identifiable, Equatable {
    let id: String
}

/// 画面の寸法（案C を重ねた）。
///
/// **2026-11-11 作り直し（owner 承認「DM のデザイン」の案C「黒塗りに真鍮の縁」）**:
/// 受信箱の顔 48 → 52（未見のストーリーの輪を顔に描く・`DMStoryFace`）・会話の見出しの顔 28 → 32・
/// ストーリーへの返信の写真 40×52 → 104×138・送った写真の枠 220×275（4:5）・吹き出しの最大幅は画面の 78%
/// （固定の 304 をやめた）・空の受信箱の顔の列 52
enum DMLook {
    /// 入力欄・送るの丸の下の間（12pt）。2026-11-14 判断（点検「人間工学」の追加の点検・HIG Accessibility
    /// 「縁のある部品のまわりに約 12pt」）: プロフィールの「メッセージ」から積んだ会話は下の札が出る（HIG Tab bars
    /// どおり隠さない）。前は 8pt（`JPSpace.xs`）で、送るの丸と札の間が画面写真で約 10〜15pt しかなく、取り違えやすかった
    nonisolated static let composerBottomGap: CGFloat = 12
    /// 受信箱の顔（52）・リクエストの札の顔（44）・会話の見出しの顔（32）
    nonisolated static let rowAvatar: CGFloat = 52
    nonisolated static let requestAvatar: CGFloat = 44
    nonisolated static let headerAvatar: CGFloat = 32
    /// まだ会話が無い相手の、空の会話の上の顔（64・板の人の行の顔 44 より大きく、プロフィールの 88 より小さく）
    nonisolated static let newIntroAvatar: CGFloat = 64
    /// 新しいメッセージの一覧の顔（44・板 FollowList の人の行と同じ）
    nonisolated static let pickerAvatar: CGFloat = 44
    /// 空の受信箱の「フォロー中」の顔の列（52・名前は 12pt で1行・列の幅 64）
    nonisolated static let faceAvatar: CGFloat = 52
    nonisolated static let faceColumn: CGFloat = 64
    /// 送れない相手の顔の濃さ（1.1.83 観光スポット・`DMPeopleFacesRow.dimmed`）
    nonisolated static let unreachableFaceOpacity: Double = 0.4
    /// 受信箱の行の高さ（72）・リクエストの入口の行（76）
    nonisolated static let rowHeight: CGFloat = 72
    nonisolated static let requestEntryHeight: CGFloat = 76
    /// 未読の点（8・黒 2 の縁）。**真鍮**（黒地の上の合図・CLAUDE.md の owner の好み）
    nonisolated static let dot: CGFloat = 8
    /// 吹き出し: 角 20・付け根の角 6（続けて送った吹き出しは、つながる側も 6）・最大幅は画面の 78%・左右 14 上下 10
    nonisolated static let bubbleRadius: CGFloat = 20
    nonisolated static let bubbleTailRadius: CGFloat = 6
    nonisolated static let bubbleMaxWidthRatio: CGFloat = 0.78
    /// 自分の吹き出しの真鍮の縁（1pt・黒地 9.15:1・吹き出しの地 #1C170E と 7.77:1）
    nonisolated static let bubbleBorder: CGFloat = 1
    /// 入力欄の高さ（44）・送信の丸（44）。板の StoryViewerReply の返信欄と同じ
    nonisolated static let fieldHeight: CGFloat = 44
    nonisolated static let sendSize: CGFloat = 44
    /// リクエストの会話の案内の帯の地（画面案 `#1C170E`＝黒地に真鍮 8%）
    nonisolated static let requestBandAccentOpacity = 0.08
    /// ストーリーへの返信の写真（104×138・角 14）。2026-11-10 の 40×52 では写真が主役にならなかった
    nonisolated static let storyThumbWidth: CGFloat = 104
    nonisolated static let storyThumbHeight: CGFloat = 138
    /// 送った写真の枠（幅 220・縦 4:5＝高さ 275・角 14・縁も真鍮も載せない）。写真は切らずに、この中に全体を収め、
    /// 空いた所は会話の地のまま（写真は下の題と、送った側の端に寄せる）。
    /// 札の中身（`DMPhotoQuote`）は写真の縦横比を持たないので、枠の高さは写真ごとに変えない（会話の行が動いて見ている所がずれる）
    nonisolated static let photoWidth: CGFloat = 220
    nonisolated static let photoHeight: CGFloat = 275
    /// 見られない札（破線の枠）の最小の高さ。字が増えたら伸びる
    nonisolated static let goneCardHeight: CGFloat = 88
    /// 会話の「＋」のトレイ（案「使いづらい画面の案」1 の模型）: 高さ 360・上の角 24・
    /// 写真は 3 列・すき間 4・縦 4:5・行は 72（写真 56・角 10）。＋ の丸は 44（地は白 10%、開いている間は白に墨）
    nonisolated static let attachTrayHeight: CGFloat = 360
    nonisolated static let attachGridGap: CGFloat = 4
    nonisolated static let attachPhotoAspect: CGFloat = 4.0 / 5.0
    nonisolated static let attachRowHeight: CGFloat = 72
    nonisolated static let attachThumb: CGFloat = 56
    nonisolated static let attachPlusFillOpacity = 0.10

    /// 吹き出しの最大幅（会話の幅の 78%）。幅が読めない間（0）は 390pt の画面の値
    nonisolated static func bubbleMaxWidth(container: CGFloat) -> CGFloat {
        (container > 0 ? container : 390) * bubbleMaxWidthRatio
    }
}

/// 吹き出しの色（案C「黒塗りに真鍮の縁」）。
///
/// - 自分: accent-soft `#1C170E` の塗りに白 94% の字（15.64:1）・真鍮 1pt の縁（黒地 9.15:1）。真鍮は線だけ——
///   面に使うと、未読の点・件数・送るボタンの真鍮の合図が埋もれる（板「広い面・2つ目の塗りに真鍮を使わない」）
/// - 相手: surface-8 `#2C2C2E` に白の字（12.23:1）・縁なし
/// - 自分と相手は「右・真鍮の縁・暗い地」と「左・縁なし・灰の地」の3つで分ける（色だけにしない）
@MainActor
enum DMBubbleColors {
    static func fill(mine: Bool) -> Color { mine ? WebTheme.accentSoft : WebTheme.surface8 }
    static func text(mine: Bool) -> Color { mine ? WebTheme.text : WebTheme.foreground }
    static func border(mine: Bool) -> Color { mine ? WebTheme.accent : Color.clear }
    /// 本文の中のリンクの色（真鍮・どちらの地の上も黒地の仲間: #1C170E 7.77:1・#2C2C2E 6.07:1）
    static var link: Color { WebTheme.accent }
}

/// 未読の点（8pt の真鍮・黒 2pt の縁）。**色だけで伝えない**——行は字を太く・本文を明るくし、読み上げに「未読」
struct BrassDot: View {
    var body: some View {
        Circle().fill(WebTheme.accent).frame(width: DMLook.dot, height: DMLook.dot)
            .overlay(Circle().strokeBorder(WebTheme.background, lineWidth: 2).padding(-2))
    }
}

/// 相手の顔。退会した人は顔を出さない（灰の人型）。顔写真の無い人は名前の頭文字（`FaceImage`）。
/// `name`・`username` はサーバーの欄のまま渡す（画面の言い換え「ユーザー」などは渡さない）
struct DMAvatar: View {
    let userId: String
    var deleted = false
    var name: String? = nil
    var username: String? = nil
    let size: CGFloat

    var body: some View {
        FaceImage(url: deleted ? nil : UserProfile.profileAssetURL(userId: userId, suffix: nil, cacheBust: nil),
                  name: deleted ? nil : name, username: deleted ? nil : username)
            .frame(width: size, height: size)
            .background(WebTheme.card)
            .clipShape(Circle())
            .opacity(deleted ? 0.5 : 1)
            .accessibilityHidden(true)
    }
}

/// 未見のストーリーがある相手は、顔に真鍮の輪（ホームの輪と同じ・押すとその人のストーリー・`StoryAvatar`）。
/// 輪の無い人の顔は `plainTap` があればそれ（受信箱では会話を開く）、無ければ押せない顔（案C）。退会した人は輪を描かない
struct DMStoryFace: View {
    let userId: String
    var deleted = false
    /// 読み上げと輪に使う名前（画面に出す形）
    let name: String
    /// 頭文字のもと（サーバーの表示名と @ユーザー名のまま・`DMAvatar`）
    var faceName: String? = nil
    var username: String? = nil
    let size: CGFloat
    var plainTap: (() -> Void)?

    var body: some View {
        if deleted {
            DMAvatar(userId: userId, deleted: true, size: size)
        } else {
            StoryAvatar(userId: userId, name: name, diameter: size) {
                FaceImage(url: UserProfile.profileAssetURL(userId: userId, suffix: nil, cacheBust: nil),
                          name: faceName, username: username)
                    .background(WebTheme.card)
            } plain: {
                if let plainTap {
                    Button(action: plainTap) {
                        DMAvatar(userId: userId, name: faceName, username: username, size: size)
                            .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)
                } else {
                    DMAvatar(userId: userId, name: faceName, username: username, size: size)
                }
            }
        }
    }
}

/// 札の中の小さな印（「ストーリーへの返信」「2通」「リクエスト」）。線だけの丸札・12pt・text-3（押せない飾りなので白 12% の線）
struct DMChip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(JPFont.caption)
            .foregroundStyle(WebTheme.text3)
            .padding(.horizontal, 10)
            .padding(.vertical, 1)
            .overlay(Capsule().strokeBorder(WebTheme.border, lineWidth: JPStroke.hairline))
    }
}

/// 受信箱の1行の字と点（画面案「受信箱」を 2026-11-11 案C で作り直し）。**顔は行の外**（`DMStoryFace`・輪を押すと
/// ストーリー、行を押すと会話。1つのボタンの中にボタンを入れない）。
///
/// - 1行目: 名前（15・未読は太字）と「· 時刻」（12・text-3・等幅数字）。2行目: 抜粋（14・未読は白）
/// - 未読の点は行の右の真ん中（目が「名前 → 本文 → 点」の1本で済む）
/// - 未読は「点＋太字＋明るい本文」の3つ。既読の表示は出さない
struct DMThreadRow: View {
    let thread: DMThread
    var now = Date()

    var body: some View {
        ThreadRowText(name: DMText.name(thread.name, deleted: thread.isDeleted), dimmed: thread.isDeleted,
                      time: DMText.listTime(thread.t, now: now), excerpt: DMText.excerpt(thread), unread: thread.showsUnread)
        .frame(minHeight: DMLook.rowHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(DMThreadRow.spoken(thread, now: now))
    }

    /// 読み上げの文（「未読、名前、本文、12分前」）
    nonisolated static func spoken(_ thread: DMThread, now: Date) -> String {
        let parts = [thread.showsUnread ? L("未読", "Unread") : nil,
                     DMText.name(thread.name, deleted: thread.isDeleted),
                     DMText.excerpt(thread),
                     DMText.listTime(thread.t, now: now)].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.joined(separator: "、")
    }
}

/// 受信箱の行の字と点（1対1・グループで共通）
struct ThreadRowText: View {
    let name: String
    /// 退会した・外された（名前を沈める）
    let dimmed: Bool
    let time: String?
    let excerpt: String
    let unread: Bool

    var body: some View {
        HStack(spacing: JPSpace.s) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(name)
                        .font(JPFont.body.weight(unread ? .bold : .medium))
                        .foregroundStyle(dimmed ? WebTheme.text3 : WebTheme.text)
                        .lineLimit(1)
                        .layoutPriority(1)
                    if let time {
                        Text(time)
                            .font(JPFont.caption.monospacedDigit())
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                Text(excerpt)
                    .jpSystemFont(14, weight: unread ? .medium : .regular)
                    .foregroundStyle(unread ? WebTheme.text : WebTheme.text3)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if unread {
                BrassDot()
            } else {
                Color.clear.frame(width: DMLook.dot, height: DMLook.dot)
            }
        }
    }
}

/// 会話の読み込み中と、読めなかったとき（1対1・グループで共通）
struct DMPendingThread: View {
    let failed: Bool
    let isOffline: Bool
    let retry: () -> Void

    var body: some View {
        ScrollView {
            if !failed {
                JPLoadingState(kind: .bubbles).padding(.horizontal, JPSpace.gutter)
            } else if DMOfflineStrip.showsFailure(offline: isOffline) {
                // 圏外で読めなかった回は、上の圏外の帯だけ（帯を2本重ねない・つながったら読み直す）
                ErrorBanner(title: L("会話を読み込めませんでした", "Couldn't load the conversation"),
                            message: DMText.loadFailedMessage, retry: retry)
                    .padding(.top, JPSpace.emptyTop)
            }
        }
        .frame(maxHeight: .infinity)
    }
}

/// 「フォロー中」の顔の列（案C の空の受信箱）。顔 52・名前 12pt 1行・横に流す。押すとその人との会話
/// （最初の1通が 4 → 3 押しになる: 吹き出し → 顔 → 送信）。**写真の「送る」のシートの送る相手の列と同じ形にする**
/// （別の担当の枝 `claude/sns-share-reply`）
struct DMPeopleFacesRow: View {
    let people: [FollowUser]
    /// 送る前に送れないと分かる相手（1.1.83 観光スポット・`DMSpotShare.unreachablePeers`）。顔を薄くする。
    /// 押せば呼ぶ側が理由を知らせる（送らない）
    var dimmed: Set<String> = []
    let onPick: (FollowUser) -> Void

    init(people: [FollowUser], dimmed: Set<String> = [], onPick: @escaping (FollowUser) -> Void) {
        self.people = people
        self.dimmed = dimmed
        self.onPick = onPick
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: JPSpace.xs) {
                ForEach(people) { user in
                    Button { onPick(user) } label: {
                        VStack(spacing: 6) {
                            DMAvatar(userId: user.id, name: user.deleted == true ? nil : user.name,
                                     username: user.deleted == true ? nil : user.username, size: DMLook.faceAvatar)
                            Text(user.displayName)
                                .font(JPFont.caption)
                                .foregroundStyle(WebTheme.text2)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .frame(width: DMLook.faceColumn)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                        .opacity(dimmed.contains(user.id) ? DMLook.unreachableFaceOpacity : 1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("\(user.displayName)さんにメッセージ", "Message \(user.displayName)"))
                    .accessibilityIdentifier("dm.face")
                }
            }
            .padding(.horizontal, JPSpace.gutter)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dm.faces")
    }
}

/// 圏外の帯（画面案「圏外」・共通の `OfflineBanner` の形で、左右 16 の余白を付けて置く）
struct DMOfflineStrip: View {
    let text: String

    /// 読めなかった知らせ（「もう一度」の帯）を出すか。**圏外なら出さない**——上の圏外の帯が言っていて、
    /// つながったら読み直す（帯を2本重ねない・探すの場所の段の「読み込めませんでした」の帯と同じ決まり）
    static func showsFailure(offline: Bool) -> Bool { !offline }

    var body: some View {
        OfflineBanner(title: text)
            .padding(.horizontal, JPSpace.gutter)
            .padding(.bottom, JPSpace.xs)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// 画面の下に出す短い知らせ（承認しました ›メッセージを見る・画面案「承認した直後」）。
/// 共通の `ToastCenter` は押せる一手を持たないので、この画面の中に置く。4秒で消える
struct DMActionToast: View {
    let text: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: JPSpace.s) {
            Image(systemName: "checkmark")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(WebTheme.success)
                .accessibilityHidden(true)
            Text(text)
                .jpSystemFont(14)
                .foregroundStyle(WebTheme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 2) {
                        Text(actionTitle)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                    }
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.foreground)
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dm.toast.action")
            }
        }
        .padding(.leading, JPSpace.m)
        .padding(.trailing, JPSpace.xs)
        .padding(.vertical, JPSpace.xs)
        .frame(minHeight: 52)
        .background(WebTheme.surface4, in: RoundedRectangle(cornerRadius: JPRadius.m))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.m).strokeBorder(WebTheme.border, lineWidth: JPStroke.hairline))
        .shadow(color: Color.black.opacity(0.45), radius: 12, y: 8)
        .padding(.horizontal, JPSpace.gutter)
        .padding(.bottom, JPSpace.xs)
        .accessibilityElement(children: .contain)
    }

    /// 出している時間（画面案「4 秒」）
    nonisolated static let duration: Duration = .seconds(4)
}

/// 送信欄（画面案: 欄 44・送る丸 44。案内・断りの文は欄の上）。**1対1とグループの会話で同じ部品**（札 #582 で
/// `DMConversationView` から切り出した。写しを作らない）。
///
/// - 欄は surface-2 に outline の縁（黒地 3.66:1・部品の縁 3:1 以上）。断られたら縁も赤（色だけにしない: 上に印と文）
/// - 送れるときだけ真鍮の塗りに墨の矢印（7.11:1・板「写真の無い画面の主ボタン＝送信」）
/// - 入力欄・送るの丸と、その下（下の札・画面の下端）の間は 12pt（`DMLook.composerBottomGap`）
struct DMComposer<Notes: View>: View {
    /// 打ちかけの文。**見張るのはこの部品だけ**（軽量化）。会話の画面は箱を見張らずに持つので、
    /// 1字打つたびに描き直すのは欄だけ
    @ObservedObject var draft: TextDraft
    let focus: FocusState<Bool>.Binding
    /// 欄に打てるか（送れない会話では欄ごと止める）
    let canType: Bool
    /// 送るの丸を押せるか（打てて・圏外でなく・空でなく・送っている最中でない）。今の文を渡して決める
    let sendEnabled: (String) -> Bool
    /// 文が変わったとき（前の文、今の文）。上限で切る、打ちかけを覚える、断りの文を消す
    let onEdit: (String, String) -> Void
    /// 欄の上に断りの文が出ている（縁を赤に）
    let hasError: Bool
    /// 欄の読み上げ（「〜さんへのメッセージ」）
    let fieldLabel: String
    /// 欄の左の「＋」（1対1の会話だけ）。nil なら出さない
    var attach: DMComposerAttach? = nil
    let onSend: () -> Void
    @ViewBuilder let notes: () -> Notes

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            notes()
            let sendEnabled = self.sendEnabled(draft.text)
            HStack(alignment: .bottom, spacing: 6) {
                if let attach { DMAttachButton(attach: attach) }
                JPTextField(L("メッセージ", "Message"), text: $draft.text, axis: .vertical)
                    .lineLimit(1...5)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text)
                    .focused(focus)
                    .padding(.horizontal, JPSpace.m)
                    .padding(.vertical, 11)
                    .frame(minHeight: DMLook.fieldHeight)
                    .background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: DMLook.fieldHeight / 2))
                    .overlay(RoundedRectangle(cornerRadius: DMLook.fieldHeight / 2)
                        .strokeBorder(hasError ? WebTheme.danger : WebTheme.outline, lineWidth: JPStroke.hairline))
                    .disabled(!canType)
                    .accessibilityLabel(fieldLabel)
                    .accessibilityIdentifier("dm.field")
                Button(action: onSend) {
                    Image(systemName: "arrow.up")
                        .font(JPFont.headline)
                        .foregroundStyle(sendEnabled ? WebTheme.accentText : Color.white.opacity(0.5))
                        .frame(width: DMLook.sendSize, height: DMLook.sendSize)
                        .background(sendEnabled ? WebTheme.accentFill : Color.white.opacity(0.16), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!sendEnabled)
                .accessibilityLabel(Labels.Common.send)
                .accessibilityIdentifier("dm.send")
            }
        }
        .onChange(of: draft.text) { old, new in onEdit(old, new) }
        .padding(.horizontal, JPSpace.s)
        .padding(.top, JPSpace.xs)
        .padding(.bottom, DMLook.composerBottomGap)
        .background(WebTheme.background, ignoresSafeAreaEdges: .bottom)
        .overlay(alignment: .top) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
    }
}

/// 送信欄の「＋」の状態（開いているか・押せるか・押したとき）
struct DMComposerAttach {
    let open: Bool
    let enabled: Bool
    let toggle: () -> Void
}

/// 送信欄の左の「＋」（模型: 丸 44・地は白 10% に白の ＋。開いている間は白の地に墨・送るの丸と同じ大きさ）。
/// 押せない（承認前）ときは薄くし、読み上げで訳を言う（色だけにしない）
struct DMAttachButton: View {
    let attach: DMComposerAttach

    var body: some View {
        Button(action: attach.toggle) {
            Image(systemName: "plus")
                .font(JPFont.headline)
                .foregroundStyle(attach.open ? WebTheme.accentText : WebTheme.foreground)
                .frame(width: DMLook.sendSize, height: DMLook.sendSize)
                .background(attach.open ? WebTheme.foreground : Color.white.opacity(DMLook.attachPlusFillOpacity),
                            in: Circle())
                .opacity(attach.enabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(!attach.enabled)
        .animation(.easeOut(duration: 0.2), value: attach.open)
        .accessibilityLabel(attach.open ? L("写真や場所を閉じる", "Close photos and places") : DMAttach.plusLabel)
        .accessibilityHint(attach.enabled ? "" : DMAttach.lockedHint)
        .accessibilityValue(attach.open ? L("開いています", "Open") : "")
        .accessibilityIdentifier("dm.attach")
    }
}

/// 送った写真の札。**1対1とグループの会話で同じ部品**（2026-11-20 に `DMConversationView` から切り出した）。
/// 見られる写真は幅 220・4:5 の枠に全体を収める・角 14（縁も真鍮も載せない・写真が主役）で、下の黒地に題と撮影地。押すと写真の詳細。
/// 見られない（消した・非公開・範囲の外・ブロック）は破線の枠と「写真は表示できません」。
/// 中身が分からない（古い通・送った直後）は言い切らず「写真を送りました／届きました」（`DMPhotoCardState`）。
/// **画像のファイルは渡さない**（札の縮小版を見せて、持ち主の写真の頁へ連れて行くだけ・CLAUDE.md「他人の写真は、その人のもの」）
struct DMPhotoCard<Menu: View>: View {
    let message: DMMessage
    let blocked: Set<String>
    /// 写真を探している最中（二度押しで重ねない）
    let opening: Bool
    /// 長押しのメニューを付けるか（1対1の自分の通の「送信を取り消す」）
    var menuEnabled = false
    let onOpen: (DMPhotoQuote) -> Void
    @ViewBuilder var menu: () -> Menu
    /// 枠の中に敷かれた写真の大きさ（読めるまで nil＝枠ぜんぶを押せる）
    @State private var photoSize: CGSize?

    var body: some View {
        let mine = message.mine
        VStack(alignment: mine ? .trailing : .leading, spacing: 6) {
            switch DMPhotoCardState.of(message, blocked: blocked) {
            case .live(let quote):
                livePhoto(quote, mine: mine)
            case .gone:
                placeholder(L("写真は表示できません", "This photo isn't available"), identifier: "dm.photoCard.gone")
            case .unknown, .none:
                placeholder(DMText.photoOnlyText(mine: mine), identifier: "dm.photoCard.unknown")
            }
        }
        .modifier(DMContextMenuIf(enabled: menuEnabled, menu: menu))
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
        .padding(.top, JPSpace.xxs)
    }

    @ViewBuilder
    private func livePhoto(_ quote: DMPhotoQuote, mine: Bool) -> some View {
        Button { onOpen(quote) } label: {
            RemoteImage(url: quote.imageURL, contentMode: .fit, alignment: mine ? .bottomTrailing : .bottomLeading,
                        onLayout: { photoSize = $0 }, letterbox: WebTheme.background, photoRadius: JPRadius.m)
                .frame(width: DMLook.photoWidth, height: DMLook.photoHeight)
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
                // 押せるのは写真の所だけ（空いた所を押しても開かない）。大きさは押せる形にだけ使い、並びは変えない
                .contentShape(DMPhotoHitShape(photo: photoSize, trailing: mine))
        }
        .buttonStyle(.plain)
        .disabled(opening)
        .accessibilityLabel(DMText.photoSpoken(title: quote.title, location: quote.location, mine: mine))
        .accessibilityHint(L("写真を開きます", "Opens the photo"))
        .accessibilityIdentifier("dm.photoCard.live")
        if quote.title != nil || quote.location != nil {
            VStack(alignment: mine ? .trailing : .leading, spacing: 2) {
                if let title = quote.title {
                    Text(title)
                        .font(JPFont.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.text)
                        .lineLimit(2)
                }
                if let location = quote.location {
                    Text(L("撮影地 \(location)", "Taken in \(location)"))
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .lineLimit(1)
                }
            }
            .multilineTextAlignment(mine ? .trailing : .leading)
            .frame(maxWidth: DMLook.photoWidth, alignment: mine ? .trailing : .leading)
            .accessibilityHidden(true)
        }
    }

    /// 写真の代わりの破線の枠（見られない・分からない）
    private func placeholder(_ text: String, identifier: String) -> some View {
        DMGoneCard(text: text, systemImage: "photo", identifier: identifier)
    }
}

/// 会話の写真の押せる形: 枠の下の端、送った側に寄せた写真の所。細い写真でも 44pt を割らない
struct DMPhotoHitShape: Shape {
    let photo: CGSize?
    let trailing: Bool

    func path(in rect: CGRect) -> Path {
        Path { $0.addRect(Self.hitRect(photo: photo, trailing: trailing, in: rect)) }
    }

    nonisolated static func hitRect(photo: CGSize?, trailing: Bool, in rect: CGRect) -> CGRect {
        guard let photo, photo.width > 0, photo.height > 0 else { return rect }
        let width = min(rect.width, max(photo.width, WebTheme.minTapTarget))
        let height = min(rect.height, max(photo.height, WebTheme.minTapTarget))
        return CGRect(x: trailing ? rect.maxX - width : rect.minX, y: rect.maxY - height, width: width, height: height)
    }
}

/// 見られない札の破線の枠（幅 220・高さは 88 以上・角 14）。大きな文字や英語で字が欠けないよう、高さは最小だけ決める。写真と旅行プランの札で同じ形
struct DMGoneCard: View {
    let text: String
    let systemImage: String
    let identifier: String

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(JPFont.caption)
            .foregroundStyle(WebTheme.text3)
            .multilineTextAlignment(.center)
            .padding(.horizontal, JPSpace.xs)
            .padding(.vertical, JPSpace.xs)
            .frame(width: DMLook.photoWidth)
            .frame(minHeight: DMLook.goneCardHeight)
            .overlay(
                RoundedRectangle(cornerRadius: JPRadius.m)
                    .strokeBorder(WebTheme.outline, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            )
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(identifier)
    }
}

extension DMPhotoCard where Menu == EmptyView {
    init(message: DMMessage, blocked: Set<String>, opening: Bool, onOpen: @escaping (DMPhotoQuote) -> Void) {
        self.init(message: message, blocked: blocked, opening: opening, menuEnabled: false, onOpen: onOpen, menu: { EmptyView() })
    }
}

/// 長押しのメニューを、付けてよいときだけ付ける（相手の札にはメニューを出さない）
struct DMContextMenuIf<Menu: View>: ViewModifier {
    let enabled: Bool
    @ViewBuilder let menu: () -> Menu

    func body(content: Content) -> some View {
        if enabled {
            content.contextMenu { menu() }
        } else {
            content
        }
    }
}

/// 写真の札を押したときに写真を探す（1対1・グループで同じ）: 公開の一覧（`fetchPhotos`・控えを使う）→ 公開範囲を絞った写真のうち
/// 自分に見えるぶん（`/feed/restricted`）→ 自分の写真、の順。**単体で写真を読む口は無い**ので、どれにも無ければ nil
@MainActor
enum DMPhotoOpen {
    nonisolated static var notFoundMessage: String { L("この写真はここから開けません", "This photo can't be opened from here") }
    /// 探す途中で読めなかった回（「開けません」と言い切らない）
    nonisolated static var failedMessage: String { L("写真を読み込めませんでした。もう一度お試しください", "Couldn't load the photo. Please try again.") }

    enum Outcome {
        case found(Photo, isPublic: Bool)
        /// どこを読んでも無かった
        case notFound
        /// どこにも無く、途中で読めない所があった（通信の失敗）
        case failed

        /// 見つからなかったときに出す1行（見つかったら nil）
        var message: String? {
            switch self {
            case .found: return nil
            case .notFound: return DMPhotoOpen.notFoundMessage
            case .failed: return DMPhotoOpen.failedMessage
            }
        }
    }

    static func find(_ quote: DMPhotoQuote, environment: AppEnvironment, me: String?) async -> Outcome {
        var missed = false
        let feed: [Photo]
        do { feed = try await environment.gallery.fetchPhotos() } catch { feed = []; missed = true }
        if let found = feed.first(where: { $0.id == quote.id }) { return .found(found, isPublic: true) }
        // 公開範囲を絞った写真（フォロワー・親しい友達）は公開の一覧に無い。自分に見えるぶんを読む
        let restricted: [Photo]
        do { restricted = try await environment.photos.restrictedFeed() } catch { restricted = []; missed = true }
        if let found = restricted.first(where: { $0.id == quote.id }) { return .found(found, isPublic: false) }
        if me != nil && quote.ownerId == me {
            var own: Photo?
            do { own = try await environment.photos.myPhoto(id: quote.id) } catch { missed = true }
            if let own { return .found(own, isPublic: false) }
        }
        return missed ? .failed : .notFound
    }
}

/// 欄の上の1行（断りは赤の字＋印、案内は白 82%）。**色だけにしない**（印と文で伝える）
struct DMNoteRow: View {
    let text: String
    let error: Bool

    var body: some View {
        HStack(alignment: .top, spacing: JPSpace.xs) {
            Image(systemName: error ? "exclamationmark.circle" : "info.circle")
                .font(JPFont.footnote)
                .padding(.top, 1)
                .accessibilityHidden(true)
            Text(text)
                .font(JPFont.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(error ? WebTheme.danger : WebTheme.muted)
        .padding(.horizontal, JPSpace.xxs)
        .accessibilityElement(children: .combine)
    }
}
