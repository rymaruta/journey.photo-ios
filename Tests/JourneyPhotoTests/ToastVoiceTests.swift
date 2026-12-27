import XCTest
@testable import JourneyPhoto

/// 画面の下の知らせを VoiceOver で読み上げる（1.6.30・2026-12-28）。回数と文、出しておく長さ
@MainActor
final class ToastVoiceTests: XCTestCase {

    @MainActor private final class Ear {
        var heard: [String] = []
        var running = true
    }

    private func center(_ ear: Ear) -> ToastCenter {
        ToastCenter(voice: ToastVoice(isRunning: { ear.running }, wait: 0, speak: { ear.heard.append($0) }))
    }

    func testPlainToastIsSpokenOnce() async {
        let ear = Ear(), toasts = center(ear)
        toasts.show("リンクをコピーしました")
        await toasts.announcing?.value
        XCTAssertEqual(ear.heard, ["リンクをコピーしました"])
        XCTAssertEqual(toasts.shownSeconds, ToastCenter.duration, "押せない知らせまで長く出している")
        toasts.dismiss()
    }

    /// 1行で出してから2行目を足す作りでも、2行目まで入った文を1回だけ
    func testDetailIsSpokenInOneGo() async {
        let ear = Ear(), toasts = center(ear)
        toasts.show("ストーリーを載せました", detail: "24時間見えます")
        await toasts.announcing?.value
        XCTAssertEqual(ear.heard.count, 1)
        XCTAssertEqual(ear.heard.first, L("ストーリーを載せました。24時間見えます", "ストーリーを載せました. 24時間見えます"))
        toasts.dismiss()
    }

    /// 「2本中1本目」→「2本中2本目」の替えは読まない
    func testUpdatingDetailDoesNotSpeakAgain() async {
        let ear = Ear(), toasts = center(ear)
        toasts.show("送っています", detail: "2本中1本目", kind: .info, tag: .storySending, seconds: 20)
        await toasts.announcing?.value
        toasts.updateDetail("2本中2本目", tagged: .storySending)
        await toasts.announcing?.value
        XCTAssertEqual(ear.heard.count, 1, "2行目を替えただけで読み直した")
        XCTAssertEqual(toasts.current?.detail, "2本中2本目")
        XCTAssertEqual(toasts.shownSeconds, 20)
        toasts.dismiss()
    }

    func testButtonsAreSpokenAndStayLonger() async {
        let ear = Ear(), toasts = center(ear)
        toasts.show("外しました", undo: ToastCenter.Undo(title: "元に戻す") { true })
        await toasts.announcing?.value
        XCTAssertEqual(ear.heard.last, L("外しました。「元に戻す」のボタンがあります", "外しました. 元に戻す button available"))
        XCTAssertEqual(toasts.shownSeconds, 15)

        toasts.show("ログインすると使えます", kind: .info, actionTitle: "新規登録", action: {},
                    secondaryTitle: "ログイン", secondaryAction: {})
        await toasts.announcing?.value
        XCTAssertEqual(ear.heard.last, L("ログインすると使えます。「新規登録」と「ログイン」のボタンがあります",
                                         "ログインすると使えます. 新規登録 and ログイン buttons available"))
        XCTAssertEqual(toasts.shownSeconds, 15)
        XCTAssertEqual(ear.heard.count, 2)

        // 短い「元に戻す」（部品箱の3秒）も長くなる
        toasts.show("付けました", seconds: 3, undo: ToastCenter.Undo(title: "元に戻す") { true })
        XCTAssertEqual(toasts.shownSeconds, 15)
        toasts.dismiss()
    }

    /// 戻せる時間に終わりがある物（管理の削除は8秒後に送る）は、それより長く出さない
    func testUndoWithALimitDoesNotOutliveIt() async {
        let ear = Ear(), toasts = center(ear)
        toasts.show("削除します", seconds: 8, undo: ToastCenter.Undo(title: "元に戻す", limit: 8) { true })
        XCTAssertEqual(toasts.shownSeconds, 8, "送ったあとも「元に戻す」が残る")
        toasts.dismiss()
        // 投稿の写真を外したときは、知らせが出ている間ずっと戻せる
        XCTAssertEqual(UploadViewModel.removalUndoSeconds(voiceOver: false), 6.5)
        XCTAssertGreaterThan(UploadViewModel.removalUndoSeconds(voiceOver: true), 15)
    }

    func testNothingChangesWithoutVoiceOver() async {
        let ear = Ear(), toasts = center(ear)
        ear.running = false
        toasts.show("外しました", undo: ToastCenter.Undo(title: "元に戻す") { true })
        XCTAssertNil(toasts.announcing)
        XCTAssertEqual(toasts.shownSeconds, ToastCenter.undoDuration)
        XCTAssertEqual(ear.heard, [])
        toasts.dismiss()
    }

    /// 続けて出したら新しい方だけ。空の知らせと、読む前に下ろした知らせは読まない
    func testOnlyTheLatestIsSpoken() async {
        let ear = Ear(), toasts = center(ear)
        toasts.show("1つ目")
        let first = toasts.announcing
        toasts.show("2つ目")
        await first?.value
        await toasts.announcing?.value
        XCTAssertEqual(ear.heard, ["2つ目"])
        toasts.show("  ")
        toasts.show("3つ目")
        let third = toasts.announcing
        toasts.dismiss()
        await third?.value
        XCTAssertEqual(ear.heard, ["2つ目"])
    }

    /// 「見る」が出ない所（ストーリーの上）では、ボタンがあると言わない
    func testWishedDoesNotPromiseAHiddenButton() async {
        let ear = Ear(), toasts = center(ear)
        toasts.showWished("行きたい場所に入れました", kind: .success, tabMoves: false)
        await toasts.announcing?.value
        XCTAssertEqual(ear.heard, ["行きたい場所に入れました"])
        toasts.showWished("行きたい場所に入れました", kind: .success)
        await toasts.announcing?.value
        XCTAssertEqual(ear.heard.last?.contains(L("「見る」のボタンがあります", "View button available")), true)
        toasts.dismiss()
    }

    /// 文の終わりの印がある文に「。」を重ねない
    func testSentenceEndIsNotDoubled() {
        let message = ToastCenter.Message(id: UUID(), text: "受け付けました。", kind: .success, detail: "ありがとうございます")
        XCTAssertFalse(ToastCenter.spoken(message, undoTitle: nil).contains("。。"))
        XCTAssertFalse(ToastCenter.spoken(message, undoTitle: nil).contains("。."))
    }

    /// 「ラベルが届きました」は、VoiceOver の間に長く出ている投稿の知らせが消えるまで待つ
    func testNextNoticeWaitsLongerThanAPressableToast() {
        XCTAssertEqual(ToastCenter.longestWait(voiceOver: false), 8)
        let shown = ToastCenter.shownSeconds(ToastCenter.actionDuration, pressable: true, voiceOver: true)
        XCTAssertGreaterThan(ToastCenter.longestWait(voiceOver: true), shown, "押せる知らせを途中で上書きする")
    }
}
