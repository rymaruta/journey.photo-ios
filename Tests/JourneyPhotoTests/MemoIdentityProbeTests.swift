import XCTest
@testable import JourneyPhoto
#if os(iOS)
import SwiftUI
import UIKit

/// 測り用の枝だけ: `@State` の初めの値に参照型を置くと、親の描き直しのたびに子の body まで走り直すか（合否なし）
final class MemoIdentityProbeTests: XCTestCase {

    @MainActor private final class Tick: ObservableObject { @Published var n = 0 }
    @MainActor private final class Bodies { var plain = 0, state = 0, object = 0 }
    private final class Box: ObservableObject { let memo = DerivedMemo<Int, Int>() }

    private struct Plain: View {
        let value: String
        let bodies: Bodies
        var body: some View { let _ = bodies.plain += 1; Text(value) }
    }
    private struct WithState: View {
        let value: String
        let bodies: Bodies
        @State private var memo = DerivedMemo<Int, Int>()
        var body: some View { let _ = bodies.state += 1; Text("\(value)\(memo.value(for: 1) { 1 })") }
    }
    private struct WithObject: View {
        let value: String
        let bodies: Bodies
        @StateObject private var box = Box()
        var body: some View { let _ = bodies.object += 1; Text("\(value)\(box.memo.value(for: 1) { 1 })") }
    }
    private struct Parent: View {
        @ObservedObject var tick: Tick
        let bodies: Bodies
        var body: some View {
            VStack {
                Text("\(tick.n)")
                Plain(value: "a", bodies: bodies)
                WithState(value: "a", bodies: bodies)
                WithObject(value: "a", bodies: bodies)
            }
        }
    }

    @MainActor
    func testParentRedrawsReachTheChild() async throws {
        let tick = Tick(), bodies = Bodies()
        let host = UIHostingController(rootView: Parent(tick: tick, bodies: bodies))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.rootViewController = host
        window.isHidden = false
        host.view.layoutIfNeeded()
        try await Task.sleep(nanoseconds: 300_000_000)
        let first = (bodies.plain, bodies.state, bodies.object)
        for _ in 0..<20 {
            tick.n += 1
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        print("measured [memoIdentity] 初め plain=\(first.0) state=\(first.1) object=\(first.2) 親を20回描き直した後 "
              + "plain=\(bodies.plain) state=\(bodies.state) object=\(bodies.object)")
        XCTAssertGreaterThan(bodies.plain, 0)
        window.isHidden = true
    }
}
#endif
