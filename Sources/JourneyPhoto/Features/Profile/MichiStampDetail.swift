import SwiftUI
import PhotosUI
import UIKit

/// スタンプを開いた画面（札 #829・案の頁「スタンプを開いた画面」）。
///
/// 撮った写真を大きく出し、駅の名前、場所、押した日、その日の旅の写真（自分の写真だけ）。
/// 直す道は「写真を替える」「駅を直す」「スタンプ帳から外す」。**共有と保存（書き出し）の道は置かない**（本人だけの物）
struct MichiStampDetailView: View {
    let stationId: String

    @ObservedObject private var store = MichiStampStore.shared
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var toasts: ToastCenter
    @Environment(\.dismiss) private var dismiss

    /// 駅を直したら替わる（初めは `stationId`）
    @State private var currentId: String?
    @State private var image: UIImage?
    @State private var dayPhotos: [Photo]?
    @State private var dayFailed = false
    @State private var fixing = false
    @State private var confirmingRemove = false
    @State private var choosingPhoto = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var replacing = false

    private let stations = MichiStations.bundled
    private var id: String { currentId ?? stationId }

    var body: some View {
        Group {
            if let record = store.ledger.record(id), let station = stations.station(record.stationId) {
                content(record, station)
            } else {
                Color.clear
            }
        }
        .webScreen()
        .navigationTitle(MichiStampText.section)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("michi.detail")
    }

