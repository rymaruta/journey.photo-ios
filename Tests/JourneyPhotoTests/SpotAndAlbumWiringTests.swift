import XCTest
@testable import JourneyPhoto

/// 札 #1099 の画面のつなぎ。Linux では画面を動かせず、値の試験だけでは外れても気づけない所だけを見る
/// （残してよい理由は `Tools/source-reading-keep.json`）
final class SpotAndAlbumWiringTests: XCTestCase {

    /// 共同アルバム: 人が替わったら閉じる、ブロックした人の写真を落とす、自分のアルバムを招待と言わない
    func testAlbums() throws {
        let list = try AppSources.code("Sources/JourneyPhoto/Features/Albums/AlbumsView.swift")
        XCTAssertTrue(list.contains("Button { openedOwn = album }"), "作ったアルバムの行を押しても開かない")
        XCTAssertTrue(list.contains(".navigationDestination(item: $openedOwn) { OwnAlbumView(album: $0) }"))
        // 人が替わったら、開いている中身も閉じる（前の人のアルバムを次の人に出さない）
        let change = try XCTUnwrap(list.range(of: ".onChange(of: auth.userId)"))
        let closing = list[change.upperBound...].prefix(300)
        for line in ["model.forget()", "openedOwn = nil", "openedToken = nil"] {
            XCTAssertTrue(closing.contains(line), "人が替わっても \(line) をしていない")
        }
        let invite = try AppSources.code("Sources/JourneyPhoto/Features/Albums/InviteView.swift")
        XCTAssertTrue(invite.contains("standing: alreadyJoined ? .joined : .invited"))
        let own = try AppSources.code("Sources/JourneyPhoto/Features/Albums/OwnAlbumView.swift")
        XCTAssertTrue(own.contains("standing: .own"))
        for text in [invite, own] {
            XCTAssertTrue(text.contains(".frontModeration($dropped)"), "ブロックした人の写真を落とす控えが無い")
            XCTAssertFalse(text.contains("LazyVGrid"), "写真の並びの写しがある")
        }
    }

    /// 頁は、置き場所をこの決まりで分ける（描く所は Linux で動かせないので、つなぎだけを見る）
    func testPageUsesTheStage() throws {
        let page = try AppSources.code("Sources/JourneyPhoto/Features/Spots/OfficialSpotView.swift")
        XCTAssertTrue(page.contains("if photosStage.place == .aboveBody { spotPhotos.viewTypeBoundary() }"))
        XCTAssertTrue(page.contains("if photosStage.place == .belowBody { spotPhotos.viewTypeBoundary() }"))
        XCTAssertTrue(page.contains("photoCount: photosStage.count(linked.count))"))
        XCTAssertFalse(page.contains("photosKnown || !linked.isEmpty"), "表を待たずに枚数を言う所が残っている")
        XCTAssertTrue(page.contains("linksState = linksState.next(answer: nil, waited: SpotPhotosStage.waitSeconds)"))
        XCTAssertTrue(page.contains(".onChange(of: pinnedPhotosPlace) { _, place in photosPlace = place }"))
        XCTAssertTrue(page.contains("isBusy: linksRetrying"))
        XCTAssertFalse(page.contains("linksState = .waiting"), "「もう一度」で骨組みに戻る")
        // ホームは写真の一覧より先に頁を開ける（共有リンクの冷えた起動、季節の段）。読めたかをそのまま渡す
        XCTAssertFalse(page.contains("var photosKnown = true"), "渡し忘れた入口が「読めた」になる")
        let home = try AppSources.code("Sources/JourneyPhoto/Features/Gallery/GalleryView.swift")
        XCTAssertEqual(home.components(separatedBy: "photos: visibleAllPhotos, photosKnown: model.allPhotosKnown").count - 1, 2)
    }

    /// 写真のピンの一覧: ブロックした人の写真を落とした並びで格子を組む
    func testPinPhotosAreFiltered() throws {
        let code = try AppSources.code("Sources/JourneyPhoto/Features/Map/PinPhotosSheet.swift")
        XCTAssertTrue(code.contains("VisiblePhotos(photos: pin.photos) { photos in"))
        XCTAssertEqual(code.components(separatedBy: "pin.photos").count, 2, "絞る前の写真を使っている")
        XCTAssertTrue(try AppSources.code("Sources/JourneyPhoto/Features/Map/VisiblePhotos.swift").contains("content(shown(hiding: dropped))"))
    }
}
