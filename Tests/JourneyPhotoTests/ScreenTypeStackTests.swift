import XCTest
@testable import JourneyPhoto

/// **部品の多い画面の、型の入れ子の深さ**（2026-12-25・TestFlight 1.6.8 の実機で写真の詳細が落ちた件・札 #1068）。
///
/// 落ちた記録は `EXC_BAD_ACCESS (SIGSEGV)` でスタックの使い切り。撮影地の行（`PhotoDetailView.placeRow`）の
/// `__swift_instantiateConcreteTypeFromMangledNameV2` から上の 84 段が、型の名前の解読だった
/// （起動の画面・ストーリーの画面と同じ形。`RootViewTypeStackTests`・`StoryViewTypeDepthTests`）。
/// 1.6.8 で撮影地の行を写真の裾から題の下へ移し、行の部品と階層が1段ずつ深くなっていた。
/// 直す前の `body` の深さは、写真の詳細 106・マイページ 102・ストーリーを作る画面 100。
///
/// 直しは、画面を段に分けて頭を型の境目（`viewTypeBoundary`）で切ったこと。ここでは段と部品ごとの型の深さを測る。
/// ホームとログインは、落ちる前に切った（札 #1074）。ホームは、直に並ぶ札や段（上の札、ストーリーの列、フィードなど）の
/// `body` も深かったので、部品の段も一緒に並べている。
/// 型の名前は本物の SwiftUI でないと意味が無いので、上限は Mac の模擬機だけで見る
@MainActor
final class ScreenTypeStackTests: XCTestCase {

    private var screens: [(name: String, segments: [(name: String, type: Any.Type)])] {
        [("PhotoDetailView", PhotoDetailView.typeSegments()),
         ("MyPageView", MyPageView.typeSegments()),
         ("StoryComposerView", StoryComposerView.typeSegments()),
         ("GalleryView", GalleryView.typeSegments()),
         ("SignInView", SignInView.typeSegments())]
    }

    /// 段と部品を全部並べている（名前が重ならない）
    func testSegmentsAreListed() async {
        for screen in screens {
            let names = screen.segments.map(\.name)
            XCTAssertEqual(Set(names).count, names.count, screen.name)
            XCTAssertGreaterThan(names.count, 25, screen.name)
        }
    }

    /// いちばん深い所までの型の名前を、外から順に並べる（上限を超えたとき、どこを切ればよいかを読むため）
    static func deepestPath(of name: String) -> String {
        var path: [String] = []
        var deepest: [String] = []
        var word = ""
        var previous: Character = " "
        for ch in name {
            if ch == "<" || ch == "(" {
                path.append(word.isEmpty ? String(ch) : word)
                word = ""
                if path.count > deepest.count { deepest = path }
            } else if (ch == ">" && previous != "-") || ch == ")" {
                if !path.isEmpty { path.removeLast() }
                word = ""
            } else if ch == "," || ch == " " {
                word = ""
            } else {
                word.append(ch)
            }
            previous = ch
        }
        return deepest.joined(separator: " > ")
    }

    func testDeepestPathNamesTheDeepPart() async {
        let name = "A.Mod<A.Stack<(A.Text, A.Button<A.Label<A.Text>>)>, A.Pad<A.Font>>"
        let path = Self.deepestPath(of: name)
        XCTAssertEqual(path, "A.Mod > A.Stack > ( > A.Button > A.Label")
        XCTAssertEqual(path.components(separatedBy: " > ").count, ViewTypeDepth.depth(of: name))
    }

    #if os(iOS)
    /// **どの段も上限以下**（起動の画面と同じ 24）。超えたら、その段の中に境目（`viewTypeBoundary`）を足す
    func testScreenSegmentsStayShallow() async {
        for screen in screens {
            for segment in screen.segments {
                let name = String(reflecting: segment.type)
                let depth = ViewTypeDepth.depth(of: name)
                print("measured screenTypeStack view=\(screen.name) part=\(segment.name) depth=\(depth) "
                      + "bytes=\(TypeStackProbe.decodeBytes(segment.type)) length=\(name.count)")
                XCTAssertLessThanOrEqual(depth, RootViewTypeStackTests.depthLimit,
                                         "\(screen.name).\(segment.name): \(Self.deepestPath(of: name))")
            }
        }
    }
    #endif
}
