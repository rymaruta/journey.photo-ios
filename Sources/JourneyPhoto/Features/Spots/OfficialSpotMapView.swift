import SwiftUI
import MapKit

/// 撮影スポットの頁の「地図で見る」（2026-10-11）。**アプリの中の地図**でそのスポットを開く。
///
/// 以前は頁の「地図で見る」だけ Apple のマップ（アプリの外）へ飛んでいた。マイページ
/// （`SavedSpotsMapView`）・探す（地図のタブ）の「地図で見る」はアプリの中の地図なので、
/// 同じ語で行き先が割れていた。外の地図へ出るのは、下の「経路」で開く画面（`SpotRouteView`）からだけ。
///
///  - ピンは地図のタブ・行きたい場所の地図と同じ印（`SpotMapMarker`・真鍮）。押す動きは無い
///    （このスポットの頁から来ているので、開く先が無い）
///  - 地図は動かせる（頁の頭の地図は押せない・`OfficialSpotView.heroMap`）。自分の位置の点は
///    位置の許可があるときだけ描かれる（ここでは尋ねない）
///  - 下の帯（黒地）に名前・地域と「経路」。写真の無い画面の主ボタンなので真鍮の塗りに墨（CLAUDE.md）
struct OfficialSpotMapView: View {

    let spot: OfficialSpot

    @State private var camera: MapCameraPosition = .automatic
    /// 「経路」から開く画面
    @State private var route: SpotRouteRequest?

    var body: some View {
        Group {
            if let coords = spot.coords {
                Map(position: $camera) {
                    UserAnnotation()
                    // 題は MapKit がピンの下に字で描く（地図のタブの撮影スポットと同じ）
                    Annotation(spot.name, coordinate: Self.coordinate(coords)) {
                        // 開いているスポットなので「選んだとき」の形（v2 の板 OfficialSpotMap: 1.27 倍・光の輪）
                        SpotMapMarker(photoURL: spot.photo?.smallURL, fallbackURL: spot.photo?.smallFallbackURL)
                            .selected(true)
                            // 読み上げはピンに名前ごと（`TripDayMapView` と同じ）
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(spot.name)
                    }
                }
                .onAppear {
                    camera = .region(MKCoordinateRegion(
                        center: Self.coordinate(coords),
                        // **約1km に丸めた座標**なので、頁の頭の地図（0.05）と同じ寄せ方
                        span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)))
                }
                .safeAreaInset(edge: .bottom) {
                    bottomBar
                }
            } else {
                // 座標の無いスポットには頁が「地図で見る」を出さない（`SpotScreen.officialActions`）。
                // 万一来ても空の地図にしない
                Text(L("地図の場所が分かりません", "No map location"))
                    .font(.subheadline)
                    .foregroundStyle(WebTheme.muted2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .webScreen()
        .navigationTitle(spot.name)
        .navigationBarTitleDisplayMode(.inline)
        .spotRoute($route)
        // 入れ物として名前を付ける。`Group` に直に付けると中の「経路」の名前まで上書きされ、
        // 試験が「経路」を見つけられなかった（run 407）
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("spot.official.mapScreen")
    }

    private static func coordinate(_ coords: Photo.Coords) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: coords.lat, longitude: coords.lng)
    }

    /// 下の帯: 名前・地域と「経路」（今いる場所からの時間と道すじ・`SpotRouteView`）。
    ///
    /// **v2（2026-10-14・板 OfficialSpotMap）**: 黒地の札（上の角 24）に、真鍮の眉ラベル →
    /// 明朝の名前 → 13 の text-2 の地域 → 真鍮の塗りの「経路」。2026-12-23 から「経路」はアプリの中の画面を開くので、
    /// 外へ出る印（↗）と「経路だけ Apple のマップで開きます」の断り書きは消した。
    /// 板にある座標の行は出さない——索引の座標は約1km に丸めてあり、小数4桁で出すと持っていない精度を言う
    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                // 黒地の上なので真鍮（下書きは「下書き・未確認」を灰で・頁の頭と同じ）
                Text(eyebrow: SpotScreen.eyebrow(review: spot.isDraft))
                    .jpEyebrow()
                    .foregroundStyle(spot.isDraft ? WebTheme.muted : WebTheme.accent)
                Text(spot.name)
                    .font(JPFont.cardTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(2)
                if let region = spot.regionLabel {
                    Text(region)
                        .font(.footnote)
                        .foregroundStyle(WebTheme.text2)
                }
            }
            Button { route = SpotRouteRequest(spot: spot) } label: {
                Label(L("経路", "Directions"), systemImage: "arrow.triangle.turn.up.right.diamond")
                    // 写真の無い画面（地図）の主ボタン＝真鍮の塗りに墨（CLAUDE.md の owner の決まり）
                    .jpPillButton(.main(onPhoto: false))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("\(spot.name)への経路", "Directions to \(spot.name)"))
            .accessibilityHint(SpotRoute.entryHint)
            .accessibilityIdentifier("spot.official.mapScreen.directions")
        }
        .padding(.horizontal, JPSpace.m)
        .padding(.top, JPSpace.l)
        .padding(.bottom, JPSpace.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        // 家のバーの下まで黒（板の黒地の札・上の角だけ丸める）
        .background(Color.black, in: UnevenRoundedRectangle(topLeadingRadius: JPRadius.xl,
                                                             topTrailingRadius: JPRadius.xl))
        .background {
            Color.black.padding(.top, JPRadius.xl).ignoresSafeArea(edges: .bottom)
        }
    }
}
