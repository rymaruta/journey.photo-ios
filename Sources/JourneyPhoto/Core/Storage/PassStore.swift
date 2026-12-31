import Foundation
import Combine

/// すれちがいの置き場（受け取ったカードと設定・板「10 すれちがい」・2026-10-16）。
///
/// **端末の中だけ。** 置き場は Application Support/pass/<人>.json（iCloud のバックアップから外す）。
/// サーバーには何も送らない（2026-10-16 判断: サーバーを変えない）。人ごとに分ける
/// （同じ端末で人が替わったとき、前の人の帳を見せない・`OfflineTripStore` と同じ理由）。
///
/// **1つだけ持つ**（`shared`）。電波（`PassRadio`）は画面の無いときにも OS に起こされて
/// カードを受け取るので、SwiftUI の `@StateObject` ではなく、起動の最初（`AppDelegate`）から居る
/// この1つに書く。画面には `environmentObject(PassStore.shared)` で配る。
@MainActor
final class PassStore: ObservableObject {

    static let shared = PassStore()

    @Published private(set) var settings = PassSettings()
    @Published private(set) var encounters: [PassEncounter] = []
    /// 公開一覧に今ある、カードの写真（引けたものだけ。**ここに無い写真のカードは出さない**——
    /// 非公開にした・消した・ブロックした人の写真は公開一覧から落ちる）
    @Published private(set) var photos: [String: Photo] = [:]
    /// 公開一覧にあるかを確かめ終えた写真の id（一覧に無かった分も入る）。知らせを押した束を開くかを決める
    @Published private(set) var checkedPhotoIds: Set<String> = []
    /// カードの持ち主の公開プロフィール（名前・アイコン・居住地）
    @Published private(set) var owners: [String: UserProfile] = [:]
    /// 持ち主のプロフィールを引いた時刻（`owners` のうち、サーバーから引いた分だけ）
    private var ownersAt: [String: Date] = [:]
    /// 通知を押した（束を開く）合図。**数で持つ**（続けて2回押しても2回目が効く）
    @Published private(set) var openRequests = 0
    /// カードが届いた合図（ホームが「いま」を入れ直す）。夕方の知らせが前面で届いた・**すぐ届く形で綴じた**
    /// （2026-11-10: 前面で受け取ったカードを、次に前面へ戻るのを待たずに札へ出す）
    @Published private(set) var arrivals = 0
    private(set) var hasPendingOpen = false

    private(set) var userId: String?

    /// 設定が変わったあとに呼ぶ（人の ID・変わったあとの設定）。旅のトランクに入れた乗車券を揃える
    /// （`TrunkTicketSync`・起動のときに `JourneyPhotoApp` が付ける）。**ログインしていないときは呼ばない**
    var onSettingsChanged: ((String, PassSettings) -> Void)?

    /// 今日は家から離れているか（「旅のあいだ」・前面で位置が取れたときに覚える）
    private var away: (day: String, value: Bool)?
    /// 自分の居住地（プロフィールの自由入力・読めたときに覚える）。**背景の起動でも**家からの距離を
    /// 決められるように、帳と同じ置き場に持つ
    @Published private(set) var homeLocation: String?

    private let root: URL
    private let defaults: UserDefaults
    /// 日と時の区切り。**端末の時間帯に付いていく**（`.autoupdatingCurrent`）——この入れ物は起動からずっと1つなので、
    /// `.current` を持つと、違う国に着いてもアプリを終了するまで前の国の日付で「今日」を決めていた
    private let calendar: Calendar
    private let fileManager: FileManager
    /// 知らせを予約する（試験で差し替える）。`instant` はすぐ届く形の知らせ（`PassBundleNotifier.scheduleInstant`）、
    /// そうでなければ夕方の束（`PassBundleNotifier.schedule`）
    private let schedule: (_ day: String, _ at: Date, _ count: Int, _ instant: Bool) async -> Void
    /// すぐ届く形で、最後に知らせを鳴らした（予約した）時（`PassExchange.noticeDate`）。**帳と同じ置き場に持つ**——
    /// OS に起こされた起動は終わると落とされるので、覚えていないと次の1枚でまた鳴る
    private(set) var noticeAt: Date?
    /// 知らせを予約する順番待ち
    private let notices = PassNoticeQueue()

    static let lastUserKey = "journey-photo-pass-last-user"

    init(root: URL? = nil, defaults: UserDefaults = .standard, calendar: Calendar = .autoupdatingCurrent,
         fileManager: FileManager = .default,
         schedule: ((_ day: String, _ at: Date, _ count: Int, _ instant: Bool) async -> Void)? = nil) {
        self.root = root ?? Self.defaultRoot(fileManager)
        self.defaults = defaults
        self.calendar = calendar
        self.fileManager = fileManager
        self.schedule = schedule ?? { day, at, count, instant in
            if instant {
                await PassBundleNotifier.scheduleInstant(day: day, at: at, count: count)
            } else {
                await PassBundleNotifier.schedule(day: day, at: at, count: count)
            }
        }
    }

    static func defaultRoot(_ fileManager: FileManager = .default) -> URL {
        (fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory).appendingPathComponent("pass", isDirectory: true)
    }

    private func fileURL(for userId: String) -> URL {
        root.appendingPathComponent(OfflineTripStore.hex(userId) + ".json")
    }

