import Foundation

/// 旅行プランのお金のメモ（2026-12-13・次のおすすめ6案の案4・札 #896・サーバーの `api-user/src/tripMoney.ts`）。
///
/// 誰が何にいくら払ったかを書き、合計と1人あたりと、精算するならの送り方を出す。**お金は動かさない**（メモだけ）。
/// いまは円だけ（サーバーの `currency` は "JPY"）。割るのは今の仲間の人数。抜けた人が払った分は「抜けた人」として残し、
/// 精算の送り方には入れない（今の仲間で割れないため）
enum TripMoney {

    /// 1件の上限（サーバーと同じ）
    static let itemsMax = 100
    static let titleMax = 40
    static let amountMax = 10_000_000

    struct Expense: Decodable, Equatable, Identifiable {
        let id: String
        let title: String
        let amount: Int
        let paidBy: String
        let createdBy: String?
        let createdAt: String?
    }

    struct Member: Decodable, Equatable {
        let userId: String
        let name: String
    }

    /// サーバーの答え（一覧・書いたあと、同じ形）
    struct Book: Decodable, Equatable {
        var currency: String
        var items: [Expense]
        var members: [Member]

        init(currency: String = "JPY", items: [Expense] = [], members: [Member] = []) {
            self.currency = currency
            self.items = items
            self.members = members
        }

        private enum CodingKeys: String, CodingKey { case currency, items, members }

        /// 壊れた1件で一覧ごと落とさない
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            currency = ((try? c.decodeIfPresent(String.self, forKey: .currency)) ?? nil) ?? "JPY"
            items = ((try? c.decodeIfPresent([Lossy<Expense>].self, forKey: .items)) ?? nil)?.compactMap(\.value) ?? []
            members = ((try? c.decodeIfPresent([Lossy<Member>].self, forKey: .members)) ?? nil)?.compactMap(\.value) ?? []
        }
    }

    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    // MARK: - 数

    static func total(_ book: Book) -> Int { book.items.reduce(0) { $0 + max(0, $1.amount) } }

    /// 1人あたり（今の仲間で割って四捨五入）。仲間がいなければ nil
    static func perPerson(_ book: Book) -> Int? {
        guard !book.members.isEmpty else { return nil }
        return Int((Double(total(book)) / Double(book.members.count)).rounded())
    }

    struct Transfer: Equatable {
        let from: String
        let to: String
        let amount: Int
    }

    /// 精算するなら、誰から誰へいくら送るか（送る回数がなるべく少ない形）。
    /// 今の仲間だけで割る。抜けた人の払いは数えない（その人には返せないので、残る人の分だけで合わせる）。
    /// 1円の端数は払った少ない人の側に寄せる（合計がずれない）
    static func settlements(_ book: Book) -> [Transfer] {
        let ids = book.members.map(\.userId)
        guard ids.count > 1 else { return [] }
        let counted = book.items.filter { ids.contains($0.paidBy) }
        let sum = counted.reduce(0) { $0 + max(0, $1.amount) }
        guard sum > 0 else { return [] }
        var paid: [String: Int] = [:]
        for item in counted { paid[item.paidBy, default: 0] += max(0, item.amount) }
        // 割った額。1円の端数は払った少ない人から1円ずつ持つ（送る人が「1人あたり」の切り上げで送り、
        // 画面の「1人あたり」と送る額がそろう。合計は1円もずれない）
        let share = sum / ids.count
        let rest = sum - share * ids.count
        let order = ids.enumerated().sorted { (paid[$0.element] ?? 0, $0.offset) < (paid[$1.element] ?? 0, $1.offset) }.map(\.element)
        var owe: [String: Int] = [:]
        for (rank, id) in order.enumerated() { owe[id] = share + (rank < rest ? 1 : 0) }
        // 差（正: もらう、負: 送る）
        var balance = ids.map { (id: $0, value: (paid[$0] ?? 0) - (owe[$0] ?? 0)) }
        var transfers: [Transfer] = []
        while true {
            balance.sort { $0.value > $1.value }
            guard let creditor = balance.first, creditor.value > 0,
                  let debtor = balance.last, debtor.value < 0 else { break }
            let amount = min(creditor.value, -debtor.value)
            transfers.append(Transfer(from: debtor.id, to: creditor.id, amount: amount))
            balance[0].value -= amount
            balance[balance.count - 1].value += amount
        }
        return transfers
    }

    // MARK: - 言葉

    /// 払った人の名前（自分は「あなた」、抜けた人は「抜けた人」）
    static func payerName(_ id: String, book: Book, me: String?) -> String {
        if id == me { return L("あなた", "You") }
        return book.members.first { $0.userId == id }?.name ?? L("抜けた人", "A former member")
    }

    static func paidLine(_ id: String, book: Book, me: String?) -> String {
        let name = payerName(id, book: book, me: me)
        return L("\(name)が出した", "Paid by \(name)")
    }

    /// 「1,200」の形（単位は脇に小さく出す）
    static func yen(_ amount: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "ja_JP")
        return f.string(from: NSNumber(value: amount)) ?? "\(amount)"
    }

    /// 合計の1行「3人で 58,260円」。数だけ白くするので、数の前と後ろを分けて返す
    static func totalParts(people: Int, total: Int) -> (lead: String, amount: String, tail: String) {
        (L("\(people)人で ", ""), yen(total), L("円", " yen for \(people)"))
    }

    static func transferLine(_ t: Transfer, book: Book, me: String?) -> String {
        let from = payerName(t.from, book: book, me: me)
        let to = payerName(t.to, book: book, me: me)
        return L("\(from)から\(to)へ", "\(from) to \(to)")
    }

    /// 金額の欄（数字だけ・カンマや「円」は外して読む）。空や0、上限を超えたら nil
    static func parseAmount(_ text: String) -> Int? {
        // 全角の数字（０〜９）も読む
        let cleaned = String(text.unicodeScalars.compactMap { scalar -> Character? in
            if (0x30...0x39).contains(scalar.value) { return Character(scalar) }
            if (0xFF10...0xFF19).contains(scalar.value) { return Character(Unicode.Scalar(scalar.value - 0xFF10 + 0x30)!) }
            return nil
        })
        guard !cleaned.isEmpty, cleaned.count <= 9, let value = Int(cleaned), value > 0, value <= amountMax else { return nil }
        return value
    }
}
