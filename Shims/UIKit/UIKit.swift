// UIKit の模型（Linux で型検査するためだけのもの）。
@_exported import SwiftUI
import ImageIO

@MainActor
open class UIViewController {
    /// 本物と同じく外から作れる（色選びを出す見えない元・2026-10-16）
    public init() {}
    /// 本物は読み取りだけ（このコントローラが出しているもの）
    open var presentedViewController: UIViewController? { nil }
    /// 画面を出す・下ろす動きの最中か(本物にもある)
    open var isBeingPresented: Bool { false }
    open var isBeingDismissed: Bool { false }
    open var transitionCoordinator: Any? { nil }
}

/// 画面の場。本物は `UIResponder`（NSObject）の子なので Set に入る
@MainActor
open class UIScene: Hashable {
    nonisolated public static func == (lhs: UIScene, rhs: UIScene) -> Bool { lhs === rhs }
    nonisolated public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
open class UIWindowScene: UIScene {
    public var windows: [UIWindow] { [] }
}
@MainActor
open class UIWindow {
    public var isKeyWindow: Bool { false }
    public var rootViewController: UIViewController?
    /// 安全な範囲の幅（本物と同じ・角の当たりを状態バーの下に止める `CornerTapArea` が上を読む）
    public var safeAreaInsets: UIEdgeInsets { UIEdgeInsets() }
    /// 窓の大きさ（本物と同じ・帯の「✦ AI に頼む」が字を出せる幅か `AskEntryButton` が読む）
    public var bounds: CGRect { .zero }
}

/// 4辺の幅（本物と同じ）
public struct UIEdgeInsets: Equatable {
    public var top: CGFloat
    public var left: CGFloat
    public var bottom: CGFloat
    public var right: CGFloat
    public init(top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0) {
        self.top = top; self.left = left; self.bottom = bottom; self.right = right
    }
}

/// `@UIApplicationDelegateAdaptor` で繋ぐ側の模型。
// 本物はメインアクタだが、模型では付けない（`NSObjectProtocolShim` の `init()` の約束がアクタに属さず、
// 本物の NSObject の init のような「アクタに属さない init」を模型では書けないため・2026-11-25）
public protocol UIApplicationDelegate: NSObjectProtocolShim {}
public extension UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool { true }
    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {}
    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {}
    /// 背景の URLSession の転送が終わって起こされた（本物と同じ形）
    func application(_ application: UIApplication,
                     handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {}
}

@MainActor
open class UIApplication {
    /// 本物と同じ型を使う。**`[AnyHashable: Any]` で受けると別の関数になり、
    /// iOS では呼ばれないまま（コンパイルは通る）**——模型を緩く作ると、
    /// 実機で「何も起きない」形の間違いを作る
    public struct LaunchOptionsKey: Hashable {}
    public static let shared = UIApplication()
    /// このアプリの設定画面を開く URL（本物と同じ名前）
    public static let openSettingsURLString = "app-settings:"
    /// メモリが足りなくなった知らせ（本物と同じ名前・家具の小さな絵の控えを捨てる）
    public static let didEnterBackgroundNotification = Notification.Name("UIApplicationDidEnterBackgroundNotification")
    public static let didReceiveMemoryWarningNotification = Notification.Name("UIApplicationDidReceiveMemoryWarningNotification")
    /// このアプリの「通知」の設定を開く URL（本物と同じ名前・iOS 16 から）
    public static let openNotificationSettingsURLString = "app-settings:notifications"
    public func registerForRemoteNotifications() {}
    public func unregisterForRemoteNotifications() {}
    public var connectedScenes: Set<UIScene> { [] }
    public var applicationIconBadgeNumber: Int = 0
    /// 触らない間に画面を自動で消さないか（本物と同じ名前）
    public var isIdleTimerDisabled: Bool = false
    /// 前面に居るか（本物と同じ名前）。模型はいつも前面
    public enum State: Int { case active, inactive, background }
    public var applicationState: State { .active }
    /// 裏に回っても少しだけ続けさせてもらう（本物と同じ形）
    public func beginBackgroundTask(withName taskName: String?,
                                    expirationHandler handler: (@MainActor @Sendable () -> Void)? = nil) -> UIBackgroundTaskIdentifier {
        .invalid
    }
    public func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {}
    /// ホーム画面のアイコンを替える（本物と同じ名前・札 #902）。模型は覚えるだけ
    public var supportsAlternateIcons: Bool { true }
    public private(set) var alternateIconName: String?
    public func setAlternateIconName(_ alternateIconName: String?) async throws {
        self.alternateIconName = alternateIconName
    }
}

public struct UIBackgroundTaskIdentifier: Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let invalid = UIBackgroundTaskIdentifier(rawValue: 0)
}

