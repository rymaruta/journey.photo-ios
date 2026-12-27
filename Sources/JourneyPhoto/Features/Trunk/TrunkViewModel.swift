import Foundation
import Combine

/// 旅のトランクの画面の状態（トランク・手持ち・作り直し・型の画面が同じものを見る・2026-10-17）。
///
/// **書き込みの応答をそのまま映す**（`TrunkService` の注記）。失敗した書き込みは状態を変えず、
/// 画面の上の一行（`actionError`）で知らせる。画面写真の見本（`PreviewSession.trunkSample`）では
/// サーバーに何も送らず、同じ決まりで端末の中だけ動かす（`TrunkLocal`）。
@MainActor
final class TrunkViewModel: ObservableObject {

    /// 読み込みの具合（板 v2 の4つの状態: 読み込み中・中身・失敗・圏外）
    enum Phase: Equatable {
        case loading
        case loaded
        case failed(String)
        case offline
    }

    @Published private(set) var state: TrunkState?
    @Published private(set) var phase: Phase = .loading
    /// 書き込みの失敗（画面の上に一行）
    @Published var actionError: String?
    /// 書き込みの最中（同じボタンを続けて押させない）
    @Published private(set) var busy = false
    /// タグに載せていたラベルをはがして、その枠がおまかせに戻った（画面が一度だけ知らせて、false に戻す・2026-11-08）
    @Published var tagPickReset = false

    /// 口（画面が `.task` で `bind` する。`@StateObject` の作り始めには環境が無いため）
    private var service: TrunkService?
    private let preview: PreviewSession.TrunkPreview?
    private let previewPro: Bool
    /// 見本の手持ちの硬貨（`-JPPreviewTrunkCoins`・はじめての硬貨の見本では配ったあとの数）
    private let previewCoins: Int?
    /// 見本の最初の画面の状態（`-JPPreviewTrunkHome`・札 #711）
    private let previewHome: String?

    /// 圏外で読めず、前に読んだトランク（`TrunkEntryStore` がこの起動の間だけ持つ写し）を出している（2026-11-23・札 #711）。
    /// 読めたら false に戻す
    @Published private(set) var showingSaved = false

    /// 硬貨が増えた知らせ（はじめての硬貨・`Notification.Name.trunkCoinsChanged`）の見張り
    /// deinit（アクタに属さない）からも外すので、ロックの箱に置く（2026-11-25 Swift 6）
    private let coinsObserverBox = Locked<NSObjectProtocol?>(nil)
    private var coinsObserver: NSObjectProtocol? {
        get { coinsObserverBox.value }
        set { coinsObserverBox.value = newValue }
    }
    private let center: NotificationCenter

    init(preview: PreviewSession.TrunkPreview? = PreviewSession.trunkSample,
         previewPro: Bool = PreviewSession.isPro,
         previewCoins: Int? = PreviewSession.trunkCoins,
         previewHome: String? = PreviewSession.trunkHome,
         center: NotificationCenter = .default) {
        self.preview = preview
        self.previewPro = previewPro
        self.previewCoins = previewCoins
        self.previewHome = previewHome
        self.center = center
        // 硬貨の数を見せている画面（トランク・カプセルの機械）は、はじめての硬貨が配られたら読み直す（2026-10-18）
        coinsObserver = center.addObserver(forName: .trunkCoinsChanged, object: nil, queue: .main) { [weak self] note in
            let coins = note.userInfo?["coins"] as? Int
            let userId = note.userInfo?["userId"] as? String
            Task { @MainActor in await self?.noteCoinsChanged(coins: coins, userId: userId) }
        }
    }

    deinit {
        if let observer = coinsObserverBox.value { center.removeObserver(observer) }
    }

