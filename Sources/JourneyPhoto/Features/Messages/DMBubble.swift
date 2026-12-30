import SwiftUI
import UIKit

// 会話の吹き出しまわりの部品（吹き出し・送っている1通の行・日付の区切り・時刻）。1対1とグループの会話で同じ部品。
// 2026-12-11（札 #875）: `DMConversationView.swift` が 1,480 行になったので、見た目と動きを変えずにここへ分けた

/// 吹き出し1つ（2026-11-11 案C「黒塗りに真鍮の縁」・`DMBubbleColors`）。
///
/// - 自分は accent-soft の塗り＋真鍮 1pt の縁＋白の字・右下の角 6。相手は surface-8・白の字・左下の角 6
/// - 続けて送った吹き出し（`joinsPrevious`）は、上の付け根の側の角も 6 に詰めて1かたまりに見せる
/// - 最大幅は会話の幅の 78%（`maxWidth`）
/// - 本文の URL は押せるリンク（真鍮・下線・`DMLinks`）。このサイトの写真、人、観光スポットなどは会話の上に積み
///   （`ConversationLinks`）、ほかは Safari で開く
/// - 送っている最中は薄く、送れなかったら破線の縁＋「送れませんでした ・ もう一度送る」（真鍮の下線・当たり 44）
struct DMBubble: View {
    let text: String
    let mine: Bool
    let time: String?
    var joinsPrevious = false
    var maxWidth: CGFloat = DMLook.bubbleMaxWidth(container: 0)
    var outgoing: DMOutgoing.Phase? = nil
    var onRetry: (() -> Void)? = nil
    /// 受け取った人が付けたハート（2026-12-19 案7・`DMHeart`）。吹き出しの右下に小さな白いハート（板 40n）
    var heart = false
    /// 相手の名前（1対1の会話の相手の吹き出しを、名前で読み上げる）。nil や空なら「相手」
    var peerName: String? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: mine ? .trailing : .leading, spacing: 2) {
            Text(Self.linked(text))
                .font(JPFont.body)
                .lineSpacing(3)
                .foregroundStyle(DMBubbleColors.text(mine: mine))
                .tint(DMBubbleColors.link)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(DMBubbleColors.fill(mine: mine), in: shape)
                .overlay {
                    if failedReason != nil {
                        shape.stroke(WebTheme.danger, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    } else if mine {
                        shape.stroke(DMBubbleColors.border(mine: true), lineWidth: DMLook.bubbleBorder)
                    }
                }
                .opacity(outgoing == .sending ? 0.6 : 1)
                .overlay(alignment: .bottomTrailing) {
                    if heart {
                        heartBadge
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
                    }
                }
                .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.55), value: heart)
                .frame(maxWidth: maxWidth, alignment: mine ? .trailing : .leading)
                .accessibilityLabel(spokenText)
            if let time {
                Text(time)
                    .font(JPFont.caption.monospacedDigit())
                    .foregroundStyle(WebTheme.text3)
                    .padding(.horizontal, JPSpace.xxs)
                    // ハートが吹き出しの下へ 14 はみ出すので、時刻はその下へ（板 40n: margin-top 10）
                    .padding(.top, heart ? Self.heartDrop - 4 : 0)
                    .accessibilityHidden(true)
            } else if heart {
                Color.clear.frame(height: Self.heartDrop - 2)
            }
            DMOutgoingStatus(phase: outgoing, onRetry: onRetry)
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }

    /// 吹き出しの右下のハート（板 40n: 28×24 の丸札・地は surface-2・白 14% の縁・白い塗りのハート 14）。
    /// 吹き出しの右端から 6 外へ、下端から 14 下へはみ出す。**白のまま**（いいねのハートと同じ色・CLAUDE.md）
    private var heartBadge: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(minWidth: 28, minHeight: 24)
            // 高さ 24 の丸札（角 12）。押すボタンではないので線のボタンの部品（`jpOutlineButton`）は使わない
            .background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(WebTheme.line, lineWidth: JPStroke.hairline))
            .offset(x: 6, y: Self.heartDrop)
            .accessibilityHidden(true)
    }

    /// ハートが吹き出しの下端からはみ出す量
    static let heartDrop: CGFloat = 14

    /// 本文にリンクを付けた形（見つけた URL だけ・http と https だけ）。字の並びはそのまま、リンクの所だけ印を付けてつなぐ
    static func linked(_ text: String) -> AttributedString {
        var out = AttributedString()
        var cursor = text.startIndex
        for link in DMLinks.find(in: text) {
            if cursor < link.range.lowerBound { out += AttributedString(String(text[cursor..<link.range.lowerBound])) }
            var piece = AttributedString(String(text[link.range]))
            piece.link = link.url
            #if os(iOS)
            // 真鍮の字と下線（色だけにしない）。どちらの吹き出しの地も黒地の仲間（#1C170E 7.77:1・#2C2C2E 6.07:1）
            piece[AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute.self] = .single
            piece[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = DMBubbleColors.link
            #endif
            out += piece
            cursor = link.range.upperBound
        }
        if cursor < text.endIndex { out += AttributedString(String(text[cursor...])) }
        return out
    }

    /// 送れなかった理由（送れなかった1通だけ）
    private var failedReason: String? {
        if case .failed(let reason)? = outgoing { return reason }
        return nil
    }

    private var shape: UnevenRoundedRectangle {
        let r = DMLook.bubbleRadius, tail = DMLook.bubbleTailRadius
        let top = joinsPrevious ? tail : r
        // 付け根の下は、続きがあってもなくても 6（かたまりの最後が付け根）
        let bottom = tail
        return mine
            ? UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: r, bottomTrailingRadius: bottom, topTrailingRadius: top)
            : UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: r, topTrailingRadius: r)
    }

    /// 吹き出しの「コピー」を押したあとの知らせ（1対1、グループ、旅行プランの会話で同じ・リンクのコピーの「リンクをコピーしました」と同じ形）
    nonisolated static var copiedNotice: String { L("コピーしました", "Copied") }

    /// 読み上げで誰の通かを言う語。2026-12-21 判断（細かい直し 9）: 1対1の会話の相手の吹き出しは「相手」ではなく
    /// 相手の名前で読む（見出しの名前と同じ）。名前が無いときだけ「相手」
    nonisolated static func speaker(mine: Bool, peerName: String?) -> String {
        if mine { return L("あなた", "You") }
        let name = peerName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? L("相手", "Them") : name
    }

    private var spokenText: String {
        let who = Self.speaker(mine: mine, peerName: peerName)
        switch outgoing {
        case .sending?: return "\(who): \(text)、" + L("送信中", "sending")
        case .failed?: return "\(who): \(text)、" + L("送れませんでした", "not sent")
        case nil:
            return "\(who): \(text)" + (time.map { "、\($0)" } ?? "") + (heart ? "、" + DMHeart.spoken(mine: mine) : "")
        }
    }
}

