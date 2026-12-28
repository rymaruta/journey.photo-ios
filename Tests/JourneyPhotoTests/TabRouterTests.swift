import XCTest
@testable import JourneyPhoto

/// 下の「ホーム」をもう一度押したら、ホームのフィードが一番上へ戻る合図。
/// 「マップ」をもう一度押したら、地図が現在地へ戻る合図。
@MainActor
final class TabRouterTests: XCTestCase {

    /// 🔴 **選ばれている「ホーム」を押したときだけ合図を出す。**
    /// 別の札から来たときに出すと、ホームを開き直すたびに勝手に上へ飛ぶ
    func testOnlyReselectingHomeAsksToScrollToTop() async {
        let router = TabRouter()
        router.tabTapped(.home, alreadySelected: false)   // 別の札からホームへ
        router.tabTapped(nil, alreadySelected: true)      // 探すを開いたまま探す
        XCTAssertEqual(router.homeTopRequests, 0)

        router.tabTapped(.home, alreadySelected: true)
        XCTAssertEqual(router.homeTopRequests, 1)
        XCTAssertEqual(router.mapLocateRequests, 0)
    }

    /// **回数で伝える。** 真偽値だと2回目に「変わっていない」と見なされて効かない
    func testEveryReselectCounts() async {
        let router = TabRouter()
        router.tabTapped(.home, alreadySelected: true)
        router.tabTapped(.home, alreadySelected: true)
        XCTAssertEqual(router.homeTopRequests, 2)
    }

    /// 🔴 **選ばれている「マップ」を押したときだけ現在地へ。** 別の札から
    /// 地図へ来たときに出すと、指で動かして見ていた場所から引き戻す。
    /// ホームの合図とは別の数で伝える（取り違えるとホームが上へ飛ぶ）
    func testOnlyReselectingMapAsksForCurrentLocation() async {
        let router = TabRouter()
        router.mapRootOnScreen = true
        router.tabTapped(.map, alreadySelected: false)    // 別の札から地図へ
        XCTAssertEqual(router.mapLocateRequests, 0)

        router.tabTapped(.map, alreadySelected: true)
        router.tabTapped(.map, alreadySelected: true)
        XCTAssertEqual(router.mapLocateRequests, 2)
        XCTAssertEqual(router.homeTopRequests, 0)
    }

    /// 🔴 **詳細を開いたまま押した1回目は、現在地へは行かない**（iOS が
    /// 地図まで戻すだけ）。押した瞬間に見るので、戻りで地図の `onAppear` が
    /// 先に走っても1回で両方は起きない
    func testReselectWithDetailPushedOnlyGoesBack() async {
        let router = TabRouter()
        router.mapRootOnScreen = false
        router.tabTapped(.map, alreadySelected: true)
        XCTAssertEqual(router.mapLocateRequests, 0)

        router.mapRootOnScreen = true   // 地図まで戻った
        router.tabTapped(.map, alreadySelected: true)
        XCTAssertEqual(router.mapLocateRequests, 1)
    }

    /// 🔴 **ログアウトや人の切り替えのときだけ、積み重ねを根から作り直す**（前の人あての写真を、積んだ画面に残さない）。
    /// ログインしていない人のログインと起動の確認（nil から）、根が見えている回は、見ている場所を残す
    func testStackResetsOnlyWhenAPersonLeaves() async {
        func resets(_ owner: String?, _ to: String?, expiry: Bool = false, root: Bool = false) -> Bool {
            TabRouter.resetsStack(owner: owner, to: to, byExpiry: expiry, rootOnScreen: root)
        }
        XCTAssertTrue(resets("a", nil), "ログアウトしても積んだ画面が残る")
        XCTAssertTrue(resets("a", "b"), "別の人になっても積んだ画面が残る")
        XCTAssertFalse(resets(nil, "a"), "ログインや起動の確認で見ていた場所を失う")
        XCTAssertFalse(resets("a", "a"))
        XCTAssertFalse(resets("a", nil, root: true), "見えている根を作り直す")
    }

    /// **期限切れでは積んだ画面を閉じない**（書いている途中の投稿ごと閉じない）。同じ人が入り直せばそのまま、
    /// 別の人が入ったらそのとき作り直す
    func testExpiryKeepsTheStackUntilSomeoneElseSignsIn() async {
        func change(_ owner: String?, _ to: String?, _ expiry: Bool) -> (Bool, String?) {
            (TabRouter.resetsStack(owner: owner, to: to, byExpiry: expiry, rootOnScreen: false),
             TabRouter.stackOwner(owner, to: to, byExpiry: expiry))
        }
        let (closed, owner) = change("a", nil, true)
        XCTAssertFalse(closed, "期限切れで書きかけの画面が閉じる")
        XCTAssertEqual(owner, "a")
        XCTAssertFalse(change(owner, "a", false).0, "同じ人が入り直したのに閉じる")
        XCTAssertTrue(change(owner, "b", false).0, "別の人に前の人あての写真が残る")
        XCTAssertNil(change("a", nil, false).1, "自分で抜けたあとは誰の画面でもない")
    }

