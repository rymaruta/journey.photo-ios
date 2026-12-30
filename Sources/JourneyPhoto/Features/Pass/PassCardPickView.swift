import SwiftUI

/// 乗車券（旧: 名刺の一枚。2026-10-17 owner が呼び名を「わたしの乗車券」に替えた）を選ぶ（板 PassCardPick）。すれちがった人の手元に、カードになって届く一枚。
///
/// - 選べるのは**全体に公開している自分の写真だけ**（公開範囲を絞った写真は相手の端末で引けない・
///   `PassExchange.isPublicCard`）。公開一覧（`photos.json`）に載っているものから選ぶ
/// - 上の見本は、相手に届くカードと同じ回る部品（`PassSpinCard` → `PassSpinTicket`）。指で回して裏も見られる。**番号は出さない**
///   （番号は受け取った側の帳の順で決まり、自分の側では決まらない・2026-10-16 判断）
/// - 主ボタンは白（写真のある画面の主ボタン・CLAUDE.md の owner の好み。板は真鍮の塗りだが owner の決まりを取った）
/// - **券面**（2026-10-17・Pro）: 見本の下に券面を選ぶ欄。Pro でない人にも見本は見せ、押すと Pro の案内（`PaywallView`）。
///   選んだ券面は設定（`PassSettings.faceStyle`）に保存し、電波で相手に届く。Pro をやめたら見本はマルス券に戻る
///   （選んだ値は残す・`PassTicketFaceStyle.own`）
struct PassCardPickView: View {

    @EnvironmentObject private var pass: PassStore
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var store: StoreService
    @Environment(\.tabMovesReachable) private var tabMovesReachable
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var photos: [Photo] = []
    @State private var isLoading = true
    /// 公開一覧を読めなかった（2026-10-21）。0枚とは分けて出し、読み直せるようにする
    @State private var loadFailed = false
    @State private var isRetrying = false
    /// 券面の「読めませんでした」の「もう一度試す」を押して、読み直している間（2026-12-12）
    @State private var profileRetrying = false
    @State private var selected: String?
    @State private var note = ""
    /// 乗車券の区間（2026-10-16 判断・owner「発・着を自分で決めたい」）
    @State private var originChoice: PassSettings.Origin = .home
    @State private var originText = ""
    @State private var destinationCustom = false
    @State private var destinationText = ""
    @State private var profile: UserProfile?
    /// 自分の**公開**プロフィールに `passFace` があるか（読めなければ nil・Pro マークの注記を出すかだけに使う）
    @State private var publicHasPassFace: Bool?
    @State private var didLoad = false
    /// 選んだ券面（Pro をやめても残す値・2026-10-17）
    @State private var faceChoice: PassTicketFaceStyle = .mars
    @State private var showPaywall = false
    @State private var deliveredAtPaywall = 0

