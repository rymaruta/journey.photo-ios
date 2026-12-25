import Foundation

/// 「AI に頼む」の1往復（札 #652）。答えは**アプリの部品**で返す（観光スポットの札、地図のピン、みんなの写真、
/// 行きたい、旅行プランにする）。文は短い1かたまりだけ。
///
/// 端末の中だけに置く（`AskHistoryStore`）。サーバーに残さない。
struct AskExchange: Identifiable, Equatable, Codable {
    var id: String = UUID().uuidString
    let question: String
    var answer: AskAnswer
    /// 頼んだ時刻（AI に渡す直前のやりとりを今日のものだけにする・札 #678。前の版の控えには無い）
    var askedAt: Date? = nil
}

struct AskAnswer: Equatable, Codable {

    /// どこで答えたか（画面には出さない・2026-11-22 判断。AI を使ったかの判定と旅行プランの道に使う）
    enum Engine: String, Codable {
        /// この iPhone の中の AI（Foundation Models）
        case device
        /// サーバー（東京）の AI。Pro で、端末の AI が無い iPhone だけ
        case server
        /// AI を使わず、言葉の表と観光スポットの台帳で答えた
        case table
        /// 断った（AI を呼んでいない・回数も使っていない）
        case refused
    }

    /// 答えの状態（Components 06 の4つの状態に合わせる）
    enum State: String, Codable {
        case answered
        /// 合う観光スポットが無い
        case empty
        /// 台帳を読めなかった
        case failed
        /// 圏外（前に見た分だけで答えた）
        case offline
    }

    /// 引いたもの（答えの下の札。押しても使い方の頁は開かない・入口は設定の1か所だけ `HelpLink`）
    struct Source: Equatable, Codable, Hashable {
        enum Kind: String, Codable { case spots, photos, wishlist, trips, help }
        let kind: Kind
        let label: String
    }

    var engine: Engine
    var state: State = .answered
    /// 答えの文。観光スポットの札だけの答えでは空
    var text: String = ""
    /// 引けるものが無い質問に、一般的な知識で答えた（「一般的な答え」の印）
    var general = false
    /// 札に出す観光スポット（`spotId`・アプリが選んだ順）
    var spotIds: [String] = []
    /// 観光スポットごとの AI の理由（`spotId` → 1行・札の名前の下に出す）。AI の答えの「- 名前: 説明」の行を札に振り分けたもの
    /// （`AskAnswerShape`・札 #663）。前の版の控えには無いので nil を許す
    var reasons: [String: String]? = nil
    /// 観光スポットごとの現在地からの距離（km・近さで探したときだけ）
    var distances: [String: Double] = [:]
    /// みんなの写真（`Photo.id`・公開の写真だけ。押すと持ち主の写真の詳細へ）
    var photoIds: [String] = []
    var sources: [Source] = []
    /// 読み取りの札（「現在地から 30km」「夕方」）
    var chips: [String] = []
    /// 札の上の見出し（「夕方の案内がある観光スポット（3か所）」）
    var heading: String? = nil
    /// 1行の添え書き（台帳に無いこと、近さを使えなかったこと、AI を使えなかった理由）
    var note: String? = nil
    /// 「旅行プランにする」を出すか
    var offersPlan = false
    /// 答えの上の帯（回数を使い切った・サーバーの AI を休んでいる）
    var limit: AskLimitReason? = nil
    /// 空のときの言い替え（押すと条件を1つ外して、アプリが選び直す。AI は呼ばない）
    var relaxedQuery: String? = nil
    /// 答えの種類（2026-11-21 判断・札 #675 の答えの形）。前の版の控えには無いので nil を許す（札の有無でアプリが決める）
    var kind: AskAnswerKind? = nil
    /// 形が読めなかった（AI が札と言ったのに台帳に戻る番号が無い）。頭の文だけにし、次に頼めることは決まった3つ
    var unreadable: Bool? = nil
    /// 旅行プランの答え（流れ）。旅行プランの AI が作って保存したもの
    var plan: AskPlanAnswer? = nil
    /// 答えのもと（時期と光の数字と、その出どころ・`AskFacts`）。2026-12-15〜。前の版の控えには無いので nil を許す
    var facts: AskFactSheet? = nil
    /// 案内の文を読み切れないまま答えた（もう一度聞くよう伝えた）。控えに残さない: 残すと、聞き直しても同じ答えを出す
    var incomplete: Bool? = nil
    /// 打ち間違いを直したときと、前の質問の所の地名を引き継いだときの、答えの頭の1行（「「兼六園」で探しました」・`AskBrief.headLine`）。前の版の控えには無い
    var searchedFor: String? = nil
    /// AI を使った答えか（「AI の答えは間違うことがあります」を出す）
    var usedAI: Bool { engine == .device || engine == .server }

