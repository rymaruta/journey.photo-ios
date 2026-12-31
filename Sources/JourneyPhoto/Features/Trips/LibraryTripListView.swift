import SwiftUI
import Photos

/// 写真ライブラリから見つかった旅の一覧。
///
/// 2026-12-29 owner: 一覧の写真に字も陰も重ねない（`LibraryTripCard`）。先頭の旅は大きな写真を切らずに見せて字は下、
/// 2つ目からは小さい写真の右に字。**投稿済みの日がある旅は下に分け**、題の上に「投稿済み n日」の小さい札。
/// 薄くも消しもしない（1日だけ上げた旅の残りを出したい人もいる）
struct LibraryTripListView: View {

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @ObservedObject var model: LibraryTripModel
    /// 開いたらすぐ選ぶ画面へ進む旅（端末の写真の一冊から・2026-10-16）
    var opening: LibraryTrip? = nil
    /// 選んだ写真を整えたものを渡す（投稿画面へ）
    let onDone: ([ImagePreparer.Prepared], LibraryTrip) -> Void
    /// 旅が見つからなかったときの「1枚ずつ投稿する」（この流れを閉じて、ふつうの投稿の画面へ・2026-11-12）
    var onPostSingly: (() -> Void)? = nil
    /// `opening` に当たる旅（見つかったら一度だけ押し込む）
    @State private var autoOpen: LibraryTrip?
    @State private var didAutoOpen = false

    private var fresh: [LibraryTrip] {
        model.trips.filter { LibraryTrips.postedDays(trip: $0, posted: model.posted) == 0 }
    }

    private var posted: [LibraryTrip] {
        model.trips.filter { LibraryTrips.postedDays(trip: $0, posted: model.posted) > 0 }
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.status == .limited { limitedBar }
            content
        }
        .webScreen()
        // 題は入口（投稿のシートの行）と同じ言葉（2026-11-12 判断）
        .navigationTitle(L("旅の写真からまとめて", "From a trip in your photos"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // 端末の一冊が引いた地名・時間帯を、探し直す前に写す（同じ場所を地図にもう一度聞かない）
            if let opening {
                model.adoptDevicePlace(of: opening, names: DeviceTripShelfStore.shared.names,
                                       zones: DeviceTripShelfStore.shared.zones)
            }
            // 投稿済みの日は自分の投稿から。ログインしていない・取れないときは無しで出す
            let signedIn = auth.userId != nil
            let photos = environment.photos
            await model.load {
                guard signedIn else { return [] }
                return (try? await photos.allMyPhotos()) ?? []
            }
            // 端末の一冊から来たら、その旅の選ぶ画面へ（一度だけ・見つからなければ一覧のまま）
            if let opening, !didAutoOpen {
                didAutoOpen = true
                autoOpen = DeviceTrips.matching(opening, in: model.trips)
            }
            // 旅の名前は新しい旅から順に（画面の上から埋まる）
            await model.resolveNames(model.trips.map(\.center))
        }
        .navigationDestination(item: $autoOpen) { trip in
            LibraryTripPickView(trip: trip, title: model.name(for: trip.center) ?? LibraryTrips.periodText(trip),
                                model: model, onDone: onDone)
        }
    }

