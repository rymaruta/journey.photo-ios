import SwiftUI

/// **下の高さに開くシートの中の当たり**（札 #768・2026-11-30 判断）。
///
/// `.presentationDetents([.medium, .large])` などで下の高さ（中・割合・高さの指定）に開いたシートは、iOS 26 の浮いた形で
/// **組んだ寸法の 0.9636 倍に縮んで描かれる**（Mac run 1911: 100pt の物差しが 96.36pt、44pt で組んだ当たりが 42.4pt）。
/// 指で押せる範囲は描かれた大きさで決まるので、44pt ちょうどで組むと板の「押せるものは 44pt」を割る。
/// アプリのコードに縮める指定は無い（iOS の動きと見ている・確かめていない）。
///
/// だから**下の高さのシートは `jpSheetDetents` で開き**、中の押せる部品は環境の `jpTapTarget`（46pt）で当たりを組む。
/// 46 × 0.9636 = 44.3 で、縮んでも 44pt を割らない。**見た目の大きさは板のまま**で、当たりだけ広げる
/// （`webTappable`・共通のボタンの面が環境の値を読む）。シートの外では 44 のまま。
/// 上のバーの項目（バーの「閉じる」）の高さは系統が決め、ここでは広げられない（Mac run 1967: 34.7pt・札 #768 の残り）。
/// 主なボタンは前から 50pt（`JPHeight.primaryButton`・`JPOutlineSize.confirm`）で、縮んでも 48 ある。
enum JPSheetTap {
    /// 浮いたシートの縮み（Mac run 1911 の物差し）
    nonisolated static let floatingScale: CGFloat = 0.9636
    /// 下の高さのシートの中の当たり（縮んでも 44pt を割らない）
    nonisolated static let target: CGFloat = 46
    /// 縮んだあとに 44pt を保てているか（UI テストの下限 43.5 と同じ考え）
    nonisolated static func holdsMinimum(_ side: CGFloat) -> Bool {
        side * floatingScale >= WebTheme.minTapTarget
    }
}

/// 押せる部品の当たりの一辺。既定は 44（`WebTheme.minTapTarget`）、下の高さのシートの中は 46（`jpSheetDetents`）
struct JPTapTargetKey: EnvironmentKey {
    static let defaultValue: CGFloat = WebTheme.minTapTarget
}

extension EnvironmentValues {
    var jpTapTarget: CGFloat {
        get { self[JPTapTargetKey.self] }
        set { self[JPTapTargetKey.self] = newValue }
    }
}

extension View {

    /// **下の高さ（`.medium`・`.fraction`・`.height`）に開くシート**の `presentationDetents`。
    /// 中の当たりを 46pt にする（`JPSheetTap`）。`.large` だけのシートは縮まないので、ふつうの `presentationDetents` のまま
    func jpSheetDetents(_ detents: Set<PresentationDetent>) -> some View {
        self
            .environment(\.jpTapTarget, JPSheetTap.target)
            .presentationDetents(detents)
    }

    /// `jpSheetDetents` の、今の高さを持つ形（先の画面を開いたら全部の高さにする・`MapWishlistSheet`）
    func jpSheetDetents(_ detents: Set<PresentationDetent>, selection: Binding<PresentationDetent>) -> some View {
        self
            .environment(\.jpTapTarget, JPSheetTap.target)
            .presentationDetents(detents, selection: selection)
    }
}

/// 当たりの枠。**見た目は変えず**、環境の `jpTapTarget` まで枠を広げて四角で押せるようにする（`webTappable` の中身）。
///
/// `ViewModifier` にしないのは `Shims/` の模型が持っていないため（`WebTheme.webScreen` と同じ理由）
struct JPTapFrame<Content: View>: View {
    let content: Content
    /// 幅も当たりの一辺にするか（行や幅いっぱいのボタンは高さだけ）
    var width: Bool
    var alignment: Alignment

    @Environment(\.jpTapTarget) private var target

    var body: some View {
        content
            .frame(minWidth: width ? target : nil, minHeight: target, alignment: alignment)
            .contentShape(Rectangle())
    }
}
