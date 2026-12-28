import XCTest
@testable import JourneyPhoto

/// デザイン v2 の第2段（ホーム・探す・タグの写真・お知らせ・メニュー・2026-10-14）の見た目の決まり。
///
/// 画面は Linux では描けないので、**値は数で**見張る。
/// 2026-12-17 判断（札 #961・#816）: 部品の作り（色・並び・呼び出しの順）を元のファイルの文字で照らす試験は、実装を直すたびに壊れるので消した。見た目は UI テストと画面写真が見る。
///
/// 見張るのは4つ: 使う部品（土台の部品を通っているか・写しを作っていないか）・字の段・
/// 真鍮の置き場所（黒地の上だけ）・写真の上は白。加えて、UI テストが探す道しるべ（識別子）を落とさない
final class V2HomeSearchNotificationsTests: XCTestCase {

    // MARK: - 数（物差し）

    /// チップは見た目 34・当たり 44（板の chip）。行・札・写真の寸法も板の値
    func testMeasuresFollowTheBoards() {
        XCTAssertEqual(PillChip.height, 34)
        XCTAssertEqual(PillChip.height + PillChip.tapSlack * 2, WebTheme.minTapTarget,
                       "チップの当たりが 44 にならない")
        XCTAssertEqual(NotificationsView.rowHeight, 68)
        XCTAssertEqual(NotificationsView.followBackSlack * 2 + JPHeight.inlineButton, WebTheme.minTapTarget,
                       "フォローバックの当たりが 44 にならない")
        XCTAssertEqual(SiteMenuRow.height, 72)
        XCTAssertEqual(SiteMenuRow.iconTile, 40)
        XCTAssertEqual(HomeTopCardView.cardHeight, 116)
        XCTAssertEqual(HomeTopCardView.photoWidth, 112)
        XCTAssertEqual(HomeMosaic.edge, 8, "ホームの写真は端 8 まで広げる（板 Main）")
        XCTAssertEqual(HomeMosaic.corner, JPRadius.m)
        XCTAssertEqual(SearchView.colorCircleSize, 62)
        // 余白は 4 の倍数（土台の決まり）
        for value in [ProfileTabStyle.gap, HomeMosaic.edge, PillChip.height + PillChip.tapSlack * 2] {
            XCTAssertEqual(value.truncatingRemainder(dividingBy: 4), 0, "\(value) が 4 の倍数でない")
        }
    }

    /// タグの写真の眉は、何で集めた一覧かを言う
    func testCollectionEyebrowNamesTheKind() {
        // 2026-12-02: 日本語の表示は Web と同じ日本語（タグ・撮影地・カテゴリ・カメラ）。英語の表示は英字
        XCTAssertEqual(CollectionScreen.eyebrow(for: .tag("夕焼け"))?.text, L("タグ", "TAG"))
        XCTAssertEqual(CollectionScreen.eyebrow(for: .location("金沢"))?.text, L("撮影地", "PLACE"))
        XCTAssertEqual(CollectionScreen.eyebrow(for: .category("landscape"))?.text, L("カテゴリ", "CATEGORY"))
        XCTAssertEqual(CollectionScreen.eyebrow(for: .camera("X100V"))?.text, L("カメラ", "CAMERA"))
        XCTAssertNil(CollectionScreen.eyebrow(for: nil), "種類の無い入口は呼ぶ側が渡す")
        XCTAssertFalse(CollectionScreen.eyebrow(for: .tag("x"))?.spoken.isEmpty ?? true, "眉の読み上げが空")
    }

    // MARK: - 共通の部品

    /// チップ: 選ぶと真鍮の字と縁＋チェック（2026-12-29・板 CommonButtonsChips）。字は暗い地の上で本文の濃さを満たす
    @MainActor
    func testPillChipIsTheV2Chip() throws {
        XCTAssertTrue(PillChip.showsCheckmark(selected: true, removable: false, marksPlace: false), "選んだ札にチェックが無い（色だけで伝えている）")
        XCTAssertFalse(PillChip.showsCheckmark(selected: false, removable: false, marksPlace: false))
        XCTAssertFalse(PillChip(title: "a", selected: true) {}.marksPlace, "ふつうの札がチェックを付けない形になっている")
        XCTAssertEqual(JPChosenLook.fill, WebTheme.accentSoft, "地図の上でも読める、透けない暗い地でない")
        XCTAssertGreaterThanOrEqual(BrandPalette.contrast(BrandPalette.accent, BrandPalette.accentSoft), 4.5)
    }

    // MARK: - メニュー

    /// 管理者の入口は設定の「管理画面」だけ（2026-12-16 ひゃんさん「入口はマイページの設定に管理画面というのを追加して」）。
    /// メニュー（≡）には管理者の行を置かない。管理画面の行は、押すと何が起きるかを名前で言う（2026-11-15 判断）
    func testAdminEntryLivesInSettings() throws {
        XCTAssertEqual(AdminText.title, "管理画面")
        XCTAssertEqual(AdminText.review, "写真の確認")
        // 2026-12-21: Web の管理画面を消したので「Web の管理を開く」は無い。設定は「AI の回数と金額」
        XCTAssertEqual(AdminAiConfigText.title, "AI の回数と金額")
        XCTAssertEqual(AdminText.siteHero, "Web のトップの写真")
    }
}
