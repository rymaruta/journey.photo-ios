import XCTest
@testable import JourneyPhoto

/// 2026-11-07 の言葉まわりの直し(接写の頁送りの読み上げ・新しくなったことのタブ名・下書きの期限の言い方)。
/// 画面は Linux で描けないので、書いてあるものを読んで見張る(クラスは MainActor ではない・同期でよい)
final class FollowupWordingTests: XCTestCase {

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// 新しくなったことの本文は、タブの表記(「探す」「マップ」)と合わせる(`Labels.searchTab`・`mapTab`)
    func testWhatsNewUsesTheRealTabNames() throws {
        let json = try source("Sources/JourneyPhoto/Resources/WhatsNew.json")
        XCTAssertFalse(json.contains("ホーム・さがす"), "タブは「探す」")
        XCTAssertFalse(json.contains("さがす・地図"), "タブは「マップ」")
        XCTAssertTrue(json.contains("ホーム、探す、マップ、"))
    }

    /// 移した下書きは保存日時より後から数えるので、期限を「保存から」と言わない。
    /// 2026-12-10 に説明のシートを「ストーリーの下書きは7日で消えます。」に縮めた（数え方の細かい点は使い方へ）
    func testDraftExpiryWordingIsFromCreation() throws {
        let text = try source("Sources/JourneyPhoto/Features/Drafts/DraftsText.swift")
        XCTAssertFalse(text.contains("保存から\\("), "期限を「保存から」と言っている")
        XCTAssertFalse(text.contains("days after saving"))
        XCTAssertTrue(text.contains("ストーリーの下書きは\\(days)日で消えます。"))
    }

    /// 編集をやめる確認に「破棄」「Discard」を使わない(何が起きるかで言う)
    func testPhotoEditCloseConfirmationWording() throws {
        let edit = try source("Sources/JourneyPhoto/Features/Upload/PhotoEditView.swift")
        XCTAssertTrue(edit.contains(#"L("編集を保存せずに閉じますか？", "Close without saving your edits?")"#))
        XCTAssertTrue(edit.contains(#"L("保存せずに閉じる", "Close without saving")"#))
        for file in ["Sources/JourneyPhoto/Features/Stories/StoryComposerView.swift",
                     "Sources/JourneyPhoto/Features/Stories/StoriesRow.swift"] {
            let text = try source(file)
            XCTAssertFalse(text.contains(#"L("やめる", "Discard")"#), "\(file) の英語が「Discard」のまま")
        }
    }
}
