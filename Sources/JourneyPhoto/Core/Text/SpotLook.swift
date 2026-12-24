import Foundation

/// 観光スポットの頁の「下見」（`SpotLookView`・2026-12-22）の決まりと言葉。画面を持たない・単体テスト用。
///
/// 空から見た立体の地図が、その場所のまわりをゆっくり1周する。指で触ったら止まり、あとは自分で動かせる。
/// Apple のマップに地上の写真がある所だけ「空から | 地上から」を出す
enum SpotLook {

    // MARK: - 見る所

    /// 見る真ん中と広さ
    struct Target: Equatable, Sendable {
        let coords: Photo.Coords
        /// 真ん中から見せたい所までの長さ（m）
        let radius: Double
        /// 名前で探し直せた地点か。false なら索引の座標（約1km に丸めてある）のまま
        let exact: Bool
    }

    /// 索引の座標だけで開いた形。丸めた分だけ場所が外れているので、その分を入れて広く見せる
    static func roughTarget(coords: Photo.Coords, category: String?) -> Target {
        Target(coords: coords, radius: max(radius(category: category), roughRadius), exact: false)
    }

    /// 名前で探し直せた地点の形。`measured` は Apple の地点が持つ広さ（m）。種類の広さより大きいときだけ使う
    static func foundTarget(coords: Photo.Coords, category: String?, measured: Double?) -> Target {
        Target(coords: coords, radius: max(radius(category: category), measured ?? 0), exact: true)
    }

    /// 約1km に丸めた座標のずれを覆う広さ（m）
    static let roughRadius: Double = 800

    /// 場所の種類（索引の `category`）ごとの広さ（m）。知らない種類は建物1つ分
    static func radius(category: String?) -> Double {
        switch (category ?? "").trimmingCharacters(in: .whitespacesAndNewlines) {
        case "山岳", "火山", "島", "高原": return 1_600
        case "湖沼", "湖", "湿原", "草原", "森林", "峡谷", "渓谷": return 900
        case "海岸", "岬", "棚田", "農村", "町並み", "街並み", "温泉", "公園", "遊園地", "動物園", "渓流", "運河": return 400
        default: return 180
        }
    }

    // MARK: - 見下ろし方

    /// 傾き（度・0 が真上から）。奥行きが分かり、手前の建物に隠れすぎない角度
    static let pitch: Double = 60
    /// 近づきすぎない（建物の屋根だけにならない）・離れすぎない（場所が分からなくならない）長さ（m）
    static let distanceRange: ClosedRange<Double> = 700...8_000

    /// 場所の広さから、見ている所までの長さ（m）。広い所ほど高く離れて、全体が画面に入る
    static func distance(radius: Double) -> Double {
        guard radius.isFinite else { return distanceRange.upperBound }
        return min(max(radius * 4, distanceRange.lowerBound), distanceRange.upperBound)
    }

    // MARK: - 回し方

    /// 1周にかける時間（秒）。1秒に6度
    static let turnSeconds: Double = 60
    /// 場所が決まってから回し始めるまで（秒）。地図が真ん中へ寄り終わるのを待つ
    static let settleSeconds: Double = 1.5

    /// 回し始めてから `seconds` 秒後の向き（度）。**1周で止まる**（回り続けて電池を使わない）。
    /// 360 で折り返さない——折り返すと、途中をつなぐ動きが逆に回る
    static func heading(after seconds: Double, from start: Double) -> Double {
        start + 360 * min(max(seconds / turnSeconds, 0), 1)
    }

    /// 自動で回すか。場所が決まるまで・指で触ったあと・「動きを減らす」の人・省電力のときは回さない
    static func spins(settled: Bool, touched: Bool, reduceMotion: Bool, lowPower: Bool) -> Bool {
        settled && !touched && !reduceMotion && !lowPower
    }

    /// UI テストでは回さない（`XCUIApplication.jp()` が付ける。動き続ける画面は落ち着くのを待てず、絵も毎回変わる）
    static let stillArgument = "-JPNoSpotLookSpin"

    static func isStill(arguments: [String]) -> Bool { arguments.contains(stillArgument) }

    // MARK: - 出し分け

    /// 地上の写真を探すか。**丸めた座標では探さない**（近くの関係ない道の写真を、その場所の景色として見せない）
    static func asksGround(_ target: Target) -> Bool { target.exact }

    /// 地図を出すか。圏外で開いたら案内を出し、一度つながったら途中で切れても出したままにする
    static func showsMap(offline: Bool, opened: Bool) -> Bool { opened || !offline }

    /// 「空から | 地上から」
    enum Side: String, CaseIterable, Identifiable, Hashable {
        case sky, ground

        var id: String { rawValue }

        var label: String {
            switch self {
            case .sky: return L("空から", "From above")
            case .ground: return L("地上から", "From the ground")
            }
        }

        /// 名前の下の1行（何をすれば見わたせるか）
        var hint: String {
            switch self {
            case .sky: return L("指で回すと、まわりを見わたせます", "Turn it with your fingers to look around")
            case .ground: return L("画面を押すと、まわりを見わたせます", "Tap the view to look around")
            }
        }
    }

    // MARK: - 言葉

    static var entryTitle: String { L("下見", "Look around") }
    static func entrySpoken(name: String) -> String { L("\(name)の下見", "Look around \(name)") }
    static var entryHint: String { L("空から見た立体の地図を開きます", "Opens a 3D map from above") }
    static var switchLabel: String { L("見る向き", "View") }
    static func skySpoken(name: String) -> String { L("空から見た\(name)の地図", "Map of \(name) from above") }
    static func groundSpoken(name: String) -> String { L("地上から見た\(name)", "\(name) from the ground") }
    static var offlineMessage: String { L("電波のある所に移ると、地図が出ます", "You can see this where you have a signal") }
}
