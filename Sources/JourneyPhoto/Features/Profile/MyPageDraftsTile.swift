import SwiftUI
import UIKit

/// マイページの写真の格子の先頭の「下書き」の枠（2026-10-29・#400 の入口に、2026-10-30・#408 で長押しを足した）。
///
/// - **押す**: 下書きの一覧を積む（`onShowList`。積む口は格子の外の `navigationDestination`——
///   遅延の格子の中に置くと効かないことがある）
/// - **長押し（深く押す）**: 浮く絵は最新の下書きの縮図と題・種類・枚数・日時（一覧の長押しと同じ `DraftPreviewCard`）。
///   メニューは「続きから編集」「下書きの一覧を開く」「この下書きを削除」。2件以上なら「最近の下書き」に
///   最大5件（`DraftsTileMenu`）。開くのは一覧と同じ `TabRouter.openDraft`、読めない写真があれば同じ問い
///   （`DraftDialogs`）、消すのは同じ「元に戻す」つきの削除（`DraftDeleteUndo`・呼び手が持つ）
/// - **見た目**: ほかのマスと同じ 4:5 の中を上下に分け、上に最新の下書きの写真（暗くしない）、下の黒い地に
///   「下書き」と件数（2026-12-28 owner「写真に字を重ねない」。前は写真に黒 78% を敷いて字を重ねていた）
struct MyPageDraftsTile: View {
    /// バッジの件数（`DraftLibrary.shown`・呼び手が持つ。0 なら呼び手が枠ごと出さない）
    let count: Int
    /// 一覧と同じ並びの先頭から最大5件（`DraftLibrary.shown`）。**読むのは呼び手で、下書きが変わったときだけ**——
    /// 枠が画面に出るたび（格子をずらすたび）に読み直さない（2026-10-30 見直し #408・#398 のずらす速さ）
    let entries: [DraftLibrary.Entry]
    let onShowList: () -> Void
    let onOpen: (DraftLibrary.Entry) -> Void
    let onDelete: ([String]) -> Void

    @State private var confirmDelete: [String]?
    @State private var missingTarget: DraftLibrary.Entry?

    init(count: Int, entries: [DraftLibrary.Entry], onShowList: @escaping () -> Void,
         onOpen: @escaping (DraftLibrary.Entry) -> Void, onDelete: @escaping ([String]) -> Void) {
        self.count = count
        self.entries = entries
        self.onShowList = onShowList
        self.onOpen = onOpen
        self.onDelete = onDelete
    }

    private var menu: DraftsTileMenu { DraftsTileMenu(entries: entries) }
    private var now: Date { DraftLibrary.shared.now() }

    var body: some View {
        let latest = menu.latest
        Button(action: onShowList) { face(latest) }
            .buttonStyle(.plain)
            .contextMenu {
                menuItems
            } preview: {
                if let latest {
                    DraftPreviewCard(entry: latest, now: now)
                } else {
                    face(nil).frame(width: 160)
                }
            }
            .accessibilityLabel(accessibilityLabel(latest))
            .accessibilityHint(DraftsText.tileHint)
            // 開ける下書きがあるときだけ「続きから編集」「この下書きを削除」を付ける（空振りさせない・見直し #408）
            .modifier(LatestDraftActions(latest: latest, onContinue: open,
                                         onDelete: { confirmDelete = [$0.id] }))
            .accessibilityAction(named: DraftsText.openList) { onShowList() }
            .accessibilityIdentifier("mypage.drafts")
            .draftDialogs(confirmDelete: $confirmDelete, missingTarget: $missingTarget,
                          onOpen: onOpen, onDelete: onDelete)
    }

