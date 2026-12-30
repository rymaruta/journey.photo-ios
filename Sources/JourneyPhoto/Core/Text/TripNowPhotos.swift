import Foundation

/// 「旅のいま」で、近くで撮った写真から「着いた」を付ける（2026-12-30）の、画面を持たない決まり。
///
/// **迷ったら付けない。** 付けるのは、今日の場所が1つに決まる写真だけ。本人が一度戻した場所と、飛ばした場所には付けない。
/// 見るのはこの端末のカメラで今日撮った写真だけ（受け取った写真とスクリーンショットは数えない・読むのは `TripNowPhotoReader`）。
/// 写真の位置と日時は端末の中だけで使う。残すのは「着いた」を押したときと同じ物（`TripNowProgress`）だけで、
/// **一緒に行く人には届かない**
enum TripNowPhotos {

    /// 今日の1枚
    struct Shot: Equatable, Sendable {
        let id: String
        let coords: Photo.Coords
        let at: Date
    }

    /// 「近く」と言う距離（km）
    static let near = 0.2
    /// ほかの場所がこれより近ければ、どちらに居たか決めない（km）
    static let clear = 0.4
    /// 位置の外れがこれより大きい写真は使わない（m）
    static let maxError = 100.0
    /// 撮ってからライブラリに入るまでの長さ（秒）。受け取った写真は、撮った日時より後に入る
    static let savedWithin: TimeInterval = 60

    // MARK: - かぶさっている画面

    /// 「旅のいま」の上に、ほかの画面が出ているか。シートの中で開いた回もあるので、重なっている数（`ModalProbe.depth`）を、
    /// いちばん少なかったときと比べる
    struct Cover: Equatable {
        private var base = Int.max

        mutating func isOver(_ depth: Int) -> Bool {
            base = min(base, depth)
            return depth > base
        }

        /// 閉じる途中の画面が消えるまで、少しだけ待つ（`tries` 回）。カメラや経路の画面を閉じると、画面が消え切る前に
        /// 「閉じた」が届く。待たずに見ると、かぶさっていると見て読まず、そのあと読み直すきっかけも無い
        /// - Returns: 何もかぶさっていないか
        @MainActor
        static func isClear(tries: Int = 20, isOver: @MainActor () -> Bool, pause: @MainActor () async throws -> Void) async -> Bool {
            for _ in 0..<tries {
                guard isOver() else { return true }
                do { try await pause() } catch { return false }
            }
            return !isOver()
        }
    }

    // MARK: - この端末のカメラの写真か

    /// 撮ってすぐライブラリに入ったか
    static func isSavedOnCapture(taken: Date, added: Date?) -> Bool {
        guard let added else { return false }
        return abs(added.timeIntervalSince(taken)) <= savedWithin
    }

    /// 写真に書いてある機材が、この端末の版と合うか。iCloud の共有ライブラリに家族が入れた写真は、撮ってすぐ入るので
    /// 上だけでは見分けられない。iPhone のカメラは、撮った端末の iOS の版を `Software` に書く
    static func isThisCamera(make: String?, software: String?, system: String) -> Bool {
        make == "Apple" && software == system
    }

    /// 位置の外れ（m・`CLLocation.horizontalAccuracy`）が、場所を決めてよい小ささか。負の数は「位置が無効」の印
    static func isPrecise(_ error: Double) -> Bool { (0...maxError).contains(error) }

    // MARK: - どの場所か

    /// その写真を撮った今日の場所（番号）。1つに決まらなければ nil（近い場所が並ぶ、同じ場所が2回ある）
    static func stop(of coords: Photo.Coords, in stops: [TripNow.Stop]) -> Int? {
        let away = stops.indices.compactMap { i in
            stops[i].coords.map { (index: i, km: TravelDistance.kilometers(from: coords, to: $0)) }
        }.sorted { $0.km < $1.km }
        guard let first = away.first, first.km <= near else { return nil }
        if away.count > 1, away[1].km < clear { return nil }
        return first.index
    }

    /// 場所の鍵（`TripNow.arrivedKeys`）ごとの写真。古い順
    static func shotsByStop(_ shots: [Shot], _ stops: [TripNow.Stop]) -> [String: [Shot]] {
        let keys = TripNow.arrivedKeys(stops)
        var out: [String: [Shot]] = [:]
        for shot in shots.sorted(by: { $0.at < $1.at }) {
            if let i = stop(of: shot.coords, in: stops) { out[keys[i], default: []].append(shot) }
        }
        return out
    }

    // MARK: - 付ける

    /// 写真で付けてよい場所の鍵。着いた場所、飛ばした場所、本人が戻した場所（`refused`・`TripNow.Stop.key`）は外す
    static func openKeys(_ stops: [TripNow.Stop], _ progress: TripNow.Progress, refused: Set<String>) -> Set<String> {
        Set(zip(TripNow.arrivedKeys(stops), stops)
            .filter { !progress.passed($0) && !refused.contains($1.key) }.map(\.0))
    }

    /// 写真の見つかった場所（鍵と、その場所で最初に撮った時刻）に「着いた」を付ける。付ける所が無ければ nil
    static func arriving(_ found: [String: Date], _ stops: [TripNow.Stop], _ progress: TripNow.Progress,
                         here: TripNow.Here?, refused: Set<String>) -> TripNow.Step? {
        let open = openKeys(stops, progress, refused: refused)
        let keys = TripNow.arrivedKeys(stops)
        let marked = keys.indices.filter { open.contains(keys[$0]) }
            .compactMap { i in found[keys[i]].map { (index: i, at: $0) } }
        guard let last = marked.max(by: { $0.at < $1.at }) else { return nil }
        let next = marked.reduce(progress) { TripNow.arriving(at: $1.index, stops, $0, now: $1.at) }
        // もっと後に「着いた」を押した所があれば、いま居るのはそちら
        let stays = here.map { $0.at >= last.at } ?? false
        return TripNow.Step(progress: next, here: stays ? here : TripNow.Here(key: keys[last.index], at: last.at),
                            undo: TripNow.Undo(text: text(stops[last.index].name, count: marked.count),
                                               before: progress, here: here))
    }

    /// 帯の文。2か所より多いときは、最後に着いた所の名前と数
    static func text(_ name: String, count: Int) -> String {
        count > 1
            ? L("写真から、\(name)など\(count)か所に着いたことにしました", "Marked \(count) stops as reached from your photos, including \(name)")
            : L("写真から、\(name)に着いたことにしました", "Marked \(name) as reached from your photos")
    }
}
