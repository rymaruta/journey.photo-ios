import Foundation
import UIKit

/// メダルの絵を名前（`medal-castle-3`）で読む。
///
/// 2026-12-22 判断: 段のあるメダル77枚は、資産目録ではなく `Resources/Medals` の WebP（780px・合わせて 5.3MB）で持つ。
/// 資産目録に入れると Xcode が1枚 約165KB の HEVC に作り直し（1.5.x の Archive で測った値）、77枚では 約10MB になる。
/// 初期ユーザー・サポーター・続けた年・季節の章は今までどおり資産目録から読む。
///
/// `UIImage(named:)` と違い、ファイルから読んだ絵は系統が覚えないので、ここで覚える。
/// **SwiftUI を読まない**（`MedalTextures` と同じ理由）
enum MedalArt {

    static func image(_ name: String) -> UIImage? {
        if let hit = cache.object(forKey: name as NSString) { return hit.image }
        guard let url = Bundle.main.url(forResource: name, withExtension: "webp"),
              let data = try? Data(contentsOf: url), let made = UIImage(data: data) else { return UIImage(named: name) }
        cache.setObject(NameBadgeRaster.Box(made), forKey: name as NSString)
        return made
    }

    // `NameBadgeRaster.cache` と同じ判断（NSCache は複数のスレッドから使ってよい）
    nonisolated(unsafe) private static let cache: NSCache<NSString, NameBadgeRaster.Box> = {
        let cache = NSCache<NSString, NameBadgeRaster.Box>()
        // 棚と名前の横は縮めた絵（`NameBadgeRaster`）を使う。大きいまま持つのは、手に取った1枚とトランクの数枚だけ
        cache.countLimit = 8
        return cache
    }()
}
