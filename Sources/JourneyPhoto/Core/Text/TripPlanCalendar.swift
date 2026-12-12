import Foundation

/// 旅行プランを端末のカレンダーに入れる（2026-12-13 判断・次のおすすめ6案の案3・デザインの頁20 PlanCalendar）。
///
/// - **1日に1つの終日の予定**にする。題は「プランの題（1日目）」、メモに行く順の場所とひとこと
/// - **着く時刻は入れない。** 画面の時刻は移動の見込みが届くたびに動く目安で、カレンダーに入れた後は
///   直らない。古い目安が予定に残る方が困るので、場所の順だけにする
/// - 日付の決まっている日だけ（`TripPlanText.dayDate`）。日付の無いプランでは入口を出さない
/// - 入れたかどうかは端末にだけ覚える（中身の指紋）。書き込みだけの許可なので、入れた予定を後から
///   読んだり直したりはできない。変えた後にもう一度入れると、前の予定はカレンダーに残る（そう伝える）
enum TripPlanCalendar {
    struct Entry: Equatable, Sendable {
        /// `YYYY-MM-DD`
        let ymd: String
        let title: String
        let notes: String
    }

    enum State: Equatable {
        /// まだ入れていない
        case notAdded
        /// 入れた中身と今のプランが同じ
        case added
        /// 入れた後にプランを変えた
        case changed
    }

    /// 入れる予定（日付の決まった日だけ・日程の順）
    static func entries(title: String, days: [TripDay], start: String?, end: String?,
                        name: (TripItem) -> String) -> [Entry] {
        days.indices.compactMap { i in
            guard let ymd = TripPlanText.dayDate(index: i, day: days[i], start: start, end: end) else { return nil }
            return Entry(ymd: ymd,
                         title: L("\(title)（\(i + 1)日目）", "\(title) (Day \(i + 1))"),
                         notes: notes(days[i].items, name: name))
        }
    }

    /// メモ: 「1. 兼六園」の行を行く順に。ひとことは次の行に字下げして添える
    static func notes(_ items: [TripItem], name: (TripItem) -> String) -> String {
        guard !items.isEmpty else { return L("この日の行き先はまだありません", "No places planned for this day yet") }
        return items.enumerated().map { n, item in
            let line = "\(n + 1). \(name(item))"
            guard let note = item.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty else { return line }
            return "\(line)\n\u{3000}\(note)"
        }.joined(separator: "\n")
    }

    /// 中身の指紋（入れた後に変えたかを見る）。端末の中でだけ比べる
    static func fingerprint(_ entries: [Entry]) -> String {
        // FNV-1a（`hashValue` は起動ごとに変わるので使わない）
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in entries.map { "\($0.ymd)\u{1F}\($0.title)\u{1F}\($0.notes)" }.joined(separator: "\u{1E}").utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return String(hash, radix: 16)
    }

    static func state(stored: String?, entries: [Entry]) -> State {
        guard let stored else { return .notAdded }
        return stored == fingerprint(entries) ? .added : .changed
    }

    /// 終日の予定の日（端末の時刻帯のその日の 0 時）。実在しない日は nil
    static func localDay(_ ymd: String, zone: TimeZone) -> Date? {
        guard TripPlanText.date(fromYMD: ymd) != nil, let (y, m, d) = TakenDay.ymd(ymd) else { return nil }
        var local = Calendar(identifier: .gregorian)
        local.timeZone = zone
        return local.date(from: DateComponents(year: y, month: m, day: d))
    }

    // MARK: - 言葉

    static func buttonTitle(_ state: State) -> String {
        switch state {
        case .notAdded: return L("カレンダーに入れる", "Add to Calendar")
        case .added: return L("カレンダーに入っています", "In your Calendar")
        case .changed: return L("変更をカレンダーに入れる", "Add changes to Calendar")
        }
    }

    static func addedMessage(count: Int) -> String {
        L("カレンダーに\(count)日分を入れました", count == 1 ? "Added 1 day to your Calendar" : "Added \(count) days to your Calendar")
    }

    static func addedDetail(_ previous: State) -> String {
        previous == .notAdded
            ? L("行き先は、それぞれの日の予定のメモにあります", "Each day's places are in the event notes")
            : L("前に入れた予定はカレンダーに残っています。要らなければカレンダーで消せます",
                "The events you added before are still in your Calendar. You can delete them there.")
    }

    // MARK: - 覚えておく所（端末の中だけ）

    static func key(planId: String) -> String { "tripCalendar.\(planId)" }

    static func stored(planId: String, defaults: UserDefaults = .standard) -> String? {
        defaults.string(forKey: key(planId: planId))
    }

    static func remember(planId: String, entries: [Entry], defaults: UserDefaults = .standard) {
        defaults.set(fingerprint(entries), forKey: key(planId: planId))
    }
}
