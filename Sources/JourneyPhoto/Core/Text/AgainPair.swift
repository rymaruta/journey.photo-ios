import Foundation

/// あの日の写真と今日の写真の**2枚の置き方**（2026-12-22・模型 Trv5Cmp）。見くらべる画面（`AgainCompareView`）と、
/// 並べた1枚の絵（`AgainPairRenderer`）の両方で使う計算だけを置く
enum AgainPair {

    // MARK: - 見くらべる

    /// 仕切りの位置（0〜1）。左があの日、右が今日で、値はあの日の写真が見えている幅の割合
    static func split(x: Double, width: Double) -> Double {
        guard x.isFinite, width.isFinite, width > 0 else { return 0.5 }
        return min(max(x / width, 0), 1)
    }

    /// 読み上げで1回動かす幅
    static let nudgeStep = 0.1

    /// 読み上げの「増やす」であの日を、「減らす」で今日を広げる
    static func nudged(_ split: Double, towardBefore: Bool) -> Double {
        let next = split + (towardBefore ? nudgeStep : -nudgeStep)
        return min(max((next * 10).rounded() / 10, 0), 1)
    }

    static func spokenSplit(_ split: Double) -> String {
        let before = Int((min(max(split, 0), 1) * 100).rounded())
        return L("あの日が\(before)%、今日が\(100 - before)%", "Then \(before)%, today \(100 - before)%")
    }

    /// 上の札を出すか。写真がほとんど見えていない側の札は出さない（今日の写真の上に「2024年11月」を残さない）
    static func showsLabels(split: Double) -> (before: Bool, after: Bool) {
        (split > 0.12, split < 0.88)
    }

    // MARK: - 枠への収め方

    /// 枠いっぱいに敷く（はみ出しを切る）か、切らずに収めるか。縦横の比が近ければ敷く。
    /// 縦の写真と横の写真のように大きく違えば収める（写真の半分近くを切らない）
    static func fills(imageAspect: Double, cellAspect: Double) -> Bool {
        guard imageAspect > 0, cellAspect > 0 else { return false }
        return max(imageAspect / cellAspect, cellAspect / imageAspect) <= 1.5
    }

    /// 縦横の比 `aspect` のまま、枠の中にいちばん大きく
    static func fitted(aspect: Double, width: Double, height: Double) -> CGSize {
        guard aspect > 0, width > 0, height > 0 else { return .zero }
        return width / height <= aspect ? CGSize(width: width, height: width / aspect)
                                        : CGSize(width: height * aspect, height: height)
    }

    /// 写真を描く四角（枠の真ん中・`fills` なら枠からはみ出す）
    static func place(imageAspect: Double, in cell: CGRect) -> CGRect {
        let (w, h) = (Double(cell.width), Double(cell.height))
        guard imageAspect > 0, w > 0, h > 0 else { return cell }
        let cellAspect = w / h
        let widthLed = fills(imageAspect: imageAspect, cellAspect: cellAspect)
            ? imageAspect <= cellAspect : imageAspect >= cellAspect
        let size = widthLed ? (w, w / imageAspect) : (h * imageAspect, h)
        return CGRect(x: Double(cell.minX) + (w - size.0) / 2, y: Double(cell.minY) + (h - size.1) / 2,
                      width: size.0, height: size.1)
    }

    // MARK: - 並べた1枚

    /// 1枚ぶんの幅（画素）
    static let cellWidth = 1200.0
    /// 2枚の間（画素・黒）
    static let gap = 12.0

    struct Layout: Equatable {
        let canvas: CGSize
        /// 左（あの日）
        let before: CGRect
        /// 右（今日）
        let after: CGRect
    }

    /// 左右に並べた絵の寸法。枠の形は今日の写真に合わせる（極端に細長い写真は 9:16〜16:9 に収める）
    static func layout(afterAspect: Double) -> Layout {
        let aspect = afterAspect.isFinite && afterAspect > 0 ? min(max(afterAspect, 9.0 / 16), 16.0 / 9) : 3.0 / 4
        let height = (cellWidth / aspect).rounded()
        return Layout(canvas: CGSize(width: cellWidth * 2 + gap, height: height),
                      before: CGRect(x: 0, y: 0, width: cellWidth, height: height),
                      after: CGRect(x: cellWidth + gap, y: 0, width: cellWidth, height: height))
    }

    /// 絵に入れる年月（「2024年11月」と「2026年12月」）。あとで見返す絵なので「今日」とは書かない。
    /// 同じ月に撮った2枚なら、見分けられるように日まで書く
    static func labels(before: Date, after: Date, calendar: Calendar = AgainShot.gregorian) -> (before: String, after: String) {
        let months = (AgainShot.monthText(before, calendar: calendar), AgainShot.monthText(after, calendar: calendar))
        guard months.0 == months.1 else { return months }
        return (AgainShot.dayText(before, calendar: calendar), AgainShot.dayText(after, calendar: calendar))
    }
}
