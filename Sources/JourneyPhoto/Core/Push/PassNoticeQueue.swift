import Foundation

/// すれちがいの知らせを予約する順番待ち（`PassStore` が持つ）。すぐ届く形も夕方の束も、同じ1本の列を通る。
///
/// 🔴 **予約は受けた順に1つずつ入れる**（2026-11-10 判断・確かめ役の指摘）。OS への予約（`add`）は待つ処理で、
/// `Task` をばらばらに立てると前の予約の入れ終わりが遅れたときに古い枚数が後から入り、それが残った
/// （試験で [1, 3, 2] の順を再現）。前の予約を入れ終えるのを待ってから入れる。
///
/// 🔴 **消した後に、並んでいた古い予約を入れない**（2026-11-10 判断・確かめ役の見直し）。予約は主スレッドの
/// 後の番で入るので、綴じた直後に人を替える・オフにする・束を開く（どれも知らせを消す）と、消した後に
/// 並んでいた分が入って、前の人の枚数・オフの直後・開く前の枚数で1回鳴っていた。
///
/// 2026-12-30 判断: 夕方の束も同じ列に入れる（前はばらばらで、枚数が古いままになり、オフの後にも入った）。
/// 世代は形ごとに分ける——束を開いた時に消すのは、すぐ届く形だけで、夕方の予約は残す
@MainActor
final class PassNoticeQueue {

    enum Kind: CaseIterable { case instant, evening }

    /// 最後に並べた予約
    private var last: Task<Void, Never>?
    /// 形ごとの、消した回数。並べた予約が古いかを見分ける
    private var generations: [Kind: Int] = [:]

    /// 並べる。`isWanted` は入れる直前に確かめる（人が替わった・オフにした）
    func add(_ kind: Kind, isWanted: @escaping @MainActor () -> Bool, schedule: @escaping @MainActor () async -> Void) {
        let previous = last
        let generation = generations[kind, default: 0]
        last = Task { @MainActor [weak self] in
            await previous?.value
            guard let self, self.generations[kind, default: 0] == generation, isWanted() else { return }
            await schedule()
        }
    }

    /// 並んでいる分を捨てる（OS に入れた予約を消した時に、一緒に呼ぶ）
    func drop(_ kinds: [Kind] = Kind.allCases) {
        for kind in kinds { generations[kind, default: 0] += 1 }
    }
}
