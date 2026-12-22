import SwiftUI

/// ホームの「旅の下書きができました」の札（案3・2026-12-11・板 15d）。
///
/// 中身は `TripAlbumDraft`（場所ごとに分ける・端末の中だけ）。出す旅は今までの「まだ載せていない旅」
/// （`DevelopTrips.candidate`）と同じ。上の札の並び（横にめくる札）には入れず、その上に1枚で置く
/// ——写真4枚と場所の札があるので、ほかの札と背を揃えると並びが間延びする。
struct HomeTripDraftCard: View {

    let trip: LibraryTrip
    let name: String?
    /// 観光スポットの索引（場所の名前を引く）。読めていなければ空
    let spots: [OfficialSpot]
    /// 写真の一部だけを許可している（どこから見つけたかの一言を替える）
    let limited: Bool
    let onReview: () -> Void
    let onLater: () -> Void
    let onClose: () -> Void
    /// 今日の札の「ストーリーにする」で束を選んだ（板 43f・`TodayStory`）。今日の札では「あとで」の代わりに出す
    var onStory: (TodayStory.Choice) -> Void = { _ in }

    @State private var places: [TripAlbumDraft.Place] = []

    /// 今日撮った写真の札（`TodayDraft`・2026-12-21・板 41b）。見た目と動きは旅の下書きと同じで、字だけ替える
    private var isToday: Bool { TodayDraft.isToday(trip) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Text(eyebrow: TripAlbumDraft.eyebrow(for: trip))
                    .foregroundStyle(WebTheme.accent)
                    // 札は横いっぱい（回る札より広い）。大きな文字では切らずに2行へ
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(TripAlbumDraft.eyebrowSpoken(for: trip))
                Spacer(minLength: 8)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.text3)
                        .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, -12)
                .padding(.trailing, -12)
                .accessibilityLabel(isToday ? TodayDraft.closeLabel : L("この旅は出さない", "Don't show this trip"))
                // 今日の札は「あとで」が無いので、今日はもう出さないことを × で言う（板 43f）
                .accessibilityHint(isToday ? TodayDraft.closeHint : "")
                .accessibilityIdentifier("home.tripDraft.close")
            }
            Text(DeviceTrips.tripTitle(of: trip, name: name))
                .font(JPFont.display(24, relativeTo: .title2))
                .foregroundStyle(WebTheme.foreground)
                .fixedSize(horizontal: false, vertical: true)
            Text(TripAlbumDraft.summary(trip, places: places))
                .font(JPFont.mono(12, relativeTo: .caption))
                .foregroundStyle(WebTheme.text3)
            grid
            let chips = TripAlbumDraft.chips(places)
            if !chips.isEmpty {
                // 小さな札は折り返す（大きな文字・長い名前でも切らない）
                FlowChips(chips: chips)
            }
            HStack(spacing: 8) {
                Button(action: onReview) {
                    Text(L("見て載せる", "Review and post")).jpPillButton(.accent)
                }
                .buttonStyle(.plain)
                // 前の「まだ載せていない旅」の札と同じ識別子（押すと見直しの画面が開く）
                .accessibilityIdentifier("home.develop")
                if TodayStory.offers(trip) {
                    // 今日の札は「あとで」を「ストーリーにする」に替える（ボタンの数は増やさない・板 43f）。
                    // 今日はもう出さないのは × で足りる（今日の札の id は日ごとに替わる）
                    HomeTodayStoryButton(choices: TodayStory.choices(trip, places: places), onPick: onStory)
                } else {
                    Button(action: onLater) {
                        Text(L("あとで", "Later")).jpPillButton(.outline, height: JPHeight.primaryButton)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(L("\(TripAlbumDraft.laterDays)日後にもう一度出します", "Shows again in \(TripAlbumDraft.laterDays) days"))
                    .accessibilityIdentifier("home.tripDraft.later")
                }
            }
            Text(limited || trip.postedCount > 0 ? DevelopTrips.cardDetail(limited: limited, posted: trip.postedCount)
                                                  : TripAlbumDraft.footnote)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.l))
        // 板 15d: 真鍮 35% の縁（端末が用意した下書きの札の印・近くの行きたい場所の札と同じ）
        .overlay(RoundedRectangle(cornerRadius: JPRadius.l)
            .strokeBorder(WebTheme.accent.opacity(0.35), lineWidth: 1))
        .padding(.horizontal, JPSpace.gutter)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(isToday ? "home.todayDraft" : "home.tripDraft")
        .task(id: "\(trip.id)#\(trip.shots.count)#\(spots.count)") {
            places = TripAlbumDraft.places(trip, spots: spots)
        }
    }

    /// 写真4枚（端末が選んだコマの頭から）
    private var grid: some View {
        let frames = Array(DevelopTrips.frames(of: trip).prefix(4))
        return HStack(spacing: 4) {
            ForEach(frames, id: \.self) { id in
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 76)
                    .overlay { LibraryShotImage(id: id, side: 96) }
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
            }
        }
        .accessibilityHidden(true)
    }
}

/// 場所の小さな札。押せない印なので、線のボタンと紛れないよう縁ではなく白 8% の地で出す。入りきらなければ次の行へ
private struct FlowChips: View {
    let chips: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { ForEach(chips, id: \.self, content: chip) }
            VStack(alignment: .leading, spacing: 6) { ForEach(chips, id: \.self, content: chip) }
        }
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(JPFont.caption)
            .foregroundStyle(WebTheme.foreground.opacity(0.8))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.08), in: Capsule())
            .lineLimit(1)
    }
}
