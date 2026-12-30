import SwiftUI

/// 旅のストーリーをハイライトにまとめる提案の札（2026-12-22・板 43h・`StoryTripHighlight`）。
/// マイページのハイライトの場所に、答えるまで1枚だけ出す
struct HighlightSuggestionCard: View {

    let suggestion: StoryTripHighlight.Suggestion
    let showsEyebrow: Bool
    /// まとめ終えた
    let onDone: () -> Void
    let onLater: () -> Void

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @State private var saving = false
    /// 押し直しで同じハイライトを2つ作らないための控え（`HighlightEditorView` と同じ）
    @State private var createOnce = CreateOnce<HighlightService.Draft, Bool>()
    @State private var message: String?

    /// 並べる小さな絵の数（板 43h）
    private static let thumbLimit = 6
    private static let thumbHeight: CGFloat = 56

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsEyebrow {
                JPEyebrowLine(L("ストーリーハイライト", "STORY HIGHLIGHTS"),
                              spoken: L("ストーリーハイライト", "Story highlights"))
            }
            HStack(alignment: .center, spacing: 14) {
                ring
                VStack(alignment: .leading, spacing: 4) {
                    Text(StoryTripHighlight.heading(suggestion))
                        .font(JPFont.display(17, relativeTo: .headline))
                        .foregroundStyle(WebTheme.foreground)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(StoryTripHighlight.dateRange(suggestion))
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            thumbs
            if let message {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button {
                    // 門は押したその場で閉じる（二度押しで2つ作らない・`HighlightEditorView` と同じ）
                    guard !saving else { return }
                    saving = true
                    message = nil
                    Task { await make() }
                } label: {
                    Text(StoryTripHighlight.makeTitle).jpPillButton(.accent)
                        .opacity(saving ? 0 : 1)
                        .overlay { if saving { ProgressView().tint(WebTheme.accent) } }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(saving ? L("まとめています", "Creating") : StoryTripHighlight.makeTitle)
                .accessibilityIdentifier("highlights.suggestion.make")
                Button(action: onLater) {
                    Text(StoryTripHighlight.laterTitle).jpPillButton(.outline, height: JPHeight.primaryButton)
                }
                .buttonStyle(.plain)
                .accessibilityHint(L("この提案は、もう出ません", "This suggestion won't show again"))
                .accessibilityIdentifier("highlights.suggestion.later")
            }
            .disabled(saving)
            Text(StoryTripHighlight.footnote)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .offerCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("highlights.suggestion")
    }

    private var ring: some View {
        VStack(spacing: 6) {
            Group {
                if let cover = suggestion.cover { picture(cover) } else { WebTheme.card }
            }
            .frame(width: HighlightsRow.ringSide - 8, height: HighlightsRow.ringSide - 8)
            .clipShape(Circle())
            .padding(4)
            .overlay(Circle().strokeBorder(WebTheme.accent.opacity(0.6), lineWidth: JPStroke.hairline))
            Text(suggestion.title)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.foreground)
                .lineLimit(1)
        }
        .frame(width: HighlightsRow.ringSide)
        .accessibilityHidden(true)
    }

    private var thumbs: some View {
        HStack(spacing: 4) {
            ForEach(suggestion.stories.prefix(Self.thumbLimit)) { story in
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.thumbHeight)
                    .overlay { picture(story) }
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
            }
        }
        .accessibilityHidden(true)
    }

    /// 動画は絵として読めないので、輪の表紙と同じ印にする
    @ViewBuilder
    private func picture(_ story: Story) -> some View {
        if story.isVideo {
            WebTheme.card.overlay(Image(systemName: "play.circle").foregroundStyle(WebTheme.faint))
        } else if let url = story.imageURL {
            DownsampledRemoteImage(url: url, contentMode: .fill,
                                   assumedRatioLimit: StoryThumbnailSize.assumedRatioLimit,
                                   appearAnimation: .easeOut(duration: 0.15))
        } else {
            WebTheme.card
        }
    }

    private func make() async {
        do {
            try await environment.highlights.create(.init(title: suggestion.title, picked: suggestion.storyIds,
                                                          coverId: suggestion.cover?.id),
                                                    userId: auth.userId, once: createOnce)
            onDone()
        } catch {
            message = HighlightService.failureMessage(for: error, fallback: StoryTripHighlight.failure)
            // 控えのストーリーがもう無いと、押し直しても同じ断りになる。次に開いたら読み直す
            StoryTripHighlightFinder.forget()
        }
        saving = false
    }
}

/// 提案を探す（残したストーリーを読み、`StoryTripHighlight` で束ねる）。
/// マイページを開くたびに残したストーリーを読み直さないよう、答えを30分だけ控える
@MainActor
enum StoryTripHighlightFinder {

    private struct Found {
        let userId: String
        let at: Date
        let archive: [Story]
        let regions: [String: String]
    }
    private static var kept: Found?
    private static let keepsFor: TimeInterval = 30 * 60

    static func forget() { kept = nil }

    static func find(userId: String, highlights: [Highlight],
                     environment: AppEnvironment) async -> StoryTripHighlight.Suggestion? {
        let now = Date()
        let found: Found
        if let kept, kept.userId == userId, now.timeIntervalSince(kept.at) < keepsFor {
            found = kept
        } else {
            guard let archive = try? await environment.highlights.archive() else { return nil }
            // 索引は、座標から県を引くストーリーがあるときだけ読む
            var spots: [OfficialSpot] = []
            if StoryTripHighlight.needsSpotIndex(archive) {
                spots = await environment.spots.fetchIndexRows() ?? []
            }
            let rows = spots
            let regions = await Task.detached(priority: .utility) {
                let resolver = PrefectureResolver(spots: rows)
                var regions: [String: String] = [:]
                for story in archive { regions[story.id] = StoryTripHighlight.region(of: story, resolver: resolver) }
                return regions
            }.value
            found = Found(userId: userId, at: now, archive: archive, regions: regions)
            kept = found
        }
        let closed = StoryTripHighlightStore().closed(userId: userId)
        guard let suggestion = StoryTripHighlight.suggestion(archive: found.archive, highlights: highlights,
                                                             closed: closed, region: { found.regions[$0.id] },
                                                             now: now) else { return nil }
        // まだ公開中の自分のストーリーがある間は待つ（旅の途中で出すと、残りの日が入らない）。読めない回も待つ
        guard let live = try? await environment.stories.list(),
              !live.contains(where: { $0.userId == userId }) else { return nil }
        return suggestion
    }
}
