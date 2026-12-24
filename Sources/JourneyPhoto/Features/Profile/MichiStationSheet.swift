import SwiftUI
import UIKit
import MapKit

/// まだ押していない道の駅の札（2026-12-13 ひゃんさん「最高で最強にして」）。
///
/// 県の頁の空の枠、地図の灰の点、全国の頁の「次に寄れる道の駅」の行から開く。それまで空の枠は押しても何も起きず、
/// 行く前に「どこにあって、どう行くか」を知る道が無かった。
///
/// - 明朝の駅の名前、県と所在地、登録した年月、今いる所からの距離（許可済みのときだけ・尋ねない）
/// - 小さな地図（動かさない）と「経路」（今いる所からの時間と道すじ。観光スポットの「経路」と同じ画面・`SpotRouteView`）
/// - 「スタンプを撮る」（札を閉じてから撮る画面を開く）
/// - 本人だけ。位置は保存も送信もしない
struct MichiStationSheet: View {
    let station: MichiStation
    /// スタンプを撮る（札を閉じてから開く）。nil なら出さない
    var take: (() -> Void)?

    @ObservedObject private var store = MichiStampStore.shared
    @StateObject private var location = CurrentLocation()
    @State private var camera: MapCameraPosition
    /// 「経路」から開く画面
    @State private var route: SpotRouteRequest?

    init(station: MichiStation, take: (() -> Void)? = nil) {
        self.station = station
        self.take = take
        _camera = State(initialValue: .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: station.coords.lat, longitude: station.coords.lng),
            span: MKCoordinateSpan(latitudeDelta: 0.06, longitudeDelta: 0.06))))
    }

    private var distance: String? {
        guard case let .located(latitude, longitude) = location.state else { return nil }
        let km = MichiStampMatcher.km(Photo.Coords(lat: latitude, lng: longitude), station.coords)
        return MichiStampText.away(MichiNearby.distanceText(km))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: JPSpace.m) {
                    heading
                    map
                    actions
                }
                .padding(.horizontal, JPSpace.l)
                .padding(.top, JPSpace.xs)
                .padding(.bottom, JPSpace.m)
            }
            .webScreen()
            .navigationTitle(MichiStampText.section)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
            }
        }
        .onAppear { location.locateIfAllowed() }
        // 経路の画面で位置を許したら、戻ったときに距離も出す
        .spotRoute($route) { location.locateIfAllowed() }
        .accessibilityIdentifier("michi.station.\(station.id)")
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            Text(station.name)
                .font(JPFont.screenTitle)
                .foregroundStyle(WebTheme.foreground)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(station.placeLine)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
            HStack(spacing: JPSpace.s) {
                if let record = store.ledger.record(station.id) {
                    // 黒い地の上なので真鍮
                    Text(TakenDay.label(record.day).map { "\(MichiStampText.pressedDay) \($0)" } ?? MichiStampText.pressedLabel)
                        .foregroundStyle(WebTheme.accent)
                } else {
                    Text(MichiStampText.notPressed).foregroundStyle(WebTheme.text3)
                }
                if let distance { Text(distance).foregroundStyle(WebTheme.text3) }
            }
            .font(JPFont.caption)
            .padding(.top, 2)
            if let since = MichiStampText.since(station.since) {
                Text(station.approximate ? "\(since)\u{3000}\(MichiStampText.approximate)" : since)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
            } else if station.approximate {
                Text(MichiStampText.approximate)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 駅の場所（指で動かさない小さな地図。動かして見るのは「経路」で）
    private var map: some View {
        Map(position: $camera) {
            Annotation("", coordinate: CLLocationCoordinate2D(latitude: station.coords.lat, longitude: station.coords.lng)) {
                Circle()
                    .fill(store.ledger.has(station.id) ? WebTheme.accent : StampInk.swiftUIColor(0x0E0E0F))
                    .overlay(Circle().strokeBorder(store.ledger.has(station.id) ? Color.black : StampInk.swiftUIColor(0xB8B8B8),
                                                   lineWidth: 2))
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
            }
        }
        .frame(height: 160)
        .allowsHitTesting(false)
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
        .accessibilityHidden(true)
    }

    private var actions: some View {
        VStack(spacing: JPSpace.xs) {
            Button {
                route = SpotRouteRequest(SpotRoute.Target(name: station.inText, coords: station.coords,
                                                          country: TripTravel.japan))
            } label: {
                Label(MichiStampText.directions, systemImage: "arrow.triangle.turn.up.right.diamond")
                    // 写真の無い画面の主ボタン＝真鍮の塗りに墨（CLAUDE.md の owner の好み）
                    .jpPillButton(.main(onPhoto: false))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(MichiStampText.directionsAccessibility(station))
            .accessibilityHint(SpotRoute.entryHint)
            .accessibilityIdentifier("michi.station.directions")
            if let take, !store.ledger.has(station.id) {
                Button(action: take) {
                    Label(MichiStampText.takeStamp, systemImage: "camera")
                        .jpOutlineButton(.regular, fullWidth: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("michi.station.take")
            }
        }
    }
}
