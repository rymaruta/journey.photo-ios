import SwiftUI

/// 写真を開いたところの「新しいコメント2件」（2026-12-11 owner 決定・札 #875 の 5・案の頁「使いづらい画面の案」の 5）。
///
/// 前はコメントが「この近くで撮られた写真」の格子の下にあり、読むには吹き出しを押して飛ぶか約2画面送っていた（今 1回）。
/// 説明のすぐ下に新しい2件を出し、開いてすぐ読めるようにする（案 0回）。全部は今のコメントの欄（下）にあり、
/// 「コメント N件をすべて見る」と行を押すとそこへ送る（全部を読むのは今と同じ 1回）。
///
/// **読み込みの途中で「0件」を出さない**（よく出る指摘）: 読み終えるまでは行と同じ形の灰の骨組み、読めなかったら「—」
/// （「もう一度」の帯は下のコメントの欄の1つだけ。2026-12-11 確かめ役: 同じ失敗の帯を2つ並べない）。
/// 2件の決め方は画面を持たない `CommentPreview.stage` にまとめ、Linux の試験で見張る
enum CommentPreview {

    /// 出す件数（案の模型: 新しい2件）
    static let limit = 2
    /// 1件の本文を切る行数（案の模型: 長いコメントは2行で切る。全部は下の欄で読む）
    static let lineLimit = 2

    enum Stage: Equatable {
        /// 出さない（非公開の写真・投稿の前のプレビュー）
        case hidden
        /// 読んでいる（灰の骨組み）
        case loading
        /// 読めなかった（「—」だけ。読み直しは下のコメントの欄の帯）
        case failed
        /// 0件（ログイン中は「最初のコメントを書いてみましょう」、ログインしていなければ「まだコメントはありません」。
        /// どちらも同じ 44 の1行＝ログインの有無で高さを変えない）
        case empty
        /// 新しい順の2件まで。`more` は「すべて見る」に出す総数（出した件数より多いときだけ。分からなければ nil）
        case items([PhotoComment], more: Int?)
    }

    /// - Parameters:
    ///   - acceptsComments: コメントを受け付ける写真か（非公開の写真は受け付けない）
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
    /// 0件のときの1行（ログインしていない。下の欄と同じ言葉）
    static var noComments: String { L("まだコメントはありません", "No comments yet") }
    /// 読めなかったときの読み上げ（画面には「—」）
    static var failedLabel: String { L("コメントを読み込めませんでした", "Couldn't load comments") }
    /// 1行の高さ（押せる 44）。骨組みも同じ高さにする
    static let rowHeight: CGFloat = 44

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
    let onOpen: (String?) -> Void
    let onWrite: () -> Void

    var body: some View {
        switch stage {
        case .hidden:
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
            // 実際の行と同じ形と高さの灰（太い名前の短い棒と本文の棒・1行 44 を2つ）。読み終えて2件が来ても跳ねない
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                ForEach(0..<CommentPreview.limit, id: \.self) { index in
                    HStack(spacing: JPSpace.xs) {
                        RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.surface4).frame(width: 64, height: 14)
                        RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.surface4)
                            .frame(maxWidth: index == 0 ? 220 : 160).frame(height: 14)
                    }
                    .frame(maxWidth: .infinity, minHeight: CommentPreview.rowHeight, alignment: .leading)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("コメントを読み込んでいます", "Loading comments"))
        case .failed:
            Text("—")
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text3)
                .frame(maxWidth: .infinity, minHeight: CommentPreview.rowHeight, alignment: .leading)
                .accessibilityLabel(CommentPreview.failedLabel)
                .accessibilityIdentifier("photo.commentPreview.failed")
        case .empty where !signedIn:
            Text(CommentPreview.noComments)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text3)
                .frame(maxWidth: .infinity, minHeight: CommentPreview.rowHeight, alignment: .leading)
        case .empty:
            Button(action: onWrite) {
                Text(CommentPreview.firstCommentPrompt)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
                    .frame(maxWidth: .infinity, minHeight: CommentPreview.rowHeight, alignment: .leading)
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
                            .frame(maxWidth: .infinity, minHeight: CommentPreview.rowHeight, alignment: .leading)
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
                .frame(maxWidth: .infinity, minHeight: CommentPreview.rowHeight, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(CommentPreview.spokenRow(comment, age: age))
        .accessibilityIdentifier("photo.commentPreview.row")
    }
}
