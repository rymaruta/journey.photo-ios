import Foundation

/// 送れなかった1通の鍵（送り先と文ごと・2026-12-25、2026-12-30 にストーリーの返信と旅の会話にも広げた）。
///
/// 🔴 **押し直しは同じ鍵で送る。** 答えだけ落ちて届いていた回に新しい鍵で送ると、同じ1通が2つ届く
/// （サーバーは同じ鍵の2通目を入れない）。送れたら忘れる——もう一度送りたい人の2通目は別の1通。
/// 文を直したら別の1通なので鍵も替わる
struct SendKeys: Equatable {

    /// 送り先
    enum Target: Hashable {
        /// メッセージで送る物（写真の id か観光スポットの URL）と相手
        case direct(itemId: String, peerId: String)
        /// ストーリーへの返信と反応（同じ絵文字でも、返信と反応は別の1通）
        case storyReply(String)
        case storyReaction(String)
        /// 旅の会話（プランの id）
        case tripChat(String)
    }

    private struct Message: Hashable {
        let target: Target
        let text: String

        init(_ target: Target, _ text: String) {
            self.target = target
            self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private var pending: [Message: String] = [:]

    init() {}

    /// この1通の鍵。前に送れなかった同じ1通なら、そのときの鍵
    mutating func key(for target: Target, text: String = "", make: () -> String = DMRules.newClientId) -> String {
        let message = Message(target, text)
        if let kept = pending[message] { return kept }
        let made = make()
        pending[message] = made
        return made
    }

    /// 送れた
    mutating func sent(_ target: Target, text: String = "") {
        pending[Message(target, text)] = nil
    }

    /// 読んだ会話（`ids`）に、送れたか分からなかった通が入っていた。忘れて、その文を返す
    mutating func settle(_ target: Target, in ids: Set<String>) -> [String] {
        let arrived = pending.filter { $0.key.target == target && ids.contains($0.value) }.map(\.key)
        for message in arrived { pending[message] = nil }
        return arrived.map(\.text)
    }
}
