import Foundation

/// すれちがった1回の記録（端末の中だけ・`PassStore` が JSON で持つ）。
///
/// **持たないもの**: 相手の端末の識別子・分の単位の時刻・細かい位置。持つのは、相手が載せた中身
/// （写真の id・ひとこと・出身を出すか）と、時の単位の時刻と、取れたときだけの粗い場所。
struct PassEncounter: Codable, Equatable, Identifiable {
    var id: String
    /// 相手の乗車券（公開写真の id）
    var photoId: String
    var note: String
    var showsFrom: Bool
    /// すれちがった時（**時の単位に丸めてある**）
    var metHour: Date
    /// 届く時（すぐ届く形ならすれちがった時の「時」の始まり・夕方にまとめるなら 18 時・`PassExchange.deliveryDate`）。
    /// **どちらも時の単位**（分は持たない）
    var deliverAt: Date
    /// 場所（市区町村の名前。取れたときだけ）
    var placeName: String?
    /// 場所の座標（0.1 度に丸めたもの。取れたときだけ）
    var placeLat: Double?
    var placeLng: Double?
    /// 帳に綴じた順の番号（1から）
    var number: Int
    /// 束を開いて見たか
    var opened: Bool
    /// 写真の持ち主（届いた後、公開一覧から引いたもの）
    var ownerId: String?
    /// ひとことを伏せた（カードの「…」・この端末だけ）。前の版の記録には無いので省略できる形
    var noteHidden: Bool? = nil
    /// ひとことを通報した（写真を通報するときに補足に一緒に入れる・`ReportSheet.carriedPassNote`）
    var noteReported: Bool? = nil
    /// 相手が乗車券の「発」「着」に自分で書いた字（2026-10-16・無ければ自動の形）。署名は無い
    var originLabel: String? = nil
    var destinationLabel: String? = nil
    /// 区間の字を伏せた（伏せたら自動の形に戻す・この端末だけ）
    var labelsHidden: Bool? = nil
    /// 相手が選んだ券面の電波の番号（2026-10-17・版 3 の中身だけが持つ）。無ければマルス券。
    /// **見せるのは相手が Pro だと確かめられたときだけ**（`PassTicketFaceStyle.shown`・`PassCardContent.faceStyle`）
    var face: UInt8? = nil
    /// 公開一覧を読めた時に、写真が一覧に無かった（消した・非公開にした。一覧に戻れば nil に戻す・2026-12-30）。
    /// **使うのは知らせの枚数だけ**（`PassStore.instantNoticeCount`）。見せるかは今までどおり `isVisible` が決め、
    /// カードも消さない
    var photoMissing: Bool? = nil
    /// 受け取った所の時差（秒・UTC から・2026-12-30）。券面の日付と帳の日の見出しを、受け取った所の時刻で出す。
    /// 前の記録には無いので、無ければ端末の今の時間帯で出す
    var metOffset: Int? = nil

    /// 受け取った所の時刻で日付を出す暦（`metOffset` が無ければ `base` のまま）
    func metCalendar(_ base: Calendar) -> Calendar {
        guard let metOffset, let zone = TimeZone(secondsFromGMT: metOffset) else { return base }
        var calendar = base
        calendar.timeZone = zone
        return calendar
    }

    /// 見せるひとこと（伏せていれば空）。**連絡先の形（URL・メール・電話番号）を含む字は出さない**
    /// （2026-10-16 owner の決定・`ContactText`。前のアプリや手を加えた端末からは届きうる）
    var shownNote: String { noteHidden == true || noteHasContact ? "" : note }

    /// 連絡先の形の印（**受け取った時に一度だけ判定して持つ**・`PassStore.record`）。前の記録には無いので、
    /// 無ければその場で判定する
    var noteContact: Bool? = nil
    var originContact: Bool? = nil
    var destinationContact: Bool? = nil

