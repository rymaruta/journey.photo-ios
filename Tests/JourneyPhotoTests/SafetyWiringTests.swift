import XCTest
@testable import JourneyPhoto

/// 🔴 **守りの配線**（購入・下書き・同意・AI の費用・他人の旅の記録）。画面や部品が、守るべき関数を**この順で**呼んでいること。
///
/// Linux の模型では StoreKit・画面・通知を動かせず、順番（`await` より前に印を立てる、送る前に確かめる）は
/// 実装を読む以外に守る方法が無い。2026-12-17 判断（札 #961・#816）: 色・並びを文字で見る試験は消したが、
/// 次のものは外すと不具合・審査落ち・費用の増加になるので残す（`Tools/source-reading-baseline.json` の `keep` に理由つき）:
/// 他人の取引を見分ける・購入の二度押し・渡し損ねた購入の送り直し（6330306b）、復元中の投稿止め・下書きの持ち主、
/// AI へ送る前の同意（審査 5.1.2(i)）、チップと一手が AI を呼ばないこと（費用の上限）、他人のページは公開写真だけの口を通ること。
final class SafetyWiringTests: XCTestCase {

    /// 送る口・設定の行の両方が、ほかの人の取引を見分けている（Linux の模型では取引を作れないので文で確かめる）
    func testStoreServiceChecksOwnerBeforeSending() throws {
        let src = try AppSources.text("Sources/JourneyPhoto/Core/Store/StoreService.swift")
        let send = try XCTUnwrap(src.range(of: "private func send("))
        let body = String(src[send.lowerBound...])
        let check = try XCTUnwrap(body.range(of: "belongsToSomeoneElse"))
        let submit = try XCTUnwrap(body.range(of: "await submit(jws)"))
        XCTAssertLessThan(check.lowerBound, submit.lowerBound, "送る前に見分ける")
        let refresh = try XCTUnwrap(src.range(of: "func refreshSubscription()"))
        let refreshBody = String(src[refresh.lowerBound..<send.lowerBound])
        XCTAssertTrue(refreshBody.contains("belongsToSomeoneElse"), "前の人の定期購入を設定の行に出さない")
    }

    /// 🔴 主ボタンを2度押しても2度目が入り込まない: 商品を読み直す**前に**「買っている最中」にする
    func testPurchaseMarksBusyBeforeLoadingProducts() throws {
        let src = try AppSources.text("Sources/JourneyPhoto/Core/Store/StoreService.swift")
        let start = try XCTUnwrap(src.range(of: "func purchase(_ plan: ProPlan)"))
        let body = String(src[start.lowerBound...])
        let busy = try XCTUnwrap(body.range(of: "isPurchasing = true"))
        let load = try XCTUnwrap(body.range(of: "await loadProducts(force: true)"))
        XCTAssertLessThan(busy.lowerBound, load.lowerBound)
    }

    /// 🔴 **裏から戻るたびに、渡し損ねた購入を送り直す**（案内の「アプリを開いたときに自動でやり直します」）。
    /// ログインした時と起動し直した時だけだった頃は、閉じずに戻しても Pro にならなかった
    func testRedeliversUnfinishedWhenReturningToForeground() throws {
        let src = try AppSources.text("Sources/JourneyPhoto/App/JourneyPhotoApp.swift")
        let start = try XCTUnwrap(src.range(of: ".onChange(of: scenePhase)"))
        let end = try XCTUnwrap(src.range(of: ".task(id: auth.state)", range: start.upperBound..<src.endIndex))
        XCTAssertTrue(src[start.upperBound..<end.lowerBound].contains("store.deliverUnfinished()"))
    }

