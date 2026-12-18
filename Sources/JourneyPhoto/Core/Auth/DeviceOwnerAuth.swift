import Foundation
import LocalAuthentication

/// 端末の持ち主の確認（Face ID・Touch ID・端末のパスコード）の結果。
enum DeviceOwnerAuthResult: Equatable {
    /// 確認できた
    case success
    /// 本人が閉じた、アプリや OS が取りやめた
    case cancelled
    /// 確認できなかった（顔や指が合わない、回数の上限など）
    case failed
    /// この端末には確認の手段が無い（生体認証もパスコードも設定されていない）
    case unavailable
}

/// 端末の持ち主の確認の口。**差し替えられる形**にして、流れ（`AdminEntryGate`）を試験で確かめる。
protocol DeviceOwnerAuthenticating: Sendable {
    /// 確認の手段が今この端末にあるか（確認の窓は出さない）
    func isAvailable() -> Bool
    /// 確認の窓を出して、結果を返す。`reason` は窓に出る一文
    func authenticate(reason: String) async -> DeviceOwnerAuthResult
}

/// 本物の確認。**生体認証が使えなければ端末のパスコード**に落とす（`.deviceOwnerAuthentication`）。
///
/// 2026-12-18 判断（案 `iOS 管理画面案`「端末をなくしたとき」）: 管理画面に入るときの確認に使う。
/// 生体認証もパスコードも無い端末は `.unavailable`（確認なしで入れる。運営が締め出されない。
/// 許すかどうかはいつもサーバーが決めるので、確認はあくまで端末をなくしたときの備え）
struct SystemDeviceOwnerAuthenticator: DeviceOwnerAuthenticating {

    func isAvailable() -> Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    func authenticate(reason: String) async -> DeviceOwnerAuthResult {
        let context = LAContext()
        var probe: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &probe) else { return .unavailable }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) ? .success : .failed
        } catch {
            return Self.result(for: error)
        }
    }

    /// 確認の失敗を結果に直す。取りやめは `cancelled`、手段が無いは `unavailable`、ほかは `failed`
    static func result(for error: Error) -> DeviceOwnerAuthResult {
        guard let failure = error as? LAError else { return .failed }
        switch failure.code {
        case .userCancel, .appCancel, .systemCancel: return .cancelled
        case .passcodeNotSet, .biometryNotAvailable, .biometryNotEnrolled: return .unavailable
        default: return .failed
        }
    }
}

/// 確認の手段が無い端末として振る舞う（確認なしで入れる）。UI テストが確認の窓で止まらないための差し替え
struct SkippedDeviceOwnerAuthenticator: DeviceOwnerAuthenticating {
    func isAvailable() -> Bool { false }
    func authenticate(reason: String) async -> DeviceOwnerAuthResult { .unavailable }
}

enum DeviceOwnerAuthenticators {
    /// アプリが使う確認の口。**Release は必ず本物**。Debug で `-JPPreviewSkipDeviceAuth YES` のときだけ飛ばす（`PreviewSession`）
    static var standard: any DeviceOwnerAuthenticating {
        PreviewSession.skipsDeviceAuth ? SkippedDeviceOwnerAuthenticator() : SystemDeviceOwnerAuthenticator()
    }
}

/// 確認できた時刻を、**この起動の間だけ**覚える（端末の外にも、ディスクにも残さない）。
/// 管理画面を出入りしても、5分の間は確かめ直さない
final class DeviceOwnerAuthMemory: @unchecked Sendable {

    static let shared = DeviceOwnerAuthMemory()

    private let lock = NSLock()
    private var last: Date?

    init() {}

    func isFresh(now: Date, within seconds: TimeInterval) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let last else { return false }
        let age = now.timeIntervalSince(last)
        // 時計を戻されたとき（age < 0）は新しいとみなさない
        return age >= 0 && age < seconds
    }

    func record(_ now: Date) {
        lock.lock()
        last = now
        lock.unlock()
    }

    func forget() {
        lock.lock()
        last = nil
        lock.unlock()
    }
}