    // 2026-11-22 判断（owner「この文章出す意味ある？出すならもうちょいオフィシャルな感じにして」）: 答えごとの
    // 「どこで答えたか」の1行（device、server、table）はやめた。答えのたびに作りの言葉を出す意味は薄く、画面を重くする。
    // 端末の中かサーバーかは、利用者が知らなくても使える。サーバーに送ることは、送る前の同意の画面（`AIServerConsentSheet`）で知らせる

    /// 断りの答え（回数を使わない・何も引かない）
    static func refused(care: Bool) -> AskAnswer {
        AskAnswer(engine: .refused, text: care ? AskGuard.refusal + "\n" + AskGuard.careLine : AskGuard.refusal)
    }
}

/// AI に渡す前のやりとり（2026-12-01 判断・owner「回答になってないときある」）。続けて聞くと「そこ」「2つ目」が何か分からず、
/// 文脈が抜けていた。前の答えの文に、挙げた観光スポットの名前を足して渡す（端末の AI にもサーバーの AI にも）
enum AskContext {
    /// 挙げた所の名前の上限（字）
    static let namesLimit = 100

    /// 前の答えを渡す形（「文\n挙げた所: A、B、C」）。名前は `namesLimit` 字まで、名前の切れ目で切る
    static func answerText(_ a: AskAnswer, name: (String) -> String?) -> String {
        let ids = a.spotIds + (a.plan?.days.flatMap { $0 } ?? []).filter { !a.spotIds.contains($0) }
        var names: [String] = []
        var used = 0
        for id in ids {
            guard let n = name(id), !n.isEmpty, !names.contains(n) else { continue }
            let extra = n.count + (names.isEmpty ? 0 : 1)
            guard used + extra <= namesLimit else { break }
            names.append(n)
            used += extra
        }
        let text = AskAnswerShape.withSearched(a, a.text)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !names.isEmpty else { return text }
        let line = "挙げた所: " + names.joined(separator: "、")
        return text.isEmpty ? line : text + "\n" + line
    }

    /// AI に渡す往復（断った往復は外す。断りの1行を文脈にしない）
    static func turns(_ thread: [AskExchange], name: (String) -> String?) -> [AskService.Turn] {
        thread.filter { $0.answer.engine != .refused }
            .suffix(AskService.historyTurns)
            .map { AskService.Turn(question: $0.question, answer: answerText($0.answer, name: name)) }
    }
}

