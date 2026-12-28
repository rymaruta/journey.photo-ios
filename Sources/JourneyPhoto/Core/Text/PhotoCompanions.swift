import Foundation

/// 写真の「一緒に行った人」の決まりと言葉（2026-12-21・最高の案 21h・板「journey.photo 最高の案」の CompanionPick）。
///
/// - 選べるのは、おたがいにフォローしている人（自分をフォローしていて、自分もフォローしている人）だけ。5人まで
/// - 付けた直後は「確認待ち」。相手が認めると、写真に名前が出る（認めるまでは持ち主と相手の2人にだけ見える）
/// - 投稿の画面で選んだ人は、上がった写真ごとに付ける（送れなくても投稿は止めない。写真の詳細から付け直せる）
enum PhotoCompanions {
    static let max = 5

    /// おたがいにフォローしている人（フォロワーの並びの順＝新しい順）。退会した人、ブロックした人、自分は除く
    static func candidates(followers: [FollowUser], following: Set<String>, me: String?, blocked: Set<String>) -> [FollowUser] {
        followers.filter { user in
            user.id != me && user.deleted != true && following.contains(user.id) && !blocked.contains(user.id)
        }
    }

    /// 選び直し。5人を超えては選べない（選べなかったら同じものを返す）
    static func toggled(_ selected: [FollowUser], _ user: FollowUser) -> [FollowUser] {
        if selected.contains(where: { $0.id == user.id }) { return selected.filter { $0.id != user.id } }
        guard selected.count < max else { return selected }
        return selected + [user]
    }

    /// 投稿の欄に出す字（選んだ人の名前）。まだ誰も選んでいなければ nil（見本の字 `addHint` を出す）
    static func fieldText(_ selected: [FollowUser]) -> String? {
        selected.isEmpty ? nil : selected.map(\.displayName).joined(separator: L("、", ", "))
    }

    static var title: String { L("一緒に行った人", "Went with") }
    static var addHint: String { L("付ける（任意）", "Add (optional)") }
    static var pickNote: String { L("おたがいにフォローしている人から選べます", "Choose from people you follow who follow you back") }
    static var acceptNote: String { L("相手が認めると、写真に名前が出ます", "Their name shows on the photo once they accept") }
    static var pending: String { L("確認待ち", "Pending") }
    static var decide: String { L("決める", "Done") }
    static var none: String { L("おたがいにフォローしている人がいません", "No one you follow follows you back yet") }
    static var limitText: String { L("一度に付けられるのは\(max)人までです", "You can add up to \(max) people") }
    static var accept: String { L("認める", "Accept") }
    static var decline: String { L("断る", "Decline") }
    static var leave: String { L("名前を外す", "Remove my name") }
    static var edit: String { L("付け直す", "Edit") }
    static var requestsTitle: String { L("一緒に行った人の確認", "Photos you were added to") }
    static var requestsFailed: String {
        L("一緒に行った人の確認を読み込めませんでした", "Couldn't load the photos you were added to")
    }
    static var requestGone: String { L("この確認は、もうありません", "This request is no longer available") }
    static var failed: String { L("うまくいきませんでした。もう一度お試しください", "That didn't work. Please try again.") }

    /// 付けた人の見る「確認待ち」の一文（持ち主だけ）
    static func pendingNote(_ name: String) -> String {
        L("相手が認めるまで、名前はあなたとその人にだけ見えます", "Only you and \(name) can see this until \(name) accepts")
    }

    /// 付けられた本人の見る一文（確認待ちの間）
    static func askNote(owner: String) -> String {
        L("\(owner)さんがあなたを一緒に行った人に付けました。認めると写真に名前が出ます",
          "\(owner) added you as someone they went with. Accept to show your name on the photo")
    }

    /// 付けられなかった人数の一文（門を通らなかった人）
    static func notAddedNote(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return L("\(count)人は付けられませんでした", count == 1 ? "1 person couldn't be added" : "\(count) people couldn't be added")
    }
}
