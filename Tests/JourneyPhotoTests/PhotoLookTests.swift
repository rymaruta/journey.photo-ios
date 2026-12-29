import XCTest
@testable import JourneyPhoto

/// フィルムの見た目（`PhotoLook`）と、それを持つ選び（`PhotoRecipe.PresetChoice.look`・2026-12-29）。純関数だけ
final class PhotoLookTests: XCTestCase {

    typealias Choice = PhotoRecipe.PresetChoice

    private func roundTrip(_ recipe: PhotoRecipe) throws -> PhotoRecipe {
        try JSONDecoder().decode(PhotoRecipe.self, from: JSONEncoder().encode(recipe))
    }

    private func decode(_ json: String) throws -> PhotoRecipe {
        try JSONDecoder().decode(PhotoRecipe.self, from: Data(json.utf8))
    }

    /// 全項目を変えた見た目
    private func everything() -> PhotoLook {
        var curves = PhotoCurves.identity
        curves.master = PhotoToneCurve(ys: [0.03, 0.24, 0.5, 0.77, 0.99])
        curves.red = PhotoToneCurve(ys: [0.04, 0.27, 0.5, 0.74, 0.97])
        curves.blue = PhotoToneCurve(ys: [0, 0.3, 0.55, 0.8, 1])
        var mixer = PhotoColorMixer.identity
        mixer[.orange] = PhotoColorShift(hue: 0.2, saturation: -0.4, luminance: 0.3)
        mixer[.blue] = PhotoColorShift(hue: -0.6, saturation: 0.2)
        return PhotoLook(exposure: 0.3, contrast: 0.2, saturation: -0.1, temperature: 0.4, highlights: -0.3,
                         shadows: 0.25, curve: PhotoToneCurve(ys: [0.05, 0.27, 0.5, 0.77, 0.96]), tint: 0.15,
                         vibrance: 0.3, whites: 0.2, blacks: -0.3, clarity: 0.35, dehaze: 0.25, vignette: -0.4,
                         grain: 0.3, sharpness: 0.5, noiseReduction: 0.2, curves: curves, mixer: mixer)
    }

    // MARK: - 最初の8つは、描かれ方を変えない

