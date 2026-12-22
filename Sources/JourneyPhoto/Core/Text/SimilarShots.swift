import Foundation

/// **似た写真を束にして、いい1枚を選ぶ**（案6・2026-12-22・板 Trv6New）。旅の下書きと今日の写真の見直しの画面で使う。
///
/// 前は写真を時間で均等に間引いて選んでいたので、ぶれた1枚や、続けて撮った似た2枚が選ばれた。ここでは
/// 撮った時刻が近く見た目も似た写真を1つの束にし、束の中でぶれが少なく、顔のよく写った1枚を上に置く。
///
/// - **端末の中だけで決める。** 絵を読むのは `SimilarShotReader`（Apple の Vision・通信なし・費用0円）。
///   ここは読んだ値だけを受け取る純関数で、Vision を知らない（単体テストで値を確かめる）
/// - 画面の言葉では「似た写真」「束」とだけ言う。残りの写真を悪く言わない
enum SimilarShots {

    // MARK: - 決まり

    /// 1つの束になれる、前の1枚からの時間（秒）。撮り直しや向きを変えた1枚まで
    static let window: TimeInterval = 180
    /// 「続けて撮った」とみなす時間（秒）。このあいだは、少し動いた写真も束に入れる
    static let burst: TimeInterval = 10
    /// 見た目の遠さの上限（Vision の特徴の距離・版2は 0〜2、同じ絵が 0）
    static let burstDistance = 0.5
    static let laterDistance = 0.35
    /// 束の中でいちばんはっきりした写真に対して、これより低ければ、ぶれているとみなす
    static let clearRatio = 0.6
    /// 顔の写り具合をこの幅で同じとみなす（わずかな差で、ぶれの少ない方を負けさせない）
    static let faceStep = 0.05

    // MARK: - 読んだ値

    /// 写っている顔の数と、その中でいちばん低い写り具合（0〜1。目を閉じている・ぶれている顔で低くなる）
    struct Faces: Equatable, Sendable {
        var count: Int
        var lowest: Double
    }

    /// 1つの旅を読んだ結果
    struct Reading: Equatable, Sendable {
        /// 似た写真の組（2枚以上だけ・日時順の id）
        var groups: [[String]] = []
        /// はっきりしている度合い（大きいほど、ぶれが少ない）
        var sharpness: [String: Double] = [:]
        var faces: [String: Faces] = [:]
    }

    /// 見直しの画面に並べる1つ。似た写真が無ければ1枚だけの束
    struct Stack: Identifiable, Equatable, Hashable, Sendable {
        /// 日時順の id（1枚以上）
        let ids: [String]
        /// 上に置く1枚
        let best: String

        var id: String { ids[0] }
        var isStack: Bool { ids.count > 1 }
    }

    // MARK: - どれを読むか

    /// 絵を読む写真（日時順）。**近い時間に別の1枚がある写真だけ**——1枚だけの写真は束にならないので読まない。
    /// `limit` を超えたら、間を空けずに撮った続きから先に入れる（似た写真が並ぶのはそこ）
    static func candidates(_ shots: [LibraryShot], limit: Int) -> [LibraryShot] {
        var runs: [[LibraryShot]] = []
        for shot in shots.sorted(by: { $0.date < $1.date }) {
            if let last = runs.last?.last, shot.date.timeIntervalSince(last.date) <= window {
                runs[runs.count - 1].append(shot)
            } else {
                runs.append([shot])
            }
        }
        runs = runs.filter { $0.count > 1 }
        guard runs.reduce(0, { $0 + $1.count }) > limit else { return runs.flatMap { $0 } }

        var kept: [LibraryShot] = []
        for run in runs.sorted(by: { pace($0) < pace($1) }) {
            let room = limit - kept.count
            guard room > 1 else { break }
            kept += run.prefix(room)
        }
        return kept.sorted { $0.date < $1.date }
    }

    /// 1枚あたりの間（秒）
    private static func pace(_ run: [LibraryShot]) -> TimeInterval {
        guard run.count > 1, let first = run.first, let last = run.last else { return .infinity }
        return last.date.timeIntervalSince(first.date) / Double(run.count - 1)
    }

    // MARK: - 束ねる

    /// 似た写真の組（2枚以上だけ）。`distance` は2枚の見た目の遠さ（読めなければ nil＝似ていない）。
    ///
    /// 束の**最後の1枚と最初の1枚の両方**に似ているときだけ足す。最後の1枚とだけ比べると、少しずつ向きを変えた
    /// 写真が鎖のようにつながり、別の景色まで1つの束になる
    static func groups(_ shots: [LibraryShot], distance: (String, String) -> Double?) -> [[String]] {
        var open: [[LibraryShot]] = []
        for shot in shots.sorted(by: { $0.date < $1.date }) {
            var nearest: (index: Int, distance: Double)?
            for (index, members) in open.enumerated() {
                guard let first = members.first, let last = members.last else { continue }
                let gap = shot.date.timeIntervalSince(last.date)
                guard gap <= window, let toLast = distance(last.id, shot.id) else { continue }
                guard let toFirst = members.count == 1 ? toLast : distance(first.id, shot.id) else { continue }
                let far = max(toLast, toFirst)
                guard far <= (gap <= burst ? burstDistance : laterDistance) else { continue }
                if let current = nearest, current.distance <= far { continue }
                nearest = (index, far)
            }
            if let nearest {
                open[nearest.index].append(shot)
            } else {
                open.append([shot])
            }
        }
        return open.filter { $0.count > 1 }.map { $0.map(\.id) }
    }

