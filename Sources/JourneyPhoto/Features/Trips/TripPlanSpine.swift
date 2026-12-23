import SwiftUI
import UIKit

// 旅の本棚の白い本（これからの旅行プラン）の見た目（2026-12-23 owner 承認・案の頁「旅行プランも、同じ棚に背表紙で並べる」）。
// 並べる決まりと言葉と寸法は `TripPlanShelf`。背の形、浮き方、開く動きは写真の背と同じ部品を使う（`TripShelf.swift`・`TripBookStage.swift`）

// MARK: - 背

/// 白い布の背の面
struct ClothSpineSurface: View {
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            ClothFill()
            SpineShading(size: size)
        }
        .frame(width: size.width, height: size.height)
    }
}

/// 布の地（色と布目）
struct ClothFill: View {
    var body: some View {
        ProMarkColors.color(TripPlanShelf.clothColor)
            .overlay {
                Image(uiImage: ClothGrain.tile)
                    .resizable(resizingMode: .tile)
            }
            .accessibilityHidden(true)
    }
}

/// 布目の小さな絵。アプリで1回だけ作る（描くたびに作らない・`WoodGrain` と同じ考え）
enum ClothGrain {
    static let tile: UIImage = {
        let side = TripPlanShelf.clothTile
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        let point = 0.5
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: Double(side) * point, height: Double(side) * point), format: format)
        return renderer.image { context in
            for y in 0..<side {
                for x in 0..<side {
                    UIColor(red: 0.24, green: 0.19, blue: 0.12, alpha: TripPlanShelf.cloth(x: x, y: y) * TripPlanShelf.clothShade).setFill()
                    context.fill(CGRect(x: Double(x) * point, y: Double(y) * point, width: point, height: point))
                }
            }
        }
    }()
}

/// 背の下の黒い帯（「あと 18 日」「あした 出発」「2 日目」）
struct SpineBand: View {
    let band: TripPlanShelf.Band
    let width: CGFloat

    var body: some View {
        let lines = band.lines
        VStack(spacing: 1) {
            if let top = lines.top { small(top) }
            text(lines.main, size: TripPlanShelf.bandMainSize(lines.main))
            if let bottom = lines.bottom { small(bottom) }
        }
        .frame(width: width, height: CGFloat(TripPlanShelf.bandHeight))
        .background {
            LinearGradient(stops: TripPlanShelf.bandColors.map { .init(color: ProMarkColors.color($0.color), location: $0.location) },
                           startPoint: .leading, endPoint: .trailing)
                .shadow(color: Color.black.opacity(0.35), radius: 1)
        }
        .accessibilityHidden(true)
    }

    private func small(_ value: String) -> some View { text(value, size: TripPlanShelf.bandSmallSize) }

    private func text(_ value: String, size: Double) -> some View {
        Text(verbatim: value)
            .font(JPFont.fixedMincho(size, for: value))
            .foregroundStyle(Color.white)
            .lineLimit(1)
            // 英語の「tomorrow」だけ、帯の幅に縮める
            .minimumScaleFactor(0.6)
            .frame(maxWidth: CGFloat(TripPlanShelf.spineWidth) - 6)
    }
}

/// 点線の背「旅を計画する」。旅行プランを作る画面へ
struct NewTripSpine: View {
    let action: () -> Void

    private static let ink = ProMarkColors.color(0xFFECD4)

    var body: some View {
        Button(action: action) {
            VStack(spacing: JPSpace.s) {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .medium))
                if L("ja", "en") == "ja" {
                    VStack(spacing: 2) {
                        ForEach(Array(TripPlanShelf.newTripTitle.map(String.init).enumerated()), id: \.offset) { _, letter in
                            Text(verbatim: letter)
                        }
                    }
                } else {
                    Text(TripPlanShelf.newTripTitle)
                        .fixedSize()
                        .rotationEffect(.degrees(90))
                        .frame(width: 20, height: 90)
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Self.ink.opacity(0.9))
            .frame(width: CGFloat(TripPlanShelf.spineWidth), height: 205)
            .overlay {
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(Self.ink.opacity(0.42), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
            .padding(.horizontal, CGFloat(TripBookshelf.spineGap / 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(TripPlanShelf.newTripTitle)
        .accessibilityIdentifier("trips.newTrip")
    }
}

// MARK: - 開いた所

/// 開くときに手前に大きくなる白い表紙（写真のまだ無い本・大きさは `BookCoverFace` と同じ）
struct PlanCoverFace: View {
    let book: TripBookshelf.Book

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            ClothFill()
            LinearGradient(colors: [Color.black.opacity(0.3), Color.white.opacity(0.2), Color.black.opacity(0.12)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: 6)
                .frame(maxHeight: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(book.title)
                    .font(JPFont.display(18, relativeTo: .headline))
                    .lineLimit(2)
                Text(book.period)
                    .font(JPFont.caption)
                    .lineLimit(2)
            }
            .foregroundStyle(ProMarkColors.color(TripPlanShelf.clothInk))
            .padding(.leading, 14)
            .padding(.trailing, 10)
            .padding(.bottom, 12)
        }
        .frame(width: BookCoverFace.size.width, height: BookCoverFace.size.height)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 2,
                                          bottomTrailingRadius: 5, topTrailingRadius: 5))
        .dynamicTypeSize(...DynamicTypeSize.large)
        .drawingGroup()
        .shadow(color: Color.black.opacity(0.75), radius: 14, y: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TripBookshelf.spokenLabel(book))
    }
}

/// 白い本を開いた所: 上に「あと18日」、見開き、下に「旅行プランを開く」と「棚に戻る」。
/// 見開きは紙の大きさが決まっているので字を Large で止め、上下の字とボタンは設定に合わせて大きくなる。
/// 出ている間は後ろの縦の送りを止める（棚と一緒に見開きが流れない）
struct PlanStage: View {
    let plan: TripPlanShelf.Plan
    let stage: BookStageState
    let close: () -> Void
    let open: () -> Void

