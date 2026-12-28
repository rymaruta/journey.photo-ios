import Foundation
#if os(iOS) && DEBUG
import Darwin
#endif

/// **測り用の枝 `claude/place-list-loop` だけの物（main に入れない）。** 県の一覧から観光スポットの頁を開いた直後の
/// 描き直しの輪の、大元を決める記録。UI テスト `testPlaceListOpenLoop` がファイルから読む（固まって画面の木が取れなくても読める）。
///
/// **主スレッドを待たせない**: 主スレッドの分は、先に取った置き場に数だけを書く（鍵も字の組み立ても無い）。字にしてファイルへ
/// 書くのは別の糸。読む側と鍵を取り合うのは、輪の並びと積みを渡す時（1回の起動で数回）だけ
final class PlaceListProbe: @unchecked Sendable {
    static let shared = PlaceListProbe(enabled: PerfRecorder.shared.isEnabled, origin: PerfRecorder.shared.origin)

    // MARK: - 形（起動の引数）

    struct Form: Sendable {
        /// `-JPPlaceListStarve YES`: 札を押した時から、行を押して15秒後まで、低い優先度の裏の仕事を遅らせる
        var starve = false
        /// `-JPPlaceListNoCompare YES`: 渡された値が同じでも「違う」と答える（前の回で5周中5周が輪）
        var noCompare = false
        /// `-JPPlaceListThin YES`: 参照1つだけの薄い画面を積む（`PageBox`）
        var thin = false
        /// `-JPPlaceListPath YES`: 値を `NavigationStack(path:)` に積み、行き先は根に1つだけ
        var path = false
        /// `-JPPlaceListAuto YES`: アプリ自身が 探す → 北海道 → 冬 → いちばん上の行 と開く（試験は画面に触らない）
        var auto = false
    }

