import Foundation

/// 投稿画面を軽くするための決まり（2026-10-03・計画9「投稿の摩擦を下げる」）。
///
/// いちばん多い道は「写真を選ぶ → 撮影地 → 投稿する」。公開範囲・親しい友達・曲・アルバム・
/// カテゴリは**機能は残したまま**「詳しい設定」に畳む（今の既定値のまま投稿できる）。
/// 畳んでいても**いま何になっているかは行の右に出す**——公開範囲が見えないまま
/// 投稿されないように。「SNS にも載せる」の行は 1.1.83 で無くした（投稿のあとに毎回共有カード・`PostedShareCard`）
///
/// **`@MainActor` の型に置かない**（`UploadGrouping` と同じ理由——試験から直に呼ぶ）。
enum UploadDetails {

    /// 「詳しい設定」を**開いて始める**か（2026-12-21）。旅の写真から来た投稿は公開で始める（`DevelopTrips.startsPublic`）ので、
    /// 公開範囲の行を畳んだまま送らせない（何十枚の旅の写真が、本人の目に触れずに公開されない）。ほかの道は今までどおり畳んで始める
    static func opensAtStart(fromTripImport: Bool) -> Bool {
        fromTripImport && DevelopTrips.startsPublic
    }

    /// 「詳しい設定」の行に出す、いまの値のまとめ。
    ///
    /// **公開範囲はいつも先頭に出す**（既定の「全体に公開」でも省かない）。旅の写真から来た回は
    /// 非公開で始まるので、畳んだままでも「非公開」と読めないといけない。
    /// 曲・アルバム・カテゴリは**付けたときだけ**足す（既定の「無し」は並べない）。
    static func summary(published: Bool, audience: Audience, songTitle: String?,
                        albumTitle: String?, category: String) -> String {
        var parts = [published ? audience.label : L("非公開", "Private")]
        if let songTitle, !songTitle.isEmpty { parts.append(L("曲", "Song")) }
        if let albumTitle, !albumTitle.isEmpty { parts.append(L("アルバム", "Album")) }
        let trimmed = category.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { parts.append(trimmed) }
        return parts.joined(separator: "\u{2002}")
    }

