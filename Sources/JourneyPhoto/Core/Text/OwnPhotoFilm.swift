import Foundation

/// 「自分のフィルム」1つ（**純**・2026-12-29）。「くわしく」の「今の色を残す」で作る
struct OwnPhotoFilm: Equatable, Identifiable, Codable {
    /// `own-<UUID>`。レシピ（`PhotoRecipe.PresetChoice.id`）にもこれを残す
    let id: String
    var name: String
    let look: PhotoLook
    /// 残したときに動かしていたつまみ、トーンカーブ、色ごと（見た目にもう溶けている）。無ければ nil。
    /// 同じ写真を開き直してこのフィルムを選んだとき、同じ直しを二重にかけないために持つ
    var dials: PhotoRecipe?

    /// 選んだときにレシピへ入れるもの。**強さは 100 から**——残したときの色がそのまま出る
    var choice: PhotoRecipe.PresetChoice { .init(id: id, strength: 1, look: look) }
}

/// 自分のフィルムの並び（**純**）。端末に残すのは `OwnFilmStore`
struct OwnPhotoFilms: Equatable, Codable {

    /// 残せる数
    static let limit = 30
    /// 名前の長さ（文字）
    static let nameLimit = 20

    private(set) var films: [OwnPhotoFilm] = []

    var isFull: Bool { films.count >= Self.limit }

    init() {}

    /// 今の色を残す。名前は「自分の1」のように自動で付ける。いっぱいなら nil
    mutating func add(_ look: PhotoLook, dials: PhotoRecipe? = nil, uuid: UUID = UUID()) -> OwnPhotoFilm? {
        guard !isFull else { return nil }
        let film = OwnPhotoFilm(id: PhotoRecipe.PresetChoice.ownPrefix + uuid.uuidString.lowercased(),
                                name: nextName, look: look.sanitized, dials: dials)
        films.append(film)
        return film
    }

    /// 使っていない一番小さい番号の名前
    private var nextName: String {
        let used = Set(films.map(\.name))
        var number = 1
        while used.contains(Self.automaticName(number)) { number += 1 }
        return Self.automaticName(number)
    }

    static func automaticName(_ number: Int) -> String { L("自分の\(number)", "Mine \(number)") }

    /// 名前を変える。前後の空白を除き、長すぎれば切る。空なら変えない
    mutating func rename(_ id: String, to name: String) {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.nameLimit))
        guard !trimmed.isEmpty, let index = films.firstIndex(where: { $0.id == id }) else { return }
        films[index].name = trimmed
    }

    mutating func remove(_ id: String) {
        films.removeAll { $0.id == id }
    }

    // MARK: - 読み書き

    private enum CodingKeys: String, CodingKey { case films }

    /// 1つずつ読み、**壊れたものだけ飛ばす**（1つのために残りを失わない）。並びそのものが読めなければ投げる
    init(from decoder: Decoder) throws {
        struct Row: Decodable {
            let film: OwnPhotoFilm?
            init(from decoder: Decoder) throws { film = try? OwnPhotoFilm(from: decoder) }
        }
        let rows = try decoder.container(keyedBy: CodingKeys.self).decode([Row].self, forKey: .films)
        var seen = Set<String>()
        films = rows.compactMap(\.film).filter {
            $0.id.hasPrefix(PhotoRecipe.PresetChoice.ownPrefix) && seen.insert($0.id).inserted
        }
    }
}
