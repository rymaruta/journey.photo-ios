import XCTest
@testable import JourneyPhoto

/// 旅行プランを作る途中の書きかけ（2026-12-22）: 閉じても残り、人ごとに分かれ、最初からも選べる
@MainActor
final class TripCreateDraftTests: XCTestCase {

    private func suite() -> UserDefaults { UserDefaults(suiteName: UUID().uuidString)! }

    private func place(_ id: String, name: String) -> TripDraft.Place {
        TripDraft.Place(item: .spot(spotId: "sp_\(id)", note: nil), name: name, regionLabel: "石川県",
                        coords: Photo.Coords(lat: 36.5, lng: 136.6), region: TripPicker.Region(key: "k", label: "金沢"),
                        times: ["dusk"], tie: id)
    }

    private func edited() -> TripCreateModel {
        let model = TripCreateModel()
        model.toggle(place("b", name: "那谷寺"))
        model.toggle(place("a", name: "兼六園"))
        model.start = "2027-03-06"
        model.end = "2027-03-07"
        model.title = "金沢の旅"
        return model
    }

    /// 選んだ順の場所・日付・題がそのまま戻る（台帳を読まなくても名前と座標が分かる）
    func testResumesPlacesDatesAndTitle() throws {
        let store = TripCreateDraftStore(defaults: suite())
        store.save(edited().draft, for: "me")

        let model = TripCreateModel()
        model.resume(try XCTUnwrap(store.load(for: "me")?.resumable(today: "2026-12-22")))
        XCTAssertEqual(model.picked, [place("b", name: "那谷寺"), place("a", name: "兼六園")])
        XCTAssertEqual(model.start, "2027-03-06")
        XCTAssertEqual(model.end, "2027-03-07")
        XCTAssertEqual(model.title, "金沢の旅")
        XCTAssertTrue(model.resumed)
    }

    /// 同じ端末のほかの人には見えない。場所を全部外したら続きは残らない
    func testKeptPerPersonAndEmptyIsRemoved() {
        let store = TripCreateDraftStore(defaults: suite())
        store.save(edited().draft, for: "me")
        XCTAssertNil(store.load(for: "other"))
        store.save(TripCreateModel().draft, for: "other")
        XCTAssertNotNil(store.load(for: "me"), "ほかの人の操作で消えた")
        store.save(TripCreateModel().draft, for: "me")
        XCTAssertNil(store.load(for: "me"))
    }

    /// 出発の日が過ぎていたら日付だけ外す。今日の出発は残す
    func testPastDatesAreDropped() throws {
        let draft = edited().draft
        let late = try XCTUnwrap(draft.resumable(today: "2027-03-07"))
        XCTAssertNil(late.start)
        XCTAssertNil(late.end)
        XCTAssertEqual(late.spots.count, 2)
        XCTAssertEqual(draft.resumable(today: "2027-03-06")?.start, "2027-03-06")
        XCTAssertNil(TripCreateModel().draft.resumable(today: "2026-12-22"), "場所が無い続きは出さない")
    }

    /// 「最初から選ぶ」は全部外し、元に戻すと元のまま
    func testStartOverAndUndo() {
        let model = TripCreateModel()
        model.resume(edited().draft)
        model.remember(place("c", name: "足しただけ"))
        let before = model.draft
        model.startOver()
        XCTAssertEqual(model.draft, TripCreateModel().draft)
        XCTAssertTrue(model.found.isEmpty)
        XCTAssertFalse(model.resumed)
        model.resume(before)
        XCTAssertEqual(model.draft, before)
    }

    /// 退会した人の分だけ消える
    func testRemovedWithTheAccount() throws {
        let defaults = suite()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = TripCreateDraftStore(defaults: defaults)
        for id in ["gone", "stays"] { store.save(edited().draft, for: id) }
        AccountLocalData.remove(userId: "gone", username: nil, defaults: defaults, draftDirectory: dir)
        XCTAssertNil(store.load(for: "gone"))
        XCTAssertNotNil(store.load(for: "stays"))
    }

    /// 続きを使うのは「旅行プランを作る」をふつうに開く所だけ（場所や旅を渡す入口に混ざらない）
    func testOnlyThePlainEntryKeepsADraft() throws {
        let users = try AppSources.swiftFiles().filter { $0.text.contains("draftOwner: auth.userId") }.map(\.path)
        XCTAssertEqual(users, ["Features/Trips/TripPlansView.swift"])
    }
}
