import SwiftUI

/// 時計（とバー）の裏に敷く黒のぼかし。マイページ・人のページ・写真の詳細で使う。
///
/// どれも上のバーの地を出さない（マイページは隠す・人のページと写真の詳細は透かす）ので、
/// 流した写真が時計・電池の字や戻る・「…」の真下を通って読めなくなる
/// （マイページで一度踏んだ）。`topInset` は置いた場所の安全域の高さ——
/// GeometryReader の原点は安全域の下なので、その分だけ上へずらして画面の上端から敷く。
/// 押す操作は下へ通す
///
/// **`covered`（2026-10-21 判断・run 609 の 15・33・確かめ役の見直し）**: マイページ・人のページは、
/// **下へ送って中身が時計の下に入ったときだけ**、時計の帯の下を黒 100% にする（`ScrolledUnderClock`）。
/// 0.7 のぼかしでは、送った格子や札が時計の真下に透けて「潜って」見えた。
/// 開いたまま（カバーが上端にある）はいつものぼかし——いつも黒で塗ると、カバー写真の上の端が隠れる（写真が主役）
struct TopBarScrim: View {

    let topInset: CGFloat
    var covered = false
    /// 塗りの段を決めて渡す（開いた一冊の状態バーの陰・札 #859）。nil なら `stops(topInset:covered:)`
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

extension View {
    /// 上の端の、系統の送りの端の効果（iOS 26 のぼかしの帯）を出さない。時計の裏はこの画面が `TopBarScrim` で塗る。
    ///
    /// 2026-12-11 判断（札 #875・Mac run 2387、2399、2400 の数）: マイページで上のバーを隠し、カバーが無いとき、
    /// 縦の送りの中に名前の無い入れ物が2つ、画面の上端から高さ 102（時計の帯 62 の下 40 まで）で残り、
    /// 下へ送って上に留めた区分の札（y 62〜118）の上半分に重なって、札が押せないと判定された（`isHittable` が偽。
    /// main でも同じ）。帯はこの画面では要らない（時計の裏は `TopBarScrim` が黒で塗る）ので、出さない
    @ViewBuilder
    func hidesSystemTopScrollEdge() -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            self.scrollEdgeEffectHidden(true, for: .top)
        } else {
            self
        }
    }
}
