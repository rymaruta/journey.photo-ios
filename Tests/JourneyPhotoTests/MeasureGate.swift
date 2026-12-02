import XCTest

/// 計測のための単体の試しを、**名指しした回だけ**走らせる門（CLAUDE.md「計測は名指しした回だけ」）。
///
/// 2026-11-20（札 #652・run 1602）: Xcode 27 のシミュレーターで端末の AI が使えるようになり、`OnDeviceAIProbeTests`
/// （10組を端末の AI に通す試し）が 138秒かかって1本の上限 60秒を超え、ふだんの単体テストの回を止めた（run 1600 では 16.7秒）。
///
/// 名指しは次のどちらか:
/// - `inputs[screens]` に名前を書く（`Tools/xcode-test.sh` が `TEST_RUNNER_JP_SCREENS` にして渡し、テストでは `JP_SCREENS`）
/// - 環境変数 `JP_MEASURE=<名前>`（手元で流すとき。`all` で全部）
enum MeasureGate {

    static func isNamed(_ name: String, environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        let key = name.lowercased()
        if let measure = environment["JP_MEASURE"]?.lowercased(), measure == "all" || measure.contains(key) { return true }
        guard let screens = environment["JP_SCREENS"], !screens.isEmpty else { return false }
        return screens.split(whereSeparator: { $0 == "," || $0 == "、" })
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .contains { !$0.isEmpty && key.contains($0) }
    }

    static func skipReason(_ name: String) -> String {
        "計測のための試しなので、名指しした回だけ走る（inputs[screens]=\(name) か JP_MEASURE=\(name)）"
    }
}

/// 門の決まりと、計測の試しが門を通っていること（門を外すと、ふだんの回でも走ってしまう）
final class MeasureGateTests: XCTestCase {

    func testOnlyNamedRunsMeasure() {
        let name = "OnDeviceAIProbeTests"
        XCTAssertFalse(MeasureGate.isNamed(name, environment: [:]), "ふだんの回で走る")
        XCTAssertFalse(MeasureGate.isNamed(name, environment: ["JP_SCREENS": ""]))
        XCTAssertFalse(MeasureGate.isNamed(name, environment: ["JP_SCREENS": "testSearchAsk, testCapturesSearchAsk"]))
        XCTAssertFalse(MeasureGate.isNamed(name, environment: ["JP_SCREENS": "all"]), "全部の回でも計測は走らせない")
        XCTAssertTrue(MeasureGate.isNamed(name, environment: ["JP_SCREENS": "testSearchAsk, OnDeviceAIProbeTests"]))
        XCTAssertTrue(MeasureGate.isNamed(name, environment: ["JP_SCREENS": "OnDeviceAIProbe"]))
        XCTAssertTrue(MeasureGate.isNamed(name, environment: ["JP_MEASURE": "OnDeviceAIProbeTests"]))
        XCTAssertTrue(MeasureGate.isNamed(name, environment: ["JP_MEASURE": "all"]))
    }

    func testProbeAndScriptGoThroughTheGate() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        // 端末の AI を測る試し（2026-12-02・札 #811 で検索の文と旅行プランの2本も門に入れた。ふだんの回で 7.3 秒と 3.1 秒・run 2120）
        let probes = [("OnDeviceAIProbeTests", "func testJapaneseQualityOfOnDeviceSuggestions()"),
                      ("SearchSentenceDeviceEvalTests", "func testOnDeviceAIReadsTheTwentyExamples()"),
                      ("TripAIDeviceEvalTests", "func testDeviceModelOnJapaneseRequests()")]
        for (name, function) in probes {
            let probe = try String(contentsOf: root.appendingPathComponent("Tests/JourneyPhotoTests/\(name).swift"), encoding: .utf8)
            XCTAssertTrue(probe.contains("static let measureName = \"\(name)\""), "\(name) の名指しの名前がクラスの名前と違う")
            let body = try XCTUnwrap(probe.range(of: function), name)
            let head = probe[body.upperBound...].prefix(400)
            XCTAssertTrue(head.contains("guard MeasureGate.isNamed(Self.measureName) else"), "\(name) が門を通っていない（ふだんの回でも走る）")
            XCTAssertTrue(head.contains("throw XCTSkip("), name)
            let beforeGate = String(probe[body.upperBound...].prefix(120))
            XCTAssertFalse(beforeGate.contains("let status") || beforeGate.contains("SystemLanguageModel"), "\(name) が門より先に端末の AI を見ている")
        }
        let script = try String(contentsOf: root.appendingPathComponent("Tools/xcode-test.sh"), encoding: .utf8)
        XCTAssertTrue(script.contains("export TEST_RUNNER_JP_SCREENS=\"${SCREENS:-}\""), "名指しがテストに届かない")
        let workflow = try String(contentsOf: root.appendingPathComponent(".github/workflows/ios-testflight.yml"), encoding: .utf8)
        XCTAssertTrue(workflow.contains("SCREENS: ${{ inputs.screens }}\n        run: bash Tools/xcode-test.sh unit"))
        // 単体と UI を2台で流す回（札 #811）も、名指しを単体の台に渡す
        XCTAssertTrue(workflow.contains("screens: ${{ inputs.screens }}"), "分けて流す回の単体の台に名指しが届かない")
        let part = try String(contentsOf: root.appendingPathComponent(".github/actions/mac-test-part/action.yml"), encoding: .utf8)
        XCTAssertTrue(part.contains("SCREENS: ${{ inputs.screens }}"), "分けて流す回の単体の台に名指しが届かない")
    }
}