    /// 一部だけ許可しているときの帯。**iOS の起動ごとの案内は止めている**
    /// （`PHPhotoLibraryPreventAutomaticLimitedAccessAlert`）ので、選び足す口はここ。
    /// 2026-11-12 判断: 写真の札と分けるため、案内の帯（真鍮 8% の地に真鍮の字・黒地の上）にした
    private var limitedBar: some View {
        HStack(spacing: JPSpace.xs) {
            Image(systemName: "info.circle")
                .font(JPFont.footnote)
                .accessibilityHidden(true)
            Text(L("一部の写真だけを許可しています", "You've allowed only some photos"))
                .font(JPFont.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { addMore() } label: {
                // 黒地の上の文字リンクなので真鍮（owner 2026-10-02）
                Text(L("写真を追加で選ぶ", "Select more photos"))
                    .font(JPFont.footnote.weight(.semibold))
                    .webTappable()
            }
            .buttonStyle(.plain)
            .disabled(model.isLoading || model.isPickingMore)
            .accessibilityLabel(L("写真を追加で選ぶ", "Select more photos"))
        }
        .foregroundStyle(WebTheme.accent)
        .padding(.horizontal, JPSpace.s)
        .background(WebTheme.accentSoft, in: RoundedRectangle(cornerRadius: JPRadius.m))
        .padding(.horizontal, JPSpace.m)
        .padding(.bottom, JPSpace.xs)
    }

    private func addMore() {
        Task {
            await model.addMorePhotos()
            await model.resolveNames(model.trips.map(\.center))
        }
    }

    @ViewBuilder
    private var content: some View {
        Group {
            if model.isLoading || !model.loaded {
                searching
            } else if model.trips.isEmpty {
                notFound
            } else {
                list
            }
        }
    }

    /// 探している間（骨格の札・surface-4。回る印を出さない・2026-11-12）
    private var searching: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("写真から旅を探しています（端末の中だけで読みます）",
                   "Looking for trips in your photos (read on this device only)"))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, JPSpace.xxs)
            // 読めたあとと同じ並び（大きな写真と下の字、小さい写真と右の字が2つ）
            VStack(alignment: .leading, spacing: JPSpace.s) {
                RoundedRectangle(cornerRadius: LibraryTripCard.radius)
                    .fill(WebTheme.surface4)
                    .aspectRatio(CGFloat(TripBookReading.ratio(nil)), contentMode: .fit)
                    .padding(.horizontal, -LibraryTripCard.leadBleed)
                bone(112, 16)
                bone(200, 12)
            }
            .padding(.bottom, JPSpace.xxs)
            .accessibilityHidden(true)
            ForEach(0..<2, id: \.self) { _ in
                HStack(spacing: 14) {
                    Rectangle().fill(WebTheme.surface4)
                        .frame(width: LibraryTripCard.side, height: LibraryTripCard.side)
                    VStack(alignment: .leading, spacing: JPSpace.s) {
                        bone(112, 16)
                        bone(184, 12)
                    }
                    Spacer(minLength: 0)
                }
                .libraryTripFace()
                .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, JPSpace.m)
        .padding(.top, JPSpace.xxs)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func bone(_ width: CGFloat, _ height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.surface4).frame(width: width, height: height)
    }

    /// 見つからなかった（2026-11-12 判断）。何を探したかを言い、次の一手を2つ（一部だけ許可なら選び足す・
    /// 1枚ずつ投稿する）。全部を許可している人には「写真を追加で選ぶ」は出さない（選び足す画面が無い）
    private var notFound: some View {
        VStack(spacing: JPSpace.s) {
            Text(L("旅が見つかりませんでした", "No trips found"))
                .font(JPFont.stateTitle)
                .foregroundStyle(WebTheme.text)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(L("家から50km以上離れた所で、同じころに撮った写真のまとまりを探しています。",
                   "We look for groups of photos taken around the same time, 50 km or more from home."))
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if model.status == .limited {
                Button { addMore() } label: {
                    Text(L("写真を追加で選ぶ", "Select more photos")).jpPillButton(.main(onPhoto: false))
                }
                .buttonStyle(.plain)
                .frame(maxWidth: 260)
                .disabled(model.isLoading || model.isPickingMore)
                .padding(.top, JPSpace.xs)
            }
            if let onPostSingly {
                Button(action: onPostSingly) {
                    Text(L("1枚ずつ投稿する", "Post photos one by one"))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .padding(.horizontal, JPSpace.s)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("libraryTrips.postSingly")
            }
        }
        .padding(.horizontal, JPSpace.section)
        .padding(.top, JPSpace.emptyTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: JPSpace.xs) {
                ForEach(Array(fresh.enumerated()), id: \.element.id) { index, trip in
                    row(trip, lead: index == 0)
                }
                if !posted.isEmpty {
                    JPEyebrowLine(L("投稿済みの日がある旅", "Trips with days already posted"))
                        .padding(.top, JPSpace.m)
                        .padding(.bottom, JPSpace.xxs)
                    ForEach(posted) { trip in row(trip, lead: false) }
                }
            }
            .padding(.horizontal, JPSpace.m)
            .padding(.bottom, JPSpace.m)
        }
    }

    private func row(_ trip: LibraryTrip, lead: Bool) -> some View {
        let name = model.name(for: trip.center)
        let period = LibraryTrips.periodText(trip)
        let postedDays = LibraryTrips.postedDays(trip: trip, posted: model.posted)
        return NavigationLink {
            LibraryTripPickView(trip: trip, title: name ?? period, model: model, onDone: onDone)
        } label: {
            LibraryTripCard(trip: trip, title: DeviceTrips.tripTitle(of: trip, name: name),
                            period: name == nil ? nil : period, postedDays: postedDays,
                            leadRatio: lead ? TripBookReading.ratio(trip.cover.flatMap { model.coverSizes[$0.id] }) : nil)
        }
        .buttonStyle(.plain)
    }
}

