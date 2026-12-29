import XCTest
@testable import JourneyPhoto

/// 画面をまたぐ言葉と書き方のずれ（2026-11-30 判断・owner「細かいとこのデザインなどよろしく、こだわりたい」）。
/// 文字列のソースは照らさず、関数が返す値で確かめる。
final class WordingConsistencyTests: XCTestCase {

    /// 数と単位のあいだに空きを入れない（「3件」「12枚」）。前は「3 件」と「3件」が画面ごとに割れていた
    private static let spacedUnit = try! NSRegularExpression(
        pattern: "[0-9] (件|枚|人|回|日|分|時間|か所|か月|年|通|本|個|つ|週|秒|泊|冊|周|県)")

    private func assertNoSpacedUnit(_ text: String?, file: StaticString = #filePath, line: UInt = #line) {
        guard let text else { return XCTFail("文が無い", file: file, line: line) }
        let range = NSRange(text.startIndex..., in: text)
        XCTAssertNil(Self.spacedUnit.firstMatch(in: text, range: range), "数と単位のあいだに空き: \(text)",
                     file: file, line: line)
    }

    func testNumbersAndUnitsAreJoined() throws {
        let now = try XCTUnwrap(ServerDate.parse("2027-01-15T08:00:00Z"))
        let samples: [String?] = [
            TrunkText.redoTitle(left: 2),
            TrunkGachaText.coinsInHand(3),
            OfflineTripText.progressPlaces(done: 3, total: 6),
            OfflineTripText.progressAccessibility(done: 3, total: 6),
            OfflineTripText.settingsDetail(count: 2, bytes: 48_000_000),
            SavedSpotsTrip.createLabel(count: 3),
            TripPlanText.listSubtitle(count: 4),
            VisitedMapText.prefectureAccessibility("東京都", count: 5),
            StoryPlayback.remaining(until: "2027-01-16T06:00:00Z", now: now),
            StoryPlayback.remaining(until: "2027-01-15T08:30:00Z", now: now),
            DMText.requestNote(name: "B", remaining: 3, language: "ja"),
            DMText.firstMessageNote(name: "B", language: "ja"),
            PhotoMetaLine.groupPosition(2, of: 3),
            RelativeTime.ago("2027-01-12T08:00:00Z", now: now),
        ]
        for text in samples { assertNoSpacedUnit(text) }
        XCTAssertEqual(StoryPlayback.remaining(until: "2027-01-16T06:00:00Z", now: now),
                       L("あと22時間で消えます", "Disappears in 22h"))
    }

    /// 名前とつなぐ「さん」は空きなし（「Bさん」）
    func testHonorificIsJoinedToTheName() {
        XCTAssertEqual(DMText.firstMessageNote(name: "B", language: "ja"),
                       "Bさんが承認するまで、送れるのは3通までで、リンクは送れません")
        XCTAssertEqual(DMText.requestNote(name: "B", remaining: 1, language: "ja"), "Bさんが承認するまで、あと1通送れます")
        XCTAssertEqual(BlockConfirmationText.title("mika"), L("mikaさんをブロックしますか？", "Block mika?"))
    }

    /// ブロックの文は1つずつ（確認、知らせ、説明）。前は5通りあった
    func testBlockTextsAreShared() {
        // 見えなくなる物は4つとも言う（「ブロックした人」の説明と通報の説明で同じ・2026-11-30 確かめ役）
        XCTAssertEqual(BlockConfirmationText.effect,
                       L("相手の投稿が見えなくなり、ストーリー、メッセージ、通知はおたがいに見えなくなります。あなたが全体に公開した写真は、相手にも見えます。",
                         "You won't see their posts, and you won't see each other's stories, messages or notifications. They can still see photos you share with everyone."))
        XCTAssertTrue(BlockConfirmationText.effectAndUndo.hasPrefix(BlockConfirmationText.effect))
        XCTAssertEqual(BlockConfirmationText.effectAndUndo,
                       L("相手の投稿が見えなくなり、ストーリー、メッセージ、通知はおたがいに見えなくなります。あなたが全体に公開した写真は、相手にも見えます。設定から解除できます。",
                         "You won't see their posts, and you won't see each other's stories, messages or notifications. They can still see photos you share with everyone. You can undo this in Settings."))
        XCTAssertEqual(BlockConfirmationText.message,
                       L("相手の投稿が見えなくなり、ストーリー、メッセージ、通知はおたがいに見えなくなります。あなたが全体に公開した写真は、相手にも見えます。相手には知らされません。設定から解除できます。",
                         "You won't see their posts, and you won't see each other's stories, messages or notifications. They can still see photos you share with everyone. They won't be told. You can undo this in Settings."))
        // 全体に公開した写真は、ブロックした相手にも見え続ける（サーバーは相手を見分けられない口で配る）。見えなくなるとは言わない
        for text in [BlockConfirmationText.effect, BlockConfirmationText.message, BlockConfirmationText.blockedMessage] {
            XCTAssertTrue(text.contains(L("全体に公開した写真は、相手にも見えます", "They can still see photos you share with everyone")), text)
            XCTAssertFalse(text.contains(L("おたがいの投稿", "each other's posts")), text)
        }
        XCTAssertEqual(BlockConfirmationText.done,
                       L("ブロックしました。設定から解除できます。", "Blocked. You can undo this in Settings."))
    }

