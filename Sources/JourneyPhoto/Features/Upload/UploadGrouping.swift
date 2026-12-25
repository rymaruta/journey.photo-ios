import Foundation

/// 写真を「1つの投稿にまとめる」ときの束の印の決め方。
///
/// **画面の外に出しておく。** `UploadViewModel` は MainActor に縛られていて、
/// 試験（isolation を持たない XCTestCase）から直接呼べない（`Tools/verify.sh` が止める）。
enum UploadGrouping {
    /// 送るときの束の印。
    ///
    /// **まとめるのは2枚以上のときだけ。** 1枚に印を付けても意味が無く、
    /// 「1/1」の送りが出るだけになる。
    /// 🔴 **押し直しでは同じ印を使い続ける。** 5枚のうち2枚が失敗して押し直すと、
    /// 送るたびに作り直していたので 3枚と2枚の2つの束に割れ、残りが1枚なら
    /// 印の無い単独の投稿になっていた。印を捨てるのは `reset()` と、選び直しで
    /// 前の写真が1枚も残らなかったときだけ（「追加」では捨てない）
    static func groupIdForSubmit(current: String?, grouping: Bool, count: Int,
                                 make: () -> String) -> String? {
        guard grouping else { return nil }
        if let current { return current }
        return count > 1 ? make() : nil
    }

    /// 「旅の写真からまとめて」で上げた束の印の頭（2026-10-02 判断）。
    ///
    /// 旅の記録の一冊にするのは**この流れで上げた束だけ**（`TripBook.groupTrips`）。ふだんの
    /// 「1つの投稿にまとめる」まで一冊にすると、日付で束ねた一冊が割れ、開いた印も外れた。
    /// サーバーに印の欄は足さず、`groupId` の頭で見分ける（サーバーの `sanitizeGroupId` は
    /// 英数字とハイフン・64字まで——「trip-」＋UUID の 41字は通る）。1.0.51 以前に上げた
    /// 旅の束は頭が無いので一冊にならないが、まだ公開前の機能なので受け入れる
    static let tripPrefix = "trip-"

    /// 新しい束の印。旅の写真の流れから来た投稿だけ `tripPrefix` を付ける
    static func newGroupId(fromTrip: Bool, uuid: String = UUID().uuidString) -> String {
        fromTrip ? tripPrefix + uuid : uuid
    }

    /// 旅の写真の流れから開いた投稿画面の、束についての一言（「それぞれ別の投稿」の切り替えの代わり）。
    /// **旅の流れでは、いつも1つの投稿にまとめる**（束でないと旅の記録に入らない）。
    /// 写真を外して1枚になっても送信は止めない——旅の記録には2枚からと伝えるだけ
    static func tripNote(fromTrip: Bool, count: Int) -> String? {
        guard fromTrip, count > 0 else { return nil }
        return count >= TripBook.minPhotos
            ? L("1つの投稿にまとめて、旅の記録の一冊にします", "Posted as one and kept as a trip")
            : L("旅の記録には2枚から入ります。1枚のままでも投稿できます",
                "Trips need 2 or more photos. You can still post this one.")
    }

    /// 旅の写真の流れで上げた束か
    static func isTripGroup(_ groupId: String?) -> Bool {
        groupId?.trimmingCharacters(in: .whitespaces).hasPrefix(tripPrefix) ?? false
    }
}

/// **何枚かの投稿は、撮影地・題・説明を1組だけ書く**（2026-11-18 owner 採用・案 B3「何枚かの投稿」）。
///
/// 既定を「1つの投稿」にし、欄は1組だけ出す。送るときに先頭の写真の値を**全部の写真に写す**
/// （サーバーは前と同じく1枚ずつの行。写真1枚＝1ページのまま・`UploadViewModel.groupsAsOnePost` の注記）。
/// 写真ごとに違う値を書きたい人は、畳んだ「写真ごとに書く ›」を開く。「それぞれ別の投稿」の切り替えは残す。
///
/// | 3枚 | 押す回数 | 欄 |
/// |---|---|---|
/// | 前（それぞれ別の投稿が既定） | 9 | 3組 |
/// | いま（1つの投稿が既定） | 8 | 1組 |
enum UploadSharedFields {

