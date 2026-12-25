import XCTest
import Foundation
@testable import JourneyPhoto

/// #404（2026-10-29）: ストーリーを作る画面で、**何も書いていない「ひとことを書く」の欄が写真の真ん中に
/// 出続けて写真を隠した**（owner「ひとことを書くに何も入力しなかった場合も残っちゃうの嫌だな」）。
/// 空で打っていない欄は描かない。2026-12-22 から欄は前の版の下書きのひとことにだけ使い、新しく書くのは
/// 「文字」1つ。入口は写真を押す（Instagram の文字入れと同じ）・右の「文字」・一度だけの案内。
/// 曲の札は欄が出ていなければ真ん中に置き、欄が出たら置いたままの札だけ欄の外へ置き直す
final class StoryEmptyCaptionTests: XCTestCase {

    private func song(_ title: String, _ artist: String? = nil) -> Photo.Song {
        Photo.Song(title: title, artist: artist, artwork: "https://is1-ssl.mzstatic.com/a.jpg",
                   previewUrl: "https://audio-ssl.itunes.apple.com/p.m4a", trackUrl: nil)
    }

    private func span(_ overlay: TextOverlay, song: Photo.Song, image: CGSize) throws -> ClosedRange<Double> {
        let half = try XCTUnwrap(SongSticker.halfHeight(of: overlay, song: song, image: image))
        return (overlay.y - half)...(overlay.y + half)
    }

    private func clear(_ r: ClosedRange<Double>, of band: ClosedRange<Double>) -> Bool {
        r.upperBound <= band.lowerBound + 1e-9 || r.lowerBound >= band.upperBound - 1e-9
    }

    // MARK: - 欄を描くか

    /// 🔴 空で打っていない欄は描かない。打っている・書いてあるときは描く
    func testEmptyUnfocusedCaptionIsNotDrawn() {
        XCTAssertFalse(StoryTextEditing.showsCaptionField(caption: "", focused: false), "空で打っていない欄が写真の上に残る")
        XCTAssertTrue(StoryTextEditing.showsCaptionField(caption: "", focused: true))
        XCTAssertTrue(StoryTextEditing.showsCaptionField(caption: "夕方の港で", focused: false),
                      "前の版の下書きのひとことが消える")
    }

    // MARK: - 写真を押したとき

    /// 写真を押すと右の「文字」と同じく書き始める。もう文字があれば何もしない（触るたびにキーボードが出るのは煩い）
    func testTappingThePhotoStartsText() {
        XCTAssertEqual(StoryTextEditing.photoTap(hasText: false, captionFocused: false, voteOpen: false), .startText)
        XCTAssertEqual(StoryTextEditing.photoTap(hasText: true, captionFocused: false, voteOpen: false), .none)
        XCTAssertEqual(StoryTextEditing.photoTap(hasText: true, captionFocused: true, voteOpen: false), .endCaption)
        XCTAssertEqual(StoryTextEditing.photoTap(hasText: false, captionFocused: false, voteOpen: true), .closeVote,
                       "投票の欄を閉じる指で、文字まで打ち始めた")
        XCTAssertFalse(StoryTextEditing.hasText(caption: "", overlays: [TextOverlay(text: "🌸", kind: .stamp)]))
        XCTAssertTrue(StoryTextEditing.hasText(caption: "", overlays: [TextOverlay(text: "港")]))
        XCTAssertTrue(StoryTextEditing.hasText(caption: "港", overlays: []), "前の版のひとことに重ねて書き始める")
    }

    // MARK: - 入口の案内（端末に1回だけ）

    func testTextHintShowsOncePerDeviceAndOnlyWhenEmpty() throws {
        let name = "StoryEmptyCaptionTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertFalse(StoryTextEditing.shouldShowTextHint(hasText: true, defaults: defaults))
        XCTAssertTrue(StoryTextEditing.shouldShowTextHint(hasText: false, defaults: defaults))
        StoryTextEditing.markTextHintShown(defaults: defaults)
        XCTAssertFalse(StoryTextEditing.shouldShowTextHint(hasText: false, defaults: defaults), "毎回出る")
        XCTAssertGreaterThan(StoryTextEditing.textHintSeconds, 0)
        XCTAssertLessThanOrEqual(StoryTextEditing.textHintSeconds, 6, "案内が写真の上に長く残る")
        XCTAssertEqual(StoryTextEditing.textHint, L("写真を押すと、文字を書けます", "Tap the photo to add text"))
    }

    // MARK: - 曲の札の置き場