    /// 撮影地の下に「撮影地のページに作例として並ぶ」と一言出すか。
    ///
    /// **実際に並ぶときだけ出す。** 並ぶ仕組みは撮影地の文字列での集約（アプリの
    /// `DerivedSpot`・Web の `/location/<スラッグ>`）。公開一覧（Web の `photos.json`）に
    /// 載るのは**公開・全体に公開**の写真だけで、絞った写真・非公開は撮影地のページに並ばない
    /// （`RestrictedFeed` の注記）。撮影地が空でも並ばない
    static func showsSampleNote(location: String, published: Bool, audience: Audience) -> Bool {
        guard published, audience == .everyone else { return false }
        return !location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// その一言。**2枚から**と添える——撮影地のページは同じ撮影地の写真が2枚から開く
    /// （`DerivedSpot.minPhotosForSpotPage`・Web の `MIN_INDEXABLE_LOCATION`）。
    /// 1枚目の人に「もう並んでいる」と思わせない
    static var sampleNote: String {
        L("同じ撮影地の写真とまとまって、撮影地のページに並びます（2枚から）",
          "Joins other photos from this place on its place page (from 2 photos)")
    }

    /// 「撮影地の位置を付ける」の切り替えの名前（2026-10-18 判断・`UploadLocationPreference`）。
    /// **約1kmに丸めることを名前に入れる**——何が送られるかを、切り替える前に読めるように
    static var locationToggleTitle: String {
        L("撮影地の位置を付ける（約1kmに丸めて保存）", "Attach the place's location (rounded to about 1 km)")
    }

    /// 投稿の画面の撮影地の欄の下の1行（2026-11-16 判断・使い勝手の見直し A11・模型 MBEk の A11）。3行の札
    /// （`uploadLocationToggleTitle` と2行の `uploadLocationToggleNote`）を1行に縮めた。何が送られるか（約1kmに丸める）は
    /// 1行の中に残す。オンで写真の位置から撮影地を入れたかは欄の下の一言（`UploadPlaceStatus`）が言う
    static var uploadLocationLineTitle: String {
        L("地図に位置を載せる（約1kmに丸める）", "Put the location on the map (rounded to about 1 km)")
    }

    /// 投稿の画面の切り替えの一言（読み上げの説明）。**いまの値で何が起きるか**を言う。
    ///
    /// 2026-12-10 判断（長い説明の移し先・owner「過剰な説明はプライバシーポリシーとかなどの方に移設したい」）:
    /// かっこの中の例外（書き換えた撮影地には写真の位置を付けないことがある `PlaceCoordsRule`、手で書いた地名に
    /// 大まかな位置を付けることがある `geoApprox`）は、プライバシーポリシーの3節に書いてあるので画面では言わない。
    /// 画面の下の「くわしくはプライバシーポリシー」から読める。オフで「撮影地を外します」とは言わない
    /// （自動の地名を本人が直してからオフにしたら、直した地名は残る・2026-10-18 の見直し）
    static func uploadLocationToggleNote(attaches: Bool) -> String {
        attaches
            ? L("約1kmに丸めて地図に載せます", "Rounded to about 1 km and put on the map.")
            : L("写真の位置は送らず、撮影地も自動では入れません。",
                "The photo's location isn't sent, and the place isn't filled in for you.")
    }

    /// 投稿の画面の下の注記（2026-12-10 判断: 座標を丸めることは切り替えの1行が言い、細かい点はポリシーの3節へ）
    static var metadataNote: String {
        L("撮影情報は端末で取り除いてから送ります。", "Photo metadata is removed on your device before upload.")
    }

    /// 日常の投稿の下の注記（2026-12-31 owner）
    static var dailyNote: String { L("位置情報は使いません。", "Location is not used.") }

    /// 「この写真を見て撮影（任意）」の印（写真と矢印）。構図を重ねて撮る（`camera.viewfinder`）と分ける（2026-11-12）
    static let inspiredSymbol = "photo.badge.arrow.down"

    /// 投稿画面を、欄の代わりに**写真の一覧の段**（`LibraryGrid`）で出すか（2026-11-18 判断・案 B1「投稿の入口」・owner 採用）。
    ///
    /// 前（2026-10-03〜）は、開いて 0.9 秒待ってから OS の写真選びを自動で開いていた（シートが出きる前に重ねると
    /// 出ないことがあるための待ち）。いまは写真がまだ無い間、この画面そのものが写真の一覧。待ちも、閉じた選ぶ画面に
    /// 戻ってくる道も無い。一覧の段にしないのは:
    /// - もう写真がある（選んだ・旅の写真から来た）
    /// - 下書き・送れなかった投稿を戻している途中、撮った1枚を整えている途中（一瞬だけ一覧が出て消えないように）
    /// - 送っている間
    /// - 開いた直後で、最初から入れる写真・下書きをまだ入れていない
    static func showsLibraryStage(hasPhotos: Bool, restoring: Bool, preparingCaptures: Int, isWorking: Bool,
                                  awaitingInitial: Bool) -> Bool {
        !hasPhotos && !restoring && preparingCaptures == 0 && !isWorking && !awaitingInitial
    }

    /// 題・説明・タグの候補（端末の AI・札 #622）を作り始めるまで待つ時間。撮影地は写真の位置から少し遅れて入り、
    /// 打って直すこともあるので、入り終わってから1回だけ作る（待つ間に撮影地が変われば取り消して待ち直す）
    static let suggestDelayNanoseconds: UInt64 = 800_000_000

    /// 候補の札の並びの行（写真ごとに「題の候補の数」と「説明の候補の有無」の2行）。`UploadView` が変わりを見る
    static func suggestLayoutRows(id: UUID, titles: Int, caption: Bool) -> [String] {
        ["\(id.uuidString)|title|\(titles)", "\(id.uuidString)|caption|\(caption)"]
    }

    /// 候補の札が変わったときに、打っている欄へ送り直すか（#622・#607）。**打っている欄より下の札だけが変わったときは
    /// 送らない**——題の欄の下の題の候補・説明の欄の下の説明の候補は、打っている欄を動かさない（送ると、打ち始めの
    /// 1字で欄が下の端へ跳ねる）。ほかの写真の札や、説明を打っている写真の題の候補は、欄を動かす
    static func suggestMovesFocusedField(old: [String], new: [String], focused: UploadFieldFocus) -> Bool {
        let changed = Set(new).symmetricDifference(Set(old)).map { row -> String in
            let parts = row.split(separator: "|")
            return parts.count >= 2 ? "\(parts[0])|\(parts[1])" : row
        }
        let below: Set<String>
        switch focused {
        case .title(let id): below = ["\(id.uuidString)|title", "\(id.uuidString)|caption"]
        case .caption(let id): below = ["\(id.uuidString)|caption"]
        }
        return changed.contains { !below.contains($0) }
    }

    private static let placeCardsPrefix = "cards|"
    /// 撮影地の候補の札が出ている写真の行（打っている欄を見失わせない鍵・`UploadView.autoSpotLayoutKey`）
    static func placeCardsRow(_ id: UUID) -> String { placeCardsPrefix + id.uuidString }

    /// 撮影地の欄の下が変わったときに、打っている欄へ送り直すか。候補の札は**出たときだけ**。下がるときは
    /// `PlaceCandidateSection` が高さを残すので欄は動かない（送ると、動いていない欄が跳ねる）
    static func placeRowsMoveField(old: [String], new: [String]) -> Bool {
        func others(_ rows: [String]) -> [String] { rows.filter { !$0.hasPrefix(placeCardsPrefix) } }
        return others(old) != others(new) || !Set(new).subtracting(old).isEmpty
    }

    /// 「ライブラリから選ぶ」を押したときに `showLibrary` に入れる値の順。
    /// **立ったままなら一度下ろしてから立てる**（true に true を入れても変化にならず、開かない）
    static func libraryOpenSteps(isPresented: Bool) -> [Bool] {
        isPresented ? [false, true] : [true]
    }
}

/// 撮影地の欄の下の一言と候補のチップ（2026-11-16 判断・使い勝手の見直し A11・模型 MBEk の A11）。
///
/// 前は、撮影地が写真の位置から入ったのか、入らなかったのかが画面から分からなかった。位置の無い写真は
/// 撮影地を押して字を打つしかなかった（2回＋字）。欄の下に一言で状態を言い、入らなかったときは候補を押すだけ（1回）にする。
/// 板 Upload には無い段（模型の寸法: 一言は 12 の真鍮、チップは高さ 36・白 14%・字 13）
enum UploadPlaceStatus: Equatable {
    /// 写真の位置から引いた地名のまま（「写真の位置から入れました　変える」）
    case fromPhoto
    /// 写真に位置が無く、欄が空（「写真に位置情報が無いので、入れてください」と候補）
    case needsPlace
    /// 写真に位置が無く、写真からも探し終えたが無かった（`UploadPlaceCandidatesModel.isNotFound`）
    case notFound
    /// 写真に位置はあるが入れない回（「地図に位置を載せる」がオフ・本人が空にした・「変える」を押した）。一言なしで候補だけ
    case choose
    /// 何も出さない（本人が書いた・候補から選んだ・写真の位置から引いている途中）
    case none

