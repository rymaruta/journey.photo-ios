import SwiftUI

/// 写真の頁の「メッセージ」から会話へ持ってきた写真（2026-12-11 owner 決定・札 #875 の 2・#767）。
///
/// 会話を開くと欄の上に写真の札が入っていて、打って送ると**文と写真の札が1通で届く**（今の「送る」と同じ写真の引用・
/// `dmPhotoQuote.ts`。画像のファイルは渡らない＝持ち主の写真へ人を連れて行くだけ。CLAUDE.md「他人の写真は、その人のもの」）。
///
/// サーバーは**承認前の会話では写真を断る**（`dm.ts` の `requestPhoto`: まだ会話が無い・自分が始めて相手がまだ返していない）。
/// 今の DM の決まりはそのまま守り、そういう会話では札を付けず、どの写真の話かを欄の文の頭に入れて「相手が返信するまでは
/// 写真を送れません」と一言出す（2026-12-11 判断。黙って写真を落とさない・送る文は欄で見えて直せる）
struct DMPhotoDraft: Hashable {
    let photoId: String
    /// 札に出す題（写真の題・無ければ撮影地の短い呼び名・どちらも無ければ空）
    let cardTitle: String
    /// 承認前の会話で欄の頭に入れる文（`DMPhotoDraftRules.lead`・「「題」の写真について、」など）。
    /// 会話の画面はこの値を `DMPhotoDraftSlot.prefill(current:title:)` に渡す（名前は会話の画面の呼び方に合わせた）
    let title: String
    let imageURL: URL?

    /// - Parameters:
    ///   - photoTitle: 写真の題（無ければ空）
    ///   - location: 写真の撮影地（そのままの文字。短い呼び名はここで取る）
    init(photoId: String, photoTitle: String, location: String?, imageURL: URL?) {
        let title = photoTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = DMPhotoDraftRules.placeName(location)
        self.photoId = photoId
        self.cardTitle = title.isEmpty ? (place ?? "") : title
        self.title = DMPhotoDraftRules.lead(photoTitle: title, place: place)
        self.imageURL = imageURL
    }
}

enum DMPhotoDraftRules {

    /// 写真の札を付けて送れる会話か。**読み終えて、もう会話があり、承認前の残り（自分が始めた・まだ返されていない）が
    /// 無い**とき（`dm.ts`: 受け取ったリクエストへの返信は承認になるので写真も通る）
    static func attaches(loaded: Bool, isNew: Bool, remaining: Int?) -> Bool {
        loaded && !isNew && remaining == nil
    }

    /// 札の上の一言
    static var cardCaption: String { L("この写真について送ります", "Sending about this photo") }
    /// 札を外すボタンの読み上げ
    static var removeLabel: String { L("写真を外す", "Remove photo") }
    /// 承認前の会話で札を付けられないときの一言
    static var blockedNote: String {
        L("相手が返信するまでは写真を送れません。どの写真の話かを文の頭に入れました",
          "You can't send photos until they reply. We added which photo you mean to the start of your message.")
    }
    static var blockedNoteWithoutTitle: String {
        L("相手が返信するまでは写真を送れません", "You can't send photos until they reply.")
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

/// 送る1通と写真の札の結び。**押し直しは同じ鍵で送るので、写真も付いたまま**（`DMThreadLog` は文しか持たない）。
/// 画面を持たないので Linux の試験で見張る
struct DMPhotoDraftSlot: Equatable {
    /// 札を付けて送っている1通の鍵と写真
    private(set) var clientId: String?
    private(set) var photoId: String?
    /// 届いた（札を下ろす）
    private(set) var sent = false
    /// サーバーが写真を断った（承認前 `requestPhoto`・見せられない写真 `photoNotFound`）
    private(set) var refusedPhoto = false
    /// × で外した
    private(set) var removed = false
    /// 承認前の会話で、題を欄に入れるかを決めた（1回だけ）・実際に入れた
    private(set) var prefilled = false
    private(set) var titleAdded = false
    /// 開いた直後に欄へ焦点を移した（1回だけ）
    private(set) var focused = false

    private var open: Bool { !sent && !removed }

    /// 欄の上に札を出すか（送っている間は出さない: 吹き出しの方に入っている）
    func showsCard(attaches: Bool) -> Bool {
        open && !refusedPhoto && attaches && clientId == nil
    }

    /// 札を付けられない一言を出すか（読み終えて承認前だった・送ってから断られた）
    func showsBlockedNote(loaded: Bool, attaches: Bool) -> Bool {
        open && clientId == nil && (refusedPhoto || (loaded && !attaches))
    }

    /// 送り始める1通に札を結ぶ。札が出ているときだけ
    mutating func claim(clientId: String, photoId: String, attaches: Bool) {
        guard showsCard(attaches: attaches) else { return }
        self.clientId = clientId
        self.photoId = photoId
    }

    /// この1通に付ける写真（押し直しでも同じ）
    func photoId(for clientId: String) -> String? {
        clientId == self.clientId ? photoId : nil
    }

    mutating func succeeded(_ clientId: String) {
        guard clientId == self.clientId else { return }
        sent = true
    }

    /// 文が欄に戻された（断り）。写真の断りなら札は下ろし、ほかの断り（URL など）なら札を欄の上に戻す
    mutating func returned(_ clientId: String, code: String?) {
        guard clientId == self.clientId else { return }
        self.clientId = nil
        if code == "requestPhoto" || code == "photoNotFound" { refusedPhoto = true }
    }

    mutating func remove() { removed = true }

    /// 承認前の会話で欄に入れる文（`title` は `DMPhotoDraft.title`＝頭に入れる文）。**欄が空で、まだ入れていないときだけ**
    /// （打ちかけの文を上書きしない）
    mutating func prefill(current draft: String, title: String) -> String? {
        guard open, !prefilled else { return nil }
        prefilled = true
        guard draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !title.isEmpty else { return nil }
        titleAdded = true
        return title
    }

    /// 一言で「写真の題を文に入れました」と言うか。**入れた・これから入れる**ときだけ（打ちかけの文があって入れない回に
    /// 言わない）。入れる前の1回目の描画と入れた後で文を替えない
    func saysTitleAdded(current draft: String, title: String) -> Bool {
        titleAdded || (!prefilled && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                       && !title.isEmpty)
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
