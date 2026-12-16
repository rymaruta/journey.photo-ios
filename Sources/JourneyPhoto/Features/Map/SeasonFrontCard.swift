import SwiftUI

/// 見頃の前線の部品（2026-12-14 判断、デザインの板の頁22 案2・計算は `SeasonFront`）。
///
/// 頁22の模型は「地図 / スポット / リスト / 見頃」の切り替えに足す形だったが、12-11（札 #875 の案4）で
/// 切り替えは無くなった。**地図の面積を減らさない**（ひゃんさんの決まり）ため、帯は足さず:
/// - 入口は検索欄の右の丸（種類の丸と同じ 44 のガラス）。押すと前線を出し、もう一度押すと戻る
/// - 前線を出している間は、写真のピンと観光スポットのピンを下げ、下の「リストで見る」の場所に札を1枚出す
///
/// 押す回数: 地図を開いて 1回で前線（模型と同じ）。週を流すのは札の再生か、点の列をなぞる

// MARK: - 入口の丸

/// 検索欄の右の「見頃」の丸。出している間は白の地に墨の印（選んでいる印は色だけにしない・読み上げでも言う）
struct SeasonFrontButton: View {
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "leaf")
                .font(.system(size: WebTheme.toolbarIconSize, weight: isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? WebTheme.accentText : WebTheme.foreground)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .background(isOn ? AnyShapeStyle(WebTheme.accentBackground) : AnyShapeStyle(Color.clear), in: Circle())
                .jpGlass(in: Circle(), border: isOn ? 0 : 0.10)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("見頃の前線", "Peak season front"))
        .accessibilityValue(isOn ? L("表示中", "On") : L("オフ", "Off"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("map.seasonFront")
    }
}

// MARK: - 地図の印

/// 前線の1か所の印。下に光（その週の濃さ・前の週ほど薄い）、その週に写真があれば写真の札を重ねる。
/// 光は押せない（地図を動かす指を邪魔しない）。写真の札だけがボタン
struct SeasonFrontMarker: View {
    let place: SeasonFront.Place
    let kind: SeasonFront.Kind
    let week: Int
    let isHead: Bool
    let onOpen: () -> Void

    var body: some View {
        let strength = SeasonFront.strength(place, at: week)
        let count = place.counts.indices.contains(week) ? place.counts[week] : 0
        let size = SeasonFront.glowSize(count: max(count, 1))
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Self.color(kind).opacity(0.85 * strength),
                                              Self.color(kind).opacity(0)],
                                     center: .center, startRadius: 0, endRadius: size / 2))
                .frame(width: size * 1.6, height: size * 1.6)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if count > 0, let cover = place.photosByWeek[week].first {
                Button(action: onOpen) {
                    ZStack(alignment: .topTrailing) {
                        PhotoPinImage(photo: cover)
                            .frame(width: Self.thumbSize - 4, height: Self.thumbSize - 4)
                            .clipShape(RoundedRectangle(cornerRadius: Self.thumbRadius - 2))
                            .padding(2)
                            // 先頭（いちばん写真の多い所）だけ真鍮の縁。他は写真のピンと同じ白
                            .background(isHead ? WebTheme.accent : Color.white,
                                        in: RoundedRectangle(cornerRadius: Self.thumbRadius))
                        if count > 1 {
                            CountBadge(count: count)
                                .offset(x: 8 + JPStroke.emphasis, y: -(6 + JPStroke.emphasis))
                        }
                    }
                    .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(SeasonFrontCard.spokenPlace(place, kind: kind, week: week))
                .accessibilityIdentifier(isHead ? "map.seasonFront.head" : "map.seasonFront.place")
            }
        }
    }

    /// 写真の札の大きさ（写真のピンより一回り小さく、前線の光を見せる）
    nonisolated static let thumbSize: CGFloat = 36
    nonisolated static let thumbRadius: CGFloat = 10

    /// 種類の色（光だけに使う）
    static func color(_ kind: SeasonFront.Kind) -> Color {
        let hex = kind.rgb
        return Color(red: Double((hex >> 16) & 0xFF) / 255,
                     green: Double((hex >> 8) & 0xFF) / 255,
                     blue: Double(hex & 0xFF) / 255)
    }
}

// MARK: - 下の札

/// 前線を出している間の札（地図の下・「リストで見る」の場所）:
///
///     いま見頃 紅葉                    [紅葉][雪]
///     京都            ┌──┐┌──┐
///     この7日間の写真 12枚 │📷││📷│  写真を見る ›
///     ▶  ・・・・・・●  今週
struct SeasonFrontCard: View {
    let snapshot: SeasonFront.Snapshot
    /// 写真を読み終えたか（読み終えるまでは数を出さない）
    let loaded: Bool
    /// 写真を読めなかった（手元に1枚も無い回だけ失敗の形にする）
    let failed: Bool
    /// 読み直している最中（「もう一度」を待ちの形にして、二度押しを止める）
    var isBusy = false
    @Binding var kind: SeasonFront.Kind?
    @Binding var week: Int
    let onOpen: (SeasonFront.Place, Int) -> Void
    let onRetry: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var playing = false

