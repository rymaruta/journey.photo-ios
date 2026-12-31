import Foundation

/// すれちがいの電波で、どの端末に繋ぐかの台帳（`PassRadio` が持つ・2026-12-30 に電波の係から出した）。
///
/// 出来事（見つけた・繋がった・読み終えた・切れた・時間が過ぎた）を渡すと、次にすること（切る・探し直す）を返す。
/// 電波にも時計にも触らないので、値の試験で確かめられる。
///
/// **探し直しが要る訳**: 重ねて受けない探し方（背面）では、一度知らされた端末は、探し直すまで二度と知らされない。
/// 読めなかった相手と、枠が一杯で見送った相手は、探し直さないと拾えない
struct PassPeerLedger {

    /// 読めた端末に繋ぎ直すまでの間
    static let retryInterval: TimeInterval = 10 * 60
    /// 読めなかった端末に、`retryInterval` の間に試してよい回数
    static let maxFailures = 3
    /// 繋いでから読み終えるまで待つ長さ（過ぎたら切る）。切った知らせを待つ長さも同じ
    static let connectTimeout: TimeInterval = 10
    /// 同時に繋ぐ数
    static let maxConnections = 3
    /// 古い記録を掃除する間（前面の重ねて受ける知らせは多いので、数秒に1回に間引く）
    static let pruneInterval: TimeInterval = 5

    /// 端末ごとの記録（読めた時・読めなかった時）
    struct Record: Equatable {
        var lastSuccess: Date?
        var failures: [Date] = []
    }

    /// 出来事の後にすること
    struct Step: Equatable {
        /// こちらから切る端末
        var cut: [UUID] = []
        /// 探し直す
        var rescan = false
    }

    private var records: [UUID: Record] = [:]
    /// 繋ぎ始めた時（読み終えるか、失敗するまで）
    private var started: [UUID: Date] = [:]
    /// そのうち、実際に繋がった端末
    private var linked: Set<UUID> = []
    /// 繋がっていたのをこちらから切り、切れた知らせを待っている端末と、切った時。
    /// **待たずに探し直すと、同じ端末に繋ぎ直したところへ前の切断の知らせが来て、新しい接続を失敗と数えて切っていた**
    private var closing: [UUID: Date] = [:]
    /// 枠が一杯で見送った相手がいる
    private var passedOver = false
    private var lastPrune = Date.distantPast

    // MARK: - 決まり

    /// 最近読めた端末ではなく、読めなかった回数が上限に達していないか
    static func isWorthReading(_ record: Record?, now: Date) -> Bool {
        guard let record else { return true }
        if let success = record.lastSuccess, now.timeIntervalSince(success) < retryInterval { return false }
        return record.failures.filter { now.timeIntervalSince($0) < retryInterval }.count < maxFailures
    }

    /// 古い記録を掃除する（見送りの間を過ぎたものは要らない）
    static func pruned(_ records: [UUID: Record], now: Date) -> [UUID: Record] {
        records.compactMapValues { record in
            var r = record
            r.failures = r.failures.filter { now.timeIntervalSince($0) < retryInterval }
            if let s = r.lastSuccess, now.timeIntervalSince(s) >= retryInterval { r.lastSuccess = nil }
            return r.lastSuccess == nil && r.failures.isEmpty ? nil : r
        }
    }

    // MARK: - 出来事

    /// 端末の持ち物を手放してよいか（繋いでいる・切れた知らせを待っている間は持つ）
    func tracks(_ id: UUID) -> Bool { started[id] != nil || closing[id] != nil }

    /// 見つけた端末に繋ぎたいか（枠の空きは見ない）
    func wants(_ id: UUID, now: Date) -> Bool {
        !tracks(id) && Self.isWorthReading(records[id], now: now)
    }

    /// 繋ぎ始める。**枠が無ければ false**（見送ったことを覚え、枠が空いたら1回探し直す）
    mutating func begin(_ id: UUID, now: Date) -> Bool {
        guard started.count < Self.maxConnections else {
            passedOver = true
            return false
        }
        started[id] = now
        return true
    }

    /// 繋がった。もう待っていない端末（時間切れで取り消した後に繋がった）なら false
    mutating func connected(_ id: UUID) -> Bool {
        guard started[id] != nil else { return false }
        linked.insert(id)
        return true
    }

    /// 読み終えた・読めなかった
    mutating func finished(_ id: UUID, succeeded: Bool, now: Date) -> Step {
        guard started.removeValue(forKey: id) != nil else { return Step() }
        let wasLinked = linked.remove(id) != nil
        var record = records[id] ?? Record()
        if succeeded {
            record.lastSuccess = now
            record.failures = []
        } else {
            record.failures.append(now)
        }
        records[id] = record
        // 繋がっていた相手だけ、切れた知らせを待ってから探し直す。まだ繋がっていなかった相手には知らせが来ない
        let waits = !succeeded && wasLinked
        if waits { closing[id] = now }
        return Step(cut: [id], rescan: takeRescan(needed: !succeeded && !waits))
    }

    /// 端末との接続が切れた知らせ
    mutating func disconnected(_ id: UUID, now: Date) -> Step {
        // こちらから切った分。失敗には数えない（切った時に数えてある）
        if closing.removeValue(forKey: id) != nil { return Step(rescan: takeRescan(needed: true)) }
        // 読み終える前に切れた（読めた回は `finished` が先に片づけている）
        linked.remove(id)
        var step = finished(id, succeeded: false, now: now)
        step.cut = []
        return step
    }

    /// 時間が過ぎた分を片づける。**背面では遅らせた処理が走らないことがある**ので、知らせが来るたびに呼ぶ
    mutating func sweep(now: Date) -> Step {
        if now.timeIntervalSince(lastPrune) >= Self.pruneInterval {
            records = Self.pruned(records, now: now)
            lastPrune = now
        }
        var step = Step()
        for id in started.filter({ now.timeIntervalSince($0.value) >= Self.connectTimeout }).map(\.key) {
            let next = finished(id, succeeded: false, now: now)
            step.cut += next.cut
            step.rescan = step.rescan || next.rescan
        }
        let given = closing.filter { now.timeIntervalSince($0.value) >= Self.connectTimeout }.map(\.key)
        for id in given { closing[id] = nil }
        if !given.isEmpty { step.rescan = takeRescan(needed: true) }
        return step
    }

    /// 接続が全部無くなった（止めた・Bluetooth が切れた）。端末ごとの記録は残す
    mutating func dropConnections() {
        started = [:]
        linked = []
        closing = [:]
        passedOver = false
    }

    /// 探し直すか。枠が空いた時に見送った相手がいれば、それも一緒に1回で済ませる
    private mutating func takeRescan(needed: Bool) -> Bool {
        defer { passedOver = false }
        return needed || passedOver
    }
}