/// 見つかった旅の1つ（2026-12-29 owner「写真の良さが文字で隠れてる」・前は写真の上に黒い溶けと白い字）。
///
/// 写真には何も重ねない。先頭の旅は、写真を縦横比のまま全体で見せて、下に題、期間、日数と枚数
/// （高さは幅の 4/3 まで。それより縦に長い写真は幅を縮めて、題を画面の中に残す）。
/// 2つ目からは高さ 88 の札で、左に小さい写真、右に同じ字。投稿済みの日がある旅は題の上に「投稿済み n日」の札
struct LibraryTripCard: View {

    let trip: LibraryTrip
    let title: String
    /// 題が地名のときの期間（地名が引けず期間が題のときは nil）
    let period: String?
    let postedDays: Int
    /// 一覧の先頭だけ、大きく出す写真の縦横比（幅 ÷ 高さ）。nil なら小さい札
    let leadRatio: Double?

    nonisolated static let radius: CGFloat = JPRadius.m
    /// 小さい札の写真の一辺（札の高さ）
    nonisolated static let side: CGFloat = 88
    /// 先頭の写真を、一覧の端（16）から左右へ広げる分（端は 8 になる）
    nonisolated static let leadBleed: CGFloat = JPSpace.xs

    /// 先頭の写真の場所の縦横比。3:4 より縦に長くしない
    nonisolated static func leadFrameRatio(_ ratio: Double) -> Double { max(ratio, 0.75) }

    var body: some View {
        Group {
            if let leadRatio {
                VStack(alignment: .leading, spacing: JPSpace.xs) {
                    Color.clear
                        .aspectRatio(CGFloat(Self.leadFrameRatio(leadRatio)), contentMode: .fit)
                        .overlay(alignment: .leading) {
                            cover(side: 400)
                                .aspectRatio(CGFloat(leadRatio), contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: Self.radius))
                        }
                        .padding(.horizontal, -Self.leadBleed)
                    HStack(spacing: JPSpace.xs) {
                        words
                        chevron
                    }
                }
                .padding(.bottom, JPSpace.xs)
                .contentShape(Rectangle())
            } else {
                HStack(spacing: 0) {
                    cover(side: Self.side)
                        .frame(width: Self.side)
                        .frame(minHeight: Self.side, maxHeight: .infinity)
                    words
                        .padding(.leading, 14)
                        .padding(.vertical, JPSpace.xs)
                    chevron
                        .padding(.trailing, JPSpace.s)
                }
                .fixedSize(horizontal: false, vertical: true)
                .libraryTripFace()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func cover(side: CGFloat) -> some View {
        Group {
            if let cover = trip.cover {
                LibraryThumbView(id: cover.id, side: side)
            } else {
                WebTheme.surface4
            }
        }
        .accessibilityHidden(true)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            if postedDays > 0 {
                Text(L("投稿済み\(postedDays)日", "Posted on \(postedDays) day(s)"))
                    .font(JPFont.caption.weight(.semibold))
                    .foregroundStyle(WebTheme.text2)
                    .padding(.horizontal, JPSpace.xs)
                    .frame(minHeight: 24)
                    .background(WebTheme.surface, in: RoundedRectangle(cornerRadius: JPRadius.xs))
            }
            Text(title)
                .font(JPFont.rowTitle)
                .foregroundStyle(WebTheme.foreground)
                .lineLimit(1)
            // 横に入らない大きさ（文字の大きさの設定）では、期間の下に日数と枚数を回す
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) { facts }
                VStack(alignment: .leading, spacing: 2) { facts }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var facts: some View {
        if let period {
            Text(period)
                .font(JPFont.mono(12))
                .foregroundStyle(WebTheme.text2)
        }
        Text(LibraryTrips.countText(trip))
            .font(JPFont.caption)
            .foregroundStyle(WebTheme.text3)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.white.opacity(0.3))
            .accessibilityHidden(true)
    }
}

extension View {
    /// 小さい旅の札の面（surface-1、白 8% の縁、角 16）
    fileprivate func libraryTripFace() -> some View {
        self
            .background(WebTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
            .overlay(RoundedRectangle(cornerRadius: JPRadius.l).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
            .contentShape(RoundedRectangle(cornerRadius: JPRadius.l))
    }
}
