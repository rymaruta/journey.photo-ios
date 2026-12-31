import Foundation

/// **指で回すときの手触り**（メダルの棚の「手に取って回す」・`MedalCoinCoordinator`）を、数だけで持つ。
///
/// 2026-10-16 判断（owner「このカードも回転できるようにしたい」）: メダルを回したときと同じ手触りを
/// すれちがいのきっぷ（`PassViewerView`）にも付ける。メダルは SceneKit で描くが、きっぷは写真を含む
/// SwiftUI の札（写真の上に光を乗せない・真鍮は黒地の上だけ）なので描き方は分け、**指の量・惰性・裏返しの
/// 決め方はここ1つを両方が使う**（写しを作らない）。
///
/// 画面を持たない層に置いてあるので、Linux の `swift test` で確かめられる。
enum SpinMotion {

    /// 幅いっぱい払うと何ラジアン回るか（メダルと同じ: 幅で 1.5π）
    static let turnPerWidth = Double.pi * 1.5
    /// 離したときの惰性の上限（ラジアン/秒）。「視差効果を減らす」では弱く
    static let velocityLimit = 14.0
    static let reducedVelocityLimit = 3.0
    /// 吸い付く先を決めるとき、惰性で先に進むと見込む長さ（秒）
    static let snapLookahead = 0.12

    /// 指が動いた分の回り
    static func yawDelta(dx: Double, width: Double) -> Double {
        dx / max(1, width) * turnPerWidth
    }

    /// SwiftUI の勢いの見込み（`predictedEndTranslation`）が、離してからおよそ何秒ぶんか
    static let predictionSeconds = 0.25

    /// 離したときの指の速さのおよそ（pt/秒・勢いの見込みから）
    static func fingerSpeed(translation: Double, predicted: Double) -> Double {
        (predicted - translation) / predictionSeconds
    }

    /// 離したときの回りの速さ（指の速さから・上限つき）
    static func releaseVelocity(vx: Double, width: Double, reduceMotion: Bool) -> Double {
        let speed = vx / max(1, width) * turnPerWidth
        let limit = reduceMotion ? reducedVelocityLimit : velocityLimit
        return min(limit, max(-limit, speed))
    }

    /// 裏返す（読み上げの操作・押して裏返す）: いまの向きから半周先の、表か裏の正面
    static func flipTarget(from yaw: Double) -> Double {
        (yaw / .pi).rounded() * .pi + .pi
    }

    /// 寄せていく1コマの割合（「視差効果を減らす」では一息に）
    static func approachStep(dt: Double, reduceMotion: Bool) -> Double {
        reduceMotion ? 1 : min(1, dt * 7)
    }

    /// いちばん近い面（表か裏の正面）
    static func nearestFace(_ yaw: Double) -> Double {
        (yaw / .pi).rounded() * .pi
    }

    /// 離したときに吸い付く先: 惰性で少し先へ進んだ所から、いちばん近い面
    static func snapTarget(yaw: Double, velocity: Double) -> Double {
        nearestFace(yaw + velocity * snapLookahead)
    }

    /// その向きで裏（「ご案内」）が見えているか。**90° を越えたら裏**
    static func showsBack(_ yaw: Double) -> Bool {
        let turn = 2 * Double.pi
        var a = yaw.truncatingRemainder(dividingBy: turn)
        if a < 0 { a += turn }
        return a > .pi / 2 && a < 3 * .pi / 2
    }

    /// 縁と破線に流れる光の位置（0〜1 の外にあれば見えない）。正面で止まっているときは端の外
    static func shine(_ yaw: Double) -> Double {
        var f = (yaw / .pi).truncatingRemainder(dividingBy: 1)
        if f < 0 { f += 1 }
        return f * 1.6 - 0.3
    }

    // MARK: 箱（旅のトランク）の向き

    /// 3つの数の向き（SceneKit の座標: 右が +x・上が +y・手前〔カメラの側〕が +z）
    struct Vector: Equatable {
        let x: Double
        let y: Double
        let z: Double
    }