/// 端末の写真に保存する（本物と同じ名前・引数の数）。模型は何もしない。
/// 本物の3つ目は `Selector?`——Linux に無い型なので、`nil` だけ渡す前提で `Any?` にしてある
public func UIImageWriteToSavedPhotosAlbum(_ image: UIImage, _ completionTarget: Any?,
                                           _ completionSelector: Any?, _ contextInfo: UnsafeMutableRawPointer?) {}
/// 動画を端末の写真に保存する（本物と同じ名前・引数の数）。模型は何もしない
public func UISaveVideoAtPathToSavedPhotosAlbum(_ videoPath: String, _ completionTarget: Any?,
                                                _ completionSelector: Any?, _ contextInfo: UnsafeMutableRawPointer?) {}
open class UINavigationController: UIViewController {}

public protocol UINavigationControllerDelegate: AnyObject {}
public protocol UIImagePickerControllerDelegate: AnyObject {}

open class UIImagePickerController: UIViewController {
    public enum SourceType { case camera, photoLibrary }
    public enum CameraCaptureMode { case photo, video }
    public enum QualityType: Int { case typeHigh = 0, typeMedium, typeLow }
    /// 撮れる物の種類。本物の既定も写真だけ
    public var mediaTypes: [String] = ["public.image"]
    public var videoMaximumDuration: TimeInterval = 600
    public var videoQuality: QualityType = .typeMedium
    /// 本物は文字列の鍵（`RawRepresentable`）。**値で見分ける**——中身の無い struct だと
    /// どの鍵も同じに見え、取り違えても模型では通ってしまう
    public struct InfoKey: Hashable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let originalImage = InfoKey(rawValue: "UIImagePickerControllerOriginalImage")
        public static let editedImage = InfoKey(rawValue: "UIImagePickerControllerEditedImage")
        /// 撮った1枚の撮影情報（`{Exif}`・`{TIFF}` などの辞書。カメラのときだけ）
        public static let mediaMetadata = InfoKey(rawValue: "UIImagePickerControllerMediaMetadata")
        /// 撮った動画の一時ファイル（ストーリー）
        public static let mediaURL = InfoKey(rawValue: "UIImagePickerControllerMediaURL")
    }
    public var sourceType: SourceType = .photoLibrary
    public var cameraCaptureMode: CameraCaptureMode = .photo
    public weak var delegate: (UIImagePickerControllerDelegate & UINavigationControllerDelegate)?
    public static func isSourceTypeAvailable(_ t: SourceType) -> Bool { false }
    public override init() {}
}

/// クリップボード（本物と同じ形・中身は無い）
public final class UIPasteboard {
    public static let general = UIPasteboard()
    public var string: String?
    public struct OptionsKey: Hashable {
        public static let localOnly = OptionsKey(), expirationDate = OptionsKey()
    }
    public func setItems(_ items: [[String: Any]], options: [OptionsKey: Any] = [:]) {}
}

public enum CGBlendMode { case normal }

/// 書体の記述（serif＝New York を選ぶのに使うぶんだけ）
public final class UIFontDescriptor {
    public struct SystemDesign { public static let serif = SystemDesign(), `default` = SystemDesign() }
    public init() {}
    public func withDesign(_ design: SystemDesign) -> UIFontDescriptor? { self }
}

/// 共有の画面（本物と同じ形・中身は無い）
open class UIActivityViewController: UIViewController {
    public var completionWithItemsHandler: ((Any?, Bool, [Any]?, Error?) -> Void)?
    public init(activityItems: [Any], applicationActivities: [Any]?) {}
}

