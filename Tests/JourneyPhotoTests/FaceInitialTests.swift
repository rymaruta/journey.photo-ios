import XCTest
import SwiftUI
import UIKit
@testable import JourneyPhoto

/// 顔写真の無い人の顔を名前の頭文字にする（2026-12-01 owner「推奨でお願い」・案の頁の案A）の試験。
/// 答えの表 `Tests/Fixtures/face-initials.json` は Web の `lib/utils/__tests__/faceInitial.cases.json` と同じもの
/// （iOS と Web で同じ名前から同じ字が出る）
@MainActor
final class FaceInitialTests: XCTestCase {

    private struct Table: Decodable {
        struct Case: Decodable {
            let why: String
            let displayName: String?
            let username: String?
            let expect: String?
        }
        let cases: [Case]
    }

    private static let fixtureURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/face-initials.json")

    override func setUp() {
        super.setUp()
        FaceImage.missing.removeAll()
        AppConfig.testOverrides = ["JPEnvironmentName": "staging", "JPSiteBaseURL": "https://example.test",
                                   "JPUserApiBaseURL": "https://api.example.test", "JPCognitoUserPoolId": "ap-northeast-1_TEST",
                                   "JPCognitoClientId": "testclient", "JPCognitoRegion": "ap-northeast-1"]
    }

    override func tearDown() {
        FaceImage.missing.removeAll()
        AppConfig.testOverrides = nil
        super.tearDown()
    }

    /// 🔴 答えの表どおり（表示名 → @ユーザー名 → 無し・書記素で1字・大文字・名前の代わりの言葉は飛ばす）
    func testInitialsMatchTheSharedTable() throws {
        let table = try JSONDecoder().decode(Table.self, from: Data(contentsOf: Self.fixtureURL))
        XCTAssertGreaterThanOrEqual(table.cases.count, 20)
        for item in table.cases {
            let got = FaceInitial.of(displayName: item.displayName, username: item.username)
            XCTAssertEqual(got, item.expect, item.why)
            // 書記素で1字（`==` は正準等価で比べるので、数も見る）
            if let got { XCTAssertEqual(got.count, 1, "\(item.why): 1字でない") }
        }
    }

    /// 🔴 字の大きさは顔の直径の比（72pt で約 30・32pt で約 14）。Web の `42cqw` と同じ
    func testSizeRatioFollowsTheProposal() {
        XCTAssertEqual(FaceInitial.sizeRatio, 0.42)
        XCTAssertEqual(72 * FaceInitial.sizeRatio, 30, accuracy: 0.5)
        XCTAssertEqual(32 * FaceInitial.sizeRatio, 14, accuracy: 0.7)
    }

    /// 🔴 顔の部品に名前を渡すと、写真を出せないときは頭文字・読み込み中は輪を出さない・「無い」の覚えを使う
    func testFacePassesTheInitialToTheLoader() throws {
        let url = URL(string: "https://example.test/profiles/u1")
        let image = try XCTUnwrap(FaceImage(url: url, name: "みなと", username: "minato_trip").body as Any
                                  as? DownsampledRemoteImage)
        XCTAssertEqual(image.placeholderInitial, "み")
        XCTAssertFalse(image.showsProgress, "顔の読み込み中に輪を出している（写真に替わるときに瞬く）")
        XCTAssertTrue(image.missingMemory === FaceImage.missing)
        // 名前を知らない顔は人の影のまま
        let unknown = try XCTUnwrap(FaceImage(url: url).body as Any as? DownsampledRemoteImage)
        XCTAssertNil(unknown.placeholderInitial)
        XCTAssertEqual(unknown.placeholderSymbol, RemoteImage.personSymbol)
        // 写真の部品の既定は今までどおり（記号・輪を出す・覚えを使わない）
        let photo = DownsampledRemoteImage(url: url)
        XCTAssertNil(photo.placeholderInitial)
        XCTAssertTrue(photo.showsProgress)
        XCTAssertNil(photo.missingMemory)
    }

    /// 🔴 退会した人は名前があっても頭文字にしない（人の影・URL も渡さない）
    func testDeletedPeopleKeepThePersonSymbol() {
        let gone = FaceImage(user: FollowUser(id: "u9", name: "さくら", deleted: true, username: "sakura"))
        XCTAssertNil(gone.url)
        XCTAssertNil(gone.initial)
        let alive = FaceImage(user: FollowUser(id: "u9", name: nil, deleted: nil, username: "sakura"))
        XCTAssertEqual(alive.initial, "S")
        XCTAssertNotNil(alive.url)
    }

    /// 🔴 「無い」（404）と言われた URL を覚え、本人が顔を替えたら忘れる・ログアウトで空にする
    func testMissingMemoryRemembersAndForgets() throws {
        let memory = MissingImageMemory(countLimit: 2)
        let a = try XCTUnwrap(URL(string: "https://example.test/profiles/a"))
        let b = try XCTUnwrap(URL(string: "https://example.test/profiles/b"))
        let c = try XCTUnwrap(URL(string: "https://example.test/profiles/c"))
        memory.insert(a)
        XCTAssertTrue(memory.contains(a))
        XCTAssertFalse(memory.contains(b))
        memory.remove(a)
        XCTAssertFalse(memory.contains(a))
        // 上限を超えたら全部忘れる（取りに行き直すだけ）
        memory.insert(a)
        memory.insert(b)
        memory.insert(c)
        XCTAssertTrue(memory.contains(c))
        XCTAssertFalse(memory.contains(a))

        let mine = try XCTUnwrap(UserProfile.profileAssetURL(userId: "me", suffix: nil, cacheBust: nil))
        FaceImage.missing.insert(mine)
        FaceImage.forget(userId: "me", oldToken: nil)
        XCTAssertFalse(FaceImage.missing.contains(mine), "顔を入れたのに、アプリを開き直すまで頭文字のまま")
        FaceImage.missing.insert(mine)
        DownsampledRemoteImage.removeAllMemory()
        XCTAssertFalse(FaceImage.missing.contains(mine), "ログアウトのあとに前の人の覚えが残る")
    }

    /// 🔴 404 だけを「無い」とする（通信の失敗・500・403 は今までどおり読み直す）
    func testOnlyNotFoundCountsAsMissing() {
        XCTAssertTrue(ImageHTTPStatusError(statusCode: 404).isNotFound)
        XCTAssertFalse(ImageHTTPStatusError(statusCode: 500).isNotFound)
        XCTAssertFalse(ImageHTTPStatusError(statusCode: 403).isNotFound)
    }
}
