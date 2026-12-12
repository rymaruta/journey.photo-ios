import SwiftUI

/// 旅の下書きの見直し（案3・2026-12-11・板 15e）。場所ごとに写真を並べ、押して載せる、外すを切り替える。
///
/// 「N枚を載せる」で閉じ、選んだ写真を今の投稿の画面に並べて開く（題と公開範囲はそこで決める・
/// `DevelopPhotos.openUploadScreen`）。この画面からは何も送らない。
struct TripDraftReviewView: View {

    let trip: LibraryTrip
    let name: String?
    /// 観光スポットの索引。空で渡したら（「1年前」の輪から開いたとき）ここで読む
    var spots: [OfficialSpot] = []
    /// 「載せる」を押した（載せる順の写真の id）。画面を閉じてから呼ぶ側が投稿の画面を開く
    let onPost: ([String]) -> Void

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var environment: AppEnvironment
    @State private var places: [TripAlbumDraft.Place] = []
    @State private var selected: Set<String> = []
    @State private var refused = false

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 4)

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(places) { place in section(place) }
                }
                .padding(.vertical, 12)
            }
            bottomBar
        }
        .background { Color.black.ignoresSafeArea() }
        .task(id: trip.id) {
            if selected.isEmpty { selected = TripAlbumDraft.initialSelection(trip) }
            // 索引は読み終えてから一度に並べる（並べたあとで場所の束が組み替わらないように）。
            // 読めなければ、場所の名前なしで並べる
            var index = spots
            if index.isEmpty { index = (try? await environment.spots.fetchIndex()) ?? [] }
            places = TripAlbumDraft.places(trip, spots: index)
        }
        .sensoryFeedback(.warning, trigger: refused) { _, now in now }
    }

    // MARK: - 上の帯

    private var topBar: some View {
        HStack(spacing: 8) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.black.opacity(0.55), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("戻る", "Back"))
            .accessibilityIdentifier("tripDraft.close")
            VStack(alignment: .leading, spacing: 1) {
                Text(DeviceTrips.tripTitle(of: trip, name: name))
                    .font(JPFont.display(18, relativeTo: .headline))
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(2)
                Text(TripAlbumDraft.reviewSubtitle(trip))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    // MARK: - 場所ごと

    private func section(_ place: TripAlbumDraft.Place) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(place.name)
                    .font(JPFont.display(18, relativeTo: .headline))
                    .foregroundStyle(WebTheme.foreground)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text(L("\(place.shotIds.count)枚", "\(place.shotIds.count)"))
                    .font(JPFont.mono(12, relativeTo: .caption))
                    .foregroundStyle(WebTheme.text3)
            }
            .padding(.horizontal, 16)
            LazyVGrid(columns: Self.columns, spacing: 2) {
                ForEach(Array(place.shotIds.enumerated()), id: \.element) { index, id in
                    tile(id, index: index, of: place)
                }
            }
        }
    }

    private func tile(_ id: String, index: Int, of place: TripAlbumDraft.Place) -> some View {
        let isOn = selected.contains(id)
        return Button {
            let result = TripAlbumDraft.toggle(id, in: selected)
            selected = result.selected
            refused = result.refused
        } label: {
            Color.clear
                .frame(height: 84)
                .frame(maxWidth: .infinity)
                .overlay { LibraryShotImage(id: id, side: 96) }
                .clipped()
                .opacity(isOn ? 1 : 0.35)
                .overlay(alignment: .topTrailing) { mark(isOn).padding(4) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("\(place.name)の写真 \(index + 1)枚目", "\(place.name), photo \(index + 1)"))
        .accessibilityValue(isOn ? L("載せる", "Will post") : L("載せない", "Won't post"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("tripDraft.photo")
    }

    /// 右上の印: 選んでいれば白の丸に墨のチェック、外していれば白の輪。
    /// 2026-12-12 判断: 写真の上なので真鍮を置かない（板: 写真の上は白だけ）。`InspiredPickerView` の選んだ印と同じ形
    @ViewBuilder
    private func mark(_ isOn: Bool) -> some View {
        if isOn {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(WebTheme.accentText)
                .frame(width: 20, height: 20)
                .background(Color.white, in: Circle())
        } else {
            Circle()
                .strokeBorder(Color.white.opacity(0.8), lineWidth: 1.5)
                .background(Circle().fill(Color.black.opacity(0.3)))
                .frame(width: 20, height: 20)
        }
    }

    // MARK: - 下の帯

    private var bottomBar: some View {
        VStack(spacing: 8) {
            Text(TripAlbumDraft.footer(selected: selected.count, refused: refused))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tripDraft.footer")
            Button {
                let order = TripAlbumDraft.uploadOrder(trip, selected: selected)
                dismiss()
                onPost(order)
            } label: {
                Text(TripAlbumDraft.postTitle(selected.count)).jpPillButton(.accent)
            }
            .buttonStyle(.plain)
            .disabled(selected.isEmpty)
            .opacity(selected.isEmpty ? 0.5 : 1)
            .accessibilityIdentifier("tripDraft.post")
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Color.black.opacity(0.92))
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
    }
}