    var noteHasContact: Bool { noteContact ?? PassExchange.containsContact(note) }
    private var originHasContact: Bool { originContact ?? PassExchange.containsContact(originLabel ?? "") }
    private var destinationHasContact: Bool { destinationContact ?? PassExchange.containsContact(destinationLabel ?? "") }
    var labelsHaveContact: Bool { originHasContact || destinationHasContact }

    /// 区間に出す、相手が書いた字（伏せた・書いていない・連絡先の形なら nil＝自動の形）
    var shownOrigin: String? { shownLabel(originLabel, contact: originHasContact) }
    var shownDestination: String? { shownLabel(destinationLabel, contact: destinationHasContact) }

    private func shownLabel(_ label: String?, contact: Bool) -> String? {
        guard labelsHidden != true, let label, !label.isEmpty, !contact else { return nil }
        return label
    }

    /// 相手が書いた字があるか（ひとこと・発・着。通報・伏せるを出すか）
    var hasWrittenText: Bool {
        !note.isEmpty || !(originLabel ?? "").isEmpty || !(destinationLabel ?? "").isEmpty
    }

    /// 通報に入れる、相手が書いた字（伏せていても元の字）
    var writtenText: String {
        PassExchange.writtenText(note: note, origin: originLabel ?? "", destination: destinationLabel ?? "")
    }

    var place: Photo.Coords? {
        guard let placeLat, let placeLng else { return nil }
        return Photo.Coords(lat: placeLat, lng: placeLng)
    }
}

/// すれちがいの設定（端末の中だけ）。**既定はオフ**（オンにする時に説明を出す）
struct PassSettings: Codable, Equatable {
    var enabled = false
    /// 板の既定は「旅のあいだ」
    var mode: PassExchange.Mode = .traveling
    /// 乗車券（自分の公開写真の id）。選ぶまでは電波を出さない
    var cardPhotoId: String?
    var note = ""
    /// どこから来た人か（居住地の都道府県）を載せる
    var showsFrom = true
    /// 乗車券の「発」を自分で書いた字（nil なら自動: `showsFrom` なら居住地・でなければ「どこか」）。
    /// **2026-10-16 判断**（owner「発・着を自分で決めたい」）。前の版の設定には無いので省略できる形
    var originLabel: String? = nil
    /// 乗車券の「着」を自分で書いた字（nil なら自動: すれちがった所）
    var destinationLabel: String? = nil
    /// 選んだ券面の電波の番号（2026-10-17・nil はマルス券）。**Pro をやめても残す**（自分の見本はマルス券に戻し、
    /// また Pro になれば選んだ券面に戻る・`PassTicketFaceStyle.own`）
    var faceStyle: UInt8? = nil
    /// わたしの乗車券を旅のトランクにも入れるか（2026-10-18・人のトランク）。**既定はオフ（nil）**——今まで乗車券は
    /// 近くの人に電波で渡るだけだったので、広く見える所へ黙って出さない。オンでも、すれちがいがオンで乗車券を
    /// 選んであるときだけ入る（`TrunkTicket.wanted`）。前の版の設定には無いので省略できる形
    var ticketInTrunk: Bool? = nil
    /// 届き方（2026-11-10・設定の「夕方にまとめて受け取る」）。**nil は「すぐ」**（`deliveryMode`）。
    ///
    /// **2026-11-10 判断: 前の版から上げた人も「すぐ」にする（前の形を引き継がない）。** 前の版には選ぶ所が無く、
    /// 夕方 18 時は本人が選んだ値ではなかった（設定の JSON にこの欄が無い＝選んでいない）。owner の決めた既定に
    /// そろえる。上げた時にまだ届いていなかった夕方の分は、その場で届いた扱いにする（`PassStore.catchUpInstant`）
    var delivery: PassExchange.Delivery? = nil
    /// 配るのを止めた写真の id（2026-12-30）。乗車券に選んでいる写真を**この端末で**消した・非公開にした時に入る
    /// （`PassStore.holdTicket`）。選んだ写真（`cardPhotoId`）は残し、公開に戻したら配るのも戻す
    var heldPhotoId: String? = nil

