import SwiftUI

// 測り用の枝 `claude/place-list-loop` だけの物（main に入れない）

/// path に積む値（小さい値だけ。索引と写真は根が持つ）
enum SearchRoute: Hashable {
    case page(SearchDestination)
    case spot(id: String)
}

/// path に積む口。path 自身は `SearchStack` の `@State` が持つ
@MainActor
final class SearchRoutes {
    static let shared = SearchRoutes()
    var push: (@MainActor (SearchRoute) -> Void)?
}

/// 探すの札の `NavigationStack`。`-JPPlaceListPath YES` のときだけ `path` を渡す
struct SearchStack<Root: View>: View {
    @ViewBuilder let root: Root
    @State private var path: [SearchRoute] = []

    var body: some View {
        if PlaceListProbe.form.path {
            NavigationStack(path: $path) { root }
                .onAppear { SearchRoutes.shared.push = { path.append($0) } }
        } else {
            NavigationStack { root }
        }
    }
}

/// アプリ自身が画面を開く（`-JPPlaceListAuto YES`）。試験は起動のあと画面に触らない
@MainActor
enum PlaceListAuto {
    private static var started = false

    /// 起動して落ち着いたら探すへ移る。続きは `SearchView.autoOpenPrefecture` と `PlaceSpotListView.autoOpen`
    static func start() {
        guard PlaceListProbe.form.auto, !started else { return }
        started = true
        Task {
            await pause()
            await pause()
            TabRouter.shared.openSearch()
        }
    }

    /// 人や試験が次を押すまでの間（前の回の周で 3〜5秒）
    static func pause() async { try? await Task.sleep(nanoseconds: 4_000_000_000) }

    /// 0.5秒ごとに見て、60秒まで待つ
    static func wait(until ready: () -> Bool) async -> Bool {
        for _ in 0..<120 {
            if Task.isCancelled { return false }
            if ready() { return true }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return false
    }
}
