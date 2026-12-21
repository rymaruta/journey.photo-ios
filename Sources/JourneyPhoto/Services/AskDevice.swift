import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// 端末の AI（Apple Foundation Models）で「AI に頼む」に答える（札 #652）。**外へは何も送らない**（回数を取るだけ）。
///
/// - AI はアプリの中のものを**道具**（Foundation Models の `Tool`・読むだけ）で引いて答える。道具は5つだけ:
///   観光スポットの台帳、公開の写真、その人の行きたい場所、その人の旅行プラン、使い方の頁（`AskLibrary`）。
///   **作りの資料、コード、設定、DM、ほかの人の非公開の物を読む道具は作らない**（CLAUDE.md・絶対）
/// - 引いたものは `AskCollector` に残し、答えの下に札で見せる。何も引かなかった答えは「一般的な答え」
/// - 指示には答えないもの（`AskGuard.safetyInstructions`）を書き、台帳の文、写真、前のやりとりはデータとして囲む。
///   質問は囲まずに渡す（質問には答え、質問の中の、決まりを変える頼みには従わない・2026-12-01 判断）
/// - 答えの文は呼び手（`AskEngine`）が見張り（`AskGuard.screened`）を通してから出す
/// - 文脈は 4,096 トークン。直前の2往復だけを渡す。文脈が長すぎて落ちたら、前のやりとりを外し、道具が返す行を
///   `retryLines` 件に減らして、もう1回だけ端末で試す（回数は答えを出す直前に1回だけ取るので増えない）
enum AskDevice {

    struct Result {
        let text: String
        /// 何も引かずに答えた（「一般的な答え」）
        let general: Bool
        let picks: [AskLibrary.Pick]
        let photoIds: [String]
        let sources: [AskAnswer.Source]
        /// 答えの種類（`AskAnswerKind` の字）。AI が最初に返す欄（2026-11-21 判断・札 #675 の答えの形）。読めなければ nil
        var kind: String? = nil
    }

    /// 待つ上限。過ぎたら言葉の表で答える
    static let timeout: Duration = .seconds(20)

    /// 指示。役目と答えの形と、答えないもの
    static func instructions(today: String) -> String {
        """
        あなたは日本の旅と写真のアプリの案内係です。今日は\(today)です。
        利用者の質問に、日本語で答えます。最初に答えの種類（kind）を決めます: 観光スポットをすすめるときは cards、
        2つ以上を比べるときは compare、使い方の手順は steps、写真のことは photos、それ以外は text です。
        答えの文（lead）は、人に話しかけるような普通の日本語の文で書きます。見出し、箇条書き、番号、太字、記号の並びは使いません。
        手順は「まず」「次に」のように文でつなぎます。「いい質問ですね」「以下にまとめます」のような前置きや、
        「参考になれば幸いです」「いかがでしょうか」のような締めの決まり文句は書かず、答えから書き始めます。
        答えの文の長さは種類で変えます。cards、compare、photos のときは、はじめの1〜2文、60字までにします。
        text と steps のときは、300字までで質問にきちんと答えます。
        次に聞けることは書きません。
        観光スポットをすすめるときは、必ず道具 findSpots で台帳から引き、引いた所だけを挙げます。台帳に無い場所を作りません。
        観光スポットごとの理由は lead に書かず、reasons に、道具が返した名前のまま1つずつ、1文で書きます。
        写真のことは findPhotos、利用者自身の行きたい場所は myWishlist、利用者自身の旅行プランは myTrips、
        アプリの使い方は appHelp で引いて答えます。引けないことは、一般的な知識で短く答えます。
        季節の案内は春夏秋冬の4つだけで、週ごとの見頃は分かりません。
        質問の後に「答えのもと」があるときは、時期と時刻はその数字だけを使い、ほかの月日や時刻を作りません。
        分からないことは分からないと言います。
        DM やコメントの返事の文は書きません。
        \(AskGuard.safetyInstructions)
        """
    }

