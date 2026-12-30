import SwiftUI
import UIKit

/// どの画面でも同じ見出し: **ロゴを左、右に［メッセージ］［お知らせ］［メニュー］**。
/// タブごとに変えない（右の枠の幅が違うと、ロゴの位置がずれて別のアプリに見える）。
///
/// 右の3つの絵は 17pt regular・箱は幅 24・高さ 44（大きくすると iOS 26 のガラスの帯が太る・`webToolbarIcon` の注記）
// `ToolbarContent` は `View` と違って主アクタに縛られていないので、
// 中で SwiftUI の部品を組むには自分で名乗る
@MainActor
struct AppHeaderItems: ToolbarContent {

    /// 右の当たりどうしの間（人間工学の確かめ 観点3「中心の間 50pt 以上・間 6pt 以上」）
    nonisolated static let buttonGap: CGFloat = 6

    let unread: Int
    let onOpenNotifications: () -> Void
    /// 受信箱に未読の会話がある（リクエストは数えない・`DMInboxStore.hasUnread`）
    var messagesUnread = false

    @ToolbarContentBuilder
    var body: some ToolbarContent {
        // ロゴ。**`navigationTitle` の文字の代わりに置く**。左寄せ。
        //
        // 🔴 **`.topBarLeading` に置かない。** iOS 26 は左右の枠の中身をガラスの丸に入れるので、ロゴが「J」までしか見えなくなる。
        // **中央の枠に置き、枠いっぱいに広げて左へ寄せる**（中央の枠はガラスを持たない。`navigationTitle` が文字で出ることもない）
        ToolbarItem(placement: .principal) {
            AppLogo()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        // 🔴 **右の3つは1つの枠に、44×44 の当たりで並べる**。1つずつ別の枠に置くと、iOS 26 は枠ごとに余白を足すので帯が太る。
        // 当たりは並びの寸法の中にしか作れない（`webToolbarIcon` の注記）。**どのタブでも同じ中身**。
        //
        // **当たりの間を 6pt ずつ空ける**（接していると、右上の角で隣を押し間違える）。帯が長くなる分は、字つきの「AI に頼む」を出す幅
        // （`AskEntryButton.labelMinWindowWidth`）と、ロゴを縮める下限（`AppLogo.headerMinimumScale`）で受ける
        ToolbarItem(placement: .topBarTrailing) {
            HStack(spacing: Self.buttonGap) {
                // 「✦ AI に頼む」をどのタブの帯にも（ホーム、探す、マップ）。押すと AI の画面
                AskEntryButton()
                // **見出しの「探す」は外した**（4 → 3つ）。
                // 下のタブの「探す」と同じ所へ行くだけで、入口が2つあった。どのタブでも同じ3つ（メッセージ・お知らせ・メニュー）
                // メッセージ（2026-11-10 札 #505・owner 承認「ベル（お知らせ）の左に吹き出し」）。絵は `bubble.left`
                // （紙飛行機ではない・owner 指示）。点は受信箱の未読だけ（リクエストでは出さない・画面案 A）
                Button {
                    AppHeaderInbox.openMessages()
                } label: {
                    Image(systemName: AppHeaderInbox.messagesSymbol)
                        .webToolbarIcon()
                        .overlay(alignment: .topTrailing) {
                            if messagesUnread { headerDot }
                        }
                        .appHeaderHitArea()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AppHeaderInbox.messagesLabel(unread: messagesUnread))
                .accessibilityIdentifier("header.messages")
                Button(action: onOpenNotifications) {
                    Image(systemName: AppHeaderInbox.bellSymbol)
                        .webToolbarIcon()
                        .overlay(alignment: .topTrailing) {
                            // 未読があることだけ伝える（数は開けば分かる）
                            if unread > 0 { headerDot }
                        }
                        .appHeaderHitArea()
                }
                .buttonStyle(.plain)
                // v2（Main の板の aria-label）: 未読の点は色の合図なので、読み上げでも「未読あり」と言う
                .accessibilityLabel(AppHeaderInbox.bellLabel(unread: unread > 0))
                .accessibilityIdentifier("header.notifications")
                // 旅のトランクの件数の点は、マイページの荷札からメニューへ移した。閉じている間は ≡ に点
                SiteMenuHeaderButton()
            }
        }
    }
}

/// 見出しの ≡（メニュー）。旅のトランクに貼っていないラベルがあれば真鍮の点（`SiteMenuDot`）。
/// マイページの荷札にあった件数の点を、移した先のメニューへ付けた（メニューの中は行の件数バッジ）。
/// **数を見張るのはこの部品だけ**（見出し全体を描き直さない）。読むかは決まりのとおり（`TrunkEntryRule.needsRead`・
/// 覚えている人は 6 時間に1回、同じ人の読み込みは相乗り）。口の有無はアプリ（`RootView`）とマイページが確かめる
struct SiteMenuHeaderButton: View {
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var environment: AppEnvironment
    @ObservedObject private var trunkAvailability = TrunkAvailability.shared
    @ObservedObject private var trunkEntry = TrunkEntryStore.shared
    /// メニューが見たことにした合図（`TabRouter.menuSeenRevision`）。そのたびに見たラベルを読み直す
    @ObservedObject private var router = TabRouter.shared
    private let menuSeen = SiteMenuDotMemory()

