import Foundation

/// プロフィール。`GET /user/profile`（自分）と `GET /profile/{userId}`（他人）
/// が同じ形を返す。
///
/// **すべて optional にしてある。** Web 側は `as UserProfile` の素通しで
/// 型の合わない値を画面まで通し、`bio` にオブジェクトが入っていた回は
/// ページ全体がエラーカードで覆われた（`lib/utils/profileShape.ts`）。
/// Swift の Decodable は型が違えば弾くので同じ壊れ方はしないが、
/// **1項目の型違いで全体の復号が失敗する**のは同じくらい困る。
/// 落としても構わない項目は optional にして、欠けても読めるようにする。
struct UserProfile: Decodable, Equatable, Identifiable {
    let userId: String
    let username: String?
    let displayName: String?
    let bio: String?
    let website: String?
    let instagram: String?
    let statusText: String?
    /// 居住地（モック2-1 の「📍Tokyo, Japan」）。**自由入力の1行**。
    ///
    /// **写真の撮影地とは別物。** あちらは `/location/*` と地図に効くが、
    /// こちらは自己紹介の一部で、集約にも地図にも使わない
    /// （使うと、住んでいる場所が地図にピンとして出る）。
    let homeLocation: String?
    /// 認証済みの印（名前の横のバッジ）。
    ///
    /// **立てられるのは運営だけ**（`api-user` の更新の経路は受け取らない）。
    /// 誰も立てていなければ誰にも出ない——それは正しい状態であって
    /// 「機能が無い」のではない。
    let verified: Bool?
    let themeColor: String?
    let pinnedPhotoIds: [String]?
    /// プロフィールのBGM（モック2-4）。**最大5曲**でサーバーが持っている
    /// （`api-user/src/userProfile.ts` の `songs`・`PROFILE_SONGS_MAX`）。
    ///
    /// 以前ここに「プロフィールに曲の項目が無い」と書いて ⛔ にしていたのは
    /// **誤り**——`toPublicProfile` は前から返していた。アプリが復号して
    /// いなかっただけ。
    let songs: [Photo.Song]?

    // MARK: バッジと Pro（第1段階・2026-10-09）
    //
    // **どれも包みで持ち、壊れていても投げない**（`Badge.swift`）。古いサーバーは
    // 返さない——そのときは「バッジ無し・Pro でない」で出る。画面は下の計算プロパティを読む

    /// 持っているバッジ（`{key: {tier, at}}`）
    private let badges: BadgeSet?
    /// 名前の横に出すと本人が選んだバッジの鍵
    private let displayBadge: LenientText?
    /// Pro 会員か（**まだ誰も Pro ではない**が、立てば印が出る）
    private let pro: LenientFlag?
    /// Pro マークの形（`iris` / `plate`）。**`none` は本人が印を外している**（2026-10-10）
    private let proMarkStyle: LenientText?
    /// すれちがいの特別な乗車券の券面を相手に見せてよいか（**2026-10-17**・サーバーの公開プロフィールの `passFace`）。
    /// Pro マークを外した Pro の人は公開プロフィールで `pro` が落ちるので、印とは別の項目で持つ。
    /// 古いサーバーは返さない → nil（`showsPassFace` は `isPro` で決める）
    private let passFace: LenientFlag?
    /// 本人が認証済みの印を外しているか（2026-10-10）。**本人の応答だけに載る**。
    /// 公開プロフィールでは、外した人は `verified` ごと返ってこない（サーバーの `toPublicProfile`）
    private let verifiedMarkOff: LenientFlag?
    /// 初期メンバーの印を名前の横に出すか（2026-10-28・**サーバーが決めた結果**）。公開・本人の
    /// どちらの応答にも載る（公開は出すときだけ `true`）。古いサーバーは返さない → 出さない
    private let earlyMark: LenientFlag?
    /// 初期メンバーの印の**本人の設定**（`true` 付ける・`false` 外す・`null` 既定）。本人の応答だけに載る。
    /// 既定は「名前の横にほかの印が何も出ていなければ付く」（サーバーの `showsEarlyMark`）
    private let earlyMarkOn: LenientFlag?

    /// 持っているバッジ。返さないサーバーでは空
    var earnedBadges: BadgeSet {
        #if DEBUG
        // UI テストの見本の持ち物（`PreviewSession.badges`・入っている本人だけ）
        if userId == PreviewSession.userId, let preview = PreviewSession.badges { return preview }
        #endif
        return badges ?? BadgeSet()
    }

    /// 名前の横に出すバッジ。**選んだ鍵を持っているときだけ**——持っていない鍵
    /// （取り消された・古い値）を指していたら何も出さない
    var shownBadge: EarnedBadge? {
        guard let key = chosenBadgeKey else { return nil }
        return earnedBadges[key]
    }

