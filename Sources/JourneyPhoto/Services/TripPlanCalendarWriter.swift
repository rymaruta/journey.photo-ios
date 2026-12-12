import Foundation
#if canImport(EventKit)
import EventKit
#endif

/// 旅行プランの日を端末のカレンダーに書く（`TripCalendar`・案3）。
///
/// **書き込みだけの許可**（iOS 17 の `requestWriteOnlyAccessToEvents`）を求める。カレンダーの中身は読まない。
/// 入れる先は端末の既定のカレンダー
@MainActor
enum TripPlanCalendarWriter {
    enum Outcome: Equatable {
        case added(Int)
        /// 許可されていない（設定から変えられる）
        case denied
        case failed
    }

    static func add(_ entries: [TripPlanCalendar.Entry], zone: TimeZone = .current) async -> Outcome {
        guard !entries.isEmpty else { return .failed }
        #if canImport(EventKit)
        let store = EKEventStore()
        do {
            guard try await store.requestWriteOnlyAccessToEvents() else { return .denied }
        } catch {
            return .denied
        }
        guard let calendar = store.defaultCalendarForNewEvents else { return .failed }
        do {
            var count = 0
            for entry in entries {
                guard let day = TripPlanCalendar.localDay(entry.ymd, zone: zone) else { continue }
                let event = EKEvent(eventStore: store)
                event.calendar = calendar
                event.title = entry.title
                event.notes = entry.notes
                event.isAllDay = true
                event.startDate = day
                event.endDate = day
                try store.save(event, span: .thisEvent, commit: false)
                count += 1
            }
            guard count > 0 else { return .failed }
            try store.commit()
            return .added(count)
        } catch {
            store.reset()
            return .failed
        }
        #else
        return .failed
        #endif
    }
}
