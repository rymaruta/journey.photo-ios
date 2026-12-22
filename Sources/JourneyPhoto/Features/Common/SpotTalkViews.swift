import SwiftUI

// 「見どころを聞く」の部品（2026-12-22・模型 Mr3New と Mr3New2）。旅のいまの着いた所の案内と、観光スポットのページが使う。
// 読み手（`SpotTalkReader`）を見張るのはこの小さな部品だけ（1行進むたびに、画面全体を描き直さない）

/// 「見どころを聞く」のボタン。読んでいる間は同じ所が「止める」になる。
///
/// 出さない: 読める文が無い、アプリの言葉の声が端末に無い、VoiceOver が動いている
/// （声が重なる。同じ文は画面にあって、VoiceOver で読める）
struct SpotTalkButton: View {

    enum Look {
        /// 幅いっぱい（着いた所の案内）
        case pill
        /// 見出しの眉の行の右（観光スポットのページ。高さを増やさない）
        case heading
    }

    let owner: SpotTalkReader.Owner
    /// 読む本文。まだ無い・無い場所は nil
    let source: SpotBody?
    /// 本文を読み込んでいる（幅いっぱいの形だけ、同じ高さの灰を出す。あとから入って下のボタンを押し下げない）
    var loading = false
    let look: Look

    @ObservedObject private var reader = SpotTalkReader.shared
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if !reader.isChecked, !voiceOver, look == .pill, loading || source.map(SpotTalk.hasLines) == true {
            placeholder
        } else if reader.hasVoice, !voiceOver {
            if let source, SpotTalk.hasLines(source) {
                Button { reader.toggle(owner, lines: SpotTalk.lines(source)) } label: { face }
                    .buttonStyle(.plain)
                    // 画面を離れた、札が替わった、VoiceOver を入れた
                    .onDisappear { reader.stop(owner) }
                    .accessibilityLabel(talking ? Self.stopTitle : Self.title)
                    .accessibilityIdentifier("spot.talk")
            } else if loading, look == .pill {
                placeholder
            }
        }
    }

    private var placeholder: some View {
        Capsule().fill(WebTheme.surface4)
            .frame(height: JPHeight.secondaryButton)
            .accessibilityHidden(true)
    }

    private var talking: Bool { reader.now?.owner == owner }

    static var title: String { L("見どころを聞く", "Listen to highlights") }
    static var stopTitle: String { L("止める", "Stop") }

    /// 押すと何が起きるかを、字と絵で。黒い地の上なので真鍮
    @ViewBuilder
    private var face: some View {
        switch look {
        case .pill:
            Label(talking ? Self.stopTitle : Self.title, systemImage: symbol)
                .jpCapsuleFace(font: JPFont.bodyEmphasis, text: WebTheme.accent, fill: .clear, border: WebTheme.accent,
                               fullWidth: true, minHeight: JPHeight.secondaryButton, textInset: nil)
                .webTappable(width: false)
        case .heading:
            HStack(spacing: JPSpace.xxs) {
                Image(systemName: symbol)
                // 大きな文字では短く（眉の行からはみ出さない）
                Text(talking ? Self.stopTitle : typeSize.isAccessibilitySize ? L("聞く", "Listen") : Self.title)
            }
            .font(JPFont.footnote.weight(.semibold))
            .foregroundStyle(WebTheme.accent)
            .lineLimit(1)
            .fixedSize()
            .webTappable(alignment: .trailing)
        }
    }

    private var symbol: String { talking ? "stop.fill" : "speaker.wave.2" }
}

/// 読んでいる間だけ画面の下に出る帯: いま読んでいる文と「見どころ 2 / 4」。
/// ページを送ってボタンが見えなくなっても止められるよう、右にも「止める」を置く。画面の下の帯（`safeAreaInset`）に入れて使う
struct SpotTalkBand: View {
    /// この画面が読んでいる間だけ出す
    let screen: String

    @ObservedObject private var reader = SpotTalkReader.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let now = reader.now.flatMap { $0.owner.screen == screen ? $0 : nil }
        ZStack {
            if let now {
                card(now)
                    .staysAboveMiniPlayer()
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: now?.owner)
    }

    private func card(_ now: SpotTalkReader.Now) -> some View {
        HStack(spacing: JPSpace.xs) {
            VStack(alignment: .leading, spacing: 2) {
                Text(now.text)
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.foreground)
                    // 短い文と替わるたびに帯の高さが跳ねないよう、2行分は空けておく
                    .lineLimit(2...4)
                Text(SpotTalk.progress(now.number, of: now.total))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text2)
                if now.overMusic {
                    Text(L("流している曲は小さくなります", "Your music plays more quietly"))
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { reader.stop() } label: {
                Image(systemName: "stop.fill")
                    .font(.callout)
                    .foregroundStyle(WebTheme.foreground)
                    .webTappable()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(SpotTalkButton.stopTitle)
            .accessibilityIdentifier("spot.talk.stop")
        }
        .padding(.leading, JPSpace.m)
        .padding(.trailing, JPSpace.xs)
        .padding(.vertical, JPSpace.s)
        .jpGlass(in: RoundedRectangle(cornerRadius: JPRadius.l))
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal, JPSpace.m)
        .padding(.bottom, JPSpace.xs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("spot.talk.band")
    }
}

/// 「見どころを聞く」のある画面に付ける: 開いたら声があるかを調べ、アプリが裏に回ったら止める
/// （裏での再生は足していない。画面を離れたときは `SpotTalkButton` が止める）
struct SpotTalkScreen: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task { await SpotTalkReader.shared.prepare() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { SpotTalkReader.shared.stop() }
            }
    }
}
