import SwiftUI

/// マイページの曲のカルーセル（2026-12-14 owner「マイページの曲5個くらい設定できるようにして欲しい /
/// マイページで見た時にカルーセルみたいにスワイプできたらいいね」）。
///
/// **今の曲の行（`ProfileBgmLine`・高さ 44）の場所に収める。マイページを縦に伸ばさない**
/// （プロジェクトのメモ: マイページは今の見た目が好き、場所を取る帯や列は足さない）。
/// - 1曲だけなら今までどおり行を1本出す（点も出さない）
/// - 2曲以上なら、行を横に並べて1曲ずつ送る（`.paging`）。行の中身・寸法は1曲のときと同じ
/// - 何曲目かは行の下の点（5pt・今の曲は真鍮、ほかは真鍮 30%）。**点は並びの外に重ねて描くだけ**で、
///   行と下の旅の記録の札の間（12pt）の真ん中に置く。高さは足さない
///   （黒い地の上の合図なので真鍮・CLAUDE.md の owner の好み）
/// - 試聴の進みの線はジャケットの外に 3pt はみ出す（`ProfileBgmLine`）。横のスクロールは中身を枠で切るので、
///   上下に 3pt の余白を中に持ち、外で同じだけ詰めて並びの高さを 44 のまま保つ
struct ProfileBgmCarousel: View {

    let songs: [Photo.Song]

    /// いま見えている曲（並びの番号）。`scrollPosition` が送るたびに書き換える
    @State private var page: Int? = 0

    /// 点の直径と間（写真の詳細の束の点 6pt より一段小さく。行と札の間 12pt に収める）
    nonisolated static let dotSide: CGFloat = 5
    nonisolated static let dotSpacing: CGFloat = 5
    /// 今でない曲の点の濃さ（真鍮）
    nonisolated static let inactiveDotOpacity: Double = 0.3
    /// 進みの線が行の上下にはみ出す幅（間 1＋線 2）
    nonisolated static var ringOverhang: CGFloat {
        ProfileBgmLine.progressGap + ProfileBgmLine.progressLineWidth
    }
    /// 点の中心を、行の下端からどれだけ下に置くか（行と下の札の間 12pt の真ん中）
    nonisolated static let dotsCenterBelowRow: CGFloat = JPSpace.s / 2

    var body: some View {
        if songs.count > 1 {
            carousel
        } else if let song = songs.first {
            ProfileBgmLine(song: song)
        }
    }

    private var carousel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            // 曲は最大5曲なので、まとめて作る（`Lazy` にすると読み上げで先の曲へ進めない）
            HStack(spacing: 0) {
                ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
                    ProfileBgmLine(song: song,
                                   position: ProfileSongs.position(index: index, count: songs.count))
                        .padding(.vertical, Self.ringOverhang)
                        .containerRelativeFrame(.horizontal) { width, _ in width }
                        .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $page)
        .padding(.vertical, -Self.ringOverhang)
        // 曲が減ったとき（編集から戻った）に、無い曲の番号を持ち続けない
        .onChange(of: songs.count) { _, count in
            page = Self.clampedPage(page, count: count)
        }
        .overlay(alignment: .bottom) {
            dots
                .offset(y: Self.dotsCenterBelowRow + Self.dotSide / 2)
        }
    }

    /// 何曲目かの点。押せない（行を横に払って送る）。読み上げは行の「5曲中1曲目」が言うので出さない
    private var dots: some View {
        let current = Self.clampedPage(page, count: songs.count) ?? 0
        return HStack(spacing: Self.dotSpacing) {
            ForEach(songs.indices, id: \.self) { index in
                Circle()
                    .fill(WebTheme.accent.opacity(index == current ? 1 : Self.inactiveDotOpacity))
                    .frame(width: Self.dotSide, height: Self.dotSide)
            }
        }
        .animation(.easeOut(duration: 0.15), value: current)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 曲の番号を並びの中に収める（無ければ nil）
    nonisolated static func clampedPage(_ page: Int?, count: Int) -> Int? {
        guard count > 0 else { return nil }
        return Swift.min(Swift.max(0, page ?? 0), count - 1)
    }
}
