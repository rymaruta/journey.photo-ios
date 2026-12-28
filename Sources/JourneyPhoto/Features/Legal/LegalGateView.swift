import SwiftUI

/// 初回に一度だけ出す同意画面（板 LegalGate・2026-12-29）。
///
/// 上に写真の低い帯、その下の黒い地にロゴ、明朝の見出し、3つの体験、安心の札。規約とプライバシーのリンクと
/// 同意のボタンは下に留まる。**ふだんの大きさの iPhone では、送らなくても全部が1画面に入る**——写真の帯が残りの高さに
/// 合わせて縮む（`LegalGateLayout.heroHeight`）。小さい画面と大きな文字では送れて、続きがあることを下の端のぼかしで見せる。
///
/// 写真に字を重ねない（ロゴも写真の下）。規約のリンクは真鍮、主ボタンは白（写真のある画面・`JPPillStyle.main(onPhoto: true)`）
struct LegalGateView: View {

    @EnvironmentObject private var consent: LegalConsent
    @Environment(\.dynamicTypeSize) private var typeSize

    /// 上に敷く写真。**アプリに同梱した作例写真から選ぶ**（`LegalGateLayout.heroAsset`・2026-10-21 判断）。
    /// 前は公開一覧の控え（`PhotoSnapshotStore`）の先頭を借りていて、スーパーの袋入りのぶどうが
    /// いちばん大きく出た（run 609 の 01）。新しく入れた直後（控えが空）は黒のままだった。
    /// 同梱の写真なら、同意の前に通信せず、初めての起動でも必ず出る
    private let heroAsset = LegalGateLayout.heroAsset()
    /// 写真の下の中身の高さ（写真の帯の高さを決める）
    @State private var contentHeight: CGFloat = 0
    /// 終わりまで見えているか（下の端のぼかしを消す）。ぼかしは重ねるだけで並びを変えないので、描き直しは続かない
    @State private var reachedEnd = true

