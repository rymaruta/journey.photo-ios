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
    /// 「ひとことの候補」を決める2つ（`CommentSuggestions.shows`）。自分の写真・返信中には出さない。
    /// 既定は自分の写真の扱い（渡さない呼び元では出さない）
    var isMine = true
    var replying = false
    var placeholder = L("コメントを書く", "Write a comment")
    /// 送信の丸の色。写真の上を流れる帯は白（既定）。写真の上でない黒地の画面だけ真鍮を渡す
    var sendFill = WebTheme.accentBackground

    var body: some View {
        // 打ちかけの `@…` は1回だけ求める（1文字ごとに3回求めていた）
        let query = CommentMentions.activeQuery(in: draft.text)
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            if focus.wrappedValue, let query {
                if draft.picks.count >= CommentMentions.max {
                    // 上限に達したら黙って候補を消さず、理由を1行で言う
                    Text(L("呼べるのは\(CommentMentions.max)人までです", "You can mention up to \(CommentMentions.max) people"))
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.muted2)
                        .padding(.horizontal, JPSpace.m)
                        .transition(.opacity)
                        .accessibilityIdentifier("photo.mentionLimit")
                } else {
                    let candidates = mentionCandidates(query)
                    if !candidates.isEmpty {
                        MentionCandidatePanel(candidates: candidates, onPick: onPickMention)
                            .transition(.opacity)
                    }
                }
            }
            if CommentSuggestions.shows(text: draft.text, isMine: isMine, replying: replying) {
                suggestions
                    .transition(.opacity)
            }
            field
        }
        .animation(.easeOut(duration: 0.15), value: query == nil)
        .animation(.easeOut(duration: 0.15), value: draft.text.isEmpty)
        .onChange(of: query != nil) { _, typing in
            if typing { onMentionStart() }
        }
    }

    /// 「ひとことの候補」（2026-12-19 板「最高の案」の案6・40l）。**押すと欄に入るだけで送らない**。
    /// 札は探すや並べ替えと同じ `PillChip`（34、当たり 44）。欄に入れたら欄へ指を移し、書き足せるようにする
    private var suggestions: some View {
        FlowLayout(spacing: JPSpace.xs, lineSpacing: 0) {
            ForEach(Array(CommentSuggestions.phrases.enumerated()), id: \.offset) { index, phrase in
                PillChip(title: phrase, selected: false) {
                    draft.text = CommentSuggestions.filled(phrase, into: draft.text)
                    focus.wrappedValue = true
                }
                .accessibilityHint(L("押すとコメントの欄に入ります。送るのは送信ボタンです", "Puts this in the comment field. Send it with the send button"))
                .accessibilityIdentifier("photo.commentSuggestion.\(index)")
            }
        }
        // 札の上下の押せるだけの余白（5＋5）のぶん、並びを欄に寄せる（投稿の題の候補と同じ）
        .padding(.vertical, -PillChip.tapSlack)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("ひとことの候補", "Quick comments"))
        .accessibilityIdentifier("photo.commentSuggestions")
    }

    private var field: some View {
        HStack(spacing: JPSpace.xs) {
            JPTextField(placeholder, text: $draft.text, axis: .vertical)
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
                // 送っている間は印を回る印に替える（「空で送れない」の薄い形と見分ける）
                let sending = isBusy && !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ZStack {
                    if sending {
                        ProgressView().controlSize(.small).tint(WebTheme.accentText)
                    } else {
                        Image(systemName: "paperplane.fill")
                            .font(.body.weight(.semibold))
                    }
                }
                    .foregroundStyle(WebTheme.accentText)
                    .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                    .background(sendFill, in: Circle())
                    // 送れない間は薄く（形は同じまま・押せないことは読み上げの「無効」でも伝わる）
                    .opacity(canSend || sending ? 1 : 0.4)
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
                    // 大きな文字では2行が伸びるので、高さは下限だけ決める
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("\(candidate.name)、\(candidate.reasonLabel)", "\(candidate.name), \(candidate.reasonLabel)"))
                .accessibilityHint(L("コメントでこの人をメンションします", "Mentions this person in the comment"))
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("photo.mentionCandidate")
            }
        }
        .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.m, style: .continuous).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("メンションできる人", "People to mention"))
        .accessibilityIdentifier("photo.mentionCandidates")
    }
}
