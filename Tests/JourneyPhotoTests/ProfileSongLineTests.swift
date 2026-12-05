import XCTest
@testable import JourneyPhoto

/// マイページの曲の行（2026-12-02 札 #794・案 A で1行に。2026-12-05 に左の輪をジャケット 28 に戻した）。
/// 再生の印・歌手名・押せる範囲・ジャケットの寸法と読み方（ストーリーの曲の札と同じ）・進みの線を見張る
final class ProfileSongLineTests: XCTestCase {

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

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
        let view = try? source("Sources/JourneyPhoto/Features/Profile/ProfileBgmLine.swift")
        XCTAssertTrue(view?.contains("ProfileSongLine.playSymbol(isPlaying: playing)") == true,
                      "再生の丸が再生の状態を見ていない")
    }

    /// 曲名の右は歌手名だけ。試聴の文字は表示しない
    func testArtistLineAndPreviewMark() {
        XCTAssertEqual(ProfileSongLine.artist(song(artwork: nil)), "米津玄師")
        XCTAssertNil(ProfileSongLine.artist(song(artist: nil, artwork: nil)))
        XCTAssertNil(ProfileSongLine.artist(song(artist: "  ", artwork: nil)))
        let view = try? source("Sources/JourneyPhoto/Features/Profile/ProfileBgmLine.swift")
        XCTAssertFalse(view?.contains("ProfileSongLine.previewLabel") == true, "試聴ラベルを表示しない")
        XCTAssertTrue(view?.contains("ProfileSongLine.brass") == true, "再生ボタンに真鍮色を使う")
        XCTAssertTrue(view?.contains("static let brass = WebTheme.accent") == true, "既存デザインシステムの真鍮アクセントを使う")
    }

    /// 🔴 2026-12-02（札 #794・案 A）: 1行（見た目 28）で、押せる範囲は 44。
    /// 2026-12-05（owner「CD ジャケットみたいなの消えてる」）: 左はジャケット 28×28（行の高さのまま）。角は曲を選ぶ画面の
    /// 48・角 8 と同じ割合。上の印はガラスの丸 16 と ▶ 8。進みの線は下地 1・進み 2・真鍮 28%
    func testOneLineRowSizes() {
        XCTAssertEqual(ProfileBgmLine.rowHeight, 28)
        XCTAssertEqual(ProfileBgmLine.rowHeight + ProfileBgmLine.tapSlack * 2, WebTheme.minTapTarget, accuracy: 0.001,
                       "押せる高さが 44pt にならない")
        XCTAssertEqual(ProfileBgmLine.artworkSide, 28, "ジャケットが 28 でない")
        XCTAssertEqual(ProfileBgmLine.artworkSide, ProfileBgmLine.rowHeight, "ジャケットで行が高くなる")
        XCTAssertEqual(SongPickerView.artworkSize, 48)
        XCTAssertEqual(SongPickerView.artworkRadius, 8)
        XCTAssertEqual(ProfileBgmLine.artworkRadius / ProfileBgmLine.artworkSide,
                       SongPickerView.artworkRadius / SongPickerView.artworkSize, accuracy: 0.0001,
                       "ジャケットの角が曲を選ぶ画面と違う割合")
        XCTAssertEqual(ProfileBgmLine.artworkRadius, 28.0 / 6, accuracy: 0.001)
        XCTAssertEqual(ProfileBgmLine.badgeSide, 16)
        XCTAssertLessThan(ProfileBgmLine.badgeSide, ProfileBgmLine.artworkSide, "▶ の丸がジャケットを覆う")
        XCTAssertEqual(ProfileBgmLine.playIconSize, 8)
        XCTAssertEqual(ProfileBgmLine.ringLineWidth, 1)
        XCTAssertEqual(ProfileBgmLine.progressLineWidth, 2)
        XCTAssertEqual(ProfileBgmLine.ringTrackOpacity, 0.28, accuracy: 0.0001)
        // 進みの線はジャケットの外 3pt まで出る。曲名との間（8）はそれより広い（線が字に掛からない）
        XCTAssertGreaterThan(ProfileBgmLine.artworkSpacing, ProfileBgmLine.progressGap + ProfileBgmLine.progressLineWidth)
        // 上下に 3pt はみ出しても、押せる範囲の広げ幅（8）の内に収まる
        XCTAssertLessThan(ProfileBgmLine.progressGap + ProfileBgmLine.progressLineWidth, ProfileBgmLine.tapSlack)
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
    /// 読めない・読んでいる間も同じ 28 の枠（♪ の四角）を先に置き、読み終えても形が飛ばない
    func testJacketReusesTheSongArtworkLoader() throws {
        let view = try source("Sources/JourneyPhoto/Features/Profile/ProfileBgmLine.swift")
        XCTAssertTrue(view.contains("SongArtwork.load(song)"), "ジャケットを SongArtwork で読んでいない")
        XCTAssertTrue(view.contains("SongArtwork.cached(song)"), "控えにある絵をすぐ出していない")
        XCTAssertTrue(view.contains("SongStickerPainter.Art(song: song, loaded: loadedArtwork).artwork"),
                      "読んだ絵の URL と曲の URL を照らしていない（前の曲の絵が出る）")
        XCTAssertFalse(view.contains("RemoteImage("), "ジャケットの読み方を別に作っている")
        XCTAssertFalse(view.contains("URLSession"), "ジャケットの通信を別に作っている")
        XCTAssertTrue(view.contains("SongStickerPainter.fallbackNote"), "読めないときの ♪ の四角が曲の札と違う")
        XCTAssertTrue(view.contains(".frame(width: Self.artworkSide, height: Self.artworkSide)"))
        // ジャケットの上の印は白（写真の上に真鍮を置かない）
        XCTAssertTrue(view.contains(".foregroundStyle(.white)"))
        XCTAssertEqual(SongStickerPainter.fallbackNote, "♪")
        XCTAssertEqual(SongStickerPainter.fallbackNoteScale, 0.5, accuracy: 0.0001)
        XCTAssertEqual(SongStickerPainter.fallbackNoteOpacity, 0.55, accuracy: 0.0001)
    }

    /// 🔴 見本の表示（App Store の画面写真）の間は、ジャケットを外へ読みに行かない（♪ の四角）
    /// （通信の手前の見張り。読めない URL でも nil になるので、見張りが通信より先にあることを読む）
    func testArtworkIsNotLoadedInStoreDemo() throws {
        let file = try source("Sources/JourneyPhoto/Features/Stories/SongStickerView.swift")
        let start = try XCTUnwrap(file.range(of: "static func load(_ song: Photo.Song?) async -> UIImage? {"))
        let body = String(file[start.upperBound...])
        let guardAt = try XCTUnwrap(body.range(of: "StoreDemo.allowsImage(url)"), "見本の間もジャケットを読みに行く")
        let fetchAt = try XCTUnwrap(body.range(of: "URLSession.shared.data(for: request)"))
        XCTAssertLessThan(guardAt.lowerBound, fetchAt.lowerBound, "見本の見張りより先に通信している")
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

    /// 🔴 進みの見張りはこの行の中だけ。再生器は進みを publish しない（マイページ全体を描き直さない）。
    /// 「動きを減らす」がオンなら 1 秒ごとに飛び飛び
    func testProgressIsReadOnlyInsideTheRow() throws {
        let view = try source("Sources/JourneyPhoto/Features/Profile/ProfileBgmLine.swift")
        XCTAssertTrue(view.contains("TimelineView(.animation(minimumInterval: reduceMotion ? Self.reducedProgressInterval"),
                      "進みを行の中の TimelineView で読んでいない・動きを減らすを見ていない")
        XCTAssertTrue(view.contains("player.previewProgress(for: song.previewURL)"))
        XCTAssertGreaterThan(ProfileBgmLine.reducedProgressInterval, ProfileBgmLine.progressInterval)
        let player = try source("Sources/JourneyPhoto/Features/Common/MusicPreviewPlayer.swift")
        let published = player.components(separatedBy: "\n").filter { $0.contains("@Published") }
        XCTAssertFalse(published.contains { $0.lowercased().contains("progress") || $0.contains("currentTime") },
                       "進みを publish している（見ている画面が毎回描き直される）")
        let page = try source("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        XCTAssertFalse(page.contains("previewProgress"), "マイページ全体が進みを見ている")
    }

    /// 国の並びは長いとき今までどおり1行で末尾を省く（区切りを変えても崩さない）
    func testCountriesLineStillTruncatesOnOneLine() throws {
        let view = try source("Sources/JourneyPhoto/Features/Profile/TravelRecordView.swift")
        let start = try XCTUnwrap(view.range(of: "Text(TravelRoute.countriesLine(countries))"))
        let tail = String(view[start.upperBound...].prefix(400))
        XCTAssertTrue(tail.contains(".lineLimit(1)"))
        XCTAssertTrue(tail.contains(".truncationMode(.tail)"))
    }
}
