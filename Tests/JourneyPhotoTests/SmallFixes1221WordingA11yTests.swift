import XCTest
@testable import JourneyPhoto

/// 細かい直し（2026-12-21）: 呼び名をそろえる、中の言葉を見せない、読み上げの抜けを埋める。
/// どれも値で確かめる（ソースの文字は照らさない）
@MainActor
final class SmallFixes1221WordingA11yTests: XCTestCase {

    // MARK: - 18a. ストーリーに載せる動きの名前

    /// 入口は「ストーリーに載せる」、作る画面の主ボタンは「載せる」
    func testStoryEntryNamesMatch() {
        XCTAssertEqual(SendSheetLayout.storyLabel, L("ストーリーに載せる", "Add to story"))
        XCTAssertEqual(StoryComposerView.postLabel, L("載せる", "Share"))
    }

    // MARK: - 18b. 共有のカードの呼び名

    /// 入口と題は「SNS に載せる」、ボタンは「カードを共有」。投稿の完了の知らせも同じ入口の名前
    func testShareCardWording() {
        XCTAssertEqual(ShareCardWording.title, L("SNS に載せる", "Share to social apps"))
        XCTAssertEqual(ShareCardWording.share, L("カードを共有", "Share card"))
        XCTAssertEqual(ShareCardWording.preparing, L("カードを作っています…", "Making your card…"))
        XCTAssertEqual(ShareCardWording.preview, L("カードの見本", "Card preview"))
        XCTAssertEqual(PostedCardHabit.quietAction, ShareCardWording.title)
        XCTAssertEqual(PostedSummaryText.shareCard, ShareCardWording.share)
        for text in [ShareCardWording.title, ShareCardWording.share, ShareCardWording.preparing, ShareCardWording.failed,
                     ShareCardWording.preview, ShareCardWording.style, ShareCardWording.ratio, PostedShareCardText.title] {
            XCTAssertFalse(text.contains("共有画像"), text)
            XCTAssertFalse(text.contains("この画像"), text)
        }
    }

    // MARK: - 19a. 数の札の読み上げ

    func testStatSpokenSaysTheState() {
        let person = ProfileLine.personUnit
        XCTAssertEqual(ProfileLine.statSpoken(value: nil, label: "フォロワー", unit: person),
                       L("フォロワー、読み込み中", "フォロワー, loading"))
        XCTAssertEqual(ProfileLine.statSpoken(value: ProfileLine.statValue(.failed), label: "フォロワー", unit: person),
                       L("フォロワー、読み込めませんでした", "フォロワー, couldn\u{2019}t load"))
        XCTAssertEqual(ProfileLine.statSpoken(value: ProfileLine.statValue(.loaded(12)), label: "フォロワー", unit: person),
                       L("フォロワー 12人", "12 フォロワー"))
        XCTAssertEqual(ProfileLine.statSpoken(value: ProfileLine.statValue(.loaded(3)), label: "投稿",
                                              unit: ProfileLine.postUnit),
                       L("投稿 3件", "3 投稿"))
        // 「—」をそのまま読ませない
        XCTAssertFalse(ProfileLine.statSpoken(value: ProfileLine.failedMark, label: "投稿", unit: "").contains("—"))
    }

    // MARK: - 19b. グループの「外す」

    /// 外せるのは作った人だけで、自分は外せない（払う「外す」と読み上げの「外す」で同じ決まり）
    func testOnlyTheCreatorCanRemoveOthers() {
        let me = GroupMember(id: "me", name: "自分")
        let other = GroupMember(id: "u2", name: "ほかの人")
        XCTAssertTrue(GroupDetailView.canRemove(other, isOwner: true, me: "me"))
        XCTAssertFalse(GroupDetailView.canRemove(me, isOwner: true, me: "me"), "作った人が自分を外せる")
        XCTAssertFalse(GroupDetailView.canRemove(other, isOwner: false, me: "me"), "作った人でないのに外せる")
    }

    // MARK: - 21. 一時停止の札

    func testPausedNotesUseFullStops() {
        XCTAssertEqual(StoryPlayback.pausedNote(.release), L("一時停止中。指を離すと続きから", "Paused. Release to continue"))
        XCTAssertEqual(StoryPlayback.pausedNote(.tap), L("一時停止中。押すと続きから", "Paused. Tap to continue"))
        for note in [StoryPlayback.PauseNote.release, .tap, .draft] {
            XCTAssertFalse(StoryPlayback.pausedNote(note).contains("—"), StoryPlayback.pausedNote(note))
        }
    }

