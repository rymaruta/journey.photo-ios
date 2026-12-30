import XCTest
@testable import JourneyPhoto

/// 写真から撮影地の候補を出す（2026-12-26 owner 承認）。固定したいのは:
///  1. 違う候補を出すくらいなら出さない（道しるべ、案内板、離れた場所、個人の名前）
///  2. 打った字でしぼる。合わなければ札は下がる
///  3. 裏で1枚ずつ探し、見つけた札は動かさない
@MainActor
final class PlaceCandidatesTests: XCTestCase {

    // MARK: - 見本

    private func spot(_ slug: String, _ name: String, _ prefecture: String, lat: Double, lng: Double, city: String = "",
                      reading: String? = nil) throws -> OfficialSpot {
        var row: [String: Any] = ["spotId": "sp_\(slug)", "slug": slug, "name": name, "stage": "published",
                                  "region": ["prefecture": prefecture, "city": city], "coords": ["lat": lat, "lng": lng]]
        if let reading { row["reading"] = reading }
        return try JSONDecoder.api.decode(OfficialSpot.self, from: JSONSerialization.data(withJSONObject: row))
    }

    private func index() throws -> [OfficialSpot] {
        [try spot("tsunoshima", "角島大橋", "山口県", lat: 34.35, lng: 130.89, city: "下関市", reading: "つのしまおおはし"),
         try spot("motonosumi", "元乃隅神社", "山口県", lat: 34.42, lng: 131.06, city: "長門市"),
         try spot("irabu", "伊良部大橋", "沖縄県", lat: 24.8, lng: 125.22, city: "宮古島市"),
         try spot("kouri", "古宇利大橋", "沖縄県", lat: 26.69, lng: 128.02, city: "名護市"),
         try spot("kiyomizu", "清水寺", "京都府", lat: 34.99, lng: 135.79),
         try spot("inari", "伏見稲荷大社", "京都府", lat: 34.97, lng: 135.77)]
    }

    private func catalog() throws -> ScreenshotPlaceCatalog { ScreenshotPlaceCatalog(index: try index(), aliases: [:], offices: []) }

    private func fromText(_ text: String, anchor: Photo.Coords? = nil) throws -> [String] {
        PlaceCandidates.fromText(ScreenshotPlaces.lines(from: text), in: try catalog(), anchor: anchor).map(\.name)
    }

    private func candidates(_ slugs: String..., source: PlaceCandidate.Source = .text) throws -> [PlaceCandidate] {
        let all = try index()
        return slugs.compactMap { slug in all.first { $0.slug == slug } }
            .map { PlaceCandidate(place: .spot($0), source: source) }
    }

    private func photo(_ byte: UInt8 = 1, coords: Photo.Coords? = nil, takenAt: Date? = nil,
                       exact: Bool = false, camera: String? = nil) -> PendingPhoto {
        var prepared = ImagePreparer.Prepared(data: Data(repeating: byte, count: 16), fileName: "p\(byte).jpg",
                                              contentType: "image/jpeg", exif: camera.map { ExifFields(camera: $0) }, coords: coords, takenOn: nil)
        prepared.placeHint = PhotoPlaceHint(exactCoords: coords, takenAt: takenAt, takenAtIsExact: exact)
        return PendingPhoto(prepared: prepared)
    }

    // MARK: - 1. 字から

    func testTextTakesOnlyKnownPlaces() throws {
        XCTAssertEqual(try fromText("ようこそ\n角島大橋"), ["角島大橋"])
        XCTAssertEqual(try fromText("山田 太郎\n喫茶 もりた\nPUSH"), [], "表札や店の名前から作らない")
        XCTAssertEqual(try fromText("清水寺"), [], "同じ名前の所が多い短い名前は、手がかりが無ければ出さない")
        XCTAssertEqual(try fromText("京都市東山区\n清水寺"), ["清水寺"])
    }

    func testSignpostsPointElsewhere() throws {
        XCTAssertEqual(try fromText("角島大橋 5km"), [], "5km 先の案内を、ここだと言わない")
        XCTAssertEqual(try fromText("角島大橋 １２ キロ\n元乃隅神社"), ["元乃隅神社"])
        // 距離の数字だけが別の行に読めた回
        let name = ImageTextLine(texts: ["角島大橋"], box: CGRect(x: 0.1, y: 0.40, width: 0.3, height: 0.05))
        let far = ImageTextLine(texts: ["5km"], box: CGRect(x: 0.5, y: 0.41, width: 0.1, height: 0.05))
        let below = ImageTextLine(texts: ["5km"], box: CGRect(x: 0.5, y: 0.80, width: 0.1, height: 0.05))
        XCTAssertTrue(PlaceCandidates.fromText([name, far], in: try catalog(), anchor: nil).isEmpty)
        XCTAssertEqual(PlaceCandidates.fromText([name, below], in: try catalog(), anchor: nil).map(\.name), ["角島大橋"])
    }

