import Foundation

/// 写真を、端末の中で特徴（数の並び）にする係の口。**同じ版の表（`PlaceFeatureTable`）とだけ組になる**
///
/// - `feature` は画面の外の専用の列から、1枚ずつ呼ぶ。終わるまで戻らない作りでよい
/// - 渡すのは、投稿する写真のファイルの中身。向きを直して読む（`ImagePreparer.downsampledImage`）
/// - 返すのは、モデルの出した値のまま（個数は表の `inputs`）。慣らしは表の側で掛ける。長さは1にそろえなくてよい
protocol PlaceFeatureExtractor: Sendable {
    var version: String { get }
    func feature(of photo: Data) throws -> [Float]
}

/// 観光スポットの代表写真の特徴の表（1か所1行、1つの値は1バイト）。形の合わないファイルは使わない（nil）
///
/// ファイルの形（作る側は photo-gallery の `docs/photo-match-data.md`）: 「JPPF」の4字、見出しの長さ（4バイト、下の桁が先）、
/// 見出しの JSON（`Header`）、続けて `spotIds` の順に、1行 `dimension` バイトの符号つきの整数（-127〜127）
struct PlaceFeatureTable: Sendable {

    private struct Header: Decodable {
        let version: String
        let dimension: Int
        let count: Int
        let spotIds: [String]
        let projection: Projection?
    }

    /// 慣らしの表。どちらも float32（下の桁が先）を base64 にした字で、`matrix` は `inputs` 行 × `dimension` 列
    private struct Projection: Decodable {
        let inputs: Int
        let mean: Data
        let matrix: Data
    }

    static let magic = Data("JPPF".utf8)

    let version: String
    let dimension: Int
    let spotIds: [String]
    /// 受け取る特徴の個数
    let inputs: Int
    private let values: [Int8]
    /// 慣らし。無い表は、特徴をそのまま比べる
    private let mean: [Float], matrix: [Float]

    init?(_ file: Data) {
        let file = Data(file), start = Self.magic.count + 4
        guard file.count >= start, file.prefix(Self.magic.count) == Self.magic else { return nil }
        let length = file[Self.magic.count..<start].reversed().reduce(0) { $0 << 8 | Int($1) }
        guard file.count - start >= length,
              let header = try? JSONDecoder().decode(Header.self, from: file[start..<(start + length)]),
              !header.version.isEmpty, (1...4096).contains(header.dimension), header.count > 0,
              header.count == header.spotIds.count, Set(header.spotIds).count == header.count,
              file.count - start - length == header.count * header.dimension else { return nil }
        inputs = header.projection?.inputs ?? header.dimension
        (mean, matrix) = (Self.floats(header.projection?.mean), Self.floats(header.projection?.matrix))
        guard (1...4096).contains(inputs), mean.count == (header.projection == nil ? 0 : inputs), matrix.count == mean.count * header.dimension,
              (mean + matrix).allSatisfy(\.isFinite) else { return nil }
        (version, dimension, spotIds) = (header.version, header.dimension, header.spotIds)
        values = file[(start + length)...].map(Int8.init(bitPattern:))
    }

    private static func floats(_ data: Data?) -> [Float] {
        let bytes = [UInt8](data ?? Data())
        return stride(from: 0, to: bytes.count - bytes.count % 4, by: 4).map { i in
            Float(bitPattern: (0..<4).reversed().reduce(UInt32(0)) { $0 << 8 | UInt32(bytes[i + $1]) })
        }
    }

    /// 写真の特徴に慣らしを掛け、長さを1にそろえる。個数が違う、数でない、全部0なら nil
    func query(_ feature: [Float]) -> [Float]? {
        guard feature.count == inputs else { return nil }
        var out = feature
        if !matrix.isEmpty {
            out = [Float](repeating: 0, count: dimension)
            for i in 0..<inputs {
                let value = feature[i] - mean[i]
                for j in 0..<dimension { out[j] += value * matrix[i * dimension + j] }
            }
        }
        let length = out.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return length > 0 && length.isFinite ? out.map { $0 / length } : nil
    }

    /// `query` と、その行の似ている度合い（長さを1にそろえた内積。-1〜1）。値が全部0の行は nil
    func score(_ query: [Float], row: Int) -> Double? {
        var dot: Float = 0, own: Float = 0
        for i in 0..<dimension {
            let value = Float(values[row * dimension + i])
            dot += value * query[i]
            own += value * value
        }
        return own > 0 ? Double(dot / own.squareRoot()) : nil
    }
}

/// 1枚を見比べた結果
struct PlaceComparison: Sendable {
    /// AI の答えた国と県（読めなければ nil）
    let answered: PlaceMatchRules.Area?
    let points: [PlaceMatchRules.Point]
    /// `points` の観光スポット
    let spots: [String: OfficialSpot]
}

/// 写真を観光スポットの代表写真と見比べる係（2026-12-27）。端末の中だけで、何も送らない
struct PlaceMatcher: Sendable {

    /// 係を用意する口（起動のときに渡す）。**無い、nil を返す間は、撮影地の候補は AI の答えのまま**
    @MainActor static var load: (@MainActor () async -> PlaceMatcher?)?

    /// 見比べの計算を並べる、アプリで1本の列。待つのをやめても計算は途中で止まらないので、前の1枚が終わるまで次を始めない
    static let line = DispatchQueue(label: "photo.journey.place-match", qos: .utility)

    private let extractor: any PlaceFeatureExtractor
    private let table: PlaceFeatureTable

    /// 特徴を作る係と表の版が違えば使わない
    init?(extractor: any PlaceFeatureExtractor, table: PlaceFeatureTable) {
        guard extractor.version == table.version else { return nil }
        (self.extractor, self.table) = (extractor, table)
    }

    /// 順番を待って見比べる。`limit` 秒までに終わらなければ nil
    func compare(_ photo: Data, answer: PhotoPlaceAnswer, cards: [OfficialSpot], among spots: [OfficialSpot],
                 limit: TimeInterval) async -> PlaceComparison? {
        await MichiReadRunner.run(limit: limit, on: Self.line) { deadline in
            compare(photo, answer: answer, cards: cards, among: spots, isOver: { deadline.isOver })
        }
    }

    /// AI の答えた国と、AI の札の国の中の点。比べる物が無い、特徴を作れない、途中で止められたら nil。重いので画面の外で呼ぶ
    func compare(_ photo: Data, answer: PhotoPlaceAnswer, cards: [OfficialSpot], among spots: [OfficialSpot],
                 isOver: () -> Bool = { false }) -> PlaceComparison? {
        let answered = PlaceAreas(spots: spots).read(answer)
        let countries = Set(cards.map { PlaceAreas.area(of: $0).country } + [answered?.country].compactMap { $0 })
        let near = Dictionary(spots.filter { countries.contains(PlaceAreas.area(of: $0).country) }.map { ($0.spotId, $0) },
                              uniquingKeysWith: { first, _ in first })
        let rows = table.spotIds.indices.filter { near[table.spotIds[$0]] != nil }
        guard !rows.isEmpty, !isOver(), let feature = try? extractor.feature(of: photo),
              let query = table.query(feature) else { return nil }
        var points: [PlaceMatchRules.Point] = []
        for row in rows {
            if isOver() { return nil }
            let id = table.spotIds[row]
            guard let spot = near[id], let score = table.score(query, row: row) else { continue }
            points.append(.init(id: id, area: PlaceAreas.area(of: spot), score: score))
        }
        return points.isEmpty ? nil : PlaceComparison(answered: answered, points: points, spots: near)
    }
}
