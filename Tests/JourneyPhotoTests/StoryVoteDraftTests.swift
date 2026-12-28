import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 作る画面の投票スタンプ（焼き込まずに `texts` の `kind: "vote"` で送る）
final class StoryVoteDraftTests: XCTestCase {

    /// 欠けた投票は送れない（サーバーの `isCompleteStoryVote` と同じ判断・空白だけも欠け）
    func testCompleteness() {
        var v = StoryVoteDraft.new()
        XCTAssertTrue(v.isComplete)
        v.optionB = "   "
        XCTAssertFalse(v.isComplete)
        v.optionB = "いいえ"
        v.question = ""
        XCTAssertFalse(v.isComplete)
    }

    /// 字数はサーバーと同じ（問い40・選択肢12）**を UTF-16 で数える**（絵文字は2つ以上）。改行は空白に
    func testLimits() {
        XCTAssertEqual(StoryVoteDraft.limited(old: "", new: String(repeating: "あ", count: 50), max: StoryVoteDraft.questionMax).count, 40)
        XCTAssertEqual(StoryVoteDraft.limited(old: "", new: "はい\nいいえ", max: 12), "はい いいえ")
        // 🇯🇵 は4単位。12単位に3つまで（字で数えると12個入って、サーバーで黙って切られた）
        let flags = StoryVoteDraft.limited(old: "", new: String(repeating: "🇯🇵", count: 12), max: StoryVoteDraft.optionMax)
        XCTAssertLessThanOrEqual(flags.utf16.count, 12)
    }

    /// 見えている範囲（絵を埋めて敷くと端が画面の外）。**その外へは動かさない**
    func testMoveStaysInTheVisiblePart() throws {
        // 絵は画面より横に広い（左右に 120pt ずつはみ出す）
        let photo = CGRect(x: -120, y: 0, width: 640, height: 800)
        let visible = try XCTUnwrap(StoryVoteDraft.visibleRange(photo: photo, canvas: CGSize(width: 400, height: 800)))
        XCTAssertGreaterThan(visible.x.lowerBound, 120.0 / 640)
        XCTAssertLessThan(visible.x.upperBound, 520.0 / 640)
        let far = StoryVoteDraft.new().moved(by: CGSize(width: 9999, height: 0), in: photo.size, visible: visible)
        XCTAssertEqual(far.x, visible.x.upperBound, accuracy: 1e-9)
    }

    /// 動かした量は絵の矩形に対する割合。幅はサーバーと同じ（0.06〜0.94）
    func testMoveIsRelativeAndClamped() {
        let v = StoryVoteDraft.new().moved(by: CGSize(width: 40, height: -80), in: CGSize(width: 400, height: 800))
        XCTAssertEqual(v.x, 0.6, accuracy: 1e-9)
        XCTAssertEqual(v.y, 0.6, accuracy: 1e-9)
        let far = StoryVoteDraft.new().moved(by: CGSize(width: 9999, height: 9999), in: CGSize(width: 400, height: 800))
        XCTAssertEqual(far.x, 0.94, accuracy: 1e-9)
        XCTAssertEqual(far.y, StoryVoteDraft.maxY, accuracy: 1e-9)
        let top = StoryVoteDraft.new().moved(by: CGSize(width: 0, height: -9999), in: CGSize(width: 400, height: 800))
        XCTAssertEqual(top.y, 0.06, accuracy: 1e-9)
    }

    /// 🔴 **投票は y 0.7 より下へ動かせない**——下のひとことの欄・撮影地・曲の行に重なる
    /// （y > 約0.75 から）。見えている範囲がもっと下まであっても挟む。既定の y は 0.7 のまま
    func testVoteStaysAboveTheCaptionBlock() throws {
        XCTAssertEqual(StoryVoteDraft.maxY, 0.7)
        XCTAssertEqual(StoryVoteDraft.new().y, 0.7)
        let down = StoryVoteDraft.new().moved(by: CGSize(width: 0, height: 160), in: CGSize(width: 400, height: 800))
        XCTAssertEqual(down.y, 0.7, accuracy: 1e-9)
        let photo = CGRect(x: 0, y: 0, width: 400, height: 800)
        let visible = try XCTUnwrap(StoryVoteDraft.visibleRange(photo: photo, canvas: CGSize(width: 400, height: 800)))
        XCTAssertGreaterThan(visible.y.upperBound, 0.7)
        let far = StoryVoteDraft.new().moved(by: CGSize(width: 0, height: 9999), in: photo.size, visible: visible)
        XCTAssertEqual(far.y, 0.7, accuracy: 1e-9)
        // 上へは動かせる
        let up = StoryVoteDraft.new().moved(by: CGSize(width: 0, height: -80), in: photo.size, visible: visible)
        XCTAssertEqual(up.y, 0.6, accuracy: 1e-9)
    }

