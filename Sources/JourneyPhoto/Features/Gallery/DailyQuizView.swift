import SwiftUI

/// 今日の一問「この写真はどこ？」（Web の `/q` と同じ問題・`DailyQuiz`）。
///
/// 並び: 眉（今日の一問 · 日付）→ 写真 → 出典 → 問い → 4つの選択肢 → （答えたら）結果。
///
///  - **答える前から出典を出す**（CC の表示条件）。出典のファイル名に答えが出ることは
///    Web と同じく割り切った（`lib/utils/dailyQuiz.ts` の冒頭）
///  - **白地は「自分が選んだもの」**（板: 白＝位置と選択）。外したら自分の選択に赤の縁、
///    正解は真鍮の「✓ 正解」の字（真鍮＝合図）。真鍮の輪はフォーカスの印と紛れるので付けない
///  - 「行きたい」は結果に置かず、**ガイド（`OfficialSpotView`）で押す**——「行きたい」は
///    サーバーとの同期（未送信の控え・送信中）を持つ部品で、同じものを二度作らない
///  - 前面に戻ったときに日付が変わっていたら読み直す（夜に開いて朝に戻った）
///
/// **1.1.83 の案（2026-11-12 判断）**: 写真のある画面なので、答えの後の主ボタン「撮影スポットを見る」は白（板 05）、
/// 共有は線の副ボタン。答えた後は正解を白の塗り＋✓、外した自分の選択は danger の縁＋「あなた」（形でも示す）。
/// 選択肢は 52（押しやすさ・行の高さの段）。読み込み中は写真 4:3 と選択肢 4 本の骨格、失敗・まだ無いは状態の部品
struct DailyQuizView: View {

    /// ガイドの「この場所の写真」を引く公開写真（ホームから渡す）
    let photos: [Photo]
    /// `photos` を読めているか（`OfficialSpotView.photosKnown`）
    let photosKnown: Bool

    @EnvironmentObject private var environment: AppEnvironment
    @Environment(\.scenePhase) private var scenePhase

    private enum Load: Equatable {
        case loading
        case none(date: String)
        /// `offline` は通信が届かなかった回（`APIError.unreachable`）
        case failed(date: String, offline: Bool)
        case ready(DailyQuiz, chosen: String?)
    }

    /// 読めなかったときの2行目。2026-12-21 判断: 前はどんな失敗でも「通信が途切れたようです」と言っていた。
    /// 通信が届かなかった回だけそう言い、ほか（サーバーの失敗、応答が読めない）は時間をおく話をする
    nonisolated static func failureMessage(offline: Bool) -> String {
        offline ? L("通信が途切れたようです。電波の届く所で、もう一度お試しください",
                    "The connection dropped. Try again where you have a signal.")
                : L("時間をおいて、もう一度試してください", "Please try again in a little while.")
    }

    /// 失敗が通信の届かなかった回か
    nonisolated static func isOffline(_ error: Error) -> Bool {
        (error as? APIError) == .unreachable
    }

    @State private var load: Load = .loading
    /// 変わったら読み直す（再読み込み・日付が変わった）
    @State private var attempt = 0
    /// ガイドへ飛ぶための索引（答えのスポットを slug で引く）。取れなければ「ガイドを見る」を出さない
    @State private var spots: [OfficialSpot] = []
    /// この画面が見えているか。**ガイドを開いている間は日付が変わっても読み直さない**——結果の欄ごと
    /// 消すと、そこから開いたガイドが閉じる。戻ってきたとき（`onAppear`）に確かめる
    @State private var isShown = false

    private let answers = QuizAnswers()

    var body: some View {
        page
        .viewTypeBoundary()
        .background(WebTheme.background)
        .navigationTitle(L("今日の一問", "Today's question"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: attempt) { await fetch() }
        .task { await loadSpots() }
        .onAppear {
            isShown = true
            reloadIfDayChanged()
        }
        .onDisappear { isShown = false }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, isShown else { return }
            reloadIfDayChanged()
        }
    }

