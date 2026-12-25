import XCTest
@testable import JourneyPhoto

/// マイページの曲の行（2026-12-02 札 #794・案 A で1行に。2026-12-05 に左の輪をジャケットに戻した。
/// 2026-12-10 に行とジャケットを 44、曲名と歌手名を2段にした）。
/// 再生の印・歌手名・押せる範囲・ジャケットの寸法と読み方（ストーリーの曲の札と同じ）・進みの線を見張る
final class ProfileSongLineTests: XCTestCase {

    private func song(artist: String? = "米津玄師", artwork: String?) -> Photo.Song {
        Photo.Song(title: "LADY", artist: artist, artwork: artwork,
                   previewUrl: "https://audio-ssl.itunes.apple.com/a.m4a", trackUrl: nil)
    }

    /// ジャケットはサーバーが曲と一緒に返す `artwork`（iTunes の 300x300）をそのまま使う
    func testArtworkComesFromTheSong() {
        let url = "https://is1-ssl.mzstatic.com/image/thumb/Music126/v4/x/4547366614275.jpg/300x300bb.jpg"
        XCTAssertEqual(SongSticker.artworkURL(song(artwork: url))?.absoluteString, url)
    }

    /// 🔴 ジャケットが無い・空・壊れた・http のときは nil（ストーリーの曲のステッカーが読みに行かない）
    func testMissingArtworkIsNil() {
        for value in [nil, "", "   ", "not a url", "http://is1-ssl.mzstatic.com/a.jpg", "https://"] as [String?] {
            XCTAssertNil(SongSticker.artworkURL(song(artwork: value)), "\(value ?? "nil") でジャケットを読みに行く")
        }
    }

    /// 🔴 再生中は一時停止の印、止まっている間は再生の印
    func testPlaySymbolFollowsPlaybackState() {
        XCTAssertEqual(ProfileSongLine.playSymbol(isPlaying: false), "play.fill")
        XCTAssertEqual(ProfileSongLine.playSymbol(isPlaying: true), "pause.fill")
    }

    /// 曲名の右は歌手名だけ。試聴の文字は表示しない
    func testArtistLineAndPreviewMark() {
        XCTAssertEqual(ProfileSongLine.artist(song(artwork: nil)), "米津玄師")
        XCTAssertNil(ProfileSongLine.artist(song(artist: nil, artwork: nil)))
        XCTAssertNil(ProfileSongLine.artist(song(artist: "  ", artwork: nil)))
    }

    /// 🔴 2026-12-10（owner「曲の枠は少し小さすぎる」）: 行は 44（押せる高さと同じ）、左はジャケット 44×44。
    /// 角は曲を選ぶ画面の 48・角 8 と同じ割合。上の印はガラスの丸 22 と ▶ 10（ジャケットに比例）。
    /// 進みの線は下地 1・進み 2・真鍮 28%
    func testRowSizes() {
        XCTAssertEqual(ProfileBgmLine.rowHeight, WebTheme.minTapTarget, "行が押せる高さ 44pt でない")
        XCTAssertEqual(ProfileBgmLine.artworkSide, 44, "ジャケットが 44 でない")
        XCTAssertEqual(ProfileBgmLine.artworkSide, ProfileBgmLine.rowHeight, "ジャケットで行が高くなる")
        XCTAssertEqual(SongPickerView.artworkSize, 48)
        XCTAssertEqual(SongPickerView.artworkRadius, 8)
        XCTAssertEqual(ProfileBgmLine.artworkRadius / ProfileBgmLine.artworkSide,
                       SongPickerView.artworkRadius / SongPickerView.artworkSize, accuracy: 0.0001,
                       "ジャケットの角が曲を選ぶ画面と違う割合")
        XCTAssertEqual(ProfileBgmLine.artworkRadius, 44.0 / 6, accuracy: 0.001)
        XCTAssertEqual(ProfileBgmLine.badgeSide, 22)
        XCTAssertEqual(ProfileBgmLine.playIconSize, 10)
        // 印はジャケットの半分の大きさ（大きさを変えても割合が割れない）
        XCTAssertEqual(ProfileBgmLine.badgeSide / ProfileBgmLine.artworkSide, 0.5, accuracy: 0.0001, "▶ の丸の割合が違う")
        XCTAssertLessThan(ProfileBgmLine.playIconSize, ProfileBgmLine.badgeSide, "▶ が丸からはみ出す")
        XCTAssertEqual(ProfileBgmLine.ringLineWidth, 1)
        XCTAssertEqual(ProfileBgmLine.progressLineWidth, 2)
        XCTAssertEqual(ProfileBgmLine.ringTrackOpacity, 0.28, accuracy: 0.0001)
        // 曲名と歌手名は2段。段の間は板の曲の札の gap 2
        XCTAssertEqual(ProfileBgmLine.textSpacing, 2)
        // 🔴 進みの線は 44 の枠に収まる（2026-12-24 owner「再生機はみ出してる」）。止まっている間のジャケットは 44 のまま
        XCTAssertEqual(ProfileBgmLine.shownArtworkSide(playing: false), ProfileBgmLine.artworkSide)
        let playing = ProfileBgmLine.shownArtworkSide(playing: true)
        XCTAssertEqual(playing + (ProfileBgmLine.progressGap + ProfileBgmLine.progressLineWidth) * 2,
                       ProfileBgmLine.artworkSide, accuracy: 0.001, "進みの線が枠からはみ出す")
        XCTAssertEqual(ProfileBgmLine.shownArtworkRadius(playing: true) / playing,
                       ProfileBgmLine.artworkRadius / ProfileBgmLine.artworkSide, accuracy: 0.0001, "縮めると角の割合が変わる")
        XCTAssertEqual(ProfileSongLine.brass, WebTheme.accent, "進みの線は真鍮")
    }

