import SwiftUI

/// 写真詳細の下の帯の、コメントの欄と送信ボタン（v2 の板 PhotoDetail: 丸い欄 44 と白い丸の送信 44）。
///
/// **打ちかけの文（`CommentDraft`）はこの部品だけが見る**（2026-12-13 判断）。写真詳細の画面全体が
/// 文を見ていたので、1文字打つたびに写真・コメント一覧・操作の段まで描き直していた。見た目と動きは前と同じ
struct CommentInputRow: View {
    @ObservedObject var draft: CommentDraft
    var focus: FocusState<Bool>.Binding
    /// 送っている間・コメントを読み直している間（押せない）
    let isBusy: Bool
    let onSend: () -> Void
    /// 打ちかけの `@…` に合う候補（札 #901）。無ければ候補を出さない
    var mentionCandidates: (String) -> [CommentMentions.Candidate] = { _ in [] }
    var onPickMention: (CommentMentions.Candidate) -> Void = { _ in }
    /// 初めて `@` を打った（フォロー中の人をここで読む）
    var onMentionStart: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            if focus.wrappedValue, let query = CommentMentions.activeQuery(in: draft.text) {
                let candidates = mentionCandidates(query)
                if !candidates.isEmpty {
                    MentionCandidatePanel(candidates: candidates, onPick: onPickMention)
                        .transition(.opacity)
                }
            }
            field
        }
        .animation(.easeOut(duration: 0.15), value: CommentMentions.activeQuery(in: draft.text) == nil)
        .onChange(of: CommentMentions.activeQuery(in: draft.text) != nil) { _, typing in
            if typing { onMentionStart() }
        }
    }

    private var field: some View {
        HStack(spacing: JPSpace.xs) {
            JPTextField(L("コメントを書く", "Write a comment"), text: $draft.text, axis: .vertical)
                .focused(focus)
                // **サーバーの上限で止める。** 超えたぶんは黙って切られ、送った文と同じとして
                // 下書きも消えるので、後ろが二度と戻らなかった（Web は maxLength=500）
                .onChange(of: draft.text) { old, value in
                    let kept = PostLimits.limited(old: old, new: value, limit: PostLimits.comment)
                    if kept != value { draft.text = kept }
                }
                .lineLimit(1...4)
                .font(.subheadline)
                .padding(.horizontal, JPSpace.m)
                .padding(.vertical, 11)
                .frame(minHeight: WebTheme.minTapTarget)
                // v2 の板: 入力欄の地（surface-2）と白 8% の縁
                .background(WebTheme.sheet, in: Capsule())
                .overlay(Capsule().strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
                .accessibilityIdentifier("photo.commentField")
            let canSend = !(isBusy
                            // 空の判定は `postComment` と同じ（改行だけでも押せない）
                            || draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button {
                onSend()
            } label: {
                // **白い丸に墨の印**（v2 の板）。下の帯は写真の上を流れるので真鍮を置かない
                // （CLAUDE.md: 写真詳細のコメント送信は白）
                Image(systemName: "paperplane.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(WebTheme.accentText)
                    .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                    .background(WebTheme.accentBackground, in: Circle())
                    // 送れない間は薄く（形は同じまま・押せないことは読み上げの「無効」でも伝わる）
                    .opacity(canSend ? 1 : 0.4)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Labels.Common.send)
            .accessibilityIdentifier("photo.commentSend")
            // コメントを読み直している間も押せない（`postComment` は黙って断るので、押せる形にしない）
            .disabled(!canSend)
        }
    }
}

/// `@` を打ったときに欄の上に出す候補（札 #901・案の模型: 行 52、顔 32、名前 14 の太字、理由 12 の白 60%）。
/// 下の帯は写真の上を流れるので、候補は不透明の札（surface）に載せる
private struct MentionCandidatePanel: View {
    let candidates: [CommentMentions.Candidate]
    let onPick: (CommentMentions.Candidate) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(candidates.enumerated()), id: \.element.id) { index, candidate in
                if index > 0 {
                    Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
                        .padding(.leading, 12 + 32 + JPSpace.s)
                }
                Button { onPick(candidate) } label: {
                    HStack(spacing: JPSpace.s) {
                        FaceImage(url: UserProfile.profileAssetURL(userId: candidate.uid, suffix: nil, cacheBust: nil),
                                  name: candidate.name)
                            .frame(width: 32, height: 32)
                            .clipShape(Circle())
                        VStack(alignment: .leading, spacing: 1) {
                            Text(candidate.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(WebTheme.foreground)
                                .lineLimit(1)
                            Text(candidate.reasonLabel)
                                .font(JPFont.caption)
                                .foregroundStyle(WebTheme.faint)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(candidate.name)、\(candidate.reasonLabel)")
                .accessibilityHint(L("コメントでこの人を呼びます", "Mentions this person in the comment"))
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("photo.mentionCandidate")
            }
        }
        .background(WebTheme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("メンションできる人", "People to mention"))
        .accessibilityIdentifier("photo.mentionCandidates")
    }
}