    /// 「通報する」と旗、「すべて見る」、「共有」、「撮影地の詳細」はアプリで1つの言い方
    func testSharedActionWords() {
        XCTAssertEqual(Labels.Common.report, L("通報する", "Report"))
        XCTAssertEqual(Labels.Common.reportSymbol, "flag")
        XCTAssertEqual(StoryPlayback.reportTitle, Labels.Common.report)
        XCTAssertEqual(Labels.Common.seeAll, L("すべて見る", "See all"))
        XCTAssertEqual(Labels.Common.share, L("共有", "Share"))
        XCTAssertEqual(Labels.Common.placeDetails, L("撮影地の詳細", "Place details"))
    }

    /// 読めなかったときの文は、下の「もう一度試す」と合う（「引き下げて読み直せます」と言わない）
    func testLoadFailedTextMatchesTheRetryButton() {
        XCTAssertEqual(Labels.Common.checkConnection,
                       L("通信を確かめて、もう一度お試しください。", "Check your connection and try again."))
        XCTAssertEqual(DMText.loadFailedMessage, Labels.Common.checkConnection)
        XCTAssertFalse(Labels.Common.checkConnection.contains("引き下げ"))
    }

    /// 地方の名前は「・」で区切らずに出す（2026-12-02 から九州と沖縄は別の地方・`PrefectureAreas`）
    func testRegionNameIsShownWithoutMiddleDot() throws {
        XCTAssertEqual(try XCTUnwrap(PrefectureAreas.area(of: "沖縄県")).title, L("沖縄", "Okinawa"))
        for area in PrefectureAreas.all {
            XCTAssertFalse(area.title.contains("・"), area.name)
            XCTAssertFalse(area.name.contains("・"), area.name)
        }
    }

    /// 設定のいちばん下の接続先は staging のときだけ
    func testVersionLineShowsTheServerOnlyOnStaging() {
        XCTAssertEqual(SettingsView.versionLine(version: "1.2.3 (1)", environment: .production),
                       L("バージョン 1.2.3 (1)", "Version 1.2.3 (1)"))
        XCTAssertTrue(SettingsView.versionLine(version: "1.2.3 (1)", environment: .staging).hasSuffix("staging"))
    }

    /// 設定の中の画面の名前は「通知」。ベルの画面「お知らせ」と分ける
    func testSettingsSectionIsCalledNotifications() {
        XCTAssertEqual(SettingsOutline.Part.notifications.title, L("通知", "Notifications"))
        XCTAssertNotEqual(SettingsOutline.Part.notifications.title, AppHeaderInbox.bellLabel(unread: false))
    }

    /// 送れなかった物を送り直すボタンは、どこでも同じ文（2026-12-10・英語が「Try again」と「Send again」に割れていた）
    func testSendAgainIsOneWording() {
        XCTAssertEqual(Labels.Common.sendAgain, L("もう一度送る", "Send again"))
        XCTAssertNotEqual(Labels.Common.sendAgain, Labels.Common.retry, "送り直すのは「もう一度送る」。読み直すのは「もう一度」")
    }

    /// 「もう一度送る」は `Labels.Common.sendAgain` の1か所にだけ書く（画面が写しを持たない）。
    /// 2026-12-21: 残していた `FeedbackSheet.swift` も `Labels.Common.sendAgain` に替えた
    func testSendAgainIsWrittenOnlyInLabels() throws {
        let allowed: Set<String> = ["Labels.swift"]
        let files = try AppSources.swiftFiles()
        let writers = files.filter { $0.text.contains("L(\"もう一度送る\"") }.map(\.name)
        XCTAssertEqual(Set(writers).subtracting(allowed), [], "「もう一度送る」を直に書いている（Labels.Common.sendAgain を使う）")
        XCTAssertEqual(Set(writers), allowed, "許した所が直った。ここから消す")
        // 送り直すボタンが共通の文を読んでいること
        for name in ["StoriesRow.swift", "StoryComposerView.swift", "StoryViewerView.swift", "UploadSummary.swift",
                     "DMBubble.swift", "FeedbackSheet.swift"] {  // 会話の送り直しは 2026-12-11 に DMBubble.swift（`DMOutgoingStatus`）へ分けた
            let file = try XCTUnwrap(files.first { $0.name == name }, name)
            XCTAssertTrue(file.text.contains("Labels.Common.sendAgain"), name)
        }
    }
}
