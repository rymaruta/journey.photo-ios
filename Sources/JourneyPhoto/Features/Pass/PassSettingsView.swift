import SwiftUI
import UIKit
import CoreBluetooth

/// すれちがいの設定（板 PassSettings）。入口は設定の「すれちがい」の節（板の戻り先が設定）。
///
/// - **既定はオフ。** オンにする時は先に説明（`PassIntroSheet`）を出し、「続ける」を押してから
///   電波を出す（そこで初めて iPhone が Bluetooth の使用を尋ねる）
/// - 乗車券を選ぶまでは電波を出さない（オンにして選んでいなければ、そのまま選ぶ画面へ進む）
/// - 「いつ」: いつでも／旅のあいだ（家から 50km 以上離れた日だけ）／開いている間
/// - 「届き方」: 既定はすぐ届く。「夕方にまとめて受け取る」をオンにした人だけ夕方 18 時に束で1回（2026-11-10）
///
/// 2026-12-10 判断（設定の案 A）: 説明を短くし、行の端と字を設定の一覧とそろえた（「わたしの乗車券」の行も左右 14・上下 13・
/// 題と説明の間 3）。プライバシーの説明は3つの要点にし、細かい点は消さずに「くわしく」の中へ（`PassPrivacyText`）
struct PassSettingsView: View {

    @EnvironmentObject private var pass: PassStore
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var push: PushCenter
    @EnvironmentObject private var hidden: ModerationStore
    @Environment(\.openURL) private var openURL
    /// Bluetooth の電源（切れていたら案内を出す・2026-10-16）
    @ObservedObject private var radio = PassRadio.shared

    @State private var showIntro = false
    @State private var showPick = false
    /// 乗車券の写真（公開一覧から引いた自分の写真）
    @State private var cardPhoto: Photo?
    /// 乗車券の写真を読めなかった（2026-10-21）。写真は前の値を保ち、行で読めなかったと言う
    @State private var cardLoadFailed = false
    @State private var isTurningOnPush = false
    /// はじめから「オンにする」前の説明を出すか（すれちがい帳の空の状態の「説明を読んでオンにする」・札 #519）。
    /// 出すのは1回だけ・オフのときだけ（説明から戻って閉じた人に、画面に戻るたび出し直さない）
    var startsWithIntro = false
    @State private var introOffered = false

