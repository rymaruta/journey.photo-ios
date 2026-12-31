import SwiftUI

/// 写真の格子から開いた詳細へ渡す、広がる動きの元（`PhotoZoom`）。
///
/// - `namespace`: 格子1つにつき1つ（`photoZoomScope`）。同じ写真が別の格子にも在る画面（探すの節など）で取り違えない
/// - `sourceIds`: その格子に並ぶ写真の id。閉じるときに今見ている写真のマスが在るかを引く（`PhotoZoom.returnPhotoId`）。
///   写真まるごとでなく id だけを持つ（環境の値が変わったかを安く比べられるように `Equatable`）
struct PhotoZoomSpace: Sendable, Equatable {
    let namespace: Namespace.ID
    let sourceIds: [String]
}

struct PhotoZoomSpaceKey: EnvironmentKey {
    static let defaultValue: PhotoZoomSpace? = nil
}

extension EnvironmentValues {
    /// 写真の格子の広がる動きの元。**格子（`photoZoomScope`）と、そこから開いた詳細の間だけ**で持つ。
    /// 詳細は中身へ渡さない（近くの写真・撮影地から積む次の詳細が、無い元へ縮まないように・`PhotoDetailView`）
    var photoZoomSpace: PhotoZoomSpace? {
        get { self[PhotoZoomSpaceKey.self] }
        set { self[PhotoZoomSpaceKey.self] = newValue }
    }
}

/// 格子に広がる動きの元を置く（格子1つに1回）。`photos` はその格子に並ぶ写真
private struct PhotoZoomScope: ViewModifier {
    let photos: [Photo]
    @Namespace private var namespace

    func body(content: Content) -> some View {
        content.environment(\.photoZoomSpace, PhotoZoomSpace(namespace: namespace, sourceIds: photos.map(\.id)))
    }
}

extension View {
    /// この格子のマス（`PhotoZoomLink`）から開いた写真の詳細を、マスの場所から広げる（`PhotoZoom`）
    func photoZoomScope(_ photos: [Photo]) -> some View {
        modifier(PhotoZoomScope(photos: photos))
    }
}

/// **写真の格子のマスから写真の詳細を開くリンク**（2026-12-02 owner・`PhotoZoom`）。
///
/// `NavigationLink` の代わりに置く。マスを広がる動きの元にし、詳細へ元（`PhotoZoomSpace`）を渡す。
/// 詳細の側の移り（閉じるときに戻るマス・動きを減らす設定・iOS 17）は `PhotoDetailView` が決める。
/// 格子（`photoZoomScope`）の外に置いたときと iOS 17 では、今までどおりの `NavigationLink`
///
/// 積んだ詳細の寿命はマスに付く。読み直しや並べ替えでマスが動く格子（マイページ、人のページ）は `PhotoZoomButton` で
/// 格子の外から積む
///
/// **元は詳細に手で渡す**（環境の受け継ぎに任せない）。積んだ先がリンクの場所の環境を受け継ぐかに頼らずに済む
struct PhotoZoomLink<Destination: View, Label: View>: View {
    let photo: Photo
    /// マスの角（縮んで戻るときも同じ角で切る）。角の無い格子は 0
    var corner: CGFloat = 0
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let label: () -> Label

    @Environment(\.photoZoomSpace) private var space

    var body: some View {
        NavigationLink {
            destination().environment(\.photoZoomSpace, space)
        } label: {
            label().photoZoomSource(photo.id, in: space?.namespace, corner: corner)
        }
    }
}

/// **押した写真を画面に伝えるマス。** 詳細は格子の外の `boxedDestination` から積む（`ZoomedPhotoPage`）ので、
/// 並べ替えや読み直しでマスが消えても、押したことと開いた詳細が失われない
struct PhotoZoomButton<Label: View>: View {
    let photo: Photo
    /// 押した。渡すのは広がる動きの元（`ZoomedPhotoPage.space`）
    let open: (PhotoZoomSpace?) -> Void
    @ViewBuilder let label: () -> Label

    @Environment(\.photoZoomSpace) private var space

    var body: some View {
        Button { open(space) } label: {
            label().photoZoomSource(photo.id, in: space?.namespace, corner: 0)
        }
    }
}

extension View {
    /// 広がる動きの元にする（iOS 18 から・格子の外では何もしない）
    @ViewBuilder
    fileprivate func photoZoomSource(_ photoId: String, in namespace: Namespace.ID?, corner: CGFloat) -> some View {
        if #available(iOS 18.0, *), let namespace {
            matchedTransitionSource(id: PhotoZoom.sourceID(photoId), in: namespace) { source in
                source.clipShape(RoundedRectangle(cornerRadius: corner))
            }
        } else {
            self
        }
    }

    /// 写真の詳細を、格子のマス（`returnPhotoId` の写真）から広げる・閉じるときにそこへ縮める。
    /// **`enabled` が偽のとき（格子の外・動きを減らす・iOS 17）は今までどおりの積み方**
    @ViewBuilder
    func photoZoomTransition(_ returnPhotoId: String, in space: PhotoZoomSpace?, enabled: Bool) -> some View {
        if #available(iOS 18.0, *), enabled, let space {
            navigationTransition(.zoom(sourceID: PhotoZoom.sourceID(returnPhotoId), in: space.namespace))
        } else {
            self
        }
    }
}
