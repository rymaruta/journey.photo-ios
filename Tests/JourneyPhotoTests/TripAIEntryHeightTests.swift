// 本物の SwiftUI で大きさを測るので iOS（Mac の模擬機）だけ。Linux の模型（Shims）には UIHostingController が無い
#if canImport(SwiftUI) && canImport(UIKit) && os(iOS)
import SwiftUI
import UIKit
import XCTest
@testable import JourneyPhoto

/// 「AI で作る」の段は、作っている間、読めなかったとき、カードが出たあとで同じ高さ（下の一覧を動かさない・2026-12-27 札 #1099）
@MainActor
final class TripAIEntryHeightTests: XCTestCase {

    private func height(_ cards: TripAIEntryCards, size: DynamicTypeSize) -> CGFloat {
        let environment = AppEnvironment(tokenProvider: StubTokenProvider(token: "t"))
        let view = TripAIEntrySection(cards: cards, remaining: nil, start: { _ in }, ask: {}, pickYourself: {}, retry: {})
            .environmentObject(environment)
            .dynamicTypeSize(size)
        return UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 358, height: 4000)).height
    }

    func testHeightStaysWhileLoadingAndAfterFailure() {
        let ask = TripAIAsk(place: "金沢", prefectures: ["石川県"], cities: [], days: 2, preference: nil)
        let made = [TripAISuggestion(kind: .season, ask: ask, title: "石川　1泊2日", subtitle: L("冬の案内がある所", "Places with winter notes"), photoSpots: [])]
        // 行きたい場所のカード（いちばん長い文）も、2行に折り返して骨組みより高くならない
        let lines = TripAISuggestion.wishlistSubtitles(count: 12, season: L("冬", "Winter"))
        let wished = [TripAISuggestion(kind: .wishlist, ask: ask, title: "金沢　1泊2日", subtitle: lines[0],
                                       shorterSubtitles: Array(lines.dropFirst()), photoSpots: [])]
        for size in [DynamicTypeSize.large, .xxxLarge] {
            XCTAssertEqual(height(.ready(wished), size: size), height(.loading(count: 1), size: size), accuracy: 1, "\(size)")
            let ready = height(.ready(made), size: size)
            XCTAssertEqual(height(.loading(count: 1), size: size), ready, accuracy: 1, "\(size)")
            XCTAssertEqual(height(.failed(count: 1), size: size), ready, accuracy: 1, "\(size)")
            XCTAssertLessThan(height(.ready([]), size: size), ready, "\(size)")
        }
    }
}
#endif
