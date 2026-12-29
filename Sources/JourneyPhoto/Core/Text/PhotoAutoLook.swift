import Foundation

/// 「おまかせ」（**純**・2026-12-29 owner 承認）。写真の明るさと色の分布（`PhotoLightStats`）から、
/// 端末の中だけで控えめな見た目を1つ決める。AI は使わない（回数も費用もかからない）。
///
/// - 暗い写真は起こす、眠い写真は締める、白飛びは抑える、色かぶりはごく控えめに直す
/// - **もう良い写真は変えない。** 小さすぎる値は 0 にするので、直す所が無ければ無編集になる
/// - **夜景を昼のように明るくしない**（`nightness` で効きを弱める）
/// - **夕焼け、青い時間、紅葉の色を消さない。** 色かぶりは灰色に近い画素だけで測り、同じ向きの濃い色が
///   画面に広くあるときは、光の色と見て触らない
enum PhotoAutoLook {

    static func look(for stats: PhotoLightStats) -> PhotoLook {
        let low = stats.percentile(0.02), quarter = stats.percentile(0.25), middle = stats.percentile(0.5)
        let high = stats.percentile(0.98)
        let night = nightness(stats)
        var look = PhotoLook()

        // 明るさ: 真ん中の明るさを 0.38 の側へ4割だけ寄せる。明るい所が飛ぶ手前で止める
        // （ガンマありの明るさの比を EV に直す: 2.2 × log2）
        if middle < 0.34 {
            let wanted = 2.2 * log2(0.38 / max(middle, 0.02)) * 0.4
            let room = max(0, 2.2 * log2(0.94 / max(high, 0.02)))
            look.exposure = min(wanted, room, 0.6) * (1 - 0.75 * night)
        } else if middle > 0.72, stats.clippedShare > 0.01 {
            // 雪や白い砂を灰色にしないよう、下げる側はごく浅く
            look.exposure = -min(0.2, (middle - 0.72) * 1.5)
        }
        // 影: 空は明るいのに手前が暗い（逆光）。露出では空が飛ぶので、影だけ起こす
        if quarter < 0.22, high > 0.7 {
            look.shadows = min(0.4, (0.22 - quarter) * 2.2) * (1 - 0.8 * night)
        }
        // 白飛び: 飛んだ画素が 0.5% から効き始める。夜の街灯は少しの画素なので、ほとんど触らない
        if stats.clippedShare > 0.005 {
            look.highlights = -min(0.45, 0.08 + stats.clippedShare * 5) * (1 - 0.6 * night)
        }
        // 眠い写真: 起こした後の明るさの幅が狭ければ締める
        let gain = pow(2, look.exposure / 2.2)
        let range = min(1, high * gain) - min(1, low * gain)
        if range < 0.7 {
            look.contrast = min(0.3, (0.7 - range) * 0.8) * (1 - 0.7 * night)
            if low > 0.12 { look.blacks = -min(0.25, (low - 0.12) * 1.2) * (1 - night) }
        }
        // 鮮やかさ: 色はあるのに薄い写真だけ、少し足す。白黒の写真には足さない
        if stats.meanSaturation > 0.05, stats.meanSaturation < 0.22 {
            look.vibrance = min(0.18, (0.22 - stats.meanSaturation) * 1.3) * (1 - 0.7 * night)
        }
        correctCast(stats, night: night, in: &look)
        return tidied(look)
    }

    /// 夜らしさ（0…1）。画面のほとんどが暗く、真ん中の明るさも低い
    static func nightness(_ stats: PhotoLightStats) -> Double {
        ramp(stats.share(below: 0.2), 0.5, 0.72) * (1 - ramp(stats.percentile(0.5), 0.12, 0.2))
    }

    /// 色かぶり。灰色に近い画素が 15% 以上あるときだけ、幅の 1 割強までで直す
    private static func correctCast(_ stats: PhotoLightStats, night: Double, in look: inout PhotoLook) {
        guard stats.neutralShare >= 0.15, stats.meanSaturation > 0.02 else { return }
        let n = stats.neutral
        let warm = n.red - n.blue
        let green = n.green - (n.red + n.blue) / 2
        // 同じ向きの濃い色が広くあれば、その場の光の色
        let isLight = warm > 0 ? stats.warmShare > 0.2 : stats.coolShare > 0.2
        if abs(warm) > 0.04, !isLight {
            look.temperature = -sign(warm) * min(0.12, (abs(warm) - 0.04) * 1.2) * (1 - night)
        }
        // 直すのは緑かぶり（蛍光灯、木陰）だけ。桃色の側は、桜や夕空の雲の淡い桃色と見分けられないので触らない
        if green > 0.02 {
            look.tint = min(0.1, (green - 0.02) * 2) * (1 - night)
        }
    }

    /// 見分けのつかない小さな値は 0 にし、つまみの目盛り（1/100）に丸める
    private static func tidied(_ look: PhotoLook) -> PhotoLook {
        func tidy(_ value: Double) -> Double { abs(value) < 0.04 ? 0 : (value * 100).rounded() / 100 }
        return PhotoLook(exposure: tidy(look.exposure), contrast: tidy(look.contrast),
                         temperature: tidy(look.temperature), highlights: tidy(look.highlights),
                         shadows: tidy(look.shadows), tint: tidy(look.tint), vibrance: tidy(look.vibrance),
                         blacks: tidy(look.blacks))
    }

    private static func sign(_ value: Double) -> Double { value < 0 ? -1 : 1 }

    /// `start` で 0、`end` で 1 になるなめらかな坂
    private static func ramp(_ value: Double, _ start: Double, _ end: Double) -> Double {
        let t = min(max((value - start) / (end - start), 0), 1)
        return t * t * (3 - 2 * t)
    }
}
