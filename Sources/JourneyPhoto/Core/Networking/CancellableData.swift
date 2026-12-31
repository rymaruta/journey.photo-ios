import Foundation

// Linux では URLSession が別モジュールに居る（`PublicGalleryService` と同じ理由）
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension URLSession {
    /// `data(for:)` と同じ。**取り消されても固まらない**（Linux の試験のため。iOS はそのまま `data(for:)`）。
    ///
    /// 🔴 Linux の swift-corelibs-foundation の `data(for:)` は、取り消しと応答が重なると固まる。取り消す側は仕事の状態の鍵を握ったまま
    /// URLSession の作業列を待ち、応答する側は作業列の上で同じ鍵を待つ。`cancel()` が台帳を二重に外して Fatal error で落ちる回もある。
    ///
    /// だから Linux では `dataTask` の完了の手当てで受け、取り消されたら URLSession の task には触らず、待っている側だけを
    /// `URLError(.cancelled)` で先に起こす。task は自分で終わり、その答えは捨てる
    func cancellableData(for request: URLRequest) async throws -> (Data, URLResponse) {
        #if canImport(FoundationNetworking)
        let waiter = CancellableWaiter<(Data, URLResponse)>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard waiter.install(continuation) else { return }
                let task = dataTask(with: request) { data, response, error in
                    if let error {
                        waiter.finish(.failure(error))
                    } else if let data, let response {
                        waiter.finish(.success((data, response)))
                    } else {
                        waiter.finish(.failure(URLError(.badServerResponse)))
                    }
                }
                task.resume()
            }
        } onCancel: {
            // 手当ては仕事の状態の鍵を握ったまま呼ばれる。その場で待ち手を起こさず、
            // 鍵の外で起こす（鍵を握ったまま何かを待つ形を作らない）
            DispatchQueue.global().async { waiter.finish(.failure(URLError(.cancelled))) }
        }
        #else
        return try await data(for: request)
        #endif
    }
}

extension Task where Failure == Error {
    /// 共有している仕事の答えを待つ。**待っている側が取り消されたら、待ちだけを外す**
    /// （`CancellationError` で起こす）。仕事そのものは取り消さない——同じ仕事を
    /// 待っているほかの呼び手の答えまで止めないため（`PublicGalleryService.fetchStaticList`）。
    ///
    /// ふつうの `await task.value` は、待っている側が取り消されても仕事が終わるまで戻らない（取り消しは仕事へ
    /// 伝わらない）。起こし方は `cancellableData` と同じ——手当ての中では起こさず、鍵の外で起こす
    func valueReleasingOnCancel() async throws -> Success {
        let waiter = CancellableWaiter<Success>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard waiter.install(continuation) else { return }
                Task<Void, Never> {
                    do {
                        waiter.finish(.success(try await self.value))
                    } catch {
                        waiter.finish(.failure(error))
                    }
                }
            }
        } onCancel: {
            DispatchQueue.global().async { waiter.finish(.failure(waitCancelled())) }
        }
    }
}

/// `Task` の中では `CancellationError()` が古い `Task.CancellationError()` の方に解決されて書けないので、外で作る
private func waitCancelled() -> Error { CancellationError() }

/// 待っている側を**1回だけ**起こす（答えと取り消しの先に来た方）。
/// 取り消しが `install` より先に来たら、入れた途端に取り消しで起こす
final class CancellableWaiter<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Error>?
    private var early: Result<Value, Error>?
    private var done = false

    /// 入れたら true。もう終わっていた（先に取り消された）ら、その場で起こして false
    func install(_ continuation: CheckedContinuation<Value, Error>) -> Bool {
        lock.lock()
        if let early {
            self.early = nil
            lock.unlock()
            continuation.resume(with: early)
            return false
        }
        self.continuation = continuation
        lock.unlock()
        return true
    }

    func finish(_ result: Result<Value, Error>) {
        lock.lock()
        guard !done else { lock.unlock(); return }
        done = true
        guard let continuation else {
            early = result
            lock.unlock()
            return
        }
        self.continuation = nil
        lock.unlock()
        continuation.resume(with: result)
    }
}
