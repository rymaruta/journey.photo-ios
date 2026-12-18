import XCTest
@testable import JourneyPhoto

/// 意見箱と通報の、利用者の原文の扱い（2026-12-18）。文字の見た目（リンク、書式）は型の値では確かめられないので、
/// 原文を出す画面のソースだけを文字で見張る（`Tools/source-reading-keep.json` に理由）。値で確かめられる所
/// （読んだ文が解釈されずそのままであること）は `AdminInboxTests`
final class AdminInboxSafetyWiringTests: XCTestCase {

    /// 原文は `Text(verbatim:)` だけで出す。`Text(文字列)` は書式（Markdown）に、リンクの API は開く道になる
    func testUserTextIsShownOnlyAsPlainCharacters() throws {
        let view = try AppSources.code("Sources/JourneyPhoto/Features/Admin/AdminInboxView.swift")
        XCTAssertTrue(view.contains("Text(verbatim: item.text)"))
        XCTAssertTrue(view.contains("Text(verbatim: note)"))
        for forbidden in ["AttributedString", "LocalizedStringKey", "Link(", "openURL", "textSelection", "ShareLink",
                          "UIPasteboard", "targetId", "item.id"] {
            XCTAssertFalse(view.contains(forbidden), "意見や通報の文を出す画面に \(forbidden) がある")
        }
    }

    /// 読んだ文は model のメモリだけ。端末にも記録にも書かない
    func testReadTextIsNeverStoredOrLogged() throws {
        let model = try AppSources.code("Sources/JourneyPhoto/Features/Admin/AdminInboxModel.swift")
        for forbidden in ["UserDefaults", "FileManager", "print(", "NSLog", "Logger"] {
            XCTAssertFalse(model.contains(forbidden), "意見や通報の文を持つ model に \(forbidden) がある")
        }
    }
}