    /// 復元中は投稿できない（`draftSaveBlock` の loading と同じ門）
    func testCanSubmitBlocksWhileRestoringDraft() async throws {
        let source = try AppSources.text("Sources/JourneyPhoto/Features/Upload/UploadViewModel.swift")
        XCTAssertTrue(source.contains("&& !isRestoringDraft"), "canSubmit が復元中を止めていない")
        // 印は縮小画像の await より前に立つ（復元中に「追加」されると下書きが消える）
        let restoreStart = try XCTUnwrap(source.range(of: "func restoreDraft(from slot: UploadDraftStore.Slot = .saved) async -> Bool"), "restoreDraft が無い")
        let restoreEnd = source.range(of: "\n    func discardDraft()")?.lowerBound
            ?? source.index(restoreStart.upperBound, offsetBy: 3500, limitedBy: source.endIndex)
            ?? source.endIndex
        let restoreBody = String(source[restoreStart.upperBound..<restoreEnd])
        let flag = try XCTUnwrap(restoreBody.range(of: "isRestoringDraft = true"), "復元の印が無い")
        let awaitThumb = try XCTUnwrap(restoreBody.range(of: "await Task.detached"), "縮小画像の待ちが無い")
        XCTAssertLessThan(flag.lowerBound, awaitThumb.lowerBound,
                          "縮小画像の待ちよりあとに印を立てている（その間に追加できる）")
    }

    /// 画面の配線: 人が替わったら持ち主を外す・復元中は「追加」を止める・届いたか分からない写真を外す（見た目の文言は見ない）
    func testUploadViewIsWired() async throws {
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Upload/UploadView.swift")
        XCTAssertTrue(view.contains("model.discardDraft()"))
        // 外す・開いた後に分かった人を持ち主にする決まりは `UploadLoadingWaysOutTests` が値で確かめる（2026-12-01）
        XCTAssertTrue(view.contains("model.noteSignedInUser(id)"),
                      "人が替わっても前の人の書きかけを次の人の下書きに保存できる")
        // 2026-11-18（案 B1）: 写真を選ぶ画面を自動で開く道は無くした（写真が無い間は画面そのものが一覧）。
        // 問いの最中に OS の写真選びを重ねて開くことは無い
        XCTAssertFalse(view.contains("autoOpenDelay"), "問いの最中に写真を選ぶ画面を重ねて開く道が残っている")
        XCTAssertFalse(view.contains("showLibrary = true\n        }\n        // 写真を選んだ直後"), "開いたときに写真選びを自動で開いている")
        XCTAssertTrue(view.contains("|| initialTag != nil || initialSpot != nil"),
                      "テーマ・スポットから開いた回にも下書きを尋ねる（タグ・紐付けを上書きする）")
        XCTAssertTrue(view.contains("model.isWorking || model.isRestoringDraft"),
                      "下書き復元中に「追加」が押せる（下書きが消える）")
        XCTAssertTrue(view.contains("model.dropUnsureDraftPhotos()"),
                      "「投稿をやめる」で届いたか分からない写真を外していない")
    }

    /// 送ることの知らせと許可は、送る前の同意の画面で行う（審査 5.1.2(i)）。画面の注記を外しても、これは残す
    func testServerConsentStaysBeforeSend() throws {
        let screen = try AppSources.text("Sources/JourneyPhoto/Features/Search/AskScreen.swift")
        XCTAssertTrue(screen.contains("serverConsent: { await AIServerConsent.shared.request() },"))
        XCTAssertTrue(screen.contains("serverLikely: { AskServerNotice.shows(signedIn: true, deviceAI: false, tier: tier, profilePro: pro, admin: admin) },"))
        let runner = try AppSources.text("Sources/JourneyPhoto/Features/Trips/AI/TripAIRunner.swift")
        XCTAssertTrue(runner.contains("return await AIServerConsent.shared.request()"))
        XCTAssertTrue(runner.contains("} else if !(await serverConsented()) {"))
        let sheet = try AppSources.text("Sources/JourneyPhoto/Features/Search/AIServerConsentSheet.swift")
        XCTAssertTrue(sheet.contains("struct AIServerConsentSheet"))
        let settings = try AppSources.text("Sources/JourneyPhoto/Features/Settings/SettingsView.swift")
        XCTAssertTrue(settings.contains("AIServerConsentSettingRow"), "設定から取り消す行が無い")
        // 同意の画面の文は、送り先（サーバー、委託先の AI）をはっきり言う
        XCTAssertTrue(AIServerConsentText.lead.contains("サーバーに送り、委託先の AI で処理します"))
    }