    /// サーバーで硬貨が増えた（はじめての硬貨）。**読めている画面だけ**読み直す（まだ読んでいない画面は開いたときに読む）。
    /// 黙って読み直す——読めなかったら知らせの数（増えたあとの硬貨）だけを映し、失敗の一行は出さない（押していない人に
    /// 「読み込めませんでした」を見せない）。見本ではサーバーを読まない
    ///
    /// **人を確かめる**（2026-10-18 の見直し）: 知らせの人（`userId`）と見ている人が違えば受けない。
    /// 知らせの数を映すのは、知らせの人と見ている人が同じと分かっているときだけ（別の人の枚数を映さない）
    func noteCoinsChanged(coins: Int? = nil, userId: String? = nil) async {
        guard preview == nil, let service, state != nil else { return }
        if let userId, let mine = self.userId, userId != mine { return }
        let sameUser = userId != nil && userId == self.userId
        do {
            // 読んでいる間に貼るなどの書き込みが続いたら、その応答の方が新しい（硬貨の数も入っている）ので何も映さない
            guard let fresh = try await readSettled(service) else { return }
            state = fresh.keepingPosts(from: state)
        } catch {
            if sameUser, let coins, let current = state { state = current.copy(coins: coins) }
        }
    }

    /// - Parameter userId: 見ている人（硬貨の知らせ `trunkCoinsChanged` を自分の人のものだけ受けるため）
    func bind(_ service: TrunkService, userId: String? = nil) {
        if self.service == nil { self.service = service }
        if let userId { self.userId = userId }
    }

    /// 見ている人（`bind`）。知らせの人と違えば受けない
    private(set) var userId: String?

    /// 見本で動いているか（画面写真の起動の鍵）
    var isPreview: Bool { preview != nil }

    /// カプセルの機械と部品箱から見た読み具合。読めたトランクがあれば、読み直しの具合に関わらず使える
    var reading: TrunkGachaFlow.Reading {
        if state != nil { return .ready }
        switch phase {
        case .loading, .loaded: return .loading
        case .offline: return .offline
        case .failed(let message): return .failed(message)
        }
    }

    /// 部品箱の画面に出す物。読めなかったら骨組みのまま終わらせない（札 #1099）
    enum PartsBox {
        case content(TrunkState)
        case unread(TrunkGachaFlow.Failure)
        case loading
    }

    var partsBox: PartsBox {
        if let state { return .content(state) }
        return reading.failure.map { .unread($0) } ?? .loading
    }

    /// 届いたラベルが1枚も無い（手持ちも貼ったものも空）
    var isEmpty: Bool { (state?.pocket.isEmpty ?? true) && (state?.stuck.isEmpty ?? true) }

    /// カプセルの機械と部品箱から読む。圏外なら、この起動で前に読んだトランクを出す（トランクの画面と同じ）
    func loadOrSaved(offline: Bool) async {
        await load(offline: offline, saved: userId.flatMap { TrunkEntryStore.shared.state(for: $0) })
    }

    /// - Parameters:
    ///   - offline: いま電波が無いか（`Connectivity`）。読めなかったときに「圏外」で出すかを決める
    ///   - saved: 前に読んだその人のトランク（`TrunkEntryStore.state(for:)`・この起動の間だけメモリに持つ写し）。
    ///     **圏外で読めなかったときだけ**これを出し、`showingSaved` を立てる（2026-11-23 判断・札 #711: 端末には控えを書かない
    ///     決まりはそのまま。メモリの写しが無い＝この起動でまだ一度も読めていなければ、今までどおりの「電波がありません」）
    func load(offline: Bool, saved: TrunkState? = nil) async {
        if let preview {
            if previewHome == "loading" {
                phase = .loading
                return
            }
            // 一度動かした見本（貼った・回した・付け替えた）は、画面を開き直しても消さない
            if state == nil {
                state = Self.previewState(home: previewHome, isPro: previewPro, empty: preview == .empty, coins: previewCoins)
            }
            showingSaved = previewHome == "offline"
            phase = .loaded
            return
        }
        guard let service else { return }
        if state == nil { phase = .loading }
        do {
            guard let fresh = try await readSettled(service) else {
                // 書き込みの応答が出ている（それがいちばん新しい）
                phase = .loaded
                return
            }
            // **読むたびにサーバーの中身で丸ごと置き換える**（2026-10-17: 投稿から24時間以内に削除・非公開にした
            // 写真のラベルは、手持ちからも貼ったラベルからも消える）。端末には控えを持たず、引き継ぐのは投稿の数だけ
            state = fresh.keepingPosts(from: state)
            showingSaved = false
            phase = .loaded
            // 読み直せたら、前の失敗の一行は消す（別の画面の失敗がトランクの頭に残り続けていた・2026-12-12）
            actionError = nil
        } catch is CancellationError {
            return
        } catch {
            // **一度読めた中身は、読み直しの失敗で消さない**（マイページと同じ判断）
            guard state == nil else {
                // 前に読んだトランクを出している間は、上のお知らせが圏外を伝えている（赤の一行を重ねない）
                if !showingSaved { actionError = Self.message(error) }
                return
            }
            let unreachable = Self.isUnreachable(error) && offline
            if unreachable, let saved {
                state = saved
                showingSaved = true
                phase = .loaded
                return
            }
            phase = unreachable ? .offline : .failed(Self.message(error))
        }
    }

