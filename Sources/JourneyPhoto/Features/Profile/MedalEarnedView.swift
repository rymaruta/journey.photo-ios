import SwiftUI
import UIKit

/// 新しい段になったときの全画面（板 Md3New・2026-12-22）。メダルが回って正面で止まり、下に「夕方の光が、金になりました」。
///
/// どの写真で届いたかはサーバーの答えから分からないので、板の「100枚めは、この写真です」と写真は出さない
struct MedalEarnedView: View {
    let earned: MedalEarnedCenter.Earned
    /// 持ち主の名前（裏とシェアの絵）と、もう飾っているか
    let ownerName: String
    let decorated: Bool

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var decorator = MedalDecorator()
    @State private var textures: MedalTextures.Faces?
    @State private var flips = 0
    @State private var sharing: MedalShareItem?

    private var badge: EarnedBadge { earned.badge }

    var body: some View {
        GeometryReader { geo in
            let size = MedalViewerLayout.make(width: Double(geo.size.width), height: Double(geo.size.height))
            VStack(spacing: 0) {
                MedalCoinView(textures: textures, fallbackImage: BadgeCatalog.largeImage(badge.key, tier: badge.tier),
                              reduceMotion: reduceMotion, flips: flips, shape: .coin)
                    .frame(width: size.coin, height: size.coin)
                    .background { glow(size.coin) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L("\(BadgeCatalog.fullName(badge.key, tier: badge.tier))のメダル",
                                          "\(BadgeCatalog.fullName(badge.key, tier: badge.tier)) medal"))
                    .accessibilityAddTraits(.isImage)
                    .accessibilityAction(named: L("裏返す", "Turn over")) { flips += 1 }
                    .padding(.top, size.top)
                ScrollView {
                    details
                        .padding(.horizontal, JPSpace.gutter)
                        .padding(.vertical, JPSpace.m)
                        .frame(maxWidth: .infinity, minHeight: size.details, alignment: .bottom)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .overlay(alignment: .topLeading) {
                GlassCornerButton(corner: .topLeading) { dismiss() }
                    .padding(.leading, JPSpace.gutter)
                    .padding(.top, 8)
                    .accessibilityIdentifier("medalEarned.close")
            }
        }
        .background { MedalStage.background }
        .statusBarHidden(true)
        .task {
            guard textures == nil else { return }
            let badge = badge, ownerName = ownerName
            let made = await NameBadgeRaster.onRenderQueue { MedalTextures.make(badge: badge, ownerName: ownerName) }
            if !Task.isCancelled { textures = made }
        }
        .sheet(item: $sharing) { item in
            ShareSheet(images: [item.data], text: "").ignoresSafeArea()
        }
        .sheetSwipeGuard(.busy(decorator.saving))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("medalEarned")
    }

    private var details: some View {
        VStack(spacing: 22) {
            VStack(spacing: 6) {
                Text(BadgeGuide.earnedTitle(badge))
                    .font(JPFont.screenTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .accessibilityAddTraits(.isHeader)
                if let line = BadgeGuide.countLine(badge.key, progress: earned.progress) {
                    Text(line)
                        .font(JPFont.body.monospacedDigit())
                        .foregroundStyle(WebTheme.text2)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) {
                let shown = decorator.decorated ?? decorated
                MedalDecorateButton(decorated: shown, saving: decorator.saving, errorMessage: decorator.errorMessage) {
                    Task { await decorator.set(!shown, key: badge.key, profiles: environment.profiles, auth: auth) }
                }
                Button {
                    Task { sharing = await MedalShareItem.make(badge: badge, name: ownerName) }
                } label: {
                    Text(Labels.Common.share).jpPillButton(.outline, height: JPHeight.primaryButton)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("medalEarned.share")
            }
        }
    }

    /// メダルの後ろの淡い光（その段の色・飾り）
    private func glow(_ coin: Double) -> some View {
        RadialGradient(colors: [Self.glowColor(badge).opacity(0.22), Color.clear],
                       center: .center, startRadius: coin * 0.3, endRadius: coin * 0.72)
            .frame(width: coin * 1.44, height: coin * 1.44)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private static func glowColor(_ badge: EarnedBadge) -> Color {
        switch BadgeCatalog.metal(badge.key, tier: badge.tier) {
        case .bronze: return ProMarkColors.color(0xD98A5C)
        case .silver: return ProMarkColors.color(0xC9CED8)
        case .gold: return ProMarkColors.color(0xF2B93F)
        case .rainbow: return ProMarkColors.color(0xCFC4FF)
        case .brass: return WebTheme.accent
        }
    }
}

/// 起動の画面に付ける、新しい段の見張り。**確かめるのは、写真を投稿し終えたときと、メダルのプッシュが前面で届いたとき**
/// （棚を開いて読んだ分は `BadgeShelfView` が渡す）。出すのはほかの画面が無く、入力もしていないとき（`mayShow`）
struct MedalEarnedPresenter: ViewModifier {
    /// ほかの画面・案内が出ていないか（`PostModalGate`）
    let mayShow: () -> Bool

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @ObservedObject private var center = MedalEarnedCenter.shared
    @State private var waiting: Task<Void, Never>?

    /// 起動の忙しい間を避けて、はじめの段を読むまでの待ち（秒）と、出せる時を待つ上限（秒）
    static let baselineDelay: UInt64 = 6
    static let waitLimit = 300
    /// 買った直後のメダルが出せないとき、知らせだけ先に出すまでの待ち（秒）
    static let purchaseThanksAfter = 4

    func body(content: Content) -> some View {
        content
            .task(id: auth.userId) {
                KeyboardWatch.shared.start()
                center.noteUser(auth.userId)
                // Debug の見本: 買った直後の見せ方（`PreviewSession.purchaseMedals`）
                if !PreviewSession.purchaseMedals.isEmpty {
                    center.offerPurchased(PreviewSession.purchaseMedals, userId: auth.userId, remember: false)
                    return
                }
                if let sample = PreviewSession.medalEarned {
                    center.offerPreview(sample)
                    return
                }
                guard let userId = auth.userId, center.needsBaseline(for: userId) else { return }
                try? await Task.sleep(nanoseconds: Self.baselineDelay * 1_000_000_000)
                if !Task.isCancelled { await check() }
            }
            .tabRouterHooks { tabRouter in
                Color.clear.onChange(of: tabRouter.postSheetsClosed) { _, _ in
                    if !tabRouter.lastPosted.isEmpty { Task { await check() } }
                    offer()
                }
            }
            .onChange(of: center.checkRequests) { _, _ in Task { await check() } }
            .onChange(of: center.pending) { _, _ in offer() }
            .fullScreenCover(item: $center.presented) { earned in
                let me = MyProfileCache.shared.profile(for: auth.userId)
                MedalEarnedView(earned: earned, ownerName: me?.name ?? "", decorated: me?.shownBadge?.key == earned.badge.key)
            }
    }

    private func check() async {
        guard let userId = auth.userId, let status = try? await environment.profiles.myBadges(),
              auth.userId == userId else { return }
        center.note(status, for: userId)
    }

    /// 出せる時が来るまで待って、1度だけ出す。待ちきれなければ残し、次に投稿を終えたときにもう一度待つ
    private func offer() {
        guard center.pending != nil, waiting == nil else { return }
        waiting = Task { @MainActor in
            defer { waiting = nil }
            for tick in 0..<Self.waitLimit {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, center.pending != nil else { return }
                if !KeyboardWatch.shared.isUp, mayShow() {
                    center.present()
                    return
                }
                // 買った直後なのに、ほかの画面（親のシートなど）が開いていて出せない: 知らせだけ先に出す
                if tick == Self.purchaseThanksAfter, center.pending?.fromPurchase == true { center.releasePurchaseThanks() }
            }
            // 待ちきれなかった買った直後のメダルは、あとで急に出さず諦める（棚には並ぶ）
            if center.pending?.fromPurchase == true { center.dropPurchase() }
        }
    }
}

/// キーボードが出ているか（入力の途中に全画面を出さないため）
@MainActor
final class KeyboardWatch {
    static let shared = KeyboardWatch()
    private(set) var isUp = false
    private var observers: [NSObjectProtocol] = []

    func start() {
        #if os(iOS)
        guard observers.isEmpty else { return }
        for (name, up) in [(UIResponder.keyboardWillShowNotification, true), (UIResponder.keyboardWillHideNotification, false)] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { KeyboardWatch.shared.isUp = up }
            })
        }
        #endif
    }
}
