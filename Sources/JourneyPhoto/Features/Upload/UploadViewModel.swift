import Foundation
import SwiftUI
import PhotosUI
// UIImage を使う（SwiftUI / PhotosUI から見えることに頼らない）
import UIKit
// 帯のサムネを縮めて読む（`StripThumb`）
import ImageIO

/// スポットの画面から開いた投稿の行き先。撮影地の名前と座標を先に入れ、
/// 保存で `spotId` を付ける（スポットのページの「この場所の写真」に並ぶ）
struct UploadSpotTarget: Equatable {
    let spotId: String
    let name: String
    /// 公開してよい座標（約1km）。無いスポットは写真の位置のまま
    let coords: Photo.Coords?
    /// 開いたときに、この観光スポットの写真が0枚と読めていた（札 #710 の案7）。投稿のあと「〇〇の最初の1枚になりました」と言う
    var announcesFirst = false

    init(spotId: String, name: String, coords: Photo.Coords?) {
        self.spotId = spotId
        self.name = name
        self.coords = coords
    }

    init(_ spot: OfficialSpot) {
        self.init(spotId: spot.spotId, name: spot.name, coords: spot.coords)
    }

    /// 「最初の1枚」と言ってよい行き先にする（札 #710 の案7）
    func announcing(_ first: Bool) -> UploadSpotTarget {
        var target = self
        target.announcesFirst = first
        return target
    }

    /// 写真の位置がスポットからこれより離れていたら、そのスポットの写真とみなさない
    /// （別の旅の写真を混ぜて選んだとき）。スポットの座標は約1kmに丸めてあり、
    /// 遠くから撮る景色（富士山・雲海）もあるので広めに取る
    static let nearbyKm = 10.0

    /// この写真をスポットの写真として扱うか。**位置の無い写真は扱う**（本人がスポットの
    /// 画面から選んだ）。位置があってスポットから遠い写真は普通の投稿として扱う
    func covers(_ prepared: ImagePreparer.Prepared) -> Bool {
        guard let taken = prepared.coords, let coords else { return true }
        return TravelDistance.kilometers(from: taken, to: coords) <= Self.nearbyKm
    }

    /// 送る `spotId`。次のどれかなら付けない:
    /// - 本人が撮影地を空にした（場所を伏せたのに、紐付けで分かってしまう）
    /// - 撮影地からスポットの名前が消えた（別の場所に書き換えた＝このスポットで撮っていない）
    ///
    /// **名前を含んでいればよい**——「高屋神社, 香川」のように県を足しただけで外すと、
    /// 帯は出たままなのに黙って紐付けが消える
    static func spotIdToSend(_ target: UploadSpotTarget?, for item: PendingPhoto) -> String? {
        guard let target, !item.locationClearedByUser, item.location.contains(target.name) else { return nil }
        return target.spotId
    }

    /// 送る `spotId`（投稿全体の行き先＋写真ごとに撮影地の欄で選んだ撮影スポット・2026-10-14）。
    ///
    /// **写真ごとに選んだスポット（`PendingPhoto.pickedSpot`）が先。** その写真の撮影地の欄で本人が
    /// 台帳の候補を選んだので、画面の行き先より具体的（「高屋」の画面から開いて「高屋神社」を選んだら
    /// 高屋神社・2026-10-14 のレビュー）。選んでいない・外れたときは、スポットの画面から開いた行き先。
    /// どちらも同じ条件（`spotIdToSend(_:for:)`）——撮影地を空にした・名前の消えた書き換えでは付けない
    static func spotIdToSend(screen target: UploadSpotTarget?, for item: PendingPhoto) -> String? {
        spotIdToSend(item.pickedSpot, for: item) ?? spotIdToSend(target, for: item)
    }

    /// スポットの頁に「投稿しました」を出してよい1枚か。**その画面のスポットの `spotId` で送った
    /// ときだけ**（写真ごとに別のスポットを選んだ投稿は、開いた頁の一覧には並ばない）
    static func countsForScreen(sentSpotId: String?, screen: UploadSpotTarget?, published: Bool,
                                everyone: Bool) -> Bool {
        guard let sentSpotId, let screen, published, everyone else { return false }
        return sentSpotId == screen.spotId
    }

    /// 撮影地の欄を書き換えたあとも、選んだ撮影スポットを持っておくか。
    /// **選んだ名前のままのときだけ**（手で書き換えたら外す・座標の `PlacePick.keepsCoords` と同じ線）
    static func keepsPicked(_ picked: UploadSpotTarget?, typed: String) -> Bool {
        guard let picked else { return false }
        return typed == picked.name
    }
}

/// 投稿画面の帯のサムネ（無編集の絵・2026-10-03）。
///
/// 帯は 96×120pt。3倍の画面で長い辺 360px あれば足りる——編集後のサムネ
/// （`UploadViewModel.renderStripPreview`）と同じ大きさにそろえる
enum StripThumb {
    static let maxPixelSize = 360

    /// どのデータから作るか。**一覧用のサムネ（512px）があればそれ**——1920px の本体を読まずに済む。
    /// 無ければ（カメラ・旅の写真で作れなかった）本体から
    static func source(for prepared: ImagePreparer.Prepared) -> Data {
        prepared.thumbnail ?? prepared.data
    }

    /// ImageIO の縮小（`ImagePreparer.downsampledImage`）で長い辺 `maxPixelSize` に作る。
    /// 全部を読み込んでから縮めない。**画面の処理の外で呼ぶ**。読めなければ nil
    static func make(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0 else { return nil }
        return ImagePreparer.downsampledImage(source: source, maxPixelSize: maxPixelSize)
    }

    /// 縮めた絵を UIImage にする口（`make` の包み）。投稿の帯の `makeStripThumb` の初期値
    static let makeImage: @Sendable (Data) -> UIImage? = { data in
        make(from: data).map { UIImage(cgImage: $0) }
    }

    /// 帯の絵を**画面の処理の外で**作る（`source` を選び、`make` で縮める）。
    /// 投稿の帯と、ストーリー作成の下の並び（2026-10-21）が使う。読めなければ nil
    static func image(for prepared: ImagePreparer.Prepared,
                      make: @escaping @Sendable (Data) -> UIImage? = makeImage) async -> UIImage? {
        let data = source(for: prepared)
        return await Task.detached(priority: .userInitiated) { make(data) }.value
    }
}

/// 投稿を待っている1枚。
///
/// **題・説明・撮影地は写真ごと**（Web の投稿画面と同じ）。タグ・カテゴリ・
/// 公開／下書き・アルバム・曲は**まとめて同じもの**を付ける——まとめて上げる
/// のは「同じ旅の写真」なので、そこが割れると選び直す手間の方が大きい。
struct PendingPhoto: Identifiable {
    let id = UUID()
    fileprivate(set) var prepared: ImagePreparer.Prepared
    /// 日常の間に選んだので、まだ位置を読んでいない写真。旅へ替えたら読む（`UploadViewModel.readLocations`）
    fileprivate(set) var locationUnread = false
    var preview: Image?
    var title = ""
    var caption = ""
    /// 🔴 **入っていた撮影地を本人が空にしたら、座標も送らない。** 撮影地は写真の
    /// 位置から自動で入るので、自宅の地名を知られたくなくて消しても、座標（約1km）は
    /// 送られて地図に出ていた。**空にした操作だけを見る**——自動入力が間に合わない
    /// （選んですぐ投稿・圏外・候補なし）ときは Web と同じく座標を送る
    ///
    /// 2026-10-07 判断: **書き換えた撮影地にも、写真の座標を付けない**（`coordsToSend(spots:)`・
    /// 決まりは `PlaceCoordsRule`）。自宅の町の地名を「東京」に直しても、ピンは自宅のあたりに
    /// 立っていた。上の「空にした操作だけを見る」が守っているのは**欄が空のまま**の回（自動入力が
    /// 間に合わなかった）で、それは変えない——空の欄は今までどおり送る。文字が入っているときは、
    /// 写真から自動で入れた地名（`photoPlaceName`）のままか、写真の近くの撮影スポットを指すときだけ送る
    var location = "" {
        didSet {
            // 空白だけは空と同じに見る（送るときは trim で空になるのに、
            // 印だけ解けて座標が送られていた）
            let now = location.trimmingCharacters(in: .whitespacesAndNewlines)
            let before = oldValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if now.isEmpty, !before.isEmpty { locationClearedByUser = true }
            else if !now.isEmpty { locationClearedByUser = false }
        }
    }
    /// 撮影地を候補から選んだときに入る座標（写真の EXIF より優先）
    var pickedCoords: Photo.Coords?
    /// 撮影地の欄で台帳の撮影スポットの候補を選んだときのスポット（2026-10-14）。保存で `spotId` を付け、
    /// そのスポットの頁の「この場所の写真」に並ぶ。**手で書き換えたら外す**（`PlaceSearchField`）
    var pickedSpot: UploadSpotTarget?
    /// 「写真の近くの場所」のチップで選んだ場所。ほかの写真へ写すときに、場所の座標から写真ごとに作り直す（2026-12-22）。
    /// 撮影地の字がこの名前のままの間だけ使う（書き換えたら効かない・`sharedPickedCoords`）
    var pickedNearby: NearbyPlace?
    /// ライブラリから選んだ写真の印（カメラで撮った分・下書きから戻した分は nil）。写真の一覧（`LibraryGrid`）から
    /// 選んだ分も、端末の写真の id から作って持つ（2026-12-21・「追加」で開いたときに印が付く）。
    /// 選び直しのときに「まだ選ばれているか」を見るのに使う
    var pickerItem: PhotosPickerItem?
    /// 端末の写真の id（カメラで撮った分は nil）。`pickerItem` と違い、旅の投稿の下書きや控えから戻した写真も持つ
    /// ——どの写真を送っているかを、旅の下書きの札が見る（`TripDraftShelf.heldShotIds`・2026-12-29）
    var libraryId: String?

    /// 入っていた撮影地を空にしたか（`location` の didSet だけが書く）
    private(set) var locationClearedByUser = false

    /// 写真の位置から自動で入れた地名（座標から引いた地名）。**`fillAutomatically` だけが書く**。
    /// 欄がこれと同じ間は、写真の座標を送る（2026-10-07 判断）。スポットから開いた回のスポット名は
    /// 写真から引いた名前ではないので入れない（`coordsToSend(spot:spots:)` が決める）
    private(set) var photoPlaceName: String?

    /// 写真の位置から引いた地名を入れる（人の入力と区別するため、自動の値はここを通す）
    mutating func fillAutomatically(_ name: String) {
        photoPlaceName = name
        location = name
    }

    /// 下書きから撮影地を戻す（`UploadViewModel.restoreDraft`・2026-10-11）。**自動で入れた地名と
    /// 空にした印も戻す**——欄の文字だけ戻すと、自動の地名が「人が書いた地名」になって座標が落ち、
    /// 空にした写真の座標がまた送られる（`PlaceCoordsRule`）
    mutating func restorePlace(location: String, photoPlaceName: String?, clearedByUser: Bool) {
        self.location = location
        self.photoPlaceName = photoPlaceName
        locationClearedByUser = clearedByUser
    }

    /// `PlaceCoordsRule` の (a)(b): **欄が空（自動入力が間に合わなかった）か、自動で入れた地名を
    /// 一字も変えていない**。空にした回は `locationClearedByUser` が止める
    var keepsPhotoCoords: Bool {
        let now = location.trimmingCharacters(in: .whitespacesAndNewlines)
        if now.isEmpty { return true }
        return now == photoPlaceName?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: 写真の編集（Phase 2・2026-10-02）

    /// 編集のレシピ。**写真ごと**（別の写真には効かない）。無編集なら `prepared` をそのまま送る
    var recipe: PhotoRecipe = .identity
    /// 編集の元（選んだときの原本の一時ファイル・`PhotoEditSources`）。
    /// 無ければ整えた本体（`prepared.data`）を元にする——旅の写真から来た分（選ぶ画面が整えてから
    /// 渡す）と、一時ファイルを書けなかった分
    var editSource: URL?
    /// 編集後の見本（帯のサムネ）。無編集・まだ描けていなければ nil（元の `preview` を出す）
    var editedPreview: Image?
    /// `editedPreview` の縦横比（幅 ÷ 高さ。切り抜きで原本と変わる）
    var editedRatio: Double?

    /// 帯に出す絵。編集してあれば編集後
    var stripPreview: Image? {
        recipe.isIdentity ? preview : (editedPreview ?? preview)
    }

    /// 帯のサムネに付ける札（プリセット名か「調整」）。無編集なら nil
    var editBadge: String? { PhotoEditBadge.text(for: recipe) }

    /// 編集の元の中身を読む口。**画面の処理の外で呼ぶ**（数 MB）。一時ファイルが読めなければ整えた本体。
    /// 読むものだけを持つ（写真の行そのもの＝画面の絵を抱えたまま処理の外へ渡さない）
    var editSourceReader: @Sendable () -> Data {
        let url = editSource
        let fallback = prepared.data
        return { url.flatMap { try? Data(contentsOf: $0) } ?? fallback }
    }

    /// 送る座標。空にした撮影地の座標は送らない。
    /// **候補から選んだ地名の座標（`pickedCoords`）は送る**——人が選んだ場所なので。
    /// 写真の座標は `PlaceCoordsRule` の (a)(b)(c) のときだけ（2026-10-07 判断）。
    /// `spots` は撮影スポットの索引（(c) を見る。無ければ空＝(c) は当たらない）
    func coordsToSend(spots: [OfficialSpot], attachesPhotoLocation: Bool = true) -> Photo.Coords? {
        if locationClearedByUser { return nil }
        // 「撮影地の位置を付ける」がオフ（2026-10-18 判断・`UploadLocationPreference`）: 写真の位置は送らない。
        // 本人が候補から選んだ場所の座標だけ（`chosenPlaceCoords`）
        guard attachesPhotoLocation else { return chosenPlaceCoords }
        if let pickedCoords { return pickedCoords }
        if keepsPhotoCoords || PlaceCoordsRule.namesSpotNear(location, photo: prepared.coords, spots: spots) {
            return prepared.coords
        }
        return nil
    }

    /// 索引が無いと (c) を決められない写真か（送る前に索引を待つかどうか・`PlaceCoordsRule.index`）
    var needsSpotIndex: Bool {
        !locationClearedByUser && pickedCoords == nil && prepared.coords != nil && !keepsPhotoCoords
    }

    /// 「撮影地の位置を付ける」がオフのときに送る座標（2026-10-18 判断）。**本人が候補から選んだ場所の座標だけ。**
    ///
    /// - 地名の候補を選んだ: その地名の座標（サーバーで約1kmに丸め済み・写真の位置ではない）
    /// - 撮影スポットの候補を選んだ: **スポットの座標**。選んだときは、写真がスポットの近くだと写真の座標が
    ///   `pickedCoords` に入る（`PlaceSpotSuggestions.coordsAfterPicking`）ので、そのまま送ると写真の位置が出る
    /// - 自動で入れた地名・手で書いた地名: 送らない（Web のオフと同じ——サーバーが地名からおおよその位置を引くのは今までどおり）
    /// - 選んだ座標が写真の位置と同じで、どのスポットを選んだか分からない（下書きはスポットを残さない）: 送らない。
    ///   写真の近くのスポットを選んだ回の写真の座標と見分けが付かないので、写真の位置を出さない側に倒す
    var chosenPlaceCoords: Photo.Coords? {
        guard let pickedCoords else { return nil }
        if let pickedSpot { return pickedSpot.coords }
        return pickedCoords == prepared.coords ? nil : pickedCoords
    }

    /// スポットから開いた投稿で送る座標。**位置の無い写真は、スポットに紐付くあいだ
    /// スポットの座標を送る。**
    ///
    /// 以前は `pickedCoords` に入れていたが、撮影地の欄は文字が変わると
    /// `pickedCoords` を捨てる（`PlaceSearchField`）ので、「高屋神社, 香川」と足しただけで
    /// `spotId` は付いたままピンだけ消えていた。紐付けと同じ条件（`spotIdToSend`）で決める
    ///
    /// 2026-10-07（`PlaceCoordsRule`）: **スポットに紐付くあいだ**（スポット名のまま・「高屋神社, 香川」と
    /// 県を足した）は、人が選んだスポットとして扱う——写真がスポットの 5km 以内なら写真の座標、
    /// 遠い・位置の無い写真はスポットの座標（`coordsForPickedSpot`）
    ///
    /// 2026-10-18: 「撮影地の位置を付ける」がオフなら、写真の位置は使わない——スポットに紐付くあいだは
    /// **スポットの座標**（写真が近くても写真の座標にしない）
    func coordsToSend(spot: UploadSpotTarget?, spots: [OfficialSpot] = [],
                      attachesPhotoLocation: Bool = true) -> Photo.Coords? {
        if let coords = coordsToSend(spots: spots, attachesPhotoLocation: attachesPhotoLocation) { return coords }
        guard let spot, UploadSpotTarget.spotIdToSend(spot, for: self) != nil else { return nil }
        return PlaceCoordsRule.coordsForPickedSpot(spot.coords, photo: attachesPhotoLocation ? prepared.coords : nil)
    }

    /// 1組だけ書いた撮影地・題・説明を写す（2026-11-18・案 B3・`UploadSharedFields`）。
    ///
    /// 撮影地は**写した元の扱いのまま**写す。ただし元もこの写真も自動の地名のままなら、この写真の地名を残す（下の 🔴）。
    /// 元が写真の位置から自動で入れた地名で、この写真にまだ地名が無ければ、この写真でも自動の地名として扱い
    /// （この写真の座標を送る・`PlaceCoordsRule` の (a)）、元が候補から選んだ場所なら選んだ座標とスポットも写す。
    /// 元で空にした印も写す（空にした撮影地の座標は送らない）。写さない回は `takesPlace(from:)`
    mutating func copySharedFields(from source: PendingPhoto) {
        title = source.title
        caption = source.caption
        guard takesPlace(from: source) else { return }
        restorePlace(location: source.location,
                     photoPlaceName: source.hasAutomaticPlace ? source.location : nil,
                     clearedByUser: source.locationClearedByUser)
        pickedSpot = source.pickedSpot
        pickedNearby = source.pickedNearby
        pickedCoords = Self.sharedPickedCoords(from: source, to: prepared.coords)
    }

    /// 撮影地が、写真の位置から自動で入れた地名のままか
    private var hasAutomaticPlace: Bool { !location.isEmpty && photoPlaceName == location }

    /// 撮影地がまだ入っていないか。**本人が空にした回・候補から場所を選んだ回は「入っていない」に数えない**
    var hasNoPlace: Bool {
        location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !locationClearedByUser && pickedCoords == nil
    }

    /// `source` の撮影地をこの写真に写すか（題と説明はいつも写す）
    func takesPlace(from source: PendingPhoto) -> Bool {
        // 🔴 **元に撮影地が入っていないなら写さない**（2026-12-25）。位置の無い写真が先頭だと、ほかの写真に
        // 自動で入った撮影地まで空で上書きしていた。本人が空にした回（`locationClearedByUser`）は今までどおり写す
        if source.hasNoPlace { return false }
        // 🔴 **元もこの写真も「写真の位置から自動で入れた地名」のままなら、この写真の地名を残す**（2026-12-21・#1011）。
        // 本人は撮影地を書いていないので、写すものが無い。前は1枚目の自動の地名で上書きし、しかも「自動の地名」の
        // 扱いのまま送っていた——何か所も回った10枚が、全部1枚目の町の名前で公開されていた。
        // 本人が1枚目の撮影地を書き直した・候補から選んだ・空にしたときは、今までどおり全部に写す
        return !(source.hasAutomaticPlace && hasAutomaticPlace && !locationClearedByUser)
    }

    /// 写す先の「選んだ場所の座標」（2026-11-18 確かめ役の指摘）。🔴 **写す元の写真の位置を、ほかの写真に載せない**:
    /// - 元が撮影スポットを選んだ: 写す先の写真ごとに作り直す（スポットの近くならその写真の位置、遠ければスポットの位置・`PlaceCoordsRule`）
    /// - 元の座標が元の写真の位置と同じ（写真の近くのスポットを選んだが、下書き・控えから戻してスポットが分からない）: 写さない
    /// - それ以外（地名の候補を選んだ）: その地名の座標をそのまま写す（写真の位置ではない）
    static func sharedPickedCoords(from source: PendingPhoto, to photo: Photo.Coords?) -> Photo.Coords? {
        if let spot = source.pickedSpot {
            return PlaceCoordsRule.coordsForPickedSpot(spot.coords, photo: photo)
        }
        // 写真の近くの場所を選んだ: 観光スポットと同じく、写す先の写真ごとに作り直す。前は元の写真の位置と同じ座標が
        // 入っているので写さず、まとめて投稿した2枚目から地図のピンが付かなかった（2026-12-22）
        if let place = source.pickedNearby, source.pickedCoords != nil, place.label == source.location {
            return PlaceCoordsRule.coordsForPickedSpot(place.coordsToSend, photo: photo)
        }
        guard let picked = source.pickedCoords, picked != source.prepared.coords else { return nil }
        return picked
    }

    /// 候補から入れた撮影地を外して、押す前に戻す（`UploadPlaceCandidatesModel.undoPick`・2026-12-26）
    mutating func dropPickedPlace(clearedByUser: Bool) {
        restorePlace(location: "", photoPlaceName: nil, clearedByUser: clearedByUser)
        pickedCoords = nil
        pickedSpot = nil
        pickedNearby = nil
    }

    /// 「撮影地の位置を付ける」をオフにしたときに、写真の位置から自動で入れた撮影地を外す（2026-10-18 判断）。
    /// **自動で入れた地名を一字も変えていないときだけ**（本人が直した・候補から選んだ・スポットの名前は残す）。
    /// 外したのは本人の「空にした」操作ではないので、空にした印は立てない（オンに戻すと引き直せる）
    mutating func dropAutomaticPlace() {
        let now = location.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let auto = photoPlaceName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !now.isEmpty, now == auto, pickedCoords == nil, pickedSpot == nil else { return }
        restorePlace(location: "", photoPlaceName: nil, clearedByUser: false)
    }
}

@MainActor
final class UploadViewModel: ObservableObject {

    /// **一度に選べる枚数。** 本当の上限はサーバーの1000枚
    /// （`api-user/src/photoLimit.ts`）だが、1枚ずつ題と説明を書く画面なので、
    /// 一度に扱う数はここで抑える（多すぎると、どれを書いているか見失う）。
    /// 画面の外（旅の写真を選ぶ画面の init）からも読むので MainActor に縛らない
    nonisolated static let maxSelection = 10

    /// 「追加」で OS の写真選びに渡す上限（2026-12-21）。写真選びは印の付いた写真も数えるので、引くのは
    /// **印の付かない写真**（カメラ・下書き・id の分からない写真）と、読めずに残っている一覧の写真だけ。
    /// 前はいつも10で、カメラの写真などと合わせると10枚を超えられた。1 を切ったら開かせない
    var pickerLimit: Int {
        // 1枚も並んでいない旅の下書きの分は引かない。別の写真を選べば忘れる（`endDraftTrip`）
        Self.maxSelection - (keepsOnlyTripDraft ? 0 : unreadableAssets.count) - items.filter { $0.pickerItem?.itemIdentifier == nil }.count
    }

    /// 「ライブラリから選ぶ」を開けるか。🔴 **写真の一覧の分を読んでいる間は開かせない**（2026-12-25）——
    /// 選び直すとその読み込みが止まり、開いている間に並んだ写真は印が無いので「外した」と読まれて消えていた
    var canOpenLibrary: Bool { pickerLimit >= 1 && !isLoadingLibraryAssets }

    /// 写真の一覧（`LibraryGrid`）で選んだ写真を読んでいる途中か
    var isLoadingLibraryAssets: Bool { !pendingAssets.isEmpty }

    /// 並んでいる写真が上限か（カメラで足させない）
    var isFull: Bool { items.count >= Self.maxSelection }

    /// スポットの画面から開いたときの行き先（`UploadSpotTarget`）。外すと普通の投稿に戻る
    @Published var spot: UploadSpotTarget?

    /// スポットを外す。スポットの座標は外した時点で送らなくなる（`coordsToSend(spot:)`）。
    /// 撮影地の名前は残す（本人が直せる。空にすると座標まで送らなくなる）
    ///
    /// 2026-10-31 判断（#425・Web の `autoOffFor` の帯の「外す」）: 外した帯が受け持っていた写真は、
    /// 自動の候補が同じ撮影スポットなら「切り」として外した印を書く（明示の操作）。Web は見ていた1枚だけだが、
    /// iOS の帯は投稿の全部の写真に付く（`spotBanner`）ので、帯が付いていた写真を外した写真として扱う。
    /// 帯の付いていなかった写真（撮影地からスポットの名前を消していた）には何も書かない
    func removeSpot() {
        if let spot {
            // 本人がもう切り替えた写真はそのまま（本人の切り替えが先・Web の `autoOffFor`）
            for item in items where UploadSpotTarget.spotIdToSend(spot, for: item) != nil && autoSpotDecisions[item.id] == nil {
                autoSpotDecisions[item.id] = SpotUploadAuto.Decision(off: true, spotId: spot.spotId)
            }
        }
        spot = nil
    }

    // MARK: - 撮影スポットの自動の候補（2026-10-31 判断・journey.photo-ios#425・Web の `spotUploadAuto.ts`）

    /// 候補を選ぶ索引を読む口（`/app/data/spot-match.json`・`UploadView` が `AppEnvironment.spots` を入れる）。
    /// 試験・既定は読まない
    var fetchSpotMatchIndex: @Sendable () async -> SpotMatchIndex? = { nil }
    /// 読めた索引（候補の名前を引く）。読めなければ nil のまま——自動では選ばない（投稿はできる）
    @Published private(set) var autoSpotIndex: SpotMatchIndex?
    private var autoSpotMatcher: SpotMatcher?
    private var autoSpotIndexAsked = false
    /// 本人が決めた写真（切り替え・撮影スポットの帯の「外す」）と、**どの撮影スポットについて決めたか**。
    /// 触っていない写真は入れない（何も書かない）。下書き・送信の控え・自動の書きかけにも残す
    /// （`UploadDraftStore.Item.spotAutoOff`・2026-10-31 確かめの指摘）
    @Published private(set) var autoSpotDecisions: [UUID: SpotUploadAuto.Decision] = [:]

