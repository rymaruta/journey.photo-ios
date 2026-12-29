import Foundation

// Pro（定期購入）の決まり。**StoreKit を読まない**——Linux の模型でもテストできるように、
// 商品の名前・プラン・購入者の印（appAccountToken）・画面の文字の計算だけをここに置く。
// StoreKit に触るのは `StoreService.swift`。

/// Pro のプラン。**並びは板 63 のとおり**（左が1年ごと・選んである方、右が月ごと）
enum ProPlan: String, CaseIterable, Identifiable, Equatable {
    case yearly, monthly

    var id: String { rawValue }

    /// 商品の名前の末尾（`<接頭辞>.pro.yearly`）
    var productSuffix: String { "pro.\(rawValue)" }

    /// 板の札の上の行（「1年ごと」「月ごと」）
    var cycleLabel: String {
        switch self {
        case .yearly: return L("1年ごと", "Yearly")
        case .monthly: return L("月ごと", "Monthly")
        }
    }

    /// 値段に付ける単位（「¥5,000 / 年」）
    var perUnit: String {
        switch self {
        case .yearly: return L("年", "year")
        case .monthly: return L("月", "month")
        }
    }

    /// 設定の行の頭（「月 ¥500」「年 ¥5,000」）
    var shortUnit: String {
        switch self {
        case .yearly: return L("年", "Yearly")
        case .monthly: return L("月", "Monthly")
        }
    }

    /// App Store Connect に置く値段（円）。**画面には StoreKit の値段を出す**——これは
    /// 商品が読めないとき（圏外・シミュレータ）に板どおりの値段を見せるためだけのもの
    var listPriceYen: Int {
        switch self {
        case .yearly: return 5_000
        case .monthly: return 500
        }
    }

    /// 商品が読めないときの値段の字（「¥5,000」）
    var fallbackPrice: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        formatter.usesGroupingSeparator = true
        return "¥" + (formatter.string(from: NSNumber(value: listPriceYen)) ?? String(listPriceYen))
    }

    /// 札の値段の行（「¥5,000 / 年」）
    func priceLine(displayPrice: String?) -> String {
        "\(displayPrice ?? fallbackPrice) / \(perUnit)"
    }
}

/// 商品の名前（App Store Connect の Product ID）。
///
/// **接頭辞はアプリの束の名前**（本番 `com.journeyphoto.JourneyPhoto`・staging は `….staging`）。
/// Info.plist の `JPStoreProductPrefix`（xcconfig の `JP_BUNDLE_ID`）から読み、無ければ束の名前。
/// staging と本番は App Store Connect では別のアプリなので、商品も別の名前になる
enum ProProducts {

    /// グループ名（App Store Connect のサブスクリプショングループ）。画面には出さない
    static let groupName = "Journey Photo Pro"

    static func productID(_ plan: ProPlan, prefix: String) -> String {
        "\(prefix).\(plan.productSuffix)"
    }

    static func allIDs(prefix: String) -> [String] {
        ProPlan.allCases.map { productID($0, prefix: prefix) }
    }

    /// 商品の名前からプランを引く（知らない名前は nil）
    static func plan(for productID: String, prefix: String) -> ProPlan? {
        ProPlan.allCases.first { self.productID($0, prefix: prefix) == productID }
    }

    /// 実行中のアプリの接頭辞
    static var currentPrefix: String {
        if let value = AppConfig.testOverrides?["JPStoreProductPrefix"] { return value }
        if let raw = Bundle.main.object(forInfoDictionaryKey: "JPStoreProductPrefix") as? String {
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            // 置き換えられていない `$(JP_BUNDLE_ID)` を名前にしない
            if !value.isEmpty, !value.contains("$(") { return value }
        }
        return Bundle.main.bundleIdentifier ?? "com.journeyphoto.JourneyPhoto"
    }
}

// MARK: - 購入者の印（appAccountToken）