    /// 人に渡してよい乗車券の写真（選んでいない・止めてあるなら nil）
    var livePhotoId: String? { cardPhotoId == heldPhotoId ? nil : cardPhotoId }

    /// いまの届き方（選んでいなければ「すぐ」）
    var deliveryMode: PassExchange.Delivery { delivery ?? .instant }

    /// 「発」の選び方
    enum Origin: String, CaseIterable, Identifiable {
        /// 居住地から（自動）
        case home
        /// 自分で書く
        case custom
        /// 出さない（どこか発）
        case hidden
        var id: String { rawValue }
    }

    var origin: Origin {
        if originLabel != nil { return .custom }
        return showsFrom ? .home : .hidden
    }

    /// 「発」を選ぶ。自分で書くときは字も（空でも「自分で書く」のまま）
    mutating func setOrigin(_ choice: Origin, text: String = "") {
        switch choice {
        case .home: originLabel = nil; showsFrom = true
        case .hidden: originLabel = nil; showsFrom = false
        // 自分で書いた字があるときは居住地を載せない（前のアプリには居住地も出ない）。
        // **空のままなら「出さない」に戻す**（2026-10-16 の読み直し）
        case .custom:
            let written = PassExchange.cleanLabel(text)
            originLabel = written.isEmpty ? nil : written
            showsFrom = false
        }
    }

    /// 「着」を決める。自分で書く字が空なら「すれちがった所（自動）」に戻す
    mutating func setDestination(custom: Bool, text: String) {
        let written = custom ? PassExchange.cleanLabel(text) : ""
        destinationLabel = written.isEmpty ? nil : written
    }
}

/// すれちがい帳の並べ方と数え方（板 PassBook）。
enum PassBook {

    /// 帳の並べ方の札（2026-10-31 #426: マイページと同じ下線の札・`PagedTab`）
    enum Order: String, CaseIterable, Identifiable, PagedTab {
        case bound, place, person
        var id: String { rawValue }
        var tabTitle: String { label }
        var tabIdentifier: String { "passBook.order.\(rawValue)" }
        var label: String {
            switch self {
            case .bound: return L("受け取った順", "Received")
            case .place: return L("場所ごと", "By place")
            case .person: return L("よく会う人", "Often met")
            }
        }
    }

    struct Section: Equatable, Identifiable {
        let id: String
        let title: String
        let cards: [PassEncounter]
    }

    /// 1ページの枠の数（板: 3列×3段。足りない枠は点線の空き）
    static let pageSlots = 9

    /// 空きの枠の数。**ページの最後まで埋める**（0枚なら1ページ分）
    static func emptySlots(for count: Int) -> Int {
        guard count > 0 else { return pageSlots }
        let rest = count % pageSlots
        return rest == 0 ? 0 : pageSlots - rest
    }

    /// 並べる。`names` は持ち主の名前（よく会う人の見出し）
    static func sections(_ cards: [PassEncounter], order: Order, names: [String: String],
                         calendar: Calendar) -> [Section] {
        switch order {
        case .bound:
            let groups = Dictionary(grouping: cards) { PassExchange.dayKey($0.metHour, calendar: $0.metCalendar(calendar)) }
            return groups.keys.sorted(by: >).map { key in
                let list = groups[key]!.sorted { $0.number < $1.number }
                return Section(id: "day-\(key)",
                               title: PassExchange.dayLabel(list[0].metHour, place: mostCommonPlace(list),
                                                            calendar: list[0].metCalendar(calendar)),
                               cards: list)
            }
        case .place:
            let groups = Dictionary(grouping: cards) { $0.placeName ?? "" }
            let named = groups.keys.filter { !$0.isEmpty }.sorted { lhs, rhs in
                latest(groups[lhs]!) > latest(groups[rhs]!)
            }
            var result = named.map { key in
                Section(id: "place-\(key)", title: key, cards: groups[key]!.sorted { $0.number > $1.number })
            }
            if let unknown = groups[""] {
                result.append(Section(id: "place-unknown", title: L("場所の記録なし", "No place recorded"),
                                      cards: unknown.sorted { $0.number > $1.number }))
            }
            return result
        case .person:
            let known = cards.filter { $0.ownerId != nil }
            let groups = Dictionary(grouping: known) { $0.ownerId! }
            return groups.keys.sorted { lhs, rhs in
                let l = groups[lhs]!, r = groups[rhs]!
                return l.count != r.count ? l.count > r.count : latest(l) > latest(r)
            }.map { owner in
                let list = groups[owner]!.sorted { $0.number > $1.number }
                let name = names[owner] ?? L("名前の無い人", "Unnamed")
                return Section(id: "person-\(owner)", title: L("\(name)\u{2002}\(list.count)回", "\(name)\u{2002}\(list.count)×"),
                               cards: list)
            }
        }
    }

