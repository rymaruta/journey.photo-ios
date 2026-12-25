import SwiftUI

/// 写真の頁の「メッセージ」から会話へ持ってきた写真（2026-12-11 owner 決定・札 #875 の 2・#767）。
///
/// 会話を開くと欄の上に写真の札が入っていて、打って送ると**文と写真の札が1通で届く**（今の「送る」と同じ写真の引用・
/// `dmPhotoQuote.ts`。画像のファイルは渡らない＝持ち主の写真へ人を連れて行くだけ。CLAUDE.md「他人の写真は、その人のもの」）。
///
/// サーバーは**承認前の会話では写真を断る**（`dm.ts` の `requestPhoto`: まだ会話が無い・自分が始めて相手がまだ返していない）。
/// **ただし受け取る相手自身の写真は通す**（2026-12-12 判断・札 #883）。写真の頁の「メッセージ」は作者との会話を開くので、
/// ふつうは承認前でも札を付けて送れる（`DMPhotoDraftRules.canAttach`）。
/// それ以外（相手の写真ではない・サーバーが断った）では札を付けず、どの写真の話かを欄の文の頭に入れて「この写真は、
/// 相手が返信するまで送れません」と一言出す（2026-12-11 判断・2026-12-12 に「この写真は」の形へ。黙って写真を落とさない・
/// 送る文は欄で見えて直せる・`DMPhotoDraftRules.blockedNote`）
struct DMPhotoDraft: Hashable {
    let photoId: String
    /// 写真の持ち主（会話の相手の写真かを見る・送った直後の札の `ownerId`）
    let ownerId: String
    /// 札に出す題（写真の題・無ければ撮影地の短い呼び名・どちらも無ければ空）
    let cardTitle: String
    /// 写真の題と撮影地の短い呼び名（送った直後に会話へ出す写真の札・`quote()`）
    let photoTitle: String
    let place: String?
    /// 承認前の会話で欄の頭に入れる文（`DMPhotoDraftRules.lead`・「「題」の写真について、」など）
    let lead: String
    let imageURL: URL?

    /// - Parameters:
    ///   - photoTitle: 写真の題（無ければ空）
    ///   - location: 写真の撮影地（そのままの文字。短い呼び名はここで取る）
    init(photoId: String, ownerId: String, photoTitle: String, location: String?, imageURL: URL?) {
        let title = photoTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = DMPhotoDraftRules.placeName(location)
        self.photoId = photoId
        self.ownerId = ownerId
        self.cardTitle = title.isEmpty ? (place ?? "") : title
        self.photoTitle = title
        self.place = place
        self.lead = DMPhotoDraftRules.lead(photoTitle: title, place: place)
        self.imageURL = imageURL
    }

    /// 送った直後に会話へ出す写真の札（サーバーの答えを待たずに出す・「＋」の写真と同じ `log.begin(photo:)`）
    func quote() -> DMPhotoQuote {
        DMPhotoQuote(id: photoId, state: "live", src: imageURL?.absoluteString,
                     title: photoTitle.isEmpty ? nil : photoTitle, location: place, ownerId: ownerId)
    }

    /// 会話の相手の写真か（大文字小文字を区別しない・`AuthorMessage.isConversationPeer`）
    func isOwned(by peer: String?) -> Bool {
        AuthorMessage.isConversationPeer(peer, ownerId: ownerId)
    }
}

enum DMPhotoDraftRules {

    /// 写真の札を付けて送れる会話か。ふだんは「＋」と同じ門（`DMAttach.canAttach`）。**相手自身の写真なら、
    /// 承認前（まだ会話が無い・自分が始めて返事待ち）でも送れる**会話なら付ける（2026-12-12 判断・札 #883・
    /// サーバーの `dm.ts` の `isRecipientsVisiblePhoto`）。3通を使い切った会話（`canSend` が偽）では付けない
    static func canAttach(canSend: Bool, isNew: Bool, remaining: Int?, ownedByPeer: Bool) -> Bool {
        ownedByPeer ? canSend : DMAttach.canAttach(canSend: canSend, isNew: isNew, remaining: remaining)
    }

    /// 札の上の一言
    static var cardCaption: String { L("この写真について送ります", "Sending about this photo") }
    /// 札を外すボタンの読み上げ
    static var removeLabel: String { L("写真を外す", "Remove photo") }
    /// 承認前の会話で札を付けられないときの一言。**写真全般ではなく「この写真は」と言う**（2026-12-12・札 #883:
    /// 相手自身の写真なら承認前でも送れるので、「写真を送れません」は言い過ぎ）。`titleAdded` は題を欄に入れたとき
    static func blockedNote(titleAdded: Bool, language: String = Locale.preferredAppLanguage) -> String {
        let note = L("この写真は、相手が返信するまで送れません", "This photo can't be sent until they reply.", language: language)
        guard titleAdded else { return note }
        return note + L("。どの写真の話かを文の頭に入れました", ". We added which photo you mean to the start of your message.",
                        language: language)
    }