    /// 🔴 見た目の型を広げる前（2026-12-28 の 5622444b5）のコードで書き出した、フィルターの並びと値。
    /// 出した写真と下書き、ストーリーのフィルターが使っているので、**1つも変えない**（ここを書き換えて緑にしない）。
    /// 3つ目の束（stack）は、強さ 0.8 につまみを重ねたもの
    private static let golden = """
    haze|1|TT(Neutral=6673.51129,0) CC(C=0.9625 Sat=0.75) CV(P0=0,0.08 P1=0.25,0.3 P2=0.5,0.53 P3=0.75,0.76 P4=1,0.95)
    morning|1|TT(Neutral=5819.15846,0) EX(EV=0.15) HS(H=1 S=0.12) CC(C=1 Sat=0.9) CV(P0=0,0.04 P1=0.25,0.27 P2=0.5,0.52 P3=0.75,0.76 P4=1,1)
    dusk|1|TT(Neutral=7584.59743,0) HS(H=0.86 S=0) CC(C=1.025 Sat=1.075) CV(P0=0,0 P1=0.25,0.23 P2=0.5,0.5 P3=0.75,0.78 P4=1,1)
    harbor|1|TT(Neutral=6178.70722,0) HS(H=0.79 S=0) CC(C=1.0625 Sat=1.1) CV(P0=0,0 P1=0.25,0.24 P2=0.5,0.5 P3=0.75,0.76 P4=1,1)
    summer|1|TT(Neutral=6763.78772,0) EX(EV=0.2) HS(H=1 S=0.15) CC(C=1 Sat=1.15)
    postcard|1|TT(Neutral=7049.89154,0) CC(C=1.025 Sat=0.85) CV(P0=0,0.06 P1=0.25,0.28 P2=0.5,0.52 P3=0.75,0.74 P4=1,0.92)
    sumi|1|HS(H=1 S=-0.06) CC(C=1.125 Sat=0) CV(P0=0,0 P1=0.25,0.18 P2=0.5,0.5 P3=0.75,0.83 P4=1,1)
    silver|1|CC(C=0.975 Sat=0) CV(P0=0,0.07 P1=0.25,0.29 P2=0.5,0.52 P3=0.75,0.76 P4=1,0.97)
    haze|0.8|TT(Neutral=6638.0719,0) CC(C=0.97 Sat=0.8) CV(P0=0,0.064 P1=0.25,0.29 P2=0.5,0.524 P3=0.75,0.758 P4=1,0.96)
    morning|0.8|TT(Neutral=5943.67228,0) EX(EV=0.12) HS(H=1 S=0.096) CC(C=1 Sat=0.92) CV(P0=0,0.032 P1=0.25,0.266 P2=0.5,0.516 P3=0.75,0.758 P4=1,1)
    dusk|0.8|TT(Neutral=7339.65673,0) HS(H=0.888 S=0) CC(C=1.02 Sat=1.06) CV(P0=0,0 P1=0.25,0.234 P2=0.5,0.5 P3=0.75,0.774 P4=1,1)
    harbor|0.8|TT(Neutral=6240.39939,0) HS(H=0.832 S=0) CC(C=1.05 Sat=1.08) CV(P0=0,0 P1=0.25,0.242 P2=0.5,0.5 P3=0.75,0.758 P4=1,1)
    summer|0.8|TT(Neutral=6709.33113,0) EX(EV=0.16) HS(H=1 S=0.12) CC(C=1 Sat=1.12)
    postcard|0.8|TT(Neutral=6932.59386,0) CC(C=1.02 Sat=0.88) CV(P0=0,0.048 P1=0.25,0.274 P2=0.5,0.516 P3=0.75,0.742 P4=1,0.936)
    sumi|0.8|HS(H=1 S=-0.048) CC(C=1.1 Sat=0.2) CV(P0=0,0 P1=0.25,0.194 P2=0.5,0.5 P3=0.75,0.814 P4=1,1)
    silver|0.8|CC(C=0.98 Sat=0.2) CV(P0=0,0.056 P1=0.25,0.282 P2=0.5,0.516 P3=0.75,0.758 P4=1,0.976)
    haze|stack|TT(Neutral=7010.35375,5) EX(EV=0.3) HS(H=1 S=-0.06) CC(C=0.935 Sat=0.95) VB(Amount=0.3) CV(P0=0,0.084 P1=0.25,0.237 P2=0.5,0.559 P3=0.75,0.844 P4=1,0.94)
    morning|stack|TT(Neutral=6240.39939,5) EX(EV=0.42) HS(H=1 S=0.036) CC(C=0.965 Sat=1.035) VB(Amount=0.3) CV(P0=0,0.052 P1=0.25,0.213 P2=0.5,0.551 P3=0.75,0.844 P4=1,0.98)
    dusk|stack|TT(Neutral=7797.5048,5) EX(EV=0.3) HS(H=1 S=-0.06) CC(C=0.985 Sat=1.135) VB(Amount=0.3) CV(P0=0,0.02 P1=0.25,0.181 P2=0.5,0.5318 P3=0.75,0.8504 P4=1,0.98)
    harbor|stack|TT(Neutral=6568.31043,5) EX(EV=0.3) HS(H=1 S=-0.06) CC(C=1.015 Sat=1.155) VB(Amount=0.3) CV(P0=0,0.02 P1=0.25,0.189 P2=0.5,0.5302 P3=0.75,0.8296 P4=1,0.98)
    summer|stack|TT(Neutral=7089.87784,5) EX(EV=0.46) HS(H=1 S=0.06) CC(C=0.965 Sat=1.195) VB(Amount=0.3) CV(P0=0,0.02 P1=0.25,0.197 P2=0.5,0.535 P3=0.75,0.836 P4=1,0.98)
    postcard|stack|TT(Neutral=7339.65673,5) EX(EV=0.3) HS(H=1 S=-0.06) CC(C=0.985 Sat=1.015) VB(Amount=0.3) CV(P0=0,0.068 P1=0.25,0.221 P2=0.5,0.551 P3=0.75,0.828 P4=1,0.916)
    sumi|stack|TT(Neutral=6856.54008,5) EX(EV=0.3) HS(H=1 S=-0.108) CC(C=1.065 Sat=0.35) VB(Amount=0.3) CV(P0=0,0.02 P1=0.25,0.141 P2=0.5,0.535 P3=0.75,0.9 P4=1,0.98)
    silver|stack|TT(Neutral=6856.54008,5) EX(EV=0.3) HS(H=1 S=-0.06) CC(C=0.945 Sat=0.35) VB(Amount=0.3) CV(P0=0,0.076 P1=0.25,0.229 P2=0.5,0.551 P3=0.75,0.844 P4=1,0.956)
    """