    /// 🔴 **大きくした札は、下端が 0.75 を超えないところまでしか下げられない**——
    /// y の上限が大きさに関係なく 0.7 だと、札を大きくして下端に置くと下の欄に重なった。
    /// 描く・動かす・送るの3か所で同じ位置
    func testBigVoteStaysAboveTheCaptionBlock() {
        var big = StoryVoteDraft.new().scaled(by: 100)
        XCTAssertEqual(big.size, 0.16, accuracy: 1e-9)
        big = big.moved(by: CGSize(width: 0, height: 9999), in: CGSize(width: 400, height: 800))
        let height = big.size * StoryVoteDraft.heightPerSize
        XCTAssertLessThanOrEqual(big.y + (1 - big.y) * height, 0.75 + 1e-9, "札の下端が下の欄に重なる")
        XCTAssertLessThan(big.y, 0.65)
        guard case .vote(let drawn) = big.asItem else { return XCTFail("投票として描いていない") }
        XCTAssertEqual(drawn.place.y, big.y, accuracy: 1e-9)
        XCTAssertEqual(StoryPostText.vote(big).y, big.y, accuracy: 1e-9)
        // 下に置いてから大きくした札も、描く・送る位置は上がる
        var grown = StoryVoteDraft.new()
        grown.size = 0.16
        guard case .vote(let grownDrawn) = grown.asItem else { return XCTFail("投票として描いていない") }
        XCTAssertEqual(grownDrawn.place.y, big.y, accuracy: 1e-9)
        XCTAssertEqual(StoryPostText.vote(grown).y, big.y, accuracy: 1e-9)
        // 既定の大きさは今までどおり 0.7 まで
        XCTAssertEqual(StoryVoteDraft.clampY(0.9, size: StoryVoteDraft.defaultSize), 0.7, accuracy: 1e-9)
    }

    /// 前の版で `maxY` より下に置いた下書き: 描く位置も送る位置も `maxY`。少し動かしても跳ばない
    func testOldDraftBelowTheLimitIsDrawnAndSentAtTheLimit() {
        var old = StoryVoteDraft.new()
        old.y = 0.9
        guard case .vote(let drawn) = old.asItem else { return XCTFail("投票として描いていない") }
        XCTAssertEqual(drawn.place.y, 0.7, accuracy: 1e-9)
        XCTAssertEqual(StoryPostText.vote(old).y, 0.7, accuracy: 1e-9)
        let nudged = old.moved(by: CGSize(width: 0, height: -8), in: CGSize(width: 400, height: 800))
        XCTAssertEqual(nudged.y, 0.69, accuracy: 1e-9, "描いている位置から動いていない（跳んでいる）")
    }

    /// 🔴 **投票を送る1本は、ひとことも文字として送る**——`texts` を送るとサーバーは `caption` を
    /// 文字の並びから作り直すので、投票だけだと打ったひとことが消える
    func testPostTextsKeepTheCaption() throws {
        let vote = StoryVoteDraft(question: " 好き？ ", optionA: "はい", optionB: "いいえ", x: 0.5, y: 0.7, size: 0.05)
        let list = try XCTUnwrap(StoryPostText.list(vote: vote, caption: "  夕方の港  "))
        XCTAssertEqual(list.map(\.kind), ["text", "vote"])
        XCTAssertEqual(list[0].text, "夕方の港")
        XCTAssertEqual(list[1].question, "好き？")
        XCTAssertEqual(list[1].options, ["はい", "いいえ"])
        // ひとことが無ければ投票だけ
        XCTAssertEqual(StoryPostText.list(vote: vote, caption: " ")?.map(\.kind), ["vote"])
        // 投票が無い・欠けていれば送らない（これまでと同じ `caption` だけ）
        XCTAssertNil(StoryPostText.list(vote: nil, caption: "港"))
        var broken = vote
        broken.optionA = ""
        XCTAssertNil(StoryPostText.list(vote: broken, caption: "港"))
    }

