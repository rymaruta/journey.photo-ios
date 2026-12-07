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
        FaceImage.setOwner(userId: nil)
        AppConfig.testOverrides = ["JPEnvironmentName": "staging", "JPSiteBaseURL": "https://example.test",
                                   "JPUserApiBaseURL": "https://api.example.test", "JPCognitoUserPoolId": "ap-northeast-1_TEST",
                                   "JPCognitoClientId": "testclient", "JPCognitoRegion": "ap-northeast-1"]
    }

    override func tearDown() {
        FaceImage.missing.removeAll()
        FaceImage.setOwner(userId: nil)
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
            // 字の並びまで同じ（`String` の `==` は正準等価で比べるので、NFC にまとめていなくても通ってしまう）
            XCTAssertEqual(got.map { Array($0.unicodeScalars) }, item.expect.map { Array($0.unicodeScalars) },
                           "\(item.why): 字の並びが違う（NFC にまとめていない）")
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

    /// 🔴 「無い」の覚えは60秒まで（CDN が 404 を約10秒覚えている間に覚え直しても、アプリを開き直さずに写真に替わる）
    func testMissingMemoryExpires() throws {
        var clock = Date(timeIntervalSince1970: 1_000)
        let memory = MissingImageMemory(now: { clock })
        XCTAssertEqual(memory.lifetime, 60)
        let a = try XCTUnwrap(URL(string: "https://example.test/profiles/a"))
        memory.insert(a)
        clock.addTimeInterval(59)
        XCTAssertTrue(memory.contains(a), "60秒より前に取りに行き直している")
        clock.addTimeInterval(2)
        XCTAssertFalse(memory.contains(a), "60秒を過ぎても「無い」のまま（顔写真を入れた人が頭文字のまま残る）")
        // 覚え直したら、そこから60秒
        memory.insert(a)
        clock.addTimeInterval(30)
        XCTAssertTrue(memory.contains(a))
    }

    /// 🔴 自分の顔は「無い」を覚えない（`?v=` 付きも）。ログインの人が替われば、前の人の顔はまた覚える
    func testOwnFaceIsNeverRememberedAsMissing() throws {
        let mine = try XCTUnwrap(UserProfile.profileAssetURL(userId: "me", suffix: nil, cacheBust: nil))
        let mineV = try XCTUnwrap(UserProfile.profileAssetURL(userId: "me", suffix: nil, cacheBust: "abc"))
        let other = try XCTUnwrap(UserProfile.profileAssetURL(userId: "you", suffix: nil, cacheBust: nil))
        // ログインの前に覚えていた分も、ログインで消える
        FaceImage.missing.insert(mine)
        FaceImage.setOwner(userId: "me")
        XCTAssertFalse(FaceImage.missing.contains(mine))
        FaceImage.missing.insert(mine)
        FaceImage.missing.insert(mineV)
        FaceImage.missing.insert(other)
        XCTAssertFalse(FaceImage.missing.contains(mine), "自分の顔を「無い」と覚えた（顔写真を入れた直後に頭文字のまま残る）")
        XCTAssertFalse(FaceImage.missing.contains(mineV))
        XCTAssertTrue(FaceImage.missing.contains(other), "ほかの人の顔は覚える")
        FaceImage.setOwner(userId: nil)
        FaceImage.missing.insert(mine)
        XCTAssertTrue(FaceImage.missing.contains(mine))
    }

    /// 🔴 頭文字は自分で地の丸（`WebTheme.card`）と白 12% の縁を敷く。地を塗らない画面・明るい写真の上でも読める
    /// （2026-12-01 確かめ役の指摘: ストーリーの見出しなどで白い字だけが浮いていた）
    #if !os(Linux)
    func testInitialMarkDrawsItsOwnGround() throws {
        let side = 40
        let view = FaceInitialMark(initial: "み")
            .frame(width: CGFloat(side), height: CGFloat(side))
            .background(Color.white) // 明るい写真の上
        let rgba = try Self.pixels(of: view, side: side)
        // 上から数えた行（CGContext の並びは上の行から）
        func red(_ x: Int, _ y: Int) -> Int { Int(rgba[(y * side + x) * 4]) }
        let ground = Int((BrandPalette.surface >> 16) & 0xFF)
        // 丸の内側で字の無い所（上の縁の少し内）は地の色
        XCTAssertLessThan(abs(red(side / 2, 4) - ground), 8, "頭文字の地が無い（白い字だけが浮く）")
        XCTAssertLessThan(abs(red(4, side / 2) - ground), 8)
        // 丸の外（角）は下の色のまま（四角く塗らない）
        XCTAssertGreaterThan(red(0, 0), 240, "地を四角く塗っている")
        // 縁は地より明るい（白 12%: 0x0E → 約 0x2B）
        XCTAssertGreaterThan(red(side / 2, 0), red(side / 2, 4) + 10, "地の丸の内側の縁が無い")
        XCTAssertEqual(FaceInitialMark.rimOpacity, 0.12)
        XCTAssertEqual(FaceInitialMark.rimWidth, 1)
    }

    /// 部品を side×side 点の RGBA（倍率 1・上の行から）にする。
    /// 2026-12-07 判断（#852）: `renderer.cgImage` を `CGContext(data: &rgba…)` に描き写すのをやめ、
    /// `ImageRenderer.render` で、こちらが持つ画素の箱へ直に描く。
    /// - `&rgba` で渡した番地は `CGContext(...)` を呼んでいる間しか保証されない（あとの `draw` は保証の外の所へ書く）。
    ///   箱は `withUnsafeMutableBytes` の中で作り、描き終えるまでその中にいる
    /// - Mac で落ちた回（run 2213）は、白の下地の角まで 0 で、1 点も書かれていなかった。
    ///   部品が壊れていれば白の下地は残るので、全部が透明なのは「描けなかった」とみなし、3回まで作り直す
    ///   （作り直したときはログに残す。3回とも描けなければ落とす）
    private static func pixels<V: View>(of view: V, side: Int) throws -> [UInt8] {
        let attempts = 3
        for attempt in 1...attempts {
            var rgba = [UInt8](repeating: 0, count: side * side * 4)
            var drawnSize = CGSize.zero
            try rgba.withUnsafeMutableBytes { buffer in
                let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: side, height: side,
                                                      bitsPerComponent: 8, bytesPerRow: side * 4,
                                                      space: CGColorSpaceCreateDeviceRGB(),
                                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                let renderer = ImageRenderer(content: view)
                renderer.proposedSize = ProposedViewSize(width: CGFloat(side), height: CGFloat(side))
                renderer.render(rasterizationScale: 1) { size, draw in
                    drawnSize = size
                    draw(context)
                }
                context.flush()
            }
            XCTAssertEqual(drawnSize, CGSize(width: side, height: side))
            if stride(from: 3, to: rgba.count, by: 4).contains(where: { rgba[$0] != 0 }) {
                if attempt > 1 { print("FaceInitialTests: \(attempt) 回目で描けた（#852）") }
                return rgba
            }
        }
        XCTFail("\(attempts) 回とも 1 点も描けなかった（#852）")
        return [UInt8](repeating: 0, count: side * side * 4)
    }
    #endif

    /// UI テストの見本の通信: `-JPPreviewFaceSamples` で、見た人とユーザー検索に顔写真の無い人を返す（頭文字の地を撮る）
    func testPreviewFaceSamplesAnswerViewersAndSearch() async throws {
        let viewers = await PreviewBackend.reply(method: "GET", route: ["stories", "s1", "viewers"], body: nil, userId: "me",
                                                 stories: true, faceSamples: true, publicLikes: { _ in nil })
        let decoded = try JSONDecoder().decode([String: [StoryViewer]].self, from: viewers.body)["viewers"] ?? []
        XCTAssertEqual(decoded.map(\.userId), ["preview-face-1", "preview-face-2", "preview-face-3"])
        XCTAssertEqual(decoded.map { FaceInitial.of(displayName: $0.displayName, username: nil) }, ["み", "K", nil])
        let search = await PreviewBackend.reply(method: "GET", route: ["users", "search"], body: nil, userId: nil,
                                                faceSamples: true, publicLikes: { _ in nil })
        let users = try XCTUnwrap(JSONSerialization.jsonObject(with: search.body) as? [String: Any])["users"] as? [[String: Any]]
        XCTAssertEqual(users?.count, 3)
        XCTAssertEqual(users?.last?["username"] as? String, "sora")
        // 旗が無ければ今までどおり（見た人は空・検索は答えない）
        let quiet = await PreviewBackend.reply(method: "GET", route: ["stories", "s1", "viewers"], body: nil, userId: "me",
                                               stories: true, publicLikes: { _ in nil })
        XCTAssertEqual(try JSONDecoder().decode([String: [StoryViewer]].self, from: quiet.body)["viewers"], [])
        let off = await PreviewBackend.reply(method: "GET", route: ["users", "search"], body: nil, userId: nil,
                                             publicLikes: { _ in nil })
        XCTAssertNotEqual(off.status, 200)
    }

    /// 🔴 404 だけを「無い」とする（通信の失敗・500・403 は今までどおり読み直す）
    func testOnlyNotFoundCountsAsMissing() {
        XCTAssertTrue(ImageHTTPStatusError(statusCode: 404).isNotFound)
        XCTAssertFalse(ImageHTTPStatusError(statusCode: 500).isNotFound)
        XCTAssertFalse(ImageHTTPStatusError(statusCode: 403).isNotFound)
    }
}