    var body: some View {
        let isOpen = stage.phase == .spread
        let scale = CGFloat(TripPlanShelf.spreadScale(screen: Double(stage.visible.width)))
        let half = CGFloat(TripPlanShelf.pageHeight) / 2
        let gap = CGFloat(TripPlanShelf.stageGap)
        let width = max(0, stage.visible.width - JPSpace.gutter * 2)
        // 見出しに使える高さ（見えている所の上端まで）
        let headingHeight = max(0, stage.center.y - half - gap - stage.visible.minY)
        ZStack(alignment: .topLeading) {
            AncestorScrollLock()
                .frame(width: 1, height: 1)
            VStack(spacing: 6) {
                Text(plan.band.heading)
                    .font(JPFont.display(22, relativeTo: .title2))
                    .foregroundStyle(WebTheme.foreground)
                    .accessibilityAddTraits(.isHeader)
                Text(plan.band.note)
                    .jpSystemFont(14)
                    .foregroundStyle(WebTheme.text2)
            }
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .frame(width: width, height: headingHeight, alignment: .bottom)
            .offset(x: stage.center.x - width / 2, y: stage.visible.minY)

            PlanSpread(plan: plan, thumbs: stage.thumbs)
                .scaleEffect(scale * (isOpen ? 1 : CGFloat(TripBookMotion.spreadFromScale)))
                .contentShape(Rectangle())
                .onTapGesture(perform: open)
                .offset(x: stage.center.x - CGFloat(TripPlanShelf.spreadWidth) / 2, y: stage.center.y - half)

            VStack(spacing: JPSpace.xs) {
                Button(action: open) {
                    Text(L("旅行プランを開く", "Open trip plan"))
                        // 写真の並ぶ棚の上なので白（`JPPillStyle.main`）
                        .jpPillButton(.main(onPhoto: true))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("trips.planBook.open")
                Button(action: close) {
                    Text(L("棚に戻る", "Back to shelf"))
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.text2)
                        .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("trips.planBook.close")
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .frame(width: min(width, 280))
            .offset(x: stage.center.x - min(width, 280) / 2, y: stage.center.y + half + gap)
        }
        .opacity(isOpen ? 1 : 0)
        .allowsHitTesting(isOpen)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .accessibilityHidden(!isOpen)
        .onChange(of: isOpen, initial: true) { _, isOpen in
            if isOpen { UIAccessibility.post(notification: .screenChanged, argument: nil) }
        }
    }
}

/// 白い本の見開き（344×246）。左に題、期間、日ごとの場所。右に写真の場所（写真があれば写真、無ければ空の枠と場所の名前）
struct PlanSpread: View {
    let plan: TripPlanShelf.Plan
    /// 枠の写真（写真のある枠の順）
    let thumbs: [UIImage?]

    private static let paper = ProMarkColors.color(0xF3EEE4)
    private static let ink = ProMarkColors.color(0x23211D)
    private static let note = ProMarkColors.color(0x5B554B)

    var body: some View {
        HStack(spacing: 0) {
            left
                .padding(.leading, 16)
                .padding(.trailing, 14)
                .padding(.top, 18)
                .padding(.bottom, 12)
                .frame(width: CGFloat(TripPlanShelf.pageWidth), height: CGFloat(TripPlanShelf.pageHeight), alignment: .topLeading)
                .background(page(shade: 0xD8D1C2, toward: .trailing))
            right
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 12)
                .frame(width: CGFloat(TripPlanShelf.pageWidth), height: CGFloat(TripPlanShelf.pageHeight), alignment: .topLeading)
                .background(page(shade: 0xD3CCBC, toward: .leading))
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
        // 紙の大きさが決まっているので、大きな文字の設定でも字は Large で止める（`BookSpread` と同じ）。全部は読み上げと旅行プランで
        .dynamicTypeSize(...DynamicTypeSize.large)
        .drawingGroup()
        .shadow(color: Color.black.opacity(0.7), radius: 14, y: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TripPlanShelf.spokenSpread(plan))
    }

    /// 綴じ目の側が少し暗い紙
    private func page(shade: UInt32, toward edge: UnitPoint) -> LinearGradient {
        LinearGradient(stops: [.init(color: Self.paper, location: 0), .init(color: Self.paper, location: 0.82),
                               .init(color: ProMarkColors.color(shade), location: 1)],
                       startPoint: edge == .trailing ? .leading : .trailing, endPoint: edge)
    }

    /// 日の数は、題の行数に合わせて入る分だけ（3日 → 2日 → 1日）
    private var left: some View {
        ViewThatFits(in: .vertical) {
            days(limit: TripPlanShelf.rowLimits[0])
            days(limit: TripPlanShelf.rowLimits[1])
            days(limit: TripPlanShelf.rowLimits[2])
        }
    }

    private func days(limit: Int) -> some View {
        let shown = plan.visibleRows(limit: limit)
        return VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 2) {
                Text(plan.title)
                    .font(JPFont.display(18, relativeTo: .headline))
                    .foregroundStyle(Self.ink)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(plan.period)
                    .font(JPFont.caption)
                    .foregroundStyle(Self.note)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 3)
            ForEach(shown.rows) { row in
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.label)
                        .font(JPFont.caption)
                        .foregroundStyle(Self.note)
                    Text(row.text)
                        .font(JPFont.footnote)
                        .foregroundStyle(row.places == nil ? Self.note : Self.ink)
                        .lineLimit(1)
                }
            }
            if shown.rest > 0 {
                Text(TripPlanShelf.restLine(shown.rest))
                    .font(JPFont.caption)
                    .foregroundStyle(Self.note)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var right: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(plan.frames.enumerated()), id: \.offset) { index, frame in
                VStack(alignment: .leading, spacing: 4) {
                    PlanPhotoFrame(image: frame.photo == nil ? nil : (thumbs.indices.contains(index) ? thumbs[index] : nil))
                        .frame(height: CGFloat(TripPlanShelf.frameHeight))
                    if let caption = frame.caption {
                        Text(caption)
                            .font(JPFont.caption)
                            .foregroundStyle(Self.note)
                            .lineLimit(1)
                    }
                }
            }
        }
    }
}

