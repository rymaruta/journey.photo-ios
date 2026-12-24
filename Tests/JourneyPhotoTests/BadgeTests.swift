import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// バッジと Pro マークの受け取り（第1段階・2026-10-09）。
///
/// **サーバーは並行して作っている途中。** 古いサーバーは項目を返さず、新しい項目は
/// 型が揺れうる。どちらでもプロフィール全体の復号を落とさないことを見張る。
final class BadgeDecodingTests: XCTestCase {

    private func profile(_ json: String) throws -> UserProfile {
        try JSONDecoder.api.decode(UserProfile.self, from: Data(json.utf8))
    }

    /// 古いサーバー（項目が無い）: バッジ無し・Pro でない・印の形は既定の絞り羽根
    func testOldServerWithoutBadgeFields() throws {
        let p = try profile(#"{"userId":"u1","displayName":"丸田"}"#)
        XCTAssertTrue(p.earnedBadges.isEmpty)
        XCTAssertNil(p.shownBadge)
        XCTAssertNil(p.chosenBadgeKey)
        XCTAssertFalse(p.isPro)
        XCTAssertEqual(p.markStyle, .iris)
    }

    func testReadsBadgesChosenBadgeAndPro() throws {
        let p = try profile("""
        {"userId":"u1","badges":{"prefectures":{"tier":2,"at":"2026-10-01T09:00:00Z"},
         "earlyUser":{"tier":1,"at":"2026-09-01T00:00:00.000Z"}},
         "displayBadge":"prefectures","pro":true,"proMarkStyle":"plate"}
        """)
        XCTAssertEqual(p.earnedBadges["prefectures"], EarnedBadge(key: "prefectures", tier: 2, at: "2026-10-01T09:00:00Z"))
        XCTAssertEqual(p.shownBadge?.key, "prefectures")
        XCTAssertEqual(p.shownBadge?.tier, 2)
        XCTAssertTrue(p.isPro)
        XCTAssertEqual(p.markStyle, .plate)
    }

    /// **型の揺れで全体を落とさない。** 壊れたバッジ1つだけ落とし、ほかは読む
    func testBrokenFieldsDoNotBreakTheProfile() throws {
        let p = try profile("""
        {"userId":"u1","displayName":"丸田",
         "badges":{"first":{"tier":"1"},"night":{"tier":"x"},"wish":{"tier":0},"books":"bad","seasons":{"tier":3.0}},
         "displayBadge":42,"pro":"yes","proMarkStyle":"rainbow"}
        """)
        XCTAssertEqual(p.displayName, "丸田")
        XCTAssertEqual(p.earnedBadges["first"]?.tier, 1, "数の文字列も段として読む")
        XCTAssertEqual(p.earnedBadges["seasons"]?.tier, 3)
        XCTAssertNil(p.earnedBadges["night"])
        XCTAssertNil(p.earnedBadges["wish"], "0段は持っていない")
        XCTAssertNil(p.earnedBadges["books"])
        XCTAssertNil(p.chosenBadgeKey, "文字でない選択は「選んでいない」")
        XCTAssertFalse(p.isPro)
        XCTAssertEqual(p.markStyle, .iris, "知らない形は既定")
    }

    /// `badges` 自体が配列などで壊れていても、プロフィールは読める
    func testBadgesOfWrongShapeAreEmpty() throws {
        let p = try profile(#"{"userId":"u1","badges":[1,2,3],"displayBadge":"first"}"#)
        XCTAssertTrue(p.earnedBadges.isEmpty)
        XCTAssertEqual(p.chosenBadgeKey, "first")
        XCTAssertNil(p.shownBadge, "持っていない鍵を選んでいても名前の横には出さない")
    }

    func testNullValuesAreAbsent() throws {
        let p = try profile(#"{"userId":"u1","badges":null,"displayBadge":null,"pro":null,"proMarkStyle":null}"#)
        XCTAssertTrue(p.earnedBadges.isEmpty)
        XCTAssertNil(p.chosenBadgeKey)
        XCTAssertFalse(p.isPro)
    }

    // MARK: - GET /user/badges

    func testBadgeStatusReadsProgress() throws {
        let status = try JSONDecoder.api.decode(BadgeStatus.self, from: Data("""
        {"badges":{"prefectures":{"tier":1,"at":"2026-10-01T00:00:00Z"}},
         "progress":{"prefectures":{"count":13,"tier":1,"next":30},
                     "first":{"count":1,"tier":1,"next":null},
                     "night":{"count":"2","tier":0,"next":5},
                     "broken":{"tier":1}}}
        """.utf8))
        XCTAssertEqual(status.badges["prefectures"]?.tier, 1)
        XCTAssertEqual(status.progress["prefectures"], BadgeProgress(count: 13, tier: 1, next: 30))
        XCTAssertEqual(status.progress["first"], BadgeProgress(count: 1, tier: 1, next: nil))
        XCTAssertEqual(status.progress["night"], BadgeProgress(count: 2, tier: 0, next: 5))
        XCTAssertNil(status.progress["broken"], "数の無い項目は落とす")
    }

    /// **`badges` の無い応答は投げる**（形の違う応答を「何も持っていない」と混ぜない）
    func testBadgeStatusWithoutBadgesThrows() {
        XCTAssertThrowsError(try JSONDecoder.api.decode(BadgeStatus.self, from: Data(#"{"progress":{}}"#.utf8)))
    }

    func testBadgeStatusWithoutProgressStillReads() throws {
        let status = try JSONDecoder.api.decode(BadgeStatus.self, from: Data(#"{"badges":{}}"#.utf8))
        XCTAssertTrue(status.badges.isEmpty)
        XCTAssertTrue(status.progress.isEmpty)
    }
}

// MARK: - 送る形

final class BadgePatchTests: XCTestCase {

    private func json(_ patch: ProfilePatch) throws -> [String: Any] {
        let data = try JSONEncoder().encode(patch)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func profile(_ json: String) throws -> UserProfile {
        try JSONDecoder.api.decode(UserProfile.self, from: Data(json.utf8))
    }

    /// **外すときは null を送る。** nil は「触らない」で、JSON に載せない
    func testClearSendsNullAndUntouchedIsOmitted() throws {
        var patch = ProfilePatch()
        XCTAssertNil(try json(patch)["displayBadge"])

        patch.displayBadge = Clearable(nil)
        let cleared = try json(patch)
        XCTAssertTrue(cleared.keys.contains("displayBadge"))
        XCTAssertTrue(cleared["displayBadge"] is NSNull)

        patch.displayBadge = Clearable("first")
        patch.proMarkStyle = "plate"
        let set = try json(patch)
        XCTAssertEqual(set["displayBadge"] as? String, "first")
        XCTAssertEqual(set["proMarkStyle"] as? String, "plate")
    }

    /// 決めたときに送るものは**変わったものだけ**。何も変えなければ送らない
    func testNameSidePatchSendsOnlyChanges() throws {
        let p = try profile(#"{"userId":"u1","badges":{"first":{"tier":1},"night":{"tier":2}},"displayBadge":"first"}"#)
        XCTAssertEqual(NameSideChoice.initialSelection(p), "first")
        XCTAssertNil(NameSideChoice.patch(profile: p, selected: "first", style: .iris))

        let changed = try XCTUnwrap(NameSideChoice.patch(profile: p, selected: "night", style: .plate))
        XCTAssertEqual(changed.displayBadge, Clearable("night"))
        XCTAssertNil(changed.proMarkStyle, "Pro でない人は形を送らない")

        let cleared = try XCTUnwrap(NameSideChoice.patch(profile: p, selected: nil, style: .iris))
        XCTAssertEqual(cleared.displayBadge, Clearable(nil))
    }

    /// 🔴 **持っているがアプリの知らない鍵を飾っている人が「決める」だけ押しても外さない**（バグ調査 低-1）。
    /// 持っていない鍵（取り消された・古い値）は今までどおり消す
    func testNameSideKeepsUnknownOwnedBadge() throws {
        // 知らない鍵の例。"supporter" は Pro の枝でアプリが知る章になったので、まだ無い名前にする
        let unknown = try profile(#"{"userId":"u1","badges":{"futureChapter":{"tier":1},"first":{"tier":1}},"displayBadge":"futureChapter"}"#)
        XCTAssertNil(NameSideChoice.initialSelection(unknown))
        XCTAssertNil(NameSideChoice.patch(profile: unknown, selected: nil, style: .iris))
        // 選び直したら送る
        XCTAssertEqual(NameSideChoice.patch(profile: unknown, selected: "first", style: .iris)?.displayBadge, Clearable("first"))

        let revoked = try profile(#"{"userId":"u1","badges":{"first":{"tier":1}},"displayBadge":"night"}"#)
        XCTAssertEqual(NameSideChoice.patch(profile: revoked, selected: nil, style: .iris)?.displayBadge, Clearable(nil))
    }

    func testNameSidePatchSendsMarkStyleForPro() throws {
        let p = try profile(#"{"userId":"u1","pro":true,"proMarkStyle":"iris"}"#)
        let patch = try XCTUnwrap(NameSideChoice.patch(profile: p, selected: nil, style: .plate))
        XCTAssertEqual(patch.proMarkStyle, "plate")
        XCTAssertNil(patch.displayBadge)
    }

    // MARK: 名前の横の印の取り外し（2026-10-10 owner「メダルと同様に取り外しできるように」）

    /// Pro マークを外す: `"none"` を送る。開き直すと「外す」が選ばれていて、付け直せば形を送る
    func testRemovingAndRestoringProMark() throws {
        let p = try profile(#"{"userId":"u1","pro":true,"proMarkStyle":"plate"}"#)
        XCTAssertEqual(p.chosenProMark, .plate)
        let off = try XCTUnwrap(NameSideChoice.patch(profile: p, selected: nil, style: nil))
        XCTAssertEqual(off.proMarkStyle, "none")
        XCTAssertEqual(try json(off)["proMarkStyle"] as? String, "none")

        let removed = try profile(#"{"userId":"u1","pro":true,"proMarkStyle":"none"}"#)
        XCTAssertTrue(removed.proMarkRemoved)
        XCTAssertNil(removed.chosenProMark, "開いたときは「外す」")
        XCTAssertNil(removed.shownProMark, "名前の横に出さない")
        XCTAssertTrue(removed.isPro, "外しても Pro のまま")
        XCTAssertNil(NameSideChoice.patch(profile: removed, selected: nil, style: nil), "変えなければ送らない")
        XCTAssertEqual(NameSideChoice.patch(profile: removed, selected: nil, style: .iris)?.proMarkStyle, "iris")
    }

    /// Pro でない人は外す操作も送らない（形と同じ）
    func testNonProDoesNotSendProMarkRemoval() throws {
        let p = try profile(#"{"userId":"u1","pro":false}"#)
        XCTAssertNil(NameSideChoice.patch(profile: p, selected: nil, style: nil))
    }

    /// 公式の印を外す / 付け直す: `verifiedMarkOff` を真偽で送る。公式でない人は送らない
    func testRemovingAndRestoringVerifiedMark() throws {
        let p = try profile(#"{"userId":"u1","verified":true}"#)
        XCTAssertTrue(p.showsVerifiedMark)
        XCTAssertNil(NameSideChoice.patch(profile: p, selected: nil, style: .iris, verifiedOn: true))
        let off = try XCTUnwrap(NameSideChoice.patch(profile: p, selected: nil, style: .iris, verifiedOn: false))
        XCTAssertEqual(off.verifiedMarkOff, true)
        XCTAssertEqual(try json(off)["verifiedMarkOff"] as? Bool, true)
        XCTAssertNil(try json(off)["verified"], "資格そのものは送らない")

        let removed = try profile(#"{"userId":"u1","verified":true,"verifiedMarkOff":true}"#)
        XCTAssertTrue(removed.verifiedMarkRemoved)
        XCTAssertFalse(removed.showsVerifiedMark)
        XCTAssertNil(NameSideChoice.patch(profile: removed, selected: nil, style: .iris, verifiedOn: false))
        XCTAssertEqual(NameSideChoice.patch(profile: removed, selected: nil, style: .iris, verifiedOn: true)?.verifiedMarkOff, false)

        let plain = try profile(#"{"userId":"u2"}"#)
        XCTAssertNil(NameSideChoice.patch(profile: plain, selected: nil, style: .iris, verifiedOn: false))
    }

    /// 名前の横の並び・読み上げ・設定の行は、外した印を出さない・言わない
    @MainActor
    func testRemovedMarksAreNotShownOrSpoken() async throws {
        let p = try profile(#"{"userId":"u1","displayName":"丸田","verified":true,"verifiedMarkOff":true,"pro":true,"proMarkStyle":"none"}"#)
        let marks = NameMarks(profile: p)
        XCTAssertEqual(marks.verified, false)
        XCTAssertNil(marks.proStyle)
        XCTAssertEqual(MyPageNameLine.label(p), "丸田")

        let on = try profile(#"{"userId":"u1","displayName":"丸田","verified":true,"pro":true,"proMarkStyle":"plate"}"#)
        XCTAssertEqual(NameMarks(profile: on).verified, true)
        XCTAssertEqual(NameMarks(profile: on).proStyle, .plate)
        XCTAssertEqual(MyPageNameLine.label(on), "丸田、認証済み、Pro 会員")
    }

    /// 古いサーバー（`verifiedMarkOff` が無い・知らない値）は「付けている」
    func testOldServerMeansMarksAreOn() throws {
        let p = try profile(#"{"userId":"u1","verified":true,"verifiedMarkOff":"yes","pro":true,"proMarkStyle":"gold"}"#)
        XCTAssertTrue(p.showsVerifiedMark)
        XCTAssertEqual(p.shownProMark, .iris)
    }

    // MARK: 初期メンバーの印（2026-10-28 owner「デフォルトでは付与・外すのはユーザーの任意・
    // 条件は名前の横に公式・Pro・メダルのどれも出ていない人」）

    /// 名前の横はサーバーの答え（`earlyMark`）をそのまま出す。文字の "true"・古いサーバー（無い）は出さない
    @MainActor
    func testEarlyMarkFollowsServerAnswer() async throws {
        let on = try profile(#"{"userId":"u1","displayName":"丸田","earlyMark":true,"badges":{"earlyUser":{"tier":1,"at":"2026-10-01T00:00:00.000Z"}}}"#)
        XCTAssertTrue(on.showsEarlyMark)
        XCTAssertTrue(NameMarks(profile: on).early)
        XCTAssertEqual(MyPageNameLine.label(on), "丸田、初期からのメンバー")

        XCTAssertFalse(try profile(#"{"userId":"u1","earlyMark":"true"}"#).showsEarlyMark)
        XCTAssertFalse(try profile(#"{"userId":"u1","badges":{"earlyUser":{"tier":1,"at":"2026-10-01T00:00:00.000Z"}}}"#).showsEarlyMark,
                       "資格があっても、サーバーが出すと言わなければ出さない")
        XCTAssertFalse(NameMarks(profile: try profile(#"{"userId":"u1"}"#)).early)
    }

    /// 本人の設定（`earlyMarkOn`）: true / false / null（既定）。資格は初期ユーザーのバッジ
    func testEarlyMarkChoiceAndQualification() throws {
        let early = #""badges":{"earlyUser":{"tier":1,"at":"2026-10-01T00:00:00.000Z"}}"#
        XCTAssertNil(try profile(#"{"userId":"u1",\#(early),"earlyMarkOn":null}"#).earlyMarkChoice)
        XCTAssertEqual(try profile(#"{"userId":"u1",\#(early),"earlyMarkOn":false}"#).earlyMarkChoice, false)
        XCTAssertEqual(try profile(#"{"userId":"u1",\#(early),"earlyMarkOn":true}"#).earlyMarkChoice, true)
        XCTAssertTrue(try profile(#"{"userId":"u1",\#(early)}"#).hasEarlyMemberQualification)
        XCTAssertFalse(try profile(#"{"userId":"u1"}"#).hasEarlyMemberQualification)
    }

    /// 下見の規則はサーバーの `showsEarlyMark` と同じ（`api-user/src/__tests__/profileBadges.test.ts` と同じ場合）
    func testEarlyShownMatchesServerRule() {
        func shown(_ q: Bool = true, _ c: Bool? = nil, v: Bool = false, p: Bool = false, b: Bool = false) -> Bool {
            NameSideChoice.earlyShown(qualified: q, choice: c, verifiedShown: v, proShown: p, badgeShown: b)
        }
        XCTAssertTrue(shown(), "既定: 何も出ていなければ付く")
        XCTAssertFalse(shown(v: true))
        XCTAssertFalse(shown(p: true))
        XCTAssertFalse(shown(b: true))
        XCTAssertTrue(shown(true, true, p: true), "付けると決めていれば並べて出る")
        XCTAssertFalse(shown(true, false), "外すと決めていれば出ない")
        XCTAssertFalse(shown(false, true), "資格が無ければ出ない")
        XCTAssertTrue(NameSideChoice.earlyAutoNote(shown: true).contains("自動で付いています"))
        XCTAssertTrue(NameSideChoice.earlyAutoNote(shown: false).contains("自動で外れています"))
    }

    /// 画面の今の選び方から下見を組む（2026-10-28 iOS のレビューの指摘: 画面が渡す入力をテストが見ていなかった）
    func testEarlyShownFromCurrentChoices() throws {
        let at = "2026-10-01T00:00:00.000Z"
        let p = try profile(#"{"userId":"u1","pro":true,"verified":true,"badges":{"earlyUser":{"tier":1,"at":"\#(at)"},"first":{"tier":1,"at":"\#(at)"}}}"#)
        func shown(selected: String? = nil, style: ProMarkStyle? = nil, verifiedOn: Bool = false, earlyOn: Bool? = nil) -> Bool {
            NameSideChoice.earlyShown(profile: p, badges: p.earnedBadges, selected: selected, style: style,
                                      verifiedOn: verifiedOn, earlyOn: earlyOn)
        }
        XCTAssertTrue(shown(), "Pro マーク・公式の印を外し、バッジなしなら既定で付く")
        XCTAssertFalse(shown(style: .iris), "Pro マークを選んでいる形で見る（開いたときの値ではない）")
        XCTAssertFalse(shown(verifiedOn: true))
        XCTAssertFalse(shown(selected: "first"))
        XCTAssertTrue(shown(selected: "wish"), "持っていないバッジは出ていない")
        XCTAssertTrue(shown(style: .iris, earlyOn: true))
        XCTAssertFalse(NameSideChoice.earlyShown(profile: p, badges: BadgeSet(), selected: nil, style: nil,
                                                 verifiedOn: false, earlyOn: true), "資格は渡したバッジで見る")

        // 資格の無い印は、画面の既定値（公式の印「付ける」・Pro マークの形 iris）が入っていても出ていない
        let plain = try profile(#"{"userId":"u2","pro":false,"badges":{"earlyUser":{"tier":1,"at":"\#(at)"}}}"#)
        XCTAssertTrue(NameSideChoice.earlyShown(profile: plain, badges: plain.earnedBadges, selected: nil, style: .iris,
                                                verifiedOn: true, earlyOn: nil), "公式でも Pro でもない人は既定で付く")

        // 持っているがアプリの知らない鍵を飾っている人（選び直していない）は、バッジが出ている
        let unknown = try profile(#"{"userId":"u3","displayBadge":"futureBadge","badges":{"earlyUser":{"tier":1,"at":"\#(at)"},"futureBadge":{"tier":1,"at":"\#(at)"}}}"#)
        XCTAssertFalse(NameSideChoice.earlyShown(profile: unknown, badges: unknown.earnedBadges, selected: nil, style: nil,
                                                 verifiedOn: false, earlyOn: nil), "サーバーの判定ではバッジが出ているので付かない")
    }

    /// 設定一覧の一行: 本人が外したときだけ「外しています」と言う
    func testNameSideDetailMentionsRemovedEarlyMark() throws {
        let early = #""badges":{"earlyUser":{"tier":1,"at":"2026-10-01T00:00:00.000Z"}}"#
        XCTAssertEqual(ProStatusText.nameSideDetail(try profile(#"{"userId":"u1",\#(early),"earlyMarkOn":false}"#)),
                       "初期ユーザーの印は外しています")
        XCTAssertNil(ProStatusText.nameSideDetail(try profile(#"{"userId":"u1",\#(early)}"#)))
        XCTAssertNil(ProStatusText.nameSideDetail(try profile(#"{"userId":"u1","earlyMarkOn":false}"#)))
    }

    /// 送るのは決めた値が開いたときと違うときだけ。決めていない（nil）なら触らない
    func testEarlyMarkPatch() throws {
        let p = try profile(#"{"userId":"u1","badges":{"earlyUser":{"tier":1,"at":"2026-10-01T00:00:00.000Z"}}}"#)
        XCTAssertNil(NameSideChoice.patch(profile: p, selected: nil, style: .iris, earlyOn: nil))
        let off = try XCTUnwrap(NameSideChoice.patch(profile: p, selected: nil, style: .iris, earlyOn: false))
        XCTAssertEqual(try json(off)["earlyMarkOn"] as? Bool, false)
        XCTAssertNil(try json(off)["earlyMark"], "結果の項目は送らない")
        XCTAssertEqual(NameSideChoice.patch(profile: p, selected: nil, style: .iris, earlyOn: true)?.earlyMarkOn, true)

        let decided = try profile(#"{"userId":"u1","earlyMarkOn":false,"badges":{"earlyUser":{"tier":1,"at":"2026-10-01T00:00:00.000Z"}}}"#)
        XCTAssertNil(NameSideChoice.patch(profile: decided, selected: nil, style: .iris, earlyOn: false))
        XCTAssertNil(try json(XCTUnwrap(NameSideChoice.patch(profile: p, selected: nil, style: .iris, verifiedOn: nil, earlyOn: true)))["verifiedMarkOff"])
    }

    /// 上の説明は、持っている資格に合わせて付け外しできる印を言う
    func testIntroMentionsRemovableMarks() {
        XCTAssertTrue(NameSideChoice.intro(isPro: true, verified: true).contains("公式の印"))
        XCTAssertTrue(NameSideChoice.intro(isPro: true, verified: false).contains("外すこともできます"))
        XCTAssertFalse(NameSideChoice.intro(isPro: true, verified: false).contains("公式"))
        XCTAssertTrue(NameSideChoice.intro(isPro: false, verified: true).contains("公式の印は外すこともできます"))
        XCTAssertFalse(NameSideChoice.intro(isPro: false, verified: false).contains("外す"))
    }

    /// 持っていない鍵を指していた人は「なし」で開き、決めると古い値を消す
    func testStaleChoiceOpensAsNoneAndIsClearedOnSave() throws {
        let p = try profile(#"{"userId":"u1","badges":{"first":{"tier":1}},"displayBadge":"gone"}"#)
        XCTAssertNil(NameSideChoice.initialSelection(p))
        let patch = try XCTUnwrap(NameSideChoice.patch(profile: p, selected: nil, style: .iris))
        XCTAssertEqual(patch.displayBadge, Clearable(nil))
    }
}

// MARK: - 大きさ

final class BadgeSizeTests: XCTestCase {

    /// **円の部分を公式の封印と同じ 22pt に**（明朝 26）。絵は余白の分だけ大きく、はみ出しは負の余白で消す
    func testNameSideBadgeSizesAtName26() {
        XCTAssertEqual(BadgeFit.circle(nameSize: 26), 22, accuracy: 0.0001)
        XCTAssertEqual(BadgeFit.imageSide("prefectures", nameSize: 26), 22.4, accuracy: 0.0001)
        XCTAssertEqual(BadgeFit.overhang("prefectures", nameSize: 26), 0.2, accuracy: 0.0001)
        XCTAssertEqual(BadgeFit.imageSide("earlyUser", nameSize: 26), 30.8, accuracy: 0.0001)
        XCTAssertEqual(BadgeFit.overhang("earlyUser", nameSize: 26), 4.4, accuracy: 0.0001)
    }

    /// 名前の字に比例する（文字サイズの設定で伸ばした値を渡しても同じ割合）
    func testBadgeScalesWithName() {
        XCTAssertEqual(BadgeFit.circle(nameSize: 13), 11, accuracy: 0.0001)
        XCTAssertEqual(BadgeFit.circle(nameSize: 39), 33, accuracy: 0.0001)
        XCTAssertEqual(BadgeFit.imageSide("earlyUser", nameSize: 39) / BadgeFit.imageSide("earlyUser", nameSize: 26),
                       1.5, accuracy: 0.01)
    }

    /// Pro マーク: 明朝 26 で 21.7（公式の封印と同じ）、写真の詳細の作者 13 で 11.5（板）
    func testProMarkSizes() {
        XCTAssertEqual(ProMarkFit.side(nameSize: 26, mincho: true), 21.7, accuracy: 0.0001)
        XCTAssertEqual(ProMarkFit.side(nameSize: 13, mincho: false), 11.5, accuracy: 0.0001)
        XCTAssertFalse(ProMarkFit.isSmall(side: 21.7))
        XCTAssertTrue(ProMarkFit.isSmall(side: 11.5), "15pt を切ったら線の太い小さい版")
        // 札は横長。小さい版は「PRO」と外枠の間に余白を持たせる
        XCTAssertEqual(ProMarkFit.width(side: 21.7, style: .plate), 37.975, accuracy: 0.001)
        XCTAssertEqual(ProMarkFit.width(side: 12, style: .plate), 22, accuracy: 0.001)
        XCTAssertEqual(ProMarkFit.width(side: 11.5, style: .plate), 11.5 * 44 / 24, accuracy: 0.001)
        XCTAssertEqual(ProMarkFit.width(side: 21.7, style: .iris), 21.7, accuracy: 0.001)
    }

    /// 絞り羽根の形は素材の SVG のまま（羽根の外の端は丸の縁に乗る）
    func testIrisGeometryMatchesTheKit() {
        XCTAssertEqual(ProMarkGeometry.aperture(small: false).count, 6)
        XCTAssertEqual(ProMarkGeometry.aperture(small: true).count, 6)
        XCTAssertEqual(ProMarkGeometry.bladeEnds.count, 6)
        for end in ProMarkGeometry.bladeEnds {
            let r = hypot(Double(end.x) - 12, Double(end.y) - 12)
            XCTAssertEqual(r, ProMarkGeometry.discRadius, accuracy: 0.05)
        }
        // 小さい版は穴が大きく、線が太い
        XCTAssertLessThan(Double(ProMarkGeometry.aperture(small: true)[0].y),
                          Double(ProMarkGeometry.aperture(small: false)[0].y))
        XCTAssertGreaterThan(ProMarkGeometry.bladeWidth(small: true), ProMarkGeometry.bladeWidth(small: false))
    }
}

// MARK: - 台帳

final class BadgeCatalogTests: XCTestCase {

    private func badges(_ json: String) throws -> BadgeSet {
        try JSONDecoder.api.decode(BadgeSet.self, from: Data(json.utf8))
    }

    func testNamesTiersAndImages() {
        XCTAssertEqual(BadgeCatalog.kinds.map(\.key),
                       ["earlyUser", "first", "photos", "spots", "books", "wish", "morning", "evening", "night", "seasons", "months",
                        "place", "prefectures", "countries", "ends", "mountain", "coast", "water", "island", "castle", "shrine",
                        // Pro 限定（第2段階）。季節の章は年ごとの鍵なので台帳には並ばない（`ProChapters`）
                        "supporter", "supporterYear"])
        XCTAssertEqual(BadgeCatalog.kind("wish")?.ja, "行けた場所")
        XCTAssertEqual(BadgeCatalog.kind("first")?.maxTier, 1)
        XCTAssertEqual(BadgeCatalog.largeImage("morning", tier: 3), "medal-morning-3")
        // 台帳より上の段は、絵のある段に収める
        XCTAssertEqual(BadgeCatalog.largeImage("first", tier: 3), "medal-first-1")
        XCTAssertEqual(BadgeCatalog.largeImage("night", tier: 9), "medal-night-4")
        XCTAssertFalse(BadgeCatalog.isKnown("springChapter"))
    }

    /// 段ごとの金属（裏と縁）。初期ユーザーは真鍮
    func testMetals() {
        XCTAssertEqual(BadgeCatalog.metal("books", tier: 1), .bronze)
        XCTAssertEqual(BadgeCatalog.metal("books", tier: 2), .silver)
        XCTAssertEqual(BadgeCatalog.metal("books", tier: 3), .gold)
        XCTAssertEqual(BadgeCatalog.metal("books", tier: 4), .rainbow)
        XCTAssertEqual(BadgeCatalog.metal("supporterYear", tier: 3), .brass)
        XCTAssertEqual(BadgeCatalog.metal("earlyUser", tier: 1), .brass)
        XCTAssertEqual(BadgeCatalog.Metal.silver.reverseImage, "reverse-silver")
        XCTAssertEqual(BadgeCatalog.Metal.brass.edgeImage, "edge-brass")
    }

    /// 自分の棚: 持っているもの＋まだのもの。**後から取れない初期ユーザーは持っているときだけ。知らない鍵は出さない**
    func testOwnShelfShowsLockedButNotClosedOrUnknown() throws {
        let set = try badges(#"{"prefectures":{"tier":2},"springChapter":{"tier":1}}"#)
        let items = BadgeCatalog.shelf(badges: set, progress: [
            "prefectures": BadgeProgress(count: 30, tier: 2, next: 47),
            "night": BadgeProgress(count: 0, tier: 0, next: 5),
        ])
        XCTAssertEqual(items.map(\.key), ["first", "books", "wish", "morning", "night", "seasons", "prefectures", "countries"],
                       "12種を数えない古いサーバーで、進まないバッジを並べた")
        XCTAssertEqual(items.first { $0.key == "prefectures" }?.isEarned, true)
        XCTAssertEqual(items.first { $0.key == "prefectures" }?.tier, 2)
        XCTAssertEqual(items.first { $0.key == "night" }?.isEarned, false)
        XCTAssertEqual(items.first { $0.key == "night" }?.tier, 1, "まだのものは1段の絵を暗く")
        XCTAssertEqual(BadgeCatalog.shelfCount(items).earned, 1)
        XCTAssertEqual(BadgeCatalog.shelfCount(items).total, 8)

        let withEarly = BadgeCatalog.shelf(badges: try badges(#"{"earlyUser":{"tier":1}}"#), progress: [:])
        XCTAssertEqual(withEarly.first?.key, "earlyUser")
    }

    /// 棚は「投稿と旅」「光と季節」「行った場所」の3つ。どのバッジも1か所だけに入り、季節の章は「光と季節」
    func testShelfHasThreeSections() throws {
        let progress = Dictionary(uniqueKeysWithValues: BadgeCatalog.kinds.map { ($0.key, BadgeProgress(count: 0, tier: 0, next: 3)) })
        let set = try badges(#"{"castle":{"tier":2},"earlyUser":{"tier":1},"proAutumn2026":{"tier":1}}"#)
        let rows = BadgeCatalog.sections(BadgeCatalog.shelf(badges: set, progress: progress))
        XCTAssertEqual(rows.map(\.section.title), ["投稿と旅", "光と季節", "行った場所"])
        XCTAssertEqual(rows[0].items.map(\.key), ["first", "photos", "spots", "books", "wish", "earlyUser"])
        XCTAssertEqual(rows[1].items.map(\.key), ["morning", "evening", "night", "seasons", "months", "place", "proAutumn2026"])
        XCTAssertEqual(rows[2].items.count, 9)
        XCTAssertEqual(BadgeCatalog.shelfCount(rows[2].items).earned, 1)
        let all = BadgeCatalog.ShelfSection.allCases.flatMap(\.keys)
        XCTAssertEqual(Set(all), Set(BadgeCatalog.kinds.map(\.key)))
        XCTAssertEqual(all.count, BadgeCatalog.kinds.count)
        // 人の棚は持っているものだけ。空の分け目は出さない
        XCTAssertEqual(BadgeCatalog.sections(BadgeCatalog.shelf(badges: try badges(#"{"castle":{"tier":2}}"#), progress: nil)).map(\.section), [.places])
    }

    /// 四季の数は「そろった年の数」から「季節の数」に変わった。古いサーバーの答えを季節の数と読まない
    func testOldServerSeasonsAreNotReadAsSeasonCounts() throws {
        func read(_ extra: String) throws -> BadgeStatus {
            try JSONDecoder.api.decode(BadgeStatus.self, from: Data(#"{"badges":{},"progress":{"seasons":{"count":1,"tier":1,"next":3}\#(extra)}}"#.utf8))
        }
        XCTAssertNil(try read("").progress["seasons"])
        XCTAssertEqual(try read(#","photos":{"count":4,"tier":0,"next":10}"#).progress["seasons"]?.count, 1)
    }

    /// 人の棚: **持っているものだけ**・進み具合なし
    func testOtherShelfShowsOnlyEarned() throws {
        let set = try badges(#"{"night":{"tier":1},"earlyUser":{"tier":1}}"#)
        let items = BadgeCatalog.shelf(badges: set, progress: nil)
        XCTAssertEqual(items.map(\.key), ["earlyUser", "night"])
        XCTAssertTrue(items.allSatisfy { $0.progress == nil })
    }

    /// 札 #572: 進み具合の行は読めるまでも高さを取る（読めたあとに棚が飛ばない）。戻すと落ちる
    func testProgressLineReservesItsHeight() {
        XCTAssertFalse(BadgeShelfRules.progressPlaceholder.isEmpty)
        XCTAssertTrue(BadgeShelfRules.reservesProgress(mode: .mine))
        XCTAssertFalse(BadgeShelfRules.reservesProgress(mode: .other(userId: "u1")))
        // 実際の文は、空けた高さ（1行）に収まる
        let text = BadgeCatalog.progressText("prefectures", progress: BadgeProgress(count: 13, tier: 1, next: 30), earned: true)
        XCTAssertEqual(text?.components(separatedBy: "\n").count, 1)
    }

    /// 「あと17か所で虹」「達成」「あと5枚」（板 Bg1New・Web の `progressText` と同じ）
    func testProgressTexts() {
        XCTAssertEqual(BadgeCatalog.progressText("prefectures", progress: BadgeProgress(count: 36, tier: 3, next: 47), earned: true),
                       L("あと11か所で虹", "11 more prefectures for Rainbow"))
        XCTAssertEqual(BadgeCatalog.progressText("prefectures", progress: BadgeProgress(count: 13, tier: 1, next: 30), earned: true),
                       L("あと17か所で銀", "17 more prefectures for Silver"))
        XCTAssertEqual(BadgeCatalog.progressText("prefectures", progress: BadgeProgress(count: 3, tier: 0, next: 10), earned: false),
                       L("あと7か所", "7 more prefectures to earn"))
        XCTAssertNil(BadgeCatalog.progressText("prefectures", progress: nil, earned: true), "読めなかったとき 0 を出さない")
        XCTAssertEqual(BadgeCatalog.progressText("morning", progress: BadgeProgress(count: 25, tier: 1, next: 50), earned: true),
                       L("あと25枚で銀", "25 more photos for Silver"))
        XCTAssertEqual(BadgeCatalog.progressText("books", progress: BadgeProgress(count: 7, tier: 1, next: 10), earned: true),
                       L("あと3冊で銀", "3 more books for Silver"))
        XCTAssertEqual(BadgeCatalog.progressText("night", progress: BadgeProgress(count: 0, tier: 0, next: 5), earned: false),
                       L("あと5枚", "5 more photos to earn"))
        XCTAssertEqual(BadgeCatalog.progressText("first", progress: BadgeProgress(count: 1, tier: 1, next: nil), earned: true),
                       L("達成", "Complete"))
        XCTAssertEqual(BadgeCatalog.progressText("wish", progress: BadgeProgress(count: 40, tier: 4, next: nil), earned: true),
                       L("達成", "Complete"))
        XCTAssertEqual(BadgeCatalog.progressText("photos", progress: BadgeProgress(count: 228, tier: 3, next: 500), earned: true),
                       L("あと272枚で虹", "272 more photos for Rainbow"))
        XCTAssertEqual(BadgeCatalog.progressText("seasons", progress: BadgeProgress(count: 2, tier: 1, next: 3), earned: true),
                       L("あと1つの季節で銀", "1 more season for Silver"))
        // 数え直しの前後で線に届いている
        XCTAssertEqual(BadgeCatalog.progressText("photos", progress: BadgeProgress(count: 31, tier: 1, next: 30), earned: true),
                       L("まもなく次の段", "Next tier soon"))
        // 古いサーバーの3段の一番上（次が無い）も達成
        XCTAssertEqual(BadgeCatalog.progressText("wish", progress: BadgeProgress(count: 40, tier: 3, next: nil), earned: true), L("達成", "Complete"))
        // 続けた年の数は月数。単位なしの「あと7で次」は何の数か読めない（Web と同じく「か月」・2026-10-11）
        XCTAssertEqual(BadgeCatalog.progressText("supporterYear", progress: BadgeProgress(count: 17, tier: 1, next: 24), earned: true),
                       L("あと7か月で次", "7 more months to next"))
        XCTAssertEqual(BadgeCatalog.progressText("supporterYear", progress: BadgeProgress(count: 23, tier: 1, next: 24), earned: true),
                       L("あと1か月で次", "1 more month to next"))
        XCTAssertEqual(BadgeCatalog.kind("supporterYear")?.unitJa, "か月")
        XCTAssertEqual(BadgeCatalog.kind("supporterYear")?.unitEn, "month")
        // 進み具合の無い古いサーバー: 段のあるものは何も言わない・段の無いものは達成
        XCTAssertNil(BadgeCatalog.progressText("wish", progress: nil, earned: true))
        XCTAssertEqual(BadgeCatalog.progressText("first", progress: nil, earned: true), L("達成", "Complete"))
        XCTAssertNil(BadgeCatalog.progressText("night", progress: nil, earned: false))
        XCTAssertNil(BadgeCatalog.progressText("unknown", progress: BadgeProgress(count: 1, tier: 0, next: 2), earned: false))
    }

    func testFullNamesAndOwnedOrder() throws {
        XCTAssertEqual(BadgeCatalog.fullName("countries", tier: 3), L("国と地域\u{2002}金", "Countries Gold"))
        XCTAssertEqual(BadgeCatalog.fullName("countries", tier: 4), L("国と地域\u{2002}虹", "Countries Rainbow"))
        XCTAssertEqual(BadgeCatalog.fullName("earlyUser", tier: 1), L("初期ユーザー", "Early member"))
        let owned = BadgeCatalog.owned(try badges(#"{"wish":{"tier":1},"zzz":{"tier":1},"first":{"tier":1}}"#))
        XCTAssertEqual(owned.map(\.key), ["first", "wish"])
    }

    /// 裏に刻む日付（「2026.10.09」）。端末の時刻帯で日を決める
    func testAwardDate() throws {
        let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        XCTAssertEqual(BadgeCatalog.awardDate("2026-10-08T20:00:00Z", timeZone: tokyo), "2026.10.09")
        XCTAssertEqual(BadgeCatalog.awardDate("2026-10-08T20:00:00.123Z", timeZone: utc), "2026.10.08")
        XCTAssertEqual(BadgeCatalog.awardDate("2026-10-09", timeZone: utc), "2026.10.09")
        XCTAssertNil(BadgeCatalog.awardDate("きのう"))
        XCTAssertNil(BadgeCatalog.awardDate(nil))
    }

    /// 棚の読み上げ
    func testShelfLabels() {
        let earned = BadgeCatalog.ShelfItem(key: "prefectures", tier: 2,
                                            earned: EarnedBadge(key: "prefectures", tier: 2, at: nil),
                                            progress: L("あと17で次", "17 more to next"))
        XCTAssertEqual(BadgeShelfRules.label(earned),
                       L("都道府県\u{2002}銀、あと17で次", "Prefectures · Silver, 17 more to next"))
        let locked = BadgeCatalog.ShelfItem(key: "night", tier: 1, earned: nil, progress: nil)
        XCTAssertEqual(BadgeShelfRules.label(locked), L("夜の光、まだ持っていません", "Night light, not earned yet"))
    }
}

// MARK: - 手に取って回す画面の貼り絵

final class MedalTextureLayoutTests: XCTestCase {

    /// **絵の円が貼り絵いっぱいに**なるよう拡大する（余白・後光は外へ落ちる）
    func testFillRectMakesTheDiscFillTheTexture() {
        let side = MedalTextureLayout.textureSide
        let free = MedalTextureLayout.fillRect(discRatio: BadgeCatalog.discRatio("night"))
        XCTAssertEqual(Double(free.width) * 0.984, side, accuracy: 0.01)
        XCTAssertEqual(Double(free.midX), side / 2, accuracy: 0.01)
        let early = MedalTextureLayout.fillRect(discRatio: BadgeCatalog.discRatio("earlyUser"))
        XCTAssertEqual(Double(early.width) * 0.715, side, accuracy: 0.01)
        XCTAssertLessThan(Double(early.minX), Double(free.minX), "後光の分だけ大きく描く")
    }

    /// 裏の名前と日付は板の位置（300pt の面で中心から、真鍮は +86 / +102、銅・銀・金・虹は真ん中の六角の中）
    func testBackTextPositions() {
        let side = 295.2  // 半径 147.6 の面と同じ大きさ（板の pt のまま比べる）
        XCTAssertEqual(MedalTextureLayout.nameCenterY(.brass, side: side), 147.6 + 86, accuracy: 0.001)
        XCTAssertEqual(MedalTextureLayout.dateCenterY(.brass, side: side), 147.6 + 102, accuracy: 0.001)
        for metal in BadgeCatalog.Metal.allCases {
            let text = MedalTextureLayout.backText(metal)
            XCTAssertEqual(text == .brass, metal == .brass)
            XCTAssertLessThan(MedalTextureLayout.nameCenterY(text), MedalTextureLayout.dateCenterY(text))
        }
        XCTAssertEqual(MedalTextureLayout.edgeTurns(.rainbow), 1, "虹の縁の色が途中で途切れる")
        XCTAssertEqual(MedalTextureLayout.boardToTexture(16, side: side), 16, accuracy: 0.001)
    }

    /// 長い名前は縮める（板の 7 割まで）。短い名前はそのまま
    func testLongNamesShrink() {
        let side = MedalTextureLayout.textureSide
        let base = MedalTextureLayout.boardToTexture(MedalTextureLayout.BackText.brass.nameFont)
        XCTAssertEqual(MedalTextureLayout.nameFontSize(.brass, textWidthAtBase: 100), base, accuracy: 0.001)
        let limit = side * MedalTextureLayout.BackText.brass.nameMaxWidth
        XCTAssertEqual(MedalTextureLayout.nameFontSize(.brass, textWidthAtBase: limit * 1.25), base / 1.25, accuracy: 0.001)
        XCTAssertEqual(MedalTextureLayout.nameFontSize(.brass, textWidthAtBase: limit * 5), base * 0.7, accuracy: 0.001)
    }

    /// 縁の帯は円周に合わせて繰り返す（858pt の帯・半径 147.6 で約 1.08 回）。厚みは板の 18pt
    func testEdgeRepeatAndThickness() {
        XCTAssertEqual(MedalTextureLayout.edgeRepeat(), 2 * Double.pi * 147.6 / 858, accuracy: 0.0001)
        XCTAssertEqual(MedalTextureLayout.edgeRepeat(discRadius: 136.5), 1, accuracy: 0.001)
        XCTAssertEqual(MedalTextureLayout.thicknessPerRadius, 18 / 147.6, accuracy: 0.0001)
    }

    func testCoinSideFitsTheScreen() {
        XCTAssertEqual(MedalTextureLayout.coinSide(screenWidth: 390), 350)
        XCTAssertEqual(MedalTextureLayout.coinSide(screenWidth: 440), 360)
        XCTAssertEqual(MedalTextureLayout.coinSide(screenWidth: 100), 160)
    }
}

// MARK: - お知らせ

final class BadgeNotificationTests: XCTestCase {

    private func notification(_ json: String) throws -> AppNotification {
        try JSONDecoder.api.decode(AppNotification.self, from: Data(json.utf8))
    }

    func testDecodesBadgeNotification() throws {
        let n = try notification(#"{"type":"badge","key":"morning","tier":1,"t":"2026-10-09T08:00:00Z"}"#)
        XCTAssertEqual(n.kind, .badge)
        XCTAssertEqual(n.key, "morning")
        XCTAssertEqual(n.tier, 1)
        // 同じ時刻の2つのメダルを別の行にする
        let other = try notification(#"{"type":"badge","key":"night","tier":1,"t":"2026-10-09T08:00:00Z"}"#)
        XCTAssertNotEqual(n.id, other.id)
    }

    /// 板 15: 「**朝の光**のメダルを手に入れました · 銅」
    func testBadgeLine() throws {
        let n = try notification(#"{"type":"badge","key":"morning","tier":1}"#)
        let line = try XCTUnwrap(NotificationText.line(for: NotificationText.Entry(lead: n, others: 0, unread: false)))
        XCTAssertEqual(line.who, L("朝の光", "Morning light"))
        XCTAssertEqual(line.plain, L("朝の光のメダルを手に入れました\u{2002}銅", "Morning light medal earned · Bronze"))
        let early = try notification(#"{"type":"badge","key":"earlyUser","tier":1}"#)
        XCTAssertEqual(NotificationText.badgeLine(early)?.plain,
                       L("初期ユーザーのメダルを手に入れました", "Early user medal earned"))
        XCTAssertNil(NotificationText.thumbnailURL(n))
    }

    /// 季節のメダルのお知らせの行（実際に一覧に出る形）。名前に「メダル」が入らないので二重にならない（2026-12-21）
    func testSeasonBadgeLineIsNotDoubled() throws {
        let n = try notification(#"{"type":"badge","key":"proAutumn2026","tier":1}"#)
        let line = try XCTUnwrap(NotificationText.badgeLine(n))
        XCTAssertEqual(line.plain, L("秋 2026のメダルを手に入れました", "Autumn 2026 medal earned"))
    }

    /// 知らない鍵・鍵の無いメダルは**出さない**（既定の文言で嘘を出さない）
    func testUnknownBadgeIsNotShown() throws {
        let unknown = try notification(#"{"type":"badge","key":"springChapter","tier":1}"#)
        XCTAssertNil(NotificationText.line(for: NotificationText.Entry(lead: unknown, others: 0, unread: false)))
        let keyless = try notification(#"{"type":"badge"}"#)
        XCTAssertNil(NotificationText.badgeLine(keyless))
    }

    /// メダルは「すべて」にだけ出す
    func testBadgeAppearsOnlyUnderAll() {
        XCTAssertTrue(NotificationFilter.all.matches(.badge))
        XCTAssertFalse(NotificationFilter.like.matches(.badge))
        XCTAssertFalse(NotificationFilter.comment.matches(.badge))
        XCTAssertFalse(NotificationFilter.follow.matches(.badge))
    }

    /// プッシュの中身: 段は数で届いても読む
    func testFromPushReadsKeyAndNumericTier() {
        let n = AppNotification.fromPush(["type": "badge", "key": "books", "tier": 2, "aps": ["alert": "x"]])
        XCTAssertEqual(n?.kind, .badge)
        XCTAssertEqual(n?.key, "books")
        XCTAssertEqual(n?.tier, 2)
        let s = AppNotification.fromPush(["type": "badge", "key": "books", "tier": "3"])
        XCTAssertEqual(s?.tier, 3)
    }
}

@MainActor
final class BadgeNotificationDestinationTests: XCTestCase {

    private func notification(_ json: String) throws -> AppNotification {
        try JSONDecoder.api.decode(AppNotification.self, from: Data(json.utf8))
    }

    /// 新しいメダルを押すと自分のバッジの棚
    func testBadgeOpensTheShelf() async throws {
        let model = NotificationsViewModel()
        let n = try notification(#"{"type":"badge","key":"night","tier":2}"#)
        XCTAssertEqual(model.route(for: n), .shelf)
        let unknown = try notification(#"{"type":"badge","key":"springChapter","tier":1}"#)
        XCTAssertNil(model.route(for: unknown))
    }
}

// MARK: - 読み込み（通信を差し替えて走らせる）

final class BadgeServiceTests: XCTestCase {

    private var session: URLSession!

    override func setUp() {
        super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        StubProtocol.reset()
    }

    override func tearDown() {
        StubProtocol.reset()
        super.tearDown()
    }

    private func service() -> ProfileService {
        ProfileService(api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                      tokenProvider: StubTokenProvider(token: "ID-TOKEN"),
                                      session: session))
    }

    /// `GET /user/badges` を鍵つきで叩く
    func testMyBadgesHitsTheAuthorizedEndpoint() async throws {
        StubProtocol.respond(status: 200, body: #"{"badges":{"first":{"tier":1,"at":"2026-10-01T00:00:00Z"}},"progress":{"first":{"count":1,"tier":1,"next":null}}}"#)
        let status = try await service().myBadges()
        XCTAssertEqual(StubProtocol.lastRequest?.httpMethod, "GET")
        XCTAssertEqual(StubProtocol.lastRequest?.url?.path, "/user/badges")
        XCTAssertEqual(StubProtocol.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer ID-TOKEN")
        XCTAssertEqual(status.badges["first"]?.tier, 1)
    }

    /// 名前の横の保存は今のプロフィールの更新の口（PUT /user/profile）に、外すなら null で載る
    func testSavingTheChoiceSendsNullThroughProfileUpdate() async throws {
        StubProtocol.respond(status: 200, body: #"{"ok":true}"#)
        var patch = ProfilePatch()
        patch.displayBadge = Clearable(nil)
        try await service().update(patch)
        XCTAssertEqual(StubProtocol.lastRequest?.httpMethod, "PUT")
        XCTAssertEqual(StubProtocol.lastRequest?.url?.path, "/user/profile")
        let body = try XCTUnwrap(StubProtocol.lastBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertTrue(json["displayBadge"] is NSNull)
    }
}

/// Pro の印は公式の封印の**見た目の中央**にそろえる（2026-10-14 owner「中心ズレてる？」・実機の絵で約 0.66pt 上）
final class ProMarkCenterTests: XCTestCase {
    func testProMarkIsNudgedToTheSealCenter() throws {
        XCTAssertEqual(ProMarkFit.sealCenterNudge, 0.03, accuracy: 1e-9)
        let text = try AppSources.text("Sources/JourneyPhoto/Features/Common/NameMarks.swift")
        XCTAssertTrue(text.contains("fit.nudge + ProMarkFit.sealCenterNudge"), "Pro の印が封印の中央へ下がっていない")
    }
}
