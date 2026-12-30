import Foundation

/// 旅行プラン（`/user/trips`）。**本人だけが読める**
/// （サーバーは JWT の `sub` からしか行を作らない・`api-user/src/tripPlans.ts`）。
///
/// **書き込みの応答は、書いたあとの一覧。** 画面は自分で足し引きせず、
/// 返ってきた一覧をそのまま映す（Web の `useTripPlans` と同じ判断——
/// 断られた回に嘘の状態を残さない）。
///
/// **読んだ一覧の控えは端末に持たない。** 同じ端末を使う別の人に見えるため（Web も持たない）。
/// 旅の本棚の白い本のためにメモリにだけ覚え、ログアウトで空にする（`TripPlanMemory`）。
/// 旅の知らせの予約のためにも、読み書きのたびに一覧を渡す（`LocalReminderCenter`・こちらもメモリだけ）。
/// 端末に残すのは、まだ送れていない自分の直しだけ（`TripPlanUnsentCenter`・人ごと・2026-12-22）。
struct TripPlanService {

    private let api: APIClient

    init(api: APIClient) {
        self.api = api
    }

    /// 題の長さの上限。**サーバーと対**。超えるとサーバーが
    /// 403 で**断る**（古い方を黙って落とさない）。画面はその言い分をそのまま出す
    static let titleMax = 100

    /// 作るときに送る題。**サーバーと同じく UTF-16 の単位で数えて、字の途中では切らない**
    /// （`sanitizeText(title, TRIP_TITLE_MAX)`）。字の数で切っていたので、絵文字60個の題は
    /// 60字として全部送られ、サーバーが黙って50個に切っていた。
    /// 改行などの制御文字もサーバーと同じく先に落とす（`stripControlChars`。貼り付けた題が、送ったあとに違う字で返らないように）
    static func titleToSend(_ raw: String) -> String {
        let kept = String(String.UnicodeScalarView(raw.unicodeScalars.filter { scalar in
            !(0x00...0x1F).contains(scalar.value) && !(0x7F...0x9F).contains(scalar.value)
        }))
        return PostLimits.clamp(kept.trimmingCharacters(in: .whitespacesAndNewlines), limit: titleMax)
    }
    static let daysMax = 60
    static let itemsPerDayMax = 20
    /// 項目に添えるひとこと（`TRIP_NOTE_MAX`）。入れる画面は `TripPlanDetailView` の項目の「…」
    /// （2026-09-30・規則は `TripPlanEdit.setNote`）。Web にはまだ無い
    static let noteMax = 200

    /// パスに入れる ID。**英数字・`-`・`_` 以外は要求を出さずに失敗にする**（`PathID`）
    private func encoded(_ value: String) throws -> String {
        try PathID.segment(value)
    }

    /// 上限で断られた（サーバーの `TripLimitError`）。**言い分をそのまま出す**。
    ///
    /// サーバーは上限を **403** で返す（50件・1プランの予算・行ぜんぶの予算）。
    /// 以前は `APIError` が 403 を「権限がありません…お問い合わせください」に
    /// 置き換えていたので、**本文があるときだけ**ここで包み直していた。今は
    /// `APIError` も本文を出す（2026-09-27 #2）ので見え方は同じ。型は画面が使うので残す
    ///
    /// ⚠️ **呼ぶ側は `as? APIError` で読まない。** `(error as? LocalizedError)?.errorDescription`
    /// で読む（`APIError` ではないので、`as? APIError` だと断り文が「読み込めませんでした」に化ける）
    struct Refused: LocalizedError, Equatable {
        let message: String
        var errorDescription: String? { message }
    }

    /// 共有したプランを、ほかの仲間が先に変えていた（サーバーの 409・`rev` が古い）。
    /// 画面は読み直して自分の直しを重ね直す（`TripShareMerge.rebase`）。**書き込みは通っていない**
    struct Conflict: LocalizedError, Equatable {
        var errorDescription: String? {
            L("ほかの仲間がこのプランを変えました。", "Someone else in this trip changed it.")
        }
    }

