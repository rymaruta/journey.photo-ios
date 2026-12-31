import Foundation

/// カプセルの機械の手ごたえ（触覚と音）。強さは 0〜1
enum TrunkFeel: Equatable {
    case coin
    /// 目盛り（0〜11）。はじめは軽く、かみ合う最後がいちばん重い
    case tooth(Int)
    /// 機械の中を転がる、底に着く、弾む
    case chute, land, bounce
    /// ふたが開く、カプセルが割れる、部品が止まる、トランクに付く
    case flap, pop, seat, fit

    enum Touch { case rigid, soft, light, medium, heavy }

    var touch: (kind: Touch, strength: Double) {
        switch self {
        case .coin: return (.light, 0.45)
        case .tooth(let i): return i < 11 ? (.rigid, TrunkMotion.toothWeight(i)) : (.heavy, 0.9)
        case .chute: return (.soft, 0.3)
        case .land: return (.medium, 0.8)
        case .bounce: return (.light, 0.25)
        case .flap: return (.light, 0.35)
        case .pop: return (.rigid, 0.9)
        case .seat: return (.soft, 0.35)
        case .fit: return (.light, 0.6)
        }
    }

    /// 鳴らす音。`still` は「視差効果を減らす」の人（途中の目盛りも、カプセルのカタカタも鳴らさず、かみ合う音だけ）
    func sounds(still: Bool = false) -> [SoundCue] {
        switch self {
        case .coin: return [SoundCue(.coinIn)]
        case .tooth(let i): return i < Self.ticks.count ? (still ? [] : Self.tick(max(0, i))) : Self.lock(still: still)
        case .chute: return [SoundCue(.capsuleRoll)]
        case .land: return [SoundCue(.capsuleDrop)]
        case .pop: return [SoundCue(.capsuleOpen)]
        // 真鍮がかみ合う音と、革に当たる音を重ねて「カチ」
        case .fit: return [SoundCue(.trunkTick, 0.8), SoundCue(.labelStick, 0.6, after: 0.004)]
        // 弾む音は `capsuleDrop` の 0.20 秒に、部品が座る音は `capsuleOpen` の 0.37 秒に入っている
        case .bounce, .flap, .seat: return []
        }
    }

    /// 目盛りの音の順。同じ音は3つ以上あける（続くと機械の音に聞こえず、前の残りも切れる）
    static let ticks: [SoundEffect] = [.trunkTick, .trunkTick3, .trunkTick2, .trunkTick4, .trunkTick, .trunkTick2,
                                       .trunkTick3, .trunkTick4, .trunkTick2, .trunkTick, .trunkTick3]
    /// 中のカプセルが当たる目盛り（目盛りから 0.035 秒あと）
    private static let knocks: [Int: (effect: SoundEffect, volume: Double)] = [
        0: (.capsuleKnock1, 0.7), 2: (.capsuleKnock3, 0.6), 5: (.capsuleKnock2, 0.6), 8: (.capsuleKnock1, 0.7), 10: (.capsuleKnock3, 0.8)]

    /// だんだん大きく（0.45 → 0.92）
    private static func tick(_ i: Int) -> [SoundCue] {
        [SoundCue(ticks[i], 0.45 + 0.55 * pow(Double(i) / 11, 1.6))]
            + (knocks[i].map { [SoundCue($0.effect, $0.volume, after: 0.035)] } ?? [])
    }

    private static func lock(still: Bool) -> [SoundCue] {
        [SoundCue(.trunkLock)] + (still ? [] : [SoundCue(.capsuleKnock2, after: 0.06), SoundCue(.capsuleKnock1, 0.6, after: 0.15)])
    }
}
