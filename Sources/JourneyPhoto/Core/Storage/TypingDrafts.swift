import Foundation

/// **打ちかけの文**（ストーリーへの返信・1対1とグループのメッセージ・写真のコメント・旅行プランの会話・「話す」のシート）。
/// 別の画面へ移っても、戻ったら欄に戻す（2026-11-30 判断・owner「細かいとこまでこだわりたい」）。
///
/// - 以前は欄の文を画面の中（`@State`・ViewModel）だけに持っていたので、会話や写真から戻ると打ちかけの文が消えた。
///   ストーリーの返信だけは同じ日に `StoryPlayback.ReplyDrafts` で覚えるようにしていたので、それをここへまとめた（写しを作らない）
/// - 覚えるのは**アプリを開いている間だけ**（`session`・端末には保存しない）。場所（会話の id・写真の id など）ごとに1つ
/// - 空白だけの文は覚えない。**送れたときだけ**忘れる（`sent`）。送るために欄を空にしただけでは忘れない（`fieldChanged`）
/// - 期限のある場所（ストーリー）は、期限が過ぎたら返さず、次に覚えるときに捨てる
/// - **人が替わったら捨てる**（`use(owner:)`）。ログアウトしただけ（nil）なら残す——同じ人が入り直せば続きを書ける
struct TypingDrafts: Equatable {

    /// 文を打つ場所
    enum Place: Hashable {
        /// ストーリーへの返信（ストーリーの id）
        case story(String)
        /// 1対1のメッセージ（会話の id）
        case dm(String)
        /// グループのメッセージ（グループの id）
        case group(String)
        /// 写真のコメント（写真の id）
        case comment(String)
        /// お知らせの「コメントに続けて返す」で書く、1つのコメントへの返信（写真の id とコメントの id・2026-12-22）。
        /// 同じ写真に返す相手が何人もいるので、写真ごとの `comment` に置くと、前の人へ書きかけた文が次の人の欄に出る
        case commentReply(photoId: String, commentId: String)
        /// 旅行プランの会話（プランの id）。2026-12-21 判断（細かい直し 11）: 日程やお金のタブへ替えると会話の画面ごと
        /// 作り直され、打ちかけが消えていた。1対1の会話と同じく開いたときに戻し、送れたら忘れる
        case trip(String)
        /// 「話す」のシート（写真の id と相手の id・2026-12-28）。閉じても、開き直せば欄に戻す
        case photoTalk(photoId: String, peerId: String)
    }

    private struct Entry: Equatable {
        let text: String
        /// その場所が消える時刻（nil＝期限で消さない）
        let expiresAt: Date?

        func isExpired(_ now: Date) -> Bool { expiresAt.map { $0 <= now } ?? false }
    }

    private var drafts: [Place: Entry] = [:]
    /// 書きかけが返信なら、その相手のコメントの id（写真のコメントだけが使う・2026-12-21）。
    /// 文だけ戻って相手が消え、返信のつもりの文がふつうのコメントで出ていた。
    /// 「返信」を押してから打ち始めるので文とは別に持ち、**文が無ければ返さない**（`replyTarget`）
    private var replyTargets: [Place: String] = [:]
    /// 「話す」で送れなかった1通の鍵（2026-12-28）。シートと一緒に消えると、開き直して押し直したときに別の鍵になり、
    /// 答えだけ落ちて届いていた1通が二重に届く。書きかけと同じく、開いている間だけ持ち、人が替わったら捨てる
    var photoKeys = DMPhotoSend.Keys()
    /// 送れたか分からないコメント（`UnconfirmedComment`）。書きかけと同じ間だけ持ち、人が替わったら捨てる
    var unconfirmedComments: [UnconfirmedComment.Key: UnconfirmedComment] = [:]
    /// 送れたか分からない、旅の会話の1通（`UnconfirmedTripChat`）。持つ間は上と同じ
    var unconfirmedTripChats: [UnconfirmedTripChat.Key: UnconfirmedTripChat] = [:]
    /// 書きかけを持っている人（人が替わったら捨てる）
    private var owner: String?

    init() {}

    /// アプリを開いている間の書きかけ（どの画面からも同じもの）
    static let session = Locked(TypingDrafts())

    /// その場所の書きかけ（無い・期限が過ぎたなら空）
    func text(on place: Place, now: Date = Date()) -> String {
        guard let entry = drafts[place], !entry.isExpired(now) else { return "" }
        return entry.text
    }

