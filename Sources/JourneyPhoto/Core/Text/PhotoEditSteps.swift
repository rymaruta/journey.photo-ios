import Foundation

/// 「これまでの手順」（**純**・2026-12-29・くわしく）。直した手を並べ、押した所まで戻る。
///
/// **手の名前は、前後のレシピの違いから決める。** 直すたびに名前を渡す形だと、道具を足したときに付け忘れるうえ、
/// 履歴（`PhotoEditHistory`）に絵と関わらない物が増える
enum PhotoEditSteps {

    struct Row: Identifiable, Equatable {
        /// 何手目か（0 が並びの始まり。`PhotoEditHistory.go(to:)` に渡す）
        let id: Int
        let name: String
        let isCurrent: Bool
    }

    /// 新しい手が上。取り消した手（やり直せる分）も、今より上に残る
    static func rows(_ history: PhotoEditHistory) -> [Row] {
        let all = history.recipes
        return all.indices.reversed().map { index in
            Row(id: index, name: index == 0 ? firstName(history) : name(from: all[index - 1], to: all[index]),
                isCurrent: index == history.position)
        }
    }

    /// 始まりの行。古い手は捨てる（`PhotoEditHistory.limit`）ので、開いたときの姿とは限らない
    private static func firstName(_ history: PhotoEditHistory) -> String {
        let first = history.recipes[0].withoutSavedDials
        if first != history.original.withoutSavedDials { return L("これより前の手順", "Earlier steps") }
        return first.isIdentity ? L("元の写真", "Original photo") : L("開いたときの写真", "Photo as opened")
    }

    /// `a` を `b` にした手の名前。いくつも変わっていれば、最初の1つに「など」を付ける
    static func name(from a: PhotoRecipe, to b: PhotoRecipe) -> String {
        // フィルムを選んだ手では、溶かしたつまみも一緒に 0 に戻ることがある（`selectOwnFilm`）
        if a.preset?.id != b.preset?.id || a.preset?.look != b.preset?.look {
            return b.preset.map { L("フィルム「\($0.name)」", "Film “\($0.name)”") } ?? L("フィルムを外す", "Remove film")
        }
        let names = changes(from: a, to: b)
        guard let first = names.first else { return L("調整", "Adjustment") }
        return names.count == 1 ? first : L("\(first)など", "\(first) and more")
    }

    private static func changes(from a: PhotoRecipe, to b: PhotoRecipe) -> [String] {
        var names: [String] = []
        if let strength = b.preset?.strength, strength != a.preset?.strength {
            names.append(L("フィルムの強さ", "Film strength") + " \(Int((strength * 100).rounded()))")
        }
        for item in PhotoEditScreen.Adjustment.allCases where item.value(in: a) != item.value(in: b) {
            names.append(item.spokenLabel + " " + text(item.sliderValue(in: b), oneSided: item.isOneSided))
        }
        if a.curves != b.curves { names.append(PhotoEditScreen.Board.curve.label) }
        for band in PhotoColorBand.allCases where a.mixer[band] != b.mixer[band] {
            names.append(L("色ごと「\(band.label)」", "Color mix “\(band.label)”"))
        }
        if a.grading != b.grading { names.append(PhotoEditScreen.Board.grading.label) }
        if let region = region(from: a.regions, to: b.regions) { names.append(region) }
        if let shape = shape(from: a.geometry, to: b.geometry) { names.append(shape) }
        return names
    }

    private static func text(_ value: Double, oneSided: Bool = false) -> String {
        oneSided ? "\(Int(value.rounded()))" : PhotoEditScreen.valueText(value)
    }

    // MARK: - 範囲

    private static func region(from a: [PhotoRegion], to b: [PhotoRegion]) -> String? {
        guard a != b else { return nil }
        // 最初に違う所
        let index = zip(a, b).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? min(a.count, b.count)
        let label = PhotoEditScreen.regionLabel(index, in: b.count < a.count ? a : b)
        if b.count > a.count { return L("範囲「\(label)」を足す", "Add area “\(label)”") }
        if b.count < a.count { return L("範囲「\(label)」を消す", "Delete area “\(label)”") }
        let was = a[index], now = b[index]
        if was.inverted != now.inverted { return L("範囲「\(label)」の内と外を入れ替え", "Invert area “\(label)”") }
        for item in PhotoEditScreen.regionAdjustments where item.value(in: was.recipe) != item.value(in: now.recipe) {
            let value = text(item.sliderValue(in: now.recipe))
            return L("範囲「\(label)」の\(item.label) \(value)", "Area “\(label)” \(item.label) \(value)")
        }
        if was.feather != now.feather { return L("範囲「\(label)」のぼかしの幅", "Area “\(label)” feather") }
        return L("範囲「\(label)」を動かす", "Move area “\(label)”")
    }

    // MARK: - 形

    private static func shape(from a: PhotoGeometry, to b: PhotoGeometry) -> String? {
        guard a != b else { return nil }
        if b == a.turnedClockwise { return L("右に回す", "Rotate") }
        if b == a.flippedHorizontally { return L("左右反転", "Flip") }
        if b == .identity { return L("切り抜きと回転を元に戻す", "Reset crop and rotation") }
        if a.straighten != b.straighten { return L("傾き", "Straighten") + " " + PhotoEditScreen.degreesText(b.straighten) }
        for kind in PhotoEditScreen.Perspective.allCases where a[keyPath: kind.path] != b[keyPath: kind.path] {
            return kind.label + " " + text(b[keyPath: kind.path] * 100)
        }
        if a.aspect != b.aspect { return L("縦横比", "Aspect") + " " + b.aspect.label }
        return L("切り抜き", "Crop")
    }
}

extension PhotoEditHistory {

    /// 始まりから、やり直せる一番新しい手までのレシピ
    var recipes: [PhotoRecipe] { undoStack + [committed] + redoStack.reversed() }

    /// 今が `recipes` の何番目か
    var position: Int { undoStack.count }

    /// `index` 番目の手まで、取り消すかやり直す。動かしている途中の値は、先に1手にする（`undo` と同じ）
    mutating func go(to index: Int) {
        guard recipes.indices.contains(index) else { return }
        commit()
        while position > index { undo() }
        while position < index, canRedo { redo() }
    }
}
