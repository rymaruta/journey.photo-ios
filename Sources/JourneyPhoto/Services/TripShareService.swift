import Foundation

/// 旅行プランを仲間と使う口（2026-11-12・資料「SNS をもっと SNS に」2b・サーバーの `api-user/src/tripShare.ts`）。
///
/// 日程を直す・消す（抜ける）は今の口（`TripPlanService`）のまま。ここは共有する・仲間・招待リンク・会話・受信箱だけ。
/// - 仲間でない人には、サーバーはプランの有無も教えない（404）
/// - 直接の共有（`share(planId:with:)`）は、DM の会話が承認済みの相手だけ（サーバーが確かめる）
/// - UI テストの見本（Debug・`TripPlanFixture.isOn`）のときはサーバーへ送らない（`TripShareFixtureStore`）
struct TripShareService {

    private let api: APIClient

    init(api: APIClient) {
        self.api = api
    }

    private struct ShareBody: Encodable { var withUserId: String? }
    private struct Empty: Encodable {}
    private struct SendBody: Encodable { let text: String; let clientId: String }

    /// 共有する（作った人だけ）。`with` を渡すと、その人をすぐ仲間に入れる（DM の相手）
    func share(planId: String, with userId: String? = nil) async throws -> TripShareDetail {
        if TripPlanFixture.isOn { return await TripShareFixtureStore.shared.share(planId: planId, with: userId) }
        return try await api.authorized(.post, "/trip-share/\(PathID.segment(planId))", body: ShareBody(withUserId: userId),
                                        as: TripShareDetail.self)
    }

    func detail(planId: String) async throws -> TripShareDetail {
        if TripPlanFixture.isOn { return try await TripShareFixtureStore.shared.detail(planId: planId) }
        return try await api.authorized(.get, "/trip-share/\(PathID.segment(planId))", as: TripShareDetail.self)
    }

    /// 招待リンク（プランに1本・生きていればそれが返る）
    func invite(planId: String) async throws -> TripInviteLink {
        if TripPlanFixture.isOn { return TripInviteLink(token: "fixture-invite-token-0000000000000", expiresAt: nil) }
        return try await api.authorized(.post, "/trip-share/\(PathID.segment(planId))/invite", body: Empty(), as: TripInviteLink.self)
    }

    /// 抜ける（自分）。作った人が仲間を外すときも同じ口
    func removeMember(planId: String, userId: String) async throws {
        if TripPlanFixture.isOn { return }
        try await api.authorizedVoid(.delete, "/trip-share/\(PathID.segment(planId))/members/\(PathID.segment(userId))")
    }

    // MARK: - みんなの一冊（2026-12-14・頁23の案4・`TripBookTogether`）

    private struct BookBody: Encodable {
        let inBook: Bool
        private enum CodingKeys: String, CodingKey { case inBook = "in" }
    }

    /// 仲間と、一冊に入れているか、旅の日付に撮った公開の写真
    func book(planId: String) async throws -> TripBookTogether.Book {
        if TripPlanFixture.isOn { return try await TripShareFixtureStore.shared.book(planId: planId) }
        return try await api.authorized(.get, "/trip-share/\(PathID.segment(planId))/book", as: TripBookTogether.Book.self)
    }

    /// 自分の写真を一冊に入れる・やめる（本人のぶんだけ）。答えは読み直した一冊
    func setBook(planId: String, inBook: Bool) async throws -> TripBookTogether.Book {
        if TripPlanFixture.isOn { return try await TripShareFixtureStore.shared.setBook(planId: planId, inBook: inBook) }
        return try await api.authorized(.put, "/trip-share/\(PathID.segment(planId))/book", body: BookBody(inBook: inBook),
                                        as: TripBookTogether.Book.self)
    }

    // MARK: - お金のメモ（2026-12-13・案4・札 #896・`tripMoney.ts`）

    private struct ExpenseBody: Encodable {
        let title: String
        let amount: Int
        let paidBy: String?
    }

