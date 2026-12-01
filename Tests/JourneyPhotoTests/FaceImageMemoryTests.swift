import XCTest
import SwiftUI
import UIKit
@testable import JourneyPhoto

/// 人の顔を、アプリを開いている間だけ URL ごとにメモリに覚える直し（2026-11-28・札 #594 の2回目）の試験。
/// 前は `RemoteImage`（`AsyncImage`）で、顔の画像が `no-store` なので顔が出るたびに通信し直していた
@MainActor
final class FaceImageMemoryTests: XCTestCase {

    override func setUp() {
        super.setUp()
        FaceImage.memory.removeAll()
        // 顔の URL はサイトの場所から組み立てる（Info.plist の無い所では入れておく・`ProfileAssetURLTests` と同じ）
        AppConfig.testOverrides = ["JPEnvironmentName": "staging", "JPSiteBaseURL": "https://example.test",
                                   "JPUserApiBaseURL": "https://api.example.test", "JPCognitoUserPoolId": "ap-northeast-1_TEST",
                                   "JPCognitoClientId": "testclient", "JPCognitoRegion": "ap-northeast-1"]
    }

    override func tearDown() {
        FaceImage.memory.removeAll()
        AppConfig.testOverrides = nil
        super.tearDown()
    }

    private func url(_ name: String) throws -> URL {
        try XCTUnwrap(URL(string: "https://journey-photo.com/profile/\(name).jpg"))
    }

    /// 🔴 顔は写真の格子と同じ読み込みの部品で、顔の控えを使う（`AsyncImage` に戻すと落ちる）
    func testFaceUsesTheSharedLoaderWithTheFaceMemory() throws {
        let face = FaceImage(url: try url("a"))
        let image = try XCTUnwrap(face.body as Any as? DownsampledRemoteImage, "顔が控えのある読み込みの部品ではない")
        XCTAssertTrue(image.imageMemory === FaceImage.memory, "顔が顔の控えを使っていない")
        XCTAssertFalse(image.imageMemory === DownsampledRemoteImage.memory, "顔が写真の控えを食う")
        XCTAssertEqual(image.placeholderSymbol, RemoteImage.personSymbol, "顔の無い人に人の影が出ない")
        XCTAssertEqual(image.contentMode, .fill)
        XCTAssertEqual(image.url, try url("a"))
        // 写真の部品の既定は今までどおり
        XCTAssertEqual(DownsampledRemoteImage(url: nil).placeholderSymbol, "photo")
        XCTAssertTrue(DownsampledRemoteImage(url: nil).imageMemory === DownsampledRemoteImage.memory)
    }

    /// 🔴 同じ URL は覚えた顔を返す。URL が替われば（相手が顔を替えた）覚えていない＝取りに行く
    func testSameURLIsRememberedAndANewURLIsFetched() throws {
        let old = try url("u1-v1"), new = try url("u1-v2")
        FaceImage.memory.store(UIImage(), pixels: 256, for: old, cost: 256 * 256 * 4)
        XCTAssertNotNil(FaceImage.memory.entry(for: old, atLeast: 256), "同じ URL の顔をもう一度取りに行く")
        XCTAssertNil(FaceImage.memory.entry(for: new, atLeast: 256), "替わった URL に前の顔を出す")
    }

    /// 🔴 控えは件数で切る（上限の数を持つ）。上限を超えて入れても上限より多くは持たない
    func testMemoryHasACountLimit() throws {
        XCTAssertEqual(FaceImage.memoryCountLimit, 200)
        let small = DecodedImageMemory<UIImage>(costLimit: 1024 * 1024, countLimit: 2)
        let urls = try (0..<5).map { try url("count-\($0)") }
        for item in urls { small.store(UIImage(), pixels: 256, for: item, cost: 1) }
        let kept = urls.filter { small.entry(for: $0) != nil }.count
        XCTAssertLessThanOrEqual(kept, 2, "件数の上限を超えて持っている")
        XCTAssertGreaterThan(kept, 0)
    }

