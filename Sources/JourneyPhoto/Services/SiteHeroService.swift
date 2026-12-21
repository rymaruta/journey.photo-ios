import Foundation

/// Web のトップの大きな写真の設定（管理者だけ・`api-user/src/siteHero.ts`・`sitehero#web`）。
///
/// 2026-12-16 ひゃんさん「管理者だけ変更できる機能も欲しい。選択かランダムにできるのがいい」「アプリ側から変更できると嬉しい」。
/// 口は `/user/admin/site-hero`（Web の管理画面は 2026-12-21 に消し、変えるのはこの画面だけ）。管理者でなければサーバーは 404 を返す（口があることも見せない）。
/// Web のトップは静的なので、保存するとサーバーがサイトの作り直しを頼み、作り直しのあとに出る。
struct SiteHeroService {

    private let api: APIClient

    init(api: APIClient) {
        self.api = api
    }

    /// いまの設定と、選べる写真（自分の公開の写真で、大きく出せるもの）
    func load() async throws -> SiteHeroState {
        try await api.authorized(.get, SiteHero.path, as: SiteHeroState.self)
    }

    /// 設定を変える。作り直しを頼めたか（false なら次の作り直しで出る）を返す
    func save(_ setting: SiteHeroSetting) async throws -> Bool {
        try await api.authorized(.put, SiteHero.path, body: setting, as: SiteHeroSaved.self).rebuild ?? true
    }
}

enum SiteHero {
    static let path = "/user/admin/site-hero"
}

/// ランダムで選ぶ範囲（Web の `HERO_SCOPES` と同じ4つ）
enum SiteHeroScope: String, CaseIterable, Codable, Sendable {
    case mine, picks, season, all

    var label: String {
        switch self {
        case .mine: return L("自分の写真", "My photos")
        case .picks: return L("運営のおすすめ", "Our picks")
        case .season: return L("いまの季節", "This season")
        case .all: return L("みんなの写真", "Everyone's photos")
        }
    }
}

/// 設定。固定（1枚）か、ランダム（範囲）。「自分の写真」の自分はサーバーが保存した管理者にするので、送らない
enum SiteHeroSetting: Equatable, Sendable, Codable {
    case fixed(photoId: String)
    case random(SiteHeroScope)

    private enum Keys: String, CodingKey { case mode, photoId, scope }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        switch try c.decode(String.self, forKey: .mode) {
        case "fixed": self = .fixed(photoId: try c.decode(String.self, forKey: .photoId))
        case "random": self = .random(try c.decode(SiteHeroScope.self, forKey: .scope))
        default: throw DecodingError.dataCorruptedError(forKey: .mode, in: c, debugDescription: "mode")
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .fixed(let id):
            try c.encode("fixed", forKey: .mode)
            try c.encode(id, forKey: .photoId)
        case .random(let scope):
            try c.encode("random", forKey: .mode)
            try c.encode(scope, forKey: .scope)
        }
    }

    var isRandom: Bool { if case .random = self { return true } else { return false } }
}

/// 選べる写真（小さい版と題と撮影地だけ）
struct SiteHeroChoice: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let thumb: String
    let title: String
    let location: String

    var thumbURL: URL? { URL(string: thumb) }
    /// 読み上げと、選んだ写真の名前
    var name: String {
        if !title.isEmpty { return title }
        if !location.isEmpty { return location }
        return L("題のない写真", "Untitled photo")
    }
}

struct SiteHeroState: Decodable, Equatable, Sendable {
    let setting: SiteHeroSetting
    let current: SiteHeroChoice?
    let choices: [SiteHeroChoice]

    /// 並べる写真。固定している写真が自分の写真でなくても、先頭に出す
    var shownChoices: [SiteHeroChoice] {
        guard let current, !choices.contains(where: { $0.id == current.id }) else { return choices }
        return [current] + choices
    }

    /// 画面の上に出す「いま」の1行
    var nowText: String {
        switch setting {
        case .fixed:
            if let current { return L("いま: 固定「\(current.name)」", "Now: fixed, \(current.name)") }
            return L("いま: 固定", "Now: fixed")
        case .random(let scope):
            return L("いま: ランダム（\(scope.label)）", "Now: random (\(scope.label))")
        }
    }
}

private struct SiteHeroSaved: Decodable {
    let rebuild: Bool?
}