    /// ひとことの文字は**サーバーと同じ UTF-16 で** 200 に収める（`STORY_TEXT_LEN_MAX` は `slice`）。
    /// 字で数えると絵文字の文が 200 字入り、サーバーで黙って切られた。字の途中では切らない
    func testCaptionTextIsClampedInUTF16() throws {
        let flags = String(repeating: "🇯🇵", count: 60)   // 60 字・240 単位
        let text = try XCTUnwrap(StoryPostText.caption(flags).text)
        XCTAssertLessThanOrEqual(text.utf16.count, 200)
        XCTAssertEqual(text, String(repeating: "🇯🇵", count: 50), "字の境目で切る（旗の途中で割らない）")
        // 収まる文はそのまま
        XCTAssertEqual(StoryPostText.caption("夕方の港").text, "夕方の港")
    }

    /// 送る形の鍵はサーバーの `sanitizeStoryTexts` が読むもの。**無い項目は書かない**
    func testPostTextEncoding() throws {
        let vote = StoryPostText.vote(StoryVoteDraft(question: "Q", optionA: "A", optionB: "B", x: 2, y: 0.5, size: 1))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(vote)) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["kind", "x", "y", "size", "question", "options"])
        XCTAssertEqual(json["x"] as? Double, 0.94, "位置は送る前に挟む")
        XCTAssertEqual(json["size"] as? Double, 0.16)
        let caption = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(StoryPostText.caption("港"))) as? [String: Any])
        XCTAssertEqual(Set(caption.keys), ["kind", "x", "y", "size", "text", "font", "color", "bg"])
        XCTAssertEqual(caption["font"] as? String, "mincho")
    }

    /// 閲覧画面と同じ札で描く形（読み戻しと同じ）
    func testAsItemMatchesWhatTheViewerReads() {
        let v = StoryVoteDraft(question: "好き？", optionA: "はい", optionB: "いいえ", x: 0.3, y: 0.6, size: 0.05)
        guard case .vote(let item) = v.asItem else { return XCTFail() }
        XCTAssertEqual(item.question, "好き？")
        XCTAssertEqual(item.options, ["はい", "いいえ"])
        XCTAssertEqual(item.place, .init(x: 0.3, y: 0.6, size: 0.05, rotate: 0))
    }
}

/// `POST /stories` の本文に `texts` が乗る
final class StoryPostTextsRequestTests: XCTestCase {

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

