import Foundation

/// UI テストで旅の記録の本棚（札 #714）を決まった中身で撮る（Debug のみ）。`-JPPreviewTripShelf empty|many|spread|states|others|lots|trace`。
///
/// - `empty`: 旅が無いとき（投稿の旅も端末の旅も出さない）。旅が無いときの1行と、頭の荷札の列を撮る
/// - `many`: 旅が増えたとき。見本の利用者の写真から、3年に分けた14冊を作る（背の厚さ・高さ・段の折り返しを撮る）
/// - `spread`: `many` と同じ棚で、離して開くと最初の見開きで止める（一冊の頁へ移らない・2026-12-08 写真集の棚の見開きを撮る）
/// - `states`: 開いた一冊の状態を撮る4冊（長い題・撮影地なし・ふつう・自分だけ。札 #859）
/// - `others`: `states` と同じ4冊を、人の棚として開く（持ち主の行・前と次の一冊は公開している一冊だけ。札 #859）
/// - `lots`: 80冊（16年に分けた、画面の外まで続く棚）。背の絵の控えの上限（60冊）より多い。見えている段だけ組むか、
///   控えが上限で止まるかを数で見る（2026-12-09）
/// - `trace`: たどった場所が4つある1冊（撮影地と撮影日時も見本）。線を指でなぞって写真をめくる（2026-12-22）
///
/// 入っている見本の利用者のときだけ効く。Release では必ず効かない（中身はそのまま）
extension PreviewSession {

    static let tripShelfKey = "JPPreviewTripShelf"

    static var tripShelfMode: String? {
        #if DEBUG
        guard userId != nil else { return nil }
        return UserDefaults.standard.string(forKey: tripShelfKey)?.lowercased()
        #else
        return nil
        #endif
    }

    /// 端末の旅を棚に出さない（見本の「旅が無いとき」）
    static var hidesDeviceTrips: Bool { tripShelfMode == "empty" }

    /// 本棚が出た直後の主の糸の重さを分けて測るための切り替え（`-JPPreviewShelfCost nogroup|noart`・Debug のみ・Mac run 2239）。
    /// `nogroup`: 背と壁の描き置き（`drawingGroup`）を外す。`noart`: 背の絵を読まない（月の色の無地のまま）
    static var shelfCostMode: String? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "JPPreviewShelfCost")?.lowercased()
        #else
        return nil
        #endif
    }

    static var shelfSkipsDrawingGroup: Bool { shelfCostMode == "nogroup" }
    static var shelfSkipsArt: Bool { shelfCostMode == "noart" }

    /// 自分の棚を人の棚として開く（見本の `others`・札 #859）。Release では必ず偽
    static var showsShelfAsOthers: Bool { tripShelfMode == "others" }

    /// 離して開くと最初の見開きで止める（見本の `spread`・`BookStageModel.open(holds:)`）。Release では必ず偽
    static var holdsShelfSpread: Bool { tripShelfMode == "spread" }

    /// 棚に並べる旅。見本でなければ渡したまま
    static func tripShelfSample(_ trips: [TripBook.Trip], photos: [Photo]) -> [TripBook.Trip] {
        switch tripShelfMode {
        case "empty": return []
        case "many", "spread": return PreviewTripShelf.many(photos: photos)
        case "lots": return PreviewTripShelf.many(photos: photos, count: PreviewTripShelf.lotsCount)
        case "states", "others": return PreviewTripShelf.states(photos: photos)
        case "trace": return PreviewTripShelf.trace(photos: photos)
        default: return trips
        }
    }
}

/// 見本の旅（写真は見本の利用者の写真を順に使い回す。題と日付だけ見本）
enum PreviewTripShelf {

    static let places = ["金沢", "京都", "札幌", "函館", "那覇", "日光", "奈良", "高山",
                         "長崎", "鎌倉", "屋久島", "白川郷", "尾道", "小樽"]

    /// `lots` の冊数
    static let lotsCount = 80