    /// 選んでいる鍵（持っているかは問わない。名前の横の画面の初期値に使う）
    var chosenBadgeKey: String? {
        #if DEBUG
        // UI テストの見本の選択（`PreviewSession.displayBadge`・入っている本人だけ）
        if userId == PreviewSession.userId, let preview = PreviewSession.displayBadge { return preview }
        #endif
        return displayBadge?.value
    }

    /// `passFace` の値（無ければ nil）
    var passFaceFlag: Bool? { passFace?.value }

    /// 特別な券面を見せてよいか: **`passFace` があればそれ、無ければ（古いサーバー）`isPro`**（`PassCardContent.faceStyle`）
    var showsPassFace: Bool { passFaceFlag ?? isPro }

    var isPro: Bool {
        #if DEBUG
        // UI テストの見本の Pro（`PreviewSession.isPro`・入っている本人だけ）
        if userId == PreviewSession.userId, PreviewSession.isPro { return true }
        #endif
        return pro?.value ?? false
    }

    /// サポーターの印（番号・申し込んだ日・続けた月の数・第2段階）。公開。
    /// **やめても残る**——Pro かどうかは `isPro` で見る
    private let supporter: LenientSupporter?

    /// サポーター証の中身。申し込んだことのない人・古いサーバーでは nil
    var supporterInfo: SupporterInfo? {
        #if DEBUG
        // UI テストの見本のサポーターの印（`PreviewSession.supporter`・入っている本人だけ）
        if userId == PreviewSession.userId, let preview = PreviewSession.supporter { return preview }
        #endif
        return supporter?.value
    }

    /// 光と天気の知らせ（Pro・2026-10-09）を受け取るか。**本人の応答だけに載る**（公開プロフィールには無い）。
    /// サーバーは行に無ければ「受け取る」を返す（`userProfile.ts` の `withBadgeFields`）
    private let lightAlert: LenientFlag?

    /// 前の晩の知らせを受け取るか。**無い（古いサーバー）ときは受け取る**（サーバーの既定と同じ）
    var wantsLightAlert: Bool { lightAlert?.value ?? true }

    /// 検索エンジンにプロフィールを表示しない（2026-11-11 owner 承認・#526）。**本人の応答だけに載る**
    /// （公開プロフィールには無い）。サーバーは行に無ければ偽（＝表示する）を返す
    private let searchHidden: LenientFlag?

    /// 検索エンジンにプロフィールを表示しないか。**無い（古いサーバー）ときは表示する**（サーバーの既定と同じ）
    var hidesFromSearch: Bool { searchHidden?.value ?? false }

    /// Pro マークの形。知らない値・無い値は既定の絞り羽根（外しているときも、付け直したときの形として絞り羽根）
    var markStyle: ProMarkStyle {
        proMarkStyle?.value.flatMap(ProMarkStyle.init(rawValue:)) ?? .iris
    }

    // MARK: 名前の横の印の付け外し（2026-10-10 owner「メダルと同様に取り外しできるように」）
    //
    // 外しても資格（`isPro`・`verified`）はそのまま。名前の横に出すかだけを本人が決める。
    // 他の人の公開プロフィールは、外した人の資格の項目をサーバーが落として返すので、
    // ここで見るのは自分のプロフィール（マイページ・名前の横の画面）のとき

    /// 本人が Pro マークを外しているか（`proMarkStyle: "none"`）
    var proMarkRemoved: Bool { proMarkStyle?.value == ProMarkStyle.removedValue }

    /// 選んでいる Pro マークの形。**nil は外している**（Pro かどうかは問わない）
    var chosenProMark: ProMarkStyle? { proMarkRemoved ? nil : markStyle }

    /// 名前の横に出す Pro マーク。Pro で、外していないときだけ
    var shownProMark: ProMarkStyle? { isPro ? chosenProMark : nil }

    /// 本人が認証済みの印を外しているか
    var verifiedMarkRemoved: Bool { verifiedMarkOff?.value ?? false }

    /// 名前の横に認証済みの印を出すか。資格があり、外していないときだけ
    var showsVerifiedMark: Bool { verified == true && !verifiedMarkRemoved }

    // MARK: 初期メンバーの印（2026-10-28 owner「デフォルトでは付与・外すのはユーザーの任意」）

    /// 名前の横に初期メンバーの印を出すか。**サーバーの答えをそのまま使う**（規則を画面で持つのは
    /// 名前の横の画面の下見だけ・`NameSideChoice.earlyShown`）
    var showsEarlyMark: Bool { earlyMark?.value ?? false }

    /// 本人が決めた値（`nil` は決めていない＝既定）
    var earlyMarkChoice: Bool? { earlyMarkOn?.value }

    /// 初期メンバーの印の資格（初期ユーザーのバッジを持っている）
    var hasEarlyMemberQualification: Bool { earnedBadges[FoundingGiftGate.badgeKey] != nil }