/// 「AI の答えは間違うことがあります」（答えの下にいつも）
enum AskText {
    /// 2026-11-23 owner 判断（「注釈長すぎる」）: owner が決めた文。「※」を付け、2文の間で改行して2行にする。
    /// 前の文（2026-11-21「※ AI による回答には誤りが含まれる場合があります。…公式の情報でご確認ください。」）は長かった
    static var disclaimer: String {
        L("AI の回答は間違えることがあります。\n営業時間や料金は公式の情報で確かめてください。",
          "AI answers can be wrong.\nCheck hours and prices with official sources.")
    }
    // 2026-11-23 owner 判断（「委託先とかの文章いらない」）: 「サーバーに送信し、委託先の AI で処理します」の知らせを画面から外した
    // （AI に頼むの下の欄、旅行プランの「AI で作る」の札、自分で頼むのシート、組み直しのチップ）。
    // 外部の AI に送ることの知らせと明示の許可は、初めて送る前の同意の画面（`AIServerConsent`・`AIServerConsentSheet`）で済んでいる
    // （App Store 審査ガイドライン 5.1.2(i)、プライバシーポリシー第9条）。同意の画面と、設定から取り消す行はそのまま残す
    /// 一般的な知識で答えたときの、答えの下の1文（2026-12-17 判断: 枠の札「一般的な答え」をやめて文にした）
    static var generalNote: String { L("アプリの中の情報ではなく、一般的な知識で答えています。", "Answered from general knowledge, not from info in the app.") }
    static var spotsSource: String { L("観光スポットの情報", "tourist spot info") }
    static var followUp: String { L("続けて聞く", "Ask a follow-up") }
    static var makePlan: String { L("旅行プランにする", "Make a trip plan") }
    static var loading: String { L("答えを用意しています", "Preparing an answer") }
    static var emptyTitle: String { L("合う観光スポットがありません", "No matching spots") }
    static var failedTitle: String { L("観光スポットを読み込めませんでした", "Couldn't load the spots") }
    static var failedDetail: String { L("通信が途切れたようです。前に見た分はそのまま残っています。", "The connection seems to have dropped. What you've seen is still here.") }
    static var offlineLine: String { L("圏外なので AI に聞けません。言葉で読んで、前に見た観光スポットから選びました", "You're offline, so AI isn't available. Picked from spots you've already seen.") }
    static var signedOutLine: String { L("ログインすると AI に聞けます。いまは言葉で読んで探しました", "Sign in to ask AI. This time we searched by reading your words.") }
    /// サーバーの AI への送信を「やめる」と答えた回（2026-11-22 判断・`AIServerConsent`）
    static var consentDeclinedLine: String { L("AI に送らずに、言葉で読んで探しました", "Not sent to AI. We searched by reading your words.") }
    static var noDeviceAILine: String { L("この iPhone では AI に聞けないため、言葉で探しました", "AI isn't available on this iPhone, so we searched by your words.") }
    static var unansweredLine: String { L("この質問は AI でないと答えられません。", "Only AI can answer this question.") }
    static var silentLine: String { L("AI が答えなかったので、言葉で読んで探しました", "AI didn't answer, so we searched by reading your words.") }
    /// AI が答えられず、観光スポットの札も使い方の頁も出せなかったとき（その場で「もう一度」を出す・2026-12-01 判断）。
    /// 前は「この質問は AI でないと答えられません。」と出し、AI に聞いたのに AI でないとと言う、答えにならない形だった
    static var aiFailedLine: String { L("いまは AI が答えられませんでした", "AI couldn't answer right now") }
    static var aiRetryLine: String { L("もう一度押すと、AI に聞き直します。", "Tap to ask AI again.") }

    /// 失敗の帯の見出しと説明（旅行プランは作り直し、AI が答えられなかった回は聞き直し）
    static func failedBanner(_ a: AskAnswer) -> (title: String, message: String) {
        if a.kind == .plan { return (a.text, L("もう一度押すと作り直します。", "Tap to try again.")) }
        if !a.text.isEmpty { return (a.text, aiRetryLine) }
        return (failedTitle, failedDetail)
    }
    /// 案内の文がまだ届いていない所がある（2026-12-23 判断・「合う所はありませんでした」と言い切らない）
    static var stillLoadingLine: String { L("まだ読み込み中の所があります。少し待ってから、もう一度聞いてください", "Some spots are still loading. Please wait a moment and ask again.") }
    static var unreadOfflineLine: String { L("圏外なので、まだ読み込めていない所があります。つながってから、もう一度聞いてください", "You're offline, so some spots haven't loaded yet. Please ask again once you're back online.") }
    static var noLocationLine: String { L("現在地が分からないので、近さでは絞っていません", "Couldn't get your location, so results aren't sorted by distance.") }
    /// 答えのもとの箱の眉ラベル（`AskFactsBox`）
    static var factsTitle: String { L("答えのもと", "Where this comes from") }
    static var weeklyLine: String { L("観光スポットの情報に週ごとの見頃は無いので、季節の案内がある所を出しました", "Spot info has no weekly timing, so these have notes for the season.") }

