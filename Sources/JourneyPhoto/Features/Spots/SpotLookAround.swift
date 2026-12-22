import Foundation
import MapKit

/// 「下見」の「地上から」に使う、Apple のマップの地上の写真を探す（2026-12-22）。
///
/// 無い・返らない・取り消された（画面を閉じた）ときは nil で、画面は切り替えを出さない
enum SpotLookAround {

    /// 待つ上限（秒）。過ぎたら「無い」と同じ扱いにする
    static let timeout: Double = 5

    /// 探した答えを、探した仕事から画面へ1回だけ渡す包み（`SpotDirections.Found` と同じ理由）
    struct Found: @unchecked Sendable {
        let scene: MKLookAroundScene
    }

    @MainActor
    static func scene(at coords: Photo.Coords) async -> Found? {
        await AsyncTimeout.firstWithin(seconds: timeout) { await search(at: coords) }
    }

    /// 問い合わせと答えは Sendable でないので、作る、待つ、包むを1つの所で済ませる（Swift 6）
    nonisolated private static func search(at coords: Photo.Coords) async -> Found? {
        let request = MKLookAroundSceneRequest(
            coordinate: CLLocationCoordinate2D(latitude: coords.lat, longitude: coords.lng))
        guard let scene = try? await request.scene else { return nil }
        return Found(scene: scene)
    }
}
