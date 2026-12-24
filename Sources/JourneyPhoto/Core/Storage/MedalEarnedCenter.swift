import Foundation
import Combine

/// 新しい段のメダルを受け取ったことに気づき、全画面（`MedalEarnedView`）で1度だけ見せるための控え（板 Md3New・2026-12-22）。
///
/// - 比べるのは `GET /user/badges`（サーバーが数え直した答え）だけ。前に読んだ段を人ごとに端末に覚え、上がった分を見つける
/// - **最初の1回は覚えるだけで出さない**（アプリを新しくした直後に、前からの写真の分がまとめて付く）。サーバーが12種を
///   数え始めた最初の回も同じ
/// - 同時に何枚も上がったら、いちばん高い1枚だけ
/// - 出してよい時（投稿の途中・入力中・ほかの画面が出ている間は待つ）を決めるのは `MedalEarnedPresenter`
@MainActor
final class MedalEarnedCenter: ObservableObject {

    static let shared = MedalEarnedCenter()

    /// 見せる1枚
    struct Earned: Equatable, Identifiable {
        let badge: EarnedBadge
        let progress: BadgeProgress?
        /// 買った直後の Pro のメダルか（`offerPurchased`）。見せた鍵を覚えるのと、待ちきれなかったときの扱いが違う
        var fromPurchase = false
        var id: String { "\(badge.key)-\(badge.tier)" }
    }

    /// 前に読んだ段（端末に覚える形）
    struct Seen: Codable, Equatable {
        let tiers: [String: Int]
        /// 足した12種を数えるサーバーの答えだったか
        let countsNewKinds: Bool

        init(_ status: BadgeStatus) {
            tiers = status.badges.byKey.mapValues(\.tier)
            countsNewKinds = status.progress["photos"] != nil
        }
    }

    /// 出すのを待っている1枚
    @Published private(set) var pending: Earned?
    /// 出している1枚。**閉じたら**、買った直後の次の1枚（`purchaseQueue`）か、買ったあとの知らせ（`afterPurchase`）へ進む
    @Published var presented: Earned? {
        didSet { if oldValue != nil, presented == nil { advancePurchase() } }
    }
    /// 「いまの段を確かめて」の回数（メダルのプッシュが前面で届いた）
    @Published private(set) var checkRequests = 0

    private var userId: String?
    /// 買った直後に見せる残りの枚数（1枚ずつ見せる・サポーター章が先）
    private var purchaseQueue: [Earned] = []
    /// 買った直後の全画面を見終えたあとに出す知らせ（「Pro になりました」。全画面と重ならない順序にする）
    private var afterPurchase: (() -> Void)?
    /// 買った直後に見せた鍵を覚えるか（Debug の見本は覚えない）
    private var rememberPurchased = true
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    nonisolated static func key(_ userId: String) -> String { "medals.seen.\(userId)" }
    /// 買った直後に見せ終えた Pro のメダルの鍵（人ごと）。同じ取引が届き直しても1度しか見せない。
    /// `medals.seen` には入れない——あちらは「最初の1回は出さない」の目印で、鍵だけを書くと、まだ読んでいない人の
    /// 最初の読み込みが「覚えた後」に見えてしまう
    nonisolated static func shownKey(_ userId: String) -> String { "medals.purchased.\(userId)" }

    func requestCheck() { checkRequests += 1 }

    /// 人が替わったら、前の人の分を捨てる
    func noteUser(_ id: String?) {
        guard id != userId else { return }
        userId = id
        pending = nil
        purchaseQueue = []
        afterPurchase = nil
        rememberPurchased = true
        presented = nil
    }

    /// その人の段をまだ一度も覚えていないか（覚えていなければ、起動のときに1度だけ読んでおく）
    func needsBaseline(for userId: String) -> Bool { seen(userId) == nil }

    /// `GET /user/badges` を読んだ。上がった段があれば出す待ちに入れ、読んだ段を覚える
    func note(_ status: BadgeStatus, for userId: String?) {
        guard let userId, !userId.isEmpty else { return }
        noteUser(userId)
        let before = seen(userId), after = Seen(status)
        guard before != after else { return }
        defaults.set(try? JSONEncoder().encode(after), forKey: Self.key(userId))
        guard let before, let badge = Self.highest(before: before, after: after, badges: status.badges) else { return }
        // もっと高い1枚を待たせていれば、そちらを残す
        if let pending, pending.badge.tier > badge.tier { return }
        // 買った直後のメダルを待たせていれば、消さずに順番を待たせる
        if let waiting = pending, waiting.fromPurchase { purchaseQueue.insert(waiting, at: 0) }
        pending = Earned(badge: badge, progress: status.progress[badge.key])
    }