    /// 退会した人の帳と設定を消す（`AccountLocalData`）
    static func removeData(for userId: String, root: URL? = nil, defaults: UserDefaults = .standard,
                           fileManager: FileManager = .default) {
        guard !userId.isEmpty else { return }
        let base = root ?? defaultRoot(fileManager)
        let file = base.appendingPathComponent(OfflineTripStore.hex(userId) + ".json")
        try? fileManager.removeItem(at: file)
        try? fileManager.removeItem(at: file.appendingPathExtension("corrupt"))   // 退避した壊れた帳も消す
        if defaults.string(forKey: lastUserKey) == userId { defaults.removeObject(forKey: lastUserKey) }
        PassBundleNotifier.cancelAll()
    }

    // MARK: - 人の切り替え

    func use(userId: String?) {
        let id = userId.flatMap { $0.isEmpty ? nil : $0 }
        defaults.set(id, forKey: Self.lastUserKey)
        switchTo(id)
    }

    /// 前に使っていた人（OS に起こされた起動で、まだログインの確認が済んでいない回）
    func useLastUser() {
        switchTo(defaults.string(forKey: Self.lastUserKey))
    }

    private func switchTo(_ id: String?) {
        guard id != userId else { return }
        if userId != nil, id != userId {
            // 前の人の夕方の知らせを次の人に鳴らさない
            PassBundleNotifier.cancelAll()
            notices.drop()
        }
        userId = id
        saveBlocked = false
        photos = [:]
        checkedPhotoIds = []
        owners = [:]
        ownersAt = [:]
        away = nil
        homeLocation = nil
        noticeAt = nil
        if let id { open(id) } else { fill(with: nil) }
    }

    /// 在るのに読めなかった帳（端末を再起動してから一度もロックを解いていない・`saveBlocked`）を読み直す。
    /// 前面に戻ったときに呼ぶ。前は、人が替わるかアプリを起動し直すまで、オフで空の帳のままだった（2026-12-30）
    func rereadIfBlocked() {
        guard saveBlocked, let userId else { return }
        saveBlocked = false
        open(userId)
    }

    /// 帳を読んで開く
    private func open(_ id: String) {
        fill(with: load(id))
        // 前の版で受け取って、まだ夕方を待っていたカード（「すぐ」の人）は、ここで届いた扱いにする
        catchUpInstant()
        // 人を替える・期限切れで止めるときに夕方の知らせを消したので、まだ届いていない束の分を予約し直す
        rescheduleNotices()
    }

    /// 読んだ帳を手元に入れる（無ければ空の帳・既定の設定）
    private func fill(with file: File?) {
        guard let file else {
            settings = PassSettings()
            encounters = []
            return
        }
        settings = file.settings
        encounters = file.encounters
        homeLocation = file.homeLocation
        noticeAt = file.noticeAt
        for (id, note) in file.owners ?? [:] {
            guard let profile = note.profile(userId: id) else { continue }
            owners[id] = profile
            ownersAt[id] = note.at
        }
        if let day = file.awayDay, let value = file.awayValue { away = (day, value) }
    }

    // MARK: - 設定

    /// 保存してよいひとこと。連絡先の形は空にする（判定は保存後の字で・`ContactText.normalize`）
    private static func keptNote(_ text: String) -> String {
        let cleaned = PassExchange.cleanNote(text)
        return PassExchange.containsContact(cleaned) ? "" : cleaned
    }

    /// 保存してよい区間の字。空と連絡先の形は nil（自動の形に戻す）
    private static func keptLabel(_ text: String) -> String? {
        let cleaned = PassExchange.cleanLabel(text)
        guard !cleaned.isEmpty, !PassExchange.containsContact(cleaned) else { return nil }
        return cleaned
    }

    /// 帳から読めている設定。ログインしていない間と、帳を読めていない間（`saveBlocked`）は nil
    var loadedSettings: PassSettings? { userId == nil || saveBlocked ? nil : settings }

    /// 設定を変える。**ログインしていなければ何もしない**（誰の乗車券か決まらない）
    func update(_ change: (inout PassSettings) -> Void) {
        guard userId != nil else { return }
        var next = settings
        change(&next)
        next.note = Self.keptNote(next.note)
        next.originLabel = next.originLabel.flatMap { Self.keptLabel($0) }
        next.destinationLabel = next.destinationLabel.flatMap { Self.keptLabel($0) }
        guard next != settings else { return }
        let previous = settings
        settings = next
        if !next.enabled {
            PassBundleNotifier.cancelAll()
            notices.drop()
        }
        save()
        if next.enabled {
            // 届き方を「すぐ」に替えた（オフの間に替えて、いまオンにした）: 夕方を待っていた分をいま届ける
            let turnedOn = !previous.enabled
            if turnedOn || previous.deliveryMode != .instant { catchUpInstant() }
            // オフにした時に夕方の知らせを消してある。まだ届いていない分を予約し直す（2026-12-30）
            if turnedOn { rescheduleNotices() }
        }
        if let userId { onSettingsChanged?(userId, next) }
    }

    /// 電波に載せる写真。**ログインしていて、オンで、乗車券を選んであるときだけ**
    private var sendingPhotoId: String? {
        guard userId != nil, settings.enabled else { return nil }
        return settings.livePhotoId
    }

