import XCTest
#if os(iOS)
import UIKit
#endif
@testable import JourneyPhoto

/// ストーリーを作る画面の右の丸3つ（案6・2026-12-21）の出し分け（`StoryComposeRail`）。
/// 前は写真の下の名前つきの札4つと右上の「フィルター」「描く」「…」に散っていた中身が、漏れずに移ったかを見る
final class StoryComposeRailTests: XCTestCase {

    // MARK: 丸3つ

    func testRailIsThreeCirclesInOrder() {
        XCTAssertEqual(StoryComposeRail.Item.allCases, [.text, .add, .adjust])
        XCTAssertEqual(StoryComposeRail.Item.allCases.map(\.accessibilityLabel),
                       [L("文字", "Text"), L("追加", "Add"), L("編集", "Edit")])
        // 絵だけの丸なので、名前と UI テストの名前は1つずつ違う
        XCTAssertEqual(Set(StoryComposeRail.Item.allCases.map(\.identifier)).count, 3)
        XCTAssertEqual(StoryComposeRail.circle, 40)
        XCTAssertEqual(StoryComposeRail.spacing, 8)
    }

    /// 丸は押せる所（44）の真ん中に描くので、並べる間は余りを引いて、見た目の間を板の 8 にする
    func testVisibleGapIsEight() {
        let tap: CGFloat = 44
        let gap = StoryComposeRail.stackSpacing(tapTarget: tap)
        XCTAssertEqual(gap + (tap - StoryComposeRail.circle), StoryComposeRail.spacing, "見た目の間が 8 でない")
        XCTAssertEqual(StoryComposeRail.stackSpacing(tapTarget: 40), 8)
    }

    /// 選択肢が閉じ切ってから開く（閉じる動きの最中に打つ画面を開くとキーボードが出ないことがある）
    func testTextChoicesOpenAfterTheDialogCloses() {
        for choice in StoryComposeRail.TextChoice.allCases {
            XCTAssertEqual(StoryComposeRail.openDelay(after: choice), .milliseconds(350), "\(choice) が閉じ切る前に開く")
        }
    }

    /// 待ち明けに開くのは、打ち始めていない・押したときと同じ1枚のときだけ
    func testOpensAfterWaitOnlyOnTheSamePhoto() {
        let a = UUID(), b = UUID()
        XCTAssertTrue(StoryComposeRail.opensAfterWait(typing: false, pressedShot: a, currentShot: a))
        XCTAssertFalse(StoryComposeRail.opensAfterWait(typing: false, pressedShot: a, currentShot: b), "別の写真に文字を足す")
        XCTAssertFalse(StoryComposeRail.opensAfterWait(typing: true, pressedShot: a, currentShot: a), "打っている間に重ねて開く")
        XCTAssertFalse(StoryComposeRail.opensAfterWait(typing: false, pressedShot: nil, currentShot: nil))
    }

    // MARK: 上の段の「下書きに保存」

    private func saveState(photo: Bool = true, video: Bool = false, keeps: Bool = false,
                           loading: Bool = false) -> StoryComposeRail.SaveDraftState {
        StoryComposeRail.saveDraftState(hasPhoto: photo, hasVideo: video, keepsOtherDraft: keeps, loading: loading)
    }

    func testSaveDraftState() {
        XCTAssertEqual(saveState(), .enabled)
        // 前の「…」と同じく押せない条件
        XCTAssertEqual(saveState(photo: false), .disabled)
        XCTAssertEqual(saveState(loading: true), .disabled)
        XCTAssertEqual(saveState(keeps: true), .disabled)
        // 🔴 動画は押せないが、理由を見せる（前は名前に出していた。押せない理由が見えない物を置かない）
        XCTAssertEqual(saveState(video: true), .explains(L("動画が入っていると、下書きに保存できません",
                                                           "You can't save a draft while a video is included")))
        XCTAssertEqual(saveState(video: true, keeps: true), .explains(StoryComposeRail.videoDraftNote))
        // 読み込み中・写真が無いときは前と同じく黙って止める（読み込みは閉じる確認でも言う）
        XCTAssertEqual(saveState(video: true, loading: true), .disabled)
    }