    /// - Parameters:
    ///   - location: 欄の字
    ///   - photoPlaceName: 写真の位置から自動で入れた地名（`PendingPhoto.photoPlaceName`）
    ///   - photoHasCoords: 写真に位置があるか（`prepared.coords`）
    ///   - attaches: 「地図に位置を載せる」（`UploadViewModel.attachesLocation`）。オフなら写真の位置から入れない
    ///   - clearedByUser: 入っていた撮影地を本人が空にした（`PendingPhoto.locationClearedByUser`）
    ///   - isNotFound: 写真から撮影地を探し終えて、無かった
    static func of(location: String, photoPlaceName: String?, photoHasCoords: Bool,
                   attaches: Bool, clearedByUser: Bool, isNotFound: Bool = false) -> UploadPlaceStatus {
        let now = location.trimmingCharacters(in: .whitespacesAndNewlines)
        if !now.isEmpty {
            let auto = photoPlaceName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return !auto.isEmpty && now == auto ? .fromPhoto : .none
        }
        if !photoHasCoords { return isNotFound ? .notFound : .needsPlace }
        // 位置のある写真で空: 入れない回（オフ・空にした）は候補だけ。オンで引いている途中は出さない
        // （数秒で地名が入る。チップを出してすぐ消すと、押そうとした所が動く）
        return !attaches || clearedByUser ? .choose : .none
    }

