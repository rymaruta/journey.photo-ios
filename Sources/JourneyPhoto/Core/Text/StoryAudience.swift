import Foundation

/// ストーリーを見せる相手（札 #1108・2026-11-09 owner 承認の札 #505 の A）。
///
/// **写真の `Audience` とは別の型にする。** ストーリーに「全体に公開」は無く、サーバーが受ける値も違う
/// （`api-user/src/storyAudience.ts`。写真の `"followers"` をストーリーに送ると 400 で断られる）。
///
/// どちらを選んでも、見られるのは投稿者をフォローしている人だけ。「親しい友達」はその上に重ねて絞る。
///
/// 🔴 **親しい友達を選んだのに、フォロワー全員へ出る道を作らない。** この値を運ぶ所（送りの並び・端末に書いた並び・
/// 下書き・自動の書きかけ・下書きの複製・言葉の判定で戻した中身・`createRecord`）は、どこも**既定の値を持たない**。
/// 渡し忘れるとコンパイルが通らない。読めない値は狭い側（親しい友達）に読む
enum StoryAudience: String, Codable, CaseIterable, Identifiable {
    case followers
    case closeFriends

    var id: String { rawValue }

    /// **知らない値・壊れた値は狭い側**（サーバーの `storyAudienceOf` と同じ向き）
    init(from decoder: Decoder) throws {
        let raw = try? decoder.singleValueContainer().decode(String.self)
        self = raw == Self.followers.rawValue ? .followers : .closeFriends
    }

    /// 端末に書いた値を戻す。欄が無いのは、範囲を選べなかった前の版が書いた物だけ（今の版はいつも書く）なのでフォロワー
    static func restored(_ saved: StoryAudience?) -> StoryAudience { saved ?? .followers }

    /// 何本かを1つにまとめるときは、いちばん狭い範囲
    static func narrowest(_ all: [StoryAudience]) -> StoryAudience {
        all.contains(.closeFriends) ? .closeFriends : .followers
    }

    /// サーバーへ送る値。**フォロワーは欄ごと送らない**（サーバーも行に書かない）
    var wireValue: String? { self == .closeFriends ? rawValue : nil }

    var label: String {
        switch self {
        case .followers: return L("フォロワー", "Followers")
        case .closeFriends: return Audience.closeFriends.label
        }
    }

    /// 選ぶ行の説明
    var note: String {
        switch self {
        case .followers: return L("あなたをフォローしている人に届きます", "Goes to people who follow you")
        case .closeFriends: return L("選んだ人のうち、あなたをフォローしている人だけに届きます",
                                     "Goes only to people you picked who also follow you")
        }
    }

    /// 作る画面の上の真ん中のボタン
    var buttonTitle: String {
        switch self {
        case .followers: return L("フォロワーへ", "To followers")
        case .closeFriends: return L("親しい友達へ", "To close friends")
        }
    }
}

/// 「誰に見せる？」のシートに出す、親しい友達の人数
enum StoryCloseFriendsCount: Equatable {
    case checking
    case known(Int)
    case failed

    var title: String {
        switch self {
        case .checking: return L("人数を確認しています", "Checking")
        case .known(0): return L("まだ誰も選んでいません", "No one picked yet")
        case .known(let count): return L("\(count)人", count == 1 ? "1 person" : "\(count) people")
        case .failed: return "—"
        }
    }

    var detail: String {
        switch self {
        case .known(0): return L("このまま載せると、誰にも見えません", "If you share now, no one will see it")
        case .failed: return L("人数を読み込めませんでした", "Couldn't load the number")
        case .checking, .known: return L("相手には知らせません", "They aren't told")
        }
    }

    var editTitle: String { self == .known(0) ? L("選ぶ", "Choose") : L("変更", "Change") }

    /// 載せる前に選んでもらうか。**0人と分かっているときだけ**——人数が読めない間は止めない（送っても範囲は広がらない）
    func needsPicking(for audience: StoryAudience) -> Bool {
        audience == .closeFriends && self == .known(0)
    }

    static var needsPickingMessage: String {
        L("親しい友達をまだ選んでいません。選んでから載せてください",
          "You haven't picked any close friends yet. Pick some before sharing.")
    }
}