/// 購入に添える「誰が買ったか」の印。**サーバーと同じ作り方**で、利用者 ID から決まる UUID。
///
/// UUID 第5版（RFC 9562 の §5.5・SHA-1）: 名前空間 `namespace` と、利用者 ID の UTF-8 から作る。
/// サーバー（`api-user/src/appStore.ts`）は届いた取引の `appAccountToken` を同じ式で作った値と
/// 比べ、ほかの人の購入を自分のものとして受け取らない。
///
/// **名前空間を変えると、それまでの購入が誰のものか分からなくなる。** 変えない
enum AppAccountToken {

    /// 名前空間（サーバーと同じ値）
    static let namespace = UUID(uuidString: "5bbfc476-7442-4f3d-8d7e-4f55931ae30f")!

    static func make(userId: String) -> UUID {
        uuidV5(namespace: namespace, name: userId)
    }

    /// UUID 第5版
    static func uuidV5(namespace: UUID, name: String) -> UUID {
        let ns = namespace.uuid
        var bytes: [UInt8] = [ns.0, ns.1, ns.2, ns.3, ns.4, ns.5, ns.6, ns.7,
                              ns.8, ns.9, ns.10, ns.11, ns.12, ns.13, ns.14, ns.15]
        bytes.append(contentsOf: Array(name.utf8))
        var hash = SHA1.digest(bytes)
        hash[6] = (hash[6] & 0x0F) | 0x50   // 版 5
        hash[8] = (hash[8] & 0x3F) | 0x80   // RFC の変種
        return UUID(uuid: (hash[0], hash[1], hash[2], hash[3], hash[4], hash[5], hash[6], hash[7],
                           hash[8], hash[9], hash[10], hash[11], hash[12], hash[13], hash[14], hash[15]))
    }
}

/// SHA-1。使い道は2つだけ: UUID 第5版（購入者の印）と、登録の確認の控えの鍵（メールアドレスを鍵に
/// 平文で残さないための指紋・`PendingVerification.key`・2026-10-16）。**署名や秘密には使わない**——CryptoKit は Linux の模型に無いので
/// 自前で持つ（RFC 3174）。正しさはテストの既知の値で見張る
enum SHA1 {
    static func digest(_ message: [UInt8]) -> [UInt8] {
        var h0: UInt32 = 0x67452301
        var h1: UInt32 = 0xEFCDAB89
        var h2: UInt32 = 0x98BADCFE
        var h3: UInt32 = 0x10325476
        var h4: UInt32 = 0xC3D2E1F0

        var data = message
        let bitLength = UInt64(message.count) * 8
        data.append(0x80)
        while data.count % 64 != 56 { data.append(0) }
        for shift in stride(from: 56, through: 0, by: -8) {
            data.append(UInt8((bitLength >> UInt64(shift)) & 0xFF))
        }

        var w = [UInt32](repeating: 0, count: 80)
        for chunk in stride(from: 0, to: data.count, by: 64) {
            for i in 0..<16 {
                let j = chunk + i * 4
                w[i] = UInt32(data[j]) << 24 | UInt32(data[j + 1]) << 16 | UInt32(data[j + 2]) << 8 | UInt32(data[j + 3])
            }
            for i in 16..<80 {
                w[i] = rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1)
            }
            var a = h0, b = h1, c = h2, d = h3, e = h4
            for i in 0..<80 {
                let f: UInt32
                let k: UInt32
                switch i {
                case 0..<20: f = (b & c) | (~b & d); k = 0x5A827999
                case 20..<40: f = b ^ c ^ d; k = 0x6ED9EBA1
                case 40..<60: f = (b & c) | (b & d) | (c & d); k = 0x8F1BBCDC
                default: f = b ^ c ^ d; k = 0xCA62C1D6
                }
                let temp = rotl(a, 5) &+ f &+ e &+ k &+ w[i]
                e = d
                d = c
                c = rotl(b, 30)
                b = a
                a = temp
            }
            h0 = h0 &+ a
            h1 = h1 &+ b
            h2 = h2 &+ c
            h3 = h3 &+ d
            h4 = h4 &+ e
        }
        var out: [UInt8] = []
        for h in [h0, h1, h2, h3, h4] {
            out.append(contentsOf: [UInt8(h >> 24), UInt8((h >> 16) & 0xFF), UInt8((h >> 8) & 0xFF), UInt8(h & 0xFF)])
        }
        return out
    }

    private static func rotl(_ x: UInt32, _ n: UInt32) -> UInt32 { (x << n) | (x >> (32 - n)) }
}