    func testFirstEightFilmsAreDrawnExactlyAsBefore() {
        var master = PhotoCurves.identity
        master.master = PhotoToneCurve(ys: [0.02, 0.22, 0.53, 0.8, 0.98])
        let ids = ["haze", "morning", "dusk", "harbor", "summer", "postcard", "sumi", "silver"]
        var lines: [String] = []
        for strength in [1, 0.8] {
            lines += ids.map { "\($0)|\(strength == 1 ? "1" : "0.8")|" + Self.text(PhotoRecipe(preset: .init(id: $0, strength: strength))) }
        }
        lines += ids.map {
            "\($0)|stack|" + Self.text(PhotoRecipe(exposure: 0.3, contrast: -0.2, saturation: 0.1, temperature: 0.2,
                                                   highlights: 0.4, shadows: -0.1, preset: .init(id: $0, strength: 0.8),
                                                   whites: 0.2, blacks: -0.3, tint: 0.1, vibrance: 0.3, dehaze: 0.2,
                                                   curves: master))
        }
        for (now, before) in zip(lines, Self.golden.components(separatedBy: "\n")) { XCTAssertEqual(now, before) }
        XCTAssertEqual(lines.count, 24)
    }

    /// 並びを短い字にする（いつも同じ値の引数は省く）
    private static func text(_ recipe: PhotoRecipe) -> String {
        let short = ["CITemperatureAndTint": "TT", "CIExposureAdjust": "EX", "CIHighlightShadowAdjust": "HS",
                     "CIColorControls": "CC", "CIToneCurve": "CV", "CIVibrance": "VB"]
        func number(_ value: Double) -> String { String(format: "%.9g", value == 0 ? 0 : value) }
        return PhotoRecipePlan.steps(for: recipe).map { step in
            let parameters = step.parameters.sorted { $0.key < $1.key }.compactMap { key, value -> String? in
                guard !["inputTargetNeutral", "inputBrightness", "inputExtrapolate"].contains(key) else { return nil }
                let name = String(key.dropFirst("input".count)).replacingOccurrences(of: "Point", with: "P")
                    .replacingOccurrences(of: "HighlightAmount", with: "H").replacingOccurrences(of: "ShadowAmount", with: "S")
                    .replacingOccurrences(of: "Contrast", with: "C").replacingOccurrences(of: "Saturation", with: "Sat")
                switch value {
                case .number(let n): return "\(name)=\(number(n))"
                case .vector(let v): return "\(name)=" + v.map(number).joined(separator: ",")
                default: return "\(name)=?"
                }
            }
            return "\(short[step.filter] ?? step.filter)(" + parameters.joined(separator: " ") + ")"
        }.joined(separator: " ")
    }

    // MARK: - 組

    func testEveryFilmIsInOneGroup() {
        XCTAssertFalse(PhotoPresets.groups.contains { $0.presets.isEmpty }, "空の組の札を出さない")
        XCTAssertEqual(Set(PhotoPresets.groups.map(\.id)).count, PhotoPresets.groups.count)
        XCTAssertEqual(Set(PhotoPresets.all.map(\.id)).count, PhotoPresets.all.count, "2つの組に入っているフィルムがある")
        for group in PhotoPresets.groups {
            XCTAssertFalse(group.nameJa.isEmpty || group.nameEn.isEmpty)
            XCTAssertFalse(group.nameJa.contains("・"))
        }
        for id in PhotoPresets.featuredIds { XCTAssertNotNil(PhotoPresets.preset(id: id), id) }
        XCTAssertFalse(PhotoPresets.all.contains {
            $0.id == Choice.autoId || $0.id.hasPrefix(Choice.ownPrefix) || $0.id.isEmpty
        }, "おまかせや自分のフィルムとぶつかる id")
    }

