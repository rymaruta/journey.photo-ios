import Foundation

/// プロフィールの編集画面が持つ欄の姿（`ProfileEditView`）。
///
/// 🔴 **保存では「読み込んだ時点から変えた欄」だけを送る**（`patch(from:to:)`）。
///
/// 以前は開いた時点の値を**全部の欄**送っていた。サーバーは「キーがある＝指定した」
/// で読む部分更新（`api-user/src/userProfile.ts` の `apply`）なので、全部送れば
/// 全置換と同じになる——iOS で編集画面を開いたまま Web で表示名や BGM を直し、
/// そのあと iOS で自己紹介だけ直して保存すると、**Web の変更が開いた時点の値に
/// 巻き戻った**。サーバーの rev は「同じ項目を送ってきた側が勝つ」ので守れない。
/// Web の `/user/profile` も同じ理由で変えた項目だけを送っている
/// （`app/user/profile/page.tsx` の `changedFields`・`page.partialSave.test.tsx`）。
///
/// **`@MainActor` の型に置かない**（`InviteLink` と同じ理由。テストから呼べなくなる）。
struct ProfileDraft: Equatable {
    var username = ""
    var displayName = ""
    var bio = ""
    var website = ""
    var instagram = ""
    var statusText = ""
    var homeLocation = ""
    var themeColor = ""
    /// 持っている曲を**丸ごと**（Web は5曲まで持てる。`ProfilePatch.songs` の注記）
    var songs: [Photo.Song] = []

    init(username: String = "", displayName: String = "", bio: String = "",
         website: String = "", instagram: String = "", statusText: String = "",
         homeLocation: String = "", themeColor: String = "", songs: [Photo.Song] = []) {
        self.username = username
        self.displayName = displayName
        self.bio = bio
        self.website = website
        self.instagram = instagram
        self.statusText = statusText
        self.homeLocation = homeLocation
        self.themeColor = themeColor
        self.songs = songs
    }

    /// 読み込んだプロフィールを欄に入れる姿（無い項目は空文字・空の一覧）
    init(profile: UserProfile) {
        self.init(username: profile.username ?? "",
                  displayName: profile.displayName ?? "",
                  bio: profile.bio ?? "",
                  website: profile.website ?? "",
                  instagram: profile.instagram ?? "",
                  statusText: profile.statusText ?? "",
                  homeLocation: profile.homeLocation ?? "",
                  themeColor: profile.themeColor ?? "",
                  songs: profile.songs ?? [])
    }

    /// 保存で送るもの。**何も変えていなければ `nil`**（送らない）。
    ///
    /// - 文字の欄は**両側を trim して比べる**。サーバーは保存時に trim するので、
    ///   末尾に空白を打っただけの欄は「変えた」ことにしない（Web の `hasUnsavedWork` と同じ）。
    ///   送るときは打ったまま送る（trim はサーバーがする）
    /// - 🔴 **ユーザー名は変えたときだけ送る。** サーバーは `username` のキーが
    ///   あるときだけ形式・予約語を検証する（`userProfile.ts` の `hasUsernameKey`）。
    ///   いまの規則より前に取った名前の人は、毎回送ると**自己紹介を直すだけの
    ///   保存まで 400 で全部断られる**。比べるのはサーバーと同じ正規化
    ///   （trim・小文字・先頭の @ を外す）で、送るのもその形（Web と同じ）
    /// - 曲は一覧ごと比べる。触っていなければ送らない——送ると、別の端末で
    ///   足した曲を開いた時点の一覧で消す
    /// - 空にした欄は空文字で送る（＝消す。`nil` は「触らない」）
    static func patch(from original: ProfileDraft, to edited: ProfileDraft) -> ProfilePatch? {
        var patch = ProfilePatch()
        var changed = false

        let username = normalizedUsername(edited.username)
        if username != normalizedUsername(original.username) {
            patch.username = username
            changed = true
        }
        func text(_ key: KeyPath<ProfileDraft, String>) -> String? {
            let value = edited[keyPath: key]
            guard trimmed(value) != trimmed(original[keyPath: key]) else { return nil }
            changed = true
            return value
        }
        patch.displayName = text(\.displayName)
        patch.bio = text(\.bio)
        patch.website = text(\.website)
        patch.instagram = text(\.instagram)
        patch.statusText = text(\.statusText)
        patch.homeLocation = text(\.homeLocation)
        patch.themeColor = text(\.themeColor)
        if edited.songs != original.songs {
            patch.songs = edited.songs
            changed = true
        }
        return changed ? patch : nil
    }

