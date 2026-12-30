import SwiftUI
import XCTest
@testable import JourneyPhoto

/// デザイン v2 の第5段（マイページ・人のページ・プロフィールの編集・フォローの一覧・お気に入り・
/// 行きたい場所・アルバム・招待・バッジの棚・名前の横）の見た目の決まりを見張る（2026-10-14）。
///
/// 画面は Linux の模型では描けないので、**値**と**書いてあること**を見る。直しを戻すと落ちる。
/// owner の好み（CLAUDE.md）が板より優先する所は、その旨をメッセージに書いてある。
final class ProfileV2DesignTests: XCTestCase {

    // MARK: - 物差し

    /// 写真の格子（板 v2 MyPage・UserProfile の `.g3`: 3 列・すき間 2・縦長 4:5）と画面の端 16
    func testProfileGridAndGutter() {
        XCTAssertEqual(ProfileV2.gridColumns, 3)
        XCTAssertEqual(ProfileV2.gridSpacing, 2, "v1 の 4 に戻っている")
        XCTAssertEqual(ProfileV2.gridAspect, 0.8, accuracy: 0.0001, "板 v2 は縦長 4:5")
        XCTAssertEqual(ProfileV2.gutter, JPSpace.gutter)
        XCTAssertEqual(ProfileV2.gutter, 16, "v1 の 20 に戻っている")
        XCTAssertEqual(ProfileTabStyle.gap, 24, "区分の札の間は 24（#418 案A。v2 の 22 に戻っている）")
    }

    /// カバーとアイコン（帯 200＝2026-12-23 owner「縦の適用範囲が少なく感じた」。前は 150（2026-12-02）・240・板 v2 は 196。
    /// アイコン 88 を 44 重ねる・黒 4 の縁。カバーの無い人は 72）
    func testCoverMetrics() {
        XCTAssertEqual(ProfileCover.height, 200, "owner の決定（2026-12-23）は 200")
        XCTAssertEqual(ProfileCover.avatarSize, 88)
        XCTAssertEqual(ProfileCover.avatarOverlap, 44)
        XCTAssertEqual(ProfileCover.compactAvatarSize, 72)
        XCTAssertEqual(ProfileCover.cutoutWidth, 4)
    }

    /// カバーの下端は**多段で溶かす**（2026-10-28 owner が案A を選び、値を直した・`ProfileCoverFade`）。
    /// 初めは 40% の透明から下端の黒まで1本の直線で「バッサリ黒」。案A の1回目は 40% から濃くして
    /// 帯の 6 割から下がほぼ黒になり、owner「元の写真のほとんど映ってないかも」。
    /// 2026-12-02（札 #794・帯を 150 に）: 溶かし始めを 80% に下げた（マイページ案 A の模型の下 30pt）。段の濃さはそのまま
    func testCoverBottomFadesInSteps() throws {
        let stops = ProfileCoverFade.stops
        XCTAssertEqual(stops.map(\.opacity), [0.25, 0, 0, 0.03, 0.10, 0.22, 0.42, 0.70, 1.0],
                       "段（80% から 0, .03, .10, .22, .42, .70, 1.0）でない")
        let locations = stops.map(\.location)
        let want: [CGFloat] = [0, 0.4, 0.8] + (1...6).map { 0.8 + 0.2 * CGFloat($0) / 6 }
        XCTAssertEqual(locations.count, want.count)
        for (got, expected) in zip(locations, want) {
            XCTAssertEqual(got, expected, accuracy: 0.0001, "段の位置がずれている（80% から下端まで等間隔）")
        }
        XCTAssertEqual(stops.last?.location, 1)
        XCTAssertEqual(stops.last?.opacity, 1, "下端でちょうど黒（地の黒と継ぎ目が出ない）")
        // 帯の上 8 割は写真がそのまま見える（上端の歯車の地は 40% で消え、80% まで透明）
        XCTAssertEqual(ProfileCoverFade.fadeStart, 0.8, accuracy: 0.0001, "透明の所が上がっている（細い帯の写真が隠れる）")
        // 入りは緩い（継ぎ目の上端に線を出さない）: 最初の段の濃さの上がり方は 1pt あたり 1% 未満
        let fade = Array(stops.dropFirst(2))
        let first = (fade[1].opacity - fade[0].opacity) / Double((fade[1].location - fade[0].location) * ProfileCover.height)
        XCTAssertLessThan(first, 0.01, "入りが急")

    }