    /// 書き込みを始めるたびに進む番号（読み直しの途中で書き込みがあったかを見る）
    private var writeSerial = 0
    /// 書き込みとぶつかったときに読み直す回数の上限
    private static let settledReads = 3

    /// サーバーの今を読む。**読んでいる間に書き込みがあれば、その答えは使わずに読み直す**（2026-12-25 判断: 書く前の姿が
    /// 遅れて届き、いま貼ったラベルが手持ちに戻っていた）。続けてぶつかったら nil（書き込みの応答をそのまま残す）
    private func readSettled(_ service: TrunkService) async throws -> TrunkState? {
        for _ in 0..<Self.settledReads {
            _ = await waitUntilIdle()
            let serial = writeSerial
            let fresh = try await service.state()
            if serial == writeSerial, !busy { return fresh }
            try Task.checkCancellation()
        }
        return nil
    }

    /// 見本の中身（`-JPPreviewTrunkHome` の状態ごと・札 #711）
    static func previewState(home: String?, isPro: Bool, empty: Bool, coins: Int?) -> TrunkState {
        switch home {
        case "first": return TrunkSample.state(isPro: isPro, empty: true, coins: coins ?? 1)
        case "coins": return TrunkSample.state(isPro: isPro, empty: empty, coins: coins ?? 3).copy(pocket: [])
        case "none": return TrunkSample.state(isPro: isPro, empty: empty, coins: 0).copy(pocket: [])
        // 部品が全部そろった（札 #763）: 機械が止まった形。手持ちは空にする（貼っていないラベルがあると大きいボタンは「ラベルを貼る」が先）
        case "complete":
            return TrunkSample.state(isPro: isPro, empty: empty, coins: coins ?? 3)
                .copy(pocket: [], parts: TrunkPartCatalog.all.map(\.id))
        // かけら 7 つを硬貨 2 枚に替えた知らせ（札 #763）
        case "converted":
            return TrunkSample.state(isPro: isPro, empty: empty, coins: coins)
                .copy(fragmentsConverted: .some(TrunkFragmentsConverted(at: "2026-11-29T03:00:00.000Z", fragments: 7, coins: 2)))
        default: return TrunkSample.state(isPro: isPro, empty: empty, coins: coins)
        }
    }

    static func isUnreachable(_ error: Error) -> Bool {
        (error as? APIError) == .unreachable
    }

    static func message(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? Labels.Common.loadFailed
    }

    // MARK: 書き込み

    /// 書き込みを1つ流す。成功したら true（状態は応答に置き換わる）
    @discardableResult
    private func write(_ local: (TrunkState) -> TrunkState,
                       _ remote: (TrunkService) async throws -> TrunkState,
                       refusal: ((TrunkService.Refused) -> String?)? = nil) async -> Bool {
        guard !busy, let current = state else { return false }
        busy = true
        writeSerial += 1
        defer { busy = false }
        actionError = nil
        if preview != nil {
            state = local(current)
            return true
        }
        guard let service else { return false }
        do {
            state = try await remote(service).keepingPosts(from: current)
            return true
        } catch is CancellationError {
            return false
        } catch let refused as TrunkService.Refused {
            lastWriteRefused = true
            actionError = refusal?(refused) ?? Self.message(refused)
            return false
        } catch {
            lastWriteRefused = false
            actionError = Self.message(error)
            return false
        }
    }

