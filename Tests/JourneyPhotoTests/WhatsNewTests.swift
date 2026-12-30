import XCTest
@testable import JourneyPhoto

/// 「新しくなったこと」（2026-10-04）。新しいインストールには出さない・更新して初めての起動で1回だけ・
/// 2回目は出さない・同梱の JSON が読める。
@MainActor
final class WhatsNewTests: XCTestCase {

    private func defaults() -> UserDefaults {
        UserDefaults(suiteName: "whatsnew-\(UUID().uuidString)")!
    }

    private func release(_ version: String) -> WhatsNew.Release {
        WhatsNew.Release(version: version, items: [
            WhatsNew.Item(symbol: "star", title: .init(ja: "題 \(version)", en: "Title"),
                          detail: .init(ja: "説明", en: "Detail"), destination: nil),
        ])
    }

    // MARK: - 出すかどうか

    /// 🔴 **新しくインストールした人には出さない**（見た版も規約の同意も無い）
    func testFreshInstallDoesNotShow() async {
        let d = defaults()
        let gate = WhatsNewGate(defaults: d, current: "1.0.67", releases: [release("1.0.67")])
        XCTAssertFalse(gate.shouldPresent)
        // いまの版を覚える（次の更新で「前から使っていた人」として出せるように）
        XCTAssertEqual(d.string(forKey: WhatsNewGate.seenKey), "1.0.67")
    }

    /// 新しいインストールの次の起動（規約に同意した後）でも出さない
    func testFreshInstallSecondLaunchDoesNotShow() async {
        let d = defaults()
        _ = WhatsNewGate(defaults: d, current: "1.0.67", releases: [release("1.0.67")])
        d.set(1, forKey: WhatsNewGate.consentKey)
        XCTAssertFalse(WhatsNewGate(defaults: d, current: "1.0.67", releases: [release("1.0.67")]).shouldPresent)
    }

    /// 🔴 **この仕組みより前の版から更新した人には出す**（見た版は無いが、規約に同意済み）
    func testUpdateFromBeforeThisFeatureShowsOnce() async {
        let d = defaults()
        d.set(1, forKey: WhatsNewGate.consentKey)
        let gate = WhatsNewGate(defaults: d, current: "1.0.67", releases: [release("1.0.67"), release("1.0.50")])
        XCTAssertTrue(gate.shouldPresent)
        // 何版前から来たか分からないので、一番新しい版だけ
        XCTAssertEqual(gate.pending.map(\.version), ["1.0.67"])
        gate.markSeen()
        XCTAssertFalse(gate.shouldPresent)
        XCTAssertEqual(d.string(forKey: WhatsNewGate.seenKey), "1.0.67")
    }

    /// 🔴 **2回目は出さない**（出した版を覚えている）
    func testSecondLaunchAfterSeeingDoesNotShow() async {
        let d = defaults()
        d.set(1, forKey: WhatsNewGate.consentKey)
        WhatsNewGate(defaults: d, current: "1.0.67", releases: [release("1.0.67")]).markSeen()
        XCTAssertFalse(WhatsNewGate(defaults: d, current: "1.0.67", releases: [release("1.0.67")]).shouldPresent)
    }

    /// 前に見た版より後の分だけ出す。飛ばして更新した人には、飛ばした版の分も新しい順に
    func testUpdateShowsReleasesAfterSeenVersion() async {
        let d = defaults()
        d.set("1.0.9", forKey: WhatsNewGate.seenKey)
        let gate = WhatsNewGate(defaults: d, current: "1.0.12",
                                releases: WhatsNew.decode(json(["1.0.9", "1.0.10", "1.0.12"])))
        // 数の比較（文字で比べると "1.0.10" < "1.0.9" になる）
        XCTAssertEqual(gate.pending.map(\.version), ["1.0.12", "1.0.10"])
    }

    /// 版が変わっても新しい項目が無ければ出さない（覚えて終わり）
    func testUpdateWithoutNewItemsDoesNotShow() async {
        let d = defaults()
        d.set("1.0.67", forKey: WhatsNewGate.seenKey)
        let gate = WhatsNewGate(defaults: d, current: "1.0.68", releases: [release("1.0.67")])
        XCTAssertFalse(gate.shouldPresent)
        XCTAssertEqual(d.string(forKey: WhatsNewGate.seenKey), "1.0.68")
    }