    /// 返ってきた一覧を、旅の前の晩と帰った次の日の知らせに渡す（作った、日付を変えた、消したもここを通る）
    private func noting(_ call: () async throws -> TripPlanList) async throws -> TripPlanList {
        let ticket = await LocalReminderCenter.shared.ticket()
        let list = try await call()
        await LocalReminderCenter.shared.adopt(list, ticket: ticket)
        return list
    }

    private func refusing(_ call: () async throws -> TripPlanList) async throws -> TripPlanList {
        do {
            return try await noting(call)
        } catch APIError.server(let status, _) where status == 409 {
            throw Conflict()
        } catch let APIError.server(status, message) where status == 403 && !message.isEmpty {
            // 英語の画面では日本語の本文を出さない（`APIError.description`・2026-10-21 判断）
            throw Refused(message: APIError.server(status: status, message: message).errorDescription ?? message)
        }
    }

    func list() async throws -> [TripPlan] {
        // UI テストの見本（Debug のときだけ・サーバーへは送らない・`TripPlanFixture`）
        if TripPlanFixture.isOn { return try await TripPlanFixtureStore.shared.list() }
        return try await noting { try await api.authorized(.get, "/user/trips", as: TripPlanList.self) }.plans
    }

    /// 無い項目（nil）は送らない。サーバーは作るときも日程・日付を読む（`createTrip`）
    private struct CreateBody: Encodable {
        let title: String
        var startDate: String?
        var endDate: String?
        var days: [TripDay]?
    }

    /// 作る。**日程・日付も同じ1回で送る**——作ってから別に送ると、2回目で落ちた回に
    /// 空のプランが残る（作る流れの下書き・`TripCreateModel`）
    func create(title: String, days: [TripDay]? = nil,
                startDate: String? = nil, endDate: String? = nil) async throws -> TripPlanList {
        if TripPlanFixture.isOn {
            return TripPlanList(plans: await TripPlanFixtureStore.shared.create(title: title, days: days, startDate: startDate, endDate: endDate))
        }
        let body = CreateBody(title: title, startDate: startDate, endDate: endDate, days: days)
        return try await refusing {
            try await api.authorized(.post, "/user/trips", body: body, as: TripPlanList.self)
        }
    }

    /// **送った項目だけが差し替わる**（サーバーは無い鍵を「触らない」と読む）。
    /// 日付を空にしたいときは空文字を送る（サーバーが消す）
    struct Patch: Encodable, Equatable {
        var title: String?
        var startDate: String?
        var endDate: String?
        var days: [TripDay]?
        /// 共有したプランだけ: 直す前の版（2026-11-12）。ほかの仲間が先に変えていたら 409（`Conflict`）
        var rev: Int?
    }

    func update(planId: String, _ patch: Patch) async throws -> TripPlanList {
        if TripPlanFixture.isOn { return TripPlanList(plans: try await TripPlanFixtureStore.shared.update(planId: planId, patch)) }
        return try await refusing {
            try await api.authorized(.put, "/user/trips/\(encoded(planId))", body: patch, as: TripPlanList.self)
        }
    }

    /// 消す。**共有したプランは、作った人なら仲間全員から消え、仲間なら抜ける**（サーバーが分ける）
    func delete(planId: String) async throws -> TripPlanList {
        let list: TripPlanList
        if TripPlanFixture.isOn {
            list = TripPlanList(plans: await TripPlanFixtureStore.shared.delete(planId: planId))
        } else {
            list = try await noting { try await api.authorized(.delete, "/user/trips/\(encoded(planId))", as: TripPlanList.self) }
        }
        // 消せたら、このプランの出発の時刻の覚えも消す（札 #677）
        await TripStartStore.shared.forget(planId: planId)
        await TripPlanUnsentCenter.shared.forget(planId)
        return list
    }
}