/// 送っている1通の下の行（「送信中…」・送れなかった訳と「もう一度送る」）。吹き出しと、「＋」から送った写真・
/// 観光スポットの札で同じ形（2026-12-11 に `DMBubble` から切り出した）。届いた通（`phase` が nil）は何も出さない
struct DMOutgoingStatus: View {
    let phase: DMOutgoing.Phase?
    var onRetry: (() -> Void)? = nil

    var body: some View {
        switch phase {
        case .sending?:
            Text(L("送信中…", "Sending…"))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .padding(.horizontal, JPSpace.xxs)
                .accessibilityHidden(true)
        case .failed(let reason)?:
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(WebTheme.danger)
                    .accessibilityHidden(true)
                Text(reason)
                if let onRetry {
                    Button(action: onRetry) {
                        Text(Labels.Common.sendAgain)
                            .font(JPFont.caption.weight(.semibold))
                            .underline()
                            .foregroundStyle(WebTheme.accent)
                            .padding(.horizontal, 6)
                            .frame(minHeight: WebTheme.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dm.retry")
                }
            }
            .font(JPFont.caption)
            .foregroundStyle(WebTheme.text)
        case nil:
            EmptyView()
        }
    }
}

/// 送っている・送れなかった1通（2026-12-11・札 #875）。会話の「＋」から送った写真と観光スポットと旅行プランは、送った直後から
/// 札で出す（答えが来たら同じ形の札に置き換わる）。欄に観光スポットのリンクを貼って送った1通も、はじめから札で出す
/// ——送れたあとで吹き出しが札に替わると、その分だけ会話の下が押し出される（2026-12-28 札 #1108）。ほかは吹き出し
struct DMOutgoingRow: View {
    let item: DMOutgoing
    let me: String?
    let threadWidth: CGFloat
    /// 「もう一度送る」。送り直せない会話（外されたグループ）では nil
    let onRetry: (() -> Void)?

