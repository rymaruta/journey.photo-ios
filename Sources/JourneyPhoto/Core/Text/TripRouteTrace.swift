import Foundation

/// 旅の一冊の「たどった場所」の線を指でなぞると、写真が旅の順にめくれる（2026-12-22・案「旅の線を、指でなぞる」）。
///
/// 画面を持たない層に置き、Linux の `swift test` で値を見張る（`TripRouteTraceTests`）。絵と指は `TripRouteTraceViews`。
///
/// 窓を出すのは**写真が3枚以上で、図に丸が2つ以上ある旅だけ**（`Track.minPhotos`）。1〜2枚ではめくる物が無いので、今までの図のまま
struct TripRouteTrace: Equatable, Sendable {

    /// 窓に出す1枚
    struct Frame: Equatable, Sendable {
        let photo: Photo
        /// 場所の名前（画面に出す形）。図から抜いた場所の写真も、その場所の名前で出す
        let place: String
        /// 「12月21日 16:20」。時刻が無ければ日付だけ、撮影日も無ければ「2日目」
        let time: String
    }

    /// 旅の順（一冊の写真の並びと同じ）
    let frames: [Frame]
    let track: Track

    static func make(of trip: TripBook.Trip, walk: (stops: [TripBook.RouteStop], stopOfPhoto: [Int]),
                     shownStops: [Int], now: Date = Date()) -> TripRouteTrace? {
        guard let track = Track(stopOfPhoto: walk.stopOfPhoto, shownStops: shownStops) else { return nil }
        let places = walk.stops.map { LocationMatch.display($0.place) }
        let frames = zip(trip.photos, walk.stopOfPhoto).map { photo, stop in
            Frame(photo: photo, place: places[stop],
                  time: PhotoMetaLine.stamp(date: photo.date, exifDateTime: photo.exif?.dateTimeOriginal, now: now)
                      ?? TripBookRouteCard.spokenDay(TripBook.dayNumber(of: photo, in: trip)))
        }
        return TripRouteTrace(frames: frames, track: track)
    }

    /// 読み上げの値（「兼六園、12月21日 07:12、24枚中3枚目」）
    func spoken(_ index: Int) -> String {
        guard frames.indices.contains(index) else { return "" }
        let frame = frames[index]
        return [frame.place, frame.time, PhotoMetaLine.viewerPositionSpoken(index, of: frames.count)]
            .compactMap { $0 }.joined(separator: L("、", ", "))
    }

    /// 先に読む順（いまの1枚、次、前、2つ先、…）。`radius` 枚先まで
    static func loadOrder(around index: Int, count: Int, radius: Int) -> [Int] {
        guard count > 0 else { return [] }
        let center = min(count - 1, max(0, index))
        guard radius > 0 else { return [center] }
        return [center] + (1...radius).flatMap { [center + $0, center - $0] }.filter { (0..<count).contains($0) }
    }

    // MARK: - 線の上の位置

    /// 線の上の位置と写真の対応。**位置は丸の番号の並びで数える**（0 = 1つ目の丸、1.5 = 2つ目と3つ目の真ん中）。
    /// 丸は横に等間隔（`TripRouteLayout.layout`）なので、指の横の位置とそのまま比例する
    ///
    /// - 場所ごとの持ち分は、隣の丸との真ん中まで（最初と最後の場所は線の端まで）。その中を写真の数で等分する。
    ///   写真の多い場所はゆっくり動かすと1枚ずつ、速く動かすと飛ばしてめくれる
    /// - 図から抜いた場所（丸は6つまで・`TripBook.sampledStopIndices`）は、残した丸と丸の間に等間隔に居るものとする
    struct Track: Equatable, Sendable {

        /// 窓を出す最小の枚数
        static let minPhotos = 3

        /// 丸の数
        let dotCount: Int
        /// 写真ごとの持ち分の始まり（旅の順。先頭は 0）
        private let starts: [Double]
        /// 写真ごとの、玉が止まる位置
        private let rests: [Double]

