import SwiftUI
import UIKit

/// 画面写真の試験だけ: 端末の写真の代わりに、同梱の見本の絵で旅を作る（`PreviewSession.develop`・Debug のみ）。
/// ①現像の札と画面・②「1年前」の輪と閲覧を撮るのに使う。Release では旅を作らない（`trips` は空）
enum DevelopPreview {

    static let idPrefix = "preview-develop:"

    /// 見本の絵（構図の見本）
    private static let assets = [
        "composition-ai-goldenSpiral", "composition-ai-horizon", "composition-ai-diagonals",
        "composition-ai-frameWithin", "composition-ai-negativeSpace", "composition-ai-radial",
        "composition-ai-lShape", "composition-ai-halves", "composition-ai-cCurve", "composition-ai-armature",
        "composition-ai-hinomaru", "composition-ai-grid4",
    ]

    static func isSample(_ id: String) -> Bool { id.hasPrefix(idPrefix) }

    /// 見本の1枚の絵
    static func image(for id: String) -> UIImage? {
        guard isSample(id) else { return nil }
        return UIImage(named: assetName(id))
    }

    /// 見本の絵の名前。同じ絵を何枚も並べる見本（`PreviewSession.developSimilar`）は、名前の後ろに「~2」と付く
    private static func assetName(_ id: String) -> String {
        String(id.dropFirst(idPrefix.count).prefix { $0 != "~" })
    }

    /// 見本の「似た写真」（同じ絵どうしを1つの組にする。端末の読み取りは通さない）
    static func similarReading(_ shots: [LibraryShot]) -> SimilarShots.Reading {
        SimilarShots.Reading(groups: SimilarShots.groups(shots) { assetName($0) == assetName($1) ? 0 : nil })
    }

    /// 見本の1枚の本体（投稿の画面に渡す形・`DevelopPhotos.prepare`）。見本でなければ nil
    static func sampleData(for id: String) -> Data? {
        image(for: id)?.jpegData(compressionQuality: 0.9)
    }

    /// 続けて撮る見本の `n` 枚目（`PreviewSession.burst`）
    static func burstShot(_ n: Int) -> ComposeShot? {
        sampleData(for: idPrefix + assets[n % assets.count]).map { ComposeShot(data: $0, metadata: [:], capturedAt: Date()) }
    }

    /// 見本の旅（帰ってきたばかりの3日の旅と、1年前の今日の旅）。見本でなければ空
    static func trips(now: Date = Date()) -> [LibraryTrip] {
        guard PreviewSession.develop, !PreviewSession.developToday else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let today = calendar.startOfDay(for: now)
        // 帰ってきた旅: 3日前に始まり2日前に終わった（金沢のあたり）
        let recentStart = calendar.date(byAdding: .day, value: -4, to: today) ?? today
        let recent = PreviewSession.developSimilar ? makeSimilar(start: recentStart, calendar: calendar) : make(
            start: recentStart, days: 3, perDay: 4, lat: 36.56, lng: 136.65, offset: 0, lost: 2, calendar: calendar)
        // 1年前の今日を含む旅（2日目が今日の1年前）
        let yearAgoDay = calendar.date(byAdding: .year, value: -1, to: today) ?? today
        let old = make(start: calendar.date(byAdding: .day, value: -1, to: yearAgoDay) ?? yearAgoDay, days: 3,
                       perDay: 3, lat: 24.33, lng: 124.09, offset: 4, calendar: calendar)
        return [recent, old]
    }

    /// 今日撮った写真の見本（`PreviewSession.developToday`）。家（東京）の近くで朝から6枚、うち1枚は位置なし。見本でなければ空
    static func todayShots(now: Date = Date()) -> [LibraryShot] {
        guard PreviewSession.developToday else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let start = calendar.startOfDay(for: now).addingTimeInterval(8 * 3600)
        return (0..<6).map { k in
            let date = start.addingTimeInterval(Double(k) * 20 * 60)
            let located = k != 3
            return LibraryShot(id: "\(idPrefix)\(assets[k % assets.count])", date: date,
                               lat: located ? 35.68 + Double(k) * 0.001 : nil,
                               lng: located ? 139.76 + Double(k) * 0.001 : nil)
        }
    }

    /// 見本の地名（旅の id → 地名）
    static func names(now: Date = Date()) -> [String: String] {
        let made = trips(now: now)
        guard made.count == 2 else { return [:] }
        return [made[0].id: "金沢市", made[1].id: "竹富町"]
    }

