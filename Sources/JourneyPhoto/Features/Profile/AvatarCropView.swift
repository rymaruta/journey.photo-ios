import SwiftUI
import PhotosUI
import UIKit

/// アイコンを自分の写真から選び、丸く切り抜く（#304・板 50b AvatarCrop・2026-10-18）。プロフィールの編集から積む画面。
///
/// - 上: 写真の上に丸。丸の外は黒 60% で沈める。**丸の縁は写真の上なので白**。指で動かす・2本指で大きさ
/// - 中: 決めたあとの出方（マイページ 56・写真の詳細 32・コメント 28）
/// - 下: あなたの写真（最近の10枚・全体に公開しているものだけ）と「端末の写真から」（いままでの「アイコンを変える」と同じ）
/// - 右上の「完了」はヘッダーの文字の操作＝真鍮（黒地の上）。決めたら編集へ戻り、保存で反映される（編集の約束どおり）
struct AvatarCropView: View {
    /// 候補の元（自分の写真）
    let photos: DMAttach.Load<Photo>
    /// 写真を読めなかったときの「もう一度」
    let onRetry: () -> Void
    /// 決めた: 切り抜いた JPEG と見本の絵
    let onDone: (Data, UIImage) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = AvatarCropModel()
    @State private var deviceItem: PhotosPickerItem?