    /// 次に頼めることと一手は AI を呼ばない（チップは欄に入れるだけ。一手は送るシート、旅行プランの保存、招待のリンク）
    func testChipsAndActsNeverCallAI() throws {
        let parts = try AppSources.text("Sources/JourneyPhoto/Features/Search/AskAnswerParts.swift")
        for banned in ["AskEngine", ".start(", "followUp(", "AskDevice.", "env.ask.", "environment.ask."] {
            XCTAssertFalse(parts.contains(banned), "答えの部品が AI を呼んでいる: \(banned)")
        }
        let thread = try AppSources.text("Sources/JourneyPhoto/Features/Search/AskThreadView.swift")
        XCTAssertTrue(thread.contains("AskNextChips(chips: next, onFill: onFill)"), "次に頼めることが欄に入れる口を通らない")
        let screen = try AppSources.text("Sources/JourneyPhoto/Features/Search/AskScreen.swift")
        let fill = try XCTUnwrap(screen.range(of: "onFill: { text in"))
        let body = screen[fill.upperBound...].prefix(160)
        XCTAssertTrue(body.contains("draft.text = text"), "次に頼めることが欄に入らない")
        XCTAssertFalse(body.contains("send("), "次に頼めることを押しただけで送った")
        // 旅行プランにするは AI を使わない（座標で並べて保存するだけ）
        let make = try XCTUnwrap(thread.range(of: "private func makePlan("))
        let makeBody = thread[make.upperBound...].prefix(1200)
        XCTAssertTrue(makeBody.contains("AskQuickPlan.days"))
        XCTAssertFalse(makeBody.contains("TripAIJobs") || makeBody.contains("tripAI"), "旅行プランにするで AI を使った")
    }

    /// 設定の「一時保存した写真を消す」（前の「控えを空にする」）も、縮めた絵の控えを一緒に空にする
    func testClearCacheAlsoClearsTheDecodedImageMemory() throws {
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Settings/SettingsView.swift")
        let button = String(view[try XCTUnwrap(view.range(of: "URLCache.shared.removeAllCachedResponses()")).lowerBound...].prefix(600))
        XCTAssertTrue(button.contains("DownsampledRemoteImage.removeAllMemory()"), "控えを空にしても縮めた絵が残る")
    }

    /// 人のページは公開写真だけの口（`othersSummary`）を、ブロックの印つきで通す。
    /// 写真の一覧（`model.photos`）から直に作らない
    func testUserProfileWiresPublicOnlyRecord() throws {
        let user = try AppSources.text("Sources/JourneyPhoto/Features/Profile/UserProfileView.swift")
        // 2026-10-28: 計算は控え（`OthersTravelMemo`）を通す。控えの中は同じ公開写真だけの口
        XCTAssertTrue(user.contains("travelMemo.othersSummary(shownPhotos, blocked: isBlocked)"))
        let memo = try AppSources.text("Sources/JourneyPhoto/Features/Profile/ProfileTabPager.swift")
        XCTAssertTrue(memo.contains("ProfileTravelRecord.othersSummary(photos, blocked: blocked)"))
        XCTAssertFalse(user.contains("TravelDistance.total(of: model.photos)"), "限定の写真まで数える")
        // 🔴 旅の一冊、棚、地図、旅の記録の画面は本人だけのもの（2026-12-31 owner）。人のページから開けない
        let code = AppSources.droppingCommentLines(user)
        for part in ["TripBook", "TripShelf", "MyPhotosMap", "TravelRecordScreen", "TravelRecordSection", ".shelfTrips("] {
            XCTAssertFalse(code.contains(part), "人のページが \(part) を使っている")
        }
        XCTAssertTrue(user.contains("TravelSummaryCard(summary: summary, isMine: false)"))
        XCTAssertTrue(user.contains("if ProfileTab.tabs(isMe: false).count > 1 {"), "札が1つでも札の行を出す")
    }

