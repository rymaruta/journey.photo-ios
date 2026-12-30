import SwiftUI

/// 長い一覧で押した観光スポット（`SpotDestination.spot` の値）。同じ所かは `spotId` だけで見る。
///
/// **行に頁を持たせない**。`NavigationLink { OfficialSpotView(…) }` を行ごとに置くと、押す前から見えている行の数だけ
/// 頁を作り、一覧が描き直されるたびに捨てて作り直す。県の一覧から頁を開いた直後に主スレッドが数分返らない固まり（12-24、12-27）の
/// 積みに、この作り捨てが出ていた。行は `Button` にして押した所だけを1つの `@State` に入れ、行き先は `LazyVStack` の外に1つ置く
struct SpotPageTarget: Identifiable, Hashable {
    /// 押した時の行の値（一覧が作り直されて行が消えても、開いた頁はそのまま）
    let spot: OfficialSpot

    var id: String { spot.spotId }
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// 上の行き先の中身（箱に入れて積む・`SpotDestination`）。
/// `photos` と `photosKnown` は一覧の今の値が箱を通して届く（遅れて届いた写真が、開いた頁にも出る）
struct SpotPage: View {
    let spot: OfficialSpot
    let spots: [OfficialSpot]
    let photos: [Photo]
    let photosKnown: Bool

    var body: some View {
        OfficialSpotView(spot: spot, spots: spots, photos: photos, photosKnown: photosKnown)
    }
}

/// 撮影スポットの1行（地図の「スポット」の札と、探すの撮影スポットの一覧で同じ部品）。
///
/// 左の 40pt の丸（写真・真鍮の縁）は地図のピンと同じ見分け方。写真の無いスポットは surface-3 の地に灰のカメラ
/// （真鍮で塗ると、一覧の半分ほどが未読の点・件数の合図と紛れる）。
/// 右は「行きたい」の旗。行の外に重ねるので、この部品は場所だけ空ける（呼ぶ側が `.spotWishFlag(_:)` を付ける）
struct OfficialSpotRow: View {

    let row: OfficialSpotList.Row
    /// 写真の数を言ってよいか（読み込み中・初回の失敗で手元が空なら「0枚」と言わない。
    /// 判定はスポットの画面と同じ `SpotScreen.photosKnown`）
    let photosKnown: Bool

    /// 左の丸の大きさ（40pt）と地（surface-3・**真鍮の塗りにしない**）
    nonisolated static let markSize: CGFloat = 40
    static let markFill = WebTheme.surface3

    var body: some View {
        HStack(spacing: JPSpace.s) {
            // 写真があれば写真の丸、真鍮の縁（地図のピンと同じ見分け方）。40pt なので縮小版（読めなければ元の画像）。
            // 写真の無いスポットは灰の地に灰のカメラ、縁だけ真鍮
            SpotThumbFace(spot: row.spot, symbol: "camera.fill", symbolFont: .system(size: 15, weight: .semibold))
                .frame(width: Self.markSize, height: Self.markSize)
                .background(Self.markFill)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(WebTheme.accent, lineWidth: JPStroke.emphasis))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.spot.name)
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(1)
                let sub = Self.subline(row, loaded: photosKnown)
                if !sub.isEmpty {
                    Text(sub)
                        .font(JPFont.meta)
                        .foregroundStyle(WebTheme.text3)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            SpotWishFlagSpace()
        }
        .padding(.vertical, JPSpace.s)
        .frame(minHeight: JPHeight.tallRow)
        .overlay(alignment: .bottom) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
        .contentShape(Rectangle())
    }

    /// 「約0.8km · 写真 3枚」。距離は**丸めた座標から測るので「約」を付ける**
    /// （`NearbyPhotos.label`）。起点が無ければ距離を出さない。
    /// 写真を読み込む前は枚数を省く（「写真 0枚」と言わない）。
    /// 読み終えて0枚なら、数の代わりに最初の1枚への誘い（`SpotScreen.firstPhotoInvite`・run 609 の 13d）
    nonisolated static func subline(_ row: OfficialSpotList.Row, loaded: Bool) -> String {
        let distance = row.km.map { NearbyPhotos.label(km: $0) }
        guard loaded else { return distance ?? "" }
        let photos = row.photoCount == 0
            ? SpotScreen.firstPhotoInvite
            : L("写真\(row.photoCount)枚", PhotoMapViewModel.photoCountLabel(row.photoCount))
        guard let distance else { return photos }
        return "\(distance)\u{2002}\(photos)"
    }
}

/// 場所の札の行。探すの県・季節・近くの一覧、観光スポットの一覧、スタンプ帳の県の一覧で同じ部品
/// （地図の「スポット」の行 `OfficialSpotRow` は別の見分け方なので寄せない）。
///
/// - 名前は2行まで折る（切らない）。2行目は「市町村　種類」（`SpotListRules.subline`）。近い順のときは、その後ろに距離
/// - 右は「行きたい」の旗。行の外に重ねるので、この部品は場所だけ空ける（呼ぶ側が `.spotWishFlag(_:)` を付ける）
/// - **国の一覧の行**（`abroad`）は、写真を横長にし、2行目を「種類　州や地方」にする（`SpotListRules.countrySubline`）
struct PlaceSpotRow: View {
    let spot: OfficialSpot
    var km: Double?
    var abroad = false

    nonisolated static let photoSize: CGFloat = 56
    nonisolated static let abroadPhotoSize = CGSize(width: 92, height: 70)
    nonisolated static let rowHeight: CGFloat = 72

    var body: some View {
        HStack(spacing: JPSpace.s) {
            SpotThumbTile(spot: spot, side: abroad ? Self.abroadPhotoSize.width : Self.photoSize,
                          height: abroad ? Self.abroadPhotoSize.height : nil)
            VStack(alignment: .leading, spacing: 3) {
                Text(spot.name)
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                let sub = abroad ? SpotListRules.countrySubline(spot) : SpotListRules.subline(spot)
                if !sub.isEmpty || km != nil {
                    HStack(spacing: JPSpace.xs) {
                        if !sub.isEmpty { Text(sub).lineLimit(1) }
                        // 種類が長くても距離は切らない
                        if let km {
                            Text(NearbyPhotos.label(km: km)).monospacedDigit().lineLimit(1).layoutPriority(1)
                        }
                    }
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            SpotWishFlagSpace()
        }
        .padding(.vertical, JPSpace.xs)
        .frame(minHeight: Self.rowHeight)
        .overlay(alignment: .bottom) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