    /// 電波に載せる中身（`sendingPhotoId` があるときだけ）
    var payload: PassExchange.Payload? {
        guard let photoId = sendingPhotoId else { return nil }
        // 連絡先の形の字は載せない（前の版で書いて残っている字も・2026-10-16 owner の決定・`PassExchange.shareable`）
        return PassExchange.Payload(photoId: photoId, showsFrom: settings.showsFrom,
                                    note: PassExchange.shareable(settings.note),
                                    origin: PassExchange.shareable(settings.originLabel ?? ""),
                                    destination: PassExchange.shareable(settings.destinationLabel ?? ""),
                                    face: settings.faceStyle ?? PassTicketFaceStyle.mars.rawValue)
    }

    /// 乗車券に選んでいる写真を、この端末で消した・非公開にした・公開範囲を絞った。全員には見られない写真を配らない。
    /// 選んだ写真は覚えたままなので、公開に戻せばまた配る（`releaseTicket`）。
    ///
    /// 2026-12-30 判断: 止めるのは確かに消えたと分かる時だけ。公開一覧に無いだけでは止めない（載せたばかりの
    /// 写真や、圏外の古い控えでも「無い」になる）。Web や別の端末で消した分はここでは分からない
    /// - Parameter owner: 消した・戻した時の人。待っている間に人が替わっていたら書かない
    func holdTicket(gone photoIds: [String], for owner: String?) {
        guard let userId, userId == owner, let card = settings.cardPhotoId, photoIds.contains(card) else { return }
        update { $0.heldPhotoId = card }
    }

    /// 写真を公開に戻した（公開中だと分かった）。止めていた乗車券をまた配る
    func releaseTicket(published photoIds: [String], for owner: String?) {
        guard let userId, userId == owner, let held = settings.heldPhotoId, photoIds.contains(held) else { return }
        update { $0.heldPhotoId = nil }
    }

    /// 自分の居住地を覚える。画面からは `PassCoordinator.noteHome` を呼ぶ（距離も決め直す）
    func noteHome(_ text: String?) {
        guard userId != nil else { return }
        let value = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        let next = (value?.isEmpty ?? true) ? nil : value
        guard next != homeLocation else { return }
        let before = homePrefecture
        homeLocation = next
        // 前の居住地で決めた「家から離れている」を、新しい居住地に使わない
        if homePrefecture != before { away = nil }
        save()
    }

    /// 自分の居住地の都道府県（「旅のあいだ」・乗車券の表の「〇〇から」）
    var homePrefecture: String? { PassExchange.homePrefecture(homeLocation) }

    /// 今日は家から離れているかを覚える（前面で位置が取れた・分からなかった）
    func noteAway(_ value: Bool?, now: Date = Date()) {
        guard let value else { return }
        let day = PassExchange.dayKey(now, calendar: calendar)
        if let away, away.day == day, away.value == value { return }
        away = (day, value)
        save()
    }

    /// 今日、家から離れているか。**今日の分を覚えていなければ nil**（分からない日は交換しない）
    func awayToday(now: Date = Date()) -> Bool? {
        guard let away, away.day == PassExchange.dayKey(now, calendar: calendar) else { return nil }
        return away.value
    }

    /// いま交換してよいか（オン・乗車券あり・「いつ」の決まり）
    func exchangeAllowed(isForeground: Bool, now: Date = Date()) -> Bool {
        guard sendingPhotoId != nil else { return false }
        return PassExchange.allowsExchange(mode: settings.mode, isForeground: isForeground,
                                           awayFromHome: awayToday(now: now))
    }

    // MARK: - 受け取る

    /// この中身を受け取るか（**場所を引く前に**決める——要らない回に位置や地名を引かない）。
    /// 自分の乗車券・同じ日に同じ写真・1日の上限を超えた回は受け取らない
    func accepts(_ payload: PassExchange.Payload, at date: Date = Date()) -> Bool {
        guard userId != nil, settings.enabled else { return false }
        if payload.photoId == settings.cardPhotoId { return false }
        let sameDay = sameDayCards(at: date)
        guard sameDay.count < PassExchange.dailyLimit else { return false }
        return !sameDay.contains { $0.photoId == payload.photoId }
    }

    /// 1日の上限（`PassExchange.dailyLimit`）まで、まだ受け取れるか。数え方は `accepts` と同じ
    func hasRoom(at date: Date) -> Bool {
        sameDayCards(at: date).count < PassExchange.dailyLimit
    }

    /// `date` に受け取る分と同じ日に届く（届いた）カード
    private func sameDayCards(at date: Date) -> [PassEncounter] {
        let deliverAt = PassExchange.deliveryDate(for: date, delivery: settings.deliveryMode, calendar: calendar)
        guard let day = calendar.gregorianKeepingZone.dateInterval(of: .day, for: deliverAt) else { return [] }
        return encounters.filter { $0.deliverAt >= day.start && $0.deliverAt < day.end }
    }

