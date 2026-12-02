import Foundation

/// 乗車券の下の1行「写真のページを開く」（2026-11-29 判断（札 #763）・案2）。
///
/// 券から**持ち主の写真のページへ連れて行くだけ**。行きたい場所・フォロー・メッセージは、今ある写真のページで行う。
/// 他人の写真は持ち主のもの（CLAUDE.md）なので、ここには保存・書き出し・載せ直しの道を足さない。
///
/// 開く前に、写真が今も公開一覧にあるかを確かめる（券は届いた時の写真を持っているので、そのあと消された・
/// 非公開になった写真を開かせない）。ブロックした人の券は、券ごと出ない（`PassViewerView.shown`）
enum PassPhotoLink {

    enum State: Equatable {
        /// 確かめている間（押せない）
        case checking
        /// 開ける（今の写真で開く）
        case ready(Photo)
        /// 消された・非公開になった（押す所を出さず、理由だけ出す）
        case gone
        /// 圏外（押すと確かめ直す）
        case offline
        /// 電波はあるが、読み込めなかった（サーバーの失敗など・押すと確かめ直す）
        case failed
    }

    /// 決める。`offline` は端末に電波が無い、`fetched` は公開一覧（読めなければ nil）
    static func state(photoId: String, offline: Bool, fetched: [Photo]?) -> State {
        if offline { return .offline }
        // 電波があるのに読めなかった回を「通信できる所で」と言わない（札 #763 確かめ役 10）
        guard let fetched else { return .failed }
        guard let photo = fetched.first(where: { $0.id == photoId }), PassExchange.isPublicCard(photo) else { return .gone }
        return .ready(photo)
    }

    static var openLabel: String { L("写真のページを開く", "Open the photo page") }
    static var checkingLabel: String { L("写真を確かめています", "Checking the photo") }
    static var goneLabel: String { L("この写真は見られなくなりました", "This photo is no longer available") }
    static var offlineLabel: String { L("通信できる所で開けます", "You can open it when you\u{2019}re online") }
    static var failedLabel: String {
        L("写真を読み込めませんでした。押すと、もう一度試します", "Couldn\u{2019}t load the photo. Tap to try again")
    }

    static let identifier = "pass.viewer.openPhoto"

    /// 行に出す文
    static func label(_ state: State) -> String {
        switch state {
        case .checking: return checkingLabel
        case .ready: return openLabel
        case .gone: return goneLabel
        case .offline: return offlineLabel
        case .failed: return failedLabel
        }
    }

    /// 行の頭の顔に渡す持ち主の表示名（顔写真の無い人の頭文字・`DMAvatar`）。開けるときだけ
    static func ownerName(_ state: State) -> String? {
        if case .ready(let photo) = state { return photo.displayName }
        return nil
    }

    /// 押すと確かめ直す（圏外・読み込めなかった）
    static func retries(_ state: State) -> Bool { state == .offline || state == .failed }

    /// 開けるのは、開けるときだけ
    static func canOpen(_ state: State) -> Bool {
        if case .ready = state { return true }
        return false
    }
}