    /// 押せるもの 44（見た目が小さくても当たりは 44）
    func testTapTargetsReach44() {
        XCTAssertEqual(ProfileV2.headerButtonHeight + 2 * ProfileV2.tapSlack(visible: ProfileV2.headerButtonHeight),
                       WebTheme.minTapTarget)
        XCTAssertEqual(ProfileV2.followButtonHeight, 50, "人のページの「フォローする」は幅いっぱいの主ボタン（板 UserProfile）")
        XCTAssertEqual(JPHeight.inlineButton + 2 * ProfileV2.tapSlack(visible: JPHeight.inlineButton),
                       WebTheme.minTapTarget)
        XCTAssertEqual(ProfileV2.tapSlack(visible: 60), 0, "大きいものは広げない")
        XCTAssertGreaterThanOrEqual(HighlightsRow.ringSide, WebTheme.minTapTarget)
        XCTAssertEqual(HighlightsRow.ringSide, 64)
        XCTAssertEqual(FollowListView.followButtonMinWidth, 96)
    }

    // MARK: - 選んでいるタブは真鍮（owner の好み）

    func testProfileTabsSelectBrass() throws {
        XCTAssertEqual(ProfileTab.posts.tabIdentifier, "profile.tab.posts", "画面写真の目印が変わった")

        XCTAssertEqual(FollowListView.Kind.order, [.followers, .following], "札の並びが板（フォロワー → フォロー中）と違う")
    }

    /// 「行きたい場所」のタブ名はマイページのタブ名（owner の決め）。4 つ目は 2026-10-16 に「お気に入り」→「保存」
    /// （メニューの「保存した写真」と呼び名をそろえた・板 v2 の「保存」。プロフィールの編集の「保存」と同じ字になる点は承知の上）
    func testMyPageTabNames() {
        XCTAssertEqual(ProfileTab.tabs(isMe: true).map(\.label), ["投稿", "旅の記録", "行きたい場所", "保存"])
        XCTAssertEqual(ProfileTab.tabs(isMe: false).map(\.label), ["投稿", "マップ"])
    }

    // MARK: - マイページ・人のページ

    /// 顔の右の狭い列でも、数と名前を1行に保つ（2 行に折れて「1234 / 5」にしない）。マイページと人のページで同じ列
    func testMyPageStatStaysOnOneLine() throws {
        XCTAssertGreaterThan(MyPageHeaderLayout.statMinimumScale, 0.5, "縮めすぎ")
        XCTAssertLessThan(MyPageHeaderLayout.statMinimumScale, 1, "縮めない値")
    }

    /// マイページの「編集」は枠も字も真鍮（2026-12-30 owner）。ほかの線のボタンは白のまま
    @MainActor func testMyPageEditButtonIsBrass() async {
        // 色の比較は Mac だけで効く（Linux の模型の Color は全部同じ値）
        XCTAssertEqual(ProfileOutlinePill.tone, .accentLine)
        XCTAssertEqual(ProfileOutlinePill.tone.border, WebTheme.accent)
        XCTAssertEqual(ProfileOutlinePill.tone.text, WebTheme.accent)
        XCTAssertEqual(ProfileOutlinePill.tone.fill, Color.clear)
        XCTAssertEqual(JPOutlineTone.plain.border, WebTheme.line)
        XCTAssertEqual(JPOutlineTone.plain.text, WebTheme.foreground)
    }