// MARK: - 取引を終えるか（サーバーに渡した結果で決める）

/// `POST /user/purchases` の結果から、StoreKit の取引を終える（`finish()`）かを決める。
///
/// Apple の決まり: **中身を渡し終えてから終える**。終えていない取引は、次の起動・
/// `Transaction.unfinished` で何度でも届き直す（渡し損ねても失われない）。
///
/// - 受け取った（2xx）→ 終える
/// - サーバーが「この取引は受け取れない」と言い切った（400 署名・商品が違う／403 ほかの人の
///   appAccountToken／409 `claimed_by_other_account` 別の生きているアカウントのもの／410 退会済み）
///   → 終える。何度送っても通らず、終えないと起動のたびに・ログインのたびに送り直し続ける
///   （権利はサーバーが持つので、終えても購入は失われない）
/// - それ以外 → **終えない**（あとでやり直す）: 送れなかった（圏外）・ログインが切れた（401）・
///   `code` の無い 409（書き込みが重なり続けた。やり直せば通る）・5xx・503（サーバーに
///   App Store の設定がまだ無い）
enum PurchaseDelivery {
    enum Outcome: Equatable {
        case accepted
        case retryLater
        case rejected
    }

    /// サーバーの答え（結果と、画面に出してよい本文）
    struct Result: Equatable {
        let outcome: Outcome
        /// サーバーの `{ error }`（日本語）。無ければ nil
        let message: String?
        /// サーバー（または手元）が**この購読では Pro にしない**と言い切った理由。
        /// 画面は失敗の赤ではなく、ふつうの補足の字で `message(for:)` を出す。**Pro にはしない**
        let refusal: Refusal?
        /// 200 の応答（本人のプロフィール）が持っていたバッジ。**読めなかった・古いサーバーは nil**
        /// （購入の成功は変わらない。メダルを見せないだけ・2026-12-23 判断）
        let badges: BadgeSet?

        init(_ outcome: Outcome, message: String? = nil, refusal: Refusal? = nil, badges: BadgeSet? = nil) {
            self.outcome = outcome
            self.message = message.flatMap { $0.isEmpty ? nil : $0 }
            self.refusal = refusal
            self.badges = badges
        }
    }

    /// 購入（`StoreService.purchase`）の結果から、見せるメダルを決める。**受け取られた購入だけ**。
    /// 復元と `Transaction.updates` はこれを通さない（見せるのは買った瞬間だけ）
    static func medalsToCelebrate(_ result: Result, held: Set<String>, now: Date = Date()) -> [EarnedBadge] {
        result.outcome == .accepted ? newMedals(in: result.badges, held: held, now: now) : []
    }

    /// 買った直後に見せる Pro のメダル（サポーター章と、いまの季節の章）を、サーバーの応答から取り出す。
    ///
    /// 「新しく付いた」の見分け: **買う前に持っていなかった鍵**で、**受け取った時刻（`at`）が今回**（`window` 秒以内）。
    /// どちらかだけだと、手元の控えが古いとき（買い直した人）や、同じ取引が届き直したときに、前のメダルをまた見せる。
    /// 時刻の無い鍵は今回と言い切れないので見せない。絵の無い年の季節の章は出さない（`ProChapters.owned` と同じ）。
    /// 並びはサポーター章が先、季節の章が後。Sandbox の購入（サーバーが付けない）では空。
    /// 端末の時計が10分以上ずれていると出ない（出さない側に倒す・2026-12-23 判断）。
    /// 圏外などで送れず（`retryLater`）あとから届いた分も出さない——見せるのは、買った瞬間だけ
    static func newMedals(in badges: BadgeSet?, held: Set<String>, now: Date = Date(), window: TimeInterval = 600) -> [EarnedBadge] {
        guard let badges else { return [] }
        let formatter = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func isFresh(_ badge: EarnedBadge) -> Bool {
            guard let text = badge.at, let date = formatter.date(from: text) ?? fractional.date(from: text) else { return false }
            return abs(now.timeIntervalSince(date)) <= window
        }
        let candidates = [badges["supporter"].map { EarnedBadge(key: $0.key, tier: 1, at: $0.at) }].compactMap { $0 }
            + ProChapters.owned(badges)
        return candidates.filter { !held.contains($0.key) && isFresh($0) }
    }

