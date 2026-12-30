import XCTest
import AVFoundation
import Photos
import UIKit
@testable import JourneyPhoto

/// ストーリーを撮る画面（iPhone の標準の撮影の画面・2026-12-30）。カメラの本物は実機で確かめる
@MainActor
final class StoryCaptureTests: XCTestCase {

    /// 写真も動画も撮れる。動画は 60 秒で止まり、画質は落とさない
    func testMoviesAreAllowedUpToTheLimit() async {
        let picker = UIImagePickerController()
        CameraPicker.allowMovies(picker)
        XCTAssertEqual(picker.mediaTypes, ["public.image", "public.movie"])
        XCTAssertEqual(picker.videoMaximumDuration, 60)
        XCTAssertEqual(picker.videoQuality, .typeHigh)
    }

    /// 許可はまだ聞いていないときだけ聞く。断られていたら、黒いままにせず案内を出す
    func testAccess() async {
        var asked = 0
        func open(_ status: AVAuthorizationStatus, camera: Bool = true, answer: Bool = true) async -> ComposeGuide.CameraState {
            await StoryCaptureView.access(hasCamera: camera, status: status, request: { asked += 1; return answer })
        }
        var states: [ComposeGuide.CameraState] = []
        for status in [AVAuthorizationStatus.authorized, .denied, .restricted] { states.append(await open(status)) }
        states.append(await open(.notDetermined, camera: false))
        XCTAssertEqual(states, [.ready, .denied, .restricted, .unavailable])
        XCTAssertEqual(asked, 0)
        states = [await open(.notDetermined), await open(.notDetermined, answer: false)]
        XCTAssertEqual(states, [.ready, .denied])
        XCTAssertEqual(asked, 2)
    }

    /// 端末の制限のときは、設定を開いても直らないので、設定へ誘わずに理由を言う
    func testBlockedMessage() async {
        XCTAssertEqual(StoryCaptureView.blockedMessage(.unavailable), "写真から選んでください。")
        XCTAssertEqual(StoryCaptureView.blockedMessage(.restricted),
                       "この端末の設定（スクリーンタイムなど）でカメラが制限されています。写真から選んでください。")
        XCTAssertTrue(ComposeGuide.offersSettings(.denied))
        XCTAssertFalse(ComposeGuide.offersSettings(.restricted))
    }

    /// 許可の無い画面の「写真から選ぶ」: まだ1枚も無ければ下の一覧に戻るだけ、あれば写真選びを開く
    func testChoosingPhotosAfterTheCamera() async {
        XCTAssertFalse(StoryCameraRules.opensLibraryAfterCamera(shotCount: 0))
        XCTAssertTrue(StoryCameraRules.opensLibraryAfterCamera(shotCount: 2))
    }

    /// マイクを断っているときだけ、撮った動画に音が無いと知らせる
    func testSilentVideo() async {
        XCTAssertTrue(StoryCaptureView.silent(microphone: .denied))
        XCTAssertTrue(StoryCaptureView.silent(microphone: .restricted))
        XCTAssertFalse(StoryCaptureView.silent(microphone: .authorized))
        XCTAssertFalse(StoryCaptureView.silent(microphone: .notDetermined))
    }

    /// 撮った動画は、標準の画面のファイルが消える前に自分の物へ移し、写真アプリにも残す
    func testMovieIsKeptAndSaved() async throws {
        let shot = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).MOV")
        try Data([7, 8]).write(to: shot)
        let written = Locked<[Data]>([])
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "StoryCaptureTests"))
        let center = PhotoSaveCenter(writer: PhotoSaveWriter(status: { .authorized }, request: { .authorized }, write: { items in
            for case .video(let url) in items {
                let data = try Data(contentsOf: url)
                written.withLock { $0.append(data) }
            }
        }), defaults: defaults)
        var got: URL?, closed = 0
        let coordinator = CameraPicker.Coordinator(savePlace: .story, photos: center, onMovie: { got = $0 },
                                                   onCapture: { _ in XCTFail("動画なのに写真が届いた") }, dismiss: { closed += 1 })
        coordinator.imagePickerController(UIImagePickerController(), didFinishPickingMediaWithInfo: [.mediaURL: shot])
        XCTAssertEqual(closed, 1)
        let kept = try XCTUnwrap(got)
        defer { try? FileManager.default.removeItem(at: kept) }
        XCTAssertTrue(kept.lastPathComponent.hasPrefix(StoryVideoPipeline.temporaryPrefix), "残っても片づかない名前")
        XCTAssertEqual(try Data(contentsOf: kept), Data([7, 8]))
        for _ in 0..<200 where written.value.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(written.value, [Data([7, 8])])
    }

    /// 動画を受け取れなかったら、黙って閉じずに nil を渡す（作る画面が知らせる）
    func testMissingMovieIsReported() async {
        var calls: [URL?] = []
        let coordinator = CameraPicker.Coordinator(savePlace: .story, photos: .shared, onMovie: { calls.append($0) }, onCapture: { _ in }, dismiss: {})
        coordinator.imagePickerController(UIImagePickerController(), didFinishPickingMediaWithInfo: [
            .mediaURL: URL(fileURLWithPath: "/nowhere/\(UUID().uuidString).mov")])
        XCTAssertEqual(calls, [nil])
    }
}
