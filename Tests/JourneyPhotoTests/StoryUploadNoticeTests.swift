import XCTest
@testable import JourneyPhoto

/// ストーリーを裏で送る係の様子を、どの画面の上でも知らせで出す（板 P41 案3・2026-12-22）。
///
/// - 係が渡す出来事の順番（送り始め → 1本ずつ進む → 載せた／送れなかった）
/// - 出来事から決める知らせの中身（言葉・種類・「もう一度」の有無・出しておく長さ）
/// - 「送っています」の2行目は、出ている間だけ替える（下ろした知らせを出し直さない）
@MainActor
final class StoryUploadNoticeTests: XCTestCase {

    private struct Boom: LocalizedError { var errorDescription: String? { "通信できませんでした" } }

    private func job(_ n: UInt8) -> StoryUploadCenter.Job {
        StoryUploadCenter.Job(audience: .followers, imageData: Data([n]), caption: "", location: "", coords: nil,
                              song: nil, durationSec: 5, archive: false)
    }

    private func settle(_ center: StoryUploadCenter) async {
        for _ in 0..<200 {
            if case .sending = center.phase { await Task.yield(); continue }
            return
        }
    }

    private func started(_ jobs: [StoryUploadCenter.Job],
                         send: @escaping (StoryUploadCenter.Job) async throws -> Void) -> (StoryUploadCenter, Box) {
        let center = StoryUploadCenter()
        let box = Box()
        center.onNotice = { box.events.append($0) }
        XCTAssertTrue(center.start(jobs, ownerId: "me", currentUserId: { "me" }, send: { job, _ in try await send(job) }))
        return (center, box)
    }

    final class Box { var events: [StoryUploadNotice.Event] = [] }

    // MARK: - 係が渡す出来事

    func testAllSentTellsSendingProgressThenPosted() async {
        let (center, box) = started([job(1), job(2)], send: { _ in })
        await settle(center)
        XCTAssertEqual(box.events, [.sending(done: 0, total: 2), .progressed(done: 1, total: 2), .posted(total: 2)])
    }

    func testSingleStoryHasNoProgressStep() async {
        let (center, box) = started([job(1)], send: { _ in })
        await settle(center)
        XCTAssertEqual(box.events, [.sending(done: 0, total: 1), .posted(total: 1)])
    }

    /// 送れなかったら「もう一度」を付けて知らせる。押した先は今までの送り直し（`retry`）で、また「送っています」から
    func testFailureOffersRetryAndRetryTellsSendingAgain() async {
        var failOnce = true
        let (center, box) = started([job(1), job(2), job(3)], send: { j in
            if j.imageData[0] == 2 && failOnce { failOnce = false; throw Boom() }
        })
        await settle(center)
        guard case .failed(let message, _) = center.phase else { return XCTFail("\(center.phase)") }
        XCTAssertEqual(box.events.last, .failed(message: message, canRetry: true))
        center.retry()
        await settle(center)
        XCTAssertEqual(Array(box.events.suffix(3)),
                       [.sending(done: 1, total: 3), .progressed(done: 2, total: 3), .posted(total: 3)])
    }

    /// 言葉の判定の断りは「もう一度」を付けない（同じ文では通らない・`needsEditing`）
    func testContentRejectionHasNoRetry() async {
        let (center, box) = started([job(1)], send: { _ in
            throw APIError.server(status: 400, message: APIError.contentRejectedMessage)
        })
        await settle(center)
        XCTAssertEqual(box.events.last, .failed(message: APIError.contentRejectedText(), canRetry: false))
    }

    /// 本人が輪から「送信をやめる」を押したら、知らせは出さずに「送っています」を下ろす
    func testStopFromTheRingEndsWithoutAFailureNotice() async {
        let center = StoryUploadCenter()
        let box = Box()
        center.onNotice = { box.events.append($0) }
        center.start([job(1), job(2)], ownerId: "me", currentUserId: { "me" }, send: { _, _ in
            center.cancelSending()
        })
        await settle(center)
        XCTAssertEqual(box.events, [.sending(done: 0, total: 2), .ended])
    }

    /// 別の人が入って残りを捨てたら、前の人の「送っています」を残さない
    func testUserChangeEndsTheSendingNotice() async {
        let (center, box) = started([job(1)], send: { _ in throw Boom() })
        await settle(center)
        center.userChanged(to: "someone-else")
        XCTAssertEqual(box.events.last, .ended)
    }

