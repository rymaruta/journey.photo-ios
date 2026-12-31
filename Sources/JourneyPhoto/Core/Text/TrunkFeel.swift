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

    var sound: (effect: SoundEffect, volume: Double)? {
        switch self {
        case .coin: return (.coinIn, 1)
        case .tooth(let i): return (.trunkTick, i < 11 ? 0.5 + TrunkMotion.toothWeight(i) / 2 : 1)
        case .chute: return (.trunkTick, 0.4)
        case .land: return (.capsuleDrop, 1)
        case .bounce: return (.capsuleDrop, 0.3)
        case .pop: return (.capsuleOpen, 1)
        case .fit: return (.trunkTick, 1)
        case .flap, .seat: return nil
        }
    }
}