    /// 最後に失敗した書き込みが、サーバーの断り（`Refused`）だったか。false なら圏外・時間切れなど（やり直せる）
    private(set) var lastWriteRefused = false

    /// 届いた画面の「トランクに貼る」。**読めていなければ読み直してから貼る。それでも読めなければ一言を出す**
    /// （黙って何もしない、をなくす・2026-10-17 の読み直し）
    @discardableResult
    func stickEnsuringLoaded(_ id: String, offline: Bool = false) async -> Bool {
        if state == nil { await load(offline: offline) }
        guard state != nil else {
            switch phase {
            case .failed(let message): actionError = message
            case .offline: actionError = Labels.Common.unreachable
            default: actionError = Labels.Common.loadFailed
            }
            return false
        }
        return await stick(id)
    }

    /// Pro の案内を閉じたあと（買えたかもしれない）。Pro かどうか・上限・回数を読み直す
    func refreshAfterPaywall(offline: Bool = false) async {
        await load(offline: offline)
    }

    /// 置き場なしで貼る（手持ちの「貼る」・届いた画面）。**貼るたびにおまかせの置き場の番号を決めて書く**
    /// （`TrunkPlacement.stickPlan`・2026-10-19 の直し: 空きがあれば空き、無ければいちばん古い1枚の所を移してもらう。
    /// あとから貼る・はがすで、前に貼ったラベルが動かない）
    @discardableResult
    func stick(_ id: String) async -> Bool {
        if let state, let label = state.pocket.first(where: { $0.id == id }),
           let plan = TrunkPlacement.stickPlan(for: label, stuck: state.stuck) {
            return await stick(id, slot: plan.slot, take: plan.take)
        }
        return await write({ TrunkLocal.stick($0, id: id) }, { try await $0.stick(id) })
    }

    /// 置き場なしで、おまかせの置き場の番号を添えて貼る（「ひとつ戻す」で元の所へ戻す・2026-10-19）。
    /// `take` はその番号を持つ古いラベルから移す（置き場が全部埋まっているとき）
    @discardableResult
    func stick(_ id: String, slot: Int, take: Bool = false) async -> Bool {
        await write({ TrunkLocal.stick($0, id: id, slot: slot, take: take) }, { try await $0.stick(id, slot: slot, take: take) })
    }

    /// 届いたラベルを**まとめて貼る**（2026-11-12 判断・案「ラベルが届いた」: 3 枚を貼るのに 5 回 → 1 回）。
    /// 1 枚ずつ今の口（`stick(_:)`＝おまかせの置き場 `stickPlan`）を続けて呼ぶ。サーバーの変更は無い。
    /// 途中で失敗したらそこで止め、貼れた id を返す（一言は `actionError`）。手持ちに無い id は飛ばす
    func stickAll(_ ids: [String]) async -> [String] {
        var done: [String] = []
        for id in ids {
            guard state?.pocket.contains(where: { $0.id == id }) == true else { continue }
            guard await stick(id) else { break }
            done.append(id)
        }
        return done
    }

    /// まとめて貼ったのを取り消す（貼った逆の順にはがして手持ちへ戻す）。戻せた数を返す
    @discardableResult
    func unstickAll(_ ids: [String]) async -> Int {
        var undone = 0
        for id in ids.reversed() where state?.stuck.contains(where: { $0.id == id }) == true {
            guard await unstick(id) else { break }
            undone += 1
        }
        return undone
    }

    @discardableResult
    func remove(_ id: String) async -> Bool {
        await write({ TrunkLocal.remove($0, id: id) }, { try await $0.remove(id) })
    }

