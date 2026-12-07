import XCTest
@testable import JourneyPhoto

/// 画面の文に「作例」を出さない（2026-12-07・札 #844）。
///
/// 「作例」は作る側の中の言葉で、利用者には何のことか伝わりにくい。Web の観光スポットの頁からは外した
/// （journey.photo-web #860・#861）ので、アプリも「写真」と言ってそろえる
/// （例:「写真を重ねて撮る」「写真を重ねて、同じ構図で撮れます」「構図の説明と線の配置図を見る」）。
/// 識別子・型の名前・サーバーの欄・注記（コードの中の言葉）は変えないので、見るのは文字列だけ
/// （`PlaceTermWordingTests` と同じ形・`NoMiddleDotSweepTests.literals`）
final class NoSakureiWordingTests: XCTestCase {

    /// 画面に出さないが、文字列に「作例」を書いてよい所（ファイル名: 文字列）。
    /// 使い方の頁の当てる言葉（`AskHelpPage.keywords` / `hints`）は、利用者が「作例」と打って聞いたときに
    /// 頁を引くための語で、画面には出ない（`AskHelpPages.matching`。「撮りどき」を検索語に残したのと同じ考え）
    static let allowed: Set<String> = ["AskHelpPages.swift: 作例"]

    func testNoSakureiInAppStrings() throws {
        var left: [String] = []
        for file in try AppSources.swiftFiles() {
            let text = file.text
            // 「作例」の無いファイルは、どの文字列にも無い（文字列を拾う前に飛ばす・札 #610）
            guard text.contains("作例") else { continue }
            for literal in NoMiddleDotSweepTests.literals(text) where literal.contains("作例") {
                let key = "\(file.name): \(literal)"
                if Self.allowed.contains(key) { continue }
                left.append(key)
            }
        }
        XCTAssertEqual(left, [], "画面の文に「作例」が戻った。「写真」などふつうの言葉にする（札 #844）")
    }

    /// 許す一覧が、本当に当てる言葉としてだけ使われている（画面に出す題や本文には無い）
    func testAllowedOnlyAsSearchWords() {
        for page in AskHelpPages.all {
            XCTAssertFalse(page.title.contains("作例"), page.slug)
            XCTAssertFalse(page.lines.contains { $0.contains("作例") }, page.slug)
        }
        // 「作例」と打って聞いた人も、「写真を重ねて」と聞いた人も、重ねて撮る使い方の頁に届く
        XCTAssertEqual(AskHelpPages.matching("作例を重ねて撮るには？").first?.slug, "compose-camera")
        XCTAssertEqual(AskHelpPages.matching("写真を重ねて撮るには？").first?.slug, "compose-camera")
    }

    /// カメラの使い道の説明（設定アプリと許可のダイアログに出る）にも出さない
    func testCameraUsageDescriptionHasNoSakurei() throws {
        let root = AppSources.root.deletingLastPathComponent().deletingLastPathComponent()
        let yml = try String(contentsOf: root.appendingPathComponent("project.yml"), encoding: .utf8)
        let line = try XCTUnwrap(yml.components(separatedBy: "\n").first { $0.contains("NSCameraUsageDescription:") })
        XCTAssertFalse(line.contains("作例"), line)
        XCTAssertTrue(line.contains("写真を重ねて撮る"), line)
        let strings = try String(contentsOf: AppSources.root.appendingPathComponent("Resources/ja.lproj/InfoPlist.strings"),
                                 encoding: .utf8)
        XCTAssertFalse(strings.contains("作例"))
    }

    /// 言い換えた文の値（Web と同じ言い方）
    func testReplacedWording() {
        XCTAssertEqual(SpotScreen.sectionEyebrow(.examples).text, L("写真", "PHOTOS"))
        XCTAssertEqual(ComposeGuide.counter(spotName: "鍋ヶ滝", index: 0, count: 3), L("鍋ヶ滝\u{2002}写真 1 / 3", "鍋ヶ滝\u{2002}Photo 1 / 3"))
        XCTAssertEqual(CompositionExample.bundledCaption, L("この構図で撮った写真", "Photo using this composition"))
        XCTAssertFalse(HomeSpotShelf.note.contains("作例"))
        XCTAssertFalse(OfflineTripText.beforeBody(stops: 2).contains("作例"))
        XCTAssertFalse(UploadDetails.sampleNote.contains("作例"))
    }
}
