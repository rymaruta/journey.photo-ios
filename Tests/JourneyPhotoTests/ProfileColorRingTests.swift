import XCTest
@testable import JourneyPhoto

/// 顔の周りのプロフィールの色の輪（`ProfileColorRing`・2026-11-29 判断）。
/// 「なし」の人と黒い地で見えにくい色の人には出さない・保存の形（小文字の `#rrggbb`）にそろえる
@MainActor
final class ProfileColorRingTests: XCTestCase {

    /// 「なし」（空・無い）と読めない値には輪を出さない（既定の色に化かさない）
    func testNoRingWithoutAColor() {
        XCTAssertNil(ProfileColorRing.color(nil))
        XCTAssertNil(ProfileColorRing.color(""))
        XCTAssertNil(ProfileColorRing.color("   "))
        XCTAssertNil(ProfileColorRing.color("red"))
        XCTAssertNil(ProfileColorRing.color("#12345"))
        XCTAssertNil(ProfileColorRing.color("#gggggg"))
    }

    /// 選んだ色はそのまま（大文字・前後の空白は保存の形にそろえる）
    func testChosenColorIsShownAsIs() {
        XCTAssertEqual(ProfileColorRing.color("#34D399"), "#34d399")
        XCTAssertEqual(ProfileColorRing.color(" #38bdf8\n"), "#38bdf8")
        XCTAssertEqual(ProfileColorRing.color("#ffffff"), "#ffffff")
        XCTAssertEqual(ProfileColorRing.color("#f0565a"), "#f0565a")
    }

    /// 黒い地で見えにくい色は出さない（暗い線が「見た」のストーリーの輪の黒いすき間に見える）。
    /// 線引きは編集画面の注意書きと同じ `ThemeColor.isHardToSeeOnBlack`
    func testHardToSeeColorIsNotShown() {
        for hex in ["#000000", "#1a1a2e", "#202020", "#3b0a0a", "#1A1A2E"] {
            XCTAssertTrue(ThemeColor.isHardToSeeOnBlack(hex), "前提: \(hex) は見えにくい色")
            XCTAssertNil(ProfileColorRing.color(hex), hex)
        }
    }

    /// 真鍮に近い色は出さない（未見のストーリーの輪と見分けがつかない・Mac run 1946 の画面写真）。
    /// 金・山吹・オレンジのように系統は近くても離れた色は出す
    func testNearBrassColorIsNotShown() {
        for hex in ["#c9a66b", "#C9A66B", "#e0c38c", "#bfa77a", "#e5c07b", "#f2a66b", "#a0826d"] {
            XCTAssertTrue(ThemeColor.isNearBrass(hex), "\(hex) は真鍮に近い")
            XCTAssertNil(ProfileColorRing.color(hex), hex)
        }
        for hex in ["#d4af37", "#b8860b", "#fbbf24", "#ffd700", "#c0c0c0", "#ffffff", "#34d399"] {
            XCTAssertFalse(ThemeColor.isNearBrass(hex), "\(hex) は真鍮から離れている")
            XCTAssertNotNil(ProfileColorRing.color(hex), hex)
        }
    }

    /// 色の差の式（CIE76）。同じ色は 0、黒と白は 100
    func testColorDistance() {
        XCTAssertEqual(BrandPalette.colorDistance(0xC9A66B, 0xC9A66B), 0, accuracy: 0.0001)
        XCTAssertEqual(BrandPalette.colorDistance(0x000000, 0xFFFFFF), 100, accuracy: 0.1)
        XCTAssertEqual(BrandPalette.colorDistance(0xC9A66B, 0xD4AF37), 28.1, accuracy: 0.2)
    }

