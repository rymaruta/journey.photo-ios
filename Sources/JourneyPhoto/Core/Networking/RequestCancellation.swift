import Foundation

/// 取り消された処理から通信を始めない。呼ぶ前に取り消しの誤りを投げる。呼び手の扱いは変わらず、捨てられると分かっている要求を出さない。
///
/// アップロードの PUT、今日の一問、編集の元（`PhotoRecolor.fetchSource`）は、呼んだ処理が取り消されているときに `CancellationError` で返す
/// （取り消しを「通信できません」と言わない）。
///
/// 最後まで通すべき通信（投稿の PUT、いいねの数、ストーリーの送信）は、取り消されない切り離した `Task` の上で走るので、ここでは止まらない。
///
/// 🔴 Linux の試験のためにも要る。swift-corelibs-foundation の URLSession は、取り消された処理から呼ぶとまれに落ちる（`TaskRegistry` の Fatal error）
enum RequestCancellation {
    /// 通信の `do` の中で、URLSession を呼ぶ直前に呼ぶ（その `catch` が同じく受けるように）
    static func throwIfCancelled() throws {
        if Task.isCancelled { throw URLError(.cancelled) }
    }
}
