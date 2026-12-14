import XCTest
@testable import JourneyPhoto

/// プロフィールのBGM（モック2-4）。
final class ProfileBgmTests: XCTestCase {

    private func profile(_ json: String) throws -> UserProfile {
        try JSONDecoder.api.decode(UserProfile.self, from: Data(json.utf8))
    }

    /// サーバーは前から `songs` を返していた。**復号すること**
    /// （していなかったので ⛔ に見えていた）
    func testSongsAreDecoded() throws {
        let p = try profile("""
        {"userId":"u1","songs":[{"title":"A New Horizon","artist":"Forest Mood",
        "previewUrl":"https://audio.example/a.m4a"}]}
        """)
        XCTAssertEqual(p.bgm?.title, "A New Horizon")
        XCTAssertEqual(p.bgm?.artist, "Forest Mood")
    }

    /// **鳴らせない曲はカードに出さない。** 題だけの行が来ても、
    /// 押しても何も起きない札を置かない
    func testUnplayableSongIsNotShown() throws {
        let p = try profile("""
        {"userId":"u1","songs":[{"title":"","previewUrl":"https://audio.example/a.m4a"},
        {"title":"鳴る曲","previewUrl":"https://audio.example/b.m4a"}]}
        """)
        XCTAssertEqual(p.bgm?.title, "鳴る曲")
    }