    /// 🔴 欄が出ていない（band が nil）ときは欄を避けず、写真の縦の真ん中に置く。上下の道具には掛けない
    func testStickerIsCenteredWhenNoCaptionIsShown() throws {
        let now = song("夜明けの港で聴くバラード", "Journey Photo Band")
        for image in [CGSize(width: 3000, height: 4000), CGSize(width: 1080, height: 1920),
                      CGSize(width: 4000, height: 3000)] {
            for style in SongStickerStyle.allCases {
                let placed = try XCTUnwrap(SongSticker.make(for: now, style: style, image: image, band: nil))
                let r = try span(placed, song: now, image: image)
                XCTAssertGreaterThanOrEqual(r.lowerBound, SongSticker.placeRange.lowerBound - 1e-9, "\(style) \(image)")
                XCTAssertLessThanOrEqual(r.upperBound, SongSticker.placeRange.upperBound + 1e-9, "\(style) \(image)")
                if r.upperBound - r.lowerBound <= 0.5 {
                    XCTAssertEqual(placed.y, SongSticker.centerY, accuracy: 1e-9, "\(style) \(image) が真ん中に来ない")
                }
            }
        }
        // 欄が出ていれば今までどおり欄を避ける（既定の帯）
        let withBand = try XCTUnwrap(SongSticker.make(for: now, style: .glass, image: CGSize(width: 3000, height: 4000)))
        XCTAssertTrue(clear(try span(withBand, song: now, image: CGSize(width: 3000, height: 4000)),
                            of: SongSticker.defaultCaptionBand))
        // 文字だけの札（前の版）は欄に関係なく 0.6
        XCTAssertEqual(try XCTUnwrap(SongSticker.make(for: now, style: nil, band: nil)).y, 0.6)
    }

    /// 🔴 欄が出たら、置いたままの札で欄に掛かるものだけ欄の外へ。動かした札・掛かっていない札・別の札はそのまま
    func testCaptionAppearingMovesOnlyUntouchedOverlappingStickers() throws {
        let now = song("夜明けの港で聴くバラード", "Journey Photo Band")
        let image = CGSize(width: 3000, height: 4000)
        let band = SongSticker.defaultCaptionBand
        let centered = try XCTUnwrap(SongSticker.make(for: now, style: .glass, image: image, band: nil))
        XCTAssertFalse(clear(try span(centered, song: now, image: image), of: band), "前提: 真ん中の札は欄に掛かる")
        var moved = try XCTUnwrap(SongSticker.make(for: now, style: .glass, image: image, band: nil))
        moved.songMoved = true
        var high = try XCTUnwrap(SongSticker.make(for: now, style: .glass, image: image, band: nil))
        high.y = 0.2
        let text = TextOverlay(text: "港", x: 0.5, y: 0.5, kind: .text, face: .mincho)

        let out = SongSticker.clearedOfCaption([centered, moved, high, text], song: now, image: image, band: band)
        XCTAssertTrue(clear(try span(out[0], song: now, image: image), of: band), "欄が出ても札が欄の字に重なる")
        XCTAssertEqual(out[1], moved, "指で動かした札を動かした")
        XCTAssertEqual(out[2], high, "欄に掛かっていない札を動かした")
        XCTAssertEqual(out[3], text, "曲の札でない札を動かした")
        // 曲が無ければ何もしない
        XCTAssertEqual(SongSticker.clearedOfCaption([centered], song: nil, image: image, band: band), [centered])
    }

    // MARK: - 画面（作る画面の組み方）

    private func slice(_ text: String, from start: String, to end: String) -> String {
        guard let head = text.range(of: start) else { return "" }
        let rest = text[head.lowerBound...]
        guard let tail = rest.range(of: end, range: rest.index(after: rest.startIndex)..<rest.endIndex) else {
            return String(rest)
        }
        return String(rest[..<tail.lowerBound])
    }

    func testComposerHidesTheEmptyCaptionAndOffersEntrances() throws {
        let composer = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryComposerView.swift")
        let field = slice(composer, from: "private var captionBlock: some View", to: "if !place.location.isEmpty")
        XCTAssertTrue(field.contains(".frame(height: captionShown ? nil : 0)"), "空の欄が高さを取る")
        XCTAssertTrue(field.contains(".opacity(captionShown ? 1 : 0)"), "空の欄を隠していない")
        XCTAssertTrue(field.contains(".allowsHitTesting(captionShown)"), "見えない欄が写真を押す指を取る")
        XCTAssertTrue(field.contains(".accessibilityHidden(!captionShown)"))
        XCTAssertTrue(composer.contains("StoryTextEditing.showsCaptionField(caption: caption, focused: captionFocused)"))
        // 写真を押すと打ち始める
        XCTAssertTrue(composer.contains("onTapPhoto: { tapPhoto() }"), "写真を押しても書き始めない")
        XCTAssertTrue(composer.contains("case .startText: startNewText()"))
        // 右の「文字」は選ばせずにすぐ書く（2026-12-22）
        let rail = slice(composer, from: "private var textRailButton: some View", to: "private var addRows: [StoryComposeRail.AddRow]")
        XCTAssertTrue(rail.contains("Button { startNewText() }"))
        XCTAssertFalse(rail.contains("confirmationDialog"), "「文字」を押してからまた選ばせている")
        // 案内は写真の上なので白・真鍮は使わない
        let hint = slice(composer, from: "private var textHint: some View", to: "private func offerTextHint()")
        XCTAssertTrue(hint.contains(".foregroundStyle(.white)"))
        XCTAssertFalse(hint.contains("WebTheme.accent"), "写真の上に真鍮を置いた")
        XCTAssertTrue(hint.contains(".frame(minHeight: WebTheme.minTapTarget)"))
        // 欄が出ていないときは曲の札が欄を避けない
        let band = slice(composer, from: "private var songStickerBand: ClosedRange<Double>?", to: "/// 付けた曲とジャケット")
        XCTAssertTrue(band.contains("guard captionAreaShown else { return nil }"))
        // 札 #499: 撮影地を動かせる札で見せている写真(placeOnPhoto)では固定の札が出ないので避けない。固定の札が出ているときは今までどおり避ける
        XCTAssertTrue(composer.contains("captionShown || (!place.location.isEmpty && !placeOnPhoto) || place.chip != nil"),
                      "撮影地の札が出ているのに、曲の札が真ん中に重なる")
    }

