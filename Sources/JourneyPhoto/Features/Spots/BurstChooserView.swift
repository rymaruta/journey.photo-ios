import SwiftUI
import UIKit

/// 続けて撮った写真（`BurstChooserView` に渡す）。id は撮った順の番号
struct BurstChoice: Identifiable {
    let id = UUID()
    let ids: [String]
    let shots: [String: ComposeShot]
    /// 指を離す前に終わったときの一言（`BurstShooting.note`）
    let note: String?

    init(_ result: BurstShooter.Result) {
        ids = result.shots.indices.map(String.init)
        shots = Dictionary(uniqueKeysWithValues: zip(ids, result.shots))
        note = BurstShooting.note(for: result.end)
    }
}

/// 選ぶ画面の終わり方
enum BurstEnding {
    /// 残した（撮った順）。写真アプリに保存できたか、断られたか
    case kept([ComposeShot], ComposeGuide.SaveOutcome)
    /// 保存できなかったので、そのまま投稿へ
    case post([ComposeShot])
    /// 撮り直す、保存せずに閉じる
    case dropped
}

/// 選ぶ画面を出す見えない部品（カメラの裏に置く）。
/// 結果は、この画面が**閉じきってから**知らせる（`AgainCompareHost` と同じ。重ねて閉じると iOS が遷移を取りこぼす）
struct BurstChooserHost: View {

    @Binding var choice: BurstChoice?
    let canPost: Bool
    let onEnd: (BurstEnding) -> Void

    @State private var ending = BurstEnding.dropped

    var body: some View {
        Color.clear
            .sheet(item: $choice, onDismiss: {
                let last = ending
                ending = .dropped
                onEnd(last)
            }) { item in
                BurstChooserView(item: item, canPost: canPost) {
                    ending = $0
                    choice = nil
                }
            }
    }
}

/// **「7枚から選ぶ」**（板 Tz3New2・2026-12-22）。ぶれが少なく目を開けている1枚を選んで大きく見せ、下に全部を小さく並べる。
///
/// 選びの決まりは `BurstShooting.Pick`、いい1枚は旅の下書きの「似た写真」と同じ選び方（`SimilarShots`）。
/// 残した写真だけを写真アプリに保存する。原寸の写真はこの画面が閉じると手放す。画面に出す絵は縮めて作り、
/// 大きい絵は見ている1枚だけを持つ
struct BurstChooserView: View {

    let item: BurstChoice
    let canPost: Bool
    let onEnd: (BurstEnding) -> Void

    private enum Saving { case idle, working, failed }

    @State private var pick: BurstShooting.Pick
    @State private var reading = true
    /// 顔も見て選んだか
    @State private var facesRead = false
    @State private var thumbs: [String: UIImage] = [:]
    /// 見ている1枚の大きい絵
    @State private var large: (id: String, image: UIImage)?
    @State private var unreadable: Set<String> = []
    @State private var saving = Saving.idle
    @State private var confirmsClose = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 小さい写真（板の 64×80）と、画面に出す絵の画素
    private static let thumb = CGSize(width: 64, height: 80)
    private static let thumbPixels = 320
    private static let largePixels = 1600

    init(item: BurstChoice, canPost: Bool, onEnd: @escaping (BurstEnding) -> Void) {
        self.item = item
        self.canPost = canPost
        self.onEnd = onEnd
        _pick = State(initialValue: BurstShooting.Pick(ids: item.ids))
    }

    var body: some View {
        VStack(spacing: JPSpace.m) {
            hero
            strip
            caption
            buttons
        }
        .padding(.bottom, JPSpace.xs)
        // 送れない1画面なので、文字の大きさに上限を付ける（写真とボタンを画面の外へ出さない・`AgainCompareView` と同じ）
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .background(Color.black)
        .jpSheetHeader(BurstShooting.title(count: item.ids.count), closeAction: { confirmsClose = true },
                       closeIdentifier: "burst.close", closeDisabled: saving == .working, background: .black) {
            retakeButton
        }
        .presentationBackground(Color.black)
        .jpSheetDetents([.large])
        .preferredColorScheme(.dark)
        // 左上の「閉じる」も下へ払うのも、残していない写真が消えることを一度だけ聞く
        .unsavedCloseGuard(saving == .working ? .wait : .confirm, isPresented: $confirmsClose,
                           title: BurstShooting.closeTitle, canSave: !pick.kept.isEmpty,
                           saveTitle: BurstShooting.keepTitle(pick.kept.count),
                           discardTitle: L("保存せずに閉じる", "Close without saving"),
                           message: BurstShooting.closeMessage(item.ids.count),
                           onSave: { Task { await keep(pick.keptIds) } },
                           onDiscard: { onEnd(.dropped) })
        .sensoryFeedback(.selection, trigger: pick.kept) { _, _ in pick.touched }
        .task { await makeThumbs() }
        .task { await findBest() }
        .task(id: pick.shown) { await loadLarge(pick.shown) }
    }