    private func slice(_ text: String, from start: String, to end: String,
                       file: StaticString = #filePath, line: UInt = #line) -> String {
        guard let s = text.range(of: start) else {
            XCTFail("「\(start)」が無い", file: file, line: line)
            return ""
        }
        guard let e = text.range(of: end, range: s.upperBound..<text.endIndex) else {
            XCTFail("「\(start)」の後に「\(end)」が無い", file: file, line: line)
            return ""
        }
        return String(text[s.lowerBound..<e.lowerBound])
    }

    /// `parts` がこの順に `text` に現れる
    private func assertInOrder(_ parts: [String], in text: String, _ what: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        var cursor = text.startIndex
        for part in parts {
            guard let found = text.range(of: part, range: cursor..<text.endIndex) else {
                XCTFail("\(what): 「\(part)」が無いか、順が違う", file: file, line: line)
                return
            }
            cursor = found.upperBound
        }
    }

    private func visitedSources() throws -> [(path: String, text: String)] {
        try AppSources.swiftFiles()
            .filter { $0.path.hasPrefix("Features/Profile/Visited") && !$0.path.dropFirst("Features/Profile/".count).contains("/") }
            .map { ($0.path, AppSources.droppingCommentLines($0.text)) }
    }

    /// 🔴 1.1.5: 読み込み中は入れ物（`Group`）の中身が空で `.task` が走らず、ホームの輪の列がいつまでも
    /// 出なかった。**ログインしていない間も中身を置き、`.task` はその入れ物に付いている**
    func testRowLoadsEvenWhileSignedOut() throws {
        let row = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoriesRow.swift")
        let body = slice(row, from: "private var ringsColumn: some View {", to: ".fullScreenCover(item: $opened")
        XCTAssertFalse(body.contains("        Group {\n"), "中身が空になりうる Group に .task を付けている")
        assertInOrder(["VStack(spacing: 0) {",
                       "if auth.userId != nil {", "Self.lead(settled: model.settled",
                       "} else {", "Self.loadingAnchor",
                       ".task(id: \"\\(auth.userId ?? \"-\")#\\(reloadToken)\")"],
                      in: body, "読み込み中も .task が走る形")
        XCTAssertTrue(row.contains("Color.clear.frame(height: 0).accessibilityHidden(true)"))
    }

    /// 同じ形の2か所: 旅の「電波なしで使えるようにする」の札（Pro かどうか読む前は中身が空だった）と、
    /// プロフィールのハイライト（読み終わる前は中身が空）。どちらも見えない1枚を置いて `.task` を走らせる
    func testOtherLoadersKeepAnAnchor() throws {
        // 2026-11-16（A6・確かめ役の指摘）: 電波なしの札は上と下の2か所に置き、出さない側は並びに置かない
        // （高さ 0 の札で縦の間隔が余分に空いた）。**Pro かどうかを読む `.task` は日程の画面が持つ**ので、
        // 札を置かない間（読み込み中の `.hidden` を含む）も読みが走る
        let detail = try AppSources.code("Sources/JourneyPhoto/Features/Trips/TripPlanDetailView.swift")
        XCTAssertTrue(detail.contains(".task { offlinePro = (try? await environment.profiles.myProfile())?.isPro }"),
                      "Pro かどうかを読む .task が、札を置かない間も走る場所に無い")
        let card = try AppSources.code("Sources/JourneyPhoto/Features/Trips/OfflineTripCard.swift")
        let cardBody = slice(card, from: "var body: some View {", to: ".fullScreenCover(isPresented: $showPaywall)")
        XCTAssertFalse(cardBody.contains("myProfile()"), "札が自分で読むと、置かない間は読みが走らない")
        XCTAssertFalse(cardBody.contains("EmptyView()"), "中身が EmptyView だけになる")
        let highlights = try AppSources.code("Sources/JourneyPhoto/Features/Profile/HighlightsRow.swift")
        let hBody = slice(highlights, from: "var body: some View {", to: ".sheet(isPresented: $showEditor")
        assertInOrder(["if ProfileSections.showsHighlights(", "} else {", "StoriesRow.loadingAnchor",
                       ".task(id: \"\\(userId)#\\(revision.value)\") { await load() }"], in: hBody, "ハイライトの読み込み")
    }

