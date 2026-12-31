import SwiftUI

/// 日常の続き（`DailyPages`）の行。読んでいる間は輪、読めなかったら「もう一度」。続きが無ければ何も描かない
struct DailyMoreRow: View {
    @ObservedObject var pages: DailyPages
    /// 出たら続きを頼むか（ホームの並びの最後に置くとき。人のページの格子は、最後のマスが頼む）
    var asksOnAppear = false

    var body: some View {
        if pages.hasMore {
            Group {
                if pages.moreFailed {
                    RetryButton(isBusy: pages.isLoadingMore) { Task { await pages.loadMore() } }
                } else {
                    ProgressView()
                        .onAppear { if asksOnAppear { Task { await pages.loadMore() } } }
                }
            }
            .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
            .id(pages.pageCount)
        }
    }
}