    /// 🔴 前に出ていない札は、前に出たときに1回だけ作り直す（見えないまま作り直すと、次に開いた画面が読めなくなった）
    func testHiddenTabIsRebuiltOnceWhenItComesForward() async {
        var resets = StackResets<RootView.Tab>()
        XCTAssertTrue(resets.ask(.home, selected: .home), "前にある札を作り直さない")
        XCTAssertFalse(resets.ask(.search, selected: .home), "見えていない札をその場で作り直した")
        XCTAssertFalse(resets.arrive(at: .map))
        XCTAssertTrue(resets.arrive(at: .search), "前に出ても前の人の画面のまま")
        XCTAssertFalse(resets.arrive(at: .search), "開くたびに作り直す")
    }

    /// 下の札と合図の対応。取り違えると「マップ」でホームが上へ飛ぶ
    func testTabsMapToTheirReselectSignal() async {
        XCTAssertEqual(RootView.Tab.home.reselectable, .home)
        XCTAssertEqual(RootView.Tab.map.reselectable, .map)
        XCTAssertEqual(RootView.Tab.search.reselectable, .search)
        XCTAssertNil(RootView.Tab.post.reselectable)
        XCTAssertNil(RootView.Tab.mypage.reselectable)
    }

    /// 2026-11-14（点検「画面と手ざわり」）: **探すを開いたまま「探す」を押し直したら、字を打てるようにする合図。**
    /// 別の札から来た回・詳細を積んでいた回（iOS が根へ戻すだけ）は出さない。ホームと地図の合図とは別の数
    func testReselectingSearchAtRootAsksToFocusField() async {
        let router = TabRouter()
        router.searchRootOnScreen = true
        router.tabTapped(.search, alreadySelected: false)   // 別の札から探すへ
        XCTAssertEqual(router.searchFocusRequests, 0)

        router.searchRootOnScreen = false                   // 詳細を積んでいる
        router.tabTapped(.search, alreadySelected: true)
        XCTAssertEqual(router.searchFocusRequests, 0)

        router.searchRootOnScreen = true                    // 根へ戻った
        router.tabTapped(.search, alreadySelected: true)
        router.tabTapped(.search, alreadySelected: true)
        XCTAssertEqual(router.searchFocusRequests, 2)
        XCTAssertEqual(router.homeTopRequests, 0)
        XCTAssertEqual(router.mapLocateRequests, 0)
        XCTAssertEqual(router.searchRequests, 0, "見出しの「探す」の数とは分ける（RootView が札を移す合図）")
    }

    /// 探すの画面が合図を受けて、頭へ戻して探す口に焦点を当てること（画面は Linux で描けないので書いてあるもので見る）
    func testSearchViewFocusesFieldOnReselect() async throws {
        let text = try AppSources.text("Sources/JourneyPhoto/Features/Search/SearchView.swift")
        guard let start = text.range(of: ".onChange(of: tabRouter.searchFocusRequests)") else {
            return XCTFail("探すが `searchFocusRequests` を受けていない")
        }
        let body = String(text[start.upperBound...].prefix(400))
        XCTAssertTrue(body.contains("proxy.scrollTo(Self.resultsTopID"), "頭へ戻していない")
        XCTAssertTrue(body.contains("fieldFocused = true"), "探す口に焦点を当てていない")
        XCTAssertTrue(text.contains("tabRouter.searchRootOnScreen = true"))
        XCTAssertTrue(text.contains("tabRouter.searchRootOnScreen = false"))
    }

    /// 見出しの「探す」・メニューの「撮影地マップ」・見出しの「メニュー」は
    /// **それぞれ別の数で**伝える（1つにまとめると、どこへ移るか取り違える）
    func testHeaderAndMenuRoutesCountSeparately() async {
        let router = TabRouter()
        router.openSearch()
        router.openSearch()
        router.openMap()
        router.openMenu()
        XCTAssertEqual(router.searchRequests, 2)
        XCTAssertEqual(router.mapRequests, 1)
        XCTAssertEqual(router.menuRequests, 1)
        XCTAssertEqual(router.myPageRequests, 0)
    }

