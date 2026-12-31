import Foundation

/// 動画にフィルターをかける書き出しの決まり。**2回に分ける**: 1回目はフィルターをかけるだけ（切り取り、縮小、フィルター → 中間の動画・最高画質）、
/// 2回目は今までと同じ道（向き補正、重ねの焼き込み、50MB の段下げ、位置情報の除去）。
///
/// 1回にまとめないのは、重ねの焼き込み（`AVVideoCompositionCoreAnimationTool`）と、コマごとの Core Image の合成が、同じ動画に同時には
/// 使えないと思われるため（実機では確かめていない）。重ねの焼き込みは実機で確かめ済みなので、手を入れない。
///
/// フィルターが「なし」の動画は1回目を通らない
enum StoryVideoFilterPlan {

    /// 1回目の出力の大きさ。**最上段（長い辺 1920）に収める・偶数**（2回目の段はここから縮める）。
    /// 4K の動画を 4K のまま符号化して中間の動画が数百 MB にならないようにする
    static func passRenderSize(oriented: CGSize) -> CGSize {
        StoryVideoRules.renderSize(for: oriented, step: StoryVideoRules.allSteps[0])
    }

    /// 1コマ（`extent` の大きさ）を `target` に合わせる縦横の倍率
    static func scale(from extent: CGSize, to target: CGSize) -> (x: CGFloat, y: CGFloat) {
        guard extent.width > 0, extent.height > 0, target.width > 0, target.height > 0 else { return (1, 1) }
        return (target.width / extent.width, target.height / extent.height)
    }

    /// 2回目の元になる動画（1回目が書いた中間の動画）。**切り取りは1回目で済んでいる**ので、範囲は全部・
    /// 長さは残した長さ。大きさは1回目の出力の大きさ（向きは直してある）
    static func secondPassClip(from clip: StoryVideoClip, intermediate url: URL, size: CGSize) -> StoryVideoClip {
        StoryVideoClip(url: url, durationSec: clip.outputSeconds, size: size, bytes: 0)
    }

    /// 1回目の出力の向きが、目標と合っているか（縦横の比が 5% 以内）。**合っていないまま出さない**——ハンドラの1コマの
    /// 向きが想定と違った（横向きの動画になった）ときの保険で、呼ぶ側は合わなければ書き出しを失敗にする（黙って横向きの
    /// 動画を上げない）。正方形に近い動画は縦横の差が出ないので、取り違えても害が無く、合っていると扱う
    static func orientationMatches(expected: CGSize, actual: CGSize) -> Bool {
        guard expected.width > 0, expected.height > 0, actual.width > 0, actual.height > 0 else { return false }
        let ratio = (expected.width / expected.height) / (actual.width / actual.height)
        return ratio > 0.95 && ratio < 1.05
    }
}

extension StoryVideoTrim {

    /// 実際の動画の長さ（`assetDuration`・丸めで保存した長さとわずかに違う）に収めた、元の動画の側の範囲。
    /// 始点は動画の外へ出さず、長さは最短を割らず動画の終わりを越えない
    func sourceRange(assetDuration: Double) -> (start: Double, length: Double) {
        guard assetDuration.isFinite, assetDuration > 0 else { return (start, length) }
        let from = min(start, max(assetDuration - minimumLength, 0))
        let span = min(length, max(assetDuration - from, minimumLength))
        return (from, span)
    }
}