    func testVersionComparisonIsNumeric() async {
        XCTAssertTrue(WhatsNew.isNewer("1.0.10", than: "1.0.9"))
        XCTAssertTrue(WhatsNew.isNewer("1.1", than: "1.0.99"))
        XCTAssertFalse(WhatsNew.isNewer("1.0.0", than: "1.0"))
        XCTAssertFalse(WhatsNew.isNewer("1.0.5", than: "1.0.5"))
    }

    // MARK: - JSON

    private func json(_ versions: [String]) -> Data {
        let releases = versions.map {
            #"{"version":"\#($0)","items":[{"symbol":"star","title":{"ja":"a","en":"b"},"detail":{"ja":"c","en":"d"}}]}"#
        }
        return Data(#"{"releases":[\#(releases.joined(separator: ","))]}"#.utf8)
    }

    /// 知らない行き先は説明だけにする（古いアプリが新しい JSON を読んでも落ちない）・空の版は捨てる
    func testDecodeIsLenient() async {
        let data = Data(#"""
        {"releases":[
          {"version":"2.0.0","items":[]},
          {"version":"1.0.1","items":[
            {"symbol":"map","title":{"ja":"地図","en":"Map"},"detail":{"ja":"説明","en":"Detail"},"destination":"map"},
            {"symbol":"star","title":{"ja":"星","en":"Star"},"detail":{"ja":"説明","en":"Detail"},"destination":"somewhere-new"}
          ]}
        ]}
        """#.utf8)
        let releases = WhatsNew.decode(data)
        XCTAssertEqual(releases.map(\.version), ["1.0.1"])
        XCTAssertEqual(releases.first?.items.map(\.destination), [.map, nil])
        XCTAssertEqual(WhatsNew.decode(Data("not json".utf8)), [])
    }

    // MARK: - 同梱の中身

    private func bundled() throws -> [WhatsNew.Release] {
        WhatsNew.decode(try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json"))
    }

    /// 🔴 **ためこまない**（2026-12-30 owner「増えすぎてるからまとめたい」。93版、310項目まで増えていた）。
    /// 1つの版に7項目まで、全部で30項目まで。落ちたら、古い項目を減らすか、細かい項目を外す
    func testBundledStaysShort() async throws {
        let all = try bundled()
        XCTAssertFalse(all.isEmpty, "読めないと黙って何も出なくなる")
        for release in all {
            XCTAssertLessThanOrEqual(release.items.count, 7, "\(release.version) の項目が多すぎる")
            XCTAssertNotNil(release.date, "\(release.version) に日付が無い")
            XCTAssertEqual(Set(release.items.map(\.symbol)).count, release.items.count, "\(release.version) の記号が重なっている")
        }
        XCTAssertLessThanOrEqual(all.reduce(0) { $0 + $1.items.count }, 30, "「新しくなったこと」がたまっている")
        XCTAssertEqual(Set(all.map(\.version)).count, all.count, "版が重なっている")
        // 日付は版の順に並ぶ（履歴の月のかたまりが前後しない）
        let days = all.compactMap(\.date).map { $0.year * 10_000 + $0.month * 100 + $0.day }
        XCTAssertEqual(days, days.sorted(by: >))
    }

    /// 文は両方の言語があり、中黒と、画面に出さない言葉を使わない
    func testBundledWording() async throws {
        for item in try bundled().flatMap(\.items) {
            for text in [item.title.ja, item.title.en, item.detail.ja, item.detail.en] {
                XCTAssertFalse(text.isEmpty, item.title.ja)
                for word in ["・", "·", "撮りどき", "捨て", "撮影スポット", "注目スポット", "撮影地ガイド", "作例"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
        }
    }

    /// 画面の札や見出しと同じ名前で案内する
    func testBundledUsesTheNamesOnScreen() async throws {
        let items = try bundled().flatMap(\.items)
        func detail(_ symbol: String, _ title: String) throws -> WhatsNew.Localized {
            try XCTUnwrap(items.first { $0.symbol == symbol && $0.title.ja == title }, title).detail
        }
        let edit = try detail("slider.horizontal.3", "写真の編集が2つの形に")
        for mode in PhotoEditMode.allCases {
            XCTAssertTrue(edit.ja.contains("「\(mode.label(in: "ja"))」"), edit.ja)
            XCTAssertTrue(edit.en.contains("\(mode.label(in: "en")):"), edit.en)
        }
        XCTAssertTrue(try detail("clock", "行く前に、時間と料金が分かる").ja.contains("「\(SpotVisitText.title)」"))
    }

    /// 🔴 書いていない版に上げても、印は出ずに「見た版」だけが進む（細かい更新は知らせない）
    func testUpdateToAnUnlistedVersionStaysQuiet() async throws {
        let all = try bundled()
        XCTAssertFalse(all.contains { $0.version == "1.7.10" })
        let d = defaults()
        d.set("1.7.9", forKey: WhatsNewGate.seenKey)
        let gate = WhatsNewGate(defaults: d, current: "1.7.10", releases: all.filter { !WhatsNew.isNewer($0.version, than: "1.7.10") })
        XCTAssertFalse(gate.shouldPresent)
        XCTAssertEqual(gate.presentation, .none)
        XCTAssertEqual(d.string(forKey: WhatsNewGate.seenKey), "1.7.10")
    }

    /// 🔴 1.6.34 の人には、12月の分だけが1回出る
    func testUpdateFrom1634ShowsDecemberOnce() async throws {
        // 後の版の項目を足しても、この版の時点の中身で見る
        let all = try bundled().filter { !WhatsNew.isNewer($0.version, than: "1.7.10") }
        let d = defaults()
        d.set("1.6.34", forKey: WhatsNewGate.seenKey)
        let gate = WhatsNewGate(defaults: d, current: "1.7.10", releases: all)
        XCTAssertEqual(gate.pending.map(\.version), ["1.7.7"])
        XCTAssertEqual(gate.pending.compactMap(\.date).map(\.month), [12])
        XCTAssertEqual(gate.presentation, .badge)
        gate.markSeen()
        XCTAssertFalse(gate.shouldPresent)
        XCTAssertFalse(WhatsNewGate(defaults: d, current: "1.7.10", releases: all).shouldPresent, "読んだのにもう一度出る")
        XCTAssertFalse(WhatsNewGate(defaults: d, current: "1.7.11", releases: all).shouldPresent, "次の版で同じ項目がもう一度出る")
    }

    /// 履歴は月ごとに1かたまり。いちばん新しい月は見出し無し
    func testBundledHistoryIsGroupedByMonth() async throws {
        let all = try bundled().filter { !WhatsNew.isNewer($0.version, than: "1.7.10") }
        let endOf2026 = Date(timeIntervalSince1970: 1_798_600_000) // 2026-12-30
        let sections = WhatsNew.sections(all, mode: .history, now: endOf2026, english: false)
        // 月の並びは書き並べない（古い項目を減らしても落ちない。見出しの形は `testHistoryGroupsReleasesByMonth`）
        let months = all.compactMap(\.date).map(\.month).reduce(into: [Int]()) { if $0.last != $1 { $0.append($1) } }
        XCTAssertEqual(sections.map(\.heading), [nil] + months.dropFirst().map { "\($0)月" })
        XCTAssertEqual(Set(sections.map(\.id)).count, sections.count, "同じ月が2つに分かれている")
        XCTAssertEqual(sections.flatMap(\.items), all.flatMap(\.items))
    }

    // MARK: - 日付と履歴（2026-10-18 owner「過去の履歴を見れるようにしたい」）

    private func dated(_ version: String, _ date: String?) -> String {
        let field = date.map { #","date":"\#($0)""# } ?? ""
        return #"{"version":"\#(version)"\#(field),"items":[{"symbol":"star","title":{"ja":"a","en":"b"},"detail":{"ja":"c","en":"d"}}]}"#
    }

    /// 🔴 **日付は任意。** ある・無い・壊れた値のどれでも版は捨てない（壊れた日付だけ無視）
    func testReleaseDateIsOptionalAndLenient() async throws {
        let data = Data(#"""
        {"releases":[
          \#(dated("1.0.9", "2026-10-10")),
          \#(dated("1.0.8", nil)),
          \#(dated("1.0.7", "2026-02-30")),
          \#(dated("1.0.6", "10/04/2026")),
          \#(dated("1.0.5", "2026-1-4")),
          {"version":"1.0.4","date":20261004,"items":[{"symbol":"star","title":{"ja":"a","en":"b"},"detail":{"ja":"c","en":"d"}}]},
          {"version":"1.0.3","date":null,"items":[{"symbol":"star","title":{"ja":"a","en":"b"},"detail":{"ja":"c","en":"d"}}]}
        ]}
        """#.utf8)
        let releases = WhatsNew.decode(data)
        XCTAssertEqual(releases.map(\.version), ["1.0.9", "1.0.8", "1.0.7", "1.0.6", "1.0.5", "1.0.4", "1.0.3"])
        XCTAssertEqual(releases.first?.date, WhatsNew.Day(year: 2026, month: 10, day: 10))
        XCTAssertEqual(releases.dropFirst().map(\.date), Array(repeating: nil, count: 6))
        XCTAssertNil(WhatsNew.Day("２０２６-10-10"))
        XCTAssertNil(WhatsNew.Day("2026-13-01"))
        XCTAssertEqual(WhatsNew.Day("2024-02-29"), WhatsNew.Day(year: 2024, month: 2, day: 29))
        XCTAssertNil(WhatsNew.Day("2025-02-29"))
        // 🔴 数で作る口も暦に無い日を作らない（月の表を範囲の外で引いて落ちていた）
        XCTAssertNil(WhatsNew.Day(year: 2026, month: 0, day: 1))
        XCTAssertNil(WhatsNew.Day(year: 2026, month: 13, day: 1))
        XCTAssertNil(WhatsNew.Day(year: 2026, month: 2, day: 30))
        XCTAssertNil(WhatsNew.Day(year: 2026, month: 1, day: 0))
    }

    private let now = Date(timeIntervalSince1970: 1_792_300_000) // 2026-10 の半ば

    /// 🔴 **履歴は新しい順で、同じ月の版は1かたまり。** 最新の月は見出し無しで上、2つ目からは「10月」。
    /// 今年でなければ年も付ける。日付の無い版は版の番号で1かたまり（JSON の並びに頼らない）
    func testHistoryGroupsReleasesByMonth() async {
        let data = Data(#"""
        {"releases":[\#(dated("1.0.67", "2026-10-04")),\#(dated("1.1.72", "2026-11-07")),\#(dated("1.0.82", "2026-10-10")),
        \#(dated("1.1.99", "2026-11-16")),\#(dated("1.0.73", nil)),\#(dated("0.9.1", "2025-11-20")),\#(dated("0.9.0", "2025-11-01"))]}
        """#.utf8)
        let releases = WhatsNew.decode(data)
        let ja = WhatsNew.sections(releases, mode: .history, now: now, english: false)
        XCTAssertEqual(ja.map(\.id), ["2026-11", "2026-10", "1.0.73", "2025-11"])
        XCTAssertEqual(ja.map(\.heading), [nil, "10月", "1.0.73", "2025年11月"])
        XCTAssertEqual(ja.map(\.items.count), [2, 2, 1, 2])
        let en = WhatsNew.sections(releases, mode: .history, now: now, english: true)
        XCTAssertEqual(en.map(\.heading), [nil, "October", "1.0.73", "November 2025"])
        // 年が替わったら、去年になった月に年が付く。同じ11月でも年が違えば別のかたまり
        let nextYear = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01 の半ば
        XCTAssertEqual(WhatsNew.sections(releases, mode: .history, now: nextYear, english: false).map(\.heading),
                       [nil, "2026年10月", "1.0.73", "2025年11月"])
        XCTAssertEqual(WhatsNew.sections([], mode: .history), [])
    }

    /// 🔴 **起動時のシートは変えない**: 何版またいでも見出し無しの1かたまりに、項目を新しい順に平らに
    func testLaunchSheetStaysFlat() async {
        let releases = [release("1.0.12"), release("1.0.10")]
        let sections = WhatsNew.sections(releases, mode: .launch, now: now)
        XCTAssertEqual(sections.count, 1)
        XCTAssertNil(sections.first?.heading)
        XCTAssertEqual(sections.first?.items, releases.flatMap(\.items))
        XCTAssertEqual(WhatsNew.sections([], mode: .launch), [])
    }

    /// 何十版もまたいだ人には、新しい版から目安の数までを版ごとに出す（App Store の更新で66項目が並んだ・2026-12-22）
    func testLaunchSheetStopsAtTheLimit() async {
        let releases = (0..<40).map { release("1.5.\(40 - $0)") }
        let items = WhatsNew.sections(releases, mode: .launch, now: now).first?.items ?? []
        XCTAssertGreaterThanOrEqual(items.count, WhatsNew.launchItemLimit)
        XCTAssertLessThan(items.count, WhatsNew.launchItemLimit + (releases.first?.items.count ?? 0))
        XCTAssertEqual(items.first, releases.first?.items.first, "新しい版が上に無い")
    }

    // MARK: - 配線（Linux では描けないので文で確かめる）

    /// 起動で出す口と、設定から開き直す口がある
    func testScreensAreWired() async throws {
        let root = try AppSources.text("Sources/JourneyPhoto/App/RootView.swift")
        // 2026-11-22（札 #628）: ホームの印も同じ門を見るので、起動で1つだけ作る `shared` を使う
        XCTAssertTrue(root.contains("@ObservedObject private var whatsNew = WhatsNewGate.shared"))
        XCTAssertTrue(root.contains("whatsNew.markSeen()"))
        XCTAssertTrue(root.contains("WhatsNewView(releases: whatsNewReleases)"))
        // 起動時は履歴の形にしない（`mode` の既定 `.launch` のまま）
        XCTAssertFalse(root.contains(".history"))
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Settings/WhatsNewView.swift")
        XCTAssertEqual(WhatsNewView(releases: []).mode, .launch, "起動のときの形が既定でない")
        XCTAssertTrue(view.contains("WhatsNew.sections(releases, mode: mode)"))
        // 区切り線は札の行の間の線と同じ部品
        XCTAssertTrue(view.contains("JPCardDivider()"))
        let settings = try AppSources.text("Sources/JourneyPhoto/Features/Settings/SettingsView.swift")
        XCTAssertTrue(settings.contains("\"settings.whatsNew\""))
        // 設定からは全部の版を履歴の形で（最新の版だけに切らない・2026-10-18）
        XCTAssertTrue(settings.contains("WhatsNewView(releases: WhatsNew.bundled(), mode: .history, primaryTitle: Labels.Common.close)"),
                      "設定から開いた「新しくなったこと」が履歴になっていない")
        XCTAssertFalse(settings.contains("WhatsNew.bundled().prefix(1)"))
    }

    /// 項目からホームへ行く合図は回数で伝える
    func testOpenHomeCounts() async {
        let router = TabRouter()
        router.openHome()
        router.openHome()
        XCTAssertEqual(router.homeRequests, 2)
    }

    // MARK: - 行き先を画面まで（札 #519）

    /// 新しい行き先（passBook・visitedMap）が読める。知らない値は今までどおり説明だけ
    func testDecodeScreenDestinations() async {
        let json = """
        {"releases":[{"version":"9.9.9","items":[
            {"symbol":"ticket","title":{"ja":"帳","en":"Book"},"detail":{"ja":"説明","en":"Detail"},"destination":"passBook"},
            {"symbol":"map","title":{"ja":"県","en":"Pref"},"detail":{"ja":"説明","en":"Detail"},"destination":"visitedMap"},
            {"symbol":"star","title":{"ja":"星","en":"Star"},"detail":{"ja":"説明","en":"Detail"},"destination":"pass-book"}
        ]}]}
        """
        let releases = WhatsNew.decode(Data(json.utf8))
        XCTAssertEqual(releases.first?.items.map(\.destination), [.passBook, .visitedMap, nil])
    }

    /// 読み上げのヒントは行き先を言う
    func testHints() async {
        XCTAssertEqual(WhatsNew.hint(.passBook), "すれちがい帳を開きます")
        XCTAssertEqual(WhatsNew.hint(.visitedMap), "行った県の地図を開きます")
        XCTAssertEqual(WhatsNew.hint(.tripPlans), "旅行プランを開きます")
        XCTAssertEqual(WhatsNew.hint(.home), "ホームを開きます")
        XCTAssertEqual(WhatsNew.hint(.mypage), "マイページを開きます")
    }

    /// 押したときの動き: 札はそのまま切り替え。帳・行った県はホームに積む。ログインしていなければログインの画面
    func testRoutes() async {
        XCTAssertEqual(WhatsNew.route(.map, userId: nil, isResolving: false), .tab(.map))
        XCTAssertEqual(WhatsNew.route(.mypage, userId: "u", isResolving: false), .tab(.mypage))
        XCTAssertEqual(WhatsNew.route(.passBook, userId: "u", isResolving: false), .home(.passBook))
        XCTAssertEqual(WhatsNew.route(.visitedMap, userId: "u", isResolving: false), .home(.visitedMap))
        XCTAssertEqual(WhatsNew.route(.passBook, userId: nil, isResolving: false),
                       .signIn("すれちがい帳を見るにはログインしてください"))
        XCTAssertEqual(WhatsNew.route(.visitedMap, userId: nil, isResolving: false),
                       .signIn("行った県の記録を見るにはログインしてください"))
        XCTAssertEqual(WhatsNew.route(.tripPlans, userId: "u", isResolving: false), .home(.tripPlans))
        XCTAssertEqual(WhatsNew.route(.tripPlans, userId: nil, isResolving: false),
                       .signIn("旅行プランを見るにはログインしてください"))
        // 起動直後の確認中は促さない（ログイン済みの人にも出る）
        XCTAssertEqual(WhatsNew.route(.passBook, userId: nil, isResolving: true), .wait)
    }

    /// ホームに積む頼みは回数で伝え、札もホームへ替える（メニューのシートを下ろすのも同じ道）。受け取ったら消す
    func testOpenOnHomeCountsAndClears() async {
        let router = TabRouter()
        router.openOnHome(.passBook)
        XCTAssertEqual(router.homeScreenRequests, 1)
        XCTAssertEqual(router.homeRequests, 1, "札がホームに替わらない")
        XCTAssertEqual(router.takePendingHomeScreen(), .passBook)
        XCTAssertNil(router.takePendingHomeScreen(), "一度積んだ画面を、戻ってきたときにもう一度積む")
        router.openOnHome(.visitedMap)
        XCTAssertEqual(router.homeScreenRequests, 2)
        XCTAssertEqual(router.takePendingHomeScreen(), .visitedMap)
    }

    /// 配線: 行の見た目は今のまま（行全体が1つのボタン）。ログインの画面・ホームの積み重ね
    func testScreenDestinationsAreWired() async throws {
        let view = try AppSources.text("Sources/JourneyPhoto/Features/Settings/WhatsNewView.swift")
        XCTAssertTrue(view.contains(".accessibilityHint(WhatsNew.hint(destination))"))
        XCTAssertTrue(view.contains("case .home(let screen):\n            dismiss()\n            router.openOnHome(screen)"))
        XCTAssertTrue(view.contains("signInOpen = SignInRequest(reason: reason)"))
        XCTAssertTrue(view.contains(".signInPrompt(ask: $signInAsk, open: $signInOpen)"))
        let gallery = try AppSources.text("Sources/JourneyPhoto/Features/Gallery/GalleryView.swift")
        XCTAssertTrue(gallery.contains(".boxedDestination(item: $opened, input: pageInput)"))
        XCTAssertTrue(gallery.contains(".onChange(of: tabRouter.homeScreenRequests) { _, _ in openRequestedScreen() }"))
        // ホームがまだ出ていなかった回（頼みが先に来た）は、出たときに受け取る
        XCTAssertTrue(gallery.contains("        .onAppear { openRequestedScreen() }\n"),
                      "ホームが出る前に来た頼みを、出たときに受け取っていない")
        // シートが閉じきってから積む
        XCTAssertTrue(gallery.contains("ModalProbe.isPresenting() || ModalProbe.isTransitioning()"))
        XCTAssertTrue(gallery.contains("case .passBook: push(.passBook)"))
        XCTAssertTrue(gallery.contains("case .tripPlans: push(.tripPlans)"))
        XCTAssertTrue(gallery.contains("case .visitedMap: push(.visitedMap)"))
        // マイページのファイルは触らない（積むのはホームの側）
        let mypage = try AppSources.text("Sources/JourneyPhoto/Features/Profile/MyPageView.swift")
        XCTAssertFalse(mypage.contains("homeScreenRequests"))
    }
}
