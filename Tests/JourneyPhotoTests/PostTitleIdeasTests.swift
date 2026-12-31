import XCTest
@testable import JourneyPhoto

/// 端末の AI が使えない機種の題の候補（2026-12-19 板「最高の案」の案4・`PostTitleIdeas`）
final class PostTitleIdeasTests: XCTestCase {

    private func input(place: String = "", spot: String? = nil, day: String? = nil, hour: Int? = nil,
                       labels: [String] = []) -> PostSuggest.Input {
        var input = PostSuggest.Input()
        input.place = place
        input.spotName = spot
        input.takenOn = day
        input.takenHour = hour
        input.labels = labels
        return input
    }

    /// 板 40h の形: 場所に写っているもの、時刻、季節をはめた3つ
    func testPlaceWithSubjectTimeAndSeason() {
        let titles = PostTitleIdeas.titles(input(place: "高屋神社, 香川県観音寺市", day: "2026-11-03", hour: 6,
                                                 labels: ["cloudy", "sky"]))
        XCTAssertEqual(titles, ["高屋神社の雲", "朝の高屋神社", "秋の高屋神社"])
    }

    /// 結んだ観光スポットの名前を撮影地より先に使う
    func testSpotNameComesFirst() {
        XCTAssertEqual(PostTitleIdeas.placeName(spotName: "兼六園", place: "石川県金沢市"), "兼六園")
        XCTAssertEqual(PostTitleIdeas.placeName(spotName: nil, place: "角島大橋、山口県"), "角島大橋")
        // 長すぎる名前は題に入れない
        XCTAssertNil(PostTitleIdeas.placeName(spotName: nil, place: "とてもとても長い名前の撮影地の名前です"))
        // 候補から入る字（「名前（市 県）」）は、名前だけ。長くて題が出ない、括弧ごと題に入る、のどちらにもしない
        XCTAssertEqual(PostTitleIdeas.placeName(spotName: nil, place: "富士吉田市（山梨県）"), "富士吉田市")
        XCTAssertEqual(PostTitleIdeas.placeName(spotName: nil, place: "新倉山浅間公園（富士吉田市 山梨県）"), "新倉山浅間公園")
        XCTAssertEqual(PostTitleIdeas.placeName(spotName: nil, place: "パリ（フランス）"), "パリ")
    }

    /// 🔴 **作り話をしない。** 表に無い分類の語は使わない。場所の名前に入っている語は重ねない
    func testUnknownLabelsAreNotUsed() {
        XCTAssertEqual(PostTitleIdeas.subjects(["structure", "outdoor", "mountain", "volcano"]), ["山"])
        let titles = PostTitleIdeas.titles(input(place: "伏見稲荷神社", labels: ["shrine", "structure"]))
        XCTAssertEqual(titles, [], "「伏見稲荷神社の神社」や分からない語を出している")
    }

    /// 材料が無ければ出さない。場所が無くても、写っているものと時刻・季節があれば作る
    func testWithoutPlace() {
        XCTAssertEqual(PostTitleIdeas.titles(input()), [])
        XCTAssertEqual(PostTitleIdeas.titles(input(place: "兼六園")), [], "場所だけでは型にはまらない")
        XCTAssertEqual(PostTitleIdeas.titles(input(day: "2026-01-10", hour: 21, labels: ["snow", "night_sky"])),
                       ["夜の雪", "冬の雪", "雪と夜空"])
    }

    /// 言葉の決まり（中黒、長さ）は AI の候補と同じ整え方を通す
    func testHouseWordingApplies() {
        let titles = PostTitleIdeas.titles(input(place: "金沢・ひがし茶屋街", hour: 17))
        XCTAssertEqual(titles, ["夕方の金沢、ひがし茶屋街"])
        XCTAssertFalse(titles.contains { $0.contains("・") })
    }

    /// 題に直に入れる分類は、AI の材料より厳しい確からしさだけ
    func testLabelConfidenceIsStricterThanAI() {
        XCTAssertGreaterThan(PostTitleIdeas.labelConfidence, PostSuggest.labelConfidence)
    }
}