    /// 顔の段の寸法（板: 顔と数の間 16・列の間 8・名前と編集の間 12）。カバーが無い人は
    /// 顔の段が右上の設定の丸と同じ高さなので、数の右に丸の幅（44）を空ける
    func testMyPageHeaderLayoutMetrics() {
        XCTAssertEqual(MyPageHeaderLayout.avatarStatsGap, 16)
        XCTAssertEqual(MyPageHeaderLayout.statColumnGap, 8)
        XCTAssertEqual(MyPageHeaderLayout.nameEditGap, 12)
        XCTAssertEqual(MyPageHeaderLayout.statsTrailingReserve(coverBand: true), 0)
        XCTAssertEqual(MyPageHeaderLayout.statsTrailingReserve(coverBand: false), WebTheme.minTapTarget)
    }

    /// 数は、標準の字までは顔の右、それより大きい字では顔の下の段（カバーの写真に掛けない）
    func testStatsMoveBelowFaceForLargerText() {
        for size in [DynamicTypeSize.xSmall, .medium, .large] {
            XCTAssertFalse(MyPageHeaderLayout.statsBelowFace(size), "\(size)")
        }
        for size in [DynamicTypeSize.xLarge, .xxxLarge, .accessibility1, .accessibility5] {
            XCTAssertTrue(MyPageHeaderLayout.statsBelowFace(size), "\(size)")
        }
    }

    // MARK: - プロフィールの編集

    func testProfileEditIsTwoColumnTable() throws {
        XCTAssertEqual(ProfileEditView.labelColumn, 104)
        // 見本の帯と顔は人のページと同じ寸法（2026-12-15・前は板 v2 ProfileEdit の 84 で、人のページの 88 と割れていた）
        XCTAssertEqual(ProfileEditPreview.coverHeight, ProfileCover.height)
        XCTAssertEqual(ProfileEditPreview.avatarSide, ProfileCover.avatarSize)
        XCTAssertEqual(ProfileEditPreview.avatarOverlap, ProfileCover.avatarOverlap)
    }

    /// ページに出す曲は鳴らせる曲だけ、5曲まで（マイページ・人のページ・編集の見本で同じ）
    func testPlayableSongsMatchPage() {
        let ok = Photo.Song(title: "A", artist: "x", artwork: nil, previewUrl: "https://example.com/a.m4a", trackUrl: nil, startSec: nil)
        let silent = Photo.Song(title: "B", artist: "x", artwork: nil, previewUrl: "", trackUrl: nil, startSec: nil)
        let untitled = Photo.Song(title: "", artist: "x", artwork: nil, previewUrl: "https://example.com/c.m4a", trackUrl: nil, startSec: nil)
        XCTAssertEqual(ProfileSongs.playable([silent, ok, untitled]).map(\.title), ["A"])
        XCTAssertEqual(ProfileSongs.playable(Array(repeating: ok, count: 7)).count, ProfileSongs.max)
    }

    /// 自己紹介の欄は空でも5行分を開ける（owner 2026-10-12: 枠が小さい・#227）
    func testBioFieldIsTall() throws {
        XCTAssertEqual(ProfileEditView.bioLines.lowerBound, 5, "自己紹介の欄が小さい（2行に戻っている）")
        XCTAssertEqual(ProfileEditView.bioLines.upperBound, 12)
    }

    // MARK: - バッジの棚

    func testShelfMedals() throws {
        XCTAssertEqual(BadgeShelfRules.medalSide, 96)
    }

    /// 格子の右上の印: 非公開は鍵（字の札は置かない・2026-12-28 owner「写真に字を重ねない」）
    func testGridMarks() {
        XCTAssertEqual(MyPageGridCell.marks(isPrivate: false, pinned: false, multiple: false), [])
        XCTAssertEqual(MyPageGridCell.marks(isPrivate: true, pinned: false, multiple: false), ["lock.fill"])
        XCTAssertEqual(MyPageGridCell.marks(isPrivate: true, pinned: true, multiple: true), ["lock.fill", "pin.fill", "square.on.square"])
    }
}