    /// 作り直す（#706・全員・ラベルごとに3回）。**何回目かを添えて送る**（サーバーは同じ回の送り直しを二度数えない）。
    /// 新しい図柄が選ばれた状態で返る（選ばずに閉じたら、いま見ている図柄で決まる）。
    /// サーバーが対応していない（`custom` の欄が無い）・使い切った・手持ちに無いなら送らない
    @discardableResult
    func reroll(_ id: String) async -> Bool {
        guard let current = state, current.supportsLabelReroll || preview != nil,
              let label = current.pocket.first(where: { $0.id == id }), label.custom == nil, label.rerollsLeft > 0 else { return false }
        let n = label.rerolls + 1
        var refusedCode: String?
        let done = await write({ TrunkLocal.reroll($0, id: id, seed: TrunkSample.rerollSeed(label, n: n)) },
                               { try await $0.reroll(id, n: n) },
                               refusal: { refusedCode = $0.code; return nil })
        // 回数が合わない・使い切った（ほかの端末で作り直した・前の応答が届かなかった）と断られたら、サーバーの今を読み直す
        // （2026-11-23 確かめ役の指摘）。届かなかっただけなら読み直さず、同じ `n` を送り直せる（サーバーは二度数えない）。
        // 応答が届かないまま閉じたときは、サーバーで1回数えて種も替わっている——次に読んだときにその状態を映すだけ
        if !done, let code = refusedCode, ["rerollOrder", "noRerollsLeft", "custom", "notFound"].contains(code) {
            let message = actionError
            await load(offline: false)
            actionError = message
        }
        return done
    }

    /// 候補から選ぶ（押したらその場でサーバーへ・#706）。今の図柄と同じなら送らない
    @discardableResult
    func choose(_ id: String, seed: Int) async -> Bool {
        guard let label = state?.pocket.first(where: { $0.id == id }) else { return false }
        if label.seed == seed { return true }
        return await write({ TrunkLocal.choose($0, id: id, seed: seed) }, { try await $0.choose(id, seed: seed) })
    }

    /// 好きなデザインで作る（#706）。使える回数を1つ使う。同じデザインがもう付いていれば送らない
    @discardableResult
    func makeCustom(_ id: String, _ custom: TrunkLabelCustom) async -> Bool {
        guard let current = state, let label = current.pocket.first(where: { $0.id == id }) else { return false }
        if label.custom == custom { return true }
        return await write({ TrunkLocal.custom($0, id: id, custom: custom) }, { try await $0.custom(id, custom) })
    }

    @discardableResult
    func setModel(_ model: TrunkModel) async -> Bool {
        guard state?.model != model || state?.effectiveModel != model else { return true }
        return await write({ TrunkLocal.setModel($0, model) }, { try await $0.setModel(model) })
    }

    /// 型を押したらすぐ替え、知らせに「取り消す」を添える（2026-11-12 判断・案「型は押すとすぐ替わる」）。
    /// 取り消すと前の型へ戻す。同じ型なら何もしない
    func setModelUndoable(_ next: TrunkModel, toasts: ToastCenter) async {
        guard let before = state?.effectiveModel, before != next else { return }
        guard await setModel(next) else { return }
        toasts.show(TrunkText.modelChangedNotice(TrunkText.info(next).name),
                    undo: ToastCenter.Undo(title: TrunkText.undoTitle) { [weak self] in await self?.setModel(before) ?? false })
    }

    @discardableResult
    func setReceiveLabels(_ on: Bool) async -> Bool {
        guard state?.receiveLabels != on else { return true }
        return await write({ TrunkLocal.setReceive($0, on) }, { try await $0.setReceiveLabels(on) })
    }

    /// 手荷物タグの枠ごとの選びを置く（全部まとめて・2026-11-08）。**サーバーが対応していなければ送らない**
    /// （旧サーバーは欄を黙って捨てるので、「保存した」と言わない）。失敗したら状態を変えず、一言は `actionError`
    @discardableResult
    func setTagPicks(_ picks: [TrunkTagPick]) async -> Bool {
        guard let current = state, current.supportsTagPicks || preview != nil else { return false }
        let next = TrunkTagPick.normalized(picks)
        guard current.tagPicks != next else { return true }
        return await write({ TrunkLocal.setTagPicks($0, next) }, { try await $0.setTagPicks(next) })
    }