    /// 退会の画面がこの見分けを通り、管理は設定の Pro の行と同じ OS のシート（写しを作らない）。
    /// 設定はプロフィールを渡す（渡さないと、Pro でない人にも毎回出る）
    func testDeleteAccountViewWiresSubscriptionNotice() throws {
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Settings/DeleteAccountView.swift")
        XCTAssertTrue(view.contains("if ProStatusText.showsDeleteAccountSubscriptionNotice(isPro: profile?.isPro, appStore: store.subscription) {"))
        // App Store 側は設定と同じ読み方（`refreshSubscription`）で読む
        XCTAssertTrue(view.contains("await store.loadProducts()\n            await store.refreshSubscription()"))
        XCTAssertFalse(view.contains("subscription?.status"), "StoreKit の問い合わせを別に作らない")
        XCTAssertTrue(view.contains("Journey Photo Pro の定期購入は、退会しても止まりません。App Store で解約してください。"))
        // 名前を分けて書く（verify.sh の import の検査が、文字列の中の修飾子の名前も拾う）
        XCTAssertTrue(view.contains(".manageSubscriptions" + "Sheet(isPresented: $showManage)"))
        XCTAssertTrue(view.contains("showManage = true"))
        let settings = try AppSources.text("Sources/JourneyPhoto/Features/Settings/SettingsView.swift")
        XCTAssertTrue(settings.contains("DeleteAccountView(profile: myProfile)"))
    }

    /// 審査に関わる設定の行（アカウントの削除・ブロックした人・利用規約・ログアウト・AI の同意）が、設定か ≡ から消えていない。
    /// 呼び名や場所を変えるときは、ここも合わせて直す
    func testReviewRelatedSettingsRowsRemain() throws {
        let files = ["Features/Settings/SettingsView.swift", "Features/Settings/AIServerConsentSettingRow.swift",
                     "Features/Common/SiteMenuView.swift"]
        let settings = try files.map { try AppSources.code("Sources/JourneyPhoto/" + $0) }.joined(separator: "\n")
        for row in ["L(\"ブロックした人\"", "L(\"利用規約とプライバシーポリシー\"", "L(\"アカウントの削除\"",
                    "Labels.Navigation.logout", "AIServerConsentSettingRow()"] {
            XCTAssertTrue(settings.contains(row), "設定から「\(row)」の行が消えた")
        }
        for destination in ["BlockedUsersView()", "LegalLinksView()", "DeleteAccountView(profile: myProfile)", "auth.startSigningOut {"] {
            XCTAssertTrue(settings.contains(destination), "設定から「\(destination)」へ行けない")
        }
    }