    /// 戻ろうとしたときの扱い（`UnsavedLeave`）。🔴 **直した欄を黙って捨てさせない**
    /// （バグ探し 2026-10-03）——プロフィールの編集は積み重ねた画面で、保存は右上だけなので、
    /// 自己紹介などを直したあと戻ると確かめもなく消えていた。
    ///
    /// 「変えたか」は保存で送る差分（`patch`）と同じ判断（末尾の空白だけは変えたことにしない）。
    /// **読めていない間（`original` が nil）は変更なし**——保存もできないので、確かめずに戻す。
    /// 保存・画像の送信の最中は戻らせない（`.wait`・結果を見届けられないため）
    static func leave(original: ProfileDraft?, edited: ProfileDraft, isBusy: Bool) -> UnsavedLeave {
        let changed = original.map { patch(from: $0, to: edited) != nil } ?? false
        return UnsavedLeave.decide(hasChanges: changed, isSaving: isBusy)
    }

    /// サーバーの `normalizeUsername` と同じ形（trim・小文字・先頭の @ を外す）
    static func normalizedUsername(_ raw: String) -> String {
        let lowered = trimmed(raw).lowercased()
        return lowered.hasPrefix("@") ? String(lowered.dropFirst()) : lowered
    }

    private static func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// プロフィールの BGM（`songs`）の触り方。**最大5曲**（サーバーの `PROFILE_SONGS_MAX`・`userProfile.ts`）。
/// 2026-12-14 owner「マイページの曲5個くらい設定できるようにして欲しい」: アプリでも5曲まで足し、並べ替え、外せるようにした。
/// 以前は先頭の1曲だけを触り、2曲目以降は Web で並べたまま送り返していた
enum ProfileSongs {
    /// 持てる曲の数（サーバーの `PROFILE_SONGS_MAX` と同じ）
    static let max = 5

    /// 曲を足す: **後ろに足す。** 同じ曲（試聴の URL が同じ）がもう入っていれば足さない。5曲を超えない
    static func appending(_ songs: [Photo.Song], _ picked: Photo.Song) -> [Photo.Song] {
        guard !songs.contains(where: { $0.previewUrl == picked.previewUrl }) else { return songs }
        return Array((songs + [picked]).prefix(max))
    }

    /// ページに出す曲: 鳴らせる曲だけを、並びのまま最大5曲（マイページ・人のページ・編集の見本で同じ）
    static func playable(_ songs: [Photo.Song]) -> [Photo.Song] {
        Array(songs.filter { !$0.title.isEmpty && $0.previewURL != nil }.prefix(max))
    }

    /// 流し始めを選ぶ画面の枠の秒数（2026-12-16 owner「マイページの曲の好きな部分を設定できるようにしたい」）。
    /// マイページでは流し始めから試聴の終わりまで鳴るので、少なくともこの秒数は好きな部分が続くようにする
    /// （流し始めは 0〜20 秒。Web のマイページも同じ位置から流す・`MusicContext.tsx`）
    static let startWindow = 10

    /// 1曲の流し始めを入れ替える（範囲の外の位置は何もしない）
    static func replacing(_ songs: [Photo.Song], at index: Int, with song: Photo.Song) -> [Photo.Song] {
        guard songs.indices.contains(index) else { return songs }
        var list = songs
        list[index] = song
        return list
    }

    /// あと何曲足せるか（0 なら「追加」を出さない）
    static func remaining(_ songs: [Photo.Song]) -> Int {
        Swift.max(0, max - songs.count)
    }

    /// 1曲を別の位置へ（範囲の外は端に寄せる）
    static func moving(_ songs: [Photo.Song], from: Int, to: Int) -> [Photo.Song] {
        guard songs.indices.contains(from) else { return songs }
        var list = songs
        let song = list.remove(at: from)
        list.insert(song, at: Swift.min(Swift.max(0, to), list.count))
        return list
    }

    /// 行を長押しして動かしたとき（`ForEach.onMove` の形。`to` は動かす前の並びでの差し込み位置）
    static func moving(_ songs: [Photo.Song], fromOffsets offsets: IndexSet, toOffset to: Int) -> [Photo.Song] {
        let valid = offsets.filter { songs.indices.contains($0) }
        guard !valid.isEmpty else { return songs }
        let moved = valid.sorted().map { songs[$0] }
        var rest = removing(songs, atOffsets: IndexSet(valid))
        let insertAt = to - valid.filter { $0 < to }.count
        rest.insert(contentsOf: moved, at: Swift.min(Swift.max(0, insertAt), rest.count))
        return rest
    }

    /// 行を外す（`ForEach.onDelete` の形）
    static func removing(_ songs: [Photo.Song], atOffsets offsets: IndexSet) -> [Photo.Song] {
        songs.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
    }

    /// マイページで何曲目か（読み上げ用）。1曲だけなら nil
    static func position(index: Int, count: Int) -> String? {
        guard count > 1 else { return nil }
        return L("\(count)曲中\(index + 1)曲目", "Song \(index + 1) of \(count)")
    }
}
