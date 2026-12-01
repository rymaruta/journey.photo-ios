import SwiftUI

/// 顔写真の無い人の顔に置く**名前の頭文字**（画面を持たない計算）。
///
/// 2026-12-01 判断（owner「推奨でお願い」・案の頁「顔写真が無い人の顔」の案A）: 今までは顔写真の無い人がみんな同じ人の影で、
/// コメントやメッセージの並びで人を見分けられなかった。表示名の最初の1字を、見出しと同じ明朝で白く置く。
///
/// 決め方（**Web の `lib/utils/faceInitial.ts` と同じ答え**。同じ入力の表を両方の試験に置いている）:
/// - 表示名の最初の1字（書記素で1字。絵文字や記号で始まる名前は、その1字をそのまま）
/// - 表示名が無ければ、@ユーザー名の最初の1字
/// - どちらも、ラテン文字などは大文字にする（大文字にすると2字になる字は、そのまま）
/// - 前の空白と見えない字（ゼロ幅の空白など）と、頭の「@」「＠」は飛ばす（表示名に @ を付ける人がいる）
/// - 濁点が分かれた字（か＋U+3099）は1字にまとめて返す（NFC。分かれたままだと端末の字で崩れて出る）
/// - サーバーが名前の代わりに入れる言葉（`placeholderNames`）は名前として扱わない
/// - どちらも無ければ nil（今の人の影のまま）。**退会した人は呼ぶ側が名前を渡さない**
enum FaceInitial {

    /// 名前の代わりに入る言葉。サーバーがコメント・お知らせ・メッセージの名前の欄に入れるもの（`api-user/src/notify.ts` の
    /// `DEFAULT_NAME`・`DELETED_USER_NAME`）と、アプリと Web が名前の無い人に出す言い換え（`Labels.Common`・`DMText.name`・
    /// `GroupText.unknownName`）。頭文字にすると、名前の無い人がみんな「名」や「ユ」になる
    nonisolated static let placeholderNames: Set<String> = [
        "名前未設定さん", "退会したユーザー", "ユーザー", "メンバー", "User", "Deleted user", "A member",
    ]

    /// 顔の丸の直径に対する字の大きさの比（案の頁: 72pt で約 30・32pt で約 14）。Web も同じ比（`42cqw`）
    nonisolated static let sizeRatio: Double = 0.42

    nonisolated static func of(displayName: String?, username: String?) -> String? {
        if let name = displayName, !placeholderNames.contains(name.trimmingCharacters(in: .whitespacesAndNewlines)),
           let first = firstCharacter(name) {
            return upper(first)
        }
        if let handle = username, let first = firstCharacter(handle) {
            return upper(first)
        }
        return nil
    }

    /// 頭に付いていても飛ばす字（半角と全角の @）
    nonisolated private static let atSigns: Set<Character> = ["@", "＠"]

    /// 前の空白・見えない字・頭の @ を飛ばした、最初の1字（書記素）
    nonisolated private static func firstCharacter(_ text: String) -> Character? {
        Substring(text).drop(while: { isInvisible($0) || atSigns.contains($0) }).first
    }

    nonisolated private static func isInvisible(_ c: Character) -> Bool {
        c.unicodeScalars.allSatisfy { s in
            s.properties.isWhitespace || s.properties.generalCategory == .format || s.properties.generalCategory == .control
        }
    }

    /// 大文字にする。**1字のままのときだけ**（「ß」は「SS」の2字になるので、そのまま）
    /// 返す字は NFC にまとめる（濁点が分かれた「か＋U+3099」は「が」）
    nonisolated private static func upper(_ c: Character) -> String {
        let one = String(c).precomposedStringWithCanonicalMapping
        let up = one.uppercased()
        return up.count == 1 ? up : one
    }
}

/// 頭文字を顔の丸の中に置く（`FaceImage` が写真を出せないときに使う）。
///
/// - 字は見出しの明朝（`JPFont.displayName`）で白。**真鍮は使わない**（真鍮は未読の点・ストーリーの輪の合図と紛れる）。
///   板の「明朝は 18pt 未満に使わない」より、owner が選んだ案（32pt の顔で約 14pt）を取った（2026-12-01）
/// - 大きさは**顔の大きさから決め、文字サイズの設定に追従させない**——顔の丸は決まった大きさなので、
///   大きな文字の設定で字だけ育つと丸からはみ出す。幅の広い字（W・絵文字）は縮めて丸に収める
/// - 明朝に無い字（第1水準の外・絵文字）は端末の字で出る（`JPFont` の注記と同じ）
/// - **地の丸はこの部品が敷く**（`WebTheme.card` の丸と、内側に白 12% の 1px の縁・案の模型と同じ）。
///   2026-12-01 確かめ役の指摘: 地を呼ぶ側に任せていたので、地を塗らない画面（ストーリーの見出し・親しい友達・
///   ユーザー検索ほか）では白い字だけが浮き、写真の上では明るい写真で読めなかった。呼ぶ側ごとに差を作らない
/// - 読み上げから外す（今の人の影と同じ飾り。名前は隣の行が読む）
struct FaceInitialMark: View {
    let initial: String

    /// 地の丸の内側の縁（白の濃さと太さ）。地の色は `WebTheme.card`（surface-1 の #0E0E0F）
    nonisolated static let rimOpacity: Double = 0.12
    nonisolated static let rimWidth: CGFloat = 1

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            ZStack {
                Circle().fill(WebTheme.card)
                Circle().strokeBorder(Color.white.opacity(Self.rimOpacity), lineWidth: Self.rimWidth)
                Text(initial)
                    .font(.custom(JPFont.displayName, fixedSize: max(1, side * FaceInitial.sizeRatio)))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .frame(width: side, height: side)
            .frame(width: g.size.width, height: g.size.height)
        }
        .accessibilityHidden(true)
    }
}

extension FaceImage {
    /// 一覧の1人（フォロー・ブロック・親しい友達・送り先）の顔。**退会した人は顔も名前も渡さない**（人の影）
    init(user: FollowUser) {
        let gone = user.deleted == true
        self.init(url: gone ? nil : UserProfile.profileAssetURL(userId: user.id, suffix: nil, cacheBust: nil),
                  name: gone ? nil : user.name, username: gone ? nil : user.username)
    }

    /// プロフィールを持っている人の顔（表示名と @ユーザー名から頭文字）
    init(profile: UserProfile?, url: URL?) {
        self.init(url: url, name: profile?.displayName, username: profile?.username)
    }
}
