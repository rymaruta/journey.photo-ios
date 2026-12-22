import XCTest
@testable import JourneyPhoto

/// マイページの曲のフル尺（YouTube・2026-12-16 owner「今のもできるし、フル尺もできる」）
final class YouTubeLinkTests: XCTestCase {

    /// YouTube のアプリの「共有」で写る形と、Safari のアドレスの形を読む
    func testParsesCommonLinks() {
        XCTAssertEqual(YouTubeLink.parse("https://youtu.be/dQw4w9WgXcQ?si=abc")?.id, "dQw4w9WgXcQ")
        XCTAssertEqual(YouTubeLink.parse("https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=x")?.id, "dQw4w9WgXcQ")
        XCTAssertEqual(YouTubeLink.parse("https://m.youtube.com/watch?v=dQw4w9WgXcQ")?.id, "dQw4w9WgXcQ")
        XCTAssertEqual(YouTubeLink.parse("https://music.youtube.com/watch?v=dQw4w9WgXcQ")?.id, "dQw4w9WgXcQ")
        XCTAssertEqual(YouTubeLink.parse("https://youtube.com/shorts/dQw4w9WgXcQ")?.id, "dQw4w9WgXcQ")
        XCTAssertEqual(YouTubeLink.parse("youtu.be/dQw4w9WgXcQ")?.id, "dQw4w9WgXcQ")
        // 共有の文にリンクが混ざっている
        XCTAssertEqual(YouTubeLink.parse("この曲いいよ\nhttps://youtu.be/dQw4w9WgXcQ")?.id, "dQw4w9WgXcQ")
    }

    /// 「開始位置」を付けて共有したリンクは、その位置を流し始めにする
    func testReadsStartTime() {
        XCTAssertEqual(YouTubeLink.parse("https://youtu.be/dQw4w9WgXcQ?t=95")?.start, 95)
        XCTAssertEqual(YouTubeLink.parse("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=1m35s")?.start, 95)
        XCTAssertEqual(YouTubeLink.parse("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=1h2m3s")?.start, 3723)
        XCTAssertNil(YouTubeLink.parse("https://youtu.be/dQw4w9WgXcQ")?.start)
        XCTAssertNil(YouTubeLink.parse("https://youtu.be/dQw4w9WgXcQ?t=abc")?.start)
    }

    /// YouTube 以外と、形の合わない ID は読まない（頁の中に埋める字なので、ここで止める）
    func testRejectsOtherLinksAndBadIDs() {
        XCTAssertNil(YouTubeLink.parse("https://example.com/watch?v=dQw4w9WgXcQ"))
        XCTAssertNil(YouTubeLink.parse("https://youtube.com.evil.example/watch?v=dQw4w9WgXcQ"))
        XCTAssertNil(YouTubeLink.parse("https://youtu.be/abc"))
        XCTAssertNil(YouTubeLink.parse("https://youtu.be/dQw4w9'+alert(1)+'"))
        XCTAssertNil(YouTubeLink.parse("ただの文"))
        XCTAssertNil(YouTubeLink.validID("dQw4w9WgXcQ<script>"))
        XCTAssertEqual(YouTubeLink.validID(" dQw4w9WgXcQ "), "dQw4w9WgXcQ")
        XCTAssertNil(YouTubeLink.playerHTML(id: "x';alert(1);'", start: nil))
    }

    /// 流し始めの丸め（サーバーの `safeYoutubeStart` と同じ: 1 未満は頭から・24 時間まで・小数は切り捨て）
    func testClampStart() {
        // Int に入らない秒数のリンクで落ちない（2026-12-22）
        XCTAssertEqual(YouTubeLink.clampStart(1e300), YouTubeLink.maxStart)
        XCTAssertEqual(YouTubeLink.parse("https://youtu.be/dQw4w9WgXcQ?t=99999999999999999999")?.start, YouTubeLink.maxStart)
        XCTAssertNil(YouTubeLink.clampStart(0))
        XCTAssertNil(YouTubeLink.clampStart(0.9))
        XCTAssertNil(YouTubeLink.clampStart(-3))
        XCTAssertNil(YouTubeLink.clampStart(.nan))
        XCTAssertEqual(YouTubeLink.clampStart(72.8), 72)
        XCTAssertEqual(YouTubeLink.clampStart(999_999), 86_400)
    }

