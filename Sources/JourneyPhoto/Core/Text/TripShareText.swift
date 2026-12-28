import Foundation

/// 旅行プランを仲間と使う（2026-11-12・資料「SNS をもっと SNS に」2b・札 #553）の決まり（画面に依らない部分）。
///
/// - 日程は仲間の誰もが直せる。**ぶつかったら黙って上書きしない**: サーバーは版（`rev`）が古い書き込みを 409 で断り、
///   画面は読み直したプランの上に**自分が変えた分だけ**を重ね直して送り直す（`rebase`）
/// - 受信箱の会話の行・プッシュから開く先は、DM の会話 ID と混ざらない `trip_<planId>` で運ぶ（`conversationId`）
enum TripShareText {

    /// 日程と会話とお金のメモと写真の切り替え（板「表示の切替」と同じ形）。お金のメモは 2026-12-13（案4・札 #896）、
    /// 写真（みんなの一冊・`TripBookTogether`）は 2026-12-14（頁23の案4）
    enum Tab: Hashable { case days, chat, money, book }

    /// 項目の同じさ（サーバーの `itemKey` と同じ・足した人の鍵）
    static func itemKey(_ item: TripItem) -> String {
        switch item {
        case .spot(let id, _): return "s:\(id)"
        case .location(let slug, _): return "l:\(slug)"
        }
    }

    // MARK: - 会話の1通の通報とブロック（2026-11-14・札 #597・審査ガイドライン 1.2）

    /// 1通の長押しに出す操作
    enum MessageAction: Equatable { case copy, report, block }

    /// 1通の長押しに出す操作。**文の通にはコピーを先頭に**（自分の通にも・DM の吹き出しの長押しと同じ並び）。
    /// 「通報」「ブロック」は**ほかの仲間が書いた文の通だけ**、コピーの後ろ（自分の通・「日程に足しました」の札には出さない——
    /// サーバーも自分の通・札の通報は 400 で断る）。退会した人はブロックの相手にならない（DM の「…」と同じ・通報は出す）。
    /// ブロック中の人の通は画面から外れているので、ここに来ない
    static func messageActions(_ message: TripChatMessage, authorDeleted: Bool) -> [MessageAction] {
        guard message.event == nil, let text = message.text,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        if message.mine { return [.copy] }
        return authorDeleted ? [.copy, .report] : [.copy, .report, .block]
    }

    // MARK: - 受信箱・プッシュ

    static let conversationPrefix = "trip_"

    /// 受信箱・プッシュで運ぶ会話の印（DM の会話 ID は `小さいuid_大きいuid` で、`trip_` では始まらない）
    static func conversationId(planId: String) -> String { conversationPrefix + planId }

    static func planId(fromConversation id: String) -> String? {
        guard id.hasPrefix(conversationPrefix) else { return nil }
        let rest = String(id.dropFirst(conversationPrefix.count))
        return rest.isEmpty || !PathID.isSafe(rest) ? nil : rest
    }

    /// プッシュの中身（サーバーの `tripShare.ts` の `notify`: `{type: "tripchat"|"tripshare", planId}`）から会話の印
    static func conversationId(push userInfo: [AnyHashable: Any]) -> String? {
        let type = userInfo["type"] as? String
        guard type == "tripchat" || type == "tripshare", let planId = userInfo["planId"] as? String,
              PathID.isSafe(planId) else { return nil }
        return conversationId(planId: planId)
    }

    // MARK: - 文

    static func memberCount(_ n: Int) -> String { L("\(n)人", n == 1 ? "1 person" : "\(n) people") }

    static func shareWith(_ name: String) -> String { L("\(name) と共有する", "Share with \(name)") }
    static var shareNote: String {
        L("共有すると、2人で日程を変えられて、プランの中で話せます", "Once shared, you can both edit the plan and chat in it")
    }
    static var invite: String { L("仲間を誘う", "Invite") }
    static func inviteTitle(_ title: String) -> String { L("「\(title)」に誘う", "Invite to \(title)") }
    static var inviteNote: String {
        L("リンクを受け取った人は、アプリが無くても Web で見て参加できます", "People with the link can view and join on the web, even without the app")
    }
    static var leave: String { L("このプランから抜ける", "Leave this trip") }
    static var leaveConfirmTitle: String { L("このプランから抜けますか？", "Leave this trip?") }
    static var leaveConfirmMessage: String {
        L("このプランと会話が見えなくなります。もう一度入るには招待リンクが要ります。",
          "You'll no longer see this trip or its chat. You'll need an invite link to rejoin.")
    }

