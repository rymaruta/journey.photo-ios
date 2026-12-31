import SwiftUI

/// シートの中の写真の一覧（地図のピンの一覧など）を、**その画面が出たとき**にブロック／通報で絞る。
///
/// 🔴 絞らないと、シートの中の詳細で持ち主をブロックして戻っても、その人の行が押せるまま残る（下の地図は閉じたときに落とすだけ）。
/// **見ている最中には絞らない**——押した元の `NavigationLink` が消えると、開いている詳細がその場で閉じる
struct VisiblePhotos<Content: View>: View {
    let photos: [Photo]
    @ViewBuilder let content: ([Photo]) -> Content

    @State private var dropped: ModerationSnapshot?

    /// `content` に渡す写真（写しを取る前は、渡されたまま）
    func shown(hiding dropped: ModerationSnapshot?) -> [Photo] { dropped?.visible(photos) ?? photos }

    var body: some View {
        content(shown(hiding: dropped))
            .frontModeration($dropped)
    }
}