    /// 編集画面の一言は、輪に出ない色（暗い色と真鍮に近い色）のときだけ。「なし」・読めない値・ふつうの色には出さない
    func testRingHiddenNoticeIsShownForColorsTheRingSkips() {
        for hex in ["#000000", "#1a1a2e", "#c9a66b", "#C9A66B", "#e0c38c", "#f2a66b"] {
            XCTAssertTrue(ThemeColor.isHiddenFromRing(hex), hex)
        }
        for hex in ["", "garbage", "#34d399", "#ffffff", "#d4af37", "#38bdf8"] {
            XCTAssertFalse(ThemeColor.isHiddenFromRing(hex), hex)
        }
        // 一言の線引きと輪の線引きが割れない（読める色なら「輪に出ない」と「一言が出る」が同じ）
        for hex in ["#000000", "#1a1a2e", "#3b0a0a", "#c9a66b", "#e0c38c", "#bfa77a", "#a0826d",
                    "#34d399", "#ffffff", "#d4af37", "#fbbf24", "#f0565a", "#38bdf8"] {
            XCTAssertEqual(ProfileColorRing.color(hex) == nil, ThemeColor.isHiddenFromRing(hex), hex)
        }
    }

    /// 真鍮に近い色を色選びで選んだときも読み上げる（暗い色と同じ）。出たままの色替え・読み込みでは読み上げない
    func testRingHiddenIsAnnouncedForNearBrassToo() {
        XCTAssertTrue(ThemeColor.shouldAnnounceRingHidden(old: "#34d399", new: "#c9a66b", picking: true))
        XCTAssertFalse(ThemeColor.shouldAnnounceRingHidden(old: "#000000", new: "#c9a66b", picking: true), "出たまま")
        XCTAssertFalse(ThemeColor.shouldAnnounceRingHidden(old: "", new: "#c9a66b", picking: false), "読み込み")
    }

    /// 一言の文（Web の `RING_HIDDEN_NOTICE` と同じ）。「・」で区切らない
    func testRingHiddenNoticeWording() {
        XCTAssertEqual(ThemeColor.ringHiddenNotice(language: "ja"), "この色は顔の周りの輪には出ません。このままでも保存できます")
        XCTAssertEqual(ThemeColor.ringHiddenNotice(language: "en"), "This color won't show as a ring around your photo. You can still save it.")
        XCTAssertFalse(ThemeColor.ringHiddenNotice(language: "ja").contains("・"))
    }

    /// 細い輪（2pt・ストーリーの輪の線と同じ太さ）
    func testRingIsThin() {
        XCTAssertEqual(ProfileColorRing.width, 2)
        XCTAssertEqual(ProfileColorRing.width, StoryRingMetrics.stroke)
    }

    /// 見本の利用者でなければ、保存してある色をそのまま出す
    func testShownColorUsesTheProfileForOtherPeople() {
        XCTAssertEqual(ProfileColorRing.shownColor("#34d399", userId: "someone-else-\(UUID().uuidString)"), "#34d399")
        XCTAssertNil(ProfileColorRing.shownColor(nil, userId: nil))
    }

    /// 🔴 **検索の人の顔にも色の輪を付ける**（札 #772・2026-12-06。Web のユーザー検索の行と同じ）。
    /// 検索の結果の行・打ちかけの候補の行で、人の顔（`FaceImage(profile: user`）を描く所は全部、
    /// 同じ部品（`profileColorRing` と `ProfileColorRing.shownColor(user.themeColor`）を通す。画面は Linux で描けないので書いてあるもので見る
    func testSearchPeopleRowsShowTheColorRing() throws {
        let files = try AppSources.swiftFiles().filter { $0.path.hasPrefix("Features/Search/") }
        XCTAssertGreaterThan(files.count, 5, "検索のソースを読めていない")
        var faces = 0
        var bad: [String] = []
        for file in files {
            let lines = file.text.components(separatedBy: "\n")
            for (index, line) in lines.enumerated() where line.contains("FaceImage(profile: user") {
                faces += 1
                let following = lines[index..<min(lines.count, index + 6)].joined(separator: "\n")
                if !following.contains(".profileColorRing(ProfileColorRing.shownColor(user.themeColor") {
                    bad.append("\(file.path):\(index + 1)")
                }
            }
        }
        XCTAssertGreaterThanOrEqual(faces, 2, "検索の人の顔（結果と候補）が見つからない（探し方が古い）")
        XCTAssertEqual(bad, [], "検索の人の顔に、プロフィールの色の輪が無い")
    }
}