    func testManyOrScatteredPlacesAreNotTrusted() throws {
        XCTAssertEqual(try fromText("角島大橋\n元乃隅神社"), ["角島大橋", "元乃隅神社"], "近い2つは出す")
        XCTAssertEqual(try fromText("角島大橋\n伊良部大橋"), [], "離れた2つは、旅の本や案内板")
    }

    func testTextMustAgreeWithSameTimePosition() throws {
        let yamaguchi = Photo.Coords(lat: 34.36, lng: 130.9)
        let kyoto = Photo.Coords(lat: 34.99, lng: 135.78)
        XCTAssertEqual(try fromText("角島大橋", anchor: yamaguchi), ["角島大橋"])
        XCTAssertEqual(try fromText("角島大橋", anchor: kyoto), [], "京都で撮ったポスターの字")
        XCTAssertEqual(try fromText("角島大橋\n伊良部大橋", anchor: yamaguchi), ["角島大橋"], "位置に合う方だけ")
    }

    // MARK: - 位置から、並び

    func testSameTimeOrderIsTheSameAsTheChips() throws {
        let all = try index()
        let here = Photo.Coords(lat: 34.995, lng: 135.785)
        let shop = NearbyPlace(name: "茶屋", coords: here, kind: .food, area: "京都府")
        let close = PlaceCandidates.sameTime(center: here, nearSpots: [all[4], all[5]], nearby: [shop])
        XCTAssertEqual(close.map(\.name), ["清水寺", "茶屋", "伏見稲荷大社"], "すぐ近くの観光スポットが先")
        XCTAssertEqual(close[1].area, "京都府")
        let far = PlaceCandidates.sameTime(center: Photo.Coords(lat: 35.02, lng: 135.79), nearSpots: [all[4]], nearby: [shop])
        XCTAssertEqual(far.map(\.name), ["茶屋", "清水寺"])
    }

    func testStepsRunInOrder() async throws {
        let text = try candidates("tsunoshima")
        let near = try candidates("motonosumi", "tsunoshima", source: .sameTime)
        let both = await PlaceCandidates.run([PlaceCandidateStep(source: .sameTime) { near }, PlaceCandidateStep(source: .text) { text }])
        XCTAssertEqual(both.map(\.name), ["角島大橋", "元乃隅神社"], "字で当たった所が先、同じ名前は1つ")
        XCTAssertEqual(both.first?.source, .text)
    }

    // MARK: - 2. しぼる

    func testTypedWordsFilter() throws {
        let all = try candidates("tsunoshima", "irabu", "kouri", "kiyomizu")
        func names(_ query: String) -> [String] { PlaceCandidates.filter(all, query: query).map(\.name) }
        XCTAssertEqual(names(""), all.map(\.name))
        XCTAssertEqual(names("沖縄"), ["伊良部大橋", "古宇利大橋"])
        XCTAssertEqual(names("おき"), ["伊良部大橋", "古宇利大橋"], "変換の途中で札が消えない")
        XCTAssertEqual(names("おきなわ"), ["伊良部大橋", "古宇利大橋"])
        XCTAssertEqual(names("沖縄 古宇利"), ["古宇利大橋"])
        XCTAssertEqual(names("宮古島市"), ["伊良部大橋"])
        XCTAssertEqual(names("つのしま"), ["角島大橋"])
        XCTAssertEqual(names("札幌"), [])
    }

    func testArea() throws {
        let all = try candidates("tsunoshima", "irabu")
        func area(_ search: PlaceCandidates.Search?, _ location: String = "", picked: String? = nil,
                  attaches: Bool = true) -> PlaceCandidates.Area {
            PlaceCandidates.area(search, location: location, picked: picked, attaches: attaches)
        }
        XCTAssertEqual(area(nil), .plain)
        XCTAssertEqual(area(.searching), .searching)
        XCTAssertEqual(area(.done([])), .plain, "1つも無ければ今の画面のまま")
        XCTAssertEqual(area(.done(all)), .cards(all, query: ""))
        XCTAssertEqual(area(.done(all), "沖縄"), .cards([all[1]], query: "沖縄"))
        XCTAssertEqual(area(.done(all), "札幌"), .plain, "合わなければ今の地名の検索に任せる")
        XCTAssertEqual(area(.done(all), "角島大橋", picked: "角島大橋"), .picked)
        XCTAssertEqual(area(.done(all), "", picked: "角島大橋"), .cards(all, query: ""), "「変える」で札に戻る")
        XCTAssertEqual(area(.done(all), attaches: false), .plain, "「地図に位置を載せる」がオフなのに出した")
        XCTAssertEqual(area(.searching, attaches: false), .plain)
        XCTAssertTrue(area(.searching).isTall && area(.done(all)).isTall)
        XCTAssertFalse(area(.done(all), "角島大橋", picked: "角島大橋").isTall)
    }