    /// 受け取ったカードを綴じる。**時刻は時の単位・場所は 0.1 度に丸めて**持つ。
    ///
    /// 届き方（`PassSettings.deliveryMode`・2026-11-10）:
    /// - すぐ: 届く時は `metHour`（いま以前）なので、綴じたその場で帳とホームの札に出る。知らせはまとめる（`announceInstant`）
    /// - 夕方にまとめて: その日（18 時を過ぎたら次の日）の 18 時。束の知らせを予約し直す
    @discardableResult
    func record(_ payload: PassExchange.Payload, at date: Date = Date(),
                placeName: String? = nil, place: Photo.Coords? = nil) -> PassEncounter? {
        guard accepts(payload, at: date) else { return nil }
        let delivery = settings.deliveryMode
        let deliverAt = PassExchange.deliveryDate(for: date, delivery: delivery, calendar: calendar)
        let coarse = place.map(PassExchange.coarse)
        let card = PassEncounter(id: UUID().uuidString, photoId: payload.photoId, note: payload.note,
                                 showsFrom: payload.showsFrom,
                                 metHour: PassExchange.hourStart(date, calendar: calendar),
                                 deliverAt: deliverAt,
                                 placeName: placeName, placeLat: coarse?.lat, placeLng: coarse?.lng,
                                 number: (encounters.map(\.number).max() ?? 0) + 1,
                                 opened: false, ownerId: nil,
                                 originLabel: payload.origin.isEmpty ? nil : payload.origin,
                                 destinationLabel: payload.destination.isEmpty ? nil : payload.destination,
                                 // 券面の番号はそのまま持つ（見せるときに相手が Pro かを確かめる・知らない番号はマルス券）
                                 face: payload.face == PassTicketFaceStyle.mars.rawValue ? nil : payload.face,
                                 metOffset: calendar.timeZone.secondsFromGMT(for: date),
                                 // 連絡先の形は受け取った時に一度だけ判定して持つ（描くたびに判定し直さない）
                                 noteContact: PassExchange.containsContact(payload.note),
                                 originContact: PassExchange.containsContact(payload.origin),
                                 destinationContact: PassExchange.containsContact(payload.destination))
        encounters.append(card)
        save()
        switch delivery {
        case .instant:
            // 前面ならホームの札をすぐ出し直す（`GalleryView` が「いま」を入れ直して写真を引く）
            arrivals += 1
            announceInstant(now: date)
        case .evening:
            let day = PassExchange.dayKey(deliverAt, calendar: calendar)
            let count = encounters.filter { PassExchange.dayKey($0.deliverAt, calendar: calendar) == day }.count
            queueNotice(.evening, day: day, at: deliverAt, count: count)
        }
        return card
    }

    /// すぐ届く形の知らせ。**すれちがうたびに鳴らさない**: 最初の1枚はすぐ、その後 15 分の間に届いた分は
    /// 間の終わりに1回（`PassExchange.noticeDate`）。数はまだ開いていない、見せてよい枚数（`instantNoticeCount`）。
    /// 0 枚なら鳴らさない（鳴らした時も進めない）。
    ///
    /// **2026-11-10 判断（確かめ役の指摘）: 識別子の日は、いまではなく予約の時（`at`）から取る。** いまの日で取ると、
    /// 23:55 の1枚で 00:05 に予約した後、00:02 の1枚が同じ 00:05 の予約に足すときに識別子が次の日になり、
    /// 前の日の予約と別の1本として同じ時に2回鳴った。予約の時で取れば、同じ時の知らせはいつも同じ識別子で置き換わる。
    /// 前の日の予約を消して入れ直す形より、消し忘れ・消す範囲（`cancelAll` の今日と次の日）の食い違いが起きない
    private func announceInstant(now: Date) {
        let count = instantNoticeCount(now: now)
        guard count > 0 else { return }
        let at = PassExchange.noticeDate(now: now, last: noticeAt)
        if at != noticeAt {
            noticeAt = at
            save()
        }
        let day = PassExchange.dayKey(at, calendar: calendar)
        queueNotice(.instant, day: day, at: at, count: count)
    }

    /// 知らせの予約を列に並べる（順番と、消した後に入れない守りは `PassNoticeQueue`）
    private func queueNotice(_ kind: PassNoticeQueue.Kind, day: String, at date: Date, count: Int) {
        let owner = userId
        let schedule = schedule
        notices.add(kind, isWanted: { [weak self] in
            guard let self else { return false }
            return self.userId == owner && self.settings.enabled
        }, schedule: { await schedule(day, date, count, kind == .instant) })
    }

    /// すぐ届く形の知らせに書く枚数: 届いていて、まだ開いていないカードのうち、**端末で分かる範囲で見せないもの**
    /// （通報した写真・自分で消した／非公開にした写真・ブロックした人・自分）を除いた数。
    ///
    /// **2026-11-10 判断（確かめ役の指摘）: ホームの札と同じ「見せない」の控え（`ModerationStore` が人ごとに端末へ
    /// 残したもの）を、ここで読み直して使う。** OS に起こされた背景の起動では画面（`JourneyPhotoApp` の
    /// `ModerationStore`）が居ないことがあるので、配られた1つには頼らない。
    /// ただし札は「公開一覧に今ある写真」だけを出す（`isVisible`）が、届いたばかりのカードは写真をまだ引いて
    /// いない（背景では網に出ない）。ここで同じ判定をすると、届いた直後は必ず 0 枚になって鳴らない。だから
    /// 公開一覧での判定はせず、持ち主は前に引いた同じ写真のカードから分かるときだけ使う。
    /// 前に引いて一覧に無かったカード（`photoMissing`）は、ホームにも出ないので数えない（2026-12-30）
    func instantNoticeCount(now: Date) -> Int {
        guard let userId else { return 0 }
        let moderation = ModerationStore(defaults: defaults)
        moderation.use(userId: userId)
        let hiding = moderation.snapshot
        var owners: [String: String] = [:]
        for card in encounters { if let owner = card.ownerId { owners[card.photoId] = owner } }
        return encounters.filter { card in
            guard !card.opened, card.photoMissing != true, card.deliverAt <= now,
                  !hiding.reported.contains(card.photoId), !hiding.gone.contains(card.photoId) else { return false }
            guard let owner = card.ownerId ?? owners[card.photoId] else { return true }
            return owner != userId && !hiding.blocked.contains(owner)
        }.count
    }