    /// 「現在地から 30km」
    static func nearChip(km: Int) -> String { L("現在地から \(km)km", "Within \(km) km") }
    /// 「8km」（札の距離）
    static func distance(_ km: Double) -> String {
        km < 1 ? L("1km 未満", "< 1 km") : L("\(Int(km.rounded()))km", "\(Int(km.rounded())) km")
    }
}

/// 打った文をサーバーへ送りそうな人か（2026-11-22 判断）。送る前の同意（`AskEngine.Backend.serverLikely`）が使う。
///
/// 2026-11-23: 画面の知らせ（「委託先の AI で処理します」）は外した（`AskText` の注記）。この見立ては同意を聞くかどうかにだけ使う。
/// サーバーに送るのは「ログインしていて、端末の AI が使えない iPhone」で、Pro か管理者のときだけ
/// （AI に頼むは `AskEngine` の 5b、旅行プランは `TripAIRunner.mayUseServer`）。
/// - ログインしていない、端末の AI が使える iPhone では送らない
/// - 管理者、プロフィールで Pro、サーバーの回数で Pro か管理者のどれかなら送りそう
/// - **無料と分かっているときだけ送らない**（プロフィールで無料、またはプロフィールが読めず回数で無料）
/// - どれも分からない（プロフィールの読み込みが遅い、失敗した）間は送りそうとみる（聞く側に倒す）
enum AskServerNotice {
    static func shows(signedIn: Bool, deviceAI: Bool, tier: String?, profilePro: Bool?, admin: Bool) -> Bool {
        guard signedIn, !deviceAI else { return false }
        if admin || profilePro == true || tier == "pro" || tier == "admin" { return true }
        if profilePro == false { return false }
        if let tier, !tier.isEmpty { return false }
        return true
    }
}

/// AI の答えの文を、短い文と札の理由に分ける（2026-11-20 判断・札 #663）。
///
/// owner「結果が見づらいな。。」（1.1.107 の実機）: 「おすすめの」と頼むと、答えの欄に「- 愛知県庁本庁舎: 秋や冬の朝に…」の行が
/// 8行、ひとかたまりの文で出ていた。決まりは「答えは部品（札）で返す。文は短い1かたまりだけ」。
/// - 文は**はじめの1〜2文、80字まで**。超えたら文の切れ目（。！？、なければ「、」）で切る
/// - 「- 名前: 説明」（「・」「•」「*」、番号付きも）の行は、名前が札の観光スポットに合えば、その札の理由（1行）にする
/// - **札に無い名前の行は出さない**（台帳に無い所を AI が作った恐れがある）
/// - 端末の AI の答えにもサーバーの答えにも使う（サーバーは変えない）
///
/// 2026-12-01 判断（owner「AI機能の品質上げたいね。回答になってないときある」）: 札の無い文だけの答え（種類が text と steps）は、
/// 合わない箇条も文として残す（`shape(_:spots:textOnly:)`）。
///
/// 2026-12-15 判断（owner「AIに頼むの結果の文章も途中で切れるのではなく表示されて欲しい」・札 #938）: AI の答えの文は
/// **字数で切らない**。前は札のある答えを 80 字、文だけの答えを 300 字で切り、「…」で終わったり後ろの行が消えたりしていた。
/// 長さは AI への頼み（端末は 60 字と 300 字、サーバーは 120〜200 字）で決め、画面では言い切った文を全部出す。
/// 札のある答えで箇条の行を文に混ぜない決まり（台帳に無い所を AI が作った恐れ）は今までどおり
///
/// 2026-12-17 判断（owner「書式的なのがきらい」）: 文だけの答えも箇条や番号で返さず、普通の文にそろえる（`AskSpeech`）
enum AskAnswerShape {