    /// `count` 冊（14冊を超えたら場所と枚数を巡らせ、5冊ごとに1年前へ）
    static func many(photos: [Photo], count total: Int = places.count) -> [TripBook.Trip] {
        guard !photos.isEmpty else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let counts = [24, 12, 41, 9, 63, 15, 8, 35, 22, 51, 14, 27, 6, 18]
        let dayCounts = [3, 2, 3, 2, 4, 2, 1, 5, 3, 2, 4, 1, 2, 3]
        var cursor = 0
        return (0..<total).map { index in
            let place = places[index % places.count]
            // 2026 に5冊、2025 に5冊、2024 に4冊（14冊のとき）。5冊ごとに1年前へ。月は新しい順
            let year = 2026 - index / 5
            let month = 11 - (index % 5) * 2
            let start = calendar.date(from: DateComponents(year: year, month: month, day: 3 + index % 7))!
            let days = dayCounts[index % dayCounts.count]
            let end = calendar.date(byAdding: .day, value: days - 1, to: start)!
            // 同じ写真を1冊に2度入れない（開いた一冊の並びが写真の id で決まる）
            let count = min(counts[index % counts.count], photos.count)
            // **写真の日を旅の日に置き直す**（2026-11-23 判断・1.2.0 の統合・Mac run 1765 と 1769 の
            // `testCapturesTripBookOpened`「左へ払っても1日目の見出しが出ない」）。前は見本の利用者の写真の撮影日のままで、
            // 「金沢 11.03〜11.05」の一冊の日の段が「-23日目（10.10）」「-22日目」「5日目」になり、1日目が無かった
            // （日めくりは効いていて、落ちた時の画面の木では「-23日目」の見出しが上に来ていた）。順に、旅の日数に割って置く
            let picked = (0..<count).map { offset -> Photo in
                let photo = photos[(cursor + offset) % photos.count]
                let day = offset * days / count
                let at = calendar.date(byAdding: DateComponents(day: day, hour: 12), to: start)!
                return redated(photo, at: at)
            }
            cursor += 3
            return TripBook.Trip(id: "preview-shelf-\(index)", place: place, start: start, end: end,
                                 photos: picked, timeZone: TimeZone(identifier: "UTC")!,
                                 isPrivate: index == 6)
        }
    }

    /// 開いた一冊の状態の4冊（札 #859）: 長い題（括弧で折る）・撮影地なし（題は期間）・ふつう・自分だけ（人の棚では前と次に出さない）
    static func states(photos: [Photo]) -> [TripBook.Trip] {
        guard !photos.isEmpty else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let samples: [(place: String, month: Int, day: Int, days: Int, count: Int, keepsLocation: Bool, isPrivate: Bool)] = [
            ("新倉山浅間公園（忠霊塔）", 11, 7, 2, 6, true, false),
            ("", 11, 20, 2, 5, false, false),
            ("金沢", 11, 3, 3, 9, true, false),
            ("京都", 10, 10, 1, 3, true, true),
        ]
        var cursor = 0
        return samples.enumerated().map { index, sample in
            let start = calendar.date(from: DateComponents(year: 2026, month: sample.month, day: sample.day))!
            let end = calendar.date(byAdding: .day, value: sample.days - 1, to: start)!
            let count = min(sample.count, photos.count)
            let picked = (0..<count).map { offset -> Photo in
                let photo = photos[(cursor + offset) % photos.count]
                let at = calendar.date(byAdding: DateComponents(day: offset * sample.days / count, hour: 12), to: start)!
                return redated(photo, at: at, keepsLocation: sample.keepsLocation)
            }
            cursor += count
            return TripBook.Trip(id: "preview-states-\(index)", place: sample.place, start: start, end: end,
                                 photos: picked, timeZone: TimeZone(identifier: "UTC")!, isPrivate: sample.isPrivate)
        }
    }

    /// 線をなぞる一冊の見本の、場所と撮った時刻（旅の順）
    static let traceShots: [(place: String, stamp: String)] = [
        ("兼六園", "2026-11-21T07:12:00"), ("兼六園", "2026-11-21T08:05:00"),
        ("ひがし茶屋街", "2026-11-21T15:40:00"), ("ひがし茶屋街", "2026-11-21T16:20:00"), ("ひがし茶屋街", "2026-11-21T16:52:00"),
        ("近江町市場", "2026-11-22T09:10:00"),
        ("内灘海岸", "2026-11-22T16:31:00"), ("内灘海岸", "2026-11-22T16:48:00"),
    ]

    /// たどった場所が4つある1冊（Debug の見本だけ）
    static func trace(photos: [Photo]) -> [TripBook.Trip] {
        #if DEBUG
        let picked = zip(photos, traceShots).compactMap { photo, shot -> Photo? in
            guard let at = ServerDate.parse(shot.stamp + "Z") else { return nil }
            return PreviewSNSLoopSample.remade(photo, createdAt: at, addTag: nil, owner: nil, taken: shot)
        }
        let days = picked.compactMap { TripBook.day(of: $0) }
        guard let start = days.min(), let end = days.max() else { return [] }
        return [TripBook.Trip(id: "preview-trace", place: "金沢", start: start, end: end, photos: picked,
                              timeZone: TimeZone(identifier: "UTC")!)]
        #else
        return []
        #endif
    }

    /// 写真の日を `at` に置き直す（見本の中だけ・Debug のみ。Release では渡したまま）
    private static func redated(_ photo: Photo, at: Date, keepsLocation: Bool = true) -> Photo {
        #if DEBUG
        return PreviewSNSLoopSample.remade(photo, createdAt: at, addTag: nil, owner: nil, keepsLocation: keepsLocation) ?? photo
        #else
        return photo
        #endif
    }
}
