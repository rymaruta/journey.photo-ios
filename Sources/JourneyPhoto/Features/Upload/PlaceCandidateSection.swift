import SwiftUI

/// 撮影地の欄の下の、写真から見つけた候補の置き場（2026-12-26 owner 承認）。
///
/// 探している間は薄い札、見つかったら写真つきの札を横に1列。どちらも同じ高さなので、題の欄が動かない。
/// 札が無くなったとき（見つからなかった・押した・打った字に合わない）は、すぐに詰めない。題や説明を打っている間は
/// 高さを残し、打ち終わってから静かに詰める（押そうとした所が跳ねない）
struct PlaceCandidateSection<Rest: View>: View {
    let area: PlaceCandidates.Area
    /// 下書きの間に見つけた候補か
    let fromDraft: Bool
    /// 下の欄を打っているか（打っている間は詰めない）
    let holds: Bool
    let disabled: Bool
    let onPick: (PlaceCandidate) -> Void
    let onChange: () -> Void
    /// 候補が無いときに出す、今の画面
    @ViewBuilder let rest: () -> Rest

    @State private var reserves = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 詰めるまで待つ時間
    static var settleNanoseconds: UInt64 { 600_000_000 }

    private struct Settle: Equatable {
        let tall: Bool
        let holds: Bool
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if reserves || area.isTall {
                PlaceCandidateSkeleton().hidden().accessibilityHidden(true)
            }
            content.viewTypeBoundary()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: area.isTall, initial: true) { _, tall in if tall { reserves = true } }
        .task(id: Settle(tall: area.isTall, holds: holds)) {
            guard reserves, !area.isTall, !holds else { return }
            try? await Task.sleep(nanoseconds: Self.settleNanoseconds)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { reserves = false }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch area {
        case .plain:
            rest()
        case .searching:
            PlaceCandidateSkeleton()
        case .cards(let candidates, let query):
            VStack(alignment: .leading, spacing: PlaceCandidateLayout.lineGap) {
                PlaceStatusLine(text: PlaceCandidateText.found(query: query, fromDraft: fromDraft,
                                                               from: .init(candidates)))
                cards(candidates).viewTypeBoundary()
            }
        case .picked:
            PlaceStatusLine(text: PlaceCandidateText.picked, disabled: disabled, onChange: onChange)
        }
    }

    private func cards(_ candidates: [PlaceCandidate]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: JPSpace.xs) {
                ForEach(candidates) { candidate in
                    Button { onPick(candidate) } label: { PlaceCandidateCard(candidate: candidate) }
                        .buttonStyle(.plain)
                        .disabled(disabled)
                        .accessibilityLabel(PlaceCandidateText.cardLabel(candidate))
                        .accessibilityIdentifier("upload.place.card")
                }
            }
            // 画面の右の端まで流す（続きがあると分かる）
            .padding(.trailing, JPSpace.m)
        }
        .padding(.trailing, -JPSpace.m)
        // しぼったら頭から見せる
        .id(candidates.first?.id)
        .accessibilityIdentifier("upload.place.cards")
    }
}

enum PlaceCandidateLayout {
    /// 札の幅（ふつうの字のとき。大きい字では `maxWidth` まで広がる）
    static let width: CGFloat = 96
    static let maxWidth: CGFloat = 160
    /// 一言と札の間
    static let lineGap: CGFloat = 8

    /// 写真は 4:3
    static func photoHeight(width: CGFloat) -> CGFloat { width * 3 / 4 }
}

/// 欄の下の一言（真鍮 12）と、右の「変える」
struct PlaceStatusLine: View {
    let text: String
    var disabled = false
    /// 無ければ「変える」を出さない
    var onChange: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: JPSpace.s) {
            // 黒地の上の合図なので真鍮（板: 真鍮＝合図と手がかり）
            Text(text)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.accent)
                .fixedSize(horizontal: false, vertical: true)
            if let onChange {
                Button(action: onChange) {
                    Text(UploadPlaceStatus.changeTitle)
                        .font(JPFont.caption.weight(.semibold))
                        .foregroundStyle(WebTheme.text)
                        .underline()
                        .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // 当たりの 44 は保ったまま、一言の行の高さを広げない
                .padding(.vertical, -UploadPlaceChipLayout.changeOverhang)
                .disabled(disabled)
                .accessibilityLabel(L("撮影地を変える", "Change the place"))
                .accessibilityIdentifier("upload.place.change")
            }
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("upload.place.status")
    }
}