    /// 回して間もなく閉じても保存する。送れなければ閉じずに「もう一度」「保存せずに閉じる」を聞く
    /// （送る順序・数え方は `TrunkPlaceCommitterTests` が振る舞いで見る）
    func testStickScreenFlushesOnClose() throws {
        let stick = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TrunkStickView.swift")
        XCTAssertTrue(stick.contains("let ok = await places.flush()"), "「完了」が溜まった置き場を送らずに閉じる")
        XCTAssertTrue(stick.contains("if ok { leave() } else { showSaveFailed = true }"), "送れなかったのに閉じる・出る道が無い")
        XCTAssertTrue(stick.contains("Button(L(\"保存せずに閉じる\", \"Close without saving\"))"))
        XCTAssertTrue(stick.contains("places.discardAll()\n                leave()"), "保存せずに閉じても送る")
        XCTAssertTrue(stick.contains("private func leave() {\n        dismiss()"), "閉じる道が閉じていない")
        XCTAssertTrue(stick.contains("Text(L(\"保存しています\", \"Saving\"))"), "送っている間に何も出さない")
        XCTAssertTrue(stick.contains(".onDisappear {\n            if let turn = liveTurn.take() { places.note(turn.id, from: turn.from, to: turn.to) }\n            places.sendLeftovers()"), "閉じたときに残りを捨てる")
        XCTAssertTrue(stick.contains("guard outcome == .saved else { return }"), "断られたのに、運んだよれ・音が付く")
        XCTAssertTrue(stick.contains("guard !closed else { return }"), "閉じた先の画面で音・触覚が出る")
        let committer = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TrunkPlaceCommitter.swift")
        XCTAssertTrue(committer.contains("guard !Task.isCancelled else { return }\n            switch outcome {\n            case .busy? where attempt < 5:"),
                      "取り消したあとに予定を作り直す")
    }

    /// 自分の手で貼る画面: 運んで離した送信も committer の予定に入れる（「保存せずに閉じる」で取り消せる）。
    /// 閉じたら「ひとつ戻す」への積み（`onSaved`）を外して画面を抱え込まない
    func testStickSendsThroughTheCommitter() throws {
        let stick = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TrunkStickView.swift")
        XCTAssertFalse(stick.contains("places.commit("), "予定の外で送っている（保存せずに閉じても取り消せない）")
        XCTAssertTrue(stick.contains("places.schedule(id, delay: 0) { outcome, closed in"))
        XCTAssertTrue(stick.contains("places.onSaved = nil"), "閉じても onSaved が画面を抱え込む")
    }

    /// 🔴 胴の地（`TrunkSkin`）は押せる（c6865c9a で地ごと押せなくなり、ラベルの少ない人が革の面を押しても
    /// 回す画面が開かなかった）。古びの層だけが押すのを通す。トランクのボタンは枠いっぱいが押せる
    func testTrunkBodyStaysTappable() throws {
        let box = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TrunkBoxView.swift")
        let parts = box.components(separatedBy: "struct TrunkSkin: View {")
        XCTAssertEqual(parts.count, 2)
        let skinBody = parts[1].components(separatedBy: "@ViewBuilder")[0]
        XCTAssertTrue(skinBody.contains("surface(look.surface)"), "TrunkSkin の body が見つからない（見張りが空振り）")
        XCTAssertFalse(skinBody.contains(".allowsHitTesting(false)"), "胴の地がまるごと押せない")
        let main = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TrunkView.swift")
        XCTAssertTrue(main.contains(".contentShape(Rectangle())\n            }\n            .buttonStyle(TrunkPressStyle())"),
                      "トランクのボタンの押せる範囲が絵の層まかせ")
    }

    /// 購入・復元・案内が「別のアカウント」を、回し続けず・Pro にせず・ふつうの字で出す（Linux では描けないので文で）
    func testOtherAccountIsShownAsPlainNote() throws {
        let store = try AppSources.text("Sources/JourneyPhoto/Core/Store/StoreService.swift")
        XCTAssertTrue(store.contains("if let refusal = delivery.refusal { return .refused(refusal) }"), "購入: 反映待ちと言わない")
        XCTAssertTrue(store.contains("if let refusal { return .refused(refusal) }"), "復元")
        let paywall = try AppSources.text("Sources/JourneyPhoto/Features/Pro/PaywallView.swift")
        XCTAssertEqual(paywall.components(separatedBy: "show(PurchaseDelivery.message(for: refusal), error: false)").count - 1, 2,
                       "購入と復元の両方で、赤ではない字で出す")
    }