    /// 帳の上の3つの数（板「128 枚のカード・18 都道府県から・1,284 km いちばん遠く」）
    struct Stats: Equatable {
        var cards: Int
        var prefectures: Int
        var farthestKm: Int?
    }

    /// 帳の上の数の1つ（値・単位・下の字・読み上げ）
    struct StatItem: Equatable {
        var value: String
        var unit: String?
        var label: String
        var spoken: String
    }

    /// 分からない値の印（「いちばん遠く」と「都道府県から」で同じ）
    static let unknownValue = "—"

    /// 帳の上の3つの数の見せ方。
    ///
    /// **2026-11-10 判断（秘書室）: 「都道府県から」が 0 のときは「0」ではなく「—」**（「いちばん遠く」と同じ）。
    /// カードがあるのに 0 と出ると「都道府県の人から来ていない」と誤って読める。数えるのは、相手が「発」を居住地に
    /// した（`showsFrom`）カードで、持ち主の公開プロフィールの居住地から都道府県が読めたものだけ——0 は「来ていない」
    /// ではなく「まだ分からない」。読み上げも「まだ分かりません」と言う。
    ///
    /// 「発」を自分で書いたカードは数えない（`PassSettings.setOrigin(.custom)` が `showsFrom` を偽にする）。
    /// 書いた字は本人が居住地と決めた値ではなく（旅先の名前・好きな地名でもよい）、都道府県として数えると
    /// 本人が出していない居住地を出すことになるため、変えない（2026-11-10）。
    /// カードが 0 枚のときは帳がこの数を出さず、空の案内（`PassBookView` の `EmptyState`）だけになる
    static func statItems(_ stats: Stats) -> [StatItem] {
        let cards = PassExchange.grouped(stats.cards)
        let cardLabel = L("枚の乗車券", "tickets")
        let prefectureLabel = L("都道府県から", "prefectures")
        let farLabel = L("いちばん遠く", "farthest")
        let prefecture = stats.prefectures > 0
            ? StatItem(value: String(stats.prefectures), unit: nil, label: prefectureLabel,
                       spoken: L("\(stats.prefectures)都道府県から", "From \(Plural.count(stats.prefectures, "prefecture"))"))
            : StatItem(value: unknownValue, unit: nil, label: prefectureLabel,
                       spoken: L("都道府県はまだ分かりません", "Prefectures not known yet"))
        let far = stats.farthestKm.map { km in
            StatItem(value: PassExchange.grouped(km), unit: "km", label: farLabel,
                     spoken: L("いちばん遠く \(PassExchange.grouped(km)) キロ", "Farthest \(PassExchange.grouped(km)) km"))
        } ?? StatItem(value: unknownValue, unit: nil, label: farLabel,
                      spoken: L("いちばん遠くはまだ分かりません", "Farthest not known yet"))
        return [
            StatItem(value: cards, unit: nil, label: cardLabel,
                     spoken: L("乗車券\(cards)枚", Plural.count(stats.cards, "ticket"))),
            prefecture, far,
        ]
    }