    /// 項目の下の「[名前]が足しました」（自分が足した項目・足した人が分からない項目は出さない）
    static func addedBy(_ plan: TripPlan, _ item: TripItem, members: [TripMember], me: String?) -> AddedBy? {
        guard plan.share != nil, let uid = plan.addedBy[itemKey(item)], uid != me else { return nil }
        let name = members.first { $0.id == uid }.map { $0.deleted == true ? L("退会したユーザー", "Deleted user") : $0.name }
        guard let name else { return nil }
        return AddedBy(name: name)
    }

    /// 「あおが足しました」。**名前と続きは空白で区切らない**（2026-11-23 判断・CLAUDE.md の区切りの決まり）。
    /// 画面は名前を太い字・明るい色にし、続きを細い字にして、字の太さと色で分ける
    struct AddedBy: Equatable {
        let name: String
        /// 名前の前の字（英語だけ「Added by 」）
        var lead: String { L("", "Added by ") }
        /// 名前の後ろの字（日本語だけ「が足しました」）
        var tail: String { L("が足しました", "") }
        /// 読み上げ・試験用の1つの文
        var text: String { lead + name + tail }
    }

    /// 会話の札の「日程に足しました」。何日目かは `eventDay` で別の文字にし、余白で分けて並べる
    /// （中黒で区切らない・2026-11-12 の決まり）
    static var eventAdded: String { L("日程に足しました", "Added to the plan") }

    /// 会話の札の「1日目」
    static func eventDay(_ day: Int) -> String { L("\(day + 1)日目", "Day \(day + 1)") }

    /// 会話の1通の上限（サーバーの `TRIP_CHAT_TEXT_MAX`・UTF-16 で数える・`PostLimits` と同じ数え方）。
    /// 越えたぶんは打てない（2026-11-12 確かめ役の指摘10。サーバーは越えたぶんを黙って切る）
    static let chatTextMax = 500

    /// 入力欄の直しを上限に収める（DM の入力欄と同じ `PostLimits.limited`）
    static func limitedDraft(old: String, new: String) -> String {
        PostLimits.limited(old: old, new: new, limit: chatTextMax)
    }

    /// 受信箱の行の抜粋（「あお: …」・自分は「あなた: …」・場所を足した通は決まった文）
    static func inboxExcerpt(_ item: TripInboxItem) -> String {
        guard let last = item.last else { return L("まだメッセージはありません", "No messages yet") }
        let who = last.mine ? L("あなた", "You") : last.fromName
        let body = last.event == true ? L("日程に場所を足しました", "Added a place to the plan") : last.excerpt
        return "\(who): \(body)"
    }

    // MARK: - ぶつかったときの重ね直し

    /// 項目に「何回目に現れたか」を付けた鍵（同じ場所を2回置いても見分ける）
    static func keyed(_ days: [TripDay]) -> [[String]] {
        var seen: [String: Int] = [:]
        return days.map { day in
            day.items.map { item in
                let k = itemKey(item)
                let n = seen[k, default: 0]
                seen[k] = n + 1
                return "\(k)#\(n)"
            }
        }
    }

    private static func position(of key: String, in keys: [[String]]) -> (day: Int, index: Int)? {
        for (d, row) in keys.enumerated() { if let i = row.firstIndex(of: key) { return (d, i) } }
        return nil
    }

