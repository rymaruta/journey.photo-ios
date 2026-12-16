import SwiftUI
import UIKit
import MapKit

/// 行った道の駅の地図（札 #829・案の頁「行った道の駅の地図」）。全国の頁の右上の「地図」から開く。
///
/// - 真鍮の点が行った駅。県を選ぶと、まだの駅も灰の輪で出す。点を押すと名前と押した日の札が出る
/// - 地図は Apple の地図（`Map`）。行きたい場所の地図（`SavedSpotsMapView`）と同じく、点が全部入る枠に寄せる
///   （`SavedSpotsMap.frame`）。Apple の地図のロゴと「リーガル」は地図の下の端にそのまま出す（上に何も重ねない）
/// - 地図の下に、行った駅の行（押すとスタンプを開いた画面）。押した日ごとにまとめる（2026-12-13）
/// - 灰の点（まだの駅）を押すと、場所と経路の札（`MichiStationSheet`・2026-12-13）
/// - 本人だけ（端末の台帳だけを読む）
struct MichiStampMapView: View {
    @ObservedObject private var store = MichiStampStore.shared
    /// nil なら全国
    @State private var scope: String?
    @State private var scoped = false
    @State private var selected: String?
    @State private var camera: MapCameraPosition = .automatic
    @State private var framedKey: String?
    @State private var peeked: MichiStation?
    @State private var takingPhoto = false
    @State private var library = false

    private let stations = MichiStations.bundled

    private var visitedPrefectures: [String] { store.ledger.prefectures(stations: stations) }

    /// 行った駅（範囲の中・新しく押した順）
    private var visited: [(station: MichiStation, record: MichiStampRecord)] {
        store.ledger.records
            .sorted { $0.pressedAt > $1.pressedAt }
            .compactMap { record in stations.station(record.stationId).map { ($0, record) } }
            .filter { scope == nil || $0.station.prefecture == scope }
    }

    /// まだの駅（県を選んだときだけ）
    private var notYet: [MichiStation] {
        guard let scope else { return [] }
        return stations.stations(in: scope).filter { !store.ledger.has($0.id) }
    }