    /// いま出している種類（選んだものが無くなったら、いちばん写真の多い種類）
    var current: SeasonFront.Front? {
        if let kind, let front = snapshot.front(kind) { return front }
        return snapshot.fronts.first
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(MapCardStyle())
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("map.seasonFront.card")
            // 再生は1週ずつ進めて、今週で止まる。札が消えたら止める（`.task` が取り消される）
            .task(id: playing) {
                guard playing else { return }
                if week >= SeasonFront.thisWeek { week = 0 }
                while !Task.isCancelled, week < SeasonFront.thisWeek {
                    try? await Task.sleep(for: Self.stepInterval)
                    guard !Task.isCancelled else { return }
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { week += 1 }
                }
                playing = false
            }
    }

    /// 1週ぶん進める間（7週で約6秒）
    nonisolated static let stepInterval: Duration = .milliseconds(900)

    @ViewBuilder
    private var content: some View {
        if !loaded {
            // 読み込み中は骨組み（数や「まだありません」を先に出さない）。高さは読み終えた札と同じ
            // （見出しの段 30・場所と見本の写真 44・週の列 44）。札は下に寄せてあるので、低いと読み終えた瞬間に上へ伸びる
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                RoundedRectangle(cornerRadius: 4).fill(WebTheme.raised).frame(width: 96, height: 12)
                    .frame(height: 30, alignment: .leading)
                HStack(spacing: JPSpace.s) {
                    RoundedRectangle(cornerRadius: 4).fill(WebTheme.raised).frame(width: 160, height: 18)
                    Spacer(minLength: JPSpace.xs)
                    ForEach(0..<2, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.raised).frame(width: 44, height: 44)
                    }
                }
                RoundedRectangle(cornerRadius: 4).fill(WebTheme.raised).frame(height: 28)
                    .frame(height: WebTheme.minTapTarget)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("見頃の前線を読み込んでいます", "Loading the peak season front"))
        } else if failed, snapshot.fronts.isEmpty {
            HStack(spacing: JPSpace.s) {
                Text(L("写真を読み込めませんでした", "Couldn't load photos"))
                    .font(.subheadline)
                    .foregroundStyle(WebTheme.text)
                Spacer(minLength: JPSpace.xs)
                Button(action: onRetry) {
                    HStack(spacing: JPSpace.xxs) {
                        if isBusy {
                            ProgressView().controlSize(.small).tint(WebTheme.foreground)
                        }
                        Text(L("もう一度", "Try again"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(WebTheme.foreground)
                    }
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
                .accessibilityIdentifier("map.seasonFront.retry")
            }
        } else if let front = current {
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                header(front)
                headline(front)
                timeline
            }
        } else {
            Text(SeasonFront.nothingLine)
                .font(.subheadline)
                .foregroundStyle(WebTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: WebTheme.minTapTarget, alignment: .leading)
                .accessibilityIdentifier("map.seasonFront.empty")
        }
    }

    /// 眉の字（いま見頃 紅葉）と種類の切り替え（写真のある種類が2つ以上のときだけ）
    private func header(_ front: SeasonFront.Front) -> some View {
        HStack(alignment: .center, spacing: JPSpace.xs) {
            Text(eyebrow: week == SeasonFront.thisWeek
                 ? L("いま見頃 \(front.kind.label)", "Peak now: \(front.kind.label)")
                 : L("\(SeasonFront.weekLabel(week))の\(front.kind.label)", "\(front.kind.label), \(SeasonFront.weekLabel(week).lowercased())"))
                .jpEyebrow()
                .foregroundStyle(WebTheme.muted)
                .lineLimit(1)
            Spacer(minLength: JPSpace.xs)
            if snapshot.fronts.count > 1 {
                HStack(spacing: JPSpace.xxs) {
                    ForEach(snapshot.fronts, id: \.kind) { other in
                        kindChip(other.kind, selected: other.kind == front.kind)
                    }
                }
            }
        }
    }

    private func kindChip(_ value: SeasonFront.Kind, selected: Bool) -> some View {
        Button {
            kind = value
        } label: {
            Text(value.label)
                .font(.footnote.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? WebTheme.accentText : WebTheme.text)
                .padding(.horizontal, 12)
                .frame(minHeight: 30)
                .background(selected ? AnyShapeStyle(WebTheme.accentBackground) : AnyShapeStyle(Color.clear),
                            in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(selected ? 0 : 0.18), lineWidth: 1))
                .padding(.vertical, (WebTheme.minTapTarget - 30) / 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -(WebTheme.minTapTarget - 30) / 2)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("map.seasonFront.kind.\(value.rawValue)")
    }

    /// 先頭の場所、写真の数、見本の2枚、写真を見る
    @ViewBuilder
    private func headline(_ front: SeasonFront.Front) -> some View {
        if let head = front.head(at: week) {
            let photos = head.photosByWeek[week]
            HStack(alignment: .center, spacing: JPSpace.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(head.name ?? Self.unnamedPlace)
                        .font(JPFont.rowTitle)
                        .foregroundStyle(WebTheme.foreground)
                        .lineLimit(1)
                    Text(SeasonFront.countLine(week: week, count: head.counts[week]))
                        .font(JPFont.mono(13, relativeTo: .footnote))
                        .foregroundStyle(WebTheme.muted2)
                        .lineLimit(1)
                }
                Spacer(minLength: JPSpace.xs)
                Button {
                    onOpen(head, week)
                } label: {
                    HStack(spacing: JPSpace.xxs) {
                        ForEach(photos.prefix(2)) { photo in
                            DownsampledRemoteImage(url: photo.gridImageURL, contentMode: .fill,
                                                   aspectRatio: photo.aspectRatio.map { CGFloat($0) },
                                                   alignment: photo.gridAlignment,
                                                   assumedRatioLimit: PhotoFrame.assumedRatioLimit)
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(WebTheme.muted)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(head.name.map { L("\($0)の写真を見る", "See photos at \($0)") } ?? L("写真を見る", "See photos"))
                .accessibilityIdentifier("map.seasonFront.open")
            }
        } else {
            Text(SeasonFront.emptyWeekLine(kind: front.kind, week: week))
                .font(.subheadline)
                .foregroundStyle(WebTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: WebTheme.minTapTarget, alignment: .leading)
        }
    }

    /// 再生の丸と、7週の点（6週前 → 今週）。点の列は押す、なぞるで週を選ぶ（列全体が 44 の高さ）
    private var timeline: some View {
        HStack(spacing: JPSpace.s) {
            Button {
                playing.toggle()
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .jpSystemFont(15, weight: .semibold, relativeTo: .subheadline)
                    .foregroundStyle(WebTheme.foreground)
                    .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                    .jpGlass(in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            // 今週を選んでいるときだけ6週前に戻して流す（`.task(id: playing)`）。途中の週ならその週から
            .accessibilityLabel(playing ? L("止める", "Pause")
                                : week >= SeasonFront.thisWeek ? L("6週前から再生", "Play from 6 weeks ago")
                                : L("\(SeasonFront.weekLabel(week))から再生", "Play from \(SeasonFront.weekLabel(week).lowercased())"))
            .accessibilityIdentifier("map.seasonFront.play")

            GeometryReader { geo in
                let width = geo.size.width
                let step = width / CGFloat(SeasonFront.weekCount)
                HStack(spacing: 0) {
                    ForEach(0..<SeasonFront.weekCount, id: \.self) { index in
                        Circle()
                            .fill(index == week ? WebTheme.foreground : Color.white.opacity(index < week ? 0.55 : 0.28))
                            .frame(width: index == week ? 10 : 6, height: index == week ? 10 : 6)
                            .frame(width: step, height: WebTheme.minTapTarget)
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    playing = false
                    let index = Int((value.location.x / max(step, 1)).rounded(.down))
                    let next = min(SeasonFront.thisWeek, max(0, index))
                    if next != week { week = next }
                })
            }
            .frame(height: WebTheme.minTapTarget)
            .accessibilityElement()
            .accessibilityLabel(L("週", "Week"))
            .accessibilityValue(SeasonFront.weekLabel(week))
            .accessibilityAdjustableAction { direction in
                playing = false
                switch direction {
                case .increment: week = min(SeasonFront.thisWeek, week + 1)
                case .decrement: week = max(0, week - 1)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("map.seasonFront.weeks")

            Text(SeasonFront.weekLabel(week))
                .font(JPFont.number(13, weight: .semibold, relativeTo: .footnote))
                .foregroundStyle(WebTheme.text)
                .frame(minWidth: 44, alignment: .trailing)
                .lineLimit(1)
                .accessibilityHidden(true)
        }
        .sensoryFeedback(.selection, trigger: week)
    }

    /// 名前の無い場所の呼び名（地図のピンの札、読み上げ、開いた一覧の題と同じ言葉）
    static var unnamedPlace: String { L("場所の名前なし", "No place name") }

    /// 印の読み上げ（京都、紅葉、この7日間の写真 12枚）
    static func spokenPlace(_ place: SeasonFront.Place, kind: SeasonFront.Kind, week: Int) -> String {
        let count = place.counts.indices.contains(week) ? place.counts[week] : 0
        let name = place.name ?? unnamedPlace
        return L("\(name)、\(kind.label)、\(SeasonFront.countLine(week: week, count: count))",
                 "\(name), \(kind.label), \(SeasonFront.countLine(week: week, count: count))")
    }
}