    /// 探すの0件の出口は語を地図へ渡す。地図は一度だけ受け取り、
    /// 語なしで開き直した回に古い語が残らない。空の語は地図の語を消す合図
    func testOpenMapCarriesQueryOnce() async {
        let router = TabRouter()
        router.openMap(query: "  京都 ")
        XCTAssertEqual(router.mapRequests, 1)
        XCTAssertEqual(router.takePendingMapQuery(rootOnScreen: true), "京都")
        XCTAssertNil(router.takePendingMapQuery(rootOnScreen: true))

        router.openMap(query: "奈良")
        router.openMap()
        XCTAssertEqual(router.mapRequests, 3)
        XCTAssertNil(router.takePendingMapQuery(rootOnScreen: true))

        // 空の語は「地図の前の語を消す」として渡す（タグで探した0件から）。語なし（nil）とは分ける
        router.openMap(query: "   ")
        XCTAssertEqual(router.takePendingMapQuery(rootOnScreen: true), "")
        router.openMap(query: "")
        XCTAssertEqual(router.takePendingMapQuery(rootOnScreen: true), "")
    }

    /// 地図に詳細を積んでいる間は渡さず残し、根に戻ったときに渡す
    /// （積んだまま絞ると、押した元の行が消えて詳細が黙って閉じる）
    func testPendingMapQueryWaitsForMapRoot() async {
        let router = TabRouter()
        router.openMap(query: "京都")
        XCTAssertNil(router.takePendingMapQuery(rootOnScreen: false))
        XCTAssertEqual(router.pendingMapQuery, "京都")
        XCTAssertEqual(router.takePendingMapQuery(rootOnScreen: true), "京都")
    }

    /// 人が下の札を押したら、残っていた語は捨てる（どの札でも・同じ札の押し直しでも）。
    /// 普通に「マップ」を開いた回に、前の語があとから当たらない
    func testTabTapDiscardsPendingMapQuery() async {
        let router = TabRouter()
        router.openMap(query: "京都")
        router.tabTapped(.map, alreadySelected: false)
        XCTAssertNil(router.takePendingMapQuery(rootOnScreen: true))

        router.openMap(query: "奈良")
        router.tabTapped(nil, alreadySelected: false)
        XCTAssertNil(router.takePendingMapQuery(rootOnScreen: true))

        // 地図の根を見ているときの押し直し（現在地へ）も捨てる
        router.mapRootOnScreen = true
        router.openMap(query: "神戸")
        router.tabTapped(.map, alreadySelected: true)
        XCTAssertNil(router.takePendingMapQuery(rootOnScreen: true))
    }

    /// 詳細を積んだ地図で「マップ」を押し直した回は捨てない。iOS が根まで戻し、
    /// その `onAppear` で待っていた語を受け取る
    func testTabTapBackToMapRootKeepsPendingMapQuery() async {
        let router = TabRouter()
        router.mapRootOnScreen = false
        router.openMap(query: "京都")
        router.tabTapped(.map, alreadySelected: true)
        XCTAssertEqual(router.mapLocateRequests, 0)
        XCTAssertEqual(router.takePendingMapQuery(rootOnScreen: true), "京都")
    }

    /// フォロー中0人の「写真を見に行く」: ホームに積まれた一覧からなら根まで戻す。
    /// 別の札、シートの中、ふつうの `openHome` では、ホームの位置を残す
    func testHomeRootResetOnlyFromHomeStack() async {
        let router = TabRouter()
        router.openHomeRoot()
        XCTAssertEqual(router.homeRequests, 1)
        XCTAssertTrue(router.takeHomeRootReset(homeSelected: true, covered: false), "ホームに積まれた一覧で押しても何も起きない")
        XCTAssertFalse(router.takeHomeRootReset(homeSelected: true, covered: false), "次の回まで残る")

        router.openHome()
        XCTAssertFalse(router.takeHomeRootReset(homeSelected: true, covered: false), "ふつうの回でホームの位置を失う")
        router.openHomeRoot()
        XCTAssertFalse(router.takeHomeRootReset(homeSelected: false, covered: false), "マイページから来てホームの位置を失う")
        router.openHomeRoot()
        XCTAssertFalse(router.takeHomeRootReset(homeSelected: true, covered: true), "シートから来てホームの位置を失う")
        router.openHome()
        XCTAssertFalse(router.takeHomeRootReset(homeSelected: true, covered: false), "使わなかった合図が後の回に残る")
    }

    /// カバーを選ぶシートの「写真を投稿する」: メニューの中の編集では出さない（移ると、保存していない編集が消える）
    func testCoverPostActionOnlyWhereReachable() async {
        let router = TabRouter()
        var closed = 0
        XCTAssertNil(router.postAction(reachable: false) { closed += 1 }, "編集を失うボタンが出る")
        router.postAction(reachable: true) { closed += 1 }?()
        XCTAssertEqual(closed, 1, "シートを閉じずに移る")
        XCTAssertEqual(router.postRequests, 1)
        XCTAssertEqual(router.takePendingPost(), .photo)
    }
}