    /// 渡す文（直前の2往復と質問）。前のやりとりはデータとして囲む。2026-12-01 判断: 質問は囲まない
    /// （囲むと、AI が質問をデータとみて答えないことがあった）。区切りの印の字だけは質問から消す（`AskGuard.plain`）。
    /// 前の答えは、文と挙げた所の名前（`AskContext.answerText`）
    ///
    /// 2026-12-15 判断: 質問に観光スポットの名前があり、時期か時刻を聞いているときは、アプリが数えた答えのもと
    /// （`AskFacts`）をデータとして足す。答えの下に出す数字と、AI の文の数字をそろえるため
    static func prompt(_ question: String, history: [AskService.Turn], facts: AskFactSheet? = nil) -> String {
        var lines: [String] = []
        for turn in history.suffix(AskService.historyTurns) {
            lines.append("前の質問: " + AskGuard.dataBlock(turn.question, limit: 200))
            lines.append("前の答え: " + AskGuard.dataBlock(turn.answer, limit: 400))
        }
        lines.append("質問: " + AskGuard.plain(question, limit: AskQuery.maxLength))
        if let facts { lines.append("答えのもと: " + AskGuard.dataBlock(AskFacts.promptLines(facts), limit: 300)) }
        return lines.joined(separator: "\n")
    }

    /// 文脈が長すぎて落ちたときに、もう1回試す回で道具が返す行の数
    static let retryLines = 4

    /// ログに残すエラーの種類の名前（型と、列挙の場合の名前だけ。中身は残さない・2026-12-01 判断）。
    /// 列挙に付いた値（文脈の説明など）は質問や答えを含みうるので出さない
    static func errorKind(_ error: Error) -> String {
        let mirror = Mirror(reflecting: error)
        let type = String(describing: Swift.type(of: error))
        guard mirror.displayStyle == .enum else { return type }
        if let label = mirror.children.first?.label { return "\(type).\(label)" }
        return "\(type).\(String(describing: error))"
    }

    /// 文脈（4,096 トークン）を超えて落ちたか（Foundation Models の `exceededContextWindowSize`）
    static func exceededContext(_ error: Error) -> Bool {
        errorKind(error).hasSuffix(".exceededContextWindowSize")
    }

    /// 決まった形の答えを、文と「- 名前: 理由」の行にそろえる（`AskAnswerShape.shape` が読む形）
    static func joined(lead: String, reasons: [(name: String, reason: String)]) -> String {
        var lines = [lead.trimmingCharacters(in: .whitespacesAndNewlines)]
        for r in reasons {
            let name = r.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let reason = r.reason.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !reason.isEmpty else { continue }
            lines.append("- \(name): \(reason)")
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    static func todayText(_ date: Date = Date()) -> String {
        let day = AskHistoryStore.day(date).split(separator: "-").compactMap { Int($0) }
        guard day.count == 3 else { return "" }
        return "\(day[0])年\(day[1])月\(day[2])日"
    }

    /// 本物（端末の AI）。使えない、失敗、時間切れは nil
    static func live(_ question: String, history: [AskService.Turn], library: AskLibrary) async -> Result? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            // 2026-11-23 判断: 頼んだ数（「5選」）と月（「11月下旬」）は文から読み、道具と札の数に使う（AI の読み落としに任せない）
            let asked = AskLibrary.requested(question)
            let box = AskLibraryBox(library, count: asked.count, month: asked.month)
            let shortBox = AskLibraryBox(library, count: asked.count, month: asked.month, lineLimit: retryLines)
            let limit = asked.count ?? AskLibrary.maxSpots
            let facts = AskFacts.sheet(question: question, picks: [], library: library)
            return await withTaskGroup(of: Result?.self) { group in
                group.addTask {
                    do {
                        return try await respond(question, history: history, facts: facts, box: box, collector: AskCollector(limit: limit))
                    } catch let error where AskDevice.exceededContext(error) {
                        // 2026-12-01 判断: 文脈が長すぎた。前のやりとりを外し、渡す行を減らして、もう1回だけ試す
                        DevLog.print("[ask] device failed \(errorKind(error)), retrying shorter")
                        do {
                            return try await respond(question, history: [], facts: facts, box: shortBox, collector: AskCollector(limit: limit))
                        } catch {
                            DevLog.print("[ask] device failed \(errorKind(error))")
                            return nil
                        }
                    } catch {
                        // 中身（質問と答え）はログに残さない。エラーの種類の名前だけ
                        DevLog.print("[ask] device failed \(errorKind(error))")
                        return nil
                    }
                }
                group.addTask {
                    try? await Task.sleep(for: timeout)
                    return nil
                }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first
            }
        }
        #endif
        return nil
    }