/// 端末の中で1つも無かった写真の、欄の下の「AI に写真を見せて探す」。**まだ答えていない人にだけ**出す
/// （許した人は自動で探し、「使わない」と答えた人には二度と出さない。`PhotoPlaceConsent`）。
/// 下書きにしまった人にはこちらから1回だけ聞く（`DraftPlaceOffer`）。それを払って閉じた人にも、この口は残る
struct PlaceAskAILink: View {
    let isShown: Bool
    let disabled: Bool
    let onAllowed: () -> Void
    @ObservedObject private var consent = PhotoPlaceConsent.shared

    var body: some View {
        if isShown, consent.answer == .unanswered, PhotoPlaceAI.shared.send != nil {
            Button {
                Task { if await consent.request() { onAllowed() } }
            } label: {
                Text(PhotoPlaceConsentText.link)
                    .font(JPFont.caption.weight(.semibold))
                    .foregroundStyle(WebTheme.text)
                    .underline()
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(disabled)
            .padding(.horizontal, 4)
            .accessibilityIdentifier("upload.place.askAI")
        }
    }
}

/// 札の形（写真、名前、県か国）。薄い札も同じ形で組んで、高さをそろえる
private struct PlaceCandidateCardFrame<Photo: View, Name: View, Area: View>: View {
    @ViewBuilder let photo: (CGFloat) -> Photo
    let name: Name
    let area: Area
    @ScaledMetric(relativeTo: .caption) private var scaled = PlaceCandidateLayout.width

    var body: some View {
        let width = min(max(scaled, PlaceCandidateLayout.width), PlaceCandidateLayout.maxWidth)
        VStack(alignment: .leading, spacing: 2) {
            photo(width).padding(.bottom, JPSpace.xxs)
            name.font(JPFont.footnote.weight(.semibold)).lineLimit(1)
            area.font(JPFont.caption).lineLimit(1)
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private struct PlaceCandidateCard: View {
    let candidate: PlaceCandidate
    /// 本人の写真を読めなかった（消した写真、許可が無い）
    @State private var isPhotoMissing = false

    var body: some View {
        PlaceCandidateCardFrame(
            photo: { width in photo(width).viewTypeBoundary() },
            name: Text(PlaceCandidateText.cardName(candidate)).foregroundStyle(WebTheme.text),
            // 県の分からない所も、行の高さは残す
            area: Text(candidate.area ?? " ").foregroundStyle(WebTheme.text3))
    }

    @ViewBuilder
    private func photo(_ width: CGFloat) -> some View {
        let height = PlaceCandidateLayout.photoHeight(width: width)
        if let id = candidate.photoId, !isPhotoMissing {
            // その日の所は、そこで撮った本人の写真で見分ける
            LibraryThumbView(id: id, side: width, onMissing: { isPhotoMissing = true })
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
        } else {
            placePhoto(width, height: height).viewTypeBoundary()
        }
    }

    @ViewBuilder
    private func placePhoto(_ width: CGFloat, height: CGFloat) -> some View {
        switch candidate.place {
        case .spot(let spot):
            SpotThumbTile(spot: spot, side: width, height: height)
        case .nearby:
            // 地図の地点は写真を持たない
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 20))
                .foregroundStyle(WebTheme.text3)
                .frame(width: width, height: height)
                .background(WebTheme.surface3, in: RoundedRectangle(cornerRadius: JPRadius.s))
        }
    }
}

/// 探している間の一言と、薄い札3つ
private struct PlaceCandidateSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: PlaceCandidateLayout.lineGap) {
            Text(PlaceCandidateText.searching)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
                .accessibilityIdentifier("upload.place.searching")
            // 大きい字で札が画面より広くなっても、画面を押し広げない
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: JPSpace.xs) {
                    ForEach(0..<3, id: \.self) { _ in
                        PlaceCandidateCardFrame(
                            photo: { width in
                                bone(JPRadius.s).frame(width: width, height: PlaceCandidateLayout.photoHeight(width: width))
                            },
                            name: Text(" ").frame(maxWidth: .infinity).background { bone(JPRadius.xs).padding(.vertical, 2) },
                            area: Text(" ").frame(width: 56).background { bone(JPRadius.xs).padding(.vertical, 2) })
                    }
                }
            }
            .scrollDisabled(true)
            .accessibilityHidden(true)
        }
    }

    private func bone(_ radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius).fill(WebTheme.surface3)
    }
}
