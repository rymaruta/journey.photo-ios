import Foundation

/// 画面が持ち続けている観光スポットの索引の、新しさ（ホームと「探す」・2026-12-26）。
///
/// どちらも一度読んだ索引をアプリが動いている間使う。前回の索引（電波が弱い・圏外）を受け取った回に、
/// **いつ、何を**入れ替えるかを決める。見ている間は動かさず、中身が同じなら入れ替えない
struct HeldSpotIndex {
    private(set) var isPrevious = false
    private var version: String?

    /// 最初に受け取った分
    init(_ read: OfficialSpotService.IndexRead? = nil) {
        isPrevious = read?.isPrevious ?? false
        version = read?.version
    }

    /// あとから読んだ分。画面の行を入れ替えるなら true
    mutating func replace(with read: OfficialSpotService.IndexRead) -> Bool {
        guard !read.isPrevious else { return false }
        let changed = read.version == nil || read.version != version
        isPrevious = false
        version = read.version
        return changed
    }

    /// 画面に戻った時に使える新しい索引。**待たない**（見ている間に行が動く）ので、読み終えている分だけ。
    /// まだなら裏で読んでおき、次に戻った時に使う
    func onReturn(_ spots: OfficialSpotService) async -> OfficialSpotService.IndexRead? {
        guard isPrevious else { return nil }
        if let finished = await spots.finishedIndex() { return finished }
        Task { _ = try? await spots.fetchIndex() }
        return nil
    }
}
