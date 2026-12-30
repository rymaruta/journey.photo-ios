import SwiftUI

/// 地図の下の「行きたい場所」と「旅行プラン」の札。近くの写真と1段に並べる（`PhotoMapView.bottomControls`）。
///
/// - どちらの口も、押すと地図の上に半分の高さのシート（`MapWishlistSheet`）を開く
/// - 旅行プランは本人だけの物なので、**ログイン中だけ**右の口を出す
/// - 件数は**読めたときだけ**数で出す。読んでいる間は同じ幅の骨組み、読めなかったら「—」
/// - どちらも0件のときだけ出さない。旅行プランだけの回は、口を1つにして名前も出す（印と数だけでは何の札か分からない）
struct MapWishlistBar: View {
    let wishCount: Int
    @ObservedObject var plans: TripPlansModel
    /// 口を押した（どちらの側から開くか）
    let open: (MapWishlistSheetText.Tab) -> Void

    @EnvironmentObject private var auth: AuthStore

    /// 右の口を出すか（ログイン中か、ログインの確かめの途中。途中で消すと札の形が後から変わるので、確かめの間は出しておく）
    private var showsPlans: Bool { auth.userId != nil || auth.isResolving }

    private var planCount: MapWishlistLink.PlanCount {
        auth.isResolving ? .loading : MapWishlistLink.planCount(status: plans.status, count: plans.plans.count)
    }

    var body: some View {
        HStack(spacing: 0) {
            if wishCount > 0 { wishButton }
            if wishCount > 0, showsPlans {
                // 2つの口の間の線（地図の拡大・縮小の帯の線と同じ白 12%）
                Rectangle()
                    .fill(WebTheme.border)
                    .frame(width: JPStroke.hairline, height: MapWishlistLink.dividerHeight)
                    .accessibilityHidden(true)
            }
            if showsPlans { planButton }
        }
        // 地図の上なのでガラスの地に白の字（CLAUDE.md「写真・地図の上は白」）
        .foregroundStyle(WebTheme.foreground)
        .jpGlass(in: Capsule())
        .contentShape(Capsule())
    }

    private var wishButton: some View {
        Button { open(.wishes) } label: {
            HStack(spacing: JPSpace.xs) {
                // 行きたい＝旗（行きたい場所の一覧と同じ塗りの旗）
                Image(systemName: "flag.fill")
                    .font(.footnote)
                    .accessibilityHidden(true)
                Text(MapWishlistLink.title(count: wishCount))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if !showsPlans { chevron }
            }
            .padding(.leading, 14)
            .padding(.trailing, showsPlans ? 10 : 14)
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MapWishlistLink.wishAccessibility(count: wishCount))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("map.wishlist")
    }

    private var planButton: some View {
        Button { open(.plans) } label: {
            HStack(spacing: JPSpace.xs) {
                Image(systemName: "calendar")
                    .font(.footnote)
                    .accessibilityHidden(true)
                if wishCount == 0, case .known(let count) = planCount {
                    Text(MapWishlistLink.planTitle(count: count))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                } else {
                    planCountText
                }
                chevron
            }
            .padding(.leading, wishCount > 0 ? 10 : 14)
            .padding(.trailing, 14)
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MapWishlistLink.planAccessibility(planCount))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("map.tripPlans")
    }

    /// 件数（SF Pro の等幅数字・CLAUDE.md「数字はシステムの等幅数字」）。読んでいる間は「0」と同じ幅の骨組み
    /// （字は透明にして幅だけ取り、上に薄い棒を置く。読み終えて数が出ても札の幅が跳ねない）
    @ViewBuilder
    private var planCountText: some View {
        let text = Text(MapWishlistLink.planCountText(planCount))
            .font(JPFont.number(15, weight: .semibold, relativeTo: .subheadline))
            .lineLimit(1)
        if planCount == .loading {
            text
                .opacity(0)
                .overlay {
                    Capsule()
                        .fill(WebTheme.border)
                        .frame(height: MapWishlistLink.skeletonHeight)
                }
        } else {
            text
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .accessibilityHidden(true)
    }
}

/// 旅行プランの件数を読む（地図が開くたび・戻ってくるたび。`.task` は戻ってきたときに走り直す）。
/// 行きたい場所が無い人は、旅行プランも無いと分かっている間は読まない（札が出ない人に、地図を開くたびに通信させない・
/// `MapWishlistLink.readsPlans`）。人が替わったら前の人の件数を捨てる
struct MapTripPlanCountLoader: View {
    @ObservedObject var plans: TripPlansModel
    /// 行きたい場所が1つ以上あるか
    let hasWishes: Bool
    /// 旅行プランが1つ以上あるか（札を出すかを地図が決める。地図は件数を見張らないので、有無が替わったときだけ知らせる）
    @Binding var hasPlans: Bool

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore

    private struct Key: Equatable {
        let userId: String?
        let hasWishes: Bool
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .task(id: Key(userId: auth.userId, hasWishes: hasWishes)) {
                // 捨ててから読む（別々に走らせると、捨てる方が後に来て新しい人の読み込みまで捨てる）
                plans.use(owner: auth.userId)
                guard let userId = auth.userId else { return }
                // 読んだ一覧を控えに残す人（控えは持ち主が決まるまで何も覚えない）
                TripPlanMemory.shared.use(userId)
                let knownNone = TripPlanMemory.shared.knowsNone(revision: TripPlanChanges.shared.revision)
                guard MapWishlistLink.readsPlans(hasWishes: hasWishes, hasPlans: hasPlans, knownNone: knownNone) else { return }
                await plans.load(environment: environment)
            }
            .onChange(of: plans.plans.isEmpty, initial: true) { _, isEmpty in
                if hasPlans == isEmpty { hasPlans = !isEmpty }
            }
    }
}

/// アプリが前面に戻ったことだけを知らせる見えない部品。`scenePhase` を地図の本体に見張らせると、
/// 出入りのたびに地図ぜんぶを描き直すので、ここだけで読む。マップ、行きたい場所のシートと地図で使う。
/// 通知の一覧を引き下ろしただけの出入りは知らせない（`SavedSpotsNearest.AwayMark`）
struct MapReturnWatcher: View {
    let onReturn: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var away = SavedSpotsNearest.AwayMark()

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onChange(of: scenePhase) { _, phase in
                if away.changed(isActive: phase == .active, isBackground: phase == .background) { onReturn() }
            }
    }
}