    /// 「すぐ」の人で、まだ夕方を待っているカード（前の版で受け取った・夕方から替えた）を、いま届いた扱いにする。
    /// 夕方の束の予約は消し、すぐ届く形で1回知らせる
    func catchUpInstant(now: Date = Date()) {
        guard settings.enabled, settings.deliveryMode == .instant else { return }
        var moved = false
        for i in encounters.indices where encounters[i].deliverAt > now {
            encounters[i].deliverAt = min(encounters[i].metHour, now)
            moved = true
        }
        guard moved else { return }
        save()
        PassBundleNotifier.cancelEvening(calendar: calendar, now: now)
        notices.drop([.evening])
        arrivals += 1
        announceInstant(now: now)
    }

    /// まだ届いていない束の知らせを予約し直す（オンのときだけ・日ごとに1つ・枚数つき）。
    /// **前の予約は消してから入れる**——違う時間帯の国で作った予約は識別子の日が違い、残すと同じ束で2回鳴る
    func rescheduleNotices(now: Date = Date()) {
        guard settings.enabled else { return }
        let pending = Dictionary(grouping: encounters.filter { $0.deliverAt > now }) {
            PassExchange.dayKey($0.deliverAt, calendar: calendar)
        }
        guard !pending.isEmpty else { return }
        PassBundleNotifier.cancelEvening(calendar: calendar, now: now)
        notices.drop([.evening])
        for (day, cards) in pending {
            guard let at = cards.map(\.deliverAt).min() else { continue }
            queueNotice(.evening, day: day, at: at, count: cards.count)
        }
    }

    // MARK: - 見せる

    /// 見せてよいカードか: 届いていて・写真が公開一覧に今あり・通報した写真ではなく・持ち主をブロックしておらず・
    /// 自分ではない
    func isVisible(_ card: PassEncounter, blocked: Set<String>, reported: Set<String> = [],
                   now: Date = Date()) -> Bool {
        guard card.deliverAt <= now, !reported.contains(card.photoId), let photo = photos[card.photoId] else { return false }
        guard let owner = photo.userId ?? photo.uploadedBy else { return false }
        return owner != userId && !blocked.contains(owner)
    }

    /// 帳に綴じたカード（届いたもの・見せてよいもの）
    func book(blocked: Set<String>, reported: Set<String> = [], now: Date = Date()) -> [PassEncounter] {
        encounters.filter { isVisible($0, blocked: blocked, reported: reported, now: now) }
    }

    /// まだ開いていない束（届いたもの・見せてよいもの）
    func unopened(blocked: Set<String>, reported: Set<String> = [], now: Date = Date()) -> [PassEncounter] {
        book(blocked: blocked, reported: reported, now: now).filter { !$0.opened }.sorted { $0.number < $1.number }
    }

    /// 画面から: 「見せない」の写し（ブロック・通報）で絞る
    func book(hiding: ModerationSnapshot, now: Date = Date()) -> [PassEncounter] {
        book(blocked: hiding.blocked, reported: hiding.reported, now: now)
    }

    func unopened(hiding: ModerationSnapshot, now: Date = Date()) -> [PassEncounter] {
        unopened(blocked: hiding.blocked, reported: hiding.reported, now: now)
    }

    /// ひとことを伏せる／出す（カードの「…」・この端末だけ）
    func setNoteHidden(_ id: String, _ hidden: Bool) {
        guard let i = encounters.firstIndex(where: { $0.id == id }), (encounters[i].noteHidden ?? false) != hidden else { return }
        encounters[i].noteHidden = hidden
        save()
    }

    /// 区間の字を伏せる／出す（伏せたら自動の形に戻す・この端末だけ）
    func setLabelsHidden(_ id: String, _ hidden: Bool) {
        guard let i = encounters.firstIndex(where: { $0.id == id }), (encounters[i].labelsHidden ?? false) != hidden else { return }
        encounters[i].labelsHidden = hidden
        save()
    }

    /// ひとことを通報できた: 印を付け、そのひとことを伏せる（2026-10-16 の読み直し）
    func markNoteReported(_ id: String) {
        guard let i = encounters.firstIndex(where: { $0.id == id }) else { return }
        encounters[i].noteReported = true
        encounters[i].noteHidden = true
        // 区間の字も同じ通報に入れて送ったので、一緒に伏せる（自動の形に戻る）
        encounters[i].labelsHidden = true
        save()
    }

    /// 帳から外す（カードの「…」）。**記録ごと消す**（次に同じ人とすれちがえば、また届く）
    func remove(_ id: String) {
        let before = encounters.count
        encounters.removeAll { $0.id == id }
        if encounters.count != before { save() }
    }

