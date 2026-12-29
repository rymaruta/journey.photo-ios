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
        screen.open(.curve)
        XCTAssertEqual(screen.board, .curve)
        screen.switchMode(to: .simple)
        XCTAssertNil(screen.board)
        screen.open(.curve)
        XCTAssertNil(screen.board)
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

    /// 縦に並べた行は、自分の項目だけを動かす
    func testRowsMoveTheirOwnItem() {
        var screen = PhotoEditScreen()
        screen.drag(.shadows, slider: 40)
        screen.endDrag()
        XCTAssertEqual(screen.current, PhotoRecipe(shadows: 0.4))
        XCTAssertEqual(screen.slider(.shadows), 40)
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

    /// 残したあとにつまみを動かしたり、ほかのフィルムに替えたりしてから押しても、残した色そのものになる
    func testSavedFilmIsNotDoubledAfterMoreEdits() throws {
        let edits: [(inout PhotoEditScreen) -> Void] = [{ $0.drag(.contrast, slider: 10) }, { $0.drag(.exposure, slider: 60) },
                                                        { $0.selectPreset("dusk") }]
        for more in edits {
            var screen = PhotoEditScreen()
            screen.drag(.exposure, slider: 50)
            screen.endDrag()
            var films = OwnPhotoFilms()
            let film = try XCTUnwrap(films.add(screen.currentLook))
            screen.didSave(as: film)
            more(&screen)
            screen.endDrag()
            screen.selectOwnFilm(film)
            XCTAssertEqual(screen.currentLook, film.look)
            // 残した後に足したつまみだけなら、ふつうのフィルムと同じく残す
            screen.drag(.contrast, slider: 10)
            screen.endDrag()
            screen.selectPreset(nil)
            screen.selectOwnFilm(film)
            XCTAssertEqual(screen.current, PhotoRecipe(contrast: 0.1, preset: film.choice))
        }
    }

    /// 残したフィルムを選んでつまみが 0 に戻った後の直しは、同じ項目でも新しい直しとして残す
    func testNewEditsAfterTheFilmAreKept() throws {
        var screen = PhotoEditScreen()
        screen.drag(.exposure, slider: 50)
        screen.endDrag()
        var films = OwnPhotoFilms()
        let film = try XCTUnwrap(films.add(screen.currentLook))
        screen.didSave(as: film)
        screen.selectOwnFilm(film)
        screen.drag(.exposure, slider: 10)
        screen.drag(.dehaze, slider: 20)
        screen.endDrag()
        screen.selectPreset("dusk")
        screen.selectOwnFilm(film)
        XCTAssertEqual(screen.current, PhotoRecipe(exposure: 0.2, preset: film.choice, dehaze: 0.2))
    }

    /// 同じ写真の編集を開き直してから残したフィルムを選んでも、溶かした直しは二重にかからない。後から足した直しは残る
    func testSavedFilmIsNotDoubledAfterReopening() throws {
        var screen = PhotoEditScreen()
        screen.selectPreset("dusk")
        screen.drag(.exposure, slider: 50)
        screen.dragCurve(point: 2, y: 0.6)
        screen.dragMixer(.hue, slider: 30)
        screen.endDrag()
        var films = OwnPhotoFilms()
        let film = try XCTUnwrap(films.add(screen.currentLook))
        screen.didSave(as: film)
        screen.turnClockwise()
        screen.drag(.contrast, slider: 10)
        var reopened = PhotoEditScreen(original: screen.finished)
        reopened.selectOwnFilm(film)
        XCTAssertEqual(reopened.current, PhotoRecipe(contrast: 0.1, preset: film.choice, geometry: PhotoGeometry(quarterTurns: 1)))
        // 溶かしたつまみを動かし直していても、残りだと分かる
        screen.drag(.exposure, slider: 60)
        reopened = PhotoEditScreen(original: screen.finished)
        reopened.selectOwnFilm(film)
        XCTAssertEqual(reopened.current, PhotoRecipe(contrast: 0.1, preset: film.choice, geometry: PhotoGeometry(quarterTurns: 1)))
        // ほかの写真の直しは、残したときとたまたま同じ値でも残す
        for exposure in [0.4, 1.0] {
            var other = PhotoEditScreen(original: PhotoRecipe(exposure: exposure))
            other.selectOwnFilm(film)
            XCTAssertEqual(other.current, PhotoRecipe(exposure: exposure, preset: film.choice))
        }
    }

    /// 露出を50にし、ほかのフィルムの上で残した画面と、残したフィルム
    private func savedAtFifty() throws -> (PhotoEditScreen, OwnPhotoFilm) {
        var screen = PhotoEditScreen()
        screen.selectPreset("dusk")
        screen.drag(.exposure, slider: 50)
        screen.endDrag()
        var films = OwnPhotoFilms()
        let film = try XCTUnwrap(films.add(screen.currentLook))
        screen.didSave(as: film)
        return (screen, film)
    }

    /// 選ぶ前に取り消してから動かし直しても、溶かした直しは二重にかからない
    func testSavedFilmIsNotDoubledAfterUndo() throws {
        var (screen, film) = try savedAtFifty()
        screen.selectOwnFilm(film)
        screen.undo()
        XCTAssertEqual(screen.slider(.exposure), 50)
        screen.drag(.exposure, slider: 60)
        screen.endDrag()
        screen.selectOwnFilm(film)
        XCTAssertEqual(screen.current, PhotoRecipe(preset: film.choice))
        // 残す前の手まで取り消したときも同じ
        (screen, film) = try savedAtFifty()
        screen.drag(.exposure, slider: 70)
        screen.endDrag()
        var films = OwnPhotoFilms()
        let brighter = try XCTUnwrap(films.add(screen.currentLook))
        screen.didSave(as: brighter)
        screen.undo()
        screen.selectOwnFilm(brighter)
        XCTAssertEqual(screen.current, PhotoRecipe(preset: brighter.choice))
    }

    /// フィルムの上に足した直しは、残したときと同じ値でも残す。取り消してやり直しても、もう一度残しても同じ
    func testSameValueOnTopOfTheFilmIsKept() throws {
        var (screen, film) = try savedAtFifty()
        screen.selectOwnFilm(film)
        screen.drag(.exposure, slider: 50)
        screen.endDrag()
        let added = PhotoRecipe(exposure: 1, preset: film.choice)
        for _ in 0..<2 {
            screen.selectPreset("sumi")
            screen.selectOwnFilm(film)
            XCTAssertEqual(screen.current, added)
            for _ in 0..<4 { screen.undo() }
            XCTAssertEqual(screen.selectedPresetId, "dusk")
            screen.didSave(as: film)
            screen.redo()
            screen.redo()
            XCTAssertEqual(screen.current, added)
        }
    }

    /// 残しただけでは、閉じるときに確かめない。変えずに閉じても、溶かしたつまみの控えは写真に残る
    func testSavingAFilmIsNotAnEdit() throws {
        let start = PhotoRecipe(exposure: 1)
        var screen = PhotoEditScreen(original: start)
        screen.drag(.exposure, slider: 60)
        screen.endDrag()
        var films = OwnPhotoFilms()
        let film = try XCTUnwrap(films.add(screen.currentLook))
        screen.didSave(as: film)
        XCTAssertTrue(screen.asksBeforeDiscard)
        screen.drag(.exposure, slider: 50)
        XCTAssertFalse(screen.asksBeforeDiscard)
        XCTAssertEqual(screen.cancelled.withoutSavedDials, start)
        XCTAssertFalse(LookSpread.offers(before: start, after: screen.cancelled))
        var reopened = PhotoEditScreen(original: screen.cancelled)
        reopened.selectOwnFilm(film)
        XCTAssertEqual(reopened.current, PhotoRecipe(preset: film.choice))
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
        func open(_ userId: String) -> OwnFilmStore {
            let store = OwnFilmStore(root: folder)
            store.use(userId: userId)
            return store
        }
        let store = open("u")
        guard case .saved(let film) = store.add(PhotoLook(tint: 0.2)) else { return XCTFail("残せない") }
        XCTAssertTrue(store.rename(film.id, to: "緑の谷"))
        let next = open("u")
        XCTAssertEqual(next.films, [OwnPhotoFilm(id: film.id, name: "緑の谷", look: PhotoLook(tint: 0.2))])
        XCTAssertTrue(next.remove(film.id))
        XCTAssertEqual(open("u").films, [])
        // 壊れたファイルは空から始め、また残せる
        let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
        try Data("{".utf8).write(to: file)
        let broken = open("u")
        XCTAssertEqual(broken.films, [])
        while broken.films.count < OwnPhotoFilms.limit { _ = broken.add(PhotoLook(tint: 0.2)) }
        XCTAssertEqual(broken.add(PhotoLook(tint: 0.2)), .full)
    }

    /// 同じ端末で人が替わっても、ほかの人のフィルムは見えない。退会ではその人の分だけ消える
    @MainActor
    func testFilmsBelongToEachPerson() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = OwnFilmStore(root: folder)
        XCTAssertEqual(store.add(PhotoLook(tint: 0.2)), .failed, "だれの物か分からないうちは残さない")
        store.use(userId: "a")
        guard case .saved(let mine) = store.add(PhotoLook(tint: 0.2)) else { return XCTFail("残せない") }
        store.use(userId: "b")
        XCTAssertEqual(store.films, [], "前の人のフィルムが見える")
        guard case .saved(let theirs) = store.add(PhotoLook(exposure: 0.5)) else { return XCTFail("残せない") }
        store.use(userId: nil)
        XCTAssertEqual(store.films, [])
        store.use(userId: "a")
        XCTAssertEqual(store.films, [mine], "入り直すと戻る")
        AccountLocalData.remove(userId: "a", username: nil,
                                defaults: try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString)),
                                draftDirectory: folder, ownFilmsRoot: folder)
        let after = OwnFilmStore(root: folder)
        after.use(userId: "a")
        XCTAssertEqual(after.films, [], "退会した人のフィルムが残っている")
        after.use(userId: "b")
        XCTAssertEqual(after.films, [theirs], "別の人のフィルムまで消した")
    }

    /// 書けない・読めないときは、残したことにしない（読めないファイルを空で上書きしない）
    @MainActor
    func testStoreReportsFailure() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        func open() -> OwnFilmStore {
            let store = OwnFilmStore(root: folder)
            store.use(userId: "u")
            return store
        }
        // ファイルの場所は、1つ残してみて確かめる
        _ = open().add(PhotoLook(tint: 0.1))
        let blocked = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
        try FileManager.default.removeItem(at: blocked)
        // 同じ名前のフォルダ: 在るのに読めない
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
        let store = open()
        XCTAssertEqual(store.add(PhotoLook(tint: 0.2)), .failed)
        XCTAssertEqual(store.films, [])
        // 読めるようになったら、前から在ったフィルムを消さずに足す
        try FileManager.default.removeItem(at: blocked)
        XCTAssertNotEqual(open().add(PhotoLook(exposure: 0.1)), .failed)
        guard case .saved = store.add(PhotoLook(tint: 0.2)) else { return XCTFail("読めるようになっても残せない") }
        XCTAssertEqual(open().films.map(\.look), [PhotoLook(exposure: 0.1), PhotoLook(tint: 0.2)])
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

    /// 見本は開いている組から先に、同じ見本は1回だけ描く。途中で組を替えたら、そこから先に
    func testOpenShelfIsDrawnFirstAndEachThumbOnce() throws {
        var films = OwnPhotoFilms()
        let film = try XCTUnwrap(films.add(PhotoLook(tint: 0.2)))
        let mono = PhotoFilmShelf.group("mono"), sea = PhotoFilmShelf.group("sea")
        var order: [PhotoFilmItem] = []
        var shelf = mono
        while let item = PhotoFilmShelf.nextToDraw(opening: shelf, own: films.films, done: Set(order.map(\.id))) {
            order.append(item)
            guard order.count <= 100 else { return XCTFail("終わらない") }
            if order.count == 2 { shelf = sea }
        }
        XCTAssertEqual(Array(order.prefix(2)), Array(mono.items(own: []).prefix(2)))
        XCTAssertEqual(Array(order.dropFirst(2).prefix(5)), sea.items(own: []), "替えた組を先に")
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

    /// 残した、いっぱい、書けない、同じ色がある、のどれも言葉で分かる
    func testFilmMessages() {
        let film = OwnPhotoFilm(id: "own-1", name: "夏の海", look: .identity)
        for text in [PhotoEditScreen.saveFilmMessage(.saved(film)), PhotoEditScreen.sameFilmMessage(film.name)] {
            XCTAssertTrue(text.contains("「夏の海」"), text)
        }
        XCTAssertTrue(PhotoEditScreen.saveFilmMessage(.full).contains("\(OwnPhotoFilms.limit)個"))
        XCTAssertNotEqual(PhotoEditScreen.saveFilmMessage(.failed), PhotoEditScreen.saveFilmMessage(.full))
    }

    /// 「かんたん」の4つは名前も印も重ならない
    func testSimpleSlidersAreDistinct() {
        let simple = PhotoEditScreen.Adjustment.simple
        XCTAssertEqual(simple.count, 4)
        XCTAssertEqual(Set(simple.map(\.simpleLabel)).count, 4)
        XCTAssertEqual(Set(simple.map(\.simpleSymbol)).count, 4)
        XCTAssertTrue(simple.contains(PhotoEditScreen().simpleAdjustment), "開いたときに選んである")
    }

    // MARK: - つまみの動かし方（`PhotoEditSliderDrag`）

    /// 速い指には1対1で付き、遅い指には細かく動く。端で止まる
    func testSliderDragFollowsTheFinger() {
        var fast = PhotoEditSliderDrag(value: 10, range: -100...100)
        XCTAssertEqual(fast.value, 10)
        fast.move(dx: 30, speed: 400, width: 200)
        XCTAssertEqual(fast.value, 40, "200pt で幅いっぱい")
        fast.move(dx: 900, speed: 400, width: 200)
        XCTAssertEqual(fast.value, 100)
        fast.move(dx: -10, speed: -400, width: 200)
        XCTAssertEqual(fast.value, 90, "端の先に余分をためない")
        var slow = PhotoEditSliderDrag(value: 0, range: -100...100)
        slow.move(dx: 30, speed: 5, width: 200)
        XCTAssertLessThan(slow.value, 15)
        XCTAssertGreaterThan(slow.value, 5)
        slow.move(dx: 10, speed: 5, width: 0)
        slow.move(dx: .nan, speed: 5, width: 200)
        XCTAssertGreaterThan(slow.value, 5, "幅が測れていない間は動かさない")
    }

    /// 狭い画面（つまみの幅 120pt）でも、ゆっくり動かせば全部の数で止まれる
    func testEveryValueIsReachableSlowly() {
        var drag = PhotoEditSliderDrag(value: -100, range: -100...100)
        var seen: Set<Double> = [drag.value]
        for _ in 0..<2_000 {
            drag.move(dx: 0.5, speed: 15, width: 120)
            seen.insert(drag.value)
        }
        XCTAssertEqual(seen, Set((-100...100).map(Double.init)))
        var tilt = PhotoEditSliderDrag(value: 0, range: PhotoGeometry.straightenRange, step: 0.1)
        tilt.move(dx: 1, speed: 15, width: 120)
        XCTAssertGreaterThan(tilt.value, 0, "傾きは 0.1 度ずつ")
        XCTAssertLessThan(tilt.value, 0.5)
    }

    func testZeroTickAndAccessibilityStep() {
        XCTAssertTrue(PhotoEditSliderDrag.meetsZero(from: -1, to: 0))
        XCTAssertTrue(PhotoEditSliderDrag.meetsZero(from: -3, to: 4), "速く通り過ぎても")
        XCTAssertFalse(PhotoEditSliderDrag.meetsZero(from: 0, to: 1), "0 から離れるとき")
        XCTAssertFalse(PhotoEditSliderDrag.meetsZero(from: 3, to: 4))
        XCTAssertEqual(PhotoEditSliderDrag.accessibilityStep(range: -100...100, step: 1), 5)
        XCTAssertEqual(PhotoEditSliderDrag.accessibilityStep(range: 0...100, step: 1), 3)
        XCTAssertEqual(PhotoEditSliderDrag.accessibilityStep(range: 0...1, step: 1), 1)
    }
}
