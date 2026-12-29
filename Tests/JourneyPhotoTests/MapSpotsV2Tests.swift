import XCTest
@testable import JourneyPhoto

/// v2 の第4段: 地図・撮影スポットの画面（Artifact「デザインシステム v2」の Map・MapPlace・MapList・
/// OfficialSpotMap・SpotDetail・SpotPinOptions・2026-10-14）。
///
/// 画面の部品は Linux では描けないので、**値は数で**見張る。部品の作り（色・並び）は UI テストと画面写真が見る。
/// owner の決まり（板より優先・CLAUDE.md）——真鍮は黒地の上だけ・地図の札（ガラス）の中は白・
/// ピンは 40 のまま——の値はここで見張る
///
/// 2026-12-17 判断（札 #961・#816）: 部品の作り（色・並び・呼び出しの順）を元のファイルの文字で照らす試験は、実装を直すたびに壊れるので消した。見た目は UI テストと画面写真が見る
final class MapSpotsV2Tests: XCTestCase {

    // MARK: - 読む口

    private let map = "Features/Map/PhotoMapView.swift"
    /// 「リストで見る」のシート（2026-12-11 に `PhotoMapView` から分けた）
    private let listSheet = "Features/Map/MapListSheet.swift"
    private let official = "Features/Spots/OfficialSpotView.swift"

    // MARK: - 地図の上の欄・チップ・切り替え（板 MapList）

    /// 検索欄は 44 の丸。2026-12-11（札 #875 の案4）: 地図の上に浮かせたのでガラス（黒 55%＋ぼかし＋白 10% の縁）。
    /// 字と印は白（真鍮はガラスの上に置かない）。種類で絞っている間は欄の中に白の「建築 ×」（高さ 30）
    func testSearchFieldFloatsOnGlass() throws {
        XCTAssertEqual(PhotoMapView.searchFieldHeight, 44)
        // 「建築 ×」の高さは字に合わせる（13pt の行 18 ＋ 6 × 2 ＝ 30・決め打ちにしない）
        XCTAssertEqual(PhotoMapView.chosenChipInset, 6)
    }

    /// チップは見た目 34・押せる 44（上下 5）・13pt。選んだ札は白 94% に墨＋チェック（色だけで伝えない）。
    /// 地図の上なので選んでいない札はガラス。押したら段を閉じる
    func testCategoryChipsAreV2() throws {
        XCTAssertEqual(PhotoMapView.chipHeight, 34)
        XCTAssertEqual(PhotoMapView.chipHeight + PhotoMapView.chipTapSlack * 2, WebTheme.minTapTarget)
    }

    // MARK: - ピン（板 Map・SpotPinOptions）

    /// みんなの写真のピンは 44 の白い札に 2 の余白で写真（角 12 / 10）・影なし。束も同じ枠を使う。
    /// 件数バッジは板の位置（真鍮の丸の角が top -6・right -8）に黒の縁 2 を足した所
    func testPhotoPinsHaveWhiteFrame() throws {
        XCTAssertEqual(PhotoMapView.photoPinSize, 44)
        XCTAssertEqual(PhotoMapView.photoPinRadius, 12)
        XCTAssertEqual(PhotoMapView.photoPinInset, 2)
        XCTAssertEqual(PhotoMapView.badgeOffset.x, 10)
        XCTAssertEqual(PhotoMapView.badgeOffset.y, -8)
    }

    /// 撮影スポットのピンは **40 のまま**（owner の決まり・板 v2 の 44 案は取らない）。
    /// 選んだときは 1.27 倍＋真鍮 16% の光の輪（外へ 10）・ばね 0.3 秒・触覚1回
    func testSpotMarkerKeepsFortyAndGrowsWhenSelected() throws {
        XCTAssertEqual(SpotMapMarker.photoSize, 40)
        XCTAssertEqual(SpotMapMarker.plainSize, 32)
        XCTAssertEqual(SpotMapMarker.selectedScale, 1.27)
        XCTAssertEqual(SpotMapMarker.haloWidth, 10)
        XCTAssertEqual(SpotMapMarker.haloOpacity, 0.16)
    }

