import Foundation

/// ホームの新しい投稿・はじめての投稿・今週のお題の参加の**見本**（UI テストだけ・`PreviewSession.snsLoopSample`・札 #537）。
///
/// 公開一覧のいちばん新しい3枚を、端末の中だけで次のように書き替える（サーバーには何も送らない）:
/// 1. 6 時間前・今週のお題のタグ・見本の持ち主（この人の公開の写真はこれだけ）→ **はじめての投稿**・新しい投稿・参加
/// 2. 30 時間前・今週のお題のタグ → 新しい投稿・参加
/// 3. 50 時間前 → 新しい投稿
/// 投稿日は今週の月曜0時より前にしない（月曜に撮ると先週になり、参加の行が出ない）。
/// 写真は読んだ欄から作り直す（`Photo` は読むだけの型なので、見本に要る欄だけを JSON から読み直す）
enum PreviewSNSLoopSample {

    /// 見本の持ち主（はじめての投稿の人）
    static let firstPosterId = "preview-first-poster"

    static func stamp(_ photos: [Photo], now: Date = Date()) -> [Photo] {
        #if DEBUG
        let newest = Array(GallerySort.new.apply(photos).prefix(3))
        guard !newest.isEmpty else { return photos }
        let theme = WeeklyTheme.current(now)
        let weekStart = WeeklyTheme.weekRange(now)?.lowerBound ?? now
        let plans: [(hours: Double, joins: Bool, owner: String?)] = [(6, true, firstPosterId), (30, true, nil), (50, false, nil)]
        var replaced: [String: Photo] = [:]
        for (photo, plan) in zip(newest, plans) {
            let at = max(now.addingTimeInterval(-plan.hours * 3_600), weekStart.addingTimeInterval(60))
            if let made = remade(photo, createdAt: at, addTag: plan.joins ? theme.tag : nil, owner: plan.owner) {
                replaced[photo.id] = made
            }
        }
        lastReplaced = replaced
        return photos.map { replaced[$0.id] ?? $0 }
        #else
        return photos
        #endif
    }

    /// 新着のページ（`GET /feed`）にも、全件で書き替えた同じ写真を当てる（札 #595 の1本の並びは全件と新着を混ぜるので、
    /// 片方だけ書き替えると同じ写真が2つの姿で並ぶ）。全件をまだ読んでいなければ何もしない（読んだときに当て直す）
    static func restamp(_ photos: [Photo]) -> [Photo] {
        #if DEBUG
        guard !lastReplaced.isEmpty else { return photos }
        return photos.map { lastReplaced[$0.id] ?? $0 }
        #else
        return photos
        #endif
    }

    #if DEBUG
    /// 最後に書き替えた写真（id → 見本）。UI テストの1回の起動の中だけで使う
    nonisolated(unsafe) private static var lastReplaced: [String: Photo] = [:]

    /// 写真を見本の投稿日で作り直す（撮影日 `date` は持たせない＝日は投稿日で数える）。旅の本棚の見本（`PreviewTripShelf`）も使う。
    /// `keepsLocation` が偽なら撮影地を落とす（撮影地の無い一冊の見本・札 #859）。
    /// `taken` を渡すと、その撮影地と撮影日時に置き直す（たどった場所の線をなぞる一冊の見本・2026-12-22）
    static func remade(_ photo: Photo, createdAt: Date, addTag: String?, owner: String?, keepsLocation: Bool = true,
                       taken: (place: String, stamp: String)? = nil) -> Photo? {
        var fields: [String: Any] = ["id": photo.id, "src": photo.src, "createdAt": ServerDate.string(createdAt, fractionalSeconds: true)]
        let optional: [String: Any?] = [
            "thumbSrc": photo.thumbSrc, "src256": photo.src256, "thumbAvif": photo.thumbAvif, "thumbSm": photo.thumbSm,
            "thumbSmAvif": photo.thumbSmAvif, "srcAvif": photo.srcAvif, "dominantColor": photo.dominantColor,
            "category": photo.category, "location": taken?.place ?? (keepsLocation ? photo.location : nil),
            "date": taken.map { String($0.stamp.prefix(10)) }, "exif": taken.map { ["dateTimeOriginal": $0.stamp] },
            "published": photo.published, "likes": photo.likes,
            "displayName": photo.displayName, "width": photo.width, "height": photo.height,
            "userId": owner ?? photo.userId, "uploadedBy": owner == nil ? photo.uploadedBy : nil,
            "tags": (photo.tags ?? []) + [addTag].compactMap { $0 },
        ]
        for (key, value) in optional { if let value { fields[key] = value } }
        guard JSONSerialization.isValidJSONObject(fields),
              let data = try? JSONSerialization.data(withJSONObject: fields) else { return nil }
        return try? JSONDecoder.api.decode(Photo.self, from: data)
    }
    #endif
}
