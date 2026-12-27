import Combine
import Foundation
import Network

/// 電波があるか（「電波なしで使える旅」・板 72c・72d・2026-10-09）。
///
/// `NWPathMonitor` の知らせをそのまま映す。**分からないうちは「ある」**として扱う
/// （起動直後に一瞬だけ圏外の画面を出さない）。圏外の判定は「つながる道が無い」だけ——
/// つながっていてもサーバーが遠いときは、ふつうの画面の「読み込めませんでした」になる
@MainActor
final class Connectivity: ObservableObject {

    @Published private(set) var isOffline = false
    /// 大きな物を裏で落としてよい回線か。Wi-Fi で、使った分だけ払う回線（テザリングなど）でも、節約（データ量を抑える）でもない。
    /// 画面には出さないので、変わっても描き直さない
    private(set) var isUnmetered = false
    /// `isUnmetered` が変わった
    var onUnmeteredChange: (() -> Void)?

    private let monitor = NWPathMonitor()
    private var started = false

    init() {}

    func start() {
        guard !started else { return }
        started = true
        // UI テストの絵だけ（Debug のみ・`PreviewSession.forcesOffline`）。電波なしの帯を描くため
        if PreviewSession.forcesOffline {
            isOffline = true
            return
        }
        monitor.pathUpdateHandler = { [weak self] path in
            let offline = path.status != .satisfied
            let unmetered = !offline && path.usesInterfaceType(.wifi) && !path.isExpensive && !path.isConstrained
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isOffline != offline { self.isOffline = offline }
                if self.isUnmetered != unmetered {
                    self.isUnmetered = unmetered
                    self.onUnmeteredChange?()
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "photo.journey.connectivity"))
    }

    deinit { monitor.cancel() }
}
