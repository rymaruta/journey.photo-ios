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

    // MARK: - 公開範囲の行（投稿と写真の編集で同じ・`PostVisibilityRow`）

    /// 選べることを減らさない: 全体、フォロワー、親しい友達、非公開。知らない公開範囲の写真では、範囲を広げさせない
    func testVisibilityChoices() async {
        let known = PostVisibilityChoice.all(audienceKnown: true)
        XCTAssertEqual(known.map(\.audience), [.everyone, .followers, .closeFriends, nil])
        XCTAssertEqual(known.map(\.published), [true, true, true, false])
        let unknown = PostVisibilityChoice.all(audienceKnown: false)
        XCTAssertEqual(unknown.map(\.published), [true, false])
        XCTAssertEqual(unknown.map(\.audience), [nil, nil], "知らない公開範囲を上書きさせている")
        for list in [known, unknown] {
            XCTAssertEqual(Set(list.map(\.id)).count, list.count)
            XCTAssertEqual(Set(list.map(\.label)).count, list.count)
        }
        // いま選んでいるものは、必ず並びの中にある（印が付く）
        for audienceKnown in [true, false] {
            for published in [true, false] {
                for audience in Audience.allCases {
                    let current = PostVisibilityChoice.current(published: published, audience: audience, audienceKnown: audienceKnown)
                    XCTAssertTrue(PostVisibilityChoice.all(audienceKnown: audienceKnown).contains(current))
                    XCTAssertEqual(current.published, published)
                }
            }
        }
    }

    /// 行の下の一言: 出していた写真を非公開にする回だけ、サイトから消えることと時間を言う
    func testVisibilityNote() async {
        XCTAssertEqual(EditPhotoChanges.visibilityNote(openedPublished: true, published: true, audience: .followers),
                       Audience.followers.photoNote)
        XCTAssertNil(EditPhotoChanges.visibilityNote(openedPublished: true, published: true, audience: nil))
        let removing = EditPhotoChanges.visibilityNote(openedPublished: true, published: false, audience: .everyone)
        XCTAssertEqual(removing?.contains(L("消えます", "removes")), true)
        XCTAssertEqual(EditPhotoChanges.visibilityNote(openedPublished: false, published: false, audience: .everyone),
                       Audience.privatePhotoNote)
    }
}