    var body: some View {
        // body が回った回数（`-JPPreviewPerfProbe` の UI テストのときだけ数える・2026-12-10 Mac run 2292）
        let _ = PerfRecorder.shared.bodyHit(.passSettings)
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.xl) {
                Text(PassTicket.featureName)
                    .font(JPFont.display(SettingsLayout.titleSize, relativeTo: .largeTitle))
                    .foregroundStyle(WebTheme.text)
                    .padding(.horizontal, JPSpace.xxs)
                    .accessibilityAddTraits(.isHeader)
                mainCard
                whenSection
                deliverySection
                contentsSection
                privacyNote
                linksCard
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, 10)
            .padding(.bottom, JPSpace.emptyTop)
        }
        .webScreen()
        .navigationTitle(PassTicket.featureName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
        }
        .sheet(isPresented: $showIntro) {
            PassIntroSheet {
                showIntro = false
                pass.update { $0.enabled = true }
                PassCoordinator.shared.turnedOn()
                // 乗車券を選んでいなければ、そのまま選ぶ画面へ（選ぶまで電波は出さない）
                if pass.settings.cardPhotoId == nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showPick = true }
                }
            }
        }
        .navigationDestination(isPresented: $showPick) { PassCardPickView() }
        .task(id: pass.settings.cardPhotoId) { await loadCard() }
        // 積む動きの最中にシートを出すと黙って無視されることがあるので、積み終わるのを少し待つ
        .task {
            guard startsWithIntro, !introOffered else { return }
            introOffered = true
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, !pass.settings.enabled else { return }
            showIntro = true
        }
        // 読めなかった回は、選ぶ画面などから戻ったときに読み直す（2026-10-21）
        .onAppear { if cardLoadFailed { Task { await loadCard() } } }
        .task {
            if push.permission == .unknown { await push.refreshAuthorization() }
            let profile = try? await environment.profiles.myProfile()
            if let profile { PassCoordinator.shared.noteHome(profile.homeLocation) }
        }
    }

    private func loadCard() async {
        let id = pass.settings.cardPhotoId
        let fetched: [Photo]? = id == nil ? [] : try? await environment.gallery.fetchPhotos()
        let outcome = PassCardLoad.cardPhoto(id: id, fetched: fetched, previous: cardPhoto)
        cardPhoto = outcome.photo
        cardLoadFailed = outcome.failed
    }

    /// 「すれちがう」の入切。オンは説明を挟む・オフはその場で止める
    private var enabledBinding: Binding<Bool> {
        Binding(get: { pass.settings.enabled }, set: { on in
            if on {
                showIntro = true
            } else {
                pass.update { $0.enabled = false }
                PassCoordinator.shared.refresh()
            }
        })
    }

    private var mainCard: some View {
        JPCard {
            JPToggleRow(title: PassTicket.featureName,
                        detail: L("近くにいた人と乗車券を交換します", "Swap tickets with people you pass nearby"),
                        isOn: enabledBinding)
                .accessibilityIdentifier("pass.settings.toggle")
            JPCardDivider()
            NavigationLink { PassCardPickView() } label: { cardRow }
                .buttonStyle(JPRowButtonStyle())
                .accessibilityIdentifier("pass.settings.card")
            if pass.settings.enabled, CBManager.authorization == .denied || CBManager.authorization == .restricted {
                JPCardDivider()
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    JPRowLabel(title: L("Bluetooth が許可されていません", "Bluetooth isn\u{2019}t allowed"),
                               detail: L("すれちがうには Bluetooth が要ります。設定アプリで許可してください。",
                                         "Pass needs Bluetooth. Allow it in the Settings app."),
                               iconColor: WebTheme.danger)
                }
                .buttonStyle(JPRowButtonStyle())
            }
            // 🔴 **Bluetooth を切ったら、そう言う**（2026-10-16）。オンのまま黙って止まっていた
            if PassRadio.showsPowerOffNotice(enabled: pass.settings.enabled, state: radio.powerState) {
                JPCardDivider()
                powerOffNotice
            }
            if pass.settings.enabled,
               let notice = LightAlertPushNotice.state(wants: true, knownNotPro: false,
                                                       permission: push.permission, enabled: true) {
                JPCardDivider()
                PushOffNoticeRow(notice: notice, isBusy: isTurningOnPush, identifier: "pass.settings.pushOff") {
                    Task { await fixPush(notice) }
                }
            }
        }
    }

    /// 「Bluetooth がオフです」の一行。**「通知がオフのため届きません」の行と同じ見た目**（真鍮 8% の地・
    /// 真鍮の字と印・owner の好み 2026-10-11）。押す所は無い——アプリから Bluetooth の電源は入れられず、
    /// 設定アプリの入口もアプリの設定（Bluetooth の画面ではない）なので、どこで入れるかを言うだけ
    private var powerOffNotice: some View {
        ZStack {
            Rectangle()
                .fill(WebTheme.accentSoft)
                .accessibilityHidden(true)
            HStack(spacing: 12) {
                Image(systemName: "antenna.radiowaves.left.and.right.slash")
                    .font(.system(size: 18))
                    .frame(width: 20)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Bluetooth がオフです", "Bluetooth is off"))
                        .font(JPFont.bodyEmphasis)
                    Text(L("オンにするまで、すれちがい乗車券は止まっています。コントロールセンターか設定アプリで入れてください。",
                           "Pass tickets are paused until you turn Bluetooth on in Control Center or the Settings app."))
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.accent.opacity(LightAlertSettingsStyle.noticeDetailOpacity))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(WebTheme.accent)
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("pass.settings.bluetoothOff")
    }

    private var cardRow: some View {
        HStack(spacing: JPSpace.s) {
            Group {
                if let cardPhoto {
                    RemoteImage(url: cardPhoto.gridImageURL, alignment: cardPhoto.gridAlignment)
                } else {
                    WebTheme.surface.overlay {
                        Image(systemName: "rectangle.portrait").foregroundStyle(WebTheme.text3)
                    }
                }
            }
            .frame(width: 40, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
            .overlay(RoundedRectangle(cornerRadius: JPRadius.xs)
                .strokeBorder(WebTheme.accent.opacity(0.45), lineWidth: JPStroke.hairline))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: JPRowStyle.titleDetailGap) {
                Text(L("わたしの乗車券", "My ticket"))
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text)
                Text(cardDetail)
                    .font(JPRowStyle.detailFont)
                    .foregroundStyle(JPRowStyle.detailColor)
                    .lineLimit(2)
                if cardLoadFailed {
                    Text(L("写真を読み込めませんでした", "Couldn\u{2019}t load the photo"))
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.danger)
                        .accessibilityIdentifier("pass.settings.cardLoadFailed")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.system(size: JPRowStyle.chevronSize, weight: .semibold))
                .foregroundStyle(Color.white.opacity(JPRowStyle.chevronOpacity))
                .accessibilityHidden(true)
        }
        // 設定の行と同じ端（左右 14・上下 13）。前は左右 16・上下 10 で、上の入切の行と左の端が 2pt ずれていた
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }

    private var cardDetail: String {
        guard pass.settings.cardPhotoId != nil else { return L("まだ選んでいません", "Not chosen yet") }
        let title = cardPhoto?.displayTitle ?? L("選んだ写真", "Chosen photo")
        let note = pass.settings.note
        return note.isEmpty ? title : L("\(title)\u{2002}「\(note)」", "\(title)\u{2002}\u{201C}\(note)\u{201D}")
    }

    // MARK: - いつ

    private var whenSection: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            eyebrow(L("いつ", "When"))
            PassSegment(selection: pass.settings.mode) { mode in
                pass.update { $0.mode = mode }
                PassCoordinator.shared.refresh()
            }
            Text(L("「旅のあいだ」は、家から 50km 以上離れた日だけ交換します",
                   "\u{201C}While traveling\u{201D} swaps only on days you\u{2019}re 50 km or more from home."))
                .font(JPRowStyle.detailFont)
                .foregroundStyle(JPRowStyle.detailColor)
                .padding(.horizontal, JPSpace.xxs)
                .fixedSize(horizontal: false, vertical: true)
            // 2026-11-14 判断（前回の点検の残り・板 04「真鍮を使わない: 警告は白＋アイコン」）: **注意は text-2 の字に
            // 注意の印。** 前は真鍮の字で、すぐ上の「通知がオフのため届きません」（owner が真鍮と決めた案内の帯）と紛れた。
            // 居住地が無い訳のときは、押すとプロフィールの編集を開く（その場で入れられる）
            if pass.settings.mode == .traveling, let reason = travelUnknownReason {
                if pass.homePrefecture == nil {
                    // メニューのシートの中から来ることがあり、「写真を投稿する」で移るとメニューごと閉じて、保存していない編集が消える
                    NavigationLink { ProfileEditView().environment(\.tabMovesReachable, false) } label: {
                        travelWarning(reason, opens: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pass.settings.addHome")
                } else {
                    travelWarning(reason, opens: false)
                }
            }
        }
    }

    /// 「旅のあいだ」で家からの距離が分からない、の注意の行（text-2・注意の印。押せる時は右に ›）
    private func travelWarning(_ reason: String, opens: Bool) -> some View {
        HStack(alignment: .top, spacing: JPSpace.xs) {
            Image(systemName: Self.warningSymbol)
                .font(JPFont.footnote)
                .padding(.top, 1)
                .accessibilityHidden(true)
            Text(reason)
                .font(JPFont.caption)
                .fixedSize(horizontal: false, vertical: true)
            if opens {
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .padding(.top, 1)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(Self.warningColor)
        .padding(.horizontal, JPSpace.xxs)
        .frame(minHeight: opens ? WebTheme.minTapTarget : nil, alignment: .topLeading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// 注意の行の色と印（板 04: 警告は白＋アイコン。真鍮にしない）
    static let warningColor = WebTheme.text2
    static let warningSymbol = "exclamationmark.triangle"

    /// 「旅のあいだ」で、家からの距離が分からない訳（分からない日は交換しない）
    /// （すれちがい帳の頭の行も同じ訳で「家からの距離が分からない」と言う・`PassSettingsText.travelUnknownReason`）
    private var travelUnknownReason: String? {
        PassSettingsText.travelUnknownReason(homePrefecture: pass.homePrefecture,
                                             locationAuthorized: PassPlaceFinder.shared.isAuthorized)
    }

    // MARK: - 届き方

    /// 「夕方にまとめて受け取る」（2026-11-10 owner「すれちがったら即時交換されて欲しい」）。**既定はオフ＝すぐ届く。**
    /// 見た目は「すれちがう」の入切と同じ行（`JPToggleRow`）を札に1つ。眉は「いつ」「カードに載るもの」と同じ真鍮
    private var deliverySection: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            eyebrow(L("届き方", "Delivery"))
            JPCard {
                JPToggleRow(title: L("夕方にまとめて受け取る", "Get tickets together in the evening"),
                            detail: PassPrivacyText.eveningDetail,
                            isOn: eveningBinding)
                    .accessibilityIdentifier("pass.settings.evening")
            }
        }
    }

    private var eveningBinding: Binding<Bool> {
        Binding(get: { pass.settings.deliveryMode == .evening },
                set: { on in pass.update { $0.delivery = on ? .evening : .instant } })
    }

    // MARK: - 乗車券に載るもの

    private var contentsSection: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            eyebrow(L("乗車券に載るもの", "On your ticket"))
            JPCard {
                JPRowLabel(title: L("乗車券の写真、名前、ひとこと", "Ticket photo, name and note"),
                           detail: L("いつも載ります", "Always included"), chevron: false)
                JPCardDivider()
                // 乗車券の「発」（2026-10-16）。自分で書く字はわたしの乗車券の画面で選ぶ。ここでは居住地を出す／出さない
                NavigationLink { PassCardPickView() } label: {
                    JPRowLabel(title: L("乗車券の区間（発、着）", "Ticket route (from / to)"),
                               detail: PassSettingsText.route(pass.settings))
                }
                .buttonStyle(JPRowButtonStyle())
                JPCardDivider()
                JPRowLabel(title: L("すれちがった場所と時刻", "Where and when you passed"),
                           detail: L("「京都市のあたり、15時ごろ」くらいの大まかさです",
                                     "As rough as \u{201C}around Kyoto, around 3 PM\u{201D}"),
                           chevron: false)
            }
        }
    }

    /// すれちがいで伝わること（2026-12-10 判断・owner「長すぎる」）: 3つの要点を箇条で。暗号化していないこと、写真から持ち主が
    /// 分かること、居住地を出すかと券面の種類も読めること、中身は乗車券を変えるまで同じことは、「くわしく」から開く
    /// プライバシーポリシーの第5条に書く（Web の担当が直している）。暗号化していないことと写真から持ち主が分かることは、
    /// オンにする前の説明（`PassIntroSheet`）にも残る
    private var privacyNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(PassPrivacyText.summaryTitle)
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.accent)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(PassPrivacyText.summaryPoints, id: \.self) { point in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("-").accessibilityHidden(true)
                        Text(point).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .font(JPFont.footnote)
            .lineSpacing(3)
            .foregroundStyle(WebTheme.text2)
            .accessibilityElement(children: .combine)
            // 細かい点はプライバシーポリシーの第5条へ（2026-12-10 owner 了承）
            MoreInfoLink(.privacyFeatures, identifier: "pass.settings.privacyMore")
        }
        .padding(JPSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WebTheme.accentSoft, in: RoundedRectangle(cornerRadius: JPRadius.l))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.l).strokeBorder(WebTheme.accent.opacity(0.3), lineWidth: JPStroke.hairline))
    }

    private var linksCard: some View {
        JPCard {
            NavigationLink { BlockedUsersView() } label: {
                JPRowLabel(title: L("ブロックした人", "Blocked people"))
            }
            .buttonStyle(JPRowButtonStyle())
            JPCardDivider()
            NavigationLink { PassBookView(fromSettings: true) } label: {
                // 枚数は右の値（設定の行と同じ・2026-12-10）
                JPRowLabel(title: L("すれちがい帳", "Pass book"),
                           value: L("\(pass.book(hiding: hidden.snapshot).count)枚",
                                    Plural.count(pass.book(hiding: hidden.snapshot).count, "ticket")))
            }
            .buttonStyle(JPRowButtonStyle())
        }
    }

    private func eyebrow(_ text: String) -> some View {
        Text(eyebrow: text)
            .jpEyebrow()
            .foregroundStyle(WebTheme.accent)
            .padding(.horizontal, JPSpace.xxs)
            .accessibilityAddTraits(.isHeader)
    }

    private func fixPush(_ notice: LightAlertPushNotice) async {
        switch notice {
        case .openSettings, .notAllowed:
            push.willOpenSystemSettings()
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
        case .turnOn:
            guard !isTurningOnPush else { return }
            isTurningOnPush = true
            defer { isTurningOnPush = false }
            await push.enable()
        }
    }
}

