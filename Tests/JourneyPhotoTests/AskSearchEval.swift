import XCTest
@testable import JourneyPhoto

/// 「AI に聞く」の探す力を測る物差し。質問ごとに「守るべき条件」を JSON で書き、選んだ観光スポットを機械で判定する。
///
/// - 台帳の全部（7,500件あまり）はリポジトリに入れない。手元に `index.json`（分けた置き場の索引と同じ形）、
///   `full.json`（詳細つきの行）、質問の JSON を置き、`JP_ASK_EVAL=<置き場>`、`JP_ASK_EVAL_SET=<質問のファイル>` を付けて流す
/// - 付けない回（ふだんの試験）は `AskSearchTests` の小さい見本の台帳だけを見る
struct AskSearchEval {

    /// 条件（書いた欄だけを見る）。字の欄は正規表現
    struct Pred: Decodable {
        var pref: String?
        var city: String?
        var country: String?
        var cat: String?
        var or_name: String?
        var or_text: String?
        var name: String?
        var text: String?
        var text2: String?
        var season: String?
        var time: String?
        /// 海岸、岬、島、灯台、港が何 km の中にあるか（自分がそうでもよい）
        var coast: Double?
        /// 現在地から何 km
        var km: Double?
        var within: Near?
        struct Near: Decodable {
            let name: String, km: Double
            init(from decoder: Decoder) throws {
                var c = try decoder.unkeyedContainer()
                name = try c.decode(String.self)
                km = try c.decode(Double.self)
            }
        }
    }

    struct Share: Decodable {
        let min: Double, pred: Pred
        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            min = try c.decode(Double.self)
            pred = try c.decode(Pred.self)
        }
    }

    struct Case: Decodable {
        let q: [String]
        var here: [Double]?
        var min: Int?
        var max: Int?
        var all: Pred?
        var first: Pred?
        var share: Share?
        var share2: Share?
        var any: [String]?
        var none: [String]?
        /// 違う県（海外は国）がいくつ以上
        var prefs: Int?
        var cities: Int?
        /// 材料に書いてあるべきこと（どれも・正規表現）
        var note: [String]?
        /// 前の回に出した所を含まない
        var disjoint: Bool?
        /// 前の回に出した所の中だけ
        var subset: Bool?
        /// 小さい見本の台帳（`ask-search-spots.json`）でも判定できる（`ask-search-tuned.json` だけが使う）
        var sample: Bool?
    }

    /// 1回の探した結果
    struct Outcome {
        var ids: [String] = []
        /// AI に渡す「条件と分からないこと」の文
        var note = ""
        /// AI に渡す行の字の数
        var chars = 0
        var ms = 0.0
    }

    let rows: [String: OfficialSpot]
    let coasts: [Photo.Coords]

    init(full: [OfficialSpot]) {
        rows = Dictionary(full.map { ($0.spotId, $0) }, uniquingKeysWith: { a, _ in a })
        coasts = full.filter { ["海岸", "岬", "島", "灯台", "港"].contains($0.category ?? "") }.compactMap(\.coords)
    }

    static func hit(_ text: String?, _ pattern: String) -> Bool {
        (text ?? "").range(of: pattern, options: .regularExpression) != nil
    }

    /// AI に渡る資料の字の数（サーバーの `aiAsk.ts` の `sourceLine` と同じ並べ方で数える）
    static func promptChars(_ sources: [AskService.Source]) -> Int {
        sources.reduce(0) { sum, s in
            switch s {
            case .help(let title, let body): return sum + "1. 使い方の頁「\(title)」: \(body)".count
            case .spot(let name, let area, let category, let seasons, let times, let note):
                let labels = seasons.compactMap(SpotBodyText.seasonLabel).joined(separator: "/")
                let hours = times.compactMap(SpotBodyText.timeLabel).joined(separator: "/")
                return sum + "1. 観光スポット \(name)（\(area)、\(category)）".count + (labels.isEmpty ? 0 : labels.count + 4)
                    + (hours.isEmpty ? 0 : hours.count + 5) + (note.map { $0.count + 5 } ?? 0)
            }
        }
    }

    static func text(_ s: OfficialSpot) -> String {
        ([s.name, s.category ?? "", s.summary ?? ""] + s.seasons.map(\.text) + s.times.map(\.text)).joined(separator: "\n")
    }

    func matches(_ s: OfficialSpot, _ p: Pred, here: Photo.Coords?) -> Bool {
        if let v = p.pref, !Self.hit(s.region?.prefecture, v) { return false }
        if let v = p.city, !Self.hit([s.region?.prefecture, s.region?.city].compactMap { $0 }.joined(separator: " "), v) { return false }
        if let v = p.country, !Self.hit(s.region?.country, v) { return false }
        let body = Self.text(s)
        if let v = p.cat {
            let ok = Self.hit(s.category, v) || p.or_name.map { Self.hit(s.name, $0) } ?? false || p.or_text.map { Self.hit(body, $0) } ?? false
            if !ok { return false }
        }
        if let v = p.name, !Self.hit(s.name, v) { return false }
        if let v = p.text, !Self.hit(body, v) { return false }
        if let v = p.text2, !Self.hit(body, v) { return false }
        if let v = p.season, !s.seasonKeys.contains(v) { return false }
        if let v = p.time, !s.timeKeys.contains(where: { Self.hit($0, v) }) { return false }
        if let v = p.coast {
            guard let c = s.coords, coasts.contains(where: { TravelDistance.kilometers(from: c, to: $0) <= v }) else { return false }
        }
        if let v = p.km {
            guard let c = s.coords, let here, TravelDistance.kilometers(from: c, to: here) <= v else { return false }
        }
        if let v = p.within {
            guard let c = s.coords, let o = (rows.values.first { $0.name == v.name } ?? rows.values.first { $0.name.contains(v.name) })?.coords,
                  TravelDistance.kilometers(from: c, to: o) <= v.km else { return false }
        }
        return true
    }

    /// 満たさなかったこと（空なら合格）。`note` だけは別に数えられるよう頭に印を付ける
    func failures(_ c: Case, _ out: Outcome, previous: [String]) -> [String] {
        let here = c.here.map { Photo.Coords(lat: $0[0], lng: $0[1]) }
        let spots = out.ids.compactMap { rows[$0] }
        var bad: [String] = []
        if let v = c.min, spots.count < v { bad.append("数 \(spots.count) < \(v)") }
        if let v = c.max, spots.count > v { bad.append("数 \(spots.count) > \(v)") }
        if let p = c.all {
            let ng = spots.filter { !matches($0, p, here: here) }
            if !ng.isEmpty { bad.append("合わない: " + ng.map(\.name).joined(separator: "、")) }
        }
        if let p = c.first, spots.first.map({ matches($0, p, here: here) }) != true { bad.append("1つ目が違う") }
        for s in [c.share, c.share2].compactMap({ $0 }) {
            let n = spots.filter { matches($0, s.pred, here: here) }.count
            if spots.isEmpty || Double(n) / Double(spots.count) < s.min - 0.001 { bad.append("割合 \(n)/\(spots.count) < \(s.min)") }
        }
        if let names = c.any, !spots.contains(where: { names.contains($0.name) }) { bad.append("入っていない: " + names.joined(separator: "か")) }
        if let names = c.none, spots.contains(where: { names.contains($0.name) }) { bad.append("入れない所が入った") }
        if let v = c.prefs, Set(spots.map { $0.region?.country ?? $0.region?.prefecture ?? "" }).count < v { bad.append("県が偏った") }
        if let v = c.cities, Set(spots.map { $0.region?.city ?? "" }).count < v { bad.append("市が偏った") }
        if c.disjoint == true, spots.contains(where: { previous.contains($0.spotId) }) { bad.append("前と同じ所") }
        if c.subset == true, spots.contains(where: { !previous.contains($0.spotId) }) { bad.append("前に無い所") }
        for n in c.note ?? [] where !Self.hit(out.note, n) { bad.append("材料に無い: \(n)") }
        return bad
    }
}