    /// - Parameter prefectures: 持ち主 → 居住地の都道府県（**相手が出すと決めたものだけ**渡す）
    static func stats(_ cards: [PassEncounter], prefectures: [String: String]) -> Stats {
        var seen: Set<String> = []
        var farthest: Int?
        for card in cards {
            guard card.showsFrom, let owner = card.ownerId, let pref = prefectures[owner] else { continue }
            seen.insert(pref)
            if let km = PassExchange.travelKm(fromPrefecture: pref, to: card.place) {
                farthest = max(farthest ?? 0, km)
            }
        }
        return Stats(cards: cards.count, prefectures: seen.count, farthestKm: farthest)
    }

    /// 券の id → 同じ人と何度目か（番号がその券までの枚数）。持ち主の分からない券は 1。
    /// 1枚ごとに全部を数え直さず、まとめて1回で作る（帳は開いている間に何度も描き直す）
    static func meetingCounts(_ cards: [PassEncounter]) -> [String: Int] {
        var counts: [String: Int] = [:]
        var met: [String: Int] = [:]
        let byNumber = Dictionary(grouping: cards, by: \.number)
        for number in byNumber.keys.sorted() {
            let list = byNumber[number] ?? []
            // 同じ番号の券は、どちらも両方を数える
            for owner in list.compactMap(\.ownerId) { met[owner, default: 0] += 1 }
            for card in list { counts[card.id] = card.ownerId.flatMap { met[$0] } ?? 1 }
        }
        return counts
    }

    /// 束の札の一行（板「清水寺・祇園のあたりで すれちがい」）。場所が1つも無ければ人数だけ
    static func bundleLine(_ cards: [PassEncounter]) -> String {
        var names: [String] = []
        for card in cards.sorted(by: { $0.number < $1.number }) {
            if let name = card.placeName, !name.isEmpty, !names.contains(name) { names.append(name) }
            if names.count == 2 { break }
        }
        guard !names.isEmpty else {
            return L("\(cards.count)人とすれちがいました", "You passed \(Plural.count(cards.count, "person", "people"))")
        }
        let joined = names.joined(separator: L("、", " / "))
        return L("\(joined)のあたりで すれちがい", "Passed around \(joined)")
    }

    private static func latest(_ cards: [PassEncounter]) -> Date {
        cards.map(\.metHour).max() ?? .distantPast
    }

    private static func mostCommonPlace(_ cards: [PassEncounter]) -> String? {
        let names = cards.compactMap(\.placeName).filter { !$0.isEmpty }
        let counts = Dictionary(grouping: names) { $0 }.mapValues(\.count)
        return counts.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key
    }
}

/// すれちがい帳の頭の1行（札 #519・提案「旅の道具の置き場」第5版の仕様 1）。
///
/// 題は「すれちがい乗車券はオンです／オフです」、2行目は**止まっている訳を、上から先に当たったものだけ**出す:
/// オフ → 乗車券を選んでいない → Bluetooth がオフ → Bluetooth の使用が許可されていない →
/// 旅のあいだで家からの距離が分からない → 旅のあいだで家の近く → ふだん（「〈いつ〉 · 〈届き方〉」）。
///
/// 2026-11-10 判断（確かめ役の任意 C）: iPhone の設定で Bluetooth の使用を断っている人は、仕様の 6 つの
/// どれにも当たらず「ふだん」と出ていた（交換は止まっているのに）。7 つ目として Bluetooth がオフの次に足す。
/// 読むのは今の許可の状態だけで、**新しく OS の許可を求めない**（`PassRadio.apply` の注記）。
///
/// 読み込み中は作らない——帳の設定はログインのときに端末から読み終わっている（`PassStore.use(userId:)`）
enum PassBookStatus: Equatable {
    case off
    case noTicket
    case bluetoothOff
    case bluetoothNotAllowed
    case distanceUnknown
    case nearHome
    case running(PassExchange.Mode, PassExchange.Delivery)