    /// 書きかけを覚える。**空白だけなら忘れる**（空の欄を「書きかけ」と数えない）。
    /// 期限が過ぎた書きかけは、ここで一緒に捨てる
    mutating func set(_ text: String, on place: Place, expiresAt: Date? = nil, now: Date = Date()) {
        drafts = drafts.filter { !$0.value.isExpired(now) }
        drafts[place] = Self.hasText(text) ? Entry(text: text, expiresAt: expiresAt) : nil
    }

    /// 今の人を知らせる。**別の人が入ったら、前の人の書きかけを捨てる**（ログアウトの nil では捨てない）
    mutating func use(owner next: String?) {
        guard let next else { return }
        if let owner, owner != next {
            drafts = [:]
            replyTargets = [:]
            photoKeys = DMPhotoSend.Keys()
            unconfirmedComments = [:]
            unconfirmedTripChats = [:]
        }
        owner = next
    }

    /// その場所の書きかけの、返信の相手のコメントの id。書きかけが無ければ nil
    func replyTarget(on place: Place, now: Date = Date()) -> String? {
        text(on: place, now: now).isEmpty ? nil : replyTargets[place]
    }

    mutating func setReplyTarget(_ commentId: String?, on place: Place) {
        replyTargets[place] = commentId
    }

    /// 送れる文字が入っているか（空白・改行だけは数えない）
    static func hasText(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// その場所の書きかけを `store` から読む（画面を開いたとき・別の場所へ移ったとき）
    static func recalled(_ place: Place, from store: Locked<TypingDrafts> = session, now: Date = Date()) -> String {
        store.withLock { $0.text(on: place, now: now) }
    }

    /// 返信の相手を `store` から読む（画面を開いたとき・別の写真へ移ったとき）。
    /// 書きかけの文が無い回は忘れる——次に打つ文まで、前に押した「返信」の相手に付けない
    static func recalledReply(_ place: Place, from store: Locked<TypingDrafts> = session) -> String? {
        store.withLock { drafts -> String? in
            let target = drafts.replyTarget(on: place)
            drafts.setReplyTarget(target, on: place)
            return target
        }
    }

    /// 返信の相手を `store` に覚える（nil なら忘れる）
    static func rememberReply(_ commentId: String?, on place: Place, in store: Locked<TypingDrafts> = session) {
        store.withLock { $0.setReplyTarget(commentId, on: place) }
    }

    /// その場所の書きかけを `store` に覚える（空なら忘れる・送ったあとは空で呼ぶ）
    static func remember(_ text: String, on place: Place, expiresAt: Date? = nil,
                         in store: Locked<TypingDrafts> = session, now: Date = Date()) {
        store.withLock { $0.set(text, on: place, expiresAt: expiresAt, now: now) }
    }

    /// 欄の文が変わったときに覚える（メッセージとグループの欄）。**送るために欄を空にした回（`clearedToSend`）は覚え直さない**——
    /// 送った文はメッセージなら送り始めに会話の箱（`DMOutbox`・2026-12-21）へ移し、`sent` で忘れる。断られて欄に戻したら `remember` で覚え直す。
    /// 2026-11-30 判断（確かめ役の指摘）: 前は送るを押した時点で空で覚え直して忘れていたので、送っている間に会話から戻ると
    /// 送れなかった文が消えた。写真のコメント（`PhotoDetailViewModel.postComment`・送れるまで欄を空にしない）と同じ持ち方にした
    static func fieldChanged(_ text: String, on place: Place, clearedToSend: Bool, in store: Locked<TypingDrafts> = session) {
        guard !clearedToSend else { return }
        remember(text, on: place, in: store)
    }

    /// 送れた文を忘れる。**覚えている文が送った文と同じときだけ**（送っている間に別の文を打ち始めていたら残す）
    static func sent(_ text: String, on place: Place, in store: Locked<TypingDrafts> = session) {
        let sent = text.trimmingCharacters(in: .whitespacesAndNewlines)
        store.withLock { drafts in
            guard drafts.text(on: place).trimmingCharacters(in: .whitespacesAndNewlines) == sent else { return }
            drafts.set("", on: place)
            drafts.setReplyTarget(nil, on: place)
        }
    }

    /// 人が替わった（`RootView` が知らせる）
    static func userChanged(to userId: String?, in store: Locked<TypingDrafts> = session) {
        store.withLock { $0.use(owner: userId) }
    }
}
