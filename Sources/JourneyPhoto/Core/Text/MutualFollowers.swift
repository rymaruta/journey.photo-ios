import Foundation

/// 人のページの「A、B ほか N人がフォローしています」（2026-12-19 板「最高の案」の案8・40p）。
///
/// **相手のフォロワーと、自分のフォロー中を端末で突き合わせる。** 新しいサーバーの口もデータの形の変更も無い。
///
/// - 相手のフォロワーは今の口（`GET /users/{id}/followers`）が返す**新しい順の最大50人**だけ
///   （名前を1人ずつ引く口なので、サーバーが50人で切っている）。フォロワーの多い人で何百人も読まない
/// - だから**全部を見られたとき（50人に収まる）だけ人数を言い切る。** 切られていたら「ほか N人以上」と言う
///   （見ていない分にもいるかもしれない）。2人以下しか見つからなくても、名前だけなら言い切ってよい（その人たちは本当にフォローしている）
/// - 自分、退会した人、ブロックの関係の人は入れない
/// - 1人もいなければ行ごと出さない
///
/// 画面を持たない層に置いてあるので、Linux の `swift test` で確かめられる
enum MutualFollowers {

    /// 名前を出す人数（板 40p: 2人）と、顔を重ねる数（3つ）
    static let namedLimit = 2
    static let faceLimit = 3

    struct Summary: Equatable {
        /// 見つかった人（相手のフォロワーの並びの順＝新しい順）
        let people: [FollowUser]
        /// 相手のフォロワーを全部は見ていない（サーバーが切った・一覧が追いついていない）
        let partial: Bool

        var named: [FollowUser] { Array(people.prefix(MutualFollowers.namedLimit)) }
        var faces: [FollowUser] { Array(people.prefix(MutualFollowers.faceLimit)) }
        var others: Int { max(0, people.count - named.count) }
    }

    /// 突き合わせる。
    /// - Parameters:
    ///   - followers: 相手のフォロワー（`FollowList.users`）
    ///   - total: 相手のフォロワーの数（`FollowList.total`）。並びより多ければ一部しか見ていない
    ///   - myFollowing: 自分がフォローしている人の id
    ///   - me: 自分の id
    ///   - hidden: ブロックの関係の人（`ModerationStore.blockedUserIds`）
    static func summary(followers: [FollowUser], total: Int, myFollowing: Set<String>, me: String?,
                        hidden: Set<String> = []) -> Summary? {
        guard let me else { return nil }
        var seen = Set<String>()
        let people = followers.filter { user in
            user.deleted != true && user.id != me && !hidden.contains(user.id)
                && myFollowing.contains(user.id) && seen.insert(user.id).inserted
        }
        guard !people.isEmpty else { return nil }
        return Summary(people: people, partial: total > followers.count)
    }

    /// 1行の文の切れ目。名前（`isName`）は画面で白の太字にする（板 40p）
    struct Segment: Equatable {
        let text: String
        let isName: Bool
    }

    /// 1行の文（板 40p:「haru_photo、tabi_kumo ほか1人がフォローしています」）を、名前とそれ以外に分けて
    static func segments(_ summary: Summary) -> [Segment] {
        var out: [Segment] = []
        for (i, user) in summary.named.enumerated() {
            if i > 0 { out.append(Segment(text: L("、", ", "), isName: false)) }
            out.append(Segment(text: user.displayName, isName: true))
        }
        let others = summary.others
        let tail: String
        if others == 0 {
            tail = L(" がフォローしています", summary.named.count == 1 ? " follows this account" : " follow this account")
        } else if summary.partial {
            tail = L(" ほか\(others)人以上がフォローしています", " and \(others)+ others follow this account")
        } else {
            tail = L(" ほか\(others)人がフォローしています",
                     others == 1 ? " and 1 other follow this account" : " and \(others) others follow this account")
        }
        out.append(Segment(text: tail, isName: false))
        return out
    }

    /// 1行の文（切れ目をつないだもの）
    static func line(_ summary: Summary) -> String {
        segments(summary).map(\.text).joined()
    }

    /// 読み上げ（板 40p の aria-label: 「フォローしている人のうち3人がフォローしています。一覧を見る」）
    static func accessibilityLabel(_ summary: Summary) -> String {
        let n = summary.people.count
        let ja = summary.partial ? "\(n)人以上" : "\(n)人"
        let en = summary.partial ? "\(n)+ people" : (n == 1 ? "1 person" : "\(n) people")
        return L("あなたがフォローしている人のうち\(ja)がフォローしています。一覧を見る",
                 "Followed by \(en) you follow. See the list")
    }
}