    /// 四元数（SceneKit の `orientation` に x・y・z・w の順で渡す）
    struct Quaternion: Equatable {
        let x: Double
        let y: Double
        let z: Double
        let w: Double
    }

    /// 箱の向き。**先に箱の縦の軸で横に回し、そのあと画面の横の軸で傾ける**（板 TrunkSpin の CSS
    /// `rotateX(rx) rotateY(ry)` と同じ順・2026-10-18 #305）。
    ///
    /// 前は SceneKit の `eulerAngles = (pitch, yaw, 0)` で回していた。SceneKit は傾きを**箱の側の軸**でかけてから
    /// 横に回すので、横に 90° を越えて回すと傾きが裏返る——「上と背面」（横 −160°・縦 48°）で上の面ではなく
    /// 底が見え、「側面」（横 −90°）では上の面が真横を向いて消えていた。ここでは傾きを画面の軸でかけるので、
    /// どれだけ横に回しても「縦に傾けると上の面が手前へ来る」が変わらない
    static func boxOrientation(yaw: Double, pitch: Double) -> Quaternion {
        // q = q(画面の横の軸, 傾き) × q(縦の軸, 横の回り)。右から順に効く（横に回してから傾ける）
        let sx = sin(pitch / 2), cx = cos(pitch / 2)
        let sy = sin(yaw / 2), cy = cos(yaw / 2)
        return Quaternion(x: sx * cy, y: cx * sy, z: sx * sy, w: cx * cy)
    }

    /// 箱の上の向き（面の法線など）を、その向きに回した先（`boxOrientation` と同じ回し方）
    static func rotate(_ v: Vector, yaw: Double, pitch: Double) -> Vector {
        // 縦の軸で横に回す
        let x1 = v.x * cos(yaw) + v.z * sin(yaw)
        let z1 = -v.x * sin(yaw) + v.z * cos(yaw)
        // 画面の横の軸で傾ける（正の傾きで上〔+y〕が手前〔+z〕へ）
        let y2 = v.y * cos(pitch) - z1 * sin(pitch)
        let z2 = v.y * sin(pitch) + z1 * cos(pitch)
        return Vector(x: x1, y: y2, z: z2)
    }

    /// その向きで、面（外向きの法線 `normal`）がカメラに見えているか。真横に近い面（`threshold` 以下）は見えないと数える
    static func faceVisible(_ normal: Vector, yaw: Double, pitch: Double, threshold: Double = 0.05) -> Bool {
        rotate(normal, yaw: yaw, pitch: pitch).z > threshold
    }
}

/// 束の画面できっぷに指を置いて動かしたとき、何をするか（**2026-10-16 判断**）。
///
/// 前は「左右に払って次のカード」だけだった。回すのと競るので、こう分ける:
/// - **きっぷの上で指を置いて動かす → 回す**（ゆっくりでも速くても指に付いてくる。離すと近い面に吸い付く）
/// - **きっぷの上で素早く短く払う → 次／前のカード**（`flickDuration` 以内・動いた量が `flickTravel` 未満で、
///   惰性の見込みが `flickDistance` 以上か、平均の速さが `flickSpeed` 以上・2026-11-29 に足した）
/// - **きっぷの外（上下の余白）で払う → 次／前のカード**（前と同じ・`PassViewerView.swipeDistance`）
/// - 「視差効果を減らす」では回さない: きっぷの上でも払えば次／前（前と同じ）、押すと裏返る
///
/// 読み上げの操作（裏返す・次・前・写真を全面）は前と同じに残す
enum PassSpinGesture {

    enum Outcome: Equatable {
        case rotate
        case next
        case previous
        /// 何もしない（外で払ったが短かった）
        case none
    }

    static let flickDuration = 0.25