    // 線の形は本物の SwiftUI の `Path` で確かめる（Linux の模型の `Path` は点を持たない）
    #if !os(Linux)
    /// 🔴 ジャケットの縁を回る進みの線は、12 時（上の辺の真ん中）から始まり、時計回りに進む
    /// （4分の1で右の辺の真ん中・半分で下の辺の真ん中・4分の3で左の辺の真ん中）
    func testJacketEdgeStartsAtTwelveAndGoesClockwise() throws {
        let rect = CGRect(x: 0, y: 0, width: 32, height: 32)
        let path = JacketEdge(cornerRadius: 6.6).path(in: rect)
        let start = path.trimmedPath(from: 0, to: 0.0001).boundingRect
        XCTAssertEqual(start.midX, rect.midX, accuracy: 0.5, "12 時から始まらない")
        XCTAssertEqual(start.minY, rect.minY, accuracy: 0.5, "12 時から始まらない")
        let quarter = try XCTUnwrap(path.trimmedPath(from: 0, to: 0.25).currentPoint)
        XCTAssertEqual(quarter.x, rect.maxX, accuracy: 0.5, "時計回りでない（4分の1が右の辺に来ない）")
        XCTAssertEqual(quarter.y, rect.midY, accuracy: 0.5)
        let half = try XCTUnwrap(path.trimmedPath(from: 0, to: 0.5).currentPoint)
        XCTAssertEqual(half.x, rect.midX, accuracy: 0.5)
        XCTAssertEqual(half.y, rect.maxY, accuracy: 0.5, "半分で下の辺の真ん中に来ない")
        let threeQuarters = try XCTUnwrap(path.trimmedPath(from: 0, to: 0.75).currentPoint)
        XCTAssertEqual(threeQuarters.x, rect.minX, accuracy: 0.5, "4分の3が左の辺に来ない")
        // 角は丸い（四角の角の点を通らない）
        XCTAssertFalse(path.contains(CGPoint(x: 0.3, y: 0.3)), "角が丸くない")
    }
    #endif

    /// 🔴 ジャケットはストーリーの曲の札と同じ読み方（`SongArtwork`）と同じ ♪ の四角。写しを作らない。
    /// 読めない・読んでいる間もジャケットと同じ大きさの枠（♪ の四角）を先に置き、読み終えても形が飛ばない
    func testJacketReusesTheSongArtworkLoader() throws {
        XCTAssertEqual(SongStickerPainter.fallbackNote, "♪")
        XCTAssertEqual(SongStickerPainter.fallbackNoteScale, 0.5, accuracy: 0.0001)
        XCTAssertEqual(SongStickerPainter.fallbackNoteOpacity, 0.55, accuracy: 0.0001)
    }

    /// 🔴 進みは 0〜1 に収まり、止まっていると 0。長さが読めないときは 30 秒で割る
    @MainActor  // 全体の再生器（メインアクタ）を試す（2026-11-25 Swift 6）
    func testPreviewProgressIsClamped() async {
        XCTAssertEqual(MusicPreviewPlayer.previewProgress(current: 0, duration: 30), 0)
        XCTAssertEqual(MusicPreviewPlayer.previewProgress(current: 15, duration: 30), 0.5, accuracy: 0.0001)
        XCTAssertEqual(MusicPreviewPlayer.previewProgress(current: 18, duration: nil), 0.6, accuracy: 0.0001)
        XCTAssertEqual(MusicPreviewPlayer.previewProgress(current: 18, duration: .nan), 0.6, accuracy: 0.0001)
        XCTAssertEqual(MusicPreviewPlayer.previewProgress(current: 18, duration: .infinity), 0.6, accuracy: 0.0001)
        XCTAssertEqual(MusicPreviewPlayer.previewProgress(current: 18, duration: 0), 0.6, accuracy: 0.0001)
        XCTAssertEqual(MusicPreviewPlayer.previewProgress(current: 45, duration: 30), 1)
        XCTAssertEqual(MusicPreviewPlayer.previewProgress(current: -3, duration: 30), 0)
        XCTAssertEqual(MusicPreviewPlayer.previewProgress(current: .nan, duration: 30), 0)
        for current in stride(from: -10.0, through: 60, by: 0.7) {
            let value = MusicPreviewPlayer.previewProgress(current: current, duration: 29.98)
            XCTAssertTrue((0...1).contains(value), "\(current) 秒で \(value)")
        }
        // 鳴っていない曲の進みは 0（止めると 0）
        let player = MusicPreviewPlayer.shared
        player.stop()
        XCTAssertEqual(player.previewProgress(for: URL(string: "https://audio-ssl.itunes.apple.com/a.m4a")), 0)
        XCTAssertEqual(player.previewProgress(for: nil), 0)
    }
}