    /// 写真の下の帯は見る画面の足元と同じ高さ（写真の枠を見る人に届く枠と同じにする）
    func testFooterMatchesViewer() {
        XCTAssertEqual(StoryComposeRail.footerHeight, StoryViewerMetrics.footerHeight)
        // 2026-12-21 判断: 上の段は写真の上の暗がりに重ねる（見る画面の見出しと同じ）
        XCTAssertEqual(StoryComposeRail.topBarPlacement, .overPhoto)
    }

    // MARK: 「文字」の選択肢

    func testTextChoices() {
        XCTAssertEqual(StoryComposeRail.TextChoice.allCases, [.placeOnPhoto, .caption])
        XCTAssertEqual(StoryComposeRail.TextChoice.placeOnPhoto.title(captionEmpty: true),
                       L("文字を書く", "Add text"))
        XCTAssertEqual(StoryComposeRail.TextChoice.caption.title(captionEmpty: true),
                       L("ひとことを書く", "Write a caption"))
        // ひとことが入っていれば、前の「…」と同じ「ひとことを直す」
        XCTAssertEqual(StoryComposeRail.TextChoice.caption.title(captionEmpty: false),
                       L("ひとことを直す", "Edit caption"))
        XCTAssertEqual(StoryComposeRail.TextChoice.placeOnPhoto.title(captionEmpty: false),
                       L("文字を書く", "Add text"))
    }

    // MARK: 「追加」の一覧

    private func addRows(overlays: [TextOverlay] = [], vote: Bool = false, song: Bool = false,
                         location: String = "", ink: Bool = false) -> [StoryComposeRail.AddRow] {
        StoryComposeRail.addRows(overlays: overlays, hasVote: vote, hasSong: song, location: location, hasInk: ink)
    }

    func testAddListOrderAndNothingAddedAtFirst() {
        let rows = addRows()
        XCTAssertEqual(rows.map(\.item), [.sticker, .song, .place, .draw])
        XCTAssertEqual(rows.map(\.item.title), [L("スタンプ", "Stickers"), L("曲", "Song"),
                                                L("撮影地", "Place"), L("描く", "Draw")])
        XCTAssertTrue(rows.allSatisfy { !$0.added && $0.note == nil })
    }

    /// 「追加済み」は前の名前つきの札と同じ判定（`StoryTool.isUsed`）。描くは線があるか
    func testAddedFollowsSameRuleAsOldToolCells() {
        let stamp = addRows(overlays: [TextOverlay(text: "🌸", kind: .stamp)])
        XCTAssertEqual(stamp.map(\.added), [true, false, false, false])
        XCTAssertEqual(stamp[0].note, L("追加済み", "Added"))

        // 曲の札はスタンプに数えず、曲に数える
        let songSticker = addRows(overlays: [TextOverlay(text: "曲名", kind: .song)], song: true)
        XCTAssertEqual(songSticker.map(\.added), [false, true, false, false])

        // 撮影地は空白だけなら入っていない扱い
        XCTAssertEqual(addRows(location: "京都").map(\.added), [false, false, true, false])
        XCTAssertEqual(addRows(location: "  ").map(\.added), [false, false, false, false])

        XCTAssertEqual(addRows(vote: true).map(\.added), [true, false, false, false])
        XCTAssertEqual(addRows(ink: true).map(\.added), [false, false, false, true])
        // 文字の札は「追加」のどれにも数えない（文字は別の丸）
        XCTAssertEqual(addRows(overlays: [TextOverlay(text: "旅")]).map(\.added), [false, false, false, false])
    }

    /// 2026-12-22 owner「スタンプ、曲、撮影地などのアイコンはもっと適したアイコンあるとおもう」:
    /// 4つとも別の絵で、トレイ・投稿画面の同じ物と食い違わない
    func testAddIconsMatchTheSameThingElsewhere() {
        XCTAssertEqual(StoryComposeRail.AddItem.allCases.map(\.icon),
                       [.asset("StorySticker"), .system("music.quarternote.3"), .system("mappin.and.ellipse"),
                        .system("pencil.and.scribble")])
        XCTAssertEqual(StoryTool.song.icon, .system(TextOverlay.Kind.song.toolSymbol))
        XCTAssertEqual(StoryTool.place.icon, .system(TextOverlay.Kind.place.toolSymbol))
    }