    /// 枠の見た目（縦 4:5・地は札の地に白 8% の縁）
    private func face(_ latest: DraftLibrary.Entry?) -> some View {
        Color.clear
            .aspectRatio(ProfileV2.gridAspect, contentMode: .fit)
            .background(WebTheme.card)
            .overlay {
                VStack(spacing: 0) {
                    Color.clear
                        .overlay {
                            if let latest {
                                DraftCover(url: latest.cover)
                            } else {
                                Image(systemName: "square.and.pencil")
                                    .font(.system(size: 22, weight: .light))
                                    .foregroundStyle(WebTheme.text2)
                            }
                        }
                        .clipped()
                    HStack(spacing: JPSpace.xxs) {
                        Text(DraftsText.title)
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        CountBadge(count: count).fixedSize()
                    }
                    .padding(.horizontal, JPSpace.xs)
                    .padding(.vertical, JPSpace.xs)
                    // 3列のマスに「下書き」と件数が並ぶ大きさまで
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
            }
            .clipped()
            .overlay(Rectangle().strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private var menuItems: some View {
        if let latest = menu.latest {
            Button { open(latest) } label: {
                Label(DraftsText.continueEditing, systemImage: "pencil")
            }
        }
        Button { onShowList() } label: {
            Label(DraftsText.openList, systemImage: "square.grid.3x3")
        }
        if let latest = menu.latest {
            // メニューは系統の部品なので系統の赤のまま（CLAUDE.md）
            Button(role: .destructive) { confirmDelete = [latest.id] } label: {
                Label(DraftsText.deleteThisDraft, systemImage: "trash")
            }
        }
        if !menu.recents.isEmpty {
            Section(DraftsText.recentSection) {
                ForEach(menu.recents) { entry in
                    Menu {
                        Button { open(entry) } label: {
                            Label(DraftsText.continueEditing, systemImage: "pencil")
                        }
                        Button(role: .destructive) { confirmDelete = [entry.id] } label: {
                            Label(DraftsText.deleteThisDraft, systemImage: "trash")
                        }
                    } label: {
                        // 題・副題（種類・枚数・日時）・印の順に並べる（系統のメニューが副題つきで出す形。
                        // `Label` の題の中に2行入れると副題が落ちた——run 766 の 107a2）
                        Text(DraftsText.title(entry))
                        Text(DraftsText.menuSubtitle(entry, now: now))
                        Image(systemName: entry.kind == .story ? "clock" : "photo")
                    }
                }
            }
        }
    }

    private func accessibilityLabel(_ latest: DraftLibrary.Entry?) -> String {
        let head = DraftsText.entryAccessibility(count)
        guard let latest else { return head }
        return "\(head)" + L("、", ", ") + DraftsText.accessibility(latest, now: now)
    }

    /// 開く（読めない写真があれば一覧と同じ問いを出す）
    private func open(_ entry: DraftLibrary.Entry) {
        switch DraftOpenRoute.route(entry) {
        case .askMissing: missingTarget = entry
        case .open: onOpen(entry)
        }
    }
}

/// 枠の読み上げの操作のうち、最新の下書きに効くもの（無ければ付けない）
private struct LatestDraftActions: ViewModifier {
    let latest: DraftLibrary.Entry?
    let onContinue: (DraftLibrary.Entry) -> Void
    let onDelete: (DraftLibrary.Entry) -> Void

    func body(content: Content) -> some View {
        if let latest {
            content
                .accessibilityAction(named: DraftsText.continueEditing) { onContinue(latest) }
                .accessibilityAction(named: DraftsText.deleteThisDraft) { onDelete(latest) }
        } else {
            content
        }
    }
}

/// 下書きが変わった（保存・削除・元に戻す `DraftLibrary.revision`）ことを呼び手に伝えるだけの見えない部品。
/// マイページ全体で `DraftLibrary` を見張ると大きな画面を毎回描き直すので、見張るのはこれだけ（#408）
struct DraftRevisionWatcher: View {
    @ObservedObject private var library = DraftLibrary.shared
    let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onChange(of: library.revision) { _, _ in onChange() }
            .accessibilityHidden(true)
    }
}
