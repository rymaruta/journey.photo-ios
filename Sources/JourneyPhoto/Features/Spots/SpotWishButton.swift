import SwiftUI

/// 観光スポットを「行きたい」に入れる・外すボタン。**押したときの動き、知らせ、読み上げはここ1つ**で、
/// 見た目（`face`）だけを画面ごとに渡す（AI の答えの札 `AskWishButton`・一覧の行の旗 `spotWishFlag`）。
/// ログインしていない人の分は端末にだけ残る（`WishlistSync`）
struct SpotWishButton<Face: View>: View {
    let spot: OfficialSpot
    let identifier: String
    /// 渡すのは「行きたい」に入っているか
    @ViewBuilder let face: (Bool) -> Face

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var wishlist: WishlistStore
    @ToastSender private var toasts
    @Environment(\.tabMovesReachable) private var tabMovesReachable

    var body: some View {
        let key = SavedSpotKey.official(spot.slug)
        let wanted = wishlist.contains(key)
        Button {
            Task {
                let outcome = await WishlistSync.toggle(key, store: wishlist, service: environment.savedSpots)
                WishlistSync.tell(outcome, key: key, store: wishlist, service: environment.savedSpots,
                                  toasts: toasts, tabMoves: tabMovesReachable)
            }
        } label: {
            face(wanted)
        }
        .buttonStyle(.plain)
        .disabled(wishlist.isSending(key))
        .accessibilityLabel(HomeSpotShelf.wishSpokenLabel(spot.name))
        .accessibilityValue(HomeSpotShelf.wishSpokenValue(saved: wanted))
        .accessibilityIdentifier(identifier)
    }
}

/// 一覧の行の右の旗（字なし・真鍮・当たり 44・入れたら塗り）の寸法
enum SpotWishFlag {
    nonisolated static let symbolSize: CGFloat = 17
    /// 旗の見た目の幅の目安
    nonisolated static let symbolWidth: CGFloat = 18
    /// 当たり 44 の中で旗の左右に余る分。右は行の余白へ張り出して、旗の右端を中身の端にそろえる
    nonisolated static var slack: CGFloat { (WebTheme.minTapTarget - symbolWidth) / 2 }
    /// 行の中で旗のために空けておく幅（字が旗の下に入らない）
    nonisolated static var reserved: CGFloat { WebTheme.minTapTarget - slack }
}

/// 行の右端の、旗のための空き（旗そのものは行の外に重ねる・`spotWishFlag`）
struct SpotWishFlagSpace: View {
    var body: some View {
        Color.clear
            .frame(width: SpotWishFlag.reserved, height: 1)
            .accessibilityHidden(true)
    }
}

extension View {
    /// 観光スポットの行に「行きたい」の旗を重ねる。**`NavigationLink` の中ではなく外に付ける**——中に置くと、
    /// 旗を押したのに頁が開くことがある。行の中身は右に `SpotWishFlagSpace` を空けておく。
    /// - Parameter inset: 行の中身の右の余白（旗の右端をそこにそろえる）
    func spotWishFlag(_ spot: OfficialSpot, inset: CGFloat = 0) -> some View {
        overlay(alignment: .trailing) {
            SpotWishButton(spot: spot, identifier: "spotRow.wish") { wanted in
                Image(systemName: wanted ? "flag.fill" : "flag")
                    .font(.system(size: SpotWishFlag.symbolSize, weight: .medium))
                    .foregroundStyle(WebTheme.accent)
                    .webTappable()
            }
            .padding(.trailing, inset - SpotWishFlag.slack)
        }
    }
}
