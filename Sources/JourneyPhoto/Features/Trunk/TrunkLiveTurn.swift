import SwiftUI

/// 2本指で回している最中の1枚の置き場（2026-12-13・軽量化・札 #899）。
///
/// 貼る画面（`TrunkStickView`）はこの箱を見張らずに持ち、見張るのはトランクと選んでいる枠（`TrunkLiveTurnReader`）だけ。
/// 1コマごとの角度で画面全体（見出し、面の切り替え、手持ち）を描き直さない。指を離したら `take()` で受け取り、
/// 置き直しの保存（`TrunkPlaceCommitter`）へ書く
@MainActor
final class TrunkLiveTurn: ObservableObject {
    struct Turn: Equatable {
        let id: String
        /// 回し始めた置き場
        let from: TrunkPos
        /// 今の置き場
        let to: TrunkPos
    }

    @Published private(set) var turn: Turn?

    func set(_ id: String, from: TrunkPos, to: TrunkPos) {
        let next = Turn(id: id, from: from, to: to)
        if next != turn { turn = next }
    }

    /// 回し終えた1枚を受け取って、箱を空にする（回していなければ nil）
    func take() -> Turn? {
        guard let taken = turn else { return nil }
        turn = nil
        return taken
    }

    /// 保存を待っている置き場に、回している1枚を重ねたもの
    func merged(_ base: [String: TrunkPos]) -> [String: TrunkPos] {
        guard let turn else { return base }
        var merged = base
        merged[turn.id] = turn.to
        return merged
    }
}

/// 回している最中の置き場で描き直す所（トランクと選んでいる枠）
struct TrunkLiveTurnReader<Content: View>: View {
    @ObservedObject var live: TrunkLiveTurn
    let base: [String: TrunkPos]
    @ViewBuilder let content: ([String: TrunkPos]) -> Content

    var body: some View { content(live.merged(base)) }
}
