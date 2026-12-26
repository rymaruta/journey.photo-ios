import SwiftUI
import UIKit

/// 撮った1枚と、重ねていた前の写真の組（`AgainCompareView` に渡す）
struct AgainComparison: Identifiable {
    let id = UUID()
    let candidate: AgainShot.Candidate
    /// 重ねていた絵（縮めたもの）
    let before: UIImage
    let shot: ComposeShot
    /// 撮った1枚の小さな絵。大きい絵を読むまでの代わりと、枠の形に使う
    let thumb: UIImage?
    /// 撮った1枚を写真に保存できなかったときの知らせ
    let saveProblem: String?

    /// 枠の縦横の比（今日の写真に合わせる）
    var aspect: Double {
        guard let size = thumb?.size, size.width > 0, size.height > 0 else { return ComposeGuide.frameAspect }
        return Double(size.width / size.height)
    }
}

/// 見くらべる画面を出す見えない部品（カメラの裏に置く）。
/// 「2枚で投稿する」は、この画面が**閉じきってから**知らせる（重ねて閉じると iOS が遷移を取りこぼす）
struct AgainCompareHost: View {

    @Binding var comparison: AgainComparison?
    let canPost: Bool
    let onPost: (AgainComparison) -> Void
    /// 投稿へ進まずに閉じた（カメラへ戻る）
    let onClosed: () -> Void

    @State private var posting: AgainComparison?

    var body: some View {
        Color.clear
            .fullScreenCover(item: $comparison, onDismiss: closed) { item in
                AgainCompareView(item: item, canPost: canPost, onPost: {
                    posting = item
                    comparison = nil
                }, onDone: { comparison = nil })
            }
    }

    private func closed() {
        guard let item = posting else { return onClosed() }
        posting = nil
        PhotoSaveCenter.shared.close(.compare)
        PhotoSaveCenter.shared.close(.compose)
        onPost(item)
    }
}

/// **あの日と今日を見くらべる**（模型 Trv5Cmp・2026-12-22）。
///
/// 2枚を同じ枠に重ね、仕切りの線を指で左右に動かす。左があの日、右が今日。
/// 「2枚で投稿する」は前の写真、今日の写真の順で投稿の画面へ。「並べた1枚を保存」は左右に並べた絵を写真へ。
/// 「完了」はカメラへ戻る（撮った1枚はもう写真に入っていて、カメラの「投稿」からも進める）
struct AgainCompareView: View {

    let item: AgainComparison
    let canPost: Bool
    let onPost: () -> Void
    let onDone: () -> Void

    private enum Saving: Equatable {
        case idle, working, saved
        case failed(String)
    }

    @State private var split = 0.5
    /// 今日の写真（長い辺 1920 まで。原寸は持たない）
    @State private var today: UIImage?
    @State private var todayFailed = false
    @State private var saving = Saving.idle
    @ObservedObject private var saves = PhotoSaveCenter.shared
    private static let pairKey = "again.pair"

    private var problem: String? {
        if case .failed(let text) = saving { return text }
        if todayFailed {
            return L("今日の写真を大きく表示できませんでした。撮った写真は残っています",
                     "Couldn't show today's photo at full size. Your photo is still there.")
        }
        return item.saveProblem
    }