    // MARK: - 3. 探す

    private func search(lines: @escaping (Data) async -> [ImageTextLine]?, library: PhotoPlaceHints.Stay? = nil,
                        nearby: [NearbyPlace]? = [],
                        offline: Bool = false) throws -> PlaceCandidateSearch {
        let index = offline ? [] : try index()
        let catalog = offline ? nil : try catalog()
        let hints = UploadPlaceHintsModel(findNearby: { _ in nearby }, libraryCoordsNear: { _ in library }, libraryAccess: { .authorized })
        return PlaceCandidateSearch(sources: .init(readLines: lines, spots: { index }, catalog: { catalog }), hints: hints)
    }

    func testSearchReadsEachPhotoOnceAndOnlyWhenAllowed() async throws {
        var reads = 0
        let finder = try search(lines: { _ in reads += 1; return ScreenshotPlaces.lines(from: "角島大橋") })
        let item = photo()
        let located = photo(2, coords: Photo.Coords(lat: 34.99, lng: 135.79))
        let off = await finder.find(for: item, in: [item], attaches: false)
        let own = await finder.find(for: located, in: [located], attaches: true)
        XCTAssertTrue(off.found.isEmpty && own.found.isEmpty)
        XCTAssertEqual(reads, 0, "オフの回と、位置のある写真では読まない")
        let first = await finder.find(for: item, in: [item], attaches: true)
        XCTAssertEqual(first.found.map(\.name), ["角島大橋"])
        // 時刻の分からない京都の写真を足した: 読み直さず、字の場所も消さない。離れた京都の候補は出さない
        let again = await finder.find(for: item, in: [item, located], attaches: true)
        XCTAssertEqual(again.found.map(\.name), ["角島大橋"])
        XCTAssertEqual(reads, 1)
    }

    func testSearchUsesTheLibraryPosition() async throws {
        let finder = try search(lines: { _ in [] }, library: .init(coords: kyoto, isSameTime: true))
        let item = photo(takenAt: Date(timeIntervalSince1970: 1_800_000_000))
        let found = await finder.find(for: item, in: [item], attaches: true)
        XCTAssertEqual(found.found.first?.name, "清水寺")
        XCTAssertEqual(found.found.first?.source, .sameTime)
        let untimed = photo(2)
        let none = await finder.find(for: untimed, in: [untimed], attaches: true)
        XCTAssertTrue(none.found.isEmpty)
        XCTAssertTrue(none.isComplete)
    }

    // MARK: - AI の答えと、同じ日の写真

    private func aiFinder(_ slugs: [String], sameNames: [String] = [], stay: PhotoPlaceHints.Stay? = nil,
                          day: @escaping (Date) async -> [PhotoPlaceHints.Sighting] = { _ in [] },
                          readable: Bool = true, asked: @escaping () -> Void = {}) throws -> PlaceCandidateSearch {
        let all = try index()
        func pick(_ slugs: [String]) -> [OfficialSpot] { slugs.compactMap { slug in all.first { $0.slug == slug } } }
        let hints = UploadPlaceHintsModel(findNearby: { _ in [] }, libraryCoordsNear: { _ in stay }, libraryOfDay: day,
                                          libraryAccess: { readable ? .authorized : .denied })
        return PlaceCandidateSearch(sources: .init(readLines: { _ in [] }, spots: { [] }, catalog: { nil },
                                                   ai: { _, _ in asked(); return pick(slugs) }, sameNames: { _ in pick(sameNames) }), hints: hints)
    }

    private func aiNames(_ slugs: [String], sameNames: [String] = [], _ item: PendingPhoto, _ others: [PendingPhoto] = [],
                         stay: PhotoPlaceHints.Stay? = nil, day: @escaping (Date) async -> [PhotoPlaceHints.Sighting] = { _ in [] },
                         readable: Bool = true) async throws -> [String] {
        let finder = try aiFinder(slugs, sameNames: sameNames, stay: stay, day: day, readable: readable)
        _ = await finder.find(for: item, in: [item] + others, attaches: true)
        guard case .found(let cards) = await finder.askAI(for: item, in: [item] + others) else { return ["頼めなかった"] }
        return cards.map(\.name)
    }

