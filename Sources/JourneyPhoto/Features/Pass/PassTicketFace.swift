import SwiftUI

/// 1枚のカードに描くもの（記録・引けた写真・持ち主）。画面の側で組む
struct PassCardContent: Identifiable, Equatable {
    let card: PassEncounter
    let photo: Photo
    let owner: UserProfile?
    /// 相手が出すと決めた居住地の都道府県
    let fromPrefecture: String?
    /// 同じ人と何回目か
    let meetingCount: Int

    var id: String { card.id }

    var name: String {
        if let owner { return owner.name }
        if let name = photo.displayName, !name.isEmpty { return name }
        return L("名前の無い人", "Unnamed")
    }

    /// 読み上げの呼び名（「〇〇さんの乗車券」・名前が無ければ「乗車券」）。**2026-11-14 判断**: 呼び名を「乗車券」にそろえた
    var ticketTitle: String { TheirTrunkText.ticketTitle(owner?.name ?? photo.displayName) }

    /// 住まい（都道府県庁のあたり）からすれちがった場所までの km。出せなければ nil
    var km: Int? { PassExchange.travelKm(fromPrefecture: fromPrefecture, to: card.place) }

    /// きっぷの種類（持ち主が分からなければ数えない）
    var kind: PassTicket.Kind {
        PassTicket.kind(meetingCount: card.ownerId == nil ? nil : meetingCount, km: km)
    }

    /// 券面（2026-10-17）。**持ち主の公開プロフィールが券面を見せてよいときだけ**相手が選んだ券面、ほかはマルス券。
    /// 決め手は `passFace`（印を外した Pro も立つ）、古いサーバーで無ければ `pro`（`UserProfile.showsPassFace`）。
    /// プロフィールは帳を開くときに引いたもの（`PassStore.resolve` の `owners`）を使い回す——カードごとに引き直さない
    var faceStyle: PassTicketFaceStyle {
        PassTicketFaceStyle.shown(wire: card.face, ownerIsPro: owner?.showsPassFace)
    }

    /// 表に描くもの。`photoGone` は、写真が消された・非公開になった券（写真を出さず、記号だけの窓にする）
    func face(calendar: Calendar = .current, photoGone: Bool = false) -> PassTicketFace {
        PassTicketFace(photo: photoGone ? nil : photo, kind: kind, number: PassExchange.numberLabel(card.number),
                       origin: PassTicket.origin(fromPrefecture, written: card.shownOrigin),
                       destination: PassTicket.destination(card.placeName, written: card.shownDestination),
                       name: name, distance: PassTicket.distanceLabel(km),
                       date: PassTicket.dateLabel(card.metHour, calendar: card.metCalendar(calendar)),
                       count: count, via: PassTicket.via(card.placeName), style: faceStyle, photoGone: photoGone)
    }

    /// 「回数」の欄（表と裏で同じ）
    private var count: String {
        PassTicket.countLabel(kind, meetingCount: card.ownerId == nil ? nil : meetingCount)
    }

    /// 裏に描くもの
    func backFace() -> PassTicketBackFace {
        PassTicketBackFace(kind: kind, number: PassExchange.numberLabel(card.number),
                           title: photo.displayTitle, note: card.shownNote,
                           noteHidden: card.noteHidden == true || card.noteHasContact,
                           issuer: PassTicket.issuer(name: name, prefecture: fromPrefecture),
                           section: PassTicket.sectionLabel(km), count: count,
                           footnote: PassTicket.receivedFootnote, style: faceStyle)
    }

    /// 前の記録（ひとことを伏せた等）を新しい記録に差し替える
    func with(card next: PassEncounter) -> PassCardContent {
        PassCardContent(card: next, photo: photo, owner: owner, fromPrefecture: fromPrefecture, meetingCount: meetingCount)
    }

    static func == (lhs: PassCardContent, rhs: PassCardContent) -> Bool {
        lhs.card == rhs.card && lhs.photo.id == rhs.photo.id && lhs.owner?.userId == rhs.owner?.userId
            && lhs.owner?.showsPassFace == rhs.owner?.showsPassFace
            && lhs.owner?.name == rhs.owner?.name
            && lhs.fromPrefecture == rhs.fromPrefecture && lhs.meetingCount == rhs.meetingCount
    }
}

extension PassStore {
    /// 見せてよいカードを、描くものにする（`book` は帳に綴じた全部・同じ人の回数を数える元）
    func contents(_ cards: [PassEncounter], book: [PassEncounter]) -> [PassCardContent] {
        let counts = PassBook.meetingCounts(book)
        return cards.compactMap { card in
            guard let photo = photos[card.photoId] else { return nil }
            return PassCardContent(card: card, photo: photo,
                                   owner: card.ownerId.flatMap { owners[$0] },
                                   fromPrefecture: prefecture(for: card),
                                   meetingCount: counts[card.id] ?? 1)
        }
    }
}

