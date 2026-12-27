import SwiftUI

/// 画面の下に一瞬だけ出る知らせ。**Web の `Toast` と同じ役目。**
///
/// うまくいった操作を**何も言わない**のをやめる。いいね・ブロック・
/// コピーのように画面がほとんど変わらない操作は、押せたのかどうかが
/// 分からない。
/// 知らせを画面の下に置く入れ物（`RootView` の上に重ねる）。`keepClearAbove` を読むのはここだけにして、
/// 知らせが出る・消えるときに描き直すのをこの部品にとどめる（2026-12-13・軽量化。前は RootView が見張っていた）
struct ToastOverlayHost: View {
    @EnvironmentObject private var toasts: ToastCenter

    var body: some View {
        GeometryReader { geo in
            ToastOverlay()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, ToastPlacement.bottomPadding(containerMaxY: geo.frame(in: .global).maxY,
                                                               keepClearAbove: toasts.keepClearAbove))
        }
    }
}

private struct TabMovesReachableKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// ここから下の札や投稿の画面へ移って、行き先が見えるか。ストーリーの上のシートなど、行き先が裏に隠れる所では偽
    /// （`sheetToasts(tabMoves: false)` が配る）。空の画面のボタンはこれを見て、押しても何も起きないボタンを出さない
    var tabMovesReachable: Bool {
        get { self[TabMovesReachableKey.self] }
        set { self[TabMovesReachableKey.self] = newValue }
    }
}

extension View {
    /// 会話を開くシート（受信箱、お知らせ、ストーリーの会話）の知らせ。アプリの根の知らせはシートの下に隠れるので、ここに重ねる。
    /// **`NavigationStack` の外側に付ける**（2026-12-26）。中の根の画面に付けると、その上に積んだ画面（会話から開いた
    /// 観光スポットなど）に隠れ、「行きたい」の失敗の訳も「元に戻す」も見えなかった
    ///
    /// `tabMoves: false` … ストーリーの上に出るシートなど、下の札を替えても行き先が見えない所（`Message.offersAction`）
    /// `bottom` … 下から空ける高さ（下の帯が高い画面だけ替える）。`top` なら上に出し、この高さは使わない
    ///
    /// 知らせの「見る」と、中の画面の「写真を投稿する」は同じ環境の値（`tabMovesReachable`）を見る（2026-12-27。
    /// 知らせにだけ伝えて中の画面に伝え忘れ、押しても投稿へ行けないボタンが6画面に残っていた）
    func sheetToasts(tabMoves: Bool = true, top: Bool = false,
                     bottom: CGFloat = ToastPlacement.aboveSheetBar) -> some View {
        overlay(alignment: top ? .top : .bottom) { ToastOverlay().padding(.bottom, top ? 0 : bottom) }
            .environment(\.tabMovesReachable, tabMoves)
    }
}

struct ToastOverlay: View {
    /// 下の札を替える一手（「見る」）を出すか。値は置いた側（`sheetToasts`）が配る
    @Environment(\.tabMovesReachable) private var tabMovesReachable

    @EnvironmentObject private var toasts: ToastCenter

    var body: some View {
        if let message = toasts.current {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: Self.symbol(message.kind))
                    if let detail = message.detail {
                        // 2行の知らせ（札 #710 の案1・7）: 1行目は太い字、2行目は小さな字。ガラスの上なので白の濃淡で分ける
                        VStack(alignment: .leading, spacing: 1) {
                            Text(message.text)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                            Text(detail)
                                .font(JPFont.caption)
                                .foregroundStyle(WebTheme.muted)
                                .lineLimit(2)
                        }
                    } else {
                        Text(message.text)
                            .font(.subheadline)
                            .lineLimit(2)
                    }
                    // 「取り消す」（2026-11-12 判断）。ガラスの上なので白の字（真鍮はガラスの上に置かない）・当たり 44
                    if let undo = toasts.undo {
                        Button { Task { await toasts.performUndo() } } label: {
                            Text(undo.title)
                                .font(.subheadline.weight(.semibold))
                                .underline()
                                .padding(.horizontal, 6)
                                .frame(minHeight: WebTheme.minTapTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("toast.undo")
                    } else if let title = message.actionTitle, let action = message.action,
                              message.offersAction(tabMoves: tabMovesReachable) {
                        // 押せる一手（1.1.83「カードにする」）。当たりは 44
                        // 1.1.84 のまとめ: 「取り消す」と同じ所に置く（1つの知らせにはどちらか1つ・`ToastCenter.show`）
                        Button {
                            toasts.dismiss()
                            action()
                        } label: {
                            Text(title)
                                .font(.subheadline.weight(.semibold))
                                .underline()
                                .frame(minHeight: WebTheme.minTapTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("toast.action")
                        // 2つ目の一手（札 #630: 「新規登録」の隣の「ログイン」）。下線なし・ふつうの太さで控えめに。当たり 44
                        if let second = message.secondaryTitle, let secondAction = message.secondaryAction {
                            Button {
                                toasts.dismiss()
                                secondAction()
                            } label: {
                                Text(second)
                                    .font(.subheadline)
                                    .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("toast.secondaryAction")
                        }
                    }
                }
                // 投稿の知らせに足すその県の写真の列（頁32 下の案8・`ToastCenter.attach`）。足したら角の丸い札に広がる
                if let shelf = message.shelf {
                    PostedShelfRow(shelf: shelf)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .foregroundStyle(WebTheme.foreground)
            .padding(.horizontal, 14)
            .padding(.vertical, toasts.undo == nil ? 10 : 0)
            .background(.ultraThinMaterial, in: Self.shape(message))
            .overlay(Self.shape(message).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: message.shelf)
            .shadow(radius: 10)
            .padding(.horizontal, 24)
            // **押したら消せる。** 読み終わった人を3秒待たせない
            .onTapGesture { if toasts.undo == nil { toasts.dismiss() } }
            .transition(.opacity)
            .id(message.id)
            // 子の「取り消す」の目印を消さないよう、入れ物の要素にしてから名前を付ける
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("toast")
        }
    }

    /// 知らせの印。案内（`info`）に成功の ✓ や失敗の △ を付けない
    /// 知らせの形。ふつうは丸い帯、列を足したら角の丸い札（半径 22。高さの半分より大きい角は帯の形に丸まる）
    static func shape(_ message: ToastCenter.Message) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: message.shelf == nil ? 999 : 22, style: .continuous)
    }

    nonisolated static func symbol(_ kind: ToastCenter.Message.Kind) -> String {
        switch kind {
        case .success: return "checkmark.circle.fill"
        case .failure: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }
}
