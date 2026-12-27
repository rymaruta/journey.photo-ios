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

    /// 欄を開き直すか、一言だけにするか
    enum Step: Equatable {
        case open
        /// 一言だけ（自分の別の窓や、共有の画面が上に出ている。開くと、出ないまま「開いている」ことになる）
        case tell
        /// 画面が見えていない（別のタブなど）。戻ってから一言
        case tellOnReturn
    }

    /// - `depth`・`base`: いま上に重なっている数と、この画面のふだんの数（メニューのシートの中なら 1・`ModalProbe.depth`）
    static func step(visible: Bool, ownWindowOpen: Bool, depth: Int = 0, base: Int = 0) -> Step {
        guard visible else { return .tellOnReturn }
        return ownWindowOpen || depth > base ? .tell : .open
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

    /// 作れたか分からないまま終わった1回（作る方も、確かめの読み直しも答えが来なかった）
    struct Unsure: Equatable {
        let title: String
        /// 作る前にあったアルバム
        let before: Set<String>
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
