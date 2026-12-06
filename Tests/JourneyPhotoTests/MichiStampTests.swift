import XCTest
@testable import JourneyPhoto

/// スタンプ帳の道の駅の段（札 #829）。駅の表、字・位置・日付からの駅の決め方、読めないとき、重複して押したとき、
/// 端末だけの台帳
final class MichiStampTests: XCTestCase {

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: - 見本の駅（名前と位置は試験のためのもの）

    private static func station(_ id: String, _ prefecture: String, _ name: String, _ lat: Double, _ lng: Double,
                                since: String? = "2000-04", number: Int = 1) -> MichiStation {
        MichiStation(id: id, prefecture: prefecture, name: name, place: "", coords: Photo.Coords(lat: lat, lng: lng),
                     since: since, approximate: false, number: number)
    }

    private static let fujiyoshida = station("Q1", "山梨県", "富士吉田", 35.48, 138.79)
    private static let narusawa = station("Q2", "山梨県", "なるさわ", 35.47, 138.69, number: 2)
    private static let onoIwate = station("Q3", "岩手県", "おおの", 40.30, 141.62)
    private static let onoOita = station("Q4", "大分県", "おおの", 32.98, 131.58)
    private static let mikasa = station("Q5", "北海道", "三笠", 43.2466, 141.8045)
    private static let ashibetsu = station("Q6", "北海道", "スタープラザ 芦別", 43.5259, 142.189, number: 2)
    private static let newStation = station("Q7", "山梨県", "ふじかわ", 35.56, 138.46, since: "2026-09", number: 3)

    private static let stations = MichiStations(all: [fujiyoshida, narusawa, onoIwate, onoOita, mikasa, ashibetsu, newStation])

    private static func line(_ text: String, x: Double = 0.4, y: Double = 0.6, w: Double = 0.2, h: Double = 0.05) -> MichiOCRLine {
        MichiOCRLine(texts: [text], box: CGRect(x: x, y: y, width: w, height: h))
    }

    private func find(_ lines: [MichiOCRLine], near: [Photo.Coords] = [], day: String? = "2026-11-03") -> [MichiStampFind] {
        MichiStampMatcher.find(lines: lines, stations: Self.stations, near: near, day: day)
    }

    // MARK: - 同梱の表