    /// まだ会話が無いときの一言（1通目の決まりと写真の一言を1つにまとめる・2026-12-11 確かめ役: 一言が2つ重なっていた）。
    /// どちらの文も使い回す（`DMText.firstMessageNote` と `blockedNote`・写しを作らない）
    static func firstMessageNote(name: String, titleAdded: Bool, language: String = Locale.preferredAppLanguage) -> String {
        DMText.firstMessageNote(name: name, language: language) + L("。", ". ", language: language)
            + blockedNote(titleAdded: titleAdded, language: language)
    }

    /// 写真の札を付けた1通が断られたときの欄の上の一言。写真が見られなくなった（`photoNotFound`）ときだけ。
    /// ほかの断りは nil（サーバーの言葉・`DMText.refusal`）
    static func refusalText(code: String?) -> String? {
        code == "photoNotFound" ? L("この写真は送れなくなりました", "This photo can no longer be sent.") : nil
    }

    /// 写真の札を付けた1通が断られたときに、欄の上の赤い一言（`actionError`）に出す文。**承認前の断り（`requestPhoto`）は
    /// 出さない**——札を下ろして承認前の一言（`blockedNote`）に替わるので、同じことを2行で言わない（2026-12-12 確かめ役）。
    /// 写真が見られなくなったら `refusalText`、ほかはサーバーの言葉（`fallback`）
    static func actionText(code: String?, fallback: String?) -> String? {
        if code == "requestPhoto" { return nil }
        return refusalText(code: code) ?? fallback
    }

    /// 札を付けられない会話で、欄が空なら頭に入れる文（2026-12-11 判断・撮影地の文字をそのまま入れると不自然だった）:
    /// 題があれば「「題」の写真について、」、無ければ撮影地の短い呼び名で「瀋陽市で撮った写真について、」、
    /// どちらも無ければ「この写真について、」
    static func lead(photoTitle: String, place: String?) -> String {
        if !photoTitle.isEmpty {
            return L("「\(photoTitle)」の写真について、", "About your photo \"\(photoTitle)\": ")
        }
        if let place, !place.isEmpty {
            return L("\(place)で撮った写真について、", "About your photo taken in \(place): ")
        }
        return L("この写真について、", "About this photo: ")
    }

    /// 撮影地のいちばん短い呼び名。**先頭の欠片**（場所の検索の答えは小さい順・人が打った短い地名はそのまま）から、
    /// 括弧の中（「蔵王キツネ村（宮城県白石市）」の県と市）と番地・郵便番号の欠片を落とす。無ければ nil
    ///
    ///     「瀋陽市, 遼寧省, 中国」→「瀋陽市」　「蔵王キツネ村（宮城県白石市）」→「蔵王キツネ村」　「京都府京都市」→ そのまま
    static func placeName(_ raw: String?) -> String? {
        let parts = (raw ?? "").components(separatedBy: CharacterSet(charactersIn: ",，、"))
            .map { part -> String in
                var name = part
                for open in ["（", "("] {
                    if let cut = name.range(of: open) { name = String(name[..<cut.lowerBound]) }
                }
                return name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty && $0.rangeOfCharacter(from: .letters) != nil }
        return parts.first
    }
}

/// 会話の欄から送る1通の判断（2026-12-11 確かめ役: 画面の外に出して値で見張る）
enum DMSendRules {

    /// 送れるか。写真の札があれば、文が空でも送れる
    static func sendEnabled(canSend: Bool, offline: Bool, sending: Bool, draft: String, hasPhoto: Bool) -> Bool {
        canSend && !offline && !sending && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || hasPhoto)
    }

    /// 送り始めたら、欄の打ちかけの控えから外すか（送り終えるまでは `DMOutbox` が持つ）。**打った文の1通だけ**（「＋」から送った1通は欄の文ではない）。
    /// 写真の札を付けて欄から送った1通も打った文（`attached` は立てない）
    static func forgetsTypingDraft(_ item: DMOutgoing?) -> Bool {
        item?.attached != true
    }

    /// 断られたとき、会話を見ていなければ、欄に戻さず外しもせずに訳を付けて残す（開いたときに何が送れなかったか分かる・
    /// 2026-12-21）。「もう一度送る」を押せば、見ている間の断りとして扱う。会話ごと見られないときはそのまま
    static func shown(_ refusal: Refusal, isShowing: Bool) -> Refusal {
        isShowing || refusal == .unavailable ? refusal : .retry
    }

    /// 断られたあとの扱い
    enum Refusal: Equatable {
        /// 会話ごと見られない（消した・ブロックの関係）
        case unavailable
        /// 写真の頁から持ってきた写真の1通: 札を下ろし、打った文は欄に戻す
        case photoDraft
        /// 「＋」から送った1通: 外して欄の上に訳
        case attached
        /// 打った文を欄に戻す（URL・上限など）
        case toField
        /// 吹き出しに残して「もう一度送る」
        case retry
    }

    /// **写真が見られなくなった 404（`photoNotFound`）は、会話ごと見られない扱いにしない**（2026-12-11 確かめ役）
    static func refusal(status: Int, code: String?, draftPhoto: Bool, attached: Bool) -> Refusal {
        // 見られない写真・送れない旅行プランの 404 は、会話が無いのではない（送る物の断り）
        if status == 404 && code != "photoNotFound" && code != "tripPlanNotFound" { return .unavailable }
        guard DMText.returnsToField(code: code) else { return .retry }
        if draftPhoto { return .photoDraft }
        if attached { return .attached }
        return .toField
    }
}

