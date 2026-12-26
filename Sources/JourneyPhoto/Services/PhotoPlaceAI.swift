import CryptoKit
import Foundation
import ImageIO

/// サーバーの答え（`POST /user/photo-place`）。欠けた欄は空と読む
struct PhotoPlaceReply: Decodable, Sendable {
    struct Candidate: Decodable, Sendable, Equatable {
        var name = ""
        var nameEn = ""
        var area = ""
        var country = ""

        private enum CodingKeys: String, CodingKey { case name, nameEn, area, country }
        init(name: String = "", nameEn: String = "", area: String = "", country: String = "") {
            (self.name, self.nameEn, self.area, self.country) = (name, nameEn, area, country)
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func read(_ key: CodingKeys) -> String { (try? c.decode(String.self, forKey: key)) ?? "" }
            self.init(name: read(.name), nameEn: read(.nameEn), area: read(.area), country: read(.country))
        }
    }
    struct Remaining: Decodable, Sendable { let day: Int; let month: Int }

    let candidates: [Candidate]
    let remaining: Remaining?

    private enum CodingKeys: String, CodingKey { case candidates, remaining }
    init(candidates: [Candidate], remaining: Remaining? = nil) {
        self.candidates = candidates
        self.remaining = remaining
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // 候補の欄が無い答えは、この口の答えではない
        candidates = try c.decode([Candidate].self, forKey: .candidates)
        remaining = try? c.decode(Remaining.self, forKey: .remaining)
    }
}

/// 写真を1枚送って、撮影地の名前を聞く口。送るのは縮めた写真だけ
@MainActor
struct PhotoPlaceService {
    enum Failure: Error, Equatable {
        /// 上限（429）。理由は「AI に頼む」と同じ4つ
        case limit(AskLimitReason)
        /// この写真は読めない（400）。送り直しても同じ
        case badImage
        /// 圏外
        case offline
        case unavailable
    }

    private struct Request: Encodable {
        let image: String
        /// 地域と国の言葉。**台帳との突き合わせにしか使わないので、アプリの言葉によらず日本語**（台帳の県と国は日本語）
        let lang = "ja"
    }

    let api: APIClient
    var defaults: UserDefaults = .standard

    func find(_ jpeg: Data, for userId: String) async throws -> PhotoPlaceReply {
        // 審査 5.1.2(i): 許していない人、いま入っていない人の写真は、ここで必ず止める
        guard AIServerConsent.currentUserId == userId else { throw AIServerConsent.NotAccepted() }
        try PhotoPlaceConsent.requireAccepted(userId: userId, defaults: defaults)
        let body = Request(image: jpeg.base64EncodedString())
        let sink = APIErrorBody()
        do {
            return try await APIClient.$errorBodySink.withValue(sink) {
                try await api.authorized(.post, "/user/photo-place", body: body, as: PhotoPlaceReply.self)
            }
        } catch APIError.unreachable {
            throw Failure.offline
        } catch APIError.server(let status, _) where status == 429 {
            throw Failure.limit(AskService.reason(from: sink.data))
        } catch APIError.server(let status, _) where status == 400 {
            throw APIClient.errorCode(from: sink.data) == "bad_image" ? Failure.badImage : Failure.unavailable
        } catch {
            // 口がまだ無い（404）、落ちている、形が違う
            throw Failure.unavailable
        }
    }
}

/// 端末の中で分からなかった写真を AI に見せる係（2026-12-26 owner 承認）。投稿の画面と下書きの裏の係が同じ1つを使う。
///
/// - **1枚につき1回。** 答えは空でも、写真の中身の印で端末に覚え、開き直しても、下書きにしても送り直さない。
///   送り始めた1枚は、画面を閉じても最後まで聞いて覚える（捨てると、枚数だけ減って次にまた送る）
/// - 圏外、失敗は覚えない。ただし少しの間は、ほかの写真も頼まない（続けて何度も試さない）
/// - 上限（429、残り0枚）に届いたら、次の日か次の月まで頼まない
/// - どれも黙って「候補なし」。画面には何も出さない
@MainActor
final class PhotoPlaceAI {

    static let shared = PhotoPlaceAI()

    /// 送る口（起動のときに渡す。無ければ動かない）
    var send: (@MainActor (Data, String) async throws -> PhotoPlaceReply)?
    /// 縮める係（試験は差し替える）
    var shrink: @Sendable (Data) -> Data? = { PhotoPlaceAI.smallJPEG($0) }
    var now: () -> Date = Date.init

    private let defaults: UserDefaults
    private let currentUserId: () -> String?
    private var running: [String: Task<[String]?, Never>] = [:]
    private var pausedUntil = Date.distantPast

    nonisolated static let answersKey = "ai.photoPlace.answers"
    nonisolated static let restKey = "ai.photoPlace.rest"
    /// 覚える枚数
    static let memory = 300
    /// 失敗のあと、頼まない時間（秒）
    static let offlinePause: TimeInterval = 2 * 60
    static let failurePause: TimeInterval = 30 * 60

    init(defaults: UserDefaults = .standard, currentUserId: @escaping () -> String? = { AIServerConsent.currentUserId }) {
        self.defaults = defaults
        self.currentUserId = currentUserId
    }

    /// 送る口があり、この人が許している（「地図に位置を載せる」がオフなら false）
    var isOn: Bool { person != nil }

    /// いま頼めるか（上限で休んでいない、失敗の直後でない）
    var canAsk: Bool {
        guard let person, let rest = PerUserFlag.key(base: Self.restKey, userId: person) else { return false }
        return now() >= pausedUntil && now().timeIntervalSince1970 >= defaults.double(forKey: rest)
    }

