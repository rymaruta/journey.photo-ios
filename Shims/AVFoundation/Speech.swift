// AVSpeechSynthesizer（端末の声）の模型。本物は AVFAudio にあり、AVFoundation が再輸出する。
// 使う口だけを、本物と同じ形で置く（「見どころを聞く」・`SpotTalkVoice`）
import Foundation

public class AVSpeechSynthesisVoice: NSObject {
    public let language: String
    public let identifier: String
    /// 本物と同じく、その言葉の声が端末に無ければ nil
    public init?(language: String?) {
        guard let language else { return nil }
        self.language = language
        identifier = language
    }
    public init?(identifier: String) {
        language = identifier
        self.identifier = identifier
    }
}

open class AVSpeechUtterance: NSObject {
    public let speechString: String
    public init(string: String) { speechString = string }
    open var voice: AVSpeechSynthesisVoice?
    open var postUtteranceDelay: TimeInterval = 0
}

public enum AVSpeechBoundary: Int { case immediate, word }

/// 本物は全部が任意の口（`@objc optional`）。模型は既定の中身で代える
public protocol AVSpeechSynthesizerDelegate: NSObjectProtocol {
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance)
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance)
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance)
}

extension AVSpeechSynthesizerDelegate {
    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {}
    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {}
    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {}
}

open class AVSpeechSynthesizer: NSObject {
    open weak var delegate: AVSpeechSynthesizerDelegate?
    open func speak(_ utterance: AVSpeechUtterance) {}
    @discardableResult
    open func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool { true }
}
