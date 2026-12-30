import Foundation

/// つなぐ係から見た電波（`PassRadio`）。試験では差し替える
@MainActor
protocol PassRadioLink: AnyObject, Sendable {
    /// 受け取った中身
    var onReceive: (@MainActor (PassExchange.Payload) -> Void)? { get set }
    /// 見つけた相手に、いま繋いでよいか（繋ぐ直前に聞く）
    var canConnect: (@MainActor () -> Bool)? { get set }
    func apply(payload next: Data?, v2: Data?, legacy: Data?, foreground: Bool)
    func stop()
    func requestAuthorization()
}

/// つなぐ係から見た位置（`PassPlaceFinder`）。試験では差し替える
@MainActor
protocol PassPlaceSource: AnyObject, Sendable {
    func recentFix(now: Date) -> Photo.Coords?
    func refresh()
    func placeName(for coords: Photo.Coords) async -> String?
}

/// すれちがいの置き場・電波・位置をつなぐ（2026-10-16）。
///
/// 呼ばれる所: 起動（`AppDelegate`・OS に起こされた回も）・人が決まった・前面／背面・設定を変えた・日付が変わった。
/// 毎回「いま交換してよいか」（`PassStore.exchangeAllowed`）を決め直して、電波を載せる／止める。
///
/// 2026-12-30 判断: 相手を見つけたときと受け取ったときにも決め直す。裏では日が替わってもこの係は呼ばれず、
/// 「旅のあいだ」の人の乗車券が次の日も出たままだった（近くに誰も来ない間は、アプリが起こされるまで残る）
@MainActor
final class PassCoordinator {

    static let shared = PassCoordinator()

    private let store: PassStore
    private let radio: any PassRadioLink
    private let places: any PassPlaceSource
    /// いまの時刻（試験が日をまたぐため）
    private let clock: () -> Date
    private(set) var isForeground = false

    init(store: PassStore = .shared, radio: any PassRadioLink = PassRadio.shared,
         places: any PassPlaceSource = PassPlaceFinder.shared, clock: @escaping () -> Date = { Date() }) {
        self.store = store
        self.radio = radio
        self.places = places
        self.clock = clock
        radio.onReceive = { [weak self] payload in self?.receive(payload) }
        radio.canConnect = { [weak self] in self?.canConnect() ?? false }
    }

    /// 起動したとき。**オンにしていた人だけ**電波を戻す（OS に起こされた回の復元もここから）
    func launch() {
        store.useLastUser()
        refresh()
    }

    /// 前面／背面が変わった
    func setForeground(_ value: Bool) {
        isForeground = value
        if value {
            store.rereadIfBlocked()
            askForFix()
        }
        refresh()
    }

    /// オンにした（説明の「オンにする」を押した）: 今日は家から離れているかを調べて決め直し、まだなら Bluetooth の
    /// 許可を尋ねる。
    ///
    /// 2026-12-30: 位置は前面に戻ったときにしか取っておらず、旅先でオンにした人は、一度アプリを閉じて開き直すまで
    /// 始まらなかった
    func turnedOn() {
        settleDistance()
        refresh()
        radio.requestAuthorization()
    }

    /// 居住地を読めた（設定・乗車券選び）。**都道府県が変わったら**、家からの距離を新しい居住地で決め直す
    func noteHome(_ text: String?) {
        let before = store.homePrefecture
        store.noteHome(text)
        guard store.homePrefecture != before else { return }
        settleDistance()
        refresh()
    }

    /// 家からの距離を決める。新しい位置があればその場で、無ければ取り直す（答えは `noteFix` に来る）
    private func settleDistance() {
        if let fix = places.recentFix(now: clock()) { noteFix(fix) } else { askForFix() }
    }

    /// 位置を1回取り直す（オンの人だけ。位置の許可があるときだけで、許可は尋ねない・`PassPlaceFinder.refresh`）
    private func askForFix() {
        guard store.settings.enabled else { return }
        places.refresh()
    }

    /// 自分の写真を消した・全員には見せなくした（非公開、範囲を絞った）。乗車券に選んでいる写真なら、配るのを止める
    func ownPhotosGone(_ ids: [String], for owner: String?) {
        let before = store.settings.heldPhotoId
        store.holdTicket(gone: ids, for: owner)
        if store.settings.heldPhotoId != before { refresh() }
    }

    /// 自分の写真を全員が見られると分かった（公開に戻した・サーバーの一覧にある）。止めていた乗車券ならまた配る
    func ownPhotosPublished(_ ids: [String], for owner: String?) {
        let before = store.settings.heldPhotoId
        store.releaseTicket(published: ids, for: owner)
        if store.settings.heldPhotoId != before { refresh() }
    }

    /// 自分の写真の公開か公開範囲を変えた。全員が見られる間だけ乗車券として配る
    func ownPhotoSaved(_ id: String, openToEveryone: Bool, for owner: String?) {
        if openToEveryone { ownPhotosPublished([id], for: owner) } else { ownPhotosGone([id], for: owner) }
    }

    /// 日付や時間帯が変わった。前の日の「家から離れている」はもう使えないので決め直し、
    /// 前面なら今日の位置を取り直す（旅先で0時をまたいだ人が止まったままにならない）
    func dayChanged() {
        refresh()
        if isForeground { askForFix() }
    }

    /// 決め直す（設定を変えた・人が替わった）
    func refresh() {
        if store.exchangeAllowed(isForeground: isForeground, now: clock()), let payload = store.payload {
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
        store.noteAway(PassExchange.isAway(current: coords, homePrefecture: store.homePrefecture), now: clock())
        refresh()
    }

    /// 地名引きを待つ上限(秒)。受け取りの記録を背面で落とさない
    nonisolated static let placeLookupTimeout: TimeInterval = 4

    /// 見つけた相手に繋いでよいか。
    /// - 交換してよくない（日をまたいだなど）: 電波を止める
    /// - 今日の上限まで受け取った: 繋がないだけ。**広告も探すのも止めない**——裏では日が替わっても始め直す機会が
    ///   無く、止めると次の日に受け取れない。相手はこちらの乗車券を今までどおり読める
    private func canConnect() -> Bool {
        let now = clock()
        guard store.exchangeAllowed(isForeground: isForeground, now: now) else {
            refresh()
            return false
        }
        return store.hasRoom(at: now)
    }

    private func receive(_ payload: PassExchange.Payload) {
        let now = clock()
        // **いま交換してよい回だけ**（日をまたいだ・前面でなくなった）。場所を引く前に決める
        guard store.exchangeAllowed(isForeground: isForeground, now: now) else {
            refresh()
            return
        }
        guard store.accepts(payload, at: now) else { return }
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
