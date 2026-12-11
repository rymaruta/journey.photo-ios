import Foundation

/// 大きな文字（設定の「さらに大きな文字」＝アクセシビリティの大きさ）のときの並べ方（案8・2026-12-11）。
///
/// 板「P120LargeText」: いちばん大きな文字でも、名前と撮影地は**2行で折り返して「…」で切らない**。
/// 操作の行は1行に収まらなければ縦に積む（写真の詳細の `socialBar` は `ViewThatFits` で2段）。
enum LargeTextLayout {

    /// 名前・撮影地の行数。ふだんは1行（板どおり）、大きな文字では2行
    static func nameLines(isAccessibilitySize: Bool) -> Int {
        isAccessibilitySize ? 2 : 1
    }
}