    var body: some View {
        VStack(spacing: JPSpace.m) {
            header
            comparison
            if saves.notice(in: [.compose, .compare]) != nil {
                PhotoSaveNotice(.compose, .compare, padding: EdgeInsets(top: 0, leading: JPSpace.m, bottom: 0, trailing: JPSpace.m))
            } else {
                Text(problem ?? L("指で左右に動かすと、あの日と今日が入れ替わる", "Drag left or right to switch between then and today"))
                    .font(JPFont.body)
                    .foregroundStyle(problem == nil ? WebTheme.text2 : WebTheme.danger)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, JPSpace.m)
                    .accessibilityIdentifier("again.note")
            }
            buttons
        }
        // 設定から戻って並べた1枚も保存できた
        .onChange(of: saves.notice) { _, notice in
            if notice?.keys.contains(Self.pairKey) == true { saving = .saved }
        }
        // 送れない1画面なので、文字の大きさに上限を付ける（写真とボタンを画面の外へ出さない）
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .background { Color.black.ignoresSafeArea() }
        .preferredColorScheme(.dark)
        .accessibilityAction(.escape) { onDone() }
        .task {
            let data = item.shot.data
            let image = await Task.detached(priority: .userInitiated) {
                ReferencePhotoLoader.previewImage(from: data)
            }.value
            guard !Task.isCancelled else { return }
            today = image
            todayFailed = image == nil
        }
    }

    private var header: some View {
        ZStack {
            Text(L("見くらべる", "Compare"))
                .font(JPFont.headline)
                .foregroundStyle(WebTheme.foreground)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Spacer()
                Button { onDone() } label: {
                    Text(L("完了", "Done"))
                        .font(JPFont.confirmButton)
                        .foregroundStyle(WebTheme.foreground)
                        .padding(.horizontal, JPSpace.s)
                        .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("again.done")
            }
        }
        .padding(.horizontal, JPSpace.xs)
    }

    // MARK: - 見くらべる枠

    private var comparison: some View {
        GeometryReader { geo in
            let size = AgainPair.fitted(aspect: item.aspect, width: Double(geo.size.width), height: Double(geo.size.height))
            stage(size)
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    split = AgainPair.split(x: Double(value.location.x), width: Double(size.width))
                })
                .modifier(AgainSplitSpeech(split: $split))
                .position(x: Double(geo.size.width) / 2, y: Double(geo.size.height) / 2)
        }
        .frame(maxWidth: .infinity, minHeight: 160, maxHeight: .infinity)
        .padding(.horizontal, JPSpace.m)
    }

    private func stage(_ size: CGSize) -> some View {
        let line = Double(size.width) * split
        let labels = AgainPair.showsLabels(split: split)
        return ZStack {
            picture(today ?? item.thumb, in: size)
            picture(item.before, in: size)
                .mask {
                    HStack(spacing: 0) {
                        Rectangle().frame(width: line)
                        Spacer(minLength: 0)
                    }
                }
            Rectangle()
                .fill(WebTheme.foreground)
                .frame(width: 2, height: size.height)
                .position(x: line, y: Double(size.height) / 2)
            handle
                .position(x: line, y: Double(size.height) / 2)
        }
        .overlay(alignment: .topLeading) {
            if labels.before { tag(item.candidate.month).padding(JPSpace.s) }
        }
        .overlay(alignment: .topTrailing) {
            if labels.after { tag(L("今日", "Today")).padding(JPSpace.s) }
        }
    }

    /// 枠に置く1枚。形が大きく違う写真は切らずに収め、余りは黒（下のもう1枚が透けない）
    private func picture(_ image: UIImage?, in size: CGSize) -> some View {
        Color.black
            .overlay {
                if let image, image.size.height > 0, size.height > 0 {
                    let fills = AgainPair.fills(imageAspect: Double(image.size.width / image.size.height),
                                                cellAspect: Double(size.width / size.height))
                    Image(uiImage: image).resizable().aspectRatio(contentMode: fills ? .fill : .fit)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
    }

    private var handle: some View {
        Image(systemName: "arrow.left.and.right")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(WebTheme.accentText)
            .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
            .background(WebTheme.foreground, in: Circle())
    }

    /// 写真の上の小さな札（黒 55% に白の字）
    private func tag(_ text: String) -> some View {
        Text(text)
            .font(JPFont.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(WebTheme.foreground)
            .padding(.horizontal, JPSpace.xs)
            .padding(.vertical, JPSpace.xxs)
            .background(Color.black.opacity(0.55), in: Capsule())
            .allowsHitTesting(false)
    }

    // MARK: - 下のボタン

    private var buttons: some View {
        VStack(spacing: JPSpace.xs) {
            if canPost {
                Button { onPost() } label: {
                    Text(L("2枚で投稿する", "Post both photos")).jpPillButton(.accent)
                }
                .buttonStyle(.plain)
                .accessibilityHint(L("あの日の写真、今日の写真の順に並べます", "The earlier photo comes first, then today's"))
                .accessibilityIdentifier("again.post")
            }
            Button { Task { await savePair() } } label: {
                HStack(spacing: JPSpace.xs) {
                    if saving == .working { ProgressView().tint(WebTheme.accent) }
                    if saving == .saved { Image(systemName: "checkmark").accessibilityHidden(true) }
                    Text(saveTitle)
                }
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.accent)
                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(today == nil || saving == .working || saving == .saved)
            .opacity(todayFailed ? 0.4 : 1)
            .accessibilityIdentifier("again.save")
        }
        .padding(.horizontal, JPSpace.l)
        .padding(.bottom, JPSpace.xs)
    }

    private var saveTitle: String {
        switch saving {
        case .idle, .failed: return L("並べた1枚を保存", "Save side by side")
        case .working: return L("保存しています", "Saving")
        case .saved: return L("保存しました", "Saved to Photos")
        }
    }

    /// 並べた絵を描いて写真へ（撮った1枚と同じ、追加だけの許可の道・`PhotoSaveCenter`）
    private func savePair() async {
        guard let today, saving != .working, saving != .saved else { return }
        saving = .working
        let before = item.before
        let days = (item.candidate.date, item.shot.capturedAt)
        let data = await Task.detached(priority: .userInitiated) {
            AgainPairRenderer.jpeg(before: before, after: today, labels: AgainPair.labels(before: days.0, after: days.1))
        }.value
        let outcome: ComposeGuide.SaveOutcome
        if let data {
            outcome = await saves.save([.photo(data)], key: Self.pairKey, from: .compare)
        } else {
            outcome = .failed
        }
        switch outcome {
        case .saved: saving = .saved
        // `PhotoSaveNotice` が言う（読み上げも）
        case .denied: return saving = .idle
        case .restricted, .failed: saving = .failed(ComposeGuide.message(for: outcome))
        }
        UIAccessibility.post(notification: .announcement, argument: ComposeGuide.message(for: outcome))
    }
}

/// 見くらべる枠の読み上げ（上下に払って1割ずつ動かす）
private struct AgainSplitSpeech: ViewModifier {
    @Binding var split: Double

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("あの日と今日の写真", "Photos from then and today"))
            .accessibilityValue(AgainPair.spokenSplit(split))
            .accessibilityHint(L("増やす、減らすで仕切りを動かします", "Adjust to move the divider"))
            .accessibilityAdjustableAction { direction in
                split = AgainPair.nudged(split, towardBefore: direction == .increment)
            }
            .accessibilityIdentifier("again.compare")
    }
}