    // MARK: - 24. 中の言葉「札」

    func testSongStickerNamesHaveNoInternalWord() {
        for style in SongStickerStyle.allCases {
            XCTAssertFalse(style.label.contains("札"), style.label)
        }
        XCTAssertEqual(SongStickerStyle.glass.label, L("ガラス", "Glass"))
        XCTAssertEqual(SongStickerStyle.white.label, L("白", "White"))
    }

    // MARK: - 26a. 書体のチップの字

    /// 選んでも字の大きさは同じ（太さだけ替える）
    func testOverlayChipKeepsOneTextSize() {
        XCTAssertEqual(OverlayChip.textSize, 12)
    }

    // MARK: - 26b. ホームが0枚

    func testHomeEmptyIsNotAFilterMessage() {
        XCTAssertEqual(Labels.Gallery.homeEmpty, L("まだ写真がありません", "No photos yet"))
        XCTAssertNotEqual(Labels.Gallery.homeEmpty, Labels.Gallery.empty)
    }

    // MARK: - 26d. 人のメダルの棚の眉

    func testMedalShelfTitle() {
        XCTAssertEqual(BadgeShelfRules.title(isMine: true, name: "ゆき"), L("獲得したメダル", "Medals"))
        XCTAssertEqual(BadgeShelfRules.title(isMine: false, name: "ゆき"), L("ゆきのメダル", "ゆき's medals"))
        XCTAssertEqual(BadgeShelfRules.title(isMine: false, name: ""), L("メダル", "Medals"), "名前が空で「 のメダル」になる")
        XCTAssertEqual(BadgeShelfRules.title(isMine: false, name: "  "), L("メダル", "Medals"))
        XCTAssertEqual(BadgeShelfRules.title(isMine: false, name: nil), L("メダル", "Medals"))
    }

    // MARK: - 26e. 細かい言葉

    /// 写真とストーリーを消す確かめのボタンは、題と同じ「削除」
    func testDeleteChoicesSayDelete() {
        XCTAssertEqual(StoryPhotoLink.deleteWithStory, L("ストーリーも一緒に削除", "Delete with the story"))
        XCTAssertEqual(StoryPhotoLink.deletePhotoOnly, L("写真だけ削除", "Delete photo only"))
        for text in [StoryPhotoLink.deleteWithStory, StoryPhotoLink.deletePhotoOnly,
                     StoryPhotoLink.deleteWithPhoto, StoryPhotoLink.deleteStoryOnly] {
            XCTAssertTrue(text.contains(L("削除", "Delete")), text)
            XCTAssertFalse(text.contains("消す"), text)
        }
    }

    /// 今日の一問: 通信が届かなかった回だけ「通信が途切れた」と言う
    func testDailyQuizFailureMessage() {
        XCTAssertTrue(DailyQuizView.isOffline(APIError.unreachable))
        XCTAssertFalse(DailyQuizView.isOffline(APIError.server(status: 500, message: "")))
        XCTAssertFalse(DailyQuizView.isOffline(APIError.decoding("HTML")))
        XCTAssertTrue(DailyQuizView.failureMessage(offline: true).contains(L("通信が途切れた", "connection dropped")))
        XCTAssertFalse(DailyQuizView.failureMessage(offline: false).contains(L("通信", "connection")))
    }

    /// おすすめの人: 理由の分からない失敗は、押した操作で言う
    func testSuggestedFollowFailure() {
        XCTAssertEqual(HomeSuggestedPeopleView.followFailed(wanted: true), L("フォローできませんでした", "Couldn't follow"))
        XCTAssertEqual(HomeSuggestedPeopleView.followFailed(wanted: false), L("フォローを外せませんでした", "Couldn't unfollow"))
    }

    /// 下書きの説明は「この端末」
    func testDraftFactsSayDevice() {
        let first = DraftsText.facts(count: 1, megabytes: 1).first?.text ?? ""
        XCTAssertTrue(first.contains(L("この端末にだけ", "this device only")), first)
        XCTAssertFalse(first.contains("iPhone"), first)
    }
}
