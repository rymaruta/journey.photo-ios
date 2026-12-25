import Foundation

/// 送った旅行プランの札の見せ方（2026-12-25・札 #877・`DMPhotoCardState` と同じ考え）。
///
/// 会話の「＋」から旅行プランを送ると、今までの文字の1通（「旅行プラン「◯◯」を共有しました」）の代わりに、
/// 押すとそのプランを開ける札が出る。**札に出すのは題・期間・か所の数だけ**（場所の名前などプランの中身は載せない）。
/// 文は端末で組むので、受け取る人の言葉の設定で出る。
///
/// - 古いサーバー（`tripPlan` の欄が無い）・新しい方から20通を越えた通・壊れた欄・知らない `state` は**札なし**
///   （今までの文字の1通のまま出す。「見られません」と言い切らない）
/// - `gone`（消した・仲間でない・外された）は「見られなくなりました」の札
enum DMTripPlanCardState: Equatable {
    /// 札なし（旅行プランの通ではない・中身が分からない）。文字の1通のまま出す
    case none
    /// 見られる（押すとプランの画面）
    case live(DMTripPlanQuote)
    /// 見られない
    case gone

    static func of(_ message: DMMessage) -> DMTripPlanCardState {
        of(message.tripPlan)
    }

    static func of(_ quote: DMTripPlanQuote?) -> DMTripPlanCardState {
        guard let quote else { return .none }
        switch quote.state {
        // 題の無い `live` は、札にできない（空の札を出さない）。文字の1通のまま
        case "live": return quote.isLive ? .live(quote) : .none
        case "gone": return .gone
        default: return .none
        }
    }
}

/// 旅行プランの札の言葉
enum DMTripPlanText {

    /// 札の眉ラベル
    static var eyebrow: String { L("旅行プラン", "Trip plan") }

    /// 日付の行（「2026年12月24日 〜 12月25日」）。日付が無ければ「日付はまだありません」
    static func periodLine(_ quote: DMTripPlanQuote) -> String {
        TripPlanText.period(start: quote.start, end: quote.end) ?? L("日付はまだありません", "No dates yet")
    }

    /// か所の行（「3か所」）。0 は「場所はまだありません」。数が来なかったときは nil（行を出さない）
    static func placesLine(_ quote: DMTripPlanQuote) -> String? {
        guard let places = quote.places else { return nil }
        return places == 0 ? L("場所はまだありません", "No places yet") : TripPlanText.placeCount(places)
    }

    /// 札の読み上げ（「あなたが送った旅行プラン、冬の金沢、12月24日 〜 25日、3か所」）
    static func spoken(_ quote: DMTripPlanQuote, mine: Bool) -> String {
        let head = mine ? L("あなたが送った旅行プラン", "Trip plan you sent") : L("届いた旅行プラン", "Trip plan you received")
        return [head, quote.title, periodLine(quote), placesLine(quote)]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "、")
    }

    static var openHint: String { L("旅行プランを開きます", "Opens the trip plan") }

    /// 見られない札の1行（写真の「写真は表示できません」と同じ形）
    static var goneText: String { L("このプランは見られなくなりました", "This trip plan is no longer available") }

    /// 札を押しても開けなかったときの1行。一覧を読めなかった（通信）なら「もう一度」と言い、読めたのに無ければ見られなくなった
    static func openFailure(listFailed: Bool) -> String {
        listFailed
            ? L("旅行プランを読み込めませんでした。もう一度お試しください", "Couldn't load the trip plan. Please try again.")
            : goneText
    }

    /// 一覧を読めなかったか（初めて読めなかった `.failed`、または読めていた一覧の取り直しに失敗した `errorMessage`）
    @MainActor
    static func listFailed(_ plans: TripPlansModel) -> Bool {
        plans.status != .loaded || plans.errorMessage != nil
    }
}
