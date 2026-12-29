import XCTest
@testable import JourneyPhoto

/// 資料「説明なしで分かるアプリ」（2026-11-12・札 #517）の 1.1.85 束H。
/// 見ても何が起きるか分からない所を、言葉・見える印・⋯ の行で直す。画面は Linux で描けないので、
/// 言葉は純の関数で、置き方は書いてあるもので見る
final class NoGuideNeededTests: XCTestCase {

    // MARK: - 項目6 ホームの札「現像前の旅」

    /// 札の題は旅の名前、眉は何の札か、3行目はどこから見つけたか。「現像」の言葉を札に出さない
    /// （2026-12-11 案3: ホームの札を「旅の下書き」に替えた）
    func testDevelopCardSaysWhatItIs() throws {
        XCTAssertEqual(TripAlbumDraft.eyebrow, "旅の下書きができました")
        XCTAssertEqual(DevelopTrips.cardDetail(limited: false), "写真アプリから見つけました")
        XCTAssertEqual(DevelopTrips.cardDetail(limited: true), "選んで許可した写真の中から見つけました")
        XCTAssertFalse(TripAlbumDraft.eyebrowSpoken.contains("現像"))
        let card = try AppSources.text("Sources/JourneyPhoto/Features/Gallery/HomeTripDraftCard.swift")
        XCTAssertTrue(card.contains("Text(DeviceTrips.tripTitle(of: trip, name: name))"), "札の題が旅の名前でない")
        XCTAssertTrue(card.contains("Text(eyebrow: TripAlbumDraft.eyebrow(for: trip))"))
        // 今日撮った写真の一冊は眉だけ替える（2026-12-21・`TodayDraft`）
        let trip = LibraryTrip(id: "a1", shots: [], start: Date(), end: Date(), days: [], center: nil, timeZone: .current)
        let today = LibraryTrip(id: TodayDraft.idPrefix + "2026-12-21", shots: [], start: Date(), end: Date(), days: [],
                                center: nil, timeZone: .current)
        XCTAssertEqual(TripAlbumDraft.eyebrow(for: trip), "旅の下書きができました")
        XCTAssertEqual(TripAlbumDraft.eyebrow(for: today), "今日撮った写真")
        for path in ["Sources/JourneyPhoto/Features/Gallery/HomeTopCardView.swift",
                     "Sources/JourneyPhoto/Features/Gallery/HomeTripDraftCard.swift"] {
            XCTAssertNil(try AppSources.text(path).range(of: #"L\("[^"]*現像"#, options: .regularExpression),
                         "ホームの札の字に「現像」が残っている")
        }
    }

    // MARK: - 項目7 写真の編集の「元の写真」

    /// 写真の下の「元の写真」は**触れたらすぐ**元の写真（写真の長押しのように待たない）。離したら戻る
    func testOriginalButtonComparesWhileHeld() {
        var screen = PhotoEditScreen(original: PhotoRecipe(exposure: 0.4))
        XCTAssertFalse(screen.showsBeforeLabel)
        screen.press(.hold)
        XCTAssertTrue(screen.showsBeforeLabel, "印に触れても元の写真が出ない")
        XCTAssertEqual(screen.displayed, .identity, "出すのは元の写真（無編集）")
        screen.press(.ended)
        XCTAssertFalse(screen.showsBeforeLabel, "離しても元の写真のまま")
        XCTAssertEqual(screen.displayed, screen.current)
        XCTAssertEqual(PhotoEditScreen.originalButtonLabel, "元の写真")
    }

    /// 説明の一言に頼らず、見えるボタンを置く。2026-12-29 に写真の右下から写真のすぐ下の段へ移した（写真の上には置かない）。
    /// 写真の長押し（近道）は残す
    func testPhotoEditShowsTheOriginalButtonInsteadOfTheHint() throws {
        let files = try ["PhotoEditMiddleRow", "PhotoEditPhotoArea"].map {
            try AppSources.text("Sources/JourneyPhoto/Features/Upload/\($0).swift")
        }
        let row = files[0], photo = files[1]
        XCTAssertTrue(row.contains("screen.press(now ? .hold : .ended)"), "押している間だけ元の写真、になっていない")
        XCTAssertTrue(row.contains(".frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)"),
                      "「元の写真」の当たりが 44 でない")
        XCTAssertFalse(photo.contains("originalButton"), "写真の上に「元の写真」が戻っている")
        XCTAssertTrue(photo.contains("onHold: { screen.press($0 ? .hold : .ended) }"), "写真の長押しの近道が無くなった")
    }

    // MARK: - 項目9 写真の詳細の ⋯ にピン留め

    func testPinMenuWording() {
        XCTAssertEqual(ProfilePinMenu.title(pinned: false), "プロフィールの先頭にピン留め")
        XCTAssertEqual(ProfilePinMenu.title(pinned: true), "ピン留めを解除")
        XCTAssertEqual(ProfilePinMenu.done(pinned: true), "プロフィールの先頭にピン留めしました")
    }

    /// 自分の写真の ⋯ に行がある。今の一覧が分かるまで出さない。マイページの長押し（近道）は残す。
    /// 変えたらマイページの並びもそろえる
    func testPhotoDetailMenuCanPin() throws {
        let detail = try AppSources.text("Sources/JourneyPhoto/Features/PhotoDetail/PhotoDetailView.swift")
        guard let mine = detail.range(of: "            if isMine {\n                // **Menu の中に NavigationLink を置かない。**"),
              let other = detail.range(of: "            } else {\n                // **通報とブロックは1タップで届くところに置く**") else {
            return XCTFail("⋯ の自分の写真の節が見つからない")
        }
        let own = String(detail[mine.upperBound..<other.lowerBound])
        XCTAssertTrue(own.contains("if let pinnedIds = myPinnedIds {"), "自分の写真の ⋯ にピン留めが無い")
        XCTAssertTrue(own.contains("await setPinnedHere(!pinned)"))
        XCTAssertTrue(detail.contains("owner.userId == me"), "人のプロフィールの一覧でピンの向きを決めている")
        XCTAssertTrue(detail.contains("try await environment.profiles.setPinned(photoId: photoId, pinned: pin)"))
        XCTAssertTrue(detail.contains("auth.noteProfileChanged()"), "変えたことをマイページへ知らせていない")

        let myPage = try AppSources.text("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        XCTAssertTrue(myPage.contains("if let ids = fresh.pinnedPhotoIds, ids != pinnedIds {"),
                      "プロフィールを読み直してもピンの並びが変わらない")
        XCTAssertTrue(myPage.contains("Task { await model.setPinned(photo.id, pinned: !pinned) }"), "長押しの近道が無くなった")
    }

    // MARK: - 項目22 参加したアルバムを一覧から消す

    /// 払うだけだった「一覧から消す」を、右の「…」にも置く（自分のアルバムと同じ形）。払いも近道で残す
    func testJoinedAlbumHasVisibleMenu() throws {
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Albums/AlbumsView.swift")
        XCTAssertTrue(view.contains("joinedMenu(entry)"), "参加しているアルバムの行に「…」が無い")
        guard let start = view.range(of: "private func joinedMenu(") else { return XCTFail("joinedMenu が無い") }
        let menu = String(view[start.lowerBound...].prefix(900))
        XCTAssertTrue(menu.contains("joined.forget(id: entry.id)"), "「…」から一覧から消せない")
        XCTAssertTrue(menu.contains(#"L("一覧から消す", "Remove")"#))
        XCTAssertTrue(menu.contains(".frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)"), "「…」の当たりが 44 でない")
        XCTAssertEqual(view.components(separatedBy: "joined.forget(id: entry.id)").count - 1, 2,
                       "払いの近道か「…」のどちらかが無い")
    }

    // MARK: - 項目16 ≡ の乗車券の行の一言

    /// 「入り切り」をやめ、押すと何ができるかで言う。オンの人には「オフにする」
    func testPassMenuNoteSaysWhatHappens() throws {
        XCTAssertEqual(PassTicket.menuNote(enabled: false), "届いた乗車券を見る、オンにする")
        XCTAssertEqual(PassTicket.menuNote(enabled: true), "届いた乗車券を見る、オフにする")
        let menu = try AppSources.text("Sources/JourneyPhoto/Features/Common/SiteMenuView.swift")
        XCTAssertTrue(menu.contains("note: PassTicket.menuNote(enabled: pass.settings.enabled)"),
                      "≡ の乗車券の行が一言を使っていない")
        XCTAssertFalse(menu.contains("入り切り\", "), "≡ の行に「入り切り」が残っている")
    }
}