    // MARK: 自分の手で貼る（2026-10-17 次の版）

    /// 置き場つきで貼る
    @discardableResult
    func stick(_ id: String, at pos: TrunkPos) async -> Bool {
        await write({ TrunkLocal.stick($0, id: id, pos: pos) }, { try await $0.stick(id, at: pos) })
    }

    /// 貼ったラベルを置き直す
    @discardableResult
    func place(_ id: String, at pos: TrunkPos) async -> Bool {
        guard state?.stuck.first(where: { $0.id == id })?.pos != TrunkPlacement.clamp(pos) else { return true }
        return await write({ TrunkLocal.place($0, id: id, pos: pos) }, { try await $0.place(id, at: pos) })
    }

    /// 書き込みの最中なら終わるまで待つ（5 秒まで）。空いたら true
    func waitUntilIdle(timeout: Double = 5) async -> Bool {
        var waited = 0.0
        while busy && waited < timeout {
            try? await Task.sleep(nanoseconds: 50_000_000)
            waited += 0.05
        }
        return !busy
    }

    /// 置き直しの結果
    enum PlaceOutcome: Equatable {
        case saved
        /// 断られた・読めなかった（一言は `actionError`）
        case refused
        /// 別の書き込みが終わらず送れなかった（あとでやり直す）
        case busy
        /// 圏外・時間切れなどで送れなかった（置き場は残してやり直せる）
        case failed
        /// 同じラベルに、あとから新しい置き場が頼まれた（古い値は送らない）
        case superseded
    }

    /// ラベルごとの置き直しの番号（新しい頼みが来たら、待っている古い頼みは送らない）
    private var placeTickets = TrunkPlaceTickets()

    /// 置き直す。**書き込みの最中なら待ってから送る**（2026-10-17 の見直し: 黙って false で、回した向きが
    /// 保存されないことがあった）
    ///
    /// **同じラベルへの頼みは新しい方が勝つ**（閉じたあとの送り残しと、開き直した画面の新しい置き場がぶつかっても、
    /// 古い値で上書きしない・2026-10-17 の見直し）
    func placeWhenFree(_ id: String, at pos: TrunkPos) async -> PlaceOutcome {
        let ticket = placeTickets.issue(id)
        guard await waitUntilIdle() else { return .busy }
        guard placeTickets.isLatest(id, ticket) else { return .superseded }
        // 待つ間にはがした1枚は送らない（送ると「まだ貼っていない」と断られて一言が出る・2026-10-19）。
        // はがしたラベルは置き場を持たないので、断られたのと同じに数えて保存待ちから下ろす
        if let state, !state.stuck.contains(where: { $0.id == id }), state.pocket.contains(where: { $0.id == id }) {
            return .refused
        }
        if await place(id, at: pos) { return .saved }
        if actionError == nil { return .busy }
        return lastWriteRefused ? .refused : .failed
    }

    /// 待っている置き直しの頼みを取り下げる（「保存せずに閉じる」）。待っている古い頼みは `.superseded` で送らずに終わる
    func withdrawPlace(_ id: String) {
        _ = placeTickets.issue(id)
    }

    /// 置き場つきで貼る（書き込みの最中なら待ってから）
    func stickWhenFree(_ id: String, at pos: TrunkPos) async -> Bool {
        guard await waitUntilIdle() else { return false }
        return await stick(id, at: pos)
    }