    /// 絵の入れ物に在り、iOS 17 の SF Symbols に在る（無い名前だと一覧の絵が黙って消える）
    func testAddIconsExist() throws {
        for item in StoryComposeRail.AddItem.allCases {
            switch item.icon {
            case .asset(let name):
                let svg = AppSources.root.appendingPathComponent("Assets.xcassets/\(name).imageset")
                XCTAssertTrue(FileManager.default.fileExists(atPath: svg.appendingPathComponent("Contents.json").path), name)
                #if os(iOS)
                XCTAssertNotNil(UIImage(named: name), name)
                #endif
            case .system(let name):
                XCTAssertFalse(name.isEmpty)
                #if os(iOS)
                XCTAssertNotNil(UIImage(systemName: name), name)
                #endif
            }
        }
    }

    /// 描くは前の上の丸と同じ UI テストの名前を引き継ぐ
    func testDrawKeepsIdentifier() {
        XCTAssertEqual(StoryComposeRail.AddItem.draw.identifier, "story.drawButton")
    }

    // MARK: 「編集」の一覧

    func testAdjustForPhotoShowsDurationWithSeconds() {
        let rows = StoryComposeRail.adjustRows(videoLength: nil, durationSec: 5, framingIsIdentity: true,
                                               filterActive: false)
        XCTAssertEqual(rows, [.filter(active: false), .duration(seconds: 5)])
        XCTAssertEqual(rows[1].note, L("5秒", "5s"))
        XCTAssertNil(rows[0].note)
        // 2026-12-21（owner「表示おかしいとこ、全部シンプルに直して」）: 「表示秒数」ではなく「表示時間」
        XCTAssertEqual(rows.map(\.title), [L("フィルター", "Filters"), L("表示時間", "Duration")])
    }

    /// 動画は表示秒数の代わりに切り取り（長さは動画で決まる・札 #500）。合わせ方を戻すも出さない
    func testAdjustForVideoShowsTrimInsteadOfDuration() {
        let rows = StoryComposeRail.adjustRows(videoLength: "0:12", durationSec: 5, framingIsIdentity: false,
                                               filterActive: true)
        XCTAssertEqual(rows, [.filter(active: true), .trim(length: "0:12")])
        XCTAssertEqual(rows[0].note, L("使用中", "On"))
        XCTAssertEqual(rows[1].note, "0:12")
    }

    /// 写真を元に戻す（倍率・ずれ・回し）のは、写真を動かしたときだけ（前の「…」と同じ条件）
    func testResetFramingOnlyWhenMoved() {
        let moved = StoryComposeRail.adjustRows(videoLength: nil, durationSec: 10, framingIsIdentity: false,
                                                filterActive: false)
        XCTAssertEqual(moved, [.filter(active: false), .duration(seconds: 10), .resetFraming])
        XCTAssertEqual(moved.last?.title, L("写真を元に戻す", "Reset photo"))
    }

    /// 「文字」の丸の読み上げのヒントは、2つの選択肢の違い（写真の上か、写真の下か）を言う（2026-12-21 のレビュー）
    func testTextHintTellsTheTwoChoicesApart() {
        XCTAssertEqual(StoryComposeRail.Item.text.accessibilityHint,
                       L("写真の上に文字を書くか、写真の下にひとことを書くかを選びます",
                         "Choose to add text on the photo or write a caption below it"))
    }

    // MARK: 打つ画面の題

    /// 打つ画面の真ん中の題は、打っている物の名前だけ（2026-12-21）。前は何を打っても「文字とスタンプ」だった
    func testTypingTitleNamesWhatIsBeingTyped() {
        XCTAssertEqual(StoryTextTypingView.title(for: .text), L("文字", "Text"))
        // 札は種類の名前（一律「スタンプ」にしない・2026-12-21 のレビュー）
        XCTAssertEqual(StoryTextTypingView.title(for: .place), L("撮影地", "Place"))
        XCTAssertEqual(StoryTextTypingView.title(for: .song), L("曲", "Song"))
        XCTAssertEqual(StoryTextTypingView.title(for: .hashtag), L("タグ", "Tag"))
    }

    /// フィルターは前の上の丸と同じ UI テストの名前を引き継ぐ
    func testFilterKeepsIdentifier() {
        XCTAssertEqual(StoryComposeRail.AdjustRow.filter(active: false).identifier, "story.filterButton")
    }
}