    /// `lost` は位置の無い1枚の番号（場所の分からない写真の見本）
    private static func make(start: Date, days: Int, perDay: Int, lat: Double, lng: Double, offset: Int, lost: Int? = nil,
                             calendar: Calendar) -> LibraryTrip {
        var shots: [LibraryShot] = []
        for d in 0..<days {
            for k in 0..<perDay {
                let hours = d * perDay + k == lost ? Double(k - 1) * 2 + 0.2 : Double(k) * 2
                let date = start.addingTimeInterval(Double(d) * 86_400 + (9 + hours) * 3600)
                let asset = assets[(offset + d * perDay + k) % assets.count]
                // 位置の無い1枚は、前の1枚のすぐあと（「たぶん 〇〇の近く」が出る近さ）に撮ったことにする
                let isLost = d * perDay + k == lost
                shots.append(LibraryShot(id: "\(idPrefix)\(asset)", date: date,
                                         lat: isLost ? nil : lat + Double(d) * 0.05, lng: isLost ? nil : lng + Double(k) * 0.01))
            }
        }
        return trip(shots, start: start, calendar: calendar)
    }

    /// 似た写真の束の見本（板 Trv6New と同じ 4・3・1・5・2・3・2 枚の20枚。同じ絵を3秒おきに）
    private static func makeSimilar(start: Date, calendar: Calendar) -> LibraryTrip {
        var shots: [LibraryShot] = []
        for (n, count) in [4, 3, 1, 5, 2, 3, 2].enumerated() {
            let taken = start.addingTimeInterval(Double(n / 3) * 86_400 + 9 * 3600 + Double(n % 3) * 2 * 3600)
            for k in 0..<count {
                shots.append(LibraryShot(id: "\(idPrefix)\(assets[n])~\(k + 1)", date: taken.addingTimeInterval(Double(k) * 3),
                                         lat: 36.56 + Double(n / 3) * 0.05, lng: 136.65 + Double(n % 3) * 0.01))
            }
        }
        return trip(shots, start: start, calendar: calendar)
    }

    private static func trip(_ shots: [LibraryShot], start: Date, calendar: Calendar) -> LibraryTrip {
        // 見本の id は絵の名前なので、同じ絵が2つの旅に出ても重ならないよう日時で決める旅の id を付ける
        let found = LibraryTrips.find(shots, home: (lat: 35.68, lng: 139.76), timeZone: calendar.timeZone)
        return found.first ?? LibraryTrip(id: "preview", shots: shots, start: start, end: start, days: [],
                                          center: nil, timeZone: calendar.timeZone)
    }
}

/// 端末の写真の1枚（①現像のコマ・②の閲覧）。**読めなかったら `onFailed`**（章: 読めない写真は飛ばす）。
/// 読み込み中は読み込み中の地（surface-4）。見本の id は同梱の絵（`DevelopPreview`）
struct LibraryShotImage: View {

    let id: String
    /// 読む縮小の一辺（pt）
    let side: CGFloat
    var onFailed: () -> Void = {}
    /// 読めた（②の閲覧は読めるまで進みを止める・2026-11-12 札 #543）
    var onLoaded: () -> Void = {}
    /// 読み込み中に地の上に出す字（②の閲覧の「写真を読み込んでいます」。iCloud の本体を落としている間）。nil なら地だけ
    var loadingText: String?
    /// `.fit` なら写真を切らずに全部見せる（似た写真の見くらべ・`SimilarShotsCompareView`。地の色は敷かない）
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        (contentMode == .fit ? Color.clear : WebTheme.surface4)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
                } else if let loadingText, !failed {
                    Text(loadingText)
                        .font(JPFont.body)
                        .foregroundStyle(WebTheme.muted2)
                        .accessibilityIdentifier("libraryShot.loading")
                }
            }
            .clipped()
            .task(id: id) {
                image = nil
                failed = false
                if let sample = DevelopPreview.image(for: id) {
                    image = sample
                    onLoaded()
                    return
                }
                let loaded = await LibraryThumbnails.shared.image(for: id, pixels: side * 3)
                if Task.isCancelled { return }
                if let loaded {
                    image = loaded
                    onLoaded()
                } else {
                    failed = true
                    onFailed()
                }
            }
    }
}