/// 写真を貼る枠（左上と右下に、写真を留める黒い角）
private struct PlanPhotoFrame: View {
    let image: UIImage?

    private static let blank = ProMarkColors.color(0xE6DFD1)
    private static let corner = ProMarkColors.color(0x3B342A)
    private static let cornerSide: CGFloat = 13

    var body: some View {
        Self.blank
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
                }
            }
            .clipped()
            .overlay { Rectangle().strokeBorder(Self.corner.opacity(0.14), lineWidth: 1) }
            .overlay(alignment: .topLeading) { holder.offset(x: -3, y: -3) }
            .overlay(alignment: .bottomTrailing) { holder.rotationEffect(.degrees(180)).offset(x: 3, y: 3) }
    }

    private var holder: some View {
        Path { path in
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: Self.cornerSide, y: 0))
            path.addLine(to: CGPoint(x: 0, y: Self.cornerSide))
            path.closeSubpath()
        }
        .fill(Self.corner)
        .frame(width: Self.cornerSide, height: Self.cornerSide)
    }
}

/// 置いてある間、いちばん近い祖先の縦の送りを止める（外れたら戻す）。
/// 見開きは棚の座標に重ねるので、SwiftUI の `scrollDisabled`（中の送りにだけ効く）では止められない
private struct AncestorScrollLock: View {
    var body: some View {
        #if os(iOS)
        AncestorScrollLockHost()
        #else
        Color.clear
        #endif
    }
}

#if os(iOS)
private struct AncestorScrollLockHost: UIViewRepresentable {

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        probe.coordinator = context.coordinator
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        context.coordinator.lock(from: probe)
    }

    static func dismantleUIView(_ probe: Probe, coordinator: Coordinator) {
        coordinator.unlock()
    }

    final class Probe: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.lock(from: self)
        }
    }

    @MainActor
    final class Coordinator {
        private weak var locked: UIScrollView?

        func lock(from probe: UIView) {
            guard probe.window != nil else { unlock(); return }
            guard locked == nil else { return }
            var view = probe.superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            guard let scroll = view as? UIScrollView, scroll.isScrollEnabled else { return }
            scroll.isScrollEnabled = false
            locked = scroll
        }

        func unlock() {
            locked?.isScrollEnabled = true
            locked = nil
        }
    }
}
#endif