    /// 欄の下の一言。出さないなら nil
    var line: String? {
        switch self {
        case .fromPhoto: return L("写真の位置から入れました", "Filled in from the photo's location")
        case .needsPlace:
            return L("写真に位置情報が無いので、入れてください", "This photo has no location. Please add the place.")
        case .notFound: return L("撮影地が見つかりませんでした。入れてください", "We couldn\u{2019}t find the place. Please add it.")
        case .choose, .none: return nil
        }
    }

    /// 一言の右の「変える」（押すと欄を空にして候補を出し、欄に字を打てるようにする）
    var offersChange: Bool { self == .fromPhoto }
    static var changeTitle: String { L("変える", "Change") }

    /// 候補のチップを出すか。
    ///
    /// 2026-12-14（owner「exif情報から撮影地の候補出して欲しい」）: **写真の位置から入れた回にも出す。** 入るのは
    /// 市区町村の名前（「京都市, 京都府」）だけなので、近くの場所（寺、公園、店）を押せば、その名前に替えられる
    var showsChips: Bool { self != .none }

    /// 最近使った撮影地もチップに混ぜるか。写真の位置から入れた回は、撮った場所が分かっているので出さない
    var showsRecentChips: Bool { self == .needsPlace || self == .notFound || self == .choose }

    /// チップの1つ
    enum Chip: Equatable, Identifiable {
        /// 写真の近くの観光スポット
        case spot(OfficialSpot)
        /// 写真の近くの場所（Apple の地図の地点・2026-12-14・`PhotoPlaceHints`）
        case nearby(NearbyPlace)
        /// 最近使った撮影地（この端末で投稿した撮影地・`RecentSearchesStore.places`）
        case recent(String)

        var id: String {
            switch self {
            case .spot(let spot): return "spot:\(spot.spotId)"
            case .nearby(let place): return "nearby:\(place.id)"
            case .recent(let name): return "recent:\(name)"
            }
        }
        /// 見せる名前。最近使った撮影地は「（」の前だけ（チップが長くならない。欄には保存した字を入れる）
        var name: String {
            switch self {
            case .spot(let spot): return spot.name
            case .nearby(let place): return place.name
            case .recent(let name): return LocationMatch.bracketed(name)?.name ?? name
            }
        }
    }

    /// 並べる数（模型: 3つ。字が大きいときは横に送れる）
    static let chipLimit = 3

    /// チップの並び（2026-12-14）。
    /// 1. **すぐ近く（`closeSpotKm` 以内）の観光スポット**を1つ（押すと観光スポットの頁の作例にも並ぶ）
    /// 2. 写真の近くの場所（`PhotoPlaceHints.rank` の並び）
    /// 3. 残りの観光スポット（近い順）
    /// 4. 最近使った撮影地
    /// 同じ名前は1つ（先に出た方を残す）。合わせて `limit` まで
    static func chips(nearSpots: [OfficialSpot], nearby: [NearbyPlace] = [], recent: [String],
                      closeSpot: Bool = false, limit: Int = chipLimit) -> [Chip] {
        var out: [Chip] = []
        var names = Set<String>()
        func add(_ chip: Chip) {
            guard out.count < limit, names.insert(MapSearch.fold(chip.name)).inserted else { return }
            out.append(chip)
        }
        let spots = nearSpots.map(Chip.spot)
        if closeSpot, let first = spots.first { add(first) }
        nearby.forEach { add(.nearby($0)) }
        spots.forEach(add)
        for name in recent {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            add(.recent(trimmed))
        }
        return out
    }

    /// 先に出す観光スポットの近さ（km）。観光スポットの座標は約1kmに丸めてあるので、狭くしすぎない
    static let closeSpotKm: Double = 1.5
}

extension PlaceCandidate {
    /// 欄に入れる道は、チップと同じ（`PlaceSearchField.externalPick`）
    var chip: UploadPlaceStatus.Chip {
        switch place {
        case .spot(let spot): return .spot(spot)
        case .nearby(let place): return .nearby(place)
        }
    }
}
