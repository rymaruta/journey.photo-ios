import Foundation

/// 留守の間に届いたもの（2026-12-19 頁32 下の案5・ひゃんさん「2つとも作る」）。
///
/// アプリを開いた（前面に戻った）とき、まだ読んでいないお知らせのうち、いいね・コメント・フォローを数え、
/// ホームの上にガラスの札で1回だけ出す。顔は新しい順に3人まで。押すとお知らせ、4秒で消える。
///
/// 決まり:
/// - 数えるのは**サーバーが未読と数えた行だけ**（`NotificationText.unreadIds` と同じく、新しい順の先頭 `unread` 件）。
///   メッセージの受信箱に入ったストーリーの返信（`isInMessages`）と、ブロックした人の行は数えない
/// - いいね・コメント・フォローがどれも 0 なら出さない（メダルなどは札に載せない。ベルの点で分かる）
/// - **同じ未読で2回出さない。** いちばん新しい未読の行の id を人ごとに覚え、変わったときだけ出す
/// - サーバーには何も足さない（今のお知らせの一覧を読むだけ・費用0）
struct AwayDigest: Equatable, Identifiable {

    struct Face: Equatable, Identifiable {
        let id: String
        let name: String?
    }

    let likes: Int
    let comments: Int
    let follows: Int
    /// 顔（新しい順・重ならない・3人まで）
    let faces: [Face]
    /// いちばん新しい未読の行の id（同じ未読で2回出さないための印）
    let newestId: String

    var id: String { newestId }

    /// 札に載せる顔の数
    static let maxFaces = 3

    /// 未読の行から作る。出すものが無ければ nil
    static func make(items: [AppNotification], unread: Int, blocked: Set<String> = []) -> AwayDigest? {
        let rows = items.prefix(max(0, unread)).filter { row in
            guard let kind = row.kind, !row.isInMessages else { return false }
            if let by = row.byId, blocked.contains(by) { return false }
            return kind == .like || isComment(kind) || kind == .follow
        }
        guard let newest = rows.first else { return nil }
        var faces: [Face] = []
        var seen: Set<String> = []
        for row in rows {
            guard faces.count < maxFaces,
                  let by = row.byId?.trimmingCharacters(in: .whitespaces), !by.isEmpty,
                  !seen.contains(by) else { continue }
            seen.insert(by)
            faces.append(Face(id: by, name: row.byName))
        }
        return AwayDigest(likes: rows.filter { $0.kind == .like }.count,
                          comments: rows.filter { $0.kind.map(isComment) ?? false }.count,
                          follows: rows.filter { $0.kind == .follow }.count,
                          faces: faces,
                          newestId: newest.id)
    }

    /// コメントとして数える種類（付いた、返信が付いた、コメントで呼ばれた）
    static func isComment(_ kind: AppNotification.Kind) -> Bool {
        kind == .comment || kind == .commentreply || kind == .commentmention
    }

    /// 札に並べる数（0 のものは出さない・並びはいいね、コメント、フォロー）
    var parts: [Part] {
        [Part(kind: .like, count: likes), Part(kind: .comment, count: comments), Part(kind: .follow, count: follows)]
            .filter { $0.count > 0 }
    }

    struct Part: Equatable, Identifiable {
        enum Kind: String { case like, comment, follow }
        let kind: Kind
        let count: Int
        var id: String { kind.rawValue }
        var label: String { AwayDigestText.label(kind) }
    }
}

enum AwayDigestText {
    static var eyebrow: String { L("留守の間に", "While you were away") }
    static var close: String { L("閉じる", "Close") }

    static func label(_ kind: AwayDigest.Part.Kind) -> String {
        switch kind {
        case .like: return L("いいね", "Likes")
        case .comment: return L("コメント", "Comments")
        case .follow: return L("フォロー", "Follows")
        }
    }

    /// 読み上げ（1つにまとめて読む・押すとお知らせ）
    static func spoken(_ digest: AwayDigest) -> String {
        let counts = digest.parts.map { L("\($0.label) \($0.count)件", "\($0.count) \($0.label.lowercased())") }
        let joined = counts.joined(separator: L("、", ", "))
        return L("\(eyebrow)、\(joined)。お知らせを開く", "\(eyebrow): \(joined). Opens activity")
    }
}

/// 出した札を人ごとに覚える（同じ未読で2回出さない）
struct AwayDigestMemory {
    var defaults: UserDefaults = .standard

    private func key(_ userId: String) -> String { "awayDigest.shown.\(userId)" }

    /// まだ出していない未読か
    func isNew(_ digest: AwayDigest, for userId: String) -> Bool {
        defaults.string(forKey: key(userId)) != digest.newestId
    }

    func markShown(_ digest: AwayDigest, for userId: String) {
        defaults.set(digest.newestId, forKey: key(userId))
    }

    /// 退会した人の控えを消す（`AccountLocalData`）
    func removeData(for userId: String) {
        defaults.removeObject(forKey: key(userId))
    }
}

/// 札を出してよいか。UI テスト（`-JPNoAwayDigest`）では出さない（上の見出しや切り替えを押す試験をふさがない）
enum AwayDigestGate {
    static let offArgument = "-JPNoAwayDigest"

    static var enabled: Bool { enabled(arguments: ProcessInfo.processInfo.arguments) }

    static func enabled(arguments: [String]) -> Bool { !arguments.contains(offArgument) }

    /// 見出し（ロゴと右の帯 44）と、その下の「一覧 | フィード」の切り替えをふさがない高さ
    static let topPadding: CGFloat = 100
    /// 出しておく長さ（秒）
    static let seconds: Double = 4
}
