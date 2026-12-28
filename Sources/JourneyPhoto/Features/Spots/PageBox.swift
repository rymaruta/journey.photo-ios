import SwiftUI

/// 積んだ画面へ渡す、観光スポットの索引と公開写真
struct SpotPageInput: Equatable {
    var spots: [OfficialSpot]
    var photos: [Photo]
    /// `photos` が公開写真の全部か（`SpotScreen.photosKnown`）
    var photosKnown: Bool
}

/// 積む画面の箱。**押した時に1回だけ作り、`navigationDestination(item:)` の値にする**（2026-12-28）。
///
/// 県の一覧から観光スポットの頁を開いた直後に、一覧の body が数百〜数千回走って主スレッドが返らないことがあった。
/// `NavigationStack` は積んである行き先の値を作り直して前の値と比べる。値が配列や `@State` を持つと、`==` を付けても
/// バイトのまま比べられて「違う」になることがある。参照1つだけの薄い画面（`SearchPageHost`・`SpotPageHost`）なら、
/// どちらの比べ方でも「同じ」になる。**薄い画面に、状態・環境・Bool・クロージャを足さない**
///
/// 開いたあとに届いた索引と写真は `update` で渡し、薄い画面の中身（`@ObservedObject`）が受け取る
@MainActor
final class PageBox<Target>: ObservableObject {
    /// 薄い画面の中身の印。別の箱に替わったら、中身を状態ごと作り直す（前の一覧の絞り込みや位置を残さない）
    nonisolated let id = UUID()
    let target: Target
    @Published private(set) var input: SpotPageInput

    init(target: Target, input: SpotPageInput) {
        self.target = target
        self.input = input
    }

    /// 同じ中身なら知らせない（描き直さない）
    func update(_ next: SpotPageInput) {
        guard next != input else { return }
        input = next
    }
}

extension PageBox: Hashable {
    nonisolated static func == (lhs: PageBox, rhs: PageBox) -> Bool { lhs === rhs }
    nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

// MARK: - 探すから積む画面

/// 参照1つだけの薄い画面（理由は `PageBox`）
struct SearchPageHost: View {
    let box: PageBox<SearchDestination>

    var body: some View {
        let _ = PlaceListProbe.shared.hit(.host)
        let _ = PerfChangeLog.note(Self.self)
        SearchPageContent(box: box).id(box.id)
    }
}

private struct SearchPageContent: View {
    @ObservedObject var box: PageBox<SearchDestination>

    var body: some View {
        let _ = PlaceListProbe.shared.hit(.hostContent)
        let _ = PerfChangeLog.note(Self.self)
        SearchView.page(box.target, box.input)
    }
}

// MARK: - 県などの一覧から積む画面

/// 参照1つだけの薄い画面（理由は `PageBox`）
struct SpotPageHost: View {
    let box: PageBox<PlaceSpotListView.Opened>

    var body: some View {
        let _ = PlaceListProbe.shared.hit(.pageHost)
        let _ = PerfChangeLog.note(Self.self)
        SpotPageContent(box: box).id(box.id)
    }
}

private struct SpotPageContent: View {
    @ObservedObject var box: PageBox<PlaceSpotListView.Opened>

    var body: some View {
        let _ = PlaceListProbe.shared.hit(.pageHostContent)
        let _ = PerfChangeLog.note(Self.self)
        switch box.target {
        case .spot(let target):
            SpotPage(spot: target.spot, spots: box.input.spots, photos: box.input.photos, photosKnown: box.input.photosKnown)
                .equatable()
        case .map(let map):
            SpotListMapView(list: map, source: box.input.spots, photos: box.input.photos, photosKnown: box.input.photosKnown)
        }
    }
}