    var body: some View {
        let _ = router.menuSeenRevision   // メニューで見たら点を読み直す
        let dot = SiteMenuDot.shows(signedIn: auth.userId != nil, trunkAvailable: trunkAvailability.isAvailable,
                                    pocket: auth.userId.flatMap { trunkEntry.state(for: $0) }?.pocket.map(\.id) ?? [],
                                    seen: menuSeen.seen(for: auth.userId))
        Button {
            TabRouter.shared.openMenu()
        } label: {
            Image(systemName: "line.3.horizontal")
                .webToolbarIcon()
                .overlay(alignment: .topTrailing) {
                    if dot {
                        BrassDot()
                            .offset(x: WebTheme.toolbarBadgeOffset.x, y: WebTheme.toolbarBadgeOffset.y)
                    }
                }
                .appHeaderHitArea()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SiteMenuDot.label(dot: dot))
        .accessibilityIdentifier("header.menu")
        .task(id: "\(auth.userId ?? "-")#\(trunkAvailability.isAvailable)") {
            await trunkEntry.refresh(userId: auth.userId, available: trunkAvailability.isAvailable, service: environment.trunk)
        }
    }
}

/// 上の帯の「✦ AI に頼む」（Artifact「AI に頼む 独立の案」の案1）。
/// 字つきの小さな札（字と印は白。初めての日の光だけ真鍮）。大きな字（アクセシビリティの大きさ）では帯に収まらないので ✦ だけにする。
/// 読み上げはどちらも「AI に頼む」。当たりは 44pt
struct AskEntryButton: View {
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 初めての日に一度だけ光る
    @State private var glow = false
    /// 光らせたかの鍵（端末に覚える。#652 の欄の光と同じ鍵）
    static let glowKey = "journey-photo-ask-glow-shown"

    /// 字と印の色（白。写真の上に重なるガラスの帯なので真鍮にしない）
    static let tint = WebTheme.text

    /// 字を出せる窓の幅。iPhone（〜440pt）はどれも ✦ だけにし、字つきは広い窓（iPad など）だけにする。
    /// 440pt でも帯のガラスに使えるのは約209pt で、字つきの並び（約247）は入らず、✦ がロゴの隣にはみ出す。
    /// ✦ だけ（並び 194）なら入る。読み上げは「AI に頼む」
    nonisolated static let labelMinWindowWidth: CGFloat = 480  // 幅の決まりは画面の外の計算（`iconOnly`）でも読む

    /// 字を出さず ✦ だけにするか（大きな字のとき、狭い iPhone のとき）。窓の幅が読めなければ字を出す
    nonisolated static func iconOnly(largeText: Bool, windowWidth: CGFloat? = nil) -> Bool {
        if largeText { return true }
        if let windowWidth, windowWidth > 0, windowWidth < labelMinWindowWidth { return true }
        return false
    }