    /// どのフィルムも、書いた値がそのまま使われる（幅の外の値は端に寄せられ、曲線の下がる所や数の足りない曲線は直されて、
    /// 書いた値と違う色になる）。名前は組の札と見本に並ぶので、重ならず、短い
    func testFilmValuesAreUsedAsWritten() {
        XCTAssertEqual(PhotoPresets.all.count, 33)
        for preset in PhotoPresets.all {
            let look = preset.look
            XCTAssertEqual(look.sanitized, look, "\(preset.id) の値が幅の外")
            for curve in [look.curve] + PhotoCurves.Channel.allCases.map({ look.curves[$0] }) {
                XCTAssertTrue(zip(curve.ys, curve.ys.dropFirst()).allSatisfy(<), "\(preset.id) の曲線が右上がりでない")
            }
            XCTAssertFalse(preset.nameJa.contains("・") || preset.nameJa.count > 5, preset.nameJa)
        }
        XCTAssertEqual(Set(PhotoPresets.all.map(\.nameJa)).count, PhotoPresets.all.count)
        XCTAssertEqual(Set(PhotoPresets.all.map(\.nameEn)).count, PhotoPresets.all.count)
        XCTAssertEqual(Set(PhotoPresets.featuredIds).count, PhotoPresets.featuredIds.count)
    }

    /// 白黒を選んだら、はじめから色が残らない（強さ 80 だと花や紅葉の色が見える）。ほかの組は 80 から
    func testMonochromeStartsWithoutColor() {
        for group in PhotoPresets.groups {
            for preset in group.presets {
                var screen = PhotoEditScreen()
                screen.selectPreset(preset.id)
                XCTAssertEqual(screen.strengthSlider, group.id == "mono" ? 100 : 80, preset.id)
                if group.id == "mono" { XCTAssertEqual(PhotoRecipePlan.resolve(screen.current).saturation, -1, preset.id) }
            }
        }
    }

    // MARK: - 見た目の計算

    func testScalingThinsEveryItem() {
        let look = everything()
        XCTAssertEqual(look.scaled(by: 1), look)
        XCTAssertTrue(look.scaled(by: 0).isIdentity)
        let half = look.scaled(by: 0.5)
        XCTAssertEqual(half.exposure, 0.15, accuracy: 1e-9)
        XCTAssertEqual(half.grain, 0.15, accuracy: 1e-9)
        XCTAssertEqual(half.vignette, -0.2, accuracy: 1e-9)
        XCTAssertEqual(half.curve.ys[0], 0.025, accuracy: 1e-9)
        XCTAssertEqual(half.curves.red.ys[1], 0.26, accuracy: 1e-9)
        XCTAssertEqual(half.mixer[.orange].saturation, -0.2, accuracy: 1e-9)
    }

    func testAddingClampsAndStacksColors() {
        var mixer = PhotoColorMixer.identity
        mixer[.blue] = PhotoColorShift(hue: -0.7)
        mixer[.red] = PhotoColorShift(luminance: 0.1)
        let sum = everything().adding(PhotoLook(exposure: 1.9, grain: 0.9, mixer: mixer))
        XCTAssertEqual(sum.exposure, 2)
        XCTAssertEqual(sum.grain, 1)
        XCTAssertEqual(sum.mixer[.blue].hue, -1, "幅に収める")
        XCTAssertEqual(sum.mixer[.blue].saturation, 0.2, accuracy: 1e-9)
        XCTAssertEqual(sum.mixer[.red].luminance, 0.1, accuracy: 1e-9)
    }

    /// フィルムが広げた項目を持てば、その段が並びに入る
    func testLookItemsReachTheFilters() {
        let filters = PhotoRecipePlan.steps(for: PhotoRecipe(preset: .init(id: "own-x", look: everything()))).map(\.filter)
        for name in ["CITemperatureAndTint", "CIVibrance", "CIToneCurve", "CIColorCubeWithColorSpace", "CIUnsharpMask",
                     "CISharpenLuminance", "CINoiseReduction", "CIVignetteEffect", PhotoRecipePlan.grainFilter] {
            XCTAssertTrue(filters.contains(name), name)
        }
    }