    // MARK: - 見直しの直し（2026-10-29）

    /// 🔴 下書きを開いた・欄を測っただけでは曲の札を動かさない（開いたときの中身とずれて、閉じるときに確認が出た）。
    /// 動かすのは打ち始めた・打っている間だけ
    func testStickersMoveOnlyWhileWriting() throws {
        let composer = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryComposerView.swift")
        let clear = slice(composer, from: "private func clearSongStickersOfCaption()", to: "private var captionBlock")
        XCTAssertTrue(clear.contains("guard captionFocused, let song else { return }"),
                      "打っていないのに曲の札を置き直す")
        XCTAssertFalse(composer.contains(".onChange(of: captionAreaShown)"), "欄が出た（下書きを開いた）だけで札を動かす")
    }

    /// 🔴 2本指の操作中・離した直後の1回押しは写真を押したことにしない
    func testTapRightAfterTwoFingersIsIgnored() {
        let now = Date()
        XCTAssertTrue(StoryTextEditing.acceptsPhotoTap(twoFingerActive: false, twoFingerEndedAt: nil, now: now))
        XCTAssertFalse(StoryTextEditing.acceptsPhotoTap(twoFingerActive: true, twoFingerEndedAt: nil, now: now))
        XCTAssertFalse(StoryTextEditing.acceptsPhotoTap(twoFingerActive: false,
                                                        twoFingerEndedAt: now.addingTimeInterval(-0.1), now: now),
                       "つまんで離した直後にキーボードが出る")
        XCTAssertTrue(StoryTextEditing.acceptsPhotoTap(twoFingerActive: false,
                                                       twoFingerEndedAt: now.addingTimeInterval(-1), now: now))
    }

    /// 🔴 写真の1回押しを2回押しで待たせない（合わせ方を戻すのは右の「編集」だけ）。VoiceOver の入口がある
    func testPhotoTapIsNotDelayedAndVoiceOverCanWrite() throws {
        let editor = try AppSources.code("Sources/JourneyPhoto/Features/Stories/TextOverlayEditor.swift")
        XCTAssertFalse(editor.contains("onTapGesture(count: 2)"), "1回押しが2回押しを待って遅れる")
        XCTAssertFalse(editor.contains("2回押すと元に戻します"), "読み上げの説明が古い")
        XCTAssertTrue(editor.contains("StoryTextEditing.acceptsPhotoTap(twoFingerActive: twoFingerActive,"))
        XCTAssertTrue(editor.contains(".accessibilityAction(named: L(\"文字を書く\", \"Add text\")) { onWriteText() }"))
        let composer = try AppSources.code("Sources/JourneyPhoto/Features/Stories/StoryComposerView.swift")
        XCTAssertTrue(composer.contains("onWriteText: { startNewText() },"))
        XCTAssertTrue(composer.contains(".accessibilityIdentifier(captionShown ? \"story.caption\" : \"story.caption.hidden\")"))
        // 2026-12-21 案6: 「…」から右の「編集」へ移った
        let menu = slice(composer, from: "private func adjustMenuRow(", to: "private var captionLayer: some View")
        XCTAssertTrue(menu.contains("case .resetFraming:"), "合わせ方を戻す口が無くなった")
        XCTAssertTrue(menu.contains("framing.wrappedValue = .identity"), "合わせ方を戻す口が無くなった")
    }

    /// 画面写真（曲の札 62・ストーリー作成）に入口の案内を写さない
    func testScreenshotsSkipTheCaptionHint() throws {
        let shots = try AppSources.text("UITests/JourneyPhotoUITests/ScreenshotTests.swift")
        let song = slice(shots, from: "func testCapturesStorySongStickerStyles()", to: "app.launch()")
        XCTAssertTrue(song.contains("\"-story.captionHintShown\", \"YES\""), "曲の札の絵に案内が写る")
        XCTAssertEqual(StoryTextEditing.textHintShownKey, "story.captionHintShown")
    }
}
