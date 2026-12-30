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

    /// 🔴 **同梱の `WhatsNew.json` が読めて、版ごとの項目がそろっている**（壊れると黙って何も出なくなる）
    func testBundledJSONDecodes() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let all = WhatsNew.decode(data)
        XCTAssertEqual(all.map(\.version), ["1.7.9", "1.7.8", "1.7.7", "1.7.6", "1.7.5", "1.7.4", "1.7.3", "1.7.2", "1.7.1", "1.7.0", "1.6.34", "1.6.33", "1.6.32", "1.6.31", "1.6.30", "1.6.29", "1.6.28", "1.6.27", "1.6.26", "1.6.25", "1.6.24", "1.6.23", "1.6.22", "1.6.21", "1.6.20", "1.6.19", "1.6.18", "1.6.17", "1.6.16", "1.6.14", "1.6.11", "1.6.10", "1.6.8", "1.6.7", "1.6.5", "1.6.4", "1.6.3", "1.6.2", "1.6.1", "1.6.0", "1.5.39", "1.5.38", "1.5.37", "1.5.36", "1.5.35", "1.5.34", "1.5.32", "1.5.31", "1.5.29", "1.5.27", "1.5.26", "1.5.25", "1.5.24", "1.5.23", "1.5.14", "1.5.11", "1.5.10", "1.5.9", "1.5.6", "1.5.3", "1.4.23", "1.4.11", "1.1.99", "1.1.97", "1.1.96", "1.1.95", "1.1.94", "1.1.93", "1.1.92", "1.1.91", "1.1.90", "1.1.87", "1.1.86", "1.1.85", "1.1.84", "1.1.83", "1.1.82", "1.1.81", "1.1.80", "1.1.79", "1.1.78", "1.1.77", "1.1.76", "1.1.75", "1.1.74", "1.1.72", "1.1.18", "1.1.16", "1.1.15", "1.1.14", "1.0.82", "1.0.73", "1.0.67"])
        // 1.7.9（2026-12-30）: グループの続き、写真の編集の控え、旅の写真と共有カードの直し。告知のシートは出さない
        let v179 = try XCTUnwrap(all.first { $0.version == "1.7.9" })
        XCTAssertEqual(v179.items.count, 3)
        XCTAssertFalse(v179.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v179.announce)
        // 1.7.8（2026-12-30）: 旅が見つからない理由、押しても開かないままの直し。告知のシートは出さない
        let v178 = try XCTUnwrap(all.first { $0.version == "1.7.8" })
        XCTAssertEqual(v178.items.count, 2)
        XCTAssertFalse(v178.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v178.announce)
        // 1.7.7（2026-12-29）: 写真の編集「くわしく」の2段目（範囲、影と光の色、白い所を選ぶ、遠近、手順と貼る）。告知のシートは出さない
        let v177 = try XCTUnwrap(all.first { $0.version == "1.7.7" })
        XCTAssertEqual(v177.items.count, 5)
        XCTAssertFalse(v177.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v177.announce)
        // 1.7.6（2026-12-29）: 帰った旅の写真のまとめ、写真の編集の2つの形、フィルム33種、共有カード5種、直し。告知のシートは出さない
        let v176 = try XCTUnwrap(all.first { $0.version == "1.7.6" })
        XCTAssertEqual(v176.items.count, 5)
        XCTAssertFalse(v176.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v176.announce)
        // 写真の編集の形は、画面の札と同じ名前で呼ぶ。自分のフィルムは「くわしく」でしか残せないので、そう書く
        let modes = v176.items[1].detail, films = v176.items[2].detail
        for mode in PhotoEditMode.allCases {
            XCTAssertTrue(modes.ja.contains("「\(mode.label(in: "ja"))」"), modes.ja)
            XCTAssertTrue(modes.en.contains("\(mode.label(in: "en")):"), modes.en)
        }
        XCTAssertTrue(films.ja.contains("「\(PhotoEditMode.detailed.label(in: "ja"))」"), films.ja)
        XCTAssertTrue(films.en.contains("In \(PhotoEditMode.detailed.label(in: "en")),"), films.en)
        // 1.7.5（2026-12-29）: 旅の記録を一行に、行った県の数、マップから旅行プラン、Pro から AI に頼む。告知のシートは出さない
        let v175 = try XCTUnwrap(all.first { $0.version == "1.7.5" })
        XCTAssertEqual(v175.items.count, 4)
        XCTAssertFalse(v175.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v175.announce)
        // 1.7.4（2026-12-29）: 写真を切らずに見せる、名前は写真の下、予報の表、写真の編集、失敗と空の画面。告知のシートは出さない
        let v174 = try XCTUnwrap(all.first { $0.version == "1.7.4" })
        XCTAssertEqual(v174.items.count, 5)
        XCTAssertFalse(v174.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v174.announce)
        // 1.7.3（2026-12-29）: 一覧は写真だけ、一覧から開くと固まる直し、ミュートで効果音なし、ストーリーの読み込みの進み、
        // ログアウトでホームとマイページの開いていた画面を閉じる。告知のシートは出さない
        let v173 = try XCTUnwrap(all.first { $0.version == "1.7.3" })
        XCTAssertEqual(v173.items.count, 5)
        XCTAssertFalse(v173.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v173.announce)
        // 1.7.2（2026-12-29）: 写真を選んでいる間は選んだ写真を失わない、一緒に行った人の確認の読み直し。告知のシートは出さない
        let v172 = try XCTUnwrap(all.first { $0.version == "1.7.2" })
        XCTAssertEqual(v172.items.count, 2)
        XCTAssertFalse(v172.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v172.announce)
        // 1.7.1（2026-12-29）: 観光スポットの光の札を1つに。告知のシートは出さない
        let v171 = try XCTUnwrap(all.first { $0.version == "1.7.1" })
        XCTAssertEqual(v171.items.count, 1)
        XCTAssertFalse(v171.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v171.announce)
        // 1.7.0（2026-12-28・札 #1108）: 親しい友達だけのストーリー、グループの観光スポットの札、削除の確かめ。告知のシートは出さない
        let v170 = try XCTUnwrap(all.first { $0.version == "1.7.0" })
        XCTAssertEqual(v170.items.count, 3)
        XCTAssertFalse(v170.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v170.announce)
        // 1.6.34（2026-12-28・札 #1105）: 旅の下書き、お知らせとメッセージ、「行きたい」の知らせ、パスワードの決まり。告知のシートは出さない
        let v1634 = try XCTUnwrap(all.first { $0.version == "1.6.34" })
        XCTAssertEqual(v1634.items.count, 4)
        XCTAssertFalse(v1634.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1634.announce)
        // 1.6.33（2026-12-28）: 行きたい場所の一覧から場所のページを開く、観光スポットの頭の写真を全体で見せる、下書きの写真の撮影地を自動で探す、「この一冊を送る」の絵で横長の表紙を切らない、
        // 音の準備を画面の列の外で行う（実機で固まるのを見たわけではないので、言い切らない）。告知のシートは出さない
        let v1633 = try XCTUnwrap(all.first { $0.version == "1.6.33" })
        XCTAssertEqual(v1633.items.count, 5)
        XCTAssertFalse(v1633.items.contains { $0.detail.ja.contains("・") || $0.detail.ja.contains("固まらなく") }, "中黒で区切らない")
        XCTAssertFalse(v1633.announce)
        // 1.6.32（2026-12-27・札 #1099）: 自分のアルバム、旅行プランの写真、読み込めないとき。告知のシートは出さない
        let v1632 = try XCTUnwrap(all.first { $0.version == "1.6.32" })
        XCTAssertEqual(v1632.items.count, 3)
        XCTAssertFalse(v1632.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1632.announce)
        // 1.6.31（2026-12-27）: フィードに写真の題。告知のシートは出さない
        let v1631 = try XCTUnwrap(all.first { $0.version == "1.6.31" })
        XCTAssertEqual(v1631.items.count, 1)
        XCTAssertFalse(v1631.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1631.announce)
        // 1.6.30（2026-12-27）: 知らせの読み上げ、書きかけの文と名前、日の入りの分。告知のシートは出さない
        let v1630 = try XCTUnwrap(all.first { $0.version == "1.6.30" })
        XCTAssertEqual(v1630.items.count, 3)
        XCTAssertFalse(v1630.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1630.announce)
        // 1.6.29（2026-12-27）: お知らせを先に出す、「旅のいま」の元に戻す、iCloud の写真で閉じ込めない。告知のシートは出さない
        let v1629 = try XCTUnwrap(all.first { $0.version == "1.6.29" })
        XCTAssertEqual(v1629.items.count, 3)
        XCTAssertFalse(v1629.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1629.announce)
        // 1.6.28（2026-12-27）: 写真を開いたとき、一覧の写真を先に出す。告知のシートは出さない
        let v1628 = try XCTUnwrap(all.first { $0.version == "1.6.28" })
        XCTAssertEqual(v1628.items.count, 1)
        XCTAssertFalse(v1628.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1628.announce)
        // 1.6.26（2026-12-27）: 撮影地の候補を、同じ日の写真の位置と書き方のゆれで当たりやすく。告知のシートは出さない
        let v1626 = try XCTUnwrap(all.first { $0.version == "1.6.26" })
        XCTAssertEqual(v1626.items.count, 1)
        XCTAssertFalse(v1626.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1626.announce)
        // 1.6.23（2026-12-26）: 端末の中で分からない写真を、許した人だけ AI に見せる。告知のシートは出さない
        let v1623 = try XCTUnwrap(all.first { $0.version == "1.6.23" })
        XCTAssertEqual(v1623.items.map(\.title.ja), ["景色だけの写真も、撮影地の候補を"])
        XCTAssertTrue(v1623.items[0].detail.ja.contains(PhotoPlaceConsentText.link), "押す所の名前が画面と違う")
        XCTAssertFalse(v1623.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1623.announce)
        // 1.6.22（2026-12-26）: 確認コード待ちの登録を続きから。告知のシートは出さない
        let v1622 = try XCTUnwrap(all.first { $0.version == "1.6.22" })
        XCTAssertFalse(v1622.announce)
        XCTAssertEqual(v1622.items.count, 1)
        // 1.6.21（2026-12-26）: 写真から撮影地の候補を出す（端末の中だけ）。告知のシートは出さない
        let v1621 = try XCTUnwrap(all.first { $0.version == "1.6.21" })
        XCTAssertEqual(v1621.items.map(\.title.ja), ["どこで撮ったか、写真から探す"])
        XCTAssertFalse(v1621.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1621.announce)
        // 1.6.20（2026-12-26）: 電波が弱い所、圏外の観光スポット。告知のシートは出さない
        let v1620 = try XCTUnwrap(all.first { $0.version == "1.6.20" })
        XCTAssertEqual(v1620.items.map(\.title.ja), ["電波が弱い所でも観光スポットを"])
        XCTAssertFalse(v1620.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1620.announce)
        // 1.6.19（2026-12-26）: 行きたい場所を現在地から近い順に。告知のシートは出さない
        let v1619 = try XCTUnwrap(all.first { $0.version == "1.6.19" })
        XCTAssertEqual(v1619.items.map(\.title.ja), ["行きたい場所が近い順に"])
        XCTAssertFalse(v1619.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1619.announce)
        // 1.6.18（2026-12-26）: マップと旅行プランの0件に「もしかして」。告知のシートは出さない
        let v1618 = try XCTUnwrap(all.first { $0.version == "1.6.18" })
        XCTAssertTrue(v1618.items.map(\.title.ja).contains("マップと旅行プランでも「もしかして」"))
        XCTAssertFalse(v1618.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1618.announce)
        // 1.6.17（2026-12-26）: 旅行プランの「自分で頼む」が、行き先を読めないときに黙って止まらない。告知のシートは出さない
        let v1617 = try XCTUnwrap(all.first { $0.version == "1.6.17" })
        XCTAssertTrue(v1617.items.map(\.title.ja).contains("「自分で頼む」が途中で止まらない"))
        XCTAssertFalse(v1617.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1617.announce)
        // 1.6.16（2026-12-26）: 「AI に聞く」と「探す」の打ち間違いと、登録のあと、押した札の続きへ進む。告知のシートは出さない
        let v1616 = try XCTUnwrap(all.first { $0.version == "1.6.16" })
        XCTAssertEqual(v1616.items.map(\.title.ja), ["打ち間違えても見つかるように", "登録したあと、押した続きから"])
        XCTAssertFalse(v1616.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1616.announce)
        // 1.6.14（2026-12-25）: ストーリーの「文字」と「ひとこと」を1つにまとめた（#1040）。告知のシートは出さない
        let v1614 = try XCTUnwrap(all.first { $0.version == "1.6.14" })
        XCTAssertEqual(v1614.version, "1.6.14")
        XCTAssertEqual(v1614.items.map(\.title.ja), ["ストーリーの文字は1つの入口から"])
        XCTAssertFalse(v1614.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1614.announce)
        // 1.6.11（2026-12-25）: 観光スポットの「行く前に」と、写真を選ぶ画面の並び替え。告知のシートは出さない
        let v1611 = try XCTUnwrap(all.first { $0.version == "1.6.11" })
        XCTAssertEqual(v1611.version, "1.6.11")
        XCTAssertEqual(v1611.items.map(\.destination), [.search, nil])
        XCTAssertFalse(v1611.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertEqual(v1611.items.first?.detail.ja.contains("「\(SpotVisitText.title)」"), true, "画面の見出しと同じ言葉で案内する")
        XCTAssertEqual(LibraryOrder.allCases.allSatisfy { v1611.items.last?.detail.ja.contains("「\($0.title)」") == true }, true, "メニューと同じ言葉で案内する")
        XCTAssertFalse(v1611.announce)
        // 1.6.10（2026-12-25）: 持ち寄る、なぞる、選ぶの3案（最高の案）。告知のシートは出さない
        let v1610 = try XCTUnwrap(all.first { $0.version == "1.6.10" })
        XCTAssertEqual(v1610.version, "1.6.10")
        XCTAssertEqual(v1610.items.map(\.title.ja), ["旅の写真を持ち寄る", "旅の線をなぞる", "続けて撮って選ぶ"])
        XCTAssertEqual(v1610.items.map(\.destination), [nil, .mypage, nil])
        XCTAssertFalse(v1610.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1610.announce)
        // 1.6.8（2026-12-24）: 全画面のデザインの「まず出す」14行（#1055）。告知のシートは出さない
        let v168 = try XCTUnwrap(all.first { $0.version == "1.6.8" })
        XCTAssertEqual(v168.version, "1.6.8")
        XCTAssertEqual(v168.items.map(\.destination), [.home, .tripPlans, .search, .visitedMap])
        XCTAssertFalse(v168.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v168.announce)
        // 1.6.7（2026-12-24）: AI に聞くで、よく知られた所を先に出す。告知のシートは出さない
        let v167 = try XCTUnwrap(all.first { $0.version == "1.6.7" })
        XCTAssertEqual(v167.version, "1.6.7")
        XCTAssertEqual(v167.items.map(\.destination), [.search])
        XCTAssertFalse(v167.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v167.announce)
        // 1.6.5（2026-12-23）: 経路の画面（#1053）。告知のシートは出さない
        let v165 = try XCTUnwrap(all.first { $0.version == "1.6.5" })
        XCTAssertEqual(v165.version, "1.6.5")
        XCTAssertEqual(v165.items.map(\.destination), [.search])
        XCTAssertFalse(v165.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        // アプリの下のタブ「マップ」と取り違えない。手段の呼び名は経路の画面と同じ
        let route = try XCTUnwrap(v165.items.first).detail
        XCTAssertTrue(route.ja.contains("Apple のマップで始められます") && route.ja.contains("車や電車、歩きでの時間"), route.ja)
        XCTAssertTrue(route.en.contains("Apple Maps") && route.en.contains("by car, transit and on foot"), route.en)
        XCTAssertFalse(v165.announce)
        // 1.6.4（2026-12-23）: 海外の国の一覧（#1051）と、AI に聞くの探し方（#1052）。告知のシートは出さない
        let v164 = try XCTUnwrap(all.first { $0.version == "1.6.4" })
        XCTAssertEqual(v164.version, "1.6.4")
        XCTAssertEqual(v164.items.map(\.destination), [.search, .search])
        XCTAssertFalse(v164.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v164.announce)
        // 1.6.3（2026-12-23）: 旅の当日に困る4つ（#1049）と、初めての人の登録（#1050）。告知のシートは出さない
        let v163 = try XCTUnwrap(all.first { $0.version == "1.6.3" })
        XCTAssertEqual(v163.version, "1.6.3")
        XCTAssertEqual(v163.items.map(\.destination), [.tripPlans, .tripPlans, .tripPlans, .home])
        XCTAssertFalse(v163.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v163.announce)
        // 1.6.2（2026-12-23）: バッジの4段と12種、メダルの画面、1年のふり返りの毎月の1枚（#1048）。告知のシートは出さない
        let v162 = try XCTUnwrap(all.first { $0.version == "1.6.2" })
        XCTAssertEqual(v162.version, "1.6.2")
        XCTAssertEqual(v162.items.map(\.destination), [.mypage, .mypage, .mypage])
        XCTAssertFalse(v162.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v162.announce)
        // 1.6.1（2026-12-23）: 本棚の白い背表紙（#1047）と、カバーの高さ 200。告知のシートは出さない
        let v161 = try XCTUnwrap(all.first { $0.version == "1.6.1" })
        XCTAssertEqual(v161.version, "1.6.1")
        XCTAssertEqual(v161.items.map(\.destination), [.mypage, .mypage])
        XCTAssertFalse(v161.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v161.announce)
        // 1.6.0（2026-12-23）: あと一歩で止まる所を直す7案（#1046）と、確かめの札の見切れ（#1045）。告知のシートは出さない
        let v160 = try XCTUnwrap(all.first { $0.version == "1.6.0" })
        XCTAssertEqual(v160.version, "1.6.0")
        XCTAssertEqual(v160.items.map(\.destination), [.tripPlans, .search, .tripPlans, .search, nil, nil, nil])
        XCTAssertEqual(Set(v160.items.map(\.symbol)).count, v160.items.count, "記号が重複している")
        XCTAssertFalse(v160.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v160.announce)
        // 1.5.39（2026-12-22）: 旅がもっとしたくなる8案と、下見と寄り道の4案（最高の案・#1033）。告知のシートは出さない
        let v1539 = try XCTUnwrap(all.first { $0.version == "1.5.39" })
        XCTAssertEqual(v1539.version, "1.5.39")
        XCTAssertEqual(v1539.items.map(\.destination), [.search, .search, .tripPlans, nil, nil, .home, nil, .tripPlans,
                                                        .tripPlans, .search, nil, nil])
        XCTAssertEqual(Set(v1539.items.map(\.symbol)).count, v1539.items.count, "記号が重複している")
        XCTAssertFalse(v1539.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1539.announce)
        // 1.5.38（2026-12-22）: 旅のストーリーをハイライトにまとめる提案（板 43h）、送れなかったメッセージをアプリの終了後も残す。告知のシートは出さない
        let v1538 = try XCTUnwrap(all.first { $0.version == "1.5.38" })
        XCTAssertEqual(v1538.version, "1.5.38")
        XCTAssertEqual(v1538.items.map(\.title.ja), ["旅のストーリーをまとめる", "送れなかったメッセージが残る"])
        XCTAssertEqual(v1538.items.map(\.destination), [.mypage, nil])
        XCTAssertFalse(v1538.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1538.announce)
        // 1.5.37（2026-12-22）: 今日の写真からストーリー（#1034）、撮った時間帯のスタンプ、音の丸と送っている様子（#1035）、
        // 使い続けて困る所の直し
        let v1537 = try XCTUnwrap(all.first { $0.version == "1.5.37" })
        XCTAssertEqual(v1537.version, "1.5.37")
        XCTAssertEqual(v1537.items.map(\.destination), [.home, nil, nil, nil])
        XCTAssertFalse(v1537.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1537.announce)
        // 1.5.36（2026-12-22）: 最高の案「新しい案」の iOS の5案（ひゃんさん「まかせる」）。告知のシートは出さない
        let v1536 = try XCTUnwrap(all.first { $0.version == "1.5.36" })
        XCTAssertEqual(v1536.version, "1.5.36")
        XCTAssertEqual(v1536.items.map(\.title.ja), ["旅から帰ったら、残りを載せる", "言葉の揺れでも見つかる",
                                                      "電波が無いホームから、圏外で開ける旅へ", "行きたい場所を長押しで",
                                                      "お知らせの未読が分かりやすく"])
        XCTAssertEqual(v1536.items.map(\.destination), [.tripPlans, .search, .home, .mypage, nil])
        XCTAssertFalse(v1536.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1536.announce)
        // 1.5.35（2026-12-22）: 投稿として残す（#1024）、動かす間の三分割の線（#1022）、言葉の直し（#1023・#1027）。
        // 中身は 1.5.34 に入ったが、案内を書いた PR が後になったので、この版の項目として出す
        let v1535 = try XCTUnwrap(all.first { $0.version == "1.5.35" })
        XCTAssertEqual(v1535.version, "1.5.35")
        XCTAssertEqual(v1535.items.map(\.title.ja), ["ストーリーを投稿として残す", "文字を動かすと目安の線", "分かりやすい言葉に"])
        XCTAssertEqual(v1535.items.map(\.destination), [.home, nil, nil])
        XCTAssertFalse(v1535.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1535.announce)
        // 1.5.34（2026-12-22）: 使い続けて困る所の直し（#1026・最高の案）。告知のシートは出さない
        let v1534 = try XCTUnwrap(all.first { $0.version == "1.5.34" })
        XCTAssertEqual(v1534.items.map(\.destination), [nil, .tripPlans, nil])
        XCTAssertFalse(v1534.announce)
        // 1.5.32（2026-12-21）: ストーリーを作る画面（#1020・板 42k）。行き先は無い（作る画面はホームの輪から開く）
        let v1532 = try XCTUnwrap(all.first { $0.version == "1.5.32" })
        XCTAssertEqual(v1532.version, "1.5.32")
        XCTAssertEqual(v1532.items.map(\.title.ja), ["ストーリーを作る画面がすっきり"])
        XCTAssertEqual(v1532.items.map(\.destination), [nil])
        XCTAssertFalse(v1532.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1532.announce)
        // 1.5.31（2026-12-21）: 通知から返事（21b）、一緒に行った人（21h）、みんなで埋める旅行プラン（16）、長押しでリンク（18i）
        let v1531 = try XCTUnwrap(all.first { $0.version == "1.5.31" })
        XCTAssertEqual(v1531.version, "1.5.31")
        XCTAssertEqual(v1531.items.map(\.title.ja), ["通知からそのまま返事", "一緒に行った人を写真に", "みんなで埋める旅行プラン", "長押しでリンクを送る"])
        XCTAssertEqual(v1531.items.map(\.destination), [nil, nil, .tripPlans, .home])
        XCTAssertFalse(v1531.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1531.announce)
        // 1.5.29（2026-12-21）: 撮影地を写真ごとに残す（#1013）、旅の写真を公開で始める（#1015）。告知のシートは出さない
        let v1529 = try XCTUnwrap(all.first { $0.version == "1.5.29" })
        XCTAssertEqual(v1529.version, "1.5.29")
        XCTAssertEqual(v1529.items.map(\.title.ja), ["撮影地は写真ごとに", "旅の写真は公開で始まる"])
        XCTAssertEqual(v1529.items.map(\.destination), [nil, nil])
        XCTAssertFalse(v1529.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1529.announce)
        // 1.5.27（2026-12-21）: マップのシート（板 18c）、メニューと Pro の頁（18g・18m）、マイページのスタンプ帳（18e）
        let v1527 = try XCTUnwrap(all.first { $0.version == "1.5.27" })
        XCTAssertEqual(v1527.version, "1.5.27")
        XCTAssertEqual(v1527.items.map(\.title.ja), ["マップで今日の日の入りを見る", "メニューに全部の機能", "マイページから旅のスタンプ帳"])
        XCTAssertEqual(v1527.items.map(\.destination), [.map, nil, .mypage])
        XCTAssertFalse(v1527.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1527.announce)
        // 1.5.26（2026-12-21）: マップの行きたい場所の札に旅行プランの口（板 18b）。行き先はマップ。告知のシートは出さない
        let v1526 = try XCTUnwrap(all.first { $0.version == "1.5.26" })
        XCTAssertEqual(v1526.version, "1.5.26")
        XCTAssertEqual(v1526.date, WhatsNew.Day(year: 2026, month: 12, day: 21))
        XCTAssertEqual(v1526.items.map(\.title.ja), ["マップから旅行プランへ"])
        XCTAssertEqual(v1526.items.map(\.destination), [.map])
        XCTAssertFalse(v1526.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1526.announce)
        // 1.5.25（2026-12-21）: 今日撮った写真の札（`TodayDraft`・板 41b）。行き先はホーム。告知のシートは出さない
        let v1525 = try XCTUnwrap(all.first { $0.version == "1.5.25" })
        XCTAssertEqual(v1525.version, "1.5.25")
        XCTAssertEqual(v1525.date, WhatsNew.Day(year: 2026, month: 12, day: 21))
        XCTAssertEqual(v1525.items.map(\.title.ja), ["今日撮った写真をすぐ載せる"])
        XCTAssertEqual(v1525.items.map(\.destination), [.home])
        XCTAssertFalse(v1525.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1525.announce)
        // 1.5.24（2026-12-20）: 光の時刻の精密化と、板の頁12「最高の案」の8案。告知のシートは出さない
        let v1524 = try XCTUnwrap(all.first { $0.version == "1.5.24" })
        XCTAssertEqual(v1524.date, WhatsNew.Day(year: 2026, month: 12, day: 20))
        XCTAssertEqual(v1524.items.map(\.title.ja), ["光の時刻がより正確に", "着く頃の光", "カメラに光の残り時間", "この人のほかの写真",
                                                    "いいねしてくれた人", "共通のフォロー", "ひとことの候補", "題の候補がどの機種でも", "メッセージにハート"])
        XCTAssertEqual(v1524.items.map(\.destination), [.map, .map, .map, .home, .mypage, .search, .home, nil, nil])
        XCTAssertFalse(v1524.items.contains { $0.detail.ja.contains("・") || $0.title.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1524.announce)
        // 1.5.23（2026-12-19・札 #991）: 留守の間に届いたもの（行き先はホーム）と、投稿がその県の写真に並ぶ。告知のシートは出さない
        let v1523 = try XCTUnwrap(all.first { $0.version == "1.5.23" })
        XCTAssertEqual(v1523.date, WhatsNew.Day(year: 2026, month: 12, day: 19))
        XCTAssertEqual(v1523.items.map(\.title.ja), ["留守の間に届いたもの", "投稿がその県の写真に並ぶ"])
        XCTAssertEqual(v1523.items.map(\.destination), [.home, nil])
        XCTAssertFalse(v1523.items.contains { $0.detail.ja.contains("・") }, "中黒で区切らない")
        XCTAssertFalse(v1523.announce)
        // 1.1.99 は `testVersion1199`、1.1.97 は `testVersion1197`、1.1.96 は `testVersion1196`、1.1.95 は `testVersion1195`、1.1.94 は `testVersion1194`、1.1.93 は `testVersion1193`、1.1.92 は `testVersion1192`、1.1.91 は `testVersion1191`、1.1.90 は `testVersion1190`、1.1.87 は `testVersion1187`、1.1.86 は `testVersion1186`、1.1.85 は `testVersion1185`、1.1.84 は `testVersion1184OneItemPerChapter`、1.1.83 は `testVersion1183OthersPhotos`、1.1.82・1.1.81・1.1.80・1.1.79・1.1.78・1.1.77・1.1.76・1.1.75・1.1.74・1.1.72 の中身は `testVersion1172SummarizesChangesSince1087` で見る。以下は 1.1.18 以前の項目
        let releases = Array(all.drop(while: { $0.version != "1.1.18" }))
        // 版に重複が無い（履歴の区切りと「見た版」の比べ方が版で1つに決まる前提）
        let versions = releases.map(\.version)
        XCTAssertEqual(Set(versions).count, versions.count, "WhatsNew.json の版が重複している")
        // 1.1.18（2026-10-19）: アイコンとカバー（キャンプ場の知らせは #339 で外した。キャンピングカーの知らせは
        // 2026-11-23 に機能と一緒に外した・札 #709）
        let camp = try XCTUnwrap(releases.first)
        XCTAssertEqual(camp.items.map(\.title.ja), ["アイコンとカバーを選びやすく"])
        XCTAssertEqual(camp.items.map(\.symbol), ["person.crop.circle"])
        XCTAssertEqual(camp.items.compactMap(\.destination), [.mypage])
        XCTAssertEqual(camp.date, WhatsNew.Day(year: 2026, month: 10, day: 19))
        // 1.1.16（2026-10-18・札 #305 #306）: トランクの部品の付き方・特別な券面の裏・呼び名「すれちがい乗車券」
        let upcoming = releases[1]
        XCTAssertEqual(upcoming.items.map(\.title.ja), ["トランクの部品がきれいに付く", "特別な券面は裏まで", "すれちがい乗車券"])
        XCTAssertEqual(upcoming.items.map(\.symbol), ["suitcase", "sparkles", "ticket"])
        XCTAssertEqual(upcoming.items.compactMap(\.destination), [.mypage])
        XCTAssertEqual(upcoming.date, WhatsNew.Day(year: 2026, month: 10, day: 18))
        XCTAssertTrue(upcoming.items[2].detail.ja.contains("設定の「すれちがい乗車券」"), "設定の場所を言っていない")
        // 1.1.15（2026-10-18）: トランクを回す面・ふたを開ける・人のトランク・見せる設定・自分の旅の手荷物タグ
        let next = releases[2]
        XCTAssertEqual(next.items.map(\.title.ja),
                       ["トランクを回すと裏も横も見える", "トランクを開けて中を見る", "人のトランクを見る",
                        "トランクを見せるか選べる", "手荷物タグに自分の旅"])
        XCTAssertEqual(next.items.map(\.symbol), ["rotate.3d", "archivebox", "person.2", "eye", "tag"])
        XCTAssertEqual(next.items.compactMap(\.destination), [.mypage, .mypage])
        XCTAssertEqual(next.date, WhatsNew.Day(year: 2026, month: 10, day: 18))
        for item in next.items {
            XCTAssertFalse(item.detail.ja.contains("捨て"), item.title.ja)
        }
        // 1.1.14（2026-10-18）: 乗車券・Pro の券面・重ねて撮るが無料・旅のトランク・構図の作例写真・
        // 横長の作例の向き（#289）・撮影地の位置の切り替え（#290）・季節のスポットの日替わり・お知らせの履歴
        let shipped = releases[3]
        XCTAssertEqual(shipped.items.map(\.title.ja),
                       ["わたしの乗車券", "Pro の特別な券面", "重ねて撮るが無料に", "旅のトランク", "構図に作例写真",
                        "横長の作例は横向きに重ねる", "撮影地の位置を付けるか選べる", "季節の撮影スポットが日替わりに",
                        "お知らせの履歴"])
        XCTAssertEqual(shipped.items.compactMap(\.destination), [.map, .mypage, .map, .home])
        // 1.0.82: Pro。始まったことを先頭に（入口は設定なので行き先は無い）
        let latest = releases[4]
        XCTAssertEqual(latest.items.count, 4)
        XCTAssertEqual(latest.items.first?.title.ja, "Journey Photo Pro がはじまりました")
        XCTAssertNil(latest.items.first?.destination)
        XCTAssertEqual(latest.items.compactMap(\.destination), [.map, .mypage])
        // 🔴 版は「Pro が入って出る次の Actions の版」。1.0.79（Pro 無し）に続き、1.0.80・1.0.81 も
        // Pro 無しで TestFlight に出た（タグ testflight/1.0.80・1.0.81）。項目が 1.0.80 のままだと、
        // それらを使った人は「見た版 = 1.0.80 / 1.0.81」で、上げても Pro の知らせが出なかった
        // （1.0.82 の版に入っていた中身＝1.0.82 までの項目で見る。`pending` は今の版を上限にしないので、
        // 後の版の項目を足した今の JSON をそのまま渡すと 1.1.14 も混ざる——実際の 1.0.82 には入っていない）
        let bundledIn1082 = releases.filter { !WhatsNew.isNewer($0.version, than: "1.0.82") }
        for seen in ["1.0.79", "1.0.80", "1.0.81"] {
            XCTAssertEqual(WhatsNew.pending(releases: bundledIn1082, seen: seen, current: "1.0.82", usedBefore: true)
                .map(\.version), ["1.0.82"], "見た版 \(seen)")
        }
        // 1.0.73: メダル。期限のある初期ユーザー章を先頭に
        let medals = releases[5]
        XCTAssertEqual(medals.items.count, 4)
        XCTAssertEqual(medals.items.first?.title.ja, "初期ユーザー章を贈ります")
        XCTAssertEqual(medals.items.compactMap(\.destination), [.mypage, .mypage])
        let previous = releases[6]
        XCTAssertEqual(previous.items.count, 8)
        XCTAssertEqual(previous.items.first?.title.ja, "撮影スポットに作例写真")
        XCTAssertEqual(previous.items.compactMap(\.destination), [.map, .search, .home, .mypage, .mypage])
        for item in releases.flatMap(\.items) {
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty || item.detail.ja.isEmpty, item.title.ja)
            XCTAssertFalse(item.symbol.isEmpty, item.title.ja)
        }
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

    /// 区切りの見出し: 「1.0.82 · 10月10日」・"1.0.82\u{2002}Oct 10"・日付が無ければ版だけ・今年でなければ年も
    func testReleaseHeading() async {
        let r = WhatsNew.Release(version: "1.0.82", items: [], date: WhatsNew.Day(year: 2026, month: 10, day: 10))
        XCTAssertEqual(WhatsNew.heading(for: r, now: now, english: false), "1.0.82\u{2002}10月10日")
        XCTAssertEqual(WhatsNew.heading(for: r, now: now, english: true), "1.0.82\u{2002}Oct 10")
        XCTAssertEqual(WhatsNew.heading(for: release("1.0.67"), now: now, english: false), "1.0.67")
        let old = WhatsNew.Release(version: "0.9.0", items: [], date: WhatsNew.Day(year: 2025, month: 12, day: 1))
        XCTAssertEqual(WhatsNew.heading(for: old, now: now, english: false), "0.9.0\u{2002}2025年12月1日")
        XCTAssertEqual(WhatsNew.heading(for: old, now: now, english: true), "0.9.0\u{2002}Dec 1, 2025")
        // 読み上げは「·」や略した月を読ませない
        XCTAssertEqual(WhatsNew.spokenHeading(for: r, now: now, english: false), "バージョン 1.0.82、10月10日")
        XCTAssertEqual(WhatsNew.spokenHeading(for: r, now: now, english: true), "Version 1.0.82, October 10")
        XCTAssertEqual(WhatsNew.spokenHeading(for: release("1.0.67"), now: now, english: false), "バージョン 1.0.67")
        XCTAssertEqual(WhatsNew.spokenHeading(for: old, now: now, english: true), "Version 0.9.0, December 1, 2025")
    }

    /// 🔴 **履歴は新しい順・最新は見出し無しで上・2つ目から版ごとに見出し**（JSON の並びに頼らない）
    func testHistorySectionsAreNewestFirstWithHeadings() async {
        let data = Data(#"{"releases":[\#(dated("1.0.67", "2026-10-04")),\#(dated("1.0.82", "2026-10-10")),\#(dated("1.0.73", nil))]}"#.utf8)
        let sections = WhatsNew.sections(WhatsNew.decode(data), mode: .history, now: now)
        XCTAssertEqual(sections.map(\.id), ["1.0.82", "1.0.73", "1.0.67"])
        XCTAssertEqual(sections.map(\.heading), [nil, "1.0.73", "1.0.67\u{2002}10月4日"])
        XCTAssertEqual(sections.map(\.spokenHeading), [nil, "バージョン 1.0.73", "バージョン 1.0.67、10月4日"])
        XCTAssertEqual(sections.map(\.items.count), [1, 1, 1])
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

    /// 🔴 **1.1.18 の項目は、次に Actions で出す版（testflight/1.1.17 の次 = 1.1.18）で出る**（2026-10-19）。
    /// 1.1.17（キャンピングカー・アイコンとカバー）には項目が無かったので、その2つも 1.1.18 で知らせる。
    /// 比べ方は数（`isNewer`）。1.1.17・1.1.16 を見た人には 1.1.18 の分だけ、1.1.15 を見た人には 1.1.16 とまとめて出す。
    /// 1.1.18 を見た人・その次の版（項目の無い 1.1.19）では出さない
    func testNextReleaseShowsOnlyOnTheNextVersion() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        // 1.1.72 より前の分だけで見る（1.1.96 は `testVersion1196`、1.1.95 は `testVersion1195`、1.1.94 は `testVersion1194`、1.1.93 は `testVersion1193`、1.1.92 は `testVersion1192`、1.1.91 は `testVersion1191`、1.1.90 は `testVersion1190`、1.1.87 は `testVersion1187`、1.1.86 は `testVersion1186`、1.1.85 は `testVersion1185`、1.1.84 は `testVersion1184OneItemPerChapter`、1.1.83 は `testVersion1183OthersPhotos`、1.1.82・1.1.81・1.1.80・1.1.79・1.1.78・1.1.77・1.1.76・1.1.75・1.1.74・1.1.72 は `testVersion1172SummarizesChangesSince1087`）
        let releases = Array(WhatsNew.decode(data).drop(while: { $0.version != "1.1.18" }))
        XCTAssertEqual(releases.first?.version, "1.1.18")
        XCTAssertEqual(releases.first?.items.count, 1)
        XCTAssertEqual(releases[1].items.count, 3)
        XCTAssertEqual(releases[2].items.count, 5)
        // 1.1.17・1.1.16 を見た人: 1.1.18 の分だけ
        for seen in ["1.1.17", "1.1.16"] {
            XCTAssertEqual(WhatsNew.pending(releases: releases, seen: seen, current: "1.1.18", usedBefore: true)
                .map(\.version), ["1.1.18"], "見た版 \(seen)")
        }
        // 1.1.15 を見た人: 見ていない 1.1.16 と 1.1.18 をまとめて
        XCTAssertEqual(WhatsNew.pending(releases: releases, seen: "1.1.15", current: "1.1.18", usedBefore: true)
            .map(\.version), ["1.1.18", "1.1.16"])
        // 文字の比較なら "1.1.18" < "1.1.9" で出なかった（数で比べる）
        XCTAssertTrue(WhatsNew.isNewer("1.1.18", than: "1.1.9"))
        XCTAssertTrue(WhatsNew.isNewer("1.1.18", than: "1.1.17"))
        // 2回目（同じ版）・その次の版では出さない
        XCTAssertTrue(WhatsNew.pending(releases: releases, seen: "1.1.18", current: "1.1.18", usedBefore: true).isEmpty)
        XCTAssertTrue(WhatsNew.pending(releases: releases, seen: "1.1.18", current: "1.1.19", usedBefore: true).isEmpty)
        // 新しいインストールには出さない
        XCTAssertTrue(WhatsNew.pending(releases: releases, seen: nil, current: "1.1.18", usedBefore: false).isEmpty)

        // 出した 1.1.17 の中身（1.1.16 までの項目）での出方は前のまま: 1.1.16 を見た人には何も出さない
        let bundledIn1117 = releases.filter { !WhatsNew.isNewer($0.version, than: "1.1.17") }
        XCTAssertTrue(WhatsNew.pending(releases: bundledIn1117, seen: "1.1.16", current: "1.1.17", usedBefore: true).isEmpty)
        XCTAssertEqual(WhatsNew.pending(releases: bundledIn1117, seen: "1.1.15", current: "1.1.17", usedBefore: true)
            .map(\.version), ["1.1.16"])

        // 2026-11-23 判断: ここにあった「project.yml の版が 1.1.17 より新しくない」の確かめは外した。
        // 1.1.18 を出した頃の版の決め方の確かめで、App Store ごとに真ん中を上げる決まり（1.2.0 から）で
        // project.yml が 1.1 の系を離れたため。版の決め方の確かめは `Tools/test_version_rule.py`
    }

    /// 1.5.14（2026-12-16・札 #950 #952）: ホームの発見フィード、観光スポットの光の1日、探すの構図、地図の「写真がまだ無い所」。
    /// 告知のシートは出さない（決めるのは owner）
    func testVersion1514() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.5.14" })
        XCTAssertEqual(v.version, "1.5.14")
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 12, day: 16))
        XCTAssertEqual(v.items.map(\.title.ja),
                       ["ホームに発見フィード", "観光スポットに、光の1日", "探すから構図のガイドへ", "写真がまだ無い観光スポット"])
        XCTAssertEqual(v.items.map(\.destination), [.home, nil, .search, .map])
        XCTAssertTrue(v.items[0].detail.ja.contains("「フィード」"))
        XCTAssertFalse(v.announce)
    }

    /// 1.5.11（2026-12-16・札 #944）: マイページの曲を好きな部分から流す（30秒の試聴の中の流し始め）と、
    /// YouTube の動画を付けてフル尺の好きな所から流す。行き先はどちらもマイページ。告知のシートは出さない（決めるのは owner）
    func testVersion1511() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.5.11" })
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 12, day: 16))
        XCTAssertEqual(v.items.map(\.title.ja), ["マイページの曲を好きな部分から", "マイページの曲をフル尺で"])
        XCTAssertEqual(v.items.map(\.symbol), ["waveform", "play.rectangle"])
        XCTAssertEqual(v.items.compactMap(\.destination), [.mypage, .mypage])
        XCTAssertTrue(v.items[0].detail.ja.contains("流し始め"))
        XCTAssertTrue(v.items[1].detail.ja.contains("YouTube"))
        XCTAssertFalse(v.announce)
    }

    /// 1.5.10（2026-12-16・札 #942）: 旅の一冊の日ごとの「その日のことば」。行き先なし（説明だけ）。告知のシートは出さない（決めるのは owner）
    func testVersion1510() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.5.10" })
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 12, day: 16))
        XCTAssertEqual(v.items.map(\.title.ja), ["旅の一冊に、その日のことば"])
        XCTAssertEqual(v.items.map(\.symbol), ["pencil.line"])
        XCTAssertEqual(v.items.map(\.destination), [nil])
        XCTAssertTrue(v.items[0].detail.ja.contains("見えるのはあなただけ"))
        XCTAssertFalse(v.announce)
    }

    /// 1.5.9（2026-12-16・札 #545 の第2段）: サイトのリンクと iPhone のカメラで読んだ QR がアプリで開く。行き先なし（説明だけ）。
    /// 告知のシートは出さない（決めるのは owner）
    func testVersion159() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.5.9" })
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 12, day: 16))
        XCTAssertEqual(v.items.map(\.title.ja), ["リンクからアプリで開く"])
        XCTAssertEqual(v.items.map(\.symbol), ["link"])
        XCTAssertEqual(v.items.map(\.destination), [nil])
        XCTAssertTrue(v.items[0].detail.ja.contains("QR"))
        XCTAssertFalse(v.announce)
    }

    /// 1.5.6（2026-12-14・札 #923 #931）: プロフィールの編集の上に、ほかの人からの見え方（行き先はマイページ）。
    /// マイページの曲を5曲まで・左右に払って切り替える（行き先なし・説明だけ）。告知のシートは出さない（決めるのは owner）
    func testVersion156() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.5.6" })
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 12, day: 14))
        XCTAssertEqual(v.items.map(\.title.ja), ["編集しながら、見え方が分かる", "マイページの曲を5曲まで"])
        XCTAssertEqual(v.items.map(\.symbol), ["person.crop.rectangle", "music.note.list"])
        XCTAssertEqual(v.items.map(\.destination), [.mypage, nil])
        XCTAssertTrue(v.items[0].detail.ja.contains("ほかの人から見たあなたのページ"))
        XCTAssertTrue(v.items[1].detail.ja.contains("5曲まで"))
        XCTAssertFalse(v.announce)
    }

    /// 1.4.23（2026-12-14・札 #901 #902）: コメントで人を呼ぶ、アプリのアイコンを選ぶ。どちらも行き先なし（説明だけ）。
    /// 告知のシートは出さない（決めるのは owner）
    /// 1.5.3（2026-12-14）: 写真の編集の道具を足した・編集した写真を端末の写真に保存できる。行き先なし（説明だけ）
    func testVersion153() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.5.3" })
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 12, day: 14))
        XCTAssertEqual(v.items.map(\.title.ja), ["写真の編集がもっと細かく", "編集した写真を保存"])
        XCTAssertEqual(v.items.map(\.destination), [nil, nil])
        XCTAssertFalse(v.announce)
    }

    func testVersion1423() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.4.23" })
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 12, day: 14))
        XCTAssertEqual(v.items.map(\.title.ja), ["コメントでメンションできる", "アプリのアイコンを選べる"])
        XCTAssertEqual(v.items.map(\.destination), [nil, nil])
        XCTAssertFalse(v.announce)
        XCTAssertTrue(v.items[1].detail.ja.contains("設定の「アプリのアイコン」"), "設定の場所を言っていない")
    }

    /// 1.4.11（2026-12-11・札 #866。直前の 1.4.10 は別の直しの版で、この4つは入っていない）: 120点への8案のうち、利用者に見えるもの。ホームの3つは行き先がホーム、
    /// Siri と検索は行き先なし（説明だけ）。告知のシートは出さない（決めるのは owner）
    func testVersion1411() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let all = WhatsNew.decode(data)
        let v = try XCTUnwrap(all.first { $0.version == "1.4.11" })
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 12, day: 11))
        XCTAssertEqual(v.items.map(\.title.ja), ["旅の写真が下書きに", "2回たたいて、いいね", "行きたい場所の近くで", "Siri と iPhone の検索から"])
        XCTAssertEqual(v.items.map(\.destination), [.home, .home, .home, nil])
        XCTAssertFalse(v.announce)
        for item in v.items {
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty || item.detail.ja.isEmpty, item.title.ja)
        }
    }

    /// 1.1.99（2026-11-16・札 #621）: AI で旅行プラン。行き先は旅行プランの一覧（ホームに積む・ログインが要る）。
    /// 1.1.98（旅の記録の題の直し）は項目なし。「・」で区切らない、禁止の言葉を使わない
    func testVersion1199() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let all = try WhatsNew.decode(data)
        let v = try XCTUnwrap(all.first { $0.version == "1.1.99" })
        XCTAssertEqual(v.version, "1.1.99")
        XCTAssertFalse(all.contains { $0.version == "1.1.98" })
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 11, day: 16))
        XCTAssertEqual(v.items.map(\.title.ja), ["AI で旅行プラン"])
        XCTAssertEqual(v.items.map(\.destination), [.tripPlans])
        // 2026-12-10（設定の案 A）: 縮めた。「札」は内部の言葉なので使わない
        XCTAssertTrue(v.items[0].detail.ja.contains("行き先を押すだけ"), v.items[0].detail.ja)
        XCTAssertTrue(v.items[0].detail.ja.contains("作っている間もアプリを使え"), v.items[0].detail.ja)
        XCTAssertFalse(v.items[0].detail.ja.contains("札"), v.items[0].detail.ja)
        for item in v.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "・", "·", "撮影スポット"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.contains("·") || item.detail.en.contains("·"), item.title.ja)
        }
        // 行き先: ログインしていれば旅行プランの一覧をホームに積む。していなければログインの画面
        XCTAssertEqual(WhatsNew.route(.tripPlans, userId: "u", isResolving: false), .home(.tripPlans))
        XCTAssertEqual(WhatsNew.route(.tripPlans, userId: nil, isResolving: false),
                       .signIn("旅行プランを見るにはログインしてください"))
        XCTAssertEqual(WhatsNew.hint(.tripPlans), "旅行プランを開きます")
    }

    /// 1.1.96（2026-11-15）: ストーリーの「＋」で写真と動画の一覧が先に開く（札 #627・`StoryLibraryGrid`）。
    /// 一覧の最初のマスがカメラ。すぐ撮りたい人はアイコン長押しの「ストーリーを撮る」（`StoryShortcut`）。
    /// 項目は1つ、行き先はホーム（ストーリーの輪がある所）。中黒、禁止語なし
    /// 1.1.97（2026-11-15・札 #630）: ログインのお願いから1回で新規登録へ。「・」で区切らない
    func testVersion1197() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.1.97" })
        XCTAssertEqual(v.version, "1.1.97")
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 11, day: 15))
        XCTAssertEqual(v.items.map(\.title.ja), ["お願いから1回で新規登録へ"])
        XCTAssertEqual(v.items.map(\.destination), [.home])
        XCTAssertTrue(v.items[0].detail.ja.contains("「新規登録」から1回で登録"), v.items[0].detail.ja)
        XCTAssertTrue(v.items[0].detail.en.contains("Sign up"), v.items[0].detail.en)
        for item in v.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "・", "·", "撮影スポット"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.contains("·") || item.detail.en.contains("·"), item.title.ja)
        }
    }

    func testVersion1196() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.1.96" })
        XCTAssertEqual(v.version, "1.1.96")
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 11, day: 15))
        XCTAssertEqual(v.items.map(\.title.ja), ["ストーリーの＋で、写真の一覧が先に開く"])
        XCTAssertEqual(v.items.map(\.destination), [.home])
        let detail = v.items[0].detail.ja
        XCTAssertTrue(detail.contains("最初のマスがカメラ"), detail)
        // 長押しの項目の題は Info の「ストーリーを撮る」と同じ言葉
        XCTAssertTrue(detail.contains("アイコンを長押しして「ストーリーを撮る」"), detail)
        let ja = try AppSources.text("Sources/JourneyPhoto/Resources/ja.lproj/InfoPlist.strings")
        XCTAssertTrue(ja.contains("\"ストーリーを撮る\""))
        XCTAssertTrue(v.items[0].detail.en.contains("Shoot a story"), v.items[0].detail.en)
        for item in v.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "綴じ", "・", "·",
                             "撮影スポット", "手に取", "とっておく", "しおり"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
            XCTAssertFalse(item.title.en.contains("·") || item.detail.en.contains("·"), item.title.ja)
        }
    }

    /// 1.1.95（2026-11-15）: 投稿の題、説明、タグの候補を端末の AI で出す（札 #622・`PostSuggest`・`OnDeviceAI`）と、
    /// 探すで文を打つと季節と時間帯で絞り込む（札 #623 案2・`SearchSentence`）。
    /// AI の候補は Apple Intelligence が使える iPhone だけで、写真は外に送らない（Vision と `SystemLanguageModel` は端末の中で動く）。
    /// 中黒、禁止語なし、例の文は書いたとおりに読む
    func testVersion1195() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.1.95" })
        XCTAssertEqual(v.version, "1.1.95")
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 11, day: 15))
        XCTAssertEqual(v.items.map(\.title.ja), ["投稿するときに AI が候補を出す", "文で探せる"])
        XCTAssertEqual(Set(v.items.map(\.symbol)).count, v.items.count, "記号が重複している")
        // 投稿の候補は投稿の画面の中なので行き先なし。文で探すは探すの札へ
        XCTAssertEqual(v.items.map(\.destination), [nil, .search])
        // AI の候補: 使える機種だけ、写真は外に送らない、と言う
        let ai = v.items[0].detail.ja
        XCTAssertTrue(ai.contains("Apple Intelligence"), ai)
        XCTAssertTrue(ai.contains("写真は外に送りません"), ai)
        XCTAssertTrue(ai.contains("題") && ai.contains("説明") && ai.contains("タグ"), ai)
        // 使えない機種では候補を出さない（説明の「だけ」と合う。設定を書き換えず、使えない答えのときの判定で見る）
        XCTAssertFalse(OnDeviceAI.Status.unavailable("deviceNotEligible").isAvailable)
        // 文で探す: 例の文は、書いたとおり季節と時間帯に読む。
        // 2026-12-02（札 #797・案A）: 検索欄の案内は「場所、観光スポット、人」に替えた（例の文は欄の案内ではなくなった）。
        // 文はキーボードの「検索」で送れば今も同じに読む
        let search = v.items[1].detail.ja
        XCTAssertTrue(search.contains("「京都 紅葉 夜」"), search)
        let r = SearchSentence.readByTable("京都 紅葉 夜")
        XCTAssertEqual(r.text, "京都")
        XCTAssertEqual(r.season, .autumn)
        XCTAssertEqual(r.dayPart, .night)
        for item in v.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "綴じ", "・", "·",
                             "撮影スポット", "手に取", "とっておく", "しおり"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
            XCTAssertFalse(item.title.en.contains("·") || item.detail.en.contains("·"), item.title.ja)
        }
    }

    /// 1.1.94（2026-11-15）: コメントへの返信とストーリーのメンションの通知（札 #618 案2・`PushService.pushKeys` = 2）・
    /// 見頃のお知らせから観光スポットの頁か「行きたい場所」を開く（`SeasonReminder.destination`）・ログインしていない
    /// ホームの「登録するとできること」（札 #618 案1・`SignUpBenefit`）。ログアウトの記録（札 #617）は利用者に見えないので載せない。
    /// 中黒・禁止語なし・画面の名前は画面と同じ
    func testVersion1194() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.1.94" })
        XCTAssertEqual(v.version, "1.1.94")
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 11, day: 15))
        XCTAssertEqual(v.items.map(\.title.ja), ["返信やメンションの通知が届く", "見頃のお知らせから、その場所が開く",
                                                 "登録するとできることがホームに出る"])
        XCTAssertEqual(Set(v.items.map(\.symbol)).count, v.items.count, "記号が重複している")
        // どれも行き先を付けない（通知は押して確かめる物ではない。登録の札はログインしている人のホームには出ない）
        XCTAssertEqual(v.items.map(\.destination), [nil, nil, nil])
        // 返信とメンションは、段 2 の鍵を名乗る端末にだけ届く（`PushService.pushKeys`）
        XCTAssertGreaterThanOrEqual(PushService.pushKeys, 2)
        // 「行きたい場所」はマイページのタブの名前と同じ。何か所かのときにそこへ行く（`SeasonReminder.destination`）
        XCTAssertTrue(v.items[1].detail.ja.contains("「\(ProfileTab.wishlist.label)」"), v.items[1].detail.ja)
        XCTAssertEqual(SeasonReminder.destination(["kind": SeasonReminder.kind, SeasonReminder.slugsKey: ["a", "b"]]), .wishlist)
        XCTAssertEqual(SeasonReminder.destination(["kind": SeasonReminder.kind, SeasonReminder.slugsKey: ["a"]]), .spot(slug: "a"))
        // 段の眉ラベルと同じ言葉、札の枚数と同じ数
        XCTAssertTrue(v.items[2].title.ja.contains(SignUpBenefit.heading), v.items[2].title.ja)
        XCTAssertEqual(SignUpBenefit.allCases.count, 4)
        XCTAssertTrue(v.items[2].detail.ja.contains("4枚"), v.items[2].detail.ja)
        for item in v.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "綴じ", "・", "·",
                             "撮影スポット", "手に取", "とっておく", "しおり"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
            XCTAssertFalse(item.title.en.contains("·") || item.detail.en.contains("·"), item.title.ja)
        }
    }

    /// 1.1.93（2026-11-15）: 題を打ったまま投稿すると、投稿が終わったあとに落ちる不具合の直し（札 #616）・
    /// 撮影地の候補の行の当たりを縦 44pt に（人間工学の点検）。中黒・禁止語なし・ボタンの名前は画面と同じ
    func testVersion1193() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.1.93" })
        XCTAssertEqual(v.version, "1.1.93")
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 11, day: 15))
        XCTAssertEqual(v.items.map(\.title.ja), ["投稿したあとに落ちないように", "撮影地の候補を押しやすく"])
        XCTAssertEqual(Set(v.items.map(\.symbol)).count, v.items.count, "記号が重複している")
        XCTAssertEqual(v.items.map(\.destination), [nil, nil])
        // ボタンの名前は画面と同じ（`UploadSubmitBar` の1枚のとき）
        XCTAssertTrue(v.items[0].detail.ja.contains("「\(UploadSubmitBar.title(count: 1))」"), v.items[0].detail.ja)
        // 当たりを広げたのは縦（`PlaceSuggestionRow.hitHeight`＝44pt）
        XCTAssertEqual(PlaceSuggestionRow.hitHeight, WebTheme.minTapTarget)
        XCTAssertTrue(v.items[1].detail.ja.contains("縦"), v.items[1].detail.ja)
        for item in v.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "綴じ", "・", "·",
                             "撮影スポット", "手に取", "とっておく", "しおり"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
            XCTAssertFalse(item.title.en.contains("·") || item.detail.en.contains("·"), item.title.ja)
        }
    }

    /// 1.1.92（2026-11-15）: 投稿の前のプレビュー（#409）・プロフィールのリンクのコピーと共有（#545）・ホームに新しい投稿を
    /// 混ぜる、はじめての投稿の印、今週のお題（#537）。運営者のメニューの名前（admin-menu-label）は運営者にしか見えないので載せない。
    /// 中黒・禁止語なし・ボタンの名前は画面と同じ
    func testVersion1192() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.1.92" })
        XCTAssertEqual(v.version, "1.1.92")
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 11, day: 15))
        XCTAssertEqual(v.items.map(\.title.ja), ["投稿する前に見え方をプレビュー", "プロフィールのリンクを送れる",
                                                 "ホームに新しい投稿が混ざる", "今週のお題"])
        XCTAssertEqual(Set(v.items.map(\.symbol)).count, v.items.count, "記号が重複している")
        XCTAssertEqual(v.items.map(\.destination), [nil, .mypage, .home, .home])
        // ボタンと印の名前は画面と同じ（`PostPreview.buttonTitle`・`ProfileQRText`・`ProfileShareLink`・`HomeTileText.firstPost`・`WeeklyThemeCard`）
        XCTAssertTrue(v.items[0].detail.ja.contains("「\(PostPreview.buttonTitle)」"), v.items[0].detail.ja)
        for name in [ProfileQRText.title, ProfileShareLink.copyLabel, ProfileShareLink.shareLabel, ProfileShareLink.shareProfileLabel] {
            XCTAssertTrue(v.items[1].detail.ja.contains(name), name)
        }
        XCTAssertTrue(v.items[2].detail.ja.contains("「\(HomeTileText.firstPost)」"), v.items[2].detail.ja)
        XCTAssertTrue(v.items[3].detail.ja.contains("「参加する」"), v.items[3].detail.ja)
        // 「3日以内」は新しい投稿の長さ（`HomeFreshMix.window`＝72 時間）と同じ
        XCTAssertEqual(HomeFreshMix.window, 3 * 24 * 60 * 60)
        XCTAssertTrue(v.items[2].detail.ja.contains("3日以内"), v.items[2].detail.ja)
        for item in v.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "綴じ", "・", "·",
                             "撮影スポット", "手に取", "とっておく", "しおり"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
            XCTAssertFalse(item.title.en.contains("·") || item.detail.en.contains("·"), item.title.ja)
        }
    }

    /// 1.1.91（2026-11-14）: 意見を送るのを断られても本文を残す（feedback-keep-draft）・投稿の題の欄がキーボードに隠れない（#607）・
    /// 共有カードの額装とフィルムと縦書き、切り取られても字が欠けない（share-card-platform-crops）・トランクのラベルの線（#605）・
    /// ストーリー用の搭乗券の場面の言葉を外す（travel-pass-phase-label）・「この写真を見て撮影」をボタンとして読む（#531）。
    /// 中黒・禁止語なし
    func testVersion1191() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.1.91" })
        XCTAssertEqual(v.version, "1.1.91")
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 11, day: 14))
        XCTAssertEqual(v.items.map(\.title.ja), ["意見を送れなくても、書いた文は残る", "投稿の題を打っても、欄がキーボードに隠れない",
                                                 "SNS に載せるカードに額装、フィルム、縦書き", "トランクのラベルに線が出ない",
                                                 "ストーリー用の搭乗券をすっきり", "「この写真を見て撮影」を VoiceOver で押せる"])
        XCTAssertEqual(Set(v.items.map(\.symbol)).count, v.items.count, "記号が重複している")
        XCTAssertEqual(v.items.map(\.destination), [nil, nil, nil, .mypage, nil, nil])
        // 共有カードの型の名前は選ぶ画面の名前と同じ（`SignatureShareCardSheet` の 額装・フィルム・縦書き）
        for name in ["額装", "フィルム", "縦書き"] {
            XCTAssertTrue(v.items[2].detail.ja.contains(name), name)
        }
        // 送り直すボタンの名前は画面と同じ「もう一度送る」（`FeedbackSheet`）
        XCTAssertTrue(v.items[0].detail.ja.contains("「もう一度送る」"), v.items[0].detail.ja)
        for item in v.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "綴じ", "・", "·",
                             "撮影スポット", "手に取", "とっておく", "しおり"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
            XCTAssertFalse(item.title.en.contains("·") || item.detail.en.contains("·"), item.title.ja)
        }
    }

    /// 1.1.90（2026-11-14・1.1.88 と 1.1.89 はストーリーの落ちる件 #602・#603 だけで項目なし）: 人間工学の点検（#188）の大きく見るを下に引いて閉じる・投稿するを下の主ボタン・書きかけを払うと確かめ・
    /// 入力欄の見本の字・探すの押し直し・乗車券の ‹ ›・とおまわり号の部屋の ⟲ ⟳ と、すれちがい乗車券の言葉の統一（pass-wording）・ストーリーに載せる画面の背景（story-share-backdrop）・ホームの札の出典（home-card-attribution）・大きい文字とコントラストと角の当たり（188-ergo-a11y）・共有カードの新しい型と安全域（share-card-audit）・ストーリーの場所と最近の検索とログインの右下のキー（ergo-followup-3）・「行きたい」の旗（#593）・旅行プランの会話の通報（#597）。
    /// 中黒・禁止語なし
    func testVersion1190() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.1.90" })
        XCTAssertEqual(v.version, "1.1.90")
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 11, day: 14))
        XCTAssertEqual(v.items.map(\.title.ja), ["写真を大きく見る画面は下に引いて閉じる", "投稿するは下の大きなボタンに",
                                                 "ストーリーに載せる画面の背景を写真の色に",
                                                 "SNS に載せるカードに新しいデザイン3つ", "カードの文字を端から離して見やすく",
                                                 "書きかけでも下へスワイプすると確かめが出る", "入力欄の見本の字を読みやすく",
                                                 "大きい文字やコントラストを上げる設定でも見やすく", "角の閉じるを押しやすく",
                                                 "探すをもう一度押すとすぐ打てる", "探すで前に探した言葉を出す",
                                                 "ストーリーの場所は数文字で候補から選べる", "ログインはキーボードの右下で次へ進める",
                                                 "乗車券は ‹ › でもめくれる",
                                                 "すれちがい乗車券の言葉をわかりやすく", "ホームの札で、誰の写真かが切れずに見える",
                                                 "「行きたい」の印を旗に",
                                                 "旅行プランの会話で通報できる"])
        XCTAssertEqual(Set(v.items.map(\.symbol)).count, v.items.count, "記号が重複している")
        XCTAssertEqual(v.items.map(\.destination), [nil, nil, nil, nil, nil, nil, nil, nil, nil, .search, .search, nil, nil, nil, nil, .home, nil, nil])
        // 払うと確かめるのは書きかけがあるときだけ（何も無ければそのまま閉じる・`sheetSwipeGuard`）
        XCTAssertTrue(v.items[5].detail.ja.contains("保存せずに閉じる") && v.items[5].detail.ja.contains("そのまま閉じます"),
                      v.items[5].detail.ja)
        // 旅行プランの会話の通報は長押しから（`TripMessageMenu`・札 #597）
        XCTAssertTrue(v.items[17].detail.ja.contains("長押し"), v.items[17].detail.ja)
        // 乗車券の項は呼び名の統一に合わせて「カード」「束」と書かない（`PassWordingTests`）
        for item in v.items[13...14] {
            XCTAssertFalse(item.detail.ja.contains("カード") || item.detail.ja.contains("束"), item.detail.ja)
        }
        for item in v.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "綴じ", "・", "·",
                             "撮影スポット", "手に取", "とっておく", "しおり"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
            XCTAssertFalse(item.title.en.contains("·") || item.detail.en.contains("·"), item.title.ja)
        }
    }

    /// 1.1.87（2026-11-14）: ホームが1本の並び（#595）・探すの文字入力（#590）・アプリ全体を軽く（#594）・
    /// 写真の詳細を下に引いて戻る（#592）・マイページのタブが絵と字（#187）・共有カードの帯・シートの閉じるを左上に（#187）。
    /// ホームの並びは「おすすめ」と書かない（`HomeFeed` の注記: 推薦の仕組みがあるように見せない）。中黒・禁止語なし
    func testVersion1187() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.1.87" })
        XCTAssertEqual(v.version, "1.1.87")
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 11, day: 14))
        XCTAssertEqual(v.items.map(\.title.ja), ["ホームは1本の並びに", "探すの文字入力が軽く", "アプリ全体を軽く",
                                                 "写真の詳細は下に引いて戻る", "マイページのタブに絵を添えて",
                                                 "共有カードの帯で写真を大きく", "閉じるは左上にそろえて"])
        XCTAssertEqual(Set(v.items.map(\.symbol)).count, v.items.count, "記号が重複している")
        XCTAssertEqual(v.items.map(\.destination), [.home, .search, nil, nil, .mypage, nil, nil])
        // ホーム: フォロー中の人の新しい写真が上、新しく載った写真が混ざる（`HomeFeed`）
        let home = v.items[0].detail.ja
        XCTAssertTrue(home.contains("フォロー中の人の新しい写真") && home.contains("混ざ"), home)
        XCTAssertFalse(home.contains("おすすめ"), "推薦の仕組みがあるように読める")
        // 共有カード: 写真が大きくなるのは撮影情報が無いときだけ
        XCTAssertTrue(v.items[5].detail.ja.contains("撮影情報が無い"), v.items[5].detail.ja)
        for item in v.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "綴じ", "・", "·",
                             "撮影スポット", "手に取", "とっておく", "しおり"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
            XCTAssertFalse(item.title.en.contains("·") || item.detail.en.contains("·"), item.title.ja)
        }
    }

    /// 🔴 **1.1.72（2026-11-07）は、App Store の版 1.0.87 以降の見える変更をまとめた1エントリ。**
    /// `pending` は「見た版より新しい版を全部」（今の版を上限にしない）なので、
    /// - 1.0.87 の人: 1.1.72 → 1.1.18 → 1.1.16 → 1.1.15 → 1.1.14 の順に、重複なく全部（1.0.82 以前は出ない）
    /// - 1.1.71（TestFlight）の人: 1.1.72 だけ。次の版が 1.1.73 以降になっても 1.1.72 の分は出る
    /// - 新しいインストール・同じ版の2回目: 出ない
    /// 1.1.85（2026-11-12 にまとめ）: 探すの地図・旅行プランの検索と ≡・SNS の3案・写真だけを大きく見る・説明なしで分かる6件。
    /// 「手に取って運ぶ」（1.1.84 から止め、2026-11-25 に消した）は書かない。中黒・禁止語なし、公式の場所は「観光スポット」
    /// 1.1.86（2026-11-14 秘書室）: 移動の行から Apple のマップ・大きい文字（点検 2026-11-13）
    func testVersion1186() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.1.86" })
        XCTAssertEqual(v.version, "1.1.86")
        XCTAssertEqual(v.date, WhatsNew.Day(year: 2026, month: 11, day: 14))
        XCTAssertEqual(v.items.map(\.title.ja), ["移動の行から Apple のマップへ", "大きい文字でも読みやすく"])
        XCTAssertEqual(Set(v.items.map(\.symbol)).count, v.items.count, "記号が重複している")
        // 開く手段は `TripTravel.mapsMode`（近ければ徒歩・ほかは公共交通・無ければ車）
        XCTAssertTrue(v.items[0].detail.ja.contains("徒歩") && v.items[0].detail.ja.contains("車"), v.items[0].detail.ja)
    }

    func testVersion1185() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v1185 = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.1.85" })
        XCTAssertEqual(v1185.version, "1.1.85")
        // 出す日（日本時間・2026-11-12 秘書室）
        XCTAssertEqual(v1185.date, WhatsNew.Day(year: 2026, month: 11, day: 13))
        XCTAssertEqual(v1185.items.map(\.title.ja), [
            "地図は地方の名前を押して選ぶ", "旅行プランに場所を探して足す", "旅行プランの順番は ≡ で運ぶ",
            "投稿したらすぐ共有", "おすすめの人", "観光スポットをメッセージで送る", "写真だけを大きく見る",
            "プロフィールの先頭にピン留め", "編集中に元の写真と比べる", "参加したアルバムを一覧から消す", "言葉をわかりやすく",
        ])
        XCTAssertEqual(Set(v1185.items.map(\.symbol)).count, v1185.items.count, "記号が重複している")
        // 中身に合う文か（2026-11-12 確かめ役の指摘）
        func detail(_ title: String) throws -> WhatsNew.Item {
            try XCTUnwrap(v1185.items.first { $0.title.ja == title }, title)
        }
        // 地図: 開いたときは選ばず、県の札を件数の多い順（`SpotPrefectureIndex.nationalCards`）
        let map = try detail("地図は地方の名前を押して選ぶ")
        XCTAssertTrue(map.detail.ja.contains("県の札を観光スポットの多い順"), map.detail.ja)
        // ≡: 外した場所を戻せるのは、その画面を開いている間だけ。英語はボタンの名前（`TripPlanDetailView` の "Restore"）
        let reorder = try detail("旅行プランの順番は ≡ で運ぶ")
        XCTAssertTrue(reorder.detail.ja.contains("開いている間"), reorder.detail.ja)
        XCTAssertTrue(reorder.detail.en.contains("Restore") && reorder.detail.en.contains("While the trip plan is open"),
                      reorder.detail.en)
        XCTAssertFalse(reorder.detail.en.contains("Undo"), "ボタンの名前は Restore")
        // 共有カード: 出るのは全体に公開の投稿だけ（`ThreadsShare.isEligible`）
        let card = try detail("投稿したらすぐ共有")
        XCTAssertTrue(card.detail.ja.contains("全体に公開"), card.detail.ja)
        // 観光スポットを送れるのは、会話がある相手だけ（`DMSpotShare.unreachablePeers`）
        let spot = try detail("観光スポットをメッセージで送る")
        XCTAssertTrue(spot.detail.ja.contains("やりとりしている相手"), spot.detail.ja)
        XCTAssertFalse(spot.detail.ja.contains("友達に"), "誰にでも送れるように読める")
        for item in v1185.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "綴じ", "・", "·",
                             "撮影スポット", "手に取", "とっておく", "しおり"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
            XCTAssertFalse(item.title.en.contains("·") || item.detail.en.contains("·"), item.title.ja)
        }
    }

    /// 1.1.84（2026-11-12・これまで 1.1.83 と呼んでいた大きなまとめ）: 入った章ごとに1項目。中黒・禁止語なし、
    /// 公式の場所は「観光スポット」
    func testVersion1184OneItemPerChapter() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v1184 = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.1.84" })
        XCTAssertEqual(v1184.version, "1.1.84")
        XCTAssertEqual(v1184.date, WhatsNew.Day(year: 2026, month: 11, day: 12))
        // 章: 状態・ストーリー・投稿・トランク・指ひとつ・旅をストーリーに・置き場・DM の旅行プラン・
        // 旅行プランの共有・QR・送信の取り消し・ストーリーを残す既定・観光スポットを払う・意見箱
        // （「SNS をもっと SNS に」は DM の会話が固まる件で 1.1.84 から外した）
        XCTAssertEqual(v1184.items.count, 14)
        XCTAssertFalse(v1184.items.contains { $0.title.ja == "投稿したらすぐ共有" }, "外した章の項目が残っている")
        XCTAssertEqual(Set(v1184.items.map(\.symbol)).count, v1184.items.count, "記号が重複している")
        XCTAssertEqual(Set(v1184.items.map(\.title.ja)).count, v1184.items.count)
        for item in v1184.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "綴じ", "・", "·",
                             "撮影スポット"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
            XCTAssertFalse(item.title.en.contains("·") || item.detail.en.contains("·"), item.title.ja)
        }
    }

    /// 1.1.83（2026-11-12・#577）: 人の写真はストーリーに載せない・カードにして書き出さない（owner の原則）
    func testVersion1183OthersPhotos() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        let v1183 = try XCTUnwrap(WhatsNew.decode(data).first { $0.version == "1.1.83" })
        XCTAssertEqual(v1183.date, WhatsNew.Day(year: 2026, month: 11, day: 12))
        XCTAssertEqual(v1183.items.map(\.title.ja), ["写真は撮った人のもの"])
        for item in v1183.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "綴じ", "・", "·"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
        }
    }

    func testVersion1172SummarizesChangesSince1087() async throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
        // 1.1.97・1.1.96・1.1.95・1.1.94・1.1.93・1.1.92・1.1.91・1.1.90・1.1.87・1.1.86・1.1.85・1.1.84・1.1.83 はそれぞれの試験で見る。ここは 1.1.82 から
        // （数で飛ばすと、新しい版を上に足すたびにずれるので、版で切る・2026-12-14）
        let all = Array(WhatsNew.decode(data).drop(while: { $0.version != "1.1.82" }))
        // 1.1.82（2026-11-11・札 #541・#524・#526・#521）: DM の新しい見た目・写真をストーリーで紹介・コメントに返信・
        // 探すの撮影スポットの地図（おすすめの新しい投稿・今週のお題 #537 は #540 が分かるまで次の版へ）・録画は押し続けない・トランクが軽く・日をまたぐ移動の目安・検索エンジンに出さない
        let v1182 = try XCTUnwrap(all.first)
        XCTAssertEqual(v1182.version, "1.1.82")
        XCTAssertEqual(v1182.date, WhatsNew.Day(year: 2026, month: 11, day: 11))
        XCTAssertEqual(v1182.items.map(\.title.ja), ["メッセージが新しい見た目に", "写真をストーリーで紹介", "コメントに返信",
                                                     "観光スポットを地図から探す",
                                                     "ストーリーの録画は押し続けなくてよい", "旅のトランクが軽く", "日をまたぐ移動の目安",
                                                     "検索エンジンにプロフィールを出さない"])
        XCTAssertEqual(v1182.items.map(\.destination), [nil, nil, nil, .search, nil, nil, nil, nil])
        XCTAssertEqual(Set(v1182.items.map(\.symbol)).count, v1182.items.count, "記号が重複している")
        for item in v1182.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "綴じ", "キャンプ場"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
        }
        // 1.1.81（2026-11-11・札 #524・とおまわり号を減らす）: 探すから撮影スポットの一覧・とおまわり号の中をすっきり
        let v1181 = try XCTUnwrap(all.dropFirst().first)
        XCTAssertEqual(v1181.version, "1.1.81")
        // とおまわり号の中をすっきり、は 2026-11-23 に機能と一緒に外した（札 #709）
        XCTAssertEqual(v1181.items.map(\.title.ja), ["探すから撮影スポットの一覧"])
        XCTAssertEqual(v1181.items.map(\.destination), [.search])
        for item in v1181.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "綴じ"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
        }
        // 1.1.80（2026-11-11・札 #521）: 旅行プランの移動の目安・撮影スポットから旅行プランに入れる
        let v1180 = try XCTUnwrap(all.dropFirst(2).first)
        XCTAssertEqual(v1180.version, "1.1.80")
        XCTAssertEqual(v1180.date, WhatsNew.Day(year: 2026, month: 11, day: 11))
        XCTAssertEqual(v1180.items.map(\.title.ja), ["旅行プランに、移動の目安が出る", "撮影スポットから旅行プランに入れる"])
        // 旅行プランの入口は画面ごとに違うので、どちらも説明だけ（矢印なし）
        XCTAssertEqual(v1180.items.map(\.destination), [nil, nil])
        for item in v1180.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "綴じ"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
        }
        // 1.1.79（2026-11-10・札 #507・#519）: プロフィールからメッセージ・すれちがい帳の頭の行・撮影スポットから構図一覧
        let newest = try XCTUnwrap(all.dropFirst(3).first)
        XCTAssertEqual(newest.version, "1.1.79")
        XCTAssertEqual(newest.date, WhatsNew.Day(year: 2026, month: 11, day: 10))
        XCTAssertEqual(newest.items.map(\.title.ja), ["プロフィールからメッセージを送れる", "すれちがい帳で、乗車券の状態が分かる", "撮影スポットから構図一覧を開ける"])
        XCTAssertEqual(newest.items.map(\.detail.ja), [
            "フォローしている人のプロフィールの「メッセージ」と、メッセージの画面の右上の鉛筆から、会話を始められます。",
            "帳のいちばん上に、オンかオフかと、止まっている訳が出ます。押すと設定を開けます。",
            "構図のヒントの下の「構図一覧を見る」から、説明と作例を見られます。",
        ])
        // メッセージはホーム（右上の吹き出し）へ、帳の項目はすれちがい帳を積む。構図一覧の項目は説明だけ（矢印なし）
        XCTAssertEqual(newest.items.map(\.destination), [.home, .passBook, nil])
        for item in newest.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "綴じ"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
        }
        let releases = Array(all.dropFirst(4))
        // 1.1.78（2026-11-10）: 行った県を押した数だけ数える（札 #510）・すれちがい乗車券がすぐ届く（札 #513）
        XCTAssertEqual(releases.first?.version, "1.1.78")
        XCTAssertEqual(releases.first?.date, WhatsNew.Day(year: 2026, month: 11, day: 10))
        XCTAssertEqual(releases.first?.items.map(\.title.ja), ["行った県は押した数だけ数える", "すれちがい乗車券がすぐ届く"])
        // 行った県の項目は行った県の地図を積む（札 #519・確かめ役の任意 B）
        XCTAssertEqual(releases.first?.items.compactMap(\.destination), [.visitedMap, .home])
        for item in releases.first?.items ?? [] {
            for text in [item.title.ja, item.detail.ja] {
                for word in ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所"] {
                    XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)")
                }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
        }
        // 1.1.77（2026-11-10）: メッセージ（DM・札 #505）とストーリーの返信が残ること
        XCTAssertEqual(releases[1].version, "1.1.77")
        XCTAssertEqual(releases[1].date, WhatsNew.Day(year: 2026, month: 11, day: 10))
        XCTAssertEqual(releases[1].items.map(\.title.ja), ["メッセージが使えるように", "ストーリーの返信がメッセージに残る"])
        XCTAssertEqual(releases[1].items.compactMap(\.destination), [.home, .home])
        let banned1177 = ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "キャンプ場"]
        for item in releases[1].items {
            for text in [item.title.ja, item.detail.ja] {
                for word in banned1177 { XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)") }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
        }
        // 1.1.76（2026-11-09）: 行った県の地図の段の色（板 04b）
        XCTAssertEqual(releases[2].version, "1.1.76")
        XCTAssertEqual(releases[2].date, WhatsNew.Day(year: 2026, month: 11, day: 9))
        XCTAssertEqual(releases[2].items.map(\.title.ja), ["行った県の地図が見分けやすく"])
        XCTAssertEqual(releases[2].items.compactMap(\.destination), [.mypage])
        XCTAssertEqual(releases[3].version, "1.1.75")
        XCTAssertEqual(releases[3].date, WhatsNew.Day(year: 2026, month: 11, day: 9))
        XCTAssertEqual(releases[3].items.map(\.title.ja), ["ストーリーのカメラにズーム、フラッシュ、タイマー", "動画の切り取りとフィルター", "ストーリーに手描き"])
        XCTAssertEqual(releases[4].version, "1.1.74")
        let latest = try XCTUnwrap(releases.dropFirst(5).first)
        XCTAssertEqual(latest.version, "1.1.72")
        XCTAssertEqual(latest.date, WhatsNew.Day(year: 2026, month: 11, day: 7))
        // 「とおまわり号の中に入れます」は 2026-11-23 に機能と一緒に外した（札 #709）
        XCTAssertEqual(latest.items.count, 9)
        XCTAssertEqual(latest.items.map(\.symbol).count, Set(latest.items.map(\.symbol)).count, "記号が重複している")
        XCTAssertEqual(Set(latest.items.map(\.title.ja)).count, latest.items.count)
        for destination in latest.items.compactMap(\.destination) {
            XCTAssertTrue([WhatsNew.Destination.home, .search, .map, .mypage].contains(destination))
        }
        // 禁止語（CLAUDE.md の言葉の好み・場所の呼び名）。外した機能（写真で作るキャンプ場）も入れない
        let banned = ["撮りどき", "捨て", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所", "キャンプ場"]
        for item in v1180.items {
            for text in [item.title.ja, item.detail.ja] {
                for word in banned { XCTAssertFalse(text.contains(word), "\(item.title.ja): \(word)") }
            }
            XCTAssertFalse(item.title.en.isEmpty || item.detail.en.isEmpty, item.title.ja)
        }
        // 1.0.87 の人: 重複なく、新しい順に全部
        let from1087 = WhatsNew.pending(releases: all, seen: "1.0.87", current: "1.1.72", usedBefore: true)
        XCTAssertEqual(from1087.map(\.version), ["1.1.82", "1.1.81", "1.1.80", "1.1.79", "1.1.78", "1.1.77", "1.1.76", "1.1.75", "1.1.74", "1.1.72", "1.1.18", "1.1.16", "1.1.15", "1.1.14"])
        let titles = from1087.flatMap(\.items).map(\.title.ja)
        XCTAssertEqual(Set(titles).count, titles.count, "1.0.87 の人に同じ題が2回出る")
        // 1.1.71 の人は 1.1.77・1.1.76・1.1.75・1.1.74・1.1.72。ワークフローが 1.1.73 を付けても出る
        for current in ["1.1.82", "1.1.81", "1.1.80", "1.1.79", "1.1.78"] {
            XCTAssertEqual(WhatsNew.pending(releases: all, seen: "1.1.71", current: current, usedBefore: true)
                .map(\.version), ["1.1.82", "1.1.81", "1.1.80", "1.1.79", "1.1.78", "1.1.77", "1.1.76", "1.1.75", "1.1.74", "1.1.72"], current)
        }
        // 1.1.77 を見た人には 1.1.79・1.1.78。1.1.78 を見た人には 1.1.79 だけ。1.1.79 を見た人には出さない
        XCTAssertEqual(WhatsNew.pending(releases: all, seen: "1.1.77", current: "1.1.79", usedBefore: true)
            .map(\.version), ["1.1.82", "1.1.81", "1.1.80", "1.1.79", "1.1.78"])
        XCTAssertEqual(WhatsNew.pending(releases: all, seen: "1.1.78", current: "1.1.79", usedBefore: true)
            .map(\.version), ["1.1.82", "1.1.81", "1.1.80", "1.1.79"])
        XCTAssertTrue(WhatsNew.pending(releases: all, seen: "1.1.79", current: "1.1.79", usedBefore: true).isEmpty)
        // 1.1.79 を見た人には 1.1.80 だけ
        XCTAssertEqual(WhatsNew.pending(releases: all, seen: "1.1.79", current: "1.1.80", usedBefore: true)
            .map(\.version), ["1.1.82", "1.1.81", "1.1.80"])
        // 1.1.76 を見た人には 1.1.79・1.1.78・1.1.77
        XCTAssertEqual(WhatsNew.pending(releases: all, seen: "1.1.76", current: "1.1.79", usedBefore: true)
            .map(\.version), ["1.1.82", "1.1.81", "1.1.80", "1.1.79", "1.1.78", "1.1.77"])
        // 1.1.75 を見た人には 1.1.77・1.1.76
        XCTAssertEqual(WhatsNew.pending(releases: all, seen: "1.1.75", current: "1.1.79", usedBefore: true)
            .map(\.version), ["1.1.82", "1.1.81", "1.1.80", "1.1.79", "1.1.78", "1.1.77", "1.1.76"])
        // 1.1.74 を見た人には 1.1.77・1.1.76・1.1.75
        XCTAssertEqual(WhatsNew.pending(releases: all, seen: "1.1.74", current: "1.1.79", usedBefore: true)
            .map(\.version), ["1.1.82", "1.1.81", "1.1.80", "1.1.79", "1.1.78", "1.1.77", "1.1.76", "1.1.75"])
        // 1.1.72 を見た人には 1.1.77・1.1.76・1.1.75・1.1.74
        XCTAssertEqual(WhatsNew.pending(releases: all, seen: "1.1.72", current: "1.1.79", usedBefore: true)
            .map(\.version), ["1.1.82", "1.1.81", "1.1.80", "1.1.79", "1.1.78", "1.1.77", "1.1.76", "1.1.75", "1.1.74"])
        XCTAssertTrue(WhatsNew.pending(releases: all, seen: nil, current: "1.1.72", usedBefore: false).isEmpty)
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
        // 見出しは読み上げを持ち、区切り線は札の行の間の線と同じ部品
        XCTAssertTrue(view.contains(".accessibilityLabel(spoken)"))
        XCTAssertTrue(view.contains("JPCardDivider()"))
        let settings = try AppSources.text("Sources/JourneyPhoto/Features/Settings/SettingsView.swift")
        XCTAssertTrue(settings.contains("\"settings.whatsNew\""))
        // 設定からは全部の版を履歴の形で（最新の版だけに切らない・2026-10-18）
        XCTAssertTrue(settings.contains("WhatsNewView(releases: WhatsNew.bundled(), mode: .history, primaryTitle: Labels.Common.close)"),
                      "設定から開いた「新しくなったこと」が履歴になっていない")
        XCTAssertFalse(settings.contains("WhatsNew.bundled().prefix(1)"))
    }

    /// 出した版には日付を入れる（履歴の区切りの見出し「1.0.82 · 10月10日」）。版の重複が無い
    func testBundledReleasesCarryDates() async throws {
        let releases = WhatsNew.decode(try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json"))
        let dates = Dictionary(uniqueKeysWithValues: releases.map { ($0.version, $0.date) })
        XCTAssertEqual(dates["1.1.16"] ?? nil, WhatsNew.Day(year: 2026, month: 10, day: 18))
        XCTAssertEqual(dates["1.1.15"] ?? nil, WhatsNew.Day(year: 2026, month: 10, day: 18))
        XCTAssertEqual(dates["1.1.14"] ?? nil, WhatsNew.Day(year: 2026, month: 10, day: 18))
        XCTAssertEqual(dates["1.0.82"] ?? nil, WhatsNew.Day(year: 2026, month: 10, day: 10))
        XCTAssertEqual(dates["1.0.73"] ?? nil, WhatsNew.Day(year: 2026, month: 10, day: 9))
        XCTAssertEqual(dates["1.0.67"] ?? nil, WhatsNew.Day(year: 2026, month: 10, day: 4))
        XCTAssertEqual(Set(releases.map(\.version)).count, releases.count, "版が重複している")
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
