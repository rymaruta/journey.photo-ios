import Foundation

/// この端末から送った写真の寸法（2026-12-28）。
///
/// サーバーの行に `width` と `height` が付くのは、サイトの作り直しが済んでから（`Photo.width`）。それまでの間、投稿した
/// 直後の写真は決まった枠に切られ、投稿の前のプレビュー（寸法あり）と違う形で並んでいた。送った画像の寸法を
/// 覚えておき、寸法の無い行に入れる（`PhotoService` と `PublicGalleryService` の出す所）。
///
/// - 行が寸法を持っていれば、いつもそちらを採る
/// - **画像が違えば入れない**（ほかの端末で差し替えたあとの行に、前の写真の寸法を当てない）。画像はファイル名で見分ける
///   ——公開範囲で置き場所と署名が変わっても同じ写真
/// - 端末には書かない。ログアウト、人の切り替えで捨てる（`PublicGalleryService.setRestrictedLoader`）
final class PhotoSizeLedger: @unchecked Sendable {
    static let shared = PhotoSizeLedger()

    private struct Entry {
        let file: String
        let size: JPEGSize
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    init() {}

    /// 送った画像を覚える。差し替えたら上書き。寸法が読めなかった差し替えでは、前の覚えも消す
    func note(photoId: String, src: String, size: JPEGSize?) {
        lock.lock(); defer { lock.unlock() }
        entries[photoId] = size.map { Entry(file: Self.file(src), size: $0) }
    }

    /// 寸法の無い行に、覚えている寸法を入れる
    func apply(to photo: Photo) -> Photo {
        guard photo.width == nil || photo.height == nil else { return photo }
        lock.lock(); defer { lock.unlock() }
        guard let entry = entries[photo.id], entry.file == Self.file(photo.src) else { return photo }
        var out = photo
        out.width = Double(entry.size.width)
        out.height = Double(entry.size.height)
        return out
    }

    func apply(to photos: [Photo]) -> [Photo] {
        lock.lock()
        let empty = entries.isEmpty
        lock.unlock()
        return empty ? photos : photos.map { apply(to: $0) }
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        entries = [:]
    }

    /// 署名と置き場所を除いた画像のファイル名
    private static func file(_ src: String) -> String {
        let path = src.prefix { $0 != "?" && $0 != "#" }
        return path.split(separator: "/").last.map(String.init) ?? ""
    }
}

/// JPEG の寸法。絵を展開せずに、頭の印だけを読む（送る本体は向きを焼き込んだ JPEG なので、見た目の寸法と同じ）
struct JPEGSize: Equatable {
    let width: Int
    let height: Int

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    /// 読めなければ nil
    init?(jpeg data: Data) {
        let bytes = [UInt8](data.prefix(256 * 1024))
        guard bytes.count > 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else { return nil }
        var i = 2
        while i + 3 < bytes.count {
            guard bytes[i] == 0xFF else { return nil }
            let marker = bytes[i + 1]
            // 詰め物の 0xFF
            if marker == 0xFF { i += 1; continue }
            let length = Int(bytes[i + 2]) << 8 | Int(bytes[i + 3])
            // 寸法の印（SOF0〜15。DHT・JPG・DAC の3つは別の印）
            if (0xC0...0xCF).contains(marker), ![0xC4, 0xC8, 0xCC].contains(marker) {
                guard i + 8 < bytes.count else { return nil }
                height = Int(bytes[i + 5]) << 8 | Int(bytes[i + 6])
                width = Int(bytes[i + 7]) << 8 | Int(bytes[i + 8])
                guard width > 0, height > 0 else { return nil }
                return
            }
            // 画素の始まりまで来たら無い。長さの壊れた印では進めない
            guard marker != 0xDA, length >= 2 else { return nil }
            i += 2 + length
        }
        return nil
    }
}
