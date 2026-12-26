import Foundation

/// 行きたい場所を、いまいる所から近い順に並べる（マップの札のシート・`MapWishlistSheet`）。
///
/// 2026-12-26 判断:
/// - **位置がもう分かっている回だけ。** 分からない回は今までの並びのまま。並べ替えのボタンは足さない
/// - **並びを決めるのはシートを開いたときの1回だけ。** 見ている間、選んでいる間に行を動かさない。
///   離れて（背面へ行って）戻った回に起点が古ければ、そのとき1回だけ決め直す
/// - 地図に置けない所（座標の無い所）は後ろに、今までの順で
/// - 距離は端末の中で計算する直線の長さ。送らない・残さない。言い方は観光スポットの一覧と同じ（`NearbyPhotos.label`）
enum SavedSpotsNearest {

    struct Rows: Equatable {
        let items: [SavedSpotsMap.Item]
        /// 項目の鍵 → 距離（km）。位置の分からない回は空
        let km: [String: Double]

        /// 「近い順」と言ってよいか（距離の分かる所が2つ以上。1か所だけなら順は無い）
        var isNearestFirst: Bool { km.count >= 2 }

        /// 行に添える距離の字。分からなければ nil
        func distance(of item: SavedSpotsMap.Item) -> String? { km[item.key].map(NearbyPhotos.label) }
    }

    /// 起点を決め直す間の行。**順はそのまま、距離だけ下げる**（古い距離を出さない）
    static func withoutDistance(_ rows: Rows) -> Rows { Rows(items: rows.items, km: [:]) }

    static func rows(_ split: SavedSpotsMap.Split, from here: Photo.Coords?) -> Rows {
        guard let here = SavedSpotsMap.usable(here) else {
            return Rows(items: split.pinned + split.unplaced, km: [:])
        }
        let measured = split.pinned.enumerated().compactMap { offset, item in
            item.coords.map { (offset: offset, item: item, km: TravelDistance.kilometers(from: here, to: $0)) }
        }
        // 同じ距離なら今までの順
        let sorted = measured.sorted { $0.km != $1.km ? $0.km < $1.km : $0.offset < $1.offset }
        return Rows(items: sorted.map(\.item) + split.unplaced,
                    km: Dictionary(sorted.map { ($0.item.key, $0.km) }, uniquingKeysWith: { first, _ in first }))
    }

    /// 1か所の距離の字（行きたい場所の地図の札）。位置か座標が分からなければ nil
    static func distance(to item: SavedSpotsMap.Item, from here: Photo.Coords?) -> String? {
        guard let here = SavedSpotsMap.usable(here), let there = item.coords else { return nil }
        return NearbyPhotos.label(km: TravelDistance.kilometers(from: here, to: there))
    }

    /// 取れた位置を「いまいる所」と言ってよい長さ（秒）。移動した後に、前の町からの距離を言わない。経路の画面と同じ10分
    static let freshSeconds: TimeInterval = 10 * 60

    /// いまいる所と言えるほど新しいか。取った時刻が分からなければ false（時計が戻った回も古いとみなす）
    static func isFresh(takenAt: Date?, now: Date) -> Bool {
        guard let takenAt else { return false }
        return (0..<freshSeconds).contains(now.timeIntervalSince(takenAt))
    }

    /// 取れた位置と、取った時刻
    struct Fix: Equatable {
        let coords: Photo.Coords
        let takenAt: Date
    }

    /// 現在地を取り直すか。**古くなった回と、前の1回が取れずに終わった回**（圏外で失敗した、断っていた人が設定で許した）。
    /// まだ1回も終わっていない間（尋ねている、取っている、取れた直後）は false——地図の最初の1回は、地図を現在地へ寄せる回
    static func needsRefresh(takenAt: Date?, state: CurrentLocation.State, now: Date) -> Bool {
        guard takenAt == nil else { return !isFresh(takenAt: takenAt, now: now) }
        return state == .failed || state == .denied
    }

    /// 起点に使う位置: 渡された物と自分で取った物の新しい方。`since` より前の物は使わない（古いと分かって取り直している間）
    static func latest(_ fixes: [Fix?], since: Date?) -> Fix? {
        fixes.compactMap { $0 }
            .filter { fix in since.map { fix.takenAt >= $0 } ?? true }
            .max { $0.takenAt < $1.takenAt }
    }

    /// 地図が知っている現在地の様子
    enum Here: Equatable {
        case known(Fix)
        /// いま取っている（開いた直後・古くなって取り直している）
        case finding
        case unknown
    }

    static func here(_ fix: Fix?, finding: Bool, now: Date) -> Here {
        if let fix, isFresh(takenAt: fix.takenAt, now: now) { return .known(fix) }
        return finding ? .finding : .unknown
    }

    /// 現在地の出どころ（マップの画面）。`ask` は要れば取り直しを始める口（尋ねない）、`read` は今の様子
    struct Source {
        let ask: @MainActor () -> Void
        let read: @MainActor () -> Here
    }

    /// シートの並びの起点を1回だけ決める。取っている最中なら少しだけ（ふだんは 1.5秒まで）待ち、間に合わなければ
    /// 位置なし。**決めたあとに届いた位置では並べ直さない**
    @MainActor
    static func settle(_ source: Source, tries: Int = 15, pause: UInt64 = 100_000_000) async -> Fix? {
        source.ask()
        for turn in 0...tries {
            switch source.read() {
            case .known(let fix): return fix
            case .unknown: return nil
            case .finding:
                guard turn < tries, !Task.isCancelled else { return nil }
                try? await Task.sleep(nanoseconds: pause)
            }
        }
        return nil
    }

    /// 背面へ行って戻ったかの印。通知の一覧を引き下ろしただけの出入り（背面へは行かない）は数えない
    struct AwayMark {
        private var wasAway = false

        /// 前面に戻った回だけ true
        mutating func changed(isActive: Bool, isBackground: Bool) -> Bool {
            if isBackground { wasAway = true }
            guard isActive, wasAway else { return false }
            wasAway = false
            return true
        }
    }
}