    // MARK: - 地図の上の札（ピン・撮影スポット・地点）

    /// 地点の札の写真は正方形・すき間 2・外枠だけ角 12（板 MapPlace の格子）。全部の写真へ横に送れる
    func testPlacePhotosStripIsSquare() throws {
        XCTAssertEqual(PhotoMapView.photoStripSpacing, 2)
        XCTAssertEqual(PhotoMapView.placePhotoSize, 76)
    }

    // MARK: - 「リストで見る」の「観光スポット」「県ごと」（板 MapList）

    /// 県の見出しは明朝 20・高さ 56・下に線。いまいる県は真鍮の字と真鍮 50% の縁の札（黒地の上）。
    /// 見出しは観光スポットの一覧と同じ部品（`RegionFoldHeader`・2026-11-30）
    func testRegionHeaderIsV2() throws {
        XCTAssertEqual(RegionFoldHeader.height, 56)
    }

    /// 横に送る写真は切らない（高さをそろえ、幅は写真の形のまま）: 県ごと、探すの「おすすめ」、ホームの「ピックアップ」。
    /// 細長い写真も押せて、1枚で画面からはみ出さない
    func testPhotoStripsKeepTheirShape() {
        for height in [MapListSheet.regionPhotoHeight, PhotoStrip.searchHeight, PhotoStrip.homeHeight] {
            for aspect in [0.5625, 0.75, 1, 1.5, 1.77] {
                XCTAssertEqual(Double(PhotoStrip.width(aspect, height: height) / height), aspect, accuracy: 0.001, "高さ \(height)")
            }
            XCTAssertEqual(PhotoStrip.width(nil, height: height), height)
            XCTAssertGreaterThanOrEqual(PhotoStrip.width(0.2, height: height), WebTheme.minTapTarget)
            XCTAssertLessThanOrEqual(PhotoStrip.width(5, height: height), 358)
        }
    }

    // MARK: - 撮影スポットの頁（板 SpotDetail）

    /// 写真は切らずに全体を見せる主役（2026-12-27 owner 承認）。高さは写真の形どおりで、上限は 460。題は写真の下
    /// （高さの決まりは `SpotHeroTests`）
    func testSpotPageHeroShowsTheWholePhoto() throws {
        XCTAssertEqual(SpotScreen.heroMaxHeight, 460)
        XCTAssertEqual(SpotScreen.heroHeight(width: 390, ratio: 1.5), 260, accuracy: 0.01)
    }

    /// 行動の札は同じ幅の大きな札（高さ 64・角 14・印 18 と 13 の太字を縦に）。押した状態は白 94% に墨
    func testActionTilesAreV2() throws {
        XCTAssertEqual(SpotDetailParts.actionHeight, 64)
        XCTAssertEqual(SpotDetailParts.actionIconSize, 18)
    }

    /// 見どころは真鍮の等幅番号「01」と線の行。今の季節は札に「いま」（英語の表示は「NOW」）
    func testHighlightsAndSeasonAreV2() throws {
        XCTAssertEqual(OfficialSpotView.highlightNumber(0), "01")
        XCTAssertEqual(OfficialSpotView.highlightNumber(9), "10")
        XCTAssertTrue(OfficialSpotView.isCurrentSeason("autumn", current: "autumn"))
        XCTAssertFalse(OfficialSpotView.isCurrentSeason("winter", current: "autumn"))
    }

    /// 写真0枚は破線の札（明朝 18 の見出し・13 の text-2・投稿のボタン）。投稿のボタンは1つの口
    func testEmptyPhotosCardIsDashed() throws {
        // 2026-11-23（札 #710 の案7）: 破線は真鍮 60%・1.5（黒地の上の合図）
        XCTAssertEqual(OfficialSpotView.emptyDashOpacity, 0.6)
        XCTAssertEqual(OfficialSpotView.emptyDashWidth, 1.5)
    }
}
