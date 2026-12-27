import CryptoKit
import UIKit
import XCTest
@testable import JourneyPhoto

/// 撮影地を探す部品を落とす、置く、貸し出す、消す（`PlacePartsCenter`、`PlacePartsStore`）。固定したいのは:
///  1. 許した人が、Wi-Fi で、空きがあるときだけ。足りない物だけを落とし、切れたら続きから。サーバーの失敗は間を置く
///  2. 壊れた物、途中までの物、知らない版は使わず、前の物のまま
///  3. 許しを取り消した、削除したら、いつでも必ず消す（落とす前の待ちの間でも止まらない）。削除した人には、もう一度許すまで落とさない
///  4. 読み込みは1回だけ。失敗したらその起動では試さず、使い終わったら放す
@MainActor
final class PlacePartsTests: XCTestCase {

    private var root: URL!
    private var defaults: UserDefaults!
    private let site = FakeSite()
    private var isAllowed = true, isWiFi = true, person: String? = "a"
    private var clock = Date(timeIntervalSince1970: 1_790_000_000)
    private var readied = 0
    /// 落とす前の待ちを、本当に待たせるか（取り消せば抜ける）
    private var sleepsForReal = false
    private var isActive = true
    /// 端末に置けたところで Wi-Fi が切れる
    private var losesWiFiOnceStored = false
    /// 「使い終わって少し」を待つ所
    private var idleWaits: [CheckedContinuation<Void, Never>] = []

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("parts-\(UUID().uuidString)")
        defaults = UserDefaults(suiteName: "PlacePartsTests.\(UUID().uuidString)")!
        site.serve(table: "表1", model: "型1")
    }

    override func tearDown() async throws {
        idleWaits.forEach { $0.resume() }
        idleWaits = []
        try? FileManager.default.removeItem(at: root)
    }

    private var store: PlacePartsStore { PlacePartsStore(root: root) }

    private func center(free: Int64? = nil, make: @escaping @Sendable (PlacePartsStore, PlacePartsManifest) -> PlaceMatcher? = { _, _ in nil })
        -> PlacePartsCenter {
        let center = PlacePartsCenter()
        center.start(.init(base: FakeSite.base, store: store, defaults: defaults, fetch: { [site] in try site.fetch($0, $1) },
                           isAllowed: { [unowned self] in self.isAllowed }, person: { [unowned self] in self.person },
                           isUnmetered: { [unowned self] in self.isWiFi && !(self.losesWiFiOnceStored && self.store.installed() == self.site.manifest) },
                           isActive: { [unowned self] in self.isActive },
                           freeSpace: { free }, makeMatcher: make,
                           now: { [unowned self] in self.clock },
                           sleep: { [unowned self] seconds in
                               if seconds == PlacePartsCenter.idle { return await withCheckedContinuation { self.idleWaits.append($0) } }
                               if self.sleepsForReal { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
                           },
                           onReady: { [unowned self] in self.readied += 1 }))
        return center
    }

    private func fetch(_ center: PlacePartsCenter) async throws {
        center.wake()
        try await settle(center)
    }

    private func settle(_ center: PlacePartsCenter) async throws {
        for _ in 0..<2_000 where center.isWorking { try await Task.sleep(nanoseconds: 2_000_000) }
        XCTAssertFalse(center.isWorking, "終わらない")
    }

    private func names() -> Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []) }

    // MARK: - 1. 落とす条件

    func testNothingIsFetchedUnlessAllowedOnWiFiWithRoom() async throws {
        for (allowed, wifi, who) in [(false, true, "a"), (true, false, "a"), (true, true, nil)] as [(Bool, Bool, String?)] {
            (isAllowed, isWiFi, person) = (allowed, wifi, who)
            try await fetch(center())
        }
        XCTAssertEqual(site.asked, [])
        (isAllowed, isWiFi, person) = (true, true, "a")
        try await fetch(center(free: 1000))
        XCTAssertEqual(site.asked, ["manifest.json"], "空きが足りないのに落とした")
        XCTAssertEqual(readied, 0)
    }

    func testEverythingIsFetchedOnceAndKept() async throws {
        let first = center()
        try await fetch(first)
        XCTAssertEqual(site.asked, ["manifest.json", "table-表1.bin".ascii, "model-型1.mlmodelc/a.bin".ascii, "model-型1.mlmodelc/weights/w.bin".ascii])
        XCTAssertEqual(first.size, site.manifest.bytes)
        XCTAssertTrue(first.isReady)
        XCTAssertEqual(readied, 1)
        XCTAssertEqual(names(), ["manifest.json", site.manifest.table.path, site.manifest.model.path], "仮の置き場が残っている")

        // 開き直しても落とし直さない。しばらくは目録も見ない
        site.clear()
        let second = center()
        try await fetch(second)
        XCTAssertEqual(site.asked, [])
        _ = await second.currentMatcher()
        XCTAssertEqual(second.size, site.manifest.bytes)
        clock.addTimeInterval(PlacePartsCenter.checkAfter + 1)
        try await fetch(second)
        XCTAssertEqual(site.asked, ["manifest.json"])
    }

    /// 表だけが新しくなったら、表だけを落とす。前の表は消す
    func testOnlyTheNewTableIsFetched() async throws {
        let center = center()
        try await fetch(center)
        let old = site.manifest
        site.serve(table: "表2", model: "型1")
        clock.addTimeInterval(PlacePartsCenter.checkAfter + 1)
        try await fetch(center)
        XCTAssertEqual(site.asked, ["manifest.json", site.manifest.table.path])
        XCTAssertEqual(store.installed(), site.manifest)
        XCTAssertFalse(names().contains(old.table.path))
    }

    /// サーバーの失敗は続けて試さない。届いていた物は落とし直さない
    func testServerFailureWaitsAndKeepsWhatArrived() async throws {
        site.failing = [site.manifest.files[1].path]
        let center = center()
        try await fetch(center)
        XCTAssertFalse(center.isReady)
        XCTAssertEqual(center.size, 0)
        site.clear()
        try await fetch(center)
        XCTAssertEqual(site.asked, [], "失敗のすぐあとに、また落とした")
        site.failing = []
        clock.addTimeInterval(PlacePartsCenter.retryAfter + 1)
        try await fetch(center)
        XCTAssertEqual(site.asked, ["manifest.json", site.manifest.files[1].path, site.manifest.files[2].path])
        XCTAssertEqual(center.size, site.manifest.bytes)
    }

    /// 途中で切れたら、間を置かずに続きから。アプリを開き直しても、届いた分は落とし直さない
    func testCutTransfersContinueFromWhereTheyStopped() async throws {
        let weight = site.manifest.files[2]
        XCTAssertEqual(weight.bytes, 8)
        for (range, isReopened) in [("3-6", false), ("6-8", true)] {
            site.cutting = ["\(weight.path) \(range)"]
            let center = center()
            center.piece = 3
            try await fetch(center)
            XCTAssertFalse(center.isReady, "\(isReopened)")
        }
        site.cutting = []
        XCTAssertEqual(site.ranges.filter { $0.hasPrefix(weight.path) }.map { String($0.dropFirst(weight.path.count + 1)) }, ["0-3", "3-6", "3-6", "6-8"])
        site.clear()
        let center = center()
        center.piece = 3
        try await fetch(center)
        XCTAssertEqual(site.ranges, ["manifest.json", "\(weight.path) 6-8"], "届いた分を落とし直した")
        XCTAssertEqual(store.installed(), site.manifest)
        XCTAssertTrue(store.isIntact(site.manifest))
    }

    /// 1つも届かずに切れた回と、端末に書けなかった回は、前面に戻るたびに同じ所を受け取り直さない
    func testNoProgressWaitsBeforeTryingAgain() async throws {
        let table = site.manifest.files[0]
        site.cutting = ["\(table.path) 0-3"]
        let center = center()
        center.piece = 3
        try await fetch(center)
        XCTAssertEqual(site.asked, ["manifest.json", table.path])
        site.clear()
        site.cutting = []
        try await fetch(center)
        XCTAssertEqual(site.asked, [], "届かなかったすぐあとに、また受け取った")
        // 置き場に書けない
        clock.addTimeInterval(PlacePartsCenter.stallAfter + 1)
        try? FileManager.default.removeItem(at: root)
        try Data().write(to: root)
        try await fetch(center)
        XCTAssertEqual(site.asked, ["manifest.json", table.path])
        site.clear()
        clock.addTimeInterval(PlacePartsCenter.stallAfter + 1)
        try await fetch(center)
        XCTAssertEqual(site.asked, [], "書けないのに、また受け取った")
        try FileManager.default.removeItem(at: root)
        clock.addTimeInterval(PlacePartsCenter.retryAfter + 1)
        try await fetch(center)
        XCTAssertTrue(center.isReady)
    }

    /// 端末に置けたところで Wi-Fi が切れても、置けた版をそのまま使う
    func testLosingWiFiWhileStoringStillUsesTheNewParts() async throws {
        let center = center()
        try await fetch(center)
        site.serve(table: "表7", model: "型70")
        losesWiFiOnceStored = true
        clock.addTimeInterval(PlacePartsCenter.checkAfter + 1)
        try await fetch(center)
        XCTAssertEqual(store.installed(), site.manifest)
        XCTAssertEqual(center.size, site.manifest.bytes, "端末に無い前の版を使おうとしている")
        XCTAssertEqual(readied, 2)
    }

    /// 前の版が読めなくても、端末にもうそろっている新しい版は消さずに使う
    func testBrokenOldPartsDoNotRemoveTheNewOnes() async throws {
        let old = center()
        try await fetch(old)
        site.serve(table: "表8", model: "型80")
        clock.addTimeInterval(PlacePartsCenter.checkAfter + 1)
        try await fetch(center())
        XCTAssertNotEqual(old.size, site.manifest.bytes)
        let made = await old.currentMatcher()
        XCTAssertNil(made)
        try await settle(old)
        XCTAssertEqual(store.installed(), site.manifest, "そろっていた新しい版まで消した")
        XCTAssertEqual(old.size, site.manifest.bytes)
        XCTAssertTrue(old.isReady)
    }

    /// 裏で止まって切れた回は、前面に戻った合図が切れたと分かる前に来る。その合図で続ける
    func testReturningBeforeTheCutIsNoticedContinues() async throws {
        let center = center(), gate = DispatchSemaphore(value: 0)
        center.piece = 3
        site.cutting = ["\(site.manifest.files[0].path) 3-6"]
        site.gate = gate
        center.wake()
        gate.signal()
        while site.asked.count < 3 { try await Task.sleep(nanoseconds: 2_000_000) }
        center.wake()
        site.whenCut = { [site] in site.cutting = [] }
        site.gate = nil
        gate.signal()
        try await settle(center)
        XCTAssertTrue(center.isReady)
    }

    /// 範囲を無視して全部を返すサーバーでも、1回で済む
    func testWholeAnswersAreUsed() async throws {
        site.ignoresRange = true
        let center = center()
        center.piece = 3
        try await fetch(center)
        XCTAssertEqual(site.asked.count, 4)
        XCTAssertTrue(center.isReady)
    }

    /// 部品が端末に無ければ、「3日後に見る」を待たない（機種を替えると、部品だけが戻らない）
    func testMissingPartsAreFetchedWithoutWaiting() async throws {
        try await fetch(center())
        try FileManager.default.removeItem(at: root)
        site.clear()
        let moved = center()
        try await fetch(moved)
        XCTAssertEqual(site.asked.count, 4)
        XCTAssertTrue(moved.isReady)
    }

    /// 途中までの物は、目録が替わったら捨てる。一時フォルダには何も残さない
    func testHalfFilesAreCleanedUp() async throws {
        func temporary() -> Set<String> {
            Set((try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? []).filter { $0.hasPrefix("place-part") }
        }
        site.cutting = ["\(site.manifest.files[0].path) 3-6"]
        let center = center(), incoming = root.appendingPathComponent("incoming")
        center.piece = 3
        try await fetch(center)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: incoming.path), ["\(site.manifest.table.path).part"])
        site.serve(table: "表5", model: "型1")
        site.cutting = ["\(site.manifest.files[1].path) 3-6"]
        try await fetch(center)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: incoming.path).sorted(), [site.manifest.model.path, site.manifest.table.path])
        XCTAssertEqual(temporary(), [])
    }

    // MARK: - 2. 壊れた物

    /// 中身の違う物、短い物を使わない。前の物がそのまま使える
    func testBrokenFilesAreNotInstalled() async throws {
        let center = center()
        try await fetch(center)
        let old = site.manifest
        for (i, isCut) in [false, true].enumerated() {
            site.serve(table: "表\(i + 3)", model: "型\(i + 3)")
            // 大きさは同じで中身が違う、途中で切れた
            let weight = site.manifest.files[2]
            site.replace(weight.path, with: Data(repeating: 0, count: isCut ? weight.bytes - 1 : weight.bytes))
            clock.addTimeInterval(PlacePartsCenter.checkAfter + 1)
            try await fetch(center)
            XCTAssertEqual(store.installed(), old)
            XCTAssertTrue(store.isIntact(old))
            guard !isCut else { continue }
            // 最後まで落として違った物を、すぐに何度も落とさない
            site.clear()
            clock.addTimeInterval(PlacePartsCenter.retryAfter + 1)
            try await fetch(center)
            XCTAssertEqual(site.asked, [])
        }
        XCTAssertEqual(readied, 1)
    }

    func testUnknownOrUnsafeManifestsAreNotUsed() async throws {
        let good = site.manifest
        XCTAssertTrue(good.isUsable)
        func made(format: Int = 1, version: String = PlacePartsManifest.supportedVersion, table: String? = nil, model: String? = nil,
                  file: String? = nil, bytes: Int? = nil) -> PlacePartsManifest {
            let files = good.model.files
            return .init(format: format, version: version,
                         table: .init(path: table ?? good.table.path, bytes: bytes ?? good.table.bytes, sha256: good.table.sha256),
                         model: .init(path: model ?? good.model.path,
                                      files: [.init(path: file ?? files[0].path, bytes: files[0].bytes, sha256: files[0].sha256), files[1]]))
        }
        XCTAssertTrue(made().isUsable)
        for (i, bad) in [made(format: 2), made(version: "別の版"), made(table: "../x"), made(table: ".."), made(table: "manifest.json"), made(table: "a/b"),
                         made(model: "../m.mlmodelc"), made(model: "m"), made(file: "../../x"), made(file: "/x"), made(file: ""),
                         made(file: good.model.files[1].path), made(bytes: 0), made(bytes: .max), made(bytes: 200_000_000)].enumerated() {
            XCTAssertFalse(bad.isUsable, "\(i)")
        }
        site.replace("manifest.json", with: try JSONEncoder().encode(made(version: "別の版")))
        let center = center()
        try await fetch(center)
        XCTAssertEqual(site.asked, ["manifest.json"])
        XCTAssertFalse(center.isReady)
    }

    /// 入れ替えの途中で終わっても、前の物のまま使え、次は続きから
    func testStoppingHalfwayKeepsTheOldOnes() async throws {
        try await fetch(center())
        let old = site.manifest
        site.serve(table: "表9", model: "型9")
        let files = FileManager.default, new = site.manifest
        // 新しいモデルだけが、本来の名前に移ったところで終わった
        try files.createDirectory(at: root.appendingPathComponent(new.model.path), withIntermediateDirectories: true)
        XCTAssertEqual(store.installed(), old)
        XCTAssertThrowsError(try store.install(new))
        XCTAssertEqual(store.installed(), old)
        clock.addTimeInterval(PlacePartsCenter.checkAfter + 1)
        try await fetch(center())
        XCTAssertEqual(store.installed(), new)
        XCTAssertTrue(store.isIntact(new))
    }

    // MARK: - 3. 許しと削除

    func testWithdrawingRemovesEverything() async throws {
        let center = center()
        try await fetch(center)
        isAllowed = false
        XCTAssertFalse(center.isReady, "許しを取り消したのに使う")
        center.disallowed()
        XCTAssertEqual(center.size, 0)
        try await settle(center)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        // もう一度許したら、間を置かずに落とす
        isAllowed = true
        site.clear()
        center.allowed()
        try await fetch(center)
        XCTAssertEqual(site.asked.count, 4)
        XCTAssertTrue(center.isReady)
    }

    func testDeletedPartsComeBackOnlyAfterAllowingAgain() async throws {
        let first = center()
        try await fetch(first)
        first.removeByUser()
        try await settle(first)
        XCTAssertEqual(names(), [])
        site.clear()
        clock.addTimeInterval(30 * 86_400)
        let reopened = center()
        try await fetch(reopened)
        XCTAssertEqual(site.asked, [], "削除した人に落とし直した")
        // ほかの人には関係しない
        person = "b"
        reopened.wake()
        XCTAssertTrue(reopened.isWorking)
        try await fetch(reopened)
        person = "a"
        reopened.disallowed()
        reopened.allowed()
        try await fetch(reopened)
        XCTAssertTrue(reopened.isReady)
        reopened.removeByUser()
        PlacePartsCenter.removeData(for: "a", defaults: defaults)
        XCTAssertEqual(defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(PlacePartsCenter.refusedKey) }, [])
        try await settle(reopened)
    }

    /// 落とす前の20秒の待ちの間に取り消しても、削除しても、止まらずに消える。そのあと許し直せば、また使える
    func testRemovingDuringTheWaitBeforeFetching() async throws {
        for byUser in [false, true] {
            let center = center { _, _ in Self.matcher() }
            try await fetch(center)
            XCTAssertTrue(center.isReady)
            clock.addTimeInterval(PlacePartsCenter.checkAfter + 1)
            sleepsForReal = true
            center.wake()
            await Task.yield()
            XCTAssertTrue(center.isWorking)
            if byUser { center.removeByUser() } else { center.disallowed() }
            // 消えるのを待たずに、係を頼む
            let made = await center.currentMatcher()
            XCTAssertNil(made)
            try await settle(center)
            XCTAssertEqual(names(), [], "部品が残った")
            sleepsForReal = false
            center.allowed()
            try await settle(center)
            let again = await center.currentMatcher()
            XCTAssertNotNil(again, "許し直しても使えない")
            center.disallowed()
            try await settle(center)
        }
    }

    /// 壊れた部品を消す仕事と、落とす前の待ちが重なっても止まらない
    func testBrokenPartsAreRemovedWhileWaitingToFetch() async throws {
        try await fetch(center())
        try Data(repeating: 0, count: site.manifest.files[2].bytes).write(to: root.appendingPathComponent(site.manifest.files[2].path))
        clock.addTimeInterval(PlacePartsCenter.checkAfter + 1)
        let loads = Locked(0), center = center { _, _ in loads.withLock { $0 += 1; return $0 } == 1 ? nil : Self.matcher() }
        sleepsForReal = true
        center.wake()
        let broken = await center.currentMatcher()
        XCTAssertNil(broken)
        for _ in 0..<2_000 where !names().isEmpty { try await Task.sleep(nanoseconds: 2_000_000) }
        XCTAssertEqual(names(), [])
        // すぐには落とし直さない。間を置けば落とし直して、また使える（3日は待たない）
        sleepsForReal = false
        center.disallowed()
        try await settle(center)
        site.clear()
        try await fetch(center)
        XCTAssertEqual(site.asked, [])
        clock.addTimeInterval(PlacePartsCenter.retryAfter + 1)
        try await fetch(center)
        let made = await center.currentMatcher()
        XCTAssertNotNil(made)
    }

    /// 落としている間に許しを取り消したら、置かない
    func testWithdrawingWhileFetchingLeavesNothing() async throws {
        let center = center(), gate = DispatchSemaphore(value: 0)
        site.gate = gate
        center.wake()
        while site.asked.count < 2 { try await Task.sleep(nanoseconds: 2_000_000) }
        isAllowed = false
        center.disallowed()
        site.gate = nil
        gate.signal()
        try await settle(center)
        XCTAssertEqual(names(), [])
        XCTAssertEqual(site.asked.count, 2, "取り消したあとも落とした")
        XCTAssertEqual(readied, 0)
    }

    /// 聞くシートで「使わない」と答えた時、設定でオフにした時に知らせる。許した時には知らせない
    func testConsentTellsWhenItIsWithdrawn() async {
        var told = 0
        let consent = PhotoPlaceConsent(defaults: defaults, userId: "a") { _, _ in true }
        consent.onDecline = { told += 1 }
        _ = await consent.request()
        XCTAssertEqual(told, 0)
        consent.decline()
        XCTAssertEqual(told, 1)
    }

    // MARK: - 4. 貸し出す

    private nonisolated static func matcher() -> PlaceMatcher? {
        let header = Data(#"{"version":"v1","dimension":1,"count":1,"spotIds":["a"]}"#.utf8)
        let file = PlaceFeatureTable.magic + withUnsafeBytes(of: UInt32(header.count).littleEndian) { Data($0) } + header + Data([1])
        return PlaceFeatureTable(file).flatMap { PlaceMatcher(extractor: OneExtractor(), table: $0) }
    }

    /// 同時に頼まれても1回だけ、画面の外で読み込む。使い終わって少し経つか、メモリが足りなくなったら放す
    func testModelIsLoadedOnceOffTheMainThreadAndReleased() async throws {
        let loads = Locked((all: 0, onMain: 0))
        let center = center { _, _ in
            loads.withLock { $0.all += 1; $0.onMain += Thread.isMainThread ? 1 : 0 }
            Thread.sleep(forTimeInterval: 0.05)
            return Self.matcher()
        }
        try await fetch(center)
        async let one = center.currentMatcher()
        async let two = center.currentMatcher()
        let both = await [one, two]
        XCTAssertEqual(both.compactMap { $0 }.count, 2)
        XCTAssertEqual(loads.value.all, 1, "同じモデルを2つ読み込んだ")
        XCTAssertEqual(loads.value.onMain, 0, "画面の列で読み込んだ")
        XCTAssertTrue(center.isLoaded)

        for _ in 0..<500 where idleWaits.isEmpty { await Task.yield() }
        idleWaits.forEach { $0.resume() }
        idleWaits = []
        for _ in 0..<500 where center.isLoaded { await Task.yield() }
        XCTAssertFalse(center.isLoaded, "使い終わっても持っている")

        _ = await center.currentMatcher()
        XCTAssertTrue(center.isLoaded)
        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        XCTAssertFalse(center.isLoaded, "メモリが足りなくても持っている")
        XCTAssertEqual(loads.value.all, 2)
    }

    /// 読み込めなければ、その起動では試さない。中身が壊れていたら消す
    func testFailedModelIsNotTriedAgainInThisLaunch() async throws {
        let loads = Locked(0)
        let center = center { _, _ in loads.withLock { $0 += 1 }; return nil }
        try await fetch(center)
        for _ in 0..<3 {
            let made = await center.currentMatcher()
            XCTAssertNil(made)
        }
        XCTAssertEqual(loads.value, 1)
        XCTAssertFalse(center.isReady)
        XCTAssertNotNil(store.installed(), "壊れていない物を消した")

        // 大きさは同じで中身が違う
        let weight = root.appendingPathComponent(site.manifest.files[2].path)
        try Data(repeating: 0, count: site.manifest.files[2].bytes).write(to: weight)
        let next = self.center { _, _ in nil }
        _ = await next.currentMatcher()
        try await settle(next)
        XCTAssertNil(store.installed(), "壊れた物を残した")
        XCTAssertEqual(next.size, 0)
    }

    /// 許し直した時と、部品が替わった時は、もう一度試す
    func testFailedModelIsTriedAgainAfterAllowingOrNewParts() async throws {
        let loads = Locked(0)
        let center = center { _, _ in loads.withLock { $0 += 1 }; return nil }
        try await fetch(center)
        _ = await center.currentMatcher()
        XCTAssertFalse(center.isReady)
        center.allowed()
        try await settle(center)
        XCTAssertTrue(center.isReady)
        _ = await center.currentMatcher()
        XCTAssertFalse(center.isReady)
        site.serve(table: "表7", model: "型7")
        clock.addTimeInterval(PlacePartsCenter.checkAfter + 1)
        try await fetch(center)
        XCTAssertTrue(center.isReady)
        XCTAssertEqual(loads.value, 2)
    }

    /// 待ち切れなかっただけの読み込みは、失敗にしない。終わったら読み直さずに使う
    func testSlowModelIsUsedOnceItIsReady() async throws {
        let gate = DispatchSemaphore(value: 0), loads = Locked(0)
        let center = center { _, _ in
            loads.withLock { $0 += 1 }
            gate.wait()
            return Self.matcher()
        }
        // 外側の上限が先に切れると、遅いと分からないまま写真ごとに待つ
        XCTAssertGreaterThan(DraftPlaceFinder.prepareLimit, PlacePartsCenter.loadLimit + 5)
        center.loadLimit = 0.05
        try await fetch(center)
        let late = await center.currentMatcher()
        XCTAssertNil(late)
        XCTAssertFalse(center.isReady, "終わらない読み込みを、写真ごとに待つ")
        let before = readied
        gate.signal()
        for _ in 0..<2_000 where !center.isReady { try await Task.sleep(nanoseconds: 2_000_000) }
        XCTAssertEqual(readied, before + 1, "待たせていた写真に知らせない")
        let made = await center.currentMatcher()
        XCTAssertNotNil(made)
        XCTAssertEqual(loads.value, 1)
    }

    /// 裏で始めた読み込みと、途中で画面を離れた読み込みは、落ちた回に数えない。許し直しと削除で数を消す
    func testOnlyCrashesWhileLookingAreCounted() async throws {
        let seen = Locked<[Int]>([])
        nonisolated(unsafe) let defaults = self.defaults!
        @Sendable func count() -> Int { (defaults.dictionary(forKey: PlacePartsCenter.trialKey) as? [String: Int])?.values.first ?? 0 }
        let gate = DispatchSemaphore(value: 0)
        func make() -> PlacePartsCenter {
            center { _, _ in
                seen.withLock { $0.append(count()) }
                gate.wait()
                seen.withLock { $0.append(count()) }
                return Self.matcher()
            }
        }
        try await fetch(make())
        for (active, leaves) in [(true, false), (false, false), (true, true)] {
            isActive = active
            let center = make(), start = seen.value.count
            let work = Task { await center.currentMatcher() }
            while seen.value.count == start { try await Task.sleep(nanoseconds: 2_000_000) }
            if leaves { NotificationCenter.default.post(name: UIApplication.willResignActiveNotification, object: nil) }
            gate.signal()
            _ = await work.value
        }
        XCTAssertEqual(seen.value, [1, 1, 0, 0, 1, 0])
        for clears in [{ $0.allowed() }, { $0.disallowed() }] as [(PlacePartsCenter) -> Void] {
            defaults.set(["x": 2], forKey: PlacePartsCenter.trialKey)
            let center = make()
            clears(center)
            XCTAssertNil(defaults.object(forKey: PlacePartsCenter.trialKey))
            try await settle(center)
        }
    }

    /// 読み込みの途中で2回アプリが落ちたモデルは、もう読み込まない
    func testModelThatEndedTheAppTwiceIsNotLoaded() async throws {
        try await fetch(center())
        for (ended, want) in [(1, 1), (2, 0)] {
            defaults.set([site.manifest.model.path: ended], forKey: PlacePartsCenter.trialKey)
            let loads = Locked(0)
            let center = center { _, _ in loads.withLock { $0 += 1 }; return Self.matcher() }
            _ = await center.currentMatcher()
            XCTAssertEqual(loads.value, want, "\(ended) 回")
        }
        // 読み込めた回は数を戻す
        defaults.removeObject(forKey: PlacePartsCenter.trialKey)
        _ = await center { _, _ in Self.matcher() }.currentMatcher()
        XCTAssertNil(defaults.object(forKey: PlacePartsCenter.trialKey))
    }

    // MARK: - 本物のファイル

    /// 本物のモデルの係は、開けなければ投げる（落ちない）
    func testRealModelThrowsWhenItCannotBeOpened() async throws {
        try await fetch(center())
        XCTAssertNil(store.matcher(site.manifest))
        XCTAssertThrowsError(try PhotoFeatureModel(root, version: "v", outputs: 512))
    }

    // MARK: - 設定の文

    func testSettingWordsAreGeneral() {
        for line in [PlacePartsText.title, PlacePartsText.detail, PlacePartsText.remove, PlacePartsText.confirm, PlacePartsText.confirmDetail] {
            for word in ["TinyCLIP", "モデル", "・", "model"] { XCTAssertFalse(line.localizedCaseInsensitiveContains(word), line) }
        }
        XCTAssertTrue(PlacePartsText.confirmDetail.contains(PhotoPlaceConsentText.settingTitle), "戻し方が分からない")
    }
}

