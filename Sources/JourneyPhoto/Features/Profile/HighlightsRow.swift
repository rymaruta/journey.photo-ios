import SwiftUI

/// ストーリーハイライト（モック2-5）。マイページと人のページ（板 31）の丸い並び。
///
/// **読み直すのは `userId` が変わったときと、作った・直した・消したときだけ**（`.task(id:)`・`HighlightRevision`）。人のページは
/// フォローの状態で見えるものが変わるので、呼ぶ側が `.id(...)` に状態を含めて
/// 作り直す（`ProfileLine.highlightsKey`）。
///
/// **見られるのは本人とフォロワーだけ。** 追っていない人にはサーバーが
/// 0件を返すので、この行は**黙って消える**（「見られません」とは言わない
/// ——在ることも教えない、というサーバーの判断に画面を揃える）。
struct HighlightsRow: View {

    /// 誰のページか
    let userId: String
    /// 自分のページか。**新規と編集はここだけ**
    let isMine: Bool
    /// 列を出しているときだけ下に空ける間。0件で列を出さない間は、間も残さない（呼ぶ側の並びの間 0 と組む・マイページ）
    var bottomGap: CGFloat = 0

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore

    @State private var highlights: [Highlight] = []
    @State private var loaded = false
    @State private var showEditor = false
    /// 旅が終わったら出す「ハイライトにまとめる」の提案（自分のページだけ・板 43h・`StoryTripHighlight`）
    @State private var suggestion: StoryTripHighlight.Suggestion?
    /// 作った・直した・消した回数（プロフィールの編集の「ハイライトを作る」から戻ったときに列を出す）
    @ObservedObject private var revision = HighlightRevision.shared

    var body: some View {
        // **入れ物は必ず1つ置く。** 中身の有無で枝を分けて、それぞれに
        // `.task` を付けていたので、読み終わった瞬間に枝が入れ替わり
        // **同じ取得が2回**走っていた（無限にはならないが、開くたびに
        // 往復が1つ余る）。見張りは1本ずつ、が `getStories` の戒めと同じ。
        VStack(alignment: .leading, spacing: 8) {
            // **取れる前は何も出さない。** 空と「まだ読んでいない」を分ける
            // ——先に「まだありません」を出すと、読み終わった瞬間に入れ替わる
            if ProfileSections.showsHighlights(loaded: loaded, count: highlights.count) {
                VStack(alignment: .leading, spacing: 8) {
                    header
                    circles
                }
                .padding(.bottom, bottomGap)
                // 列が出ていれば見出しは列にある
                suggestionCard(showsEyebrow: false)
            } else {
                VStack(spacing: 0) {
                    // 読み終わる前も中身を1つ置き、`.task` を必ず走らせる（StoriesRow の 1.1.5 と同じ守り・2026-10-16）
                    StoriesRow.loadingAnchor
                    suggestionCard(showsEyebrow: true)
                }
            }
        }
        // 人が替わったとき・作った／直した／消したとき（`HighlightRevision`）に読み直す
        .task(id: "\(userId)#\(revision.value)") { await load() }
        // 閉じたあとの読み直しは `HighlightRevision`（保存・削除で上がる）に任せる（閉じたときにもう一度読まない）
        .sheet(isPresented: $showEditor) {
            HighlightEditorView(existing: nil)
        }
    }

    /// 旅のストーリーをまとめる提案（自分のページで、見つかったときだけ・板 43h）
    @ViewBuilder
    private func suggestionCard(showsEyebrow: Bool) -> some View {
        if let suggestion {
            HighlightSuggestionCard(suggestion: suggestion, showsEyebrow: showsEyebrow,
                                    onDone: { closeSuggestion(suggestion, made: true) },
                                    onLater: { closeSuggestion(suggestion, made: false) })
                .padding(.horizontal, ProfileV2.gutter)
                .padding(.bottom, bottomGap)
        }
    }

    private var header: some View {
        HStack(spacing: JPSpace.s) {
            // 2026-11-14 判断（前回の点検の残り・板 デザインシステム 06「段の見出しは眉ラベル（真鍮、黒地の上）と
            // 消える線＋右に『すべて見る ›』」）: すぐ上の「旅の記録」と同じ眉ラベルにそろえる。
            // 前は 13pt semibold の text-2（板 v2 MyPage）で、隣の段と見出しの形が割れていた
            JPEyebrowLine(L("ストーリーハイライト", "STORY HIGHLIGHTS"),
                          spoken: L("ストーリーハイライト", "Story highlights"))
            // **すべて見るは、2つ以上あるときだけ。** 1つしかない画面で
            // 「すべて見る」を押すと同じものがもう一度出るだけになる
            if highlights.count > 1 {
                NavigationLink {
                    HighlightsListView(userId: userId, isMine: isMine)
                } label: {
                    HStack(spacing: 4) {
                        Text(L("すべて見る", "See all"))
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    // 押せる高さは 44pt。並びの高さは 28pt のまま（上下 8pt ずつはみ出す）
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .padding(.vertical, -8)
                }
            }
        }
        .padding(.horizontal, ProfileV2.gutter)
    }

    /// 板 v2: 丸 64（白 22% の 1pt の縁の内側 3pt に写真）・間 14・名前 12 の text-2
    nonisolated static let ringSide: CGFloat = 64
    nonisolated static let ringSpacing: CGFloat = 14

    private var circles: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: Self.ringSpacing) {
                if isMine { newButton }
                ForEach(highlights) { highlight in
                    NavigationLink {
                        HighlightPlayerView(userId: userId, highlight: highlight, isMine: isMine)
                    } label: {
                        circle(highlight)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, ProfileV2.gutter)
        }
    }