    /// 指を置いてすぐ（`flickDuration` の間）は、払いか回すかまだ分からない。**回りを半分にし、裏が見える
    /// 手前（`earlyLimit`）で止める**——素早く払ったときに、次へ移る前に一瞬裏が見えていた（2026-10-16 の読み直し）
    static let earlyFactor = 0.5
    static let earlyLimit = Double.pi / 3

    /// 弱めた回りから指の量まで寄せていく長さ（`flickDuration` の後。跳ばないように・2026-10-16 の読み直し）
    static let blendDuration = 0.1

    /// 指を動かしている間の回り（`base` は指を置いた時の回り）。置いてすぐは弱め、`flickDuration` から
    /// `blendDuration` かけて指の量へ少しずつ寄せる（境目で回りが跳ばない）
    static func liveYaw(base: Double, dx: Double, width: Double, elapsed: Double) -> Double {
        let full = SpinMotion.yawDelta(dx: dx, width: width)
        let early = min(earlyLimit, max(-earlyLimit, full * earlyFactor))
        let t = min(1, max(0, (elapsed - flickDuration) / blendDuration))
        return base + early + (full - early) * t
    }
    /// ScrollView の中のきっぷ（自分のカードの見本・`PassSpinCard`）で、指が横に回すのか、たてに送るのか。
    ///
    /// 2026-10-16 判断: 束の画面は全面なので「回すか払うか」（`classify`）だけを決めればよかったが、見本は
    /// たてに送る画面の中にある。**最初に動いた向きで決め、離すまで変えない**——横がたての `axisBias` 倍を
    /// 越えたときだけ回し、それ以外はたての送りに任せる（斜めの指で、送りながら回り出さない）
    enum Axis: Equatable {
        case horizontal
        case vertical
    }

    static let axisBias = 1.2

    static func axis(dx: Double, dy: Double) -> Axis {
        abs(dx) > abs(dy) * axisBias ? .horizontal : .vertical
    }

    static let flickDistance = 200.0
    static let flickTravel = 120.0
    /// 勢いの見込みが足りなくても払いと数える、指の平均の速さ（pt/秒）と、そのとき要る動いた量（pt）。
    ///
    /// 2026-11-29 判断（札 #763・Mac run 1926）: 80pt を 0.018 秒で払った（平均 4,400pt/秒）のに、SwiftUI の
    /// 勢いの見込み（`predictedEndTranslation`）が -195.4 しか出ず、境目の 200 に届かずに回った。見込みは最後の数個の
    /// 指の位置から出すので、短く速い払いでは小さく出ることがある。**動いた量 ÷ 置いていた長さ**でも払いを見る
    static let flickSpeed = 800.0
    static let flickMinTravel = 40.0
    /// 置いていた長さの下限（0 で割らない・画面の1こま）
    static let minDuration = 1.0 / 120

    /// 払いか。距離は**見た目の大きさ**（縮めた券なら、券の上の量に倍率を掛けた値）で渡す
    static func isFlick(translation: Double, predicted: Double, duration: Double) -> Bool {
        guard duration <= flickDuration, abs(translation) < flickTravel else { return false }
        if abs(predicted) >= flickDistance { return true }
        let speed = abs(translation) / max(duration, minDuration)
        return abs(translation) >= flickMinTravel && speed >= flickSpeed
    }

    static func classify(translation: Double, predicted: Double, duration: Double,
                         onCard: Bool, reduceMotion: Bool, swipeDistance: Double) -> Outcome {
        func page(_ width: Double) -> Outcome {
            if width <= -swipeDistance { return .next }
            if width >= swipeDistance { return .previous }
            return .none
        }
        guard onCard, !reduceMotion else { return page(abs(predicted) > abs(translation) ? predicted : translation) }
        guard isFlick(translation: translation, predicted: predicted, duration: duration) else { return .rotate }
        // 向きは、見込みが十分なら見込みで、足りなければ動いた向きで
        let direction = abs(predicted) >= flickDistance ? predicted : translation
        return direction < 0 ? .next : .previous
    }
}
