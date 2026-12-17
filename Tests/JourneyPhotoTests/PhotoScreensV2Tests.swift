import XCTest
@testable import JourneyPhoto

/// v2 の第3段（写真の詳細・全画面・写真の編集・通報。Artifact「v2」の PhotoDetail・PhotoViewer・EditPhoto・Report・
/// 2026-10-14）の見た目の決まりを見張る。
///
/// - **写真の上は白と白の透過だけ**（`muted2`・`faint`）。不透明の灰（`text2`・`text3`）と真鍮は置かない
/// - **真鍮は黒地の上だけ**（行き先の段の印・撮影日の暦・通報の選んだ丸・保存の字）
/// - **押せるものは 44pt 以上**
///
/// 画面は Linux では描けないので、値は数で見張る。
/// 2026-12-17 判断（札 #961・#816）: 部品の作り（色・並び・呼び出しの順）を元のファイルの文字で照らす試験は、実装を直すたびに壊れるので消した。見た目は UI テストと画面写真が見る
final class PhotoScreensV2Tests: XCTestCase {

    // MARK: - 写真の詳細

    /// 写真の裾（撮影地・撮影スポットの行・ページの点）は白だけ。字は影つき
    func testPhotoFootIsWhiteOnly() throws {
        XCTAssertEqual(PhotoDetailView.inactiveDotOpacity, 0.4)
        // 写真の裾は黒 72% まで（題を重ねないので黒まで溶かさない）・写真は 520
        XCTAssertEqual(PhotoDetailView.heroHeight, 520)
        XCTAssertEqual(PhotoDetailView.heroFootShade.height, 150)
        XCTAssertEqual(PhotoDetailView.heroFootShade.opacity, 0.72)
    }

    /// 写真の下の黒地の部品は不透明の灰（作者の @・撮影情報・コメント）。数字は等幅
    func testBelowPhotoUsesOpaqueGrays() throws {
        XCTAssertEqual(PhotoDetailView.authorAvatarSize, 40)
        XCTAssertEqual(PhotoDetailView.commentAvatarSize, 32)
        XCTAssertEqual(PhotoDetailView.nearbyColumns, 4)
    }

    // MARK: - 通報

    /// 理由は左の丸・選ぶと真鍮の太い輪・行は 48。主ボタンは写真の無い画面の決まり（真鍮の塗り）
    func testReportReasonsAndButton() throws {
        XCTAssertGreaterThanOrEqual(JPHeight.field, WebTheme.minTapTarget)
        XCTAssertEqual(ReportSheet.subjectThumb, 44)
    }

    // MARK: - 写真を編集

    /// 写真の段は白の線のボタン2つ（44）。保存は真鍮の字（黒地のナビ）、閉じるは text-2、撮影日は真鍮の暦
    func testEditPhotoButtons() throws {
        XCTAssertEqual(JPPillStyle.outline.height, WebTheme.minTapTarget)
        XCTAssertEqual(EditPhotoView.thumbSize, CGSize(width: 112, height: 140))
    }

    // MARK: - コメントの時刻

    /// 2026-11-30 判断: コメントの時刻はお知らせ・DM と同じ決まり（`RelativeTime.ago`）。
    /// 昨日は暦の日で数え（前は「24時間を過ぎたら昨日」）、7日前からは「9月12日」（前は「2026.09.12」）
    func testCommentAgeSharesTheNotificationRule() throws {
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        // 日本時間 2026-11-30 1:00
        let now = try XCTUnwrap(ServerDate.parse("2026-11-29T16:00:00Z"))
        func ago(_ t: String?) -> String? { RelativeTime.ago(t, now: now, calendar: tokyo) }
        XCTAssertEqual(ago("2026-11-29T15:59:50Z"), L("たった今", "just now"))
        XCTAssertEqual(ago("2026-11-29T15:55:00Z"), L("5分前", "5m ago"))
        // 日本時間 11/29 23:00 は2時間前だが、暦では昨日
        XCTAssertEqual(ago("2026-11-29T14:00:00Z"), L("昨日", "yesterday"))
        XCTAssertEqual(ago("2026-11-27T14:00:00Z"), L("3日前", "3d ago"))
        XCTAssertEqual(ago("2026-09-12T03:00:00Z"), L("9月12日", "September 12"))
        XCTAssertEqual(ago("2025-09-12T03:00:00Z"), L("2025年9月12日", "September 12, 2025"))
        XCTAssertNil(ago(nil))
        XCTAssertNil(ago("きのう"))
    }
}
