import XCTest
@testable import JourneyPhoto

/// 打つたびの重さを減らす（2026-12-14 軽量化・札 #899）。見た目・動きは変えない。
///
/// ストーリーを作る画面のひとことは、画面の `@State` の文に持っていて、1字打つたびに（変換の途中の字も）
/// 約 3,500 行の画面全体を描き直していた。字は箱（`TextDraft`）に入れ、見張るのは欄の部品（`TextDraftReader`）だけ。
/// 画面全体がひとことで変わるのは「空か」と「開いた下書きのひとことと同じか」だけなので、
/// その2つ（`StoryComposerView.CaptionMark`）が変わったときだけ画面を描き直す。
/// 画面は Linux で描けないので、決まりは値で、つなぎ方は書き方で見る
@MainActor
final class TypingLightweightTests: XCTestCase {

    private func content(caption: String) -> StoryComposerContent {
        StoryComposerContent(shotIds: [Self.shot], overlays: [[]], caption: caption, location: "", song: nil,
                             durationSec: StoryService.defaultDurationSec, archive: false)
    }

    private static let shot = UUID()

    // MARK: - 値で見る

    /// 変わり目の写しは「空か」と「開いた下書きと同じか」だけを持つ（字が増えても、どちらも同じなら同じ値）
    func testCaptionMarkChangesOnlyAtTheVisibleTurningPoints() {
        typealias Mark = StoryComposerView.CaptionMark
        // 新しいストーリー（開いた下書きが無い）: 1字目で変わり、2字目からは変わらない
        XCTAssertNotEqual(Mark(caption: "", restored: nil), Mark(caption: "港", restored: nil), "書き始めで画面を描き直さない")
        XCTAssertEqual(Mark(caption: "港", restored: nil), Mark(caption: "港の夕方", restored: nil), "1字ごとに画面全体を描き直す")
        XCTAssertNotEqual(Mark(caption: "港", restored: nil), Mark(caption: "", restored: nil), "全部消したときに画面を描き直さない")
        // 開いた下書き: 同じ字に戻ったとき・外れたときに変わる（閉じる確認が切り替わる所）
        XCTAssertNotEqual(Mark(caption: "港", restored: "港"), Mark(caption: "港の", restored: "港"))
        XCTAssertEqual(Mark(caption: "港の", restored: "港"), Mark(caption: "港の夕", restored: "港"))
        XCTAssertTrue(Mark(caption: "", restored: "").matchesRestored)
        XCTAssertFalse(Mark(caption: "", restored: nil).matchesRestored, "開いた下書きが無いのに同じと数えた")
    }

    /// 🔴 ひとことだけを直したときの閉じる確認は、変わり目の写しと同じ所で切り替わる
    /// （写しが変わらない打ち方では、閉じる確認も変わらない＝画面を描き直さなくても古くならない）
    func testLeaveFlipsExactlyWhereTheMarkFlips() {
        let restored = content(caption: "港")
        let typed = ["港", "港の", "港の夕方", "港", "", "港"]
        var lastMark: StoryComposerView.CaptionMark?
        var lastLeave: UnsavedLeave?
        for text in typed {
            let mark = StoryComposerView.CaptionMark(caption: text, restored: restored.caption)
            let leave = StoryComposerView.leave(content(caption: text), restored: restored)
            if let lastMark, let lastLeave, mark == lastMark {
                XCTAssertEqual(leave, lastLeave, "写しが同じなのに閉じる確認が変わった（\(text)）")
            }
            XCTAssertEqual(leave == .confirm, !mark.matchesRestored, text)
            lastMark = mark
            lastLeave = leave
        }
    }

    // MARK: - つなぎ方を書き方で見る

    /// 画面はひとことの箱を見張らずに持ち、欄の部品だけが見る
    func testComposerCaptionIsObservedOnlyByTheField() throws {
        let composer = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryComposerView.swift")
        XCTAssertTrue(composer.contains("@State private var captionDraft = TextDraft()"))
        XCTAssertFalse(composer.contains("@State private var caption = \"\""), "画面全体がひとことの字を見ている")
        XCTAssertFalse(composer.contains("@ObservedObject private var captionDraft"), "画面全体が箱を見張っている")
        let block = slice(composer, from: "private var captionBlock: some View", to: "if !place.location.isEmpty")
        XCTAssertTrue(block.contains("TextDraftReader(draft: captionDraft) { _ in"), "欄が箱を見張っていない（直した字が欄に戻らない）")
        XCTAssertTrue(block.contains("get: { caption }"))
        XCTAssertTrue(block.contains("set: { caption = PostLimits.limited(old: caption,"), "上限で止める直しが抜けた")
    }

    /// ひとことを書く道は1つ（`caption` の setter）で、同じ字は書かない・変わり目の写しを必ず直す
    func testCaptionSetterKeepsTheMarkInStep() throws {
        let composer = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryComposerView.swift")
        let setter = slice(composer, from: "private var caption: String {", to: "private func noteCaption()")
        XCTAssertTrue(setter.contains("get { captionDraft.text }"))
        XCTAssertTrue(setter.contains("if captionDraft.text != newValue { captionDraft.text = newValue }"),
                      "同じ字でも書いて、欄を余計に描き直す（前の `@State` と違う）")
        XCTAssertTrue(setter.contains("noteCaption()"))
        // 箱へ直に書く所は setter だけ（ほかから書くと、変わり目の写しが古くなり閉じる確認がずれる）
        XCTAssertEqual(composer.components(separatedBy: "captionDraft.text = ").count - 1, 1)
        // 開いた下書きが替わったら写しを取り直す
        XCTAssertTrue(composer.contains("restoredContent = store == nil ? content : nil\n        noteCaption()"))
        XCTAssertEqual(composer.components(separatedBy: "restoredContent = ").count - 1, 1,
                       "開いた下書きを替える所が増えた（そこでも `noteCaption()` を呼ぶ）")
    }

    /// 画面全体は変わり目の写しを読む（読まないと、写しが変わっても画面が描き直されない）
    func testScreenReadsTheMarkWhereCaptionChangesWhatIsShown() throws {
        let composer = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryComposerView.swift")
        let leave = slice(composer, from: "private var leave: UnsavedLeave {", to: "enum Stage")
        XCTAssertTrue(leave.contains("_ = captionMark"), "ひとことだけを直したときに閉じる確認が古いまま")
        let shown = slice(composer, from: "private var captionShown: Bool {", to: "private var captionAreaShown")
        XCTAssertTrue(shown.contains("_ = captionMark"), "書き始めたときに欄の出し入れが古いまま")
        // 閉じる確認は画面の外枠に付いている（いつも読まれる）
        XCTAssertTrue(composer.contains(".unsavedCloseGuard(leave, isPresented: $showLeaveConfirm,"))
    }

    // MARK: -

    private func slice(_ text: String, from start: String, to end: String) -> String {
        guard let head = text.range(of: start) else {
            XCTFail("「\(start)」が無い")
            return ""
        }
        guard let tail = text.range(of: end, range: head.upperBound..<text.endIndex) else {
            XCTFail("「\(end)」が無い")
            return ""
        }
        return String(text[head.lowerBound..<tail.lowerBound])
    }
}