@MainActor
public protocol UIViewControllerRepresentable: View {
    associatedtype UIViewControllerType: UIViewController
    associatedtype Coordinator = Void
    func makeUIViewController(context: Context) -> UIViewControllerType
    func updateUIViewController(_ uiViewController: UIViewControllerType, context: Context)
    func makeCoordinator() -> Coordinator
    typealias Context = UIViewControllerRepresentableContext<Self>
}
extension UIViewControllerRepresentable {
    public var body: Never { fatalError("模型") }
}
/// 本物と同じく、受け手を持たない包みは `makeCoordinator` を書かなくてよい
extension UIViewControllerRepresentable where Coordinator == Void {
    public func makeCoordinator() {}
}
public struct UIViewControllerRepresentableContext<R: UIViewControllerRepresentable> {
    public var coordinator: R.Coordinator { fatalError("模型") }
}

// MARK: - 描画（写真に文字を焼き込むために要るぶんだけ）
//
// **本物の UIKit の同じ名前に合わせてある。** iOS では本物が使われるので、
// ここは「Linux で型検査を通すための形」だけ。中身は何も描かない。

// `UIImage` は SwiftUI 側の模型（`UIImageShim`）が既に名乗っている。
// 描画に要るぶんだけ足す
extension UIImageShim {
    public var size: CGSize { CGSize(width: 0, height: 0) }
    public init?(named: String) { return nil }
    public func draw(in rect: CGRect) {}
    public func draw(in rect: CGRect, blendMode: CGBlendMode, alpha: Double) {}
    public enum RenderingMode { case alwaysOriginal, alwaysTemplate }
    public func withTintColor(_ color: UIColor, renderingMode: RenderingMode) -> UIImageShim { self }
    /// 縮めて展開した画像（本物と同じ・iOS 15〜）
    public func preparingThumbnail(of size: CGSize) -> UIImageShim? { nil }
    /// 描いた画像から作る（写真の編集の見本・本物と同じ）
    public init(cgImage: CGImage) { self.init() }
    /// 画素（名前の横のバッジを縮めて描く元・本物と同じ）
    public var cgImage: CGImage? { nil }
    /// 画素の向き（本物と同じ並びと値）
    public enum Orientation: Int { case up, down, left, right, upMirrored, downMirrored, leftMirrored, rightMirrored }
    public var imageOrientation: Orientation { .up }
}

public final class UIColor {
    public static let white = UIColor()
    public static let black = UIColor()
    public static let clear = UIColor()
    public init() {}
    public init(white: Double, alpha: Double) {}
    public init(red: Double, green: Double, blue: Double, alpha: Double) {}
    public func withAlphaComponent(_ alpha: Double) -> UIColor { self }
    public func setFill() {}
    /// 本物は SwiftUI の `Color` から作る（`UIColor(_ color: Color)`）
    public init<T>(_ color: T) {}
    public func getRed(_ red: inout CGFloat, green: inout CGFloat, blue: inout CGFloat,
                       alpha: inout CGFloat) -> Bool { false }
}

public final class UIFont {
    public struct Weight {
        public static let regular = Weight(), medium = Weight(), semibold = Weight(), bold = Weight(), heavy = Weight()
    }
    public static func systemFont(ofSize size: Double, weight: Weight) -> UIFont { UIFont() }
    public static func systemFont(ofSize size: Double) -> UIFont { UIFont() }
    public static func monospacedSystemFont(ofSize size: Double, weight: Weight) -> UIFont { UIFont() }
    public static func monospacedDigitSystemFont(ofSize size: Double, weight: Weight) -> UIFont { UIFont() }
    public init() {}
    public init?(name: String, size: Double) {}
    public init(descriptor: UIFontDescriptor, size: Double) {}
    public var fontDescriptor: UIFontDescriptor { UIFontDescriptor() }
    /// 1行の高さ（複数行の焼き込みで行を送る）
    public var lineHeight: Double { 0 }
}

/// 描き込み先（回して描くのに使うぶんだけ）
public final class CGContext {
    public func saveGState() {}
    public func restoreGState() {}
    public func translateBy(x: Double, y: Double) {}
    public func rotate(by angle: Double) {}
    /// 影（曲の札の焼き込み・本物と同じ）
    public func setShadow(offset: CGSize, blur: Double, color: CGColor?) {}
}

/// 色（影の色に渡す）。本物は CoreGraphics が持つ
public final class CGColor {
    public init() {}
}

extension UIColor {
    public var cgColor: CGColor { CGColor() }
}

public struct UIGraphicsImageRendererContext {
    public var cgContext: CGContext { CGContext() }
    /// いまの塗りの色で四角を塗る（本物と同じ）
    public func fill(_ rect: CGRect) {}
}

