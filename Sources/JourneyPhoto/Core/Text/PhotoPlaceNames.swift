import Foundation

/// AI の答えた名前を、公開の観光スポットに突き合わせる表（2026-12-26）。
///
/// 🔴 **丸ごと同じ名前だけ。** 含む、似ている、地図にある、では出さない（撮影地の分かっている80枚で測ったら、
/// 突き合わせないと間違いが3倍になった）。サーバーの測る道具と同じそろえ方（`photo-place-score.ts` の `norm`）
struct PhotoPlaceNames: Sendable {

    let spots: [OfficialSpot]
    private let owners: [String: [Int]]

    /// 同じ名前の所がこれより多ければ、決めようがないので出さない
    static let maxOwners = 3

    init(index: [OfficialSpot], aliases: [String: [String]]) {
        spots = index.filter { !$0.isDraft }
        var owners: [String: [Int]] = [:]
        for (i, spot) in spots.enumerated() {
            let bare = spot.name.replacingOccurrences(of: #"[（(].*?[）)]"#, with: "", options: .regularExpression)
            let names = [spot.name, bare, spot.nameEn ?? ""] + (aliases[spot.slug] ?? []) + (spot.aliases?.value ?? [])
            for key in Set(names.map(Self.key)) where !key.isEmpty { owners[key, default: []].append(i) }
        }
        self.owners = owners
    }

    /// 空白、記号、ラテン字の点を落とし、大小と全角半角をそろえる。日本語の濁点は残す（「カラス」と「ガラス」は別）
    static func key(_ name: String) -> String {
        let bare = String(String.UnicodeScalarView(
            name.decomposedStringWithCompatibilityMapping.unicodeScalars.filter { !(0x300...0x36F).contains($0.value) }))
        return bare.precomposedStringWithCompatibilityMapping.lowercased()
            .filter { $0.unicodeScalars.contains { $0.properties.isAlphabetic || $0.properties.numericType == .decimal } }
    }

    /// 当たった観光スポット（AI の自信の順）。同じ名前の所がいくつもあれば、AI の言った県や国に合う方
    func match(_ answers: [PhotoPlaceReply.Candidate]) -> [OfficialSpot] {
        var seen = Set<Int>()
        var found: [OfficialSpot] = []
        for answer in answers {
            for name in [answer.name, answer.nameEn] {
                var hits = owners[Self.key(name)] ?? []
                if hits.count > 1 {
                    let said = Self.key(answer.area + answer.country)
                    let near = hits.filter { i in
                        [spots[i].region?.prefecture, spots[i].region?.country].contains { region in
                            region.map(Self.key).map { !$0.isEmpty && said.contains($0) } == true
                        }
                    }
                    if !near.isEmpty { hits = near }
                }
                guard hits.count <= Self.maxOwners else { continue }
                for i in hits where seen.insert(i).inserted { found.append(spots[i]) }
            }
        }
        return Array(found.prefix(PlaceCandidates.limit))
    }
}