    private var newButton: some View {
        Button {
            showEditor = true
        } label: {
            VStack(spacing: 6) {
                // 板 v2: 64pt の点線の丸（白 22%）
                Circle()
                    .strokeBorder(Color.white.opacity(0.22),
                                  style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .frame(width: Self.ringSide, height: Self.ringSide)
                    // 文字の大きさの設定に合わせる（既定で 20・`title3`。丸 64 に収まる）
                    .overlay(Image(systemName: "plus")
                        .font(.title3)
                        .foregroundStyle(Color.white))
                Text(L("新規", "New"))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text2)
                    .lineLimit(1)
            }
            .frame(width: Self.ringSide)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("ハイライトを作る", "Create a highlight"))
    }

    private func circle(_ highlight: Highlight) -> some View {
        VStack(spacing: 6) {
            // **表紙が無い輪がある。** 中のストーリーが全部消えた形
            // （アーカイブから外した）。丸ごと隠さず、絵だけ伏せる
            Group {
                if let url = highlight.coverURL {
                    // 表紙は原寸（1920px）のストーリーの写真。丸の大きさまで縮めて読む（2026-12-13・ストーリーの輪と同じ）
                    DownsampledRemoteImage(url: url, contentMode: .fill,
                                           assumedRatioLimit: StoryThumbnailSize.assumedRatioLimit,
                                           appearAnimation: .easeOut(duration: 0.15))
                } else if highlight.cover?.isVideo == true {
                    // 表紙が動画（絵として読めない）。空の輪（✦）と見分ける
                    Circle().fill(WebTheme.card)
                        .overlay(Image(systemName: "play.circle")
                            .foregroundStyle(WebTheme.faint))
                } else {
                    Circle().fill(WebTheme.card)
                        .overlay(Image(systemName: "sparkles")
                            .foregroundStyle(WebTheme.faint))
                }
            }
            // 板 v2: 64pt の枠（縁 1pt・白 22%）の内側 3pt に写真（56pt）
            .frame(width: Self.ringSide - 8, height: Self.ringSide - 8)
            .clipShape(Circle())
            .padding(4)
            .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: JPStroke.hairline))

            Text(highlight.displayTitle)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text2)
                .lineLimit(1)
        }
        .frame(width: Self.ringSide)
        .contentShape(Rectangle())
    }

    private func load() async {
        // **取れなかった回に、在るものを消さない。** 失敗は静かに飲む
        // （この行はページの飾りで、赤い1行を出すほどのものではない）
        // ⚠️ `if let x = try? await …` は構文検査（tree-sitter）が読めない。
        // 2文に割る（`Tools/verify.sh` の最初の関門）
        let list = try? await environment.highlights.list(userId: userId)
        if let list { highlights = list }
        loaded = true
        // 一覧が読めた回だけ探す（読めないと、もうまとめた旅をもう一度出しうる）
        if isMine, list != nil {
            let found = await StoryTripHighlightFinder.find(userId: userId, highlights: highlights, environment: environment)
            // 人が替わった・読み直しが始まった回の答えは使わない
            guard !Task.isCancelled else { return }
            suggestion = found
        }
    }

    /// 断った・まとめた束は、もう出さない。まとめた回は列を読み直して、できた輪を出す
    private func closeSuggestion(_ item: StoryTripHighlight.Suggestion, made: Bool) {
        StoryTripHighlightStore().close(item.storyIds, userId: userId)
        withAnimation(.easeOut(duration: 0.2)) { suggestion = nil }
        if made { HighlightRevision.shared.bump() }
    }
}

/// ハイライトを作った・直した・消した回数（`HighlightEditorView` が上げる）。プロフィールの列（`HighlightsRow`）が見張って読み直す。
/// 2026-12-02（札 #794）: マイページの列は0件の間は出さず、1件目はプロフィールの編集から作るので、戻ったときに列が出るように
@MainActor
final class HighlightRevision: ObservableObject {
    static let shared = HighlightRevision()
    @Published private(set) var value = 0

    func bump() { value += 1 }
}

/// プロフィールの編集の「ストーリーハイライト」の節（2026-12-02・札 #794・マイページ案 A）。
/// マイページのハイライトの列は0件の間は出さないので、**1件目はここから作る**（名前の段の「編集」→ この行）。
/// 1件以上あるときも同じ行を出す（マイページの列の「新規」と同じ行き先）
struct HighlightCreateSection: View {

    @State private var showEditor = false

    var body: some View {
        Section {
            Button { showEditor = true } label: {
                HStack(spacing: JPSpace.s) {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 18))
                        .foregroundStyle(WebTheme.accent)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(HighlightCreateSection.title)
                            .font(JPFont.body)
                            .foregroundStyle(WebTheme.text)
                        Text(HighlightCreateSection.detail)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WebTheme.text3)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: JPHeight.tallRow)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("profileEdit.highlight")
            // シートは行に付ける（一覧の節そのものには付けない）
            .sheet(isPresented: $showEditor) {
                HighlightEditorView(existing: nil)
            }
            .listRowInsets(EdgeInsets(top: 0, leading: ProfileV2.gutter, bottom: 0, trailing: ProfileV2.gutter))
        } header: {
            Text(L("ストーリーハイライト", "Story highlights"))
        }
        .listRowBackground(Color.clear)
    }

    nonisolated static var title: String { L("ハイライトを作る", "Create a highlight") }
    nonisolated static var detail: String {
        L("残したストーリーをまとめて、マイページに並べます", "Keep stories together on your profile")
    }
}
