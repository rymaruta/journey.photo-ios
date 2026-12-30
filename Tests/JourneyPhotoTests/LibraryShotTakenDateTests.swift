import XCTest
@testable import JourneyPhoto

/// 「旅の写真から」で選んだ、撮影日時（EXIF）の無い写真にも撮影日を付ける（2026-10-07）。
///
/// ほかのアプリで保存した画像は EXIF の撮影日時が無く、撮影日が空のまま上がって
/// 一冊（撮影日のある写真だけ）から落ちていた。写真ライブラリの撮った時刻
/// （`LibraryShot.date`）を、カメラの1枚と同じ形で撮影日にする
final class LibraryShotTakenDateTests: XCTestCase {

    private func prepared(takenOn: String? = nil, exif: ExifFields? = nil) -> ImagePreparer.Prepared {
        ImagePreparer.Prepared(data: Data(repeating: 0xFF, count: 16), fileName: "photo.jpg",
                               contentType: "image/jpeg", exif: exif, coords: nil, takenOn: takenOn)
    }

    /// ニューヨークの 9/12 21:30（UTC では 9/13）は、旅の時間帯で 9/12 になる
    func testMissingDateIsFilledFromTheLibraryInTheTripTimeZone() throws {
        let zone = TimeZone(identifier: "America/New_York")!
        let takenAt = Date(timeIntervalSince1970: 1_789_263_000)  // 2026-09-13 01:30 UTC
        var exif = ExifFields()
        exif.camera = "Apple iPhone 15 Pro"
        let out = ImagePreparer.fillingTakenDate(prepared(exif: exif), takenAt: takenAt, timeZone: zone)
        XCTAssertEqual(out.takenOn, "2026-09-12", "撮影日時の無い写真に撮影日が付かない")
        XCTAssertEqual(out.exif?.dateTimeOriginal, "2026-09-12T21:30:00")
        XCTAssertEqual(out.exif?.camera, "Apple iPhone 15 Pro", "ほかの撮影情報を落とした")

        // 上げた写真は一冊に入る（撮影日のある写真だけが入る）
        let photo = try JSONDecoder.api.decode(Photo.self, from: Data(
            "{\"id\":\"p\",\"src\":\"https://x/p.jpg\",\"date\":\"\(out.takenOn ?? "")\"}".utf8))
        XCTAssertTrue(TripBook.hasTakenDay(photo))
    }

    /// EXIF の撮影日がある写真はそのまま（撮った土地の壁時計が正）
    func testExistingDateIsKept() {
        var exif = ExifFields()
        exif.dateTimeOriginal = "2026-09-10T08:00:00"
        let input = prepared(takenOn: "2026-09-10", exif: exif)
        let out = ImagePreparer.fillingTakenDate(input, takenAt: Date(timeIntervalSince1970: 1_789_263_000),
                                                 timeZone: TimeZone(identifier: "UTC")!)
        XCTAssertEqual(out.takenOn, "2026-09-10")
        XCTAssertEqual(out.exif, exif)
    }

    /// 撮影情報の無い写真（exif が nil）にも付ける
    func testFilledWhenExifIsMissingEntirely() {
        let out = ImagePreparer.fillingTakenDate(prepared(), takenAt: Date(timeIntervalSince1970: 1_789_263_000),
                                                 timeZone: TimeZone(identifier: "Asia/Tokyo")!)
        XCTAssertEqual(out.takenOn, "2026-09-13")
        XCTAssertEqual(out.exif?.dateTimeOriginal, "2026-09-13T10:30:00")
    }

    /// 撮影日時は既にある（保存する形で `takenOn` が読めなかった）なら、その日を撮影日にする
    /// ——写真ライブラリの時刻で付けて2つが食い違わない
    func testExistingIsoDateTimeWinsOverTheLibraryStamp() {
        var exif = ExifFields()
        exif.dateTimeOriginal = "2026-09-10T23:50:00"
        let out = ImagePreparer.fillingTakenDate(prepared(exif: exif), takenAt: Date(timeIntervalSince1970: 1_789_263_000),
                                                 timeZone: TimeZone(identifier: "Asia/Tokyo")!)
        XCTAssertEqual(out.takenOn, "2026-09-10", "撮影日時と撮影日が食い違う")
        XCTAssertEqual(out.exif?.dateTimeOriginal, "2026-09-10T23:50:00")
    }

    // MARK: - 旅の写真を整える（選ぶ画面とグループが使う・`DevelopPhotos.make`）

    private let kyoto = Photo.Coords(lat: 35.01234, lng: 135.67891)

    private func trip(coords: Photo.Coords?, home: Set<String> = []) -> LibraryTrip {
        let shot = LibraryShot(id: "a", date: Date(timeIntervalSince1970: 1_789_263_000), lat: coords?.lat, lng: coords?.lng)
        var trip = LibraryTrip(id: "t", shots: [shot], start: shot.date, end: shot.date, days: [], center: nil,
                               timeZone: TimeZone(identifier: "America/New_York")!, zoneIsKnown: true)
        trip.nearHomeIds = home
        return trip
    }

    private func make(_ trip: LibraryTrip, attaches: Bool = true) async -> ImagePreparer.Prepared? {
        let made = prepared(), location = kyoto
        return await DevelopPhotos.make(Data([1]), shot: trip.shots[0], trip: trip, attaches: attaches, locate: { _ in location }, prepare: { _ in made })
    }

    /// 撮影日は旅の時間帯で付き、ファイルに無い位置は写真アプリから入る（送る値は約1km）
    func testTripPhotoTakesDateAndLocationFromThePhotosApp() async {
        let made = await make(trip(coords: kyoto))
        XCTAssertEqual(made?.takenOn, "2026-09-12")
        XCTAssertEqual(made?.libraryId, "a")
        XCTAssertEqual(made?.coords, Photo.Coords(lat: 35.01, lng: 135.68))
        XCTAssertEqual(made?.placeHint?.exactCoords, kyoto)
        XCTAssertEqual(made?.placeHint?.takenAt, Date(timeIntervalSince1970: 1_789_263_000), "撮った時刻を落とした")
    }

    /// 家の近くの写真は、写真アプリの位置も外れたまま。旅を作ったときに位置の無かった写真は、家の近くか分からないので入れない
    func testHomePositionDoesNotComeBack() async {
        let home = await make(trip(coords: kyoto, home: ["a"]))
        XCTAssertNotNil(home)
        XCTAssertNil(home?.coords, "家の近くの位置が戻った")
        XCTAssertNil(home?.placeHint?.exactCoords)
        let unknown = await make(trip(coords: nil))
        XCTAssertNotNil(unknown)
        XCTAssertNil(unknown?.coords, "家の近くか見ていない位置を入れた")
    }

    /// 「地図に位置を載せる」がオフなら、写真アプリの位置を読まない
    func testOffDoesNotReadTheLibraryLocation() async {
        let made = await make(trip(coords: kyoto), attaches: false)
        XCTAssertEqual(made?.takenOn, "2026-09-12")
        XCTAssertNil(made?.coords)
        XCTAssertNil(made?.placeHint?.exactCoords)
    }

    /// ファイルに位置のある写真は、そのまま
    func testFilePositionWins() {
        let tokyo = Photo.Coords(lat: 35.68, lng: 139.77)
        let file = ImagePreparer.fillingLocation(prepared(), from: tokyo)
        XCTAssertEqual(ImagePreparer.fillingLocation(file, from: kyoto).coords, tokyo)
        XCTAssertNil(ImagePreparer.fillingLocation(prepared(), from: nil).coords)
    }
}