    private var retakeButton: some View {
        Button { onEnd(.dropped) } label: {
            Text(BurstShooting.retake)
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.foreground)
                .lineLimit(1)
                .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(saving == .working)
        .accessibilityHint(BurstShooting.retakeHint(item.ids.count))
        .accessibilityIdentifier("burst.retake")
    }

    // MARK: - 大きい1枚

    private var hero: some View {
        let id = pick.shown
        let image = large?.id == id ? large?.image : thumbs[id]
        return ZStack {
            // 絵が届くまでは、写真の形の地だけ（届いても枠は動かない）
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
                    .overlay { heroMarks }
            } else {
                RoundedRectangle(cornerRadius: JPRadius.l)
                    .fill(WebTheme.surface4)
                    .aspectRatio(ComposeGuide.frameAspect, contentMode: .fit)
                    .overlay {
                        if unreadable.contains(id) {
                            Text(Labels.Common.loadFailed).font(JPFont.body).foregroundStyle(WebTheme.text2)
                        }
                    }
                    .overlay { heroMarks }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 160, maxHeight: .infinity)
        .padding(.horizontal, JPSpace.gutter)
        .contentShape(Rectangle())
        .onTapGesture { change { $0.toggleShown() } }
        // 横に払うと隣の写真。縦の動きは、シートを下へ払って閉じる指に渡す
        .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { value in
            move(BurstShooting.step(dx: Double(value.translation.width), dy: Double(value.translation.height)))
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenPosition(id))
        .accessibilityValue(spokenKept(id))
        .accessibilityAddTraits([.isImage, .isButton])
        .accessibilityAction { change { $0.toggleShown() } }
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: move(1)
            case .decrement: move(-1)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("burst.shown")
    }

    /// 写真の上の印（左上に「おすすめの1枚」、右上に残すかどうか）
    private var heroMarks: some View {
        VStack {
            HStack(alignment: .top) {
                if pick.best == pick.shown {
                    Text(BurstShooting.bestBadge)
                        .font(JPFont.caption.weight(.semibold))
                        .foregroundStyle(WebTheme.foreground)
                        .padding(.horizontal, JPSpace.xs)
                        .padding(.vertical, JPSpace.xxs)
                        .background(Color.black.opacity(0.55), in: Capsule())
                }
                Spacer(minLength: 0)
                TripDraftMark(isOn: pick.kept.contains(pick.shown), side: 28)
            }
            Spacer(minLength: 0)
        }
        .padding(JPSpace.s)
    }

    // MARK: - 小さい写真の列