    // MARK: - 知らせの中身

    func testSendingToastSaysWhichOneAndStaysUntilTheNextNotice() throws {
        let one = try XCTUnwrap(StoryUploadNotice.toast(for: .sending(done: 0, total: 1)))
        XCTAssertEqual(one.text, L("ストーリーを送っています", "Sending your story"))
        XCTAssertNil(one.detail, "1本だけのときは「1本中1本目」を出さない")
        XCTAssertEqual(one.kind, .info)
        XCTAssertNil(one.action)
        XCTAssertEqual(one.seconds, StoryUploadNotice.sendingSeconds)
        XCTAssertGreaterThan(StoryUploadNotice.sendingSeconds, ToastCenter.actionDuration, "送っている間は長めに出す")

        let two = try XCTUnwrap(StoryUploadNotice.toast(for: .sending(done: 1, total: 3)))
        XCTAssertEqual(two.detail, L("3本中2本目", "2 of 3"))
        XCTAssertEqual(StoryUploadNotice.progressDetail(for: .progressed(done: 2, total: 3)), L("3本中3本目", "3 of 3"))
        XCTAssertNil(StoryUploadNotice.toast(for: .progressed(done: 1, total: 3)), "進むたびに出し直さない（2行目だけ替える）")
    }

    func testPostedAndFailedToasts() throws {
        let posted = try XCTUnwrap(StoryUploadNotice.toast(for: .posted(total: 2)))
        XCTAssertEqual(posted.text, L("ストーリーを載せました", "Your story is up"))
        XCTAssertEqual(posted.kind, .success)
        XCTAssertNil(posted.seconds, "いつもの長さ（3秒）で消える")

        let failed = try XCTUnwrap(StoryUploadNotice.toast(for: .failed(message: "通信できませんでした", canRetry: true)))
        XCTAssertEqual(failed.text, L("ストーリーを送れませんでした", "Couldn\u{2019}t send your story"))
        XCTAssertEqual(failed.detail, "通信できませんでした", "何が起きたかを2行目で言う")
        XCTAssertEqual(failed.kind, .failure)
        XCTAssertEqual(failed.action, .retry)

        let rejected = try XCTUnwrap(StoryUploadNotice.toast(for: .failed(message: "  ", canRetry: false)))
        XCTAssertNil(rejected.action)
        XCTAssertNil(rejected.detail, "空の2行目は出さない")
        XCTAssertNil(StoryUploadNotice.toast(for: .ended))
    }

    /// 画面に出る文に中黒を使わない（画面の言葉の決まり）
    func testNoMiddleDotInTheToasts() {
        let events: [StoryUploadNotice.Event] = [.sending(done: 0, total: 3), .posted(total: 1),
                                                 .failed(message: "x", canRetry: true)]
        for event in events {
            guard let toast = StoryUploadNotice.toast(for: event) else { continue }
            for line in [toast.text, toast.detail ?? ""] {
                XCTAssertFalse(line.contains("・") || line.contains("·"), line)
            }
        }
    }

    // MARK: - 知らせの部品

    /// 「2本中1本目」の2行目は、その知らせが出ている間だけ替える。押して下ろした後・別の知らせの後は出し直さない
    func testUpdateDetailOnlyTouchesTheTaggedToast() throws {
        let toasts = ToastCenter()
        toasts.show("ストーリーを送っています", detail: "2本中1本目", kind: .info, tag: .storySending, seconds: 20)
        let id = try XCTUnwrap(toasts.current?.id)
        toasts.updateDetail("2本中2本目", tagged: .storySending)
        XCTAssertEqual(toasts.current?.detail, "2本中2本目")
        XCTAssertEqual(toasts.current?.id, id, "同じ知らせのまま替える（出し直すと消えて出る動きが見える）")

        toasts.show("いいねしました")
        toasts.updateDetail("2本中3本目", tagged: .storySending)
        XCTAssertEqual(toasts.current?.text, "いいねしました")
        XCTAssertNil(toasts.current?.detail, "別の知らせに「送っています」の2行目を書かない")

        toasts.dismiss()
        toasts.updateDetail("2本中3本目", tagged: .storySending)
        XCTAssertNil(toasts.current, "下ろした知らせを出し直さない")
    }
}
