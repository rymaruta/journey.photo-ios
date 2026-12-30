import Foundation

/// 一時フォルダに残った、前の起動の写真と動画を片づける。
///
/// 画面が閉じるときに自分の分は消すが（`StoryVideoTempHolder`・`PhotoEditSources`）、アプリが途中で終わると残り、
/// 旅の動画（`TripReelRenderer`）は共有のあとも残る。OS がいつ一時フォルダを空けるかは決まっておらず、
/// 動画は1本で数百 MB になる。
///
/// **消すのは、最後に書かれてから1日以上たった物だけ。** 送信中・下書きが指すファイルはここに無い
/// （ストーリーの送信待ちは `story-uploads`、写真の送信は `photo-transfers`、下書きの画像は Application Support に写してある）。
/// 起動の後に1回だけ、画面の処理の外で走る
enum TempFileSweep {

    static let maxAge: TimeInterval = 24 * 3600

    /// 一時フォルダのうち、片づける物の候補（名前の頭が合うファイルと、編集の元の置き場の中身）
    static func candidates(in directory: URL) -> [URL] {
        func files(_ folder: URL) -> [URL] {
            (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        }
        let top = files(directory).filter { url in
            let name = url.lastPathComponent
            return name.hasPrefix(StoryVideoPipeline.temporaryPrefix) || name.hasPrefix(PhotoSaveCenter.copyPrefix)
                || (name.hasPrefix(TripReelRenderer.temporaryPrefix) && name.hasSuffix(".mp4"))
        }
        return top + files(directory.appendingPathComponent(PhotoEditSources.folderName, isDirectory: true))
    }

    /// - Returns: 消した数
    @discardableResult
    static func run(in directory: URL = FileManager.default.temporaryDirectory, now: Date = Date()) -> Int {
        var removed = 0
        for url in candidates(in: directory) {
            // 時刻を読めない物は触らない
            guard let changed = lastChange(of: url), now.timeIntervalSince(changed) >= maxAge else { continue }
            if (try? FileManager.default.removeItem(at: url)) != nil { removed += 1 }
        }
        return removed
    }

    /// やめた機能が端末に残した設定（続けて撮れることを一度だけ伝えた印・2026-12-30 にやめた）
    static let retiredSettings = ["composeGuide.burstHintShown"]

    static func forgetRetiredSettings(_ defaults: UserDefaults = .standard) {
        for key in retiredSettings { defaults.removeObject(forKey: key) }
    }

    /// 最後にファイルが作られた・書かれた時刻。**更新日ではなく `st_ctime` を見る**——写真ライブラリの動画を写すと
    /// 更新日と作成日は元の動画のまま（何年も前）で、選んだばかりの動画まで古く見える
    static func lastChange(of url: URL) -> Date? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        #if canImport(Darwin)
        return Date(timeIntervalSince1970: TimeInterval(info.st_ctimespec.tv_sec))
        #else
        return Date(timeIntervalSince1970: TimeInterval(info.st_ctim.tv_sec))
        #endif
    }
}
