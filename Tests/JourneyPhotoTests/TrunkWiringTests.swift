import XCTest
@testable import JourneyPhoto

/// 旅のトランクの画面のつなぎ（画面は Linux で動かせないので、書き方を見張る・2026-10-17）
final class TrunkWiringTests: XCTestCase {

    private var root: URL {
        AppSources.repoRoot
    }

    private func trunkFiles() throws -> [(String, String)] {
        let dir = root.appendingPathComponent("Sources/JourneyPhoto/Features/Trunk")
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".swift") }.sorted()
        XCTAssertGreaterThanOrEqual(names.count, 8)
        return try names.map { ($0, try AppSources.code("Sources/JourneyPhoto/Features/Trunk/" + $0)) }
    }

    /// 🔴 画面写真の見本の届いた画面は、起動から1回だけ出す（2026-10-21）。全画面を閉じると下の画面が現れ直して
    /// `.task` が走り直し、閉じた1秒後にまた出ていた（`testCapturesTrunkArrived` の「『手持ちに入れておく』で閉じない」）
    @MainActor
    func testPreviewArrivalIsOfferedOnce() async throws {
        let arrivals = TrunkArrivals()
        XCTAssertFalse(arrivals.previewOffered)
        XCTAssertTrue(arrivals.claimPreviewOffer())
        XCTAssertFalse(arrivals.claimPreviewOffer(), "2回目も出してよいと答えた")
        XCTAssertTrue(arrivals.previewOffered)
    }

    /// 画面に「捨てる」を出さない（削除）・英語も用意する・系統の赤を行に出さない（危険は `WebTheme.danger`）
    func testWordingAndColors() throws {
        for (name, text) in try trunkFiles() {
            XCTAssertFalse(text.contains("捨て"), "\(name) に「捨てる」がある")
            XCTAssertFalse(text.contains("Color.red"), "\(name) に系統の赤")
            // 日本語の字を `L(` の外で `Text("…")` に直に書いていない（紙のラベルの刷りの字は `spec` から来る）
            for line in text.components(separatedBy: "\n") where line.contains("Text(\"") {
                let inside = line.components(separatedBy: "Text(\"").dropFirst().map { $0.prefix { $0 != "\"" } }
                for literal in inside where literal.unicodeScalars.contains(where: { $0.value >= 0x3000 }) {
                    XCTFail("\(name) に英語の無い字: \(literal)")
                }
            }
        }
        let pocket = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TrunkPocketView.swift")
        XCTAssertTrue(pocket.contains("kind: .danger"), "削除が危険の字になっていない")
        XCTAssertTrue(pocket.contains(".deleteConfirmation(.trunkLabel"), "削除を確かめていない")
    }

    /// 画面写真の見本の鍵は Debug だけ（Release では必ず効かない）
    func testPreviewKeysAreDebugOnly() throws {
        XCTAssertNil(PreviewSession.trunkSample, "テストでは見本が効いていない")
        XCTAssertFalse(PreviewSession.opensTrunkArrived)
        // 次の版（2026-10-17）: 硬貨の枚数の見本（カプセルの機械の「硬貨がありません」を撮る）
        XCTAssertNil(PreviewSession.trunkCoins)
        // ふたを開けた画面写真の会員証（2026-10-18）: 見本のサポーターの番号も Debug だけ・入っている本人だけ
        XCTAssertNil(PreviewSession.supporter)
        // UI テストが渡す起動の引数の名前で効く（見本の利用者で入っているときだけ）
        let keys = ["JPPreviewTrunk": "YES", "JPPreviewTrunkArrived": "YES", "JPPreviewTrunkCoins": "0",
                    "JPPreviewSupporter": "7"]
        PreviewDefaults.with(keys) {
            XCTAssertNil(PreviewSession.trunkSample, "見本の利用者でないのに見本が効いた")
            XCTAssertNil(PreviewSession.supporter, "見本の利用者でないのに会員証が出た")
        }
        PreviewDefaults.with(keys.merging([PreviewSession.defaultsKey: "me"]) { $1 }) {
            XCTAssertEqual(PreviewSession.trunkSample, .sample)
            XCTAssertTrue(PreviewSession.opensTrunkArrived)
            XCTAssertEqual(PreviewSession.trunkCoins, 0)
            XCTAssertEqual(PreviewSession.supporter?.number, 7)
        }
    }

    /// 次の版（2026-10-17）: トランクの画面に「ラベルを貼る」「部品箱」「カプセルの機械（硬貨の数）」の入口があり、
    /// 部品はトランクの絵と回す画面に映る。画面写真の試験が各画面を1枚ずつ撮る
    func testNextVersionEntriesAndScreenshots() throws {
        // 2026-12-12（案1）: 入口は2つの棚の6つのカード。目印は今までの行の名前のまま（`TrunkHome.identifier`）
        XCTAssertEqual(TrunkHome.identifier(TrunkHomeTile.stick), "trunk.stick.open")
        XCTAssertEqual(TrunkHome.identifier(TrunkHomeTile.parts), "trunk.partsBox")
        XCTAssertEqual(TrunkHome.identifier(TrunkHomeTile.gacha), "trunk.gacha.open")
        let coins = TrunkSample.state(isPro: false, coins: 3)
        XCTAssertEqual(TrunkHome.tileValue(.gacha, state: coins), "硬貨3枚", "入口に硬貨の数が無い")
    }
}

