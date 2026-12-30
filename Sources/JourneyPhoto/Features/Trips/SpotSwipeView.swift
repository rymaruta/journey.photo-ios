import SwiftUI

/// 撮影スポットを払う全画面（2026-11-11 owner の要望「撮影スポットを払う」の①・`SpotSwipe`）。
///
/// 入口はホームの上の札の1枚目（`HomeTopCardView`）。中身は旅行プランの作る流れと同じ
/// `TripPickerView`（右＝行きたい・左＝見送る・ボタン・読み上げの操作・ひとつ戻す）。
/// 変わるのは次の3つだけ:
///
///  - **未ログインでも開ける。** 払った「行きたい」は `WishlistSync` → `WishlistStore`（未ログインは端末の
///    共有の鍵・ログインした回にその人へ引き継いで次の同期で送る）。新しい置き場は作らない
///  - **足元**: 「行きたい n か所」と、未ログインは「地図で見る」（押すとログインの板 `SignInSheet`）、
///    ログイン中は「終わる」（この画面を閉じる。選んだ場所は「行きたい場所」に残る）
///  - **挟む札**: 5枚払って「行きたい」が1つ以上なら、山の中に1枚（`SpotSwipe.showsPause`）。
///    窓で止めない・左へ払えば続く・次は10枚あと。ログインの板を閉じたら、この画面のまま
///
/// 閉じるときに確かめは出さない（払った分は「行きたい」と `SpotSwipeProgress` に残り、次はホームの札から続き）。
struct SpotSwipeView: View {

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var wishlist: WishlistStore

    /// 札の山と決めごと（この画面が生きている間）
    @StateObject private var model = TripPickerModel()
    /// 開いた時点で、前に払った札の鍵（山から除く）。開いている間は変えない（山を作り直さない）
    @State private var baseSeen: Set<String>
    /// 挟んだ札を払って続けたときの枚数（次に挟むのは10枚あと）
    @State private var continuedAt: Int?
    @State private var signIn: SignInRequest?
    @Environment(\.dismiss) private var dismiss

    private let progress: SpotSwipeProgress

    init(progress: SpotSwipeProgress = SpotSwipeProgress()) {
        self.progress = progress
        _baseSeen = State(initialValue: progress.seen)
    }

    private var signedIn: Bool { auth.userId != nil }

    var body: some View {
        NavigationStack {
            TripPickerView(model: model, alsoExclude: baseSeen, pause: pause,
                           finishedLine: L("また開くと、続きから選べます。", "Open again later to keep swiping."),
                           countsWants: true)
                .webScreen()
                .navigationTitle(L("行きたい場所を探す", "Find places to go"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                }
                .safeAreaInset(edge: .bottom) { footer }
        }
        .sheet(item: $signIn) { request in
            SignInSheet(reason: request.reason, entry: request.entry)
        }
        // 全画面の上では、アプリの下の知らせ（`RootView`）が隠れるので、ここにも置く
        .sheetToasts(tabMoves: false, bottom: 140)
        .onAppear { progress.markStarted() }
        // 払った札を端末に残す（次に開いたとき、同じ札を出さない）。「ひとつ戻す」で戻した札は外す
        .onChange(of: model.decisions.map(\.spot.slug)) { old, new in
            if new.count > old.count {
                progress.addSeen(new.dropFirst(old.count).map { SavedSpotKey.official($0) })
            } else if let gone = old.last, new.count < old.count {
                progress.removeSeen(SavedSpotKey.official(gone))
            }
        }
        // 前に見た札を除いて山が空だった（全部見た）——最初から
        .onChange(of: model.restarted) { _, restarted in
            if restarted { progress.resetSeen() }
        }
    }

    /// 挟む札（出す回だけ）
    private var pause: TripPickerPause? {
        // ログイン中の札は「入れました」と言うので、入れられなかった場所は数えない
        let wants = signedIn ? model.wishedCount : model.picked.count
        guard SpotSwipe.showsPause(decisions: model.decisions.count, wants: wants, continuedAt: continuedAt) else {
            return nil
        }
        // 未ログインだけ、下に「ログインして見る」の文字のボタンを添える
        let login: (() -> Void)? = signedIn ? nil : { signInFromFooter() }
        return TripPickerPause(title: SpotSwipe.pauseTitle(wants: wants, signedIn: signedIn),
                               line: SpotSwipe.pauseLine(signedIn: signedIn),
                               actionTitle: SpotSwipe.actionTitle(signedIn: signedIn),
                               action: mainAction,
                               onContinue: { continuedAt = model.decisions.count },
                               // 未ログインは主ボタンが「新規登録して見る」。ログインは下の文字のボタン（札 #630）
                               secondaryTitle: signedIn ? nil : SpotSwipe.loginTitle,
                               secondaryAction: login)
    }

    /// 未ログインはログインの板を**登録の側**で（札 #630）、ログイン中はこの画面を閉じる（選んだ場所はもう「行きたい場所」に入っている）
    private func mainAction() {
        if signedIn {
            dismiss()
        } else {
            signIn = SignInRequest(reason: SpotSwipe.signUpReason, entry: .signUp)
        }
    }

    /// 足元の「地図で見る」（未ログイン）。ログインの側で開く
    private func signInFromFooter() {
        signIn = SignInRequest(reason: SpotSwipe.signInReason)
    }

    /// 足元: 「行きたい n か所」と「地図で見る」／「終わる」（黒地の上の文字ボタンなので真鍮）
    private var footer: some View {
        HStack(spacing: JPSpace.s) {
            Text(SpotSwipe.footerCount(wishlist.spotIds.count))
                .font(JPFont.footnote.monospacedDigit())
                .foregroundStyle(WebTheme.text2)
            Spacer(minLength: 0)
            // 足元の「地図で見る」は今までどおりログインの側（Web の `/swipe` の足元と同じ）。登録の側は挟む札の主ボタン
            Button(action: { signedIn ? mainAction() : signInFromFooter() }) {
                HStack(spacing: JPSpace.xxs) {
                    Text(SpotSwipe.footerAction(signedIn: signedIn))
                    // 「終わる」は先へ進むボタンではないので付けない
                    if !signedIn { Image(systemName: "chevron.right").accessibilityHidden(true) }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(WebTheme.accent)
                .frame(minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(auth.isResolving)
            .accessibilityIdentifier("spotSwipe.footerAction")
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, JPSpace.xs)
        .background(WebTheme.background)
    }
}