    // MARK: - 頭の文

    // 2026-12-17 判断（owner「書式的なのがきらい」「レイアウトと改善して」）: 頭の文を明朝 20pt の見出しの形で出すのをやめ、
    // 答えの文はいつも本文の字の普通の段落で出す（`AskReply`・デザインの板 頁24 の答えの文と同じ 15、行の高さ 1.7）。
    // 字の大きさを長さで変える決まり（20pt と 18pt）と、長い答えだけ札の箱に入れる決まりは要らなくなったので消した

    /// 観光スポットの札のある答えの、札の上の文。AI の答えは AI の文、AI を使わない答え（使い切った、圏外）は
    /// アプリの決まり文（「秋に向く所を2つ選びました。」）
    static func leadLine(_ a: AskAnswer) -> String? {
        // 2026-11-21 判断（札 #675 の答えの形・版3「圏外と使い切った」）: AI を使わずに札を選んだ答え（圏外、使い切った、
        // ログインしていない）は、形はそのまま、頭の文はアプリの決まり文（「秋に向く所を2つ選びました。」）
        if !a.usedAI, a.engine != .refused, !a.spotIds.isEmpty, a.kind != .plan {
            let labels = ShootingTime.Season.allCases.map(\.label)
            let season = a.chips.first { labels.contains($0) }
            return AskLeadCheck.pickedLine(count: a.spotIds.count, season: season)
        }
        if a.usedAI, !a.text.isEmpty { return a.text }
        if let heading = a.heading, !heading.isEmpty { return heading }
        if !a.text.isEmpty { return a.text }
        return nil
    }

    /// 答えの頭の文に、何で探したかの1行を付ける（`searchedFor`）
    static func withSearched(_ a: AskAnswer, _ line: String?) -> String? {
        let lines = [a.searchedFor, line].compactMap { $0 }.filter { !$0.isEmpty }
        return lines.isEmpty ? line : lines.joined(separator: "\n")
    }

    struct Shaped: Equatable {
        var lead: String
        var reasons: [String: String]
    }