/// きっぷの表に描くもの（見本の乗車券も同じ形で作る）
struct PassTicketFace {
    let photo: Photo?
    let kind: PassTicket.Kind
    /// 「No.0087」。決まらないとき（自分の乗車券の見本）は nil
    let number: String?
    let origin: String
    let destination: String
    let name: String
    /// 「区間」の欄（例「9,712 km」）。出せなければ nil（欄は「—」）
    let distance: String?
    /// 「日付」の欄（例「10.17 14時」）。決まらなければ nil（欄は「—」）
    let date: String?
    /// 「回数」の欄（例「はじめて」・数えられなければ「—」）
    let count: String
    /// 「経由 〇〇」の行。場所の記録が無ければ nil（行ごと出さない）
    let via: String?
    /// 券面（2026-10-17・既定はマルス券）。決め方は `PassTicketFaceStyle.shown`・`own`
    var style: PassTicketFaceStyle = .mars
    /// 写真が見られなくなった（束の画面で、公開一覧に無いと分かった券）。写真の窓は灰色の面と記号だけになる
    var photoGone = false

    /// 左上の種類の名（`PassTicket.headline`）
    var headline: String { PassTicket.headline(kind) }
    /// 日付・区間・回数の3つの欄（`PassTicket.frontFields`）
    var fields: [PassTicket.Field] { PassTicket.frontFields(date: date, distance: distance, count: count) }

    /// 欄の値（0 日付・1 区間・2 回数）。無い欄は空の印
    func fieldValue(_ index: Int) -> String {
        let fields = fields
        return fields.indices.contains(index) ? fields[index].value : PassTicket.blank
    }

    /// 欄の読み上げ（値が空なら「なし」）
    func spokenField(_ index: Int) -> String {
        let fields = fields
        return fields.indices.contains(index) ? PassTicket.spokenField(fields[index]) : ""
    }
}

/// きっぷの裏に描くもの（届いたカードは `PassCardContent.backFace()`・自分のカードの見本は `preview`）。
/// 2026-10-16 判断（owner「自分のカードも回したい」）: 裏を記録（`PassEncounter`）から切り離し、表
/// （`PassTicketFace`）と同じく「描くもの」だけを渡す。自分のカードの見本も同じ裏の部品で描ける
struct PassTicketBackFace: Equatable {
    let kind: PassTicket.Kind
    /// 帯の右の「No.0087」（表と同じ）。決まらないとき（自分のカードの見本）は nil
    let number: String?
    /// 作品名
    let title: String
    /// 見せるひとこと（空なら出さない）
    let note: String
    /// ひとことを伏せている（「ひとことは伏せています」を出す）
    let noteHidden: Bool
    /// 「発行」
    let issuer: String
    /// 「区間」
    let section: String
    /// 「回数」
    let count: String
    /// 裾の一行（届いたカード＝`PassTicket.receivedFootnote`・見本＝`ownFootnote`）
    let footnote: String
    /// 券面（2026-10-18・owner「裏面デザイン変わってなくて悲しいね」）。**表と同じ決め方**で決める——届いたカードは
    /// `PassCardContent.faceStyle`（`PassTicketFaceStyle.shown`）、自分の見本は `PassTicketFaceStyle.own`。
    /// 回す部品（`PassSpinTicket`）は、念のため表の券面で描き直す（`styled`）ので、表と裏が割れることはない
    var style: PassTicketFaceStyle = .mars

    /// 券面だけを替えた写し（`PassSpinTicket` が表の券面にそろえる）
    func styled(_ style: PassTicketFaceStyle) -> PassTicketBackFace {
        var copy = self
        copy.style = style
        return copy
    }

    /// 発行・有効・区間・回数の4つの欄（`PassTicket.backFields`）
    var fields: [PassTicket.Field] { PassTicket.backFields(issuer: issuer, section: section, count: count) }

    /// 自分のカードの見本の裏（**相手の手元に届く形**）。
    /// - ひとことは電波に載る形（整えた字・連絡先の形は載らない＝`PassStore.payload` と同じ）
    /// - 発行の都道府県は「居住地から」を選んだときだけ（相手の端末でもそう読まれる・`PassStore.prefecture(for:)`）
    /// - 区間（km）と回数は会ってから決まるので「—」（表の番号・日付・区間・回数を「—」にするのと同じ扱い）
    static func preview(photoTitle: String?, note: String, name: String,
                        origin: PassSettings.Origin, homePrefecture: String?,
                        style: PassTicketFaceStyle = .mars) -> PassTicketBackFace {
        let cleaned = PassExchange.cleanNote(note)
        return PassTicketBackFace(kind: .plain, number: nil, title: photoTitle ?? L("選んだ写真", "Your photo"),
                                  note: PassExchange.containsContact(cleaned) ? "" : cleaned, noteHidden: false,
                                  issuer: PassTicket.issuer(name: name, prefecture: origin == .home ? homePrefecture : nil),
                                  section: PassTicket.sectionLabel(nil),
                                  count: PassTicket.countLabel(.plain, meetingCount: nil),
                                  footnote: PassTicket.ownFootnote, style: style)
    }
}
