import Foundation
@testable import JourneyPhoto

/// 物差し（`AskSearchEval`）に、本物と同じ道（索引の行で探す → 要る行だけ詳細を重ねる → 選ぶ）を通した結果を渡す
enum AskSearchEvalRunner {
    static func run(_ questions: [String], rows: [OfficialSpot], details: [String: OfficialSpot],
                    here: Photo.Coords?) async -> [AskSearchEval.Outcome] {
        var past: [AskConditions.Past] = []
        var out: [AskSearchEval.Outcome] = []
        for q in questions {
            let start = Date()
            let brief = await AskBrief.make(q, past: past, spots: rows, here: here) { all, needed in
                // 詳細は区分（県、国）ごとに届く
                let shards = Set(needed.compactMap(\.shard))
                return all.map { r in r.shard.map(shards.contains) == true ? details[r.spotId].map(r.merged) ?? r : r }
            }
            let ms = Date().timeIntervalSince(start) * 1000
            let sources = AskService.sources(text: q, brief: brief)
            out.append(.init(ids: brief.picks.map(\.spot.spotId), note: brief.about ?? "", chars: AskSearchEval.promptChars(sources), ms: ms))
            past.append(.init(question: q, spotIds: brief.picks.map(\.spot.spotId)))
        }
        return out
    }
}