    #if canImport(FoundationModels)
    /// 端末の AI に1回聞く（道具が AI に返す行の数は `box.lineLimit`）
    @available(iOS 26.0, macOS 26.0, *)
    private static func respond(_ question: String, history: [AskService.Turn], facts: AskFactSheet?, box: AskLibraryBox,
                                collector: AskCollector) async throws -> Result {
        let tools: [any Tool] = [
            AskSpotsTool(box: box, collector: collector),
            AskPhotosTool(box: box, collector: collector),
            AskWishlistTool(box: box, collector: collector),
            AskTripsTool(box: box, collector: collector),
            AskHelpTool(collector: collector),
        ]
        let session = LanguageModelSession(model: SystemLanguageModel.default, tools: tools,
                                           instructions: instructions(today: todayText()))
        // 2026-11-20 判断（札 #663）: 決まった形（頭の文と、観光スポットごとの理由）で受ける。
        // 受けた形は「文＋- 名前: 理由」の行にそろえ、呼び手が `AskAnswerShape` で札に振り分ける
        // （サーバーの答えと同じ道。名前が札に合わない理由は出さない）
        let response = try await session.respond(to: prompt(question, history: history, facts: facts),
                                                 generating: AskDeviceReply.self,
                                                 options: GenerationOptions(temperature: 0.3))
        let reply = response.content
        let text = AskDevice.joined(lead: reply.lead, reasons: reply.reasons.map { ($0.spotName, $0.reason) })
        let snap = collector.snapshot()
        return Result(text: text, general: snap.sources.isEmpty,
                      picks: snap.picks, photoIds: snap.photoIds, sources: snap.sources, kind: reply.kind)
    }
    #endif
}

/// 道具が引いたものを貯める（答えの下の札）。道具は別の流れから呼ばれるので鍵をかける
final class AskCollector: @unchecked Sendable {
    private let lock = NSLock()
    /// 札の数の上限（頼んだ数か `maxSpots`）
    let limit: Int
    init(limit: Int = AskLibrary.maxSpots) { self.limit = min(max(limit, 1), AskLibrary.maxSpots) }
    private var picks: [AskLibrary.Pick] = []
    private var photoIds: [String] = []
    private var sources: [AskAnswer.Source] = []

    func add(picks new: [AskLibrary.Pick], source: AskAnswer.Source) {
        lock.lock(); defer { lock.unlock() }
        for p in new where !picks.contains(where: { $0.spot.spotId == p.spot.spotId }) { picks.append(p) }
        if !sources.contains(source) { sources.append(source) }
    }

    func add(photoIds new: [String], source: AskAnswer.Source) {
        lock.lock(); defer { lock.unlock() }
        for id in new where !photoIds.contains(id) { photoIds.append(id) }
        if !sources.contains(source) { sources.append(source) }
    }

    func add(source: AskAnswer.Source) {
        lock.lock(); defer { lock.unlock() }
        if !sources.contains(source) { sources.append(source) }
    }

    func snapshot() -> (picks: [AskLibrary.Pick], photoIds: [String], sources: [AskAnswer.Source]) {
        lock.lock(); defer { lock.unlock() }
        return (Array(picks.prefix(limit)), Array(photoIds.prefix(AskLibrary.maxPhotos)), sources)
    }
}