private struct OneExtractor: PlaceFeatureExtractor {
    let version = "v1"
    func feature(of photo: Data) throws -> [Float] { [1] }
}

private extension String {
    /// 置き場の名前に使える字だけにする（見本の「表1」を指紋らしい字に）
    var ascii: String { replacingOccurrences(of: "表", with: "t").replacingOccurrences(of: "型", with: "m") }
}

/// 部品を配るサイトの見本
private final class FakeSite: @unchecked Sendable {
    static let base = URL(string: "https://example.invalid/parts")!
    private let lock = NSLock()
    private var files: [String: Data] = [:]
    private var log: [String] = []
    private var rangeLog: [String] = []
    private(set) var manifest = PlacePartsManifest(format: 0, version: "", table: .init(path: "", bytes: 0, sha256: ""), model: .init(path: "", files: []))
    /// サーバーが断る物
    var failing: Set<String> = []
    /// 回線が切れる所（「道 頭-終わり」）
    var cutting: Set<String> = []
    var whenCut: (() -> Void)?
    var ignoresRange = false
    /// 2つ目からを、ここで止める
    var gate: DispatchSemaphore?

    var asked: [String] { lock.lock(); defer { lock.unlock() }; return log }
    /// 範囲つき。目録は道だけ
    var ranges: [String] { lock.lock(); defer { lock.unlock() }; return rangeLog }
    func clear() { lock.lock(); defer { lock.unlock() }; log = []; rangeLog = [] }

