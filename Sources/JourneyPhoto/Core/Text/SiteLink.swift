import Foundation

/// サイト（journey-photo.com）のリンクからアプリを開く（札 #545 の第2段・デザインの頁25 案1「リンクからアプリへ」・2026-12-16）。
///
/// LINE やメールで届いたリンク、iPhone のカメラで読んだ QR、サイトの「アプリで開く」を押したとき、
/// iOS はサイトの `/.well-known/apple-app-site-association`（AASA）に載った形だけをアプリへ渡す。
/// **アプリが受けるのは AASA に載せた4つと同じ形だけ**（ずれると、アプリは開くのに何も出ない）:
/// - 写真の頁 `/photo/<id>`
/// - 人の頁 `/users/<id>`・`/users?id=<id>`（`/users/search`・`/users/trip` は人ではない）
/// - プロフィールの QR `/qr?t=<合図>`（更新できる合図）
/// - 観光スポットの頁 `/spots/<slug>`（季節の一覧 `/spots/sakura`・`momiji`・`snow` と、2段の一覧の頁は除く）
///
/// 人と QR の見分けは `ProfileQRLink.parse` を使う（アプリの中の QR の読み取りと同じ1か所）。
/// サイトの「アプリで開く」が付ける `?app=save` などの余分なクエリは見ない。
/// アプリの中（会話）で押したリンクは、トップに写真を添えた形も読む（`parseInApp`）
enum SiteLink: Equatable, Sendable {
    case photo(String)
    /// 写真の短縮リンクの8文字（`PhotoLink.shortURL`）。`SiteLinkPhotoLookup.photoId` で写真の id に引く
    case shortPhoto(String)
    case person(String)
    /// 更新できる QR の合図。`ProfileQRSource.resolve` で人に引く
    case pass(String)
    case spot(String)

    /// `/spots/` の下にある、観光スポットではない頁（季節の一覧）
    static let spotLists: Set<String> = ["sakura", "momiji", "snow"]

    /// journey-photo.com（と今のサイト）の https/http の URL だけを読む。ほかのサイト・ほかの形は nil
    static func parse(_ url: URL, base: URL = AppConfig.siteBaseURL) -> SiteLink? {
        if let qr = ProfileQRLink.parse(url.absoluteString, base: base) {
            switch qr {
            case .person(let id): return .person(id)
            case .pass(let pass): return .pass(pass)
            }
        }
        guard let parts = siteParts(url, base: base) else { return nil }
        let segments = parts.path.split(separator: "/").map(String.init)
        guard segments.count == 2, let value = segments[1].removingPercentEncoding, PathID.isSafe(value) else { return nil }
        switch segments[0] {
        case "photo": return .photo(value)
        case "spots" where !spotLists.contains(value): return .spot(value)
        default: return nil
        }
    }

    /// アプリの中で押したリンクを読む。`parse` の形に加えて、共有で配るトップの形（`/?photo=<id>`・`/?p=<先頭8文字>`・
    /// `PhotoLink`）も写真として読む。外から届くリンク（`parse`）は AASA と同じ形のまま広げない
    static func parseInApp(_ url: URL, base: URL = AppConfig.siteBaseURL) -> SiteLink? {
        if let link = parse(url, base: base) { return link }
        guard let parts = siteParts(url, base: base), parts.path.isEmpty || parts.path == "/" else { return nil }
        func value(_ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
        if let id = value("photo"), PathID.isSafe(id) { return .photo(id) }
        if let short = value("p")?.lowercased(), PhotoLink.isShortId(short) { return .shortPhoto(short) }
        return nil
    }

    /// journey-photo.com（と今のサイト）の https/http の URL なら、その部品
    private static func siteParts(_ url: URL, base: URL) -> URLComponents? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = parts.host?.lowercased(), ProfileQR.knownHosts(base: base).contains(host)
        else { return nil }
        return parts
    }
}

/// リンクで開いた写真を引き当てる（2026-12-16）。**写真1枚を読む口はサーバーに無い**ので、
/// お知らせと同じく、取り直した一覧（公開・範囲を絞った写真）と自分の写真から探す
enum SiteLinkPhotoLookup {
    enum Result: Equatable {
        case found(Photo, fromPublicFeed: Bool)
        /// 一覧に無い（消された・非公開になった・ブロックした人の写真）
        case gone
        /// 読めなかった（通信の失敗・圏外）。「消えた」とは言わない
        case failed
    }

    /// - Parameters:
    ///   - published: 取り直した一覧（ブロック・通報で落とした後）。読めなかったら nil
    ///   - mine: 自分の写真（ログインしていなければ空）
    ///   - offline: 圏外か（一覧は圏外だと端末の控えを返すので、控えに無いだけかもしれない）
    static func find(_ id: String, published: [Photo]?, mine: [Photo], offline: Bool) -> Result {
        if let photo = mine.first(where: { $0.id == id }) {
            return .found(photo, fromPublicFeed: published?.contains { $0.id == id } ?? false)
        }
        guard let published else { return .failed }
        if let photo = published.first(where: { $0.id == id }) { return .found(photo, fromPublicFeed: true) }
        return offline ? .failed : .gone
    }

    /// 短縮リンクの8文字で始まる写真の id。1枚に決まらなければ nil（サイトの `resolveShortPhotoId` と同じ規則）
    static func photoId(short: String, in photos: [Photo]) -> String? {
        let hits = Set(photos.map(\.id).filter { $0.lowercased().hasPrefix(short) })
        return hits.count == 1 ? hits.first : nil
    }
}

enum SiteLinkText {
    /// リンクの観光スポットが索引に無い（名前が変わった・消えた）
    static var spotGone: String {
        L("この観光スポットは見つかりませんでした", "We couldn't find this spot")
    }
    /// 索引を読めなかった（圏外など）
    static var spotFailed: String {
        L("観光スポットを開けませんでした", "Couldn't open the spot")
    }
}

extension SiteLinkText {
    /// QR のリンクの合図が使えない（更新された・退会した）
    static var passNotValid: String {
        L("このリンクは使えません。相手に新しい QR コードかリンクを送ってもらってください",
          "This link can't be used. Ask them to send you a new QR code or link")
    }
    /// 合図を確かめられなかった（圏外など）。「使えません」とは言わない
    static var passCheckFailed: String {
        L("リンクを確かめられませんでした", "Couldn't check this link")
    }
}