    var body: some View {
        let visited = visited
        let notYet = notYet
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                scopeChips
                if store.readFailed {
                    ErrorBanner(title: MichiStampText.readFailedTitle, message: MichiStampText.readFailedNote) { store.reload() }
                        .accessibilityIdentifier("michi.map.readFailed")
                } else if visited.isEmpty && notYet.isEmpty {
                    Text(MichiStampText.mapEmpty)
                        .font(JPFont.body)
                        .foregroundStyle(WebTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("michi.map.empty")
                }
                map(visited: visited, notYet: notYet)
                HStack(spacing: JPSpace.m) {
                    legendDot(MichiStampText.visitedCount(visited.count), filled: true)
                    if scope != nil { legendDot(MichiStampText.notYetCount(notYet.count), filled: false) }
                }
                if !visited.isEmpty { dayList(visited) }
            }
            .padding(.horizontal, ProfileV2.gutter)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.screenEnd)
        }
        .webScreen()
        .navigationTitle(MichiStampText.mapTitle)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !scoped else { return }
            scoped = true
            scope = store.ledger.latestPrefecture(stations: stations)
        }
        .task(id: frameKey(visited: visited, notYet: notYet)) { frame(visited: visited, notYet: notYet) }
        .sheet(item: $peeked) { station in
            MichiStationSheet(station: station, take: {
                peeked = nil
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    takingPhoto = true
                }
            })
            .jpSheetDetents([.medium, .large])
        }
        .michiStampCapture(camera: $takingPhoto, library: $library)
        .accessibilityIdentifier("michi.map.screen")
    }

    /// 全国と、行った県のチップ（選んだら白の塗りとチェック・`PillChip`）
    private var scopeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: JPSpace.xs) {
                PillChip(title: MichiStampText.national, selected: scope == nil) { choose(nil) }
                ForEach(visitedPrefectures, id: \.self) { prefecture in
                    PillChip(title: prefecture, selected: scope == prefecture) { choose(prefecture) }
                }
            }
        }
        .accessibilityIdentifier("michi.map.scope")
    }

    private func choose(_ prefecture: String?) {
        scope = prefecture
        selected = nil
    }

    private func map(visited: [(station: MichiStation, record: MichiStampRecord)], notYet: [MichiStation]) -> some View {
        Map(position: $camera) {
            ForEach(notYet) { station in
                Annotation("", coordinate: coordinate(station)) {
                    // 押すと場所と経路の札（当たりは 44pt）
                    Button { peeked = station } label: {
                        Circle()
                            .fill(StampInk.swiftUIColor(0x0E0E0F))
                            .overlay(Circle().strokeBorder(StampInk.swiftUIColor(0x6A6A6A), lineWidth: 1.6))
                            .frame(width: 10, height: 10)
                            .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(MichiStampText.emptyFrameAccessibility(station))
                    .accessibilityIdentifier("michi.map.dot.\(station.id)")
                }
            }
            ForEach(visited.map(\.station)) { station in
                Annotation("", coordinate: coordinate(station)) { pin(station) }
            }
        }
        .frame(height: 380)
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
    }

    /// 行った駅の点（真鍮・黒 2pt の縁）。押すと名前と押した日の札（もう一度押すと閉じる）
    private func pin(_ station: MichiStation) -> some View {
        let isSelected = selected == station.id
        return Button { selected = isSelected ? nil : station.id } label: {
            ZStack {
                Circle()
                    .fill(WebTheme.accent)
                    .overlay(Circle().strokeBorder(Color.black, lineWidth: 2))
                    .frame(width: isSelected ? 22 : 18, height: isSelected ? 22 : 18)
            }
            .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                if isSelected, let record = store.ledger.record(station.id) {
                    VStack(spacing: 2) {
                        Text(station.name).font(JPFont.bodyEmphasis).foregroundStyle(WebTheme.foreground)
                        if let day = TakenDay.label(record.day) {
                            Text(day).font(JPFont.caption.monospacedDigit()).foregroundStyle(WebTheme.text2)
                        }
                    }
                    .fixedSize()
                    .padding(.horizontal, JPSpace.s)
                    .padding(.vertical, JPSpace.xs)
                    .background(WebTheme.surface3, in: RoundedRectangle(cornerRadius: JPRadius.field))
                    .overlay(RoundedRectangle(cornerRadius: JPRadius.field).strokeBorder(WebTheme.line, lineWidth: 1))
                    .offset(y: -WebTheme.minTapTarget)
                    .accessibilityIdentifier("michi.map.card")
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.ledger.record(station.id).map { MichiStampText.frameAccessibility(station, day: $0.day) }
                            ?? station.name)
        .accessibilityIdentifier("michi.map.pin.\(station.id)")
    }

    /// 行った駅の行を、押した日ごとにまとめる（「11月3日　4駅」の見出しの下に、その日の駅）
    private func dayList(_ visited: [(station: MichiStation, record: MichiStampRecord)]) -> some View {
        let byId = Dictionary(visited.map { ($0.station.id, $0) }, uniquingKeysWith: { first, _ in first })
        let groups = MichiDayGroup.make(visited.map(\.record))
        return VStack(alignment: .leading, spacing: JPSpace.s) {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: JPSpace.xs) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(group.day.map(MichiNationalPage.dayLabel) ?? MichiStampText.unknownDay)
                            .font(JPFont.footnote.weight(.semibold))
                            .foregroundStyle(WebTheme.text2)
                        Spacer(minLength: JPSpace.xs)
                        Text(MichiStampText.stations(group.stationIds.count))
                            .font(JPFont.mono(13, relativeTo: .footnote))
                            .foregroundStyle(WebTheme.text3)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, JPSpace.xxs)
                    JPCard {
                        ForEach(Array(group.stationIds.compactMap { byId[$0] }.enumerated()), id: \.element.station.id) { index, item in
                            if index > 0 { JPCardDivider() }
                            NavigationLink { MichiStampDetailView(stationId: item.station.id) } label: { row(item) }
                                .buttonStyle(JPRowButtonStyle())
                                .accessibilityIdentifier("michi.map.row.\(item.station.id)")
                        }
                    }
                }
                .accessibilityIdentifier("michi.map.day.\(group.id)")
            }
        }
    }

    private func row(_ item: (station: MichiStation, record: MichiStampRecord)) -> some View {
        HStack(spacing: JPSpace.s) {
            ZStack {
                StampInk.swiftUIColor(StampInk.paper)
                MichiStampInk(record: item.record, station: item.station).padding(2)
            }
            .frame(width: 36, height: 36)
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
            .accessibilityHidden(true)
            // 日付は日ごとの見出しが持つので、行は名前と所在地
            VStack(alignment: .leading, spacing: 2) {
                Text(item.station.name)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.foreground)
                Text(item.station.placeLine)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.text3)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, JPSpace.m)
        .frame(minHeight: JPHeight.row)
        .accessibilityElement(children: .combine)
    }

    private func legendDot(_ text: String, filled: Bool) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(filled ? WebTheme.accent : Color.clear)
                .overlay(Circle().strokeBorder(filled ? Color.clear : StampInk.swiftUIColor(0x6A6A6A), lineWidth: 1.5))
                .frame(width: 12, height: 12)
            Text(text).font(JPFont.caption).foregroundStyle(WebTheme.text2)
        }
        .accessibilityElement(children: .combine)
    }

    private func coordinate(_ station: MichiStation) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: station.coords.lat, longitude: station.coords.lng)
    }

    private func frameKey(visited: [(station: MichiStation, record: MichiStampRecord)], notYet: [MichiStation]) -> String {
        "\(scope ?? "-")|\(visited.count)|\(notYet.count)"
    }

    /// 点が全部入る枠に寄せる（範囲か点の数が変わったときだけ）
    private func frame(visited: [(station: MichiStation, record: MichiStampRecord)], notYet: [MichiStation]) {
        let key = frameKey(visited: visited, notYet: notYet)
        guard framedKey != key else { return }
        framedKey = key
        let coords = visited.map(\.station.coords) + notYet.map(\.coords)
        guard let frame = SavedSpotsMap.frame(for: coords) else { return }
        camera = .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: frame.latitude, longitude: frame.longitude),
            span: MKCoordinateSpan(latitudeDelta: frame.latitudeSpan, longitudeDelta: frame.longitudeSpan)))
    }
}
