import XCTest
@testable import JourneyPhoto

/// 読めなかった写真の読み直し（`RemoteImageRetry`）。
///
/// **通信を増やしすぎない。** 一覧で圏外になると全部のマスが一斉に失敗する——自動は1回だけ、
/// その先は押したときだけ、押せる回数にも上限がある
final class RemoteImageRetryTests: XCTestCase {

    func testFirstFailureRetriesAutomaticallyOnceAfterAShortWait() {
        guard case .retryAutomatically(let seconds) = RemoteImageRetry.step(automaticDone: 0, manualDone: 0) else {
            return XCTFail("最初の失敗は自動で読み直す")
        }
        XCTAssertGreaterThan(seconds, 0, "すぐには叩かない（少し待つ）")
        XCTAssertLessThanOrEqual(seconds, 3, "待たせすぎない")
    }

    func testAfterTheAutomaticRetryItWaitsForATap() {
        XCTAssertEqual(RemoteImageRetry.step(automaticDone: 1, manualDone: 0, allowsManualRetry: true), .offerTap,
                       "自動は1回だけ。2回目の失敗は押して読み直す")
        XCTAssertEqual(RemoteImageRetry.step(automaticDone: 1, manualDone: 2, allowsManualRetry: true), .offerTap)
    }

    /// 押して読み直したあとの失敗で、**自動の読み直しが戻ってこない**
    func testManualRetryDoesNotRestartAutomaticRetries() {
        for manual in 0...5 {
            if case .retryAutomatically = RemoteImageRetry.step(automaticDone: 1, manualDone: manual, allowsManualRetry: true) {
                XCTFail("押したあとに自動で読み直している（manual=\(manual)）")
            }
        }
    }

    /// 🔴 **既定では押して読み直す記号を出さない**（ストーリーの左右送り・一覧の NavigationLink を奪う）
    func testManualRetryIsOffByDefault() {
        XCTAssertEqual(RemoteImageRetry.step(automaticDone: 1, manualDone: 0), .giveUp,
                       "既定は自動の1回だけ")
        XCTAssertEqual(RemoteImageRetry.step(automaticDone: 1, manualDone: 0, allowsManualRetry: false), .giveUp)
    }

    /// 押して読み直せるのは、決めた所だけ（写真の編集の1枚と、2026-12-21 からホームの写真と発見フィード、
    /// 2026-12-22 からコメントに続けて返す画面の写真、2026-12-27 から大きく見る画面）。
    /// ストーリー・旅の本では出さない
    func testOnlyCallersWithoutSurroundingTapsAllowManualRetry() throws {
        let allowing = try AppSources.swiftFiles()
            .filter { $0.name != "RemoteImage.swift" && $0.text.contains("allowsManualRetry: true") }.map(\.name)
        XCTAssertEqual(allowing.sorted(), ["CommentAnswersView.swift", "DiscoverFeedView.swift", "EditPhotoView.swift", "HomeMosaic.swift", "PhotoViewerView.swift"])
    }

    func testGivesUpAfterTheManualLimit() {
        XCTAssertEqual(RemoteImageRetry.step(automaticDone: 1, manualDone: RemoteImageRetry.manualLimit, allowsManualRetry: true), .giveUp)
    }

    /// 失敗し続ける写真を、押し続けたときに**何回読みに行くか**。上限で止まる
    func testTotalLoadsPerImageAreBounded() {
        var automatic = 0, manual = 0, loads = 1
        loop: while true {
            switch RemoteImageRetry.step(automaticDone: automatic, manualDone: manual, allowsManualRetry: true) {
            case .retryAutomatically: automatic += 1; loads += 1
            case .offerTap: manual += 1; loads += 1
            case .giveUp: break loop
            }
            if loads > 100 { return XCTFail("止まらない") }
        }
        XCTAssertEqual(automatic, 1, "自動は1回だけ")
        XCTAssertEqual(loads, RemoteImageRetry.maxLoads)
        XCTAssertLessThanOrEqual(loads, 5, "1枚につき最初＋自動1＋押して3 まで")
    }

    /// 🔴 **読み直しは `AsyncImage` を作り直して起こす**（`.id(attempt)`）。画面は Linux で
    /// 描けないので配線だけ文で見る——外すと、数だけ増えて読み直さない
    func testRemoteImageIsWiredToReload() throws {
        let files = try AppSources.swiftFiles()
        func code(_ name: String) throws -> String {
            AppSources.droppingCommentLines(try XCTUnwrap(files.first { $0.name == name }).text)
        }
        let source = try code("RemoteImage.swift")
        XCTAssertTrue(source.contains(".id(attempt)"))
        XCTAssertTrue(source.contains("allowsManualRetry: allowsManualRetry)"))
        // 押して読み直すボタンは1つの部品（写しを持たない）
        XCTAssertTrue(source.contains("ImageRetryButton(symbol: placeholderSymbol)"))

        // 写真1枚の読み込み中は灰色の面だけ（回る輪を出さない）。読めないときは「もう一度」を字で出し、
        // 字の入らない小さな枠では記号だけにする（2026-12-23・札 #1055）
        let small = try code("DownsampledRemoteImage.swift")
        for text in [source, small] {
            XCTAssertFalse(text.contains("ProgressView"), "写真の読み込み中に回る輪を出している")
            XCTAssertTrue(text.contains("WebTheme.surface"), "読み込み中の灰色の面が無い")
        }
        XCTAssertTrue(small.contains("Label(Labels.Common.retry, systemImage: \"arrow.clockwise\")"))
        XCTAssertTrue(small.contains("ViewThatFits {"), "小さな枠で字がはみ出す")
        XCTAssertTrue(small.contains(".accessibilityLabel(L(\"画像を読み込めませんでした。もう一度\""),
                      "読み直しのボタンに読み上げのラベル")
    }
}
