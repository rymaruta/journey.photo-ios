import SwiftUI

/// 「誰に見せる？」のシート（ストーリー作成のかんたん版・owner 2026-10-02）。
///
/// 前は投稿画面の下に「フォロワーが見られます」の行と、スイッチ2つ（自分用に残す・返信を許可）が
/// 並んでいた。**それをここへ移した。** 値は投稿画面の状態そのもの（`audience`・`keepInArchive`・`allowReplies`）で、
/// このシートは新しい値を持たない。
///
/// **見せる相手は「フォロワー」か「親しい友達」のどちらか1つ**（2026-12-28・札 #1108。owner は 2026-11-09 に承認）。
/// 前（2026-10-02）はサーバーが範囲を受け取らなかったので、「フォロワーに届きます」の説明1行だけだった。
/// 毎回フォロワーから始まり、選んだ相手は覚えない（下書きを開いた回だけ、その下書きの相手に戻る）。
/// 親しい友達を選ぶと人数と「変更」が出て、`CloseFriendsView` へ進む（`StoryCloseFriendsRow`）。
///
/// 地は黒、行は共通の札（`JPCard`・v2 の surface-1）。トグルのオンは暗い真鍮（#796440）。
/// 写真の無いシートなので、主ボタン「完了」は accent-fill（#B8955A）に墨（owner の好み「白より真鍮」）。
struct StoryAudienceSheet: View {

    @Binding var audience: StoryAudience
    @ObservedObject var closeFriends: StoryCloseFriendsModel
    @Binding var allowReplies: Bool
    @Binding var keepInArchive: Bool
    /// 「撮影地の位置を付ける」（2026-10-18・投稿と同じ人ごとの覚え。書くのは作る画面）
    @Binding var attachesLocation: Bool
    /// 「24時間後も自分用に残す」の出し方（札 #541・2026-11-11 判断）。**紹介した写真だけ残さない**——
    /// 全部が紹介の1枚なら出さず、混ぜたときは出して「紹介した写真は残りません」と添える
    /// （人の写真の写しを棚に残さない。サーバーも紹介の1枚には `archive` を書かない・`storyPhotoShare.ts`）
    var keepToggle: StorySharedPhoto.KeepToggle = .shown(note: nil)
    /// 親しい友達の人数を読む（`clearing`: 前の人数を消してから）
    var loadCloseFriends: (_ clearing: Bool) async -> Void
    var onDone: () -> Void

    /// 親しい友達を選ぶ画面を積んでいる
    @State private var picking = false
    @State private var detent = Self.compact

    /// 開いたときの高さ。相手の札とスイッチの札が、送らずに見える高さ
    private static let compact = PresentationDetent.fraction(0.75)

    var body: some View {
        NavigationStack {
            ScrollView {
                content.viewTypeBoundary()
            }
            .safeAreaInset(edge: .bottom) {
                doneButton.viewTypeBoundary()
            }
            .background(WebTheme.background)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $picking) { CloseFriendsView() }
        }
        // シートを閉じても読み切る（`.task` だと取り消されて、0人かどうか分からないまま載せる所へ戻る）
        .onAppear { if audience == .closeFriends { Task { await loadCloseFriends(false) } } }
        .onChange(of: picking) { _, open in
            // 一覧は全部の高さで選ぶ。戻ったら元の高さにして、人数を読み直す
            detent = open ? .large : Self.compact
            if !open { Task { await loadCloseFriends(true) } }
        }
        .jpSheetDetents([Self.compact, .large], selection: $detent)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("誰に見せる？", "Who can see it?"))
                .font(JPFont.cardTitle)
                .foregroundStyle(WebTheme.text)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 24)
            audienceCard.viewTypeBoundary()
            optionsCard.viewTypeBoundary()
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 見せる相手（どちらか1つ・印は丸と点）
    private var audienceCard: some View {
        JPCard {
            option(.followers)
            JPCardDivider()
            option(.closeFriends)
            if audience == .closeFriends {
                JPCardDivider()
                StoryCloseFriendsRow(count: closeFriends.count,
                                     onRetry: { Task { await loadCloseFriends(true) } },
                                     onEdit: { picking = true })
            }
        }
    }

    private func option(_ value: StoryAudience) -> some View {
        JPRadioRow(title: value.label, detail: value.note, selected: audience == value) { audience = value }
            .accessibilityIdentifier("story.audience.\(value.rawValue)")
    }

    private var optionsCard: some View {
        // v2: 共通の札と入切の行（`JPCard`・`JPToggleRow`・軌道は暗い真鍮）。返信を切ったら何が起きるかを一行で
        // （v2 StoryComposer の「切ると、見る人に返信欄と ♡ が出ません」）
        JPCard {
            JPToggleRow(title: L("返信を受け取る", "Receive replies"),
                        detail: L("オフにすると、見る人に返信欄と ♡ が表示されません",
                                  "If off, viewers won't see the reply field or ♡"),
                        isOn: $allowReplies)
            JPCardDivider()
            // **ハイライトに入れられるのは残したものだけ**（`api-user/src/highlights.ts`）。
            // 既定は残す・最後に選んだ値を人ごとに覚える（2026-11-11 判断・`StoryArchivePreference`）。
            // 紹介した写真だけのときは出さない（`StorySharedPhoto.keepToggle`・札 #541）
            if case .shown(let note) = keepToggle {
                JPToggleRow(title: L("24時間後も自分用に残す", "Keep for me after 24 hours"),
                            detail: [L("ハイライトに追加できます", "You can add it to highlights"), note]
                                .compactMap { $0 }.joined(separator: L("。", ". ")),
                            isOn: $keepInArchive)
                JPCardDivider()
            }
            // 投稿の画面と同じ切り替え・同じ言葉（`UploadDetails`）。値も投稿と共有する
            JPToggleRow(title: UploadDetails.locationToggleTitle,
                        detail: StoryLocationText.toggleNote(attaches: attachesLocation),
                        isOn: $attachesLocation)
                .accessibilityIdentifier("story.attachLocation")
        }
    }

    private var doneButton: some View {
        Button(action: onDone) {
            Text(L("完了", "Done"))
                // 写真の無いシートの主ボタンは accent-fill に墨（owner の好み「白より真鍮」・v2 の 50）
                .jpPillButton(.main(onPhoto: false))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("story.audience.done")
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(WebTheme.background)
    }

    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = StoryAudienceSheet
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("content", D.type { (v: V) in v.content }),
            ("audienceCard", D.type { (v: V) in v.audienceCard }),
            ("optionsCard", D.type { (v: V) in v.optionsCard }),
            ("doneButton", D.type { (v: V) in v.doneButton }),
        ]
    }
}