    /// 1つの場所の写真（日時順の id）を束に分ける。**場所をまたぐ束は作らない**——同じ組の写真でも場所が違えば、
    /// それぞれの場所で束にする。並びは束の最初の1枚の順。
    /// `preferred` は初めから選べる写真（旅では位置のある写真）。束の中に在れば、上の1枚はその中から選ぶ
    static func stacks(_ ids: [String], reading: Reading?, preferred: Set<String>) -> [Stack] {
        guard let reading, !reading.groups.isEmpty else { return ids.map { Stack(ids: [$0], best: $0) } }
        var groupOf: [String: Int] = [:]
        for (index, group) in reading.groups.enumerated() {
            for id in group { groupOf[id] = index }
        }
        var order: [[String]] = []
        var slot: [Int: Int] = [:]
        for id in ids {
            guard let group = groupOf[id] else { order.append([id]); continue }
            if let found = slot[group] {
                order[found].append(id)
            } else {
                slot[group] = order.count
                order.append([id])
            }
        }
        return order.map { members in
            let pool = members.filter(preferred.contains)
            return Stack(ids: members, best: best(of: pool.isEmpty ? members : pool, reading: reading))
        }
    }

    // MARK: - 束の1枚を選ぶ

    /// 束の上に置く1枚。
    ///
    /// 1. ぶれた写真を外す（束の中でいちばんはっきりした1枚の `clearRatio` 倍に届かないもの）
    /// 2. 顔があれば、いつもの人数がそろった中で、いちばん写りの低い顔がいちばんよく写っている1枚
    ///    （1人でも目を閉じていれば下がる）。顔の無い束と、顔を読み切れなかった束は飛ばす
    /// 3. 残りの中で、いちばんはっきりした1枚。同じなら先に撮った方
    ///
    /// 絵が1枚も読めていなければ、真ん中の1枚
    static func best(of ids: [String], reading: Reading) -> String {
        let read = ids.compactMap { id in reading.sharpness[id].map { (id: id, sharp: $0) } }
        guard let peak = read.map(\.sharp).max() else { return ids[ids.count / 2] }
        var pool = read.filter { $0.sharp >= peak * clearRatio }

        let faces = pool.compactMap { reading.faces[$0.id] }
        if faces.count == pool.count, faces.contains(where: { $0.count > 0 }) {
            let usual = faces.map(\.count).sorted()[faces.count / 2]
            func grade(_ id: String) -> Int {
                guard let face = reading.faces[id], face.count > 0, face.count >= usual else { return -1 }
                return Int((face.lowest / faceStep).rounded())
            }
            let top = pool.map { grade($0.id) }.max() ?? -1
            pool = pool.filter { grade($0.id) == top }
        }
        // `max` は同じ値なら先の要素を返す（先に撮った方）
        return pool.max { $0.sharp < $1.sharp }?.id ?? ids[ids.count / 2]
    }

    /// 絵がはっきりしている度合い。明るさの急な変わり目（縁）の強さを、絵ぜんたいの明るさの散らばりで割る。
    /// ぶれると縁だけが弱くなるので下がる。割るのは、霧や曇りの写真を「ぶれている」と取り違えないため
    ///
    /// `gray` は明るさ（0〜255）を上の行から並べたもの
    static func sharpness(gray: [UInt8], width: Int, height: Int) -> Double {
        guard width > 2, height > 2, gray.count >= width * height else { return 0 }
        var edges = 0.0, edgesSquared = 0.0, light = 0.0, lightSquared = 0.0
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let i = y * width + x
                let here = Double(gray[i])
                let around = Double(gray[i - 1]) + Double(gray[i + 1]) + Double(gray[i - width]) + Double(gray[i + width])
                let edge = around - 4 * here
                edges += edge
                edgesSquared += edge * edge
                light += here
                lightSquared += here * here
            }
        }
        let n = Double((width - 2) * (height - 2))
        let edgeSpread = edgesSquared / n - (edges / n) * (edges / n)
        let lightSpread = lightSquared / n - (light / n) * (light / n)
        // 25 は、一色に近い絵（空だけの写真）で割り算が暴れないための下駄
        return max(0, edgeSpread) / (max(0, lightSpread) + 25)
    }

    // MARK: - 控え

    /// 同じ旅を開き直したときに、前に読んだ結果を使う鍵。写真が増えたり減ったりしたら別の鍵
    static func memoKey(_ trip: LibraryTrip) -> String {
        "\(trip.id)#\(trip.shots.count)#\(trip.shots.last?.id ?? "-")"
    }
}
