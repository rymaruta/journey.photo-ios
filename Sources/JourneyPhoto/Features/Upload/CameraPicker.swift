import SwiftUI
import UIKit
// 撮影情報の辞書の鍵（`CFString`）
import ImageIO
import UniformTypeIdentifiers

/// カメラで撮った1枚。**JPEG にするのは受け取った側が画面の処理の外で**（`jpegData()`）。
///
/// 🔴 撮った画像（約1200万画素）を `jpegData(compressionQuality: 1.0)` にすると数百ミリ秒かかる。
/// 以前は撮影の画面の知らせ（主スレッド）の上でしていて、閉じるまで画面が止まっていた
struct CameraCapture: @unchecked Sendable {
    /// カメラが付けた撮影情報（`{Exif}`・`{TIFF}`）。撮影日時・機種を読む（`ImagePreparer.applyingCaptureInfo`）
    let metadata: [CFString: Any]
    /// 撮った時刻（撮影情報に撮影日時が無いときの撮影日）
    let capturedAt: Date
    /// 一緒に投稿する、前に撮った自分の写真（端末の写真の id・`PHAsset.localIdentifier`）。撮った1枚の前に並べる
    /// （「2枚で投稿する」・2026-12-22 `AgainCompareView`）。本体は投稿の画面が読む（`UploadViewModel.accept(capture:)`）
    private(set) var earlierPhotoId: String?
    /// 続けて撮って一緒に残した写真（撮った順・2026-12-22 `BurstChooserView`）。この1枚の後ろに並べる
    private(set) var following: [CameraCapture] = []
    private let encode: () -> Data?

    init(image: UIImage, metadata: [CFString: Any], capturedAt: Date) {
        self.metadata = metadata
        self.capturedAt = capturedAt
        // **ここでは品質を落とさない。** 縮小と再エンコードは
        // `ImagePreparer` の仕事で、二重に潰すと目に見えて汚くなる
        self.encode = { image.jpegData(compressionQuality: 1.0) }
    }

    /// 試験用（模型の `UIImage` は JPEG にできない）
    init(metadata: [CFString: Any], capturedAt: Date, encode: @escaping () -> Data?) {
        self.metadata = metadata
        self.capturedAt = capturedAt
        self.encode = encode
    }

    /// 前に撮った写真と2枚で投稿する形
    func paired(withEarlier id: String) -> CameraCapture {
        var copy = self
        copy.earlierPhotoId = id
        return copy
    }

    /// 続けて撮った残りと一緒に投稿する形
    func followed(by others: [CameraCapture]) -> CameraCapture {
        var copy = self
        copy.following = others
        return copy
    }

    /// JPEG にする。**重いので画面の処理の外で呼ぶ**
    func jpegData() -> Data? { encode() }

    /// カメラの撮影情報（文字列の鍵）を、`ImagePreparer` が読む形（CFString の鍵）にする。
    /// 入れ子の辞書（`{Exif}`・`{TIFF}`）も同じく移す
    static func metadata(from raw: [String: Any]) -> [CFString: Any] {
        var out: [CFString: Any] = [:]
        for (key, value) in raw {
            if let nested = value as? [String: Any] {
                out[key as CFString] = metadata(from: nested)
            } else {
                out[key as CFString] = value
            }
        }
        return out
    }
}

/// その場で撮る。
///
/// **ガイドライン 4.2 の要。** 「Web サイトを包んだだけ」と見なされないため、
/// ネイティブでしかできないことが要る。カメラからの投稿がその本命で、
/// ここで撮った画像は `ImagePreparer` を通って EXIF を落としてから上がる。
/// 撮った原本は端末の写真にも保存する（投稿しなくても残る）。
///
/// `PhotosPicker` と違い、カメラは `UIImagePickerController` が要る
/// （SwiftUI に相当品がない）。
struct CameraPicker: UIViewControllerRepresentable {

