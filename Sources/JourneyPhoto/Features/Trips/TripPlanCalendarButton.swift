import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 「カレンダーに入れる」（2026-12-13 判断・次のおすすめ6案の案3・デザインの頁20 PlanCalendar）。
///
/// プランの題と日付の下に置く、線だけの小さなボタン。日付の決まった日が無いプランでは出さない（呼ぶ側）。
/// 入れた後は真鍮の ✓ と「カレンダーに入っています」。もう一度押すと、入れ直すかを確かめる
/// （書き込みだけの許可なので、前の予定は直せない。前の予定が残ることを先に伝える）
struct TripPlanCalendarButton: View {
    let planId: String
    let entries: [TripPlanCalendar.Entry]

    @EnvironmentObject private var toasts: ToastCenter
    @Environment(\.openURL) private var openURL
    @State private var stored: String?
    @State private var working = false
    @State private var confirmingAgain = false

    private var state: TripPlanCalendar.State { TripPlanCalendar.state(stored: stored, entries: entries) }

    var body: some View {
        Button {
            if state == .added { confirmingAgain = true } else { Task { await add() } }
        } label: {
            HStack(spacing: 6) {
                if working {
                    ProgressView().controlSize(.small).tint(WebTheme.foreground)
                } else {
                    Image(systemName: state == .added ? "checkmark" : "calendar.badge.plus")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(state == .added ? WebTheme.accent : WebTheme.foreground)
                        .accessibilityHidden(true)
                }
                Text(TripPlanCalendar.buttonTitle(state))
            }
            .jpOutlineButton(.inline)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(working)
        .accessibilityIdentifier("tripPlan.calendar")
        .onAppear { stored = TripPlanCalendar.stored(planId: planId) }
        .confirmationDialog(L("もう一度カレンダーに入れますか？", "Add to your Calendar again?"),
                            isPresented: $confirmingAgain, titleVisibility: .visible) {
            Button(L("もう一度入れる", "Add again")) { Task { await add() } }
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: {
            Text(L("前に入れた予定はカレンダーに残ります", "The events you added before stay in your Calendar"))
        }
    }

    private func add() async {
        guard !working else { return }
        working = true
        defer { working = false }
        let previous = state
        let snapshot = entries
        switch await TripPlanCalendarWriter.add(snapshot) {
        case .added(let count):
            TripPlanCalendar.remember(planId: planId, entries: snapshot)
            stored = TripPlanCalendar.stored(planId: planId)
            toasts.show(TripPlanCalendar.addedMessage(count: count), detail: TripPlanCalendar.addedDetail(previous))
        case .denied:
            toasts.show(L("カレンダーへの追加が許可されていません", "Calendar access isn't allowed"),
                        kind: .failure, actionTitle: L("設定を開く", "Open Settings")) {
                #if canImport(UIKit)
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                #endif
            }
        case .failed:
            toasts.show(L("カレンダーに入れられませんでした", "Couldn't add to your Calendar"),
                        kind: .failure, actionTitle: L("もう一度", "Try again")) {
                Task { await add() }
            }
        }
    }
}