    /// Pro にしない理由（サーバーの `code`・photo-gallery #337）
    enum Refusal: Equatable {
        /// この Apple ID の購読は別のアカウントのもの（退会した前のアカウント・ほかの生きているアカウント・
        /// 手元で見分けた前の人の印）
        case otherAccount
        /// ファミリー共有の購読（Pro は買った本人だけ・owner 2026-10-09）
        case familyShared
    }

    /// サーバーの答えから理由を決める。**`code` で見る**（日本語の本文では見ない）。
    ///
    /// - 403 `linked_to_other_account` / 409 `claimed_by_other_account` → 別のアカウント
    /// - 403 `family_shared_not_supported` → ファミリー共有
    /// - `code` の無い 403（`code` を返す前のサーバー）→ 別のアカウント（このころの 403 はそれだけ）
    /// - 409 で `code` が無い（書き込みの重なり）は理由なし（やり直せば通る）
    static func refusal(statusCode: Int?, code: String?) -> Refusal? {
        switch code {
        case "linked_to_other_account", "claimed_by_other_account": return .otherAccount
        case "family_shared_not_supported": return .familyShared
        default: return (statusCode == 403 && (code ?? "").isEmpty) ? .otherAccount : nil
        }
    }

    /// 理由ごとの1行（owner 2026-10-09 の文言）
    static func message(for refusal: Refusal) -> String {
        switch refusal {
        case .otherAccount: return otherAccountMessage
        case .familyShared:
            return L("ファミリー共有の購読では Pro を使えません。",
                     "Pro isn't available through Family Sharing.")
        }
    }

    /// 取引を終えるかの結果。`code` はサーバーの本文の `code`（`APIClient.errorCode(from:)`・
    /// `refusal(statusCode:code:)` と同じものを渡す）。
    ///
    /// 409 は `code` で分ける: `claimed_by_other_account`（別のアカウントのもの）はサーバーが
    /// ずっと断るので終える。`code` の無い 409（書き込みの重なり）はやり直せば通るので終えない
    static func outcome(statusCode: Int?, code: String? = nil) -> Outcome {
        guard let status = statusCode else { return .retryLater }
        switch status {
        case 200..<300: return .accepted
        case 400, 403, 410: return .rejected
        case 409 where code == "claimed_by_other_account": return .rejected
        default: return .retryLater
        }
    }

    static func shouldFinish(_ outcome: Outcome) -> Bool { outcome != .retryLater }

    /// 取引が**いまログインしている人のものではない**か（`appAccountToken` で見る）。
    ///
    /// 2026-10-09 判断: ほかの人の印が付いた取引は**送らず、終えもしない**（`retryLater` と同じ扱い）。
    /// 送るとサーバーは 403（ほかの人の購入）を返し、`shouldFinish` で終えてしまう。すると
    /// 「A が買った → サーバーに届かず（圏外・5xx）終えずに残る → 同じ端末で B がログイン →
    /// 送り直しで 403 → 終える」で、A の購入が二度と自動で届かなくなり、サーバーにも結び付かない
    /// （App Store の知らせも「まだ誰にも結び付いていない取引」として捨てられる）。
    /// 残しておけば、A がログインし直したときに `deliverUnfinished` で届く。
    ///
    /// 印の無い取引（App Store のアプリでコードを使った等）はサーバーに任せる（届いた人に結び付ける）
    static func belongsToSomeoneElse(appAccountToken: UUID?, userId: String) -> Bool {
        guard let token = appAccountToken else { return false }
        return token != AppAccountToken.make(userId: userId)
    }

    /// この Apple ID の購読が別のアカウントのものだったときの1行（owner 2026-10-09 の文言）。
    /// 退会して作り直したアカウントで、前のアカウントで買った購読を使おうとしたときなど。
    /// **Pro にはならない**（権利を決めるのはサーバー）
    static var otherAccountMessage: String {
        L("この Apple ID の購読は、別のアカウントで使われています。",
          "This Apple ID's subscription is being used by a different account.")
    }