    /// 届いたカードの数（見せるかは問わない）。増えたら写真を引き直す合図（ホームと帳の `.task(id:)`）
    func deliveredCount(now: Date = Date()) -> Int {
        encounters.filter { $0.deliverAt <= now }.count
    }

    /// 届いたカードがあるか（写真を引きに行くかを決める）
    func hasDelivered(now: Date = Date()) -> Bool {
        encounters.contains { $0.deliverAt <= now }
    }

    /// 届いた未開封のカードがあるか（見せられるかは問わない）
    func hasUnopened(now: Date = Date()) -> Bool {
        encounters.contains { !$0.opened && $0.deliverAt <= now }
    }

    /// 届いた未開封のカードに、まだ公開一覧で確かめていない物があるか
    func hasUnchecked(now: Date = Date()) -> Bool {
        encounters.contains { !$0.opened && $0.deliverAt <= now && !checkedPhotoIds.contains($0.photoId) }
    }

    func markOpened(_ ids: [String]) {
        let set = Set(ids)
        var changed = false
        for i in encounters.indices where set.contains(encounters[i].id) && !encounters[i].opened {
            encounters[i].opened = true
            changed = true
        }
        if changed {
            save()
            // 束を開いた: まだ鳴っていないすぐ届く形の知らせ（開く前の枚数）を後から鳴らさない
            PassBundleNotifier.cancelPendingInstant(calendar: calendar)
            notices.drop([.instant])
        }
    }

    /// 届いたカードの写真と持ち主を引く。**写真は公開一覧から**（ブロックした人・通報した写真・
    /// 自分で消した写真は一覧の側で落ちている）。公開範囲を絞った写真はカードにしない
    ///
    /// **持ち主は1人1要求なので、要る分だけ引く**（`PassOwnerFetch.ids`）。前は帳の全員を、アプリを開き直すたびに
    /// ホームで引いていた（100人とすれちがった人は、起動のたびに100本）。引いた分は帳と同じ置き場に覚える
    /// - Returns: 写真の一覧を読めなかったら（取り消された回も）false（すれちがい帳が「まだありません」と言わずに失敗と「もう一度」を出す・2026-12-12）
    @discardableResult
    func resolve(gallery: PublicGalleryService, profiles: ProfileService, scope: PassOwnerFetch.Scope = .book,
                 now: Date = Date()) async -> Bool {
        let owner = userId
        let due = encounters.filter { $0.deliverAt <= now }
        guard owner != nil, !due.isEmpty else { return true }
        guard let list = try? await gallery.fetchPhotosTagged() else { return false }
        // 取り消された回に返るのは、端末に残した古い一覧のことがある。それで「一覧に無い」と決めない（2026-12-30）
        guard !Task.isCancelled else { return false }
        guard userId == owner else { return true }
        let found = applyResolved(all: list.photos, confirmed: list.confirmed, now: now)
        let shown = encounters.filter { $0.deliverAt <= now && found[$0.photoId] != nil }
        var fetched = false
        for id in PassOwnerFetch.ids(for: shown, scope: scope, fetchedAt: ownersAt, now: now) {
            // 画面を離れて取り消された（残りは次に開いたときに引く）
            guard !Task.isCancelled else { break }
            guard let profile = try? await profiles.publicProfile(userId: id) else { continue }
            guard userId == owner else { return true }
            owners[id] = profile
            ownersAt[id] = now
            fetched = true
        }
        if fetched { save() }
        return true
    }

    /// 公開一覧（`all`）から、届いたカードの写真と持ち主を決める。**一覧に無い写真のカードは見せない**
    /// （次に引いたときに一覧へ戻っていれば、また見える）。返すのは引けた写真
    ///
    /// - Parameter confirmed: 網で確かめた一覧か。端末に残した古い一覧（圏外、サーバーの不調）なら false で、
    ///   載っていない写真を「無い」と決めない（載せたばかりの写真かもしれない・2026-12-30）
    @discardableResult
    func applyResolved(all: [Photo], confirmed: Bool = true, now: Date = Date()) -> [String: Photo] {
        let wanted = Set(encounters.filter { $0.deliverAt <= now }.map(\.photoId))
        var found: [String: Photo] = [:]
        for photo in all where wanted.contains(photo.id) && PassExchange.isPublicCard(photo) {
            found[photo.id] = photo
        }
        photos = found
        let checked = confirmed ? wanted : checkedPhotoIds.intersection(wanted).union(found.keys)
        if checkedPhotoIds != checked { checkedPhotoIds = checked }
        var changed = false
        for i in encounters.indices where wanted.contains(encounters[i].photoId) {
            let missing: Bool? = found[encounters[i].photoId] == nil ? true : nil
            if encounters[i].photoMissing != missing, confirmed || missing == nil {
                encounters[i].photoMissing = missing
                changed = true
            }
            guard let photo = found[encounters[i].photoId],
                  let ownerId = photo.userId ?? photo.uploadedBy,
                  encounters[i].ownerId != ownerId else { continue }
            encounters[i].ownerId = ownerId
            changed = true
        }
        if changed { save() }
        return found
    }

    /// 帳のための持ち主の名前と都道府県（**相手が出すと決めた都道府県だけ**）
    var ownerNames: [String: String] { owners.mapValues(\.name) }

