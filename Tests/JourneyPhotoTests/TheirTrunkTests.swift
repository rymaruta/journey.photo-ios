import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import JourneyPhoto

/// 人のトランク（2026-10-18・板 TheirTrunk・TheirInside・ProfileTrunk・TrunkPrivacy）:
/// 読み方・404 の扱い・地名の無いラベルの描き方・見せる設定と乗車券の送り方・写真の引き方
final class TheirTrunkTests: XCTestCase {

    private var session: URLSession!

    override func setUp() {
        super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        StubProtocol.reset()
    }

    override func tearDown() {
        StubProtocol.reset()
        super.tearDown()
    }

    private func service() -> TrunkService {
        TrunkService(api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                    tokenProvider: StubTokenProvider(token: "t"), session: session))
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder.api.decode(T.self, from: Data(json.utf8))
    }

    /// サーバーの `readTheirTrunk` の形（確かめたラベル・伏せた形のラベル・会員証・乗車券）
    private static let full = #"""
    { "userId": "u-1", "model": "starchart",
      "stuck": [
        { "id": "s2", "kind": "season", "place": { "name": "京都", "latin": "Kyoto", "country": "日本" },
          "season": "spring", "seed": 41207, "at": "2026-04-03", "where": { "location": "京都" } },
        { "id": "s1", "kind": "timeslot", "seed": 77031, "foil": true, "pos": { "x": 0.4, "y": 0.5, "rot": 6 },
          "place": { "name": "" }, "where": null },
        { "id": "s0", "kind": "milestone", "seed": 1001, "place": { "name": "" }, "where": null }
      ],
      "equipped": { "handle": "handle.7", "lock": "nope", "pins": ["pin.1", "pin.1"], "patches": [] },
      "posts": 42,
      "inside": { "badges": { "first": { "tier": 1, "at": "2026-01-01" }, "night": { "tier": 2 } },
                  "card": { "pro": true },
                  "ticket": { "photoId": "p-9", "note": "霧の朝", "origin": "", "destination": "海",
                              "face": 3, "showsFrom": true } } }
    """#

    // MARK: 読み方

    func testDecodesTheirTrunk() throws {
        let trunk = try decode(TheirTrunk.self, Self.full)
        XCTAssertEqual(trunk.userId, "u-1")
        XCTAssertEqual(trunk.model, .starchart)
        XCTAssertEqual(trunk.stuck.map(\.id), ["s2", "s1", "s0"], "返答の中の番号で並ぶ")
        XCTAssertEqual(trunk.posts, 42)
        XCTAssertEqual(trunk.places, ["s2": "京都"], "写真を引けるのは where のあるラベルだけ")
        XCTAssertEqual(trunk.stuck[1].pos, TrunkPos(x: 0.4, y: 0.5, rot: 6), "置き場は伏せた形でも残る")
        XCTAssertTrue(trunk.stuck[1].foil)
        XCTAssertEqual(trunk.equipped.handle, "handle.7")
        XCTAssertNil(trunk.equipped.lock, "台帳に無い部品は落とす")
        XCTAssertEqual(trunk.equipped.pins, ["pin.1"], "同じ部品の二重は落とす")
        XCTAssertEqual(trunk.badges.byKey.keys.sorted(), ["first", "night"])
        XCTAssertEqual(trunk.card, TheirTrunk.Card(pro: true))
        XCTAssertTrue(trunk.showsCard)
        XCTAssertEqual(trunk.ticket, TrunkTicket(photoId: "p-9", note: "霧の朝", origin: "", destination: "海", face: 3,
                                                  showsFrom: true))
    }

    /// 形の違う応答（stuck が無い）は投げる。項目の欠け・型違いは投げない
    func testShapeGuardsAndLenience() throws {
        XCTAssertThrowsError(try decode(TheirTrunk.self, #"{"model":"leather"}"#))
        let thin = try decode(TheirTrunk.self, #"{"stuck":[{"id":"s0"},{"id":"s1","kind":"place","seed":3,"place":{"name":""}}],"inside":{"card":null,"ticket":{"photoId":"a b"}}}"#)
        XCTAssertEqual(thin.model, .leather)
        XCTAssertEqual(thin.stuck.map(\.id), ["s1"], "種の無いラベルは描けないので落とす")
        XCTAssertNil(thin.card)
        XCTAssertFalse(thin.showsCard)
        XCTAssertNil(thin.ticket, "写真の id の形でない乗車券は読まない")
        XCTAssertNil(thin.posts)
        XCTAssertTrue(thin.badges.isEmpty)
    }

    /// 地名の空のラベルに where だけ来ても写真は引かない（地名なしの形に揃える）
    func testWhereWithoutPlaceNameIsIgnored() throws {
        let trunk = try decode(TheirTrunk.self, #"{"stuck":[{"id":"s0","kind":"place","seed":1,"place":{"name":""},"where":{"location":"京都"}}]}"#)
        XCTAssertTrue(trunk.places.isEmpty)
        XCTAssertNil(trunk.place(of: trunk.stuck[0]))
    }

    /// Pro でなくなった会員証は内ポケットに入れない（自分のトランクと同じ決まり）
    func testCardFollowsTheSameRuleAsMine() throws {
        let lapsed = try decode(TheirTrunk.self, #"{"stuck":[],"inside":{"card":{"pro":false}}}"#)
        XCTAssertNotNil(lapsed.card)
        XCTAssertFalse(lapsed.showsCard)
    }

    /// 自分の口（`GET /user/trunk`）の見せる設定とわたしの乗車券。古いサーバーは見せる・乗車券なし
    func testStateReadsShowTrunkAndTicket() throws {
        // いまの本番の形（`showTrunk`・`ticket` の欄が無い）: 対応していない・見せていない・乗車券なし
        let on = try decode(TrunkState.self, #"{"pocket":[],"stuck":[]}"#)
        XCTAssertFalse(on.supportsSharing)
        XCTAssertFalse(on.showTrunk)
        XCTAssertFalse(on.sharedWithOthers)
        XCTAssertNil(on.ticket)
        let shared = try decode(TrunkState.self, #"{"pocket":[],"stuck":[],"showTrunk":true,"ticket":null}"#)
        XCTAssertTrue(shared.supportsSharing)
        XCTAssertTrue(shared.sharedWithOthers)
        XCTAssertTrue(shared.copy(coins: 1).supportsSharing, "書き込みの写しで対応の印が落ちる")
        let off = try decode(TrunkState.self, #"{"pocket":[],"stuck":[],"showTrunk":false,"ticket":{"photoId":"p1","note":"x"}}"#)
        XCTAssertFalse(off.showTrunk)
        XCTAssertEqual(off.ticket?.photoId, "p1")
        XCTAssertEqual(off.ticket?.showsFrom, true)
        // 書き込みの応答に引き継いでも消えない
        XCTAssertFalse(off.copy(coins: 3).showTrunk)
        XCTAssertEqual(off.keepingPosts(from: on).ticket?.photoId, "p1")
    }

    // MARK: 404 の扱い（理由は区別しない）

    func testNotFoundIsHiddenWithoutReason() async throws {
        StubProtocol.respond(status: 404, body: #"{"error":"見つかりません","code":"notFound"}"#)
        let result = try await service().theirs("u-1")
        XCTAssertNil(result)
        XCTAssertEqual(StubProtocol.requests, ["GET /users/u-1/trunk"])
        // 道の無い 404（本文なし・古いサーバー）も同じ
        StubProtocol.respond(status: 404, body: "")
        let old = try await service().theirs("u-1")
        XCTAssertNil(old)
    }

    func testReadsTheirTrunk() async throws {
        StubProtocol.respond(status: 200, body: Self.full)
        let trunk = try await service().theirs("u-1")
        XCTAssertEqual(trunk?.stuck.count, 3)
        XCTAssertEqual(StubProtocol.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer t")
    }

    /// 人の id の形でない値は要求を出さずに nil（サーバーも 404 にする形）
    func testInvalidUserIdSendsNothing() async throws {
        let result = try await service().theirs("../user/trunk")
        XCTAssertNil(result)
        XCTAssertEqual(StubProtocol.requestCount, 0)
    }

    /// 500・圏外は投げる（「見せていない」と混ぜない）
    func testServerErrorIsNotHidden() async {
        StubProtocol.respond(status: 500, body: #"{"error":"x"}"#)
        do {
            _ = try await service().theirs("u-1")
            XCTFail("500 を見せない扱いにした")
        } catch {}
    }

    @MainActor
    func testModelPhases() async {
        let model = TheirTrunkModel(preview: false, entry: TrunkEntryStore())
        StubProtocol.respond(status: 404, body: #"{"error":"x","code":"notFound"}"#)
        await model.load(userId: "u-1", service: service(), signedIn: true, offline: false)
        XCTAssertEqual(model.phase, .hidden)
        XCTAssertFalse(model.showsOnProfile(blocked: false), "404 は段ごと出さない")

        StubProtocol.respond(status: 200, body: Self.full)
        await model.load(userId: "u-1", service: service(), signedIn: true, offline: false)
        XCTAssertEqual(model.phase, .loaded)
        XCTAssertTrue(model.showsOnProfile(blocked: false))
        XCTAssertFalse(model.showsOnProfile(blocked: true), "ブロックの関係でも段を出す")

        // 読み直しの失敗では、読めた中身を消さない
        StubProtocol.respond(status: 500, body: #"{"error":"x"}"#)
        await model.load(userId: "u-1", service: service(), signedIn: true, offline: false)
        XCTAssertTrue(model.showsOnProfile(blocked: false))

        // 人が替わったら前の人の中身を出さない。初回の失敗は「失敗」
        await model.load(userId: "u-2", service: service(), signedIn: true, offline: false)
        XCTAssertNil(model.trunk)
        if case .failed = model.phase {} else { XCTFail("失敗の形になっていない: \(model.phase)") }

        // ログインしていなければ読まない
        let before = StubProtocol.requestCount
        await model.load(userId: "u-3", service: service(), signedIn: false, offline: false)
        XCTAssertEqual(model.phase, .hidden)
        XCTAssertEqual(StubProtocol.requestCount, before)
    }

    @MainActor
    func testPreviewSendsNothing() async {
        let model = TheirTrunkModel(preview: true)
        await model.load(userId: "u-1", service: service(), signedIn: true, offline: false)
        XCTAssertEqual(StubProtocol.requestCount, 0, "見本はサーバーに何も送らない")
        let sealed = model.trunk?.stuck.filter(TrunkLabelDesign.isSealed) ?? []
        XCTAssertEqual(sealed.count, 2, "見本に地名の無いラベルが無い")
        XCTAssertTrue(sealed.allSatisfy { model.trunk?.place(of: $0) == nil })
        XCTAssertNil(PreviewSession.theirTrunkSample ? "効いている" : nil, "テストで見本が効いている")
    }

    // MARK: 地名の無いラベルの描き方

    private func sealed(_ kind: TrunkLabel.Kind, seed: Int = 77031) -> TrunkLabel {
        TrunkLabel(id: "s1", photoId: "s1", kind: kind, place: .init(name: "", latin: nil, country: nil), seed: seed, at: "")
    }

    /// 季節・時刻・節目・土地のどれでも、値が無くても専用の図案で描ける（土地の色に落ちない・空にならない）
    func testSealedLabelsHaveTheirOwnDesign() {
        let expected: [TrunkLabel.Kind: TrunkLabelArt] = [.place: .postmark, .season: .branch, .timeslot: .dial,
                                                          .milestone: .rosette]
        for (kind, art) in expected {
            for seed in [1, 2, 77031, 999_999] {
                let label = sealed(kind, seed: seed)
                XCTAssertTrue(TrunkLabelDesign.isSealed(label))
                XCTAssertEqual(TrunkLabelDesign.theme(label).palette, "journey", "\(kind)")
                let spec = TrunkLabelDesign.spec(for: label)
                XCTAssertEqual(spec.art, art, "\(kind) の図案")
                let palette = TrunkLabelDesign.palettes["journey"]!
                XCTAssertTrue(palette.contains { TrunkRGBA($0.bg) == spec.bg }, "\(kind) の色が専用の組でない")
                // 刷りの字はあるが、値（季節・時刻・節目・地名）を言わない
                for text in [spec.t1, spec.t2, spec.t3] { XCTAssertFalse(text.isEmpty, "\(kind) に空の行") }
                for word in ["SPRING", "SUMMER", "AUTUMN", "WINTER", "DAWN", "SUNSET", "NIGHT", "FIRST", "TEN", "NEW COUNTRY"] {
                    XCTAssertFalse([spec.t1, spec.t2, spec.t3].contains(word), "\(kind) が値 \(word) を刷っている")
                }
                XCTAssertFalse(TrunkArtwork.strokes(art).isEmpty)
                // 描く寸法も崩れない
                let layout = TrunkLabelLayout(w: 100, h: 66, spec: spec)
                XCTAssertGreaterThan(layout.t2Size, 3)
                XCTAssertGreaterThan(layout.artHeight, 10)
            }
        }
        XCTAssertEqual(TrunkLabelDesign.caption(sealed(.timeslot)), L("旅の記録", "Travel log"))
        // 箔押しは箔の色のまま
        let foil = TrunkLabel(id: "s1", photoId: "s1", kind: .season, place: .init(name: "", latin: nil, country: nil),
                              seed: 5, at: "", foil: true)
        XCTAssertTrue(TrunkLabelDesign.spec(for: foil).foil)
    }

    /// 値のあるラベル・地名のあるラベルは今までどおり（本人の画面の絵を変えない）
    func testOrdinaryLabelsAreUnchanged() {
        let kyoto = TrunkLabel(id: "a", photoId: "a", kind: .season, place: .init(name: "京都", latin: "Kyoto", country: "日本"),
                               season: .spring, seed: 41_207, at: "2026-04-03T09:00:00Z")
        XCTAssertFalse(TrunkLabelDesign.isSealed(kyoto))
        XCTAssertEqual(TrunkLabelDesign.theme(kyoto).palette, "spring")
        let ten = TrunkLabel(id: "b", photoId: "b", kind: .milestone, place: .init(name: "", latin: nil, country: nil),
                             milestone: .posts10, seed: 10_010, at: "2025-05-05T10:00:00Z")
        XCTAssertFalse(TrunkLabelDesign.isSealed(ten), "地名の無い節目でも値があれば節目の絵")
        XCTAssertEqual(TrunkLabelDesign.theme(ten).art, "count")
        // 地名だけ伏せて季節が残る形はサーバーは返さないが、来ても季節の絵
        let springOnly = TrunkLabel(id: "c", photoId: "c", kind: .season, place: .init(name: "", latin: nil, country: nil),
                                    season: .spring, seed: 3, at: "")
        XCTAssertEqual(TrunkLabelDesign.theme(springOnly).palette, "spring")
    }

    /// シートの言葉: 地名の無いラベルに「非公開」の類を出さない・写真の数は読めてから
    func testSheetWordingNeverRevealsWhy() {
        let subtitle = TheirTrunkText.sheetSubtitle(place: nil, owner: "丸田", count: nil)
        for word in ["非公開", "伏せ", "隠", "見せていない", "private", "hidden"] {
            XCTAssertFalse(subtitle.contains(word))
            XCTAssertFalse(TheirTrunkText.labelAccessibility(sealed(.place), place: nil).contains(word))
            XCTAssertFalse(TheirTrunkText.hiddenTitle.contains(word))
        }
        XCTAssertEqual(TheirTrunkText.sheetSubtitle(place: "京都", owner: "丸田", count: 3),
                       L("丸田さんが京都で撮った写真\u{2002}3枚", "Photos 丸田 took in 京都 · 3"))
        XCTAssertFalse(TheirTrunkText.sheetSubtitle(place: "京都", owner: "丸田", count: nil).contains("0"),
                       "読み込み中に 0 枚と言う")
        XCTAssertEqual(TheirTrunkText.owner("  "), L("この人", "This person"))
    }

    // MARK: 写真の引き方

    private func photos(_ locations: [String?]) throws -> [Photo] {
        let rows = locations.enumerated().map { i, loc in
            loc.map { #"{"id":"p\#(i)","src":"https://x/\#(i).jpg","location":"\#($0)"}"# } ?? #"{"id":"p\#(i)","src":"https://x/\#(i).jpg"}"#
        }
        return try decode([Photo].self, "[" + rows.joined(separator: ",") + "]")
    }

    func testDefaultSelectionPrefersALabelWithPhotos() throws {
        let trunk = try decode(TheirTrunk.self, #"{"stuck":[{"id":"s1","kind":"place","seed":1,"place":{"name":""}},{"id":"s0","kind":"place","seed":2,"place":{"name":"パリ"},"where":{"location":"パリ"}}]}"#)
        XCTAssertEqual(TheirTrunkText.defaultSelection(trunk, drawn: trunk.stuck), "s0")
        let none = try decode(TheirTrunk.self, #"{"stuck":[]}"#)
        XCTAssertNil(TheirTrunkText.defaultSelection(none, drawn: []))
    }

    /// 押せる所は縮めて置いても 44pt を割らない（板の max(44, w*0.8)）
    func testHitTargetsStay44AfterScaling() {
        let p = TrunkSlots.Placed(label: sealed(.place), x: 100, y: 50, w: 40, h: 30, rot: 8, age: 0)
        for k in [1.0, 0.86, 0.6] {
            let f = TheirTrunkText.hitFrame(p, scale: k)
            XCTAssertGreaterThanOrEqual(f.w * k, 44 - 0.001)
            XCTAssertGreaterThanOrEqual(f.h * k, 44 - 0.001)
            XCTAssertEqual(f.x + f.w / 2, 120, accuracy: 0.001, "真ん中がラベルとずれる")
            XCTAssertEqual(f.y + f.h / 2, 50 + TrunkLooks.bodyTop + 15, accuracy: 0.001)
        }
        let ring = TheirTrunkText.ringFrame(p)
        XCTAssertEqual(ring, TheirTrunkText.Frame(x: 95, y: 50 + TrunkLooks.bodyTop - 5, w: 50, h: 40, rot: 8))
    }

    // MARK: 中身（人の版）

    func testTheirInsideContents() throws {
        let trunk = try decode(TheirTrunk.self, Self.full)
        let contents = TrunkInsideContents(theirs: trunk, name: "丸田")
        XCTAssertTrue(contents.isTheirs)
        XCTAssertEqual(contents.ticketCount, 1, "乗車券はこの人の1枚だけ")
        // 2026-11-14: 人の物に「わたしの乗車券」と出さない（札は「乗車券」・読み上げは「〇〇さんの乗車券」）
        XCTAssertEqual(contents.ticketTab, L("乗車券", "Ticket"))
        XCTAssertEqual(contents.ticketTabWidth, 92)
        XCTAssertEqual(contents.ticketLabel, L("丸田さんの乗車券", "丸田\u{2019}s ticket"))
        XCTAssertEqual(contents.ticketPoses.count, 1)
        XCTAssertTrue(contents.showsCard)
        XCTAssertEqual(contents.medals.count, 2)
        XCTAssertFalse(contents.ticketLabel.contains("すれちがい"))
        XCTAssertEqual(contents.actionTitle(.card), L("サポーター証を回して見る", "Turn the card"))
        // 自分の版は今までどおり
        let mine = TrunkInsideContents(medals: [], showsCard: false, ticketCount: 12)
        XCTAssertEqual(mine.ticketTab, L("乗車券 12", "Tickets 12"))
        XCTAssertEqual(mine.ticketTabWidth, 92)
        XCTAssertEqual(mine.ticketPoses.count, 3)
        XCTAssertEqual(mine.actionTitle(.tickets), L("すれちがい帳を開く", "Open Pass book"))
    }

    /// 会員証は番号を刷らない: 表の絵・回す画面の番号の行・読み上げが同じ `numberLine` を通る
    /// （見直し 1: 回す画面 `SupporterCardViewer` が showsNumber を見ずに「No. 0000」を出していた）
    func testTheirCardHasNoNumber() throws {
        let face = SupporterCardFace(name: "丸田", handle: "maruta", number: 0, since: nil, showsNumber: false)
        XCTAssertNil(face.numberLine, "番号の行を出す")
        XCTAssertFalse(face.accessibilityLabel.contains("No."))
        let theirs = TheirTrunkInside(userId: "u-1", name: "丸田", handle: "maruta", homeLocation: nil,
                                      trunk: try decode(TheirTrunk.self, Self.full), profile: nil, photos: [])
        XCTAssertNil(theirs.cardFace.numberLine, "人の会員証に番号が出る")
        XCTAssertNil(theirs.cardFace.since)
        let mine = SupporterCardFace(name: "丸田", handle: nil, number: 7, since: nil)
        XCTAssertEqual(mine.numberLine, SupporterText.numberLabel(7))
        XCTAssertTrue(mine.accessibilityLabel.contains(SupporterText.numberLabel(7)))
    }

    // MARK: 見せる設定・乗車券の送り方

    private func json(_ data: Data?) -> [String: Any]? {
        data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    func testShowTrunkSendsOnlyThatKey() async throws {
        StubProtocol.respond(status: 200, body: #"{"pocket":[],"stuck":[],"showTrunk":false}"#)
        let state = try await service().setShowTrunk(false)
        XCTAssertFalse(state.showTrunk)
        XCTAssertEqual(StubProtocol.requests, ["PUT /user/trunk/settings"])
        let body = try XCTUnwrap(json(StubProtocol.lastBody))
        XCTAssertEqual(Array(body.keys), ["showTrunk"], "ほかの設定を一緒に送っている")
        XCTAssertEqual(body["showTrunk"] as? Bool, false)
    }

    func testTicketBodyAndRemoval() async throws {
        StubProtocol.respond(status: 200, body: #"{"pocket":[],"stuck":[]}"#)
        _ = try await service().setTicket(TrunkTicket(photoId: "p-1", note: "霧", origin: "東京", destination: "", face: 3,
                                                      showsFrom: false))
        let body = try XCTUnwrap(json(StubProtocol.lastBody)?["ticket"] as? [String: Any])
        XCTAssertEqual(body["photoId"] as? String, "p-1")
        XCTAssertEqual(body["note"] as? String, "霧")
        XCTAssertEqual(body["origin"] as? String, "東京")
        XCTAssertEqual(body["destination"] as? String, "")
        XCTAssertEqual(body["face"] as? Int, 3)
        XCTAssertEqual(body["showsFrom"] as? Bool, false)
        _ = try await service().setTicket(nil)
        let removal = try XCTUnwrap(json(StubProtocol.lastBody))
        XCTAssertTrue(removal.keys.contains("ticket"), "外すときに項目を落とすと「変えない」になる")
        XCTAssertTrue(removal["ticket"] is NSNull)
    }

    /// 断り（409 ticketNotPublic）は Refused の印で返る
    func testTicketRefusal() async {
        StubProtocol.respond(status: 409, body: #"{"error":"公開している自分の写真を選んでください","code":"ticketNotPublic"}"#)
        do {
            _ = try await service().setTicket(TrunkTicket(photoId: "p-1"))
            XCTFail("断りを成功にした")
        } catch let refused as TrunkService.Refused {
            XCTAssertEqual(refused.code, "ticketNotPublic")
        } catch {
            XCTFail("\(error)")
        }
    }

    /// 端末の「わたしの乗車券」から作る1枚: 選んでいなければ無し・連絡先は載せない・サーバーの上限に収める
    func testMineFromPassSettings() {
        var settings = PassSettings()
        XCTAssertNil(TrunkTicket.mine(settings))
        settings.cardPhotoId = "p-1"
        settings.note = "連絡は https://example.com まで"
        settings.faceStyle = 4
        settings.setOrigin(.custom, text: "ふるさと")
        settings.setDestination(custom: true, text: "海")
        let ticket = TrunkTicket.mine(settings)
        XCTAssertEqual(ticket?.photoId, "p-1")
        XCTAssertEqual(ticket?.note, "", "連絡先の形を載せた")
        XCTAssertEqual(ticket?.origin, "ふるさと")
        XCTAssertEqual(ticket?.destination, "海")
        XCTAssertEqual(ticket?.face, 4)
        XCTAssertEqual(ticket?.showsFrom, false)
        XCTAssertEqual(ticket?.originChoice, .custom)
        // 家族の絵文字は1字でもコードポイントが多い。サーバーの数え方（コードポイント）で収める
        let family = "👨‍👩‍👧‍👦"
        let fitted = TrunkTicket.fit(String(repeating: family, count: 5), chars: TrunkTicket.noteChars, bytes: TrunkTicket.noteBytes)
        XCTAssertLessThanOrEqual(fitted.unicodeScalars.count, TrunkTicket.noteChars)
        XCTAssertLessThanOrEqual(fitted.utf8.count, TrunkTicket.noteBytes)
        XCTAssertEqual(fitted, String(repeating: family, count: 2), "字の途中で切った")
        settings.cardPhotoId = "bad id"
        XCTAssertNil(TrunkTicket.mine(settings))
    }

    // MARK: 見直し（2026-10-18）

    /// 見直し 2: 発・着・ひとことの3つとも、連絡先の形は送らない（電波の中身と同じ判定を共有）
    func testContactsNeverLeaveInTicket() {
        let contact = "www.ab"
        XCTAssertTrue(PassExchange.containsContact(contact), "前提: 連絡先の形")
        var settings = PassSettings()
        settings.cardPhotoId = "p-1"
        settings.originLabel = contact
        settings.destinationLabel = contact
        settings.note = "連絡は www.example.jp"
        let ticket = TrunkTicket.mine(settings)
        XCTAssertEqual(ticket?.origin, "", "発に連絡先を載せた")
        XCTAssertEqual(ticket?.destination, "", "着に連絡先を載せた")
        XCTAssertEqual(ticket?.note, "")
        XCTAssertEqual(ticket?.originChoice, .home, "発が落ちたら居住地に戻す")
        // 電波の中身も同じ判定（同じ関数を通る）
        XCTAssertEqual(PassExchange.shareable(contact), "")
        XCTAssertEqual(PassExchange.shareable("海"), "海")
    }

    /// 見直し 2: サーバーから来た字でも、連絡先の形は券に刷らない
    func testTheirTicketRouteDropsContacts() {
        let route = TheirTrunkText.ticketRoute(TrunkTicket(photoId: "p-1", note: "www.example.jp まで", origin: "www.ab",
                                                           destination: "www.cd", face: 0, showsFrom: false))
        XCTAssertEqual(route, TheirTrunkText.TicketRoute(choice: .hidden, origin: "", destination: "", note: ""))
        let plain = TheirTrunkText.ticketRoute(TrunkTicket(photoId: "p-1", note: "霧", origin: "東京", destination: "海"))
        XCTAssertEqual(plain, TheirTrunkText.TicketRoute(choice: .custom, origin: "東京", destination: "海", note: "霧"))
    }

    /// 見直し 3: トランクに入れるのは、本人がオンにし（既定はオフ）、すれちがいがオンで、乗車券を選んであるときだけ
    func testTicketIsOptIn() throws {
        var settings = PassSettings()
        settings.cardPhotoId = "p-1"
        settings.enabled = true
        XCTAssertNil(settings.ticketInTrunk, "既定はオフ")
        XCTAssertNil(TrunkTicket.wanted(settings), "選んでいないのに送る")
        settings.ticketInTrunk = true
        XCTAssertEqual(TrunkTicket.wanted(settings)?.photoId, "p-1")
        settings.enabled = false
        XCTAssertNil(TrunkTicket.wanted(settings), "すれちがいがオフでも送る")
        settings.enabled = true
        settings.cardPhotoId = nil
        XCTAssertNil(TrunkTicket.wanted(settings))
        // 前の版の設定（項目が無い）も読める・オフのまま
        let old = try JSONDecoder().decode(PassSettings.self, from: Data(#"{"enabled":true,"mode":"traveling","cardPhotoId":"p-1","note":"","showsFrom":true}"#.utf8))
        XCTAssertNil(TrunkTicket.wanted(old))
        // 2026-12-10: 乗車券は切り替えをオンにしたときだけ入ることは、見本のすぐ上の入切の題と説明が言う（見本の一言からは外した）
        XCTAssertEqual(TrunkPrivacyText.ticketDetail(PassSettings()), "すれちがいで交換する1枚です")
        XCTAssertFalse(TrunkPrivacyText.seenNote.contains("乗車券"))
        // 選んだ写真を消した・非公開にした人にも、入っていない訳を言う
        var held = optedIn()
        XCTAssertEqual(TrunkPrivacyText.ticketDetail(held), "すれちがいで交換する1枚です")
        held.heldPhotoId = held.cardPhotoId
        XCTAssertNil(TrunkTicket.wanted(held))
        XCTAssertTrue(TrunkPrivacyText.ticketDetail(held).contains("乗車券を選ぶと入ります"), "外れた訳を言わない")
    }

    func testSyncActionTable() {
        let a = TrunkTicket(photoId: "a"), b = TrunkTicket(photoId: "b")
        XCTAssertEqual(TrunkTicketSyncRule.action(wanted: a, server: a, refused: nil), .none)
        XCTAssertEqual(TrunkTicketSyncRule.action(wanted: nil, server: nil, refused: nil), .none)
        XCTAssertEqual(TrunkTicketSyncRule.action(wanted: nil, server: a, refused: nil), .remove, "外れたのにサーバーに残す")
        XCTAssertEqual(TrunkTicketSyncRule.action(wanted: a, server: nil, refused: nil), .put(a))
        XCTAssertEqual(TrunkTicketSyncRule.action(wanted: a, server: b, refused: a), .none, "断られた中身を送り直す")
        XCTAssertEqual(TrunkTicketSyncRule.action(wanted: b, server: nil, refused: a), .put(b))
    }

    private func optedIn() -> PassSettings {
        var settings = PassSettings()
        settings.cardPhotoId = "p-1"
        settings.enabled = true
        settings.ticketInTrunk = true
        return settings
    }

    /// 見直し 3・6: 断られたら一言を返し、同じ中身では二度と送らない。外れたら null で外す
    @MainActor
    func testSyncRemembersRefusalAndRemoves() async {
        let defaults = UserDefaults(suiteName: "TheirTrunkTests.\(UUID().uuidString)")!
        let sync = TrunkTicketSync(defaults: defaults, currentUser: { "me" }, serverSupports: { _ in true })
        StubProtocol.respond(status: 409, body: #"{"error":"公開している自分の写真を選んでください","code":"ticketNotPublic"}"#)
        let first = await sync.sync(userId: "me", settings: optedIn(), service: service(), available: true, preview: false)
        XCTAssertNotNil(first, "断りを本人に知らせない")
        XCTAssertEqual(StubProtocol.requestCount, 1)
        let again = await sync.sync(userId: "me", settings: optedIn(), service: service(), available: true, preview: false)
        XCTAssertNil(again)
        XCTAssertEqual(StubProtocol.requestCount, 1, "断られた中身で毎回送り直す")

        // 置けた1枚を覚え、切り替えを外したら null で外す
        StubProtocol.respond(status: 200, body: #"{"pocket":[],"stuck":[],"ticket":{"photoId":"p-2"}}"#)
        var other = optedIn()
        other.cardPhotoId = "p-2"
        _ = await sync.sync(userId: "me", settings: other, service: service(), available: true, preview: false)
        XCTAssertEqual(sync.known("me")?.photoId, "p-2")
        XCTAssertNil(sync.refused("me"), "置けたのに断りを覚えたまま")
        StubProtocol.respond(status: 200, body: #"{"pocket":[],"stuck":[]}"#)
        other.ticketInTrunk = nil
        _ = await sync.sync(userId: "me", settings: other, service: service(), available: true, preview: false)
        XCTAssertTrue(json(StubProtocol.lastBody)?["ticket"] is NSNull, "外したのにサーバーに残す")
        XCTAssertNil(sync.known("me"))
        // 揃っていれば送らない・口が無い人・見本は何もしない
        let count = StubProtocol.requestCount
        _ = await sync.sync(userId: "me", settings: other, service: service(), available: true, preview: false)
        _ = await sync.sync(userId: "me", settings: optedIn(), service: service(), available: false, preview: false)
        _ = await sync.sync(userId: "me", settings: optedIn(), service: service(), available: true, preview: true)
        XCTAssertEqual(StubProtocol.requestCount, count)
        TrunkTicketSyncRule.removeData(for: "me", defaults: defaults)
        XCTAssertNil(sync.known("me"))
    }

    /// 見直し 5: 入っている人が替わったら前の人の設定・数を消す
    @MainActor
    func testPrivacyModelResetsOnAccountChange() async {
        let model = TrunkPrivacyModel(preview: .sample)
        await model.load(userId: "a", service: service(), pass: PassSettings())
        XCTAssertNotNil(model.state)
        model.reset(for: "b")
        XCTAssertNil(model.state, "前の人の設定が残る")
        XCTAssertNil(model.followers)
        model.reset(for: nil)
        XCTAssertNil(model.state)
    }

    private func suite() -> UserDefaults { UserDefaults(suiteName: "TheirTrunkTests.\(UUID().uuidString)")! }

    private static let notPublic = #"{"error":"公開している自分の写真を選んでください","code":"ticketNotPublic"}"#

    /// 2回目の見直し A: 断りの訳は人ごとに覚え、起動し直しても（別の入れ物でも）設定に出す。説明も「入っていません」
    @MainActor
    func testRefusalReasonSurvivesRelaunch() async {
        let defaults = suite()
        StubProtocol.respond(status: 409, body: Self.notPublic)
        _ = await TrunkTicketSync(defaults: defaults, currentUser: { "me" }, serverSupports: { _ in true }).sync(userId: "me", settings: optedIn(), service: service(),
                                                           available: true, preview: false)
        let relaunched = TrunkTicketSync(defaults: defaults, currentUser: { "me" }, serverSupports: { _ in true })
        let reason = relaunched.refusalReason("me", settings: optedIn())
        XCTAssertNotNil(reason, "起動し直すと断りの訳が消える")
        let detail = TrunkPrivacyText.ticketDetail(optedIn(), refusal: reason)
        XCTAssertTrue(detail.contains(L("いまは入っていません", "It isn\u{2019}t in the trunk now")), "断られたのに「入ります」のまま")
        XCTAssertTrue(detail.contains(reason ?? "-"))
        XCTAssertNil(relaunched.refusalReason("other", settings: optedIn()), "人ごとに分けていない")
        var changed = optedIn()
        changed.cardPhotoId = "p-2"
        XCTAssertNil(relaunched.refusalReason("me", settings: changed), "中身を変えたのに前の断りを出す")
    }

    /// 2回目の見直し A: 写真が公開でない、の断りのあと、設定を開いたら1回だけ送り直す。入れ直し・中身の変更でも送る。
    /// 形が違う（badTicket）は同じ中身なら送り直さない
    @MainActor
    func testNotPublicIsRetriedOnOpenAndOnChange() async {
        let defaults = suite()
        let model = TrunkPrivacyModel(preview: nil, sync: TrunkTicketSync(defaults: defaults, currentUser: { "me" }, serverSupports: { _ in true }), entry: TrunkEntryStore())
        StubProtocol.respond(path: "/user/trunk/settings", status: 409, body: Self.notPublic)
        StubProtocol.respond(path: "/user/trunk", status: 200, body: #"{"pocket":[],"stuck":[],"showTrunk":true}"#)
        let puts = { StubProtocol.requests.filter { $0.hasPrefix("PUT") }.count }
        await model.load(userId: "me", service: service(), pass: optedIn())
        XCTAssertEqual(puts(), 1)
        await model.load(userId: "me", service: service(), pass: optedIn())
        XCTAssertEqual(puts(), 2, "写真を公開にしても二度と送らない")
        // 設定の変化の後ろ（開いたとき以外）では、同じ中身を送り直さない
        let sync = TrunkTicketSync(defaults: defaults, currentUser: { "me" }, serverSupports: { _ in true })
        _ = await sync.sync(userId: "me", settings: optedIn(), service: service(), available: true, preview: false)
        XCTAssertEqual(puts(), 2, "設定が変わるたびに同じ中身を送る")
        // 切り替えを外して入れ直すと送る
        var off = optedIn()
        off.ticketInTrunk = nil
        _ = await sync.sync(userId: "me", settings: off, service: service(), available: true, preview: false)
        XCTAssertNil(sync.refusal("me"), "外しても断りを覚えたまま")
        _ = await sync.sync(userId: "me", settings: optedIn(), service: service(), available: true, preview: false)
        XCTAssertEqual(puts(), 3, "入れ直しても送らない")
        // badTicket は開いても送り直さない
        StubProtocol.reset()
        StubProtocol.respond(status: 400, body: #"{"error":"乗車券が正しくありません","code":"badTicket"}"#)
        var bad = optedIn()
        bad.cardPhotoId = "p-3"
        _ = await sync.sync(userId: "me", settings: bad, service: service(), available: true, preview: false)
        _ = await sync.sync(userId: "me", settings: bad, service: service(), available: true, preview: false,
                            retryRefused: true)
        XCTAssertEqual(StubProtocol.requestCount, 1, "形の違う中身を送り直す")
    }

    /// 2回目の見直し B: 一時的な断り（429 など）・5xx・圏外は覚えず、次の機会に送り直す
    @MainActor
    func testTransientFailuresAreNotRemembered() async {
        let sync = TrunkTicketSync(defaults: suite(), currentUser: { "me" }, serverSupports: { _ in true })
        for (status, body) in [(429, #"{"error":"少し待ってください","code":"tooMany"}"#), (429, #"{"error":"x"}"#),
                               (500, #"{"error":"x"}"#)] {
            StubProtocol.respond(status: status, body: body)
            let reason = await sync.sync(userId: "me", settings: optedIn(), service: service(), available: true, preview: false)
            XCTAssertNil(reason, "一時の断りを中身の断りとして知らせる（\(status)）")
            XCTAssertNil(sync.refusal("me"), "一時の断りを覚えた（\(status)）")
        }
        XCTAssertEqual(StubProtocol.requestCount, 3, "一時の断りのあと送り直さない")
        XCTAssertTrue(TrunkTicketSyncRule.isContentRefusal("ticketNotPublic"))
        XCTAssertTrue(TrunkTicketSyncRule.isContentRefusal("badTicket"))
        XCTAssertFalse(TrunkTicketSyncRule.isContentRefusal("tooMany"))
        XCTAssertFalse(TrunkTicketSyncRule.isContentRefusal(nil))
    }

    /// 2回目の見直し 1: 送っている途中にオフにしても、終わってから最後の望みで揃え直す（サーバーに残さない）
    @MainActor
    func testTurningOffWhileSendingConverges() async {
        let gate = Gate(holds: 1)
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"),
                            session: session, beforeRequest: { _ in await gate.wait() })
        let slow = TrunkService(api: api)
        StubProtocol.respondInOrder([(200, #"{"pocket":[],"stuck":[],"ticket":{"photoId":"p-1"}}"#),
                                     (200, #"{"pocket":[],"stuck":[]}"#)])
        let sync = TrunkTicketSync(defaults: suite(), currentUser: { "me" }, serverSupports: { _ in true })
        let first = Task { await sync.sync(userId: "me", settings: optedIn(), service: slow, available: true, preview: false) }
        await gate.untilWaiting(1)
        XCTAssertTrue(sync.isSending)
        var off = optedIn()
        off.ticketInTrunk = nil
        _ = await sync.sync(userId: "me", settings: off, service: slow, available: true, preview: false)
        await gate.open()
        _ = await first.value
        XCTAssertEqual(StubProtocol.requests, ["PUT /user/trunk/settings", "PUT /user/trunk/settings"], "外す送りが無い")
        XCTAssertTrue(json(StubProtocol.lastBody)?["ticket"] is NSNull, "最後の望み（外す）に揃っていない")
        XCTAssertNil(sync.known("me"))
        XCTAssertFalse(sync.isSending)
    }

    /// 🔴 送っている途中にオフにしたら、もう関係の無い断りの訳を返さない（前はオフにした後に「公開している写真を…」と出た）
    @MainActor
    func testRefusalAfterTurningOffIsNotReported() async {
        let gate = Gate(holds: 1)
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"),
                            session: session, beforeRequest: { _ in await gate.wait() })
        let slow = TrunkService(api: api)
        StubProtocol.respond(status: 409, body: #"{"error":"公開している自分の写真を選んでください","code":"ticketNotPublic"}"#)
        let sync = TrunkTicketSync(defaults: suite(), currentUser: { "me" }, serverSupports: { _ in true })
        let first = Task { await sync.sync(userId: "me", settings: optedIn(), service: slow, available: true, preview: false) }
        await gate.untilWaiting(1)
        var off = optedIn()
        off.ticketInTrunk = nil
        _ = await sync.sync(userId: "me", settings: off, service: slow, available: true, preview: false)
        await gate.open()
        let reason = await first.value
        XCTAssertNil(reason, "オフにしたのに断りの訳を出した")
        XCTAssertNil(sync.refusal("me"))
        XCTAssertEqual(StubProtocol.requestCount, 1)
    }

    /// 🔴 **圏外で外せなかった1枚を、次の合図（電波が戻った・裏から戻った）で必ず外す。** 起動し直した後（入口の店が
    /// 未読）でも外す。揃っていれば何も送らない。人が替わっていたら・帳を読めていない間は送らない
    @MainActor
    func testUnsentRemovalIsSentOnTheNextSignal() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("their-trunk-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PassStore(root: root, defaults: suite(), schedule: { _, _, _, _ in })
        store.use(userId: "me")
        store.update { $0 = self.optedIn() }
        let defaults = suite()
        let sync = TrunkTicketSync(defaults: defaults, currentUser: { store.userId }, serverSupports: { _ in true })
        StubProtocol.respond(status: 200, body: #"{"pocket":[],"stuck":[],"ticket":{"photoId":"p-1"}}"#)
        await sync.settle(store, service: service(), available: true, preview: false)
        XCTAssertEqual(StubProtocol.requestCount, 1)
        await sync.settle(store, service: service(), available: true, preview: false)
        XCTAssertEqual(StubProtocol.requestCount, 1, "揃っているのに送った")

        // 圏外（サーバーに届かない）でオフにする
        StubProtocol.respond(status: 503, body: "{}")
        store.update { $0.ticketInTrunk = nil }
        await sync.settle(store, service: service(), available: true, preview: false)
        XCTAssertNotNil(sync.known("me"), "外せていないのに外したと覚えた")
        let failed = StubProtocol.requestCount

        // 起動し直した後の合図。入口の店はまだ読めておらず、口の有無（`TrunkAvailability`）も決まっていない
        let relaunched = TrunkTicketSync(defaults: defaults, currentUser: { store.userId }, entry: TrunkEntryStore())
        StubProtocol.respond(status: 200, body: #"{"pocket":[],"stuck":[]}"#)
        XCTAssertFalse(TrunkAvailability.shared.isAvailable)
        await relaunched.settle(store, service: service(), preview: false)
        XCTAssertEqual(StubProtocol.requestCount, failed + 1, "外せなかった1枚が、人に見えたまま残った")
        XCTAssertTrue(json(StubProtocol.lastBody)?["ticket"] is NSNull)
        await relaunched.settle(store, service: service(), available: true, preview: false)
        XCTAssertEqual(StubProtocol.requestCount, failed + 1, "外した後も送り続けた")
    }

    /// 帳を読めていない間（既定のオフに見える）は、本人が入れた1枚を外さない
    @MainActor
    func testUnreadableBookDoesNotRemoveTheTicket() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("their-trunk-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        // 同じ名前のフォルダーは「在る」が、中身は読めない
        try FileManager.default.createDirectory(at: root.appendingPathComponent(OfflineTripStore.hex("me") + ".json"),
                                                withIntermediateDirectories: true)
        let store = PassStore(root: root, defaults: suite(), schedule: { _, _, _, _ in })
        store.use(userId: "me")
        let sync = TrunkTicketSync(defaults: suite(), currentUser: { "me" }, serverSupports: { _ in true })
        sync.note(server: TrunkTicket(photoId: "p-1"), userId: "me")
        StubProtocol.respond(status: 200, body: #"{"pocket":[],"stuck":[]}"#)
        await sync.settle(store, service: service(), available: true, preview: false)
        store.use(userId: nil)
        await sync.settle(store, service: service(), available: true, preview: false)
        XCTAssertEqual(StubProtocol.requestCount, 0, "帳を読めていないだけで、トランクの乗車券を外した")
    }

    /// 2回目の見直し 2: 揃えるのは `PassStore.update` の後ろ。人ごと・ログインしていないときは呼ばない
    @MainActor
    func testPassStoreCallsTheSyncAfterUpdate() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("their-trunk-\(UUID().uuidString)")
        let store = PassStore(root: root, defaults: suite(), schedule: { _, _, _, _ in })
        var calls: [(String, Bool?)] = []
        store.onSettingsChanged = { userId, settings in calls.append((userId, settings.ticketInTrunk)) }
        store.update { $0.ticketInTrunk = true }
        XCTAssertTrue(calls.isEmpty, "ログインしていないのに揃える")
        store.use(userId: "me")
        store.update { $0.ticketInTrunk = true }
        XCTAssertEqual(calls.map(\.0), ["me"])
        XCTAssertEqual(calls.last?.1, true)
        store.update { $0.ticketInTrunk = true }
        XCTAssertEqual(calls.count, 1, "変わっていないのに揃える")
    }

    /// 2回目の見直し 3（3回目の見直しで入口の店に寄せた）: 自分のページは `TrunkEntryStore` が読めている見せる設定を使い、
    /// 無いときだけ店の読み（`GET /user/trunk`）を通す。端末には書かない
    @MainActor
    func testOwnProfileUsesTheEntryStore() async throws {
        let entry = TrunkEntryStore()
        StubProtocol.respond(path: "/users/me/trunk", status: 200, body: Self.full)
        StubProtocol.respond(path: "/user/trunk", status: 200, body: #"{"pocket":[],"stuck":[],"showTrunk":false}"#)
        let model = TheirTrunkModel(preview: false, entry: entry)
        await model.load(userId: "me", service: service(), signedIn: true, offline: false, isSelf: true)
        XCTAssertEqual(model.phase, .hidden)
        XCTAssertEqual(StubProtocol.requests, ["GET /user/trunk"], "店に中身が無いのに読まない／見せない設定なのに人の口を読む")
        XCTAssertEqual(entry.state(for: "me")?.showTrunk, false, "読んだ中身が入口の店に入っていない")
        // 店に中身があれば読み足さない（設定で見せるに替えた＝店の中身が直った）
        entry.apply(try decode(TrunkState.self, #"{"pocket":[],"stuck":[],"showTrunk":true}"#), userId: "me")
        StubProtocol.reset()
        StubProtocol.respond(path: "/users/me/trunk", status: 200, body: Self.full)
        await model.load(userId: "me", service: service(), signedIn: true, offline: false, isSelf: true)
        XCTAssertTrue(model.showsOnProfile(blocked: false))
        XCTAssertEqual(StubProtocol.requests, ["GET /users/me/trunk"], "自分の設定を1本多く読む")
        XCTAssertNil(entry.state(for: "other"), "別の人に前の人の中身を見せる")
    }

    /// 3回目の見直し 2・4: 設定は入口の店の中身を使い（読み足さない）、見せる設定を替えたら店の中身も直す。
    /// 見せる設定がオフなら、ほかの人から見た姿（`GET /users/<自分>/trunk`）は読まない
    @MainActor
    func testPrivacyModelSharesTheEntryRead() async throws {
        let entry = TrunkEntryStore()
        let off = try decode(TrunkState.self, #"{"pocket":[],"stuck":[],"showTrunk":false}"#)
        _ = try await entry.read(userId: "me") { off }
        let model = TrunkPrivacyModel(preview: nil, sync: TrunkTicketSync(defaults: suite(), currentUser: { "me" }, serverSupports: { _ in true }), entry: entry)
        StubProtocol.respond(path: "/user/trunk/settings", status: 200, body: #"{"pocket":[],"stuck":[],"showTrunk":true}"#)
        await model.load(userId: "me", service: service(), pass: PassSettings())
        XCTAssertEqual(StubProtocol.requestCount, 0, "店に中身があるのに読み足す／見せない設定なのに人の口を読む")
        XCTAssertNil(model.seen)
        await model.setShowTrunk(true, service: service())
        XCTAssertEqual(entry.state(for: "me")?.showTrunk, true, "見せる設定を替えても入口の店が古いまま")
        XCTAssertEqual(StubProtocol.requests, ["PUT /user/trunk/settings"])
    }

    /// 3回目の見直し 3: 送る直前に、頼みの人といまログインしている人を比べ、違えば送らずに捨てる
    @MainActor
    func testSyncDropsRequestsForAnotherUser() async {
        var current: String? = "someone-else"
        let sync = TrunkTicketSync(defaults: suite(), currentUser: { current }, serverSupports: { _ in true })
        StubProtocol.respond(status: 200, body: #"{"pocket":[],"stuck":[],"ticket":{"photoId":"p-1"}}"#)
        _ = await sync.sync(userId: "me", settings: optedIn(), service: service(), available: true, preview: false)
        XCTAssertEqual(StubProtocol.requestCount, 0, "前の人の乗車券を次の人のトランクに置く")
        current = nil
        _ = await sync.sync(userId: "me", settings: optedIn(), service: service(), available: true, preview: false)
        XCTAssertEqual(StubProtocol.requestCount, 0, "ログアウトしたのに送る")
        current = "me"
        _ = await sync.sync(userId: "me", settings: optedIn(), service: service(), available: true, preview: false)
        XCTAssertEqual(StubProtocol.requestCount, 1)
    }

    /// 3回目の見直し 4: 設定の行が出ている間は、断りの訳は行だけ（知らせの帯は出さない）
    @MainActor
    func testToastIsSkippedWhileTheRowShowsTheReason() async throws {
        let sync = TrunkTicketSync(defaults: suite(), currentUser: { "me" }, serverSupports: { _ in true })
        XCTAssertTrue(sync.shouldToast)
        sync.setInline("row", shown: true)
        XCTAssertFalse(sync.shouldToast, "行と帯に同じ訳が2つ出る")
        sync.setInline("row", shown: false)
        sync.setInline("row", shown: false)
        XCTAssertTrue(sync.shouldToast, "行を閉じても帯が出ないまま")
    }

    /// 4回目の見直し 2: 行が出た合図が2回来ても、消えた合図1回で帯が出る（数で数えない）
    @MainActor
    func testInlineRowIsATruthNotACount() async {
        let sync = TrunkTicketSync(defaults: suite(), currentUser: { "me" }, serverSupports: { _ in true })
        sync.setInline("settings.ticketInTrunk", shown: true)
        sync.setInline("settings.ticketInTrunk", shown: true)
        XCTAssertFalse(sync.shouldToast)
        sync.setInline("settings.ticketInTrunk", shown: false)
        XCTAssertTrue(sync.shouldToast, "出る合図が2回来たあと、閉じても帯が出なくなる")
        // 別の行が出ている間は止めたまま
        sync.setInline("a", shown: true)
        sync.setInline("b", shown: true)
        sync.setInline("a", shown: false)
        XCTAssertFalse(sync.shouldToast)
    }

    /// 4回目の見直し 1: 設定を3回開いても PUT が増えない（置けた答えを入口の店にも入れ、店の古い中身で記憶を戻さない）
    @MainActor
    func testOpeningSettingsThriceSendsOnce() async {
        let defaults = suite()
        let entry = TrunkEntryStore()
        let sync = TrunkTicketSync(defaults: defaults, currentUser: { "me" }, entry: entry)
        let model = TrunkPrivacyModel(preview: nil, sync: sync, entry: entry)
        StubProtocol.respond(path: "/user/trunk/settings", status: 200,
                             body: #"{"pocket":[],"stuck":[],"showTrunk":false,"ticket":{"photoId":"p-1"}}"#)
        StubProtocol.respond(path: "/user/trunk", status: 200, body: #"{"pocket":[],"stuck":[],"showTrunk":false}"#)
        let puts = { StubProtocol.requests.filter { $0.hasPrefix("PUT") }.count }
        for _ in 0..<3 { await model.load(userId: "me", service: service(), pass: optedIn()) }
        XCTAssertEqual(puts(), 1, "設定を開くたびに同じ乗車券を送る")
        XCTAssertEqual(entry.state(for: "me")?.ticket?.photoId, "p-1", "置けた答えが入口の店に入っていない")
        XCTAssertEqual(StubProtocol.requests.filter { $0.hasPrefix("GET") }.count, 1, "GET /user/trunk が1本にまとまっていない")
        // 書く前の古い中身を、あとから覚え直さない
        sync.note(server: nil, userId: "me", at: .distantPast)
        XCTAssertEqual(sync.known("me")?.photoId, "p-1", "古い中身で置けた記憶を戻した")
    }

    /// 4回目の見直し 3: 前に始まった読み込みが、書き込みの応答を入れたあとに終わっても、古い値に戻さない
    @MainActor
    func testEntryApplyWinsOverAnEarlierRead() async throws {
        let entry = TrunkEntryStore()
        let gate = Gate(holds: 1)
        let old = try decode(TrunkState.self, #"{"pocket":[],"stuck":[],"showTrunk":false}"#)
        let fresh = try decode(TrunkState.self, #"{"pocket":[],"stuck":[],"showTrunk":true}"#)
        // 1回目の読み（すぐ終わる）で人を決め、2回目の読みを止めておく
        _ = try await entry.read(userId: "me") { old }
        let reading = Task { try await entry.read(userId: "me") { await gate.wait(); return old } }
        await gate.untilWaiting(1)
        entry.apply(fresh, userId: "me")
        await gate.open()
        _ = try await reading.value
        XCTAssertEqual(entry.state(for: "me")?.showTrunk, true, "書く前に始まった読み込みで、見せる設定が古い値に戻る")
        // apply のあとに始めた読み込みは入る
        _ = try await entry.read(userId: "me") { old }
        XCTAssertEqual(entry.state(for: "me")?.showTrunk, false)
    }

    // MARK: 人のトランクの口がまだ本番に無いとき（1.1.15 を先に出す・2026-10-18）

    /// いまの本番の `GET /user/trunk` の形（photo-gallery の origin/main の `view()`。`showTrunk`・`ticket` が無い）
    private static let productionState = #"""
    {"model":"leather","effectiveModel":"leather","pocket":[],"stuck":[],"limit":30,"isPro":false,
     "rerolls":{"left":0,"month":"2026-10"},"receiveLabels":true,"coins":2,"parts":[],"fragments":0,
     "equipped":{"handle":null,"corner":null,"lock":null,"lining":null,"tag":null,"charm":null,"key":null,"pins":[],"patches":[]},
     "posts":3}
    """#

    /// 道の無い人の口（API Gateway の 404 `{"message":"Not Found"}`）では、プロフィールの段を出さない
    @MainActor
    func testProfileHidesTrunkOnProductionNotFound() async {
        StubProtocol.respond(status: 404, body: #"{"message":"Not Found"}"#)
        let model = TheirTrunkModel(preview: false, entry: TrunkEntryStore())
        await model.load(userId: "u-1", service: service(), signedIn: true, offline: false)
        XCTAssertEqual(model.phase, .hidden)
        XCTAssertFalse(model.showsOnProfile(blocked: false), "本番の 404 で段を出す")
        if case .failed = model.phase { XCTFail("本番の 404 を失敗と言う") }
    }

    /// 設定: 本番の形の応答では節を出さず、PUT も人の口も送らない。見せる設定の切り替えも送らない
    @MainActor
    func testSettingsStayQuietOnProduction() async {
        let entry = TrunkEntryStore()
        // 揃えの側の守り（`serverSupports`）を外しても、設定は自分で揃えを呼ばない（守りを2重に見る）
        let sync = TrunkTicketSync(defaults: suite(), currentUser: { "me" }, entry: entry, serverSupports: { _ in true })
        let model = TrunkPrivacyModel(preview: nil, sync: sync, entry: entry)
        StubProtocol.respond(path: "/user/trunk", status: 200, body: Self.productionState)
        await model.load(userId: "me", service: service(), pass: optedIn())
        XCTAssertNotNil(model.state)
        XCTAssertFalse(model.supported, "本番の形なのに節を出す")
        await model.setShowTrunk(false, service: service())
        await model.setShowTrunk(true, service: service())
        XCTAssertEqual(StubProtocol.requests, ["GET /user/trunk"], "本番に無い口・受けない欄を送る")
        XCTAssertNil(model.seen)
    }

    /// 乗車券の揃え（起動の配線から呼ばれる）も、入口の店の中身が本番の形なら送らない。分からない（未読）間も送らない
    @MainActor
    func testTicketSyncWaitsForServerSupport() async throws {
        let entry = TrunkEntryStore()
        let sync = TrunkTicketSync(defaults: suite(), currentUser: { "me" }, entry: entry)
        StubProtocol.respond(status: 200, body: #"{"pocket":[],"stuck":[],"showTrunk":true,"ticket":{"photoId":"p-1"}}"#)
        _ = await sync.sync(userId: "me", settings: optedIn(), service: service(), available: true, preview: false)
        XCTAssertEqual(StubProtocol.requestCount, 0, "サーバーが対応しているか分からないのに送る")
        let production = try decode(TrunkState.self, Self.productionState)
        _ = try await entry.read(userId: "me") { production }
        let reason = await sync.sync(userId: "me", settings: optedIn(), service: service(), available: true, preview: false)
        XCTAssertEqual(StubProtocol.requestCount, 0, "本番に乗車券を送る（400 になる）")
        XCTAssertNil(reason, "送っていないのに断りを知らせる")
        XCTAssertNil(sync.refusal("me"), "送っていないのに断りを覚える")
        // サーバーが対応したら（応答に欄が出たら）自動で送る
        let supported = try decode(TrunkState.self, #"{"pocket":[],"stuck":[],"showTrunk":true}"#)
        _ = try await entry.read(userId: "me") { supported }
        _ = await sync.sync(userId: "me", settings: optedIn(), service: service(), available: true, preview: false)
        XCTAssertEqual(StubProtocol.requests, ["PUT /user/trunk/settings"])
    }

    /// 5回目の見直し 2: サーバーが対応していないと入口の店で分かっている間は、人のプロフィールで人の口を読まない
    /// （本番では毎回 404 になっていた）。分からない間・対応しているときは今までどおり読む
    @MainActor
    func testTheirTrunkIsNotReadWhileUnsupported() async throws {
        StubProtocol.respond(path: "/users/u-1/trunk", status: 200, body: Self.full)
        let entry = TrunkEntryStore()
        let model = TheirTrunkModel(preview: false, entry: entry)
        // 分からない（未読）: 読む
        await model.load(userId: "u-1", service: service(), signedIn: true, offline: false)
        XCTAssertEqual(StubProtocol.requests, ["GET /users/u-1/trunk"])
        XCTAssertTrue(model.showsOnProfile(blocked: false))
        // 本番の形と分かった: 読まず、段も出さない
        let production = try decode(TrunkState.self, Self.productionState)
        _ = try await entry.read(userId: "me") { production }
        await model.load(userId: "u-1", service: service(), signedIn: true, offline: false)
        XCTAssertEqual(StubProtocol.requests, ["GET /users/u-1/trunk"], "本番で人のプロフィールを開くたびに 404 の口を読む")
        XCTAssertFalse(model.showsOnProfile(blocked: false))
        // 対応した: また読む
        let supported = try decode(TrunkState.self, #"{"pocket":[],"stuck":[],"showTrunk":true}"#)
        _ = try await entry.read(userId: "me") { supported }
        await model.load(userId: "u-1", service: service(), signedIn: true, offline: false)
        XCTAssertEqual(StubProtocol.requests.count, 2)
        XCTAssertTrue(model.showsOnProfile(blocked: false))
    }

    /// 自分のページ: 本番の形の応答なら段を出さず、人の口も読まない
    @MainActor
    func testOwnProfileOnProductionShowsNothing() async {
        StubProtocol.respond(path: "/user/trunk", status: 200, body: Self.productionState)
        StubProtocol.respond(path: "/users/me/trunk", status: 404, body: #"{"message":"Not Found"}"#)
        let model = TheirTrunkModel(preview: false, entry: TrunkEntryStore())
        await model.load(userId: "me", service: service(), signedIn: true, offline: false, isSelf: true)
        XCTAssertEqual(model.phase, .hidden)
        XCTAssertEqual(StubProtocol.requests, ["GET /user/trunk"], "本番に無い人の口を読む")
    }

    /// 2回目の見直し 4: 設定の見本は人と同じ口の中身を描く（読めないときだけ地名なしの形）
    @MainActor
    func testSeenPreviewUsesTheirShape() async throws {
        let defaults = suite()
        StubProtocol.respond(path: "/users/me/trunk", status: 200, body: Self.full)
        StubProtocol.respond(path: "/user/trunk", status: 200, body: #"{"pocket":[],"stuck":[],"showTrunk":true}"#)
        let model = TrunkPrivacyModel(preview: nil, sync: TrunkTicketSync(defaults: defaults, currentUser: { "me" }, serverSupports: { _ in true }), entry: TrunkEntryStore())
        await model.load(userId: "me", service: service(), pass: PassSettings())
        let seen = try XCTUnwrap(model.seen, "人と同じ口を読んでいない")
        let state = try XCTUnwrap(model.state)
        let figure = TheirTrunkText.seenFigure(seen: seen, own: state)
        XCTAssertEqual(figure.stuck, seen.stuck, "本当の見え方と違う絵")
        XCTAssertEqual(figure.model, .starchart)
        XCTAssertEqual(figure.stuck.first?.place.name, "京都", "地名つきで見えるラベルまで地名を落とす")
        let fallback = TheirTrunkText.seenFigure(seen: nil, own: TrunkSample.state(isPro: false))
        XCTAssertTrue(fallback.stuck.allSatisfy(TrunkLabelDesign.isSealed), "読めないときに地名を出す")
    }

    /// 見直し 9: 「ログインしていない」「見本」の枝でも回を進める（前に始まった回が後の答えを上書きしない）
    @MainActor
    func testLaterHiddenWinsOverEarlierLoad() async {
        let gate = Gate(holds: 1)
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"),
                            session: session, beforeRequest: { _ in await gate.wait() })
        let slow = TrunkService(api: api)
        StubProtocol.respond(status: 200, body: Self.full)
        let model = TheirTrunkModel(preview: false, entry: TrunkEntryStore())
        let first = Task { await model.load(userId: "u-1", service: slow, signedIn: true, offline: false) }
        await gate.untilWaiting(1)
        await model.load(userId: "u-1", service: slow, signedIn: false, offline: false)
        await gate.open()
        await first.value
        XCTAssertEqual(model.phase, .hidden, "ログアウトのあとに前の回の中身が出る")
        XCTAssertNil(model.trunk)
    }

    /// 見直し 10: 自分のページを人の画面で開いたとき、見せる設定がオフなら段を出さない
    @MainActor
    func testOwnProfileFollowsShowTrunk() async {
        StubProtocol.respond(path: "/users/me/trunk", status: 200, body: Self.full)
        StubProtocol.respond(path: "/user/trunk", status: 200, body: #"{"pocket":[],"stuck":[],"showTrunk":false}"#)
        let entry = TrunkEntryStore()
        let model = TheirTrunkModel(preview: false, entry: entry)
        await model.load(userId: "me", service: service(), signedIn: true, offline: false, isSelf: true)
        XCTAssertEqual(model.phase, .hidden)
        XCTAssertFalse(model.showsOnProfile(blocked: false), "人に出ていない段を自分のページに出す")
        XCTAssertFalse(StubProtocol.requests.contains("GET /users/me/trunk"), "見せない設定なのに人の口を読む")
        StubProtocol.reset()
        StubProtocol.respond(path: "/users/me/trunk", status: 200, body: Self.full)
        // 設定で見せるに替えた（入口の店の中身が直った）
        entry.apply(try! decode(TrunkState.self, #"{"pocket":[],"stuck":[],"showTrunk":true}"#), userId: "me")
        await model.load(userId: "me", service: service(), signedIn: true, offline: false, isSelf: true)
        XCTAssertTrue(model.showsOnProfile(blocked: false))
    }

    /// 見直し 8: 見本の札はほかの人から見た形（地名・日付・季節・時刻・節目を落とし、絵の種と置き場は残す）
    func testPreviewIsAsSeenByOthers() {
        let seen = TheirTrunkText.asSeenByOthers(TrunkSample.stuck)
        XCTAssertEqual(seen.map(\.id), TrunkSample.stuck.map(\.id))
        XCTAssertEqual(seen.map(\.seed), TrunkSample.stuck.map(\.seed))
        XCTAssertTrue(seen.allSatisfy { $0.place.name.isEmpty && $0.season == nil && $0.timeslot == nil && $0.milestone == nil })
        XCTAssertTrue(seen.allSatisfy(TrunkLabelDesign.isSealed), "人から見た形と違う絵になる")
        XCTAssertTrue(TrunkPrivacyText.seenNote.contains(L("地名は、公開の写真と同じ撮影地のときだけ出ます", "Place names appear only")))
    }

    /// 見直し 4: 撮影地も値も無いラベルは、自分の画面でも封の図案（画面ごとに見た目を割らない）。
    /// 自分の口のラベルと、人の口から来た同じラベルは同じ絵
    func testOwnLabelWithoutPlaceUsesTheSealedDesignToo() throws {
        let own = TrunkLabel(id: "abc-123", photoId: "abc-123", kind: .place, place: .init(name: "", latin: nil, country: nil),
                             seed: 4_242, at: "2025-09-01T10:00:00Z")
        XCTAssertTrue(TrunkLabelDesign.isSealed(own))
        let theirs = try decode(TheirTrunk.self, #"{"stuck":[{"id":"s0","kind":"place","seed":4242,"place":{"name":""},"where":null}]}"#)
        XCTAssertEqual(TrunkLabelDesign.spec(for: own), TrunkLabelDesign.spec(for: theirs.stuck[0]), "自分の画面と人の画面で絵が割れる")
        XCTAssertEqual(TrunkLabelDesign.spec(for: own).art, .postmark)
        // 地名の無い節目（10 枚目）は値があるので節目の絵のまま
        let ten = try XCTUnwrap(TrunkSample.pocket.first { $0.id == "p-ten" })
        XCTAssertFalse(TrunkLabelDesign.isSealed(ten))
    }

    // MARK: 見本の鍵

    func testPreviewKeyIsDebugOnlyAndScreenshotsExist() throws {
        XCTAssertFalse(PreviewSession.theirTrunkSample)
        // UI テストの起動の引数（`-JPPreviewTheirTrunk YES`）の名前で効く。見本の利用者で入っているときだけ
        XCTAssertFalse(PreviewDefaults.with(["JPPreviewTheirTrunk": "YES"]) { PreviewSession.theirTrunkSample })
        XCTAssertTrue(PreviewDefaults.with(["JPPreviewTheirTrunk": "YES", PreviewSession.defaultsKey: "me"]) {
            PreviewSession.theirTrunkSample
        })
    }

    func testPhotosMatchTheFirstSegmentThenContains() throws {
        let list = try photos(["京都, 日本", "清水寺（京都）", "京都府立植物園", "大阪", nil, "京都/嵐山"])
        XCTAssertEqual(TheirTrunkText.photos(at: "京都", in: list).map(\.id), ["p0", "p5"], "先頭の区切りが同じもの")
        XCTAssertEqual(TheirTrunkText.photos(at: "清水寺", in: list).map(\.id), ["p1"])
        // 先頭で当たらなければ、撮影地に含むもの
        XCTAssertEqual(TheirTrunkText.photos(at: "植物園", in: list).map(\.id), ["p2"])
        XCTAssertTrue(TheirTrunkText.photos(at: "札幌", in: list).isEmpty)
        XCTAssertTrue(TheirTrunkText.photos(at: " ", in: list).isEmpty)
        XCTAssertEqual(TheirTrunkText.head(" パリ ， フランス"), "パリ")
    }
}
