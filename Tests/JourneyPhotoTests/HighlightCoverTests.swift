import XCTest
@testable import JourneyPhoto

/// ハイライトの表紙の形（`api-user/src/highlights.ts` の `resolveCover`）と、
/// プロフィールの BGM の差し替え（バグ探し 2026-09-27）。
final class HighlightCoverTests: XCTestCase {

    private func decode(_ json: String) throws -> [Highlight] {
        struct List: Decodable { let highlights: [Highlight] }
        return try JSONDecoder().decode(List.self, from: Data(json.utf8)).highlights
    }

    /// 🔴 **表紙は `{src, mediaType}`。** 文字列として読んでいたので、一覧ごと読めなかった
    func testCoverObjectFromTheServerIsRead() throws {
        let list = try decode(#"{"highlights":[{"id":"h1","title":"パリ","count":2,"cover":{"src":"https://x.test/a.jpg","mediaType":"image/jpeg"}},{"id":"h2","title":"","count":0,"cover":null}]}"#)
        XCTAssertEqual(list.map(\.id), ["h1", "h2"])
        XCTAssertEqual(list[0].coverURL?.absoluteString, "https://x.test/a.jpg")
        XCTAssertNil(list[1].coverURL)
    }

    /// 古い形（文字列）も読む
    func testLegacyStringCoverIsRead() throws {
        let list = try decode(#"{"highlights":[{"id":"h1","title":"パリ","cover":"https://x.test/a.jpg"}]}"#)
        XCTAssertEqual(list[0].coverURL?.absoluteString, "https://x.test/a.jpg")
    }

    /// 動画の表紙は絵として読まない（地の円にする）
    func testVideoCoverIsNotDrawnAsAnImage() throws {
        let list = try decode(#"{"highlights":[{"id":"h1","title":"パリ","cover":{"src":"https://x.test/a.mp4","mediaType":"video"}}]}"#)
        XCTAssertNil(list[0].coverURL)
        XCTAssertEqual(list[0].cover?.isVideo, true, "サーバーが保存する値は \"video\"（stories.ts）")
    }

    private func song(_ url: String) -> Photo.Song {
        Photo.Song(title: url, artist: nil, artwork: nil, previewUrl: url, trackUrl: nil)
    }

    /// 🔴 **曲を足すと後ろに付く**（2026-12-14・5曲まで）。同じ曲は2度入れない。5曲を超えない
    /// （超えるとサーバーの上限で最後の曲が黙って消える）
    func testAddingASongAppendsUpToFive() {
        let two = ["a", "b"].map(song)
        XCTAssertEqual(ProfileSongs.appending(two, song("z")).map(\.previewUrl), ["a", "b", "z"])
        XCTAssertEqual(ProfileSongs.appending(two, song("b")).map(\.previewUrl), ["a", "b"], "同じ曲が2度入った")
        XCTAssertEqual(ProfileSongs.appending([], song("z")).map(\.previewUrl), ["z"])
        let five = ["a", "b", "c", "d", "e"].map(song)
        XCTAssertEqual(ProfileSongs.appending(five, song("z")).map(\.previewUrl), ["a", "b", "c", "d", "e"], "6曲目が入った")
        XCTAssertEqual(ProfileSongs.remaining(five), 0)
        XCTAssertEqual(ProfileSongs.remaining(two), 3)
        XCTAssertEqual(ProfileSongs.max, 5, "サーバーの PROFILE_SONGS_MAX と同じ")
    }

    /// 並べ替え: 1曲を別の位置へ（範囲の外は端に寄せる）
    func testMovingASong() {
        let list = ["a", "b", "c"].map(song)
        XCTAssertEqual(ProfileSongs.moving(list, from: 2, to: 0).map(\.previewUrl), ["c", "a", "b"])
        XCTAssertEqual(ProfileSongs.moving(list, from: 0, to: 1).map(\.previewUrl), ["b", "a", "c"])
        XCTAssertEqual(ProfileSongs.moving(list, from: 1, to: 9).map(\.previewUrl), ["a", "c", "b"])
        XCTAssertEqual(ProfileSongs.moving(list, from: 7, to: 0).map(\.previewUrl), ["a", "b", "c"])
        // 長押しで動かす形（`onMove` の `toOffset` は動かす前の並びでの位置）
        XCTAssertEqual(ProfileSongs.moving(list, fromOffsets: [0], toOffset: 3).map(\.previewUrl), ["b", "c", "a"])
        XCTAssertEqual(ProfileSongs.moving(list, fromOffsets: [2], toOffset: 0).map(\.previewUrl), ["c", "a", "b"])
        XCTAssertEqual(ProfileSongs.moving(list, fromOffsets: [0], toOffset: 2).map(\.previewUrl), ["b", "a", "c"])
        XCTAssertEqual(ProfileSongs.removing(list, atOffsets: [1]).map(\.previewUrl), ["a", "c"])
    }

    /// 🔴 **選び直しても、いまの表紙が並びに残っていれば変えない。** 選ぶたびに
    /// 先頭へ替えていたので、直すだけで表紙が黙って替わった（外したら先頭）
    func testReselectingKeepsTheCoverWhileItIsStillPicked() {
        XCTAssertEqual(HighlightService.cover(keeping: "b", in: ["a", "b", "c"]), "b")
        XCTAssertEqual(HighlightService.cover(keeping: "b", in: ["a", "c"]), "a", "外したら先頭")
        XCTAssertEqual(HighlightService.cover(keeping: nil, in: ["a", "c"]), "a")
        XCTAssertNil(HighlightService.cover(keeping: "b", in: []))
    }

    /// **表紙の形が崩れていても一覧ごと落とさない**（表紙を伏せるだけ）
    func testBrokenCoverDoesNotDropTheList() throws {
        let list = try decode(#"{"highlights":[{"id":"h1","title":"a","cover":{"src":5}},{"id":"h2","title":"b"}]}"#)
        XCTAssertEqual(list.map(\.id), ["h1", "h2"])
        XCTAssertNil(list[0].cover)
    }

    /// 🔴 **再生画面の見出しの表紙は、読み直した中身から引く。** 一覧の行の表紙を
    /// 使っていたので、編集で表紙を外しても編集前の絵のまま残った
    func testPlayerCoverFollowsTheReloadedContents() throws {
        func contents(cover: String?) throws -> HighlightContents {
            let coverField = cover.map { #","coverStoryId":"\#($0)""# } ?? ""
            let json = #"{"id":"h1","title":"パリ"\#(coverField),"items":[{"id":"a","src":"https://x.test/a.jpg"},{"id":"b","src":"https://x.test/b.mp4","mediaType":"video"}]}"#
            return try JSONDecoder.api.decode(HighlightContents.self, from: Data(json.utf8))
        }
        let old = URL(string: "https://x.test/old.jpg")
        XCTAssertEqual(try contents(cover: "a").coverURL(fallback: old)?.absoluteString,
                       "https://x.test/a.jpg", "編集前の表紙が残った")
        XCTAssertNil(try contents(cover: "b").coverURL(fallback: old), "動画の表紙は絵にしない")
        XCTAssertEqual(try contents(cover: nil).coverURL(fallback: old), old, "引けなければ今の表紙")
        XCTAssertEqual(try contents(cover: "gone").coverURL(fallback: old), old, "引けなければ今の表紙")
    }
}
