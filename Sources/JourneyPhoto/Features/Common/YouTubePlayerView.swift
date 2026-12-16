import SwiftUI
import UIKit
import WebKit

/// YouTube の埋め込みの再生器（マイページの曲のフル尺・2026-12-16 owner「YouTube で作る」）。
///
/// **見える大きさで置く**（YouTube の決まり: 再生器を隠さない・音だけにしない・200×200 以上・広告をそのまま出す）。
/// 置く側は `YouTubePlayerView.frame(width:)` で 16:9 の高さを取る（最低 200）。
/// 頁の中の「YouTube で見る」などの外へのリンクは、アプリの外（YouTube のアプリか Safari）で開く
struct YouTubePlayerView: UIViewRepresentable {

    let videoID: String
    let start: Int?
    @ObservedObject var model: YouTubePlayerModel
    /// 外へのリンクを開く（`openURL`）
    let openExternal: (URL) -> Void

    /// 16:9 の高さ（最低 200・YouTube の決まり）
    static func height(forWidth width: CGFloat) -> CGFloat {
        max(minimumSide, (width * 9 / 16).rounded())
    }
    static let minimumSide: CGFloat = 200

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model, openExternal: openExternal)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        // 開いたらすぐ流す（持ち主が「フル尺」を押して開いた画面なので、もう一度押させない）
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(context.coordinator, name: YouTubePlayerModel.messageName)
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        model.attach(web)
        if let html = YouTubeLink.playerHTML(id: videoID, start: start) {
            web.loadHTMLString(html, baseURL: YouTubeLink.embedBaseURL)
        }
        context.coordinator.loadedID = videoID
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        // 動画を替えたとき（貼り直し）だけ頁を読み直す
        guard context.coordinator.loadedID != videoID,
              let html = YouTubeLink.playerHTML(id: videoID, start: start) else { return }
        context.coordinator.loadedID = videoID
        model.reset()
        web.loadHTMLString(html, baseURL: YouTubeLink.embedBaseURL)
    }

    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        // 閉じたら音を止め、受け手を外す（受け手は枠の設定に強く持たれている）
        web.evaluateJavaScript("if(player&&player.stopVideo){player.stopVideo()}")
        web.stopLoading()
        web.configuration.userContentController.removeScriptMessageHandler(forName: YouTubePlayerModel.messageName)
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        let model: YouTubePlayerModel
        let openExternal: (URL) -> Void
        var loadedID: String?

        init(model: YouTubePlayerModel, openExternal: @escaping (URL) -> Void) {
            self.model = model
            self.openExternal = openExternal
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            model.receive(message.body)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            // 頁そのものを別の所へ移すリンク（YouTube の題や印を押したとき）は、アプリの外で開く
            if navigationAction.navigationType == .linkActivated, navigationAction.targetFrame?.isMainFrame ?? true,
               let url = navigationAction.request.url {
                openExternal(url)
                return .cancel
            }
            return .allow
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            // 新しい窓で開くリンク（「YouTube で見る」）も、アプリの外で開く
            if let url = navigationAction.request.url { openExternal(url) }
            return nil
        }
    }
}

/// 再生器の今（読み込み中・流れている・止まっている・終わり・流せない）と、いまの位置と長さ
@MainActor
final class YouTubePlayerModel: ObservableObject {

    nonisolated static let messageName = "yt"

    enum Phase: Equatable {
        case loading, playing, paused, ended
        /// 流せない（YouTube のエラーの番号）
        case failed(Int)
    }

    @Published private(set) var phase: Phase = .loading
    /// いまの位置（秒）
    @Published private(set) var current: Double = 0
    /// 動画の長さ（秒）。読めるまでは 0
    @Published private(set) var duration: Double = 0

    private weak var web: WKWebView?

    func attach(_ web: WKWebView) { self.web = web }

    func reset() {
        phase = .loading
        current = 0
        duration = 0
    }

    /// 頁から届いた知らせ（`YouTubeLink.playerHTML` の `post`）
    func receive(_ body: Any) {
        guard let dict = body as? [String: Any], let kind = dict["t"] as? String else { return }
        switch kind {
        case "ready":
            setDuration(dict["d"])
        case "time":
            setDuration(dict["d"])
            if let c = Self.number(dict["c"]), c.isFinite, c >= 0, abs(c - current) >= 0.25 { current = c }
        case "state":
            if let next = Self.phase(forState: Self.number(dict["s"]).map(Int.init)), next != phase { phase = next }
        case "error":
            phase = .failed(Self.number(dict["c"]).map(Int.init) ?? 0)
        default:
            break
        }
    }

    private func setDuration(_ raw: Any?) {
        guard let d = Self.number(raw), d.isFinite, d > 0, abs(d - duration) >= 0.5 else { return }
        duration = d
    }

    /// その位置へ動かす（秒）
    func seek(to seconds: Double) {
        let sec = max(0, seconds.isFinite ? seconds : 0)
        current = sec
        web?.evaluateJavaScript("if(player&&player.seekTo){player.seekTo(\(Int(sec.rounded(.down))),true)}")
    }

    func play() { web?.evaluateJavaScript("if(player&&player.playVideo){player.playVideo()}") }
    func pause() { web?.evaluateJavaScript("if(player&&player.pauseVideo){player.pauseVideo()}") }

    /// YouTube の再生器の状態の番号（-1 未開始・0 終わり・1 再生中・2 一時停止・3 読み込み中・5 頭出し）
    nonisolated static func phase(forState state: Int?) -> Phase? {
        switch state {
        case 0: return .ended
        case 1: return .playing
        case 2: return .paused
        case 3, -1, 5: return .loading
        default: return nil
        }
    }

    /// 流せないときの言い方（YouTube のエラーの番号ごと）
    nonisolated static func failureText(code: Int) -> String {
        switch code {
        case 101, 150:
            return L("この動画は、持ち主の設定でほかのアプリでは流せません。YouTube で開いてください。",
                     "The owner of this video doesn't allow it to play in other apps. Open it in YouTube.")
        case 100:
            return L("動画が見つかりません。消されたか、非公開になったようです。",
                     "Video not found. It may have been removed or made private.")
        default:
            return L("動画を流せませんでした。通信を確かめてください。",
                     "Couldn't play the video. Check your connection.")
        }
    }

    nonisolated static func number(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d }
        if let i = raw as? Int { return Double(i) }
        if let n = raw as? NSNumber { return n.doubleValue }
        return nil
    }
}
