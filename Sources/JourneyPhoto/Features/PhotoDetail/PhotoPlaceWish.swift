import SwiftUI

/// 写真の詳細の題の下の、場所の行の右に置く「行きたい」（2026-12-30）。
///
/// 前は下の「次の旅へ」の段にあり、押すまでに1〜2画面ぶん送っていた。旗が指す場所（撮影地か観光スポット）と、
/// どの行に置くかは `PhotoTrip.wishSlots` が決める。
///
/// **保存（写真のしおり）、いいね（ハート）と分ける。** 行きたいは**場所**を旅の候補に入れるので、旗の印と文字で出す。鍵は観光スポットの頁、撮影地の頁と同じなので、どこで押しても状態がそろう
struct PhotoPlaceWish: View {
    let slot: PhotoTrip.WishSlot

    var body: some View {
        // 当たりは 44 のまま、並びの上では隣の行（`placeLinkLabel`）と同じ 36 に詰める
        content.padding(.vertical, slot == .none ? 0 : -JPSpace.xxs)
    }

    @ViewBuilder
    private var content: some View {
        switch slot {
        case .none:
            EmptyView()
        case .reserved:
            // 行き先が決まるまで場所だけ空けておく（あとから出て、名前の幅や下の段が動かない）
            SmallWishFace(wanted: false).hidden()
        case .shown(let destination):
            SpotWishButton(key: destination.wishKey, name: destination.name, identifier: "photo.trip.wish") {
                SmallWishFace(wanted: $0)
            }
            .accessibilityHint(L("行きたい場所の一覧に入れます。写真の保存とは別です",
                                 "Adds this place to your wishlist. Separate from saving the photo."))
        }
    }
}

extension View {
    /// 場所の行の右に「行きたい」を置く。**行のリンクの中には入れない**（旗を押したのに頁が開くことがある）
    func placeWish(_ slot: PhotoTrip.WishSlot) -> some View {
        PlaceWishLayout {
            self
            PhotoPlaceWish(slot: slot).viewTypeBoundary()
        }
    }
}

/// 場所の行と「行きたい」の並び。1行に入れば「行きたい」を右端へ、**名前が切れるなら下の行へ**（長い名前、大きな字）。
/// `ViewThatFits` は同じ行を2つ組むので使わない（リンクの先を開いている間に替わると、頁が閉じる）
struct PlaceWishLayout: Layout {

    var spacing: CGFloat = JPSpace.s

    /// 1行に並べるか（どちらも縮めずに入る）。誤差の 0.5 は許す
    nonisolated static func fitsInOneRow(place: CGFloat, wish: CGFloat, spacing: CGFloat, available: CGFloat) -> Bool {
        wish == 0 || place + spacing + wish <= available + 0.5
    }

    /// 各部品の置き場（左上から）と、全体の高さ
    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], height: CGFloat) {
        guard let place = subviews.first else { return ([], 0) }
        let wishSize = subviews.count > 1 ? subviews[1].sizeThatFits(.unspecified) : .zero
        let oneRow = Self.fitsInOneRow(place: place.sizeThatFits(.unspecified).width, wish: wishSize.width,
                                       spacing: spacing, available: width)
        let placeWidth = oneRow && wishSize.width > 0 ? width - spacing - wishSize.width : width
        let placeSize = place.sizeThatFits(ProposedViewSize(width: placeWidth, height: nil))
        guard subviews.count > 1 else { return ([CGRect(origin: .zero, size: placeSize)], placeSize.height) }
        if oneRow {
            let height = max(placeSize.height, wishSize.height)
            return ([CGRect(origin: CGPoint(x: 0, y: (height - placeSize.height) / 2), size: placeSize),
                     CGRect(origin: CGPoint(x: width - wishSize.width, y: (height - wishSize.height) / 2), size: wishSize)], height)
        }
        return ([CGRect(origin: .zero, size: placeSize),
                 CGRect(origin: CGPoint(x: 0, y: placeSize.height), size: wishSize)], placeSize.height + wishSize.height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified).width }.filter { $0 > 0 }
        let width = proposal.width ?? (ideals.reduce(0, +) + spacing * CGFloat(max(0, ideals.count - 1)))
        return CGSize(width: width, height: arrange(subviews, width: width).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(subviews, width: bounds.width).frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(frame.size))
        }
    }
}