    func prefecture(for card: PassEncounter) -> String? {
        guard card.showsFrom, let owner = card.ownerId else { return nil }
        return PassExchange.homePrefecture(owners[owner]?.homeLocation)
    }

    var ownerPrefectures: [String: String] {
        owners.compactMapValues { PassExchange.homePrefecture($0.homeLocation) }
    }

    // MARK: - 通知を押した

    func noteArrival() { arrivals += 1 }

    func requestOpen() {
        hasPendingOpen = true
        openRequests += 1
    }

    /// 押された分を受け取る（1回だけ）
    func takePendingOpen() -> Bool {
        defer { hasPendingOpen = false }
        return hasPendingOpen
    }

    // MARK: - 見本（絵の撮影・Debug のみ）

    /// 見本のカードを入れる（`PreviewSession.passSample`・Debug のみ）。公開一覧の写真から作る。
    /// **起動のたびに入れ直す**（前の回に開いた印が残ると、ホームの札が出ず絵が撮れない）
    ///
    /// 2〜6枚目は特別な券面（01・06・10・21・26）にし、その持ち主を**端末の中だけ** Pro の姿にする（2026-10-17・
    /// 帳の札とホームの束で券面の地が分かるかを撮る）。1枚目はマルス券のまま（束を開いた最初の表の絵）。
    /// ホームの束は1〜3枚目で、いちばん上に重なるのは `PassMiniStack` の `ForEach` の最後＝3枚目（06 大圏航路）
    func seedPreview(photos: [Photo], now: Date = Date()) {
        let photoIds = photos.map(\.id)
        guard userId != nil, !photoIds.isEmpty else { return }
        let names = ["京都市", "京都市", "金沢市", "札幌市", "京都市", "鳥取市", "京都市"]
        encounters = photoIds.prefix(7).enumerated().map { index, id in
            let met = now.addingTimeInterval(-Double(3 + index) * 3600)
            return PassEncounter(
                id: UUID().uuidString, photoId: id, note: index == 0 ? "夕方の街を歩くのが好き" : "",
                showsFrom: true, metHour: PassExchange.hourStart(met, calendar: calendar),
                deliverAt: now.addingTimeInterval(-60), placeName: names[index % names.count],
                placeLat: 35.0, placeLng: 135.8, number: index + 1, opened: false, ownerId: nil,
                // 1枚目は和文2字と和文4字の区間（字数が違っても発・着の大きさがそろい、矢印が中央に来るかを撮る）
                originLabel: index == 0 ? "東京" : nil, destinationLabel: index == 0 ? "フランス" : nil,
                face: (1...5).contains(index) ? UInt8(index) : nil)
        }
        #if DEBUG
        for (index, photo) in photos.prefix(7).enumerated() where (1...5).contains(index) {
            guard let owner = photo.userId ?? photo.uploadedBy, owners[owner] == nil else { continue }
            let fields: [String: Any] = ["userId": owner, "displayName": photo.displayName ?? "", "pro": true, "passFace": true]
            guard let data = try? JSONSerialization.data(withJSONObject: fields) else { continue }
            owners[owner] = try? JSONDecoder.api.decode(UserProfile.self, from: data)
        }
        #endif
        settings.enabled = true
        // 自分のカードの見本（乗車券を選ぶ画面）も同じ区間・裏のひとことつきで撮る
        settings.setOrigin(.custom, text: "東京")
        settings.setDestination(custom: true, text: "フランス")
        if settings.note.isEmpty { settings.note = "霧の朝が好きです" }
        save()
        // 見本を入れた人を覚える（次に見本なしで起動したら `discardPreviewSeed` が帳ごと消す）
        if let userId { defaults.set(userId, forKey: Self.previewSeedKey) }
    }

    /// 見本のカードを入れた人の ID の鍵（`seedPreview` が書き、`discardPreviewSeed` が消す）
    static let previewSeedKey = "journey-photo-pass-preview-seed"

    /// **前の起動が見本を入れた帳を、見本なしの起動で消す**（Debug の UI テストのため・`PreviewSession.passSample`）。
    /// 消したら true。今回も見本を入れる起動（`seeding`）では何もしない。
    ///
    /// 2026-11-13 判断（PR #589 の Mac の全部の回・job 132072880099）: 見本の帳は端末のファイル
    /// （`Application Support/pass/<人>.json`）に残り、アプリを起動し直しても消えない。直前の `testCapturesPass` が
    /// 入れた「オン・乗車券はまだ選んでいない」（`settings.enabled = true`・`cardPhotoId` なし）を、次の
    /// `testCapturesPassBookStatus` が読み、帳の頭の行が「オフです」でなく「オンです · 乗車券を選ぶまで…」になって落ちた。
    /// 片付けを見本を入れる側の試験（5件）に持たせると、途中で落ちた回・新しく足した試験で漏れる。後の試験に
    /// 引数を足させる形も、足していない試験（ホームの切り替えなど）には帳の束が残る。**見本を入れた印を端末に
    /// 残し、見本なしの次の起動が必ず消す**形なら、試験の順番・途中で落ちたかに関係なく、後の試験はいつも空の帳から始まる
    @discardableResult
    func discardPreviewSeed(seeding: Bool) -> Bool {
        guard !seeding, let id = defaults.string(forKey: Self.previewSeedKey) else { return false }
        defaults.removeObject(forKey: Self.previewSeedKey)
        Self.removeData(for: id, root: root, defaults: defaults, fileManager: fileManager)
        // 読み込み済みなら空の帳に読み直す（`switchTo` は同じ人だと何もしないので、いったん外す）
        if userId == id {
            userId = nil
            switchTo(id)
        }
        return true
    }