    /// 🔴 塗り・回数は報酬にも他人への公開にも結ばない（不正の誘因を作らない）。
    /// 行った県の画面の層が、硬貨・バッジ・家具・Pro・サーバーへの書き込みに触れていない
    func testScreensAreNotTiedToRewardsOrServerWrites() throws {
        let forbidden = ["Camper", "Trunk", "BadgeCatalog", "BadgeStatus", "ProStatus", "Purchase", "StoreKit",
                         "environment.camper", "environment.trunk", "environment.api", "environment.social",
                         "environment.profiles", "environment.uploads", "environment.purchases",
                         "URLSession", "APIClient", "authorized("]
        let files = try visitedSources()
        XCTAssertGreaterThanOrEqual(files.count, 6, "行った県の画面が見つからない")
        for (path, text) in files {
            for word in forbidden {
                XCTAssertFalse(text.contains(word), "\(path) が \(word) に触れている（報酬・公開・サーバーと結ばない）")
            }
        }
    }

    /// 2026-12-04（owner「AIに頼むの入力枠で文字を打つ時や変換するとき重い」）: 1字ごとに画面全体（会話、地図、写真、例の札）を
    /// 描き直していた。欄の字は箱（`TextDraft`）に入れ、見張るのは下の欄の部品だけ。画面は箱を見張らずに持つ
    func testTypingRedrawsOnlyTheComposer() throws {
        let screen = try AppSources.text("Sources/JourneyPhoto/Features/Search/AskScreen.swift")
        XCTAssertTrue(screen.contains("@State private var draft = TextDraft()"), "画面が欄の字を持っている（1字ごとに画面全体を描き直す）")
        XCTAssertFalse(screen.contains("@StateObject private var draft"), "画面が欄の字の箱を見張っている（1字ごとに画面全体を描き直す）")
        XCTAssertFalse(screen.contains("@State private var draft = \"\""), "画面が欄の字を持っている（1字ごとに画面全体を描き直す）")
        let field = try XCTUnwrap(screen.range(of: "struct AskComposerField: View {"), "下の欄の部品が無い")
        XCTAssertTrue(screen[field.upperBound...].contains("JPTextField(AskEntry.fieldPrompt, text: $draft.text)"), "欄が下の欄の部品の中に無い")
        XCTAssertEqual(screen.components(separatedBy: "JPTextField(").count - 1, 1, "欄が2つある")
    }

