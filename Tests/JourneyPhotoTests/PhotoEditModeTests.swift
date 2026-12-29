import XCTest
@testable import JourneyPhoto

/// 「かんたん」と「くわしく」、フィルムの組、「自分のフィルム」（2026-12-29）
final class PhotoEditModeTests: XCTestCase {

    typealias Choice = PhotoRecipe.PresetChoice

    // MARK: - 切り替え

    func testLastModeIsRemembered() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
        let preference = PhotoEditModePreference(defaults: defaults)
        XCTAssertEqual(preference.mode, .simple, "最初は「かんたん」")
        preference.mode = .detailed
        XCTAssertEqual(PhotoEditModePreference(defaults: defaults).mode, .detailed)
        defaults.set("pro", forKey: PhotoEditModePreference.key)
        XCTAssertEqual(preference.mode, .simple, "知らない値")
    }

    func testSwitchingKeepsTheEditAndMapsTabs() {
        var screen = PhotoEditScreen(mode: .simple)
        screen.selectPreset("dusk")
        screen.simpleTab = .light
        screen.drag(.exposure, slider: 30)
        screen.endDrag()
        let history = screen.history
        screen.switchMode(to: .detailed)
        XCTAssertEqual(screen.tab, .adjust, "「明るさと色」→「明るさ」")
        for (tab, simple) in [(PhotoEditScreen.Tab.film, PhotoEditScreen.SimpleTab.film), (.crop, .crop),
                              (.color, .light), (.effects, .light)] {
            screen.tab = tab
            screen.switchMode(to: .simple)
            XCTAssertEqual(screen.simpleTab, simple)
            screen.switchMode(to: .detailed)
            XCTAssertEqual(screen.tab, simple.tab)
        }
        XCTAssertEqual(screen.history, history, "レシピも履歴も変えない")
    }

    /// トーンカーブの板を開いたまま「かんたん」にしても、板の扱いにならない
    func testSimpleHasNoToolBoard() {
        var screen = PhotoEditScreen()
        screen.tab = .adjust
        screen.item = .curve
        XCTAssertTrue(screen.showsToolBoard)
        screen.switchMode(to: .simple)
        XCTAssertFalse(screen.showsToolBoard)
    }

    func testMarkOnDetailedOnlyForWhatSimpleCannotFix() {
        var screen = PhotoEditScreen(mode: .simple)
        screen.selectPreset("dusk")
        for adjustment in PhotoEditScreen.Adjustment.simple { screen.drag(adjustment, slider: 20) }
        screen.flipHorizontally()
        XCTAssertFalse(screen.marksDetailed, "「かんたん」の道具で直した所しか無い")
        screen.drag(.grain, slider: 20)
        XCTAssertTrue(screen.marksDetailed)
        XCTAssertNotEqual(screen.modeAccessibilityLabel(.detailed), PhotoEditMode.detailed.label)
        XCTAssertEqual(screen.modeAccessibilityLabel(.simple), PhotoEditMode.simple.label)
        screen.switchMode(to: .detailed)
        XCTAssertFalse(screen.marksDetailed, "「くわしく」を開いている間は付けない")
        screen.reset(.grain)
        XCTAssertFalse(screen.hasDetailedChanges)
        screen.dragCurve(point: 2, y: 0.6)
        XCTAssertTrue(screen.hasDetailedChanges)
        screen.undo()
        screen.dragMixer(.hue, slider: 10)
        XCTAssertTrue(screen.hasDetailedChanges)
    }

    /// 縦に並べた行は、選んでいる項目と関係なく自分の項目だけを動かす
    func testRowsMoveTheirOwnItem() {
        var screen = PhotoEditScreen()
        screen.adjustment = .contrast
        screen.drag(.shadows, slider: 40)
        screen.endDrag()
        XCTAssertEqual(screen.current, PhotoRecipe(shadows: 0.4))
        XCTAssertEqual(screen.slider(.shadows), 40)
        XCTAssertEqual(screen.adjustment, .contrast)
        screen.reset(.shadows)
        XCTAssertEqual(screen.current, .identity)
        screen.undo()
        XCTAssertEqual(screen.slider(.shadows), 40)
    }

    // MARK: - おまかせ

    func testAutoIsOneStepFrom100() {
        var screen = PhotoEditScreen(original: PhotoRecipe(contrast: 0.1))
        let look = PhotoLook(exposure: 0.3)
        screen.selectAuto(look)
        XCTAssertEqual(screen.current, PhotoRecipe(contrast: 0.1, preset: Choice(id: Choice.autoId, look: look)))
        XCTAssertEqual(screen.strengthSlider, 100)
        screen.dragStrength(40)
        screen.endDrag()
        screen.selectAuto(look)
        XCTAssertEqual(screen.strengthSlider, 40, "同じものを押し直しても変えない")
        // ほかの写真から写した「おまかせ」は、この写真の色に決め直す
        screen.selectAuto(PhotoLook(shadows: 0.2))
        XCTAssertEqual(screen.current.preset, Choice(id: Choice.autoId, look: PhotoLook(shadows: 0.2)))
        screen.undo()
        XCTAssertEqual(screen.strengthSlider, 40)
    }

    // MARK: - 自分のフィルム

    /// 残して、すぐそれを選んでも、写真の見た目は変わらない（同じ直しを二重にかけない）
    func testSavedFilmReproducesTheCurrentColor() throws {
        var screen = PhotoEditScreen()
        XCTAssertFalse(screen.canSaveFilm)
        screen.turnClockwise()
        XCTAssertFalse(screen.canSaveFilm, "回しただけでは残す色が無い")
        screen.selectPreset("dusk")
        screen.drag(.exposure, slider: 35)
        screen.drag(.clarity, slider: 20)
        screen.endDrag()
        XCTAssertTrue(screen.canSaveFilm)
        let before = PhotoRecipePlan.steps(for: screen.current)
        var films = OwnPhotoFilms()
        let film = try XCTUnwrap(films.add(screen.currentLook))
        screen.selectOwnFilm(film)
        XCTAssertEqual(PhotoRecipePlan.steps(for: screen.current), before)
        XCTAssertEqual(screen.current, PhotoRecipe(preset: film.choice, geometry: PhotoGeometry(quarterTurns: 1)))
        screen.undo()
        XCTAssertEqual(screen.selectedPresetId, "dusk", "1手で戻る")
        // 別の色の写真では、つまみの上に重ねる（ふつうのフィルムと同じ）
        var other = PhotoEditScreen(original: PhotoRecipe(contrast: 0.1))
        other.selectOwnFilm(film)
        XCTAssertEqual(other.current, PhotoRecipe(contrast: 0.1, preset: film.choice))
    }

    func testAutomaticNamesRenameAndLimit() throws {
        var films = OwnPhotoFilms()
        let first = try XCTUnwrap(films.add(PhotoLook(exposure: 1)))
        XCTAssertTrue(first.id.hasPrefix(Choice.ownPrefix))
        let second = try XCTUnwrap(films.add(PhotoLook(exposure: 1)))
        XCTAssertEqual(films.films.map(\.name), ["自分の1", "自分の2"])
        films.rename(first.id, to: "  夏の海 \n")
        films.rename(second.id, to: "   ")
        XCTAssertEqual(films.films.map(\.name), ["夏の海", "自分の2"], "空の名前にはしない")
        films.rename(second.id, to: String(repeating: "あ", count: 99))
        XCTAssertEqual(films.films[1].name.count, OwnPhotoFilms.nameLimit)
        XCTAssertEqual(films.add(PhotoLook(exposure: 1))?.name, "自分の1", "空いた番号を使う")
        films.remove(first.id)
        XCTAssertEqual(films.films.count, 2)
        while films.films.count < OwnPhotoFilms.limit { XCTAssertNotNil(films.add(.identity)) }
        XCTAssertNil(films.add(.identity))
    }

    /// 壊れた1つのために、残りを失わない
    func testBrokenFilmIsSkipped() throws {
        let json = #"{"films":[{"id":"own-a","name":"a","look":{"exposure":0.5}},{"id":"own-b","name":"b","look":{"exposure":"x"}},"#
            + #"{"id":"dusk","name":"c","look":{}},7,{"id":"own-a","name":"d","look":{}},{"id":"own-e","name":"e","look":{}}]}"#
        let films = try JSONDecoder().decode(OwnPhotoFilms.self, from: Data(json.utf8))
        XCTAssertEqual(films.films.map(\.id), ["own-a", "own-e"])
        XCTAssertEqual(films.films[0].look, PhotoLook(exposure: 0.5))
    }

    @MainActor
    func testStoreKeepsFilmsOnTheDevice() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("own.json")
        let store = OwnFilmStore(url: url)
        guard case .saved(let film) = store.add(PhotoLook(tint: 0.2)) else { return XCTFail("残せない") }
        XCTAssertTrue(store.rename(film.id, to: "緑の谷"))
        let next = OwnFilmStore(url: url)
        XCTAssertEqual(next.films, [OwnPhotoFilm(id: film.id, name: "緑の谷", look: PhotoLook(tint: 0.2))])
        XCTAssertTrue(next.remove(film.id))
        XCTAssertEqual(OwnFilmStore(url: url).films, [])
        // 壊れたファイルは空から始め、また残せる
        try Data("{".utf8).write(to: url)
        let broken = OwnFilmStore(url: url)
        XCTAssertEqual(broken.films, [])
        while broken.films.count < OwnPhotoFilms.limit { _ = broken.add(PhotoLook(tint: 0.2)) }
        XCTAssertEqual(broken.add(PhotoLook(tint: 0.2)), .full)
        // 退会で消す
        AccountLocalData.remove(userId: "u", username: nil,
                                defaults: try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString)),
                                draftDirectory: folder, ownFilmsURL: url)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    /// 書けない・読めないときは、残したことにしない（読めないファイルを空で上書きしない）
    @MainActor
    func testStoreReportsFailure() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let blocked = folder.appendingPathComponent("own.json")
        // 同じ名前のフォルダ: 在るのに読めない
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
        let store = OwnFilmStore(url: blocked)
        XCTAssertEqual(store.add(PhotoLook(tint: 0.2)), .failed)
        XCTAssertEqual(store.films, [])
        // 読めるようになったら、前から在ったフィルムを消さずに足す
        try FileManager.default.removeItem(at: blocked)
        XCTAssertNotEqual(OwnFilmStore(url: blocked).add(PhotoLook(exposure: 0.1)), .failed)
        guard case .saved = store.add(PhotoLook(tint: 0.2)) else { return XCTFail("読めるようになっても残せない") }
        XCTAssertEqual(OwnFilmStore(url: blocked).films.map(\.look), [PhotoLook(exposure: 0.1), PhotoLook(tint: 0.2)])
    }

    // MARK: - 組の札と見本の並び

    func testShelves() throws {
        var films = OwnPhotoFilms()
        let film = try XCTUnwrap(films.add(PhotoLook(tint: 0.2)))
        XCTAssertFalse(PhotoFilmShelf.all(hasOwn: false).contains(.own))
        XCTAssertEqual(PhotoFilmShelf.all(hasOwn: true).last, .own)
        XCTAssertEqual(Array(PhotoFilmShelf.recommended.items(own: []).prefix(2)), [.auto, .noFilm])
        for preset in PhotoPresets.all {
            let shelf = PhotoFilmShelf.shelf(for: preset.id, own: films.films)
            XCTAssertTrue(shelf.items(own: films.films).contains(.preset(preset)), preset.id)
            XCTAssertFalse(shelf.name.isEmpty)
        }
        XCTAssertEqual(PhotoFilmShelf.shelf(for: film.id, own: films.films), .own)
        XCTAssertEqual(PhotoFilmShelf.shelf(for: film.id, own: []), .recommended, "消したフィルム")
        XCTAssertEqual(PhotoFilmShelf.shelf(for: Choice.autoId, own: []), .recommended)
        XCTAssertEqual(PhotoFilmShelf.shelf(for: nil, own: []), .recommended)
    }

    func testOpenShelfIsDrawnFirstAndEachThumbOnce() throws {
        var films = OwnPhotoFilms()
        let film = try XCTUnwrap(films.add(PhotoLook(tint: 0.2)))
        let mono = PhotoFilmShelf.group("mono")
        let order = PhotoFilmShelf.drawingOrder(opening: mono, own: films.films)
        XCTAssertEqual(Array(order.prefix(mono.items(own: []).count)), mono.items(own: []))
        XCTAssertEqual(Set(order.map(\.id)).count, order.count)
        XCTAssertEqual(order.count, PhotoPresets.all.count + 3, "おまかせ、なし、自分の1つ")
        XCTAssertTrue(order.contains(.own(film)))
    }

    func testThumbRecipesAndSelection() throws {
        XCTAssertNil(PhotoFilmItem.auto.thumbRecipe(auto: nil), "決まるまで描かない")
        let auto = try XCTUnwrap(PhotoFilmItem.auto.thumbRecipe(auto: PhotoLook(tint: 0.1)))
        XCTAssertTrue(PhotoFilmItem.auto.isSelected(in: auto))
        XCTAssertFalse(PhotoFilmItem.noFilm.isSelected(in: auto))
        XCTAssertTrue(PhotoFilmItem.noFilm.isSelected(in: .identity))
        XCTAssertEqual(PhotoFilmItem.noFilm.thumbRecipe(auto: nil), .identity)
        XCTAssertEqual(PhotoFilmItem.noFilm.identifier, "photoEdit.film.none")
    }
}
