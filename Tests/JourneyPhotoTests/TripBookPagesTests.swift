import XCTest
@testable import JourneyPhoto

/// 旅の本のページを**平らな行**にする（`TripBook.pageRows`）。
///
/// 入れ子の `VStack` に戻すと、開いた瞬間に全ページの元画像を読む（2026-10-02 の調査）。
/// 行は `LazyVStack(spacing: 0)` に並べ、間は行ごとの上の余白で取る（段の間 56・写真どうし 28・札 #859）
final class TripBookPagesTests: XCTestCase {

    private func photo(_ id: String, date: String, place: String? = nil) throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x/\(id).jpg\"",
                      "\"userId\":\"owner\"", "\"date\":\"\(date)\""]
        if let place { fields.append("\"location\":\"\(place)\"") }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    func testRowsAreFlatWithTheSameGapsAsBefore() throws {
        let trip = try XCTUnwrap(TripBook.trips(from: [
            try photo("a", date: "2026-05-01", place: "金沢"),
            try photo("b", date: "2026-05-01", place: "金沢"),
            try photo("c", date: "2026-05-02", place: "福井"),
        ], timeZone: TimeZone(identifier: "Asia/Tokyo")!).first)
        let rows = TripBook.pageRows(of: TripBook.days(of: trip))
        XCTAssertEqual(rows.map(\.id), ["day-1", "photo-a", "photo-b", "day-2", "photo-c"])
        // 札 #859（2026-12-09 owner 承認）: 段の間 56、写真どうし 28。見出しのすぐ下は 0（間は見出しの下の余白 12）。
        // 段の間は前の日の終わりの行の下（44）と見出しの行の上（12）に分ける（日へ飛んだとき眉がバーの下に余白をもって止まる）
        XCTAssertEqual(rows.map(\.topSpacing), [12, 0, 28, 12, 0],
                       "見出しは 12、写真どうし 28、見出しの下 0")
        XCTAssertEqual(rows.map(\.bottomSpacing), [0, 0, 44, 0, 0], "日の終わりの行の下に段の間が無い")
        XCTAssertEqual(Set(rows.map(\.id)).count, rows.count, "ForEach の id は重ならない")
        if case .page(_, let dayPlace) = rows[4].kind {
            XCTAssertEqual(dayPlace, "福井")
        } else {
            XCTFail("5行目は写真")
        }
    }

    /// 寸法が分かる写真は、読み込む前に縦横比で枠を取る（遅れて出た絵で下のページが跳ねない）
    func testAspectRatioFromDimensions() throws {
        func decode(_ extra: String) throws -> Photo {
            try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"a","src":"https://x/a.jpg"\#(extra)}"#.utf8))
        }
        XCTAssertEqual(try decode(#","width":1600,"height":1200"#).aspectRatio, 4.0 / 3.0)
        XCTAssertNil(try decode("").aspectRatio, "寸法が無ければ枠を取らない（今の出し方）")
        XCTAssertNil(try decode(#","width":0,"height":1200"#).aspectRatio)
        XCTAssertNil(try decode(#","width":10000,"height":10"#).aspectRatio, "壊れた寸法では取らない")
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent(
            "Sources/JourneyPhoto/Features/Trips/TripBookView.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("if let ratio = photo.aspectRatio"), "旅の本のページが枠を取っていない")
    }

    func testEmptyTripHasNoRows() {
        XCTAssertEqual(TripBook.pageRows(of: []), [])
    }

    /// 🔴 **ページは `LazyVStack` に並べる。** 画面は Linux で描けないので、配線だけは文で確かめる
    /// （`VStack` に戻すと、一冊ぶんの元画像を開いた瞬間に全部読む）
    func testPagesUseALazyStack() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent(
            "Sources/JourneyPhoto/Features/Trips/TripBookView.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "private var pages: some View {"))
        let body = source[start.upperBound...].prefix(400)
        XCTAssertTrue(body.contains("LazyVStack(alignment: .leading, spacing: 0)"), "ページは LazyVStack に並べる")
        XCTAssertTrue(body.contains("summary?.rows"), "行は平らにしたもの（`TripBookReading.summary` の `TripBook.pageRows`）を使う")
        let reading = try String(contentsOf: root.appendingPathComponent(
            "Sources/JourneyPhoto/Core/Text/TripBookReading.swift"), encoding: .utf8)
        XCTAssertTrue(reading.contains("rows: TripBook.pageRows(of: days)"))
    }
}