    /// はがして手持ちに戻す（手持ちが上限なら一言）。
    ///
    /// **ずれてしまう置き場なしのラベルに、いま描いているおまかせの置き場の番号を添えて、1回で送る**
    /// （`TrunkPlacement.slotsBeforeUnstick`・2026-10-19 の直し: はがした所にほかのラベルが入り、別の所が空いていた）。
    /// サーバーがはがすのと同じ1回の書き込みで覚えるので、途中で止まって半分だけ書かれることも、応答の間に
    /// 並びがちらつくことも無い（画面は応答を1回映すだけ）。
    /// - Parameter overrides: 画面の上だけで動かしている置き場（自分の手で貼る画面の、保存を待っている分）
    @discardableResult
    func unstick(_ id: String, overrides: [String: TrunkPos] = [:]) async -> Bool {
        if let state, state.pocket.count >= state.limit, preview != nil {
            actionError = TrunkText.unstickFull
            return false
        }
        let slots = state.map { TrunkPlacement.slotsBeforeUnstick($0.stuck, removing: id, overrides: overrides) } ?? [:]
        let hadTagPick = state?.tagPicks.contains(.label(id)) ?? false
        let done = await write({ TrunkLocal.unstick($0, id: id, slots: slots) }, { try await $0.unstick(id, slots: slots) },
                               refusal: { $0.code == "full" ? TrunkText.unstickFull : nil })
        if done && hadTagPick { tagPickReset = true }
        return done
    }

    /// おまかせで並べる（空いている置き場に、手持ちの新しいものから順に貼る）。貼れた id を返す。
    /// 空きが無ければ一言を出して空を返す
    func autoArrange() async -> [String] {
        guard let state else { return [] }
        let plan = TrunkPlacement.autoArrange(pocket: state.pocket, stuck: state.stuck)
        guard !plan.isEmpty else {
            actionError = state.pocket.isEmpty ? TrunkText.noPocketLabels : TrunkText.noFreeSlot
            return []
        }
        var done: [String] = []
        for item in plan {
            guard await stick(item.id, at: item.pos) else { break }
            done.append(item.id)
        }
        return done
    }

    // MARK: カプセルの機械・部品（2026-10-17 次の版）

    /// 見本で回した回数（出る部品の並びを進める）
    private var previewDraws = 0

    /// 回す（硬貨1枚）。出た部品を返す（断られた・読めなければ nil で、一言は `actionError`）。
    /// 応答は状態を丸ごと返さないので、硬貨・部品だけを手元の状態に足す
    /// `offline`: 送る前から圏外と分かっている（そのときは送らず、硬貨は減っていないと言い切る）
    func gacha(offline: Bool = false) async -> TrunkGachaResult? {
        guard !busy, let current = state else { return nil }
        busy = true
        writeSerial += 1
        defer { busy = false }
        actionError = nil
        if preview != nil {
            guard let result = TrunkLocal.gacha(current, draw: previewDraws) else {
                actionError = TrunkText.refusal(code: "noCoins", fallback: Labels.Common.loadFailed)
                return nil
            }
            previewDraws += 1
            state = result.applied(to: current)
            return result
        }
        guard let service else { return nil }
        // 送る前から圏外: 送らない。サーバーに何も届いていないので「硬貨は減っていません」と言い切れる（2026-11-12 判断）
        if offline {
            actionError = TrunkGachaText.failed
            return nil
        }
        do {
            let result = try await service.gacha()
            state = result.applied(to: current)
            return result
        } catch is CancellationError {
            return nil
        } catch let refused as TrunkService.Refused {
            // サーバーの断り（硬貨が無い など）: 回っていない。読み直さない（今までどおり）。
            // 全部そろっている（409 allOwned・#763）ときだけは読み直す——ほかの端末で集め終えた手元の古い状態のままだと、
            // 機械が止まった形（「部品が全部そろいました」）に替わらない。読み直しても全部そろって見えない
            // （読めない・食い違う）ときは、黙らずに断りの一言を出す
            if refused.code == "allOwned" {
                let fresh = try? await service.state()
                if let fresh {
                    state = fresh.keepingPosts(from: state)
                    if TrunkPartsBoxText.allCollected(fresh.ownedParts) { return nil }
                }
            }
            actionError = Self.message(refused)
            return nil
        } catch {
            // 送ったあとに切れた・時間切れ（`APIError.unreachable` もここ）: 回ったかどうか分からない。
            // 硬貨と部品を読み直し、硬貨の数を前と比べて言い分ける（2026-11-12 判断・確かめ役の指摘:
            // 時間切れでも「硬貨は減っていません」と言っていた）
            var coinsAfter: Int?
            let fresh = try? await service.state()
            if let fresh {
                state = fresh.keepingPosts(from: state)
                coinsAfter = fresh.coins
            }
            actionError = TrunkGachaText.afterUnsure(coinsBefore: current.coins, coinsAfter: coinsAfter)
            return nil
        }
    }

