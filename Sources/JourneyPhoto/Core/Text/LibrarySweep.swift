import Foundation

/// 写真の一覧（投稿とストーリーで同じ `LibraryGrid`）を**長押しして、そのままなぞって選ぶ**決まり（2026-12-30）。
///
/// 「選択」を押して1枚ずつ印を付けると、10枚で12回押す。長押しすると選ぶ形に変わり、なぞった所まで続けて印が付く。
/// 指を受けるのは `LibrarySweepCatcher`。ここは指の動きから印の並びを出す計算だけ（画面を持たない）。
///
/// - 印の順は、なぞった順（押して選ぶときと同じ「選んだ順」の決まり・`StoryLibraryRules.toggled`）
/// - なぞり戻すと、通り過ぎた所の印は外れる。なぞる前に付けた印は動かさない
/// - 印が上限まで付いたら、その先は付かない
/// - 印の付いた写真を長押しして始めたときは、なぞった所の印を外す
struct LibrarySweep: Equatable {

    /// 長押しと見なす秒（iPhone の標準と同じ。送るつもりで指を置いただけの人を、選ぶ形にしない）
    static let holdSeconds: Double = 0.5

    /// なぞり始めに並んでいた写真（途中で並びが変わったら、なぞるのをやめる）
    let items: [StoryLibraryRules.Item]
    /// 長押しした写真（`items` の中の番号）と、いま指のある写真
    let anchor: Int
    private(set) var current: Int
    /// なぞる前の印（選んだ順）
    let base: [String]
    let limit: Int
    /// 印を付けていくか（印の付いた写真から始めたら外していく）
    let adding: Bool
    /// なぞる前の印の番号（外すときに、指が動くたびに一覧を探さない）
    private let basePositions: [String: Int]

    init?(at index: Int, items: [StoryLibraryRules.Item], marked: [String], limit: Int) {
        guard items.indices.contains(index) else { return nil }
        self.items = items
        self.limit = limit
        anchor = index
        current = index
        base = marked
        adding = !marked.contains(items[index].id)
        var positions: [String: Int] = [:]
        if !adding {
            for (position, item) in items.enumerated() where marked.contains(item.id) { positions[item.id] = position }
        }
        basePositions = positions
    }

    mutating func move(to index: Int) {
        guard items.indices.contains(index) else { return }
        current = index
    }

    /// いまの印（選んだ順）。上限に届いた所で数えるのをやめるので、何千枚先までなぞっても重くならない
    var marks: [String] {
        guard adding else {
            let swept = min(anchor, current)...max(anchor, current)
            return base.filter { id in !(basePositions[id].map(swept.contains) ?? false) }
        }
        var next = base
        for index in stride(from: anchor, through: current, by: current < anchor ? -1 : 1) {
            guard next.count < limit else { break }
            let id = items[index].id
            if !base.contains(id) { next.append(id) }
        }
        return next
    }

    // MARK: - 指の下のマス

    /// 一覧の升目（幅いっぱいの正方形のマス。先頭の `lead` 個はカメラなど、写真でないマス）
    struct Cells: Equatable {
        let width: Double
        /// 升目ぜんぶの高さ。行の高さをここから出す（1行ごとの端数が、下の方の行で積もらないように）
        let height: Double
        let columns: Int
        let spacing: Double
        let lead: Int
        let count: Int

        private var pitchX: Double { (width + spacing) / Double(max(columns, 1)) }
        private var pitchY: Double {
            let rows = (lead + count + columns - 1) / max(columns, 1)
            let measured = (height + spacing) / Double(max(rows, 1))
            // 高さがまだ見積もりの間は、マスが正方形であることから出す
            return abs(measured - pitchX) < 1 ? measured : pitchX
        }

        /// 点の下の写真の番号。カメラのマスや、写真の無い所は nil（長押しを始めない）
        func item(x: Double, y: Double) -> Int? {
            guard columns > 0, x >= 0, x < width, y >= 0 else { return nil }
            let index = Int(y / pitchY) * columns + min(Int(x / pitchX), columns - 1) - lead
            return index >= 0 && index < count ? index : nil
        }

        /// なぞっている間の写真の番号。一覧の外に出た指は、いちばん近い写真に寄せる
        func nearest(x: Double, y: Double) -> Int? {
            guard columns > 0, count > 0 else { return nil }
            let column = min(max(Int(x / pitchX), 0), columns - 1)
            let index = Int(max(y, 0) / pitchY) * columns + column - lead
            return min(max(index, 0), count - 1)
        }
    }

    // MARK: - 端で送る

    /// 一覧を送り始める端の幅と、いちばん端での速さ（pt／秒。1秒に4行ほど）
    static let edge: Double = 64
    static let edgeSpeed: Double = 400
    /// 端のマスを長押ししただけでは送らない。端へ向かってこれだけ動いてから
    static let edgeSlop: Double = 12

    /// 端に指があるときの送る速さ（下へは正、上へは負、端でなければ 0）。
    /// `y` は見えている一覧の上端からの指の高さ。`highest` と `lowest` は、なぞり始めてからの指のいちばん上と下
    static func edgeVelocity(y: Double, height: Double, highest: Double, lowest: Double) -> Double {
        let zone = min(edge, height / 4)
        guard zone > 0 else { return 0 }
        if y > height - zone, y - highest >= edgeSlop {
            return min((y - (height - zone)) / zone, 1) * edgeSpeed
        }
        if y < zone, lowest - y >= edgeSlop {
            return -min((zone - y) / zone, 1) * edgeSpeed
        }
        return 0
    }

    /// 指の高さを、見えている一覧の中に収める。一覧の下の「次へ」や上の見出しまで指が出ても、隠れている写真に印を付けない。
    /// `start` は長押しした高さ。選ぶ形に変わって一覧が少し縮み、その写真が隠れても、指を動かすまで隣の行へずれない
    static func visible(y: Double, start: Double, top: Double, bottom: Double) -> Double {
        min(max(y, min(top, start)), max(bottom, start))
    }

    /// その向きへ送ってよいか。上限まで付いたら、先へは送らない（戻る向きには送る）
    func canScroll(_ velocity: Double) -> Bool {
        guard adding, marks.count >= limit else { return true }
        return velocity > 0 ? current < anchor : current > anchor
    }

    // MARK: - 離したとき

    /// 長押しした写真の「押した」を数えない間（なぞっている間と、離した直後）。
    /// 長押しして動かさずに離すと、同じマスのボタンも押されたことになり、付けた印がすぐ外れてしまう。
    /// `id` は**触れた**写真（境目で触れて隣へ少しずれても、押されるのは触れたマスのボタン）
    struct Held: Equatable {
        static let seconds: Double = 0.3
        let id: String
        var endedAt: Double?

        func swallows(_ tapped: String, now: Double) -> Bool {
            tapped == id && (endedAt.map { now - $0 < Self.seconds } ?? true)
        }
    }
}