    /// 🔴 フィルム（強さ込み）とつまみを1つに溶かしても、フィルターの並びと値が**同じ**
    func testBakedLookDrawsTheSamePicture() {
        var curves = PhotoCurves.identity
        curves.master = PhotoToneCurve(ys: [0, 0.35, 0.6, 0.85, 1])
        curves.red = PhotoToneCurve(ys: [0, 0.2, 0.5, 0.8, 1])
        var mixer = PhotoColorMixer.identity
        mixer[.orange] = PhotoColorShift(saturation: 0.3)
        for film in [Choice(id: "haze", strength: 0.8), Choice(id: "sumi", strength: 0.35),
                     Choice(id: Choice.autoId, strength: 0.7, look: everything())] {
            let recipe = PhotoRecipe(exposure: 0.4, contrast: -0.3, temperature: 0.8, highlights: 0.6, preset: film,
                                     whites: -0.4, blacks: 0.5, vibrance: 0.2, dehaze: 0.6, grain: 0.1,
                                     curves: curves, mixer: mixer)
            let baked = PhotoRecipe(preset: Choice(id: "own-x", look: PhotoRecipePlan.resolve(recipe)))
            XCTAssertEqual(PhotoRecipePlan.steps(for: baked), PhotoRecipePlan.steps(for: recipe), film.id)
        }
    }

    // MARK: - 見た目を持つ選び

    func testChoiceWithLookSurvivesSaving() throws {
        let recipe = PhotoRecipe(exposure: 0.2, preset: Choice(id: "own-1", strength: 0.6, look: everything()))
        XCTAssertEqual(recipe.sanitized, recipe, "台帳に無い id でも、見た目があれば残す")
        XCTAssertEqual(try roundTrip(recipe), recipe)
        let look = try JSONDecoder().decode(PhotoLook.self, from: JSONEncoder().encode(everything()))
        XCTAssertEqual(look, everything())
    }

    func testUnknownIdWithoutLookIsStillDropped() throws {
        XCTAssertNil(PhotoRecipe(preset: Choice(id: Choice.autoId)).sanitized.preset)
        XCTAssertNil(PhotoRecipe(preset: Choice(id: "own-gone")).sanitized.preset)
        XCTAssertNil(PhotoRecipe(preset: Choice(id: "", look: everything())).sanitized.preset)
    }