    private func service() -> StoryService {
        StoryService(api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                    tokenProvider: StubTokenProvider(token: "t"), session: session))
    }

    private let media = StoryService.UploadedMedia(
        key: "uploads/me/abc.jpg", publicUrl: "https://bucket.example/uploads/me/abc.jpg", uploadedAt: Date())

    func testTextsAreSentWhenGiven() async throws {
        StubProtocol.respond(status: 201, body: #"{"success":true}"#)
        let texts = StoryPostText.list(vote: .new(), caption: "港")
        _ = try await service().createRecord(media, audience: .followers, caption: "港", location: nil, coords: nil, texts: texts)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(StubProtocol.lastBody)) as? [String: Any])
        let sent = try XCTUnwrap(body["texts"] as? [[String: Any]])
        XCTAssertEqual(sent.map { $0["kind"] as? String }, ["text", "vote"])
        XCTAssertEqual(body["caption"] as? String, "港")
    }

    /// 投票が無ければ `texts` を送らない（送ると `caption` がサーバーで作り直される）
    func testNoTextsKeyWithoutAVote() async throws {
        StubProtocol.respond(status: 201, body: #"{"success":true}"#)
        _ = try await service().createRecord(media, audience: .followers, caption: "港", location: nil, coords: nil)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(StubProtocol.lastBody)) as? [String: Any])
        XCTAssertNil(body["texts"])
        XCTAssertEqual(body["caption"] as? String, "港")
    }

    // MARK: - つまんで大きさを変える（2026-09-30・owner「投票のサイズを縮小できない」）

    /// つまんだ倍率で大きさが変わり、**送る形にもその大きさが載る**
    func testPinchChangesTheSizeThatIsSent() {
        let vote = StoryVoteDraft.new()
        let smaller = vote.scaled(by: 0.7)
        XCTAssertEqual(smaller.size, StoryVoteDraft.defaultSize * 0.7, accuracy: 1e-9)
        XCTAssertEqual(StoryPostText.vote(smaller).size, smaller.size, accuracy: 1e-9)
        XCTAssertEqual(vote.scaled(by: 2).size, StoryVoteDraft.defaultSize * 2, accuracy: 1e-9)
        // 問い・選択肢・位置は触らない
        XCTAssertEqual(smaller.question, vote.question)
        XCTAssertEqual(smaller.x, vote.x)
        XCTAssertEqual(smaller.y, vote.y)
    }

    /// 幅は送るときと同じ（0.03〜0.16）。画面でだけ大きく見えて送ると縮む、にしない
    func testPinchIsClampedToTheServerRange() {
        let vote = StoryVoteDraft.new()
        XCTAssertEqual(vote.scaled(by: 100).size, 0.16, accuracy: 1e-9)
        XCTAssertEqual(vote.scaled(by: 0.01).size, 0.03, accuracy: 1e-9)
        XCTAssertEqual(vote.scaled(by: 100).size, StoryPostText.vote(vote.scaled(by: 100)).size, accuracy: 1e-9)
    }

    /// 読めない倍率では変えない
    func testUnreadableFactorKeepsTheSize() {
        let vote = StoryVoteDraft.new()
        for f in [0, -1, Double.nan, Double.infinity] {
            XCTAssertEqual(vote.scaled(by: f), vote)
        }
    }

    // MARK: - 2本指で回す（2026-09-30・owner「回転もいる」）

    /// 回した角度が**整数の度**で札と送る形に載る（サーバーも整数に丸める）
    func testTwistRotatesAndIsSent() throws {
        let vote = StoryVoteDraft.new().rotated(byRadians: .pi / 6)   // 30度
        XCTAssertEqual(vote.rotate, 30)
        XCTAssertEqual(vote.asItem.place.rotate, 30)
        let json = String(decoding: try JSONEncoder().encode(StoryPostText.vote(vote)), as: UTF8.self)
        XCTAssertTrue(json.contains(#""rotate":30"#), json)
        // 足し算で続けて回せる・−180〜180 に畳む
        XCTAssertEqual(vote.rotated(byRadians: .pi).rotate, -150)
    }

    /// 0度は送らない（サーバーも 0 は書かない）。回して戻したら鍵ごと消える
    func testZeroRotationIsNotSent() throws {
        let back = StoryVoteDraft.new().rotated(byRadians: 0.3).rotated(byRadians: -0.3)
        XCTAssertNil(back.rotate)
        let json = String(decoding: try JSONEncoder().encode(StoryPostText.vote(back)), as: UTF8.self)
        XCTAssertFalse(json.contains("rotate"), json)
    }

    /// 傾きの欄を足す前に残した下書き（`rotate` の鍵が無い）もそのまま読める
    func testOldDraftWithoutRotateStillDecodes() throws {
        let old = #"{"question":"Q","optionA":"A","optionB":"B","x":0.5,"y":0.7,"size":0.05}"#
        let vote = try JSONDecoder().decode(StoryVoteDraft.self, from: Data(old.utf8))
        XCTAssertNil(vote.rotate)
        XCTAssertEqual(vote.asItem.place.rotate, 0)
    }

    /// 回しても大きさ・位置・文言は変わらない。読めない角度では変えない
    func testTwistKeepsEverythingElse() {
        let vote = StoryVoteDraft.new().scaled(by: 1.5)
        let turned = vote.rotated(byRadians: 1)
        XCTAssertEqual(turned.size, vote.size)
        XCTAssertEqual(turned.x, vote.x)
        XCTAssertEqual(turned.question, vote.question)
        XCTAssertEqual(vote.rotated(byRadians: .nan), vote)
    }
}

