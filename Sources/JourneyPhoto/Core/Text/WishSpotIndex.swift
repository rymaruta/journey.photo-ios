import Foundation

/// 行きたい場所を並べる画面（マイページ、メニューの地図、マップのシート）が持つ観光スポットの索引と、その読み具合。
///
/// 2026-12-28 判断（札 #1108）: 前は索引を読めなかった回も空の索引として突き合わせ、保存した場所が
/// 「takaya jinja」のような仮の名前になり、「場所が分からない」と出ていた。仮の名前（`OfficialWishlist.name(fromSlug:)`）は、
/// **いまの索引を読み終えて、本当に載っていない場所だけ**に使う。それまでは行を出さず、読んでいるか、読めなかったかを言う。
/// 端末に残っている前回の索引に載っている場所は、今までどおりすぐ並べる
struct WishSpotIndex: Equatable {

    enum Phase: Equatable {
        /// まだ1度も読めていない（骨組み）
        case firstRead
        /// 前回の索引は出せる。いまの索引を待っている
        case catchingUp
        /// 読めなかった（「もう一度」）
        case failed
        /// 「もう一度」のあと、読み直している（失敗の帯は出したまま、ボタンを止める）
        case retrying
        /// いまの索引を読み終えた。載っていない場所は「無い」と言ってよい
        case current
    }

    /// 読み込みの1歩
    enum Step {
        case reading
        /// 端末に残っている前回の索引
        case previous([OfficialSpot])
        case current([OfficialSpot])
        case failed
    }

    /// 突き合わせた行
    struct Listing: Equatable {
        let rows: [OfficialWishlist.Row]
        /// 名前がまだ分からず、行にしていない場所の数
        let withheld: Int
        /// 伏せた場所についての読み具合。伏せた場所が無ければ、いつも `.current`（言うことが無い）
        let phase: Phase
    }

    /// 索引の行。詳細（写真）を重ねたら入れ替える
    var spots: [OfficialSpot] = []
    private(set) var phase: Phase = .firstRead

    init() {}

    /// 開いた側（地図）がもう読んである索引から始める
    init(spots: [OfficialSpot], isCurrent: Bool) {
        self.spots = spots
        phase = spots.isEmpty ? .firstRead : isCurrent ? .current : .catchingUp
    }

    func listing(keys: Set<String>) -> Listing {
        let rows = OfficialWishlist.rows(keys: keys, index: spots)
        // 壊れた鍵（`SPOT-`）は索引を待っても当たらないので、いつも並べる
        let known = phase == .current ? rows : rows.filter { $0.spot != nil || $0.slug.isEmpty }
        let withheld = rows.count - known.count
        return Listing(rows: known, withheld: withheld, phase: withheld == 0 ? .current : phase)
    }

    mutating func apply(_ step: Step) {
        switch step {
        case .reading:
            if phase == .failed { phase = .retrying }
        case .previous(let rows):
            spots = rows
            if phase != .retrying { phase = .catchingUp }
        case .current(let rows) where !rows.isEmpty:
            spots = rows
            phase = .current
        case .current, .failed:
            phase = .failed
        }
    }

    /// 索引を読み、進むたびに `apply` で知らせる。もう足りていれば読まない。
    /// 前回の索引に載っていない場所があるときだけ、続けて通信の終わりまで待つ
    /// - Parameter read: 索引の読み方。引数は通信の終わりまで待つか（`OfficialSpotService.readIndex(waitsForLatest:)`）
    @MainActor
    static func load(keys: Set<String>, from start: WishSpotIndex,
                     read: @Sendable (Bool) async throws -> OfficialSpotService.IndexRead,
                     apply: @MainActor (Step) -> Void) async {
        guard start.phase != .current, start.spots.isEmpty || start.listing(keys: keys).withheld > 0 else { return }
        apply(.reading)
        let first = try? await read(false)
        guard !Task.isCancelled else { return }
        guard let first else { return apply(.failed) }
        guard first.isPrevious else { return apply(.current(first.rows)) }
        apply(.previous(first.rows))
        guard !first.covers(wishlist: keys) else { return }
        let latest = try? await read(true)
        guard !Task.isCancelled else { return }
        if let latest, !latest.isPrevious { apply(.current(latest.rows)) } else { apply(.failed) }
    }
}
