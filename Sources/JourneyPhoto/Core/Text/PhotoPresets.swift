import Foundation

/// 色の曲線（`CIToneCurve` の5点）。x は 0・0.25・0.5・0.75・1 に固定し、y だけを持つ。
/// 1本の曲線だけを表す。明るさ・赤・緑・青の4本の組は `PhotoCurves`
struct PhotoToneCurve: Equatable {

    static let xs: [Double] = [0, 0.25, 0.5, 0.75, 1]
    static let identity = PhotoToneCurve(ys: xs)

    /// 5つの y（0…1）
    let ys: [Double]

    /// 5つでなければ無変更の曲線にする。幅に収め、**右上がりを保つ**——
    /// 下がる点があると `CIToneCurve` のスプラインが折り返し、階調が反転する
    init(ys: [Double]) {
        guard ys.count == Self.xs.count else {
            self.ys = Self.xs
            return
        }
        var fixed: [Double] = []
        for (i, y) in ys.enumerated() {
            var value = y.isFinite ? min(max(y, 0), 1) : Self.xs[i]
            if let last = fixed.last { value = max(value, last) }
            fixed.append(value)
        }
        self.ys = fixed
    }

    var isIdentity: Bool { ys == Self.xs }

    /// 無変更の曲線との線形補間（`strength` 0 で無変更、1 でこの曲線）
    func scaled(by strength: Double) -> PhotoToneCurve {
        let s = PhotoRecipe.clamp(strength, PhotoRecipe.strengthRange)
        // 強さ 1 は計算を通さずそのまま（足して引く丸めで、残した色が僅かにずれない）
        guard s != 1 else { return self }
        return PhotoToneCurve(ys: zip(Self.xs, ys).map { x, y in x + (y - x) * s })
    }

    /// 点ごとのずれ（y − x）を足す。曲線どうしを重ねるのに使う
    func adding(_ other: PhotoToneCurve) -> PhotoToneCurve {
        PhotoToneCurve(ys: zip(Self.xs, zip(ys, other.ys)).map { x, pair in pair.0 + pair.1 - x })
    }

    /// `adding` と同じ。片方がまっすぐなら、もう片方をそのまま返す（丸めのずれを入れない）
    func stacked(with other: PhotoToneCurve) -> PhotoToneCurve {
        if other.isIdentity { return self }
        return isIdentity ? other : adding(other)
    }
}

/// フィルム風のプリセット1つ。
struct PhotoPreset: Equatable, Identifiable {
    /// 保存する id（レシピに残る）。**名前を変えても id は変えない**
    let id: String
    let nameJa: String
    let nameEn: String
    /// 強さ 1 のときの見た目
    let look: PhotoLook

    var name: String { L(nameJa, nameEn) }
}

/// フィルムの組（「旅の光」「海と空」など）。編集画面の組の札と、その中の見本の並び
struct PhotoFilmGroup: Equatable, Identifiable {
    /// 組の札の目印（`photoEdit.group.<id>`）にも使う
    let id: String
    let nameJa: String
    let nameEn: String
    let presets: [PhotoPreset]

    var name: String { L(nameJa, nameEn) }
}

/// **自作の**プリセット（2026-10-02。2026-12-29 に組に分けた）。
///
/// - 他社のアプリ（VSCO など）の名前・数値は写していない。名前は旅と光にちなむ独自のもの
/// - **LUT ファイルは使わない。** 調整の組み合わせと、5点の曲線、色ごとのずらしだけで表す
///   ——出どころの分からない LUT を抱えるライセンスの心配が無く、強さも線形補間で決まる
/// - 白黒は**彩度 −1**（`CIColorControls` の inputSaturation 0）で作る
/// - 足すときは組の中に1つ書く。**出した id と値は変えない**（下書きとストーリーのフィルターが使っている。
///   最初の8つの描かれ方は `PhotoLookTests` が見張る）
enum PhotoPresets {

