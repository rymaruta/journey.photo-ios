// AVFoundation の模型。
import Foundation

/// 本物と同じ形にしておく。**足りないと Mac でしか気づけない**
/// **NSObject を継ぐ**（本物も同じ）。継がないと Linux の NotificationCenter が
/// `object:` で絞った見張りに一致させず、知らせのテストが書けない
open class AVPlayerItem: NSObject {
    /// 本物と同じ形（読み込みに失敗したら `.failed`）
    public enum Status: Int { case unknown, readyToPlay, failed }
    open var status: Status { .unknown }
    /// 本物と同じ形（長さ。読み込み前は無限・NaN のことがある）
    open var duration: CMTime { .zero }
    /// 本物と同じ形（先に読んでおく長さ・秒。0 は再生器に任せる）
    open var preferredForwardBufferDuration: TimeInterval = 0
    /// 本物と同じ形（ここで鳴り終わる。既定は「無し」＝項目の終わりまで）
    open var forwardPlaybackEndTime: CMTime = .invalid
    /// 本物と同じ形（URL から項目を作る）
    public convenience init(url: URL) { self.init() }
}

open class AVPlayer {
    public private(set) var currentItem: AVPlayerItem? = AVPlayerItem()
    /// 本物と同じ形。ミュートの実体
    public var isMuted: Bool = false
    /// 本物と同じ形（音の大きさ 0〜1）
    public var volume: Float = 1
    /// 本物と同じ形（再生の速さ）
    public var rate: Float = 0
    /// 本物と同じ形（止めている・読み込みを待っている・鳴っている）
    public enum TimeControlStatus: Int { case paused, waitingToPlayAtSpecifiedRate, playing }
    public var timeControlStatus: TimeControlStatus = .paused
    public init(url: URL) {}
    public func play() {}
    public func pause() {}
    /// 本物と同じ形（項目を差し替える・読み直し）
    public func replaceCurrentItem(with item: AVPlayerItem?) { currentItem = item }
    /// 頭出し（本物は CoreMedia の CMTime。AVFoundation が再輸出する）
    public func seek(to time: CMTime) {}
    /// 本物と同じ形（いまの位置・定期の見張り）
    public func currentTime() -> CMTime { .zero }
    public func addPeriodicTimeObserver(forInterval interval: CMTime, queue: DispatchQueue?,
                                        using block: @escaping @Sendable (CMTime) -> Void) -> Any { NSObject() }
    public func removeTimeObserver(_ observer: Any) {}
    /// 本物と同じ形（状態の変化の見張り＝KVO。本物は NSObject の `observe`）
    public func observe<Value>(_ keyPath: KeyPath<AVPlayer, Value>, options: NSKeyValueObservingOptions = [],
                               changeHandler: @escaping (AVPlayer, NSKeyValueObservedChange<Value>) -> Void)
        -> NSKeyValueObservation { NSKeyValueObservation() }
}

/// 本物は Foundation の KVO。Linux の Foundation には無いので形だけ置く
public final class NSKeyValueObservation {
    public init() {}
    public func invalidate() {}
}

public struct NSKeyValueObservingOptions: OptionSet {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let new = NSKeyValueObservingOptions(rawValue: 1)
    public static let old = NSKeyValueObservingOptions(rawValue: 2)
    public static let initial = NSKeyValueObservingOptions(rawValue: 4)
}

public struct NSKeyValueObservedChange<Value> {
    public let newValue: Value?
    public let oldValue: Value?
}

public typealias CMTimeScale = Int32

public struct CMTime {
    public static let zero = CMTime()
    /// 本物と同じ形（無効な時刻。秒は NaN）
    public static let invalid = CMTime(seconds: .nan, preferredTimescale: 0)
    public init() {}
    /// 本物と同じ形（秒と刻み）
    public init(seconds: Double, preferredTimescale: CMTimeScale) { self.seconds = seconds }
    public var seconds: Double = 0
}

extension NSNotification.Name {
    /// 鳴り終わりの知らせ（本物は AVFoundation が出す）
    public static let AVPlayerItemDidPlayToEndTime =
        NSNotification.Name("AVPlayerItemDidPlayToEndTime")
    /// 途中で途切れた知らせ（本物は AVFoundation が出す）
    public static let AVPlayerItemFailedToPlayToEndTime =
        NSNotification.Name("AVPlayerItemFailedToPlayToEndTime")
}

/// 本物と同じ形（束の中の短い音を鳴らす・`SoundEffects`）
open class AVAudioPlayer: NSObject {
    public var volume: Float = 1
    public init(contentsOf url: URL) throws {}
    open var currentTime: TimeInterval = 0
    open var isPlaying: Bool { false }
    open var deviceCurrentTime: TimeInterval { 0 }
    @discardableResult open func prepareToPlay() -> Bool { true }
    @discardableResult open func play() -> Bool { true }
    @discardableResult open func play(atTime time: TimeInterval) -> Bool { true }
    open func setVolume(_ volume: Float, fadeDuration duration: TimeInterval) {}
    open func stop() {}
}

public final class AVAudioSession {
    public struct Category: Equatable {
        public let rawValue: String
        public static let ambient = Category(rawValue: "ambient"), soloAmbient = Category(rawValue: "soloAmbient"), playback = Category(rawValue: "playback")
    }
    public struct Mode: Equatable {
        public let rawValue: String
        public static let `default` = Mode(rawValue: "default"), spokenAudio = Mode(rawValue: "spokenAudio")
    }
    /// 本物と同じ形（ほかの音との重ね方）
    public struct CategoryOptions: OptionSet {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let mixWithOthers = CategoryOptions(rawValue: 1)
        public static let duckOthers = CategoryOptions(rawValue: 2)
    }
    /// 本物と同じ形（いまの場。声で読み終えたら元に戻す・`SpotTalkVoice`）
    public var category: Category { .ambient }
    public var mode: Mode { .default }
    public var categoryOptions: CategoryOptions { [] }
    /// 本物と同じ形（ほかのアプリの音が鳴っているか）
    public var isOtherAudioPlaying: Bool { false }
    public static func sharedInstance() -> AVAudioSession { AVAudioSession() }
    /// 電話・Siri などで音が止められた・戻された知らせ（本物と同じ名前）。
    /// 種類は `userInfo["AVAudioSessionInterruptionTypeKey"]`（1 が始まり）
    public static let interruptionNotification = Notification.Name("AVAudioSessionInterruptionNotification")
    /// イヤホン・Bluetooth の抜き差しなど音の出口が変わった知らせ(本物と同じ名前)。
    /// 理由は `userInfo["AVAudioSessionRouteChangeReasonKey"]`(2 が前の出口が無くなった)
    public static let routeChangeNotification = Notification.Name("AVAudioSessionRouteChangeNotification")
    public func setCategory(_ category: Category, mode: Mode, options: CategoryOptions = []) throws {}
    /// **本物と同じ形にする。** 引数を省いた模型にしておくと、
    /// `options:` を渡すコードが Linux では通らず、Mac でしか気づけない
    public struct SetActiveOptions: OptionSet {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let notifyOthersOnDeactivation = SetActiveOptions(rawValue: 1)
    }
    public func setActive(_ active: Bool, options: SetActiveOptions = []) throws {}
}