    /// 付け替えを保存する
    @discardableResult
    func equip(_ equipped: TrunkEquipped) async -> Bool {
        guard state?.equipped != equipped else { return true }
        return await write({ TrunkLocal.equip($0, equipped) }, { try await $0.equip(equipped) })
    }

    // MARK: 部品箱の「押すとその場で付く」（先に絵を替える）

    /// 最後に頼まれた付け方の番号（新しい頼みが来たら、待っている古い頼みは送らない）
    private var equipTicket = 0
    /// 先に絵に出していて、まだ送り終わっていない付け方（無ければ nil）
    private var wantedEquip: TrunkEquipped?
    /// サーバーが最後に受け取った付け方（失敗したらここへ戻す）
    private var confirmedEquip: TrunkEquipped?

    /// **先に絵を替えてから送る**（2026-11-23 判断・確かめ役の指摘: 応答を待ってから絵を替えていたので、押してから
    /// 付くまで通信の分だけ間があった）。呼んだ時点で `state.equipped` を替え、送るのは返した `Task` の中。
    ///
    /// - 送りは1本ずつ（書き込みの最中なら `waitUntilIdle` で待つ）。**続けて押したら最後の付け方だけ送る**
    ///   （待っている間に新しい頼みが来た古い頼みは送らずに終わる）ので、送りがぶつからない
    /// - 送っている間に次を押したら、応答で絵を古い付け方に戻さない（最後に押した付け方を出したまま）
    /// - 断られた・圏外などで失敗したら、サーバーが最後に受け取った付け方へ絵を戻す（一言は `actionError`）
    @discardableResult
    func equipNow(_ equipped: TrunkEquipped) -> Task<Bool, Never> {
        guard let current = state else { return Task { false } }
        if wantedEquip == nil { confirmedEquip = current.equipped }
        equipTicket += 1
        writeSerial += 1
        let ticket = equipTicket
        let shown = TrunkLocal.equip(current, equipped)
        wantedEquip = shown.equipped
        state = shown
        return Task { @MainActor in await sendEquip(shown.equipped, ticket: ticket) }
    }

    private func sendEquip(_ equipped: TrunkEquipped, ticket: Int) async -> Bool {
        let idle = await waitUntilIdle()
        // 待つ間に新しい頼みが来た: 送るのは新しい方（絵はもう新しい付け方）
        guard ticket == equipTicket else { return true }
        guard idle else {
            revertEquip()
            if actionError == nil { actionError = Labels.Common.unreachable }
            return false
        }
        // 付けて、送る前に戻した（サーバーはもうこの付け方）: 送らない
        if equipped == confirmedEquip {
            wantedEquip = nil
            return true
        }
        // 先に絵を替えているので `equip` の「同じなら送らない」を通さず、そのまま送る
        let ok = await write({ TrunkLocal.equip($0, equipped) }, { try await $0.equip(equipped) })
        if ok, let saved = state?.equipped { confirmedEquip = saved }
        guard ticket == equipTicket else {
            // 送っている間に次を押した: 応答で古い付け方に戻さない（次の頼みが送る）
            if let wanted = wantedEquip, let now = state { state = now.copy(equipped: wanted) }
            return ok
        }
        if !ok { revertEquip() }
        wantedEquip = nil
        return ok
    }

    private func revertEquip() {
        if let confirmed = confirmedEquip, let now = state { state = now.copy(equipped: confirmed) }
        wantedEquip = nil
    }

    /// 「元に戻す」。**前の書き込みが終わるのを待ってから戻す**（2026-11-23 確かめ役の指摘: 通信中に押すと
    /// `write` が「書き込みの最中」で何もせずに失敗し、「取り消せませんでした」になっていた）
    func undoEquip(to before: TrunkEquipped) async -> Bool {
        _ = await waitUntilIdle()
        return await equipNow(before).value
    }
}