    private var person: String? {
        guard send != nil, let id = currentUserId(), PhotoPlaceConsent.answer(of: id, defaults: defaults) == .accepted,
              UploadLocationPreference(defaults: defaults).attachesLocation(userId: id) else { return nil }
        return id
    }

    /// この写真の観光スポット（AI の自信の順）。頼めなかった、答えが来なかった回は nil、当たる所が無ければ空
    func spots(for photo: Data, names: PhotoPlaceNames) async -> [OfficialSpot]? {
        guard let person else { return nil }
        let mark = await OffMain.run { SHA256.hash(data: photo).prefix(16).map { String(format: "%02x", $0) }.joined() }
        let ids: [String]?
        if let known = answer(mark, of: person) {
            ids = known
        } else if running[person + mark] == nil {
            guard canAsk, !Task.isCancelled else { return nil }
            let small = await OffMain.run { [shrink] in shrink(photo) }
            // 縮めている間に、画面を閉じた、オフにした、人が替わった、上限に届いた
            guard !Task.isCancelled, canAsk, self.person == person else { return nil }
            ids = await ask(small, mark: mark, person: person, names: names).value
        } else {
            ids = await running[person + mark]?.value
        }
        guard let ids, self.person == person else { return nil }
        let byId = Dictionary(names.spots.map { ($0.spotId, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byId[$0] }
    }

    /// 1枚を頼む。呼んだ側が止まっても続ける
    private func ask(_ small: Data?, mark: String, person: String, names: PhotoPlaceNames) -> Task<[String]?, Never> {
        let key = person + mark
        if let same = running[key] { return same }
        let task = Task { () -> [String]? in
            let ids = await self.result(small, person: person, names: names)
            if let ids, self.currentUserId() == person { self.remember(ids, for: mark, of: person) }
            self.running[key] = nil
            return ids
        }
        running[key] = task
        return task
    }

    private func result(_ small: Data?, person: String, names: PhotoPlaceNames) async -> [String]? {
        // 小さすぎる、読めない写真は送れない（何度試しても同じ）
        guard let small else { return [] }
        guard let send else { return nil }
        do {
            let reply = try await send(small, person)
            if let left = reply.remaining {
                if left.month <= 0 { rest(.month, person) } else if left.day <= 0 { rest(.day, person) }
            }
            return await OffMain.run { names.match(reply.candidates).map(\.spotId) }
        } catch PhotoPlaceService.Failure.limit(let reason) {
            rest(reason, person)
        } catch PhotoPlaceService.Failure.badImage {
            return []
        } catch is AIServerConsent.NotAccepted {
            // 送る直前にオフにした、人が替わった
        } catch PhotoPlaceService.Failure.offline {
            pausedUntil = now().addingTimeInterval(Self.offlinePause)
        } catch {
            pausedUntil = now().addingTimeInterval(Self.failurePause)
        }
        return nil
    }

    // MARK: - 上限の休み

    private func rest(_ reason: AskLimitReason, _ person: String) {
        guard let key = PerUserFlag.key(base: Self.restKey, userId: person) else { return }
        let until = reason == .month ? Self.nextJSTMonth(after: now()) : FeedbackService.nextJSTMidnight(after: now())
        defaults.set(until.timeIntervalSince1970, forKey: key)
    }

    /// 次の月の1日の0時（日本時間。サーバーの月の区切り）
    static func nextJSTMonth(after now: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 9 * 3600) ?? .current
        let start = calendar.dateInterval(of: .month, for: now)?.start ?? now
        return calendar.date(byAdding: .month, value: 1, to: start) ?? FeedbackService.nextJSTMidnight(after: now)
    }

    // MARK: - 答えの控え（端末だけ。写真の中身の印と、観光スポットの印）

    private struct Answer: Codable {
        let mark: String
        let spots: [String]
    }

    private func answers(of person: String) -> [Answer] {
        guard let key = PerUserFlag.key(base: Self.answersKey, userId: person), let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Answer].self, from: data)) ?? []
    }

    private func answer(_ mark: String, of person: String) -> [String]? {
        answers(of: person).last { $0.mark == mark }?.spots
    }

    private func remember(_ ids: [String], for mark: String, of person: String) {
        guard let key = PerUserFlag.key(base: Self.answersKey, userId: person) else { return }
        let next = answers(of: person).filter { $0.mark != mark } + [Answer(mark: mark, spots: ids)]
        if let data = try? JSONEncoder().encode(Array(next.suffix(Self.memory))) { defaults.set(data, forKey: key) }
    }

    nonisolated static func removeData(for userId: String, defaults: UserDefaults) {
        for base in [answersKey, restKey] {
            if let key = PerUserFlag.key(base: base, userId: userId) { defaults.removeObject(forKey: key) }
        }
    }

    // MARK: - 縮める（画面の外で1枚ずつ）

    nonisolated static let maxSide = 1024
    nonisolated static let minSide = 64
    nonisolated static let maxBytes = 716_800

    /// 向きを直して長い辺 1024 に縮め、位置などの付帯情報の無い JPEG に焼く。送れない写真は nil
    nonisolated static func smallJPEG(_ photo: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(photo as CFData, nil), CGImageSourceGetCount(source) > 0,
              let image = ImagePreparer.downsampledImage(source: source, maxPixelSize: maxSide),
              min(image.width, image.height) >= minSide else { return nil }
        for quality in [0.8, 0.6, 0.4] {
            guard let jpeg = try? ImagePreparer.encodeStripped(image, encode: { try ImagePreparer.encodeJPEG($0, quality: quality) })
            else { return nil }
            if jpeg.count <= maxBytes { return jpeg }
        }
        return nil
    }
}