    private var strip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(item.ids, id: \.self) { id in
                        thumbButton(id).id(id)
                    }
                }
                .padding(.horizontal, JPSpace.gutter)
            }
            .onChange(of: pick.shown) { _, id in
                if reduceMotion {
                    proxy.scrollTo(id, anchor: .center)
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
        // 横に送る列は縦に広がろうとするので、中身の高さに決める
        .fixedSize(horizontal: false, vertical: true)
    }

    private func thumbButton(_ id: String) -> some View {
        let kept = pick.kept.contains(id), shown = id == pick.shown
        return Button { change { $0.tap(id) } } label: {
            VStack(spacing: JPSpace.xxs) {
                WebTheme.surface4
                    .frame(width: Self.thumb.width, height: Self.thumb.height)
                    .overlay {
                        if let image = thumbs[id] { Image(uiImage: image).resizable().scaledToFill() }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
                    .overlay {
                        // 残す写真は真鍮の縁（黒い地に接する縁。写真の上の印は白のまま・`TripDraftMark`）
                        RoundedRectangle(cornerRadius: JPRadius.xs)
                            .strokeBorder(kept ? WebTheme.accent : Color.clear, lineWidth: 2.5)
                    }
                    .overlay(alignment: .topTrailing) { TripDraftMark(isOn: kept, side: 18).padding(5) }
                // 大きく見せている写真の下に線
                Capsule()
                    .fill(shown ? WebTheme.foreground : Color.clear)
                    .frame(width: 24, height: 3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(spokenPosition(id))
        .accessibilityValue(spokenKept(id))
        .accessibilityIdentifier("burst.thumb.\(id)")
    }

    private func spokenPosition(_ id: String) -> String {
        let position = TripAlbumDraft.comparePosition(item.ids.firstIndex(of: id) ?? 0, of: item.ids.count)
        return id == pick.best ? position + L("、", ", ") + BurstShooting.bestBadge : position
    }

    private func spokenKept(_ id: String) -> String {
        pick.kept.contains(id) ? L("残す", "Keep") : L("残さない", "Don't keep")
    }

    // MARK: - 下

    private var captionText: String {
        if saving == .failed { return BurstShooting.saveFailed }
        if let note = item.note, !pick.touched { return note }
        return BurstShooting.caption(pick, reading: reading, faces: facesRead)
    }

    private var caption: some View {
        // いちばん長い文の高さを先に取り、文が替わっても写真とボタンを動かさない
        Text(BurstShooting.longestCaption)
            .hidden()
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .top) {
                Text(captionText)
                    .foregroundStyle(saving == .failed ? WebTheme.danger : WebTheme.text3)
                    .accessibilityIdentifier("burst.caption")
            }
            .font(JPFont.footnote)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, JPSpace.gutter)
    }

    private var buttons: some View {
        VStack(spacing: JPSpace.xs) {
            Button { Task { await keep(pick.keptIds) } } label: {
                HStack(spacing: JPSpace.xs) {
                    if saving == .working { ProgressView().tint(WebTheme.accentText) }
                    Text(saving == .working ? BurstShooting.saving : BurstShooting.keepTitle(pick.kept.count))
                }
                .jpPillButton(.accent)
            }
            .buttonStyle(.plain)
            .disabled(pick.kept.isEmpty || saving == .working)
            .opacity(pick.kept.isEmpty ? 0.5 : 1)
            .accessibilityIdentifier("burst.keep")
            if saving == .failed, canPost {
                textButton(BurstShooting.postAnyway, identifier: "burst.post") { onEnd(.post(shots(pick.keptIds))) }
                    .disabled(pick.kept.isEmpty)
            } else {
                textButton(BurstShooting.keepAllTitle(item.ids.count), identifier: "burst.keepAll") {
                    Task { await keep(item.ids) }
                }
                .disabled(saving == .working)
            }
        }
        .padding(.horizontal, JPSpace.gutter)
    }

    private func textButton(_ title: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.accent)
                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    // MARK: - 動き

    private func change(_ edit: (inout BurstShooting.Pick) -> Void) {
        guard saving != .working else { return }
        edit(&pick)
    }

    private func move(_ by: Int) {
        guard by != 0 else { return }
        change { $0.step(by) }
    }

    private func shots(_ ids: [String]) -> [ComposeShot] { ids.compactMap { item.shots[$0] } }

    /// 残す写真を写真アプリへ。断られたら、選んだ写真を持ってカメラへ戻る（投稿には進める・1枚撮りと同じ）。
    /// 失敗（空き容量など）ならここに残り、押し直せる
    private func keep(_ ids: [String]) async {
        guard saving != .working, !ids.isEmpty else { return }
        saving = .working
        let kept = shots(ids)
        let outcome = await PhotoSaveCenter.shared.save(kept.map { .photo($0.data) }, from: .compose)
        if outcome == .failed {
            saving = .failed
            UIAccessibility.post(notification: .announcement, argument: BurstShooting.saveFailed)
        } else {
            onEnd(.kept(kept, outcome))
        }
    }

    // MARK: - 絵を作る、いい1枚を探す

    /// 小さい絵を撮った順に作る（画面の処理の外で）
    private func makeThumbs() async {
        for id in item.ids {
            guard !Task.isCancelled else { return }
            thumbs[id] = await image(id, pixels: Self.thumbPixels)
        }
    }

    private func loadLarge(_ id: String) async {
        guard large?.id != id else { return }
        let made = await image(id, pixels: Self.largePixels)
        guard !Task.isCancelled else { return }
        if let made { large = (id, made) } else { unreadable.insert(id) }
    }

    private func image(_ id: String, pixels: Int) async -> UIImage? {
        guard let shot = item.shots[id] else { return nil }
        return await Task.detached(priority: .userInitiated) { shot.image(pixels: pixels) }.value
    }

    private func findBest() async {
        let read = await SimilarShotReader.read(burst: item.shots)
        guard !Task.isCancelled else { return }
        reading = false
        guard let read else { return }
        facesRead = read.faces.values.contains { $0.count > 0 }
        let best = SimilarShots.best(of: item.ids, reading: read)
        if reduceMotion {
            pick.suggest(best)
        } else {
            withAnimation(.easeOut(duration: 0.2)) { pick.suggest(best) }
        }
    }
}