    /// 🔴 本人が顔を替えたら、その人の決まった URL（`?v=` 無し）と替える前の `?v=` の顔の控えが消える。ほかの人の顔は残す
    func testChangingTheFaceForgetsTheRememberedFace() throws {
        let plain = try XCTUnwrap(UserProfile.profileAssetURL(userId: "u1", suffix: nil, cacheBust: nil))
        let versioned = try XCTUnwrap(UserProfile.profileAssetURL(userId: "u1", suffix: nil, cacheBust: "old"))
        let other = try XCTUnwrap(UserProfile.profileAssetURL(userId: "u2", suffix: nil, cacheBust: nil))
        for item in [plain, versioned, other] { FaceImage.memory.store(UIImage(), pixels: 256, for: item, cost: 1) }
        FaceImage.forget(userId: "u1", oldToken: "old")
        XCTAssertNil(FaceImage.memory.entry(for: plain), "顔を替えても、決まった URL の前の顔が残る")
        XCTAssertNil(FaceImage.memory.entry(for: versioned), "顔を替えても、前の ?v= の顔が残る")
        XCTAssertNotNil(FaceImage.memory.entry(for: other), "ほかの人の顔まで捨てた")
    }

    /// 🔴 顔を保存したところで、前の顔を捨てる（コメントでない行で、印を替える前に呼ぶ）
    func testProfileEditForgetsTheFaceBeforeBumping() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("Sources/JourneyPhoto/Features/Profile/ProfileEditView.swift"),
                              encoding: .utf8)
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.hasPrefix("//") }
        let forget = lines.firstIndex { $0.contains("if kind == .avatar { FaceImage.forget(userId: uid, oldToken: ProfileImageVersions.shared.token(for: uid)) }") }
        let bump = lines.firstIndex { $0.hasPrefix("ProfileImageVersions.shared.bump(uid)") }
        XCTAssertNotNil(forget, "顔を替えても控えを捨てていない")
        if let forget, let bump { XCTAssertLessThan(forget, bump, "印を替えた後に捨てると、前の ?v= の顔が残る") }
    }

    /// 🔴 App Store の見本の間、見本の置き場でない顔はすぐ人の影（読み直しの輪を待たない）。見本でなければ読みに行く
    func testDemoBlockedFacesFailAtOnce() throws {
        let face = try XCTUnwrap(UserProfile.profileAssetURL(userId: "u1", suffix: nil, cacheBust: nil))
        XCTAssertTrue(DownsampledRemoteImage.failsAtOnce(face, demo: true), "見本で読めない顔に読み込み中の輪を出す")
        XCTAssertFalse(DownsampledRemoteImage.failsAtOnce(face, demo: false), "見本でないのに顔を読まない")
        XCTAssertTrue(DownsampledRemoteImage.failsAtOnce(nil, demo: false))
        XCTAssertFalse(DownsampledRemoteImage.failsAtOnce(URL(fileURLWithPath: "/tmp/a.jpg"), demo: true))
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("Sources/JourneyPhoto/Features/Common/DownsampledRemoteImage.swift"),
                              encoding: .utf8)
        XCTAssertTrue(text.components(separatedBy: "\n").contains { $0.trimmingCharacters(in: .whitespaces) == "guard let url, !Self.failsAtOnce(url), !knownMissing else {" },
                      "読み込みの頭で見本の見張りを見ていない")
    }

    /// 🔴 ログアウトで顔の控えも空にする（次の人に残さない）
    func testSignOutClearsTheFaceMemory() throws {
        let face = try url("signed-out")
        FaceImage.memory.store(UIImage(), pixels: 256, for: face, cost: 1)
        XCTAssertNotNil(FaceImage.memory.entry(for: face), "下ごしらえ: 控えに入る")
        AuthStore().settleSignedOut()
        XCTAssertNil(FaceImage.memory.entry(for: face), "ログアウトしても顔の控えが残っている")
    }
}