    // MARK: - 読み書き

    private struct File: Codable {
        var settings: PassSettings
        var encounters: [PassEncounter]
        var awayDay: String?
        var awayValue: Bool?
        var homeLocation: String?
        /// すぐ届く形で最後に知らせた時（2026-11-10・前の版の帳には無い）
        var noticeAt: Date?
        /// カードの持ち主の、券面に出す分だけ（2026-12-22・前の版の帳には無い）
        var owners: [String: PassOwnerNote]?
    }

    /// 一部だけ壊れた帳を、読める分だけ読む（2026-12-30）。前は1枚でも読めないと帳を丸ごと退避して、
    /// 集めた券が全部見えなくなっていた
    private struct Salvaged: Decodable {
        let file: File

        /// 読めなければ nil になる1つ
        private struct Lossy<Value: Decodable>: Decodable {
            let value: Value?
            init(from decoder: Decoder) { value = try? Value(from: decoder) }
        }

        private enum Key: String, CodingKey {
            case settings, encounters, awayDay, awayValue, homeLocation, noticeAt, owners
        }

        /// 券も設定も1つも読めなければ投げる（丸ごと壊れた帳として扱う）
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            func read<Value: Decodable>(_ key: Key, _ type: Value.Type) -> Value? {
                ((try? c.decodeIfPresent(Lossy<Value>.self, forKey: key)) ?? nil)?.value
            }
            let settings = read(.settings, PassSettings.self)
            let cards = (read(.encounters, [Lossy<PassEncounter>].self) ?? []).compactMap(\.value)
            guard settings != nil || !cards.isEmpty else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "pass book"))
            }
            // 設定が読めなければ既定（オフ）。知らないうちに電波を出さない
            file = File(settings: settings ?? PassSettings(), encounters: cards,
                        awayDay: read(.awayDay, String.self), awayValue: read(.awayValue, Bool.self),
                        homeLocation: read(.homeLocation, String.self), noticeAt: read(.noticeAt, Date.self),
                        owners: read(.owners, [String: Lossy<PassOwnerNote>].self)?.compactMapValues(\.value))
        }
    }

    /// 🔴 読めなかった帳を、次の保存で空のまま上書きしない(2026-11-07)。
    /// - ファイルが無い: 初めての人。空で始めてよい。
    /// - 一部だけ壊れている: 元のファイルを `.corrupt` に写してから、読める分で続ける(`Salvaged`)。
    /// - 読んだが形が壊れている: `.corrupt` に退避して(あとで取り出せる)、空で始める。
    /// - ファイルは在るのに読めない(退避もできない): 書き込みを止める(`saveBlocked`)。読み直せるまで上書きしない
    ///   (`rereadIfBlocked`)。
    private func load(_ id: String) -> File? {
        let url = fileURL(for: id)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url) else {
            saveBlocked = true
            return nil
        }
        if let file = try? Self.decoder.decode(File.self, from: data) { return file }
        let aside = url.appendingPathExtension("corrupt")
        try? fileManager.removeItem(at: aside)
        if let salvaged = try? Self.decoder.decode(Salvaged.self, from: data) {
            do { try fileManager.copyItem(at: url, to: aside) } catch { saveBlocked = true }
            return salvaged.file
        }
        do {
            try fileManager.moveItem(at: url, to: aside)
        } catch {
            saveBlocked = true
        }
        return nil
    }

    /// 読めなかった帳を持つ間は書かない(`load`)
    private var saveBlocked = false

    /// 帳に残っているカードの持ち主の分だけ（帳から消した人のものは残さない）
    private func ownerNotes() -> [String: PassOwnerNote] {
        let kept = Set(encounters.compactMap(\.ownerId))
        return ownersAt.reduce(into: [:]) { notes, entry in
            guard kept.contains(entry.key), let profile = owners[entry.key] else { return }
            notes[entry.key] = PassOwnerNote(profile, at: entry.value)
        }
    }

    private func save() {
        guard let id = userId, !saveBlocked else { return }
        let file = File(settings: settings, encounters: encounters, awayDay: away?.day, awayValue: away?.value,
                        homeLocation: homeLocation, noticeAt: noticeAt, owners: ownerNotes())
        guard let data = try? Self.encoder.encode(file) else { return }
        do {
            try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
            var url = fileURL(for: id)
            // 🔴 **ロック中にも書ける形にする。** カードは画面を閉じている間（OS に起こされた電波の知らせ）に
            // 届くので、既定の「完全な保護」だとロック中に書けない。`.completeUntilFirstUserAuthentication`
            // （起動後に一度ロックを解いてから）にする
            #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: url, options: .atomic)
            #endif
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        } catch {
            // 道筋（人の id の 16 進）を出さない。種類と番号だけ
            let ns = error as NSError
            DevLog.print("[pass] 書けませんでした: \(ns.domain) \(ns.code)")
        }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()
}
