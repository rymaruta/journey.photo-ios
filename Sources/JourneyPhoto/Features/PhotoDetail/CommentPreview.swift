import SwiftUI

/// 写真を開いたところの「新しいコメント2件」（2026-12-11 owner 決定・札 #875 の 5・案の頁「使いづらい画面の案」の 5）。
///
/// 前はコメントが「この近くで撮られた写真」の格子の下にあり、読むには吹き出しを押して飛ぶか約2画面送っていた（今 1回）。
/// 説明のすぐ下に新しい2件を出し、開いてすぐ読めるようにする（案 0回）。全部は今のコメントの欄（下）にあり、
/// 「コメント N件をすべて見る」と行を押すとそこへ送る（全部を読むのは今と同じ 1回）。
///
/// **読み込みの途中で「0件」を出さない**（よく出る指摘）: 読み終えるまでは灰の骨組み、読めなかったら帯と「もう一度」。
/// 2件の決め方は画面を持たない `CommentPreview.stage` にまとめ、Linux の試験で見張る
enum CommentPreview {

    /// 出す件数（案の模型: 新しい2件）
    static let limit = 2
    /// 1件の本文を切る行数（案の模型: 長いコメントは2行で切る。全部は下の欄で読む）
    static let lineLimit = 2

    enum Stage: Equatable {
        /// 出さない（下書き・投稿の前のプレビュー）
        case hidden
        /// 読んでいる（灰の骨組み）
        case loading
        /// 読めなかった（帯と「もう一度」）
        case failed
        /// 0件（ログイン中だけ「最初のコメントを書いてみましょう」）
        case empty
        /// 新しい順の2件まで。`more` は「すべて見る」に出す総数（出した件数より多いときだけ。分からなければ nil）
        case items([PhotoComment], more: Int?)
    }

    /// - Parameters:
    ///   - acceptsComments: コメントを受け付ける写真か（下書きは受け付けない）
    ///   - loadedForShown: 読み終えたコメントが、いま出ている1枚のものか（`commentsPhotoId == current.id`）
    ///   - unavailable: 読めなかった
    ///   - visible: ブロックした人の分を落とした一覧（サーバーの新しい順）
    ///   - visibleCount: 見出しと同じ数（`CommentsHeading.visibleCount`）。分からなければ nil
    static func stage(acceptsComments: Bool, loadedForShown: Bool, unavailable: Bool,
                      visible: [PhotoComment], visibleCount: Int?) -> Stage {
        guard acceptsComments else { return .hidden }
        // 前の1枚のコメントを今の1枚に出さない・読めなかった回に「0件」と言わない
        if unavailable && visible.isEmpty { return .failed }
        guard loadedForShown || !visible.isEmpty else { return .loading }
        // 返信は畳む（大元のコメントだけ・相手の見つからない返信は大元として数える＝下の欄の並びと同じ）
        let roots = CommentThreads.thread(visible).filter { !$0.isReply }.map(\.comment)
        guard !roots.isEmpty else { return .empty }
        let shown = Array(roots.prefix(limit))
        let total = visibleCount ?? visible.count
        return .items(shown, more: total > shown.count ? total : nil)
    }

    /// 「コメント N件をすべて見る」
    static func seeAllLabel(_ count: Int) -> String {
        L("コメント \(count)件をすべて見る", count == 1 ? "View 1 comment" : "View all \(count) comments")
    }

    /// 0件のときの1行（押すとコメントの欄へ・ログイン中だけ）
    static var firstCommentPrompt: String { L("最初のコメントを書いてみましょう", "Be the first to comment") }

    /// 1件の読み上げ（名前、本文、時刻）
    static func spokenRow(_ comment: PhotoComment, age: String?) -> String {
        [comment.name, comment.text, age ?? ""].filter { !$0.isEmpty }.joined(separator: "、")
    }
}

/// 説明のすぐ下の「新しいコメント2件」（`CommentPreview`）。上に白 8% の線（案の模型）。
/// 行・「すべて見る」を押すと下のコメントの欄へ送る（`onOpen` に送り先のコメントの id・nil は欄の頭）
struct CommentPreviewBlock: View {

    let stage: CommentPreview.Stage
    /// ログイン中か（0件の「最初のコメントを書いてみましょう」はログイン中だけ・押すと下の欄に焦点）
    let signedIn: Bool
    /// 読み直している・投稿している間（「もう一度」を押せない）
    let isBusy: Bool
    let onOpen: (String?) -> Void
    let onWrite: () -> Void
    let onRetry: () -> Void

    var body: some View {
        switch stage {
        case .hidden:
            EmptyView()
        case .empty where !signedIn:
            // 未ログインの 0件は何も足さない（下の欄に「まだコメントはありません」とログインの入口がある）
            EmptyView()
        default:
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .padding(.top, JPSpace.s)
            .overlay(alignment: .top) {
                Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // 入れ物の道しるべが中の行・「すべて見る」の道しるべを上書きしないよう、中を残す入れ物にする
            // （2026-12-11 Mac の回 2367: 行が `photo.commentPreview.row` で見つからなかった）
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("photo.commentPreview")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch stage {
        case .hidden:
            EmptyView()
        case .loading:
            // 下の欄と同じコメントの形の灰（顔 32・2行の字。0.3 秒より早ければ出さない）
            JPLoadingState(kind: .comments)
        case .failed:
            JPStateBand(kind: .partial, title: L("コメントを読み込めませんでした", "Couldn't load comments"),
                        isBusy: isBusy, actionIdentifier: "photo.commentPreview.retry", action: onRetry)
        case .empty:
            Button(action: onWrite) {
                Text(CommentPreview.firstCommentPrompt)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
                    .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("photo.commentPreview.write")
        case .items(let comments, let more):
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                ForEach(comments) { comment in
                    row(comment)
                }
                if let more {
                    Button { onOpen(nil) } label: {
                        Text(CommentPreview.seeAllLabel(more))
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text3)
                            .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("photo.commentPreview.all")
                }
            }
        }
    }

    /// 1件: 太字の名前、本文（text-2）、時刻（12 の text-3）を1つの文に流し、2行で切る。押すとそのコメントへ
    private func row(_ comment: PhotoComment) -> some View {
        let age = RelativeTime.ago(comment.t)
        return Button { onOpen(comment.id) } label: {
            (Text(comment.name).font(JPFont.bodyEmphasis).foregroundStyle(comment.isFromDeletedUser ? WebTheme.text3 : WebTheme.foreground)
             + Text("  ")
             + Text(comment.text).font(JPFont.body).foregroundStyle(WebTheme.text2)
             + Text(age.map { "  " + $0 } ?? "").font(JPFont.caption).foregroundStyle(WebTheme.text3))
                .lineLimit(CommentPreview.lineLimit)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(CommentPreview.spokenRow(comment, age: age))
        .accessibilityIdentifier("photo.commentPreview.row")
    }
}
