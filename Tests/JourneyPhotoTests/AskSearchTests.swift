import XCTest
@testable import JourneyPhoto

/// 「AI に聞く」の探す所（`AskBrief`・`AskSearch`）。小さい見本の台帳（`Fixtures/ask-search-spots.json`・約200か所）で、
/// 質問の一覧（`Fixtures/ask-search-cases.json`）を機械で判定する。物差しは `AskSearchEval`
final class AskSearchTests: XCTestCase {

    static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")

    /// 索引の種類（seasons、times）と、詳細の文を両方持つ行
    static func fullRows() throws -> [OfficialSpot] {
        try JSONDecoder.api.decode([OfficialSpot].self, from: Data(contentsOf: fixtures.appendingPathComponent("ask-search-spots.json")))
    }

    /// 本物の索引と同じ形（文が無い行）。区分は県（海外は国）
    static func indexRows(_ full: [OfficialSpot]) -> [OfficialSpot] {
        full.map { s in
            var r = s
            r.summary = nil
            r.seasonalGuide = nil
            r.timeOfDayGuide = nil
            r.isIndexOnly = true
            r.shard = s.region?.country ?? s.region?.prefecture
            return r
        }
    }

    static func details(_ full: [OfficialSpot]) -> [String: OfficialSpot] {
        Dictionary(full.map { ($0.spotId, $0) }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: - 質問の一覧

    func testQuestionList() async throws {
        let full = try Self.fullRows()
        let eval = AskSearchEval(full: full)
        func load(_ name: String) throws -> [AskSearchEval.Case] {
            try JSONDecoder().decode([AskSearchEval.Case].self, from: Data(contentsOf: Self.fixtures.appendingPathComponent(name)))
        }
        // 取り分けて測った20問。落ちた2問を直すのに使ったので、2026-12-23 から調整用（取り分けの数には使わない）。
        // 見本の台帳に答えの所が無い14問は、手元の台帳の全部で流す（`AskSearchEvalTests`）
        let tuned = try load("ask-search-tuned.json")
        XCTAssertEqual(tuned.count, 20)
        let cases = try load("ask-search-cases.json") + tuned.filter { $0.sample == true }
        XCTAssertGreaterThanOrEqual(cases.count, 40, "質問は40問より多く")
        var pass = 0
        for c in cases {
            let here = c.here.map { Photo.Coords(lat: $0[0], lng: $0[1]) }
            let outs = await AskSearchEvalRunner.run(c.q, rows: Self.indexRows(full), details: Self.details(full), here: here)
            let bad = eval.failures(c, try XCTUnwrap(outs.last), previous: outs.dropLast().last?.ids ?? [])
            XCTAssertEqual(bad, [], c.q.joined(separator: " → "))
            if bad.isEmpty { pass += 1 }
        }
        print("探す力の一覧 \(pass)/\(cases.count)")
    }

    // MARK: - 読み取り

    private func conditions(_ q: String, past: [AskConditions.Past] = []) throws -> AskConditions {
        let rows = Self.indexRows(try Self.fullRows())
        return AskConditions.resolve(q, past: past, index: AskSpotIndex(rows), spots: rows)
    }

    /// 地名は語の切れ目で当てる（「パリ」をスパリゾートに、「富士山」を富士市に、「京都」を東京都に当てない）
    func testPlacesMatchWholeWords() throws {
        XCTAssertEqual(try conditions("パリで写真映えする所").place?.label, "パリ")
        XCTAssertNil(try conditions("スパリゾートハワイアンズに行きたい").place)
        XCTAssertNil(try conditions("富士山がきれいに見える所").place)
        XCTAssertEqual(try conditions("富士山がきれいに見える所").viewOf, "富士山")
        XCTAssertEqual(try conditions("東京都の庭園").place?.area, .prefectures(["東京都"]))
        XCTAssertEqual(try conditions("京都の庭園").place?.area, .prefectures(["京都府"]))
        XCTAssertNil(try conditions("棚田が見たい").place, "場所の無い質問を県に絞った")
        XCTAssertFalse(try conditions("ひまわり畑が見たい").near, "「ひまわり」の中の「まわり」を周りと読んだ")
    }

    /// 1つの質問から条件をいくつも読む
    func testReadsSeveralConditions() throws {
        let c = try conditions("雨の日に子どもと楽しめる金沢の観光スポット")
        XCTAssertEqual(c.place?.label, "金沢市")
        XCTAssertEqual(c.topics.map(\.id), ["indoor", "kids"])
        XCTAssertEqual(c.gaps, [])
        let d = try conditions("京都で人が少ない静かなお寺")
        XCTAssertEqual(d.subjects.map(\.id), ["temple"])
        XCTAssertTrue(d.gaps.contains(.crowd))
        XCTAssertEqual(try conditions("温泉と海が両方楽しめる所").keywords, [], "言い回しのかけらを探す言葉にした")
        XCTAssertEqual(Set(try conditions("温泉と海が両方楽しめる所").subjects.map(\.id)), ["onsen", "sea"])
    }

    /// 続きの質問: 条件を足す、地名を替える、前に出した所を外す、指す。別の話には引き継がない
    func testFollowUps() throws {
        let hakone = AskConditions.Past(question: "箱根で紅葉がきれいな所", spotIds: ["a", "b"])
        let kids = try conditions("子ども連れなら？", past: [hakone])
        XCTAssertEqual(kids.place?.label, "足柄下郡箱根町")
        XCTAssertEqual(kids.topics.map(\.id), ["koyo", "kids"])
        let other = try conditions("ほかには？", past: [hakone])
        XCTAssertEqual(other.excluded, ["a", "b"])
        XCTAssertEqual(other.subjects.map(\.id), ["koyo"])
        XCTAssertEqual(try conditions("2つ目の駐車場は？", past: [hakone]).only, ["b"])
        let osaka = try conditions("大阪なら？", past: [.init(question: "東京の美術館を教えて", spotIds: ["a"])])
        XCTAssertEqual(osaka.place?.area, .prefectures(["大阪府"]))
        XCTAssertEqual(osaka.subjects.map(\.id), ["artmuseum"])
        let closer = try conditions("もっと近い所は？", past: [.init(question: "兼六園の近くでほかに行く所", spotIds: ["a"])])
        XCTAssertEqual(closer.named, .around)
        XCTAssertFalse(closer.near, "兼六園からの近さなのに、現在地を使う")
        XCTAssertEqual(closer.radiusKm, AskSearch.aroundKm / 2)
        let fresh = try conditions("沖縄で海がきれいな所", past: [hakone])
        XCTAssertEqual(fresh.subjects.map(\.id), ["sea"], "別の話に前の条件を引き継いだ")
        XCTAssertEqual(fresh.place?.area, .prefectures(["沖縄県"]))
    }

    /// 前に出した所の近く、土地の名前、2つの名前、「おすすめのカメラ」
    func testNamesAndLands() throws {
        let past = [AskConditions.Past(question: "兵庫のお城", spotIds: ["a", "b"])]
        let near = try conditions("そこの近くの温泉は？", past: past)
        XCTAssertEqual(near.named, .around)
        XCTAssertEqual(near.spotIds, ["a", "b"])
        XCTAssertFalse(near.near)
        let shizuoka = [try AskSamples.spot("shuzenji", name: "修善寺", prefecture: "静岡県", city: "伊豆市", lat: 34.97, lng: 138.92),
                        try AskSamples.spot("jogasaki", name: "城ヶ崎海岸", prefecture: "静岡県", city: "伊東市", lat: 34.89, lng: 139.14),
                        try AskSamples.spot("miho", name: "三保", prefecture: "静岡県", city: "静岡市清水区", lat: 34.99, lng: 138.52)]
        XCTAssertEqual(AskBrief.now("伊豆のおすすめの所", spots: shizuoka, here: nil).picks.map(\.spot.name).sorted(), ["修善寺", "城ヶ崎海岸"])
        XCTAssertEqual(try conditions("兼六園と清水寺を比べて").spotIds.count, 2)
        XCTAssertFalse(AskBrief.wantsSpots("おすすめのカメラは？", try conditions("おすすめのカメラは？")))
    }

    /// 「動物園や水族館」はどちらか。両方の条件にして「動物園は無かった」と書かない。
    /// 両方に合う所が無いときは、合う所の少ない条件を残す
    func testEitherAndRareConditions() throws {
        func spot(_ slug: String, _ name: String, _ category: String, _ text: String = "町にあります。") throws -> OfficialSpot {
            try JSONDecoder.api.decode(OfficialSpot.self, from: Data("""
            {"spotId":"sp_\(slug)","slug":"\(slug)","name":"\(name)","category":"\(category)","stage":"published","summary":"\(text)","region":{"prefecture":"千葉県","city":"千葉市"}}
            """.utf8))
        }
        let rows = [try spot("zoo", "町の動物園", "動物園"), try spot("aqua", "海の水族館", "水族館"),
                    try spot("s1", "一の神社", "神社"), try spot("s2", "二の神社", "神社"), try spot("s3", "三の神社", "神社"),
                    try spot("ajisai", "花の寺", "寺社", "あじさいが咲く寺です。")]
        let both = AskBrief.now("千葉の動物園や水族館", spots: rows, here: nil)
        XCTAssertEqual(Set(both.picks.map(\.spot.name)), ["町の動物園", "海の水族館"])
        XCTAssertNil(both.about, "どちらかでよいのに、片方が無いと書いた")
        let rare = AskBrief.now("紫陽花と神社が一緒に撮れる所", spots: rows, here: nil)
        XCTAssertEqual(rare.picks.first?.spot.name, "花の寺")
        XCTAssertEqual(rare.relaxed, ["神社"])
    }

    // MARK: - 材料

    /// 情報に無いことは、無いと材料に書く。数字も可否も書かない
    func testAboutSaysWhatIsUnknown() async throws {
        let full = try Self.fullRows()
        let brief = await AskBrief.make("兼六園の料金と駐車場を教えて", spots: Self.indexRows(full), here: nil) { _, _ in full }
        XCTAssertEqual(brief.picks.map(\.spot.name), ["兼六園"])
        XCTAssertFalse(brief.wantsSpots, "料金を聞いただけの質問に、すすめる札を出す")
        XCTAssertEqual(brief.about, "料金、駐車場は、このアプリに公式の情報が無く分からない。公式サイトで確かめられる。")
        XCTAssertTrue(brief.userNote?.contains("料金、駐車場はアプリの情報に無い") ?? false)
        let sources = AskService.sources(text: "兼六園の料金と駐車場を教えて", brief: brief)
        XCTAssertEqual(sources.count, 2)
        guard case .help(let title, let body) = sources[0] else { return XCTFail("探した結果を渡していない") }
        XCTAssertEqual(title, "探した結果")
        XCTAssertEqual(body, brief.about)
        XCTAssertTrue(AskDevice.prompt("兼六園の料金", history: [], about: brief.about).contains("探した結果: " + AskGuard.dataOpen))
    }

    /// 材料の文は、どれも先に断る所（サーバーの見張りと同じ組）に当たらない。当たると、ふつうの質問が断られる
    func testAboutPassesTheGuard() throws {
        let picks = try Self.fullRows().prefix(3).map { AskLibrary.Pick(spot: $0) }
        func check(_ brief: AskBrief, _ parts: [String], line: UInt = #line) throws {
            let about = try XCTUnwrap(brief.about, "材料の文が無い", line: line)
            for part in parts { XCTAssertTrue(about.contains(part), "\(part) が無い: \(about)", line: line) }
            XCTAssertTrue(AskLibrary.passesGuard([about, "探した結果"]), about, line: line)
            XCTAssertLessThanOrEqual(about.count, 400, "サーバーは400字で切る", line: line)
        }
        for gaps in AskGap.allCases.map({ [$0] }) + [AskGap.allCases] {
            // 札が無い回
            var empty = AskBrief(wantsSpots: true, relaxed: ["夜"], missing: ["オオカミ"], leftPlace: "箱根町", noLocation: true)
            empty.conditions.gaps = gaps
            empty.conditions.topics = AskTopic.settings + AskTopic.wishes
            try check(empty, ["夜に合う所は", "「オオカミ」は", "箱根町には"])
            // 札がある回: 外した条件、一部だけに合う所、見立て
            var shown = AskBrief(wantsSpots: true, picks: picks, relaxed: ["夜"], partly: [picks[1].spot.spotId, picks[2].spot.spotId])
            shown.conditions.gaps = gaps
            shown.conditions.topics = AskTopic.settings + AskTopic.wishes
            try check(shown, ["夜を外して選んだ", "条件の一部だけに合う", "見立て"])
        }
    }

    // MARK: - 案内の文が届かなかったとき（[15]）

    /// 案内の文を読み切れていないのに「合う所はありませんでした」と言い切らない
    func testUnreadGuidesAreNotCountedAsNone() async throws {
        let full = try Self.fullRows(), rows = Self.indexRows(full), details = Self.details(full)
        // どの区分も届かない
        let none = await AskBrief.make("沖縄でひまわりが見たい", spots: rows, here: nil) { all, _ in all }
        XCTAssertTrue(none.picks.isEmpty)
        XCTAssertEqual(none.relaxed, [])
        XCTAssertEqual(none.missing, [])
        XCTAssertFalse(none.emptyReason.contains("ありません"), none.emptyReason)
        XCTAssertTrue(none.emptyReason.contains("まだ読み込み中の所があります"), none.emptyReason)
        XCTAssertFalse(none.about?.contains("情報に無い") ?? false, none.about ?? "")
        XCTAssertTrue(none.about?.contains("読み込めていない") ?? false, none.about ?? "")
        XCTAssertTrue(AskLibrary.passesGuard([try XCTUnwrap(none.about)]))
        // 季節の案内があることだけ分かる所は出すが、「紅葉を外した」とは言わない
        let koyo = await AskBrief.make("京都で紅葉がきれいな所", spots: rows, here: nil) { all, _ in all }
        XCTAssertFalse(koyo.picks.isEmpty)
        XCTAssertEqual(koyo.relaxed, [])
        XCTAssertFalse(koyo.userNote?.contains("外して選びました") ?? false, koyo.userNote ?? "")
        XCTAssertTrue(koyo.userNote?.contains("まだ読み込み中の所があります") ?? false, koyo.userNote ?? "")
        // 表に無い言葉と、見える相手も「情報に無い」と言わない
        for q in ["沖縄でハンモックがある所", "沖縄で軍艦島が見える所"] {
            let b = await AskBrief.make(q, spots: rows, here: nil) { all, _ in all }
            XCTAssertEqual(b.missing, [], q)
            XCTAssertFalse(b.about?.contains("出てこない") ?? false, q)
            XCTAssertTrue((b.userNote ?? b.emptyReason).contains("まだ読み込み中"), q)
        }
        // 引き継いだ地名も、読み切れていない間は外さない
        let kept = await AskBrief.make("ひまわりは？", past: [.init(question: "沖縄の海", spotIds: ["a"])], spots: rows, here: nil) { all, needed in
            all.map { $0.region?.prefecture == "沖縄県" ? $0 : details[$0.spotId].map($0.merged) ?? $0 }
        }
        XCTAssertNil(kept.leftPlace)
    }

    /// 引き継いだ地名の県を読み終えていれば、ほかの県が1つ届かなくても、今までどおり地名を外して選ぶ
    func testReadPlaceIsStillLeftWhenAnotherIsUnread() async throws {
        let full = try Self.fullRows(), rows = Self.indexRows(full), details = Self.details(full)
        for unread in ["沖縄県", "奈良県"] {
            let b = await AskBrief.make("海は？", past: [.init(question: "奈良のお寺", spotIds: ["a"])], spots: rows, here: nil) { all, _ in
                all.map { $0.region?.prefecture == unread ? $0 : details[$0.spotId].map($0.merged) ?? $0 }
            }
            XCTAssertTrue(b.unread.contains(unread), "\(b.unread)")
            if unread == "奈良県" {
                XCTAssertNil(b.leftPlace)
                XCTAssertTrue(b.incomplete)
            } else {
                XCTAssertEqual(b.leftPlace, "奈良県")
                XCTAssertFalse(b.picks.isEmpty)
                XCTAssertFalse(b.incomplete)
            }
        }
    }

    /// 読み終えて「条件の一部だけに合う」と分かった所は、ほかの区分が届かなくてもそう伝える。届かなかった区分の所は、確かめられないと伝える
    func testPartlyIsToldEvenWhenSomeGuidesAreUnread() async throws {
        // 両方に合う所を1か所だけにする（国営昭和記念公園の案内に温泉を足す）
        let full = try Self.fullRows().map { s in
            var s = s
            if s.name == "国営昭和記念公園" { s.summary = (s.summary ?? "") + "園内に温泉があります。" }
            return s
        }
        let rows = Self.indexRows(full), details = Self.details(full)
        func ask(_ unread: Set<String>) async -> AskBrief {
            await AskBrief.make("関東でひまわりと温泉", spots: rows, here: nil) { all, _ in
                all.map { unread.contains($0.region?.prefecture ?? "") ? $0 : details[$0.spotId].map($0.merged) ?? $0 }
            }
        }
        let read = await ask([])
        XCTAssertEqual(read.picks.count, 3)
        XCTAssertEqual(read.partly.count, 2)
        // 一部だけに合う2か所の県は読めている
        let away: String = try XCTUnwrap(["神奈川県", "群馬県", "栃木県", "茨城県"].first { p in !read.picks.contains { $0.spot.region?.prefecture == p } && rows.contains { $0.shard == p } })
        let some = await ask([away])
        XCTAssertTrue(some.incomplete)
        XCTAssertEqual(some.partly, read.partly)
        XCTAssertTrue(some.userNote?.contains("まだ読み込み中") ?? false)
        XCTAssertTrue(some.userNote?.contains("すべてに合う所は1か所で、残りは一部だけ合う所です") ?? false, some.userNote ?? "")
        XCTAssertTrue(some.about?.contains("条件の一部だけに合う") ?? false, some.about ?? "")
        // 種類（温泉）だけ分かっていて文の届いていない所は、一部だけとも、全部に合うとも言わない
        let others = Set(rows.compactMap(\.shard)).subtracting(["東京都"])
        let none = await ask(others)
        XCTAssertEqual(none.picks.first?.spot.name, "国営昭和記念公園")
        XCTAssertGreaterThan(none.picks.count, 1)
        XCTAssertEqual(none.partly, [])
        XCTAssertTrue(none.userNote?.contains("すべてに合うと分かっている所は1か所です") ?? false, none.userNote ?? "")
        XCTAssertTrue(none.about?.contains("すべての条件に合うかは確かめられていない") ?? false, none.about ?? "")
        XCTAssertTrue(AskLibrary.passesGuard([try XCTUnwrap(none.about)]))
    }

    /// 端末の AI の道具も、読み切れていない回に「ありませんでした」と返さない
    func testToolLineForUnreadGuides() async throws {
        let full = try Self.fullRows(), rows = Self.indexRows(full), details = Self.details(full)
        let unread = await AskBrief.make("沖縄でひまわりが見たい", spots: rows, here: nil) { all, _ in all }
        XCTAssertTrue(unread.picks.isEmpty && unread.incomplete)
        let line = AskLibrary.spotLines(unread)
        XCTAssertFalse(line.contains("ありませんでした"), line)
        XCTAssertTrue(line.contains("分からない"), line)
        let read = await AskBrief.make("沖縄でひまわりが見たい", spots: rows, here: nil) { all, _ in all.map { details[$0.spotId].map($0.merged) ?? $0 } }
        XCTAssertEqual(AskLibrary.spotLines(read), "合う観光スポットはありませんでした。")
    }

    /// 読み終えた回、種類や季節だけで決まる条件の回は、今までどおり「無い」と言う
    func testReadGuidesStillSayNone() async throws {
        let full = try Self.fullRows(), rows = Self.indexRows(full), details = Self.details(full)
        let read = await AskBrief.make("沖縄でひまわりが見たい", spots: rows, here: nil) { all, _ in all.map { details[$0.spotId].map($0.merged) ?? $0 } }
        XCTAssertEqual(read.relaxed, ["ひまわり"])
        XCTAssertTrue(read.emptyReason.contains("ありませんでした"), read.emptyReason)
        let falls = await AskBrief.make("沖縄で滝が見たい", spots: rows, here: nil) { all, _ in all }
        XCTAssertEqual(falls.relaxed, ["滝"], "索引の種類で分かることまで、読み込み中と言った")
        // 全部に合う所が選べた回は、ほかの区分が届いていなくても何も言わない
        let temples = await AskBrief.make("京都のお寺", spots: rows, here: nil) { all, _ in all }
        XCTAssertFalse(temples.picks.isEmpty)
        XCTAssertNil(temples.userNote)
    }

    /// 案内の文は台帳の字のまま、質問に効く文を短く
    func testNotesQuoteTheLedger() async throws {
        let full = try Self.fullRows()
        let brief = await AskBrief.make("東北の桜の名所", spots: Self.indexRows(full), here: nil) { _, _ in full }
        XCTAssertFalse(brief.notes.isEmpty)
        let byId = Self.details(full)
        for (id, note) in brief.notes {
            XCTAssertLessThanOrEqual(note.count, AskBrief.noteLimit)
            let quoted = note.hasSuffix("…") ? String(note.dropLast()) : note
            XCTAssertTrue(AskSearch.texts(try XCTUnwrap(byId[id])).contains { $0.contains(quoted) }, "台帳に無い文を作った: \(note)")
        }
    }

    /// 詳細は要る区分だけ頼む。種類で分かる質問で国内の全部を読まない
    func testNeedsOnlyRelevantShards() throws {
        let rows = Self.indexRows(try Self.fullRows())
        func shards(_ q: String) throws -> Set<String> {
            Set(AskSearch.needs(rows, try conditions(q), here: nil).compactMap(\.shard))
        }
        XCTAssertEqual(try shards("京都のお寺"), ["京都府"])
        XCTAssertLessThanOrEqual(try shards("滝が見られる所").count, AskLibrary.maxSpots)
        XCTAssertGreaterThan(try shards("ひまわりが見られる所").count, 20, "文にしか無い言葉は、国内を広く読む")
        XCTAssertFalse(try shards("ひまわりが見られる所").contains("フランス"), "国内の質問で海外の区分を読んだ")
    }
}

/// 探した結果を、手順（`AskEngine`）が AI と画面に渡す所
@MainActor
final class AskSearchEngineTests: XCTestCase {

    private final class Seen: @unchecked Sendable {
        var needsLocation: [Bool] = []
        var briefs: [AskBrief] = []
        var needed: [[OfficialSpot]] = []
    }

    private func setUpEngine(signedIn: Bool = true) throws -> (AskEngine, AskEngine.Backend, Seen, [OfficialSpot]) {
        let full = try AskSearchTests.fullRows()
        let rows = AskSearchTests.indexRows(full), details = AskSearchTests.details(full)
        AskSpotIndexCache.reset()
        _ = AskSpotIndexCache.index(for: rows)
        let seen = Seen()
        let usage = AskUsage(tier: "pro", kind: "ask", day: .init(used: 1, limit: 20, remaining: 19),
                             month: .init(used: 1, limit: 300, remaining: 299), serverAllowed: true)
        var b = AskEngine.Backend(
            signedIn: { signedIn }, offline: { false }, deviceAI: { false },
            library: { near in
                seen.needsLocation.append(near)
                return AskLibrary(spots: rows, photos: [])
            },
            reserve: { _, _ in usage },
            serverAsk: { _, _, brief in
                seen.briefs.append(brief)
                return .init(answer: "見つかった所から選びました。", general: false)
            },
            deviceAsk: { _, _, _ in nil }, details: { $0 }, userId: { "u1" })
        b.enrich = { all, needed in
            seen.needed.append(needed)
            let shards = Set(needed.compactMap(\.shard))
            return all.map { r in r.shard.map(shards.contains) == true ? details[r.spotId].map(r.merged) ?? r : r }
        }
        let e = AskEngine(history: AskHistoryStore(defaults: UserDefaults(suiteName: "AskSearchEngineTests.\(UUID().uuidString)")!))
        return (e, b, seen, full)
    }

    private func names(_ e: AskEngine, _ full: [OfficialSpot]) -> [String] {
        let byId = AskSearchTests.details(full)
        return (e.thread.last?.answer.spotIds ?? []).compactMap { byId[$0]?.name }
    }

    /// AI に渡す行と画面の札は同じ。続きの質問は、前の条件と前に出した所を引き継ぐ
    func testServerGetsTheSameSpotsAndFollowUpsCarryOver() async throws {
        let (e, b, seen, full) = try setUpEngine()
        await e.start("京都のおすすめの観光スポット", backend: b)
        let first = names(e, full)
        XCTAssertFalse(first.isEmpty)
        XCTAssertEqual(seen.briefs.last?.picks.map(\.spot.name), first)
        XCTAssertFalse(seen.briefs.last?.notes.isEmpty ?? true, "案内の文を渡していない（索引の行のまま）")
        await e.followUp("ほかには？", backend: b)
        let second = names(e, full)
        XCTAssertFalse(second.isEmpty)
        XCTAssertTrue(Set(first).isDisjoint(with: second), "前と同じ所を出した")
        XCTAssertTrue(e.thread.last?.answer.chips.contains("京都府") ?? false, "前の地名を引き継いだことが札で分からない")
    }

    /// 名前の書かれた所の近くを聞かれただけなら、現在地の許可を聞かない
    func testNamedPlaceDoesNotAskForLocation() async throws {
        let (e, b, seen, full) = try setUpEngine()
        await e.start("兼六園の近くでほかに行く所", backend: b)
        XCTAssertEqual(seen.needsLocation, [false])
        XCTAssertFalse(names(e, full).contains("兼六園"))
        XCTAssertTrue(e.thread.last?.answer.distances.isEmpty ?? false, "兼六園からの距離を、現在地からの距離として出した")
        await e.start("近くで夕日がきれいな所は？", backend: b)
        XCTAssertEqual(seen.needsLocation.last, true)
        XCTAssertEqual(e.thread.last?.answer.note, AskText.noLocationLine)
    }

    /// 料金のように情報に無いことは、AI への材料と画面の1行の両方で無いと言う
    func testUnknownFactsAreToldToTheModelAndThePerson() async throws {
        let (e, b, seen, _) = try setUpEngine()
        await e.start("兼六園の料金を教えて", backend: b)
        XCTAssertTrue(seen.briefs.last?.about?.contains("料金は、このアプリに公式の情報が無く分からない") ?? false)
        XCTAssertTrue(e.thread.last?.answer.note?.contains("料金はアプリの情報に無い") ?? false)
        let (signedOut, b2, _, _) = try setUpEngine(signedIn: false)
        await signedOut.start("無料で入れる美術館を教えて", backend: b2)
        let note = signedOut.thread.last?.answer.note ?? ""
        XCTAssertTrue(note.hasPrefix(AskText.signedOutLine))
        XCTAssertTrue(note.contains("料金は観光スポットの情報に無い"), note)
    }

    /// 使い方の質問では探さない（詳細も読まない）
    func testHowToDoesNotSearch() async throws {
        let (e, b, seen, _) = try setUpEngine()
        await e.start("ストーリーに曲を付けるには", backend: b)
        XCTAssertTrue(seen.needed.isEmpty)
        XCTAssertTrue(e.thread.last?.answer.spotIds.isEmpty ?? false)
    }

    /// 案内の文が届かなかった回の画面。「合う観光スポットがありません」と言わず、もう一度聞けることを伝える
    func testUnreadGuidesOnTheScreen() async throws {
        for offline in [false, true] {
            let (e, made, _, _) = try setUpEngine(signedIn: offline)
            var b = made
            b.enrich = { all, _ in all }
            b.offline = { offline }
            await e.start("沖縄でひまわりが見たい", backend: b)
            let a = try XCTUnwrap(e.thread.last?.answer)
            XCTAssertTrue(a.spotIds.isEmpty)
            XCTAssertFalse(a.text.contains("ありません"), a.text)
            XCTAssertNotEqual(a.state, .empty, "見出しで「合う観光スポットがありません」と言う")
            XCTAssertNil(a.relaxedQuery, "条件のせいで無かったように、言い替えを出した")
            if offline { XCTAssertTrue(a.text.contains("圏外"), a.text) } else { XCTAssertTrue(a.text.contains("もう一度聞いてください"), a.text) }
        }
    }

    /// 案内の文を読み切れなかった AI の答えは、控えに残さない（もう一度聞いたとき、同じ答えを出さない）
    func testUnreadAnswersAreNotKept() async throws {
        let (e, made, seen, _) = try setUpEngine()
        var b = made
        b.enrich = { all, _ in all }
        await e.start("京都で紅葉がきれいな所", backend: b)
        let a = try XCTUnwrap(e.thread.last?.answer)
        XCTAssertTrue(a.usedAI)
        XCTAssertFalse(a.spotIds.isEmpty)
        XCTAssertTrue(a.note?.contains("まだ読み込み中の所があります") ?? false, a.note ?? "")
        XCTAssertTrue(seen.briefs.last?.about?.contains("読み込めていない") ?? false)
        XCTAssertEqual(AskEngine.keepable(e.thread).count, 0)
        await e.start("京都で紅葉がきれいな所", backend: made)
        XCTAssertEqual(seen.briefs.count, 2, "聞き直しても、読み切れなかった答えを出した")
        XCTAssertEqual(AskEngine.keepable(e.thread).count, 1)
    }

    /// 案内の文を読み切れず札も無い回は、AI に聞かず、回数も使わない（すぐ聞き直しても減らない）。読めてから聞けば AI が答える
    func testUnreadWithoutCardsDoesNotSpendAnAsk() async throws {
        for device in [false, true] {
            let (e, made, seen, _) = try setUpEngine()
            let spent = Counter()
            var b = made
            b.deviceAI = { device }
            b.deviceAsk = { _, _, _ in
                await spent.add("device")
                return .init(text: "合う所はありませんでした。", general: false, picks: [], photoIds: [], sources: [])
            }
            let reserve = made.reserve
            b.reserve = { kind, via in
                await spent.add("reserve")
                return try await reserve(kind, via)
            }
            let enrich = b.enrich
            b.enrich = { all, _ in all }
            for _ in 0..<2 {
                await e.start("沖縄でひまわりが見たい", backend: b)
                XCTAssertTrue(e.thread.last?.answer.text.contains("まだ読み込み中") ?? false)
            }
            var names = await spent.names
            XCTAssertEqual(names, [])
            XCTAssertTrue(seen.briefs.isEmpty)
            // 札が出せる回は、読み切れていなくても AI に聞く
            await e.start("京都で紅葉がきれいな所", backend: b)
            names = await spent.names
            XCTAssertTrue(names.contains("reserve"))
            // 読み終えて「無い」と分かった回も、今までどおり
            let before = names.count
            b.enrich = enrich
            await e.start("沖縄でひまわりが見たい", backend: b)
            names = await spent.names
            XCTAssertGreaterThan(names.count, before)
        }
    }

    private actor Counter {
        private(set) var names: [String] = []
        func add(_ name: String) { names.append(name) }
    }

    /// 現在地が無い、週の見頃を聞いた、の1行が先に入る回でも、読み切れなかったことを画面に出す
    func testUnreadIsToldNextToOtherNotes() async throws {
        let cases = [("京都で紅葉が見頃の所は？", AskText.weeklyLine), ("近くで紅葉がきれいな所", AskText.noLocationLine)]
        for (question, line) in cases {
            let (e, made, _, _) = try setUpEngine()
            var b = made
            b.enrich = { all, _ in all }
            await e.start(question, backend: b)
            let a = try XCTUnwrap(e.thread.last?.answer)
            XCTAssertTrue(a.usedAI && !a.spotIds.isEmpty, question)
            XCTAssertEqual(a.note, line + "\n" + AskText.stillLoadingLine, question)
            // 読み切れた回は、今までどおり1行だけ
            await e.start(question, backend: made)
            XCTAssertEqual(e.thread.last?.answer.note, line, question)
        }
    }
}