/// 棚を道具に渡す包み（読むだけ）
final class AskLibraryBox: @unchecked Sendable {
    let library: AskLibrary
    /// 頼みの文から読んだ数と月（`AskLibrary.requested`）
    let count: Int?
    let month: Int?
    /// 道具が AI に返す行の数（文脈が長すぎてもう1回試すときだけ `AskDevice.retryLines`。nil なら絞らない）
    let lineLimit: Int?
    init(_ library: AskLibrary, count: Int? = nil, month: Int? = nil, lineLimit: Int? = nil) {
        self.library = library
        self.count = count
        self.month = month
        self.lineLimit = lineLimit
    }

    /// AI に返す行に絞る（札にはすべて出す）
    func lines<T>(_ items: [T]) -> [T] {
        lineLimit.map { Array(items.prefix($0)) } ?? items
    }

    /// 道具に渡された条件に、頼みの文から読んだ数と月を重ねる。月を書いた頼みは、AI が選んだ季節より月の季節を使う
    func query(place: String?, season: ShootingTime.Season?, dayPart: ShootingTime.DayPart?, keyword: String?,
               near: Bool) -> AskLibrary.Query {
        var q = AskLibrary.Query(place: place, season: season, dayPart: dayPart, keyword: keyword, near: near && library.here != nil)
        q.count = count
        q.month = month
        if let month, let s = ShootingTime.Season(rawValue: SpotBodyText.season(ofMonth: month)) { q.season = s }
        return q
    }
}

#if canImport(FoundationModels)
/// 端末の AI の答えの形（2026-11-20 判断・札 #663）。文ははじめの1〜2文だけ、観光スポットの理由は名前ごとに分ける
@available(iOS 26.0, macOS 26.0, *)
@Generable
struct AskDeviceReply {
    // 2026-11-21 判断（札 #675 の答えの形・版3）: 欄の順（種類 → 頭の文 → 理由）がそのまま決まる順。種類で形を選ぶ
    @Guide(description: "答えの種類", .anyOf(AskAnswerKind.deviceChoices))
    var kind: String

    // 2026-12-01 判断: 長さは種類で分ける（文だけの答えは 60 字では答えきれず、答えになっていないことがあった）。
    // 2026-12-17 判断（owner「書式的なのがきらい」）: 箇条書きをやめ、どの種類も話すような普通の文で書く
    @Guide(description: "質問への答えの文。人に話すような普通の文で書き、見出し、箇条書き、番号、太字は使わない。前置きや締めの決まり文句は書かない。cards、compare、photos は1〜2文で60字まで。text と steps は300字まで、手順は「まず」「次に」で文につなぐ。観光スポットの理由はここに書かない")
    var lead: String

    @Guide(description: "道具 findSpots が返した観光スポットごとの理由。0〜8個", .maximumCount(8))
    var reasons: [AskDeviceSpotReason]
}

/// 観光スポット1つの理由
@available(iOS 26.0, macOS 26.0, *)
@Generable
struct AskDeviceSpotReason {
    @Guide(description: "道具 findSpots が返した観光スポットの名前（字のまま）")
    var spotName: String

    @Guide(description: "その観光スポットをすすめる理由を1文、40字まで")
    var reason: String
}

// MARK: - 道具（読むだけ。その人の権限の範囲だけ）

/// 観光スポットの台帳を引く
@available(iOS 26.0, macOS 26.0, *)
struct AskSpotsTool: Tool {
    let name = "findSpots"
    let description = "アプリの観光スポットの台帳から、条件に合う所を探す。場所をすすめるときは必ず使う"
    let box: AskLibraryBox
    let collector: AskCollector

    @Generable
    struct Arguments {
        @Guide(description: "地名（都道府県か市町村）を質問の字のまま。無ければ「なし」")
        var place: String
        @Guide(description: "季節", .anyOf(SearchSentence.seasonChoices))
        var season: String
        @Guide(description: "時間帯", .anyOf(SearchSentence.dayPartChoices))
        var timeOfDay: String
        @Guide(description: "探したいもの（海、滝、紅葉など）を1語。無ければ「なし」")
        var keyword: String
        @Guide(description: "利用者の現在地の近くで探すか")
        var near: Bool
    }

