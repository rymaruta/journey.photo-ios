import XCTest
@testable import JourneyPhoto

/// Pro の頁（板 18m）とメニューの Pro の行（板 18g）の言葉（2026-12-21）
final class ProPageTests: XCTestCase {

    /// 読めていない回数は出さない（「0」と言い切らない）
    func testAIRemaining() {
        XCTAssertNil(ProPageText.aiRemaining(nil))
        XCTAssertEqual(ProPageText.aiRemaining(280), "今月 あと 280回")
        XCTAssertEqual(ProPageText.aiRemaining(0), "今月 あと 0回")
    }

    /// AI に頼む行の回数は、Pro の1日の上限（札 #874 の4）
    func testAskValue() {
        XCTAssertEqual(ProPageText.askValue, "1日 \(AskLimits.proDay)回まで")
    }

    /// 乗車券の値は選んでいる券面の名前。選んでいない・読めない値は既定の券面
    func testPassValue() {
        XCTAssertEqual(ProPageText.passValue(faceStyle: nil), PassTicketFaceStyle.mars.name)
        XCTAssertEqual(ProPageText.passValue(faceStyle: PassTicketFaceStyle.brassPlate.rawValue), "真鍮の金属板")
        XCTAssertEqual(ProPageText.passValue(faceStyle: 200), PassTicketFaceStyle.mars.name)
    }

    func testTrunkValueCountsTheProModels() {
        XCTAssertEqual(ProPageText.trunkValue, "特別な型 \(TrunkModel.pro.count)")
    }

    /// 中黒で区切らない（画面の言葉の決まり）
    func testWordsHaveNoMiddleDot() {
        for w in [ProPageText.title, ProPageText.manage, ProPageText.featuresTitle, ProPageText.showTitle,
                  ProPageText.askValue, ProPageText.aiTripTitle, ProPageText.passTitle, ProPageText.menuNote, ProPageText.trunkValue] {
            XCTAssertFalse(w.contains("・") || w.contains("·"), w)
        }
    }

    /// 読み上げの添えは、押すと何が開くかを3つとも言い分ける
    func testHintsDiffer() {
        let hints = [ProStatusText.SettingsAction.manage, .paywall, .page].map(ProSettingsLayout.hint)
        XCTAssertEqual(Set(hints).count, 3)
    }
}