    /// マイページに出す曲（2026-12-14 owner「マイページの曲5個くらい設定できるようにして欲しい」）。
    /// 鳴らせる曲だけを、サーバーの並びのまま最大5曲（`ProfileSongs.max`）。先頭が最初に出る
    var bgmSongs: [Photo.Song] {
        var list = (songs ?? []).filter { !$0.title.isEmpty && $0.previewURL != nil }
        #if DEBUG
        if userId == PreviewSession.userId, !list.isEmpty {
            // UI テストの見本の曲名と歌手名（`PreviewSession.songTitle`・入っている本人の先頭の曲だけ）
            if let preview = PreviewSession.songTitle {
                let song = list[0]
                list[0] = Photo.Song(title: preview.title, artist: preview.artist ?? song.artist, artwork: song.artwork,
                                     previewUrl: song.previewUrl, trackUrl: song.trackUrl, startSec: song.startSec)
            }
            // UI テストの曲の数（`PreviewSession.songCount`）。足りない分は先頭の曲を名前を変えて写す
            if let count = PreviewSession.songCount {
                let first = list[0]
                while list.count < count {
                    list.append(Photo.Song(title: "\(first.title) \(list.count + 1)", artist: first.artist,
                                           artwork: first.artwork, previewUrl: first.previewUrl,
                                           trackUrl: first.trackUrl, startSec: first.startSec))
                }
                list = Array(list.prefix(count))
            }
        }
        #endif
        return Array(list.prefix(ProfileSongs.max))
    }

    /// 最初に出す1曲（`bgmSongs` の先頭）
    var bgm: Photo.Song? { bgmSongs.first }

    var id: String { userId }

    /// 画面に出す名前。username も無ければ ID の頭で代用する。
    var name: String {
        #if DEBUG
        // UI テストの見本の名前（`PreviewSession.displayName`・入っている本人だけ）
        if userId == PreviewSession.userId, let preview = PreviewSession.displayName { return preview }
        #endif
        if let displayName, !displayName.isEmpty { return displayName }
        if let username, !username.isEmpty { return username }
        return Labels.Common.unnamedUser
    }

    /// アイコン。`profiles/<uid>` は**固定キーで中身が差し替わる**ので、
    /// サーバーもアップロードも `no-store` を付けている
    /// （`public/sw.js` がこれを控えないのと同じ理由）。
    /// URLSession のキャッシュに残らないよう、変更を知りたい場面では
    /// `cacheBust` を渡す。
    func avatarURL(cacheBust: String? = nil) -> URL? {
        Self.profileAssetURL(userId: userId, suffix: nil, cacheBust: cacheBust)
    }

    /// カバー画像。`profiles/<uid>/cover`。
    func coverURL(cacheBust: String? = nil) -> URL? {
        Self.profileAssetURL(userId: userId, suffix: "cover", cacheBust: cacheBust)
    }

    /// **サイトのドメインで組み立てる。** CloudFront の既定ドメインを直接
    /// 指すと別オリジンになり、Web 側が 2026-09-13 に揃えた
    /// （`lib/utils/seo.ts` の `publicImageUrl`）状態から逆戻りする。
    static func profileAssetURL(userId: String, suffix: String?, cacheBust: String?) -> URL? {
        guard let encoded = userId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
            return nil
        }
        var path = "profiles/\(encoded)"
        if let suffix { path += "/\(suffix)" }
        var components = URLComponents(
            url: AppConfig.siteBaseURL.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        )
        if let cacheBust {
            components?.queryItems = [URLQueryItem(name: "v", value: cacheBust)]
        }
        return components?.url
    }
}

/// アイコン・カバーの `?v=`（`UserProfile.profileAssetURL` の `cacheBust`）を**いつ替えるか**。
///
/// **読み直すたびに替えない（2026-10-02）。** マイページと人のページは、読み込みのたび
/// （タブに戻る・画面に戻る）に今の時刻を `?v=` にしていた。URL が毎回変わるので、
/// 出ていた絵まで捨てて取り直し、見出しが一瞬空になっていた。
///
/// 替えるのは:
/// - **アプリを開き直したとき**（`launch`）——Web や別の端末で変えた分は、ここで拾う
/// - **この端末で本人がアイコン・カバーを変えたとき**（`bump`）——その人のぶんだけ
///
/// サーバーはアイコンの版を返さない（`profiles/<uid>` は固定キーで、上げても
/// プロフィールの行は書き換わらない）ので、他の人の変更はアプリを開き直すまで待つ
struct ProfileImageVersions: Equatable {
    /// この起動の印
    let launch: String
    /// この端末で変えた人ごとの印
    private(set) var bumped: [String: String] = [:]

    init(launch: String) { self.launch = launch }

    /// その人のアイコン・カバーに付ける `?v=`
    func token(for userId: String) -> String { bumped[userId] ?? launch }

    /// 本人がアイコンかカバーを変えた。**その人の印だけ**替える
    mutating func bump(_ userId: String, token: String = UUID().uuidString) {
        bumped[userId] = token
    }

    /// アプリ全体で1つ（画面をまたいで同じ印を使う）
    @MainActor static var shared = ProfileImageVersions(launch: String(Int(Date().timeIntervalSince1970)))
}
