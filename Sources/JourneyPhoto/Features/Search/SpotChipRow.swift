import SwiftUI

/// 観光スポットの一覧（`PlaceSpotListView`）の、名前の下に横へ流れる絞り込みのチップの列
struct SpotChipRow: View {

    struct Item: Equatable, Identifiable {
        let id: String
        let title: String
        /// 添える件数。nil なら出さない
        var count: Int?
        let selected: Bool
    }

    /// 列の読み上げ（「季節と種類で絞る」）
    let spoken: String
    let items: [Item]
    /// 押したチップの `Item.id`
    let press: (String) -> Void

    /// 最後に押したチップ
    @State private var pressed: String?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: JPSpace.xs) {
                    ForEach(items) { item in
                        PillChip(title: item.title, count: item.count, selected: item.selected) {
                            pressed = item.id
                            press(item.id)
                        }
                        .id(item.id)
                        .accessibilityIdentifier("placeList.chip.\(item.id)")
                    }
                }
                .padding(.horizontal, JPSpace.gutter)
            }
            // 戻ったときに、選んでいるチップが見える所まで送る
            .onAppear { reveal(proxy) }
            // 押すと当てはまらないチップが消えて列が詰まる。押したチップを画面の外へ流さない
            .onChange(of: items.map(\.id)) { _, _ in reveal(proxy) }
        }
        .padding(.vertical, JPSpace.xxs)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(spoken)
    }

    private func reveal(_ proxy: ScrollViewProxy) {
        if let id = Self.shown(items, pressed: pressed) { proxy.scrollTo(id, anchor: .center) }
    }

    /// 見える所に置くチップ。最後に押して選んでいるもの、無ければ選んでいる先頭
    nonisolated static func shown(_ items: [Item], pressed: String?) -> String? {
        let chosen = items.filter(\.selected).map(\.id)
        return pressed.flatMap { chosen.contains($0) ? $0 : nil } ?? chosen.first
    }
}
