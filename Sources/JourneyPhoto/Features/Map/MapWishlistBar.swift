import SwiftUI

/// 地図の下の「行きたい場所」と「旅行プラン」の札（板「12 最高の案」18b「案 マップ、今の札を入口に」）。
///
///     ╭──────────────────────────╮          ╭───────────╮
///     │ ⚑ 行きたい場所 12 │ 📅 1 › │          │ ◎ 近くの写真 │
///     ╰──────────────────────────╯          ╰───────────╯
///
/// 2026-12-20 判断（ひゃんさんの許可「最高の案の12の18b 実装していいよ」）: 札を足さず、今の
/// 「行きたい場所 N 旅行プランを作る」の札を、行きたい場所と旅行プランの件数の2つの口にした。
/// 隣の近くの写真と1段に並べるので、地図の見える所は1段ぶん広くなる（並べ方は `PhotoMapView.bottomControls`）。
///
/// - 左の口は今までどおり行きたい場所の地図（そこから選んで旅行プランを作る）。押す回数は変えない
/// - 右の口は旅行プランの一覧（`TripPlansView`）。今まで地図から一覧へは行けなかった（≡ かマイページ）
/// - 旅行プランは本人だけの物なので、**ログイン中だけ**右の口を出す（≡ の「旅行プラン」と同じ）
/// - 件数は**読めたときだけ**数で出す。読んでいる間は同じ幅の骨組み、読めなかったら「—」
///   （「0」と言い切らない・CLAUDE.md「よく出る指摘」）
/// - 2026-12-21（板 18c・ひゃんさんの許可「最高の案作業していいよ！」）: どちらの口も、押すと地図の上に半分の高さの
///   シート（`MapWishlistSheet`）を開く。左の口は行きたい場所の側、右の口は旅行プランの側から開く。
///   今までの行き先（行きたい場所の地図・旅行プランの一覧）は、シートの中の行から開ける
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
            Button { open(.wishes) } label: {
                HStack(spacing: JPSpace.xs) {
                    // 行きたい＝旗（2026-11-14 判断・#593。行きたい場所の一覧と同じ塗りの旗）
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

            if showsPlans {
                // 2つの口の間の線（地図の拡大・縮小の帯の線と同じ白 12%）
                Rectangle()
                    .fill(WebTheme.border)
                    .frame(width: JPStroke.hairline, height: MapWishlistLink.dividerHeight)
                    .accessibilityHidden(true)
                Button { open(.plans) } label: {
                    HStack(spacing: JPSpace.xs) {
                        Image(systemName: "calendar")
                            .font(.footnote)
                            .accessibilityHidden(true)
                        planCountText
                        chevron
                    }
                    .padding(.leading, 10)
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
        }
        // 地図の上なのでガラスの地に白の字（CLAUDE.md「写真・地図の上は白」）
        .foregroundStyle(WebTheme.foreground)
        .jpGlass(in: Capsule())
        .contentShape(Capsule())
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
/// **行きたい場所の札が出るときだけ**読む（札が出ない人に、地図を開くたびに通信させない）。
/// 人が替わったら前の人の件数を捨てる
struct MapTripPlanCountLoader: View {
    @ObservedObject var plans: TripPlansModel
    /// 行きたい場所の札が出うるか（行きたい場所が1つ以上ある）
    let wants: Bool

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore

    /// 件数を読んだ人（人が替わったら、読む前に前の人の件数を捨てる）
    @State private var loadedFor: String?

    private struct Key: Equatable {
        let userId: String?
        let wants: Bool
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .task(id: Key(userId: auth.userId, wants: wants)) {
                // 捨ててから読む（別々に走らせると、捨てる方が後に来て新しい人の読み込みまで捨てる）
                if loadedFor != auth.userId {
                    plans.forget()
                    loadedFor = auth.userId
                }
                guard wants, auth.userId != nil else { return }
                await plans.load(environment: environment)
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