    func testLabels() {
        XCTAssertEqual(YouTubeLink.timeLabel(72), "1:12")
        XCTAssertEqual(YouTubeLink.timeLabel(3723), "1:02:03")
        XCTAssertEqual(YouTubeLink.watchURL(id: "dQw4w9WgXcQ", start: 72)?.absoluteString,
                       "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=72s")
        XCTAssertEqual(YouTubeLink.watchURL(id: "dQw4w9WgXcQ", start: nil)?.absoluteString,
                       "https://www.youtube.com/watch?v=dQw4w9WgXcQ")
        XCTAssertNotNil(YouTubeLink.searchURL(title: "夜に駆ける", artist: "YOASOBI"))
    }

    /// 頁には ID と流し始めがそのまま入り、土台はサイトの URL（YouTube のエラー 153 を避ける）
    func testPlayerHTML() throws {
        let html = try XCTUnwrap(YouTubeLink.playerHTML(id: "dQw4w9WgXcQ", start: 72))
        XCTAssertTrue(html.contains("videoId:'dQw4w9WgXcQ'"))
        XCTAssertTrue(html.contains("start:72"))
        XCTAssertTrue(html.contains("playsinline:1"))
        XCTAssertEqual(YouTubeLink.embedBaseURL?.host, "journey-photo.com")
    }

    /// 曲はフル尺の ID と流し始めを読み書きし、形の合わない値は無いのと同じにする（曲ごと落とさない）
    func testSongCarriesYouTubeFields() throws {
        let json = """
        [{"title":"A","previewUrl":"https://audio.example/a.m4a","youtubeId":"dQw4w9WgXcQ","youtubeStart":72.6},
         {"title":"B","previewUrl":"https://audio.example/b.m4a","youtubeId":"<bad>","youtubeStart":30},
         {"title":"C","previewUrl":"https://audio.example/c.m4a","youtubeStart":"x"}]
        """
        let songs = try JSONDecoder().decode([Photo.Song].self, from: Data(json.utf8))
        XCTAssertEqual(songs.count, 3)
        XCTAssertEqual(songs[0].youtubeId, "dQw4w9WgXcQ")
        XCTAssertEqual(songs[0].youtubeStart, 72)
        XCTAssertNil(songs[1].youtubeId)
        XCTAssertNil(songs[1].youtubeStart)
        XCTAssertNil(songs[2].youtubeId)

        let encoded = try JSONEncoder().encode(songs[0])
        let back = try JSONDecoder().decode(Photo.Song.self, from: encoded)
        XCTAssertEqual(back, songs[0])
    }

    /// 30秒の流し始めを変えても、フル尺は残る。外すと両方消える
    func testStartingKeepsYouTubeAndRemoveClears() {
        let song = Photo.Song(title: "A", artist: nil, artwork: nil, previewUrl: "https://audio.example/a.m4a",
                              trackUrl: nil).withYouTube(id: "dQw4w9WgXcQ", start: 72)
        let moved = song.starting(at: 12, window: 10)
        XCTAssertEqual(moved.startSec, 12)
        XCTAssertEqual(moved.youtubeId, "dQw4w9WgXcQ")
        XCTAssertEqual(moved.youtubeStart, 72)
        let cleared = moved.withYouTube(id: nil, start: 72)
        XCTAssertNil(cleared.youtubeId)
        XCTAssertNil(cleared.youtubeStart)
        XCTAssertEqual(cleared.startSec, 12)
    }

    /// YouTube の再生器の状態の番号と、流せないときの言い方
    func testPlayerStateMapping() {
        XCTAssertEqual(YouTubePlayerModel.phase(forState: 1), .playing)
        XCTAssertEqual(YouTubePlayerModel.phase(forState: 2), .paused)
        XCTAssertEqual(YouTubePlayerModel.phase(forState: 0), .ended)
        XCTAssertEqual(YouTubePlayerModel.phase(forState: 3), .loading)
        XCTAssertNil(YouTubePlayerModel.phase(forState: 42))
        XCTAssertTrue(YouTubePlayerModel.failureText(code: 150).contains("YouTube"))
    }
}
