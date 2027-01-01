import SwiftUI
import UIKit

/// 写真の並べ替え（2026-12-30 owner。決まりは `PhotoArrange`）。`NavigationStack` のシートの中に置く。
/// 送れなかったら、並べた順のまま知らせと「もう一度」を出す
struct PhotoArrangeView: View {

    @State private var arrange: PhotoArrange
    /// 保存できた写真（新しい値つき）
    private let onSaved: ([Photo]) -> Void
    /// 複数枚の投稿の写真（プロフィールの並びだけ印を付ける）
    private let multiple: Set<String>

    @EnvironmentObject private var environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isSaving = false
    @State private var failure: String?
    @State private var showLeaveConfirm = false

    init(arrange: PhotoArrange, onSaved: @escaping ([Photo]) -> Void) {
        _arrange = State(initialValue: arrange)
        self.onSaved = onSaved
        multiple = arrange.kind == .profile ? PhotoGroups.multiPhotoIds(arrange.photos + arrange.pinned) : []
    }

    private var leave: UnsavedLeave {
        .decide(hasChanges: !arrange.changes.isEmpty, isSaving: isSaving)
    }

    var body: some View {
        VStack(spacing: 0) {
            guide
            notice
            #if os(iOS)
            ArrangeGrid(photos: arrange.photos, multiple: multiple) { arrange.move($0, to: $1) }
                .disabled(isSaving)
                .ignoresSafeArea(edges: .bottom)
            #endif
        }
        .viewTypeBoundary()
        .webScreen()
        .navigationTitle(arrange.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { closeButton }
            ToolbarItem(placement: .confirmationAction) { doneButton }
        }
        .unsavedCloseGuard(leave, isPresented: $showLeaveConfirm,
                           title: L("並び順を保存しますか？", "Save the new order?"),
                           saveTitle: L("保存して閉じる", "Save and close"),
                           discardTitle: L("保存せずに閉じる", "Close without saving"),
                           message: L("保存せずに閉じると、前の順のままです。", "If you close without saving, the order stays as it was."),
                           onSave: { save() }, onDiscard: { dismiss() })
    }

    /// アクセシビリティの大きな文字では、「元の順に戻す」を案内の下へ移す（横に並べると字が細く折れる）
    private var guide: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: JPSpace.s) {
                Text(arrange.hint)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.isAccessibilitySize { resetButton.viewTypeBoundary() }
            }
            if typeSize.isAccessibilitySize { resetButton.viewTypeBoundary() }
        }
        .padding(.horizontal, JPSpace.gutter)
        .frame(minHeight: WebTheme.minTapTarget)
        .padding(.vertical, JPSpace.xs)
    }

    @ViewBuilder
    private var resetButton: some View {
        if arrange.kind == .profile {
            Button { arrange.reset() } label: {
                Text(L("元の順に戻す", "Reset order"))
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(arrange.canReset ? WebTheme.accent : WebTheme.faint)
                    .webTappable()
            }
            .buttonStyle(.plain)
            .disabled(!arrange.canReset || isSaving)
            .accessibilityIdentifier("photoArrange.reset")
        }
    }

    @ViewBuilder
    private var notice: some View {
        if let failure {
            HStack(spacing: JPSpace.s) {
                Text(failure)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                RetryButton(isBusy: isSaving, compact: true) { save() }
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.bottom, JPSpace.xs)
            .accessibilityIdentifier("photoArrange.failure")
        }
    }

    private var closeButton: some View {
        SheetCloseButton {
            if leave == .confirm { showLeaveConfirm = true } else { dismiss() }
        }
        .disabled(isSaving)
    }

    @ViewBuilder
    private var doneButton: some View {
        if isSaving {
            ProgressView().tint(WebTheme.accent).accessibilityLabel(L("保存しています", "Saving"))
        } else {
            Button(action: save) { Text(L("完了", "Done")).font(.body.weight(.semibold)) }
                .foregroundStyle(WebTheme.accent)
                .accessibilityIdentifier("photoArrange.done")
        }
    }

    private func save() {
        guard !isSaving else { return }
        let changes = arrange.changes
        guard !changes.isEmpty else { return dismiss() }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await environment.photos.saveOrder(arrange.kind, of: changes)
                onSaved(changes)
                dismiss()
            } catch {
                arrange.noteFailed(changes)
                let text = PhotoArrange.failure(error)
                failure = text
                UIAccessibility.post(notification: .announcement, argument: text)
            }
        }
    }

    /// 段ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = PhotoArrangeView
        typealias D = ViewTypeDepth
        return [("body", V.Body.self),
                ("guide", D.type { (v: V) in v.guide }),
                ("resetButton", D.type { (v: V) in v.resetButton }),
                ("notice", D.type { (v: V) in v.notice }),
                ("closeButton", D.type { (v: V) in v.closeButton }),
                ("doneButton", D.type { (v: V) in v.doneButton })]
    }
}