    /// 時刻が確かなカメラの写真で、同じ頃の写真からその時間では行けない答えだけを消す（下書きから開き直しても同じ）
    func testAnswerOutOfReachIsRemoved() async throws {
        let sony = "SONY ILCE-7M5"
        func irabu(_ minutes: Double, camera: String? = sony, exact: Bool = true,
                   others: [PhotoPlaceHints.Sighting] = []) async throws -> [String] {
            let seen = PhotoPlaceHints.Sighting(coords: kyoto, at: sometime.addingTimeInterval(-minutes * 60))
            return try await aiNames(["irabu"], photo(takenAt: sometime, exact: exact, camera: camera), day: { _ in [seen] + others })
        }
        // 京都から伊良部大橋まで 約1,500km
        let near = try await irabu(5), later = try await irabu(100)
        XCTAssertEqual(near, [], "5分前に京都に居た")
        XCTAssertEqual(later, ["伊良部大橋"], "90分より前の写真で消した")
        let phone = try await irabu(5, camera: "Apple iPhone 14 Pro"), unknown = try await irabu(5, camera: nil)
        XCTAssertEqual(phone + unknown, ["伊良部大橋", "伊良部大橋"], "人からもらったかもしれない写真の、正しい候補を消した")
        let noOffset = try await irabu(5, exact: false)
        XCTAssertEqual(noOffset, ["伊良部大橋"], "時差の無い時刻で消した")
        let mixed = try await irabu(5, others: [.init(coords: .init(lat: 43.06, lng: 141.35), at: sometime.addingTimeInterval(600))])
        XCTAssertEqual(mixed, ["伊良部大橋"], "15分で京都と札幌。どちらかは人の写真")
        let post = try await aiNames(["irabu"], photo(takenAt: sometime, exact: true, camera: sony),
                                     [photo(2, coords: kyoto, takenAt: sometime, exact: true)])
        XCTAssertEqual(post, [])
    }

    /// 同じ頃の写真から行ける所は消さない（車、新幹線、飛行機、遠くから写した山）
    func testPlacesWithinReachStay() {
        func gone(_ km: Double, _ minutes: Double) -> Bool {
            let place = Photo.Coords(lat: kyoto.lat + km / 111.2, lng: kyoto.lng)
            return PhotoPlaceHints.isOutOfReach(place, at: sometime, seen: [.init(coords: kyoto, at: sometime.addingTimeInterval(minutes * 60))])
        }
        XCTAssertFalse(gone(95, 1), "富士山を遠くから写した")
        XCTAssertFalse(gone(140, 30), "新幹線")
        XCTAssertFalse(gone(470, 30), "飛行機の窓から")
        XCTAssertFalse(gone(880, 90), "福岡で降りた")
        XCTAssertTrue(gone(250, 5))
        XCTAssertTrue(gone(700, 30))
        XCTAssertFalse(gone(3000, 91))
    }

    func testOnlyCamerasWithoutGPSAreCompared() {
        for name in ["SONY ILCE-7M3", "Canon EOS R5", "NIKON CORPORATION NIKON Z 6_2", "FUJIFILM X-T5", "Panasonic DC-S5"] {
            XCTAssertTrue(PhotoPlaceHints.isStandaloneCamera(name), name)
        }
        for name in ["Apple iPhone 16", "Sony SO-51D", "Panasonic P-01J", "Google Pixel 9", "samsung SM-S928Q", ""] {
            XCTAssertFalse(PhotoPlaceHints.isStandaloneCamera(name), name)
        }
    }

    /// 移動の途中、時計のずれ、人からもらった写真では、同じ頃の写真から遠い答えの方が正しい
    func testFarAnswerIsNotRemovedOnlyForDistance() async throws {
        let item = photo(takenAt: sometime, exact: true)
        let sure = try await aiNames(["tsunoshima"], item, stay: .init(coords: kyoto, isSameTime: true))
        XCTAssertEqual(sure, ["角島大橋"], "同じ頃の写真が京都にあるだけで、AI の答えを消した")
        let day = try await aiNames(["irabu"], item, day: { [kyoto] _ in [.init(coords: kyoto)] })
        XCTAssertEqual(day, ["伊良部大橋"])
    }