    /// 壊れた見た目は、落とさずにフィルムごと外す。つまみの値は残す
    func testBrokenLookIsDroppedWithoutLosingTheRest() throws {
        for look in [#""x""#, #"{"exposure":"bright"}"#, #"{"curve":[0,1]}"#, #"{"curves":{"red":[1]}}"#,
                     #"{"mixer":{"red":[0.1]}}"#, #"{"mixer":7}"#, "[]"] {
            let recipe = try decode(#"{"v":1,"exposure":0.5,"preset":{"id":"own-1","strength":0.5,"look":\#(look)}}"#)
            XCTAssertEqual(recipe, PhotoRecipe(exposure: 0.5), look)
        }
        let film = try decode(#"{"v":1,"preset":{"id":"dusk","strength":0.5,"look":7}}"#)
        XCTAssertEqual(film.preset, Choice(id: "dusk", strength: 0.5), "台帳のフィルムは台帳の色で描く")
        let newer = try decode(#"{"v":1,"preset":{"id":"own-1","look":{"exposure":9,"bloom":1}}}"#)
        XCTAssertEqual(newer.preset?.look, PhotoLook(exposure: 2), "知らない鍵は読み飛ばし、幅に収める")
    }

    /// 直す所が無かった「おまかせ」は無編集（書き出さない）
    func testLookThatChangesNothingIsNoEdit() {
        XCTAssertTrue(PhotoRecipe(preset: Choice(id: Choice.autoId, look: .identity)).isIdentity)
        XCTAssertFalse(PhotoRecipe(preset: Choice(id: Choice.autoId, look: PhotoLook(tint: 0.1))).isIdentity)
        XCTAssertFalse(UploadEditRules.needsExport(PhotoRecipe(preset: Choice(id: Choice.autoId, look: .identity))))
        XCTAssertTrue(UploadEditRules.needsExport(PhotoRecipe(preset: Choice(id: "own-1", look: everything()))))
    }

    func testBadgeNamesAutoAndOwnFilms() {
        XCTAssertEqual(PhotoEditBadge.text(for: PhotoRecipe(preset: Choice(id: Choice.autoId, look: everything()))), "おまかせ")
        XCTAssertEqual(PhotoEditBadge.text(for: PhotoRecipe(preset: Choice(id: "own-1", look: everything()))), "自分のフィルム")
        XCTAssertEqual(PhotoEditBadge.text(for: PhotoRecipe(exposure: 0.2, preset: Choice(id: Choice.autoId, look: .identity))),
                       "調整", "効いていないおまかせの名前は出さない")
    }

    // MARK: - ほかの写真にも同じ色

    func testSpreadCarriesTheLook() {
        let auto = PhotoRecipe(preset: Choice(id: Choice.autoId, look: everything()))
        var turned = PhotoRecipe()
        turned.geometry.quarterTurns = 1
        let applied = LookSpread.applied(auto, to: turned)
        XCTAssertEqual(applied.preset, auto.preset)
        XCTAssertEqual(applied.geometry, turned.geometry)
        XCTAssertTrue(LookSpread.offers(before: .identity, after: auto))
        XCTAssertFalse(LookSpread.offers(before: .identity, after: PhotoRecipe(preset: Choice(id: Choice.autoId, look: .identity))),
                       "色が変わっていないのに勧める")
        // 同じ「おまかせ」でも、色が違えば別の色
        let other = PhotoRecipe(preset: Choice(id: Choice.autoId, look: PhotoLook(exposure: 0.2)))
        XCTAssertTrue(LookSpread.offers(before: other, after: auto))
        XCTAssertFalse(LookSpread.takes(applied, look: auto, previous: other), "もう同じ色")
        XCTAssertTrue(LookSpread.takes(other, look: auto, previous: other))
        XCTAssertFalse(LookSpread.takes(other, look: auto, previous: .identity), "その写真で選んだおまかせは変えない")
        XCTAssertFalse(UploadEditRules.reusesStaged(stagedWith: other, current: auto))
    }

    // MARK: - 色の表

    /// 新しい表を作っても、直前まで使っていた表は残る（見本を描いている間に、編集中の表を作り直さない）
    func testLookupTableIsKeptForSeveralFilms() {
        func curves(_ y: Double) -> PhotoCurves { PhotoCurves(red: PhotoToneCurve(ys: [0, y, 0.5, 0.75, 1])) }
        let first = PhotoColorLUT.cubeData(curves: curves(0.3), mixer: .identity, dimension: 5)
        for y in [0.31, 0.32, 0.33] { _ = PhotoColorLUT.cubeData(curves: curves(y), mixer: .identity, dimension: 5) }
        let again = PhotoColorLUT.cubeData(curves: curves(0.3), mixer: .identity, dimension: 5)
        // 中身は作り直しても同じなので、同じ入れ物かで見る（`first` を持っている間は、作り直した物は別の場所に出る）
        func address(_ data: Data) -> UnsafeRawPointer? { data.withUnsafeBytes { $0.baseAddress } }
        XCTAssertEqual(address(again), address(first), "作り直している")
        XCTAssertNotEqual(PhotoColorLUT.cubeData(curves: curves(0.31), mixer: .identity, dimension: 5), first)
    }

    /// 帯の境目で色が跳ばない（赤 → 赤紫をまたぐ所も）
    func testMixerIsSmoothAroundTheHueCircle() {
        var mixer = PhotoColorMixer.identity
        for (i, band) in PhotoColorBand.allCases.enumerated() {
            mixer[band] = PhotoColorShift(luminance: i.isMultiple(of: 2) ? 0.8 : -0.8)
        }
        var last = PhotoColorLUT.mix(PhotoColorLUT.rgbFromHSV(359.5, 0.8, 0.6), mixer)
        for hue in stride(from: 0.0, to: 360, by: 0.5) {
            let next = PhotoColorLUT.mix(PhotoColorLUT.rgbFromHSV(hue, 0.8, 0.6), mixer)
            XCTAssertEqual(max(next.0, next.1, next.2), max(last.0, last.1, last.2), accuracy: 0.03, "\(hue)")
            last = next
        }
    }
}