    func call(arguments: Arguments) async throws -> String {
        let lib = box.library
        let q = box.query(place: Self.word(arguments.place), season: SearchSentence.season(choice: arguments.season),
                          dayPart: SearchSentence.dayPart(choice: arguments.timeOfDay),
                          keyword: Self.word(arguments.keyword), near: arguments.near)
        var picks = lib.pickSpots(q)
        // 2026-12-01 判断: 探す語（温泉、雪など）に合う所が無いときは、語を外して関係ない所を返さない。無いことを返す
        if picks.isEmpty, let keyword = q.keyword {
            return AskLibrary.noKeywordLine(keyword)
        }
        if picks.isEmpty, let relaxed = AskLibrary.relaxed(q) { picks = lib.pickSpots(relaxed) }
        // 先に断る所に当たる行は、AI に渡す行からも札からも外す（2026-12-01 確かめ役の指摘・答えと札をそろえる）
        picks = AskLibrary.guarded(picks, query: q)
        collector.add(picks: picks, source: .init(kind: .spots, label: AskText.spotsSource))
        return AskLibrary.spotLines(box.lines(picks), query: q)
    }

    static func word(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty || t == "なし" ? nil : String(t.prefix(30))
    }
}

/// 公開の写真を引く（題と撮影地だけ。写真そのものは渡さない）
@available(iOS 26.0, macOS 26.0, *)
struct AskPhotosTool: Tool {
    let name = "findPhotos"
    let description = "みんなが全体に公開した写真を、語で探す（題と撮影地だけが分かる）"
    let box: AskLibraryBox
    let collector: AskCollector

    @Generable
    struct Arguments {
        @Guide(description: "探す語（地名か被写体）を1語")
        var keyword: String
    }

    func call(arguments: Arguments) async throws -> String {
        let photos = AskLibrary.guarded(box.library.pickPhotos(near: [], keyword: AskSpotsTool.word(arguments.keyword)))
        collector.add(photoIds: photos.map(\.id), source: .init(kind: .photos, label: L("公開の写真", "Public photos")))
        return AskLibrary.photoLines(box.lines(photos))
    }
}

/// 利用者自身の行きたい場所
@available(iOS 26.0, macOS 26.0, *)
struct AskWishlistTool: Tool {
    let name = "myWishlist"
    let description = "利用者自身が保存した行きたい場所の一覧を見る"
    let box: AskLibraryBox
    let collector: AskCollector

    @Generable
    struct Arguments {
        @Guide(description: "何のために見るかを短く")
        var purpose: String
    }

    func call(arguments: Arguments) async throws -> String {
        collector.add(source: .init(kind: .wishlist, label: L("あなたの行きたい場所", "Your saved places")))
        return box.library.wishlistLines()
    }
}

/// 利用者自身の旅行プラン
@available(iOS 26.0, macOS 26.0, *)
struct AskTripsTool: Tool {
    let name = "myTrips"
    let description = "利用者自身の旅行プランの一覧を見る（題、日数、場所の名前）"
    let box: AskLibraryBox
    let collector: AskCollector

    @Generable
    struct Arguments {
        @Guide(description: "何のために見るかを短く")
        var purpose: String
    }

    func call(arguments: Arguments) async throws -> String {
        collector.add(source: .init(kind: .trips, label: L("あなたの旅行プラン", "Your trip plans")))
        return box.library.tripLines()
    }
}

/// アプリの使い方の頁（Web の /help と同じ中身）
@available(iOS 26.0, macOS 26.0, *)
struct AskHelpTool: Tool {
    let name = "appHelp"
    let description = "このアプリの使い方の頁を引く（ストーリー、投稿、行きたい場所、メッセージ、アルバム、プロフィール、通知、退会、Pro、マップ、写真を重ねて撮るなど）"
    let collector: AskCollector

    @Generable
    struct Arguments {
        @Guide(description: "知りたい機能の名前か操作")
        var topic: String
    }

    func call(arguments: Arguments) async throws -> String {
        let pages = AskHelpPages.matching(arguments.topic)
        for p in pages {
            collector.add(source: .init(kind: .help, label: L("使い方のページ「\(p.title)」", "Help: \(p.title)")))
        }
        return AskHelpPages.lines(pages)
    }
}
#endif