    var body: some View {
        GeometryReader { geo in
            // 見えている高さ（写真は時計の裏まで敷く。下に留まる段は安全域として引かれている）
            let visible = geo.size.height + geo.safeAreaInsets.top
            let hero = LegalGateLayout.heroHeight(visible: visible, content: contentHeight)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    heroImage(height: hero)
                    content
                        .padding(.horizontal, JPSpace.xl)
                        .padding(.vertical, LegalGateLayout.edge)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .onGeometryChange(for: Bool.self) { proxy in
                    LegalGateLayout.reachedEnd(bottom: proxy.frame(in: .scrollView).maxY,
                                               visible: proxy.bounds(of: .scrollView)?.height)
                } action: { reachedEnd = $0 }
            }
            .ignoresSafeArea(edges: .top)
            .overlay(alignment: .bottom) {
                if !reachedEnd { moreFade }
            }
        }
        .background(WebTheme.background, ignoresSafeAreaEdges: .all)
        .safeAreaInset(edge: .bottom, spacing: 0) { dock }
    }

    /// 写真の下の中身。大きな文字では注記とリンクもここに入れて送る（下に留めると、画面のほとんどを取る）
    private var content: some View {
        VStack(alignment: .leading, spacing: LegalGateLayout.gap) {
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                AppLogo()
                heading
            }
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                experience(L("行きたい場所を見つける", "Find where to go next"), detail: L("写真と地図から、次に行きたい観光スポットを探せます。", "Discover your next photo spot through photos and the map."), systemImage: "map")
                experience(L("写真と撮影情報を残す", "Keep the photo and how you shot it"), detail: L("作品だけでなく、カメラやレンズ、撮影地まで一緒に残せます。", "Keep the camera, lens and shooting location together with your work."), systemImage: "camera")
                experience(L("旅を、一冊にする", "Turn a journey into a book"), detail: L("旅の前から撮影後まで。写真を旅の記録としてまとめられます。", "From planning to the photos you bring home, keep the whole journey together."), systemImage: "book.closed")
            }
            safetyNote
            if typeSize.isAccessibilitySize {
                agreeNote
                links
            }
        }
    }

    private func heroImage(height: CGFloat) -> some View {
        Color.clear.frame(height: height).overlay {
            // 作例写真（CC0・表記の要らない実写真・`Tools/composition-examples/photo-sources.json`）。
            // 出典の表記の決まりは「構図の作例」と同じで、CC0 なので札は要らない
            Image(heroAsset).resizable().aspectRatio(contentMode: .fill)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }.clipped()
        // 上は時刻の帯を読ませる薄い暗がり、下は端だけ黒へ溶かす（写真の上に字は無い）
        .overlay {
            LinearGradient(stops: [.init(color: Color.black.opacity(0.45), location: 0),
                                   .init(color: Color.black.opacity(0), location: 0.5),
                                   .init(color: Color.black.opacity(0), location: 0.7),
                                   .init(color: Color.black, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .accessibilityHidden(true)
    }

    /// 続きがあることを見せる、下の端のぼかし
    private var moreFade: some View {
        LinearGradient(colors: [Color.black.opacity(0), Color.black], startPoint: .top, endPoint: .bottom)
            .frame(height: JPSpace.section)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            // 改行は「写真から、／次の旅が始まる。」に固定（2026-10-21・run 609 の 01 で「次の旅／が始まる。」と
            // 語の途中で折れていた）。字は一言（`Labels.Brand.tagline`）と同じ
            Text(Labels.Brand.taglineLines)
                .font(JPFont.display(32, relativeTo: .largeTitle)).foregroundStyle(WebTheme.text).accessibilityAddTraits(.isHeader).fixedSize(horizontal: false, vertical: true)
            Text(L("写真から旅が始まり、旅がまた写真になる。", "Let a photo start the journey — and the journey become your next photo."))
                .font(.subheadline).foregroundStyle(WebTheme.muted2).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func experience(_ title: String, detail: String, systemImage: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            // 板 v2: 36 の角丸の箱（シートの面・角 10）に白の線の絵。真鍮は規約のリンクに取っておく
            Image(systemName: systemImage).font(.system(size: 17)).foregroundStyle(WebTheme.foreground)
                .frame(width: LegalGateLayout.iconTile, height: LegalGateLayout.iconTile)
                .background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: JPRadius.s)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(JPFont.bodyEmphasis).foregroundStyle(WebTheme.text)
                Text(detail).font(JPFont.footnote).lineSpacing(LegalGateLayout.lineGap).foregroundStyle(WebTheme.text2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var safetyNote: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(L("安心して写真を楽しむために", "For a safe photo community"), systemImage: "shield")
                .font(.footnote.weight(.semibold)).foregroundStyle(WebTheme.accent)
            // 2026-11-25 判断（審査 1.2 の差し戻し・札 #604）: 「一切許さない」と「消す・止める」を先に、太い白の字で言う。
            // 前は「認めません」だけで、審査で「不適切な内容と嫌がらせを許さないと規約に明記して」と言われた
            Text(LegalGateText.zeroTolerance)
                .font(JPFont.footnote.weight(.semibold)).lineSpacing(LegalGateLayout.lineGap).foregroundStyle(WebTheme.text).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("legal.zeroTolerance")
            Text(LegalGateText.howToReport)
                .font(JPFont.footnote).lineSpacing(LegalGateLayout.lineGap).foregroundStyle(WebTheme.text2).fixedSize(horizontal: false, vertical: true)
        }.padding(14)
        // 板 v2 の札（surface-1・白 8% の縁・角 14）
        .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.m))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.m).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
    }

    /// 規約とプライバシーのリンク。押せる高さは**リンクごとに** 44pt（外の枠だけ高くしても、押せるのは文字の高さだけ）
    private var links: some View {
        HStack(spacing: JPSpace.l) {
            legalLink(L("利用規約", "Terms of Use"), LegalConsent.termsURL)
            legalLink(L("プライバシーポリシー", "Privacy Policy"), LegalConsent.privacyURL)
        }
        .font(JPFont.footnote)
        .foregroundStyle(WebTheme.accent)
    }

    private func legalLink(_ title: String, _ url: URL) -> some View {
        Link(destination: url) {
            Text(title).underline().frame(minHeight: WebTheme.minTapTarget).contentShape(Rectangle())
        }
    }

    /// 押すと何に同意するのかを、ボタンの上で言う（審査 1.2: 登録・ログインの前に規約へ同意させる・2026-11-25）
    private var agreeNote: some View {
        Text(LegalGateText.agreeNote)
            .font(JPFont.caption).foregroundStyle(WebTheme.text3).fixedSize(horizontal: false, vertical: true)
    }

    /// 下に留まる段（注記 → リンク → 同意のボタン）
    private var dock: some View {
        VStack(spacing: 0) {
            if !typeSize.isAccessibilitySize {
                agreeNote.multilineTextAlignment(.center)
                links
            }
            Button { consent.accept() } label: { Text(LegalGateText.agree).jpPillButton(LegalGateLayout.agreeStyle) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("legal.agree")
        }
        .padding(.horizontal, JPSpace.xl)
        .padding(.top, JPSpace.xs)
        .padding(.bottom, JPSpace.xs)
        .frame(maxWidth: .infinity)
        .background(WebTheme.background, ignoresSafeAreaEdges: .bottom)
    }
}

/// 同意の画面の決まり（板 LegalGate）。テストで見張る
enum LegalGateLayout {
    /// 写真の帯の高さ（板: 140、小さい画面 110）と、1画面に収めるために縮めてよい下限
    static let heroMax: CGFloat = 140
    static let heroScrolling: CGFloat = 110
    static let heroMin: CGFloat = 72
    /// 中身の上下の端、まとまりの間、字の行間。390×844 と 375×812 で送らずに入る値（字は 12 以上、当たりは 44 のまま）
    static let edge: CGFloat = 12
    static let gap: CGFloat = 14
    static let lineGap: CGFloat = 2

    /// 写真の帯の高さ。見えている高さから中身を引いた残りに合わせて `heroMin`〜`heroMax` で縮める（送らずに全部を見せる）。
    /// 下限でも入らない（小さい画面・大きな文字）ときは送れるので、縮めずに `heroScrolling`。まだ測れていない（0）ときは板の 140
    static func heroHeight(visible: CGFloat, content: CGFloat) -> CGFloat {
        guard visible > 0, content > 0 else { return heroMax }
        let rest = visible - content
        return rest < heroMin ? heroScrolling : min(heroMax, rest)
    }

    /// 中身の終わりが、見えている所に入っているか。測れないときは続きがあるとみなす
    nonisolated static func reachedEnd(bottom: CGFloat, visible: CGFloat?) -> Bool {
        guard let visible else { return false }
        return bottom <= visible + 1
    }

    /// 約束の印の箱（v2: 36・v1 は 44）。飾りなので押せない（44 の決まりの外）
    static let iconTile: CGFloat = 36
    /// 主ボタン: 写真のある画面なので白（CLAUDE.md）
    static let agreeStyle = JPPillStyle.main(onPhoto: true)

    /// 上に敷く写真の候補（2026-10-21 判断）。アプリに同梱した構図の作例写真（すべて CC0 の実写真・
    /// 出典は `Tools/composition-examples/photo-sources.json`）のうち、横長の帯に切っても旅の写真に
    /// 見えるもの: 新倉山浅間公園の忠霊塔と富士山・山あいの湖・防波堤の灯台と夕空・アタカマの塩湖。
    /// 八坂の塔（人の後ろ姿が大きく写る）は、いちばん大きな写真には使わない（確かめ役の見直し）
    static let heroAssets = ["composition-ai-rootRectangle", "composition-ai-ratio16x9", "composition-ai-thirds",
                             "composition-ai-phiGrid"]

    /// 開くたびに1枚（日ごとに替わる。同じ日は同じ写真・試験で決められるように日を渡せる）
    static func heroAsset(day: Date = Date(), calendar: Calendar = .current) -> String {
        let ordinal = calendar.ordinality(of: .day, in: .era, for: day) ?? 0
        return heroAssets[((ordinal % heroAssets.count) + heroAssets.count) % heroAssets.count]
    }
}

/// 同意の画面の言葉（2026-11-25・審査 1.2 の差し戻し・札 #604）。試験で見張る。
///
/// 審査の指摘: 「登録・ログインの前に利用規約（EULA）へ同意させ、規約に不適切な投稿と嫌がらせを一切許さないと書くこと」。
/// サイトの規約（`/terms` の 4 節の頭）と同じ中身を、ここでも短く言う
enum LegalGateText {
    /// 決まりの一言（太い白の字）
    static var zeroTolerance: String {
        L("不適切な投稿や、ほかの人へのいやがらせは一切許しません。違反した投稿は削除し、投稿した人の利用を止めます。",
          "We have zero tolerance for objectionable content and abusive users. Posts that break these rules are removed, and the people who posted them are banned.")
    }
    /// 通報とブロックの場所。
    /// 2026-12-10 判断（長い説明の移し先）: 撮影情報と撮影地の扱いはプライバシーポリシーの3節にあるので、ここでは言わない（下のリンクから読める）
    static var howToReport: String {
        L("写真、コメント、プロフィール、メッセージの「…」から、通報とブロックができます。",
          "You can report or block from the \u{2026} menu on any photo, comment, profile or message.")
    }
    /// 主ボタン（何に同意するかをボタンの字で言う）
    static var agree: String { L("利用規約に同意してはじめる", "Agree to the Terms and start") }
    /// ボタンの上の注記（審査 1.2: 押すと何に同意するかを、ボタンの前で言う）。
    /// 2026-12-10 判断（長い説明の移し先）: すぐ下のボタンの字の繰り返しと「ログインや登録の前に」を消し、一文にした
    static var agreeNote: String {
        L("押すと、利用規約とプライバシーポリシーに同意したことになります。",
          "By tapping below, you agree to the Terms of Use (EULA) and the Privacy Policy.")
    }
}
