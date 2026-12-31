import SwiftUI

/// 時計（とバー）の裏に敷く黒のぼかし。流した写真が時計・電池の字や戻る・「…」の真下を通っても読めるように。
/// `topInset` は置いた場所の安全域の高さ（その分だけ上へずらして画面の上端から敷く）。押す操作は下へ通す。
///
/// **`covered`**: マイページ・人のページは、**下へ送って中身が時計の下に入ったときだけ**黒 100% にする（`ScrolledUnderClock`）。
/// いつも黒で塗ると、カバー写真の上の端が隠れる
struct TopBarScrim: View {

    let topInset: CGFloat
    var covered = false
    /// 塗りの段を決めて渡す（開いた一冊の状態バーの陰）。nil なら `stops(topInset:covered:)`
    var shade: [(location: Double, opacity: Double)]? = nil
    /// 時計の帯の下で消えていく長さ
    var fade: CGFloat = TopBarScrim.fade

    /// 黒の帯の下で消えていく長さ
    static let fade: CGFloat = 16

    /// 塗りの段（上端からの割合と黒の濃さ）。`covered` は時計の帯の下端まで黒 100%
    static func stops(topInset: CGFloat, covered: Bool) -> [(location: CGFloat, opacity: Double)] {
        guard covered else { return [(0, 0.7), (1, 0)] }
        let height = topInset + fade
        let bandEnd = height > 0 ? topInset / height : 0
        return [(0, 1), (bandEnd, 1), (1, 0)]
    }

    var body: some View {
        LinearGradient(stops: (shade.map { $0.map { (CGFloat($0.location), $0.opacity) } }
                                ?? Self.stops(topInset: topInset, covered: covered)).map {
                           Gradient.Stop(color: Color.black.opacity($0.1), location: $0.0)
                       },
                       startPoint: .top, endPoint: .bottom)
            .frame(height: topInset + fade)
            .offset(y: -topInset)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 中身が時計の下に入ったか（ScrollView の中身の上端が、上へ `threshold` より多く送られたか）
enum ScrolledUnderClock {
    /// 送った量がこれを超えたら「入った」（少し触れただけでは塗り替えない）
    static let threshold: CGFloat = 8

    static func covered(contentMinY: CGFloat) -> Bool {
        contentMinY < -threshold
    }
}
