import Foundation

/// **今日撮った写真から、そのままストーリーを作る**（2026-12-21 板 43f「ストーリーをもっと」案3）。
///
/// ホームの「今日撮った写真」の札（`HomeTripDraftCard`・`TodayDraft`）は、出口が投稿だけだった。ストーリーにするには
/// ＋から写真を選び直すしかなかった。札の「あとで」を「ストーリーにする」に替え（ボタンの数は増やさない）、
/// 場所ごとの束を選ぶと、その束の写真と撮影地の札を置いた作る画面（`StoryComposerView`）が開く。
///
/// - 「あとで」と同じ働き（今日はもう出さない）は × に残る。今日の札の id は日ごとに替わる（`today:YYYY-MM-DD`）ので、
///   × の「閉じる」も「あとで」も、効くのは今日だけ（`DevelopProgressStore`）
/// - 旅の下書きの札は今までどおり「あとで」（3日後にもう一度出す）
/// - 束が1つの日は、選ばせずにすぐ開く（板 43f）
/// - 撮影地の札は観光スポットに当たった束だけ。「そのほかの写真」（位置が無い、どこにも当たらない）と「ぜんぶ」には付けない
/// - 作る画面に渡すのは `StoryQueue.maxShots` 枚まで。多い束は1日の中で均等に間引く（`TodayDraft.spread`）
enum TodayStory {

    /// 選べる束の1つ
    struct Choice: Identifiable, Equatable {
        enum Kind: Equatable {
            /// 観光スポットに当たった写真
            case place
            /// どこにも当たらない写真（位置の無い写真を含む）
            case other
            /// 今日の写真ぜんぶ
            case all
        }

        let id: String
        let kind: Kind
        /// 並びに出す名前（「明月院」「そのほかの写真」「今日の写真ぜんぶ」）
        let title: String
        /// 束の写真（日時順）
        let shotIds: [String]
        /// 置く撮影地の札の文字。付けないなら nil
        let sticker: String?

        var count: Int { shotIds.count }
        /// 作る画面に渡す写真（上限まで均等に間引く）
        var picked: [String] { TodayDraft.spread(shotIds, limit: StoryQueue.maxShots) }
        /// 並びの小さな絵
        var cover: String? { picked.first }
    }

    /// 札の「あとで」を「ストーリーにする」に替えるか（今日の札だけ）
    static func offers(_ trip: LibraryTrip) -> Bool { TodayDraft.isToday(trip) }

    /// 選べる束。観光スポットの束（写真の多い順）→「そのほかの写真」→「今日の写真ぜんぶ」。
    /// 束が1つなら、それだけ（「ぜんぶ」と同じ中身になるので並べない）。場所を分ける前（`places` が空）は「ぜんぶ」だけ
    static func choices(_ trip: LibraryTrip, places: [TripAlbumDraft.Place]) -> [Choice] {
        let named = places.filter(\.isNamed).sorted { a, b in
            a.shotIds.count != b.shotIds.count ? a.shotIds.count > b.shotIds.count : a.name < b.name
        }
        var bundles = named.map { place in
            Choice(id: "place:\(place.id)", kind: .place, title: place.name, shotIds: place.shotIds,
                   sticker: PlaceSticker.text(for: place.name))
        }
        if let other = places.first(where: { !$0.isNamed }), !other.shotIds.isEmpty {
            bundles.append(Choice(id: "other", kind: .other, title: other.name, shotIds: other.shotIds, sticker: nil))
        }
        if bundles.count == 1 { return bundles }
        let all = Choice(id: "all", kind: .all, title: L("今日の写真ぜんぶ", "All of today's photos"),
                         shotIds: trip.shots.map(\.id), sticker: nil)
        return bundles + [all]
    }

    // MARK: - 字

    static var buttonTitle: String { L("ストーリーにする", "Make a story") }

    /// ボタンの読み上げの補足（押すと何が起きるか）
    static func buttonHint(choices: Int) -> String {
        choices > 1 ? L("写真の束を選んで、ストーリーを作る画面を開きます", "Pick a set of photos and open the story editor")
                    : L("今日の写真で、ストーリーを作る画面を開きます", "Opens the story editor with today's photos")
    }

    /// 並びの右の枚数。上限を超える束は、渡す枚数も言う（「12枚から10枚」）
    static func countLabel(_ choice: Choice) -> String {
        let used = choice.picked.count
        guard used < choice.count else { return L("\(choice.count)枚", choice.count == 1 ? "1 photo" : "\(choice.count) photos") }
        return L("\(choice.count)枚から\(used)枚", "\(used) of \(choice.count)")
    }

    /// 並びの見出し（読み上げ）
    static var menuTitle: String { L("どの写真でストーリーにするか", "Which photos to use") }
}