/// 「いつ」の3つの切り替え（板 PassSettings の `.seg`: 白 7% の溝・選んだ側は白 14% の地に白の字 600）。
///
/// 見た目の高さは 38＋溝の 3＋3 で 44、**当たりは溝の余白まで含めて 44**（押すのは各ボタンの枠いっぱい）。
/// 選んだことは地と太さ（形）と読み上げで伝える
struct PassSegment: View {

    let selection: PassExchange.Mode
    let select: (PassExchange.Mode) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PassExchange.Mode.allCases) { mode in
                let on = mode == selection
                Button { select(mode) } label: {
                    Text(mode.label)
                        .font(on ? JPFont.footnote.weight(.semibold) : JPFont.footnote)
                        .foregroundStyle(on ? WebTheme.text : WebTheme.text2)
                        .lineLimit(1)
                        .minimumScaleFactor(WebTheme.minimumScale(forTextSize: 13))
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(on ? Color.white.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("pass.settings.mode.\(mode.rawValue)")
            }
        }
        .padding(.horizontal, 3)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// オンにする時の説明（写真の無い画面なので、主ボタンは真鍮の塗りに墨）。
///
/// 2026-11-26 判断（審査 5.1.1(iv)・`PushPrimerView` と同じ形）: 主ボタンは「続ける」だけ。「やめる」は置かず、下に引いても閉じない。
/// 説明のあとは必ず iOS の Bluetooth の確認へ進む（そこで「許可しない」を選べる）。やめたい人は設定の切り替えで戻せる。
/// 前は「オンにする」と「やめる」が並んでいた（1.1.119 で差し戻された通知の説明と同じ形）
struct PassIntroSheet: View {

    let confirm: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.l) {
                VStack(alignment: .leading, spacing: JPSpace.xs) {
                    Text(eyebrow: PassTicket.featureName)
                        .jpEyebrow()
                        .foregroundStyle(WebTheme.accent)
                    Text(L("旅先で、わたしの乗車券を交換する", "Swap your ticket on your travels"))
                        .font(JPFont.screenTitle)
                        .foregroundStyle(WebTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                VStack(alignment: .leading, spacing: JPSpace.m) {
                    ForEach(Array(PassPrivacyText.introPoints.enumerated()), id: \.offset) { _, item in
                        point(item.symbol, item.text)
                    }
                }
                // 2026-12-10 判断（長い説明の移し先）: 読まれる中身の一覧などはポリシーの5節へ
                VStack(alignment: .leading, spacing: 0) {
                    MoreInfoLink(PassPrivacyText.introMoreInfo)
                    Text(PassPrivacyText.introNote)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, JPSpace.l)
            .padding(.top, JPSpace.xl)
            .padding(.bottom, JPSpace.l)
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: confirm) {
                Text(PassPrivacyText.introProceed).jpPillButton(.main(onPhoto: false))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("pass.intro.confirm")
            .padding(.horizontal, JPSpace.l)
            .padding(.bottom, JPSpace.xs)
            .background(WebTheme.background)
        }
        .webScreen()
        .presentationDetents([.large])
        // 下に引いて閉じさせない（審査 5.1.1(iv)・説明のあとは必ず iOS の確認へ）。つまみも出さない
        .presentationDragIndicator(.hidden)
        .sheetSwipeGuard(.hold)
    }

    private func point(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: JPSpace.s) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundStyle(WebTheme.accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(text)
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// 設定の文（テストで見張る）
enum PassSettingsText {
    /// 「旅のあいだ」で、家からの距離が分からない訳（分からない日は交換しない）。設定の「いつ」の下と、
    /// すれちがい帳の頭の行（`PassBookStatus.distanceUnknown`）が同じ決まりで読む
    static func travelUnknownReason(homePrefecture: String?, locationAuthorized: Bool) -> String? {
        if homePrefecture == nil {
            return L("家からの距離が分かりません。プロフィールに居住地の都道府県を入れるか、ほかの「いつ」を選んでください。",
                     "Distance from home is unknown. Add your prefecture under \u{201C}Where you\u{2019}re based\u{201D} in your profile, or pick another option.")
        }
        if !locationAuthorized {
            return L("位置情報が許可されていないため、旅のあいだか分かりません。撮影地マップで現在地を許可するか、ほかの「いつ」を選んでください。",
                     "Location isn\u{2019}t allowed, so we can\u{2019}t tell if you\u{2019}re traveling. Allow it on the map, or pick another option.")
        }
        return nil
    }

    /// 「乗車券の区間」の行の2行目（いまの発・着）。2026-12-10: コロンと空白で区切らず、ふつうの文に
    /// （「発は居住地、着はすれちがった所」）
    static func route(_ settings: PassSettings) -> String {
        let from: String
        switch settings.origin {
        case .home: from = L("発は居住地", "From home")
        case .hidden: from = L("発は出さない", "Origin hidden")
        case .custom: from = L("発は「\(settings.originLabel ?? "")」", "From \u{201C}\(settings.originLabel ?? "")\u{201D}")
        }
        let to = settings.destinationLabel.map { L("着は「\($0)」", "to \u{201C}\($0)\u{201D}") }
            ?? L("着はすれちがった所", "to where you pass")
        return from + L("、", ", ") + to
    }
}
