import XCTest
@testable import JourneyPhoto

/// 写真の詳細（板 02）とビューア（板 14）の小さい1行。
final class PhotoMetaLineTests: XCTestCase {

    /// 2026-11-30 判断: 撮影日はアプリの日付と同じ書き方（今年なら年を省く）。試験は「今」を 2026 年に止める
    private let now = NotificationGroups.parse("2026-11-30T12:00:00Z")!

    private func stamp(_ date: String?, _ exif: String?) -> String? {
        PhotoMetaLine.stamp(date: date, exifDateTime: exif, now: now)
    }

    private func exif(_ json: String) throws -> Photo.Exif {
        try JSONDecoder.api.decode(Photo.Exif.self, from: Data(json.utf8))
    }

    // MARK: - 撮影日時

    /// 「9月12日 17:42」。時刻は EXIF から。今年は年を省く
    func testStampJoinsDayAndExifTime() {
        XCTAssertEqual(stamp("2026-09-12", "2026-09-12T17:42:05"), L("9月12日", "September 12") + "\u{2002}17:42")
    }

    /// 去年より前は年を付ける（「2025年9月12日」・アプリのほかの日付と同じ）
    func testStampShowsTheYearForPastYears() {
        XCTAssertEqual(stamp("2025-09-12", nil), L("2025年9月12日", "September 12, 2025"))
    }

    /// アプリは EXIF の生の書式（`2026:09:12 17:42:05`）で送っている
    func testStampReadsRawExifFormat() {
        XCTAssertEqual(stamp(nil, "2026:09:12 07:05:00"), L("9月12日", "September 12") + "\u{2002}07:05")
    }

    /// 🔴 **`date` に付いている時刻は出さない**（撮った時刻とは限らない・`TakenDay`）
    func testTimeFromDateFieldIsNotShown() {
        XCTAssertEqual(stamp("2026-09-19T17:46:27", nil), L("9月19日", "September 19"))
    }

    /// 持ち主が撮影日を直した写真に、別の日の時刻を添えない
    func testExifTimeFromAnotherDayIsDropped() {
        XCTAssertEqual(stamp("2024-10-11", "2024-10-12T09:00:00"), L("2024年10月11日", "October 11, 2024"))
    }

    /// 読めない値は出さない（生のまま描かない）
    func testUnreadableStampIsNil() {
        XCTAssertNil(PhotoMetaLine.stamp(date: "昨日", exifDateTime: "2026-13-40T99:99"))
        XCTAssertNil(PhotoMetaLine.stamp(date: nil, exifDateTime: nil))
    }

    // MARK: - 枚数

    /// 「1/1枚」は出さない。束のときだけ
    func testGroupPositionOnlyForGroups() {
        XCTAssertNil(PhotoMetaLine.groupPosition(1, of: 1))
        XCTAssertEqual(PhotoMetaLine.groupPosition(2, of: 3), L("2/3枚", "2 of 3"))
    }

    /// 日時が無くても枚数だけで行になる。どちらも無ければ行ごと出さない
    func testHeadlineKeepsOnlyWhatExists() {
        XCTAssertEqual(PhotoMetaLine.headline(date: nil, exifDateTime: nil, position: 1, of: 4),
                       L("1/4枚", "1 of 4"))
        XCTAssertEqual(PhotoMetaLine.headline(date: "2026-09-12", exifDateTime: "2026-09-12T17:42",
                                              position: 1, of: 3, now: now),
                       L("9月12日", "September 12") + "\u{2002}17:42\u{2002}" + L("1/3枚", "1 of 3"))
        XCTAssertNil(PhotoMetaLine.headline(date: nil, exifDateTime: nil, position: 1, of: 1))
    }

    /// ビューアの「1 / N」（0 始まりの添字から・v2 の板）。読み上げは「N枚中1枚目」
    func testViewerPosition() {
        XCTAssertEqual(PhotoMetaLine.viewerPosition(0, of: 5), "1 / 5")
        XCTAssertEqual(PhotoMetaLine.viewerPosition(9, of: 5), "5 / 5")
        XCTAssertNil(PhotoMetaLine.viewerPosition(0, of: 1))
        XCTAssertEqual(PhotoMetaLine.viewerPositionSpoken(0, of: 5), L("5枚中1枚目", "Photo 1 of 5"))
        XCTAssertNil(PhotoMetaLine.viewerPositionSpoken(0, of: 1))
    }

    /// v2: 機材の1行と撮影設定の1行に分ける（ビューアの下の2行・詳細の撮影情報の要約）
    func testGearAndSettingsLines() throws {
        let e = try exif(#"{"camera":"Hasselblad Hasselblad X2D II 100C","lens":"XCD 35-100E@75","aperture":"4","exposure":"1/100","iso":50,"focalLength":"75mm"}"#)
        XCTAssertEqual(PhotoMetaLine.gearLine(e), "Hasselblad X2D II 100C\u{2002}XCD 35-100E@75")
        XCTAssertEqual(PhotoMetaLine.settingsLine(e), "75mm\u{2002}f/4\u{2002}1/100s\u{2002}ISO 50")
        XCTAssertEqual(PhotoMetaLine.settingsCells(e).map(\.value), ["75mm", "f/4", "1/100s", "50"])
        // 無いものは詰める（空の升・区切りだけの行を作らない）
        let partial = try exif(#"{"aperture":"f/1.8","iso":0}"#)
        XCTAssertNil(PhotoMetaLine.gearLine(partial))
        XCTAssertEqual(PhotoMetaLine.settingsLine(partial), "f/1.8")
        XCTAssertEqual(PhotoMetaLine.settingsCells(partial).map(\.label), [L("絞り", "Aperture")])
        XCTAssertNil(PhotoMetaLine.settingsLine(nil))
        XCTAssertTrue(PhotoMetaLine.settingsCells(nil).isEmpty)
    }

    // MARK: - 撮影情報の1行

    /// 板 14 の順（機種 · レンズ · f · s · ISO）。機種の二重のメーカー名は落とす
    func testExifLineOrderAndCameraDedup() throws {
        let e = try exif(#"{"camera":"Hasselblad Hasselblad X2D II 100C","lens":"XCD 35-100E@75","aperture":"f/4","exposure":"1/100s","iso":50,"focalLength":"75mm"}"#)
        XCTAssertEqual(PhotoMetaLine.exifLine(e),
                       "Hasselblad X2D II 100C\u{2002}XCD 35-100E@75\u{2002}f/4\u{2002}1/100s\u{2002}ISO 50")
    }

    /// アプリが保存したシャッター（`1/400`）にも「s」を付けて揃える
    func testExifLineNormalisesShutter() throws {
        let e = try exif(#"{"aperture":"1.8","exposure":"1/400"}"#)
        XCTAssertEqual(PhotoMetaLine.exifLine(e), "f/1.8\u{2002}1/400s")
    }

    /// 何も無ければ行ごと出さない
    func testExifLineEmpty() throws {
        XCTAssertNil(PhotoMetaLine.exifLine(nil))
        XCTAssertNil(PhotoMetaLine.exifLine(try exif(#"{"camera":"  ","iso":0}"#)))
    }
}
