import Foundation

/// プロフィールの見出しの下に並べる文字（板 05c・05d）。
enum ProfileLine {

    /// 「@ユーザー名 · 居住地」の1行（板: 12px・白60%）。片方だけならその片方、
    /// どちらも無ければ出さない。
    ///
    /// **居住地の頭のピンは線の印**（板: 11px の線のピン）で、画面側で描く。
    /// 以前は絵文字の「📍」を文字に混ぜていて、板と違う赤いピンが出ていた
    struct HandleAndHome: Equatable {
        let handle: String?
        let home: String?

        /// 読み上げ。印は読まれないので「居住地」と言葉で添える
        var spoken: String {
            [handle, home.map { L("居住地 \($0)", "Lives in \($0)") }]
                .compactMap { $0 }
                .joined(separator: L("、", ", "))
        }
    }

    static func handleAndHome(username: String?, home: String?) -> HandleAndHome? {
        let handle = username.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : "@\($0)" }
        let place = home.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }
        guard handle != nil || place != nil else { return nil }
        return HandleAndHome(handle: handle, home: place)
    }

    /// 人のページの数の並び（板 31: 「000 フォロワー　000 フォロー中　000 写真」）。
    /// **数が先・名前が後**の1行で、マイページ（板 05c: 数の下に名前の3列）とは別の形。
    /// 押して一覧を開けるかは画面が決める（`FollowCounts.isTappable`）
    struct Count: Equatable, Identifiable {
        enum Kind: Equatable { case followers, following, photos }
        let kind: Kind
        /// nil は読み込み中（場所だけ取り、数は出さない）
        let value: String?
        let label: String
        var id: Kind { kind }
    }

    /// 写真の数の状態。**読み終えるまで数を言わない**——写真は読み込みの最後に
    /// 取り、取れなくても画面は出すので、配列の長さをそのまま出すと
    /// 読み込み中・失敗のあいだ「0 写真」と嘘をつく
    enum PhotoCount: Equatable {
        /// 読み込み中。**数を出さない**（場所だけ取る）
        case pending
        /// 取れなかった。「—」を出す（0 とは言わない）
        case failed
        case loaded(Int)

        /// 画面に並べている枚数で言い直す。**数えるのは絞ったあと**
        /// ——ブロック・通報した写真を格子から落としても、札が落とす前の
        /// 枚数のままだった。読み込み中・失敗はそのまま
        func shown(_ count: Int) -> PhotoCount {
            if case .loaded = self { return .loaded(count) }
            return self
        }

        /// 読めたときの数。失敗・読み込み中は nil（ラベルの単複用）
        var loadedValue: Int? {
            if case .loaded(let n) = self { return n }
            return nil
        }
    }

    /// マイページの3列（板 05c）の数の字。**人のページの `PhotoCount` と同じ決まり**——
    /// 読み込み中は出さない（nil）・取れなければ「—」。0 と言うのは数を読めたときだけ
    /// （以前は読み込み中・失敗のあいだ「0」と出ていた）
    static func statValue(_ count: PhotoCount) -> String? {
        switch count {
        case .pending: return nil
        case .failed: return failedMark
        case .loaded(let n): return "\(n)"
        }
    }

    /// 数を読めなかったときの印
    static let failedMark = "—"
    /// 読み上げの単位（日本語だけ付ける。英語は名前が数の後ろに来るので要らない）
    static var personUnit: String { L("人", "") }
    static var postUnit: String { L("件", "") }

    /// 数の札（`ProfileStat`）の読み上げ。2026-12-21 判断: 読み込み中は数の字を隠すだけで「フォロワー」としか
    /// 読まれず、読めなかったときは「—」が読まれずに何も分からなかった。状態を言葉で言う
    /// - Parameter value: `statValue` の値（nil は読み込み中、`failedMark` は読めなかった）
    static func statSpoken(value: String?, label: String, unit: String) -> String {
        guard let value else { return L("\(label)、読み込み中", "\(label), loading") }
        if value == failedMark { return L("\(label)、読み込めませんでした", "\(label), couldn\u{2019}t load") }
        return L("\(label) \(value)\(unit)", "\(value) \(label)")
    }

    /// 人のページの数の並び。**フォロワー・フォロー中も写真と同じ決まり**——
    /// 読み込み中は数を出さずに場所だけ取り（顔の右の3列なので、後から増えると並びが動く）、
    /// 取れなければ「—」。0 と言うのは読めたときだけ。
    /// `photos` が nil（ブロックして一覧を伏せているとき）は「投稿」の列ごと外す
    /// （以前は読み込み中・失敗のあいだ「0」と出ていた。マイページの `statValue` と同じ）。
    ///
    /// **並びと名前はマイページと同じ「投稿・フォロワー・フォロー中」**（2026-10-21 判断・run 609 の 14 と 21）。
    /// 前は人のページだけ「フォロワー・フォロー中・写真」で、同じ部品なのに順も名前も違って見えた
    ///
    /// `photosHaveMore`: 日常の続きをまだ読んでいない。読めた数に「+」を付ける（少ない数を、全部の数のように出さない）
    static func counts(followers: PhotoCount, following: PhotoCount, photos: PhotoCount?, photosHaveMore: Bool = false) -> [Count] {
        var items: [Count] = []
        if let photos {
            let more = photosHaveMore && photos.loadedValue != nil ? "+" : ""
            items.append(Count(kind: .photos, value: statValue(photos).map { $0 + more },
                               label: L("投稿", photos.loadedValue == 1 ? "Post" : "Posts")))
        }
        items.append(Count(kind: .followers, value: statValue(followers),
                           label: L("フォロワー", followers.loadedValue == 1 ? "Follower" : "Followers")))
        items.append(Count(kind: .following, value: statValue(following), label: L("フォロー中", "Following")))
        return items
    }

    /// 人のページでフォロー・一覧の丸・ハイライト・ブロックを出すか。
    /// **ログインしていて、自分でなく、ブロック中でない**とき。ブロック中の相手に
    /// 「フォローする」を出すと、押してもサーバーに断られる
    static func canAct(viewerId: String?, userId: String, blocked: Set<String>) -> Bool {
        guard let viewerId else { return false }
        return viewerId != userId && !blocked.contains(userId)
    }

    /// ログインしたあとにフォローを済ませた知らせ（2026-11-16 A4）。名前が分からなければ名前を言わない
    static func followedNotice(name: String?) -> String {
        guard let name, !name.isEmpty else { return L("フォローしました", "Followed") }
        return L("\(name)さんをフォローしました", "Followed \(name)")
    }

    /// ログインしていない人に「フォローする」を出すか（2026-11-16 判断・使い勝手の見直し A4）。
    /// 押すと登録の側でログインの画面を開き、ログインできたらそのままフォローする（`SignInFollowUp`）。
    /// **起動直後のログインの確認中は出さない**（ログイン済みの人に一瞬出て、押すとログインの画面が開く）
    static func showsSignedOutFollow(viewerId: String?, resolving: Bool, userId: String, blocked: Set<String>) -> Bool {
        viewerId == nil && !resolving && !userId.isEmpty && !blocked.contains(userId)
    }

    /// 「フォローする」の場所を、プロフィールを読み終える前から取っておくか（骨組み）。
    /// 自分とブロック中の人にはボタンが出ないと先に分かっているので取らない（読み終えて下が詰まらない）
    static func reservesFollow(viewerId: String?, userId: String, blocked: Set<String>) -> Bool {
        viewerId != userId && !blocked.contains(userId)
    }

    /// ハイライトの列を作り直す鍵。**見られるかはフォローの状態で変わる**
    /// （本人とフォロワーだけ）ので、フォローを変えたら読み直す。
    /// `HighlightsRow` は `userId` が変わったときしか読み直さない
    static func highlightsKey(userId: String, isFollowing: Bool) -> String {
        "\(userId)|\(isFollowing ? "following" : "not-following")"
    }

    /// ひとことと自己紹介（板は「ひとことプロフィール」の1段落）。**空は出さない・
    /// 同じ文は二度出さない**（Web で両方に同じ文を入れている人がいる）
    static func about(status: String?, bio: String?) -> [String] {
        var lines: [String] = []
        for text in [status, bio] {
            guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty, !lines.contains(trimmed) else { continue }
            lines.append(trimmed)
        }
        return lines
    }

    /// 格子の1枚の状態の読み上げ（ピン・下書き・複数枚）。**印は絵では見えるが
    /// 読まれないので、値として読む**
    static func gridState(pinned: Bool, draft: Bool, multiple: Bool) -> String {
        [pinned ? L("ピン留め中", "Pinned") : nil,
         // 非公開の写真（2026-10-29・#400:「下書き」は端末の書きかけだけを呼ぶ）
         draft ? L("非公開", "Private") : nil,
         multiple ? L("複数枚の投稿", "Multiple photos") : nil]
            .compactMap { $0 }
            .joined(separator: L("、", ", "))
    }
}