    /// ファミリー共有で使えている取引は数えない（owner 2026-10-09: ファミリー共有は切ってある）。
    /// 送らず・終えず・設定の行にも出さない
    static func countsAsOwnPurchase(isFamilyShared: Bool) -> Bool { !isFamilyShared }
}

// MARK: - 設定の行の文字

/// 定期購入のいまの姿（StoreKit から読んだもの）
struct ProSubscriptionState: Equatable {
    let plan: ProPlan
    /// 次の更新日（自動更新が止まっていれば、期限の日）
    let renewalDate: Date?
    /// 自動で更新されるか（解約の予約をしていれば false）
    let willAutoRenew: Bool
    /// 値段（StoreKit の字。読めなければ nil）
    let displayPrice: String?
    var payment: Payment = .fine

    /// 更新の支払い。`fine` でない間、`renewalDate` はもう過ぎている
    enum Payment: Equatable {
        case fine
        /// 失敗したが、猶予の間（この購読でまだ使える）
        case grace
        /// 失敗し、App Store が請求をやり直している（この購読の権利は切れている）
        case retrying
    }

    /// 「お支払いを確認できませんでした」と言ってよいか。
    ///
    /// 🔴 **やり直しの間は、サーバーが Pro でないと言ったときだけ。** 別の Apple ID で払い直した人は Pro なのに、
    /// この端末の App Store には前の購読がやり直しのまま（最長60日）残り、払っているのに言い続ける。
    /// プロフィールが読めていない（nil）ときも言わない
    func hasPaymentProblem(isPro: Bool?) -> Bool {
        switch payment {
        case .fine: return false
        case .grace: return true
        case .retrying: return isPro == false
        }
    }
}

/// Pro の頁に何を出すか。**Pro と確かめられるまで会員の中身を出さない**
enum ProPagePhase: Equatable {
    case loading, member, paywall, failed

    /// - Parameter state: App Store の定期購入。プロフィールが読めなくても、定期購入が見えていれば会員の中身（管理へ行ける）
    static func of(isPro: Bool?, isReading: Bool, state: ProSubscriptionState?) -> ProPagePhase {
        guard let isPro else {
            if isReading { return .loading }
            return state == nil ? .failed : .member
        }
        // 支払いができていない人は、もう一度買う案内ではなく管理へ（`settingsAction` と同じ）
        return ProStatusText.settingsAction(isPro: isPro, state: state) == .paywall ? .paywall : .member
    }
}

enum ProStatusText {

    /// 支払いができていないときの1行（過ぎた「次の更新」の代わり）
    static var paymentProblem: String { L("お支払いを確認できませんでした", "We couldn't confirm your payment") }

    /// 「11月9日」（今年）か「2027年10月9日」。2026-11-30 判断: アプリの日付の書き方（`TakenDay.label`）にそろえた。
    /// 前は板 43 の「2026.11.09」で、ここだけ別の形だった
    static func day(_ date: Date, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return TakenDay.label(date, now: now, calendar: calendar)
    }

