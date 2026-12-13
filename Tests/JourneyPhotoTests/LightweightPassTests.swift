import XCTest
@testable import JourneyPhoto

/// 見た目を変えずに軽くする（2026-12-13・ひゃんさん「見た目はそのままで重さガッツリ削りたい」）。
/// 画面の組みは Linux で描けないので、見張りは書き方で見る。動きで確かめられる所は値で見る
final class LightweightPassTests: XCTestCase {

    // MARK: - 知らせを出すだけの画面は見張らない

    /// 知らせの中身を画面で読むのは2つだけ。ほかは `@ToastSender`（環境の参照）で受け、知らせのたびに描き直さない
    func testOnlyToastReadersObserveToastCenter() throws {
        let readers: Set<String> = ["Features/Common/ToastOverlay.swift", "Features/Search/SearchBottomField.swift"]
        var observing: [String] = []
        for file in try AppSources.swiftFiles() {
            let code = AppSources.droppingCommentLines(file.text)
            if code.contains("@EnvironmentObject private var toasts: ToastCenter")
                || code.contains("@ObservedObject private var toasts: ToastCenter") {
                observing.append(file.path)
            }
        }
        // ToastOverlay.swift には入れ物（ToastOverlayHost）と本体の2つ
        XCTAssertEqual(Set(observing), readers, "知らせを出すだけの画面が ToastCenter を見張っている（知らせのたびに画面ごと描き直す）")
    }

    /// 見張らない口に、アプリが同じ1つを配っている（配り忘れると起動で止まる）
    func testAppInjectsToastSenderEnvironment() throws {
        let app = try AppSources.code("Sources/JourneyPhoto/App/JourneyPhotoApp.swift")
        XCTAssertTrue(app.contains(".environmentObject(toasts)"))
        XCTAssertTrue(app.contains(".environment(\\.toastCenter, toasts)"))
    }

    /// RootView は知らせを見張らない（高さの値も入れ物が読む）
    func testRootViewDoesNotObserveToasts() throws {
        let root = try AppSources.code("Sources/JourneyPhoto/App/RootView.swift")
        XCTAssertTrue(root.contains("@ToastSender private var toasts"))
        XCTAssertFalse(root.contains("toasts.keepClearAbove"), "RootView が知らせの高さを読むと、知らせのたびに全体を描き直す")
    }
}