    /// 眉と問題の並び
    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(eyebrow: eyebrow)
                    .jpEyebrow()
                    .foregroundStyle(WebTheme.accent)
                    // 英字の眉は読み上げでは日本語で。**日付まで読む**（上書きで日付を落とさない）
                    .accessibilityLabel(eyebrowLabel)
                content.viewTypeBoundary()
                    .padding(.top, 12)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
    }

    /// 日付が変わっていたら読み直す。読み直す間は読み込み中に戻す（昨日の問題を押させない）
    private func reloadIfDayChanged() {
        guard shownDate != nil, DailyQuiz.today() != shownDate else { return }
        load = .loading
        attempt &+= 1
    }

    private var shownDate: String? {
        switch load {
        case .loading: return nil
        case .none(let date), .failed(let date, _): return date
        case .ready(let quiz, _): return quiz.date
        }
    }

    private var eyebrowLabel: String {
        let head = L("今日の一問", "Today's question")
        guard let date = shownDate else { return head }
        return "\(head) \(DailyQuiz.dottedDate(date))"
    }

    private var eyebrow: String {
        let head = L("今日の一問", "TODAY'S QUESTION")
        guard let date = shownDate else { return head }
        return "\(head)\u{2002}\(DailyQuiz.dottedDate(date))"
    }

    @ViewBuilder
    private var content: some View {
        switch load {
        case .loading:
            DailyQuizSkeleton()
        case .none:
            EmptyState(title: L("今日の一問はまだありません", "No question yet today"),
                       message: L("時間をおいて開き直してください。", "Please check back later."))
        case .failed(_, let offline):
            ErrorBanner(title: L("今日の一問を読み込めませんでした", "Couldn't load today's question"),
                        message: Self.failureMessage(offline: offline)) {
                load = .loading
                attempt &+= 1
            }
            .accessibilityIdentifier("quiz.failed")
        case .ready(let quiz, let chosen):
            quizBody(quiz, chosen: chosen).viewTypeBoundary()
        }
    }

    private func notice(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(WebTheme.muted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
            .padding(.horizontal, 24)
            .background(WebTheme.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private func quizBody(_ quiz: DailyQuiz, chosen: String?) -> some View {
        let answered = chosen != nil
        let correct = chosen == quiz.answer
        VStack(alignment: .leading, spacing: 0) {
            // 🔴 **4:3 の透明な枠に写真を重ねる**（`StoryPoster` と同じ形）。`RemoteImage` は
            // `.fill` で、枠より大きい寸法を申告する。そのまま `.aspectRatio(.fit)` を掛けると
            // 写真の寸法で並び全体が画面より広がり、問い・選択肢・出典が左右で見切れた
            // （2026-09-30・owner の実機の絵）
            Color.clear
                .aspectRatio(4.0 / 3.0, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay { RemoteImage(url: quiz.photo.url) }
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .accessibilityLabel(L("今日の一問の写真", "Photo for today's question"))
            // 作者・ライセンス（文面へ）・出典のページ（CC BY / BY-SA の表示条件）
            SpotImageCredit(photo: quiz.photo)
                .font(.caption)
                .foregroundStyle(WebTheme.muted2)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.top, 6)

            Text(L("この写真はどこ？", "Where is this?"))
                .font(JPFont.cardTitle)
                .foregroundStyle(WebTheme.foreground)
                .padding(.top, 20)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 8) {
                ForEach(quiz.choices) { choice in
                    choiceButton(choice, quiz: quiz, chosen: chosen).viewTypeBoundary()
                }
            }
            .padding(.top, 12)

            if answered {
                result(quiz, correct: correct).viewTypeBoundary()
                    .padding(.top, 24)
            }
        }
    }

    private func choiceButton(_ choice: DailyQuiz.Choice, quiz: DailyQuiz, chosen: String?) -> some View {
        let answered = chosen != nil
        let isAnswer = choice.spotId == quiz.answer
        let isChosen = choice.spotId == chosen
        let look = DailyQuizChoiceLook(answered: answered, isAnswer: isAnswer, isChosen: isChosen)
        return Button {
            guard !answered else { return }
            answers.save(choice.spotId, date: quiz.date)
            load = .ready(quiz, chosen: choice.spotId)
        } label: {
            HStack(spacing: 12) {
                Text(choice.name)
                    .font(.body.weight(isChosen || (answered && isAnswer) ? .semibold : .regular))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                switch look {
                case .answer:
                    // ✓ は飾り（読み上げは「正解」だけ）
                    Text("✓ " + L("正解", "ANSWER"))
                        .font(JPFont.mono(12, medium: true, relativeTo: .caption))
                        .accessibilityLabel(L("正解", "Answer"))
                case .wrongChoice:
                    Text(L("あなたの答え", "YOU"))
                        .font(JPFont.mono(12, medium: true, relativeTo: .caption))
                        .foregroundStyle(WebTheme.danger)
                        .accessibilityLabel(L("あなたの答え", "Your answer"))
                case .plain, .faded:
                    EmptyView()
                }
            }
            .foregroundStyle(look == .answer ? WebTheme.accentText : (look == .faded ? WebTheme.faint : WebTheme.foreground))
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: JPHeight.row, alignment: .leading)
            .background(look == .answer ? WebTheme.accentBackground : WebTheme.surface,
                        in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                if look == .wrongChoice {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(WebTheme.danger, lineWidth: 2)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        // `.disabled` にしない——押せないボタンは iOS が薄く描き、白地の選択と「✓ 正解」まで
        // 薄くなる（Web は薄くしない）。二度押しは上の `guard` と、ここの当たり判定で止める
        .allowsHitTesting(!answered)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func result(_ quiz: DailyQuiz, correct: Bool) -> some View {
        let answer = quiz.answerChoice
        let guideSpot = spots.first { $0.slug == answer.slug && !$0.isDraft }
        return VStack(alignment: .leading, spacing: 4) {
            Text(eyebrow: correct ? L("正解", "CORRECT") : L("残念", "NOT QUITE"))
                .jpEyebrow()
                .foregroundStyle(correct ? WebTheme.accent : WebTheme.muted2)
            Text(answer.name)
                .font(JPFont.rowTitle)
                .foregroundStyle(WebTheme.foreground)
            if let line = answer.regionLine {
                Text(line)
                    .font(.footnote)
                    .foregroundStyle(WebTheme.muted2)
            }
            HStack(spacing: 8) {
                if let guideSpot {
                    NavigationLink {
                        OfficialSpotView(spot: guideSpot, spots: spots, photos: photos, photosKnown: photosKnown)
                    } label: {
                        // 写真のある画面の主ボタンは白（板 05・2026-11-12 判断。前は真鍮の塗り）。
                        // 「共有」と横に並ぶので1行に収めて縮める（0.8 まで＝12pt。板の本文の最小）
                        Text(L("観光スポットを見る", "See the photo spot"))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .jpPillButton(.main(onPhoto: true))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("quiz.spot")
                }
                ShareLink(item: DailyQuiz.shareText(date: quiz.date, correct: correct, url: AppConfig.quizPageURL)) {
                    Text(Labels.Common.share)
                        .jpOutlineButton()
                }
                .accessibilityLabel(L("結果を共有", "Share the result"))
                .accessibilityIdentifier("quiz.share")
            }
            .padding(.top, 12)
            Text(L("明日また新しい写真が出ます。", "A new photo tomorrow."))
                .font(.footnote)
                .foregroundStyle(WebTheme.muted2)
                .padding(.top, 12)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WebTheme.surface, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
    }

    // MARK: - 読み込み

    private func fetch() async {
        let date = DailyQuiz.today()
        do {
            let result = try await environment.quiz.fetch(date: date)
            guard !Task.isCancelled else { return }
            switch result {
            case .none:
                load = .none(date: date)
            case .ready(let quiz):
                load = .ready(quiz, chosen: answers.chosen(for: quiz))
            }
        } catch {
            guard !Task.isCancelled else { return }
            load = .failed(date: date, offline: Self.isOffline(error))
        }
    }

    private func loadSpots() async {
        guard spots.isEmpty else { return }
        let fetched = try? await environment.spots.fetchIndex()
        guard !Task.isCancelled, let fetched else { return }
        spots = fetched
    }
}

/// 選択肢の見え方（答える前・答えた後の正解・外した自分の選択・ほか）。**色だけで分けない**——正解は白の塗り＋✓、
/// 外した選択は danger の縁＋「あなた」の字（2026-11-12 判断・案「今日の一問」）
enum DailyQuizChoiceLook: Equatable {
    /// 答える前
    case plain
    /// 答えた後の正解（白の塗り＋✓ 正解）。自分が当てたときもこれ
    case answer
    /// 外した自分の選択（danger の縁＋「あなた」）
    case wrongChoice
    /// 答えた後の、選ばなかった誤り（薄く）
    case faded

    init(answered: Bool, isAnswer: Bool, isChosen: Bool) {
        if !answered { self = .plain } else if isAnswer { self = .answer } else if isChosen { self = .wrongChoice } else { self = .faded }
    }
}

/// 今日の一問の読み込み中（写真 4:3 と選択肢 4 本の骨格・2026-11-12 判断。前は灰の枠と字だけ）。
/// 0.3 秒より早く読めたら出さない・光は流さない・読み上げは「読み込み中」1つ（`JPLoadingState` と同じ決まり）
struct DailyQuizSkeleton: View {
    @State private var revealed = false

    var body: some View {
        let bone = WebTheme.surface4
        VStack(alignment: .leading, spacing: 12) {
            if revealed {
                RoundedRectangle(cornerRadius: 16)
                    .fill(bone)
                    .aspectRatio(4.0 / 3.0, contentMode: .fit)
                RoundedRectangle(cornerRadius: JPRadius.xs)
                    .fill(bone)
                    .frame(width: 160, height: 20)
                    .padding(.top, 8)
                VStack(spacing: 8) {
                    ForEach(0..<4, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 12).fill(bone).frame(height: JPHeight.row)
                    }
                }
            } else {
                Color.clear.frame(height: 1)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("読み込み中", "Loading"))
        .accessibilityIdentifier("quiz.loading")
        .task {
            try? await Task.sleep(for: JPLoadingState.revealDelay)
            revealed = true
        }
    }
}

extension DailyQuizView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = DailyQuizView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("page", D.type { (v: V) in v.page }),
            ("content", D.type { (v: V) in v.content }),
            ("notice", D.type { (v: V, a: String) in v.notice(a) }),
            ("quizBody", D.type { (v: V, a: DailyQuiz, b: String?) in v.quizBody(a, chosen: b) }),
            ("choiceButton", D.type { (v: V, a: DailyQuiz.Choice, b: DailyQuiz, c: String?) in v.choiceButton(a, quiz: b, chosen: c) }),
            ("result", D.type { (v: V, a: DailyQuiz, b: Bool) in v.result(a, correct: b) }),
        ]
    }
}