    /// 設定の「Journey Photo Pro」の行の2行目。
    ///
    /// - Pro で、この端末の App Store で買った定期購入が読めた → 「次の更新 11月9日、App Store で管理」。
    ///   解約を予約していれば「次の更新」の代わりに「11月9日まで」
    /// - Pro だが読めない（別の Apple ID・読み込み中）→ 「App Store で管理」だけ
    /// - 更新の支払いができていない（`hasPaymentProblem`）→ 「お支払いを確認できませんでした、App Store で管理」
    ///   （Pro が切れていても・2026-12-22）
    /// - Pro でない → 値段と、案内の一言。**値段は App Store の字**（`monthlyPrice`・`Product.displayPrice`）。
    ///   読めないときだけ板の値段（2026-10-09 判断: 日本以外の App Store では円ではないのに「¥500」と出ていた）
    /// - プロフィールが読めていない（`isPro` が nil）→ Pro と同じ形（「App Store で管理」）。案内の値段は出さない
    ///
    /// 2026-12-10 判断（設定の案 A）: 区切りは空白でなく「、」（空白だけだと1つの語に見えた）。払っている人には値段を言わない
    /// （次の更新の日と管理の場所が要る情報）。Pro でない人の一言は「サポーターバッジ付き」に縮めた
    static func settingsDetail(isPro: Bool?, state: ProSubscriptionState?, monthlyPrice: String? = nil,
                               now: Date = Date(), timeZone: TimeZone = .current) -> String {
        let manage = L("App Store で管理", "manage in App Store")
        if isPro == false, state?.hasPaymentProblem(isPro: isPro) != true {
            let price = monthlyPrice ?? ProPlan.monthly.fallbackPrice
            return L("月 \(price) から。サポーターバッジ付き", "From \(price)/month. Includes the supporter badge")
        }
        guard let when = renewalLine(isPro: isPro, state: state, now: now, timeZone: timeZone) else {
            return L("App Store で管理", "Manage in App Store")
        }
        return when + L("、", ", ") + manage
    }

    /// 「次の更新 1月9日」、解約の予約をしていれば「1月9日まで」。日が分からなければ nil（Pro の頁の上の札・設定の行の2行目）
    ///
    /// 🔴 支払いができていない間は日付を出さない——App Store の期限はもう過ぎていて、「次の更新 12月9日」が昨日の日付で残った
    static func renewalLine(isPro: Bool?, state: ProSubscriptionState?, now: Date = Date(),
                            timeZone: TimeZone = .current) -> String? {
        guard let state else { return nil }
        if state.hasPaymentProblem(isPro: isPro) { return paymentProblem }
        guard state.payment == .fine, let date = state.renewalDate else { return nil }
        let day = self.day(date, now: now, timeZone: timeZone)
        return state.willAutoRenew ? L("次の更新 \(day)", "Renews \(day)") : L("\(day)まで", "Until \(day)")
    }

    /// 設定の「Journey Photo Pro」の行（とメニューの Pro の行）を押したときの行き先
    enum SettingsAction: Equatable {
        /// App Store の定期購入の管理
        case manage
        /// Pro の案内
        case paywall
        /// Pro の頁（Pro で使えるものと Pro の設定を1か所に・板 18m・2026-12-21）
        case page
    }

    /// **Pro でないと読めたときだけ案内を開く**（2026-10-09 判断）。プロフィールが読めていない
    /// （圏外・読み込みの失敗で nil）ときは管理を開く——払っている人に案内を出さない
    /// （権利を決めるのはサーバー。2026-10-17 までの「作例を重ねて撮る」の入口も同じ考えだった）
    ///
    /// 2026-12-21 判断（板「journey.photo 最高の案」18m・ひゃんさんの許可「最高の案作業していいよ！」）: Pro の人は Pro の頁へ
    /// （前は App Store の管理が開くだけで、Pro の機能は設定の3つの節と、すれちがい、トランクに分かれていた）。
    /// 管理は Pro の頁の上の札から開く。読めていない人は今までどおり管理
    ///
    /// 支払いができていない人（`hasPaymentProblem`）が Pro でなくなっていたら、案内（もう一度買う）ではなく管理へ——直すのは支払い方法
    static func settingsAction(isPro: Bool?, state: ProSubscriptionState? = nil) -> SettingsAction {
        switch isPro {
        case true?: return .page
        case false? where state?.hasPaymentProblem(isPro: isPro) == true: return .manage
        case false?: return .paywall
        case nil: return .manage
        }
    }

    /// 退会の画面に「定期購入は、退会しても止まりません」を出すか（2026-10-11 判断）。
    /// **両方が「入っていない」と言うときだけ隠す**:
    /// - サーバー（`isPro`）: Pro か、読めていない（nil）なら出す——払っている人が知らずに退会して
    ///   請求が続くより、払っていない人に1枚余計に見せるほうがよい（隠すのは `settingsAction` が案内を開く人だけ）
    /// - App Store（`appStore`・`StoreService.subscription`）: 有効な定期購入が見えたら出す。
    ///   **サーバーが false でも請求は続いていることがある**（買った直後の届け出の失敗・請求の再試行中）。
    ///   `subscription` は有効・猶予・再試行中の分だけを持つ（`refreshSubscription`）
    static func showsDeleteAccountSubscriptionNotice(isPro: Bool?, appStore: ProSubscriptionState?) -> Bool {
        settingsAction(isPro: isPro) != .paywall || appStore != nil
    }