/// 格子の1枚。マスは同じ大きさのまま（動かしている間に並びが組み変わらない）、写真は切らずにマスの中へ収める。読み上げの「前へ」「後ろへ」「いちばん前へ」を足す
private struct ArrangeCell: View {
    let photo: Photo
    let multiple: Bool
    /// 何番目へ動かすかを、いまの番目から決める
    let onMove: (@escaping (Int) -> Int) -> Void

    var body: some View {
        Color.clear
            .overlay {
                MyPageGridCell(photo: photo, multiple: multiple)
                    .aspectRatio(CGFloat(photo.aspectRatio ?? 1), contentMode: .fit)
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(PhotoSpoken.label(photo, showsAuthor: false))
            .accessibilityValue(ProfileLine.gridState(pinned: false, draft: photo.published == false, multiple: multiple))
            .accessibilityAction(named: L("前へ", "Move earlier")) { onMove { $0 - 1 } }
            .accessibilityAction(named: L("後ろへ", "Move later")) { onMove { $0 + 1 } }
            .accessibilityAction(named: L("いちばん前へ", "Move to first")) { onMove { _ in 0 } }
            .accessibilityIdentifier("photoArrange.photo")
    }
}

#if os(iOS)
/// 長押しで持ち上げて動かす格子。`UICollectionView` を使うのは、見えるマスだけを作り、端まで運ぶと自分で送るため（千枚でも運べる）
private struct ArrangeGrid: UIViewRepresentable {
    let photos: [Photo]
    let multiple: Set<String>
    let onMove: (String, Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(grid: self) }

