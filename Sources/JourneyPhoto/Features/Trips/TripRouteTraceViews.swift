import SwiftUI
import UIKit

/// 「たどった場所」の線をなぞる絵（2026-12-22・案「旅の線を、指でなぞる」）。`TripBookRouteCard` に重ねる部品。
/// 決まりは `TripRouteTrace`、段取りは `TripTraceModel`、指は `TripDayFlipPanHost`

// MARK: - 写真の窓

/// 線の上の写真の窓。下にいまの写真の場所と時刻（窓も字の段も、なぞる間ずっと同じ高さ）。押すとその写真の詳細
struct TripTraceWindow: View {
    @ObservedObject var model: TripTraceModel
    let isPublic: (Photo) -> Bool

    var body: some View {
        if let trace = model.trace, let frame = model.frame {
            TripBookPhotoLink(photo: frame.photo, isPublic: isPublic, context: { trace.frames.map(\.photo) },
                              label: TripTracePicture(model: model, frame: frame))
                .accessibilityIdentifier("trips.trace.window")
        }
    }
}

/// 窓の絵と、その下の字（2026-12-28 owner「写真に字を重ねない」「写真は切らずに全体」）。絵は黒い地に全体を収める。止まっている間は大きい版（`DownsampledRemoteImage`）、なぞっている間は先に読んだ小さい版だけを替える
struct TripTracePicture: View {
    @ObservedObject var model: TripTraceModel
    let frame: TripRouteTrace.Frame

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            window
                .frame(maxWidth: .infinity)
                .frame(height: TripStyle.routeWindowHeight)
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
            text
        }
        .contentShape(Rectangle())
    }

    private var window: some View {
        ZStack {
            WebTheme.surface
            if !model.isDragging {
                DownsampledRemoteImage(url: frame.photo.detailImageURL, contentMode: .fit,
                                       aspectRatio: frame.photo.aspectRatio.map { CGFloat($0) },
                                       onSettled: { model.settleDetail(frame.photo.id, shown: $0) },
                                       letterbox: WebTheme.background)
                    .id(frame.photo.id)
            } else if model.picture == nil {
                Image(systemName: "photo")
                    .font(.title2)
                    .foregroundStyle(.tertiary)
            }
            if model.showsPicture, let picture = model.picture {
                if let previous = model.previousPicture { whole(previous) }
                whole(picture)
                    .id(picture.id)
                    // 前の絵の上に淡く出す（下の絵は残すので、間に地の色が見えない）
                    .transition(reduceMotion ? .identity : .asymmetric(insertion: .opacity, removal: .identity))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: model.picture?.id)
    }

    /// 1枚の全体。余りも黒く塗る（下に敷いた前の絵が、形の違う絵の脇から見えないように）
    private func whole(_ picture: TripTraceModel.Picture) -> some View {
        WebTheme.background
            .overlay { Image(uiImage: picture.image).resizable().aspectRatio(contentMode: .fit) }
            .clipped()
    }

    /// 場所の名前の行の数。長い名前と短い名前で段の高さが変わらないよう、いつもこの行数の高さを取る
    nonisolated static func placeLines(_ size: DynamicTypeSize) -> Int { size.isAccessibilitySize ? 2 : 1 }

    private var text: some View {
        VStack(alignment: .leading, spacing: 2) {
            let lines = Self.placeLines(typeSize)
            Text(verbatim: Array(repeating: "旅A", count: lines).joined(separator: "\n"))
                .font(JPFont.display(20, relativeTo: .title3))
                .hidden()
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .topLeading) {
                    Text(frame.place)
                        .font(JPFont.display(20, relativeTo: .title3))
                        .foregroundStyle(WebTheme.foreground)
                        .lineLimit(lines)
                        .truncationMode(.tail)
                }
            Text(verbatim: "0")
                .font(JPFont.mono(13, relativeTo: .footnote))
                .hidden()
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) {
                    Text(frame.time)
                        .font(JPFont.mono(13, relativeTo: .footnote))
                        .foregroundStyle(WebTheme.text2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
        }
        // 場所と時刻は溶け替えずに、すぐ替える
        .animation(nil, value: model.index)
    }
}

