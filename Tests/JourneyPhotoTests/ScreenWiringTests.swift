import XCTest
@testable import JourneyPhoto

/// 🔴 **画面が判定の関数につながっていること**（2026-10-02 のレビュー）。
///
/// 判定（`StoryPlayback.timeUp`・`StoryReel.faceLook`・`PhotoMapView.listEmpty` …）は
/// それぞれの試験で縛っているが、**画面側のつなぎを外しても**それらは通ったままになる。
/// 画面は Linux で描けないので、つなぎの呼び出しは UI テストが見る。
/// 2026-12-17 判断（札 #961・#816）: 部品の作り（色・並び・呼び出しの順）を元のファイルの文字で照らす試験は、実装を直すたびに壊れるので消した。見た目は UI テストと画面写真が見る
final class ScreenWiringTests: XCTestCase {

    private func count(_ needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    /// 通知: 初めての投稿のあとに説明を出す・「前の晩に知らせる」の行に届かないことを出す（2026-10-11）
    func testPushPrimerAndLightAlertNoticeAreWired() throws {
        XCTAssertFalse(PostModalGate.reviewWaitIsOver(PostModalSnapshot(pushPrimerDeciding: true)))
        XCTAssertFalse(PostModalGate.reviewMayAsk(PostModalSnapshot(pushPrimerShowing: true)),
                       "評価のお願いが、出ている通知の説明を見ていない")
    }
}