    /// 設定の「サポーター証」の行の右の値（「No. 0001」。2026-12-10 判断: 前は「No. 0001 手に取って回せます」が
    /// 空白だけで区切られ1つの語に見えた。回せることはサポーター証の画面の中に書いてある）
    static func supporterValue(number: Int) -> String {
        SupporterText.numberLabel(number)
    }

    /// 設定の「名前の横のバッジ」の行の右の値: 出しているバッジの名前か「なし」（2026-12-10 判断: 呼び名を「なし」1つに。
    /// シートの格子の「なし」と同じ。前は「バッジなし」「バッジを出さない」「なし」の3つがあった）
    static func nameSideValue(_ profile: UserProfile) -> String {
        profile.shownBadge.flatMap { BadgeCatalog.isKnown($0.key) ? BadgeCatalog.name($0.key) : nil }
            ?? NameSideText.none
    }

    /// 設定の「名前の横のバッジ」の行の説明（無ければ nil）。Pro マークの形・外した印（2026-10-10）。
    /// Pro でなければ Pro マークは言わない（Pro の間だけ出る）。初期ユーザーの印は、本人が「外す」と決めたときだけ
    /// 「初期ユーザーの印は外しています」（既定で外れているのは言わない・2026-10-28）
    static func nameSideDetail(_ profile: UserProfile) -> String? {
        var parts: [String] = []
        if profile.isPro {
            if let mark = profile.chosenProMark {
                parts.append(L("Pro マークは \(mark.label)", "Pro mark: \(mark.label)"))
            } else {
                parts.append(L("Pro マークは外しています", "Pro mark off"))
            }
        }
        if profile.verified == true, profile.verifiedMarkRemoved {
            parts.append(L("公式の印は外しています", "Verified mark off"))
        }
        // 初期ユーザーの印: 本人が「外す」と決めたときだけ言う（既定で外れているのは「外している」ではない）
        if profile.hasEarlyMemberQualification, profile.earlyMarkChoice == false {
            parts.append(L("初期ユーザーの印は外しています", "Early member mark off"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: L("、", ", "))
    }
}

// MARK: - 案内の自動更新の一文（審査 3.1.2）

/// Pro の案内（`PaywallView`）の下に出す、自動更新の定期購入の決まり文（2026-10-16 判断）。
///
/// 審査 3.1.2 は、自動更新の定期購入の案内に「期間・値段・自動で更新されること・止め方」を求める。
/// 値段と期間はプランの札（`ProPlan.priceLine`）に出ているので、ここは**自動更新と止め方**だけ。
/// テストで見張る（`ReviewPrivacyTests`）
///
/// 2026-12-10 判断（設定の案 A）: 開示はどれも消さずに言い回しだけ詰めた（請求の時・自動で更新されること・次の期間の請求の時・解約のしかた）
enum ProPaywallText {
    /// 主ボタンのすぐ下の1行。くわしい一文（`autoRenewNotice`）は送った先にあるので、押す所で要点だけ言う（審査 3.1.2）
    static var renewSummary: String {
        L("自動で更新されます。いつでも解約できます。", "Renews automatically. Cancel anytime.")
    }

    static var autoRenewNotice: String {
        L("購入を確定すると Apple ID に請求されます。期間が終わる24時間前までに解約しないと自動で更新され、その24時間以内に次の期間の料金が請求されます。解約は「設定」アプリの自分の名前 →「サブスクリプション」からいつでもできます。",
          "Payment is charged to your Apple ID when you confirm the purchase. The subscription renews automatically unless you cancel at least 24 hours before the end of the current period, and the next period is charged within 24 hours before it ends. Cancel anytime in the Settings app \u{2192} your name \u{2192} Subscriptions (App Store subscription settings).")
    }
}