    /// 3枚の投稿の押す回数（上の表・案 B3）
    static let tapsBefore = 9
    static let tapsShared = 8

    /// 欄を1組だけにするか（まとめる・2枚以上・「写真ごとに書く」を開いていない）。
    /// 🔴 **2枚目より後に本人が書いた値があれば1組にしない**（`hasOwnText`）——畳んで隠すと、送るときに先頭の値で
    /// 上書きされて消える。ふつうの操作では起きない（下書きを戻す・切り替えるときに開く）が、どの道から来ても消さない
    static func sharesFields(grouping: Bool, count: Int, perPhoto: Bool, ownText: Bool = false) -> Bool {
        grouping && count > 1 && !perPhoto && !ownText
    }

    /// 下書きに残す「写真ごとに書いている」の印（`UploadDraftStore.Draft.writesPerPhoto`・2026-12-25）。
    ///
    /// 「1つの投稿」で2枚以上なら、欄を1組にしていたか（`shares`）の裏返し——書いた値で畳まずにいた回も残す。
    /// 1枚だけ・「それぞれ別の投稿」では、「写真ごとに書く」を開いていたときだけ真（ほかは nil。開き直して
    /// 「1つの投稿」に切り替えたときの扱いを、保存する前と同じにする）
    static func draftMark(grouping: Bool, count: Int, shares: Bool, perPhoto: Bool) -> Bool? {
        if grouping, count > 1 { return !shares }
        return perPhoto ? true : nil
    }

    /// 1組で書いている間に、**2枚目より後が自分の自動の地名で送られる**か（2026-12-21・#1011）。
    /// 先頭も後ろも写真の位置から入れた地名のままで、先頭と違う地名がある時と、先頭に撮影地が入っていない時だけ真
    /// （`PendingPhoto.takesPlace` が後ろの地名を残すので、欄に見えている先頭の地名だけでは分からない）
    static func othersKeepOwnPlace(_ items: [PendingPhoto]) -> Bool {
        guard let first = items.first,
              first.hasNoPlace || (!first.location.isEmpty && first.photoPlaceName == first.location) else { return false }
        return items.dropFirst().contains { item in
            !item.location.isEmpty && item.photoPlaceName == item.location && item.location != first.location
        }
    }

    /// 上が真の時に、1組の欄の下に出す一言
    static var ownPlaceNote: String {
        L("撮影地は、写真ごとに写真の位置から入れた地名で送ります",
          "Each photo keeps the place found from its own location")
    }

    /// 🔴 **2枚目より後に、本人が書いた値があるか。** あれば欄を1組に畳まない（「写真ごとに書く」を開いたままにする）——
    /// 畳むと書いた値が見えないまま、送るときに先頭の値で上書きされて消える。
    /// 写真の位置から自動で入れた撮影地（`photoPlaceName` のまま）は本人が書いた値に数えない。
    /// 🔴 **後ろの写真だけ撮影地を空にしたのも本人が書いた値**（2026-12-25）——畳むと、場所を伏せた写真に先頭の地名と
    /// その写真の座標が付いて送られる。先頭も空にしていれば、1組で空にした（全部に写る）ので数えない。
    /// 見るのは欄の形を決め直すとき（下書きを戻す・「1つの投稿」に戻す）だけ。書いている途中（`countsCleared` が偽）に見ると、
    /// 1組で空にして送れなかったあと撮影地を打ち直した瞬間に欄が割れ、2枚目から後が空のまま送られる
    static func hasOwnText(_ items: [PendingPhoto], countsCleared: Bool = true) -> Bool {
        guard let first = items.first else { return false }
        return items.dropFirst().contains { item in
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let caption = item.caption.trimmingCharacters(in: .whitespacesAndNewlines)
            let place = item.location.trimmingCharacters(in: .whitespacesAndNewlines)
            let auto = item.photoPlaceName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let ownTitle = !title.isEmpty && item.title != first.title
            let ownCaption = !caption.isEmpty && item.caption != first.caption
            let ownPlace = !place.isEmpty && place != auto && item.location != first.location
            let ownClear = countsCleared && item.locationClearedByUser && !first.locationClearedByUser
            return ownTitle || ownCaption || ownPlace || ownClear
        }
    }
}