    func expenses(planId: String) async throws -> TripMoney.Book {
        if TripPlanFixture.isOn { return await TripShareFixtureStore.shared.money(planId: planId) }
        return try await api.authorized(.get, "/user/trips/\(PathID.segment(planId))/expenses", as: TripMoney.Book.self)
    }

    /// 足す。`paidBy` を渡さなければ自分が払った
    func addExpense(planId: String, title: String, amount: Int, paidBy: String?) async throws -> TripMoney.Book {
        if TripPlanFixture.isOn {
            return await TripShareFixtureStore.shared.addMoney(planId: planId, title: title, amount: amount, paidBy: paidBy)
        }
        return try await api.authorized(.post, "/user/trips/\(PathID.segment(planId))/expenses",
                                        body: ExpenseBody(title: title, amount: amount, paidBy: paidBy),
                                        as: TripMoney.Book.self)
    }

    func editExpense(planId: String, expenseId: String, title: String, amount: Int, paidBy: String) async throws -> TripMoney.Book {
        if TripPlanFixture.isOn {
            return await TripShareFixtureStore.shared.editMoney(planId: planId, expenseId: expenseId, title: title,
                                                                amount: amount, paidBy: paidBy)
        }
        return try await api.authorized(.put, "/user/trips/\(PathID.segment(planId))/expenses/\(PathID.segment(expenseId))",
                                        body: ExpenseBody(title: title, amount: amount, paidBy: paidBy),
                                        as: TripMoney.Book.self)
    }

    func deleteExpense(planId: String, expenseId: String) async throws -> TripMoney.Book {
        if TripPlanFixture.isOn { return await TripShareFixtureStore.shared.deleteMoney(planId: planId, expenseId: expenseId) }
        return try await api.authorized(.delete, "/user/trips/\(PathID.segment(planId))/expenses/\(PathID.segment(expenseId))",
                                        as: TripMoney.Book.self)
    }

    func chat(planId: String) async throws -> TripChatPage {
        if TripPlanFixture.isOn { return await TripShareFixtureStore.shared.chat(planId: planId) }
        return try await api.authorized(.get, "/trip-share/\(PathID.segment(planId))/chat", as: TripChatPage.self)
    }

    /// 会話に送る。同じ文の送り直しは同じ鍵（`clientId`・`SendKeys`）で送る。鍵は届いた通の id になるが、
    /// ぶつかればサーバーが付け替えるので、返ってきた通の id を使う
    func send(planId: String, text: String, store: Locked<TypingDrafts> = TypingDrafts.session) async throws -> TripChatMessage {
        if TripPlanFixture.isOn { return await TripShareFixtureStore.shared.send(planId: planId, text: text) }
        let key = store.withLock { $0.sendKeys.key(for: .tripChat(planId), text: text) }
        let sent = try await api.authorized(.post, "/trip-share/\(PathID.segment(planId))/chat", body: SendBody(text: text, clientId: key),
                                            as: TripChatSent.self).message
        store.withLock { $0.sendKeys.sent(.tripChat(planId), text: text) }
        // 旅の仲間への連絡も、返事が来る理由（通知の説明の合図・2026-11-15 札 #618）
        PushPrimerStore.reachedOut()
        return sent
    }

    /// 会話の1通を通報する（2026-11-14・札 #597・審査ガイドライン 1.2）。サーバーの `POST /trip-share/{planId}/report`。
    /// DM の通報（`DMService.report`）は会話 ID（2人の uid）で引く口なので使えない。理由は DM・写真と同じ許可リスト。
    /// サーバーは通報時点の直近 20 通と通報した通を写して運営に残す（相手には知らせない）
    func report(planId: String, messageId: String, reason: ModerationService.ReportReason, note: String?) async throws {
        struct Body: Encodable {
            let messageId: String
            let reason: String
            let note: String?
        }
        if TripPlanFixture.isOn { return }
        try await api.authorizedVoid(.post, "/trip-share/\(PathID.segment(planId))/report",
                                     body: Body(messageId: try PathID.segment(messageId), reason: reason.rawValue,
                                                note: ModerationService.reportNote(note)))
    }

