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

    /// 人のページは公開写真だけの口（`othersSummary`・`othersShelf`）を、ブロックの印つきで通す。
    /// 写真の一覧（`model.photos`）から直に作らない
    func testUserProfileWiresPublicOnlyRecord() throws {
        let user = try AppSources.text("Sources/JourneyPhoto/Features/Profile/UserProfileView.swift")
        // 2026-10-28: 計算は控え（`OthersTravelMemo`）を通す。控えの中は同じ公開写真だけの口
        XCTAssertTrue(user.contains("travelMemo.othersSummary(shownPhotos, blocked: isBlocked)"))
        XCTAssertTrue(user.contains("travelMemo.othersShelf(shownPhotos, blocked: isBlocked)"))
        let memo = try AppSources.text("Sources/JourneyPhoto/Features/Profile/ProfileTabPager.swift")
        XCTAssertTrue(memo.contains("ProfileTravelRecord.othersSummary(photos, blocked: blocked)"))
        XCTAssertTrue(memo.contains("ProfileTravelRecord.othersShelf(photos, blocked: blocked)"))
        XCTAssertFalse(user.contains("TravelDistance.total(of: model.photos)"), "限定の写真まで数える")
        XCTAssertFalse(user.contains("TripBook.shelfTrips(from: model.photos)"), "限定の写真まで束ねる")
    }
}