    func makeUIView(context: Context) -> UICollectionView {
        let coordinator = context.coordinator
        let view = UICollectionView(frame: .zero, collectionViewLayout: ArrangeLayout())
        view.backgroundColor = .clear
        view.alwaysBounceVertical = true
        view.dataSource = coordinator
        view.delegate = coordinator
        coordinator.view = view
        coordinator.hold.minimumPressDuration = 0.2
        coordinator.hold.addTarget(coordinator, action: #selector(Coordinator.held(_:)))
        view.addGestureRecognizer(coordinator.hold)
        return view
    }

    func updateUIView(_ view: UICollectionView, context: Context) {
        let coordinator = context.coordinator
        coordinator.grid = self
        // 送っている間は動かせない
        coordinator.hold.isEnabled = context.environment.isEnabled
        // 指で動かした順はもう同じ。違うのは「元の順に戻す」だけ
        guard coordinator.order.map(\.id) != photos.map(\.id) else { return }
        coordinator.order = photos
        view.reloadData()
    }

    @MainActor final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate {
        var grid: ArrangeGrid
        /// いま格子に出ている順
        var order: [Photo]
        weak var view: UICollectionView?
        let hold = UILongPressGestureRecognizer()
        /// つかんだ所から写真の真ん中までのずれ（持ち上げた瞬間に写真が跳ねない）
        private var grip = CGPoint.zero
        private var hovered: IndexPath?
        private let lift = UIImpactFeedbackGenerator(style: .medium)
        private let step = UISelectionFeedbackGenerator()

        private lazy var cell = UICollectionView.CellRegistration<UICollectionViewCell, Photo> { [weak self] cell, _, photo in
            guard let self else { return }
            let multiple = self.grid.multiple.contains(photo.id)
            cell.contentConfiguration = UIHostingConfiguration {
                ArrangeCell(photo: photo, multiple: multiple) { [weak self] to in self?.move(photo.id, to: to) }
            }
            .margins(.all, 0)
        }

        init(grid: ArrangeGrid) {
            self.grid = grid
            order = grid.photos
            super.init()
            // `lazy` のままだと、最初のマスを作る途中で登録することになり UIKit が止める
            _ = cell
        }

        func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int { order.count }

        func collectionView(_ view: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
            view.dequeueConfiguredReusableCell(using: cell, for: path, item: order[path.item])
        }

        func collectionView(_ view: UICollectionView, canMoveItemAt path: IndexPath) -> Bool { true }

        func collectionView(_ view: UICollectionView, moveItemAt from: IndexPath, to: IndexPath) {
            let photo = order.remove(at: from.item)
            order.insert(photo, at: to.item)
            grid.onMove(photo.id, to.item)
        }

        /// 行き先のマスが替わるたびに、軽く震わせる
        func collectionView(_ view: UICollectionView, targetIndexPathForMoveOfItemFromOriginalIndexPath original: IndexPath,
                            atCurrentIndexPath current: IndexPath, toProposedIndexPath proposed: IndexPath) -> IndexPath {
            if proposed != hovered { step.selectionChanged() }
            hovered = proposed
            return proposed
        }

        @objc func held(_ press: UILongPressGestureRecognizer) {
            guard let view else { return }
            let point = press.location(in: view)
            switch press.state {
            case .began:
                guard let path = view.indexPathForItem(at: point), let center = view.cellForItem(at: path)?.center,
                      view.beginInteractiveMovementForItem(at: path) else { return }
                hovered = path
                grip = CGPoint(x: center.x - point.x, y: center.y - point.y)
                lift.impactOccurred()
            case .changed:
                view.updateInteractiveMovementTargetPosition(CGPoint(x: point.x + grip.x, y: point.y + grip.y))
            case .ended:
                view.endInteractiveMovement()
            default:
                view.cancelInteractiveMovement()
            }
        }

        /// 読み上げの操作から動かす。動いた先を言う
        private func move(_ id: String, to target: (Int) -> Int) {
            guard hold.isEnabled, let view, let from = order.firstIndex(where: { $0.id == id }) else { return }
            let to = min(max(target(from), 0), order.count - 1)
            if to != from {
                let photo = order.remove(at: from)
                order.insert(photo, at: to)
                view.moveItem(at: IndexPath(item: from, section: 0), to: IndexPath(item: to, section: 0))
                view.scrollToItem(at: IndexPath(item: to, section: 0), at: .centeredVertically, animated: false)
                grid.onMove(id, to)
            }
            UIAccessibility.post(notification: .announcement,
                                 argument: L("\(order.count)枚中\(to + 1)番目", "\(to + 1) of \(order.count)"))
        }
    }
}

/// 同じ大きさのマスの格子（`ProfileV2`）。動かしている写真は少し大きく見せる
private final class ArrangeLayout: UICollectionViewFlowLayout {

    override func prepare() {
        let gap = ProfileV2.gridSpacing, columns = CGFloat(ProfileV2.gridColumns)
        let side = max(1, (((collectionView?.bounds.width ?? 0) - gap * (columns - 1)) / columns).rounded(.down))
        let size = CGSize(width: side, height: (side / ProfileV2.gridAspect).rounded())
        if itemSize != size {
            itemSize = size
            minimumLineSpacing = gap
            minimumInteritemSpacing = gap
        }
        super.prepare()
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != collectionView?.bounds.width
    }

    override func layoutAttributesForInteractivelyMovingItem(at path: IndexPath,
                                                             withTargetPosition position: CGPoint) -> UICollectionViewLayoutAttributes {
        let moving = super.layoutAttributesForInteractivelyMovingItem(at: path, withTargetPosition: position)
        moving.transform = CGAffineTransform(scaleX: 1.08, y: 1.08)
        return moving
    }
}
#endif
