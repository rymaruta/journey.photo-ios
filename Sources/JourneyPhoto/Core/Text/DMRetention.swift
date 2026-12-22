import Foundation

/// 長い会話の「古いメッセージは表示されなくなります」（2026-12-22 owner）。**画面を持たない**ので Linux の試験で見張る。
///
/// サーバーは会話1つを1行に持ち、200通か 40KB のどちらかを超えると**古い順に落とす**。1対1もグループも同じ数・同じ落とし方。
/// その9割に来た会話だけ、一番上に1行で知らせる（短い会話には出さない）。落とし始めた会話は、次の1通で必ず上限の近くに居続ける
/// （1通は長くても約 2KB）ので、出たり消えたりしない。
///
/// 自分に見えない通（会話を消す前の分・グループに入る前の分）があると数は少なめに出るが、それで合っている——
/// 見えない古い通から先に落ちるので、見えている通が落ち始めるのは、見えている分だけで上限に来てから
enum DMRetention {
    /// 会話の種類（保存している欄が少し違う）
    enum Room { case direct, group }

    /// 通の数の上限（サーバーの `dm.ts` の `DM_MESSAGES_MAX`・`groupChat.ts` の `GROUP_CHAT_MAX`）
    static let messagesMax = 200
    /// 会話の中身の JSON の大きさの上限（`dm.ts` の `DM_ITEM_BUDGET_BYTES`・`groupChat.ts` の `GROUP_CHAT_BUDGET_BYTES`）
    static let budgetBytes = 40 * 1024
    /// 知らせ始める所（上限の9割 = 180通か 36,864 バイト）
    static let noticeMessages = messagesMax * 9 / 10
    static let noticeBytes = budgetBytes * 9 / 10

    static var notice: String {
        L("古いメッセージは表示されなくなります", "Older messages will stop being shown")
    }

    /// 1行を出すか。数え終わる前でも、越えた所で止める
    static func showsNotice(_ messages: [DMMessage], room: Room) -> Bool {
        if messages.count >= noticeMessages { return true }
        var total = 1   // 外側の [ と ]、通の間のカンマ（通の数 − 1）
        for message in messages {
            total += storedBytes(message, room: room) + 1
            if total >= noticeBytes { return true }
        }
        return false
    }

    /// サーバーが保存している1通の JSON の大きさ（`DmMessage`・`GroupMessage` の欄。画面のために足して返す
    /// `mine`・札の中身・「写真を送りました」の埋め草は数えない）
    static func storedBytes(_ message: DMMessage, room: Room) -> Int {
        var fields = [field("id", message.id), field("from", message.from), field("t", message.t)]
        let text = message.photoOnly ? "" : message.text
        switch room {
        case .direct:
            fields.append(field("text", text))
            if let via = message.via { fields.append(field("via", via)) }
            if let storyId = message.storyId { fields.append(field("storyId", storyId)) }
            if message.heart { fields.append(13) }   // "heart":true と後ろの1つ
        case .group:
            fields.append(9)   // "n":1234 と後ろの1つ（通し番号は画面まで来ないので4けたと見る）
            if !text.isEmpty { fields.append(field("text", text)) }
            if let event = message.groupEvent { fields.append(eventBytes(event)) }
        }
        if let photoId = message.photoId { fields.append(field("photoId", photoId)) }
        // 前の { と後ろの }。区切りのカンマは欄ごとに1つ数えたので、最後の1つを引く
        return fields.reduce(1, +)
    }

    /// `"名前":"値"` と、後ろのカンマか閉じかっこ1つ
    private static func field(_ name: String, _ value: String) -> Int {
        name.utf8.count + 3 + jsonBytes(value) + 1
    }

    /// 真ん中の1行（`GroupEvent`）。`photoIds` は画面まで来ないので、枚数 × 番号1つぶんで見る
    private static func eventBytes(_ event: GroupEvent) -> Int {
        var inner = field("type", event.type)
        if !event.targets.isEmpty { inner += 12 + event.targets.reduce(0) { $0 + jsonBytes($1) + 1 } }
        if let name = event.name { inner += field("name", name) }
        if let count = event.count { inner += 9 + String(count).utf8.count + 13 + count * idBytes }
        return 9 + inner + 1
    }

    /// 番号（UUID 36字）1つと引用符・カンマ
    private static let idBytes = 39

    /// 引用符を入れた文字列の大きさ（UTF-8。日本語は1字3バイト・改行や引用符は2バイト・`JSON.stringify` と同じ）
    private static func jsonBytes(_ value: String) -> Int {
        value.utf8.reduce(2) { total, byte in
            switch byte {
            case 0x22, 0x5C, 0x08, 0x09, 0x0A, 0x0C, 0x0D: return total + 2
            case 0..<0x20: return total + 6
            default: return total + 1
            }
        }
    }
}