    /// `textOnly`: 札の無い文だけの答え（種類が text と steps）。合わない箇条も文として残す（`AskSpeech` が普通の文にする）
    static func shape(_ text: String, spots: [OfficialSpot], textOnly: Bool = false) -> Shaped {
        var leadLines: [String] = []
        var reasons: [String: String] = [:]
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if let item = listItem(line), let spot = match(item.name, in: spots) {
                if reasons[spot.spotId] == nil, !item.reason.isEmpty { reasons[spot.spotId] = item.reason }
                continue
            }
            // 印の無い行でも「名前: 説明」で名前が札に合えば理由にする（AI が印を付け忘れた形）
            if !hasListMark(line), let pair = namePair(line), let spot = match(pair.name, in: spots) {
                if reasons[spot.spotId] == nil, !pair.reason.isEmpty { reasons[spot.spotId] = pair.reason }
                continue
            }
            // 札のある答えでは、札に合わない箇条は文に混ぜない（台帳に無い所を AI が作った恐れがある）
            if hasListMark(line), !textOnly { continue }
            leadLines.append(line)
        }
        let joined = leadLines.joined(separator: "\n")
        return Shaped(lead: textOnly ? AskSpeech.plain(joined) : lead(joined), reasons: reasons)
    }

    /// 札のある答えの頭の文。1つの段落の普通の文にし、箇条へつなぐ終わり（「次の通りです:」）は句点にする
    /// （字数では切らない・2026-12-15 判断）
    static func lead(_ text: String) -> String {
        // 太字だけの行（「**おすすめ**」）を見出しと見分けるので、太字の印を外す前に文にそろえる
        let plain = stripMarkup(AskSpeech.plain(text))
        return plain.replacingOccurrences(of: "\n", with: AskSpeech.isEnglish(plain) ? " " : "")
    }

    /// はじめの1文（畳んだ答えの1行や、台帳の案内を札に添えるとき）。句点は残す
    static func firstSentence(_ text: String) -> String {
        splitSentences(text.trimmingCharacters(in: .whitespacesAndNewlines)).first ?? ""
    }

    /// 札の観光スポットに添える文: AI の理由があれば全部、無ければ台帳の案内のはじめの1文（2026-12-15 判断）。
    /// 札の並びでは行数で切らず、どの札も最も長い文の高さにそろえる（`AskSpotCard.reasonSlots`）
    static func cardReason(ai: String?, guide: String?) -> String? {
        if let ai = ai?.trimmingCharacters(in: .whitespacesAndNewlines), !ai.isEmpty { return ai }
        let first = firstSentence(guide ?? "")
        return first.isEmpty ? nil : first
    }

    static func splitSentences(_ t: String) -> [String] {
        var out: [String] = []
        var cur = ""
        for ch in t {
            cur.append(ch)
            if "。！？!?".contains(ch) {
                out.append(cur.trimmingCharacters(in: .whitespaces))
                cur = ""
            }
        }
        let rest = cur.trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { out.append(rest) }
        return out
    }

    /// 箇条の行（「- 名前: 説明」「・名前：説明」「1. 名前: 説明」）
    static func listItem(_ line: String) -> (name: String, reason: String)? {
        guard hasListMark(line) else { return nil }
        return namePair(dropListMark(line))
    }

    static func hasListMark(_ line: String) -> Bool {
        dropListMark(line) != line
    }

    static func dropListMark(_ line: String) -> String {
        var t = Substring(line)
        if let first = t.first, "-・•*●○◆■▪︎–—".contains(first) {
            t = t.dropFirst()
            // 「**名前**」の頭の「*」は印ではない
            if first == "*", t.first == "*" { return line }
        } else {
            let digits = t.prefix { $0.isNumber }
            guard !digits.isEmpty else { return line }
            let after = t.dropFirst(digits.count)
            guard let mark = after.first, ".)．、）".contains(mark) else { return line }
            t = after.dropFirst()
        }
        return String(t).trimmingCharacters(in: .whitespaces)
    }

    /// 「名前: 説明」（半角、全角のコロン）。名前は40字まで
    static func namePair(_ line: String) -> (name: String, reason: String)? {
        guard let colon = line.firstIndex(where: { $0 == ":" || $0 == "：" }) else { return nil }
        let name = stripMarkup(String(line[..<colon])).trimmingCharacters(in: .whitespaces)
        let reason = stripMarkup(String(line[line.index(after: colon)...])).trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name.count <= 40 else { return nil }
        return (name, reason)
    }

    static func stripMarkup(_ text: String) -> String {
        text.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "「", with: "").replacingOccurrences(of: "」", with: "")
    }

    /// 名前を札の観光スポットに当てる（字の幅と空白をそろえて同じ、無ければ2字以上でどちらかがもう片方を含む）
    static func match(_ name: String, in spots: [OfficialSpot]) -> OfficialSpot? {
        let key = normalized(name)
        guard key.count >= 2 else { return nil }
        if let exact = spots.first(where: { normalized($0.name) == key }) { return exact }
        let partial = spots.filter {
            let n = normalized($0.name)
            return n.count >= 2 && (n.contains(key) || key.contains(n))
        }
        return partial.max { normalized($0.name).count < normalized($1.name).count }
    }

    static func normalized(_ s: String) -> String {
        SearchSentence.fold(stripMarkup(s)).lowercased().filter { !$0.isWhitespace }
    }
}