    /// 丸の一辺（板 50b: 280）
    nonisolated static let circle: CGFloat = 280
    /// 写真の場所の高さ（板 50b: 340）
    nonisolated static let stageHeight: CGFloat = 340
    /// 丸の外を沈める輪の太さ（写真の場所の対角より大きければよい）
    nonisolated static let dimWidth: CGFloat = 1200
    /// 読んでいる間に残す前の写真の薄さ
    nonisolated static let waitingOpacity: Double = 0.35

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 5)

    private var candidates: [Photo] { CoverCandidates.avatar(photos.items ?? []) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                stage
                Text(L("指で動かす、2本指で大きさを合わせる", "Drag to move, Pinch to resize"))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .padding(.top, 8)
                previews
                    .padding(.top, 16)
                library
                    .padding(.top, 16)
            }
        }
        .webScreen()
        .navigationTitle(L("アイコンを選ぶ", "Choose avatar"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("完了", "Done")) { decide() }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(model.ready == nil ? WebTheme.muted2 : WebTheme.accent)
                    .disabled(model.ready == nil)
                    .accessibilityIdentifier("avatarCrop.done")
            }
        }
        .task(id: candidates.first?.id) {
            // 開いたときは最近の1枚目を丸に入れる（板 50b）。候補があとから届いても、もう選んでいれば変えない
            if model.selected == nil, let first = candidates.first { model.select(first) }
        }
        .onChange(of: deviceItem) { _, item in loadDevice(item) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("avatarCrop")
    }

    // MARK: 丸

    private var stage: some View {
        // 写真・沈める輪は重ね（overlay）に置く——丸より大きい写真を並びに置くと、行の幅が画面より広くなる
        WebTheme.card
            .frame(maxWidth: .infinity)
            .frame(height: Self.stageHeight)
            .overlay {
                if let image = model.image {
                    let base = AvatarCropMath.fillSize(image: image.size, side: Self.circle)
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: base.width * model.zoom, height: base.height * model.zoom)
                        .offset(x: model.offset.width, y: model.offset.height)
                        .opacity(model.ready == nil ? Self.waitingOpacity : 1)
                }
            }
            .overlay {
                // 丸の外を沈める（黒 60%）: 丸の外側だけを塗る太い輪（内側の縁がちょうど丸の縁）
                Circle()
                    .stroke(Color.black.opacity(0.6), lineWidth: Self.dimWidth)
                    .frame(width: Self.circle + Self.dimWidth, height: Self.circle + Self.dimWidth)
                    .allowsHitTesting(false)
            }
            .overlay {
                // 丸の縁は写真の上なので白
                Circle()
                    .strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5)
                    .frame(width: Self.circle, height: Self.circle)
                    .allowsHitTesting(false)
            }
            .clipped()
            .contentShape(Rectangle())
            .gesture(drag)
            .simultaneousGesture(pinch)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("丸く切り抜く範囲。指で動かし、2本指で大きさを合わせる",
                                  "The circle crop. Drag to move, pinch to resize."))
            // 読み込み中と失敗は、写真の所に出す（読み上げと「もう一度」のため、切り抜く範囲の要素の外に重ねる）
            .overlay { status }
    }

    @ViewBuilder
    private var status: some View {
        switch model.phase {
        case .loading:
            ProgressView()
                .tint(.white)
                .accessibilityLabel(L("写真を読み込んでいます", "Loading the photo"))
                .accessibilityIdentifier("avatarCrop.loading")
        case .failed:
            VStack(spacing: JPSpace.s) {
                JPFailureLine(message: L("写真を読み込めませんでした", "Couldn't load the photo"),
                              identifier: "avatarCrop.failed")
                RetryButton { model.retry() }
                    .accessibilityIdentifier("avatarCrop.retry")
            }
            .frame(maxWidth: Self.circle - JPSpace.xl)
        case .idle, .ready:
            EmptyView()
        }
    }

    private var drag: some Gesture {
        DragGesture()
            .onChanged { model.drag(by: $0.translation, side: Self.circle) }
            .onEnded { _ in model.endDrag() }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { model.magnify(by: $0.magnification, side: Self.circle) }
            .onEnded { _ in model.endMagnify() }
    }

    // MARK: 出方の見本

    private var previews: some View {
        HStack(alignment: .bottom, spacing: 28) {
            sample(56, L("マイページ", "Your page"))
            sample(32, L("写真の詳細", "Photo"))
            sample(28, L("コメント", "Comments"))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("決めたあとの出方", "How it will look"))
    }

    private func sample(_ side: CGFloat, _ label: String) -> some View {
        VStack(spacing: 6) {
            WebTheme.card
                .frame(width: side, height: side)
                .overlay {
                    if let image = model.image {
                        // 丸の中と同じ範囲を、小さな丸に描く
                        let scale = side / Self.circle
                        let base = AvatarCropMath.fillSize(image: image.size, side: Self.circle)
                        Image(uiImage: image)
                            .resizable()
                            .frame(width: base.width * model.zoom * scale, height: base.height * model.zoom * scale)
                            .offset(x: model.offset.width * scale, y: model.offset.height * scale)
                            .opacity(model.ready == nil ? Self.waitingOpacity : 1)
                    }
                }
                .clipShape(Circle())
            Text(label)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
        }
    }

    // MARK: あなたの写真

    private var library: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(eyebrow: L("あなたの写真", "Your photos"))
                    .jpEyebrow()
                    .foregroundStyle(WebTheme.accent)
                Spacer()
                PhotosPicker(selection: $deviceItem, matching: .images) {
                    Label(L("端末の写真から", "From your library"), systemImage: "photo.on.rectangle")
                        .font(JPFont.footnote)
                        // 端末から選んだ1枚を丸に入れている間は、こちらが選んでいる印（真鍮）
                        .foregroundStyle(model.selected == .device ? WebTheme.accent : WebTheme.text2)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(model.selected == .device ? .isSelected : [])
                .accessibilityIdentifier("avatarCrop.device")
            }
            choices.viewTypeBoundary()
        }
        .padding(.horizontal, ProfileV2.gutter)
        .padding(.top, 12)
        .padding(.bottom, 24)
        .overlay(alignment: .top) { Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline) }
    }

    /// 候補の並び。読めなかったのに「写真を投稿すると」と言わない
    @ViewBuilder
    private var choices: some View {
        switch photos {
        case .loading:
            LazyVGrid(columns: Self.columns, spacing: 6) {
                ForEach(0..<CoverCandidates.avatarCount, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 8).fill(WebTheme.surface4)
                        .aspectRatio(1, contentMode: .fit)
                }
            }
            .padding(4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("読み込み中", "Loading"))
        case .failed:
            ProfilePhotosFailedBand(identifier: "avatarCrop.library.retry", retry: onRetry)
        case .loaded:
            if candidates.isEmpty {
                Text(L("写真を投稿すると、ここから選べます。", "Post photos to pick from them here."))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
            } else {
                LazyVGrid(columns: Self.columns, spacing: 6) {
                    ForEach(Array(candidates.enumerated()), id: \.element.id) { index, photo in
                        let on = model.selected == .photo(photo.id)
                        Button { model.select(photo) } label: {
                            Color.clear
                                .aspectRatio(1, contentMode: .fit)
                                .overlay { RemoteImage(url: photo.gridImageURL) }
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                // 選んでいる1枚は真鍮の輪（黒地の上・2pt の黒の隙間）
                                .overlay(RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(on ? WebTheme.accent : .clear, lineWidth: 2)
                                    .padding(-4))
                                .frame(minHeight: WebTheme.minTapTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("\(index + 1)枚目の写真をアイコンにする", "Use photo \(index + 1) as your avatar"))
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityIdentifier("avatarCrop.photo.\(index)")
                    }
                }
                .padding(4)
            }
        }
    }

    // MARK: 端末の写真、決める

    private func loadDevice(_ item: PhotosPickerItem?) {
        guard let item else { return }
        // 同じ写真をもう一度選んでも届くように、受け取ったら空ける
        deviceItem = nil
        model.pick(.device) {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw ProfileImageFromPhoto.Failure.unreadable }
            return data
        }
    }

    private func decide() {
        guard let image = model.ready else { return }
        let data = AvatarCropMath.render(image, side: Self.circle, zoom: model.zoom, offset: model.offset)
        guard let preview = UIImage(data: data) else { return }
        onDone(data, preview)
        dismiss()
    }
}
