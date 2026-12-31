import SwiftUI

/// 顔写真の無い人の顔に置く**名前の頭文字**（画面を持たない計算）。
///
/// **Web の `lib/utils/faceInitial.ts` と同じ答え**（同じ入力の表を両方の試験に置いている）:
/// - 表示名の最初の1字（書記素で1字）。無ければ @ユーザー名の最初の1字
/// - ラテン文字などは大文字にする（大文字にすると2字になる字は、そのまま）
/// - 前の空白と見えない字と、頭の「@」「＠」は飛ばす
/// - 濁点が分かれた字は1字にまとめて返す（NFC）
/// - サーバーが名前の代わりに入れる言葉（`placeholderNames`）は名前として扱わない
/// - どちらも無ければ nil（人の影のまま）。**退会した人は呼ぶ側が名前を渡さない**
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
/// - 見出しの明朝（`JPFont.displayName`）で白。**真鍮は使わない**（未読の点・ストーリーの輪の合図と紛れる）
/// - 大きさは**顔の大きさから決め、文字サイズの設定に追従させない**（丸からはみ出す）。幅の広い字は縮めて収める
/// - **地の丸はこの部品が敷く**（呼ぶ側に任せると、地を塗らない画面で白い字だけが浮く）
/// - 読み上げから外す（名前は隣の行が読む）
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
