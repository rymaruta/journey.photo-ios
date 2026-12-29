import SwiftUI

/// 旅の記録の画面の「2026年の旅」の札（2026-12-23・案「1周年にすること」の1）。押すと `YearRecapView`。
/// ホームの札（12月と1月の最初の週だけ）が消えたあとも、ここからいつでも開ける。形は「行った県」の札と同じ
struct YearRecapEntryCard: View {

    let summary: YearRecap.Summary
    var publicPhotos: [Photo] = []

    @State private var opened: PageBox<YearRecapPage>?

    private var pageInput: YearRecapPage.Input { .init(summary: summary, publicPhotos: publicPhotos) }

    var body: some View {
        Button { opened = .opening(YearRecapPage(), over: opened, with: pageInput) } label: {
            HStack(spacing: JPSpace.s) {
                VStack(alignment: .leading, spacing: JPSpace.xxs) {
                    Text(summary.eyebrow)
                        .font(JPFont.rowTitle)
                        .foregroundStyle(WebTheme.foreground)
                    Text(summary.cardDetail)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                }
                Spacer(minLength: 0)
                if let cover = summary.covers.first {
                    Color.clear
                        .frame(width: VisitedMapEntryCard.thumbnailSize.width, height: VisitedMapEntryCard.thumbnailSize.width)
                        .overlay { RemoteImage(url: cover.gridImageURL, alignment: cover.gridAlignment) }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .accessibilityHidden(true)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, JPSpace.m)
            .padding(.vertical, JPSpace.xs)
            .frame(maxWidth: .infinity, minHeight: JPHeight.tallRow, alignment: .leading)
            .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.m))
            .overlay(RoundedRectangle(cornerRadius: JPRadius.m).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
            .contentShape(RoundedRectangle(cornerRadius: JPRadius.m))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, ProfileV2.gutter)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("travelRecord.yearRecap")
        .boxedDestination(item: $opened, input: pageInput)
    }
}

/// 1年のふり返りを開く入口（ホームの上の札）。見た目は呼ぶ側が渡し、画面は箱で積む（`PageBox`）。
/// 遅れて作る並び（`LazyVStack` など）の中には置かない——行き先が登録されない
struct YearRecapLink<Label: View>: View {
    let summary: YearRecap.Summary
    let publicPhotos: [Photo]
    @ViewBuilder let label: () -> Label
    @State private var opened: PageBox<YearRecapPage>?

    private var pageInput: YearRecapPage.Input { .init(summary: summary, publicPhotos: publicPhotos) }

    var body: some View {
        Button { opened = .opening(YearRecapPage(), over: opened, with: pageInput) } label: { label() }
            .buttonStyle(.plain)
            .boxedDestination(item: $opened, input: pageInput)
    }
}

/// 1年のふり返りの画面の箱の行き先（写真の配列を持つ画面を直に積まない・`PageBox`）
struct YearRecapPage: BoxedPage {
    struct Input: Equatable {
        let summary: YearRecap.Summary
        let publicPhotos: [Photo]
    }

    func page(_ input: Input) -> some View {
        YearRecapView(summary: input.summary, publicPhotos: input.publicPhotos)
    }
}
