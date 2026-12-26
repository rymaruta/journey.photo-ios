import AVFoundation
import SwiftUI

/// 旅を縦の動画にする（2026-12-13 判断・次のおすすめ6案の案2・デザインの頁20 ReelMake）。
///
/// 開くとすぐ作り始め、できたら繰り返し流す。下に「動画を保存」（真鍮）と「送る」。
/// 中身は `TripReel`、書き出しは `TripReelRenderer`。**開けるのは自分の一冊だけ**（入口の `TripBookView` が
/// `TripBook.canShare(_:isMine:)` で出し分ける）。載せるのは全体に公開した写真だけ（`TripReel.plan`）。
///
/// ストーリーに載せる口は、ストーリーを作る画面の手直し（PR #888）が入ってから足す。いまは「送る」の共有シートから
/// ほかの SNS のストーリーにも渡せる
struct TripReelView: View {

    let plan: TripReel.Plan
    /// 一時ファイルの名前（旅ごとに同じ名前を上書きする）
    let name: String

    @Environment(\.dismiss) private var dismiss
    @ToastSender private var toasts

    private enum Phase: Equatable {
        case making(Double)
        case ready(URL)
        case failed
    }

    @State private var phase: Phase = .making(0)
    @State private var attempt = 0
    @State private var player: AVPlayer?
    @State private var loopObserver: NSObjectProtocol?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            VStack(spacing: JPSpace.m) {
                stage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                buttons
            }
            .padding(.horizontal, JPSpace.m)
            .padding(.bottom, JPSpace.m)
            .background(Color.black)
            .foregroundStyle(WebTheme.text)
            .overlay(alignment: .bottom) { ToastOverlay().padding(.bottom, 120) }
            .navigationTitle(L("動画にする", "Make a video"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCloseButton()
                        .accessibilityIdentifier("tripReel.close")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Text(L("15秒", "15 sec"))
                        .font(JPFont.number(JPTypeScale.caption, weight: .regular))
                        .foregroundStyle(WebTheme.text3)
                }
            }
            .task(id: attempt) { await make() }
            .onDisappear {
                stop()
                PhotoSaveCenter.shared.close(.reel)
            }
        }
    }

    // MARK: - 見本

    /// 9:16 の枠。作っている間は進み、できたら動画、失敗したら「もう一度」
    private var stage: some View {
        GeometryReader { geo in
            let width = min(geo.size.width, geo.size.height * 9 / 16)
            ZStack {
                Color(red: 0x0F / 255, green: 0x14 / 255, blue: 0x16 / 255)
                switch phase {
                case .making(let done):
                    making(done)
                case .ready:
                    StoryVideoSurface(player: player)
                        .accessibilityLabel(L("\(plan.title)の動画", "Video of \(plan.title)"))
                case .failed:
                    failure
                }
            }
            .frame(width: width, height: width * 16 / 9)
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityIdentifier("tripReel.stage")
    }

    private func making(_ done: Double) -> some View {
        VStack(spacing: JPSpace.s) {
            // 進みの帯（真鍮・暗い地の上）
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.14))
                Capsule().fill(WebTheme.accent).frame(width: 160 * max(0.02, min(1, done)))
            }
            .frame(width: 160, height: 4)
            Text(L("動画を作っています", "Making your video"))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(Int((done * 100).rounded()))%")
    }

    private var failure: some View {
        VStack(spacing: JPSpace.s) {
            Text(L("動画を作れませんでした", "Couldn't make the video"))
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text)
            Text(L("写真を読み込めなかったかもしれません", "Some photos may not have loaded"))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
            Button {
                phase = .making(0)
                attempt += 1
            } label: {
                Text(L("もう一度", "Try again")).jpOutlineButton(.inline)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tripReel.retry")
        }
        .multilineTextAlignment(.center)
        .padding(JPSpace.l)
    }

    // MARK: - ボタン

    @ViewBuilder
    private var buttons: some View {
        let url: URL? = if case .ready(let made) = phase { made } else { nil }
        VStack(spacing: JPSpace.xs) {
            PhotoSaveNotice(.reel)
            Button {
                guard let url else { return }
                Task { await save(url) }
            } label: {
                Text(L("動画を保存", "Save video")).jpPillButton(.accent)
            }
            .buttonStyle(.plain)
            .disabled(url == nil || saving)
            .accessibilityIdentifier("tripReel.save")
            if let url {
                ShareLink(item: url, preview: SharePreview(plan.title)) {
                    Text(L("送る", "Send")).jpPillButton(.outline)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tripReel.share")
            } else {
                Text(L("送る", "Send")).jpPillButton(.outline)
                    .accessibilityHidden(true)
            }
        }
        // できるまでは薄くして押せない（形は先に出して、できたときに下が跳ねないようにする）
        .opacity(url == nil ? 0.35 : 1)
        .allowsHitTesting(url != nil)
    }

    // MARK: - 作る

    private func make() async {
        stop()
        var photos: [Data?] = []
        for shot in plan.shots {
            guard !Task.isCancelled else { return }
            photos.append(await TripBookCardRenderer.coverData(shot.url))
        }
        let plan = plan, name = name
        let job = Task.detached(priority: .userInitiated) { () -> URL? in
            try? await TripReelRenderer.render(plan, photos: photos, name: name) { done in
                Task { @MainActor in
                    if case .making = phase { phase = .making(done) }
                }
            }
        }
        let made = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
        guard !Task.isCancelled else { return }
        guard let made else {
            phase = .failed
            return
        }
        phase = .ready(made)
        play(made)
    }

    private func play(_ url: URL) {
        let made = AVPlayer(url: url)
        made.isMuted = true
        if let item = made.currentItem {
            loopObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                                  object: item, queue: .main) { _ in
                Task { @MainActor in
                    made.seek(to: .zero)
                    made.play()
                }
            }
        }
        player = made
        made.play()
    }

    private func stop() {
        player?.pause()
        player = nil
        if let loopObserver { NotificationCenter.default.removeObserver(loopObserver) }
        loopObserver = nil
    }

    private func save(_ url: URL) async {
        saving = true
        defer { saving = false }
        let outcome = await PhotoSaveCenter.shared.save([.video(url)], key: "reel", from: .reel)
        switch outcome {
        case .saved:
            toasts.show(L("動画を写真に保存しました", "Saved the video to Photos"))
        case .denied:
            break
        case .restricted:
            toasts.show(ComposeGuide.message(for: outcome), kind: .failure)
        case .failed:
            toasts.show(L("保存できませんでした。もう一度お試しください", "Couldn't save. Please try again."), kind: .failure,
                        actionTitle: L("もう一度", "Try again")) {
                Task { await save(url) }
            }
        }
    }
}