/// 手元の台帳の全部で測る（`JP_ASK_EVAL` を付けた回だけ）
final class AskSearchEvalTests: XCTestCase {

    func testFullLedger() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["JP_ASK_EVAL"] else { throw XCTSkip("JP_ASK_EVAL が無い") }
        let base = URL(fileURLWithPath: dir)
        guard case .ok(let index) = OfficialSpotService.decodeFeedIndex(try Data(contentsOf: base.appendingPathComponent("index.json"))) else {
            return XCTFail("索引が読めない")
        }
        let full = try JSONDecoder.api.decode(LenientOfficialSpotList.self, from: Data(contentsOf: base.appendingPathComponent("full.json"))).spots
        // 質問は、置き場に無ければ `Tests/Fixtures` の物（`JP_ASK_EVAL_SET=ask-search-tuned.json`）
        let set = env["JP_ASK_EVAL_SET"] ?? "dev.json"
        let placed = base.appendingPathComponent(set)
        let questions = FileManager.default.fileExists(atPath: placed.path) ? placed : AskSearchTests.fixtures.appendingPathComponent(set)
        let cases = try JSONDecoder().decode([AskSearchEval.Case].self, from: Data(contentsOf: questions))
        let eval = AskSearchEval(full: full)
        let details = Dictionary(full.map { ($0.spotId, $0) }, uniquingKeysWith: { a, _ in a })
        let useFull = env["JP_ASK_EVAL_ROWS"] == "full"
        let rows = useFull ? index.rows.map { r in details[r.spotId].map(r.merged) ?? r } : index.rows
        var lines: [String] = []
        var pass = 0, searchPass = 0, chars = 0, ms: [Double] = []
        for c in cases {
            let here = c.here.map { Photo.Coords(lat: $0[0], lng: $0[1]) }
            let outs = await AskSearchEvalRunner.run(c.q, rows: rows, details: details, here: here)
            let out = outs.last ?? .init()
            let bad = eval.failures(c, out, previous: outs.dropLast().last?.ids ?? [])
            if bad.isEmpty { pass += 1 }
            if bad.allSatisfy({ $0.hasPrefix("材料に無い") }) { searchPass += 1 }
            chars += out.chars
            ms.append(out.ms)
            let names = out.ids.compactMap { eval.rows[$0] }.map { "\($0.name)(\($0.region?.prefecture ?? $0.region?.country ?? ""))" }
            lines.append("\(bad.isEmpty ? "○" : "×") \(c.q.joined(separator: " → ")) | \(out.ids.count) \(names.joined(separator: "、")) | \(out.note.replacingOccurrences(of: "\n", with: " / ")) | \(bad.joined(separator: "; ")) | \(out.chars)字 \(Int(out.ms))ms")
        }
        ms.sort()
        lines.append("合計 \(pass)/\(cases.count)、探す所だけ \(searchPass)/\(cases.count)、字の平均 \(chars / max(cases.count, 1))、時間の中央 \(Int(ms[ms.count / 2]))ms 最大 \(Int(ms.last ?? 0))ms")
        // 画面への出力は `swift test` の管で途中が抜けることがあるので、ファイルに書く
        try lines.joined(separator: "\n").write(to: base.appendingPathComponent(env["JP_ASK_EVAL_OUT"] ?? "out.txt"), atomically: true, encoding: .utf8)
        print(lines.last ?? "")
    }
}