    private func content(_ record: MichiStampRecord, _ station: MichiStation) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                bigImage(record, station)
                Text(station.name)
                    .font(JPFont.screenTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                JPCard {
                    infoRow(MichiStampText.placeLabel, station.placeLine)
                    if let day = TakenDay.label(record.day) {
                        JPCardDivider()
                        infoRow(MichiStampText.pressedDay, day)
                    }
                }
                dayPhotosBlock(record)
                JPCard {
                    Button { choosingPhoto = true } label: {
                        JPRowLabel(title: MichiStampText.replacePhoto, systemImage: "camera", chevron: false)
                    }
                    .buttonStyle(JPRowButtonStyle())
                    .disabled(replacing)
                    .accessibilityIdentifier("michi.detail.replace")
                    JPCardDivider()
                    Button { fixing = true } label: {
                        JPRowLabel(title: MichiStampText.fixStation, systemImage: "pencil", chevron: false)
                    }
                    .buttonStyle(JPRowButtonStyle())
                    .accessibilityIdentifier("michi.detail.fix")
                    JPCardDivider()
                    Button { confirmingRemove = true } label: {
                        JPRowLabel(title: MichiStampText.removeStamp, systemImage: "minus.circle", chevron: false,
                                   iconColor: WebTheme.danger)
                    }
                    .buttonStyle(JPRowButtonStyle())
                    .accessibilityIdentifier("michi.detail.remove")
                }
                Text(MichiStampText.disclaimer)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, ProfileV2.gutter)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.screenEnd)
        }
        .task(id: record.photoFile ?? record.stampFile) {
            image = await MichiImageLoader.load(store.photoURL(record) ?? store.stampURL(record), side: 400)
        }
        .task(id: record.day) { await loadDayPhotos(record.day) }
        .sheet(isPresented: $fixing) {
            MichiStationPickSheet(
                candidates: MichiStampMatcher.candidates(near: [station.coords], day: record.day, stations: stations,
                                                         excluding: [station.id]),
                disabled: Set(store.ledger.records.map(\.stationId))) { target in move(to: target) }
                .jpSheetDetents([.medium, .large])
        }
        .confirmationDialog(MichiStampText.removeConfirm, isPresented: $confirmingRemove, titleVisibility: .visible) {
            Button(MichiStampText.removeAction, role: .destructive) { remove() }
            Button(MichiStampText.cancel, role: .cancel) {}
        }
        .photosPicker(isPresented: $choosingPhoto, selection: $picked, maxSelectionCount: 1, matching: .images,
                      photoLibrary: .shared())
        .onChange(of: picked) { _, items in
            guard let item = items.first else { return }
            picked = []
            Task { await replace(with: item, station: station) }
        }
    }

    /// 撮った写真（無ければ切り抜き、見本は印）を大きく
    private func bigImage(_ record: MichiStampRecord, _ station: MichiStation) -> some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 360)
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
            } else {
                StampPaper {
                    MichiStampInk(record: record, station: station)
                        .frame(width: 180, height: 180)
                }
            }
        }
        .overlay {
            if replacing {
                ProgressView().tint(WebTheme.foreground)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.4))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("\(station.name)のスタンプの写真", "Photo of the \(station.name) stamp"))
    }

    private func infoRow(_ key: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: JPSpace.s) {
            Text(key)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text3)
            Spacer(minLength: JPSpace.xs)
            Text(value)
                .font(JPFont.body)
                .foregroundStyle(WebTheme.foreground)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, JPSpace.m)
        .frame(minHeight: JPHeight.row)
        .accessibilityElement(children: .combine)
    }

    // MARK: - その日の旅の写真

    @ViewBuilder
    private func dayPhotosBlock(_ record: MichiStampRecord) -> some View {
        if record.day != nil {
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                JPEyebrowLine(MichiStampText.dayPhotos)
                if let photos = dayPhotos {
                    if photos.isEmpty {
                        Text(MichiStampText.noDayPhotos)
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text3)
                    } else {
                        HStack(spacing: WebTheme.gridSpacing) {
                            ForEach(photos.prefix(3)) { photo in
                                NavigationLink {
                                    PhotoDetailView(photo: photo, fromPublicFeed: false, context: photos)
                                } label: {
                                    RemoteImage(url: photo.gridImageURL, alignment: photo.gridAlignment)
                                        .aspectRatio(1, contentMode: .fill)
                                        .frame(maxWidth: .infinity)
                                        .clipped()
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(photo.accessibilityText)
                            }
                        }
                    }
                } else if dayFailed {
                    HStack {
                        Text(MichiStampText.dayPhotosFailed)
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text3)
                        Spacer()
                        Button(L("もう一度", "Try again")) { Task { await loadDayPhotos(record.day) } }
                            .font(JPFont.footnote.weight(.semibold))
                            .foregroundStyle(WebTheme.accent)
                            .frame(minHeight: WebTheme.minTapTarget)
                    }
                } else {
                    // 読み込み中は中身と同じ形の灰（3枚の正方形）
                    HStack(spacing: WebTheme.gridSpacing) {
                        ForEach(0..<3, id: \.self) { _ in
                            Rectangle().fill(WebTheme.surface4).aspectRatio(1, contentMode: .fit)
                        }
                    }
                    .accessibilityHidden(true)
                }
            }
            .padding(.top, JPSpace.xs)
        }
    }

    /// その日に撮った自分の写真（撮影日、無ければ投稿した日で見る・`StampBook.day(of:)`）
    private func loadDayPhotos(_ day: String?) async {
        guard let day else { return }
        dayFailed = false
        if PreviewSession.michiStampSample != nil {
            dayPhotos = []
            return
        }
        do {
            let mine = try await environment.photos.myPhotos()
            dayPhotos = mine.filter { StampBook.day(of: $0) == day }
        } catch {
            guard !Task.isCancelled else { return }
            dayFailed = true
        }
    }

    // MARK: - 直す

    private func move(to target: MichiStation) {
        do {
            if try store.move(id, to: target.id) {
                currentId = target.id
                toasts.show(MichiStampText.moved)
            }
        } catch {
            toasts.show(MichiStampText.saveFailed, kind: .failure)
        }
    }

    private func remove() {
        do {
            try store.remove(id)
            dismiss()
            toasts.show(MichiStampText.removed)
        } catch {
            toasts.show(MichiStampText.saveFailed, kind: .failure)
        }
    }

    /// 写真を替える: 選んだ写真を読み、この駅のスタンプ（無ければ最初に見つけたスタンプ、それも無ければ写真の真ん中）を切り出す
    private func replace(with item: PhotosPickerItem, station: MichiStation) async {
        replacing = true
        defer { replacing = false }
        let data = try? await item.loadTransferable(type: Data.self)
        let target = station.id
        let prepared = await Task.detached(priority: .userInitiated) { () -> ImagePreparer.Prepared? in
            guard let data else { return nil }
            return try? ImagePreparer.prepare(data: data, fileName: "stamp.jpg")
        }.value
        guard let prepared else {
            toasts.show(MichiStampText.readFailed, kind: .failure)
            return
        }
        // 読むのは専用の列で、時間を区切って（`MichiReadRunner`）。時間切れなら写真の真ん中を使う
        let read = await MichiReadRunner.run(limit: MichiReadRunner.captureLimit, qos: .userInitiated) { deadline in
            MichiStampReader.read(prepared.data, near: [prepared.coords].compactMap { $0 }, day: prepared.takenOn,
                                  stations: .bundled, deadline: deadline)
        }
        let result = await MichiReadRunner.run(limit: MichiReadRunner.captureLimit, qos: .userInitiated) { _ -> (stamp: Data?, photo: Data?)? in
            // この駅のスタンプ → 無ければ最初に見つけたスタンプ。切り抜けなかったとき（絵が nil）も写真の真ん中に落とす
            let stamps = read?.stamps ?? []
            let finds = read?.finds ?? []
            let index = finds.firstIndex { $0.station?.id == target } ?? (finds.isEmpty ? nil : 0)
            var stamp: Data?
            if let index, stamps.indices.contains(index) { stamp = stamps[index] }
            if stamp == nil { stamp = MichiStampReader.centerSquare(prepared.data) }
            return (stamp, read?.photo ?? MichiStampReader.downsized(prepared.data))
        }
        guard let result else {
            toasts.show(MichiStampText.readFailed, kind: .failure)
            return
        }
        do {
            try store.replaceImages(id, stamp: result.stamp, photo: result.photo)
            toasts.show(MichiStampText.replaced)
        } catch {
            toasts.show(MichiStampText.saveFailed, kind: .failure)
        }
    }
}
