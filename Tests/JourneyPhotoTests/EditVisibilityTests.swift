import XCTest
@testable import JourneyPhoto

/// 写真の編集で、公開と公開範囲を送るか（`EditVisibilityRules`・バグ探し 2026-09-27）
final class EditVisibilityTests: XCTestCase {

    /// 🔴 **触っていなければ送らない。** 古い写し（全体公開・公開）から開いて題だけ
    /// 直すと、別の画面で絞った範囲・非公開が全体公開に戻っていた
    func testUntouchedVisibilityIsNotSent() {
        let p = EditVisibilityRules.patch(openedPublished: true, openedAudience: .everyone,
                                          published: true, audience: .everyone)
        XCTAssertNil(p.published, "触っていない公開を送っている")
        XCTAssertNil(p.audience, "触っていない範囲を送っている")
    }

    /// 🔴 **非公開にするときは範囲を送らない**（範囲が消え、公開に戻すと全体に出た）
    func testUnpublishingKeepsTheAudience() {
        let p = EditVisibilityRules.patch(openedPublished: true, openedAudience: .followers,
                                          published: false, audience: .followers)
        XCTAssertEqual(p.published, false)
        XCTAssertNil(p.audience, "非公開にするとき範囲を消している")
    }

    func testChangingTheAudienceIsSent() {
        let p = EditVisibilityRules.patch(openedPublished: true, openedAudience: .everyone,
                                          published: true, audience: .followers)
        XCTAssertNil(p.published)
        XCTAssertEqual(p.audience, Audience.followers.patchValue)
        // 知らない値の写真は範囲を送らない
        let unknown = EditVisibilityRules.patch(openedPublished: true, openedAudience: nil,
                                                published: true, audience: .everyone)
        XCTAssertNil(unknown.audience)
    }

    /// 広げ直し・公開し直しの経路（範囲を戻す唯一の道・同じ範囲のまま公開し直す）
    func testWideningAndRepublishing() {
        let widen = EditVisibilityRules.patch(openedPublished: true, openedAudience: .followers,
                                              published: true, audience: .everyone)
        XCTAssertEqual(widen.audience, "", "全体に戻すのに範囲を送っていない")
        let republish = EditVisibilityRules.patch(openedPublished: false, openedAudience: .followers,
                                                  published: true, audience: .followers)
        XCTAssertEqual(republish.published, true)
        XCTAssertNil(republish.audience, "範囲は残っているので送らない")
        let both = EditVisibilityRules.patch(openedPublished: false, openedAudience: .everyone,
                                             published: true, audience: .followers)
        XCTAssertEqual(both.published, true)
        XCTAssertEqual(both.audience, Audience.followers.patchValue)
    }

    /// 🔴 公開範囲だけを変えるときは、いま公開中の写真なら公開も一緒に送る（サーバーは公開が来たときだけ一覧の索引を
    /// 書き直す・2026-12-25）。いま非公開の写真を公開にしない・本人が切り替えた公開は変えない
    func testAudienceChangeCarriesTheCurrentPublishedState() {
        var widen = PhotoPatch()
        widen.audience = ""
        XCTAssertTrue(EditVisibilityRules.needsCurrentVisibility(widen))
        let sent = EditVisibilityRules.patchToSend(widen, isPublicNow: true)
        XCTAssertEqual(sent.published, true, "公開範囲だけを送ると、写真が一覧に出なくなる")
        XCTAssertEqual(sent.audience, "")
        XCTAssertNil(EditVisibilityRules.patchToSend(widen, isPublicNow: false).published, "いま非公開の写真を公開にした")

        var unpublish = PhotoPatch()
        unpublish.published = false
        XCTAssertFalse(EditVisibilityRules.needsCurrentVisibility(unpublish))
        XCTAssertEqual(EditVisibilityRules.patchToSend(unpublish, isPublicNow: true).published, false)
        var title = PhotoPatch()
        title.location = "高松市"
        XCTAssertNil(EditVisibilityRules.patchToSend(title, isPublicNow: true).published, "範囲を触っていないのに公開を送った")
    }

    /// いま公開中の写真は、サーバーの自分の一覧から決める（公開の印が無い古い写真は公開）
    func testPublicIdsComeFromTheCurrentList() throws {
        let json = #"[{"id":"a","src":"https://x/a.jpg","published":true},{"id":"b","src":"https://x/b.jpg","published":false},{"id":"c","src":"https://x/c.jpg"}]"#
        let mine = try JSONDecoder.api.decode([Photo].self, from: Data(json.utf8))
        XCTAssertEqual(EditVisibilityRules.publicIds(mine), ["a", "c"])
    }

    /// 触っていない本文は空（空は送らない——サーバーが 400 で断る）
    func testUntouchedPatchIsEmpty() {
        var patch = PhotoPatch()
        let v = EditVisibilityRules.patch(openedPublished: true, openedAudience: .everyone,
                                          published: true, audience: .everyone)
        patch.published = v.published
        patch.audience = v.audience
        XCTAssertTrue(patch.isEmpty)
    }
}