    /// 受信箱に並べるプランの会話
    func inbox() async throws -> [TripInboxItem] {
        if TripPlanFixture.isOn { return await TripShareFixtureStore.shared.inbox() }
        return try await api.authorized(.get, "/trip-share/inbox", as: TripInboxPage.self).trips
    }
}

/// 招待リンクの URL（Web の `/t?t=<トークン>`。アプリが無い人も Web で見て参加できる）
struct TripInviteLink: Decodable, Equatable {
    let token: String
    let expiresAt: String?

    var url: URL? {
        var c = URLComponents(string: "https://journey-photo.com/t")
        c?.queryItems = [URLQueryItem(name: "t", value: token)]
        return c?.url
    }
}

struct TripMember: Decodable, Equatable, Identifiable {
    let id: String
    let name: String
    let username: String?
    let deleted: Bool?
    let owner: Bool?
}

struct TripShareDetail: Decodable, Equatable {
    let plan: TripPlan
    let members: [TripMember]
    let isOwner: Bool
    let membersMax: Int?
    let invite: TripInviteLink?
}

/// 会話の1通。`event` は「日程に足しました」（足した場所・何日目か）
struct TripChatMessage: Decodable, Equatable, Identifiable {
    struct Event: Decodable, Equatable {
        let type: String
        let item: TripItem
        let day: Int
    }
    let id: String
    let from: String
    let mine: Bool
    let t: String
    let text: String?
    let event: Event?

    /// グループの会話の並びの決まり（`GroupRows`: 日の区切り・名前と顔・時刻・つなげ方）に渡す形。
    /// 場所を足した通は、グループの真ん中の1行と同じく続きを切る
    var asDM: DMMessage {
        DMMessage(id: id, from: from, mine: mine, text: text ?? "", t: t, groupEvent: event.map { GroupEvent(type: $0.type) })
    }
}

struct TripChatPage: Decodable, Equatable {
    let messages: [TripChatMessage]
    let members: [TripMember]

    private enum CodingKeys: String, CodingKey { case messages, members }

    init(messages: [TripChatMessage], members: [TripMember]) {
        self.messages = messages
        self.members = members
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // 読めない通は落とす（1通のせいで会話ごと開けなくしない）
        messages = try c.decode([Lenient<TripChatMessage>].self, forKey: .messages).compactMap(\.value)
        members = (try? c.decode([Lenient<TripMember>].self, forKey: .members))?.compactMap(\.value) ?? []
    }
}

private struct TripChatSent: Decodable { let message: TripChatMessage }

/// 受信箱の1行（プランの会話）
struct TripInboxItem: Decodable, Equatable, Identifiable {
    struct Member: Decodable, Equatable { let id: String; let name: String }
    struct Last: Decodable, Equatable {
        let from: String
        let fromName: String
        let mine: Bool
        let t: String
        let excerpt: String
        let event: Bool?
    }
    let planId: String
    let title: String
    let members: [Member]
    /// 読んだら手元で 0 にする（`DMInboxStore.markTripRead`）
    var unread: Int
    let last: Last?
    let updatedAt: String?

    var id: String { planId }
}

private struct TripInboxPage: Decodable {
    let trips: [TripInboxItem]

    private enum CodingKeys: String, CodingKey { case trips }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        trips = try c.decode([Lenient<TripInboxItem>].self, forKey: .trips).compactMap(\.value)
    }
}