    /// 同じ日の写真に近い答えが先。残りは AI の順のまま
    func testAnswersNearTheSameDayComeFirst() async throws {
        let item = photo(takenAt: sometime)
        let morning = photo(2, coords: kyoto, takenAt: sometime.addingTimeInterval(-5 * 3600))
        let lastWeek = photo(3, coords: kyoto, takenAt: sometime.addingTimeInterval(-7 * 86_400))
        let answers = ["irabu", "tsunoshima", "kiyomizu", "inari"]
        let post = try await aiNames(answers, item, [morning])
        XCTAssertEqual(post, ["清水寺", "伏見稲荷大社", "伊良部大橋", "角島大橋"])
        let library = try await aiNames(answers, item, day: { [kyoto] _ in [.init(coords: kyoto)] })
        XCTAssertEqual(library, post)
        let old = try await aiNames(answers, item, [lastWeek])
        XCTAssertEqual(old, ["伊良部大橋", "角島大橋", "清水寺", "伏見稲荷大社"], "別の週の写真で並べ替えた")
    }

    /// 名前が同じで決まらなかった所は、同じ日の写真の近くに1つだけのとき、そこに決まる
    func testSameNameIsChosenByTheSameDay() async throws {
        let item = photo(takenAt: sometime)
        let near = try await aiNames([], sameNames: ["kiyomizu", "irabu"], item, day: { [kyoto] _ in [.init(coords: kyoto)] })
        XCTAssertEqual(near, ["清水寺"])
        let two = try await aiNames([], sameNames: ["kiyomizu", "inari"], item, day: { [kyoto] _ in [.init(coords: kyoto)] })
        XCTAssertEqual(two, [], "近くに2つあって決められない")
        let nothing = try await aiNames(["irabu"], sameNames: ["kiyomizu"], item)
        XCTAssertEqual(nothing, ["伊良部大橋"], "手がかりが無いのに足した")
        // 別々の答えが同じ所を指した
        let same = try await aiNames(["irabu", "kiyomizu"], sameNames: ["kiyomizu"], item, day: { [kyoto] _ in [.init(coords: kyoto)] })
        XCTAssertEqual(same, ["清水寺", "伊良部大橋"], "同じ札が2枚並んだ")
        let known = try await aiNames(["kiyomizu"], sameNames: ["kiyomizu", "inari"], item, day: { [kyoto] _ in [.init(coords: kyoto)] })
        XCTAssertEqual(known, ["清水寺"], "近くに2つあるのに、残りの1つに決めた")
    }

    /// 朝は京都、夕方は山口の日: 夕方の写真からその時間では行けない京都の所は、同じ名前の数にも入れない
    func testSameNameOutOfReachIsNotCounted() async throws {
        let day: (Date) async -> [PhotoPlaceHints.Sighting] = { [kyoto, sometime] _ in
            [.init(coords: kyoto, at: sometime.addingTimeInterval(-8 * 3600)),
             .init(coords: .init(lat: 34.36, lng: 130.9), at: sometime.addingTimeInterval(-60))]
        }
        let camera = photo(takenAt: sometime, exact: true, camera: "SONY ILCE-7M5")
        let gone = try await aiNames([], sameNames: ["kiyomizu"], camera, day: day)
        XCTAssertEqual(gone, [], "1分前に山口に居たのに、京都の所を足した")
        let here = try await aiNames([], sameNames: ["kiyomizu", "tsunoshima"], camera, day: day)
        XCTAssertEqual(here, ["角島大橋"], "行けない京都の所と数えて、決められなかった")
    }

    /// 写真ライブラリを読んでいる間に止められた回は、手がかりの無い並びを答えにしない。次の回は、送り直さずに正しい並びを出す
    func testStoppedWhileReadingTheDayIsNotAnAnswer() async throws {
        var reads = 0, asked = 0
        let finder = try aiFinder(["irabu", "kiyomizu"], day: { [kyoto] _ in
            reads += 1
            if reads == 1 { try? await Task.sleep(nanoseconds: 20_000_000_000) }
            return [.init(coords: kyoto)]
        }, asked: { asked += 1 })
        let item = photo(takenAt: sometime)
        let first = Task { await finder.askAI(for: item, in: [item]) }
        while reads == 0 { await Task.yield() }
        first.cancel()
        let stopped = await first.value
        XCTAssertEqual(stopped, .notAsked)
        guard case .found(let cards) = await finder.askAI(for: item, in: [item]) else { return XCTFail("答えが無い") }
        XCTAssertEqual(cards.map(\.name), ["清水寺", "伊良部大橋"])
        XCTAssertEqual(asked, 1, "写真を送り直した")
    }

    /// 並べ直す物が無い、許可が無い、撮った時刻が分からないときは、写真ライブラリを読まない
    func testLibraryIsReadOnlyWhenItCanChangeTheCards() async throws {
        var reads = 0
        let day: (Date) async -> [PhotoPlaceHints.Sighting] = { _ in reads += 1; return [] }
        let item = photo(takenAt: sometime)
        _ = try await aiNames(["irabu"], item, day: day)
        _ = try await aiNames([], item, day: day)
        _ = try await aiNames(["irabu", "kiyomizu"], item, day: day, readable: false)
        _ = try await aiNames(["irabu", "kiyomizu"], photo(), day: day)
        XCTAssertEqual(reads, 0)
        _ = try await aiNames(["irabu", "kiyomizu"], item, day: day)
        XCTAssertEqual(reads, 1)
    }

