import XCTest
@testable import JourneyPhoto

/// **写真の詳細（`PhotoDetailView`）の型の入れ子の深さ**（2026-12-25・TestFlight 1.6.8 の実機で落ちた件）。
///
/// 落ちた記録は `EXC_BAD_ACCESS (SIGSEGV)` でスタックの使い切り。撮影地の行（`placeRow`）の
/// `__swift_instantiateConcreteTypeFromMangledNameV2` から上の 84 段が、型の名前の解読だった
/// （起動の画面・ストーリーの画面と同じ形。`RootViewTypeStackTests`・`StoryViewTypeDepthTests`）。
/// 1.6.8 で撮影地の行を写真の裾から題の下へ移し、行の部品と階層が1段ずつ深くなっていた。直す前の `body` の深さは 106。
///
/// 直しは、画面を段に分けて頭を型の境目（`viewTypeBoundary`）で切ったこと。ここでは段と部品ごとの型の深さを測る。
/// 型の名前は本物の SwiftUI でないと意味が無いので、上限は Mac の模擬機だけで見る
@MainActor
final class PhotoDetailTypeStackTests: XCTestCase {

    /// 段と部品を全部並べている（名前が重ならない）
    func testSegmentsAreListed() async {
        let names = PhotoDetailView.typeSegments().map(\.name)
        XCTAssertEqual(Set(names).count, names.count)
        XCTAssertTrue(Set(["body", "placeRow", "details", "screenBody", "commentRow"]).isSubset(of: names))
    }

    #if os(iOS)
    /// **どの段も上限以下**（起動の画面と同じ 24）。超えたら、その段の中に境目（`viewTypeBoundary`）を足す
    func testPhotoDetailSegmentsStayShallow() async {
        for segment in PhotoDetailView.typeSegments() {
            let name = String(reflecting: segment.type)
            let depth = ViewTypeDepth.depth(of: name)
            print("measured photoDetailTypeStack part=\(segment.name) depth=\(depth) "
                  + "bytes=\(TypeStackProbe.decodeBytes(segment.type)) length=\(name.count)")
            XCTAssertLessThanOrEqual(depth, RootViewTypeStackTests.depthLimit, "\(segment.name): \(name.prefix(600))")
        }
    }
    #endif
}