        /// - Parameters:
        ///   - stopOfPhoto: 写真ごとの場所の番号（`TripBook.routeWalk`。0 から順に増える）
        ///   - shownStops: 図に丸で出す場所の番号（最初と最後の場所を含む）
        /// - Returns: 丸が2つ未満、写真が `minPhotos` 枚未満、写真の無い場所がある並びは nil（窓を出さない）
        init?(stopOfPhoto: [Int], shownStops: [Int]) {
            guard shownStops.count >= 2, stopOfPhoto.count >= Self.minPhotos,
                  shownStops.first == 0, let lastStop = shownStops.last, lastStop == stopOfPhoto.last,
                  zip(shownStops, shownStops.dropFirst()).allSatisfy({ $0 < $1 }) else { return nil }
            var counts = [Int](repeating: 0, count: lastStop + 1)
            var previous = 0
            for stop in stopOfPhoto {
                guard stop >= previous, stop <= lastStop else { return nil }
                counts[stop] += 1
                previous = stop
            }
            guard counts.allSatisfy({ $0 > 0 }) else { return nil }

            // 場所ごとの居場所（丸の番号の並び）
            var anchors: [Double] = [0]
            for (dot, pair) in zip(shownStops, shownStops.dropFirst()).enumerated() {
                let gap = pair.1 - pair.0
                for step in 1...gap { anchors.append(Double(dot) + Double(step) / Double(gap)) }
            }
            let end = Double(shownStops.count - 1)
            var starts: [Double] = [], rests: [Double] = []
            for (stop, count) in counts.enumerated() {
                let low = stop == 0 ? 0 : (anchors[stop - 1] + anchors[stop]) / 2
                let high = stop == lastStop ? end : (anchors[stop] + anchors[stop + 1]) / 2
                let share = (high - low) / Double(count)
                for photo in 0..<count {
                    starts.append(low + share * Double(photo))
                    // 1枚だけの場所は、その場所の丸の上で止まる
                    rests.append(count == 1 ? anchors[stop] : low + share * (Double(photo) + 0.5))
                }
            }
            // 触る前の1枚目は最初の丸、最後の1枚は最後の丸
            rests[0] = 0
            rests[rests.count - 1] = end
            self.dotCount = shownStops.count
            self.starts = starts
            self.rests = rests
        }

        var photoCount: Int { starts.count }
        var end: Double { Double(dotCount - 1) }

        /// 指の横の位置 → 線の上の位置。端を越えた指は端。丸が1か所に重なる狭い幅では動かさない（0）
        func position(x: Double, width: Double) -> Double {
            let points = TripRouteLayout.layout(count: dotCount, width: CGFloat(width)).points
            guard let first = points.first, let last = points.last, last.x > first.x else { return 0 }
            return min(end, max(0, (x - Double(first.x)) / Double(last.x - first.x) * end))
        }

        /// 線の上の位置 → 写真の番号
        func photo(at position: Double) -> Int {
            // 持ち分の始まりが `position` 以下の、いちばん後の写真（写真が多くても数回で決まる二分探索）
            var low = 0, high = starts.count
            while high - low > 1 {
                let middle = (low + high) / 2
                if starts[middle] <= position { low = middle } else { high = middle }
            }
            return low
        }

        /// 写真の番号 → 玉が止まる線の上の位置（端を越えた番号は端の写真）
        func position(ofPhoto index: Int) -> Double {
            rests[min(rests.count - 1, max(0, index))]
        }

        /// `from` から `to` へ動く間に、場所の丸を通ったか（着いたときに数え、離れるときは数えない）
        func passesDot(from: Double, to: Double) -> Bool {
            to > from ? to.rounded(.down) > from.rounded(.down) : to.rounded(.up) < from.rounded(.up)
        }

        /// 玉がちょうど丸の上に居るときの、その丸の番号（1から）。丸の間なら nil
        func dotNumber(at position: Double) -> Int? {
            let nearest = position.rounded()
            guard abs(position - nearest) < 0.01 else { return nil }
            return Int(nearest) + 1
        }
    }
}