    /// 窓の幅（読めなければ nil）
    @MainActor
    static func windowWidth() -> CGFloat? {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            if let window = windowScene.windows.first(where: { $0.isKeyWindow }) ?? windowScene.windows.first {
                return window.bounds.width
            }
        }
        return nil
    }

    var body: some View {
        Button {
            TabRouter.shared.openAsk()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "sparkle")
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityHidden(true)
                if !Self.iconOnly(largeText: dynamicType >= .xxLarge, windowWidth: Self.windowWidth()) {
                    Text(AskEntry.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            // 帯はガラスで、下を写真が流れる。真鍮は黒地の上だけの決まりなので、字と印は白
            .foregroundStyle(AskEntryButton.tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .overlay(
                Capsule()
                    .strokeBorder(WebTheme.accent.opacity(glow ? 1 : 0), lineWidth: JPStroke.hairline)
                    .shadow(color: WebTheme.accent.opacity(glow ? 0.45 : 0), radius: 5)
            )
            .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AskEntry.buttonLabel)
        .accessibilityIdentifier("header.ask")
        .onAppear { glowOnceIfFirst() }
    }

    /// 初めて見えたときだけ一度光らせる（1.6 秒・動きを減らす設定と UI テストでは光らせない）
    private func glowOnceIfFirst() {
        guard !UserDefaults.standard.bool(forKey: Self.glowKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.glowKey)
        guard !reduceMotion, !AskFixture.isOn, !PerfRecorder.shared.isEnabled else { return }
        withAnimation(.easeOut(duration: 0.55)) { glow = true }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            withAnimation(.easeOut(duration: 1.0)) { glow = false }
        }
    }
}

extension AppHeaderItems {
    /// 未読の点。真鍮＝合図。黒の縁で、どの地の上でも点が割れない（`BrassDot`）。
    /// 板どおり絵の右上の角に（`toolbarBadgeOffset`）。点は絵の箱（幅 24）に付け、
    /// 当たりの 44 の枠には付けない（付けると絵から離れる）
    private var headerDot: some View {
        BrassDot()
            .offset(x: WebTheme.toolbarBadgeOffset.x, y: WebTheme.toolbarBadgeOffset.y)
    }
}

/// 吹き出し（メッセージ）とベル（お知らせ）の、絵・読み上げ・押したときの行き先（見出しの右の2つ）。
///
/// 2026-11-16（A3）でマイページの表紙の右上にも同じ2つを置いたが、2026-11-18 owner 判断「マイページにそれは入れなくていい」で
/// 外した（マイページの右上は歯車だけ・板 MyPage どおり）。値の口はここに1つのまま残す
enum AppHeaderInbox {
    /// 吹き出し（紙飛行機ではない・owner 指示）
    static let messagesSymbol = "bubble.left"
    static let bellSymbol = "bell"

    /// 未読の点は色の合図なので、読み上げでも「未読あり」と言う（Main の板の aria-label）
    static func messagesLabel(unread: Bool) -> String {
        unread ? L("メッセージ（未読あり）", "Messages, unread") : L("メッセージ", "Messages")
    }

    static func bellLabel(unread: Bool) -> String {
        unread ? L("お知らせ（未読あり）", "Activity, unread") : L("お知らせ", "Activity")
    }

    /// 受信箱を開く（`RootView` の `tabRouter.messagesRequests` が受ける。どのタブからでも同じ画面）
    @MainActor static func openMessages() {
        TabRouter.shared.openMessages()
    }
}

extension View {
    /// 見出しの右の3つの当たり（44×44）。絵の大きさ（`webToolbarIcon`・幅 24）は変えず、
    /// 押せる範囲だけを 44 にする（当たりが 25〜27pt しかなかった）
    func appHeaderHitArea() -> some View {
        self
            .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
            .contentShape(Rectangle())
    }
}