    /// 索引を読みたいか。**撮影地・題・説明のどれかが入ってから**（約 400KB。入れない投稿では読まない・Web と同じ）
    var wantsAutoSpotIndex: Bool {
        !isDaily && items.contains { item in
            [item.location, item.title, item.caption].contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }

    /// 索引を1回だけ読む（読めなかった回も読み直さない・Web と同じ。投稿は止めない）
    func loadAutoSpotIndexIfNeeded() async {
        guard wantsAutoSpotIndex, !autoSpotIndexAsked else { return }
        autoSpotIndexAsked = true
        guard let index = await fetchSpotMatchIndex() else { return }
        // 候補に使う位置は送る座標（`coordsToSend`）。送るときに読む撮影スポットの索引（`PlaceCoordsRule` の (c)）を
        // 先に読んでおき、画面の候補と送るときの候補を同じ位置から出す（2026-10-31 確かめの指摘）。
        // 読めなくても候補は出す——送る直前に求め直し、違えば何も書かない（`makeDraft`）
        if spotIndexForSubmit.isEmpty, let rows = await fetchSpotIndex(), !rows.isEmpty {
            spotIndexForSubmit = rows
        }
        useAutoSpotIndex(index)
    }

    /// 索引を入れる（試験は通信せずにここから入れる）
    func useAutoSpotIndex(_ index: SpotMatchIndex) {
        autoSpotIndexAsked = true
        autoSpotMatcher = SpotMatcher(index: index)
        autoSpotAnswers = [:]
        autoSpotIndex = index
    }

    /// その写真の自動の候補。**撮影スポットの画面から来て、この写真にその `spotId` を送るときは出さない**
    /// （帯・撮影地の欄で選んだ撮影スポットが受け持つ）。位置は送る座標（あとで静的な生成が見るのと同じ）
    func autoSpotCandidate(for item: PendingPhoto) -> String? {
        guard !isDaily, UploadSpotTarget.spotIdToSend(screen: spot, for: item) == nil, let matcher = autoSpotMatcher else { return nil }
        let coords = item.coordsToSend(spot: spot, spots: spotIndexForSubmit, attachesPhotoLocation: usesLocation)
        // 2026-10-31 判断: 画面は描くたびに写真ごとに呼ぶ（1字打つたびに約 2,700 行を突き合わせない）。
        // 答えは入れたもので決まるので、入れたものを鍵に覚える
        let key = [item.location, item.title, item.caption, coords.map { "\($0.lat),\($0.lng)" } ?? ""]
            .joined(separator: "\u{1}")
        if let hit = autoSpotAnswers[key] { return hit }
        let answer = SpotUploadAuto.candidate(matcher: matcher, location: item.location, title: item.title,
                                              caption: item.caption, coords: coords)
        if autoSpotAnswers.count > 200 { autoSpotAnswers = [:] }
        autoSpotAnswers[key] = .some(answer)
        return answer
    }

    /// 入れたもの → 候補（`autoSpotCandidate` の覚え。索引を入れ直したら捨てる）
    private var autoSpotAnswers: [String: String?] = [:]

    /// その写真の「切り」（`SpotUploadAuto.offFor`）。触っていない写真は nil
    private func autoSpotOff(for item: PendingPhoto, candidate: String?) -> Bool? {
        SpotUploadAuto.offFor(autoSpotDecisions[item.id], candidate: candidate)
    }

    /// 撮影地の欄の下の切り替え（板 UploadIOS）。候補と名前が引けたときだけ
    struct AutoSpotRow: Equatable {
        let spotId: String
        let name: String
        let on: Bool
    }

    func autoSpotRow(for item: PendingPhoto) -> AutoSpotRow? {
        guard let spotId = autoSpotCandidate(for: item), let name = autoSpotIndex?.name(of: spotId) else { return nil }
        return AutoSpotRow(spotId: spotId, name: name, on: autoSpotOff(for: item, candidate: spotId) != true)
    }

    /// 本人が切り替えた（その写真だけ）。送っている間は変えさせない（送る中身は1枚ずつ作り直す）
    /// - Parameter spotId: 切り替えに出ていた撮影スポット（送るときの候補と違えば何も書かない）
    func setAutoSpot(_ on: Bool, for itemId: UUID, spotId: String) {
        guard !isWorking else { return }
        autoSpotDecisions[itemId] = SpotUploadAuto.Decision(off: !on, spotId: spotId)
    }

    @Published var pickerItems: [PhotosPickerItem] = [] {
        didSet {
            // 送信の後始末で選択を直しただけ（`setSelectionQuietly`）なら読み直さない
            guard !isSettingSelectionQuietly else { return }
            // **前の読み込みを捨ててから始める。** 重ねると、外したはずの
            // 写真まで待ち行列に残って一緒に投稿される
            loadTask?.cancel()
            let picked = pickerItems
            loadTask = Task { [weak self] in await self?.loadPicked(picked) }
        }
    }
    /// 投稿を待っている写真。**画面から直接書き換える**ので `var`
    @Published var items: [PendingPhoto] = [] {
        didSet {
            // 編集の元（一時ファイル）は、並びから居なくなった写真の分を消す
            // （外した・選び直した・投稿した・`reset()`。どの道でもここを通る）
            // 「取り消す」で戻せる間の1枚（`pendingRemoval`）の編集の元も残す
            let inUse = Set(items.compactMap(\.editSource) + [pendingRemoval?.item.editSource].compactMap { $0 })
            if inUse != editSources.urls { editSources.keep(only: inUse) }
            // 写真の並びが変わったら「n枚目からもう一度」は下ろす（番号が今の並びと合わなくなる・2026-11-12）
            if resendFrom != nil,
               !UploadSummary.keepsResend(old: oldValue.map(\.id), new: items.map(\.id)) {
                resendFrom = nil
            }
        }
    }

    /// 投稿の欄（撮影地・題・説明）が書く、写真1枚への窓。**並びの番号でなく id で引く**（2026-11-15 判断・札 #616）。
    ///
    /// 前は `ForEach($model.items)` の窓（番号で引く）を欄に渡していた。題を打って確定しないまま（キーボードが
    /// 出たまま）「投稿する」を押すと、上がった写真が `items` から外れたあとに欄が字を確定させて窓を読み、
    /// 外れた番号を引いて落ちていた（Mac run 1364・1365 の落ちた記録: `PlatformTextFieldCoordinator.textChanged`
    /// → `Binding<A>.subscript.getter` → `Array._checkSubscript`。どちらも題の欄に焦点があるまま投稿した回）。
    /// 外れた写真は最後に描いた値を返し、書き込みは捨てる（`StoryComposerView.typingBinding` と同じ形）
    func photoBinding(_ shown: PendingPhoto) -> Binding<PendingPhoto> {
        let id = shown.id
        return Binding(
            get: { [weak self] in self?.items.first { $0.id == id } ?? shown },
            set: { [weak self] value in
                guard let self, let index = self.items.firstIndex(where: { $0.id == id }) else { return }
                self.items[index] = value
            }
        )
    }

    /// 編集の元の一時ファイル。画面を閉じたら（`deinit`）全部消す
    let editSources = PhotoEditSources()

    // ここから下は、まとめて同じものが付く
    @Published var song: Photo.Song?
    /// 「この写真を見て撮影」の元の写真（2026-10-14・`InspiredBy`）。投稿の**1枚だけ**に付ける
    /// （`inspiredCarrier`・同じ人に通知を何度も送らない）。付け終える前なら下書きにも残す
    @Published var inspired: InspiredBy.Pick? {
        didSet { if inspired?.id != oldValue?.id { inspiredCarrier = InspiredBy.Carrier() } }
    }
    /// 元の写真を載せる1枚と、その保存が通ったか（`InspiredBy.Carrier`）。**届いたか分からない間は
    /// その1枚に載せたまま**、後ろの写真には載せない。`reset()`（全部上がった）と、元の写真を選び直したときに戻す
    private var inspiredCarrier = InspiredBy.Carrier<UUID>()
    @Published var tagsText = ""
    /// 最初から入れておくタグ（今日のテーマの「参加する」から来たとき・`UploadView`）。
    /// **入れるだけで、消せる**——決めつけない
    var initialTag: String?
    /// `initialTag` をもう入れたか。**一度だけ入れる**——`onAppear` は選択画面などから
    /// 戻るたびに呼ばれるので、印が無いと利用者が空にしたタグがまた入る
    private var appliedInitialTag = false

    /// 今日のテーマのタグを入れる（画面が出たとき）。既に何か打っていれば触らない
    func applyInitialTag() {
        guard let initialTag, !appliedInitialTag else { return }
        appliedInitialTag = true
        // 入れたタグは「最初から入っていたもの」として控える（書きかけ扱いにしない・main #86）
        if tagsText.isEmpty {
            tagsText = initialTag
            initialTagsText = initialTag
        }
    }
    /// **非公開で始める**（旅の写真からまとめて来たとき・`UploadView` の `startPrivate`）。
    /// 何年も前の旅を一度に出すので、まず自分だけに見える形で入れる。
    /// `reset()` はこの初期値に戻し、`hasDraft` はこれと同じ間は書きかけに数えない
    private(set) var startsPrivate = false
    /// 最初の写真（旅の写真）をもう入れたか。**一度だけ入れる**——`onAppear` は戻るたびに
    /// 呼ばれるので、印が無いと同じ写真が足される。`reset()` でも下ろさない
    /// （入れ直すと、上げたばかりの写真がもう一度並ぶ）
    private var appliedInitialPhotos = false
    /// 旅の写真の流れから来た投稿か（最初の写真を受けた）。束の印に `UploadGrouping.tripPrefix`
    /// を付ける——旅の記録の一冊になるのはこの束だけ。`reset()` でも下ろさない（同じ画面の続き）。
    /// **いつも1つの投稿にまとめる**（`groupsForSubmit`）。
    /// 写真を全部入れ替えても `trip-` が付くのは、画面が旅の流れのままなので意図どおり（2026-10-02 判断）。
    /// 例外は投稿の入口の「旅の下書き」から来た回（`tripPlan`）だけ。一覧に戻って別の写真を選び直したら、
    /// ふつうの投稿に戻す（`endDraftTrip`・2026-12-27 判断）
    ///
    /// 旅の写真からの投稿の下書きを開き直した画面も同じ（`UploadDraftStore.Draft.fromTrip`・2026-12-25）
    private(set) var fromTripImport = false
    /// この投稿の旅（見直しの画面から来た回と、その下書き、控えを開き直した回・`TripPostPlan`）。読んでいる間は、撮影日の無い
    /// 写真に写真アプリの日を入れ（`ImagePreparer.fillingTakenDate`）、決まった撮影地を入れる。送り終えたあとは、一冊とホームの札が見る。
    /// 写真を外したり文を直したりした分は、送り始めるときに合わせる（`settleTripPlan`）
    var tripPlan: TripPostPlan?

    /// 残っているのは、読めなかった・読むのをやめた旅の下書きの写真だけか（並んでいる写真も、写真選びの分も無い）
    private var keepsOnlyTripDraft: Bool { tripPlan != nil && items.isEmpty && unreadable.isEmpty }

    /// 旅の下書きの写真が1枚も並ばなかったときの、旅と選んだ写真（選んだ順）。一覧の段が「もう一度」を出す
    var unreadDraft: TripPostPlan? {
        guard var plan = tripPlan, items.isEmpty, !unreadableAssets.isEmpty, canRetryUnreadable else { return nil }
        plan.shotIds = unreadableAssets
        // 読み直すと見直しの公開範囲を入れ直すので、この画面で本人が替えた分を写しておく（黙って「全体に公開」へ戻さない）
        plan.published = published
        plan.audience = audience
        return plan
    }

    /// 旅の下書きをやめて、ふつうの投稿に戻す（写真が1枚も無い所から、別の写真を選んだ・別の下書きを開いた）。
    /// 旅の下書きから来た回でなければ何もしない（`fromTripImport` の注記）
    ///
    /// 送り始めるときにも呼ぶ（`settleTripPlan`）ので、公開範囲には触らない（押したあとに、見えない所で変えない）
    func endDraftTrip() {
        guard let plan = tripPlan else { return }
        // 旅の束に、旅でない写真を入れない
        if groupId == plan.groupId { groupId = nil }
        tripPlan = nil
        fromTripImport = false
        for id in unreadableAssets { unreadableAnchors[id] = nil }
        unreadableAssets = []
    }

    /// 旅の下書きの写真が1枚も無い所から、別の写真を選んだ。ふつうの投稿に戻し、公開範囲も前に選んだ物で始める
    private func endDraftTripForNewPhotos() {
        guard tripPlan != nil else { return }
        endDraftTrip()
        restartAudience()
    }

    /// 送るときに束ねるか。**旅の流れではいつも束ねる**（「それぞれ別の投稿」にすると groupId が
    /// 付かず、非公開で始まった写真がどこの棚にも出なかった）
    /// 日常も、まとめて選んだ写真はいつも1つの投稿
    var groupsForSubmit: Bool { isDaily || fromTripImport || groupsAsOnePost }

    /// 公開範囲の初期値（`startsPrivate` の裏返し）
    var initialPublished: Bool { !startsPrivate }

    /// 開いたときの行き先（観光スポット）と写真を入れる。🔴 **行き先を写真より先に入れる**（2026-11-29・写真の無い観光スポットへの
    /// 誘い `FirstPhotoInvite`）: 写真を足すとき（`append`）に行き先があれば、撮影地をその観光スポットの名前にする。後から入れると
    /// 撮影地が写真から引いた地名のままで、`spotId` が付かない（`UploadSpotTarget.spotIdToSend` は撮影地に名前を含むときだけ付ける）
    func applyOpening(spot target: UploadSpotTarget?, photos: [ImagePreparer.Prepared], startPrivate: Bool,
                      notice: String? = nil) {
        if let target { spot = target }
        // 読めなかった枚数は、写真を入れる最初の1回だけ言う（曲やアルバムの画面から戻っても言い直さない）
        if let notice, !appliedInitialPhotos { errorMessage = notice }
        applyInitialPhotos(photos, startPrivate: startPrivate)
    }

    /// 旅の写真からまとめて来たときの初期値を入れる（画面が出たとき・一度だけ）。
    /// 2枚以上なら「1つの投稿にまとめる」にする（同じ旅の写真なので）。
    ///
    /// 写真は**整えてあるもの**（`LibraryTripPickView` が読みながら1枚ずつ `ImagePreparer` に通した。
    /// EXIF・GPS は落ちていて、撮影日と約1kmに丸めた座標を持つ）。**並びは渡した順のまま**
    func applyInitialPhotos(_ photos: [ImagePreparer.Prepared], startPrivate: Bool) {
        guard !appliedInitialPhotos else { return }
        appliedInitialPhotos = true
        startsPrivate = startPrivate
        if startPrivate { published = false }
        guard !photos.isEmpty else { return }
        fromTripImport = true
        if photos.count > 1 { groupsAsOnePost = true }
        for prepared in photos { append(prepared) }
    }

    /// 旅か日常か（2026-12-31 owner）。いつも旅から始まる
    @Published private(set) var isDaily = false
    /// 写真の位置を使うか。日常では、撮影地の設定がオンでも読まない、引かない、送らない
    var usesLocation: Bool { attachesLocation && !isDaily }
    /// 直前の「投稿する」が日常だったか（送り終えた知らせ・`PostUploadCenter`）
    private(set) var postedDaily = false
    /// 位置を読み直している仕事（日常から旅へ替えたとき）
    private var locationRead: Task<Void, Never>?

    /// 旅と日常を替えられるか。届いたか分からない写真、一部だけ上がった投稿の残りがある間は替えない（1つの投稿の中で割れる）
    var kindLocked: Bool {
        isWorking || visibilityLocked || resumesPost || items.contains { start.leftovers.contains($0.id) }
    }
    /// 送り始めた投稿の続きを開き直した（もう上がった写真があるかもしれない）
    private var resumesPost = false

    /// 上の「旅 日常」を出せる投稿か。旅の下書き、観光スポットの頁、今週のお題から来た投稿は、旅の投稿なので出さない
    var mayChooseKind: Bool { tripPlan == nil && spot == nil && initialTag == nil && !UploadGrouping.isTripGroup(groupId) }

    func chooseKind(daily: Bool) {
        guard daily != isDaily, !kindLocked else { return }
        isDaily = daily
        locationRead?.cancel()
        if daily {
            // 写真の位置から引いている地名を止め、自動で入れた地名を外す（書いた題と撮影地は、旅に戻したときのために残す）
            placeTasks.values.forEach { $0.cancel() }
            placeTasks = [:]
            for index in items.indices { items[index].dropAutomaticPlace() }
        } else {
            locationRead = Task { [weak self] in await self?.readLocations() }
        }
    }

    /// 日常の間に選んだ写真の位置を読んでから、撮影地を引く
    func readLocations() async {
        for item in items where item.locationUnread {
            let source = item.editSource
            let exact = await Task.detached(priority: .userInitiated) {
                source.flatMap { try? Data(contentsOf: $0) }.flatMap { ImagePreparer.placeHint(of: $0)?.exactCoords }
            }.value
            guard !Task.isCancelled, !isDaily else { return }
            var made = ImagePreparer.fillingLocation(item.prepared, from: exact)
            if let id = item.libraryId { made = await located(made, id: id) }
            guard !Task.isCancelled, !isDaily, let index = items.firstIndex(where: { $0.id == item.id }) else { return }
            items[index].prepared = made
            items[index].locationUnread = false
        }
        for item in items { startPlaceLookup(for: item) }
    }

    /// 公開範囲とカテゴリの始まりの値（`UploadViewModel+Start`）
    var start = UploadStart()
    /// 前に選んだ公開範囲の覚え。試験は差し替える
    var audiencePreference = UploadAudiencePreference()

    /// カテゴリ。**決まった選択肢から選ぶ**（`CategoryChoices`）
    @Published var category = ""
    @Published var published = true
    /// 公開範囲。**`published` が false のときは意味を持たない**
    /// （非公開は誰にも見えないので、絞りようが無い）。
    /// 送るのは `audienceToSend` 経由——画面が「公開」に戻すのを忘れても、
    /// 非公開の行に絞りの印が付かないようにする。
    @Published var audience: Audience = .everyone

    /// サーバーへ送る公開範囲。**非公開なら送らない。**
    var audienceToSend: Audience { published ? audience : .everyone }

    /// 🔴 **鍵を控えている写真（本体は置けたが保存が通ったか分からない）が1枚でもある間は、
    /// 公開範囲を変えさせない。**
    ///
    /// やり直しは前回の鍵で保存する（`UploadService.stage` の注記）。前回の保存が実は通っていて
    /// （応答だけ失われた）、今回の公開範囲が違うと、サーバーは画像の置き場が食い違うので
    /// 「保存済み」の 409 で断る（`upload.ts`）。以前はそこで行き詰まり、押し直しても 409 が続いた。
    /// 下書き↔公開も同じ行で選ぶので、まとめて止める（非公開にすると送る公開範囲も変わる）。
    /// その写真を外せば（`remove`）鍵も片付くが、**外すことは勧めない**——前の保存が通っていたら、
    /// 選び直して上げると同じ写真が2枚になる。勧めるのは「もう一度投稿する」
    /// （届いていれば同じ鍵の保存が通るか、「保存済み」の 409 で投稿済みとして外れる）
    var visibilityLocked: Bool { items.contains { isUnsure($0.id) } }

    /// 保存を送ったが、届いたか分からない写真か。本体を置いてあっても、サーバーが保存を断った写真（`refusedSaves`）は含めない
    private func isUnsure(_ photoId: UUID) -> Bool { staged[photoId] != nil && !refusedSaves.contains(photoId) }

    /// 公開範囲を変えられない理由（短い一言）。変えられるときは nil
    var visibilityLockReason: String? {
        visibilityLocked
            ? L("前の送信が届いている可能性があるため、公開範囲は変えられません。まず「投稿する」をもう一度押してください（届いていれば投稿済みになります）。何度押しても投稿できないときは、その写真を外してください",
                "Your last attempt may have gone through, so visibility can't be changed. Tap Post again first (if it went through, it will show as posted). If it keeps failing, remove that photo.")
            : nil
    }

    /// 公開範囲を選ぶ（画面の行から）。**錠が掛かっている・送っている間は何もしない**——ボタンの
    /// `.disabled` は次の描画まで効かない。送信は1枚ごとにその時点の値を読むので、送っている間に
    /// 変わると同じ束で割れる。`audience` が nil なら公開範囲は今のまま（非公開を選んだ）
    func chooseVisibility(published: Bool, audience: Audience?) {
        guard !visibilityLocked, !isWorking else { return }
        start.audienceDecided = true
        start.pickedAudience = true
        setVisibility(published: published, audience: audience)
    }

    private func setVisibility(published: Bool, audience: Audience?) {
        self.published = published
        if let audience { self.audience = audience }
    }
    /// 選んだ写真を**1つの投稿としてまとめる**か（モック8）。
    ///
    /// **行は1枚ずつのまま。** まとめても個別ページとサイトマップは
    /// 変わらない——写真1枚＝1ページがこのサイトの検索での面積なので、
    /// 1行にまとめると出せるページが減る。束ねるのは見せ方だけ。
    ///
    /// 2026-11-18 判断（案 B3「何枚かの投稿」・owner 採用）: **既定は「1つの投稿」**（前はまとめない）。
    /// 撮影地・題・説明は1組だけ書き、送るときに全部の写真に写す（`UploadSharedFields`）。2枚以上選んだときだけ選べる。
    /// 「それぞれ別の投稿」にした人は前と同じく写真ごとに書く
    @Published var groupsAsOnePost = true {
        didSet {
            // 別々で写真ごとに書いてから「1つの投稿」に戻した: 書いた値を畳んで隠さない（`hasOwnText`）
            if groupsAsOnePost, !oldValue, UploadSharedFields.hasOwnText(items) { writesPerPhoto = true }
        }
    }

    /// 「写真ごとに書く ›」を開いている（1つの投稿でも、写真ごとに撮影地・題・説明を書く）
    @Published var writesPerPhoto = false

    /// 撮影地・題・説明を1組だけにしているか（`UploadSharedFields.sharesFields`）
    var sharesFields: Bool { sharesFields(count: items.count) }
    /// 撮影地の欄を出し、候補を探す写真（1組だけ書く投稿では先頭だけ）。日常には欄が無く、候補も探さない
    var placeItems: [PendingPhoto] {
        if isDaily { return [] }
        return sharesFields ? Array(items.prefix(1)) : items
    }

    /// `count` 枚のとき、欄を1組にするか
    private func sharesFields(count: Int) -> Bool {
        // 2026-11-18（確かめ役の指摘）: 旅の写真からの投稿は1組に畳まない（何か所も回った旅が、全部1枚目の撮影地になる）
        UploadSharedFields.sharesFields(grouping: groupsAsOnePost && !fromTripImport, count: count, perPhoto: writesPerPhoto,
                                        ownText: UploadSharedFields.hasOwnText(items, countsCleared: false))
    }

    /// 「写真ごとに書く ›」を開く。**先頭の値を全部の写真に写してから開く**（1組で書いた値が、開いた先でも同じに見える）
    func openPerPhotoFields() {
        guard !writesPerPhoto, !isWorking else { return }
        applySharedFields()
        writesPerPhoto = true
    }

    /// 先頭の写真の撮影地・題・説明を、ほかの写真に写す（1組だけ書く間・送る直前と「写真ごとに書く」を開くとき）。
    func applySharedFields() {
        guard let first = items.first, items.count > 1 else { return }
        for index in items.indices.dropFirst() { copySharedFields(from: first, toIndex: index) }
    }

    /// 日常のひとことを、全部の写真に写す（欄は1つだけ）
    private func shareCaption() {
        guard let caption = items.first?.caption else { return }
        for index in items.indices { items[index].caption = caption }
    }

    /// 1組の欄を1枚に写す。**撮影地を写す回だけ**、その写真の撮影地の引き直しを止める
    /// （送っている途中に、写真の位置から引いた地名で上書きしない）。写さない写真は、自分の撮影地を引き続ける
    private func copySharedFields(from lead: PendingPhoto, toIndex index: Int) {
        if items[index].takesPlace(from: lead) {
            placeTasks[items[index].id]?.cancel()
            placeTasks[items[index].id] = nil
        }
        items[index].copySharedFields(from: lead)
    }

    /// この回の束の印。**送り始めるときに1つだけ作る**（旅の見直しから来た回は先に決まっている・`joinTripBook`）
    private(set) var groupId: String?

    /// 旅の一冊の束に入れる（同じ旅を前に載せていれば、その束・`TripDraftShelf.groupToContinue`）
    func joinTripBook(_ id: String) { groupId = id }
    /// 何回目の選択か。選び直した後に、前の読み込みの結果を混ぜないための目印
    private var pickGeneration = 0

    @Published private(set) var albums: [Album] = []
    @Published var selectedAlbumId: String?
    /// 開いたときから決まっている行き先（グループの「写真を足す」・2026-12-11・札 #875 の 6）。
    /// グループのアルバムは `GET /albums` にも端末の控えにも無いので、行き先の一覧に足して残す。
    /// 本人が選んだものではないので、これと同じ間は書きかけに数えない（`hasDraft`）。送ったあとも、これに戻す
    private(set) var presetAlbum: Album?
    /// 行き先がグループの写真なら、そのグループの id（送信の控えに残す・`UploadDraftStore.Draft.Destination`）
    private var presetGroupId: String?
    /// もう「投稿する」を押した行き先か（控えか、その続きを保存した下書きから戻した回も）。本人の下書きと書きかけにも行き先を残す
    private var keepsDestination = false
    /// 下書きや控えの行き先に替える前の、この画面の行き先（`take`）。次の投稿に、前の投稿のグループを引き継がない
    private var ownDestination: (album: Album?, groupId: String?, finished: (([Photo]) -> Void)?)?
    /// 控えの続きから送ったグループの写真を、会話に知らせる口（グループの画面から開いた回は `onSubmitFinished` が知らせる）
    var announceToGroup: ((_ groupId: String, _ saved: [Photo]) -> Void)?
    /// 選んだアルバムに入れなくなった（持ち主が消した・外された）。画面が端末の控え
    /// （`JoinedAlbumsStore`）から外す。外さないと行き先に残り続け、選ぶたびに全部落ちる
    var onAlbumGone: ((String) -> Void)?
    /// 保存が通った1枚（保存の応答の行）。下の「投稿」から開いた画面が `TabRouter` に渡し、
    /// マイページ・ホームが読み直しを待たずに先に並べる（`PostedPhotos`・2026-10-03）
    var onSaved: ((Photo) -> Void)?
    /// 1回の「投稿」で送り終えた（上がった写真をまとめて渡す。1枚も上がらなければ空）。
    /// グループの「写真を足す」が、全部を送り終えたときに1回だけ会話へ知らせるのに使う（2026-12-11・札 #875 の 6）
    var onSubmitFinished: (([Photo]) -> Void)?
    /// この送信で保存が通った写真の ID（初めての投稿の「この1枚をカバーに」・`CoverOfferStore.notePosted`・#304）
    private var savedPhotoIds: [String] = []
    /// この送信で保存が通った写真（保存の応答の行）。投稿の知らせが「行きたい場所に行けました」
    /// 「最初の1枚になりました」を決めるのに使う（札 #710 の案1・7・`PostUploadCenter.placeNotice`）
    private(set) var savedPhotos: [Photo] = []
    /// その写真の持ち主（保存の応答の行の `userId`。無ければ下書きの持ち主）
    private var savedPhotoOwner: String?
    /// 送信中。**読み込み中とは分ける**——一緒にすると、写真を選んでいる
    /// 間に「送信中… 0 / 2 枚目」と「残りをやめる」が出る
    @Published private(set) var isWorking = false
    @Published private(set) var isLoadingPicked = false
    /// カメラで撮った写真を整えている枚数。**整え終わるまで投稿させない**
    /// （押すと、撮った1枚だけが待ち行列に入る前に送信が始まり、画面に残る）
    @Published private(set) var preparingCaptures = 0
    /// 一度でも投稿できたか。**閉じる合図に使う**（待ち行列が空になった
    /// だけでは閉じない——選び直しの読み込み中も空になる）
    @Published private(set) var didPostAll = false
    /// 一緒に行った人（2026-12-21・最高の案 21h）。この投稿の写真全部に付ける。相手が認めるまで名前は2人にだけ見える
    @Published var companions: [FollowUser] = []
    /// 一緒に行った人を付ける口（画面が渡す。無ければ付けない）
    var companionService: CompanionService?
    /// 投稿のあとに共有カード（`postedCard`）を出すために、載せてよい写真（公開・全体に公開）の絵を控えるか。
    ///
    /// 1.1.83（資料「SNS をもっと SNS に」①・2026-11-12）: **投稿画面の「SNS にも載せる」の行は無くした。**
    /// 投稿のあとに毎回カードが出る（既定で動く・切り替えを入れなくてよい＝CLAUDE.md「直感的で簡単に」）ので、
    /// 画面からは変えない。端末にも覚えない（前に覚えた切りの値で、カードが出ない人を作らない）。
    /// 試験だけが切って、カードのための書き出しを数から外す
    @Published var shareToThreads = true
    /// 「撮影地の位置を付ける」（2026-10-18 判断・`UploadLocationPreference`）。投稿の全部の写真に効く（Web と同じ1つ）。
    ///
    /// - **オン**（既定・今までと同じ）: 写真の位置から撮影地を引いて入れ、写真の座標（約1kmに丸めた値）を送る
    /// - **オフ**: 写真の座標を送らない。撮影地も写真の位置から引かない——サーバーに座標を問い合わせない
    ///   （問い合わせる座標は端末で約1kmに丸めてあるが、オフは「写真の位置を使わない」なので問い合わせ自体をしない。
    ///   引いた地名は公開されるので、端末の中で引いて入れるのもしない。Web のオフと同じ）。
    ///   本人が候補から選んだ場所の座標だけ送る（`PendingPhoto.chosenPlaceCoords`）
    ///
    /// 画面から変えるのは `setAttachesLocation`（人ごとに覚えて、並んでいる写真にも当てる）
    @Published private(set) var attachesLocation = UploadLocationPreference.defaultValue
    /// 選んだ値の置き場（試験は差し替える）
    var locationPreference = UploadLocationPreference()
    /// 最近使った撮影地の置き場（試験は差し替える・2026-11-16 判断 A11）
    var recentPlaces = RecentSearchesStore.places()

    /// 位置情報の無い写真の、探し終えた撮影地の候補（見つからなければ空）。下書きに保存するときに一緒に残す（2026-12-26）
    private(set) var placeAnswers: [UUID: PlaceCandidates.Outcome] = [:]
    func notePlaceAnswer(_ answer: PlaceCandidates.Outcome, for id: UUID) { placeAnswers[id] = answer }
    /// この写真を AI に見せてよいか（送る直前にも確かめる）。写真の持ち主がいまの人（`userId`）で、送信中でなく、
    /// まだ画面にあって、撮影地が空のときだけ
    func mayShowToAI(_ id: UUID, userId: String?) -> Bool {
        guard !isWorking, usesLocation, let draftOwner, draftOwner == userId else { return false }
        return items.first { $0.id == id }?.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true
    }

    /// 下書きの間に見つけてあった候補（開き直した写真ごと。探し終えて無かった写真は空の配列）
    private(set) var savedPlaces: [UUID: [DraftPlaceStore.Place]] = [:]
    /// そのうち、AI にも見せてあった写真
    private(set) var savedAskedAI = Set<UUID>()
    /// 下書きの間に探したときの、読めた写真の広さ（`LibraryAccess.breadth`）
    private(set) var savedBreadth: [UUID: Int] = [:]
    /// 写真への許可の段（試験は差し替える）
    var libraryAccess: () -> StoryCameraRules.LibraryAccess = { PhotoLibrary.access }

    /// 下書きの写真を AI に見せてよいかを、こちらから1回だけ聞く係（試験は差し替える）
    var placeOffer = DraftPlaceOffer.shared

    /// 下書きに、撮った時刻と、もう見つけてある候補を添える
    private func savePlaces(in drafts: UploadDraftStore, for owner: String) {
        guard !isDaily, let saved = drafts.draft(for: owner)?.items, saved.count == items.count else { return }
        var records: [String: DraftPlaceStore.Record] = [:]
        for (photo, item) in zip(items, saved) {
            guard let key = item.key else { continue }
            // 撮った時刻は位置のある写真の分も残す（ほかの写真が「同じ頃か」を決める。位置は下書きにある約1kmの値だけ）
            var record = DraftPlaceStore.Record(takenAt: photo.prepared.placeHint?.takenAt,
                                                takenAtIsExact: photo.prepared.placeHint?.takenAtIsExact == true ? true : nil)
            if photo.prepared.coords == nil {
                record.places = placeAnswers[photo.id]?.found.map(DraftPlaceStore.Place.init) ?? savedPlaces[photo.id]
                let breadth = placeAnswers[photo.id]?.breadthToKeep ?? savedBreadth[photo.id] ?? 0
                if record.places != nil, breadth != 0 { record.libraryBreadth = breadth }
                if placeAnswers[photo.id]?.askedAI == true || savedAskedAI.contains(photo.id) { record.askedAI = true }
            }
            if record != .init() { records[key] = record }
        }
        drafts.places(for: owner)?.write(records)
    }

    /// 投稿を書く画面の撮影地の候補に出す、最近使った撮影地（新しい順）
    func recentPlaceNames() -> [String] {
        recentPlaces.words(userId: locationOwner ?? draftOwner)
    }

    /// 上がった写真の撮影地を覚える。古い順に覚えて、先頭の写真の撮影地がいちばん新しくなるようにする
    func rememberPlaces(_ places: [String], userId: String?) {
        guard let userId, !userId.isEmpty else { return }
        for place in places.reversed() { recentPlaces.remember(place, userId: userId) }
    }
    /// 選んだ値の持ち主（ログインしている人）。画面が `auth.userId` を入れる（`useLocationOwner`）
    private(set) var locationOwner: String?
    /// この画面で持ち主が一度でも決まったか（最初に決まったときだけ、待たせていた地名を引き始める）
    private var hadLocationOwner = false
    /// 持ち主を決めて、その人の値を読む。**人が替わったら前の人の値を使わない**（覚えが無ければオン）。
    /// 同じ人のままなら何もしない（画面は開くたび・戻るたびに呼ぶ）。
    ///
    /// 🔴 **ログアウト・期限切れ（`userId` が nil）では値を替えない**（2026-10-18 の見直し）。以前は既定のオンに
    /// 戻し、オフにしていた人の並べた写真の座標で地名を問い合わせていた。nil の間は書かない（画面の中だけの値）。
    /// **持ち主が替わって値を当てても、地名は問い合わせない**——問い合わせるのは、本人が切り替えを押したときと
    /// 写真を足したときだけ（`setAttachesLocation`・`append`）。オフに替わったときは問い合わせを止め、自動の地名を外す。
    ///
    /// 🔴 **持ち主が決まるまで（ログインの確かめ中で nil）は地名を引かない**（`startPlaceLookup`・2026-10-18 の再見直し）。
    /// その人の値が分からないうちに、オフの人の写真の座標を送らないため。**この画面で最初に持ち主が決まったときだけ**、
    /// その人がオンなら待たせていた写真を引き始める（人が替わったときは引かない——上の決まり）
    func useLocationOwner(_ userId: String?) {
        let id = (userId?.isEmpty ?? true) ? nil : userId
        guard id != locationOwner else { return }
        locationOwner = id
        guard let id else { return }
        let first = !hadLocationOwner
        hadLocationOwner = true
        applyAttachesLocation(locationPreference.attachesLocation(userId: id), looksUpPlaces: false)
        if first, attachesLocation {
            for item in items { startPlaceLookup(for: item) }
        }
    }

    /// 画面の切り替えから。持ち主の値として覚え、並んでいる写真にも当てる
    func setAttachesLocation(_ attaches: Bool) {
        locationPreference.set(attaches, userId: locationOwner)
        applyAttachesLocation(attaches, looksUpPlaces: true)
    }

    /// 値を替えて、並んでいる写真に当てる。
    /// - オフにした: 引いている最中の地名の問い合わせを止め、自動で入れた地名を外す（`dropAutomaticPlace`）
    /// - オンにした: `looksUpPlaces` のとき（本人が押した）だけ、撮影地が空の写真の地名を引き直す（`append` と同じ条件）
    private func applyAttachesLocation(_ attaches: Bool, looksUpPlaces: Bool) {
        let changed = attaches != attachesLocation
        attachesLocation = attaches
        guard changed else { return }
        if attaches {
            guard looksUpPlaces else { return }
            for item in items { startPlaceLookup(for: item) }
        } else {
            placeTasks.values.forEach { $0.cancel() }
            placeTasks = [:]
            for index in items.indices { items[index].dropAutomaticPlace() }
        }
    }

    /// 写真の位置から撮影地を引き始める（**待たない**——待つと、引き終わるまで投稿ボタンが押せない）。
    /// 「撮影地の位置を付ける」がオフ・持ち主がまだ決まっていない・位置の無い写真・本人が空にした・もう入っている・
    /// 引いている最中なら引かない
    private func startPlaceLookup(for item: PendingPhoto) {
        guard usesLocation, locationOwner != nil, let coords = item.prepared.coords, placeTasks[item.id] == nil,
              !item.locationClearedByUser,
              item.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let id = item.id
        placeTasks[id] = Task { [weak self] in
            await self?.fillPlaceName(for: id, lat: coords.lat, lng: coords.lng)
        }
    }

    /// 投稿のあとに出す共有カード（`PostedShareCard`）。**全部上がった回だけ**、`didPostAll` より先に立てる
    /// （画面は立っていれば閉じる代わりにカードの画面を出し、それを閉じてから閉じる）
    @Published var postedCard: PostedShareCard?
    /// カードの画面を出さない回（閉じるだけが2回続いた・`PostedCardHabit`）のカード。画面は閉じ、
    /// 「カードにする」付きの知らせだけを出す（`UploadView`）
    @Published private(set) var quietPostedCard: PostedShareCard?
    /// カードの画面を出すか（`PostedCardHabit.showsCard`）。試験でだけ差し替える
    var showsCardSheet: () -> Bool = { PostedCardHabit.showsCard() }
    /// 上がった写真のうち外へ渡してよいもの（公開・全体に公開）。やり直しをまたいで貯め、
    /// 全部上がったときに先頭の1枚を `postedCard` にする
    private var sharable: [(data: Data, photoId: String, title: String, description: String, location: String,
                            photo: Photo)] = []
    /// カードに使う1枚（この送信の先頭）。**控えるのも書き出し直すのもこの1枚だけ**（確かめ役の指摘・2026-11-12）。
    /// 前は全部の写真を控え、編集した写真を最大10枚書き出し直し、どれか1枚でも作り直せないと投稿画面が閉じなかった。
    /// カードは先頭の1枚しか使わないので、ほかの写真で書き出し・失敗を作らない
    private var cardLeadId: UUID?

    /// スポットのページに並ぶ形で上がった枚数（`spotId` 付き・公開・全体に公開）。
    /// スポットの画面が「投稿しました」を出すかを決める（並ばない投稿で言い切らない）
    @Published private(set) var postedToSpot = 0
    /// 編集した写真を書き出している間の進み（送り始める前・`exportAllEdited`）。書き出していなければ nil
    @Published private(set) var exportProgress: UploadEditRules.ExportProgress?
    /// 何枚目を上げているか（`0` は上げていない）。画面の「3 / 5 枚目」に使う
    @Published private(set) var uploadingIndex = 0 {
        didSet { if uploadingIndex != oldValue { onProgress?(uploadingIndex) } }
    }
    /// 何枚目を送り始めたか（`uploadingIndex`）を、画面の外の係（`PostUploadCenter`）へ知らせる口。
    /// 画面を閉じて裏で送っている間も、ホームの自分の輪が進み具合を出す（2026-11-18・案 B2）
    var onProgress: ((Int) -> Void)?
    @Published var errorMessage: String?
    /// **投稿が終わった回数・送れなかった回数**（画面がこれで触覚を1回だけ鳴らす・`UploadView`）。
    ///
    /// 2026-11-14 判断（点検「画面と手ざわり」・直したほうがよい）: 投稿は数秒〜数十秒かかり、その間に画面から目を離す。
    /// 終わっても共有カードの画面に替わるだけで、手には何も届かなかった。成功は `.success`、送れなかった写真が
    /// 残ったら `.error`。やめた回は鳴らさない。音や動きは足さない（系統の触覚は利用者が設定で切れる）
    @Published private(set) var postSucceededTicks = 0
    @Published private(set) var postFailedTicks = 0

    /// 投稿の終わりに鳴らす触覚（`postSucceededTicks`・`postFailedTicks`）。nil は鳴らさない
    enum SubmitHaptic: Equatable { case success, failure }

    /// 送り終えた結果から、鳴らす触覚を決める。**全部上がったら成功、送れなかった写真が1枚でもあれば失敗**。
    /// やめた回（`cancelled`）・何も送っていない回は鳴らさない
    static func submitHaptic(posted: Int, failed: Int, cancelled: Bool) -> SubmitHaptic? {
        if cancelled { return nil }
        if failed > 0 { return .failure }
        return posted > 0 ? .success : nil
    }

    /// 送れなかった写真があったとき、最初の1枚の番号（1 から・`UploadSummary.resendStart`）。
    /// 画面の「n枚目からもう一度」に使う（2026-11-12）。送り直し始めたら下ろす
    @Published private(set) var resendFrom: Int?

    private let uploads: UploadService
    private let albumService: AlbumService
    private let photoService: PhotoService
    private let discovery: DiscoveryService
    /// 引いている最中の地名の問い合わせ。写真を選び直したら捨てる
    /// 試験が「止めたか」を見るので読むだけ外に出す
    private(set) var placeTasks: [UUID: Task<Void, Never>] = [:]
    /// 途中でやめた。**残りを上げ始めない**
    private var cancelled = false

    /// 🔴 **送っている人が投稿の持ち主のままか**（裏の係 `PostUploadCenter` が渡す・2026-11-18 確かめ役の指摘）。
    /// 鍵は送るたびに今ログインしている人のものを取る（`AuthGateway.idToken()`）ので、送っている途中に人が替わると、
    /// 残りの写真が別の人の名前で上がる。**1枚ごとに見て、違えば止める**（写真と文は持ったまま・ストーリーの係と同じ）。nil なら見ない
    var ownerStillSignedIn: (() -> Bool)?
    /// 直近の送信を、持ち主でなくなったので止めた
    private(set) var stoppedForOwner = false
    /// 直近の失敗が「もう一度」では直らず、投稿の画面で直す要るもの（選んだアルバムが消えた・言葉の判定で断られた）
    private(set) var failureNeedsEditing = false
    /// 読み込み中の仕事。**選び直しが重ならないように、前のを捨てる**
    private var loadTask: Task<Void, Never>?
    /// 読めなかったライブラリの写真の印。**それだけでは読み直さない**——
    /// 新しく選び足したときに一緒に読み直す（`loadPicked` の注記）
    private var unreadable: Set<PhotosPickerItem> = []
    /// 前の送信で曲を付けられなかった枚数で、**まだ知らせに出ているもの**。
    /// 撮った写真が整って知らせを言い直すときに引き継ぐ（`UploadSummary.afterCapture`）
    /// ——その写真はもう並びに居ないので、消すと二度と伝わらない
    private var songFailuresShown = 0
    /// `pickerItems` を中から直している最中（`setSelectionQuietly`）
    private var isSettingSelectionQuietly = false
    /// 本体まで置けて、保存がまだ通っていない写真（`UploadService.stage` の注記）
    private let staged = StagedUploads()
    /// 本体は置いたが、サーバーが写真の行を書く前に保存を断った写真（言葉の判定・アルバムが無い）。投稿されていないと
    /// 分かっているので、公開範囲・編集・下書きの錠を掛けない。置いた本体はやり直しで使い回す
    private var refusedSaves: Set<UUID> = []
    /// 控えた鍵を置いたときの編集と、置いた絵の代表色と寸法（`UploadEditRules.reusesStaged`）。
    /// 鍵と同じ時に書き、同じ時に消す。やり直しは書き出し直さないので、代表色と寸法はここから採る
    private var stagedEdits: [UUID: (recipe: PhotoRecipe, dominantColor: String?, size: JPEGSize?)] = [:]
    /// 帯のサムネの編集後を描いている仕事（写真ごと。編集し直したら前のを捨てる）
    private var stripRenders: [UUID: Task<Void, Never>] = [:]
    /// 「ほかの写真も同じ色に」の元（`UploadViewModel+LookSpread`）
    @Published var lookOffer: LookOffer?
    /// ライブラリの写真を読む口。**試験でだけ差し替える**——シミュレータでは
    /// 本物の写真ライブラリに問い合わせるので、「読めなかった」回を決まった形で作れない
    var loadPickedData: (PhotosPickerItem) async throws -> Data? = { item in
        try await item.loadTransferable(type: Data.self)
    }

    /// ライブラリの写真1枚を読むのを待つ上限（秒）。過ぎたら「読めなかった」に回す（`AsyncTimeout.firstWithin`）。
    ///
    /// 🔴 **2026-10-03 判断: 60秒。** iCloud にしか無い写真は落としてくるので数十秒かかることがあり、
    /// 短いと読める写真まで落とす。いっぽう上限が無いと、返らない1枚のために「読み込み中」が解けず、
    /// 読めた写真まで投稿できないままだった（`canSubmit` は読み込み中は押させない）。
    /// 過ぎた写真は「もう一度読み込む」（`retryUnreadable`）で読み直せる。試験でだけ短くする
    var pickedLoadTimeout: TimeInterval = 60

    /// 画像を整える口（`ImagePreparer.prepare`）。**試験でだけ差し替える**——模型の ImageIO は
    /// 画像を読めないので、整った1枚を決まった形で作る。**画面の処理の外から呼ばれる**
    ///
    /// 既定は**一覧用の 512px も作る**（`withThumbnail: true`・保存の `thumbUrl` になる）
    var prepareData: @Sendable (Data) throws -> ImagePreparer.Prepared = { data in
        try ImagePreparer.prepare(data: data, fileName: "photo", withThumbnail: true)
    }

    /// 編集の元（原本）を一時ファイルに残す口（`PhotoEditSources.write`）。**画面の処理の外から呼ばれる。**
    /// 試験でだけ差し替える
    var keepEditSource: @Sendable (Data) -> URL? = { data in PhotoEditSources.write(data) }

    /// 編集した写真を、送る本体に書き出す口（`PhotoRenderer.exportPrepared`）。**画面の処理の外から呼ばれる。**
    /// 試験でだけ差し替える（模型の Core Image は描けない）
    var exportEdited: @Sendable (Data, PhotoRecipe, ImagePreparer.Prepared) throws -> ImagePreparer.Prepared = {
        source, recipe, base in
        try PhotoRenderer.shared.exportPrepared(source: source, recipe: recipe, base: base)
    }

    /// アプリが裏にいるか。試験でだけ差し替える
    var isInBackground: @MainActor () -> Bool = { UIApplication.shared.applicationState == .background }
    /// 前面に戻ったかを確かめ直す間隔
    var backgroundPollNanos: UInt64 = 300_000_000

    /// 帯のサムネの編集後を描く口。**画面の処理の外から呼ばれる。** 試験でだけ差し替える
    var renderStripPreview: @Sendable (Data, PhotoRecipe) -> UIImage? = { data, recipe in
        PhotoRenderer.shared.render(data: data, recipe: recipe, maxPixelSize: StripThumb.maxPixelSize)
            .map { UIImage(cgImage: $0) }
    }

    /// 帯のサムネ（無編集の絵）を作る口（`StripThumb.make`）。**画面の処理の外から呼ばれる。**
    /// 受け取るのは `StripThumb.source` が選んだデータ。試験でだけ差し替える
    var makeStripThumb: @Sendable (Data) -> UIImage? = StripThumb.makeImage

    /// 撮影スポットの索引を読む口（`UploadView` が `AppEnvironment.spots` を入れる）。試験・既定は読まない
    var fetchSpotIndex: @Sendable () async -> [OfficialSpot]? = { nil }
    /// 送るときに使う撮影スポットの索引（`submit` が読む・`PlaceCoordsRule`）
    private(set) var spotIndexForSubmit: [OfficialSpot] = []

    // MARK: - 題・説明・タグの候補（端末の AI・札 #622・2026-11-15 判断）

    /// 写真ごとの候補（整えたあと）。**欄には入れない**——画面が札として出し、押したときだけ入る
    @Published private(set) var postSuggestions: [UUID: PostSuggest.Result] = [:]
    /// 候補を作った材料の鍵（写真ごと。同じ材料で作り直さない）
    private var postSuggestKeys: [UUID: String] = [:]
    /// 候補を作る口（試験は差し替える）。端末の AI が使えない機種・OS では nil を返す（`PostSuggester.live`）
    var runPostSuggest: PostSuggester.Run = PostSuggester.live
    /// 写真の中身（Vision の分類）は写真ごとに1回だけ見る（撮影地が変わっても写真は同じ）。
    /// 確からしさも覚える——AI の材料（0.3）、題とタグに直に入れる型（0.6）、カテゴリ（`PhotoCategoryPick`）で下限が違う
    private var photoReadings: [UUID: [PhotoLabel]] = [:]
    /// 読んでいる途中の写真（題の候補とカテゴリが同時に頼んでも、読むのは1回）
    private var photoReadingTasks: [UUID: Task<[PhotoLabel], Never>] = [:]
    /// 写真の中身を読む口。試験は差し替える
    var readPhotoLabels: @Sendable (Data) async -> [PhotoLabel] = { await PostSuggester.readings(for: $0) }
    /// 候補の回数（1日20回かつ月300回・端末の中だけで数える・札 #658）。試験は差し替える
    var postSuggestQuota = OnDeviceAIQuota(OnDeviceAIQuota.postSuggest)
    /// 見本の候補（`-JPOnDeviceAI sample`・画面写真の試験）の回も数えるか。ふだんは数えない（同じ模擬機で流し直すと
    /// 上限に当たって絵が変わる）。上限の試験だけ true にする
    var postSuggestQuotaCountsSample = false
    private var postSuggestQuotaOn: Bool { OnDeviceAI.mode != .sample || postSuggestQuotaCountsSample }
    /// 上限に達して候補を出さなかった（候補の場所に小さく1行。投稿は止めない）
    @Published private(set) var postSuggestBlocked: OnDeviceAIQuota.Block?

    /// 端末の AI が使えるか。使えない機種では、題の候補だけを決まった文の型で作る
    /// （2026-12-19 板「最高の案」の案4・`PostTitleIdeas`。タグは `PostTagIdeas`。説明の候補は出さない。回数も数えない）
    var suggestsPosts: Bool { OnDeviceAI.isAvailable }

    /// 候補の材料（端末の中にあるものだけ: 撮影地・結んだ観光スポットと台帳の季節と時間帯・撮った日時）
    func postSuggestInput(for item: PendingPhoto) -> PostSuggest.Input {
        var input = PostSuggest.Input()
        input.place = item.location
        // 結んだ観光スポット: 本人が候補から選んだもの、なければ自動で結ぶ札がオンのもの
        var spotId: String?
        var spotCoords: Photo.Coords?
        if let picked = item.pickedSpot {
            input.spotName = picked.name
            spotCoords = picked.coords
            spotId = picked.spotId
        } else if let row = autoSpotRow(for: item), row.on {
            input.spotName = row.name
            spotId = row.spotId
        }
        if let spotId, let spot = spotIndexForSubmit.first(where: { $0.spotId == spotId }) {
            input.spotSeasons = spot.seasonKinds?.value ?? spot.seasonalGuide?.value.map(\.season) ?? []
            input.spotTimes = spot.timeKinds?.value ?? spot.timeOfDayGuide?.value.map(\.time) ?? []
            spotCoords = spotCoords ?? spot.coords
        }
        // 題に名前の出る場所の季節にする: 結んだ観光スポット、選んだ地名、写真の位置の順
        input.latitude = (spotCoords ?? item.pickedCoords ?? item.prepared.coords)?.lat
        input.takenOn = item.prepared.takenOn
        input.takenHour = PostSuggest.hour(fromExif: item.prepared.exif?.dateTimeOriginal)
        input.labels = PhotoLabel.names(photoReadings[item.id] ?? [], minimum: PostSuggest.labelConfidence)
        return input
    }

    /// 候補を作り直す鍵（画面の `.task(id:)` が見る）。AI か決まった文の型かも入れる（設定で Apple Intelligence を切り替えたら作り直す）
    func postSuggestKey(for item: PendingPhoto) -> String? {
        item.id.uuidString + "|" + (suggestsPosts ? "ai" : "template") + "|" + PostSuggest.key(postSuggestInput(for: item))
    }

    /// 1枚の候補を作る（材料が変わったときだけ）。失敗しても何も出さないだけ（投稿は止めない）
    func loadPostSuggestion(for id: UUID) async {
        guard let item = items.first(where: { $0.id == id }) else { return }
        let key = (suggestsPosts ? "ai|" : "template|") + PostSuggest.key(postSuggestInput(for: item))
        guard postSuggestKeys[id] != key else { return }
        guard suggestsPosts else {
            await loadTemplateTitles(for: item, key: key)
            return
        }
        // 札 #658: 上限に達していたら AI を呼ばず、候補を出さない（ダイアログは出さない）
        if postSuggestQuotaOn, let block = postSuggestQuota.blocked {
            postSuggestBlocked = block
            return
        }
        postSuggestKeys[id] = key
        // 写真の中身（Vision の分類）は写真ごとに1回だけ。試験の切り替え（`-JPOnDeviceAI`）の回は写真を読まない
        var filled = postSuggestInput(for: item)
        filled.labels = PhotoLabel.names(await photoReading(for: item), minimum: PostSuggest.labelConfidence)
        let result = await runPostSuggest(filled, nil)
        // 待っている間に材料が変わった・写真が外れた回は捨てる（新しい回が作り直す）
        guard postSuggestKeys[id] == key, items.contains(where: { $0.id == id }) else { return }
        postSuggestions[id] = result
        // 数えるのは候補を画面に出した回だけ（AI が答えなかった回は数えない）
        if result != nil, postSuggestQuotaOn { postSuggestQuota.count() }
    }

    /// 端末の AI が使えない機種の題とタグの候補（案4・`PostTitleIdeas`、`PostTagIdeas`）。AI を呼ばないので回数は数えない。
    /// 写っているものは確からしさ `PostTitleIdeas.labelConfidence` 以上の分類だけ
    private func loadTemplateTitles(for item: PendingPhoto, key: String) async {
        let id = item.id
        postSuggestKeys[id] = key
        var filled = postSuggestInput(for: item)
        filled.labels = PhotoLabel.names(await photoReading(for: item), minimum: PostTitleIdeas.labelConfidence)
        let titles = PostTitleIdeas.titles(filled)
        guard postSuggestKeys[id] == key, items.contains(where: { $0.id == id }) else { return }
        let made = PostSuggest.Result(titles: titles, tags: PostTagIdeas.tags(filled), fromTemplate: true)
        postSuggestions[id] = made.isEmpty ? nil : made
    }

    /// 写真の中身（Vision の分類、確からしい順）。写真ごとに1回だけ裏で読む。
    /// 試験の切り替え（`-JPOnDeviceAI`）の回は写真を読まない
    func photoReading(for item: PendingPhoto) async -> [PhotoLabel] {
        if let cached = photoReadings[item.id] { return cached }
        guard OnDeviceAI.mode == nil else { return [] }
        let reading: Task<[PhotoLabel], Never>
        if let running = photoReadingTasks[item.id] { reading = running } else {
            let read = readPhotoLabels
            let data = item.prepared.thumbnail ?? item.prepared.data
            reading = Task.detached(priority: .utility) { await read(data) }
            photoReadingTasks[item.id] = reading
        }
        let labels = await reading.value
        photoReadings[item.id] = labels
        photoReadingTasks[item.id] = nil
        return labels
    }

    /// 題の候補の場所に出す1行（上限に達して、この写真に候補が無いとき）
    func postSuggestLimitLine(for item: PendingPhoto) -> String? {
        guard suggestsPosts, postSuggestions[item.id] == nil, let block = postSuggestBlocked else { return nil }
        return postSuggestQuota.line(block)
    }

    /// 題の欄の下に出す候補（欄が空のときだけ）
    func titleSuggestions(for item: PendingPhoto) -> [String] {
        PostSuggest.showsTitles(postSuggestions[item.id], title: item.title)
    }

    /// 題の候補が決まった文の型で作ったものか（AI の使えない機種・札の印と下の1行を変える）
    func titleSuggestionsFromTemplate(for item: PendingPhoto) -> Bool {
        postSuggestions[item.id]?.fromTemplate == true
    }

    /// 説明の欄の下に出す候補（欄が空のときだけ）
    func captionSuggestion(for item: PendingPhoto) -> String? {
        PostSuggest.showsCaption(postSuggestions[item.id], caption: item.caption)
    }

    /// タグの候補（まとめて付くので、並んだ写真の候補を合わせて3つまで）。季節と時刻は、全部の写真に合うものだけ
    var suggestedTags: [String] {
        let results = items.map { postSuggestions[$0.id] }
        guard results.contains(where: { !($0?.tags ?? []).isEmpty }) else { return [] }
        let shots = items.count < 2 ? [] : items.map { item in
            PostTagIdeas.Shot(takenOn: item.prepared.takenOn, latitude: (item.pickedCoords ?? item.prepared.coords)?.lat,
                              hour: PostSuggest.hour(fromExif: item.prepared.exif?.dateTimeOriginal))
        }
        return PostSuggest.tags(results, shots: shots)
    }

    /// タグの候補が端末の AI のものか（札の印と読み上げを変える）
    var suggestedTagsFromAI: Bool {
        !items.contains { postSuggestions[$0.id]?.fromTemplate == true }
    }

    init(uploads: UploadService, albums: AlbumService, photos: PhotoService, discovery: DiscoveryService) {
        self.uploads = uploads
        self.albumService = albums
        self.photoService = photos
        self.discovery = discovery
    }

    /// **閉じたら、保存しなかった本体を片付ける。** 保存の失敗では片付けない
    /// （やり直しで同じ鍵を使う）ので、諦めて閉じた分はここで消す。
    /// 保存が実は通っていた鍵は、ふつうはサーバーが消さない（`discardUpload`）。
    /// ただし行の書き込みが遅れている間（API Gateway の 29 秒で切れたあとも
    /// Lambda は続く・利用者の索引は結果整合）は消えうる——窓は、保存の失敗の
    /// たびに消していた以前より狭い。塞ぐならサーバー側（確かめていない）
    deinit {
        editSources.removeAll()
        let keys = staged.removeAll()
        guard !keys.isEmpty else { return }
        let uploads = self.uploads
        Task {
            for key in keys { await uploads.discard(key: key) }
        }
    }

    /// アルバムは無いことの方が多い。**取れなくても投稿は止めない。**
    ///
    /// **参加しているアルバムも行き先に出す。** `GET /albums` は自分が
    /// 作ったものしか返さない（`albums.ts`）ので、端末が覚えている分
    /// （`JoinedAlbumsStore`）を足す。足さないと、招待された人は
    /// **そのアルバムに1枚も投稿できない**——サーバーは会員なら受け付ける
    /// （`upload.ts` の `isAlbumMember`）のに、選ぶ口が無いだけだった。
    func loadAlbums(joined: [JoinedAlbumsStore.Entry] = []) async {
        let mine = (try? await albumService.list()) ?? []
        let mineIds = Set(mine.map(\.id))
        let extra = joined
            .filter { !mineIds.contains($0.id) }
            .map { Album(id: $0.id, title: $0.title, createdAt: nil,
                         memberCount: nil, inviteToken: nil, inviteExpiresAt: nil) }
        let known = Set((mine + extra).map(\.id))
        albums = (presetAlbum.map { known.contains($0.id) ? [] : [$0] } ?? []) + mine + extra
    }

    /// 行き先のアルバムを決めて開く（`presetAlbum`）。開いた直後の状態は書きかけでも下書きでもない
    func preset(album: Album, groupId: String? = nil) {
        presetAlbum = album
        presetGroupId = groupId
        selectedAlbumId = album.id
        if !albums.contains(where: { $0.id == album.id }) { albums.insert(album, at: 0) }
    }

    /// 最初から入れたタグ（今日のテーマの「参加する」）。**本人が書いたものではない**ので、
    /// これと同じ間は書きかけに数えない（`hasDraft`）
    var initialTagsText = ""

    /// 閉じると消える書きかけがあるか。
    ///
    /// - **写真を選び始めたら**（読み込み中・カメラの準備中を含む。題・説明・撮影地は写真ごと）
    /// - 写真の前でも入れられる欄（タグ・曲・アルバム・公開範囲・カテゴリ）を**変えたら**。
    ///   写真ばかり見ていたので、写真を選ぶ前に入れたこれらが確認なしで消えていた（48b2481 のレビュー）
    /// 最初から入っているタグ・スポットの紐付けは本人が書いたものではないので数えない
    var hasDraft: Bool {
        // 下の長い式に足さない（型検査が重くなる）
        if !companions.isEmpty { return true }
        return !items.isEmpty || isLoadingPicked || preparingCaptures > 0 || isRestoringDraft
            // 読めなかった写真も選んだ写真（2026-12-06・札 #793）。読めた写真が無くても、確かめずに閉じて黙って失わない
            // 旅の下書きの分だけは数えない。閉じても「旅の下書き」に残っている
            || (!unreadableLibraryIds.isEmpty && !keepsOnlyTripDraft)
            // 公開範囲は初期値と比べる（旅の写真から来たときは非公開で始まる。
            // 投稿し終えて片付けた画面を「書きかけ」にしない）
            || song != nil || inspired != nil || selectedAlbumId != presetAlbum?.id || published != initialPublished
            || audience != startingAudience
            // 写真から入れたカテゴリは、本人が書いたものではない
            || (start.categoryDecided ? !category.isEmpty : category != start.category)
            // タグは**中身で**比べる（候補を足して外すと末尾に「, 」が残り、同じ中身が書きかけに見えた）
            || TagInput.parse(tagsText) != TagInput.parse(initialTagsText)
    }

    // MARK: 端末の下書き（2026-10-11・`UploadDraftStore`）

    /// 下書きの置き場。画面が渡す（試験は差し替える）。無ければ下書きは使わない。
    ///
    /// 2026-10-29（#400「下書きを複数持つ」）: 画面は **この画面の1件**（`Slot.entry(ID)`）を渡す——
    /// 新しい投稿は新しい ID（保存するまで記録は無い）、一覧から開いた下書きはその ID（`openEntry`）。
    /// 「下書きに保存」「この下書きを更新」はこの1件に書き、ほかの下書きには触らない
    var drafts: UploadDraftStore?
    /// 下書きの持ち主（ログインしている人）。**人ごとに分ける**——画面が `auth.userId` を入れる。
    /// 投稿の持ち主でもある（`PostUploadCenter.start` は持ち主の分からない投稿を受けない）
    var draftOwner: String?
    /// 持ち主がいたのに、ログインしている人が替わって外した（`noteSignedInUser`）
    private var ownerReleased = false

    /// ログインしている人が分かった・替わった（画面の `onChange(of: auth.userId)`）。
    ///
    /// 🔴 **2026-12-01: 画面を開いた時にまだ人が分かっていなかったら、分かった人を持ち主にする。**
    /// 起動直後の確認中（`AuthStore.isResolving`）に下の「投稿」から開くと、開いた時の持ち主が nil のまま残り、
    /// 前はここで nil を入れ直していた。写真は選べて「投稿する」も押せる見た目なのに、係（`PostUploadCenter.start`）が
    /// 持ち主の分からない投稿として受けず、何も送られなかった（owner「選べるけど投稿できないときある」の道の1つ）。
    /// **持ち主がいて別の人に替わったら外す**のは前のまま（前の人の写真を次の人の下書き・投稿にしない）。一度外したら、
    /// 同じ人が入り直しても戻さない（外したあとの書きかけは誰のものか決められない）
    func noteSignedInUser(_ id: String?) {
        guard draftOwner != id else { return }
        if draftOwner == nil, !ownerReleased, let id {
            draftOwner = id
            return
        }
        if draftOwner != nil { ownerReleased = true }
        draftOwner = nil
    }
    /// この画面で下書きを開き直した（または保存した）か（閉じる確認の言い方を決める）
    private(set) var restoredDraft = false
    /// 開き直した写真 → 下書きの中のその1枚の印（`UploadDraftStore.Item.key`）。
    ///
    /// 🔴 **2026-10-11 判断: 下書きは1枚ずつ片づける**（`submit`）。送る直前に「送り始めた」印を付け、
    /// 上がったらその1枚を外し、届いていないと分かったら印を下ろす。以前は束の終わりに下書きごと
    /// 消していて、送っている途中でアプリが落ちると、上がった写真が下書きに残ったまま開き直して
    /// **同じ写真がもう一度投稿された**。届いたか分からない写真（`staged`）は印が立ったまま残り、
    /// 開き直しても戻さない（`UploadDraftStore.restorable`）。
    /// 開き直していない下書き（旅の写真から来た回などで、尋ねていない）の写真はここに無いので触らない
    private var draftKeys: [UUID: String] = [:]
    /// 帯の縮小画像（512px）を作り直す（下書きには本体だけを残す）。試験で差し替える
    var makeDraftThumbnail: @Sendable (Data) -> Data? = { ImagePreparer.makeThumbnail(fromJPEG: $0) }
    /// 開き直している最中（縮小画像を作っている間に二度押しで重ねない）
    private(set) var isRestoringDraft = false

    /// 持ち主の下書き（無ければ nil）
    var storedDraft: UploadDraftStore.Draft? {
        guard let drafts, let draftOwner else { return nil }
        return drafts.draft(for: draftOwner)
    }

    /// 下書きに保存できない理由（`UploadDraftRules.saveBlock`）。保存できるなら nil
    var draftSaveBlock: UploadDraftRules.SaveBlock? {
        UploadDraftRules.saveBlock(hasPhotos: !items.isEmpty,
                                   loading: isLoadingPicked || preparingCaptures > 0 || isRestoringDraft,
                                   sending: isWorking || visibilityLocked,
                                   signedIn: drafts != nil && !(draftOwner ?? "").isEmpty)
    }

    /// 開き直した写真のうち、届いたか分からないもの（閉じると下書きから外れる・閉じる確認で言う）
    var hasUnsureDraftPhotos: Bool {
        items.contains { draftKeys[$0.id] != nil && isUnsure($0.id) }
    }

    /// 「別の下書きとして保存」（下書きから開いて閉じるとき・2026-10-29・#400）。**開いていた下書きは
    /// そのまま残し**、今の写真と欄を新しい1件に書く。開き直した写真の印（`draftKeys`）は前の下書きのもの
    /// なので外す（新しい1件の写真は保存のときに新しい印が付く）
    @discardableResult
    func saveDraftAsNew(now: Date = Date(), newId: String = UUID().uuidString) -> Bool {
        commitPendingRemoval()
        guard draftSaveBlock == nil, let current = drafts else { return false }
        let keys = draftKeys
        let removals = pendingEntryRemovals
        drafts = current.sibling(.entry(newId))
        draftKeys = [:]
        pendingEntryRemovals = []
        guard saveDraft(now: now) else {
            // 🔴 **書けなかったら、開いていた下書きとのつながりも戻す**（2026-10-29 の見直し）。置き場だけ戻して
            // 印を空のままにすると、このあと送って上がった写真が開いていた下書きから外れず、次に開いて二重に投稿する
            drafts = current
            draftKeys = keys
            pendingEntryRemovals = removals
            return false
        }
        return true
    }

    /// 一覧から開いた下書き（`Slot.entry`）で、帯の × で外した写真の印（2026-10-29 の見直し）。
    ///
    /// 🔴 **× で外しても、その場では下書きの記録から消さない。** 「変更を残さずに閉じる」で閉じたら、
    /// 開いたときのまま残す（その場で消すと、閉じても写真が戻らない）。「この下書きを更新」は今の写真で
    /// 書き直すので外れる。**全部上がって画面を閉じるとき**は、ここに残した写真も下書きから外す
    /// （本人が外した写真を、送り終えた下書きの残りとして置き去りにしない）。上がった写真を1枚ずつ外す
    /// 処理（`markDraft(.posted)`）は今のまますぐ
    private(set) var pendingEntryRemovals: [String] = []

    /// 開き直した写真のうち、下書きの写真とつながっている枚数（試験で、つながりが切れていないかを見る）
    var linkedDraftPhotoCount: Int { draftKeys.count }

    /// いま開いている下書きの ID（`Slot.entry`）。新しい投稿でも保存前から決まっている
    var draftEntryId: String? { drafts?.entryId }

    /// この投稿の元の下書きの ID。**下書きにまだこの投稿の写真が残っているときだけ**（全部上がれば nil）。
    /// 裏の係が持っている間は、一覧に出さず開かせない（`PostUploadCenter.heldDraftIds`）
    var linkedDraftId: String? {
        draftKeys.isEmpty && pendingEntryRemovals.isEmpty ? nil : draftEntryId
    }

    /// 裏の係が持っている投稿の元の下書き（試験で差し替える）
    var heldDraftIds: @MainActor () -> Set<String> = { PostUploadCenter.shared.heldDraftIds }

    /// 一覧から選んだ下書きを開く（2026-10-29・#400）。この画面の下書きの置き場をその1件に替えてから戻す。
    /// 読めない写真は戻さない（一覧で「読めた分で続ける」を選んで来た・`UploadDraftStore.presentItems`）
    ///
    /// 🔴 **裏の係が持っている投稿の元の下書きは開かない**（2026-12-25）。開いて投稿すると、係の「もう一度」と
    /// 合わせて同じ写真が二重に上がる。一覧からも隠している（`DraftLibrary`）——ここは一覧が古い間の最後の守り
    @discardableResult
    func openEntry(_ id: String) async -> Bool {
        guard items.isEmpty, !isWorking, !isRestoringDraft else { return false }
        guard !heldDraftIds().contains(id) else {
            errorMessage = L("この下書きは投稿の途中です。ホームの自分の輪で進み具合を確かめてください",
                             "This draft is being posted. Check the ring on your own icon on Home.")
            return false
        }
        let previous = drafts
        let base = drafts ?? UploadDraftStore()
        drafts = base.sibling(.entry(id))
        guard await restoreDraft(from: .entry(id)) else {
            // 戻せなかったら、前の新しい1件の枠に戻す（開けなかった下書きを、この画面の保存で上書きしない）
            if items.isEmpty { drafts = previous }
            return false
        }
        return true
    }

    /// いまの欄を下書きに保存する（×→「下書きに保存」）。**写真は整えた本体と編集のレシピ**を残す
    /// （書き出した絵ではなく元に掛け直す——開き直しても編集し直せる）。
    /// - Returns: 書けたか。書けなければ画面は閉じない（知らせを出す）
    @discardableResult
    func saveDraft(now: Date = Date()) -> Bool {
        commitPendingRemoval()
        guard draftSaveBlock == nil, let drafts, let draftOwner else { return false }
        let ok = drafts.save(draftInputs(), fields: draftFields(now: now), for: draftOwner)
        if ok {
            restoredDraft = true
            savePlaces(in: drafts, for: draftOwner)
            // 今の写真で書き直したので、× で外した写真はもう記録に無い
            pendingEntryRemovals = []
            // 本人の下書きに移したので、黙って残した書きかけ・この画面の送信の控えは要らない
            // （次に開いて二重に尋ねない・同じ写真を2か所から送らない）
            discardAutoDraft()
            discardJournal()
            // 探し終えていない写真は、裏の係が続きを探す。AI に見せてよいかまだ聞いていない人には、画面が閉じてから聞く
            DraftPlaceFinder.shared.wake(after: DraftPlaceFinder.savedDelay)
            placeOffer.draftSaved(drafts.entryId)
        }
        return ok
    }

    /// 下書きに書く1枚ずつ（本体・欄・編集のレシピ）。`keys` を渡すとその印で書く（送信の控え）
    private func draftInputs(keys: [UUID: String] = [:]) -> [UploadDraftStore.ItemInput] {
        items.map { photo in
            // 編集画面を開いたまま裏に回ったら、「完了」の前の直しも残す
            let recipe = unfinishedEdit?.photoId == photo.id ? unfinishedEdit?.recipe ?? photo.recipe : photo.recipe
            return UploadDraftStore.ItemInput(imageData: photo.prepared.data, item: UploadDraftStore.Item(
                imageFile: "", fileName: photo.prepared.fileName, contentType: photo.prepared.contentType,
                exif: photo.prepared.exif,
                // 日常の下書きには位置を残さない
                latitude: isDaily ? nil : photo.prepared.coords?.lat, longitude: isDaily ? nil : photo.prepared.coords?.lng,
                takenOn: photo.prepared.takenOn, dominantColor: photo.prepared.dominantColor,
                title: photo.title, caption: photo.caption, location: photo.location,
                photoPlaceName: photo.photoPlaceName, locationClearedByUser: photo.locationClearedByUser,
                pickedLatitude: photo.pickedCoords?.lat, pickedLongitude: photo.pickedCoords?.lng,
                recipe: recipe.isIdentity ? nil : recipe,
                key: keys[photo.id],
                // 届いたか分からない写真は控えでも「送り始めた」のまま（開き直しても戻さない）
                inFlight: isUnsure(photo.id) ? true : nil,
                // 自動の枠には本人の下書きでの印も書く（続きから送ったとき、本人の下書きからも外す）
                savedKey: keys.isEmpty ? nil : draftKeys[photo.id],
                // 撮影スポットの切り替え（本人が決めた分だけ・どの撮影スポットについてか）。#425
                spotAutoOff: autoSpotDecisions[photo.id]?.off,
                spotAutoSpotId: autoSpotDecisions[photo.id]?.spotId,
                libraryId: photo.libraryId))
        }
    }

    /// 下書きに書く、まとめて付く欄
    private func draftFields(now: Date) -> UploadDraftStore.Draft {
        var fields = UploadDraftStore.Draft(
            items: [], tagsText: tagsText, category: category, published: published,
            // グループの「写真を足す」から開いた行き先（`presetAlbum`）は下書きに残さない。あとで下書きを開き直したとき、
            // グループの写真に黙って入らないように（2026-12-11 確かめ役）。もう「投稿する」を押した行き先は、下の `destination` に残す
            audience: audience.rawValue, song: song, selectedAlbumId: UploadAlbumDraft.kept(selectedAlbumId, preset: presetAlbum?.id),
            groupsAsOnePost: groupsAsOnePost, savedAt: UploadDraftStore.savedAtString(now),
            spot: spot.map { UploadDraftStore.Draft.Spot(spotId: $0.spotId, name: $0.name,
                                                         latitude: $0.coords?.lat, longitude: $0.coords?.lng) },
            // 🔴 **付け終えていたら・載せた1枚が届いたか分からないなら残さない**——開き直して
            // やり直すと別の写真に付き、元の作者に通知が2回届く
            inspired: inspiredCarrier.keepsInDraft(unsure: Set(items.map(\.id).filter { isUnsure($0) }))
                ? inspired : nil)
        if keepsDestination, let presetAlbum, selectedAlbumId == presetAlbum.id {
            fields.destination = .init(albumId: presetAlbum.id, title: presetAlbum.title, groupId: presetGroupId)
        }
        // 束の印（途中まで送った束を続きから送ると、同じ投稿に入る・`UploadGrouping.groupIdForSubmit`）
        fields.groupId = groupId
        fields.kind = isDaily ? Photo.dailyKind : nil
        // 写真ごとに書いていたか・旅の写真からの投稿か（開き直したとき、1組に畳まない・旅の束のままにする・2026-12-25）
        fields.writesPerPhoto = UploadSharedFields.draftMark(grouping: groupsAsOnePost, count: items.count,
                                                             shares: sharesFields, perPhoto: writesPerPhoto)
        fields.fromTrip = fromTripImport ? true : nil
        fields.trip = tripPlan.map { UploadDraftStore.Draft.Trip($0, holding: items.compactMap(\.libraryId) + unreadableLibraryIds) }
        if !companions.isEmpty {
            fields.companions = companions.map { .init(id: $0.id, name: $0.name, username: $0.username) }
        }
        // 開いている本人の下書き（自動の枠・控えから続きを戻したとき、その下書きの続きにする・#400）
        if restoredDraft || !draftKeys.isEmpty { fields.entryId = draftEntryId }
        // 読めなかった写真も id と並びの場所で残す（開き直したときに読み直し、選んだ順に戻す・札 #793）。
        // あとで写真ライブラリから読める id だけ（許可が無ければ残さない・`keepableLibraryIds`）
        let unreadableIds = keepableLibraryIds(unreadableLibraryIds)
        if !unreadableIds.isEmpty {
            fields.unreadableAssetIds = unreadableIds
            fields.unreadablePositions = UnreadableOrder.positions(
                items: items.map(\.id),
                missing: unreadableIds.map { unreadableAnchors[$0] ?? UnreadableOrder.Anchor(after: items.last?.id) })
        }
        return fields
    }

    /// 読めなかった写真の、端末の写真ライブラリの id（写真の一覧の分と、OS の写真選びの分を選んだ順に・重ねない）。
    ///
    /// 🔴 **下書き・書きかけ・送信の控えに残す**（2026-12-06 判断・札 #793）。前は読めた写真だけを書いていたので、
    /// iCloud から読めなかった・時間切れの写真は、下書きに保存すると黙って消えた。OS の写真選びは
    /// `photoLibrary: .shared()` で開くので、`itemIdentifier` は写真の一覧と同じ id（`PhotoLibrary.imageData` で読める）。
    /// ただし写真ライブラリの許可が無い・一部だけの許可の外の写真は読めないので、残すのは `keepableLibraryIds` を通った分だけ。
    /// 閉じる前に確かめるか（`hasDraft`）は絞らずに見る（読めなかった写真を黙って失わない）
    var unreadableLibraryIds: [String] {
        var seen = Set<String>()
        let fromPicker = pickerItems.filter { unreadable.contains($0) }.compactMap(\.itemIdentifier)
        return (unreadableAssets + fromPicker).filter { seen.insert($0).inserted }
    }

    // MARK: 自動の書きかけ・送信の控え（2026-10-16・`UploadDraftStore.Slot.auto`）

    /// 黙って残す書きかけの置き場（本人の下書きとは別の枠）。画面が渡す（試験は差し替える）。無ければ使わない
    var autoDrafts: UploadDraftStore?
    /// いまの写真 → 自動の枠の中のその1枚の印（`draftKeys` と同じ使い方。送ったら1枚ずつ外す）
    private var autoKeys: [UUID: String] = [:]

    /// 🔴 **裏に回ったら書きかけを黙って残す**（2026-10-16 判断）。以前は「×→下書きに保存」を押した
    /// 人のものしか残らず、裏に回ったまま OS にアプリを終了されると選んだ写真と題が全部消えた。
    /// 写真が無い・読み込み中・送っているときは書かない。写真が無ければ前の分を消す（外した写真が次に蘇らない）。
    ///
    /// - この画面に**送信の控え**があれば（送ったが残った写真がある）、書きかけではなく控えを今の写真で書き直す
    ///   ——同じ写真を書きかけと控えの両方に置くと、続きから2回送れてしまう
    /// - 書きかけの枠（`autoDrafts`）が無い（この画面は尋ねていない書きかけに触らない・
    ///   `UploadDraftRules.ownsAutoSlot`）なら書きかけは書かない
    ///
    /// 画像は主スレッドの外で書く。裏の猶予（`BackgroundWindow`）は呼ぶ側が**裏に回った瞬間に**取る
    func autoSaveDraft(now: Date = Date()) async {
        commitPendingRemoval()
        guard let draftOwner, !draftOwner.isEmpty else { return }
        let idle = !isWorking && !isLoadingPicked && preparingCaptures == 0 && !isRestoringDraft
        if journalId != nil {
            if items.isEmpty && idle { discardJournal(); return }
            // 届いたか分からない写真がある間（`visibilityLocked`・`draftSaveBlock == .sending`）は書き直さない。
            // 控えにはその写真が「送り始めた」印つきで残っていて、続きからでも戻さない（二重に投稿しない）。
            // その間に直した題・足した写真は控えに入らない（終了すると、その変更は残らない）——割り切り
            guard draftSaveBlock == nil else { return }
            await writeJournal(now: now)
            return
        }
        guard let autoDrafts else { return }
        if items.isEmpty && idle {
            discardAutoDraft()
            return
        }
        guard draftSaveBlock == nil else { return }
        guard let keys = await write(to: autoDrafts, owner: draftOwner, now: now) else { return }
        autoKeys = keys
    }

    /// 枠に今の写真と欄を書き、写真ごとの印を返す（画像は主スレッドの外で書く）。書けなければ nil
    private func write(to store: UploadDraftStore, owner: String, now: Date) async -> [UUID: String]? {
        guard !items.isEmpty else { return nil }
        var keys: [UUID: String] = [:]
        for photo in items { keys[photo.id] = UUID().uuidString }
        var fields = draftFields(now: now)
        // × で外したがまだ下書きに残っている写真（続きから全部送ったときに下書きからも外す・2回目の見直し）
        if fields.entryId != nil && !pendingEntryRemovals.isEmpty { fields.pendingRemovals = pendingEntryRemovals }
        guard await store.saveInBackground(draftInputs(keys: keys), fields: fields, for: owner) else {
            return nil
        }
        return keys
    }

    /// 自動の書きかけを消す（画面を閉じた・投稿し終えた・下書きに保存した・「続きから」で削除・控えに移した）。
    /// 書きかけの枠を持っていない画面では何もしない
    func discardAutoDraft() {
        autoKeys = [:]
        guard let autoDrafts, let draftOwner else { return }
        autoDrafts.clear(for: draftOwner)
    }

    // MARK: 送信の控え（投稿ごと・2026-10-16・`UploadDraftStore.Slot.send`）

    /// この画面の送信の控えの ID（`journey-photo-upload-draft:send:<userId>:<ID>`）。送るたびに書き直し、
    /// 閉じる（やめる・下書きに保存・全部上がった）と消す。**ほかの画面の控え・書きかけには触らない**
    private(set) var journalId: String?
    /// いまの写真 → 控えの中のその1枚の印（上がったら1枚ずつ外す）
    private var journalKeys: [UUID: String] = [:]

    private var journalStore: UploadDraftStore? {
        guard let journalId else { return nil }
        return drafts?.sibling(.send(journalId))
    }

    /// 🔴 **送り始める前に、この画面の控えを書く**（2026-10-16 判断）。送っている途中でアプリが終了されると、
    /// まだ送れていない写真と題が知らせも無く消えていた。控えは投稿ごとに別の鍵なので、
    /// テーマ・スポットから開いた回でも前の書きかけ・ほかの控えを上書きせずに必ず書ける
    @discardableResult
    private func writeJournal(now: Date) async -> Bool {
        guard let drafts, let draftOwner, !draftOwner.isEmpty else { return false }
        let id = journalId ?? UUID().uuidString
        // 書いている間に二本目（裏に回った）が来ても同じ ID に書く
        journalId = id
        keepsDestination = true
        guard let keys = await write(to: drafts.sibling(.send(id)), owner: draftOwner, now: now) else { return false }
        journalKeys = keys
        return true
    }

    /// × で**確認なしに**閉じる（`hasDraft` が偽＝写真も変えた欄も無い）。中身が無くなった自動の書きかけ・
    /// この画面の送信の控えを片づける。
    ///
    /// 🔴 **2026-10-16 判断:** 写真を全部外して空にした画面は確認なしで閉じるので、ここで片づけないと
    /// 控え・書きかけが残り、次に開いて（次の起動で）外した写真のことを尋ねていた。決まりは裏に回ったときの
    /// `autoSaveDraft`（写真が無く手が空いていれば前の分を消す）と同じで、次のものは壊さない:
    /// - 送っている途中・読み込み中・開き直している最中は `hasDraft` が真（または × が押せない）なので触らない
    /// - 届いたか分からない写真（`staged`・控えでは `inFlight`）は帯に残る＝`hasDraft` が真なのでここに来ない。
    ///   本人が外した写真は「投稿をやめる」と同じく控えから外れる（`dropUnsureDraftPhotos` と同じ扱い）
    /// - 書きかけの枠を持っていない画面（`ownsAutoSlot`）・ほかの画面の控え・本人の下書きには触らない
    ///   （`discardAutoDraft` / `discardJournal` がそう作ってある）
    func closeWithoutDraft() {
        commitPendingRemoval()
        guard !hasDraft else { return }
        discardAutoDraft()
        discardJournal()
    }

    /// この画面の送信の控えを消す（やめる・下書きに保存・全部上がった）
    func discardJournal() {
        if let journalStore, let draftOwner { journalStore.clear(for: draftOwner) }
        journalId = nil
        journalKeys = [:]
    }

    /// 下書きを開き直す（「下書きを続けますか？」→「続ける」）。**画像が読めなければ何も戻さない**
    /// （欠けたまま戻すと、書いた題が別の写真に付く）。
    /// 写真は選ぶ画面の選択（`pickerItems`）には戻らない——カメラで撮った分と同じ扱い（外すのは帯の ×）。
    /// 届いたか分からないまま残っていた写真は戻さずに下書きから外し、知らせる（`draftKeys` の注記）
    /// - Parameter slot: `.auto` は自動で残した書きかけ、`.send(id)` は送れなかった投稿の控え
    ///   （「続きから」・2026-10-16）。控えから戻すと、この画面がその控えを引き継ぐ（送り直すと同じ控えに書く）
    @discardableResult
    func restoreDraft(from slot: UploadDraftStore.Slot = .saved) async -> Bool {
        commitPendingRemoval()
        let source: UploadDraftStore?
        switch slot {
        case .saved, .entry: source = drafts
        case .auto: source = autoDrafts
        case .send: source = drafts?.sibling(slot)
        }
        guard items.isEmpty, !isWorking, !isRestoringDraft,
              let drafts = source, let draftOwner,
              let draft = drafts.draft(for: draftOwner) else { return false }
        // 🔴 **自動の枠・控えから戻すときは、開いていた本人の下書きを今の下書きにする**（2026-10-29・#400）。
        // 下書きが何件もあるので、どれの続きかを記録（`entryId`）か、無ければ写真の印（`savedKey`・前の版）から
        // 探す。見つからなければ新しい下書きのまま（保存すると新しい1件になる）
        //
        // 🔴 **その下書きの続きと見なすのは、下書きがもう無いか、書きかけの写真の印（`savedKey`）が今の下書きに
        // 1つでも残っているときだけ**（2026-10-29 の見直し）。書きかけが残ったあとに一覧から同じ下書きを開いて
        // 「更新」すると、下書きの写真の印は全部新しくなる。そのまま付け替えると、後で書きかけを戻して保存した
        // とき、更新した下書きを古い中身で上書きした。続きでなければ新しい1件のまま（保存すると新しい1件になる）。
        // 2026-10-29 判断: 古い書きかけは片づけない——本人がまだ見ていない書きかけを黙って消さない
        // （`UploadDraftRules.ownsAutoSlot` と同じ考え）。続きと見なさないだけにする
        if slot == .auto || isSend(slot), let base = self.drafts {
            let savedKeys = Set(draft.items.compactMap(\.savedKey))
            if let id = draft.entryId ?? savedKeys.lazy.compactMap({ base.entryContaining(itemKey: $0, for: draftOwner) }).first {
                let target = base.sibling(.entry(id))
                let currentKeys = Set(target.draft(for: draftOwner)?.items.compactMap(\.key) ?? [])
                if let stored = target.draft(for: draftOwner), !stored.items.isEmpty {
                    if !savedKeys.isDisjoint(with: currentKeys) {
                        self.drafts = target
                        // 書きかけが覚えていた「× で外した写真」も引き継ぐ（今もその下書きに在るものだけ）
                        pendingEntryRemovals = (draft.pendingRemovals ?? []).filter(currentKeys.contains)
                    }
                } else {
                    self.drafts = target
                }
            }
        }
        // 本人の下書きにいま在る写真の印（自動の枠・控えの `savedKey` が今も指しているか）
        let savedKeysNow = Set(self.drafts?.draft(for: draftOwner)?.items.compactMap(\.key) ?? [])
        // 🔴 **先に印を立てる**（2026-10-12 判断）。縮小画像の `await` のあいだ MainActor を譲るので、
        // 印が無いと「追加」が押せて写真が入り、下の `items.isEmpty` で失敗→呼び出し側が
        // `discardDraft` して下書きごと消えていた
        isRestoringDraft = true
        defer { isRestoringDraft = false }
        let (sendable, dropped) = UploadDraftStore.restorable(draft)
        // 本人の下書きは、画像の読めない写真を外して戻す（一覧で「読めた分で続ける」を選んで来た・#400）
        let restorable = isEntry(slot) ? drafts.presentItems(sendable) : sendable
        for unsure in draft.items where unsure.inFlight == true {
            if let key = unsure.key { drafts.removeItem(key: key, for: draftOwner) }
        }
        let droppedNote = dropped > 0
            ? L("送っている途中だった写真\(dropped)枚は、投稿済みの可能性があるため下書きから外しました。プロフィールで確かめてください。",
                "\(dropped) photo(s) were partway sent and may already be posted, so they were taken out of the draft. Check your profile.")
            : nil
        guard !restorable.isEmpty else {
            errorMessage = droppedNote
            return false
        }
        guard let images = drafts.images(of: restorable) else {
            // 🔴 画像が読めなかった回に、何も言わずに false を返さない(2026-11-07)。呼び出し側(`UploadView.restoreDraft`)は
            // 知らせが無いと下書きを消す——一時的に読めなかっただけの下書きまで失っていた。知らせを入れて、消させない
            errorMessage = L("下書きの写真を読み込めませんでした。もう一度お試しください",
                             "Couldn\u{2019}t load the draft\u{2019}s photos. Please try again.")
            return false
        }
        // 一覧用の縮小画像（512px）は下書きに残していないので、画面の処理の外で作り直す
        // （無いまま送ると、一覧がサムネ無しの本体を読む）
        let make = makeDraftThumbnail
        let thumbnails = await Task.detached(priority: .userInitiated) { images.map { make($0) } }.value
        // 復元中に写真が足された・送信が始まった。**下書きは消さない**（呼び出し側が
        // `errorMessage == nil` のときだけ `discardDraft` する）
        guard items.isEmpty, !isWorking else {
            if errorMessage == nil {
                errorMessage = L("下書きを戻せませんでした。もう一度お試しください。",
                                 "Couldn't restore the draft. Please try again.")
            }
            return false
        }
        endDraftTrip()
        // 自動の書きかけ、送信の控えから戻すときは、元の下書きの控えを読む（読まずに保存し直すと、見つけてあった候補が消える）。
        // 元の下書きの続きと見なさなかった回は、新しい1件なので控えは無い
        let continues = slot == .auto || isSend(slot)
        // 旅か日常か。写真を並べる前に決める（日常なら、並べた写真の地名を引かない）
        isDaily = draft.kind == Photo.dailyKind
        let places = (continues ? self.drafts : drafts)?.places(for: draftOwner)?.read() ?? [:]
        for (index, saved) in restorable.enumerated() {
            var prepared = ImagePreparer.Prepared(
                data: images[index], fileName: saved.fileName, contentType: saved.contentType,
                exif: saved.exif, coords: saved.coords, takenOn: saved.takenOn,
                dominantColor: saved.dominantColor, thumbnail: thumbnails[index])
            // 下書きに残した撮った時刻と、下書きの間に見つけた候補（候補は位置情報の無い写真だけ・`DraftPlaceStore`）
            let place = (continues ? saved.savedKey : saved.key).flatMap { places[$0] }
            if let hint = place?.hint { prepared.placeHint = hint }
            var photo = PendingPhoto(prepared: prepared)
            photo.libraryId = saved.libraryId
            photo.locationUnread = isDaily
            if prepared.coords == nil {
                // 許可が広がっていたら、無かった写真は探し直す
                savedPlaces[photo.id] = place?.settledPlaces(for: libraryAccess())
                savedBreadth[photo.id] = place?.libraryBreadth
                if place?.askedAI == true { savedAskedAI.insert(photo.id) }
            }
            photo.title = saved.title
            photo.caption = saved.caption
            photo.restorePlace(location: saved.location, photoPlaceName: saved.photoPlaceName,
                               clearedByUser: saved.locationClearedByUser)
            photo.pickedCoords = saved.pickedCoords
            // 撮影スポットの切り替え（下書き・控え・書きかけに残した本人の決め・#425）
            if let off = saved.spotAutoOff {
                autoSpotDecisions[photo.id] = SpotUploadAuto.Decision(off: off, spotId: saved.spotAutoSpotId)
            }
            // 「撮影地の位置を付ける」がオフなら、写真の位置から自動で入れた地名は戻さない（2026-10-18・
            // オンのときに保存した下書き。オフにしたときと同じ扱い）
            if !attachesLocation { photo.dropAutomaticPlace() }
            if let key = saved.key {
                switch slot {
                case .saved, .entry: draftKeys[photo.id] = key
                case .auto: autoKeys[photo.id] = key
                case .send: journalKeys[photo.id] = key
                }
            }
            // 🔴 **自動の枠・控えから戻した写真が本人の下書きにも在れば、その印も戻す**（2026-10-16）。戻さないと、
            // 続きから送って上がった写真が本人の下書きに残り、次に開いて送ると同じ写真がもう一度投稿された。
            // 本人の下書きが後で保存し直されていたら（その印がもう無い）戻さない
            if slot == .auto || isSend(slot), let savedKey = saved.savedKey, savedKeysNow.contains(savedKey) {
                draftKeys[photo.id] = savedKey
            }
            startStripThumb(for: photo.id, prepared: prepared)
            items.append(photo)
            // 編集はレシピを掛け直す（帯の編集後のサムネもここで描く）
            if let recipe = saved.recipe { applyEdit(photo.id, recipe: recipe) }
        }
        tagsText = draft.tagsText
        category = draft.category
        published = draft.published
        // 下書きの公開範囲とカテゴリは、そのまま使う（前に選んだ物や写真からの物で上書きしない）
        start.audienceDecided = true
        start.pickedAudience = false
        start.categoryDecided = true
        audience = Audience(rawValue: draft.audience) ?? .everyone
        song = draft.song
        inspired = draft.inspired
        companions = (draft.companions ?? []).map {
            FollowUser(id: $0.id, name: $0.name, deleted: nil, username: $0.username)
        }
        // グループの「写真を足す」から開いた回は、行き先を覚えていない下書きもそのグループへ入れる（2026-12-25。
        // 前は「続きから」を押すと行き先が外れた）。グループの画面を開いただけの下書きには行き先を残していないので、混ざらない（`UploadAlbumDraft`）
        if let saved = draft.destination { take(saved) } else { leaveTakenDestination() }
        selectedAlbumId = draft.selectedAlbumId ?? presetAlbum?.id
        // 旅の写真からの投稿は旅の束のまま（2026-12-25。前の版の下書きは、途中まで送った束の印で見分ける）
        if draft.fromTrip == true || UploadGrouping.isTripGroup(draft.groupId) { fromTripImport = true }
        // どの旅のどの写真かも戻す（送り終えたら一冊が開き、ホームの札が下りる・2026-12-29）
        tripPlan = draft.trip?.plan(published: published, audience: audience, groupId: draft.groupId)
        groupsAsOnePost = draft.groupsAsOnePost
        // 写真ごとに書いた下書き: 1組に畳まない（畳むと書いた値が見えず、送るときに先頭の値で上書きされる・案 B3）
        // 🔴 **保存したときの印を先に見る**（2026-12-25）。2枚目の撮影地だけ空にした・1枚目だけに題を書いた下書きは、
        // 書いた値からは分からず1組に畳まれ、空にした撮影地に1枚目の地名と写真の座標が付いて送られていた
        writesPerPhoto = draft.writesPerPhoto ?? UploadSharedFields.hasOwnText(items)
        // スポットから開いた回は尋ねない（`UploadDraftRules.asksRestore`）ので、ここで上書きはしない
        // 途中まで送った束の印を引き継ぐ（新しい印にすると投稿が2つに割れる）
        if let savedGroup = draft.groupId { groupId = savedGroup }
        resumesPost = draft.groupId != nil
        if spot == nil, let saved = draft.spot {
            spot = UploadSpotTarget(spotId: saved.spotId, name: saved.name,
                                    coords: saved.latitude.flatMap { lat in
                                        saved.longitude.map { Photo.Coords(lat: lat, lng: $0) } })
        }
        if case .send(let id) = slot { journalId = id }
        // 本人の下書きの続き（印を戻した）なら「下書きを開いた」——保存で閉じても「置き換わります」と言わない
        restoredDraft = slot == .saved || isEntry(slot) || !draftKeys.isEmpty
        errorMessage = droppedNote
        restoreUnreadable(draft.unreadableAssetIds ?? [], positions: draft.unreadablePositions, note: droppedNote)
        return true
    }

    /// 下書きに残した読めなかった写真を戻して、**すぐ読み直す**（2026-12-06 判断・札 #793）。
    /// 読み直せなければ、読み込みと同じく「n枚は読み込めませんでした」と「もう一度読み込む」が出る（`readLibraryAssets`）。
    /// 届いたか分からない写真を外した知らせ（`note`）があるときは、その知らせを読み込みで消さないよう自動では読まず、
    /// 枚数を添えて「もう一度読み込む」に任せる。読み直した写真は、保存したときの並びの場所へ戻す（`unreadablePositions`）
    private func restoreUnreadable(_ saved: [String], positions: [Int]?, note: String?) {
        guard !saved.isEmpty else { return }
        // 場所が無い・数が合わない（前の版）ときは一番後ろ
        let places: [Int]
        if let positions, positions.count == saved.count { places = positions } else {
            places = Array(repeating: Int.max, count: saved.count)
        }
        let anchors = UnreadableOrder.anchors(items: items.map(\.id), positions: places)
        // 読み直す順は並びの順（同じ写真の後ろの写真どうしが入れ替わらない）
        let order = saved.indices.sorted { (places[$0], $0) < (places[$1], $1) }
        let ids = order.map { saved[$0] }
        for k in order { unreadableAnchors[saved[k]] = anchors[k] }
        unreadableAssets = ids
        fileLocationOnly.formUnion(ids)
        guard let note else {
            Task { [weak self] in await self?.loadLibraryAssets(ids, retrying: true) }
            return
        }
        errorMessage = note + L("読み込めなかった写真が\(ids.count)枚あります。", " \(ids.count) photo(s) couldn\u{2019}t be loaded.")
    }

    /// 送信の控え（と、その続きを保存した下書き）に残した行き先に戻す。ほかのグループの画面から「続きから」を押した回も、押した投稿の行き先を守る
    private func take(_ destination: UploadDraftStore.Draft.Destination) {
        keepsDestination = true
        // 同じ行き先の画面から開いた回は、その画面の知らせ方のまま
        guard presetAlbum?.id != destination.albumId else { return }
        if ownDestination == nil { ownDestination = (presetAlbum, presetGroupId, onSubmitFinished) }
        preset(album: Album(id: destination.albumId, title: destination.title, createdAt: nil, memberCount: nil,
                            inviteToken: nil, inviteExpiresAt: nil), groupId: destination.groupId)
        onSubmitFinished = destination.groupId.map { groupId in
            { [announceToGroup] saved in announceToGroup?(groupId, saved) }
        }
    }

    /// 送り終えたか、行き先の無い別の下書きを開いた。この画面の元の行き先に戻す
    private func leaveTakenDestination() {
        keepsDestination = false
        guard let own = ownDestination else { return }
        ownDestination = nil
        if presetGroupId != nil, let taken = presetAlbum?.id { albums.removeAll { $0.id == taken } }
        presetAlbum = own.album
        presetGroupId = own.groupId
        onSubmitFinished = own.finished
    }

    private func isSend(_ slot: UploadDraftStore.Slot) -> Bool {
        if case .send = slot { return true }
        return false
    }

    private func isEntry(_ slot: UploadDraftStore.Slot) -> Bool {
        if case .entry = slot { return true }
        return false
    }

    /// × で外した写真を、開いていた下書きの記録からも外す（全部上がったとき）
    func applyPendingEntryRemovals() {
        guard !pendingEntryRemovals.isEmpty else { return }
        if let drafts, let draftOwner {
            for key in pendingEntryRemovals { drafts.removeItem(key: key, for: draftOwner) }
        }
        pendingEntryRemovals = []
    }

    /// 下書きを消す（「下書きを削除」）
    func discardDraft() {
        commitPendingRemoval()
        guard let drafts, let draftOwner else { return }
        drafts.clear(for: draftOwner)
        restoredDraft = false
        draftKeys = [:]
    }

    /// 「投稿をやめる」で閉じるとき、届いたか分からない写真を下書きから外す。
    ///
    /// 閉じる確認で「下書きから外します」と言うので、**閉じた時点で外す**（2026-10-12 判断）。
    /// 以前は次に「続ける」したときまで残っていて、文言とずれていた
    func dropUnsureDraftPhotos() {
        guard let drafts, let draftOwner else { return }
        for (id, key) in draftKeys where isUnsure(id) {
            drafts.removeItem(key: key, for: draftOwner)
            draftKeys[id] = nil
        }
    }

    /// 下書きの1枚の印を付け替える（`draftKeys` の注記）。開き直した写真でなければ何もしない
    private enum DraftMark { case sending, posted, notDelivered }
    /// 元の写真を載せた1枚の保存が通った。**記録にある下書きの元の写真も消す**（開き直して別の写真に
    /// 付け直さない・`markDraft(.posted)` と同じく上がった時点で）
    private func inspiredSaved(_ photoId: UUID) {
        inspiredCarrier.saved(photoId)
        // 本人の下書きの写真を送っている（自動の枠・控えから戻した続きも含む）なら、本人の下書きからも外す
        if !draftKeys.isEmpty, let drafts, let draftOwner { drafts.clearInspired(for: draftOwner) }
        // 送信の控え・書きかけからも外す——続きから送ると別の写真に付き、作者に通知が2回届く（2026-10-16）
        if let draftOwner {
            journalStore?.clearInspired(for: draftOwner)
            autoDrafts?.clearInspired(for: draftOwner)
        }
    }

    /// 旅の束から1枚上がった。端末に残した写し（送信の控え、書きかけ、開いていた下書き）にも書く
    private func noteTripPosted() {
        guard let plan = tripPlan, !plan.hasPosted else { return }
        tripPlan?.hasPosted = true
        guard let draftOwner else { return }
        journalStore?.markTripPosted(for: draftOwner)
        if !autoKeys.isEmpty { autoDrafts?.markTripPosted(for: draftOwner) }
        if !draftKeys.isEmpty { drafts?.markTripPosted(for: draftOwner) }
    }

    private func markDraft(_ photoId: UUID, _ mark: DraftMark) {
        // 送信の控えにも同じ印を付ける（落ちても、続きからで二重に上げない・2026-10-16）
        if let key = journalKeys[photoId], let journalStore, let draftOwner {
            Self.apply(mark, key: key, store: journalStore, owner: draftOwner)
            if mark == .posted { journalKeys[photoId] = nil }
        }
        if let key = autoKeys[photoId], let autoDrafts, let draftOwner {
            Self.apply(mark, key: key, store: autoDrafts, owner: draftOwner)
            if mark == .posted { autoKeys[photoId] = nil }
        }
        guard let key = draftKeys[photoId], let drafts, let draftOwner else { return }
        Self.apply(mark, key: key, store: drafts, owner: draftOwner)
        if mark == .posted { draftKeys[photoId] = nil }
    }

    private static func apply(_ mark: DraftMark, key: String, store: UploadDraftStore, owner: String) {
        switch mark {
        case .sending: store.setInFlight(true, key: key, for: owner)
        case .posted: store.removeItem(key: key, for: owner)
        case .notDelivered: store.setInFlight(false, key: key, for: owner)
        }
    }

    /// **読み込み中は押させない。** 読めたぶんだけが上がり、残りは黙って画面に残っていた
    ///
    /// 2026-10-03 判断: 読み込みの上限時間（`pickedLoadTimeout`）が過ぎた写真は「読めなかった」に回し、
    /// **読めた分だけで押せる**ようにする（ここは変えない）。この注記が防いでいるのは「読み込みの最中に
    /// 押して、残りが黙って画面に残る」ことで、時間切れの後は読み込みは終わっている。読めなかった枚数は
    /// 知らせ（`errorMessage`）に出し、「もう一度読み込む」（`retryUnreadable`）を添えるので黙って減らない。
    /// `loadPicked` の「1枚でも読めたら、読めたぶんは受ける」とも同じ考え
    var canSubmit: Bool {
        !items.isEmpty && !isWorking && !isLoadingPicked && preparingCaptures == 0 && !isRestoringDraft
    }

    /// 写真の座標から撮影地を引いて、**空のときだけ**入れる。
    ///
    /// **なぜ埋めるか。** 撮影地 → 地図 → `/location/<スラッグ>` → 検索流入 が
    /// このサイトの価値で（CLAUDE.md）、実データでは 30枚中13枚が空だった。
    /// 手で打つ人は少ない。Web は 2026-08 からこれを埋めている。
    ///
    /// **5秒で諦める。** Web 側の `REVERSE_GEOCODE_TIMEOUT_MS` と同じ。
    /// 遅れて届いた地名が**打っている最中に割り込む**のを止める。
    func fillPlaceName(for photoId: UUID, lat: Double, lng: Double) async {
        // 引く前に一度（打ってあるなら、そもそも引かない）
        // 「撮影地の位置を付ける」がオフなら問い合わせない（2026-10-18・`attachesLocation`）
        guard usesLocation, let start = items.firstIndex(where: { $0.id == photoId }),
              PlaceFill.value(current: items[start].location, found: "-") != nil else { return }
        let found = await withTaskGroup(of: String?.self) { group -> String? in
            group.addTask { [discovery] in try? await discovery.placeName(lat: lat, lng: lng) }
            group.addTask {
                try? await Task.sleep(nanoseconds: 5 * 1_000_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        // 待っている間にオフにしたら入れない（オフにした時点で止めているが、届いた答えも捨てる）
        guard !Task.isCancelled, usesLocation else { return }
        // **待っている間に打ち始めていたら、入れない。** 書きかけを奪わない。
        // 並びが変わっていることもあるので、番号ではなく id で引き直す
        guard let index = items.firstIndex(where: { $0.id == photoId }),
              let next = PlaceFill.value(current: items[index].location, found: found) else { return }
        items[index].fillAutomatically(next)
    }

    /// カメラで撮った1枚を受ける。
    ///
    /// **`UIImage` を経由した時点で EXIF は残っていない**（撮影地も
    /// 機材名も付かない）。それでも `ImagePreparer` を通すのは、
    /// 1920px への縮小と「残っていないことの確認」を1か所に寄せるため。
    ///
    /// 🔴 **JPEG にするのも画面の処理の外で**（`CameraCapture` の注記）。撮影日・機種は
    /// カメラが付けた撮影情報から付け直す（無ければ撮った時刻・`ImagePreparer.applyingCaptureInfo`）
    func accept(capture: CameraCapture) {
        preparingCaptures += 1
        let prepare = prepareData
        Task { [weak self] in
            let keep = self?.keepEditSource
            let result: Result<(ImagePreparer.Prepared, URL?), Error> = await Task.detached(priority: .userInitiated) {
                Result {
                    guard let data = capture.jpegData() else { throw ImagePreparer.PrepareError.unreadable }
                    let prepared = try prepare(data)
                    // 編集の元は撮った JPEG（撮影情報は持たない。`prepared` は付け直したもの）
                    return (ImagePreparer.applyingCaptureInfo(prepared, metadata: capture.metadata,
                                                              capturedAt: capture.capturedAt),
                            keep?(data))
                }
            }.value
            guard let self else {
                // 画面が先に閉じた。残した元は誰も消さないので、ここで消す
                if case .success(let (_, url)) = result, let url { try? FileManager.default.removeItem(at: url) }
                return
            }
            self.preparingCaptures -= 1
            switch result {
            case .success(let (prepared, source)):
                // 旅の下書きの写真が1枚も無い所から撮った（一覧から選び直した回と同じ・`loadLibraryAssets`）。
                // 旅の写真を読んでいる途中なら、旅の投稿のまま
                if self.items.isEmpty, !self.isLoadingPicked { self.endDraftTripForNewPhotos() }
                self.append(prepared, editSource: source)
                // **読めなかったライブラリの写真が選ばれたままなら、それを言い直す。**
                // ただ消すと、その写真が抜けていることが二度と出ない（写真を外しても
                // 読み直さない）。前の知らせを残すと、撮り直しで直ったカメラの失敗や
                // 「全部読めなかった」の文言が、今の状態と合わないまま残る
                self.errorMessage = UploadSummary.afterCapture(unreadable: self.unreadable.count,
                                                               songFailures: self.songFailuresShown)
            case .failure(let error):
                self.songFailuresShown = 0
                self.errorMessage = (error as? LocalizedError)?.errorDescription
                    ?? L("写真を読み込めませんでした", "Couldn't load the photo")
            }
        }
    }

    /// 🔴 **画像を整えるのは画面の処理（MainActor）の外で。** 縮小・JPEG への
    /// 焼き直し・読み直しての確認・代表色で、1枚に数百ミリ秒かかる。10枚選ぶと
    /// その間ずっと画面が止まっていた
    ///
    /// 編集の元（原本）の一時ファイルも同じ所で書く（`keepEditSource`）。整えられなかった写真は残さない
    private static func prepareOffMain(
        _ data: Data, with prepare: @escaping @Sendable (Data) throws -> ImagePreparer.Prepared,
        keep: @escaping @Sendable (Data) -> URL?
    ) async -> Result<(ImagePreparer.Prepared, URL?), Error> {
        await Task.detached(priority: .userInitiated) {
            Result { (try prepare(data), keep(data)) }
        }.value
    }

    // MARK: - 写真の編集（Phase 2・2026-10-02）

    /// この写真の編集画面を開けない理由。開けるなら nil（`UploadEditRules.canEdit`）
    func editLockReason(for photoId: UUID) -> String? {
        UploadEditRules.canEdit(isStaged: isUnsure(photoId), isWorking: isWorking)
            ? nil : UploadEditRules.editLockMessage
    }

    /// 編集画面で直している途中のレシピ（「完了」の前）。**並んでいる写真には入れない**（「キャンセル」で元のまま）。
    /// 書きかけを残すときだけ使う（`draftInputs`）——前は、編集したまま裏に回ってアプリが終了されると、
    /// その回の直しが全部消えた（2026-12-30）
    private(set) var unfinishedEdit: (photoId: UUID, recipe: PhotoRecipe)?

    /// 編集画面で直しが変わった
    func noteEditing(_ photoId: UUID, recipe: PhotoRecipe) {
        unfinishedEdit = (photoId, recipe.sanitized)
    }

    /// 編集画面の「完了」。**その写真だけ**にレシピを入れ、帯のサムネの編集後を描き直す。
    /// 開けない写真（`editLockReason`）・もう並びに居ない写真には何もしない（false）。
    /// 画面の `.disabled` は次の描画まで効かないので、ここでも確かめる
    ///
    /// - Parameter earlier: 先に描く仕事（何枚も続けて直すとき、1枚ずつ順に描く）
    @discardableResult
    func applyEdit(_ photoId: UUID, recipe: PhotoRecipe, after earlier: Task<Void, Never>? = nil) -> Bool {
        // 「完了」か「キャンセル」で決まった
        if unfinishedEdit?.photoId == photoId { unfinishedEdit = nil }
        guard editLockReason(for: photoId) == nil,
              let index = items.firstIndex(where: { $0.id == photoId }) else { return false }
        let next = recipe.sanitized
        let before = items[index].recipe
        guard before != next else { return true }
        items[index].recipe = next
        // 自分のフィルムに残した控えだけが変わった。見た目は同じなので描き直さない
        guard before.withoutSavedDials != next.withoutSavedDials else { return true }
        items[index].editedPreview = nil
        items[index].editedRatio = nil
        stripRenders[photoId]?.cancel()
        stripRenders[photoId] = nil
        // 無編集に戻した写真は元の `preview` を出す（描かない）
        guard !next.isIdentity else { return true }
        let read = items[index].editSourceReader
        let render = renderStripPreview
        stripRenders[photoId] = Task { [weak self] in
            await earlier?.value
            guard !Task.isCancelled else { return }
            let image = await Task.detached(priority: .userInitiated) {
                render(read(), next)
            }.value
            guard !Task.isCancelled, let self,
                  let i = self.items.firstIndex(where: { $0.id == photoId }),
                  // 描いている間に編集し直されたら、この絵は捨てる
                  self.items[i].recipe.withoutSavedDials == next.withoutSavedDials else { return }
            var item = self.items[i]
            item.editedPreview = image.map { Image(uiImage: $0) }
            item.editedRatio = image.flatMap { TripPostCenter.EditedShot.ratio(of: $0.size) }
            self.items[i] = item
            self.stripRenders[photoId] = nil
        }
        return true
    }

    /// 帯のサムネを描いている仕事（続けて描く順番のため）
    func stripRender(_ photoId: UUID) -> Task<Void, Never>? { stripRenders[photoId] }

    /// 送る1枚。**編集してあれば元から書き出したもの**（`UploadEditRules.needsExport`）、
    /// 無編集なら整えた `prepared` のまま。書き出しは画面の処理の外で
    private func preparedToSend(_ item: PendingPhoto) async throws -> ImagePreparer.Prepared {
        guard UploadEditRules.needsExport(item.recipe) else { return item.prepared }
        let export = exportEdited
        let read = item.editSourceReader
        let recipe = item.recipe
        let base = item.prepared
        /// 1回書き出す。裏にいる間は GPU を使えず（編集の元のファイルもロックで読めず）落ちるので、前面に戻るまで待ってから
        func once() async throws -> ImagePreparer.Prepared {
            while isInBackground(), !cancelled, !Task.isCancelled { try? await Task.sleep(nanoseconds: backgroundPollNanos) }
            return try await Task.detached(priority: .userInitiated) {
                try export(read(), recipe, base)
            }.value
        }
        do {
            do {
                return try await once()
            } catch where isInBackground() && !cancelled {
                // 書き出している途中で裏に回った。前面に戻ってから、もう一度だけ（2026-12-30。前は「編集を「なし」に戻すと
                // 送れます」と、原因と違うことを言って、その写真だけ残していた）
                return try await once()
            }
        } catch {
            // 書き出しが毎回落ちる写真もありうる。抜け道（編集をやめれば元の写真で送れる）を添える
            throw EditExportFailed(message: UploadEditRules.exportFailureMessage(
                (error as? LocalizedError)?.errorDescription))
        }
    }

    /// 送る前に書き出した1枚（写真ごと）。書き出したときのレシピを添える（送るときに違えば使わない）
    private struct Exported {
        let recipe: PhotoRecipe
        let result: Result<ImagePreparer.Prepared, Error>
    }

    /// 🔴 **編集した写真を、送り始める前（まだ前面にいるうち）に全部書き出す**（2026-10-03）。
    ///
    /// 以前は1枚ごとに「書き出す → 置く → 保存」を繰り返していた。投稿を押してすぐ裏に回ると、
    /// 2枚目以降の書き出し（Core Image・GPU）が裏で走り、裏では GPU を使えない・編集の元の一時ファイルが
    /// ロックで読めない（`PhotoEditSources.fileProtection`）で落ちていた。書き出しは前面にいるうちに済ませ、
    /// 裏に回ってからは通信だけにする（`BackgroundWindow` の窓は通信の分）。
    ///
    /// - **1枚ずつ順に**書き出す（並べるとメモリが原本の数だけ膨らむ）。持つのは結果だけ
    ///   （1枚 1920px の JPEG・数百 KB〜1MB 程度。10枚まで）
    /// - 書き出せなかった写真は結果に失敗を持たせ、**その写真だけ**送らずに残す（今までと同じ）
    /// - 控えた鍵を使い回す写真（`reusesStaged`）は置く絵が要らない。SNS に載せる回だけ共有の絵として書き出す
    ///
    /// 書き出しの間は「書き出し中 n/N」を出す（`exportProgress`。「0/N」のまま止まって見えた）。
    /// 失うもの: 最初の1枚が上がり始めるまでの時間が、編集した枚数ぶんの書き出しだけ延びる（2026-10-03 判断）
    private func exportAllEdited(_ queue: [UUID]) async -> [UUID: Exported] {
        var out: [UUID: Exported] = [:]
        let sharing = !isDaily && shareToThreads && ThreadsShare.isEligible(published: published, audience: audienceToSend)
        // 書き出す写真を先に決める（「n/N」の N）
        let targets = items.filter { item in
            guard queue.contains(item.id), UploadEditRules.needsExport(item.recipe) else { return false }
            let reuses = staged[item.id] != nil
                && UploadEditRules.reusesStaged(stagedWith: stagedEdits[item.id]?.recipe, current: item.recipe)
            // カードのために書き出し直すのは先頭の1枚だけ（`cardLeadId`）
            return !reuses || (sharing && item.id == cardLeadId)
        }.map(\.id)
        defer { exportProgress = nil }
        for (offset, id) in targets.enumerated() {
            if cancelled { break }
            guard let item = items.first(where: { $0.id == id }) else { continue }
            exportProgress = UploadEditRules.ExportProgress(index: offset + 1, total: targets.count)
            do {
                out[id] = Exported(recipe: item.recipe, result: .success(try await preparedToSend(item)))
            } catch {
                out[id] = Exported(recipe: item.recipe, result: .failure(error))
            }
        }
        return out
    }

    /// 置く本体。先に書き出した結果を使う（レシピが同じとき）。無ければここで書き出す
    /// （書き出してから送るまでに編集が変わった。編集の錠があるのでふつうは起きない）
    private func bodyToSend(_ item: PendingPhoto, exported: Exported?) async throws -> ImagePreparer.Prepared {
        guard UploadEditRules.needsExport(item.recipe) else { return item.prepared }
        if let exported, exported.recipe == item.recipe { return try exported.result.get() }
        return try await preparedToSend(item)
    }

    /// 編集した写真を書き出せなかった（知らせの文は `UploadEditRules.exportFailureMessage`）
    private struct EditExportFailed: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    func remove(_ photoId: UUID) {
        // 送っている間は外さない（ボタンの `.disabled` は次の描画まで効かない）。
        // 保存の最中に本体を片付けると、通った行の画像が割れる
        guard !isWorking else { return }
        commitPendingRemoval()
        let removed = detach(photoId)
        discardStaged(photoId)
        forgetStoredCopies(of: photoId)
        dropMarksIfEmpty()
        // **ライブラリの選択からも外す。** 残すと、次に「追加」を開いたときに
        // 選ばれたままで、閉じると外したはずの写真が戻ってくる
        if let key = removed?.pickerItem {
            // **ここは読み直しを通す**（`setSelectionQuietly` にしない）。
            // 走り出す前の読み込みの取り消しを didSet に任せている。読めなかった
            // 写真は読み直さない（`unreadable`）ので、知らせは消えない
            // 🔴 **写真の一覧の分を読んでいる間は印だけ外す**（2026-12-25）。読み直しを通すと、その読み込みは
            // OS の写真選びの選択に入っていない残りの写真ごと取り消され、1枚外しただけで残りが並ばなかった
            if pendingAssets.isEmpty {
                pickerItems.removeAll { $0 == key }
            } else {
                setSelectionQuietly(pickerItems.filter { $0 != key })
            }
        }
    }

    /// 帯の × で外した直後の1枚。「元に戻す」（約6秒、VoiceOver の間は約15秒・`ToastCenter.shownSeconds`）で戻せる間だけ持つ
    /// （2026-12-16・デザインの頁28 案2・ひゃんさん「4つとも作る」）
    struct PendingRemoval {
        let item: PendingPhoto
        /// 並びの何番目に居たか（戻すときに同じ所へ）
        let index: Int
        /// ライブラリの選択の中の何番目に居たか（ライブラリから選んだ写真だけ）
        let pickerIndex: Int?
        let groupId: String?
        let restoredDraft: Bool
    }
    /// 戻せる間の1枚。**端末の下書きと置いた本体は、戻せなくなってから片付ける**（`commitPendingRemoval`）
    private(set) var pendingRemoval: PendingRemoval?
    private var pendingRemovalCommit: Task<Void, Never>?
    /// 外したときの知らせ（「取り消す」を添える）
    static var removedToast: String { L("写真を外しました", "Photo removed") }
    /// 戻せる時間（知らせの「取り消す」と同じ長さに少し足す。知らせが消える前に片付けない）
    static func removalUndoSeconds(voiceOver: Bool = ToastVoice.system.isRunning()) -> TimeInterval {
        ToastCenter.shownSeconds(ToastCenter.undoDuration, pressable: true, voiceOver: voiceOver) + 0.5
    }

    /// 帯の × から外す。**戻せる形で外したら true**（画面が「取り消す」付きの知らせを出す）。
    /// 写真を読み込んでいる間は戻せる形にしない（選択の読み直しと重なるため、今までどおり外して false）
    @discardableResult
    func removeUndoably(_ photoId: UUID) -> Bool {
        guard !isWorking, let index = items.firstIndex(where: { $0.id == photoId }) else { return false }
        guard !isLoadingPicked else {
            remove(photoId)
            return false
        }
        commitPendingRemoval()
        let item = items[index]
        let pickerIndex = item.pickerItem.flatMap { key in pickerItems.firstIndex(of: key) }
        // 先に控える（`items` の didSet が編集の元を消さないように）
        pendingRemoval = PendingRemoval(item: item, index: index, pickerIndex: pickerIndex,
                                        groupId: groupId, restoredDraft: restoredDraft)
        detach(photoId)
        dropMarksIfEmpty()
        // 選択から外すのは静かに（読み直しを走らせない。読み込み中でないことは上で確かめた）。
        // 読み直しが走ると、戻す前に端末の写しを片付けてしまう
        if let pickerIndex { setSelectionQuietly(pickerItems.enumerated().filter { $0.offset != pickerIndex }.map(\.element)) }
        pendingRemovalCommit?.cancel()
        let seconds = Self.removalUndoSeconds()
        pendingRemovalCommit = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.commitPendingRemoval()
        }
        return true
    }

    /// 外した1枚を戻す（「取り消す」）。戻せたら true。送っている間・もう片付けた後は false
    @discardableResult
    func undoRemoval() -> Bool {
        guard !isWorking, let pending = pendingRemoval else { return false }
        pendingRemoval = nil
        pendingRemovalCommit?.cancel()
        pendingRemovalCommit = nil
        var item = pending.item
        // 外したときに描いている途中だった編集後のサムネは、もう一度描く（下の `applyEdit` と同じ）
        let needsStrip = item.editedPreview == nil && !item.recipe.isIdentity
        if needsStrip { item.recipe = .identity }
        items.insert(item, at: min(pending.index, items.count))
        if items.count == 1 {
            // 最後の1枚を外して空になったときに下ろした印を戻す
            groupId = pending.groupId
            restoredDraft = pending.restoredDraft
        }
        if let key = item.pickerItem, !pickerItems.contains(key) {
            var selection = pickerItems
            selection.insert(key, at: min(pending.pickerIndex ?? selection.count, selection.count))
            setSelectionQuietly(selection)
        }
        if needsStrip, !applyEdit(item.id, recipe: pending.item.recipe),
           let i = items.firstIndex(where: { $0.id == item.id }) {
            // 開けない写真（送った後など）は描き直さず、編集だけ元に戻す
            items[i].recipe = pending.item.recipe
        }
        startPlaceLookup(for: item)
        return true
    }

    /// 戻せる間の1枚を、もう戻せないものとして片付ける（置いた本体と端末の写し）。
    /// 時間切れのほか、別の写真を外す・選び直す・下書きに残す・投稿する・閉じる前に呼ぶ
    func commitPendingRemoval() {
        guard let pending = pendingRemoval else { return }
        pendingRemoval = nil
        pendingRemovalCommit?.cancel()
        pendingRemovalCommit = nil
        discardStaged(pending.item.id)
        forgetStoredCopies(of: pending.item.id)
        dropMarksIfEmpty()
        let inUse = Set(items.compactMap(\.editSource))
        if inUse != editSources.urls { editSources.keep(only: inUse) }
    }

    /// 並びから外す（画面の上の分だけ）。端末の写し・置いた本体・ライブラリの選択は呼ぶ側が決める
    @discardableResult
    private func detach(_ photoId: UUID) -> PendingPhoto? {
        placeTasks[photoId]?.cancel()
        placeTasks[photoId] = nil
        stripRenders[photoId]?.cancel()
        stripRenders[photoId] = nil
        // 元の写真を載せる1枚を外したら、次の写真に引き継ぐ
        inspiredCarrier.removed(photoId)
        // 🔴 1組だけ書いている間に**先頭の写真を外したら、書いた撮影地・題・説明を次の写真へ移してから外す**
        // （欄は先頭の写真のもの。そのまま外すと書いた値が消える・2026-11-18 確かめ役の指摘）
        if sharesFields, items.count > 1, items.first?.id == photoId {
            copySharedFields(from: items[0], toIndex: 1)
        }
        let removed = items.first { $0.id == photoId }
        items.removeAll { $0.id == photoId }
        return removed
    }

    /// **最後の1枚を外したら束の印も捨てる。** カメラの分（印なし）は
    /// 選択の読み直しを通らないので、ここで捨てないと次に撮った写真が前の投稿の束に入る。
    /// 端末の写しを片付けた後に呼ぶ（`draftKeys` が空になってから「開き直した」を下ろす）
    private func dropMarksIfEmpty() {
        guard items.isEmpty else { return }
        groupId = nil
        if restoredDraft && draftKeys.isEmpty {
            restoredDraft = false
        }
    }

    /// 本人が外した写真を、端末に残した写し（本人の下書き・自動の書きかけ・送信の控え）からも外す。
    ///
    /// 🔴 **開き直した下書きの1枚を帯の × で外したら、端末の下書きからも外す**（2026-10-12 判断）。
    /// 触らないとディスクに残り、次に「下書きを続けますか？」で蘇る。自動で残した書きかけ・送信の控えも
    /// 同じ（2026-10-16）。
    ///
    /// 🔴 **2026-10-16 判断: 帯の × とライブラリの選択を外す道（`loadPicked` の `dropped`）の両方でここを通す。**
    /// 以前は × だけが外していて、A・B を送って B だけ残った後に「追加」で B の選択を外すと、
    /// B が控えに残ったまま次の起動の「送れなかった投稿」から戻り、本人が外した写真が投稿されえた
    private func forgetStoredCopies(of photoId: UUID) {
        if let key = draftKeys[photoId] {
            // 一覧から開いた下書きは、この場では記録から消さない（`pendingEntryRemovals` の注記・#400）
            if drafts?.entryId != nil {
                pendingEntryRemovals.append(key)
            } else if let drafts, let draftOwner {
                drafts.removeItem(key: key, for: draftOwner)
            }
            draftKeys[photoId] = nil
        }
        if let key = autoKeys[photoId] {
            if let autoDrafts, let draftOwner { autoDrafts.removeItem(key: key, for: draftOwner) }
            autoKeys[photoId] = nil
        }
        if let key = journalKeys[photoId] {
            if let journalStore, let draftOwner { journalStore.removeItem(key: key, for: draftOwner) }
            journalKeys[photoId] = nil
        }
    }

    /// 選ばれた写真を読み、**その場で EXIF を落とす**。
    /// 落とせなかったら受け付けない（`ImagePreparer` の関所）。
    ///
    /// **1枚でも読めたら、読めたぶんは受ける。** 全部捨てると、
    /// 1枚の壊れた写真のために選び直しになる（Web も落ちた枚数だけ伝える）。
    ///
    /// `retryingUnreadable`: 「もう一度読み込む」（`retryUnreadable`）から。選び足していなくても
    /// 読めなかった写真を読み直す
    private func loadPicked(_ picked: [PhotosPickerItem], retryingUnreadable: Bool = false) async {
        // 走り出す前に取り消された回は、古い選択で一覧を削らない
        guard !Task.isCancelled else { return }
        // 選び直したら、外したばかりの1枚はもう戻せない（選択と並びを読み比べる前に片付ける）
        commitPendingRemoval()
        // 写真の一覧の分を読んでいる途中なら、残りを「読み込んでいない」に回す（黙って減らさない）
        let interrupted = setAsidePendingAssets()
        // 下書きや控えから戻した写真は、写真選びに印が付かない（`restoreDraft`）。同じ写真を選んだら、もう並んでいる
        // 写真の印にする（前は新しい写真に見えて、同じ写真が2枚並んだまま投稿できた）
        for index in items.indices where items[index].pickerItem == nil {
            guard let id = items[index].libraryId, let same = picked.first(where: { $0.itemIdentifier == id }) else { continue }
            items[index].pickerItem = same
        }
        // **選び直しは差分で。** 外した分だけ落とし、足した分だけ読む。
        // 以前は丸ごと入れ替えていて、「追加」を押すと打った題やカメラで撮った
        // 分まで消えていた（2026-09-26 のレビュー）
        let diff = PickerReconcile.reconcile(items: items.map(\.pickerItem), picked: picked)
        // 🔴 **本当に選び足したときだけ読む。** 読めなかった写真の扱いは `toLoad` の注記
        let plan = PickerReconcile.toLoad(added: diff.added, picked: picked, unreadable: unreadable,
                                          retry: retryingUnreadable)
        unreadable = plan.unreadable
        let added = plan.load
        let dropped = zip(items, diff.keep).filter { !$0.1 }.map { $0.0.id }
        // 🔴 1組だけ書いている間に**選択から先頭の写真を外したら、書いた撮影地・題・説明を残る先頭へ移してから外す**
        // （帯の × の `remove` と同じ。欄は先頭の写真のもの・2026-11-18 確かめ役の指摘）
        if sharesFields, let lead = items.first, dropped.contains(lead.id),
           let next = items.firstIndex(where: { !dropped.contains($0.id) }) {
            copySharedFields(from: lead, toIndex: next)
        }
        for id in dropped {
            placeTasks[id]?.cancel()
            placeTasks[id] = nil
            discardStaged(id)
            // 選択を外した写真も、帯の × と同じく端末の写しから外す（`forgetStoredCopies` の注記）
            forgetStoredCopies(of: id)
        }
        items.removeAll { dropped.contains($0.id) }
        // 残した写真の印は、写真選びが返した方に替える（あとで外す・送ったあとに選択から抜くとき、`==` で引く）
        for index in items.indices {
            guard let mark = items[index].pickerItem,
                  let returned = picked.first(where: { PickerReconcile.key($0) == PickerReconcile.key(mark) }),
                  returned != mark else { continue }
            items[index].pickerItem = returned
        }
        // **束の印を捨てるのは、前の写真が1枚も残らないときだけ。** 「追加」は
        // 前の写真を残すので、押し直しで公開済みの分と同じ投稿に入るべき
        // （印を捨てると、途中まで上がった投稿が2つに割れる）
        if items.isEmpty { groupId = nil }
        guard !added.isEmpty else {
            if interrupted { errorMessage = UploadSubmitBar.notLoadedMessage(unreadableAssets.count) }
            return
        }
        // 旅の下書きの写真が1枚も残っていない所から選び直した（一覧から選び直した回と同じ・`loadLibraryAssets`）
        if items.isEmpty, !retryingUnreadable { endDraftTripForNewPhotos() }
        // 一覧から読めなかった写真を、写真選びで選び直した。ここで読むので「もう一度読み込む」には残さない（2枚入らない）
        let reloading = Set(added.compactMap(\.itemIdentifier))
        unreadableAssets.removeAll { reloading.contains($0) }

        // 🔴 **選び直しの競合。** 前の読み込みは取り消されても `await` から戻ってくる。
        // 戻った先で確かめずに足すと、選び直した一覧に外したはずの写真が混ざり、
        // 前の読み込みの後片付けが「読み込み中」を早く消していた
        pickGeneration += 1
        let generation = pickGeneration
        isLoadingPicked = true
        errorMessage = nil
        songFailuresShown = 0
        didPostAll = false
        loadProgress = LoadProgress(done: 0, total: added.count)
        defer { if generation == pickGeneration { finishLoading() } }

        var failedItems: [PhotosPickerItem] = []
        /// 読めなかった1枚（場所も覚える・読み直したら選んだ順の場所へ戻す）
        func fail(_ item: PhotosPickerItem) {
            failedItems.append(item)
            if let id = item.itemIdentifier { rememberPlace(of: id) }
        }
        let load = loadPickedData
        for item in added {
            // 読み終えた枚数（読めなかった分も数える・帯の「5枚中2枚」）
            defer { if generation == pickGeneration { loadProgress?.done += 1 } }
            if Task.isCancelled { return }
            do {
                // **1枚ごとに上限時間を設ける**（`pickedLoadTimeout` の注記）。過ぎた・読めなかった写真は
                // 「読めなかった」に回し、読めた写真だけで投稿できるようにする
                // 待つのは `firstWithin`（取り消しに応えない読み込みでも時間切れが効く）
                let outcome = await AsyncTimeout.firstWithin(seconds: pickedLoadTimeout) {
                    () async -> Result<Data?, Error>? in
                    do { return .success(try await load(item)) } catch { return .failure(error) }
                }
                // 選び直し・画面を閉じた
                if Task.isCancelled { return }
                // nil は時間切れ
                guard let data = try outcome?.get() else {
                    fail(item)
                    continue
                }
                // 読んでいる間に選び直されたら、この結果は捨てる
                guard !Task.isCancelled, generation == pickGeneration else { return }
                // **`itemIdentifier` をファイル名にしない。** スラッシュを含む
                // 端末内部の ID で、キーの組み立てを壊す。拡張子は
                // `ImagePreparer` が .jpg に付け替える。整えるのは画面の処理の外で
                let result = await Self.prepareOffMain(data, with: prepareData, keep: keepEditSource)
                // 整えている間に選び直されたら、この結果は捨てる（残した元の一時ファイルも）
                guard !Task.isCancelled, generation == pickGeneration else {
                    if case .success(let (_, url)) = result, let url { try? FileManager.default.removeItem(at: url) }
                    return
                }
                switch result {
                case .success(let (prepared, source)):
                    append(prepared, pickerItem: item, editSource: source,
                           anchor: item.itemIdentifier.flatMap { unreadableAnchors.removeValue(forKey: $0) })
                case .failure:
                    fail(item)
                }
            } catch {
                fail(item)
            }
        }

        // 取り消された回の「読めなかった」は嘘になる（新しい回が読み直している）
        guard !Task.isCancelled, generation == pickGeneration else { return }
        // 覚えるのは最後まで走った回の失敗だけ（取り消しで落ちた分は読めないのではない）
        unreadable.formUnion(failedItems)
        let failed = failedItems.count
        if failed > 0 {
            // **黙って減らさない。** 「なぜか1枚少ない」まま公開させない
            errorMessage = items.isEmpty
                ? L("写真を読み込めませんでした", "Couldn't load the photos")
                : L("\(failed)枚は読み込めませんでした", "\(failed) photo(s) couldn't be loaded")
            // 1枚も並んでいなければ写真を選ぶ段のまま。選択に残すと、同じ写真を選び直しても「新しく選んだ写真なし」で
            // 何も読まれない（読み込みをやめた回と同じ扱い・`stopLoading`）
            if items.isEmpty {
                for id in unreadable.compactMap(\.itemIdentifier) { unreadableAnchors[id] = nil }
                unreadable = []
                setSelectionQuietly([])
            }
        } else if !unreadableAssets.isEmpty {
            // 写真の一覧の分がまだ残っている（上の `errorMessage = nil` で消えた知らせを言い直す）
            errorMessage = UploadSubmitBar.notLoadedMessage(unreadableAssets.count)
        }
    }

    /// 写真の一覧の分の、まだ読み終えていない写真を「もう一度読み込む」に回す（選び直しで読み込みが止まるとき・2026-12-25）。
    /// 走っている読み込みの結果は捨てさせる（`generation` が合わなくなる）
    /// - Returns: 回した写真があったか
    private func setAsidePendingAssets() -> Bool {
        guard !pendingAssets.isEmpty else { return false }
        pickGeneration += 1
        for id in pendingAssets { rememberPlace(of: id) }
        unreadableAssets.append(contentsOf: pendingAssets.filter { !unreadableAssets.contains($0) })
        pendingAssets = []
        finishLoading()
        return true
    }

    /// 読めなかった写真があるか（画面が「もう一度読み込む」を出す）。OS の写真選びの分（`unreadable`）と、
    /// 写真の一覧の分（`unreadableAssets`）の両方を見る。読み込み中・送信中は出さない
    var canRetryUnreadable: Bool {
        (!unreadable.isEmpty || !unreadableAssets.isEmpty) && !isLoadingPicked && !isWorking
    }

    /// 読めた写真が無く、読めなかった写真だけがある（閉じる確認で「下書きに保存できない」理由を言う）
    var hasOnlyUnreadable: Bool { items.isEmpty && !unreadableLibraryIds.isEmpty }

    /// 「読み込めなかった写真を外す」（2026-12-06・札 #793 の確かめ役の指摘）。読み直しても読めない写真（許可が無い・
    /// 消された）を、選んだ写真と知らせから外す。このあと書く下書き・書きかけ・送信の控えにも入らない。
    /// 開いていた下書きの記録は、帯の × と同じく保存（「この下書きを更新」）で書き直したときに外れる
    func dropUnreadable() {
        guard canRetryUnreadable else { return }
        if !unreadable.isEmpty { setSelectionQuietly(pickerItems.filter { !unreadable.contains($0) }) }
        unreadable = []
        unreadableAssets = []
        unreadableAnchors = [:]
        errorMessage = nil
    }

    /// 読めなかった写真の場所（すぐ前の写真）を覚える。読み直しで読めなかったときは前の場所のまま
    private func rememberPlace(of id: String) {
        if unreadableAnchors[id] == nil { unreadableAnchors[id] = UnreadableOrder.Anchor(after: items.last?.id) }
    }

    /// 読めなかった写真（時間切れ・iCloud から落とせなかった・読み込みをやめた）を**もう一度読む**（2026-10-03）。
    ///
    /// 今までは選び足したときに一緒に読み直すだけで（`PickerReconcile.toLoad` の注記）、
    /// 読めなかった写真を読み直す口が画面に無かった。読めた写真・打った題はそのまま残る。
    /// 写真の一覧の分を先に読み、OS の写真選びの分は、そのあともう一度押したときに読む（読み込みは1本ずつ）
    func retryUnreadable() {
        guard canRetryUnreadable else { return }
        if !unreadableAssets.isEmpty {
            let ids = unreadableAssets
            Task { [weak self] in await self?.loadLibraryAssets(ids, retrying: true) }
            return
        }
        loadTask?.cancel()
        let picked = pickerItems
        loadTask = Task { [weak self] in await self?.loadPicked(picked, retryingUnreadable: true) }
    }

    /// 読み込みの進み具合（何枚中何枚を読み終えたか・読めなかった分も数える）。読み込み中だけ。
    /// 下の帯の理由の1行が「写真を読み込んでいます（2/5）」と出す（`UploadSubmitBar.blockedReason`）
    struct LoadProgress: Equatable {
        var done: Int
        let total: Int
    }
    @Published private(set) var loadProgress: LoadProgress? {
        didSet { if let loadProgress, loadProgress != oldValue { onLoadProgress?(loadProgress) } }
    }
    /// 読み込みの進みを、投稿の画面の外の係（旅の見直しからそのまま送る `TripPoster`）へ知らせる口
    var onLoadProgress: ((LoadProgress) -> Void)?
    /// 読んでいる写真を iCloud から落としている（端末に元の画像が無い・「iPhone のストレージを最適化」）。
    /// 遅い理由を帯の1行で言う（2026-12-01・owner「選べるけど投稿できないときある」）
    @Published private(set) var loadingFromCloud = false
    /// 写真の一覧の分で、読めなかった・読むのをやめた写真の id（「もう一度読み込む」で読み直す）
    @Published private(set) var unreadableAssets: [String] = []
    /// 読めなかった写真（写真の一覧の id・OS の写真選びの `itemIdentifier`）ごとの、すぐ前に並ぶ写真（`UnreadableOrder`）。
    /// 読み直せたらそこへ差し込む（一番後ろに並べない・2026-12-06 札 #793 の確かめ役の指摘）
    private var unreadableAnchors: [String: UnreadableOrder.Anchor] = [:]
    /// 下書きに残す読めなかった写真を、**あとで写真ライブラリから読める id だけ**に絞る口（`PhotoLibrary.reachableIds`）。
    /// 許可が無い・一部だけの許可の外の写真は、開き直しても読めず「もう一度読み込む」が空回りするので残さない。試験でだけ差し替える
    var keepableLibraryIds: ([String]) -> [String] = { PhotoLibrary.reachableIds($0) }
    /// 写真の一覧の分で、まだ読み終えていない写真の id（「残りの読み込みをやめる」で `unreadableAssets` へ移す）
    private var pendingAssets: [String] = []

    /// 読み込みをやめられるか。**1枚も読めていない間もやめられる**（2026-12-01 確かめ役の指摘）——全部が iCloud にあって
    /// 圏外だと、60 秒×枚数のあいだ抜け道が無かった。やめると、写真が無ければ一覧の段に戻り、選び直せる
    var canStopLoading: Bool { isLoadingPicked && !isWorking }

    /// 「残りの読み込みをやめる」（2026-12-01 判断）。読めた写真だけで投稿できるようにする。
    ///
    /// iCloud から落とす写真は1枚に数十秒かかり、上限（`pickedLoadTimeout`・1枚 60 秒）まで1枚ずつ待つので、
    /// 何枚も選んだ回は数分「投稿する」が押せなかった（owner「写真選んだ時に選べるけど投稿できないときある」）。
    /// やめた写真は読めなかった写真と同じ扱いで残し、「もう一度読み込む」で読み直せる。黙って減らさない
    ///
    /// 🔴 **1枚も読めていないうちにやめたら、選び直す前に戻す**（2026-12-02 確かめ役の指摘）。やめた写真を「読めなかった」に
    /// 残すと、一覧の段で同じ写真を選び直しても `PickerReconcile.toLoad` が読み直さず（読めなかった分だけの選び直しは読まない）、
    /// 「写真の読み込みをやめました」のまま何も起きなかった。読めなかった印も選択も空にする
    func stopLoading() {
        guard canStopLoading else { return }
        // 走っている読み込みの結果を捨てさせてから止める（`generation` が合わなくなる）
        pickGeneration += 1
        loadTask?.cancel()
        loadTask = nil
        if items.isEmpty {
            unreadable = []
            // 旅の下書きは選んだ写真を残し、一覧の段の「もう一度」で読み直せるようにする（`unreadDraft`・2026-12-27）。
            // 別の写真を選べば `endDraftTrip` が忘れるので、選び直しの邪魔はしない
            unreadableAssets = tripPlan == nil ? [] : unreadableAssets + pendingAssets
            unreadableAnchors = [:]
            pendingAssets = []
            setSelectionQuietly([])
            finishLoading()
            errorMessage = UploadSubmitBar.stoppedMessage
            return
        }
        // OS の写真選びの分: 選んだのにまだ並んでいない写真
        let present = Set(items.compactMap(\.pickerItem))
        let notLoaded = pickerItems.filter { !present.contains($0) }
        unreadable.formUnion(notLoaded)
        // やめた写真は、読めた写真の後ろ（選んだ順のまま）
        for id in notLoaded.compactMap(\.itemIdentifier) + pendingAssets { rememberPlace(of: id) }
        // 写真の一覧の分
        unreadableAssets.append(contentsOf: pendingAssets.filter { !unreadableAssets.contains($0) })
        pendingAssets = []
        let left = notLoaded.count + unreadableAssets.count
        finishLoading()
        errorMessage = left > 0 ? UploadSubmitBar.notLoadedMessage(left) : nil
    }

    /// 読み込み中の印と進み具合を下ろす（読み込みの終わり・やめたとき）
    private func finishLoading() {
        isLoadingPicked = false
        loadProgress = nil
        loadingFromCloud = false
    }

    /// 写真の一覧（`LibraryGrid`）のマスの中身を読む口（端末の写真ライブラリの1枚）。試験でだけ差し替える。
    /// 2つ目の引数は、iCloud から落とし始めたときに呼ぶ（`PhotoLibrary.imageData` の `onDownload`）
    var readLibraryAsset: (String, @escaping @Sendable () -> Void) async -> Data? = { id, onDownload in
        // 画面写真の試験の旅（`DevelopPreview`）は同梱の絵。ふだんは見本の id が無いので通らない
        if let sample = DevelopPreview.sampleData(for: id) { return sample }
        return await PhotoLibrary.imageData(for: id, onDownload: onDownload)
    }

    /// 写真の一覧（`LibraryGrid`・2026-11-18 判断・案 B1）で選んだ写真を、選んだ順に読み込んで並べる。
    ///
    /// 読み方の決まりは OS の写真選び（`loadPicked`）と同じ: **1枚ごとに上限時間**（`pickedLoadTimeout`）、
    /// 読めた分だけ受け、読めなかった枚数は黙らずに言う。整えるのは画面の処理の外（`prepareOffMain`）。
    /// 一度に扱うのは `maxSelection` まで（並んでいる写真と合わせて）。送っている間・読み込み中は受けない
    ///
    /// 2026-12-01: 読めなかった写真は `unreadableAssets` に残して「もう一度読み込む」で読み直せるようにし（`retrying`）、
    /// 読む仕事は `loadTask` に置く（「残りの読み込みをやめる」で iCloud からの読み込みも止める）
    ///
    /// - Returns: 最後まで読んだか。受けなかった（読み込み中・送っている）回と、途中でやめた・選び直された回は false
    ///   （画面は true のときだけ一覧の「選択」の印を下ろす。やめた回は印を残して選び直しやすくする）
    @discardableResult
    func loadLibraryAssets(_ ids: [String], retrying: Bool = false, plan: TripPostPlan? = nil) async -> Bool {
        guard !ids.isEmpty, !isWorking, !isLoadingPicked else { return false }
        let room = max(0, Self.maxSelection - items.count)
        // もう並んでいる写真は読まない（同じ写真を2枚入れない）
        let present = Set(items.compactMap(\.libraryId))
        let wanted = Array(ids.filter { !present.contains($0) }.prefix(room))
        guard !wanted.isEmpty else { return false }
        // 旅の下書きから来た回は、読む前に「旅の写真から」の投稿にする（1枚目が並んだ瞬間から、まとめて投稿の形で出す）。
        // 旅の下書きの写真を全部外した・1枚も読めなかったあと、一覧から選び直した回は、ふつうの投稿に戻す
        if items.isEmpty, !retrying {
            endDraftTripForNewPhotos()
            // 🔴 束の印と公開範囲も**読む前に**入れる（2026-12-29）。1枚目が並べば公開範囲の行は押せるので、読み終えてから
            // 入れると、その間に「非公開」へ替えた人の投稿が、黙って全体に公開へ戻っていた
            if let plan {
                tripPlan = plan
                fromTripImport = true
                isDaily = false
                groupId = plan.groupId
                setVisibility(published: plan.published, audience: plan.audience)
            }
        }
        pickGeneration += 1
        let generation = pickGeneration
        isLoadingPicked = true
        loadProgress = LoadProgress(done: 0, total: wanted.count)
        errorMessage = nil
        songFailuresShown = 0
        didPostAll = false
        // 新しく選んだ回は前の「読めなかった」を忘れる（一覧から選ぶのは写真がまだ無いときだけ）
        unreadableAssets = retrying ? unreadableAssets.filter { !wanted.contains($0) } : []
        // 旅の「もう一度」も読み直し（旅の写真のほかは、OS の写真選びで選んだ写真かもしれない）
        if !retrying, plan == nil { fileLocationOnly.subtract(wanted) }
        pendingAssets = wanted
        loadTask?.cancel()
        let task = Task { [weak self] in _ = await self?.readLibraryAssets(wanted, generation: generation) }
        loadTask = task
        await task.value
        return generation == pickGeneration
    }

    /// 写真アプリに付いた、その写真の位置を読む口。試験でだけ差し替える
    var libraryLocation: DevelopPhotos.Locate = { await PhotoLibrary.location(for: $0) }
    /// 写真アプリの位置を入れない写真（下書きから読み直す写真）。OS の写真選びで選んだ写真が混ざり、
    /// その写真は本人が「位置情報」を外して選んだかもしれない
    private var fileLocationOnly = Set<String>()

    /// ファイルに位置の無い写真に、写真アプリに付いた位置を入れる（撮影地の町名は、今までと同じく `append` が引く）。
    /// 🔴 「地図に位置を載せる」がオフなら読まない。家の近くの位置は、このあと `append`（`TripPostPlan.settled`）が外す
    private func located(_ made: ImagePreparer.Prepared, id: String) async -> ImagePreparer.Prepared {
        let trip = tripPlan?.trip
        let isTripShot = trip?.shots.contains { $0.id == id } == true
        guard usesLocation, isTripShot || !fileLocationOnly.contains(id) else { return made }
        return await DevelopPhotos.located(made, id: id, trip: trip, locate: libraryLocation)
    }

    private func readLibraryAssets(_ wanted: [String], generation: Int) async {
        defer { if generation == pickGeneration { finishLoading() } }
        var failed = 0
        /// 読めなかった1枚。🔴 **その場で `unreadableAssets` に入れる**（2026-12-01 確かめ役の指摘）: 最後にまとめて入れると、
        /// あとの写真を読んでいる間に「残りの読み込みをやめる」を押したとき、先に読めなかった写真が読み直しの対象から消えた
        func fail(_ id: String) {
            pendingAssets.removeAll { $0 == id }
            loadProgress?.done += 1
            if !unreadableAssets.contains(id) { unreadableAssets.append(id) }
            rememberPlace(of: id)
            failed += 1
        }

        let read = readLibraryAsset
        // iCloud から落とし始めた（PhotoKit の進み具合の口は別の糸から何度も呼ばれる）。
        // 印を立てる仕事は**この読み込みの中で1回だけ**積む（一度だけの印・2026-12-01 確かめ役の指摘）
        let notified = Locked(false)
        let onDownload: @Sendable () -> Void = { [weak self] in
            let first = notified.withLock { sent -> Bool in
                defer { sent = true }
                return !sent
            }
            guard first else { return }
            Task { @MainActor in
                guard let self, generation == self.pickGeneration else { return }
                self.loadingFromCloud = true
            }
        }
        for id in wanted {
            // nil は時間切れ（`firstWithin`）、`.some(nil)` は読めなかった
            let outcome: Data?? = await AsyncTimeout.firstWithin(seconds: pickedLoadTimeout) { () async -> Data?? in
                .some(await read(id, onDownload))
            }
            // 読んでいる間に OS の写真選びで選び直された・閉じた・読み込みをやめた
            guard generation == pickGeneration else { return }
            guard let data = outcome ?? nil else {
                fail(id)
                continue
            }
            var result = await Self.prepareOffMain(data, with: prepareData, keep: keepEditSource)
            if case .success(let (made, source)) = result { result = .success((await located(made, id: id), source)) }
            guard generation == pickGeneration else {
                if case .success(let (_, url)) = result, let url { try? FileManager.default.removeItem(at: url) }
                return
            }
            // 並べ終えるまでは「まだ」に数える（整えている間にやめたら、この1枚も読み直せるように残す）
            switch result {
            case .success(let (_, url)) where Task.isCancelled:
                // 整えている間に写真選びで選び直された（この読み込みは止められた）。ここで並べると、選び直した選択に
                // 印が無いので「外した」と読まれて消える。「もう一度読み込む」に残す（2026-12-25）
                if let url { try? FileManager.default.removeItem(at: url) }
                fail(id)
            case .success(let (made, source)):
                pendingAssets.removeAll { $0 == id }
                loadProgress?.done += 1
                // 「追加」で OS の写真選びを開いたときに印が付くよう、選択にも入れる（読み直しは走らせない）
                let mark = PhotosPickerItem(itemIdentifier: id)
                append(made, pickerItem: mark, editSource: source, anchor: unreadableAnchors.removeValue(forKey: id))
                setSelectionQuietly(pickerItems.filter { $0.itemIdentifier != id } + [mark])
            case .failure:
                fail(id)
            }
        }
        if failed > 0 {
            // **黙って減らさない**（`loadPicked` と同じ言い方）
            errorMessage = items.isEmpty
                ? L("写真を読み込めませんでした", "Couldn't load the photos")
                : L("\(failed)枚は読み込めませんでした", "\(failed) photo(s) couldn't be loaded")
        }
    }

    /// 1枚を待ち行列に足し、撮影地を引き始める。試験から呼ぶので private にしない
    ///
    /// `anchor`: 読み直した写真の場所（`UnreadableOrder`）。あれば、選んだ順の場所へ差し込む（無ければ一番後ろ）
    ///
    /// 🔴 **旅の決まり（家の近くなら位置を外す・撮影日を補う）はここだけで掛ける**（`TripPostPlan.settled`）。
    /// 前は写真の一覧の読み込みでだけ掛けていて、「追加」から選び直した同じ写真に家の位置が付いた
    func append(_ made: ImagePreparer.Prepared, pickerItem: PhotosPickerItem? = nil, editSource: URL? = nil,
                anchor: UnreadableOrder.Anchor? = nil) {
        let settled = pickerItem?.itemIdentifier.flatMap { tripPlan?.settled(made, id: $0) } ?? made
        // 日常では位置を持たない
        let prepared = isDaily ? settled.withoutLocation() : settled
        var photo = PendingPhoto(prepared: prepared)
        photo.locationUnread = isDaily
        photo.pickerItem = pickerItem
        photo.libraryId = pickerItem?.itemIdentifier ?? made.libraryId
        photo.editSource = editSource
        // 旅の見直しで決まった撮影地を先に入れる（入っていれば、下で地名を引き直さない）
        if let place = photo.libraryId.flatMap({ tripPlan?.places[$0] }) ?? prepared.place { photo.take(place) }
        // 帯のサムネは**画面の処理の外で小さく作る**（`StripThumb`）。届くまでは地の色
        startStripThumb(for: photo.id, prepared: prepared)
        if let anchor {
            insert(photo, at: anchor)
            return
        }
        // **スポットから開いたときは、撮影地をそのスポットにする**（座標から引き直さない）。
        // ただし**写真の位置がスポットから遠い写真は普通の投稿**（別の旅の写真を混ぜて選んだ）。
        // 位置のある写真は写真の座標をそのまま送る（撮った場所の方が正しい）。
        // スポットの座標を使うのは位置の無い写真だけ
        if !isDaily, let spot, spot.covers(prepared) {
            // 位置の無い写真の座標は送るときに決める（`coordsToSend(spot:)`）
            // スポットの名前は写真から引いた地名ではないので `fillAutomatically` を通さない
            // （座標は `coordsToSend(spot:spots:)` がスポットとの距離で決める・2026-10-07）
            photo.location = spot.name
            items.append(photo)
            return
        }
        items.append(photo)
        // **撮影地を、写真の座標から先に埋めておく**（Web と同じ）。
        // 「撮影地の位置を付ける」がオフなら引かない（2026-10-18・`startPlaceLookup`）
        startPlaceLookup(for: photo)
    }

    /// 読み直した写真を、読めなかったときの場所へ差し込む（2026-12-06・札 #793 の確かめ役の指摘）。
    /// 同じ写真の後ろを待っている読めなかった写真は、この写真の後ろへ付け替える（読み直しは選んだ順に進むので、
    /// 待っているのはこの写真より後ろの写真。前の写真がまた読めなかったときだけ、この写真の後ろへ回る——割り切り）。
    /// 🔴 1組だけ書いている間に先頭へ入るなら、書いた撮影地・題・説明を新しい先頭へ写す（欄は先頭の写真のもの・
    /// `loadPicked` で先頭を外すときと同じ）。写した欄を撮影地の引き直しで上書きしない。
    /// 1枚だけの所へ先頭が入る回も同じ（先頭を読み直す間に書いた題が、2枚目だけに残らない）
    private func insert(_ photo: PendingPhoto, at anchor: UnreadableOrder.Anchor) {
        var photo = photo
        let index = UnreadableOrder.insertIndex(items: items.map(\.id), anchor: anchor)
        for (id, other) in unreadableAnchors where other == anchor {
            unreadableAnchors[id] = UnreadableOrder.Anchor(after: photo.id)
        }
        if index == 0, sharesFields(count: items.count + 1), let lead = items.first {
            photo.copySharedFields(from: lead)
            items.insert(photo, at: 0)
            // 写しても撮影地が空なら（位置を持たないカメラの1枚が先頭だった）、この写真の位置から引く。
            // 入っている・本人が空にしたときは引かない（`startPlaceLookup`）
            startPlaceLookup(for: photo)
            return
        }
        if let spot, spot.covers(photo.prepared) {
            photo.location = spot.name
            items.insert(photo, at: index)
            return
        }
        items.insert(photo, at: index)
        startPlaceLookup(for: photo)
    }

    /// 上げるのをやめる。**いま上げている1枚は最後まで通す**
    /// （途中で切ると S3 に迷子が残る）。残りは始めない。
    func cancel() {
        cancelled = true
    }

    /// 上がった写真に一緒に行った人を付ける。選んでいなければ何もしない（true）。付けられなかった人がいれば false
    @discardableResult
    func attachCompanions(photoId: String?) async -> Bool {
        guard !companions.isEmpty else { return true }
        guard let companionService, let photoId, !photoId.isEmpty else { return false }
        do {
            let listing = try await companionService.set(photoId: photoId, uids: companions.map(\.id))
            return (listing.notAdded ?? 0) == 0
        } catch {
            return false
        }
    }

    func submit() async {
        commitPendingRemoval()
        // 🔴 **二度押しで二重に出さない**（`StoryComposerView.post` と同じ穴）。
        // ボタンの `.disabled` は次の描画まで効かず、素早い2回押しで
        // `submit()` が2本走る
        // 読み込み中・整え中も止める（`canSubmit`）——ボタンの `.disabled` だけに頼らない
        guard canSubmit else { return }
        settleStart()
        isWorking = true
        errorMessage = nil
        resendFrom = nil
        cancelled = false
        stoppedForOwner = false
        failureNeedsEditing = false
        songFailuresShown = 0
        // 🔴 **送っている途中でアプリを離れても、少しのあいだ続けさせてもらう。**
        // 無いと裏に回った数秒後に止められ、戻ったときには通信が切れて失敗になる。
        // 本体の転送は時間切れ（30秒ほど）のあとも背景の URLSession が続け、終わって
        // 起こされたらこの窓を取り直して save へ進む（`BackgroundTransfer`）。
        // それでも落ちた写真は画面に残り、やり直しは同じ鍵で送る
        let background = BackgroundWindow(name: "photo-upload")
        defer {
            isWorking = false
            uploadingIndex = 0
            background.end()
        }

        groupId = UploadGrouping.groupIdForSubmit(current: groupId, grouping: groupsForSubmit,
                                        count: items.count,
                                        make: { UploadGrouping.newGroupId(fromTrip: fromTripImport && !isDaily) })

        var done: [UUID] = []
        // 上がった写真の撮影地（裏で上がり終えたときの知らせ・`UploadDoneNotifier`・案4）
        var donePlaces: [String] = []
        /// 送れなかった写真（「n枚目からもう一度」の番号に使う）
        var failedIds: [UUID] = []
        savedPhotoIds = []
        savedPhotos = []
        savedPhotoOwner = nil
        var failures: [String] = []
        /// 通信が届かず、途中で止めた（`UploadSummary.stopsSending`）
        var stoppedByNetwork = false
        /// 写真は上がったが曲を付けられなかった枚数。**成功に数えない**
        var songFailures = 0
        /// 前の送信の保存が通っていた（「保存済み」の 409）枚数。上がったものとして外し、知らせる
        var savedEarlier = 0
        /// そのあと運営が非公開にしていた（`UploadOutcome.hiddenByAdmin`）。これも上がったものとして外し、知らせる
        var hiddenByAdmin = false
        /// 編集した写真を共有用に書き出せず、共有から外した枚数（`UploadOutcome.shareSkipped`）
        var shareSkipped = 0
        /// 元の写真が付かなかった（`UploadOutcome.inspiredDropped`）。投稿は成功なので失敗に数えない
        var inspiredDropped = false
        /// 旅のトランクのラベル（2026-10-17）。届いた順と、手持ちがいっぱいで届かなかったか
        var dealtLabels: [(label: TrunkLabel, title: String, photoURL: URL?, shareable: Bool)] = []
        /// 届かなかった理由の一言（手持ちがいっぱい・トランクの容量）。ほかの理由は黙る
        var labelNotice: TrunkArrivals.Notice?
        /// 届いた硬貨の数（公開の投稿1件で1枚・2026-10-17 次の版）
        var dealtCoins = 0
        /// 上がった写真の観光スポット（旅のスタンプ帳の「押される瞬間」・札 #712）。選んだもの → 自動の候補
        var stampSpotIds: [String] = []
        /// 上がった写真（道の駅のスタンプを端末で読む・札 #829）
        var michiSources: [MichiStampPromptCenter.Source] = []
        // 旅へ替えた直後なら、位置を読み終えてから送る
        await locationRead?.value
        postedDaily = isDaily
        let queue = items.map(\.id)
        // 前の回の「途中で止まりました」の知らせは、送り直し始めたら消す（`UploadDoneNotifier`）
        Task { await UploadDoneNotifier.clearStopped() }
        // 🔴 **送り始める前に、送るものを控えに書く**（2026-10-16 判断）。以前は下書きから開き直した
        // 写真にしか印が無く、送っている途中でアプリが終了されると、まだ送れていない写真と題が
        // 知らせも無く消えた。上がった1枚ずつ控えから外れ（`markDraft(.posted)`）、全部上がれば消える。
        // 残っていたら次の起動で知らせ、投稿の画面の「続きから」で戻せる（届いたか分からない写真は戻さない）
        // 控えは投稿ごとの別の枠に書く（ほかの枠には触らない）。書けたら、この画面の書きかけは控えに移ったので消す
        // 2026-11-18（案 B3）: 欄が1組のとき、先頭の撮影地・題・説明を全部の写真に写してから控えに書いて送る
        // （控え・やり直しにも同じ値が残る。サーバーは1枚ずつの行のまま）
        if isDaily { shareCaption() } else if sharesFields { applySharedFields() }
        if await writeJournal(now: Date()) {
            discardAutoDraft()
            // 2026-11-22 判断（札 #687）: この画面の書きかけは控えに移ったので、この先は書きかけの枠に触らない。
            // 「投稿する」で画面を閉じて裏で送る（案 B2）ようになり、送っている間に次の投稿の画面が開いて同じ枠を持つ。
            // 前は送り終えたとき（とやり直し）の `discardAutoDraft()` が、その次の画面の書きかけを消していた
            autoDrafts = nil
        }
        // カードに使う1枚（まだ控えていなければ、この送信の先頭）。やり直しで先頭がもう控えてあれば選ばない
        cardLeadId = sharable.isEmpty ? queue.first : nil
        // 🔴 **編集した写真の書き出しは、最初の1枚を置く前に全部済ませる**（`exportAllEdited` の注記）
        let exported = await exportAllEdited(queue)
        // 撮影地が写真の近くのスポットを指すか（`PlaceCoordsRule` の (c)）を見る索引。要る写真があって
        // まだ無いときだけ、少しだけ待って読む（控えがあればすぐ返る）
        spotIndexForSubmit = await PlaceCoordsRule.index(current: spotIndexForSubmit,
                                                         needed: usesLocation && items.contains(where: \.needsSpotIndex),
                                                         fetch: fetchSpotIndex)
        for (offset, id) in queue.enumerated() {
            // **1枚ごとに見る。** 5枚選んで2枚目でやめたとき、残りを上げ始めない
            if cancelled { break }
            // 🔴 **持ち主のままか、1枚ごとに見る**（別の人の名前で上げない・`ownerStillSignedIn`）
            if let ownerStillSignedIn, !ownerStillSignedIn() {
                stoppedForOwner = true
                failures.append(L("ログインしている人が替わったため、送るのを止めました",
                                  "Sending stopped because a different account signed in."))
                break
            }
            uploadingIndex = offset + 1
            // **送る直前に引き直す。** 送信中も欄は生きているので、
            // 始めたときの写しで送ると、直した題が古い値で上がる
            guard let item = items.first(where: { $0.id == id }) else { continue }
            // 🔴 「送り始めた」印は、ここでは付けない(2026-11-07)。本体を置く PUT より前に付けると、PUT の最中に
            // アプリが終了した回は、まだ投稿されていない写真と題・撮影地が「届いたか分からない」扱いで控えから外れた
            // (`restorable`・`interruptedNotice`)。保存(`/upload/save`)を送るのは PUT の終わりを待つ側(アプリ内)だけなので、
            // PUT 中に落ちたなら投稿は確実にされていない。印は `upload()` の中、`staged` を立てた直後に付ける
            // (自動の書きかけの `inFlight`（`isUnsure`）と同じ基準)
            /// 前の回の保存が届いたか分からないまま。今回断られても、前の回で投稿されているかもしれない
            let wasUnsure = isUnsure(item.id)
            do {
                let outcome = try await upload(item, exported: exported[item.id])
                if !outcome.songAttached { songFailures += 1 }
                if outcome.savedEarlier { savedEarlier += 1 }
                if outcome.hiddenByAdmin { hiddenByAdmin = true }
                if outcome.shareSkipped { shareSkipped += 1 }
                if outcome.inspiredDropped { inspiredDropped = true }
                if let label = outcome.label { dealtLabels.append((label, outcome.title, outcome.photoURL, outcome.shareable)) }
                if let notice = TrunkArrivals.Notice(outcome.labelSkipped) { labelNotice = notice }
                dealtCoins += outcome.coin
                // 日常は、観光スポット、道の駅のスタンプ、撮影地の覚え、一緒に行った人に関わらない
                if isDaily {
                    done.append(item.id)
                    markDraft(item.id, .posted)
                    continue
                }
                // 保存で送った観光スポット、無ければ自動の候補（本人が切った写真は外す）。送った値と同じ決まり（`makeDraft`）
                let explicitSpot = UploadSpotTarget.spotIdToSend(screen: spot, for: item)
                let autoSpot = explicitSpot == nil ? autoSpotCandidate(for: item) : nil
                if let spotId = StampMoment.spotId(explicit: explicitSpot, candidate: autoSpot,
                                                   off: autoSpotOff(for: item, candidate: autoSpot)) {
                    stampSpotIds.append(spotId)
                }
                // 道の駅のスタンプを読む元（元の写真の画素・撮影日・約1kmに丸めた位置。どれも端末の外へは出さない）
                michiSources.append(.init(data: item.prepared.data, coords: item.prepared.coords,
                                          day: item.prepared.takenOn, photoId: outcome.photoId))
                done.append(item.id)
                donePlaces.append(item.location)
                // 一緒に行った人を付ける（送れなくても投稿は止めない。持ち主は写真の詳細の「付け直す」から直せる）
                await attachCompanions(photoId: outcome.photoId)
                noteTripPosted()
                // 上がった1枚はすぐ下書きから外す（束の終わりまで待たない）
                markDraft(item.id, .posted)
            } catch {
                // 保存を断られた（サーバーは写真の行を書く前に見る・`upload.ts` の `savePhoto`）なら、投稿されていない
                if !wasUnsure, error is AlbumGone || APIError.isContentRejected(error) { refusedSaves.insert(item.id) }
                // 届いていないと分かった（本体を置いていない・保存を断られた）ときだけ印を下ろす。置いたが保存が通ったか
                // 分からない（`isUnsure`）写真は立てたまま——開き直しても戻さない
                if !isUnsure(item.id) { markDraft(item.id, .notDelivered) }
                // 元の写真は、**確実に届いていない**ときだけ次の写真に引き継ぐ（鍵・PUT の失敗・保存を断られた）。
                // 届いたか分からない（`isUnsure`）間はこの写真に載せたまま——やり直しもこの写真に載せる
                if !isUnsure(item.id) || error is AlbumGone { inspiredCarrier.notDelivered(item.id) }
                // 🔴 **アルバムが無くなっていたら、そこで止めて行き先から外す。** 保存の 404 は
                // 会員でないとき（`upload.ts` の `isAlbumMember`）だけで、持ち主がアルバムを
                // 消すと会員の印も消える。残すと残りも同じ理由で全部落ち、押し直しても直らない
                // **外すのは送った宛先**（`AlbumGone` が持つ）。送信中も行き先は選び直せるので、
                // 今の `selectedAlbumId` を読むと、選び直した生きているアルバムを外していた
                failedIds.append(item.id)
                if error is OwnerChanged {
                    stoppedForOwner = true
                    failures.append(L("ログインしている人が替わったため、送るのを止めました",
                                      "Sending stopped because a different account signed in."))
                    break
                }
                if let gone = error as? AlbumGone {
                    albumGone(gone.albumId)
                    // 「もう一度」では直らない（行き先を選び直す）。裏の係は投稿の画面で直すよう案内する
                    failureNeedsEditing = true
                    failures.append(L("選んだアルバムが見つかりませんでした。消された可能性があります。行き先を選び直してください",
                                      "The album you chose wasn't found. It may have been deleted. Choose another destination."))
                    break
                }
                // 言葉の判定の断り（2026-11-26）: 「もう一度」では同じ文がまた断られる。裏の係は送り直しを出さず、
                // 投稿の画面で文を直すよう案内する（写真と文は画面のモデルが持ったまま）
                if APIError.isContentRejected(error) { failureNeedsEditing = true }
                failures.append((error as? LocalizedError)?.errorDescription
                                ?? L("投稿できませんでした", "Couldn't post"))
                // 🔴 **通信が届かないなら、次の写真へ進まずにここで止める。** 残りは並んだまま、「n枚目からもう一度」で順に続ける
                if UploadSummary.stopsSending(error) {
                    stoppedByNetwork = true
                    break
                }
            }
        }

        // 旅のトランク（2026-10-17）: 届いたラベルの画面を、投稿の画面が閉じてから出す（`RootView` が待つ）。
        // **全部上がった回に限らない**（2026-10-17 の読み直し）——一部だけ上がった・曲が付かなかった・前の保存が
        // 通っていた回でも、配られたラベルは手持ちに届いている。届かなかった理由が「手持ちがいっぱい」「容量」なら一言
        // 旅のスタンプ帳（札 #712・2026-11-23 判断）: 初めての観光スポットなら、届いた画面の硬貨のあとに押す（`StampMoment`）
        let stamp = StampBookModel.shared.pressed(spotIds: stampSpotIds, userId: savedPhotoOwner ?? draftOwner)
        TrunkArrivals.shared.deliver(dealtLabels.map { .init(label: $0.label, photoTitle: $0.title,
                                                              photoURL: $0.photoURL, shareable: $0.shareable) },
                                     notice: labelNotice, coins: dealtCoins, stamp: stamp)
        // 道の駅のスタンプ（札 #829）: 上がった写真を端末の中で読み、写っていれば投稿の画面が閉じてから1回だけ聞く
        MichiStampPromptCenter.shared.scanPosted(michiSources, ownerId: savedPhotoOwner ?? draftOwner)

        // **上がったぶんだけ待ち行列から外す。** 残したままだと、やり直しで
        // 同じ写真をもう一度上げる（枚数の枠を食う）
        let postedKeys = items.filter { done.contains($0.id) }.map(\.pickerItem)
        // 上がった写真の撮影地を「最近使った撮影地」に覚える（次の投稿で、撮影地が入らなかった写真の候補に出す・
        // 2026-11-16 判断 A11・`UploadPlaceStatus.chips`）。端末の中だけ・アカウントごと
        if !isDaily { rememberPlaces(items.filter { done.contains($0.id) }.map(\.location), userId: savedPhotoOwner ?? draftOwner) }
        items.removeAll { done.contains($0.id) }
        if !done.isEmpty { start.leftovers = Set(items.map(\.id)) }
        // 🔴 **ライブラリの選択からも外す。** 残すと、残った1枚を外す・「追加」で
        // 選び足す、のどちらでも選び直しの差分が投稿済みの写真を「新しく選ばれた」
        // と読み、**同じ写真をもう一度読み込んで上げる**（`remove` と同じ理由）
        let remaining = PickerReconcile.dropPosted(picked: pickerItems, posted: postedKeys)
        if remaining.count != pickerItems.count { setSelectionQuietly(remaining) }
        // 終わったことを手に知らせる（2026-11-14 判断・`submitHaptic`）
        switch Self.submitHaptic(posted: done.count, failed: failures.count, cancelled: cancelled) {
        case .success?: postSucceededTicks += 1
        case .failure?: postFailedTicks += 1
        case nil: break
        }
        onSubmitFinished?(savedPhotos)
        // **曲が付かなかった回は閉じない。** `didPostAll` を立てると
        // `UploadView` が即 `dismiss()` するので、警告が一度も描かれない
        if items.isEmpty && failures.isEmpty {
            // **曲が付かなかった回は閉じない。** `didPostAll` を立てると
            // `UploadView` が即 `dismiss()` するので、警告が一度も描かれない。
            // 前の公開範囲で投稿済みだった回も閉じない（その知らせを見せる）
            // 共有から外した写真がある回も閉じない（共有の画面は出さず、そのことを知らせる）
            // 元の写真が付かなかった回も閉じない（そのことを知らせる）
            if songFailures == 0 && savedEarlier == 0 && !hiddenByAdmin && shareSkipped == 0 && !inspiredDropped {
                // **いまの欄でも入切が見えているときだけ**（失敗のあと公開範囲を絞ってやり直すと、
                // 行が消えて入切が見えないまま共有の画面が開いた・6c6c42a7 のレビュー）。
                // 曲が付かなかった回は出さない（警告を共有の画面で覆い隠す）
                // 2026-11-12 判断: 公開範囲は**保存した写真ごと**に見る（`upload` の関所・控えるのは全体に公開の写真だけ）。
                // 終わった時点の欄の値では見ない——欄の値の関所は「SNS にも載せる」の入切が見えているかを見るためのもので、
                // 行を無くした今は、先に全体に公開で上がった先頭の1枚を、あとから欄を絞っただけで出さなくなる
                if shareToThreads, let lead = sharable.first {
                    // 1.1.83（資料①・2026-11-12）: 投稿したら**先頭の1枚の共有カード**を出す（透かしを入れた素の写真を
                    // 共有の画面に渡すのはやめた。カードの絵は端末で作る・`SignatureShareCardRenderer`）。
                    // カードは `didPostAll` より先に立てる（画面は立っていれば閉じずにカードの画面を出す）
                    // リンクと添える文はカードの画面が開くときに作る（`PostedShareCard.link`・`text`）
                    let card = PostedShareCard(photoData: lead.data, photo: lead.photo, title: lead.title,
                                               description: lead.description, location: lead.location)
                    if showsCardSheet() { postedCard = card } else { quietPostedCard = card }
                }
                didPostAll = done.count > 0
                // 全部上がった回は「うれしい瞬間」（評価をお願いする頃合いを数える・`ReviewPromptStore`）
                if didPostAll {
                    // 通知の説明は**評価のお願いより先に**合図する（同じ投稿で両方が来たら、説明が先に出る）。
                    // いいね・コメントが届くのは投稿してから——通知が役に立つ最初の場面（`PushPrimer`・2026-10-11）
                    // 初めての投稿の「この1枚をカバーに」は**通知の説明より前**（#304・板 51）。ここで「決めている途中」を立て、
                    // 通知の説明はそれが下りるまで待つ（`RootView.offerPushPrimerWhenIdle`）
                    CoverOfferStore.shared.notePosted(userId: savedPhotoOwner ?? draftOwner, photoIds: savedPhotoIds)
                    PushPrimerStore.shared.notePosted()
                    ReviewPromptStore.shared.noteHappyMoment()
                    // アプリを離れている間に上がり終えたら知らせる（案4・許可は新しく求めない・`UploadDoneNotifier`）
                    let place = UploadDoneNotifier.mainPlace(donePlaces)
                    let count = done.count
                    let daily = postedDaily
                    let inBackground = UIApplication.shared.applicationState == .background
                    Task { await UploadDoneNotifier.notify(place: place, count: count, daily: daily, inBackground: inBackground) }
                    // × で外した写真も、開いていた下書きから外す（`pendingEntryRemovals`・#400 の見直し）
                    applyPendingEntryRemovals()
                }
            } else {
                errorMessage = UploadSummary.withInspiredDropped(UploadEditRules.withShareSkipped(UploadSummary.withSavedEarlier(
                    UploadSummary.message(done: done.count, failures: failures,
                                          cancelled: cancelled, songFailures: songFailures),
                    savedEarlier: savedEarlier, hiddenByAdmin: hiddenByAdmin), skipped: shareSkipped), dropped: inspiredDropped)
                songFailuresShown = songFailures
            }
            // 全部上がった。送信の控えは1枚ずつ外れて空のはずだが、念のため消す（次に開いて尋ねない）
            discardJournal()
            discardAutoDraft()
            // **どちらにしても選択は捨てる。** 残すと `pickerItems` に
            // 投稿済みの写真が選ばれたまま残り、次に写真を選び直した瞬間に
            // `didSet` が走って**同じ写真がもう一度上がる**
            // （`errorMessage` は `reset()` では消えないので警告は残る）
            reset()
        } else {
            errorMessage = UploadSummary.withInspiredDropped(UploadEditRules.withShareSkipped(UploadSummary.withSavedEarlier(
                UploadSummary.message(done: done.count, failures: failures,
                                      cancelled: cancelled, songFailures: songFailures),
                savedEarlier: savedEarlier, hiddenByAdmin: hiddenByAdmin), skipped: shareSkipped), dropped: inspiredDropped)
            songFailuresShown = songFailures
            if stoppedByNetwork {
                // アプリを離れている間に止まったら知らせる（許可は新しく求めない・`UploadDoneNotifier`・2026-12-21）
                let sent = done.count
                let total = queue.count
                let inBackground = UIApplication.shared.applicationState == .background
                Task { await UploadDoneNotifier.notifyStopped(done: sent, total: total, inBackground: inBackground) }
            }
            // 送れなかった写真が残っていれば、そこからの送り直しを出す（やめた回・送れなかった写真が無い回は出さない）
            resendFrom = UploadSummary.resendAfterSubmit(queue: queue, failed: failedIds, cancelled: cancelled)
        }
    }

    /// 送る下書き（題・説明・撮影地・タグ・行き先ほか）。**画面のいまの値から作る**——
    /// 送信中も欄は生きているので、保存の直前に呼び直す（`upload` の注記）
    private func makeDraft(for item: PendingPhoto) -> PhotoDraft {
        var draft = PhotoDraft()
        draft.published = published
        draft.audience = audienceToSend
        draft.date = item.prepared.takenOn
        draft.exif = item.prepared.exif
        // **読み込み中の地の色。** Web は前から送っていて、アプリだけ
        // 送っていなかった（同じ一覧でアプリの写真の枠だけ黒いまま残る）
        draft.dominantColor = item.prepared.dominantColor
        draft.albumId = selectedAlbumId
        draft.groupId = groupId
        draft.description = item.caption
        // 日常で送るのはここまで。題、撮影地、位置、カテゴリ、タグ、観光スポット、元の写真は送らない
        draft.isDaily = isDaily
        guard !isDaily else { return draft }
        draft.title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        // 撮影地はサーバーが 200 で黙って切る(`PostLimits.location`)——送る前に切って、画面の字と保存された字をそろえる
        draft.location = PostLimits.clamp(item.location.trimmingCharacters(in: .whitespacesAndNewlines),
                                          limit: PostLimits.location)
        draft.tags = TagInput.parse(tagsText)
        // **空なら送らない**（空文字は「カテゴリ無し」ではなく空の属性になる）
        let trimmedCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.category = trimmedCategory.isEmpty ? nil : trimmedCategory
        // **選んだ撮影地の座標を優先する。** 写真に残っていた位置より、
        // 本人が選んだ地名の方が正しい（丸めはどちらも約1km）
        // 「撮影地の位置を付ける」がオフなら写真の位置は送らない（2026-10-18・`attachesLocation`）
        draft.coords = item.coordsToSend(spot: spot, spots: spotIndexForSubmit,
                                         attachesPhotoLocation: usesLocation)
        draft.spotId = UploadSpotTarget.spotIdToSend(screen: spot, for: item)
        // 自動の候補は `spotId` に書かない。本人が切った写真だけ外した印（`SpotUploadAuto`・#425）
        let autoCandidate = draft.spotId == nil ? autoSpotCandidate(for: item) : nil
        draft.spotAuto = SpotUploadAuto.spotAutoToSend(explicitSpotId: draft.spotId, candidate: autoCandidate,
                                                       off: autoSpotOff(for: item, candidate: autoCandidate))
        draft.inspiredBy = inspiredCarrier.idToSend(for: item.id, pick: inspired)
        return draft
    }

    /// 1枚の結末（写真は上がっている）
    private struct UploadOutcome {
        /// 曲まで含めて狙いどおりに終わったか。曲を付けられなかったときだけ `false`
        var songAttached = true
        /// 前の送信の保存が通っていた（「保存済み」の 409）。公開範囲は前に選んだもの
        var savedEarlier = false
        /// 前の送信で上がり、そのあと運営が非公開にした写真（送り直しは 403 `HIDDEN_BY_ADMIN`）
        var hiddenByAdmin = false
        /// 編集した写真を共有用に書き出せず、共有に回さなかった（元の絵を黙って渡さない）
        var shareSkipped = false
        /// 元の写真を送ったのに付かなかった（非公開・削除・ブロック。投稿は成功・`InspiredBy.wasDropped`）
        var inspiredDropped = false
        /// 旅のトランクのラベル（保存の応答の `label`・2026-10-17）と、配られなかった理由
        var label: TrunkLabel?
        var labelSkipped: TrunkLabelSkip?
        /// 配られた硬貨（0 か 1・2026-10-17 次の版）
        var coin = 0
        /// 送った題（届いた画面の「「…」を投稿したお礼です」）
        var title = ""
        /// 保存の応答の写真の一覧用の画像（届いた画面の写真・2026-11-08）
        var photoURL: URL?
        /// 写真へのリンクを共有してよい投稿か（届いた画面の副ボタン）
        var shareable = false
        /// 保存した写真の id（道の駅のスタンプの記録が持つ・札 #829）
        var photoId: String?
    }

    /// - Returns: 写真は上がっている。曲・前の保存のことは `UploadOutcome`。
    ///   **ここで `errorMessage` に書かない**——呼び出し元が最後にまとめて出す
    ///   （途中で書くと、全部成功と見なされた `reset()` のあとに画面が閉じて消える）
    private func upload(_ item: PendingPhoto, exported: Exported? = nil) async throws -> UploadOutcome {
        var draft = makeDraft(for: item)

        // 🔴 **やり直しは前回の鍵で保存する**（`UploadService.stage` の注記）。
        // 保存が落ちた写真は本体を置き直さない——新しい鍵で送ると、前回の保存が
        // 実は通っていたときに同じ写真が2枚になる
        // 一覧用の 512px も同じ回で置く（`UploadService.stagePhoto`）。やり直しは前回のサムネも使い回す
        //
        // **編集した写真は、元から書き出した1枚を置く**（`preparedToSend`）。控えた鍵が別の編集の
        // 画像なら使わない（`UploadEditRules.reusesStaged`。編集の錠があるのでふつうは起きない）
        let placed: UploadService.Staged
        // 置いた本体。やり直し（前の鍵を使う）では書き出し直さない（共有に要るときだけ下で作る）
        var body: ImagePreparer.Prepared?
        if let already = staged[item.id],
           UploadEditRules.reusesStaged(stagedWith: stagedEdits[item.id]?.recipe, current: item.recipe) {
            placed = already
            // 断られた写真の保存をもう一度送る。ここからはまた、届いたか分からない
            if refusedSaves.remove(item.id) != nil { markDraft(item.id, .sending) }
            if let edit = stagedEdits[item.id] { draft.dominantColor = edit.dominantColor }
        } else {
            discardStaged(item.id)
            // 編集した写真は送り始める前に書き出してある（`exportAllEdited`）
            let toSend = try await bodyToSend(item, exported: exported)
            body = toSend
            // 代表色は**置く絵から**（編集後。無編集なら整えたときの色のまま）。撮影情報は原本のまま
            draft.dominantColor = toSend.dominantColor
            placed = try await uploads.stagePhoto(toSend)
            staged[item.id] = placed
            refusedSaves.remove(item.id)
            stagedEdits[item.id] = (item.recipe, toSend.dominantColor, JPEGSize(jpeg: toSend.data))
            // 本体を置いた。ここから先は保存が通ったか分からない——開き直した下書きの写真なら「送り始めた」印
            // (落ちても、開き直したときに二重に上げない)。やり直しで `staged` が残っている回(上の分岐)は印が付いたまま（保存を断られた写真だけ付け直す）
            markDraft(item.id, .sending)
        }
        // 🔴 **保存の直前に、いまの行から下書きを作り直す**（2026-10-03）。下書きは送り始めに
        // 作っていたので、画像を書き出して置くまで（数秒）の間に直した題・説明・撮影地は
        // **古い値のまま保存され、保存のあと行ごと消えて黙って失われた**。
        // 画像から決まる値（代表色）だけは置いた絵のものを引き継ぐ
        // 🔴 **保存を送る直前にも、持ち主のままかを見る**（2026-11-18 確かめ役の指摘）。1枚ごとの確かめは本体を置く前で、
        // 置いている間（数秒〜）に人が替わると、保存の鍵（`AuthGateway.idToken()`）は新しい人のものになり、
        // 前の人の写真と文が新しい人の名前で上がる。違えば止める。置いた本体は `staged` に残す（持ち主に戻ればその鍵で保存する）
        if let ownerStillSignedIn, !ownerStillSignedIn() { throw OwnerChanged() }
        let placedColor = draft.dominantColor
        draft = makeDraft(for: items.first(where: { $0.id == item.id }) ?? item)
        draft.dominantColor = placedColor
        // サーバーの行に寸法が付くのはサイトの作り直しのあと。それまで写真を切らずに並べるための覚え（`PhotoSizeLedger`）
        let placedSize = stagedEdits[item.id]?.size
        let photo: Photo?
        var outcome = UploadOutcome()
        outcome.title = draft.title
        do {
            let saved = try await uploads.save(draft, presigned: placed.main, thumbUrl: placed.thumb?.publicUrl)
            if let row = saved.photo { PhotoSizeLedger.shared.note(photoId: row.id, src: row.src, size: placedSize) }
            photo = saved.photo.map { PhotoSizeLedger.shared.apply(to: $0) }
            outcome.photoURL = saved.photo?.gridImageURL
            outcome.photoId = saved.photo?.id
            // 日常には硬貨もラベルも付かない（応答の `labelSkipped` も見ない）
            if !draft.isDaily {
                outcome.shareable = ThreadsShare.isEligible(published: draft.published, audience: draft.audience)
                outcome.label = saved.label
                outcome.labelSkipped = saved.labelSkipped
                outcome.coin = saved.coin
            }
        } catch let error as APIError {
            // **保存の 404 だけ**が「アルバムが無い」。S3 への PUT の 404 は別の失敗
            if let albumId = draft.albumId, case .server(404, _) = error { throw AlbumGone(albumId: albumId) }
            // 🔴 **「保存済み」の 409 は、前の送信の保存が通っていた印。** 上がったものとして外す
            // （残すと押し直しても同じ鍵・同じ 409 で抜けられない・`visibilityLocked` の注記）。
            // 公開範囲は前に選んだもの——今回の値では無いので、共有・スポットの数には入れない
            // 運営が非公開にした断り（403）も、サーバーに写真があるときだけ返る。押し直しても同じ断りなので、同じく外す
            let isHidden = error.isHiddenByAdmin
            guard isHidden || UploadSummary.isSavedAlready(error) else { throw error }
            if let id = placed.main.photoId {
                PhotoSizeLedger.shared.note(photoId: id, src: placed.main.publicUrl, size: placedSize)
            }
            staged[item.id] = nil
            stagedEdits[item.id] = nil
            outcome.savedEarlier = !isHidden
            outcome.hiddenByAdmin = isHidden
            // 前の保存に元の写真を載せていたなら、それで付いている（付いたかは分からない）——もう付けない
            if draft.inspiredBy != nil { inspiredSaved(item.id) }
            if let song {
                // 写真の ID が分からなければ曲は付けられない——付いたことにしない（知らせる側に倒す）
                if let id = placed.main.photoId {
                    var patch = PhotoPatch()
                    patch.song = song
                    do { try await photoService.update(photoId: id, patch: patch) } catch { outcome.songAttached = false }
                } else {
                    outcome.songAttached = false
                }
            }
            return outcome
        }
        staged[item.id] = nil
        stagedEdits[item.id] = nil
        if let photo {
            savedPhotoIds.append(photo.id)
            savedPhotos.append(photo)
            if savedPhotoOwner == nil { savedPhotoOwner = photo.userId }
            onSaved?(photo)
        }
        // 元の写真は1枚に付けたら済み（付かなかった回も、同じ理由で次の写真も付かないので送らない）
        if draft.inspiredBy != nil {
            inspiredSaved(item.id)
            outcome.inspiredDropped = InspiredBy.wasDropped(sent: draft.inspiredBy, saved: photo)
        }
        // 🔴 関所: 全体に公開で保存した写真だけをカードに控える（絞った写真を外の SNS に流さない・`ThreadsShare`）。
        // 控えるのはカードに使う先頭の1枚だけ（`cardLeadId`）
        // 日常にはカードを出さない（カードは旅の題と撮影地で組む）
        if !draft.isDaily, item.id == cardLeadId, let savedPhoto = photo,
           ThreadsShare.isEligible(published: draft.published, audience: draft.audience) {
            let id = savedPhoto.id
            // 共有に渡すのも**置いた絵**（編集後）。やり直しで書き出していなければ、載せる設定のときだけ
            // ここで作る。🔴 **作れなければ共有に回さず知らせる**——編集前の絵を黙って渡さない
            // （投稿したのは編集後なので、SNS と見た目が割れる）
            if !UploadEditRules.needsExport(item.recipe) {
                sharable.append((item.prepared.data, id, draft.title, draft.description, draft.location, savedPhoto))
            } else if let data = body?.data {
                sharable.append((data, id, draft.title, draft.description, draft.location, savedPhoto))
            } else if shareToThreads {
                // やり直し（前の鍵を使う）でも、共有の絵は送り始める前に書き出してある（`exportAllEdited`）
                // （`if let … = try? await` を1行に書くと構文の検査の tree-sitter が読めない）
                let rebuilt = try? await bodyToSend(item, exported: exported)
                if let data = rebuilt?.data {
                    sharable.append((data, id, draft.title, draft.description, draft.location, savedPhoto))
                } else {
                    outcome.shareSkipped = true
                }
            }
        }
        if photo != nil, UploadSpotTarget.countsForScreen(sentSpotId: draft.spotId, screen: spot,
                                                          published: draft.published,
                                                          everyone: draft.audience == .everyone) {
            postedToSpot += 1
        }
        // **曲は保存のあと。** `POST /upload/save` は song を受け取らない
        // ので、`PUT /photos/{id}` で付ける。ここが落ちても写真は
        // 上がっているので、投稿そのものは失敗にしない
        if let song, let id = photo?.id {
            var patch = PhotoPatch()
            patch.song = song
            do {
                try await photoService.update(photoId: id, patch: patch)
            } catch {
                outcome.songAttached = false
            }
        }
        return outcome
    }

    /// 保存がアルバムの 404 で断られた。`albumId` は**その保存で送った宛先**
    private struct AlbumGone: Error { let albumId: String }
    /// 本体を置いている間に、ログインしている人が替わった（保存を送らずに止める・`ownerStillSignedIn`）
    private struct OwnerChanged: Error {}

    private func albumGone(_ albumId: String) {
        albums.removeAll { $0.id == albumId }
        if selectedAlbumId == albumId { selectedAlbumId = nil }
        onAlbumGone?(albumId)
    }

    /// 選択から印を外すだけで、**読み直しを起こさない。**
    ///
    /// didSet を通しても、今は読めなかった写真を読み直さない（`unreadable`）が、
    /// 送信の後始末で走らせる理由も無い（一部だけ上がった回の「残りは投稿できて
    /// いません」を、読み込みの知らせで消しかけた経緯がある）。
    /// **使うのは、送信の後始末と、1枚も読めていないうちに読み込みをやめた・読めずに終わったとき（`stopLoading`・`loadPicked`）と、読めなかった写真を外すとき
    /// （`dropUnreadable`）と、写真の一覧から読み終えた写真に印を付けるとき（`readLibraryAssets`・2026-12-21）と、
    /// 帯の × で外すとき（`removeUndoably`、写真の一覧の分を読んでいる間の `remove`）だけ。**
    /// どれも写真選びの分の読み込みは走っていない（送信中は選び直せない。やめたときは先に止めている。
    /// 外すのは読み込み中でないとき。一覧の分は読み終えた1枚を足す・外した1枚を抜くだけ）
    private func setSelectionQuietly(_ selection: [PhotosPickerItem]) {
        isSettingSelectionQuietly = true
        defer { isSettingSelectionQuietly = false }
        pickerItems = selection
    }

    /// 置いたまま保存していない本体を片付ける（本人がその写真を外した）
    private func discardStaged(_ photoId: UUID) {
        stagedEdits[photoId] = nil
        guard let placed = staged[photoId] else { return }
        staged[photoId] = nil
        let uploads = self.uploads
        Task { for key in placed.keys { await uploads.discard(key: key) } }
    }

    private func reset() {
        pickerItems = []
        unreadableAssets = []
        unreadableAnchors = [:]
        placeTasks.values.forEach { $0.cancel() }
        placeTasks = [:]
        stripRenders.values.forEach { $0.cancel() }
        stripRenders = [:]
        lookOffer = nil
        items = []
        groupId = nil
        isDaily = false
        resumesPost = false
        song = nil
        companions = []
        inspired = nil
        inspiredCarrier = InspiredBy.Carrier()
        tagsText = ""
        // 最初のタグも忘れる（残すと、空に戻した画面が「書きかけ」になり、閉じられなかった）
        initialTagsText = ""
        // **印も下ろして入れ直す。** 曲だけ付かなかった回は画面が閉じずにここへ来るので、
        // 下ろさないと次の投稿でテーマのタグが空のまま残る
        appliedInitialTag = false
        applyInitialTag()
        // 初期値に戻す（旅の写真から来た画面は非公開のまま。`hasDraft` もこれと比べる）
        published = initialPublished
        leaveTakenDestination()
        restartFields()
        selectedAlbumId = presetAlbum?.id
        sharable = []
        // 撮影スポットの切り替えは写真ごと（写真が入れ替わるので捨てる）。索引は持ったまま
        autoSpotDecisions = [:]
        placeAnswers = [:]
        savedPlaces = [:]
        savedAskedAI = []
        savedBreadth = [:]
    }

    /// 帯のサムネを作って入れる（2026-10-03）。以前は 1920px の本体をそのまま `UIImage(data:)` にして
    /// 画面の処理の上で持っていた（10枚で 1 枚 約 15MB の画素 × 10。帯は 96×120pt）
    private func startStripThumb(for photoId: UUID, prepared: ImagePreparer.Prepared) {
        let make = makeStripThumb
        Task { [weak self] in
            let image = await StripThumb.image(for: prepared, make: make)
            guard let self, let image,
                  let i = self.items.firstIndex(where: { $0.id == photoId }) else { return }
            self.items[i].preview = Image(uiImage: image)
        }
    }
}

/// 裏に回っても続けさせてもらう窓（`beginBackgroundTask`）。
/// **必ず閉じる**——閉じ忘れると、時間切れで OS にアプリごと止められる
///
/// 🔴 **時間切れのあとも、閉じるまでは「開いている」まま。** 本体の転送は背景の URLSession が
/// 続けるので（`BackgroundTransfer`）、転送が終わってアプリが起こされたら、開いている窓を
/// 全部取り直す（`renewAll`）。取り直さないと、続きの save を送る前にまた止められる
@MainActor
final class BackgroundWindow {
    /// 窓をもらう口・返す口。**試験でだけ差し替える**（模型の UIApplication は窓をくれない）
    static var beginTask: (String, @escaping @MainActor @Sendable () -> Void) -> UIBackgroundTaskIdentifier = { name, expired in
        UIApplication.shared.beginBackgroundTask(withName: name, expirationHandler: expired)
    }
    static var endTask: (UIBackgroundTaskIdentifier) -> Void = { UIApplication.shared.endBackgroundTask($0) }

    /// 閉じていない窓（時間切れで札を返したものも含む）
    private static var open: [ObjectIdentifier: Weak] = [:]
    private struct Weak { weak var window: BackgroundWindow? }

    private let name: String
    private var identifier: UIBackgroundTaskIdentifier = .invalid
    private var closed = false

    /// 札を持っているか（試験で見る）
    var isHolding: Bool { identifier != .invalid }

    init(name: String) {
        self.name = name
        Self.open[ObjectIdentifier(self)] = Weak(window: self)
        acquire()
    }

    /// 開いている窓のうち、時間切れで札を返したものを取り直す
    static func renewAll() {
        open = open.filter { $0.value.window != nil }
        for entry in open.values { entry.window?.acquire() }
    }

    private func acquire() {
        guard !closed, identifier == .invalid else { return }
        identifier = Self.beginTask(name) { [weak self] in
            // 時間切れ。ここで札を返さないと OS に止められる。窓は閉じない（`renewAll` で取り直す）。
            // 呼ばれるのは主スレッド（SDK の版によって型に書いていないので明示する）
            MainActor.assumeIsolated { self?.release() }
        }
    }

    private func release() {
        guard identifier != .invalid else { return }
        Self.endTask(identifier)
        identifier = .invalid
    }

    func end() {
        closed = true
        release()
        Self.open[ObjectIdentifier(self)] = nil
    }
}

/// 置いたが保存していない本体の控え（写真ごと）。
///
/// **MainActor に縛らない箱に入れる**のは、画面のモデルが消えるとき（`deinit`）
/// にも読むため。触るのは MainActor の上だけ
final class StagedUploads: @unchecked Sendable {
    private var byPhoto: [UUID: UploadService.Staged] = [:]

    subscript(photoId: UUID) -> UploadService.Staged? {
        get { byPhoto[photoId] }
        set { byPhoto[photoId] = newValue }
    }

    /// 全部を取り出して空にする。返すのは片付ける鍵
    func removeAll() -> [String] {
        let keys = byPhoto.values.flatMap(\.keys)
        byPhoto = [:]
        return keys
    }
}

/// 新規投稿の「追加」（ライブラリの選び直し）の差分。画面の状態を持たない計算だけ
enum PickerReconcile {

    /// 選び直しで**読む写真**と、読んでいる間の「読めなかった」控え。
    ///
    /// **本当に選び足したときだけ読む**（読めなかった分だけなら読まない）。
    /// 読めなかった写真は選択に残り待ち行列には居ないので、差分では毎回
    /// 「新しく選ばれた分」に見える。それだけで読むと、写真を外すたびに読み直して
    /// `errorMessage` を消し、「送れなかった」の知らせを読み込みの失敗で上書きしていた。
    ///
    /// **選び足したときは、読めなかった分も一緒に読み直す**——外すと、一時的な
    /// 失敗（iCloud・圏外）が直らないまま知らせも消え、1枚少ないまま投稿できる。
    ///
    /// **読む分は控えから外して返す。** 失敗は最後まで走った回だけが戻す——途中で
    /// 取り消された回の分は、次の回で新しい写真として読み直される（控えに残すと、
    /// 次の回が「新しい写真なし」で帰り、知らせも無いまま落ちる）。読めた写真も残らない
    ///
    /// `retry`: 「もう一度読み込む」を押した（`UploadViewModel.retryUnreadable`）。選び足していなくても、
    /// 読めなかった分を読み直す
    static func toLoad<Key: Hashable>(added: [Key], picked: [Key], unreadable: Set<Key>, retry: Bool = false)
        -> (load: [Key], unreadable: Set<Key>) {
        let stillPicked = unreadable.intersection(picked)
        let fresh = added.filter { !stillPicked.contains($0) }
        guard retry || !fresh.isEmpty else { return ([], stillPicked) }
        return (added, stillPicked.subtracting(added))
    }

    /// 投稿済みの写真の印を選択から外す。カメラの分（nil）は選択に居ないので関係ない
    static func dropPosted<Key: Hashable>(picked: [Key], posted: [Key?]) -> [Key] {
        let gone = Set(posted.compactMap { $0 })
        return picked.filter { !gone.contains($0) }
    }

    /// 写真を見分ける鍵。**端末の写真の id で比べる**（2026-12-21）——写真の一覧から選んだ写真の印はこちらで作った物で、
    /// 写真選びが返す同じ写真の印と `==` になるとは限らない。id の無い写真は印そのもの
    enum PhotoKey: Hashable {
        case asset(String)
        case item(PhotosPickerItem)
    }

    static func key(_ item: PhotosPickerItem) -> PhotoKey {
        item.itemIdentifier.map(PhotoKey.asset) ?? .item(item)
    }

    /// 投稿の写真の選び直しの差分（`reconcile(existing:picked:)` を id で）。
    /// **id の無い写真は外さない**: 写真選びに印を付けられず、返る選択に入らないので、外したのと見分けられない
    static func reconcile(items existing: [PhotosPickerItem?], picked: [PhotosPickerItem])
        -> (keep: [Bool], added: [PhotosPickerItem]) {
        let diff = reconcile(existing: existing.map { $0.map(key) }, picked: picked.map(key))
        let keep = zip(existing, diff.keep).map { $1 || $0?.itemIdentifier == nil }
        return (keep, diff.added.compactMap { wanted in picked.first { key($0) == wanted } })
    }

    /// 選び直しの差分。**残す印と、新しく読む印**を返す。
    ///
    /// ライブラリは前の選択に印を付けて開く（`photoLibrary: .shared()`）ので、
    /// 返ってくる選択は「前の分＋足した分−外した分」。前の分を読み直さずに
    /// 残せば、1枚ずつ打った題・説明・撮影地が消えない。カメラの分（nil）は常に残す
    static func reconcile<Key: Hashable>(existing: [Key?], picked: [Key]) -> (keep: [Bool], added: [Key]) {
        let chosen = Set(picked)
        let keep = existing.map { key in key.map { chosen.contains($0) } ?? true }
        let known = Set(existing.compactMap { $0 })
        var seen = Set<Key>()
        let added = picked.filter { !known.contains($0) && seen.insert($0).inserted }
        return (keep, added)
    }
}

/// 下書きに残すアルバム（グループの「写真を足す」から決まった行き先は残さない・2026-12-11）
enum UploadAlbumDraft {
    static func kept(_ selected: String?, preset: String?) -> String? {
        guard let selected, selected != preset else { return nil }
        return selected
    }
}