    private let kyoto = Photo.Coords(lat: 34.99, lng: 135.79)
    private let sometime = Date(timeIntervalSince1970: 1_800_000_000)

    /// 字と位置が食い違うとき: 確かな位置なら字（ポスター）を、確かでない位置なら位置の方を下げる
    func testUncertainPositionNeverRemovesTheText() async throws {
        func names(_ item: PendingPhoto, _ others: [PendingPhoto] = [], stay: PhotoPlaceHints.Stay? = nil,
                   text: String = "角島大橋") async throws -> [String] {
            let finder = try search(lines: { _ in ScreenshotPlaces.lines(from: text) }, library: stay)
            return await finder.find(for: item, in: [item] + others, attaches: true).found.map(\.name)
        }
        let poster = try await names(photo(takenAt: sometime, exact: true), stay: .init(coords: kyoto, isSameTime: true))
        XCTAssertEqual(poster, ["清水寺", "伏見稲荷大社"])
        let noOffset = try await names(photo(takenAt: sometime), stay: .init(coords: kyoto, isSameTime: true))
        XCTAssertEqual(noOffset, ["角島大橋"], "時差の無い時刻でずれた位置が、看板の場所を消した")
        let outing = try await names(photo(takenAt: sometime, exact: true), stay: .init(coords: kyoto, isSameTime: false))
        XCTAssertEqual(outing, ["角島大橋"], "出かける前と帰った後の家の位置が、看板の場所を消した")
        let untimed = try await names(photo(), [photo(2, coords: kyoto)])
        XCTAssertEqual(untimed, ["角島大橋"], "時刻の分からない写真の位置が、看板の場所を消した")
        // 食い違わなければ、確かでない位置の候補も並ぶ
        let agrees = try await names(photo(takenAt: sometime), stay: .init(coords: kyoto, isSameTime: true), text: "伏見稲荷大社")
        XCTAssertEqual(agrees, ["伏見稲荷大社", "清水寺"])
        let noText = try await names(photo(takenAt: sometime), stay: .init(coords: kyoto, isSameTime: false), text: "")
        XCTAssertEqual(noText, ["清水寺", "伏見稲荷大社"])
    }

    /// 字を読み切れなかった回、近くの場所を引けなかった回は、最後まで調べたことにしない。字は次に読み直す
    func testPartialSearchIsNotComplete() async throws {
        var reads = 0
        let finder = try search(lines: { _ in reads += 1; return reads == 1 ? nil : ScreenshotPlaces.lines(from: "角島大橋") })
        let item = photo()
        let first = await finder.find(for: item, in: [item], attaches: true)
        XCTAssertEqual(first, .init(found: [], isComplete: false))
        let second = await finder.find(for: item, in: [item], attaches: true)
        XCTAssertEqual(second.found.map(\.name), ["角島大橋"])
        XCTAssertTrue(second.isComplete)

        let timed = photo(takenAt: sometime)
        let offline = try search(lines: { _ in [] }, library: .init(coords: kyoto, isSameTime: true), nearby: nil)
        let partial = await offline.find(for: timed, in: [timed], attaches: true)
        XCTAssertEqual(partial.found.map(\.name), ["清水寺", "伏見稲荷大社"], "分かった分は出す")
        XCTAssertFalse(partial.isComplete)
        // 途中までの札は画面に出すが、答えとして残さない
        let model = UploadPlaceCandidatesModel()
        await model.refresh(shown: [timed], in: [timed], attaches: true, using: .init(
            find: { _ in partial }, answered: { _, _ in XCTFail("途中までの答えを残した") }))
        XCTAssertTrue(model.area(for: timed, attaches: true).isCards)
    }

    /// 「変える」は押す前に戻す。1つの投稿で、ほかの写真に自動で入った撮影地と位置を空にしない
    func testChangeAfterPickingRestoresTheState() throws {
        let candidate = try candidates("tsunoshima")[0]
        let model = UploadPlaceCandidatesModel()
        func pick(_ lead: inout PendingPhoto) {
            model.notePicked(candidate, for: lead)
            lead.location = candidate.name
            lead.pickedCoords = candidate.coords
        }
        var lead = photo()
        var other = photo(2, coords: kyoto)
        other.fillAutomatically("京都市, 京都府")
        pick(&lead)
        XCTAssertEqual(model.area(for: lead, attaches: true), .picked)
        model.undoPick(&lead)
        XCTAssertTrue(lead.hasNoPlace)
        XCTAssertNil(lead.pickedCoords)
        other.copySharedFields(from: lead)
        XCTAssertEqual(other.location, "京都市, 京都府")
        XCTAssertEqual(other.coordsToSend(spots: []), kyoto)
        // 押す前に本人が空にしていたなら、その扱いに戻る
        lead.location = "どこか"
        lead.location = ""
        pick(&lead)
        model.undoPick(&lead)
        XCTAssertTrue(lead.locationClearedByUser)
    }