    /// 撮れた1枚。閉じただけなら呼ばれない。**JPEG にするのは受け取った側**（画面の処理の外で）
    let onCapture: (CameraCapture) -> Void
    /// 写真アプリに残せなかったときに知らせる画面
    let savePlace: PhotoSaveCenter.Place
    /// 撮れた動画（受け取る側のものになる一時ファイル）。写せなかったら nil。渡したときだけ動画も撮れる（ストーリー）
    let onMovie: ((URL?) -> Void)?

    init(savePlace: PhotoSaveCenter.Place = .camera, onMovie: ((URL?) -> Void)? = nil,
         onCapture: @escaping (CameraCapture) -> Void) {
        self.savePlace = savePlace
        self.onMovie = onMovie
        self.onCapture = onCapture
    }

    @Environment(\.dismiss) private var dismiss

    /// 実機にカメラが無い（シミュレータ）ときは出さない
    static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        if onMovie != nil { Self.allowMovies(controller) }
        controller.cameraCaptureMode = .photo
        controller.delegate = context.coordinator
        return controller
    }

    /// 写真に加えて動画も撮れるようにする。上限で自動で止まる。画質は決めないと粗くなる（既定は中くらい）
    static func allowMovies(_ controller: UIImagePickerController) {
        controller.mediaTypes = [UTType.image.identifier, UTType.movie.identifier]
        controller.videoMaximumDuration = StoryVideoRules.maxSeconds
        controller.videoQuality = .typeHigh
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(savePlace: savePlace, photos: .shared, onMovie: onMovie, onCapture: onCapture, dismiss: { dismiss() })
    }

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {

        private let onCapture: (CameraCapture) -> Void
        private let dismiss: () -> Void

        private let savePlace: PhotoSaveCenter.Place
        private let onMovie: ((URL?) -> Void)?
        private let photos: PhotoSaveCenter

        init(savePlace: PhotoSaveCenter.Place, photos: PhotoSaveCenter, onMovie: ((URL?) -> Void)? = nil,
             onCapture: @escaping (CameraCapture) -> Void, dismiss: @escaping () -> Void) {
            self.savePlace = savePlace
            self.photos = photos
            self.onMovie = onMovie
            self.onCapture = onCapture
            self.dismiss = dismiss
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            defer { dismiss() }
            guard let image = info[.originalImage] as? UIImage else {
                if let onMovie { acceptMovie(info[.mediaURL] as? URL, onMovie) }
                return
            }
            // 🔴 **撮った写真は端末にも残す。** この画面のカメラは写真アプリに
            // 保存しないので、投稿せずに閉じる・投稿に失敗して諦めると、撮った
            // 写真がどこにも残らなかった（`NSPhotoLibraryAddUsageDescription` は
            // このために宣言してある）。断られていたら1回だけ知らせる（`PhotoSaveCenter`・出すのは投稿の画面など）。
            // **`[String: Any]` で受ける**（`NSDictionary` から CFString の鍵の辞書へ直に変えると
            // 失敗しうる）。鍵は同じ文字列なので、読む側の形（CFString の鍵）へは1つずつ移す
            let raw = info[.mediaMetadata] as? [String: Any] ?? [:]
            let capture = CameraCapture(image: image, metadata: CameraCapture.metadata(from: raw), capturedAt: Date())
            Task { [photos, savePlace] in
                // JPEG にするのは画面の処理の外で
                guard let data = await Task.detached(priority: .utility, operation: { capture.jpegData() }).value else { return }
                await photos.save([.photo(data)], from: savePlace, automatic: true)
            }
            onCapture(capture)
        }

        /// 動画も、写真と同じく端末に残す。標準の画面のファイルは閉じると消えるので、先に自分の一時ファイルへ移す
        private func acceptMovie(_ url: URL?, _ onMovie: (URL?) -> Void) {
            let kept = url.flatMap(StoryVideoPipeline.takeRecorded)
            if let kept {
                let copy = PhotoSaveCenter.ownCopy(of: kept)
                Task { [photos, savePlace] in await photos.save([.video(copy)], from: savePlace, automatic: true) }
            }
            onMovie(kept)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            dismiss()
        }
    }
}
