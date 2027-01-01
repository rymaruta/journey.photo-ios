import SwiftUI

/// ホームの一覧を待つ間の骨組み。**読み終えたあとと同じ並び、同じ高さ**: ストーリーの列、上のカード、写真の段
/// 。場所は初めから取り、灰は 0.3 秒たってから出す（`revealsLate`）
struct HomeListBones: View {

    /// ストーリーの列は、ログインしている人にだけ出る
    let showsStories: Bool
    /// ログインを確かめている間は nil
    let userId: String?

    @StateObject private var guess = StoryRowGuess()

    /// 並べる枠の形（大きい横長1枚のあとに2枚。ホームのいちばん多い組み）
    static let photos = PhotoBones.photos([(3, 2), (3, 2), (3, 2), (3, 2)])

    var body: some View {
        VStack(spacing: GalleryView.feedSpacing) {
            if showsStories {
                stories.viewTypeBoundary()
            }
            topCard.viewTypeBoundary()
            VStack(spacing: JPSpace.xxs) {
                ForEach(EditorialLayout.homeRows(Self.photos)) { row in
                    PhotoRow(row: row, gap: JPSpace.xxs) { _ in
                        RoundedRectangle(cornerRadius: HomeMosaic.corner).fill(WebTheme.surface4)
                    }
                }
            }
            .padding(.horizontal, HomeMosaic.edge)
        }
        .padding(.top, JPSpace.xs)
        .revealsLate()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("読み込み中", "Loading"))
    }

    /// ストーリーの列。`StoriesRow` が読み込み中に出す形と同じ高さ（前回だれかいた人は輪、いなかった人は低い行）
    @ViewBuilder
    private var stories: some View {
        switch guess.lead(userId: userId) {
        case .placeholders, .mine: rings
        case .emptyRow: lowRow
        }
    }

    /// だれも載せていない人の低い行（`StoriesRow` の「ストーリーに載せる」と同じ高さと余白）
    private var lowRow: some View {
        HStack(spacing: JPSpace.s) {
            Circle().fill(WebTheme.surface4)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
            JPTextBone(font: JPFont.bodyEmphasis, width: 128)
        }
        .frame(maxWidth: .infinity, minHeight: JPHeight.row, alignment: .leading)
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, 2)
        .padding(.bottom, JPSpace.xs)
    }

    /// 輪と名前（`StoriesRow` と同じ大きさと余白）
    private var rings: some View {
        HStack(alignment: .top, spacing: StoryRingMetrics.spacing) {
            ForEach(0..<StoriesRow.placeholderCount, id: \.self) { _ in
                VStack(spacing: StoryRingMetrics.nameSpacing) {
                    Circle().fill(WebTheme.surface4)
                        .frame(width: StoryRingMetrics.size, height: StoryRingMetrics.size)
                    JPTextBone(font: JPFont.caption, width: 44)
                }
            }
        }
        // 輪の名前と同じ上限で字を止める（大きな文字で列だけ高くならないように）
        .dynamicTypeSize(...StoryViewerView.chromeTypeLimit)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.leading, JPSpace.gutter)
        .padding(.top, 2)
        .padding(.bottom, JPSpace.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
    }

    /// 上のカード（写真の無いカードの形。眉、題、一行）
    private var topCard: some View {
        VStack(alignment: .leading, spacing: HomeTopCardView.lineSpacing) {
            JPTextBone(font: JPFont.eyebrow, width: 64)
            JPTextBone(font: JPFont.rowTitle, width: 170)
            JPTextBone(font: JPFont.caption, width: 200)
        }
        .padding(.horizontal, JPSpace.m)
        .frame(maxWidth: .infinity, minHeight: HomeTopCardView.cardHeight, alignment: .leading)
        .jpCardFace()
        .padding(.horizontal, JPSpace.gutter)
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = HomeListBones
        typealias D = ViewTypeDepth
        return [
            ("HomeListBones.body", V.Body.self),
            ("HomeListBones.stories", D.type { (v: V) in v.stories }),
            ("HomeListBones.rings", D.type { (v: V) in v.rings }),
            ("HomeListBones.topCard", D.type { (v: V) in v.topCard }),
        ]
    }
}

/// 骨組みのストーリーの列の形を決める。覚え（`StoryRowMemory`）は人ごとに1回だけ読む（描くたびに読まない）
@MainActor
final class StoryRowGuess: ObservableObject {
    private let memory: StoryRowMemory
    private var known: [String?: Bool] = [:]

    init(memory: StoryRowMemory = StoryRowMemory()) { self.memory = memory }

    /// 読み込み中の `StoriesRow` と同じ決まり。`userId` が nil（ログインを確かめている間）は、この端末で最後に読めた列から
    func lead(userId: String?) -> StoriesRow.Lead {
        StoriesRow.lead(settled: false, loaded: false, hasRings: false) {
            if let kept = known[userId] { return kept }
            let had = userId == nil ? memory.lastHadRings : memory.hadRings(for: userId)
            known[userId] = had
            return had
        }
    }
}

/// 骨組みに並べる、中身の無い写真（段の数と形を決めるだけ）
enum PhotoBones {
    /// 小さめの格子（`PhotoEvenGrid`）の3段。写真に替わっても段の高さが大きくは変わらない
    static let grid = photos(Array(repeating: (4, 5), count: 9))

    static func photos(_ sizes: [(width: Int, height: Int)]) -> [Photo] {
        sizes.enumerated().compactMap { i, size in
            let json = "{\"id\":\"bone-\(i)\",\"src\":\"\",\"width\":\(size.width),\"height\":\(size.height)}"
            return try? JSONDecoder().decode(Photo.self, from: Data(json.utf8))
        }
    }
}