/// 持ってきた写真の札の状態（届いた・外した・断られた・欄に題を入れた・焦点を移した）。
/// **送る1通の鍵と写真は会話の控え（`DMThreadLog`・`log.begin(photo:)`）が持つ**——押し直しも同じ鍵・同じ写真で送る
/// （`retryItem`）。ここで写しを持たない（2026-12-11 確かめ役）。画面を持たないので Linux の試験で見張る
struct DMPhotoDraftSlot: Equatable {
    /// 届いた（札を下ろす）
    private(set) var sent = false
    /// サーバーが承認前で写真を断った（`requestPhoto`・相手自身の写真でない、または新しい決まりの前のサーバー）。
    /// 札を下ろし、承認前の一言に替える
    private(set) var refusedPhoto = false
    /// × で外した・写真が見られなくなった（`photoNotFound`）
    private(set) var removed = false
    /// 承認前の会話で、題を欄に入れるかを決めた（1回だけ）・実際に入れた
    private(set) var prefilled = false
    private(set) var titleAdded = false
    /// 開いた直後に欄へ焦点を移した（1回だけ）
    private(set) var focused = false

    /// 欄の上に札を出すか。「＋」と同じ門（`canAttach`）で、送っている間（`inFlight`: 控えに同じ写真の1通がある）は出さない
    func showsCard(canAttach: Bool, inFlight: Bool) -> Bool {
        !sent && !removed && !refusedPhoto && canAttach && !inFlight
    }

    /// 札を付けられない一言を出すか（読み終えて承認前だった・送ってから承認前で断られた）。
    /// **送れない会話（`canSend` が偽: 承認前の3通を使い切った・退会した相手）では出さない**（2026-12-11 確かめ役）
    func showsBlockedNote(loaded: Bool, canSend: Bool, canAttach: Bool, inFlight: Bool) -> Bool {
        !sent && !removed && !inFlight && canSend && (refusedPhoto || (loaded && !canAttach))
    }

    mutating func succeeded() { sent = true }

    /// 札を付けた1通が断られた。承認前なら一言に替え、写真が見られなくなったら札を下ろす。ほかの断り（URL など）は札を戻す
    mutating func refused(code: String?) {
        switch code {
        case "requestPhoto": refusedPhoto = true
        case "photoNotFound": removed = true
        default: break
        }
    }

    mutating func remove() { removed = true }

    /// 承認前の会話で欄に入れる文（`DMPhotoDraft.lead`）。**欄が空で、まだ入れていないときだけ**
    /// （打ちかけの文を上書きしない）
    mutating func prefill(current draft: String, lead: String) -> String? {
        guard !sent, !removed, !prefilled else { return nil }
        prefilled = true
        guard draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !lead.isEmpty else { return nil }
        titleAdded = true
        return lead
    }

    /// 一言で「写真の題を文に入れました」と言うか。**入れた・これから入れる**ときだけ（打ちかけの文があって入れない回に
    /// 言わない）。入れる前の1回目の描画と入れた後で文を替えない
    func saysTitleAdded(current draft: String, lead: String) -> Bool {
        titleAdded || (!prefilled && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                       && !lead.isEmpty)
    }

    /// 開いた直後に1回だけ欄へ焦点を移すか
    mutating func focusOnce() -> Bool {
        guard !focused else { return false }
        focused = true
        return true
    }
}

/// 欄の上の写真の札（小さな写真 44×55・「この写真について送ります」・題・右に × の当たり 44）。
/// 黒地の札（surface-1・白 8% の縁・角 12）。写真の上ではないので灰は不透明の text-3
struct DMPhotoDraftCard: View {
    let draft: DMPhotoDraft
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: JPSpace.s) {
            RemoteImage(url: draft.imageURL)
                .frame(width: 44, height: 55)
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(DMPhotoDraftRules.cardCaption)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                if !draft.cardTitle.isEmpty {
                    Text(draft.cardTitle)
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.foreground)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(DMPhotoDraftRules.removeLabel)
            .accessibilityIdentifier("dm.photoDraft.remove")
        }
        .padding(.leading, JPSpace.xs)
        .padding(.vertical, JPSpace.xxs)
        .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.field))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.field).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dm.photoDraft")
    }
}