/// 文字の影（サポーター証の名前）。本物は UIKit が持つ
open class NSShadow: NSObject {
    public override init() {}
    open var shadowOffset: CGSize = .zero
    open var shadowBlurRadius: Double = 0
    open var shadowColor: Any?
}

public final class UIGraphicsImageRendererFormat {
    public init() {}
    public var scale: Double = 3
    public var opaque: Bool = false
    /// 色の幅（本物は `UIGraphicsImageRendererFormat.Range`）
    public enum Range { case unspecified, automatic, extended, standard }
    public var preferredRange: Range = .automatic
}

public final class UIGraphicsImageRenderer {
    public init(size: CGSize) {}
    public init(size: CGSize, format: UIGraphicsImageRendererFormat) {}
    public func jpegData(withCompressionQuality quality: Double,
                         actions: (UIGraphicsImageRendererContext) -> Void) -> Data {
        actions(UIGraphicsImageRendererContext())
        return Data()
    }
    /// 描いた絵（メダルの表・裏の貼り絵・本物と同じ）
    public func image(actions: (UIGraphicsImageRendererContext) -> Void) -> UIImage {
        actions(UIGraphicsImageRendererContext())
        return UIImage()
    }
}

public func UIRectFill(_ rect: CGRect) {}

extension NSAttributedString.Key {
    public static let font = NSAttributedString.Key("font")
    public static let foregroundColor = NSAttributedString.Key("foregroundColor")
    public static let kern = NSAttributedString.Key("kern")
    public static let strokeColor = NSAttributedString.Key("strokeColor")
    public static let strokeWidth = NSAttributedString.Key("strokeWidth")
    public static let paragraphStyle = NSAttributedString.Key("paragraphStyle")
    public static let shadow = NSAttributedString.Key("shadow")
}

/// 行の揃え（複数行の焼き込み）。本物は UIKit が持つ
public enum NSTextAlignment { case left, center, right, justified, natural }

open class NSParagraphStyle: NSObject {
    open var alignment: NSTextAlignment { .natural }
}

open class NSMutableParagraphStyle: NSParagraphStyle {
    private var storedAlignment: NSTextAlignment = .natural
    open override var alignment: NSTextAlignment {
        get { storedAlignment }
        set { storedAlignment = newValue }
    }
}

public struct NSStringDrawingOptions: OptionSet {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let usesLineFragmentOrigin = NSStringDrawingOptions(rawValue: 1)
    /// 枠に収まらない最後の行を「…」で切る（本物と同じ）
    public static let truncatesLastVisibleLine = NSStringDrawingOptions(rawValue: 2)
}

/// 描き込みの文脈（使わない・本物と同じ形のため）
public final class NSStringDrawingContext {}

extension NSAttributedString {
    public func boundingRect(with size: CGSize, options: NSStringDrawingOptions,
                             context: NSStringDrawingContext?) -> CGRect { .zero }
    public func draw(with rect: CGRect, options: NSStringDrawingOptions, context: NSStringDrawingContext?) {}
    public func draw(at point: CGPoint) {}
}

extension NSString {
    public func size(withAttributes attrs: [NSAttributedString.Key: Any]?) -> CGSize {
        CGSize(width: 0, height: 0)
    }
    public func draw(at point: CGPoint, withAttributes attrs: [NSAttributedString.Key: Any]?) {}
}

// MARK: - 地図の画像に番号の点を描く（電波なしで使える旅・2026-10-09）

/// 画面の明るさの見た目（地図の画像を暗い地図で撮る）
public enum UIUserInterfaceStyle { case unspecified, light, dark }

public final class UITraitCollection {
    public init() {}
    public init(userInterfaceStyle: UIUserInterfaceStyle) {}
}

/// 形を描く（丸い点）。本物と同じ名前
public final class UIBezierPath {
    public init(ovalIn rect: CGRect) {}
    /// 角の丸い四角（曲の札の地・ジャケット）
    public init(roundedRect rect: CGRect, cornerRadius: Double) {}
    /// この形で切り抜く（ジャケットを角丸・丸に描く）
    public func addClip() {}
    public var lineWidth: Double = 1
    public func fill() {}
    public func stroke() {}
}

extension UIColor {
    public func setStroke() {}
}
