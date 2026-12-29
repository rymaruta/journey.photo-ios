import XCTest
@testable import JourneyPhoto

/// 入力欄の見本の字（placeholder）は白 50%（`WebTheme.placeholder`）にそろえる（2026-11-14 判断・点検「画面と手ざわり」の直すべき）。
///
/// 前は `WebTheme.placeholder` を定義したまま、どの入力欄も使っておらず、iOS の既定の見本の色で
/// 入力欄の地 #161617 に対して 2.2〜2.5:1 しか無かった（字の線 4.5:1 に届かない）。
/// 入力欄は `JPTextField`・`JPSecureField`（`Core/Design/FormParts.swift`）だけで作り、見本の色を一か所から当てる。
/// 画面は Linux で描けないので、書いてあるもので固定する（`SheetClosePlacementTests` と同じ作り）
@MainActor
final class InputPlaceholderTests: XCTestCase {

    private func allSources() throws -> [(name: String, text: String)] {
        try AppSources.swiftFiles().map { ($0.path, $0.text) }
    }

    /// 直に `TextField(`・`SecureField(` を書いてよい所。**どれも見本の字を自分で決めている**
    private static let allowed: [String: String] = [
        // 部品そのもの
        "Core/Design/FormParts.swift": "JPTextField・JPSecureField の中身",
        // 写真の上のひとこと。写真の上は白だけ（CLAUDE.md）なので、案内の字は白 90% ＋影を `prompt:` で自分で持つ
        "Features/Stories/StoryComposerView.swift": "写真の上のひとこと（prompt: で白を渡す）",
        // ストーリーの画面に直に打つ字。見本は置いたあとと同じ書体・色・縁で描く（入力欄の地が無い）
        "Features/Stories/StoryTextTypingView.swift": "写真の上に直に打つ文字（欄の地が無い）",
    ]

    /// 確かめの画面（`.alert`）の中の欄（iOS が描く）。iOS が部品を置き換えて描くので、自前の View に包むと
    /// 欄が出ない恐れがあり、見本の字も iOS が描く（白 50% を当てても得るものが無い）。この行だけ直の `TextField` を許す
    private static let alertFields: [String: [String]] = [
        "Features/Albums/AlbumsView.swift": [
            #"TextField(L("名前", "Name"), text: $renameTitle)"#,
            #"TextField(L("リンクか招待コード", "Link or invite code"), text: $inviteText)"#,
            #"TextField(L("名前", "Name"), text: $newTitle)"#,
        ],
        // グループの名前（2026-11-20 札 #582・アルバムの名前を変えると同じ確かめの画面の欄）
        "Features/Messages/GroupDetailView.swift": [
            #"TextField(L("グループの名前", "Group name"), text: $renameText)"#,
        ],
        // 旅行プランの題（2026-12-21・グループの名前を変えると同じ確かめの画面の欄）
        "Features/Trips/TripPostFields.swift": [
            #"TextField(L("旅の名前", "Trip name"), text: $text)"#,
        ],
        "Features/Trips/TripTitleButton.swift": [
            #"TextField(L("旅行プランの題", "Trip title"), text: $text)"#,
        ],
        // 自分のフィルムの名前（2026-12-29・グループの名前を変えると同じ確かめの画面の欄）
        "Features/Upload/PhotoEditFilmPanel.swift": [
            #"TextField(L("フィルムの名前", "Film name"), text: $newName)"#,
        ],
        // つまみの数字を直接入れる欄（2026-12-29・見本の字は今の値）
        "Features/Upload/PhotoEditSliderRow.swift": [
            #"TextField(current, text: $text)"#,
        ],
        "Features/Trips/TripPlanDetailView.swift": [
            #"TextField(L("例: 朝いちばんに行く", "e.g. Go first thing in the morning"), text: $noteText)"#,
        ],
    ]

    /// 確かめの画面の欄は直の `TextField` のまま（`JPTextField` に包むと確かめの画面に欄が出ない恐れ）
    func testAlertFieldsStayPlainTextField() async throws {
        let sources = try allSources()
        for (name, lines) in Self.alertFields {
            let text = try XCTUnwrap(sources.first { $0.name == name }?.text, name)
            let trimmed = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            for line in lines {
                XCTAssertTrue(trimmed.contains(line), "\(name): 確かめの画面の欄が直の TextField でない・\(line)")
            }
        }
    }

    /// 🔴 入力欄を `TextField(`・`SecureField(` で直に作らない（見本の字が iOS の既定の色に戻る）
    func testEveryInputUsesThePlaceholderComponent() async throws {
        let raw = try NSRegularExpression(pattern: #"(?<![A-Za-z_.])(TextField|SecureField)\("#)
        var bad: [String] = []
        for (name, text) in try allSources() where Self.allowed[name] == nil {
            // 確かめの画面の欄は、書いた行ごとに1回だけ許す（同じ字の欄を alert の外に足すと落ちる）
            var spare = Self.alertFields[name] ?? []
            for (index, line) in text.components(separatedBy: "\n").enumerated() {
                let code = line.components(separatedBy: "//").first ?? line
                if let hit = spare.firstIndex(of: code.trimmingCharacters(in: .whitespaces)) {
                    spare.remove(at: hit)
                    continue
                }
                let range = NSRange(code.startIndex..., in: code)
                if raw.firstMatch(in: code, range: range) != nil { bad.append("\(name):\(index + 1)") }
            }
        }
        XCTAssertEqual(bad, [], "入力欄は `JPTextField`・`JPSecureField` で作る（見本の字を白 50% にそろえる）")
    }

    /// 部品が見本の字を `WebTheme.placeholder` で組むこと（`prompt:` を渡さないと既定の色に戻る）
    func testComponentsPassThePlaceholderPrompt() async throws {
        let text = try AppSources.text("Sources/JourneyPhoto/Core/Design/FormParts.swift")
        XCTAssertTrue(text.contains("static let color = WebTheme.placeholder"))
        XCTAssertTrue(text.contains("TextField(title, text: $text, prompt: JPInputPrompt.text(title), axis: axis)"))
        XCTAssertTrue(text.contains("SecureField(title, text: $text, prompt: JPInputPrompt.text(title))"))
    }

    /// 白 50% は入力欄の地（surface-2 #161617）の上で字の線 4.5:1 を超える（板 01「35% は 3.0 で届かない」）
    func testPlaceholderContrastOnFieldSurface() async {
        // 白 50% を #161617 に重ねた色
        let bg = (r: 0x16, g: 0x16, b: 0x17)
        func mix(_ c: Int) -> Double { (255.0 * 0.5 + Double(c) * 0.5) / 255.0 }
        func lin(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func lum(_ r: Double, _ g: Double, _ b: Double) -> Double { 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b) }
        let fg = lum(mix(bg.r), mix(bg.g), mix(bg.b))
        let ground = lum(Double(bg.r) / 255, Double(bg.g) / 255, Double(bg.b) / 255)
        let ratio = (fg + 0.05) / (ground + 0.05)
        XCTAssertGreaterThan(ratio, 4.5)
        XCTAssertEqual(ratio, 5.24, accuracy: 0.05)
    }
}
