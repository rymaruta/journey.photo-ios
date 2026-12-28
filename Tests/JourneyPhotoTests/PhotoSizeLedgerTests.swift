import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import JourneyPhoto

/// 投稿した直後の写真も、切らずに並べる（寸法の覚え・2026-12-28）
@MainActor
final class PhotoSizeLedgerTests: XCTestCase {

    /// 頭の印だけの JPEG（寸法を読む試験用）
    nonisolated static func jpeg(width: Int, height: Int, marker: UInt8 = 0xC0) -> Data {
        Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x04, 0x00, 0x00, 0xFF, 0xC4, 0x00, 0x03, 0x00,
              0xFF, marker, 0x00, 0x0B, 0x08, UInt8(height >> 8), UInt8(height & 0xFF),
              UInt8(width >> 8), UInt8(width & 0xFF), 0x01, 0x01, 0x11, 0x00, 0xFF, 0xDA])
    }

    private func photo(_ id: String, _ src: String, extra: String = "") throws -> Photo {
        try JSONDecoder.api.decode(Photo.self, from: Data("{\"id\":\"\(id)\",\"src\":\"\(src)\"\(extra)}".utf8))
    }

    func testReadsJPEGSize() {
        XCTAssertEqual(JPEGSize(jpeg: Self.jpeg(width: 1920, height: 1080)), JPEGSize(width: 1920, height: 1080))
        XCTAssertEqual(JPEGSize(jpeg: Self.jpeg(width: 3, height: 700, marker: 0xC2)), JPEGSize(width: 3, height: 700))
        XCTAssertNil(JPEGSize(jpeg: Self.jpeg(width: 0, height: 10)))
        // 壊れた物、途中で切れた物で落ちない
        let whole = Self.jpeg(width: 1920, height: 1080)
        for count in 0..<21 { XCTAssertNil(JPEGSize(jpeg: whole.prefix(count))) }
        XCTAssertNil(JPEGSize(jpeg: Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x00, 0x00, 0x00])))
        XCTAssertNil(JPEGSize(jpeg: Data(repeating: 0xFF, count: 5000)))
        XCTAssertNil(JPEGSize(jpeg: Data(repeating: 0x11, count: 16)))
    }

    /// 寸法の無い行にだけ、同じ画像のときだけ入れる
    func testFillsOnlyMissingSizesOfTheSameImage() throws {
        let sizes = PhotoSizeLedger()
        sizes.note(photoId: "a", src: "https://x/uploads/u/a.jpg", size: JPEGSize(width: 900, height: 1200))
        XCTAssertEqual(sizes.apply(to: try photo("a", "https://x/uploads/u/a.jpg")).aspectRatio, 0.75)
        XCTAssertEqual(sizes.apply(to: try photo("a", "https://x/private/u/a.jpg?Signature=z/z")).aspectRatio, 0.75,
                       "公開範囲で置き場所と署名が変わっただけ")
        XCTAssertNil(sizes.apply(to: try photo("a", "https://x/uploads/u/b.jpg")).aspectRatio, "差し替えた写真に前の寸法を当てた")
        XCTAssertNil(sizes.apply(to: try photo("b", "https://x/uploads/u/a.jpg")).aspectRatio)
        XCTAssertEqual(sizes.apply(to: try photo("a", "https://x/uploads/u/a.jpg", extra: ",\"width\":200,\"height\":100")).aspectRatio, 2,
                       "サーバーの寸法を上書きした")
        sizes.note(photoId: "a", src: "https://x/uploads/u/c.jpg", size: nil)
        XCTAssertNil(sizes.apply(to: try photo("a", "https://x/uploads/u/a.jpg")).aspectRatio)
    }

    /// 🔴 サーバーの行（寸法なし）で読み直しても寸法が残る。人が替わったら捨てる
    func testServerRowsKeepTheSize() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedProtocol.self]
        ScriptedProtocol.script = [
            .init(match: "photos.json", status: 200,
                  body: #"[{"id":"n1","src":"https://x/n1.jpg","published":true,"createdAt":"2026-12-28T00:00:00Z","userId":"a"}]"#),
        ]
        let sizes = PhotoSizeLedger()
        let service = PublicGalleryService(url: URL(string: "https://site.example.test/app/data/photos.json")!,
                                           session: URLSession(configuration: config),
                                           snapshot: PhotoSnapshotStore(fileName: UUID().uuidString),
                                           posted: PostedPhotos.Ledger(), sizes: sizes)
        sizes.note(photoId: "n1", src: "https://x/n1.jpg", size: JPEGSize(width: 900, height: 1200))
        let listed = try await service.fetchPhotos()
        XCTAssertEqual(listed.map(\.aspectRatio), [0.75])
        let paged = await service.presentFeed([try photo("n1", "https://x/n1.jpg", extra: ",\"published\":true")], reachedEnd: true)
        XCTAssertEqual(paged.map(\.aspectRatio), [0.75])
        await service.setRestrictedLoader(nil)
        let next = try await service.fetchPhotos()
        XCTAssertEqual(next.map(\.aspectRatio), [nil], "人が替わっても前の人の覚えが残っている")
    }
}