    /// 🔴 進みの見張りはこの行の中だけ。再生器は進みを publish しない（マイページ全体を描き直さない）。
    /// 「動きを減らす」がオンなら 1 秒ごとに飛び飛び
    func testProgressIsReadOnlyInsideTheRow() throws {
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Profile/ProfileBgmLine.swift")
        XCTAssertTrue(view.contains("TimelineView(.animation(minimumInterval: reduceMotion ? Self.reducedProgressInterval"),
                      "進みを行の中の TimelineView で読んでいない・動きを減らすを見ていない")
        XCTAssertTrue(view.contains("player.previewProgress(for: song.previewURL, from: Double(song.startSec ?? 0))"),
                      "進みを流し始めの位置から数えていない")
        XCTAssertGreaterThan(ProfileBgmLine.reducedProgressInterval, ProfileBgmLine.progressInterval)
        let player = try AppSources.text("Sources/JourneyPhoto/Features/Common/MusicPreviewPlayer.swift")
        let published = player.components(separatedBy: "\n").filter { $0.contains("@Published") }
        XCTAssertFalse(published.contains { $0.lowercased().contains("progress") || $0.contains("currentTime") },
                       "進みを publish している（見ている画面が毎回描き直される）")
        let page = try AppSources.text("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        XCTAssertFalse(page.contains("previewProgress"), "マイページ全体が進みを見ている")
    }

    /// 🔴 見本の表示（App Store の画面写真）の間は、ジャケットを外へ読みに行かない（♪ の四角）
    /// （通信の手前の見張り。読めない URL でも nil になるので、見張りが通信より先にあることを読む）
    func testArtworkIsNotLoadedInStoreDemo() throws {
        let file = try AppSources.text("Sources/JourneyPhoto/Features/Stories/SongStickerView.swift")
        let start = try XCTUnwrap(file.range(of: "static func load(_ song: Photo.Song?) async -> UIImage? {"))
        let body = String(file[start.upperBound...])
        let guardAt = try XCTUnwrap(body.range(of: "StoreDemo.allowsImage(url)"), "見本の間もジャケットを読みに行く")
        let fetchAt = try XCTUnwrap(body.range(of: "URLSession.shared.data(for: request)"))
        XCTAssertLessThan(guardAt.lowerBound, fetchAt.lowerBound, "見本の見張りより先に通信している")
    }

    /// 端末の一冊の店を見張るのは旅の記録の札の中だけ（マイページ全体を描き直さない）
    func testDeviceTripsIsObservedOnlyInsideTheTripsTab() throws {
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        XCTAssertFalse(view.contains("@ObservedObject private var deviceTrips"), "マイページ全体が端末の一冊を見張っている")
        XCTAssertTrue(view.contains("private struct MyPageTripsShelf: View {\n    @ObservedObject var deviceTrips: DeviceTripShelfStore"))
        XCTAssertTrue(view.contains("MyPageTripsShelf(deviceTrips: deviceTrips,"))
        XCTAssertTrue(view.contains("PreviewSession.hidesDeviceTrips ? [] : store.books(posted: posted, isMine: true)"),
                      "旅が無いときの見本に端末の旅を出している")
        let preview = try AppSources.text("Sources/JourneyPhoto/Core/Auth/PreviewTripShelf.swift")
        XCTAssertTrue(preview.contains("#else\n        return nil"), "見本の切り替えが Release でも効く")
    }

    /// 評価のお願いの判断の最中は届いた画面を待たせる配線（`reviewDeciding`）と、残った束の出し直し
    func testReviewDecidingIsWired() throws {
        let root = try AppSources.code("Sources/JourneyPhoto/App/RootView.swift")
        XCTAssertTrue(root.contains("reviewDeciding = true\n            defer { reviewDeciding = false }"),
                      "評価のお願いの判断の最中を印にしていない")
        XCTAssertTrue(root.contains("pushPrimerShowing: showPushPrimer, reviewDeciding: reviewDeciding,"),
                      "判断の最中を順番の決まりに渡していない")
        XCTAssertTrue(root.contains("trunkPending: trunkArrivals.blocksReview()"), "残った束が評価をずっと止める")
        XCTAssertTrue(root.contains(".onChange(of: showPushPrimer) { _, showing in\n                if !showing, trunkArrivals.hasPending { offerTrunkArrivalWhenIdle() }"),
                      "通知の説明が閉じても残った束を出し直さない")
        XCTAssertTrue(root.contains(".onChange(of: reviewDeciding) { _, deciding in\n                if !deciding, trunkArrivals.hasPending { offerTrunkArrivalWhenIdle() }"),
                      "評価の判断が終わっても残った束を出し直さない")
        // 2026-11-12: 知らせに「取り消す」を添える（`consumeArrivalUndo`）
        XCTAssertTrue(root.contains("if trunkArrivals.consumeStuckFromArrival() {\n                    toasts.show(notice, undo:"),
                      "届いた画面で貼った知らせを閉じ切ってから出していない")
        let arrived = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/LabelArrivedView.swift")
        XCTAssertFalse(arrived.contains("toasts.show(L(\"トランクに貼りました\""), "届いた画面の上でも知らせを出している（2つ見える）")
    }
}
