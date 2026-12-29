import SwiftUI

/// お知らせと会話から開く、1本だけのストーリー（全画面）。**見たら輪の既読を付ける**（2026-12-28。前は渡し忘れていて、
/// お知らせから見終えた友だちの輪が、未読の色のままホームの先頭に残った）
struct SingleStoryViewer: View {
    let story: Story
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var seen: SeenStoriesStore

    var body: some View { Self.viewer(story, viewerId: auth.userId, seen: seen) }

    static func viewer(_ story: Story, viewerId: String?, seen: SeenStoriesStore) -> StoryViewerView {
        StoryViewerView(stories: [story], startIndex: 0, viewerId: viewerId, onSeen: { seen.markSeen($0) })
    }
}
