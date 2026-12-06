import SwiftUI

/// シートの「閉じる」。**シートの一番上の画面の `toolbar` の左上（`cancellationAction`）に置く。**
///
/// 置き忘れると、閉じる手段が「下へ払う」だけになる。払えることに
/// 気づかない人には「開いたら閉じられない」画面に見える（2026-09-25 に
/// owner がお知らせとストーリーで踏んだ）:
///
///     .toolbar {
///         ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
///     }
///
/// 🔴 **下の高さ（`jpSheetDetents` の `.medium`・`.fraction`・`.height`）のシートは、バーに置かずに `jpSheetHeader`**
/// （中身の見出しの行のガラスの「閉じる」・札 #779）。バーの項目は縮んで 44pt を割る（Mac run 1967: 34.7pt）。
///
/// 🔴 **閉じるは左上・右上は決める操作だけ（2026-11-13 owner 承認・#187）。** 前は右上のガラスの「閉じる」・
/// 左上の ×・右上の ×・真鍮や白の字だけの「閉じる」が画面ごとにばらばらだった。右上は「保存」「投稿する」など
/// 決める操作だけに空ける。上のバーが無いシート（見出しを中身に置く札・トランクの舞台）は、見出しの行の
/// **左端**に `SheetCloseButton(onContent: true)` を置く——バーの「閉じる」と同じ字・同じガラス（板の
/// 「ガラス」= 黒 55%＋ぼかし＋白 10% の縁・`jpGlass`）。固定は `SheetClosePlacementTests`。
///
/// `ViewModifier` にしないのは `Shims/` の模型が持っていないため
/// （`WebTheme.webScreen` と同じ理由）。
struct SheetCloseButton: View {

    /// 上のバーの外（中身の見出しの行）に置くとき true。バーの中は系統がガラスにするので、外だけ自分で付ける
    var onContent: Bool = false
    /// 閉じ方が `dismiss` でない札（親の状態を空けて閉じる・行った県の札）だけ渡す
    var action: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if onContent {
            Button(action: close) {
                Text(Labels.Common.close)
                    .font(.body)
                    .foregroundStyle(WebTheme.foreground)
                    .padding(.horizontal, JPSpace.s)
                    .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                    .jpGlass(in: Capsule())
                    // 見出しの行の左端＝シートの左上の角。当たりは角の側へ 60pt 四方まで（`CornerTapArea`・2026-11-14）。
                    // 見た目のガラスは 44 のまま。下の高さのシートで縮んでも当たりは 57pt ある（Mac run 1907・札 #768）
                    .cornerTapArea(.topLeading)
            }
            .buttonStyle(.plain)
        } else {
            // バーの中は系統の形のまま（iOS 26 はガラス）。当たりは 44pt（板の決まり）——
            // 近くの写真の「閉じる」が前からこの形でバーに置き、UI テストで 44pt を確かめていた。
            // 🔴 バーの項目の高さは系統が決める: 下の高さのシートでは 46 で組んでも、画面の上で 34.7pt（36 × 0.9636）だった
            // （Mac run 1967・札 #768）。ここで枠を広げても効かないので 44 のまま。**下の高さのシートはバーに置かず、
            // `jpSheetHeader`（中身の見出しの行のガラスの「閉じる」）を使う**（札 #779）
            Button(action: close) {
                Text(Labels.Common.close)
                    .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
            }
        }
    }

    private func close() {
        if let action { action() } else { dismiss() }
    }
}

/// **下の高さに開くシートの見出しの行**（札 #779・2026-12-06 判断）。左端にガラスの「閉じる」、続けて題、右端に決める操作。
///
/// 下の高さ（`jpSheetDetents` の `.medium`・`.fraction`・`.height`）のシートは、組んだ寸法の 0.9636 倍に縮んで描かれる（札 #768）。
/// 上のバーに置いた「閉じる」は高さを iOS が決めるので広げられず、画面の上で 34.7pt だった（Mac run 1967）。
/// 中身の見出しの行に置いたガラスの「閉じる」は当たりが角へ 60pt 四方まで広がり、縮んでも 57.8pt ある（Mac run 1907）。
/// 板の Components の「シート」の決まり（左上のガラスの「閉じる」・右上は決める操作だけ）のまま、置き場だけをバーから中身へ移す。
///
/// 上のバーは隠す（`toolbar(.hidden, for: .navigationBar)`）。シートの中で先へ進んだ画面は、ふつうのバー（戻る）のまま
struct SheetHeaderBar<Title: View, Trailing: View>: View {
    var closeAction: (() -> Void)? = nil
    var closeIdentifier: String? = nil
    var closeDisabled = false
    let title: Title
    let trailing: Trailing

    var body: some View {
        HStack(spacing: JPSpace.s) {
            SheetCloseButton(onContent: true, action: closeAction)
                .disabled(closeDisabled)
                .accessibilityIdentifier(closeIdentifier ?? SheetHeaderBar.defaultCloseIdentifier)
            title
            Spacer(minLength: 0)
            trailing
        }
        .padding(.leading, JPSpace.s)
        .padding(.trailing, JPSpace.l)
        .padding(.top, JPSpace.s)
        .padding(.bottom, JPSpace.xs)
    }
}

extension SheetHeaderBar {
    /// 識別子を渡さなかったときの「閉じる」の識別子（UI テストが下の高さのシートの「閉じる」を名指しする）
    nonisolated static var defaultCloseIdentifier: String { "sheet.close" }
}

extension View {

    /// **下の高さに開くシートの見出しの行**（`SheetHeaderBar`・札 #779）。題は明朝の見出し。
    /// 題を中身の側で出しているシート（区間・替える候補）は `title` を渡さず、「閉じる」だけの行にする
    /// - Parameters:
    ///   - background: 行の地（中身を上へ送ったとき、行の下に透けないようシートの地と同じ色にする）
    func jpSheetHeader(_ title: String? = nil, closeAction: (() -> Void)? = nil, closeIdentifier: String? = nil,
                       closeDisabled: Bool = false, background: Color = WebTheme.background) -> some View {
        jpSheetHeader(title, closeAction: closeAction, closeIdentifier: closeIdentifier, closeDisabled: closeDisabled,
                      background: background) {
            EmptyView()
        }
    }

    /// 題の文字と、右端の操作（前の会話の「すべて消す」）を渡す形
    func jpSheetHeader<Trailing: View>(_ title: String?, closeAction: (() -> Void)? = nil, closeIdentifier: String? = nil,
                                       closeDisabled: Bool = false, background: Color = WebTheme.background,
                                       @ViewBuilder trailing: () -> Trailing) -> some View {
        jpSheetHeader(closeAction: closeAction, closeIdentifier: closeIdentifier, closeDisabled: closeDisabled,
                      background: background) {
            if let title {
                Text(title)
                    .font(JPFont.cardTitle)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
        } trailing: {
            trailing()
        }
    }

    /// 題の形を自分で渡す形（返信の「返信 3」）
    func jpSheetHeader<Title: View, Trailing: View>(closeAction: (() -> Void)? = nil, closeIdentifier: String? = nil,
                                                    closeDisabled: Bool = false, background: Color = WebTheme.background,
                                                    @ViewBuilder title: () -> Title,
                                                    @ViewBuilder trailing: () -> Trailing) -> some View {
        let bar = SheetHeaderBar(closeAction: closeAction, closeIdentifier: closeIdentifier, closeDisabled: closeDisabled,
                                 title: title(), trailing: trailing())
        return self
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                bar.background(background)
            }
    }
}
