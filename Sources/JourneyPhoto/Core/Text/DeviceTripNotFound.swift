import Foundation

/// 端末の写真を読み終えて、**旅が1つも無かったときの理由**と、出す文（2026-12-29）。
///
/// 前は写真を許可したあとに旅が0件だと、許可の前と同じ「まだ旅はありません」に黙って戻っていた。
/// 理由は、写真の日時と位置から確かに言えるものだけを言う。言えないとき（`.unknown`）は、見つからなかったことだけ
enum DeviceTripNotFound: Equatable, Sendable {
    /// 一部の写真だけを許可している（ほかの理由より先に言う。写真を足せば変わる）
    case limited
    /// 探した年数の中に写真が無い
    case noPhotos
    /// 位置のある写真が、旅に要る枚数に届かない
    case noPlaces
    /// 家は確かで、家から離れた写真が、旅に要る枚数に届かない
    case fewAway
    /// 理由を言い切れない。遠くの写真は足りている（ばらばらの日に数枚ずつ、長すぎるまとまり、など）か、家が確かでない
    case unknown

    /// 旅が0件だった写真から理由を決める（数え方は `LibraryTrips.find` と同じ値を使う）。最大5万枚を見るので、主の糸の外で呼ぶ
    static func reason(in shots: [LibraryShot]) -> DeviceTripNotFound {
        guard !shots.isEmpty else { return .noPhotos }
        let places = shots.compactMap(\.coords)
        guard places.count >= LibraryTrips.minShots, let home = LibraryTrips.home(of: shots) else { return .noPlaces }
        // 位置のある写真が旅先の数日分しか無いと、旅先が家に見える。その回は「家から離れた写真が足りない」と言わない
        guard home.isSure, home.days >= LibraryTrips.sureHomeDays else { return .unknown }
        let away = places.lazy.filter { TravelDistance.kilometers(from: home.center, to: $0) >= LibraryTrips.awayKm }
        return away.prefix(LibraryTrips.minShots).count < LibraryTrips.minShots ? .fewAway : .unknown
    }

    /// 次にできることを1つ
    enum Next: Equatable {
        /// 許可する写真を足す（一部だけ許可した人）
        case addPhotos
        /// 写真を投稿する。投稿した写真は日付でまとまるので、位置が無くても近くの旅でも一冊になる。
        /// 「旅の写真からまとめて」は出さない（同じ探し方なので、開いた先でも見つからない）
        case post
    }

    var next: Next { self == .limited ? .addPhotos : .post }

    static var title: String { L("旅が見つかりませんでした", "No trips found") }

    /// なぜ見つからなかったか。言えないときは nil
    var why: String? {
        switch self {
        case .limited:
            return L("許可した写真の中には、旅がありませんでした。", "There were no trips in the photos you allowed.")
        case .noPhotos:
            return L("この\(DeviceTrips.lookbackYears)年に撮った写真がありませんでした。",
                     "There were no photos from the last \(DeviceTrips.lookbackYears) years.")
        case .noPlaces:
            return L("撮った場所の記録がある写真が、旅を見つけるには足りませんでした。",
                     "There weren't enough photos with a location to find a trip.")
        case .fewAway:
            return L("家から離れた場所で撮った写真が、旅を見つけるには足りませんでした。",
                     "There weren't enough photos taken away from home to find a trip.")
        case .unknown:
            return nil
        }
    }

    /// 次にどうすればよいか
    var how: String {
        switch next {
        case .addPhotos: return L("写真を追加すると、もう一度探します。", "Add more photos and we'll look again.")
        case .post:
            return L("同じ旅で撮った写真を\(TripBook.minPhotos)枚以上投稿すると、旅の記録が一冊できます。",
                     "Post \(TripBook.minPhotos) or more photos from the same trip to make a travel book.")
        }
    }

    var message: String { [why, how].compactMap { $0 }.joined(separator: "\n") }

    /// ボタンの字（同じ操作のほかの所と同じ字）
    var actionTitle: String {
        switch next {
        case .addPhotos: return L("写真を追加で選ぶ", "Select more photos")
        case .post: return MyPageEmpty.postTitle
        }
    }
}
