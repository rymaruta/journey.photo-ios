import Foundation

/// 共有の拡張が置いた写真を、本体が受け取る係（決まりは `ShareHandoff`・2026-12-21・デザインの板の頁12 案9）。
///
/// 前面に来るたびに `takeNewest` を1回呼ぶ。一番新しい1回分だけを開き、ほかの回（古い、書きかけ、読めない）は消す。
/// 開いた回のフォルダも、写真を読み終えたら `finish` で消す（写真を置き場に残さない）
enum ShareInbox {

    /// 受け取った1回分
    struct Taken: Equatable {
        /// 1回分のフォルダ（読み終えたら消す）
        var batch: URL
        /// 開く写真（共有された順・上限まで）
        var files: [URL]
        var plan: ShareHandoff.Plan
    }

    /// 置き場。App Group の権限が無いあいだ（今・札 #868）は nil で、受け取りは何もしない
    static var root: URL? {
        #if os(iOS)
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: ShareHandoff.appGroup)?
            .appendingPathComponent(ShareHandoff.folderName, isDirectory: true)
        #else
        nil
        #endif
    }

    /// 一番新しい1回分を取る。**それ以外の回はここで消す**（並びの無い書きかけは、古くなってから消す）。
    /// 開ける写真が1枚も無い回も消して nil
    static func takeNewest(in root: URL, now: Date = Date(), fileManager fm: FileManager = .default) -> Taken? {
        guard let names = try? fm.contentsOfDirectory(atPath: root.path) else { return nil }
        var newest: (batch: URL, manifest: ShareHandoff.Manifest)?
        for name in names.sorted() where ShareHandoff.isSafeFileName(name) {
            let batch = root.appendingPathComponent(name, isDirectory: true)
            guard let data = fm.contents(atPath: batch.appendingPathComponent(ShareHandoff.manifestName).path),
                  let manifest = ShareHandoff.decode(data) else {
                // 書きかけ（拡張がまだ並びを書いていない）は、古くなるまで残す
                if ShareHandoff.isAbandoned(batchName: name, now: now) { try? fm.removeItem(at: batch) }
                continue
            }
            if ShareHandoff.isStale(manifest, now: now) {
                try? fm.removeItem(at: batch)
                continue
            }
            if let current = newest {
                if manifest.createdAt >= current.manifest.createdAt {
                    try? fm.removeItem(at: current.batch)
                    newest = (batch, manifest)
                } else {
                    try? fm.removeItem(at: batch)
                }
            } else {
                newest = (batch, manifest)
            }
        }
        guard let newest else { return nil }
        let plan = ShareHandoff.plan(newest.manifest)
        let files = plan.files
            .map { newest.batch.appendingPathComponent($0) }
            .filter { fm.fileExists(atPath: $0.path) }
        guard !files.isEmpty else {
            try? fm.removeItem(at: newest.batch)
            return nil
        }
        return Taken(batch: newest.batch, files: files, plan: plan)
    }

    /// 読み終えた1回分を消す
    static func finish(_ taken: Taken, fileManager fm: FileManager = .default) {
        try? fm.removeItem(at: taken.batch)
    }
}

/// 共有の拡張から来た写真で、今の投稿の画面を開く（前面に来たとき `RootView` が呼ぶ）。
/// 写真は本体の今の手順で整える（縮める、撮影情報を落とす、撮影日と約1kmに丸めた座標と地名の手がかりは残す・`ImagePreparer`）。
/// 撮影地の名前を引く、題の候補を出す、ログインしていなければ案内を出すのは、投稿の画面の今の流れ（`UploadView`）
@MainActor
enum ShareInboxOpener {

    /// 読んでいる間にもう一度前面に来ても、同じ回を2度開かない
    private static var opening = false

    static func openIfAny(root: URL? = ShareInbox.root, router: TabRouter = .shared) {
        guard !opening, let root else { return }
        opening = true
        Task {
            defer { opening = false }
            let photos = await Task.detached(priority: .userInitiated) { () -> [ImagePreparer.Prepared] in
                guard let taken = ShareInbox.takeNewest(in: root) else { return [] }
                defer { ShareInbox.finish(taken) }
                return taken.files.compactMap { url in
                    guard let data = try? Data(contentsOf: url) else { return nil }
                    return try? ImagePreparer.prepare(data: data, fileName: url.lastPathComponent, withThumbnail: true)
                }
            }.value
            guard !photos.isEmpty else { return }
            // 公開範囲はふだんの投稿と同じく「全体に公開」で始める（投稿の画面で変えられる）
            router.openDevelopUpload(photos, published: ShareHandoff.startsPublic)
        }
    }
}
