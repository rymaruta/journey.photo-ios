import Foundation

/// 名前の欄（アルバム・グループ）を、送れなかったあとに打った名前のまま開き直すときの決まり（2026-12-28）。
///
/// 前は言葉の判定で断られた回だけ開き直し、圏外やサーバーの失敗では名前が消えて打ち直しになっていた
enum NameFieldRetry {
    /// 押してから開き直すまでの最短。圏外の失敗はすぐ返るので、前の欄が閉じる動きの途中に開こうとして、
    /// 出ないまま「開いている」ことになるのを防ぐ
    static let settle: TimeInterval = 0.5

    /// 開き直してよいまで、あと何秒待つか
    static func wait(since pressed: Date, now: Date = Date()) -> TimeInterval {
        min(settle, max(0, settle - now.timeIntervalSince(pressed)))
    }

    /// 開き直してよくなるまで待つ
    static func waitUntilClosed(since pressed: Date) async {
        let seconds = wait(since: pressed)
        guard seconds > 0 else { return }
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    /// 失敗したが、サーバーでは済んでいるかもしれないか（時間切れ・サーバーの失敗・読めない答え）。
    /// はっきり断られた（4xx）、送っていない（未ログインなど）は false
    static func mayHaveSucceeded(_ error: Error) -> Bool {
        guard let api = error as? APIError else { return true }
        switch api {
        case .unreachable, .decoding: return true
        case .server(let status, _): return status >= 500 || status == 408
        case .notAuthenticated, .invalidIdentifier: return false
        }
    }

    /// 作る前に無かった、同じ名前のアルバム。作れていたと見なせるもの（無ければ nil）
    /// サーバーは長い名前を60字で切るので、切られた名前も同じと見る
    static func created(title: String, before: Set<String>, in list: [Album]) -> Album? {
        list.first { album in
            guard !before.contains(album.id) else { return false }
            return album.title == title || (album.title.count >= 50 && title.hasPrefix(album.title))
        }
    }
}