    private static func file(_ path: String, _ data: Data) -> PlacePartsManifest.File {
        .init(path: path, bytes: data.count, sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
    }

    func serve(table: String, model: String) {
        let folder = "model-\(model).mlmodelc".ascii, name = "table-\(table).bin".ascii
        let (rows, small, weights) = (Data("中身 \(table)".utf8), Data("小 \(model)".utf8), Data("重 \(model)".utf8))
        manifest = .init(format: 1, version: PlacePartsManifest.supportedVersion, table: Self.file(name, rows),
                         model: .init(path: folder, files: [Self.file("a.bin", small), Self.file("weights/w.bin", weights)]))
        files = [name: rows, "\(folder)/a.bin": small, "\(folder)/weights/w.bin": weights, "manifest.json": try! JSONEncoder().encode(manifest)]
        clear()
    }

    func replace(_ path: String, with data: Data) { files[path] = data }

    func fetch(_ url: URL, _ range: Range<Int>?) throws -> Data {
        let path = String(url.path.dropFirst(Self.base.path.count + 1))
        let name = path + (range.map { " \($0.lowerBound)-\($0.upperBound)" } ?? "")
        lock.lock()
        log.append(path)
        rangeLog.append(name)
        let count = log.count
        lock.unlock()
        if count > 1 { gate?.wait() }
        if cutting.contains(name) {
            whenCut?()
            throw URLError(.networkConnectionLost)
        }
        guard !failing.contains(path), let data = files[path] else { throw URLError(.badServerResponse) }
        guard let range, !ignoresRange else { return data }
        return range.lowerBound < data.count ? data.subdata(in: range.clamped(to: 0..<data.count)) : Data()
    }
}