    /// 🔴 UI テストの長い曲名（`-JPPreviewSongTitle`・Debug だけ）は**入っている本人の曲にだけ**重ねる。
    /// ほかの人の曲は元のまま。ジャケット・試聴・曲の URL・流し始めは元の曲のまま（2026-12-10）
    func testPreviewSongTitleOnlyForSelf() throws {
        let defaults = UserDefaults.standard
        let keys = [PreviewSession.defaultsKey, PreviewSession.songTitleKey, PreviewSession.songArtistKey]
        // 片づけの中へ渡すのは Sendable な文字列だけ（Swift 6 の並行の検査。UserDefaults はブロックの中で読む）
        let old: [String?] = keys.map { defaults.string(forKey: $0) }
        addTeardownBlock {
            let defaults = UserDefaults.standard
            for (key, value) in zip(keys, old) {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        defaults.set("preview-me", forKey: PreviewSession.defaultsKey)
        defaults.set("とても長い曲の名前", forKey: PreviewSession.songTitleKey)
        defaults.set("長い歌手名", forKey: PreviewSession.songArtistKey)
        let json = { (id: String) in """
        {"userId":"\(id)","songs":[{"title":"元の曲","artist":"元の歌手","artwork":"https://is1-ssl.mzstatic.com/a.jpg",
        "previewUrl":"https://audio.example/a.m4a","trackUrl":"https://music.apple.com/jp/song/1","startSec":12}]}
        """ }
        let mine = try XCTUnwrap(try profile(json("preview-me")).bgm)
        XCTAssertEqual(mine.title, "とても長い曲の名前")
        XCTAssertEqual(mine.artist, "長い歌手名")
        XCTAssertEqual(mine.artwork, "https://is1-ssl.mzstatic.com/a.jpg")
        XCTAssertEqual(mine.previewUrl, "https://audio.example/a.m4a")
        XCTAssertEqual(mine.trackUrl, "https://music.apple.com/jp/song/1")
        XCTAssertEqual(mine.startSec, 12)
        let other = try XCTUnwrap(try profile(json("someone-else")).bgm)
        XCTAssertEqual(other.title, "元の曲", "ほかの人の曲名が差し替わる")
        XCTAssertEqual(other.artist, "元の歌手")
        // 歌手名を入れなければ元の曲の歌手名のまま
        defaults.removeObject(forKey: PreviewSession.songArtistKey)
        XCTAssertEqual(try profile(json("preview-me")).bgm?.artist, "元の歌手")
    }

    /// 2026-12-14: マイページは鳴らせる曲を**全部**（サーバーの並びのまま・5曲まで）カルーセルで出す
    func testAllPlayableSongsAreShownInOrder() throws {
        let entries = (1...7).map { #"{"title":"曲\#($0)","previewUrl":"https://audio.example/\#($0).m4a"}"# }
        let broken = #"{"title":"","previewUrl":"https://audio.example/x.m4a"}"#
        let p = try profile(#"{"userId":"u1","songs":["# + ([broken] + entries).joined(separator: ",") + "]}")
        XCTAssertEqual(p.bgmSongs.map(\.title), ["曲1", "曲2", "曲3", "曲4", "曲5"], "鳴らせない曲を出した、または5曲を超えた")
        XCTAssertEqual(p.bgm?.title, "曲1", "最初に出すのは先頭の曲")
    }

    /// カルーセルの番号は並びの中に収める（曲が減っても無い曲を指さない）
    func testCarouselPageIsClamped() {
        XCTAssertEqual(ProfileBgmCarousel.clampedPage(4, count: 2), 1)
        XCTAssertEqual(ProfileBgmCarousel.clampedPage(nil, count: 3), 0)
        XCTAssertEqual(ProfileBgmCarousel.clampedPage(-1, count: 3), 0)
        XCTAssertNil(ProfileBgmCarousel.clampedPage(0, count: 0))
    }

    /// 読み上げ: カルーセルの中では何曲目かも言う（点は読み上げない）。1曲だけなら言わない
    func testPositionIsReadOnlyWithTwoOrMore() {
        XCTAssertNil(ProfileSongs.position(index: 0, count: 1))
        let s = Photo.Song(title: "曲", artist: nil, artwork: nil, previewUrl: "https://audio.example/a.m4a", trackUrl: nil)
        let label = ProfileSongLine.accessibilityLabel(s, position: ProfileSongs.position(index: 1, count: 3))
        XCTAssertTrue(label.contains("2") && label.contains("3"), label)
    }

    func testNoSongsMeansNoCard() throws {
        XCTAssertNil(try profile(#"{"userId":"u1"}"#).bgm)
        XCTAssertNil(try profile(#"{"userId":"u1","songs":[]}"#).bgm)
    }

    /// 🔴 **Web の2曲目以降を消さない。** アプリでも5曲まで触るが（2026-12-14）、
    /// 送るのは一覧ごとなので、持っているぶんを全部入れないと
    /// **保存した瞬間に残りが消える**
    func testPatchCarriesTheWholePlaylist() {
        let kept = Photo.Song(title: "B", artist: nil, artwork: nil,
                              previewUrl: "https://audio.example/b.m4a", trackUrl: nil)
        let picked = Photo.Song(title: "A", artist: nil, artwork: nil,
                                previewUrl: "https://audio.example/a.m4a", trackUrl: nil)
        var patch = ProfilePatch()
        patch.songs = [picked, kept]
        XCTAssertEqual(patch.songs?.count, 2)
        XCTAssertEqual(patch.songs?.first?.title, "A")
    }

    /// **`nil` は「触らない」。** ログイン直後の名前だけの保存で
    /// BGM が消えないこと
    func testNilSongsMeansUntouched() {
        var patch = ProfilePatch()
        patch.displayName = "ゆき"
        XCTAssertNil(patch.songs)
    }
}

/// プロフィールの項目（モック2-1 / 2-9）。
final class ProfileFieldsTests: XCTestCase {

    private func profile(_ json: String) throws -> UserProfile {
        try JSONDecoder.api.decode(UserProfile.self, from: Data(json.utf8))
    }

    /// 居住地を復号する（モック2-1 の「📍Tokyo, Japan」）
    func testHomeLocationIsDecoded() throws {
        let p = try profile(#"{"userId":"u1","homeLocation":"Tokyo, Japan"}"#)
        XCTAssertEqual(p.homeLocation, "Tokyo, Japan")
    }

    /// 🔴 **写真の撮影地とは別の項目。** 同じ名前にすると、住んでいる場所が
    /// `/location/*` と地図に混ざる
    func testHomeLocationIsNotThePhotoLocationField() throws {
        let p = try profile(#"{"userId":"u1","location":"サントリーニ島"}"#)
        XCTAssertNil(p.homeLocation, "写真の location を居住地として読んでいる")
    }

    /// **`nil` は「触らない」。** 名前だけの保存で居住地が消えない
    func testNilHomeLocationMeansUntouched() {
        var patch = ProfilePatch()
        patch.displayName = "ゆき"
        XCTAssertNil(patch.homeLocation)
    }

    /// 空文字は「消す」（消す手段を残す）
    func testEmptyStringClearsIt() {
        var patch = ProfilePatch()
        patch.homeLocation = ""
        XCTAssertEqual(patch.homeLocation, "")
    }
}
