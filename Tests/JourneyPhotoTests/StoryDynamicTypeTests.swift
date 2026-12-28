import XCTest
@testable import JourneyPhoto

/// 🔴 **ストーリーまわりの文字は Dynamic Type に付いてくる**（2026-10-02 の調査）。
///
/// 以前は `.system(size: 14)` のような固定の大きさで、文字を大きくしている人にも
/// 小さいままだった。文字の種類（`.subheadline` など）に替え、写真の上の飾りは
/// `StoryViewerView.chromeTypeLimit` で上限を切る。
///
/// 画面は Linux で描けないので、**ソースに固定の大きさが戻っていないこと**を見る。
/// 写真に焼き込む文字（`StoryTextLayer`・`TextOverlay`）と `AppLogo` は対象外
/// （見る人と同じ位置・同じ大きさに出すため固定のまま）
final class StoryDynamicTypeTests: XCTestCase {

    /// 固定のままでよい行（中身の一部で当てる）
    private static let allowed: [String: [String]] = [
        // 52pt の升に入れる絵文字のスタンプ（絵として選ぶもの。文字ではない）
        "Stories/StickerTray.swift": [".font(.system(size: 30))"],
        // 印（揃え、戻る、消す）と、幅の決まった1列に並ぶ書体の名前、背景の「A」、色の丸の印
        "Stories/StoryTextTypingView.swift": [".system(size: 17, weight: .semibold)", ".system(size: 15, weight: .semibold)",
                                              ".system(size: 13, weight: .semibold)", ".system(size: 16, weight: .bold)",
                                              ".system(size: 14, weight: .bold)"],
    ]

    private static let files = [
        "Stories/StoryViewerView.swift",
        "Stories/StoryInsightsView.swift",
        "Stories/StoryAudienceSheet.swift",
        "Stories/StoryCloseFriendsRow.swift",
        "Stories/SongStartSheet.swift",
        "Stories/StickerTray.swift",
        "Stories/StoriesRow.swift",
        "Stories/StoryComposerView.swift",
        "Stories/StoryTextTypingView.swift",
    ]

    func testStoryScreensDoNotUseFixedTextSizes() throws {
        for file in Self.files {
            let source = try AppSources.text("Sources/JourneyPhoto/Features/" + file)
            let fixed = source.components(separatedBy: "\n").enumerated().filter { _, line in
                // 注記（`//`）の中は数えない
                !line.trimmingCharacters(in: .whitespaces).hasPrefix("//")
                    && line.contains(".system(size:")
                    && !(Self.allowed[file] ?? []).contains { line.contains($0) }
            }
            XCTAssertTrue(fixed.isEmpty,
                          "\(file) に固定の大きさの文字が残っている: "
                          + fixed.map { "\($0.offset + 1)行" }.joined(separator: ", "))
        }
    }

    /// 写真の上の飾りの上限は、読める大きさまで（小さく止めすぎない）
    func testChromeLimitIsAboveDefault() {
        XCTAssertGreaterThanOrEqual(StoryViewerView.chromeTypeLimit, .xxLarge)
    }
}