    /// 名前が同じでも、選んだ場所が外れていたら「候補から入れました」と言わない
    func testSameNameTypedByHandIsNotPicked() async throws {
        let found = try candidates("tsunoshima")
        let model = UploadPlaceCandidatesModel()
        var item = photo()
        await refresh(model, [item]) { _ in found }
        model.notePicked(found[0], for: item)
        item.location = "角島大橋"
        item.pickedCoords = found[0].coords
        XCTAssertEqual(model.area(for: item, attaches: true), .picked)
        item.pickedCoords = nil
        XCTAssertEqual(model.area(for: item, attaches: true), .cards(found, query: "角島大橋"), "押し直せる")
    }

    /// 札が出たときだけ、打っている欄へ送り直す（下がるときは高さを残すので欄は動かない）
    func testFieldIsFollowedOnlyWhenCardsAppear() {
        let cards = UploadDetails.placeCardsRow(UUID())
        XCTAssertTrue(UploadDetails.placeRowsMoveField(old: [""], new: ["", cards]))
        XCTAssertFalse(UploadDetails.placeRowsMoveField(old: ["", cards], new: [""]))
        XCTAssertTrue(UploadDetails.placeRowsMoveField(old: ["", cards], new: ["sp_1|true"]), "観光スポットの札は今までどおり")
    }

    /// 圏外で観光スポットの一覧を読めなかった回を「無かった」と覚えない
    func testOfflineIsNotAnAnswer() async throws {
        let finder = try search(lines: { _ in ScreenshotPlaces.lines(from: "角島大橋") }, offline: true)
        let item = photo()
        let outcome = await finder.find(for: item, in: [item], attaches: true)
        XCTAssertFalse(outcome.isComplete)
        let model = UploadPlaceCandidatesModel()
        await model.refresh(shown: [item], in: [item], attaches: true, using: .init(
            find: { _ in outcome }, answered: { _, _ in XCTFail("読めなかった回を答えにした") }))
        XCTAssertEqual(model.area(for: item, attaches: true), .plain)
    }

    private func refresh(_ model: UploadPlaceCandidatesModel, _ items: [PendingPhoto], shown: [PendingPhoto]? = nil,
                         attaches: Bool = true, limit: Double = 5, answered: @escaping (UUID) -> Void = { _ in },
                         find: @escaping (PendingPhoto) async -> [PlaceCandidate]) async {
        await model.refresh(shown: shown ?? items, in: items, attaches: attaches, limit: limit,
                            using: .init(find: { .init(found: await find($0)) }, answered: { answered($1) }))
    }

    /// 許可のあとに探し直すのは、許可が広がったときの、見つからなかった写真だけ。AI には見せ直さない
    func testAllowingTheLibrarySearchesEmptyPhotosAgain() async throws {
        let found = try candidates("tsunoshima", source: .sameTime)
        let model = UploadPlaceCandidatesModel()
        let hit = photo(1), empty = photo(2), items = [hit, empty]
        var access = StoryCameraRules.LibraryAccess.notDetermined, looked: [UUID] = [], notes: [UUID: PlaceCandidates.Outcome] = [:]
        func look() async {
            await model.refresh(shown: items, in: items, attaches: true, using: .init(
                find: { looked.append($0.id); return .init(found: $0.id == hit.id || access == .authorized ? found : []) },
                answered: { notes[$1] = $0 }, askAI: { _ in XCTFail("下書きの間に見せた写真を、また見せた"); return .notAsked },
                savedAskedAI: { _ in true }, libraryAccess: { access }))
        }
        await look()
        XCTAssertEqual(looked, [hit.id, empty.id])
        XCTAssertEqual(notes[empty.id]?.libraryBreadth, 0)

        // 許さなかった: 何も変えず、呼んだ側に写真選びを開かせる
        let key = model.key(shown: items, in: items, attaches: true)
        let denied = await model.askLibrary(in: { items }, request: { .denied })
        XCTAssertFalse(denied)
        XCTAssertEqual(model.key(shown: items, in: items, attaches: true), key)
        XCTAssertTrue(model.foundNothing(for: empty, attaches: true))

        access = .authorized
        let allowed = await model.askLibrary(in: { items }, request: { access })
        XCTAssertTrue(allowed)
        XCTAssertNotEqual(model.key(shown: items, in: items, attaches: true), key, "許しても探し直さない")
        XCTAssertEqual(model.area(for: empty, attaches: true), .searching)
        XCTAssertTrue(model.area(for: hit, attaches: true).isCards, "見つけた札を動かした")
        await look()
        XCTAssertEqual(looked, [hit.id, empty.id, empty.id])
        XCTAssertTrue(model.area(for: empty, attaches: true).isCards)
        XCTAssertEqual(notes[empty.id]?.libraryBreadth, 2)
    }

