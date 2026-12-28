import Foundation

/// 横に送る写真の並びの大きさ。**高さをそろえ、幅は写真の形のまま**（切らない・2026-12-28 owner）。
/// マップの県ごとの写真、探すの「おすすめ」、ホームの「ピックアップ」で同じ決まり
enum PhotoStrip {
    /// 探すの「おすすめ」の高さ
    static let searchHeight: CGFloat = 160
    /// ホームの「ピックアップ」の高さ。幅 375 以上の画面では、横長の写真（16:9）も1枚で収まる
    static let homeHeight: CGFloat = 200
    /// 幅の上限。これより細長い写真だけ左右を切る（1枚が画面からはみ出さないように）
    static let maxWidth: CGFloat = 356

    /// 写真の幅。押せる幅 44 は割らない。縦横比の無い写真は正方形
    static func width(_ aspect: Double?, height: CGFloat) -> CGFloat {
        min(max(height * CGFloat(aspect ?? 1), WebTheme.minTapTarget), maxWidth)
    }
}