// MARK: - 線と玉

extension Path {
    /// たどった場所の線
    init(route curves: [TripRouteLayout.Curve]) {
        self.init { path in
            guard let first = curves.first else { return }
            path.move(to: first.from)
            for curve in curves {
                path.addCurve(to: curve.to, control1: curve.control1, control2: curve.control2)
            }
        }
    }
}

/// 玉の位置の途中を毎コマ描き直す入れ物。離して寄る間も、玉が線の上の点を通る（始点と終点の間をまっすぐ飛ばない）
private struct TripTraceAlong<Content: View>: View, Animatable {
    var position: Double
    @ViewBuilder let content: (Double) -> Content

    nonisolated var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View { content(position) }
}

/// 通った所の太い線
struct TripTraceWalkedLine: View {
    @ObservedObject var ball: TripTraceBall
    let curves: [TripRouteLayout.Curve]

    var body: some View {
        TripTraceAlong(position: ball.position) { position in
            Path(route: TripRouteLayout.walked(curves, to: position))
                .stroke(WebTheme.accent, style: StrokeStyle(lineWidth: TripStyle.routeWalkedWidth, lineCap: .round, lineJoin: .round))
        }
    }
}

/// 指に付いて動く白い玉（場所の丸の上では、その番号を載せる）と、線の帯を押した所へ移る動き。丸を通るたびに軽い手ごたえ
struct TripTraceBallView: View {
    let model: TripTraceModel
    @ObservedObject var ball: TripTraceBall
    let curves: [TripRouteLayout.Curve]
    let width: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TripTraceAlong(position: ball.position) { position in
            if let point = TripRouteLayout.walked(curves, to: position).last?.to {
                ZStack {
                    Circle().fill(WebTheme.accent.opacity(0.22))
                        .frame(width: TripStyle.routeBallHalo, height: TripStyle.routeBallHalo)
                    Circle().fill(Color.white)
                        .frame(width: TripStyle.routeBall, height: TripStyle.routeBall)
                    if let number = model.trace?.track.dotNumber(at: position) {
                        Text("\(number)")
                            .font(JPFont.number(JPTypeScale.caption, weight: .bold))
                            .foregroundStyle(WebTheme.accentText)
                            .fixedSize()
                    }
                }
                .position(x: point.x, y: point.y)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { location in
            model.jump(x: Double(location.x), width: Double(width), reduceMotion: reduceMotion)
        }
        .sensoryFeedback(.selection, trigger: ball.passes)
    }
}

/// 線の下の一言。一度なぞったら消し、**場所は残す**（下の行が動かない）。次に開いたときからは場所ごと出さない
struct TripTraceHint: View {
    @ObservedObject var model: TripTraceModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(L("線を指でなぞると、写真が旅の順にめくれます", "Slide along the line to flip through the trip"))
            .font(JPFont.footnote)
            .foregroundStyle(WebTheme.text3)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .opacity(model.isTraced ? 0 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.isTraced)
            // 読み上げでは線が調整できる要素になる（`TripTraceSpoken`）。指の使い方は読まない
            .accessibilityHidden(true)
    }
}

/// 図の読み上げ: いまの写真の場所と時刻、上下に払うと1枚ずつ進む
struct TripTraceSpoken: ViewModifier {
    @ObservedObject var model: TripTraceModel
    let isOn: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if isOn, let trace = model.trace {
            content
                .accessibilityValue(trace.spoken(model.index))
                .accessibilityAdjustableAction { direction in
                    model.step(direction == .increment ? 1 : -1, reduceMotion: reduceMotion)
                }
        } else {
            content
        }
    }
}

// MARK: - 指を受ける帯

/// 線の帯の場所を日めくりのパン（`TripDayFlipPanHost`）に知らせる見えない部品。指は受けない
struct TripTraceBand: UIViewRepresentable {
    let flip: DayFlipModel?
    let model: TripTraceModel

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        connect(view)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { connect(view) }

    private func connect(_ view: UIView) {
        model.band = view
        flip?.tracer = model
    }
}