    /// 決めるのに使う事実（画面が集めて渡す・Linux で試せるように値だけ）
    struct Facts: Equatable {
        var enabled: Bool
        var ticketChosen: Bool
        /// `PassRadio.showsPowerOffNotice`（オンで電源が切れている）
        var bluetoothPoweredOff: Bool
        /// iPhone の設定で Bluetooth の使用を断っている（`CBManager.authorization` が denied・restricted、
        /// または電波の管理者が `.unauthorized` を知らせてきた）
        var bluetoothDenied: Bool
        var mode: PassExchange.Mode
        /// 「旅のあいだ」で家からの距離が分からない訳がある（居住地に都道府県が無い・位置情報が許可されていない）
        var distanceReasonExists: Bool
        /// 今日、家から離れているか（`PassStore.awayToday`・分からなければ nil）
        var awayToday: Bool?
        var delivery: PassExchange.Delivery
    }

    /// 上から先に当たったものを返す（順は仕様の表のとおり）
    static func resolve(_ facts: Facts) -> PassBookStatus {
        guard facts.enabled else { return .off }
        guard facts.ticketChosen else { return .noTicket }
        if facts.bluetoothPoweredOff { return .bluetoothOff }
        if facts.bluetoothDenied { return .bluetoothNotAllowed }
        if facts.mode == .traveling {
            if facts.distanceReasonExists || facts.awayToday == nil { return .distanceUnknown }
            if facts.awayToday == false { return .nearHome }
        }
        return .running(facts.mode, facts.delivery)
    }

    var isOn: Bool { self != .off }

    /// 題
    var title: String {
        isOn ? L("すれちがい乗車券はオンです", "Pass tickets are on")
             : L("すれちがい乗車券はオフです", "Pass tickets are off")
    }

    /// 2行目
    var detail: String {
        switch self {
        case .off:
            return L("オンにすると、近くにいた人と乗車券を交換します",
                     "Turn on to swap tickets with people you pass nearby")
        case .noTicket:
            return L("乗車券を選ぶまで、交換は止まっています", "Paused until you choose your ticket")
        case .bluetoothOff:
            return L("Bluetooth がオフのため、交換は止まっています", "Paused because Bluetooth is off")
        case .bluetoothNotAllowed:
            return L("Bluetooth の使用が許可されていないため、交換は止まっています",
                     "Paused because Bluetooth isn\u{2019}t allowed")
        case .distanceUnknown:
            return L("家からの距離が分からないため、今日は交換しません",
                     "Distance from home is unknown, so no swaps today")
        case .nearHome:
            return L("家の近くなので、今日は交換しません", "You\u{2019}re near home, so no swaps today")
        case .running(let mode, let delivery):
            return "\(mode.label)\(PhotoMetaLine.separator)\(Self.deliveryLabel(delivery))"
        }
    }

    /// 届き方の短い名前（頭の行の「ふだん」）
    static func deliveryLabel(_ delivery: PassExchange.Delivery) -> String {
        switch delivery {
        case .instant: return L("すぐ届く", "Arrives right away")
        case .evening: return L("夕方にまとめて", "Together in the evening")
        }
    }

    /// 読み上げのヒント。設定から積まれた帳では戻るだけ
    static func hint(fromSettings: Bool) -> String {
        fromSettings ? L("設定に戻ります", "Goes back to settings")
                     : L("すれちがい乗車券の設定を開きます", "Opens settings for Pass tickets")
    }

    /// 空の状態の本文
    var emptyMessage: String {
        isOn ? L("出かけると、近くにいた人の乗車券が届きます。",
                 "Head out \u{2014} tickets from people you pass arrive here.")
             : L("オンにして出かけると、近くにいた人の乗車券が届きます。",
                 "Turn it on and head out \u{2014} tickets from people you pass arrive here.")
    }

    /// 空の状態の主ボタン（オフのときだけ・押すと説明を読んでからオンにする）。オンなら出さない
    /// ——止まっている訳は頭の行が言う
    var emptyActionTitle: String? {
        isOn ? nil : L("説明を読んでオンにする", "Read how it works and turn on")
    }

    static let statusIdentifier = "passBook.status"
    static let emptyActionIdentifier = "passBook.emptyTurnOn"
}
