import Foundation
import MapKit

/// 「下見」の「地上から」に使う、Apple のマップの地上の写真を探す（2026-12-22）。
///
/// 無い・返らない・取り消された（画面を閉じた）ときは nil で、画面は切り替えを出さない
@MainActor
enum SpotLookAround {

    /// 待つ上限（秒）。過ぎたら「無い」と同じ扱いにする
    static let timeout: Double = 5

    /// 探した答えを、探した仕事から画面へ1回だけ渡す包み（`SpotDirections.Found` と同じ理由）
    struct Found: @unchecked Sendable {
        let scene: MKLookAroundScene
    }

    static func scene(at coords: Photo.Coords) async -> Found? {
        // 2026-12-22 判断（Swift 6）: 問い合わせは Sendable と書かれていない。始めるのは1回だけで、
        // ほかから触るのは取り消しだけなので、確かめを外す
        nonisolated(unsafe) let request = MKLookAroundSceneRequest(
            coordinate: CLLocationCoordinate2D(latitude: coords.lat, longitude: coords.lng))
        let found = await AsyncTimeout.firstWithin(seconds: timeout) { () async -> Found? in
            guard let scene = try? await request.scene else { return nil }
            return Found(scene: scene)
        }
        // 時間切れ・画面を閉じたときに、残った問い合わせを止める（答えが来たあとなら何も起きない）
        if found == nil { request.cancel() }
        return found
    }
}