/// UI テストの見本（Debug のときだけ・サーバーへは送らない）。金沢のプランを「あお」と共有している形
actor TripShareFixtureStore {
    static let shared = TripShareFixtureStore()

    static let me = "fixture-me"
    static let friend = "fixture-friend"
    private var shared: Set<String> = []
    private var messages: [String: [TripChatMessage]] = [:]
    private var serial = 0

    private func members(_ planId: String) -> [TripMember] {
        [TripMember(id: Self.me, name: L("わたし", "Me"), username: nil, deleted: nil, owner: true),
         TripMember(id: Self.friend, name: "あお", username: nil, deleted: nil, owner: nil)]
    }

    private var money: [String: [TripMoney.Expense]] = TripPlanFixture.money ? ["fixture-kanazawa": sampleMoney] : [:]

    /// お金のメモの見本（わたしとあおが2件ずつ。1人あたり 24,600円、あおからわたしへ 11,000円）
    static let sampleMoney: [TripMoney.Expense] = [
        .init(id: "fx-stay", title: "宿代", amount: 28_000, paidBy: me, createdBy: me, createdAt: nil),
        .init(id: "fx-lunch", title: "近江町市場のお昼", amount: 4_800, paidBy: friend, createdBy: friend, createdAt: nil),
        .init(id: "fx-car", title: "レンタカー", amount: 8_800, paidBy: friend, createdBy: friend, createdAt: nil),
        .init(id: "fx-cafe", title: "カフェ", amount: 7_600, paidBy: me, createdBy: me, createdAt: nil),
    ]

    private func moneyBook(_ planId: String) -> TripMoney.Book {
        TripMoney.Book(items: money[planId] ?? [], members: members(planId).map { .init(userId: $0.id, name: $0.name) })
    }

    func money(planId: String) -> TripMoney.Book { moneyBook(planId) }

    func addMoney(planId: String, title: String, amount: Int, paidBy: String?) -> TripMoney.Book {
        serial += 1
        let id = String(format: "fx%06d", serial)
        money[planId, default: []].append(.init(id: id, title: title, amount: amount, paidBy: paidBy ?? Self.me,
                                                createdBy: Self.me, createdAt: nil))
        return moneyBook(planId)
    }

    func editMoney(planId: String, expenseId: String, title: String, amount: Int, paidBy: String) -> TripMoney.Book {
        if let index = money[planId]?.firstIndex(where: { $0.id == expenseId }) {
            let old = money[planId]![index]
            money[planId]![index] = .init(id: old.id, title: title, amount: amount, paidBy: paidBy,
                                          createdBy: old.createdBy, createdAt: old.createdAt)
        }
        return moneyBook(planId)
    }

    func deleteMoney(planId: String, expenseId: String) -> TripMoney.Book {
        money[planId]?.removeAll { $0.id == expenseId }
        return moneyBook(planId)
    }

    private func plan(_ planId: String) async -> TripPlan? {
        try? await TripPlanFixtureStore.shared.list().first { $0.planId == planId }
    }

    func share(planId: String, with userId: String?) async -> TripShareDetail {
        shared.insert(planId)
        let p = await plan(planId) ?? TripPlan(planId: planId, title: "")
        return TripShareDetail(plan: p, members: members(planId), isOwner: true, membersMax: 20, invite: nil)
    }

    func detail(planId: String) async throws -> TripShareDetail {
        guard let p = await plan(planId) else { throw APIError.server(status: 404, message: "") }
        return TripShareDetail(plan: p, members: members(planId), isOwner: true, membersMax: 20, invite: nil)
    }

    // みんなの一冊の見本: あおは入れている（2枚）、自分は入れていない。入れると自分の2枚が並ぶ。
    // 自分は、見本で入っている利用者（`-JPPreviewUserId`）。画面の「自分」と同じ ID でないと、入れても「入れる」のまま見える
    private var bookIn: Set<String> = [TripShareFixtureStore.friend]
    private var bookMe: String { PreviewSession.userId ?? Self.me }

    func book(planId: String) async throws -> TripBookTogether.Book {
        guard let p = await plan(planId) else { throw APIError.server(status: 404, message: "") }
        let me = bookMe
        let flagged = bookIn
        let people = members(planId).map {
            let id = $0.id == Self.me ? me : $0.id
            return TripBookTogether.Member(id: id, name: $0.name, owner: $0.owner, inBook: flagged.contains(id))
        }
        let start = p.startDate ?? p.endDate ?? "2027-04-03"
        let next = TripPlanText.date(fromYMD: start)
            .flatMap { TripPlanText.calendar.date(byAdding: .day, value: 1, to: $0) }
            .map { TripPlanText.ymd($0) } ?? start
        let shots: [(String, String, String, String)] = [
            ("book-aoi-1", Self.friend, "あお", start), ("book-me-1", me, L("わたし", "Me"), start),
            ("book-aoi-2", Self.friend, "あお", next), ("book-me-2", me, L("わたし", "Me"), next),
        ]
        let photos = shots.filter { flagged.contains($0.1) }.compactMap { Self.bookPhoto(id: $0.0, owner: $0.1, name: $0.2, day: $0.3) }
        return TripBookTogether.Book(members: people, photos: photos, startDate: p.startDate, endDate: p.endDate)
    }

    func setBook(planId: String, inBook: Bool) async throws -> TripBookTogether.Book {
        if inBook { bookIn.insert(bookMe) } else { bookIn.remove(bookMe) }
        return try await book(planId: planId)
    }

    /// 見本の写真（画像は読めない宛先。並びと動きを確かめる見本で、絵は灰色のまま）
    private static func bookPhoto(id: String, owner: String, name: String, day: String) -> Photo? {
        let fields: [String: Any] = ["id": id, "src": "https://trip-book.invalid/photo/\(id).jpg", "userId": owner,
                                     "displayName": name, "date": day, "createdAt": "\(day)T03:00:00.000Z",
                                     "published": true, "width": 1200, "height": 900]
        guard let data = try? JSONSerialization.data(withJSONObject: fields) else { return nil }
        return try? JSONDecoder.api.decode(Photo.self, from: data)
    }

    func chat(planId: String) -> TripChatPage {
        #if DEBUG
        // App Store の見本（`StoreDemo`）: 見本のプランの場所（伏見稲荷大社）に合わせた会話
        if StoreDemo.isOn, messages[planId] == nil {
            let first = StoreDemo.spots[0].spotId
            messages[planId] = [
                TripChatMessage(id: "m1", from: Self.friend, mine: false, t: "2026-11-10T09:00:00Z",
                                text: StoreDemo.tripChatFirst, event: nil),
                TripChatMessage(id: "m2", from: Self.friend, mine: false, t: "2026-11-10T09:01:00Z", text: nil,
                                event: .init(type: "added", item: .spot(spotId: first, note: nil), day: 0)),
                TripChatMessage(id: "m3", from: Self.me, mine: true, t: "2026-11-10T09:05:00Z",
                                text: "いいね、朝いちで行こう", event: nil),
            ]
        }
        #endif
        if messages[planId] == nil {
            messages[planId] = [
                TripChatMessage(id: "m1", from: Self.friend, mine: false, t: "2026-11-10T09:00:00Z",
                                text: "朝のひがし茶屋街、人が少なくて良いらしい", event: nil),
                TripChatMessage(id: "m2", from: Self.friend, mine: false, t: "2026-11-10T09:01:00Z", text: nil,
                                event: .init(type: "added", item: .spot(spotId: "sp_64ff5284da9e", note: nil), day: 0)),
                TripChatMessage(id: "m3", from: Self.me, mine: true, t: "2026-11-10T09:05:00Z",
                                text: "いいね、朝いちで行こう", event: nil),
            ]
        }
        return TripChatPage(messages: messages[planId] ?? [], members: members(planId))
    }

    func send(planId: String, text: String) -> TripChatMessage {
        serial += 1
        let m = TripChatMessage(id: "sent-\(serial)", from: Self.me, mine: true, t: "2026-11-10T09:10:00Z", text: text, event: nil)
        messages[planId, default: []].append(m)
        return m
    }

    func inbox() -> [TripInboxItem] {
        var title = "金沢・福井の旅", excerpt = "朝のひがし茶屋街、人が少なくて良いらしい"
        #if DEBUG
        if StoreDemo.isOn { (title, excerpt) = (StoreDemo.tripPlanTitle, StoreDemo.tripChatFirst) }
        #endif
        return [TripInboxItem(planId: "fixture-kanazawa", title: title,
                       members: [.init(id: Self.me, name: L("わたし", "Me")), .init(id: Self.friend, name: "あお")],
                       unread: 1,
                       last: .init(from: Self.friend, fromName: "あお", mine: false, t: "2026-11-10T09:00:00Z",
                                   excerpt: excerpt, event: nil),
                       updatedAt: "2026-11-10T09:00:00Z")]
    }
}
