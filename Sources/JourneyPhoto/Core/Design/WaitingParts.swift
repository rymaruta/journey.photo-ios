import SwiftUI

/// 主ボタンの字。送っている間は字の左に輪を足す（板 Components「進行中 言葉は替えず輪を前に足す」。何を待っているか分かる、
/// 高さは変わらない）。形は呼ぶ側が `jpPillButton` で付け、輪は見えない人に届かないのでボタンに `spokenValue` を付ける。
/// 2026-12-27: ログインの主ボタンから出し、パスワードを変える画面と分け合う
struct JPBusyLabel: View {
    let title: String
    let isBusy: Bool
    /// 輪の色（塗りのボタンは墨、線のボタンは白）
    var tint = WebTheme.accentText

    var body: some View {
        HStack(spacing: JPSpace.xs) {
            if isBusy {
                ProgressView()
                    .controlSize(.small)
                    .tint(tint)
                    .accessibilityHidden(true)
            }
            Text(title)
        }
    }

    /// 送っている間、ボタンの読み上げに足す言葉
    nonisolated static func spokenValue(isBusy: Bool) -> String { isBusy ? L("送信中", "Sending") : "" }
}

/// 骨組みの灰の棒1本。場所は最初から取り、灰は 0.3 秒待ってから出す（早く読めたらちらつかせない・`JPLoadingState` と同じ決まり）
struct JPBoneBar: View {
    let width: CGFloat
    let height: CGFloat

    @State private var revealed = false

    var body: some View {
        RoundedRectangle(cornerRadius: JPRadius.xs)
            .fill(SettingsRowSkeleton.bone)
            .frame(width: width, height: height)
            .opacity(revealed ? 1 : 0)
            .task {
                try? await Task.sleep(for: JPLoadingState.revealDelay)
                revealed = true
            }
    }
}

/// 読むまでの間、中身の場所を取ったまま灰の棒に替える（読めても高さが変わらず、下の行が動かない）
private struct JPBoneCover: ViewModifier {
    let isWaiting: Bool
    let width: CGFloat
    let height: CGFloat

    func body(content: Content) -> some View {
        content
            .opacity(isWaiting ? 0 : 1)
            .accessibilityHidden(isWaiting)
            .overlay(alignment: .leading) {
                if isWaiting { JPBoneBar(width: width, height: height) }
            }
    }
}

/// 待つ間だけ、ボタンの場所を取ったまま小さい輪に替える（帯の高さも隣の位置も動かない）。
/// 0.3 秒より早く終わったら出さない（`JPLoadingState` と同じ決まり）
private struct JPWaitingRing: ViewModifier {
    let isWaiting: Bool

    @State private var revealed = false

    private var showsRing: Bool { isWaiting && revealed }

    func body(content: Content) -> some View {
        content
            .opacity(showsRing ? 0 : 1)
            .accessibilityHidden(showsRing)
            .overlay {
                if showsRing {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(L("読み込み中", "Loading"))
                }
            }
            .task(id: isWaiting) {
                revealed = false
                guard isWaiting else { return }
                try? await Task.sleep(for: JPLoadingState.revealDelay)
                guard !Task.isCancelled else { return }
                revealed = true
            }
    }
}

extension View {
    func jpBone(_ isWaiting: Bool, width: CGFloat, height: CGFloat) -> some View {
        modifier(JPBoneCover(isWaiting: isWaiting, width: width, height: height))
    }

    func jpWaitingRing(_ isWaiting: Bool) -> some View { modifier(JPWaitingRing(isWaiting: isWaiting)) }
}