    var body: some View {
        if let photo = item.photo {
            VStack(alignment: .trailing, spacing: 2) {
                DMPhotoCard(message: DMMessage(id: item.clientId, from: me ?? "", mine: true, text: "", t: "",
                                               photoId: photo.id, photoOnly: true, photo: photo),
                            blocked: [], opening: true, onOpen: { _ in }, menu: { EmptyView() })
                    .opacity(item.phase == .sending ? 0.6 : 1)
                // 写真の頁から持ってきた写真に文を添えた1通は、送っている間と失敗した間も文の吹き出しを出す
                // （届いた後の通と同じ並び・2026-12-11 確かめ役）。状態の一言は吹き出しの側が出す
                if item.text.isEmpty {
                    DMOutgoingStatus(phase: item.phase, onRetry: onRetry)
                } else {
                    DMBubble(text: item.text, mine: true, time: nil,
                             maxWidth: DMLook.bubbleMaxWidth(container: threadWidth), outgoing: item.phase,
                             onRetry: onRetry)
                }
            }
        } else if let plan = item.plan {
            // 旅行プランの札（2026-12-25 札 #877）。送っている間と送れなかった間は押せない（開くのは届いたあと）
            VStack(alignment: .trailing, spacing: 2) {
                DMTripPlanCard(state: DMTripPlanCardState.of(plan), mine: true, enabled: false, onOpen: { _ in })
                    .opacity(item.phase == .sending ? 0.6 : 1)
                DMOutgoingStatus(phase: item.phase, onRetry: onRetry)
            }
        } else {
            let parts = DMSpotShare.parts(in: item.text)
            VStack(alignment: .trailing, spacing: 6) {
                if let spot = parts.spot {
                    DMSpotCard(slug: spot.slug, mine: true, fallback: spot.link)
                        .opacity(item.phase == .sending ? 0.6 : 1)
                }
                if let text = parts.text {
                    DMBubble(text: text, mine: true, time: nil,
                             maxWidth: DMLook.bubbleMaxWidth(container: threadWidth), outgoing: item.phase,
                             onRetry: onRetry)
                } else {
                    DMOutgoingStatus(phase: item.phase, onRetry: onRetry)
                }
            }
        }
    }
}

/// 送れなかった1通の長押し（2026-12-21）: コピーと削除。会話から戻っても残るようにしたので、いらない1通を消せるようにした
struct DMUnsentMenu: ViewModifier {
    let item: DMOutgoing
    let onRemove: () -> Void
    @ToastSender private var toasts

    private var isFailed: Bool { item.phase != .sending }

    func body(content: Content) -> some View {
        content.modifier(DMContextMenuIf(enabled: isFailed) {
            if !item.attached && !item.text.isEmpty {
                Button {
                    UIPasteboard.general.string = item.text
                    toasts.show(DMBubble.copiedNotice)
                } label: {
                    Label(L("コピー", "Copy"), systemImage: "doc.on.doc")
                }
            }
            Button(role: .destructive, action: onRemove) {
                Label(Labels.Common.delete, systemImage: "trash")
            }
            .accessibilityIdentifier("dm.unsent.remove")
        })
    }
}

/// 日付の区切り（「今日」「昨日」「11月3日」）。両側に白 8% の細い線（2026-11-11 案C）
struct DMDayDivider: View {
    let text: String

