import Foundation

/// すれちがいの置き場・電波・位置をつなぐ（2026-10-16）。
///
/// 呼ばれる所: 起動（`AppDelegate`・OS に起こされた回も）・人が決まった・前面／背面・設定を変えた。
/// 毎回「いま交換してよいか」（`PassStore.exchangeAllowed`）を決め直して、電波を載せる／止める
@MainActor
final class PassCoordinator {

    static let shared = PassCoordinator()

    private let store = PassStore.shared
    private let radio = PassRadio.shared
    private let places = PassPlaceFinder.shared
    private(set) var isForeground = false

    private init() {
        radio.onReceive = { [weak self] payload in
            MainActor.assumeIsolated { self?.receive(payload) }
        }
    }

    /// 起動したとき。**オンにしていた人だけ**電波を戻す（OS に起こされた回の復元もここから）
    func launch() {
        store.useLastUser()
        refresh()
    }

    /// 前面／背面が変わった
    func setForeground(_ value: Bool) {
        isForeground = value
        if value, store.settings.enabled { places.refresh() }
        refresh()
    }

    /// オンにした（説明の「オンにする」を押した）: 決め直して、まだなら Bluetooth の許可を尋ねる
    func turnedOn() {
        refresh()
        radio.requestAuthorization()
    }

    /// 決め直す（設定を変えた・人が替わった）
    func refresh(now: Date = Date()) {
        if store.exchangeAllowed(isForeground: isForeground, now: now), let payload = store.payload {
            // 版 3（券面つき）・版 2・版 1 を並べて出す（前のアプリとも交換できる・2026-10-17）
            radio.apply(payload: PassExchange.encodeV3(payload), v2: PassExchange.encode(payload),
                        legacy: PassExchange.encodeV1(payload), foreground: isForeground)
        } else {
            radio.stop()
        }
    }

    /// 前面で位置が取れた。今日は家から離れているかを覚える
    func noteFix(_ coords: Photo.Coords) {
        guard store.settings.enabled else { return }
        store.noteAway(PassExchange.isAway(current: coords, homePrefecture: store.homePrefecture))
        refresh()
    }

    /// 地名引きを待つ上限(秒)。受け取りの記録を背面で落とさない
    nonisolated static let placeLookupTimeout: TimeInterval = 4

    private func receive(_ payload: PassExchange.Payload) {
        let now = Date()
        // **いま交換してよい回だけ**（日をまたいだ・前面でなくなった）。場所を引く前に決める
        guard store.exchangeAllowed(isForeground: isForeground, now: now), store.accepts(payload, at: now) else { return }
        let fix = places.recentFix(now: now)
        // 🔴 地名引きは取り消せない外部の問い合わせで、背面で止められると返らない(2026-11-07)。数秒で諦めて、
        // 地名なしで綴じる(`FirstResult`)。待っている間に人が替わっていたら、別の人の帳に綴じない
        let owner = store.userId
        let places = places
        Task { @MainActor in
            let name: String?
            if let fix {
                name = await FirstResult.run(timeout: Self.placeLookupTimeout, fallback: nil) {
                    await places.placeName(for: fix)
                }
            } else { name = nil }
            guard store.userId == owner else { return }
            store.record(payload, at: now, placeName: name, place: fix)
        }
    }
}
