// WebKit の模型（Linux で型検査を通すためだけのもの・2026-12-16 マイページの曲のフル尺）。
//
// 本物の名前と形だけを写す。中身は動かない。使うのは YouTube の埋め込みの再生器（`YouTubePlayerView`）のぶんだけ
import Foundation
// Linux では URLRequest が別モジュールに居る
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import UIKit

public struct WKAudiovisualMediaTypes: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let audio = WKAudiovisualMediaTypes(rawValue: 1)
    public static let video = WKAudiovisualMediaTypes(rawValue: 2)
    public static let all = WKAudiovisualMediaTypes(rawValue: 3)
}

open class WKScriptMessage: NSObject {
    open var body: Any { "" }
    open var name: String { "" }
}

@MainActor
public protocol WKScriptMessageHandler: NSObjectProtocol {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage)
}

open class WKUserContentController: NSObject {
    public override init() {}
    open func add(_ scriptMessageHandler: WKScriptMessageHandler, name: String) {}
    open func removeScriptMessageHandler(forName name: String) {}
    open func removeAllScriptMessageHandlers() {}
}

open class WKWebViewConfiguration: NSObject {
    public override init() {}
    open var allowsInlineMediaPlayback = false
    open var mediaTypesRequiringUserActionForPlayback: WKAudiovisualMediaTypes = .all
    open var userContentController = WKUserContentController()
}

open class WKFrameInfo: NSObject {
    open var isMainFrame: Bool { true }
}

public enum WKNavigationType: Int, Sendable {
    case linkActivated, formSubmitted, backForward, reload, formResubmitted
    case other = -1
}

public enum WKNavigationActionPolicy: Int, Sendable {
    case cancel, allow, download
}

open class WKNavigationAction: NSObject {
    open var navigationType: WKNavigationType { .other }
    open var request: URLRequest { URLRequest(url: URL(string: "about:blank")!) }
    open var targetFrame: WKFrameInfo? { nil }
}

open class WKWindowFeatures: NSObject {}

@MainActor
public protocol WKNavigationDelegate: NSObjectProtocol {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy
}

@MainActor
public protocol WKUIDelegate: NSObjectProtocol {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView?
}

/// 中の頁を流す枠（本物と同じ名前）
@MainActor
open class WKWebView: UIView {
    public init(frame: CGRect, configuration: WKWebViewConfiguration) { super.init(frame: frame) }
    public let configuration = WKWebViewConfiguration()
    open weak var navigationDelegate: WKNavigationDelegate?
    open weak var uiDelegate: WKUIDelegate?
    open var isOpaque = true
    open var isInspectable = false
    @discardableResult
    open func loadHTMLString(_ string: String, baseURL: URL?) -> Any? { nil }
    open func evaluateJavaScript(_ javaScriptString: String, completionHandler: ((Any?, Error?) -> Void)? = nil) {}
    open func stopLoading() {}
}
