import SwiftUI

/// 場所（観光スポットか撮影地）を「行きたい」に入れる・外すボタン。**押したときの動き、知らせ、読み上げはここ1つ**で、
/// 見た目（`face`）だけを画面ごとに渡す（AI の答えの札 `AskWishButton`・一覧の行の旗 `spotWishFlag`・写真の詳細 `PhotoPlaceWish`）。
/// ログインしていない人の分は端末にだけ残る（`WishlistSync`）
struct SpotWishButton<Face: View>: View {
    /// 「行きたい」の鍵（`SavedSpotKey`）と、読み上げる名前
    let key: String
    let name: String
    let identifier: String
    /// 渡すのは「行きたい」に入っているか
    @ViewBuilder let face: (Bool) -> Face

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var wishlist: WishlistStore
    @ToastSender private var toasts
    @Environment(\.tabMovesReachable) private var tabMovesReachable

    var body: some View {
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
        .accessibilityLabel(HomeSpotShelf.wishSpokenLabel(name))
        .accessibilityValue(HomeSpotShelf.wishSpokenValue(saved: wanted))
        .accessibilityIdentifier(identifier)
    }
}

extension SpotWishButton {
    init(spot: OfficialSpot, identifier: String, @ViewBuilder face: @escaping (Bool) -> Face) {
        self.init(key: SavedSpotKey.official(spot.slug), name: spot.name, identifier: identifier, face: face)
    }
}

/// 「行きたい」の小さい形（模型 `.wish.sm`: 見た目の高さ 36、当たり 44、白 8% の地、印だけ真鍮。
/// 入れたら真鍮 16% の地と真鍮の字。Components 01 と今の作りのまま・owner 承認済み）
struct SmallWishFace: View {
    let wanted: Bool

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: wanted ? "flag.fill" : "flag")
                .jpSystemFont(13, weight: .semibold, relativeTo: .footnote)
                .foregroundStyle(WebTheme.accent)
                .accessibilityHidden(true)
            Text(L("行きたい", "Want to go"))
                .jpSystemFont(13, weight: .semibold, relativeTo: .footnote)
                .foregroundStyle(wanted ? WebTheme.accent : WebTheme.text)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
        .background(wanted ? WebTheme.accent.opacity(0.16) : Color.white.opacity(0.08), in: Capsule())
        .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
        .contentShape(Rectangle())
        .fixedSize()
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
    /// 観光スポットの行に「行きたい」の旗を重ねる。**行のボタンの中ではなく外に付ける**——中に置くと、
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