    static let form: Form = {
        #if DEBUG
        func on(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: "JPPlaceList" + key) }
        return Form(starve: on("Starve"), noCompare: on("NoCompare"), thin: on("Thin"), path: on("Path"), auto: on("Auto"))
        #else
        return Form()
        #endif
    }()

    /// `_printChanges` の行の置き場。管ではなくファイルなので、読む側が遅れても主スレッドを待たせない
    static let changesFile = NSTemporaryDirectory() + "place-list-changes.txt"

    // MARK: - 出来事

    enum Event: Int, CaseIterable, Sendable {
        /// 探す側の行き先のクロージャ（根の `navigationDestination(for:)` も）
        case searchClosure
        case list, listEnd
        /// 一覧の行き先のクロージャ
        case listClosure
        /// 観光スポットの頁を包む `SpotPage` の body
        case thin
        /// 薄い画面と、その中身の body（探す → 一覧）
        case host, hostContent
        /// 薄い画面と、その中身の body（一覧 → 頁）
        case pageHost, pageHostContent
        case listSame, listDiffer, pageSame, pageDiffer
        case row, rowAppear, page, pageMade, searchBody
        /// 行を押した（`atOpen` を取る所）
        case open
        /// 頁の「行きたい」が出た
        case wish

        var name: String {
            switch self {
            case .listSame: return "e.list.same"
            case .listDiffer: return "e.list.differ"
            case .pageSame: return "e.page.same"
            case .pageDiffer: return "e.page.differ"
            default: return "\(self)"
            }
        }
    }

    /// 出来事ごとの数。時刻はアプリの時計（`PerfTimeline` と同じ・起動からの ms）
    struct Slot: Equatable {
        var count = 0
        var firstMs = 0
        var lastMs = 0
        /// 行を押したあとの初めの時刻（まだ無ければ 0）
        var firstAfterOpenMs = 0
        /// 行を押した時の数
        var atOpen = 0
    }

    struct Mark: Equatable {
        var ms: Int
        var event: Event
    }

    static let ringSize = 400

    private let enabled: Bool
    private let origin: TimeInterval
    private let clock: () -> TimeInterval

    // 書くのは主スレッドだけ（`starveTo` と `low…` は別の糸）。読む側は整数を1つずつ読む（1つ古い値が見えることはある）
    private let slots: UnsafeMutablePointer<Slot>
    private let ring: UnsafeMutablePointer<Mark>
    /// 行を押した時刻、塞ぎの始めと終わり、塞ぎの本数、低い優先度の仕事の待ち（押す前と後の最長）
    private let numbers: UnsafeMutablePointer<Int>
    private enum Number: Int, CaseIterable { case openMs, starveFrom, starveTo, starveThreads, lowBefore, lowAfter, spun }

    // 主スレッドだけが触る
    private var marks = 0
    private var stackTurn = 0
    private var logged: [ObjectIdentifier: Int] = [:]

    // 鍵の中（主スレッドは、輪の並びと積みを渡す時だけ）
    private let lock = NSLock()
    private var offMain: [Event: Int] = [:]
    private var dumps: [(turn: Int, marks: [Mark])] = []
    private var stacks: [(label: String, addresses: [UInt])] = []

    init(enabled: Bool, origin: TimeInterval, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.enabled = enabled
        self.origin = origin
        self.clock = clock
        slots = .allocate(capacity: Event.allCases.count)
        slots.initialize(repeating: Slot(), count: Event.allCases.count)
        ring = .allocate(capacity: Self.ringSize)
        ring.initialize(repeating: Mark(ms: 0, event: .list), count: Self.ringSize)
        numbers = .allocate(capacity: Number.allCases.count)
        numbers.initialize(repeating: 0, count: Number.allCases.count)
    }

    deinit {
        slots.deallocate()
        ring.deallocate()
        numbers.deallocate()
    }

    private func now() -> Int { Int((clock() - origin) * 1000) }
    private subscript(_ number: Number) -> Int {
        get { numbers[number.rawValue] }
        set { numbers[number.rawValue] = newValue }
    }

    func slot(_ event: Event) -> Slot { slots[event.rawValue] }
    /// 行を押してから一覧の body が走った回数
    var turns: Int { self[.openMs] == 0 ? 0 : slot(.list).count - slot(.list).atOpen }

    // MARK: - 数える（主スレッド）

    func hit(_ event: Event) {
        guard enabled else { return }
        guard Thread.isMainThread else {
            lock.lock()
            offMain[event, default: 0] += 1
            lock.unlock()
            return
        }
        let ms = now()
        let slot = slots + event.rawValue
        if slot.pointee.count == 0 { slot.pointee.firstMs = ms }
        slot.pointee.count += 1
        slot.pointee.lastMs = ms
        ring[marks % Self.ringSize] = Mark(ms: ms, event: event)
        marks += 1
        guard self[.openMs] != 0 else { return }
        if slot.pointee.firstAfterOpenMs == 0 { slot.pointee.firstAfterOpenMs = ms }
        if event == .list { turned(turns) }
        if event == .searchClosure, stackTurn != 0 {
            takeStack("探す側の行き先のクロージャ \(stackTurn)周目")
            stackTurn = 0
        }
    }

    /// 比べた答えを数えて返す（比べない形では、いつも「違う」）
    func compared(same event: Event, differ: Event, _ same: Bool) -> Bool {
        hit(same ? event : differ)
        return same && !Self.form.noCompare
    }

    /// 行を押した。ここまでを「押す前」にする（状態を立てる前に呼ぶ）
    func markOpen() {
        guard enabled, self[.openMs] == 0 else { return }
        for index in 0..<Event.allCases.count { slots[index].atOpen = slots[index].count }
        self[.openMs] = max(1, now())
        hit(.open)
    }

    /// 輪の10周目と100周目に積みを、13周目と101周目の頭で、終わったばかりの3周の並びを取る
    private func turned(_ turn: Int) {
        if turn == 10 || turn == 100 {
            takeStack("一覧の body \(turn)周目")
            stackTurn = turn
        }
        if turn == 13 || turn == 101 {
            let recent = recentTurns(3)
            lock.lock()
            dumps.append((turn - 1, recent))
            lock.unlock()
        }
    }

    /// 終わったばかりの `count` 周の出来事（いま始まった周の頭は入れない）
    func recentTurns(_ count: Int) -> [Mark] {
        let kept = min(marks, Self.ringSize)
        let all = (marks - kept..<marks).map { ring[$0 % Self.ringSize] }
        let heads = all.indices.filter { all[$0].event == .list }
        guard heads.count > 1, let end = heads.last else { return [] }
        return Array(all[heads[max(0, heads.count - 1 - count)]..<end])
    }

    /// 行を押したあとだけ、画面ごとに200回まで `_printChanges` を書かせる（主スレッド）
    func shouldLog(_ type: Any.Type) -> Bool {
        guard enabled, self[.openMs] != 0 else { return false }
        let key = ObjectIdentifier(type)
        guard logged[key, default: 0] < 200 else { return false }
        logged[key, default: 0] += 1
        return true
    }

    private func takeStack(_ label: String) {
        #if os(iOS) && DEBUG
        let buffer = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: 1024)
        defer { buffer.deallocate() }
        let depth = Int(backtrace(buffer, 1024))
        let addresses = (0..<max(0, depth)).compactMap { buffer[$0].map { UInt(bitPattern: $0) } }
        lock.lock()
        stacks.append((label, addresses))
        lock.unlock()
        #endif
    }

    // MARK: - 読む（別の糸）

    /// 主スレッドの記録のファイルの行に足す分。`名前:回数@初め/最後/押したあとの初め/押す前の回数`（時刻は ms）。
    /// `starve` は 本数@始め/終わり、`low` は 低い優先度の仕事の待ちの最長（押したあと@押す前）
    func summary() -> String {
        var out = Event.allCases.compactMap { event -> String? in
            let seen = slot(event)
            guard seen.count > 0 else { return nil }
            return "\(event.name):\(seen.count)@\(seen.firstMs)/\(seen.lastMs)/\(seen.firstAfterOpenMs)/\(seen.atOpen)"
        }
        out.append("starve:\(self[.starveThreads])@\(self[.starveFrom])/\(self[.starveTo])/0/0")
        out.append("low:\(self[.lowAfter])@\(self[.lowBefore])/0/0/0")
        lock.lock()
        let off = offMain
        lock.unlock()
        for event in Event.allCases { if let count = off[event] { out.append("off.\(event.name):\(count)@0/0/0/0") } }
        return out.joined(separator: ",")
    }

    /// 出来事の並び。続く同じ物は `row×20` にまとめ、周の頭（`list`）には時刻を付ける
    static func describe(_ marks: [Mark]) -> String {
        var out: [String] = []
        var index = 0
        while index < marks.count {
            var end = index + 1
            while end < marks.count, marks[end].event == marks[index].event { end += 1 }
            let time = marks[index].event == .list ? "@\(marks[index].ms)" : ""
            out.append(marks[index].event.name + time + (end - index > 1 ? "×\(end - index)" : ""))
            index = end
        }
        return out.joined(separator: " > ")
    }

    /// 0 で区切られた字の並びから、`word` を含む字を探す
    static func strings(in bytes: UnsafeRawBufferPointer, containing word: String) -> [String] {
        let word = Array(word.utf8)
        var out: [String] = []
        var index = 0
        while index + word.count <= bytes.count {
            guard bytes[index] == word[0], word.indices.allSatisfy({ bytes[index + $0] == word[$0] }) else { index += 1; continue }
            var from = index, to = index
            while from > 0, bytes[from - 1] != 0, index - from < 80 { from -= 1 }
            while to < bytes.count, bytes[to] != 0, to - index < 80 { to += 1 }
            let text = String(decoding: bytes[from..<to], as: UTF8.self)
            if !out.contains(text) { out.append(text) }
            index = to
        }
        return out
    }

    // MARK: - 塞ぎ

    /// 塞ぎを始める（主スレッド・探すの札で行き先が決まった時）。`.userInitiated` の空回りの糸を「コアの数−1」本。
    /// 行を押して15秒後に終わる。押されなければ90秒で終わる
    func beginStarving() {
        guard enabled, Self.form.starve, self[.starveFrom] == 0 else { return }
        // 1つでも空けると、裏の仕事がそこで進んで遅れない。主スレッドはこの糸より優先度が上
        let threads = max(1, ProcessInfo.processInfo.activeProcessorCount)
        self[.starveThreads] = threads
        self[.starveFrom] = max(1, now())
        for number in 0..<threads {
            let thread = Thread { [self] in
                var value = UInt64(number + 1)
                while starving() {
                    for _ in 0..<100_000 { value = value &* 6_364_136_223_846_793_005 &+ 1 }
                }
                // 空回りを消されないように残す
                self[.spun] = Int(truncatingIfNeeded: value)
                self[.starveTo] = now()
            }
            thread.name = "placeList.starve"
            thread.qualityOfService = .userInitiated
            thread.start()
        }
    }

    private func starving() -> Bool {
        let open = self[.openMs]
        return open == 0 ? now() < self[.starveFrom] + 90_000 : now() < open + 15_000
    }

    // MARK: - 記録のファイル

    /// `-JPPlaceListNotes <path>` があれば、別の糸で記録を書き始める（主スレッドから1回だけ）
    func start() {
        #if os(iOS) && DEBUG
        guard enabled, let path = UserDefaults.standard.string(forKey: "JPPlaceListNotes"), !path.isEmpty else { return }
        let thread = Thread { [self] in writeNotes(path) }
        thread.name = "placeList.notes"
        thread.qualityOfService = .userInteractive
        thread.start()
        #endif
    }

    #if os(iOS) && DEBUG
    /// 1行ずつ: `ag`（字の探し）、`並び`、`積み`（浅い方から1段ずつ）、`理由`（`_printChanges` の答えの数）
    private func writeNotes(_ path: String) {
        _ = FileManager.default.createFile(atPath: path, contents: nil)
        guard let handle = FileHandle(forWritingAtPath: path) else { return }
        func write(_ line: String) { handle.write(Data((line + "\n").utf8)) }
        write("ag " + Self.attributeGraphStrings())
        let low = LowPriorityPing()
        var loopSince: TimeInterval?
        var reasons = 0
        for _ in 0..<2400 {
            Thread.sleep(forTimeInterval: 0.25)
            let waited = low.check(clock())
            let number: Number = self[.openMs] == 0 ? .lowBefore : .lowAfter
            if waited > self[number] { self[number] = waited }
            lock.lock()
            let newDumps = dumps, newStacks = stacks
            dumps = []
            stacks = []
            lock.unlock()
            for dump in newDumps { write("並び \(dump.turn)周目まで " + Self.describe(dump.marks)) }
            for stack in newStacks {
                write("積み \(stack.label) \(stack.addresses.count)段")
                for (depth, address) in stack.addresses.enumerated() {
                    guard let pointer = UnsafeMutableRawPointer(bitPattern: address) else { continue }
                    write("積み   \(depth) " + PerfMainSampler.describe(pointer, limit: 220))
                }
            }
            // 理由は輪の周だけ: 見つけて1秒後と6秒後に読む
            guard turns > 50, reasons < 2 else { continue }
            let since = loopSince ?? clock()
            loopSince = since
            if clock() - since > (reasons == 0 ? 1 : 6) {
                reasons += 1
                write("理由 \(reasons)回目 " + Self.readReasons())
            }
        }
        try? handle.close()
    }

    private static func readReasons() -> String {
        guard let data = FileManager.default.contents(atPath: changesFile) else { return "読めない" }
        var found: [String: Int] = [:]
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            for key in PerfChangeLog.keys(fromLine: String(line)) { found[String(key.dropFirst(4)), default: 0] += 1 }
        }
        return found.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }.joined(separator: " ")
    }

    private typealias SectionFn = @convention(c) (UnsafeRawPointer?, UnsafePointer<CChar>?, UnsafePointer<CChar>?,
                                                  UnsafeMutablePointer<UInt>?) -> UnsafeMutableRawPointer?

    /// 読み込み済みの AttributeGraph の `__TEXT,__cstring` に、切り替えの変数の名前があるか。
    /// `読めた=<バイト数>`（0 は読めなかった）、`名前=…`（無ければ 無し）、`環境=…`（この起動に渡っている変数）
    private static func attributeGraphStrings() -> String {
        let environment = ProcessInfo.processInfo.environment.filter { $0.key.hasSuffix("_LAYOUTS") }
            .map { "\($0.key)=\($0.value)" }.sorted().joined(separator: ",")
        var size: UInt = 0
        var names: [String] = []
        let handles = [dlopen(nil, RTLD_NOW), UnsafeMutableRawPointer(bitPattern: -2)]  // -2 は RTLD_DEFAULT
        func find(_ name: String) -> UnsafeMutableRawPointer? {
            for handle in handles { if let found = dlsym(handle, name) { return found } }
            return nil
        }
        if let symbol = find("AGGraphCreate") ?? find("AGGraphGetValue") ?? find("AGSubgraphCreate"),
           let function = find("getsectiondata") {
            var info = Dl_info()
            if dladdr(symbol, &info) != 0, let base = info.dli_fbase,
               let start = unsafeBitCast(function, to: SectionFn.self)(base, "__TEXT", "__cstring", &size) {
                names = strings(in: UnsafeRawBufferPointer(start: start, count: Int(size)), containing: "_LAYOUTS")
            }
        }
        return "読めた=\(size) 名前=\(names.isEmpty ? "無し" : names.joined(separator: ",")) 環境=\(environment.isEmpty ? "無し" : environment)"
    }
    #endif
}

#if os(iOS) && DEBUG
/// 優先度の低い裏の仕事（`DISPATCH_QUEUE_PRIORITY_LOW` と同じ `.utility`）が、頼んでから走るまでの待ち。塞ぎが効いているかを見る
private final class LowPriorityPing: @unchecked Sendable {
    private let lock = NSLock()
    private var sent: TimeInterval?
    private var ranAt: TimeInterval?

    /// 前に頼んだ仕事の待ち（ms。まだ走っていなければ今までの待ち）を返し、済んでいれば次を頼む
    func check(_ now: TimeInterval) -> Int {
        lock.lock()
        let before = sent, ran = ranAt
        let next = before == nil || ran != nil
        if next {
            sent = now
            ranAt = nil
        }
        lock.unlock()
        if next {
            DispatchQueue.global(qos: .utility).async { [self] in
                let time = ProcessInfo.processInfo.systemUptime
                lock.lock()
                ranAt = time
                lock.unlock()
            }
        }
        return before.map { Int(((ran ?? now) - $0) * 1000) } ?? 0
    }
}
#endif