    /// いま見本に出す券面（**Pro のときだけ**選んだ券面・ほかはマルス券）
    private var shownFace: PassTicketFaceStyle {
        PassTicketFaceStyle.own(chosen: faceChoice.rawValue, isPro: profile?.isPro)
    }

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 3)

    private var selectedPhoto: Photo? { photos.first { $0.id == selected } }

    private var previewFace: PassTicketFace {
        PassTicketFace(photo: selectedPhoto, kind: .plain, number: nil,
                       origin: PassTicket.previewOrigin(originChoice, text: originText, homePrefecture: pass.homePrefecture),
                       destination: PassTicket.previewDestination(custom: destinationCustom, text: destinationText),
                       name: profile?.name ?? L("あなた", "You"), distance: nil, date: nil,
                       count: PassTicket.countLabel(.plain, meetingCount: nil),
                       via: PassTicket.via(L("旅先", "your trip")), style: shownFace)
    }

    /// 見本の裏（相手に届く形・会ってから決まる区間と回数は「—」・`PassTicketBackFace.preview`）
    private var previewBack: PassTicketBackFace {
        PassTicketBackFace.preview(photoTitle: selectedPhoto?.displayTitle, note: note,
                                   name: profile?.name ?? L("あなた", "You"),
                                   origin: originChoice, homePrefecture: pass.homePrefecture, style: shownFace)
    }

    /// ひとことが長すぎる（字数か、電波に載る大きさ）
    private var noteTooLong: Bool { !textProblems.isEmpty }

    /// 書いた言葉の直す所（ひとこと → 発 → 着）
    private var textProblems: [String] {
        [PassExchange.noteProblem(note),
         originChoice == .custom ? PassExchange.labelProblem(originText) : nil,
         destinationCustom ? PassExchange.labelProblem(destinationText) : nil].compactMap { $0 }
    }

    /// 読めて、選べる写真が1枚も無い
    private var hasNoCard: Bool { PassCardLoad.isEmpty(loading: isLoading, failed: loadFailed, photos: photos) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                Text(L("すれちがった人に、乗車券になって届く写真です。いちばん好きな1枚を選んでください。いつでも変えられます。",
                       "This photo reaches the people you pass as your ticket. Pick your favorite \u{2014} you can change it any time."))
                    .font(.subheadline)
                    .lineSpacing(5)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                // 相手に届くきっぷ（束の画面と同じ回る部品 `PassSpinTicket`・同じ手つき・2026-10-16 owner の頼み）。
                // 区間の右・経由は会ってから決まるので、見本では「旅先」とする。番号は受け取った側の帳の順
                // なので出さない。日付・区間（km）・回数も会ってから決まるので、表・裏とも「—」（2026-10-17 マルス券）
                // **縮めない**（縮めると字が 12pt を割る・2026-10-16 の読み直し）。束の画面と同じ 300 幅で出す
                PassSpinCard(front: previewFace, back: previewBack,
                             spokenName: L("相手に届く乗車券", "the ticket others receive"), active: !showPaywall)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
                faceSection
                JPEyebrowLine(L("あなたの写真から選ぶ", "Choose from your photos"))
                grid
                // 選べる写真が無いと分かったら、保存する中身の欄を出さない（書いても残せない。主ボタンは `showsSaveBar`）
                if !hasNoCard {
                    noteField
                    routeSection
                }
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.emptyTop)
        }
        .scrollDismissesKeyboard(.interactively)
        // 2026-12-27: 主ボタンを画面の下に固定する。前は写真、ひとこと、区間のさらに下で、投稿が多い人ほど遠かった
        .safeAreaInset(edge: .bottom) {
            if PassCardLoad.showsSaveBar(selected: selected, hasPhotos: !photos.isEmpty) { saveBar.viewTypeBoundary() }
        }
        // 投稿して戻ったら、上がった写真を選べるようにする（`PostedPhotos` が公開の一覧に先に重ねる）
        .tabRouterHooks { tabRouter in
            Color.clear.onChange(of: tabRouter.postSheetsClosed) { _, _ in
                guard let me = auth.userId else { return }
                Task { await loadPhotos(me: me) }
            }
        }
        .webScreen()
        .navigationTitle(L("わたしの乗車券", "My ticket"))
        .navigationBarTitleDisplayMode(.inline)
        // 買えたら（サーバーが受け取ったら）プロフィールを読み直して、選んだ券面を使えるようにする
        .fullScreenCover(isPresented: $showPaywall, onDismiss: {
            if store.deliveredRevision != deliveredAtPaywall { Task { await reloadProfile() } }
        }) {
            PaywallView()
        }
        .task {
            guard !didLoad else { return }
            didLoad = true
            selected = pass.settings.cardPhotoId
            note = pass.settings.note
            originChoice = pass.settings.origin
            originText = pass.settings.originLabel ?? ""
            destinationCustom = pass.settings.destinationLabel != nil
            destinationText = pass.settings.destinationLabel ?? ""
            faceChoice = PassTicketFaceStyle.fromWire(pass.settings.faceStyle)
            await load()
        }
    }

    /// 押せないときは、訳をボタンの上に一行で出す（直す欄が画面の外にあることがある）
    private var saveBar: some View {
        let reason = PassCardLoad.blockedReason(selected: selected, hasPhotos: !photos.isEmpty, problems: textProblems)
        let blocked = selected == nil || noteTooLong
        return VStack(spacing: JPSpace.xs) {
            if let reason {
                Text(reason)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("pass.pick.blockedReason")
            }
            Button(action: save) {
                Text(L("この写真を乗車券にする", "Use this photo for my ticket")).jpPillButton(.main(onPhoto: true))
            }
            .buttonStyle(.plain)
            .disabled(blocked)
            .opacity(blocked ? 0.5 : 1)
            .accessibilityIdentifier("pass.pick.save")
        }
        .jpBottomBar()
    }

    private func load() async {
        defer { isLoading = false }
        guard let me = auth.userId else { return }
        let mine = try? await environment.profiles.myProfile()
        if let mine {
            profile = mine
            PassCoordinator.shared.noteHome(mine.homeLocation)
            // 印を外した Pro の人だけ、自分の公開プロフィールを読んで `passFace` があるかを見る（注記を出すか）
            if mine.isPro, mine.proMarkRemoved {
                let shown = try? await environment.profiles.publicProfile(userId: me)
                publicHasPassFace = shown.map { $0.passFaceFlag != nil }
            }
        }
        await loadPhotos(me: me)
    }

    /// 公開一覧から選べる写真を読む。**読めなかった回は0枚と言わず、選んだ写真も外さない**（`PassCardLoad.pick`）
    private func loadPhotos(me: String) async {
        let fetched = try? await environment.gallery.fetchPhotos()
        let outcome = PassCardLoad.pick(fetched: fetched, me: me, selected: selected, current: photos)
        photos = outcome.photos
        selected = outcome.selected
        loadFailed = outcome.failed
    }

    /// 「もう一度試す」。読み直している間は押せない
    private func retryPhotos() async {
        guard !isRetrying, let me = auth.userId else { return }
        isRetrying = true
        defer { isRetrying = false }
        await loadPhotos(me: me)
    }

    @ViewBuilder
    private var grid: some View {
        if isLoading {
            JPLoadingState(kind: .grid)
        } else if loadFailed {
            // 🔴 **読めなかったのを「公開している写真がありません」と言わない**（2026-10-21）。
            // 前に選んだ写真はそのまま（保存しても乗車券は変わらない）。読めた分があれば下に並べる
            ErrorBanner(title: L("写真を読み込めませんでした", "Couldn\u{2019}t load your photos"),
                        message: L("通信できる所で、もう一度お試しください。前に選んだ写真はそのままです",
                                   "Try again when you\u{2019}re online. Your chosen photo stays as it is."),
                        isBusy: isRetrying) { Task { await retryPhotos() } }
                .accessibilityIdentifier("pass.pick.loadFailed")
            if !photos.isEmpty { photoGrid }
        } else if photos.isEmpty {
            EmptyState(title: L("全体に公開している写真がありません", "No public photos yet"),
                       message: L("乗車券にできるのは、全体に公開している写真だけです。投稿すると、ここで選べます。",
                                  "Only photos shared with everyone can go on your ticket. Post one and pick it here."),
                       actionTitle: tabMovesReachable ? MyPageEmpty.postTitle : nil,
                       actionIdentifier: "pass.pick.post") { TabRouter.shared.openPost(.photo) }
        } else {
            photoGrid
        }
    }

    private var photoGrid: some View {
        LazyVGrid(columns: Self.columns, spacing: 3) {
            ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                let on = photo.id == selected
                Button { selected = photo.id } label: {
                    Color.clear
                        .aspectRatio(4.0 / 5.0, contentMode: .fit)
                        .overlay { RemoteImage(url: photo.gridImageURL, alignment: photo.gridAlignment) }
                        .clipped()
                        .overlay {
                            if on {
                                // 写真の上の真鍮は読めないので、**内側に黒の縁**を足して写真から切り離す
                                // （2026-10-16 の読み直し・件数バッジの黒い縁と同じ考え方）
                                ZStack {
                                    Rectangle().strokeBorder(WebTheme.accent, lineWidth: JPStroke.emphasis)
                                    Rectangle().strokeBorder(Color.black, lineWidth: JPStroke.hairline)
                                        .padding(JPStroke.emphasis)
                                }
                            }
                        }
                        .overlay(alignment: .topTrailing) {
                            if on {
                                // 選んだ印（真鍮の丸に墨のチェック・黒 2 の縁）。写真の上だが黒い縁で地から切り離す
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(WebTheme.accentText)
                                    .frame(width: 22, height: 22)
                                    .background(WebTheme.accent, in: Circle())
                                    .overlay(Circle().strokeBorder(Color.black, lineWidth: JPStroke.emphasis))
                                    .padding(6)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("写真 \(index + 1)\u{2002}\(photo.displayTitle)", "Photo \(index + 1)\u{2002}\(photo.displayTitle)"))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private var noteField: some View {
        VStack(alignment: .leading, spacing: 6) {
        JPField(L("裏に書くひとこと（\(PassExchange.noteLimit)字まで）", "A note on the back (up to \(PassExchange.noteLimit))")) {
            HStack {
                // 打っている途中では切らない（かな漢字の変換中に字数で切ると、変換が壊れる）。
                // 超えたら数を危険の色にして、主ボタンを押せなくする
                JPTextField(L("例: 霧の朝が好きです", "e.g. I love misty mornings"), text: $note)
                Text("\(note.count)/\(PassExchange.noteLimit)")
                    .font(JPFont.meta)
                    .foregroundStyle(PassExchange.noteProblem(note) == nil ? WebTheme.text3 : WebTheme.danger)
                    .accessibilityHidden(true)
            }
        }
            // 押せない訳を言う（字数の内でも、絵文字が多いと電波に載る大きさを超える）
            if let problem = PassExchange.noteProblem(note) {
                Text(problem)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("pass.pick.noteProblem")
            }
        }
    }

    /// 乗車券の区間（発・着）。**自分で書いた字は署名が無い**ので、受け取った側では「相手の端末から届いた文」の扱い
    /// （通報・伏せる）になる。「経由」の行は書いた字に関わらず、受け取った側の位置で自動
    private var routeSection: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            JPEyebrowLine(L("乗車券の区間", "Ticket route"))
            Text(L("発（どこから）", "From"))
                .font(.caption.weight(.medium))
                .foregroundStyle(WebTheme.muted2)
                .accessibilityAddTraits(.isHeader)
            JPCard {
                JPRadioRow(title: homeTitle, selected: originChoice == .home) { originChoice = .home }
                    .accessibilityIdentifier("pass.pick.origin.home")
                JPCardDivider()
                JPRadioRow(title: L("自分で書く", "Write my own"), selected: originChoice == .custom) { originChoice = .custom }
                    .accessibilityIdentifier("pass.pick.origin.custom")
                JPCardDivider()
                JPRadioRow(title: L("出さない（どこか発）", "Hide (shows \u{201C}Somewhere\u{201D})"), selected: originChoice == .hidden) {
                    originChoice = .hidden
                }
                .accessibilityIdentifier("pass.pick.origin.hidden")
            }
            if originChoice == .custom {
                labelField(L("出発地（\(PassExchange.labelLimit)字まで）", "From (up to \(PassExchange.labelLimit))"),
                           placeholder: L("例: 雪国", "e.g. Snow country"), text: $originText, id: "pass.pick.origin.text")
            }
            Text(L("着（旅先）", "To"))
                .font(.caption.weight(.medium))
                .foregroundStyle(WebTheme.muted2)
                .padding(.top, JPSpace.xxs)
                .accessibilityAddTraits(.isHeader)
            JPCard {
                JPRadioRow(title: L("すれちがった所（自動）", "Where we pass (automatic)"), selected: !destinationCustom) {
                    destinationCustom = false
                }
                .accessibilityIdentifier("pass.pick.destination.auto")
                JPCardDivider()
                JPRadioRow(title: L("自分で書く（旅先）", "Write my own"), selected: destinationCustom) { destinationCustom = true }
                    .accessibilityIdentifier("pass.pick.destination.custom")
            }
            if destinationCustom {
                labelField(L("行き先（\(PassExchange.labelLimit)字まで）", "To (up to \(PassExchange.labelLimit))"),
                           placeholder: L("例: 北陸ひとり旅", "e.g. Hokuriku"), text: $destinationText,
                           id: "pass.pick.destination.text")
            }
            // 2026-12-10 判断（長い説明の移し先・owner「過剰な説明は…移設したい」）: 署名が無いことと「経由」の入り方は
            // 使い方「すれちがい乗車券の使い方」（`/help/pass`）へ移した
            VStack(alignment: .leading, spacing: 0) {
                Text(L("書いた言葉は、そのまま相手に届きます。", "What you write reaches them as is."))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                MoreInfoLink(.help(page: "pass"))
            }
        }
    }

    /// 「居住地から（自動）」の行の名前（居住地が無ければそう言う）
    private var homeTitle: String {
        guard let pref = pass.homePrefecture else {
            return L("居住地から（未設定）", "From where I live (not set)")
        }
        return L("居住地から（\(PassTicket.shortPlace(pref))）", "From where I live (\(pref))")
    }

    private func labelField(_ title: String, placeholder: String, text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            JPField(title) {
                HStack {
                    // 打っている途中では切らない（ひとことと同じ）。超えたら数を危険の色にして訳を出す
                    JPTextField(placeholder, text: text)
                        .accessibilityIdentifier(id)
                    Text("\(text.wrappedValue.count)/\(PassExchange.labelLimit)")
                        .font(JPFont.meta)
                        .foregroundStyle(PassExchange.labelProblem(text.wrappedValue) == nil ? WebTheme.text3 : WebTheme.danger)
                        .accessibilityHidden(true)
                }
            }
            if let problem = PassExchange.labelProblem(text.wrappedValue) {
                Text(problem)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - 券面（Pro・2026-10-17）

    /// 券面を選ぶ欄（見本の下・横に並べる）。Pro でない人には見本を見せ、押すと Pro の案内
    private var faceSection: some View {
        let isPro = profile?.isPro == true
        return VStack(alignment: .leading, spacing: JPSpace.xs) {
            JPEyebrowLine(L("券面", "Ticket design"))
            if !isLoading, profile == nil {
                // 読めなかった: 鍵はかけず、押しても買う案内は開かない（`PassTicketFaceStyle.option` の .unknown）
                // 文が「もう一度お試しください」と言うので、その場で読み直せるボタンを隣に置く（2026-12-12）
                HStack(alignment: .center, spacing: JPSpace.s) {
                    Text(PassTicketFaceStyle.profileUnreadable)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    RetryButton(isBusy: profileRetrying, compact: true) {
                        guard !profileRetrying else { return }
                        profileRetrying = true
                        Task {
                            await reloadProfile()
                            profileRetrying = false
                        }
                    }
                }
                .accessibilityIdentifier("pass.pick.face.unreadable")
            } else {
            Text(isPro
                 ? L("選んだ券面で、すれちがった人の手元に届きます。", "Your ticket reaches people you pass in this design.")
                 : L("特別な券面は Pro で選べます。選ぶと、すれちがった人の手元にもその券面で届きます。",
                     "Special designs come with Pro. People you pass receive your ticket in that design."))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
            }
            if let notice = PassTicketFaceStyle.proMarkNotice(isPro: profile?.isPro,
                                                              markRemoved: profile?.proMarkRemoved ?? false,
                                                              publicHasPassFace: publicHasPassFace) {
                // 暫定（2026-10-17）: Pro マークを外すと公開プロフィールの Pro の印が落ち、相手にはマルス券で届く。
                // 黒い地の上の合図なので真鍮・12pt
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "info.circle")
                        .font(JPFont.caption.weight(.medium))
                        .accessibilityHidden(true)
                    Text(notice)
                        .font(JPFont.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(WebTheme.accent)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("pass.pick.face.markNotice")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: JPSpace.s) {
                    ForEach(PassTicketFaceStyle.pickerOrder) { style in
                        faceOption(style, isPro: profile?.isPro)
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 2)
            }
        }
    }

    private func faceOption(_ style: PassTicketFaceStyle, isPro: Bool?) -> some View {
        let state = PassTicketFaceStyle.option(style, isPro: isPro)
        let locked = state == .locked
        let on = style == shownFace
        return Button {
            switch state {
            case .open:
                faceChoice = style
            case .locked:
                deliveredAtPaywall = store.deliveredRevision
                showPaywall = true
            case .unknown:
                // Pro か分からない（読み込み中・読めなかった）: 何もしない。買う案内も開かない
                break
            }
        } label: {
            VStack(spacing: 6) {
                PassFaceSwatch(style: style)
                    .padding(3)
                    // 選んだ券面: 真鍮の 2pt の縁（黒い地の上）とチェック（色だけで伝えない）
                    .overlay {
                        RoundedRectangle(cornerRadius: 11)
                            .strokeBorder(on ? WebTheme.accent : WebTheme.border, lineWidth: on ? JPStroke.emphasis : JPStroke.hairline)
                    }
                    .overlay(alignment: .topTrailing) {
                        if on {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(WebTheme.accentText)
                                .frame(width: 20, height: 20)
                                .background(WebTheme.accent, in: Circle())
                                .overlay(Circle().strokeBorder(Color.black, lineWidth: JPStroke.emphasis))
                                .offset(x: 6, y: -6)
                                .accessibilityHidden(true)
                        } else if locked {
                            // 「PRO」の合図（真鍮・黒い地の上）
                            HStack(spacing: 2) {
                                Image(systemName: "lock.fill").font(.system(size: 9, weight: .semibold))
                                Text("PRO").font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(WebTheme.accent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.black, in: Capsule())
                            .offset(x: -6, y: 6)
                            .accessibilityHidden(true)
                        }
                    }
                Text(style.name)
                    .font(JPFont.caption)
                    .foregroundStyle(on ? WebTheme.text : WebTheme.text2)
                    .multilineTextAlignment(.center)
                    // 幅は見本の幅で決まっているので、アクセシビリティの大きさでは行を増やす（2026-10-21）
                    .lineLimit(typeSize.isAccessibilitySize ? 5 : 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: PassFaceSwatch.size.width + 12)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("券面 \(style.name)", "\(style.name) design"))
        .accessibilityValue(locked ? L("Pro で選べます", "Available with Pro") : "")
        .accessibilityHint(locked ? L("押すと Pro の案内を開きます", "Opens the Pro details") : "")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("pass.pick.face.\(style.rawValue)")
    }

    /// Pro を買った後に、自分のプロフィール（Pro の印）を読み直す
    private func reloadProfile() async {
        let mine = try? await environment.profiles.myProfile()
        if let mine { profile = mine }
    }

    private func save() {
        guard let selected else { return }
        let isPro = profile?.isPro == true
        let face = faceChoice
        pass.update { settings in
            // 券面は Pro のときだけ変える（Pro でないときは前に選んだ値を残す・2026-10-17）
            if isPro { settings.faceStyle = face == .mars ? nil : face.rawValue }
            settings.cardPhotoId = selected
            // 公開一覧にある写真を選び直したら、止めていた分もまた配る（一覧を読めなかった回は止めたまま）
            if photos.contains(where: { $0.id == selected }) { settings.heldPhotoId = nil }
            settings.note = note
            // 「自分で書く」を空のまま保存したら、発は「出さない」・着は「すれちがった所」に戻す（`setOrigin`・`setDestination`）
            settings.setOrigin(originChoice, text: originText)
            settings.setDestination(custom: destinationCustom, text: destinationText)
        }
        PassCoordinator.shared.refresh()
        // トランクに入れる乗車券（本人が選んだときだけ）は、すれちがいの画面が設定の変化を見て揃える
        // （`PassSettingsView` の `TrunkTicketSync`）
        dismiss()
    }
}

/// 乗車券の写真の読み方（2026-10-21）。**読めなかった回と0枚の回を分ける**——前は読めないと空の一覧になり、
/// 「公開している写真がありません」と出て、前に選んだ写真まで外れていた（保存すると乗車券が変わった）
enum PassCardLoad {
    /// 主ボタンの帯を出すか。選べる写真も前に選んだ写真も無い間（読み込み中・失敗・0枚）は出さない
    /// （2026-12-27 判断: 押せないボタンが出てから、0枚と分かって消えるのが見えた）
    static func showsSaveBar(selected: String?, hasPhotos: Bool) -> Bool { selected != nil || hasPhotos }

    /// 主ボタンを押せない訳（1つだけ）。選べる写真がまだ読めていない間は言わない
    static func blockedReason(selected: String?, hasPhotos: Bool, problems: [String]) -> String? {
        if selected == nil { return hasPhotos ? L("写真を1枚選んでください", "Choose a photo first") : nil }
        return problems.first
    }

    struct Pick {
        var photos: [Photo]
        var selected: String?
        var failed: Bool
    }

    /// 選ぶ画面。`fetched` が nil（読めなかった）なら、並びも選んだ写真もそのまま
    static func pick(fetched: [Photo]?, me: String, selected: String?, current: [Photo]) -> Pick {
        guard let fetched else { return Pick(photos: current, selected: selected, failed: true) }
        let photos = PhotoOwnership.mine(fetched, me: me).filter { PassExchange.isPublicCard($0) }
        var chosen = selected
        // 前に選んだ写真が公開一覧から消えていたら（非公開にした・消した）選び直してもらう
        if let id = chosen, !photos.contains(where: { $0.id == id }) { chosen = nil }
        if chosen == nil { chosen = photos.first?.id }
        return Pick(photos: photos, selected: chosen, failed: false)
    }

    /// 読めたうえで0枚か（読み込み中と失敗は「無い」と言わない）
    static func isEmpty(loading: Bool, failed: Bool, photos: [Photo]) -> Bool { !loading && !failed && photos.isEmpty }

    /// 設定の行の写真。読めなかったら**前の写真を保つ**（同じ写真を指しているときだけ）
    static func cardPhoto(id: String?, fetched: [Photo]?, previous: Photo?) -> (photo: Photo?, failed: Bool) {
        guard let id else { return (nil, false) }
        guard let fetched else { return (previous?.id == id ? previous : nil, true) }
        return (fetched.first { $0.id == id }, false)
    }
}