    /// 読み直したプラン（`server`）の上に、開いたとき（`base`）から自分が変えた分（`mine`）だけを重ねる。
    ///
    /// - 自分が**足した**場所は、自分が置いた日・位置に入れる（その日が無ければ日を足す）
    /// - 自分が**外した**場所は外す（仲間がもう外していれば何もしない）
    /// - 自分が**動かした**場所は、自分が置いた日・位置へ動かす（仲間が外していれば戻さない）
    /// - ひとことは自分が変えた項目だけ写す
    /// - 自分が足した空の日は残し、自分が減らした日は後ろの空の日から落とす（日付と日の数をそろえるため・2026-12-21 判断。
    ///   前は場所の動きだけを重ねていたので、日付を延ばして足した空の日が消えた）
    /// - ほかの仲間の変更（足した・外した・動かした・ひとこと）は残す
    static func rebase(base: [TripDay], mine: [TripDay], server: [TripDay]) -> [TripDay] {
        let baseKeys = keyed(base), mineKeys = keyed(mine)
        let baseSet = Set(baseKeys.flatMap { $0 }), mineSet = Set(mineKeys.flatMap { $0 })
        var mineItems: [String: TripItem] = [:]
        for (d, row) in mineKeys.enumerated() { for (i, k) in row.enumerated() { mineItems[k] = mine[d].items[i] } }
        var baseItems: [String: TripItem] = [:]
        for (d, row) in baseKeys.enumerated() { for (i, k) in row.enumerated() { baseItems[k] = base[d].items[i] } }

        // 今のサーバーの姿を鍵つきで持つ
        var result: [[(key: String, item: TripItem)]] = zip(keyed(server), server).map { keys, day in
            Array(zip(keys, day.items)).map { (key: $0.0, item: $0.1) }
        }
        var dates = server.map(\.date)
        func ensureDay(_ d: Int) {
            while result.count <= d { result.append([]); dates.append(nil) }
        }
        func remove(_ key: String) -> TripItem? {
            for d in result.indices {
                if let i = result[d].firstIndex(where: { $0.key == key }) { return result[d].remove(at: i).item }
            }
            return nil
        }
        // 外した
        for k in baseSet.subtracting(mineSet) { _ = remove(k) }
        // 自分の並びの順に、動かした・ひとことを変えた・足した項目を置く。置く位置は**自分の並びで直前にある項目のすぐ後ろ**
        // （直前の項目がその日に無ければ、自分の位置の番号）。
        // 2026-11-22 判断（札 #682）: 前は「動かした」を全部置いてから「足した」を置き、どちらも自分の位置の番号に入れていた。
        // まだ置いていない項目の分だけ番号がずれ、組み直しの「元に戻す」（`TripReplan.undo`）で、置き換えたあとに
        // 1か所でも足すと、元の並び [A, D, B] が [A, D, 足した所, B] のように崩れた（409 の重ね直しも同じ）
        func anchored(day d: Int, index i: Int, row: [String]) -> Int {
            guard i > 0 else { return 0 }
            if let p = result[d].firstIndex(where: { $0.key == row[i - 1] }) { return p + 1 }
            return min(i, result[d].count)
        }
        // 「動かした」は、開いたときと自分の今の**両方にある項目だけの並び**で比べる（札 #682 の確かめ役の指摘）。
        // 日の中の番号で比べると、自分が1か所足しただけで後ろの項目が全部「動かした」になり、仲間が同じ所に足した場所が
        // 自分の並びの後ろへ押し出された（元 [a, b]・自分 [a, n, b]・仲間 [a, x, b] → [a, n, b, x]）
        let common = baseSet.intersection(mineSet)
        let baseCommon = baseKeys.map { $0.filter(common.contains) }
        let mineCommon = mineKeys.map { $0.filter(common.contains) }
        for (d, row) in mineKeys.enumerated() {
            for (i, k) in row.enumerated() {
                if baseSet.contains(k) {
                    // 動かした・ひとことを変えた（開いたときと自分の今で、日か並びの順かひとことが違う）
                    guard let was = position(of: k, in: baseCommon), let now = mineCommon[d].firstIndex(of: k) else { continue }
                    let changedNote = baseItems[k] != mineItems[k]
                    guard was.day != d || was.index != now || changedNote else { continue }
                    guard let current = remove(k) else { continue }   // 仲間が外した: 戻さない
                    ensureDay(d)
                    let item = changedNote ? mineItems[k]! : current
                    result[d].insert((key: k, item: item), at: anchored(day: d, index: i, row: row))
                } else {
                    // 足した（同じ場所が既にサーバーに在れば、二重に置かない）
                    if result.contains(where: { $0.contains { $0.key == k } }) { continue }
                    ensureDay(d)
                    // 自分が日の最後に足したなら、仲間が足した分より後ろ（最後）へ
                    let at = i >= row.count - 1 ? result[d].count : anchored(day: d, index: i, row: row)
                    result[d].insert((key: k, item: mineItems[k]!), at: at)
                }
            }
        }
        // 日の日付は、自分が変えた日だけ写す
        for d in mine.indices where d < result.count {
            let before = d < base.count ? base[d].date : nil
            if mine[d].date != before { dates[d] = mine[d].date }
        }
        if mine.count > base.count { ensureDay(mine.count - 1) }
        let merged = result.indices.map { TripDay(date: dates[$0], items: result[$0].map(\.item)) }
        guard mine.count < base.count else { return merged }
        // 仲間がその間に足した日の数は減らさない。仲間が場所を入れた日は落とさない
        return TripPlanEdit.droppingEmptyTail(merged, downTo: mine.count + max(0, server.count - base.count))
    }

    /// 日付（出発・帰着）は、自分が変えたときだけ自分の値・そうでなければ読み直した値
    static func rebaseDate(base: String?, mine: String?, server: String?) -> String? {
        (base ?? "") != (mine ?? "") ? mine : server
    }

    /// 題も同じ: 自分が直したときだけ自分の題
    static func rebaseTitle(base: String, mine: String?, server: String) -> String {
        guard let mine, mine != base else { return server }
        return mine
    }
}