    /// 画面写真の見本（Debug の起動の鍵だけ・`PreviewSession.medalEarned`）。起動のあいだに1度だけ
    func offerPreview(_ badge: EarnedBadge) {
        guard !previewOffered else { return }
        previewOffered = true
        pending = Earned(badge: badge, progress: PreviewSession.badgeStatus?.progress[badge.key])
    }
    private var previewOffered = false

    /// **買った直後**の Pro のメダル（サポーター章と季節の章・`StoreService.purchasedMedals`）を、1枚ずつ見せる待ちに入れる。
    /// 課金の画面を閉じたあとに呼ぶ（購入の画面の上には重ねない）。見せるのは `.purchased` の購入だけ——復元と
    /// `Transaction.updates` では呼ばない。見せ終えた鍵は、出す時に覚え（`present`）、同じ鍵は2度見せない。
    /// `thanks` は全画面を見終えたあとに出す。見せるものが無ければすぐ、出せずに待たされたときは先に出す
    /// （`releasePurchaseThanks`・`dropPurchase`）。待たせている別のメダルがあれば消さず、そちらを先に出す。
    /// `remember: false` は Debug の見本（何度でも見せる）
    func offerPurchased(_ medals: [EarnedBadge], userId: String?, remember: Bool = true, thanks: (() -> Void)? = nil) {
        guard let userId, !userId.isEmpty else { thanks?(); return }
        noteUser(userId)
        let shown = remember ? Set(defaults.stringArray(forKey: Self.shownKey(userId)) ?? []) : []
        let fresh = medals.filter { !shown.contains($0.key) }
            .map { Earned(badge: $0, progress: nil, fromPurchase: true) }   // 進み具合は無い（「あと◯」の行は出ない）
        guard !fresh.isEmpty else { thanks?(); return }
        rememberPurchased = remember
        afterPurchase = thanks
        if pending == nil {
            purchaseQueue = Array(fresh.dropFirst())
            pending = fresh.first
        } else {
            purchaseQueue = fresh   // 先に待っている別のメダルのあと、1枚ずつ
        }
    }

    /// 買った直後のメダルを出せずに待たされている間に、「Pro になりました」の知らせだけ先に出す（1度だけ）
    func releasePurchaseThanks() {
        guard let thanks = afterPurchase else { return }
        afterPurchase = nil
        thanks()
    }

    /// 待ちきれなかった。買った直後のメダルは諦める（覚えない。あとで急に出さない）。知らせが残っていれば出す
    func dropPurchase() {
        purchaseQueue = []
        if pending?.fromPurchase == true { pending = nil }
        releasePurchaseThanks()
    }

    /// 買った直後の1枚を閉じた。次の1枚があれば待ちに入れ、無ければ知らせを出す
    private func advancePurchase() {
        if !purchaseQueue.isEmpty {
            if pending == nil { pending = purchaseQueue.removeFirst() }
        } else {
            releasePurchaseThanks()
        }
    }

    func present() {
        guard presented == nil, let next = pending else { return }
        pending = nil
        // 買った直後のメダルは、**実際に出す時に**1枚ずつ覚える（待っている間にアプリが終わっても、
        // 一度も見せないまま覚えてしまわない。Pro の章は棚の通常の道では出ない・2026-12-23）
        if next.fromPurchase, rememberPurchased, let userId { rememberShown(next.badge.key, userId: userId) }
        presented = next
    }

    private func rememberShown(_ key: String, userId: String) {
        let shown = Set(defaults.stringArray(forKey: Self.shownKey(userId)) ?? [])
        defaults.set(Array(shown.union([key])).sorted(), forKey: Self.shownKey(userId))
    }

    private func seen(_ userId: String) -> Seen? {
        defaults.data(forKey: Self.key(userId)).flatMap { try? JSONDecoder().decode(Seen.self, from: $0) }
    }

    /// 上がった段のうち、いちばん高い1枚（同じ段なら台帳の並びで先のもの）。
    /// 初期ユーザーと Pro のメダルは、贈る画面と買ったあとの画面が別にあるので入れない
    nonisolated static func highest(before: Seen, after: Seen, badges: BadgeSet) -> EarnedBadge? {
        guard before.countsNewKinds || !after.countsNewKinds else { return nil }
        return BadgeCatalog.kinds.filter { !$0.closed }
            .compactMap { badges[$0.key] }
            .filter { $0.tier > before.tiers[$0.key] ?? 0 }
            .reduce(nil) { best, next in best.map { next.tier > $0.tier ? next : $0 } ?? next }
    }
}
