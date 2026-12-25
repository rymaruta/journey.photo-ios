import SwiftUI

/// ホームの見出しのすぐ下の小さな印「● 新しくなったこと」（札 #628・2026-11-22 判断）。
///
/// 前は版が上がるたびに、開いた瞬間に「新しくなったこと」のシートが出た（11/15 は TestFlight 5版で5枚）。
/// いまは印だけにし、**押した人だけ読む**（押す回数: 今 1回 × 版の数 → 案 0回、読みたい人は1回）。
/// 読んだら消え、次の版が来るまで出ない。読まずにいた版の分は次の版とまとめて出る（`WhatsNew.pending`）。
///
/// 板の決まり: ホームの黒い地の上の合図なので真鍮（未読の点 8＋字）。縁は真鍮の細い線のカプセル。
/// 見た目は小さく、当たりは 44pt。設定の「新しくなったこと」からも今までどおり全部の版を読める
struct WhatsNewHomeBadge: View {

    @ObservedObject private var gate = WhatsNewGate.shared
    /// 開いているシートの中身。**中身と「開く」を1つの値で渡す**（`.sheet(item:)`）。
    /// 前は `releases` と `showSheet` を別に持ち、押したときに2つを続けて書いていた。どちらも
    /// この body で読んでいないので body が描き直されず、シートは押す前の空の `releases` で開いた
    /// （2026-12-12 owner のスクリーンショット: 見出しと「閉じる」だけで、項目が1つも出ない）
    @State private var presented: WhatsNewSheet?

    var body: some View {
        if gate.shouldPresent {
            Button {
                let pending = gate.pending
                presented = pending.isEmpty ? nil : WhatsNewSheet(releases: pending)
            } label: {
                HStack(spacing: JPSpace.xs) {
                    Circle()
                        .fill(WebTheme.accent)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(WhatsNewHomeBadge.title)
                        .jpSystemFont(13, weight: .semibold, relativeTo: .footnote)
                        .foregroundStyle(WebTheme.accent)
                        .lineLimit(1)
                }
                .viewTypeBoundary()
                .padding(.horizontal, JPSpace.s)
                .padding(.vertical, 6)
                .overlay(Capsule().strokeBorder(WebTheme.accent.opacity(0.6), lineWidth: JPStroke.hairline))
                .frame(minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, JPSpace.m)
            .accessibilityLabel(WhatsNewHomeBadge.spokenLabel)
            .accessibilityHint(L("押すと、この版で変わったことを開きます", "Opens what changed in this version"))
            .accessibilityIdentifier("home.whatsNew")
            // 閉じたら読んだことにする（印が消える）。項目から別の画面へ移って閉じた回も同じ
            .sheet(item: $presented, onDismiss: { gate.markSeen() }) { sheet in
                WhatsNewView(releases: sheet.releases, primaryTitle: L("閉じる", "Close"))
            }
        }
    }

    static var title: String { L("新しくなったこと", "What's new") }
    /// 色の合図（真鍮の点）を読み上げでも言う
    static var spokenLabel: String { L("新しくなったこと、未読あり", "What's new, unread") }
}

/// ホームの印から開く「新しくなったこと」の中身（`.sheet(item:)` に渡す）
struct WhatsNewSheet: Identifiable {
    let id = UUID()
    let releases: [WhatsNew.Release]
}