    var body: some View {
        HStack(spacing: JPSpace.s) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
            Text(text)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize()
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
        .padding(.top, JPSpace.s)
        .padding(.bottom, JPSpace.xxs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isHeader)
    }
}

/// 写真だけの通の時刻（吹き出しの無い通・写真の下に）
struct DMTimeLabel: View {
    let text: String
    let mine: Bool

    var body: some View {
        Text(text)
            .font(JPFont.caption.monospacedDigit())
            .foregroundStyle(WebTheme.text3)
            .padding(.horizontal, JPSpace.xxs)
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .accessibilityHidden(true)
    }
}

/// 会話の下へ送るときに動きを付けるか（2026-11-18 判断・送信の取り消しのあとに画面が約 60 秒固まった件）。
///
/// 取り消しで1通外れた直後に、動きつきで下へ送ると、同じ処理で欄に文を戻して入力の印を置くのでキーボードが上がり、
/// 会話の一覧（`LazyVStack`）の配置が終わらなくなることがあった。主スレッドは 1 回の描画の中から戻らず、
/// 積みは `GraphHost.flushTransactions` → `LazyVStack` の配置の繰り返しだけ（Mac の UI テストで、取り消しを
/// くり返して数えた: 動きつきのまま 29 回中 5 回止まり、動きを外すと 22 回中 0 回）。
/// 通が増えたとき（送った・届いた）は今までどおり動きを付ける
enum DMBottomScroll {
    static func animates(from old: Int, to new: Int) -> Bool { new > old }

    /// 通が増えた・減ったとき、下へ送るか（2026-12-21）。**昔のやりとりを読んでいる間は動かさない**——いちばん下の近くにいる
    /// ときと、自分が送ったときだけ
    static func follows(isNear: Bool, sending: Bool) -> Bool { isNear || sending }
}

/// 会話の見えている所（`top` は会話の頭からの距離、`gap` はいちばん下までの残り）
struct DMScrollPoint: Equatable, Sendable {
    let top: CGFloat
    let gap: CGFloat

    init(top: CGFloat, gap: CGFloat) {
        self.top = top
        self.gap = gap
    }

    /// 会話の中身の側に付けた `onGeometryChange` から読む
    init(_ content: GeometryProxy) {
        let frame = content.frame(in: .scrollView)
        self.init(top: -frame.minY, gap: frame.maxY - (content.bounds(of: .scrollView)?.height ?? frame.maxY))
    }
}

/// いちばん下の近くにいるか。**動かしたときだけ決め直す**——届いた1通で中身が伸びた、キーボードで枠が縮んだだけなら、
/// 前の答えのまま（下にいた人は下にいるまま）。払っている間ずっと変わるので、描き直しに使わない（参照で持つ）
final class DMBottomFollow {
    /// これより下に残りが少なければ「近く」（吹き出し2、3個ほど）
    static let nearGap: CGFloat = 160

    private(set) var isNear = true
    private var top: CGFloat?

    func moved(to point: DMScrollPoint) {
        guard let last = top else {
            top = point.top
            return
        }
        guard abs(point.top - last) > 0.5 else { return }
        top = point.top
        isNear = point.gap <= Self.nearGap
    }
}

/// 昔のやりとりを読んでいる間に新しい1通が届いたときの、下に浮く丸いボタン。押すといちばん下へ
struct DMNewMessagesButton: View {
    let scrollToBottom: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(DMAttachMotion.scrollAnimation(reduceMotion: reduceMotion)) { scrollToBottom() }
        } label: {
            HStack(spacing: JPSpace.xxs) {
                Image(systemName: "arrow.down")
                    .accessibilityHidden(true)
                Text(L("新しいメッセージ", "New messages"))
            }
            .font(JPFont.footnote.weight(.semibold))
            .foregroundStyle(WebTheme.foreground)
            .padding(.horizontal, 14)
            .frame(minHeight: JPHeight.inlineButton)
            .jpGlass(in: Capsule())
            .webTappable(width: false)
        }
        .buttonStyle(.plain)
        .padding(.bottom, JPSpace.xxs)
        .accessibilityIdentifier("dm.newMessages")
    }
}
