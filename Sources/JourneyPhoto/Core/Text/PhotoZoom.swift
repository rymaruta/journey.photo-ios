import Foundation

/// **写真の格子から写真の詳細を開く動き**（2026-12-02 owner「写真を開く動きも推奨で」・案の模型「5 写真を開く動き」）。
///
/// 押した写真が格子のその場所から広がって詳細になり、左上の ‹ で閉じても下へ引いて閉じても、元の場所へ縮んで戻る。
/// 作りは iOS 18 の拡大の移り（`matchedTransitionSource` と `navigationTransition(.zoom)`・旅の本棚と同じ）。
/// 部品は `PhotoZoomLink`（格子のマス）と `photoZoomScope`（格子）、詳細の側は `PhotoDetailView` が付ける。
///
/// 画面を持たない決まり（どの id で広がるか・使うか・閉じるときにどこへ戻るか）。単体テストは `PhotoZoomTests`
enum PhotoZoom {

    /// 格子のマスと詳細をつなぐ id。**写真の id から作る**（同じ格子に同じ写真は1つ）
    static func sourceID(_ photoId: String) -> String {
        "photo.zoom.\(photoId)"
    }

    /// 広がる動きを使うか。
    /// - **拡大の移りが使える OS だけ（`canZoom`・iOS 18 から）。** iOS 17 は今までどおりの積み方で、
    ///   詳細の見張り（`DetailPullCatcher.holdsOtherPulls`）も付けない（止める相手の移りが無い）。
    ///   OS の版を見るのは呼ぶ側の1か所（`PhotoDetailView.zoomOn`）
    /// - 格子から開いたときだけ（`hasSource`）。知らせ・DM・近くの写真など、格子の外から開いた詳細は今の動きのまま
    /// - **「視差効果を減らす」の設定では使わない**（広げずに、ふつうの切り替えですぐ開く・人間工学の「必ず」10）
    /// - 投稿の前のプレビュー（`PhotoDetailView(postPreview:)`）は積まない画面なので使わない
    static func isOn(canZoom: Bool, hasSource: Bool, reduceMotion: Bool, postPreview: Bool) -> Bool {
        canZoom && hasSource && !reduceMotion && !postPreview
    }

    /// 広がって開いた詳細で、**移りの「下へ引いて閉じる」を止める指**（`DetailPullCatcher.holdsOtherPulls`）。
    /// 下向きで縦が横より大きい指（画面のどこでも・送りの上に居なくても）。
    /// 横に払う指（端からの戻る・束の写真の送り）と上へ払う指（説明へ送る）は止めない。
    ///
    /// **2026-12-02 判断: 下へ引いて閉じるのは自前の方（`PhotoDetailPull`）だけにする。** 移りの方は画面のどこからでも、
    /// 止めて離した指でも閉じる。自前の決まり（写真の上の指だけ・止めて離した指では閉じない・打っている間は閉じない・
    /// 指に付いて縮む）と UI テスト（`testDetailPullDownGoesBack` など）を保つ。閉じる動き自体は移りがマスへ縮めて戻す
    static func holdsPull(dx: Double, dy: Double) -> Bool {
        PhotoDetailPull.starts(dx: dx, dy: dy, atTop: true)
    }

    /// 見張りが待たせる**指の種類**（`DetailPullCatcher.holdsOtherPulls`）。
    /// - 1本の指: パンだけ（移りの「下へ引いて閉じる」`_UIContentSwipeDismissGestureRecognizer`）
    /// - **2本の指: パンでない指も**（移りの「つまんで閉じる」`_UITransformGestureRecognizer`）。2026-12-02 Mac の回 2102 で数を取った:
    ///   写真をつまむと、つまむと地図（SwiftUI の指 `UIKitResponderGestureRecognizer`）が 6317ms に始まったが、
    ///   移りの `_UITransformGestureRecognizer`（詳細の画面の部品に付いた2本指の指・つまみでもパンでもない型）が 7830ms に始まり、
    ///   8202ms につまむと地図を取り消して詳細を閉じた。見張りはこの指を種類で外していた（`held` が空）
    /// - 端からの戻る・送り（`UIScrollView`）の指は止めない
    /// - **SwiftUI の指は止めない**（つまむと地図・2回押しのいいねは SwiftUI のジェスチャー）
    static func holdsKind(touches: Int, pan: Bool, edgePan: Bool, onScrollView: Bool, swiftUI: Bool) -> Bool {
        guard !edgePan, !onScrollView, !swiftUI else { return false }
        return touches >= 2 || pan
    }

    /// 写真を引く指と見張りが**待たせるほかの指**か（`DetailPullCatcher.holdsOtherPulls`・2026-12-02 確かめ役）。
    /// - 詳細の送りの祖先に付いた指だけ（`aboveDetail`。端からの戻る・送りの指は `holdsKind` で除く）
    /// - **シート（や全画面）で開いた中では、詳細を積んだナビゲーションの中の指だけ**（`insideStack`）。
    ///   シートの「下へ引いて閉じる」はナビゲーションの外（シートの器）に付いている。それまで待たせると、
    ///   写真の外を下へ引いてもシートが下がらなかった（地図のピンのシート・ストーリーの作者のシート）
    /// - **2本の指もナビゲーションの中の指だけ**（`twoFingers`）。窓に付いた OS の指（`_UISystemGestureGateGestureRecognizer` など）は
    ///   待たせない。移りのつまんで閉じる指は詳細の画面の部品に付いている（回 2102 の `ancestors`）
    /// - シートの外の1本の指は今までどおり祖先のどれでも（移りの下へ引いて閉じる指がどこに付くかに頼らない）
    static func holdsOtherPan(aboveDetail: Bool, presented: Bool, insideStack: Bool, twoFingers: Bool = false) -> Bool {
        aboveDetail && ((!presented && !twoFingers) || insideStack)
    }

    /// 閉じるときに戻る格子のマスの写真の id。
    ///
    /// 詳細の中で左右に送れるのは同じ投稿の束だけ（`PhotoDetailView.heroPage`）。
    /// - 今見ている写真が格子に在れば、その写真の場所へ戻る
    /// - 格子に無ければ（束の2枚目以降を格子が1つのマスで見せている・ホームの札など）、開いた写真の場所へ戻る。
    ///   **2026-12-02 判断**: 束の写真は、格子の上では開いた1マスが「その投稿の場所」。ふつうの閉じ方（横へ戻る）に
    ///   替えるより、同じ投稿のマスへ縮む方が「どこへ戻ったか」が分かる。移りの種類を閉じる途中で替えると
    ///   詳細の画面を作り直すことにもなる（打ちかけのコメントが消える）
    static func returnPhotoId(opened: String, current: String, sourceIds: some Sequence<String>) -> String {
        guard current != opened, sourceIds.contains(current) else { return opened }
        return current
    }
}
