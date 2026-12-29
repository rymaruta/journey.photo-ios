import Foundation

/// 札「フィルム」の中の、組の札1つ（**純**・2026-12-29）: おすすめ／各組（`PhotoPresets.groups`）／自分の
enum PhotoFilmShelf: Equatable, Hashable, Identifiable {
    case recommended
    case group(String)
    case own

    var id: String {
        switch self {
        case .recommended: return "recommended"
        case .group(let id): return id
        case .own: return "own"
        }
    }

    var identifier: String { "photoEdit.group.\(id)" }

    var name: String {
        switch self {
        case .recommended: return L("おすすめ", "For you")
        case .group(let id): return PhotoPresets.groups.first { $0.id == id }?.name ?? ""
        case .own: return L("自分の", "Mine")
        }
    }

    /// 並び。「自分の」は、残したフィルムがあるときと、ここで残せるとき（「くわしく」）
    static func all(hasOwn: Bool) -> [PhotoFilmShelf] {
        [.recommended] + PhotoPresets.groups.map { .group($0.id) } + (hasOwn ? [.own] : [])
    }

    /// 選んであるフィルムのある組（編集画面を開いたとき、ここを開いておく）。
    /// なし、おまかせ、もう消した自分のフィルムは「おすすめ」
    static func shelf(for id: String?, own: [OwnPhotoFilm]) -> PhotoFilmShelf {
        guard let id else { return .recommended }
        if own.contains(where: { $0.id == id }) { return .own }
        return PhotoPresets.groups.first { $0.presets.contains { $0.id == id } }.map { .group($0.id) } ?? .recommended
    }

    /// この組の見本の並び
    func items(own: [OwnPhotoFilm]) -> [PhotoFilmItem] {
        switch self {
        case .recommended:
            return [.auto, .noFilm] + PhotoPresets.featuredIds.compactMap(PhotoPresets.preset(id:)).map(PhotoFilmItem.preset)
        case .group(let id):
            return (PhotoPresets.groups.first { $0.id == id }?.presets ?? []).map(PhotoFilmItem.preset)
        case .own:
            return own.map(PhotoFilmItem.own)
        }
    }

    /// 次に描く見本。**開いている組から先に**、残りは後。`done` はもう描いた（か描けなかった）見本の id。
    /// 1枚ごとに聞くので、描いている途中で組を替えたり、自分のフィルムを残したりしても、そこから先に描く
    static func nextToDraw(opening shelf: PhotoFilmShelf, own: [OwnPhotoFilm], done: Set<String>) -> PhotoFilmItem? {
        for next in [shelf] + all(hasOwn: true) {
            if let item = next.items(own: own).first(where: { !done.contains($0.id) }) { return item }
        }
        return nil
    }
}

/// 見本の列に並ぶもの1つ
enum PhotoFilmItem: Equatable, Identifiable {
    case auto
    case noFilm
    case preset(PhotoPreset)
    case own(OwnPhotoFilm)

    /// 見本の絵の鍵。「なし」は前からの鍵（`PhotoEditPreview.noneKey`）
    var id: String {
        switch self {
        case .auto: return PhotoRecipe.PresetChoice.autoId
        case .noFilm: return PhotoEditPreview.noneKey
        case .preset(let preset): return preset.id
        case .own(let film): return film.id
        }
    }

    var identifier: String { "photoEdit.film.\(self == .noFilm ? "none" : id)" }

    var name: String {
        switch self {
        case .auto: return L("おまかせ", "Auto")
        case .noFilm: return L("なし", "None")
        case .preset(let preset): return preset.name
        case .own(let film): return film.name
        }
    }

    /// 見本の絵のレシピ（強さ 1）。`auto` は写真から決めた見た目（まだなら nil ＝描かずに待つ）
    func thumbRecipe(auto: PhotoLook?) -> PhotoRecipe? {
        switch self {
        case .auto: return auto.map { PhotoRecipe(preset: .init(id: id, look: $0)) }
        case .noFilm: return .identity
        case .preset: return PhotoRecipe(preset: .init(id: id))
        case .own(let film): return PhotoRecipe(preset: film.choice)
        }
    }

    func isSelected(in recipe: PhotoRecipe) -> Bool {
        self == .noFilm ? recipe.preset == nil : recipe.preset?.id == id
    }
}