    /// 国土交通省の一覧の全駅（2026-12-06 に作った表は令和8年9月4日現在の 1,234 駅）を、47県すべてに、県ごとの番号の順で持つ。
    /// 表を作り直しても落ちないよう、数と日付は表そのものの行と出典から読む（値は正の置き場から）
    func testBundledTableHasEveryRegisteredStation() throws {
        let data = try Data(contentsOf: Self.root.appendingPathComponent("Sources/JourneyPhoto/Resources/michi-stations.json"))
        let table = MichiStations.parse(data)
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(table.all.count, (raw["stations"] as? [Any])?.count, "読めずに落とした行がある")
        XCTAssertGreaterThan(table.all.count, 1200)
        let asOf = try XCTUnwrap(table.listAsOf)
        XCTAssertNotNil(asOf.range(of: #"^令和\d+年\d+月\d+日$"#, options: .regularExpression), asOf)
        XCTAssertEqual(Set(table.all.map(\.id)).count, table.all.count, "id が重なっている")
        for prefecture in RegionList.prefectures {
            let list = table.stations(in: prefecture)
            XCTAssertFalse(list.isEmpty, prefecture)
            XCTAssertEqual(list.map(\.number), Array(1...list.count), "\(prefecture) の枠の番号が1から順でない")
        }
        for station in table.all {
            // 日本の中（沖縄から北海道まで）
            XCTAssertTrue((24...46).contains(station.coords.lat) && (122...146).contains(station.coords.lng), station.name)
            XCTAssertNotNil(station.since, station.name)
            XCTAssertFalse(station.name.hasPrefix("道の駅"), station.name)
        }
        // Wikidata の位置が無い駅だけ、おおよその印（多すぎれば突き合わせが崩れている）
        XCTAssertLessThan(table.all.filter(\.approximate).count, 60)
    }

    /// 形の合わない行は落とす（県の番号の外、名前が空、数でない位置）
    func testParseDropsBrokenRows() {
        let json = """
        {"source":{"listAsOf":"令和8年9月4日"},"stations":[
        ["Q1",19,"富士吉田","富士吉田市",35.48,138.79,"2000-04",0],
        ["Q2",48,"どこか","",35.0,138.0,null,0],
        ["Q3",19,"","",35.0,138.0,null,0],
        ["Q4",19,"なるさわ","南都留郡鳴沢村","x",138.69,null,1],
        ["Q5",19,"ふじかわ","南巨摩郡富士川町",35.56,138.46,null,1]]}
        """
        let table = MichiStations.parse(Data(json.utf8))
        XCTAssertEqual(table.all.map(\.id), ["Q1", "Q5"])
        XCTAssertEqual(table.all.map(\.number), [1, 2], "落とした行は番号に数えない")
        XCTAssertEqual(table.all[1].approximate, true)
        XCTAssertNil(table.all[1].since)
        XCTAssertEqual(MichiStations.parse(Data("[]".utf8)).all.count, 0)
    }

    /// 見本の台帳は同梱の表から引ける（名前を写していない）
    func testSampleLedgerResolvesFromBundledTable() throws {
        let data = try Data(contentsOf: Self.root.appendingPathComponent("Sources/JourneyPhoto/Resources/michi-stations.json"))
        let table = MichiStations.parse(data)
        let ledger = MichiStampSamples.ledger(stations: table)
        XCTAssertEqual(ledger.records.count, 7)
        XCTAssertEqual(ledger.latestPrefecture(stations: table), "山梨県")
        XCTAssertEqual(ledger.count(in: "山梨県", stations: table), 4)
    }

    // MARK: - 字で決める

    func testKeyNormalizesWidthSpacesAndMichi() {
        XCTAssertEqual(MichiStampMatcher.key("道の駅　富士吉田"), "富士吉田")
        XCTAssertEqual(MichiStampMatcher.key("ＭＩＣＨＩ ｎｏ ＥＫＩ"), "michinoeki")
        XCTAssertEqual(MichiStampMatcher.key("「スタープラザ・芦別」"), "スタープラザ芦別")
        XCTAssertEqual(MichiStampMatcher.key("霞ヶ浦"), "霞ケ浦")
    }

    /// 「道の駅 富士吉田」と読めたら富士吉田
    func testReadsStationName() {
        let finds = find([Self.line("道の駅 富士吉田")])
        XCTAssertEqual(finds.count, 1)
        XCTAssertEqual(finds.first?.station, Self.fujiyoshida)
    }

    /// 名前が別の行でも、写真に「道の駅」の字があれば決める。空白入りの名前も読む
    func testReadsNameOnSeparateLineWhenMichiAppearsInPhoto() {
        let finds = find([Self.line("道の駅", y: 0.2), Self.line("スタープラザ芦別", y: 0.3)])
        XCTAssertEqual(finds.map(\.station), [Self.ashibetsu])
    }

    /// 字の一部しか読めなかった（「富士吉」）: 名前の6割以上なら、その駅
    func testPartialReading() {
        XCTAssertEqual(find([Self.line("道の駅 富士吉")]).first?.station, Self.fujiyoshida)
        // 2字（名前の半分）では決めない。「道の駅」の字はあるので「読めませんでした」になる
        XCTAssertNil(find([Self.line("道の駅 富士")]).first?.station)
    }

    /// 読みの候補の2番目で当たっても決める
    func testUsesLaterCandidates() {
        let line = MichiOCRLine(texts: ["道の駅 冨士吉田", "道の駅 富士吉田"], box: CGRect(x: 0.4, y: 0.6, width: 0.2, height: 0.05))
        XCTAssertEqual(find([line]).first?.station, Self.fujiyoshida)
    }

    /// 同じ名前の駅（おおの: 岩手と大分）は、写真の位置に近い駅に決める
    func testSameNameResolvedByLocation() {
        let oita = Photo.Coords(lat: 33.0, lng: 131.6)
        XCTAssertEqual(find([Self.line("道の駅 おおの")], near: [oita]).first?.station, Self.onoOita)
        let iwate = Photo.Coords(lat: 40.3, lng: 141.6)
        XCTAssertEqual(find([Self.line("道の駅 おおの")], near: [iwate]).first?.station, Self.onoIwate)
    }

    /// 家でまとめて撮った（写真の位置は家）: 同じ日の旅の写真の位置で決める
    func testSameNameResolvedBySameDayPhotos() {
        let home = Photo.Coords(lat: 35.68, lng: 139.76)
        let tripDay = Photo.Coords(lat: 32.99, lng: 131.59)
        XCTAssertEqual(find([Self.line("道の駅 おおの")], near: [home, tripDay]).first?.station, Self.onoOita)
    }

    /// 位置が無いと同じ名前の駅は決めず、両方を候補にして聞く
    func testSameNameWithoutLocationAsks() {
        let finds = find([Self.line("道の駅 おおの")])
        guard finds.count == 1 else { return XCTFail("\(finds.count)") }
        guard case .unread(let candidates) = finds[0].kind else { return XCTFail("決めてしまった") }
        XCTAssertEqual(Set(candidates.map(\.id)), ["Q3", "Q4"])
    }

    /// 写真の日付より後に登録された駅は候補にしない（登録年月）
    func testStationsRegisteredAfterThePhotoAreIgnored() {
        XCTAssertNil(find([Self.line("道の駅 ふじかわ")], day: "2025-05-01").first?.station)
        XCTAssertEqual(find([Self.line("道の駅 ふじかわ")], day: "2026-10-12").first?.station, Self.newStation)
        // 日付が分からなければ絞らない
        XCTAssertEqual(find([Self.line("道の駅 ふじかわ")], day: nil).first?.station, Self.newStation)
    }

    /// ただの看板（「三笠市役所」「なるさわ」）だけでは聞かない。写真が駅の近くで撮られていれば決める
    func testSignAloneIsNotAStamp() {
        XCTAssertTrue(find([Self.line("三笠市役所")]).isEmpty)
        XCTAssertTrue(find([Self.line("なるさわ")]).isEmpty)
        let atStation = Photo.Coords(lat: 35.47, lng: 138.70)
        XCTAssertEqual(find([Self.line("なるさわ")], near: [atStation]).first?.station, Self.narusawa)
        // 2字の名前は、行がほぼその名前だけのときに限る（長い文の中の「三笠」は拾わない）
        XCTAssertTrue(find([Self.line("道の駅から三笠の山並みを望む展望台へ")]).first?.station == nil)
    }

    /// 何も読めなければ聞かない（ふだんの投稿は今と同じ手数）
    func testNoTextNoFinds() {
        XCTAssertTrue(find([]).isEmpty)
        XCTAssertTrue(find([Self.line("ぶどう狩り")]).isEmpty)
    }

    /// 「道の駅」の字だけ読めた: 「読めませんでした」で、写真の位置の近くの駅を近い順に候補に出す
    func testUnreadAsksWithNearbyCandidates() {
        let nearFuji = Photo.Coords(lat: 35.48, lng: 138.78)
        let finds = find([Self.line("道の駅")], near: [nearFuji])
        guard finds.count == 1 else { return XCTFail("\(finds.count)") }
        guard case .unread(let candidates) = finds[0].kind else { return XCTFail("決めてしまった") }
        XCTAssertEqual(candidates.map(\.id), ["Q1", "Q2"], "近い順・30km の外（ふじかわ）は出さない")
    }

    /// 字も場所も無い: 候補は空（県や名前から探す）
    func testUnreadWithoutLocationHasNoCandidates() {
        let finds = find([Self.line("道の駅")])
        guard case .unread(let candidates) = finds.first?.kind else { return XCTFail("聞いていない") }
        XCTAssertTrue(candidates.isEmpty)
    }

    /// 同じスタンプの中の行（名前が2回、「道の駅」の字）は1つにまとめる
    func testLinesOfOneStampMergeIntoOne() {
        let finds = find([
            Self.line("道の駅", x: 0.42, y: 0.50, w: 0.1, h: 0.04),
            Self.line("富士吉田", x: 0.40, y: 0.56, w: 0.15, h: 0.05),
            Self.line("FUJIYOSHIDA 富士吉田", x: 0.38, y: 0.62, w: 0.2, h: 0.03),
        ])
        XCTAssertEqual(finds.count, 1)
        XCTAssertEqual(finds.first?.station, Self.fujiyoshida)
    }

    /// 見開きに2つ: 左から順に2つ
    func testTwoStampsInASpread() {
        let finds = find([
            Self.line("道の駅 なるさわ", x: 0.6, y: 0.5, w: 0.2, h: 0.04),
            Self.line("道の駅 富士吉田", x: 0.1, y: 0.52, w: 0.2, h: 0.04),
        ])
        XCTAssertEqual(finds.map(\.station), [Self.fujiyoshida, Self.narusawa])
    }

    /// 1つ読めなかった: 読めた1つと、離れた所の「道の駅」の字の1つ（候補はもう読めた駅を外す）
    func testOneReadOneUnread() {
        let nearFuji = Photo.Coords(lat: 35.48, lng: 138.78)
        let finds = find([
            Self.line("道の駅 富士吉田", x: 0.1, y: 0.5, w: 0.2, h: 0.04),
            Self.line("道の駅 ▲▲▲", x: 0.65, y: 0.5, w: 0.2, h: 0.04),
        ], near: [nearFuji])
        guard finds.count == 2 else { return XCTFail("2つ見つかっていない: \(finds.count)") }
        XCTAssertEqual(finds[0].station, Self.fujiyoshida)
        guard case .unread(let candidates) = finds[1].kind else { return XCTFail("2つ目を決めてしまった") }
        XCTAssertEqual(candidates.map(\.id), ["Q2"])
    }

    /// 切り出す四角は正方形で、写真の外に出ない
    func testCropRectIsSquareInsideImage() {
        let size = CGSize(width: 2000, height: 1500)
        let rect = MichiStampMatcher.cropRect(CGRect(x: 0.45, y: 0.5, width: 0.1, height: 0.03), imageSize: size)
        XCTAssertEqual(rect.width, rect.height)
        XCTAssertEqual(rect.width, 320, accuracy: 1, "字の幅 200 の 1.6 倍")
        let corner = MichiStampMatcher.cropRect(CGRect(x: 0.95, y: 0.97, width: 0.05, height: 0.03), imageSize: size)
        XCTAssertLessThanOrEqual(corner.maxX, size.width)
        XCTAssertLessThanOrEqual(corner.maxY, size.height)
        XCTAssertGreaterThanOrEqual(corner.minX, 0)
        let huge = MichiStampMatcher.cropRect(CGRect(x: 0, y: 0, width: 1, height: 1), imageSize: size)
        XCTAssertEqual(huge.width, 1500, "短い辺より大きくしない")
        XCTAssertEqual(MichiStampMatcher.cropRect(.zero, imageSize: .zero), .zero)
    }

    // MARK: - 重複して押したとき

    private func read(_ station: MichiStation) -> MichiStampFind {
        MichiStampFind(kind: .read(station), box: .zero)
    }

    /// もう押してある駅は聞かない。同じ駅が2枚に写っていても1回だけ聞く。読めなかった所は聞く
    func testAskSkipsPressedAndDuplicateStations() {
        let unread = MichiStampFind(kind: .unread(candidates: []), box: .zero)
        let asked = MichiStampAsk.askable([[read(Self.fujiyoshida), read(Self.narusawa)], [read(Self.narusawa), unread]],
                                          pressed: ["Q1"])
        XCTAssertEqual(asked.map(\.photo), [0, 1])
        XCTAssertEqual(asked.map(\.find), [1, 1])
        XCTAssertTrue(MichiStampAsk.askable([[read(Self.fujiyoshida)]], pressed: ["Q1"]).isEmpty, "押してあるだけなら聞かない")
    }

    /// 押すのは決まった行と選んだ行だけ。同じ駅の2つ目・押してある駅は押さない。選び直した駅が先
    func testPressingSkipsUnresolvedAndDuplicates() {
        let unread = MichiStampFind(kind: .unread(candidates: [Self.narusawa]), box: .zero)
        let finds = [read(Self.fujiyoshida), unread, unread, read(Self.mikasa)]
        XCTAssertEqual(MichiStampAsk.pressing(finds, picks: [:], pressed: []).map(\.station.id), ["Q1", "Q5"])
        let picked = MichiStampAsk.pressing(finds, picks: [1: Self.narusawa, 2: Self.narusawa, 3: Self.ashibetsu], pressed: ["Q1"])
        XCTAssertEqual(picked.map(\.station.id), ["Q2", "Q6"])
        XCTAssertEqual(picked.map(\.index), [1, 3])
    }

    /// 台帳は1つの駅に1つ。2回目は押さず前の記録を残す。直す先が押してあれば直さない
    func testLedgerKeepsFirstStamp() {
        var ledger = MichiStampLedger()
        let first = MichiStampRecord(stationId: "Q1", day: "2026-11-03", pressedAt: Date(timeIntervalSince1970: 1),
                                     photoId: "p1", stampFile: "s1.jpg", photoFile: nil)
        XCTAssertTrue(ledger.press(first))
        var second = first
        second.day = "2026-12-01"
        second.stampFile = "s2.jpg"
        XCTAssertFalse(ledger.press(second))
        XCTAssertEqual(ledger.records, [first])
        XCTAssertTrue(ledger.press(MichiStampRecord(stationId: "Q2", day: nil, pressedAt: Date(timeIntervalSince1970: 2))))
        XCTAssertFalse(ledger.move("Q1", to: "Q2"), "押してある駅へは直さない")
        XCTAssertFalse(ledger.move("Q1", to: "Q1"))
        XCTAssertTrue(ledger.move("Q1", to: "Q5"))
        XCTAssertEqual(ledger.record("Q5")?.stampFile, "s1.jpg")
        XCTAssertEqual(ledger.recent(1).map(\.stationId), ["Q2"])
        XCTAssertEqual(ledger.prefectures(stations: Self.stations), ["北海道", "山梨県"])
        XCTAssertEqual(ledger.count(in: "北海道", stations: Self.stations), 1)
        XCTAssertEqual(ledger.latestPrefecture(stations: Self.stations), "山梨県")
        XCTAssertEqual(ledger.remove("Q5")?.stampFile, "s1.jpg")
        XCTAssertNil(ledger.remove("Q5"))
    }

    // MARK: - 端末だけの台帳

    private func temporaryRoot() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("michi-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    @MainActor
    func testStoreWritesOnlyToThisDeviceAndKeepsFirst() throws {
        let root = try temporaryRoot()
        let store = MichiStampStore(root: root)
        store.use(userId: "user-a")
        let pressed = try store.press([
            .init(stationId: "Q1", day: "2026-11-03", photoId: "p1", stamp: Data([1, 2, 3]), photo: Data([4, 5])),
            .init(stationId: "Q2", day: "2026-11-03", photoId: "p1", stamp: nil, photo: nil),
        ], now: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(pressed, ["Q1", "Q2"])
        let record = try XCTUnwrap(store.ledger.record("Q1"))
        let stampURL = try XCTUnwrap(store.stampURL(record))
        XCTAssertEqual(try Data(contentsOf: stampURL), Data([1, 2, 3]))
        XCTAssertTrue(stampURL.path.hasPrefix(root.path), "置き場の外に書いた")

        // 重複して押した: 押さず、前の絵のまま
        let again = try store.press([.init(stationId: "Q1", day: "2026-12-01", photoId: "p9", stamp: Data([9]), photo: nil)],
                                    now: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(again, [])
        XCTAssertEqual(store.ledger.record("Q1")?.photoId, "p1")
        XCTAssertEqual(try Data(contentsOf: stampURL), Data([1, 2, 3]))

        // 読み直しても同じ
        let reopened = MichiStampStore(root: root)
        reopened.use(userId: "user-a")
        XCTAssertEqual(reopened.ledger, store.ledger)
        // 別の人には見えない
        reopened.use(userId: "user-b")
        XCTAssertTrue(reopened.ledger.isEmpty)

        // 写真を替える: 古い絵は消える
        try store.replaceImages("Q1", stamp: Data([7]), photo: nil, now: Date(timeIntervalSince1970: 300))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stampURL.path))
        XCTAssertEqual(try store.stampURL(XCTUnwrap(store.ledger.record("Q1"))).map { try Data(contentsOf: $0) }, Data([7]))

        // 外す: 絵も消える
        let replacedURL = try XCTUnwrap(store.stampURL(XCTUnwrap(store.ledger.record("Q1"))))
        try store.remove("Q1")
        XCTAssertNil(store.ledger.record("Q1"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: replacedURL.path))

        // 退会: その人の置き場ごと消える
        MichiStampStore.removeData(for: "user-a", root: root)
        let after = MichiStampStore(root: root)
        after.use(userId: "user-a")
        XCTAssertTrue(after.ledger.isEmpty)
    }

    /// 台帳が壊れていたら読めなかったと言い、上書きしない
    @MainActor
    func testStoreDoesNotOverwriteUnreadableLedger() throws {
        let root = try temporaryRoot()
        let store = MichiStampStore(root: root)
        store.use(userId: "user-a")
        try store.press([.init(stationId: "Q1", day: nil, photoId: nil, stamp: nil, photo: nil)])
        let dir = root.appendingPathComponent(OfflineTripStore.hex("user-a"), isDirectory: true)
        let ledgerURL = dir.appendingPathComponent(MichiStampStore.ledgerName)
        try Data("{".utf8).write(to: ledgerURL)
        store.reload()
        XCTAssertTrue(store.readFailed)
        XCTAssertThrowsError(try store.press([.init(stationId: "Q2", day: nil, photoId: nil, stamp: nil, photo: nil)]))
        XCTAssertEqual(try Data(contentsOf: ledgerURL), Data("{".utf8))
        // ログインしていなければ押せない
        store.use(userId: nil)
        XCTAssertThrowsError(try store.press([.init(stationId: "Q2", day: nil, photoId: nil, stamp: nil, photo: nil)]))
    }

    // MARK: - 確かめ役の指摘（2026-12-06）

    /// 「読めませんでした」だけの回は、投稿のあとには聞かない
    func testUnreadOnlyIsNotAskedAfterPost() {
        let unread = MichiStampFind(kind: .unread(candidates: [Self.narusawa]), box: .zero)
        XCTAssertFalse(MichiStampAsk.asksAfterPost([unread, unread]))
        XCTAssertTrue(MichiStampAsk.asksAfterPost([unread, read(Self.fujiyoshida)]))
        XCTAssertFalse(MichiStampAsk.asksAfterPost([]))
    }

    /// 下読み: スタンプらしい行（「道の駅」「駅」、駅の名前）が無ければ大きく読まない
    func testQuickPassDecidesWhetherToReadClosely() {
        XCTAssertFalse(MichiStampMatcher.worthReading([], stations: Self.stations))
        XCTAssertFalse(MichiStampMatcher.worthReading([Self.line("ぶどう狩り 1kg 1,200円")], stations: Self.stations))
        XCTAssertTrue(MichiStampMatcher.worthReading([Self.line("道の駅")], stations: Self.stations))
        XCTAssertTrue(MichiStampMatcher.worthReading([Self.line("駅スタンプ")], stations: Self.stations))
        XCTAssertTrue(MichiStampMatcher.worthReading([Self.line("なるさわ")], stations: Self.stations))
    }

    /// 画面の数は表にある駅だけ（表を作り直して消えた駅の記録は数えない）
    func testCountsOnlyStationsInTheTable() {
        var ledger = MichiStampLedger()
        ledger.press(MichiStampRecord(stationId: "Q1", day: nil, pressedAt: Date(timeIntervalSince1970: 1)))
        ledger.press(MichiStampRecord(stationId: "gone", day: nil, pressedAt: Date(timeIntervalSince1970: 2)))
        XCTAssertEqual(ledger.known(Self.stations).map(\.stationId), ["Q1"])
        XCTAssertEqual(ledger.prefectures(stations: Self.stations), ["山梨県"])
    }

    /// 「3 / 21」の区切りは細い空白（見出しとタイルでそろえる）。単位の後ろに空白を残さない
    func testCountTextSeparatorsAndUnit() {
        XCTAssertEqual(MichiStampText.count(12, 128), "12\u{2009}/\u{2009}128")
        XCTAssertEqual(MichiStampText.count(7, 1234), "7\u{2009}/\u{2009}1,234", "全国の数は桁を区切る")
        let withUnit = MichiStampText.countWithUnit(3, 21)
        XCTAssertTrue(withUnit.hasPrefix(MichiStampText.count(3, 21)))
        XCTAssertFalse(withUnit.hasSuffix(" "))
        XCTAssertTrue(MichiStampText.credit(listAsOf: nil).contains("国土交通省『道の駅』一覧"))
    }

    /// 全国の頁のタイルは、幅 375 の画面でも 44pt 以上。縦の中心どうしは 50pt
    @MainActor
    func testNationalTilesAreTappable() {
        XCTAssertGreaterThanOrEqual(MichiNationalPage.tileWidth(pageWidth: 375), 44)
        XCTAssertGreaterThanOrEqual(MichiNationalPage.tileHeight, 44)
        XCTAssertGreaterThanOrEqual(MichiNationalPage.tileHeight + MichiNationalPage.gap, 50)
        XCTAssertEqual(Set(MichiNationalPage.tiles.keys), Set(RegionList.prefectures), "タイルに無い県がある")
    }

    /// 押す動きをする枠は、見えないところから始める（出た一瞬に全部見えてから消える、ちらつきを出さない）
    @MainActor
    func testLandingStartsHidden() {
        XCTAssertEqual(MichiFrameCell.initialReveal(landingDelay: 0, hasRecord: true), 0)
        XCTAssertEqual(MichiFrameCell.initialReveal(landingDelay: nil, hasRecord: true), 1)
        XCTAssertEqual(MichiFrameCell.initialReveal(landingDelay: 0.2, hasRecord: false), 1)
    }

    private func item(_ id: Int, source: Int, _ find: MichiStampFind) -> MichiStampPromptCenter.Item {
        MichiStampPromptCenter.Item(id: id, source: source, find: find, stamp: nil, photo: nil, day: nil, photoId: nil, near: [])
    }

    /// 続けて投稿したら、同じ人の待ちはつないで1つにする（1回目を消さない）。同じ駅の2つ目は聞かない
    @MainActor
    func testPendingOffersAreMergedForTheSamePerson() {
        let center = MichiStampPromptCenter()
        center.noteUser("user-a")
        center.enqueue(.init(ownerId: "user-a", posted: true, items: [item(0, source: 0, read(Self.fujiyoshida))]))
        center.enqueue(.init(ownerId: "user-a", posted: true, items: [item(0, source: 0, read(Self.narusawa)),
                                                                     item(1, source: 1, read(Self.fujiyoshida))]))
        XCTAssertEqual(center.requests, 2)
        let offer = center.consume(for: "user-a")
        XCTAssertEqual(offer?.items.compactMap { $0.find.station?.id }, ["Q1", "Q2"])
        XCTAssertEqual(offer?.items.map(\.id), [0, 1])
        XCTAssertEqual(offer?.items.map(\.source), [0, 1], "2回目の写真の番号を付け直す")
        XCTAssertNil(center.consume(for: "user-a"), "1回だけ受け取る")
    }

    /// 人を替えたら待ちを捨てる。別の人の分は入れない
    @MainActor
    func testSwitchingPersonDropsPending() {
        let center = MichiStampPromptCenter()
        center.noteUser("user-a")
        center.enqueue(.init(ownerId: "user-a", posted: true, items: [item(0, source: 0, read(Self.fujiyoshida))]))
        center.noteUser("user-b")
        XCTAssertNil(center.consume(for: "user-a"))
        XCTAssertNil(center.consume(for: "user-b"))
        center.enqueue(.init(ownerId: "user-a", posted: true, items: [item(0, source: 0, read(Self.fujiyoshida))]))
        XCTAssertNil(center.consume(for: "user-b"), "前の人の写真を次の人に出した")
    }

    /// 「今回は押さない」を選んだ駅は、人ごとに端末に覚える（読み直しても残る・別の人には無い）
    @MainActor
    func testSkippedStationsAreRememberedPerPerson() throws {
        let root = try temporaryRoot()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "michi-\(UUID().uuidString)"))
        let store = MichiStampStore(root: root, defaults: defaults)
        store.use(userId: "user-a")
        store.skip(["Q1", "Q2"])
        let again = MichiStampStore(root: root, defaults: defaults)
        again.use(userId: "user-a")
        XCTAssertEqual(again.skipped, ["Q1", "Q2"])
        again.use(userId: "user-b")
        XCTAssertTrue(again.skipped.isEmpty)
        MichiStampStore.removeData(for: "user-a", root: root, defaults: defaults)
        again.use(userId: "user-a")
        XCTAssertTrue(again.skipped.isEmpty)
    }

    // MARK: - 読み取りの時間の上限（Mac run 2196）

    /// 読み終われば、その答え
    func testReadRunnerReturnsTheResult() async {
        // 混んだ Mac では `.background` の列が数秒動かないことがある（run 2201）。答えの受け渡しを見る試験なので、急ぐ列で
        let value = await MichiReadRunner.run(limit: 30, qos: .userInitiated) { _ in 42 }
        XCTAssertEqual(value, 42)
    }

    /// 上限を過ぎたら待たずに諦め（nil）、読んでいる頼みに取り消しを伝える。読み取りが終わらなくても、呼んだ側は止まらない。
    /// 2026-12-06 判断（Mac run 2200）: 混んだ Mac では、専用の列が動き出す前に上限が来て、読み取りそのものが
    /// 始まらないことがある（それも正しい動き）。取り消しを確かめるのは、読み取りが始まった回だけにする
    func testReadRunnerGivesUpAtTheLimit() async {
        final class Flag: @unchecked Sendable {
            let lock = NSLock()
            var started = false
            var cancelled = false
        }
        let flag = Flag()
        let start = Date()
        let value = await MichiReadRunner.run(limit: 0.5, qos: .userInitiated) { deadline -> Int? in
            // 取り消しの口を足してから「始まった」と記す（足す前に取り消されていれば、口はその場で呼ばれる）
            deadline.onCancel {
                flag.lock.withLock { flag.cancelled = true }
            }
            flag.lock.withLock { flag.started = true }
            Thread.sleep(forTimeInterval: 10)
            return 1
        }
        XCTAssertNil(value)
        // 上限は 0.5 秒。混んだ Mac でも、読み取りの終わり（10 秒）より十分に早く諦めていること
        XCTAssertLessThan(Date().timeIntervalSince(start), 5.0, "上限を過ぎても待っていた")
        let (started, cancelled) = flag.lock.withLock { (flag.started, flag.cancelled) }
        if started {
            XCTAssertTrue(cancelled, "読んでいる頼みを取り消していない")
        }
    }

    /// 上限は過ぎたかどうかを見られ、取り消しは1回だけ伝わる
    func testDeadline() {
        let over = MichiReadDeadline(seconds: -1)
        XCTAssertTrue(over.isOver)
        let open = MichiReadDeadline(seconds: 60)
        XCTAssertFalse(open.isOver)
        var calls = 0
        open.onCancel { calls += 1 }
        open.cancel()
        open.cancel()
        XCTAssertTrue(open.isOver)
        XCTAssertEqual(calls, 1)
        open.onCancel { calls += 1 }
        XCTAssertEqual(calls, 2, "取り消したあとに足した口はすぐ呼ぶ")

        // 後から足した口（読み取りの取り消し）を、先に足した口（呼んだ側への答え）より先に呼ぶ（run 2201）
        let ordered = MichiReadDeadline(seconds: 60)
        var order: [String] = []
        ordered.onCancel { order.append("answer") }
        ordered.onCancel { order.append("stopRead") }
        ordered.cancel()
        XCTAssertEqual(order, ["stopRead", "answer"])
    }

    // MARK: - 言葉の決まり

    /// 中黒で区切らない。「公式」「捨てる」「撮りどき」「台帳」を画面に出さない（CLAUDE.md・案の頁の決まり）
    func testWordingRules() {
        let station = Self.fujiyoshida
        let texts = [
            MichiStampText.section, MichiStampText.coverDetail, MichiStampText.disclaimer, MichiStampText.emptyHint,
            MichiStampText.credit(listAsOf: "令和8年9月4日"), MichiStampText.found(2), MichiStampText.askPress,
            MichiStampText.press, MichiStampText.skip, MichiStampText.reading, MichiStampText.readingNote,
            MichiStampText.unreadTitle, MichiStampText.unreadNote, MichiStampText.whichStation, MichiStampText.nearPhoto,
            MichiStampText.searchOther, MichiStampText.noClue, MichiStampText.pressedMany(2), MichiStampText.pressedOne(station),
            MichiStampText.unchanged, MichiStampText.saveFailed, MichiStampText.readFailed, MichiStampText.notFoundInPhoto,
            MichiStampText.dayPhotos, MichiStampText.replacePhoto, MichiStampText.fixStation, MichiStampText.removeStamp,
            MichiStampText.removeConfirm, MichiStampText.frameAccessibility(station, day: "2026-11-03"),
        ]
        for text in texts {
            XCTAssertFalse(text.contains("・") || text.contains("·"), text)
            for word in ["公式", "捨て", "撮りどき", "台帳"] { XCTAssertFalse(text.contains(word), "\(word): \(text)") }
        }
        // 文の中と知らせは「道の駅 富士吉田」、頁の中は「富士吉田」
        XCTAssertEqual(station.inText, "道の駅 富士吉田")
        XCTAssertTrue(MichiStampText.disclaimer.contains("関係ありません"))
    }
}