    /// 下書きの2枚目: 開いたあとで許可が広がり、それから欄を出した。「もう探した」にせず、広がった写真から探す
    func testDraftPhotoShownAfterWideningIsSearched() async throws {
        let found = try candidates("tsunoshima", source: .sameTime)
        for (access, searches) in [(StoryCameraRules.LibraryAccess.limited, 0), (.authorized, 1)] {
            let model = UploadPlaceCandidatesModel()
            let item = photo(1)
            var looked = 0
            await model.refresh(shown: [item], in: [item], attaches: true, using: .init(
                find: { _ in looked += 1; return .init(found: found) }, saved: { _ in [] },
                savedAskedAI: { _ in true }, savedBreadth: { _ in 1 }, libraryAccess: { access }))
            XCTAssertEqual(looked, searches)
            XCTAssertEqual(model.area(for: item, attaches: true).isCards, searches == 1)
        }
    }

    func testModelKeepsFoundCardsAndRetriesOnlyEmptyOnes() async throws {
        let found = try candidates("tsunoshima")
        let model = UploadPlaceCandidatesModel()
        let a = photo(1), b = photo(2), located = photo(3, coords: Photo.Coords(lat: 35, lng: 135))
        var written = photo(4)
        written.location = "白石城"
        var asked: [UUID] = []
        var answered: [UUID] = []
        await refresh(model, [a, b, located, written], answered: { answered.append($0) }) { item in
            asked.append(item.id)
            return item.id == a.id ? found : []
        }
        XCTAssertEqual(asked, [a.id, b.id], "位置のある写真と、撮影地を書いた写真は探さない")
        XCTAssertEqual(answered, [a.id, b.id])
        XCTAssertEqual(model.area(for: a, attaches: true), .cards(found, query: ""))
        XCTAssertEqual(model.area(for: b, attaches: true), .plain)

        asked = []
        await refresh(model, [a, b, located, written]) { asked.append($0.id); return [] }
        XCTAssertEqual(asked, [], "同じ写真を探し直した")
        // 写真を足したら、見つからなかった写真だけ探し直す（足した写真のあとで）
        let c = photo(5)
        await refresh(model, [a, b, c]) { asked.append($0.id); return [] }
        XCTAssertEqual(asked, [c.id, b.id], "足した写真が先")
        XCTAssertEqual(model.area(for: a, attaches: true), .cards(found, query: ""), "出ている札が動いた")
        // 外した写真の分は残さない
        await refresh(model, [c]) { _ in [] }
        XCTAssertFalse(model.tracks(a.id))
    }

    func testModelStopsWithTheScreenAndGivesUpInTime() async throws {
        let model = UploadPlaceCandidatesModel()
        let item = photo()
        var answered = 0
        let work = Task {
            await refresh(model, [item], limit: 30, answered: { _ in answered += 1 }) { _ in
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                return []
            }
        }
        while model.area(for: item, attaches: true) != .searching { await Task.yield() }
        work.cancel()
        await work.value
        XCTAssertEqual(model.area(for: item, attaches: true), .searching, "画面に戻ったら続きから探せる")
        XCTAssertEqual(answered, 0)
        // 時間切れ: 札を下げる。探し終えた印は付けない（下書きに入れば、裏の係が続きを探す）
        await refresh(model, [item], limit: 0.05, answered: { _ in answered += 1 }) { _ in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            return []
        }
        XCTAssertEqual(model.area(for: item, attaches: true), .plain)
        XCTAssertEqual(answered, 0)
    }

    func testOffSwitchNeverSearches() async {
        let model = UploadPlaceCandidatesModel()
        let item = photo()
        await refresh(model, [item], attaches: false) { _ in XCTFail("オフなのに探した"); return [] }
        XCTAssertFalse(model.tracks(item.id))
        XCTAssertNotEqual(model.key(shown: [item], in: [item], attaches: false), model.key(shown: [item], in: [item], attaches: true),
                          "オンに戻したら探し始める")
    }
}