    /// 組（画面に出す順）。フィルムが1つも無い組は出さない
    static let groups: [PhotoFilmGroup] = [
        PhotoFilmGroup(id: "travel", nameJa: "旅の光", nameEn: "Travel light", presets: [
            // 温かい夕方: 黄寄り・少し鮮やか・明るい所を抑えて空の色を残す。ゆるい S 字
            PhotoPreset(id: "dusk", nameJa: "夕凪", nameEn: "Evening Calm",
                        look: PhotoLook(contrast: 0.1, saturation: 0.15, temperature: 0.55,
                                        highlights: -0.2,
                                        curve: PhotoToneCurve(ys: [0, 0.23, 0.5, 0.78, 1]))),
        ]),
        PhotoFilmGroup(id: "sea", nameJa: "海と空", nameEn: "Sea & sky", presets: [
            // 冷たい朝: 青寄りで少し明るく、影を起こして空気を軽く
            PhotoPreset(id: "morning", nameJa: "朝の青", nameEn: "Blue Morning",
                        look: PhotoLook(exposure: 0.15, saturation: -0.1, temperature: -0.45,
                                        shadows: 0.2,
                                        curve: PhotoToneCurve(ys: [0.04, 0.27, 0.52, 0.76, 1]))),
            // 澄んだ港: 少し冷たく、締まった影と鮮やかな青
            PhotoPreset(id: "harbor", nameJa: "港町", nameEn: "Harbor",
                        look: PhotoLook(contrast: 0.25, saturation: 0.2, temperature: -0.2,
                                        highlights: -0.3,
                                        curve: PhotoToneCurve(ys: [0, 0.24, 0.5, 0.76, 1]))),
        ]),
        PhotoFilmGroup(id: "city", nameJa: "街と夜", nameEn: "City & night", presets: []),
        PhotoFilmGroup(id: "nature", nameJa: "花と緑", nameEn: "Flowers & green", presets: [
            // 明るい夏: 明るく鮮やか、影を起こす
            PhotoPreset(id: "summer", nameJa: "夏草", nameEn: "Midsummer",
                        look: PhotoLook(exposure: 0.2, saturation: 0.3, temperature: 0.15,
                                        shadows: 0.25)),
        ]),
        PhotoFilmGroup(id: "food", nameJa: "食べもの", nameEn: "Food", presets: []),
        PhotoFilmGroup(id: "film", nameJa: "フィルム風", nameEn: "Film", presets: [
            // やわらかい色あせ: 黒を持ち上げ白を少し下げ、彩度を落とす。少しだけ暖かく
            PhotoPreset(id: "haze", nameJa: "薄霞", nameEn: "Haze",
                        look: PhotoLook(contrast: -0.15, saturation: -0.25, temperature: 0.1,
                                        curve: PhotoToneCurve(ys: [0.08, 0.30, 0.53, 0.76, 0.95]))),
            // 古い絵葉書: 暖かく少し色あせ、黒と白の両端を寝かせる
            PhotoPreset(id: "postcard", nameJa: "旅の葉書", nameEn: "Postcard",
                        look: PhotoLook(contrast: 0.1, saturation: -0.15, temperature: 0.3,
                                        curve: PhotoToneCurve(ys: [0.06, 0.28, 0.52, 0.74, 0.92]))),
        ]),
        PhotoFilmGroup(id: "mono", nameJa: "白黒", nameEn: "Black & white", presets: [
            // 高コントラストの白黒: 強い S 字・影を締める
            PhotoPreset(id: "sumi", nameJa: "墨", nameEn: "Sumi",
                        look: PhotoLook(contrast: 0.5, saturation: -1, shadows: -0.1,
                                        curve: PhotoToneCurve(ys: [0, 0.18, 0.5, 0.83, 1]))),
            // やわらかい白黒: 黒を持ち上げた銀塩の印画紙の風
            PhotoPreset(id: "silver", nameJa: "銀の朝", nameEn: "Silver",
                        look: PhotoLook(contrast: -0.1, saturation: -1,
                                        curve: PhotoToneCurve(ys: [0.07, 0.29, 0.52, 0.76, 0.97]))),
        ]),
    ].filter { !$0.presets.isEmpty }

    /// 全部のフィルム（組の順）
    static let all: [PhotoPreset] = groups.flatMap(\.presets)

    /// 「おすすめ」の組に出す代表（おまかせ、なし、の後ろ）
    static let featuredIds = ["dusk", "morning", "summer", "haze", "sumi"]

    static func preset(id: String) -> PhotoPreset? {
        byId[id]
    }

    private static let byId = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
}
